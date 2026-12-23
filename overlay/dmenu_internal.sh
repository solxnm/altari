#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
chmod 777 /sys/class/drm/card0-HDMI-A-1/mode 2>/dev/null
echo on > /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null
for policy in /sys/devices/system/cpu/cpufreq/policy*/scaling_governor; do
    echo performance > "$policy" 2>/dev/null
done
echo performance > /sys/class/devfreq/10091000.gpu/governor 2>/dev/null
echo performance > /sys/class/devfreq/dmc/governor 2>/dev/null

# Escape hatch: drop an empty file named "stock" on any USB/SD drive to boot stock Atari
check_dir=/tmp/usb_check
mkdir -p "$check_dir"
for _ in $(seq 1 16); do
    for escape_file in /media/usb*/stock; do
        [ -e "$escape_file" ] && exec /oem/vendor/bin/dmenu2.bin
    done
    for device in /dev/sd[a-z][0-9]* /dev/sd[a-z]; do
        [ -b "$device" ] || continue
        if mount -o ro "$device" "$check_dir" 2>/dev/null; then
            if [ -e "$check_dir/stock" ]; then
                umount "$check_dir" 2>/dev/null
                exec /oem/vendor/bin/dmenu2.bin
            fi
            umount "$check_dir" 2>/dev/null
        fi
    done
    sleep 0.5
done

[ -f /userdata/altari.squashfs ] || mount /dev/disk/by-partlabel/userdata /userdata 2>/dev/null

if [ -f /userdata/altari.squashfs ]; then
    mount_dir=/tmp/altari
    mkdir -p "$mount_dir"
    if mount -t squashfs -o ro,loop /userdata/altari.squashfs "$mount_dir" 2>/userdata/altari-hook.log; then
        killall udevd input-event-daemon 2>/dev/null
        mount --bind /dev "$mount_dir/dev"
        mount -t proc proc "$mount_dir/proc"
        mount -t sysfs sysfs "$mount_dir/sys"
        mount --bind /userdata "$mount_dir/mnt/userdata" 2>/dev/null
        chroot "$mount_dir" /altari-boot.sh >> /userdata/altari-hook.log 2>&1
        sync
        while true; do sleep 60; done
    fi
fi

exec /oem/vendor/bin/dmenu2.bin
