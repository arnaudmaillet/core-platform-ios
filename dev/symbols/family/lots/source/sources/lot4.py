# Lot 4 — caméra (voir ../correspondance-sf.md)
# usage : python3 lot4.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
import lettres
bulged = R['bulged']; rect_fe = R['R']['rect_fe']
def coupe(d, w=5): return st(d, w + 2*GAP, '#fff') + st(d, w)
def barre(c, p, d='M13 12L51 52'): return c + coupe(d), p + coupe(d)
ROND = cercle(32, 32, 21.5)
def dans_cercle(signe): return ROND + signe, masque(disque(32, 32, 24, '#fff'), signe)

# ---------- filtres : trois cercles tournants, chacun passe sous le suivant ----------
# 2026-12-24 (piste B) : avant, les recouvrements étaient plus étroits que le trait et le centre se bouchait
def filtres(r=10.5, e=12, ro=0.8):
    h = -e/4                                    # recentre le trio en hauteur dans le cadre
    cs = [(32 + e*math.cos(math.radians(a)), 32 + e*math.sin(math.radians(a)) - h) for a in (-90, 30, 150)]
    forme = lambda b: lisse.raster(b) > 0.5
    cache = [forme(disque(x, y, r + 2.5 + GAP)) for x, y in cs]
    c = p = False
    for i, (x, y) in enumerate(cs):
        libre = ~cache[(i + 1) % 3]
        c = c | (forme(cercle(x, y, r)) & libre)
        p = p | (forme(disque(x, y, r + 2.5)) & libre)
    return lisse.trace(lisse.morpho(c, 0, ro)), lisse.trace(lisse.morpho(p, 0, ro))

# ---------- éclair (flash, boost) ----------
ECLAIR = 'M36.5 10.5L15.5 35.5H30.5L27.5 53.5L48.5 28.5H33.5Z'
def _eclair(g=''):
    body = fill(ECLAIR, '#000', 0.01)
    if g: body = '<g transform="%s">%s</g>' % (g, body)
    return lisse.trait(body, ro=1.6, ep=5)
GRAND = 'translate(32 32) scale(1.17) translate(-32 -32)'   # les pointes arrondies raccourcissent l'éclair
def eclair(): return _eclair(GRAND)
def eclair_barre(): return barre(*_eclair(GRAND), d='M13 12L51 52')
def eclair_auto():
    cc, pp = _eclair('translate(-5 3) translate(32 32) scale(0.88) translate(-32 -32)')
    zone = disque(45.5, 18.5, 10 + GAP, '#fff')
    a = disque(45.5, 18.5, 10) + st(lettres.A(39.7, 11.6, 51.3, 25, 2.6), 2.6, '#fff')
    return cc + zone + a, pp + zone + a

# ---------- retourner la caméra ----------
CORPS = 'M17.5 19H22L25.5 13.5H38.5L42 19H46.5A7 7 0 0 1 53.5 26V43A7 7 0 0 1 46.5 50H17.5A7 7 0 0 1 10.5 43V26A7 7 0 0 1 17.5 19Z'
# 2026-12-24 : arcs raccourcis et crochets tournés vers les côtés (ils touchaient le boîtier) ; écart d'au moins 3 partout
def _fleches(cx=32, cy=33.5, r=8.8, a0=225, a1=350, recul=4.9, sortie=4.3):
    def arc(a0, a1):
        p0 = (cx + r*math.cos(math.radians(a0)), cy + r*math.sin(math.radians(a0)))
        p1 = (cx + r*math.cos(math.radians(a1)), cy + r*math.sin(math.radians(a1)))
        t = math.radians(a1); tg = (-math.sin(t), math.cos(t)); nr = (math.cos(t), math.sin(t))
        h = (p1[0] - recul*tg[0] + sortie*nr[0], p1[1] - recul*tg[1] + sortie*nr[1])
        return 'M%sA%s %s 0 0 1 %sL%s' % (P(p0), f(r), f(r), P(p1), P(h))
    return arc(a0, a1) + arc(a0 - 180, a1 - 180)
def retourner_camera():
    fl = _fleches()
    return st(CORPS) + st(fl, 4), masque(fill(CORPS, '#fff'), st(fl, 4))

# ---------- format (ratio) ----------
def format_():
    cadre = rect_fe(12.5, 16, 51.5, 48, 8)
    coins = 'M20.5 31V25H27M43.5 33V39H37'
    return st(cadre) + st(coins), masque(fill(cadre, '#fff'), st(coins))

# ---------- grille (cadrage) / grille désactivée ----------
CARRE = rect_fe(11.5, 11.5, 52.5, 52.5, 10, 0.012)
def grille():
    l = 'M25.2 13V51M38.8 13V51M13 25.2H51M13 38.8H51'
    return st(CARRE) + st(l), masque(fill(CARRE, '#fff'), st(l, 3.5))
def grille_desactivee(n=12, gap=3.5):
    """cadre en pointillés réguliers : longueur exacte du tracé, un tiret centré sur chaque coin et deux par côté"""
    carre = 'M20.5 10.5H43.5A10 10 0 0 1 53.5 20.5V43.5A10 10 0 0 1 43.5 53.5H20.5A10 10 0 0 1 10.5 43.5V20.5A10 10 0 0 1 20.5 10.5Z'
    L = 4*23 + 2*math.pi*10                 # 4 côtés droits de 23 + 4 quarts de cercle de rayon 10
    p = L / n; d = p - gap - 5              # écart visible = gap (les bouts ronds mangent 2,5 de chaque côté)
    s0 = 23 + math.pi*10/4                  # milieu du premier coin, depuis le début du tracé
    off = -(s0 - d/2) % p
    tir = '<path d="%s" %s stroke-dasharray="%s %s" stroke-dashoffset="%s"/>' % (carre, K % ('#000', 5), f(d), f(p - d), f(off))
    inter = 'M23.5 20.5H40.5A3 3 0 0 1 43.5 23.5V40.5A3 3 0 0 1 40.5 43.5H23.5A3 3 0 0 1 20.5 40.5V23.5A3 3 0 0 1 23.5 20.5Z'
    return tir, tir + fill(inter, '#000', 0.01)

# ---------- grain (effet) ----------
def grain():
    pts = [(x, y) for x in (16, 32, 48) for y in (16, 32, 48)]
    return ''.join(disque(x, y, 3.8) for x, y in pts), ''.join(disque(x, y, 5.3) for x, y in pts)

# ---------- minuteurs 3 s et 10 s ----------
def minuteur_3():
    d = ('M26.3 24.4C27.3 22.1 29.4 20.8 32 20.8C35.3 20.8 37.7 23 37.7 25.9C37.7 29 35.3 31.3 31.6 31.3'
         'C35.6 31.3 38.4 33.6 38.4 37C38.4 40.5 35.6 43.2 32 43.2C29.3 43.2 27 41.9 25.8 39.6')
    return dans_cercle(st(d, 4.5))
HAUT, BAS = 20.8, 43.2      # même hauteur pour tous les chiffres (celle du 3)
def minuteur_10():
    un = 'M21.8 25.3L26.5 %sV%s' % (f(HAUT), f(BAS))
    zero = '<ellipse cx="38.8" cy="32" rx="5.4" ry="%s" %s/>' % (f((BAS - HAUT)/2), K % ('#000', 4.5))
    return dans_cercle(st(un, 4.5) + zero)

# ---------- effacer (retour arrière) ----------
TOUCHE = 'M24 14.5H47.5A6 6 0 0 1 53.5 20.5V43.5A6 6 0 0 1 47.5 49.5H24L10.5 32Z'
def effacer_gauche():
    x = st('M31.5 26L42.5 38M42.5 26L31.5 38')
    cc, pp = lisse.trait(fill(TOUCHE, '#000', 0.01), ro=2.5, ep=5)
    return cc + x, masque(blanc(pp), x)

PISTES = {'filtres': filtres, 'eclair': eclair, 'eclair-barre': eclair_barre, 'eclair-auto': eclair_auto,
          'retourner-camera': retourner_camera, 'format': format_, 'grille': grille, 'grille-desactivee': grille_desactivee,
          'grain': grain, 'minuteur-3': minuteur_3, 'minuteur-10': minuteur_10, 'effacer-gauche': effacer_gauche}
RO_PLEIN = {'retourner-camera': 1.0, 'grille': 1.0, 'minuteur-3': 1.0, 'minuteur-10': 1.0, 'eclair-auto': 0.0}

def construire(nm):
    c, p = PISTES[nm]()
    if nm == 'filtres': return c, p, lisse.bbox(p)       # déjà lissé et centré
    return R['R']['fin'](c, p, ro=RO_PLEIN.get(nm, R['R']['RO']))

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(PISTES)):
        print(nm, end=' ', flush=True)
        c, p, bb = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            open(os.path.join(out, nm + suf + '.svg'), 'w').write(lisse.H + b + '</svg>')
        print('taille', round(float(bb[2]-bb[0]), 1), '×', round(float(bb[3]-bb[1]), 1))
