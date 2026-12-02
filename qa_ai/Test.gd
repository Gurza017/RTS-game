extends Node

## СТЕНД ПРОВЕРКИ ИИ И КОНФИГА ЛИМИТОВ
##   1 КОНФИГ            — лимиты и размеры отрядов читаются и наглядны
##   2 СТАРТ             — у ИИ нет войск, только замок и рабочие
##   3 ЭКОНОМИКА/СТРОЙКА — рабочие до лимита, барак ЗА РЕСУРСЫ, кузница, наука
##   4 НАЙМ ДО ЛИМИТОВ   — отряды набираются по SQUAD_LIMIT, по одному заказу
##   5 РОЛИ              — гарнизон в ЗАЩИТЕ по кольцу у замка, излишки к озеру
##   6 АТАКА И ТАКТИКИ   — лимит набран → штурм, раскладка по тактике
##   8 НАГРУЗКА          — медиана TIME_PHYSICS_PROCESS при полной армии
##   7 ВОССТАНОВЛЕНИЕ    — армию выбили → барак и найм заново
## (пункт 8 стоит ПЕРЕД 7 намеренно: мерить нагрузку надо на полной армии,
##  а тест 7 эту армию уничтожает)

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg  := preload("res://scripts/unit_stats_config.gd")

var main: Node = null
var ai = null

## Накопленный журнал действий ИИ (все last_action по тикам)
var ai_log: Array = []
## Итоговые вердикты: [название, прошло?]
var verdicts: Array = []
## Снимок ролей в режиме «излишков»: армия ещё НЕ набрана, гарнизон уже полон.
## Именно этот режим и регулирует SEND_SURPLUS_TO_LAKE — после набора полного
## лимита отряды в любом случае уходят волной.
var surplus_snap: Dictionary = {}

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

## Один тик ИИ с записью действий в журнал
func ai_tick() -> void:
	ai.tick()
	var act: String = String(ai.last_action)
	if act != "":
		ai_log.append(act)

func verdict(title: String, ok: bool, detail: String = "") -> void:
	verdicts.append([title, ok])
	print("  ВЕРДИКТ %s: %s%s" % [title, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + detail) if detail != "" else ""])

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	# СТЕНД РАБОТАЕТ ЗА ПРЕДЕЛАМИ КАРТЫ: площадки вынесены далеко в сторону,
	# чтобы ни ИИ, ни лес, ни чужие отряды не мешали замеру. Жёсткая граница
	# мира стянула бы их все в угол поля — на время стенда её снимаем
	GameManager.world_bounds_enabled = false
	await frames(2)
	ai = main.enemy_ai
	# Ответный удар (TOTAL_RETALIATION) — не переменная этого стенда: на 60
	# потерях он на 120 с ставит ВСЕМ отрядам ROLE_ASSAULT, и блок 5 судит
	# оборону посреди удара
	ai._retal_next_ok = 1.0e12

	_test_config()
	await _test_start()
	await _test_economy_and_build()
	await _test_training_to_limits()
	_test_roles()
	await _test_assault_and_tactics()
	await _test_load()
	await _test_recovery()
	_summary()
	print("\n=== AI TEST DONE ===")
	get_tree().quit()

func _summary() -> void:
	print("\n═════ ИТОГ ═════")
	var bad := 0
	for v in verdicts:
		var row: Array = v
		if not bool(row[1]):
			bad += 1
		print("  %-46s %s" % [String(row[0]), "ПРОШЛО" if bool(row[1]) else "НЕ ПРОШЛО"])
	print("  провалов: %d из %d" % [bad, verdicts.size()])

# ═════════════════════════════════════════════════════════════════════════════
func _test_config() -> void:
	print("\n═════ 1. КОНФИГ ai_start_army_limit.gd ═════")
	print("  ЛИМИТЫ ОТРЯДОВ:")
	for key in _AICfg.SQUAD_LIMIT:
		var uid: String = String(key)
		print("    %-9s %d отрядов × %d моделей = %d бойцов" % [
			uid, _AICfg.squad_limit(uid), _UCfg.squad_size(uid),
			_AICfg.squad_limit(uid) * _UCfg.squad_size(uid)])
	var total_men := 0
	for key in _AICfg.SQUAD_LIMIT:
		var uid: String = String(key)
		total_men += _AICfg.squad_limit(uid) * _UCfg.squad_size(uid)
	print("    ВСЕГО: %d отрядов, %d бойцов" % [_AICfg.total_squad_limit(), total_men])
	print("  РАБОЧИЕ: старт=%d, лимит=%d" % [_AICfg.START_WORKERS, _AICfg.WORKER_LIMIT])
	print("  ГАРНИЗОН: %d отряда каждого типа у замка, излишки к озеру=%s" % [
		_AICfg.HOME_GUARD_PER_TYPE, str(_AICfg.SEND_SURPLUS_TO_LAKE)])
	print("  ТЕМП: мир=%.0f c, такт=%.1f c, заказов в очереди=%d" % [
		_AICfg.PEACE_SECONDS, _AICfg.THINK_INTERVAL, _AICfg.MAX_QUEUED_ORDERS])
	print("  ВОССТАНОВЛЕНИЕ: барак бесплатно=%s, порог потери армии=%d" % [
		str(_AICfg.REBUILD_BARRACKS_FREE), _AICfg.ARMY_LOST_THRESHOLD])
	print("  ТОЧКА СБОРА (озеро): %s, радиус спора=%.0f" % [
		str(main.ai_rally_point()), _AICfg.LAKE_CONTEST_RADIUS])
	print("  РАЗМЕР ОТРЯДА в unit_stats_config: копейщики=%d, лучники=%d, мечники=%d (предохранитель=%d)" % [
		_UCfg.SQUAD_SIZE_SPEARMEN, _UCfg.SQUAD_SIZE_ARCHERS,
		_UCfg.SQUAD_SIZE_SWORDSMEN, _UCfg.SQUAD_SIZE_HARD_CAP])
	print("  Building.MAX_SQUAD_SIZE=%d (должен равняться SQUAD_SIZE_HARD_CAP=%d)" % [
		Building.MAX_SQUAD_SIZE, _UCfg.SQUAD_SIZE_HARD_CAP])
	print("  ТАКТИКИ (%d, по кругу=%s), FLANK_SPREAD=%.0f:" % [
		_AICfg.TACTICS.size(), str(_AICfg.TACTICS_IN_ORDER), _AICfg.FLANK_SPREAD])
	for t in _AICfg.TACTICS:
		var d: Dictionary = t
		var parts: Array = []
		for uk in (d["layout"] as Dictionary):
			var uid: String = String(uk)
			var l: Dictionary = (d["layout"] as Dictionary)[uid]
			parts.append("%s(глубина %+.0f, фланг %.0f)" % [uid, float(l["depth"]), float(l["flank"])])
		print("    %-14s «%s»: %s" % [String(d["id"]), String(d["name"]), ", ".join(parts)])
	# Сверка: заказ найма реально берёт размер из SQUAD_SIZE_*
	var cfg_ok := Building.MAX_SQUAD_SIZE == _UCfg.SQUAD_SIZE_HARD_CAP
	# Лучники нанимаются в СТРЕЛКОВОЙ (09.09.2026), в бараках — пехота
	for pair in [["barracks", "spearman"], ["archery", "archer"], ["castle", "warrior"]]:
		var b: String = String(pair[0])
		var u: String = String(pair[1])
		var c: Dictionary = _UCfg.train_cfg(b, u)
		var want: int = _UCfg.squad_size(u)
		var same: bool = int(c.get("squad", -1)) == want
		cfg_ok = cfg_ok and same
		print("  TRAINING[%s][%s].squad=%d, squad_size()=%d → %s" % [
			b, u, int(c.get("squad", -1)), want, "OK" if same else "РАСХОЖДЕНИЕ"])
	verdict("1 конфиг связан с TRAINING и Building", cfg_ok)

# ═════════════════════════════════════════════════════════════════════════════
func _test_start() -> void:
	print("\n═════ 2. СТАРТ ИИ ═════")
	var workers := 0
	var combat := 0
	for n in get_tree().get_nodes_in_group("enemy_units"):
		if n is Worker: workers += 1
		else: combat += 1
	var blds: Array = []
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		blds.append((b as Building).display_name)
	print("  рабочих=%d (конфиг START_WORKERS=%d), БОЕВЫХ=%d (должно быть 0)" % [
		workers, _AICfg.start_workers(), combat])
	print("  постройки ИИ: %s" % str(blds))
	# 14.09.2026: рудник ИИ на нижней горушке принадлежит ему с рождения —
	# он не постройка ИИ по замыслу стенда (Main._spawn_gold_mines), отсеиваем
	var own: Array = []
	for nm in blds:
		if not String(nm).begins_with("Золотой рудник"):
			own.append(nm)
	# ── СТАРТОВАЯ ОБОРОНА КРЕПОСТИ (15.09.2026) ─────────────────────────────
	# Прежнее свойство «0 боевых, только замок» РАЗВЁРНУТО заказом: ИИ выходит
	# с башнями (HOME_TOWERS), лучниками в них и на крыше (сняты с карты —
	# в enemy_units их нет) и спящей ОХРАНОЙ за замком. Полевой армии при этом
	# по-прежнему ноль: каждый боевой на карте обязан быть отрядом охраны и
	# спать (home_guard + dormant); строит и нанимает ИИ всё так же с нуля
	var towers := 0
	var other: Array = []
	for nm in own:
		if String(nm) == "Замок":
			continue
		if String(nm).begins_with("Башня") or String(nm).begins_with("Сторожевая"):
			towers += 1
		else:
			other.append(nm)
	var has_castle: bool = own.has("Замок")
	var want_towers: int = _AICfg.HOME_TOWERS.size() if _AICfg.HOME_DEFENSE_ENABLED else 0
	var want_guard := 0
	if _AICfg.HOME_DEFENSE_ENABLED:
		for row in _AICfg.home_guard_squads():
			want_guard += int((row as Dictionary)["count"])
	var guard_ok := true
	for n in get_tree().get_nodes_in_group("enemy_units"):
		if n is Worker:
			continue
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if not GameManager.squad_is_home_guard(u.squad_id) or not u.dormant:
			guard_ok = false
	verdict("2 старт: %d рабочих, замок + %d башен, боевых на карте %d и все — спящая охрана" % [
			_AICfg.start_workers(), want_towers, want_guard],
		workers == _AICfg.start_workers() and has_castle and towers == want_towers
			and other.is_empty() and combat == want_guard and guard_ok,
		"боевых=%d (надо %d, охрана+сон=%s) рабочих=%d башен=%d постройки=%s" % [
			combat, want_guard, str(guard_ok), workers, towers, str(blds)])
	await frames(1)

# ═════════════════════════════════════════════════════════════════════════════
## Прокрутить производство здания мгновенно (в тесте ждать минуты незачем)
func flush(bld: Building, cap: int = 400) -> void:
	var guard := 0
	while guard < cap:
		if bld == null or not is_instance_valid(bld):
			return
		if bld.production_queue.is_empty() and bld._pending_spawns.is_empty():
			return
		bld._production_timer = 99999.0
		# ПАУЗУ МЕЖДУ ШЕРЕНГАМИ ТОЖЕ ПРОМАТЫВАЕМ. Отряд выходит из ворот
		# шеренга за шеренгой с задержкой ROW_RELEASE_SEC (см. Building):
		# у отряда в 50 человек это почти две секунды, и прежнего запаса кадров
		# не хватало — последняя шеренга не успевала выйти, и стенд мерил
		# неполный отряд (замер: 15 лучников из 20). Здесь нас интересует
		# ИТОГОВЫЙ состав, а не темп выхода: его проверяет qa_spear, раздел A
		bld._row_gate = 0.0
		await get_tree().process_frame
		guard += 1

## ДОВЕСТИ ВСЕ СТРОЙКИ ИИ ДО КОНЦА.
## Ждать вживую, пока рабочие дойдут до фундамента и настучат положенные
## секунды, стенд не может — прогон растянулся бы на минуты. Поэтому ждём
## РЕАЛЬНОГО прихода артели (это и есть проверяемое поведение: ИИ действительно
## посылает рабочих на стройку), а сам прогресс доматываем.
## Возвращает число достроенных зданий
## ЖДЁМ ФИЗИЧЕСКИЕ КАДРЫ, А НЕ ОТРИСОВОЧНЫЕ.
##
## Здесь стоял `await process_frame`, и «240 кадров» означало не 4 секунды
## симуляции, а «столько, сколько успеет отрисовка» — в headless она обгоняет
## фиксированные 60 Гц физики, причём тем сильнее, чем дешевле кадр. Артель ИИ
## физически не успевала дойти до аварийного фундамента, и проверка 7 падала на
## ровном месте, реагируя на посторонние правки производительности. Это тот
## самый разбор, что записан в CLAUDE.md про Engine.max_fps = 0
func _finish_sites(max_frames: int = 240) -> int:
	var done := 0
	var guard := 0
	while guard < max_frames:
		var sites: Array = []
		for s in get_tree().get_nodes_in_group("construction_sites"):
			if is_instance_valid(s) and (s as Building).faction == Constants.FACTION_ENEMY:
				sites.append(s)
		if sites.is_empty():
			return done
		for s in sites:
			# Артель уже стучит — доматываем прогресс до готовности
			if s.builder_count() > 0:
				s.progress = s.build_time
				done += 1
		await get_tree().physics_frame
		guard += 1
	return done

func _enemy_castle() -> Castle:
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if b is Castle:
			return b as Castle
	return null

func _enemy_barracks() -> Building:
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if b is Barracks:
			return b as Building
	return null

## Стрелковая ИИ (09.09.2026): лучники нанимаются в ней, и её очередь стенд
## обязан проматывать наравне с бараком и замком — иначе лучники честно
## строятся тридцать секунд каждый, и «найм до лимитов» их не дожидается
## Конюшня и осадная мастерская (ТЗ 09.11.2026) — та же причина, что у стрелковой
func _enemy_bld(id: String) -> Building:
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if is_instance_valid(b) and b is Building and (b as Building).building_id == id:
			return b as Building
	return null

func _enemy_archery() -> Building:
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if is_instance_valid(b) and b is Building and (b as Building).building_id == "archery":
			return b as Building
	return null

func _count_enemy(kind: String) -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group("enemy_units"):
		if not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		if (u as Unit).stat_id == kind:
			n += 1
	return n

func _rich() -> void:
	for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
			Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.add_resource(Constants.FACTION_ENEMY, int(t), 500000.0)

func _test_economy_and_build() -> void:
	print("\n═════ 3. ЭКОНОМИКА И СТРОЙКА ═════")
	var gold_before: float = ResourceManager.get_amount(
		Constants.FACTION_ENEMY, Constants.RESOURCE_GOLD)
	print("  ресурсы ИИ до накачки: золото=%.0f" % gold_before)
	_rich()
	ai._peace_over = true    # мирную фазу в тесте не выжидаем
	var castle := _enemy_castle()
	# Тикаем ИИ и прокручиваем очередь замка, пока рабочие не выйдут на лимит
	for step in range(40):
		await ai_tick()
		await flush(castle, 60)
		await _finish_sites()
		var w := _count_enemy("worker")
		if w >= _AICfg.WORKER_LIMIT:
			break
	# ИИ строит ЧЕРЕЗ ФУНДАМЕНТ, как и игрок: барак с кузницей появляются не
	# мгновенно, а после того, как артель достучит стройку. Даём ИИ ещё
	# несколько тактов на закладку и достройку обоих зданий
	for step2 in range(12):
		await ai_tick()
		await _finish_sites()
	var workers: int = _count_enemy("worker")
	print("  рабочих стало: %d (лимит %d)" % [workers, _AICfg.WORKER_LIMIT])
	var names: Array = []
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		names.append((b as Building).display_name)
	print("  постройки ИИ: %s" % str(names))
	# Первый барак должен быть КУПЛЕН, а не выдан бесплатно
	var free_early := false
	var research := 0
	for line in ai_log:
		var s: String = String(line)
		if s.find("бесплатно") >= 0:
			free_early = true
		if s.find("исследование") >= 0:
			research += 1
	print("  журнал ИИ (стройка): барак бесплатно до потери армии=%s, исследований=%d" % [
		str(free_early), research])
	var log_tail: Array = []
	for i in range(maxi(0, ai_log.size() - 6), ai_log.size()):
		log_tail.append(String(ai_log[i]))
	print("  последние записи журнала: %s" % str(log_tail))
	# С экономикой v2 (ТЗ 30.10.2026) потолок рабочих — eco.worker_limit(), база — WORKER_LIMIT
	var wcap: int = ai.eco.worker_limit() if _Opt.ai_eco_v2 else _AICfg.WORKER_LIMIT
	verdict("3 рабочие до WORKER_LIMIT", workers >= _AICfg.WORKER_LIMIT and workers <= wcap,
		"%d из %d (потолок %d)" % [workers, _AICfg.WORKER_LIMIT, wcap])
	verdict("3 барак и кузница построены",
		names.has("Бараки") and names.has("Кузница"), str(names))
	verdict("3 ПЕРВЫЙ барак куплен за ресурсы (не бесплатно)", not free_early)
	verdict("3 идут исследования в кузнице", research > 0, "исследований=%d" % research)

# ═════════════════════════════════════════════════════════════════════════════
func _test_training_to_limits() -> void:
	print("\n═════ 4. НАЙМ ДО ЛИМИТОВ ═════")
	var castle := _enemy_castle()
	var barracks := _enemy_barracks()
	if barracks == null:
		verdict("4 найм до лимитов", false, "барак не построен")
		return
	print("  барак есть: %s" % (barracks as Building).display_name)
	var max_queue := 0
	for step in range(200):
		await ai_tick()
		max_queue = maxi(max_queue, barracks.production_queue.size())
		max_queue = maxi(max_queue, castle.production_queue.size())
		await flush(barracks, 80)
		await flush(castle, 80)
		await flush(_enemy_archery(), 80)
		await flush(_enemy_bld("stable"), 80)
		await flush(_enemy_bld("siege_workshop"), 80)
		_snap_surplus()
		# С 27.10.2026 army_ready() — доля ASSAULT_READY_FRACTION лимита (штурм
		# раньше полного набора); проверка 4 ниже — про ПОЛНЫЙ лимит, поэтому
		# ждём и готовности, и набора всех родов до SQUAD_LIMIT
		if ai.army_ready() and _at_limits():
			break
		if step % 40 == 0:
			print("    шаг %3d: %s" % [step, ai.report()])
	# ДОЖДАТЬСЯ, ПОКА ПОСЛЕДНИЙ ЗАКАЗ ВЫЙДЕТ ИЗ ВОРОТ. Цикл выше обрывается по
	# army_ready(), а тот считает ОТРЯДЫ: последний отряд числится готовым, едва
	# из ворот вышла его первая шеренга. Замерять состав в этот момент — значит
	# ловить недособранный отряд (замер: 10 лучников из 20)
	await flush(barracks, 400)
	await flush(castle, 400)
	await flush(_enemy_archery(), 400)
	await flush(_enemy_bld("stable"), 400)
	await flush(_enemy_bld("siege_workshop"), 400)
	await ai_tick()
	# Раздача планов — очередью с бюджетом времени на кадр: блок 5 судит стойку
	# после того, как очередь опустела (свой такт ИИ на это время придержан)
	var qg := 0
	while ai._order_at < ai._order_queue.size() and qg < 600:
		ai._think_timer = 0.0
		await get_tree().process_frame
		qg += 1
	print("  ИТОГ: %s" % ai.report())
	print("  максимум заказов в одной очереди: %d (лимит MAX_QUEUED_ORDERS=%d)" % [
		max_queue, _AICfg.MAX_QUEUED_ORDERS])
	# Число отрядов и размер каждого
	var sizes: Dictionary = {}
	for s in ai.squads:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		if not sizes.has(uid):
			sizes[uid] = []
		# ПИК состава, а не живые сейчас: со спринта 18 у базы ИИ стоит второй
		# пень с троллем и гноллами, и отряд ИИ, прошедший мимо, законно теряет
		# людей (A/B: без второго пня все 21 отряд полные). Проверяем то, ради
		# чего написано — ИИ НАНИМАЕТ отряды полного штата
		(sizes[uid] as Array).append(maxi(int(sq.get("peak", 0)), (sq["members"] as Array).size()))
	var counts_ok := true
	var sizes_ok := true
	for t in _AICfg.combat_types():
		var uid: String = String(t)
		var arr: Array = sizes.get(uid, [])
		var want_n: int = _AICfg.squad_limit(uid)
		var want_sz: int = _UCfg.squad_size(uid)
		if arr.size() != want_n:
			counts_ok = false
		for v in arr:
			if int(v) != want_sz:
				sizes_ok = false
		print("    %-9s отрядов=%d (лимит %d), размеры=%s (ожидался %d)" % [
			uid, arr.size(), want_n, str(arr), want_sz])
	print("  всего боевых юнитов ИИ: %d" % ai.army_size())
	verdict("4 число отрядов = SQUAD_LIMIT по каждому типу", counts_ok)
	verdict("4 размер каждого отряда (пик состава) = squad_size()", sizes_ok)
	verdict("4 очередь здания <= MAX_QUEUED_ORDERS",
		max_queue <= _AICfg.MAX_QUEUED_ORDERS, "максимум %d" % max_queue)
	verdict("4 army_ready() = true", bool(ai.army_ready()))
	if surplus_snap.is_empty():
		print("  снимок режима излишков не получен (гарнизон не успел заполниться)")
	else:
		print("  снимок режима излишков (армия ещё не набрана, гарнизон полон): роли=%s, отрядов=%d" % [
			str(surplus_snap["roles"]), int(surplus_snap["total"])])
		print("    постов гарнизона в снимке=%d, минимальный зазор между постами=%.1f м" % [
			int(surplus_snap["guard_posts"]), float(surplus_snap["post_gap"])])
		verdict("5 посты гарнизона разнесены и в режиме удержания дома",
			float(surplus_snap["post_gap"]) > 2.0 or int(surplus_snap["guard_posts"]) < 2,
			"постов=%d, зазор=%.1f м" % [
				int(surplus_snap["guard_posts"]), float(surplus_snap["post_gap"])])

## ── СКОЛЬКО ГАРНИЗОННЫХ ОТРЯДОВ ЭТОГО ТИПА ВООБЩЕ ВОЗМОЖНО ────────────────
## Гарнизон просит HOME_GUARD_PER_TYPE отрядов каждого типа, но ВСЕГО отрядов
## типа не больше SQUAD_LIMIT. При семёрке в гарнизоне и лимитах 10/6/5 семь
## лучников не существует в природе: их всего пять. Стенд обязан проверять
## СВОЙСТВО («гарнизон укомплектован настолько, насколько возможно»), а не
## число из одного конфига в отрыве от другого — иначе он краснеет на
## правильном коде, что и происходило (guard=18 при «ожидалось 21», по типам
## мечники 6 из 6 и лучники 5 из 5, то есть ровно потолок)
func _guard_want(uid: String) -> int:
	return mini(_AICfg.home_guard(uid), _AICfg.squad_limit(uid))

func _guard_want_total() -> int:
	var n := 0
	for t in _AICfg.combat_types():
		n += _guard_want(String(t))
	return n
## Поймать момент, когда гарнизон уже укомплектован, а лимит армии ещё нет
## Все боевые рода набраны до squad_limit (проверка 4 — «найм до лимитов»)
func _at_limits() -> bool:
	for t in _AICfg.combat_types():
		var uid: String = String(t)
		if ai.squad_count(uid) < _AICfg.squad_limit(uid):
			return false
	return true

func _snap_surplus() -> void:
	if not surplus_snap.is_empty() or ai.army_ready():
		return
	var want_guard: int = _guard_want_total()
	var roles: Dictionary = {}
	for s in ai.squads:
		var r: String = String((s as Dictionary)["role"])
		roles[r] = int(roles.get(r, 0)) + 1
	if ai.squads.size() <= want_guard:
		return
	# Рудник, рейд, группа на брод и вылазка берутся ДО гарнизона (спринт 17,
	# сценарий карты 13.09.2026): «гарнизон полон» — с поправкой на них
	var expansion: int = int(roles.get("mine", 0)) + int(roles.get("raid", 0)) 		+ int(roles.get("field", 0)) + int(roles.get("hunt", 0))
	if int(roles.get("guard", 0)) + expansion < want_guard:
		return
	# Заодно меряем разнос гарнизонных постов именно в этом режиме: при
	# SEND_SURPLUS_TO_LAKE=false домой садятся ВСЕ отряды, и кольцо постов
	# может оказаться поделено не на всех
	var posts: Array = []
	for s in ai.squads:
		var sq: Dictionary = s
		if String(sq["role"]) == ai.ROLE_GUARD:
			posts.append(sq["target"] as Vector3)
	var gap := 1.0e9
	for i in range(posts.size()):
		for j in range(i + 1, posts.size()):
			var a: Vector3 = posts[i]
			var b: Vector3 = posts[j]
			gap = minf(gap, a.distance_to(b))
	if posts.size() < 2:
		gap = -1.0
	surplus_snap = {
		"roles": roles, "total": ai.squads.size(),
		"guard_posts": posts.size(), "post_gap": gap,
	}

# ═════════════════════════════════════════════════════════════════════════════
func _test_roles() -> void:
	print("\n═════ 5. РОЛИ ОТРЯДОВ ═════")
	var castle := _enemy_castle()
	var by_role: Dictionary = {}
	var guard_stance_ok := 0
	var guard_total := 0
	var guard_by_type: Dictionary = {}
	var guard_posts: Array = []
	var guard_post_type: Array = []
	var field_targets: Array = []
	for s in ai.squads:
		var sq: Dictionary = s
		var r: String = String(sq["role"])
		var uid: String = String(sq["type"])
		by_role[r] = int(by_role.get(r, 0)) + 1
		var members: Array = sq["members"]
		if r == ai.ROLE_GUARD:
			guard_total += 1
			guard_by_type[uid] = int(guard_by_type.get(uid, 0)) + 1
			guard_posts.append(sq["target"] as Vector3)
			guard_post_type.append(uid)
			var all_def := true
			for m in members:
				if (m as Unit).stance != _UCfg.STANCE_DEFENSE:
					all_def = false
			# Пополнение после потерь (второй пень) взводит issued=false, и до
			# следующего такта новобранец стоит в стойке рождения — это
			# ОЖИДАНИЕ приказа, а не нарушение стойки гарнизона
			if all_def or not bool(sq.get("issued", true)):
				guard_stance_ok += 1
		else:
			field_targets.append(sq["target"] as Vector3)
	print("  роли: %s" % str(by_role))
	print("  гарнизонных отрядов=%d, из них полностью в стойке ЗАЩИТА=%d" % [
		guard_total, guard_stance_ok])
	print("  гарнизон по типам: %s (ожидалось по %d на тип)" % [
		str(guard_by_type), _AICfg.HOME_GUARD_PER_TYPE])
	# Гарнизон стоит у замка, поле — у озера
	var rally: Vector3 = main.ai_rally_point()
	for s in ai.squads:
		var sq: Dictionary = s
		var t: Vector3 = sq["target"]
		var d_castle: float = t.distance_to(castle.global_position) if castle != null else -1.0
		print("    %-9s роль=%-8s цель=(%.0f, %.0f)  до замка=%.0f м, до озера=%.0f м" % [
			String(sq["type"]), String(sq["role"]), t.x, t.z,
			d_castle, t.distance_to(rally)])
	# Посты гарнизона должны быть РАЗНЕСЕНЫ по кольцу
	var min_gap := 1.0e9
	for i in range(guard_posts.size()):
		for j in range(i + 1, guard_posts.size()):
			var a: Vector3 = guard_posts[i]
			var b: Vector3 = guard_posts[j]
			min_gap = minf(min_gap, a.distance_to(b))
	if guard_posts.size() < 2:
		min_gap = -1.0
	# ── ГАРНИЗОН БОЛЬШЕ НЕ КОЛЬЦО, А ЗАСЛОН ЛИЦОМ К ПРОТИВНИКУ ──────────────
	# Здесь стояла проверка «все посты на радиусе GUARD_RING». Она отражала
	# прежнее требование и покраснела, как только владелец заказал заслон:
	# копейщики перед зданиями, стрелки за их спинами. Кольцо это требование
	# выполнить не может в принципе — половина постов на нём смотрит в тыл, а
	# род войск оно не различает вовсе.
	# Проверяем НОВОЕ свойство: построение развёрнуто на противника, и
	# копейщики стоят глубже по курсу, чем лучники (то есть впереди них)
	var scr_course: Vector3 = ai._defense_course(castle) if castle != null else Vector3.FORWARD
	var ring_ok := true
	var ring_r: Array = []
	# СРЕДНЯЯ глубина по роду войск (15.09.2026), а не последний пост: с
	# несколькими башнями (стартовая оборона крепости + пограничные) пары
	# периметра стоят у РАЗНЫХ башен, и «последний копейщик» против «последнего
	# лучника» сравнивал посты разных башен. Свойство прежнее: копейщики в
	# среднем глубже по курсу на врага, чем лучники
	var depth_sum: Dictionary = {}
	var depth_n: Dictionary = {}
	var depth_by_type: Dictionary = {}
	for pi in range(guard_posts.size()):
		var pv: Vector3 = guard_posts[pi]
		var d: float = pv.distance_to(castle.global_position) if castle != null else 0.0
		ring_r.append(snappedf(d, 0.1))
		var depth: float = (pv - castle.global_position).dot(scr_course) if castle != null else 0.0
		var ty: String = String(guard_post_type[pi])
		depth_sum[ty] = float(depth_sum.get(ty, 0.0)) + depth
		depth_n[ty] = int(depth_n.get(ty, 0)) + 1
		# Ни один пост не смотрит в тыл: заслон стоит между замком и врагом
		if depth <= 0.0:
			ring_ok = false
	for ty in depth_sum:
		depth_by_type[ty] = snappedf(float(depth_sum[ty]) / float(maxi(int(depth_n[ty]), 1)), 0.1)
	if depth_by_type.has("spearman") and depth_by_type.has("archer"):
		if float(depth_by_type["spearman"]) <= float(depth_by_type["archer"]):
			ring_ok = false
	print("  посты гарнизона: радиусы от замка=%s, глубина по курсу на врага=%s, минимальный зазор=%.1f м" % [
		str(ring_r), str(depth_by_type), min_gap])
	# Излишки — у озера
	var field_far := 0
	var min_field_gap := 1.0e9
	for i in range(field_targets.size()):
		var fa: Vector3 = field_targets[i]
		if fa.distance_to(rally) > _AICfg.LAKE_CONTEST_RADIUS:
			field_far += 1
		for j in range(i + 1, field_targets.size()):
			var fb: Vector3 = field_targets[j]
			min_field_gap = minf(min_field_gap, fa.distance_to(fb))
	if field_targets.size() < 2:
		min_field_gap = -1.0
	print("  полевых отрядов=%d, из них дальше %.0f м от озера=%d, минимальный зазор между целями=%.1f м" % [
		field_targets.size(), _AICfg.LAKE_CONTEST_RADIUS, field_far, min_field_gap])

	var want_guard: int = _guard_want_total()
	var per_type_ok := true
	for t in _AICfg.combat_types():
		if int(guard_by_type.get(String(t), 0)) != _guard_want(String(t)):
			per_type_ok = false
	if _AICfg.DEFENSIVE_MODE:
		# ОБОРОНИТЕЛЬНЫЙ РЕЖИМ: ролей field/assault не бывает вовсе — излишки
		# уходят в заслон (line) и патрули (patrol), см. EnemyAI._command_squads_defensive
		# СПРИНТ 17: отряд на рудник и рейд-отряд берутся ДО гарнизона —
		# гарнизон вправе недосчитаться ровно их
		# СЦЕНАРИЙ КАРТЫ (13.09.2026): до гарнизона берутся ещё ударная группа
		# на рудник у брода (роль field, ровно ford_group) и вылазка на
		# троллей (hunt) — гарнизон вправе недосчитаться и их
		var ford_n: int = ai.red.ford_group.size()
		var expansion: int = int(by_role.get(ai.ROLE_MINE, 0)) + int(by_role.get(ai.ROLE_RAID, 0)) \
			+ ford_n + int(by_role.get(ai.ROLE_HUNT, 0))
		verdict("5 гарнизон укомплектован до потолка каждого типа (минус рудник, рейд, брод, вылазка)",
			guard_total + expansion >= want_guard and guard_total <= want_guard,
			"guard=%d, ожидалось %d, рудник+рейд+брод+вылазка=%d, по типам %s" % [
				guard_total, want_guard, expansion, str(guard_by_type)])
		verdict("5 оборона: штурмовых ролей нет (полевая — только группа на брод)",
			int(by_role.get("assault", 0)) == 0 and int(by_role.get("field", 0)) == ford_n,
			"роли=%s, группа на брод=%d" % [str(by_role), ford_n])
		var line_n: int = int(by_role.get("line", 0))
		var patrol_n: int = int(by_role.get("patrol", 0))
		verdict("5 оборона: излишки в заслоне или патруле",
			(line_n + patrol_n) > 0 or ai.squads.size() <= want_guard + expansion,
			"line=%d, patrol=%d, всего отрядов=%d" % [line_n, patrol_n, ai.squads.size()])
		verdict("5 оборона: патрулей не больше PATROL_SQUADS",
			patrol_n <= _AICfg.PATROL_SQUADS,
			"patrol=%d, лимит %d" % [patrol_n, _AICfg.PATROL_SQUADS])
	elif _AICfg.SEND_SURPLUS_TO_LAKE:
		verdict("5 гарнизон укомплектован до потолка каждого типа",
			guard_total == want_guard and per_type_ok,
			"guard=%d, ожидалось %d, по типам %s" % [guard_total, want_guard, str(guard_by_type)])
		verdict("5 излишки в роли field у озера",
			int(by_role.get("field", 0)) > 0 and field_far == 0,
			"field=%d, дальше радиуса озера=%d" % [int(by_role.get("field", 0)), field_far])
	else:
		# Вердикт берётся по СНИМКУ режима излишков: к моменту секции 5 армия уже
		# набрана целиком и уходит волной независимо от SEND_SURPLUS_TO_LAKE
		if surplus_snap.is_empty():
			verdict("5 SEND_SURPLUS_TO_LAKE=false: все излишки в guard", false,
				"снимок режима излишков не получен")
		else:
			var r: Dictionary = surplus_snap["roles"]
			verdict("5 SEND_SURPLUS_TO_LAKE=false: все излишки в guard",
				int(r.get("field", 0)) == 0 and int(r.get("assault", 0)) == 0
					and int(r.get("guard", 0)) == int(surplus_snap["total"]),
				"снимок излишков: роли=%s из %d отрядов; на момент секции 5 (лимит набран) роли=%s" % [
					str(r), int(surplus_snap["total"]), str(by_role)])
	verdict("5 все гарнизонные бойцы в стойке ЗАЩИТА",
		guard_total > 0 and guard_stance_ok == guard_total,
		"%d из %d" % [guard_stance_ok, guard_total])
	verdict("5 гарнизон стоит заслоном лицом к врагу, копейщики впереди лучников",
		ring_ok, "глубина по курсу на врага=%s" % str(depth_by_type))
	verdict("5 посты гарнизона разнесены (не в одной точке)", min_gap > 2.0,
		"минимальный зазор=%.1f м" % min_gap)

# ═════════════════════════════════════════════════════════════════════════════
func _test_assault_and_tactics() -> void:
	print("\n═════ 6. АТАКА И ТАКТИКИ ═════")
	if not ai.army_ready():
		print("  ВНИМАНИЕ: лимит не набран, раскладка проверяется на том, что есть")
	# Игроку нужен замок, иначе ИИ некуда идти
	var pcastle: Castle = null
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle:
			pcastle = b as Castle
	if pcastle == null:
		pcastle = Castle.new()
		pcastle.faction = Constants.FACTION_PLAYER
		main.world_add(pcastle)
		pcastle.global_position = Vector3(-46.0, 0.0, -46.0)
		await frames(1)
	print("  замок игрока в (%.0f, %.0f)" % [pcastle.global_position.x, pcastle.global_position.z])
	for wave in range(_AICfg.TACTICS.size()):
		ai._wave_index = wave
		ai._tactic = _AICfg.tactic_for_wave(wave)
		# ШТУРМОВАЯ раскладка вызывается НАПРЯМУЮ. При DEFENSIVE_MODE обычный
		# tick() уводит отряды в заслон, и тактики волны никогда бы не строились,
		# хотя сам код раскладки живой и используется для глубины в обороне
		# ВОЛНА СЧИТАЕТСЯ УЖЕ СОБРАННОЙ. С авг. 2026 атака начинается не по
		# факту набора лимита, а после сбора на точке (EnemyAI._mustered): до
		# сбора все отряды идут К НЕЙ, и штурмовой раскладки просто нет. Здесь
		# проверяется именно раскладка, то есть стадия ПОСЛЕ сбора — сам сбор
		# проверяется отдельно, ниже
		ai._wave_out = true
		ai._command_squads(_enemy_castle())
		await frames(2)
		var tid: String = String(ai._tactic.get("id", "-"))
		print("    волна %d, тактика «%s»:" % [wave, tid])
		var course: Vector3 = (pcastle.global_position - _enemy_castle().global_position)
		course.y = 0.0
		course = course.normalized()
		var depth_by_type: Dictionary = {}
		var flank_by_type: Dictionary = {}
		var targets: Array = []
		var targets_by_type: Dictionary = {}
		for s in ai.squads:
			var sq: Dictionary = s
			if String(sq["role"]) == ai.ROLE_GUARD:
				continue
			var uid: String = String(sq["type"])
			var t: Vector3 = sq["target"]
			targets.append(t)
			if not targets_by_type.has(uid):
				targets_by_type[uid] = []
			(targets_by_type[uid] as Array).append(t)
			var rel: Vector3 = t - pcastle.global_position
			var depth: float = rel.dot(course)
			var right := Vector3(-course.z, 0.0, course.x)
			var flank: float = rel.dot(right)
			if not depth_by_type.has(uid):
				depth_by_type[uid] = []
				flank_by_type[uid] = []
			(depth_by_type[uid] as Array).append(snappedf(depth, 0.1))
			(flank_by_type[uid] as Array).append(snappedf(flank, 0.1))
			print("      %-9s глубина=%+6.1f м  фланг=%+6.1f м" % [uid, depth, flank])
		if ai.squads.is_empty():
			print("      (отрядов нет)")
			continue
		# Совпадающие цели — признак «все в одну точку».
		# Требование ТЗ: отряды ОДНОГО типа не должны целиться в одну точку.
		# Пересечение РАЗНЫХ типов в one_mass — заявленное поведение тактики,
		# поэтому печатается справочно и вердикт не валит.
		var min_gap := 1.0e9
		var pairs := 0
		for uk in targets_by_type:
			var arr: Array = targets_by_type[String(uk)]
			for i in range(arr.size()):
				for j in range(i + 1, arr.size()):
					var a: Vector3 = arr[i]
					var b2: Vector3 = arr[j]
					min_gap = minf(min_gap, a.distance_to(b2))
					pairs += 1
		if pairs == 0:
			min_gap = -1.0
		var min_any := 1.0e9
		for i in range(targets.size()):
			for j in range(i + 1, targets.size()):
				var a2: Vector3 = targets[i]
				var b3: Vector3 = targets[j]
				min_any = minf(min_any, a2.distance_to(b3))
		if targets.size() < 2:
			min_any = -1.0
		print("      минимальный зазор ВНУТРИ типа=%.1f м (пар %d), между любыми отрядами=%.1f м" % [
			min_gap, pairs, min_any])
		verdict("6 «%s»: отряды одного типа не в одной точке" % tid,
			pairs == 0 or min_gap > 0.5, "минимальный зазор внутри типа=%.1f м" % min_gap)
		var da: float = _avg(depth_by_type.get("archer", []))
		var ds: float = _avg(depth_by_type.get("spearman", []))
		var dw: float = _avg(depth_by_type.get("warrior", []))
		# Тип, у которого ВСЕ отряды сидят в гарнизоне, в волне не участвует —
		# требовать от него глубину нельзя
		var has_a: bool = not (depth_by_type.get("archer", []) as Array).is_empty()
		var has_s: bool = not (depth_by_type.get("spearman", []) as Array).is_empty()
		var has_w: bool = not (depth_by_type.get("warrior", []) as Array).is_empty()
		var all3: bool = has_a and has_s and has_w
		print("      средняя глубина: лучники=%+.1f%s, копейщики=%+.1f%s, рыцари=%+.1f%s" % [
			da, "" if has_a else " (в волне нет)", ds, "" if has_s else " (в волне нет)",
			dw, "" if has_w else " (в волне нет)"])
		if not all3:
			print("      в волне представлены не все типы — проверка глубины пропущена")
		# ── ТРЕБОВАНИЕ РАЗВЕРНУЛОСЬ (заказ владельца, авг. 2026) ────────────
		# Здесь проверялся порядок родов, СВОЙ У КАЖДОЙ ТАКТИКИ: «archers_front»
		# требовала лучников впереди копейщиков, «spears_back» — рыцарей впереди
		# всех. Теперь боевой порядок ЕДИНЫЙ и является инвариантом: копейщики
		# держат первую линию, лучники стоят строго за их спинами, мечники — по
		# краям. Тактики различаются глубиной и шириной, а не тем, кто ведёт.
		#
		# Поэтому проверка одна на все тактики и утверждает СВОЙСТВО строя, а не
		# числа из таблицы: поменяются глубины — стенд не покраснеет
		if all3:
			verdict("6 «%s»: копейщики впереди, лучники за их спинами" % tid,
				ds > da, "копейщики=%+.1f лучники=%+.1f (больше — ближе к игроку)" % [ds, da])
			verdict("6 «%s»: лучники не выставлены перед стеной копий" % tid,
				da <= ds, "лучники=%+.1f копейщики=%+.1f" % [da, ds])
		var fw: Array = flank_by_type.get("warrior", [])
		var w_plus := false
		var w_minus := false
		for v in fw:
			if float(v) > 1.0: w_plus = true
			if float(v) < -1.0: w_minus = true
		# Оба края разом набираются только при двух и более полевых отрядах
		# мечников: один отряд физически не может стоять слева и справа
		if fw.size() >= 2:
			verdict("6 «%s»: мечники разведены по ОБОИМ краям" % tid,
				w_plus and w_minus, "фланги мечников=%s" % str(fw))
		elif fw.size() == 1:
			verdict("6 «%s»: единственный отряд мечников ушёл на край" % tid,
				absf(float(fw[0])) > 1.0, "фланг мечников=%s" % str(fw))
		else:
			print("      полевых отрядов мечников нет — проверка флангов пропущена")

	# ═════════════════════════════════════════════════════════════════════════
	# 6д. СБОР ПЕРЕД АТАКОЙ: волна выходит целиком, а не по одному
	# ═════════════════════════════════════════════════════════════════════════
	# До сбора все полевые отряды обязаны идти К ТОЧКЕ СБОРА, а не на базу
	# игрока; после сбора — на базу. Это и есть требование «нападают единой
	# волной, а не поодиночке»
	var rally: Vector3 = ai._rally_point()
	ai._wave_out = false
	ai._command_squads(_enemy_castle())
	await frames(2)
	var to_rally := 0
	var to_base := 0
	var field_n := 0
	for s in ai.squads:
		var sq: Dictionary = s
		if String(sq["role"]) == ai.ROLE_GUARD:
			continue
		field_n += 1
		var t: Vector3 = sq["target"]
		if Vector2(t.x - rally.x, t.z - rally.z).length() < 40.0:
			to_rally += 1
		if Vector2(t.x - pcastle.global_position.x,
				t.z - pcastle.global_position.z).length() < 40.0:
			to_base += 1
	print("  до сбора: к точке сбора идут %d из %d, на базу игрока %d" % [
		to_rally, field_n, to_base])
	verdict("6д до сбора волна идёт на точку сбора, а не на базу игрока",
		field_n == 0 or to_rally >= to_base,
		"к сбору=%d, на базу=%d" % [to_rally, to_base])
	# Собрать волну искусственно: расставить всех у точки сбора
	for s in ai.squads:
		var sq2: Dictionary = s
		for m in (sq2["members"] as Array):
			# Правило 5: валидность — на СЫРОЙ ссылке, до приведения типа
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u != null:
				u.global_position = rally + Vector3(randf() * 4.0 - 2.0, 0.0,
					randf() * 4.0 - 2.0)
				u.sync_row()
	await frames(2)
	var mustered: bool = ai._mustered(ai.squads, rally)
	verdict("6е собравшаяся волна опознаётся как собранная", mustered,
		"_mustered=%s" % str(mustered))

func _avg(arr: Array) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += float(v)
	return s / float(arr.size())

# ═════════════════════════════════════════════════════════════════════════════
## Нагрузка при полной армии ИИ. Монитор TIME_PHYSICS_PROCESS долго держит
## залипшее значение тяжёлого кадра спавна, поэтому: прогрев 240 кадров,
## затем МЕДИАНА по 300 кадрам. По стенным часам не мерить — headless
## главный цикл упирается в 60 fps.
func _test_load() -> void:
	print("\n═════ 8. НАГРУЗКА ПРИ ПОЛНОЙ АРМИИ ═════")
	var units := get_tree().get_nodes_in_group("all_units").size()
	var e_units := get_tree().get_nodes_in_group("enemy_units").size()
	print("  юнитов на карте: всего=%d, из них у ИИ=%d, армия ИИ в отрядах=%d" % [
		units, e_units, ai.army_size()])
	await frames(240)                       # прогрев
	var samples: Array = []
	var orph: Array = []
	for i in range(300):
		await get_tree().process_frame
		samples.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		orph.append(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	samples.sort()
	var med: float = float(samples[samples.size() / 2])
	var p95: float = float(samples[int(float(samples.size()) * 0.95)])
	print("  TIME_PHYSICS_PROCESS: медиана=%.2f мс, минимум=%.2f мс, максимум=%.2f мс, p95=%.2f мс (%d кадров)" % [
		med, float(samples[0]), float(samples[samples.size() - 1]), p95, samples.size()])
	print("  OBJECT_ORPHAN_NODE_COUNT: начало=%.0f, конец=%.0f" % [
		float(orph[0]), float(orph[orph.size() - 1])])
	print("  прочие мониторы: узлов=%.0f, ресурсов=%.0f" % [
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_COUNT)])
	verdict("8 нет утечки осиротевших узлов",
		float(orph[orph.size() - 1]) <= float(orph[0]) + 5.0,
		"было %.0f, стало %.0f" % [float(orph[0]), float(orph[orph.size() - 1])])

# ═════════════════════════════════════════════════════════════════════════════
func _test_recovery() -> void:
	print("\n═════ 7. ВОССТАНОВЛЕНИЕ ПОСЛЕ ПОТЕРИ АРМИИ ═════")
	var before: int = ai.army_size()
	for u in get_tree().get_nodes_in_group("enemy_units"):
		if is_instance_valid(u) and not (u is Worker):
			(u as Unit)._die()
	var barracks := _enemy_barracks()
	if barracks != null:
		barracks.take_damage(99999.0)
	await frames(3)
	var log_before: int = ai_log.size()
	await ai_tick()
	await frames(2)
	print("  армия была=%d, после зачистки=%d, барак снесён" % [before, ai.army_size()])
	print("  действия ИИ сразу после потери: %s" % ai.last_action)
	# АВАРИЙНЫЙ БАРАК ТОЖЕ СТРОИТСЯ ЧЕРЕЗ ФУНДАМЕНТ. Проверяем, что ИИ его
	# ЗАЛОЖИЛ и довёл до конца, а не что здание возникло в тот же кадр
	var laid: bool = ai._site_in_progress("barracks")
	await _finish_sites()
	var rebuilt: bool = _enemy_barracks() != null
	print("  фундамент заложен=%s, здание достроено=%s" % [str(laid), str(rebuilt)])
	var free_rebuild := false
	for i in range(log_before, ai_log.size()):
		if String(ai_log[i]).find("бесплатно") >= 0:
			free_rebuild = true
	print("  барак восстановлен=%s, бесплатно=%s (REBUILD_BARRACKS_FREE=%s)" % [
		str(rebuilt), str(free_rebuild), str(_AICfg.REBUILD_BARRACKS_FREE)])
	var castle := _enemy_castle()
	for step in range(30):
		await ai_tick()
		await flush(_enemy_barracks(), 60)
		await flush(castle, 60)
		await flush(_enemy_archery(), 60)
		await flush(_enemy_bld("stable"), 60)
		await flush(_enemy_bld("siege_workshop"), 60)
		if ai.army_size() > 0:
			break
	print("  ИИ снова набирает: %s" % ai.report())
	print("  ресурсы ИИ: дерево=%.0f золото=%.0f" % [
		ResourceManager.get_amount(Constants.FACTION_ENEMY, Constants.RESOURCE_WOOD),
		ResourceManager.get_amount(Constants.FACTION_ENEMY, Constants.RESOURCE_GOLD)])
	verdict("7 барак отстроен после потери армии", rebuilt)
	verdict("7 аварийный барак выдан бесплатно",
		free_rebuild == _AICfg.REBUILD_BARRACKS_FREE)
	verdict("7 найм возобновлён", ai.army_size() > 0, "бойцов=%d" % ai.army_size())
