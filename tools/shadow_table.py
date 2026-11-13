# Таблица центровки впечатанной тени (ТЗ 03.11.2026, четвёртое письмо):
# по каждому листу бойца — центр корпуса (медиана по кадрам и строкам центра
# самого длинного непрозрачного отрезка строки: оружие тонкое и в него не
# попадает) и эллипс нарисованной художником тени (полупрозрачные пиксели).
# Запуск: python -I tools/shadow_table.py scripts/units/shadow_table.gd
import sys, os, glob, statistics as st
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def frame_info(a, x0, fw, H):
    rows = {}
    sx = []; sy = []
    for y in range(H):
        run_best = (0, 0, 0); run_s = -1
        for x in range(x0, x0 + fw + 1):
            v = a[x, y] if x < x0 + fw else 0
            if v >= 128:
                if run_s < 0: run_s = x
            else:
                if run_s >= 0:
                    ln = x - run_s
                    if ln > run_best[0]: run_best = (ln, run_s, x - 1)
                    run_s = -1
                if 0 < v < 128 and x < x0 + fw:
                    sx.append(x - x0); sy.append(y)
        if run_best[0] > 0:
            rows[y] = run_best
    return rows, sx, sy

def analyse(path):
    im = Image.open(path).convert('RGBA')
    W, H = im.size
    if H <= 0 or W % H != 0:
        return None
    n = W // H; fw = H
    a = im.getchannel('A').load()
    cents = []; SX = []; SY = []
    for f in range(n):
        rows, sx, sy = frame_info(a, f * fw, fw, H)
        if not rows:
            continue
        if len(sy) < 6:
            continue
        # Полоса корпуса — НАД ТЕНЬЮ, а не по габариту рисунка: копьё в выпаде
        # уходит ниже ступней, и «нижняя часть рисунка» оказывалась древком
        s0, s1 = min(sy), max(sy)
        band = [y for y in rows if s0 - 2.5 * (s1 - s0 + 1) <= y <= s1 and rows[y][0] >= 4]
        if not band:
            continue
        cents.append(st.median([(rows[y][1] + rows[y][2]) * 0.5 - f * fw for y in band]))
        SX += sx; SY += sy
    if not cents or len(SX) < 12:
        return None
    # Эллипс тени: строки и столбцы по перцентилям (одиночный выброс не раздувает)
    SX.sort(); SY.sort()
    def pc(v, q): return v[min(len(v) - 1, max(0, int(q * (len(v) - 1))))]
    x0, x1 = pc(SX, 0.005), pc(SX, 0.995)
    y0, y1 = pc(SY, 0.005), pc(SY, 0.995)
    cx = st.median(cents) + 0.5
    return (cx / fw, (y0 + y1 + 1) * 0.5 / H, (x1 - x0 + 1) * 0.5 / fw, (y1 - y0 + 1) * 0.5 / H,
            ((x0 + x1 + 1) * 0.5 - cx) )

def fig_centre(path):
    # Центр ФИГУРЫ кадра 0 для тени тела: центр масс после эрозии крестом
    # (тонкое древко и тетива выпадают). Доли кадра от центра.
    im = Image.open(path).convert('RGBA')
    W, H = im.size
    if H <= 0 or W % H != 0:
        return None
    a = im.getchannel('A').load()
    E = 4 if H >= 256 else 3
    def op(x, y):
        return 0 <= x < H and 0 <= y < H and a[x, y] > 127
    sx = sy = n = 0
    for y in range(0, H, 2):
        for x in range(0, H, 2):
            if op(x, y) and op(x - E, y) and op(x + E, y) and op(x, y - E) and op(x, y + E):
                sx += x; sy += y; n += 1
    if n < 8:
        return None
    return ((sx / n + 1.0) / H - 0.5, (sy / n + 1.0) / H - 0.5)

def main():
    sys.stdout = open(sys.argv[1], 'w', encoding='utf-8', newline=chr(10))
    out = []
    figs = []
    for p in sorted(glob.glob(os.path.join(ROOT, 'assets', 'factions', '**', '*.png'), recursive=True)):
        rel = 'res://' + os.path.relpath(p, ROOT).replace(os.sep, '/')
        low = rel.lower()
        if any(k in low for k in ('/icons/', '/buildings/', 'effect', 'arrow', 'avatar', 'banner', 'projectile')):
            continue
        r = analyse(p)
        if r is None:
            continue
        out.append((rel, r))
        fc = fig_centre(p)
        if fc is not None:
            figs.append((rel, fc))
    print('extends RefCounted')
    print('')
    print('## СГЕНЕРИРОВАНО tools/shadow_table.py — руками не править.')
    print('## Лист → [центр корпуса u, центр тени v, полуось u, полуось v] в долях КАДРА.')
    print('## Тень, впечатанная в арт, рисуется эллипсом с этим центром (mm_unit_sprite, shadow_ell).')
    print('const TABLE := {')
    for rel, r in out:
        print('\t"%s": Vector4(%.4f, %.4f, %.4f, %.4f),  # сдвиг %.1f px' % (rel, r[0], r[1], r[2], r[3], -r[4]))
    print('}')
    print('')
    print('## Лист → центр ФИГУРЫ кадра 0 от центра кадра (доли): тень тела (CorpseRenderer._fig_uv)')
    print('const FIG := {')
    for rel, fc in figs:
        print('	"%s": Vector2(%.4f, %.4f),' % (rel, fc[0], fc[1]))
    print('}')

main()
