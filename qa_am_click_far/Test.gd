extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: [A] + ПКМ ПО ДАЛЁКОМУ ОТРЯДУ ДВУМЯ ОТРЯДАМИ ЛУЧНИКОВ (ТЗ 25.11.2026, п. 2)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: два отряда лучников отправлены «мувом через атаку» кликом прямо по
## вражескому отряду — приказ сбрасывается и не доводится за три клика.
## Причина: предел погони под замком (LOCK_CHASE_MAX 45 м от точки приказа)
## резал сам подход — цель в 90 м, через 45 м пути замок молча снимался.
##   A — чистый подход: один клик, отряды доходят и стреляют;
##   B — на трети пути гоблины бьют по лучникам: после стычки подход
##       продолжается (стрелок, не бивший цель замка, доходит и из покоя).
## Свойства: дальность — у бойца; срок — бюджет ожидания.
## Запуск: godot --headless --path . res://qa_am_click_far/Test.tscn
##   A/B: -- knob=lock_approach_far:false (оба блока обязаны покраснеть)

const DIST := 90.0
const WAIT_ARRIVE_SEC := 70.0
const WAIT_FIGHT_SEC := 60.0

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
	print("\n═════ ИТОГ qa_am_click_far: прошло %d, провалов: %d ═════" % [_pass, _fail])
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
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(10)
	await _case("A чистый подход", Vector3(-60.0, 0.0, 150.0), false)
	await _case("B стычка по дороге", Vector3(-60.0, 0.0, 200.0), true)
	_finish()

func _in_range(men: Array, foes: Array) -> int:
	var n := 0
	for u in men:
		var uu := u as Unit
		for f in foes:
			if uu.global_position.distance_to((f as Unit).global_position) <= uu.attack_range + 1.0:
				n += 1
				break
	return n

func _case(title: String, at: Vector3, ambush: bool) -> void:
	print("
═════ %s ═════" % title)
	# Цель — стоящий отряд с большим запасом: обязан дожить до прихода стрелков
	var foes: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, at + Vector3(DIST, 0.0, 0.0), 20)
	for f in foes:
		(f as Unit).set_tick(false)
		(f as Unit).max_health = 100000.0
		(f as Unit).current_health = 100000.0
	var men: Array = _squad("archer", Constants.FACTION_PLAYER, at, 12)
	men.append_array(_squad("archer", Constants.FACTION_PLAYER, at + Vector3(0.0, 0.0, 7.0), 12))
	await pframes(20)
	main.selection_manager.select_units(men)
	await pframes(3)
	# Приказ — как у игрока: [A] взведён, ПКМ по бойцу чужого отряда
	var scr: Vector2 = main.selection_manager.camera.unproject_position((foes[0] as Unit).global_position)
	main.selection_manager.set_attack_move_armed(true)
	main.selection_manager.qa_pick_override = foes[0]
	main.selection_manager._consume_attack_move_click(scr)
	main.selection_manager.qa_pick_override = null
	await pframes(30)
	var locked := 0
	for u in men:
		if (u as Unit).target_lock:
			locked += 1
	verdict("%s 1: приказ принят — замок на отряде у всех" % title, locked == men.size(), "%d из %d" % [locked, men.size()])
	var fight := ""
	if ambush:
		var t1: float = Unit.game_sec
		while Unit.game_sec - t1 < 40.0:
			await pframes(10)
			if (men[0] as Unit).global_position.x >= at.x + DIST * 0.3:
				break
		var c: Vector3 = (men[0] as Unit).global_position
		var gob: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, Vector3(c.x + 2.5, 0.0, c.z), 4)
		for g in gob:
			(g as Unit).current_health = minf((g as Unit).current_health, 30.0)
			(g as Unit).command_attack(_alive(men)[0], true)
		t1 = Unit.game_sec
		while Unit.game_sec - t1 < WAIT_FIGHT_SEC and not _alive(gob).is_empty():
			await pframes(10)
		fight = "; стычка %.0f с, гоблинов осталось %d" % [Unit.game_sec - t1, _alive(gob).size()]
	var t0: float = Unit.game_sec
	var live: Array = _alive(men)
	var near := 0
	while Unit.game_sec - t0 < WAIT_ARRIVE_SEC:
		await pframes(15)
		live = _alive(men)
		near = _in_range(live, foes)
		if not live.is_empty() and near * 10 >= live.size() * 8:
			break
	var st: Dictionary = {}
	var lk := 0
	for u in live:
		var k: String = String(Unit.State.keys()[(u as Unit).state])
		st[k] = int(st.get(k, 0)) + 1
		if (u as Unit).target_lock:
			lk += 1
	verdict("%s 2: одного клика хватило — ≥ 80 %% стрелков на дальности выстрела от отряда-цели" % title,
		not live.is_empty() and near * 10 >= live.size() * 8,
		"%d из %d за %.0f с; под замком %d; состояния %s%s" % [near, live.size(), Unit.game_sec - t0, lk, str(st), fight])
	for u in live:
		(u as Unit).set_tick(false)
		(u as Unit).global_position = Vector3(400.0, 0.0, 380.0)
		(u as Unit).sync_row()
	for f in foes:
		(f as Unit).global_position = Vector3(420.0, 0.0, 380.0)
		(f as Unit).sync_row()
	await pframes(10)
