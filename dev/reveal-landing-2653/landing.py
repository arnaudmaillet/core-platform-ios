#!/usr/bin/env python3
"""landing.py <run.log> [leg]
Reads RevealTrajectoryProbe's per-frame lines (`-text-reveal-log`, #2653) for the LAST run of
`leg` (default: pop; `release` for a released grab, `pop-card` for the tap-back's stand-in) and
prints the window's DRAWN width and height (the mask through the host's transform), each as a
share of the landing, the width / height against the landing's own ratio (1.00 = the bubble's
shape), and the host's scale on each axis (equal = a uniform bounce)."""
import re, sys
path = sys.argv[1]; leg = sys.argv[2] if len(sys.argv) > 2 else "pop"
num = r"(-?[\d.]+)"
target = re.compile(rf"\[text-reveal\] {re.escape(leg)} target x={num} y={num} w={num} h={num}")
row = re.compile(rf"\[text-reveal\] {re.escape(leg)} f(\d+) t={num} x={num} y={num} w={num} h={num} s={num},{num}")
runs, cur = [], None
for line in open(path, errors="replace"):
    m = target.search(line)
    if m:
        cur = {"target": tuple(map(float, m.groups())), "rows": []}; runs.append(cur); continue
    m = row.search(line)
    if m and cur is not None:
        f, t, x, y, w, h, sx, sy = m.groups()
        cur["rows"].append((int(f), float(t), float(w), float(h), float(sx), float(sy)))
if not runs: sys.exit(f"no '{leg}' run")
run = runs[-1]
_, _, tw, th = run["target"]
print(f"# {path.split('/')[-1]} [{leg}] landing {tw:.1f} x {th:.1f}, {len(run['rows'])} frames")
print("frame  t(ms)   width  height    w%     h%  w/h÷landing  scale x,y")
for f, t, w, h, sx, sy in run["rows"]:
    print(f"f{f:03d} {t*1000:6.0f} {w:7.1f} {h:7.1f} {100*w/tw:6.1f} {100*h/th:6.1f}  {(w/h)/(tw/th):6.3f}      {sx:.3f},{sy:.3f}")
