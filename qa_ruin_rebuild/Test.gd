extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_ruin_rebuild — ОЧЕРЕДЬ ОТСТРОЙКИ РУИН РАБОЧИМИ (ТЗ 15.11.2026, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
## Заказ: игрок выделяет артель рабочих и подряд кликает по нескольким руинам
## своих построек; на каждой встаёт недострой того же типа, артель строит их
## ПО ОЧЕРЕДИ сама. Ручка perf_config.ruin_rebuild_queue.
##
##   A  ОЧЕРЕДЬ — три снесённые постройки, четыре рабочих, три клика по руинам
##      тем же путём, что ПКМ игрока (SelectionManager._try_rebuild_ruin):
##      первая в работе, две в очереди, достроены по порядку, артель свободна
##   B  ОТКАЗ ЗА ЦЕНУ — пустой банк: руина остаётся, клик съеден, идущая
##      отстройка и очередь не тронуты
##   C  СБРОС — приказ хода снимает очередь отстройки
##   D  СЛЕПОК — SaveLoadManager.capture → новая сцена Main: рабочий снова на
##      первой площадке с очередью из двух, метка отстройки на месте
##
## Запуск: <godot> --headless --path . res://qa_ruin_rebuild/Test.tscn
##         (A/B ручки: -- knob=ruin_rebuild_queue:0 — A1/A2/B краснеют)

const _CSite := preload("res://scripts/ConstructionSite.gd")
const F := Constants.FACTION_PLAYER
const RES_TYPES := [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
	Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]

var main = null
var sm = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _finished := false

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(300.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("\n═════ ИТОГ qa_ruin_rebuild: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn_worker(at: Vector3) -> Worker:
	var u: Unit = load("res://scenes/units/Worker.tscn").instantiate()
	u.faction = F
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u as Worker

func _rich() -> void:
	for t in RES_TYPES:
		ResourceManager.set_amount(F, int(t), 90000.0)

func _broke() -> void:
	for t in RES_TYPES:
		ResourceManager.set_amount(F, int(t), 0.0)

## Готовая постройка игрока — той же фабрикой, что достраивает площадки
func _make_building(bid: String, at: Vector3) -> Building:
	var b: Building = _CSite.make_building(bid)
	b.faction = F
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

## Снести постройку честным уроном и найти её руину
func _raze(b: Building) -> Node:
	var at: Vector3 = b.global_position
	var bid: String = b.building_id
	b.take_damage(1e12, null)
	await pframes(3)
	for r in get_tree().get_nodes_in_group("ruins"):
		if not is_instance_valid(r) or (r as Node).is_queued_for_deletion():
			continue
		if String(r.get_meta("ruin_building_id", "")) != bid:
			continue
		if (r as Node3D).global_position.distance_to(at) < 1.0:
			return r
	return null

func _ruin_alive(r) -> bool:
	return r != null and is_instance_valid(r) and not (r as Node).is_queued_for_deletion()

func _site_done(s) -> bool:
	return s == null or not is_instance_valid(s) or s.get("_done") == true

## Готовая постройка этого типа на месте (не площадка)
func _built_at(bid: String, at: Vector3) -> bool:
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if not is_instance_valid(b) or (b as Node).get_script() == _CSite:
			continue
		var bb := b as Building
		if bb != null and not bb.is_dead() and bb.building_id == bid \
				and bb.global_position.distance_to(at) < 1.0:
			return true
	return false

func _select(crew: Array) -> void:
	sm._clear_selection()
	for w in crew:
		sm._select(w)
	GameManager.on_selection_changed(sm.selected_units)

func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	GameManager.build_unlock = {Constants.FACTION_PLAYER: GameManager.BUILD_UNLOCK_ALL}
	sm = main.selection_manager
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	_rich()
	print("\n═════ qa_ruin_rebuild (ручка ruin_rebuild_queue = %s) ═════" % str(
		preload("res://scripts/perf_config.gd").ruin_rebuild_queue))
	await _a_queue()
	await _b_refuse_c_reset()
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# A. ТРИ РУИНЫ — ОДНА ОЧЕРЕДЬ
# ═════════════════════════════════════════════════════════════════════════════
func _a_queue() -> void:
	print("\n═════ A. ОЧЕРЕДЬ ИЗ ТРЁХ РУИН ═════")
	var spot: Vector3 = main.PLAYER_BASE_ANCHOR + Vector3(34.0, 0.0, 26.0)
	main._clear_area_of_resources(spot, 60.0)
	var kinds: Array = ["house", "smithy", "tower"]
	var spots: Array = []
	var ruins: Array = []
	for i in range(3):
		var at: Vector3 = spot + Vector3(-14.0 + float(i) * 14.0, 0.0, 12.0)
		spots.append(at)
		var b := _make_building(String(kinds[i]), at)
		await pframes(2)
		ruins.append(await _raze(b))
	verdict("A0 три постройки снесены, на их месте три руины",
		ruins.filter(func(r): return _ruin_alive(r)).size() == 3,
		"руин %d" % ruins.filter(func(r): return _ruin_alive(r)).size())
	var crew: Array = []
	for i in range(4):
		crew.append(_spawn_worker(spot + Vector3(float(i) * 1.2 - 2.0, 0.0, 0.0)))
	await pframes(3)
	_select(crew)
	await frames(1)
	_rich()
	var bank0: float = 0.0
	for t in RES_TYPES:
		bank0 += ResourceManager.get_amount(F, int(t))
	# Три клика по руинам подряд — тем же путём, что ПКМ игрока
	var acc: Array = []
	for r in ruins:
		acc.append(bool(sm._try_rebuild_ruin(r)))
		await pframes(1)
	var bank1: float = 0.0
	for t in RES_TYPES:
		bank1 += ResourceManager.get_amount(F, int(t))
	var w0 := crew[0] as Worker
	var sites: Array = []
	if w0.build_target != null and is_instance_valid(w0.build_target):
		sites.append(w0.build_target)
	for q in w0._build_queue:
		sites.append(q)
	var at_ruins := true
	for i in range(mini(sites.size(), 3)):
		if (sites[i] as Node3D).global_position.distance_to(spots[i]) > 1.0 \
				or String(sites[i].get("target_id")) != String(kinds[i]):
			at_ruins = false
	verdict("A1 все три клика приняты, руины ушли, на каждой — недострой того же типа",
		acc == [true, true, true] and sites.size() == 3 and at_ruins
			and ruins.filter(func(r): return _ruin_alive(r)).is_empty(),
		"приняты %s, площадок у рабочего %d, на местах руин %s" % [str(acc), sites.size(), str(at_ruins)])
	var q_ok := true
	var q_txt: Array = []
	for w in crew:
		var ww := w as Worker
		q_txt.append(ww.build_queue_size())
		if sites.is_empty() or ww.build_target != sites[0] or ww.build_queue_size() != 2:
			q_ok = false
	verdict("A2 у каждого рабочего первая руина в работе, две в очереди", q_ok,
		"очереди %s" % str(q_txt))
	verdict("A3 отстройка списала цену из банка", bank1 < bank0,
		"банк %.0f → %.0f" % [bank0, bank1])
	if sites.size() < 3:
		for w in crew:
			if is_instance_valid(w): (w as Unit).take_damage(1e12)
		return
	for s in sites:
		s.build_time = 2.5
	# Порядок достройки: физкадр готовности каждой площадки
	var done_at: Array = [-1, -1, -1]
	var two_at_once := false
	for f in range(60 * 150):
		await get_tree().physics_frame
		var building_now: int = 0
		for k in range(3):
			if done_at[k] < 0 and _site_done(sites[k]):
				done_at[k] = f
			if not _site_done(sites[k]) and is_instance_valid(sites[k]) \
					and float(sites[k].get("progress")) > 0.0:
				building_now += 1
		if building_now > 1:
			two_at_once = true
		if done_at[0] >= 0 and done_at[1] >= 0 and done_at[2] >= 0:
			break
	print("  готовность по физкадрам: %s" % str(done_at))
	verdict("A4 все три отстроены", done_at.min() >= 0, "кадры %s" % str(done_at))
	verdict("A5 отстроены ПО ОЧЕРЕДИ: первая → вторая → третья",
		done_at.min() >= 0 and done_at[0] < done_at[1] and done_at[1] < done_at[2]
			and not two_at_once,
		"кадры %s, две стройки разом %s" % [str(done_at), str(two_at_once)])
	var built_ok := true
	for i in range(3):
		if not _built_at(String(kinds[i]), spots[i]):
			built_ok = false
	verdict("A6 на местах руин стоят готовые дом, кузница и башня", built_ok)
	await pframes(10)
	var free_ok := true
	for w in crew:
		var ww := w as Worker
		if ww.build_queue_size() != 0 or (ww.build_target != null and is_instance_valid(ww.build_target)) \
				or ww.state == Unit.State.BUILDING:
			free_ok = false
	verdict("A7 после третьей рабочие свободны: очереди пусты, стройки нет", free_ok)
	for w in crew:
		if is_instance_valid(w):
			(w as Unit).take_damage(1e12)
	await pframes(6)

# ═════════════════════════════════════════════════════════════════════════════
# B. ОТКАЗ ЗА ЦЕНУ И C. СБРОС ОЧЕРЕДИ ПРИКАЗОМ ХОДА
# ═════════════════════════════════════════════════════════════════════════════
func _b_refuse_c_reset() -> void:
	print("\n═════ B. ОТКАЗ ЗА ЦЕНУ / C. СБРОС ═════")
	var spot: Vector3 = main.PLAYER_BASE_ANCHOR + Vector3(34.0, 0.0, 60.0)
	main._clear_area_of_resources(spot, 60.0)
	var spots: Array = []
	var ruins: Array = []
	for i in range(3):
		var at: Vector3 = spot + Vector3(-14.0 + float(i) * 14.0, 0.0, 12.0)
		spots.append(at)
		var b := _make_building("house", at)
		await pframes(2)
		ruins.append(await _raze(b))
	var crew: Array = []
	for i in range(3):
		crew.append(_spawn_worker(spot + Vector3(float(i) * 1.2, 0.0, 0.0)))
	await pframes(3)
	_select(crew)
	await frames(1)
	_rich()
	sm._try_rebuild_ruin(ruins[0])
	await pframes(1)
	var first = (crew[0] as Worker).build_target
	_broke()
	var ref0: int = int(sm.ruin_rebuild_refusals)
	var eaten: bool = bool(sm._try_rebuild_ruin(ruins[1]))
	await pframes(1)
	var intact := true
	for w in crew:
		if (w as Worker).build_target != first or (w as Worker).build_queue_size() != 0:
			intact = false
	verdict("B1 нет ресурсов — руина остаётся, клик съеден (а не марш), отказ засчитан",
		_ruin_alive(ruins[1]) and eaten and int(sm.ruin_rebuild_refusals) == ref0 + 1,
		"руина жива %s, клик съеден %s, отказов %d → %d" % [str(_ruin_alive(ruins[1])),
			str(eaten), ref0, int(sm.ruin_rebuild_refusals)])
	verdict("B2 идущая отстройка после отказа не тронута", first != null and intact)
	_rich()
	sm._try_rebuild_ruin(ruins[1])
	await pframes(1)
	sm._try_rebuild_ruin(ruins[2])
	await pframes(1)
	var qn: int = (crew[0] as Worker).build_queue_size()
	verdict("C1 после пополнения банка две руины встали в очередь", qn == 2, "очередь %d" % qn)
	# Клик по земле — обычный приказ хода игрока
	for w in crew:
		(w as Unit).command_move(spot + Vector3(0.0, 0.0, -10.0), false, Vector3.ZERO, false, true)
	await pframes(2)
	var cleared := true
	for w in crew:
		if (w as Worker).build_queue_size() != 0 or (w as Worker).state == Unit.State.BUILDING:
			cleared = false
	verdict("C2 приказ хода сбрасывает очередь отстройки", cleared)
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units)
	# ── D. СОХРАНЕНИЕ: очередь лежит рядом с делом рабочего ────────────────
	print("\n═════ D. ОЧЕРЕДЬ В СЛЕПКЕ ═════")
	var qsites: Array = []
	for s in get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and not _site_done(s) and (s as Node).has_meta("rebuild_site") \
				and (s as Node3D).global_position.distance_to(spot) < 40.0:
			qsites.append(s)
	qsites.sort_custom(func(a, b): return (a as Node3D).global_position.x < (b as Node3D).global_position.x)
	if qsites.size() < 3:
		verdict("D0 три площадки отстройки для слепка", false, "площадок %d" % qsites.size())
		return
	for s in qsites:
		s.build_time = 9999.0     # не достроить до слепка
	for w in crew:
		(w as Worker).command_build(qsites[0])
		(w as Worker).command_build(qsites[1], true)
		(w as Worker).command_build(qsites[2], true)
	await pframes(2)
	var pos0: Vector3 = (qsites[0] as Node3D).global_position
	var state: Dictionary = preload("res://scripts/SaveLoadManager.gd").capture(main)
	var old = main
	main = null
	get_tree().root.remove_child(old)
	old.queue_free()
	await pframes(3)
	GameManager.pending_load = state
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(14)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	await pframes(6)
	var best_q: int = -1
	var on_first := false
	for u in get_tree().get_nodes_in_group("all_units"):
		if not is_instance_valid(u) or not (u is Worker) or (u as Worker).faction != F:
			continue
		var ww := u as Worker
		var bt: Variant = ww.build_target
		if bt != null and is_instance_valid(bt) and (bt as Node3D).global_position.distance_to(pos0) < 1.0:
			on_first = true
			best_q = maxi(best_q, ww.build_queue_size())
	var marked: int = 0
	for s in get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and (s as Node).has_meta("rebuild_site"):
			marked += 1
	verdict("D1 после загрузки рабочий на первой площадке, в очереди две", on_first and best_q == 2,
		"на первой %s, очередь %d" % [str(on_first), best_q])
	verdict("D2 метка отстройки у площадок пережила слепок", marked >= 3, "с меткой %d" % marked)
