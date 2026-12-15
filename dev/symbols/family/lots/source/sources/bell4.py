import math,numpy as np,sys
sys.path.insert(0,'.')
from bell3 import cubic,ellip,pts,K,dK,rx,ry,rim,bul,autofit,f,H
dK=np.array([1.2,-1.7])/np.linalg.norm([1.2,-1.7]); HL=4.2; C2Y=6.5
def unitN(D):
    N=np.c_[D[:,1],-D[:,0]]; return N/np.linalg.norm(N,axis=1)[:,None]
def pieces(n=300):
    L,Ld=cubic(K,K+dK*HL,(-rx,C2Y),(-rx,-4),n)
    Dm,Dd=ellip(0,-4,rx,ry,math.pi,2*math.pi,2*n)
    R_,Rd_=cubic((rx,-4),(rx,C2Y),(-K[0]-dK[0]*HL,K[1]+dK[1]*HL),(-K[0],K[1]),n)
    Rr=(rim*rim+bul*bul)/(2*bul); cy=14.2+bul-Rr; a=math.asin(rim/Rr)
    Ri,Rid=ellip(0,cy,Rr,Rr,math.pi/2-a,math.pi/2+a,2*n)
    T=np.vstack([L,Dm[1:],R_[1:]]); TN=np.vstack([unitN(Ld),unitN(Dd)[1:],unitN(Rd_)[1:]])
    return (T,TN),(Ri,unitN(Rid))
def inter(A,B):
    """premiere intersection entre polylignes A et B -> (ia,u,ib,v,X)"""
    for i in range(len(A)-1):
        p,r=A[i],A[i+1]-A[i]
        q=B[:-1]; s=B[1:]-B[:-1]
        den=r[0]*s[:,1]-r[1]*s[:,0]; ok=np.abs(den)>1e-12
        qp=q-p
        u=np.where(ok,(qp[:,0]*s[:,1]-qp[:,1]*s[:,0])/np.where(ok,den,1),-1)
        v=np.where(ok,(qp[:,0]*r[1]-qp[:,1]*r[0])/np.where(ok,den,1),-1)
        hit=np.where(ok&(u>=0)&(u<=1)&(v>=0)&(v<=1))[0]
        if len(hit): j=hit[0]; return i,u[j],j,v[j],p+r*u[j]
    raise ValueError("pas d'intersection")
def at(P,N,h,i,u): return (P[i]+N[i]*h)*(1-u)+(P[i+1]+N[i+1]*h)*u
def arc(C,P0,P1,r,n=16):
    a0=math.atan2(P0[1]-C[1],P0[0]-C[0]); a1=math.atan2(P1[1]-C[1],P1[0]-C[0])
    da=(a1-a0+math.pi)%(2*math.pi)-math.pi; a=a0+np.linspace(0,1,n)*da
    return np.c_[C[0]+r*np.cos(a),C[1]+r*np.sin(a)]
def edge(h,r):
    (T,TN),(Ri,RN)=pieces(); m=len(T)//4; k=len(Ri)//4
    # coin droit : fin de T / debut du bord
    i,u,j,v,C=inter(T[-m:]+TN[-m:]*(h-r),Ri[:k]+RN[:k]*(h-r)); i+=len(T)-m
    tR_a=at(T,TN,h,i,u); tR_b=at(Ri,RN,h,j,v); iR,jR=i,j
    # coin gauche : fin du bord / debut de T
    i2,u2,j2,v2,C2=inter(Ri[-k:]+RN[-k:]*(h-r),T[:m]+TN[:m]*(h-r)); i2+=len(Ri)-k
    tL_a=at(Ri,RN,h,i2,u2); tL_b=at(T,TN,h,j2,v2)
    Toff=T+TN*h; Roff=Ri+RN*h
    return np.vstack([tL_b,Toff[j2+1:iR+1],tR_a,arc(C,tR_a,tR_b,r)[1:-1],tR_b,Roff[jR+1:i2+1],tL_a,arc(C2,tL_a,tL_b,r)[1:-1]])
def simplify(P,step=0.25):
    out=[P[0]]
    for p in P[1:]:
        if np.linalg.norm(p-out[-1])>=step: out.append(p)
    return np.array(out)
def factory(r_out,r_in,clap_r,gap):
    def build(s,t):
        h=2.5/s; T_=lambda P:simplify(P*s+np.array(t))
        out=T_(edge(h,r_out/s)); inn=T_(edge(-h,r_in/s))
        yc=14.2+bul+h+gap/s
        c0=np.array([-clap_r/s,yc])*s+t; c1=np.array([clap_r/s,yc])*s+t
        clap=f'<path d="M{f(c0[0])} {f(c0[1])}A{f(clap_r)} {f(clap_r)} 0 0 0 {f(c1[0])} {f(c1[1])}Z" fill="#000" stroke="#000" stroke-width="1.5" stroke-linejoin="round"/>'
        return (H+f'<path d="{pts(out)}{pts(inn)}" fill="#000" fill-rule="evenodd"/>'+clap+'</svg>',
                H+f'<path d="{pts(out)}" fill="#000"/>'+clap+'</svg>')
    return build
V={'d1':autofit(factory(4,3,3.5,3)),'d2':autofit(factory(4,3.5,4.5,3))}
for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p)
