#!/usr/bin/env bash
# Cross-build the Mesa that only larksd uses: freedreno's GL, EGL and GBM,
# with fedora/mesa-nx809j's patches. Everything else on the phone keeps
# Fedora's Mesa. Drop this once Fedora's has the texture id lock.
#
# Usage: SYSROOT=dir scripts/build-mesa.sh OUTDIR
#   SYSROOT: the Fedora sysroot of scripts/build-larks.sh
#   MESA_TARBALL: the source, default $LARKS_BUILD/work/mesa-26.2.8-dl/mesa-26.2.8.tar.xz
#   WAYLAND_PROTOCOLS: a wayland-protocols directory, default the one in the
#   Flutter engine's checkout
# Needs clang, lld, llvm, meson, ninja, wayland-scanner, python mako and yaml.
set -euo pipefail
# build-larks.sh points pkg-config at the sysroot; this PC's own tools
# (wayland-scanner) must not come from there
unset PKG_CONFIG_ALLOW_CROSS PKG_CONFIG_SYSROOT_DIR PKG_CONFIG_LIBDIR PKG_CONFIG_PATH
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(realpath "${LARKS_BUILD:-$HOME/larks-build}")
S=$(realpath "${SYSROOT:-$W/sysroot-fedora}")
OUT=$(realpath -m "${1:?usage: $0 OUTDIR}")
TAR=${MESA_TARBALL:-$W/work/mesa-26.2.8-dl/mesa-26.2.8.tar.xz}
SHARE=$HOME/.cache/larks/flutter-engine/checkout/engine/src/build/linux/debian_trixie_riscv64-sysroot/usr/share
WP=${WAYLAND_PROTOCOLS:-$SHARE/wayland-protocols}
T=$(mktemp -d "${TMPDIR:-/tmp}/mesa-nx809j.XXXXXX"); trap 'rm -rf "$T"' EXIT
mkdir "$T/pc"
tar -xf "$TAR" -C "$T"; SRC=$(echo "$T"/mesa-*)
for p in "$ROOT"/fedora/mesa-nx809j/*.patch; do patch -d "$SRC" -p1 < "$p"; done
printf 'prefix=/usr\npkgdatadir=%s\nName: Wayland Protocols\nDescription: protocols\nVersion: 1.39\n' "$WP" > "$T/pc/wayland-protocols.pc"
# Only the sysroot's own packages take the sysroot prefix
cat > "$T/pkg-config" <<P
#!/bin/sh
export PKG_CONFIG_LIBDIR=$S/usr/lib64/pkgconfig:$S/usr/share/pkgconfig
case "\$*" in *wayland-protocols*) exec /usr/bin/pkg-config "\$@";; esac
export PKG_CONFIG_SYSROOT_DIR=$S
exec /usr/bin/pkg-config "\$@"
P
chmod +x "$T/pkg-config"
cat > "$T/cross.ini" <<C
[binaries]
c = ['clang','--target=aarch64-linux-gnu','--sysroot=$S']
cpp = ['clang++','--target=aarch64-linux-gnu','--sysroot=$S']
ar = 'llvm-ar'
strip = 'llvm-strip'
pkg-config = '$T/pkg-config'
[built-in options]
pkg_config_path = ['$T/pc']
c_link_args = ['-fuse-ld=lld','-Wl,-rpath-link,$S/usr/lib64']
cpp_link_args = ['-fuse-ld=lld','-Wl,-rpath-link,$S/usr/lib64']
[properties]
needs_exe_wrapper = true
[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
C
meson setup "$T/build" "$SRC" --cross-file "$T/cross.ini" --prefix=/usr/lib/larks/mesa --libdir=lib \
  --buildtype=release -Db_ndebug=true -Dplatforms=wayland -Dgallium-drivers=freedreno \
  -Dfreedreno-kmds=msm -Dvulkan-drivers= -Dllvm=disabled -Dglx=disabled -Dglvnd=enabled \
  -Dgbm=enabled -Degl=enabled -Dgles1=disabled -Dgles2=enabled -Dopengl=true -Dzstd=disabled \
  -Dxmlconfig=disabled -Dexpat=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
  -Dvalgrind=disabled -Dgallium-va=disabled -Dvideo-codecs= -Dtools=
ninja -C "$T/build" -j "${JOBS:-$(($(nproc) * 4 / 5))}"
B=$T/build/src; rm -rf "$OUT/lib"; mkdir -p "$OUT/lib/gbm"
install -m755 "$B/egl/libEGL_mesa.so.0.0.0" "$OUT/lib/libEGL_mesa.so.0"
install -m755 "$B/gbm/libgbm.so.1.0.0" "$OUT/lib/libgbm.so.1"
install -m755 "$B"/gallium/targets/dri/libgallium-*.so "$OUT/lib/"
install -m755 "$B/gbm/backends/dri/dri_gbm.so" "$OUT/lib/gbm/"
llvm-strip --strip-unneeded "$OUT"/lib/*.so* "$OUT"/lib/gbm/*.so
