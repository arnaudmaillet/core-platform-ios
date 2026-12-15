import numpy as np,sys,os
sys.path.insert(0,'.')
exec(open('newc.py').read().split("\nD=")[0])
import pen3
def fitr(r,R=10,alpha=0.06,T=(22.5,41.5),E=(48.5,15.5),w=5):
    k,t=1.0,np.zeros(2)
    for _ in range(4):
        tr=lambda p:np.array(p)*k+t
        Q=[tr(p) for p in SQ]; fd=bulged(Q,[R*k]*4,alpha); a,b=tr(T),tr(E)
        P,out=pen3.solid(a,b,w*k,k); cenp=rpoly(P,[q*k for q in RC])
        el,cc=pen3.contour('rond',a,b,k,r=r)
        cenc=f"M{f(cc[0][0])} {f(cc[0][1])}L{f(cc[1][0])} {f(cc[1][1])}"
        c,_=make(fd,cenc,el,'',thr=2.5+max(r,2.5))
        _,p=make(fd,cenp,'',f'<path fill="#000" d="{out}"/>')
        W,Hh,X,Y=trim(p); kk=min(48/W,48/Hh); ce=np.array([X+W/2,Y+Hh/2]); t=(t-ce)*kk+32; k*=kk
    return c,p
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
for r,nm in [(2.5,'nouveau-message-d1-rond'),(3.25,'nouveau-message-d2-rond-large')]:
    assert not os.path.exists(D+nm+'.svg')
    c,p=fitr(r); open(D+nm+'.svg','w').write(c); open(D+nm+'-plein.svg','w').write(p)
