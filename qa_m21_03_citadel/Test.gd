extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026: цитадель — охрана, захват удержанием, штандарт, печати, сейв.
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_03_citadel"

func _run() -> void:
	_CMap.selected = _CMap.load_file("Main 2")
	Engine.max_fps = 0
	GameManager.truce_override = 0
	keep_world = true
	await _boot()
	_quiet()
	await _cases()
	_finish()

func _cases() -> void:
	var ct = null
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if String(b.building_id) == "citadel": ct = b
	verdict("A1 цитадель стоит", ct != null, "")
	if ct == null: return
	var guard := 0
	var gu: Array = []
	for u in GameManager.unit_grid.query_radius(ct.global_position, 20.0):
		if is_instance_valid(u) and u is Unit and int(u.faction) == Constants.FACTION_GOBLIN:
			guard += 1
			gu.append(u)
	verdict("A2 охрана на верхнем ярусе", guard >= 50 and gu.all(func(u): return u.global_position.y > 6.0), "бойцов %d" % guard)
	verdict("A3 над цитаделью штандарт орды", int(ct.faction) == Constants.FACTION_GOBLIN and ct.flag_visible(), "")
	for n in get_tree().get_nodes_in_group("all_units"): (n as Node).queue_free()
	await frames(6)
	var at: Vector3 = ct.global_position + Vector3(-3, 0, 6)
	var sid: int = _squad("spearman", P, at, 20, 10)
	await gsec(5.0)
	verdict("B1 через 5 с ещё не взята", int(ct.faction) != P and ct.capture_progress() > 0.2, "доля %.2f" % ct.capture_progress())
	var foe: int = _squad("warrior", E, at + Vector3(4, 0, 0), 1, 1)
	for u2 in _members(sid) + _members(foe): u2.set_tick(false)
	await gsec(1.0)
	verdict("B2 чужой в круге срывает захват", ct.capture_progress() == 0.0, "")
	for u3 in _members(foe): u3.queue_free()
	await gsec(11.0)
	verdict("B3 удержали 10 с — цитадель наша", int(ct.faction) == P, "сторона %d" % ct.faction)
	await gsec(2.0)
	verdict("B4 штандарт поднят доверху", ct.flag_visible() and ct._flag_k >= 1.0 and ct._flag.position.y > 4.0, "высота %.1f м" % ct._flag.position.y)
	verdict("C1 рабочих не принимает, золота не даёт", not ct.has_room() and ct.income_per_sec() == 0.0 and not ct.needs_repair(), "")
	var hp: float = ct.current_health
	ct.take_damage(500.0, null)
	verdict("C2 не ломается", ct.current_health == hp, "")
	var got: Array = []
	GameManager.fort_seal_gained.connect(func(f, n): got.append([f, n]))
	var s0: int = GameManager.fort_seal_count(P)
	ct._seal_t = ct.SEAL_SEC - 0.5
	await gsec(1.2)
	verdict("D1 печать крепости за минуту удержания", GameManager.fort_seal_count(P) == s0 + 1 and got.size() == 1, str(got))
	_select([ct])
	await pf(3)
	verdict("D2 панель цитадели — печати, без «рабочих»", String(main.hud.info_label.text).contains("печатей"), main.hud.info_label.text)
	var SL = preload("res://scripts/SaveLoadManager.gd")
	var meta: Dictionary = SL._capture_meta(main)
	var nb = SL._make_building("citadel")
	verdict("E1 сейв: печати в файле, фабрика знает цитадель", int((meta.get("fort_seals", {}) as Dictionary).get(P, 0)) == s0 + 1 and nb != null, "")
	if nb != null: nb.free()
