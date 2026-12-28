#!/usr/bin/env python3
"""Replaces XPACI and XPACD in a static library's code with NOP, in place.

x86sim cannot run these instructions. They remove a pointer's signature, and code in the simulator signs none, so there
they do nothing. Only for the simulator's slice: the device gets the library as it was released.
"""
import struct
import sys

NOP = struct.pack("<I", 0xD503201F)


def members(data):
    offset = 8
    while offset + 60 <= len(data):
        name, size = data[offset:offset + 16].decode().strip(), int(data[offset + 48:offset + 58])
        start = offset + 60
        skip = int(name[3:]) if name.startswith("#1/") else 0
        yield start + skip
        offset = start + size + (size & 1)


def code_sections(data, start):
    if data[start:start + 4] != b"\xcf\xfa\xed\xfe":
        return
    offset = start + 32
    for _ in range(struct.unpack_from("<I", data, start + 16)[0]):
        command, size = struct.unpack_from("<II", data, offset)
        if command == 0x19:  # LC_SEGMENT_64
            for index in range(struct.unpack_from("<I", data, offset + 64)[0]):
                section = offset + 72 + 80 * index
                length, position = struct.unpack_from("<QI", data, section + 40)
                if struct.unpack_from("<I", data, section + 64)[0] & 0x80000400:
                    yield start + position, length
        offset += size


def drop_xpac(data):
    count = 0
    for start in members(data):
        for position, length in code_sections(data, start):
            for offset in range(position, position + length - 3, 4):
                if struct.unpack_from("<I", data, offset)[0] & 0xFFFFFBE0 == 0xDAC143E0:
                    data[offset:offset + 4] = NOP
                    count += 1
    return count


if __name__ == "__main__":
    with open(sys.argv[1], "r+b") as library:
        data = bytearray(library.read())
        if not data.startswith(b"!<arch>\n"):
            sys.exit(f"{sys.argv[1]} is not a static library")
        drop_xpac(data)
        library.seek(0)
        library.write(data)
