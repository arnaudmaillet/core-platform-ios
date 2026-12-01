"""fit.py: the old landing spring (damping 0.82, push-off 0.6, 20.6 rad/s, first contact at
0.214 s of 0.42 s) against cubic curves; prints the cubic and travel share that follow its rise
best while arriving at that first contact, then both curves frame by frame (fit.txt)."""
import math
T=0.42
# old spring: zeta .82, v0=0.6/s, omega fitted so the first crossing is at ~0.21 s
def spring(t, z=0.82, w=20.6, v0=0.6):
    wd=w*math.sqrt(1-z*z)
    # x(t) displacement from target, x0=-1, v0 toward target
    A=-1.0; B=(v0 + z*w*A)/wd
    return 1 + math.exp(-z*w*t)*(A*math.cos(wd*t)+B*math.sin(wd*t))
cross=None
for i in range(1,500):
    t=i/1000
    if spring(t)>=1 and cross is None: cross=t
print("old crossing", cross, "peak", max(spring(i/1000) for i in range(500)))
def bez(p1x,p1y,p2x,p2y,x):
    # solve x(u)=x by bisection
    lo,hi=0.0,1.0
    for _ in range(60):
        u=(lo+hi)/2
        xu=3*(1-u)**2*u*p1x+3*(1-u)*u*u*p2x+u**3
        if xu<x: lo=u
        else: hi=u
    u=(lo+hi)/2
    return 3*(1-u)**2*u*p1y+3*(1-u)*u*u*p2y+u**3
best=None
ts=[i/200*cross for i in range(1,201)]
for Pa in [0.80,0.82,0.85,0.88,0.9]:
  for p1x in [i/20 for i in range(1,12)]:
    for p1y in [i/20 for i in range(0,21)]:
      for p2x in [i/20 for i in range(0,16)]:
        p2y=1.0
        # arrival must be at cross: c(cross/T)=Pa
        ca=bez(p1x,p1y,p2x,p2y,cross/T)
        if abs(ca-Pa)>0.01: continue
        err=max(abs(min(bez(p1x,p1y,p2x,p2y,t/T)/Pa,1)-min(spring(t),1)) for t in ts)
        if best is None or err<best[0]: best=(err,Pa,p1x,p1y,p2x,p2y)
print("best", best)
err,Pa,a,b,c,d=best
for f in range(0,27):
    t=f/60
    cp=bez(a,b,c,d,min(t/T,1))
    print(f"f{f:02d} t={t*1000:4.0f} old={min(spring(t),1.2):.3f} new_travel={min(cp/Pa,1):.3f} progress={cp:.3f}")
