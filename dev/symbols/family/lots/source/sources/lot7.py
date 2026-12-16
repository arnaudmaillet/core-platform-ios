# Lot 7 — éditeur : réglages image (voir ../correspondance-sf.md)
# usage : python3 lot7.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
WP = 6.5
RR = 21.5

# ---------- lune : croissant ----------
def lune(r=19, rc=15, c2=(42, 22)):
    m = '<mask id="lu" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">%s%s</mask>' % (
        disque(32, 32, r, '#fff'), disque(*c2, rc, '#000'))
    corps = m + '<rect width="64" height="64" fill="#000" mask="url(#lu)"/>'
    return lisse.trait(corps, ro=1.0, ep=5)

# ---------- contraste : cercle à moitié rempli ----------
def contraste():
    demi = 'M32 %sA%s %s 0 0 0 32 %sZ' % (f(32 - RR), f(RR), f(RR), f(32 + RR))
    return cercle(32, 32, RR) + fill(demi, '#000', 0.01), cercle(32, 32, RR - 1, '#000', 7) + fill(demi, '#000', 0.01)

# ---------- saturation : goutte à moitié pleine ----------
def _goutte(cy=37, r=15, ty=11.5):
    d = cy - ty; a = math.asin(r/d)               # tangentes depuis la pointe
    tx = r*math.cos(a); tyy = cy - r*math.sin(a)
    return 'M32 %sL%s %sA%s %s 0 1 1 %s %sZ' % (f(ty), f(32 + tx), f(tyy), f(r), f(r), f(32 - tx), f(tyy))
def saturation(niveau=38.5):
    g = _goutte()
    corps = fill(g, '#000', 0.01)
    cc, _ = lisse.trait(corps, ro=1.5, ep=5)
    cp, _ = lisse.trait(corps, ro=1.5, ep=7)
    bas = masque(fill(g, '#fff', 0.01), '<rect width="64" height="%s" fill="#000"/>' % f(niveau))
    return cc + bas, cp + bas

# ---------- température : thermomètre à moitié ----------
def temperature(x=28, haut=17, cb=42, rb=10.5, l=7):
    tube = 'M%s %sV%sA%s %s 0 1 1 %s %sV%sA%s %s 0 0 1 %s %sZ' % (
        f(x + l), f(haut), f(cb - math.sqrt(rb*rb - l*l)), f(rb), f(rb), f(x - l), f(cb - math.sqrt(rb*rb - l*l)),
        f(haut), f(l), f(l), f(x + l), f(haut))
    cc, pp = lisse.trait(fill(tube, '#000', 0.01), ro=1.0, ep=5)
    mercure = disque(x, cb, 5) + st('M%s %sV%s' % (f(x), f(cb), f(29)), 3)
    graduations = st('M42.5 17H48M42.5 24.5H48M42.5 32H46', 5)
    vide = st('M%s %sV%s' % (f(x), f(haut - 1), f(25)), 3, '#fff')
    return cc + mercure + graduations, pp + vide + graduations

# ---------- tourbillon ----------
def tourbillon(r=7):
    bras = 'M%s 32C%s 20 33 13.5 49 13.5M%s 32C%s 44 31 50.5 15 50.5' % (f(32 - r), f(32 - r), f(32 + r), f(32 + r))
    return cercle(32, 32, r) + st(bras), disque(32, 32, r + 2.5) + disque(32, 32, 3, '#fff') + st(bras, WP)

# ---------- vagues ----------
def vagues(a=3, ys=(17, 32, 47)):
    d = ''.join('M11.5 %sQ16.6 %s 21.75 %sT32 %sT42.25 %sT52.5 %s' % (f(y), f(y - 2*a), f(y), f(y), f(y), f(y)) for y in ys)
    return st(d), st(d, WP)

PISTES = {'lune': lune, 'contraste': contraste, 'saturation': saturation, 'temperature': temperature,
          'tourbillon': tourbillon, 'vagues': vagues}
RO_PLEIN = {'temperature': 1.0, 'tourbillon': 1.0, 'vagues': 1.0}

def construire(nm):
    c, p = PISTES[nm]()
    return R['R']['fin'](c, p, ro=RO_PLEIN.get(nm, R['R']['RO']))

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(PISTES)):
        print(nm, end=' ', flush=True)
        c, p, bb = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            open(os.path.join(out, nm + suf + '.svg'), 'w').write(lisse.H + b + '</svg>')
        print('taille', round(float(bb[2]-bb[0]), 1), '×', round(float(bb[3]-bb[1]), 1))
