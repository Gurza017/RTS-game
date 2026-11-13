extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: УТОПЛЕНИЕ В ГЛУБОКОЙ ВОДЕ (ТЗ 10.11.2026, «вернуть утопление»)
## ═══════════════════════════════════════════════════════════════════════════
##   A. Толчок врага у кромки: жертва выталкивается в реку — тонет (всплеск,
##      звук, тела нет, строка ядра снята, счётчики)
##   B. Давление толпы своих у кромки (ядро, drown_crowd): прижатые к воде
##      после DROWN_PRESS_SEC давления тонут; B2 — настоящий приказ отряду
##      на точку у берега (сколько своих теряем — мера риска)
##   C. То же на БРОДЕ — суша, никто не тонет
##   D. Ручки drown_push/drown_crowd сняты — прежнее поведение (стоят стеной)
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_drown/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var sm = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _bank: Vector3 = Vector3.ZERO     # точка на суше у кромки, вода в −X
var _z0: float = -70.0

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(300.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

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
	print("\n═════ ИТОГ qa_drown: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _alive(men: Array) -> int:
	var n := 0
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			n += 1
	return n

## Кромка глубокой воды на берегу +X при z0: первая сухая точка от оси русла
func _find_bank(z0: float) -> Vector3:
	var x: float = main.river_x(z0)
	var steps := 0
	while main.is_water(x, z0) and steps < 400:
		x += 0.1
		steps += 1
	# Уточнение до сантиметра: кромка — первая сухая точка
	x -= 0.1
	steps = 0
	while main.is_water(x, z0) and steps < 20:
		x += 0.01
		steps += 1
	return Vector3(x, 0.0, z0)

## Чужие стенду у площадки — вон (дикие, охрана)
func _purge_wild(around: Vector3, r: float, keep: Array) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead() or keep.has(u):
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Плотная толпа своих радиусом r у точки at (без отряда — смыкания нет)
func _crowd(at: Vector3, n: int, r: float) -> Array:
	var men: Array = []
	for i in range(n):
		var a: float = float(i) * 2.399963    # золотой угол — равномерно по кругу
		var rr: float = r * sqrt(float(i + 1) / float(n))
		var p := at + Vector3(cos(a) * rr, 0.0, sin(a) * rr)
		if main.is_water(p.x, p.z):
			p = at + Vector3(0.05, 0.0, sin(a) * rr)
		var u := _spawn("spearman", P, p)
		u.post_pos = u.global_position
		men.append(u)
	return men

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * gap, 0.0,
			float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	sm = main.selection_manager
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	var drown_push0: bool = _Opt.drown_push
	var drown_crowd0: bool = _Opt.drown_crowd
	_Opt.drown_push = true
	_Opt.drown_crowd = true
	AudioManager.sfx_trace = true
	# Площадка — на ПРЯМОМ участке русла (ТЗ 13.11.2026, вечер: русло дугой).
	# Стенд толкает строй строго по −X и судит кромку по X: на наклонном
	# участке берег идёт наискось, и «вода на 0.3 м западнее» уже не вода
	if main.has_method("river_dx"):
		var best: float = 1e9
		var zz: float = -112.0
		while zz <= -40.0:
			var sl: float = absf(float(main.river_dx(zz)))
			if sl < best:
				best = sl
				_z0 = zz
			zz += 1.0
	_bank = _find_bank(_z0)
	print("  площадка: кромка x=%.2f z=%.1f (ось русла %.2f), ручки push=%s crowd=%s, DROWN_PRESS_SEC=%.1f" % [
		_bank.x, _bank.z, main.river_x(_z0), str(_Opt.drown_push), str(_Opt.drown_crowd),
		Unit.DROWN_PRESS_SEC])
	main._clear_area_of_resources(_bank, 30.0)
	_purge_wild(_bank, 60.0, [])
	await pframes(5)
	verdict("A0 кромка найдена: суша у x, вода на 0.3 м западнее",
		not main.is_water(_bank.x, _bank.z) and main.is_water(_bank.x - 0.3, _bank.z)
			and not main.in_ford(_bank.z),
		"x=%.2f" % _bank.x)

	await _block_a()
	await _block_b()
	await _block_e()
	await _block_c()
	await _block_d()

	_Opt.drown_push = drown_push0
	_Opt.drown_crowd = drown_crowd0
	AudioManager.sfx_trace = false
	_finish()

## ── A. ТОЛЧОК ВРАГА У КРОМКИ ───────────────────────────────────────────────
func _block_a() -> void:
	print("\n── A. Толчок врага выталкивает в реку ──")
	var victim := _spawn("archer", P, _bank + Vector3(0.15, 0.0, 0.0))
	var pusher := _spawn("big_goblin", G, _bank + Vector3(1.2, 0.0, 0.0))
	victim.set_tick(false)
	pusher.set_tick(false)
	await pframes(3)
	var d0: int = Unit.drowned_total
	var p0: int = Unit.drown_by_push
	var s0: int = 0
	var fx = GameManager.ground_fx()
	if fx != null:
		s0 = int(fx.get("splash_spawned"))
	var c0: int = GameManager.corpses.spawned_total
	var a0: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	var dkey: String = victim._sfx_death()
	var dsnd0: int = int(AudioManager.sfx_trace_counts.get(dkey, 0))
	var row: int = victim._soa
	var diff: float = pusher._push_power() - victim._stand_power()
	verdict("A1 напор туши больше упора стрелка (толчок возможен)", diff > 0.0,
		"напор %.2f, упор %.2f" % [pusher._push_power(), victim._stand_power()])
	var pushes := 0
	while pushes < 8 and is_instance_valid(victim) and not victim.is_dead():
		pusher._apply_push(victim, Vector3(-1.0, 0.0, 0.0))
		pushes += 1
	await pframes(3)
	verdict("A2 жертва утонула (мертва)", not is_instance_valid(victim) or victim.is_dead(),
		"толчков %d" % pushes)
	verdict("A3 drowned_total +1", Unit.drowned_total == d0 + 1,
		"%d → %d" % [d0, Unit.drowned_total])
	verdict("A4 drown_by_push +1", Unit.drown_by_push == p0 + 1,
		"%d → %d" % [p0, Unit.drown_by_push])
	if fx != null:
		verdict("A5 всплеск заказан (GroundFX.splash_spawned +1)",
			int(fx.get("splash_spawned")) == s0 + 1,
			"%d → %d" % [s0, int(fx.get("splash_spawned"))])
	else:
		verdict("A5 всплеск заказан (GroundFX.splash_spawned +1)", false, "GroundFX нет в сцене")
	verdict("A6 звук water_splash заказан", int(AudioManager.sfx_trace_counts.get("water_splash", 0)) == a0 + 1,
		"%d → %d" % [a0, int(AudioManager.sfx_trace_counts.get("water_splash", 0))])
	verdict("A7 предсмертного стона нет (утонул молча)",
		int(AudioManager.sfx_trace_counts.get(dkey, 0)) == dsnd0,
		"%s %d → %d" % [dkey, dsnd0, int(AudioManager.sfx_trace_counts.get(dkey, 0))])
	verdict("A8 тела на поле нет", GameManager.corpses.spawned_total == c0,
		"тел %d → %d" % [c0, GameManager.corpses.spawned_total])
	verdict("A9 строка ядра снята (утонувший вне расчётов)",
		not is_instance_valid(victim) or victim._soa < 0,
		"строка была %d" % row)
	_kill_all([pusher])
	await pframes(3)

## ── B. ДАВЛЕНИЕ ТОЛПЫ СВОИХ ─────────────────────────────────────────────────
func _block_b() -> void:
	print("\n── B. Толпа своих у кромки: прижатых к воде топит давление ──")
	var d0: int = Unit.drowned_total
	var s0: int = GameManager.army.drowned_by_sep()
	# Прижатые к кромке: 6 своих в 0.5 м от воды; задние ряды, идущие на них,
	# изображает ПОЛЗУЩАЯ СТЕНА замороженных (шаг марша 0.03 м/кадр к воде,
	# не ближе 0.9 м от кромки) — так давление не рассасывается разведением
	var men: Array = []
	for i in range(6):
		men.append(_spawn("spearman", P, _bank + Vector3(0.35, 0.0, float(i) * 0.45 - 1.1)))
	var wall: Array = []
	for i in range(14):
		var w := _spawn("spearman", P, _bank + Vector3(1.6 + float(i / 7) * 0.45, 0.0, float(i % 7) * 0.45 - 1.35))
		w.set_tick(false)
		wall.append(w)
	await pframes(3)
	GameManager.army.wet_press_max_take()
	var t0: int = Unit.game_ms()
	var deadline: int = t0 + int(Unit.DROWN_PRESS_SEC * 1000.0) + 6000
	var first_ms: int = -1
	var guard := 0
	var pmax: float = 0.0
	var wall_lost: Dictionary = {}
	while Unit.game_ms() < deadline and guard < 2000:
		await pframes(1)
		guard += 1
		for w in wall:
			if not is_instance_valid(w):
				if not wall_lost.has(w):
					wall_lost[w] = true
					print("  B1: боец стены освобождён на %d мс (утонуло всего %d, давлением %d, упором %d)" % [
						Unit.game_ms() - t0, Unit.drowned_total, GameManager.army.drowned_by_sep(),
						GameManager.army.drowned_by_wade()])
				continue
			var wu := w as Unit
			if wu.is_dead():
				continue
			var gp: Vector3 = wu.global_position
			if gp.x - _bank.x > 0.25:
				gp.x -= 0.03
				wu.global_position = gp
				wu.sync_row()
		pmax = maxf(pmax, GameManager.army.wet_press_max_take())
		if first_ms < 0 and GameManager.army.drowned_by_sep() > s0:
			first_ms = Unit.game_ms() - t0
	var dn: int = GameManager.army.drowned_by_sep() - s0
	print("  B1 разбор: наибольшая поправка в воду %.3f м (порог %.3f = %.2f × %.3f)" % [
		pmax, GameManager.army._c.DrownHardFrac * Unit.SEP_MIN_DIST,
		GameManager.army._c.DrownHardFrac, Unit.SEP_MIN_DIST])
	verdict("B1 давлением толпы утонул хотя бы один", dn >= 1,
		"утонуло %d из 6 прижатых, первый через %d мс (порог %.1f с)" % [dn, first_ms, Unit.DROWN_PRESS_SEC])
	men.append_array(wall)
	verdict("B2 первый утонувший не раньше DROWN_PRESS_SEC",
		first_ms < 0 or first_ms >= int(Unit.DROWN_PRESS_SEC * 1000.0) - 60,
		"%d мс" % first_ms)
	verdict("B3 стена и дальние целы (тонут только прижатые к воде)", dn <= 6,
		"утонуло %d" % dn)
	verdict("B4 drowned_total растёт на тех же", Unit.drowned_total - d0 == dn,
		"%d / %d" % [Unit.drowned_total - d0, dn])
	# Живые — на суше
	var wet := 0
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and main.is_water((u as Unit).global_position.x, (u as Unit).global_position.z):
			wet += 1
	verdict("B5 живых в воде нет", wet == 0, "в воде %d" % wet)
	_kill_all(men)
	await pframes(3)
	# B6-B7: настоящий приказ отряду на точку у кромки — стоящий у берега
	# строй НЕ тонет (мера риска для игрока)
	print("  B6: отряд 60 копейщиков ПКМ на точку в 1 м от кромки")
	var r: Array = _squad("spearman", P, _bank + Vector3(14.0, 0.0, 0.0), 60, 10, 0.6)
	var sq_men: Array = r[1]
	await pframes(5)
	var s1: int = GameManager.army.drowned_by_sep()
	sm.select_units(sq_men)
	sm.order_at_world(_bank + Vector3(1.0, 0.0, 0.0), false)
	sm.clear_selection()
	var t1: int = Unit.game_ms()
	guard = 0
	GameManager.army.wet_press_max_take()
	var pmax2: float = 0.0
	while Unit.game_ms() < t1 + 25000 and guard < 3000:
		await pframes(1)
		guard += 1
		pmax2 = maxf(pmax2, GameManager.army.wet_press_max_take())
	var dn2: int = GameManager.army.drowned_by_sep() - s1
	print("  B6 разбор: отряд дошёл, утонуло давлением %d из 60, живых %d, наибольшая поправка в воду %.3f м" % [
		dn2, _alive(sq_men), pmax2])
	verdict("B6 стоящий у берега отряд не тонет", dn2 == 0, "утонуло %d из 60" % dn2)
	var wet2 := 0
	for u in sq_men:
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and main.is_water((u as Unit).global_position.x, (u as Unit).global_position.z):
			wet2 += 1
	verdict("B7 после приказа живых в воде нет", wet2 == 0, "в воде %d" % wet2)
	_kill_all(sq_men)
	await pframes(3)
	# B8: угол брода — колонна марширует через брод вдоль его кромки, крайние
	# ряды прижаты к глубокой воде идущими сзади (сцена скриншотов 1:32)
	print("  B8: два отряда по 60 маршем через брод вдоль кромки (слоты за кромкой)")
	var ford: Vector3 = main.ford_point()
	var ez: float = ford.z + main.FORD_HALF - 2.0
	main._clear_area_of_resources(Vector3(ford.x, 0.0, ez), 45.0)
	_purge_wild(Vector3(ford.x, 0.0, ez), 70.0, [])
	var ra: Array = _squad("spearman", P, Vector3(ford.x + 30.0, 0.0, ez - 3.0), 60, 6, 0.6)
	var rb: Array = _squad("spearman", P, Vector3(ford.x + 30.0, 0.0, ez + 3.0), 60, 6, 0.6)
	var march: Array = []
	march.append_array(ra[1])
	march.append_array(rb[1])
	await pframes(5)
	var s2: int = GameManager.army.drowned_by_sep()
	sm.select_units(march)
	sm.order_at_world(Vector3(ford.x - 30.0, 0.0, ez), true)
	sm.clear_selection()
	var t2: int = Unit.game_ms()
	guard = 0
	GameManager.army.wet_press_max_take()
	var pmax3: float = 0.0
	var wet_rows_max: int = 0
	while Unit.game_ms() < t2 + 45000 and guard < 6000:
		await pframes(1)
		guard += 1
		pmax3 = maxf(pmax3, GameManager.army.wet_press_max_take())
		wet_rows_max = maxi(wet_rows_max, GameManager.army.wet_press_rows())
	var dn3: int = GameManager.army.drowned_by_sep() - s2
	var crossed := 0
	for u in march:
		if is_instance_valid(u) and not (u as Unit).is_dead() and (u as Unit).global_position.x < ford.x - 12.0:
			crossed += 1
	print("  B8 разбор: утонуло %d из 120, перешли %d, наибольшая поправка в воду %.3f м, строк с поправкой в воду за свип до %d" % [
		dn3, crossed, pmax3, wet_rows_max])
	verdict("B8 марш вдоль кромки брода: отряд в основном переходит", crossed >= 90,
		"перешли %d из 120, утонуло %d" % [crossed, dn3])
	verdict("B9 марш вдоль кромки брода: потери утоплением ≤ 15 %", dn3 <= 18,
		"утонуло %d" % dn3)
	_kill_all(march)
	await pframes(3)

## ── E. УПЁРСЯ В ВОДУ: шаг в реку, скольжение по берегу закрыто чужими телами ──
func _block_e() -> void:
	print("\n── E. Упёрся: шаг хочет в воду, вдоль берега — чужие тела ──")
	var d0: int = Unit.drowned_total
	var w0: int = GameManager.army.drowned_by_wade()
	var sep0: int = GameManager.army.drowned_by_sep()
	var at_edge: Vector3 = _bank + Vector3(0.01, 0.0, 0.0)   # шаг −0.03 — уже в воду
	var u := _spawn("spearman", P, at_edge)
	u.set_tick(false)
	# Чужие тела по трём сторонам (север, юг, восток) — замороженные гоблины
	var foes: Array = []
	for off in [Vector3(0.0, 0.0, 0.45), Vector3(0.0, 0.0, -0.45), Vector3(0.45, 0.0, 0.0),
			Vector3(0.45, 0.0, 0.45), Vector3(0.45, 0.0, -0.45), Vector3(0.0, 0.0, 0.9), Vector3(0.0, 0.0, -0.9)]:
		var f := _spawn("goblin_spearman", G, at_edge + off)
		f.set_tick(false)
		foes.append(f)
	await pframes(3)
	var t0: int = Unit.game_ms()
	var first_ms: int = -1
	var guard := 0
	var stuck_frames := 0
	var x0: float = u.global_position.x
	while Unit.game_ms() < t0 + int(Unit.DROWN_PRESS_SEC * 1000.0) + 3000 and guard < 1500:
		if is_instance_valid(u) and not u.is_dead() and u._soa >= 0:
			# Шаг «в реку» каждый физкадр — как у идущего по приказу через воду
			GameManager.queue_step(u._soa, -0.03, 0.0, 0)
		await pframes(1)
		guard += 1
		stuck_frames += GameManager.army.wade_stuck()
		if first_ms < 0 and GameManager.army.drowned_by_wade() > w0:
			first_ms = Unit.game_ms() - t0
	var dn: int = GameManager.army.drowned_by_wade() - w0
	print("  E разбор: кадров «упёрся» %d, утонуло %d, первый через %d мс" % [stuck_frames, dn, first_ms])
	verdict("E1 шаг в воду упёрся в чужие тела — ядро это видит (wade_stuck)", stuck_frames >= 60,
		"кадров %d" % stuck_frames)
	verdict("E2 упёршийся утонул", dn == 1, "утонуло %d" % dn)
	verdict("E3 не раньше DROWN_PRESS_SEC", first_ms < 0 or first_ms >= int(Unit.DROWN_PRESS_SEC * 1000.0) - 60,
		"%d мс" % first_ms)
	verdict("E4 drowned_total растёт на утонувших ядром (упором и давлением соседей)",
		Unit.drowned_total - d0 == GameManager.army.drowned_by_sep() - sep0,
		"всего %d, ядром %d (упором %d)" % [Unit.drowned_total - d0, GameManager.army.drowned_by_sep() - sep0, dn])
	# E5: тот же шаг БЕЗ чужих тел — скользит по берегу к броду, не тонет
	_kill_all(foes)
	await pframes(3)
	var u2 := _spawn("spearman", P, at_edge)
	u2.set_tick(false)
	await pframes(3)
	var w1: int = GameManager.army.drowned_by_wade()
	var z0: float = u2.global_position.z
	t0 = Unit.game_ms()
	guard = 0
	while Unit.game_ms() < t0 + int(Unit.DROWN_PRESS_SEC * 1000.0) + 2000 and guard < 1500:
		if is_instance_valid(u2) and not u2.is_dead() and u2._soa >= 0:
			GameManager.queue_step(u2._soa, -0.03, 0.0, 0)
		await pframes(1)
		guard += 1
	verdict("E5 без тел скользит вдоль берега и не тонет",
		is_instance_valid(u2) and not u2.is_dead() and GameManager.army.drowned_by_wade() == w1
			and absf(u2.global_position.z - z0) > 2.0,
		"сдвиг по z %.1f м, утонуло %d" % [(u2.global_position.z - z0) if is_instance_valid(u2) else 0.0,
			GameManager.army.drowned_by_wade() - w1])
	_kill_all([u2])
	await pframes(3)

## ── C. БРОД — СУША ─────────────────────────────────────────────────────────
func _block_c() -> void:
	print("\n── C. Та же толпа на броде — суша, никто не тонет ──")
	var ford: Vector3 = main.ford_point()
	main._clear_area_of_resources(ford, 30.0)
	_purge_wild(ford, 60.0, [])
	var d0: int = Unit.drowned_total
	var men: Array = _crowd(Vector3(ford.x, 0.0, ford.z), 40, 0.9)
	await pframes(3)
	var t0: int = Unit.game_ms()
	var guard := 0
	while Unit.game_ms() < t0 + int(Unit.DROWN_PRESS_SEC * 1000.0) + 4000 and guard < 2000:
		await pframes(1)
		guard += 1
	verdict("C1 на броде никто не утонул", Unit.drowned_total == d0,
		"утонуло %d" % (Unit.drowned_total - d0))
	_kill_all(men)
	await pframes(3)

## ── D. РУЧКИ СНЯТЫ ─────────────────────────────────────────────────────────
func _block_d() -> void:
	print("\n── D. Ручки drown_push/drown_crowd сняты — стоят стеной, как раньше ──")
	_Opt.drown_push = false
	_Opt.drown_crowd = false
	var d0: int = Unit.drowned_total
	var victim := _spawn("archer", P, _bank + Vector3(0.15, 0.0, 0.0))
	var pusher := _spawn("big_goblin", G, _bank + Vector3(1.2, 0.0, 0.0))
	victim.set_tick(false)
	pusher.set_tick(false)
	await pframes(3)
	for _i in range(8):
		pusher._apply_push(victim, Vector3(-1.0, 0.0, 0.0))
	await pframes(3)
	verdict("D1 без ручки толчок к воде жертву не топит и не двигает",
		is_instance_valid(victim) and not victim.is_dead()
			and not main.is_water(victim.global_position.x, victim.global_position.z),
		"x=%.2f (кромка %.2f)" % [victim.global_position.x, _bank.x])
	_kill_all([victim, pusher])
	var men: Array = _crowd(_bank + Vector3(0.45, 0.0, 0.0), 40, 0.9)
	await pframes(3)
	var t0: int = Unit.game_ms()
	var guard := 0
	while Unit.game_ms() < t0 + int(Unit.DROWN_PRESS_SEC * 1000.0) + 4000 and guard < 2000:
		await pframes(1)
		guard += 1
	verdict("D2 без ручки давление толпы никого не топит", Unit.drowned_total == d0,
		"утонуло %d" % (Unit.drowned_total - d0))
	_kill_all(men)
	await pframes(3)
	_Opt.drown_push = true
	_Opt.drown_crowd = true
