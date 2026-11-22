extends Node

## СТЕНД: НОВЫЕ МЕХАНИКИ КОПЕЙЩИКОВ (части 1, 2 задания)
##
## Разделы:
##   A — спавн у ворот: точка выхода у фасада, квадратный строй, выход рядами
##   B — подтягивание хвоста: +15% отставшим, когда первые ряды встали
##   C — отступление в замок: сброс режимов, отказ от боя, лечение, возврат
##   D — агро-радиус: обстрел ближе 12 поднимает отряд, дальше — нет
##   E — смыкание строя после боя и приоритет первых рядов
##   F — темп фаланги: атака из Defense медленнее обычного хода

const _UCfg := preload("res://scripts/unit_stats_config.gd")

var main: Node = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

## Ждать по ИГРОВЫМ часам (Unit.game_ms — сумма delta физики, аудит 22.10):
## сроки механик идут по ним, а headless крутит кадры отрисовки быстрее физики
func wait_ms(ms: int) -> void:
	var end: int = Unit.game_ms() + ms
	while Unit.game_ms() < end:
		await get_tree().process_frame

## Ждать, пока отряд перестанет двигаться. Признак — `moved_recently()`, то
## есть ФАКТ смещения за окно замера, а не `velocity` (намерение): упёршийся
## боец намерение сохраняет и «идёт» вечно. Потолок в ФИЗКАДРАХ, а не в
## миллисекундах: при снятом ограничении кадров отрисовка обгоняет физику
func _settle_spot(men: Array, max_frames: int) -> void:
	for _i in range(max_frames):
		await get_tree().physics_frame
		var moving := 0
		for m in men:
			var u := m as Unit
			if u != null and is_instance_valid(u) and u.moved_recently():
				moving += 1
		if moving == 0:
			return

func verdict(title: String, ok: bool, detail: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [title, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + detail) if detail != "" else ""])

func _mk_squad(kind: String, n: int, at: Vector3, cols: int = 0) -> Dictionary:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, kind)
	var c: int = cols if cols > 0 else Building.square_cols(n)
	var men: Array = []
	for i in range(n):
		var u: Unit = load("res://scenes/units/%s.tscn" % kind.capitalize()).instantiate()
		u.faction = Constants.FACTION_PLAYER
		get_tree().root.add_child(u)
		u.global_position = at + Vector3(
			float(i % c) * 0.7, 0.0, float(i / c) * 0.7)
		u.post_pos = u.global_position
		u.set("_post_valid", true)
		u.formation_row = i / c
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return {"sid": sid, "men": men}

func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.world_bounds_enabled = false
	# ОТСЕЧЕНИЕ ДАЛЬНИХ СПРАЙТОВ СНИМАЕМ. Площадки стенда вынесены за сотни
	# метров от точки обзора камеры, то есть заведомо за lod_radius: поза там
	# не пересчитывается вовсе, а вместе с ней не выполняется и решение об
	# опускании копья (оно принимается внутри Spearman._spear_leveled, которую
	# зовёт именно обновление позы)
	preload("res://scripts/perf_config.gd").sprite_lod = false
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	await frames(3)
	for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
			Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.add_resource(Constants.FACTION_PLAYER, int(t), 500000.0)
	await frames(1)

	await _test_gate_spawn()
	await _test_catch_up()
	await _test_retreat()
	await _test_aggro_band()
	await _test_reform()
	await _test_phalanx_pace()

	print("\n=== ИТОГ qa_spear: провалов: %d из %d ===" % [_fail, _pass + _fail])
	get_tree().quit()

# ═════════════════════════════════════════════════════════════════════════════
# A. СПАВН У ВОРОТ КВАДРАТНЫМ СТРОЕМ
# ═════════════════════════════════════════════════════════════════════════════
## Свои копейщики, вышедшие из этого здания (в радиусе r от него)
func _spawned_near(b: Building, r: float) -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("player_units"):
		var u := n as Spearman
		if u == null or u.is_dead():
			continue
		if u.global_position.distance_to(b.global_position) <= r:
			out.append(u)
	return out

func _test_gate_spawn() -> void:
	print("\n═════ A. СПАВН У ВОРОТ ═════")
	# Квадрат считается по составу, а не по прибитым в конфиге пяти колоннам
	verdict("A1 квадрат для 20 бойцов = 5 колонн",
		Building.square_cols(20) == 5, "получили %d" % Building.square_cols(20))
	verdict("A2 квадрат для 10 бойцов = 4 колонны (а не полоса 5×2)",
		Building.square_cols(10) == 4, "получили %d" % Building.square_cols(10))
	verdict("A3 квадрат для 9 = 3 колонны",
		Building.square_cols(9) == 3, "получили %d" % Building.square_cols(9))

	# ── ВОРОТА СМОТРЯТ ТУДА, КУДА НАРИСОВАН ФАСАД ───────────────────────────
	# Проверка требовала «ворота на середину карты» — и ровно это правило было
	# причиной жалобы «бойцы выходят сбоку от барака»: картинка здания прибита
	# фасадом к мировому +Z и от положения на карте не зависит вовсе, так что
	# ворота уезжали от нарисованных дверей тем сильнее, чем дальше барак от
	# центра. Сверяемся с фасадом (Building.facade_dir) — с тем же, с чем
	# сверяется игрок глазами
	var b := Barracks.new()
	b.faction = Constants.FACTION_PLAYER
	main.world_add(b)
	b.global_position = Vector3(-40, 0, -40)
	await frames(3)
	var gate: Vector3 = b._gate_position()
	var facade: Vector3 = b.facade_dir()
	var gate_dir := gate - b.global_position
	gate_dir.y = 0.0
	var align: float = gate_dir.normalized().dot(facade)
	print("  барак на %s, ворота на %s" % [str(b.global_position), str(gate)])
	verdict("A4 ворота смотрят туда же, куда нарисован фасад", align > 0.99,
		"совпадение направлений %.3f" % align)
	# И это НАСТОЯЩИЙ УЗЕЛ, а не вычисленная точка: спавн читает его мировую
	# позицию, поэтому подвинутый маркер обязан двигать и выход
	var mk: Node3D = b.get_node_or_null(Building.SPAWN_POINT_NAME) as Node3D
	verdict("A4б точка выхода — узел SpawnPoint под зданием",
		mk != null and mk.global_position.distance_to(gate) < 0.01,
		"узел=%s" % ("есть" if mk != null else "нет"))
	var wall: float = maxf(b.build_size.x, b.build_size.z) * 0.5
	var reach: float = gate_dir.length()
	verdict("A5 точка выхода у стены фасада, а не в поле",
		reach > wall and reach < wall + 2.0,
		"вынос %.2f м при полугабарите %.2f" % [reach, wall])

	# Выход рядами: заказ уходит не сплошной ниткой, а шеренгами с паузой
	b.squad_size = 12
	b.squad_cols = 4
	# Считаем ВЫШЕДШИХ НАПРЯМУЮ, а не через номер отряда: номер, снятый заранее,
	# успевает достаться чужому заказу (базу противника Main достраивает
	# отложенно и заводит свои отряды), а перебор «последнего непустого отряда»
	# пропускает запись, пока бойцы ещё стоят в очереди на вход в дерево
	var ok: bool = b.queue_unit("spearman", {}, 0.05)
	verdict("A6 заказ принят", ok)
	# Ждём ПОЯВЛЕНИЯ первого бойца, а не фиксированное число кадров: заказ
	# отрабатывает по таймеру производства, а вход в дерево идёт отложенно
	var t_wait: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_wait < 2000:
		await get_tree().process_frame
		if _spawned_near(b, 30.0).size() > 0:
			break
	await frames(1)
	var first_batch: int = _spawned_near(b, 30.0).size()
	await wait_ms(140)
	var mid_batch: int = _spawned_near(b, 30.0).size()
	await wait_ms(1200)
	var full: int = _spawned_near(b, 30.0).size()
	print("  вышло: сразу %d, через 0.14 с %d, через 1.4 с %d" % [
		first_batch, mid_batch, full])
	verdict("A7 первая шеренга выходит целиком, а не по два бойца",
		first_batch >= 3, "в первой партии %d" % first_batch)
	# ТЗ 19.09.2026-2 (п. 2): отряд появляется ЦЕЛИКОМ одним кадром — паузы
	# между шеренгами больше нет по замыслу (разворот прежнего требования)
	verdict("A8 отряд появляется целиком, без пауз между шеренгами (ТЗ 19.09)",
		first_batch == 12 and mid_batch == 12, "сразу %d, через 0.14 с %d из 12" % [first_batch, mid_batch])
	verdict("A9 отряд вышел полностью", full == 12, "вышло %d" % full)

	# И построился квадратом: ширина примерно равна глубине
	var men := _spawned_near(b, 30.0)
	# ── ЖДЁМ СВОЙСТВО, А НЕ ЧАСЫ (правила 11 и 12 в CLAUDE.md) ─────────────
	# Здесь стояло `wait_ms(600)` — ожидание по СТЕННЫМ часам, и оно же было
	# единственной причиной, по которой A10 мигал. На свободной машине отряд
	# успевает построиться за эти шестьсот миллисекунд (соотношение сторон
	# 1.29-1.36), а на загруженной — нет, и замер заставал его НА ПОЛПУТИ:
	# в большом прогоне шлюза, когда рядом работали другие стенды, выходило
	# ровно 2.20 при пороге 2.2. Ждём, пока строй ВСТАНЕТ, и не дольше
	# потолка в физкадрах — тогда число перестаёт зависеть от загрузки
	await _settle_spot(men, 900)
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	for m in men:
		var p: Vector3 = (m as Node3D).global_position
		minx = minf(minx, p.x); maxx = maxf(maxx, p.x)
		minz = minf(minz, p.z); maxz = maxf(maxz, p.z)
	var w: float = maxx - minx
	var d: float = maxz - minz
	var ratio: float = maxf(w, d) / maxf(minf(w, d), 0.01)
	print("  пятно отряда: %.2f × %.2f м, соотношение сторон %.2f" % [w, d, ratio])
	verdict("A10 пятно отряда близко к квадрату", ratio < 2.2,
		"соотношение %.2f" % ratio)

	for m in men:
		(m as Node).queue_free()
	b.queue_free()
	await frames(2)

# ═════════════════════════════════════════════════════════════════════════════
# B. ПОДТЯГИВАНИЕ ХВОСТА
# ═════════════════════════════════════════════════════════════════════════════
func _test_catch_up() -> void:
	print("\n═════ B. ПОДТЯГИВАНИЕ ХВОСТА (+15%) ═════")
	verdict("B1 прибавка ровно +15%",
		absf(Unit.CATCH_UP_FACTOR - 1.15) < 0.001,
		"CATCH_UP_FACTOR=%.3f" % Unit.CATCH_UP_FACTOR)

	var sq := _mk_squad("spearman", 12, Vector3(100, 0, 100))
	var sid: int = sq["sid"]
	var men: Array = sq["men"]
	await frames(2)
	# Разметка строя обнуляет счётчик дошедших
	GameManager.squad_set_formation(sid, [Vector3(100, 0, 100)], Vector3.FORWARD, false)
	verdict("B2 новый приказ снимает прибавку",
		not GameManager.squad_catching_up(sid))

	# Пока дошло меньше порога — прибавки нет
	for i in range(3):
		GameManager.squad_note_arrival(sid)
	verdict("B3 при 3 дошедших из 12 прибавки ещё нет",
		not GameManager.squad_catching_up(sid),
		"порог %.0f%%" % (GameManager.CATCH_UP_TRIGGER * 100.0))
	GameManager.squad_note_arrival(sid)
	GameManager.squad_note_arrival(sid)
	verdict("B4 перевалило за порог — прибавка включилась",
		GameManager.squad_catching_up(sid))

	# И она реально попадает в скорость отстающего
	var u: Unit = men[0]
	u.state = Unit.State.MOVING
	u.march_slow = false
	var fast: float = u._effective_speed()
	# ЧЕРЕЗ API, А НЕ ПРЯМОЙ ЗАПИСЬЮ В СЛОВАРЬ: прибавку отряд теперь РАЗДАЁТ
	# бойцам в момент переключения (GameManager.squad_set_catch_up), а не
	# опрашивается каждым идущим в каждом кадре
	GameManager.squad_set_catch_up(sid, false)
	var slow: float = u._effective_speed()
	print("  скорость отставшего: без прибавки %.3f, с прибавкой %.3f" % [slow, fast])
	# ТЗ 21.11.2026 вечер (tail_catch_up): прибавка читается из констант Unit, а не числом
	var want_k: float = Unit.CATCH_UP_TAIL if preload("res://scripts/perf_config.gd").tail_catch_up else Unit.CATCH_UP_FACTOR
	verdict("B5 отстающий едет ровно на прибавку хвоста (%.2f)" % want_k,
		absf(fast / maxf(slow, 0.001) - want_k) < 0.01,
		"отношение %.4f" % (fast / maxf(slow, 0.001)))

	# Дошедший (IDLE) прибавку НЕ получает — иначе строй разъезжался бы
	GameManager.squad_set_catch_up(sid, true)
	u.state = Unit.State.IDLE
	var idle_spd: float = u._effective_speed()
	u.state = Unit.State.MOVING
	verdict("B6 уже вставший на место прибавки не получает",
		absf(idle_spd - slow) < 0.001,
		"стоящий %.3f, базовая %.3f" % [idle_spd, slow])

	for m in men:
		(m as Node).queue_free()
	await frames(2)

# ═════════════════════════════════════════════════════════════════════════════
# C. ОТСТУПЛЕНИЕ В ЗАМОК
# ═════════════════════════════════════════════════════════════════════════════
func _test_retreat() -> void:
	print("\n═════ C. ОТСТУПЛЕНИЕ В ЗАМОК ═════")
	var castle := Castle.new()
	castle.faction = Constants.FACTION_PLAYER
	main.world_add(castle)
	castle.global_position = Vector3(-60, 0, -60)
	await frames(3)

	var sq := _mk_squad("spearman", 6, Vector3(-40, 0, -40))
	var sid: int = sq["sid"]
	var men: Array = sq["men"]
	# Отряд в бою: стойка обороны, назначенная цель, разметка строя
	var foe: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
	foe.faction = Constants.FACTION_ENEMY
	get_tree().root.add_child(foe)
	foe.global_position = Vector3(-39, 0, -40)
	foe.max_health = 1e9; foe.current_health = 1e9
	await frames(3)
	for m in men:
		var u := m as Unit
		u.set_stance("defense")
		u.command_attack(foe, true, true)
	GameManager.squad_set_formation(sid, [Vector3(-40, 0, -40)], Vector3.FORWARD, false)
	await frames(3)
	var in_fight := 0
	for m in men:
		if (m as Unit).attack_target != null:
			in_fight += 1
	verdict("C1 отряд действительно в бою", in_fight > 0,
		"с целью %d из %d" % [in_fight, men.size()])

	# Кнопка «в замок»
	var accepted: bool = castle.request_garrison(sid)
	await frames(2)
	verdict("C2 замок принял заявку на отступление", accepted)
	var retreating := 0
	var cleared_stance := 0
	var cleared_target := 0
	for m in men:
		var u := m as Unit
		if u.retreating: retreating += 1
		if not u._stance_holds_ground(): cleared_stance += 1
		if u.attack_target == null: cleared_target += 1
	verdict("C3 все перешли в режим отхода", retreating == men.size(),
		"%d из %d" % [retreating, men.size()])
	verdict("C4 стойка обороны сброшена", cleared_stance == men.size(),
		"%d из %d" % [cleared_stance, men.size()])
	verdict("C5 боевая цель сброшена", cleared_target == men.size(),
		"%d из %d" % [cleared_target, men.size()])
	verdict("C6 разметка строя снята",
		not GameManager.squad_has_formation(sid))

	# Урон по дороге НЕ разворачивает отряд обратно в бой
	for m in men:
		(m as Unit).take_damage(5.0, foe)
	await frames(3)
	var still_going := 0
	for m in men:
		var u := m as Unit
		if u.attack_target == null and u.retreating:
			still_going += 1
	verdict("C7 входящий урон не втягивает отступающих в бой",
		still_going == men.size(), "%d из %d" % [still_going, men.size()])
	verdict("C8 урон при этом проходит (отряд не бессмертен)",
		(men[0] as Unit).current_health < (men[0] as Unit).max_health)

	# Доходят до ворот и всасываются внутрь
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 12000:
		await get_tree().process_frame
		var inside := 0
		for m in men:
			if is_instance_valid(m) and (m as Unit).garrisoned:
				inside += 1
		if inside == men.size():
			break
	var inside_now := 0
	for m in men:
		if is_instance_valid(m) and (m as Unit).garrisoned:
			inside_now += 1
	# ЗОНД: кто не дошёл и где он стоит относительно врага и ворот. Нужен,
	# потому что «внутри 5 из 6» ничего не говорит о причине: застрял о
	# врага, не успел по стенным часам или встал у самых ворот
	var stuck_txt := ""
	for m in men:
		if is_instance_valid(m) and not (m as Unit).garrisoned:
			var u := m as Unit
			var p: Vector3 = u.global_position
			stuck_txt += " [%s в (%.1f, %.1f), до врага %.2f м, до ворот %.1f м, retreating=%s, цель=%s, контакт=%s]" % [
				u.name, p.x, p.z,
				Vector2(p.x - foe.global_position.x, p.z - foe.global_position.z).length(),
				Vector2(p.x - castle._gate_position().x, p.z - castle._gate_position().z).length()
					if castle.has_method("_gate_position") else -1.0,
				str(u.retreating), str(u.attack_target != null), str(u._enemy_contact)]
			stuck_txt += " {state=%d vel=%s move_target=(%.1f, %.1f) soa=%d order_pass=%s retreat_pass=%s from=(%.1f, %.1f) lock=%.2f panicked=%s garr_req=%s}" % [
				u.state, str(u.velocity), u.move_target.x, u.move_target.z, u._soa,
				str(u._forced_move_pass()), str(u._retreat_pass()),
				u._retreat_from.x, u._retreat_from.z, u._move_lock, str(u._panicked),
				str(u.get("_garrison_target") != null)]
			stuck_txt += " {bm_on=%s sprint=%s clear_enemy=%s soa_pos=%s}" % [
				str(u._bm_on), str(u.sprinting), str(u._clear_enemy),
				str(GameManager.army.pos_or(u._soa, Vector3.INF))]
	# ОПЫТ: чем именно отбрасывается шаг недошедшего
	for m in men:
		if is_instance_valid(m) and not (m as Unit).garrisoned:
			var u := m as Unit
			var p0: Vector3 = u.global_position
			var b0: int = GameManager.army.bm_blocked
			var sc0: int = GameManager.army.bm_enemy_scans
			var tc0: int = GameManager.army.bm_trunk_calls
			var blocked_sum := 0
			var scans_sum := 0
			var pending_sum := 0
			var moved_frames := 0
			var flags_seen := 0
			var pprev: Vector3 = p0
			for _k in range(60):
				await get_tree().physics_frame
				blocked_sum += GameManager.army.bm_blocked
				scans_sum += GameManager.army.bm_enemy_scans
				pending_sum += GameManager.army.bm_pending
				flags_seen |= int(GameManager.army._c.Flags(u._soa))
				var pn: Vector3 = u.global_position
				if Vector2(pn.x - pprev.x, pn.z - pprev.z).length_squared() > 1e-10:
					moved_frames += 1
				pprev = pn
			stuck_txt += " {60 кадров: заявок %d, сканов %d, отказов %d, кадров со сдвигом %d, флаги 0x%x (order_pass=%s retreating=%s clear_enemy=%s)}" % [
				pending_sum, scans_sum, blocked_sum, moved_frames, flags_seen,
				str((flags_seen >> 17) & 1 == 1), str((flags_seen >> 1) & 1 == 1), str((flags_seen >> 8) & 1 == 1)]
			var p1: Vector3 = u.global_position
			var dirv := Vector3(u.move_target.x - p0.x, 0.0, u.move_target.z - p0.z).normalized()
			var np: Vector3 = p0 + dirv * 0.033
			var fx: Vector3 = foe.global_position
			var n := Vector3(p0.x - fx.x, 0.0, p0.z - fx.z).normalized()
			var tang: Vector3 = dirv - n * dirv.dot(n)
			var core: float = Unit.BLOCK_RADIUS * Unit.PASS_CORE_FRAC
			stuck_txt += " {за 60 физкадров сдвиг %.3f м, отказов ядра +%d, сканов +%d | прямой шаг: block=%s | касательный: block=%s (|t|=%.3f) | до врага %.3f}" % [
				Vector2(p1.x - p0.x, p1.z - p0.z).length(),
				GameManager.army.bm_blocked - b0, GameManager.army.bm_enemy_scans - sc0,
				str(GameManager.army.enemy_block(u._soa, np.x, np.z, core, true)),
				str(GameManager.army.enemy_block(u._soa, p0.x + tang.x * 0.033, p0.z + tang.z * 0.033, core, true)),
				tang.length(), Vector2(p0.x - fx.x, p0.z - fx.z).length()]
			var tp: Vector3 = p0 + tang * 0.033
			stuck_txt += " {вода: тут=%s прямой=%s касат=%s, water_active=%s, стволов рядом (в 1.5 м)=%d, trunk_ignore=%.2f, bm_trunk_calls +%d}" % [
				str(GameManager.is_water(p0.x, p0.z)), str(GameManager.is_water(np.x, np.z)),
				str(GameManager.is_water(tp.x, tp.z)), str(GameManager.get("water_active")),
				GameManager.army.trunk_count_near(p0.x, p0.z, 1.5) if GameManager.army.has_method("trunk_count_near") else -1,
				u._trunk_ignore, GameManager.army.bm_trunk_calls - tc0]
			break
	verdict("C9 отряд дошёл до замка и зашёл внутрь",
		inside_now == men.size(), "внутри %d из %d%s" % [inside_now, men.size(), stuck_txt])
	if inside_now == men.size():
		verdict("C10 режим отхода снят на входе",
			not (men[0] as Unit).retreating)

	# Лечение внутри
	var hp_before: float = (men[0] as Unit).current_health
	await wait_ms(1500)
	var hp_after: float = (men[0] as Unit).current_health
	verdict("C11 внутри замка раненых лечат", hp_after > hp_before,
		"было %.1f, стало %.1f" % [hp_before, hp_after])

	# ПРОТИВНИКА УБИРАЕМ ДО ВЫПУСКА. Проверяем «вылеченный отряд сам уходит на
	# точку сбора», а вышедший из ворот отряд — уже обычный, без режима отхода:
	# заметив рядом врага, он совершенно правильно бросается на него, и марш
	# на флажок при этом прерывается. С живым врагом рядом проверять марш
	# бессмысленно — мерили бы авто-агро, а не возврат
	foe.queue_free()
	await frames(2)

	# Выпуск наружу — на точку сбора, строем
	castle.rally_point = Vector3(-20, 0, -20)
	castle.has_rally = true
	var released: bool = castle.release_garrison(sid)
	# Выпуск идёт через release_unit + command_move на каждого; даём кадрам
	# отработать, иначе последний из шестерых ловится ещё внутри стен
	await wait_ms(250)
	verdict("C12 отряд выпущен наружу", released)
	var outside := 0
	for m in men:
		if not (m as Unit).garrisoned:
			outside += 1
	verdict("C12b все шестеро оказались снаружи", outside == men.size(),
		"снаружи %d из %d" % [outside, men.size()])
	# «Идёт ИЛИ уже пришёл»: ближний к флажку боец успевает дойти за те же
	# кадры, что мы ждём, и честно переходит в IDLE — это не провал марша
	var out_ok := 0
	for m in men:
		var u := m as Unit
		if u.garrisoned:
			continue
		if u.state == Unit.State.MOVING \
				or u.global_position.distance_to(u.move_target) < 1.0:
			out_ok += 1
	verdict("C13 вышедшие идут на точку сбора (или уже дошли)",
		out_ok == men.size(), "%d из %d" % [out_ok, men.size()])
	var toward := 0
	for m in men:
		if (m as Unit).move_target.distance_to(Vector3(-20, 0, -20)) < 6.0:
			toward += 1
	verdict("C14 цель марша — именно точка сбора", toward == men.size(),
		"%d из %d" % [toward, men.size()])

	for m in men:
		if is_instance_valid(m): (m as Node).queue_free()
	castle.queue_free()
	await frames(3)

# ═════════════════════════════════════════════════════════════════════════════
# D. АГРО-РАДИУС ПО СТРЕЛКАМ
# ═════════════════════════════════════════════════════════════════════════════
func _test_aggro_band() -> void:
	print("\n═════ D. АГРО НА ЛУЧНИКОВ (10–12) ═════")
	verdict("D1 порог ответной атаки лежит в диапазоне 10–12",
		Unit.COUNTER_CHARGE_RANGE >= 10.0 and Unit.COUNTER_CHARGE_RANGE <= 12.0,
		"COUNTER_CHARGE_RANGE=%.1f" % Unit.COUNTER_CHARGE_RANGE)
	# ── РАЗВОРОТ (ТЗ 20.09.2026, п. 4.3) ──────────────────────────────────
	# Прежние «не меньше 10» утверждали снятое требование: инициатива сужена
	# до пяти метров, и сходить с места по своей воле боец вправе только к
	# тому, кто уже в AGGRO_RADIUS. Ответ на ОБСТРЕЛ при этом не тронут —
	# его держит COUNTER_CHARGE_RANGE (D1), и он обязан быть шире
	verdict("D2 ответ на обстрел шире радиуса собственной инициативы",
		Unit.COUNTER_CHARGE_RANGE > Unit.AGGRO_RADIUS,
		"AGGRO_RADIUS=%.1f, COUNTER_CHARGE_RANGE=%.1f" % [
			Unit.AGGRO_RADIUS, Unit.COUNTER_CHARGE_RANGE])

	# Стрелок ВНУТРИ полосы: отряд обязан подняться
	var near_sq := _mk_squad("spearman", 6, Vector3(200, 0, 200))
	var shooter: Unit = load("res://scenes/units/Archer.tscn").instantiate()
	shooter.faction = Constants.FACTION_ENEMY
	get_tree().root.add_child(shooter)
	shooter.global_position = Vector3(200, 0, 211)      # ~11 м
	shooter.max_health = 1e9; shooter.current_health = 1e9
	await frames(3)
	var dist_near: float = (near_sq["men"][0] as Node3D).global_position \
		.distance_to(shooter.global_position)
	for m in near_sq["men"]:
		(m as Unit).take_damage(3.0, shooter)
	await frames(4)
	var roused := 0
	for m in near_sq["men"]:
		var u := m as Unit
		if u.attack_target != null or u.state == Unit.State.ATTACKING:
			roused += 1
	print("  стрелок в %.1f м: поднялось %d из 6" % [dist_near, roused])
	verdict("D3 обстрел ближе 12 м поднимает отряд",
		roused >= 4, "поднялось %d из 6 (дистанция %.1f)" % [roused, dist_near])

	# Стрелок ЗА полосой: отряд стоит
	var far_sq := _mk_squad("spearman", 6, Vector3(300, 0, 300))
	var sniper: Unit = load("res://scenes/units/Archer.tscn").instantiate()
	sniper.faction = Constants.FACTION_ENEMY
	get_tree().root.add_child(sniper)
	sniper.global_position = Vector3(300, 0, 318)       # ~18 м
	sniper.max_health = 1e9; sniper.current_health = 1e9
	await frames(3)
	var dist_far: float = (far_sq["men"][0] as Node3D).global_position \
		.distance_to(sniper.global_position)
	var home: Array = []
	for m in far_sq["men"]:
		home.append((m as Node3D).global_position)
	for m in far_sq["men"]:
		(m as Unit).take_damage(3.0, sniper)
	await frames(6)
	var charged := 0
	for i in range(far_sq["men"].size()):
		var u: Unit = far_sq["men"][i]
		if (u as Node3D).global_position.distance_to(home[i] as Vector3) > 2.0:
			charged += 1
	print("  стрелок в %.1f м: сорвалось с места %d из 6" % [dist_far, charged])
	verdict("D4 обстрел дальше 12 м отряд с места не срывает",
		charged == 0, "ушло %d из 6 (дистанция %.1f)" % [charged, dist_far])

	for m in near_sq["men"] + far_sq["men"]:
		(m as Node).queue_free()
	shooter.queue_free(); sniper.queue_free()
	await frames(2)

# ═════════════════════════════════════════════════════════════════════════════
# E. СМЫКАНИЕ СТРОЯ ПОСЛЕ ПОТЕРЬ И ПОСЛЕ БОЯ
# ═════════════════════════════════════════════════════════════════════════════
func _test_reform() -> void:
	print("\n═════ E. СМЫКАНИЕ СТРОЯ ═════")
	var sq := _mk_squad("spearman", 12, Vector3(400, 0, 400), 4)
	var sid: int = sq["sid"]
	var men: Array = sq["men"]
	# Разметка: 3 шеренги по 4, фронт на +Z
	var slots: Array = []
	for row in range(3):
		for col in range(4):
			slots.append(Vector3(400.0 + float(col) * 0.7, 0.0,
				402.0 - float(row) * 0.7))
	GameManager.squad_set_formation(sid, slots, Vector3.BACK, false)
	await frames(2)

	# Выбиваем ВСЮ первую шеренгу
	for i in range(4):
		(men[i] as Unit)._die()
	await frames(3)
	GameManager.squads[sid]["reshuffled"] = 0
	var moved: bool = GameManager.squad_close_ranks(sid)
	await frames(2)
	verdict("E1 после потерь отряд смыкает ряды", moved)

	# ПРИОРИТЕТ ПЕРВЫХ РЯДОВ: восемь выживших обязаны занять первые восемь мест
	var alive := GameManager.squad_members(sid)
	# Сверяемся с move_target, а не с фактической позицией: приказ уже отдан,
	# а дойти боец ещё не успел. Допуск щедрый — command_move прогоняет точку
	# через land_target (перенос из воды на берег и зажим границ карты)
	print("  цели выживших:")
	for m in alive:
		print("    %s" % str((m as Unit).move_target))
	# Стоящий в своей ячейке приказа не получает (17.09.2026: hold_post переносит
	# пост, move_target не трогается) — сверяемся и с постом
	var front_taken := 0
	for si in range(mini(8, slots.size())):
		var slot: Vector3 = slots[si]
		for m in alive:
			if (m as Unit).move_target.distance_to(slot) < 0.4 					or (m as Unit).post_pos.distance_to(slot) < 0.4:
				front_taken += 1
				break
	print("  выживших %d, занято первых мест разметки: %d" % [alive.size(), front_taken])
	verdict("E2 выжившие идут на ПЕРВЫЕ места разметки, дыры уезжают в хвост",
		front_taken >= 7, "занято %d из 8" % front_taken)
	var last_slots_used := 0
	for si in range(8, slots.size()):
		for m in alive:
			if (m as Unit).move_target.distance_to(slots[si] as Vector3) < 0.4 					or (m as Unit).post_pos.distance_to(slots[si] as Vector3) < 0.4:
				last_slots_used += 1
				break
	verdict("E3 хвост разметки остаётся пустым", last_slots_used == 0,
		"занято хвостовых мест: %d" % last_slots_used)

	# ВЫХОД ИЗ БОЯ тоже собирает строй, даже без новых потерь
	GameManager.squads[sid]["reshuffled"] = 0
	var forced: bool = GameManager.squad_close_ranks(sid, true)
	verdict("E4 вышедший из боя отряд перестраивается и без потерь", forced)
	# «Потерь нет» надо ещё и обозначить: порог считается от состава НА МОМЕНТ
	# ПРИКАЗА, а он до сих пор помнит двенадцать человек из начала раздела
	GameManager.squads[sid]["at_order"] = GameManager.squad_members(sid).size()
	GameManager.squads[sid]["reshuffled"] = 0
	var not_forced: bool = GameManager.squad_close_ranks(sid, false)
	verdict("E5 без потерь и без флага строй не переступает", not not_forced)

	for m in alive:
		(m as Node).queue_free()
	await frames(2)

# ═════════════════════════════════════════════════════════════════════════════
# F. ТЕМП ФАЛАНГИ
# ═════════════════════════════════════════════════════════════════════════════
func _test_phalanx_pace() -> void:
	print("\n═════ F. ТЕМП АТАКИ ИЗ СТОЙКИ ЗАЩИТЫ ═════")
	# ЧИСЛО БЕРЁТСЯ ИЗ КОНФИГА, А НЕ ИЗ СТЕНДА. Множитель скорости стойки — это
	# баланс, и владелец его уже разворачивал (−25% → −35%). Проверяем СВОЙСТВО:
	# оборона медленнее атаки, и ровно на столько, сколько написано в таблице
	var _Cfg := preload("res://scripts/unit_stats_config.gd")
	var want: float = _Cfg.stance_stat("defense", "move_speed_mult", 1.0)
	verdict("F1 у обороны есть штраф скорости и он из конфига",
		want < 1.0 and want > 0.0,
		"STANCES.defense.move_speed_mult=%.3f" % want)

	var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
	u.faction = Constants.FACTION_PLAYER
	get_tree().root.add_child(u)
	u.global_position = Vector3(500, 0, 500)
	await frames(2)
	u.state = Unit.State.MOVING
	u.march_slow = false
	u.set_stance("attack")
	var plain: float = u._effective_speed()
	u.set_stance("defense")
	var phalanx: float = u._effective_speed()
	print("  ход обычный %.3f, фалангой %.3f" % [plain, phalanx])
	verdict("F2 фаланга идёт медленнее ровно на множитель стойки",
		absf(phalanx / maxf(plain, 0.001) - want) < 0.01,
		"отношение %.4f при множителе %.3f" % [phalanx / maxf(plain, 0.001), want])
	# ── БЕГ НЕ ОТМЕНЯЕТ ШТРАФ СТОЙКИ ────────────────────────────────────────
	# Был баг: `not sprinting and ...` — боец со щитом на бегу разгонялся до 1.4
	# базовой, то есть БЫСТРЕЕ обычной ходьбы
	u._set_sprinting(true)
	var run_def: float = u._effective_speed()
	u.set_stance("attack")
	var run_atk: float = u._effective_speed()
	u._set_sprinting(false)
	verdict("F3 бегущий в обороне не быстрее обычного шага",
		run_def <= plain + 0.001,
		"бег в обороне %.3f против обычного шага %.3f" % [run_def, plain])
	verdict("F4 штраф стойки действует и на бегу",
		absf(run_def / maxf(run_atk, 0.001) - want) < 0.01,
		"отношение на бегу %.4f" % (run_def / maxf(run_atk, 0.001)))
	u.state = Unit.State.IDLE
	var standing: float = u._effective_speed()
	verdict("F3 стоящую фалангу замедление не трогает",
		absf(standing - plain) < 0.001,
		"стоя %.3f, базовая %.3f" % [standing, plain])

	# Копья: на простом марше вверх, в атаке по приказу — наперевес
	u.set_stance("attack")
	u.command_move(Vector3(510, 0, 500))
	await frames(2)
	verdict("F4 на обычном марше копьё поднято",
		not bool(u.call("_spear_leveled")))
	var foe: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
	foe.faction = Constants.FACTION_ENEMY
	get_tree().root.add_child(foe)
	foe.global_position = Vector3(508, 0, 500)
	foe.max_health = 1e9; foe.current_health = 1e9
	await frames(2)
	u.command_attack(foe, true, true)
	await wait_ms(Spearman.DROP_DELAY_MAX_MS + 400)
	verdict("F5 в атаке ПО ПРИКАЗУ копьё опускается на марше",
		bool(u.call("_spear_leveled")),
		"ряд %d, цель %s" % [u._live_rank, str(u.attack_target != null)])
	# А подобранная самим цель копьё не опускает — НА ПОДХОДЕ. После F5 боец
	# стоит у цели, а с замесом «вольно» (ТЗ 02.11.2026, ease_melee_mix) ряды
	# 0-1 в контакте вжимаются во врага, и рывок «вольно» тоже опускает копья
	# законно. Поэтому проверка — издали: дальше срыва на рывок, вне контакта
	u.command_move(Vector3(520, 0, 500))
	await frames(2)
	var far_x: float = 508.0 + Unit.EASE_RUSH_DIST + 6.0
	u.global_position = Vector3(far_x, 0, 500)
	u.sync_row()
	u.command_attack(foe, false)
	await frames(2)
	verdict("F6 самостоятельно подобранная цель копьё на подходе не опускает",
		not bool(u.call("_spear_leveled")),
		"до цели %.1f м" % u.global_position.distance_to(foe.global_position))

	u.queue_free(); foe.queue_free()
	await frames(2)
