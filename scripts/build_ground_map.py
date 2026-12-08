"""Compile outdoor walking masks from a local Forever install (NumPy and CascLib)."""

import argparse
import ctypes
from pathlib import Path
import struct

import numpy as np


# File IDs of Azeroth.wdt and Kalimdor.wdt in the public wowdev listfile.
CONTINENTS = {0: 775971, 1: 782779}


def chunks(data):
    offset = 0
    while offset < len(data):
        kind, size = struct.unpack_from("<4sI", data, offset)
        offset += 8
        if offset + size > len(data):
            raise ValueError("Truncated terrain chunk")
        yield kind[::-1], data[offset:offset + size]
        offset += size


def read_asset(lib, storage, file_id):
    handle = ctypes.c_void_p()
    if not lib.CascOpenFile(storage, ctypes.c_void_p(file_id), 0, 3, ctypes.byref(handle)):
        raise ValueError(f"Missing map asset {file_id}")
    try:
        size, count = ctypes.c_uint64(), ctypes.c_uint32()
        if not lib.CascGetFileSize64(handle, ctypes.byref(size)) or size.value > 64 * 1024**2:
            raise ValueError(f"Invalid map asset size for {file_id}")
        data = ctypes.create_string_buffer(size.value)
        if not lib.CascReadFile(handle, data, size.value, ctypes.byref(count)) or count.value != size.value:
            raise ValueError(f"Incomplete map asset {file_id}")
        return data.raw
    finally:
        lib.CascCloseFile(handle)


def walk_mask(data):
    heights = np.zeros((256, 145), dtype=float)
    ground = np.zeros((256, 8, 8), dtype=bool)
    water = None
    for kind, chunk in chunks(data):
        if kind == b"MH2O":
            water = chunk
        if kind != b"MCNK":
            continue
        flags, x, y = struct.unpack_from("<III", chunk)
        index = y * 16 + x
        vertices = dict(chunks(chunk[128:])).get(b"MCVT")
        if vertices is None:
            continue
        base, = struct.unpack_from("<f", chunk, 112)
        heights[index] = base + np.frombuffer(vertices, dtype="<f4", count=145)
        if flags & 0x10000:  # One terrain-hole bit per quad.
            holes = np.unpackbits(np.frombuffer(chunk[20:28], dtype=np.uint8), bitorder="little").reshape(8, 8)
        else:
            holes = np.unpackbits(np.frombuffer(chunk[60:62], dtype=np.uint8), bitorder="little").reshape(4, 4)
            holes = holes.repeat(2, axis=0).repeat(2, axis=1)
        ground[index] = holes == 0

    corners = heights[:, [17 * y + x for y in range(9) for x in range(9)]].reshape(256, 9, 9)
    centers = heights[:, [17 * y + 9 + x for y in range(8) for x in range(8)]].reshape(256, 8, 8)
    a, b, c, d = corners[:, :-1, :-1], corners[:, :-1, 1:], corners[:, 1:, :-1], corners[:, 1:, 1:]
    # Each quad has four triangles meeting at the center, with sides 25/6 yards long.
    for v, w in ((a, b), (a, c), (b, d), (c, d)):
        ground &= (v - w)**2 + (v + w - 2 * centers)**2 <= (25 / 6)**2
    if water:
        for i in range(256):
            start, count, _ = struct.unpack_from("<III", water, 12 * i)
            for layer in range(count):
                _, _, _, high, x, y, width, height, bits, _ = struct.unpack_from(
                    "<HHffBBBBII", water, start + 24 * layer)
                wet = np.ones((height, width), dtype=bool)
                if bits:
                    size = (width * height + 7) // 8
                    wet = np.unpackbits(np.frombuffer(water[bits:bits + size], dtype=np.uint8),
                                        bitorder="little")[:width * height].reshape(height, width).astype(bool)
                area = np.s_[i, y:y + height, x:x + width]
                ground[area] &= ~(wet & (centers[area] < high + 0.25))
    cells = ground.reshape(16, 16, 8, 8).transpose(0, 2, 1, 3).reshape(128, 128)
    return np.packbits(cells, bitorder="little").tobytes()


def pack_tile(bits):
    """Encode runs of 3–128 identical bytes or literal blocks of 1–128 bytes."""
    packed, literals = bytearray(), bytearray()

    def flush():
        if literals:
            packed.append(len(literals) - 1)
            packed.extend(literals)
            literals.clear()

    i = 0
    while i < len(bits):
        end = i + 1
        while end < min(i + 128, len(bits)) and bits[end] == bits[i]:
            end += 1
        length = end - i
        if length >= 3:
            flush()
            packed.extend((128 + length - 1, bits[i]))
        else:
            literals.append(bits[i])
            end = i + 1
            if len(literals) == 128:
                flush()
        i = end
    flush()
    return packed


def build(install, library):
    lib = ctypes.CDLL(str(library.resolve()))
    storage = ctypes.c_void_p()
    if not lib.CascOpenStorage(bytes(install), 0, ctypes.byref(storage)):
        raise ValueError("Cannot open local CASC storage")
    lines = ["-- Derived outdoor walkability only. Regenerate with scripts/build_ground_map.py.",
             "local _, addon = ...", "addon.GroundTiles = {"]
    try:
        for continent, wdt in CONTINENTS.items():
            maid = dict(chunks(read_asset(lib, storage, wdt)))[b"MAID"]
            ids = np.frombuffer(maid, dtype="<u4").reshape(4096, 8)
            lines.append(f"    [{continent}] = {{")
            for index, file_id in enumerate(ids[:, 0]):
                if file_id:
                    mask = walk_mask(read_asset(lib, storage, int(file_id)))
                    if any(mask):
                        lines.append(f'        [{index}] = "{pack_tile(mask).hex()}",')
            lines.append("    },")
    finally:
        lib.CascCloseStorage(storage)
    return "\n".join([*lines, "}", ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("install", type=Path, help="Game directory containing Data and .build.info")
    parser.add_argument("library", type=Path, help="CascLib shared library")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(build(args.install, args.library), encoding="ascii")
