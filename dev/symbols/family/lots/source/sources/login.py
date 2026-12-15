# Icône connexion / login — pistes A (porte + flèche), B (clé), C (profil + flèche)
# usage : python3 login.py <dossier de sortie>
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lisse
ns = {}; exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'vide.py')).read().split('\nif __name__')[0], ns)
frame_arcs, cut_runs, path_runs, poly, clip = ns['frame_arcs'], ns['cut_runs'], ns['path_runs'], ns['poly'], ns['clip']
f = ns['f']; P = ns['P']
K = 'fill="none" stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"'
GAP = 3.0
RC, RCP, RO = 0.6, 0.6, 2.3    # fermeture contour / plein (< écart/2 pour ne pas boucher les écarts de 3), ouverture

def stroke(d, w=5, col='#000'): return '<path %s d="%s"/>' % (K % (col, f(w)), d)
def masked(white, black):
    return ('<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">' + white + black +
            '</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>')

# ---------- A : porte + flèche ----------
def porte(xc=24, ay=32, ax0=10, tip=41, arm=8.5):
    arcs = frame_arcs()
    ns['dist_seg'] = lambda p, a, b: p[0]          # garde x >= xc
    runs = cut_runs(arcs, None, None, xc)
    ns['dist_seg'] = dist_seg_orig
    fleche = 'M%s %sH%s M%s %sL%s %sL%s %s' % (f(ax0), f(ay), f(tip), f(tip-arm), f(ay-arm), f(tip), f(ay), f(tip-arm), f(ay+arm))
    c = stroke(path_runs(arcs, runs)) + stroke(fleche)
    # plein : battant plein (coins gauches arrondis par l'ouverture), flèche détourée avec un écart
    pg = clip(poly(arcs, 2.5), (1, 0), xc - 2.5)
    slab = '<path fill="#fff" d="M%sZ"/>' % 'L'.join(P(p) for p in pg)
    p = masked(slab, stroke(fleche, 5 + 2*GAP, '#000')) + stroke(fleche)
    return c, p
dist_seg_orig = ns['dist_seg']

# ---------- B : clé ----------
def cle(c0=(20.5, 43.5), rb=8.0, L=40.0, dents=((40.0, 6.0), (32.5, 5.0)), ang=45, hole=3.5):
    u = (math.cos(math.radians(ang)), -math.sin(math.radians(ang))); n = (-u[1], u[0])  # n : perpendiculaire vers le bas-droite
    pt = lambda d, e=0: (c0[0] + d*u[0] + e*n[0], c0[1] + d*u[1] + e*n[1])
    tige = 'M%sL%s' % (P(pt(rb)), P(pt(L)))
    dd = ''.join('M%sL%s' % (P(pt(d)), P(pt(d, l))) for d, l in dents)
    anneau = '<circle cx="%s" cy="%s" r="%s" %s/>' % (f(c0[0]), f(c0[1]), f(rb), K % ('#000', 5))
    c = anneau + stroke(tige + dd)
    p = ('<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(c0[0]), f(c0[1]), f(rb + 2.5)) +
         stroke('M%sL%s' % (P(c0), P(pt(L))) + dd))
    # trou de l'anneau
    p = masked(p.replace('#000', '#fff'), '<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(c0[0]), f(c0[1]), f(hole)))
    return c, p

# ---------- C : profil + flèche entrante ----------
def profil():
    tete_c = '<circle cx="25" cy="20" r="9.5" %s/>' % (K % ('#000', 5))
    corps = 'M10.9 48C10.5 39.8 13.4 38 25 38C36.6 38 39.5 39.8 39.1 48A5 5 0 0 1 34.5 53H15.5A5 5 0 0 1 10.9 48Z'
    fl = 'M53.5 29H42.5M49.5 22L42.5 29L49.5 36'
    c = tete_c + stroke(corps) + stroke(fl)
    p = ('<circle cx="25" cy="20" r="12" fill="#000"/>' +
         '<path fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round" d="%s"/>' % corps + stroke(fl))
    return c, p

def centre(body):
    x0, y0, x1, y1 = lisse.bbox(body)
    return 32 - (x0 + x1) / 2, 32 - (y0 + y1) / 2, (x0, y0, x1, y1)

def fin(c, p, recentrer=True):
    dx, dy, bb = centre(p) if recentrer else (0, 0, None)
    g = lambda b: '<g transform="translate(%s %s)">%s</g>' % (f(dx), f(dy), b)
    return lisse.lisse(g(c), rc=RC), lisse.lisse(g(p), rc=RCP, ro=RO), (dx, dy, bb)

PISTES = {'login-a': porte, 'login-b': cle, 'login-c': profil}

if __name__ == '__main__':
    out = sys.argv[1]
    for nm, fn in PISTES.items():
        c, p = fn()
        cc, pp, info = fin(c, p, recentrer=(nm != 'login-c'))
        print(nm, 'décalage', [round(v, 2) for v in info[:2]], 'cadre plein', info[2] and [round(v, 2) for v in info[2]])
        for suf, s in (('', cc), ('-plein', pp)):
            fn_ = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn_), fn_
            open(fn_, 'w').write(lisse.H + s + '</svg>')
