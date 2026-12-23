# Atari 7800+ Internals

Technical notes verified against official **Atari 7800+ firmware `2.0.1.7`** (`Atari_Firmware.img`) and retail hardware.

## Hardware

| Component | Spec |
| :--- | :--- |
| SoC | Rockchip RK3128 — 4× Cortex-A7 (`ARMv7 rev 5 (v7l)`, `NEON`, `VFPV3`, `VFPV4`) |
| GPU | Mali-400 MP2 (`10091000.gpu`) |
| RAM | 256 MB DDR3 |
| Flash | 218 MB Toshiba SLC NAND (`447,488` sectors / `0x0006d400`, `Flash<0>`) |
| Geometry | Manufacturer `0x01`, block `128 KB` (`256` sec), page `2 KB` (`4` sec), ECC `16`-bit, access time `32` |
| I/O | 1× USB-C (power, USB 2.0 OTG, MaskROM), HDMI (`HDMI-A-1`), 2× DB9, cartridge slot (separate MCU) |
| Display | `1280x720@60.0` (`74.2 MHz`), connector `62`, crtc `59` |

Raw USB probe responses:
- `READ_FLASH_INFO` (op `26`, 11 B): `00d4060000010410200101`
- `READ_CAPABILITY` (op `170`, 8 B): `2306000000000000`
- GPT `LastUsableLBA`: `0x0006d3de` (`447,454`)

## Firmware `2.0.1.7`

- **Installer:** `Atari7800_Firmware_Updater_2.0.1.7.exe` (RAR SFX, extract with `7z x`).
- **`Atari_Firmware.img`:** `96,520,664` B, MD5 `b577ee858b998e392a00b70b9eca4d79`. The final 32 bytes are the lowercase ASCII MD5 of all preceding bytes.
- **Outer container (`RKFW`):** v1.3.1, dated `2026-12-01` (`afptool-rs` reports chip family `RK3368`).
- **Inner container (`RKAF` / `embedded-update.img`):** Ends with a 4-byte LE Rockchip CRC-32 (`0x04c10db7`, MSB-first, init `0`). `afptool-rs` rejects it (`59 partitions, maximum is 16`) because offset `0x88` holds `0x3b` (`59`) followed by non-standard header bytes.

| Component | Offset | Size | Notes |
| :--- | :--- | :--- | :--- |
| `BOOT` (`RKBOOT`) | `0x00000066` | `192,846` B (`0x2f14e`) | Trailing 4 B RK CRC-32 (`0x5fb121de`) |
| `embedded-update.img` | `0x0002f1b4` (`192,948`) | `96,327,684` B (`0x05bdd804`) | Inner `RKAF` container |
| `oem.ext2` | `0x00002000` in inner (`0x000311b4` abs) | `32 MiB` (`33,554,432` B) | Unencrypted `ext2` (1 KB blocks); backup superblocks at `+0x800000`, `+0x1800000` |
| `boot.img` | `0x0243b000` in inner | `ANDROID!` (`page_size=2048`) | `kernel_size=0x6627b0` (`6,694,832`), `second_size=5,577,728` |
| `parameter` | `0x0365e800` in inner | `PARM` + 4 B len | Plaintext starts at `0x0365e808` |
| `recovery.img` | `0x0365f000` in inner | `ANDROID!` | `kernel_size=0x6627b0`, `ramdisk_size=0x66e09c` |
| `rootfs.squashfs` | `0x04643800` in inner | SquashFS | Extract with `bs=2048`, not `4096` |

Stock `oem.ext2` contains a minor free-blocks count mismatch corrected by `e2fsck -fy` (exit code `1`).

## Partition Layout

Live GPT from flash (`rkdeveloptool ppt`):

| # | Name | Start LBA | Size / Contents |
| :-: | :--- | :--- | :--- |
| `00` | `uboot` | `0x00002000` | `LOADER  ` header |
| `01` | `trust` | `0x00003000` | `TOS     ` header |
| `02` | `misc` | `0x00004000` | Recovery / misc |
| `03` | `boot` | `0x00004800` | `ANDROID!` boot image |
| `04` | `recovery` | `0x0000A800` | `ANDROID!` recovery image |
| `05` | `rootfs` | `0x00014800` | `20 MiB` Buildroot `2018.02-rc3` SquashFS |
| `06` | `oem` | `0x0001E800` | `0x12000` sec (`36 MiB` live; `32 MiB` ext2 image) |
| `07` | `userdata` | `0x00030800` | Ends `0x0006d3de` (`248,799` sec ≈ `121.48 MiB`, FAT32) |

`parameter.txt`: `FIRMWARE_VER: 8.1`, `MACHINE_MODEL: RK3128`, `MACHINE_ID: 007`, `MAGIC: 0x5041524B`, `ATAG: 0x00200800`, `MACHINE: 3128`, `CHECK_MASK: 0x80`, `PWR_HLD: 0,0,A,0,1`, `TYPE: GPT`, `uuid:rootfs=614e0000-0000-4b53-8000-1d28000054a9`. Its `CMDLINE` lists `-@0x00050800(userdata:grow)`, which differs from the live GPT offset `0x00030800`.

## MaskROM & USB Protocol

### Boot Modes
- **`RESET` + `POWER ON` (3s):** RK3128 MaskROM (`2207:310c`), hardcoded in ROM.
- **`SELECT` + `POWER ON` (3s):** Cartridge dumper MCU update mode.

### `BOOT` (`RKBOOT`)
Header: `tag='BOOT'`, `hdr_size=102`, `ver=0x256`, `date=2024-10-11`, `chip=0x33313241` (`'A213'`), `rc4=0` (encrypted on disk), `sign=1`.

| Entry | Type | Name | Offset | Size | Delay |
| :--- | :-: | :--- | :--- | :--- | :-: |
| `471 #0` | `1` | `rk3128_ddr_300MHz_v` | `0x0014a` (`330`) | `6,144` B | `1` (1s) |
| `472 #0` | `2` | `rk3128_usbplug_slc_` | `0x0194a` (`6,474`) | `83,968` B | `0` |
| `LDR #0` | `4` | `FlashData` | `0x1614a` (`90,442`) | `6,144` B | `0` |
| `LDR #1` | `4` | `FlashBoot` | `0x1794a` (`96,586`) | `96,256` B | `0` |

- Decrypted `471` starts with `RK31`; decrypted `472` carries an `RSAK` header and `cSFTL version: 5.0.57 20211222`.
- Rockchip `P_RC4` key: `[0x7c, 0x4e, 0x03, 0x04, 0x55, 0x05, 0x09, 0x07, 0x2d, 0x2c, 0x7b, 0x38, 0x17, 0x0d, 0x17, 0x11]`.
- `rockchip-linux/rkdeveloptool` (`1.32.r83.304f073`) fails `db` with `Opening loader failed, exiting download boot!` even though `unpack` succeeds and the CRC-32 matches.

### `471`/`472` Upload Sequence (from `RkLib.dll`)
1. Use the raw, RC4-encrypted slices directly from `BOOT` (`0x14a`, `0x194a`).
2. Pad length by `+1` if `len % 4096 == 4095`.
3. Compute CRC-16 CCITT (`poly=0x1021`, init `0xFFFF`) over the encrypted bytes and append it unencrypted in big-endian.
4. Pad total packet length by `+1` if `(len + 2) % 4096 == 0`.
5. Send `4096`-byte chunks via USB control transfer (`bmRequestType=0x40`, `bRequest=0x0c`, `wValue=0`, `wIndex=0x0471` / `0x0472`).
6. Sleep `DataDelay * 1000` ms (`1.0s`) after `0x0471` before sending `0x0472`.

`rkdeveloptool ld` continues to report `Maskrom` after upload, but CBW commands operate normally.

### Bulk CBW/CSW
- **CBW (`31` B):** `0x43425355` (`USBC`), `tag`, `xfer_len`, `flags` (`0x80` IN / `0x00` OUT), `lun=0`, `cb_len` (`6` or `10`), `CBWCB`: `op(B)`, `subcode(B)`, `lba(>I)`, `reserved(B)`, `sectors(>H)`, `pad(7B)`.
- **CSW (`13` B):** `0x53425355` (`USBS`), `tag`, `residue`, `status` (`0` = OK).
- **Opcodes:** `READ_LBA=20`, `WRITE_LBA=21`, `READ_FLASH_INFO=26`, `READ_CHIP_INFO=27`, `READ_CAPABILITY=170`, `DEVICE_RESET=255`.
- **Subcodes:** `RWMETHOD_IMAGE=0`, `RWMETHOD_LBA=1`.
- **`RkUpgrader.Perform()`:** `SendBoot` → `GetFlashInfo` → `CreateIdb` (reads LBA `67`) → `DownloadIdb` → `InitGpt` → `DownloadGpt` → `DownloadPartitions` (`WriteLba`, `RWMETHOD_IMAGE=0`) → `ResetNormal`.

### `READ_LBA` Quirk (`rk3128_usbplug_slc_`)
- Both `rkdeveloptool rl` and direct `READ_LBA` (`subcode=0` and `subcode=1`) return `0xcc` filler for any read starting at `LBA >= 0x010000` (`65,536` sectors / `32 MiB`).
- `0x000000`–`0x00ffff` read normally. Reading across `0x010000` (e.g., from `0x00fffc`) succeeds for the first internal `128`-sector (`64 KB`) chunk (`0x00fffc`–`0x01007b`), then returns `0xcc` at `0x01007c`.
- `WRITE_LBA` (`RWMETHOD_IMAGE=0`, `64 KB` chunks) writes cleanly across the entire flash. Atari's updater never reads partitions above LBA `67`.

## Kernel `4.4.194`

Extracted embedded config (`IKCFG_ST`, `130,833` B):
- `boot.img` (`2.0.1.7`): `4.4.194 #1 SMP Thu Sep 26 11:07:43 CST 2024`
- Live console `uname`: `4.4.194 #6 SMP Wed Aug 28 19:24:09 CST 2024 armv7l`

Key config flags:
- **Absent:** `CONFIG_VT`, `CONFIG_FRAMEBUFFER_CONSOLE` (no `/dev/tty1`), `CONFIG_OVERLAY_FS`, `xz`/`zstd` SquashFS, `g_ether`/`F_RNDIS` gadget.
- **Graphics / HDMI:** `DRM_ROCKCHIP=y`, `DRM_KMS_HELPER=y`, `DRM_KMS_FB_HELPER=y`, `DRM_FBDEV_EMULATION=y`, `DRM_DW_HDMI=y`, `DRM_DW_HDMI_I2S_AUDIO=y`, `DRM_DW_HDMI_CEC=y`, `DRM_MIPI_DSI=y`, `DRM_ANALOGIX_DP=y`. Atomic modesetting works; atomic async page flip is unsupported.
- **Core / FS:** `EXT4_FS=y`, `FUSE_FS=y`, `TMPFS=y`, `BLK_DEV_LOOP=y`, `SWAP=y`, `ZRAM=y`, `CGROUPS=y`, `NAMESPACES=y`.
- **SquashFS:** `SQUASHFS=y`, `SQUASHFS_DECOMP_SINGLE=y`, `SQUASHFS_ZLIB=y`, `SQUASHFS_LZO=y`, `SQUASHFS_FRAGMENT_CACHE_SIZE=3`. Use `-comp gzip` or `-comp lzo`.
- **Input:** `INPUT_EVDEV=y`, `INPUT_JOYDEV=y`.
- **USB Ethernet (`=y`):** `USB_USBNET`, `USB_RTL8150`, `USB_RTL8152`, `USB_NET_AX8817X`, `USB_NET_AX88179_178A`, `USB_NET_DM9601`, `USB_NET_SMSC75XX`, `USB_NET_SMSC95XX`, `USB_NET_NET1080`, `USB_NET_MCS7830`.
- **USB Tethering (`=y`):** `USB_NET_CDCETHER`, `USB_NET_CDC_NCM`, `USB_NET_CDC_MBIM`, `USB_NET_RNDIS_HOST`, `USB_NET_RNDIS_WLAN`.
- **Wireless / BT:** `CFG80211=y`, `MAC80211=y`, `BT_HCIBTUSB=y`, `RT2X00=y`, `RT2800USB=y`, `RT2800USB_RT33XX=y`, `RT2800USB_RT35XX=y`, `RTL8188EU=m`, `RTL8723DS=m`.
- **USB Gadget:** `USB_GADGET=y`, `USB_CONFIGFS=y`.

`systemd` 255+ requires kernel `>= 4.15`. Alpine Linux (`musl` + OpenRC) runs natively on `4.4.194`.

## Stock Userspace & Boot Flow

- **Rootfs:** Read-only `Buildroot 2018.02-rc3` SquashFS (`/tmp`, `/run`, `/dev/shm` are `tmpfs`).
- **`/etc/init.d/`:** `S01logging`, `S10udev`, `S21mountall.sh`, `S40network`, `S49alsa`, `S50launcher`, `S99_auto_reboot`, `S99input-event-daemon`.
- **`/etc/inittab`:** Runs `rcS` and respawns `-/bin/login` (loops every 60s without serial console).
- **USB host switch (`S50launcher`):**
  ```sh
  echo host > /sys/devices/platform/20008000.syscon/20008000.syscon:usb2-phy@17c/otg_mode
  ```
- **`userdata` auto-format (`S50launcher`):** Mounts `/dev/disk/by-partlabel/userdata` as `vfat` and reformats the partition if mounting fails. Keep `altari.squashfs` inside a FAT32 filesystem.
- **Hook target:** `S50launcher` loops `/oem/vendor/bin/dmenu.bin`. Stock `dmenu.bin` is a `658`-byte root shell script that sets `performance` governors, runs `chmod 777 /sys/class/drm/card0-HDMI-A-1/mode`, drops caches, and executes `/oem/vendor/bin/dmenu2.bin` (SDL2 frontend).
- **Other `/oem/vendor/bin/` files:** `cpu_setting.sh`, `start_autorund.sh` (polls `/media/usb0/autorun.sh` every 10s, unused by `rcS`), `hdmi`, `gui_test.bin`, `retroarch` (`7.1 MB`), `default.ttf`.
- **`usbmount`:** Mounts removable drives (`vfat`, `ext2/3/4`, `hfsplus`, `ntfs`, `exfat`, `fuseblk`) at `/media/usb0..7` with `noexec,nodev,noatime,nodiratime`. Unmount and remount with `rw,exec,dev,suid` before chrooting.
- **ADB:** `/usr/bin/adbd`, `/usr/bin/usbdevice`, and `.usb_config` (`usb_adb_en`) exist in `rootfs`, but `/etc/init.d/S50usbdevice` is absent.

## Input, USB Hubs & Weston

### `/dev/input/` (via `libinput` / Weston)
- `event0`: `Deeplay-keys` (Joystick)
- `event1`: `adc-keys` (Keyboard — console switches/buttons)
- `event2`: `Retro Games LTD Atari7800+Controller` (Joystick)
- `event3`, `event4`: `Retro Games LTD Atari7800+Controller` (Mouse / pointer)
- Additional nodes: `js0`, `js1`, `mice`, `mouse0`, `mouse1`.

### USB-C Hubs & Storage
- Non-PD powered USB-C hubs back-power 5V to the 7800+ reliably; strict PD hubs may refuse.
- Multi-LUN card readers expose empty `0B` slots, shift `sda`/`sdb`, and can take >3s to enumerate (use an `8–10s` poll loop).

### Weston 16 & Alpine `3.25` (`armv7`)
- Run without `CONFIG_VT`:
  ```sh
  LIBSEAT_BACKEND=noop weston -B drm --use-pixman --continue-without-input --seat=seat0
  ```
- Enabling `weston-xwayland` (`xwayland=true`) requires `/tmp/.X11-unix` (`chmod 1777`) prior to launch.
- Minimal package set: `117` packages, `222.3 MiB` unpacked, `92.86 MiB` SquashFS (`-comp gzip -b 1M`).
