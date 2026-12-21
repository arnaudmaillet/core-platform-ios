# emote-sticker, version du 2026-12-19 (piste C, lissage 5) — voir README
#   silhouette et coin replié repris du plein de v8.py (repli 5) ;
#   pointes de l'encoche arrondies (ouverture 5), contour = bande uniforme de 5 (bord intérieur arrondi 3),
#   coin replié plein aussi en contour, yeux ovales 2,7 × 4,2 en (22,5 ; 27,5) et (36,5 ; 27,5)
# usage : python3 emote.py <dossier de sortie>
import os, re, sys
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ICI); import lisse

def formes():
    """corps et coin replié : les deux tracés du plein de v8.py (même géométrie que l'ancien emote-sticker)"""
    ici = os.getcwd(); os.chdir(ICI)
    try:
        ns = {}; exec(open('v8.py').read().split('\nassert')[0], ns); p = ns['plein'](5)
    finally:
        os.chdir(ici)
    corps, repli = re.findall(r'<path fill="#fff" stroke="#fff" stroke-width="10" stroke-linejoin="round" d="([^"]+)"/>', p)
    return corps, repli

def yeux(cy=27.5, ry=4.2, rx=2.7, x=(22.5, 36.5)):
    return ''.join('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="#000"/>' % (xx, cy, rx, ry) for xx in x)

def emote_sticker(ro=5, ri=3):
    corps, repli = formes()
    A = lisse.raster('<path fill="#000" stroke="#000" stroke-width="10" stroke-linejoin="round" d="%s"/>' % corps) > 0.5
    A = lisse.morpho(A, ro=ro)                                   # pointes de l'encoche arrondies
    inner = lisse.morpho(lisse.erode(A, 5), ro=ri)               # bande de 5, bord intérieur arrondi
    rep = '<path fill="#000" stroke="#000" stroke-width="10" stroke-linejoin="round" d="%s"/>' % repli
    c = lisse.H + lisse.trace(A & ~inner) + rep + yeux() + '</svg>'
    p = (lisse.H + '<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">'
         + lisse.trace(A).replace('#000', '#fff') + yeux()
         + '</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>' + rep + '</svg>')
    return c, p

if __name__ == '__main__':
    c, p = emote_sticker()
    for suf, s in (('', c), ('-plein', p)):
        open(os.path.join(sys.argv[1], 'emote-sticker' + suf + '.svg'), 'w').write(s)
