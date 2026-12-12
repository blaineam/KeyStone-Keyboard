import math
def inset(poly, d):
    # convex polygon, CCW or CW; offset each edge inward by d, intersect neighbours
    n=len(poly)
    area=sum(poly[i][0]*poly[(i+1)%n][1]-poly[(i+1)%n][0]*poly[i][1] for i in range(n))/2
    sgn=1 if area>0 else -1
    lines=[]
    for i in range(n):
        (x1,y1),(x2,y2)=poly[i],poly[(i+1)%n]
        dx,dy=x2-x1,y2-y1; L=math.hypot(dx,dy)
        nx,ny=-dy/L*sgn, dx/L*sgn          # inward normal
        lines.append(((x1+nx*d,y1+ny*d),(dx,dy)))
    out=[]
    for i in range(n):
        (p,u),(q,v)=lines[i-1],lines[i]
        det=u[0]*(-v[1])-u[1]*(-v[0])
        t=((q[0]-p[0])*(-v[1])-(q[1]-p[1])*(-v[0]))/det
        out.append((p[0]+u[0]*t,p[1]+u[1]*t))
    return out
def rounded(poly, r):
    n=len(poly); d=''
    for i in range(n):
        p0,p1,p2=poly[i-1],poly[i],poly[(i+1)%n]
        def toward(a,b,dist):
            L=math.hypot(b[0]-a[0],b[1]-a[1]); k=min(dist,L/2)/L; return (a[0]+(b[0]-a[0])*k,a[1]+(b[1]-a[1])*k)
        # tangent length scales with the corner angle so tight corners stay round
        a=toward(p1,p0,r); b=toward(p1,p2,r)
        d+=('M' if i==0 else 'L')+f'{a[0]:.1f} {a[1]:.1f} Q{p1[0]:.1f} {p1[1]:.1f} {b[0]:.1f} {b[1]:.1f} '
    return d+'Z'
W=1024
# glass slab with a window cut into it; the left strip of glass is the K's stem
sx,sy,sw,sh=84,104,856,816
hx,hy,hw,hh=352,150,540,724          # the window
top,bot=hy+34,hy+hh-34; xL=hx+34; xR=hx+hw-34; yc=(top+bot)/2
gap=44; r=58
tris=[ [(xL,top),(xR,top),(xL,yc)], [(xL,yc),(xR,top),(xR,bot)], [(xL,yc),(xR,bot),(xL,bot)] ]
keys=''
for t in tris:
    path=rounded(inset(t,gap/2),r)
    keys+=f'<path d="{path}" transform="translate(0,14)" fill="#B9C8F5"/><path d="{path}" fill="url(#cap)"/>'
slab=f'M{sx+130} {sy} H{sx+sw-130} Q{sx+sw} {sy} {sx+sw} {sy+130} V{sy+sh-130} Q{sx+sw} {sy+sh} {sx+sw-130} {sy+sh} H{sx+130} Q{sx} {sy+sh} {sx} {sy+sh-130} V{sy+130} Q{sx} {sy} {sx+130} {sy} Z'
hole=f'M{hx+70} {hy} H{hx+hw-70} Q{hx+hw} {hy} {hx+hw} {hy+70} V{hy+hh-70} Q{hx+hw} {hy+hh} {hx+hw-70} {hy+hh} H{hx+70} Q{hx} {hy+hh} {hx} {hy+hh-70} V{hy+70} Q{hx} {hy} {hx+70} {hy} Z'
svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><linearGradient id="bg" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024"><stop offset="0" stop-color="#4A7DF5"/><stop offset="1" stop-color="#2B22B0"/></linearGradient>
<linearGradient id="deep" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1B1990"/><stop offset="1" stop-color="#2A1FA8"/></linearGradient>
<linearGradient id="cap" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4EBFF"/></linearGradient>
<linearGradient id="glass" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".50"/><stop offset=".5" stop-color="#fff" stop-opacity=".20"/><stop offset="1" stop-color="#fff" stop-opacity=".34"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".95"/><stop offset=".5" stop-color="#fff" stop-opacity=".25"/><stop offset="1" stop-color="#fff" stop-opacity=".7"/></linearGradient>
<filter id="sh" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#10104a" flood-opacity=".35"/></filter></defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
<path d="{slab} {hole}" fill-rule="evenodd" fill="url(#glass)" stroke="url(#rim)" stroke-width="3" filter="url(#sh)"/>
<path d="{hole}" fill="url(#deep)"/>
<path d="{hole}" fill="none" stroke="#0E0C5E" stroke-opacity=".55" stroke-width="6"/>
{keys}
<path d="M{sx+78} {sy+120} L{sx+78} {sy+sh-120}" stroke="#fff" stroke-opacity=".6" stroke-width="9" stroke-linecap="round"/>
</svg>'''
open('j1.svg','w').write(svg)
