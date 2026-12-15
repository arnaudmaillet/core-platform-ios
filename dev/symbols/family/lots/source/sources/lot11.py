# Lot 11 — documents et données (voir ../correspondance-sf.md)
# usage : python3 lot11.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
CARRE = rect_fe(11.5, 11.5, 52.5, 52.5, 10, 0.012)
def _ns(fichier):
    ns = {'__file__': os.path.join(ICI, fichier)}
    exec(open(os.path.join(ICI, fichier)).read().split('\nif __name__')[0], ns)
    return ns
def pointe(T, tg, l=7):
    nr = (-tg[1], tg[0])
    return 'M%sL%sL%s' % (P((T[0] - l*tg[0] + l*nr[0], T[1] - l*tg[1] + l*nr[1])), P(T),
                          P((T[0] - l*tg[0] - l*nr[0], T[1] - l*tg[1] - l*nr[1])))

# ---------- page à coin plié (commune aux documents) ----------
DOC = 'M19 11H39L51 23V47A6 6 0 0 1 45 53H19A6 6 0 0 1 13 47V17A6 6 0 0 1 19 11Z'
PLI = 'M39 11V17A6 6 0 0 0 45 23H51'
def page(motif_c, motif_p=None):
    """contour : page + pli + motif ; plein : page pleine, pli et motif détourés"""
    if motif_p is None: motif_p = motif_c
    return st(DOC) + st(PLI) + motif_c, masque(fill(DOC, '#fff'), st(PLI, 3.5) + motif_p)

def document(): return page(st('M22 33H42M22 42H34'))

def document_recherche():
    cx, cy, r = 40.5, 40.5, 7
    loupe = cercle(cx, cy, r) + st('M%sL51 51' % P((cx + r/math.sqrt(2), cy + r/math.sqrt(2))))
    zone = disque(cx, cy, r + 2.5 + GAP, '#fff') + st('M%sL51 51' % P((cx, cy)), 5 + 2*GAP, '#fff')
    c, p = page(st('M22 24.5H31M22 33H28'))
    loupe_p = disque(cx, cy, r + 2.5) + st('M%sL51 51' % P((cx, cy)))
    return c + zone + loupe, p + zone + loupe_p

def archive():
    dents = ''.join(disque(24 + 5*(i % 2), 15.5 + 5*i, 2.4) for i in range(4))
    tirette = 'M24.5 36H28.5A1.5 1.5 0 0 1 30 37.5V44.5A1.5 1.5 0 0 1 28.5 46H24.5A1.5 1.5 0 0 1 23 44.5V37.5A1.5 1.5 0 0 1 24.5 36Z'
    return page(dents + fill(tirette, '#000', 2))

def telecharger_document():
    return page(st('M32 30V45' + pointe((32, 45.5), (0, 1), 6)))

# ---------- boîte ouverte + flèche (télécharger, exporter) ----------
BOITE = 'M22 24.5H19A6 6 0 0 0 13 30.5V47A6 6 0 0 0 19 53H45A6 6 0 0 0 51 47V30.5A6 6 0 0 0 45 24.5H42'
BOITE_F = 'M19 24.5H45A6 6 0 0 1 51 30.5V47A6 6 0 0 1 45 53H19A6 6 0 0 1 13 47V30.5A6 6 0 0 1 19 24.5Z'
def telecharger():
    fl = 'M32 11V38.5' + pointe((32, 39), (0, 1), 7)
    p = fill(BOITE_F) + st('M32 24.5V38.5' + pointe((32, 39), (0, 1), 7), 5, '#fff') + st('M32 11V19.5')
    return st(BOITE) + st(fl), p
def exporter():
    fl = 'M32 38.5V11.5' + pointe((32, 11), (0, -1), 7)
    p = fill(BOITE_F) + st('M32 38.5V22', 5, '#fff') + st('M32 19.5V11.5' + pointe((32, 11), (0, -1), 7))
    return st(BOITE) + st(fl), p

# ---------- graphique : barres dans le carré ----------
def graphique():
    barres = 'M23 42V33M32 42V22M41 42V28'
    return st(CARRE) + st(barres), masque(fill(CARRE, '#fff'), st(barres))

# ---------- santé : cœur de la famille dans le carré ----------
def sante_coeur():
    _, coeur = _ns('coeur.py')['construire']('coeur-k2')
    h = '<g transform="translate(32 32.8) scale(0.5) translate(-32 -32)">%s</g>' % coeur
    return st(CARRE) + h, masque(fill(CARRE, '#fff'), h)

# ---------- transparence : damier dans le carré ----------
def transparence(n=4, x0=17, x1=47):
    c_ = (x1 - x0) / n
    cases = ''.join('<rect x="%s" y="%s" width="%s" height="%s" fill="#000"/>' % (f(x0 + i*c_), f(x0 + j*c_), f(c_), f(c_))
                    for i in range(n) for j in range(n) if (i + j) % 2 == 0)
    clip = '<clipPath id="dam"><path d="%s"/></clipPath>' % rect_fe(x0, x0, x1, x1, 5, 0.012)
    dam = clip + '<g clip-path="url(#dam)">%s</g>' % cases
    return st(CARRE) + dam, masque(fill(CARRE, '#fff'), dam)

# ---------- mouvement : marcheur + traits de vitesse ----------
def mouvement(w=5, rt=4.8):
    corps = ('M35.5 21.5L31 36.5'                     # buste
             'M31 36.5L37.5 43L36.5 52.5'              # jambe avant
             'M31 36.5L26.5 45L19.5 48.5'              # jambe arrière
             'M24 31L28 24L35.5 21.5L40 29L45.5 31.5') # bras
    vites = 'M10.5 25H16.5M9.5 35H17.5'
    tete = (38.5, 13)
    return (disque(*tete, rt) + st(corps, w) + st(vites, w),
            disque(*tete, rt + 1) + st(corps, WP) + st(vites, WP))

# ---------- bug : insecte (corps fendu, tête, pattes, antennes) ----------
CORPS_B = 'M32 24A10 13 0 0 1 32 50A10 13 0 0 1 32 24Z'
def bug():
    tete = 'M26 22A6 6 0 0 1 38 22Z'
    pattes = ('M22.5 32L15 28M22 39H13.5M23 45.5L16 50.5'
              'M41.5 32L49 28M42 39H50.5M41 45.5L48 50.5')
    ant = 'M28.5 16L25 11M35.5 16L39 11'
    c = st(CORPS_B) + st('M32 26V48') + fill(tete, '#000', 5) + st(pattes) + st(ant)
    p = masque(fill(CORPS_B, '#fff'), st('M32 26V50', 3.5)) + fill(tete, '#000', 5) + st(pattes) + st(ant)
    return c, p

PISTES = {'document': document, 'document-recherche': document_recherche, 'archive': archive,
          'telecharger-document': telecharger_document, 'telecharger': telecharger, 'exporter': exporter,
          'graphique': graphique, 'sante-coeur': sante_coeur, 'transparence': transparence,
          'mouvement': mouvement, 'bug': bug}
RO_PLEIN = {'document': 1.0, 'document-recherche': 1.0, 'archive': 1.0, 'telecharger-document': 1.0,
            'telecharger': 1.0, 'exporter': 1.0, 'graphique': 1.0, 'sante-coeur': 1.0, 'transparence': 0, 'bug': 1.0}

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
