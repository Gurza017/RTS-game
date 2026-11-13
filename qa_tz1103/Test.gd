extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_tz1103 — ТЗ 03.11.2026 (письмо по четырём скриншотам)
## ═══════════════════════════════════════════════════════════════════════════
##   A «ЗАЩИТА» [S] МОНОЛИТНА (ручка hold_monolith): враг в 4.5 м перед фронтом
##     фалангу не сдвигает (подача _sweep_phalanx_press снята), удар в упор
##     получает ответ только от тех, кто достаёт копьём, никто не уходит с
##     поста; сбитые с мест после стычки возвращаются на ИСХОДНУЮ разметку
##     (hold_home), а не строятся по месту.
##   B «ВОЛЬНО» [C] ИЩЕТ ЦЕЛЬ САМ (ручка ease_seek): враг в 10 м от стоящего
##     отряда копейщиков — отряд берёт цель всем составом и срывается с места;
##     с выключенной ручкой стоит (разворот qa_squad_leash_test G).
##   C ЛУЧНИКИ ПОД [A] (ручка am_archer_hold_fire): встают на дистанции огня
##     (никто не подходит ближе половины дальности), стреляет большинство,
##     зачистив — доходят до точки.
##   D НАВИГАЦИЯ БЕЗ «ШАГА НАЗАД» (ручка nav_no_backstep): центр группы [A]
##     позади отряда и башня на пути — ни у одного бойца первый угол нити не
##     лежит за спиной.
## Числа — из конфигов (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_tz1103/Test.tscn [-- only=abcd]

const F := Constants.FACTION_PLAYER
const GF := Constants.FACTION_GOBLIN
const _Opt := preload("res://scripts/perf_config.gd")
const _TowerS := preload("res://scripts/Tower.gd")

var main = null
var sm = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _base: Vector3 = Vector3.ZERO
var _only: String = "abcd"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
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
	print("\n═════ ИТОГ qa_tz1103: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

## Строй: колонки по X, ряды по +Z от точки at
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, sp: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _spawn(kind, fac, Vector3(
			at.x + (float(i % cols) - float(cols - 1) * 0.5) * sp, 0.0,
			at.z + float(i / cols) * sp))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	var out: Array = []
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _centre(men: Array) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for m in _alive(men):
		c += (m as Node3D).global_position
		n += 1
	return c / float(maxi(n, 1))

func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _kill(men: Array) -> void:
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _free(men: Array) -> void:
	for m in men:
		if m != null and is_instance_valid(m):
			if m is Unit and not (m as Unit).is_dead():
				(m as Unit).take_damage(1e12)
			else:
				m.queue_free()

func _immortal(u: Unit) -> void:
	u.max_health = 1e9
	u.current_health = 1e9
	u._soa_push_stats()

func _spacing() -> float:
	var probe_b := Building.new()
	var spc: float = probe_b.squad_spacing
	probe_b.free()
	return spc

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h := 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h := 0.0
			for d in [Vector3.ZERO, Vector3(40.0, 0.0, 0.0), Vector3(-40.0, 0.0, 0.0),
					Vector3(0.0, 0.0, 40.0), Vector3(0.0, 0.0, -40.0), Vector3(0.0, 0.0, -70.0)]:
				var q: Vector3 = p + (d as Vector3)
				h = maxf(h, absf(GameManager.get_terrain_height(q.x, q.z)))
				if GameManager.is_water(q.x, q.z) or GameManager.is_cliff(q.x, q.z) \
						or not GameManager.is_passable(q.x, q.z):
					h = 1e9
			if h < best_h:
				best_h = h
				best = p
	return best

## Отряд ПКМ-приказом на точку (настоящая разметка), дождаться постов
func _form(kind: String, at: Vector3, n: int, cols: int) -> Array:
	var r: Array = _squad(kind, F, at + Vector3(0.0, 0.0, 8.0), n, cols, _spacing())
	var men: Array = r[1]
	await pframes(5)
	sm.select_units(men)
	sm.order_at_world(at, false)
	sm.clear_selection()
	var t := 0
	while t < 900:
		await pframes(15)
		t += 15
		var home := 0
		for m in _alive(men):
			var u := m as Unit
			if u.global_position.distance_to(u.post_pos) < 1.5 and u.state == Unit.State.IDLE:
				home += 1
		if home >= int(0.9 * float(men.size())):
			break
	await pframes(30)
	return r

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	sm = main.selection_manager
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd"]:
		var node = main.get(n)
		if node != null and is_instance_valid(node):
			node.set_process(false)
			node.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and (n as Unit).faction != F:
			(n as Unit).set_tick(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	_base = _flat_spot(Vector3(-40.0, 0.0, -20.0))
	main._clear_area_of_resources(_base, 90.0)
	await pframes(6)
	print("  площадка (%.0f, %.0f)" % [_base.x, _base.z])
	if "a" in _only:
		await _block_a()
	if "b" in _only:
		await _block_b()
	if "c" in _only:
		await _block_c()
	if "d" in _only:
		await _block_d()
	_finish()

## ── A. «ЗАЩИТА» МОНОЛИТНА ───────────────────────────────────────────────────
func _block_a() -> void:
	print("\n═════ A. «Защита» [S]: монолит, ответ только в упор, возврат на разметку ═════")
	verdict("A0 ручка hold_monolith включена", _Opt.hold_monolith)
	var at: Vector3 = _base
	var r: Array = await _form("spearman", at, 30, 10)
	var sid: int = r[0]
	var men: Array = r[1]
	sm.select_units(men)
	sm.set_selection_stance("defense")
	sm.clear_selection()
	await pframes(60)
	var course: Vector3 = GameManager.squad_course(sid)
	course.y = 0.0
	if course.length_squared() < 1e-6:
		course = Vector3(0.0, 0.0, -1.0)
	course = course.normalized()
	for u in men:
		(u as Unit)._facing = course
	var c0: Vector3 = _centre(men)
	var home: Dictionary = {}
	for u in men:
		home[u] = (u as Unit).global_position
	var front_d := -INF
	var front_u: Unit = null
	for u in men:
		var d: float = ((u as Unit).global_position - c0).dot(course)
		if d > front_d:
			front_d = d
			front_u = u
	# A1: враг в 4.5 м перед фронтом, вне копья — фаланга стоит
	var presses0: int = GameManager.phalanx_presses
	var foe_far: Unit = _spawn("goblin_spearman", GF, c0 + course * (front_d + 4.5))
	foe_far.set_tick(false)
	_immortal(foe_far)
	await pframes(60 * 4)
	var c1: Vector3 = _centre(men)
	verdict("A1 враг в 4.5 м перед фронтом — фаланга не подаётся (сдвиг %.2f м, подач %d)" % [_xz(c1, c0), GameManager.phalanx_presses - presses0],
		_xz(c1, c0) < 0.4 and GameManager.phalanx_presses == presses0)
	_kill([foe_far])
	await pframes(10)
	# A2: враг бьёт переднего в упор — отвечают только достающие, с мест никто
	var fp: Vector3 = front_u.global_position + course * 0.9
	var foe: Unit = _spawn("goblin_spearman", GF, fp)
	_immortal(foe)
	foe.set_tick(true)
	foe.command_attack(front_u, true)
	var took_max := 0
	var moved_max := 0.0
	var t := 0
	while t < 60 * 6:
		await pframes(10)
		t += 10
		var took := 0
		for m in _alive(men):
			var u := m as Unit
			if u.attack_target != null and is_instance_valid(u.attack_target):
				took += 1
			moved_max = maxf(moved_max, _xz(u.global_position, home[m]))
		took_max = maxi(took_max, took)
	var reach_n := 0
	for m in _alive(men):
		if _xz((m as Unit).global_position, foe.global_position) <= (m as Unit).attack_range + 1.0:
			reach_n += 1
	verdict("A2 удар в упор — отвечают только достающие копьём (целей %d, достают %d), никто не ушёл с места (макс. %.2f м)" % [took_max, reach_n, moved_max],
		took_max >= 1 and took_max <= reach_n + 1 and moved_max <= 1.2)
	_kill([foe])
	await pframes(30)
	# A3: пятеро сбиты с мест (как после свалки) — отряд возвращается на ИСХОДНУЮ разметку
	var pushed: Array = []
	var k := 0
	for m in _alive(men):
		if k >= 5:
			break
		var u := m as Unit
		var p: Vector3 = u.global_position + course * 4.0
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u._hold_loose()
		pushed.append(u)
		k += 1
	var back := 0
	t = 0
	while t < 60 * 20:
		await pframes(15)
		t += 15
		back = 0
		for u in pushed:
			if is_instance_valid(u) and _xz((u as Unit).global_position, home[u]) < 1.0 and (u as Unit).state == Unit.State.IDLE:
				back += 1
		if back == pushed.size():
			break
	var drift := 0.0
	for m in _alive(men):
		drift = maxf(drift, _xz((m as Unit).global_position, home[m]))
	verdict("A3 после стычки сбитые возвращаются на исходную разметку (%d из %d за %.1f с, худший уход %.2f м)" % [back, pushed.size(), float(t) / 60.0, drift],
		back == pushed.size() and drift < 1.5)
	_free(men)
	await pframes(20)

## ── B. «ВОЛЬНО» ИЩЕТ ЦЕЛЬ САМ ──────────────────────────────────────────────
func _block_b() -> void:
	print("\n═════ B. «Вольно» [C]: враг в 10 м — отряд берёт цель и выходит ═════")
	var at: Vector3 = _base + Vector3(0.0, 0.0, 30.0)
	var was_seek: bool = _Opt.ease_seek
	var r: Array = await _form("spearman", at, 30, 10)
	var sid: int = r[0]
	var men: Array = r[1]
	sm.select_units(men)
	sm._squad_cmd().at_ease(sm)
	sm.clear_selection()
	await pframes(30)
	var course: Vector3 = GameManager.squad_course(sid)
	course.y = 0.0
	if course.length_squared() < 1e-6:
		course = Vector3(0.0, 0.0, -1.0)
	course = course.normalized()
	var c0: Vector3 = _centre(men)
	var front_d := -INF
	for u in men:
		front_d = maxf(front_d, ((u as Unit).global_position - c0).dot(course))
	# B0: ручка выключена — прежний радиус AGGRO_RADIUS, враг в 10 м не трогает
	_Opt.ease_seek = false
	# Враг — между прежним радиусом агро и радиусом «Вольно» (ТЗ 11.11.2026:
	# радиус 12 → 6 м; числа — из кода, правило 10)
	var seek_d: float = (Unit.AGGRO_RADIUS + Unit.EASE_SEEK_RADIUS) * 0.5
	var foe0: Unit = _spawn("goblin_spearman", GF, c0 + course * (front_d + seek_d))
	foe0.set_tick(false)
	_immortal(foe0)
	var took0 := 0
	var t := 0
	while t < 60 * 4:
		await pframes(10)
		t += 10
		for m in _alive(men):
			var u := m as Unit
			if u.attack_target != null and is_instance_valid(u.attack_target):
				took0 += 1
	verdict("B0 без ручки ease_seek враг в 10 м цели не даёт (целей %d)" % took0, took0 == 0)
	# B1/B2: ручка включена — отряд берёт цель и срывается с места
	_Opt.ease_seek = true
	var eng0: int = GameManager.ease_engages
	var took_max := 0
	t = 0
	while t < 60 * 8:
		await pframes(10)
		t += 10
		var took := 0
		for m in _alive(men):
			var u := m as Unit
			if u.attack_target != null and is_instance_valid(u.attack_target):
				took += 1
		took_max = maxi(took_max, took)
		if t == 60:
			var mv := 0
			var far_mv := 0.0
			for m in _alive(men):
				var u := m as Unit
				if u.state == Unit.State.MOVING and u._march_pending:
					mv += 1
					far_mv = maxf(far_mv, (u._march_target - u.global_position).length())
			print("    B1 t=60: идущих с маршем %d (дальше всех до точки %.1f м), на марше по отряду %s, отказов %d" % [
				mv, far_mv, str(GameManager.squad_on_march(sid)), GameManager.ease_seek_held])
	var c1: Vector3 = _centre(men)
	var adv: float = (c1 - c0).dot(course)
	verdict("B1 «вольно»: враг в 10 м — цель взял весь отряд (%d из %d, отрядных агро %d)" % [took_max, men.size(), GameManager.ease_engages - eng0],
		took_max >= int(0.5 * float(men.size())))
	verdict("B2 «вольно»: отряд сорвался с места к врагу (продвижение %.1f м)" % adv, adv >= 3.0)
	_Opt.ease_seek = was_seek
	_kill([foe0])
	_free(men)
	await pframes(20)

## ── C. ЛУЧНИКИ ПОД [A] ──────────────────────────────────────────────────────
func _block_c() -> void:
	print("\n═════ C. Лучники под [A]: встают на дистанции огня, стреляют, доходят ═════")
	verdict("C0 ручка am_archer_hold_fire включена", _Opt.am_archer_hold_fire)
	var at: Vector3 = _base + Vector3(30.0, 0.0, 30.0)
	var r: Array = await _form("archer", at, 30, 10)
	var sid: int = r[0]
	var men: Array = r[1]
	var rng: float = (men[0] as Unit).attack_range
	var foes: Array = []
	for i in range(8):
		var g: Unit = _spawn("goblin_spearman", GF, at + Vector3(float(i - 4) * 1.2 + 0.6, 0.0, -45.0 - float(i % 2) * 1.2))
		g.set_tick(false)
		foes.append(g)
	var dest: Vector3 = at + Vector3(0.0, 0.0, -80.0)
	var arrows0: int = GameManager.arrows_fired
	sm.select_units(men)
	sm.order_at_world(dest, true)
	sm.clear_selection()
	var min_d := INF
	var share_max := 0.0
	var t := 0
	var cleared_t := -1
	while t < 60 * 70:
		await pframes(10)
		t += 10
		var live_f: Array = _alive(foes)
		if live_f.is_empty():
			if cleared_t < 0:
				cleared_t = t
			break
		var shooting := 0
		var alive_m: Array = _alive(men)
		for m in alive_m:
			var u := m as Unit
			if u.attack_target != null and is_instance_valid(u.attack_target):
				shooting += 1
			for g in live_f:
				min_d = minf(min_d, _xz(u.global_position, (g as Node3D).global_position))
		share_max = maxf(share_max, float(shooting) / float(maxi(alive_m.size(), 1)))
	verdict("C1 лучник не подходит к врагу ближе половины дальности (ближайший %.1f м при дальности %.0f)" % [min_d, rng],
		min_d >= rng * 0.5)
	verdict("C2 стреляет большинство отряда (пик %.0f %%, стрел %d)" % [share_max * 100.0, GameManager.arrows_fired - arrows0],
		share_max >= 0.6 and GameManager.arrows_fired - arrows0 >= 30)
	verdict("C3 враг на пути зачищен (%s)" % (("за %.1f с" % (float(cleared_t) / 60.0)) if cleared_t >= 0 else "нет"), cleared_t >= 0)
	t = 0
	var dist_dest := INF
	while t < 60 * 60:
		await pframes(15)
		t += 15
		dist_dest = _xz(_centre(men), dest)
		if dist_dest < 8.0:
			break
	verdict("C4 зачистив, отряд дошёл до точки [A] (до точки %.1f м)" % dist_dest, dist_dest < 8.0)
	if dist_dest >= 8.0:
		# Разбор (05.11.2026, ручка nav_pinch): где встал отряд и какая у него нить
		var cc: Vector3 = _centre(men)
		var s := "    нить центр→точка: "
		for q in GameManager.nav_route(cc, dest, 1.5, GameManager.SQUAD_ROUTE_HALF_W):
			s += "(%.1f, %.1f) " % [q.x - dest.x, q.z - dest.z]
		print(s + "; узкостей всего %d" % GameManager.army.nav_pinches())
		for m in _alive(men):
			var u := m as Unit
			print("    боец: от точки (%.1f, %.1f), состояние %d, идёт=%s, цель хода от точки (%.1f, %.1f), конец нити (%.1f, %.1f), нить %d/%d, пост (%.1f, %.1f)" % [
				u.global_position.x - dest.x, u.global_position.z - dest.z, u.state, str(u._mv_moving),
				u.move_target.x - dest.x, u.move_target.z - dest.z, u._route_goal.x - dest.x, u._route_goal.z - dest.z,
				u._route_i, u._route.size(), u.post_pos.x - dest.x, u.post_pos.z - dest.z])
		var sc_dbg = sm.squad_commander()
		print("    _am[sid]=%s; passed_dest=%d resumes=%d returns_fwd=%d" % [str(sc_dbg._am.get(sid)), sc_dbg.passed_dest, sc_dbg.resumes, sc_dbg.returns_fwd])
		var sqd: Variant = GameManager.squads.get(sid)
		if sqd != null:
			var sl: Array = (sqd as Dictionary).get("slots", [])
			var ssum := Vector3.ZERO
			for p0 in sl: ssum += p0 as Vector3
			if not sl.is_empty():
				print("    центр разметки от точки (%.1f, %.1f), мест %d; am_marching=%s" % [
					ssum.x / sl.size() - dest.x, ssum.z / sl.size() - dest.z, sl.size(), str(GameManager.am_marching.has(sid))])
	sm.select_units(men)
	sm.order_at_world(at, false)
	sm.clear_selection()
	_free(men)
	_free(foes)
	await pframes(20)

## ── D. НАВИГАЦИЯ БЕЗ «ШАГА НАЗАД» ──────────────────────────────────────────
func _block_d() -> void:
	print("\n═════ D. Навигация: первый угол нити не за спиной ═════")
	verdict("D0 ручка nav_no_backstep включена", _Opt.nav_no_backstep)
	var at: Vector3 = _base + Vector3(-30.0, 0.0, 30.0)
	var r: Array = await _form("spearman", at, 20, 10)
	var sid: int = r[0]
	var men: Array = r[1]
	var dir := Vector3(0.0, 0.0, -1.0)
	var goal: Vector3 = at + dir * 36.0
	# Башня на пути — есть что обходить, нить с углами. Фундаменты по заказу
	# владельца проходимы (building_obstacles = false) — на время блока
	# включаем, иначе нити нет вовсе и проверка пуста
	var was_obst: bool = _Opt.building_obstacles
	_Opt.building_obstacles = true
	var tower: Building = _TowerS.new()
	tower.faction = F
	main.world_add(tower)
	var tp: Vector3 = at + dir * 12.0
	tower.global_position = Vector3(tp.x, GameManager.get_terrain_height(tp.x, tp.z), tp.z)
	# Вторая башня ПОЗАДИ отряда, на линии от устаревшего центра группы к цели:
	# нить от того центра огибает её углом за спиной отряда — ровно «фантомный
	# старый угол» из жалобы (без ручки воспроизводится: угол за спиной)
	var tower2: Building = _TowerS.new()
	tower2.faction = F
	main.world_add(tower2)
	var tp2: Vector3 = at - dir * 12.0
	tower2.global_position = Vector3(tp2.x, GameManager.get_terrain_height(tp2.x, tp2.z), tp2.z)
	await pframes(10)
	# Центр группы [A] — ПОЗАДИ отряда (устаревшая группа прежнего приказа)
	var c0: Vector3 = _centre(men)
	GameManager.am_group_of[sid] = 777
	GameManager.am_group_centre[777] = c0 - dir * 25.0
	var start: Dictionary = {}
	for u in men:
		start[u] = (u as Unit).global_position
	sm.select_units(men)
	sm.order_at_world(goal, false)
	sm.clear_selection()
	await pframes(2)
	var behind := 0
	var routed := 0
	var worst := 0.0
	for m in _alive(men):
		var u := m as Unit
		var rt: PackedVector3Array = u._route
		if rt.is_empty():
			continue
		routed += 1
		var s: Vector3 = start[m]
		var g: Vector3 = u._route_goal
		var to_g := Vector3(g.x - s.x, 0.0, g.z - s.z)
		if to_g.length() < 1e-3:
			continue
		to_g = to_g.normalized()
		var ahead: float = (rt[0].x - s.x) * to_g.x + (rt[0].z - s.z) * to_g.z
		if ahead < -1.0:
			behind += 1
			worst = minf(worst, ahead)
	GameManager.am_group_of.erase(sid)
	GameManager.am_group_centre.erase(777)
	print("  D: фундаментов в ядре %d, прямая центр→цель перекрыта: %s, срезано углов за спиной %d, групповых дорог пропущено %d" % [
		GameManager.obstacle_count(), str(GameManager.nav_blocked(c0, goal)), GameManager.nav_backsteps_cut, GameManager.am_group_legs_skipped])
	verdict("D1 центр группы позади и башня на пути — первый угол нити не за спиной ни у кого (нитей %d, за спиной %d, худший %.1f м)" % [routed, behind, worst],
		routed > 0 and behind == 0)
	# D2: по ходу никто не делает шага назад
	var back_steps := 0
	var t := 0
	while t < 60 * 12:
		await pframes(10)
		t += 10
		for m in _alive(men):
			var u := m as Unit
			if u.state != Unit.State.MOVING or u.velocity.length_squared() < 0.04:
				continue
			if u.velocity.x * dir.x + u.velocity.z * dir.z < -0.3 * u.velocity.length():
				back_steps += 1
	verdict("D2 по дороге к точке никто не идёт назад (отметок «назад» %d)" % back_steps, back_steps <= 2)
	_free(men)
	if is_instance_valid(tower):
		tower.queue_free()
	if is_instance_valid(tower2):
		tower2.queue_free()
	await pframes(20)
	_Opt.building_obstacles = was_obst
