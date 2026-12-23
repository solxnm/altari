#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
export TERM=xterm-256color

mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mkdir -p /dev/pts /dev/shm /run /tmp /var/log /var/empty /var/lib/dhcpcd
mount -t devpts devpts /dev/pts -o gid=5,mode=620 2>/dev/null
mount -t tmpfs tmpfs /dev/shm 2>/dev/null
mount -t tmpfs tmpfs /run 2>/dev/null
mount -t tmpfs tmpfs /tmp 2>/dev/null
mkdir -p /tmp/.X11-unix /tmp/.ICE-unix && chmod 1777 /tmp/.X11-unix /tmp/.ICE-unix
chmod 755 /var/empty
touch /tmp/resolv.conf

if touch /var/log/.rw 2>/dev/null; then
    rm -f /var/log/.rw
else
    mount -t tmpfs tmpfs /var/log 2>/dev/null
    mount -t tmpfs tmpfs /var/lib/dhcpcd 2>/dev/null
fi

hostname -F /etc/hostname

if [ -e /sys/block/zram0/disksize ]; then
    echo $((128 * 1024 * 1024)) > /sys/block/zram0/disksize 2>/dev/null
    mkswap /dev/zram0 >/dev/null 2>&1 && swapon -p 100 /dev/zram0 2>/dev/null
fi

/sbin/udevd --daemon 2>/dev/null || true
udevadm trigger 2>/dev/null || true
syslogd -O /var/log/messages 2>/dev/null
ip link set lo up 2>/dev/null
dhcpcd -b -q 2>/dev/null
/usr/sbin/sshd 2>/dev/null

export XDG_RUNTIME_DIR=/run/user/0
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
export LIBSEAT_BACKEND=noop

weston -B drm --use-pixman --continue-without-input --seat=seat0 --log=/var/log/weston.log &
weston_pid=$!

for _ in $(seq 1 20); do
    [ -S "$XDG_RUNTIME_DIR/wayland-1" ] && export WAYLAND_DISPLAY=wayland-1 && break
    [ -S "$XDG_RUNTIME_DIR/wayland-0" ] && export WAYLAND_DISPLAY=wayland-0 && break
    sleep 0.5
done

[ -n "$WAYLAND_DISPLAY" ] && weston-terminal --shell=/bin/altari-shell &
wait "$weston_pid"
