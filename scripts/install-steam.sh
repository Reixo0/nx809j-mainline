#!/usr/bin/env bash
# Install Valve's native arm64 Steam client on the phone's Fedora root, with an arm64
# Proton for Windows games. Optional: nothing calls this from the image build and it
# never goes in the base image. Nothing Valve's is stored in this repo; each part
# downloads from its own source.
#
#   ./install-steam.sh [--dry-run] [--yes]
#
# Run it on the phone, as the desktop user. Safe to run again: finished parts are
# skipped, downloads are kept in ~/.cache/nx809j-steam. It prints what it will download
# and asks first; --dry-run stops after that list. It deletes nothing it didn't create.
#
# How games run: no gamescope. Steam is an ordinary Xwayland window in the Denial
# shell and every game gets its own window. Steam's home menu in a game is the classic
# overlay Steam injects into each game (gameoverlayrenderer + its Vulkan layer): Guide
# on a controller, or Shift+Tab. Don't start Steam with -steamos3 or -gamepadui inside
# gamescope: in that mode the client leaves the in-game menu to gamescope.
#
# Where each part comes from:
#   Steam client  client-update.steamstatic.com, the stable arm64 channel
#                 (steam_client_linuxarm64), checked against the sha2 in Valve's
#                 manifest. It updates itself. Proprietary: Valve's Steam Subscriber
#                 Agreement applies, and it can't be redistributed.
#   Runtime       repo.steampowered.com/steamrt3c (the version armada pinned).
#   Proton        CachyOS proton-cachyos arm64 (ARM64EC FEX inside, so DXVK runs on the
#                 native Turnip and no x86 GPU driver is needed), sha512 from CachyOS.
#   Packages      Fedora: Xvfb for the client's first update, steam-devices for the
#                 controller udev rules (uinput, hidraw), and fex-emu + thunks +
#                 fex-emu-rootfs-fedora for x86/x86_64 Linux games. Pads Steam reads
#                 through hidraw (DualSense, Switch) also use CONFIG_HIDRAW and
#                 CONFIG_UHID in configs/nx809j.config.
set -euo pipefail

STEAM_CDN=https://client-update.steamstatic.com

RUNTIME_VER=3c.0.20260729.253765
RUNTIME_SHA256=d0e21db9538bcbdfa51b46f0acbba8a3dcbd6e5f345ae410a6b89d9b90b7d09e

PROTON_VER=11.0-20261005-slr
PROTON_DIST=proton-cachyos-$PROTON_VER-arm64
PROTON_SHA512=81ca1b66e841d8f33acee1b1425d4854e3a3245860a6273e12dee1342bddca9ba7cdea41362aca14e33e6da93e4f01d69d281f1c7c59e3f720f97d6299b1c0fa

# What the client needs from Fedora, beyond what the phone image has.
PACKAGES=(curl unzip xorg-x11-server-Xvfb xorg-x11-server-Xwayland gtk2 gdk-pixbuf2
          openal-soft cups-libs lsof nss libXScrnSaver mesa-vulkan-drivers vulkan-tools
          google-noto-sans-fonts google-noto-sans-cjk-fonts google-noto-color-emoji-fonts
          steam-devices fex-emu fex-emu-thunks fex-emu-rootfs-fedora erofs-fuse)

DRY=0 YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --yes) YES=1 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

CACHE=$HOME/.cache/nx809j-steam
STEAM=$HOME/.local/share/Steam
CLIENT_DIR=$STEAM/steamrtarm64
RUNTIME_DIR=$STEAM/steam-runtime-steamrt-arm64
PROTON_DIR=$STEAM/compatibilitytools.d/proton-cachyos-11.0-arm64
STEAM_MANIFEST=steam_client_linuxarm64

log() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }

# fetch <url> <file in cache> <algo> <hash>: keep a good copy, never keep a bad one.
fetch() {
  local url=$1 out=$CACHE/$2 algo=$3 sum=$4
  if [ -f "$out" ] && echo "$sum  $out" | "${algo}sum" -c --status; then
    return 0
  fi
  log "downloading $2"
  curl -fL --retry 10 --retry-delay 15 -C - -o "$out.part" "$url"
  echo "$sum  $out.part" | "${algo}sum" -c --status || {
    rm -f "$out.part"
    die "checksum mismatch for $url"
  }
  mv "$out.part" "$out"
}

# --- Checks. These only read. ---
[ "$(uname -m)" = aarch64 ] || die "not arm64, run this on the phone"
[ -r /etc/fedora-release ] || die "this script is for the Fedora root"
[ "$(getconf PAGESIZE)" = 4096 ] || die "page size is not 4096, FEX can't run x86 code on this kernel"
grep -qw atomics /proc/cpuinfo || die "no LSE atomics, the native client needs them"
[ "$(id -u)" != 0 ] || die "run as the desktop user, not root"
if pgrep -x steam >/dev/null; then
  die "Steam is running, close it first"
fi
avail=$(df --output=avail -BG "$HOME" | tail -1 | tr -dc 0-9)
[ "$avail" -ge 20 ] || die "only ${avail} GB free, need about 20 GB"

missing=()
for p in "${PACKAGES[@]}"; do
  rpm -q "$p" >/dev/null 2>&1 || missing+=("$p")
done

# From scratch: a stamp marks what this script made, anything else is not ours to touch.
foreign=()
if [ -e "$STEAM" ] && [ ! -f "$STEAM/.nx809j-stamp" ]; then foreign+=("$STEAM"); fi
if [ -e "$HOME/.steam" ] && [ ! -f "$STEAM/.nx809j-stamp" ]; then foreign+=("$HOME/.steam"); fi
[ ${#foreign[@]} = 0 ] || die "another install is here, move it away first: ${foreign[*]}"

echo "Steam for this phone. Still to do:"
[ ${#missing[@]} = 0 ] || echo "  dnf: install ${missing[*]}"
[ -x "$CLIENT_DIR/steam" ] || cat <<EOF
  Steam client (stable channel, whatever Valve serves today): 110 MB from $STEAM_CDN,
    and it then updates itself under Xvfb. Proprietary, Valve's agreement applies.
EOF
[ -d "$RUNTIME_DIR" ] || echo "  Steam runtime $RUNTIME_VER: 52 MB from repo.steampowered.com"
[ -d "$PROTON_DIR" ] || echo "  $PROTON_DIST: 356 MB from github.com/CachyOS/proton-cachyos"
echo "  $avail GB free."
[ "$DRY" = 0 ] || exit 0
if [ "$YES" = 0 ]; then
  read -r -p "Go ahead? [y/N] " answer
  [ "$answer" = y ] || [ "$answer" = Y ] || exit 1
fi

mkdir -p "$CACHE" "$STEAM"
exec > >(tee -a "$CACHE/install.log") 2>&1
touch "$STEAM/.nx809j-stamp"

if [ ${#missing[@]} != 0 ]; then
  log "installing packages"
  sudo dnf install -y "${missing[@]}"
  # steam-devices brings the uinput and hidraw rules: apply them without a reboot.
  sudo udevadm control --reload
  sudo udevadm trigger --subsystem-match=misc --subsystem-match=hidraw || true
fi

# Point FEX at Fedora's packaged x86_64 EROFS rootfs and thunks system-wide.
if [ -f /usr/share/fex-emu/RootFS/default.erofs ] && [ ! -f /usr/share/fex-emu/Config.json ]; then
  log "configuring FEX rootfs"
  sudo tee /usr/share/fex-emu/Config.json >/dev/null <<'EOF'
{
  "Config": {
    "RootFS": "/usr/share/fex-emu/RootFS/default.erofs",
    "ThunkHostLibs": "/usr/lib64/fex-emu/HostThunks",
    "ThunkGuestLibs": "/usr/share/fex-emu/GuestThunks"
  }
}
EOF
fi

# --- Steam runtime ---
if [ ! -d "$RUNTIME_DIR" ]; then
  fetch "https://repo.steampowered.com/steamrt3c/images/$RUNTIME_VER/steam-runtime-steamrt-arm64.tar.xz" \
    runtime-$RUNTIME_VER.tar.xz sha256 "$RUNTIME_SHA256"
  log "unpacking the Steam runtime"
  tar -xf "$CACHE/runtime-$RUNTIME_VER.tar.xz" -C "$STEAM"
fi
# steamwebhelper needs libibus from the runtime. Stays relative.
if [ ! -e "$STEAM/lib/aarch64-linux-gnu/libibus-1.0.so.5" ]; then
  target=$(ls "$RUNTIME_DIR"/steamrt3c_platform_*/files/lib/aarch64-linux-gnu/libibus-1.0.so.5.* | head -n1)
  mkdir -p "$STEAM/lib/aarch64-linux-gnu"
  ln -sfn "../../${target#"$STEAM/"}" "$STEAM/lib/aarch64-linux-gnu/libibus-1.0.so.5"
fi

# --- Steam client. The manifest is the source of the name and the hash. ---
if [ ! -x "$CLIENT_DIR/steam" ]; then
  log "resolving the current client from Valve's manifest"
  curl -fsSL --retry 5 -o "$CACHE/$STEAM_MANIFEST" "$STEAM_CDN/$STEAM_MANIFEST"
  block=$(grep -A4 '"bins_linuxarm64_linuxarm64"' "$CACHE/$STEAM_MANIFEST")
  zip=$(echo "$block" | sed -n 's/.*"file"[[:space:]]*"\([^"]*\)".*/\1/p')
  sum=$(echo "$block" | sed -n 's/.*"sha2"[[:space:]]*"\([^"]*\)".*/\1/p')
  [ -n "$zip" ] && [ -n "$sum" ] || die "can't read the client zip from Valve's manifest"
  log "client version $(sed -n 's/.*"version"[[:space:]]*"\([0-9]*\)".*/\1/p' "$CACHE/$STEAM_MANIFEST" | head -1)"
  fetch "$STEAM_CDN/$zip" "$zip" sha256 "$sum"
  unzip -q -o "$CACHE/$zip" -d "$STEAM"
  chmod +x "$CLIENT_DIR/steam"
fi
# 'root' matters: Steam runs ~/.steam/root/steam_msg.sh on errors.
mkdir -p "$HOME/.steam"
for link in steam:. root:. sdk32:linux32 sdk64:linux64 sdkarm64:linuxarm64 bin32:ubuntu12_32 bin64:ubuntu12_64; do
  [ -e "$HOME/.steam/${link%%:*}" ] || ln -sfn "../.local/share/Steam/${link##*:}" "$HOME/.steam/${link%%:*}"
done

# Without the .installed manifest the seed installs itself again at first start.
if [ ! -f "$STEAM/package/$STEAM_MANIFEST.installed" ] || [ ! -f "$CLIENT_DIR/steamui.so" ]; then
  log "letting the client update itself under Xvfb, up to 15 minutes"
  (cd "$CLIENT_DIR" && LD_LIBRARY_PATH="$CLIENT_DIR:$STEAM/lib/aarch64-linux-gnu" \
    timeout 900 xvfb-run -a "$CLIENT_DIR/steam" -exitsteam) || true
  if [ ! -f "$STEAM/package/$STEAM_MANIFEST.installed" ] || [ ! -f "$CLIENT_DIR/steamui.so" ]; then
    echo "warning: the client's update did not finish, it will try again at first start" >&2
  fi
fi

# --- Proton. Same internal name across updates, Steam stores it per game. ---
if [ ! -d "$PROTON_DIR" ]; then
  fetch "https://github.com/CachyOS/proton-cachyos/releases/download/cachyos-$PROTON_VER/$PROTON_DIST.tar.xz" \
    "$PROTON_DIST.tar.xz" sha512 "$PROTON_SHA512"
  log "unpacking Proton"
  mkdir -p "$STEAM/compatibilitytools.d"
  rm -rf "$STEAM/compatibilitytools.d/$PROTON_DIST"
  tar -xf "$CACHE/$PROTON_DIST.tar.xz" -C "$STEAM/compatibilitytools.d"
  cat > "$STEAM/compatibilitytools.d/$PROTON_DIST/compatibilitytool.vdf" <<'EOF'
"compatibilitytools"
{
  "compat_tools"
  {
    "proton-cachyos-arm64"
    {
      "install_path" "."
      "display_name" "Proton-CachyOS 11 (ARM64)"
      "from_oslist"  "windows"
      "to_oslist"    "linux"
    }
  }
}
EOF
  mv "$STEAM/compatibilitytools.d/$PROTON_DIST" "$PROTON_DIR"
fi

# --- Launcher ---
sudo tee /usr/local/bin/steam >/dev/null <<'EOF'
#!/bin/bash
# Native arm64 Steam, from scripts/install-steam.sh. The client is X11 only: it runs on
# Xwayland, and each game opens its own window. No gamescope.
STEAM="$HOME/.local/share/Steam"
CLIENT_DIR="$STEAM/steamrtarm64"
# The client's own dir first: its libvpx must shadow the system one.
export LD_LIBRARY_PATH="$CLIENT_DIR:$STEAM/lib/aarch64-linux-gnu"
if [ -z "${DISPLAY:-}" ]; then
  for s in /tmp/.X11-unix/X*; do
    [ -S "$s" ] && { export DISPLAY=":${s##*/X}"; break; }
  done
fi
# Steam writes Vulkan manifests for its overlay layer only for i386 and x86_64: on the
# Steam Frame gamescope draws the in-game menu. Without the arm64 one the overlay never
# hooks an arm64 game's (or Proton's DXVK) swapchain, and Guide in a game only blacks
# the window. Rewritten at every start, in case Steam cleans the folder.
LAYERS="${XDG_DATA_HOME:-$HOME/.local/share}/vulkan/implicit_layer.d"
mkdir -p "$LAYERS"
cat > "$LAYERS/steamoverlay_arm64.json" <<JSON
{
	"file_format_version" : "1.0.0",
	"layer" : {
		"name": "VK_LAYER_VALVE_steam_overlay_arm64",
		"type": "GLOBAL",
		"library_path": "$CLIENT_DIR/steamoverlayvulkanlayer.so",
		"api_version": "1.3.207",
		"implementation_version": "1",
		"description": "Steam Overlay Layer",
		"disable_environment": { "DISABLE_VK_LAYER_VALVE_steam_overlay_1": "1" },
		"enable_environment": { "ENABLE_VK_LAYER_VALVE_steam_overlay_1": "1" }
	}
}
JSON
# Steam finds its legacy module paths relative to the current directory.
cd "$CLIENT_DIR" || exit 1
exec "$CLIENT_DIR/steam" "$@"
EOF
sudo chmod 755 /usr/local/bin/steam
# The app icon: the client's own logo (Valve's file, so it isn't kept in this repo).
ICON_DIR=$HOME/.local/share/icons/hicolor/128x128/apps
mkdir -p "$ICON_DIR"
cp "$STEAM/public/steam_tray_posix.png" "$ICON_DIR/steam.png"
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/steam.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Steam
Icon=steam
Exec=/usr/local/bin/steam %U
Terminal=false
StartupWMClass=steam
Categories=Game;
MimeType=x-scheme-handler/steam;x-scheme-handler/steamlink;
EOF

log "done. Start it with: steam"
echo "Pick the tool per game under Properties > Compatibility: Proton-CachyOS 11 (ARM64)."
echo "In a game, Guide on a controller or Shift+Tab opens Steam's menu."
