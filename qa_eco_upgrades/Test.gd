extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_eco_upgrades — ЭКОНОМИКА (ТЗ 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A АВТОНАЙМ — 12 строителей загона: по готовности вместимость
##     (SHEEP_PEN_WORKERS) встаёт фермерами, лишние свободны; один строитель
##     второго загона заступает сам.
##   B МЯСО — ступени покупаются по порядку, списывают цену, кусок фермера
##     растёт на прибавку ступени; на пределе и без денег покупки нет.
##   C СКЛАД — множитель ЭФФЕКТИВНОСТИ РАБОЧЕГО ПРИ СДАЧЕ (ТЗ 05.11.2026, п. 2):
##     груз ходки = база × кузница, на склад приходит груз × (1 + итог), цикл
##     не тронут, рудник множит выработку рабочих; дерево рубится вдвое дольше.
##   F ТЕМП НАЙМА (ТЗ 05.11.2026, п. 6) — ступени режут ВРЕМЯ найма
##     (−20…−70 %), цена найма не растёт, кнопка-плитка со стрелкой.
##   D ИНТЕРФЕЙС — у загона кнопка «Мясо», у склада три кнопки; зелёная
##     стрелка есть, пока есть куда расти; клик кнопкой покупает.
##   E СОХРАНЕНИЕ — ступени переживают слепок → новая партия → apply.
## Запуск: godot --headless --path . res://qa_eco_upgrades/Test.tscn

const _OptE := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _SLM := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool) -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО"])

func _finish() -> void:
	print("\n═════ ИТОГ qa_eco_upgrades: прошло %d, провалов: %d ═════" % [_pass, _fail])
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

func _site(at: Vector3) -> Node:
	var site = _CSite.new()
	site.faction = F
	site.target_id = "sheep_pen"
	site.target_name = "Загон"
	site.build_size = _UCfg.building_size("sheep_pen")
	site.build_time = 9999.0
	main.world_add(site)
	site.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return site

func _pen_at(at: Vector3) -> Node:
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if is_instance_valid(b) and String(b.get("building_id")) == "sheep_pen" \
				and (b as Node3D).global_position.distance_to(at) < 3.0:
			return b
	return null

func _clear_trees(c: Vector3, r: float) -> void:
	for t in get_tree().get_nodes_in_group("resources"):
		if is_instance_valid(t) and (t as Node3D).global_position.distance_to(c) < r:
			(t as Node).queue_free()

func _rich() -> void:
	for res in [Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(F, res, 100000.0)

## Купить ступень и дождаться таймера (ТЗ 02.11.2026, вечер: покупка не
## мгновенная — ступень включает eco_tick по истечении времени работ)
func _buy_done(key: String) -> bool:
	if not GameManager.eco_buy(F, key):
		return false
	GameManager.eco_tick(1.0e6)
	return true

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var castle: Node3D = null
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if b is Castle and (b as Castle).is_stronghold():
			castle = b
	var base: Vector3 = castle.global_position if castle != null else Vector3.ZERO
	var spot: Vector3 = base + Vector3(26.0, 0.0, 16.0)
	var spot2: Vector3 = base + Vector3(-26.0, 0.0, 16.0)
	_clear_trees(spot, 14.0)
	_clear_trees(spot2, 14.0)
	await pframes(3)

	print("═════ A. АВТОНАЙМ НА ЗАГОН ═════")
	var cap: int = _UCfg.SHEEP_PEN_WORKERS
	var site = _site(spot)
	await pframes(4)
	var crew: Array = []
	for i in range(cap + 2):
		var w := _spawn_worker(spot + Vector3(-5.0 + float(i % 6) * 1.2, 0.0, 5.0 + float(i / 6) * 1.2))
		crew.append(w)
	await pframes(2)
	for w in crew:
		(w as Worker).command_build(site)
	for _i in range(60 * 20):
		await get_tree().physics_frame
		if site.builder_count() >= crew.size():
			break
	print("  строителей у площадки: %d из %d" % [site.builder_count(), crew.size()])
	site.build_time = site.progress + 0.05
	await pframes(30)
	var pen = _pen_at(site.global_position if is_instance_valid(site) else spot)
	if pen == null:
		pen = _pen_at(spot)
	var hired := 0
	var free_idle := 0
	for w in crew:
		if not is_instance_valid(w):
			continue
		if (w as Worker).farm_pen() == pen and pen != null:
			hired += 1
		elif (w as Worker).build_target == null:
			free_idle += 1
	verdict("A1 загон достроен", pen != null)
	verdict("A2 нанято на загон %d из %d (вместимость %d)" % [hired, crew.size(), cap], hired == cap)
	verdict("A3 лишние %d свободны (без стройки и загона)" % free_idle, free_idle == crew.size() - cap)
	var site2 = _site(spot2)
	await pframes(4)
	var solo := _spawn_worker(spot2 + Vector3(0.0, 0.0, 5.0))
	await pframes(2)
	solo.command_build(site2)
	for _i in range(60 * 20):
		await get_tree().physics_frame
		if site2.builder_count() >= 1:
			break
	site2.build_time = site2.progress + 0.05
	await pframes(30)
	var pen2 = _pen_at(spot2)
	verdict("A4 единственный строитель сам заступил на свой загон",
		pen2 != null and is_instance_valid(solo) and solo.farm_pen() == pen2)

	print("═════ B. МЯСО ═════")
	_rich()
	var m0: float = Worker.meat_yield_mult(F)
	var gold0: float = ResourceManager.get_amount(F, Constants.RESOURCE_GOLD)
	var cost1: Dictionary = GameManager.eco_cost(F, "meat")
	var ok0: bool = GameManager.eco_buy(F, "meat")
	verdict("B0 сразу после клика ступень ещё 0, идут работы (прогресс %.2f)" % GameManager.eco_progress(F, "meat"),
		ok0 and GameManager.eco_level(F, "meat") == 0 and GameManager.eco_busy(F, "meat")
		and not GameManager.eco_buy(F, "meat"))
	var tot: float = float(GameManager.eco_research[F]["meat"][1])
	GameManager.eco_tick(tot * 0.5)
	verdict("B0б на половине срока прогресс ≈ 0.5 (%.2f), ступень 0" % GameManager.eco_progress(F, "meat"),
		absf(GameManager.eco_progress(F, "meat") - 0.5) < 0.02 and GameManager.eco_level(F, "meat") == 0)
	var g_mid: float = ResourceManager.get_amount(F, Constants.RESOURCE_GOLD)
	var c_back: bool = GameManager.eco_cancel(F, "meat")
	verdict("B0в отмена вернула цену (+%d золота), работ нет" % int(ResourceManager.get_amount(F, Constants.RESOURCE_GOLD) - g_mid),
		c_back and not GameManager.eco_busy(F, "meat")
		and absf(ResourceManager.get_amount(F, Constants.RESOURCE_GOLD) - gold0) < 0.5)
	var ok1: bool = _buy_done("meat")
	var add1: float = float(_UCfg.ECO_UPGRADES["meat"]["levels"][0]["add"])
	verdict("B1 ступень I куплена: ступень %d, золото −%d (цена %d)" % [GameManager.eco_level(F, "meat"),
		int(gold0 - ResourceManager.get_amount(F, Constants.RESOURCE_GOLD)), int(cost1.get(Constants.RESOURCE_GOLD, 0))],
		ok1 and GameManager.eco_level(F, "meat") == 1
		and absf(gold0 - ResourceManager.get_amount(F, Constants.RESOURCE_GOLD) - float(cost1.get(Constants.RESOURCE_GOLD, 0))) < 0.5)
	verdict("B2 кусок фермера %.2f → %.2f (+%.2f)" % [m0, Worker.meat_yield_mult(F), add1],
		absf(Worker.meat_yield_mult(F) - m0 - add1) < 0.001)
	var mx: int = GameManager.eco_max("meat")
	while GameManager.eco_level(F, "meat") < mx:
		if not _buy_done("meat"):
			break
	verdict("B3 до предела по порядку (%d), прибавка итог +%.2f, сверх предела не покупается" % [
		GameManager.eco_level(F, "meat"), Worker.meat_yield_mult(F) - m0],
		GameManager.eco_level(F, "meat") == mx and not _buy_done("meat")
		and absf(Worker.meat_yield_mult(F) - m0 - _UCfg.eco_bonus_at("meat", mx)) < 0.001)
	ResourceManager.set_amount(F, Constants.RESOURCE_GOLD, 0.0)
	ResourceManager.set_amount(F, Constants.RESOURCE_WOOD, 0.0)
	ResourceManager.set_amount(F, Constants.RESOURCE_STONE, 0.0)
	verdict("B4 без денег ступень склада не покупается",
		not GameManager.eco_buy(F, "wood") and GameManager.eco_level(F, "wood") == 0)

	print("═════ C. СКЛАД И ДЕРЕВО ═════")
	verdict("C1 дерево рубится вдвое дольше: доля цикла %.2f (было 0.80)" % _UCfg.gather_time_mult(Constants.RESOURCE_WOOD),
		absf(_UCfg.gather_time_mult(Constants.RESOURCE_WOOD) - 1.60) < 0.001)
	var lj := _spawn_worker(spot + Vector3(0.0, 0.0, -14.0))
	await pframes(2)
	lj.set("carrying_type", Constants.RESOURCE_WOOD)
	var t0: float = lj._cycle_time()
	_rich()
	for _k in range(3):
		_buy_done("wood")
	var t3: float = lj._cycle_time()
	var b3: float = _UCfg.eco_bonus_at("wood", 3)
	# ТЗ 05.11.2026, п. 2 (ручка eco_deposit): груз в руках — база × кузница,
	# склад множит СДАННОЕ; цикл не тронут
	var cap_base: float = lj.gather_amount * (1.0 + GameManager.unit_bonus(F, "worker", "bonus_carry_pct")) \
		+ GameManager.unit_bonus(F, "worker", "bonus_carry")
	var dm: float = Worker.eco_deposit_mult(F, Constants.RESOURCE_WOOD)
	verdict("C2 три ступени «Дерево» (+%d %%): груз %.1f (база × кузница), сдача ×%.2f, цикл не изменился (%.2f → %.2f с)" % [
		int(b3 * 100.0), lj.carry_capacity(), dm, t0, t3],
		GameManager.eco_level(F, "wood") == 3 and absf(t3 - t0) < 0.01
		and absf(lj.carry_capacity() - cap_base) < 0.01 and absf(dm - (1.0 + b3)) < 0.001
		and absf(Worker.eco_deposit_mult(F, Constants.RESOURCE_STONE) - 1.0) < 0.001)
	lj.set("carrying_type", Constants.RESOURCE_STONE)
	var ts: float = lj._cycle_time()
	lj.set("carrying_type", Constants.RESOURCE_WOOD)
	verdict("C3 камень ступенью дерева не ускорен (цикл камня %.2f)" % ts,
		absf(ts - maxf(lj.gather_time * _UCfg.gather_time_mult(Constants.RESOURCE_STONE)
			- GameManager.unit_bonus(F, "worker", "bonus_gather") - lj.vet_gather, Worker.MIN_CYCLE_TIME)) < 0.01)

	# Настоящая сдача: рабочий с грузом у ворот склада — на складе груз × (1 + итог)
	var dep: Node3D = GameManager.get_nearest_dropoff(F, lj.global_position)
	if dep == null:
		var st0: Building = _CSite.make_building("storehouse")
		st0.faction = F
		main.world_add(st0)
		st0.global_position = base + Vector3(-30.0, 0.0, -30.0)
		await pframes(3)
		dep = GameManager.get_nearest_dropoff(F, lj.global_position)
	print("  C2б: склад %s" % (dep.name if dep != null else "нет"))
	var got := -1.0
	if dep != null:
		lj.global_position = (lj as Worker)._dest_point(dep)
		lj.carrying_type = Constants.RESOURCE_WOOD
		lj.carrying_amount = 20.0
		lj.state = Unit.State.RETURNING
		var w_before: float = ResourceManager.get_amount(F, Constants.RESOURCE_WOOD)
		lj._process_return(0.016)
		got = ResourceManager.get_amount(F, Constants.RESOURCE_WOOD) - w_before
	verdict("C2б рабочий сдал 20 дерева — на склад пришло %.1f (×%.2f)" % [got, 1.0 + b3],
		absf(got - 20.0 * (1.0 + b3)) < 0.01)
	lj.set("_gather_res_type", Constants.RESOURCE_WOOD)
	var ninc: float = lj.nominal_income_per_sec()
	_Opt.eco_deposit = false
	var ninc_off: float = lj.nominal_income_per_sec()
	var cap_off: float = lj.carry_capacity()
	_Opt.eco_deposit = true
	verdict("C2в приток рабочего тот же, что при множителе в грузе (%.3f ≈ %.3f/с); ручка выключена — груз ×%.2f" % [
		ninc, ninc_off, cap_off / maxf(cap_base, 0.01)],
		ninc > 0.0 and absf(ninc - ninc_off) < 0.001 and absf(cap_off - cap_base * (1.0 + b3)) < 0.01)
	# Рудник: выработка рабочих × склад «Золото», пассивный доход владельца — нет
	var mine: Node = null
	for m in main.get("_territory_mines"):
		if is_instance_valid(m) and m is Mine:
			mine = m
			break
	if mine != null:
		var mn := mine as Mine
		var keep_f: int = mn.faction
		var keep_w: Array = mn.workers.duplicate()
		mn.faction = F
		mn.workers.clear()
		for _i in range(4):
			mn.workers.append(null)
		var g0: float = mn.income_per_sec()
		_buy_done("gold")
		var g1: float = mn.income_per_sec()
		var gk: float = Worker.eco_deposit_mult(F, Constants.RESOURCE_GOLD)
		verdict("C4 рудник: 4 рабочих %.1f → %.1f золота/с (выработка рабочих ×%.2f, база %.0f без множителя)" % [
			g0, g1, gk, Mine.INCOME_BASE],
			not mn.broken and absf(g1 - (Mine.INCOME_BASE + Mine.INCOME_PER_WORKER * 4.0 * gk)) < 0.001
			and absf(g0 - (Mine.INCOME_BASE + Mine.INCOME_PER_WORKER * 4.0)) < 0.001)
		mn.workers = keep_w
		mn.faction = keep_f
	else:
		print("  C4: рудника на карте нет — проверка пропущена")

	print("═════ D. ИНТЕРФЕЙС ═════")
	var hud = main.get("hud")
	GameManager.on_selection_changed([pen], true)
	await pframes(3)
	var mb: Button = hud.find_child("EcoUpg_meat", true, false) as Button
	verdict("D1 у загона кнопка «Мясо» (на пределе — без стрелки, неактивна)",
		mb != null and mb.find_child("EcoUpArrow", true, false) == null and mb.disabled)
	# «Дерево» — до предела (ступеней теперь пять, ТЗ 04.11.2026): D3 ждёт его без стрелки
	_rich()
	while GameManager.eco_level(F, "wood") < GameManager.eco_max("wood"):
		if not _buy_done("wood"):
			break
	var store: Building = _CSite.make_building("storehouse")
	store.faction = F
	main.world_add(store)
	store.global_position = base + Vector3(0.0, 0.0, 30.0)
	await pframes(3)
	# Настоящим выделением: пересборка панели после заказа берёт выделение
	# у SelectionManager
	main.selection_manager.select_units([store])
	GameManager.on_selection_changed([store], true)
	await pframes(3)
	var bw: Button = hud.find_child("EcoUpg_wood", true, false) as Button
	var bs: Button = hud.find_child("EcoUpg_stone", true, false) as Button
	var bg: Button = hud.find_child("EcoUpg_gold", true, false) as Button
	verdict("D2 у склада три кнопки: Дерево, Камень, Золото", bw != null and bs != null and bg != null)
	verdict("D3 у «Камня» (ступень 0) зелёная стрелка, у «Дерева» (предел) — нет",
		bs != null and bs.find_child("EcoUpArrow", true, false) != null
		and bw != null and bw.find_child("EcoUpArrow", true, false) == null)
	_rich()
	if bs != null:
		bs.pressed.emit()
	await pframes(3)
	var bs2: Button = hud.find_child("EcoUpg_stone", true, false) as Button
	var rad: Control = null if bs2 == null else bs2.find_child("EcoRadar", true, false) as Control
	print("  D4: busy=%s кнопка=%s заперта=%s радар=%s виден=%s" % [GameManager.eco_busy(F, "stone"), bs2 != null,
		bs2 != null and bs2.disabled, rad != null, rad != null and rad.visible])
	verdict("D4 клик по «Камню» запустил работы: ступень %d, кнопка заперта, радар виден" % GameManager.eco_level(F, "stone"),
		GameManager.eco_level(F, "stone") == 0 and GameManager.eco_busy(F, "stone")
		and bs2 != null and bs2.disabled and rad != null and rad.visible)
	GameManager.eco_tick(1.0e6)
	await pframes(3)
	verdict("D5 по таймеру ступень включилась (%d)" % GameManager.eco_level(F, "stone"),
		GameManager.eco_level(F, "stone") == 1 and not GameManager.eco_busy(F, "stone"))

	print("═════ E. СОХРАНЕНИЕ ═════")
	var snap: Dictionary = _SLM.capture(main)
	GameManager.eco_levels.clear()
	_SLM.apply(main, snap)
	await pframes(3)
	verdict("E1 после слепка ступени на месте: мясо %d, дерево %d, камень %d" % [
		GameManager.eco_level(F, "meat"), GameManager.eco_level(F, "wood"), GameManager.eco_level(F, "stone")],
		GameManager.eco_level(F, "meat") == mx and GameManager.eco_level(F, "wood") == GameManager.eco_max("wood")
		and GameManager.eco_level(F, "stone") == 1)
	GameManager.reset_research()
	verdict("E2 новая партия (reset_research) — ступени с нуля", GameManager.eco_level(F, "meat") == 0)

	print("═════ F. ТЕМП НАЙМА В БАРАКАХ (ТЗ 04.11.2026) ═════")
	var bar: Building = _CSite.make_building("barracks")
	bar.faction = F
	main.world_add(bar)
	bar.global_position = base + Vector3(-30.0, 0.0, 30.0)
	await pframes(3)
	_rich()
	var key: String = _UCfg.train_upg_key("spearman")
	var cfg_t: float = float(_UCfg.train_cfg("barracks", "spearman")["time"])
	var cfg_c: Dictionary = _UCfg.train_cost("barracks", "spearman")
	var tm0: float = GameManager.train_time_mult(F, "barracks", "spearman")
	bar.production_queue.clear()
	bar.train_from_config("spearman")
	var q_t: float = float(bar.production_queue[-1]["time"]) if not bar.production_queue.is_empty() else -1.0
	verdict("F1 база найма игрока ×%.2f (TRAIN_BASE_SLOW): заказ %.1f с при %.1f в конфиге" % [tm0, q_t, cfg_t],
		absf(tm0 - _UCfg.TRAIN_BASE_SLOW) < 0.001 and absf(q_t - cfg_t * tm0) < 0.05)
	verdict("F1б противник и крепость не растянуты",
		GameManager.train_time_mult(Constants.FACTION_ENEMY, "barracks", "spearman") == 1.0
		and GameManager.train_time_mult(F, "castle", "spearman") == 1.0)
	main.selection_manager.select_units([bar])
	GameManager.on_selection_changed([bar], true)
	await pframes(3)
	var tb: Button = hud.find_child("TrainSpeed_" + key, true, false) as Button
	var col: Node = null if tb == null else tb.get_parent()
	verdict("F2 под иконкой копейщиков — кнопка ступени найма в одной колонке",
		tb != null and col != null and String(col.name) == "TrainColumn_spearman"
		and col.get_child_count() == 2 and col.get_child(1) == tb)
	verdict("F2б и у мечников своя", hud.find_child("TrainSpeed_train_warrior", true, false) != null)
	# ТЗ 05.11.2026, п. 6: плитка ближе к квадрату, но прямоугольная, со стрелкой
	var tsz: Vector2 = tb.custom_minimum_size if tb != null else Vector2.ZERO
	var icon_w: float = (col.get_child(0) as Control).custom_minimum_size.x if col != null else 0.0
	verdict("F2в кнопка темпа — плитка %.0f×%.0f (иконка %.0f): по ширине иконки (ТЗ 14.11), шире своей высоты, зелёная стрелка" % [
		tsz.x, tsz.y, icon_w],
		# ТЗ 14.11.2026, п. 12 (barracks_panel_v2): плитка во всю ширину иконки
		tb != null and (absf(tsz.x - icon_w) < 1.5 if _OptE.barracks_panel_v2 else tsz.x < icon_w * 0.8)
		and tsz.x > tsz.y * 1.2 and tsz.y >= 20.0
		and tb.find_child("TrainUpArrow", true, false) != null)
	for _k in range(3):
		_buy_done(key)
	var m3: float = GameManager.train_time_mult(F, "barracks", "spearman")
	var c3: Dictionary = GameManager.train_cost_for(F, "barracks", "spearman")
	var k3: float = 1.0 + _UCfg.train_cost_add_at(key, 3)
	var t3s: float = GameManager.train_time_at("barracks", "spearman", 3)
	verdict("F3 три ступени: время ×%.2f (%.0f с → %.0f с, −%d %%), цена %s (k=%.2f)" % [
		m3, cfg_t * tm0, t3s, int(round(_UCfg.train_time_cut_at(key, 3) * 100.0)),
		"та же" if k3 <= 1.0 else "выше", k3],
		m3 <= 0.6 and absf(m3 - _UCfg.TRAIN_BASE_SLOW * (1.0 - _UCfg.train_time_cut_at(key, 3))) < 0.001
		and absf(t3s - cfg_t * m3) < 0.01
		and absf(float(c3[Constants.RESOURCE_FOOD]) - round(float(cfg_c[Constants.RESOURCE_FOOD]) * k3)) < 0.5
		and absf(float(c3[Constants.RESOURCE_WOOD]) - float(cfg_c[Constants.RESOURCE_WOOD])) < 0.5)
	# Каждая ступень заметна: не меньше 10 % исходного времени долой
	var step_ok := true
	for l in range(1, GameManager.eco_max(key) + 1):
		if _UCfg.train_time_cut_at(key, l) - _UCfg.train_time_cut_at(key, l - 1) < 0.099:
			step_ok = false
	verdict("F3б каждая ступень режет не меньше 10 % времени найма", step_ok)
	while GameManager.eco_level(F, key) < GameManager.eco_max(key):
		if not _buy_done(key):
			break
	var m5: float = GameManager.train_time_mult(F, "barracks", "spearman")
	verdict("F4 пять ступеней: время ×%.2f, лучников ветка не тронула (×%.2f)" % [m5,
		GameManager.train_time_mult(F, "archery", "archer")],
		GameManager.eco_level(F, key) == 5 and m5 < m3 and m5 >= 1.0 - _UCfg.TRAIN_SPEED_CAP - 0.001
		and absf(GameManager.train_time_mult(F, "archery", "archer") - _UCfg.TRAIN_BASE_SLOW) < 0.001)
	_finish()
