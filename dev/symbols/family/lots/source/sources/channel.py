# Icône channel de discussion — pistes A (dièse), B (bulle + dièse), C (deux bulles)
# usage : python3 channel.py <dossier de sortie>
import os, sys
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import lisse
f = lambda v: ('%.2f' % v).rstrip('0').rstrip('.')
K = 'fill="none" stroke="#000" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"'
GAP = 3.0
# bulle de commentaire-a-lignes (forme extérieure, contour = bande de 5)
BULLE = ('M20.221 10.214A97.5 97.5 0 0 1 43.779 10.214A13.5 13.5 0 0 1 55.566 22.13A71.542 71.542 0 0 1 55.566 37.87'
         'A13.5 13.5 0 0 1 43.779 49.786A97.5 97.5 0 0 1 36.016 50.417A14 14 0 0 0 28.14 53.245A5.2 5.2 0 0 1 20.978 52.396'
         'A14 14 0 0 0 16.108 48.602A13.5 13.5 0 0 1 8.434 37.87A71.542 71.542 0 0 1 8.434 22.13A13.5 13.5 0 0 1 20.221 10.214Z')

def diese(cx, cy, w, h, ecart_v, ecart_h, pente, ins=0.0):
    """# : deux horizontales (longueur w) et deux verticales penchées (hauteur h) ; ins raccourcit chaque bout"""
    d = ''
    for yy in (cy - ecart_h/2, cy + ecart_h/2):
        d += 'M%s %sH%s' % (f(cx - w/2 + ins), f(yy), f(cx + w/2 - ins))
    k = (h/2 - ins) / (h/2)
    for xx in (cx - ecart_v/2, cx + ecart_v/2):
        d += 'M%s %sL%s %s' % (f(xx + pente*k), f(cy - h/2 + ins), f(xx - pente*k), f(cy + h/2 - ins))
    return d

def piste_a():   # dièse seul ; plein = trait de 9 (comme chevron), bouts rentrés de 2
    c = '<path %s d="%s"/>' % (K % 5, diese(32, 32, 41, 41, 16, 15, 2.5))
    p = '<path %s d="%s"/>' % (K % 9, diese(32, 32, 41, 41, 16, 15, 2.5, ins=2))
    return lisse.lisse(c, rc=0.6), lisse.lisse(p, rc=0.6)

def piste_b():   # bulle de commentaire + dièse
    di = '<path %s d="%s"/>' % (K % 5, diese(32, 30.2, 25, 18.8, 9, 8.5, 1.0))
    A = lisse.raster('<path fill="#000" d="%s"/>' % BULLE) > 0.5
    D = lisse.raster(di) > 0.5
    contour = (A & ~lisse.erode(A, 5)) | D
    plein = A & ~D
    return lisse.trace(lisse.morpho(contour, 0.6, 0)), lisse.trace(plein)

def piste_c(s=0.68, avant=(24, 37), arriere=(39.4, 27)):   # deux bulles : l'une devant, l'autre derrière en haut à droite (sans queue)
    import numpy as np
    def g(cx, cy, queue=True):
        clip = '' if queue else '<clipPath id="q"><rect x="0" y="0" width="64" height="50.9"/></clipPath>'
        attr = '' if queue else ' clip-path="url(#q)"'
        return clip + '<g transform="translate(%s %s) scale(%s) translate(-32 -31.7)"><path fill="#000"%s d="%s"/></g>' % (f(cx), f(cy), f(s), attr, BULLE)
    def masques(dx, dy):
        F = lisse.raster(g(avant[0] + dx, avant[1] + dy)) > 0.5
        B = lisse.raster(g(arriere[0] + dx, arriere[1] + dy, queue=False)) > 0.5
        B = lisse.morpho(B, 0, 2.5)                       # coins du bas de la bulle arrière arrondis après la coupe
        return F, B
    F, B = masques(0, 0)
    ys, xs = np.nonzero(F | B); S = lisse.S
    dx = 32 - (xs.min() + xs.max() + 1) / 2 / S; dy = 32 - (ys.min() + ys.max() + 1) / 2 / S
    F, B = masques(dx, dy)
    bandF = F & ~lisse.erode(F, 5); bandB = B & ~lisse.erode(B, 5)
    cache = lisse.dilate(F, GAP)
    contour = bandF | (bandB & ~cache)
    plein = F | (B & ~cache)
    return lisse.trace(lisse.morpho(contour, 0.6, 2.3)), lisse.trace(lisse.morpho(plein, 0.6, 2.3))

PISTES = {'channel-a': piste_a, 'channel-b': piste_b, 'channel-c': piste_c}

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or PISTES):
        c, p = PISTES[nm]()
        for suf, s in (('', c), ('-plein', p)):
            fn = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn), fn
            open(fn, 'w').write(lisse.H + s + '</svg>')
