# Icône channel (diffusion) — mégaphone : A simple, B avec ondes, C incliné
# Le corps (culasse + pavillon) est dessiné comme ligne médiane : contour = trait de 5, plein = corps élargi de 2,5.
# usage : python3 megaphone.py <dossier de sortie>
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import lisse
f = lambda v: ('%.2f' % v).rstrip('0').rstrip('.')
K = 'fill="none" stroke="#000" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'

def geometrie(x0=0, xc=10, xm=36, hc=7, hm=19, poignee=True):
    """culasse de x0 à xc (demi-hauteur hc), pavillon de xc à xm (demi-hauteur hm), axe y = 0"""
    corps = [(x0, -hc), (xc, -hc), (xm, -hm), (xm, hm), (xc, hc), (x0, hc)]
    traits = [[(xc + 3, hc + 1.5), (xc + 6, hc + 12)]] if poignee else []
    return corps, traits

def place(corps, traits, ondes=(), ang=0.0, ech=1.0, dx=0.0, dy=0.0):
    a = math.radians(ang)
    T = lambda p: (32 + dx + ech*(p[0]*math.cos(a) - p[1]*math.sin(a)), 32 + dy + ech*(p[0]*math.sin(a) + p[1]*math.cos(a)))
    body = '<path fill="#000" d="M%sZ"/>' % 'L'.join('%s %s' % (f(x), f(y)) for x, y in map(T, corps))
    ex = ''.join('<path %s d="M%s"/>' % (K, 'L'.join('%s %s' % (f(x), f(y)) for x, y in map(T, t))) for t in traits)
    for (cx, cy, r, a0, a1) in ondes:   # arcs d'ondes, angles en degrés
        P = [T((cx + r*math.cos(math.radians(a0 + (a1 - a0)*i/40)), cy + r*math.sin(math.radians(a0 + (a1 - a0)*i/40)))) for i in range(41)]
        ex += '<path %s d="M%s"/>' % (K, 'L'.join('%s %s' % (f(x), f(y)) for x, y in P))
    return body, ex

def construire(corps, traits, ondes=(), ang=0.0, ech=1.0, rc=1.5, ro=2.5):
    # recentrage sur le cadre du plein
    # premier centrage approximatif sur les points de la géométrie (pour rester dans la toile), puis centrage fin
    a = math.radians(ang)
    pts = list(corps) + [p for t in traits for p in t] + [(cx + r*math.cos(math.radians(u)), cy + r*math.sin(math.radians(u))) for (cx, cy, r, a0, a1) in ondes for u in (a0, 0, a1)]
    X = [ech*(x*math.cos(a) - y*math.sin(a)) for x, y in pts]; Y = [ech*(x*math.sin(a) + y*math.cos(a)) for x, y in pts]
    ddx, ddy = -(min(X) + max(X))/2, -(min(Y) + max(Y))/2
    b, ex = place(corps, traits, ondes, ang, ech, ddx, ddy)
    x0, y0, x1, y1 = lisse.bbox(b.replace('fill="#000"', 'fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round"') + ex)
    b, ex = place(corps, traits, ondes, ang, ech, ddx + 32 - (x0 + x1)/2, ddy + 32 - (y0 + y1)/2)
    return lisse.trait(b, ro=ro, ep=5, rc=rc, extra=ex)

def piste_a():
    c, t = geometrie(); return construire(c, t, ech=1.15)

def piste_b():   # plus petit, deux ondes devant le pavillon
    c, t = geometrie(poignee=True)
    ondes = [(36, 0, 10, -35, 35), (36, 0, 18, -35, 35)]   # 3 d'écart avec le pavillon et entre les ondes
    return construire(c, t, ondes, ech=0.79)

def piste_c():   # incliné vers le haut
    c, t = geometrie(); return construire(c, t, ang=-18, ech=1.05)

# --- M-C lissé et bombé (fish-eye) : bords en arcs (flèche = alpha × longueur), coins arrondis, tracé exact ---
from blib import bulged

def piste_c_fisheye(alpha, r_dos=4.0, r_bouche=5.5, r_creux=3.0, ang=-18, ech=1.05):
    corps, traits = geometrie()
    a = math.radians(ang)
    def poser(dx, dy):
        T = lambda p: (32 + dx + ech*(p[0]*math.cos(a) - p[1]*math.sin(a)), 32 + dy + ech*(p[0]*math.sin(a) + p[1]*math.cos(a)))
        V = [T(p) for p in corps]
        R = [r_dos, r_creux, r_bouche, r_bouche, r_creux, r_dos]      # rayons sur la ligne médiane
        d = bulged(V, R, alpha)
        p0, p1 = traits[0]; p0 = (p0[0], p0[1] - 3)        # départ de la poignée un peu dans le corps, coupé ensuite au bord
        poignee = 'M%s' % 'L'.join('%s %s' % (f(x), f(y)) for x, y in map(T, (p0, p1)))
        return d, poignee
    X = [ech*(x*math.cos(a) - y*math.sin(a)) for x, y in corps + traits[0]]
    Y = [ech*(x*math.sin(a) + y*math.cos(a)) for x, y in corps + traits[0]]
    dx, dy = -(min(X) + max(X))/2, -(min(Y) + max(Y))/2
    cadre = lambda d, pg: lisse.bbox('<path fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round" d="%s"/><path %s d="%s"/>' % (d, K, pg))
    for _ in range(3):   # recentrage et mise à l'échelle : plus grande dimension 47,5 (le bombé élargit la forme)
        d, pg = poser(dx, dy); x0, y0, x1, y1 = cadre(d, pg)
        k = min(1.0, 47.5 / max(x1 - x0, y1 - y0)) if _ == 0 else 1.0
        ech *= k; dx = (dx + 32 - (x0 + x1)/2) * k + 0; dy = (dy + 32 - (y0 + y1)/2) * k
    d, pg = poser(dx, dy)
    return lisse.trait('<path fill="#000" d="%s"/>' % d, ro=0, ep=5, rc=0, extra='<path %s d="%s"/>' % (K, pg))

PISTES = {'megaphone-a': piste_a, 'megaphone-b': piste_b, 'megaphone-c': piste_c,
          'megaphone-c1': lambda: piste_c_fisheye(0.004),  # lissé seulement (coins plus ronds, bords presque droits)
          'megaphone-c2': lambda: piste_c_fisheye(0.05),   # lissé + léger bombé
          'megaphone-c3': lambda: piste_c_fisheye(0.09)}   # lissé + bombé marqué

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or PISTES):
        c, p = PISTES[nm]()
        for suf, s in (('', c), ('-plein', p)):
            fn = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn), fn
            open(fn, 'w').write(lisse.H + s + '</svg>')
