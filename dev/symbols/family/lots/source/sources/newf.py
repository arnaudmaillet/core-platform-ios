# Crayon de nouveau-message-b-crayon à un angle donné (même construction que newe.py).
# La mine reste en T = (22,5 ; 41,5) et le bout du crayon reste à la même hauteur (y = 15,5) :
# seul l'angle change. À 45° on retrouve exactement l'icône d'origine.
import math, sys
sys.path.insert(0, '.')
def nouveau_message(theta):
    T = (22.5, 41.5); E = (T[0] + (T[1] - 15.5)/math.tan(math.radians(theta)), 15.5)
    src = open('newe.py').read().split('\nD=')[0]
    old = 'T,E,w,r=10,0.06,(22.5,41.5),(48.5,15.5),5,3.25'
    assert old in src
    src = src.replace(old, 'T,E,w,r=10,0.06,%r,%r,5,3.25' % (T, E))
    ns = {}; exec(src, ns); pen3 = ns['pen3']; f = ns['f']
    fd, a, b = ns['parts'](ns['k'], ns['t']); el, cc, hw = pen3.plein_trait(a, b, 9)
    cen = f"M{f(cc[0][0])} {f(cc[0][1])}L{f(cc[1][0])} {f(cc[1][1])}"
    return ns['c'], ns['make'](fd, cen, '', el, thr=2.5 + hw)[1]
