#!/bin/bash
# Install Larks, LarksPhone's services and Larks's apps from a build of
# scripts/build-larks.sh against a Fedora sysroot, laid out as the RPMs
# (fedora/rpm/{larks,larks-phone,larks-apps}-nx809j.spec) lay them out.
# Until they are RPMs (phase 6 of the Fedora switch), files go straight in.
#
#   fedora/install-larks.sh STAGE [DESTDIR]
#     STAGE    build-larks.sh's output (STAGE=...), with larks/, larks-phone/
#              and apps/ in it
#     DESTDIR  root to install into (default /); run as root
set -euo pipefail
# The build belongs to the user who copied it: copies must not keep its owner
cp_tree() { cp -dR --preserve=mode,timestamps "$@"; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
F=$ROOT/fedora
ST=$(realpath "${1:?usage: $0 STAGE [DESTDIR]}")
D=${2:-}
[[ -d $ST/larks && -d $ST/larks-phone && -d $ST/apps ]] || { echo "no build in $ST" >&2; exit 1; }

# Larks (as fedora/rpm/larks-nx809j.spec)
s=$ST/larks
install -d "$D/usr/lib/larks" "$D/usr/bin"
rm -rf "$D/usr/lib/larks/"{native,shell,settings,polkit,mesa}
cp_tree "$s"/{native,shell,settings,polkit,mesa,source-commit} "$D/usr/lib/larks/"
ln -sfn ../lib/larks/settings/larks-settings "$D/usr/bin/larks-settings"
for b in larksctl larks-portal larks-polkit-agent; do
  ln -sfn "../lib/larks/native/$b" "$D/usr/bin/$b"
done
install -Dm644 "$s/portal/larks-polkit-agent.service" "$D/usr/lib/systemd/user/larks-polkit-agent.service"
install -Dm644 "$s/portal/larks-portal.service" "$D/usr/lib/systemd/user/larks-portal.service"
install -Dm644 "$s/portal/larks-portals.conf" "$D/usr/share/xdg-desktop-portal/larks-portals.conf"
install -Dm644 "$s/portal/larks.portal" "$D/usr/share/xdg-desktop-portal/portals/larks.portal"
install -Dm644 "$s/portal/org.freedesktop.impl.portal.desktop.larks.service" \
  "$D/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.larks.service"
[[ -e $D/etc/xdg/xdg-desktop-portal-wlr/Larks ]] ||
  install -Dm644 "$s/portal/xdg-desktop-portal-wlr-Larks" "$D/etc/xdg/xdg-desktop-portal-wlr/Larks"
p=$F/larks-nx809j
install -Dm644 "$p/nx809j-larks.service" "$D/usr/lib/systemd/system/nx809j-larks.service"
install -Dm644 "$p/nx809j-larks.tmpfiles" "$D/usr/lib/tmpfiles.d/nx809j-larks.conf"
install -Dm644 "$p/outputs.conf" "$D/usr/share/nx809j/outputs.conf"
install -Dm644 "$p/larks-session.target" "$D/usr/lib/systemd/user/larks-session.target"
install -Dm644 "$p/dev.larks.Settings.desktop" "$D/usr/share/applications/dev.larks.Settings.desktop"

# LarksPhone (as fedora/rpm/larks-phone-nx809j.spec): its services start at boot
cp_tree "$ST/larks-phone/usr" "$D/"
for f in $(cd "$ST/larks-phone" && find etc -type f); do
  [[ -e $D/$f ]] || install -Dm644 "$ST/larks-phone/$f" "$D/$f"  # keep edited configs
done
install -Dm644 "$F/larks-phone-nx809j/nx809j-sensors-hexagonrpcd.service" \
  "$D/usr/lib/systemd/system/nx809j-sensors-hexagonrpcd.service"
w=$D/usr/lib/systemd/system/multi-user.target.wants
install -d "$w"
for u in hapticd steinerd braun dmail nx809j-sensors-hexagonrpcd; do
  ln -sfn "../$u.service" "$w/$u.service"
done
w=$D/usr/lib/systemd/user/default.target.wants
install -d "$w"
for u in callaudio braun-loopback; do ln -sfn "../$u.service" "$w/$u.service"; done

# Larks's apps (as fedora/rpm/larks-apps-nx809j.spec)
cp_tree "$ST/apps/usr" "$D/"
w=$D/usr/lib/systemd/user/graphical-session.target.wants
install -d "$w"
for u in calls-ringer messages-notifier; do ln -sfn "../$u.service" "$w/$u.service"; done

if [[ -z $D ]]; then
  systemd-sysusers
  systemd-tmpfiles --create nx809j-larks.conf
  systemctl daemon-reload
fi
echo "installed from $ST into ${D:-/}"
