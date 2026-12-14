"""Extract approximate road masks from a local Forever install (NumPy and CascLib)."""

import argparse
import ctypes
from pathlib import Path
import struct

import numpy as np

if __package__:
    from .build_ground_map import CONTINENTS, chunks, pack_tile, read_asset
else:
    from build_ground_map import CONTINENTS, chunks, pack_tile, read_asset


def road_texture_ids(listfile):
    ids = set()
    with listfile.open(encoding="utf-8-sig") as rows:
        for row in rows:
            file_id, _, name = row.strip().lower().partition(";")
            if not name.startswith("tileset/") or not name.endswith(".blp"):
                continue
            stem = name.rsplit("/", 1)[-1][:-4]
            if not stem.endswith(("_h", "_n")) and any(
                surface in stem for surface in ("road", "path", "trail", "cobble", "pavement")
            ):
                ids.add(int(file_id))
    return ids


def alpha_map(data, compressed, big_alpha):
    # MCAL stores 64x64 blend weights. Compressed layers use fill and literal runs.
    if compressed:
        output, offset = bytearray(), 0
        while len(output) < 4096:
            if offset >= len(data):
                raise ValueError("Truncated terrain alpha map")
            control = data[offset]
            count = control & 127
            offset += 1
            length = 1 if control & 128 else count
            if count == 0 or len(output) + count > 4096 or offset + length > len(data):
                raise ValueError("Invalid terrain alpha run")
            run = data[offset:offset + length]
            output.extend(run * count if control & 128 else run)
            offset += length
        return np.frombuffer(output, dtype=np.uint8)
    if big_alpha:
        return np.frombuffer(data, dtype=np.uint8, count=4096)
    packed = np.frombuffer(data, dtype=np.uint8, count=2048)
    weights = np.empty(4096, dtype=np.uint8)
    weights[::2], weights[1::2] = (packed & 15) * 17, (packed >> 4) * 17
    return weights


def road_mask(data, road_ids, big_alpha):
    sections = list(chunks(data))
    texture_ids = np.frombuffer(dict(sections).get(b"MDID", b""), dtype="<u4")
    roads = [texture in road_ids for texture in texture_ids]
    if not any(roads):
        return b""
    cells = np.zeros((256, 8, 8), dtype=bool)
    for index, cell in enumerate(chunk for kind, chunk in sections if kind == b"MCNK"):
        fields = dict(chunks(cell))
        layers = list(struct.iter_unpack("<4I", fields.get(b"MCLY", b"")))
        if not any(roads[texture] for texture, *_ in layers):
            continue
        weights = np.full(4096, 255 if roads[layers[0][0]] else 0, dtype=np.int16)
        alpha = fields.get(b"MCAL", b"")
        if big_alpha:
            base_is_road = roads[layers[0][0]]
            for texture, flags, offset, _ in layers[1:]:
                if roads[texture] != base_is_road:
                    layer = alpha_map(alpha[offset:], bool(flags & 512), big_alpha)
                    if base_is_road:
                        weights -= layer
                    else:
                        weights += layer
        else:
            # Legacy 4-bit alpha describes a layer painted over the previous ones.
            for texture, flags, offset, _ in layers[1:]:
                layer = alpha_map(alpha[offset:], bool(flags & 512), big_alpha).astype(np.int32)
                weights[:] = (weights * (255 - layer) + (255 * layer if roads[texture] else 0)) // 255
        # Sample approximate road coverage at the same resolution as the walkability grid.
        cells[index] = np.clip(weights, 0, 255).reshape(8, 8, 8, 8).mean(axis=(1, 3)) >= 102
    grid = cells.reshape(16, 16, 8, 8).transpose(0, 2, 1, 3).reshape(128, 128)
    return np.packbits(grid, bitorder="little").tobytes()


def build(install, library, listfile):
    known = road_texture_ids(listfile)
    lib = ctypes.CDLL(str(library.resolve()))
    storage = ctypes.c_void_p()
    if not lib.CascOpenStorage(bytes(install), 0, ctypes.byref(storage)):
        raise ValueError("Cannot open local CASC storage")
    lines = ["-- Approximate road coverage. Regenerate with scripts/build_road_map.py.",
             "local _, addon = ...", "addon.RoadTiles = {"]
    try:
        for continent, wdt in CONTINENTS.items():
            world = dict(chunks(read_asset(lib, storage, wdt)))
            flags, = struct.unpack_from("<I", world[b"MPHD"])
            big_alpha = bool(flags & 0x84)
            ids = np.frombuffer(world[b"MAID"], dtype="<u4").reshape(4096, 8)
            lines.append(f"    [{continent}] = {{")
            tiles = 0
            for index, file_id in enumerate(ids[:, 3]):
                if file_id:
                    mask = road_mask(read_asset(lib, storage, int(file_id)), known, big_alpha)
                    if any(mask):
                        lines.append(f'        [{index}] = "{pack_tile(mask).hex()}",')
                        tiles += 1
            if tiles == 0:
                raise ValueError(f"No road tiles found for continent {continent}")
            lines.append("    },")
    finally:
        lib.CascCloseStorage(storage)
    return "\n".join([*lines, "}", ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("install", type=Path, help="Game directory containing Data and .build.info")
    parser.add_argument("library", type=Path, help="CascLib shared library")
    parser.add_argument("listfile", type=Path, help="Public WoW community-listfile.csv")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(build(args.install, args.library, args.listfile), encoding="ascii")
