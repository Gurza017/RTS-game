extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ВЫХОД ВОЛНЫ ВОЖАКА ПОВЕРХ ИДУЩЕГО БОЯ» (ТЗ 20.11.2026, п. 3)
## ═══════════════════════════════════════════════════════════════════════════
## Живая Main (река, границы, туман, HUD). Вердиктов нет: измеритель.
## Ход:
##   1. ФОН — армия людей (на западном берегу, [A] за брод) и первая волна орды
##      штатным путём вожака (GoblinAI._launch) сходятся у брода;
##   2. ПОКУПКА — на buy_at-й секунде вожак «покупает» вторую волну с
##      Свинобоссом тем же путём, что _production_tick: Main.spawn_goblin_squad
##      (очередь рождения, вход из-за кромки, разметка, сон на площадке сбора),
##      Main.spawn_boss_squad; отряд раз в gap с;
##   3. ВЫХОД — на launch_at-й секунде GoblinAI._launch("boss", …): пробуждение,
##      привалы WaveMarch, очередь приказов, марш к броду, контакт.
## Каждый кадр — часы физики/кадра (qa_mass_am/FrameClock) и раскладка сторожа
## (perf_config._fw при sys_meter); окно WIN с — средние, 1 % худших, пик,
## подсистемы, состояния бойцов, аренда марша, шарды, A*, приказы.
## Запуск: <godot> --headless --path . res://qa_boss_wave/Probe.tscn -- seed=7
##   [mul=1.6] [wave=12] [buy_at=45] [gap=4] [launch_at=110] [sec=240] [prof=1]
##   [bg=1] [edge=1] [knob=имя:значение]
## wave — отрядов во второй волне (состав — шаблон «boss» по кругу; 12 —
## потолок площадки сбора партии), bg=0 — без фонового боя (чистая цена волны),
## edge=0 — без входа из-за кромки (рождение прямо на площадке).

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _WM := preload("res://scripts/goblin/WaveMarch.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const WIN := 5.0

var SEED := 7
var MUL := 2.0
var HMUL := 0.0
var WAVE := 12
var BUY_AT := 40.0
var GAP := 4.0
var LAUNCH_AT := 95.0
var SEC := 260.0
var PROF := 0
var BG := 1
var EDGE := 1
var AB := 0                     # 1 — чередование ручек sas_core+giant_cull по 90 физкадров (АББА)
var _ab_on := true
var _ab_n := 0
var _ab_acc: Dictionary = {}     # фаза → [[физ мкс, n, кадр мкс, n, squad_cmd, goblin_ai, ядро], [то же для ВЫКЛ]]

var main = null
var ga = null
var sm = null
var sc = null
var rng := RandomNumberGenerator.new()
var _clock = null
var _h_units: Array = []
var _g_sids: Array = []
var _w2_sids: Array = []
var _keep: Dictionary = {}
var _h_dest := Vector3.ZERO
var _g_dest := Vector3.ZERO
var _t := 0.0
var _phase := "фон"
var _rows: Array = []            # окна: [t, фаза, phys, p99, max, proc, procmax, tick, alive, mov, atk, idle, dorm, lease, gob]
var _heavy: Array = []           # тяжёлые кадры: [мс, t, фаза, раскладка]
var _ph_marks: Dictionary = {}   # фаза → [сумма phys мкс, n, сумма proc мкс, n, худший phys, худший proc]
var _fr_ph0 := 0
var _fr_pr0 := 0
var _sys_ph: Dictionary = {}     # фаза → {ведро → мкс}
var _prof_ph: Dictionary = {}
var _spawn_ph: Array = [0, 0]    # рождено бойцов за фазу покупки, кадров с рождением
var _done := false
var _prof_prev: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"seed": SEED = int(kv[1])
			"mul": MUL = maxf(float(kv[1]), 0.1)
			"ab": AB = int(kv[1])
			"hmul": HMUL = maxf(float(kv[1]), 0.1)
			"wave": WAVE = maxi(int(kv[1]), 1)
			"buy_at": BUY_AT = float(kv[1])
			"gap": GAP = float(kv[1])
			"launch_at": LAUNCH_AT = float(kv[1])
			"sec": SEC = float(kv[1])
			"prof": PROF = int(kv[1])
			"bg": BG = int(kv[1])
			"edge": EDGE = int(kv[1])
	if HMUL <= 0.0:
		HMUL = MUL * 1.7
	rng.seed = SEED * 7919 + 17
	call_deferred("_run")
	get_tree().create_timer(1800.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 1800 с стены")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn_unit(uid: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _h_squad(uid: String, at: Vector3, fwd: Vector3) -> void:
	var n: int = maxi(_UCfg.squad_size(uid), 1)
	var cols: int = 3 if uid == "catapult" else (6 if uid == "horseman" else 10)
	var gap: float = 2.4 if uid == "catapult" else (1.1 if uid == "horseman" else 0.7)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var sid: int = GameManager.new_squad(P, uid)
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - fwd * (float(i / cols) * gap)
		var u := _spawn_unit(uid, P, p)
		GameManager.add_to_squad(sid, u)
		_h_units.append(u)

func _g_squad(uid: String, n: int, base: Vector3, course: Vector3) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	if scene == null:
		return 0
	var sid: int = GameManager.new_squad(G, uid)
	for k in range(n):
		main._horde_one(scene, sid, k, n, base)
	ga._set_horde_formation(sid, base, n, course)
	_g_sids.append(sid)
	_keep[sid] = true
	return sid

func _kill_strangers() -> int:
	var n := 0
	for raw in get_tree().get_nodes_in_group("all_units"):
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.faction == P or _keep.has(u.squad_id):
			continue
		u.take_damage(1e12)
		n += 1
	return n

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	await pframes(30)
	GameManager.truce_override = 0
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "raid_manager", "lair_director", "goblin_reserve", "enemy_guard"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd) and nd is Node:
			(nd as Node).process_mode = Node.PROCESS_MODE_DISABLED
	ga = main.goblin_ai
	sm = main.selection_manager
	sc = sm.squad_commander()
	ga._reserve_done = true
	ga._plan = {}
	ga._ready_q.clear()
	var killed: int = _kill_strangers()
	await pframes(6)
	ga.guards.clear()
	GameManager.pop_limit_enabled = false
	# ── ФОН: люди на западном берегу, первая волна орды — на восточном ──────
	var h_origin := Vector3(-58.0, 0.0, -24.0)
	var g_origin := Vector3(60.0, 0.0, 26.0)
	_h_dest = Vector3(78.0, 0.0, 16.0)
	_g_dest = Vector3(-78.0, 0.0, -24.0)
	var sq_k: float = sqrt(MUL)
	var sq_h: float = sqrt(HMUL)
	# Часы партии — за час: потолок орды «после часа» (иначе покупка упирается в 1800)
	main._match_clock = 3700.0
	main._clear_area_of_resources(Vector3(-78.0, 0.0, -24.0), 62.0 * sq_h)
	main._clear_area_of_resources(Vector3(0.0, 0.0, 0.0), 50.0)
	main._clear_area_of_resources(Vector3(92.0, 0.0, 24.0), 72.0 * sq_k)
	await pframes(4)
	var h_plan: Array = [["spearman", 5], ["warrior", 4], ["swordsman", 3], ["horseman", 2], ["archer", 4], ["catapult", 2]]
	var g_plan: Array = [["goblin_spearman", 6, 4, 16.0, 16.0], ["goblin_rider", 6, 6, 11.0, 12.0], ["big_goblin", 5, 5, 9.0, 12.0]]
	var per_row: int = int(round(7.0 * sq_h))
	var list: Array = []
	for e in h_plan:
		for _i in range(maxi(int(round(float(e[1]) * HMUL)), 1)):
			list.append(String(e[0]))
	var h_fwd := Vector3(1.0, 0.0, 0.0)
	var h_side := Vector3(0.0, 0.0, 1.0)
	var i := 0
	while i < list.size():
		var row_n: int = mini(per_row, list.size() - i)
		for j in range(row_n):
			_h_squad(String(list[i + j]), h_origin - h_fwd * (float(i / per_row) * 8.0) + h_side * ((float(j) - float(row_n - 1) * 0.5) * 9.0), h_fwd)
		i += row_n
	if BG == 1:
		var g_fwd := Vector3(-1.0, 0.0, 0.0)
		var depth := 0.0
		for e in g_plan:
			var k: int = maxi(int(round(float(e[1]) * MUL)), 1)
			var pr: int = maxi(int(round(float(e[2]) * sq_k)), 1)
			var q := 0
			while q < k:
				var rn: int = mini(pr, k - q)
				for j in range(rn):
					var at: Vector3 = GameManager.land_target(g_origin - g_fwd * depth + Vector3(0.0, 0.0, 1.0) * ((float(j) - float(rn - 1) * 0.5) * float(e[3])))
					_g_squad(String(e[0]), int(_GobCfg.SQUAD_SIZE.get(String(e[0]), 20)), at, g_fwd)
				q += rn
				depth += float(e[4])
	await pframes(30)
	print("  сцена: seed=%d mul=%.1f hmul=%.1f; люди %d; орда фона %d (отрядов %d); чужих убрано %d; вторая волна %d отрядов, покупка с %.0f с, выход на %.0f с; вход из-за кромки %d" % [
		SEED, MUL, HMUL, _alive(P), _alive(G), _g_sids.size(), killed, WAVE, BUY_AT, LAUNCH_AT, EDGE])
	# ── ИЗМЕРИТЕЛИ ─────────────────────────────────────────────────────────
	_Opt.tick_meter = true; _Opt.tick_reset()
	_Opt.sys_meter = true; _Opt.sys_reset()
	_Opt.cmd_meter = true; _Opt.cmd_reset()
	if PROF == 1:
		_Opt.profile_physics = true
		_Opt.prof_reset()
	_Opt._fw.clear()
	_clock = load("res://qa_mass_am/FrameClock.gd").make(get_tree().root)
	_clock.on = true
	# ── ПРИКАЗЫ ФОНА ───────────────────────────────────────────────────────
	var men: Array = []
	for u in _h_units:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			men.append(u)
	sm.select_units(men)
	await pframes(2)
	sm.order_at_world(_h_dest, true)
	if BG == 1:
		_launch(_g_sids.duplicate(), "big_a", "фон")
	sm.select_units([])
	Engine.max_physics_steps_per_frame = 2
	await _loop()
	_finish()

## Волна штатным путём вожака; цель — точка за спиной людей (как qa_mass_am)
func _launch(sids: Array, tpl: String, nm: String) -> void:
	var n0: int = ga.waves.size()
	var ws: bool = _Opt.wave_stages
	_Opt.wave_stages = false
	var t0: int = Time.get_ticks_usec()
	ga._launch(tpl, sids)
	_Opt.wave_stages = ws
	if ga.waves.size() <= n0:
		print("  волна «%s» не вышла" % nm)
		return
	var w: Dictionary = ga.waves[ga.waves.size() - 1]
	ga._oq.clear()
	w["name"] = "boss_wave_probe"
	w["pos"] = GameManager.land_target(_g_dest)
	w["node"] = null
	if String(w["tactic"]) == "raid":
		w["tactic"] = "front"
	ga._assign_points(w)
	if ws:
		_WM.build_legs(ga, w)
		w["leg"] = -1
		w["legs_done"] = false
	var staged: bool = w.has("legs") and not (w["legs"] as Array).is_empty()
	if not staged:
		for sid in (w["sids"] as Array):
			var pts: Dictionary = w["pts"]
			if pts.has(sid):
				ga._order_move(int(sid), pts[sid]["stage"], false)
	print("  ВОЛНА «%s» t=%.1f: отрядов %d, бойцов %d, тактика %s, привалов %d; вызов _launch+привалы %.1f мс" % [
		nm, _t, (w["sids"] as Array).size(), int(w["men0"]), String(w["tactic"]), (w.get("legs", []) as Array).size(),
		float(Time.get_ticks_usec() - t0) / 1000.0])

func _alive(fac: int) -> int:
	var n := 0
	for raw in GameManager._live_units:
		if raw != null and is_instance_valid(raw) and (raw as Unit).faction == fac and not (raw as Unit).is_dead():
			n += 1
	return n

## Один отряд второй волны — тем же путём, что GoblinAI._production_tick
func _buy(idx: int) -> void:
	var tpl: Array = _Spawn.WAVE_TEMPLATES["boss"]
	var want: String = String(tpl[idx % tpl.size()])
	if want == "pig_boss" and (idx >= tpl.size() or not GameManager.pig_boss_may_spawn()):
		want = "goblin_spearman"
	var slots: Array = _Spawn.MUSTER_SLOTS
	var o: Vector2 = slots[idx % slots.size()]
	var lap: int = idx / slots.size()
	var base: Vector3 = GameManager.land_target(Vector3(ga.village.x + o.x + 9.0 * float(lap), 0.0, ga.village.z + o.y + 8.0 * float(lap)))
	var n: int = int(_GobCfg.SQUAD_SIZE.get(want, 50))
	var t0: int = Time.get_ticks_usec()
	var sid: int = int(main.call("spawn_boss_squad", base)) if want == "pig_boss" \
		else int(main.call("spawn_goblin_squad", want, n, base, true, 100000))
	if sid <= 0:
		print("  покупка %s не удалась (потолок орды?)" % want)
		return
	_keep[sid] = true
	_w2_sids.append(sid)
	ga._set_horde_formation(sid, base, n, Vector3.FORWARD)
	ga._sleep_squad(sid)
	print("  ПОКУПКА t=%.1f: %s sid=%d (%d голов), вызов %.1f мс, очередь рождения %d" % [_t, want, sid, n,
		float(Time.get_ticks_usec() - t0) / 1000.0, int(main.horde_spawn_pending())])

func _loop() -> void:
	var bought := 0
	var next_buy: float = BUY_AT
	var launched := false
	var w_t0 := 0.0
	var purge := 0.0
	var live_prev: int = GameManager._live_units.size()
	while _t < SEC:
		await get_tree().physics_frame
		_t += 1.0 / 60.0
		_frame_mark()
		var ln: int = GameManager._live_units.size()
		if _phase == "покупка" and ln > live_prev:
			_spawn_ph[0] += ln - live_prev
			_spawn_ph[1] += 1
		live_prev = ln
		if bought < WAVE and _t >= next_buy:
			if bought == 0:
				_set_phase("покупка")
				_Opt.horde_edge_entry = EDGE == 1
			_buy(bought)
			bought += 1
			next_buy = _t + GAP
		if not launched and _t >= LAUNCH_AT and bought >= WAVE and int(main.horde_spawn_pending()) == 0:
			launched = true
			_window(w_t0); w_t0 = _t
			_set_phase("выход")
			_launch(_w2_sids.duplicate(), "boss", "вожака")
		if launched and _phase == "выход" and _t >= LAUNCH_AT + 12.0:
			_set_phase("марш")
		if _phase == "марш" and _w2_fighting() >= 60:
			_window(w_t0); w_t0 = _t
			_set_phase("замес")
		purge += 1.0 / 60.0
		if purge >= 1.0:
			purge = 0.0
			_kill_strangers()
			ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
			for w in ga.waves:
				(w as Dictionary)["calm"] = 0.0
		if _t - w_t0 >= WIN - 0.001:
			_window(w_t0)
			w_t0 = _t

func _w2_fighting() -> int:
	var n := 0
	for sid in _w2_sids:
		var sq: Variant = GameManager.squads.get(int(sid))
		if sq == null:
			continue
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).state == Unit.State.ATTACKING:
				n += 1
	return n

func _set_phase(p: String) -> void:
	_fold_meters()
	_phase = p
	print("  ── ФАЗА «%s» с t=%.1f ──" % [p, _t])

## Копилки sys_meter / profile_physics — в фазу (и сброс)
func _fold_meters() -> void:
	_prof_prev = {}
	var d: Dictionary = _sys_ph.get(_phase, {})
	for row in _Opt.sys_report():
		d[String(row[0])] = int(d.get(String(row[0]), 0)) + int(row[1])
	_sys_ph[_phase] = d
	_Opt.sys_reset()
	if PROF == 1:
		var pd: Dictionary = _prof_ph.get(_phase, {})
		for row in _Opt.prof_report():
			var r: Array = pd.get(String(row[0]), [0, 0])
			r[0] = int(r[0]) + int(row[1])
			r[1] = int(r[1]) + int(row[2])
			pd[String(row[0])] = r
		_prof_ph[_phase] = pd
		_Opt.prof_reset()

## Раз в физкадр: новые кадры часов → копилка фазы и список тяжёлых кадров
func _ab_step(us_ph: int, n_ph: int, us_pr: int, n_pr: int) -> void:
	var acc: Array = _ab_acc.get(_phase, [[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]])
	var r: Array = acc[0 if _ab_on else 1]
	r[0] = int(r[0]) + us_ph
	r[1] = int(r[1]) + n_ph
	r[2] = int(r[2]) + us_pr
	r[3] = int(r[3]) + n_pr
	var fw: Dictionary = _Opt._fw
	r[4] = int(r[4]) + int(fw.get('squad_cmd', 0))
	r[5] = int(r[5]) + int(fw.get('goblin_ai', 0))
	r[6] = int(r[6]) + int(fw.get('тик:ядро(шаг,разведение,снос)', 0))
	var ga_us: int = int(fw.get('goblin_ai', 0))
	if ga_us > 8000:
		r[7] = int(r[7]) + 1
		r[8] = int(r[8]) + ga_us
	var sc_us: int = int(fw.get('squad_cmd', 0))
	if sc_us > 8000:
		r[9] = int(r[9]) + 1
		r[10] = int(r[10]) + sc_us
	_ab_acc[_phase] = acc
	_ab_n += 1
	# АББА: порядок фаз в паре переворачивается
	var slot: int = (_ab_n / 97) % 4
	var want: bool = slot == 0 or slot == 3
	if want != _ab_on:
		_ab_on = want
		_Opt.sas_core = want
		_Opt.giant_cull = want

func _frame_mark() -> void:
	var ph: PackedInt32Array = _clock.phys_us
	var pr: PackedInt32Array = _clock.proc_us
	var m: Array = _ph_marks.get(_phase, [0, 0, 0, 0, 0, 0])
	var us_ph := 0
	var ab_ph := 0
	var ab_nph := 0
	while _fr_ph0 < ph.size():
		us_ph = ph[_fr_ph0]
		ab_ph += us_ph
		ab_nph += 1
		m[0] = int(m[0]) + us_ph
		m[1] = int(m[1]) + 1
		m[4] = maxi(int(m[4]), us_ph)
		_fr_ph0 += 1
	var us_pr := 0
	var ab_pr := 0
	var ab_npr := 0
	while _fr_pr0 < pr.size():
		us_pr = pr[_fr_pr0]
		ab_pr += us_pr
		ab_npr += 1
		m[2] = int(m[2]) + us_pr
		m[3] = int(m[3]) + 1
		m[5] = maxi(int(m[5]), us_pr)
		_fr_pr0 += 1
	_ph_marks[_phase] = m
	if AB == 1:
		_ab_step(ab_ph, ab_nph, ab_pr, ab_npr)
	var tot: int = us_ph + us_pr
	if tot >= 30000:
		var fw: Dictionary = _Opt._fw
		var keys: Array = fw.keys()
		keys.sort_custom(func(a, b): return int(fw[a]) > int(fw[b]))
		var s := ""
		for k in range(mini(7, keys.size())):
			s += " %s %.1f;" % [String(keys[k]), float(fw[keys[k]]) / 1000.0]
		if PROF == 1:
			var pd: Dictionary = {}
			for pk in _Opt._prof_usec:
				var dv: int = int(_Opt._prof_usec[pk]) - int(_prof_prev.get(pk, 0))
				if dv > 300:
					pd[pk] = dv
			var pkeys: Array = pd.keys()
			pkeys.sort_custom(func(a, b): return int(pd[a]) > int(pd[b]))
			s += " | ВЕТКИ:"
			for k in range(mini(8, pkeys.size())):
				s += " %s %.1f;" % [String(pkeys[k]), float(pd[pkeys[k]]) / 1000.0]
		_heavy.append([float(tot) / 1000.0, _t, _phase, "физ %.1f + кадр %.1f:%s" % [float(us_ph) / 1000.0, float(us_pr) / 1000.0, s]])
		if _heavy.size() > 400:
			_heavy.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
			_heavy.resize(200)
	_Opt._fw.clear()
	if PROF == 1:
		_prof_prev = _Opt._prof_usec.duplicate()

func _window(w_t0: float) -> void:
	var ph: PackedInt32Array = _clock.phys_us
	var n_f: int = int(round((_t - w_t0) * 60.0))
	if n_f < 30:
		return
	var seg: Array = Array(ph.slice(maxi(ph.size() - n_f, 0)))
	seg.sort()
	var sum := 0.0
	for v in seg:
		sum += float(v)
	var avg: float = sum / float(maxi(seg.size(), 1)) / 1000.0
	var p99: float = float(seg[mini(seg.size() - 1, int(float(seg.size()) * 0.99))]) / 1000.0
	var mx: float = float(seg[seg.size() - 1]) / 1000.0
	var fw: Array = _clock.take_window()
	var st := [0, 0, 0, 0, 0, 0, 0]    # alive, moving, attacking, idle, dormant, аренда, гоблинов
	for raw in GameManager._live_units:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u.is_dead():
			continue
		st[0] += 1
		if u.faction == G: st[6] += 1
		if u.dormant:
			st[4] += 1
			continue
		if u.state == Unit.State.MOVING: st[1] += 1
		elif u.state == Unit.State.ATTACKING: st[2] += 1
		elif u.state == Unit.State.IDLE: st[3] += 1
		if u._auto_pilot: st[5] += 1
	var tick: float = _Opt.tick_ms()
	_Opt.tick_reset()
	var shards: int = _Opt.shards_for(GameManager.active_units())
	_rows.append([_t, _phase, avg, p99, mx, fw[1], tick, st[0], st[1], st[2], st[3], st[4], st[5], st[6]])
	print("  ОКНО t=%3.0f [%s]: физкадр %.2f (1%% %.1f, макс %.1f) + кадр %.2f мс → FPS_cpu %.0f | тик армии %.2f | живых %d (гоблинов %d): идут %d, бьются %d, стоят %d, спят %d, под автопилотом %d | шардов %d | приказов %.0f/с, A* %.0f/с, очередь вожака %d, рождение ждёт %d" % [
		_t, _phase, avg, p99, mx, fw[1], 1000.0 / maxf(avg + float(fw[1]), 0.01), tick, st[0], st[6], st[1], st[2], st[3], st[4], st[5], shards,
		float(_Opt.cmd_total) / maxf(_t - w_t0, 0.5), float(_Opt.nav_calls) / maxf(_t - w_t0, 0.5), ga._oq.size(), int(main.horde_spawn_pending())])
	_Opt.cmd_reset()
	_Opt.nav_calls = 0

func _top(d: Dictionary, frames: int, top: int) -> String:
	var keys: Array = d.keys()
	keys.sort_custom(func(a, b): return int(d[a]) > int(d[b]))
	var s := ""
	for k in range(mini(top, keys.size())):
		s += " %s %.2f;" % [String(keys[k]), float(d[keys[k]]) / 1000.0 / float(maxi(frames, 1))]
	return s

func _ab_report() -> void:
	print('  A/B ЧЕРЕДОВАНИЕМ (sas_core + giant_cull, окна по 97 физкадров, АББА): мс на физкадр')
	for phn in _ab_acc:
		var acc: Array = _ab_acc[phn]
		var on: Array = acc[0]
		var off: Array = acc[1]
		if int(on[1]) < 200 or int(off[1]) < 200:
			continue
		var f_on: float = float(on[0]) / float(on[1]) / 1000.0
		var f_off: float = float(off[0]) / float(off[1]) / 1000.0
		var p_on: float = float(on[2]) / float(maxi(int(on[1]), 1)) / 1000.0
		var p_off: float = float(off[2]) / float(maxi(int(off[1]), 1)) / 1000.0
		print('    %-8s ВЫКЛ: физ %.2f + кадр %.2f (squad_cmd %.2f, goblin_ai %.2f, ядро %.2f; n=%d) | ВКЛ: физ %.2f + кадр %.2f (squad_cmd %.2f, goblin_ai %.2f, ядро %.2f; n=%d) | выигрыш %.2f мс' % [
			String(phn), f_off, p_off, float(off[4]) / float(off[1]) / 1000.0, float(off[5]) / float(off[1]) / 1000.0, float(off[6]) / float(off[1]) / 1000.0, int(off[1]),
			f_on, p_on, float(on[4]) / float(on[1]) / 1000.0, float(on[5]) / float(on[1]) / 1000.0, float(on[6]) / float(on[1]) / 1000.0, int(on[1]),
			(f_off + p_off) - (f_on + p_on)])
		print('             пики: goblin_ai > 8 мс — ВЫКЛ %d кадров (в среднем %.1f мс), ВКЛ %d (%.1f мс); squad_cmd > 8 мс — ВЫКЛ %d (%.1f мс), ВКЛ %d (%.1f мс)' % [
			int(off[7]), float(off[8]) / float(maxi(int(off[7]), 1)) / 1000.0, int(on[7]), float(on[8]) / float(maxi(int(on[7]), 1)) / 1000.0,
			int(off[9]), float(off[10]) / float(maxi(int(off[9]), 1)) / 1000.0, int(on[9]), float(on[10]) / float(maxi(int(on[9]), 1)) / 1000.0])

func _finish() -> void:
	if AB == 1:
		_ab_report()
	if _done:
		return
	_done = true
	_fold_meters()
	print("\n═════ СВОДКА qa_boss_wave/Probe seed=%d mul=%.1f wave=%d bg=%d edge=%d ═════" % [SEED, MUL, WAVE, BG, EDGE])
	for p in ["фон", "покупка", "выход", "марш", "замес"]:
		var mv: Variant = _ph_marks.get(p)
		if mv == null:
			continue
		var m: Array = mv
		var nf: int = maxi(int(m[1]), 1)
		var a_ph: float = float(m[0]) / float(nf) / 1000.0
		var a_pr: float = float(m[2]) / float(maxi(int(m[3]), 1)) / 1000.0
		print("  ФАЗА %-8s: физкадров %5d, физкадр %.2f мс (худший %.1f) + кадр %.2f мс (худший %.1f) → FPS_cpu %.0f" % [
			p, int(m[1]), a_ph, float(m[4]) / 1000.0, a_pr, float(m[5]) / 1000.0, 1000.0 / maxf(a_ph + a_pr, 0.01)])
		print("      подсистемы, мс/физкадр:%s" % _top(_sys_ph.get(p, {}), nf, 16))
		if PROF == 1 and _prof_ph.has(p):
			var pd: Dictionary = _prof_ph[p]
			var flat: Dictionary = {}
			var calls := ""
			for k in pd:
				flat[k] = int((pd[k] as Array)[0])
			print("      профиль тика (завышен), мс/физкадр:%s" % _top(flat, nf, 22))
			var ck: Array = pd.keys()
			ck.sort_custom(func(a, b): return int((pd[a] as Array)[1]) > int((pd[b] as Array)[1]))
			for k in ck:
				if String(k).begins_with("mv_") or String(k).begins_with("apw"):
					calls += " %s %.1f;" % [String(k), float((pd[k] as Array)[1]) / float(nf)]
			print("      аренда марша, событий/физкадр:%s" % calls)
	if _spawn_ph[1] > 0:
		print("  РОЖДЕНИЕ: %d бойцов за %d кадров (в среднем %.1f за кадр с рождением)" % [int(_spawn_ph[0]), int(_spawn_ph[1]), float(_spawn_ph[0]) / float(_spawn_ph[1])])
	_heavy.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	var by_ph: Dictionary = {}
	for h in _heavy:
		by_ph[String(h[2])] = int(by_ph.get(String(h[2]), 0)) + 1
	print("  ТЯЖЁЛЫЕ КАДРЫ (физ + кадр ≥ 30 мс) по фазам: %s" % str(by_ph))
	var shown: Dictionary = {}
	for h in _heavy:
		var k: String = String(h[2])
		if int(shown.get(k, 0)) >= 6:
			continue
		shown[k] = int(shown.get(k, 0)) + 1
		print("    %.1f мс t=%.1f [%s] %s" % [float(h[0]), float(h[1]), k, String(h[3])])
	print("ИТОГ seed=%d" % SEED)
	get_tree().quit()
