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
simplified: the whole set is about 2,400 points, and a simplified small area
(a valley, a glacier) would lose its shape.

Every area in the file counts, whatever its type (disputed, breakaway,
indeterminate): a post inside one belongs to nobody.
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Packages/Features/Maps/Sources/Maps/Resources/disputed-areas.json"
DECIMALS = 3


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


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = json.loads(Path(sys.argv[1]).expanduser().read_text())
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
        areas.append({
            "name": properties.get("BRK_NAME") or properties.get("NAME"),
            "polygons": polygons,
        })
    areas.sort(key=lambda area: area["name"])
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(areas, separators=(",", ":"), ensure_ascii=False))
    points = sum(len(r) for a in areas for p in a["polygons"] for r in p)
    print(f"{len(areas)} areas, {points} points, {OUT.stat().st_size / 1000:.1f} kB → {OUT}")


if __name__ == "__main__":
    main()
