# Lot 1 — alertes et statuts (remplace les SF Symbols listés dans ../correspondance-sf.md)
# usage : python3 lot1.py <dossier de sortie> [noms…]
# Mêmes outils que reglages.py : contour et plein en SVG brut, puis fin() (recentrage + lisse).
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'reglages.py')}
exec(open(os.path.join(ICI, 'reglages.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, chemin, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc chemin lisse GAP K'.split())
from blib import bulged

C, RR = (32, 32), 21.5          # cercle de la famille (celui d'envoi)
ROND = cercle(32, 32, RR)
def dans_cercle(signe, w=5):
    """contour : cercle + signe en trait ; plein : disque avec le signe détouré"""
    return ROND + signe, masque(disque(32, 32, RR + 2.5, '#fff'), signe)

BANG = lambda y0, y1, yd, rd=3.1: st('M32 %sV%s' % (f(y0), f(y1))) + disque(32, yd, rd)

def alerte():
    tri = bulged([(32, 9.5), (54, 51), (10, 51)], [6.5, 6.5, 6.5], 0.035)
    signe = BANG(24.5, 33.5, 41.5)
    return st(tri) + signe, masque(fill(tri, '#fff'), signe)

def avertissement(): return dans_cercle(BANG(21.5, 33, 41.8))
def info(): return dans_cercle(disque(32, 21.5, 3.1) + st('M32 29.5V42'))
def question():
    q = st('M25.3 25.6A6.8 6.8 0 1 1 35.4 31.4C33.3 32.6 32 33.9 32 35.5') + disque(32, 44.3, 3.1)
    return dans_cercle(q)
def valide(): return dans_cercle(st('M22.5 32.5L29 39L41.5 25.5'))
def croix_cercle(): return dans_cercle(st('M25 25L39 39M39 25L25 39'))
def ajouter_cercle(): return dans_cercle(st('M32 23.5V40.5M23.5 32H40.5'))
def retirer_cercle(): return dans_cercle(st('M23.5 32H40.5'))
def horloge(): return dans_cercle(st('M32 20.5V32L39.5 37'))
def interdit():
    s = st('M17.3 17.3L46.7 46.7')
    return ROND + s, masque(disque(32, 32, RR + 2.5, '#fff'), st('M17.3 17.3L46.7 46.7', 5))
def rond(): return ROND, disque(32, 32, RR + 2.5)
def rond_pointille(n=12):
    L = 2*math.pi*RR/n
    tirets = '<circle cx="32" cy="32" r="%s" %s stroke-dasharray="%s %s" transform="rotate(-82 32 32)"/>' % (
        f(RR), K % ('#000', 5), f(L*0.38), f(L*0.62))
    return tirets, tirets + disque(32, 32, 12.5)
def coche(): return st('M13 33.5L25 45.5L51 19'), st('M13 33.5L25 45.5L51 19', 7.5)
def fermer():
    x = 'M15.5 15.5L48.5 48.5M48.5 15.5L15.5 48.5'
    return st(x), st(x, 7.5)
def options():
    pts = (15.5, 32, 48.5)
    return ''.join(disque(x, 32, 4) for x in pts), ''.join(disque(x, 32, 5.5) for x in pts)

def certifie(n=8, a=1.9):
    pts = []
    for k in range(240):
        t = 2*math.pi*k/240
        r = 19.5 + a*math.cos(n*t)
        pts.append((32 + r*math.cos(t - math.pi/2), 32 + r*math.sin(t - math.pi/2)))
    sceau = 'M' + 'L'.join(P(p) for p in pts) + 'Z'
    signe = st('M23.5 32.5L29.5 38.5L40.5 26.5')
    return st(sceau) + signe, masque(fill(sceau, '#fff'), signe)

def sablier():
    verre = ('M19.5 13.5H44.5C44.5 23.5 36 27.5 36 32C36 36.5 44.5 40.5 44.5 50.5H19.5'
             'C19.5 40.5 28 36.5 28 32C28 27.5 19.5 23.5 19.5 13.5Z')
    barres = st('M14.5 11.5H49.5M14.5 52.5H49.5')
    sable = fill('M24.5 48C26 43.5 29.5 42 32 42C34.5 42 38 43.5 39.5 48Z', '#000', 1)
    return st(verre) + barres + sable, fill(verre) + barres

WIFI_C = (32, 47.5)
def _wifi(cx=32, cy=47.5, rs=(10, 18.5, 27), a=45):
    """contour : arcs ±a autour de (cx, cy) + point ; plein : part de pizza (secteur plein, coins arrondis)"""
    sa, ca = math.sin(math.radians(a)), math.cos(math.radians(a))
    arcs = ''.join('M%sA%s %s 0 0 1 %s' % (P((cx - r*sa, cy - r*ca)), f(r), f(r), P((cx + r*sa, cy - r*ca))) for r in rs)
    R_ = rs[-1] + 2.5
    part = 'M%s %sL%sA%s %s 0 0 1 %sZ' % (f(cx), f(cy), P((cx - R_*sa, cy - R_*ca)), f(R_), f(R_), P((cx + R_*sa, cy - R_*ca)))
    return st(arcs) + disque(cx, cy, 3.6), fill(part, '#000', 5)

def wifi(): return _wifi()

def wifi_barre():
    c, p = _wifi()
    barre = 'M16 15.5L48 52'
    coupe = st(barre, 5 + 2*GAP, '#fff') + st(barre)
    return c + coupe, p + coupe

def wifi_alerte():
    c, p = _wifi(25, 47.5, (8, 15, 22))
    bang = st('M49 28V38') + disque(49, 45.5, 3.1)
    zone = st('M49 28V38', 5 + 2*GAP, '#fff') + disque(49, 45.5, 3.1 + GAP, '#fff')
    return c + zone + bang, p + zone + bang

def masquer():
    c0, p0 = R['oeil']()
    barre = 'M15 13.5L49 50.5'
    coupe = st(barre, 5 + 2*GAP, '#fff') + st(barre)      # trait blanc élargi = écart de 3 de part et d'autre
    return c0 + coupe, p0 + coupe

def erreur_synchro(r=19.5):
    def arc(a0, a1):
        p0 = (32 + r*math.cos(math.radians(a0)), 32 + r*math.sin(math.radians(a0)))
        p1 = (32 + r*math.cos(math.radians(a1)), 32 + r*math.sin(math.radians(a1)))
        # pointe au bout : petit crochet tangent
        t = math.radians(a1); tg = (-math.sin(t), math.cos(t)); nr = (math.cos(t), math.sin(t))
        h = (p1[0] - 7*tg[0] + 5.5*nr[0], p1[1] - 7*tg[1] + 5.5*nr[1])
        return 'M%sA%s %s 0 0 1 %sL%s' % (P(p0), f(r), f(r), P(p1), P(h))
    fl = st(arc(200, 330) + arc(20, 150))
    return fl + BANG(25, 32.5, 39.5, 2.9), fl.replace('stroke-width="5"', 'stroke-width="7"') + st('M32 24.5V31', 6) + disque(32, 39.5, 3.3)

PISTES = {'alerte': alerte, 'avertissement': avertissement, 'erreur-synchro': erreur_synchro, 'coche': coche,
          'valide': valide, 'certifie': certifie, 'info': info, 'question': question, 'fermer': fermer,
          'croix-cercle': croix_cercle, 'ajouter-cercle': ajouter_cercle, 'retirer-cercle': retirer_cercle,
          'rond': rond, 'rond-pointille': rond_pointille, 'interdit': interdit, 'horloge': horloge,
          'sablier': sablier, 'wifi': wifi, 'wifi-barre': wifi_barre, 'wifi-alerte': wifi_alerte, 'options': options, 'masquer': masquer}
RO_PLEIN = {'alerte': 1.0, 'info': 1.0, 'question': 1.0, 'avertissement': 1.0, 'erreur-synchro': 1.0}   # petits écarts entre point et barre
def construire(nm):
    c, p, bb = R['fin'](*PISTES[nm](), ro=RO_PLEIN.get(nm, R['RO']))
    return c, p, bb

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(PISTES)):
        print(nm, end=' ', flush=True)
        c, p, bb = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            open(os.path.join(out, nm + suf + '.svg'), 'w').write(lisse.H + b + '</svg>')
        print('taille', round(bb[2]-bb[0], 1), '×', round(bb[3]-bb[1], 1))
