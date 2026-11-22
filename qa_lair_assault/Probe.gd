extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД ТЗ 14.11.2026 (новое письмо, п. 5): ПРОСАДКА ДО 38 FPS НА ПУСТОЙ КАРТЕ.
## Измеритель, вердиктов нет.
## ═══════════════════════════════════════════════════════════════════════════
## Телеметрия партии .exe 14.11 (t 6504-6515): гоблины разбиты, врагов ноль,
## 1249 бойцов в ATTACKING при 17 идущих, phys 11-14.7 мс против 3.1 на марше
## [A] теми же 1385. Клик [A] по пню (am_click_target) — это ПКМ по постройке:
## вся армия получает цель-пень, а у кольца пня места на полсотни.
## Сцена: 43 отряда игрока (1290) в ~70 м от ПУСТОГО пня (стража снесена,
## пень не запечатан, запас жизни огромный — фаза стоит), ПКМ по пню путём мыши.
## `mode=am` — тот же состав [A] в точку за пнём (марш без врагов) для сравнения.
## `ab=<ручка>` — чередование окон: ручка выкл/вкл по очереди на живой сцене.
## Запуск: godot --headless --path . res://qa_lair_assault/Probe.tscn -- [prof=1] [mode=am] [ab=имя]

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

func _run() -> void:
	seed(141126)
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
	var mode := _arg("mode", "bld")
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
	# Пустой пень: без часов стражи/гноллов, без разморозки и тревоги туш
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
	# Стража пня, овцы, гноллы — вон (карта «после победы»)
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
	var spot: Vector3 = lp + to_base * 75.0
	spot.y = 0.0
	_wipe(spot, 60.0 + maxf(float(int(_arg("squads", "43")) - 43), 0.0) * 0.6)
	main._clear_trees(lp.lerp(spot, 0.5), 45.0)
	await pframes(10)
	var face: Vector3 = -to_base
	var side := Vector3(face.z, 0.0, -face.x)
	var all: Array = []
	var kinds := ["spearman", "spearman", "warrior", "archer", "spearman", "warrior", "archer"]
	var nsq: int = int(_arg("squads", "43"))
	for q in range(nsq):
		var uid: String = kinds[q % kinds.size()]
		var at: Vector3 = spot + side * (float(q % 9) * 8.0 - 32.0) - face * (float(q / 9) * 6.0)
		all.append_array(_squad(uid, at, 30, 10, face))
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
	if prof:
		_Opt.profile_physics = true
		_Opt.prof_reset()
	var scr: Vector2 = cam.unproject_position(lp + Vector3(0.0, 2.0, 0.0))
	print("[зонд] режим %s, бойцов %d, пень %s, армия %s, цель под курсором: %s" % [mode, all.size(),
		str(lp), str(spot), str(sel._pick_at(scr, sel.order_pick_mask()).get("target"))])
	var us0: int = Time.get_ticks_usec()
	if mode == "clk":
		var dest2: Vector3 = lp - to_base * 40.0
		dest2.y = 0.0
		var nu0: int = int(_Opt.nav_usec)
		var nr0: int = GameManager.nav_routes_built
		_Opt.sys_meter = true
		_Opt.sys_reset()
		var t0: int = Time.get_ticks_usec()
		sel.march_selection_to(dest2, false)
		_Opt.sys_meter = false
		print("[зонд] sys: %s" % str(_Opt.sys_report()))
		var t1: int = Time.get_ticks_usec()
		print("[зонд] в марше: A* %d маршрутов, %.1f мс навигации" % [GameManager.nav_routes_built - nr0,
			float(int(_Opt.nav_usec) - nu0) / 1000.0])
		sel._squad_cmd().attack_move(sel, dest2, false, false)
		var t2: int = Time.get_ticks_usec()
		sel._flash_attack_move(dest2)
		var t3: int = Time.get_ticks_usec()
		sel._flash_destination(sel.selected_units, dest2, false)
		var t4: int = Time.get_ticks_usec()
		print("[зонд] клик по частям: марш %.1f, учёт [A] %.1f, вспышка %.1f, точки %.1f мс" % [
			(t1 - t0) / 1000.0, (t2 - t1) / 1000.0, (t3 - t2) / 1000.0, (t4 - t3) / 1000.0])
	elif mode == "am":
		var dest: Vector3 = lp - to_base * 40.0
		dest.y = 0.0
		sel._squad_cmd().attack_move(sel, dest, false)
	elif mode == "amclick":
		# [A] взведён, клик по пню — путь игрока (am_click_target / am_building_goal)
		if sel._pick_at(scr, sel.order_pick_mask()).get("target") != lair:
			print("[зонд] клик мимо пня — стоп")
			get_tree().quit(1)
			return
		sel.set_attack_move_armed(true)
		sel._consume_attack_move_click(scr)
	else:
		if sel._pick_at(scr, sel.order_pick_mask()).get("target") != lair:
			print("[зонд] клик мимо пня — стоп")
			get_tree().quit(1)
			return
		sel._handle_right_click(scr, false)
	print("[зонд] сам клик: %.2f мс" % (float(Time.get_ticks_usec() - us0) / 1000.0))
	var windows: int = int(_arg("windows", "30"))
	var from_w: int = int(_arg("from", "4"))
	var last := Time.get_ticks_usec()
	var sum_a := 0.0
	var n_a := 0
	var sum_b := 0.0
	var n_b := 0
	var nb0: int = int(GameManager.get("nav_blocked_calls")) if GameManager.get("nav_blocked_calls") != null else 0
	for w in range(windows):
		var on := false
		if ab != "":
			# Блоки по 4 окна, порядок фаз переворачивается: A B B A A B …;
			# первое окно блока — переходное (аренды прошлой фазы дожидают такт)
			var blk: int = w / 4
			on = ((blk + (blk / 2)) % 2) == 1
			_opt_inst.set(ab, on)
		var worst_ms := 0.0
		for _f in range(30):
			await get_tree().physics_frame
			var nowu := Time.get_ticks_usec()
			worst_ms = maxf(worst_ms, float(nowu - last) / 1000.0)
			last = nowu
		var tick_ms: float = float(_Opt._tick_usec) / 1000.0 / float(maxi(_Opt._tick_frames, 1))
		_Opt.tick_reset()
		if w >= from_w and (ab == "" or w % 4 != 0):
			if on:
				sum_b += tick_ms; n_b += 1
			else:
				sum_a += tick_ms; n_a += 1
		var st_cnt: Dictionary = {}
		var ds: Array = []
		var autop := 0
		var held := 0
		var seen_sq: Dictionary = {}
		var on_t := 0
		var in_reach := 0
		for u in all:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var uu := u as Unit
			var sn: String = String(Unit.State.keys()[uu.state])
			st_cnt[sn] = int(st_cnt.get(sn, 0)) + 1
			ds.append(Vector2(uu.global_position.x - lp.x, uu.global_position.z - lp.z).length())
			if uu._auto_pilot:
				autop += 1
			if not seen_sq.has(uu.squad_id):
				seen_sq[uu.squad_id] = true
				if GameManager.squad_attack_hold(uu.squad_id):
					held += 1
			if uu.attack_target != null and is_instance_valid(uu.attack_target) and uu.attack_target is Building:
				on_t += 1
				if not uu._target_out_of_reach():
					in_reach += 1
		ds.sort()
		if w % 10 == 9:
			var tk: Dictionary = {}
			for u2 in all:
				if is_instance_valid(u2) and not (u2 as Unit).is_dead() and (u2 as Unit).state == Unit.State.ATTACKING:
					var at2 = (u2 as Unit).attack_target
					var key: String = "null" if at2 == null or not is_instance_valid(at2) else "%s:%s" % [at2.get_class(), String(at2.name)]
					if at2 is Unit:
						key = "Unit:%s f%d @%d,%d" % [String((at2 as Unit).get_script().resource_path.get_file()), (at2 as Unit).faction, int((at2 as Unit).global_position.x / 10.0) * 10, int((at2 as Unit).global_position.z / 10.0) * 10]
					tk[key] = int(tk.get(key, 0)) + 1
			print("       цели ATTACKING: %s" % str(tk))
		if ds.size() > 0 and w % 5 == 0:
			print("       до пня: мин %.1f мед %.1f макс %.1f | автопилот %d | отрядов на удержании %d" % [
				float(ds[0]), float(ds[ds.size() / 2]), float(ds[ds.size() - 1]), autop, held])
		var sc = sel._squad_cmd()
		if w % 5 == 0 and sc.get("goal_engages") != null:
			var dz := 0
			var wt := 0
			for sid_g in sc._am.keys():
				var eg: Dictionary = sc._am[sid_g]
				if eg.get("goal") == lair:
					if eg.get("bld") == lair:
						dz += 1
					elif bool(eg.get("arrived", false)):
						wt += 1
			print("       [A]: в режиме %d, порция у стены %d, ждут строем %d" % [sc._am.size(), dz, wt])
		print("  [%2d]%s тик армии %.2f мс | худший кадр %.1f мс | состояния %s | по пню %d, достают %d | A* %d" % [
			w, (" ВКЛ" if on else " выкл") if ab != "" else "", tick_ms, worst_ms, str(st_cnt), on_t, in_reach,
			GameManager.nav_routes_built])
		if prof and w % 10 == 9:
			var rows: Array = _Opt.prof_report()
			for i in range(rows.size()):
				var r: Array = rows[i]
				if i >= 18 and not String(r[0]).begins_with("DBG"):
					continue
				print("      %-26s %8.1f мс  вызовов %7d  ср %.1f мкс  макс %d" % [String(r[0]),
					float(r[1]) / 1000.0, int(r[2]), float(r[3]), int(r[4])])
			_Opt.prof_reset()
	if ab != "":
		print("[зонд] A/B %s: выкл %.3f мс (%d окон), ВКЛ %.3f мс (%d окон), разница %.3f" % [ab,
			sum_a / maxf(n_a, 1), n_a, sum_b / maxf(n_b, 1), n_b, sum_b / maxf(n_b, 1) - sum_a / maxf(n_a, 1)])
	else:
		print("[зонд] средний тик (окна 4+): %.3f мс" % (sum_a / maxf(n_a, 1)))
	get_tree().quit(0)
