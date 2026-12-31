"""Extract connected city walk meshes from ForeverDB_Nav v2 (GPLv3).

Usage: python3 scripts/build_orgrimmar.py /path/to/ForeverDB_Nav [--city Undercity]
Format: https://github.com/foreverfraddons/forever-db/tree/main/tools/navmesh
"""
import argparse
import heapq
from collections import defaultdict
from math import dist, floor
from pathlib import Path
import re
import shutil
import subprocess

ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
# Continent file, coordinate origin, walk bounds and optional interior bounds with ceiling.
# Undercity also needs the slope out of the sewers and the surface roads.
CITIES = {
    "Orgrimmar": ("Kalimdor", (1200, -5200), (1300, 2310, -5120, -3620), None),
    "Undercity": ("EasternKingdoms", (150, -180), (300, 2100, -110, 1780),
                  (1200, 1900, -110, 910, -10)),
}


def pack(value, width=2):
    if not 0 <= value < 64**width:
        raise ValueError(value)
    return "".join(ALPHABET[value >> (6 * i) & 63] for i in range(width))


def xy(p, base):
    return pack(round((p[0] - base[0]) * 2)) + pack(round((p[1] - base[1]) * 2))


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


def mesh(path, bounds):
    min_x, max_x, min_y, max_y = bounds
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
            if not (min_x <= north <= max_x+size and min_y <= west <= max_y+size):
                continue
            edges = {}
            for area, ids, pts in decode(m[3], north, west):
                center = tuple(sum(values)/len(pts) for values in zip(*pts))
                if not (min_x <= center[0] <= max_x and min_y <= center[1] <= max_y):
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


def surface_roads(interior, polygons, centers, neighbors):
    # Retain the reachable roads, their approaches from underground, and
    # enough of each shoulder to join a path away from the road centerline.
    costs = dict.fromkeys(interior, 0)
    queue = [(0, i) for i in interior]
    parent = {}
    while queue:
        cost, i = heapq.heappop(queue)
        if cost > costs[i]:
            continue
        for j in neighbors[i]:
            area = polygons[j][0]
            step = dist(centers[i], centers[j]) * (1 if area == 3 else 15 if area == 2 else 3)
            if cost + step < costs.get(j, float("inf")):
                costs[j], parent[j] = cost + step, i
                heapq.heappush(queue, (costs[j], j))
    roads = {i for i in parent if polygons[i][0] == 3}
    if not roads:
        raise ValueError("Missing surface connection")
    keep = set(interior)
    for i in roads:
        while i not in keep:
            keep.add(i)
            i = parent[i]
    for _ in range(2):
        roads.update({j for i in roads for j in neighbors[i]})
    return sorted((keep | roads) - set(interior))


def build(source, output, city="Orgrimmar"):
    continent, base, bounds, interior_bounds = CITIES[city]
    polygons, centers, neighbors = mesh(source / f'ForeverDB_Nav_{continent}.lua', bounds)
    interior = polygons
    if interior_bounds:
        left, right, bottom, top, ceiling = interior_bounds
        interior = {i for i, (x, y, z) in centers.items()
                    if z < ceiling and left <= x <= right and bottom <= y <= top}
    keep = largest_component(interior, neighbors)
    count = len(keep)
    if count < 1000:
        raise ValueError("Missing or disconnected city geometry")
    if interior_bounds:
        keep.extend(surface_roads(keep, polygons, centers, neighbors))
    numbers = {i: pack(n, 3) for n, i in enumerate(keep, 1)}
    buckets = defaultdict(list)
    with output.open("w") as out:
        out.write(f"-- {city} walkable polygons derived from ForeverDB_Nav (GPLv3), Fatedfr.\n"
                  "-- https://github.com/foreverfraddons/forever-db · scripts/build_orgrimmar.py\n"
                  f"local _, addon = ...\naddon.{city} = {{ polygons = {{\n")
        for i in keep:
            area, pts = polygons[i]
            c = centers[i]
            row = xy(c, base) + pack(round((c[2]+128)*2)) + pack(area, 1) + pack(len(pts), 1)
            row += ''.join(xy(p, base) for p in pts)
            for j, (a, b) in sorted(neighbors[i].items()):
                if j not in numbers:
                    continue
                row += numbers[j] + pack(max(1, round(dist(c, centers[j])*4))) + xy(a, base) + xy(b, base)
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
        if interior_bounds:
            out.write(f"addon.{city}.interiorCount = {count}\n")
    if city == "Orgrimmar":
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
    parser.add_argument("--city", choices=CITIES, default="Orgrimmar")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    build(args.source, args.output or Path(args.city + ".lua"), args.city)
