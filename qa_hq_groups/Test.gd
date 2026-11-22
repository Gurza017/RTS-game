extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_HQ_GROUPS — штаб орды: группы по 2-3 отряда, заход с разных сторон,
## пехота на вышки (ТЗ 12.11.2026, п. 1, ручка hq_groups). Headless, без
## сцены партии: ArmyHQ.plan + spread_groups — чистые функции.
## Поле: 14 отрядов гоблинов-копейщиков в 70 м к югу от чужого фронта из 4
## отрядов копейщиков; рядом с фронтом две вышки.
##   G1 ни одна группа не больше GROUP_MAX отрядов;
##   G2 группы ОДНОЙ цели заходят из разных точек (via разные);
##   G3 веер захода по всем группам ≥ 60°;
##   G4 с ручкой каждой вышке достаётся пехота; без ручки — печать;
##   G5 точка захода в VIA_M от цели.
## Запуск: godot --headless --path . res://qa_hq_groups/Test.tscn

const _HQ := preload("res://scripts/ai/ArmyHQ.gd")

var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	# Стенд стережёт ПРЕЖНИЙ штаб орды; простой штаб (ТЗ 21.11.2026) — qa_horde_simple
	preload("res://scripts/perf_config.gd").horde_hq_simple = false
	call_deferred("_run")

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _mk(sid: int, type: String, c: Vector3, power: float) -> Dictionary:
	return {"sid": sid, "type": type, "c": c, "power": power}

func _run() -> void:
	var mine: Array = []
	for i in range(14):
		mine.append(_mk(100 + i, "goblin_spearman", Vector3(float(i % 7) * 6.0 - 18.0, 0.0, -70.0 - float(i / 7) * 6.0), 30.0))
	var foes: Array = []
	for j in range(4):
		foes.append(_mk(10 + j, "spearman", Vector3(float(j) * 12.0 - 18.0, 0.0, 0.0), 36.0))
	var blds: Array = []
	for k in range(2):
		var n := Node3D.new()
		add_child(n)
		n.global_position = Vector3(-35.0 + 70.0 * float(k), 0.0, 12.0)
		blds.append({"node": n, "c": n.global_position, "kind": "tower"})
	var ctx_base := {"dir": Vector3(0, 0, 1), "my_c": Vector3(0, 0, -73), "boss": false, "probe": false}

	for knob in [false, true]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var ctx: Dictionary = ctx_base.duplicate()
		ctx["rng"] = rng
		ctx["groups"] = knob
		var p: Dictionary = _HQ.plan(mine.duplicate(true), foes, blds, ctx)
		var tasks: Dictionary = p["tasks"]
		var groups := 0
		if knob:
			groups = _HQ.spread_groups(tasks, mine, foes, {"my_c": ctx["my_c"]})
		var cnt: Dictionary = {}
		for s in tasks:
			var tk: String = String(tasks[s]["t"])
			cnt[tk] = int(cnt.get(tk, 0)) + 1
		print("\n═════ %s РУЧКИ hq_groups: режим %s, задачи %s, групп %d ═════" % [
			"С" if knob else "БЕЗ", String(p["mode"]), str(cnt), groups])
		var tower_inf := 0
		for s in tasks:
			if String(tasks[s]["t"]) == _HQ.T_TOWER:
				tower_inf += 1
		if not knob:
			print("  K без ручки: отрядов на вышках %d" % tower_inf)
			continue
		# Группы: grp → [sid], via
		var grp: Dictionary = {}
		var via_of: Dictionary = {}
		var tgt_of: Dictionary = {}
		var max_via_err := 0.0
		for s in tasks:
			var t: Dictionary = tasks[s]
			if not t.has("via"):
				continue
			var g: int = int(t["grp"])
			if not grp.has(g):
				grp[g] = []
			(grp[g] as Array).append(int(s))
			via_of[g] = t["via"]
			var tc := Vector3.INF
			if t.has("foe"):
				for f in foes:
					if int(f["sid"]) == int(t["foe"]):
						tc = f["c"]
			elif t.has("node"):
				tc = (t["node"] as Node3D).global_position
			tgt_of[g] = tc
			if tc.x != INF:
				max_via_err = maxf(max_via_err, absf(Vector2((t["via"] as Vector3).x - tc.x, (t["via"] as Vector3).z - tc.z).length() - _HQ.VIA_M))
		var biggest := 0
		for g in grp:
			biggest = maxi(biggest, (grp[g] as Array).size())
		verdict("G1 группы не больше %d отрядов" % _HQ.GROUP_MAX, biggest <= _HQ.GROUP_MAX and grp.size() > 0,
			"групп %d, крупнейшая %d" % [grp.size(), biggest])
		# G2: на одну цель — разные via
		var by_t: Dictionary = {}
		for g in grp:
			var key: String = str(tgt_of[g])
			if not by_t.has(key):
				by_t[key] = []
			(by_t[key] as Array).append(via_of[g])
		var dup := 0
		var multi := 0
		for key in by_t:
			var vs: Array = by_t[key]
			if vs.size() > 1:
				multi += 1
			for a in range(vs.size()):
				for b in range(a + 1, vs.size()):
					if (vs[a] as Vector3).distance_to(vs[b]) < 3.0:
						dup += 1
		verdict("G2 группы одной цели заходят из разных точек", dup == 0,
			"целей с несколькими группами %d, совпавших точек %d" % [multi, dup])
		# G3: веер углов захода (угол via относительно цели)
		var amin := INF
		var amax := -INF
		for g in grp:
			var tc2: Vector3 = tgt_of[g]
			var v: Vector3 = via_of[g]
			var a2: float = rad_to_deg(atan2(v.x - tc2.x, -(v.z - tc2.z)))
			amin = minf(amin, a2)
			amax = maxf(amax, a2)
		verdict("G3 веер захода ≥ 60°", amax - amin >= 60.0, "%.0f°…%.0f°" % [amin, amax])
		var towers_hit: Dictionary = {}
		for s in tasks:
			if String(tasks[s]["t"]) == _HQ.T_TOWER:
				towers_hit[(tasks[s]["node"] as Node).get_instance_id()] = true
		verdict("G4 каждой вышке досталась пехота", towers_hit.size() == blds.size(),
			"вышек с отрядами %d из %d, отрядов %d" % [towers_hit.size(), blds.size(), tower_inf])
		verdict("G5 точка захода в VIA_M от цели", max_via_err < 0.5, "отклонение %.2f м" % max_via_err)
	print("\n═════ ИТОГ qa_hq_groups: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()
