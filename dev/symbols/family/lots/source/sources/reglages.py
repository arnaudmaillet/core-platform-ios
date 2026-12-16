# Icônes de la page Réglages — une icône par section (toutes gardées telles quelles)
# Confidentialité, Notifications et Emojis reprennent cadenas, cloche et emote-sticker de la famille.
# usage : python3 reglages.py <dossier de sortie>
# Chaque fonction renvoie (corps contour, corps plein) en SVG brut ; fin() recentre sur le plein
# puis arrondit les raccords avec lisse.py.
import math, os, sys, itertools
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ICI)
import lisse
from blib import bulged
L = {'__file__': os.path.join(ICI, 'amis.py')}
exec(open(os.path.join(ICI, 'amis.py')).read().split('\nif __name__')[0], L)
f, K, GAP, groupe, cle = L['f'], L['K'], L['GAP'], L['groupe'], L['L']['cle']
P = lambda p: f(p[0]) + ' ' + f(p[1])
_ids = itertools.count()

def st(d, w=5, col='#000'): return '<path %s d="%s"/>' % (K % (col, f(w)), d)
def fill(d, col='#000', w=5): return '<path fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round" d="%s"/>' % (col, col, f(w), d)
def disque(cx, cy, r, col='#000'): return '<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % (f(cx), f(cy), f(r), col)
def cercle(cx, cy, r, col='#000', w=5): return '<circle cx="%s" cy="%s" r="%s" %s/>' % (f(cx), f(cy), f(r), K % (col, f(w)))
def masque(blanc, noir):
    i = 'm%d' % next(_ids)
    return ('<mask id="%s" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">%s%s</mask>'
            '<rect width="64" height="64" fill="#000" mask="url(#%s)"/>' % (i, blanc, noir, i))
def blanc(b): return b.replace('#000', '#fff')
def rect_fe(x0, y0, x1, y1, r, a=0.035): return bulged([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], [r]*4, a)
def chemin(d): return d          # lisse renvoie déjà un élément <path>

# ---------- Compte : fiche de profil (cadre fish-eye, silhouette, deux lignes) ----------
def compte():
    cadre = rect_fe(12.5, 16, 51.5, 48, 9)
    tete, buste = (25.5, 27, 5.2), 'M18.5 41.5C18.5 35.5 21.5 34 25.5 34C29.5 34 32.5 35.5 32.5 41.5Z'
    lignes = 'M39 28H44M39 37H41.5'
    det = lambda col: disque(*tete, col) + fill(buste, col, 1) + st(lignes, 5, col)
    return st(cadre) + det('#000'), masque(fill(cadre, '#fff'), det('#000'))

# ---------- Sécurité et connexion : clé (reprise de la piste B de connexion) ----------
def securite():
    return cle()

# ---------- Famille et ados : adulte + enfant ----------
def famille(sa=0.78, sc=0.56, xa=21, xc=44.5, ya=18):
    yc = ya + 33*(sa - sc)                     # pieds alignés
    out = []
    for mode in ('contour', 'plein'):
        a = masque(groupe(sa, xa, ya, mode, '#fff'), groupe(sc, xc, yc, 'zone', '#000'))
        out.append(a + groupe(sc, xc, yc, mode))
    return out

# ---------- Portefeuille et achats : portefeuille (corps, rabat, poche à fermoir) ----------
def portefeuille():
    corps = rect_fe(12.5, 23.5, 51.5, 51, 8)
    rabat = 'M18.5 22.5L39.6 11.3A4 4 0 0 1 45.3 13.4L47.5 22.5'
    poche = 'M51.5 31H41A5.5 5.5 0 0 0 35.5 36.5V37.5A5.5 5.5 0 0 0 41 43H51.5'
    bouton = (43, 37, 2.8)
    c = st(corps) + st(rabat) + st(poche) + disque(*bouton)
    p = masque(st(rabat, 5, '#fff') + fill(corps, '#000', 5 + 2*GAP) + fill(corps, '#fff'), st(poche) + disque(*bouton))
    return c, p

# ---------- Publicités et données : cible ----------
def cible():
    c = cercle(32, 32, 21) + cercle(32, 32, 11) + disque(32, 32, 3.2)
    p = masque(disque(32, 32, 23.5, '#fff'), cercle(32, 32, 13.5, '#000', 4.5))
    return c, p

# ---------- Confidentialité : cadenas de la famille (copié tel quel) ----------
# ---------- Sécurité et interactions : bouclier + coche ----------
BOUCLIER = 'M32 11L50.5 17.5V30C50.5 41.5 43 49.5 32 53C21 49.5 13.5 41.5 13.5 30V17.5Z'
def bouclier():
    cc, pp = lisse.trait(fill(BOUCLIER, '#000', 0.01), ro=2.5, ep=5)
    coche = 'M24.5 32.5L30 38L40 27.5'
    return chemin(cc) + st(coche), masque(blanc(chemin(pp)), st(coche))

# ---------- Ce que vous voyez : œil ----------
def oeil(s=15, ri=6.5):
    R = (21.5**2 + s*s) / (2*s)
    amande = 'M10.5 32A%s %s 0 0 1 53.5 32A%s %s 0 0 1 10.5 32Z' % (f(R), f(R), f(R), f(R))
    cc, pp = lisse.trait(fill(amande, '#000', 0.01), ro=2.0, ep=5)
    return chemin(cc) + cercle(32, 32, ri), masque(blanc(chemin(pp)), cercle(32, 32, ri + 2, '#000', 3))

# ---------- Votre activité : historique (même flèche que effacer-historique) + aiguilles ----------
def activite():
    d = 'M13.5 33.5A18.5 18.5 0 1 0 22.2 17.81M24.13 11.08L22.2 17.81M32 25.5V33.5L37.5 37'
    return st(d), '<g transform="translate(32 32) scale(0.95) translate(-32 -32)">%s</g>' % st(d, 7.5)

# ---------- Lecture et son : triangle de lecture + ondes ----------
def lecture():
    tri = 'M12.5 19L32 32L12.5 45Z'
    cc, pp = lisse.trait(fill(tri, '#000', 0.01), ro=2.5, ep=5)
    ondes = ''
    for r, a in ((11, 40), (19, 40)):
        p0 = (30 + r*math.cos(math.radians(-a)), 32 + r*math.sin(math.radians(-a)))
        p1 = (30 + r*math.cos(math.radians(a)), 32 + r*math.sin(math.radians(a)))
        ondes += 'M%sA%s %s 0 0 1 %s' % (P(p0), f(r), f(r), P(p1))
    return chemin(cc) + st(ondes), chemin(pp) + st(ondes)

# ---------- Affichage : soleil ----------
def soleil(rc=8, r0=16.5, r1=20.5):
    rayons = ''.join('M%sL%s' % (P((32 + r0*math.cos(a), 32 + r0*math.sin(a))), P((32 + r1*math.cos(a), 32 + r1*math.sin(a))))
                     for a in (k*math.pi/4 for k in range(8)))
    return cercle(32, 32, rc) + st(rayons), disque(32, 32, rc + 2.5) + st(rayons)

# ---------- Commentaires sur les médias : photo + bulle ----------
def commentaires(bc=(44, 44), br=8):
    cadre = rect_fe(11.5, 11.5, 46.5, 46.5, 10)
    monts = 'M17 38.5L23 31L27.5 35.5L30.5 32.5L33 35'
    soleil_ = (34, 20.5, 3.6)
    a0, a1 = math.radians(15), math.radians(75)
    q0 = (bc[0] + br*math.cos(a0), bc[1] + br*math.sin(a0)); q1 = (bc[0] + br*math.cos(a1), bc[1] + br*math.sin(a1))
    pointe = (bc[0] + (br + 3.5)*0.7071, bc[1] + (br + 3.5)*0.7071)
    bulle = 'M%sA%s %s 0 1 0 %sL%sZ' % (P(q0), f(br), f(br), P(q1), P(pointe))
    zone = fill(bulle, '#000', 5 + 2*GAP)
    c = masque(blanc(st(cadre) + st(monts) + disque(*soleil_)), zone) + st(bulle)
    p = masque(fill(cadre, '#fff'), st(monts) + disque(*soleil_) + zone) + fill(bulle)
    return c, p

# ---------- Langue : globe ----------
def globe(r=21.5, rx=9):
    lignes = '<ellipse cx="32" cy="32" rx="%s" ry="%s" %%s/>' % (f(rx), f(r))
    c = cercle(32, 32, r) + lignes % (K % ('#000', 5)) + st('M%s 32H%s' % (f(32 - r), f(32 + r)))
    p = masque(disque(32, 32, r + 2.5, '#fff'), lignes % (K % ('#000', 4)) + st('M%s 32H%s' % (f(32 - r - 3), f(32 + r + 3)), 4))
    return c, p

# ---------- Stockage : cylindre à deux étages ----------
def stockage(rx=20, ry=6, y0=16.5, y1=45.5):
    ym = (y0 + y1) / 2
    arc = lambda y: 'M%s %sA%s %s 0 0 0 %s %s' % (f(32 - rx), f(y), f(rx), f(ry), f(32 + rx), f(y))
    c = ('<ellipse cx="32" cy="%s" rx="%s" ry="%s" %s/>' % (f(y0), f(rx), f(ry), K % ('#000', 5)) +
         st('M%s %sV%sM%s %sV%s' % (f(32 - rx), f(y0), f(y1), f(32 + rx), f(y0), f(y1)) + arc(ym) + arc(y1)))
    sil = 'M%s %sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ' % (f(32 - rx), f(y0), f(rx), f(ry), f(32 + rx), f(y0), f(y1), f(rx), f(ry), f(32 - rx), f(y1))
    coupe = lambda y: 'M%s %sH%s%sH%s' % (f(32 - rx - 6), f(y), f(32 - rx), arc(y)[arc(y).index('A'):], f(32 + rx + 6))
    p = masque(fill(sil, '#fff'), st(coupe(y0), 3.5) + st(coupe(ym), 3.5))
    return c, p

# ---------- Économie de batterie : pile au niveau bas ----------
def batterie():
    corps = rect_fe(10.5, 20.5, 46, 43.5, 6.5)
    borne = 'M51 28.5V35.5'
    niveau = 'M18 26.5H21A2 2 0 0 1 23 28.5V35.5A2 2 0 0 1 21 37.5H18A2 2 0 0 1 16 35.5V28.5A2 2 0 0 1 18 26.5Z'
    c = st(corps) + st(borne) + fill(niveau, '#000', 0.01)
    vide = 'M28 23H40A3.5 3.5 0 0 1 43.5 26.5V37.5A3.5 3.5 0 0 1 40 41H28A2 2 0 0 1 26 39V25A2 2 0 0 1 28 23Z'
    p = masque(fill(corps, '#fff') + st(borne, 5, '#fff'), fill(vide, '#000', 0.01))
    return c, p

# ---------- Aide et assistance : bouée ----------
def bouee(re=20.5, ri=8.5, demi=17):
    bar = ''.join('M%sL%s' % (P((32 + (ri + 2.5)*math.cos(a), 32 + (ri + 2.5)*math.sin(a))), P((32 + (re - 2.5)*math.cos(a), 32 + (re - 2.5)*math.sin(a))))
                  for a in (math.radians(45 + 90*k) for k in range(4)))
    c = cercle(32, 32, re) + cercle(32, 32, ri) + st(bar)
    bandes = ''
    for k in range(4):
        a, b = math.radians(45 + 90*k - demi), math.radians(45 + 90*k + demi)
        pt = lambda r, t: P((32 + r*math.cos(t), 32 + r*math.sin(t)))
        bandes += fill('M%sA%s %s 0 0 1 %sL%sA%s %s 0 0 0 %sZ' % (pt(ri, a), f(ri), f(ri), pt(ri, b), pt(re, b), f(re), f(re), pt(re, a)))
    return c, cercle(32, 32, re) + cercle(32, 32, ri) + bandes

# ---------- Mentions légales et à propos : balance ----------
def balance(xp=16, demi=5.5, yb=19, yp=35):
    pl = lambda x: 'M%s %sL%s %sM%s %sL%s %s' % (f(x), f(yb), f(x - demi), f(yp), f(x), f(yb), f(x + demi), f(yp))
    bol = lambda x: 'M%s %sA%s %s 0 0 0 %s %s' % (f(x - demi), f(yp), f(demi), f(demi), f(x + demi), f(yp))
    base = 'M32 13V50M23 51H41M%s %sH%s' % (f(xp), f(yb), f(64 - xp))
    c = st(base + pl(xp) + pl(64 - xp) + bol(xp) + bol(64 - xp))
    p = st(base + pl(xp) + pl(64 - xp)) + fill(bol(xp) + 'Z') + fill(bol(64 - xp) + 'Z')
    return c, p

PISTES = {'compte': compte, 'securite-connexion': securite, 'famille': famille, 'portefeuille': portefeuille,
          'publicites-donnees': cible, 'securite-interactions': bouclier, 'ce-que-vous-voyez': oeil,
          'activite': activite, 'lecture-son': lecture, 'affichage': soleil, 'commentaires-medias': commentaires,
          'langue': globe, 'stockage': stockage, 'batterie': batterie, 'aide': bouee, 'mentions-legales': balance}

RC, RCP, RO = 0.6, 0.6, 2.0
RO_PLEIN = {'compte': 1.0}
def fin(c, p, ro=RO):
    x0, y0, x1, y1 = lisse.bbox(p)
    dx, dy = 32 - (x0 + x1)/2, 32 - (y0 + y1)/2
    g = lambda b: '<g transform="translate(%s %s)">%s</g>' % (f(dx), f(dy), b)
    return lisse.lisse(g(c), rc=RC), lisse.lisse(g(p), rc=RCP, ro=ro), (x0, y0, x1, y1)

def construire(nm):
    c, p, bb = fin(*PISTES[nm](), ro=RO_PLEIN.get(nm, RO))
    return chemin(c), chemin(p), bb

if __name__ == '__main__':
    out = sys.argv[1]
    noms = sys.argv[2:] or list(PISTES)
    for nm in noms:
        print(nm, end=' ', flush=True)
        c, p, bb = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            fn = os.path.join(out, nm + suf + '.svg')
            open(fn, 'w').write(lisse.H + b + '</svg>')
        print(nm, 'cadre plein', [round(v, 2) for v in bb], 'taille', round(bb[2]-bb[0], 1), '×', round(bb[3]-bb[1], 1))
