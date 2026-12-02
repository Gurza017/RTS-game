# Значок разгона конницы (ТЗ 22.11.2026, п. 8): кадр 5 атаки всадника в золоте со свечением.
# Запуск из корня проекта: python -I tools/make_marker_horseman_gold.py 5 assets/ui/markers/horseman.png (и outline/)
import sys
from PIL import Image, ImageFilter, ImageChops
d='assets/factions/humans/units/new units/Horseman/Horseman Animations/Horseman_Yellow/'
k=int(sys.argv[1]); out=sys.argv[2]
im=Image.open(d+'Horseman_Attack_Yellow.png').convert('RGBA').crop((k*320,0,k*320+320,320))
# убрать тень под конём (тёмная полупрозрачная) и пыль справа
px=im.load()
for y in range(320):
  for x in range(320):
    r,g,b,a=px[x,y]
    if a<200: px[x,y]=(0,0,0,0)
im=im.crop(im.getbbox())
W=236
s=W/max(im.size); im=im.resize((max(1,int(im.size[0]*s)),max(1,int(im.size[1]*s))),Image.NEAREST)
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
dark=(150,92,30); gold=(255,214,110); cream=(255,250,226)
g=Image.new('RGBA',im.size); gp=g.load(); ip=im.load()
for y in range(im.size[1]):
  for x in range(im.size[0]):
    r,gg,b,a=ip[x,y]
    if a==0: continue
    L=(0.3*r+0.59*gg+0.11*b)/255.0
    L=min(1,max(0,(L-0.12)/0.8))
    c=lerp(dark,gold,L/0.5) if L<0.5 else lerp(gold,cream,(L-0.5)/0.5)
    gp[x,y]=c+(255,)
cv=Image.new('RGBA',(256,256),(0,0,0,0))
ox=(256-g.size[0])//2; oy=(256-g.size[1])//2
cv.alpha_composite(g,(ox,oy))
a=cv.split()[3]
ol=a.filter(ImageFilter.MaxFilter(7))
glow=a.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.GaussianBlur(9))
base=Image.new('RGBA',(256,256),(0,0,0,0))
gl=Image.new('RGBA',(256,256),(255,230,110,0)); gl.putalpha(glow.point(lambda v:int(v*0.85)))
base.alpha_composite(gl)
o=Image.new('RGBA',(256,256),(92,52,14,0)); o.putalpha(ol)
base.alpha_composite(o)
base.alpha_composite(cv)
base.save(out)
prev=Image.new('RGBA',(512,256),(70,150,60,255)); prev.alpha_composite(base,(0,0)); prev.alpha_composite(base.resize((64,64),Image.LANCZOS),(320,96)); prev.save(out.replace('.png','_prev.png'))
