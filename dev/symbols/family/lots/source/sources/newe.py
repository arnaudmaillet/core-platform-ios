import numpy as np,sys,os
sys.path.insert(0,'.')
exec(open('newd.py').read().split("\nD=")[0])
import pen3
R0,alpha,T,E,w,r=10,0.06,(22.5,41.5),(48.5,15.5),5,3.25
k,t=1.0,np.zeros(2)
def parts(k,t):
    tr=lambda p:np.array(p)*k+t
    Q=[tr(p) for p in SQ]; return bulged(Q,[R0*k]*4,alpha),tr(T),tr(E)
for _ in range(4):
    fd,a,b=parts(k,t); P,out=pen3.solid(a,b,w*k,k); cenp=rpoly(P,[q*k for q in RC])
    el,cc=pen3.contour('rond',a,b,k,r=r); cenc=f"M{f(cc[0][0])} {f(cc[0][1])}L{f(cc[1][0])} {f(cc[1][1])}"
    c,_=make(fd,cenc,el,'',thr=2.5+max(r,2.5)); _,p=make(fd,cenp,'',f'<path fill="#000" d="{out}"/>')
    W_,Hh,X,Y=trim(p); kk=min(48/W_,48/Hh); ce=np.array([X+W_/2,Y+Hh/2]); t=(t-ce)*kk+32; k*=kk
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
print('contour identique :',c==open(D+'nouveau-message-b-crayon.svg').read())
fd,a,b=parts(k,t)
for W,nm in [(7.5,'nouveau-message-plein-p1-trait75'),(9,'nouveau-message-plein-p2-trait9')]:
    el,cc,hw=pen3.plein_trait(a,b,W); cen=f"M{f(cc[0][0])} {f(cc[0][1])}L{f(cc[1][0])} {f(cc[1][1])}"
    _,p=make(fd,cen,'',el,thr=2.5+hw)
    assert not os.path.exists(D+nm+'.svg'); open(D+nm+'.svg','w').write(p)
