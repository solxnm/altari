#!/usr/bin/env bash
set -euo pipefail

INTERNAL=0
FIRMWARE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --internal|-internal) INTERNAL=1 ;;
        -h|--help) echo "Usage: sudo ./flash.sh [--internal] <Atari_Firmware.img>"; exit 0 ;;
        *) FIRMWARE="$1" ;;
    esac
    shift
done

[ -n "$FIRMWARE" ] || { echo "Usage: sudo ./flash.sh [--internal] <Atari_Firmware.img>" >&2; exit 1; }
[ -f "$FIRMWARE" ] || { echo "ERROR: Firmware file not found: $FIRMWARE" >&2; exit 1; }
[ -f out/altari_oem.ext2 ] || { echo "ERROR: out/altari_oem.ext2 missing. Run ./build.sh first." >&2; exit 1; }

if [ "$INTERNAL" -eq 1 ] && [ ! -f out/altari_userdata.img ]; then
    echo "ERROR: out/altari_userdata.img missing. Run ./build.sh --internal first." >&2
    exit 1
fi

PYTHON="$(command -v /usr/bin/python3 || command -v python3)"

"$PYTHON" scripts/boot_loader.py "$FIRMWARE"
"$PYTHON" scripts/rk_usb.py write 0x0001e800 out/altari_oem.ext2
if [ "$INTERNAL" -eq 1 ]; then
    "$PYTHON" scripts/rk_usb.py write 0x00030800 out/altari_userdata.img
fi
"$PYTHON" scripts/rk_usb.py reset

echo ""
if [ "$INTERNAL" -eq 1 ]; then
    echo "==> Flashed INTERNAL mode! Unplug PC, connect HDMI + USB hub, and flip POWER ON."
else
    echo "==> Flashed DUAL-BOOT hook! Boot without SD/USB for stock Atari, or with Altari SD/USB for Alpine Linux."
fi
