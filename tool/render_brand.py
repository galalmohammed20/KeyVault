"""Rasterize the original SitrKey vector concept without external dependencies except Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw
ROOT = Path(__file__).resolve().parents[1]
N=1536
S=N/512
icon = Image.new('RGBA',(N,N),(0,0,0,0))
d=ImageDraw.Draw(icon)
def path(start, commands, color):
    pts=[start]
    current=start
    for c in commands:
        if len(c)==2:
            pts.append(c); current=c
        else:
            x,y,ex,ey=c
            sx,sy=current
            for i in range(1,33):
                t=i/32; v=1-t
                pts.append((v*v*sx+2*v*t*x+t*t*ex,v*v*sy+2*v*t*y+t*t*ey))
            current=(ex,ey)
    d.polygon([(round(x*S),round(y*S)) for x,y in pts],fill=color)
teal='#2FD4B5'
ivory='#F4F7F7'
path((318,62),[(346,49,370,66),(438,111),(219,224),(174,248,177,282),(179,313,218,344),(134,294),(89,267,89,220),(89,164,141,135)],teal)
path((282,169),[(372,226),(423,260,423,308),(423,356,371,386),(181,453),(156,465,132,449),(76,410),(303,291),(343,270,340,238),(337,209,282,169)],teal)
d.ellipse(tuple(int(v*S) for v in (224,225,288,289)), fill=ivory)
path((244,276),[(268,276),(280,323),(282,331,274,331),(238,331),(230,331,232,323)],ivory)
brand=ROOT/'assets/brand'
brand.mkdir(parents=True,exist_ok=True)
icon.resize((384,384),Image.Resampling.LANCZOS).save(brand/'sitrkey_mark.png')
for density,n in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    im=Image.new('RGBA',(n*4,n*4),'#101B2D')
    size=int(n*4*.83)
    mark=icon.resize((size,size),Image.Resampling.LANCZOS)
    im.alpha_composite(mark,((im.width-size)//2,(im.height-size)//2))
    im.convert('RGB').resize((n,n),Image.Resampling.LANCZOS).save(ROOT/f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')
