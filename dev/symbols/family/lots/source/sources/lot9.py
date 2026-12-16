# Lot 9 — wallet, émotes et fêtes (voir ../correspondance-sf.md)
# usage : python3 lot9.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
RR = 21.5
ROND = cercle(32, 32, RR)
def deux(d, w=WP): return st(d), st(d, w)
def dans_cercle(signe): return ROND + signe, masque(disque(32, 32, RR + 2.5, '#fff'), signe)
def _ns(fichier):
    ns = {'__file__': os.path.join(ICI, fichier)}
    exec(open(os.path.join(ICI, fichier)).read().split('\nif __name__')[0], ns)
    return ns
def echelle(b, k, dx=0, dy=0):
    return '<g transform="translate(%s %s) scale(%s) translate(-32 -32)">%s</g>' % (f(32 + dx), f(32 + dy), f(k), b)

# ---------- cœur dans un cercle (cœur de la famille réduit) ----------
def coeur_cercle():
    _, p = _ns('coeur.py')['construire']('coeur-k2')
    return dans_cercle(echelle(p, 0.46, 0, 0.8))

# ---------- flamme ----------
FLAMME = ('M31.5 9.5C33 18 46.5 24 46.5 38.5A14.5 14.5 0 0 1 17.5 38.5C17.5 31.5 20.5 27 24 23.5'
          'C25 28 27.5 31 30.5 32C32 24.5 29.5 17 31.5 9.5Z')
def flamme(): return lisse.trait(fill(FLAMME, '#000', 0.01), ro=0.6, ep=5)

# ---------- cadeau ----------
def cadeau():
    cou = 'M15.5 20.5H48.5A3.5 3.5 0 0 1 52 24V27.5A1.5 1.5 0 0 1 50.5 29H13.5A1.5 1.5 0 0 1 12 27.5V24A3.5 3.5 0 0 1 15.5 20.5Z'
    boite = 'M15 29V46.5A6 6 0 0 0 21 52.5H43A6 6 0 0 0 49 46.5V29'
    noeud = 'M32 20.5C29 13.5 20.5 11.5 21 16.5C21.5 20 27.5 20.5 32 20.5C36.5 20.5 42.5 20 43 16.5C43.5 11.5 35 13.5 32 20.5'
    ruban = 'M32 20.5V52.5'
    c = st(cou) + st(boite) + st(ruban) + st(noeud, 4.5)
    corps = fill(cou) + fill(boite + 'Z')
    p = masque(corps.replace('#000', '#fff'), st('M10 29H54', 3) + st('M32 23V56', 3.5)) + st(noeud, 5.5)
    return c, p

# ---------- palette ----------
def palette():
    m = '<mask id="pa" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">%s%s</mask>' % (
        disque(32, 32, 19, '#fff'), disque(42.5, 41.5, 7.5, '#000'))
    corps = m + '<rect width="64" height="64" fill="#000" mask="url(#pa)"/>'
    cc, pp = lisse.trait(corps, ro=1.2, ep=5)
    pts = ((22.5, 27), (30, 19.5), (40.5, 21.5), (22, 37.5))
    return cc + ''.join(disque(x, y, 3.4) for x, y in pts), pp + ''.join(disque(x, y, 3.6, '#fff') for x, y in pts)

# ---------- appli avec pastille ----------
def appli_badge():
    car = rect_fe(11.5, 15.5, 48.5, 52.5, 10, 0.012)
    bx, by, br = 46.5, 17.5, 7
    zone = disque(bx, by, br + GAP, '#fff'); pas = disque(bx, by, br)
    return st(car) + zone + pas, fill(car) + zone + pas

# ---------- lien externe ----------
def lien_externe(): return dans_cercle(st('M24.5 39.5L39 25M28 24.5H39.5V36'))

# ---------- couverts ----------
def couverts():
    fourchette = 'M14.5 11.5V21.5A5.5 5.5 0 0 0 25.5 21.5V11.5M20 11.5V52.5'
    lame = 'M45 52.5V11.5C40 14 37.5 21.5 37.5 31.5H45'
    c = st(fourchette) + st(lame)
    p = st(fourchette, WP) + fill(lame + 'Z', '#000', WP) + st('M45 31.5V52.5', WP)
    return c, p

# ---------- feuille ----------
FEUILLE = 'M17.5 46.5C15 27.5 30.5 12.5 50.5 13.5C51.5 33.5 36.5 49 17.5 46.5Z'
def feuille():
    nerv = 'M12 52L37.5 26.5'
    return st(FEUILLE) + st(nerv), masque(fill(FEUILLE, '#fff'), st('M17 47L37.5 26.5', 3.5)) + st('M12 52L17.5 46.5', WP)

# ---------- ampoule ----------
def ampoule():
    bulbe = 'M26 38.5C26 34.5 18.5 31.5 18.5 24A13.5 13.5 0 0 1 45.5 24C45.5 31.5 38 34.5 38 38.5Z'
    culot = 'M26 46.5H38M28.5 52.5H35.5'
    cc, pp = lisse.trait(fill(bulbe, '#000', 0.01), ro=1.0, ep=5)
    return cc + st(culot), pp + st(culot)

# ---------- cotillon (cône à confettis) ----------
def cotillon():
    cone = 'M12.5 51.5L22.5 26.5L37.5 41.5Z'
    cc, pp = lisse.trait(fill(cone, '#000', 0.01), ro=1.0, ep=5)
    conf = st('M30.5 12.5L32 19M44 24L51 20.5', 4.5)
    pts = disque(41, 13.5, 3.2) + disque(49.5, 33, 3.2) + disque(36, 24.5, 3)
    return cc + conf + pts, pp + conf.replace('stroke-width="4.5"', 'stroke-width="5.5"') + pts

# ---------- tasse ----------
def tasse():
    corps = 'M15.5 20.5H42.5V33.5A11 11 0 0 1 31.5 44.5H26.5A11 11 0 0 1 15.5 33.5Z'
    anse = 'M42.5 24.5H45.5A5.5 5.5 0 0 1 45.5 35.5H42'
    sous = 'M11.5 51.5H52.5'
    return st(corps) + st(anse) + st(sous), fill(corps) + st(anse, WP) + st(sous, WP)

# ---------- infini ----------
INF = ('M32 32C27.5 25.5 24.5 23 20.5 23A9 9 0 0 0 20.5 41C24.5 41 27.5 38.5 32 32C36.5 25.5 39.5 23 43.5 23A9 9 0 0 1 43.5 41'
       'C39.5 41 36.5 38.5 32 32Z')
def infini(): return st(INF), st(INF, 7)

# ---------- main qui salue (main levée de la famille, inclinée, + traits de mouvement) ----------
def main_salut():
    L2 = _ns('lot2.py')
    g = lambda b: '<g transform="translate(-3 3) rotate(-18 32 32) translate(32 32) scale(0.86) translate(-32 -32)">%s</g>' % b
    def arc(cx, cy, r, a0, a1):
        p = lambda a: (cx + r*math.cos(math.radians(a)), cy + r*math.sin(math.radians(a)))
        return 'M%sA%s %s 0 0 1 %s' % (P(p(a0)), f(r), f(r), P(p(a1)))
    ondes = arc(36, 28, 13.5, -62, -18) + arc(36, 28, 20, -62, -18)
    return g(L2['_main_c']()) + st(ondes, 4.5), g(L2['_main_p']()) + st(ondes, 5)

# ---------- panier : retirer ----------
def panier_retrait():
    poignee = 'M10.5 13.5H15.5L21 38.5H44.5'
    panier = 'M17.5 20.5H37'
    roues = disque(24, 47, 3.8) + disque(42, 47, 3.8)
    bx, by, br = 46, 22, 8
    zone = disque(bx, by, br + GAP, '#fff')
    pas = disque(bx, by, br) + st('M%s %sH%s' % (f(bx - 4), f(by), f(bx + 4)), 3, '#fff')
    cad = 'M17.5 20.5H50L45.5 38.5H21Z'
    c = st(poignee) + st(cad) + roues + zone + pas
    p = st(poignee, WP) + fill(cad) + roues + zone + pas
    return c, p

# ---------- copyright ----------
def copyright_():
    r, a = 9, 48
    p0 = (32 + r*math.cos(math.radians(-a)), 32 + r*math.sin(math.radians(-a)))
    p1 = (32 + r*math.cos(math.radians(a)), 32 + r*math.sin(math.radians(a)))
    return dans_cercle(st('M%sA%s %s 0 1 0 %s' % (P(p0), f(r), f(r), P(p1)), 4.5))

PISTES = {'coeur-cercle': coeur_cercle, 'flamme': flamme, 'cadeau': cadeau, 'palette': palette, 'appli-badge': appli_badge,
          'lien-externe': lien_externe, 'couverts': couverts, 'feuille': feuille, 'ampoule': ampoule, 'cotillon': cotillon,
          'tasse': tasse, 'infini': infini, 'main-salut': main_salut, 'panier-retrait': panier_retrait, 'copyright': copyright_}
RO_PLEIN = {'cadeau': 1.0, 'palette': 1.0, 'lien-externe': 1.0, 'feuille': 1.0, 'cotillon': 1.0, 'panier-retrait': 1.0,
            'copyright': 1.0, 'coeur-cercle': 1.0, 'main-salut': 1.0, 'appli-badge': 1.0}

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
