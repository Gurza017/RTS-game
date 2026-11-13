extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_CASTLE_CLICK — ПКМ «в замок» срабатывает с первого раза (ТЗ 12.11.2026,
## п. 3). Headless. Ручка castle_click_queue, серия без/с ручкой.
## ═══════════════════════════════════════════════════════════════════════════
##   A  ПКМ по СВОЕМУ бойцу, стоящему на рисунке крепости (у ворот) —
##      выделенный отряд идёт в гарнизон, а не маршем в точку.
##   B  ПКМ по стене ПОЛНОЙ крепости — отряд в очереди лечения у неё, а не
##      марш в центр здания.
##   K  контроль без ручки — печать, вердикта нет.
## Запуск: godot --headless --path . res://qa_castle_click/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var sm = null
var cam: Camera3D = null
var keep: Castle = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	_Opt.castle_click_queue = true
	print("\n═════ ИТОГ qa_castle_click: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	sm = main.selection_manager
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		GameManager.fog = null
	await frames(4)
	var site := Vector3(-90.0, 0.0, 90.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and Vector2((u as Node3D).global_position.x - site.x,
				(u as Node3D).global_position.z - site.z).length() < 60.0:
			(u as Unit).take_damage(1.0e9, null)
	await pframes(4)
	keep = Castle.new()
	keep.faction = Constants.FACTION_PLAYER
	main.world_add(keep)
	keep.global_position = Vector3(site.x, GameManager.get_terrain_height(site.x, site.z), site.z)
	await pframes(6)
	cam = main.get("_camera") as Camera3D
	main.focus_camera_on(keep.global_position)
	await pframes(10)
	await frames(6)
	main.set_process(false)
	cam.set_process(false)

	var a_off: bool = await _case_a(false)
	var a_on: bool = await _case_a(true)
	print("\n  K-A без ручки: клик по своему у стены → гарнизон %s" % str(a_off))
	verdict("A1 с ручкой ПКМ по своему бойцу у стены заводит выделенный отряд в крепость", a_on)

	var b_off: Dictionary = await _case_b(false)
	var b_on: Dictionary = await _case_b(true)
	print("  K-B без ручки: полная крепость → очередь %s, марш в здание %s" % [str(b_off["queued"]), str(b_off["into"])])
	verdict("B1 с ручкой ПКМ по полной крепости ставит отряд в очередь лечения", bool(b_on["queued"]))
	verdict("B2 с ручкой отряд не марширует в центр здания", not bool(b_on["into"]),
		"до центра у цели приказа %.1f м" % float(b_on["goal_d"]))
	_finish()

func _spawn_squad(n: int, at: Vector3) -> int:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "spearman")
	for i in range(n):
		var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		u.global_position = at + Vector3(float(i % 5) * 0.7 - 1.4, 0.0, float(i / 5) * 0.7)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	return [] if sq == null else ((sq as Dictionary)["members"] as Array).duplicate()

func _select(sid: int) -> void:
	sm.selected_units = []
	for m in _members(sid):
		(m as Unit).set_selected(true)
		if not (m in sm.selected_units):
			sm.selected_units.append(m)
	sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)

func _kill_squad(sid: int) -> void:
	for m in _members(sid):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).take_damage(1.0e9, null)

func _case_a(knob: bool) -> bool:
	_Opt.castle_click_queue = knob
	print("\n═════ A %s РУЧКИ ═════" % ("С" if knob else "БЕЗ"))
	var face: Vector3 = keep.facade_dir()
	var mine: int = _spawn_squad(10, keep.global_position + face * (keep.ring_radius() + 20.0))
	# Свой отряд стоит НА рисунке крепости: у ворот, перед стеной
	var block: int = _spawn_squad(10, keep.global_position + face * 0.5 + Vector3(-1.0, 0.0, 0.0))
	await pframes(6)
	_select(mine)
	await pframes(2)
	var bu: Unit = _members(block)[2] as Unit
	var scr: Vector2 = cam.unproject_position(bu.global_position + Vector3(0.0, 1.0, 0.0))
	var hit = sm._pick_at(scr, sm.order_pick_mask())["target"]
	print("  под курсором: %s" % ("свой боец" if hit is Unit else str(hit)))
	sm._handle_right_click(scr)
	await pframes(4)
	var ok: bool = keep._incoming.has(mine) or keep._slot_of(mine) >= 0
	print("  в гарнизон идёт: %s, через бойца отдано крепости: %d" % [str(ok), int(sm.castle_click_through)])
	keep._incoming.erase(mine)
	_kill_squad(mine)
	_kill_squad(block)
	await pframes(10)
	return ok

func _case_b(knob: bool) -> Dictionary:
	_Opt.castle_click_queue = knob
	print("\n═════ B %s РУЧКИ ═════" % ("С" if knob else "БЕЗ"))
	# Заполнить лазарет: отряды по одному бойцу садятся сразу
	var fillers: Array = []
	var guard := 0
	while keep.garrison.size() + keep._incoming.size() < keep.garrison_limit() and guard < 20:
		guard += 1
		var f: int = _spawn_squad(1, keep.global_position + keep.facade_dir() * 30.0)
		await pframes(1)
		if not keep.garrison_now(f):
			_kill_squad(f)
			break
		fillers.append(f)
	print("  в крепости %d из %d" % [keep.garrison.size(), keep.garrison_limit()])
	var face: Vector3 = keep.facade_dir()
	var mine: int = _spawn_squad(10, keep.global_position + face * (keep.ring_radius() + 20.0))
	await pframes(6)
	_select(mine)
	await pframes(2)
	var top: float = keep._draw_base_y + 6.0
	var aim: Vector3 = keep.global_position + Vector3(keep._draw_cx, keep._draw_base_y + (top - keep._draw_base_y) * 0.5, keep._draw_z)
	var scr: Vector2 = cam.unproject_position(aim)
	var hit = sm._pick_at(scr, sm.order_pick_mask())["target"]
	print("  под курсором: %s" % ("КРЕПОСТЬ" if hit == keep else str(hit)))
	sm._handle_right_click(scr)
	await pframes(4)
	var queued: bool = GameManager.squad_in_heal_queue(mine)
	# Цель хода бойцов: ближе ринга к центру = «марш в стену»
	var goal_d := 999.0
	for m in _members(mine):
		var u := m as Unit
		var g: Variant = u.get("move_target")
		if g is Vector3:
			goal_d = minf(goal_d, Vector2((g as Vector3).x - keep.global_position.x, (g as Vector3).z - keep.global_position.z).length())
	var into: bool = goal_d < keep.ring_radius() - 0.5
	print("  очередь %s, ближайшая цель хода от центра %.1f м (кольцо %.1f)" % [str(queued), goal_d, keep.ring_radius()])
	GameManager.squad_cancel_heal_queue(mine)
	_kill_squad(mine)
	await pframes(10)
	return {"queued": queued, "into": into, "goal_d": goal_d}
