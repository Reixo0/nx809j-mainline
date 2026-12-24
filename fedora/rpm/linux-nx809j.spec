# NX809J: mainline kernel for the Nubia RedMagic 11 Pro, built by
# scripts/build.sh from https://github.com/Reixo0/linux (branch nx809j) and
# packed into kernel.tar.gz by scripts/fedora-pkgs.sh, which also sets Version
# and krel.
#
# Image and DTB stay in /usr/lib/modules/<krel> (RPM has no business on the
# FAT ESP); %%posttrans copies them to /boot/nx809j, where systemd-boot loads
# them, and adds the loader entry on first install.
#
# Install-only, like Fedora's kernel: dnf keeps the last three. On Linux-only
# phones (/etc/nx809j/single-boot) /boot is on the root file system and each
# kernel gets its own systemd-boot entry through kernel-install, so the older
# ones stay in the menu as backups (scripts/make-fedora-image.sh SINGLE_BOOT=1
# writes /etc/kernel/{install.conf,cmdline,devicetree,entry-token}).
%global krel 0
# Release: never raise it for the same krel. Install-only packages go in side
# by side, and two with one krel own the same files, so dnf refuses the whole
# update. A changed package needs a new krel: a kernel commit, whose count
# scripts/copr-release.sh puts in the name.
%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none

Name:           linux-nx809j
Version:        0
Release:        2%{?dist}
Summary:        Mainline Linux for the Nubia RedMagic 11 Pro (NX809J)
License:        GPL-2.0-only
URL:            https://github.com/Reixo0/linux
ExclusiveArch:  aarch64
AutoReqProv:    no
Source0:        kernel.tar.gz
Source1:        nx809j.conf
Provides:       installonlypkg(kernel)
Requires:       kmod
Requires(posttrans): coreutils kmod
Requires(preun): systemd
# The Adreno 840 microcode (xz-compressed: the kernel reads it so)
Recommends:     qcom-firmware

%description
Kernel image, device tree and modules for the Nubia RedMagic 11 Pro. The
phone's own firmware is not here: firmware/nx809j-firmware.sh copies it from
Android.

%prep
%setup -q -c

%build

%install
m=%{buildroot}/usr/lib/modules/%{krel}
install -d %{buildroot}/usr/lib/modules
cp -dR --preserve=mode,timestamps lib/modules/%{krel} %{buildroot}/usr/lib/modules/
rm -f $m/build $m/source
install -m644 Image $m/
# Where kernel-install's 90-loaderentry looks for /etc/kernel/devicetree
install -Dm644 kaanapali-nubia-nx809j.dtb $m/dtb/qcom/kaanapali-nubia-nx809j.dtb
install -m644 config $m/config
echo %{name} > $m/pkgbase
# Per version: install-only packages must not share files that change
install -m644 %{SOURCE1} $m/nx809j-entry.conf

%posttrans
depmod -a %{krel}
m=/usr/lib/modules/%{krel}
if [ -e /etc/nx809j/single-boot ]; then
  # /boot is a folder on the root file system, not a separate ESP
  SYSTEMD_RELAX_ESP_CHECKS=1 SYSTEMD_RELAX_XBOOTLDR_CHECKS=1 \
    kernel-install --boot-path=/boot add %{krel} $m/Image
  sync -f /boot
elif [ -d /boot ]; then
  mkdir -p /boot/nx809j
  for f in Image dtb/qcom/kaanapali-nubia-nx809j.dtb; do
    b=${f##*/}
    cp $m/$f /boot/nx809j/.$b.new && mv -f /boot/nx809j/.$b.new /boot/nx809j/$b
  done
  # The entry is the user's once there: kernel options get edited
  if [ ! -e /boot/loader/entries/nx809j.conf ]; then
    mkdir -p /boot/loader/entries
    cp $m/nx809j-entry.conf /boot/loader/entries/nx809j.conf
  fi
  sync -f /boot/nx809j/Image
fi

%preun
# Runs only when this version goes (dnf drops the oldest of three)
if [ -e /etc/nx809j/single-boot ]; then
  SYSTEMD_RELAX_ESP_CHECKS=1 SYSTEMD_RELAX_XBOOTLDR_CHECKS=1 \
    kernel-install --boot-path=/boot remove %{krel} || :
fi

%files
/usr/lib/modules/%{krel}
