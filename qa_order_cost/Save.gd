extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «КЛИК [A] / АТАКИ НА СЕЙВЕ ВЛАДЕЛЬЦА» (партия .exe 30.11.2026)
## Грузит слот, через 4 игровые секунды выделяет всю боевую армию игрока и
## меряет клик [A] в точку за бродом по этапам, клик [A] целиком и ПКМ-атаку
## по ближнему к броду чужому. Измеритель, вердиктов нет.
##   <godot> --headless --path . res://qa_order_cost/Save.tscn -- nowait=1 slot=7 [knob=…]
## ═══════════════════════════════════════════════════════════════════════════
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _OptP := preload("res://scripts/perf_config.gd")
var slot := 7
var REPS := 2
var is_driver := false
var _started := false
var _wall0 := 0
var sm = null
var main = null
var cam: Camera3D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_order_cost/Save.gd").new()
	drv.set("is_driver", true)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if Time.get_ticks_msec() - _wall0 > 500000:
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Unit.game_sec <= 0.0:
		return
	_started = true
	_run()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _scr(p: Vector3) -> Vector2:
	return cam.unproject_position(Vector3(p.x, GameManager.get_terrain_height(p.x, p.z) + 0.8, p.z))

func _select_army() -> int:
	sm._clear_selection()
	var n := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.faction != Constants.FACTION_PLAYER or un.is_dead() or un.garrisoned or un is Worker or un.squad_id <= 0:
			continue
		sm._select(un)
		n += 1
	GameManager.on_selection_changed(sm.selected_units)
	return n

func _stages(title: String, over: Vector3) -> void:
	var scr: Vector2 = _scr(over)
	var cmd = sm._squad_cmd()
	var sids: Dictionary = {}
	var st: Array = [
		["взвести [A]", func(): sm.set_attack_move_armed(true)],
		["снять [A]", func(): sm.set_attack_move_armed(false)],
		["_over_ui", func(): sm._over_ui(scr)],
		["drop_castle_bound", func(): sm.drop_castle_bound()],
		["_purge_invalid", func(): sm._purge_invalid()],
		["_pick_at", func(): sm._pick_at(scr, sm.order_pick_mask())],
		["_screen_ray_hit", func(): sm._screen_ray_hit(scr, Constants.LAYER_GROUND)],
		["_selected_squads", func(): sids = cmd._selected_squads(sm)],
		["_drop_defense", func(): cmd._drop_defense(sids)],
		["march_selection_to", func(): sm.march_selection_to(over, false)],
		["_register_am", func(): cmd._register_am(sids, over, false, true)],
		["_flash_attack_move", func(): sm._flash_attack_move(over)],
		["_flash_destination", func(): sm._flash_destination(sm.selected_units, over, false)],
		["_order_marker(4)", func(): sm._order_marker(4)],
	]
	var line: Array = []
	var tot := 0.0
	for e in st:
		var is_m: bool = String(e[0]) == "march_selection_to"
		if is_m:
			_OptP.sys_reset()
		var t0: int = Time.get_ticks_usec()
		(e[1] as Callable).call()
		var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
		tot += ms
		if ms >= 0.15:
			line.append("%s %.2f" % [e[0], ms])
		if is_m:
			var rp: Array = _OptP.sys_report()
			rp.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
			var sub: Array = []
			for r in rp:
				if int(r[1]) >= 300 and sub.size() < 9:
					sub.append("%s %.1f(n=%d)" % [r[0], int(r[1]) * 0.001, int(r[3])])
			line.append("[" + ", ".join(sub) + "]")
	print("  %s: всего %.2f мс | %s" % [title, tot, ", ".join(line)])

func _whole(title: String, fn: Callable) -> void:
	var nav0: int = GameManager.nav_routes_built
	_OptP.sys_reset()
	var t0: int = Time.get_ticks_usec()
	fn.call()
	var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	var worst := 0.0
	var tot := 0.0
	var nf := 0
	while not sm._order_q.is_empty() and nf < 600:
		await get_tree().process_frame
		var spent: float = float(sm._ob_spent) * 0.001
		worst = maxf(worst, spent)
		tot += spent
		nf += 1
	var rp: Array = _OptP.sys_report()
	rp.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	var sub: Array = []
	for r in rp:
		var nm: String = String(r[0])
		if (nm.begins_with("cm_") or nm.begins_with("br_") or nm.begins_with("gm_") or nm.begins_with("gb_") or nm.begins_with("fm_") or nm.begins_with("ob_") or nm.begins_with("lf_") or nm == "selection") and int(r[1]) >= 500 and not nm.begins_with("cm_p") and not nm.begins_with("br_f"):
			sub.append("%s %.1f(n=%d)" % [nm, int(r[1]) * 0.001, int(r[3])])
	print("  %-36s клик %6.2f мс, A* на клике и в очереди %d | очередь: кадров %d, всего %.1f мс, худший кадр %.2f мс" % [
		title, ms, GameManager.nav_routes_built - nav0, nf, tot, worst])
	print("      части: %s" % ", ".join(sub))

func _run() -> void:
	Engine.max_fps = 0
	main = GameManager.main
	sm = main.selection_manager
	await frames(240)
	var ford: Vector3 = main.ford_point()
	cam = main.get("_camera") as Camera3D
	main.focus_camera_on(ford)
	await frames(20)
	for _i in range(6):
		await get_tree().process_frame
	main.set_process(false)
	cam.set_process(false)
	_OptP.sys_meter = true
	var n: int = _select_army()
	var sids: Array = sm.selected_squad_ids()
	var c: Vector3 = GameManager._centroid_of(sm.selected_units)
	# Точка за бродом — на берегу, противоположном армии
	var side: float = 1.0 if c.x < main.river_x(c.z) else -1.0
	var over := Vector3(ford.x + side * 24.0, 0.0, ford.z)
	var near := Vector3(ford.x - side * 14.0, 0.0, ford.z + 4.0)
	# Ближний к точке за бродом чужой
	var foe: Unit = null
	var best := INF
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.faction == Constants.FACTION_PLAYER or un.is_dead() or un.garrisoned:
			continue
		var d: float = un.global_position.distance_to(over)
		if d < best:
			best = d
			foe = un
	print("\n═════ ЗОНД qa_order_cost/Save: слот %d, t=%.0f, живых %d, отрядов всего %d; выделено бойцов %d, отрядов %d; центр армии (%.0f, %.0f), брод (%.0f, %.0f), до ближнего чужого от точки %.0f м ═════" % [
		slot, Unit.game_sec, GameManager._live_units.size(), GameManager.squads.size(), n, sids.size(), c.x, c.z, ford.x, ford.z, best])
	for rep in range(REPS):
		_select_army()
		await frames(10)
		await _stages("[A] за брод, этапы", over)
		await frames(120)
		_select_army()
		await frames(10)
		await _whole("[A] за брод, клик целиком", func():
			sm.set_attack_move_armed(true)
			sm._consume_attack_move_click(_scr(over)))
		await frames(120)
		_select_army()
		await frames(10)
		await _whole("[A] к броду, свой берег", func():
			sm.set_attack_move_armed(true)
			sm._consume_attack_move_click(_scr(near)))
		await frames(120)
		_select_army()
		await frames(10)
		await _whole("ПКМ-ход за брод", func(): sm._handle_right_click(_scr(over)))
		await frames(120)
		_select_army()
		await frames(10)
		var la := Vector3(over.x, 0.0, over.z - 30.0)
		var lb := Vector3(over.x, 0.0, over.z + 30.0)
		await _whole("ПКМ-растяг 60 м за бродом", func(): sm._execute_line_formation(la, lb))
		await frames(120)
		_select_army()
		await frames(10)
		await _whole("[A]-растяг 60 м за бродом", func(): sm.attack_move_line(la, lb))
		await frames(120)
		if foe != null and is_instance_valid(foe) and not foe.is_dead():
			_select_army()
			await frames(10)
			var keep = sm.qa_pick_override
			sm.qa_pick_override = foe
			await _whole("ПКМ-атака чужого (%s)" % foe.stat_id, func(): sm._handle_right_click(_scr(foe.global_position)))
			await frames(120)
			_select_army()
			await frames(10)
			if is_instance_valid(foe) and not foe.is_dead():
				var fp: Vector3 = foe.global_position
				await _whole("[A] по чужому", func():
					sm.set_attack_move_armed(true)
					sm._consume_attack_move_click(_scr(fp)))
			sm.qa_pick_override = keep
			await frames(120)
	# Колокол «рабочие в замок»: цена кадра клика и худший кадр раздачи
	var nw := 0
	for w in get_tree().get_nodes_in_group("workers"):
		if w is Worker and (w as Unit).faction == Constants.FACTION_PLAYER and not (w as Unit).is_dead() and not (w as Unit).garrisoned:
			nw += 1
	var tb: int = Time.get_ticks_usec()
	GameManager.toggle_worker_alert(Constants.FACTION_PLAYER)
	var bell_ms: float = float(Time.get_ticks_usec() - tb) * 0.001
	var bw := 0.0
	var bf := 0
	while not GameManager._shelter_q.is_empty() and bf < 300:
		var t1: int = Time.get_ticks_usec()
		GameManager._shelter_drain()
		bw = maxf(bw, float(Time.get_ticks_usec() - t1) * 0.001)
		bf += 1
	print("  Колокол: рабочих %d, кадр клика %.2f мс, порций после %d, худшая порция %.2f мс" % [nw, bell_ms, bf, bw])
	print("═════ КОНЕЦ ═════")
	get_tree().quit()
