# Icône « vide » (contenu supprimé / indisponible) — variantes A, B, C
# usage : python3 vide.py <dossier de sortie>
import math, os, sys
HEAD = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
ST = 'fill="none" stroke="#000" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"'
f = lambda v: ('%.2f' % v).rstrip('0').rstrip('.')
P = lambda p: f(p[0]) + ' ' + f(p[1])

def arc_center(p0, p1, R):  # petit arc, sweep 1 (sens horaire à l'écran)
    mx, my = (p0[0]+p1[0])/2, (p0[1]+p1[1])/2
    dx, dy = p1[0]-p0[0], p1[1]-p0[1]; L = math.hypot(dx, dy)
    h = math.sqrt(max(R*R - L*L/4, 0))
    nx, ny = -dy/L, dx/L
    return (mx + nx*h, my + ny*h)

def frame_arcs():  # cadre fish-eye de galerie
    pts = [(23.24,11.78),(40.76,11.78),(52.22,23.24),(52.22,40.76),(40.76,52.22),(23.24,52.22),(11.78,40.76),(11.78,23.24)]
    Rs = [78.15, 13]*4
    arcs = []
    for i in range(8):
        p0, p1, R = pts[i], pts[(i+1) % 8], Rs[i]
        c = arc_center(p0, p1, R)
        a0 = math.atan2(p0[1]-c[1], p0[0]-c[0]); a1 = math.atan2(p1[1]-c[1], p1[0]-c[0])
        while a1 < a0: a1 += 2*math.pi
        arcs.append((c, R, a0, a1))
    return arcs

def circle_arcs(cx, cy, R):
    return [((cx, cy), R, -math.pi/2 + k*math.pi/2, -math.pi/2 + (k+1)*math.pi/2) for k in range(4)]

def pt(arc, t):
    (cx, cy), R, a0, a1 = arc; a = a0 + (a1-a0)*t
    return (cx + R*math.cos(a), cy + R*math.sin(a))

def dist_seg(p, a, b):
    vx, vy = b[0]-a[0], b[1]-a[1]; wx, wy = p[0]-a[0], p[1]-a[1]
    t = max(0, min(1, (vx*wx + vy*wy)/(vx*vx + vy*vy)))
    return math.hypot(wx - t*vx, wy - t*vy)

def cut_runs(arcs, a, b, d, N=400):
    """sous-arcs gardés (distance au segment ab >= d), regroupés en tracés continus"""
    seq = [(i, k/N) for i in range(len(arcs)) for k in range(N)]
    keep = [dist_seg(pt(arcs[i], t), a, b) >= d for i, t in seq]
    n = len(seq)
    if all(keep): return [[(i, 0, 1) for i in range(len(arcs))]]
    start = next(k for k in range(n) if keep[k] and not keep[k-1])
    def refine(k0, k1, keep_first):
        (i0, t0), (i1, t1) = seq[k0 % n], seq[k1 % n]
        if i1 != i0: t1 = 1.0
        lo, hi = t0, t1
        for _ in range(50):
            m = (lo+hi)/2
            if (dist_seg(pt(arcs[i0], m), a, b) >= d) == keep_first: lo = m
            else: hi = m
        return i0, (lo+hi)/2
    runs = []; k = start
    while k < start + n:
        if keep[k % n] and not keep[(k-1) % n]:
            i, t = refine(k-1, k, False)
            if t >= 1.0 - 1e-9: i, t = seq[k % n][0], 0.0
            cur = [[i, t, None]]; j = k
            while keep[(j+1) % n] and j+1 < start + n:
                j += 1
                if seq[j % n][0] != cur[-1][0]:
                    cur[-1][2] = 1.0; cur.append([seq[j % n][0], 0.0, None])
            ie, te = refine(j, j+1, True)
            if ie != cur[-1][0]: cur[-1][2] = 1.0; cur.append([ie, 0.0, te])
            else: cur[-1][2] = te
            runs.append(cur); k = j+1
        else: k += 1
    return runs

def path_runs(arcs, runs):
    d = ''
    for run in runs:
        d += 'M' + P(pt(arcs[run[0][0]], run[0][1]))
        for i, t0, t1 in run:
            c, R, a0, a1 = arcs[i]
            large = 1 if (a1-a0)*(t1-t0) > math.pi else 0
            d += 'A%s %s 0 %d 1 %s' % (f(R), f(R), large, P(pt(arcs[i], t1)))
    return d

def full_path(arcs):
    return path_runs(arcs, [[(i, 0, 1) for i in range(len(arcs))]]) + 'Z'

# ---- pièces pleines arrondies (formes convexes) ----
def poly(arcs, off, N=90):
    out = []
    for (cx, cy), R, a0, a1 in arcs:
        for k in range(N):
            a = a0 + (a1-a0)*k/N; r = R + off
            out.append((cx + r*math.cos(a), cy + r*math.sin(a)))
    return out

def clip(pg, n, c):  # garde n·p >= c
    out = []
    for k in range(len(pg)):
        p, q = pg[k-1], pg[k]
        sp, sq = n[0]*p[0]+n[1]*p[1]-c, n[0]*q[0]+n[1]*q[1]-c
        if (sp >= 0) != (sq >= 0):
            t = sp/(sp-sq); out.append((p[0]+t*(q[0]-p[0]), p[1]+t*(q[1]-p[1])))
        if sq >= 0: out.append(q)
    return out

def pieces(arcs, a, b, w, rp):
    """forme pleine (contour +2.5) moins une bande de demi-largeur w autour de la droite ab, coins arrondis rp"""
    pg = poly(arcs, 2.5 - rp)  # forme pleine érodée de rp (rayons des arcs ≫ rp)
    dx, dy = b[0]-a[0], b[1]-a[1]; L = math.hypot(dx, dy); n = (-dy/L, dx/L)
    c0 = n[0]*a[0] + n[1]*a[1]
    out = ''
    for s in (1, -1):
        q = clip(pg, (s*n[0], s*n[1]), s*c0 + w + rp)
        out += '<path fill="#000" stroke="#000" stroke-width="%s" stroke-linejoin="round" d="M%sZ"/>' % (f(2*rp), 'L'.join(P(p) for p in q))
    return out

def line(a, b, w=5):
    return '<path %s d="M%sL%s"/>' % (ST % f(w), P(a), P(b))

def write(out, name, body):
    fn = os.path.join(out, name + '.svg'); assert not os.path.exists(fn), fn
    open(fn, 'w').write(HEAD + body + '</svg>')

def barre_svg(arcs, a, b, gap=3.5, rp=2.5):
    d = 2.5 + gap + 2.5
    return (HEAD + '<path %s d="%s"/>' % (ST % 5, path_runs(arcs, cut_runs(arcs, a, b, d))) + line(a, b) + '</svg>',
            HEAD + pieces(arcs, a, b, 2.5 + gap, rp) + line(a, b) + '</svg>')

def barre(out, name, arcs, a, b, gap=3.5, rp=2.5):
    c, p = barre_svg(arcs, a, b, gap, rp)
    write(out, name, c[len(HEAD):-6]); write(out, name + '-plein', p[len(HEAD):-6])

def vide():  # piste retenue B : cadre fish-eye barré, écart 3,5
    return barre_svg(frame_arcs(), (13, 13), (51, 51))

def pointilles(out, name, arcs, n=12, dash=3.0, w=5, wp=7.0):
    lens = [R*(a1-a0) for c, R, a0, a1 in arcs]; Ptot = sum(lens); per = Ptot/n
    centre = Ptot - lens[-1]/2  # milieu du coin haut-gauche
    for nm, sw, dash in ((name, w, dash), (name + '-plein', wp, max(dash - (wp - w), 0))):  # même longueur visible
        s0 = (centre - dash/2) % per
        write(out, nm, '<path %s stroke-dasharray="%s %s" stroke-dashoffset="%s" d="%s"/>' %
              (ST % f(sw), f(dash), f(per-dash), f(per - s0), full_path(arcs)))

if __name__ == '__main__':
    out = sys.argv[1]
    barre(out, 'vide-a', circle_arcs(32, 32, 17.5), (14, 50), (50, 14))
    barre(out, 'vide-b', frame_arcs(), (13, 13), (51, 51))
    pointilles(out, 'vide-c', frame_arcs())
