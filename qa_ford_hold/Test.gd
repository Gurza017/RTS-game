extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_ford_hold — ЯКОРЬ И КРЫЛЬЯ ВОЛНЫ У БРОДА (ТЗ 05.11.2026, п. 7)
## ═══════════════════════════════════════════════════════════════════════════
## Сцена: брод Main.ford_point(), три отряда копейщиков игрока на ЧУЖОМ берегу
## у выхода брода, волна орды (копейщики, туша, конница) на своём берегу; волна
## уходит штурмом брода (ford_assault) через штаб (ArmyHQ) и FordHold.
##   A ЯКОРЬ   — часть отрядов (≥ 1, не все) назначена якорем, якорь стоит у
##               своей позиции (не дальше поводка + 4 м) не меньше A_HOLD_SEC
##               из окна боя; якорь — копейщики.
##   B КРЫЛЬЯ  — крылья ударили, и заход — с фланга: угол между «от центра
##               чужого фронта к крылу» и лобовым направлением ≥ 45° у
##               большинства, ≥ 60° хотя бы у одного; крылья по обе стороны.
##   C ПРИКАЗЫ — за кадр вожак раздаёт не больше ORDER_BUDGET бойцов; отряд
##               волны получает приказ не чаще раза в C_MIN_GAP_SEC в среднем.
##   D ОТБОЙ   — чужих выбили: крылья возвращаются к якорю (задача ford_rejoin,
##               центр ближе D_NEAR_M к якорю).
##   F ОБОРОНА — чужой отряд идёт на якорь: якорь в бою, но центр не дальше
##               поводка + 8 м от позиции.
##   E0 ручка ford_hold=false — штаб шлёт всех по-старому (якоря нет).
## Запуск: godot --headless --path . res://qa_ford_hold/Test.tscn [-- only=abcde]

const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _FH := preload("res://scripts/goblin/FordHold.gd")
const G := Constants.FACTION_GOBLIN
const P := Constants.FACTION_PLAYER

const FIGHT_SEC := 90.0          # окно боя, игровых с
const A_HOLD_SEC := 40.0
const C_MIN_GAP_SEC := 4.0
const D_NEAR_M := 40.0
const D_WAIT_SEC := 60.0

var main = null
var ga = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only: String = "abcde"
var _done := false
## Замер раздачи по кадрам отрисовки (вожак раздаёт в _process)
var _meter_on := false
var _oi_last := 0
var _oi_max := 0

func _ready() -> void:
	# Стенд стережёт ПРЕЖНИЙ штаб орды; простой штаб (ТЗ 21.11.2026) — qa_horde_simple
	preload("res://scripts/perf_config.gd").horde_hq_simple = false
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		_finish())

func _process(_d: float) -> void:
	if not _meter_on or ga == null:
		return
	var oi: int = int(ga.orders_issued)
	_oi_max = maxi(_oi_max, oi - _oi_last)
	_oi_last = oi

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	print("\n═════ ИТОГ qa_ford_hold: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _alive(sid: int) -> Array:
	var o: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return o
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			o.append(m)
	return o

func _kill(sid: int) -> void:
	for m in _alive(sid):
		(m as Unit).take_damage(1e12)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.x != INF else Vector3.INF

func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Чужие стенду (дикие, охрана, пни) у брода — вон: иначе бьют волну и сбивают замер
func _purge_wild(keep: Dictionary, around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead() or u.faction == P:
			continue
		if keep.has(u.squad_id):
			continue
		if _d2(u.global_position, around) < r:
			u.take_damage(1e12)

func _player_squad(at: Vector3) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get("spearman")
	var sid: int = GameManager.new_squad(P, "spearman")
	for i in range(30):
		var p: Vector3 = at + Vector3(float(i / 10) * 0.6 - 0.6, 0.0, float(i % 10) * 0.6 - 2.7)
		var u: Unit = scene.instantiate()
		u.faction = P
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd", "raid_manager", "lair_director"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	ga = main.goblin_ai
	ga._reserve_done = true
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for n2 in get_tree().get_nodes_in_group("all_units"):
		var wu := n2 as Unit
		if wu != null and wu.faction != P and not wu.is_dead():
			wu.take_damage(1e12)
	await pframes(4)
	ga.guards.clear()
	if "a" in _only or "b" in _only or "c" in _only or "d" in _only:
		await _block_main()
	if "e" in _only:
		await _block_e()
	_finish()

## Волна у брода: s — знак своего берега (деревня орды); игрок — на чужом
func _setup(fp: Vector3, s: float) -> Dictionary:
	ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
	ga._plan = {}
	ga._ready_q.clear()
	# Чужой фронт — на пятаке за бродом (брод занят: у его середины > FORD_TAKEN_FOES
	# не обязательно — сценарий ставит стенд), стойка «Защита» — стоит, не бежит навстречу
	var far_c := Vector3(fp.x - s * 42.0, 0.0, fp.z)
	var home_c := Vector3(fp.x + s * 62.0, 0.0, fp.z)
	main._clear_area_of_resources(far_c, 40.0)
	main._clear_area_of_resources(home_c, 50.0)
	var foes: Array = []
	for k in range(3):
		var at: Vector3 = GameManager.land_target(far_c + Vector3(0.0, 0.0, (float(k) - 1.0) * 10.0))
		var fs: int = _player_squad(at)
		for m in _alive(fs):
			(m as Unit).set_stance("defense")
		foes.append(fs)
	var kinds: Array = ["goblin_spearman", "goblin_spearman", "goblin_spearman", "big_goblin",
		"goblin_rider", "goblin_rider"]
	var counts: Array = [40, 40, 40, 4, 20, 20]
	var sids: Array = []
	for i in range(kinds.size()):
		var base: Vector3 = GameManager.land_target(home_c + Vector3(float(i % 2) * 14.0, 0.0, (float(i / 2) - 1.0) * 18.0))
		var sid: int = int(main.spawn_goblin_squad(kinds[i], int(counts[i]), base, false, 0, false))
		if sid > 0:
			ga._set_horde_formation(sid, base, int(counts[i]), Vector3(-s, 0.0, 0.0))
			sids.append(sid)
	await pframes(60)
	var n0: int = ga.waves.size()
	var ws: bool = _Opt.wave_stages
	_Opt.wave_stages = false
	ga._launch("big_a", sids)
	_Opt.wave_stages = ws
	if ga.waves.size() <= n0:
		return {}
	var w: Dictionary = ga.waves[ga.waves.size() - 1]
	w["name"] = "ford_assault"
	w["pos"] = fp
	w["node"] = null
	w["tactic"] = "front"
	ga._assign_points(w)
	ga._oq.clear()
	ga._deploy(w)
	# Брод держать «вечно»: отбой волны по WAVE_FORD_HOLD_SEC увёл бы её домой до блока D
	w["hold_t"] = ga.clock + 1.0e4
	w["foes"] = foes
	print("  волна %d: отрядов %d %s; игрок: %s; брод %s, свой берег %+.0f" % [int(w["id"]), sids.size(),
		str(sids.map(func(x): return ga._type(int(x)))), str(foes), str(fp), s])
	return w

func _block_main() -> void:
	print("\n═════ A-D. ВОЛНА НА ЗАНЯТЫЙ БРОД ═════")
	var fp: Vector3 = main.ford_point()
	var s: float = signf(ga.village.x - fp.x)
	if s == 0.0:
		s = 1.0
	var w: Dictionary = await _setup(fp, s)
	if w.is_empty():
		verdict("A0 волна вышла", false)
		return
	var keep: Dictionary = {}
	for sid in (w["sids"] as Array):
		keep[int(sid)] = true
	var fh: Dictionary = w.get("fh", {})
	var anchors: Dictionary = fh.get("anchors", {})
	var a_types: Array = []
	for a in anchors:
		a_types.append(ga._type(int(a)))
	print("  якорь %s (%s), позиции %s" % [str(anchors.keys()), str(a_types), str(anchors.values())])
	verdict("A1 часть отрядов — якорь (%d из %d), не все" % [anchors.size(), (w["sids"] as Array).size()],
		anchors.size() >= 1 and anchors.size() < (w["sids"] as Array).size())
	var spear_ok: bool = not a_types.is_empty()
	for t in a_types:
		spear_ok = spear_ok and String(t) == "goblin_spearman"
	verdict("A2 якорь — копейщики (%s)" % str(a_types), spear_ok)
	var bank_ok := true
	for a2 in anchors:
		var pt: Vector3 = anchors[a2]
		bank_ok = bank_ok and signf(pt.x - fp.x) == s and absf(pt.x - fp.x) > 12.0
	verdict("A3 позиции якоря — на своём берегу у выхода брода", bank_ok and not anchors.is_empty())
	# ── Окно боя ──
	ga.set_process(true)
	Engine.time_scale = 2.0
	var on0: Dictionary = {}
	for sid0 in (w["sids"] as Array):
		on0[int(sid0)] = int(ga.squad_orders_n.get(int(sid0), 0))
	_oi_last = int(ga.orders_issued)
	_oi_max = 0
	_meter_on = true
	var t0: float = ga.clock
	var held: float = 0.0
	var last_c: float = ga.clock
	var worst_d: float = 0.0
	var g := 0
	while ga.clock - t0 < FIGHT_SEC and ga.waves.has(w) and g < 60 * 600:
		await pframes(15)
		g += 15
		_purge_wild(keep, fp, 140.0)
		ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
		var dt: float = ga.clock - last_c
		last_c = ga.clock
		var all_in := not anchors.is_empty()
		for a3 in anchors:
			if _alive(int(a3)).is_empty():
				continue
			var c: Vector3 = _centre(int(a3))
			var dd: float = _d2(c, anchors[a3]) if c.x != INF else 1.0e9
			if ga.clock - t0 > 20.0:
				worst_d = maxf(worst_d, dd)
			if dd > _Spawn.FORD_ANCHOR_LEASH_M + 4.0:
				all_in = false
		if all_in:
			held += dt
	_meter_on = false
	var span: float = ga.clock - t0
	print("  окно %.0f с игры: якорь у позиции %.0f с, худший отрыв после 20 с %.1f м; ответов якоря %d, возвратов по поводку %d" % [
		span, held, worst_d, _FH.anchor_answers, _FH.anchor_backs])
	verdict("A4 якорь держит позицию ≥ %.0f с из %.0f (%.0f с)" % [A_HOLD_SEC, span, held], held >= A_HOLD_SEC)
	# ── B. Крылья ──
	var st: Dictionary = fh.get("st", {})
	var angs: Array = []
	var sides: Dictionary = {}
	for k in st:
		var e: Dictionary = st[k]
		if anchors.has(k):
			continue
		if e.has("ang"):
			angs.append(float(e["ang"]))
			print("    крыло %d (%s): угол %.0f°, повод %s, у %s, точка захода %s, фронт %s" % [int(k), ga._type(int(k)),
				float(e["ang"]), String(e.get("why", "")), str(e.get("at", Vector3.INF)), str(e.get("pt", Vector3.INF)), str(fh.get("fc"))])
		var sv: Variant = (fh.get("side", {}) as Dictionary).get(k)
		if sv != null:
			sides[int(sv)] = true
	var wide := 0
	var best := 0.0
	for a4 in angs:
		if float(a4) >= 45.0:
			wide += 1
		best = maxf(best, float(a4))
	print("  крылья: ударов %d, углы захода %s, стороны %s" % [_FH.wing_strikes, str(angs.map(func(x): return snappedf(float(x), 1.0))), str(sides.keys())])
	verdict("B1 крылья ударили (%d)" % angs.size(), angs.size() >= 2)
	verdict("B2 заход с фланга: ≥ 45° у большинства (%d из %d), лучший %.0f° ≥ 60°" % [wide, angs.size(), best],
		angs.size() > 0 and wide * 2 >= angs.size() and best >= 60.0)
	verdict("B3 крылья по обе стороны чужого фронта", sides.has(1) and sides.has(-1))
	# ── C. Частота приказов ──
	var worst_n := 0
	var worst_sid := 0
	for sid1 in on0:
		var dn: int = int(ga.squad_orders_n.get(int(sid1), 0)) - int(on0[sid1])
		if dn > worst_n:
			worst_n = dn
			worst_sid = int(sid1)
	var cap: int = int(ceil(span / C_MIN_GAP_SEC))
	print("  приказы: больше всех у отряда %d (%s) — %d за %.0f с; за кадр раздано до %d бойцов (бюджет %d)" % [
		worst_sid, ga._type(worst_sid), worst_n, span, _oi_max, ga.ORDER_BUDGET])
	verdict("C1 за кадр — не больше бюджета (%d ≤ %d)" % [_oi_max, ga.ORDER_BUDGET], _oi_max <= ga.ORDER_BUDGET)
	verdict("C2 отряд волны — не чаще раза в %.0f с (%d ≤ %d)" % [C_MIN_GAP_SEC, worst_n, cap], worst_n <= cap)
	# ── D. Отбой: чужих выбили — крылья к якорю ──
	for f in (w.get("foes", []) as Array):
		_kill(int(f))
	await pframes(4)
	var t1: float = ga.clock
	var ok_d := false
	var why := ""
	g = 0
	while ga.clock - t1 < D_WAIT_SEC and ga.waves.has(w) and g < 60 * 400:
		await pframes(30)
		g += 30
		_purge_wild(keep, fp, 140.0)
		var hq: Dictionary = w.get("hq", {})
		var tasks: Dictionary = hq.get("tasks", {})
		var ac := Vector3.ZERO
		var na := 0
		for a5 in anchors:
			ac += (anchors[a5] as Vector3)
			na += 1
		if na == 0:
			break
		ac /= float(na)
		var all_ok := true
		var nw := 0
		var far_m := 0.0
		for sid2 in (w["sids"] as Array):
			if anchors.has(int(sid2)) or _alive(int(sid2)).is_empty():
				continue
			nw += 1
			var tv: Variant = tasks.get(int(sid2))
			var tt: String = String((tv as Dictionary)["t"]) if tv != null else ""
			var c2: Vector3 = _centre(int(sid2))
			var dd2: float = _d2(c2, ac) if c2.x != INF else 1.0e9
			far_m = maxf(far_m, dd2)
			if tt != _FH.T_REJOIN or dd2 > D_NEAR_M:
				all_ok = false
		why = "крыльев %d, дальний %.0f м от якоря, через %.0f с" % [nw, far_m, ga.clock - t1]
		if all_ok and nw > 0:
			ok_d = true
			break
	verdict("D1 чужих нет — крылья вернулись к якорю (%s)" % why, ok_d)
	# ── F. Якорь обороняется: чужой отряд идёт на якорь — ответ, но не дальше поводка ──
	var a_sid: int = 0
	for a6 in anchors:
		if not _alive(int(a6)).is_empty():
			a_sid = int(a6)
			break
	if a_sid > 0:
		var apt: Vector3 = anchors[a_sid]
		var raid_at: Vector3 = GameManager.land_target(apt + Vector3(s * 16.0, 0.0, 0.0))
		main._clear_area_of_resources(raid_at, 12.0)
		var rs: int = _player_squad(raid_at)
		w["foes"] = [rs]
		var ans0: int = _FH.anchor_answers
		GameManager.squad_attack_squad(rs, a_sid, true)
		var t2: float = ga.clock
		var worst_f: float = 0.0
		var fought := false
		g = 0
		while ga.clock - t2 < 40.0 and ga.waves.has(w) and g < 60 * 300:
			await pframes(15)
			g += 15
			_purge_wild(keep, fp, 140.0)
			if _alive(a_sid).is_empty():
				break
			var c3: Vector3 = _centre(a_sid)
			if c3.x != INF:
				worst_f = maxf(worst_f, _d2(c3, apt))
			if GameManager.squad_in_combat(a_sid):
				fought = true
		print("  набег на якорь %d: ответов якоря +%d, в бою %s, худший отрыв %.1f м (поводок %.0f), возвратов %d" % [
			a_sid, _FH.anchor_answers - ans0, str(fought), worst_f, _Spawn.FORD_ANCHOR_LEASH_M, _FH.anchor_backs])
		verdict("F1 якорь отвечает на контакт (в бою %s, ответов +%d)" % [str(fought), _FH.anchor_answers - ans0], fought)
		verdict("F2 якорь не уходит с позиции дальше поводка + 8 м (%.1f м)" % worst_f,
			worst_f <= _Spawn.FORD_ANCHOR_LEASH_M + 8.0)
		_kill(rs)
	Engine.time_scale = 1.0
	ga.set_process(false)
	for sid3 in (w["sids"] as Array):
		_kill(int(sid3))
	ga.waves.erase(w)
	ga._oq.clear()
	await pframes(10)

## E0: ручка выключена — прежний план штаба, якоря нет
func _block_e() -> void:
	print("\n═════ E. РУЧКА ford_hold=false ═════")
	var fp: Vector3 = main.ford_point()
	var s: float = signf(ga.village.x - fp.x)
	if s == 0.0:
		s = 1.0
	_Opt.ford_hold = false
	var w: Dictionary = await _setup(fp, s)
	var n: Dictionary = {}
	if not w.is_empty():
		for k in ((w.get("hq", {}) as Dictionary).get("tasks", {}) as Dictionary):
			var t: String = String(w["hq"]["tasks"][k]["t"])
			n[t] = int(n.get(t, 0)) + 1
	print("  задачи штаба без ручки: %s" % str(n))
	verdict("E0 ford_hold=false — якоря и крыльев нет (%s)" % str(n), not w.is_empty() and not w.has("fh")
		and not n.has(_FH.T_ANCHOR) and not n.has(_FH.T_WING))
	_Opt.ford_hold = true
	for sid in (w.get("sids", []) as Array):
		_kill(int(sid))
	for f in (w.get("foes", []) as Array):
		_kill(int(f))
	if not w.is_empty():
		ga.waves.erase(w)
	ga._oq.clear()
