#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
chmod 777 /sys/class/drm/card0-HDMI-A-1/mode 2>/dev/null
echo on > /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null
for policy in /sys/devices/system/cpu/cpufreq/policy*/scaling_governor; do
    echo performance > "$policy" 2>/dev/null
done
echo performance > /sys/class/devfreq/10091000.gpu/governor 2>/dev/null
echo performance > /sys/class/devfreq/dmc/governor 2>/dev/null

mount_dir=/tmp/altari
mkdir -p "$mount_dir"
for _ in $(seq 1 20); do
    for device in /dev/sd[a-z][0-9]* /dev/sd[a-z]; do
        [ -b "$device" ] || continue
        umount "$device" 2>/dev/null
        if mount -t ext4 -o rw,exec,dev,suid "$device" "$mount_dir" 2>/dev/null || \
           mount -o rw,exec,dev,suid "$device" "$mount_dir" 2>/dev/null; then
            if [ -x "$mount_dir/altari-boot.sh" ]; then
                mkdir -p "$mount_dir/var/log"
                killall udevd input-event-daemon 2>/dev/null
                mount --bind /dev "$mount_dir/dev"
                mount -t proc proc "$mount_dir/proc"
                mount -t sysfs sysfs "$mount_dir/sys"
                chroot "$mount_dir" /altari-boot.sh >> "$mount_dir/var/log/altari-hook.log" 2>&1
                sync
                while true; do sleep 60; done
            fi
            umount "$mount_dir" 2>/dev/null
        fi
    done
    sleep 0.5
done

sync; echo 3 > /proc/sys/vm/drop_caches
exec /oem/vendor/bin/dmenu2.bin
