# Lot 5 — texte et listes (voir ../correspondance-sf.md)
# usage : python3 lot5.py <dossier de sortie> [noms…]
# Icônes faites de traits seuls : le plein est le même dessin en trait 6,5 (comme coche, fermer, agrandir).
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
def deux(d): return st(d), st(d, WP)

# ---------- lettres en trait ----------
def A(x0, x1, y0, y1, k=0.66):
    xm = (x0 + x1)/2; yb = y0 + k*(y1 - y0); t = (yb - y0)/(y1 - y0)
    return 'M%s %sL%s %sL%s %sM%s %sH%s' % (f(x0), f(y1), f(xm), f(y0), f(x1), f(y1), f(xm - t*(xm - x0)), f(yb), f(xm + t*(x1 - xm)))
def a_(cx, cy, r):   # a minuscule : panse ronde + jambage à droite
    return 'M%s %sA%s %s 0 1 0 %s %sA%s %s 0 1 0 %s %sM%s %sV%s' % (f(cx + r), f(cy), f(r), f(r), f(cx - r), f(cy), f(r), f(r),
            f(cx + r), f(cy), f(cx + r), f(cy - r), f(cy + r))
def b_(cx, cy, r, haut):
    return 'M%s %sA%s %s 0 1 0 %s %sA%s %s 0 1 0 %s %sM%s %sV%s' % (f(cx + r), f(cy), f(r), f(r), f(cx - r), f(cy), f(r), f(r),
            f(cx + r), f(cy), f(cx - r), f(haut), f(cy + r))
def c_(cx, cy, r, a=50):
    p0 = (cx + r*math.cos(math.radians(-a)), cy + r*math.sin(math.radians(-a)))
    p1 = (cx + r*math.cos(math.radians(a)), cy + r*math.sin(math.radians(a)))
    return 'M%sA%s %s 0 1 0 %s' % (P(p0), f(r), f(r), P(p1))

# ---------- alignements ----------
LY = (14.5, 26.2, 37.8, 49.5)
def _aligner(cote):
    d = ''
    for i, y in enumerate(LY):
        L = 41.5 if i % 2 == 0 else 26
        x0 = {'g': 11.25, 'c': 32 - L/2, 'd': 52.75 - L}[cote]
        d += 'M%s %sH%s' % (f(x0), f(y), f(x0 + L))
    return deux(d)
def aligner_gauche(): return _aligner('g')
def aligner_centre(): return _aligner('c')
def aligner_droite(): return _aligner('d')

# ---------- texte « Aa » (outil texte) ----------
def texte(): return deux(A(11, 34.5, 13, 51) + a_(44.5, 43, 8))
# ---------- abc (mots masqués) ----------
def abc(): return deux(a_(13, 39, 5) + b_(30.5, 39, 5, 20) + c_(47.5, 39, 5))
# ---------- lettre seule (style « aucun ») / lettre surlignée ----------
def lettre(): return deux(A(14, 50, 11.5, 52.5))
def lettre_surlignee():
    boite = rect_fe(11.5, 11.5, 52.5, 52.5, 11, 0.012)
    a = st(A(21.5, 42.5, 20.5, 43.5))
    return st(boite) + a, masque(fill(boite, '#fff'), a)
# ---------- taille du texte (petit A + grand A) ----------
def taille_texte(): return deux(A(11, 24.5, 29, 51) + A(30.5, 53, 13, 51))

# ---------- guillemets (citation) ----------
def _guillemet(dx):
    # point rond en bas, queue qui monte vers la droite (forme « 66 »)
    d = ('M%s 37A8 8 0 1 0 %s 29C%s 29 %s 23.5 %s 19.5L%s 15.5C%s 18 %s 25.5 %s 37Z' %
         (f(13 + dx), f(21 + dx), f(21 + dx), f(23 + dx), f(29 + dx), f(27 + dx), f(17.5 + dx), f(13 + dx), f(13 + dx)))
    return d
def citation():
    body = fill(_guillemet(0) + _guillemet(22.5), '#000', 0.01)
    return lisse.trait(body, ro=1.5, ep=5)

# ---------- texte masqué (mots masqués) ----------
def texte_barre():
    d = 'M11.25 15H52.75M11.25 27.5H52.75M11.25 40H28'
    x = 'M38.5 39L49.5 50M49.5 39L38.5 50'
    return st(d) + st(x), st(d, WP) + st(x, WP)

# ---------- liste à puces ----------
def liste():
    ys = (16, 32, 48)
    l = ''.join('M24 %sH53.5' % f(y) for y in ys)
    return ''.join(disque(13.5, y, 3.6) for y in ys) + st(l), ''.join(disque(13.5, y, 4.6) for y in ys) + st(l, WP)

# ---------- dièse (hashtag) ----------
def diese(): return deux('M27 11.5L22 52.5M43 11.5L38 52.5M12.5 25H52.5M11.5 39H51.5')

# ---------- touche retour ----------
def retour_ligne(): return deux('M51.5 13.5V31A6 6 0 0 1 45.5 37H13.5M23.5 27L13.5 37L23.5 47')

# ---------- filtrer (lignes décroissantes) ----------
def filtrer(): return deux('M11.25 18H52.75M19 32H45M26.5 46H37.5')

# ---------- curseurs (limites réglées) ----------
def curseurs(r=5):
    rangs = ((16, 23), (32, 41), (48, 29))
    c = p = ''
    for y, x in rangs:
        l = 'M10.5 %sH%sM%s %sH53.5' % (f(y), f(x - r - 2.5), f(x + r + 2.5), f(y))
        c += st(l) + cercle(x, y, r)
        p += st('M10.5 %sH53.5' % f(y), 5) + disque(x, y, r + 2.5 + 0.3)
    return c, p

# ---------- remplir la recherche (flèche vers le haut à gauche) ----------
def remplir_recherche(): return deux('M50 50L15.5 15.5M15.5 37V15.5H37')

PISTES = {'aligner-gauche': aligner_gauche, 'aligner-centre': aligner_centre, 'aligner-droite': aligner_droite,
          'texte': texte, 'abc': abc, 'lettre': lettre, 'lettre-surlignee': lettre_surlignee, 'taille-texte': taille_texte,
          'citation': citation, 'texte-barre': texte_barre, 'liste': liste, 'diese': diese, 'retour-ligne': retour_ligne,
          'filtrer': filtrer, 'curseurs': curseurs, 'remplir-recherche': remplir_recherche}
RO_PLEIN = {'lettre-surlignee': 1.0}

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
