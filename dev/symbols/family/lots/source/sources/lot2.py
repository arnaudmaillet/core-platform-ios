# Lot 2 — personnes et contacts (voir ../correspondance-sf.md)
# usage : python3 lot2.py <dossier de sortie> [noms…]
import math, os, re, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
A = {'__file__': os.path.join(ICI, 'amis.py')}
exec(open(os.path.join(ICI, 'amis.py')).read().split('\nif __name__')[0], A)
bulged = R['bulged']; rect_fe = R['R']['rect_fe']
FAM = os.path.dirname(ICI)
def coupe(d, w=5):  # trait blanc élargi de l'écart puis le trait : détourage de 3
    return st(d, w + 2*GAP, '#fff') + st(d, w)

# ---------- silhouette d'unfollow + signe à droite (même position qu'inscription / unfollow) ----------
# (versions remplacées le 2026-12-20 par profils.py : profil décalé à droite + pastille ; gardées pour l'historique)
SIL_C, SIL_P = A['profil_c'](), A['profil_p']()
def signe(d, extra=''): return SIL_C + st(d) + extra, SIL_P + st(d) + extra
def profil_valide(): return signe('M43.5 29.5L47.5 33.5L54 26')
def profil_retire(): return signe('M44.5 25L52.5 33M52.5 25L44.5 33')
def profil_question():
    return signe('M44.2 23.6A4.4 4.4 0 1 1 51.1 27.4C49.8 28.2 49 29 49 30.8', disque(49, 37.4, 2.7))
def _badge(motif):
    zone = disque(46, 44, 9.5 + GAP, '#fff')
    return SIL_C + zone + motif, SIL_P + zone + motif
def profil_horloge():
    return _badge(disque(46, 44, 9.5) + st('M46 38.5V44.5L49.5 46.5', 3, '#fff'))
def profil_bouclier():
    sh = 'M46 34.5L54.5 37.5V43.5C54.5 48.5 51 51.8 46 53.5C41 51.8 37.5 48.5 37.5 43.5V37.5Z'
    return _badge(fill(sh, '#000', 1.5) + st('M42.3 43.8L45 46.5L49.8 41.3', 2.8, '#fff'))

# ---------- avatar par défaut : silhouette dans le cercle ----------
def profil_cercle():
    epaules = 'M17.1 47.5C19.5 41 25 38.5 32 38.5C39 38.5 44.5 41 46.9 47.5'
    c = cercle(32, 32, 21.5) + cercle(32, 25.5, 7) + st(epaules)
    corps = '<path fill="#000" d="M14 60C14 45 21 40.5 32 40.5C43 40.5 50 45 50 60Z"/>'
    interieur = 'm-%d' % 0
    p = masque(disque(32, 32, 24, '#fff'),
               disque(32, 25.5, 9.5) +
               '<g clip-path="url(#ci)">%s</g>' % corps.replace('d="M14 60C14 45 21 40.5 32 40.5', 'd="M14 60C14 44 20.5 38 32 38')) \
        + '<clipPath id="ci"><circle cx="32" cy="32" r="19"/></clipPath>'
    return c, p

# ---------- personnes (gens en général) : piste C d'amis, l'un devant, l'autre derrière en haut ----------
PERSONNES = ((0.8, 23, 22), (0.64, 44, 16))   # devant (échelle, tête x, y), derrière plus petit en haut à droite

# ---------- main levée (bloquer) ----------
DOIGTS = [(17.5, 25, 19.5), (25, 32.5, 15.5), (32.5, 40, 16.5), (40, 47.5, 21.5)]   # bords et centre de l'arrondi
CREUX = 31.5
PAUME = 'V40C47.5 48 41 53.5 33 53.5H31C25.5 53.5 22 51 19 47L11.8 37C10.2 34.6 11.3 31.5 14 31.5C15.6 31.5 16.8 33 17.5 36Z'
def _main_c():
    d = ''
    for i, (x0, x1, yc) in enumerate(DOIGTS):
        d += 'M%s %sV%sA3.75 3.75 0 0 1 %s %sV%s' % (f(x0), f(CREUX if i else 36), f(yc), f(x1), f(yc), f(CREUX if i < 3 else 40))
    d += 'M47.5 40' + PAUME.replace('Z', '')
    return st(d)
def _main_p():
    d = 'M17.5 36'
    for x0, x1, yc in DOIGTS:
        d += 'V%sA3.75 3.75 0 0 1 %s %s' % (f(yc), f(x1), f(yc))
    d += PAUME
    sep = ''.join('M%s %sV4' % (f(x1), f(CREUX)) for x0, x1, yc in DOIGTS[:3])
    return fill(d) + st(sep, 2.6, '#fff')
def main_levee(): return _main_c(), _main_p()
def main_barree():
    b = 'M12.5 11.5L51.5 52.5'
    return _main_c() + coupe(b), _main_p() + coupe(b)

# ---------- pas intéressé : pouce vers le bas (pouce levé retourné) ----------
def pouce_bas():
    main = 'M24 30L31.5 14.8C33 11.8 38 12.3 38 16.3L36.8 25.5H47.5A4.8 4.8 0 0 1 52.2 31.2L49.6 46.2A6 6 0 0 1 43.7 51.2H24Z'
    manche = 'M11 29.5H16V51.2H11Z'
    rot = lambda b: '<g transform="rotate(180 32 32)">%s</g>' % b
    return rot(st(main) + st(manche)), rot(fill(main) + fill(manche))

# ---------- arobase ----------
def arobase(r=21.5, ri=7.5):
    a0, a1 = math.radians(18), math.radians(62)
    p0 = (32 + r*math.cos(a0), 32 + r*math.sin(a0)); p1 = (32 + r*math.cos(a1), 32 + r*math.sin(a1))
    d = 'M%s 24.5V35A5.5 5.5 0 0 0 %sA%s %s 0 1 0 %s' % (f(32 + ri), P(p0), f(r), f(r), P(p1))
    c = cercle(32, 32, ri) + st(d)
    r2 = r - 0.75; p0 = (32 + r2*math.cos(a0), 32 + r2*math.sin(a0)); p1 = (32 + r2*math.cos(a1), 32 + r2*math.sin(a1))
    d2 = 'M%s 24.5V35A5.5 5.5 0 0 0 %sA%s %s 0 1 0 %s' % (f(32 + ri), P(p0), f(r2), f(r2), P(p1))
    return c, st(d2, 6.5) + cercle(32, 32, ri, '#000', 6.5)

# ---------- enveloppe ----------
def enveloppe():
    cadre = rect_fe(12.5, 15.5, 51.5, 48.5, 8)
    v = 'M18.5 23L32 33.5L45.5 23'
    return st(cadre) + st(v), masque(fill(cadre, '#fff'), st(v))

# ---------- téléphone (combiné) ----------
def telephone():
    forme = ('M19 12L27.5 20.5L20.5 27.5A24.8 24.8 0 0 0 36.5 43.5L43.5 36.5L52 45L44.5 52.5'
             'A32 32 0 0 1 11.5 19.5Z')
    cc, pp = lisse.trait(fill(forme, '#000', 0.01), ro=3.5, ep=5)
    return cc, pp

# ---------- bulle du message privé de la famille (message-trait-pli) pour message-valide ----------
# checkmark.message sert aux confirmations de lecture des messages privés : on garde la forme du message,
# et la coche remplace le trait courbe.
_s = open(os.path.join(FAM, 'message-trait-pli-contour.svg')).read()
BULLE_ANNEAU = re.search(r'<path fill="#000" fill-rule="evenodd" d="([^"]+)"', _s).group(1)
BULLE = re.search(r'<path fill="#fff" d="([^"]+)"', open(os.path.join(FAM, 'message-trait-pli.svg')).read()).group(1)
def message_valide():
    ch = st('M23 30.5L29.5 37L41 25')
    return '<path fill="#000" fill-rule="evenodd" d="%s"/>' % BULLE_ANNEAU + ch, masque('<path fill="#fff" d="%s"/>' % BULLE, ch)

# ---------- sous-titres ----------
def sous_titres():
    cadre = rect_fe(12.5, 15.5, 51.5, 48.5, 9)
    lignes = st('M21 30.5H43M26.5 40H37.5')
    return st(cadre) + lignes, masque(fill(cadre, '#fff'), lignes)

# ---------- répondre ----------
def repondre():
    d = 'M24.5 18.5L11.5 31.5L24.5 44.5M11.5 31.5H36.5C45.5 31.5 52 38 52 47V48.5'
    return st(d), st(d, 7.5)

# ---------- boîte de réception (tray) ----------
def boite_reception():
    bord = 'M10.5 35L16.8 18.2A5 5 0 0 1 21.5 15H42.5A5 5 0 0 1 47.2 18.2L53.5 35V44A6 6 0 0 1 47.5 50H16.5A6 6 0 0 1 10.5 44Z'
    creux = 'M10.5 35H22L25.5 40.5H38.5L42 35H53.5'
    fond = 'M10.5 35H22L25.5 40.5H38.5L42 35H53.5V44A6 6 0 0 1 47.5 50H16.5A6 6 0 0 1 10.5 44Z'
    return st(bord) + st(creux), st(bord) + fill(fond)

# ---------- signaler : fanion (distinct du drapeau de pays) ----------
def signaler():
    fanion = bulged([(14.5, 12), (52, 24), (14.5, 36)], [2.5, 3.5, 2.5], 0.03)
    mat = st('M14.5 11V53')
    return st(fanion) + mat, fill(fanion) + mat

PISTES = {'profil-cercle': profil_cercle, 'profil-valide': profil_valide, 'profil-question': profil_question,
          'profil-retire': profil_retire, 'profil-horloge': profil_horloge, 'profil-bouclier': profil_bouclier,
          'personnes': None, 'main-levee': main_levee, 'main-barree': main_barree, 'pouce-bas': pouce_bas,
          'arobase': arobase, 'enveloppe': enveloppe, 'telephone': telephone, 'message-valide': message_valide,
          'sous-titres': sous_titres, 'repondre': repondre, 'boite-reception': boite_reception, 'signaler': signaler}
FIXES = {'profil-valide', 'profil-question', 'profil-retire', 'profil-horloge', 'profil-bouclier'}   # même place qu'inscription
RO_PLEIN = {'sous-titres': 1.0, 'profil-question': 1.0, 'profil-horloge': 0.0, 'profil-bouclier': 0.0, 'main-levee': 1.0, 'main-barree': 1.0}

def _personnes(c, p):   # recentrage puis ouverture 2,3 en contour et en plein, comme amis
    dx, dy, bb = A['L']['centre'](p)
    g = lambda b: '<g transform="translate(%s %s)">%s</g>' % (f(dx), f(dy), b)
    return lisse.lisse(g(c), rc=0.6, ro=2.3), lisse.lisse(g(p), rc=0.6, ro=2.3), bb

def construire(nm):
    if nm == 'personnes':
        c, p = A['piste_a'](*PERSONNES)
        return _personnes(c, p)
    c, p = PISTES[nm]()
    ro = RO_PLEIN.get(nm, R['R']['RO'])
    if nm in FIXES:   # pas de recentrage, comme inscription (ouverture 2,3)
        return lisse.lisse(c, rc=0.6), lisse.lisse(p, rc=0.6, ro=RO_PLEIN.get(nm, 2.3)), None
    return R['R']['fin'](c, p, ro=ro)

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(PISTES)):
        print(nm, end=' ', flush=True)
        c, p, bb = construire(nm)
        for suf, b in (('', c), ('-plein', p)):
            open(os.path.join(out, nm + suf + '.svg'), 'w').write(lisse.H + b + '</svg>')
        print('taille', bb and (round(bb[2]-bb[0], 1), round(bb[3]-bb[1], 1)))
