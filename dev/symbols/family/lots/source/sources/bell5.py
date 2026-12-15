import math,numpy as np,sys
sys.path.insert(0,'.')
exec(open('bell4.py').read().split('V={')[0])
import bell3
def make(rim_,dk,HL_,C2Y_,r_out,r_in,clap_r=4.5,gap=3,bul_=1.4):
    K_=np.array([-rim_,14.2]); dK_=np.array(dk)/np.linalg.norm(dk)
    def pieces_(n=300):
        L,Ld=cubic(K_,K_+dK_*HL_,(-rx,C2Y_),(-rx,-4),n)
        Dm,Dd=ellip(0,-4,rx,ry,math.pi,2*math.pi,2*n)
        R_,Rd_=cubic((rx,-4),(rx,C2Y_),(-K_[0]-dK_[0]*HL_,K_[1]+dK_[1]*HL_),(-K_[0],K_[1]),n)
        Rr=(rim_*rim_+bul_*bul_)/(2*bul_); cy=14.2+bul_-Rr; a=math.asin(rim_/Rr)
        Ri,Rid=ellip(0,cy,Rr,Rr,math.pi/2-a,math.pi/2+a,2*n)
        T=np.vstack([L,Dm[1:],R_[1:]]); TN=np.vstack([unitN(Ld),unitN(Dd)[1:],unitN(Rd_)[1:]])
        return (T,TN),(Ri,unitN(Rid))
    globals()['pieces']=pieces_; globals()['bul']=bul_
    return autofit(factory(r_out,r_in,clap_r,gap))
V={'cloche-e1-adoucie':  (18.6,(1.0,-2.4),4.2,6.0,6.0,4.0),
   'cloche-e2-discrete': (17.5,(0.55,-2.4),4.6,5.0,7.0,4.5),
   'cloche-e3-droite':   (16.4,(0.2,-1.0),4.0,3.5,7.5,5.0)}
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
import os
for n,a in V.items():
    assert not os.path.exists(D+n+'.svg')
    c,p=make(*a); open(D+n+'.svg','w').write(c); open(D+n+'-plein.svg','w').write(p)
