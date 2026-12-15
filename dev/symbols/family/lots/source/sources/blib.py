import math,numpy as np
from vlib import f
from tail2 import circ_inter
def P_(p): return f"{f(p[0])} {f(p[1])}"
def bulged(V,R,alpha):
    V=[np.array(v,float) for v in V]; n=len(V)
    area=sum(V[i][0]*V[(i+1)%n][1]-V[(i+1)%n][0]*V[i][1] for i in range(n))/2  # >0 : sens horaire a l'ecran (y vers le bas)
    E=[]
    for i in range(n):
        a,b=V[i],V[(i+1)%n]; L_=np.linalg.norm(b-a); d=(b-a)/L_
        nout=np.array([d[1],-d[0]]) if area>0 else np.array([-d[1],d[0]])
        s=alpha*L_; Rr=(L_*L_/4+s*s)/(2*s); C=(a+b)/2-nout*(Rr-s); E.append((C,Rr))
    pts=[]
    for i in range(n):
        A,Pp,B=V[i-1],V[i],V[(i+1)%n]; d1=Pp-A; d2=B-Pp; cr=d1[0]*d2[1]-d1[1]*d2[0]
        convex=(cr>0)==(area>0); r=R[i]
        (Ci,Ri),(Cj,Rj)=E[i-1],E[i]
        if convex: F=circ_inter(Ci,Ri-r,Cj,Rj-r,lambda q:-np.linalg.norm(q-Pp))
        else: F=circ_inter(Ci,Ri+r,Cj,Rj+r,lambda q:-np.linalg.norm(q-Pp))
        t1=Ci+Ri*(F-Ci)/np.linalg.norm(F-Ci); t2=Cj+Rj*(F-Cj)/np.linalg.norm(F-Cj)
        pts.append((t1,t2,r,convex))
    sw=1 if area>0 else 0
    d=f"M{P_(pts[0][1])}"
    for k in range(1,n+1):
        i=k%n; t1,t2,r,cv=pts[i]; Ci,Ri=E[i-1]
        d+=f"A{f(Ri)} {f(Ri)} 0 0 {sw} {P_(t1)}A{f(r)} {f(r)} 0 0 {sw if cv else 1-sw} {P_(t2)}"
    return d+"Z"
