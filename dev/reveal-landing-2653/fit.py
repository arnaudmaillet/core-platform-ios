"""fit.py [omega]: the reveal close's old landing spring (damping 0.78, no push-off, over 0.55 s)
against cubic curves; prints the cubic that follows its rise best while reaching the shared
travel share (ZoomLandingBounce.arrival, 0.9) at the spring's first contact, then both curves
frame by frame. omega (rad/s) is the spring's pulsation, fitted so the first contact lands where
the sampler measured it."""
import math, sys
T = 0.55
Z = 0.78
W = float(sys.argv[1]) if len(sys.argv) > 1 else 16.5
def spring(t, z=Z, w=W, v0=0.0):
    wd = w * math.sqrt(1 - z * z)
    A = -1.0; B = (v0 + z * w * A) / wd
    return 1 + math.exp(-z * w * t) * (A * math.cos(wd * t) + B * math.sin(wd * t))
cross = next(i / 1000 for i in range(1, 550) if spring(i / 1000) >= 1)
print(f"omega {W} first contact {cross:.3f} s ({cross / T:.3f} of {T}) peak {max(spring(i / 1000) for i in range(550)):.4f}")
def bez(p1x, p1y, p2x, p2y, x):
    lo, hi = 0.0, 1.0
    for _ in range(60):
        u = (lo + hi) / 2
        xu = 3 * (1 - u) ** 2 * u * p1x + 3 * (1 - u) * u * u * p2x + u ** 3
        if xu < x: lo = u
        else: hi = u
    u = (lo + hi) / 2
    return 3 * (1 - u) ** 2 * u * p1y + 3 * (1 - u) * u * u * p2y + u ** 3
Pa = 0.9
best = None
ts = [i / 200 * cross for i in range(1, 201)]
for p1x in [i / 40 for i in range(1, 30)]:
    for p1y in [i / 40 for i in range(0, 41)]:
        for p2x in [i / 40 for i in range(0, 30)]:
            ca = bez(p1x, p1y, p2x, 1.0, cross / T)
            if abs(ca - Pa) > 0.005: continue
            err = max(abs(min(bez(p1x, p1y, p2x, 1.0, t / T) / Pa, 1) - min(spring(t), 1)) for t in ts)
            if best is None or err < best[0]: best = (err, p1x, p1y, p2x)
err, a, b, c = best
print(f"best cubic ({a}, {b}) ({c}, 1.0), max error {err:.4f} of the travel before the contact")
for f in range(0, 34):
    t = f / 60
    cp = bez(a, b, c, 1.0, min(t / T, 1))
    print(f"f{f:02d} t={t * 1000:4.0f} old={min(spring(t), 1.2):.3f} new_travel={min(cp / Pa, 1):.3f} progress={cp:.3f}")
