"""The owner's animations at the app's line weight (#3179), through the owner's own generators.

    python3 -B regenerate.py <grid folder> <copy of icones-famille>

The owner's library draws its icons with a 5-unit line; the app's symbols are thinner (6.4 template units, 7.5 for the
two tab glyphs). Nothing here is scaled by hand: the copy's SVGs are replaced by the app's own outlines on the owner's
64 grid (`GRID=<folder>` on the recipes of `dev/symbols`, whose symbols stay byte for byte the shipped ones), then the
owner's `animer.py`, `mouvements/etats.py` and `mouvements/passages.py` draw the motions from them.

WORK ON A COPY: this overwrites the SVGs of the folder it is given, and writes its `animations/`.
"""
import json, os, re, sys

GRID, LIB = sys.argv[1:3]
if os.path.realpath(LIB) == os.path.realpath(os.path.expanduser('~/Desktop/icones-famille')):
    sys.exit("give a copy: the owner's folder is read only")
os.environ['SOURCES'] = f'{LIB}/sources'
sys.path[:0] = [f'{LIB}/sources', f'{LIB}/sources/mouvements']


def face(symbol, layer=0): return json.load(open(f'{GRID}/{symbol}.json'))['layers'][layer]
def scale(symbol): return json.load(open(f'{GRID}/{symbol}.json'))['scale']
def d(polygons): return ''.join('M' + 'L'.join(f'{x:g} {y:g}' for x, y in p) + 'Z' for p in polygons)
def path(polygons, **attributes):
    extra = ''.join(f' {k.replace("_", "-")}="{v}"' for k, v in attributes.items())
    return f'<path fill="#000" fill-rule="evenodd"{extra} d="{d(polygons)}"/>'
def write(name, *elements):
    head = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
    open(f'{LIB}/{name}.svg', 'w').write(head + ''.join(elements) + '</svg>')
def area(p): return abs(sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(p, p[1:]+p[:1])))/2
def middle(p): return sum(y for _, y in p)/len(p)


# The heart and the star: one filled outline each, as the owner's.
for symbol, name in (('core.heart', 'coeur'), ('core.star', 'etoile')):
    write(name, path(face(symbol))); write(name + '-plein', path(face(symbol + '.fill')))

# The bell: its body, then its clapper (the lowest piece), which swings after it. The owner's clapper is a shape with a
# line round it; the app's is the shape they make.
for suffix, plein in (('', ''), ('.fill', '-plein')):
    pieces = face('core.bell' + suffix); clapper = max(pieces, key=middle)
    write('cloche' + plein, path([p for p in pieces if p is not clapper]), path([clapper], stroke_width=0))

# The comment bubble: its ring, then its two lines, drawn at the ring's weight.
ring = 6.4 / scale('core.comment')
bubble = sorted(face('core.comment'), key=area, reverse=True)[:2]
write('commentaire-a-lignes', path(bubble),
      f'<path fill="none" stroke="#000" stroke-width="{ring:g}" stroke-linecap="round" d="M21 25H43M21 35H35"/>')

# The two selected tabs. The Messages names are the other way round: `message-trait-pli` is the FILL.
write('accueil-route-rue-plein', path(face('core.home.fill')))
fold = 7.5 / scale('core.tab.message')
source = open(f'{LIB}/message-trait-pli.svg').read()
assert source.count('stroke-width="5"') == 1, "the owner's bubble changed shape"
open(f'{LIB}/message-trait-pli.svg', 'w').write(source.replace('stroke-width="5"', f'stroke-width="{fold:g}"'))

# The profile's tabs, both faces, and the plain ones: filled outlines, taken as the app draws them.
for symbol, name, faces in (('core.posts', 'publications', 2), ('core.tag', 'identification', 2), ('core.activity', 'activite', 2),
                            ('core.megaphone', 'channel', 2), ('core.location', 'localisation', 0), ('core.comment.open', 'commentaire-ouvrir', 0),
                            ('core.settings', 'parametres', 1)):
    if faces != 1: write(name, path(face(symbol)))
    if faces: write(name + '-plein', path(face(symbol + '.fill')))

# The pin and the link stay the owner's lines, at the app's weight: their generators move the lines themselves.
def lines(name, symbol, *widths):
    source = open(f'{LIB}/{name}.svg').read(); thin = 6.4 / scale(symbol) / THICK.get(name, 1)
    assert source.count('stroke-width="5"') in widths, f"the owner's {name} changed shape"
    open(f'{LIB}/{name}.svg', 'w').write(source.replace('stroke-width="5"', f'stroke-width="{thin:g}"'))
THICK = {'copier-lien': 1.12}                       # drawn scaled up by as much
lines('copier-lien', 'core.link', 1)
lines('punaise-c-fisheye', 'core.bookmark', 2); lines('punaise-c-fisheye-plein', 'core.bookmark', 2)
write('retourner-camera-plein', path(face('core.camera.flip.fill')))

import animer, appareils, etats, fleches, mouv, passages, personnes, statuts, textes

# The generators trace a drawing's outline from a raster (`tracer`). A drawing that is already polygons is taken as it is.
def exact(traced):
    def tracer(corps):
        flat = re.findall(r'<path fill="#000" fill-rule="evenodd"(?: stroke-width="0")? d="([MLZ\d. -]*)"/>', corps)
        if len(flat) != 1 or corps.count('<path') != 1: return traced(corps)
        return [[tuple(float(v) for v in q.split()) for q in m.split('L')] for m in re.findall(r'M([^Z]*)Z', flat[0])]
    return tracer
for module in (animer, mouv, etats, passages): module.tracer = exact(module.tracer)
personnes.tracer_ = exact(personnes.tracer_)
personnes.ligne.__defaults__ = (ring,) + personnes.ligne.__defaults__[1:]       # the comment's lines, at the app's weight

personnes.trait.__defaults__ = (6.4 / scale('core.comment.open'),) + personnes.trait.__defaults__[1:]

# The arrows are drawn by their middle line, 5 wide (8 filled): at the app's weight, and still, the app's own polygons.
ARROWS = {'repost': 'core.repost', 'retourner-camera': 'core.camera.flip'}
weight = 1; drawn = fleches.groupe
fleches.groupe = lambda nom, it, w=5, plein=False: drawn(nom, it, w * weight, plein)
fleches.polygones = lambda f: face(ARROWS[os.path.basename(f)[:-4].replace('-plein', '')] + ('.fill' if mouv.est_plein(f) else ''))
def arrows(make, name, width=None):
    global weight; weight = (width or 6.4 / scale(ARROWS[name.replace('-plein', '')])) / 5
    return make(ici(name), name)
# The clock's hands: thinned all round, as the symbol is.
thinner = 5 - 6.4 / scale('core.activity'); hands = statuts.aiguilles
statuts.aiguilles = lambda piece, c, haut, bas, w, grande, petite, rc, fin: hands(
    piece, c, haut, bas, w - thinner, grande, petite, (w - thinner) * 1.2, fin)

A = f'{LIB}/animations'; os.makedirs(f'{A}/etats', exist_ok=True)
def save(name, motion):
    text = json.dumps(motion, separators=(',', ':')); open(f'{A}/{name}.json', 'w').write(text)
    print(name, motion['op'], 'frames', len(text), 'bytes')

for name in ('cloche', 'cloche-plein', 'accueil-route-rue-plein', 'message-trait-pli', 'commentaire-a-lignes'):
    icon = name.replace('-plein', '')
    save(name, animer.ICONES[icon][0](f'{LIB}/{name}.svg', name))
ici = lambda name: f'{LIB}/{name}.svg'
for name in ('repost', 'repost-plein'): save(name, arrows(fleches.repost, name))
# The camera's arrows are cut in it, 4 wide: the app's body is thinner all round, so its cuts are as much wider.
save('retourner-camera-plein', arrows(fleches.retourner_camera, 'retourner-camera-plein', 4 + 5 - 6.4 / scale('core.camera.flip.fill')))
for module, make, names in ((animer, 'coeur', 'coeur'), (statuts, 'etoile', 'etoile'),
                            (statuts, 'activite', 'activite'), (personnes, 'identification', 'identification'), (appareils, 'megaphone', 'channel')):
    for name in (names, names + '-plein'): save(name, getattr(module, make)(ici(name), name))
import medias
for name in ('publications', 'publications-plein'): save(name, medias.publications(ici(name), name))
import son
save('localisation', son.localisation(ici('localisation'), 'localisation'))
save('commentaire-ouvrir', personnes.commentaire_ouvrir(ici('commentaire-ouvrir'), 'commentaire-ouvrir'))
save('parametres-plein', animer.reglage(ici('parametres-plein'), 'parametres-plein'))
for name, motion in etats.tous():
    if name.startswith(('coeur', 'etoile')): save(f'etats/{name}', motion)
save('etats/cloche-remplir', passages.aller('cloche'))
save('etats/cloche-vider', passages.retour('cloche'))

# The link: its lines are 5.6 wide in the generator.
line = textes.trait
textes.trait = lambda sh, w=5, *rest, **more: line(sh, w * 6.4 / scale('core.link') / 5.6, *rest, **more)
save('copier-lien', textes.copier_lien(ici('copier-lien'), 'copier-lien'))

# The QR code: rings of 8.5 and dots of 3 at a 5-unit line, both thinned as the line is. A ring is written as two discs,
# one cut in the other: a disc that grows is one path and where it stands, a line that grows is a path an image.
thin = 6.4 / 5 / scale('core.qrcode'); disc, piece = appareils.ellb, appareils.gr
def ring_or_dot(c, suite):
    k = thin if suite[0][1] == 3 else 1
    return {'ty': 'sh', 'ks': mouv.cles([(t, [disc(c, (r * k, 0), (0, r * k))]) for t, r in suite], 0), 'suite': (c, suite)}
def cut(nom, formes, trait=0, **more):
    if nom != 'anneau': return piece(nom, formes, trait, **more)
    c, suite = formes[0]['suite']; half = trait * thin / 2
    return piece(nom, [ring_or_dot(c, [(t, r + side) for t, r in suite]) for side in (half, -half)], **more)
appareils.rond_anime, appareils.gr = ring_or_dot, cut
appareils.ellb = lambda c, a, b: disc(c, *((x * thin, y * thin) for x, y in (a, b)))
save('qrcode', appareils.qrcode(ici('qrcode'), 'qrcode'))

# The pin: the plain motions first, from its two lines, then the passages, whose fronts read its outlines.
weight = 6.4 / scale('core.bookmark')
appareils.gr = lambda nom, formes, trait=0, **more: piece(nom, formes, trait and weight, **more)
for name in ('punaise-c-fisheye', 'punaise-c-fisheye-plein'): save(name, appareils.punaise(ici(name), name))
write('punaise-c-fisheye', path(face('core.bookmark'))); write('punaise-c-fisheye-plein', path(face('core.bookmark.fill')))
save('etats/punaise-c-fisheye-remplir', passages.aller('punaise-c-fisheye'))
save('etats/punaise-c-fisheye-vider', passages.retour('punaise-c-fisheye'))
