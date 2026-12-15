# Icône déconnexion — pistes A (porte à gauche, flèche qui sort à droite),
# B (même porte que connexion, flèche qui ressort vers la gauche), C (bouton marche/arrêt)
# usage : python3 deconnexion.py <dossier de sortie>
import os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ICI)
L = {'__file__': os.path.join(ICI, 'login.py')}
exec(open(os.path.join(ICI, 'login.py')).read().split('\nif __name__')[0], L)
lisse, f, P, stroke, masked, GAP = L['lisse'], L['f'], L['P'], L['stroke'], L['masked'], L['GAP']
V = L['ns']   # fonctions de vide.py
frame_arcs, cut_runs, path_runs, poly, clip, circle_arcs = (V[k] for k in
    ('frame_arcs', 'cut_runs', 'path_runs', 'poly', 'clip', 'circle_arcs'))

def fleche(x0, tip, ay=32, arm=8.5):
    s = 1 if tip > x0 else -1
    return 'M%s %sH%s M%s %sL%s %sL%s %s' % (f(x0), f(ay), f(tip), f(tip - s*arm), f(ay - arm),
                                              f(tip), f(ay), f(tip - s*arm), f(ay + arm))

def porte(xc, cote, fl):
    """cote = +1 : on garde x >= xc (porte à droite) ; -1 : x <= xc (porte à gauche)"""
    arcs = frame_arcs()
    orig = V['dist_seg']; V['dist_seg'] = lambda p, a, b: cote * p[0]
    runs = cut_runs(arcs, None, None, cote * xc)
    V['dist_seg'] = orig
    c = stroke(path_runs(arcs, runs)) + stroke(fl)
    pg = clip(poly(arcs, 2.5), (cote, 0), cote * xc - 2.5)
    slab = '<path fill="#fff" d="M%sZ"/>' % 'L'.join(P(p) for p in pg)
    p = masked(slab, stroke(fl, 5 + 2*GAP, '#000')) + stroke(fl)
    return c, p

def piste_a():   # [→ : porte à gauche, la flèche part de l'intérieur et sort à droite
    return porte(37, -1, fleche(23, 53.5))   # bord à 39,5 : l'écart de la pointe n'entaille pas la porte

def piste_b():   # ←] : porte de connexion, la flèche part de l'intérieur et ressort à gauche
    return porte(27, 1, fleche(41, 10.5))

def piste_c(R=17.5, top=10.5, bas=30):   # marche/arrêt
    arcs = circle_arcs(32, 34, R)
    a, b = (32, top), (32, bas)
    trait = 'M32 %sV%s' % (f(top), f(bas))
    c = stroke(path_runs(arcs, cut_runs(arcs, a, b, 2.5 + GAP + 2.5))) + stroke(trait)
    disque = '<circle cx="32" cy="34" r="%s" fill="#fff"/>' % f(R + 2.5)
    p = masked(disque, stroke(trait, 5 + 2*GAP, '#000')) + stroke(trait)
    return c, p

PISTES = {'deconnexion-a': piste_a, 'deconnexion-b': piste_b, 'deconnexion-c': piste_c}

if __name__ == '__main__':
    out = sys.argv[1]
    for nm, fn in PISTES.items():
        c, p = fn()
        cc, pp, info = L['fin'](c, p)
        print(nm, 'décalage', [round(float(v), 2) for v in info[:2]], 'cadre plein', [round(float(v), 2) for v in info[2]])
        for suf, s in (('', cc), ('-plein', pp)):
            fn_ = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn_), fn_
            open(fn_, 'w').write(lisse.H + s + '</svg>')
