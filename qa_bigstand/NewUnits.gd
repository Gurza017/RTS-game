extends "res://qa_bigstand/Test.gd"
## ═══════════════════════════════════════════════════════════════════════════
## BIGSTAND НОВЫХ РОДОВ (ТЗ 09.11.2026, второе письмо, п. 3-4)
## ═══════════════════════════════════════════════════════════════════════════
## Наша армия из НОВЫХ родов против красной армии прежних (копейщики,
## мечники, лучники) той же численности на ровной площадке базового стенда
## (ИИ молчат, стартовые бойцы сняты). Фазы:
##   A IDLE — стоят;  B MARCH — строем 25 м туда-обратно;
##   C CLASH — стенка на стенку;  D RETREAT — наши отходят на 45 м;
##   E AMOVE — атака по пути всем выделением (как [A] игрока);
##   F SPAWN — массовое появление новых родов (отряд за физкадр) поверх боя.
## Метрики фаз — _measure/_summary базового стенда (физтик армии, кадр логики,
## стена кадра p95/худший, сканы, приказы, GC). Своё — боевой отчёт: убитые
## по сторонам, рывки всадников (и с какой дистанции), взмахи двуручника,
## броски катапульт, «бьют и не отвечают» (ранен, враг вплотную, стоит в
## покое), отходящие, оставшиеся в рукопашной.
## Вердикты — только SCRIPT ERROR в логе (их ищет запускающий) и
## НЕ ПРОШЛО на инвариантах: армия не вымерла от одного сканирования,
## рывки были, отход вывел бойцов из контакта.
## Запуск:
##   godot --headless --path . res://qa_bigstand/NewUnits.tscn -- mix=mixed n=1200 monk=0 spawn=600
##   mix = sword | horse | mixed;  monk=1 — тумблер «без монаха» снят и
##   к армии добавлены монахи;  spawn — бойцов в фазе F (0 — без фазы)

const _GS := preload("res://scripts/game_settings.gd")

var MIX := "mixed"
var N := 1200
var MONK := 0
var SPAWN := 600
var _no_monk0 := true
var _spawned: Array = []
var _spawn_done := false
var _charge_dist: PackedFloat32Array = PackedFloat32Array()
var _charge_seen: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"mix": MIX = kv[1]
			"n": N = maxi(int(kv[1]), 40)
			"monk": MONK = int(kv[1])
			"spawn": SPAWN = maxi(int(kv[1]), 0)
	super._ready()

func _run() -> void:
	_no_monk0 = _GS.no_monk()
	_GS.set_no_monk(MONK == 0)
	if not await _setup():
		_GS.set_no_monk(_no_monk0)
		get_tree().quit()
		return
	var headless: bool = DisplayServer.get_name() == "headless"
	var rs: Array = []
	await pframes(WARM)
	rs.append(await _measure("A IDLE", IDLE_SEC, headless, true))
	_march(_p_all, Vector3(25.0, 0.0, 0.0), true)
	await pframes(WARM / 2)
	rs.append(await _measure("B MARCH (25 м)", MARCH_SEC / 2.0, headless, true))
	_march(_p_all, Vector3(-25.0, 0.0, 0.0), true)
	await pframes(WARM / 2)
	_stop_all(_p_all)
	var k0: Array = _kills()
	_attack(_p_sq, _r_all)
	_attack(_r_sq, _p_all)
	_watch_charges()
	await pframes(WARM)
	rs.append(await _measure("C CLASH", CLASH_SEC, headless, true))
	var k1: Array = _kills()
	var rx: Dictionary = _reaction()
	# Отход: каждый наш — на 45 м назад от линии боя (−z), приказ игрока
	for u in _p_all:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			var p: Vector3 = (u as Unit).global_position
			(u as Unit).command_move(Vector3(p.x, 0.0, p.z - 45.0), false, Vector3.ZERO, false, true)
	var near0: int = _in_contact(_p_all, _r_all)
	rs.append(await _measure("D RETREAT (45 м)", 8.0, headless, false))
	var near1: int = _in_contact(_p_all, _r_all)
	# Атака по пути — выделением, как клавиша [A]
	var sm = main.selection_manager
	var c_r: Vector3 = _centre(_r_all)
	if sm != null and c_r != Vector3.INF:
		sm.selected_units.clear()
		for u in _p_all:
			if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
				sm.selected_units.append(u)
		sm._sel_rebuild()
		sm.order_at_world(c_r + Vector3(0.0, 0.0, 15.0), true)
	_attack(_r_sq, _p_all)
	await pframes(WARM / 2)
	rs.append(await _measure("E AMOVE", CLASH_SEC * 0.75, headless, false))
	var k2: Array = _kills()
	if SPAWN > 0:
		_spawn_wave()
		rs.append(await _measure("F SPAWN (%d новых)" % SPAWN, 6.0, headless, false))
	_summary(rs, headless)
	_report(k0, k1, k2, rx, near0, near1)
	_GS.set_no_monk(_no_monk0)
	get_tree().quit()

# ── ПОСТАНОВКА ──────────────────────────────────────────────────────────────
func _setup() -> bool:
	seed(7)
	Engine.max_fps = CAP_FPS
	if not DisplayServer.get_name().begins_with("headless"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	for nm in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var ai = main.get(nm)
		if ai != null and is_instance_valid(ai) and ai is Node:
			(ai as Node).set_process(false)
			(ai as Node).set_physics_process(false)
	await pframes(4)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			(n as Unit).take_damage(1.0e12)
	await pframes(6)
	var centre := Vector3(CX, 0.0, CZ + 17.0)
	main._clear_area_of_resources(centre, CLEAR_R)
	main.focus_camera_on(centre)
	if main._camera != null:
		main._camera._update_position()
		main._camera.set_process(false)
	GameManager.update_view_point(centre, 110.0, 0.5)
	GameManager.pop_limit_enabled = false
	var pf: int = Constants.FACTION_PLAYER
	var rf: int = Constants.FACTION_ENEMY
	# Состав наших по режиму: доли [род, доля]
	var mine: Array
	match MIX:
		"sword": mine = [["swordsman", 1.0]]
		"horse": mine = [["horseman", 1.0]]
		_: mine = [["swordsman", 0.35], ["horseman", 0.30], ["spearman", 0.20], ["archer", 0.10], ["catapult", 0.05]]
	_lay_side(mine, pf, CZ, _p_sq)
	_lay_side([["spearman", 0.45], ["warrior", 0.30], ["archer", 0.25]], rf, CZ + 34.0, _r_sq)
	if MONK == 1:
		for k in range(24):
			_p_sq.append(_squad("monk", pf, Vector3(CX - 48.0 + float(k) * 4.0, 0.0, CZ - 22.0), 1, 1, 1.0))
	for sq in _p_sq:
		_p_all.append_array(sq[0])
	for sq in _r_sq:
		_r_all.append_array(sq[0])
	_all = _p_all + _r_all
	await pframes(6)
	for sq in _p_sq:
		for u in sq[0]:
			(u as Unit).command_move((u as Unit).global_position, false, Vector3(0.0, 0.0, 1.0))
	for sq in _r_sq:
		for u in sq[0]:
			(u as Unit).command_move((u as Unit).global_position, false, Vector3(0.0, 0.0, -1.0))
	print("  сцена: режим %s, монах %s; наших %d (отрядов %d), красных %d (отрядов %d)" % [
		MIX, "ВКЛ" if MONK == 1 else "выкл", _alive(_p_all), _p_sq.size(), _alive(_r_all), _r_sq.size()])
	return true

## Сторона рядами отрядов вдоль x: доля рода → число отрядов уставного размера
func _lay_side(mix: Array, fac: int, z0: float, out: Array) -> void:
	var slots: Array = []
	for e in mix:
		var uid: String = String(e[0])
		var sz: int = maxi(_UCfg.squad_size(uid), 1)
		var k: int = maxi(int(round(float(N) * float(e[1]) / float(sz))), 1)
		for _i in range(k):
			slots.append(uid)
	var per_row: int = 10
	var dir: float = 1.0 if z0 <= CZ else -1.0
	for i in range(slots.size()):
		var uid: String = String(slots[i])
		var sz: int = maxi(_UCfg.squad_size(uid), 1)
		var cols: int = 3 if uid == "catapult" else (5 if uid == "horseman" else 6)
		var gap: float = 2.4 if uid == "catapult" else (1.1 if uid == "horseman" else 0.7)
		var x: float = CX - 60.0 + float(i % per_row) * 13.0
		var z: float = z0 - dir * float(i / per_row) * 9.0
		out.append(_squad(uid, fac, Vector3(x, 0.0, z), sz, cols, gap))

# ── ПРИКАЗЫ ─────────────────────────────────────────────────────────────────
## Атака по ближайшему врагу отряда; конница — с разгоном (charge=true)
func _attack(sqs: Array, foes: Array) -> void:
	for sq in sqs:
		var men: Array = sq[0]
		var c: Vector3 = _centre(men)
		if c == Vector3.INF:
			continue
		var t: Unit = _nearest_live(c, foes)
		if t == null:
			continue
		var cav: bool = String(sq[2]) == "horseman"
		for u in men:
			if is_instance_valid(u) and not (u as Unit).is_dead():
				(u as Unit).command_attack(t, true, cav, false)

func _centre(list: Array) -> Vector3:
	var s := Vector3.ZERO
	var n := 0
	for u in list:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			s += (u as Unit).global_position
			n += 1
	return s / float(n) if n > 0 else Vector3.INF

## Дистанция до цели в миг рывка — опрос в физкадре, пока идёт бой
func _watch_charges() -> void:
	var horses: Array = []
	for u in _p_all:
		if is_instance_valid(u) and (u as Unit).stat_id == "horseman":
			horses.append(u)
	if horses.is_empty():
		return
	for _k in range(int((CLASH_SEC + 3.0) * 60.0)):
		await get_tree().physics_frame
		for h in horses:
			if not is_instance_valid(h) or (h as Unit).is_dead():
				continue
			var hu := h as Unit
			var id: int = hu.get_instance_id()
			if hu.is_charging and not _charge_seen.get(id, false):
				_charge_seen[id] = true
				var t = hu.get("attack_target")
				if t != null and is_instance_valid(t) and t is Node3D:
					var a: Vector3 = hu.global_position
					var b: Vector3 = (t as Node3D).global_position
					_charge_dist.append(Vector2(a.x - b.x, a.z - b.z).length())
			elif not hu.is_charging and _charge_seen.get(id, false):
				_charge_seen[id] = false

## Массовое появление: отряд новых родов за физкадр до SPAWN бойцов
func _spawn_wave() -> void:
	var kinds: Array = ["swordsman", "horseman", "catapult"]
	var made := 0
	var i := 0
	while made < SPAWN:
		var uid: String = String(kinds[i % kinds.size()])
		var sz: int = mini(maxi(_UCfg.squad_size(uid), 1), SPAWN - made)
		var x: float = CX - 60.0 + float(i % 10) * 13.0
		var z: float = CZ - 40.0 - float(i / 10) * 8.0
		var sq: Array = _squad(uid, Constants.FACTION_PLAYER, Vector3(x, 0.0, z), sz,
			3 if uid == "catapult" else 5, 2.4 if uid == "catapult" else 0.9)
		_spawned.append_array(sq[0])
		made += sz
		i += 1
		await get_tree().physics_frame
	_spawn_done = true

# ── ОТЧЁТ ───────────────────────────────────────────────────────────────────
func _kills() -> Array:
	return [N * 2 - _alive(_r_all) - _alive(_p_all), _alive(_p_all), _alive(_r_all)]

## «Бьют и не отвечают»: ранен, враг в 2.5 м, стоит в покое без цели
func _reaction() -> Dictionary:
	var idle_hit := 0
	var hurt := 0
	var fighting := 0
	for u in _p_all:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var uu := u as Unit
		if uu.state == Unit.State.ATTACKING:
			fighting += 1
		if uu.current_health >= uu.max_health - 0.01:
			continue
		hurt += 1
		if uu.state == Unit.State.IDLE and uu.get("attack_target") == null:
			var e: Unit = _nearest_live(uu.global_position, _r_all)
			if e != null and e.global_position.distance_to(uu.global_position) < 2.5:
				idle_hit += 1
	return {"idle_hit": idle_hit, "hurt": hurt, "fighting": fighting}

func _in_contact(mine: Array, foes: Array) -> int:
	var n := 0
	var k := 0
	for u in mine:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		k += 1
		if k % 3 != 0:
			continue     # выборка каждого третьего — отчёт, не тик
		var e: Unit = _nearest_live((u as Unit).global_position, foes)
		if e != null and e.global_position.distance_to((u as Unit).global_position) < 2.0:
			n += 1
	return n * 3

func _sum_field(field: String, uid: String) -> int:
	var s := 0
	for u in _p_all + _spawned:
		if u != null and is_instance_valid(u) and (u as Unit).stat_id == uid:
			s += int((u as Unit).get(field))
	return s

func _report(k0: Array, k1: Array, k2: Array, rx: Dictionary, near0: int, near1: int) -> void:
	var fails := 0
	print("\n═══ БОЕВОЙ ОТЧЁТ (режим %s, монах %s) ═══" % [MIX, "ВКЛ" if MONK == 1 else "выкл"])
	print("  после CLASH: наших %d, красных %d (было %d / %d)" % [int(k1[1]), int(k1[2]), int(k0[1]), int(k0[2])])
	print("  после AMOVE: наших %d, красных %d" % [int(k2[1]), int(k2[2])])
	print("  в конце CLASH: в рукопашной %d, ранено %d, ранено и стоит без ответа при враге в 2.5 м: %d" % [
		int(rx["fighting"]), int(rx["hurt"]), int(rx["idle_hit"])])
	print("  отход: в контакте (≤2 м) в начале %d, через 8 с %d" % [near0, near1])
	var ch: int = _sum_field("charges_started", "horseman")
	if MIX != "sword":
		var dsum := 0.0
		var dmin := 1e9
		var dmax := 0.0
		for d in _charge_dist:
			dsum += d
			dmin = minf(dmin, d)
			dmax = maxf(dmax, d)
		print("  рывков всадников %d; дистанция до цели в миг рывка: ср %.1f м, мин %.1f, макс %.1f (замеров %d)" % [
			ch, dsum / maxf(float(_charge_dist.size()), 1.0), dmin if _charge_dist.size() > 0 else 0.0,
			dmax, _charge_dist.size()])
		if ch <= 0:
			fails += 1
			print("  НЕ ПРОШЛО: всадники ни разу не пошли в рывок")
	if MIX != "horse":
		print("  взмахов двуручника %d, задето ими %d, рекорд за взмах %d" % [
			_sum_field("sweeps", "swordsman"), _sum_field("swept_total", "swordsman"),
			_best_sweep()])
	if MIX == "mixed":
		print("  бросков катапульт %d, зарядок показано %d" % [
			_sum_field("shots_fired", "catapult"), _sum_field("reloads_shown", "catapult")])
	if SPAWN > 0:
		print("  массовый найм: появилось %d, живых %d, волна %s" % [_spawned.size(), _alive(_spawned),
			"дошла" if _spawn_done else "НЕ ДОШЛА"])
		if not _spawn_done:
			fails += 1
	if int(rx["fighting"]) == 0 and int(rx["hurt"]) == 0 and int(k1[2]) >= int(k0[2]):
		fails += 1
		print("  НЕ ПРОШЛО: за CLASH ни раненых, ни дерущихся — боя не было")
	if near0 > 0 and near1 > near0:
		fails += 1
		print("  НЕ ПРОШЛО: отход не вывел из контакта (%d → %d)" % [near0, near1])
	print("═════ ИТОГ qa_bigstand/NewUnits: провалов: %d ═════" % fails)

func _best_sweep() -> int:
	var b := 0
	for u in _p_all:
		if u != null and is_instance_valid(u) and (u as Unit).stat_id == "swordsman":
			b = maxi(b, int((u as Unit).get("sweep_best")))
	return b
