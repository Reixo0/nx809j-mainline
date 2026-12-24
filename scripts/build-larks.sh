#!/usr/bin/env bash
# Cross-build Larks, LarksPhone's services and Larks's apps on an x86-64 host,
# with the phone's own libraries as the sysroot. Leaves what scripts/fedora-pkgs.sh
# packs in $LARKS_BUILD/stage/{larks,larks-phone,apps}.
#
#   LARKS_BUILD=dir scripts/build-larks.sh   (default: ~/larks-build)
#   SYSROOT=dir STAGE=dir: another phone's /usr and output directory (default
#   $LARKS_BUILD/sysroot and $LARKS_BUILD/stage), e.g. a Fedora sysroot,
#   whose libraries are in usr/lib64
#
# Needs: $LARKS_BUILD/sysroot, a copy of a phone's /usr with
#   seatd libinput wayland libxkbcommon libdrm mesa gtk3 fontconfig installed,
#   and a "lib -> usr/lib" link; clang, lld, rustup with the aarch64 target.
# Clones into $LARKS_BUILD what isn't there; the first run builds the Flutter
# engine twice (about an hour on 20 cores, 30 GB in ~/.cache/larks).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(realpath "${LARKS_BUILD:-$HOME/larks-build}")
S=$(realpath "${SYSROOT:-$W/sysroot}")
[[ -d $S/usr/lib/pkgconfig || -d $S/usr/lib64/pkgconfig ]] || { echo "no sysroot in $S" >&2; exit 1; }
TARGET=aarch64-unknown-linux-gnu
JOBS=${JOBS:-$(($(nproc) * 4 / 5))}
OUT=$W/work; CC_DIR=$OUT/cc
mkdir -p "$OUT" "$CC_DIR"

clone() {  # owner name branch
  [[ -d $W/$2 ]] || git clone --branch "$3" "https://github.com/$1/$2.git" "$W/$2"
}
# Larks, LarksPhone and the apps are our forks: their main carries this phone's
# changes. larks-gpui is our fork too (touch input).
clone Reixo0 larks main; clone Reixo0 larks-phone main; clone Reixo0 larks-apps main
clone Reixo0 larks-gpui main

export LARKS_BUILD_JOBS=$JOBS
export LARKS_USER_CACHE=$HOME/.cache/larks
export LARKS_PC_DEPENDENCY_ROOT=$LARKS_USER_CACHE/pc-dependencies
export LARKS_FLUTTER_ENGINE_CACHE_ROOT=$LARKS_USER_CACHE/flutter-engine
ENGINE_SRC=$LARKS_FLUTTER_ENGINE_CACHE_ROOT/checkout/engine/src
HOST_OUT=$LARKS_FLUTTER_ENGINE_CACHE_ROOT/build/out/larks_host_release
ARM_ROOT=$LARKS_FLUTTER_ENGINE_CACHE_ROOT/build-arm64
ARM_NAME=larks_linux_arm64_release
ARM_OUT=$ARM_ROOT/out/$ARM_NAME
FLUTTER=$LARKS_PC_DEPENDENCY_ROOT/flutter/bin/flutter

# Flutter engine: the host's and the phone's
(cd "$W/larks"
 [[ -x $FLUTTER ]] || tools/larks-pc bootstrap
 tools/larks-flutter-engine prepare-app-build)
# larks-gpui follows Zed, which needs this Rust
export RUSTUP_TOOLCHAIN=1.100.0
rustup target add "$TARGET"
(cd "$ENGINE_SRC"
 tools=$ENGINE_SRC/flutter/third_party/depot_tools
 export PATH=$tools/.cipd_bin:$tools:$PATH DEPOT_TOOLS_UPDATE=0
 export VPYTHON_VIRTUALENV_ROOT=$LARKS_FLUTTER_ENGINE_CACHE_ROOT/vpython
 [[ -f $ARM_OUT/args.gn ]] || ./flutter/tools/gn --runtime-mode=release --linux --linux-cpu=arm64 \
   --enable-fontconfig --out-dir="$ARM_ROOT" --target-dir=$ARM_NAME
 /usr/bin/ninja -C "$ARM_OUT" -j "$JOBS" libflutter_engine.so clang_x64/gen_snapshot flutter_patched_sdk)

# Flutter applications, compiled for the phone by the host's tools
VIEW=$OUT/engine-view
rm -rf "$VIEW"; mkdir -p "$VIEW/out/$ARM_NAME"
ln -s "$ENGINE_SRC/flutter" "$VIEW/flutter"
ln -s "$HOST_OUT" "$VIEW/out/larks_host_release"
for p in "$ARM_OUT"/*; do
  [[ ${p##*/} == gen_snapshot ]] || ln -s "$p" "$VIEW/out/$ARM_NAME/${p##*/}"
done
ln -s "$ARM_OUT/clang_x64/gen_snapshot" "$VIEW/out/$ARM_NAME/gen_snapshot"
assemble() {  # application directory, output
  # assemble keeps an old icon subset, without icons added since, unless
  # the font is gone
  rm -f "$2/flutter_assets/fonts/MaterialIcons-Regular.otf"
  (cd "$W/larks/$1"
   "$FLUTTER" pub get --enforce-lockfile
   "$FLUTTER" assemble --local-engine-src-path="$VIEW" --local-engine=$ARM_NAME \
     --local-engine-host=larks_host_release --suppress-analytics --resource-pool-size="$JOBS" \
     --output="$2" -dTargetFile=lib/main.dart -dBuildMode=release -dTargetPlatform=linux-arm64 \
     -dDartObfuscation=false -dTrackWidgetCreation=true -dTreeShakeIcons=true \
     release_bundle_linux-arm64_assets)
}
assemble dart_shell "$OUT/shell-assembly"
assemble settings_app "$OUT/settings-assembly"
assemble polkit_app "$OUT/polkit-assembly"

# Rust: clang and lld stand in for an aarch64 gcc
printf '#!/bin/sh\nexec clang --target=aarch64-linux-gnu --sysroot=%s -fuse-ld=lld "$@"\n' "$S" > "$CC_DIR/aarch64-linux-gnu-gcc"
printf '#!/bin/sh\nexec clang++ --target=aarch64-linux-gnu --sysroot=%s -fuse-ld=lld "$@"\n' "$S" > "$CC_DIR/aarch64-linux-gnu-g++"
printf '#!/bin/sh\nexec llvm-ar "$@"\n' > "$CC_DIR/aarch64-linux-gnu-ar"
chmod +x "$CC_DIR"/*
export PATH=$CC_DIR:$PATH
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_SYSROOT_DIR=$S
export PKG_CONFIG_LIBDIR=$S/usr/lib64/pkgconfig:$S/usr/lib/pkgconfig:$S/usr/share/pkgconfig
export CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc
export CXX_aarch64_unknown_linux_gnu=aarch64-linux-gnu-g++
export AR_aarch64_unknown_linux_gnu=aarch64-linux-gnu-ar
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C link-arg=-Wl,-rpath-link,$S/usr/lib64 -C link-arg=-Wl,-rpath-link,$S/usr/lib"
export BINDGEN_EXTRA_CLANG_ARGS="--target=aarch64-linux-gnu --sysroot=$S"
export RUST_FONTCONFIG_DLOPEN=1
cross() {  # directory, cargo arguments
  (cd "$1"; shift; cargo build --release --locked --target "$TARGET" -j "$JOBS" "$@")
}
export CARGO_TARGET_DIR=$OUT/rust
D=$CARGO_TARGET_DIR/$TARGET/release
cross "$W/larks/compositor" --features flutter,ui-development --bin larksd --bin larksctl --bin larks-ui
cross "$W/larks/compositor" -p larks-portal
cross "$W/larks/compositor" -p larks-polkit-agent
cross "$W/larks/native_app" --bin larks-app
export CARGO_TARGET_DIR=$OUT/pw-rust
PW=$CARGO_TARGET_DIR/$TARGET/release
for s in haptics/hapticd sensors/steinerd camera/braun modem/dmail audio/callaudio screen/screen-record wallpaper/wallpaper-depth; do cross "$W/larks-phone/services/$s"; done
export CARGO_TARGET_DIR=$OUT/apps-rust
AP=$CARGO_TARGET_DIR/$TARGET/release
for a in camera sensors settings calls messages markup files gallery; do cross "$W/larks-apps/apps/$a"; done

# Stage what each package holds
ST=$(realpath -m "${STAGE:-$W/stage}"); rm -rf "$ST"
bundle() {  # assembly, destination
  mkdir -p "$2/data/flutter_assets" "$2/lib"
  cp -a "$1/flutter_assets/." "$2/data/flutter_assets/"
  install -m755 "$1/lib/libapp.so" "$ARM_OUT/libflutter_engine.so" "$2/lib/"
  install -m644 "$ARM_OUT/icudtl.dat" "$2/data/"
}
n=$ST/larks; mkdir -p "$n/native"
install -m755 "$D"/{larksd,larksctl,larks-ui,larks-portal,larks-polkit-agent} "$n/native/"
bundle "$OUT/shell-assembly" "$n/shell"
bundle "$OUT/settings-assembly" "$n/settings"
install -m755 "$D/larks-app" "$n/settings/larks-settings"
bundle "$OUT/polkit-assembly" "$n/polkit"
install -m755 "$D/larks-app" "$n/polkit/larks-app"
git -C "$W/larks" rev-parse HEAD > "$n/source-commit"
LARKS_BUILD=$W SYSROOT=$S JOBS=$JOBS "$HERE/build-mesa.sh" "$n/mesa"
install -Dm644 "$W/larks/compositor/text-prediction/data/es.dkl" "$n/keyboard/languages/es.dkl"
mkdir -p "$n/portal"
install -m644 "$W/larks/packaging/larks-polkit-agent.service" "$n/portal/"
for f in larks-portal.service larks-portals.conf larks.portal xdg-desktop-portal-wlr-Larks \
    org.freedesktop.impl.portal.desktop.larks.service; do
  install -m644 "$W/larks/packaging/arch/$f" "$n/portal/"
done

n=$ST/larks-phone; P=$W/larks-phone/services; R=$W/larks-phone/devices/nx809j/rootfs
mkdir -p "$n/usr/bin" "$n/usr/lib/systemd/system" "$n/usr/share/dbus-1/system-services" \
  "$n/usr/share/dbus-1/system.d" "$n/usr/lib/sysusers.d" "$n/usr/lib/udev/rules.d" \
  "$n/usr/share/braun/sensors" "$n/etc/braun" "$n/etc/hapticd" "$n/etc/dmail" \
  "$n/usr/lib/systemd/user" "$n/usr/share/dbus-1/services"
install -m755 "$PW"/{hapticd,hapticctl,steinerd,steinerctl,braun,braunctl,braun-loopback,dmail,dmailctl,callaudio,screen-record,wallpaper-depth} "$n/usr/bin/"
WD=$P/wallpaper/wallpaper-depth
if [[ -f $WD/build/f16/birefnet_lite.onnx && -f $WD/build/f16/depth_anything_v2_small.onnx ]]; then
  mkdir -p "$n/usr/share/wallpaper-depth/models" "$n/usr/share/licenses/wallpaper-depth"
  install -m644 "$WD/build/f16/"*.onnx "$n/usr/share/wallpaper-depth/models/"
  install -m644 "$WD/LICENSE" "$WD/licenses/"*.txt "$n/usr/share/licenses/wallpaper-depth/"
fi
for s in haptics/hapticd:hapticd sensors/steinerd:steinerd camera/braun:braun modem/dmail:dmail; do
  k=$P/${s%:*}/packaging; m=${s#*:}
  install -m644 "$k/$m.service" "$n/usr/lib/systemd/system/"
  install -m644 "$k/org.$m.service" "$n/usr/share/dbus-1/system-services/"
  install -m644 "$k/org.$m.conf" "$n/usr/share/dbus-1/system.d/"
done
install -m644 "$P/camera/braun/packaging/braun.sysusers" "$n/usr/lib/sysusers.d/braun.conf"
install -m644 "$P/modem/dmail/packaging/dmail.sysusers" "$n/usr/lib/sysusers.d/dmail.conf"
install -m644 "$R/etc/dmail/device.toml" "$n/etc/dmail/"
install -m644 "$P/audio/callaudio/packaging/callaudio.service" "$n/usr/lib/systemd/user/"
install -m644 "$P/camera/braun/packaging/braun-loopback.service" "$n/usr/lib/systemd/user/"
install -Dm644 "$R/usr/lib/modprobe.d/braun-loopback.conf" "$n/usr/lib/modprobe.d/braun-loopback.conf"
install -Dm644 "$R/usr/lib/modules-load.d/braun-loopback.conf" "$n/usr/lib/modules-load.d/braun-loopback.conf"
install -m644 "$P/audio/callaudio/packaging/org.callaudio.service" "$n/usr/share/dbus-1/services/"
install -m644 "$P/camera/braun/sensors/"*.toml "$n/usr/share/braun/sensors/"
install -m644 "$R/etc/braun/"*.toml "$n/etc/braun/"
install -m644 "$R/etc/hapticd/config.json" "$n/etc/hapticd/"
install -m644 "$R/usr/lib/udev/rules.d/70-hapticd-aw86927-haptics.rules" "$n/usr/lib/udev/rules.d/"

n=$ST/apps; mkdir -p "$n/usr/bin" "$n/usr/share/applications" \
  "$n/usr/share/icons/hicolor/512x512/apps" "$n/usr/share/licenses/larks-apps-nx809j"
# Messages keeps its name: Calls and its notifier look for "messages"
for a in camera:Camera:larks-camera sensors:Sensors:larks-sensors settings:Settings:larks-phone-settings \
    calls:Calls:larks-calls messages:Messages:messages markup:Markup:larks-markup files:Files:larks-files gallery:Gallery:larks-gallery; do
  IFS=: read -r d N b <<< "$a"
  install -m755 "$AP/$d" "$n/usr/bin/$b"
  sed "s|^Exec=[^ ]*|Exec=/usr/bin/$b|; s|^Name=Settings\$|Name=Phone Settings|" \
    "$W/larks-apps/apps/$d/org.larks.$N.desktop" > "$n/usr/share/applications/org.larks.$N.desktop"
  install -m644 "$W/larks-apps/apps/$d/org.larks.$N.png" "$n/usr/share/icons/hicolor/512x512/apps/"
done
install -m755 "$AP"/{calls-ringer,messages-notifier} "$n/usr/bin/"
mkdir -p "$n/usr/lib/systemd/user"
for u in calls/packaging/calls-ringer messages/packaging/messages-notifier; do
  sed 's|^ExecStart=.*/|ExecStart=/usr/bin/|' "$W/larks-apps/apps/$u.service" > "$n/usr/lib/systemd/user/${u##*/}.service"
done
install -m644 "$W/larks-apps/LICENSE.md" "$W/larks-apps/libraries/larks-look-gpui/LICENSE-material-symbols" \
  "$n/usr/share/licenses/larks-apps-nx809j/"
# Files as the window where apps open and save files, and for folders. Its
# FileManager1 goes where it is found before Dolphin's.
FP="$W/larks-apps/apps/files/packaging"
sed 's|^ExecStart=.*/files|ExecStart=/usr/bin/larks-files|' "$FP/larks-files-portal.service" > "$n/usr/lib/systemd/user/larks-files-portal.service"
install -Dm644 -t "$n/usr/share/xdg-desktop-portal/portals" "$FP/larks-files.portal"
install -Dm644 -t "$n/usr/share/dbus-1/services" "$FP/org.freedesktop.impl.portal.desktop.larks.files.service"
install -Dm644 -t "$n/usr/local/share/dbus-1/services" "$FP/org.freedesktop.FileManager1.service"
install -Dm644 -t "$n/usr/share/applications" "$FP/larks-mimeapps.list"
# ringtones, notification sounds, the system's and the dial pad's (AOSP's, Apache-2.0)
for d in ringtones notifications ui keys; do
  install -Dm644 -t "$n/usr/share/larks/sounds/$d" "$W/larks-apps/sounds/$d"/*
done
install -m644 "$W/larks-apps/sounds/LICENSE-aosp" "$n/usr/share/licenses/larks-apps-nx809j/"
# the apps' font, unmodified (OFL-1.1)
F="$W/larks-apps/fonts/google-sans-flex"
install -Dm644 "$F/GoogleSansFlex.ttf" "$n/usr/share/fonts/larks/GoogleSansFlex.ttf"
install -Dm644 -t "$n/usr/share/licenses/larks-apps-nx809j/google-sans-flex" "$F/OFL.txt" "$F/TRADEMARKS.md"

if find "$ST" -type f -perm /111 ! -name '*.toml' -exec file {} + | grep ELF | grep -v 'ARM aarch64'; then
  echo "not everything is aarch64" >&2; exit 1
fi
du -sh "$ST"/*
