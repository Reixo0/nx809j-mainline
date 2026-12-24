# Larks's phone apps, cross-built by scripts/build-larks.sh from
# https://github.com/Reixo0/larks-apps and packed into apps.tar.gz by
# scripts/fedora-pkgs.sh, which also sets Version. Named larks-* in /usr/bin ("settings" and
# "camera" are too generic for a system path); Messages stays "messages".
%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none

Name:           larks-apps-nx809j
Version:        0
Release:        1%{?dist}
Summary:        Larks's Camera, Sensors, Phone Settings, Calls, Messages, Markup, Files and Gallery apps
License:        LicenseRef-Sustainable-Use-1.0 AND Apache-2.0 AND OFL-1.1
URL:            https://github.com/Reixo0/larks-apps
ExclusiveArch:  aarch64
AutoReqProv:    no
Source0:        apps.tar.gz
# Larks was called Denial until 2026-12-14: replace the old package on upgrade.
Obsoletes:      denial-apps-nx809j
Provides:       denial-apps-nx809j = %{version}-%{release}
Requires:       larks-phone-nx809j larks-nx809j mesa-vulkan-drivers vulkan-loader
Requires:       pipewire pipewire-utils sound-theme-freedesktop
# Files: archives, video thumbnails, file types
Requires:       zip unzip tar ffmpeg-free glib2 poppler-utils alsa-lib pipewire-alsa
Requires:       larks-ffmpeg-hw

%description
Larks's Camera, Sensors, Phone Settings, Calls, Messages, Markup, Files and Gallery apps for the
Nubia RedMagic 11 Pro.

%prep
%setup -q -c

%build

%install
cp -dR --preserve=mode,timestamps usr %{buildroot}/
w=%{buildroot}/usr/lib/systemd/user/graphical-session.target.wants
install -d $w
for u in calls-ringer messages-notifier; do ln -s ../$u.service $w/$u.service; done
cd %{buildroot}
find . -mindepth 1 \( -type f -o -type l \) -printf '"/%%P"\n' > %{_builddir}/files.list
find . -mindepth 1 -type d -printf '/%%P\n' | while read -r d; do
  rpm -qf --quiet "$d" 2>/dev/null || echo "%%dir \"$d\""
done >> %{_builddir}/files.list

%files -f %{_builddir}/files.list
