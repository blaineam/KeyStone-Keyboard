import subprocess, re, numpy as np
from PIL import Image
PY='/private/tmp/claude-501/s/392678085826/scratchpad/v/bin/python'
def run(cmd): subprocess.run(cmd, check=True)
def render(name, dark):
    run(['python3','mk11.py'])
    s=open('k_base.svg').read()
    if dark:
        s=(s.replace('stop-color="#FFFFFF"/><stop offset=".55" stop-color="#EEF3FF"/><stop offset="1" stop-color="#C3D2FA"','stop-color="#7B86BD"/><stop offset=".55" stop-color="#5A6396"/><stop offset="1" stop-color="#3F4778"')
            .replace('stop-color="#fff"/><stop offset="1" stop-color="#9DB1EE"','stop-color="#A3ADDB"/><stop offset="1" stop-color="#4A5390"')
            .replace('#1B1990','#08082A').replace('#2A1FA8','#10104A'))
    open('k_base.svg','w').write(s)
    for n in ['k_base','mask','inner','over']: run(['rsvg-convert','-w','1024','-h','1024',n+'.svg','-o',n+'.png'])
    run([PY,'refract.py'])
    a=Image.open('k_refr.png').convert('RGBA'); b=Image.open('over.png').convert('RGBA'); a.alpha_composite(b)
    m=Image.open('mask.png').convert('L'); a.putalpha(m)
    a.save(name)
render('layer-keys.png', False)
render('layer-keys-dark.png', True)
# slab: translucent white glass with the window cut out
m=np.asarray(Image.open('mask.png').convert('L')).astype(np.float32)/255
slab=np.zeros((1024,1024,4),np.uint8); slab[...,:3]=255; slab[...,3]=((1-m)*255).astype(np.uint8)
Image.fromarray(slab).save('layer-slab.png')
