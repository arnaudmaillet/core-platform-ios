# Lot 12 — compléments hors inventaire (voir ../correspondance-sf.md)
# usage : python3 lot12.py <dossier de sortie> [noms…]
import math, os, re, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())

# ---------- identification : étiquette inclinée à 45° avec œillet (piste A) ----------
def identification():
    T, A, rp = (15.5, 32), (28.5, 19.5), 7             # pointe, coin haut, rayon de l'arrondi de la pointe
    u = (A[0] - T[0], A[1] - T[1]); n_ = math.hypot(*u); u = (u[0]/n_, u[1]/n_)
    d = rp / (-u[1] / u[0])                           # recul du point de tangence (r / tan du demi-angle)
    p1, p2 = (T[0] + d*u[0], T[1] + d*u[1]), (T[0] + d*u[0], T[1] - d*u[1])
    loc = 'M28.5 19.5H44A6 6 0 0 1 50 25.5V38.5A6 6 0 0 1 44 44.5H28.5L%sA%s %s 0 0 1 %sZ' % (P(p2), f(rp), f(rp), P(p1))
    g = lambda b: '<g transform="rotate(45 32 32) translate(32 32) scale(1.3) translate(-32 -32)">%s</g>' % b
    cc, pp = lisse.trait(g(fill(loc, '#000', 0.01)), ro=1.5, ep=5)
    trou = (25.5, 32)
    return cc + g(disque(*trou, 2.5)), masque(pp.replace('#000', '#fff'), g(disque(*trou, 2.6)))

# ---------- ouvrir les commentaires : bulle de commentaire-a-lignes + pastille flèche → (piste C) ou ↗ (piste A) ----------
_s = open(os.path.join(os.path.dirname(ICI), 'commentaire-a-lignes.svg')).read()
ANNEAU = re.search(r'fill-rule="evenodd" d="([^"]+)"', _s).group(1)     # bande de 5 de la bulle
BULLE = ANNEAU[:ANNEAU.index('ZM') + 1]                                  # forme extérieure
FL_DROITE = 'M40.5 44H51.2M46.6 39.4L51.2 44L46.6 48.6'     # → (piste C)
FL_DIAG = 'M42.3 47.7L49.7 40.3M43.4 40H50V46.6'             # ↗ (piste A)
def commentaire_ouvrir(fl=FL_DROITE, bx=46, by=44, br=10):
    lignes = st('M21 25H43M21 35H31')                  # 2e ligne raccourcie pour la pastille
    zone = disque(bx, by, br + GAP, '#fff')
    pas = disque(bx, by, br) + st(fl, 3.2, '#fff')
    c = '<path fill="#000" fill-rule="evenodd" d="%s"/>' % ANNEAU + lignes
    p = masque('<path fill="#fff" d="%s"/>' % BULLE, lignes)
    return c + zone + pas, p + zone + pas

def commentaire_lien(): return commentaire_ouvrir(FL_DIAG)

# ---------- microphone : capsule, berceau en arc, pied seul (piste C) ----------
def capsule(x0, y0, x1, y1):
    r = (x1 - x0) / 2
    return 'M%s %sV%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ' % (
        f(x0), f(y1 - r), f(y0 + r), f(r), f(r), f(x1), f(y0 + r), f(y1 - r), f(r), f(r), f(x0), f(y1 - r))
def microphone():
    cap = capsule(23, 11, 41, 36)
    bas = 'M15 30A17 17 0 0 0 49 30M32 47V53'          # berceau r 17 centré en (32 ; 30), pied
    return st(cap) + st(bas), fill(cap) + st(bas)

PISTES = {'identification': identification, 'commentaire-ouvrir': commentaire_ouvrir, 'commentaire-lien': commentaire_lien,
          'microphone': microphone}
RO_PLEIN = {'identification': 1.0, 'commentaire-ouvrir': 1.0, 'commentaire-lien': 1.0}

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
