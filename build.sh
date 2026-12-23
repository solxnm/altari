#!/usr/bin/env bash
set -euo pipefail

INTERNAL=0
FIRMWARE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --internal|-internal) INTERNAL=1 ;;
        -h|--help) echo "Usage: ./build.sh [--internal] <Atari_Firmware.img>"; exit 0 ;;
        *) FIRMWARE="$1" ;;
    esac
    shift
done

[ -n "$FIRMWARE" ] || { echo "Usage: ./build.sh [--internal] <Atari_Firmware.img>" >&2; exit 1; }
[ -f "$FIRMWARE" ] || { echo "ERROR: Firmware file not found: $FIRMWARE" >&2; exit 1; }

OUT_DIR="out"
ROOT_DIR="build_root"
USERDATA_MOUNT="/tmp/altari_userdata"
EXPECTED_MD5="b577ee858b998e392a00b70b9eca4d79"
OEM_OFFSET=$((0x2F1B4 + 0x2000))
OEM_LENGTH=$((32 * 1024 * 1024))
MAX_SQUASHFS_BYTES=$((114 * 1024 * 1024))

if [ "$INTERNAL" -eq 1 ]; then
    HOOK="overlay/dmenu_internal.sh"
    echo "==> Mode: INTERNAL (standalone flash + live SD/USB + 'stock' escape hatch)"
else
    HOOK="overlay/dmenu_dualboot.sh"
    echo "==> Mode: DUAL-BOOT (stock Atari by default, live SD/USB for Altari)"
fi

MD5="$(md5sum "$FIRMWARE" | awk '{print $1}')"
if [ "$MD5" != "$EXPECTED_MD5" ]; then
    echo "ERROR: Expected Atari 7800+ 2.0.1.7 Atari_Firmware.img (md5 $EXPECTED_MD5), got $MD5" >&2
    exit 1
fi

cleanup() {
    sudo umount "$ROOT_DIR/dev" "$ROOT_DIR/proc" "$ROOT_DIR/sys" 2>/dev/null || true
    sudo umount "$USERDATA_MOUNT" 2>/dev/null || true
    rmdir "$USERDATA_MOUNT" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$OUT_DIR"

echo "==> Extracting stock oem.ext2..."
dd if="$FIRMWARE" of="$OUT_DIR/oem_stock.ext2" bs=1M iflag=skip_bytes,count_bytes skip="$OEM_OFFSET" count="$OEM_LENGTH" status=none

echo "==> Fetching latest stable Alpine Linux armv7 minirootfs..."
BASE_URL="https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/armv7"
TARBALL_NAME="$(curl -fsSL "$BASE_URL/latest-releases.yaml" | grep -m1 -o 'alpine-minirootfs-[0-9.]*-armv7\.tar\.gz')"
TARBALL="$OUT_DIR/$TARBALL_NAME"
[ -f "$TARBALL" ] || curl -fL "$BASE_URL/$TARBALL_NAME" -o "$TARBALL"

echo "==> Extracting $TARBALL_NAME into $ROOT_DIR..."
sudo rm -rf "$ROOT_DIR"
mkdir -p "$ROOT_DIR"
sudo bsdtar -xpf "$TARBALL" -C "$ROOT_DIR"
sudo cp /etc/resolv.conf "$ROOT_DIR/etc/resolv.conf"

echo "==> Installing minimal stock Alpine packages (via qemu-user-static)..."
sudo systemctl restart systemd-binfmt 2>/dev/null || true
sudo mount --bind /dev "$ROOT_DIR/dev"
sudo mount -t proc proc "$ROOT_DIR/proc"
sudo mount -t sysfs sysfs "$ROOT_DIR/sys"

sudo chroot "$ROOT_DIR" /bin/sh -c '
set -e
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
sed -i "s|^#\(.*community\)|\1|" /etc/apk/repositories
apk update
apk add --no-cache \
    alpine-base eudev \
    openssh dhcpcd \
    weston weston-backend-drm weston-shell-desktop weston-terminal font-dejavu \
    fastfetch
rm -rf /usr/share/man /usr/share/doc /usr/share/info /var/cache/apk/*
echo "altari" > /etc/hostname
echo "127.0.0.1 localhost altari" > /etc/hosts
echo "root:altari" | chpasswd
sed -i "s/^#PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
ssh-keygen -A
rm -f /etc/resolv.conf
ln -s /tmp/resolv.conf /etc/resolv.conf
mkdir -p /etc/xdg/weston /mnt/userdata /mnt/storage
cat <<SHELL > /bin/altari-shell
#!/bin/sh
fastfetch
exec /bin/sh -l
SHELL
chmod +x /bin/altari-shell
'

sudo cp overlay/weston.ini "$ROOT_DIR/etc/xdg/weston/weston.ini"
sudo cp overlay/altari-boot.sh "$ROOT_DIR/altari-boot.sh"
sudo chmod +x "$ROOT_DIR/altari-boot.sh"

sudo umount "$ROOT_DIR/dev" "$ROOT_DIR/proc" "$ROOT_DIR/sys"

if [ "$INTERNAL" -eq 1 ]; then
    echo "==> Packing altari.squashfs (gzip, 1 MiB blocks for kernel 4.4.194)..."
    sudo rm -f "$OUT_DIR/altari.squashfs"
    sudo mksquashfs "$ROOT_DIR" "$OUT_DIR/altari.squashfs" -comp gzip -b 1048576 -noappend
    SQUASHFS_BYTES="$(stat -c%s "$OUT_DIR/altari.squashfs")"
    echo "    Size: $((SQUASHFS_BYTES / 1024 / 1024)) MiB"
    if [ "$SQUASHFS_BYTES" -gt "$MAX_SQUASHFS_BYTES" ]; then
        echo "ERROR: altari.squashfs exceeds 114 MiB limit for the 118 MiB userdata image!" >&2
        exit 1
    fi

    echo "==> Building 118 MiB FAT32 userdata image..."
    rm -f "$OUT_DIR/altari_userdata.img"
    truncate -s $((118 * 1024 * 1024)) "$OUT_DIR/altari_userdata.img"
    mkfs.vfat -F 32 -n USERDATA "$OUT_DIR/altari_userdata.img"
    mkdir -p "$USERDATA_MOUNT"
    sudo mount -o loop "$OUT_DIR/altari_userdata.img" "$USERDATA_MOUNT"
    sudo cp "$OUT_DIR/altari.squashfs" "$USERDATA_MOUNT/altari.squashfs"
    df -h "$USERDATA_MOUNT"
    sudo umount "$USERDATA_MOUNT"
fi

echo "==> Patching oem.ext2 with $HOOK..."
cp "$OUT_DIR/oem_stock.ext2" "$OUT_DIR/altari_oem.ext2"
debugfs -w "$OUT_DIR/altari_oem.ext2" <<DBG
rm /vendor/bin/dmenu.bin
write $HOOK /vendor/bin/dmenu.bin
set_inode_field /vendor/bin/dmenu.bin mode 0100755
DBG

e2fsck -fy "$OUT_DIR/altari_oem.ext2" || [ $? -eq 1 ]

echo ""
echo "==> Build complete!"
if [ "$INTERNAL" -eq 1 ]; then
    ls -lh "$OUT_DIR/altari_oem.ext2" "$OUT_DIR/altari_userdata.img"
    echo "    Flash internal mode: sudo ./flash.sh --internal $FIRMWARE"
else
    ls -lh "$OUT_DIR/altari_oem.ext2"
    echo "    Flash dual-boot hook: sudo ./flash.sh $FIRMWARE"
    echo "    Copy rootfs to ext4 SD/USB: sudo cp -a $ROOT_DIR/. /mnt/altari/"
fi
