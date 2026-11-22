extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД ТЗ 14.11.2026 («FPS при приказе большой группе», ручка order_batch)
## ═══════════════════════════════════════════════════════════════════════════
## A — раздвижка коробок в ядре (ArmyCore.SeparateBoxes) бит в бит равна
##     GDScript-циклу SelectionManager._separate_boxes.
## B — две одинаковые армии (20 отрядов × 30) в двух площадках: приказ без
##     ручки и с ручкой даёт ТЕ ЖЕ посты бойцов (в осях своей площадки), кадр
##     клика с ручкой заметно короче, очередь раздаётся за конечное число кадров.
## C — отменa: новый приказ отряду, стоящему в очереди, побеждает; Backspace
##     (halt_selection) после большого приказа — отложенное не исполняется.
## Запуск: godot --headless --path . res://qa_order_batch/Test.tscn

const F := Constants.FACTION_PLAYER
const _Opt := preload("res://scripts/perf_config.gd")

var main: Node = null
var fails: int = 0
var total: int = 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд завис")
		print("  провалов: сторож")
		get_tree().quit(2))

func verdict(name: String, ok: bool, info: String = "") -> void:
	total += 1
	if not ok:
		fails += 1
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

func _squad(uid: String, at: Vector3, n: int, cols: int, face: Vector3) -> Array:
	var sid: int = GameManager.new_squad(F, uid)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3(float(i % cols) * 0.7, 0.0, float(i / cols) * 0.7)
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = F
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		slots.append(u.global_position)
		men.append(u)
	GameManager.squad_set_formation(sid, slots, face, false)
	return men

func _army(origin: Vector3, face: Vector3, side: Vector3, nsq: int) -> Array:
	var out: Array = []
	var kinds := ["spearman", "warrior", "archer", "spearman", "warrior"]
	for q in range(nsq):
		var at: Vector3 = origin + side * (float(q % 5) * 8.0 - 16.0) - face * (float(q / 5) * 6.0)
		out.append(_squad(kinds[q % kinds.size()], at, 30, 10, face))
	return out

func _select(sel, squads: Array) -> void:
	sel._clear_selection()
	for men in squads:
		for u in (men as Array):
			sel._select(u)

func _run() -> void:
	seed(141127)
	Engine.max_fps = 0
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
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and (u as Unit).faction != F:
			(u as Node).queue_free()
	var sel = main.selection_manager
	main.set_process(false)

	# ── A: раздвижка коробок ─────────────────────────────────────────────
	print("── A: ArmyCore.SeparateBoxes против GDScript")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var same := true
	var worst := ""
	for trial in range(12):
		var n: int = 3 + trial * 7
		var offs: Array = []
		var halfs: Array = []
		for i in range(n):
			offs.append(Vector3(rng.randf_range(-30, 30), 0.0, rng.randf_range(-20, 20)))
			halfs.append(Vector2(rng.randf_range(2.0, 6.0), rng.randf_range(1.0, 4.0)))
		var course := Vector3(rng.randf_range(-1, 1), 0.0, rng.randf_range(-1, 1)).normalized()
		var across := Vector3(-course.z, 0.0, course.x)
		for pref in [true, false]:
			_Opt.order_batch = false
			var r0: Array = sel._separate_boxes(offs, halfs, course, across, pref)
			_Opt.order_batch = true
			var r1: Array = sel._separate_boxes(offs, halfs, course, across, pref)
			for i in range(n):
				if not (r0[i] as Vector3).is_equal_approx(r1[i] as Vector3) or (r0[i] as Vector3) != (r1[i] as Vector3):
					same = false
					worst = "n=%d pref=%s i=%d %s / %s" % [n, pref, i, str(r0[i]), str(r1[i])]
					break
	verdict("A1 раздвижка в ядре бит в бит равна GDScript (12 наборов × 2)", same, worst)

	# ── B: две одинаковые армии ──────────────────────────────────────────
	print("── B: приказ 600 бойцам — посты те же, кадр клика короче")
	var anchor: Vector3 = main.PLAYER_BASE_ANCHOR
	var lair: Node3D = GameManager.troll_lair as Node3D
	var lp: Vector3 = lair.global_position if lair != null else anchor + Vector3(80, 0, 0)
	var to_base: Vector3 = anchor - lp
	to_base.y = 0.0
	to_base = to_base.normalized()
	var face: Vector3 = -to_base
	var side := Vector3(face.z, 0.0, -face.x)
	var spot: Vector3 = lp + to_base * 80.0
	spot.y = 0.0
	var oa: Vector3 = spot - side * 45.0
	var ob: Vector3 = spot + side * 45.0
	_wipe(oa, 50.0)
	_wipe(ob, 50.0)
	await pframes(5)
	var army_a: Array = _army(oa, face, side, 20)
	var army_b: Array = _army(ob, face, side, 20)
	await pframes(20)
	var dest_a: Vector3 = oa + face * 25.0
	var dest_b: Vector3 = ob + face * 25.0
	# Выкл
	_Opt.order_batch = false
	_select(sel, army_a)
	var t0: int = Time.get_ticks_usec()
	sel.march_selection_to(dest_a, false)
	var ms_off: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var posts_a: Array = []
	for men in army_a:
		for u in (men as Array):
			posts_a.append((u as Unit).post_pos - oa)
	# Вкл
	_Opt.order_batch = true
	_select(sel, army_b)
	var d0: int = sel.order_q_deferred
	t0 = Time.get_ticks_usec()
	sel.march_selection_to(dest_b, false)
	var ms_on: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var deferred: int = sel.order_q_deferred - d0
	var frames := 0
	while not (sel._order_q as Array).is_empty() and frames < 600:
		await get_tree().process_frame
		frames += 1
	var maxd := 0.0
	var k := 0
	for men in army_b:
		for u in (men as Array):
			var pb: Vector3 = (u as Unit).post_pos - ob
			var pa: Vector3 = posts_a[k]
			maxd = maxf(maxd, Vector2(pb.x - pa.x, pb.z - pa.z).length())
			k += 1
	print("  кадр клика: выкл %.1f мс, вкл %.1f мс; отложено бойцов %d; очередь раздана за %d кадров" % [
		ms_off, ms_on, deferred, frames])
	verdict("B1 с ручкой приказ ушёл в очередь (бойцов отложено > 0)", deferred > 0, "отложено %d" % deferred)
	verdict("B2 очередь раздана целиком", (sel._order_q as Array).is_empty(), "кадров %d" % frames)
	verdict("B3 посты бойцов те же, что без ручки (≤ 0.05 м в осях площадки)", maxd <= 0.05, "max %.3f м" % maxd)
	verdict("B4 кадр клика с ручкой хотя бы вдвое короче", ms_on * 2.0 <= ms_off, "%.1f против %.1f мс" % [ms_on, ms_off])
	var moving := 0
	var all_n := 0
	for men in army_b:
		for u in (men as Array):
			all_n += 1
			if (u as Unit).state == Unit.State.MOVING:
				moving += 1
	verdict("B5 все бойцы получили приказ (в ходу)", moving >= all_n - 2, "%d из %d" % [moving, all_n])
	await pframes(60)

	# ── C: отмена отложенного ─────────────────────────────────────────────
	print("── C: новый приказ и Backspace перебивают очередь")
	var dest_b2: Vector3 = ob - face * 10.0
	_select(sel, army_b)
	sel.march_selection_to(dest_b2, false)
	var last: Array = army_b[army_b.size() - 1]
	var queued_last := false
	for e in (sel._order_q as Array):
		if int((e as Array)[0]) == (last[0] as Unit).squad_id:
			queued_last = true
	var dest_one: Vector3 = ob + side * 30.0 + face * 10.0
	_select(sel, [last])
	sel.march_selection_to(dest_one, false)
	while not (sel._order_q as Array).is_empty():
		await get_tree().process_frame
	var cpost := Vector3.ZERO
	for u in last:
		cpost += (u as Unit).post_pos
	cpost /= float(last.size())
	verdict("C1 последний отряд стоял в очереди большого приказа", queued_last)
	verdict("C2 новый приказ отряду в очереди побеждает отложенный",
		Vector2(cpost.x - dest_one.x, cpost.z - dest_one.z).length() < 8.0,
		"центр постов в %.1f м от новой точки" % Vector2(cpost.x - dest_one.x, cpost.z - dest_one.z).length())
	await pframes(30)
	# Backspace сразу после большого приказа
	var dest_a3: Vector3 = oa - face * 20.0
	_select(sel, army_a)
	sel.march_selection_to(dest_a3, false)
	var q_before: int = (sel._order_q as Array).size()
	sel.halt_selection()
	var halted_at: Array = []
	for men in army_a:
		for u in (men as Array):
			halted_at.append((u as Unit).global_position)
	var fr := 0
	while not (sel._order_q as Array).is_empty() and fr < 600:
		await get_tree().process_frame
		fr += 1
	var near_dest := 0
	k = 0
	for men in army_a:
		for u in (men as Array):
			var pp: Vector3 = (u as Unit).post_pos
			if Vector2(pp.x - dest_a3.x, pp.z - dest_a3.z).length() < 15.0 \
					and Vector2(pp.x - (halted_at[k] as Vector3).x, pp.z - (halted_at[k] as Vector3).z).length() > 1.0:
				near_dest += 1
			k += 1
	verdict("C3 Backspace после большого приказа: отложенное не исполнено (в очереди было %d)" % q_before,
		q_before > 0 and near_dest == 0, "постов у отменённой точки %d" % near_dest)

	print("  провалов: %d из %d" % [fails, total])
	get_tree().quit(0)
