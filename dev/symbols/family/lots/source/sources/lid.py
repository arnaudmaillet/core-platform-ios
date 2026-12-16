import math,os
def f(v): return f"{v:.2f}".rstrip('0').rstrip('.')
R=107.75; cy=20.5+math.sqrt(R*R-18.5**2)
OLD='M13.5 20.5A107.75 107.75 0 0 1 50.5 20.5'
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
src={v:open(D+'poubelle'+v+'.svg').read() for v in ('','-plein')}
assert all(s.count(OLD)==1 for s in src.values())
V={'poubelle-l1-court':15.0,'poubelle-l2-aligne':16.5,'poubelle-l3-etroit':18.0}
for nm,x0 in V.items():
    dx=32-x0; y=cy-math.sqrt(R*R-dx*dx)
    new=f'M{f(x0)} {f(y)}A107.75 107.75 0 0 1 {f(64-x0)} {f(y)}'
    for v,s in src.items():
        o=D+nm+v+'.svg'; assert not os.path.exists(o); open(o,'w').write(s.replace(OLD,new))
    print(nm,new)
