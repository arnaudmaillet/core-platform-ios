"""The owner's animations as the app ships them (#3179): each Lottie file of <copy of icones-famille>/animations sampled
at its own 60 images a second into the little `IconMotion` draws (DesignSystem), so the app needs no Lottie for its icons.

    python3 -B bake.py <copy of icones-famille> <grid folder> <DesignSystem/Resources/IconMotions>

One JSON per icon:
  paths    polygons on the owner's 64 grid, [x, y, x, y…], each once however many motions draw it
  series   for a piece whose points move by themselves, its path at each image. Written as the path -1, -2… (the first
           series, the second…) wherever a path goes
  tracks   where a polygon stands at each image, [a, b, c, d, tx, ty] per image, or once when it never moves
  motions  by name: `frames` (the last image's number), `reach` (the box the ink ever takes, [x0, y0, x1, y1]) and
           `layers`, drawn in order, each with its `tone` (0: the ink, 1: the colour of "on"), the images it is `from`
           and `until`, and what it draws:
             fill   [[path, track]…], filled by parity
             line   a stroked line: `path`, `track`, `width`, `until`, how much of it is drawn at each image, and `since`,
                    where it starts when that is not its beginning
             zone   [[path, track]…] and `inside`: only what is under the zone, or only what is not
             cuts   lines, as `line`, taken off what it draws
  badge    the Messages tab's: the `cut` and the `dot`, which never move, and the clearance round the dot as a circle,
           `clear` [x, y, radius], for where the bubble moves past its own outline
"""
import json, math, os, sys
LIB, GRID, OUT = sys.argv[1:4]
E = 8                                       # the generators write 512 units for 64

# icon: {motion: (file, the tone of the colours in it)}
ICONES = {
    'heart': {'fill': 'etats/coeur-remplir', 'empty': 'etats/coeur-vider',
              'fillOverMedia': 'etats/coeur-media-activer', 'emptyOverMedia': 'etats/coeur-media-retirer'},
    'star': {'fill': 'etats/etoile-remplir', 'empty': 'etats/etoile-vider'},
    'pin': {'fill': 'etats/punaise-c-fisheye-remplir', 'empty': 'etats/punaise-c-fisheye-vider'},
    'bell': {'fill': 'etats/cloche-remplir', 'empty': 'etats/cloche-vider'},
    'comment': {'tap': 'commentaire-a-lignes'},
    'home': {'tap': 'accueil-route-rue-plein'},
    'messages': {'tap': 'message-trait-pli'},
    'settings': {'tap': 'parametres-plein'},
    'location': {'tap': 'localisation'},
    'openComments': {'tap': 'commentaire-ouvrir'},
    'link': {'tap': 'copier-lien'},
    'qrcode': {'tap': 'qrcode'},
    'cameraFlip': {'tap': 'retourner-camera-plein'},
} | {                                       # the profile's tabs: the outline and the fill move alike
    name: {'tap': f'{file}-plein', 'tapOutline': file} for name, file in (
        ('posts', 'publications'), ('liked', 'coeur'), ('saved', 'etoile'), ('reposts', 'repost'),
        ('tagged', 'identification'), ('activity', 'activite'), ('channels', 'channel'))
}

# A drawing the generators make from its middle lines, whose corners are not quite the app's: the images at rest are the
# app's own polygons, [the first's symbol and tone, the last's].
REST = {
    'activity': {'tap': [('core.activity.fill', 0)]*2, 'tapOutline': [('core.activity', 0)]*2},
    'link': {'tap': [('core.link', 0)]*2},
    'pin': {'fill': [('core.bookmark', 0), ('core.bookmark.fill', 1)], 'empty': [('core.bookmark.fill', 1), ('core.bookmark', 0)]},
}


# ---------- a Lottie value at an image ----------
def ease(c, u):
    first = lambda v: v[0] if isinstance(v, list) else v
    x1, y1, x2, y2 = (first(c[k][a]) for k, a in (('o', 'x'), ('o', 'y'), ('i', 'x'), ('i', 'y')))
    lo, hi = 0., 1.
    for _ in range(40):
        m = (lo+hi)/2
        if 3*m*(1-m)**2*x1+3*m*m*(1-m)*x2+m**3 < u: lo = m
        else: hi = m
    return 3*m*(1-m)**2*y1+3*m*m*(1-m)*y2+m**3


def at(value, t, mix=None):
    if not value['a']: return value['k']
    keys = value['k']; first = lambda k: k['s']
    if t <= keys[0]['t']: return first(keys[0])
    for a, b in zip(keys, keys[1:]):
        if t < b['t']:
            if a.get('h'): return first(a)
            u = ease(a, (t-a['t'])/(b['t']-a['t']))
            return (mix or (lambda p, q, u: [x+(y-x)*u for x, y in zip(p, q)]))(first(a), first(b), u)
    return first(keys[-1])


def clearance(cut, dot):
    """The circle the cut follows inside the bubble: round the dot's middle, at the middle distance of the largest cut."""
    points = [p for piece in dot for p in piece]
    x, y = ((min(v)+max(v))/2 for v in zip(*points))
    far = sorted(math.hypot(px-x, py-y) for px, py in max(cut, key=len))
    return [round(x, 3), round(y, 3), round(far[len(far)//2], 3)]


def number(v): return v[0] if isinstance(v, list) else v


# ---------- transforms, [a b c d tx ty], points as columns ----------
def then(m, n):                             # m first, then n
    a, b, c, d, x, y = m; e, f, g, h, u, v = n
    return [a*e+b*g, a*f+b*h, c*e+d*g, c*f+d*h, x*e+y*g+u, x*f+y*h+v]
def shift(x, y): return [1, 0, 0, 1, x, y]
def stand(k, t):
    """A layer's or a group's transform at image t: about its anchor, scaled, turned, put in its place."""
    s, p, a = at(k['s'], t), at(k['p'], t), at(k['a'], t); r = math.radians(number(at(k['r'], t)))
    m = then(shift(-a[0]/E, -a[1]/E), [s[0]/100, 0, 0, s[1]/100, 0, 0])
    m = then(m, [math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0])
    return then(m, shift(p[0]/E, p[1]/E))
def moved(m, p): return [(m[0]*x+m[2]*y+m[4], m[1]*x+m[3]*y+m[5]) for x, y in p]


# ---------- polygons ----------
def lighter(p, eps=.008, closed=True):
    """The polygon without the points its edges do not need (Douglas–Peucker, 0.008 of the 64 grid: 0.004 pt on a 28 pt glyph)."""
    def cut(q):
        if len(q) < 3: return q
        (x0, y0), (x1, y1) = q[0], q[-1]; n = math.hypot(x1-x0, y1-y0) or 1e-9
        far, k = max((abs((x1-x0)*(y0-y)-(x0-x)*(y1-y0))/n if n > 1e-6 else math.hypot(x-x0, y-y0), i) for i, (x, y) in enumerate(q[1:-1], 1))
        return cut(q[:k+1])[:-1]+cut(q[k:]) if far > eps else [q[0], q[-1]]
    if not closed: return cut(p)
    k = max(range(len(p)), key=lambda i: math.hypot(p[i][0]-p[0][0], p[i][1]-p[0][1]))
    return cut(p[:k+1])[:-1]+cut(p[k:]+[p[0]])[:-1]
def flat(shape, n=16):
    """A Lottie path's points: its corners, and `n` steps along each of its curves. A line that closes comes back to its start."""
    v = shape['v']; i, o = (shape.get(k) or [[0, 0]]*len(v) for k in 'io'); out = []; closed = shape.get('c')
    for k in range(len(v) if closed else len(v)-1):
        q = (k+1) % len(v); a, d = v[k], v[q]; b, c = [x+y for x, y in zip(a, o[k])], [x+y for x, y in zip(d, i[q])]
        steps = n if any(o[k]) or any(i[q]) else 1
        for m in range(steps):
            u = m/steps; out.append([(1-u)**3*A+3*u*(1-u)**2*B+3*u*u*(1-u)*C+u**3*D for A, B, C, D in zip(a, b, c, d)])
    return out if closed else out+[v[-1]]
def closing(s):
    """A closed shape as an open line that ends where it starts, for its stroke."""
    def open_(p):
        if not p.get('c'): return p
        return p | {'c': False} | {k: p[k]+p[k][:1] for k in 'vio' if k in p}
    k = s['ks']
    return s | {'ks': k | {'k': [q | {'s': [open_(q['s'][0])]} for q in k['k']] if k['a'] else open_(k['k'])}}
def wound(s):
    """A shape that turns the one way, at every image."""
    k = s['ks']; paths = [q['s'][0] for q in k['k']] if k['a'] else [k['k']]
    if signed(paths[0]['v']) >= 0: return s
    back = [{'c': True, 'v': p['v'][::-1], 'i': p['o'][::-1], 'o': p['i'][::-1]} for p in paths]
    return s | {'ks': k | {'k': [q | {'s': [b]} for q, b in zip(k['k'], back)] if k['a'] else back[0]}}
def grows(p, q):
    """The transform that grows p into q, when q is p larger, smaller or elsewhere. No q: p about nought, 16 from its middle."""
    middle = lambda r: [sum(v)/len(v) for v in zip(*r)]; far = lambda r, c: max(math.hypot(x-c[0], y-c[1]) for x, y in r)
    c = middle(p); d = middle(q) if q else (0, 0); s = (far(q, d) if q else 16)/far(p, c); m = [s, 0, 0, s, d[0]-s*c[0], d[1]-s*c[1]]
    return m if not q or all(math.hypot(x-X, y-Y) < .02 for (x, y), (X, Y) in zip(moved(m, p), q)) else None
def signed(p): return sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(p, p[1:]+p[:1]))/2


HALF = [-1, 0, 0, -1, 64, 64]                # a half turn of the grid


class Icon:
    eps = .04                                # what a moving piece's path may be off by, of 64
    def __init__(self): self.paths, self.tracks, self.series = [], [], []
    def once(self, pile, v):
        if v not in pile: pile.append(v)
        return pile.index(v)
    def path(self, p):
        return self.once(self.paths, [round(v, 3) for q in lighter(p) for v in q])
    def moving(self, all_, closed):
        """A piece's path at each image, and whether what is kept is its half turn (the repost's two arrows are one)."""
        rows = [[round(v, 2) for q in lighter(p, self.eps, closed) for v in q] for p in all_]
        turned = [[round(64-v, 2) for v in row] for row in rows]
        half = all(t in self.paths for t in turned)
        ids = [self.once(self.paths, row) for row in (turned if half else rows)]
        return (ids[0] if len(set(ids)) == 1 else -1-self.once(self.series, ids)), half
    def track(self, f, frames):
        all_ = [[round(v, 5) if i < 4 else round(v, 4) for i, v in enumerate(f(t))] for t in range(frames+1)]
        return self.once(self.tracks, all_[0] if all(m == all_[0] for m in all_) else [v for m in all_ for v in m])

    def motion(self, j, tones):
        n = j['op']; assets = {a['id']: a['layers'] for a in j['assets']}; self.box = [99, 99, -99, -99]; layers = []; zone = None
        for l in j['layers']:
            if 'parent' in l: l['above'] = next(m for m in j['layers'] if m['ind'] == l['parent'])
            if l.get('td'): zone = l; continue
            under = None
            if 'tt' in l: under, zone = (zone, l['tt'] == 1), None
            tone = 1 if l['nm'] == 'actif' else 0
            if l['ty'] == 0:
                for k in ('o', 'r', 'p', 'a', 's'): assert not l['ks'][k]['a']
                inner = [o for m in assets[l['refId']] for o in self.layer(m, tone, n, under)]
            else: inner = self.layer(l, tone, n, under)
            layers += inner
        return {'frames': n, 'reach': [round(v, 3) for v in self.box], 'layers': layers[::-1]}       # Lottie's first layer is on top

    def stands(self, l, group=None):
        """Where a layer, or one of its groups, is at each image: in its layer, and that in the layer it hangs from."""
        assert 'parent' not in l or 'parent' not in l['above']
        parts = [k for k in (group and group['it'][-1], l['ks'], 'above' in l and l['above']['ks']) if k]
        def f(t):
            m = shift(0, 0)
            for k in parts: m = then(m, stand(k, t))
            return m
        return f

    def layer(self, l, tone, n, under):
        assert l['ty'] == 4 and l['st'] == 0 and at(l['ks']['o'], 0) == 100
        until = n+1 if l['op'] == n else min(l['op'], n+1)                 # the last image is the still icon
        zone = None; cuts = []
        if under:
            z, inside = under; zone = []
            for g in z['shapes']:
                if any(i['ty'] == 'st' for i in g['it']):
                    assert not inside; cuts.append(self.group(g, self.stands(z, g), n, {'from': 0, 'until': 0})['line']); continue
                for i in (i for i in g['it'] if i['ty'] == 'sh'):
                    if len(z['shapes']) > 1: i = wound(i)                  # one winding, so overlapping zones add up
                    _, known, slid, *first = self.points(i, n, True); f = self.stands(z, g)
                    zone.append([known, self.track(lambda t: then(then(first[0], slid(t)) if first else slid(t), f(t)), n)])
        out = []
        for g in l['shapes']:                                              # a group seen only at times is drawn as many times
            seen = [max(l['ip'], 0) <= t < until and number(at(g['it'][-1]['o'], t)) > 50 for t in range(n+1)]
            for t in range(n+1):
                if seen[t] and (t == 0 or not seen[t-1]):
                    end = next((u for u in range(t, n+1) if not seen[u]), n+1)
                    o = self.group(g, self.stands(l, g), n, {'tone': tone, 'from': t, 'until': end})
                    if cuts: o['cuts'] = cuts
                    if zone: o['inside'] = inside; o['zone'] = zone
                    out.append(o)
        return out

    def points(self, s, n, closed):
        """A shape's points at each image, and as a path. A slide (the Messages fold) or a disc that grows (the QR code)
        stays one path: the third value says where it is, and a fourth what stands the path kept on the first image's."""
        k = s['ks']
        if not k['a']:
            p = [(x/E, y/E) for x, y in flat(k['k'])]
            return [p]*(n+1), (self.path(p) if closed else self.moving([p], closed)[0]), lambda t: shift(0, 0)
        mix = lambda a, b, u: [{'v': [[x+(X-x)*u, y+(Y-y)*u] for (x, y), (X, Y) in zip(a[0]['v'], b[0]['v'])]}]
        k = k | {'k': [q | {'s': [{'v': flat(q['s'][0])}]} for q in k['k']]}
        all_ = [[(x/E, y/E) for x, y in at(k, t, mix)[0]['v']] for t in range(n+1)]
        slide = lambda q: (q[0][0]-all_[0][0][0], q[0][1]-all_[0][0][1])
        if all(math.hypot(x-a-dx, y-b-dy) < .01 for q in all_ for dx, dy in [slide(q)] for (x, y), (a, b) in zip(q, all_[0])):
            return [all_[0]]*(n+1), (self.path(all_[0]) if closed else self.moving(all_[:1], closed)[0]), lambda t: shift(*slide(all_[t]))
        grown = [grows(all_[0], q) for q in all_]
        if closed and all(grown):                                          # kept about its middle, so discs share one path
            m = grows(all_[0], None)
            return [all_[0]]*(n+1), self.path(moved(m, all_[0])), lambda t: grown[t], [1/m[0], 0, 0, 1/m[0], -m[4]/m[0], -m[5]/m[0]]
        known, half = self.moving(all_, closed)
        return (all_, known, lambda t: shift(0, 0)) + ((HALF,) if half else ())

    def group(self, g, stands, n, out):
        it = g['it']; stroke = next((i for i in it if i['ty'] == 'st'), None); trim = next((i for i in it if i['ty'] == 'tm'), None)
        shapes = [i for i in it if i['ty'] == 'sh']
        def piece(s, closed, grow=0):
            all_, known, slid, *first = self.points(s, n, closed)
            f = lambda t: then(slid(t), stands(t))
            self.reach(all_, f, out, grow)
            if first: return [known, self.track(lambda t: then(first[0], f(t)), n)]
            return [known, self.track(f, n)]
        if not stroke:
            assert not trim; out['fill'] = [piece(s, True) for s in shapes]; return out
        (s,) = shapes; s = closing(s); w = number(at(stroke['w'], 0))/E; p, t = piece(s, False, w/2)
        out['line'] = {'path': p, 'track': t, 'width': round(w, 4)}
        ends = [[round(number(at(trim[k], t))/100, 4) for t in range(n+1)] for k in 'se'] if trim else [[0]*(n+1), [1]*(n+1)]
        since, until = ([m(v) for v in zip(*ends)] for m in (min, max))
        out['line']['until'] = [1] if set(until) == {1} else until
        if set(since) != {0}: out['line']['since'] = since
        return out

    def reach(self, all_, f, out, grow=0):
        for t in range(out['from'], out['until']):
            for x, y in moved(f(t), all_[t]):
                b = self.box; b[0] = min(b[0], x-grow); b[1] = min(b[1], y-grow); b[2] = max(b[2], x+grow); b[3] = max(b[3], y+grow)


os.makedirs(OUT, exist_ok=True); total = 0
for name, files in ICONES.items():
    icon = Icon()
    motions = {m: icon.motion(json.load(open(f'{LIB}/animations/{f}.json')), None) for m, f in files.items()}
    out = {'motions': motions, 'paths': icon.paths, 'tracks': icon.tracks} | ({'series': icon.series} if icon.series else {})
    for m, ends in REST.get(name, {}).items():
        n = motions[m]['frames']
        for l in motions[m]['layers']: l['from'] = max(l['from'], 1); l['until'] = min(l['until'], n)
        for t, (symbol, tone) in zip((0, n), ends):
            (polygons,) = json.load(open(f'{GRID}/{symbol}.json'))['layers']
            rest = [[icon.path(p), icon.track(lambda t: shift(0, 0), n)] for p in polygons]
            motions[m]['layers'].append({'tone': tone, 'from': t, 'until': t+1, 'fill': rest})
    if name == 'messages':
        cut, dot = json.load(open(f'{GRID}/core.tab.message.badge.cut.json'))['layers']
        out['badge'] = {'cut': [icon.path(p) for p in cut], 'dot': [icon.path(p) for p in dot], 'clear': clearance(cut, dot)}
    text = json.dumps(out, separators=(',', ':'), sort_keys=True).replace('.0,', ',').replace('.0]', ']')
    open(f'{OUT}/{name}.json', 'w').write(text); total += len(text)
    print(name, len(text), 'bytes', {m: v['frames'] for m, v in motions.items()}, [v['reach'] for v in motions.values()])
print('total', total, 'bytes')
