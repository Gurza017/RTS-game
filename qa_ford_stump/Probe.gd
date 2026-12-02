extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД 24.11.2026 (п. 3): ПКМ ВСЕЙ АРМИЕЙ ПО ПНЮ ЧЕРЕЗ БРОД НА СЕЙВЕ ВЛАДЕЛЬЦА
## ═══════════════════════════════════════════════════════════════════════════
## Партия .exe 23.11 (01:24): после ПКМ по пню за бродом FPS падал до брода и
## рос после; лог — nav_loop «8 раз за 10 с пересчитал обход» у сотен бойцов в
## ATTACKING, 3.7 тыс. петель пути в минуту. Зонд грузит слот (по умолчанию
## автосейв 01:22), выделяет всех боевых игрока, кликает ПКМ по пню (настоящий
## _handle_right_click) и меряет sec игровых секунд: физкадр по tick_meter и
## gm_physics, A* (вызовы/время), приказы, сколько дошло до пня.
## Измеритель, вердиктов нет. A/B — двумя прогонами с knob=…
##   <godot> --headless --path . res://qa_ford_stump/Probe.tscn -- slot=0 sec=60 [lair=x,z]
##       -- knob=player_form_approach_bld:false
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var slot := 0
var sec := 60.0
var lair_hint := Vector2(-115.0, 25.0)
var is_driver := false
## Только эти рода (kinds=archer,spearman); пусто — все боевые
var kinds := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if is_driver:
		call_deferred("_run")
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("kinds="): kinds = s.substr(6)
		elif s.begins_with("lair="):
			var p := s.substr(5).split(",")
			lair_hint = Vector2(float(p[0]), float(p[1]))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_ford_stump/Probe.gd").new()
	drv.set("is_driver", true)
	drv.set("sec", sec)
	drv.set("lair_hint", lair_hint)
	drv.set("kinds", kinds)
	get_tree().root.add_child.call_deferred(drv)

func _pf(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _run() -> void:
	get_tree().create_timer(1200.0).timeout.connect(func():
		print("  СТОРОЖ: зонд завис")
		get_tree().quit(2))
	while GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		await get_tree().physics_frame
	await _pf(120)
	var main = GameManager.main
	var lair: Node3D = null
	var bd := INF
	for l in GameManager.troll_lairs:
		if l == null or not is_instance_valid(l) or (l as Building).is_dead():
			continue
		var d: float = Vector2((l as Node3D).global_position.x - lair_hint.x, (l as Node3D).global_position.z - lair_hint.y).length()
		if d < bd:
			bd = d
			lair = l
	if lair == null:
		print("ЗОНД: пня нет")
		get_tree().quit(1)
		return
	var lp: Vector3 = lair.global_position
	var sel = main.selection_manager
	main.set_process(false)
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	cam.set_process(false)
	cam.global_position = lp + Vector3(0.0, 50.0, 40.0)
	cam.look_at(lp, Vector3.UP)
	await _pf(3)
	sel._clear_selection()
	var all: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if is_instance_valid(u) and u is Unit and not (u is Worker) and not (u as Unit).is_dead() \
				and not (u as Unit).garrisoned and (u as Unit).is_combatant() 				and (kinds == "" or kinds.split(",").has((u as Unit).stat_id)):
			all.append(u)
			sel._select(u)
	var c := Vector3.ZERO
	for u in all:
		c += (u as Unit).global_position
	c /= maxf(1.0, float(all.size()))
	cam = sel.camera
	var scr: Vector2 = cam.unproject_position(lp + Vector3(0.0, 2.0, 0.0))
	var picked = sel._pick_at(scr, sel.order_pick_mask()).get("target")
	# Пень под курсором ищется перебором точек вокруг проекции (пластина спрайта)
	var tries := 0
	for dy in [0.0, -20.0, -40.0, -60.0, 20.0, -80.0]:
		for dx in [0.0, -15.0, 15.0]:
			if picked == lair:
				break
			var s2: Vector2 = cam.unproject_position(lp) + Vector2(dx, dy)
			var pk = sel._pick_at(s2, sel.order_pick_mask()).get("target")
			tries += 1
			if pk == lair:
				scr = s2
				picked = pk
	if picked != lair:
		print("[зонд] луч мимо пня (проб %d) — цель подставлена qa_pick_override" % tries)
		sel.qa_pick_override = lair
		picked = sel._pick_at(scr, sel.order_pick_mask()).get("target")
	print("[зонд] ручка player_form_approach_bld=%s, бойцов %d, центр армии (%.0f, %.0f), пень (%.0f, %.0f) %.0f м, под курсором пень: %s" % [
		str(_Opt.player_form_approach_bld), all.size(), c.x, c.z, lp.x, lp.z, Vector2(lp.x - c.x, lp.z - c.z).length(), str(picked == lair)])
	if picked != lair:
		get_tree().quit(1)
		return
	_Opt.tick_meter = true
	_Opt.tick_reset()
	_Opt.sys_meter = true
	_Opt.sys_reset()
	_Opt.cmd_meter = true
	sel._handle_right_click(scr, false)
	sel.qa_pick_override = null
	var nc0: int = int(_Opt.nav_calls)
	var nu0: int = int(_Opt.nav_usec)
	var cmd0: int = int(_Opt.cmd_total)
	var t0: float = Unit.game_sec
	var tsum := 0.0
	var tn := 0
	var gsum := 0.0
	var gn := 0
	var worst := 0.0
	var last: int = Time.get_ticks_usec()
	var win := 0
	while Unit.game_sec - t0 < sec:
		await _pf(30)
		var nowu: int = Time.get_ticks_usec()
		var tick_ms: float = float(_Opt._tick_usec) / 1000.0 / float(maxi(_Opt._tick_frames, 1))
		_Opt.tick_reset()
		var rows: Array = _Opt.sys_report()
		var gph := 0.0
		for r in rows:
			if String((r as Array)[0]) == "gm_physics":
				gph = float((r as Array)[1]) / 30.0
		_Opt.sys_reset()
		var wall: float = float(nowu - last) / 1000.0 / 30.0
		last = nowu
		win += 1
		if win > 2:
			tsum += tick_ms; tn += 1
			gsum += gph; gn += 1
			worst = maxf(worst, wall)
		if win % 10 == 0:
			var near := 0
			var st: Dictionary = {}
			for u in all:
				if not is_instance_valid(u) or (u as Unit).is_dead():
					continue
				var k: String = String(Unit.State.keys()[(u as Unit).state])
				st[k] = int(st.get(k, 0)) + 1
				if Vector2((u as Unit).global_position.x - lp.x, (u as Unit).global_position.z - lp.z).length() < 20.0:
					near += 1
			print("  t=%.0f тик %.2f мс, gm_phys %.2f мс, стена/физкадр %.1f мс, у пня %d, %s, A* %d (%.1f мс), приказов %d" % [
				Unit.game_sec - t0, tick_ms, gph, wall, near, str(st), int(_Opt.nav_calls) - nc0,
				float(int(_Opt.nav_usec) - nu0) / 1000.0, int(_Opt.cmd_total) - cmd0])
	# Кто не дошёл: по родам, со стоянкой и состоянием (застрявшие у брода)
	var left: Dictionary = {}
	for u in all:
		if not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var uu := u as Unit
		var dl: float = Vector2(uu.global_position.x - lp.x, uu.global_position.z - lp.z).length()
		if dl < uu.attack_range + 12.0:
			continue
		var key: String = "%s %s у (%d, %d)" % [uu.stat_id, String(Unit.State.keys()[uu.state]),
			int(round(uu.global_position.x / 10.0)) * 10, int(round(uu.global_position.z / 10.0)) * 10]
		left[key] = int(left.get(key, 0)) + 1
	print("  не дошли до дальности удара: ", str(left) if not left.is_empty() else "никто")
	print("ИТОГ ручка %s: тик армии ср %.2f мс, gm_physics ср %.2f мс, худшее окно стены %.1f мс/физкадр, A* %d вызовов %.1f мс, приказов %d, подходов строем к постройке %d" % [
		str(_Opt.player_form_approach_bld), tsum / maxf(1.0, tn), gsum / maxf(1.0, gn), worst,
		int(_Opt.nav_calls) - nc0, float(int(_Opt.nav_usec) - nu0) / 1000.0, int(_Opt.cmd_total) - cmd0,
		int(sel.get("form_approach_bld"))])
	get_tree().quit()
