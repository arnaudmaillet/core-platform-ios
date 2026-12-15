import sys; sys.path.insert(0,'.')
exec(open('v3.py').read().split("\nV={")[0])
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
ex,a,b,rq=2.6,21.5,19.5,6; ey,eyes,sm=-6.5,(-9,4),((-11,2),(0.5,5),3)
d45=(a**-ex+b**-ex)**(-1/ex)*math.sqrt(2); tip=d45+3.6; dq=tip-rq; dF=tip+7.4; Rf=19.5
C=np.array([32.0,32.0])
for _ in range(3):
    p=dict(C0=tuple(C),R=0,ab=(a,b),se=ex,dq=dq,rq=rq,dF=dF,Rf=Rf,face=face_at(C,ey,eyes,sm))
    c,pl=build(p); w,h,x,y=trim(pl); C_prev=C.copy(); C+=np.array([32-(x+w/2),32-(y+h/2)])
H1p=open(D+'emote-h1-arrondi-carre-plein.svg').read()
print('plein H1 reproduit :',pl==H1p)
dg=np.array([1,1])/math.sqrt(2); C0=C; Q=C0+dg*dq; F=C0+dg*dF
shp=lambda d: hull(np.vstack([sell(C0,a,b,ex,d),circ(Q,rq+d,500)]))
rc=5.0                                   # rayon de coin sur la ligne mediane
E=minus_disk(shp(-rc),F,Rf+rc,C0)        # corps erode (coins vifs)
outer=f'<path fill="#fff" stroke="#fff" stroke-width="{f(2*(rc+2.5))}" stroke-linejoin="round" d="{pts(E)}"/>'
hole=f'<path fill="#000" stroke="#000" stroke-width="{f(2*(rc-2.5))}" stroke-linejoin="round" d="{pts(E)}"/>'
face=face_at(C0,ey,eyes,sm)('#000')
base=H+f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">{outer}{hole}</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>'+face
# point au centre de la zone du rabat (entre le trait et le bord exterieur de la forme)
fl=inter_disk(shp(2.5),F,Rf-2.5,C0); X,Y=fl[:,0],fl[:,1]; cr=X*np.roll(Y,-1)-np.roll(X,-1)*Y; A=cr.sum()/2
ctr=(((X+np.roll(X,-1))*cr).sum()/(6*A),((Y+np.roll(Y,-1))*cr).sum()/(6*A))
V={'emote-l1-sans-rabat':base+'</svg>',
   'emote-l2-sans-rabat-point':base+f'<circle cx="{f(ctr[0])}" cy="{f(ctr[1])}" r="2.8" fill="#000"/></svg>'}
for nm,s in V.items():
    for v,t in (('',s),('-plein',H1p)):
        o=D+nm+v+'.svg'; assert not os.path.exists(o) or 'force' in sys.argv; open(o,'w').write(t)
