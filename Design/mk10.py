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
sx,sy,sw,sh=0,0,1024,1024
hx,hy,hw,hh=192,182,640,660
stem=104
import math
S=680; g=40; R=66
h=S/math.sqrt(2); k=(S+g)/math.sqrt(2)
tipx=hx+22; cy=hy+hh/2; cx=tipx+h
keys=''
for (x,y) in [(cx,cy),(cx-k,cy-k),(cx-k,cy+k)]:
    keys+=f'<rect x="{x-S/2:.1f}" y="{y-S/2:.1f}" width="{S}" height="{S}" rx="{R}" transform="rotate(45 {x:.1f} {y:.1f})" fill="url(#cap)" stroke="url(#edge)" stroke-width="7" filter="url(#ks)"/>'
xL=tipx
def rr(x,y,w,h,r): return f'M{x+r} {y} H{x+w-r} Q{x+w} {y} {x+w} {y+r} V{y+h-r} Q{x+w} {y+h} {x+w-r} {y+h} H{x+r} Q{x} {y+h} {x} {y+h-r} V{y+r} Q{x} {y} {x+r} {y} Z'
slab=rr(sx,sy,sw,sh,0); hole=rr(hx,hy,hw,hh,110)
svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><linearGradient id="bg" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024"><stop offset="0" stop-color="#4A7DF5"/><stop offset="1" stop-color="#2B22B0"/></linearGradient>
<linearGradient id="deep" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1B1990"/><stop offset="1" stop-color="#2A1FA8"/></linearGradient>
<linearGradient id="cap" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset=".55" stop-color="#EEF3FF"/><stop offset="1" stop-color="#C3D2FA"/></linearGradient>
<linearGradient id="glass" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".22"/><stop offset=".5" stop-color="#fff" stop-opacity=".05"/><stop offset="1" stop-color="#fff" stop-opacity=".14"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".95"/><stop offset=".5" stop-color="#fff" stop-opacity=".25"/><stop offset="1" stop-color="#fff" stop-opacity=".7"/></linearGradient>
<filter id="sh" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#10104a" flood-opacity=".35"/></filter>
<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#9DB1EE"/></linearGradient><filter id="ks" x="-5%" y="-5%" width="110%" height="115%"><feDropShadow dx="0" dy="9" stdDeviation="8" flood-color="#0B0A55" flood-opacity=".45"/></filter><clipPath id="hcl"><path d="{hole}"/></clipPath><clipPath id="sc"><path d="M{hx+96} {hy} H{hx+stem} V{hy+hh} H{hx+96} Q{hx} {hy+hh} {hx} {hy+hh-96} V{hy+96} Q{hx} {hy} {hx+96} {hy} Z"/></clipPath><linearGradient id="lens" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset=".22" stop-color="#fff" stop-opacity=".05"/><stop offset=".7" stop-color="#0A0860" stop-opacity=".25"/><stop offset=".9" stop-color="#fff" stop-opacity=".25"/><stop offset="1" stop-color="#fff" stop-opacity=".6"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
<path d="{slab} {hole}" fill-rule="evenodd" fill="url(#glass)" />
<path d="{hole}" fill="url(#deep)"/>
<g clip-path="url(#sc)"><rect x="{hx}" y="{hy}" width="{stem}" height="{hh}" fill="#241F9A"/>
<g transform="translate({hx-(xL)*1.7:.1f},0) scale(1.7,1)">{keys}</g>
<rect x="{hx}" y="{hy}" width="{stem}" height="{hh}" fill="url(#lens)"/></g>
<path d="M{hx+stem} {hy+20} V{hy+hh-20}" stroke="#fff" stroke-opacity=".85" stroke-width="4" stroke-linecap="round"/>
<path d="M{hx+stem-9} {hy+30} V{hy+hh-30}" stroke="#7FE8FF" stroke-opacity=".45" stroke-width="3"/>
<path d="M{hx+stem+7} {hy+30} V{hy+hh-30}" stroke="#FF8AE8" stroke-opacity=".4" stroke-width="3"/>
<path d="{hole}" fill="none" stroke="#fff" stroke-opacity=".5" stroke-width="3"/>
<g clip-path="url(#hcl)">{keys}</g>
</svg>'''
open('k.svg','w').write(svg)
