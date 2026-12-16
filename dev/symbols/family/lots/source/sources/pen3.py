import numpy as np
from vlib import rpoly,f
K='stroke="#000" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
RC=[1.2,2,3.5,3.5,2]
def offpoly(P,d):
    P=[np.array(p) for p in P]; n=len(P)
    area=sum(P[i][0]*P[(i+1)%n][1]-P[(i+1)%n][0]*P[i][1] for i in range(n)); L=[]
    for i in range(n):
        a,b=P[i],P[(i+1)%n]; dd=(b-a)/np.linalg.norm(b-a)
        nn=np.array([dd[1],-dd[0]]) if area>0 else np.array([-dd[1],dd[0]]); L.append((a+nn*d,dd))
    Q=[]
    for i in range(n):
        (p1,d1),(p2,d2)=L[i-1],L[i]; t=np.linalg.solve(np.array([d1,-d2]).T,p2-p1); Q.append(p1+d1*t[0])
    return Q
def axis(a,b):
    u=(b-a)/np.linalg.norm(b-a); return u,np.array([-u[1],u[0]])
def solid(a,b,ww,s):
    """crayon plein actuel : polygone median + 2.5 tout autour"""
    u,n=axis(a,b); P=[a,a+u*9*s+n*ww,b+n*ww,b-n*ww,a+u*9*s-n*ww]
    return P,rpoly(offpoly(P,2.5),[r*s+2.5 for r in RC])
def contour(mode,a,b,s,r=2.5,gap=3.0):
    """renvoie (svg du crayon contour, polyligne mediane pour la decoupe du cadre)"""
    u,n=axis(a,b)
    if mode=='trait':                      # A : un seul trait arrondi
        a2=a+u*2.5
        return f'<path fill="none" {K} d="M{f(a2[0])} {f(a2[1])}L{f(b[0])} {f(b[1])}"/>',(a2,b)
    if mode=='rond':                       # B' : trait + mine ronde
        c=a+u*(r+0.5); a2=c+u*(r+gap+2.5)
        return (f'<path fill="none" {K} d="M{f(a2[0])} {f(a2[1])}L{f(b[0])} {f(b[1])}"/><circle cx="{f(c[0])}" cy="{f(c[1])}" r="{f(r)}" fill="#000"/>',(c,b))
    if mode=='pointe':                     # B : trait + mine separee
        Lt,gap=7.0,3.0; a2=a+u*(Lt+gap+2.5)
        tip=rpoly([a,a+u*Lt+n*3.1,a+u*Lt-n*3.1],[1.4,1.3,1.3])
        return (f'<path fill="none" {K} d="M{f(a2[0])} {f(a2[1])}L{f(b[0])} {f(b[1])}"/><path fill="#000" d="{tip}"/>',(a+u*3,b))
    if mode=='effile':                     # B : trait de 5 qui s'effile en pointe
        h=2.5; L=8.5*s; P=[a,a+u*L+n*h,b+n*h,b-n*h,a+u*L-n*h]
        d=rpoly(P,[1.0,4,2.45,2.45,4])
        return f'<path fill="#000" d="{d}"/>',(a+u*3,b)
    if mode=='fin':                        # C : crayon evide plus fin (murs 5, fente 3.5)
        ww=4.25*s; P=[a,a+u*9*s+n*ww,b+n*ww,b-n*ww,a+u*9*s-n*ww]
        out=rpoly(offpoly(P,2.5),[r*s+2.5 for r in RC]); s0=a+u*11*s; s1=b-u*4
        cut=f"M{f(s0[0])} {f(s0[1])}L{f(s1[0])} {f(s1[1])}"
        el=('<mask id="p" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">'+f'<path fill="#fff" d="{out}"/>'
            +f'<path fill="none" stroke="#000" stroke-width="3.5" stroke-linecap="round" d="{cut}"/></mask><rect width="64" height="64" fill="#000" mask="url(#p)"/>')
        return el,P
def plein_trait(a,b,W,r5=3.25,gap=3.0):
    """meme crayon que le contour 'rond', trait W au lieu de 5, mine agrandie dans la meme proportion"""
    u,n=axis(a,b); R=r5*W/5.0
    c=a+u*(R+0.5); a2=c+u*(R+gap+W/2); b2=b-u*(W-5)/2
    el=(f'<path fill="none" stroke="#000" stroke-width="{f(W)}" stroke-linecap="round" d="M{f(a2[0])} {f(a2[1])}L{f(b2[0])} {f(b2[1])}"/>'
        f'<circle cx="{f(c[0])}" cy="{f(c[1])}" r="{f(R)}" fill="#000"/>')
    return el,(c,b2),max(R,W/2)
