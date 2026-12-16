import numpy as np,sys,os
sys.path.insert(0,'.')
exec(open('newb3.py').read().split("\nV={")[0])
import pen3
def fitv3(mode,R,alpha,T,E,w):
    k,t=1.0,np.zeros(2)
    for _ in range(4):
        tr=lambda p:np.array(p)*k+t
        Q=[tr(p) for p in SQ]; fd=bulged(Q,[R*k]*4,alpha); a,b=tr(T),tr(E)
        wp=(4.25 if mode=='fin' else w)*k
        P,out=pen3.solid(a,b,wp,k); cenp=rpoly(P,[r*k for r in RC])
        el,cc=pen3.contour(mode,a,b,k)
        if mode=='fin': cenc=rpoly(cc,[r*k for r in RC])
        else: cenc=f"M{f(cc[0][0])} {f(cc[0][1])}L{f(cc[1][0])} {f(cc[1][1])}"
        c,_=make(fd,cenc,el,'')
        _,p=make(fd,cenp,'',f'<path fill="#000" d="{out}"/>')
        W,Hh,X,Y=trim(p); kk=min(48/W,48/Hh); ce=np.array([X+W/2,Y+Hh/2]); t=(t-ce)*kk+32; k*=kk
    return c,p
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
for m,nm in [('trait','nouveau-message-c-trait'),('pointe','nouveau-message-c-pointe'),('fin','nouveau-message-c-fin')]:
    assert not os.path.exists(D+nm+'.svg')
    c,p=fitv3(m,10,0.06,(22.5,41.5),(48.5,15.5),5)
    open(D+nm+'.svg','w').write(c); open(D+nm+'-plein.svg','w').write(p)
# controle : le mode actuel doit redonner B8
c,p=fitv2('slit',10,0.06,(22.5,41.5),(48.5,15.5),5)
print('B8 reproduit :',c==open(D+'nouveau-message-b-crayon.svg').read())
