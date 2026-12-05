#!/usr/bin/env bash
# Print the phone's firmware files for the rootfs, one per line, as
# "<path under /usr/lib/firmware>:<source file>". Used by
# scripts/install-device-files.sh (any rootfs directory).
#
# Sources: out/firmware (scripts/pack-firmware.py, from the phone's firmware
# partitions), the private dump/ (Wi-Fi/BT, modem extras, speaker tuning) and
# our audio topology. The Adreno 840 microcode (qcom/gen80200_*) comes from
# the distribution's linux-firmware-qcom package. On the phone itself,
# firmware/nx809j-firmware.sh does the same from Android.
#
# With "share" as the argument, prints what goes under /usr/share/qcom instead,
# "<path under /usr/share/qcom>:<source file>": the ADSP's voice modules.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
FW=$ROOT/out/firmware/lib/firmware
DEV=qcom/kaanapali/nubia/nx809j

if [[ ${1:-} == share ]]; then
  # Served to the ADSP's audio PD by nx809j-audio-hexagonrpcd.service
  DSP=$ROOT/dump/firmware/vendor_dsp/adsp
  (cd "$DSP" && find . -maxdepth 1 -type f -printf '%f\n' | sort) | while read -r f; do
    echo "kaanapali/Nubia/NX809J-audio/dsp/adsp/$f:$DSP/$f"
  done
  exit 0
fi

files="$DEV/gen80200_zap.mbn
  $DEV/adsp.mbn $DEV/adsp_dtb.mbn $DEV/cdsp.mbn $DEV/cdsp_dtb.mbn
  $DEV/soccp.mbn $DEV/soccp_dtb.mbn
  $DEV/modem.mbn $DEV/modem_dtb.mbn $DEV/ipa_fws.mbn"
for f in $files; do
  echo "$f:$FW/$f"
done

# Video codec (iris VPU40, two pipes), signed for this phone
echo "$DEV/vpu40_2v.mbn:$ROOT/dump/firmware/vendor_firmware/vpu40_2v.mbn"

# The modem loads these over tqftpserv from next to modem.mbn: its MBN
# configuration (modem_pr), OEM software (modem_oem) and their manifest
IMAGE=$ROOT/dump/firmware/vendor_firmware_mnt/image
echo "$DEV/modemr.jsn:$IMAGE/modemr.jsn"
(cd "$IMAGE" && find modem_pr modem_oem -type f | sort) | while read -r f; do
  echo "$DEV/$f:$IMAGE/$f"
done

# Wi-Fi (peach) from the phone's own vendor files, under ath12k's names, as
# scripts/install-wifi-firmware.sh does: "<name in ath12k/PEACH/hw2.0>:<source>"
WIFI=$ROOT/dump/firmware/wifi-bt/peach
for p in amss.bin:amss20.bin m3.bin:phy_ucode20.elf aux_ucode.bin:aux_ucode20.elf \
    board.bin:bdwlan.elf regdb.bin:regdb.bin qdss_trace_config.cfg:qdss_trace_config_v2.cfg; do
  echo "ath12k/PEACH/hw2.0/${p%%:*}:$WIFI/${p#*:}"
done
# Bluetooth (Brahma) rampatch and board NVM files, same names in qca/
for f in "$ROOT"/dump/firmware/wifi-bt/bt/brhbtfw20.mbn "$ROOT"/dump/firmware/wifi-bt/bt/brhbtnv20.*; do
  echo "qca/${f##*/}:$f"
done

# Audio: our AudioReach topology (scripts/build-topology.sh) and the speaker
# amplifiers' tuning file from the phone's vendor firmware
"$ROOT"/scripts/build-topology.sh >/dev/null 2>&1
echo "qcom/kaanapali/Nubia-NX809J-tplg.bin:$ROOT/out/audio/qcom/kaanapali/Nubia-NX809J-tplg.bin"
echo "$DEV/aw88461_acf.bin:$ROOT/dump/firmware/vendor_firmware/aw882xx_acf.bin"

# Vibration: the stock haptic driver's clicks (AW86938 SRAM library)
echo "$DEV/haptic_ram.bin:$ROOT/dump/firmware/vendor_firmware/haptic_ram.bin"

# Shoulder triggers: the AW96205 sensors' register files
for i in 0 1; do
  echo "$DEV/aw9620x_reg_$i.bin:$ROOT/dump/firmware/vendor_firmware/aw9620x_reg_$i.bin"
done

# Voice calls: the profile built from the phone's ACDB (device/README.md).
# Vendor data, only on machines that generated it.
if [[ -f $ROOT/dump/vendor-audio/nx809j-voice.bin ]]; then
  echo "$DEV/voice.bin:$ROOT/dump/vendor-audio/nx809j-voice.bin"
fi
