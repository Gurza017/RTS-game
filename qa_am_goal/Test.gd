extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_AM_GOAL — [A] ПО ПОСТРОЙКЕ: МАРШ С БОЕМ, У СТЕНЫ ПОРЦИЯМИ
## (ТЗ 14.11.2026, третье письмо, узел 3; ручка perf_config.am_building_goal)
## ═══════════════════════════════════════════════════════════════════════════
## Живая карта, пень без стражи и часов (запас жизни конечный). 10 отрядов
## игрока (копья, мечи, луки) в ~70 м; на пути сбоку — отряд гоблинов.
## Клик [A] по пню путём игрока (_consume_attack_move_click).
##   A1 на подходе ни у одного рукопашного цель-пень, пока его отряд дальше
##      GOAL_ENGAGE_R + 3 м от стены (не «вся армия целится в стену»);
##   A2 рукопашных отрядов на пне одновременно не больше ёмкости кольца;
##   A3 гоблины на пути выбиты (марш с БОЕМ, а не марш);
##   A4 пень снесён;
##   A5 после сноса режим [A] снят со всех отрядов группы за 20 с;
##   A6 пока пень жив, у стены не было кадра «все отряды с целью-пнём»
##      (ждущие стоят строем) — на 10 отрядах ёмкость меньше состава.
## Запуск: godot --headless --path . res://qa_am_goal/Test.tscn

const F := Constants.FACTION_PLAYER
const LIMIT_SEC := 150.0
const _Opt := preload("res://scripts/perf_config.gd")

var main: Node = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд завис")
		print("  провалов: %d (сторож)" % (_fail + 1))
		get_tree().quit(2))

func verdict(name: String, ok: bool, info: String = "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [name, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + info) if info != "" else ""])

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _wipe(at: Vector3, r: float) -> void:
	main._clear_area_of_resources(at, r)
	main._clear_trees(at, r)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(at) < r:
				u.queue_free()

func _squad(uid: String, fac: int, at: Vector3, n: int, cols: int, face: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3(float(i % cols) * 0.7, 0.0, float(i / cols) * 0.7)
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		slots.append(u.global_position)
		men.append(u)
	GameManager.squad_set_formation(sid, slots, face, false)
	return men

func _run() -> void:
	seed(141127)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	var lair: Building = GameManager.troll_lair as Building
	if lair == null:
		verdict("A0 пень на карте", false)
		print("  провалов: %d" % _fail)
		get_tree().quit(1)
		return
	lair.set("sealed", false)
	lair.set_fog_hidden(false)
	lair.set("aggro_enabled", false)
	lair.max_health = 15000.0
	lair.current_health = 15000.0
	for c in lair.get_children():
		if c is Timer:
			(c as Timer).stop()
	for k in ["virt_trolls", "virt_gnoll_squads", "virt_big_squads", "virt_sheep"]:
		lair.set(k, 0)
	lair.set("_gnoll_alarmed", true)
	lair.set("frozen", false)
	var hid = lair.get("_hidden_gnolls")
	if hid is Array:
		for g in hid:
			if is_instance_valid(g):
				(g as Node).queue_free()
		(hid as Array).clear()
	var lp: Vector3 = lair.global_position
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and (u as Unit).faction != F:
			(u as Node).queue_free()
	await pframes(5)
	var to_base: Vector3 = (main.PLAYER_BASE_ANCHOR - lp)
	to_base.y = 0.0
	to_base = to_base.normalized()
	var spot: Vector3 = lp + to_base * 70.0
	spot.y = 0.0
	_wipe(spot, 40.0)
	main._clear_trees(lp.lerp(spot, 0.5), 40.0)
	await pframes(10)
	var face: Vector3 = -to_base
	var side := Vector3(face.z, 0.0, -face.x)
	var all: Array = []
	var kinds := ["spearman", "warrior", "archer", "spearman", "warrior"]
	for q in range(10):
		var uid: String = kinds[q % kinds.size()]
		var at: Vector3 = spot + side * (float(q % 5) * 8.0 - 16.0) - face * (float(q / 5) * 6.0)
		all.append_array(_squad(uid, F, at, 30, 10, face))
	# Гоблины на пути: на полпути, чуть сбоку от оси (в секторе марша)
	var mid: Vector3 = lp.lerp(spot, 0.55) + side * 4.0
	mid.y = 0.0
	var gobs: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, mid, 12, 4, -face)
	await pframes(30)
	var sel = main.selection_manager
	main.set_process(false)
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	if cam != null:
		cam.set_process(false)
		cam.global_position = lp + Vector3(0.0, 50.0, 40.0)
		cam.look_at(lp, Vector3.UP)
	await pframes(3)
	sel._clear_selection()
	for u in all:
		sel._select(u)
	var scr: Vector2 = cam.unproject_position(lp + Vector3(0.0, 2.0, 0.0))
	if sel._pick_at(scr, sel.order_pick_mask()).get("target") != lair:
		verdict("A0 клик попадает в пень", false)
		print("  провалов: %d" % _fail)
		get_tree().quit(1)
		return
	sel.set_attack_move_armed(true)
	sel._consume_attack_move_click(scr)
	var sc = sel._squad_cmd()
	var half: float = maxf(lair.build_size.x, lair.build_size.z) * 0.5
	var cap: int = int(sc._goal_cap(lair)) if _Opt.am_building_goal else 999
	var early_bad := 0
	var dosed_max := 0
	var all_on_goal := false
	var t0: int = Unit.game_ms()
	var dead_ms: int = -1
	var cleared_ms: int = -1
	var sids: Dictionary = {}
	for u in all:
		sids[(u as Unit).squad_id] = true
	while Unit.game_ms() - t0 < int(LIMIT_SEC * 1000.0):
		await pframes(10)
		var lair_alive: bool = is_instance_valid(lair) and not lair.is_dead()
		if lair_alive:
			var dosed := 0
			var on_goal_sq := 0
			for sid in sids:
				var sq: Variant = GameManager.squads.get(int(sid))
				if sq == null:
					continue
				var c: Vector2 = GameManager.squad_centre_xz(int(sid))
				var dw: float = Vector2(lp.x - c.x, lp.z - c.y).length() - half
				var melee := false
				var any_on := false
				for m in ((sq as Dictionary)["members"] as Array):
					if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
						continue
					melee = (m as Unit).pursues_target()
					if (m as Unit).attack_target == lair:
						any_on = true
				if any_on:
					on_goal_sq += 1
					if melee:
						dosed += 1
						if dw > float(sc.GOAL_ENGAGE_R) + 3.0 and not bool((sc._am.get(int(sid), {}) as Dictionary).get("arrived", false)):
							early_bad += 1
			dosed_max = maxi(dosed_max, dosed)
			if on_goal_sq >= sids.size():
				all_on_goal = true
		elif dead_ms < 0:
			dead_ms = Unit.game_ms()
		if dead_ms >= 0:
			var left := 0
			for sid in sids:
				if sc._am.has(int(sid)):
					left += 1
			if left == 0:
				cleared_ms = Unit.game_ms()
				break
			if Unit.game_ms() - dead_ms > 20000:
				break
	var gob_alive := 0
	for g in gobs:
		if is_instance_valid(g) and not (g as Unit).is_dead():
			gob_alive += 1
	verdict("A1 на подходе цель-пень не берётся издали", early_bad == 0, "замеров «издали» %d" % early_bad)
	verdict("A2 рукопашных отрядов на пне не больше ёмкости кольца", dosed_max <= cap,
		"максимум %d при ёмкости %d" % [dosed_max, cap])
	verdict("A3 гоблины на пути выбиты (марш с боем)", gob_alive == 0, "живых гоблинов %d из %d" % [gob_alive, gobs.size()])
	verdict("A4 пень снесён", dead_ms >= 0, "за %.1f с" % (float(dead_ms - t0) / 1000.0 if dead_ms >= 0 else -1.0))
	verdict("A5 после сноса режим [A] снят со всей группы за 20 с", cleared_ms >= 0,
		"%.1f с после сноса" % (float(cleared_ms - dead_ms) / 1000.0 if cleared_ms >= 0 else -1.0))
	verdict("A6 у живого пня не было «все отряды с целью-пнём»", not all_on_goal, "всех разом=%s" % all_on_goal)
	print("  [A] по пню: порций %d, ёмкость %d" % [int(sc.goal_engages), cap])
	print("═════ ИТОГ qa_am_goal: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(0)
