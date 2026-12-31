"""Bake paper, textile and timber maps. Run with Python, Pillow and NumPy."""
from pathlib import Path
from math import pi, cos, sin
import sys
from PIL import Image, ImageDraw, ImageOps
import numpy as np

root = Path(__file__).resolve().parents[1]
assets = root / 'godot/assets'
out = assets / 'desk'
out.mkdir(exist_ok=True)
rng = np.random.default_rng(205)
chars = '上大人孔乙己化三千七十士尔小生八九子佳作仁福禄寿'


def noise(w, h, sx=1, sy=1):
    field = rng.normal(size=(max(1, int(h/sy)), max(1, int(w/sx)))).astype('f')
    return np.array(Image.fromarray(field).resize((w, h), Image.Resampling.BICUBIC))


def surface(name, color, grain):
    data = np.array(color) + grain[..., None]
    im = Image.fromarray(np.clip(data, 0, 255).astype('uint8'))
    im.save(out / (name+'.webp'), quality=94)
    return im


def print_head(photo, color):
    """Sample one end, retaining the small corner character and the original stroke edges."""
    width = photo.width
    head = photo.crop((0, 0, width, round(1.8 * width)))
    # Use chroma for the coloured inks so shadows on the white stock stay clear.
    red, green, blue = np.asarray(head, dtype='f').transpose(2, 0, 1)
    strength = (red - green, green - red, 190 - blue)[color]
    peak = np.percentile(strength, 95)
    opacity = np.clip((strength / peak - .24) / .52, 0, 1)
    # Exclude the tabletop around the rounded corners.
    opacity[:width//14 if color == 2 else width//20] = 0
    opacity[:width//12, :width//16] = 0
    opacity[:width//12, -width//16:] = 0
    opacity[:, :width//32] = opacity[:, -width//32:] = 0
    mask = Image.fromarray((opacity * 255).astype('uint8'))
    # Shadows and specks on the paper can extend the black mask well past the print.
    # Measure rows and columns with enough ink, keeping the soft edges in the crop.
    ink = opacity > .5
    rows = np.flatnonzero(ink.sum(axis=1) >= width * .01)
    cols = np.flatnonzero(ink.sum(axis=0) >= width * .01)
    left, top = cols[0] - 2, rows[0] - 2
    right, bottom = cols[-1] + 3, rows[-1] + 3
    # Centre the two prints independently to correct the small offsets in the photos.
    scale = min(.90 * w / (right - left), 1.28 * w / (bottom - top))
    size = (round((right - left) * scale), round((bottom - top) * scale))
    mask = mask.crop((left, top, right, bottom)).resize(size, Image.Resampling.LANCZOS)
    stamp = Image.new('L', (w, round(1.4 * w)))
    stamp.paste(mask, ((w - size[0]) // 2, round(.07 * w)))
    return stamp


w, h = 232, 944
inks = ['#c62d1c', '#08743e', '#201d1c']
sheet = Image.new('RGB', (w*6, h*4))
for n, ch in enumerate(chars):
    # The photographed 土 occupies the 士 slot in 七十士.
    path = root / 'assets' / ('土.jpg' if ch == '士' else f'{ch}.jpg')
    with Image.open(path) as source:
        photo = ImageOps.exif_transpose(source).convert('RGB')
    flecks = noise(w,h)*4 + noise(w,h,1.2,9)*2 + noise(w,h,22,35)*2
    card = Image.fromarray(np.clip([251,245,229] + flecks[...,None],0,255).astype('uint8'))
    ink = inks[n % 3]
    top = print_head(photo, n % 3)
    bottom = print_head(photo.transpose(Image.Transpose.ROTATE_180), n % 3)
    card.paste(ink, (0, 0, w, top.height), top)
    card.paste(ink, (0, h-bottom.height, w, h), bottom.transpose(Image.Transpose.ROTATE_180))
    sheet.paste(card, (n%6*w,n//6*h))
sheet.save(out/'faces.webp', quality=95)
if '--faces-only' in sys.argv:
    sys.exit()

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
