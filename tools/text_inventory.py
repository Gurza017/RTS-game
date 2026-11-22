# -*- coding: utf-8 -*-
"""Инвентаризация всех внутриигровых текстов.

Запуск:  python -I tools/text_inventory.py [--dump КАТАЛОГ]

Что делает:
  1. Вынимает все строковые литералы из .gd / .cs / .tscn / .tres / .json /
     .csv / .cfg (+ project.godot) проекта, кроме каталогов EXCLUDE_DIRS;
     комментарии отбрасываются разбором (а не регуляркой), литералы внутри
     print()/push_warning()/push_error()/GD.Print() и т.п. помечаются как
     отладочные и в инвентарь не идут.
  2. Сверяет литералы с кириллицей с таблицами прошлой инвентаризации
     (docs/TEXT_INVENTORY_2026-11-15.md): обновляет номера строк, находит
     убранные и новые.
  3. Пишет docs/GAME_TEXTS_ALL_2026-11-16.md и .txt.
  4. Печатает счётчики: «литералов в коде N, в итоговом файле M, не
     разнесено K».

Игровые файлы скрипт только читает.
"""
import io
import os
import re
import sys
from collections import defaultdict, Counter, OrderedDict

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD_MD = os.path.join(ROOT, "docs", "TEXT_INVENTORY_2026-11-15.md")
OUT_MD = os.path.join(ROOT, "docs", "GAME_TEXTS_ALL_2026-11-16.md")
OUT_TXT = os.path.join(ROOT, "docs", "GAME_TEXTS_ALL_2026-11-16.txt")
OLD_DATE = "15.11"
NEW_DATE = "16.11"
NEW_TAG = "[новое 16.11]"
NOCYR_TAG = "[строка без кириллицы]"

EXCLUDE_DIRS = ("docs", "tools", "addons", ".godot", "logs", "_trash", ".git",
                ".claude", ".vscode", "voice_models", "__pycache__", ".import")
EXCLUDE_PREFIXES = ("qa_", "data_")
EXTS = (".gd", ".cs", ".tscn", ".tres", ".json", ".csv", ".cfg", ".godot",
        ".translation", ".po")

CYR = re.compile("[Ѐ-ӿ]")
DEBUG_CALLS_GD = {"print", "prints", "printt", "printerr", "printraw",
                  "print_rich", "print_debug", "print_verbose", "push_warning",
                  "push_error", "assert"}
DEBUG_CALLS_CS = re.compile(
    r"^(GD\.(Print\w*|PushWarning|PushError)|Console\.\w+|Debug\.\w+)$")


class Lit(object):
    __slots__ = ("file", "line", "text", "cyr", "debug", "func", "decl",
                 "keys", "code", "end_col", "order", "is_key", "calls")

    def __init__(self):
        self.debug = False
        self.func = None
        self.decl = None
        self.keys = ()
        self.code = ""
        self.end_col = 0
        self.is_key = False
        self.calls = ()


def disp(text):
    """Литерал в том виде, в каком он лежит в таблице."""
    return (text.replace("\r", "").replace("\n", "\\n").replace("|", "\\|")
            .replace("`", "'"))


# ---------------------------------------------------------------- GDScript

RE_FUNC = re.compile(r"^(\s*)(?:static\s+)?func\s+(\w+)")
RE_DECL = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:static\s+)?(?:const|var)\s+(\w+)")
RE_LOCAL = re.compile(r"^\s+(?:const|var)\s+(\w+)")
RE_IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def scan_gd(rel, src):
    out = []
    lines = src.split("\n")
    n = len(src)
    i = 0
    line = 1
    stack = []          # [kind, callee, key, value_pos]
    prev = ("", "")     # (тип, значение) прошлого значимого токена
    func = None
    decl = None
    local = None
    at_line_start = True
    while i < n:
        c = src[i]
        if at_line_start:
            at_line_start = False
            if not stack:
                ln = lines[line - 1]
                m = RE_FUNC.match(ln)
                if m:
                    func = m.group(2)
                    decl = None
                    local = None
                else:
                    m = RE_DECL.match(ln)
                    if m:
                        decl = m.group(1)
                        func = None
                        local = None
                    else:
                        m = RE_LOCAL.match(ln)
                        if m:
                            local = m.group(1)
        if c == "\n":
            line += 1
            i += 1
            at_line_start = True
            continue
        if c in " \t\r\\":
            i += 1
            continue
        if c == "#":
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        # строка
        q = None
        j = i
        if c in "\"'":
            q = c
        elif c in "r&^$%" and i + 1 < n and src[i + 1] in "\"'":
            # r"..." &"..." ^"..." $"..." %"..."  (% — только как префикс имени узла)
            if c != "%" or prev[0] in ("", "op"):
                q = src[i + 1]
                j = i + 1
        if q is not None:
            triple = src.startswith(q * 3, j)
            ql = 3 if triple else 1
            k = j + ql
            start_line = line
            while k < n:
                ch = src[k]
                if ch == "\\":
                    if k + 1 < n and src[k + 1] == "\n":
                        line += 1
                    k += 2
                    continue
                if ch == "\n":
                    line += 1
                    if not triple:
                        break
                if ch == q and (not triple or src.startswith(q * 3, k)):
                    break
                k += 1
            text = src[j + ql:k]
            end = k + ql
            L = Lit()
            L.file = rel
            L.line = start_line
            L.text = text
            L.cyr = bool(CYR.search(text))
            L.func = func
            L.decl = decl if func is None else local
            L.calls = tuple(f[1] for f in stack if f[0] == "(" and f[1])
            L.debug = any(cn in DEBUG_CALLS_GD for cn in L.calls)
            L.keys = tuple(f[2] for f in stack if f[0] == "{" and f[3] and f[2])
            L.code = lines[start_line - 1].strip()
            # хвост строки кода после литерала — для подстановок шаблона
            eol = src.find("\n", end)
            L.end_col = end
            L.order = len(out)
            rest = src[end:(n if eol < 0 else eol)]
            L.code = (L.code, rest)
            # ключ словаря?
            m = re.match(r"\s*:", src[end:end + 8])
            if m and stack and stack[-1][0] == "{" and not stack[-1][3]:
                L.is_key = True
            out.append(L)
            prev = ("str", text)
            i = end
            continue
        m = RE_IDENT.match(src, i)
        if m:
            prev = ("id", m.group(0))
            i = m.end()
            continue
        if c.isdigit():
            m = re.compile(r"[0-9][0-9A-Za-z_.]*").match(src, i)
            prev = ("num", m.group(0))
            i = m.end()
            continue
        if c == "(":
            stack.append(["(", prev[1] if prev[0] == "id" else "", None, False])
        elif c == "[":
            stack.append(["[", "", None, False])
        elif c == "{":
            stack.append(["{", "", None, False])
        elif c in ")]}":
            if stack:
                stack.pop()
            prev = ("close", c)
            i += 1
            continue
        elif c == ":" and stack and stack[-1][0] == "{":
            if prev[0] in ("str", "id", "num"):
                stack[-1][2] = prev[1]
            stack[-1][3] = True
        elif c == "=" and stack and stack[-1][0] == "{" and not stack[-1][3] \
                and prev[0] == "id":
            # Lua-стиль словаря {key = value}
            stack[-1][2] = prev[1]
            stack[-1][3] = True
        elif c == "," and stack and stack[-1][0] == "{":
            stack[-1][3] = False
        prev = ("op", c)
        i += 1
    return out


# ---------------------------------------------------------------------- C#

def scan_cs(rel, src):
    out = []
    lines = src.split("\n")
    n = len(src)
    i = 0
    line = 1
    stack = []
    chain = ""
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if c == "/" and src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if c == "/" and src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            line += src.count("\n", i, j)
            i = j
            continue
        if c == "'":
            j = i + 1
            while j < n and src[j] != "'" and src[j] != "\n":
                j += 2 if src[j] == "\\" else 1
            i = j + 1
            continue
        verb = False
        j = i
        if c in "@$":
            k = i
            while k < n and src[k] in "@$":
                if src[k] == "@":
                    verb = True
                k += 1
            if k < n and src[k] == '"':
                j = k
                c = '"'
        if c == '"':
            raw3 = src.startswith('"""', j)
            start_line = line
            if raw3:
                k = src.find('"""', j + 3)
                k = n if k < 0 else k
                text = src[j + 3:k]
                end = k + 3
            else:
                k = j + 1
                while k < n:
                    ch = src[k]
                    if verb:
                        if ch == '"':
                            if k + 1 < n and src[k + 1] == '"':
                                k += 2
                                continue
                            break
                    else:
                        if ch == "\\":
                            k += 2
                            continue
                        if ch == '"' or ch == "\n":
                            break
                    k += 1
                text = src[j + 1:k]
                end = k + 1
            line += src.count("\n", j, min(end, n))
            L = Lit()
            L.file = rel
            L.line = start_line
            L.text = text
            L.cyr = bool(CYR.search(text))
            L.calls = tuple(f for f in stack if f)
            L.debug = any(DEBUG_CALLS_CS.match(f) for f in L.calls)
            eol = src.find("\n", end)
            L.code = (lines[start_line - 1].strip(), src[end:(n if eol < 0 else eol)])
            L.order = len(out)
            out.append(L)
            chain = ""
            i = end
            continue
        m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(?:\s*\.\s*[A-Za-z_][A-Za-z0-9_]*)*").match(src, i)
        if m:
            chain = re.sub(r"\s+", "", m.group(0))
            i = m.end()
            continue
        if c == "(":
            stack.append(chain)
        elif c == ")":
            if stack:
                stack.pop()
        if c not in " \t\r":
            chain = ""
        i += 1
    return out


# ------------------------------------------------------- tscn/tres/cfg/json

RE_DQ = re.compile(r'"((?:[^"\\\n]|\\.)*)"')


def scan_plain(rel, src, comment=None):
    out = []
    section = None
    for ln_no, ln in enumerate(src.split("\n"), 1):
        s = ln.strip()
        if comment and s.startswith(comment):
            continue
        if s.startswith("[") and s.endswith("]"):
            section = s
        for m in RE_DQ.finditer(ln):
            L = Lit()
            L.file = rel
            L.line = ln_no
            L.text = m.group(1)
            L.cyr = bool(CYR.search(L.text))
            L.decl = ln[:m.start()].strip().rstrip("=:( ,").strip() or section
            L.code = (s, ln[m.end():])
            L.order = len(out)
            out.append(L)
    return out


def scan_csv(rel, src):
    out = []
    for ln_no, ln in enumerate(src.split("\n"), 1):
        for cell in ln.split(","):
            if CYR.search(cell):
                L = Lit()
                L.file = rel
                L.line = ln_no
                L.text = cell.strip().strip('"')
                L.cyr = True
                L.code = (ln.strip(), "")
                L.order = len(out)
                out.append(L)
    return out


def walk_project():
    files = []
    for dp, dn, fn in os.walk(ROOT):
        rel_dir = os.path.relpath(dp, ROOT).replace("\\", "/")
        if rel_dir == ".":
            dn[:] = [d for d in dn if d not in EXCLUDE_DIRS
                     and not d.startswith(EXCLUDE_PREFIXES)]
        else:
            dn[:] = [d for d in dn if d not in EXCLUDE_DIRS]
        for f in fn:
            if f.lower().endswith(EXTS):
                rel = f if rel_dir == "." else rel_dir + "/" + f
                files.append(rel)
    files.sort()
    return files


def extract_all():
    lits = []
    stats = Counter()
    for rel in walk_project():
        ext = os.path.splitext(rel)[1].lower()
        try:
            with open(os.path.join(ROOT, rel), "r", encoding="utf-8-sig") as fh:
                src = fh.read()
        except UnicodeDecodeError:
            stats["не utf-8: " + rel] += 1
            continue
        src = src.replace("\r\n", "\n")
        if ext == ".gd":
            got = scan_gd(rel, src)
        elif ext == ".cs":
            got = scan_cs(rel, src)
        elif ext in (".tscn", ".tres", ".cfg", ".godot"):
            got = scan_plain(rel, src, ";")
        elif ext == ".csv":
            got = scan_csv(rel, src)
        else:
            got = scan_plain(rel, src)
        stats["файлов " + ext] += 1
        stats["кириллических литералов " + ext] += sum(1 for g in got if g.cyr)
        lits.extend(got)
    return lits, stats


# --------------------------------------------------- прошлая инвентаризация

RE_ROW = re.compile(r"^\| (.*?) \| ([^|`]+?):(\d+) \| `(.*)` \| (.*) \|$")


class Old(object):
    __slots__ = ("block", "key", "file", "line", "text", "where", "lit", "seq")


def parse_old():
    rows = []
    block = None
    tail = []          # «хвост» документа после таблиц (разнобой и пр.)
    excluded = OrderedDict()
    in_tail = False
    with open(OLD_MD, "r", encoding="utf-8") as fh:
        for ln in fh:
            ln = ln.rstrip("\n")
            if ln.startswith("## "):
                if ln.startswith("## ["):
                    block = ln[4:].rstrip("]")
                    in_tail = False
                else:
                    block = None
                    in_tail = ln.startswith("## Замеченный") or ln.startswith("## Что не")
            if in_tail:
                tail.append(ln)
                continue
            if block is None:
                continue
            m = RE_ROW.match(ln)
            if m:
                o = Old()
                o.block = block
                o.key = m.group(1)
                o.file = m.group(2).strip()
                o.line = int(m.group(3))
                o.text = m.group(4)
                o.where = m.group(5)
                o.lit = None
                o.seq = len(rows)
                rows.append(o)
            else:
                m = re.match(r"^\| (\S+) \| (\d+) \|$", ln)
                if m and block.startswith("Не вошло"):
                    excluded[m.group(1)] = int(m.group(2))
    return rows, excluded, tail


def match_rows(rows, lits):
    """Пара «вчерашняя строка таблицы → сегодняшний литерал»."""
    by_file_new = defaultdict(list)
    for L in lits:
        by_file_new[L.file].append(L)
    by_file_old = defaultdict(list)
    for o in rows:
        by_file_old[o.file].append(o)
    used = set()
    for f, olds in by_file_old.items():
        news = by_file_new.get(f, [])
        groups_new = defaultdict(list)
        for L in news:
            if L.debug:
                continue
            groups_new[disp(L.text)].append(L)
        groups_old = defaultdict(list)
        for o in olds:
            groups_old[o.text].append(o)
        anchors = []     # (old_line, new_line)
        pending = []
        for t, og in groups_old.items():
            ng = groups_new.get(t, [])
            og.sort(key=lambda o: (o.line, o.seq))
            # одна и та же (строка, текст) дважды в старом файле — дубль ссылки
            if len(og) == len(ng):
                for o, L in zip(og, ng):
                    o.lit = L
                    used.add(id(L))
                    anchors.append((o.line, L.line))
            else:
                pending.append((og, ng))
        anchors.sort()

        def predict(old_line):
            if not anchors:
                return old_line
            best = None
            for a in anchors:
                if a[0] <= old_line:
                    best = a
                else:
                    if best is None:
                        best = a
                    break
            return old_line + (best[1] - best[0])

        for og, ng in pending:
            free = [L for L in ng if id(L) not in used]
            for o in og:
                if not free:
                    break
                p = predict(o.line)
                L = min(free, key=lambda x: abs(x.line - p))
                o.lit = L
                used.add(id(L))
                free.remove(L)
    return used


# ------------------------------------------------------------------- ключи

def auto_key(L):
    base = None
    if L.func:
        base = L.func + "()"
        if L.decl and L.keys:
            base = L.func + "()." + L.decl
    elif L.decl:
        base = L.decl
    else:
        base = "(верхний уровень файла)"
    if L.keys:
        base += "." + ".".join(str(k) for k in L.keys)
    return base


RE_FMT = re.compile(r"%[-+0 #]*\d*(?:\.\d+)?[sdfxXcv]")


def template_note(L):
    if not RE_FMT.search(L.text):
        return ""
    rest = L.code[1] if isinstance(L.code, tuple) else ""
    m = re.match(r"\s*%\s*(.+)$", rest)
    if m:
        expr = m.group(1).strip()
        while expr.endswith(")") and expr.count(")") > expr.count("("):
            expr = expr[:-1]
        if len(expr) > 110:
            expr = expr[:110] + "…"
        return ". Шаблон; подставляется: `%s`" % expr.replace("|", "\\|").replace("`", "'")
    return ". Шаблон (аргументы подставляет вызывающий код)"


def strip_where(w):
    """Основа «Где показывается» без хвоста про подстановки и пометок."""
    w = w.replace(" " + NOCYR_TAG, "")
    w = re.sub(r"\. Шаблон; подставляется: `.*`$", "", w)
    w = re.sub(r"\. Шаблон \(аргументы подставляет вызывающий код\)$", "", w)
    return w.strip()


# ------------------------------------------------- разнесение новых строк

BLOCK_LOGIC = "Логика, завязанная на видимый текст"
BLOCK_SERVICE = "Служебные строки: игрок их не видит"
BLOCK_UNPLACED = "Новое с %s, не разнесено" % OLD_DATE
SANDBOX = "scripts/sandbox/DevSandbox.gd"

SERVICE_CALLS = {"prof_add": "метка профилировщика", "cr_trace": "трасса отряда (зонд)",
                 "mark": "метка «чёрного ящика» (blackbox.txt)", "_line": "строка «чёрного ящика»",
                 "_log": "журнал ИИ", "_blow_horn": "причина сигнала орды (журнал)"}
RE_SERVICE_CODE = re.compile(r"last_action\s*=|dbg_src|\[\"why\"\]|_prof_calls|_prof_usec")

# «Где показывается» для новых строк, у которых в той же функции нет соседей
# из прошлой инвентаризации (заполнено чтением кода 16.11.2026).
WHERE_NEW = {
    (SANDBOX, "save_preset"): "Dev Sandbox: строка статуса — сохранение пресета ползунков (user://sandbox_presets)",
    (SANDBOX, "load_preset"): "Dev Sandbox: строка статуса — загрузка пресета ползунков",
    (SANDBOX, "_build_preset_row"): "Dev Sandbox: ряд «Пресет» — подпись, поле имени (placeholder), кнопки сохранения и загрузки",
    (SANDBOX, "save_tuning"): "Dev Sandbox: строка статуса после сохранения конфига ползунков (кнопка сохранения)",
}


class Row(object):
    __slots__ = ("block", "key", "lit", "text", "where", "new", "nocyr",
                 "old", "service")


def service_kind(L):
    for cn in L.calls:
        if cn in SERVICE_CALLS:
            return SERVICE_CALLS[cn]
    code = L.code[0] if isinstance(L.code, tuple) else ""
    if "last_action" in code:
        return "last_action ИИ (журнал решений)"
    if "dbg_src" in code or "_prof" in code:
        return "отладочная метка"
    if L.text.startswith("# "):
        return "комментарий в файле конфига, который пишет песочница"
    return "журнал/отчёт ИИ, зонд или внутренняя метка"


def build_rows(rows_old, lits, used, service_files):
    """Итоговые строки таблиц: вчерашние (с новым номером строки) + новые."""
    out = []
    removed = []
    func_rows = defaultdict(list)     # (file, func|decl) -> [Old]
    file_blocks = defaultdict(Counter)
    for o in rows_old:
        if o.lit is None:
            removed.append(o)
            continue
        r = Row()
        r.block = o.block
        r.key = o.key
        r.lit = o.lit
        r.text = o.text
        r.where = o.where
        r.new = False
        r.nocyr = NOCYR_TAG in o.where
        r.old = o
        r.service = False
        out.append(r)
        if o.block != BLOCK_LOGIC:
            func_rows[(o.file, o.lit.func or o.lit.decl)].append(o)
            file_blocks[o.file][o.block] += 1
    new_rows = []
    for L in lits:
        if not L.cyr or L.debug or id(L) in used:
            continue
        r = Row()
        r.lit = L
        r.text = disp(L.text)
        r.key = "`%s`" % auto_key(L)
        r.new = True
        r.nocyr = False
        r.old = None
        r.service = False
        code = L.code[0] if isinstance(L.code, tuple) else ""
        ctx = (L.file, L.func or L.decl)
        neigh = func_rows.get(ctx)
        is_service = (
            (L.file == SANDBOX and L.text.startswith("# "))
            or any(cn in SERVICE_CALLS for cn in L.calls)
            or bool(RE_SERVICE_CODE.search(code)))
        if not is_service and neigh:
            r.block = Counter(o.block for o in neigh).most_common(1)[0][0]
            base = Counter(strip_where(o.where) for o in neigh
                           if o.block == r.block).most_common(1)[0][0]
            r.where = WHERE_NEW.get((L.file, L.func), base) + template_note(L)
        elif is_service or (L.file in service_files and L.file != SANDBOX):
            r.block = BLOCK_SERVICE
            r.service = True
            c = code if len(code) <= 140 else code[:140] + "…"
            r.where = "Игроку не показывается — %s. Код: `%s`" % (
                service_kind(L), c.replace("|", "\\|").replace("`", "'"))
        else:
            fb = file_blocks.get(L.file)
            total = sum(fb.values()) if fb else 0
            if fb and fb.most_common(1)[0][1] >= 0.9 * total:
                r.block = fb.most_common(1)[0][0]
                w = WHERE_NEW.get((L.file, L.func))
                if w is None:
                    w = "%s: %s (место показа по коду не уточнено)" % (
                        os.path.basename(L.file), auto_key(L))
                r.where = w + template_note(L)
            else:
                r.block = BLOCK_UNPLACED
                r.where = "Не разнесено: %s, %s. Код: `%s`" % (
                    L.file, auto_key(L), code[:140].replace("|", "\\|").replace("`", "'"))
        if not r.service:
            r.where += " " + NEW_TAG
        new_rows.append(r)
    return out, new_rows, removed


def order_block(old_part, new_part):
    """Новые строки встают после ближайшего соседа того же файла."""
    res = list(old_part)
    for r in sorted(new_part, key=lambda x: (x.lit.file, x.lit.line, x.lit.order)):
        pos = None
        first_same = None
        for i, q in enumerate(res):
            if q.lit.file == r.lit.file:
                if first_same is None:
                    first_same = i
                if (q.lit.line, q.lit.order) <= (r.lit.line, r.lit.order):
                    pos = i
        if pos is not None:
            res.insert(pos + 1, r)
        elif first_same is not None:
            res.insert(first_same, r)
        else:
            res.append(r)
    return res


# -------------------------------------------------------------- вывод

def md_row(r):
    return "| %s | %s:%d | `%s` | %s |" % (r.key, r.lit.file, r.lit.line, r.text, r.where)


def txt_plain(s):
    """Markdown-экранирование → простой текст."""
    return s.replace("\\|", "|").replace("`", "")


def txt_entry(r):
    return "[%s] %s:%d\n%s\n(%s)\n" % (
        txt_plain(r.key), r.lit.file, r.lit.line, r.text.replace("\\|", "|"),
        txt_plain(r.where))


def main():
    dump = None
    if "--dump" in sys.argv:
        dump = sys.argv[sys.argv.index("--dump") + 1]
    lits, stats = extract_all()
    rows_old, excluded_old, _tail = parse_old()
    used = match_rows(rows_old, lits)
    rows, new_rows, removed = build_rows(rows_old, lits, used, set(excluded_old))

    cyr_all = [L for L in lits if L.cyr]
    cyr_code = [L for L in cyr_all if not L.debug]
    debug_by_file = Counter(L.file for L in cyr_all if L.debug)

    # порядок блоков — как в прошлой инвентаризации
    block_order = []
    for o in rows_old:
        if o.block not in block_order and o.block != BLOCK_LOGIC:
            block_order.append(o.block)
    blocks = OrderedDict((b, []) for b in block_order)
    logic = []
    for r in rows:
        if r.block == BLOCK_LOGIC:
            logic.append(r)
        else:
            blocks[r.block].append(r)
    new_by_block = defaultdict(list)
    for r in new_rows:
        new_by_block[r.block].append(r)
    for b in block_order:
        blocks[b] = order_block(blocks[b], new_by_block.get(b, []))
    service = sorted(new_by_block.get(BLOCK_SERVICE, []),
                     key=lambda r: (r.lit.file, r.lit.line, r.lit.order))
    unplaced = sorted(new_by_block.get(BLOCK_UNPLACED, []),
                      key=lambda r: (r.lit.file, r.lit.line, r.lit.order))
    new_visible = [r for r in new_rows if not r.service]

    # --- счётчики
    in_file = set()
    for b in blocks.values():
        for r in b:
            if not r.nocyr:
                in_file.add(id(r.lit))
    for r in logic + service + unplaced:
        in_file.add(id(r.lit))
    n_code = len(cyr_code)
    n_file = len(in_file)
    lost = [L for L in cyr_code if id(L) not in in_file]
    n_nocyr = sum(1 for b in blocks.values() for r in b if r.nocyr)
    n_visible = sum(len(b) for b in blocks.values())
    nocyr_removed = [o for o in removed if NOCYR_TAG in o.where]

    ext_files = Counter()
    for k, v in stats.items():
        if k.startswith("файлов "):
            ext_files[k[7:]] = v
    no_data = [e for e in (".json", ".csv", ".translation", ".po", ".tres")
               if ext_files.get(e, 0) == 0]

    # ----------------------------------------------------------- Markdown
    md = []
    A = md.append
    A("# Все тексты игры — 16.11.2026")
    A("")
    A("Полная выгрузка внутриигровых текстов по состоянию рабочего каталога на 16.11.2026 "
      "(ветка `Dev`, с незакоммиченными правками). Документ только описывает: ни один игровой "
      "файл не менялся. Основа — `docs/TEXT_INVENTORY_2026-11-15.md`, актуализированная "
      "скриптом `tools/text_inventory.py` (`python -I tools/text_inventory.py`).")
    A("")
    A("## Как собрано")
    A("")
    A("- Скрипт вынимает **все строковые литералы** из `.gd` / `.cs` / `.tscn` / `.tres` / `.json` / "
      "`.csv` / `.cfg` и `project.godot`, кроме каталогов `qa_*`, `docs`, `tools`, `addons`, `.godot`, "
      "`logs`, а также `_trash`, `data_*` (сборка .exe), `voice_models`, `.git`, `.claude`, `.vscode`. "
      "Комментарии (`#`, `##` в GDScript, `//` и `/* */` в C#) отброшены разбором текста, а не регуляркой.")
    A("- Просмотрено файлов: " + ", ".join("`%s` — %d" % (e, ext_files[e]) for e in sorted(ext_files)) + ".")
    A("- Литералов с кириллицей всего: **%d**; из них внутри `print()` / `push_warning()` / "
      "`push_error()` / `printerr()` / `assert()` / `GD.Print()` (отладочный вывод) — %d, в инвентарь "
      "они не идут (числом по файлам — в конце). В инвентаре: **%d**."
      % (len(cyr_all), len(cyr_all) - n_code, n_code))
    A("- В `.cs`, `.tscn`, `.cfg` и `project.godot` кириллических литералов нет — весь текст игры живёт "
      "в GDScript. " + ("Файлов " + ", ".join("`%s`" % e for e in no_data) +
                        " с текстами в проекте нет (таблиц перевода и внешних словарей игра не использует)."
                        if no_data else ""))
    A("- Каждая строка прошлой инвентаризации (%s) найдена в текущем коде по паре «файл + дословный "
      "текст», номер строки обновлён. Литералы, которых вчера не было, помечены `%s` и разнесены по "
      "блокам соседей (та же функция/константа; иначе — блок, которому принадлежит файл). Пропавшие — "
      "в разделе «Убрано с %s»." % (OLD_DATE, NEW_TAG, OLD_DATE))
    A("- Строки **без кириллицы** (английские подписи, «+XP», «FPS», «START») перенесены из прошлой "
      "инвентаризации с проверкой, что литерал ещё есть в коде; помечены `%s`. Полного перебора "
      "латинских литералов нет (почти все они — ключи и пути)." % NOCYR_TAG)
    A("- Текст приводится **дословно, как в исходнике**: `\\n` — перевод строки, `%d` / `%s` / `%.1f` — "
      "подстановки, `%%` — знак процента, `\\|` — вертикальная черта, `[color=…]` — BBCode.")
    A("- Столбец «Ключ» — константа или функция, строящая строку, плюс путь по ключам словаря "
      "(`UNITS.warrior.1d.name` = `forge_config.UNITS[\"warrior\"][\"1d\"][\"name\"]`).")
    A("- Одна и та же строка в разных местах идёт отдельными строками таблицы; несколько литералов в "
      "одной строке кода — отдельные строки с одним `Файл:строка`.")
    A("- «Где показывается» выведено чтением кода, в запущенной игре не сверялось.")
    A("- Служебные строки (журналы и `last_action` ИИ, зонды, метки профилировщика и «чёрного ящика») "
      "игрок не видит; в отличие от прошлой инвентаризации они приведены **полным списком** в отдельном "
      "блоке, чтобы счётчик сходился до единицы.")
    A("")
    A("## Счётчики")
    A("")
    A("| Показатель | Число |")
    A("|---|---|")
    A("| Литералов с кириллицей в коде (без отладочного вывода) | %d |" % n_code)
    A("| Из них в этом файле | %d |" % n_file)
    A("| — видимые игроку (блоки по категориям) | %d |" % (n_visible - n_nocyr))
    A("| — литералы-сравнения («Логика, завязанная на текст») | %d |" % len(logic))
    A("| — служебные, игрок не видит | %d |" % len(service))
    A("| — не разнесено | %d |" % len(unplaced))
    A("| Потеряно (есть в коде, нет в файле) | %d |" % len(lost))
    A("| Строк без кириллицы (перенесены из инвентаризации %s) | %d |" % (OLD_DATE, n_nocyr))
    A("| Новых видимых строк с %s | %d |" % (OLD_DATE, len(new_visible)))
    A("| Убрано с %s | %d |" % (OLD_DATE, len(removed)))
    A("")
    A("## Оглавление и число строк по блокам")
    A("")
    A("| Блок | Строк | из них новых |")
    A("|---|---|---|")
    for b, rs in blocks.items():
        A("| %s | %d | %d |" % (b, len(rs), sum(1 for r in rs if r.new)))
    A("| %s | %d | 0 |" % (BLOCK_LOGIC, len(logic)))
    A("| %s | %d | — |" % (BLOCK_SERVICE, len(service)))
    A("| %s | %d | %d |" % (BLOCK_UNPLACED, len(unplaced), len(unplaced)))
    A("")
    A("Узлы древа кузницы разнесены по блокам своих родов войск (вкладка «Экономика» — в блоке "
      "«Рабочие»); в блоке «Кузница» — общий интерфейс окна, старые слоты улучшений и расшифровки "
      "бонусов. Улучшения хозяйства и замка (`ECO_UPGRADES`) — в блоке «Постройки и экономика», "
      "награды ветеранства, стойки и перки — в блоке «Отряды», логова/тролли/Свинобосс — в блоке «Орда».")
    A("")
    for b, rs in blocks.items():
        A("## [%s]" % b)
        A("")
        A("Строк: %d." % len(rs))
        A("")
        A("| Ключ / идентификатор | Файл:строка | Текущий текст | Где показывается |")
        A("|---|---|---|---|")
        for r in rs:
            A(md_row(r))
        A("")
    A("## [%s]" % BLOCK_UNPLACED)
    A("")
    A("Новые литералы, для которых блок не определился автоматически. Строк: %d." % len(unplaced))
    A("")
    if unplaced:
        A("| Ключ / идентификатор | Файл:строка | Текущий текст | Где показывается |")
        A("|---|---|---|---|")
        for r in unplaced:
            A(md_row(r))
        A("")
    A("## [%s]" % BLOCK_LOGIC)
    A("")
    A("Литералы-сравнения: это не показ, а проверка, но при переименовании текста их надо править "
      "вместе с ним. Строк: %d." % len(logic))
    A("")
    A("| Функция | Файл:строка | Литерал | Строка кода |")
    A("|---|---|---|---|")
    for r in logic:
        code = r.lit.code[0] if isinstance(r.lit.code, tuple) else ""
        A("| %s | %s:%d | `%s` | `%s` |" % (r.key, r.lit.file, r.lit.line, r.text,
                                            code.replace("|", "\\|").replace("`", "'")))
    A("")
    A("## [%s]" % BLOCK_SERVICE)
    A("")
    A("Кириллические литералы, которые игрок не видит: `last_action` и отчёты ИИ, журналы орды и "
      "штаба, зонды, метки профилировщика и «чёрного ящика», названия тактик и сценариев красного "
      "(используются только в логах), комментарии, которые песочница пишет в файл конфига. "
      "Отнесены сюда по правилу «файл из списка служебных прошлой инвентаризации и литерал не входил "
      "в её таблицы» либо по вызову (`prof_add`, `cr_trace`, `mark`, `_log`, `last_action =`). "
      "Строк: %d (в инвентаризации %s таких было %d, считая отладочный вывод)."
      % (len(service), OLD_DATE, sum(excluded_old.values())))
    A("")
    A("| Ключ / идентификатор | Файл:строка | Текущий текст | Назначение |")
    A("|---|---|---|---|")
    for r in service:
        A(md_row(r))
    A("")
    A("### Отладочный вывод (в инвентарь не входит)")
    A("")
    A("Кириллические литералы внутри `print()` / `push_warning()` / `push_error()` / `assert()` — числом по файлам.")
    A("")
    A("| Файл | Литералов |")
    A("|---|---|")
    for f, c in sorted(debug_by_file.items(), key=lambda x: (-x[1], x[0])):
        A("| %s | %d |" % (f, c))
    A("")
    A("## Новое с %s" % OLD_DATE)
    A("")
    A("Видимые игроку литералы, которых не было в инвентаризации %s. Каждая строка стоит и в своём "
      "блоке выше (с пометкой `%s`). Строк: %d." % (OLD_DATE, NEW_TAG, len(new_visible)))
    A("")
    A("| Блок | Ключ / идентификатор | Файл:строка | Текущий текст | Где показывается |")
    A("|---|---|---|---|---|")
    for r in sorted(new_visible, key=lambda r: (r.lit.file, r.lit.line, r.lit.order)):
        A("| %s %s" % (r.block, md_row(r)))
    A("")
    svc_old = sum(excluded_old.get(f, 0) for f in excluded_old)
    A("Служебных и отладочных литералов стало %d против %d (разница — новые строки журналов ИИ; "
      "поимённо прошлая инвентаризация их не перечисляла, поэтому отдельно они не выделены)."
      % (len(service) + len(cyr_all) - n_code, svc_old))
    A("")
    A("## Убрано с %s" % OLD_DATE)
    A("")
    A("Строки инвентаризации %s, литерала которых в текущем коде больше нет (текст изменён или "
      "удалён). Номер строки — вчерашний. Строк: %d." % (OLD_DATE, len(removed)))
    A("")
    if removed:
        A("| Блок | Ключ / идентификатор | Файл:строка (на %s) | Был текст | Где показывался |" % OLD_DATE)
        A("|---|---|---|---|---|")
        for o in removed:
            A("| %s | %s | %s:%d | `%s` | %s |" % (o.block, o.key, o.file, o.line, o.text, o.where))
        A("")
    A("## Что не охвачено")
    A("")
    A("- **Текст внутри картинок** (арт меню, иконки, спрайты кнопок) не проверялся — только строки кода.")
    A("- **Строки без кириллицы** — только те %d, что были собраны вручную %s; чисто символьные строки "
      "(«▶», «⏸», «%%d/%%d», «−», «+») в таблицы не внесены." % (n_nocyr, OLD_DATE))
    A("- **Составные строки** (склейка `+`, `\", \".join(...)`, условные выражения) приведены фрагментами, "
      "как лежат в коде; итоговая фраза на экране не собиралась.")
    A("- **«Где показывается»** — по чтению кода; у строк из прошлой инвентаризации описание перенесено "
      "как было (выражение после «подставляется:» могло слегка измениться вместе с кодом). Не подтверждено "
      "запуском: `HUD.show_main_menu`, старые слоты `UPGRADE_SLOTS` и `_upgrade_card`, запасные "
      "`display_name` построек.")
    A("- Раздел «Замеченный разнобой» (наблюдения о терминах) остался в "
      "`docs/TEXT_INVENTORY_2026-11-15.md`; номера строк в нём — на 15.11.")
    A("- Озвучка («Attack!», «Shields up!») — звук, не текст.")
    A("")
    with open(OUT_MD, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(md))

    # ---------------------------------------------------------------- TXT
    tx = []
    B = tx.append
    B("ВСЕ ТЕКСТЫ ИГРЫ — 16.11.2026")
    B("")
    B("Собрано скриптом tools/text_inventory.py из .gd/.cs/.tscn/.tres/.json/.csv/.cfg проекта")
    B("(без qa_*, docs, tools, addons, .godot, logs; без комментариев и отладочного print).")
    B("Текст дословно, как в исходнике: \\n — перевод строки, %d/%s — подстановки, %% — знак процента.")
    B("Формат записи: [ключ] файл:строка / текст / (где показывается).")
    B("")
    B("Литералов с кириллицей в коде: %d, в этом файле: %d, не разнесено: %d." % (n_code, n_file, len(unplaced)))
    B("Видимых игроку: %d (+ %d строк без кириллицы), литералов-сравнений: %d, служебных: %d."
      % (n_visible - n_nocyr, n_nocyr, len(logic), len(service)))
    B("Новых с %s: %d, убрано с %s: %d." % (OLD_DATE, len(new_visible), OLD_DATE, len(removed)))
    B("")
    B("БЛОКИ:")
    for b, rs in blocks.items():
        B("  %-62s %4d" % (b, len(rs)))
    B("  %-62s %4d" % (BLOCK_UNPLACED, len(unplaced)))
    B("  %-62s %4d" % (BLOCK_LOGIC, len(logic)))
    B("  %-62s %4d" % (BLOCK_SERVICE, len(service)))
    B("")

    def head(title, n):
        B("=" * 78)
        B("%s  (строк: %d)" % (title.upper(), n))
        B("=" * 78)
        B("")

    for b, rs in blocks.items():
        head(b, len(rs))
        for r in rs:
            B(txt_entry(r))
    head(BLOCK_UNPLACED, len(unplaced))
    for r in unplaced:
        B(txt_entry(r))
    head(BLOCK_LOGIC, len(logic))
    for r in logic:
        code = r.lit.code[0] if isinstance(r.lit.code, tuple) else ""
        B("[%s] %s:%d\n%s\n(сравнение в коде: %s)\n" % (txt_plain(r.key), r.lit.file, r.lit.line,
                                                      r.text.replace("\\|", "|"), code))
    head(BLOCK_SERVICE, len(service))
    for r in service:
        B(txt_entry(r))
    head("Новое с %s (повтор строк из блоков выше)" % OLD_DATE, len(new_visible))
    for r in sorted(new_visible, key=lambda r: (r.lit.file, r.lit.line, r.lit.order)):
        B("{%s}" % r.block)
        B(txt_entry(r))
    head("Убрано с %s" % OLD_DATE, len(removed))
    for o in removed:
        B("{%s}\n[%s] %s:%d (номер строки на %s)\n%s\n(%s)\n" % (
            o.block, txt_plain(o.key), o.file, o.line, OLD_DATE, o.text.replace("\\|", "|"),
            txt_plain(o.where)))
    with open(OUT_TXT, "w", encoding="utf-8-sig", newline="\r\n") as fh:
        fh.write("\n".join(tx))

    # --------------------------------------------------------------- отчёт
    print("Просмотрено файлов: " + ", ".join("%s %d" % (e, ext_files[e]) for e in sorted(ext_files)))
    print("Строк в прошлой инвентаризации: %d (из них без кириллицы %d)" % (
        len(rows_old), sum(1 for o in rows_old if NOCYR_TAG in o.where)))
    print("Кириллических литералов всего %d, в отладочном выводе %d" % (len(cyr_all), len(cyr_all) - n_code))
    print("")
    print("Блоки:")
    for b, rs in blocks.items():
        print("  %-62s %4d  (новых %d)" % (b, len(rs), sum(1 for r in rs if r.new)))
    print("  %-62s %4d" % (BLOCK_UNPLACED, len(unplaced)))
    print("  %-62s %4d" % (BLOCK_LOGIC, len(logic)))
    print("  %-62s %4d" % (BLOCK_SERVICE, len(service)))
    print("")
    print("Контроль по файлам (литералов с кириллицей: в коде / в итоговом файле):")
    watch = ("scripts/forge_config.gd", "scripts/unit_stats_config.gd", "scripts/relic_config.gd",
             "scripts/ui/TutorialTips.gd", "scripts/HUD.gd", SANDBOX)
    per_code = Counter(L.file for L in cyr_code)
    per_file = Counter(L.file for L in cyr_code if id(L) in in_file)
    for f in sorted(per_code):
        if f in watch or f.startswith("scripts/goblin/") or f.startswith("scripts/ui/") \
                or per_code[f] != per_file[f]:
            print("  %-58s %4d / %4d%s" % (f, per_code[f], per_file[f],
                                           "" if per_code[f] == per_file[f] else "   <-- РАСХОЖДЕНИЕ"))
    for f in watch:
        if f not in per_code:
            print("  %-58s    0 /    0  (кириллических литералов нет)" % f)
    print("")
    print("Строк без кириллицы перенесено %d, пропало из кода %d" % (n_nocyr, len(nocyr_removed)))
    print("Новых видимых с %s: %d, убрано с %s: %d" % (OLD_DATE, len(new_visible), OLD_DATE, len(removed)))
    print("литералов в коде %d, в итоговом файле %d, не разнесено %d" % (n_code, n_file, len(unplaced)))
    if lost:
        print("ПОТЕРЯНО %d:" % len(lost))
        for L in lost[:50]:
            print("  %s:%d %s" % (L.file, L.line, disp(L.text)))
    print("")
    print("Записано: %s (%d байт)" % (OUT_MD, os.path.getsize(OUT_MD)))
    print("Записано: %s (%d байт)" % (OUT_TXT, os.path.getsize(OUT_TXT)))
    if dump:
        os.makedirs(dump, exist_ok=True)
        with open(os.path.join(dump, "new_rows.tsv"), "w", encoding="utf-8") as fh:
            for r in new_rows:
                fh.write("%s\t%s:%d\t%s\t%s\t%s\n" % (r.block, r.lit.file, r.lit.line, r.key, r.text, r.where))


if __name__ == "__main__":
    main()
