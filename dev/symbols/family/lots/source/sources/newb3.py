import math,numpy as np,sys
sys.path.insert(0,'.')
exec(open('newb.py').read().split("V={")[0].replace("def make(","def make_old("))
def pen_poly(T,E,w):
    T,E=np.array(T,float),np.array(E,float); u=(E-T)/np.linalg.norm(E-T); n=np.array([-u[1],u[0]])
    return [T,T+u*9+n*w,E+n*w,E-n*w,T+u*9-n*w]
RC=[1.2,2,3.5,3.5,2]
def offpoly(P,d):
    """decale chaque arete de d (d>0 vers l'exterieur) ; sommets = intersections"""
    P=[np.array(p) for p in P]; n=len(P)
    area=sum(P[i][0]*P[(i+1)%n][1]-P[(i+1)%n][0]*P[i][1] for i in range(n))
    L=[]
    for i in range(n):
        a,b=P[i],P[(i+1)%n]; dd=(b-a)/np.linalg.norm(b-a)
        nn=np.array([dd[1],-dd[0]]) if area>0 else np.array([-dd[1],dd[0]])
        L.append((a+nn*d,dd))
    Q=[]
    for i in range(n):
        (p1,d1),(p2,d2)=L[i-1],L[i]
        t=np.linalg.solve(np.array([d1,-d2]).T,p2-p1); Q.append(p1+d1*t[0])
    return Q
def make(frame_d,pen_center,pc,pp,gap=3,thr=5):
    F=sample(frame_d); Pp=sample(pen_center)
    dist=np.min(np.linalg.norm(F[:,None,:]-Pp[None,::2,:],axis=2),axis=1)
    keep=dist>=gap+thr
    i0=np.where(~keep)[0][0]; F=np.roll(F,-i0,0); keep=np.roll(keep,-i0)
    idx=np.where(keep)[0]; fr=poly(F[idx[0]:idx[-1]+1])
    return (H+f'<path fill="none" {K} d="{fr}"/>{pc}</svg>', H+f'<path fill="none" {K} d="{fr}"/>{pp}</svg>')
def fitv2(mode,R,alpha,T,E,w,rin=2.2):
    k,t=1.0,np.zeros(2)
    for _ in range(4):
        tr=lambda p:np.array(p)*k+t
        Q=[tr(p) for p in SQ]; fd=bulged(Q,[R*k]*4,alpha)
        if mode=='slit':
            P=pen_poly(tr(T),tr(E),w*k); cen=rpoly(P,[r*k for r in RC]); a,b=tr(T),tr(E); u=(b-a)/np.linalg.norm(b-a)
            out=rpoly(offpoly(P,2.5),[r*k+2.5 for r in RC]); s0=a+u*11*k; s1=b-u*5
            sl=f"M{f(s0[0])} {f(s0[1])}L{f(s1[0])} {f(s1[1])}"
            pc=('<mask id="p" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">'+f'<path fill="#fff" d="{out}"/>'
                +f'<path fill="none" stroke="#000" stroke-width="5" stroke-linecap="round" d="{sl}"/></mask><rect width="64" height="64" fill="#000" mask="url(#p)"/>')
            pp=f'<path fill="#000" d="{out}"/>'
            c,p=make(fd,cen,pc,pp)
        elif mode=='round':
            P=pen_poly(tr(T),tr(E),w*k); cen=rpoly(P,[r*k for r in RC])
            out=rpoly(offpoly(P,2.5),[r*k+2.5 for r in RC]); inn=rpoly(offpoly(P[1:],-2.5),[rin,max(RC[2]*k-2.5,rin),max(RC[3]*k-2.5,rin),rin])
            pc=f'<path fill="#000" fill-rule="evenodd" d="{out}{inn}"/>'; pp=f'<path fill="#000" d="{out}"/>'
            c,p=make(fd,cen,pc,pp)
        else:
            a,b=tr(T),tr(E); ln=f"M{f(a[0])} {f(a[1])}L{f(b[0])} {f(b[1])}"
            if mode=='dot':
                u=(b-a)/np.linalg.norm(b-a); a2=a+u*8.5*k; ln=f"M{f(a[0])} {f(a[1])}V{f(a[1])}M{f(a2[0])} {f(a2[1])}L{f(b[0])} {f(b[1])}"
            pc=pp=f'<path fill="none" {K} d="{ln}"/>'
            c,p=make(fd,ln,pc,pp)
        W,Hh,X,Y=trim(p); kk=min(48/W,48/Hh); cc=np.array([X+W/2,Y+Hh/2]); t=(t-cc)*kk+32; k*=kk
    print(mode,trim(p),round(k,3)); return c,p
V={'f1':fitv2('slit',10,0.06,(22.5,41.5),(48.5,15.5),6.5),
   'f2':fitv2('slit',10,0.06,(22.5,41.5),(48.5,15.5),5)}
for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p)
