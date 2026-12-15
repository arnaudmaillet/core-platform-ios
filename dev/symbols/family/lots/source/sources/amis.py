# Icône ami / follow mutuel — pistes A (deux profils égaux côte à côte), B (profil + coche), C (deux profils, l'un derrière en haut)
# (la double flèche ⇄ en badge a été essayée : trop tassée à 28 px)
# usage : python3 amis.py <dossier de sortie>
import os, sys
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ICI)
L = {'__file__': os.path.join(ICI, 'login.py')}
exec(open(os.path.join(ICI, 'login.py')).read().split('\nif __name__')[0], L)
lisse, f, stroke, masked, GAP, K = L['lisse'], L['f'], L['stroke'], L['masked'], L['GAP'], L['K']
CORPS = 'M10.9 48C10.5 39.8 13.4 38 25 38C36.6 38 39.5 39.8 39.1 48A5 5 0 0 1 34.5 53H15.5A5 5 0 0 1 10.9 48Z'

def profil_c():
    return '<circle cx="25" cy="20" r="9.5" %s/>' % (K % ('#000', 5)) + stroke(CORPS)
def profil_p():
    return ('<circle cx="25" cy="20" r="12" fill="#000"/>'
            '<path fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round" d="%s"/>' % CORPS)

def groupe(s, cx, cy, corps, couleur='#000'):
    """silhouette d'unfollow mise à l'échelle s, centre de la tête en (cx, cy) ; traits gardés à 5"""
    w = 5 / s
    if corps == 'contour':
        b = ('<circle cx="25" cy="20" r="9.5" %s/>' % (K % (couleur, f(w))) +
             '<path %s d="%s"/>' % (K % (couleur, f(w)), CORPS))
    elif corps == 'plein':
        b = ('<circle cx="25" cy="20" r="%s" fill="%s"/>' % (f(9.5 + 2.5/s), couleur) +
             '<path fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round" d="%s"/>' % (couleur, couleur, f(w), CORPS))
    else:  # zone d'exclusion : silhouette pleine élargie de l'écart
        g = GAP / s
        b = ('<circle cx="25" cy="20" r="%s" fill="%s"/>' % (f(9.5 + 2.5/s + g), couleur) +
             '<path fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round" d="%s"/>' % (couleur, couleur, f(w + 2*g), CORPS))
    return '<g transform="translate(%s %s) scale(%s) translate(-25 -20)">%s</g>' % (f(cx), f(cy), f(s), b)

def piste_a(avant=(0.73, 21.05, 22), arriere=(0.73, 42.95, 22)):   # têtes à 21,9 : l'écart de 3 n'entame pas la seconde   # deux profils égaux, l'un légèrement devant
    out = []
    for mode in ('contour', 'plein'):
        fond = '<rect width="64" height="64" fill="#fff"/>'
        derriere = masked(fond.replace('#fff', '#000') + groupe(*arriere, mode, '#fff'), groupe(*avant, 'zone', '#000'))
        out.append(derriere + groupe(*avant, mode))
    return out

def badge(d):
    c = profil_c() + stroke(d); p = profil_p() + stroke(d)
    return c, p

def piste_b(): return badge('M43.5 29.5L47.5 33.5L54 26')
def piste_c(): return piste_a((0.8, 22, 23), (0.72, 43.5, 14.5))   # le second plus haut et un peu plus petit, derrière ; sa tête n'est pas entamée

# (fonction, recentrer, ouverture du contour, ouverture du plein)
PISTES = {'amis-a': (piste_a, True, 2.3, 2.3), 'amis-b': (piste_b, False, 0.0, 0.0), 'amis-c': (piste_c, True, 2.3, 2.3)}

def construire(nm):
    fn, rec, roc, rop = PISTES[nm]
    c, p = fn()
    dx, dy, bb = L['centre'](p) if rec else (0, 0, None)
    g = lambda b: '<g transform="translate(%s %s)">%s</g>' % (f(dx), f(dy), b)
    return lisse.lisse(g(c), rc=L['RC'], ro=roc), lisse.lisse(g(p), rc=L['RCP'], ro=rop), (dx, dy, bb)

if __name__ == '__main__':
    out = sys.argv[1]
    for nm in PISTES:
        cc, pp, info = construire(nm)
        print(nm, 'décalage', [round(float(v), 2) for v in info[:2]], 'cadre', info[2] and [round(float(v), 2) for v in info[2]])
        for suf, s in (('', cc), ('-plein', pp)):
            fn_ = os.path.join(out, nm + suf + '.svg'); assert not os.path.exists(fn_), fn_
            open(fn_, 'w').write(lisse.H + s + '</svg>')
