# Lot 8 — carte et lieux (voir ../correspondance-sf.md)
# usage : python3 lot8.py <dossier de sortie> [noms…]
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
R = {'__file__': os.path.join(ICI, 'lot1.py')}
exec(open(os.path.join(ICI, 'lot1.py')).read().split('\nif __name__')[0], R)
f, P, st, fill, disque, cercle, masque, blanc, lisse, GAP, K = (R[k] for k in
    'f P st fill disque cercle masque blanc lisse GAP K'.split())
rect_fe = R['R']['rect_fe']
WP = 6.5
RR = 21.5
def coupe(d, w=5): return st(d, w + 2*GAP, '#fff') + st(d, w)
BARRE = 'M13 12L51 52'
def barre(cp, d=BARRE): return cp[0] + coupe(d), cp[1] + coupe(d)
def pointe(T, tg, l=6):
    nr = (-tg[1], tg[0])
    return 'M%sL%sL%s' % (P((T[0] - l*tg[0] + l*nr[0], T[1] - l*tg[1] + l*nr[1])), P(T),
                          P((T[0] - l*tg[0] - l*nr[0], T[1] - l*tg[1] - l*nr[1])))

# ---------- localisation : mire (ma position) ----------
def localisation(r=14):
    rep = 'M32 12V%sM32 %sV52M12 32H%sM%s 32H52' % (f(32 - r), f(32 + r), f(32 - r), f(32 + r))
    return cercle(32, 32, r) + st(rep) + disque(32, 32, 4.5), \
           disque(32, 32, r + 2.5) + st(rep, WP) + cercle(32, 32, 5.5, '#fff', 3.5)
def localisation_barree(): return barre(localisation())

# ---------- repère (marqueur de carte en goutte, flancs bombés) ----------
def _marqueur(cx=32, cy=24, r=15.5, pointe_y=None, th=35, alpha=48, kk=0.55):
    """goutte inversée aux flancs bombés (fish-eye) : tête ronde, flancs convexes tangents au cercle en J
    (th degrés sous l'horizontale) et arrivant à la pointe avec un demi-angle alpha"""
    if pointe_y is None: pointe_y = cy + 1.6*r      # pointe courte : 0,6 r sous la tête
    t, al = math.radians(th), math.radians(alpha)
    J = (cx + r*math.cos(t), cy + r*math.sin(t)); tg = (-math.sin(t), math.cos(t))
    T = (cx, pointe_y); dt = (math.sin(al), -math.cos(al))
    # X : rencontre de la tangente en J et de la direction de la pointe
    det = tg[0]*(-dt[1]) + tg[1]*dt[0]
    s_ = ((T[0] - J[0])*(-dt[1]) + (T[1] - J[1])*dt[0]) / det
    X = (J[0] + s_*tg[0], J[1] + s_*tg[1])
    c1 = (T[0] + kk*(X[0] - T[0]), T[1] + kk*(X[1] - T[1])); c2 = (J[0] + kk*(X[0] - J[0]), J[1] + kk*(X[1] - J[1]))
    m = lambda p: (2*cx - p[0], p[1])
    return 'M%s %sC%s %s %sA%s %s 0 1 0 %sC%s %s %s %sZ' % (
        f(cx), f(pointe_y), P(c1), P(c2), P(J), f(r), f(r), P(m(J)), P(m(c2)), P(m(c1)), f(cx), f(pointe_y))
def _repere(cx=32, cy=24, r=15.5, pointe_y=None, trou=5, ep=5):
    cc, pp = lisse.trait(fill(_marqueur(cx, cy, r, pointe_y), '#000', 0.01), ro=1.5, ep=ep)
    return cc + cercle(cx, cy, trou, '#000', 4.5), pp + disque(cx, cy, trou, '#fff')
def repere(): return _repere()
def repere_barre(): return barre(_repere(), 'M14.5 13L49.5 51')
def repere_cercle():
    pin = fill(_marqueur(32, 28.5, 9), '#000', 1.5)
    return cercle(32, 32, RR) + pin + disque(32, 28.5, 3.2, '#fff'), \
           masque(disque(32, 32, RR + 2.5, '#fff'), pin + disque(32, 28.5, 3.2, '#fff'))
def repere_cercle_barre(): return barre(repere_cercle())
def repere_sol():
    c, p = _repere(cy=21, r=12.5, trou=4.5)
    sol = '<ellipse cx="32" cy="43" rx="20.5" ry="7.5" %s/>'
    zone = fill(_marqueur(32, 21, 12.5), '#fff', 5 + 2*GAP)
    return sol % (K % ('#000', 5)) + zone + c, sol % (K % ('#000', WP)) + zone + p

# ---------- déplacer (quatre flèches) ----------
def deplacer():
    d = 'M32 11.5V52.5M11.5 32H52.5' + pointe((32, 11.5), (0, -1)) + pointe((32, 52.5), (0, 1)) + \
        pointe((11.5, 32), (-1, 0)) + pointe((52.5, 32), (1, 0))
    return st(d), st(d, 7)

# ---------- trophée ----------
def trophee():
    corps = fill('M20.5 13.5H43.5V25A11.5 11.5 0 0 1 20.5 25ZM24.5 46H39.5V51H24.5Z', '#000', 0.01)
    pied = 'M32 37V46'
    anses = 'M20.5 16.5H13.5V19.5A8.5 8.5 0 0 0 21.5 28M43.5 16.5H50.5V19.5A8.5 8.5 0 0 1 42.5 28'
    cc, pp = lisse.trait(corps, ro=1.0, ep=5)
    return cc + st(pied) + st(anses), pp + st(pied, WP) + st(anses, WP)

# ---------- boutique (vitrine à store) ----------
def boutique():
    fest = 'A5 5 0 0 1 42 24A5 5 0 0 1 32 24A5 5 0 0 1 22 24A5 5 0 0 1 12 24'
    store = 'M16 12H48L52 24' + fest + 'Z'
    murs = 'M16 29V46.5A6 6 0 0 0 22 52.5H42A6 6 0 0 0 48 46.5V29'
    porte = 'M27 52.5V44A3 3 0 0 1 30 41H34A3 3 0 0 1 37 44V52.5'
    corps = 'M16 26H48V46.5A6 6 0 0 1 42 52.5H22A6 6 0 0 1 16 46.5Z'
    cs, ps = lisse.trait(fill(store, '#000', 0.01), ro=1.0, ep=5)
    c = cs + st(murs) + st(porte)
    p = masque(fill(corps, '#fff') , fill(porte + 'Z', '#000', 0.01) + st(porte, 0.01)) + \
        ps.replace('#000', '#fff').replace('fill="#fff"', 'fill="#fff" stroke="#fff" stroke-width="%s"' % f(2*GAP), 1) + ps
    return c, p

# ---------- avion ----------
AVION = ('M32 10.5C34.5 10.5 36.5 13 36.5 16.5V25L52.5 35V42.5L36.5 37.5V44L42 48.5V53L32 50.5L22 53V48.5L27.5 44V37.5L11.5 42.5V35'
         'L27.5 25V16.5C27.5 13 29.5 10.5 32 10.5Z')
def avion():
    g = '<g transform="rotate(45 32 32)">%s</g>' % fill(AVION, '#000', 0.01)
    return lisse.trait(g, ro=1.2, ep=4.5)

# ---------- calendrier ----------
def calendrier():
    cadre = rect_fe(12.5, 15.5, 51.5, 52, 8)
    entete = 'M12.5 26.5H51.5'
    anneaux = 'M23.5 10.5V19M40.5 10.5V19'
    pts = [(x, y) for y in (35, 44) for x in (23, 32, 41)]
    jours = ''.join(disque(x, y, 2.8) for x, y in pts)
    c = st(cadre) + st(entete) + jours + st(anneaux)
    p = masque(fill(cadre, '#fff'), ''.join(disque(x, y, 3.2) for x, y in pts)) + coupe(anneaux)
    return c, p

# ---------- mallette ----------
def mallette():
    poignee = 'M24.5 20V16A4 4 0 0 1 28.5 12H35.5A4 4 0 0 1 39.5 16V20'
    corps = rect_fe(11.5, 20, 52.5, 52, 8, 0.02)
    ligne = 'M11.5 34H52.5'
    return st(poignee) + st(corps) + st(ligne), st(poignee, WP) + masque(fill(corps, '#fff'), st(ligne, 3.5))

PISTES = {'localisation': localisation, 'localisation-barree': localisation_barree, 'repere': repere,
          'repere-barre': repere_barre, 'repere-cercle': repere_cercle, 'repere-cercle-barre': repere_cercle_barre,
          'repere-sol': repere_sol, 'deplacer': deplacer, 'trophee': trophee, 'boutique': boutique, 'avion': avion,
          'calendrier': calendrier, 'mallette': mallette}
RO_PLEIN = {'localisation': 1.0, 'localisation-barree': 1.0, 'repere-cercle': 1.0, 'repere-cercle-barre': 1.0,
            'repere-sol': 1.0, 'boutique': 1.0, 'calendrier': 1.0, 'mallette': 1.0, 'repere-barre': 1.0}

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
