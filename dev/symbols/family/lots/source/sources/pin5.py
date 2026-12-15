import math,sys
sys.path.insert(0,'.')
from pin2 import tf,autofit,f,H,S,T45
from blib import bulged
def fe(body,rad,ndlen,alpha,th=T45):
    by=body[3][1]; L=abs(body[3][0]-body[4][0]); sag=alpha*L
    nd=[(0,by+sag),(0,by+sag+ndlen)]
    def build(s,t):
        B=tf(body,th,s,t); N=tf(nd,th,s,t)
        d=bulged(B,[r*s for r in rad],alpha); l=f"M{f(N[0][0])} {f(N[0][1])}L{f(N[1][0])} {f(N[1][1])}"
        return (H+f'<path d="{d}" fill="none" {S}/><path d="{l}" fill="none" {S}/></svg>',
                H+f'<path d="{d}" fill="#000" {S}/><path d="{l}" fill="none" {S}/></svg>')
    return autofit(build)
V={
 # C1 : aiguille plus courte -> corps plus grand
 'c1':fe([(-10,0),(10,0),(7.5,14),(15,24),(-15,24),(-7.5,14)],[3.5,3.5,2.5,3,3,2.5],10,0.07),
 # C2 : tete et taille plus larges, aiguille courte
 'c2':fe([(-12,0),(12,0),(8.5,13),(15,23),(-15,23),(-8.5,13)],[4,4,2.5,3.5,3.5,2.5],10,0.07),
 # C3 : comme C2, bombe plus doux et coins plus ronds
 'c3':fe([(-12,0),(12,0),(8.5,13),(15,23),(-15,23),(-8.5,13)],[5,5,3,4.5,4.5,3],10,0.09),
}
for n,(c,p) in V.items(): open(n+'.svg','w').write(c); open(n+'-plein.svg','w').write(p)
