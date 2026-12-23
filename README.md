<p align="center">
  <img src="assets/altari.png" alt="Altari" width="200" />
</p>

<h1 align="center">Altari</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Alpine-armv7-0d597f?style=flat-square&logo=alpinelinux&logoColor=white" alt="Alpine armv7" />
  <img src="https://img.shields.io/badge/Weston-16%20(720p60)-ffbc00?style=flat-square&logo=wayland&logoColor=black" alt="Weston 16" />
  <img src="https://img.shields.io/badge/kernel-4.4.194-333333?style=flat-square&logo=linux&logoColor=white" alt="Linux 4.4.194" />
  <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" />
</p>

Altari brings **Alpine Linux (`armv7`, `musl`, OpenRC)** with **Weston 16** at `1280×720@60` to the Atari 7800+. Supports both **dual-boot** off an `ext4` SD/USB drive (stock Atari when unplugged) and **standalone internal flash.**

Reverse-engineering notes and hardware details live in [`INTERNALS.md`](INTERNALS.md).

## Requirements

- **Hardware:** Atari 7800+, USB-C data cable, HDMI display, USB keyboard/mouse, SD/USB drive, and a powered USB-C hub (or passive OTG Y-splitter + USB 2.0 hub). A cheap non-PD hub with a regular power brick works best; strict PD hubs can refuse to power the console right.
- **Host PC (Linux):**
  - **Arch:** `sudo pacman -S --needed python-pyusb squashfs-tools e2fsprogs dosfstools 7zip qemu-user-static qemu-user-static-binfmt curl`
  - **Debian / Ubuntu:** `sudo apt install python3-usb squashfs-tools e2fsprogs dosfstools p7zip-full qemu-user-static binfmt-support curl libarchive-tools`
- **Firmware:** Download the official **Atari 7800+ `2.0.1.7` Windows `.exe` updater** from AtariAge and extract `Atari_Firmware.img`:
  ```bash
  7z x Atari7800_Firmware_Updater_2.0.1.7.exe -o./updater_tmp
  cp ./updater_tmp/Atari7800_Firmware_Updater/Atari_Firmware.img ./
  md5sum Atari_Firmware.img # b577ee858b998e392a00b70b9eca4d79
  ```

## Quick Start

Enter **MaskROM mode** before flashing: power off and unplug the 7800+, connect USB-C to your PC, then **hold `RESET`** (not `SELECT`) while flipping **POWER ON** for 3 seconds. Verify it's connected with `lsusb | grep 2207:310c`. Note: make sure you're using a cable that can move data; charging cables won't work.

### Dual-Boot (Default)
Only writes `oem` (`0x0001e800`). Writable `ext4` rootfs with persistent `apk add`.

```bash
./build.sh Atari_Firmware.img
sudo ./flash.sh Atari_Firmware.img

# Double-check you've got the right drive with lsblk before formatting
sudo mkfs.ext4 -F -L ALTARI /dev/sdX1
sudo mkdir -p /mnt/altari && sudo mount /dev/sdX1 /mnt/altari
sudo cp -a ./build_root/. /mnt/altari/
sync && sudo umount /mnt/altari
```

### Internal Flash (`--internal`)
Writes `oem` and a 118 MiB FAT32 `userdata` image containing a ~93 MiB `gzip` SquashFS. `/` is read-only (`/mnt/userdata` is writable). Put an empty file named `stock` on any SD/USB drive to boot stock Atari.

```bash
./build.sh --internal Atari_Firmware.img
sudo ./flash.sh --internal Atari_Firmware.img
```

## Good to Know

- **SSH:** `root` / `altari` on port `22` (change with `passwd`). `dhcpcd` auto-connects over common USB-Ethernet adapters and phone USB tethering. I haven't tried this out yet, but it should work.
- **Display & input:** `F11` toggles fullscreen in `weston-terminal`. DB9 controllers show up as both joystick and Wayland pointer. `/tmp/.X11-unix` is pre-created if you `apk add weston-xwayland`.
- **Power off:** Run `sync` before flipping the switch (especially in dual-boot).
- **Restore stock:** Enter MaskROM mode and run:
  ```bash
  sudo /usr/bin/python3 scripts/boot_loader.py Atari_Firmware.img
  sudo /usr/bin/python3 scripts/rk_usb.py write 0x0001e800 out/oem_stock.ext2
  sudo /usr/bin/python3 scripts/rk_usb.py reset
  ```

## Limitations

- Stock `4.4.194` kernel: software rendering only (`pixman`, no Mali-400 `lima`), no `/dev/tty1`, no `overlayfs`, `gzip`/`lzo`-only SquashFS, and no `systemd` distros. Theoretically, non-systemd distros like Void could work. I chose Alpine because of how light it is (and I just had a 2GB SD card to work with 😂).
- Wi-Fi, HDMI audio routing, and the cartridge dumper MCU are not configured.

## Notes

- Inspired by [`hiretsume/Atari-7800-Patcher`](https://github.com/hiretsume/Atari-7800-Patcher). Seriously cool project.
- Built with Gemini 4 Helium. All of INTERNALS.md and most of the scripts were written by it, I just gave it my architectural oversight to make sure we didn't get any spaghetti code.
- FLASH AT YOUR OWN RISK. Not affiliated with Atari or Plaion. All flashing is reversible, but we're not responsible if you brick it somehow. [MIT License](LICENSE).
