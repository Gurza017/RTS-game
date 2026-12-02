extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД «КРАСНЫЙ НЕ ДОБЫВАЕТ У КРЕПОСТИ ИГРОКА» (ТЗ 28.11.2026, п. 10;
## ручка ai_res_keepout, Main.AI_RES_KEEPOUT_M)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main с красным ИИ. Крепость игрока ставится в 25 м от жилы
## (дерева), лежащей в 60-160 м от базы красного.
##   A поиск жилы от крепости игрока с запретом — ничего ближе 65 м; без
##     запрета находится жила в этом круге (стенд кусается);
##   B четырёх рабочих красного посылают к этой жиле — экономика ИИ
##     переназначает их, за 20 с ни у кого цель не в круге;
##   C праздный рабочий красного у самой крепости игрока сам выбирает жилу
##     вне круга;
##   D за 3 игровые минуты ни склада, ни стройки склада красного в круге.
##   <godot> --headless --path . res://qa_red_keep/Test.tscn -- nowait=1
const _Opt := preload("res://scripts/perf_config.gd")
const _MainS := preload("res://scripts/Main.gd")
var main = null
var _pass := 0
var _fail := 0
var _done := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_red_keep: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _red_workers() -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group("enemy_units"):
		if is_instance_valid(u) and u is Worker and not (u as Worker).is_dead():
			out.append(u)
	return out

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(60)
	for n in ["assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd", "raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	var red_c: Node3D = null
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold():
			red_c = b
			break
	if red_c == null:
		verdict("A0 у красного есть крепость", false)
		_finish()
		return
	var rp: Vector3 = red_c.global_position
	# Жила-приманка: дерево в 60-160 м от базы красного
	var bait: ResourceNode = null
	for n2 in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n2 as ResourceNode
		if rn == null or not is_instance_valid(rn) or rn.resource_type != Constants.RESOURCE_WOOD or rn.remaining <= 0.0:
			continue
		var d: float = _d2(rn.global_position, rp)
		if d >= 60.0 and d <= 160.0:
			bait = rn
			break
	if bait == null:
		verdict("A0 нашлось дерево в 60-160 м от базы красного", false)
		_finish()
		return
	var away: Vector3 = bait.global_position - rp
	away.y = 0.0
	away = away.normalized()
	var cp: Vector3 = bait.global_position + away * 25.0
	var pc := Castle.new()
	pc.faction = Constants.FACTION_PLAYER
	main.world_add(pc)
	pc.global_position = Vector3(cp.x, GameManager.get_terrain_height(cp.x, cp.z), cp.z)
	await pframes(10)
	var lim: float = _MainS.AI_RES_KEEPOUT_M
	print("СТЕНД qa_red_keep: база красного (%.0f, %.0f), приманка в %.0f м от неё, крепость игрока (%.0f, %.0f), круг %.0f м" % [
		rp.x, rp.z, _d2(bait.global_position, rp), cp.x, cp.z, lim])
	# A: поиск жилы от крепости игрока
	var pts: Array = main.res_keepout_points(Constants.FACTION_ENEMY)
	var got = main.find_nearest_resource(cp, Constants.RESOURCE_WOOD, pts)
	var got0 = main.find_nearest_resource(cp, Constants.RESOURCE_WOOD, [])
	var dg: float = _d2((got as Node3D).global_position, cp) if got != null else INF
	var dg0: float = _d2((got0 as Node3D).global_position, cp) if got0 != null else INF
	verdict("A1 точек запрета у красного = 1 (крепость игрока)", pts.size() == 1, "%d" % pts.size())
	verdict("A2 поиск с запретом не даёт жилу ближе %.0f м" % lim, dg >= lim, "%.1f м" % dg)
	verdict("A3 без запрета нашлась жила в круге (стенд кусается)", dg0 < lim, "%.1f м" % dg0)
	# B: рабочих красного шлют к приманке
	var ws: Array = _red_workers()
	var sent: Array = ws.slice(0, mini(4, ws.size()))
	for w in sent:
		(w as Worker).command_gather(bait)
	var rec0: int = int(main.enemy_ai.res_keepout_recalls)
	var bad_end := 0
	for _k in range(40):
		await pframes(30)
	for w2 in sent:
		var wk := w2 as Worker
		if not is_instance_valid(wk) or wk.is_dead():
			continue
		var gt = wk.gather_target
		if gt != null and is_instance_valid(gt) and _d2((gt as Node3D).global_position, cp) < lim:
			bad_end += 1
	verdict("B1 посланные к жиле у крепости игрока переназначены (за 20 с цель в круге у 0 из %d)" % sent.size(),
		bad_end == 0 and sent.size() > 0, "в круге %d, переназначений %d" % [bad_end, int(main.enemy_ai.res_keepout_recalls) - rec0])
	# C: праздный рабочий красного у крепости игрока
	var w3 := Worker.new()
	w3.faction = Constants.FACTION_ENEMY
	main.world_add(w3)
	var wp: Vector3 = cp - away * 6.0
	w3.global_position = Vector3(wp.x, GameManager.get_terrain_height(wp.x, wp.z), wp.z)
	for _k2 in range(30):
		await pframes(30)
	var gt3 = w3.gather_target if is_instance_valid(w3) else null
	var d3: float = _d2((gt3 as Node3D).global_position, cp) if gt3 != null and is_instance_valid(gt3) else INF
	verdict("C1 рабочий красного у крепости игрока берёт жилу вне круга", d3 >= lim,
		"цель в %s м, состояние %d" % ["—" if d3 == INF else "%.1f" % d3, w3.state if is_instance_valid(w3) else -1])
	# D: три игровые минуты — склад красного в круг не встаёт
	Engine.physics_ticks_per_second = 240
	Engine.max_physics_steps_per_frame = 32
	Engine.time_scale = 4.0
	var t0: float = Unit.game_sec
	var worst := INF
	while Unit.game_sec - t0 < 180.0:
		await pframes(240)
		for grp in ["enemy_buildings", "construction_sites"]:
			for b2 in get_tree().get_nodes_in_group(grp):
				if not is_instance_valid(b2) or not (b2 is Building) or (b2 as Building).faction != Constants.FACTION_ENEMY:
					continue
				var bid: String = (b2 as Building).building_id
				if b2.get("target_id") != null:
					bid = String(b2.get("target_id"))
				if bid == "storehouse":
					worst = minf(worst, _d2(b2.global_position, cp))
		for w4 in _red_workers():
			var g4 = (w4 as Worker).gather_target
			if g4 != null and is_instance_valid(g4) and _d2((g4 as Node3D).global_position, cp) < lim:
				worst = minf(worst, -1.0)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	verdict("D1 за 3 мин ни склада, ни жилы красного в круге %.0f м" % lim, worst >= lim,
		"ближайший склад %s" % ("нет" if worst == INF else ("жила в круге" if worst < 0.0 else "%.0f м" % worst)))
	_finish()
