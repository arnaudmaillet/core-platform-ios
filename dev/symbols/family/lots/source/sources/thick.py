import sys,re,numpy as np
s=open(sys.argv[1]).read()
d=re.search(r'fill-rule="evenodd"',s) and re.findall(r'<path d="([^"]+)" fill="#000" fill-rule',s)[0]
subs=[np.array([[float(v) for v in p.split()] for p in sp.strip('Z').split('L')]) for sp in d.lstrip('M').split('M')]
A,B=sorted(subs,key=lambda P:-np.ptp(P[:,0]))  # A exterieur, B interieur
def segdist(P,Q):
    a=Q[:-1];b=np.roll(Q,-1,0)[:-1];ab=b-a
    t=np.clip(((P[:,None,:]-a)*ab).sum(-1)/(ab*ab).sum(-1),0,1)
    return np.linalg.norm(P[:,None,:]-(a+t[...,None]*ab),axis=-1).min(1)
for P,Q,n in [(A,np.vstack([B,B[:1]]),'ext->int'),(B,np.vstack([A,A[:1]]),'int->ext')]:
    w=segdist(P,Q); i,j=w.argmin(),w.argmax()
    print(f"{n}: min {w.min():.2f} en {P[i].round(1)}  max {w.max():.2f} en {P[j].round(1)}")
    bad=P[np.abs(w-5)>0.15]
    if len(bad): print('   hors 5±0.15 :',len(bad),'pts, x',bad[:,0].min().round(1),bad[:,0].max().round(1),'y',bad[:,1].min().round(1),bad[:,1].max().round(1))
