# Курсор-нож рабочего над овцефермой/овцой/тушей (ТЗ 18.11.2026).
# Запуск: python -I tools/make_knife_cursor.py → assets/ui/cursors/knife.png
# Остриё — вверху справа (CursorArt зеркалит нож сам, точка клика — остриё).
import os, sys
from PIL import Image, ImageDraw

S = 512
OUT = 52
OL = (40, 24, 14, 255)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DST = os.path.join(ROOT, "assets", "ui", "cursors")

im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(im)
W = 20
# Клинок остриём вверх: обух прямой слева, брюшко изогнуто справа
blade = [(236, 24), (262, 60), (286, 120), (296, 200), (296, 300), (216, 300), (216, 90)]
d.polygon(blade, fill=(226, 232, 240, 255))
d.polygon([(256, 80), (280, 130), (288, 200), (288, 294), (262, 294)], fill=(168, 180, 196, 255))
d.line(blade + [blade[0], blade[1]], fill=OL, width=W, joint="curve")
d.line([(232, 70), (232, 280)], fill=(255, 255, 255, 255), width=8)
# Больстер и рукоять с заклёпками
d.rounded_rectangle((194, 288, 318, 350), radius=14, fill=(243, 184, 52, 255), outline=OL, width=15)
d.rounded_rectangle((218, 340, 294, 492), radius=26, fill=(156, 98, 50, 255), outline=OL, width=W)
d.rectangle((262, 344, 276, 470), fill=(120, 72, 36, 255))
for y in (372, 436):
    d.ellipse((243, y - 11, 265, y + 11), fill=(243, 204, 110, 255), outline=OL, width=5)
im = im.rotate(-45, resample=Image.BICUBIC, center=(S / 2, S / 2))
im = im.crop(im.getbbox())
side = max(im.size)
sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
os.makedirs(DST, exist_ok=True)
sq.resize((OUT, OUT), Image.LANCZOS).save(os.path.join(DST, "knife.png"))
if len(sys.argv) > 1:
    big = sq.resize((OUT * 6, OUT * 6), Image.NEAREST)
    bg = Image.new("RGBA", big.size, (70, 150, 60, 255))
    bg.paste(big, (0, 0), big)
    bg.save(sys.argv[1])
print("ok")
