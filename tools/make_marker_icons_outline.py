# Значки над отрядами, ЕДИНЫЙ СТИЛЬ ТЗ 20.11.2026: яркий жёлтый контур
# (кантик силуэта), внутри прозрачно, тонкий тёмный ободок снаружи — чтобы
# не сливаться с травой, и жёлтая вспышка-искра акцентом.
# Формы — те же, что в make_marker_icons.py (функции берутся оттуда).
# Запуск: python -I tools/make_marker_icons_outline.py [лист-превью.png]
#   →  assets/ui/markers/outline/*.png
import os, sys, math
from PIL import Image, ImageDraw, ImageFilter, ImageChops

HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, "make_marker_icons.py"), encoding="utf-8").read()
src = src.split("os.makedirs(DST")[0]          # только формы, без записи файлов
g = {"__file__": os.path.join(HERE, "make_marker_icons.py")}
exec(compile(src, "make_marker_icons.py", "exec"), g)
S, OUT = g["S"], g["OUT"]
DST = os.path.join(g["DST"], "outline")

YEL = (255, 214, 38)
HALO = (46, 30, 4)
RING = 58        # толщина жёлтого кантика на холсте 768 (≈15 px на 256)
HALO_W = 14      # тёмный ободок снаружи

def mask_of(im):
    return im.split()[3].point(lambda a: 255 if a > 40 else 0)

def odd(n):
    return n if n % 2 == 1 else n + 1

def ring(m):
    """Кантик силуэта: полоса внутрь от кромки (тонкие детали — сплошные)."""
    inner = m.filter(ImageFilter.MinFilter(odd(RING)))
    return ImageChops.subtract(m, inner)

def compose(parts, sparks=()):
    """parts — слои-формы; кантик у каждой свой, чтобы накрест читались обе."""
    yel = Image.new("L", (S, S), 0)
    sil = Image.new("L", (S, S), 0)
    for p in parts:
        m = mask_of(p)
        sil = ImageChops.lighter(sil, m)
        yel = ImageChops.lighter(yel, ring(m))
    for (cx, cy, r) in sparks:
        sp = Image.new("L", (S, S), 0)
        d = ImageDraw.Draw(sp)
        pts = []
        for i in range(8):
            a = math.pi / 4 * i - math.pi / 2
            rr = r if i % 2 == 0 else r * 0.28
            pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
        d.polygon(pts, fill=255)
        yel = ImageChops.lighter(yel, sp)
        sil = ImageChops.lighter(sil, sp)
    return finish(yel)

def finish(yel):
    # тёмный ободок — вокруг жёлтого (и снаружи силуэта, и по внутренней кромке)
    grow = yel.filter(ImageFilter.MaxFilter(odd(HALO_W)))
    halo = ImageChops.subtract(grow, yel)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(Image.new("RGBA", (S, S), HALO + (215,)), (0, 0), halo)
    out.paste(Image.new("RGBA", (S, S), YEL + (255,)), (0, 0), yel)
    return out

rot, sword, spear, arrow = g["rot"], g["sword"], g["spear"], g["arrow"]
shield, fist, horseman = g["shield"], g["fist"], g["horseman"]

def save(name, im):
    bb = im.getbbox()
    im = im.crop(bb)
    side = max(im.width, im.height)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    pad = Image.new("RGBA", (int(side * 1.06), int(side * 1.06)), (0, 0, 0, 0))
    pad.paste(sq, (int(side * 0.03), int(side * 0.03)))
    pad.resize((OUT, OUT), Image.LANCZOS).save(os.path.join(DST, name + ".png"))

# ТЗ 21.11.2026 (третье письмо, п. 6): искры-звёздочки у острий сняты —
# атака читается простыми скрещёнными мечами
os.makedirs(DST, exist_ok=True)
save("sword", compose([rot(sword(), -35)]))
save("swords_cross", compose([rot(sword(), 38), rot(sword(), -38)]))
save("spear", compose([rot(spear(), -35)]))
save("spears_cross", compose([rot(spear(), 36), rot(spear(), -36)]))
save("arrow", compose([rot(arrow(), -35)]))
save("arrows_cross", compose([rot(arrow(), 38), rot(arrow(), -38)]))

def shield_marked():
    """Щит «Защиты»: жёлтый кантик, крест внутри и две закрашенные четверти
    по диагонали (левая верхняя и правая нижняя), шахматкой."""
    m = mask_of(shield())
    yel = ring(m)
    inner = m.filter(ImageFilter.MinFilter(odd(RING)))
    cx, cy, cw, gap = 384, 330, 22, 26
    cr = Image.new("L", (S, S), 0)
    dc = ImageDraw.Draw(cr)
    dc.rectangle((cx - cw, 0, cx + cw, S), fill=255)
    dc.rectangle((0, cy - cw, S, cy + cw), fill=255)
    yel = ImageChops.lighter(yel, ImageChops.multiply(cr, inner))
    qd = Image.new("L", (S, S), 0)
    dq = ImageDraw.Draw(qd)
    dq.rectangle((0, 0, cx - cw - gap, cy - cw - gap), fill=255)
    dq.rectangle((cx + cw + gap, cy + cw + gap, S, S), fill=255)
    inner2 = inner.filter(ImageFilter.MinFilter(odd(gap * 2)))
    yel = ImageChops.lighter(yel, ImageChops.multiply(qd, inner2))
    return finish(yel)

save("shield", shield_marked())
def hand():
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    c = (255, 255, 255, 255)
    d.rounded_rectangle((300, 560, 468, 690), radius=14, fill=c)
    d.rounded_rectangle((262, 380, 506, 590), radius=36, fill=c)
    for i in range(4):
        x0 = 262 + i * 61
        d.rounded_rectangle((x0 + 4, 268, x0 + 58, 432), radius=26, fill=c)
    d.rounded_rectangle((236, 404, 430, 486), radius=36, fill=c)
    return im
save("fist", compose([fist(), hand()], [(640, 90, 90), (120, 120, 64)]))
# ТЗ 22.11.2026 п. 8: всадник — tools/make_marker_horseman_gold.py
# save("horseman", compose([horseman()], [(660, 110, 90)]))

NAMES = ["sword", "swords_cross", "spear", "spears_cross", "arrow", "arrows_cross", "shield", "fist", "horseman"]
if len(sys.argv) > 1:
    # Превью: на траве в натуральную величину (48 px) и крупно (128 px)
    sheet = Image.new("RGBA", (130 * len(NAMES), 190), (70, 150, 60, 255))
    for i, n in enumerate(NAMES):
        t = Image.open(os.path.join(DST, n + ".png"))
        big = t.resize((128, 128), Image.LANCZOS)
        sheet.paste(big, (i * 130, 0), big)
        sm = t.resize((48, 48), Image.LANCZOS)
        sheet.paste(sm, (i * 130 + 40, 136), sm)
    sheet.save(sys.argv[1])
print("ok")
