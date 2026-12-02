extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ЗАМОК ИГРОКА НА ДАЛЁКОЙ ПОСТРОЙКЕ ПЕРЕЖИВАЕТ СТЫЧКУ ПО ДОРОГЕ
## ═══════════════════════════════════════════════════════════════════════════
## Лог .exe 24.11.2026: ПКМ по пню за бродом (150-200 м) — отряды вставали на
## полпути. Бойца по дороге били, он отвечал, добивал и вставал в покой дальше
## обзора от постройки — замок снимался («lock_lost_sight far:97…103»), приказ
## пропадал. Постройка из виду не уходит: подход обязан продолжиться
## (ручка lock_bld_resume, Unit._check_auto_aggro).
##   A — лучники (идут к постройке сами, без подхода строем);
##   B — копейщики (подход строем, удар по отряду обрывает его в личную атаку).
## Оба: приказ атаки постройки в DIST м, на трети пути — гоблины с приказом на
## отряд; после их гибели за срок отряд стоит у постройки на дальности удара.
## Свойства, а не числа: дальность — у бойца, габарит — у постройки.
## Запуск: godot --headless --path . res://qa_lock_bld_resume/Test.tscn
##   A/B: -- knob=lock_bld_resume:false (оба блока обязаны покраснеть)

const DIST := 130.0
const WAIT_FIGHT_SEC := 60.0
const WAIT_ARRIVE_SEC := 75.0

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_lock_bld_resume: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _squad(uid: String, fac: int, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i / 6) * 0.8, 0.0, (float(i % 6) - 2.5) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _alive(list: Array) -> Array:
	var out: Array = []
	for u in list:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(8)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	# Чистое поле: чужих с карты, рельеф/вода/лес партии не участвуют
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(10)
	await _case("A лучники", "archer", 12, Vector3(-50.0, 0.0, 150.0))
	await _case("B копейщики", "spearman", 24, Vector3(-50.0, 0.0, 190.0))
	_finish()

func _case(title: String, uid: String, n: int, at: Vector3) -> void:
	print("\n═════ %s ═════" % title)
	var bld: Building = load("res://scripts/Barracks.gd").new()
	bld.faction = Constants.FACTION_ENEMY
	main.world_add(bld)
	bld.global_position = Vector3(at.x + DIST, GameManager.get_terrain_height(at.x + DIST, at.z), at.z)
	# Постройка обязана дожить до прихода отряда
	bld.max_health = 1000000.0
	bld.current_health = 1000000.0
	await pframes(5)
	var men: Array = _squad(uid, Constants.FACTION_PLAYER, at, n)
	await pframes(20)
	main.selection_manager.select_units(men)
	await pframes(3)
	# Приказ — как ПКМ игрока по постройке (подход строем решает сам приказ)
	var scr: Vector2 = main.selection_manager.camera.unproject_position(bld.global_position)
	main.selection_manager.qa_pick_override = bld
	main.selection_manager._handle_right_click(scr, false)
	main.selection_manager.qa_pick_override = null
	await pframes(60)
	var locked := 0
	for u in men:
		if (u as Unit).target_lock or main.selection_manager._fa_pending.has((u as Unit).squad_id):
			locked += 1
	verdict("%s 1: приказ принят (замок на постройке или подход строем)" % title, locked == men.size(), "%d из %d" % [locked, men.size()])
	# Ждём, пока отряд пройдёт треть пути, и ставим гоблинов вплотную
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 40.0:
		await pframes(10)
		var c: Vector2 = GameManager.squad_centre_xz((men[0] as Unit).squad_id)
		if c.is_finite() and c.x >= at.x + DIST * 0.33:
			break
	var c1: Vector2 = GameManager.squad_centre_xz((men[0] as Unit).squad_id)
	var gob: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, Vector3(c1.x + 2.5, 0.0, c1.y), 4)
	for g in gob:
		(g as Unit).current_health = minf((g as Unit).current_health, 30.0)
		(g as Unit).command_attack(_alive(men)[0], true)
	t0 = Unit.game_sec
	while Unit.game_sec - t0 < WAIT_FIGHT_SEC and not _alive(gob).is_empty():
		await pframes(10)
	var fight_sec: float = Unit.game_sec - t0
	var live: Array = _alive(men)
	verdict("%s 2: стычка состоялась и кончилась (гоблины выбиты за %d с)" % [title, int(WAIT_FIGHT_SEC)],
		_alive(gob).is_empty() and not live.is_empty(), "за %.0f с, живых своих %d из %d" % [fight_sec, live.size(), n])
	var mid: Vector2 = GameManager.squad_centre_xz((men[0] as Unit).squad_id)
	# Дальше — подход обязан продолжиться
	t0 = Unit.game_sec
	# Пехота встаёт у стены в несколько рядов: задним до стены дальше длины оружия
	var u_first := live[0] as Unit
	var reach: float = u_first.attack_range + bld.ring_radius() + (4.0 if u_first._is_ranged() else 9.0)
	var near := 0
	while Unit.game_sec - t0 < WAIT_ARRIVE_SEC:
		await pframes(15)
		live = _alive(men)
		near = 0
		for u in live:
			var p: Vector3 = (u as Unit).global_position
			if Vector2(p.x - bld.global_position.x, p.z - bld.global_position.z).length() <= reach:
				near += 1
		if not live.is_empty() and near * 10 >= live.size() * 8:
			break
	var st: Dictionary = {}
	for u in live:
		var k: String = String(Unit.State.keys()[(u as Unit).state])
		st[k] = int(st.get(k, 0)) + 1
	# Кто встал, не дойдя: почему (для разбора провала)
	for u in live:
		var uu := u as Unit
		var du: float = Vector2(uu.global_position.x - bld.global_position.x, uu.global_position.z - bld.global_position.z).length()
		if du > reach and uu.state == Unit.State.IDLE:
			print("    встал в %.0f м: замок %s (постройка %s), повтор не раньше %d мс (сейчас %d), бег %s, отход %s, чужих рядом нет %s, без управления %s" % [
				du, str(uu.target_lock), str(uu._lock_is_building), uu._lock_retry_ms, Unit.game_ms(), str(uu.sprinting),
				str(uu.retreating), str(uu._clear_enemy), str(GameManager.squad_panicked(uu.squad_id))])
			break
	verdict("%s 3: после стычки отряд дошёл до постройки (≥ 80 %% живых на дальности удара)" % title,
		not live.is_empty() and near * 10 >= live.size() * 8,
		"%d из %d за %.0f с; стычка была в %.0f м от постройки; состояния %s" % [near, live.size(), Unit.game_sec - t0,
			absf(bld.global_position.x - mid.x), str(st)])
	# Уборка: блок B не должен видеть ни отряда, ни постройки блока A
	for u in live:
		(u as Unit).set_tick(false)
		(u as Unit).global_position = Vector3(400.0, 0.0, 380.0)
		(u as Unit).sync_row()
	bld.current_health = 1.0
	bld.take_damage(1000.0)
	await pframes(10)
