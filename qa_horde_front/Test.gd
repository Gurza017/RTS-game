extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_HORDE_FRONT — фронт орды (ТЗ 20.11.2026, второе письмо, п. 1 и 4):
## scripts/goblin/HordeFront.gd, ручка perf_config.horde_front.
## Быстрый стенд: живая Main, свой берег орды, чистое поле. Чужой фронт —
## 5 отрядов копейщиков игрока в «Защите» линией и 2 отряда лучников за ними.
##   W — ВОЛНА ВОЖАКА (GoblinAI._launch): 6 пехоты, 2 туши, 4 конницы;
##   E — ШТУРМ ПО ЧАСАМ (GoblinFortressAssaultEvent.launch_wave): 5/5/4.
## Вердикты (с ручкой): F1 фронт встал; F2 линия шире глубины, отряды врозь;
## F3 ввод порциями (в бою разом не больше порции + ответивших на угрозу);
## F4 обход: крайние заходят за край чужого фронта; F5 конница не в первой
## свалке и заходит шире пехоты; F6 приказов на отряд — единицы; F7 орда бой
## выигрывает (заслон выбит); F8 фронт снят, отряды разбужены.
## Без ручки (-- knob=horde_front:0) — те же числа печатью «K».
## Замер: мс физкадра в бою (стена, шумит при чужих прогонах рядом).
## Запуск: godot --headless --path . res://qa_horde_front/Test.tscn [-- scene=w|e|we]

const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const _Opt := preload("res://scripts/perf_config.gd")
const _Front := preload("res://scripts/goblin/HordeFront.gd")
const _Raid := preload("res://scripts/goblin/RaidManager.gd")

var main = null
var ga = null
var ev = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _scene := "we"
var _done := false
var _fclk = null

func _ready() -> void:
	# Стенд стережёт ПРЕЖНИЙ штаб орды; простой штаб (ТЗ 21.11.2026) — qa_horde_simple
	preload("res://scripts/perf_config.gd").horde_hq_simple = false
	_Opt.horde_edge_entry = false
	_Opt.truce_strict = false
	_Opt.goblin_late_surge = false
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("scene="):
			_scene = String(a).substr(6)
	call_deferred("_run")
	get_tree().create_timer(1500.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if not _Opt.horde_front:
		print("  K %s%s" % [t, ("  — " + d) if d != "" else ""])
		return
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_horde_front (horde_front=%s): прошло %d, провалов: %d ═════" % [str(_Opt.horde_front), _pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _members(sid: int) -> Array:
	var o: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return o
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			o.append(m)
	return o

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.x != INF else Vector3.INF

func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _player_squad(uid: String, at: Vector3, face: Vector3) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	var sid: int = GameManager.new_squad(P, uid)
	var lat := Vector3(-face.z, 0.0, face.x)
	for i in range(30):
		var p: Vector3 = at - face * (float(i / 10) * 0.6) + lat * (float(i % 10) * 0.6 - 2.7)
		var u: Unit = scene.instantiate()
		u.faction = P
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		if uid == "spearman":
			u.set_stance("defense")
		GameManager.add_to_squad(sid, u)
	return sid

## Чужой фронт: 5 копейщиков линией поперёк курса орды, 2 лучника за ними
func _foe_front(c: Vector3, toward_horde: Vector3) -> Array:
	var lat := Vector3(-toward_horde.z, 0.0, toward_horde.x)
	var out: Array = []
	for k in range(5):
		out.append(_player_squad("spearman", GameManager.land_target(c + lat * (float(k) - 2.0) * 9.0), toward_horde))
	for k2 in range(2):
		out.append(_player_squad("archer", GameManager.land_target(c - toward_horde * 12.0 + lat * (float(k2) - 0.5) * 14.0), toward_horde))
	return out

func _kill(sids: Array) -> void:
	for s in sids:
		for u in _members(int(s)):
			(u as Unit).take_damage(1.0e12)

func _wipe_others(keep: Array) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u != null and not u.is_dead() and not keep.has(u.squad_id):
			u.take_damage(1.0e12)

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "gnoll_ai", "pig_boss_cmd", "lair_director", "enemy_guard"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	for lair in GameManager.troll_lairs:
		if lair != null and is_instance_valid(lair):
			(lair as Node).process_mode = Node.PROCESS_MODE_DISABLED
	ga = main.goblin_ai
	ev = main.get("assault_event")
	ga._reserve_done = true
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_wipe_others([])
	await pframes(4)
	ga.guards.clear()
	_fclk = load("res://qa_mass_am/FrameClock.gd").make(get_tree().root)
	_fclk.on = true
	print("    ручка horde_front = %s" % str(_Opt.horde_front))
	if _scene.contains("w"):
		await _scene_wave()
	if _scene.contains("e"):
		await _scene_event()
	_finish()

## Общий замер боя: sids — отряды орды, foes — отряды игрока, st_get — где фронт
func _watch(tag: String, sids: Array, foes: Array, st_get: Callable, max_sec: float) -> Dictionary:
	var cav: Array = []
	for s in sids:
		if GameManager.squad_type(int(s)) == "goblin_rider":
			cav.append(int(s))
	var men0 := 0
	for f in foes:
		men0 += _members(int(f)).size()
	var gob0 := 0
	for s0 in sids:
		gob0 += _members(int(s0)).size()
	var ord0: Dictionary = (ga.squad_orders_n as Dictionary).duplicate()
	var issued0: int = ga.orders_issued
	var r := {"contact": -1.0, "form_t": -1.0, "width": 0.0, "depth": 0.0, "min_gap": INF, "peak20": 0,
		"wait10": -1, "sent10": -1, "cav_early": 0, "cav_lat": 0.0, "cav_sent": 0, "flank_n": 0, "flank_out": INF,
		"win_t": -1.0, "men0": men0, "gob0": gob0, "peak_all": 0, "asleep_peak": 0, "ms_sum": 0.0, "ms_n": 0,
		"heap_peak": 0, "front_seen": false, "end_seen": false}
	var seen_flank: Dictionary = {}
	var f := 0
	while float(f) / 60.0 < max_sec:
		await pframes(30)
		f += 30
		# Цена кадра процессором: физкадр + кадр отрисовки (FrameClock), окно 0.5 с
		var ms: float = (float(_fclk.w_phys) / float(maxi(_fclk.w_phys_n, 1)) + float(_fclk.w_proc) / float(maxi(_fclk.w_proc_n, 1))) / 1000.0
		_fclk.w_phys = 0; _fclk.w_phys_n = 0; _fclk.w_proc = 0; _fclk.w_proc_n = 0
		var t: float = float(f) / 60.0
		var fighting := 0
		var cav_fight := 0
		var asleep := 0
		var heap := 0
		var fc := Vector3.ZERO
		var fk := 0
		var men := 0
		for fs in foes:
			var cc: Vector3 = _centre(int(fs))
			men += _members(int(fs)).size()
			if cc.x != INF:
				fc += cc
				fk += 1
		fc = fc / float(fk) if fk > 0 else Vector3.INF
		for s2 in sids:
			var mm: Array = _members(int(s2))
			if mm.is_empty():
				continue
			if GameManager.squad_in_combat(int(s2)):
				fighting += 1
				if cav.has(int(s2)):
					cav_fight += 1
			for m in mm:
				if (m as Unit).dormant:
					asleep += 1
				if fc.x != INF and _d2((m as Unit).position, fc) < 22.0:
					heap += 1
		if float(r["contact"]) < 0.0 and fighting > 0:
			r["contact"] = t
		if float(r["contact"]) >= 0.0:
			r["ms_sum"] = float(r["ms_sum"]) + ms
			r["ms_n"] = int(r["ms_n"]) + 1
			r["heap_peak"] = maxi(int(r["heap_peak"]), heap)
			r["peak_all"] = maxi(int(r["peak_all"]), fighting)
			if t - float(r["contact"]) <= 20.0:
				r["peak20"] = maxi(int(r["peak20"]), fighting)
		r["asleep_peak"] = maxi(int(r["asleep_peak"]), asleep)
		var stv: Variant = st_get.call()
		if stv != null:
			var st: Dictionary = stv
			r["front_seen"] = true
			var dir: Vector3 = st["dir"]
			var lat: Vector3 = st["lat"]
			# Линия по плану — в первый замер фронта (места пехоты и туш)
			if not r.has("plan_seen"):
				r["plan_seen"] = true
				var lmin := INF; var lmax := -INF; var amin := INF; var amax := -INF
				var cs: Array = []
				for sid in (st["slot"] as Dictionary):
					if (st["cav"] as Dictionary).has(sid):
						continue
					var c3: Vector3 = st["slot"][sid]
					cs.append(c3)
					var o: Vector3 = c3 - (st["c"] as Vector3)
					lmin = minf(lmin, o.dot(lat)); lmax = maxf(lmax, o.dot(lat))
					amin = minf(amin, o.dot(dir)); amax = maxf(amax, o.dot(dir))
				r["width"] = lmax - lmin if lmax > lmin else 0.0
				r["depth"] = amax - amin if amax > amin else 0.0
				for i in range(cs.size()):
					for j in range(i + 1, cs.size()):
						r["min_gap"] = minf(float(r["min_gap"]), _d2(cs[i], cs[j]))
				print("    %s t=%.0f линия по плану: мест %d, ширина %.0f м, глубина %.0f м, ближайшие места %.1f м" % [
					tag, t, cs.size(), float(r["width"]), float(r["depth"]), float(r["min_gap"])])
			if bool(st["formed"]) and float(r["form_t"]) < 0.0:
				r["form_t"] = t
				print("    %s t=%.0f линия встала (первая порция): спят %d бойцов" % [tag, t, asleep])
			if float(r["form_t"]) >= 0.0 and int(r["sent10"]) < 0 and t - float(r["form_t"]) >= 10.0:
				r["sent10"] = (st["sent"] as Dictionary).size()
				r["wait10"] = (st["slot"] as Dictionary).size()
			var cav_sent := 0
			for sid2 in (st["sent"] as Dictionary):
				var rec: Dictionary = st["sent"][sid2]
				if String(rec["kind"]) == "cav":
					cav_sent += 1
					if rec.has("via") and fc.x != INF:
						r["cav_lat"] = maxf(float(r["cav_lat"]), absf(((rec["via"] as Vector3) - fc).dot(lat)))
				elif String(rec["kind"]) == "flank" and rec.has("via") and fc.x != INF:
					# Вынос точки захода вбок от отряда-цели (раз, в замер выдачи)
					if not seen_flank.has(sid2):
						seen_flank[sid2] = true
						var tc: Vector3 = _centre(int(rec["foe"]))
						if tc.x != INF:
							r["flank_out"] = minf(float(r["flank_out"]), absf(((rec["via"] as Vector3) - tc).dot(lat)))
			r["cav_sent"] = maxi(int(r["cav_sent"]), cav_sent)
			if cav_sent == 0 and cav_fight > 0:
				r["cav_early"] = int(r["cav_early"]) + 1
		elif bool(r["front_seen"]):
			r["end_seen"] = true
		if f % 600 == 0:
			print("    %s t=%3.0f с: в бою %d отр. (конницы %d), в свалке %d гобл., спят %d, заслон %d из %d, %.2f мс цены кадра (CPU)" % [
				tag, t, fighting, cav_fight, heap, asleep, men, men0, ms])
		if men == 0:
			r["win_t"] = t
			break
	r["flank_n"] = _Front.sent_flank
	var gob := 0
	for s5 in sids:
		gob += _members(int(s5)).size()
	r["gob"] = gob
	var omax := 0
	var osum := 0
	for s6 in sids:
		var d: int = int(ga.squad_orders_n.get(int(s6), 0)) - int(ord0.get(int(s6), 0))
		omax = maxi(omax, d)
		osum += d
	r["ord_max"] = omax
	r["ord_sum"] = osum
	r["issued"] = ga.orders_issued - issued0
	return r

func _report(tag: String, r: Dictionary, n_sq: int, foe_halfw: float) -> void:
	var ms: float = float(r["ms_sum"]) / float(maxi(int(r["ms_n"]), 1))
	print("    %s ИТОГ: контакт %.0f с, линия %.0f с, в бою разом (20 с от контакта) %d из %d, пик за бой %d; пик гоблинов в 22 м от центра заслона %d; спало до %d; порций %d (в лоб %d, в обход %d, конницы %d, ответили на угрозу %d); приказов отрядам %d (макс. на отряд %d), бойцам %d; заслон выбит за %s; орда %d → %d; %.2f мс цены кадра (CPU) в бою" % [
		tag, float(r["contact"]), float(r["form_t"]), int(r["peak20"]), n_sq, int(r["peak_all"]), int(r["heap_peak"]),
		int(r["asleep_peak"]), _Front.doses, _Front.sent_front, _Front.sent_flank, _Front.sent_cav, _Front.threat_commits,
		int(r["ord_sum"]), int(r["ord_max"]), int(r["issued"]),
		("%.0f с" % float(r["win_t"])) if float(r["win_t"]) >= 0.0 else "не выбит", int(r["gob0"]), int(r["gob"]), ms])
	verdict("%s-F1 фронт встал" % tag, bool(r["front_seen"]))
	verdict("%s-F2 линия шире глубины, отряды врозь" % tag, float(r["width"]) >= 1.5 * maxf(float(r["depth"]), 8.0) and float(r["min_gap"]) >= 9.0,
		"ширина %.0f м, глубина %.0f м, ближайшие центры %.1f м" % [float(r["width"]), float(r["depth"]), float(r["min_gap"])])
	verdict("%s-F3 ввод порциями" % tag, int(r["sent10"]) >= 0 and int(r["sent10"]) <= _Front.DOSE + 3 and int(r["wait10"]) >= 1,
		"через 10 с после первой порции введено %d, ждут %d; в бою разом за 20 с %d из %d" % [int(r["sent10"]), int(r["wait10"]), int(r["peak20"]), n_sq])
	if _Opt.horde_front_prio:
		# ТЗ 20.11.2026 (четвёртое письмо, п. 4): туши/тролли — первой порцией в лоб, цели по роду
		var bw: int = mini(_Front.first_dose_bigs_avail, _Front.DOSE_PRIO - _Front.DOSE_FLANK_PRIO)
		verdict("%s-F9 туши первой порцией, цели по роду" % tag,
			_Front.first_dose_bigs >= bw and (_Front.first_dose_bigs_avail == 0 or _Front.prio_picks >= 1),
			"туш в первой порции %d из %d на линии; выборов цели по роду %d; порция %d" % [
				_Front.first_dose_bigs, _Front.first_dose_bigs_avail, _Front.prio_picks, _Front.DOSE_PRIO])
	verdict("%s-F4 обход: крайние заходят за край чужого фронта" % tag, int(r["flank_n"]) >= 1 and float(r["flank_out"]) >= 15.0,
		"отрядов в обход %d, точка захода вынесена на %.0f м вбок от крайнего чужого отряда (полуширина чужого фронта %.0f м)" % [int(r["flank_n"]), float(r["flank_out"]), foe_halfw])
	verdict("%s-F5 конница не в первой свалке, заходит шире пехоты" % tag, int(r["cav_early"]) == 0 and int(r["cav_sent"]) >= 1 and float(r["cav_lat"]) > foe_halfw + 15.0,
		"замеров «конница дерётся до своей порции» %d, конницы введено %d, заход в %.0f м от центра" % [int(r["cav_early"]), int(r["cav_sent"]), float(r["cav_lat"])])
	verdict("%s-F6 приказов на отряд — единицы" % tag, int(r["ord_max"]) <= 10, "макс. %d, всего %d на %d отрядов" % [int(r["ord_max"]), int(r["ord_sum"]), n_sq])
	verdict("%s-F7 орда выбивает заслон" % tag, float(r["win_t"]) >= 0.0, "за %.0f с, потери орды %d" % [float(r["win_t"]), int(r["gob0"]) - int(r["gob"])])

# ═══ W. ВОЛНА ВОЖАКА ═════════════════════════════════════════════════════════
func _scene_wave() -> void:
	print("\n═════ W. ВОЛНА ВОЖАКА: 6 пехоты, 2 туши, 4 конницы на линию копейщиков ═════")
	_Front.reset_counters()
	var fp: Vector3 = main.ford_point()
	var s: float = signf(ga.village.x - fp.x)
	if s == 0.0:
		s = 1.0
	var wst: bool = _Opt.wave_stages
	_Opt.wave_stages = false
	var home_c := Vector3(fp.x + s * 185.0, 0.0, fp.z + 70.0)
	var foe_c := Vector3(fp.x + s * 95.0, 0.0, fp.z + 70.0)
	main._clear_area_of_resources((home_c + foe_c) * 0.5, 110.0)
	var foes: Array = _foe_front(foe_c, Vector3(s, 0.0, 0.0))
	ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
	ga._plan = {}
	ga._ready_q.clear()
	var kinds: Array = ["goblin_spearman", "goblin_spearman", "goblin_spearman", "goblin_spearman", "goblin_spearman",
		"goblin_spearman", "big_goblin", "big_goblin", "goblin_rider", "goblin_rider", "goblin_rider", "goblin_rider"]
	var counts: Array = [60, 60, 60, 60, 60, 60, 7, 7, 30, 30, 30, 30]
	var sids: Array = []
	var course := Vector3(-s, 0.0, 0.0)
	for i in range(kinds.size()):
		var base: Vector3 = GameManager.land_target(home_c + Vector3(s * float(i / 3) * 13.0, 0.0, (float(i % 3) - 1.0) * 15.0))
		var sid: int = int(main.spawn_goblin_squad(kinds[i], int(counts[i]), base, false, 0, false))
		if sid > 0:
			ga._set_horde_formation(sid, base, int(counts[i]), course)
			sids.append(sid)
	await pframes(60)
	var keep: Array = sids.duplicate()
	keep.append_array(foes)
	_wipe_others(keep)
	var n0: int = ga.waves.size()
	ga._launch("big_a", sids)
	if ga.waves.size() <= n0:
		verdict("W-F0 волна вышла", false)
		return
	var w: Dictionary = ga.waves[ga.waves.size() - 1]
	w["pos"] = GameManager.land_target(foe_c)
	w["node"] = null
	w["tactic"] = "front"
	w["name"] = "assault"
	ga._assign_points(w)
	for sid5 in sids:
		ga._order_move(sid5, (w["pts"] as Dictionary)[sid5]["stage"], false)
	var r: Dictionary = await _watch("W", sids, foes, func(): return w.get("front"), 240.0)
	_report("W", r, sids.size(), 18.0)
	await pframes(60 * 14)
	var awake := true
	for s2 in sids:
		for m in _members(int(s2)):
			if (m as Unit).dormant:
				awake = false
	verdict("W-F8 фронт снят, отряды разбужены", not w.has("front") and awake, "фронтов %d, снято %d" % [_Front.fronts_made, _Front.fronts_done])
	_Opt.wave_stages = wst
	_kill(sids)
	_kill(foes)
	ga.waves.clear()
	await pframes(30)

# ═══ E. ШТУРМ ПО ЧАСАМ ══════════════════════════════════════════════════════
func _scene_event() -> void:
	print("\n═════ E. ШТУРМ ПО ЧАСАМ: 5 конницы, 5 пехоты, 4 туши; заслон на берегу орды ═════")
	if ev == null:
		verdict("E-F0 модуль штурма подключён", false)
		return
	_Front.reset_counters()
	ev.set_raids(false)
	ev.set_pair(false)
	ev.set_schedule([])
	var wid: int = int(ev.launch_wave({"t": ev.clock, "kind": _Raid.KIND_ASSAULT,
		"comp": {"goblin_rider": 5, "goblin_spearman": 5, "big_goblin": 4}, "label": "стенд"}))
	if wid <= 0:
		verdict("E-F0 волна вышла", false)
		return
	var route: Array = ev.route()
	var stage: Array = ev.stage_slots()
	var a := Vector3.ZERO
	for sp in stage:
		a += (sp as Vector3)
	a /= float(maxi(stage.size(), 1))
	# Заслон — на маршруте волны, в ~110 м пути от площадки сбора
	var prev: Vector3 = a
	var left := 110.0
	var foe_c: Vector3 = route[0]
	var dir := Vector3.FORWARD
	for rp in route:
		var seg: Vector3 = (rp as Vector3) - prev
		seg.y = 0.0
		if seg.length() >= left:
			dir = seg.normalized()
			foe_c = prev + dir * left
			break
		left -= seg.length()
		if seg.length() > 0.1:
			dir = seg.normalized()
		prev = rp
		foe_c = rp
	foe_c = GameManager.land_target(foe_c)
	main._clear_area_of_resources(foe_c, 70.0)
	var foes: Array = _foe_front(foe_c, -dir)
	var sids: Array = []
	var f := 0
	while f < 60 * 60 and String(ev.wave_stage(wid)) == "stage":
		await pframes(30)
		f += 30
	for rr in ev.spawned:
		if int((rr as Dictionary)["wave"]) == wid:
			sids.append(int((rr as Dictionary)["sid"]))
	print("    волна вышла: отрядов %d, площадка → заслон %.0f м" % [sids.size(), _d2(a, foe_c)])
	var getter: Callable = func():
		var wv: Variant = ev._waves.get(wid)
		return (wv as Dictionary).get("front") if wv != null else null
	var r: Dictionary = await _watch("E", sids, foes, getter, 300.0)
	_report("E", r, sids.size(), 18.0)
	await pframes(60 * 14)
	var wv2: Variant = ev._waves.get(wid)
	var marching := 0
	for s2 in sids:
		if ev.squad_mode(int(s2)) == "march" or ev.squad_mode(int(s2)) == "siege":
			marching += 1
	verdict("E-F8 фронт снят, волна идёт дальше", wv2 != null and not (wv2 as Dictionary).has("front") and marching > 0,
		"отрядов на марше %d, фронтов %d, снято %d" % [marching, _Front.fronts_made, _Front.fronts_done])
	_kill(sids)
	_kill(foes)
	await pframes(30)
