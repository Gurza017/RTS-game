# -*- coding: utf-8 -*-
"""Выборка текстов ИНТЕРФЕЙСА из полной выгрузки (tools/text_inventory.py).

    python -I tools/ui_texts.py [docs/GAME_TEXTS_ALL_<дата>.md]

Пишет docs/GAME_UI_TEXTS.md: только то, что игрок видит в панелях построек,
кузнице, бараках, у отрядов. Служебные строки, логи, меню, песочница,
загрузка, обучение — отброшены. Затем копию кладут в %USERPROFILE%\\Downloads.
"""
import io, re, sys, os, glob, collections

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8")
src = sys.argv[1] if len(sys.argv) > 1 else sorted(glob.glob("docs/GAME_TEXTS_ALL_*.md"))[-1]
lines = io.open(src, encoding="utf-8").read().splitlines()
SPLIT = re.compile(r"(?<!\\)\|")

rows = []          # (блок, ключ, файл, текст, где)
blk = ""
for l in lines:
    if l.startswith("## "):
        blk = l[3:].strip().strip("[]")
        continue
    if l.startswith("| ") and not l.startswith("| Ключ") and not l.startswith("|---"):
        c = [t.strip() for t in SPLIT.split(l)[1:-1]]
        if len(c) >= 4:
            rows.append((blk, c[0].strip("`"), c[1], c[2], c[3]))

UNIT_BLOCKS = ["Рабочие", "Копейщики", "Мечники/Рыцари", "Лучники", "Монахи",
               "Двуручники", "Всадники", "Катапульты"]
DROP_BLOCKS = ("Служебные", "Логика", "Песочница", "Главное меню", "Экран загрузки",
               "Конец партии", "Обучение", "Системные", "Счётчики", "Новое с", "Убрано с",
               "Не вошло", "Орда", "HUD: общие")
OLD = ("старые слоты", "старый вид", "Старые слоты", "возможно, не показыва", "не показывается")

def clean(t):
    t = t.strip()
    if t.startswith("`") and t.endswith("`"):
        t = t[1:-1]
    return t.replace("\\|", "|")

def cat_of(b, key, f, text, where):
    w = where
    if any(b.startswith(d) for d in DROP_BLOCKS):
        return None
    if any(o in w for o in OLD):
        return None
    if "forge_config.gd" in f and key.startswith("UNITS."):
        return "FORGE_NODE"
    if b == "Кузница":
        return "Кузница: окно и карточки"
    if b == "Башни и оборона":
        if re.search(r"[Бб]арак|[Сс]трелков", w):
            return "Бараки и здания найма"
        if re.search(r"крепост", w) and "башни/крепости" not in w:
            return "Крепость"
        return "Башни и оборона"
    if b in ("Постройки и экономика", "Рынок") or b in UNIT_BLOCKS and re.search(
            r"меню построек|Карточка постройки", w):
        if re.search(r"[Бб]арак|[Сс]трелков|Конюшн|Мастерск|найм|Найм|темп найма", w):
            return "Бараки и здания найма"
        if re.search(r"[Кк]репост|колокол|[Зз]амок|рыцар|улучшени[яе] замка", w):
            return "Крепость"
        if re.search(r"[Сс]клад|овцеферм|хозяйств|[Зз]агон", w):
            return "Склад и хозяйство"
        if re.search(r"[Бб]ашн|[Вв]ышк|баллист", w):
            return "Башни и оборона"
        return "Постройки"
    if b in UNIT_BLOCKS:
        if re.search(r"[Кк]репост", w):
            return "Крепость"
        if re.search(r"найм", w) or key.startswith("UNIT_TITLES"):
            return "Бараки и здания найма"
        return "Отряды / Улучшения"
    if b.startswith("Отряды"):
        return "Отряды / Улучшения"
    return None

ORDER = ["Кузница: окно и карточки", "Бараки и здания найма", "Крепость", "Склад и хозяйство",
         "Башни и оборона", "Постройки", "Отряды / Улучшения"]
cats = collections.OrderedDict((k, collections.OrderedDict()) for k in ORDER)
forge = collections.OrderedDict()     # вкладка → ячейка → {поле: текст}
TAB = {}
dropped = 0
for b, key, f, text, where in rows:
    c = cat_of(b, key, f, text, where)
    if c is None:
        dropped += 1
        continue
    if c == "FORGE_NODE":
        p = key.split(".")
        unit, cell, field = p[1], p[2], ".".join(p[3:]) or "?"
        m = re.search(r"вкладка «([^»]+)»", where)
        if m:
            TAB[unit] = m.group(1)
        d = forge.setdefault(unit, collections.OrderedDict()).setdefault(cell, collections.OrderedDict())
        d[field] = (d[field] + " / " if field in d else "") + clean(text)
        continue
    # группа внутри категории — «где показывается» без хвоста про шаблон
    grp = re.split(r"\. Шаблон|\[строка без", where)[0].strip().rstrip(".")
    # Человеческая подпись группы: без имён констант и служебных скобок
    grp = re.sub(r"^(HUD\.)?[A-Za-z_\.]+(\(\))?:\s*", "", grp)
    grp = re.sub(r"\s*\((ключ|аргумент|литерал|дубль)[^)]*\)", "", grp)
    grp = re.sub(r"\s*\([A-Za-z_\.]+( → [^)]*)?\)", "", grp)
    grp = re.sub(r"«[a-z_0-9]+»:?\s*", "", grp).replace("display_name", "имя")
    grp = (grp[:1].upper() + grp[1:]).strip()
    g = cats[c].setdefault(grp, [])
    t = clean(text)
    if t not in g:
        g.append(t)

def esc(t):
    return t.replace("|", "\\|")

out = []
out.append("# Тексты интерфейса игры — выборка")
out.append("")
out.append("Только то, что игрок видит в интерфейсе: кузница, бараки и найм, крепость, склад, башни, постройки, "
           "панели отрядов (приказы, стойки, ранги, знамёна). Служебные строки, логи, отладка, меню, настройки, "
           "песочница, экран загрузки и обучение убраны. Источник — полная выгрузка `%s`; собрано `tools/ui_texts.py`." % os.path.basename(src))
out.append("")
out.append("Как читать: `%d`, `%s`, `%.1f` — места, куда игра подставляет число или слово; `\\n` — перевод строки; "
           "`[color=…]…[/color]` — цветовая разметка, игрок её не видит.")
out.append("")
n_forge = sum(len(c) for u in forge.values() for c in u.values())
n_ui = sum(len(g) for c in cats.values() for g in c.values())
out.append("Всего текстов: **%d** (узлы кузницы — %d строк в %d вкладках, панели и карточки — %d)." % (
    n_forge + n_ui, n_forge, len(forge), n_ui))
out.append("")
out.append("## Оглавление")
out.append("")
out.append("1. Кузница — древо улучшений по вкладкам")
for i, k in enumerate(ORDER):
    out.append("%d. %s" % (i + 2, k))
out.append("")
out.append("## 1. Кузница — древо улучшений")
out.append("")
out.append("Ячейка: цифра — ряд древа (1 — нижний), буква — колонка (A–D).")
fields_seen = collections.Counter()
for unit, cells in forge.items():
    out.append("")
    out.append("### Вкладка «%s»" % TAB.get(unit, unit))
    out.append("")
    extra = []
    for cell, d in cells.items():
        for k in d:
            fields_seen[k] += 1
            if k not in ("name", "desc") and k not in extra:
                extra.append(k)
    NAMES = {"example": "Пример", "eg": "Пример", "note": "Примечание", "?": "Прочее"}
    head = ["Ячейка", "Название", "Эффект"] + [NAMES.get(k, k) for k in extra]
    out.append("| " + " | ".join(head) + " |")
    out.append("|" + "---|" * len(head))
    for cell in sorted(cells, key=lambda x: (x[:-1].zfill(2), x[-1])):
        d = cells[cell]
        r = [cell.upper(), esc(d.get("name", "")), esc(d.get("desc", ""))] + [esc(d.get(k, "")) for k in extra]
        out.append("| " + " | ".join(r) + " |")
for i, k in enumerate(ORDER):
    out.append("")
    out.append("## %d. %s" % (i + 2, k))
    for grp, texts in cats[k].items():
        out.append("")
        out.append("**%s**" % grp)
        out.append("")
        for t in texts:
            out.append("- %s" % t)
res = "\n".join(out) + "\n"
io.open("docs/GAME_UI_TEXTS.md", "w", encoding="utf-8", newline="\n").write(res)
print("строк в выгрузке", len(rows), "взято", n_forge + n_ui, "отброшено", dropped)
print("поля узлов кузницы:", dict(fields_seen))
for k in ORDER:
    print("  %-28s групп %3d текстов %4d" % (k, len(cats[k]), sum(len(g) for g in cats[k].values())))
print("вкладки кузницы:", [(TAB.get(u, u), len(c)) for u, c in forge.items()])
