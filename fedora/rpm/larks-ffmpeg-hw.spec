# The phone's own video decoder (qcom_iris) as a program, for Files: an
# FFmpeg with nothing but the V4L2 wrappers for H.264 and HEVC, which only
# pass the stream on to the kernel, and what it takes to open files and
# scale pictures. Apart from Fedora's ffmpeg-free on purpose: with HEVC in the
# shared libavcodec, Firefox says it plays HEVC and then fails in its sandbox.
Name:           larks-ffmpeg-hw
Version:        9.0.3
Release:        1%{?dist}
Summary:        FFmpeg program for the phone's hardware video decoder
License:        LGPL-2.1-or-later
URL:            https://ffmpeg.org
Source0:        https://ffmpeg.org/releases/ffmpeg-%{version}.tar.xz
Patch1:         0001-avcodec-v4l2_m2m_dec-flush-on-seek-resume-after-LAST.patch
Patch2:         0002-avcodec-v4l2-know-10-bit-pictures-P010.patch
Patch3:         0003-avcodec-v4l2_buffers-keep-tv_usec-of-times-before-0-positive.patch
Patch4:         0004-avcodec-v4l2_m2m_dec-give-pictures-the-streams-rotation.patch
ExclusiveArch:  aarch64
BuildRequires:  gcc make kernel-headers

%description
Decodes H.264 and HEVC videos with the video hardware of the Nubia RedMagic
11 Pro for Larks's Files.

%prep
%autosetup -p1 -n ffmpeg-%{version}

%build
./configure --prefix=%{_prefix} --extra-cflags="%{optflags}" --extra-ldflags="%{build_ldflags}" --enable-pic \
  --disable-everything --disable-autodetect --disable-doc --disable-network \
  --disable-ffplay --disable-ffprobe --disable-stripping --enable-v4l2-m2m \
  --enable-decoder=h264_v4l2m2m,hevc_v4l2m2m --enable-parser=h264,hevc \
  --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb \
  --enable-demuxer=mov,matroska,mpegts,mpegps,avi,flv,h264,hevc \
  --enable-encoder=rawvideo,ppm --enable-muxer=rawvideo,image2pipe \
  --enable-protocol=file,pipe \
  --enable-filter=scale,format,fps,null,transpose,hflip,vflip,rotate
%make_build ffmpeg

%install
install -D -m 0755 ffmpeg %{buildroot}%{_libexecdir}/larks/ffmpeg-hw

%files
%license COPYING.LGPLv2.1
%{_libexecdir}/larks/ffmpeg-hw
