extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «КЛИК У БРОДА» (партия .exe 30.11.2026): ПКМ-атака и [A] через брод —
## обработчик ввода 30 мс («мышь 2 отпущена») при ~50 отрядах игрока.
## Армия игрока на своём берегу в 30-100 м от брода, чужие отряды за бродом
## (заморожены). Меряет: сам обработчик клика (с разбором sys_meter), очередь
## раздачи и худший кадр следующих 90 кадров. Headless, вердиктов нет.
##   godot --headless --path . res://qa_order_cost/Ford.tscn -- nowait=1 [squads=50] [split=1] [knob=…]
## ═══════════════════════════════════════════════════════════════════════════
const F := Constants.FACTION_PLAYER
const _OptP := preload("res://scripts/perf_config.gd")
var main = null
var sm = null
var cam: Camera3D = null
var _sq: Array = []
var _home: Dictionary = {}     # боец → место
var _foes: Array = []

func _ready() -> void:
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 600.0
	dog.one_shot = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 600 с")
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

func _squad(fac: int, kind: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3(float(i / 10) * 0.6, 0.0, float(i % 10) * 0.6)
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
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

func _reset() -> void:
	sm.halt_selection()
	sm.order_queue_flush()
	sm.set_attack_move_armed(false)
	for u in _home:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).global_position = _home[u]
			(u as Unit).post_pos = _home[u]
			(u as Unit).sync_row()
	await frames(40)
	sm.halt_selection()
	await frames(20)

## Клик + очередь + худший кадр следующих 90 кадров
func act(title: String, fn: Callable) -> void:
	await frames(4)
	var nav0: int = GameManager.nav_routes_built
	_OptP.sys_meter = true
	_OptP.sys_reset()
	var t0: int = Time.get_ticks_usec()
	fn.call()
	var call_ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	var rep: Array = _OptP.sys_report()
	var nav1: int = GameManager.nav_routes_built
	rep.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	var parts: Array = []
	for r in rep:
		if int(r[1]) >= 300 and parts.size() < 8:
			parts.append("%s %.1f (n=%d)" % [r[0], int(r[1]) * 0.001, int(r[3])])
	var q_worst := 0.0
	var q_tot := 0.0
	var q_n := 0
	var f_worst := 0.0
	var f_sum := 0.0
	var f_at := 0
	_OptP.sys_reset()
	for i in range(90):
		var t1: int = Time.get_ticks_usec()
		await get_tree().process_frame
		var ms: float = float(Time.get_ticks_usec() - t1) * 0.001
		f_sum += ms
		if ms > f_worst:
			f_worst = ms
			f_at = i
		if not sm._order_q.is_empty() or sm._ob_spent > 0:
			var spent: float = float(sm._ob_spent) * 0.001
			q_worst = maxf(q_worst, spent)
			q_tot += spent
			q_n += 1
	var rep2: Array = _OptP.sys_report()
	_OptP.sys_meter = false
	rep2.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	var parts2: Array = []
	for r in rep2:
		if parts2.size() < 8:
			parts2.append("%s %.1f" % [r[0], int(r[1]) * 0.001])
	print("  %-34s клик %6.2f мс, A* на клике %d | очередь: кадров %2d, всего %6.2f, худший %5.2f | 90 кадров: средний %5.2f, худший %5.2f (кадр %d), A* всего %d" % [
		title, call_ms, nav1 - nav0, q_n, q_tot, q_worst, f_sum / 90.0, f_worst, f_at, GameManager.nav_routes_built - nav0])
	if _arg("split", 0) > 0:
		print("      на клике: %s" % ", ".join(parts))
		print("      за 90 кадров (сумма): %s" % ", ".join(parts2))

func _scr(p: Vector3) -> Vector2:
	return cam.unproject_position(Vector3(p.x, GameManager.get_terrain_height(p.x, p.z) + 0.8, p.z))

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
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	await frames(10)
	var ford: Vector3 = main.ford_point()
	var n_sq: int = int(_arg("squads", 50))
	# Состав партии 30.11: копейщики 25, лучники 13, конница 8, мечники 3 на 50
	var mix: Array = ["spearman", "archer", "spearman", "horseman", "spearman", "archer", "spearman", "swordsman"]
	for i in range(n_sq):
		var kind: String = mix[i % mix.size()]
		var at := Vector3(ford.x - 30.0 - float(i / 5) * 9.0, 0.0, ford.z + (float(i % 5) - 2.0) * 9.0 - 3.0)
		var men: Array = _squad(F, kind, at, 30)
		_sq.append(men)
		for u in men:
			_home[u] = (u as Unit).global_position
	var n_foe: int = int(_arg("foes", 8))
	for i in range(n_foe):
		var at2 := Vector3(ford.x + 38.0 + float(i / 8) * 9.0, 0.0, ford.z + (float(i % 8) - 3.5) * 9.0 - 3.0)
		var fm: Array = _squad(Constants.FACTION_GOBLIN, "goblin_spearman", at2, int(_arg("foemen", 30)))
		for u in fm:
			(u as Unit).set_tick(false)
		_foes.append(fm)
	await frames(60)
	cam = main.get("_camera") as Camera3D
	main.focus_camera_on(ford)
	await frames(10)
	for _i in range(6):
		await get_tree().process_frame
	main.set_process(false)
	cam.set_process(false)
	print("\n═════ ЗОНД qa_order_cost/Ford: отрядов игрока %d (%d бойцов), чужих отрядов %d, живых в ядре %d; брод (%.0f, %.0f) ═════" % [
		_sq.size(), _sq.size() * 30, _foes.size(), GameManager._live_units.size(), ford.x, ford.z])
	var over := Vector3(ford.x + 22.0, 0.0, ford.z)          # земля за бродом
	var near := Vector3(ford.x - 12.0, 0.0, ford.z + 4.0)     # у брода, свой берег
	var foe_u: Unit = (_foes[0] as Array)[14]
	var hit = sm._pick_at(_scr(foe_u.global_position), sm.order_pick_mask())["target"]
	print("  под курсором у чужого: %s; под курсором за бродом: %s" % [
		str(hit), str(sm._pick_at(_scr(over), sm.order_pick_mask())["target"])])
	if _arg("am", 0) > 0:
		for cnt2 in [10, n_sq]:
			for rr in range(2):
				_pick(_sq.slice(0, cnt2))
				await frames(5)
				print("  — с места, «вольно»")
				await _am_stages(cnt2, over)
				await frames(150)
				print("  — повтор [A] на марше (150 кадров спустя)")
				await _am_stages(cnt2, over + Vector3(6.0, 0.0, 10.0))
				await _reset()
				_pick(_sq.slice(0, cnt2))
				sm.set_selection_stance("defense")
				await frames(90)
				print("  — с места, из «Защиты»")
				await _am_stages(cnt2, over)
				await frames(150)
				print("  — повтор [A] на марше после «Защиты»")
				await _am_stages(cnt2, over + Vector3(6.0, 0.0, 10.0))
				await _reset()
				sm.set_selection_stance("attack")
				await frames(30)
		print("═════ КОНЕЦ ═════")
		get_tree().quit()
		return
	if _arg("parts", 0) > 0:
		await _parts(over, foe_u)
		print("═════ КОНЕЦ ═════")
		get_tree().quit()
		return
	for cnt in [1, 10, n_sq]:
		var grp: Array = _sq.slice(0, cnt)
		print("── выделено отрядов: %d ──" % cnt)
		for rep in range(int(_arg("reps", 2))):
			_pick(grp)
			await act("ПКМ-ход через брод", func(): sm._handle_right_click(_scr(over)))
			await _reset()
			_pick(grp)
			await act("ПКМ-ход к броду (свой берег)", func(): sm._handle_right_click(_scr(near)))
			await _reset()
			_pick(grp)
			await act("ПКМ-атака чужого за бродом", func(): sm._handle_right_click(_scr(foe_u.global_position)))
			await _reset()
			_pick(grp)
			await act("[A] в точку за бродом", func():
				sm.set_attack_move_armed(true)
				sm._consume_attack_move_click(_scr(over)))
			await _reset()
			_pick(grp)
			await act("[A] по чужому за бродом", func():
				sm.set_attack_move_armed(true)
				sm._consume_attack_move_click(_scr(foe_u.global_position)))
			await _reset()
	print("═════ КОНЕЦ ═════")
	get_tree().quit()

## Первый вызов против повторного: что на клике атаки / [A] стоит десятки мс
func _parts(over: Vector3, foe_u: Unit) -> void:
	_pick(_sq.slice(0, 10))
	await frames(5)
	var sids: Array = sm.selected_squad_ids()
	var cav: Array = []
	for g in _sq:
		if GameManager.squad_type(((g as Array)[0] as Unit).squad_id) == "horseman":
			cav.append(((g as Array)[0] as Unit).squad_id)
	var steps: Array = [
		["_pick_at(чужой)", func(): sm._pick_at(_scr(foe_u.global_position), sm.order_pick_mask())],
		["frontline_targets", func(): sm.frontline_targets(foe_u)],
		["_enemy_in_squad_zone", func(): sm._enemy_in_squad_zone(over)],
		["_truce_war_gate", func(): sm._truce_war_gate(foe_u, _scr(foe_u.global_position), false)],
		["_huh_if_unreachable", func(): sm._huh_if_unreachable(over)],
		["_confirm_attack", func(): sm._confirm_attack(foe_u, false)],
		["_order_battle_cry", func(): sm._order_battle_cry(sm.selected_units)],
		["order_voice(10, атака)", func(): AudioManager.order_voice(10, true)],
		["order_voice(10, ход)", func(): AudioManager.order_voice(10, false)],
		["cav_attack_order", func(): AudioManager.cav_attack_order(cav)],
		["squad_note_order ×10", func():
			for s2 in sids:
				GameManager.squad_note_order(int(s2), GameManager.ORDER_ATTACK, foe_u.global_position, foe_u)],
		["_flash_attack_move", func(): sm._flash_attack_move(over)],
		["_flash_destination", func(): sm._flash_destination(sm.selected_units, over, false)],
		["_order_marker(4)", func(): sm._order_marker(4)],
		["set_attack_move_armed вкл/выкл", func():
			sm.set_attack_move_armed(true)
			sm.set_attack_move_armed(false)],
		["_squad_cmd()._drop_defense", func(): sm._squad_cmd()._drop_defense(sm._squad_cmd()._selected_squads(sm))],
		["_cancel_for_selection", func(): sm._squad_cmd()._cancel_for_selection(sm)],
	]
	for round in range(3):
		print("── круг %d%s ──" % [round + 1, " (после 600 кадров тишины)" if round == 2 else ""])
		for st in steps:
			var t0: int = Time.get_ticks_usec()
			(st[1] as Callable).call()
			var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
			if ms >= 0.3 or round == 0:
				print("    %-34s %7.2f мс" % [st[0], ms])
			await frames(2)
		await frames(600 if round == 1 else 20)

## Клик [A] в точку за бродом по этапам (то же, что _consume_attack_move_click)
func _am_stages(cnt: int, over: Vector3) -> void:
	var scr: Vector2 = _scr(over)
	var cmd = sm._squad_cmd()
	var sids: Dictionary = {}
	var st: Array = [
		["взвести [A]", func(): sm.set_attack_move_armed(true)],
		["снять [A]", func(): sm.set_attack_move_armed(false)],
		["drop_castle_bound+_over_ui+purge", func():
			sm._over_ui(scr)
			sm.drop_castle_bound()
			sm._purge_invalid()],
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
		if String(e[0]) == "march_selection_to":
			_OptP.sys_meter = true
			_OptP.sys_reset()
		var t0: int = Time.get_ticks_usec()
		(e[1] as Callable).call()
		var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
		tot += ms
		if ms >= 0.15:
			line.append("%s %.2f" % [e[0], ms])
		if String(e[0]) == "march_selection_to":
			var rp: Array = _OptP.sys_report()
			rp.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
			var sub: Array = []
			for r in rp:
				if int(r[1]) >= 300 and sub.size() < 7:
					sub.append("%s %.1f" % [r[0], int(r[1]) * 0.001])
			line.append("[" + ", ".join(sub) + "]")
	_OptP.sys_meter = false
	print("  [A] %d отр.: всего %.2f мс | %s" % [cnt, tot, ", ".join(line)])
