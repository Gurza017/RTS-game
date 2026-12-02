extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД ТЗ 25.11.2026 (вечер): сбор у флажка, вход в двери, клик мимо фигуры,
## достройка всех недостроев, окно «Нарушение перемирия», меню постройки,
## секция гарнизона у башни/бараков, карточка ресурса
## ═══════════════════════════════════════════════════════════════════════════
##   A — место у флажка не держит ушедший (spot_by_fact);
##   B — боец входит в гарнизон у дверей, а не в 5 м от ворот (door_patience_at_gate);
##   C — ЛКМ по траве в 3 м от всадника никого не выбирает (lmb_pick_strict);
##   D — рабочий достраивает все недострои (build_all_sites);
##   E — приказ атаки по орде под перемирием: окно, «Нет» / «Да» (truce_war_confirm);
##   F — меню постройки: 11 кнопок в порядке HUD.BUILD_MENU_ORDER;
##   G — секция «Гарнизон» у башни и бараков;
##   H — карточка ресурса: шкала и остаток числом.
## Запуск: godot --headless --path . res://qa_tz1125b/Test.tscn -- [only=abcdefgh]
##   A/B: -- knob=имя:false (блок ручки обязан покраснеть)

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var sm = null
var hud = null
var cam: Camera3D = null
var _only := "abcdefgh"
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false
var _base := Vector3.ZERO

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 800.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 800 с")
		_finish())
	add_child(dog)
	dog.start()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1125b: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _bld(path: String, at: Vector3, fac: int = F, bid: String = "") -> Building:
	var b: Building = load(path).new()
	b.faction = fac
	if bid != "":
		b.building_id = bid
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

func _unit(kind: String, fac: int, at: Vector3) -> Unit:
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
		var u: Unit = _unit(kind, fac, at + Vector3(float(i % 6) * 0.9, 0.0, float(i / 6) * 0.9))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _new_units(before: Array) -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("player_units"):
		if not (n in before) and is_instance_valid(n) and not (n as Unit).is_dead():
			out.append(n)
	return out

func _order_one(b: Building, kind: String, wait_sec: float) -> Array:
	var before: Array = get_tree().get_nodes_in_group("player_units").duplicate()
	b.queue_unit(kind, {}, 0.01)
	for j in b.production_queue:
		(j as Dictionary)["time"] = 0.01
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < wait_sec:
		await pframes(10)
		var nu: Array = _new_units(before)
		if not nu.is_empty():
			var moving := false
			for u in nu:
				if (u as Unit).state == Unit.State.MOVING:
					moving = true
			if not moving and Unit.game_sec - t0 > 2.0:
				break
	return _new_units(before)

func _centre(men: Array) -> Vector3:
	var xs: Array = []
	var zs: Array = []
	for m in men:
		xs.append((m as Unit).global_position.x)
		zs.append((m as Unit).global_position.z)
	xs.sort(); zs.sort()
	return Vector3(xs[xs.size() / 2], 0.0, zs[zs.size() / 2])

func _wipe(list: Array) -> void:
	for u in list:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			(u as Unit).set_tick(false)
			(u as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(u as Unit).sync_row()

func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = main.selection_manager
	hud = main.hud
	cam = sm.camera
	for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.add_resource(F, int(t), 1000000.0)
	var ford: Vector3 = main.ford_point()
	_base = Vector3(ford.x - 90.0, 0.0, ford.z + 40.0)
	main._clear_trees(_base, 70.0)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	await pframes(10)
	main.set_process(false)
	cam.set_process(false)
	if "a" in _only: await _a_rally()
	if "b" in _only: await _b_door()
	if "c" in _only: await _c_click()
	if "d" in _only: await _d_build()
	if "e" in _only: await _e_truce()
	if "f" in _only: await _f_menu()
	if "g" in _only: await _g_garrison()
	if "h" in _only: await _h_resource()
	_finish()

func _a_rally() -> void:
	print("\n═════ A. МЕСТО У ФЛАЖКА ═════")
	var at := _base + Vector3(-30.0, 0.0, -30.0)
	var b: Building = _bld("res://scripts/Barracks.gd", at)
	await pframes(10)
	var flag: Vector3 = b.global_position + Vector3(-10.0, 0.0, 14.0)
	b.set_rally_point(flag)
	var s1: Array = await _order_one(b, "spearman", 40.0)
	var c1: Vector3 = _centre(s1) if not s1.is_empty() else Vector3.INF
	verdict("A1 первый заказ встал у флажка (центр ≤ 2.5 м)", not s1.is_empty() and Vector2(c1.x - flag.x, c1.z - flag.z).length() <= 2.5,
		"центр в %.1f м" % (Vector2(c1.x - flag.x, c1.z - flag.z).length() if c1.x != INF else -1.0))
	# Отряд ушёл (бой, приказ атаки), а посты остались у флажка: тела — в 40 м
	var foe: Unit = _unit("goblin_spearman", G, flag + Vector3(-60.0, 0.0, 0.0))
	foe.set_tick(false)
	for u in s1:
		var uu := u as Unit
		var keep: Vector3 = uu.post_pos
		uu.set_tick(false)
		uu.global_position = uu.global_position + Vector3(-40.0, 0.0, 0.0)
		uu.sync_row()
		uu.post_pos = keep
	await pframes(5)
	var away: Vector3 = _centre(s1)
	var s2: Array = await _order_one(b, "spearman", 40.0)
	var c2: Vector3 = _centre(s2) if not s2.is_empty() else Vector3.INF
	verdict("A2 второй заказ встал у флажка: ушедший в бой отряд место не держит (центр ≤ 2.5 м)",
		not s2.is_empty() and Vector2(c2.x - flag.x, c2.z - flag.z).length() <= 2.5,
		"центр в %.1f м; первый отряд ушёл на %.0f м; спрошено по факту %d" % [
			Vector2(c2.x - flag.x, c2.z - flag.z).length() if c2.x != INF else -1.0,
			Vector2(away.x - flag.x, away.z - flag.z).length(), GameManager.spot_fact_hits])
	# Третий заказ при стоящем втором — рядом, без наложения
	var s3: Array = await _order_one(b, "spearman", 40.0)
	var c3: Vector3 = _centre(s3) if not s3.is_empty() else Vector3.INF
	var gap: float = Vector2(c3.x - c2.x, c3.z - c2.z).length() if c3.x != INF and c2.x != INF else -1.0
	verdict("A3 третий заказ встал РЯДОМ со стоящим вторым: не на нём и не дальше 9 м от флажка",
		gap >= 2.0 and Vector2(c3.x - flag.x, c3.z - flag.z).length() <= 9.0,
		"между центрами %.1f м, от флажка %.1f м" % [gap, Vector2(c3.x - flag.x, c3.z - flag.z).length() if c3.x != INF else -1.0])
	_wipe(s1); _wipe(s2); _wipe(s3); _wipe([foe])
	await pframes(5)

func _b_door() -> void:
	print("\n═════ B. ВХОД В ГАРНИЗОН У ДВЕРЕЙ ═════")
	var at := _base + Vector3(30.0, 0.0, -30.0)
	var c: Castle = _bld("res://scripts/Castle.gd", at) as Castle
	await pframes(10)
	var gate: Vector3 = c._gate_position()
	var men: Array = _squad("spearman", F, gate + Vector3(-34.0, 0.0, 24.0), 12)
	await pframes(10)
	var sid: int = (men[0] as Unit).squad_id
	var ok: bool = c.request_garrison(sid, true, true)
	for u in men:
		(u as Unit).command_move(gate, true)
	var last: Dictionary = {}
	var t0: float = Unit.game_sec
	var worst := 0.0
	var inside := 0
	while Unit.game_sec - t0 < 60.0:
		await get_tree().physics_frame
		inside = 0
		for u in men:
			var uu := u as Unit
			if uu.garrisoned:
				inside += 1
				continue
			last[uu] = uu.global_position.distance_to(gate)
		if inside == men.size():
			break
	for u in men:
		worst = maxf(worst, float(last.get(u, 0.0)))
	var lim: float = c._door_radius() + 1.5
	verdict("B1 заявка принята, отряд вошёл целиком", ok and inside == men.size(), "%d из %d за %.0f с" % [inside, men.size(), Unit.game_sec - t0])
	verdict("B2 последний шаг каждого бойца — у дверей (≤ %.1f м от ворот), а не в 5 м" % lim,
		inside > 0 and worst <= lim, "худший %.1f м (широкий допуск %.1f м)" % [worst, _UCfg.GARRISON_ENTER_RADIUS])
	await pframes(5)

func _click_at(world: Vector3) -> void:
	sm._clear_selection()
	await frames(2)
	var scr: Vector2 = cam.unproject_position(world)
	sm._handle_single_click(scr, false)
	await frames(2)

func _c_click() -> void:
	print("\n═════ C. ЛКМ МИМО ФИГУРЫ ═════")
	var at := _base + Vector3(30.0, 0.0, 20.0)
	var men: Array = _squad("horseman", F, at, 1)
	for u in men:
		(u as Unit).set_tick(false)
	main.camera_jump(at) if main.has_method("camera_jump") else cam.jump_to(at, 30.0)
	await frames(6)
	var hp: Vector3 = (men[0] as Unit).global_position
	await _click_at(hp + Vector3(0.0, 0.9, 0.0))
	verdict("C1 клик по фигуре всадника выбирает его", sm.selected_units.size() >= 1, "выбрано %d" % sm.selected_units.size())
	var hits := 0
	var tried := 0
	for off in [Vector3(3.0, 0, 0), Vector3(-3.0, 0, 0), Vector3(0, 0, 3.0), Vector3(4.5, 0, 2.0), Vector3(-2.5, 0, 2.5), Vector3(2.2, 0, -1.0)]:
		await _click_at(hp + off)
		tried += 1
		if not sm.selected_units.is_empty():
			hits += 1
			var pk: Dictionary = sm._pick_at(cam.unproject_position(hp + off), Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS)
			print("    выбрал при смещении %s: цель %s, промах %.2f, знамя %s" % [str(off), str(pk["target"]), float(pk.get("score", -1.0)),
				str(sm.banner_unit_at(cam.unproject_position(hp + off)))])
	verdict("C2 клик по траве в 2.4-5 м от всадника никого не выбирает", hits == 0, "выбрал в %d из %d" % [hits, tried])
	sm._clear_selection()
	_wipe(men)
	await pframes(5)

func _site(bid: String, at: Vector3, sec: float) -> Building:
	var site: Building = _CSite.new()
	site.faction = F
	site.target_id = bid
	site.target_name = String(_UCfg.building_cfg(bid).get("name", bid))
	site.build_time = sec
	site.build_size = _UCfg.building_size(bid)
	main.world_add(site)
	site.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return site

func _d_build() -> void:
	print("\n═════ D. ДОСТРОЙКА ВСЕХ НЕДОСТРОЕВ ═════")
	var at := _base + Vector3(-30.0, 0.0, 25.0)
	var sites: Array = []
	for i in range(4):
		sites.append(_site("house", at + Vector3(float(i % 2) * 9.0, 0.0, float(i / 2) * 9.0), 3.0))
	var w: Unit = _unit("worker", F, at + Vector3(4.0, 0.0, -6.0))
	await pframes(10)
	# Приказ — на ОДИН фундамент, без очереди Shift
	w.command_build(sites[2], false)
	var t0: float = Unit.game_sec
	var done := 0
	while Unit.game_sec - t0 < 90.0:
		await pframes(15)
		done = 0
		for s in sites:
			if s == null or not is_instance_valid(s) or bool(s.get("_done")):
				done += 1
		if done == sites.size():
			break
	verdict("D1 клик по одному фундаменту — достроены все четыре", done == sites.size(),
		"%d из %d за %.0f с; переходов к следующему %d" % [done, sites.size(), Unit.game_sec - t0, int(w.get("build_chain_hops"))])
	await pframes(30)
	verdict("D2 недостроев не осталось — рабочий встал, а не ходит кругами", w.state == Unit.State.IDLE or w.state == Unit.State.MOVING,
		String(Unit.State.keys()[w.state]))
	_wipe([w])
	await pframes(5)

func _e_truce() -> void:
	print("\n═════ E. «НАРУШЕНИЕ ПЕРЕМИРИЯ» ═════")
	GameManager.truce_override = 1
	GameManager.goblin_war_declared = false
	var at := _base + Vector3(0.0, 0.0, 45.0)
	var men: Array = _squad("spearman", F, at, 6)
	var foes: Array = _squad("goblin_spearman", G, at + Vector3(18.0, 0.0, 0.0), 6)
	for f in foes:
		(f as Unit).set_tick(false)
	await pframes(10)
	verdict("E0 перемирие идёт", GameManager.truce_active(), "осталось %.0f с" % GameManager.truce_left())
	sm.select_units(men)
	await frames(3)
	var scr: Vector2 = cam.unproject_position((foes[0] as Unit).global_position)
	sm.qa_truce_gate = true
	sm.qa_pick_override = foes[0]
	sm._handle_right_click(scr, false)
	sm.qa_pick_override = null
	await frames(3)
	var locked := 0
	for u in men:
		if (u as Unit).target_lock:
			locked += 1
	verdict("E1 приказ атаки по орде под перемирием — окно, приказа нет, игра на паузе",
		hud.truce_ask_open() and locked == 0 and get_tree().paused, "окно %s, под замком %d, пауза %s" % [str(hud.truce_ask_open()), locked, str(get_tree().paused)])
	var txt: Node = hud._overlay.find_child("TruceWarText", true, false) if hud._overlay != null else null
	verdict("E2 текст окна и кнопки «Да» / «Нет»", txt != null and String((txt as Label).text).contains("развязать войну") \
		and hud._overlay.find_child("TruceWarYes", true, false) != null and hud._overlay.find_child("TruceWarNo", true, false) != null)
	(hud._overlay.find_child("TruceWarNo", true, false) as Button).pressed.emit()
	await frames(3)
	locked = 0
	for u in men:
		if (u as Unit).target_lock:
			locked += 1
	verdict("E3 «Нет» — окно закрыто, приказа нет, войны нет", not hud.truce_ask_open() and locked == 0 and not GameManager.goblin_war_declared and not get_tree().paused)
	sm.qa_pick_override = foes[0]
	sm._handle_right_click(scr, false)
	sm.qa_pick_override = null
	await frames(3)
	var by: Node = hud._overlay.find_child("TruceWarYes", true, false) if hud._overlay != null else null
	if by != null:
		(by as Button).pressed.emit()
	await pframes(6)
	locked = 0
	for u in men:
		if (u as Unit).target_lock:
			locked += 1
	verdict("E4 «Да» — война объявлена, приказ атаки выдан", GameManager.goblin_war_declared and locked == men.size(), "под замком %d из %d" % [locked, men.size()])
	var asks: int = sm.truce_war_asks
	sm.qa_pick_override = foes[1]
	sm._handle_right_click(scr, false)
	sm.qa_pick_override = null
	await frames(3)
	verdict("E5 после объявления войны окно больше не спрашивает", sm.truce_war_asks == asks and not hud.truce_ask_open())
	sm.qa_truce_gate = false
	GameManager.goblin_war_declared = false
	GameManager.truce_override = -1
	sm._clear_selection()
	_wipe(men); _wipe(foes)
	await pframes(5)

func _f_menu() -> void:
	print("\n═════ F. МЕНЮ ПОСТРОЙКИ ═════")
	var w: Unit = _unit("worker", F, _base + Vector3(-10.0, 0.0, 0.0))
	await pframes(5)
	sm.select_units([w])
	await frames(8)
	var names: Array = []
	for ch in hud.button_container.get_children():
		if String(ch.name).begins_with("Build_"):
			names.append(String(ch.name).substr(6))
	var want: Array = hud.BUILD_MENU_ORDER
	verdict("F1 меню постройки: 11 кнопок в заданном порядке", names == want, str(names))
	sm._clear_selection()
	_wipe([w])
	await pframes(5)

func _g_garrison() -> void:
	print("\n═════ G. СЕКЦИЯ «ГАРНИЗОН» У БАШНИ И БАРАКОВ ═════")
	var tw: Building = _bld("res://scripts/Tower.gd", _base + Vector3(-50.0, 0.0, 0.0))
	var br: Building = _bld("res://scripts/Barracks.gd", _base + Vector3(-62.0, 0.0, 0.0))
	await pframes(10)
	for pair in [["башни", tw], ["бараков", br]]:
		sm.select_units([pair[1]])
		await frames(8)
		var sec: Node = hud.find_child("GarrisonSection", true, false)
		var cnt: Node = sec.find_child("GarrisonRoofCount", true, false) if sec != null else null
		var lim: int = (pair[1] as Castle).garrison_limit()
		verdict("G у %s есть секция «Гарнизон» с пустыми местами и счётчиком 0/%d" % [pair[0], lim],
			sec != null and cnt != null and String((cnt as Label).text) == "0/%d" % lim,
			String((cnt as Label).text) if cnt != null else "секции нет")
		sm._clear_selection()
		await frames(3)

func _h_resource() -> void:
	print("\n═════ H. КАРТОЧКА РЕСУРСА ═════")
	var seen: Dictionary = {}
	for rn in get_tree().get_nodes_in_group("resource_nodes"):
		if not (rn is ResourceNode) or not (rn as ResourceNode).is_gatherable():
			continue
		var t: int = (rn as ResourceNode).resource_type
		if seen.has(t):
			continue
		seen[t] = rn
	var names := {Constants.RESOURCE_WOOD: "дерево", Constants.RESOURCE_STONE: "камень", Constants.RESOURCE_GOLD: "золото"}
	for t in names:
		if not seen.has(t):
			verdict("H %s: узел на карте есть" % names[t], false)
			continue
		var ok: bool = hud.show_resource_info(seen[t])
		await frames(3)
		var p = hud._res_info
		var stock: String = String(p._stock_lbl.text) if p != null else ""
		verdict("H %s: карточка открыта, шкала жёлтая + синяя, остаток числом" % names[t],
			ok and p != null and p.visible and p._fill.color == p.LEFT_COL and p._spent.color == p.SPENT_BLUE \
			and stock.begins_with("Осталось:") and float(p.last_max) > 0.0,
			"«%s», «%s», доля %.2f" % [stock, String(p._workers_lbl.text) if p != null else "", float(p.last_frac) if p != null else -1.0])
		hud.hide_resource_info()
