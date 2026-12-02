# Значки над отрядами (ТЗ 18.11.2026): один стиль — тёмный контур, сталь, золото.
# Запуск: python -I tools/make_marker_icons.py  →  assets/ui/markers/*.png
# Всадник — силуэт из ленты атаки самого юнита (кадр с копьём вперёд).
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 768            # холст рисования
OUT = 256          # холст файла
OL = (52, 30, 16, 255)
W = 16             # толщина контура на холсте рисования
STEEL = (218, 226, 234, 255)
STEEL_D = (160, 174, 190, 255)
GOLD = (243, 184, 52, 255)
GOLD_D = (205, 140, 30, 255)
WOOD = (156, 98, 50, 255)
WOOD_D = (120, 72, 36, 255)
RED = (214, 62, 48, 255)
BLUE = (44, 96, 196, 255)
WHITE = (238, 240, 246, 255)
FIRE = (242, 104, 28, 255)
FIRE_Y = (255, 206, 64, 255)
SKIN = (214, 128, 60, 255)
SKIN_L = (238, 162, 88, 255)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DST = os.path.join(ROOT, "assets", "ui", "markers")
HORSE = os.path.join(ROOT, "assets", "factions", "humans", "units", "new units", "Horseman",
    "Horseman Animations", "Horseman_Blue", "Horseman_Attack_Blue.png")

def layer():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))

def poly(d, pts, fill, w=W):
    d.polygon(pts, fill=fill)
    d.line(pts + [pts[0], pts[1]], fill=OL, width=w, joint="curve")

def rrect(d, box, r, fill, w=W):
    d.rounded_rectangle(box, radius=r, fill=fill, outline=OL, width=w)

def sword():
    im = layer(); d = ImageDraw.Draw(im)
    poly(d, [(384, 40), (420, 100), (420, 470), (348, 470), (348, 100)], STEEL)
    d.polygon([(384, 62), (410, 104), (410, 462), (384, 462)], fill=STEEL_D)
    rrect(d, (276, 462, 492, 512), 22, GOLD)
    rrect(d, (360, 506, 408, 640), 10, WOOD)
    d.ellipse((350, 628, 418, 696), fill=GOLD, outline=OL, width=W)
    return im

def spear():
    im = layer(); d = ImageDraw.Draw(im)
    rrect(d, (358, 170, 410, 744), 10, WOOD)
    d.rectangle((386, 186, 396, 730), fill=WOOD_D)
    poly(d, [(384, 16), (446, 130), (384, 216), (322, 130)], STEEL)
    d.polygon([(384, 42), (430, 130), (384, 194)], fill=STEEL_D)
    rrect(d, (346, 200, 422, 240), 8, GOLD)
    return im

def arrow():
    im = layer(); d = ImageDraw.Draw(im)
    rrect(d, (364, 150, 404, 660), 8, WOOD)
    poly(d, [(384, 30), (428, 150), (340, 150)], STEEL)
    d.polygon([(384, 54), (414, 142), (384, 142)], fill=STEEL_D)
    poly(d, [(372, 540), (316, 596), (316, 720), (372, 664)], RED)
    poly(d, [(396, 540), (452, 596), (452, 720), (396, 664)], RED)
    d.line([(372, 602), (316, 658)], fill=WHITE, width=14)
    d.line([(396, 602), (452, 658)], fill=WHITE, width=14)
    return im

def rot(im, deg):
    return im.rotate(deg, resample=Image.BICUBIC, center=(S / 2, S / 2))

def over(*ims):
    out = layer()
    for i in ims:
        out = Image.alpha_composite(out, i)
    return out

def shield():
    # ТЗ 19.11.2026: форма и узор щита рыцаря (Warrior_Guard): широкий, верх
    # чуть выгнут, бока круглятся в мягкий низ; четверти голубое/песок,
    # светлый обод
    import math
    pts = []
    for i in range(0, 61):                       # верхняя кромка — пологая дуга
        t = i / 60.0
        x = 150 + 468 * t
        y = 118 + 26 * (1 - (2 * t - 1) ** 2) * -1 + 26
        pts.append((x, y))
    for i in range(1, 41):                       # правый бок и низ — полуэллипс
        a_ = i / 40.0 * math.pi
        x = 384 + 234 * math.cos(a_ * 0.5) * (1 if True else 1)
        pts.append((x, 0))
    pts = pts[:61]
    side = []
    for i in range(0, 81):
        u = i / 80.0                             # 0 — правый верх, 1 — левый верх
        ang = u * math.pi
        x = 384 + 234 * math.cos(ang)
        y = 144 + 470 * math.sin(ang) ** 1.15
        side.append((x, y))
    outer = pts + side[1:-1]
    cx, cy, k = 384.0, 330.0, 0.84
    inner = [(cx + (x - cx) * k, cy + (y - cy) * k) for x, y in outer]
    im = layer(); d = ImageDraw.Draw(im)
    poly(d, outer, (236, 240, 244, 255))
    sand = (226, 196, 142, 255)
    sky = (58, 146, 196, 255)
    q = layer(); qd = ImageDraw.Draw(q)
    qd.rectangle((0, 0, 384, 330), fill=sand)
    qd.rectangle((384, 0, S, 330), fill=sky)
    qd.rectangle((0, 330, 384, S), fill=sky)
    qd.rectangle((384, 330, S, S), fill=sand)
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon(inner, fill=255)
    im.paste(q, (0, 0), m)
    d = ImageDraw.Draw(im)
    d.line(inner + [inner[0], inner[1]], fill=OL, width=10, joint="curve")
    d.line([(384, 150), (384, 560)], fill=OL, width=8)
    d.line([(196, 330), (572, 330)], fill=OL, width=8)
    return im

def fist():
    im = layer(); d = ImageDraw.Draw(im)
    flame = [(384, 20), (436, 150), (492, 76), (530, 236), (604, 160), (612, 330), (668, 290),
             (656, 480), (610, 612), (506, 712), (384, 736), (262, 712), (158, 612), (112, 480),
             (100, 290), (156, 330), (164, 160), (238, 236), (276, 76), (332, 150)]
    poly(d, flame, FIRE)
    cx, cy, k = 384.0, 470.0, 0.74
    d.polygon([(cx + (x - cx) * k, cy + (y - cy) * k) for x, y in flame], fill=FIRE_Y)
    rrect(d, (300, 560, 468, 690), 14, SKIN)            # запястье
    rrect(d, (262, 380, 506, 590), 36, SKIN)            # ладонь
    for i in range(4):                                   # пальцы
        x0 = 262 + i * 61
        rrect(d, (x0, 268, x0 + 62, 432), 26, SKIN_L)
    rrect(d, (236, 404, 430, 486), 36, SKIN_L)          # большой палец
    return im

def horseman():
    # ТЗ 19.11.2026: значок разгона — рыцарское копьё наперевес, остриём вперёд
    # (вправо-вверх): длинное древко, конический щиток-раструб у кисти, стальной
    # наконечник, вымпел у острия и полосы скорости позади. Прежний силуэт коня
    # из ленты атаки на 30 px сливался в пятно
    im = layer(); d = ImageDraw.Draw(im)
    # древко (рисуем стоймя, потом наклон 45°)
    poly(d, [(372, 150), (396, 150), (404, 470), (364, 470)], WOOD)
    d.polygon([(386, 160), (394, 160), (398, 462), (386, 462)], fill=WOOD_D)
    rrect(d, (356, 560, 412, 736), 14, WOOD)            # рукоять за щитком
    # щиток-раструб
    poly(d, [(384, 380), (470, 600), (298, 600)], GOLD)
    d.polygon([(384, 404), (450, 590), (384, 590)], fill=GOLD_D)
    # наконечник
    poly(d, [(384, 24), (418, 110), (400, 160), (368, 160), (350, 110)], STEEL)
    d.polygon([(384, 44), (406, 110), (392, 152), (384, 152)], fill=STEEL_D)
    # вымпел у острия — по ветру назад (влево)
    poly(d, [(366, 176), (366, 262), (230, 240), (290, 218), (230, 196)], RED)
    im = rot(im, -45)
    ln = layer(); d2 = ImageDraw.Draw(ln)
    for (x0, y0, ln_) in [(40, 520, 150), (80, 610, 180), (150, 690, 130)]:
        d2.rounded_rectangle((x0, y0, x0 + ln_, y0 + 26), radius=13, fill=WHITE, outline=OL, width=12)
    return over(ln, im)

def save(name, im):
    bb = im.getbbox()
    im = im.crop(bb)
    side = max(im.width, im.height)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    pad = Image.new("RGBA", (int(side * 1.06), int(side * 1.06)), (0, 0, 0, 0))
    pad.paste(sq, (int(side * 0.03), int(side * 0.03)))
    pad.resize((OUT, OUT), Image.LANCZOS).save(os.path.join(DST, name + ".png"))

def bang(fill, shade):
    # ТЗ 19.11.2026: аккуратный «!» — узкий клин и круглая точка, без «пуза»
    im = layer(); d = ImageDraw.Draw(im)
    poly(d, [(330, 70), (438, 70), (410, 470), (358, 470)], fill, w=20)
    d.polygon([(400, 92), (426, 92), (400, 452), (392, 452)], fill=shade)
    d.ellipse((322, 540, 446, 664), fill=fill, outline=OL, width=20)
    d.ellipse((394, 566, 428, 630), fill=shade)
    return im

def ask(fill, shade):
    # «?» — одна гладкая линия: дуга сверху, крюк вниз к центру, точка
    import math
    path = []
    for i in range(0, 41):
        t = math.radians(200 + i * 4.0)       # 200° … 360°: верх дуги
        path.append((384 + 120 * math.cos(t), 200 + 120 * math.sin(t)))
    for i in range(1, 25):
        t = math.radians(0 + i * 4.5)         # правый бок вниз
        path.append((384 + 120 * math.cos(t), 200 + 120 * math.sin(t)))
    lx, ly = path[-1]
    for i in range(1, 11):
        u = i / 10.0
        path.append((lx + (384 - lx) * u, ly + (440 - ly) * u))
    im = layer(); d = ImageDraw.Draw(im)
    d.line(path, fill=OL, width=96, joint="curve")
    for p_ in (path[0], path[-1]):
        d.ellipse((p_[0] - 48, p_[1] - 48, p_[0] + 48, p_[1] + 48), fill=OL)
    d.line(path, fill=fill, width=60, joint="curve")
    for p_ in (path[0], path[-1]):
        d.ellipse((p_[0] - 30, p_[1] - 30, p_[0] + 30, p_[1] + 30), fill=fill)
    d.ellipse((322, 540, 446, 664), fill=fill, outline=OL, width=20)
    return im

os.makedirs(DST, exist_ok=True)
save("sword", rot(sword(), -35))
save("swords_cross", over(rot(sword(), 38), rot(sword(), -38)))
save("spear", rot(spear(), -35))
save("spears_cross", over(rot(spear(), 36), rot(spear(), -36)))
save("arrow", rot(arrow(), -35))
save("arrows_cross", over(rot(arrow(), 38), rot(arrow(), -38)))
save("shield", shield())
save("fist", fist())
# ТЗ 22.11.2026 п. 8: всадник — золотой спрайт, tools/make_marker_horseman_gold.py
# save("horseman", horseman())
save("alert_white", bang((246, 247, 250, 255), (196, 202, 212, 255)))
save("stuck", ask((226, 56, 46, 255), (160, 30, 26, 255)))
NAMES = ["sword", "swords_cross", "spear", "spears_cross", "arrows_cross", "shield", "fist", "horseman", "alert_white", "stuck"]
sheet = Image.new("RGBA", (OUT * len(NAMES), OUT), (70, 150, 60, 255))
for i, n in enumerate(NAMES):
    t = Image.open(os.path.join(DST, n + ".png"))
    sheet.paste(t, (i * OUT, 0), t)
sheet.save(sys.argv[1] if len(sys.argv) > 1 else os.path.join(DST, "_sheet.png"))
print("ok")
