extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_forest_gap — ЛЕСНАЯ ЩЕЛЬ ШИРИНОЙ В СЕМЬ СТВОЛОВ (ТЗ 05.11.2026, п. 1)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: отряды упираются всей массой в углы лесных массивов, хвосты тянутся
## змейкой вдоль опушки, в узкий проход идут не по центру, а кучей к боку.
## Сцена: ровное поле, поперёк него лес-стена (FOREST_WALL, три ряда стволов)
## со щелью в GAP_TREES стволов посередине; три отряда копейщиков по 30
## (центральный и два фланговых в 14 м по бокам — им в щель идти наискось)
## получают Attack-Move на точку за стеной.
##   A  стена в маске ядра, щель проходима;
##   B  (ручка nav_pinch ВЫКЛ, справочно) — те же числа без правки;
##   C  (ручка ВКЛ): C1 нить отряда получила точки узкости; C2 все три
##      отряда дошли до цели за LIMIT_SEC; C3 отставших за стеной (хвост)
##      не больше TAIL_MAX бойцов; C4 поток в щели — по оси (|z| центра масс
##      бойцов в полосе стены ≤ GAP_AXIS_TOL); C5 хвост отряда (90-й
##      процентиль удаления от центра) у цели ≤ TAIL_P90.
## Запуск: godot --headless --path . res://qa_forest_gap/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")

const GAP_TREES := 7
const TREE_STEP := 2.2          ## шаг стволов в стене, м
const WALL_HALF := 26.0         ## стена по z от −WALL_HALF до +WALL_HALF
const START_DX := 38.0          ## отряды в START_DX м перед стеной
const GOAL_DX := 38.0           ## цель в GOAL_DX м за стеной
## Отряд 60 в 20 колонн — строй 16 м шириной, шире щели в 15 м (как в партии:
## 60-80 бойцов, разметка 2-3 эшелона)
const SQUAD_N := 60
const SQUAD_COLS := 20
const LIMIT_SEC := 90.0
const TAIL_MAX := 3
const TAIL_P90 := 10.0
const GAP_AXIS_TOL := 3.0

var main = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _c: Vector3 = Vector3.INF   ## центр стены (x — стена, z — ось щели)
var _gap_half: float = 0.0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 900 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_forest_gap: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

## ── ПЛОЩАДКА: прямоугольник hx×hz (полуразмеры) без воды, леса и построек ──
func _free_rect(cx: float, cz: float, hx: float, hz: float) -> bool:
	var x: float = cx - hx
	while x <= cx + hx:
		var z: float = cz - hz
		while z <= cz + hz:
			if not GameManager.is_passable(x, z) or GameManager.army.forest_at(x, z) \
					or GameManager.army.trunk_near(x, z, 3.0):
				return false
			z += 4.0
		x += 4.0
	return true

## Кандидаты — узлы сетки 8 м В ПОЛЕ КАРТЫ (ловушка «площадка за кромкой»:
## за границей is_passable отвечает «да», а бойцы туда не ходят), ближние к
## центру карты первыми
func _find_area(hx: float, hz: float) -> Vector3:
	var lx: float = float(GameManager.map_lim_x) - hx - 6.0
	var lz: float = float(GameManager.map_lim_z) - hz - 6.0
	var cands: Array = []
	var x: float = -lx
	while x <= lx:
		var z: float = -lz
		while z <= lz:
			cands.append(Vector3(x, absf(x) + absf(z), z))
			z += 8.0
		x += 8.0
	cands.sort_custom(func(a, b): return (a as Vector3).y < (b as Vector3).y)
	for c in cands:
		if _free_rect((c as Vector3).x, (c as Vector3).z, hx, hz):
			return Vector3((c as Vector3).x, GameManager.get_terrain_height((c as Vector3).x, (c as Vector3).z), (c as Vector3).z)
	return Vector3.INF

## Есть ли лес на отрезке оси z в полосе стены
func _forest_span(z0: float, z1: float) -> bool:
	var z: float = z0
	while z <= z1:
		if GameManager.army.forest_at(_c.x, _c.z + z):
			return true
		z += 0.5
	return false

## Стена леса поперёк оси x: стволы по z с шагом TREE_STEP, три ряда, щель
## |z| < gap_half. Настоящие деревья (Main._plant_tree) — ствол в реестре и
## круг в маске леса регистрирует сам ResourceNode
func _plant_wall() -> int:
	var n := 0
	_gap_half = float(GAP_TREES) * TREE_STEP * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in [-2.2, 0.0, 2.2]:
		# Ряд симметричен относительно оси: иначе щель выходила 17 м и кривая
		var z: float = -floorf(WALL_HALF / TREE_STEP) * TREE_STEP
		while z <= WALL_HALF:
			if absf(z) >= _gap_half + TREE_STEP * 0.5:
				var jx: float = rng.randf_range(-0.3, 0.3)
				var jz: float = rng.randf_range(-0.3, 0.3)
				main._plant_tree(Vector2(_c.x + row + jx, _c.z + z + jz), ResourceNode.FOREST_WALL, 1.0)
				n += 1
			z += TREE_STEP
	return n

func _mk(fac: int, kind: String, at: Vector3, n: int, cols: int) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	var scene: PackedScene = Building.PRELOAD_SCENES[kind]
	for i in range(n):
		var u: Unit = scene.instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(-float(i / cols) * 0.8, 0.0, (float(i % cols) - float(cols - 1) * 0.5) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		u.stance = "attack"
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _wipe(sids: Array) -> void:
	for sid in sids:
		for u in _members(int(sid)):
			(u as Unit).set_tick(false)
			(u as Unit).take_damage(99999.0, null)

func _centre(sid: int) -> Vector3:
	return GameManager._centroid_of(_members(sid))

func _p90_tail(sid: int) -> float:
	var c: Vector3 = _centre(sid)
	var ds: Array = []
	for u in _members(sid):
		var p: Vector3 = (u as Unit).global_position
		ds.append(Vector2(p.x - c.x, p.z - c.z).length())
	if ds.is_empty():
		return 0.0
	ds.sort()
	return float(ds[mini(ds.size() - 1, int(float(ds.size()) * 0.9))])

## Attack-Move отряда в точку: марш всем составом со сдвигом центра плюс учёт у
## командира [A] — тем же путём, что Dev Sandbox
func _attack_move(sid: int, dest: Vector3) -> void:
	var sm = main.selection_manager
	var sc = sm.squad_commander()
	var c: Vector3 = _centre(sid)
	var shift := Vector3(dest.x - c.x, 0.0, dest.z - c.z)
	var face: Vector3 = shift.normalized()
	sc._drop_defense({sid: true})
	for u in _members(sid):
		var p: Vector3 = (u as Unit).global_position + shift
		(u as Unit).command_move(GameManager.land_target(Vector3(p.x, 0.0, p.z)), false, face)
	sc._register_am({sid: true}, dest, false, true)

## Один прогон: три отряда через щель. Возвращает словарь показателей
func _pass_run(tag: String) -> Dictionary:
	var sids: Array = []
	var goals: Array = []
	for dz in [-14.0, 0.0, 14.0]:
		var at := Vector3(_c.x - START_DX, 0.0, _c.z + dz)
		sids.append(_mk(Constants.FACTION_PLAYER, "spearman", at, SQUAD_N, SQUAD_COLS))
		goals.append(Vector3(_c.x + GOAL_DX, 0.0, _c.z + dz))
	await pframes(10)
	var pinch0: int = GameManager.army.nav_pinches()
	for i in range(sids.size()):
		_attack_move(int(sids[i]), goals[i])
	var t0: float = Unit.game_sec
	var arrived: Array = [-1.0, -1.0, -1.0]
	var axis_sum := 0.0
	var axis_n := 0
	var jammed := 0          # боец-замеров «стоит у ствола, отряд ещё не дошёл»
	var cap: int = int(LIMIT_SEC * 120.0) + 60
	var all_in := false
	while Unit.game_sec - t0 < LIMIT_SEC and cap > 0 and not all_in:
		await pframes(15)
		cap -= 15
		all_in = true
		for i in range(sids.size()):
			var c: Vector3 = _centre(int(sids[i]))
			if arrived[i] < 0.0 and Vector2(c.x - goals[i].x, c.z - goals[i].z).length() <= 6.0:
				arrived[i] = Unit.game_sec - t0
			if arrived[i] < 0.0:
				all_in = false
			# Бойцы в полосе стены — их центр масс по z против оси щели;
			# стоящий у ствола до прихода отряда — «упёрся в дерево»
			for u in _members(int(sids[i])):
				var p: Vector3 = (u as Unit).global_position
				if absf(p.x - _c.x) < 3.5:
					axis_sum += p.z - _c.z
					axis_n += 1
				if arrived[i] < 0.0 and p.x < _c.x + 3.0 and not (u as Unit)._mv_moving \
						and GameManager.army.trunk_near(p.x, p.z, 1.8):
					jammed += 1
	# Хвост: кто остался перед стеной / в ней к концу срока
	var behind := 0
	var tails: Array = []
	var dump := 0
	for i in range(sids.size()):
		for u in _members(int(sids[i])):
			var p: Vector3 = (u as Unit).global_position
			if p.x < _c.x + 4.0:
				behind += 1
				if dump < 12:
					dump += 1
					print("    застрял: отряд %d, (%.1f, %.1f) от центра стены, состояние %d, идёт=%s, проходимо=%s, лес=%s, ствол<1.8=%s, цель хода (%.1f, %.1f)" % [
						i, p.x - _c.x, p.z - _c.z, (u as Unit).state, str((u as Unit)._mv_moving),
						str(GameManager.is_passable(p.x, p.z)), str(GameManager.army.forest_at(p.x, p.z)),
						str(GameManager.army.trunk_near(p.x, p.z, 1.8)),
						(u as Unit).move_target.x - _c.x, (u as Unit).move_target.z - _c.z])
		tails.append(_p90_tail(int(sids[i])))
	# Нить отряда от его стартового центра и разнос флангового бойца (lat ±5.5)
	var from_c := Vector3(_c.x - START_DX, 0.0, _c.z + 14.0)
	var goal_c := Vector3(_c.x + GOAL_DX, 0.0, _c.z + 14.0)
	var pts: PackedVector3Array = GameManager.nav_route(from_c, goal_c, 1.5, GameManager.SQUAD_ROUTE_HALF_W)
	var s := "    нить отряда 3: "
	for q in pts: s += "(%.1f, %.1f) " % [q.x - _c.x, q.z - _c.z]
	print(s)
	for lat in [Vector2(0.0, -5.5), Vector2(0.0, 5.5)]:
		var sp: PackedVector3Array = GameManager._nav_spread(from_c + Vector3(lat.x, 0.0, lat.y), pts, lat, 1.5)
		s = "    разнос lat %s: " % str(lat)
		for q in sp: s += "(%.1f, %.1f) " % [q.x - _c.x, q.z - _c.z]
		print(s)
	var r := {
		"arrived": arrived, "behind": behind, "tails": tails, "jammed": jammed,
		"axis": (axis_sum / float(axis_n)) if axis_n > 0 else 0.0, "axis_n": axis_n,
		"pinches": GameManager.army.nav_pinches() - pinch0,
		"elapsed": Unit.game_sec - t0,
	}
	print("  [%s] пришли за %s с; за стеной не прошли %d; хвост p90 %s м; ось щели %.2f м (замеров %d); упёрлись в стволы %d; точек узкости %d" % [
		tag, str(arrived), behind, str(tails), float(r["axis"]), axis_n, jammed, int(r["pinches"])])
	_wipe(sids)
	await pframes(20)
	return r

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander",
			"lair_director", "pig_boss_cmd", "autosave"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u):
			(u as Unit).set_tick(false)
	# Площадка: 95 × 60 м чистого поля
	_c = _find_area(48.0, 30.0)
	if _c == Vector3.INF:
		_c = _find_area(42.0, 26.0)
	if _c == Vector3.INF:
		verdict("A0 нашлась чистая площадка", false)
		_finish()
		return
	print("  площадка: центр стены %.1f, %.1f" % [_c.x, _c.z])
	var rebuilds0: int = GameManager.forest_nav_rebuilds
	var trees: int = _plant_wall()
	# Стена обязана дойти до сетки A* (отложенная пересборка _forest_nav_rebuild)
	var wait := 0
	while GameManager.forest_nav_rebuilds == rebuilds0 and wait < 600:
		await pframes(5)
		wait += 5
	await pframes(10)
	print("  посажено стволов: %d, щель ±%.1f м; зерно карты %d; пересборок сетки %d" % [
		trees, _gap_half, int(main.world_seed), GameManager.forest_nav_rebuilds - rebuilds0])
	var prof := "  профиль сетки поперёк щели (x=+1.1): "
	var zz := -12.0
	while zz <= 12.0:
		prof += "#" if not GameManager.army.nav_free(_c.x + 1.1, _c.z + zz) else "."
		zz += 1.0
	print(prof)
	verdict("A4 стена видна сетке A* (прямая сквозь стену мимо щели заперта)",
		GameManager.army.nav_line_blocked(_c.x - 10.0, _c.z + _gap_half + 6.0, _c.x + 10.0, _c.z + _gap_half + 6.0, 1.5))
	verdict("A1 стена в маске леса", _forest_span(_gap_half + 1.0, _gap_half + 8.0)
		and _forest_span(-_gap_half - 8.0, -_gap_half - 1.0))
	verdict("A2 щель проходима", not _forest_span(-_gap_half + 1.5, _gap_half - 1.5)
		and GameManager.is_passable(_c.x, _c.z))
	verdict("A3 прямая центра через щель свободна",
		not GameManager.army.nav_line_blocked(_c.x - START_DX, _c.z, _c.x + GOAL_DX, _c.z, 1.5))
	# ── B: без правки (справочно) ─────────────────────────────────────────────
	GameManager.army.set_nav_pinch(false)
	GameManager._nav_caches_drop()   # _nav_cache живёт 600 физкадров и отдал бы нить фазы B
	var b: Dictionary = await _pass_run("B без узкости")
	# ── C: с правкой ──────────────────────────────────────────────────────────
	GameManager.army.set_nav_pinch(true)
	GameManager._nav_caches_drop()
	var c: Dictionary = await _pass_run("C с узкостью")
	verdict("C1 нить получила точки узкости", int(c["pinches"]) > 0, "%d" % int(c["pinches"]))
	var all_arr := true
	for a in c["arrived"]:
		if float(a) < 0.0:
			all_arr = false
	verdict("C2 все три отряда дошли за %.0f с" % LIMIT_SEC, all_arr, str(c["arrived"]))
	verdict("C3 за стеной не осталось больше %d бойцов" % TAIL_MAX, int(c["behind"]) <= TAIL_MAX,
		"%d (без правки %d)" % [int(c["behind"]), int(b["behind"])])
	verdict("C4 поток в щели по оси (|z| ≤ %.1f м)" % GAP_AXIS_TOL, absf(float(c["axis"])) <= GAP_AXIS_TOL,
		"%.2f (без правки %.2f)" % [float(c["axis"]), float(b["axis"])])
	var worst := 0.0
	for t in c["tails"]:
		worst = maxf(worst, float(t))
	var worst_b := 0.0
	for t in b["tails"]:
		worst_b = maxf(worst_b, float(t))
	verdict("C5 хвост отряда у цели ≤ %.0f м" % TAIL_P90, worst <= TAIL_P90, "%.1f (без правки %.1f)" % [worst, worst_b])
	verdict("C6 упёрлись в стволы не больше, чем без правки", int(c["jammed"]) <= int(b["jammed"]),
		"%d против %d" % [int(c["jammed"]), int(b["jammed"])])
	_finish()
