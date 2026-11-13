extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ПОЛНОЕ СОХРАНЕНИЕ (ТЗ 02.11.2026): работа, приказы, недострои, вырубка, имя
## ═══════════════════════════════════════════════════════════════════════════
## Ставит на живой партии: рабочих на дерево и камень, рабочего на недострой,
## срубленное и початое дерево, отряд игрока в бою с замком цели против
## красных, отряд на марше. Снимает слепок, поднимает НОВУЮ сцену Main из
## него (тот же путь, что загрузка из меню) и сверяет, что всё продолжилось.
## Отдельно — имя сейва в файле и в подписи слота.

const _Save := preload("res://scripts/SaveLoadManager.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const P := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const TEST_SLOT := 2

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	# Сторож: корутина, упавшая с ошибкой, не напечатает итог
	get_tree().create_timer(240.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: стенд завис")
		verdict("Z0 стенд дошёл до конца", false)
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
	print("\n═════ ИТОГ qa_save_full: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _quiet() -> void:
	for n in [main.enemy_ai, main.goblin_ai, main.gnoll_ai, main.cav_commander,
			main.lair_director, main.pig_boss_cmd, main.assault_event, main.autosave]:
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)

func _boot() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(14)
	_quiet()
	await pframes(4)

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u := _spawn(kind, fac, at + Vector3(float(i % 5) * 0.6, 0.0, float(i / 5) * 0.6))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _workers() -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(P)):
		if is_instance_valid(u) and u is Worker and not (u as Unit).is_dead():
			out.append(u)
	return out

func _castle() -> Node3D:
	for b in get_tree().get_nodes_in_group(Constants.building_group(P)):
		if is_instance_valid(b) and b is Castle:
			return b
	for b in get_tree().get_nodes_in_group(Constants.building_group(P)):
		if is_instance_valid(b) and b is Building:
			return b
	return null

func _nearest_res(p: Vector3, rtype: int, skip: Array = []) -> ResourceNode:
	var best: ResourceNode = null
	var bd := 1e18
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(n) or n in skip:
			continue
		var r := n as ResourceNode
		if int(r.resource_type) != rtype or r._mine != null and rtype == Constants.RESOURCE_WOOD:
			continue
		var d: float = r.global_position.distance_squared_to(p)
		if d < bd:
			bd = d
			best = r
	return best

func _run() -> void:
	print("\n═════ A. ПОСТАНОВКА ═════")
	await _boot()
	var castle := _castle()
	var ws := _workers()
	# В начале партии крепость ещё не поставлена — опора по рабочим
	verdict("A0 не меньше трёх рабочих", ws.size() >= 3, "рабочих %d" % ws.size())
	if ws.size() < 3:
		_finish()
		return
	var cp: Vector3 = castle.global_position if castle != null else (ws[0] as Node3D).global_position
	# Вырубка: один ствол — в пень, второй — початый наполовину
	var t_cut := _nearest_res(cp + Vector3(40, 0, 40), Constants.RESOURCE_WOOD)
	var t_half := _nearest_res(cp + Vector3(40, 0, 40), Constants.RESOURCE_WOOD, [t_cut])
	var cut_pos: Vector3 = t_cut.global_position
	var half_pos: Vector3 = t_half.global_position
	var half_left: float = t_half.remaining * 0.5
	t_cut.extract(t_cut.remaining)
	t_half.extract(t_half.remaining - half_left)
	# Куча золота (MineCluster — RefCounted, не Node): вылет .exe 02.11.2026
	# 21:33 — `(m as Node).get_instance_id()` на null в _capture_res_nodes на
	# первом автосейве после того, как кто-то копнул золото. Копаем сами
	var gold := _nearest_res(cp, Constants.RESOURCE_GOLD)
	var gold_c := Vector3.INF
	var gold_stock0 := 0.0
	if gold != null and gold._mine != null:
		gold_c = gold._mine.center
		gold_stock0 = float(gold._mine.stock)
		gold.extract(25.0)
	verdict("A1 на карте есть куча золота, и мы её копнули", gold_c.is_finite(),
		"запас %.0f" % gold_stock0)
	# Работа: дерево, камень, стройка
	var wood := _nearest_res(cp, Constants.RESOURCE_WOOD, [t_cut, t_half])
	var stone := _nearest_res(cp, Constants.RESOURCE_STONE)
	(ws[0] as Worker).command_gather(wood)
	if stone != null:
		(ws[1] as Worker).command_gather(stone)
	var site: Building = _CSite.new()
	site.faction = P
	site.target_id = "house"
	site.target_name = "Дом"
	site.build_time = 600.0
	site.build_size = Vector3(4, 3, 4)
	main.world_add(site)
	site.global_position = cp + Vector3(-14.0, 0.0, 10.0)
	(ws[2] as Worker).command_build(site)
	(ws[0] as Worker).carrying_amount = 7.0
	(ws[0] as Worker).carrying_type = Constants.RESOURCE_WOOD
	# Бой с замком игрока и марш — в поле у крепости
	var fp: Vector3 = cp + Vector3(30.0, 0.0, -30.0)
	var ours: Array = _squad("spearman", P, fp, 10)
	var theirs: Array = _squad("warrior", R, fp + Vector3(0.0, 0.0, 4.0), 10)
	for u in ours[1]:
		(u as Unit).command_attack(theirs[1][0], true, false, true)
	var mover: Array = _squad("spearman", P, fp + Vector3(-20.0, 0.0, 0.0), 10)
	var goal: Vector3 = fp + Vector3(-20.0, 0.0, 60.0)
	for u in mover[1]:
		var g: Vector3 = (u as Unit).global_position + Vector3(0.0, 0.0, 60.0)
		(u as Unit).command_move(GameManager.land_target(g), false, Vector3.ZERO, false, true)
	await pframes(30)

	var gath0 := 0
	for w in _workers():
		if is_instance_valid((w as Worker).gather_target):
			gath0 += 1
	var lock0 := 0
	for u in ours[1]:
		if is_instance_valid(u) and not (u as Unit).is_dead() and is_instance_valid((u as Unit)._lock_target):
			lock0 += 1
	var move0 := 0
	for u in mover[1]:
		if (u as Unit).state == Unit.State.MOVING:
			move0 += 1
	print("  до сохранения: добывают %d, под замком %d, идут %d" % [gath0, lock0, move0])

	print("\n═════ B. ИМЯ СЕЙВА ═════")
	var err: String = _Save.save_game(main, TEST_SLOT, "  Перед штурмом холма  ")
	verdict("B1 сохранение с именем записано", err == "", err)
	verdict("B2 имя читается из слота (обрезано по краям)",
		_Save.saved_name(TEST_SLOT) == "Перед штурмом холма", _Save.saved_name(TEST_SLOT))
	verdict("B3 подпись слота показывает имя", _Save.slot_label(TEST_SLOT).contains("Перед штурмом холма"),
		_Save.slot_label(TEST_SLOT))
	var dn: String = _Save.default_save_name()
	verdict("B4 имя по умолчанию — «Сохранение» с датой", dn.begins_with("Сохранение 20"), dn)

	print("\n═════ C. ЗАГРУЗКА В НОВУЮ СЦЕНУ ═════")
	var state: Dictionary = _Save.load_state(TEST_SLOT)
	verdict("C0 слепок читается из файла", not state.has("__error"))
	var rn_src: Variant = state.get("res_nodes")
	var mines_n: int = -1
	if rn_src is Dictionary:
		mines_n = ((rn_src as Dictionary).get("mines", []) as Array).size()
	verdict("C0б выработка кучи золота попала в слепок (куч %d)" % mines_n, mines_n >= 1)
	var old = main
	main = null
	get_tree().root.remove_child(old)
	old.queue_free()
	await pframes(3)
	GameManager.pending_load = state
	await _boot()
	await pframes(10)

	var gath1 := 0
	var carry_ok := false
	var builder_ok := false
	for w in _workers():
		var ww := w as Worker
		if is_instance_valid(ww.gather_target):
			gath1 += 1
		if ww.carrying_amount >= 6.9 and ww.carrying_type == Constants.RESOURCE_WOOD:
			carry_ok = true
		if is_instance_valid(ww.build_target):
			builder_ok = true
	verdict("C1 рабочие продолжают добычу: %d (было %d)" % [gath1, gath0], gath1 >= gath0 and gath0 > 0)
	verdict("C2 груз рабочего сохранён (7 дерева)", carry_ok)
	var sites: Array = get_tree().get_nodes_in_group("construction_sites")
	verdict("C3 недострой восстановлен", sites.size() >= 1, "площадок %d" % sites.size())
	verdict("C4 строитель вернулся на недострой", builder_ok)
	var stump_ok := true
	var half_ok := false
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(n):
			continue
		var gp: Vector3 = (n as Node3D).global_position
		if Vector2(gp.x - cut_pos.x, gp.z - cut_pos.z).length() < 0.05:
			stump_ok = false
		if Vector2(gp.x - half_pos.x, gp.z - half_pos.z).length() < 0.05:
			half_ok = absf((n as ResourceNode).remaining - half_left) < 0.5
	verdict("C5 срубленное дерево осталось пнём", stump_ok)
	var gold_ok := false
	var gold_now := -1.0
	if gold_c.is_finite():
		for n in get_tree().get_nodes_in_group("resource_nodes"):
			if not is_instance_valid(n) or (n as ResourceNode)._mine == null:
				continue
			var mc = (n as ResourceNode)._mine
			if (mc.center as Vector3).distance_to(gold_c) < 0.5:
				gold_now = float(mc.stock)
				gold_ok = absf(gold_now - (gold_stock0 - 25.0)) < 0.5
				break
	verdict("C9 куча золота после загрузки: запас %.0f (было %.0f − 25)" % [gold_now, gold_stock0], gold_ok)
	verdict("C6 початое дерево сохранило остаток %.0f" % half_left, half_ok)
	var lock1 := 0
	var move1 := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(P)):
		var un := u as Unit
		if un == null or un.is_dead() or un is Worker:
			continue
		if is_instance_valid(un._lock_target):
			lock1 += 1
		elif un.state == Unit.State.MOVING and un.move_target.distance_to(goal) < 12.0:
			move1 += 1
	verdict("C7 дерущиеся помнят цель под замком: %d (было %d)" % [lock1, lock0],
		lock0 > 0 and lock1 >= int(lock0 * 0.8))
	verdict("C8 марширующие идут к прежней точке: %d (было %d)" % [move1, move0],
		move0 > 0 and move1 >= int(move0 * 0.8))
	_finish()
