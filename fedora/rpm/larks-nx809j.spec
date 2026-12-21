# Larks, cross-built by scripts/build-larks.sh (SYSROOT= a Fedora sysroot)
# from https://github.com/Reixo0/larks and packed into larks.tar.gz by
# scripts/fedora-pkgs.sh, which also sets Version. The session runs on tty1 from nx809j-larks.service, adapted from LarksPhone
# (devices/nx809j, MIT).
%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none

Name:           larks-nx809j
Version:        0
Release:        1%{?dist}
Summary:        Larks, a Wayland compositor and mobile shell, for the NX809J
License:        GPL-3.0-or-later
URL:            https://github.com/Reixo0/larks
ExclusiveArch:  aarch64
# Flutter's bundled libraries would turn into provides
AutoReqProv:    no
Source0:        larks.tar.gz
Source1:        nx809j-larks.service
Source2:        nx809j-larks.tmpfiles
Source3:        outputs.conf
Source4:        larks-session.target
Source5:        dev.larks.Settings.desktop
Provides:       larks
# Larks was called Denial until 2026-12-14: replace the old package on upgrade.
Obsoletes:      denial-nx809j
Provides:       denial-nx809j = %{version}-%{release}
Requires:       nx809j-device systemd-pam libinput libseat wayland-utils
Requires:       xorg-x11-server-Xwayland polkit mesa-dri-drivers mesa-libEGL mesa-libgbm
Requires:       libdrm libxkbcommon xkeyboard-config gtk3 zenity rtkit ddcutil
Requires:       xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr
Requires:       google-noto-sans-fonts google-noto-color-emoji-fonts
Requires:       google-noto-sans-cjk-fonts dejavu-sans-fonts liberation-fonts
Requires(post): systemd

%description
Larks, a Wayland compositor and mobile shell, set up for the Nubia RedMagic
11 Pro.

%prep
%setup -q -c

%build

%install
d=%{buildroot}
install -d $d/usr/lib/larks $d/usr/bin
cp -dR --preserve=mode,timestamps native shell settings polkit mesa source-commit $d/usr/lib/larks/
ln -s ../lib/larks/settings/larks-settings $d/usr/bin/larks-settings
for b in larksctl larks-portal larks-polkit-agent; do
  ln -s ../lib/larks/native/$b $d/usr/bin/$b
done
# The keyboard languages that come with Larks (English is in larksd).
install -Dm644 keyboard/languages/es.dkl $d/usr/share/larks/keyboard/languages/es.dkl
install -Dm644 portal/larks-polkit-agent.service $d/usr/lib/systemd/user/larks-polkit-agent.service
install -Dm644 portal/larks-portal.service $d/usr/lib/systemd/user/larks-portal.service
install -Dm644 portal/larks-portals.conf $d/usr/share/xdg-desktop-portal/larks-portals.conf
install -Dm644 portal/larks.portal $d/usr/share/xdg-desktop-portal/portals/larks.portal
install -Dm644 portal/org.freedesktop.impl.portal.desktop.larks.service \
  $d/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.larks.service
install -Dm644 portal/xdg-desktop-portal-wlr-Larks $d/etc/xdg/xdg-desktop-portal-wlr/Larks
install -Dm644 %{SOURCE1} $d/usr/lib/systemd/system/nx809j-larks.service
install -Dm644 %{SOURCE2} $d/usr/lib/tmpfiles.d/nx809j-larks.conf
install -Dm644 %{SOURCE3} $d/usr/share/nx809j/outputs.conf
install -Dm644 %{SOURCE4} $d/usr/lib/systemd/user/larks-session.target
install -Dm644 %{SOURCE5} $d/usr/share/applications/dev.larks.Settings.desktop

%post
systemd-tmpfiles --create nx809j-larks.conf >/dev/null 2>&1 || :
# Replacing denial-nx809j (Larks's old name): carry over the shell service's
# enablement and local drop-ins (the image's 10-user.conf sets the user).
if [ $1 -eq 1 ]; then
  o=/etc/systemd/system/nx809j-denial.service.d n=/etc/systemd/system/nx809j-larks.service.d
  if [ -d $o ] && [ ! -e $n ]; then
    cp -a $o $n
    # Drop-ins may name the old binary and paths (e.g. an ExecStart override).
    find $n -type f -name '*.conf' -exec sed -i \
      -e 's#/usr/lib/denial/#/usr/lib/larks/#g' -e 's#deniald#larksd#g' \
      -e 's#Denial#Larks#g' {} + 2>/dev/null || :
  fi
  if systemctl -q is-enabled nx809j-denial.service 2>/dev/null; then
    systemctl enable nx809j-larks.service >/dev/null 2>&1 || :
  fi
  # The polkit agent was enabled per user under denial-session.target.
  systemctl --global enable larks-polkit-agent.service >/dev/null 2>&1 || :
fi

%posttrans
# Once denial-nx809j is gone, drop its leftover enable link.
if [ ! -e /usr/lib/systemd/system/nx809j-denial.service ]; then
  rm -f /etc/systemd/system/multi-user.target.wants/nx809j-denial.service
fi

%files
/usr/lib/larks
/usr/share/larks/keyboard
/usr/bin/larks-settings
/usr/bin/larksctl
/usr/bin/larks-portal
/usr/bin/larks-polkit-agent
/usr/lib/systemd/user/larks-polkit-agent.service
/usr/lib/systemd/user/larks-portal.service
/usr/lib/systemd/user/larks-session.target
/usr/share/xdg-desktop-portal/larks-portals.conf
/usr/share/xdg-desktop-portal/portals/larks.portal
/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.larks.service
%config(noreplace) /etc/xdg/xdg-desktop-portal-wlr/Larks
/usr/lib/systemd/system/nx809j-larks.service
/usr/lib/tmpfiles.d/nx809j-larks.conf
%dir /usr/share/nx809j
/usr/share/nx809j/outputs.conf
/usr/share/applications/dev.larks.Settings.desktop
