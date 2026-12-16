import numpy as np,math,os,sys
H='<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
def f(v): return f"{v:.2f}".rstrip('0').rstrip('.')
def circ(c,r,n):
    a=np.linspace(0,2*np.pi,n,endpoint=False); return np.c_[c[0]+r*np.cos(a),c[1]+r*np.sin(a)]
def hull(P):
    P=sorted(map(tuple,P))
    def half(pts):
        h=[]
        for p in pts:
            while len(h)>=2 and (h[-1][0]-h[-2][0])*(p[1]-h[-2][1])-(h[-1][1]-h[-2][1])*(p[0]-h[-2][0])<=0: h.pop()
            h.append(p)
        return h
    lo=half(P); up=half(P[::-1]); return np.array(lo[:-1]+up[:-1])
def shape(C0,R,Q,rq): rq=max(rq,0.01); return hull(np.vstack([circ(C0,R,900),circ(Q,rq,500)]))
def sell(C0,a,b,ex,d,n=4000):
    t=np.linspace(0,2*np.pi,n,endpoint=False); c,s_=np.cos(t),np.sin(t)
    P=np.c_[a*np.sign(c)*np.abs(c)**(2/ex),b*np.sign(s_)*np.abs(s_)**(2/ex)]
    T=np.roll(P,-1,0)-np.roll(P,1,0); N=np.c_[T[:,1],-T[:,0]]; N/=np.linalg.norm(N,axis=1)[:,None]
    if np.mean(np.sum(N*P,axis=1))<0: N=-N
    return P+N*d+np.array(C0)
def ell(C0,a,b,d,n=1200):
    t=np.linspace(0,2*np.pi,n,endpoint=False); N=np.c_[b*np.cos(t),a*np.sin(t)]; N/=np.linalg.norm(N,axis=1)[:,None]
    return np.c_[C0[0]+a*np.cos(t),C0[1]+b*np.sin(t)]+N*d
def inside(Hp,p):  # polygone convexe
    a=Hp; b=np.roll(Hp,-1,0); cr=(b[:,0]-a[:,0])*(p[:,None,1]-a[:,1])-(b[:,1]-a[:,1])*(p[:,None,0]-a[:,0])
    return np.all(cr>=0,axis=1)|np.all(cr<=0,axis=1)
def arc_in(Hp,F,rho,toward):
    A=circ(F,rho,1500); A=A[inside(Hp,A)]
    base=math.atan2(toward[1]-F[1],toward[0]-F[0])
    ang=(np.arctan2(A[:,1]-F[1],A[:,0]-F[0])-base+np.pi)%(2*np.pi)-np.pi
    return A[np.argsort(ang)]
def run(Hp,mask,start_out=True):
    """tourne pour que le polygone commence au debut du run voulu (hors disque si start_out)"""
    tgt=~mask if start_out else mask
    j=[i for i in range(len(mask)) if tgt[i] and not tgt[i-1]][0]
    return np.roll(Hp,-j,0),np.roll(mask,-j)
def minus_disk(Hp,F,rho,toward):
    m=np.linalg.norm(Hp-F,axis=1)<rho; Hp,m=run(Hp,m); keep=Hp[~m]   # run hors disque contigu (debut)
    A=arc_in(Hp,F,rho,toward)
    if np.linalg.norm(A[0]-keep[-1])>np.linalg.norm(A[-1]-keep[-1]): A=A[::-1]
    return np.vstack([keep,A])
def inter_disk(Hp,F,rho,toward):
    m=np.linalg.norm(Hp-F,axis=1)<rho
    if not m.any(): return None
    Hp,mm=run(Hp,m,False); ins=Hp[mm]
    A=arc_in(Hp,F,rho,toward)
    if len(A)<3: return None
    if np.linalg.norm(A[0]-ins[-1])>np.linalg.norm(A[-1]-ins[-1]): A=A[::-1]
    return np.vstack([ins,A])
def pts(P): return "M"+"L".join(f"{f(x)} {f(y)}" for x,y in P[::2])+"Z"
def build(p):
    C0=np.array(p['C0']); R=p['R']; dg=np.array([1,1])/math.sqrt(2)
    Q=C0+dg*p['dq']; rq=p['rq']; F=C0+dg*p['dF']; Rf=p['Rf']
    face=p['face']
    def shp(d):
        if 'se' in p: return hull(np.vstack([sell(C0,p['ab'][0],p['ab'][1],p['se'],d),circ(Q,max(rq+d,0.01),500)]))
        if 'ab' in p: return hull(np.vstack([ell(C0,p['ab'][0],p['ab'][1],d),circ(Q,rq+d,500)]))
        return shape(C0,R+d,Q,rq+d)
    # --- contour
    rc=p.get('rc',3)
    outer=shp(2.5)
    hole=minus_disk(shp(-2.5-rc),F,Rf+2.5+rc,C0)
    m=f'<path fill="#fff" d="{pts(outer)}"/><path fill="#000" stroke="#000" stroke-width="{f(2*rc)}" stroke-linejoin="round" d="{pts(hole)}"/>'
    if p.get('flap_open'):
        fh=inter_disk(shp(-2.5-rc),F,Rf-2.5-rc,C0)
        if fh is not None: m+=f'<path fill="#000" stroke="#000" stroke-width="{f(2*rc)}" stroke-linejoin="round" d="{pts(fh)}"/>'
    mk=''
    if p.get('mark')=='dot':
        fh0=inter_disk(shp(-2.5),F,Rf-2.5,C0)   # ouverture du rabat (bords reels)
        x,y=fh0[:,0],fh0[:,1]; cr=x*np.roll(y,-1)-np.roll(x,-1)*y; A=cr.sum()/2
        ctr=np.array([((x+np.roll(x,-1))*cr).sum()/(6*A),((y+np.roll(y,-1))*cr).sum()/(6*A)])
        mk=f'<circle cx="{f(ctr[0])}" cy="{f(ctr[1])}" r="{f(p["mr"])}" fill="#000"/>'
    elif p.get('mark')=='lens':
        e=p.get('mgap',3); rl=p.get('mrl',1.5)
        ln=inter_disk(shp(-2.5-e-rl),F,Rf-2.5-e-rl,C0)
        if ln is not None: mk=f'<path fill="#000" stroke="#000" stroke-width="{f(2*rl)}" stroke-linejoin="round" d="{pts(ln)}"/>'
    c=H+f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">{m}</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>'+face('#000')+mk+'</svg>'
    # --- plein
    rp=p.get('rp',2); g=p.get('gap',3.5)
    body=minus_disk(shp(2.5-rp),F,Rf+g/2+rp,C0); flap=inter_disk(shp(2.5-rp),F,Rf-g/2-rp,C0)
    sw=f'stroke="#fff" stroke-width="{f(2*rp)}" stroke-linejoin="round"'
    m=f'<path fill="#fff" {sw} d="{pts(body)}"/>'+(f'<path fill="#fff" {sw} d="{pts(flap)}"/>' if flap is not None else '')+face('#000')
    pl=H+f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">{m}</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/></svg>'
    return c,pl
def mkface(ex,ey,er,smile):
    (x0,y0),(x1,y1),sag=smile
    L=math.hypot(x1-x0,y1-y0); Rr=(L*L/4+sag*sag)/(2*sag)
    def face(col):
        return (f'<circle cx="{f(ex[0])}" cy="{f(ey)}" r="{f(er)}" fill="{col}"/><circle cx="{f(ex[1])}" cy="{f(ey)}" r="{f(er)}" fill="{col}"/>'
                f'<path fill="none" stroke="{col}" stroke-width="5" stroke-linecap="round" d="M{f(x0)} {f(y0)}A{f(Rr)} {f(Rr)} 0 0 0 {f(x1)} {f(y1)}"/>')
    return face
