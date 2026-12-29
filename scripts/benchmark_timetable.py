#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

"""Grow the offline test valley with 150,000 unserved stops to measure page setup."""

from pathlib import Path
import struct
import sys


def expanded(data):
    count, = struct.unpack_from("<I", data, 12)
    out = bytearray(data[:16 + count * 12])
    for i in range(count):
        pos = 16 + i * 12
        key, offset, length = struct.unpack_from("<III", data, pos)
        section = data[offset:offset + length]
        # Six stop attributes and the sentinel offsets for calls and transfers.
        # Leave the spatial index and all trips intact so the actual path stays fixed.
        if key in (10, 11, 12, 13, 14, 15):
            section += bytes(4 * 150_000)
        elif key in (60, 70):
            section += section[-4:] * 150_000
        out += bytes(-len(out) % 8)
        struct.pack_into("<III", out, pos, key, len(out), len(section))
        out += section
    return out


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Pass a new .timetable output path")
    source = Path(__file__).resolve().parents[1] / "Tests/Fixtures/offline_mini.timetable"
    with Path(sys.argv[1]).open("xb") as target:
        target.write(expanded(source.read_bytes()))
