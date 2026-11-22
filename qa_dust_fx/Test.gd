extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ПЫЛЬ, ОГОНЬ И УТОПЛЕНИЕ (ТЗ 03.11.2026, scripts/fx/GroundFX.gd)
## ═══════════════════════════════════════════════════════════════════════════
##   A  слой заведён стартом партии: шесть листов, пул не растёт;
##   B  стоящий отряд не пылит;
##   C  марш толпой (20) пылит, но редко; малый отряд (5) шагом не пылит;
##   D  бег и рывок пылят гуще марша; конница на ходу пылит;
##   E  тумблер «Эффект пыли» выключен — пыли нет;
##   F  дым и огонь ступенями (ТЗ 05.11.2026, п. 7): целая — ничего, 0.75 —
##      только дым, 0.35 — огонь в дыму; точки устойчивы; тумблер огня гасит;
##   G  сбитый в реку тонет: всплеск, без тела, счётчик утопленных;
##   H  шкала силы (05.11): натиск всадника 4, отход 2, тролль шагом 1;
##   I  возрождение: облачко Dust_02 и материализация через RAISE_HIDE_SEC;
##   K  тролль гибнет — облако падения на кадре касания;
##   J  с туманом и гарнизоном ни одно облачко не легло дальше 3 м от
##      живого рисуемого хозяина; врага под пеленой не выдаёт ни одно.
## Запуск: godot --headless --path . res://qa_dust_fx/Test.tscn

const _GS := preload("res://scripts/game_settings.gd")
const _FX := preload("res://scripts/fx/GroundFX.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _was_dust: bool = true
var _was_fire: bool = true

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 300 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

## Ждать игровые секунды физкадрами (пыль опрашивается по часам партии)
func game_wait(sec: float) -> void:
	var t0: float = Unit.game_sec
	var cap: int = int(sec * 120.0) + 60
	while Unit.game_sec - t0 < sec and cap > 0:
		await get_tree().physics_frame
		cap -= 1

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	_GS._dust_fx = _was_dust
	_GS._fire_fx = _was_fire
	print("\n═════ ИТОГ qa_dust_fx: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _focus() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var vs: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var o: Vector3 = cam.project_ray_origin(vs)
	var d: Vector3 = cam.project_ray_normal(vs)
	var t: float = -o.y / d.y if absf(d.y) > 0.001 else 20.0
	var p: Vector3 = o + d * t
	return Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)

func _mk_squad(fac: int, kind: String, scene: String, at: Vector3, n: int) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = load(scene).instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 5) * 0.8, 0.0, float(i / 5) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _kill_squad(sid: int) -> void:
	if not GameManager.squads.has(sid):
		return
	for u in _members(sid):
		(u as Unit).set_tick(false)
		(u as Unit).take_damage(99999.0, null)

## Марш отряда на dx метров по X; run — бегом (sprinting), как двойной ПКМ
func _march(sid: int, dx: float, run: bool) -> void:
	for u in _members(sid):
		var uu := u as Unit
		uu.command_move(uu.global_position + Vector3(dx, 0.0, 0.0))
		uu.sprinting = run

## Пыль за окно sec от отряда (счётчик слоя — вся карта: остальные стоят)
func _dust_in(fx, sec: float) -> int:
	var d0: int = int(fx.dust_spawned) + int(fx.dust_capped)
	await game_wait(sec)
	return int(fx.dust_spawned) + int(fx.dust_capped) - d0

func _run() -> void:
	_GS.load_view_settings()
	_was_dust = _GS._dust_fx
	_was_fire = _GS._fire_fx
	_GS._dust_fx = true
	_GS._fire_fx = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(3)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	var cam = main.get("_camera")
	if cam != null:
		cam.set_process(false)
	main.set_process(false)
	# Все прочие — заморожены и не ходят (пыль считается по карте целиком)
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u):
			(u as Unit).set_tick(false)
	await pframes(4)

	print("\n═════ A. СЛОЙ ═════")
	var fx = GameManager.ground_fx()
	verdict("A1 слой заведён стартом партии", fx != null)
	if fx == null:
		_finish()
		return
	var kids: int = fx.get_child_count()
	verdict("A2 листов по таблице (%d)" % _FX.SHEETS.size(), kids == _FX.SHEETS.size(), "узлов %d" % kids)

	var f: Vector3 = _focus()
	print("\n═════ B. СТОИТ ═════")
	var sid := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(-6, 0, -2), 20)
	await pframes(10)
	var still: int = await _dust_in(fx, 2.0)
	verdict("B1 стоящий отряд не пылит", still == 0, "облачков %d" % still)

	print("\n═════ C. ТОЛПА ШАГОМ ═════")
	_march(sid, 40.0, false)
	var walk: int = await _dust_in(fx, 3.0)
	verdict("C1 марш толпой пылит", walk > 0, "облачков за 3 с %d" % walk)
	verdict("C2 марш толпой не густо (≤ 20 за 3 с)", walk <= 20, "облачков %d" % walk)
	_kill_squad(sid)
	await pframes(6)
	var small := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(-6, 0, -2), 5)
	await pframes(6)
	_march(small, 40.0, false)
	var sw: int = await _dust_in(fx, 2.5)
	verdict("C3 малый отряд шагом не пылит", sw == 0, "облачков %d" % sw)
	_kill_squad(small)
	await pframes(6)

	print("\n═════ D. БЕГ И КОННИЦА ═════")
	var rs := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(-6, 0, -2), 20)
	await pframes(6)
	_march(rs, 40.0, true)
	var run: int = await _dust_in(fx, 3.0)
	verdict("D1 бег пылит гуще марша", run > walk, "бег %d, марш %d" % [run, walk])
	_kill_squad(rs)
	await pframes(6)
	var cav := _mk_squad(Constants.FACTION_GOBLIN, "goblin_rider", "res://scenes/units/GoblinPigRider.tscn", f + Vector3(-6, 0, -2), 6)
	await pframes(6)
	if _members(cav).is_empty():
		verdict("D2 конница на ходу пылит", false, "нет сцены всадника")
	else:
		_march(cav, 40.0, false)
		var cd: int = await _dust_in(fx, 2.5)
		verdict("D2 конница на ходу пылит", cd > 0, "облачков %d" % cd)
	_kill_squad(cav)
	await pframes(6)

	print("\n═════ E. ТУМБЛЕР ═════")
	_GS._dust_fx = false
	var es := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(-6, 0, -2), 20)
	await pframes(6)
	_march(es, 40.0, true)
	var off: int = await _dust_in(fx, 2.0)
	verdict("E1 тумблер выключен — пыли нет", off == 0, "облачков %d" % off)
	_kill_squad(es)
	_GS._dust_fx = true
	await pframes(6)

	print("\n═════ F. ОГОНЬ ═════")
	var bld: Building = null
	for n in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)):
		if n is Building and not (n as Building).is_dead() and (n as Building).max_health > 0.0:
			bld = n
			break
	if bld == null:
		verdict("F0 есть постройка", false)
	else:
		if cam != null:
			cam.jump_to(bld.global_position, cam.get("min_height"))
		await pframes(4)
		# Туман стенд выключил после старта: замок, спрятанный им раньше, открыть
		# руками (под туманом огонь честно не показывается)
		bld._fog_hidden = false
		bld.visible = true
		_GS._fire_fx = true
		var f0: int = int(fx.fire_spawned)
		await game_wait(1.5)
		verdict("F1 целая постройка не горит", int(fx.fire_spawned) == f0, "языков %d" % (int(fx.fire_spawned) - f0))
		var s0: int = int(fx.smoke_spawned)
		bld.current_health = bld.max_health * 0.75
		f0 = int(fx.fire_spawned)
		await game_wait(2.0)
		var sm1: int = int(fx.smoke_spawned) - s0
		verdict("F2 на 75 % — дымит", sm1 > 0, "клубов за 2 с %d" % sm1)
		verdict("F3 на 75 % — огня ещё нет", int(fx.fire_spawned) == f0, "языков %d" % (int(fx.fire_spawned) - f0))
		bld.current_health = bld.max_health * 0.35
		f0 = int(fx.fire_spawned)
		s0 = int(fx.smoke_spawned)
		await game_wait(2.0)
		var lit: int = int(fx.fire_spawned) - f0
		var sm2: int = int(fx.smoke_spawned) - s0
		verdict("F5 на 35 % — очаги огня в дыму", lit > 0 and sm2 > 0, "языков %d, клубов %d" % [lit, sm2])
		verdict("F6 горит не пожаром (≤ 30 за 2 с)", lit + sm2 <= 30, "всего %d" % (lit + sm2))
		var pa: Array = fx.fire_points(bld)
		var pb: Array = fx.fire_points(bld)
		verdict("F7 точки дыма устойчивы и не больше %d" % _FX.FIRE_POINTS_MAX,
			pa == pb and pa.size() >= 1 and pa.size() <= _FX.FIRE_POINTS_MAX, "точек %d" % pa.size())
		_GS._fire_fx = false
		f0 = int(fx.fire_spawned)
		await game_wait(1.0)
		verdict("F4 тумблер огня гасит", int(fx.fire_spawned) == f0)
		bld.current_health = bld.max_health

	print("\n═════ G. УТОПЛЕНИЕ ═════")
	var shore: Vector3 = Vector3.INF
	var wet: Vector3 = Vector3.INF
	var x: float = -150.0
	while x < 150.0 and not shore.is_finite():
		var z: float = -150.0
		while z < 150.0:
			if GameManager.is_water(x, z) and not GameManager.is_water(x + 2.0, z) \
					and GameManager.is_passable(x + 2.0, z):
				wet = Vector3(x, 0.0, z)
				shore = Vector3(x + 1.0, 0.0, z)
				while GameManager.is_water(shore.x, shore.z):
					shore.x += 0.2
				shore.x += 0.3
				break
			z += 4.0
		x += 2.0
	if not shore.is_finite():
		verdict("G0 есть берег реки", false)
	else:
		if cam != null:
			cam.jump_to(shore, cam.get("min_height"))
		await pframes(4)
		var gs := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", shore, 1)
		var u: Unit = _members(gs)[0]
		await pframes(6)
		var s0: int = int(fx.splash_spawned)
		var dr0: int = Unit.drowned_total
		var c0: int = GameManager.corpses.count() if GameManager.corpses.has_method("count") else -1
		u.push_smooth(Vector3(-1, 0, 0), 3.0)
		# Свежий одиночка спит физикой; в бою сбитого будит удар
		u.wake_physics()
		for _k in range(40):
			await get_tree().physics_frame
			if not is_instance_valid(u):
				break
		verdict("G1 сбитый в реку утонул", Unit.drowned_total == dr0 + 1, "утоплено %d" % (Unit.drowned_total - dr0))
		verdict("G2 всплеск", int(fx.splash_spawned) == s0 + 1, "всплесков %d" % (int(fx.splash_spawned) - s0))
		if c0 >= 0:
			verdict("G3 тела нет", GameManager.corpses.count() == c0)
	await _block_h(fx, f)
	await _block_i(fx, f)
	await _block_k(fx, f)
	await _block_j(fx)
	_finish()

## Одиночка по сцене (вне отряда)
func _spawn(scene: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = load(scene).instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## ── H. ШКАЛА СИЛЫ ПЫЛИ (ТЗ 05.11.2026, второе письмо, п. 1) ────────────────
func _block_h(fx, f: Vector3) -> void:
	print("\n═════ H. ШКАЛА СИЛЫ ═════")
	var cav := _mk_squad(Constants.FACTION_GOBLIN, "goblin_rider", "res://scenes/units/GoblinPigRider.tscn", f + Vector3(-6, 0, 6), 3)
	await pframes(4)
	var r: Unit = _members(cav)[0] if not _members(cav).is_empty() else null
	if r != null:
		r.set_tick(false)
		r.state = Unit.State.ATTACKING
		r.is_charging = true
		verdict("H1 натиск всадника — ускорение (4)", r.dust_kick() == _FX.KICK_CHARGE, "сила %d" % r.dust_kick())
		r.is_charging = false
		r.state = Unit.State.IDLE
	_kill_squad(cav)
	var sp := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(-6, 0, 6), 1)
	await pframes(4)
	var s: Unit = _members(sp)[0]
	s.set_tick(false)
	s._mv_moving = true
	s.retreating = true
	verdict("H2 отход в крепость — немного (2)", s.dust_kick() == _FX.KICK_RETREAT, "сила %d" % s.dust_kick())
	s.retreating = false
	s.sprinting = true
	verdict("H3 бег по приказу — 3", s.dust_kick() == _FX.KICK_RUN, "сила %d" % s.dust_kick())
	s.sprinting = false
	s._rush_on = true
	verdict("H4 рывок «вольно» — ускорение (4)", s.dust_kick() == _FX.KICK_CHARGE, "сила %d" % s.dust_kick())
	s._rush_on = false
	s._mv_moving = false
	_kill_squad(sp)
	var t: Unit = _spawn("res://scenes/units/Troll.tscn", Constants.FACTION_GOBLIN, f + Vector3(8, 0, 8))
	await pframes(4)
	t.set_tick(false)
	# Свежий тролль мог взвести разгон на чьё-то тело рядом — шаг ставим руками
	t.state = Unit.State.MOVING
	t.is_charging = false
	t.sprinting = false
	t.retreating = false
	t._mv_moving = true
	verdict("H5 тролль шагом — шаг (1), не бег", t.dust_kick() == _FX.KICK_WALK, "сила %d" % t.dust_kick())
	t._mv_moving = false
	t.take_damage(999999.0, null)
	await pframes(6)

## ── I. ВОЗРОЖДЕНИЕ: ОБЛАЧКО И МАТЕРИАЛИЗАЦИЯ (п. 9) ─────────────────────────
func _block_i(fx, f: Vector3) -> void:
	print("\n═════ I. ВОЗРОЖДЕНИЕ ═════")
	var sp := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", f + Vector3(2, 0, -4), 1)
	await pframes(6)
	var u: Unit = _members(sp)[0]
	var r0: int = int(fx.raise_clouds)
	var live0: int = fx.live_count(_FX.SHEET_DUST2)
	fx.raise_cloud(u.global_position, u)
	var live1: int = fx.live_count(_FX.SHEET_DUST2)
	# live_count в headless не судья: dummy-растеризатор не отдаёт буфер
	# MultiMesh назад (get_instance_transform — пустышка); глаз — Shot
	verdict("I1 облачко Dust_02 выпущено", int(fx.raise_clouds) == r0 + 1,
		"облаков %d, живых в листе %d → %d" % [int(fx.raise_clouds) - r0, live0, live1])
	await pframes(2)
	verdict("I2 поднятый сразу не рисуется", not u.is_drawn() and not u.draw_on)
	await game_wait(_FX.RAISE_HIDE_SEC + 0.25)
	await pframes(4)
	# draw_on здесь не судья: стоящий засыпает по картинке (set_draw(false)),
	# а слот общей отрисовки при этом держит — is_drawn() и есть ответ
	verdict("I3 через %.1f с — материализовался" % _FX.RAISE_HIDE_SEC, u.is_drawn(),
		"draw_on=%s, рисуется=%s" % [str(u.draw_on), str(u.is_drawn())])
	_kill_squad(sp)
	await pframes(4)

## ── K. ПАДЕНИЕ ТРОЛЛЯ — ОБЛАКО НА КАДРЕ КАСАНИЯ (п. 5) ──────────────────────
func _block_k(fx, f: Vector3) -> void:
	print("\n═════ K. ПАДЕНИЕ ТРОЛЛЯ ═════")
	var t: Unit = _spawn("res://scenes/units/Troll.tscn", Constants.FACTION_GOBLIN, f + Vector3(4, 0, 6))
	await pframes(4)
	t.set_tick(false)
	var g0: int = int(fx.giant_falls)
	t.take_damage(999999.0, null)
	await get_tree().create_timer(0.3).timeout
	verdict("K1 до касания земли облака нет", int(fx.giant_falls) == g0)
	await get_tree().create_timer(1.0).timeout
	verdict("K2 туша легла — облако падения", int(fx.giant_falls) == g0 + 1, "облаков %d" % (int(fx.giant_falls) - g0))

## ── J. НИ ОДНОГО ОБЛАЧКА НА ПУСТОЙ ЗЕМЛЕ (п. 6) ─────────────────────────────
## Туман включён; отряд игрока бежит на виду, чужой отряд бежит под пеленой в
## кадре, ещё один отряд игрока бежит и уходит в гарнизон крепости. Каждое
## облачко записывается (GroundFX.trace) с точкой хозяина: дальше 3 м от
## живого рисуемого хозяина — провал; от чужих под пеленой — ни одного
func _block_j(fx) -> void:
	print("\n═════ J. ПЫЛЬ ТОЛЬКО ПОД ВИДИМЫМИ ═════")
	var fog = GameManager.fog
	var castle: Node = null
	# Любая крепость карты (у игрока на старте её может не быть): гарнизону
	# сторона хозяина не важна — проверяется, что вошедший не пылит
	for n in get_tree().get_nodes_in_group("buildings") + get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)) + get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if n is Castle and not (n as Building).is_dead() and (n as Castle).is_stronghold():
			castle = n
			break
	if fog == null or castle == null:
		verdict("J0 есть туман и крепость", false, "туман %s, крепость %s, построек %d" % [
			str(fog != null), str(castle != null),
			get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)).size()])
		return
	fog.enabled = true
	await game_wait(0.5)
	# Площадка под пеленой: дальше 60 м от всего своего
	var dark := Vector3.INF
	var c: Vector3 = (castle as Node3D).global_position
	for k in range(36):
		var a: float = TAU * float(k) / 36.0
		for rad in [90.0, 110.0, 130.0]:
			var p := c + Vector3(cos(a) * rad, 0.0, sin(a) * rad)
			if not fog.is_lit(p.x, p.z) and not fog.is_lit(p.x + 40.0, p.z) \
					and GameManager.is_passable(p.x, p.z) and GameManager.is_passable(p.x + 30.0, p.z):
				dark = p
				break
		if dark.is_finite():
			break
	if not dark.is_finite():
		verdict("J0 есть площадка под пеленой", false)
		fog.enabled = false
		return
	var cam = main.get("_camera")
	if cam != null:
		cam.jump_to(dark + Vector3(14, 0, 13), 34.0)
	await pframes(4)
	# Чужие у площадки — вон: площадка под пеленой ложится на отряд орды с
	# карты партии, тот рубит «foe» в освещённой своими полосе и законно пылит
	for uu in GameManager._live_units.duplicate():
		if uu == null or not is_instance_valid(uu) or (uu as Unit).is_dead():
			continue
		var up: Vector3 = (uu as Unit).global_position
		if Vector2(up.x - dark.x - 20.0, up.z - dark.z - 13.0).length() < 70.0:
			(uu as Unit).take_damage(1.0e9, null)
	await pframes(4)
	var foe := _mk_squad(Constants.FACTION_ENEMY, "spearman", "res://scenes/units/Spearman.tscn", dark, 20)
	# Свои — в 45 м сбоку по Z: в кадре, но не светят чужих
	var mine := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", dark + Vector3(0, 0, 26), 20)
	var gar := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn",
		c + Vector3(6, 0, 6), 12)
	await game_wait(0.8)
	fx.trace = true
	fx.trace_puffs.clear()
	_march(foe, 40.0, true)
	_march(mine, 40.0, true)
	_march(gar, 30.0, true)
	await game_wait(0.4)
	for u in _members(gar):
		castle.absorb_unit(u)
		(u as Unit).sprinting = true
	await game_wait(3.0)
	fx.trace = false
	var vcam: Camera3D = get_viewport().get_camera_3d()
	var mc: Vector2 = GameManager.squad_centre_xz(mine)
	var fc: Vector2 = GameManager.squad_centre_xz(foe)
	print("  свои %s (в кадре %s), чужие %s (освещены %s), камера %s" % [str(mc),
		str(vcam != null and mc.is_finite() and vcam.is_position_in_frustum(Vector3(mc.x, GameManager.get_terrain_height(mc.x, mc.y), mc.y))),
		str(fc), str(fc.is_finite() and fog.is_lit(fc.x, fc.y)), str(vcam.global_position if vcam != null else Vector3.ZERO)])
	var bad := 0
	var from_hidden := 0
	var worst := 0.0
	for e in fx.trace_puffs:
		var at: Vector3 = e[0]
		var own: Vector3 = e[1]
		var d: float = Vector2(at.x - own.x, at.z - own.z).length()
		worst = maxf(worst, d)
		if d > 3.0 or not bool(e[2]) or bool(e[3]):
			bad += 1
		if not fog.is_lit(own.x, own.z) and absf(own.z - dark.z) < 20.0:
			from_hidden += 1
	verdict("J1 облачка были (свои на виду пылят)", fx.trace_puffs.size() > 0, "облачков %d" % fx.trace_puffs.size())
	verdict("J2 ни одного дальше 3 м от рисуемого хозяина и из гарнизона", bad == 0,
		"плохих %d из %d, худшее %.2f м" % [bad, fx.trace_puffs.size(), worst])
	verdict("J3 враг под пеленой не выдаёт себя пылью", from_hidden == 0, "облачков %d" % from_hidden)
	_kill_squad(foe)
	_kill_squad(mine)
	fog.enabled = false
