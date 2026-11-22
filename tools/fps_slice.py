# -*- coding: utf-8 -*-
"""Срез времени кадра по категориям из телеметрии партии (telemetry_deep).

python -I tools/fps_slice.py <performance_log.json> [ещё файл ...] [--md]

Категории (мс на кадр, среднее по образцам):
  красный ИИ   — red_ai (включает ai_*) + home_guard
  гоблины      — goblin_ai + cav_cmd + lair_dir
  [A] игрока   — squad_cmd
  армия: бой/движение/коллизии — gm_physics (тик армии, ядро, t_*)
  армия: картинка — gm_process
  отрисовка    — sec.rcpu + sec.rgpu (CPU и GPU рендера) + sec.post (хвост кадра)
  прочее       — всё остальное в phys+proc (HUD, туман, постройки, овцы, FX…)
Приказы — orders по источнику: red:* , горда (squad_focus/cohesion/resume_march
у гоблинов), прочие.
"""
import json
import sys

RED = ("red_ai", "home_guard")
GOB = ("goblin_ai", "cav_cmd", "lair_dir")
GOB_KINDS = ("goblin", "troll", "gnoll", "big_goblin", "pig_boss")


def slice_samples(samples):
    rows = []
    for s in samples:
        sec = s.get("sec")
        sys_ = s.get("sys")
        if not sec or sys_ is None:
            continue
        phys = float(sec.get("phys", 0.0))
        proc = float(sec.get("proc", 0.0))
        red = sum(float(sys_.get(k, 0.0)) for k in RED)
        gob = sum(float(sys_.get(k, 0.0)) for k in GOB)
        am = float(sys_.get("squad_cmd", 0.0))
        arm = float(sys_.get("gm_physics", 0.0))
        vis = float(sys_.get("gm_process", 0.0))
        rend = float(sec.get("rcpu", 0.0)) + float(sec.get("rgpu", 0.0)) + float(sec.get("post", 0.0))
        other = max(0.0, phys + proc - red - gob - am - arm - vis)
        o_red = o_gob = o_oth = 0.0
        for k, v in (s.get("orders") or {}).items():
            src, _, kind = k.partition("|")
            if src.startswith("red:") or src.startswith("ATK:red"):
                o_red += v
            elif any(kind.startswith(g) for g in GOB_KINDS):
                o_gob += v
            else:
                o_oth += v
        rows.append({
            "t": float(s.get("t", 0.0)), "fps": float(s.get("fps", 0.0)),
            "frame": float(s.get("frame_ms", 0.0)), "units": int(s.get("units", 0)),
            "red": red, "gob": gob, "am": am, "arm": arm, "vis": vis,
            "rend": rend, "other": other,
            "o_red": o_red, "o_gob": o_gob, "o_oth": o_oth,
        })
    return rows


KEYS = ["frame", "red", "gob", "am", "arm", "vis", "rend", "other", "o_red", "o_gob", "o_oth"]
HEAD = ["кадр", "красный ИИ", "гоблины", "[A] игрока", "армия: бой/движ.", "армия: картинка",
        "отрисовка", "прочее", "прик./с красн.", "прик./с гобл.", "прик./с прочие"]


def avg(rows):
    n = max(1, len(rows))
    return {k: sum(r[k] for r in rows) / n for k in KEYS}


def table(name, groups):
    out = ["### " + name, "",
           "| срез | образцов | FPS | " + " | ".join(HEAD) + " |",
           "|" + "---|" * (len(HEAD) + 3)]
    for label, rows in groups:
        if not rows:
            continue
        a = avg(rows)
        fps = sum(r["fps"] for r in rows) / len(rows)
        out.append("| %s | %d | %.0f | " % (label, len(rows), fps)
                   + " | ".join("%.2f" % a[k] if not k.startswith("o_") else "%.1f" % a[k] for k in KEYS) + " |")
    return "\n".join(out)


def main():
    files = [a for a in sys.argv[1:] if not a.startswith("--")]
    for f in files:
        d = json.load(open(f, encoding="utf-8"))
        rows = slice_samples(d.get("samples", []))
        if not rows:
            print("%s: образцов с sec/sys нет" % f)
            continue
        rows.sort(key=lambda r: r["t"])
        worst = sorted(rows, key=lambda r: r["fps"])[: max(1, len(rows) // 10)]
        big = [r for r in rows if r["units"] >= 3000]
        groups = [("вся партия", rows), ("армия ≥ 3000", big), ("худшие 10 % по FPS", worst)]
        print(table(f.replace("\\", "/").split("/")[-1], groups))
        print()
        print("Худшие образцы: " + ", ".join(
            "t=%.0f fps=%.0f units=%d арм=%.1f отр=%.1f" % (r["t"], r["fps"], r["units"], r["arm"], r["rend"])
            for r in worst[:6]))
        print()


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
