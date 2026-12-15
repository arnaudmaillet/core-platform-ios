# Lot 3 — médias et son (voir ../correspondance-sf.md)
# usage : python3 lot3.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
bulged = R['bulged']; rect_fe = R['R']['rect_fe']; chemin = R['chemin']
def coupe(d, w=5): return st(d, w + 2*GAP, '#fff') + st(d, w)
def barre(c, p, d='M13 12L51 52'): return c + coupe(d), p + coupe(d)
def arcs(cx, cy, rs, a):
    sa, ca = math.sin(math.radians(a)), math.cos(math.radians(a))
    return ''.join('M%sA%s %s 0 0 1 %s' % (P((cx + r*ca, cy - r*sa)), f(r), f(r), P((cx + r*ca, cy + r*sa))) for r in rs)

# ---------- note de musique ----------
def note():
    tete = '<ellipse cx="0" cy="0" rx="7.6" ry="5.8" %s transform="translate(21.5 45.5) rotate(-22)"/>'
    tige = 'M28.3 43.5V11.5C31.5 17.5 44 18 44 30'
    return tete % (K % ('#000', 5)) + st(tige), tete % 'fill="#000" stroke="#000" stroke-width="5"' + st(tige)
def note_barree(): return barre(*note(), d='M13 12L51 52')

# ---------- haut-parleur ----------
HP = 'M10.5 24H18.5L30.5 12.5V51.5L18.5 40H10.5Z'
def _hp(dx=0):
    g = lambda b: '<g transform="translate(%s 0)">%s</g>' % (f(dx), b)
    cc, pp = lisse.trait(g(fill(HP, '#000', 0.01)), ro=2.5, ep=5)
    return cc, pp
def haut_parleur(rs=(10, 19), dx=0):
    cc, pp = _hp(dx); o = st(arcs(31.5 + dx, 32, rs, 44))
    return cc + o, pp + o
def haut_parleur_faible(): return haut_parleur((10,), 4)
def haut_parleur_muet():
    cc, pp = _hp(10)
    return barre(cc, pp, 'M13 12L51 52')

# ---------- onde audio (message vocal) ----------
def onde_audio(h=(7, 19, 33, 24, 13, 6)):
    xs = [11.5 + i*41/5 for i in range(6)]
    d = ''.join('M%s %sV%s' % (f(x), f(32 - hh/2), f(32 + hh/2)) for x, hh in zip(xs, h))
    return st(d), st(d, 6.3)

# ---------- vidéo (bannière vidéo, vidéos du stockage) ----------
def video_lecture():
    cadre = rect_fe(12.5, 15.5, 51.5, 48.5, 9)
    tri = 'M27.5 25.5L39 32L27.5 38.5Z'
    t = fill(tri, '#000', 4)
    return st(cadre) + t, masque(fill(cadre, '#fff'), t)

# ---------- caméra vidéo ----------
CORPS_V = 'M17 19H34A7 7 0 0 1 41 26V38A7 7 0 0 1 34 45H17A7 7 0 0 1 10 38V26A7 7 0 0 1 17 19Z'
OBJ = 'M41 28.5L50.5 22.5A2 2 0 0 1 53.5 24.2V39.8A2 2 0 0 1 50.5 41.5L41 35.5'
def camera_video():
    return st(CORPS_V) + st(OBJ), fill(CORPS_V) + fill(OBJ + 'Z')
def camera_video_barree(): return barre(*camera_video(), d='M13 12L51 52')

# ---------- pellicule ----------
def pellicule():
    cadre = rect_fe(13, 10.5, 51, 53.5, 7, 0.02)
    traits = 'M23.5 12V52M40.5 12V52M13 22.5H23.5M13 32H23.5M13 41.5H23.5M40.5 22.5H51M40.5 32H51M40.5 41.5H51'
    return st(cadre) + st(traits), masque(fill(cadre, '#fff'), st(traits, 3.5))

# ---------- image dans l'image ----------
def pip():
    cadre = rect_fe(12.5, 15, 51.5, 49, 9)
    petit = 'M32.5 31H41.5A3 3 0 0 1 44.5 34V39A3 3 0 0 1 41.5 42H32.5A3 3 0 0 1 29.5 39V34A3 3 0 0 1 32.5 31Z'
    return st(cadre) + fill(petit, '#000', 0.01), masque(fill(cadre, '#fff'), fill(petit, '#000', 0.01))

# ---------- publications (grille de 2 × 2 vignettes : onglet Posts, « No Posts Yet ») ----------
def publications(a=10.5, b=27.2, c=36.8, d=53.5, r=5.5):
    carre = lambda x0, y0, x1, y1: 'M%s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ' % (
        f(x0 + r), f(y0), f(x1 - r), f(r), f(r), f(x1), f(y0 + r), f(y1 - r), f(r), f(r), f(x1 - r), f(y1), f(x0 + r), f(r), f(r),
        f(x0), f(y1 - r), f(y0 + r), f(r), f(r), f(x0 + r), f(y0))
    cs = [carre(x0, y0, x1, y1) for x0, x1 in ((a, b), (c, d)) for y0, y1 in ((a, b), (c, d))]
    return ''.join(st(q) for q in cs), ''.join(fill(q) for q in cs)

# ---------- carrousel (plusieurs médias) ----------
def carrousel():
    av = rect_fe(10.5, 12, 41, 52, 8)
    dos = 'M47 16A5 5 0 0 1 52 21V43A5 5 0 0 1 47 48'
    return st(av) + st(dos), fill(av) + st(dos)

# ---------- agrandir / réduire ----------
AGR = 'M36 28L50.5 13.5M38.5 13.5H50.5V25.5M28 36L13.5 50.5M13.5 38.5V50.5H25.5'
RED = 'M13.5 13.5L27.5 27.5M27.5 16V27.5H16M50.5 50.5L36.5 36.5M36.5 48V36.5H48'
def agrandir(): return st(AGR), st(AGR, 7)
def reduire(): return st(RED), st(RED, 7)

# ---------- page cornée (transition « page curl ») ----------
PAGE = 'M19 10.5H45A6 6 0 0 1 51 16.5V39L36.5 53.5H19A6 6 0 0 1 13 47.5V16.5A6 6 0 0 1 19 10.5Z'
PLI = 'M51 39H42.5A6 6 0 0 0 36.5 45V53.5'
def page_cornee():
    return st(PAGE) + st(PLI), masque(fill(PAGE, '#fff'), st(PLI, 3.5))

# ---------- dossier ----------
DOS = 'M10.5 17A5 5 0 0 1 15.5 12H24L29.5 18H48.5A5 5 0 0 1 53.5 23V46A5 5 0 0 1 48.5 51H15.5A5 5 0 0 1 10.5 46Z'
def dossier():
    return st(DOS) + st('M10.5 26.5H53.5'), masque(fill(DOS, '#fff'), st('M8 26H56', 3.5))

# ---------- clavier ----------
def clavier():
    cadre = rect_fe(12.5, 16.5, 51.5, 47.5, 8)
    xs = (20.5, 28.2, 35.8, 43.5)
    touches = ''.join(disque(x, y, 2.6) for x in xs for y in (25.5, 32.5)) + st('M24.5 40.5H39.5')
    return st(cadre) + touches, masque(fill(cadre, '#fff'), touches)

PISTES = {'note': note, 'note-barree': note_barree, 'haut-parleur': haut_parleur, 'haut-parleur-faible': haut_parleur_faible,
          'haut-parleur-muet': haut_parleur_muet, 'onde-audio': onde_audio, 'video-lecture': video_lecture,
          'camera-video': camera_video, 'camera-video-barree': camera_video_barree, 'pellicule': pellicule, 'pip': pip,
          'publications': publications, 'carrousel': carrousel, 'agrandir': agrandir, 'reduire': reduire, 'page-cornee': page_cornee,
          'dossier': dossier, 'clavier': clavier}
RO_PLEIN = {'pellicule': 1.0, 'clavier': 1.0, 'page-cornee': 1.0, 'dossier': 1.0, 'onde-audio': 0.0}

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
