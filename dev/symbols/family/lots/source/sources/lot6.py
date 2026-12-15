# Lot 6 — éditeur : outils (voir ../correspondance-sf.md)
# usage : python3 lot6.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
def deux(d, w=WP): return st(d), st(d, w)
def coupe(d, w=5): return st(d, w + 2*GAP, '#fff') + st(d, w)
CARRE = rect_fe(11.5, 11.5, 52.5, 52.5, 10, 0.012)

def pointe(T, tg, l=7):
    """chevron de flèche dont la pointe est T, orienté selon la tangente tg"""
    nr = (-tg[1], tg[0])
    a = (T[0] - l*tg[0] + l*nr[0], T[1] - l*tg[1] + l*nr[1])
    b = (T[0] - l*tg[0] - l*nr[0], T[1] - l*tg[1] - l*nr[1])
    return 'M%sL%sL%s' % (P(a), P(T), P(b))

def etoile4(cx, cy, R_, k=0.16):
    """étincelle à 4 branches, côtés creusés"""
    q = k*R_
    return ('M%s %sQ%s %s %s %sQ%s %s %s %sQ%s %s %s %sQ%s %s %s %sZ' %
            (f(cx), f(cy - R_), f(cx + q), f(cy - q), f(cx + R_), f(cy), f(cx + q), f(cy + q), f(cx), f(cy + R_),
             f(cx - q), f(cy + q), f(cx - R_), f(cy), f(cx - q), f(cy - q), f(cx), f(cy - R_)))

# ---------- ciseaux ----------
def ciseaux(r=6.5):
    anneaux = ((20, 44.5), (44, 44.5))
    lames = 'M24.5 39.5L45 11.5M39.5 39.5L19 11.5'
    c = ''.join(cercle(x, y, r) for x, y in anneaux) + st(lames)
    p = ''.join(disque(x, y, r + 2.5) for x, y in anneaux) + st(lames, WP) + ''.join(disque(x, y, 3.2, '#fff') for x, y in anneaux)
    return c, p

# ---------- recadrer : deux équerres ----------
def recadrer(): return deux('M21.5 11.5V36.5A6 6 0 0 0 27.5 42.5H52.5M11.5 21.5H36.5A6 6 0 0 1 42.5 27.5V52.5', 7)

# ---------- pivoter (vers la gauche) : carré + flèche courbe ----------
def pivoter():
    car = rect_fe(10.5, 32.5, 33.5, 52.5, 7, 0.02)
    arc = 'M50.5 40V29A11 11 0 0 0 39.5 18H22'
    tete = pointe((22, 18), (-1, 0), 6)
    return st(car) + st(arc + tete), fill(car) + st(arc + tete, WP)

# ---------- annuler (demi-tour) ----------
ANNULER = 'M24 12.5L12 24.5L24 36.5M12 24.5H38C45.5 24.5 52 31 52 38.5S45.5 52.5 38 52.5H28'
def annuler(): return st(ANNULER), st(ANNULER, 7.5)

# ---------- actualiser (sens horaire) ----------
def actualiser(cx=32, cy=34, r=17, a0=-40):
    p0 = (cx + r*math.cos(math.radians(a0)), cy + r*math.sin(math.radians(a0)))
    T = (cx, cy - r)
    arc = 'M%sA%s %s 0 1 1 %s' % (P(p0), f(r), f(r), P(T))
    d = arc + 'L%s %s' % (f(T[0] - 6.5), f(T[1] - 6.5))   # une seule branche, vers l'extérieur
    return st(d), st(d, 7)

# ---------- baguette magique ----------
def baguette():
    tige = 'M13.5 50.5L35 29'
    grande = fill(etoile4(44, 20, 11), '#000', 0.01)
    petite = fill(etoile4(20, 18, 6), '#000', 0.01)
    c1, p1 = lisse.trait(grande, ro=1.2, ep=4)
    _, p2 = lisse.trait(petite, ro=1.2, ep=4)
    return st(tige) + c1 + p2 + disque(48.5, 43, 3), st(tige, WP) + p1 + p2 + disque(48.5, 43, 3.8)

# ---------- étincelles ----------
def etincelles():
    grande = fill(etoile4(26.5, 36, 16), '#000', 0.01)
    p1 = fill(etoile4(46.5, 18, 8), '#000', 0.01)
    p2 = fill(etoile4(48, 45, 5), '#000', 0.01)
    c1, pp1 = lisse.trait(grande, ro=1.2, ep=5)
    _, pp2 = lisse.trait(p1 + p2, ro=1.2, ep=4)
    return c1 + pp2, pp1 + pp2

# ---------- miroir (retourner horizontalement) ----------
def miroir():
    g = 'M27.5 25.5V50H13.5Z'; d = 'M36.5 25.5V50H50.5Z'
    fl = pointe((13, 14.5), (-1, 0), 5.5) + pointe((51, 14.5), (1, 0), 5.5)
    cc, pp = lisse.trait(fill(g + d, '#000', 0.01), ro=1.5, ep=5)
    return cc + st('M13 14.5H51' + fl), pp + st('M13 14.5H51' + fl, WP)

# ---------- calques ----------
def calques():
    haut = 'M11.5 21.5L32 11.5L52.5 21.5L32 31.5Z'
    ch = 'M11.5 32L32 42L52.5 32M11.5 42.5L32 52.5L52.5 42.5'
    cc, pp = lisse.trait(fill(haut, '#000', 0.01), ro=1.5, ep=5)
    return cc + st(ch), pp + st(ch, WP)

# ---------- découper (piste en trois segments) ----------
def decouper():
    cadre = rect_fe(12.5, 18, 51.5, 46, 8)
    sep = 'M25.5 18V46M38.5 18V46'
    return st(cadre) + st(sep), masque(fill(cadre, '#fff'), st(sep, 3.5))

# ---------- compresser (deux flèches vers une ligne) ----------
def compresser():
    d = ('M32 12.5V23' + pointe((32, 23), (0, 1), 6.5) + 'M32 51.5V41' + pointe((32, 41), (0, -1), 6.5) +
         'M12.5 32H51.5')
    return deux(d, 7)

# ---------- vitesse (compteur) ----------
def vitesse(cx=32, cy=35, r=21.5, a=35):
    p0 = (cx - r*math.cos(math.radians(a)), cy + r*math.sin(math.radians(a)))
    p1 = (cx + r*math.cos(math.radians(a)), cy + r*math.sin(math.radians(a)))
    arc = 'M%sA%s %s 0 1 1 %s' % (P(p0), f(r), f(r), P(p1))
    aig = 'M%s %sL%s %s' % (f(cx), f(cy), f(cx + 9.5), f(cy - 9.5))
    c = st(arc) + st(aig) + disque(cx, cy, 4)
    zone = arc + 'Z'
    p = masque(fill(zone, '#fff'), st(aig, 4.5) + disque(cx, cy, 4.5))
    return c, p

# ---------- continuer (flèche dans un carré) ----------
def continuer():
    fl = 'M21 32H42' + pointe((42.5, 32), (1, 0), 8.5)
    return st(CARRE) + st(fl), masque(fill(CARRE, '#fff'), st(fl))

# ---------- brouillon programmé (enregistrer + horloge) ----------
def brouillon_programme():
    bac = 'M17.5 23A6 6 0 0 0 11.5 29V46.5A6 6 0 0 0 17.5 52.5H46.5A6 6 0 0 0 52.5 46.5V29A6 6 0 0 0 46.5 23'
    boite = 'M17.5 23H46.5A6 6 0 0 1 52.5 29V46.5A6 6 0 0 1 46.5 52.5H17.5A6 6 0 0 1 11.5 46.5V29A6 6 0 0 1 17.5 23Z'
    fl = 'M32 10.5V33' + pointe((32, 33.5), (0, 1), 6)
    bx, by, br = 46, 46, 9.5
    zone = disque(bx, by, br + GAP, '#fff')
    badge = disque(bx, by, br) + st('M%s %sV%sL%s %s' % (f(bx), f(by - 5), f(by), f(bx + 3.5), f(by + 2.5)), 2.6, '#fff')
    c = st(bac) + st(fl) + zone + badge
    p = fill(boite) + st('M32 23V33' + pointe((32, 33.5), (0, 1), 6), 5, '#fff') + st('M32 10.5V19.5') + zone + badge
    return c, p

# ---------- carré ----------
def carre(): return st(CARRE), fill(CARRE)

# ---------- sélecteur (double chevron) ----------
SEL = 'M21.5 24L32 13.5L42.5 24M21.5 40L32 50.5L42.5 40'
def selecteur(): return st(SEL), st(SEL, 7.5)

PISTES = {'ciseaux': ciseaux, 'recadrer': recadrer, 'pivoter': pivoter, 'annuler': annuler, 'actualiser': actualiser,
          'baguette': baguette, 'etincelles': etincelles, 'miroir': miroir, 'calques': calques, 'decouper': decouper,
          'compresser': compresser, 'vitesse': vitesse, 'continuer': continuer, 'brouillon-programme': brouillon_programme,
          'carre': carre, 'selecteur': selecteur}
RO_PLEIN = {'brouillon-programme': 1.0, 'vitesse': 1.0, 'decouper': 1.0, 'ciseaux': 1.0, 'baguette': 1.0, 'etincelles': 1.0}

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
