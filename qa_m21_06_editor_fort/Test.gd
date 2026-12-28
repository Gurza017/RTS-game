extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026: предметы крепости в редакторе карт; Main из редактора теряет зерно.
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_06_editor_fort"

func _run() -> void:
	Engine.max_fps = 0
	var ed = load("res://scenes/MapEditor.tscn").instantiate()
	get_tree().root.add_child(ed)
	await pf(6)
	var n := 0
	var noart: Array = []
	var A = preload("res://scripts/fort/FortArt.gd")
	for b in ed.BRUSHES:
		if int(b["cat"]) == 12:
			n += 1
			for id in b.get("pids", []):
				if not A.has(id) or A.tex(id) == null: noart.append(id)
	verdict("A1 раздел «Старая крепость»", ed.CATS[12] == "Старая крепость" and n >= 30, "кистей %d" % n)
	verdict("A2 у всех кистей есть рисунок", noart.is_empty(), str(noart))
	ed._fill_brushes(12)
	await pf(2)
	verdict("A3 плитка раздела собрана", ed._brush_ids.size() == n, "%d" % ed._brush_ids.size())
	ed.new_map(1)
	ed.m["objects"] = []
	ed.brush_size = 1
	var k := 0
	for id2 in ["f_wall", "f_stairsr", "f_citadel", "f_stakes", "f_flag"]:
		ed.set_brush(id2)
		ed.paint_at(Vector3(-40.0 + k * 20.0, 0, 0), true)
		k += 1
	var objs: Array = ed.m["objects"]
	verdict("B1 предметы ставятся", objs.size() == 5, str(objs))
	verdict("B2 ступени помнят поворот", objs.size() > 1 and int(objs[1].get("r", 0)) == 1, "")
	ed._rebuild_objects()
	await pf(2)
	var back: Dictionary = _CMap.from_json(_CMap.to_json(ed.m))
	verdict("B3 файл читается обратно со всеми предметами", _CMap.valid(back) and (back["objects"] as Array).size() == 5 and _CMap.sanitize_fixes == 0, "")
	verdict("C1 открывается Main", ed.open_map("Main") and not ed.m.has("gen_seed"), "зерно снято: %s" % (not ed.m.has("gen_seed")))
	var ok2: bool = ed.open_map("Main 2")
	ed._rebuild_objects()
	await pf(3)
	var rep: Dictionary = ed.validate()
	verdict("C2 Main 2 открывается и проходит проверку", ok2 and bool(rep["ok"]), str(rep))
	ed.open_map("Main 3")
	rep = ed.validate()
	verdict("C3 Main 3 проходит проверку", bool(rep["ok"]), str(rep))
	_finish()
