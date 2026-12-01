#!/usr/bin/env python3
"""Reads a run's MAPFACES lines (#2629) and checks the featured handover frame by frame.

Usage: handover_check.py <run.log>

For every rendered frame while a featured view stands (`MAPFACES frame=…`):
- one face at least: its Metal face drawn, or its view shown — while the
  face would be on screen (Mapbox hides a view whose anchor left it);
- never two looks: when both show, the view is the face's twin (its size
  within 1.5 pt of the face's diameter).
It also prints each handover's steps and the rests' covered counts.
"""
import re
import sys

FRAME = re.compile(
    r"MAPFACES frame=(\d+) id=(\S+) phase=(\S+) face_drawn=(\d) view_shown=(\d) "
    r"view=([\d.]+)x([\d.]+) face=([\d.]+) covered=(\d+)(?: on_screen=(\d))?"
)
STEP = re.compile(r"MAPFACES (handover step=\S+ id=\S+ frame=\d+.*|featured-run .*|featured-room .*|hero .*)")


def main(path):
    frames = 0
    empty = []
    off_screen = []
    doubled = []
    phases = {}
    covered_shown = []
    with open(path, errors="replace") as log:
        for line in log:
            step = STEP.search(line)
            if step:
                print(step.group(0))
                continue
            match = FRAME.search(line)
            if not match:
                continue
            frames += 1
            frame, ident, phase = int(match[1]), match[2], match[3]
            face, view = match[4] == "1", match[5] == "1"
            width, height, diameter = float(match[6]), float(match[7]), float(match[8])
            phases[phase] = phases.get(phase, 0) + 1
            on_screen = match[10] != "0"
            if not face and not view:
                (empty if on_screen else off_screen).append((frame, ident, phase))
            if face and view and max(abs(width - diameter), abs(height - diameter)) > 1.5:
                doubled.append((frame, ident, phase, width, height, diameter))
            if phase == "shown" and view:
                covered_shown.append(int(match[9]))
    print(f"frames logged: {frames}  by phase: {phases}")
    print(f"frames with no face at all, the face on screen: {len(empty)} {empty[:10]}")
    print(f"frames with neither, the face off screen (nothing to show): {len(off_screen)}")
    print(f"frames with the face and a non-twin view: {len(doubled)} {doubled[:10]}")
    if covered_shown:
        print(f"shown frames: {len(covered_shown)}, with a face centre under the view: "
              f"{sum(1 for c in covered_shown if c)} (max {max(covered_shown)})")
    return 1 if empty or doubled else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
