extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЦЕНА ПРИКАЗА» (партия .exe 29.11.2026): рывки 7-31 мс «между кадрами»
## на отпускании ПКМ/ЛКМ и Tab, «selection» 8-14 мс в тяжёлых кадрах при
## 3600-4200 бойцах. Ставит армию игрока (squads × 30, по умолчанию 100) и
## меряет: вызов обработчика (ввод), раздачу очереди order_batch по кадрам
## (selection), выделение и Tab. Headless, вердиктов нет — измеритель.
##   godot --headless --path . res://qa_order_cost/Probe.tscn -- nowait=1 [squads=N]
## ═══════════════════════════════════════════════════════════════════════════
const F := Constants.FACTION_PLAYER
const _OptP := preload("res://scripts/perf_config.gd")
var main = null
var sm = null
var hud = null
var _base := Vector3.ZERO
var _sq: Array = []      # массивы бойцов по отрядам

func _ready() -> void:
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 500.0
	dog.one_shot = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 500 с")
		get_tree().quit())
	add_child(dog)
	dog.start()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _arg(k: String, d: float) -> float:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with(k + "="):
			return float(String(a).substr(k.length() + 1))
	return d

func _squad(kind: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(F, kind)
	var men: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3(float(i % 10) * 0.6, 0.0, float(i / 10) * 0.6)
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = F
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _pick(groups: Array) -> void:
	sm._clear_selection()
	for g in groups:
		for u in g:
			if is_instance_valid(u):
				sm._select(u)
	GameManager.on_selection_changed(sm.selected_units)

## Вызов + раздача очереди: сколько стоил сам вызов, сколько кадров и какой
## наибольший кусок раздачи пришёлся на один кадр
func act(title: String, fn: Callable) -> void:
	await frames(4)
	var t0: int = Time.get_ticks_usec()
	fn.call()
	var call_ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	var worst := 0.0
	var tot := 0.0
	var nf := 0
	while not sm._order_q.is_empty() and nf < 600:
		var t1: int = Time.get_ticks_usec()
		await get_tree().process_frame
		var spent: float = float(sm._ob_spent) * 0.001
		worst = maxf(worst, spent)
		tot += spent
		nf += 1
		var _w: int = Time.get_ticks_usec() - t1
	print("  %-44s вызов %7.2f мс | очередь: кадров %3d, всего %7.2f мс, худший кадр %6.2f мс" % [
		title, call_ms, nf, tot, worst])

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(30)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = main.selection_manager
	hud = main.hud
	var ford: Vector3 = main.ford_point()
	_base = Vector3(ford.x - 110.0, 0.0, ford.z + 30.0)
	var n_sq: int = int(_arg("squads", 100))
	var kinds: Array = ["spearman", "warrior", "archer", "swordsman", "horseman"]
	for i in range(n_sq):
		var kind: String = kinds[i % kinds.size()]
		var at: Vector3 = _base + Vector3(float(i % 10) * 8.0 - 40.0, 0.0, float(i / 10) * 8.0 - 40.0)
		_sq.append(_squad(kind, at, 30))
	await frames(120)
	print("\n═════ ЗОНД qa_order_cost: отрядов %d, бойцов %d, живых в ядре %d ═════" % [
		_sq.size(), _sq.size() * 30, GameManager._live_units.size()])
	var dest: Vector3 = _base + Vector3(60.0, 0.0, -50.0)
	if _arg("split", 0) > 0:
		await _split(dest)
		print("═════ КОНЕЦ ═════")
		get_tree().quit()
		return
	for cnt in [1, 10, 40, n_sq]:
		var grp: Array = _sq.slice(0, cnt)
		var t0: int = Time.get_ticks_usec()
		_pick(grp)
		print("  выделить %3d отрядов: %7.2f мс" % [cnt, float(Time.get_ticks_usec() - t0) * 0.001])
		await act("ПКМ-ход %d отрядов" % cnt, func(): sm._issue_formation_move(dest, false))
		await frames(30)
		await act("ПКМ-ход %d отрядов назад" % cnt, func(): sm._issue_formation_move(_base, false))
		await frames(30)
		var t2: int = Time.get_ticks_usec()
		hud.press_tab()
		print("  Tab на %3d отрядах: %7.2f мс" % [cnt, float(Time.get_ticks_usec() - t2) * 0.001])
		await frames(10)
	print("═════ КОНЕЦ ═════")
	get_tree().quit()

## Разбивка: выделение (выбор + сигнал панели), приказ бойцу, Tab — по частям
func _split(dest: Vector3) -> void:
	for cnt in [1, 10, 40]:
		var grp: Array = _sq.slice(0, cnt)
		var t0: int = Time.get_ticks_usec()
		sm._clear_selection()
		for g in grp:
			for u in g:
				sm._select(u)
		var t1: int = Time.get_ticks_usec()
		GameManager.on_selection_changed(sm.selected_units)
		var t2: int = Time.get_ticks_usec()
		print("  выделить %3d: _select %.2f мс, on_selection_changed %.2f мс" % [cnt, (t1 - t0) * 0.001, (t2 - t1) * 0.001])
		await frames(5)
		var t3: int = Time.get_ticks_usec()
		hud.press_tab()
		print("  Tab %3d: %.2f мс" % [cnt, (Time.get_ticks_usec() - t3) * 0.001])
		await frames(5)
	# Панель одного отряда по частям
	for grp_n in [1, 40]:
		_pick(_sq.slice(0, grp_n))
		await frames(5)
		var su: Array = sm.selected_units
		print("  — панель, отрядов %d (тип: %s)" % [grp_n, str(hud._expanded_type)])
		for nm in ["_split_info_detail", "_update_portrait_badges", "_maybe_add_stance_buttons", "_maybe_add_guard_toggle", "_maybe_add_ability_buttons", "_add_to_castle_button", "_sync_panel_grid_widths", "_sync_panel_height", "_rebuild_squad_strip", "_refresh_squad_cmd_bar", "_rebuild_overbar", "_build_type_detail", "_player_worker_crew", "_wpack_sync", "_sync_market_panel", "_sync_goblin_forge_panel", "_sync_fame_panel", "_refresh_panel"]:
			if not hud.has_method(nm):
				continue
			var argc: int = 0
			for md in hud.get_method_list():
				if String(md["name"]) == nm:
					argc = (md["args"] as Array).size() - (md["default_args"] as Array).size()
					break
			var tq: int = Time.get_ticks_usec()
			if argc == 0:
				hud.call(nm)
			elif nm == "_build_type_detail":
				hud.call(nm, GameManager.squad_type((su[0] as Unit).squad_id))
			elif nm == "_rebuild_overbar":
				hud.call(nm, false)
			else:
				hud.call(nm, su)
			print("    %s: %.2f мс" % [nm, (Time.get_ticks_usec() - tq) * 0.001])
		await frames(3)
	# Части пересборки выделения на 40 отрядах
	var g40: Array = _sq.slice(0, 40)
	_pick(g40)
	await frames(5)
	var tc: int = Time.get_ticks_usec()
	sm._clear_selection()
	var tc1: int = Time.get_ticks_usec()
	for g in g40:
		for u in g:
			sm._select_one(u)
	var tc2: int = Time.get_ticks_usec()
	GameManager.on_selection_changed(sm.selected_units)
	var tc3: int = Time.get_ticks_usec()
	print("  40 отрядов: снять %.2f мс, выбрать %.2f мс, панель %.2f мс" % [(tc1 - tc) * 0.001, (tc2 - tc1) * 0.001, (tc3 - tc2) * 0.001])
	for rep in 3:
		var th: int = Time.get_ticks_usec()
		GameManager._selection_sig(sm.selected_units)
		var th1: int = Time.get_ticks_usec()
		hud._rebuild_overbar(false)
		var th2: int = Time.get_ticks_usec()
		hud._refresh_panel()
		var th3: int = Time.get_ticks_usec()
		hud.show_selection(sm.selected_units)
		var th4: int = Time.get_ticks_usec()
		print("  панель: sig %.2f, overbar %.2f, refresh_panel %.2f, show_selection %.2f мс" % [(th1 - th) * 0.001, (th2 - th1) * 0.001, (th3 - th2) * 0.001, (th4 - th3) * 0.001])
		await frames(3)
	for nm in ["_rebuild_squad_strip", "_refresh_squad_cmd_bar", "_selection_groups", "selection_type_count", "_selected_squad_ids", "_selected_workers", "_group_workers", "_position_group_bar", "_hide_garrison", "_hide_stat_panel", "_clear_queue_ui", "_sync_panel_height"]:
		if not hud.has_method(nm):
			continue
		var tq: int = Time.get_ticks_usec()
		hud.call(nm)
		print("    %s: %.2f мс" % [nm, (Time.get_ticks_usec() - tq) * 0.001])
	var ts: int = Time.get_ticks_usec()
	for g in g40:
		for u in g:
			GameManager.sel_decals.unregister(u)
	var ts1: int = Time.get_ticks_usec()
	for g in g40:
		for u in g:
			GameManager.sel_decals.register(u, main.world_root())
	print("  кольца 1200: снять %.2f мс, поставить %.2f мс" % [(ts1 - ts) * 0.001, (Time.get_ticks_usec() - ts1) * 0.001])
	await frames(5)
	# Приказ хода бойцам одного отряда напрямую
	var men: Array = _sq[0]
	var ta: int = Time.get_ticks_usec()
	for u in men:
		(u as Unit).command_move(dest + Vector3(randf() * 4.0, 0.0, randf() * 4.0), false, Vector3.ZERO, false, true)
	print("  command_move ×%d (приказ игрока): %.2f мс, на бойца %.3f мс" % [men.size(), (Time.get_ticks_usec() - ta) * 0.001, (Time.get_ticks_usec() - ta) * 0.001 / men.size()])
	await frames(10)
	ta = Time.get_ticks_usec()
	for u in men:
		(u as Unit).command_move(_base + Vector3(randf() * 4.0, 0.0, randf() * 4.0), false, Vector3.ZERO, false, false)
	print("  command_move ×%d (не игрока): %.2f мс" % [men.size(), (Time.get_ticks_usec() - ta) * 0.001])
	await frames(10)
	_pick([_sq[1]])
	await frames(5)
	var mv: Array = sm.selected_units.duplicate()
	var sid1: int = (mv[0] as Unit).squad_id
	var tz: int = Time.get_ticks_usec()
	GameManager.free_squad_spot(sid1, dest, {})
	var tz1: int = Time.get_ticks_usec()
	GameManager._centroid_of(mv)
	var tz2: int = Time.get_ticks_usec()
	GameManager.squad_bank_fit(dest, Vector3.FORWARD, 5.0, 3.0)
	var tz3: int = Time.get_ticks_usec()
	sm._issue_group_grid_move(mv, dest, false) if false else null
	print("    free_squad_spot %.2f, centroid %.2f, bank_fit %.2f мс" % [(tz1 - tz) * 0.001, (tz2 - tz1) * 0.001, (tz3 - tz2) * 0.001])
	var tz4: int = Time.get_ticks_usec()
	sm._order_battle_cry(mv)
	var tz5: int = Time.get_ticks_usec()
	AudioManager.order_voice(sm.selected_combat_squad_count(), false)
	var tz6: int = Time.get_ticks_usec()
	print("    battle_cry %.2f, voice %.2f, play_ui %s" % [(tz5 - tz4) * 0.001, (tz6 - tz5) * 0.001, ""])
	await frames(5)
	_OptP.sys_meter = true
	_OptP.sys_reset()
	ta = Time.get_ticks_usec()
	sm._issue_formation_move(dest, false)
	var tfm: int = Time.get_ticks_usec() - ta
	_OptP.sys_meter = false
	var rep: Array = _OptP.sys_report()
	rep.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	for r in rep:
		if int(r[1]) >= 50:
			print("    %s: %.2f мс (n=%d)" % [r[0], int(r[1]) * 0.001, int(r[3])])
	ta = Time.get_ticks_usec() - tfm
	print("  _issue_formation_move 1 отряд: %.2f мс" % [(Time.get_ticks_usec() - ta) * 0.001])
