# Installing Linux on the NX809J (Linux only, no Android)

This replaces Android on a Nubia RedMagic 11 Pro (NX809J) with Fedora and the
Larks phone shell. Android's apps can still run inside Linux (LarksDroid), but
Android itself is gone: its data partition becomes Linux's.

It is early work. Read the whole page first, and keep your backups.

## What you need

- An NX809J with an **unlocked bootloader**.
- Firmware base **REDMAGICOS 11.0.18** (UN or GB). A custom ROM built on that
  base (EvolutionX for the NX809J requires 11.0.18_GB) is fine: Linux uses the
  firmware partitions underneath, not the ROM.
- **Super Fastboot** (Canoe) installed on the phone, and a PC with `fastboot`
  (Android platform tools) and a USB cable.
- From the release: `Mu-nx809j-boot.img` (the UEFI firmware that starts
  Linux) and `userdata.img` (Fedora and Larks, about 2.5 GB).
- **Backups.** Everything on the phone's internal storage is erased: photos,
  WhatsApp, documents, Android apps and their data. Copy what you want to keep
  first. A full EDL backup of the partitions is strongly recommended; the way
  back below uses it.

Nothing else on the phone is changed: the modem, Wi-Fi, camera and other
firmware partitions stay as they are, and Linux only reads them.

## Install

1. Open **Super Fastboot**: the stock fastboot mode cannot write these
   partitions. Turn the phone off, then turn it on while holding **Volume
   Up**. In the boot menu that appears, choose **Super Fastboot** (Volume
   keys to move, Power to choose), and connect the phone to the PC.
2. Check that the PC sees it:

   ```sh
   fastboot devices
   ```

3. Put the UEFI firmware in the boot partition of the active slot:

   ```sh
   fastboot flash boot Mu-nx809j-boot.img
   ```

4. Write Linux over Android's data partition. **This erases everything on the
   internal storage.**

   ```sh
   fastboot flash userdata userdata.img
   ```

5. Restart:

   ```sh
   fastboot reboot
   ```

## First boot

- The Project Silicium logo appears, then a short boot menu (5 seconds), then
  Linux starts on its own.
- On the first start Linux grows its file system to the whole partition,
  copies the phone's firmware from its own partitions (modem, Wi-Fi,
  Bluetooth, audio, sensors) and builds the voice call profile from the
  phone's audio calibration. Then it **restarts once by itself**. This takes a
  minute or two; don't turn the phone off meanwhile.
- After that restart the Larks lock screen appears. The user is `alarm`, with
  the password `147147`. Change it straight away: `passwd` in a terminal.

## Updates

Updates come from the project's Fedora repository. In a terminal:

```sh
sudo dnf upgrade
```

Kernel updates keep the previous two kernels. If a new kernel does not boot,
restart and pick an older **Fedora Linux** entry in the boot menu (Volume keys
to move, Power to choose).

## Reporting problems

Say what you did, what you expected and what happened. Logs help: in a
terminal, `journalctl -b -1 > log.txt` saves the previous boot's log.

## Going back to Android

Restore the `boot` and `userdata` partitions from your EDL backup (or flash
your ROM's boot image with `fastboot flash boot` and wipe data with
`fastboot -w`), then reflash or reboot your ROM as usual.
