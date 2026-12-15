import math,subprocess,sys
sys.path.insert(0,'.')
from vlib import rpoly,f,H,S
def tf(P,th,s,t):
    c,si=math.cos(th),math.sin(th)
    return [(s*(x*c-y*si)+t[0], s*(x*si+y*c)+t[1]) for x,y in P]
def trim(svg):
    open('_t.svg','w').write(svg)
    subprocess.run(['rsvg-convert','-w','640','-h','640','_t.svg','-o','_t.png'],check=True)
    o=subprocess.run(['magick','_t.png','-alpha','extract','-trim','-format','%w %h %X %Y','info:'],capture_output=True,text=True,timeout=30).stdout.split()
    w,h,x,y=[float(v.lstrip('+'))/10 for v in o]; return w,h,x,y
def autofit(build):
    s,t=1.0,(32,32)
    for _ in range(4):
        w,h,x,y=trim(build(s,t)[1])
        k=min(48/w,48/h); cx,cy=x+w/2,y+h/2
        # mise a l'echelle autour de (32,32) apres recentrage
        t=(32+(t[0]-cx)*k, 32+(t[1]-cy)*k); s*=k
    return build(s,t)
def pushpin(body,needle,radii,th):
    def build(s,t):
        B=tf(body,th,s,t); N=tf(needle,th,s,t)
        d=rpoly(B,[r*s for r in radii]); nd=f"M{f(N[0][0])} {f(N[0][1])}L{f(N[1][0])} {f(N[1][1])}"
        return (H+f'<path d="{d}" fill="none" {S}/><path d="{nd}" fill="none" {S}/></svg>',
                H+f'<path d="{d}" fill="#000" {S}/><path d="{nd}" fill="none" {S}/></svg>')
    return autofit(build)
def roundpin(R,L,th):
    def build(s,t):
        C=tf([(0,0),(0,R),(0,R+L)],th,s,t); r=R*s
        nd=f"M{f(C[1][0])} {f(C[1][1])}L{f(C[2][0])} {f(C[2][1])}"
        return (H+f'<circle cx="{f(C[0][0])}" cy="{f(C[0][1])}" r="{f(r)}" fill="none" {S}/><path d="{nd}" fill="none" {S}/></svg>',
                H+f'<circle cx="{f(C[0][0])}" cy="{f(C[0][1])}" r="{f(r+2.5)}" fill="#000"/><path d="{nd}" fill="none" {S}/></svg>')
    return autofit(build)
T45=math.radians(45)
body=[(-10,0),(10,0),(7.5,14),(15,24),(-15,24),(-7.5,14)]
rad=[3.5,3.5,2.5,3,3,2.5]
if __name__=="__main__":
  V={'a':pushpin(body,[(0,24),(0,37)],rad,T45),
   'b':pushpin(body,[(0,24),(0,37)],rad,0),
   'c':roundpin(12,26,T45)}
  for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p)
