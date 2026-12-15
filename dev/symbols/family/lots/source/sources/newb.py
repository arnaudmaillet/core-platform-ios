import math,numpy as np,sys,subprocess
sys.path.insert(0,'.')
from vlib import rpoly,f,H
from fisheye import parse
from blib import bulged
K='stroke="#000" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
def sample(d,step=0.1):
    pts=[]
    for sub in parse(d):
        for c in sub:
            c=[np.array(p,float) for p in c]; L=sum(np.linalg.norm(c[i+1]-c[i]) for i in range(3)); n=max(4,int(L/step))
            t=np.linspace(0,1,n,endpoint=False)[:,None]; pts.append((1-t)**3*c[0]+3*(1-t)**2*t*c[1]+3*(1-t)*t**2*c[2]+t**3*c[3])
    return np.vstack(pts)
def poly(P): return "M"+"L".join(f"{f(p[0])} {f(p[1])}" for p in P[::3])+f"L{f(P[-1][0])} {f(P[-1][1])}"
def pencil(T,E,w):
    T,E=np.array(T,float),np.array(E,float); u=(E-T)/np.linalg.norm(E-T); n=np.array([-u[1],u[0]])
    return rpoly([T,T+u*9+n*w,E+n*w,E-n*w,T+u*9-n*w],[1.2,2,3.5,3.5,2])
def make(frame_d,pen_d,gap=3):
    F=sample(frame_d); Pp=sample(pen_d)
    dist=np.min(np.linalg.norm(F[:,None,:]-Pp[None,::2,:],axis=2),axis=1)
    keep=dist>=gap+5
    i0=np.where(~keep)[0][0]; F=np.roll(F,-i0,0); keep=np.roll(keep,-i0)
    idx=np.where(keep)[0]; run=F[idx[0]:idx[-1]+1]
    fr=poly(run)
    c=H+f'<path fill="none" {K} d="{fr}"/><path fill="none" {K} d="{pen_d}"/></svg>'
    p=H+f'<path fill="none" {K} d="{fr}"/><path fill="#000" {K} d="{pen_d}"/></svg>'
    return c,p
def trim(svg):
    open('_t.svg','w').write(svg); subprocess.run(['rsvg-convert','-w','640','-h','640','_t.svg','-o','_t.png'],check=True)
    o=subprocess.run(['magick','_t.png','-alpha','extract','-trim','-format','%w %h %X %Y','info:'],capture_output=True,text=True,timeout=30).stdout.split()
    return [float(v.lstrip('+'))/10 for v in o]
SQ=[(10.5,16.5),(47.5,16.5),(47.5,53.5),(10.5,53.5)]
V={
 'b1':make(rpoly(SQ,[11]*4),pencil((25,39),(48.5,15.5),6)),
 'b2':make(bulged(SQ,[10]*4,0.06),pencil((25,39),(48.5,15.5),6)),
 'b3':make(bulged(SQ,[10]*4,0.06),pencil((22.5,41.5),(48.5,15.5),6.5)),
}
for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p); print(n,trim(p))
