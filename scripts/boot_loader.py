#!/usr/bin/env python3
# type: ignore
import hashlib
import sys
import time
from pathlib import Path
import usb.core

EXPECTED_MD5 = "b577ee858b998e392a00b70b9eca4d79"
BOOT_OFFSET, BOOT_LENGTH = 0x66, 192846
DDR_OFFSET, DDR_LENGTH = 0x14A, 6144
USBPLUG_OFFSET, USBPLUG_LENGTH = 0x194A, 83968
CHUNK_SIZE = 4096


def crc16_rockchip(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if (crc & 0x8000) else (crc << 1) & 0xFFFF
    return crc


def send_blob(device, request_code, payload):
    packet_len = len(payload)
    if packet_len % CHUNK_SIZE == CHUNK_SIZE - 1:
        packet_len += 1
    crc_offset = packet_len
    packet_len += 2
    if packet_len % CHUNK_SIZE == 0:
        packet_len += 1

    packet = bytearray(packet_len)
    packet[:len(payload)] = payload
    crc = crc16_rockchip(payload)
    packet[crc_offset] = (crc >> 8) & 0xFF
    packet[crc_offset + 1] = crc & 0xFF

    print(f"Sending 0x{request_code:04x} ({len(packet)} bytes)...")
    for offset in range(0, len(packet), CHUNK_SIZE):
        chunk = bytes(packet[offset : offset + CHUNK_SIZE])
        written = device.ctrl_transfer(0x40, 12, 0, request_code, chunk, timeout=5000)
        if written != len(chunk):
            sys.exit(f"Short USB write: {written} != {len(chunk)}")


def main():
    if len(sys.argv) < 2:
        sys.exit("Usage: boot_loader.py <Atari_Firmware.img>")

    firmware = Path(sys.argv[1]).read_bytes()
    actual_md5 = hashlib.md5(firmware).hexdigest()
    if actual_md5 != EXPECTED_MD5:
        sys.exit(f"Unexpected firmware MD5: {actual_md5}\nExpected Atari 7800+ 2.0.1.7: {EXPECTED_MD5}")

    boot = firmware[BOOT_OFFSET : BOOT_OFFSET + BOOT_LENGTH]
    ddr_blob = boot[DDR_OFFSET : DDR_OFFSET + DDR_LENGTH]
    usbplug_blob = boot[USBPLUG_OFFSET : USBPLUG_OFFSET + USBPLUG_LENGTH]

    device = usb.core.find(idVendor=0x2207, idProduct=0x310C)
    if device is None:
        sys.exit("Atari 7800+ (2207:310c) not found in MaskROM mode. Hold RESET + POWER ON for 3s.")

    try:
        if device.is_kernel_driver_active(0):
            device.detach_kernel_driver(0)
    except (usb.core.USBError, NotImplementedError):
        pass
    try:
        device.set_configuration()
    except usb.core.USBError:
        pass

    send_blob(device, 0x0471, ddr_blob)
    time.sleep(1.0)
    send_blob(device, 0x0472, usbplug_blob)
    time.sleep(1.5)
    print("Loader ready!")


if __name__ == "__main__":
    main()
