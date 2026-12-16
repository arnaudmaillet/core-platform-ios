import re, math, sys, numpy as np
sys.path.insert(0,'.'); from tail2 import shape_fillet, rrect
def tok(d): return re.findall(r'[MLHVACZ]|-?\d*\.?\d+(?:e-?\d+)?', d)
def arc2cub(p0,rx,ry,phi,fa,fs,p1):
    # SVG F.6.5 ; phi=0 ici
    x1,y1=p0; x2,y2=p1
    dx,dy=(x1-x2)/2,(y1-y2)/2; x1p,y1p=dx,dy
    lam=(x1p/rx)**2+(y1p/ry)**2
    if lam>1: rx*=math.sqrt(lam); ry*=math.sqrt(lam)
    num=rx*rx*ry*ry-rx*rx*y1p*y1p-ry*ry*x1p*x1p; den=rx*rx*y1p*y1p+ry*ry*x1p*x1p
    co=math.sqrt(max(num/den,0))*(-1 if fa==fs else 1)
    cxp,cyp=co*rx*y1p/ry,-co*ry*x1p/rx; cx,cy=cxp+(x1+x2)/2,cyp+(y1+y2)/2
    ang=lambda ux,uy,vx,vy:math.atan2(ux*vy-uy*vx,ux*vx+uy*vy)
    t1=ang(1,0,(x1p-cxp)/rx,(y1p-cyp)/ry); dt=ang((x1p-cxp)/rx,(y1p-cyp)/ry,(-x1p-cxp)/rx,(-y1p-cyp)/ry)
    if not fs and dt>0: dt-=2*math.pi
    if fs and dt<0: dt+=2*math.pi
    n=max(1,math.ceil(abs(dt)/(math.pi/8))); out=[]; d=dt/n
    for i in range(n):
        a,b=t1+i*d,t1+(i+1)*d; k=4/3*math.tan((b-a)/4)
        P0=np.array([cx+rx*math.cos(a),cy+ry*math.sin(a)]); P3=np.array([cx+rx*math.cos(b),cy+ry*math.sin(b)])
        P1=P0+k*np.array([-rx*math.sin(a),ry*math.cos(a)]); P2=P3-k*np.array([-rx*math.sin(b),ry*math.cos(b)])
        out.append([P0,P1,P2,P3])
    return out
def line2cub(a,b,n):
    a,b=np.array(a,float),np.array(b,float); out=[]
    for i in range(n):
        p,q=a+(b-a)*i/n,a+(b-a)*(i+1)/n; out.append([p,p+(q-p)/3,p+2*(q-p)/3,q])
    return out
def split(c,n):
    # subdivision de de Casteljau en n morceaux egaux en t
    out=[]; rest=[np.array(x,float) for x in c]; 
    for i in range(n,0,-1):
        t=1/i; a,b,cc,d=rest
        ab=a+(b-a)*t; bc=b+(cc-b)*t; cd=cc+(d-cc)*t; abc=ab+(bc-ab)*t; bcd=bc+(cd-bc)*t; m=abc+(bcd-abc)*t
        out.append([a,ab,abc,m]); rest=[m,bcd,cd,d]
    return out
def parse(d):
    t=tok(d); i=0; subs=[]; cur=None; cmd=None; start=None
    def num():
        nonlocal i; v=float(t[i]); i+=1; return v
    while i<len(t):
        if re.match('[MLHVACZ]',t[i]): cmd=t[i]; i+=1
        if cmd=='M': cur=np.array([num(),num()]); start=cur.copy(); subs.append([])
        elif cmd=='L':
            n=np.array([num(),num()]); subs[-1]+=line2cub(cur,n,max(2,int(np.linalg.norm(n-cur)/3))); cur=n
        elif cmd=='H': n=np.array([num(),cur[1]]); subs[-1]+=line2cub(cur,n,6); cur=n
        elif cmd=='V': n=np.array([cur[0],num()]); subs[-1]+=line2cub(cur,n,6); cur=n
        elif cmd=='C':
            c1=np.array([num(),num()]); c2=np.array([num(),num()]); n=np.array([num(),num()])
            subs[-1]+=split([cur,c1,c2,n],3); cur=n
        elif cmd=='A':
            rx,ry,ph,fa,fs=num(),num(),num(),int(num()),int(num()); n=np.array([num(),num()])
            subs[-1]+=arc2cub(cur,rx,ry,ph,fa,fs,n); cur=n
        elif cmd=='Z':
            if np.linalg.norm(cur-start)>1e-6: subs[-1]+=line2cub(cur,start,2)
            cur=start
    return subs
def fmt(v): return f"{v:.3f}".rstrip('0').rstrip('.')
def emit(subs,F,close=True):
    s=""
    for sub in subs:
        p=F(sub[0][0]); s+=f"M{fmt(p[0])} {fmt(p[1])}"
        for c in sub:
            a,b,d=F(c[1]),F(c[2]),F(c[3]); s+=f"C{fmt(a[0])} {fmt(a[1])} {fmt(b[0])} {fmt(b[1])} {fmt(d[0])} {fmt(d[1])}"
        if close: s+="Z"
    return s
def barrel(k,c,R0):
    c=np.array(c,float)
    def F(p):
        v=np.array(p,float)-c; r2=(v@v)/(R0*R0); return c+v*(1+k)/(1+k*r2)
    return F
def emitJ(subs,F,close=True,eps=1e-4):
    def J(p):
        p=np.array(p,float); fx=(F(p+[eps,0])-F(p-[eps,0]))/(2*eps); fy=(F(p+[0,eps])-F(p-[0,eps]))/(2*eps)
        return np.c_[fx,fy]
    s=""
    for sub in subs:
        p=F(sub[0][0]); s+=f"M{fmt(p[0])} {fmt(p[1])}"
        for c in sub:
            P0,P1,P2,P3=[np.array(x,float) for x in c]
            Q0,Q3=F(P0),F(P3); Q1=Q0+J(P0)@(P1-P0); Q2=Q3+J(P3)@(P2-P3)
            s+=f"C{fmt(Q1[0])} {fmt(Q1[1])} {fmt(Q2[0])} {fmt(Q2[1])} {fmt(Q3[0])} {fmt(Q3[1])}"
        if close: s+="Z"
    return s
def bulge(bx,by,cx,cy,Hx,Hy,w=8):
    def F(p):
        x,y=p; gy=max(0,1-((y-cy)/Hy)**2); gx=max(0,1-((x-cx)/Hx)**2)
        return np.array([x+bx*math.tanh((x-cx)/w)*gy, y+by*math.tanh((y-cy)/w)*gx])
    return F
