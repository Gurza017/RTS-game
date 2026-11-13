extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_red_scenarios — МАКРО-СЦЕНАРИИ КРАСНОГО ИИ (ТЗ 13.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Сценарий — параметры и ворота поверх модулей (scripts/ai/RedScenario.gd).
## Стенд проверяет СВОЙСТВА, числа берёт из таблицы сценария и конфига:
##   T — выбор: жребий по зерну детерминирован и даёт все три сценария, свой
##       генератор (общий поток randi не сдвигается), ручка red_scenario
##       выбирает принудительно, вне меню — classic, classic отдаёт числа
##       конфига (нейтрален, как Normal у сложности), сценарий переживает
##       сохранение (meta.phases) без повторного буста;
##   D — «Защита» на живой карте с часа мира до eco_until + 60 с: стартовый
##       буст, армия не нанимается до eco_until, ни один боец красного не
##       выходит за подножие базы, вышки закладываются, после eco_until найм
##       пошёл; рудник — нижний; рейдов, вылазок, брода нет;
##   P — «Пассив»: рейдов за 10 минут часов ИИ не больше 600/интервал + 1 и
##       меньше, чем у classic; вылазки на троллей реже конфига;
##   A — «Атака»: штурм выходит группой не меньше 3 отрядов (assault_group),
##       остальные ждут резервом, следующая группа — через group_gap_sec;
##       classic в том же раскладе выпускает волну целиком.
## Запуск: godot --headless --path . res://qa_red_scenarios/Test.tscn [-- only=tdpa]

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _Scn := preload("res://scripts/ai/RedScenario.gd")
const _SL := preload("res://scripts/SaveLoadManager.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const R := Constants.FACTION_ENEMY
const P := Constants.FACTION_PLAYER

var main = null
var ai = null
var castle: Castle = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only := "tdpa"
var _done := false
var _mine: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(1500.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 1500 с")
		verdict("Z сторож: стенд дошёл до конца", false)
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	_Opt.red_scenario = "auto"
	print("\n═════ ИТОГ qa_red_scenarios: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _unit(uid: String, at: Vector3, fac: int = R) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	_mine.append(u)
	return u

func _squad(uid: String, at: Vector3, n: int, fac: int = R) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var men: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3((float(i % 6) - 2.5) * 0.65, 0.0, float(i / 6) * 0.65)
		var u: Unit = _unit(uid, p, fac)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _group(uid: String, men: Array, role: String, target: Vector3) -> Dictionary:
	var sq := {
		"type": uid, "members": men.duplicate(), "role": role,
		"target": target, "issued": false,
		"flank_side": 0, "flank_close": false, "peak": men.size(),
	}
	ai.squads.append(sq)
	return sq

func _kill_all() -> void:
	for u in _mine:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1.0e12)
	_mine.clear()
	ai.squads.clear()

func _run() -> void:
	seed(1311)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	_Opt.squad_probes = false
	GameManager.truce_override = 0
	ai = main.enemy_ai
	if ai.red.ai == null:
		ai.red.ai = ai
	castle = ai._find_castle()
	if castle == null:
		verdict("0 крепость красного есть", false)
		_finish()
		return
	ai._home_pos = castle.global_position
	if "t" in _only: _t_pick()
	if "d" in _only: await _d_defense()
	main.enemy_ai.set_process(false)
	if "p" in _only: _p_passive()
	if "a" in _only: await _a_attack()
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# T. ВЫБОР, НЕЙТРАЛЬНОСТЬ, СОХРАНЕНИЕ
# ═════════════════════════════════════════════════════════════════════════════
func _t_pick() -> void:
	print("\n═════ T. Выбор сценария ═════")
	var seen: Dictionary = {}
	var stable := true
	for s in range(1, 61):
		var k: String = _Scn.draw_for_seed(s * 7919)
		seen[k] = int(seen.get(k, 0)) + 1
		stable = stable and _Scn.draw_for_seed(s * 7919) == k
	print("  жребий по 60 зёрнам: %s" % str(seen))
	verdict("T1 жребий детерминирован и даёт все три сценария %s" % str(seen),
		stable and seen.has(_Scn.DEFENSE) and seen.has(_Scn.PASSIVE) and seen.has(_Scn.ATTACK))
	seed(4242)
	var a0: int = randi()
	seed(4242)
	_Scn.draw_for_seed(123456)
	var a1: int = randi()
	verdict("T2 жребий на своём генераторе: общий поток randi не сдвинут", a0 == a1)
	var sc = _Scn.new()
	var was_menu: bool = _Scn.menu_match
	_Opt.red_scenario = "auto"
	_Scn.menu_match = false
	sc.pick(777)
	var off_menu: String = sc.name
	_Scn.menu_match = true
	sc.pick(777)
	var in_menu: String = sc.name
	_Opt.red_scenario = "attack"
	sc.pick(777)
	var forced: String = sc.name
	_Opt.red_scenario = "auto"
	_Scn.menu_match = was_menu
	verdict("T3 вне меню — classic (%s), из меню — жребий (%s = %s), ручка — принудительно (%s)" % [
		off_menu, in_menu, _Scn.draw_for_seed(777), forced],
		off_menu == _Scn.CLASSIC and in_menu == _Scn.draw_for_seed(777) and forced == _Scn.ATTACK)
	var c = _Scn.new()
	var neutral: bool = c.eco_until() == 0.0 and c.start_bonus() == 0.0 and c.towers() == _AICfg.AI_TOWERS \
		and c.mine_target() == "" and c.mine_from() == 0.0 and c.castles_max() == _AICfg.AI_CASTLES_MAX \
		and c.castle_gap_sec() == _AICfg.AI_CASTLE2_GAP_SEC and c.raids() and c.hunts() and c.ford() \
		and c.recap() and c.corps() and c.raid_interval() == _AICfg.RAID_INTERVAL_SEC \
		and c.hunt_interval() == _AICfg.HUNT_INTERVAL_SEC and c.map_control() == _AICfg.MAP_CONTROL_FRACTION \
		and c.retal_reach() == 0.0 and c.assault_at() == _AICfg.AI_ASSAULT_AT_SEC \
		and c.assault_frac() == _AICfg.ASSAULT_READY_FRACTION and c.assault_group() == 0 and not c.goblin_targets()
	verdict("T4 classic нейтрален: все числа — из конфига", neutral)
	verdict("T5 строка лога сценария: «%s»" % c.log_line(), c.log_line().find("сценарий") >= 0)
	# Сохранение: фазы несут имя сценария; загрузка ставит его без буста
	var keep: String = ai.scn.name
	ai.scn.force(_Scn.PASSIVE, "стенд")
	var ph: Dictionary = _SL._capture_phases(main)
	ai.scn.force(_Scn.CLASSIC, "стенд")
	ai.scn.boost_done = false
	_SL._restore_phases(main, {"phases": ph, "clock": 1000.0})
	verdict("T6 сценарий переживает сохранение: %s → %s, буст не повторяется %s" % [
		str(ph.get("ai_scenario")), ai.scn.name, str(ai.scn.boost_done)],
		String(ph.get("ai_scenario", "")) == _Scn.PASSIVE and ai.scn.name == _Scn.PASSIVE and ai.scn.boost_done)
	ai.scn.force(keep, "стенд")

# ═════════════════════════════════════════════════════════════════════════════
# D. «ЗАЩИТА» НА ЖИВОЙ КАРТЕ
# ═════════════════════════════════════════════════════════════════════════════
func _count_bld(id: String) -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if is_instance_valid(b) and (b as Building).building_id == id and not (b as Building).is_dead():
			n += 1
	for s in get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and (s as Building).faction == R and String(s.target_id) == id:
			n += 1
	return n

func _place(id: String, off: Vector2) -> void:
	if _count_bld(id) > 0:
		return
	var f: Vector3 = castle.front_dir()
	var sd := Vector3(-f.z, 0.0, f.x)
	var b: Building = _CSite.make_building(id)
	b.faction = R
	main.world_add(b)
	b.global_position = GameManager.land_target(castle.global_position + f * off.x + sd * off.y)

## Боевой найм красного в очередях построек (не рабочие)
func _combat_queued() -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if not is_instance_valid(b) or not (b is Building):
			continue
		var q: Variant = b.get("production_queue")
		if q == null:
			continue
		for e in (q as Array):
			var uid: String = ""
			if e is Dictionary:
				uid = String((e as Dictionary).get("name", ""))
			else:
				uid = String(e)
			if uid != "" and uid != "worker":
				n += 1
	return n

func _d_defense() -> void:
	print("\n═════ D. «Защита» на живой карте ═════")
	ai.scn.force(_Scn.DEFENSE, "стенд")
	ai.scn.boost_done = false
	var g0: float = ResourceManager.get_amount(R, Constants.RESOURCE_GOLD)
	ai._scenario_boost()
	var g1: float = ResourceManager.get_amount(R, Constants.RESOURCE_GOLD)
	verdict("D0 стартовый буст склада: золото %.0f → %.0f (+%d%%)" % [g0, g1, int(ai.scn.start_bonus() * 100.0)],
		absf(g1 - g0 * (1.0 + ai.scn.start_bonus())) < 1.0)
	# База отстроена (бараки, кузница, стрелковая, дома) — дальше очередь за вышками
	_place("barracks", Vector2(2.0, 8.0))
	_place("smithy", Vector2(2.0, -8.0))
	_place("archery", Vector2(2.0, 16.0))
	for res in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(R, res, 30000.0)
	var eco_until: float = ai.scn.eco_until()
	var path_len: float = castle.global_position.distance_to(ai._player_base_pos())
	var foot: float = ai.scn.foot_radius(path_len)
	var towers0: int = ai._towers_count(castle) + ai._sites_count("tower")
	var slots: int = ai._tower_slots(castle).size()
	print("  подножие базы %.0f м (путь до игрока %.0f), вышек сценария %d (сверх %d), слотов %d, было %d" % [
		foot, path_len, ai.scn.towers(), ai.scn.towers_add(), slots, towers0])
	# С часа мира до конца экономики + минута — ускорением ×4, ИИ живёт сам
	ai.clock = _AICfg.PEACE_SECONDS - 30.0
	ai._peace_timer = ai.clock
	ai._peace_over = false
	Engine.physics_ticks_per_second = 240
	Engine.max_physics_steps_per_frame = 28
	Engine.time_scale = 4.0
	var worst_out := 0.0
	var worst_who := ""
	var trained_early := 0
	var squads_early := 0
	var raids0: int = ai.raids_launched
	var hunts0: int = ai.red.hunts_launched
	var towers_max: int = towers0
	var trained_after := false
	var t_wall: int = Time.get_ticks_msec()
	while ai.clock < eco_until + 60.0 and Time.get_ticks_msec() - t_wall < 900000:
		await pframes(20)
		var c: Vector3 = castle.global_position
		for n in get_tree().get_nodes_in_group("enemy_units"):
			if not is_instance_valid(n) or n is Worker or (n as Unit).is_dead() or (n as Unit).garrisoned:
				continue
			var d: float = Vector2((n as Node3D).global_position.x - c.x, (n as Node3D).global_position.z - c.z).length()
			if ai.clock < eco_until and d > worst_out:
				worst_out = d
				worst_who = "%s отряд %d" % [(n as Unit).stat_id, (n as Unit).squad_id]
		if ai.clock < eco_until:
			trained_early += _combat_queued()
			squads_early = maxi(squads_early, ai.squads.size())
		elif _combat_queued() > 0 or ai.squads.size() > 0:
			trained_after = true
		towers_max = maxi(towers_max, ai._towers_count(castle) + ai._sites_count("tower"))
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	print("  часы ИИ %.0f; дальше всех от крепости до %.0f с: %.1f м (%s); вышек было %d — стало %d; последнее: %s" % [
		ai.clock, eco_until, worst_out, worst_who, towers0, towers_max, ai.last_action.left(200)])
	verdict("D1 до %.0f с армия не нанимается: заказов %d, отрядов ИИ %d" % [eco_until, trained_early, squads_early],
		trained_early == 0 and squads_early == 0)
	verdict("D2 до %.0f с ни один боец не выходит за подножие базы: дальше всех %.1f м ≤ %.0f" % [eco_until, worst_out, foot],
		worst_out <= foot)
	verdict("D3 база застраивается вышками: %d → %d (слотов %d ≥ %d)" % [towers0, towers_max, slots, ai.scn.towers()],
		towers_max > towers0 and slots >= ai.scn.towers())
	verdict("D4 после %.0f с найм армии пошёл" % eco_until, trained_after)
	verdict("D5 ни рейдов, ни вылазок: рейдов %d, вылазок %d" % [ai.raids_launched - raids0, ai.red.hunts_launched - hunts0],
		ai.raids_launched == raids0 and ai.red.hunts_launched == hunts0)
	var lm: Node3D = ai.lower_mine()
	var goal: Node3D = ai._mine_goal()
	var spot: Vector3 = main.ai_mine_spot()
	var near_all := true
	if lm != null:
		for m in ai._foreign_mines() + ai._own_mines():
			if Vector2((m as Node3D).global_position.x - spot.x, (m as Node3D).global_position.z - spot.z).length() \
					< Vector2(lm.global_position.x - spot.x, lm.global_position.z - spot.z).length() - 0.01:
				near_all = false
	verdict("D6 цель рудника — нижний (ближайший к нижней горушке %s)" % str(spot.round()),
		lm != null and goal == lm and near_all)
	# Ворота модулей на синтетике: брод и рейд не берут отряд
	_kill_all()
	await pframes(4)
	var rest: Array = []
	for i in range(_AICfg.FORD_MIN_SQUADS + 1):
		var s: Array = _squad("spearman" if i % 2 == 0 else "archer", castle.global_position + castle.front_dir() * 14.0 + Vector3(float(i) * 4.0, 0, 0), 3)
		rest.append(_group("spearman" if i % 2 == 0 else "archer", s[1], ai.ROLE_GUARD, castle.global_position))
	var left: Array = ai.red.assign_ford_group(rest.duplicate())
	ai.clock = 5000.0
	ai._raid_last = -1.0e9
	var left2: Array = ai._assign_raid_squad(rest.duplicate(), castle)
	var left3: Array = ai.red.assign_hunt(rest.duplicate(), castle)
	verdict("D7 «Защита»: брод (%d), рейд (%d), вылазка (%d) отрядов не берут" % [
		rest.size() - left.size(), rest.size() - left2.size(), rest.size() - left3.size()],
		left.size() == rest.size() and left2.size() == rest.size() and left3.size() == rest.size() and ai.red.ford_group.is_empty())
	_kill_all()

# ═════════════════════════════════════════════════════════════════════════════
# P. «ПАССИВ»: ВЫЛАЗКИ РЕДКО
# ═════════════════════════════════════════════════════════════════════════════
func _raids_in(scn_name: String, rest: Array) -> int:
	ai.scn.force(scn_name, "стенд")
	ai.raid_sid = 0
	ai._raid_last = -1.0e9
	var n0: int = ai.raids_launched
	var t0: float = 3000.0
	ai.clock = t0
	while ai.clock < t0 + 600.0:
		ai._assign_raid_squad(rest.duplicate(), castle)
		# Рейд отработал — снимаем его, чтобы мерить только интервал
		if ai.raid_sid > 0:
			ai.raid_sid = 0
		ai.clock += 2.0
	return ai.raids_launched - n0

func _p_passive() -> void:
	print("\n═════ P. «Пассив»: вылазки редко ═════")
	var rest: Array = []
	for i in range(5):
		var s: Array = _squad("warrior", castle.global_position + castle.front_dir() * 14.0 + Vector3(float(i) * 4.0, 0, 0), 3)
		rest.append(_group("warrior", s[1], ai.ROLE_GUARD, castle.global_position))
	var classic: int = _raids_in(_Scn.CLASSIC, rest)
	var passive: int = _raids_in(_Scn.PASSIVE, rest)
	var cap: int = int(600.0 / ai.scn.raid_interval()) + 1
	print("  рейдов за 600 с часов ИИ: classic %d, пассив %d (интервал %.0f с, потолок %d)" % [classic, passive, ai.scn.raid_interval(), cap])
	verdict("P1 рейды у «Пассива» редко: %d ≤ %d и меньше classic %d" % [passive, cap, classic],
		passive <= cap and passive < classic and passive >= 1)
	verdict("P2 вылазки на троллей реже конфига: %.0f > %.0f с" % [ai.scn.hunt_interval(), _AICfg.HUNT_INTERVAL_SEC],
		ai.scn.hunt_interval() > _AICfg.HUNT_INTERVAL_SEC)
	verdict("P3 брод и рудник «Пассив» держит (ворота открыты), штурм позже classic: %.0f > %.0f" % [ai.scn.assault_at(), _AICfg.AI_ASSAULT_AT_SEC],
		ai.scn.ford() and ai.scn.assault_at() > _AICfg.AI_ASSAULT_AT_SEC)
	_kill_all()
	ai.scn.force(_Scn.CLASSIC, "стенд")

# ═════════════════════════════════════════════════════════════════════════════
# A. «АТАКА»: ШТУРМ ГРУППАМИ
# ═════════════════════════════════════════════════════════════════════════════
func _released() -> Array:
	var n_out := 0
	var n_wait := 0
	for s in ai.squads:
		var r: String = String((s as Dictionary)["role"])
		if r == ai.ROLE_ASSAULT or r == ai.ROLE_FLANK:
			n_out += 1
		elif r == ai.ROLE_FIELD:
			n_wait += 1
	return [n_out, n_wait]

func _setup_wave(squads_n: int) -> void:
	_kill_all()
	ai._wave_out = false
	ai._lake_taken = false
	ai.march.reset()
	ai.scn_groups_out = 0
	var rally: Vector3 = ai._rally_point()
	for i in range(squads_n):
		var uid: String = "spearman" if i % 2 == 0 else "warrior"
		var p: Vector3 = GameManager.land_target(rally + Vector3(float(i % 6) * 5.0 - 12.0, 0, float(i / 6) * 5.0 - 5.0))
		var s: Array = _squad(uid, p, 3)
		_group(uid, s[1], ai.ROLE_FIELD, p)

func _a_attack() -> void:
	print("\n═════ A. «Атака»: штурм группами ═════")
	ai.scn.force(_Scn.ATTACK, "стенд")
	var need: int = 0
	for t2 in _AICfg.combat_types():
		need += preload("res://scripts/game_difficulty_config.gd").ai_squad_limit(String(t2))
	var n: int = int(ceil(float(need) * ai.scn.assault_frac())) + 1
	_setup_wave(n)
	ai.clock = ai.scn.assault_at() + 1.0
	print("  отрядов %d (готовность %.0f%% лимита %d), группа %d, интервал %.0f с" % [
		n, ai.scn.assault_frac() * 100.0, need, ai.scn.assault_group(), ai.scn.group_gap_sec()])
	verdict("A0 час штурма «Атаки» раньше classic и после перемирия: %.0f (classic %.0f, перемирие %.0f)" % [
		ai.scn.assault_at(), _AICfg.AI_ASSAULT_AT_SEC, _AICfg.AI_TRUCE_SEC],
		ai.scn.assault_at() < _AICfg.AI_ASSAULT_AT_SEC and ai.scn.assault_at() >= _AICfg.AI_TRUCE_SEC)
	verdict("A1 штурм готов (army_ready) и время пришло", ai.army_ready() and ai._assault_time())
	ai._command_squads(castle)
	await pframes(2)
	var r1: Array = _released()
	print("  после выхода: в штурме %d, в резерве %d; последнее: %s" % [r1[0], r1[1], ai.last_action.left(160)])
	verdict("A2 штурм выходит группой ≥ 3 отрядов: %d (группа %d), остальные — резерв (%d)" % [r1[0], ai.scn.assault_group(), r1[1]],
		int(r1[0]) >= 3 and int(r1[0]) <= ai.scn.assault_group() and int(r1[1]) > 0)
	ai.clock += ai.scn.group_gap_sec() * 0.5
	ai._command_squads(castle)
	var r_mid: Array = _released()
	ai.clock += ai.scn.group_gap_sec() * 0.5 + 1.0
	ai._command_squads(castle)
	await pframes(2)
	var r2: Array = _released()
	verdict("A3 следующая группа — через %.0f с: до срока %d, после %d" % [ai.scn.group_gap_sec(), r_mid[0], r2[0]],
		int(r_mid[0]) == int(r1[0]) and int(r2[0]) > int(r1[0]) and int(r2[0]) - int(r1[0]) <= ai.scn.assault_group())
	# Контроль: classic в том же раскладе выпускает волну целиком
	ai.scn.force(_Scn.CLASSIC, "стенд")
	_setup_wave(n)
	ai.clock = maxf(_AICfg.AI_ASSAULT_AT_SEC, ai.scn.assault_at()) + 1.0
	# classic готов только с долей конфига — даём лимит армии полностью
	var need_c: int = int(ceil(float(need) * _AICfg.ASSAULT_READY_FRACTION)) + 1
	if need_c > n:
		_setup_wave(need_c)
	ai._command_squads(castle)
	await pframes(2)
	var rc: Array = _released()
	verdict("A4 classic: волна целиком (в штурме %d, в резерве %d)" % [rc[0], rc[1]], int(rc[1]) == 0 and int(rc[0]) > ai.scn.assault_group())
	# Цель волны «Атаки»: по очереди база игрока и деревня орды
	ai.scn.force(_Scn.ATTACK, "стенд")
	var gb: Vector3 = ai._goblin_base_pos()
	if gb != Vector3.ZERO:
		ai.scn_waves = 0
		ai._scn_wave_launched()
		var o1: String = ai.scn_objective
		ai._scn_wave_launched()
		var o2: String = ai.scn_objective
		verdict("A5 цели волн «Атаки» чередуются: %s → %s" % [o1, o2], o1 != o2)
	else:
		print("  деревни орды нет — A5 пропущен")
	_kill_all()
	ai.scn.force(_Scn.CLASSIC, "стенд")
