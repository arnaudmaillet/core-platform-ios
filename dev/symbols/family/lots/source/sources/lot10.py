# Lot 10 — appareils et connexions (voir ../correspondance-sf.md)
# usage : python3 lot10.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
def zone(d): return fill(d, '#fff', 5 + 2*GAP)          # détourage d'une forme en trait
def arcs(cx, cy, rs, a, cote=1):
    sa, ca = math.sin(math.radians(a)), math.cos(math.radians(a))
    if cote > 0:
        return ''.join('M%sA%s %s 0 0 1 %s' % (P((cx + r*ca, cy - r*sa)), f(r), f(r), P((cx + r*ca, cy + r*sa))) for r in rs)
    return ''.join('M%sA%s %s 0 0 0 %s' % (P((cx - r*ca, cy - r*sa)), f(r), f(r), P((cx - r*ca, cy + r*sa))) for r in rs)

# ---------- téléphone, tablette : cadre fish-eye + repère (encoche en haut, barre en bas) ----------
TEL = rect_fe(18.5, 11, 45.5, 53, 8, 0.012)
def telephone_mobile():
    enc = 'M29 18.5H35'
    return st(TEL) + st(enc), masque(fill(TEL, '#fff'), st(enc))
TAB = rect_fe(13.5, 11, 50.5, 53, 8, 0.012)
def tablette():
    barre = 'M27.5 45.5H36.5'
    return st(TAB) + st(barre), masque(fill(TAB, '#fff'), st(barre))

# ---------- ordinateur portable ----------
ECRAN = rect_fe(15.5, 14.5, 48.5, 40.5, 6, 0.012)
SOCLE = 'M11.5 49H52.5'
def ordinateur():
    return st(ECRAN) + st(SOCLE), fill(ECRAN) + st(SOCLE, WP)

# ---------- appareils : portable + téléphone devant ----------
def appareils():
    ecran = rect_fe(11.5, 13.5, 42, 37.5, 5.5, 0.012)
    socle = 'M12.5 46H37'
    tel = rect_fe(41.5, 27.5, 53.5, 52.5, 5, 0.012)
    c = st(ecran) + st(socle) + zone(tel) + st(tel)
    p = fill(ecran) + st(socle, WP) + zone(tel) + fill(tel)
    return c, p

# ---------- téléphone et ondes ----------
def telephone_ondes():
    tel = rect_fe(27.5, 18.5, 36.5, 45.5, 4.5, 0.012)
    ondes = arcs(32, 32, (13.5, 21.5), 34) + arcs(32, 32, (13.5, 21.5), 34, -1)
    return st(tel) + st(ondes), fill(tel) + st(ondes)

# ---------- antenne ----------
def antenne():
    cx, cy = 32, 25
    mat = 'M32 %sV52.5' % f(cy + 8)
    ondes = arcs(cx, cy, (12.5, 20.5), 40) + arcs(cx, cy, (12.5, 20.5), 40, -1)
    return disque(cx, cy, 4.5) + st(mat) + st(ondes), disque(cx, cy, 5.5) + st(mat, WP) + st(ondes, WP)

# ---------- téléphone verrouillé : cadenas au centre de l'écran ----------
def telephone_verrouille():
    corps = 'M26.5 31.5H37.5A1.5 1.5 0 0 1 39 33V40.5A1.5 1.5 0 0 1 37.5 42H26.5A1.5 1.5 0 0 1 25 40.5V33A1.5 1.5 0 0 1 26.5 31.5Z'
    anse = 'M28 31.5V28.5A4 4 0 0 1 36 28.5V31.5'
    cad = fill(corps, '#000', 1) + st(anse, 3.5)
    return st(TEL) + cad, masque(fill(TEL, '#fff'), cad)

# ---------- clé dans un viseur ----------
COINS = ('M11.5 21.5V17.5A6 6 0 0 1 17.5 11.5H21.5M42.5 11.5H46.5A6 6 0 0 1 52.5 17.5V21.5'
         'M52.5 42.5V46.5A6 6 0 0 1 46.5 52.5H42.5M21.5 52.5H17.5A6 6 0 0 1 11.5 46.5V42.5')
def cle_scan():
    cx, cy, r = 26.5, 26.5, 6
    u = 1 / math.sqrt(2)
    tige = 'M%sL42 42M37.5 37.5L41.5 33.5' % P((cx + r*u, cy + r*u))
    c = st(COINS) + cercle(cx, cy, r) + st(tige)
    p = st(COINS, WP) + masque(disque(cx, cy, r + 2.5, '#fff') + st(tige, 5, '#fff'), disque(cx, cy, 2.4))
    return c, p

# ---------- serveur : deux unités empilées ----------
def serveur():
    u1 = rect_fe(11.5, 11.5, 52.5, 28.5, 6, 0.012)
    u2 = rect_fe(11.5, 35.5, 52.5, 52.5, 6, 0.012)
    det = lambda y, col: disque(21, y, 3, col) + st('M32 %sH43' % f(y), 5, col)
    c = st(u1) + st(u2) + det(20, '#000') + det(44, '#000')
    p = masque(fill(u1, '#fff') + fill(u2, '#fff'), det(20, '#000') + det(44, '#000'))
    return c, p

# ---------- bouclier (celui de sécurité et interactions, sans la coche) ----------
def bouclier():
    cc, pp = lisse.trait(fill(R['R']['BOUCLIER'], '#000', 0.01), ro=2.5, ep=5)
    return cc, pp

# ---------- applis liées : deux carrés reliés par un trait coudé ----------
def applis_liees():
    a = rect_fe(11.5, 11.5, 30.5, 30.5, 6, 0.012)
    b = rect_fe(33.5, 33.5, 52.5, 52.5, 6, 0.012)
    lien = 'M21 30.5V37.5A5.5 5.5 0 0 0 26.5 43H33.5'
    return st(a) + st(b) + st(lien), fill(a) + fill(b) + st(lien)

PISTES = {'telephone-mobile': telephone_mobile, 'tablette': tablette, 'ordinateur': ordinateur, 'appareils': appareils,
          'telephone-ondes': telephone_ondes, 'antenne': antenne, 'telephone-verrouille': telephone_verrouille,
          'cle-scan': cle_scan, 'serveur': serveur, 'bouclier': bouclier, 'applis-liees': applis_liees}
RO_PLEIN = {'telephone-mobile': 1.0, 'tablette': 1.0, 'telephone-verrouille': 1.0, 'serveur': 1.0, 'appareils': 1.0,
            'cle-scan': 1.0}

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
