# Ревизия ручек scripts/perf_config.gd: тип, умолчание, сколько мест читает ручку в игре и в стендах,
# и к какой группе её отнести. Запуск: python -I tools/knob_audit.py > docs/PERF_CONFIG_AUDIT.md
import io, os, re, sys
sys.stdout.reconfigure(encoding="utf-8")
src = io.open("scripts/perf_config.gd", encoding="utf-8").read().split("\n")
knobs = []
for i, ln in enumerate(src):
    m = re.match(r"static var ([a-z][a-z0-9_]*): (bool|int|float|String) = (.+?)\s*(#.*)?$", ln)
    if m:
        doc = src[i - 1][2:].strip() if i > 0 and src[i - 1].startswith("##") else ""
        knobs.append((m.group(1), m.group(2), m.group(3), doc, i + 1))
def texts(root, pred):
    out = []
    for d, _, fs in os.walk(root):
        if not pred(d.replace("\\", "/")):
            continue
        for f in fs:
            if f.endswith((".gd", ".cs")) and not (root == "scripts" and f == "perf_config.gd"):
                out.append(io.open(os.path.join(d, f), encoding="utf-8", errors="replace").read())
    return "\n".join(out)
game = texts("scripts", lambda d: True) + texts("csharp", lambda d: True)
qa = texts(".", lambda d: "/qa_" in d or d.startswith("./qa_"))
own = "\n".join(src)
METER = ("meter", "probe", "profile", "prof_", "watch", "trace", "debug", "telemetry", "census", "_log", "stacks")
GROUPS = [
    ("Отладка, измерители, зонды", lambda n, d: any(k in n for k in METER)),
    ("Сеть и лобби", lambda n, d: n.startswith(("net_", "lobby", "coop_"))),
    ("Орда, гоблины, дикие", lambda n, d: n.startswith(("horde", "goblin", "gnoll", "troll", "boar", "pig", "boss", "lair", "sheep", "truce"))),
    ("ИИ красного и штабы", lambda n, d: n.startswith(("ai_", "red_", "hq_", "am_"))),
    ("Картинка, эффекты, звук", lambda n, d: n.startswith(("vis_", "anim", "lod", "mm_", "sprite", "banner", "corpse", "decal", "shadow", "fog", "fire", "dust", "splash", "river", "look", "pose", "bob", "walk_pose", "gallop", "sound", "horn", "shield_hit", "ballista_whoosh", "catapult", "bone", "art_", "ui_", "hud", "panel", "squad_panel", "squad_card", "tower_panel", "worker_panel", "slot_fig", "queue_big", "aura", "state_mark", "float_mark", "shock_mark", "prepanic", "panic_garland"))),
    ("Ядро: тик, шарды, сетка, навигация", lambda n, d: n.startswith(("tick", "army_tick", "core", "shards", "grid", "nav", "route", "sep_", "arrow_core", "combat_core", "tail_core", "mix_core", "sleep", "snooze", "gc_", "order_batch", "order_queue", "spawn_slice", "shelter_slice", "forest_nav", "map_field", "approach_leash", "bld_wait_core", "autopilot", "rider_autopilot", "front_band", "rear_press", "world_"))),
]
def group(n, d):
    for name, f in GROUPS:
        if f(n, d):
            return name
    return "Механики боя, строя, экономики и интерфейса"
rows = {}
for n, t, v, doc, line in knobs:
    pat = re.compile(r"\b" + re.escape(n) + r"\b")
    g_n = len(pat.findall(game)); q_n = len(pat.findall(qa)); o_n = len(pat.findall(own)) - 1
    rows.setdefault(group(n, doc), []).append((n, t, v, g_n, q_n, o_n, line, doc))
tot = len(knobs)
print("# Ревизия ручек `scripts/perf_config.gd` (генерируется `tools/knob_audit.py`)\n")
print("Всего ручек: **%d**. «Игра» — сколько раз имя встречается в `scripts/` и `csharp/` (без самого конфига), «стенды» — в `qa_*`, «конфиг» — внутри `perf_config.gd`.\n" % tot)
bake = [k for g in rows.values() for k in g if k[1] == "bool" and k[2] == "true" and k[4] == 0]
dead = [k for g in rows.values() for k in g if k[3] == 0 and k[5] == 0]
print("- Булевых, включённых по умолчанию и не упомянутых ни в одном стенде: **%d** — кандидаты «стало нормой» (ветку `false` можно удалить вместе с ручкой).\n- Не читаются ни игрой, ни самим конфигом: **%d**.\n" % (len(bake), len(dead)))
for name, _ in GROUPS + [("Механики боя, строя, экономики и интерфейса", None)]:
    g = rows.get(name, [])
    print("\n## %s — %d\n" % (name, len(g)))
    print("| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |\n|---|---|---|---|---|---|---|---|")
    for n, t, v, g_n, q_n, o_n, line, doc in sorted(g):
        mark = "не читается" if g_n == 0 and o_n == 0 else ("норма" if t == "bool" and v == "true" and q_n == 0 else ("выкл." if v == "false" else ""))
        print("| `%s` | %s | `%s` | %d | %d | %d | %d | %s |" % (n, t, v[:24], g_n, q_n, o_n, line, mark))
