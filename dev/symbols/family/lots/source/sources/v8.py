import sys; sys.path.insert(0,'.')
exec(open('v7.py').read().split("\nH1p=")[0])
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
dg=np.array([1,1])/math.sqrt(2); C0=C; Q=C0+dg*dq; F=C0+dg*dF
shp=lambda d: hull(np.vstack([sell(C0,a,b,ex,d),circ(Q,max(rq+d,0.01),500)]))
face=face_at(C0,ey,eyes,sm)
def contour(rc):
    E=minus_disk(shp(-rc),F,Rf+rc,C0)
    o=f'<path fill="#fff" stroke="#fff" stroke-width="{f(2*(rc+2.5))}" stroke-linejoin="round" d="{pts(E)}"/>'
    h=f'<path fill="#000" stroke="#000" stroke-width="{f(2*(rc-2.5))}" stroke-linejoin="round" d="{pts(E)}"/>'
    return H+f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">{o}{h}</mask><rect width="64" height="64" fill="#000" mask="url(#m)"/>'+face('#000')+'</svg>'
Cpre=None
def plein(rp):
    p=dict(C0=tuple(Cpre),R=0,ab=(a,b),se=ex,dq=dq,rq=rq,dF=dF,Rf=Rf,face=face_at(Cpre,ey,eyes,sm),rp=rp); return build(p)[1]
Cpre=C_prev
assert contour(5.0)==open(D+'emote-sticker.svg').read() and plein(2)==open(D+'emote-sticker-plein.svg').read()
print('base identique aux fichiers actuels')
V={'emote-s1-repli-lisse':(7.5,3.5),'emote-s2-repli-tres-lisse':(10,5)}
for nm,(rc,rp) in V.items():
    for v,s in (('',contour(rc)),('-plein',plein(rp))):
        o=D+nm+v+'.svg'; assert not os.path.exists(o) or 'force' in sys.argv; open(o,'w').write(s)
