import math,numpy as np,sys
sys.path.insert(0,'.')
from pin2 import autofit,f,H
def cubic(p0,p1,p2,p3,n=60):
    t=np.linspace(0,1,n)[:,None]; p0,p1,p2,p3=map(np.array,(p0,p1,p2,p3))
    P=(1-t)**3*p0+3*(1-t)**2*t*p1+3*(1-t)*t**2*p2+t**3*p3
    D=3*(1-t)**2*(p1-p0)+6*(1-t)*t*(p2-p1)+3*t**2*(p3-p2); return P,D
def ellip(cx,cy,rx,ry,a0,a1,n=120):
    a=np.linspace(a0,a1,n); P=np.c_[cx+rx*np.cos(a),cy+ry*np.sin(a)]
    D=np.c_[-rx*np.sin(a),ry*np.cos(a)]*np.sign(a1-a0); return P,D
def offs(P,D,h):  # decalage a gauche du sens de parcours (y vers le bas) => +h vers l'exterieur pour un parcours horaire
    N=np.c_[D[:,1],-D[:,0]]; N/=np.linalg.norm(N,axis=1)[:,None]; return P+N*h
def fillet(A,B,r):
    """A finit pres du coin, B commence pres du coin ; raccord par un arc de rayon r"""
    dA=A[-1]-A[-2]; dA/=np.linalg.norm(dA); dB=B[1]-B[0]; dB/=np.linalg.norm(dB)
    # intersection des tangentes
    M=np.array([dA,-dB]).T; ts=np.linalg.solve(M,B[0]-A[-1]); X=A[-1]+dA*ts[0]
    th=math.acos(np.clip(-dA@dB,-1,1)); d=r/math.tan(th/2)
    TA=X-dA*d; TB=X+dB*d
    A2=A[((A-TA)@dA)<0]; B2=B[((B-TB)@dB)>0]
    bis=(dB-dA); bis/=np.linalg.norm(bis); C=X+bis*r/math.sin(th/2)
    a0=math.atan2(*(TA-C)[::-1]); a1=math.atan2(*(TB-C)[::-1])
    da=(a1-a0+math.pi)%(2*math.pi)-math.pi
    arc=np.c_[C[0]+r*np.cos(a0+np.linspace(0,1,12)*da),C[1]+r*np.sin(a0+np.linspace(0,1,12)*da)]
    return A2,arc,B2
def pts(P): return "M"+"L".join(f"{f(x)} {f(y)}" for x,y in P)+"Z"
# ligne mediane locale (C1) : coin bas K, flanc cubique, dome elliptique, bord bombe
rx,ry,rim,bul=15,13.5,20.6,1.4
K=np.array([-rim,14.2]); dK=np.array([1.6,-3.3])/np.linalg.norm([1.6,-3.3])
def pieces():
    L,Ld=cubic(K,K+dK*5.3,(-rx,4),(-rx,-4))
    Dm,Dd=ellip(0,-4,rx,ry,math.pi,2*math.pi)
    R_,Rd_=cubic((rx,-4),(rx,4),(-K[0]-dK[0]*5.3,K[1]+dK[1]*5.3),(-K[0],K[1]))
    Rr=(rim*rim+bul*bul)/(2*bul); cy=14.2+bul-Rr; a=math.asin(rim/Rr)
    Ri,Rid=ellip(0,cy,Rr,Rr,math.pi/2-a,math.pi/2+a)   # de droite a gauche par le bas
    return [(L,Ld),(Dm,Dd),(R_,Rd_),(Ri,Rid)]
def edge(h,rc):
    (L,Ld),(Dm,Dd),(Rs,Rsd),(Ri,Rid)=pieces()
    L=offs(L,Ld,h); Dm=offs(Dm,Dd,h); Rs=offs(Rs,Rsd,h); Ri=offs(Ri,Rid,h)
    top=np.vstack([L,Dm[1:],Rs[1:]])
    a1,arcR,b1=fillet(top,Ri,rc)          # coin bas droit
    a2,arcL,b2=fillet(b1,a1,rc)           # coin bas gauche (bord -> flanc gauche)
    return np.vstack([b2,arcR[::-1]*0+arcR if False else arcR, b1[:0]]) if False else np.vstack([a2[:0],b2,arcR,b1[:0]]) , (a1,arcR,b1,a2,arcL,b2)
def outline(h,rc):
    _,(a1,arcR,b1,a2,arcL,b2)=edge(h,rc)
    # parcours : flanc gauche..dome..flanc droit (b2), coin droit, bord (a2), coin gauche
    return np.vstack([b2,arcR,a2,arcL])
def build_factory(r_out,r_in,clap_r,gap):
    def build(s,t):
        h=2.5/s; T=lambda P:P*s+np.array(t)
        out=T(outline(-h,r_out/s)); inn=T(outline(h,r_in/s))
        yc=14.2+bul+h+gap/s; cr=clap_r/s
        c0=np.array([-cr,yc])*s+t; c1=np.array([cr,yc])*s+t
        clap=f'<path d="M{f(c0[0])} {f(c0[1])}A{f(clap_r)} {f(clap_r)} 0 0 0 {f(c1[0])} {f(c1[1])}Z" fill="#000" stroke="#000" stroke-width="1.5" stroke-linejoin="round"/>'
        return (H+f'<path d="{pts(out)}{pts(inn)}" fill="#000" fill-rule="evenodd"/>'+clap+'</svg>',
                H+f'<path d="{pts(out)}" fill="#000"/>'+clap+'</svg>')
    return build
if __name__=="__main__":
    V={'d1':autofit(build_factory(4,3,3.5,3)),
       'd2':autofit(build_factory(4,3.5,4.5,3))}
    for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p)
