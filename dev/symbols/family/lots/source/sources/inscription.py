# Icône inscription — pistes A (profil + plus), B (fiche de compte), C (porte + plus)
# usage : python3 inscription.py <dossier de sortie>
import os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ICI)
L = {'__file__': os.path.join(ICI, 'login.py')}
exec(open(os.path.join(ICI, 'login.py')).read().split('\nif __name__')[0], L)
lisse, f, P, stroke, masked, GAP = L['lisse'], L['f'], L['P'], L['stroke'], L['masked'], L['GAP']
V = L['ns']
frame_arcs, cut_runs, path_runs, poly, clip = (V[k] for k in ('frame_arcs', 'cut_runs', 'path_runs', 'poly', 'clip'))
K = L['K']

# silhouette d'unfollow
TETE, CORPS = (25, 20, 9.5), 'M10.9 48C10.5 39.8 13.4 38 25 38C36.6 38 39.5 39.8 39.1 48A5 5 0 0 1 34.5 53H15.5A5 5 0 0 1 10.9 48Z'

def plus(cx, cy, a):
    return 'M%s %sH%sM%s %sV%s' % (f(cx - a), f(cy), f(cx + a), f(cx), f(cy - a), f(cy + a))

def piste_a():   # profil + plus, à la place du moins d'unfollow
    pl = plus(48.5, 29, 5)
    c = '<circle cx="25" cy="20" r="9.5" %s/>' % (K % ('#000', 5)) + stroke(CORPS) + stroke(pl)
    p = ('<circle cx="25" cy="20" r="12" fill="#000"/>' +
         '<path fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round" d="%s"/>' % CORPS + stroke(pl))
    return c, p

def carte(x0=9.5, y0=15.5, x1=54.5, y1=48.5, r=10):
    return ('M%s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ' %
            (f(x0 + r), f(y0), f(x1 - r), f(r), f(r), f(x1), f(y0 + r), f(y1 - r), f(r), f(r), f(x1 - r), f(y1),
             f(x0 + r), f(r), f(r), f(x0), f(y1 - r), f(y0 + r), f(r), f(r), f(x0 + r), f(y0)))

def piste_b():   # fiche de compte : carte, avatar à gauche, deux lignes à droite
    avatar = ('<circle cx="23" cy="27.5" r="5" fill="%s"/>'
              '<path fill="%s" d="M14.5 42.5A8.5 7 0 0 1 31.5 42.5Z"/>')   # 3,5 d'écart sous la tête
    lignes = 'M38 28H46M38 36H43'
    c = stroke(carte()) + avatar % ('#000', '#000') + stroke(lignes)
    p = masked('<path fill="#fff" stroke="#fff" stroke-width="5" stroke-linejoin="round" d="%s"/>' % carte(),
               avatar % ('#000', '#000') + stroke(lignes))
    return c, p

def piste_c(xc=24):   # porte de connexion avec un plus à l'intérieur
    arcs = frame_arcs()
    orig = V['dist_seg']; V['dist_seg'] = lambda q, a, b: q[0]
    runs = cut_runs(arcs, None, None, xc)
    V['dist_seg'] = orig
    pl = plus(36.5, 32, 7)
    c = stroke(path_runs(arcs, runs)) + stroke(pl)
    pg = clip(poly(arcs, 2.5), (1, 0), xc - 2.5)
    p = masked('<path fill="#fff" d="M%sZ"/>' % 'L'.join(P(q) for q in pg), stroke(pl))
    return c, p

# (fonction, recentrer, ouverture du plein) : pas d'ouverture pour B, elle effacerait les bandes de 3 entre les détourages
PISTES = {'inscription-a': (piste_a, False, 2.3), 'inscription-b': (piste_b, True, 0.0), 'inscription-c': (piste_c, True, 2.3)}

if __name__ == '__main__':
    out = sys.argv[1]
    for nm, (fn, rec, ro) in PISTES.items():
        c, p = fn(); L['RO'] = ro
        cc, pp, info = L['fin'](c, p, recentrer=rec)
        print(nm, 'décalage', [round(float(v), 2) for v in info[:2]])
        for suf, s in (('', cc), ('-plein', pp)):
            fn_ = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn_), fn_
            open(fn_, 'w').write(lisse.H + s + '</svg>')
