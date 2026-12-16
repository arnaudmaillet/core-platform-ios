# Icône édition, version « mine dans le trait » : le trait du bas est coupé en deux
# et la mine (point) du crayon se place dans la coupure.
# usage : python3 edite2.py <dossier de sortie>
import math, os, sys
H = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
K = 'fill="none" stroke="#000" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"'
f = lambda v: ('%.2f' % v).rstrip('0').rstrip('.')
GAP = 3.0          # écart mine ↔ corps du crayon, et mine ↔ trait du bas
R_C, R_P = 3.25, 3.25*9/5   # rayon de la mine : contour (trait 5) / plein (trait 9)

def build(xd, ang, Ht=48, x0=11, x1=53, W=9, point=False):
    """xd : abscisse de la mine ; ang : angle du crayon (degrés au-dessus de l'horizontale) ;
    Ht : hauteur totale visée (plein, mine comprise) ; x0, x1 : extrémités du trait du bas."""
    u = (math.cos(math.radians(ang)), -math.sin(math.radians(ang)))
    d0 = R_C + GAP + 2.5
    bot = max(2.5, R_C, R_P)                         # la mine du plein descend le plus bas
    L = (Ht - 2.5 - bot)/(-u[1]) - d0                # longueur du corps : plein haut de Ht
    # crayon plus couché : on le raccourcit pour que contour et plein restent dans 8–56
    kp = (W-5)/2/(-u[1])
    L = min(L, (56 - 2.5 - xd)/u[0] - d0, (56 - W/2 - xd)/u[0] + kp - d0)
    top = -(d0 + L)*u[1] + 2.5          # du centre de la mine au haut du capuchon
    y = 32 + (top - bot)/2              # centre de la mine sur le trait
    def svg(r, w):
        d = r + GAP + w/2
        a = (xd + d*u[0], y + d*u[1])
        k = (w-5)/2/(-u[1])               # raccourci pour que le haut du capuchon reste au même niveau
        e = (xd + (d0 + L - k)*u[0], y + (d0 + L - k)*u[1])
        g = r + GAP + 2.5
        s = '<path %s d="M%s %sL%s %s"/>' % (K % f(w), f(a[0]), f(a[1]), f(e[0]), f(e[1]))
        s += '<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(xd), f(y), f(r))
        segs = ''
        if point:   # [point][mine][trait] : le morceau de gauche devient un point du diamètre du trait
            s += '<circle cx="%s" cy="%s" r="2.5" fill="#000"/>' % (f(xd - g), f(y))
        elif xd - g > x0: segs += 'M%s %sL%s %s' % (f(x0), f(y), f(xd - g), f(y))
        # le trait de droite garde aussi 3 d'écart avec le bas du corps du crayon
        dy = y - a[1]; need = 2.5 + w/2 + GAP
        xs = max(xd + g, a[0] + math.sqrt(need*need - dy*dy)) if dy < need else xd + g
        if xs < x1: segs += 'M%s %sL%s %s' % (f(xs), f(y), f(x1), f(y))
        s += '<path %s d="%s"/>' % (K % 5, segs)
        return H + s + '</svg>'
    return svg(R_C, 5), svg(R_P, W)

V = {'m1': (27, 60), 'm2': (30, 65), 'm3': (32, 70)}
# [point][mine][trait] : mine à 21,85 pour que le point du plein (plus écarté) reste dans la zone 8–56
VP = {'p1': (21.85, 52), 'p2': (21.85, 56), 'p3': (21.85, 60)}

if __name__ == '__main__':
    out = sys.argv[1]
    sel = sys.argv[2] if len(sys.argv) > 2 else 'm'
    for k, p in (V if sel == 'm' else VP).items():
        c, pl = build(*p, point=(sel == 'p'))
        for nm, s in (('edition-' + k, c), ('edition-' + k + '-plein', pl)):
            fn = os.path.join(out, nm + '.svg'); assert not os.path.exists(fn), fn
            open(fn, 'w').write(s)
