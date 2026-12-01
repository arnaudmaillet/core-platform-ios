#!/usr/bin/env python3
"""landing.py <run.log> [section] [target_w target_h]
Reads ZoomGeometrySampler's per-frame `[sample]` lines (-grab-geometry) and prints, for
the LAST section with that label (default: dismiss), the drawn width and height of the
card the viewer sees land, each as a share of the landing size, and width / height
against the landing's own ratio (1.00 = the landing's shape).
Since #2646 the line carries `flight=WxH s=sx,sy` (the moving card, transform included);
older logs fall back to `cardRect`, the picture's card without its transform.
The landing size is the last sampled frame unless given."""
import re, sys
path = sys.argv[1]; label = sys.argv[2] if len(sys.argv) > 2 else "dismiss"
num = r"(-?[\d.]+(?:e-?\d+)?)"
rect = re.compile(r"cardRect=\{\{" + num + ", " + num + r"\}, \{" + num + ", " + num + r"\}\}")
flight = re.compile(r"flight=" + num + "x" + num + " s=" + num + "," + num)
sections, cur = [], None
for line in open(path, errors="replace"):
    if f"[sample] --- {label} ---" in line:
        cur = []; sections.append(cur); continue
    if cur is not None and f"[sample] {label} f" in line:
        f = int(re.search(r" f(\d+) ", line).group(1))
        m = flight.search(line)
        if m:
            w, h, sx, sy = map(float, m.groups()); cur.append((f, w, h, sx, sy)); continue
        m = rect.search(line)
        if m:
            _, _, w, h = map(float, m.groups()); cur.append((f, w, h, 1.0, 1.0))
if not sections: sys.exit(f"no '{label}' section")
rows = sections[-1]
tw, th = (float(sys.argv[3]), float(sys.argv[4])) if len(sys.argv) > 4 else rows[-1][1:3]
print(f"# {path.split('/')[-1]} [{label}] landing {tw:.1f} x {th:.1f}, {len(rows)} frames at 60 Hz")
print("frame  t(ms)   width  height   w%    h%  w/h÷landing  scale x,y")
for f, w, h, sx, sy in rows:
    print(f"f{f:03d} {f*1000/60:6.0f} {w:7.1f} {h:7.1f} {100*w/tw:5.0f} {100*h/th:5.0f}  {(w/h)/(tw/th):5.2f}      {sx:.3f},{sy:.3f}")
