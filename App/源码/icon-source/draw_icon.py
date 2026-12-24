from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math, numpy as np

S = 2
W = 1024 * S
def sc(v): return int(round(v * S))

img = Image.new('RGBA', (W, W), (0,0,0,0))

# ------------- background gradient -------------
yy = np.linspace(0,1,W)[:,None]
xx = np.linspace(0,1,W)[None,:]
top = np.array([9, 20, 43], dtype=float)
mid = np.array([9, 53, 70], dtype=float)
bot = np.array([6, 75, 68], dtype=float)
t = yy * 0.85 + xx * 0.15
g = np.zeros((W,W,3),dtype=float)
for i in range(3):
    g[:,:,i] = np.where(t < 0.55, top[i] + (mid[i]-top[i])*(t/0.55),
                         mid[i] + (bot[i]-mid[i])*((t-0.55)/0.45))
# soft mint glow top-left
dx = (xx-0.30); dy = (yy-0.22)
d = np.sqrt(dx*dx+dy*dy)
glow = np.clip(1 - d/0.55, 0, 1)**2 * 0.34
for i,c in enumerate([38,190,158]): g[:,:,i] = g[:,:,i]*(1-glow)+c*glow
# soft violet glow bottom right
dx = xx-0.85; dy = yy-0.86; d = np.sqrt(dx*dx+dy*dy)
glow2 = np.clip(1-d/0.45,0,1)**2 * 0.22
for i,c in enumerate([63,35,120]): g[:,:,i] = g[:,:,i]*(1-glow2)+c*glow2
bg = Image.fromarray(np.clip(g,0,255).astype('uint8'),'RGB').convert('RGBA')

# rounded-square mask
mask = Image.new('L',(W,W),0)
md = ImageDraw.Draw(mask)
md.rounded_rectangle([sc(40),sc(40),sc(984),sc(984)], radius=sc(222), fill=255)
img.paste(bg,(0,0),mask)

# subtle diagonal glass highlight
hl = Image.new('RGBA',(W,W),(0,0,0,0))
hd = ImageDraw.Draw(hl)
hd.polygon([(sc(60),sc(60)),(sc(640),sc(60)),(sc(260),sc(700)),(sc(60),sc(700))], fill=(255,255,255,18))
hl = hl.filter(ImageFilter.GaussianBlur(sc(20)))
hl.putalpha(Image.composite(hl.getchannel('A'), Image.new('L',(W,W),0), mask))
img = Image.alpha_composite(img, hl)

# subtle ring decoration behind shield
ring = Image.new('RGBA',(W,W),(0,0,0,0)); rd=ImageDraw.Draw(ring)
rd.ellipse([sc(146),sc(112),sc(878),sc(844)], outline=(90,235,200,30), width=sc(6))
rd.ellipse([sc(102),sc(68),sc(922),sc(888)], outline=(90,235,200,16), width=sc(3))
img = Image.alpha_composite(img, ring)

# shield path via cubic beziers
def bez(p0,p1,p2,p3,n=30):
    out=[]
    for i in range(n+1):
        t=i/n
        x=(1-t)**3*p0[0]+3*(1-t)**2*t*p1[0]+3*(1-t)*t*t*p2[0]+t**3*p3[0]
        y=(1-t)**3*p0[1]+3*(1-t)**2*t*p1[1]+3*(1-t)*t*t*p2[1]+t**3*p3[1]
        out.append((sc(x),sc(y)))
    return out
pts=[]
pts+=bez((512,196),(588,196),(650,225),(722,252))
pts+=bez((722,252),(760,300),(762,420),(756,520))
pts+=bez((756,520),(750,625),(672,716),(512,812))
pts+=bez((512,812),(352,716),(274,625),(268,520))
pts+=bez((268,520),(262,420),(264,300),(302,252))
pts+=bez((302,252),(374,225),(434,196),(512,196))

# shield glow
sh = Image.new('RGBA',(W,W),(0,0,0,0)); sd=ImageDraw.Draw(sh)
sd.polygon(pts, fill=(80,240,195,90))
sh = sh.filter(ImageFilter.GaussianBlur(sc(30)))
img = Image.alpha_composite(img, sh)

# shield gradient fill using its mask
smask = Image.new('L',(W,W),0); ImageDraw.Draw(smask).polygon(pts, fill=255)
sgrad = np.zeros((W,W,3), dtype=float)
tt = yy
for i,(a,b) in enumerate(zip([252,255,248],[160,236,216])):
    sgrad[:,:,i] = a + (b-a)*tt
sfill = Image.fromarray(sgrad.astype('uint8'),'RGB').convert('RGBA')
img.paste(sfill, (0,0), smask)

# shield inner bevel & outline
sd = ImageDraw.Draw(img)
sd.line(pts+[pts[0]], fill=(112,247,206,255), width=sc(15), joint='curve')
# inner highlight line (smaller, low alpha)
# draw a thin white line near the top edge
sd.line(pts[:31], fill=(255,255,255,90), width=sc(4), joint='curve')

# shield drop shadow inside under outline? no
# keyhole
kd = ImageDraw.Draw(img)
kx, ky = 512, 452
kd.ellipse([sc(kx-74),sc(ky-74),sc(kx+74),sc(ky+74)], fill=(10,35,53,255))
kd.rounded_rectangle([sc(kx-42), sc(ky+40), sc(kx+42), sc(ky+178)], radius=sc(26), fill=(10,35,53,255))
# a small glint in keyhole
kd.ellipse([sc(kx-56),sc(ky-56),sc(kx-4),sc(ky-4)], fill=(44,94,105,255))

# root text
try:
    f = ImageFont.truetype('/System/Library/Fonts/Menlo.ttc', sc(90))
    # get bold-ish via stroke_width 1 maybe
    bbox = kd.textbbox((0,0),'root',font=f,stroke_width=1)
    tw=bbox[2]-bbox[0]; th=bbox[3]-bbox[1]
    kd.text((sc(512)-tw/2, sc(642)-bbox[1]), 'root', font=f, fill=(8,66,68,255), stroke_width=sc(1), stroke_fill=(8,66,68,255))
except Exception as e:
    print('text error',e)

# ---- hourglass badge ----
bx, by, br = 790, 704, 132
shadow = Image.new('RGBA',(W,W),(0,0,0,0)); sd2=ImageDraw.Draw(shadow)
sd2.ellipse([sc(bx-br),sc(by-br+10),sc(bx+br),sc(by+br+10)], fill=(0,0,0,120))
shadow = shadow.filter(ImageFilter.GaussianBlur(sc(22))); img=Image.alpha_composite(img,shadow)

bd=ImageDraw.Draw(img)
bd.ellipse([sc(bx-br),sc(by-br),sc(bx+br),sc(by+br)], fill=(12,28,48,255), outline=(255,204,92,255), width=sc(13))
bd.ellipse([sc(bx-br+30),sc(by-br+30),sc(bx+br-30),sc(by+br-30)], outline=(255,235,170,90), width=sc(4))

# hourglass
gold=(255,210,105,255); gold2=(255,232,160,255)
bd.rounded_rectangle([sc(bx-66),sc(by-74),sc(bx+66),sc(by-56)], radius=sc(9), fill=gold)
bd.rounded_rectangle([sc(bx-66),sc(by+56),sc(bx+66),sc(by+74)], radius=sc(9), fill=gold)
bd.polygon([(sc(bx-55),sc(by-54)),(sc(bx+55),sc(by-54)),(sc(bx+4),sc(by))], fill=gold2)
bd.polygon([(sc(bx-4),sc(by)),(sc(bx+55),sc(by+54)),(sc(bx-55),sc(by+54))], fill=gold2)
# small sand dots / shine
bd.ellipse([sc(bx-10),sc(by+22),sc(bx+10),sc(by+42)], fill=(255,246,206,255))

# sparkles
def sparkle(d,cx,cy,r,color):
    pts=[(cx,cy-r),(cx+r*0.22,cy-r*0.22),(cx+r,cy),(cx+r*0.22,cy+r*0.22),(cx,cy+r),(cx-r*0.22,cy+r*0.22),(cx-r,cy),(cx-r*0.22,cy-r*0.22)]
    d.polygon([(sc(x),sc(y)) for x,y in pts], fill=color)
spr=ImageDraw.Draw(img)
sparkle(spr, 208, 202, 34, (150,248,218,220))
sparkle(spr, 250, 287, 18, (210,255,235,170))
sparkle(spr, 820, 280, 22, (255,229,142,210))
sparkle(spr, 856, 212, 12, (255,242,190,160))

img = img.resize((1024,1024), Image.LANCZOS)
img.save('/private/tmp/vivo_temp_root_icon_1024.png')
print('saved', img.size)
