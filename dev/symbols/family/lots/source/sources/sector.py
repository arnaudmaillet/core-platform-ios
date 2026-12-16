import math,os
def f(v): return f"{v:.2f}".rstrip('0').rstrip('.')
def P(c,a,d): return (c[0]+d*math.cos(a),c[1]+d*math.sin(a))
def sector(C,R,a1,a2,ro,rc):
    """secteur de a1 a a2 (sens horaire a l'ecran), coins exterieurs ro, coin central rc"""
    al=a2-a1
    ph=math.asin(ro/(R-ro)); L=(R-ro)*math.cos(ph)
    t=rc/math.tan(al/2)
    c1=P(C,a1,t); l1=P(C,a1,L); q1=P(C,a1+ph,R); q2=P(C,a2-ph,R); l2=P(C,a2,L); c2=P(C,a2,t)
    big=1 if (al-2*ph)>math.pi else 0
    pt=lambda p:f"{f(p[0])} {f(p[1])}"
    return (f"M{pt(c1)}L{pt(l1)}A{f(ro)} {f(ro)} 0 0 1 {pt(q1)}A{f(R)} {f(R)} 0 {big} 1 {pt(q2)}"
            f"A{f(ro)} {f(ro)} 0 0 1 {pt(l2)}L{pt(c2)}A{f(rc)} {f(rc)} 0 0 1 {pt(c1)}Z")
OLD='<path fill="#000" stroke="#000" stroke-width="2" stroke-linejoin="round" d="M32 35.5L32 25A10.5 10.5 0 0 1 41.09 40.75Z"/>'
D='../'  # the owner's folder, one level up (was their Desktop's icones-famille): run from sources/
src={v:open(D+'temps-chronometre'+v+'.svg').read() for v in ('','-plein')}
assert all(s.count(OLD)==1 for s in src.values())
C=(32,35.5); a1=math.radians(-90); a2=math.radians(30)
V={'temps-chronometre-t1-doux':(11.4,2.5,1.5),'temps-chronometre-t2-arrondi':(11.6,3.5,2.0),'temps-chronometre-t3-tres-arrondi':(11.8,4.5,2.5)}
for nm,(R,ro,rc) in V.items():
    new=f'<path fill="#000" d="{sector(C,R,a1,a2,ro,rc)}"/>'
    for v,s in src.items():
        o=D+nm+v+'.svg'; assert not os.path.exists(o); open(o,'w').write(s.replace(OLD,new))
