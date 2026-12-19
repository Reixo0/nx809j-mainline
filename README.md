# Mainline Linux on the Nubia RedMagic 11 Pro (NX809J)

Fedora with a mainline kernel and the [Larks](https://github.com/Reixo0/larks)
phone shell on the RedMagic 11 Pro: a phone you use every day, that also runs
Android apps (LarksDroid), Steam games and a desktop on an external display.

SoC: Snapdragon 8 Elite Gen 5, upstream **Kaanapali** (SM8850), downstream
`canoe`. Panel: BF375 Raydium RM692H5, 1216×2688, DSC command mode, up to 144 Hz.

It is early work by one person: most of the phone works (see the
[status](#status) below), some things are rough, and installing it can go
wrong. Keep backups.

## Install

Two ways, both need an unlocked bootloader, firmware base REDMAGICOS 11.0.18
and Canoe's Super Fastboot:

- **Linux only:** Linux replaces Android, its data partition becomes Linux's.
  Follow [INSTALL-single-boot.md](INSTALL-single-boot.md). Prebuilt images are
  not published yet; `scripts/make-fedora-image.sh` builds them
  (`SINGLE_BOOT=1`).
- **Next to Android:** Android stays the default and Linux starts from the
  Canoe boot menu or a "reboot to Linux" in either system. How it fits
  together: [uefi/README.md](uefi/README.md#dual-boot-with-canoe). There is no
  step-by-step guide for this one.

Updates come as Fedora packages from the
[nx809j COPR repository](https://copr.fedorainfracloud.org/coprs/reixo/nx809j/):
the kernel, the device files, Larks and its apps. `dnf upgrade` keeps the last
three kernels, each with its own entry in the boot menu.

Android's firmware stays on the phone and Linux only reads it: at first boot
Linux imports what it needs (Wi-Fi, modem, audio DSP, cameras, the voice
profile) from the phone's own partitions. None of it is in this repository.

## Status

What works on the current kernel. "Untested" means nobody has tried it yet,
not that it is known broken.

### Boot
- [x] Mu-Silicium (UEFI) and systemd-boot start Linux, from `boot_a` (Linux
  only) or through Canoe's `linux-abl` entry (next to Android), which sets up
  KeyMint for the fingerprint
- [x] The kernel takes over the bootloader's picture without a blank
  (patches 0253-0258); quiet boot, only systemd's status lines
- [x] `reboot bootloader` / `recovery` reach the bootloader (patch 0122)
- [x] Crash logs survive a reset (ramoops), a hung system leaves a panic dump

### Display and graphics
- [x] MSM DRM with `panel-raydium-rm692h5` (DSC), brightness, blank/unblank
- [x] 60, 90, 120 and 144 Hz, switched live without a modeset (patches
  0060-0066, 0299): 144 Hz while touched or scrolling, 60 Hz when still or
  playing video
- [x] GPU: Adreno 840, Mesa freedreno GLES 3.2 and Turnip Vulkan 1.4
- [x] External display over USB-C: DisplayPort alternate mode with audio
  (patches 0219-0221, 0226-0228)

### Video
- [x] Hardware video decoding (iris, patches 0261-0295): H.264 and HEVC
  through V4L2 and our FFmpeg/VA-API packages, and for Android apps; about
  20 % less power than software decoding
- [x] YouTube fullscreen at about 1.4 W (stock Android: about 1.3 W)

### Input
- [x] Touchscreen: Synaptics S3910 on SPI, multitouch
- [x] Buttons: power, volume, game mode slider (its action is set in Phone
  Settings: flashlight, camera or an app)
- [x] Shoulder triggers: two AW96205 capacitive sensors, one gamepad
- [x] Haptics: AW86938 with the stock clicks (patches 0327-0328)
- [x] Fingerprint (Goodix ultrasonic, under the screen): enrol and unlock
  through Android's own trusted app, as fast as on Android (patches
  0229-0230, 0341, 0346-0347). Only when booted through Canoe's `linux-abl`
  entry or from `boot_a`, where the bootloader sets up KeyMint

### Sleep and power
- [x] s2idle with Wi-Fi kept connected (CESTA holds the link, patches
  0304-0345): woken by Wi-Fi packets, calls, messages, alarms, Bluetooth and
  the power key. Overnight about 1.5 % an hour with Wi-Fi on
- [x] Memory follows the load (LLCC bandwidth monitor, patches 0344-0345)
- [x] Battery and charging (battmgr), cpufreq up to 4.61 GHz, thermal
  throttling
- [x] Fan and liquid cooling pump, as thermal cooling devices; CPU, GPU and
  fan follow the case temperature with stock Android's steps (patches 0359, 0363, 0366)
- [x] Case, crystal and camera-flash thermistors as thermal zones (PMIC5 Gen4
  ADC, patches 0348-0358)
- [ ] Deep CPU idle while awake: stable for minutes, but disabled (costs more
  than it saves with the menu governor, and was linked to resets)
- [ ] CX collapse in sleep with Wi-Fi on (the Wi-Fi chip holds its clock)

### Audio
- [x] Speakers: two AW88461 amplifiers with the stock tuning
- [x] Microphones: bottom mic and headset mic
- [x] Headphones (3.5 mm, HiFi mode) and headsets, with the jack switch and
  headset buttons; outputs switch on plug and unplug
- [x] Earpiece in calls
- [x] Per-kind volume (media, notifications, ringtone, alarm, calls)
- [x] USB audio and Bluetooth audio (A2DP, AAC)

### Connectivity
- [x] Wi-Fi: Qualcomm "peach" (WCN7880) with ath12k, about 475/280 Mbit/s;
  wake-on-WLAN
- [x] Bluetooth (the combo's Brahma half, as a WCN7860), links kept across
  sleep
- [x] Modem: LTE and 5G NR, mobile data through IPA v5.5
- [x] Voice calls with speech both ways, SMS (receiving tested; sending
  untested on purpose)
- [x] GNSS (QMI LOC through geoclue)
- [x] NFC: ST54L over I2C (patches 0248-0251, 0303), used by Android apps
- [x] USB-C: device and host mode on its own, USB 3 at 10 Gbit/s
- [ ] Modem crash recovery: restarting the modem resets the phone, so a
  crashed modem stays down until reboot (you get a notification)

### Cameras
- [x] All four cameras with Android's stock
  tuning (colour, white balance, lens shading), photos and preview, autofocus
  on the main camera
- [ ] Preview noise in the dark; ultrawide colours less saturated than the
  main camera

### Lights and extras
- [x] Nine RGB lights (AW22127): logo, game mode, triggers, fan zones, each on
  its own, with effects per event (notifications, calls, charging)
- [x] Rear flash (warm and cool LEDs) as a flashlight
- [x] CDSP and the NPU (patch 0326)
- [ ] IR blaster: the driver works, not enabled yet

### Software
- [x] Larks phone shell, its apps, Phone Settings
- [x] Android apps in LarksDroid, with camera, GPS, sensors, notifications,
  audio roles and hardware video
- [x] Steam through FEX (x86 games) and Turnip, with a game menu

## Repository layout

| Path | What |
|---|---|
| `linux/` | Kernel checkout (its own git repo, not in this repo): the `nx809j` branch of [Reixo0/linux](https://github.com/Reixo0/linux), based on `next-20261022`. A rebase onto `next-20261215` is in testing on `nx809j-next1215` |
| `patches/` | That branch exported with `git format-patch` |
| `configs/nx809j.config` | Kconfig fragment merged over arm64 `defconfig` |
| `device/` | The phone's own files (`device/rootfs`: services, sleep handling, modem and audio setup, udev rules, UCM); see [device/README.md](device/README.md) |
| `audio/topology/` | AudioReach topology (DSP graph), built by `scripts/build-topology.sh` |
| `fedora/` | RPM specs (kernel, device files, Larks, voice profile generator, codecs and tools), COPR build scripts |
| `uefi/` | Mu-Silicium build and the dual-boot setup with Canoe; see [uefi/README.md](uefi/README.md) |
| `firmware/` | How the phone's firmware is found and copied; see [firmware/README.md](firmware/README.md) |
| `INSTALL-single-boot.md` | Linux-only install guide |
| `RELEASE.md` | What must happen before images are published |
| `scripts/build.sh` | Kernel build: `config` / `kernel` / `dtbs` / `modules` / `all` (clang, `LLVM=1`) |
| `scripts/make-fedora-image.sh` | Build the Fedora images (`SINGLE_BOOT=1` for one `userdata.img`) |
| `scripts/fedora-pkgs.sh`, `scripts/copr-release.sh` | Build the packages and release them to COPR |
| `scripts/build-larks.sh` | Build Larks and its sister projects for the packages |
| `scripts/install-device-files.sh` | Install `device/rootfs`, firmware and modules into a root file system |
| `scripts/dump-phone.sh`, `scripts/split-dtbs.py`, `scripts/compare-regulators.py` | Bring-up tools: dump the phone from Android, split vendor DTBs, compare regulators |
| `dump/` | Device dumps, **private** (IMEI, keys, vendor files). Not in git |
| `shim/`, `probe/`, `initramfs/`, `scripts/mkboot.sh`, `scripts/boot.sh` | The first boot path through `boot.img` (see History); kept for reference |

## Building

Host tools: clang/LLVM, `dtc`, `adb`/`fastboot`, Python 3. The kernel:

```bash
git clone --depth=1 -b nx809j https://github.com/Reixo0/linux linux
scripts/build.sh
```

The branch already carries all of `patches/`. To apply them to your own
linux-next checkout instead (they are made against `next-20261022`):

```bash
git -C linux switch -c nx809j next-20261022 && git -C linux am ../patches/*.patch
```

Packages and images: `scripts/fedora-pkgs.sh`, then
`scripts/make-fedora-image.sh` (see the comments at the top of each). The
firmware comes from the phone itself and is not redistributable.

## History

The port started in October 2026 with a `boot.img` in `boot_a` and a boot
shim (`shim/`), because the stock bootloader passed its own device tree and
`fastboot boot` never reached the kernel. Since November Linux starts through
the Mu-Silicium UEFI port instead, and the shim and probes are no longer used.
Arch Linux ARM and postmarketOS were dropped for Fedora on 2026-11-20. The
shell started as a fork of Denial and was renamed Larks in December 2026.

### Notes from the first boots (October 2026)

- **Boot path:** the stock fastboot refuses `boot`; use the efisp/gbl-chainload
  superfastboot (vol-up during boot). Header v2 images are rejected with
  `Failed to load/authenticate boot image: Invalid Parameter`, so images are
  header v4 with the DTB appended to `Image.gz` (same layout Mu-Silicium uses on
  the OnePlus 15, which has the same msm-id/board-id). ABL still pulls in
  `vendor_boot` from the partition: its ramdisk, cmdline and bootconfig get
  merged with ours, hence `rdinit=/nx809j-init` and busybox under `/nx809j/`.
  Our files went missing from that merged ramdisk (no error logged), so the
  bring-up initramfs is **built into the kernel** (`scripts/mkinitramfs.sh`,
  `CONFIG_INITRAMFS_SOURCE`); the boot.img ramdisk is just a copy.
- **Logs:** init echoes to the kernel log too. `panic=10` makes panics warm-
  reboot so RAM (pstore) survives; a long power press often loses it.
- **`fastboot boot` is a dead end here:** a probe that only does a PSCI reset
  hangs on the logo, so superfastboot never hands control to the kernel.
  Testing moves to writing `boot_a` (probes in `probe/`, built by
  `probe/build.sh <name>`), restoring `dump/partitions/boot_a.img` after.
- **Normal boot path works, but ABL passes the downstream DTB** from
  `vendor_boot` in x0 and ignores the one appended to the kernel (proven
  with probes). Hence `shim/`: it merges `/memory` reg and `/chosen`
  initrd/kaslr/rng from ABL's DTB into our embedded one, then jumps to Linux
  at +2 MiB. Shim failure = PSCI reset (boot loop). `SHIM=shim-off` builds a
  variant that powers off after a successful merge.
- **Flash/restore** from superfastboot: `fastboot flash boot_a out/boot.img`,
  restore with `fastboot flash boot_a dump/partitions/boot_a.img`.
- **Failed loads disable slot a.** Recovery, by hand from superfastboot:
  `fastboot set_active a`, then `fastboot reboot`. Never activate slot b:
  it has never booted and runs its own, possibly older, `abl_b`.
- **Display:** `simple-framebuffer` (cont-splash at `0xfc800000`) until MSM DRM
  takes over with the RM692H5 driver. The panel decodes DSC with its own
  config (page `0xd2`); RC range 0 is patched to the VESA value the kernel
  encoder uses, otherwise the picture is corrupted.
- **UART:** `uart7` is kept as in QRD; no known accessible test points yet.
- **Disabled for now:** CDSP, SD controller, flash LED, RGB PWM LED.
- **GPU:** with CLX on, the GMU used to time out on its first GX power vote.
  The cause was rpmhpd pinning the gfx/gmxc rails at their top level until
  sync_state (which never came, partly because upstream placed the GMU at
  0x3d6c000 instead of 0x3d37000): patches 0027-0028 from the iceland queue
  fix both, and the GPU now runs with the upstream CLX and limits tables.
- **Wi-Fi wake-on-packet:** the firmware side works (`iw phy phy0 wowlan enable
  magic-packet patterns <mac>`: it keeps the link through s2idle, offloads
  ARP/NS/GTK and reports `WOW_REASON_PATTERN_MATCH_FOUND`), but the SoC does
  not wake: PCIe WAKE# (GPIO 104), the downstream "dev SOL" GPIO 205 and GPIO 19
  stay quiet. The PCIe link stays up in s2idle, so the chip signals in-band
  (MSI), which is not a wakeup source; Android takes the link down instead.
- **Reserved GPIOs:** 40-43, 74, 119-120, 144-147 (from downstream
  `qcom,gpios-reserved`). Touching them crashes the device.

## Credits

- Doctor Logix's [linux-perpetua](https://github.com/denialwm/linux-perpetua)
  for the cameras, fan ramp, haptics, CPU passive cooling, the Goodix
  fingerprint control driver and finger detection in raw touch frames, and
  [Larks](https://github.com/Reixo0/larks),
  [LarksPhone](https://github.com/Reixo0/larks-phone) and
  [larks-apps](https://github.com/Reixo0/larks-apps) for the shell, device
  services and apps. larks-apps is under the Sustainable Use License: free,
  non-commercial distribution only.
- Bluetooth (patches 0022-0025): WCN7860 support by Victor Fuentes from the OnePlus 15
  "infiniti" mainline series, and fixes by Joonhoe Kim and mzak, as carried in
  [iceland-linux](https://github.com/mzakamin-hub/iceland-linux) (OnePlus Pad 4 mainline,
  same SoC). Applied unchanged with their authorship.
- Suspend (patches 0033-0039): Kaanapali GDSC retention and clock fixes by
  Krishna Chaitanya Chundru and Qiang Yu (Qualcomm), Victor Fuentes, Joonhoe
  Kim and mzak, from the same queue.
- USB (patches 0041-0057): the Kaanapali USB3/DP PHY and qmp-combo fixes,
  pmic_glink and UCSI fixes, eUSB2 repeater/PHY and dwc3/f_ncm fixes by
  Victor Fuentes, Joonhoe Kim, mzak, Oleg Keri, David Vornholt, Rahul Pon,
  and Elson Serrao, Krishna Kurapati and Uttkarsh Aggarwal (Qualcomm), from
  the same queue.
- Display (patches 0060-0064): the DSI PLL lock fix by Dmitry Baryshkov
  (Qualcomm) and DPU/dispcc fixes by Victor Fuentes and mzak, from the same
  queue.
- Microphone and codec (patches 0074-0087): WCD939x, MBHC, SoundWire and TX
  macro fixes by mzak and Victor Fuentes, and q6apm fixes by Shawn Guo,
  Andrey Karelin and Birk Skyum, from the same queue.
- Headset jack (patches 0104-0105): the USB-SS headset jack register
  sequences and the swap with the mic bias off follow Qualcomm's downstream
  wcd939x-i2c and wcd-mbhc drivers, as published in OnePlus's kernel sources.
- Headphones (patches 0089-0093): HPH PCM mode for the RX macro, WCD939x and
  SoundWire, and MBHC fixes, from the KONKR Pocket FIT Elite (SM8750) port and
  Anze, as carried in [Armbian](https://github.com/armbian/build)'s sm8750
  patches. Applied with their authorship; the WCD939x one adapted to this tree.
- Speakers (patches 0067-0072): the AW88461 driver by Xu Qianhui from the
  [Lenovo Legion Y700 Gen 4 port](https://github.com/xiaquwan1001/lenovo-legion-y700-gen4-tb322fc-elden-linux),
  and Kaanapali MI2S/APM fixes by Victor Fuentes from the OnePlus 15 series. The
  topology is based on his OnePlus 15 one.
- GPU (patches 0027-0032): the rpmhpd clamp fix by Oleg Keri, the GMU address
  fix by map220v and A8xx/Adreno fixes by mzak, Mohammed AlHashim and Michael
  Burch, from the same queue (which carries the OnePlus 15
  [infiniti-mainline](https://github.com/infiniti-mainline/linux) series).
- Modem (patches 0110-0113): the Kaanapali modem binding and DT node by Victor
  Fuentes, and QRTR fixes by mzak and Joonhoe Kim, from the same queue. The
  Kaanapali IPA settings (patches 0114-0121) follow Qualcomm's downstream
  dataipa driver (tag LA.VENDOR.16.2.6.r1-10900-kaanapali.0 on CodeLinaro).
- Boot takeover, PCIe in suspend and fixes (patches 0242-0243, 0253-0259,
  0282-0286): Doctor Logix, from
  [linux-perpetua](https://github.com/denialwm/linux-perpetua).
- Video decoding (patches 0261-0295): the Kaanapali iris support by Vikash
  Garodia, fixes by Wangao Wang, Vishnu Reddy, Jorge Ramirez-Ortiz and
  Venkata Siva Pavan Kumar Venkatapatigari (Qualcomm), Victor Fuentes,
  mzak, Joonhoe Kim and Xilin Wu.
- Sleep with Wi-Fi held (patches 0304-0305): the CESTA resource manager
  driver by Maulik Shah (Qualcomm).
- Thermistors (patches 0348-0354): the PMIC5 Gen4 ADC series (v2) by Jishnu
  Prakash and Anjelique Melendez (Qualcomm), from the mailing list.

## License

GPL-2.0 (see `LICENSE`), matching the kernel the patches target. The shim
links the kernel's dual-licensed libfdt.
