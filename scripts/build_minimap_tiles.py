"""Index the installed client's outdoor minimap texture IDs without exporting artwork."""

import argparse
import ctypes
from pathlib import Path
import struct

from build_ground_map import CONTINENTS, chunks, read_asset


def build(install, library):
    lib = ctypes.CDLL(str(library.resolve()))
    storage = ctypes.c_void_p()
    if not lib.CascOpenStorage(bytes(install), 0, ctypes.byref(storage)):
        raise ValueError("Cannot open local CASC storage")
    lines = ["-- Client minimap file IDs by row * 64 + column. Regenerate with scripts/build_minimap_tiles.py.",
             "local _, addon = ...", "addon.MinimapTiles = {"]
    try:
        for continent, wdt in CONTINENTS.items():
            maid = dict(chunks(read_asset(lib, storage, wdt)))[b"MAID"]
            if len(maid) != 64 * 64 * 32:
                raise ValueError(f"Unexpected tile directory in {wdt}")
            lines.append(f"    [{continent}] = {{")
            for index, entry in enumerate(struct.iter_unpack("<8I", maid)):
                if entry[7]:
                    lines.append(f"        [{index}] = {entry[7]},")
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
