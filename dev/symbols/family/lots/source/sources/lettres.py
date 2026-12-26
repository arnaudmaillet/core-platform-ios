# Lettres des icônes (2026-12-24, style A « sommet arrondi ») : A à pointe ronde et jambes droites, minuscules à panse ovale.
# Chaque lettre remplit une boîte EXTÉRIEURE (x0, y0, x1, y1) avec un trait w : contour et plein gardent ainsi les mêmes écarts.
# Utilisé par lot5.py (abc, texte, lettre, lettre-surlignee, taille-texte) et lot4.py (eclair-auto).
import math
def f(v): return ('%.2f' % v).rstrip('0').rstrip('.')
def bords(x0, y0, x1, y1, w): h = w/2; return x0+h, y0+h, x1-h, y1-h

def A(x0, y0, x1, y1, w, k=.64):       # sommet : arc de rayon ra, jambes tangentes ; barre à la hauteur k
    X0, Y0, X1, Y1 = bords(x0, y0, x1, y1, w); m = (X0+X1)/2; L = X1-X0
    ra = .17*L; cy = Y0 + ra; D = math.hypot(m-X0, Y1-cy)
    t = math.atan2(Y1-cy, X0-m) + math.acos(ra/D)
    tx, ty = m + ra*math.cos(t), cy + ra*math.sin(t)
    s = round((Y0 + k*(Y1-Y0) - Y1)/(ty-Y1)*400)/400; yb = Y0 + k*(Y1-Y0); xb = X0 + s*(tx-X0)
    return 'M%s %sL%s %sA%s %s 0 0 1 %s %sL%s %sM%s %sH%s' % (f(X0), f(Y1), f(tx), f(ty), f(ra), f(ra), f(2*m-tx), f(ty), f(X1), f(Y1), f(xb), f(yb), f(2*m-xb))
def panse(X0, Y0, X1, Y1, q=.62):     # ovale légèrement carré (superellipse)
    mx, my = (X0+X1)/2, (Y0+Y1)/2; a, b = (X1-X0)/2, (Y1-Y0)/2
    C = lambda *v: 'C' + ' '.join(f(t) for t in v)
    return 'M%s %s' % (f(mx), f(Y0)) + C(mx+q*a, Y0, X1, my-q*b, X1, my) + C(X1, my+q*b, mx+q*a, Y1, mx, Y1) + \
        C(mx-q*a, Y1, X0, my+q*b, X0, my) + C(X0, my-q*b, mx-q*a, Y0, mx, Y0) + 'Z'
def a_(x0, y0, x1, y1, w):      # jambage fondu en haut dans la panse, pied droit en bas
    X0, Y0, X1, Y1 = bords(x0, y0, x1, y1, w)
    return panse(X0, Y0, X1, Y1) + 'M%s %sV%s' % (f(X1), f((Y0+Y1)/2), f(Y1))
def b_(x0, y0, x1, y1, w, haut):  # hampe fondue en bas dans la panse
    X0, Y0, X1, Y1 = bords(x0, y0, x1, y1, w)
    return panse(X0, Y0, X1, Y1) + 'M%s %sV%s' % (f(X0), f(haut + w/2), f((Y0+Y1)/2))
def c_(x0, y0, x1, y1, w, q=.62):
    X0, Y0, X1, Y1 = bords(x0, y0, x1, y1, w); mx, my = (X0+X1)/2, (Y0+Y1)/2; a, b = (X1-X0)/2, (Y1-Y0)/2
    def moitie(t0):                    # quart supérieur droit coupé à t0, puis quart gauche
        p = [(mx, Y0), (mx+q*a, Y0), (X1, my-q*b), (X1, my)]; r = []
        while len(p) > 1: r.append(p); p = [((1-t0)*u[0]+t0*v[0], (1-t0)*u[1]+t0*v[1]) for u, v in zip(p, p[1:])]
        r.append(p); return [r[3][0], r[2][0], r[1][0], (mx, Y0)]
    e, c1, c2, m = moitie(.62); mir = lambda z: (z[0], 2*my - z[1]); g = lambda *z: ' '.join('%s %s' % (f(u), f(v)) for u, v in z)
    return 'M' + g(e) + 'C' + g(c1, c2, m) + 'C' + g((mx-q*a, Y0), (X0, my-q*b), (X0, my)) + 'C' + g((X0, my+q*b), (mx-q*a, Y1), (mx, Y1)) + 'C' + g(mir(c2), mir(c1), mir(e))
