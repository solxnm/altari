#!/usr/bin/env python3
# type: ignore
import random
import struct
import sys
from pathlib import Path
import usb.core
import usb.util

CBW_SIGNATURE = 0x43425355  # "USBC"
CSW_SIGNATURE = 0x53425355  # "USBS"
OP_READ_LBA = 20
OP_WRITE_LBA = 21
OP_DEVICE_RESET = 255
SECTOR_SIZE = 512
WRITE_CHUNK_SIZE = 65536


def find_device():
    device = usb.core.find(idVendor=0x2207, idProduct=0x310C)
    if device is None:
        sys.exit("Atari 7800+ (2207:310c) not found on USB!")
    try:
        if device.is_kernel_driver_active(0):
            device.detach_kernel_driver(0)
    except (usb.core.USBError, NotImplementedError):
        pass
    interface = device.get_active_configuration()[(0, 0)]
    endpoint_out = usb.util.find_descriptor(
        interface,
        custom_match=lambda ep: usb.util.endpoint_direction(ep.bEndpointAddress) == usb.util.ENDPOINT_OUT,
    )
    endpoint_in = usb.util.find_descriptor(
        interface,
        custom_match=lambda ep: usb.util.endpoint_direction(ep.bEndpointAddress) == usb.util.ENDPOINT_IN,
    )
    if not endpoint_out or not endpoint_in:
        sys.exit("Bulk USB endpoints not found!")
    return endpoint_out, endpoint_in


def build_cbw(opcode, transfer_len, flags, cmd_len, subcode=0, sector=0, sector_count=0):
    tag = random.randint(1, 0x7FFFFFFF)
    header = struct.pack("<IIIBBB", CBW_SIGNATURE, tag, transfer_len, flags, 0, cmd_len)
    command = struct.pack(">BBIBH7s", opcode, subcode, sector, 0, sector_count, b"\x00" * 7)
    return tag, header + command


def verify_csw(endpoint_in, expected_tag):
    raw = bytes(endpoint_in.read(64, timeout=10000))
    signature, reply_tag, _residue, status = struct.unpack("<IIIB", raw[:13])
    if signature != CSW_SIGNATURE or reply_tag != expected_tag:
        raise RuntimeError(f"Bad CSW: sig=0x{signature:x} tag={reply_tag} (expected {expected_tag})")
    if status != 0:
        raise RuntimeError(f"Device returned CSW error status={status}")


def read_lba(endpoint_out, endpoint_in, sector, sector_count, subcode=0):
    result = bytearray()
    while sector_count > 0:
        batch = min(2048, sector_count)
        tag, packet = build_cbw(OP_READ_LBA, batch * SECTOR_SIZE, 0x80, 10, subcode, sector, batch)
        endpoint_out.write(packet, timeout=10000)
        remaining = batch * SECTOR_SIZE
        while remaining > 0:
            chunk = bytes(endpoint_in.read(min(remaining, WRITE_CHUNK_SIZE), timeout=10000))
            result.extend(chunk)
            remaining -= len(chunk)
        verify_csw(endpoint_in, tag)
        sector += batch
        sector_count -= batch
    return bytes(result)


def write_lba(endpoint_out, endpoint_in, sector, data, subcode=0):
    padding = (-len(data)) % SECTOR_SIZE
    if padding:
        data += b"\x00" * padding
    total = len(data)
    offset = 0
    while offset < total:
        chunk = data[offset : offset + WRITE_CHUNK_SIZE]
        chunk_sectors = len(chunk) // SECTOR_SIZE
        tag, packet = build_cbw(OP_WRITE_LBA, len(chunk), 0x00, 10, subcode, sector, chunk_sectors)
        endpoint_out.write(packet, timeout=10000)
        endpoint_out.write(chunk, timeout=10000)
        verify_csw(endpoint_in, tag)
        sector += chunk_sectors
        offset += len(chunk)
        print(f"\r  Written {offset}/{total} bytes ({100 * offset // total}%)", end="", flush=True)
    print()


def reset_device(endpoint_out, endpoint_in):
    tag, packet = build_cbw(OP_DEVICE_RESET, 0, 0x00, 6)
    endpoint_out.write(packet, timeout=5000)
    verify_csw(endpoint_in, tag)


def main():
    usage = "Usage: rk_usb.py <read|write|reset> [lba] [count|file] [out_file] [--lba]"
    subcode = 1 if "--lba" in sys.argv[1:] else 0
    args = [arg for arg in sys.argv[1:] if arg != "--lba"]
    if not args:
        sys.exit(usage)

    command = args[0]
    endpoint_out, endpoint_in = find_device()

    if command == "read":
        if len(args) < 4:
            sys.exit(usage)
        data = read_lba(endpoint_out, endpoint_in, int(args[1], 0), int(args[2], 0), subcode)
        Path(args[3]).write_bytes(data)
        print(f"Read {len(data)} bytes (subcode={subcode}) -> {args[3]}")
    elif command == "write":
        if len(args) < 3:
            sys.exit(usage)
        write_lba(endpoint_out, endpoint_in, int(args[1], 0), Path(args[2]).read_bytes(), subcode)
    elif command == "reset":
        reset_device(endpoint_out, endpoint_in)
        print("Device reset!")
    else:
        sys.exit(usage)


if __name__ == "__main__":
    main()
