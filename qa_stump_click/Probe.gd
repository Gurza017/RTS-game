extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД 23.11.2026: «ПКМ по пню — 33-38 FPS, [A] туда же — 70-157».
## Измеритель, вердиктов нет.
## ═══════════════════════════════════════════════════════════════════════════
## Сцена: 30 отрядов игрока (копейщики, мечники, лучники, конница — 900) в
## dist м от пня (стража снесена, запас жизни огромный — фаза стоит), у пня —
## gob отрядов гоблинов-копейщиков (по умолчанию 0). Клик путём мыши:
##   mode=click — ПКМ по пню (_handle_right_click);
##   mode=am    — взведённый [A] и клик по пню (_consume_attack_move_click).
## Печать каждые 30 физкадров: tick_meter армии, gm_physics/gm_process
## (sys_meter), A* (мимо ключа/нити, худший, кто заказал), приказы (cmd_meter).
## ab=<ручка> — чередование окон выкл/вкл (блоки по 4, порядок переворачивается,
## первое окно блока — переходное).
## Запуск: godot --headless --path . res://qa_stump_click/Probe.tscn -- mode=click [dist=35] [gob=0] [prof=1] [ab=имя] [windows=40]

const F := Constants.FACTION_PLAYER
const _Opt := preload("res://scripts/perf_config.gd")

var main: Node = null
var _opt_inst = null

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: зонд завис")
		get_tree().quit(2))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with(k + "="):
			return s.substr(k.length() + 1)
	return d

func _wipe(at: Vector3, r: float) -> void:
	main._clear_area_of_resources(at, r)
	main._clear_trees(at, r)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(at) < r:
				u.queue_free()

func _squad(fac: int, uid: String, at: Vector3, n: int, cols: int, face: Vector3) -> Array:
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

func _sys(name: String) -> float:
	for r in _Opt.sys_report():
		if String(r[0]) == name:
			return float(r[1]) / 1000.0
	return 0.0

func _run() -> void:
	seed(231126)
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
	var mode := _arg("mode", "click")
	var ab := _arg("ab", "")
	_opt_inst = _Opt.new()
	var prof := _arg("prof", "0") == "1"
	var lair: Building = GameManager.troll_lair as Building
	if lair == null:
		print("[зонд] пня нет")
		get_tree().quit(1)
		return
	lair.set("sealed", false)
	lair.set_fog_hidden(false)
	lair.set("aggro_enabled", false)
	lair.max_health = 1.0e9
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
	lair.current_health = 1.0e9
	var lp: Vector3 = lair.global_position
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and (u as Unit).faction != F:
			(u as Node).queue_free()
	for s in get_tree().get_nodes_in_group("sheep"):
		if is_instance_valid(s):
			(s as Node).queue_free()
	await pframes(5)
	var to_base: Vector3 = (main.PLAYER_BASE_ANCHOR - lp)
	to_base.y = 0.0
	to_base = to_base.normalized()
	var dist: float = float(_arg("dist", "35"))
	var spot: Vector3 = lp + to_base * dist
	spot.y = 0.0
	_wipe(spot, 50.0)
	main._clear_trees(lp.lerp(spot, 0.5), 40.0)
	main._clear_trees(lp, 25.0)
	await pframes(10)
	var face: Vector3 = -to_base
	var side := Vector3(face.z, 0.0, -face.x)
	var all: Array = []
	var kinds := ["spearman", "warrior", "archer", "spearman", "horseman", "warrior"]
	var nsq: int = int(_arg("squads", "30"))
	for q in range(nsq):
		var uid: String = kinds[q % kinds.size()]
		var at: Vector3 = spot + side * (float(q % 8) * 8.0 - 28.0) - face * (float(q / 8) * 6.0)
		all.append_array(_squad(F, uid, at, 30, 10, face))
	# Гоблины у пня (по желанию): стоят по бокам пня, дерутся сами
	var gob: int = int(_arg("gob", "0"))
	for g in range(gob):
		var gat: Vector3 = lp + side * (float(g % 2) * 24.0 - 12.0) - face * 4.0
		_squad(Constants.FACTION_GOBLIN, "goblin_spearman", gat, 20, 5, -face)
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
	_Opt.tick_meter = true
	_Opt.tick_reset()
	_Opt.sys_meter = true
	_Opt.sys_reset()
	_Opt.cmd_meter = true
	_Opt.vis_meter = true
	_Opt.vis_reset()
	_Opt.vis_why_reset()
	if prof:
		_Opt.profile_physics = true
		_Opt.prof_reset()
	var scr: Vector2 = cam.unproject_position(lp + Vector3(0.0, 2.0, 0.0))
	var picked = sel._pick_at(scr, sel.order_pick_mask()).get("target")
	print("[зонд] режим %s, бойцов %d, пень %s, армия %s (%.0f м), цель под курсором пень: %s" % [mode, all.size(),
		str(lp), str(spot), dist, str(picked == lair)])
	if picked != lair:
		print("[зонд] клик мимо пня — стоп")
		get_tree().quit(1)
		return
	var us0: int = Time.get_ticks_usec()
	if mode == "am":
		sel.set_attack_move_armed(true)
		sel._consume_attack_move_click(scr)
	else:
		sel._handle_right_click(scr, false)
	print("[зонд] сам клик: %.2f мс" % (float(Time.get_ticks_usec() - us0) / 1000.0))
	var windows: int = int(_arg("windows", "40"))
	var from_w: int = int(_arg("from", "4"))
	var last := Time.get_ticks_usec()
	var prev_pos: Dictionary = {}
	var sum_a := 0.0
	var n_a := 0
	var sum_b := 0.0
	var n_b := 0
	var gp_a := 0.0
	var gp_b := 0.0
	var r0: int = GameManager.nav_routes_built
	var mk0: int = GameManager.nav_miss_key
	var mr0: int = GameManager.nav_miss_reuse
	var nu0: int = int(_Opt.nav_usec)
	var nc0: int = int(_Opt.nav_calls)
	GameManager.nav_worst_usec = 0
	GameManager.nav_req_class = {}
	var cmd0: int = int(_Opt.cmd_total)
	for w in range(windows):
		var on := false
		if ab != "":
			var blk: int = w / 4
			on = ((blk + (blk / 2)) % 2) == 1
			_opt_inst.set(ab, on)
		var wall0 := Time.get_ticks_usec()
		var worst_ms := 0.0
		for _f in range(30):
			await get_tree().physics_frame
			var nowu := Time.get_ticks_usec()
			worst_ms = maxf(worst_ms, float(nowu - last) / 1000.0)
			last = nowu
		var tick_ms: float = float(_Opt._tick_usec) / 1000.0 / float(maxi(_Opt._tick_frames, 1))
		var gphys: float = _sys("gm_physics") / 30.0
		var gproc: float = _sys("gm_process") / 30.0
		_Opt.tick_reset()
		var vis_ms: float = _Opt.vis_ms()
		var vis_n: int = _Opt._vis_frames
		_Opt.vis_reset()
		var noq: String = str(_Opt.vis_noq) + " будили " + str(_Opt.vis_why) + " ядро будило " + str(GameManager.army.vis_wake_why()) + " в списке %d тихих %d" % [GameManager.army.vis_listed(), GameManager.army.vis_quiet_count()]
		_Opt.vis_why_reset()
		var sys_rows: Array = _Opt.sys_report()
		_Opt.sys_reset()
		if w >= from_w and (ab == "" or w % 4 != 0):
			if on:
				sum_b += tick_ms; n_b += 1; gp_b += gphys
			else:
				sum_a += tick_ms; n_a += 1; gp_a += gphys
		var st_cnt: Dictionary = {}
		var ds: Array = []
		var on_t := 0
		var moved := 0
		var held_n := 0
		var waits := 0
		for u in all:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var pu := u as Unit
			var pp: Variant = prev_pos.get(pu.get_instance_id())
			if pp != null and (pp as Vector3).distance_to(pu.global_position) > 0.1:
				moved += 1
			prev_pos[pu.get_instance_id()] = pu.global_position
			if pu.squad_id > 0 and GameManager.squad_attack_hold(pu.squad_id):
				held_n += 1
			if pu._proc_sleeping:
				waits += 1
		var in_reach := 0
		var autop := 0
		for u in all:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var uu := u as Unit
			var sn: String = String(Unit.State.keys()[uu.state])
			st_cnt[sn] = int(st_cnt.get(sn, 0)) + 1
			ds.append(Vector2(uu.global_position.x - lp.x, uu.global_position.z - lp.z).length())
			if uu._auto_pilot:
				autop += 1
			if uu.attack_target != null and is_instance_valid(uu.attack_target) and uu.attack_target is Building:
				on_t += 1
				if not uu._target_out_of_reach():
					in_reach += 1
		ds.sort()
		print("  [%2d]%s тик армии %.2f мс | gm_phys %.2f gm_proc %.2f мс/физкадр | визуал %.2f мс/кадр x%d | худший кадр %.1f | %s | по пню %d, достают %d, автопилот %d, сдвинулось %d, в удержании %d, спят(картинка) %d | до пня мин %.1f мед %.1f | A* +%d (ключ %d, нить %d) nav %.2f мс/%d выз, худший A* %.2f | приказов +%d" % [
			w, (" ВКЛ" if on else " выкл") if ab != "" else "", tick_ms, gphys, gproc, vis_ms, vis_n, worst_ms, str(st_cnt),
			on_t, in_reach, autop, moved, held_n, waits, float(ds[0]) if ds.size() > 0 else -1.0, float(ds[ds.size() / 2]) if ds.size() > 0 else -1.0,
			GameManager.nav_routes_built - r0, GameManager.nav_miss_key - mk0, GameManager.nav_miss_reuse - mr0,
			float(int(_Opt.nav_usec) - nu0) / 1000.0, int(_Opt.nav_calls) - nc0,
			float(GameManager.nav_worst_usec) / 1000.0, int(_Opt.cmd_total) - cmd0])
		if w % 5 == 4:
			print("       не тихие по воротам %s" % noq)
		if w % 10 == 9:
			print("       кто A*: %s" % str(GameManager.nav_req_class))
			var srs := ""
			for i in range(mini(8, sys_rows.size())):
				srs += "%s %.2f; " % [String(sys_rows[i][0]), float(sys_rows[i][1]) / 1000.0 / 30.0]
			print("       sys (мс/физкадр): %s" % srs)
			var cr: Array = _Opt.cmd_report()
			var cs := ""
			for i in range(mini(8, cr.size())):
				cs += "%s/%s/%d=%d; " % [String(cr[i][0]), String(cr[i][1]), int(cr[i][2]), int(cr[i][3])]
			print("       приказы: %s" % cs)
		r0 = GameManager.nav_routes_built
		mk0 = GameManager.nav_miss_key
		mr0 = GameManager.nav_miss_reuse
		nu0 = int(_Opt.nav_usec)
		nc0 = int(_Opt.nav_calls)
		cmd0 = int(_Opt.cmd_total)
		GameManager.nav_worst_usec = 0
		if w % 10 == 9:
			GameManager.nav_req_class = {}
		if prof and w % 10 == 9:
			var rows: Array = _Opt.prof_report()
			for i in range(rows.size()):
				var r: Array = rows[i]
				if i >= 22 and not String(r[0]).begins_with("DBG"):
					continue
				print("      %-26s %8.1f мс  вызовов %7d  ср %.1f мкс  макс %d" % [String(r[0]),
					float(r[1]) / 1000.0, int(r[2]), float(r[3]), int(r[4])])
			_Opt.prof_reset()
	if ab != "":
		print("[зонд] A/B %s: выкл тик %.3f / gm_phys %.3f мс (%d окон), ВКЛ тик %.3f / gm_phys %.3f мс (%d окон), разница тика %.3f" % [ab,
			sum_a / maxf(n_a, 1), gp_a / maxf(n_a, 1), n_a, sum_b / maxf(n_b, 1), gp_b / maxf(n_b, 1), n_b,
			sum_b / maxf(n_b, 1) - sum_a / maxf(n_a, 1)])
	else:
		print("[зонд] режим %s: средний тик (окна %d+) %.3f мс, gm_physics %.3f мс" % [mode, from_w,
			sum_a / maxf(n_a, 1), gp_a / maxf(n_a, 1)])
	get_tree().quit(0)
