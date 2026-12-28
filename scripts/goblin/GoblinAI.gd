extends Node
const _SysM := preload("res://scripts/perf_config.gd")

## ═══════════════════════════════════════════════════════════════════════════
## ВОЖАК ОРДЫ — ЭКОНОМИКА, ВОЛНЫ, ОХРАНА (ТЗ 11.10.2026, часть 2: снос и новая)
## ═══════════════════════════════════════════════════════════════════════════
## ЧТО СНЕСЕНО. Прежний вожак (2000 строк) и его спутники рождали бойцов из
## шести источников без общего потолка: стартовая орда в 11 отрядов, спящий
## резерв, набеги по часам (GoblinRaids, без конца), волны на каждый рудник
## игрока раз в 240 с, «месть» по 1000 копейщиков раз в 10 минут, бесплатная
## разведка и бесплатное доукомплектование в хижинах. Выжившие не
## распускались — к 40-й минуте партии владельца на карте было ~5800
## гоблинов. Охрана рудников патрулировала кольцо 9 м вокруг самого рудника,
## куда толпа не помещалась, — вызволение (unstuck) крутилось вечно (4000
## событий за первые 4 минуты), а переприказ «держать точку» раз в 8 с будил
## всех стоящих.
##
## ЧТО ТЕПЕРЬ. Один источник войск — ГЛАВНАЯ ХАТА лагеря:
##   1) ЭКОНОМИКА (_economy_tick): хижины и хата дают еду, бойцы волн её
##      едят (содержание), копилка с потолком; рост дохода со временем;
##   2) ПРОИЗВОДСТВО (_production_tick): план следующей волны по шаблону
##      (spawn_config.WAVE_PATTERN), отряды покупаются за еду по одному и
##      рождаются в СВОБОДНОМ слоте площадки сбора (шаг больше диаметра
##      толпы), сразу засыпают (F_DORMANT: ни тика, ни расталкивания);
##      потолки HORDE_CAP (вся фракция) и HORDE_FIELD_CAP (волны);
##   3) ВОЛНА (_launch / _wave_tick): набранная волна просыпается и уходит
##      по СЦЕНАРИЮ (разведка, рудник игрока / красного, база игрока /
##      красного, патруль и штурм брода) с ТАКТИКОЙ (в лоб, фланг, тыл,
##      ложный отход и повторный удар). Приказ отряду — ОДИН на этап, а не
##      раз в 8 с; переприказ только отряду, который стоит без дела или
##      застрял (25 с без продвижения, не больше трёх раз). Кончилась волна
##      — выжившие возвращаются на площадку сбора и засыпают, вливаясь в
##      следующую волну (покупать их заново не нужно);
##   4) ОХРАНА РУДНИКОВ (_guards_tick): стационарная, спит; будит удар по
##      руднику или чужой ближе GUARD_WAKE_R; отбилась — домой одним приказом
##      и снова спать;
##   5) ТРЕВОГА ЛАГЕРЯ (_camp_tick): чужой у хижин — будится площадка сбора.
## Последняя хижина снесена — производство встаёт навсегда (орда разбита).
##
## Все приказы идут ОЧЕРЕДЬЮ с бюджетом ORDER_BUDGET бойцов на кадр
## (_drain_orders): раздача пятисот приказов одним кадром давала пики 30-60 мс.
## Числа — scripts/spawn_config.gd (блок «НОВАЯ ОРДА»).

const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Spawn  := preload("res://scripts/spawn_config.gd")
const _Diff   := preload("res://scripts/game_difficulty_config.gd")
const _OptGA  := preload("res://scripts/perf_config.gd")
const _UCfgA  := preload("res://scripts/unit_stats_config.gd")

const THINK_SEC := 1.0
## ТЗ 21.11.2026 (ручка horde_calm, разгрузка CPU): такт вожака, снимок поля,
## пересмотр плана штаба и повтор того же приказа отряду — реже в CALM_K раз
const CALM_K := 2.5
## Бойцов, получающих приказ за кадр (очередь _drain_orders)
const ORDER_BUDGET := 40
## Отряд «застрял на марше»: центр сдвинулся меньше STUCK_M за STUCK_SEC
const STUCK_SEC := 25.0
const STUCK_M := 3.0
const STUCK_REISSUE_MAX := 3
## Отряд дошёл до своей точки этапа
const ARRIVE_M := 12.0
## Радиус поиска чужого отряда у цели волны
const ENGAGE_R := 45.0
## Поводок охраны: дальше от рудника — домой, даже если враг рядом
const GUARD_LEASH := 45.0

const PHASE_PEACE := "peace"
const PHASE_WAR := "war"
const PHASE_DEFEATED := "defeated"

const ROLE_GUARD := "mine_guard"
const ROLE_MUSTER := "muster"
const ROLE_WAVE := "wave"

var main: Node3D = null
var village: Vector3 = Vector3.ZERO
var chief: Node = null
var phase: String = PHASE_PEACE
var clock: float = 0.0
## Отражение для телеметрии и стендов: [{id, type, role}] — логика его не читает
var squads: Array = []

## sid → {mine, post, st ("sleep" / "fight" / "home"), calm, t}
var guards: Dictionary = {}
## Рудник → время последнего удара по нему (сигнал Mine.attacked)
var _mine_hit: Dictionary = {}
## Рудник → сторона последнего удара (перемирие: провокация — только игрока)
var _mine_hit_by: Dictionary = {}
## Слот площадки сбора → sid; и обратно
var muster: Dictionary = {}
var _muster_slot: Dictionary = {}
## Отряды площадки, разбуженные тревогой лагеря
var _camp_awake: bool = false
var _camp_calm: float = 0.0
## План следующей волны: {tpl, comp: [род…], have: [sid…], t0}
var _plan: Dictionary = {}
var _pattern_i: int = 0
var _last_spawn: float = -1.0e9
## Волны в поле
var waves: Array = []
var _wave_seq: int = 0
## Очередь приказов
var _oq: Array = []
var _t: float = 0.0
var _rng := RandomNumberGenerator.new()

## ── СЧЁТЧИКИ (стенды, телеметрия, зонд длинной партии) ─────────────────────
var waves_launched: int = 0
var waves_returned: int = 0
var squads_bought: int = 0
var food_spent: float = 0.0
var income_min: float = 0.0
var upkeep_min: float = 0.0
var field_units: int = 0
var orders_issued: int = 0
var stuck_reissues: int = 0
var guard_wakes: int = 0
var scenario_counts: Dictionary = {}
var tactic_counts: Dictionary = {}
var last_action: String = ""
## Совместимость с зондом qa_ai_loop/Smoke (поля прежнего вожака)
var raids_launched: int = 0
var raid_retreats: int = 0
var scout_sorties: int = 0
var scout_harasses: int = 0
var known_bases: Array = []
## ПЕРВЫЙ КОНТАКТ (горн орды, qa_audio18): орда увидела войска игрока или
## игрок открыл туман над лагерем, рудником или отрядом орды — один раз за
## партию. Горн трубит и на выходе каждой волны (horn_blows — стендам)
var first_contact: bool = false
var horn_blows: int = 0
## Разбитые отряды на лечении в лагере (ТЗ 14.11.2026, п. 2, scripts/goblin/HordeMend.gd):
## sid → запись; хижина (instance_id) → sid, которого она лечит сейчас
const _HordeMend := preload("res://scripts/goblin/HordeMend.gd")
var _mend: Dictionary = {}
var _mend_hut: Dictionary = {}
var mend_started: int = 0
var mend_done: int = 0
var mend_waits: int = 0
var mend_refilled: int = 0
var mend_healed_hp: int = 0

# ═════════════════════════════════════════════════════════════════════════════
# ПОДКЛЮЧЕНИЕ
# ═════════════════════════════════════════════════════════════════════════════
func setup(main_node: Node3D, center: Vector3, chief_hut: Node = null) -> void:
	main = main_node
	village = center
	chief = chief_hut
	# Свой генератор: общий сеяный поток партии не сдвигается (ловушка
	# «новый потребитель randi() сдвигает лотереи»), а партия с тем же зерном
	# выбирает те же сценарии
	var ws: Variant = main.get("world_seed") if main != null else null
	_rng.seed = int(ws) if ws != null else 1

## Прежний вожак держал гарнизон деревни и спящий резерв — их больше нет
func register_garrison(_sid: int) -> void:
	pass

func attach_reserve(_r: Node) -> void:
	pass

## Отряд охраны рудника: пост — где стоит сейчас (или заданная точка); сразу
## засыпает. Рудник по умолчанию — рудник лагеря
func register_mine_guard(sid: int, mine: Node = null, post: Vector3 = Vector3.INF) -> void:
	var m: Node = mine
	if m == null:
		m = GameManager.goblin_mine
	var p: Vector3 = post
	if p.x == INF:
		var c: Vector2 = GameManager.squad_centre_xz(sid)
		p = Vector3(c.x, 0.0, c.y) if c.x != INF else village
	guards[sid] = {"mine": m, "post": p, "st": "sleep", "calm": 0.0, "t": clock}
	if m != null and is_instance_valid(m):
		attach_mine(m)
	_sleep_squad(sid)

## Удар по руднику будит его охрану (сигнал Mine.attacked)
func attach_mine(m: Node) -> void:
	if m == null or not is_instance_valid(m) or not m.has_signal("attacked"):
		return
	var cb := Callable(self, "_on_mine_attacked").bind(m)
	if not m.is_connected("attacked", cb):
		m.connect("attacked", cb)

func _on_mine_attacked(_by_faction, _at, m: Node) -> void:
	_mine_hit[m] = clock
	_mine_hit_by[m] = int(_by_faction) if _by_faction != null else -1

## Отряд на особой роли (охрана, площадка сбора): командир конницы его не
## берёт — спящих и стоящих на посту нельзя уводить в набег
func is_special_squad(sid: int) -> bool:
	if guards.has(sid) or _muster_slot.has(sid) or _mend.has(sid):
		return true
	# Отряды штурма по часам ведёт свой маршрут (GoblinFortressAssaultEvent)
	var ev = main.get("assault_event") if main != null else null
	return ev != null and is_instance_valid(ev) and bool(ev.call("owns", sid))

## Сводка для телеметрии (TelemetryLogger.goblin_gate)
func assault_gate() -> Dictionary:
	return {"food": int(ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD)),
		"income": snappedf(income_min, 0.1), "upkeep": snappedf(upkeep_min, 0.1),
		"plan": String(_plan.get("tpl", "")), "have": (_plan.get("have", []) as Array).size(),
		"need": (_plan.get("comp", []) as Array).size(), "ready": _ready_q.size(), "waves": waves.size(),
		"field": field_units, "guards": guards.size(), "launched": waves_launched}

# ═════════════════════════════════════════════════════════════════════════════
# ТАКТ
# ═════════════════════════════════════════════════════════════════════════════
## Шаг игровых часов (scripts/GameClockStep.gd, аудит 22.10.2026): часы и
## таймеры этого узла идут от Unit.game_ms(), а не от delta отрисовки —
## при просадке FPS мир замедляется, и сроки этого узла вместе с ним
var _gclk = preload("res://scripts/GameClockStep.gd").new()
## Кузница гоблинов (ТЗ 28.10.2026): дерево/золото лагеря, закладка, исследования —
## scripts/economy/goblin_forge/GoblinForgeAI.gd; ручка perf_config.goblin_forge
var _gforge = preload("res://scripts/economy/goblin_forge/GoblinForgeAI.gd").new()

## Замер подсистемы (perf_config.sys_meter, зонд qa_log_1103): одна проверка bool
func _process(delta: float) -> void:
	if not _SysM.sys_meter:
		_process_sysm(delta)
		return
	var _t0: int = Time.get_ticks_usec()
	_process_sysm(delta)
	_SysM.sys_add("goblin_ai", Time.get_ticks_usec() - _t0)

func _process_sysm(delta: float) -> void:
	delta = _gclk.step()   # игровое время вместо delta отрисовки (GameClockStep)
	if main == null:
		return
	_drain_dormant()
	_drain_orders()
	_t += delta
	if _t < (THINK_SEC * CALM_K if _OptGA.horde_calm else THINK_SEC):
		return
	var dt: float = _t
	_t = 0.0
	clock += dt
	if _SysM.sys_meter:
		_think_metered(dt)
		return
	_prune()
	if not _reserve_done:
		_spawn_start_reserve(1 if _OptGA.horde_reserve_slice else -1)
	_economy_tick(dt)
	_gforge.tick(self, dt)
	_production_tick()
	_guards_tick(dt)
	_camp_tick(dt)
	_waves_tick(dt)
	if _OptGA.horde_mend:
		_HordeMend.tick(self, dt)
	_maybe_launch()
	_check_first_contact()
	_attack_horn_tick()
	_reflect()

## Тот же такт вожака по веткам (только при sys_meter — атрибуция пиков кадра)
func _think_metered(dt: float) -> void:
	var t: int = Time.get_ticks_usec()
	_prune()
	if not _reserve_done:
		_spawn_start_reserve(1 if _OptGA.horde_reserve_slice else -1)
	t = _sm_lap("go_prune", t)
	_economy_tick(dt)
	_gforge.tick(self, dt)
	t = _sm_lap("go_economy", t)
	_production_tick()
	t = _sm_lap("go_production", t)
	_guards_tick(dt)
	t = _sm_lap("go_guards", t)
	_camp_tick(dt)
	t = _sm_lap("go_camp", t)
	_waves_tick(dt)
	if _OptGA.horde_mend:
		_HordeMend.tick(self, dt)
	t = _sm_lap("go_waves", t)
	_maybe_launch()
	t = _sm_lap("go_launch", t)
	_check_first_contact()
	_attack_horn_tick()
	_reflect()
	_sm_lap("go_reflect", t)

func _sm_lap(b: String, t0: int) -> int:
	var t1: int = Time.get_ticks_usec()
	_SysM.sys_add(b, t1 - t0)
	return t1

## ── СТАРТОВЫЙ РЕЗЕРВ (spawn_config.START_RESERVE) ─────────────────────────
## Один раз, на первом такте вожака (лагерь и охрана уже стоят): по отряду в
## свободный слот площадки, разметка толпой, сразу сон — как купленный, но
## даром. Первые планы волн забирают их через «вернувшихся с прошлой волны»
var _reserve_done: bool = false
var reserve_spawned: int = 0
var _last_launch_clock: float = -1.0

## limit — сколько отрядов родить за вызов (−1 — весь остаток). Такт вожака
## зовёт по одному (ручка horde_reserve_slice): десять отрядов первым тактом
## давали кадр 61 мс на третьей секунде партии (сторож .exe 22.11.2026, go_prune)
var _reserve_i: int = 0

func _spawn_start_reserve(limit: int = -1) -> void:
	_reserve_done = true
	if main == null or phase == PHASE_DEFEATED:
		return
	var made := 0
	while _reserve_i < (_Spawn.START_RESERVE as Array).size():
		if limit >= 0 and made >= limit:
			_reserve_done = false      # остаток — в следующих тактах
			break
		var want: String = String(_Spawn.START_RESERVE[_reserve_i])
		_reserve_i += 1
		var n: int = int(_GobCfg.SQUAD_SIZE.get(want, 50))
		if field_units + n > _Spawn.field_cap(clock) or horde_alive() + n > _Spawn.horde_cap(clock):
			break
		var slot: int = _free_slot()
		if slot < 0:
			break
		var base: Vector3 = _slot_pos(slot)
		if main.has_method("_clear_trees"):
			main.call("_clear_trees", base, 9.0)
		# ── ОЧЕРЕДЬЮ ПО КАДРАМ (живая партия 10.11.2026, ручка reissue_guard):
		# десять отрядов (≈450 бойцов) одним кадром — 450-480 мс стены на первом
		# такте вожака. Опоздавшие приходят через очередь Main._horde_q и
		# перенимают спячку у старшего (_horde_late_join: ref.dormant)
		var sid: int = int(main.call("spawn_goblin_squad", want, n, base, _OptGA.reissue_guard, 0, false))
		if sid <= 0:
			continue
		field_units += n
		muster[slot] = sid
		_muster_slot[sid] = slot
		_set_horde_formation(sid, base, n, Vector3.FORWARD)
		_sleep_squad(sid)
		reserve_spawned += 1
		made += 1
	last_action = "стартовый резерв: %d отрядов" % reserve_spawned

## ── ГОРН НА СТАРТ АТАКИ (ТЗ 24.11.2026, п. 5; ручка horde_attack_horn) ──────
## Раз в такт вожака (THINK_SEC): отряд орды, вступивший в бой (squad_in_combat)
## после ATTACK_HORN_PAUSE_SEC без боя, — новый старт атаки, горн. Окно горна на
## всю орду держит AudioManager (VOICE_LIMITS.horde_horn.gap). horn_blows не
## трогается — его считают стенды первого контакта и волн
const ATTACK_HORN_PAUSE_SEC := 20.0
var _combat_seen: Dictionary = {}     # sid → clock последнего такта в бою
var attack_starts: int = 0            # стендам: стартов атаки отрядов
func _attack_horn_tick() -> void:
	if not _OptGA.horde_attack_horn:
		return
	var started: int = 0
	var in_combat: int = 0
	var any_before: float = _horn_any_combat
	for key in GameManager.squads:
		var sid: int = int(key)
		var sq: Dictionary = GameManager.squads[key]
		var fv: Variant = sq.get("faction")
		if fv == null or int(fv) != Constants.FACTION_GOBLIN:
			continue
		if not GameManager.squad_in_combat(sid):
			continue
		in_combat += 1
		var last: Variant = _combat_seen.get(sid)
		if last == null or clock - float(last) > ATTACK_HORN_PAUSE_SEC:
			started += 1
		_combat_seen[sid] = clock
	# Распущенные отряды — из памяти (раз в такт, словарь мал)
	if _combat_seen.size() > 0 and int(clock) % 30 == 0:
		for s in _combat_seen.keys():
			if not GameManager.squads.has(s):
				_combat_seen.erase(s)
	if started > 0:
		attack_starts += started
		if _OptGA.horn_sparse:
			_horn_note(started, any_before, "вступило в бой")
		else:
			AudioManager.play_attack_horn("отрядов орды вступило в бой: %d" % started)
	if in_combat > 0:
		_horn_any_combat = clock

## ── ГОРН ТОЧЕЧНО (ТЗ 25.11.2026, вечер, п. 7; ручка horn_sparse) ────────────
## Партия 25.11: 151 горн на атаку, 140 из них — «вступил в бой 1 отряд», раз
## в 10 с весь замес («бесконечный гул»). Теперь горн на атаку — только:
##   • крупная группа: ≥ HORN_GROUP_MIN отрядов вступили в бой / получили [A]
##     за HORN_GROUP_WINDOW_SEC;
##   • снова нашли противника после передышки: ни один отряд орды не дрался
##     HORN_LULL_SEC;
## и не чаще HORN_MIN_GAP_SEC. Волна, первый контакт и Свинобосс — свои вызовы
const HORN_GROUP_MIN := 5
const HORN_GROUP_WINDOW_SEC := 8.0
const HORN_LULL_SEC := 60.0
const HORN_MIN_GAP_SEC := 45.0
var _horn_any_combat: float = -1000.0
var _horn_acc: int = 0
var _horn_acc_from: float = -1000.0
var _horn_last: float = -1000.0
var horn_skipped: int = 0            # стендам: стартов атаки без горна
func _horn_note(n: int, any_before: float, what: String) -> void:
	if clock - _horn_acc_from > HORN_GROUP_WINDOW_SEC:
		_horn_acc = 0
		_horn_acc_from = clock
	_horn_acc += n
	var why: String = ""
	if _horn_acc >= HORN_GROUP_MIN:
		why = "крупная группа (%s): %d отрядов за %.0f с" % [what, _horn_acc, clock - _horn_acc_from]
	elif clock - any_before >= HORN_LULL_SEC:
		why = "снова бой после передышки %.0f с" % minf(clock - any_before, 9999.0)
	if why == "" or clock - _horn_last < HORN_MIN_GAP_SEC:
		horn_skipped += 1
		return
	_horn_acc = 0
	_horn_acc_from = clock
	if AudioManager.play_attack_horn(why):
		_horn_last = clock

func _blow_horn(why: String) -> void:
	horn_blows += 1
	last_action = why
	if AudioManager.has_method("play_horn"):
		AudioManager.play_horn()

## Точки, по которым судится первый контакт: лагерь, рудник лагеря, центры
## отрядов охраны, площадки и волн. Свет тумана игрока над точкой или боец
## игрока в обзоре гоблина — горн, один раз за партию
func _check_first_contact() -> void:
	if first_contact:
		return
	var fog = GameManager.fog
	var lit_ok: bool = fog != null and is_instance_valid(fog) and bool(fog.enabled)
	var sight: float = _UCfgA.vision_radius(float(_UCfgA.STATS["goblin_spearman"]["attack_range"]))
	var pts: Array = [village]
	if GameManager.goblin_mine != null and is_instance_valid(GameManager.goblin_mine):
		pts.append((GameManager.goblin_mine as Node3D).global_position)
	for sid in guards:
		pts.append(_centre(int(sid)))
	for sid2 in _muster_slot:
		pts.append(_centre(int(sid2)))
	for w in waves:
		for sid3 in (w["sids"] as Array):
			pts.append(_centre(int(sid3)))
	for p in pts:
		var c: Vector3 = p
		if c.x == INF:
			continue
		if lit_ok and fog.is_lit(c.x, c.z):
			first_contact = true
			_blow_horn("первый контакт: орду увидели")
			return
		if GameManager.army.nearest_of_side(c.x, c.z, Constants.FACTION_PLAYER, sight) != null:
			first_contact = true
			_blow_horn("первый контакт: орда увидела игрока")
			return

func _peace_sec() -> float:
	if not GameManager.truce_enabled() or GameManager.goblin_war_declared:
		return 0.0
	# ── МИРНАЯ ФАЗА НЕ КОРОЧЕ ПЕРЕМИРИЯ (ТЗ 16.12.2026, п. 3) ────────────────
	# На «Сложной» множитель сложности сжимал мир орды до 586 с при перемирии
	# 900 с: первая волна выходила на рудник игрока под таймером перемирия,
	# и бой у брода шёл «под миром». Пока перемирие включено и война не
	# объявлена, орда не выходит раньше его конца
	if _OptGA.truce_peace_floor:
		return maxf(_Diff.goblin_peace_sec(), _GobCfgGA_truce())
	return _Diff.goblin_peace_sec()

func _GobCfgGA_truce() -> float:
	return float(preload("res://scripts/goblin/goblin_config.gd").TRUCE_SEC)

## Живые бойцы отряда (состав читается напрямую: squad_members — не читатель)
func _alive(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _alive_n(sid: int) -> int:
	var n := 0
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
	return n

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if c.x != INF:
		return Vector3(c.x, 0.0, c.y)
	# Кэш центров пишет тик отрядов: отряда, рождённого или восстановленного
	# из слепка в этом кадре, в нём ещё нет. Без этой ветки adopt_after_load
	# видел у ВСЕХ отрядов центр INF — охрана рудников не восстанавливалась,
	# и вся орда шла на площадку сбора с признаком отхода (_home_retreat)
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return Vector3.INF
	var mem: Variant = (raw as Dictionary).get("members")
	if mem == null:
		return Vector3.INF
	var live: Array = []
	for m in mem:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			live.append(m)
	return GameManager._centroid_of(live) if not live.is_empty() else Vector3.INF

func _type(sid: int) -> String:
	return GameManager.squad_type(sid)

## Выбитые отряды снимаются отовсюду
func _prune() -> void:
	for sid in guards.keys():
		if _alive_n(int(sid)) == 0:
			guards.erase(sid)
	for sid in _muster_slot.keys():
		if _alive_n(int(sid)) == 0:
			muster.erase(_muster_slot[sid])
			_muster_slot.erase(sid)
	for pl in ([_plan] + _ready_q):
		if (pl as Dictionary).is_empty():
			continue
		var keep: Array = []
		for sid in ((pl as Dictionary)["have"] as Array):
			if _alive_n(int(sid)) > 0:
				keep.append(sid)
		(pl as Dictionary)["have"] = keep

func _reflect() -> void:
	squads.clear()
	field_units = 0
	for sid in guards:
		squads.append({"id": int(sid), "type": _type(int(sid)), "role": ROLE_GUARD})
	for sid in _muster_slot:
		squads.append({"id": int(sid), "type": _type(int(sid)), "role": ROLE_MUSTER})
		field_units += _alive_n(int(sid))
	for w in waves:
		for sid in (w["sids"] as Array):
			if _muster_slot.has(sid):
				continue
			squads.append({"id": int(sid), "type": _type(int(sid)), "role": ROLE_WAVE})
			field_units += _alive_n(int(sid))
	for sid in _mend:
		field_units += _alive_n(int(sid))

# ═════════════════════════════════════════════════════════════════════════════
# ЭКОНОМИКА ЕДЫ
# ═════════════════════════════════════════════════════════════════════════════
func _huts_alive() -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
		if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		var bid: String = String((b as Building).building_id)
		if bid == "goblin_hut" or bid == "goblin_chief_hut":
			out.append(b)
	return out

func chief_alive() -> bool:
	if chief == null or not is_instance_valid(chief):
		# Загрузка партии сносит и ставит постройки заново: хата — та, что
		# стоит в лагере сейчас (поиск только при потере ссылки)
		chief = null
		for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
			if is_instance_valid(b) and b is Building and String((b as Building).building_id) == "goblin_chief_hut":
				chief = b
				break
	return chief != null and is_instance_valid(chief) and not (chief as Building).is_dead()

## Спячка одного бойца (прежний помощник вожака; стенд тумана qa_fog D7 зовёт
## его напрямую): тело — Unit.set_dormant, визуальный тик не гасится
func _set_dormant(u: Unit, on: bool) -> void:
	if u != null and is_instance_valid(u):
		u.set_dormant(on)

## ── ПОСЛЕ ЗАГРУЗКИ ПАРТИИ (SaveLoadManager.apply) ─────────────────────────
## Отряды орды восстанавливаются из слепка заново и с новыми номерами, а
## вожак о них не знает: отряд у рудника (ближе GUARD_LEASH) становится его
## охраной (пост — где стоит), прочие — площадкой сбора (идут в слот и спят).
## Гноллы, тролли и туши пней — дикие, их не трогаем
func adopt_after_load() -> void:
	# Резерв уже лежит в сохранённых отрядах — второй раз его не рожать
	_reserve_done = true
	guards.clear()
	muster.clear()
	_muster_slot.clear()
	_homing.clear()
	_mend.clear()
	_mend_hut.clear()
	waves.clear()
	_ready_q.clear()
	_plan = {}
	var mines: Array = []
	for grp in ["neutral_buildings", "enemy_buildings", "goblin_buildings", "player_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			if b is Mine and is_instance_valid(b) and not mines.has(b):
				mines.append(b)
	for sid in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != Constants.FACTION_GOBLIN:
			continue
		var t: String = String(sq.get("type", ""))
		if t != "goblin_spearman" and t != "goblin_rider" and t != "big_goblin" and t != "pig_boss":
			continue
		if _alive_n(int(sid)) == 0:
			continue
		var c: Vector3 = _centre(int(sid))
		var near: Node = null
		var bd: float = GUARD_LEASH
		for m in mines:
			var d: float = Vector2(c.x - (m as Node3D).global_position.x, c.z - (m as Node3D).global_position.z).length()
			if d < bd:
				bd = d
				near = m
		if near != null:
			register_mine_guard(int(sid), near, c)
		else:
			_to_muster(int(sid))


func _economy_tick(dt: float) -> void:
	if phase == PHASE_DEFEATED:
		return
	var huts: Array = _huts_alive()
	if huts.is_empty():
		_defeat()
		return
	var small := 0
	for h in huts:
		if String((h as Building).building_id) == "goblin_hut":
			small += 1
	var ramp: float = minf(1.0 + _Spawn.FOOD_RAMP_PER_HOUR * clock / 3600.0, _Spawn.FOOD_RAMP_MAX)
	var diff_k: float = _Diff.goblin_hut_food_per_min() / maxf(_GobCfg.HUT_FOOD_PER_MIN, 0.001)
	income_min = (float(small) * _Spawn.HUT_FOOD_MIN \
		+ (_Spawn.CHIEF_FOOD_MIN if chief_alive() else 0.0)) * ramp * diff_k
	# Поздняя орда (ТЗ 23.10.2026, второе письмо, п. 4): после 30-й минуты
	# доход × LATE_FOOD_MULT — больше покупок, крупнее волны
	if _Spawn.late_surge(clock):
		income_min *= _Spawn.LATE_FOOD_MULT
	if _Spawn.coop():
		income_min *= _Spawn.COOP_FOOD_MULT
	upkeep_min = float(field_units) * _Spawn.FOOD_UPKEEP_PER_UNIT_MIN
	var f: float = ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD)
	f = clampf(f + (income_min - upkeep_min) / 60.0 * dt, 0.0, _Spawn.food_bank_max())
	ResourceManager.set_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD, f)

## ПОСЛЕДНЯЯ ХИЖИНА СНЕСЕНА — орда разбита: производство встаёт навсегда.
## Живые отряды доживают своё (охрана спит, волны дерутся)
func _defeat() -> void:
	phase = PHASE_DEFEATED
	_plan = {}
	_ready_q.clear()
	last_action = "лагерь уничтожен — производство остановлено"
	var hud = main.get("hud") if main != null else null
	# ТЗ 31.10.2026: плашки нет — конец партии говорит окно победы
	if _OptGA.horde_defeat_notice and hud != null and is_instance_valid(hud) and hud.has_method("show_notice"):
		hud.show_notice("Лагерь орды уничтожен — новых волн не будет")

# ═════════════════════════════════════════════════════════════════════════════
# ПРОИЗВОДСТВО: ПЛАН ВОЛНЫ → ПОКУПКА ПО ОТРЯДУ → СЛОТ ПЛОЩАДКИ СБОРА
# ═════════════════════════════════════════════════════════════════════════════
func horde_alive() -> int:
	if main != null and main.has_method("horde_alive"):
		return int(main.call("horde_alive"))
	return 0

func _new_plan() -> void:
	var pat: Array = _Spawn.WAVE_PATTERN
	var tpl: String = String(pat[_pattern_i % pat.size()])
	_pattern_i += 1
	var comp: Array = (_Spawn.WAVE_TEMPLATES[tpl] as Array).duplicate()
	# После часа планы крупнее (ТЗ 27.10.2026, второе письмо, п. 1): шаблон
	# дополняется своими же родами по кругу до HOUR_PLAN_MULT размера
	if _Spawn.hour_surge(clock) and tpl != "scout":
		var want: int = int(ceil(float(comp.size()) * _Spawn.HOUR_PLAN_MULT))
		var k0: int = comp.size()
		var i0 := 0
		while comp.size() < want:
			comp.append(comp[i0 % k0])
			i0 += 1
	# ── СВИНОБОСС (ТЗ 28.10.2026): один живой на карту, после BOSS_FROM_SEC ──
	# План становится «волной полководца» (spawn_config.WAVE_TEMPLATES["boss"]):
	# босс последним в составе, чтобы не держать покупку остальных отрядов
	if _OptGA.pig_boss and tpl != "scout" and clock >= _GobCfg.BOSS_FROM_SEC \
			and GameManager.pig_boss_may_spawn():
		tpl = "boss"
		comp = (_Spawn.WAVE_TEMPLATES["boss"] as Array).duplicate()
	elif tpl != "scout":
		comp = _waves_scale(comp)
	_plan = {"tpl": tpl, "comp": comp, "have": [], "t0": clock}

## ── ОБЪЁМ ВОЛНЫ ПО СЛОЖНОСТИ ВОЛН (ТЗ 09.12.2026, п. 10) ────────────────────
## Число отрядов плана × множитель; дробь копится между планами (0.7 от двух
## отрядов — не всегда один: каждый третий план выходит полным), не меньше 1
var _waves_carry: float = 0.0
var waves_scaled: int = 0
func _waves_scale(comp: Array) -> Array:
	var k: float = _Diff.wave_size_mult(clock) * _Spawn.coop_k(clock, 1)
	if is_equal_approx(k, 1.0) or comp.is_empty():
		return comp
	var exact: float = float(comp.size()) * k + _waves_carry
	var want: int = maxi(1, int(floor(exact)))
	_waves_carry = clampf(exact - float(want), -1.0, 1.0)
	var out: Array = []
	var k0: int = comp.size()
	for i in range(want):
		out.append(comp[i % k0])
	if out.size() != comp.size():
		waves_scaled += 1
	return out

## Какого рода не хватает плану (первый неукомплектованный)
func _plan_missing() -> String:
	var need: Dictionary = {}
	for t in (_plan["comp"] as Array):
		need[String(t)] = int(need.get(String(t), 0)) + 1
	for sid in (_plan["have"] as Array):
		var t2: String = _type(int(sid))
		need[t2] = int(need.get(t2, 0)) - 1
	for t3 in (_plan["comp"] as Array):
		if int(need.get(String(t3), 0)) > 0:
			return String(t3)
	return ""

## ── РАНГ ВОЛН ПО ЧАСАМ (ТЗ 03.12.2026, ручки horde_wave_vet / horde_gold_use) ──
## Ранг отряда — ступень WAVE_VET_STEPS по часам вожака; buy — новобранцы могут
## докупить +1 ранг золотом (GoblinForgeAI.buy_rank, n — голов в отряде). Ранг
## только растёт (GameManager.raise_squad_rank), потолок WAVE_VET_MAX
var wave_ranked: int = 0
func wave_rank(sid: int, n: int, buy: bool) -> void:
	if not _OptGA.horde_wave_vet or sid <= 0 or not GameManager.squads.has(sid):
		return
	var lvl: int = _GobCfg.wave_vet_floor(clock) + _Diff.wave_vet_bonus(clock) \
		+ (1 if _Spawn.coop() and clock >= _Spawn.COOP_VET_SEC else 0)
	if buy:
		lvl = _gforge.buy_rank(self, lvl, n)
	if lvl > 0 and GameManager.raise_squad_rank(sid, lvl):
		wave_ranked += 1

func _in_ready(sid: int) -> bool:
	for rp in _ready_q:
		if ((rp as Dictionary)["have"] as Array).has(sid):
			return true
	return false

func _free_slot() -> int:
	for i in range((_Spawn.MUSTER_SLOTS as Array).size()):
		if not muster.has(i):
			return i
	return -1

func _slot_pos(i: int) -> Vector3:
	var o: Vector2 = _Spawn.MUSTER_SLOTS[i]
	return GameManager.land_target(Vector3(village.x + o.x, 0.0, village.z + o.y))

func _production_tick() -> void:
	if phase == PHASE_DEFEATED:
		return
	if _plan.is_empty():
		_new_plan()
	var want: String = _plan_missing()
	if want == "":
		return
	# Сначала — вернувшиеся с прошлой волны (стоят на площадке, уже оплачены)
	for sid in _muster_slot.keys():
		if (_plan["have"] as Array).has(sid) or _type(int(sid)) != want or _in_ready(int(sid)):
			continue
		(_plan["have"] as Array).append(sid)
		# Вернувшийся держит свой ранг, но не ниже ранга волн по часам (horde_wave_vet)
		wave_rank(int(sid), 0, false)
		return
	if clock - _last_spawn < _Spawn.SQUAD_SPAWN_GAP_SEC:
		return
	var price: float = float((_Spawn.SQUAD_PRICE as Dictionary).get(want, 300.0))
	if ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD) < price:
		return
	var n: int = int(_GobCfg.SQUAD_SIZE.get(want, 50))
	if field_units + n > _Spawn.field_cap(clock) or horde_alive() + n > _Spawn.horde_cap(clock):
		last_action = "потолок орды: %s ждёт" % want
		return
	var slot: int = _free_slot()
	if slot < 0:
		return
	var base: Vector3 = _slot_pos(slot)
	# Отряд свинобосса рождает своя точка спавна (босс + свита-ветераны)
	var sid: int = int(main.call("spawn_boss_squad", base)) if want == "pig_boss" \
		else int(main.call("spawn_goblin_squad", want, n, base, true))
	if sid <= 0:
		return
	ResourceManager.set_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD,
		ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD) - price)
	food_spent += price
	squads_bought += 1
	# Ранг волны по часам (+1 за золото); свита босса уже ветераны
	if want != "pig_boss":
		wave_rank(sid, n, true)
	_last_spawn = clock
	field_units += n
	muster[slot] = sid
	_muster_slot[sid] = slot
	(_plan["have"] as Array).append(sid)
	# Разметка — толпа на слоте: смыкание собирает отряд там же, где он стоит
	_set_horde_formation(sid, base, n, Vector3.FORWARD)
	# Спать сразу: опоздавшие (растяжка спавна) перенимают спячку у старшего
	_sleep_squad(sid)
	last_action = "куплен %s (слот %d)" % [want, slot]

# ═════════════════════════════════════════════════════════════════════════════
# ВЫПУСК ВОЛНЫ: СЦЕНАРИЙ, ЦЕЛЬ, ТАКТИКА
# ═════════════════════════════════════════════════════════════════════════════
## ── ГОТОВЫЕ ВОЛНЫ ЖДУТ ВЫХОДА ОЧЕРЕДЬЮ ────────────────────────────────────
## Набранная волна, которой выходить рано (перемирие) или некуда (в поле уже
## WAVES_MAX_ACTIVE), встаёт в очередь _ready_q, а производство берётся за
## следующий план — иначе копилка упиралась в потолок, пока волна ждала
var _ready_q: Array = []

func _maybe_launch() -> void:
	if phase == PHASE_DEFEATED:
		return
	# Укомплектованный план — в очередь готовых, если на площадке есть место
	# под следующий (иначе он остаётся планом и просто ждёт)
	if not _plan.is_empty() and _plan_missing() == "" and _ready_q.size() < 3 \
			and _free_slots_n() >= 2:
		_ready_q.append(_plan)
		_plan = {}
	if clock < _peace_sec():
		return
	phase = PHASE_WAR
	if waves.size() >= _Spawn.waves_max():
		return
	# ── ТЕМП: ВОЛНА КАЖДЫЕ 7-10 МИНУТ (ТЗ 12.10.2026, второе письмо) ──────
	# Не чаще WAVE_GAP_MIN_SEC; дольше WAVE_GAP_MAX_SEC без выхода — план
	# уходит тем, что набрано (ветка «не набрал состав» ниже)
	var since: float = clock - _last_launch_clock if _last_launch_clock >= 0.0 else 1.0e9
	# После 30-й минуты паузы × LATE_GAP_MULT (ТЗ 23.10.2026, второе письмо)
	# После часа — ещё короче (spawn_config.late_gap_k, ТЗ 27.10.2026)
	var gap_k: float = _Spawn.late_gap_k(clock) * _Diff.wave_gap_mult(clock) * _Spawn.coop_k(clock, 2)
	if since < _Spawn.WAVE_GAP_MIN_SEC * gap_k:
		return
	var overdue: bool = since >= _Spawn.WAVE_GAP_MAX_SEC * gap_k and _last_launch_clock >= 0.0
	# ── ВОЛНА НЕ ВЫХОДИТ ПОВЕРХ ПРЕЖНЕЙ И ПОВЕРХ ШТУРМА (ТЗ 20.11.2026) ──────
	# Партия 19.11: каждая волна уходила ровно на минимальной паузе (189 с
	# после часа), пока прежняя ещё дралась, а сроки штурмов (60/75/90/105
	# мин) совпадали с выходом волны — на карте 2000-2850 гоблинов одной
	# массой и провалы FPS до 27. Теперь выход ждёт, пока в прежних волнах
	# живых больше PACE_BUSY_MEN и пока со срока штурма не прошло
	# PACE_ASSAULT_CLEAR_SEC, но не дольше WAVE_GAP_MAX_SEC × множитель
	if _OptGA.horde_pacing and not overdue and _pace_hold():
		return
	if not _ready_q.is_empty():
		# ── ОДИН ВЫХОД — ВСЁ НАБРАННОЕ (ТЗ 12.10.2026, второе письмо) ───────
		# Волны выходят раз в 7-10 минут, а не парами по готовности: за паузу
		# набирается два-три плана, и уходят они ОДНОЙ ощутимой волной, а не
		# цепочкой мелких набегов (зонд GobProbe: 12 волн по 2-3 отряда за 40
		# минут — «волны почти исчезли»). Состав плана в работе тоже идёт,
		# если он полон
		var rp: Dictionary = _ready_q.pop_front()
		var merged: Array = (rp["have"] as Array).duplicate()
		var tpl0: String = String(rp["tpl"])
		while not _ready_q.is_empty():
			var more: Dictionary = _ready_q.pop_front()
			merged.append_array(more["have"])
			tpl0 = String(more["tpl"]) if tpl0 == "scout" else tpl0
		if not _plan.is_empty() and _plan_missing() == "":
			merged.append_array(_plan["have"])
			_plan = {}
		if _Spawn.coop() and merged.size() >= _Spawn.COOP_SPLIT_FROM:
			_launch_split(tpl0, merged)
		else:
			_launch(tpl0, merged)
		return
	if _plan.is_empty():
		return
	var have: Array = _plan["have"]
	if have.is_empty():
		return
	var full: bool = _plan_missing() == ""
	if not full and not overdue and clock - float(_plan["t0"]) < _Spawn.WAVE_ASSEMBLE_MAX_SEC:
		return
	_launch(String(_plan["tpl"]), have.duplicate())
	_plan = {}

## Придержать выход волны (ручка horde_pacing): прежние волны ещё в силе или
## только что вышел штурм по часам. Счётчик pace_holds — стендам
var pace_holds: int = 0
var _pace_hold_logged: float = -1.0e9

func _pace_hold() -> bool:
	var why := ""
	var men := 0
	for w in waves:
		if String((w as Dictionary)["stage"]) == "home":
			continue
		for sid in ((w as Dictionary)["sids"] as Array):
			men += _alive_n(int(sid))
	if men > _Spawn.busy_men():
		why = "в прежних волнах живых %d" % men
	else:
		var ev = main.get("assault_event") if main != null else null
		if ev != null and is_instance_valid(ev):
			var fired: Array = ev.get("fired")
			for i in range(fired.size() - 1, -1, -1):
				var f: Dictionary = fired[i]
				if String(f.get("kind", "")) != "assault":
					continue
				if float(ev.get("clock")) - float(f.get("at", -1.0e9)) < _Spawn.PACE_ASSAULT_CLEAR_SEC:
					why = "идёт %s" % String(f.get("label", "штурм"))
				break
	if why == "":
		return false
	pace_holds += 1
	if clock - _pace_hold_logged > 60.0:
		_pace_hold_logged = clock
		last_action = "волна придержана: %s" % why
	return true

## ── КООП: УДАР ПО ОБЕИМ БАЗАМ РАЗОМ (ТЗ 22.12.2026, ручка coop_horde) ────────
## Красный в союзе с игроком выносил орду один: волны шли по очереди в одну
## точку. Теперь большая волна делится по родам поровну — половина на хозяйство
## игрока, половина на красного; каждая идёт своим сценарием
var _side_goal: int = -1
var coop_splits: int = 0

func _launch_split(tpl: String, sids: Array) -> void:
	var by: Array = sids.duplicate()
	by.sort_custom(func(a, b): return _type(int(a)) < _type(int(b)))
	var halves: Array = [[], []]
	for i in range(by.size()):
		(halves[i % 2] as Array).append(by[i])
	coop_splits += 1
	var first: int = coop_splits % 2
	for k in range(2):
		_side_goal = Constants.FACTION_PLAYER if (k + first) % 2 == 0 else Constants.FACTION_ENEMY
		_launch(tpl, halves[k])
	_side_goal = -1

func _free_slots_n() -> int:
	return (_Spawn.MUSTER_SLOTS as Array).size() - muster.size()

func _launch(tpl: String, sids: Array) -> void:
	var live: Array = []
	for s in sids:
		if _alive_n(int(s)) > 0:
			live.append(int(s))
	# Свободный полководец уходит с каждой волной (ТЗ 30.10.2026): прежде он
	# выходил только с волной своей покупки, а после возврата домой — никогда
	if _OptGA.boss_sortie and tpl != "scout" and not live.is_empty():
		var bsid: int = boss_free_sid()
		# Свой план покупки он ждёт (его снятие оставило бы план без рода
		# pig_boss, а второго босса не купить — производство встало бы)
		var in_plan: bool = not _plan.is_empty() and (_plan["have"] as Array).has(bsid)
		if bsid > 0 and not live.has(bsid) and not in_plan:
			for w0 in waves:
				((w0 as Dictionary)["sids"] as Array).erase(bsid)
			for rp0 in _ready_q:
				((rp0 as Dictionary)["have"] as Array).erase(bsid)
			live.append(bsid)
	if live.is_empty():
		return
	for sid in live:
		if _muster_slot.has(sid):
			muster.erase(_muster_slot[sid])
			_muster_slot.erase(sid)
		_homing.erase(sid)
		_wake_squad(sid)
	var sc: Dictionary = _pick_scenario(tpl, live)
	if sc.is_empty():
		# Целей нет вовсе — отряды обратно на площадку
		for sid2 in live:
			_to_muster(sid2)
		return
	_wave_seq += 1
	var has_cav := false
	for sid3 in live:
		if _type(sid3) == "goblin_rider" or _type(sid3) == "pig_boss":
			has_cav = true
	var tactic: String = "raid" if String(sc["name"]) == "scout" else _pick_tactic(has_cav)
	var w := {"id": _wave_seq, "tpl": tpl, "sids": live, "name": sc["name"],
		"pos": sc["pos"], "node": sc.get("node"), "tactic": tactic, "stage": "march",
		"t0": clock, "st_t": clock, "men0": 0, "feint_done": false, "calm": 0.0,
		"pts": {}, "roles": {}, "track": {}}
	var men0 := 0
	for sid4 in live:
		men0 += _alive_n(sid4)
	w["men0"] = men0
	waves.append(w)
	waves_launched += 1
	_last_launch_clock = clock
	raids_launched += 1
	if String(sc["name"]) == "scout":
		scout_sorties += 1
	scenario_counts[sc["name"]] = int(scenario_counts.get(sc["name"], 0)) + 1
	tactic_counts[tactic] = int(tactic_counts.get(tactic, 0)) + 1
	last_action = "волна %d (%s): %s, тактика %s, отрядов %d" % [_wave_seq, tpl, sc["name"], tactic, live.size()]
	_assign_points(w)
	# Марш привалами (WaveMarch): первый приказ — к привалу «выход с базы»
	if _OptGA.wave_stages and tactic != "raid":
		_WaveMarch.build_legs(self, w)
	var staged: bool = w.has("legs") and not (w["legs"] as Array).is_empty()
	for sid5 in live:
		if not staged:
			_order_move(sid5, (w["pts"] as Dictionary)[sid5]["stage"], false)
		(w["track"] as Dictionary)[sid5] = {"c": _centre(sid5), "t": clock, "n": 0}
	if staged:
		_WaveMarch.tick(self, w)
	_blow_horn("волна %d вышла" % _wave_seq)

## Сценарий волны: {name, pos, node}. Разведка — к базе игрока (ловить
## рабочих и одиночек); прочие — взвешенный жребий по обстановке
## ── СВОЯ КАРТА: ЦЕЛЬ ВОЛНЫ — ТОЛЬКО ДОСТИЖИМАЯ (ТЗ 08.12.2026, ручка
## horde_map_adapt) ── есть ли дорога от лагеря к точке по клеткам карты (вода,
## скалы, обрывы — CustomWorld.reachable). На карте-генераторе — всегда да
const _CMapGA := preload("res://scripts/map/CustomMap.gd")
const _CWorldGA := preload("res://scripts/map/CustomWorld.gd")
var map_unreachable_skips: int = 0     ## стендам: сколько целей отброшено

func _map_ok(p: Vector3) -> bool:
	if not _CMapGA.on or not _OptGA.horde_map_adapt:
		return true
	if p.is_finite() and _CWorldGA.reachable(main, p):
		return true
	map_unreachable_skips += 1
	return false

func _pick_scenario(tpl: String, sids: Array) -> Dictionary:
	var player_base: Node3D = _base_of(Constants.FACTION_PLAYER)
	var red_base: Node3D = _base_of(Constants.FACTION_ENEMY)
	if player_base != null and not _map_ok(player_base.global_position):
		player_base = null
	if red_base != null and not _map_ok(red_base.global_position):
		red_base = null
	if tpl == "scout":
		var tgt: Node3D = player_base if player_base != null else red_base
		if tgt == null:
			return {}
		return {"name": "scout", "pos": tgt.global_position, "node": null}
	if _OptGA.boss_sortie:
		var bsc: Dictionary = _boss_scenario(sids)
		if not bsc.is_empty():
			return bsc
	var cand: Array = []
	if main != null and main.has_method("ford_point"):
		var fp: Vector3 = main.call("ford_point")
		var foes: int = _foes_count(fp, 35.0)
		if not _map_ok(fp):
			pass
		elif foes >= _Spawn.FORD_TAKEN_FOES:
			cand.append({"name": "ford_assault", "pos": fp, "node": null, "w": 4.0})
		else:
			cand.append({"name": "ford_patrol", "pos": fp, "node": null, "w": 1.0})
	var pm: Node3D = _mine_of(Constants.FACTION_PLAYER)
	if pm != null and not _map_ok(pm.global_position):
		pm = null
	if pm != null:
		cand.append({"name": "player_mine", "pos": pm.global_position, "node": pm, "w": 2.5})
	var rm: Node3D = _mine_of(Constants.FACTION_ENEMY)
	if rm != null and not _map_ok(rm.global_position):
		rm = null
	if rm != null:
		cand.append({"name": "red_mine", "pos": rm.global_position, "node": rm, "w": 1.5})
	if player_base != null:
		cand.append({"name": "player_base", "pos": player_base.global_position, "node": player_base,
			"w": 1.5 + (1.0 if clock > 1500.0 else 0.0)})
	if red_base != null:
		cand.append({"name": "red_base", "pos": red_base.global_position, "node": red_base, "w": 1.0})
	# Половина раздвоенной волны идёт только на свою сторону: база или её рудник
	if _side_goal >= 0:
		var mine_side: Array = cand.filter(func(c0): return String(c0["name"]).begins_with("player_" if _side_goal == Constants.FACTION_PLAYER else "red_"))
		if not mine_side.is_empty():
			cand = mine_side
	if cand.is_empty():
		return {}
	var total := 0.0
	for c in cand:
		total += float(c["w"])
	var r: float = _rng.randf() * total
	for c2 in cand:
		r -= float(c2["w"])
		if r <= 0.0:
			return c2
	return cand[cand.size() - 1]

## ВОЛНА ПОЛКОВОДЦА БЬЁТ КЛЮЧЕВЫЕ НАПРАВЛЕНИЯ (ТЗ 30.10.2026): брод и золотой
## рудник по очереди; первым — то, где стоит больше чужих (вскрыть оборону),
## при равенстве — не то, куда ходили в прошлый раз. Пусто — волна без босса
## или ни брода, ни рудника на карте (жребий как прежде)
var _boss_goal_last: String = ""
var boss_goals: Dictionary = {}      ## стендам: имя сценария → сколько раз

func _boss_scenario(sids: Array) -> Dictionary:
	var has_boss := false
	for s in sids:
		if _type(int(s)) == "pig_boss":
			has_boss = true
	if not has_boss:
		return {}
	var opts: Array = []
	if main != null and main.has_method("ford_point"):
		var fp: Vector3 = main.call("ford_point")
		if fp.is_finite() and _map_ok(fp):
			opts.append({"name": "ford_assault", "pos": fp, "node": null, "foes": _foes_count(fp, 35.0)})
	var mine: Node3D = _mine_of(Constants.FACTION_PLAYER)
	if mine == null:
		mine = _mine_of(Constants.FACTION_ENEMY)
	if mine != null and not _map_ok(mine.global_position):
		mine = null
	if mine != null:
		var mp: Vector3 = mine.global_position
		opts.append({"name": "player_mine" if (mine as Building).faction == Constants.FACTION_PLAYER else "red_mine",
			"pos": mp, "node": mine, "foes": _foes_count(mp, 35.0)})
	if opts.is_empty():
		return {}
	var best: Dictionary = opts[0]
	for o in opts:
		var od: Dictionary = o
		var better: bool = int(od["foes"]) > int(best["foes"]) \
			or (int(od["foes"]) == int(best["foes"]) and String(best["name"]) == _boss_goal_last)
		if better:
			best = od
	_boss_goal_last = String(best["name"])
	boss_goals[_boss_goal_last] = int(boss_goals.get(_boss_goal_last, 0)) + 1
	return {"name": best["name"], "pos": best["pos"], "node": best["node"]}

func _pick_tactic(has_cav: bool) -> String:
	var opts: Array = [["front", 0.3], ["flank", 0.3], ["rear", 0.2], ["feint", 0.2]] if has_cav \
		else [["front", 0.5], ["feint", 0.3], ["flank", 0.2]]
	var r: float = _rng.randf()
	for o in opts:
		r -= float(o[1])
		if r <= 0.0:
			return String(o[0])
	return "front"

## Точки этапов каждому отряду: развёртывание за WAVE_STAGE_DIST до цели,
## отряды рядом поперёк подхода с шагом больше диаметра толпы; фланг/тыл —
## у конницы (или у последнего отряда пехоты, если конницы нет)
func _assign_points(w: Dictionary) -> void:
	var sids: Array = w["sids"]
	var t: Vector3 = w["pos"]
	var c := Vector3.ZERO
	var k := 0
	for sid in sids:
		var cc: Vector3 = _centre(int(sid))
		if cc.x != INF:
			c += cc
			k += 1
	c = c / float(maxi(k, 1)) if k > 0 else village
	var dir: Vector3 = t - c
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3.FORWARD
	var side := Vector3(-dir.z, 0.0, dir.x)
	w["dir"] = dir
	var tactic: String = w["tactic"]
	var flankers: Array = []
	if tactic == "flank" or tactic == "rear":
		for sid2 in sids:
			if _type(int(sid2)) == "goblin_rider":
				flankers.append(int(sid2))
		if flankers.is_empty() and sids.size() >= 2:
			flankers.append(int(sids[sids.size() - 1]))
	var front: Array = []
	for sid3 in sids:
		if not flankers.has(int(sid3)):
			front.append(int(sid3))
	var stage_c: Vector3 = t - dir * _Spawn.WAVE_STAGE_DIST
	var pts: Dictionary = {}
	var roles: Dictionary = {}
	for i in range(front.size()):
		var off: float = (float(i) - float(front.size() - 1) * 0.5) * 17.0
		var sp: Vector3 = GameManager.land_target(stage_c + side * off)
		pts[front[i]] = {"stage": sp, "strike": t + side * off * 0.5}
		roles[front[i]] = "front"
	var sgn: float = 1.0 if _rng.randf() < 0.5 else -1.0
	for j in range(flankers.size()):
		var fp: Vector3
		if tactic == "rear":
			fp = t + dir * _Spawn.WAVE_FLANK_DIST + side * (float(j) - float(flankers.size() - 1) * 0.5) * 17.0
		else:
			fp = t + side * sgn * (_Spawn.WAVE_FLANK_DIST + float(j) * 17.0) - dir * 6.0
		var lim: Vector2 = GameManager.clamp_to_map(fp.x, fp.z)
		var fpp: Vector3 = GameManager.land_target(Vector3(lim.x, 0.0, lim.y))
		pts[flankers[j]] = {"stage": GameManager.land_target(stage_c + side * sgn * 26.0), "flank": fpp, "strike": t}
		roles[flankers[j]] = "flank"
	w["pts"] = pts
	w["roles"] = roles

# ═════════════════════════════════════════════════════════════════════════════
# ВОЛНА В ПОЛЕ
# ═════════════════════════════════════════════════════════════════════════════
func _waves_tick(dt: float) -> void:
	var done: Array = []
	for w in waves:
		var live: Array = []
		for sid in (w["sids"] as Array):
			if _alive_n(int(sid)) > 0:
				# Разбитый отряд выходит из волны лечиться (HordeMend): штаб
				# иначе снова гнал его в бой по концу паники
				if _OptGA.horde_mend and String(w["stage"]) != "home" and _HordeMend.broken(self, int(sid)):
					_HordeMend.start(self, int(sid))
					continue
				live.append(int(sid))
		w["sids"] = live
		if live.is_empty():
			done.append(w)
			continue
		var on_halts: bool = w.has("legs") and not (w["legs"] as Array).is_empty() and not bool(w.get("legs_done", false))
		if not on_halts and clock - float(w["t0"]) > _Spawn.WAVE_MAX_SEC and String(w["stage"]) != "home" \
				and not _razing(w) \
				and not (_simple_steady(w) and clock - float(w["t0"]) <= _Spawn.WAVE_MAX_SEC * 2.0 \
					and _simple_marching(w)):
			_wave_home(w)
			continue
		# У БАЗЫ ИГРОКА НЕ СТОЯТЬ (ТЗ 27.10.2026, второе письмо, п. 1): отряд
		# волны, оставшийся без дела рядом с постройками игрока, сносит
		# ближайшую — на любом этапе, кроме дороги домой
		if _OptGA.goblin_base_raze and String(w["stage"]) != "home" and String(w["stage"]) != "feint" 				and not w.has("front"):
			for sid_r in live:
				if _squad_idle(sid_r):
					_raze_near_base(sid_r, w)
		match String(w["stage"]):
			"march":
				_wave_march(w)
			"flank":
				_wave_flank(w)
			"engage":
				_wave_engage(w, dt)
			"feint":
				if clock - float(w["st_t"]) >= _Spawn.WAVE_FEINT_REGROUP_SEC:
					w["feint_done"] = true
					_set_stage(w, "engage")
					for sid2 in live:
						_engage_squad(int(sid2), w)
			"home":
				if _wave_home_tick(w):
					done.append(w)
	for w2 in done:
		waves.erase(w2)

func _set_stage(w: Dictionary, st: String) -> void:
	w["stage"] = st
	w["st_t"] = clock

## Марш к точкам развёртывания: дошли 3/4 отрядов или вышел срок —
## развёртывание. Застрявшему (центр не сдвинулся) — тот же приказ ещё раз,
## не чаще STUCK_SEC и не больше STUCK_REISSUE_MAX раз
func _wave_march(w: Dictionary) -> void:
	# ── ПРИВАЛЫ (ТЗ 31.10.2026, WaveMarch) ──────────────────────────────────
	if w.has("legs") and not (w["legs"] as Array).is_empty() and not bool(w.get("legs_done", false)):
		var r: String = _WaveMarch.tick(self, w)
		if r == "contact":
			w["legs_done"] = true
			_deploy(w)
			return
		if r == "march":
			return
		# Привалы пройдены: прежний марш к точкам развёртывания; срок волны —
		# от этой минуты (поход привалами дольше прежнего прямого)
		w["legs_done"] = true
		w["t0"] = clock
		_set_stage(w, "march")
		for sid0 in (w["sids"] as Array):
			var pp: Dictionary = w["pts"]
			if pp.has(sid0):
				_order_move(int(sid0), pp[sid0]["stage"], false)
				(w["track"] as Dictionary)[sid0] = {"c": _centre(int(sid0)), "t": clock, "n": 0}
		return
	var live: Array = w["sids"]
	var pts: Dictionary = w["pts"]
	var arrived := 0
	var far := 0.0
	for sid in live:
		var c: Vector3 = _centre(sid)
		if c.x == INF or not pts.has(sid):
			continue
		var sp: Vector3 = pts[sid]["stage"]
		var d: float = Vector2(c.x - sp.x, c.z - sp.z).length()
		far = maxf(far, d)
		if d < ARRIVE_M:
			arrived += 1
		else:
			_stuck_check(w, sid, c, sp)
	var timeout: float = 60.0 + float(w.get("dist0", 0.0))
	if not w.has("dist0"):
		w["dist0"] = far / 2.0
	if float(arrived) >= ceilf(float(live.size()) * 0.75) or clock - float(w["st_t"]) > timeout \
			or _foes_count(_wave_centre(w), 18.0) > 0:
		_deploy(w)

func _stuck_check(w: Dictionary, sid: int, c: Vector3, goal: Vector3) -> void:
	var tr: Dictionary = (w["track"] as Dictionary).get(sid, {"c": c, "t": clock, "n": 0})
	var pc: Vector3 = tr["c"]
	if pc.x == INF or Vector2(c.x - pc.x, c.z - pc.z).length() > STUCK_M:
		tr["c"] = c
		tr["t"] = clock
	elif clock - float(tr["t"]) > STUCK_SEC and int(tr["n"]) < STUCK_REISSUE_MAX:
		tr["n"] = int(tr["n"]) + 1
		tr["t"] = clock
		stuck_reissues += 1
		_order_move(sid, goal, false)
	(w["track"] as Dictionary)[sid] = tr

func _wave_centre(w: Dictionary) -> Vector3:
	var acc := Vector3.ZERO
	var k := 0
	for sid in (w["sids"] as Array):
		var c: Vector3 = _centre(int(sid))
		if c.x != INF:
			acc += c
			k += 1
	return acc / float(k) if k > 0 else village

## Развёртывание: фронт бьёт сразу, фланг/тыл сначала заходит на свою точку
func _deploy(w: Dictionary) -> void:
	# Штаб (ТЗ 02.11.2026): развёртывание и бой волны — по плану ArmyHQ
	if _OptGA.army_hq:
		if String(w["name"]) == "ford_patrol" or String(w["name"]) == "ford_assault":
			w["hold_t"] = clock
		_set_stage(w, "engage")
		w["engage_t"] = clock
		_hq_tick(w)
		return
	# Чужие отряды у волны — подача дозами (WaveFeed), а не все разом
	if _OptGA.wave_feed and _WaveFeed.tick(self, w):
		if String(w["name"]) == "ford_patrol" or String(w["name"]) == "ford_assault":
			w["hold_t"] = clock
		_set_stage(w, "engage")
		w["engage_t"] = clock
		return
	var roles: Dictionary = w["roles"]
	var pts: Dictionary = w["pts"]
	var any_flank := false
	for sid in (w["sids"] as Array):
		if String(roles.get(sid, "front")) == "flank" and pts.has(sid) and (pts[sid] as Dictionary).has("flank"):
			any_flank = true
			_order_move(int(sid), pts[sid]["flank"], true)
	if String(w["name"]) == "ford_patrol" or String(w["name"]) == "ford_assault":
		w["hold_t"] = clock
	if any_flank:
		_set_stage(w, "flank")
		for sid2 in (w["sids"] as Array):
			if String(roles.get(sid2, "front")) == "front":
				_engage_squad(int(sid2), w)
		return
	_set_stage(w, "engage")
	w["engage_t"] = clock
	for sid3 in (w["sids"] as Array):
		_engage_squad(int(sid3), w)

## Фланг/тыл: дошёл до точки захода (или 25 с) — удар
func _wave_flank(w: Dictionary) -> void:
	var roles: Dictionary = w["roles"]
	var pts: Dictionary = w["pts"]
	var ready := true
	for sid in (w["sids"] as Array):
		if String(roles.get(sid, "front")) != "flank" or not pts.has(sid):
			continue
		var c: Vector3 = _centre(int(sid))
		var fp: Vector3 = pts[sid].get("flank", c)
		if c.x != INF and Vector2(c.x - fp.x, c.z - fp.z).length() > ARRIVE_M:
			ready = false
	if ready or clock - float(w["st_t"]) > 25.0:
		_set_stage(w, "engage")
		w["engage_t"] = clock
		for sid2 in (w["sids"] as Array):
			if String(roles.get(sid2, "front")) == "flank":
				_engage_squad(int(sid2), w)

## Бой: переприказ ТОЛЬКО отряду, который стоит без дела; ложный отход по
## тактике; цель выполнена или чисто — дальше по сценарию
func _wave_engage(w: Dictionary, dt: float) -> void:
	var live: Array = w["sids"]
	var nm: String = w["name"]
	# Ложный отход: один раз за волну
	# Простой штаб (horde_simple_steady): ложного отхода нет — один [A] до точки
	if String(w["tactic"]) == "feint" and not bool(w["feint_done"]) and not w.has("front") \
			and not _simple_steady(w):
		var men := 0
		for sid in live:
			men += _alive_n(sid)
		var lost: float = 1.0 - float(men) / float(maxi(int(w["men0"]), 1))
		if clock - float(w.get("engage_t", w["st_t"])) > _Spawn.WAVE_FEINT_SEC or lost >= _Spawn.WAVE_FEINT_LOSS:
			var back: Vector3 = -(w.get("dir", Vector3.FORWARD) as Vector3)
			for sid2 in live:
				var c: Vector3 = _centre(sid2)
				if c.x == INF:
					continue
				_order_move(sid2, GameManager.land_target(c + back * _Spawn.WAVE_FEINT_BACK), false, true)
			_set_stage(w, "feint")
			return
	var idle := 0
	if _OptGA.army_hq:
		_hq_tick(w)
	else:
		var fed: bool = _OptGA.wave_feed and _WaveFeed.tick(self, w)
		for sid3 in live:
			if not fed and _squad_idle(sid3):
				idle += 1
				_engage_squad(sid3, w)
	# Цель и окрестности чисты?
	var foes: int = _foes_count(w["pos"], ENGAGE_R)
	# Бой идёт не у точки цели, а там, где волну встретили (масс-прогоны
	# 15.11.2026: в 65-80 м от цели «чисто» набиралось за 12 с рубки, и орда
	# уходила домой шагом, не отвечая): дерущийся отряд волны — не тишина
	if foes == 0 and _OptGA.wave_calm_by_fight:
		for sid_c in live:
			if GameManager.squad_in_combat(int(sid_c)):
				foes = 1
				break
	var node = w.get("node")
	var node_ok: bool = node != null and is_instance_valid(node) and not (node as Building).is_dead() \
		and _hostile_building(node)
	# Простой штаб: пока хоть один отряд идёт маршем [A] к своей точке, «тишина
	# у цели» не копится — волна, встретившая врага в 60-80 м от цели и
	# добившая его, иначе уходила домой через 12 с (партия 22.11)
	if foes == 0 and _simple_steady(w) and _simple_marching(w):
		foes = 1
	if foes == 0 and not node_ok:
		w["calm"] = float(w["calm"]) + dt
	else:
		w["calm"] = 0.0
	if nm == "ford_patrol" or nm == "ford_assault":
		# Брод держим срок, потом домой (брод снова чей-то — следующая волна туда)
		if clock - float(w.get("hold_t", w["st_t"])) > _Spawn.WAVE_FORD_HOLD_SEC and foes == 0:
			_wave_home(w)
		return
	if float(w["calm"]) < 12.0:
		return
	# Штурм базы: следующая постройка той же стороны рядом — продолжаем.
	# Любая волна, стоящая у построек игрока, — тоже (ТЗ 27.10.2026): прежде
	# разведка и набег на рудник у базы через 12 с тишины уходили домой
	var at_player: bool = _OptGA.goblin_base_raze and _raze_target(_wave_centre(w)) != null
	if nm == "player_base" or nm == "red_base" or at_player:
		var fac: int = Constants.FACTION_ENEMY if nm == "red_base" else Constants.FACTION_PLAYER
		var nb: Node3D = _raze_target(_wave_centre(w)) if fac == Constants.FACTION_PLAYER and _OptGA.goblin_base_raze \
			else _nearest_building_of(fac, w["pos"], 60.0)
		if nb != null:
			w["node"] = nb
			w["pos"] = nb.global_position
			w["calm"] = 0.0
			for sid4 in live:
				_engage_squad(sid4, w)
			return
	_wave_home(w)

## ── СНОС У БАЗЫ (ТЗ 27.10.2026, второе письмо, п. 1) ─────────────────────
## Цель сноса для отряда в точке from: постройка игрока в GOBLIN_BASE_RAZE_R
## (после часа — GOBLIN_BASE_RAZE_R_HOUR). До часа — ближайшая лёгкая
## (башня, дом, бараки…), крепость — только если лёгких рядом нет; после
## часа — ключевые здания вперёд (крепость, бараки, стрелковая, кузница,
## башня), затем остальное. Рудник не сносится (goblin_may_raze)
const BASE_RAZE_R := 45.0
const BASE_RAZE_R_HOUR := 70.0
const _KEY_BLD := ["castle", "barracks", "archery", "smithy", "tower", "market", "storehouse"]

func _raze_target(from: Vector3) -> Node3D:
	if from.x == INF:
		return null
	var hour: bool = _Spawn.hour_surge(clock)
	var r: float = BASE_RAZE_R_HOUR if hour else BASE_RAZE_R
	var best: Node3D = null
	var best_d := INF
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		var bb := b as Building
		if bb is Mine or String(bb.building_id).is_empty() or not GameManager.goblin_may_raze(bb):
			continue
		var d: float = Vector2(bb.global_position.x - from.x, bb.global_position.z - from.z).length()
		if d > r:
			continue
		var sh: bool = bb.has_method("is_stronghold") and bool(bb.call("is_stronghold")) and not (bb is Barracks) \
			and String(bb.building_id) != "tower"
		# Штраф дистанции вместо жёсткого порядка: ближняя лёгкая важнее
		# дальней, но крепость в упор не пропускается вечно
		var k: float = d
		if hour:
			if String(bb.building_id) in _KEY_BLD or sh:
				k -= 40.0
		elif sh:
			k += 35.0
		if k < best_d:
			best_d = k
			best = bb
	return best

func _raze_near_base(sid: int, w: Dictionary) -> void:
	var c: Vector3 = _centre(sid)
	var t: Node3D = _raze_target(c)
	if t == null:
		return
	w["node"] = t
	w["pos"] = t.global_position
	w["calm"] = 0.0
	if String(w["stage"]) == "march" or String(w["stage"]) == "flank":
		_set_stage(w, "engage")
		w["engage_t"] = clock
	base_razes += 1
	_order_attack_node(sid, t)

## Волна сейчас сносит постройку игрока у базы (срок волны её не уводит)
func _razing(w: Dictionary) -> bool:
	if not _OptGA.goblin_base_raze:
		return false
	var node = w.get("node")
	return node != null and is_instance_valid(node) and node is Building and not (node as Building).is_dead() \
		and int((node as Building).faction) == Constants.FACTION_PLAYER and _raze_target(_wave_centre(w)) != null

var base_razes: int = 0

## Марш привалами (ТЗ 31.10.2026): счётчики стендам и телеметрии
const _WaveMarch := preload("res://scripts/goblin/WaveMarch.gd")
var halts_ordered: int = 0
var halts_done: int = 0
var halt_stuck: int = 0
var halt_late: int = 0
var scans_done: int = 0
## Подача дозами (ТЗ 31.10.2026): счётчики стендам
const _WaveFeed := preload("res://scripts/goblin/WaveFeed.gd")
var feed_starts: int = 0
var feed_doses: int = 0
var feed_replaced: int = 0
var feed_flanks: int = 0
var feed_breaches: int = 0
var feed_boss_opens: int = 0

func _squad_idle(sid: int) -> bool:
	for m in _alive(sid):
		var u := m as Unit
		if u.state != Unit.State.IDLE:
			return false
	return true

## Приказ отряду волны по цели: чужой отряд у цели (раскладка фронта), иначе
## постройка-цель, иначе — встать на цель
func _engage_squad(sid: int, w: Dictionary) -> void:
	var c: Vector3 = _centre(sid)
	if c.x == INF:
		return
	var t: Vector3 = w["pos"]
	var probe: Vector3 = c if c.distance_to(t) < ENGAGE_R else t
	var pairs: Dictionary = GameManager.front_pairs([sid], probe, ENGAGE_R, Constants.FACTION_GOBLIN)
	if pairs.has(sid):
		_order_attack_squad(sid, int(pairs[sid]))
		return
	var node = w.get("node")
	if node != null and is_instance_valid(node) and not (node as Building).is_dead() and _hostile_building(node):
		_order_attack_node(sid, node)
		return
	if _OptGA.goblin_base_raze:
		var rz: Node3D = _raze_target(c)
		if rz != null:
			_order_attack_node(sid, rz)
			return
	var pts: Dictionary = w["pts"]
	var goal: Vector3 = pts[sid].get("strike", t) if pts.has(sid) else t
	if c.distance_to(goal) > ARRIVE_M:
		_order_move(sid, goal, false)

func _hostile_building(b) -> bool:
	if not (b is Building):
		return false
	var bb := b as Building
	if bb.faction == Constants.FACTION_GOBLIN or bb.faction == Constants.FACTION_NEUTRAL:
		return false
	return GameManager.goblin_may_raze(bb)

## Волна домой: на площадку сбора (свободные слоты; нет — к хате), там спать
func _wave_home(w: Dictionary) -> void:
	_set_stage(w, "home")
	w.erase("front")
	waves_returned += 1
	raid_retreats += 1
	# Простой штаб: [A] командира снимается — иначе он возвращал отряд к точке
	# марша поверх дороги домой (качели «домой ↔ [A]»)
	var sc_h = _simple_sc() if _OptGA.horde_simple_steady and w.has("simple") else null
	for sid in (w["sids"] as Array):
		if sc_h != null:
			sc_h.cancel_squad(int(sid))
		_to_muster(int(sid))

func _wave_home_tick(w: Dictionary) -> bool:
	# Все отряды волны уже числятся на площадке — волна закрыта
	for sid in (w["sids"] as Array):
		if not _muster_slot.has(int(sid)):
			return false
	return true

## Отряд — на площадку сбора: слот, приказ одним разом, по приходу спать
## (_muster_home_tick). Свободного слота нет — к хате, и спать там же
var _homing: Dictionary = {}    # sid → время приказа

func _to_muster(sid: int) -> void:
	var slot: int = _free_slot()
	var goal: Vector3
	if slot >= 0:
		muster[slot] = sid
		_muster_slot[sid] = slot
		goal = _slot_pos(slot)
	else:
		_muster_slot[sid] = -1
		goal = GameManager.land_target(village + Vector3(_rng.randf_range(-20.0, 20.0), 0.0, 30.0))
	_wake_squad(sid)
	_order_move(sid, goal, false, _home_retreat(sid))
	_homing[sid] = {"t": clock, "goal": goal}

## Нужен ли признак ОТХОДА дороге домой (ТЗ 20.11.2026, ручка horde_home_plain):
## партия 19.11 — 80 из 192 «отходов» орды получали отряды в составе >= 90 %
## (добранный у хижины идёт на площадку, волна по сроку, отбой тревоги лагеря):
## признак отхода им ни к чему (боец в отходе не отвечает на удар). Отход —
## только когда рядом враг, от которого надо оторваться
const HOME_RETREAT_FOE_R := 35.0

func _home_retreat(sid: int) -> bool:
	if not _OptGA.horde_home_plain:
		return true
	var c: Vector3 = _centre(sid)
	if c.x == INF:
		return true
	return _nearest_foe(c, HOME_RETREAT_FOE_R) != null

# ═════════════════════════════════════════════════════════════════════════════
# ОХРАНА РУДНИКОВ — СПИТ, ПОКА НЕ ТРОНУЛИ
# ═════════════════════════════════════════════════════════════════════════════
var guard_orders_deferred: int = 0     # стендам
func _guards_tick(dt: float) -> void:
	# Дошедшие домой (площадка сбора) засыпают здесь же, в одном такте
	for sid in _homing.keys():
		var h: Dictionary = _homing[sid]
		var c: Vector3 = _centre(int(sid))
		var goal: Vector3 = h["goal"]
		if c.x == INF or Vector2(c.x - goal.x, c.z - goal.z).length() < _Spawn.GUARD_HOME_R \
				or clock - float(h["t"]) > 60.0:
			_homing.erase(sid)
			if not _camp_awake:
				_guard_sleep(int(sid))
	var _gm: bool = _SysM.sys_meter
	var _g_orders: int = 0
	var _gt: int = Time.get_ticks_usec() if _gm else 0
	# По руднику — одна проверка на такт, а не по отряду
	var by_mine: Dictionary = {}
	for sid in guards:
		var g: Dictionary = guards[sid]
		var m = g["mine"]
		if m == null or not is_instance_valid(m):
			continue
		if not by_mine.has(m):
			by_mine[m] = []
		(by_mine[m] as Array).append(int(sid))
	var now_ms: int = Unit.game_ms()
	for m2 in by_mine:
		var mp: Vector3 = (m2 as Node3D).global_position
		# ── ПОД ПЕРЕМИРИЕМ ОХРАНУ БУДИТ ТОЛЬКО ДОБЫЧА ИЛИ УДАР (ТЗ 25.11.2026,
		# вечер, п. 5; ручка guard_wake_strict) ── чужой у самого рудника
		# (радиус захвата/добычи) или удар по руднику/охране; проходящий мимо
		# в GUARD_WAKE_R охрану не поднимает. Война объявлена или перемирие
		# кончилось — прежняя побудка по радиусу
		var quiet: bool = _OptGA.guard_wake_strict and GameManager.truce_active() and not GameManager.goblin_war_declared
		# Перемирие с ордой (01.12.2026 вечер, truce_horde_calm): игрок у рудника
		# и захват охрану НЕ будят — только удар игрока (провокация отряда)
		var calm: bool = GameManager.truce_horde_calm()
		var foe: Node3D = _nearest_foe(mp, _Spawn.GUARD_MINE_CLEAR if quiet else _Spawn.GUARD_WAKE_R, calm)
		var hit: bool = clock - float(_mine_hit.get(m2, -1.0e9)) < 6.0
		var threat: bool = foe != null or hit
		var provoked: bool = calm and hit and int(_mine_hit_by.get(m2, -1)) == Constants.FACTION_PLAYER
		# ── УДАР ПО ЛЮБОМУ ОТРЯДУ ОХРАНЫ — ТРЕВОГА ВСЕЙ ОХРАНЫ РУДНИКА ─────
		# (ТЗ 22.10.2026). Прежде тревогу поднимали только чужой у самого
		# рудника и удар по руднику: лучников с 20+ м от поста и копейщиков у
		# крайнего поста кольца (дальше GUARD_WAKE_R от центра) охрана не
		# замечала и стояла под ударами. Обидчик — цель (last_hit_by)
		var striker: Node3D = null
		for sid_h in (by_mine[m2] as Array):
			var sqh: Variant = GameManager.squads.get(int(sid_h))
			if sqh == null:
				continue
			if now_ms - int((sqh as Dictionary).get("last_hit_ms", -1000000)) < 6000:
				threat = true
				var hb: Variant = (sqh as Dictionary).get("last_hit_by")
				if hb != null and is_instance_valid(hb) and hb is Unit and not (hb as Unit).is_dead():
					striker = hb
					if calm and (hb as Unit).faction == Constants.FACTION_PLAYER:
						provoked = true
			# Чужой у самого отряда (не только у рудника) — тоже тревога
			if foe == null and not quiet:
				var cg: Vector3 = _centre(int(sid_h))
				if cg.x != INF:
					var fg: Node3D = _nearest_foe(cg, _Spawn.GUARD_WAKE_R)
					if fg != null:
						foe = fg
						threat = true
		if foe == null and striker != null:
			foe = striker
		if _gm: _gt = _sm_lap("gg_scan", _gt)
		# Нарушение перемирия по охране рудника — ответ разрешён всей охране
		if provoked:
			for sid_p in (by_mine[m2] as Array):
				GameManager.truce_provoke(int(sid_p))
		for sid2 in (by_mine[m2] as Array):
			var g2: Dictionary = guards[sid2]
			var st: String = g2["st"]
			var c2: Vector3 = _centre(sid2)
			var leash: bool = c2.x != INF and Vector2(c2.x - mp.x, c2.z - mp.z).length() > GUARD_LEASH
			if threat and not leash:
				g2["calm"] = 0.0
				if st != "fight":
					guard_wakes += 1
					_guard_wake(sid2)
					g2["st"] = "fight"
				if _gm: _gt = _sm_lap("gg_wake", _gt)
				var _idle: bool = _squad_idle(sid2)
				if _gm: _gt = _sm_lap("gg_idle", _gt)
				# Приказов охране за такт — не больше horde_guard_orders_tick: раскладка
				# фронта (скан радиуса и пары бойцов) стоит 1-2 мс на отряд
				if _idle and _OptGA.horde_guard_orders_tick > 0 and _g_orders >= _OptGA.horde_guard_orders_tick:
					guard_orders_deferred += 1
					continue
				if _idle:
					_g_orders += 1
					var probe: Vector3 = foe.global_position if foe != null else mp
					var pairs: Dictionary = GameManager.front_pairs([sid2], probe, _Spawn.GUARD_WAKE_R + 15.0, Constants.FACTION_GOBLIN)
					if pairs.has(sid2):
						_order_attack_squad(sid2, int(pairs[sid2]))
					elif foe != null and (foe as Unit).squad_id > 0:
						# Стрелок дальше скана — бьём его отряд напрямую
						_order_attack_squad(sid2, (foe as Unit).squad_id)
					elif foe != null:
						_order_attack_node(sid2, foe)
					if _gm: _gt = _sm_lap("gg_order", _gt)
				continue
			if st == "fight":
				g2["calm"] = float(g2["calm"]) + dt
				if float(g2["calm"]) >= _Spawn.GUARD_CALM_SEC or leash:
					g2["st"] = "home"
					g2["t"] = clock
					_order_move(sid2, g2["post"], false, true)
			elif st == "home":
				var post: Vector3 = g2["post"]
				if c2.x == INF or Vector2(c2.x - post.x, c2.z - post.z).length() < _Spawn.GUARD_HOME_R \
						or clock - float(g2["t"]) > _Spawn.GUARD_HOME_TIMEOUT_SEC:
					g2["st"] = "sleep"
					_guard_sleep(sid2)

# ═════════════════════════════════════════════════════════════════════════════
# ТРЕВОГА ЛАГЕРЯ
# ═════════════════════════════════════════════════════════════════════════════
func _camp_tick(dt: float) -> void:
	var p: Vector3 = (chief as Node3D).global_position if chief_alive() else village
	var foe: Node3D = _nearest_foe(p, _Spawn.CAMP_ALARM_R, GameManager.truce_horde_calm())
	if foe != null:
		_camp_calm = 0.0
		if not _camp_awake:
			_camp_awake = true
			last_action = "тревога лагеря"
		for sid in _muster_slot.keys():
			_homing.erase(sid)
			_wake_squad(int(sid))
			if _squad_idle(int(sid)):
				var pairs: Dictionary = GameManager.front_pairs([int(sid)], foe.global_position, 40.0, Constants.FACTION_GOBLIN)
				if pairs.has(int(sid)):
					_order_attack_squad(int(sid), int(pairs[int(sid)]))
		return
	if not _camp_awake:
		return
	_camp_calm += dt
	if _camp_calm < _Spawn.GUARD_CALM_SEC:
		return
	_camp_awake = false
	for sid2 in _muster_slot.keys():
		var slot: int = int(_muster_slot[sid2])
		var goal: Vector3 = _slot_pos(slot) if slot >= 0 else village + Vector3(0.0, 0.0, 30.0)
		_order_move(int(sid2), goal, false, _home_retreat(int(sid2)))
		_homing[sid2] = {"t": clock, "goal": goal}

# ═════════════════════════════════════════════════════════════════════════════
# ЦЕЛИ
# ═════════════════════════════════════════════════════════════════════════════
## skip_player — перемирие с ордой: игрок рядом не враг (truce_horde_calm)
func _nearest_foe(from: Vector3, radius: float, skip_player: bool = false) -> Node3D:
	var best: Node3D = null
	var bd := radius * radius
	for f in Constants.human_sides():
		if skip_player and f == Constants.FACTION_PLAYER:
			continue
		var seen = GameManager.army.nearest_of_side(from.x, from.z, f, radius)
		if seen == null or not is_instance_valid(seen):
			continue
		var nd := seen as Node3D
		# Сквозь глухой лес орда не видит (ТЗ 03.11.2026, письмо 4, п. 5)
		if GameManager.forest_between(from, nd.global_position):
			continue
		var d: float = from.distance_squared_to(nd.global_position)
		if d < bd:
			bd = d
			best = nd
	return best

## Чужих бойцов (люди обеих сторон) в радиусе — зовётся на выпуске волны и
## раз в такт на волну, не покадрово
func _foes_count(p: Vector3, r: float) -> int:
	var n := 0
	for e in GameManager.unit_grid.query_radius(p, r):
		var u := e as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if Constants.is_human_side(u.faction):
			n += 1
	return n

## Главная постройка стороны: крепость, иначе любая постройка (кроме рудников)
func _base_of(fac: int) -> Node3D:
	var any: Node3D = null
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		if b is Mine:
			continue
		if b.has_method("is_stronghold") and bool(b.call("is_stronghold")):
			if GameManager.goblin_may_raze(b):
				return b
			continue
		if any == null and GameManager.goblin_may_raze(b):
			any = b
	return any

func _mine_of(fac: int) -> Node3D:
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if b is Mine and is_instance_valid(b) and not (b as Building).is_dead():
			return b
	return null

func _nearest_building_of(fac: int, from: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd: float = r * r
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		if not GameManager.goblin_may_raze(b):
			continue
		var d: float = from.distance_squared_to((b as Node3D).global_position)
		if d < bd:
			bd = d
			best = b
	return best

# ═════════════════════════════════════════════════════════════════════════════
# СОН И ПРИКАЗЫ
# ═════════════════════════════════════════════════════════════════════════════
func _sleep_squad(sid: int) -> void:
	# ОТРЯД ПОЛКОВОДЦА НЕ СПИТ (ТЗ 30.10.2026, разбор партии 30.10): возврат
	# домой (_guards_tick: «дошёл или 60 с») усыплял босса где застал — 8.5 мин
	# посреди поля на бегстве и 11 мин у лагеря до конца партии; разбудить его
	# могла только тревога лагеря, а в план волны род pig_boss не входит
	if _OptGA.boss_sortie and _is_boss_sid(sid):
		return
	for m in _alive(sid):
		var u := m as Unit
		# Входящий из-за кромки (ТЗ 31.10.2026) засыпает, когда дойдёт
		if u.horde_entering:
			GameManager.squads[sid]["entry_sleep"] = true
			continue
		if u.retreating:
			u.end_retreat(true)
		u.set_attack_target(null)
		if not u.dormant:
			u.set_dormant(true)

## ═══ ШТАБ ОРДЫ (ТЗ 02.11.2026, ручка perf_config.army_hq) ══════════════════
## План волны в бою пишет общий планировщик scripts/ai/ArmyHQ.gd; здесь —
## исполнение через свою очередь приказов. Приказ отряду уходит ОДИН раз на
## задачу (ключ задачи в hq.issued) и повторно — только если отряд встал без
## дела. Пересмотр плана — по событию: задача исчерпана, сила чужих сменилась
## на HQ_REPLAN_SHIFT, страховочный срок HQ_REPLAN_MAX_SEC.
const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const _FordHold := preload("res://scripts/goblin/FordHold.gd")
const _Front := preload("res://scripts/goblin/HordeFront.gd")
## Приказов отряду от вожака (стендам: частота приказов, qa_ford_hold)
var squad_orders_n: Dictionary = {}
const HQ_SCAN_R := 90.0           # чужие отряды и постройки — в этом радиусе от волны, м
const HQ_SNAP_SEC := 3.0          # снимок поля не чаще, с
const HQ_REPLAN_MIN_SEC := 4.0    # пересмотр по событию не чаще, с
const HQ_REPLAN_MAX_SEC := 45.0   # страховочный пересмотр, с
const HQ_REPLAN_SHIFT := 0.35     # доля смены силы чужих, после которой план пересматривается
const HQ_ECH1_DELAY := 3.0        # второй эшелон кулака идёт за тушами через, с
const HQ_FLANK_RELEASE_M := 22.0  # конница в обходе отдаётся командиру конницы ближе, м
const HQ_HOLD_THREAT_M := 18.0    # заслон просыпается, если чужой отряд ближе, м
var _hq_rng := RandomNumberGenerator.new()
var _hq_rng_seeded := false
## Последний план (для зонда и стенда): {mode, side, why, n: {задача: число}}
var hq_last: Dictionary = {}
var hq_plans: int = 0
## Прощупывание (ТЗ 10.11.2026): задач выдано / дошли без встречи / встретили
var hq_probes: int = 0
## Стендам: отрядов, введённых порциями (ArmyHQ.stage)
var hq_doses: int = 0
var hq_probe_done: int = 0
var hq_probe_hits: int = 0
const HQ_PROBE_ENGAGE_M := 26.0   # щупающий отряд отвечает чужому ближе, м

## Штаб ведёт этот отряд (командир конницы и полководец его не трогают)
func hq_owns(sid: int) -> bool:
	if not _OptGA.army_hq:
		return false
	for w in waves:
		if _OptGA.horde_hq_simple and (w as Dictionary).has("simple") \
				and ((w as Dictionary)["sids"] as Array).has(sid):
			return true
		var fr: Variant = (w as Dictionary).get("front")
		if fr != null and ((w as Dictionary)["sids"] as Array).has(sid):
			return _Front.owns(fr, sid)
		var hq: Variant = (w as Dictionary).get("hq")
		if hq == null:
			continue
		var t: Variant = ((hq as Dictionary)["tasks"] as Dictionary).get(sid)
		if t == null:
			continue
		# Конница в обходе — штабная, пока не дошла; дальше — командира конницы
		return not bool((t as Dictionary).get("rel", false))
	return false

func _hq_escort_sid() -> int:
	var pbc = main.get("pig_boss_cmd") if main != null else null
	if pbc == null or not is_instance_valid(pbc):
		return 0
	var r: Dictionary = pbc.get("ram")
	return int(r.get("escort", 0)) if not r.is_empty() else 0

func _hq_buildings(around: Vector3) -> Array:
	var out: Array = []
	for f in Constants.human_sides():
		for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
			if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
				continue
			var id: String = String((b as Building).building_id)
			if id != "tower" and not (b is Mine):
				continue
			var p: Vector3 = (b as Node3D).global_position
			if Vector2(p.x - around.x, p.z - around.z).length() > HQ_SCAN_R:
				continue
			out.append({"node": b, "c": Vector3(p.x, 0.0, p.z), "kind": "tower" if id == "tower" else "mine"})
	return out

func _hq_replan(w: Dictionary, hq: Dictionary, foes: Array) -> void:
	if not _hq_rng_seeded:
		var ws: Variant = main.get("world_seed") if main != null else null
		_hq_rng.seed = (int(ws) if ws != null else 1) ^ 0x4851
		_hq_rng_seeded = true
	var boss_sid: int = 0
	var esc: int = _hq_escort_sid()
	var mine: Array = []
	for s in (w["sids"] as Array):
		var sid: int = int(s)
		if _is_boss_sid(sid):
			boss_sid = sid
			continue
		if sid == esc:
			continue
		var e: Dictionary = _HQ.entry(sid)
		if not e.is_empty():
			mine.append(e)
	var my_c: Vector3 = _wave_centre(w)
	if my_c.x == INF:
		my_c = w["pos"]
	var fc := Vector3.ZERO
	for f in foes:
		fc += (f["c"] as Vector3)
	var dir: Vector3 = (w.get("dir", Vector3.FORWARD) as Vector3)
	if not foes.is_empty():
		fc /= float(foes.size())
		dir = Vector3(fc.x - my_c.x, 0.0, fc.z - my_c.z)
	var blds: Array = _hq_buildings(fc if not foes.is_empty() else (w["pos"] as Vector3))
	var p: Dictionary = _HQ.plan(mine, foes, blds, {"dir": dir, "my_c": my_c,
		"rng": _hq_rng, "boss": boss_sid != 0, "probe": _OptGA.hq_probe, "groups": _OptGA.hq_groups})
	hq_probes += int(p.get("probe_n", 0))
	# Волна у брода: якорь держит выход брода, остальные — крыльями (ТЗ 05.11.2026, п. 7)
	if _FordHold.applies(w, mine):
		_FordHold.reshape(self, w, p, mine, foes)
	# Группы по 2-3 отряда и свой сектор захода у каждой (ТЗ 12.11.2026, п. 1)
	if _OptGA.hq_groups:
		hq_groups_made += _HQ.spread_groups(p["tasks"], mine, foes, {"my_c": my_c})
	# Поэтапный ввод (ТЗ 11.11.2026): порции, резерв, конница отдельно
	var st: Dictionary = {}
	if not hq.has("commit"):
		hq["commit"] = {}
	var engaged: Dictionary = {}
	for e2 in mine:
		if GameManager.squad_in_combat(int(e2["sid"])):
			engaged[int(e2["sid"])] = true
	for f2 in foes:
		if GameManager.squad_in_combat(int(f2["sid"])):
			engaged[int(f2["sid"])] = true
	st = _HQ.stage(p["tasks"], mine, foes, {"dir": dir, "my_c": my_c,
		"offensive": [_FordHold.T_WING]}, hq["commit"], engaged, clock)
	hq["reserve_n"] = int(st.get("reserve", 0)) + int(st.get("cav_wait", 0))
	hq_doses += int(st.get("new", 0))
	# ── ПРЕЖНЯЯ ЗАДАЧА — ПРЕЖНИЙ ПРИКАЗ (ТЗ 19.11.2026, horde_order_damp) ────
	# Перерасчёт в бою идёт каждые HQ_REPLAN_MIN_SEC (сила сторон всё время
	# меняется) и обнулял журнал выданного: всем заслонам и щупам заново
	# уходил «ход на точку» — 42-54 тыс. приказов бойцам за бой у брода из
	# одной строки _hq_execute. Задача того же вида, с тем же врагом и точкой
	# в REPEAT_MOVE_M — запись о выданном и сон сохраняются
	var old_t: Dictionary = hq.get("tasks", {})
	var old_i: Dictionary = hq.get("issued", {})
	var old_s: Dictionary = hq.get("slept", {})
	var new_i: Dictionary = {}
	var new_s: Dictionary = {}
	if _OptGA.horde_order_damp:
		for k2 in (p["tasks"] as Dictionary):
			var nt: Dictionary = p["tasks"][k2]
			var ov: Variant = old_t.get(k2)
			if ov == null or not old_i.has(k2):
				continue
			var ot: Dictionary = ov
			if String(ot["t"]) != String(nt["t"]) or int(ot.get("foe", 0)) != int(nt.get("foe", 0)):
				continue
			var op: Variant = ot.get("pt")
			var np: Variant = nt.get("pt")
			if (op == null) != (np == null):
				continue
			# Заслон и резерв ходят за центром волны: свалка качает центр на
			# метры, и резерв переводился бы каждые 4 с — допуск шире
			var tol: float = HQ_HOLD_KEEP_M if String(nt["t"]) == _HQ.T_HOLD else REPEAT_MOVE_M
			if op != null and (op as Vector3).distance_to(np as Vector3) > tol:
				continue
			for fld in ["rel", "done"]:
				if ot.has(fld):
					nt[fld] = ot[fld]
			new_i[k2] = old_i[k2]
			if old_s.has(k2):
				new_s[k2] = old_s[k2]
			hq_task_keeps += 1
	hq["tasks"] = p["tasks"]
	hq["issued"] = new_i
	hq["slept"] = new_s
	hq["plan_t"] = clock
	hq["foe_p"] = _HQ._sum(foes)
	hq["mode"] = p["mode"]
	var n: Dictionary = {}
	for k in (p["tasks"] as Dictionary):
		var t: String = String(p["tasks"][k]["t"])
		n[t] = int(n.get(t, 0)) + 1
	hq_last = {"mode": p["mode"], "side": p["side"], "why": p["why"], "n": n, "wave": int(w["id"])}
	hq_plans += 1
	if _OptGA.hq_log:
		print("[ШТАБ ОРДЫ] волна %d: %s — %s; задачи %s; своих %d, чужих %d%s" % [int(w["id"]),
			String(p["mode"]), String(p["why"]), str(n), mine.size(), foes.size(),
			("; порция +%d, в деле %d, резерв %d, конница ждёт %d, в прорыв %d" % [int(st["new"]), int(st["active"]),
				int(st["reserve"]), int(st["cav_wait"]), int(st["cav_strike"])]) if not st.is_empty() else ""])

## ── ФРОНТ ОРДЫ (ТЗ 20.11.2026, ручка horde_front) ──────────────────────────
## Чужие отряды у волны — бой ведёт HordeFront (линия, порции, обход); true —
## штаб в этот такт не нужен. Волна у брода (якорь и крылья FordHold), набег и
## волна меньше трёх отрядов идут прежним планом
const FRONT_MIN_SQUADS := 3
const FRONT_SCAN_SEC := 3.0
var fronts: int = 0

func _front_tick(w: Dictionary) -> bool:
	var esc: int = _hq_escort_sid()
	var sids: Array = []
	for s in (w["sids"] as Array):
		if not _is_boss_sid(int(s)) and int(s) != esc:
			sids.append(int(s))
	var fv: Variant = w.get("front")
	if fv != null:
		if _Front.tick(self, fv, sids):
			return true
		w.erase("front")
		for s2 in sids:
			_wake_squad(int(s2))
		w["front_scan_t"] = clock
		return false
	if String(w["tactic"]) == "raid" or sids.size() < FRONT_MIN_SQUADS or _FordHold.is_ford_wave(w):
		return false
	if clock - float(w.get("front_scan_t", -1.0e9)) < FRONT_SCAN_SEC:
		return false
	w["front_scan_t"] = clock
	var around: Vector3 = _wave_centre(w)
	if around.x == INF:
		return false
	var st: Dictionary = _Front.start(self, sids, around, {"same_bank": true, "cav_release": true,
		"label": "волна %d" % int(w["id"])})
	if st.is_empty():
		return false
	w["front"] = st
	w.erase("hq")
	fronts += 1
	_Front.tick(self, st, sids)
	return true

## ═══ ПРОСТОЙ ШТАБ ОРДЫ (ТЗ 21.11.2026, четвёртое письмо, ручка horde_hq_simple) ═══
## По образцу простого штаба красного (scripts/ai/RedHQ.gd): волна, дошедшая до
## цели, делится на группы по SIMPLE_GROUP отрядов, у каждой группы своя точка
## поперёк курса у цели; каждый отряд получает ОДИН [A] (марш с боем ведёт
## SquadCommander, как у игрока). Пересмотра плана, фронта орды, якоря брода и
## порций нет: на месте бой ведут авто-агро и командир [A]. Отряду, вставшему
## без дела вне своей точки, — тот же приказ не чаще SIMPLE_IDLE_RE_SEC
const SIMPLE_GROUP := 3
const SIMPLE_STEP_M := 18.0
const SIMPLE_IN_GROUP_M := 7.0
const SIMPLE_IDLE_RE_SEC := 30.0
const SIMPLE_RETARGET_M := 25.0
var simple_waves: int = 0
var simple_orders: int = 0

func _simple_sc():
	var mn = GameManager.main
	var sm = mn.get("selection_manager") if mn != null and is_instance_valid(mn) else null
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return null
	return sm.squad_commander()

func _simple_tick(w: Dictionary) -> void:
	var esc: int = _hq_escort_sid()
	var sids: Array = []
	for s in (w["sids"] as Array):
		if not _is_boss_sid(int(s)) and int(s) != esc and _alive_n(int(s)) > 0:
			sids.append(int(s))
	if sids.is_empty():
		return
	var tgt: Vector3 = w["pos"]
	var sp: Dictionary = w.get("simple", {})
	if not sp.is_empty():
		var p0: Vector3 = sp["pos"]
		if Vector2(p0.x - tgt.x, p0.z - tgt.z).length() > SIMPLE_RETARGET_M:
			sp = {}
	if sp.is_empty():
		var c0: Vector3 = _wave_centre(w)
		var crs: Vector3 = Vector3(tgt.x - c0.x, 0.0, tgt.z - c0.z) if c0.x != INF else Vector3.ZERO
		if crs.length() < 1.0:
			crs = (w.get("dir", Vector3.FORWARD) as Vector3)
			crs.y = 0.0
		sp = {"pos": tgt, "course": crs.normalized(), "pts": {}, "t": {}, "g": 0, "in_g": 0}
		w["simple"] = sp
		simple_waves += 1
	var pts: Dictionary = sp["pts"]
	var tt: Dictionary = sp["t"]
	var course: Vector3 = sp["course"]
	var right := Vector3(-course.z, 0.0, course.x)
	for sid in sids:
		if pts.has(sid):
			continue
		# Новая группа каждые SIMPLE_GROUP отрядов: точки 0, +1, −1, +2, −2 … шага
		if int(sp["in_g"]) >= SIMPLE_GROUP:
			sp["g"] = int(sp["g"]) + 1
			sp["in_g"] = 0
		var g: int = int(sp["g"])
		var side: float = 0.0 if g == 0 else (float((g + 1) / 2) * (1.0 if g % 2 == 1 else -1.0))
		var j: int = int(sp["in_g"])
		sp["in_g"] = j + 1
		var inner: float = (float(j) - 1.0) * SIMPLE_IN_GROUP_M
		var at_raw: Vector3 = tgt + right * (side * SIMPLE_STEP_M + inner)
		# Точка у кромки карты — внутрь на габарит толпы (horde_simple_steady):
		# зажатые края места командир [A] считал «потерянными» и крутил марш
		if _OptGA.horde_simple_steady:
			at_raw = GameManager.squad_inside(at_raw, SIMPLE_IN_GROUP_M)
		var at: Vector3 = GameManager.land_target(at_raw)
		at.y = 0.0
		pts[sid] = at
		tt[sid] = clock
		_simple_order(int(sid), at, course)
	for sid2 in sids:
		if clock - float(tt.get(sid2, -1.0e9)) < SIMPLE_IDLE_RE_SEC or not _squad_idle(int(sid2)):
			continue
		var c: Vector3 = _centre(int(sid2))
		var p: Vector3 = pts[sid2]
		if c.x == INF or Vector2(c.x - p.x, c.z - p.z).length() <= ARRIVE_M:
			continue
		tt[sid2] = clock
		_simple_order(int(sid2), p, course)

## Волна ведётся простым штабом и ручка horde_simple_steady включена
func _simple_steady(w: Dictionary) -> bool:
	return _OptGA.horde_simple_steady and _OptGA.army_hq and _OptGA.horde_hq_simple \
		and w.has("simple")

## Хоть один отряд волны ещё идёт маршем [A] к своей точке простого штаба
## (командир держит режим) и до точки дальше ARRIVE_M
func _simple_marching(w: Dictionary) -> bool:
	var sc = _simple_sc()
	if sc == null:
		return false
	var pts: Dictionary = (w["simple"] as Dictionary)["pts"]
	for sid in (w["sids"] as Array):
		if not bool(sc.is_attack_moving(int(sid))):
			continue
		var p: Variant = pts.get(sid)
		var c: Vector3 = _centre(int(sid))
		if p == null or c.x == INF:
			return true
		if Vector2(c.x - (p as Vector3).x, c.z - (p as Vector3).z).length() > ARRIVE_M:
			return true
	return false

func _simple_order(sid: int, at: Vector3, course: Vector3) -> void:
	simple_orders += 1
	var sc = _simple_sc()
	if sc != null:
		sc._register_am({sid: true}, at, false, false)
	_order_move(sid, at, false)
	# Старт атаки [A] — горн (окно на всю орду в AudioManager)
	if _OptGA.horde_attack_horn:
		if _OptGA.horn_sparse:
			_horn_note(1, clock, "[A] орды")
		else:
			AudioManager.play_attack_horn("[A] орды, отряд %d" % sid)

func _hq_tick(w: Dictionary) -> void:
	if _OptGA.horde_hq_simple:
		_simple_tick(w)
		return
	if _OptGA.horde_front:
		if _front_tick(w):
			return
		# Волна из одного полководца штабу не нужна: план «своих 0» пересчитывался
		# каждые 4 с до конца партии (лог 19.11: 200 строк из 271)
		var any_sq := false
		for s0 in (w["sids"] as Array):
			if not _is_boss_sid(int(s0)):
				any_sq = true
				break
		if not any_sq:
			return
	var hq: Dictionary = w.get("hq", {})
	if hq.is_empty():
		hq = {"tasks": {}, "issued": {}, "slept": {}, "plan_t": -1.0e9, "snap_t": -1.0e9, "foes": [], "foe_p": 0.0}
		w["hq"] = hq
	var around: Vector3 = _wave_centre(w)
	if around.x == INF:
		around = w["pos"]
	if clock - float(hq["snap_t"]) >= (HQ_SNAP_SEC * CALM_K if _OptGA.horde_calm else HQ_SNAP_SEC):
		hq["foes"] = _HQ.snapshot_foes(around, HQ_SCAN_R, Constants.human_sides())
		hq["snap_t"] = clock
	var foes: Array = hq["foes"]
	var tasks: Dictionary = hq["tasks"]
	# Событие: отряд без задачи / задача исчерпана / сила чужих сменилась
	var free := false
	for s in (w["sids"] as Array):
		var sid: int = int(s)
		if _is_boss_sid(sid):
			continue
		var t: Variant = tasks.get(sid)
		if t == null:
			free = true
			break
		var foe: int = int((t as Dictionary).get("foe", 0))
		if foe > 0 and _HQ.alive_of(foe) == 0:
			free = true
			break
		var node: Variant = (t as Dictionary).get("node")
		if String((t as Dictionary)["t"]) == _HQ.T_TOWER and (node == null or not is_instance_valid(node) or (node as Building).is_dead()):
			free = true
			break
		# Прощупал пусто — задача исчерпана, план пересмотреть
		if String((t as Dictionary)["t"]) == _HQ.T_PROBE and bool((t as Dictionary).get("done", false)):
			free = true
			break
	# Порция вступила в бой, а резерв ещё есть — пересмотр (следующая порция)
	if not free and int(hq.get("reserve_n", 0)) > 0 and hq.has("commit"):
		var waiting := false
		for k in (hq["commit"] as Dictionary):
			if _HQ.alive_of(int(k)) > 0 and not GameManager.squad_in_combat(int(k)) \
					and clock - float(hq["commit"][k]) < _HQ.HQ_DOSE_WAIT_SEC:
				waiting = true
				break
		if not waiting:
			free = true
	var fp: float = _HQ._sum(foes)
	var shift: float = absf(fp - float(hq["foe_p"])) / maxf(float(hq["foe_p"]), 1.0)
	var age: float = clock - float(hq["plan_t"])
	var rp_min: float = HQ_REPLAN_MIN_SEC * CALM_K if _OptGA.horde_calm else HQ_REPLAN_MIN_SEC
	if age >= HQ_REPLAN_MAX_SEC or (age >= rp_min and (free or shift >= HQ_REPLAN_SHIFT)):
		_hq_replan(w, hq, foes)
		tasks = hq["tasks"]
	_hq_execute(w, hq, foes)

func _hq_execute(w: Dictionary, hq: Dictionary, foes: Array) -> void:
	var tasks: Dictionary = hq["tasks"]
	var issued: Dictionary = hq["issued"]
	var slept: Dictionary = hq["slept"]
	var esc: int = _hq_escort_sid()
	for s in (w["sids"] as Array):
		var sid: int = int(s)
		if _is_boss_sid(sid) or sid == esc:
			continue
		var tv: Variant = tasks.get(sid)
		if tv == null:
			if _squad_idle(sid):
				_engage_squad(sid, w)
			continue
		var t: Dictionary = tv
		var kind: String = String(t["t"])
		var foe: int = int(t.get("foe", 0))
		var key: String = "%s:%d" % [kind, foe]
		var c: Vector3 = _centre(sid)
		match kind:
			_HQ.T_HOLD:
				var pt: Vector3 = t["pt"]
				# Угроза у заслона — проснуться и встретить ближайшего
				var near: Dictionary = {}
				var nd := HQ_HOLD_THREAT_M
				for f in foes:
					var d: float = (f["c"] as Vector3).distance_to(pt)
					if d < nd and _HQ.alive_of(int(f["sid"])) > 0:
						nd = d; near = f
				if not near.is_empty():
					_hq_wake(sid)
					slept.erase(sid)
					tasks[sid] = {"t": _HQ.T_PRESS, "foe": int(near["sid"])}
					_order_attack_squad(sid, int(near["sid"]))
					issued[sid] = "%s:%d" % [_HQ.T_PRESS, int(near["sid"])]
					continue
				# ── ДЕРУЩИЙСЯ ЗАСЛОН НЕ ВЫДЁРГИВАЕТСЯ НА ТОЧКУ (ТЗ 19.11.2026) ──
				# Угроза у точки → нажим; перерасчёт штаба снова давал HOLD, и
				# отряд приказом хода уводили из рубки, а угроза возвращала его
				# в бой: 51 тыс. приказов бойцам за бой у брода из этой строки.
				# Пока отряд в бою — держим бой; на точку — когда бой кончился
				if _OptGA.horde_order_damp and issued.get(sid, "") != key and GameManager.squad_in_combat(sid):
					hq_hold_keeps += 1
					continue
				if issued.get(sid, "") != key:
					_hq_wake(sid)
					_order_move(sid, GameManager.land_target(pt), false)
					issued[sid] = key
				elif not slept.has(sid) and c.x != INF \
						and Vector2(c.x - pt.x, c.z - pt.z).length() <= ARRIVE_M and _squad_idle(sid):
					_sleep_squad(sid)
					slept[sid] = true
			_HQ.T_TOWER:
				var node: Variant = t.get("node")
				if node == null or not is_instance_valid(node) or (node as Building).is_dead():
					continue
				key = "%s:%d" % [kind, (node as Node).get_instance_id()]
				var bp: Vector3 = (node as Node3D).global_position
				if _hq_via(sid, t, c, Vector3(bp.x, 0.0, bp.z), issued, key):
					continue
				if issued.get(sid, "") != key or _squad_idle(sid):
					_order_attack_node(sid, node)
					issued[sid] = key
			_HQ.T_FLANK:
				if foe <= 0 or _HQ.alive_of(foe) == 0:
					continue
				var fc2: Vector2 = GameManager.squad_centre_xz(foe)
				if fc2.x == INF:
					continue
				var fpos := Vector3(fc2.x, 0.0, fc2.y)
				if bool(t.get("rel", false)):
					continue
				if c.x != INF and c.distance_to(fpos) <= HQ_FLANK_RELEASE_M:
					# Дошёл — удар и отдать отряд командиру конницы
					t["rel"] = true
					_order_attack_squad(sid, foe)
					issued[sid] = key + ":hit"
				elif issued.get(sid, "") != key or _squad_idle(sid):
					# Обход: заход сбоку от лучников, мимо фронта (точка — дальше по оси)
					var away: Vector3 = (fpos - c) if c.x != INF else Vector3.FORWARD
					away.y = 0.0
					var lat := Vector3(-away.z, 0.0, away.x).normalized()
					var side: float = 1.0 if (sid % 2) == 0 else -1.0
					_order_move(sid, GameManager.land_target(fpos + lat * side * 14.0), true)
					issued[sid] = key
			_HQ.T_PROBE:
				var ppt: Vector3 = t["pt"]
				if bool(t.get("done", false)):
					continue
				# Чужой рядом с точкой или с отрядом — встретили: в нажим
				var near_p: Dictionary = {}
				var ndp := HQ_PROBE_ENGAGE_M
				for f in foes:
					var fc3: Vector3 = f["c"]
					var dd: float = minf(fc3.distance_to(ppt), fc3.distance_to(c) if c.x != INF else INF)
					if dd < ndp and _HQ.alive_of(int(f["sid"])) > 0:
						ndp = dd; near_p = f
				if not near_p.is_empty():
					hq_probe_hits += 1
					tasks[sid] = {"t": _HQ.T_PRESS, "foe": int(near_p["sid"])}
					_order_attack_squad(sid, int(near_p["sid"]))
					issued[sid] = "%s:%d" % [_HQ.T_PRESS, int(near_p["sid"])]
					continue
				if _OptGA.horde_order_damp and issued.get(sid, "") != key and GameManager.squad_in_combat(sid):
					hq_hold_keeps += 1
					continue
				if issued.get(sid, "") != key:
					_hq_wake(sid)
					_order_move(sid, GameManager.land_target(ppt), false)
					issued[sid] = key
				elif c.x != INF and Vector2(c.x - ppt.x, c.z - ppt.z).length() <= ARRIVE_M and _squad_idle(sid):
					t["done"] = true
					hq_probe_done += 1
			_FordHold.T_ANCHOR:
				_FordHold.exec_anchor(self, w, sid, t, foes)
			_FordHold.T_WING:
				_FordHold.exec_wing(self, w, sid, t, foes)
			_FordHold.T_REJOIN:
				_FordHold.exec_rejoin(self, w, sid, t)
			_:
				# KULAK / PIN / PRESS — атака отряда
				if foe <= 0 or _HQ.alive_of(foe) == 0:
					continue
				if kind == _HQ.T_KULAK and int(t.get("ech", 0)) == 1 \
						and clock - float(hq["plan_t"]) < HQ_ECH1_DELAY:
					continue
				var fc4: Vector2 = GameManager.squad_centre_xz(foe)
				if _hq_via(sid, t, c, Vector3(fc4.x, 0.0, fc4.y) if fc4.x != INF else Vector3.INF, issued, key):
					continue
				if issued.get(sid, "") != key or _squad_idle(sid):
					_hq_wake(sid)
					_order_attack_squad(sid, foe)
					issued[sid] = key

## ── ЗАХОД ГРУППЫ ЧЕРЕЗ СВОЙ СЕКТОР (ТЗ 12.11.2026, п. 1, ручка hq_groups) ──
## true — отряд ещё идёт к точке захода via (марш выдан), атаку не выдавать.
## Заход окончен: дошёл до via, уже ближе к цели, чем via, в бою или идёт
## дольше HQ_VIA_MAX_SEC — дальше обычная атака
const HQ_VIA_ARRIVE_M := 7.0
const HQ_VIA_MAX_SEC := 40.0
var hq_groups_made: int = 0
var hq_via_done: int = 0
var hq_via_orders: int = 0

func _hq_via(sid: int, t: Dictionary, c: Vector3, tgt: Vector3, issued: Dictionary, key: String) -> bool:
	if not _OptGA.hq_groups or not t.has("via") or bool(t.get("via_ok", false)):
		return false
	var via: Vector3 = t["via"]
	if not t.has("via_t"):
		t["via_t"] = clock
	var done := false
	if c.x == INF or tgt.x == INF:
		done = true
	elif Vector2(c.x - via.x, c.z - via.z).length() <= HQ_VIA_ARRIVE_M:
		done = true
	elif Vector2(c.x - tgt.x, c.z - tgt.z).length() <= Vector2(via.x - tgt.x, via.z - tgt.z).length() * 0.8:
		done = true
	elif GameManager.squad_in_combat(sid):
		done = true
	elif clock - float(t["via_t"]) >= HQ_VIA_MAX_SEC:
		done = true
	if done:
		t["via_ok"] = true
		hq_via_done += 1
		return false
	if issued.get(sid, "") != key + ":via":
		_hq_wake(sid)
		_order_move(sid, GameManager.land_target(via), false)
		issued[sid] = key + ":via"
		hq_via_orders += 1
	return true

func _hq_wake(sid: int) -> void:
	for m in _alive(sid):
		if (m as Unit).dormant:
			(m as Unit).set_dormant(false)

func _is_boss_sid(sid: int) -> bool:
	var b = GameManager.pig_boss
	return b != null and is_instance_valid(b) and not (b as Unit).is_dead() and (b as Unit).squad_id == sid

## Отряд босса, свободный для волны: жив, ни в одной волне, не бежит и не
## лечится на базе (ими ведает мозг); 0 — нет такого
func boss_free_sid() -> int:
	var b = GameManager.pig_boss
	if b == null or not is_instance_valid(b) or (b as Unit).is_dead():
		return 0
	var u := b as Unit
	if u.call("is_withdrawing") or u.call("is_fleeing"):
		return 0
	var sid: int = u.squad_id
	if sid <= 0:
		return 0
	for w in waves:
		if ((w as Dictionary)["sids"] as Array).has(sid) and String((w as Dictionary)["stage"]) != "home":
			return 0
	return sid

## ВЫЛАЗКА ПОЛКОВОДЦА (ТЗ 30.10.2026): босс без волны дольше
## BOSS_IDLE_SORTIE_SEC выводит отряд сам; готовые планы площадки — с ним
func boss_sortie(sid: int) -> bool:
	if sid <= 0 or phase == PHASE_DEFEATED or waves.size() >= _Spawn.waves_max():
		return false
	var sids: Array = [sid]
	while not _ready_q.is_empty():
		var rp: Dictionary = _ready_q.pop_front()
		sids.append_array(rp["have"])
	# План покупки полководца уходит с ним тем, что набрано
	if not _plan.is_empty() and (_plan["have"] as Array).has(sid):
		sids.append_array(_plan["have"])
		_plan = {}
	var uniq: Array = []
	for s in sids:
		if not uniq.has(int(s)):
			uniq.append(int(s))
	sids = uniq
	var n0: int = waves.size()
	_launch("boss", sids)
	return waves.size() > n0

func _wake_squad(sid: int) -> void:
	for m in _alive(sid):
		var u := m as Unit
		if u.dormant:
			u.set_dormant(false)

## Разметка отряда — толпа вокруг точки (goblin_config.horde_offset)
func _set_horde_formation(sid: int, goal: Vector3, n: int, course: Vector3) -> Array:
	var slots: Array = []
	# ШАГ ТОЛПЫ ПО ТЕЛУ (ТЗ 12.10.2026): туша вдвое с лишним крупнее гоблина,
	# а места ей раздавались шагом гоблина — пять туш шли комом и толкались.
	# Тот же множитель, что у разметки GameManager (_block_slot_step)
	var hk: float = 1.0
	var sq: Variant = GameManager.squads.get(sid)
	var hty: String = String((sq as Dictionary).get("type", "")) if sq != null else ""
	if sq != null:
		hk = maxf(1.0, GameManager._block_slot_step((sq as Dictionary)["members"]) / _GobCfg.HORDE_SPOT)
		if hk > 1.0:
			hk *= _GobCfg.big_wide()
	if _GobCfg.big_layout(hty):
		hk = 1.0              # шаг туш уже в horde_offset_for (ТЗ 20.11.2026, п. 6)
	# ── ТОЛПА ЦЕЛИКОМ НА ОТКРЫТОМ МЕСТЕ (ТЗ 03.11.2026, пятое письмо) ──────
	# Центр толпы у лесного языка давал разметку смыкания в лесу: бойцов
	# land_target выносил на сушу, а смыкание тянуло их обратно на места в
	# стволах — «cliff»-вызволения пачками (партия 03.11: 133 у одной кромки).
	# Диск радиуса R — прямоугольник 2R×2R от фронта (goal + course·R)
	var rr: float = _GobCfg.horde_radius_for(n, hty) * hk
	var crs: Vector3 = course if course.length_squared() > 1e-6 else Vector3.FORWARD
	var front: Vector3 = goal + crs.normalized() * rr
	goal = GameManager.squad_fit_open(front, crs, rr, rr * 2.0) - crs.normalized() * rr
	var dry_k: int = n
	for k in range(n):
		var ho: Vector2 = _GobCfg.horde_offset_for(k, n, sid, hty) * hk
		var sp := Vector3(goal.x + ho.x, 0.0, goal.z + ho.y)
		# Место в воде/лесу — следующее сухое место той же спирали, а не
		# ближайшая точка кромки: там сходились десятки мест, и толпа давила
		# сама себя в воду (ТЗ 17.12.2026, ручка shore_no_push)
		if _SysM.shore_no_push and GameManager.world_bounds_enabled \
				and not GameManager.is_passable(sp.x, sp.z):
			var tries: int = 0
			while tries < n * 3:
				var ho2: Vector2 = _GobCfg.horde_offset_for(dry_k, n, sid, hty) * hk
				dry_k += 1
				tries += 1
				var c := Vector3(goal.x + ho2.x, 0.0, goal.z + ho2.y)
				if absf(c.x) < GameManager.map_lim_x and absf(c.z) < GameManager.map_lim_z \
						and GameManager.is_passable(c.x, c.z):
					sp = c
					break
		sp = GameManager.slot_open(sp)
		slots.append(sp)
	GameManager.squad_set_formation(sid, slots, course, false)
	return slots

## ── АТРИБУЦИЯ ПРИКАЗОВ ОРДЫ (ТЗ 19.11.2026, поток до 958/с) ──────────────
## Под cmd_meter каждый заказ помнит место вызова (файл:строка вызывающего);
## _issue копит выданных бойцов по месту — зонд печатает order_sites
static var order_sites: Dictionary = {}       # "Файл:строка" → [заказов, бойцов]
## ── ГАШЕНИЕ ПОВТОРОВ ОРДЫ (ТЗ 19.11.2026, horde_order_damp) ─────────────────
## Тот же приказ тому же отряду (атака того же чужого отряда, ход в точку в
## REPEAT_MOVE_M) чаще REPEAT_MS не встаёт в очередь вовсе; в раздаче «пар»
## боец, уже бьющий живого бойца ТОГО ЖЕ чужого отряда, приказа не получает —
## он и так дерётся с ним (холостой command_attack сбрасывал ему замах и цель)
const REPEAT_MS := 3000
const REPEAT_MOVE_M := 3.0
const HQ_HOLD_KEEP_M := 10.0
var _last_order: Dictionary = {}               # sid → [вид, ключ, мс, точка]
static var orders_damped: int = 0              # гашено заказов отряду
static var men_damped: int = 0                 # гашено приказов бойцам
static var hq_hold_keeps: int = 0              # дерущийся заслон оставлен в бою
static var hq_task_keeps: int = 0              # перерасчёт штаба сохранил прежний приказ

func _repeat(sid: int, kind: String, key: int, pt: Vector3) -> bool:
	if not _OptGA.horde_order_damp:
		return false
	var now: int = Unit.game_ms()
	var r: Variant = _last_order.get(sid)
	if r != null:
		var ra: Array = r
		if String(ra[0]) == kind and int(ra[1]) == key and now - int(ra[2]) < (int(REPEAT_MS * CALM_K) if _OptGA.horde_calm else REPEAT_MS) \
				and (kind != "move" or (ra[3] as Vector3).distance_to(pt) <= REPEAT_MOVE_M):
			orders_damped += 1
			return true
	_last_order[sid] = [kind, key, now, pt]
	return false
func _site() -> String:
	if not _OptGA.cmd_meter:
		return ""
	var st: Array = get_stack()
	if st.size() < 3:
		return "?"
	var f: Dictionary = st[2]
	return "%s:%d %s" % [String(f["source"]).get_file().get_basename(), int(f["line"]), String(f["function"])]

func _site_add(site: String, men: int, calls: int) -> void:
	if site == "":
		return
	var r: Array = order_sites.get(site, [0, 0])
	r[0] = int(r[0]) + calls
	r[1] = int(r[1]) + men
	order_sites[site] = r

func _order_move(sid: int, goal: Vector3, run: bool, retreat: bool = false) -> void:
	if not retreat and _repeat(sid, "move", 1 if run else 0, goal):
		return
	squad_orders_n[sid] = int(squad_orders_n.get(sid, 0)) + 1
	_drop_orders(sid)
	var site: String = _site()
	_site_add(site, 0, 1)
	_oq.append({"k": "move", "sid": sid, "goal": goal, "run": run, "retreat": retreat, "i": 0, "site": site})

func _order_attack_squad(sid: int, foe_sid: int) -> void:
	var sink: Array = []
	GameManager.squad_attack_squad(sid, foe_sid, true, sink)
	if sink.is_empty():
		return
	if _repeat(sid, "sq", foe_sid, Vector3.ZERO):
		return
	squad_orders_n[sid] = int(squad_orders_n.get(sid, 0)) + 1
	_drop_orders(sid)
	var site: String = _site()
	_site_add(site, 0, 1)
	_oq.append({"k": "pairs", "sid": sid, "pairs": sink, "i": 0, "site": site})

func _order_attack_node(sid: int, node: Node3D) -> void:
	if node != null and is_instance_valid(node) and _repeat(sid, "node", node.get_instance_id(), Vector3.ZERO):
		return
	squad_orders_n[sid] = int(squad_orders_n.get(sid, 0)) + 1
	_drop_orders(sid)
	var site: String = _site()
	_site_add(site, 0, 1)
	_oq.append({"k": "node", "sid": sid, "node": node, "i": 0, "site": site})

## Новый приказ отряду заменяет недоданный старый
func _drop_orders(sid: int) -> void:
	for i in range(_oq.size() - 1, -1, -1):
		if int((_oq[i] as Dictionary)["sid"]) == sid:
			_oq.remove_at(i)

func _drain_orders() -> void:
	if _oq.is_empty():
		return
	if _OptGA.cmd_meter: _OptGA.cmd_src = "horde_ai"
	var budget: int = ORDER_BUDGET
	# ── БЮДЖЕТ ВРЕМЕНИ (ТЗ 08.12.2026 ночь, ручка horde_order_ms) ── 40 приказов на
	# кадр — это до десятка A* по 2-4 мс (каждый отряд волны заказывает свою дорогу):
	# кадр 45-65 мс на выходе волны. Сверх бюджета — следующим кадром
	_issue_deadline = (Time.get_ticks_usec() + int(_OptGA.horde_order_ms * 1000.0)) if _OptGA.horde_order_ms > 0.0 else 0
	while budget > 0 and not _oq.is_empty():
		var o: Dictionary = _oq[0]
		var used: int = _issue(o, budget)
		if _OptGA.cmd_meter:
			_site_add(String(o.get("site", "")), used, 0)
		budget -= maxi(used, 1)
		if bool(o.get("_done", false)):
			_oq.pop_front()
		if _issue_deadline > 0 and Time.get_ticks_usec() >= _issue_deadline:
			order_ms_cuts += 1
			break

var _issue_deadline: int = 0
var order_ms_cuts: int = 0            # стендам: кадров, где раздачу оборвал бюджет времени
func _issue_over(used: int) -> bool:
	return used > 0 and _issue_deadline > 0 and Time.get_ticks_usec() >= _issue_deadline

# ── СОН И ПОБУДКА ОХРАНЫ — ПОРЦИЯМИ (ТЗ 08.12.2026 ночь, ручка horde_dormant_slice) ──
# Такт охраны рудников будил/усыплял отряды целиком: 18 отрядов по 50 — 900 вызовов
# set_dormant одним кадром (27-40 мс после загрузки, 3-7 мс на тревоге). Очередь
# {sid, on, men, i} разбирается по horde_dormant_ms на кадр; новый заказ отряду
# заменяет недоданный старый
var _dq: Array = []
var dormant_sliced: int = 0           # стендам: бойцов, прошедших через очередь

func _guard_sleep(sid: int) -> void:
	if not _OptGA.horde_dormant_slice:
		_sleep_squad(sid)
		return
	if _OptGA.boss_sortie and _is_boss_sid(sid):
		return
	_dq_put(sid, true)

func _guard_wake(sid: int) -> void:
	if not _OptGA.horde_dormant_slice:
		_wake_squad(sid)
		return
	_dq_put(sid, false)

func _dq_put(sid: int, on: bool) -> void:
	for i in range(_dq.size() - 1, -1, -1):
		if int((_dq[i] as Dictionary)["sid"]) == sid:
			_dq.remove_at(i)
	_dq.append({"sid": sid, "on": on, "men": _alive(sid), "i": 0})

func _drain_dormant() -> void:
	if _dq.is_empty():
		return
	var deadline: int = Time.get_ticks_usec() + int(maxf(_OptGA.horde_dormant_ms, 0.2) * 1000.0)
	while not _dq.is_empty():
		var e: Dictionary = _dq[0]
		var men: Array = e["men"]
		var i: int = int(e["i"])
		var on: bool = bool(e["on"])
		var sid: int = int(e["sid"])
		while i < men.size():
			var m = men[i]
			i += 1
			if not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			if on:
				_sleep_unit(m as Unit, sid)
			elif (m as Unit).dormant:
				(m as Unit).set_dormant(false)
			dormant_sliced += 1
			if (i & 7) == 0 and Time.get_ticks_usec() >= deadline:
				break
		e["i"] = i
		if i < men.size():
			return
		_dq.pop_front()
		if Time.get_ticks_usec() >= deadline:
			return

func _sleep_unit(u: Unit, sid: int) -> void:
	# Входящий из-за кромки (ТЗ 31.10.2026) засыпает, когда дойдёт
	if u.horde_entering:
		var sq: Variant = GameManager.squads.get(sid)
		if sq != null:
			(sq as Dictionary)["entry_sleep"] = true
		return
	if u.retreating:
		u.end_retreat(true)
	u.set_attack_target(null)
	if not u.dormant:
		u.set_dormant(true)

func _issue(o: Dictionary, budget: int) -> int:
	var sid: int = int(o["sid"])
	var k: String = o["k"]
	var used := 0
	if k == "pairs":
		var pairs: Array = o["pairs"]
		var i: int = int(o["i"])
		while i + 1 < pairs.size() and used < budget and not _issue_over(used):
			var u_raw = pairs[i]
			var t_raw = pairs[i + 1]
			i += 2
			if not is_instance_valid(u_raw) or not is_instance_valid(t_raw):
				continue
			var u := u_raw as Unit
			if u.is_dead() or (t_raw as Unit).is_dead():
				continue
			if u.dormant:
				u.set_dormant(false)
			if u.is_pig_boss() and u.is_withdrawing():
				continue           # отход полководца решает его мозг
			if u.retreating:
				u.end_retreat(true)
			# Уже бьёт живого бойца того же чужого отряда — холостой приказ
			if _OptGA.horde_order_damp and not u.retreating:
				var cur = u.attack_target
				if cur != null and is_instance_valid(cur) and cur is Unit and not (cur as Unit).is_dead() \
						and (cur as Unit).squad_id > 0 and (cur as Unit).squad_id == (t_raw as Unit).squad_id \
						and u.state == Unit.State.ATTACKING:
					men_damped += 1
					continue
			u.command_attack(t_raw as Node3D, true, true)
			used += 1
		o["i"] = i
		o["_done"] = i + 1 >= pairs.size()
		orders_issued += used
		return used
	var men: Array = o.get("_men", [])
	if int(o["i"]) == 0:
		men = _alive(sid)
		o["_men"] = men
		if k == "move":
			var goal: Vector3 = o["goal"]
			var c: Vector3 = _centre(sid)
			var course: Vector3 = (goal - c).normalized() if c.x != INF and goal.distance_to(c) > 0.1 else Vector3.FORWARD
			course.y = 0.0
			o["_slots"] = _set_horde_formation(sid, goal, men.size(), course)
	var node_raw = o.get("node")
	if k == "node" and not is_instance_valid(node_raw):
		o["_done"] = true
		return 0
	var j: int = int(o["i"])
	while j < men.size() and used < budget and not _issue_over(used):
		var m = men[j]
		j += 1
		if not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		var u2 := m as Unit
		if u2.dormant:
			u2.set_dormant(false)
		if u2.is_pig_boss() and u2.is_withdrawing():
			used += 1
			continue               # отход полководца решает его мозг
		if k == "move":
			var slots: Array = o["_slots"]
			var p: Vector3 = GameManager.land_target(slots[mini(j - 1, slots.size() - 1)])
			if bool(o["retreat"]):
				u2.begin_retreat()
				u2.command_move(p, false, Vector3.ZERO, true)
			else:
				if u2.retreating:
					u2.end_retreat(true)
				u2.command_move(p, false, Vector3.ZERO, false, false, bool(o["run"]))
		else:
			if u2.retreating:
				u2.end_retreat(true)
			u2.command_attack(node_raw as Node3D, true, false)
		used += 1
	o["i"] = j
	o["_done"] = j >= men.size()
	orders_issued += used
	return used
