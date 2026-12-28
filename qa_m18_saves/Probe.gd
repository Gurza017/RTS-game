extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД 18.12.2026: ТРИ СЕЙВА ВЛАДЕЛЬЦА («test», «test 2 Fps», «test 3 fps move
## army») — КУДА УХОДИТ КАДР И СЛИПАЮТСЯ ЛИ ОТРЯДЫ
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот, 6 с разгона, окно «ДО» (pre с), затем приказ всей боевой армии
## игрока (mode=move — ход на dist м к ближнему врагу, am — [A] по нему, rmb —
## ПКМ-атака, none — без приказа) и окна «ПОСЛЕ». По каждому окну: кадр по
## стене, честный тик армии, этапы тика (frame_watch), визуал, подсистемы,
## приказы/A* и СВОДКА СТРОЯ (слипание): сосед ближе 0.3 м, радиус отряда к
## радиусу его разметки, пары отрядов друг на друге. Измеритель, вердиктов нет.
##   <godot> --headless --path . res://qa_m18_saves/Probe.tscn -- nowait=1 slot=1
##       [mode=move|am|rmb|none] [dist=60] [pre=10] [post=30] [win=10] [prof=1] [tags=1] [cls=1] [trap=1] [dump=1] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var slot := 6
var pre := 10.0
var post := 30.0
var win := 10.0
var mode := "none"
var dist := 60.0
var prof := false
var low_pc := false
var tags := false
var cls := false
var cens := ""
var ord := false
var _ord_pf0 := 0
var _o0: Array = [0, 0, 0, 0, 0]
var is_driver := false
var _started := false
var _wall0 := 0
var sm = null
var main = null
var _pfc := 0
var _nav0 := 0

func _ready() -> void:
	# Ловушка источника приказов снимает стек на каждый приказ — только по trap=1 (замер с ней не честный)
	Unit.dbg_order_src = "trap=1" in OS.get_cmdline_user_args()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("pre="): pre = float(s.substr(4))
		elif s.begins_with("post="): post = float(s.substr(5))
		elif s.begins_with("win="): win = float(s.substr(4))
		elif s.begins_with("mode="): mode = s.substr(5)
		elif s.begins_with("dist="): dist = float(s.substr(5))
		elif s == "prof=1": prof = true
		elif s == "preset=1": low_pc = true
		elif s == "tags=1": tags = true
		elif s == "cls=1": cls = true
		elif s == "ord=1": ord = true
		elif s.begins_with("cens="): cens = s.substr(5)
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_m18_saves/Probe.gd").new()
	drv.set("is_driver", true)
	for k in ["slot", "pre", "post", "win", "mode", "dist", "prof", "tags", "cls", "cens", "low_pc", "ord"]:
		drv.set(k, get(k))
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if Time.get_ticks_msec() - _wall0 > 560000:
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Unit.game_sec <= 0.0:
		return
	_started = true
	if low_pc:
		load("res://scripts/game_settings.gd").apply_perf_preset(1)
	get_tree().physics_frame.connect(func(): _pfc += 1)
	_run()

func _army() -> Array:
	var men: Array = []
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.faction != Constants.FACTION_PLAYER or un.is_dead() or un.garrisoned or un is Worker or un.squad_id <= 0:
			continue
		men.append(un)
	return men

func _counts() -> String:
	var mv := 0
	var at := 0
	var live := 0
	var pmv := 0
	var pat := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var un := u as Unit
		live += 1
		var mine: bool = un.faction == Constants.FACTION_PLAYER
		if un.state == Unit.State.MOVING:
			mv += 1
			if mine: pmv += 1
		elif un.state == Unit.State.ATTACKING:
			at += 1
			if mine: pat += 1
	return "живых %d, идут %d (игрок %d), бьют %d (игрок %d)" % [live, mv, pmv, at, pat]

func _window(title: String, sec: float) -> void:
	_Opt.sys_reset(); _Opt.tick_reset(); _Opt.vis_reset()
	if prof:
		_Opt.prof_reset()
	if cls:
		_Opt.class_reset()
	var fr := 0
	var pf := 0
	var pf0: int = _pfc
	var t0: float = Unit.game_sec
	var w0: int = Time.get_ticks_usec()
	var worst := 0.0
	var last: int = w0
	while Unit.game_sec - t0 < sec:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		worst = maxf(worst, float(now - last) * 0.001)
		last = now
		fr += 1
	pf = maxi(_pfc - pf0, 1)
	var wall: float = float(Time.get_ticks_usec() - w0) * 0.001
	print("[%s] %.0f с игры: кадр %.2f мс (%.0f FPS), худший %.1f | тик армии %.2f мс/физкадр | визуал %.2f мс/кадр | %s" % [
		title, sec, wall / float(maxi(fr, 1)), 1000.0 * float(fr) / maxf(wall, 1.0), worst, _Opt.tick_ms(), _Opt.vis_ms(), _counts()])
	print("    приказы/навигация за окно: A* %d, маршрутов %d | %s" % [GameManager.nav_routes_built - _nav0, GameManager.nav_routes_built - _nav0, _clump()])
	_nav0 = GameManager.nav_routes_built
	if ord:
		var oc: Array = [_Opt.cmd_atk_calls, Unit.atk_orders_n, Unit.tgt_sw_n, Unit.tgt_drop_n, Unit.light_sw_n]
		print("    ПРИКАЗЫ АТАКИ за окно (в секунду игры): вызовов %.0f, принято %.0f, смен цели %.0f, сбросов цели %.0f, лёгких переключений %.0f" % [
			float(int(oc[0]) - int(_o0[0])) / sec, float(int(oc[1]) - int(_o0[1])) / sec, float(int(oc[2]) - int(_o0[2])) / sec,
			float(int(oc[3]) - int(_o0[3])) / sec, float(int(oc[4]) - int(_o0[4])) / sec])
		_o0 = oc
	var fw: Dictionary = _Opt.fw_totals()
	var parts := PackedStringArray()
	for k in fw:
		if String(k).begins_with("тик:") or String(k).begins_with("картинка:"):
			parts.append("%s %.2f" % [String(k).get_slice("(", 0), float(int(fw[k])) / 1000.0 / float(pf if String(k).begins_with("тик:") else maxi(fr, 1))])
	print("    этапы (тик — мс/физкадр, картинка — мс/кадр; физкадров %d, кадров %d): " % [pf, fr] + "; ".join(parts))
	if _Opt.vis_why.size() > 0:
		var wl := "    картинка: бойцов в списке ядра %d, тихих %d; пробуждения за окно:" % [GameManager.army.vis_listed(), GameManager.army.vis_quiet_count()]
		for wi in range(_Opt.vis_why.size()):
			if _Opt.vis_why[wi] > 0:
				wl += " %s %d;" % [_Opt.VIS_WHY_NAMES[wi], _Opt.vis_why[wi]]
		wl += " | отказы тишины:"
		for ni in range(_Opt.vis_noq.size()):
			if _Opt.vis_noq[ni] > 0:
				wl += " %s %d;" % [_Opt.VIS_NOQ_NAMES[ni], _Opt.vis_noq[ni]]
		print(wl + " | пропущено чередованием %d" % GameManager.vis_stretch_skips)
		var nw: int = _Opt.vis_why.size()
		if _Opt.look16.size() >= 12:
			var l16 := "    разворот взгляда — разборов позы / из них картинка не изменилась:"
			for bi in range(6):
				l16 += " %s%s %d/%d;" % [["игрок", "красный", "орда"][bi / 2], (" (копья)" if bi % 2 == 1 else ""), _Opt.look16[bi * 2], _Opt.look16[bi * 2 + 1]]
			print(l16)
		for fi in range(1, 3):
			var fl := "    картинка, сторона %s:" % ["игрок", "красный", "орда"][fi]
			var ftot := 0
			for wi in range(nw):
				var cf: int = _Opt.vis_why_f[fi * nw + wi]
				ftot += cf
				if cf > 0:
					fl += " %s %d;" % [_Opt.VIS_WHY_NAMES[wi], cf]
			var mvf := 0
			var allf := 0
			var sx := 0.0
			var sz := 0.0
			var dorm := 0
			for u in GameManager._live_units:
				if u != null and is_instance_valid(u) and (u as Unit).faction == fi and not (u as Unit).is_dead():
					allf += 1
					sx += (u as Unit).position.x
					sz += (u as Unit).position.z
					if not (u as Unit).tick_on:
						dorm += 1
					if (u as Unit).state == Unit.State.MOVING:
						mvf += 1
			print(fl + " | всего %d; живых %d, идут %d, без тика %d, центр масс (%.0f, %.0f)" % [ftot, allf, mvf, dorm, sx / float(maxi(allf, 1)), sz / float(maxi(allf, 1))])
		GameManager.vis_stretch_skips = 0
		_Opt.vis_why_reset()
	var line := "    системы (мс/кадр):"
	var k2 := 0
	for r in _Opt.sys_report():
		line += " %s=%.2f" % [String(r[0]), float(r[1]) / 1000.0 / float(maxi(fr, 1))]
		k2 += 1
		if k2 >= 14: break
	print(line)
	if prof:
		var pl := "    ветки (мс/физкадр, ранжирование):"
		k2 = 0
		for r in _Opt.prof_report():
			pl += " %s=%.2f(%.0f)" % [String(r[0]), float(r[1]) / 1000.0 / float(pf), float(r[2]) / float(pf)]
			k2 += 1
			if k2 >= 60: break
		print(pl)
		# Счётчики без времени: почему ядро вернуло идущего (mv_w), почему марш не взведён (mv_x/mv_r), взводы (mv_C)
		var cl := "    марш в ядре (событий на физкадр):"
		var rows_c: Array = []
		for r in _Opt.prof_report():
			var nm := String(r[0])
			if nm.begins_with("mvF") or nm.begins_with("pmF") or nm.begins_with("mv_w") or nm.begins_with("mv_x") or nm.begins_with("mv_r") or nm.begins_with("mv_C") or nm.begins_with("mv_ "):
				rows_c.append([nm, float(r[2]) / float(pf)])
		rows_c.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
		for rc in rows_c:
			cl += " %s=%.1f;" % [String(rc[0]), float(rc[1])]
		print(cl)
	if cls:
		var rows2: Array = []
		var tot := 0
		for id in _Opt._class_usec:
			rows2.append([String(id), int(_Opt._class_usec[id]), int(_Opt._class_ticks.get(id, 1))])
			tot += int(_Opt._class_usec[id])
		rows2.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
		var cl: String = ("    род:состояние (доля тика бойцов %, тиков/физкадр, мкс/тик), всего %.2f мс/физкадр:") % (float(tot) / 1000.0 / float(pf))
		for r in rows2.slice(0, 22):
			cl += " %s %.1f%%, %.0f, %.1f;" % [String(r[0]), 100.0 * float(r[1]) / float(maxi(tot, 1)), float(r[2]) / float(pf), float(r[1]) / float(r[2])]
		print(cl)
	if tags:
		var tu: PackedInt64Array = _Opt._tag_us
		var tn: PackedInt64Array = _Opt._tag_n
		var rows: Array = []
		for i in range(tu.size()):
			if tn[i] > 0:
				rows.append([i, int(tu[i]), int(tn[i])])
		rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
		var tl := "    теги тика бойца (тег: мс/физкадр, тиков/физкадр, мкс/тик):"
		for r in rows.slice(0, 16):
			tl += " %d: %.2f, %.0f, %.1f;" % [int(r[0]), float(r[1]) / 1000.0 / float(pf), float(r[2]) / float(pf), float(r[1]) / float(r[2])]
		print(tl)

func _run() -> void:
	Engine.max_fps = 0
	main = GameManager.main
	sm = main.selection_manager
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 6.0:
		await get_tree().physics_frame
	_Opt.tick_meter = true
	_Opt.vis_meter = true
	_Opt.vis_why_reset()
	_Opt.sys_meter = true
	_Opt.frame_watch = true
	if prof:
		_Opt.profile_physics = true
	if tags:
		_Opt.tag_meter = true
	if ord:
		_Opt.cmd_atk_probe = true
		_ord_pf0 = _pfc
		_o0 = [_Opt.cmd_atk_calls, Unit.atk_orders_n, Unit.tgt_sw_n, Unit.tgt_drop_n, Unit.light_sw_n]
	if cls:
		_Opt.class_meter = true
		_Opt.class_by_state = true
	var men: Array = _army()
	var c: Vector3 = GameManager._centroid_of(men)
	print("\n═════ ЗОНД qa_m18_saves: слот %d, приказ %s; армия игрока %d бойцов, центр (%.0f, %.0f); %s" % [
		slot, mode, men.size(), c.x, c.z, _counts()])
	if cens != "":
		_census(cens)
	await _window("ДО", pre)
	if mode == "foes":
		# Орда и красный идут маршем к центру армии игрока (голый command_move, как у штаба орды)
		var sent := 0
		for u in GameManager._live_units:
			if u == null or not is_instance_valid(u):
				continue
			var uf := u as Unit
			if uf.is_dead() or uf.garrisoned or uf.squad_id <= 0 or uf is Worker or uf.faction == Constants.FACTION_PLAYER or uf.attack_damage <= 0.0:
				continue
			if uf.dormant:
				uf.set_dormant(false)   # спящая площадка орды: будим тем же путём, что штаб (GoblinAI._wake_squad)
			uf.command_move(Vector3(c.x, 0.0, c.z))
			sent += 1
		print("  ПРИКАЗ ЧУЖИМ: марш к центру армии игрока, бойцов %d" % sent)
	elif mode != "none":
		# Ближний к центру армии чужой отряд от 10 бойцов
		var best := INF
		var foe: Unit = null
		for sid in GameManager.squads:
			var mm: Array = (GameManager.squads[sid] as Dictionary).get("members", [])
			if mm.size() < 10:
				continue
			var u0 = mm[0]
			if u0 == null or not is_instance_valid(u0) or (u0 as Unit).is_dead() or (u0 as Unit).garrisoned:
				continue
			if Constants.allied(Constants.FACTION_PLAYER, (u0 as Unit).faction):
				continue
			var d: float = (u0 as Unit).global_position.distance_to(c)
			if d < best:
				best = d
				foe = u0 as Unit
		if foe == null:
			print("  чужого отряда нет — приказ не отдан")
		else:
			sm._clear_selection()
			for n in men:
				if is_instance_valid(n) and not (n as Unit).is_dead():
					sm._select(n)
			GameManager.on_selection_changed(sm.selected_units)
			await get_tree().process_frame
			var fp: Vector3 = foe.global_position
			var nav0: int = GameManager.nav_routes_built
			var tc: int = Time.get_ticks_usec()
			if mode == "move":
				var dir: Vector3 = (fp - c)
				dir.y = 0.0
				var goal: Vector3 = c + dir.normalized() * minf(dist, maxf(dir.length() - 15.0, 10.0))
				sm.order_at_world(goal, false)
			elif mode == "rmb":
				var keep = sm.qa_pick_override
				sm.qa_pick_override = foe
				var cam: Camera3D = get_viewport().get_camera_3d()
				sm._handle_right_click(cam.unproject_position(fp + Vector3(0, 0.8, 0)))
				sm.qa_pick_override = keep
			else:
				sm.order_at_world(fp, true)
			var click_ms: float = float(Time.get_ticks_usec() - tc) * 0.001
			var nf := 0
			var qworst := 0.0
			while not sm._order_q.is_empty() and nf < 900:
				var t1: int = Time.get_ticks_usec()
				await get_tree().process_frame
				qworst = maxf(qworst, float(Time.get_ticks_usec() - t1) * 0.001)
				nf += 1
			print("  ПРИКАЗ %s по %s (сторона %d) в %.0f м от центра армии: обработчик %.1f мс, раздача %d кадров (худший кадр %.1f мс), A* %d" % [
				mode, foe.stat_id, foe.faction, best, click_ms, nf, qworst, GameManager.nav_routes_built - nav0])
	var done := 0.0
	var i := 1
	while done < post:
		await _window("ПОСЛЕ %d" % i, win)
		done += win
		i += 1
	if _Opt.defer_probe:
		var cnt: Dictionary = {}
		var stack: Array = [get_tree().root]
		while not stack.is_empty():
			var nd: Node = stack.pop_back()
			var key: String = nd.get_class()
			var scr: Variant = nd.get_script()
			if scr != null:
				key += ":" + String((scr as Script).resource_path).get_file()
			if nd.is_processing() or nd.is_processing_internal():
				key += " [P]"
			cnt[key] = int(cnt.get(key, 0)) + 1
			for ch in nd.get_children(true):
				stack.append(ch)
		var ck: Array = cnt.keys()
		ck.sort_custom(func(x, y): return int(cnt[x]) > int(cnt[y]))
		print("  УЗЛЫ ДЕРЕВА ([P] — идёт _process):")
		for k in ck.slice(0, 40):
			print("    %6d  %s" % [int(cnt[k]), String(k)])
		var TL = load("res://scripts/TelemetryLogger.gd")
		var keys: Array = TL.dp_acc.keys()
		keys.sort_custom(func(x, y): return int(TL.dp_acc[x]) > int(TL.dp_acc[y]))
		print("  ОТЛОЖЕННЫЕ ВЫЗОВЫ по подсистеме-постановщику, мс/кадр (кадров %d):" % TL.dp_frames)
		for k in keys.slice(0, 8):
			print("    %-28s %.3f" % [String(k), float(TL.dp_acc[k]) * 0.001 / float(maxi(TL.dp_frames, 1))])
		var hk: Array = TL.dp_heavy.keys()
		hk.sort_custom(func(x, y): return int(TL.dp_heavy[x]) > int(TL.dp_heavy[y]))
		print("  ТЯЖЁЛЫЕ ХВОСТЫ (> 4 мс): кадров %d, в среднем %.1f мс; отрезки > 50 мкс по постановщику, мс на такой кадр:" % [TL.dp_heavy_n, float(TL.dp_heavy_us) * 0.001 / float(maxi(TL.dp_heavy_n, 1))])
		for k in hk.slice(0, 12):
			print("    %-28s %.2f" % [String(k), float(TL.dp_heavy[k]) * 0.001 / float(maxi(TL.dp_heavy_n, 1))])
	if ord:
		_orders_report()
	print("═════ КОНЕЦ ═════")
	get_tree().quit()

## Перепись рода: состояние, цель (род, расстояние), аренды ядра, сторона
func _census(kind: String) -> void:
	var by: Dictionary = {}
	var ex := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var un := u as Unit
		if String(un.stat_id) != kind:
			continue
		var tg = un.attack_target
		var td := "нет цели"
		if tg != null and is_instance_valid(tg):
			var d: float = (tg as Node3D).global_position.distance_to(un.global_position)
			var tk: String = String((tg as Unit).stat_id) if tg is Unit else "постройка"
			td = "%s %s" % [tk, "≤3 м" if d <= 3.0 else ("≤12 м" if d <= 12.0 else ("≤30 м" if d <= 30.0 else ">30 м"))]
		var k: String = "сторона %d, сост. %d, %s, дрёма %s, напор %s, автопилот %s, ожид. %s, тик %s, спит %s" % [
			un.faction, int(un.state), td, str(un._atk_snooze), str(un._rear_press), str(un._auto_pilot),
			str(un._idle_wait), str(un.tick_on), str(un._phys_asleep)]
		by[k] = int(by.get(k, 0)) + 1
		if ex < 3:
			ex += 1
			print("    пример %s: отряд %d у (%.0f, %.0f)" % [kind, un.squad_id, un.global_position.x, un.global_position.z])
	var keys: Array = by.keys()
	keys.sort_custom(func(a, b): return int(by[a]) > int(by[b]))
	print("  ПЕРЕПИСЬ %s:" % kind)
	for k in keys.slice(0, 14):
		print("    %4d × %s" % [int(by[k]), String(k)])

## СВОДКА СТРОЯ боевых отрядов игрока (от 10 бойцов): слипание в точку
func _clump() -> String:
	var nn_all: Array = []
	var tight := 0
	var men := 0
	var ratios: Array = []
	var cs: Array = []
	var rs: Array = []
	var idle_sq := 0
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var mm: Array = sq.get("members", [])
		var pts: PackedVector2Array = PackedVector2Array()
		var fac := -1
		var moving := 0
		for u in mm:
			if u == null or not is_instance_valid(u) or (u as Unit).is_dead() or (u as Unit).garrisoned:
				continue
			var un := u as Unit
			fac = un.faction
			if un.state == Unit.State.MOVING:
				moving += 1
			pts.append(Vector2(un.position.x, un.position.z))
		if fac != Constants.FACTION_PLAYER or pts.size() < 10:
			continue
		var c := Vector2.ZERO
		for p in pts:
			c += p
		c /= float(pts.size())
		var r2 := 0.0
		for p in pts:
			r2 += p.distance_squared_to(c)
		var r: float = sqrt(r2 / float(pts.size()))
		cs.append(c)
		rs.append(r)
		if moving == 0:
			idle_sq += 1
		for i in range(pts.size()):
			var best := INF
			for j in range(pts.size()):
				if j != i:
					best = minf(best, pts[i].distance_squared_to(pts[j]))
			best = sqrt(best)
			nn_all.append(best)
			men += 1
			if best < 0.30:
				tight += 1
		var slots: Array = sq.get("slots", [])
		if slots.size() >= pts.size() and slots.size() >= 10:
			var sc := Vector2.ZERO
			var k := 0
			for sl in slots:
				if sl is Vector3:
					sc += Vector2((sl as Vector3).x, (sl as Vector3).z)
					k += 1
			if k >= 10:
				sc /= float(k)
				var s2 := 0.0
				for sl in slots:
					if sl is Vector3:
						s2 += Vector2((sl as Vector3).x, (sl as Vector3).z).distance_squared_to(sc)
				var sr: float = sqrt(s2 / float(k))
				if sr > 0.1:
					ratios.append(r / sr)
	var over := 0
	for i in range(cs.size()):
		for j in range(i + 1, cs.size()):
			if (cs[i] as Vector2).distance_to(cs[j]) < 0.6 * (float(rs[i]) + float(rs[j])):
				over += 1
	nn_all.sort()
	ratios.sort()
	if nn_all.is_empty():
		return "строй: отрядов игрока нет"
	print("    " + _clump_kinds())
	return "СТРОЙ: отрядов игрока %d (стоят %d), бойцов %d; сосед по отряду: медиана %.2f м, 10-й перц. %.2f м, ближе 0.30 м — %.1f %%; радиус отряда к радиусу разметки: медиана %.2f, 10-й перц. %.2f (отрядов %d); пар отрядов друг на друге %d" % [
		cs.size(), idle_sq, men, float(nn_all[nn_all.size() / 2]), float(nn_all[nn_all.size() / 10]), 100.0 * float(tight) / float(men),
		float(ratios[ratios.size() / 2]) if not ratios.is_empty() else 0.0, float(ratios[ratios.size() / 10]) if not ratios.is_empty() else 0.0, ratios.size(), over]

## По родам войск: сосед у бойцов и у ТОЧЕК РАЗМЕТКИ, доля тесных по состояниям
func _clump_kinds() -> String:
	var by: Dictionary = {}
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var mm: Array = sq.get("members", [])
		var us: Array = []
		for u in mm:
			if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and not (u as Unit).garrisoned:
				us.append(u)
		if us.size() < 10 or (us[0] as Unit).faction != Constants.FACTION_PLAYER:
			continue
		var kind: String = str((us[0] as Unit).stat_id)
		if not by.has(kind):
			by[kind] = {"n": 0, "tight": 0, "t_idle": 0, "t_move": 0, "t_atk": 0, "nn": [], "snn": [], "pnn": [], "off": []}
		var d: Dictionary = by[kind]
		for i in range(us.size()):
			var a := us[i] as Unit
			var best := INF
			var bestp := INF
			for j in range(us.size()):
				if j == i:
					continue
				var b := us[j] as Unit
				best = minf(best, Vector2(a.position.x - b.position.x, a.position.z - b.position.z).length_squared())
				bestp = minf(bestp, Vector2(a.post_pos.x - b.post_pos.x, a.post_pos.z - b.post_pos.z).length_squared())
			best = sqrt(best)
			(d["nn"] as Array).append(best)
			(d["pnn"] as Array).append(sqrt(bestp))
			(d["off"] as Array).append(Vector2(a.position.x - a.post_pos.x, a.position.z - a.post_pos.z).length())
			d["n"] = int(d["n"]) + 1
			if best < 0.30:
				d["tight"] = int(d["tight"]) + 1
				if a.state == Unit.State.IDLE: d["t_idle"] = int(d["t_idle"]) + 1
				elif a.state == Unit.State.MOVING: d["t_move"] = int(d["t_move"]) + 1
				elif a.state == Unit.State.ATTACKING: d["t_atk"] = int(d["t_atk"]) + 1
		var slots: Array = sq.get("slots", [])
		var sp: Array = []
		for sl in slots:
			if sl is Vector3:
				sp.append(Vector2((sl as Vector3).x, (sl as Vector3).z))
		for i in range(sp.size()):
			var bs := INF
			for j in range(sp.size()):
				if j != i:
					bs = minf(bs, (sp[i] as Vector2).distance_squared_to(sp[j]))
			if bs < INF:
				(d["snn"] as Array).append(sqrt(bs))
	_dump_worst()
	var out := "ПО РОДАМ:"
	for kind in by:
		var d: Dictionary = by[kind]
		for key in ["nn", "snn", "pnn", "off"]:
			(d[key] as Array).sort()
		var nn: Array = d["nn"]
		var snn: Array = d["snn"]
		var pnn: Array = d["pnn"]
		var off: Array = d["off"]
		out += " %s n=%d: сосед мед. %.2f, тесных %.0f %% (покой %d, ход %d, бой %d); сосед поста мед. %.2f, разметки мед. %.2f (точек %d); до поста мед. %.1f м, 90-й %.1f м |" % [
			kind, int(d["n"]), float(nn[nn.size() / 2]), 100.0 * float(d["tight"]) / float(d["n"]), int(d["t_idle"]), int(d["t_move"]), int(d["t_atk"]),
			float(pnn[pnn.size() / 2]), float(snn[snn.size() / 2]) if not snn.is_empty() else -1.0, snn.size(),
			float(off[off.size() / 2]), float(off[off.size() * 9 / 10])]
	return out

var _dumped := 0
## Худшие отряды по слипшимся ПОСТАМ: что у них в записи отряда и у бойцов
func _dump_worst() -> void:
	if _dumped >= 1 or not ("dump=1" in OS.get_cmdline_user_args()):
		return
	_dumped += 1
	var rows: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var us: Array = []
		for u in sq.get("members", []):
			if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and not (u as Unit).garrisoned:
				us.append(u)
		if us.size() < 10 or (us[0] as Unit).faction != Constants.FACTION_PLAYER:
			continue
		var pn: Array = []
		var pc := Vector2.ZERO
		var bc := Vector2.ZERO
		for i in range(us.size()):
			var a := us[i] as Unit
			pc += Vector2(a.post_pos.x, a.post_pos.z)
			bc += Vector2(a.position.x, a.position.z)
			var bp := INF
			for j in range(us.size()):
				if j != i:
					var b := us[j] as Unit
					bp = minf(bp, Vector2(a.post_pos.x - b.post_pos.x, a.post_pos.z - b.post_pos.z).length())
			pn.append(bp)
		pn.sort()
		pc /= float(us.size())
		bc /= float(us.size())
		var pr := 0.0
		var br := 0.0
		var st: Dictionary = {}
		var same := 0
		for u in us:
			var a := u as Unit
			pr += Vector2(a.post_pos.x, a.post_pos.z).distance_squared_to(pc)
			br += Vector2(a.position.x, a.position.z).distance_squared_to(bc)
			var k: String = str(Unit.State.keys()[a.state])
			st[k] = int(st.get(k, 0)) + 1
		rows.append([float(pn[pn.size() / 2]), sid, us, sqrt(pr / float(us.size())), sqrt(br / float(us.size())), st, pc, bc])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	print("    ── ХУДШИЕ ПО ПОСТАМ (сосед поста, медиана) ──")
	for r in rows.slice(0, 7) + rows.slice(rows.size() - 2, rows.size()):
		var sid: int = int(r[1])
		var us: Array = r[2]
		var sq: Dictionary = GameManager.squads[sid]
		var u0 := us[0] as Unit
		var keys: Array = []
		for k in sq.keys():
			var v: Variant = sq[k]
			if v is Array or v is Dictionary or v is PackedVector3Array:
				keys.append("%s[%d]" % [str(k), (v as Variant).size()])
			else:
				keys.append("%s=%s" % [str(k), str(v).substr(0, 28)])
		print("    отряд %d %s n=%d: сосед поста %.2f м, радиус постов %.2f, радиус тел %.2f, посты у (%.0f, %.0f), тела у (%.0f, %.0f); состояния %s; стойка %s; бой %s; орден %s" % [
			sid, u0.stat_id, us.size(), float(r[0]), float(r[3]), float(r[4]), (r[6] as Vector2).x, (r[6] as Vector2).y, (r[7] as Vector2).x, (r[7] as Vector2).y,
			str(r[5]), u0.stance, str(GameManager.squad_in_combat(sid)), str(GameManager.squad_orders.get(sid, "-")).substr(0, 120)])
		print("      запись: %s" % ", ".join(keys).substr(0, 900))

## ── ЛОВУШКА «ЦЕЛИ ХОДА В ОДНУ ТОЧКУ»: раз в 20 физкадров ищет отряд игрока, у
## которого цели хода идущих слиплись (сосед цели < 0.15 м), печатает ИСТОЧНИК
## приказа (стек Unit.command_move) — по одному разу на отряд и источник
var _trap_seen: Dictionary = {}
var _trap_n := 0
func _physics_process(_dt: float) -> void:
	_trap_n += 1
	if _trap_n % 20 != 0 or not Unit.dbg_order_src:
		return
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var mv: Array = []
		for u in sq.get("members", []):
			if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and (u as Unit).faction == Constants.FACTION_PLAYER \
					and (u as Unit).state == Unit.State.MOVING and String((u as Unit).dbg_src) != "":
				mv.append(u)
		if mv.size() < 15:
			continue
		var nn: Array = []
		var c := Vector2.ZERO
		for i in range(mv.size()):
			var a := mv[i] as Unit
			c += Vector2(a.move_target.x, a.move_target.z)
			var b := INF
			for j in range(mv.size()):
				if j != i:
					b = minf(b, Vector2(a.move_target.x - (mv[j] as Unit).move_target.x, a.move_target.z - (mv[j] as Unit).move_target.z).length())
			nn.append(b)
		nn.sort()
		if float(nn[nn.size() / 2]) >= 0.15:
			continue
		c /= float(mv.size())
		var r := 0.0
		var srcs: Dictionary = {}
		for u in mv:
			r += Vector2((u as Unit).move_target.x, (u as Unit).move_target.z).distance_squared_to(c)
			srcs[(u as Unit).dbg_src] = int(srcs.get((u as Unit).dbg_src, 0)) + 1
		for k in srcs:
			var key: String = "%s" % [str(k)]
			if _trap_seen.has(key):
				_trap_seen[key] = int(_trap_seen[key]) + int(srcs[k])
				continue
			_trap_seen[key] = int(srcs[k])
			print("  [ЛОВУШКА] t=%.1f отряд %d %s: идут %d, сосед цели хода %.2f м, радиус целей %.2f м, бой %s; источник ×%d: %s" % [
				Unit.game_sec, int(sid), (mv[0] as Unit).stat_id, mv.size(), float(nn[nn.size() / 2]), sqrt(r / float(mv.size())),
				str(GameManager.squad_in_combat(int(sid))), int(srcs[k]), str(k)])
func _exit_tree() -> void:
	for k in _trap_seen:
		print("  [ЛОВУШКА ИТОГ] бойцов ×%d: %s" % [int(_trap_seen[k]), str(k)])

## Сводка потока приказов атаки: место вызова × сторона × род × отношение к прежней цели
func _orders_report() -> void:
	var tot := 0
	var by_who: Dictionary = {}
	var by_rel: Dictionary = {}
	var by_fac: Dictionary = {}
	var by_cls: Dictionary = {}
	var rows: Array = []
	for k in _Opt.cmd_atk:
		var n: int = int(_Opt.cmd_atk[k])
		var p: PackedStringArray = String(k).split("|")
		tot += n
		by_who[p[0]] = int(by_who.get(p[0], 0)) + n
		by_rel[p[3]] = int(by_rel.get(p[3], 0)) + n
		by_fac[p[1]] = int(by_fac.get(p[1], 0)) + n
		by_cls[p[1] + ":" + p[2]] = int(by_cls.get(p[1] + ":" + p[2], 0)) + n
		rows.append([String(k), n])
	print("  ПОТОК ПРИКАЗОВ АТАКИ: принято %d, вызовов %d (отказано до приёма %d)" % [tot, _Opt.cmd_atk_calls, _Opt.cmd_atk_calls - tot - Unit.light_sw_n])
	for pair in [["по отношению к прежней цели", by_rel], ["по сторонам", by_fac], ["по сторона:род", by_cls], ["по месту вызова", by_who], ["по цепочке вызова", _Opt.cmd_atk_chain], ["место|сторона:род|достаёт ли|с прошлого приказа бойца", _Opt.cmd_atk_gap]]:
		var d: Dictionary = pair[1]
		var ks: Array = d.keys()
		ks.sort_custom(func(a, b): return int(d[a]) > int(d[b]))
		print("  — %s:" % String(pair[0]))
		for k in ks.slice(0, 24):
			print("    %7d  %5.1f%%  %s" % [int(d[k]), 100.0 * float(int(d[k])) / float(maxi(tot, 1)), String(k)])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	print("  — подробно (место|сторона|род|цель|состояние|forced):")
	for r in rows.slice(0, 30):
		print("    %7d  %5.1f%%  %s" % [int(r[1]), 100.0 * float(int(r[1])) / float(maxi(tot, 1)), String(r[0])])
	print("  — ВСЕ ПРИКАЗЫ (ход и атака) по источнику|роду|состоянию, всего %d:" % _Opt.cmd_total)
	for r in _Opt.cmd_report().slice(0, 22):
		print("    %7d  %5.1f%%  %s | %s | %d" % [int(r[3]), 100.0 * float(int(r[3])) / float(maxi(_Opt.cmd_total, 1)), String(r[0]), String(r[1]), int(r[2])])
	var nm: Array = ["возобновление марша (command_move)", "раздача цели отряду", "заслон на марше", "подтяг к заслону в бою"]
	print("  — ЦЕНА (за всё время после окна ДО, физкадров %d):" % (_pfc - _ord_pf0))
	for i in range(4):
		print("    %-36s вызовов %6d, всего %7.1f мс, %5.1f мкс на вызов, %.3f мс/физкадр" % [String(nm[i]), int(_Opt.cmd_un[i]), float(_Opt.cmd_us[i]) / 1000.0,
			float(_Opt.cmd_us[i]) / float(maxi(int(_Opt.cmd_un[i]), 1)), float(_Opt.cmd_us[i]) / 1000.0 / float(maxi(_pfc - _ord_pf0, 1))])
	var dk: Array = _Opt.cmd_drop.keys()
	var dt := 0
	for k in dk:
		dt += int(_Opt.cmd_drop[k])
	dk.sort_custom(func(a, b): return int(_Opt.cmd_drop[a]) > int(_Opt.cmd_drop[b]))
	print("  — СБРОСЫ ЦЕЛИ (%d): место|сторона:род|возраст приказа:" % dt)
	for k in dk.slice(0, 24):
		print("    %7d  %5.1f%%  %s" % [int(_Opt.cmd_drop[k]), 100.0 * float(int(_Opt.cmd_drop[k])) / float(maxi(dt, 1)), String(k)])
	var hist: Dictionary = {}
	var hot := 0
	var hot_n := 0
	for uid in _Opt.cmd_atk_unit:
		var n: int = int((_Opt.cmd_atk_unit[uid] as Array)[1])
		var b: String = "1" if n == 1 else ("2-5" if n <= 5 else ("6-20" if n <= 20 else ("21-60" if n <= 60 else ">60")))
		hist[b] = int(hist.get(b, 0)) + 1
		if n > 20:
			hot += 1
			hot_n += n
	print("  — бойцов с приказами %d; по числу приказов на бойца: %s; «горячих» (> 20) %d бойцов дали %d приказов (%.0f%%)" % [
		_Opt.cmd_atk_unit.size(), str(hist), hot, hot_n, 100.0 * float(hot_n) / float(maxi(tot, 1))])
