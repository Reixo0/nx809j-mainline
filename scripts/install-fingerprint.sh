#!/bin/sh
# Install LarksPhone's Goodix fingerprint stack on the NX809J's Fedora, in
# overlay mode: templates and secure-storage updates stay in private Linux
# files; persist and RPMB are only read (canonical mode is never used).
#
#   scripts/install-fingerprint.sh [user@host]      (default alarm@172.16.42.1)
#
# Needs on the phone: the nx809j-device files (units, tmpfiles, fprintd
# drop-ins, sudo rule from device/rootfs), fprintd, and libfprint's build
# dependencies (meson ninja-build gcc glib2-devel libgusb-devel libgudev-devel
# pixman-devel).
# Needs on the PC: the LarksPhone checkout and its pinned sources in
# ~/.cache/larksphone/src (services/fingerprint/goodix/build.py clones them),
# clang, lld, llvm-ar, cargo, the Fedora sysroot and the Goodix app segments
# (FW, default dump/firmware/vendor_firmware_mnt/image).
#
# The sensor works only when Linux boots through ABL (Canoe entry
# linux-abl), which sets KeyMint up, with a Mu that leaves the TEE listeners
# to Linux (SKIP_DXE=TzDxe), and with the qcomtee CMA patch.
set -eu

HOST=${1:-alarm@172.16.42.1}
REPO=$(cd "$(dirname "$0")/.." && pwd)
LARKSPHONE=${LARKSPHONE:-/home/user/larks-build/larks-phone}
SYSROOT=${SYSROOT:-/home/user/larks-build/sysroot-fedora}
FW=${FW:-$REPO/dump/firmware/vendor_firmware_mnt/image}
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/larksphone
OUT=$CACHE/nx809j/fingerprint
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# No aarch64 gcc and no static glibc here: clang against the Fedora sysroot,
# linked dynamically to the phone's own glibc (LarksPhone asks for -static).
cat > "$WORK/cc" <<EOF
#!/bin/sh
for a; do shift; [ "\$a" = -static ] || set -- "\$@" "\$a"; done
exec clang --target=aarch64-redhat-linux-gnu --sysroot=$SYSROOT -fuse-ld=lld -Wno-unused-command-line-argument "\$@"
EOF
chmod +x "$WORK/cc"

echo "Building the Goodix stack"
python3 "$LARKSPHONE/services/fingerprint/goodix/build.py" --firmware "$FW" \
  --kernel "$REPO/linux" --cc "$WORK/cc" --ar llvm-ar > "$WORK/build.log" 2>&1 ||
  { tail -20 "$WORK/build.log"; exit 1; }
"$WORK/cc" -std=gnu11 -O2 -Wall -Wextra -Werror -o "$OUT/goodix-contact" \
  "$LARKSPHONE/services/fingerprint/goodix/goodix-contact.c"

echo "Packing libfprint with the uff driver"
python3 "$LARKSPHONE/services/fingerprint/uff/build/snapshot_libfprint.py" nx809j >/dev/null
LIBFPRINT=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["archive"])' \
  "$OUT/libfprint/source-manifest.json")

mkdir "$WORK/pack"
cp "$OUT/goodix-service-worker" "$OUT/goodix-contact" "$OUT/goodix-fprint-helper" \
  "$OUT/goodix-secure-storage" "$OUT/goodix-gatekeeper-worker" "$WORK/pack/"
cp "$OUT/goodixfp64.elf" "$WORK/pack/goodixfp64.mbn"
cp "$LIBFPRINT" "$WORK/pack/libfprint-uff.tar.gz"

cat > "$WORK/pack/install.sh" <<'EOF'
set -eu
cd "$(dirname "$0")"
grep -q 'nubia,nx809j' /proc/device-tree/compatible
for f in /usr/lib/systemd/system/nx809j-secure-storage.service \
    /usr/lib/systemd/system/nx809j-gatekeeper.socket \
    /usr/lib/systemd/system/fprintd.service.d/60-nx809j-native.conf \
    /etc/sudoers.d/nx809j-fingerprint /usr/libexec/fprintd; do
  [ -e "$f" ] || { echo "missing $f (nx809j-device files, fprintd)" >&2; exit 1; }
done

put() { install -D -o root -g root -m "$3" "$1" "$2"; }
FWDIR=/usr/lib/firmware/qcom/kaanapali/nubia/nx809j
put goodixfp64.mbn $FWDIR/goodixfp64.mbn 0644
put goodix-secure-storage /usr/libexec/goodix-secure-storage 0700
put goodix-gatekeeper-worker /usr/libexec/goodix-gatekeeper-worker 0700
put goodix-fprint-helper /usr/local/libexec/goodix-fprint-helper 0755
put goodix-service-worker /usr/local/libexec/nx809j-fingerprint/goodix-service-worker 0700
put goodix-contact /usr/local/libexec/nx809j-fingerprint/goodix-contact 0700

# The helper checks these paths and hashes before every operation.
entry() { printf '{"path": "%s", "sha256": "%s"}' "$1" "$(sha256sum "$1" | cut -c1-64)"; }
install -d -m 0755 /etc/nx809j-fingerprint
printf '{\n  "format": 1,\n  "worker": %s,\n  "firmware": %s,\n  "contact": %s\n}\n' \
  "$(entry /usr/local/libexec/nx809j-fingerprint/goodix-service-worker)" \
  "$(entry $FWDIR/goodixfp64.mbn)" \
  "$(entry /usr/local/libexec/nx809j-fingerprint/goodix-contact)" \
  > /etc/nx809j-fingerprint/backend.json.new
mv /etc/nx809j-fingerprint/backend.json.new /etc/nx809j-fingerprint/backend.json

# This unit's factory calibration, copied once; persist is mounted read-only
# without journal replay, so it is never written.
S=/var/lib/nx809j-fingerprint
install -d -m 0700 $S $S/templates
if [ ! -e $S/calibration ]; then
  M=$(mktemp -d /run/nx809j-persist-XXXXXX)
  mount -t ext4 -o ro,noload,nosuid,nodev,noexec /dev/disk/by-partlabel/persist "$M"
  cp -R "$M/goodix" $S/.calibration.new || { umount "$M"; exit 1; }
  umount "$M"; rmdir "$M"
  chown -R root:root $S/.calibration.new
  find $S/.calibration.new -type f -exec chmod 0400 {} +
  chmod 0500 $S/.calibration.new
  mv $S/.calibration.new $S/calibration
fi

# libfprint with only the uff driver, beside Fedora's; fprintd's drop-in
# points at /opt/libfprint-uff/current.
H=$(sha256sum libfprint-uff.tar.gz | cut -c1-12)
P=/opt/libfprint-uff/$H
if [ ! -e $P/lib/libfprint-2.so.2 ]; then
  B=/var/tmp/libfprint-uff-$H
  rm -rf $B; mkdir -p $B/source
  tar -xzf libfprint-uff.tar.gz -C $B/source
  meson setup $B/build $B/source --prefix=$P --libdir=lib --buildtype=debugoptimized \
    -Ddrivers=uff -Dintrospection=false -Ddoc=false -Dgtk-examples=false \
    -Dinstalled-tests=false -Dudev_rules=disabled -Dudev_hwdb=disabled > $B/setup.log 2>&1 ||
    { tail -20 $B/setup.log >&2; exit 1; }
  ninja -C $B/build > $B/build.log 2>&1 || { tail -30 $B/build.log >&2; exit 1; }
  meson install -C $B/build > $B/install.log 2>&1 || { tail -20 $B/install.log >&2; exit 1; }
  rm -rf $B
fi
ln -sfn $H /opt/libfprint-uff/current

systemd-tmpfiles --create nx809j-secure-storage.conf nx809j-fingerprint.conf
systemctl daemon-reload
systemctl enable --now nx809j-secure-storage.service nx809j-gatekeeper.socket
systemctl restart fprintd.service
busctl call net.reactivated.Fprint /net/reactivated/Fprint/Manager \
  net.reactivated.Fprint.Manager GetDevices
EOF

echo "Installing on $HOST"
tar -C "$WORK/pack" -cf - . | ssh "$HOST" 'set -e; D=$(mktemp -d); trap "rm -rf $D" EXIT; tar -xf - -C $D; sudo systemd-inhibit --what=sleep:idle --who=nx809j-fingerprint --why="Install the fingerprint stack" sh $D/install.sh'
