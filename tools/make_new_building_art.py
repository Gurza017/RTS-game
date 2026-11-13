# -*- coding: utf-8 -*-
"""Спрайты Конюшни и Осадной мастерской (ТЗ 09.11.2026, второе письмо) —
по одному на цвет стороны.

Основа — Стрелковая того же цвета (навес с черепицей стороны, огороженный
двор, дом с дверью): обводка, дерево и цвет стороны совпадают с паком сами.
Мишени под навесом стираются стеной, на их место и во двор рисуется своё:

  Конюшня — два стойла с полудверцами и сеном под навесом, во дворе
            поилка и тюк сена.
  Мастерская — стойка с инструментом и штабель брёвен под навесом, во
            дворе катапульта цвета стороны (кадр ленты IdleWithStone
            из new units, уменьшенный), щепа и чурбак.

Холст 192x256 как у бараков, низ рисунка на прежней высоте. Запуск:
    python -I tools/make_new_building_art.py
"""
from PIL import Image, ImageDraw
import os

HERE = os.path.dirname(os.path.abspath(__file__))
BLD = os.path.join(HERE, "..", "assets", "factions", "humans", "buildings")
CAT = os.path.join(HERE, "..", "assets", "factions", "humans", "units", "new units",
                   "Catapult", "Catapult Animations")
COLORS = ["Blue", "Red", "Black", "Purple", "Yellow"]
INK = (22, 28, 46, 255)
WOOD = (141, 104, 87, 255)
WOOD_L = (189, 138, 89, 255)
WOOD_D = (104, 82, 78, 255)
WOOD_DD = (76, 58, 60, 255)
HAY = (236, 200, 96, 255)
HAY_D = (196, 150, 64, 255)
WATER = (86, 140, 196, 255)
WATER_L = (140, 190, 230, 255)
IRON = (150, 156, 170, 255)
IRON_D = (96, 100, 116, 255)
SHADOW = (0, 0, 0, 70)
CLEAR = (0, 0, 0, 0)


def base(col):
    return Image.open(os.path.join(BLD, "%s Buildings" % col, "Archery.png")).convert("RGBA")


def wipe_targets(img):
    """Стирает мишени и стрелы: стена из досок под навесом, двор под ними пуст."""
    d = ImageDraw.Draw(img)
    # стена под навесом — вертикальные доски
    d.rectangle([24, 124, 99, 164], fill=WOOD)
    for x in range(24, 100, 7):
        d.line([(x, 124), (x, 164)], fill=WOOD_D)
        d.line([(x + 1, 124), (x + 1, 164)], fill=WOOD_L)
    d.line([(24, 164), (99, 164)], fill=INK)
    # стрелы под мишенями (лежали на траве ниже стены)
    for y in range(165, 172):
        for x in range(24, 100):
            img.putpixel((x, y), CLEAR)


def shadow(img, box):
    sh = Image.new("RGBA", img.size, CLEAR)
    ImageDraw.Draw(sh).ellipse(box, fill=SHADOW)
    img.alpha_composite(sh)


def hay_bale(d, x0, y0, x1, y1):
    d.rectangle([x0, y0, x1, y1], fill=HAY, outline=INK)
    for y in range(y0 + 3, y1, 4):
        d.line([(x0 + 1, y), (x1 - 1, y)], fill=HAY_D)
    d.line([(x0 + (x1 - x0) // 3, y0 + 1), (x0 + (x1 - x0) // 3, y1 - 1)], fill=WOOD_D)
    d.line([(x0 + 2 * (x1 - x0) // 3, y0 + 1), (x0 + 2 * (x1 - x0) // 3, y1 - 1)], fill=WOOD_D)


def stable(col):
    img = base(col)
    wipe_targets(img)
    d = ImageDraw.Draw(img)
    # два стойла: тёмный проём, полудверца, сено в глубине
    for x0 in (30, 64):
        d.rectangle([x0, 128, x0 + 28, 163], fill=WOOD_DD, outline=INK)
        for i in range(6):
            d.line([(x0 + 4 + i * 4, 140), (x0 + 2 + i * 4, 150)], fill=HAY_D)
        d.rectangle([x0, 148, x0 + 28, 163], fill=WOOD_L, outline=INK)
        d.line([(x0 + 1, 155), (x0 + 27, 155)], fill=WOOD_D)
        d.line([(x0 + 2, 150), (x0 + 26, 161)], fill=WOOD_D)
        d.line([(x0 + 2, 161), (x0 + 26, 150)], fill=WOOD_D)
    # поилка во дворе
    shadow(img, [26, 186, 72, 200])
    d.rectangle([30, 180, 68, 194], fill=WOOD, outline=INK)
    d.rectangle([33, 181, 65, 186], fill=WATER)
    d.line([(35, 182), (50, 182)], fill=WATER_L)
    d.line([(30, 189), (68, 189)], fill=WOOD_D)
    # тюк сена
    shadow(img, [72, 198, 100, 210])
    hay_bale(d, 76, 186, 98, 204)
    return img


def catapult_frame(col):
    p = os.path.join(CAT, "Catapult_%s" % col, "Catapult_IdleWithStone_%s.png" % col)
    sheet = Image.open(p).convert("RGBA")
    fh = sheet.height
    fr = sheet.crop((0, 0, fh, fh))
    bb = fr.getbbox()
    fr = fr.crop(bb)
    k = 66.0 / fr.width
    return fr.resize((max(1, int(fr.width * k)), max(1, int(fr.height * k))), Image.NEAREST)


def workshop(col):
    img = base(col)
    wipe_targets(img)
    d = ImageDraw.Draw(img)
    # стойка с инструментом: пила, молот, клещи
    d.rectangle([30, 130, 60, 160], fill=WOOD_D, outline=INK)
    d.line([(31, 136), (59, 136)], fill=WOOD_L)
    d.polygon([(34, 140), (48, 140), (48, 146), (34, 148)], fill=IRON, outline=INK)
    d.rectangle([48, 140, 52, 146], fill=WOOD_L, outline=INK)
    d.line([(36, 150), (36, 158)], fill=WOOD_L, width=2)
    d.rectangle([33, 148, 40, 151], fill=IRON_D, outline=INK)
    d.line([(46, 150), (52, 158)], fill=IRON_D, width=2)
    d.line([(52, 150), (46, 158)], fill=IRON_D, width=2)
    # штабель брёвен
    for i, (x, y) in enumerate(((66, 152), (78, 152), (90, 152), (72, 142), (84, 142), (78, 132))):
        d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=WOOD_L, outline=INK)
        d.ellipse([x - 3, y - 3, x + 3, y + 3], outline=WOOD_D)
    # катапульта во дворе — за передним забором
    cf = catapult_frame(col)
    bx = 62 - cf.width // 2
    by = 212 - cf.height
    shadow(img, [bx + 4, 204, bx + cf.width - 2, 216])
    img.alpha_composite(cf, (bx, by))
    # чурбак со щепой
    shadow(img, [16, 196, 34, 204])
    d.rectangle([19, 188, 31, 200], fill=WOOD_L, outline=INK)
    d.ellipse([19, 185, 31, 191], fill=HAY_D, outline=INK)
    for x, y in ((36, 200), (40, 203), (14, 203)):
        d.line([(x, y), (x + 3, y - 1)], fill=WOOD_L)
    return img


def main():
    for col in COLORS:
        out = os.path.join(BLD, "%s Buildings" % col)
        stable(col).save(os.path.join(out, "Stable.png"))
        workshop(col).save(os.path.join(out, "SiegeWorkshop.png"))
        print("ok", col)


if __name__ == "__main__":
    main()
