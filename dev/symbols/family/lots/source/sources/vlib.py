import math,numpy as np
H='<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
S='stroke="#000" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
def f(v): return f"{v:.2f}".rstrip('0').rstrip('.')
def rpoly(P,R,closed=True):
    """polygone a coins arrondis ; R : rayon par sommet (0 = vif)"""
    P=[np.array(p,float) for p in P]; n=len(P); pts=[]
    for i in range(n):
        if not closed and (i==0 or i==n-1): pts.append(('pt',P[i])); continue
        A,Pp,B=P[i-1],P[i],P[(i+1)%n]; u=(A-Pp)/np.linalg.norm(A-Pp); v=(B-Pp)/np.linalg.norm(B-Pp)
        th=math.acos(max(-1,min(1,u@v))); r=R[i] if isinstance(R,(list,tuple)) else R
        if r<=0: pts.append(('pt',Pp)); continue
        t=r/math.tan(th/2); a=Pp+u*t; b=Pp+v*t
        d1=Pp-A; d2=B-Pp; cr=d1[0]*d2[1]-d1[1]*d2[0]
        pts.append(('arc',a,b,r,1 if cr>0 else 0))
    d=""
    for k,p in enumerate(pts):
        if p[0]=='pt': d+=("M" if k==0 else "L")+f"{f(p[1][0])} {f(p[1][1])}"
        else:
            d+=("M" if k==0 else "L")+f"{f(p[1][0])} {f(p[1][1])}"+f"A{f(p[3])} {f(p[3])} 0 0 {p[4]} {f(p[2][0])} {f(p[2][1])}"
    return d+("Z" if closed else "")
def svg2(contour,plein): return H+contour+'</svg>', H+plein+'</svg>'
def masked(fillshape,holes): return ('<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">'+fillshape+holes+
                                     '</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>')
