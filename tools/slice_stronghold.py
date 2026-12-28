# -*- coding: utf-8 -*-
# НАРЕЗКА НАБОРА Stronhold В СПРАЙТЫ КРЕПОСТИ (ТЗ 22.12.2026)
#   python -I tools/slice_stronghold.py [контрольный_лист.png]
# Источник — листы assets/environment/terrain/Stronhold (в раздачу не едут),
# результат — assets/environment/stronghold/<имя>.png: обрезка по непрозрачному,
# светлая подложка-тень листа снята. Размеры в метрах — scripts/fort/FortArt.gd
import os, sys
from PIL import Image, ImageDraw
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "environment", "terrain", "Stronhold")
DST = os.path.join(ROOT, "assets", "environment", "stronghold")
CUTS = {
 "1": {
  "wall_clean": (0,0,240,96), "wall_moss": (240,0,384,96), "wall_low": (240,112,384,192),
  "ruin_edge": (240,208,316,288), "ruin_breach": (326,208,530,290), "ruin_window": (240,302,384,386),
  "ruin_gap": (384,290,576,386), "tower_round": (96,104,192,290), "arcade_ruin": (288,386,576,482),
  "ruin_left": (0,488,90,578), "ruin_right": (110,488,192,578), "ruin_split": (240,498,384,578),
  "wall_vines": (0,578,192,672), "ruin_vines": (240,578,480,672), "palisade_broken": (384,498,480,578),
  "palisade": (576,386,768,482), "wall_bastion": (576,596,768,672) },
 "2": {
  "gate_old": (240,572,426,768), "keep_wall": (190,194,422,336), "watchtower": (640,190,732,386),
  "rubble_a": (480,400,576,480), "rubble_b": (288,508,384,578), "spike_pit": (14,194,176,324),
  "gate_closed": (384,2,576,168) },
 "3": {
  "paving": (0,0,192,288), "stairs": (36,480,156,672),
  "rock_big": (576,384,768,576), "rock_a": (192,480,290,576), "rock_b": (290,480,384,576), "rock_c": (384,480,480,576),
  "rock_d": (192,576,288,672) },
 "4": { "gargoyle_a": (484,146,574,288), "gargoyle_b": (584,92,670,242), "gargoyle_c": (680,92,768,242) },
 "tile-B-05": {
  "broken_a": (384,384,480,480), "broken_b": (480,384,576,480), "broken_c": (576,384,672,480), "broken_d": (672,384,768,480),
  "broken_e": (384,480,480,576), "broken_f": (480,480,576,576), "broken_g": (576,480,672,576), "broken_h": (672,480,768,576),
  "rubble_c": (480,192,576,290), "rubble_d": (576,192,672,290), "stones": (0,200,96,290),
  "campfire": (480,0,576,96), "barrels": (576,96,674,194), "torch": (730,288,768,386), "flag_torn": (112,0,142,96) },
 "tile-B-03": {
  "crossbow": (292,4,386,96), "stakes_a": (386,386,482,482), "stakes_b": (386,482,482,578), "stakes_c": (386,578,482,672),
  "fire_a": (484,576,524,672), "fire_b": (532,576,574,672), "fire_stone": (482,672,526,768), "fire_barrel": (686,194,754,290),
  "crate": (288,672,337,721), "banner_duo": (670,576,722,672), "flag_red": (724,576,768,672),
  "flag_green": (628,672,672,768), "flag_yellow": (578,672,628,768), "mantlet": (672,482,768,578) },
 "tile-B-02": {
  "hedgehog_a": (480,146,576,194), "hedgehog_b": (480,240,576,290), "hedgehog_c": (480,290,576,338), "spike_fence": (480,336,576,386) },
 "tile-B-01": { "citadel": (392,382,664,668) },
}
def is_shadow(p):
    r,g,b,a = p
    # подложка-тень набора: светло-серая без цвета, либо полупрозрачная
    return a < 128 or (abs(r-g) < 9 and abs(g-b) < 12 and r > 158)
def clean(im, drop, inner=True):
    px = im.load(); w,h = im.size
    if drop:
        # тень снимается только снаружи: заливка от прозрачного края
        st=[(x,y) for x in range(w) for y in (0,h-1)]+[(x,y) for y in range(h) for x in (0,w-1)]
        for y in range(h):
            for x in range(w):
                if px[x,y][3] < 40: st.append((x,y))
        seen=set()
        while st:
            x,y=st.pop()
            if (x,y) in seen or not (0<=x<w and 0<=y<h): continue
            seen.add((x,y))
            p=px[x,y]
            if p[3] >= 40 and not is_shadow(p): continue
            if p[3] >= 40: px[x,y]=(0,0,0,0)
            st += [(x+1,y),(x-1,y),(x,y+1),(x,y-1)]
    if drop and inner:
        # пятна подложки ВНУТРИ контура (между ног треножника, под кольями):
        # связный кусок почти одного светло-серого цвета крупнее 12 точек
        seen=set()
        for sy in range(h):
            for sx in range(w):
                p=px[sx,sy]
                if (sx,sy) in seen or p[3]<128 or not(150<p[0]<200 and abs(p[0]-p[1])<8 and 0<=p[2]-p[0]<18): continue
                q=[(sx,sy)]; seen.add((sx,sy)); pts=[]
                while q:
                    x,y=q.pop(); pts.append((x,y))
                    for n in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
                        if 0<=n[0]<w and 0<=n[1]<h and n not in seen:
                            c=px[n]
                            if c[3]>=128 and max(abs(c[i]-p[i]) for i in range(3))<7: seen.add(n); q.append(n)
                if len(pts)>12:
                    for x,y in pts: px[x,y]=(0,0,0,0)
    for y in range(h):
        for x in range(w):
            p=px[x,y]
            px[x,y] = (p[0],p[1],p[2],255) if p[3] >= 128 else (0,0,0,0)
    return im
def biggest(im, keep):
    # чужие обрезки соседней ячейки: куски мельче keep доли от крупнейшего у самой кромки
    px=im.load(); w,h=im.size; lab={}; comps=[]
    for sy in range(h):
        for sx in range(w):
            if px[sx,sy][3]==0 or (sx,sy) in lab: continue
            q=[(sx,sy)]; lab[(sx,sy)]=len(comps); pts=[]
            while q:
                x,y=q.pop(); pts.append((x,y))
                for dx in (-1,0,1):
                    for dy in (-1,0,1):
                        n=(x+dx,y+dy)
                        if 0<=n[0]<w and 0<=n[1]<h and n not in lab and px[n][3]>0:
                            lab[n]=lab[(sx,sy)]; q.append(n)
            comps.append(pts)
    if not comps: return im
    m=max(len(c) for c in comps)
    for c in comps:
        edge=any(x in (0,w-1) or y in (0,h-1) for x,y in c)
        if len(c) < 6 or (edge and len(c) < m*keep):
            for x,y in c: px[x,y]=(0,0,0,0)
    return im
NO_CLEAN={"paving","stairs"}
SHADOWED={"tile-B-03","tile-B-02","2","tile-B-05","tile-B-01"}
os.makedirs(DST, exist_ok=True)
out=[]
for sh,cs in CUTS.items():
    src=Image.open(os.path.join(SRC, sh+".png")).convert("RGBA")
    for nm,r in cs.items():
        im=src.crop(r)
        if nm not in NO_CLEAN:
            im=clean(im, sh in SHADOWED, sh != "tile-B-05")
            im=biggest(im, 0.12)
            bb=im.getbbox()
            if bb: im=im.crop(bb)
        if nm=="citadel":
            # Красные вымпелы стен читались бы флагом красного игрока — в серо-бурый
            q=im.load()
            for y in range(im.height):
                for x in range(im.width):
                    c=q[x,y]
                    if c[3] and c[0]-max(c[1],c[2])>38:
                        g=int(c[0]*0.42+c[1]*0.3+c[2]*0.1); q[x,y]=(g,int(g*0.94),int(g*0.86),255)
        im.save(os.path.join(DST, nm+".png"))
        out.append((nm,im))
        print("%-16s %4dx%-4d <- %s %s" % (nm, im.width, im.height, sh, r))
# ── ОДИНОЧНЫЙ АРБАЛЕТ БАШНИ: 16 НАПРАВЛЕНИЙ × (разряжен, заряжен) ────────────
# Спрайт набора смотрит «от камеры». Лук с ложем (строки до BOW_Y) вращается в
# плане вокруг барабана, барабан и ноги стоят. Кадр 128 px, ось — как у
# Ballista.PIVOT (24, 25) из 48; угол кадра k — k·22.5°, x вправо, z к камере
def crossbow_dirs():
    import math
    cb=dict(out)["crossbow"]; N=128; PX,PY=64.0,66.6; CX,CY=43.5,46.0; SQ=0.78; BOW_Y=44; BY=31.0   # BY — строка лука, что ложится на ось барабана
    w,h=cb.size; src=cb.load()
    def bow(loaded):
        b=Image.new("RGBA",(w,h),(0,0,0,0)); q=b.load()
        for y in range(0,BOW_Y+1):
            for x in range(w):
                if y>=41 and (x<36 or x>51): continue      # верх барабана — не лук
                q[x,y]=src[x,y]
        if not loaded:
            for y in range(0,41):
                for x in range(w):
                    if y<9 or (y>=27 and (x<35 or x>52)): q[x,y]=(0,0,0,0)
                    elif 42<=x<=45 and q[x,y][3]: q[x,y]=(62,42,44,255)
            for x in range(4,85):
                if x<38 or x>49:
                    q[x,27]=(214,196,160,255); q[x,28]=(28,18,24,255)
        return q
    sheet=Image.new("RGBA",(N*16,N*2),(0,0,0,0)); sp=sheet.load()
    for li in (0,1):
        q=bow(li==1)
        for k in range(16):
            a=math.tau*k/16+math.pi/2; ca,sa=math.cos(a),math.sin(a)
            for y in range(N):
                for x in range(N):
                    u=x+0.5-PX; v=y+0.5-PY; c=(0,0,0,0)
                    bx,by=int(math.floor(u+CX)),int(math.floor(v+CY))
                    if by>BOW_Y-3 and 0<=bx<w and 0<=by<h and (by>BOW_Y or bx<36 or bx>51): c=src[bx,by]
                    if (u/13.0)**2+((v-1.0)/7.0)**2<=1.0: c=(70,52,58,255)
                    vv=v/SQ; ru=u*ca+vv*sa; rv=(-u*sa+vv*ca)*SQ
                    sx,sy=int(math.floor(ru+CX)),int(math.floor(rv+BY))
                    if 0<=sx<w and 0<=sy<=BOW_Y and q[sx,sy][3]: c=q[sx,sy]
                    if c[3]: sp[k*N+x,li*N+y]=c
    sheet.save(os.path.join(DST,"crossbow_dirs.png")); return sheet
XB=crossbow_dirs()
if len(sys.argv) > 1:
    W=1560; x=y=6; rh=0
    sheet=Image.new("RGBA",(W,1500),(84,120,60,255)); d=ImageDraw.Draw(sheet)
    for nm,im in out:
        if x+im.width+8>W: x=6; y+=rh+16; rh=0
        sheet.alpha_composite(im,(x,y)); d.text((x,y+im.height+1),nm,fill=(255,255,255,255))
        x+=max(im.width,62)+8; rh=max(rh,im.height)
    sheet.crop((0,0,W,min(y+rh+20,1500))).save(sys.argv[1])
    bg=Image.new("RGBA",XB.size,(84,120,60,255)); bg.alpha_composite(XB); bg.save(sys.argv[1].replace(".png","_xbow.png"))
