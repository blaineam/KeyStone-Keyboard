import numpy as np
from PIL import Image
base=np.asarray(Image.open('k_base.png').convert('RGB')).astype(np.float32)
H,W,_=base.shape
mo=np.asarray(Image.open('mask.png').convert('L')).astype(np.float32)/255
mi=np.asarray(Image.open('inner.png').convert('L')).astype(np.float32)/255
ys,xs=np.mgrid[0:H,0:W].astype(np.float32)
def first(m):
    has=(m>0.5).any(1); idx=(m>0.5).argmax(1).astype(np.float32); return np.where(has,idx,0),has
xo,ho=first(mo); xi,hi=first(mi)
xo=xo[:,None]; xi=xi[:,None]
width=np.clip(xi-xo,0,None)
wsafe=np.maximum(width,1)
t=np.clip((xs-xo)/wsafe,0,1)
lens=(mo*(1-mi))
def sample(k):
    u=xi+width*k*(1-t)**2
    x0=np.clip(u,0,W-2).astype(int); fx=(u-x0)[...,None]; y0=ys.astype(int)
    return base[y0,x0]*(1-fx)+base[y0,x0+1]*fx
ref=np.stack([sample(1.0)[...,0],sample(1.1)[...,1],sample(1.2)[...,2]],-1)
ref=ref*(1-0.13*np.sin(np.pi*t**1.3))[...,None]
rim=(0.38*(1-t)**3)[...,None]
ref=ref+(255-ref)*rim
a=lens[...,None]
out=base*(1-a)+ref*a
Image.fromarray(np.clip(out,0,255).astype(np.uint8)).save('k_refr.png')
