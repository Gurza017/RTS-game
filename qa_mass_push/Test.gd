extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: MASS-PUSH — ДАВЛЕНИЕ МАСС ПО ВЕСУ ОТРЯДОВ (ТЗ 10.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A. Веса родов: таблица PUSH_WEIGHT читается, умолчание 1.0
##   B. 300 гоблинов (вес 0.7) против 100 копейщиков (1.0), жизни заморожены:
##      фронт копейщиков СНОСИТ прочь от центра чужой массы (mass_drift);
##      разметка и посты едут вместе с бойцами
##   C. Та же сцена без mass_drift — сдвиг заметно меньше (старое «стояние»)
##   D. Равные массы — сноса нет (mass_drift_squads = 0, |сдвиг| мал)
##   E. Скорость сноса в строке ядра не достаётся новому хозяину строки и не
##      уносится бойцом, вышедшим из сносимого отряда (стоящий не плывёт)
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_mass_push/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const FIGHT_SEC := 45.0
const CONTACT_SEC := 10.0

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(400.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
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
	print("\n═════ ИТОГ qa_mass_push: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

## Трассировка гибели копейщика (жизни ×1000 — гибнуть ему не от чего)
func _on_p_died(u) -> void:
	var m: Unit = u
	print("  ГИБЕЛЬ копейщика: жизнь %.0f из %.0f, точка (%.1f, %.1f) от площадки, паника %s, тонет %s, вода %s" % [
		m.current_health, m.max_health, m.global_position.x - _site.x, m.global_position.z - _site.z,
		str(m.get("panicking")), str(m._drowning), str(GameManager.is_water(m.global_position.x, m.global_position.z))])
	print_stack()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## Отряд n бойцов колоннами cols, фронт к +X (ряды вдоль X, колонны вдоль Z)
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u.max_health *= 1000.0
		u.current_health = u.max_health
		GameManager.add_to_squad(sid, u)
		men.append(u)
		if fac == P:
			u.died.connect(_on_p_died)
	return [sid, men]

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _median_x(men: Array) -> float:
	var xs: Array = []
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			xs.append((u as Unit).global_position.x)
	if xs.is_empty():
		return INF
	xs.sort()
	return float(xs[xs.size() / 2])

## Медиана постов (post_pos) членов — разметка отряда
func _median_post_x(men: Array) -> float:
	var xs: Array = []
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead() and (u as Unit).post_pos.is_finite():
			xs.append((u as Unit).post_pos.x)
	if xs.is_empty():
		return INF
	xs.sort()
	return float(xs[xs.size() / 2])

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Сцена: n_g гоблинских отрядов по 50 идут на n_p отрядов копейщиков по 50.
## Возвращает {shift, slot_shift, drift_squads_max, drift_shift}
func _scene(n_g: int, n_p: int, g_kind: String = "goblin_spearman", p_kind: String = "spearman") -> Dictionary:
	_purge_wild(_site, 90.0)
	await pframes(3)
	var p_sids: Array = []
	var p_men: Array = []
	for k in range(n_p):
		var r: Array = _squad(p_kind, P, _site + Vector3(0.0, 0.0, (float(k) - float(n_p - 1) * 0.5) * 7.0), 50, 10, 0.6, 1.0)
		p_sids.append(r[0])
		p_men.append_array(r[1])
	var g_sids: Array = []
	var g_men: Array = []
	for k in range(n_g):
		var r2: Array = _squad(g_kind, G, _site + Vector3(10.0 + float(k / 3) * 5.0, 0.0,
			(float(k % 3) - 1.0) * 7.0), 50, 10, 0.6, -1.0)
		g_sids.append(r2[0])
		g_men.append_array(r2[1])
	await pframes(5)
	for gs in g_sids:
		GameManager.squad_attack_squad(int(gs), int(p_sids[0]), true)
	for ps in p_sids:
		GameManager.squad_attack_squad(int(ps), int(g_sids[0]), true)
	var shift0: float = GameManager.mass_drift_shift
	var t0: int = Unit.game_ms()
	var dmax := 0
	var guard := 0
	var in_combat_frames := 0
	# Точка отсчёта — после сближения (CONTACT_SEC): до неё обе стороны идут
	# навстречу, и медиана уезжает к месту встречи
	var x0: float = INF
	var sx0: float = INF
	while Unit.game_ms() < t0 + int(FIGHT_SEC * 1000.0) and guard < 6000:
		await pframes(5)
		guard += 5
		if Unit.game_ms() - t0 >= int(CONTACT_SEC * 1000.0):
			if x0 == INF:
				x0 = _median_x(p_men)
				sx0 = _median_post_x(p_men)
				shift0 = GameManager.mass_drift_shift
			dmax = maxi(dmax, GameManager.mass_drift_squads)
		if GameManager.squad_in_combat(int(p_sids[0])):
			in_combat_frames += 5
	var x1: float = _median_x(p_men)
	var sx1: float = _median_post_x(p_men)
	var out := {
		"shift": x0 - x1,                   # сдвиг фронта копейщиков прочь от гоблинов (−X): + = снесло
		"slot_shift": sx0 - sx1,
		"drift_squads_max": dmax,
		"drift_shift": GameManager.mass_drift_shift - shift0,
		"combat_frames": in_combat_frames,
		"alive_p": p_men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead()).size(),
	}
	var hp_min := 1.0
	for pm in p_men:
		if is_instance_valid(pm) and not (pm as Unit).is_dead():
			hp_min = minf(hp_min, (pm as Unit).current_health / (pm as Unit).max_health)
	print("  сцена: утонуло всего %d, наименьшая доля жизни у живых копейщиков %.4f" % [Unit.drowned_total, hp_min])
	_kill_all(p_men)
	_kill_all(g_men)
	await pframes(5)
	return out

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	var truce0: bool = _Opt.truce_strict
	var drift0: bool = _Opt.mass_drift
	var heads0: bool = _Opt.mass_weight_heads
	_Opt.truce_strict = false
	_Opt.mass_push = true
	_Opt.mass_drift = true
	_Opt.mass_weight_heads = true
	main._clear_area_of_resources(_site, 60.0)
	await pframes(3)

	print("\n── A. Таблица весов ──")
	verdict("A1 вес копейщика 1.0, гоблина < 1, свиновсадника > 1, катапульты < 0.5",
		is_equal_approx(_UStats.push_weight("spearman"), 1.0) and _UStats.push_weight("goblin_spearman") < 1.0
			and _UStats.push_weight("goblin_rider") > 1.0 and _UStats.push_weight("catapult") < 0.5,
		"копейщик %.2f, гоблин %.2f, кабан %.2f, катапульта %.2f" % [_UStats.push_weight("spearman"),
			_UStats.push_weight("goblin_spearman"), _UStats.push_weight("goblin_rider"), _UStats.push_weight("catapult")])
	verdict("A2 неизвестный род — вес 1.0", is_equal_approx(_UStats.push_weight("nope"), 1.0))
	var w_g: float = 300.0 * _UStats.push_weight("goblin_spearman")
	var w_p: float = 100.0 * _UStats.push_weight("spearman")
	print("  масса сцены B: гоблины %.0f против копейщиков %.0f (×%.2f), порог сноса ×%.2f" % [
		w_g, w_p, w_g / w_p, GameManager.MASS_DRIFT_FROM])

	print("\n── B. 6 × 50 гоблинов против 2 × 50 копейщиков, mass_drift ВКЛ ──")
	var b: Dictionary = await _scene(6, 2)
	print("  B разбор: сдвиг фронта %.2f м, разметки %.2f м, отрядов в сносе до %d, путь сноса %.1f м, в бою %d кадров, живых %d" % [
		float(b["shift"]), float(b["slot_shift"]), int(b["drift_squads_max"]), float(b["drift_shift"]),
		int(b["combat_frames"]), int(b["alive_p"])])
	verdict("B1 бой шёл (отряд копейщиков в бою)", int(b["combat_frames"]) >= 600, "%d кадров" % int(b["combat_frames"]))
	verdict("B2 снос включался у копейщиков", int(b["drift_squads_max"]) >= 1, "до %d отрядов" % int(b["drift_squads_max"]))
	# Порог 2.5 м: под сносом боец вправе доступить полшага к соседу
	# (Unit.MASS_HOLD_ENGAGE_M, 11.11.2026 — иначе лёгкая сторона не дралась,
	# qa_wall), и тела отстают от уехавшей разметки (разметка 6.3 м, фронт
	# 3.0); без сноса (блок C) сдвиг 0.0-0.1 м
	verdict("B3 фронт копейщиков снесён прочь ≥ 2.5 м за %.0f с после сближения" % (FIGHT_SEC - CONTACT_SEC), float(b["shift"]) >= 2.5,
		"%.2f м" % float(b["shift"]))
	verdict("B4 разметка уехала вместе с фронтом (≥ половины сдвига)",
		float(b["slot_shift"]) >= float(b["shift"]) * 0.5 - 0.5, "разметка %.2f м" % float(b["slot_shift"]))
	verdict("B5 никто не погиб (жизни заморожены — снос не урон)", int(b["alive_p"]) == 100, "живых %d" % int(b["alive_p"]))

	print("\n── C. Та же сцена, mass_drift ВЫКЛ ──")
	_Opt.mass_drift = false
	var c: Dictionary = await _scene(6, 2)
	_Opt.mass_drift = true
	print("  C разбор: сдвиг фронта %.2f м, отрядов в сносе %d" % [float(c["shift"]), int(c["drift_squads_max"])])
	verdict("C1 без сноса ядро не двигает отряды (mass_drift_squads = 0)", int(c["drift_squads_max"]) == 0)
	verdict("C2 со сносом фронт уезжает заметно дальше (+1.5 м)", float(b["shift"]) >= float(c["shift"]) + 1.5,
		"со сносом %.2f, без %.2f" % [float(b["shift"]), float(c["shift"])])

	print("\n── D. Равные массы: 3 × 50 копейщиков против 3 × 50 копейщиков-гоблинов ──")
	var d: Dictionary = await _scene(3, 3, "goblin_spearman", "goblin_spearman")
	print("  D разбор: сдвиг %.2f м, отрядов в сносе %d" % [float(d["shift"]), int(d["drift_squads_max"])])
	verdict("D1 при равных массах сноса почти нет (путь сноса < 3 м, в сносе ≤ 1 фланговый)",
		float(d["drift_shift"]) < 3.0 and int(d["drift_squads_max"]) <= 1,
		"путь %.1f м, отрядов в сносе до %d" % [float(d["drift_shift"]), int(d["drift_squads_max"])])
	# Линия рубки при равных массах ползёт на метр-два сама (кто кого
	# достаёт); систематического сноса нет — его мерит D1 по пути сноса
	verdict("D2 фронт стоит (|сдвиг| < 2.5 м)", absf(float(d["shift"])) < 2.5, "%.2f м" % float(d["shift"]))

	print("
── E. Снос не переживает отряд и строку (письмо 12.11.2026, «плывущие модели») ──")
	await _block_e()

	_Opt.truce_strict = truce0
	_Opt.mass_drift = drift0
	_Opt.mass_weight_heads = heads0
	_finish()

## Сдвиг бойца по XZ за sec игровых секунд
func _drift_of(u: Unit, sec: float) -> float:
	var p0: Vector3 = u.global_position
	var t0: int = Unit.game_ms()
	var g := 0
	while Unit.game_ms() < t0 + int(sec * 1000.0) and g < 2000:
		await pframes(5)
		g += 5
	if not is_instance_valid(u) or u.is_dead():
		return -1.0
	return Vector2(u.global_position.x - p0.x, u.global_position.z - p0.z).length()

func _block_e() -> void:
	_purge_wild(_site, 90.0)
	await pframes(3)
	var army = GameManager.army
	# E1: строка павшего на сносе — новому бойцу
	var ra: Array = _squad("spearman", P, _site, 1, 1, 0.6, 1.0)
	var a: Unit = (ra[1] as Array)[0]
	var row: int = a._soa
	army.mass_drift_set(row, 0.4, 0.0)
	await pframes(2)
	a.died.disconnect(_on_p_died)
	a.take_damage(1e12)
	await pframes(30)
	var b := _spawn("spearman", P, _site + Vector3(0.0, 0.0, 4.0))
	b.post_pos = b.global_position
	print("  E1: строка павшего %d, строка новичка %d" % [row, b._soa])
	var d1: float = await _drift_of(b, 3.0)
	verdict("E1 новичок на строке павшего не плывёт (≤ 0.2 м за 3 с)", d1 >= 0.0 and d1 <= 0.2, "%.2f м" % d1)
	b.take_damage(1e12)
	# E2: вышедший из сносимого отряда уносил скорость с собой
	var rs: Array = _squad("spearman", P, _site + Vector3(0.0, 0.0, -6.0), 6, 3, 0.6, 1.0)
	var sid: int = rs[0]
	var men: Array = rs[1]
	await pframes(3)
	GameManager._mass_drift_apply(sid, Vector2(0.4, 0.0), 0.5)
	var u0: Unit = men[0]
	GameManager.remove_from_squad(u0)
	var d2: float = await _drift_of(u0, 3.0)
	verdict("E2 вышедший из сносимого отряда не плывёт (≤ 0.2 м за 3 с)", d2 >= 0.0 and d2 <= 0.2, "%.2f м" % d2)
	var d3: float = 0.0
	for m in men:
		if m != u0 and is_instance_valid(m) and not (m as Unit).is_dead():
			d3 = maxf(d3, Vector2((m as Unit).global_position.x - (m as Unit).post_pos.x,
				(m as Unit).global_position.z - (m as Unit).post_pos.z).length())
	verdict("E3 отряд вне боя после такта сноса стоит на своих постах (≤ 0.6 м)", d3 <= 0.6, "%.2f м" % d3)
	_kill_all(men)
	await pframes(5)
