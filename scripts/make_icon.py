import math, os
from PIL import Image, ImageDraw, ImageFilter
S=2048
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
def make():
    img=Image.new('RGBA',(S,S),(0,0,0,0))
    # radial emerald background
    bg=Image.new('RGB',(S,S))
    px=bg.load(); c=S/2; mx=math.hypot(c,c)
    for y in range(S):
        for x in range(S):
            t=min(1,math.hypot(x-c,y-c*0.8)/mx*1.5)
            px[x,y]=lerp((16,122,92),(3,28,22),t)
    mask=Image.new('L',(S,S),0)
    ImageDraw.Draw(mask).rounded_rectangle((0,0,S-1,S-1),radius=int(S*.22),fill=255)
    img.paste(bg,(0,0),mask)
    d=ImageDraw.Draw(img)
    gold=(232,196,98,255); gold2=(255,232,160,255)
    cx=cy=S//2
    # outer double gold ring
    d.ellipse((cx-780,cy-780,cx+780,cy+780),outline=gold,width=22)
    d.ellipse((cx-720,cy-720,cx+720,cy+720),outline=(232,196,98,110),width=8)
    # rays
    glow=Image.new('RGBA',(S,S),(0,0,0,0)); g=ImageDraw.Draw(glow)
    for i in range(24):
        a=math.radians(i*15); L=700 if i%2==0 else 600
        w=math.radians(2.2)
        g.polygon([(cx+math.cos(a-w)*330,cy+math.sin(a-w)*330),(cx+math.cos(a)*L,cy+math.sin(a)*L),(cx+math.cos(a+w)*330,cy+math.sin(a+w)*330)],fill=(232,196,98,170))
    img.alpha_composite(glow)
    # crescent
    d=ImageDraw.Draw(img)
    cm=Image.new('L',(S,S),0); cd=ImageDraw.Draw(cm)
    cd.ellipse((cx-470,cy-470,cx+470,cy+470),fill=255)
    cd.ellipse((cx-250,cy-540,cx+610,cy+320),fill=0)
    white=Image.new('RGBA',(S,S),(255,255,255,255))
    img.paste(white,(0,0),cm)
    d=ImageDraw.Draw(img)
    pts=[]
    for i in range(16):
        r=300 if i%2==0 else 120
        a=math.radians(i*22.5-90)
        pts.append((cx+190+math.cos(a)*r*0.8,cy-10+math.sin(a)*r*0.8))
    d.polygon(pts,fill=gold2)
    return img.resize((1024,1024),Image.LANCZOS)
logo=make()
os.makedirs('assets/brand',exist_ok=True)
logo.save('assets/brand/logo.png')
sizes={'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}
for k,v in sizes.items():
    d=f'android/app/src/main/res/mipmap-{k}'
    if os.path.isdir(d):
        logo.resize((v,v),Image.LANCZOS).save(f'{d}/ic_launcher.png')
