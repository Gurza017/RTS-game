extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_RED_CASTLES — ТЗ 05.11.2026 (второе письмо), п. 7: вторая и третья
## крепости красного у золотых рудников (scripts/ai/RedCastles.gd, ручка
## perf_config.ai_multi_castle).
## ═══════════════════════════════════════════════════════════════════════════
##   A при полной базе и ресурсах красный закладывает крепость в
##     AI_CASTLE2_MINE_MIN..MAX м от золотого рудника и не ближе HOME_MIN к главной
##   B вокруг неё — не больше AI_CASTLE2_TOWERS вышек, и они поставлены
##   C вышки получают укрепление (fort_level ≥ 1) и баллисту (нет API — пропуск)
##   F ручка выключена — новой крепости нет
##   D третья крепость — у второго рудника, четвёртой нет
##   E пала главная — главной стала живая новая, охрана переехала;
##     _faction_beaten ложно, пока стоит новая, истинно после сноса всех
##   G _red_beaten: ложно при живой новой крепости, истинно после сноса всего
## База ставится кодом (готовые постройки), стройплощадки достраиваются
## стендом (_complete) — проверяется РЕШЕНИЕ ИИ, а не темп рабочих.
## Числа — из конфига (ai_start_army_limit), стенд проверяет свойства.

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const F := Constants.FACTION_ENEMY

var main: Node = null
var ai = null
var _pass := 0
var _fail := 0
var _done := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0, true).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_fail += 1
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func skipped(t: String, why: String) -> void:
	print("  ВЕРДИКТ %s: ПРОПУЩЕНО — %s" % [t, why])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_red_castles: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

static func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _place(id: String, at: Vector3) -> Building:
	var b: Building = _CSite.make_building(id)
	if b == null:
		return null
	b.faction = F
	main.world_add(b)
	var p: Vector3 = GameManager.land_target(at)
	b.global_position = Vector3(p.x, main.get_terrain_height(p.x, p.z), p.z)
	return b

func _sites(id: String = "") -> Array:
	var out: Array = []
	for s in get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and int(s.get("faction")) == F \
				and (id.is_empty() or String(s.get("target_id")) == id):
			out.append(s)
	return out

## Достроить все площадки красного сразу
func _complete_sites() -> void:
	for s in _sites():
		s.call("_complete")
	await pframes(3)

func _strongholds() -> Array:
	return ai.castles.strongholds()

func _nearest_mine_d(p: Vector3) -> float:
	var best := INF
	for grp in ["neutral_buildings", "enemy_buildings", "player_buildings", "goblin_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(b) and b is Mine:
				best = minf(best, _d2((b as Node3D).global_position, p))
	return best

## Такты стройки до появления площадки крепости (прочие площадки достраиваются)
func _drive_castle(max_steps: int) -> Node:
	for _i in range(max_steps):
		ai._construction(ai._find_castle())
		var cs: Array = _sites("castle")
		if not cs.is_empty():
			return cs[0]
		await _complete_sites()
	return null

func _kill(b: Node) -> void:
	if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
		(b as Building).take_damage(1e9)

func _kill_units() -> void:
	var victims: Array = get_tree().get_nodes_in_group("enemy_units").duplicate()
	for lu in GameManager._live_units:
		if is_instance_valid(lu) and lu is Unit and int((lu as Unit).faction) == F:
			victims.append(lu)
	for u in victims:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			if (u as Unit).garrisoned:
				(u as Unit).garrisoned = false
			(u as Unit).take_damage(1e9)
	await pframes(4)

func _run() -> void:
	_Opt.ai_multi_castle = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(8)
	ai = main.enemy_ai
	if ai == null:
		verdict("A0 узел ИИ красного есть", false)
		_finish()
		return
	ai.set_process(false)
	if main.goblin_ai != null:
		main.goblin_ai.set_process(false)
	ai._peace_over = true
	# Экономика v2 и опорные точки заняли бы слот стройки своими площадками
	_Opt.ai_eco_v2 = false
	_Opt.ai_strongpoint = false
	var castle: Castle = ai._find_castle()
	if castle == null:
		verdict("A0 у красного есть главная крепость", false)
		_finish()
		return
	# ── База: барак, кузница, стрелковая, дома, пограничные башни ──
	var fd: Vector3 = castle.front_dir()
	var sd := Vector3(-fd.z, 0.0, fd.x)
	var cp: Vector3 = castle.global_position
	_place("barracks", cp + fd * 2.0 + sd * 8.0)
	_place("smithy", cp + fd * 2.0 - sd * 8.0)
	_place("archery", cp + fd * 2.0 + sd * 16.0)
	for i in range(_AICfg.AI_CASTLE2_HOUSES):
		_place("house", ai._house_spot(castle, i))
	await pframes(3)
	for _k in range(_AICfg.AI_TOWERS):
		var tsp: Vector3 = ai._tower_spot(castle, 0)
		if tsp.x != INF:
			_place("tower", tsp)
			await pframes(2)
	for r in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.add_resource(F, r, 400000.0)
	await pframes(3)
	print("  главная %s, рудников-кандидатов %d, пограничных башен %d, домов %d" % [
		str(cp), ai.castles.gold_mines().size(), ai._towers_count(castle), ai._houses_count()])

	# ═════ A ═════
	print("\n═════ A. НОВАЯ КРЕПОСТЬ У РУДНИКА ═════")
	ai.castles.last_castle_ms = -1000000000
	var site: Node = await _drive_castle(8)
	var sp: Vector3 = (site as Node3D).global_position if site != null else Vector3.INF
	var dm: float = _nearest_mine_d(sp) if site != null else INF
	var dh: float = _d2(sp, cp) if site != null else 0.0
	verdict("A1 заложена крепость у золотого рудника (%.0f-%.0f м) и не ближе %.0f м к главной" % [
		_AICfg.AI_CASTLE2_MINE_MIN, _AICfg.AI_CASTLE2_MINE_MAX, _AICfg.AI_CASTLE2_HOME_MIN],
		site != null and dm >= _AICfg.AI_CASTLE2_MINE_MIN - 0.5 and dm <= _AICfg.AI_CASTLE2_MINE_MAX + 0.5
		and dh >= _AICfg.AI_CASTLE2_HOME_MIN,
		"площадка %s, до рудника %.1f м, до главной %.1f м, причина «%s»" % [
			str(sp), dm, dh, ai.castles.last_hold])
	verdict("A2 закладка в проходимой точке", site != null and GameManager.is_passable(sp.x, sp.z))
	ai.castles.last_castle_ms = -1000000000
	ai._construction(castle)
	verdict("A3 вторая крепость, пока первая строится, не закладывается", _sites("castle").size() <= 1,
		"площадок крепости %d" % _sites("castle").size())
	# Пауза снова в силе: третья крепость — только в блоке D
	ai.castles.last_castle_ms = Unit.game_ms()
	await _complete_sites()
	var outs: Array = ai.castles.outposts(castle)
	var o1: Castle = (outs[0] as Castle) if not outs.is_empty() else null
	verdict("A4 крепость достроена, главная прежняя", o1 != null and ai._find_castle() == castle,
		"новых крепостей %d" % outs.size())
	if o1 == null:
		_finish()
		return
	var dp: Node = GameManager.get_nearest_dropoff(F, o1.global_position + Vector3(2, 0, 2))
	verdict("A5 новая крепость — склад для рабочих рядом", dp == o1)

	# ═════ B ═════
	print("\n═════ B. ВЫШКИ ВОКРУГ НОВОЙ КРЕПОСТИ ═════")
	for _i in range(12):
		ai._construction(castle)
		await _complete_sites()
	var tws: Array = ai.castles.towers_near(o1.global_position, ai.castles.OUTPOST_TOWER_R)
	verdict("B1 вокруг новой крепости %d вышки (≤ %d, не меньше двух)" % [tws.size(), _AICfg.AI_CASTLE2_TOWERS],
		tws.size() >= mini(2, _AICfg.AI_CASTLE2_TOWERS) and tws.size() <= _AICfg.AI_CASTLE2_TOWERS)
	var foe: Vector3 = ai._player_base_pos()
	var front_ok := true
	for t in tws:
		var tp: Vector3 = (t as Node3D).global_position
		if _d2(tp, foe) > _d2(o1.global_position, foe) + _AICfg.AI_CASTLE2_TOWER_DIST * 0.7:
			front_ok = false
	verdict("B2 вышки — не в тылу крепости (сторона к противнику)", front_ok and not tws.is_empty())
	verdict("B3 вышки новой крепости не считаются пограничными",
		ai._towers_count(castle) == _AICfg.AI_TOWERS, "пограничных %d" % ai._towers_count(castle))

	# ═════ C ═════
	print("\n═════ C. УКРЕПЛЕНИЕ И БАЛЛИСТЫ ═════")
	var has_bal := false
	for t in tws:
		if (t as Object).has_method("ballista_start"):
			has_bal = true
	for _i in range(16):
		ai.castles.tick(castle)
		for t in tws:
			if is_instance_valid(t) and (t as Object).has_method("fort_busy") and bool(t.call("fort_busy")):
				t.set("_fort_left", 0.01)
		await pframes(4)
	var fort_all := not tws.is_empty()
	for t in tws:
		if int(t.get("fort_level")) < 1:
			fort_all = false
	verdict("C1 все вышки новой крепости укреплены (fort_level ≥ 1)", fort_all,
		"заказов укрепления %d" % ai.castles.fort_starts)
	if not has_bal:
		skipped("C2 баллисты на вышках", "API баллист в Tower.gd нет")
	elif not ai.castles.ballista_enabled():
		skipped("C2 баллисты на вышках", "тумблер баллист выключен")
	else:
		var any_inst := false
		for t in tws:
			if (t as Object).has_method("ballista_installed") and bool(t.call("ballista_installed")):
				any_inst = true
		verdict("C2 баллисты заказаны ИИ", ai.castles.ballista_starts > 0 or any_inst,
			"заказов %d" % ai.castles.ballista_starts)

	# ═════ F ═════
	print("\n═════ F. РУЧКА ВЫКЛЮЧЕНА ═════")
	_Opt.ai_multi_castle = false
	# Прежний _find_castle при выключенной ручке берёт «первую в группе», и
	# пик построек пересчитался бы по чужой крепости: память пика — как была
	var peak_saved: Dictionary = (ai._peak_bld as Dictionary).duplicate()
	ai.castles.last_castle_ms = -1000000000
	for _i in range(6):
		ai._construction(ai._find_castle())
		await _complete_sites()
	verdict("F1 ручка ai_multi_castle=false — новой крепости нет", _sites("castle").is_empty()
		and _strongholds().size() == 2, "крепостей %d" % _strongholds().size())
	_Opt.ai_multi_castle = true
	ai._peak_bld = peak_saved

	# ═════ D ═════
	print("\n═════ D. ТРЕТЬЯ КРЕПОСТЬ, ЧЕТВЁРТОЙ НЕТ ═════")
	ai.castles.last_castle_ms = Unit.game_ms()
	ai._construction(castle)
	verdict("D0 пауза AI_CASTLE2_GAP_SEC держит закладку", _sites("castle").is_empty(),
		"причина «%s»" % ai.castles.last_hold)
	ai.castles.last_castle_ms = -1000000000
	var site2: Node = await _drive_castle(8)
	var sp2: Vector3 = (site2 as Node3D).global_position if site2 != null else Vector3.INF
	var dm2: float = _nearest_mine_d(sp2) if site2 != null else INF
	verdict("D1 третья крепость — у другого рудника, далеко от первых двух",
		site2 != null and dm2 <= _AICfg.AI_CASTLE2_MINE_MAX + 0.5
		and _d2(sp2, o1.global_position) >= _AICfg.AI_CASTLE2_HOME_MIN and _d2(sp2, cp) >= _AICfg.AI_CASTLE2_HOME_MIN,
		"площадка %s, до рудника %.1f, причина «%s»" % [str(sp2), dm2, ai.castles.last_hold])
	await _complete_sites()
	ai.castles.last_castle_ms = -1000000000
	for _i in range(6):
		ai._construction(castle)
		var bad := not _sites("castle").is_empty()
		await _complete_sites()
		if bad:
			break
	verdict("D2 четвёртой нет: крепостей ровно %d" % _AICfg.AI_CASTLES_MAX,
		_strongholds().size() == _AICfg.AI_CASTLES_MAX, "крепостей %d, причина «%s»" % [
			_strongholds().size(), ai.castles.last_hold])

	# ═════ E ═════
	print("\n═════ E. ПАЛА ГЛАВНАЯ; УСЛОВИЕ РАЗГРОМА ═════")
	await _kill_units()
	_kill(castle)
	await pframes(6)
	await _kill_units()
	var nc: Castle = ai._find_castle()
	var g = main.get("enemy_guard")
	verdict("E1 главной стала живая новая крепость", nc != null and nc != castle and not nc.is_dead())
	verdict("E2 охрана переехала к новой главной", g == null or not is_instance_valid(g) or g.get("castle") == nc,
		"охрана %s" % ("нет" if g == null else str(g.get("castle"))))
	ai.tick()
	await pframes(2)
	verdict("E3 при живой новой крепости «новая главная» не закладывается",
		nc != null and _sites("castle").is_empty())
	var beaten1: bool = bool(main.call("_faction_beaten", "enemy_units", "enemy_buildings"))
	verdict("E4 _faction_beaten ложно, пока стоит новая крепость", not beaten1)
	verdict("G1 _red_beaten ложно, пока стоит новая крепость", not bool(main.call("_red_beaten")))
	for c in _strongholds():
		_kill(c)
	await pframes(6)
	await _kill_units()
	var beaten2: bool = bool(main.call("_faction_beaten", "enemy_units", "enemy_buildings"))
	verdict("E5 _faction_beaten истинно после сноса всех крепостей", beaten2,
		"крепостей %d" % _strongholds().size())
	for _i in range(6):
		var rest: Array = []
		for b in get_tree().get_nodes_in_group("enemy_buildings"):
			if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
				rest.append(b)
		if rest.is_empty():
			break
		for b in rest:
			_kill(b)
		await pframes(3)
		await _kill_units()
	verdict("G2 _red_beaten истинно после сноса всего", bool(main.call("_red_beaten")))
	_finish()
