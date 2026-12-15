import sys,subprocess; sys.path.insert(0,'.')
from stk import *
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
def trim(svg):
    open('_t.svg','w').write(svg); subprocess.run(['rsvg-convert','-w','640','-h','640','_t.svg','-o','_t.png'],check=True)
    o=subprocess.run(['magick','_t.png','-alpha','extract','-trim','-format','%w %h %X %Y','info:'],capture_output=True,text=True,timeout=30).stdout.split()
    return [float(v.lstrip('+'))/10 for v in o]
def face_at(C,ey,ex,sm):  # decalages relatifs au centre
    return mkface((C[0]+ex[0],C[0]+ex[1]),C[1]+ey,2.8,((C[0]+sm[0][0],C[1]+sm[0][1]),(C[0]+sm[1][0],C[1]+sm[1][1]),sm[2]))
def make(a,b,dq,rq,dF,Rf,ey,ex,sm):
    C=np.array([32.0,32.0])
    for _ in range(3):
        p=dict(C0=tuple(C),R=0,ab=(a,b),dq=dq,rq=rq,dF=dF,Rf=Rf,face=face_at(C,ey,ex,sm))
        c,pl=build(p); w,h,x,y=trim(pl); C+=np.array([32-(x+w/2),32-(y+h/2)])
    print(round(w,1),round(h,1),round(x,1),round(y,1)); return c,pl
V={'emote-g1-ellipse-legere': (21.5,19.5,19.5,6, 33,19.5, -6.5,(-9,4),((-11,2),(0.5,5),3)),
   'emote-g2-ellipse-large':  (21.5,17.5,18.5,6, 32,19,   -5.5,(-9.5,4),((-11.5,2.5),(0,5.3),2.8)),
   'emote-g3-ellipse-haute':  (18.5,21.5,19.5,6, 33,19.5, -7,(-8,3.5),((-9.5,2),(1,5),3))}
for nm,args in V.items():
    c,pl=make(*args)
    for v,s in (('',c),('-plein',pl)):
        o=D+nm+v+'.svg'; assert not os.path.exists(o) or 'force' in sys.argv; open(o,'w').write(s)
