extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЗАТОР У БРОДА» (партия .exe 27.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## В партии у западного берега брода (x −20…−8, z −30…+5) — 14 вызволений,
## 5 петель пути, отряды рвутся. Зонд печатает карту проходимости у брода и
## ведёт группу отрядов через реку приказом игрока (групповой ПКМ), раз в 5 с
## пишет, кто где и кто стоит.
##   godot --headless --path . res://qa_ford_jam/Probe.tscn -- nowait=1 [sec=90] [z=-22] [n=4] [dir=1]
## Вердиктов нет — измеритель.

const F := Constants.FACTION_PLAYER

var main = null
var sm = null
var _sec := 90.0
var _z := -22.0
var _n := 4
var _dir := 1.0
var _gx := INF
var _gz := INF

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("sec="): _sec = float(s.substr(4))
		if s.begins_with("z="): _z = float(s.substr(2))
		if s.begins_with("n="): _n = int(s.substr(2))
		if s.begins_with("dir="): _dir = float(s.substr(4))
		if s.begins_with("gx="): _gx = float(s.substr(3))
		if s.begins_with("gz="): _gz = float(s.substr(3))
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 500 с")
		get_tree().quit())
	add_child(dog)
	dog.start()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _squad(kind: String, at: Vector3, n: int, cols: int) -> Array:
	var sid: int = GameManager.new_squad(F, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = F
		main.world_add(u)
		var p: Vector3 = at + Vector3(float(i / cols) * 0.7, 0.0, (float(i % cols) - float(cols) * 0.5) * 0.7)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _map(fx: float) -> void:
	print("\n── Карта проходимости у брода (# вода/стена, . суша, T лес; шаг 1 м по x, 2 м по z) ──")
	print("   ось русла у z=0: x=%.1f; полоса хода брода |z| < %.1f; полуширина русла+откос %.1f" % [
		fx, main.ford_walk_half(), float(main.RIVER_HALF_W) + float(main.RIVER_BANK)])
	var z: float = -34.0
	while z <= 20.0:
		var row := ""
		var x: float = fx - 30.0
		while x <= fx + 30.0:
			var ch := "."
			if not GameManager.is_passable(x, z):
				ch = "#"
			elif GameManager.army != null and GameManager.army.has_method("forest_at") and GameManager.army.forest_at(x, z):
				ch = "T"
			row += ch
			x += 1.0
		print("  z=%+5.0f  %s   ось x=%+.1f" % [z, row, main.river_x(z)])
		z += 2.0

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(12):
		await get_tree().process_frame
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = main.selection_manager
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	await pframes(10)
	var ford: Vector3 = main.ford_point()
	_map(ford.x)
	# Отряды — колонной отрядов на своём берегу, в 30-60 м от воды
	var all: Array = []
	var squads: Array = []
	var kinds: Array = ["spearman", "spearman", "archer", "swordsman", "horseman", "spearman", "archer", "warrior"]
	for i in range(_n):
		var kind: String = kinds[i % kinds.size()]
		var cnt: int = 60 if kind == "spearman" else 30
		var at := Vector3(ford.x - _dir * (32.0 + float(i / 2) * 14.0), 0.0, _z + (float(i % 2) - 0.5) * 26.0)
		var men: Array = _squad(kind, at, cnt, 20 if cnt == 60 else 10)
		squads.append(men)
		all.append_array(men)
	await pframes(30)
	var goal := Vector3(ford.x + _dir * 45.0, 0.0, _z)
	if _gx != INF:
		goal = Vector3(_gx, 0.0, _gz if _gz != INF else _z)
	print("\n── Приказ: %d отрядов (%d бойцов) с x=%.0f на точку (%.0f, %.0f), групповой ПКМ ──" % [squads.size(), all.size(), ford.x - _dir * 32.0, goal.x, goal.z])
	sm._clear_selection()
	for u in all:
		sm._select(u)
	sm._issue_group_grid_move(all, goal, false)
	var t0: float = Unit.game_sec
	var last: Dictionary = {}
	var still: Dictionary = {}
	var next: float = 5.0
	while Unit.game_sec - t0 < _sec:
		await pframes(10)
		var t: float = Unit.game_sec - t0
		if t < next:
			continue
		next += 5.0
		var west: int = 0
		var wet: int = 0
		var east: int = 0
		var moving: int = 0
		var stuck: int = 0
		for u in all:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var p: Vector3 = (u as Unit).global_position
			var side: float = (p.x - main.river_x(p.z)) * _dir
			if side < -8.0: west += 1
			elif side > 8.0: east += 1
			else: wet += 1
			var mv: bool = int((u as Unit).state) == 1
			if mv: moving += 1
			var id: int = (u as Unit).get_instance_id()
			if last.has(id) and mv and (last[id] as Vector3).distance_to(p) < 0.5:
				still[id] = int(still.get(id, 0)) + 1
				if int(still[id]) >= 2:
					stuck += 1
			else:
				still[id] = 0
			last[id] = p
		print("  t=%3.0f  свой берег %3d | в воде/на откосе %3d | тот берег %3d | идут %3d | идут и стоят ≥10 с: %d | вызволений %d, пропавших %d" % [
			t, west, wet, east, moving, stuck, int(GameManager.probes.unstuck_notes) if GameManager.probes != null else -1, all.size() - west - wet - east])
	print("\n── Кто идёт и стоит (≥ 10 с без 0.5 м) ──")
	var shown: int = 0
	for u in all:
		if not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var un := u as Unit
		if int(still.get(un.get_instance_id(), 0)) < 2:
			continue
		shown += 1
		if shown > 25:
			continue
		var p: Vector3 = un.global_position
		var wp := "—"
		if un._route_i < un._route.size():
			var w: Vector3 = un._route[un._route_i]
			wp = "(%.1f, %.1f) %d/%d проходима=%s" % [w.x, w.z, un._route_i, un._route.size(), str(GameManager.is_passable(w.x, w.z))]
		print("  %s отр.%d в (%.1f, %.1f) сост.%d цель хода (%.1f, %.1f) угол маршрута %s | брод-этап %d | проходимо под ногами=%s" % [
			String(un.stat_id), un.squad_id, p.x, p.z, int(un.state), un.move_target.x, un.move_target.z, wp, un._route_ford_i,
			str(GameManager.is_passable(p.x, p.z))])
	print("  всего стоящих: %d из %d" % [shown, all.size()])
	print("
── Где встали отряды ──")
	for men in squads:
		var xs: Array = []
		var zs: Array = []
		var wetn: int = 0
		var sid: int = 0
		for u in men:
			if is_instance_valid(u) and not (u as Unit).is_dead():
				sid = (u as Unit).squad_id
				xs.append((u as Unit).global_position.x)
				zs.append((u as Unit).global_position.z)
				if not GameManager.is_passable((u as Unit).global_position.x, (u as Unit).global_position.z):
					wetn += 1
		xs.sort(); zs.sort()
		var c: Vector2 = GameManager.squad_centre_xz(sid)
		var slots_wet: int = 0
		var slots_n: int = 0
		for u in men:
			if is_instance_valid(u):
				slots_n += 1
				var pp: Vector3 = (u as Unit).post_pos
				if not GameManager.is_passable(pp.x, pp.z):
					slots_wet += 1
		print("  отр.%d %s: центр (%.1f, %.1f), x %.1f…%.1f, z %.1f…%.1f | в непроходимом стоит %d | постов в непроходимом %d из %d" % [
			sid, GameManager.squad_type(sid), c.x, c.y, float(xs[0]), float(xs[-1]), float(zs[0]), float(zs[-1]), wetn, slots_wet, slots_n])
	print("\n═════ ИТОГ qa_ford_jam: вызволений %d ═════" % (int(GameManager.probes.unstuck_notes) if GameManager.probes != null else -1))
	get_tree().quit()
