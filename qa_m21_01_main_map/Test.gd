extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026: Main — карта по умолчанию; партия на ней — прежний генератор на зерне
## сейва «test». A/B: knob=map_gen_seed:0 — карта из клеток файла.
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_01_main_map"

func _run() -> void:
	Engine.max_fps = 0
	GameManager.truce_override = 0
	var on: bool = _Opt.map_gen_seed
	verdict("A1 меню: выбрана Main", _CMap.menu_pick == "Main", _CMap.menu_pick)
	var lst: Array = _CMap.list_maps()
	verdict("A2 Main, Main 2-4 — первыми в списке", lst.slice(0, 4) == ["Main", "Main 2", "Main 3", "Main 4"], str(lst))
	var mm = load("res://scenes/MainMenu.tscn").instantiate()
	get_tree().root.add_child(mm)
	await pf(4)
	var ob = mm._battle_map_opt
	verdict("A3 в списке «Сражения» стоит Main", ob != null and String(ob.get_item_metadata(ob.selected)) == "Main", str(ob.get_item_text(ob.selected)) if ob != null else "нет списка")
	mm.custom_map_pick("")
	verdict("A4 «случайная» выбирается", _CMap.menu_pick == "" and ob.selected == 0, "")
	mm.custom_map_pick("Main 3")
	verdict("A5 Main 3 — кооп-карта", _CMap.mode_of("Main 3") == "coop", "")
	mm.queue_free()
	await pf(2)
	var m: Dictionary = _CMap.load_file("Main")
	_CMap.selected = m
	await _boot()
	verdict("B1 партия на Main — генератор с зерном файла", (not _CMap.on and main.world_seed == int(m["gen_seed"])) == on, "зерно %d, своя карта %s" % [main.world_seed, _CMap.on])
	verdict("B2 размер прежний", is_equal_approx(main.MAP_HALF_X, float(m["half_x"])) and absf(main.MAP_HALF_Z - float(m["half_z"])) < 0.01, "%.1f × %.1f" % [main.MAP_HALF_X, main.MAP_HALF_Z])
	# Снимок клеток совпадает с живой картой: вода и брод
	var bad := 0
	var cols: int = int(m["cols"])
	var w: PackedByteArray = m["water"]
	for i in range(0, w.size(), 3):
		var x: float = -float(m["half_x"]) + (float(i % cols) + 0.5) * 2.0
		var z: float = -float(m["half_z"]) + (float(i / cols) + 0.5) * 2.0
		if absf(absf(x - main.river_x(z)) - 10.75) < 2.0: continue
		if (w[i] == _CMap.W_DEEP) != GameManager.is_water(x, z): bad += 1
	verdict("B3 вода снимка = вода карты", bad < 40, "расхождений %d" % bad)
	var trees: Array = _CMap.objects_of(m, "tree")
	var live := {}
	for n in main.world_root().get_children():
		if n is ResourceNode and int(n.resource_type) == Constants.RESOURCE_WOOD:
			live[Vector2i(roundi(n.global_position.x * 4.0), roundi(n.global_position.z * 4.0))] = true
	var hit := 0
	for t in trees:
		for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if live.has(Vector2i(roundi(float(t["x"]) * 4.0), roundi(float(t["z"]) * 4.0)) + d):
				hit += 1
				break
	verdict("B4 лес на тех же местах", hit > trees.size() * 0.97, "%d из %d" % [hit, trees.size()])
	_finish()
