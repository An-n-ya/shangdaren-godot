"""Bake paper, textile and timber maps. Run with Python, Pillow and NumPy."""
from pathlib import Path
from math import pi, cos, sin
from PIL import Image, ImageDraw, ImageFont
import numpy as np

assets = Path(__file__).resolve().parents[1] / 'godot/assets'
out = assets / 'desk'
out.mkdir(exist_ok=True)
rng = np.random.default_rng(205)
chars = '上大人孔乙己化三千七十士尔小生八九子佳作仁可知礼'


def noise(w, h, sx=1, sy=1):
    field = rng.normal(size=(max(1, int(h/sy)), max(1, int(w/sx)))).astype('f')
    return np.array(Image.fromarray(field).resize((w, h), Image.Resampling.BICUBIC))


def surface(name, color, grain):
    data = np.array(color) + grain[..., None]
    im = Image.fromarray(np.clip(data, 0, 255).astype('uint8'))
    im.save(out / (name+'.webp'), quality=94)
    return im


w, h = 232, 944
brush = ImageFont.truetype(str(assets/'fonts/MaShanZheng-Regular.ttf'), 180)
small = ImageFont.truetype(str(assets/'fonts/LXGWNeoXiHeiPlus.ttf'), 56)
sheet = Image.new('RGB', (w*6, h*4))
for n, ch in enumerate(chars):
    flecks = noise(w,h)*4 + noise(w,h,1.2,9)*2 + noise(w,h,22,35)*2
    card = Image.fromarray(np.clip([251,245,229] + flecks[...,None],0,255).astype('uint8'))
    ink = ['#bc251c','#126f38','#191515'][n%3]
    top = card.crop((0,0,w,260))
    d = ImageDraw.Draw(top)
    d.text((116,218),ch,font=brush,anchor='ms',fill=ink,stroke_width=3,stroke_fill=ink)
    d.text((187,61),ch,font=small,anchor='ms',fill=ink)
    card.paste(top)
    card.paste(top.transpose(Image.Transpose.ROTATE_180),(0,h-260))
    sheet.paste(card, (n%6*w,n//6*h))
sheet.save(out/'faces.webp', quality=95)
back = Image.new('RGB',(w,h),'#892518')
d = ImageDraw.Draw(back)
for inset in [10,18,30]:
    d.rounded_rectangle((inset,inset,w-inset,h-inset),7,outline='#edc281',width=3)
for cy in [161,472,783]:
    for r in [18,42,64,85]:
        d.polygon([(116+x*r,cy+y*r*1.5) for x,y in [(1,0),(0,1),(-1,0),(0,-1)]],
                  outline='#edc281',width=3)
back.save(out/'reverse.webp',lossless=True)

w,h = 1536,1024
y,x = np.mgrid[-1:1:complex(h),-1:1:complex(w)]
fuzz = noise(w,h)*4 + noise(w,h,1,3)*2 + noise(w,h,18,20)*1.3
fuzz += 2*np.sin((x+y)*1290) + 1.5*np.sin((x-y)*1340)
glow = np.exp(-1.4*(x*x+(y+.22)**2))
shade = np.minimum(1-np.abs(x), 1-np.abs(y))
value = (.62+.54*glow-.32*np.exp(-shade*75))
felt = surface('baize',value[...,None]*[28,99,89],fuzz)
d = ImageDraw.Draw(felt,'RGBA')
gold = (232,198,124,120)
# Double pinstripe and stepped fretwork, inset from the welt.
for k in [27,33]:
    d.rounded_rectangle((k,k,w-k,h-k),radius=56,outline=gold,width=2)
for ax,ay in [(0,0),(w,0),(w,h),(0,h)]:
    def point(a,b):
        return (abs(ax-a),abs(ay-b))
    line = [(48,180),(48,86),(70,86),(70,107),(59,107),(59,59),
            (107,59),(107,70),(86,70),(86,48),(180,48)]
    d.line([point(a,b) for a,b in line],gold,3)
    d.polygon([point(a,b) for a,b in [(83,94),(94,83),(105,94),(94,105)]],gold)
# Copper cash motif, offset towards the shared pile.
cx,cy = w//2, h//2-202
for r in [160,165,188,194]:
    d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=(215,192,119,47),width=2)
for i in range(48):
    a = pi*i/24
    d.line([(cx+cos(a+t)*r,cy+sin(a+t)*r) for t,r in [(-.05,171),(-.05,182),(.05,182),(.05,171)]],
           (219,193,132,48),2)
for r in [57,64]:
    d.rectangle((cx-r,cy-r,cx+r,cy+r),outline=(214,199,124,40),width=3)
felt.save(out/'baize.webp', quality=94)
phase = y*190 + noise(w,h,180,60)*2.8 + np.sin(9*x+5*y)
wood = 8*np.sin(phase)+4*np.sin(phase*4.1)+noise(w,h,70,2)*8+noise(w,h)*3
surface('walnut',[103,54,32],wood)
