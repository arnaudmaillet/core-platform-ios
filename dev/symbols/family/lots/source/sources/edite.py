import numpy as np,sys,os
sys.path.insert(0,'.')
from vlib import f,H
import pin2,pen3
from pen3 import K
T=np.array((-18,11),float); E=np.array((16,-23),float); w=6.5; extra=((-15,21),(21,21))
def build(s,t,W=None):
    a=T*s+t; b=E*s+t; e0=np.array(extra[0])*s+t; e1=np.array(extra[1])*s+t
    ex=f'<path fill="none" {K} d="M{f(e0[0])} {f(e0[1])}L{f(e1[0])} {f(e1[1])}"/>'
    _,out=pen3.solid(a,b,w*s,s); el,_=pen3.contour('rond',a,b,s,r=3.25)
    pl=f'<path fill="#000" d="{out}"/>' if W is None else pen3.plein_trait(a,b,W)[0]
    return H+el+ex+'</svg>', H+pl+ex+'</svg>'
s,t=1.0,(32,32)
for _ in range(4):
    ww,hh,x,y=pin2.trim(build(s,t)[1]); k=min(48/ww,48/hh); cx,cy=x+ww/2,y+hh/2
    t=(32+(t[0]-cx)*k,32+(t[1]-cy)*k); s*=k
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
print('contour identique :',build(s,t)[0]==open(D+'edition.svg').read())
for W,nm in [(7.5,'edition-plein-p1-trait75'),(9,'edition-plein-p2-trait9')]:
    assert not os.path.exists(D+nm+'.svg'); open(D+nm+'.svg','w').write(build(s,t,W)[1])
