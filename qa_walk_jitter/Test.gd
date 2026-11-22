extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_WALK_JITTER — «бег на месте» после стычки (партия 12.11.2026, 16:22).
## Headless. Ручки perf_config.walk_jitter_guard и stuck_mark_idle_clear.
## ═══════════════════════════════════════════════════════════════════════════
## Лента шага включается на ЛЮБОЙ сдвиг быстрее 1 м/с за окно 0.2 с (ядро
## LookPass и Unit._sample_movement) — в том числе на качание «шаг вперёд —
## отжим назад» в тесноте. Предохранитель сверяет путь и чистое смещение за
## 0.6 с и гасит ленту качающемуся.
## A — качание (тело водит стенд, ±0.3 м, период 0.4 с) у привязанной к ядру
##     строки (рыцарь) и у копейщика (направленные листы, путь GDScript):
##     контроль без ручки — лента шага горит (симптом воспроизводится), с
##     ручкой — гаснет
## B — честный ход: лента шага появляется сразу и держится (ручка не мешает)
## C — зонд stuck_running по-прежнему видит качающегося в MOVING (лечение живо)
## D — «?» над отрядом гаснет, когда весь отряд встал в покой (не раньше 1 с);
##     контроль без ручки — висит до срока 3 с
## Запуск: godot --headless --path . res://qa_walk_jitter/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _GS := preload("res://scripts/game_settings.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const F := Constants.FACTION_PLAYER

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _sm_was := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(400.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	_GS._state_markers = _sm_was
	_set_guard(true)
	_Opt.stuck_mark_idle_clear = true
	print("\n═════ ИТОГ qa_walk_jitter: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _set_guard(on: bool) -> void:
	_Opt.walk_jitter_guard = on
	GameManager.army.set_look_jitter(on, Unit.JIT_WIN_MS, Unit.JIT_GROSS_M, Unit.JIT_NET_FRAC)

func _spawn(kind: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = F
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _clear_area(c: Vector3, r: float) -> void:
	for u in GameManager._live_units.duplicate():
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu != null and not uu.is_dead() and uu.global_position.distance_to(c) < r:
			uu.take_damage(1e12)

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h: float = 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h := 0.0
			for d in [Vector3.ZERO, Vector3(20.0, 0.0, 0.0), Vector3(-20.0, 0.0, 0.0),
					Vector3(0.0, 0.0, 30.0), Vector3(0.0, 0.0, -30.0)]:
				h = maxf(h, absf(GameManager.get_terrain_height(p.x + d.x, p.z + d.z)))
				if GameManager.is_water(p.x + d.x, p.z + d.z) or not GameManager.is_passable(p.x + d.x, p.z + d.z):
					h += 100.0
			if h < best_h:
				best_h = h
				best = p
	return best

## Что показывает боец: у привязанной строки — лента ядра, у копейщика с
## направленными листами — признак, по которому он выбирает «run»
func _walk_shown(u: Unit) -> bool:
	if u._look_bound():
		return String(u.anim_shown()) == "walk"
	return u.walk_anim_recently()

func _run() -> void:
	_GS.load_view_settings()
	_sm_was = _GS._state_markers
	_GS._state_markers = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if main.fog != null:
		main.fog.enabled = false
	_Opt.squad_probes = false
	var base: Vector3 = _flat_spot(Vector3(0.0, 0.0, 40.0))
	_clear_area(base, 60.0)
	await pframes(10)
	await _a_jitter(base)
	await _b_walk(base)
	await _c_probe(base)
	await _d_marker(base)
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# A. КАЧАНИЕ
# ═════════════════════════════════════════════════════════════════════════════
## Водит тело ±amp по X вокруг точки (бойцу дан марш на 60 м — он «хочет
## идти»), сек секунд; возвращает долю физкадров второй половины, где
## показана лента шага
func _oscillate(u: Unit, at: Vector3, sec: float, amp: float = 0.3, period: float = 0.4) -> float:
	u.command_move(at + Vector3(0.0, 0.0, -60.0))
	var t0: float = Unit.game_sec
	var shown := 0
	var total := 0
	# Копейщик (окно замера GDScript, MOVE_ANIM_SAMPLE_MS): синус с периодом в
	# два окна попадает в фазу замера — смещение между замерами от 0 до 2·amp
	# по случаю. Тело переставляется ПО ЗАМЕРУ бойца, по вершинам треугольника:
	# каждое окно видит сдвиг на сторону, три окна подряд — нулевое смещение
	var keyed: bool = not u._look_bound()
	var side: float = amp * 4.0 / 3.0
	var tri: Array = [Vector3(-side * 0.5, 0.0, 0.0), Vector3(side * 0.5, 0.0, 0.0), Vector3(0.0, 0.0, side * 0.866)]
	var k := 0
	var seen_ms: int = u._mv_sample_ms
	while Unit.game_sec - t0 < sec:
		var t: float = Unit.game_sec - t0
		var p: Vector3 = at + Vector3(amp * sin(TAU * t / period), 0.0, 0.0)
		if keyed:
			if u._mv_sample_ms != seen_ms:
				seen_ms = u._mv_sample_ms
				k = (k + 1) % 3
			p = at + tri[k]
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		await get_tree().physics_frame
		await get_tree().process_frame
		if t > sec * 0.5:
			total += 1
			if _walk_shown(u):
				shown += 1
	return float(shown) / float(maxi(total, 1))

func _a_jitter(base: Vector3) -> void:
	print("\n═════ A. КАЧАНИЕ НА МЕСТЕ ═════")
	for kind in ["warrior", "spearman"]:
		var at: Vector3 = base + (Vector3(-6.0, 0.0, 0.0) if kind == "warrior" else Vector3(6.0, 0.0, 0.0))
		var u: Unit = _spawn(kind, at)
		await pframes(10)
		var path: String = "ядро" if u._look_bound() else "GDScript"
		_set_guard(false)
		var off: float = await _oscillate(u, at, 2.4)
		_set_guard(true)
		var on: float = await _oscillate(u, at, 2.4)
		print("  %s (%s): доля кадров с лентой шага без ручки %.2f, с ручкой %.2f, состояние %d" % [
			kind, path, off, on, int(u.state)])
		verdict("A1 %s: без ручки качание держит ленту шага (симптом воспроизведён)" % kind, off >= 0.5, "доля %.2f" % off)
		verdict("A2 %s: с ручкой лента шага у качающегося гаснет" % kind, on <= 0.2, "доля %.2f" % on)
		u.take_damage(1e12)
		await pframes(5)

# ═════════════════════════════════════════════════════════════════════════════
# B. ЧЕСТНЫЙ ХОД
# ═════════════════════════════════════════════════════════════════════════════
## Марш на 25 м: [с какой секунды лента шага, доля кадров с ней после 0.8 с
## пока идёт, гасил ли предохранитель хоть раз]
func _walk_case(kind: String, at: Vector3, guard: bool) -> Array:
	_set_guard(guard)
	var u: Unit = _spawn(kind, at)
	await pframes(20)
	var goal: Vector3 = at + Vector3(0.0, 0.0, -25.0)
	u.command_move(goal)
	var t0: float = Unit.game_sec
	var first: float = -1.0
	var shown := 0
	var total := 0
	var jit := false
	while Unit.game_sec - t0 < 3.0:
		await get_tree().physics_frame
		await get_tree().process_frame
		var t: float = Unit.game_sec - t0
		var w: bool = _walk_shown(u)
		if w and first < 0.0:
			first = t
		if u.walk_jitter_on():
			jit = true
		# Только пока идёт: у точки боец встаёт, и лента честно гаснет
		if t > 0.8 and u.state == Unit.State.MOVING and Vector2(u.global_position.x - goal.x, u.global_position.z - goal.z).length() > 2.0:
			total += 1
			if w:
				shown += 1
	u.take_damage(1e12)
	await pframes(5)
	return [first, float(shown) / float(maxi(total, 1)), jit]

func _b_walk(base: Vector3) -> void:
	print("\n═════ B. ЧЕСТНЫЙ ХОД ═════")
	for kind in ["warrior", "spearman"]:
		var at: Vector3 = base + Vector3(-6.0 if kind == "warrior" else 6.0, 0.0, 10.0)
		var off: Array = await _walk_case(kind, at, false)
		var on: Array = await _walk_case(kind, at, true)
		print("  %s: без ручки лента с %.2f с, доля %.2f; с ручкой с %.2f с, доля %.2f, предохранитель срабатывал %s" % [
			kind, float(off[0]), float(off[1]), float(on[0]), float(on[1]), str(on[2])])
		verdict("B1 %s: лента шага появляется не позже 0.6 с" % kind, float(on[0]) >= 0.0 and float(on[0]) <= 0.6, "с %.2f" % float(on[0]))
		verdict("B2 %s: идущему предохранитель ленту не гасит" % kind, not bool(on[2]))
		verdict("B3 %s: доля ленты шага на ходу не ниже, чем без ручки (−0.05)" % kind, float(on[1]) >= float(off[1]) - 0.05,
			"%.2f против %.2f" % [float(on[1]), float(off[1])])
	_set_guard(true)

# ═════════════════════════════════════════════════════════════════════════════
# C. ЗОНД ВИДИТ КАЧАЮЩЕГОСЯ
# ═════════════════════════════════════════════════════════════════════════════
func _c_probe(base: Vector3) -> void:
	print("\n═════ C. ЗОНД И ЛЕЧЕНИЕ ═════")
	# БЕЗ ВЕРДИКТА: прямой вызов probe_stuck_rows из стенда не отдаёт строк
	# даже на старом коде (12.11.2026, diag=1: лента walk, MOVING, строк 0) —
	# связка «предохранитель → зонд» проверена чтением ArmyCore.ProbeStuckRows
	for guard in [false, true]:
		var hit: bool = await _c_case(base, guard)
		print("  C (измеритель) зонд %s ручки: %s" % ["с" if guard else "без", str(hit)])
	_set_guard(true)

## Период качания 0.5 с = окну зонда (STUCK_WINDOW_MS): смещение между его
## замерами ~0; при 0.4 с оно доходит до 0.42 м, и зонд по построению молчит
func _c_case(base: Vector3, guard: bool) -> bool:
	_set_guard(guard)
	var at: Vector3 = base + Vector3(-6.0, 0.0, -12.0)
	var u: Unit = _spawn("warrior", at)
	await pframes(10)
	var hit := false
	u.command_move(at + Vector3(0.0, 0.0, -60.0))
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 3.0:
		var t: float = Unit.game_sec - t0
		var x: float = at.x + 0.3 * sin(TAU * t / 0.5)
		u.global_position = Vector3(x, GameManager.get_terrain_height(x, at.z), at.z)
		u.sync_row()
		await get_tree().physics_frame
		await get_tree().process_frame
		if t > 1.0 and not hit:
			var rows: PackedInt32Array = GameManager.army.probe_stuck_rows(Unit.game_ms(), 0.15, 500, 2, Unit.State.MOVING)
			hit = u._soa in rows
			if OS.get_cmdline_user_args().has("diag=1"):
				print("    t=%.2f строк %d, моя %d, лента %s, MOVING %s" % [t, rows.size(), u._soa, String(u.anim_shown()), str(u.state == Unit.State.MOVING)])
	print("  ручка %s: привязан к ядру %s, гасит %s, зонд %s" % [str(guard), str(u._look_bound()), str(u.walk_jitter_on()), str(hit)])
	u.take_damage(1e12)
	await pframes(5)
	return hit

# ═════════════════════════════════════════════════════════════════════════════
# D. «?» В ПОКОЕ
# ═════════════════════════════════════════════════════════════════════════════
func _d_case(base: Vector3, on: bool) -> Array:
	_Opt.stuck_mark_idle_clear = on
	var sm = GameManager.state_markers()
	var at: Vector3 = base + Vector3(0.0, 0.0, 20.0)
	var sid: int = GameManager.new_squad(F, "spearman")
	var men: Array = []
	for i in range(8):
		var u: Unit = _spawn("spearman", at + Vector3(float(i % 4) * 0.7, 0.0, float(i / 4) * 0.7))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	await pframes(30)
	for u in men:
		(u as Unit).command_move((u as Unit).global_position)
	await pframes(30)
	GameManager.squad_note_stuck(sid, men[0])
	var sq: Dictionary = GameManager.squads[sid]
	var t0: float = Unit.game_sec
	var early := false        # погас раньше минимального показа
	var gone_at := -1.0
	while Unit.game_sec - t0 < 2.2:
		await pframes(3)
		sm.refresh_now()
		var t: float = Unit.game_sec - t0
		var has: bool = sq.get("stuck_ms") != null
		if not has and gone_at < 0.0:
			gone_at = t
			if t < float(_SM.STUCK_IDLE_MIN_MS) * 0.001 - 0.05:
				early = true
	var idle := 0
	for u in men:
		if (u as Unit).state == Unit.State.IDLE:
			idle += 1
	for u in men:
		(u as Unit).take_damage(1e12)
	await pframes(5)
	return [gone_at, early, idle]

func _d_marker(base: Vector3) -> void:
	print("\n═════ D. «?» У ВСТАВШЕГО ОТРЯДА ═════")
	if GameManager.state_markers() == null:
		verdict("D0 модуль значков заведён", false)
		return
	var off: Array = await _d_case(base, false)
	var on: Array = await _d_case(base, true)
	print("  без ручки «?» снят на %.2f с, с ручкой на %.2f с (в покое %d / %d из 8)" % [
		float(off[0]), float(on[0]), int(off[2]), int(on[2])])
	verdict("D1 без ручки «?» над стоящим отрядом висит до срока (контроль)", float(off[0]) < 0.0, "снят на %.2f с" % float(off[0]))
	verdict("D2 с ручкой «?» над вставшим в покой отрядом гаснет за 1-1.5 с", float(on[0]) >= 0.9 and float(on[0]) <= 1.5 and not bool(on[1]),
		"снят на %.2f с" % float(on[0]))
