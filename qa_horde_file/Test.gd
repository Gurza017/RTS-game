extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ОРДА ЧЕРЕЗ БРОД ГРУППАМИ И ПРОЩУПЫВАНИЕ ФЛАНГОВ (ТЗ 10.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A. Волна из 8 отрядов идёт привалами (WaveMarch) через брод: этап «за
##      бродом» — группами по FORD_FILE_GROUP, в русле одновременно не больше
##      группы (+1 на стык), все переходят в срок (ручка ford_file)
##   B. Штаб (ArmyHQ): при перевесе отрядов лишние уходят щупать фланги
##      чужого фронта (T_PROBE, ручка hq_probe), не больше PROBE_MAX
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_horde_file/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _WM := preload("res://scripts/goblin/WaveMarch.gd")
const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const G := Constants.FACTION_GOBLIN
const P := Constants.FACTION_PLAYER
const A_LIMIT_SEC := 420.0        # игровых с на весь переход
const B_SEC := 70.0

var main = null
var ga = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	# Стенд стережёт ПРЕЖНИЙ штаб орды; простой штаб (ТЗ 21.11.2026) — qa_horde_simple
	preload("res://scripts/perf_config.gd").horde_hq_simple = false
	# Стенд стережёт колонну у брода и щупы штаба ArmyHQ; фронт орды (ТЗ 20.11.2026) — qa_horde_front
	preload("res://scripts/perf_config.gd").horde_front = false
	call_deferred("_run")
	var t := get_tree().create_timer(900.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	Engine.time_scale = 1.0
	print("\n═════ ИТОГ qa_horde_file: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.x != INF else Vector3.INF

func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _alive_n(sid: int) -> int:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0
	var n := 0
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
	return n

## Чужие стенду (дикие, охрана, пни) у площадки — вон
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
		u.set_stance("defense")
		GameManager.add_to_squad(sid, u)
	return sid

func _in_ford_band(c: Vector3) -> bool:
	return main.in_ford(c.z) and absf(c.x - main.river_x(c.z)) < main.RIVER_HALF_W + 4.0

## Волна орды у точки home курсом course; возвращает {w, sids}
func _wave(home_c: Vector3, course: Vector3, kinds: Array, counts: Array) -> Dictionary:
	ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
	ga._plan = {}
	ga._ready_q.clear()
	main._clear_area_of_resources(home_c, 50.0)
	var sids: Array = []
	for i in range(kinds.size()):
		var base: Vector3 = GameManager.land_target(home_c + Vector3(-course.x * float(i / 2) * 12.0,
			0.0, (float(i % 2) - 0.5) * 16.0))
		var sid: int = int(main.spawn_goblin_squad(kinds[i], int(counts[i]), base, false, 0, false))
		if sid > 0:
			ga._set_horde_formation(sid, base, int(counts[i]), course)
			sids.append(sid)
	await pframes(60)
	var n0: int = ga.waves.size()
	ga._launch("big_a", sids)
	if ga.waves.size() <= n0:
		return {}
	var w: Dictionary = ga.waves[ga.waves.size() - 1]
	return {"w": w, "sids": sids}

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
	var ff0: bool = _Opt.ford_file
	var hp0: bool = _Opt.hq_probe
	var ws0: bool = _Opt.wave_stages
	_Opt.ford_file = true
	_Opt.hq_probe = true
	_Opt.truce_strict = false
	await _block_a()
	await _block_b()
	_Opt.ford_file = ff0
	_Opt.hq_probe = hp0
	_Opt.wave_stages = ws0
	_finish()

## ── A. БРОД ГРУППАМИ ─────────────────────────────────────────────────────────
func _block_a() -> void:
	print("\n═════ A. ВОЛНА ЧЕРЕЗ БРОД ГРУППАМИ ═════")
	var fp: Vector3 = main.ford_point()
	var s: float = signf(ga.village.x - fp.x)
	if s == 0.0:
		s = 1.0
	_Opt.wave_stages = true
	# Старт и цель — ВНЕ полосы брода по Z (ford_route обоим концам в полосе
	# дороги не даёт: прямая и так идёт по броду) и так далеко, чтобы привалы
	# «выход», «подступ» и «за бродом» не схлопнулись по HALT_MIN_GAP
	var home_c := Vector3(fp.x + s * 130.0, 0.0, fp.z + 40.0)
	var target := Vector3(fp.x - s * 130.0, 0.0, fp.z - 40.0)
	main._clear_area_of_resources(fp, 45.0)
	main._clear_area_of_resources(target, 40.0)
	var kinds: Array = ["goblin_spearman", "goblin_spearman", "goblin_spearman", "goblin_spearman",
		"goblin_spearman", "goblin_spearman", "goblin_rider", "goblin_rider"]
	var counts: Array = [40, 40, 40, 40, 40, 40, 20, 20]
	var r: Dictionary = await _wave(home_c, Vector3(-s, 0.0, 0.0), kinds, counts)
	if r.is_empty():
		verdict("A0 волна вышла", false)
		return
	var w: Dictionary = r["w"]
	var sids: Array = r["sids"]
	# Цель — за бродом; привалы строятся заново от неё
	w["pos"] = GameManager.land_target(target)
	w["node"] = null
	w["tactic"] = "front"
	w["name"] = "ford_assault"
	ga._assign_points(w)
	_WM.build_legs(ga, w)
	w["leg"] = -1
	w["legs_done"] = false
	w["hold_t"] = ga.clock + 1.0e4
	var keep: Dictionary = {}
	for sid in sids:
		keep[int(sid)] = true
	var legs: Array = w.get("legs", [])
	var kinds_l: Array = w.get("leg_kind", [])
	print("  волна %d: отрядов %d, привалов %d (виды %s), брод %s, свой берег %+.0f, ford_ab=%s" % [
		int(w["id"]), sids.size(), legs.size(), str(kinds_l), str(fp), s, str(w.has("ford_ab"))])
	verdict("A0 привалы построены: есть этап «за бродом»", kinds_l.has(2) and w.has("ford_ab"),
		"виды %s" % str(kinds_l))
	var ff0: int = int(_WM.ford_files)
	var gw0: int = int(_WM.ford_group_waits)
	ga.set_process(true)
	Engine.time_scale = 2.0
	var t0: float = ga.clock
	var band_max := 0
	var band_hist: Dictionary = {}
	var crossed_t: Dictionary = {}
	var groups_seen: int = 0
	var g := 0
	while ga.clock - t0 < A_LIMIT_SEC and g < 60 * 900:
		await pframes(10)
		g += 10
		_purge_wild(keep, fp, 150.0)
		ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
		var in_band := 0
		for sid2 in sids:
			if _alive_n(int(sid2)) == 0:
				continue
			var c: Vector3 = _centre(int(sid2))
			if c.x == INF:
				continue
			if _in_ford_band(c):
				in_band += 1
			if not crossed_t.has(sid2) and signf(c.x - main.river_x(c.z)) == -s \
					and absf(c.x - main.river_x(c.z)) > 14.0:
				crossed_t[sid2] = snappedf(ga.clock - t0, 1.0)
		band_max = maxi(band_max, in_band)
		band_hist[in_band] = int(band_hist.get(in_band, 0)) + 1
		if w.has("ford_groups"):
			groups_seen = maxi(groups_seen, (w["ford_groups"] as Dictionary).size())
		if crossed_t.size() >= sids.size():
			break
	ga.set_process(false)
	Engine.time_scale = 1.0
	var span: float = ga.clock - t0
	print("  переход за %.0f с игры: перешли %d из %d, в русле одновременно до %d отрядов (гистограмма %s), групп %d; брод группами %d раз, ожиданий группы %d" % [
		span, crossed_t.size(), sids.size(), band_max, str(band_hist), groups_seen,
		int(_WM.ford_files) - ff0, int(_WM.ford_group_waits) - gw0])
	var order: Array = crossed_t.keys()
	order.sort_custom(func(a, b): return float(crossed_t[a]) < float(crossed_t[b]))
	for sid3 in order:
		print("    отряд %d (%s): перешёл на %.0f с" % [int(sid3), ga._type(int(sid3)), float(crossed_t[sid3])])
	var exp_groups: int = int(ceil(float(sids.size()) / float(_Spawn.FORD_FILE_GROUP)))
	verdict("A1 этап за бродом нарезан на группы по %d (%d групп)" % [_Spawn.FORD_FILE_GROUP, exp_groups],
		int(_WM.ford_files) - ff0 >= 1 and groups_seen == exp_groups,
		"нарезок %d, групп %d" % [int(_WM.ford_files) - ff0, groups_seen])
	verdict("A2 в русле одновременно ≤ группа + 1 (%d)" % (_Spawn.FORD_FILE_GROUP + 1),
		band_max <= _Spawn.FORD_FILE_GROUP + 1, "до %d" % band_max)
	verdict("A3 все отряды перешли за %.0f с" % A_LIMIT_SEC, crossed_t.size() >= sids.size(),
		"%d из %d за %.0f с" % [crossed_t.size(), sids.size(), span])
	verdict("A4 группы ждали прохода предыдущей (ворота работают)", int(_WM.ford_group_waits) - gw0 >= 1,
		"ожиданий %d" % (int(_WM.ford_group_waits) - gw0))
	# Разнос по времени: последний перешёл не раньше чем через FORD_FILE_GAP_SEC после первого
	if order.size() >= 2:
		var spread: float = float(crossed_t[order[order.size() - 1]]) - float(crossed_t[order[0]])
		verdict("A5 переход растянут по времени (≥ %.0f с между первым и последним)" % _Spawn.FORD_FILE_GAP_SEC,
			spread >= _Spawn.FORD_FILE_GAP_SEC, "%.0f с" % spread)
	# Уборка
	if ga.waves.has(w):
		ga.waves.erase(w)
	for sid4 in sids:
		for m in (GameManager.squads.get(int(sid4), {"members": []}) as Dictionary)["members"].duplicate():
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				(m as Unit).take_damage(1e12)
	await pframes(5)

## ── B. ПРОЩУПЫВАНИЕ ФЛАНГОВ ─────────────────────────────────────────────────
func _block_b() -> void:
	print("\n═════ B. ШТАБ: ЛИШНИЕ ОТРЯДЫ ЩУПАЮТ ФЛАНГИ ═════")
	var fp: Vector3 = main.ford_point()
	var s: float = signf(ga.village.x - fp.x)
	if s == 0.0:
		s = 1.0
	_Opt.wave_stages = false
	# Своя сторона реки, далеко от брода (иначе план берёт FordHold): чужой
	# фронт в 50 м от площадки волны
	var home_c := Vector3(fp.x + s * 140.0, 0.0, fp.z + 70.0)
	var foe_c := Vector3(fp.x + s * 90.0, 0.0, fp.z + 70.0)
	main._clear_area_of_resources(foe_c, 45.0)
	# Поле между волной и чужим фронтом — чистое при любой раскладке карты:
	# прежде исход B4 решал случайный лес у деревни орды (снят 13.11.2026) —
	# он вёл щуп стороной, а без него щуп шёл мимо фронта и встречал чужих
	main._clear_area_of_resources((home_c + foe_c) * 0.5, 70.0)
	var foes: Array = []
	for k in range(2):
		var at: Vector3 = GameManager.land_target(foe_c + Vector3(0.0, 0.0, (float(k) - 0.5) * 10.0))
		foes.append(_player_squad(at))
	var kinds: Array = ["goblin_spearman", "goblin_spearman", "goblin_spearman", "goblin_spearman",
		"goblin_spearman", "goblin_spearman", "goblin_spearman", "goblin_spearman"]
	# ТЗ 11.11.2026 (четвёртое письмо): конница больше не щупает — ждёт на фланге
	# команду на прорыв (ArmyHQ.stage); лишний отряд этой сцены — пехота
	var counts: Array = [40, 40, 40, 40, 40, 40, 40, 40]
	var r: Dictionary = await _wave(home_c, Vector3(-s, 0.0, 0.0), kinds, counts)
	if r.is_empty():
		verdict("B0 волна вышла", false)
		return
	var w: Dictionary = r["w"]
	var sids: Array = r["sids"]
	w["pos"] = GameManager.land_target(foe_c)
	w["node"] = null
	w["tactic"] = "front"
	w["name"] = "assault"
	w.erase("fh")
	ga._assign_points(w)
	ga._oq.clear()
	var hp0: int = int(ga.hq_probes)
	ga._deploy(w)
	var keep: Dictionary = {}
	for sid in sids:
		keep[int(sid)] = true
	var tasks: Dictionary = (w.get("hq", {}) as Dictionary).get("tasks", {})
	var probe_sids: Array = []
	var kinds_t: Dictionary = {}
	for sid2 in tasks:
		var tt: String = String((tasks[sid2] as Dictionary)["t"])
		kinds_t[tt] = int(kinds_t.get(tt, 0)) + 1
		if tt == _HQ.T_PROBE:
			probe_sids.append(int(sid2))
	print("  план штаба: %s; щупающих %d (всего выдано %d), PROBE_MAX %d" % [str(kinds_t), probe_sids.size(),
		int(ga.hq_probes) - hp0, _HQ.PROBE_MAX])
	verdict("B1 при перевесе лишние отряды получили задачу «прощупать» (≥ 1)", probe_sids.size() >= 1,
		"%d" % probe_sids.size())
	verdict("B2 щупающих не больше PROBE_MAX", probe_sids.size() <= _HQ.PROBE_MAX)
	# Точки прощупывания — вбок от чужого фронта (ось фронта ~ Z)
	var lat_ok := true
	for ps in probe_sids:
		var pt: Vector3 = (tasks[ps] as Dictionary)["pt"]
		var lat: float = absf(pt.z - foe_c.z)
		print("    отряд %d (%s): точка %s, вбок от фронта %.0f м" % [ps, ga._type(ps), str(pt), lat])
		lat_ok = lat_ok and lat >= 20.0
	verdict("B3 точки прощупывания — в стороне от чужого фронта (≥ 20 м вбок)", lat_ok and not probe_sids.is_empty())
	# Окно: щупающие уходят на фланги (центр отряда ≥ 18 м вбок от оси)
	ga.set_process(true)
	Engine.time_scale = 2.0
	var t0: float = ga.clock
	var best_lat: Dictionary = {}
	var g := 0
	while ga.clock - t0 < B_SEC and g < 60 * 300:
		await pframes(10)
		g += 10
		_purge_wild(keep, foe_c, 150.0)
		ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
		for ps2 in probe_sids:
			var c: Vector3 = _centre(ps2)
			if c.x != INF:
				best_lat[ps2] = maxf(float(best_lat.get(ps2, 0.0)), absf(c.z - foe_c.z))
	ga.set_process(false)
	Engine.time_scale = 1.0
	var went := 0
	for ps3 in probe_sids:
		print("    отряд %d: наибольший уход вбок %.0f м" % [ps3, float(best_lat.get(ps3, 0.0))])
		if float(best_lat.get(ps3, 0.0)) >= 18.0:
			went += 1
	verdict("B4 щупающие ушли на фланг (≥ 18 м вбок) — хотя бы половина", went * 2 >= probe_sids.size() and went >= 1,
		"%d из %d, попаданий на чужих %d, дошедших %d" % [went, probe_sids.size(), int(ga.hq_probe_hits), int(ga.hq_probe_done)])
	if ga.waves.has(w):
		ga.waves.erase(w)
