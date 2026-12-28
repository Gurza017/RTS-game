extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026 (второе письмо): правила размещения редактора, «Починить», цена мазка.
## A/B: knob=editor_rules:0; knob=editor_lazy_rebuild:0
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m22_03_editor_rules"

func _run() -> void:
	Engine.max_fps = 0
	var on: bool = _Opt.editor_rules
	var ed = load("res://scenes/MapEditor.tscn").instantiate()
	get_tree().root.add_child(ed)
	await pf(6)
	ed.new_map(1)
	ed.m["objects"] = []
	ed.brush_size = 4
	ed.set_brush("w_deep"); ed.paint_at(Vector3(0, 0, 0), true)
	ed.set_brush("b_rock"); ed.paint_at(Vector3(40, 0, 0), true)
	ed.set_brush("g_stone"); ed.paint_at(Vector3(80, 0, 0), true)
	ed.p_height = 6.0
	ed.set_brush("e_set"); ed.paint_at(Vector3(-60, 0, 0), true)
	ed.brush_size = 1
	for q in [["A1 ёлка в воде", "t_1", Vector3(0, 0, 0)], ["A2 ёлка на скале", "t_1", Vector3(40, 0, 0)], ["A3 ёлка на камне", "t_1", Vector3(80, 0, 0)],
			["A4 крепость в воде", "b_castle", Vector3(0, 0, 0)], ["A5 жила на скале", "r_gold", Vector3(40, 0, 0)], ["A6 стена в воде", "f_wall", Vector3(0, 0, 0)]]:
		var n0: int = ed.m["objects"].size()
		ed.set_brush(q[1]); ed.paint_at(q[2], true)
		verdict(q[0] + " — нельзя", not on or ed.m["objects"].size() == n0, ed.place_why)
	var n1: int = ed.m["objects"].size()
	ed.set_brush("f_rock"); ed.paint_at(Vector3(0, 0, 0), true)
	verdict("A7 валун в воде — можно", not on or ed.m["objects"].size() == n1 + 1, "")
	ed.set_brush("t_1"); ed.paint_at(Vector3(-20, 0, 40), true)
	verdict("A8 ёлка на лугу — можно", not on or ed.m["objects"].size() == n1 + 2, "")
	# Вода по вершине, под постройкой и по лесу
	var wat := func(x: float, z: float) -> int: return int((ed.m["water"] as PackedByteArray)[ed._cell(x, z)])
	ed.brush_size = 2
	ed.set_brush("w_deep"); ed.paint_at(Vector3(-60, 0, 0), true)
	verdict("B1 река по вершине не рисуется", (wat.call(-60.0, 0.0) == 0) == on, "")
	ed.set_brush("w_deep"); ed.paint_at(Vector3(-20, 0, 40), true)
	verdict("B2 лес под новой водой снят", (not on or ed.m["objects"].size() == n1 + 1) and wat.call(-20.0, 40.0) == 1, "")
	ed.brush_size = 1
	ed.set_brush("b_castle"); ed.paint_at(Vector3(60, 0, 50), true)
	ed.brush_size = 3
	ed.set_brush("w_deep"); ed.paint_at(Vector3(60, 0, 50), true)
	verdict("B3 вода под крепость не ложится", (wat.call(60.0, 50.0) == 0) == on, "")
	# Проверка и починка кривой карты
	ed.m["objects"].append({"t": "tree", "k": 1, "s": 1.0, "f": 0, "x": 1.0, "z": 1.0})
	var w2: PackedByteArray = ed.m["water"]
	w2[ed._cell(-60.0, 0.0)] = 1
	ed.m["water"] = w2
	var rep: Dictionary = _CMap.rule_report(ed.m)
	verdict("C1 «Проверить» видит ёлку в воде и реку на вершине", int(rep["peak"]) >= 1 and not (rep["why"] as Dictionary).is_empty(), str(rep["why"]))
	ed.fix_rules()
	var r2: Dictionary = _CMap.rule_report(ed.m)
	verdict("C2 «Починить» снимает и это", int(r2["peak"]) == 0 and not (r2["why"] as Dictionary).keys().any(func(k): return String(k).begins_with("Природа")), str(r2["why"]))
	verdict("C3 отмена возвращает", ed.undo() and int(_CMap.rule_report(ed.m)["peak"]) >= 1, "")
	for nm in _CMap.BUILTIN:
		var mm: Dictionary = _CMap.load_file(nm)
		var r3: Dictionary = _CMap.rule_report(mm)
		print("  карта %s: нарушения %s, вода на вершине %d" % [nm, r3["why"], r3["peak"]])
	# Цена мазка на большой карте
	ed.open_map("Main 2")
	await pf(4)
	var t0: int = Time.get_ticks_usec()
	ed._rebuild_objects()
	var one: float = float(Time.get_ticks_usec() - t0) * 0.001
	ed.brush_size = 3
	ed.set_brush("g_dark")
	ed._lmb = true
	var r0: int = ed.rebuilds
	var worst := 0.0
	for k in range(30):
		ed.paint_at(Vector3(-100.0 + k, 0, 20), k == 0)
		var t1: int = Time.get_ticks_usec()
		await get_tree().process_frame
		worst = maxf(worst, float(Time.get_ticks_usec() - t1) * 0.001)
	var rb: int = ed.rebuilds - r0
	ed._lmb = false
	verdict("D1 мазок краской спрайты не пересобирает", (rb <= 1) == _Opt.editor_lazy_rebuild, "пересборок %d за 30 мазков, одна стоит %.1f мс, худший кадр %.1f мс" % [rb, one, worst])
	_finish()
