"""Extract the connected Orgrimmar walk mesh from ForeverDB_Nav v2 (GPLv3).

Usage: python3 scripts/build_orgrimmar.py /path/to/ForeverDB_Nav
Format: https://github.com/foreverfraddons/forever-db/tree/main/tools/navmesh
"""
import argparse
from collections import defaultdict
from math import dist, floor
from pathlib import Path
import re
import shutil
import subprocess

ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
BASE = (1200, -5200, -128)


def pack(value, width=2):
    if not 0 <= value < 64**width:
        raise ValueError(value)
    return "".join(ALPHABET[value >> (6 * i) & 63] for i in range(width))


def xy(p):
    return pack(round((p[0] - BASE[0]) * 2)) + pack(round((p[1] - BASE[1]) * 2))


def decode(data, north, west):
    pos = 0

    def read(width):
        nonlocal pos
        value = 0
        for i in range(width):
            value += ALPHABET.index(data[pos]) << (6 * i)
            pos += 1
        return value

    nv, np, z = read(3), read(3), read(3) - 2048
    vertices = [(north - read(2)/2, west - read(2)/2, z + read(3)/2) for _ in range(nv)]
    for _ in range(np):
        h = read(1)
        ids = [read(3 if nv > 4095 else 2) for _ in range(h // 4 + 3)]
        yield h % 4, ids, [vertices[i] for i in ids]
    if pos != len(data):
        raise ValueError("Unexpected tile length")


def mesh(path):
    polygons, centers, neighbors = {}, {}, defaultdict(dict)
    borders = defaultdict(list)

    def join(i, j, a, b):
        # Order endpoints from left to right when leaving i.
        x, y, _ = centers[i]
        if (a[0]-x)*(b[1]-y) - (b[0]-x)*(a[1]-y) > 0:
            a, b = b, a
        neighbors[i][j], neighbors[j][i] = (a, b), (b, a)

    with path.open() as src:
        header = re.search(r'v = 2, o = ([\d.]+), tile = ([\d.]+)', src.readline() + src.readline())
        origin, size = map(float, header.groups())
        for line in src:
            m = re.match(r'\["(\d+)_(\d+)"\]="([^"]+)"', line)
            if not m:
                continue
            tx, ty = int(m[1]), int(m[2])
            north, west = origin - ty*size, origin - tx*size
            if not (1300 <= north <= 2310+size and -5120 <= west <= -3620+size):
                continue
            edges = {}
            for area, ids, pts in decode(m[3], north, west):
                center = tuple(sum(values)/len(pts) for values in zip(*pts))
                if not (1300 <= center[0] <= 2310 and -5120 <= center[1] <= -3620):
                    continue
                i = len(polygons)
                polygons[i], centers[i] = (area, pts), center
                for k, v in enumerate(ids):
                    key = tuple(sorted((ids[k-1], v)))
                    if key in edges:
                        join(i, edges.pop(key)[0], pts[k-1], pts[k])
                    else:
                        edges[key] = (i, pts[k-1], pts[k])
            # A tile seam can split an edge. Only link the actual overlap
            # between opposite sides at compatible heights.
            for i, a, b in edges.values():
                for axis, high, tile in ((0, north, ty), (1, west, tx)):
                    wall = round((high-a[axis])/size)
                    coord = high - wall*size
                    if max(abs(a[axis]-coord), abs(b[axis]-coord)) >= .6:
                        continue
                    lo, hi = sorted((a[1-axis], b[1-axis]))
                    z = (a[2]+b[2])/2
                    seam = (axis, tile+wall, tx if axis == 0 else ty)
                    for j, left, right, height, side in borders[seam]:
                        start, end = max(lo, left), min(hi, right)
                        if side != wall and end-start > .5 and abs(z-height) < 3:
                            points = [(coord, n) if axis == 0 else (n, coord) for n in (start, end)]
                            join(i, j, *points)
                    borders[seam].append((i, lo, hi, z, wall))
                    break
    return polygons, centers, neighbors


def largest_component(polygons, neighbors):
    unseen = set(polygons)
    largest = set()
    while unseen:
        seed = unseen.pop()
        component, todo = {seed}, [seed]
        while todo:
            for node in neighbors[todo.pop()]:
                if node in unseen:
                    component.add(node)
                    unseen.remove(node)
                    todo.append(node)
        if len(component) > len(largest):
            largest = component
    return sorted(largest)


def build(source, output):
    polygons, centers, neighbors = mesh(source / 'ForeverDB_Nav_Kalimdor.lua')
    keep = largest_component(polygons, neighbors)
    if len(keep) < 1000:
        raise ValueError("Missing or disconnected city geometry")
    numbers = {i: pack(n, 3) for n, i in enumerate(keep, 1)}
    buckets = defaultdict(list)
    with output.open("w") as out:
        out.write("-- Orgrimmar walkable polygons derived from ForeverDB_Nav (GPLv3), Fatedfr.\n"
                  "-- https://github.com/foreverfraddons/forever-db · scripts/build_orgrimmar.py\n"
                  "local _, addon = ...\naddon.Orgrimmar = { polygons = {\n")
        for i in keep:
            area, pts = polygons[i]
            c = centers[i]
            row = xy(c) + pack(round((c[2]-BASE[2])*2)) + pack(area, 1) + pack(len(pts), 1)
            row += ''.join(xy(p) for p in pts)
            for j, (a, b) in sorted(neighbors[i].items()):
                row += numbers[j] + pack(max(1, round(dist(c, centers[j])*4))) + xy(a) + xy(b)
            out.write('"' + row + '",\n')
            # Twelve yards of padding for endpoints behind a counter or off the mesh.
            x, y, _ = zip(*pts)
            for r in range(floor((min(x)-12)/32), floor((max(x)+12)/32)+1):
                for s in range(floor((min(y)-12)/32), floor((max(y)+12)/32)+1):
                    buckets[r*1024+s].append(numbers[i])
        out.write("}, buckets = {\n")
        for key, ids in sorted(buckets.items()):
            out.write(f'[{key}]="{"".join(ids)}",\n')
        out.write("} }\n")
    root = Path(__file__).resolve().parent.parent
    lua = shutil.which("lua5.1") or shutil.which("luajit") or "lua"
    trails = subprocess.check_output(
        [lua, "scripts/build_city_trails.lua", output.resolve()], cwd=root, text=True)
    with output.open("a") as out:
        out.write(trails)
    print(f"{len(keep)} of {len(polygons)} polygons connected, {len(buckets)} spatial buckets")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path, default=Path("Orgrimmar.lua"))
    args = parser.parse_args()
    build(args.source, args.output)
