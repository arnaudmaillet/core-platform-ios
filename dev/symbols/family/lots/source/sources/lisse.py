# Arrondi des raccords par morphologie (raster fin) puis retour en tracé vectoriel.
#   fermeture (rc) : arrondit les coins rentrants (jonctions de traits, encoches)
#   ouverture (ro) : arrondit les coins saillants (découpes qui rencontrent un bord)
# Rendu par rsvg-convert, lecture par magick, calculs numpy (FFT), contour par marching squares.
import numpy as np, subprocess, os, tempfile
S = 20                      # pixels par unité (64 u -> 1280 px)
N = 64 * S
H = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'

def raster(body):
    d = tempfile.mkdtemp()
    sv, pn, rw = (os.path.join(d, x) for x in ('a.svg', 'a.png', 'a.raw'))
    open(sv, 'w').write(H + body + '</svg>')
    subprocess.run(['rsvg-convert', '-w', str(N), '-h', str(N), '-b', 'white', sv, '-o', pn], check=True)
    subprocess.run(['magick', pn, '-colorspace', 'gray', '-depth', '8', 'gray:' + rw], check=True, timeout=60)
    a = np.fromfile(rw, np.uint8).reshape(N, N)
    for x in (sv, pn, rw): os.remove(x)
    os.rmdir(d)
    return 1 - a / 255.0

def _disk(r):
    R = int(np.ceil(r * S)) + 1
    y, x = np.mgrid[-R:R + 1, -R:R + 1]
    k = np.clip(r * S + 0.5 - np.hypot(x, y), 0, 1)
    K = np.zeros((N, N)); K[:2*R+1, :2*R+1] = k
    return np.fft.rfft2(np.roll(K, (-R, -R), (0, 1)))

def _conv(a, Kf): return np.fft.irfft2(np.fft.rfft2(a) * Kf, s=(N, N))
def dilate(A, r): return _conv(A.astype(float), _disk(r)) > 0.5
def erode(A, r): return _conv((~A).astype(float), _disk(r)) < 0.5

def morpho(A, rc=0.0, ro=0.0):
    if rc > 0: A = erode(dilate(A, rc), rc)
    if ro > 0: A = dilate(erode(A, ro), ro)
    return A

def lisse(body, rc=0.0, ro=0.0):
    return trace(morpho(raster(body) > 0.5, rc, ro))

def bande(body, rc=0.0, ro=0.0, ep=5.0):
    """contour d'épaisseur uniforme : la forme pleine (arrondie) moins son érosion de ep"""
    A = morpho(raster(body) > 0.5, rc, ro)
    return trace(A & ~erode(A, ep))

def trait(body, ro=0.0, ep=5.0, rc=0.0, extra=''):
    """forme = ligne médiane (encoches vives conservées). Contour : trait d'épaisseur ep centré sur elle
    (à une encoche vive, le bord extérieur reste en V et le bord intérieur s'arrondit de ep/2 seulement).
    Plein : la forme élargie de ep/2. Renvoie (contour, plein)."""
    A = morpho(raster(body) > 0.5, rc, ro)
    ext = dilate(A, ep / 2)
    c, p = ext & ~erode(A, ep / 2), ext
    if extra:   # traits ajoutés tels quels (poignée, ondes…), raccords adoucis
        X = raster(extra) > 0.5
        c = c | (X & ~erode(A, ep / 2))      # en contour, le trait ajouté s'arrête au bord intérieur
        c, p = morpho(c, 0.6), morpho(p | X, 0.6)
    return trace(c), trace(p)

def trace(A):
    # léger flou pour un contour sous-pixel
    y, x = np.mgrid[-3:4, -3:4]; g = np.exp(-(x*x + y*y) / (2 * 0.8**2)); g /= g.sum()
    K = np.zeros((N, N)); K[:7, :7] = g
    f = np.fft.irfft2(np.fft.rfft2(A.astype(float)) * np.fft.rfft2(np.roll(K, (-3, -3), (0, 1))), s=(N, N))
    return contour_path(f, 0.5)

def _loops(f, t):
    a = f > t
    idx = lambda i, j: (a[i:i+N-1, j:j+N-1] if True else None)
    c = (a[:-1, :-1] * 1) | (a[:-1, 1:] * 2) | (a[1:, 1:] * 4) | (a[1:, :-1] * 8)
    # arêtes : 0 haut (i,j)-(i,j+1), 1 droite (i,j+1)-(i+1,j+1), 2 bas (i+1,j)-(i+1,j+1), 3 gauche (i,j)-(i+1,j)
    T = {1: [(3, 0)], 2: [(0, 1)], 3: [(3, 1)], 4: [(1, 2)], 6: [(0, 2)], 7: [(3, 2)], 8: [(2, 3)],
         9: [(2, 0)], 11: [(2, 1)], 12: [(1, 3)], 13: [(1, 0)], 14: [(0, 3)]}
    def key(i, j, e):
        if e == 0: return ('h', i, j)
        if e == 2: return ('h', i + 1, j)
        if e == 3: return ('v', i, j)
        return ('v', i, j + 1)
    nxt = {}
    ii, jj = np.nonzero((c != 0) & (c != 15))
    for i, j in zip(ii.tolist(), jj.tolist()):
        k = int(c[i, j])
        if k in (5, 10):
            m = (f[i, j] + f[i, j+1] + f[i+1, j] + f[i+1, j+1]) / 4 > t
            segs = {5: [(3, 2), (1, 0)] if m else [(3, 0), (1, 2)], 10: [(0, 1), (2, 3)] if m else [(0, 3), (2, 1)]}[k]
            # orientation : l'encre reste toujours du même côté
        else:
            segs = T[k]
        for e0, e1 in segs:
            nxt[key(i, j, e0)] = key(i, j, e1)
    def pos(kk):
        o, i, j = kk
        if o == 'h': v0, v1, p0, p1 = f[i, j], f[i, j+1], (j, i), (j + 1, i)
        else: v0, v1, p0, p1 = f[i, j], f[i+1, j], (j, i), (j, i + 1)
        s = (t - v0) / (v1 - v0)
        return ((p0[0] + s*(p1[0]-p0[0]) + 0.5) / S, (p0[1] + s*(p1[1]-p0[1]) + 0.5) / S)
    loops = []; seen = set()
    for k0 in nxt:
        if k0 in seen: continue
        lp = []; k = k0
        while k not in seen:
            seen.add(k); lp.append(pos(k)); k = nxt[k]
        loops.append(np.array(lp))
    return loops

def _rdp(P, eps):
    if len(P) < 3: return P
    a, b = P[0], P[-1]; v = b - a; L = np.hypot(*v)
    d = np.abs(np.cross(v, P - a)) / L if L > 0 else np.hypot(*(P - a).T)
    i = int(np.argmax(d))
    if d[i] > eps: return np.vstack([_rdp(P[:i+1], eps)[:-1], _rdp(P[i:], eps)])
    return np.array([a, b])

def contour_path(f, t, eps=0.02):
    out = ''
    for L in _loops(f, t):
        if len(L) < 8: continue
        far = int(np.argmax(np.hypot(*(L - L[0]).T)))
        Q = np.vstack([_rdp(np.vstack([L[:far+1]]), eps)[:-1], _rdp(np.vstack([L[far:], L[:1]]), eps)[:-1]])
        out += 'M' + 'L'.join('%s %s' % (('%.2f' % x).rstrip('0').rstrip('.'), ('%.2f' % y).rstrip('0').rstrip('.')) for x, y in Q) + 'Z'
    return '<path fill="#000" fill-rule="evenodd" d="%s"/>' % out

def bbox(body):
    A = raster(body) > 0.5
    ys, xs = np.nonzero(A)
    return xs.min() / S, ys.min() / S, (xs.max() + 1) / S, (ys.max() + 1) / S
