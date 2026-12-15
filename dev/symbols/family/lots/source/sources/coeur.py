# Icône like / cœur — trois degrés d'arrondi
# Le cœur = deux disques (lobes) + l'enveloppe qui descend vers une pointe.
# Plein : forme arrondie par lisse (fermeture rn sur l'encoche du haut, ouverture rb sur la pointe).
# Contour : bande d'épaisseur 5 exactement uniforme (forme moins son érosion de 5).
# usage : python3 coeur.py <dossier de sortie>
import math, os, sys
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import lisse
f = lambda v: ('%.2f' % v).rstrip('0').rstrip('.')

def forme(R, d, h, taille=47):
    """lobes de rayon R centrés en (±d, 0), pointe en (0, h) ; mis à l'échelle (plus grande dimension = taille) et centré"""
    s = taille / max(2*(d + R), R + h)
    cy = 32 - (h - R) / 2 * s
    P = lambda x, y: (32 + x*s, cy + y*s)
    def tangente(cx):
        vx, vy = -cx, h; D = math.hypot(vx, vy); a = math.acos(R / D); b = math.atan2(vy, vx)
        pts = [(cx + R*math.cos(b + e*a), R*math.sin(b + e*a)) for e in (1, -1)]
        return max(pts, key=lambda p: abs(p[0]))
    t1, t2 = tangente(-d), tangente(d)
    poly = [P(*t1), P(0, h), P(*t2), P(d, 0), P(-d, 0)]
    body = ''.join('<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(c[0]), f(c[1]), f(R*s)) for c in (P(-d, 0), P(d, 0)))
    body += '<path fill="#000" d="M%sZ"/>' % 'L'.join('%s %s' % (f(x), f(y)) for x, y in poly)
    return body

V = {  # nom : (R, d, h, rayon de l'encoche, rayon de la pointe) ; h = d + R·√2 donne des flancs à 45°
    'coeur-a': (1.0, 0.70, 2.11, 2.0, 3.0),    # classique, flancs à 45°, pointe marquée
    'coeur-b': (1.0, 0.68, 1.90, 3.0, 6.0),    # arrondi
    'coeur-c': (1.0, 0.65, 1.70, 4.0, 9.0),    # fish-eye, dodu
}

# Encoche du haut volontairement pointue (exception au lissage : fermeture 0,5 seulement).
# On écarte les lobes (d proche de R) : leur intersection descend et forme un V net, les flancs restent droits.
# (La courbe paramétrique classique x = 16 sin³t… a été essayée : encoche marquée mais flancs creusés.)
V.update({
    'coeur-e1': (1.0, 0.88, 2.18, 0.5, 6.0),   # encoche moyenne
    'coeur-e2': (1.0, 0.95, 2.25, 0.5, 6.0),   # encoche marquée
    'coeur-e3': (1.0, 0.95, 2.40, 0.5, 6.0),   # encoche marquée, flancs plus raides (cœur plus haut)
})

# Cœurs d'après les références (lobes larges, flancs bombés, petite encoche vive, pointe douce) :
# lobes de rayon R en (±d, 0) ; chaque flanc suit un disque de rayon Rf qui a le même bord extérieur
# que le lobe (tangente verticale au niveau des centres), puis l'enveloppe descend vers la pointe (0, h).
def _hull(pts):
    pts = sorted(set(pts))
    def half(P):
        H = []
        for p in P:
            while len(H) >= 2 and (H[-1][0]-H[-2][0])*(p[1]-H[-2][1]) - (H[-1][1]-H[-2][1])*(p[0]-H[-2][0]) <= 0: H.pop()
            H.append(p)
        return H
    lo = half(pts); up = half(pts[::-1]); return lo[:-1] + up[:-1]

def _clipy(P):  # garde y >= 0 (sous la ligne des centres)
    out = []
    for k in range(len(P)):
        p, q = P[k-1], P[k]
        if (p[1] >= 0) != (q[1] >= 0):
            t = p[1]/(p[1]-q[1]); out.append((p[0] + t*(q[0]-p[0]), 0.0))
        if q[1] >= 0: out.append(q)
    return out

def forme_flanc(R, d, Rf, h, taille=47):
    W = d + R; c = W - Rf; n = 360
    pts = [(sg*c + Rf*math.cos(2*math.pi*i/n), Rf*math.sin(2*math.pi*i/n)) for sg in (-1, 1) for i in range(n)] + [(0.0, h)]
    poly = _clipy(_hull(pts))
    s = taille / max(2*W, R + h); cy = 32 - (h - R)/2*s
    P = lambda x, y: (32 + x*s, cy + y*s)
    b = ''.join('<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(q[0]), f(q[1]), f(R*s)) for q in (P(-d, 0), P(d, 0)))
    b += '<path fill="#000" d="M%sZ"/>' % 'L'.join('%s %s' % (f(x), f(y)) for x, y in (P(*p) for p in poly))
    return b

VF = {  # nom : (R, d, Rf, h, rayon de l'encoche, rayon de la pointe) — hauteur/largeur ≈ 0,87 comme les références
    'coeur-f1': (1.0, 0.70, 1.5, 1.95, 0.5, 3.0),   # encoche légère
    'coeur-f2': (1.0, 0.75, 1.5, 2.05, 0.5, 3.0),   # encoche un peu plus marquée
    'coeur-f3': (1.0, 0.82, 1.5, 2.18, 0.5, 3.0),   # encoche marquée
}

# Flancs courbés : la partie droite entre le disque du flanc et la pointe devient un arc.
# Cet arc touche le disque du flanc (tangence intérieure, raccord lisse) en un point plus haut que la
# tangente d'origine, puis passe par la pointe (0, h). k règle la hauteur du raccord : plus k est petit,
# plus le raccord est haut et plus le flanc est courbé.
def forme_courbe(R, d, Rf, h, k, taille=47):
    W = d + R; c = W - Rf; n = 360
    # point de tangence d'origine (droite issue de la pointe) sur le disque du flanc droit
    vx, vy = -c, h; D = math.hypot(vx, vy); a0 = math.atan2(vy, vx) - math.acos(Rf / D)
    phi = k * a0 if a0 > 0 else a0                       # angle du raccord, mesuré depuis l'horizontale vers le bas
    u = (math.cos(phi), math.sin(phi)); T = (c + Rf*u[0], Rf*u[1]); B = (0.0, h)
    TB = (T[0] - B[0], T[1] - B[1]); Rs = (TB[0]**2 + TB[1]**2) / (2*(u[0]*TB[0] + u[1]*TB[1]))
    O = (T[0] - Rs*u[0], T[1] - Rs*u[1])                 # centre de l'arc du flanc droit
    # arc du flanc droit de T à B (sens horaire à l'écran : y vers le bas)
    t0 = math.atan2(T[1] - O[1], T[0] - O[0]); t1 = math.atan2(B[1] - O[1], B[0] - O[0])
    while t1 < t0: t1 += 2*math.pi
    arc = [(O[0] + Rs*math.cos(t0 + (t1 - t0)*i/n), O[1] + Rs*math.sin(t0 + (t1 - t0)*i/n)) for i in range(n + 1)]
    bas = [(0.0, 0.0)] + [(x, y) for x, y in arc] + [(-x, y) for x, y in reversed(arc)]
    flancs = [(sg*c + Rf*math.cos(2*math.pi*i/n), Rf*math.sin(2*math.pi*i/n)) for sg in (-1, 1) for i in range(n)]
    s = taille / max(2*W, R + h); cy = 32 - (h - R)/2*s
    P = lambda x, y: (32 + x*s, cy + y*s)
    poly = lambda Q: '<path fill="#000" d="M%sZ"/>' % 'L'.join('%s %s' % (f(x), f(y)) for x, y in (P(*p) for p in Q))
    b = ''.join('<circle cx="%s" cy="%s" r="%s" fill="#000"/>' % (f(q[0]), f(q[1]), f(R*s)) for q in (P(-d, 0), P(d, 0)))
    # bas d'un seul tenant (évite les joints entre morceaux) : flanc droit de (W, 0) à T, arc jusqu'à la pointe,
    # puis le symétrique ; le bord y = 0 est recouvert par les lobes
    fl = [(c + Rf*math.cos(phi*j/90), Rf*math.sin(phi*j/90)) for j in range(91)]
    droite = fl + arc
    b += poly(droite + [(-x, y) for x, y in reversed(droite)])
    return b

VC = {  # nom : (R, d, Rf, h, k) — base T2 (R 1, d 0,75, Rf 1,5, h 2,05), ouverture de la pointe 0,5
    'coeur-k1': (1.0, 0.75, 1.5, 2.05, 0.75),   # flancs légèrement courbés
    'coeur-k2': (1.0, 0.75, 1.5, 2.05, 0.5),    # flancs courbés
    'coeur-k3': (1.0, 0.75, 1.5, 2.05, 0.25),   # flancs bien courbés
}

# Version « trait » : la forme sert de ligne médiane (encoche vive), dessinée 5 plus petite pour que
# le bord extérieur retrouve la taille 47. Le creux intérieur sous l'encoche ne fait plus que 2,5 de rayon.
VT = {  # nom : (paramètres de forme_flanc sans la taille, ouverture de la ligne médiane pour la pointe)
    'coeur-t1': ((1.0, 0.70, 1.5, 1.95), 0.5),
    'coeur-t2': ((1.0, 0.75, 1.5, 2.05), 0.5),
    'coeur-t3': ((1.0, 0.82, 1.5, 2.18), 0.5),
}

def construire(nm):
    if nm in VC:
        return lisse.trait(forme_courbe(*VC[nm], taille=42), 0.5, 5)
    if nm in VT:
        prm, ro = VT[nm]; return lisse.trait(forme_flanc(*prm, taille=42), ro, 5)
    if nm in VF:
        R, d, Rf, h, rn, rb = VF[nm]; b = forme_flanc(R, d, Rf, h)
        return lisse.bande(b, rn, rb, 5), lisse.lisse(b, rn, rb)
    R, d, h, rn, rb = V[nm]; b = forme(R, d, h)
    return lisse.bande(b, rn, rb, 5), lisse.lisse(b, rn, rb)

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in (sys.argv[2:] or list(V) + list(VF) + list(VT) + list(VC)):
        c, p = construire(nm)
        for suf, s in (('', c), ('-plein', p)):
            fn = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn), fn
            open(fn, 'w').write(lisse.H + s + '</svg>')
