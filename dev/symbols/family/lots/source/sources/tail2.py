import numpy as np, math
def d2(a): a=math.radians(a); return np.array([math.cos(a),math.sin(a)])
def f(v): return f"{v:.3f}".rstrip('0').rstrip('.')
def P(p): return f"{f(p[0])} {f(p[1])}"
def bez(c,n=60):
    t=np.linspace(0,1,n)[:,None]; a,b,cc,d=[np.array(x,float) for x in c]
    return (1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t**2*cc+t**3*d
def shape(x0,y0,x1,y1,r,p):
    """p = xe,h1,cy,rt,a1,h2 : bas concave de (xe,y1) vers arc de pointe tangent au bord gauche x0"""
    xe,h1,cy,rt,a1,h2=p
    C=np.array([x0+rt,cy]); T1=C+rt*d2(a1-90); T2=np.array([x0,cy])
    E=np.array([xe,y1]); c1=[E,E+[-h1,0],T1-h2*d2(a1),T1]
    d=(f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1-r)} {f(y1)}"
       f"H{f(xe)}C{P(c1[1])} {P(c1[2])} {P(T1)}A{f(rt)} {f(rt)} 0 0 1 {P(T2)}"
       f"V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
    ang=np.radians(np.linspace(a1-90,180,40))
    pts=np.vstack([np.linspace([x1-r,y1],[xe,y1],25),bez(c1),C+rt*np.c_[np.cos(ang),np.sin(ang)],
                   np.linspace([x0,cy],[x0,y0+r],40)])
    return d,pts
def rrect(x0,y0,x1,y1,r):
    return (f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1-r)} {f(y1)}"
            f"H{f(x0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0)} {f(y1-r)}V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
def shape_center(x0,y0,x1,y1,r,p):
    """p = hw,h1,cy,rt,a1,h2 : patte centree symetrique en x=(x0+x1)/2"""
    hw,h1,cy,rt,a1,h2=p; cx=(x0+x1)/2
    C=np.array([cx,cy]); T1=C+rt*d2(a1-90); T2=np.array([2*cx-T1[0],T1[1]])
    E=np.array([cx+hw,y1]); c1=[E,E+[-h1,0],T1-h2*d2(a1),T1]
    m=lambda q:np.array([2*cx-q[0],q[1]])
    return (f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1-r)} {f(y1)}"
            f"H{f(cx+hw)}C{P(c1[1])} {P(c1[2])} {P(T1)}A{f(rt)} {f(rt)} 0 0 1 {P(T2)}C{P(m(c1[2]))} {P(m(c1[1]))} {f(cx-hw)} {f(y1)}"
            f"H{f(x0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0)} {f(y1-r)}V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
def shape_center2(x0,y0,x1,y1,r,p):
    """p = phi,h1,cy,rt,a1,h2 : patte centree partant tangente a l'arc des coins bas (angle phi en degres)"""
    phi,h1,cy,rt,a1,h2=p; cx=(x0+x1)/2
    Cc=np.array([x1-r,y1-r]); E=Cc+r*d2(phi); hd=d2(phi+90)
    C=np.array([cx,cy]); T1=C+rt*d2(a1-90); T2=np.array([2*cx-T1[0],T1[1]])
    c1=[E,E+h1*hd,T1-h2*d2(a1),T1]; m=lambda q:np.array([2*cx-q[0],q[1]])
    return (f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {P(E)}"
            f"C{P(c1[1])} {P(c1[2])} {P(T1)}A{f(rt)} {f(rt)} 0 0 1 {P(T2)}C{P(m(c1[2]))} {P(m(c1[1]))} {P(m(E))}"
            f"A{f(r)} {f(r)} 0 0 1 {f(x0)} {f(y1-r)}V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
def shape_off(x0,y0,x1,y1,r,p):
    """p = xe,h1,tcx,cy,rt,a1,h2,a2,h3,psi,h4 : patte decalee ; cote droit part du bord bas (xe), cote gauche tangent a l'arc bas-gauche (angle psi)"""
    xe,h1,tcx,cy,rt,a1,h2,a2,h3,psi,h4=p
    C=np.array([tcx,cy]); T1=C+rt*d2(a1-90); T2=C+rt*d2(a2-90)
    E=np.array([xe,y1]); Cl=np.array([x0+r,y1-r]); EL=Cl+r*d2(psi)
    c1=[E,E+[-h1,0],T1-h2*d2(a1),T1]; c2=[T2,T2+h3*d2(a2),EL-h4*d2(psi+90),EL]
    sweep=(a2-a1)%360; large=1 if sweep>180 else 0
    return (f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1-r)} {f(y1)}"
            f"H{f(xe)}C{P(c1[1])} {P(c1[2])} {P(T1)}A{f(rt)} {f(rt)} 0 {large} 1 {P(T2)}C{P(c2[1])} {P(c2[2])} {P(EL)}"
            f"A{f(r)} {f(r)} 0 0 1 {f(x0)} {f(y1-r)}V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
def circ_inter(c1,r1,c2,r2,pick):
    c1=np.array(c1,float); c2=np.array(c2,float); d=np.linalg.norm(c2-c1)
    a=(r1**2-r2**2+d**2)/(2*d); h=math.sqrt(max(r1**2-a**2,0)); m=c1+a*(c2-c1)/d
    perp=np.array([-(c2-c1)[1],(c2-c1)[0]])/d
    return max([m+h*perp,m-h*perp],key=pick)
def shape_fillet(x0,y0,x1,y1,r,p):
    """p = tcx,rt,drop,rfl,rfr : pointe (tcx, y1+drop), raccords concaves en arcs de rayon rfl (vers le coin bas-gauche) et rfr (vers le bord bas)"""
    tcx,rt,drop,rfl,rfr=p; cy=y1+drop-rt; Ct=np.array([tcx,cy]); Cc=np.array([x0+r,y1-r])
    # raccord droit : centre sous le bord bas
    fx=tcx+math.sqrt((rt+rfr)**2-(y1+rfr-cy)**2); Fr=np.array([fx,y1+rfr])
    Rb=np.array([fx,y1]); Rt=Ct+rt*(Fr-Ct)/np.linalg.norm(Fr-Ct)
    # raccord gauche : tangent exterieurement au coin et a la pointe, du cote bas-gauche
    Fl=circ_inter(Cc,r+rfl,Ct,rt+rfl,lambda q:q[1])
    Lt=Ct+rt*(Fl-Ct)/np.linalg.norm(Fl-Ct); Lc=Cc+r*(Fl-Cc)/np.linalg.norm(Fl-Cc)
    return (f"M{f(x0+r)} {f(y0)}H{f(x1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1)} {f(y0+r)}V{f(y1-r)}A{f(r)} {f(r)} 0 0 1 {f(x1-r)} {f(y1)}"
            f"H{f(fx)}A{f(rfr)} {f(rfr)} 0 0 0 {P(Rt)}A{f(rt)} {f(rt)} 0 0 1 {P(Lt)}A{f(rfl)} {f(rfl)} 0 0 0 {P(Lc)}"
            f"A{f(r)} {f(r)} 0 0 1 {f(x0)} {f(y1-r)}V{f(y0+r)}A{f(r)} {f(r)} 0 0 1 {f(x0+r)} {f(y0)}Z")
