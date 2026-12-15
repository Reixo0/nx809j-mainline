# NX809J: builds a phone's voice call profile (voice.bin) from its own stock
# audio calibration (the ACDB in vendor) with larks-phone's voicegen and
# Qualcomm's open AudioReach graph services (ARGS). nx809j-firmware-import
# runs it at first boot on Linux-only phones; no vendor data is packaged.
# scripts/fedora-pkgs.sh sets Version and the larks-phone commit.
%global commit 0
%global args_commit 76d04ffb30caa1fe609b94f9f6081210cb962fc1
%global debug_package %{nil}
# Private libraries under libexec, found through LD_LIBRARY_PATH
%global __provides_exclude_from ^/usr/libexec/%{name}/.*$
%global __requires_exclude ^libar-.*$

Name:           nx809j-voicegen
Version:        0
Release:        1%{?dist}
Summary:        Voice call profile generator for the Nubia RedMagic 11 Pro (NX809J)
License:        MIT AND BSD-3-Clause
URL:            https://github.com/Reixo0/larks-phone
ExclusiveArch:  aarch64
Source0:        https://github.com/Reixo0/larks-phone/archive/%{commit}.tar.gz#/larks-phone-%{commit}.tar.gz
Source1:        https://github.com/Audioreach/audioreach-graphservices/archive/%{args_commit}.tar.gz#/audioreach-graphservices-%{args_commit}.tar.gz
BuildRequires:  gcc gcc-c++ make autoconf automake libtool glib2-devel pkgconf-pkg-config patchelf
Requires:       python3

%description
voicegen runs the open AudioReach graph services against a stand-in DSP, the
way Android's audio HAL starts a call, and voiceprofile.py turns what it
recorded into the kernel's voice call profile. nx809j-firmware-import uses it
with /usr/share/nx809j/voice.toml and the phone's own vendor partition.

%prep
%setup -q -n larks-phone-%{commit}
mkdir -p services/audio/voicegen/build/args
tar -C services/audio/voicegen/build/args --strip-components=1 -xzf %{SOURCE1}

%build
cd services/audio/voicegen
# The Makefile's ARGS step (it would clone them), from the tarball instead
# with plain flags, as on the workstation: Fedora's hardening flags break its
# tools' links and none of it is a system library
unset CFLAGS CXXFLAGS LDFLAGS
(cd build/args && autoreconf -fi && ./configure --with-dummy_diag --without-cutils \
  --with-syslog --without-ats_transport_tcp_ip &&
  # Parts of ARGS force-include glib.h without asking for its path
  g=$(pkg-config --cflags glib-2.0) &&
  make %{?_smp_mflags} CFLAGS="-g -O2 -I$PWD/../../host -Wno-error $g" CXXFLAGS="-g -O2 $g")
make

%install
d=%{buildroot}/usr/libexec/%{name}
cd services/audio/voicegen
install -Dm755 voiceprofile.py $d/voiceprofile.py
install -m644 audioreach.py $d/audioreach.py
install -Dm755 build/voicegen $d/build/voicegen
install -Dm755 build/lib/libar-gpr.so.1 $d/build/lib/libar-gpr.so.1
# voiceprofile.py looks for ARGS' libraries where they were built
for l in gsl acdb ar_osal ar_util spf; do
  install -d $d/build/args/$l/.libs
  cp -P build/args/$l/.libs/*.so* $d/build/args/$l/.libs/
done
# libtool's build-folder runpaths: the libraries are found through
# LD_LIBRARY_PATH (voiceprofile.py sets it)
find $d -type f \( -name '*.so*' -o -name voicegen \) -exec patchelf --remove-rpath {} \;
install -Dm644 LICENSE %{buildroot}%{_licensedir}/%{name}/LICENSE
install -m644 build/args/LICENSE %{buildroot}%{_licensedir}/%{name}/LICENSE.ARGS

%files
/usr/libexec/%{name}
%{_licensedir}/%{name}
