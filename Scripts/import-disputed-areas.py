#!/usr/bin/env python3
"""Imports the disputed areas a post belongs to no country in (#2772).

    Scripts/import-disputed-areas.py ne_50m_admin_0_breakaway_disputed_areas.geojson

Source: Natural Earth 1:50m "Admin 0 – Breakaway, disputed areas" (public
domain), from https://github.com/nvkelso/natural-earth-vector
(geojson/ne_50m_admin_0_breakaway_disputed_areas.geojson), the same set as
the countries `Scripts/import-country-borders.py` imports.

Writes `Packages/Features/Maps/Sources/Maps/Resources/disputed-areas.json`,
the file `CountryAtlas` reads: one entry per area with its English name and
its polygons, coordinates rounded to `DECIMALS` places. The polygons are NOT
simplified: the whole set is about 2,000 points, and a simplified small area
(a valley, a glacier) would lose its shape.

Every area in the file counts, whatever its type (disputed, breakaway,
indeterminate): a post inside one belongs to nobody.

Each area also lists its `neighbours`: the countries of `countries.json`
(the atlas) that cover part of it or come within `NEIGHBOUR_REACH` degrees of
its outline, plus `EXTRA_NEIGHBOURS` across the sea. A post in the area
shows once ANY of them is unlocked: no area is open for free, and none is
given to one side. Run `Scripts/import-country-borders.py` first.
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Packages/Features/Maps/Sources/Maps/Resources/disputed-areas.json"
COUNTRIES = ROOT / "Packages/Features/Maps/Sources/Maps/Resources/countries.json"
DECIMALS = 3
# ~5 km: the atlas's outlines are simplified to ~2 km, so a country touching
# the area can stand a little off its edge.
NEIGHBOUR_REACH = 0.05
# Neighbours the geometry can't see, across the sea, added by hand (the
# owner, 2026-12-07): the Kuril Islands are claimed by Japan, beyond reach.
EXTRA_NEIGHBOURS = {"Kuril Is.": ["JP"]}


def rounded(ring):
    out = []
    for x, y in ring:
        point = [round(x, DECIMALS), round(y, DECIMALS)]
        if not out or out[-1] != point:
            out.append(point)
    return out


def polygons_of(geometry):
    if geometry["type"] == "Polygon":
        return [geometry["coordinates"]]
    if geometry["type"] == "MultiPolygon":
        return geometry["coordinates"]
    return []


def ring_contains(ring, x, y):
    inside, j = False, len(ring) - 1
    for i in range(len(ring)):
        (xi, yi), (xj, yj) = ring[i], ring[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def polygon_contains(polygon, x, y):
    inside = False
    for ring in polygon:
        if ring_contains(ring, x, y):
            inside = not inside
    return inside


def segment_distance(x, y, a, b):
    (ax, ay), (bx, by) = a, b
    dx, dy = bx - ax, by - ay
    length = dx * dx + dy * dy
    t = 0 if length == 0 else max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / length))
    px, py = ax + t * dx - x, ay + t * dy - y
    return (px * px + py * py) ** 0.5


def bounds(polygons):
    xs = [x for polygon in polygons for x, _ in polygon[0]]
    ys = [y for polygon in polygons for _, y in polygon[0]]
    return min(xs), min(ys), max(xs), max(ys)


def neighbours(area_polygons, countries):
    """The countries covering part of the area or within reach of it."""
    ax0, ay0, ax1, ay1 = bounds(area_polygons)
    points = [p for polygon in area_polygons for ring in polygon for p in ring]
    found = []
    for country in countries:
        cx0, cy0, cx1, cy1 = bounds(country["polygons"])
        if cx0 > ax1 + NEIGHBOUR_REACH or cx1 < ax0 - NEIGHBOUR_REACH \
                or cy0 > ay1 + NEIGHBOUR_REACH or cy1 < ay0 - NEIGHBOUR_REACH:
            continue
        near = any(polygon_contains(polygon, x, y) for polygon in country["polygons"] for x, y in points)
        if not near:
            for polygon in country["polygons"]:
                ring = polygon[0]
                for x, y in points:
                    if any(segment_distance(x, y, a, b) <= NEIGHBOUR_REACH for a, b in zip(ring, ring[1:] + ring[:1])):
                        near = True
                        break
                if near:
                    break
        if near:
            found.append(country["code"])
    return sorted(found)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = json.loads(Path(sys.argv[1]).expanduser().read_text())
    countries = json.loads(COUNTRIES.read_text())
    areas = []
    for feature in source["features"]:
        properties = feature["properties"]
        polygons = []
        for polygon in polygons_of(feature["geometry"]):
            rings = [rounded(ring) for ring in polygon]
            rings = [ring for ring in rings if len(ring) >= 4]
            if rings:
                polygons.append(rings)
        if not polygons:
            continue
        name = properties.get("BRK_NAME") or properties.get("NAME")
        areas.append({
            "name": name,
            "neighbours": sorted(set(neighbours(polygons, countries)) | set(EXTRA_NEIGHBOURS.get(name, []))),
            "polygons": polygons,
        })
    areas.sort(key=lambda area: area["name"])
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(areas, separators=(",", ":"), ensure_ascii=False))
    points = sum(len(r) for a in areas for p in a["polygons"] for r in p)
    print(f"{len(areas)} areas, {points} points, {OUT.stat().st_size / 1000:.1f} kB → {OUT}")
    for area in areas:
        print(f"  {area['name']}: {', '.join(area['neighbours']) or 'NONE'}")


if __name__ == "__main__":
    main()
