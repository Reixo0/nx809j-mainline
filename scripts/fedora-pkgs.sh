#!/usr/bin/env bash
# Prepare the Fedora RPMs of the NX809J: fills an rpmbuild tree with fedora/rpm/*.spec and
# their sources, our builds packed as tarballs.
#
#   linux-nx809j    <- out/kernel, out/modules (scripts/build.sh)
#   nx809j-device   <- device/rootfs + our audio topology
#   larks-nx809j, larks-phone-nx809j, larks-apps-nx809j
#                   <- SYSROOT=<Fedora sysroot> STAGE=$STAGE scripts/build-larks.sh
#   qbootctl, tqftpserv, hexagonrpc, mobile-config-firefox, iris-vaapi,
#   larks-ffmpeg-hw
#                   <- built from source by fedora/build-rpms.sh
#
# Output: out/fedora/rpmbuild/{SPECS,SOURCES}. Building needs an aarch64
# Fedora host (the phone works): copy the tree there and run
# fedora/build-rpms.sh on it, which also makes the dnf repository.
# Usage: [STAGE=dir] scripts/fedora-pkgs.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
K=$ROOT/out/kernel
F=$ROOT/fedora
T=$ROOT/out/fedora/rpmbuild
LARKS_BUILD=$(realpath "${LARKS_BUILD:-$HOME/larks-build}")
STAGE=$(realpath -m "${STAGE:-$LARKS_BUILD/stage-fedora}")
rm -rf "$T"
mkdir -p "$T/SPECS" "$T/SOURCES"
cp "$ROOT"/fedora/rpm/*.spec "$T/SPECS/"
cp "$ROOT/fedora/build-rpms.sh" "$T/"
pack() { tar -C "$1" --owner=0 --group=0 --sort=name --mtime=@0 \
  --exclude=__pycache__ -czf "$T/SOURCES/$2" .; }
# setspec SPEC VERSION [krel]
setspec() {
  sed -i "s/^Version:\( *\).*/Version:\1$2/" "$T/SPECS/$1.spec"
  [[ -z ${3:-} ]] || sed -i "s/^%global krel .*/%global krel $3/" "$T/SPECS/$1.spec"
}

# Kernel: Version from the release and the kernel tree's commit
rel=$(<"$K/include/config/kernel.release")
base=$(git -C "$ROOT/linux" describe --tags --abbrev=0 --match 'next-*')
n=$(git -C "$ROOT/linux" rev-list --count "$base..HEAD")
h=$(git -C "$ROOT/linux" rev-parse --short=9 HEAD)
mod=$ROOT/out/modules/lib/modules/$rel
[[ -d $mod ]] || { echo "no modules for $rel: run scripts/build.sh" >&2; exit 1; }
st=$ROOT/out/fedora/kernel; rm -rf "$st"; mkdir -p "$st/lib/modules"
cp "$K/arch/arm64/boot/Image" "$K/arch/arm64/boot/dts/qcom/kaanapali-nubia-nx809j.dtb" "$st/"
cp "$K/.config" "$st/config"
cp -a "$mod" "$st/lib/modules/"
pack "$st" kernel.tar.gz
cp "$ROOT/fedora/rpm/nx809j.conf" "$T/SOURCES/"
setspec linux-nx809j "${rel%%-*}.${base//-/}.r$n.g$h" "$rel"

# Device files: Version is the date and time of the last change to them or
# to their spec
"$ROOT/scripts/build-topology.sh" >/dev/null
st=$ROOT/out/fedora/device; rm -rf "$st"; mkdir -p "$st"
cp -a "$ROOT/device/rootfs/usr" "$ROOT/device/rootfs/etc" "$st/"
# The firmware collector, for nx809j-firmware-import on a Linux-only phone
install -Dm755 "$ROOT/firmware/nx809j-firmware.sh" "$st/usr/libexec/nx809j-firmware-collect"
# What nx809j-voicegen asks of the phone's ACDB for the voice call profile
install -Dm644 "$ROOT/device/audio/voice.toml" "$st/usr/share/nx809j/voice.toml"
install -Dm644 "$ROOT/out/audio/qcom/kaanapali/Nubia-NX809J-tplg.bin" \
  "$st/usr/lib/firmware/qcom/kaanapali/Nubia-NX809J-tplg.bin"
pack "$st" device-files.tar.gz
setspec nx809j-device "$(git -C "$ROOT" log -1 --format=%cd --date=format:%Y%m%d.%H%M -- device audio firmware fedora/rpm/nx809j-device.spec)"

# Larks, LarksPhone's services and the apps. Version: the number of commits
# and the commit of each one's source
gitver() { echo "r$(git -C "$1" rev-list --count HEAD).g$(git -C "$1" rev-parse --short=9 HEAD)"; }
if [[ -d $STAGE/larks ]]; then
  pack "$STAGE/larks" larks.tar.gz
  cp "$F"/larks-nx809j/{nx809j-larks.service,nx809j-larks.tmpfiles,outputs.conf,larks-session.target,dev.larks.Settings.desktop} "$T/SOURCES/"
  setspec larks-nx809j "$(gitver "$LARKS_BUILD/larks")"
  pack "$STAGE/larks-phone" larks-phone.tar.gz
  cp "$F/larks-phone-nx809j/nx809j-sensors-hexagonrpcd.service" "$T/SOURCES/"
  setspec larks-phone-nx809j "$(gitver "$LARKS_BUILD/larks-phone")"
  pack "$STAGE/apps" apps.tar.gz
  setspec larks-apps-nx809j "$(gitver "$LARKS_BUILD/larks-apps")"
else
  echo "no $STAGE: leaving out Larks (scripts/build-larks.sh)" >&2
  rm "$T"/SPECS/{larks,larks-phone,larks-apps}-nx809j.spec
fi

# The voice profile generator: larks-phone's voicegen at the commit that
# is built, fetched from GitHub by the spec (it must be pushed)
if [[ -d $LARKS_BUILD/larks-phone ]]; then
  setspec nx809j-voicegen "$(gitver "$LARKS_BUILD/larks-phone")"
  sed -i "s/^%global commit .*/%global commit $(git -C "$LARKS_BUILD/larks-phone" rev-parse HEAD)/" \
    "$T/SPECS/nx809j-voicegen.spec"
else
  echo "no $LARKS_BUILD/larks-phone: leaving out nx809j-voicegen" >&2
  rm "$T/SPECS/nx809j-voicegen.spec"
fi

# Sources of the packages built from upstream
cp "$F/hexagonrpc/0001-hexagonrpcd-create-the-audio-PD.patch" "$T/SOURCES/"
cp "$ROOT"/fedora/ffmpeg-nx809j/*.patch "$T/SOURCES/"
cp "$ROOT"/fedora/iris-vaapi/*.patch "$ROOT"/fedora/mobile-config-firefox/*.patch "$T/SOURCES/"
ls -1 "$T/SPECS"
echo "now on an aarch64 Fedora host: fedora/build-rpms.sh <copy of $T>"
