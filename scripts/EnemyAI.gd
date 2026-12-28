extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ИИ ПРОТИВНИКА
## ═══════════════════════════════════════════════════════════════════════════
## Все НАСТРОЙКИ живут в scripts/ai_start_army_limit.gd — здесь только логика.
##
## Схема партии:
##   1. Старт как у игрока: замок + START_WORKERS рабочих, войск нет вовсе.
##   2. Экономика: рабочие добываются до WORKER_LIMIT, ставится барак, кузница.
##   3. Найм отрядов до SQUAD_LIMIT по каждому типу.
##   4. Пока лимит не набран: HOME_GUARD_PER_TYPE отрядов каждого типа стоят
##      у замка в стойке ЗАЩИТА, все излишки уходят драться к озеру.
##   5. Лимит набран → общая атака выбранной тактикой на базу игрока.
##   6. Победил у озера → двигается на базу. Потерял армию → снова с пункта 2.
##
## Файл намеренно без class_name: подключается через preload, поэтому не
## зависит от global_script_class_cache.cfg.

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _UCfg  := preload("res://scripts/unit_stats_config.gd")
const _FCfg  := preload("res://scripts/forge_config.gd")
const _OptEA := preload("res://scripts/perf_config.gd")

## Роли отряда
const ROLE_GUARD   := "guard"     # стоит у замка в обороне
const ROLE_FIELD   := "field"     # отправлен драться к озеру
const ROLE_ASSAULT := "assault"   # идёт на базу игрока
const ROLE_LINE    := "line"      # держит рубеж обороны (DEFENSIVE_MODE)
const ROLE_PATROL  := "patrol"    # ходит по своей территории (DEFENSIVE_MODE)
## ── ОТВОЕВАТЬ ЦЕНТР ────────────────────────────────────────────────────────
## Роль своя, а не ROLE_ASSAULT, и это не косметика: штурм идёт на БАЗУ игрока
## и в оборонительном режиме запрещён (его отсутствие проверяет qa_ai). Здесь
## же цель — ЦЕНТР КАРТЫ, то есть спорная земля, которую ИИ по замыслу и
## обязан держать. Разные цели — разные роли, иначе в отчёте не отличить одно
## от другого
const ROLE_RECAP   := "recap"     # общее наступление на центр карты
## ── ТАКТИЧЕСКИЕ РОЛИ, ПЕРЕБИВАЮЩИЕ ОПЕРАТИВНЫЕ ──────────────────────────────
## Роли выше отвечают на вопрос «где этому отряду быть по плану кампании».
## Три роли ниже отвечают на «что делать прямо сейчас» и назначаются ПОВЕРХ
## плана каждый такт (см. _tactical_overrides): обстановка меняется быстрее,
## чем план, и отряд, который вот-вот вырежут, не должен упрямо идти в свою
## точку на рубеже
const ROLE_FLANK   := "flank"     # мечники обходят строй и идут в тыл, к стрелкам
const ROLE_KITE    := "kite"      # лучники отходят за спину своей пехоты
const ROLE_RETREAT := "retreat"   # отряд выбит и уходит на восстановление в замок
# ── ГЛАВНЫЙ ЦИКЛ (спринт 17) ────────────────────────────────────────────────
const ROLE_MINE    := "mine"      # идёт захватывать рудник / держит его резервом
const ROLE_RAID    := "raid"      # рейд по экономике игрока (hit-and-run)
const ROLE_HUNT    := "hunt"      # вылазка на троллей ради опыта (RedAI)

## Тактический модуль сценария карты (13.09.2026): периметр у башен, группа
## на брод, глубокий строй у брода, вылазки на троллей, разведка 2:1
const _RedAI := preload("res://scripts/ai/RedAI.gd")
var red = _RedAI.new()
## Экономика v2 (ТЗ 30.10.2026, ручка ai_eco_v2): рынок, загоны, склады, кузница
const _RedEco := preload("res://scripts/ai/RedEconomy.gd")
var eco = _RedEco.new()
## Тактика (ТЗ 30.10.2026): перегруппировка после боя, корпус, клещи, опорные точки
const _RedTac := preload("res://scripts/ai/RedTactics.gd")
var tac = _RedTac.new()
## Марш волны штурма привалами (ТЗ 31.10.2026, ai_wave_stages)
const _RedMarch := preload("res://scripts/ai/RedMarch.gd")
var march = _RedMarch.new()
## Блок волны (ТЗ 20.11.2026, четвёртое письмо, п. 3, ручка red_front_block)
const _RedFront := preload("res://scripts/ai/RedFront.gd")
var front = _RedFront.new()
## Вторая и третья крепости у золотых рудников (ТЗ 05.11.2026, п. 7, ai_multi_castle)
const _RedCastles := preload("res://scripts/ai/RedCastles.gd")
var castles = _RedCastles.new()
## Макро-сценарий партии (ТЗ 13.11.2026, scripts/ai/RedScenario.gd): параметры
## и ворота поверх модулей; classic — прежнее поведение слово в слово
const _RedScn := preload("res://scripts/ai/RedScenario.gd")
var scn = _RedScn.new()
## Простой штаб (ТЗ 21.11.2026, ручка red_hq_simple): сбор → один [A] → удержание
const _RedHQ := preload("res://scripts/ai/RedHQ.gd")
var hq = _RedHQ.new()
## Штурм группами (сценарий «Атака»): сколько групп волны уже выпущено и когда
var scn_groups_out: int = 0
var _scn_group_t: float = -1.0e9
var scn_group_launches: int = 0
## Цель штурма волны: база игрока или деревня орды (сценарий «Атака»)
var scn_objective: String = "player"
var scn_waves: int = 0

# Строй отряда при выдаче приказа
const SQUAD_COLS    := 6
const SQUAD_SPACING := 0.58

## ── РАЗВЕДКА ФРОНТА ПРОТИВНИКА (см. _enemy_front_normal) ────────────────────
## В каком радиусе от точки приказа искать чужую линию. Меньше — и отряд не
## увидит фланг длинной шеренги; больше — и в замер полезут отряды, к которым
## он не идёт вовсе
const FRONT_SCAN_R := 45.0
## Потолок числа точек в замере. Главную ось облака определяют первые же
## десятки бойцов; обходить тысячу ради того же угла незачем
const FRONT_SCAN_MAX := 120
## Разнос отрядов ОДНОГО типа по фронту волны, метры
const SQUAD_LATERAL_STEP := 5.0
## Насколько далеко от замка встаёт гарнизон
const GUARD_RING := 12.0

var main: Node3D = null

## Отряды ИИ: [{"type": String, "members": Array, "role": String,
##              "target": Vector3, "issued": bool}]
var squads: Array = []

var _think_timer:  float = 0.0
var _peace_timer:  float = 0.0
var _peace_over:   bool  = false
var _wave_index:   int   = 0
var _tactic: Dictionary  = {}
var _lake_taken: bool    = false
## Волна уже вышла (собралась на точке сбора и получила приказ на атаку)
var _wave_out: bool      = false

## Собралась ли волна на точке сбора. Считается по центрам отрядов, а не по
## каждому бойцу: отряд приходит целиком, и его центр — честный ответ
func _mustered(field: Array, rally: Vector3) -> bool:
	if field.is_empty():
		return false
	var r2: float = _AICfg.MUSTER_RADIUS * _AICfg.MUSTER_RADIUS
	var at := 0
	for s in field:
		var c := _squad_centroid((s as Dictionary)["members"])
		if c == Vector3.ZERO:
			continue
		var dx: float = c.x - rally.x
		var dz: float = c.z - rally.z
		if dx * dx + dz * dz <= r2:
			at += 1
	return float(at) >= float(field.size()) * _AICfg.MUSTER_FRACTION

## Была ли у ИИ настоящая армия. Нужно для аварийного барака: на старте армия
## тоже равна нулю, и без этого флага ПЕРВЫЙ барак доставался бы бесплатно
var _had_army: bool      = false
## Счётчики ТЗ 27.10.2026 (разд. 4): слияний огрызков, походов на
## докомплектацию, удержаний волны — читают стенды
var regroup_merges: int = 0
var refill_trips: int = 0
var wave_holds: int = 0
## ── ПАМЯТЬ О ПИКЕ БАЗЫ (ТЗ 14.10.2026, п. 2) ───────────────────────────────
## Сколько рабочих и каких построек у ИИ БЫЛО — после потерь он нанимает и
## отстраивает до пика в приоритете, а не ждёт очереди обычного развития
var _peak_workers: int = 0
var _peak_bld: Dictionary = {}     # id → наибольшее число одновременно
var rebuilding: bool = false       # сейчас восстанавливается ключевая постройка (стенды)
var workers_short: bool = false    # бригада ниже цели — замок нанимает рабочих первыми
var worker_priority_hires: int = 0
var rebuild_sites: int = 0
## Диагностика для стенда QA — что ИИ сделал за последний тик
var last_action: String  = ""

func setup(p_main: Node3D) -> void:
	main = p_main
	red.ai = self
	eco.ai = self
	tac.ai = self
	march.ai = self
	castles.ai = self
	front.ai = self
	reset()
	# Сценарий выбирается ОДИН раз на партию — в начале, от зерна карты
	# (Main._ready уже прочёл зерно); загрузка сохранения ставит свой (force)
	var ws: Variant = main.get("world_seed") if main != null else null
	scn.pick(int(ws) if ws != null else 0)
	print(scn.log_line())

func reset() -> void:
	squads.clear()
	eco.reset()
	tac.reset()
	hq.reset()
	march.reset()
	castles.reset()
	_main_castle_ref = null
	_main_castle_had = false
	main_castle_moves = 0
	_think_timer = 0.0
	_peace_timer = 0.0
	_peace_over  = _Diff.ai_peace_seconds() <= 0.0
	_wave_index  = 0
	_tactic      = _AICfg.tactic_for_wave(0)
	_lake_taken  = false
	_wave_out    = false
	_home_pos    = Vector3.ZERO
	_had_army    = false
	_peak_workers = 0
	_peak_bld.clear()
	rebuilding = false
	workers_short = false
	worker_priority_hires = 0
	rebuild_sites = 0
	_patrol_phase = 0
	_patrol_timer = 0.0
	last_stand   = false
	recap_center = false
	last_action  = ""
	clock = 0.0
	raid_sid = 0
	_raid_since = 0.0
	_raid_last = -1.0e9
	raids_launched = 0
	raid_retreats = 0
	mine_sid = 0
	mines_captured = 0
	scn_groups_out = 0
	_scn_group_t = -1.0e9
	scn_group_launches = 0
	scn_objective = "player"
	scn_waves = 0

## ── СОСТОЯНИЕ ГЛАВНОГО ЦИКЛА (спринт 17) ────────────────────────────────────
var clock: float = 0.0
var raid_sid: int = 0
var _raid_since: float = 0.0
var _raid_last: float = -1.0e9
var raids_launched: int = 0
var raid_retreats: int = 0
var mine_sid: int = 0
var mines_captured: int = 0

## Шаг игровых часов (scripts/GameClockStep.gd, аудит 22.10.2026): часы и
## таймеры этого узла идут от Unit.game_ms(), а не от delta отрисовки —
## при просадке FPS мир замедляется, и сроки этого узла вместе с ним
var _gclk = preload("res://scripts/GameClockStep.gd").new()

## ── ЧЬЯ ЭТО СТОРОНА (ТЗ 05.12.2026, лобби на 4 слота) ───────────────────
## Один и тот же ИИ ведёт красного (FACTION_ENEMY, как было) и Компьютеры
## слотов 3–4 (FACTION_SIDE3/4). Умолчания — красный: без лобби ни одно
## число не меняется. set_side зовёт Main ДО setup
var my_f: int = 1   # Constants.FACTION_ENEMY
var my_ug: String = "enemy_units"
var my_bg: String = "enemy_buildings"
var _my_anchor: Vector3 = Vector3.INF

func set_side(f: int, anchor: Vector3) -> void:
	my_f = f
	my_ug = Constants.unit_group(f)
	my_bg = Constants.building_group(f)
	_my_anchor = anchor
	for c in [red, eco, tac, castles, hq]:
		if c != null:
			c.set("F", f)

## Якорь своей базы: у красного — ENEMY_BASE_ANCHOR (как было)
func my_anchor() -> Vector3:
	if _my_anchor.x != INF:
		return _my_anchor
	return main.ENEMY_BASE_ANCHOR

## Красный ли это (классическая сторона): у прочих нет своих рудника, пня,
## подкреплений и охраны — эти ветки красного им не положены
func is_red() -> bool:
	return my_f == 1

## ── КТО ВРАГ КРАСНОМУ (каркас лобби, ручка lobby_alliances) ───────────────
## По умолчанию — игрок (как было). Красный в одной команде с игроком (кооп):
## «враг» штаба — орда; сканы угроз, цели марша и база противника читают эти
## три поля вместо имён игрока. Обновляет _foe_refresh раз в кадр ИИ
var _foe_f: int = 0
var _foe_ug: String = "player_units"
var _foe_bg: String = "player_buildings"

func _foe_refresh() -> void:
	var f: int = Constants.FACTION_GOBLIN if GameManager.red_allied_with_player() else 0
	# Лобби на 4 слота: враг — ближайшая по базе живая людская сторона другой
	# команды; таких нет — орда. Красный без сторон слотов — как было
	if not Constants.extra_sides.is_empty():
		f = GameManager.ai_foe_of(my_f, my_anchor())
	if f == _foe_f:
		return
	_foe_f = f
	_foe_ug = Constants.unit_group(f)
	_foe_bg = Constants.building_group(f)

func _process(delta: float) -> void:
	_foe_refresh()
	# Часы подсистемы (perf_config.sys_meter, qa_bigstand): одна проверка bool
	if not _OptEA.sys_meter:
		_process_timed(delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_process_timed(delta)
	_OptEA.sys_add("red_ai", Time.get_ticks_usec() - _sys_t0)

func _process_timed(delta: float) -> void:
	delta = _gclk.step()   # игровое время вместо delta отрисовки (GameClockStep)
	if main == null:
		return
	clock += delta
	if not _peace_over:
		_peace_timer += delta
		if _peace_timer >= _Diff.ai_peace_seconds():
			_peace_over = true
	# Смена патрульной точки идёт по СВОЕМУ таймеру, а не по такту размышления:
	# иначе патруль перескакивал бы на новую дугу каждые THINK_INTERVAL секунд
	# и никуда не доходил
	_patrol_timer += delta
	if _patrol_timer >= _AICfg.PATROL_DWELL:
		_patrol_timer = 0.0
		_patrol_phase += 1
	# Недоразобранные планы прошлого кадра (ai_apply_slice) — до раздачи
	if _ap_i < _ap_list.size():
		_apply_step(true)
	# Недоразданные приказы прошлого такта — по порции за кадр (см. _drain_orders)
	_drain_orders()
	if _OptEA.red_hq_simple and hq.ai != null:
		hq.drain()                # марши штаба — по отряду за кадр (red_hq_slice)
	# Продолжение такта, начатого прошлым кадром (ai_think_split)
	if _tk_stage == 1:
		_tk_stage = 2
		_tick_b()
		return
	if _tk_stage == 2:
		_tk_stage = 0
		_tk_stage_split = true
		_tick_c()
		_tk_stage_split = false
		return
	_think_timer += delta
	if _think_timer < _AICfg.THINK_INTERVAL:
		return
	_think_timer = 0.0
	if _tick_a():
		_tk_stage = 1
	return
	tick()

# ─────────────────────────────────────────────────────────────────────────────
# ОДИН ТАКТ РАЗМЫШЛЕНИЯ
# ─────────────────────────────────────────────────────────────────────────────
func tick() -> void:
	if _tick_a():
		_tick_b()
		_tick_c()

## ── ТАКТ ПО ЧАСТЯМ НА СОСЕДНИХ КАДРАХ (ТЗ 13.11.2026, аудит «спама», ручка
## ai_think_split) ────────────────────────────────────────────────────────────
## Зонд qa_red_scenarios/Probe: такт размышления целиком ложился в ОДИН кадр
## раз в THINK_INTERVAL — 20-50 мс (экономика с поиском ресурса рабочим до
## 12 мс, раскладка ролей и планы отрядов до 17, стройка, тактика) — это и есть
## «микролаг раз в две секунды». Решения те же и в том же порядке, только
## части идут кадрами N, N+1, N+2: A — снимок, отряды, награды, рабочие;
## B — стройка, хозяйство, крепости; C — найм, удары, роли и приказы.
## Стенды, зовущие tick() руками, получают весь такт сразу, как прежде
var _tk_castle: Castle = null
var _tk_stage: int = 0
var _tk_stage_split: bool = false

func _tick_a() -> bool:
	var _sys_t: int = 0
	last_action = ""
	# Снимок зданий игрока на весь такт: дальше его читает _nearest_player_target
	# вместо копирования группы на каждый запрос
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_refresh_target_cache()
	if _OptEA.sys_meter: _OptEA.sys_add("ai_refresh_target_cache", Time.get_ticks_usec() - _sys_t)
	var castle: Castle = _find_castle()
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_regroup()                    # разложить новых бойцов по отрядам
	if _OptEA.sys_meter: _OptEA.sys_add("ai_regroup", Time.get_ticks_usec() - _sys_t)
	if army_size() >= _AICfg.ARMY_LOST_THRESHOLD:
		_had_army = true           # с этого момента аварийный барак разрешён
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_auto_veteran()               # награды за ранг разбираются сами
	if _OptEA.sys_meter: _OptEA.sys_add("ai_auto_veteran", Time.get_ticks_usec() - _sys_t)
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_economy(castle)              # рабочие: добыча и найм
	if _OptEA.sys_meter: _OptEA.sys_add("ai_economy", Time.get_ticks_usec() - _sys_t)
	if castle == null:
		# ── ЗАМОК ПАЛ ────────────────────────────────────────────────────────
		# Раньше такт просто заканчивался здесь: ИИ переставал отдавать приказы
		# ВООБЩЕ. Отряды замирали там, где их застало падение крепости, а те,
		# кого уже отправили в гарнизон, шли к воротам, которых больше нет.
		_no_castle()
		_tk_castle = null
		return false
	_home_pos = castle.global_position
	_scenario_boost()
	_tk_castle = castle
	return true

func _tick_castle() -> Castle:
	if _tk_castle == null or not is_instance_valid(_tk_castle) or _tk_castle.is_dead():
		return null
	return _tk_castle

func _tick_b() -> void:
	var _sys_t: int = 0
	var castle: Castle = _tick_castle()
	if castle == null:
		return
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_construction(castle)         # барак, кузница, улучшения
	if _OptEA.sys_meter: _OptEA.sys_add("ai_construction", Time.get_ticks_usec() - _sys_t)
	if eco.on():
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		eco.tick(castle)          # фермеры, рынок, кузница (RedEconomy)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_eco_tick", Time.get_ticks_usec() - _sys_t)
	if castles.on():
		castles.tick(castle)          # укрепление и баллисты вышек новых крепостей (RedCastles)

## ── СОСТАВ МЕЖДУ ЧАСТЯМИ ТАКТА (ai_think_split) ─────────────────────────────
## _regroup чистит павших в части A, а часть C идёт двумя кадрами позже: за это
## время бойцы гибнут, и (m as Node3D) в _order_course бросал «cast a freed
## object» (зонд qa_red_scenarios/Probe, 44 раза за 7 минут) — в релизе такое
## уже было 0xc0000005. Здесь — только снять павших и освобождённых (СЫРАЯ
## ссылка, правило 5) и опустевшие отряды; раскладку делает следующий _regroup.
## Снимок целей игрока обновляется тем же поводом
func _prune_between_stages() -> void:
	var kept: Array = []
	for s in squads:
		var sq: Dictionary = s
		var mem: Array = sq["members"]
		var dirty := false
		for m in mem:
			if not is_instance_valid(m) or (m as Unit).is_dead():
				dirty = true
				break
		if dirty:
			var alive: Array = []
			for m2 in mem:
				if is_instance_valid(m2) and not (m2 as Unit).is_dead():
					alive.append(m2)
			sq["members"] = alive
			mem = alive
		if not mem.is_empty():
			kept.append(sq)
	squads = kept
	_refresh_target_cache()

func _tick_c() -> void:
	var _sys_t: int = 0
	var castle: Castle = _tick_castle()
	if castle == null:
		return
	if _tk_stage_split:
		_prune_between_stages()
	if _OptEA.red_hq_simple:
		if hq.ai == null:
			hq.ai = self
		if _peace_over and clock >= _eco_until():
			_train_army(castle)
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		# Перемирие партии длиннее мира красного (900 против 600 с): до его
		# конца штаб только собирает войско — ни [A], ни соседей в бой, ни
		# форпостов на чужое (ТЗ 02.12.2026, п. 4, ручка truce_red_calm)
		var hq_peace: bool = not _peace_over \
			or (_OptEA.truce_red_calm and _OptEA.truce_strict and GameManager.truce_active())
		hq.tick(castle, hq_peace)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_hq", Time.get_ticks_usec() - _sys_t)
		return
	if not _peace_over:
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		_hold_everyone_home(castle)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_hold_everyone_home", Time.get_ticks_usec() - _sys_t)
		return
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	# Сценарий «Защита»: первые eco_until — чистая экономика, армия не нанимается
	if clock >= _eco_until():
		_train_army(castle)
	if _OptEA.sys_meter: _OptEA.sys_add("ai_train_army", Time.get_ticks_usec() - _sys_t)
	# ── ПОДКРЕПЛЕНИЕ И ОТВЕТНЫЙ УДАР (ТЗ 19.09.2026-3, п. 2) ────────────────
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_tick_reinforcement()
	if _OptEA.sys_meter: _OptEA.sys_add("ai_tick_reinforcement", Time.get_ticks_usec() - _sys_t)
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	tac.tick()                    # отметки боя, сбор после боя, сигнал корпусу (RedTactics)
	if _OptEA.sys_meter: _OptEA.sys_add("ai_tac_tick", Time.get_ticks_usec() - _sys_t)
	if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
	_update_retaliation()
	if _OptEA.sys_meter: _OptEA.sys_add("ai_update_retaliation", Time.get_ticks_usec() - _sys_t)
	if retaliation_active():
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		_command_retaliation(castle)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_command_retaliation", Time.get_ticks_usec() - _sys_t)
		return
	# ── ГЕНЕРАЛЬНЫЙ ШТУРМ С 35-й МИНУТЫ (спринт 17) ─────────────────────────
	# Оборонительный режим держит центр и рудники; когда часы перевалили
	# AI_ASSAULT_AT_SEC и лимит армии набран — волна на базу игрока
	if _AICfg.DEFENSIVE_MODE and not _assault_time():
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		_command_squads_defensive(castle)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_command_squads_defensive", Time.get_ticks_usec() - _sys_t)
	else:
		if _OptEA.sys_meter: _sys_t = Time.get_ticks_usec()
		_command_squads(castle)
		if _OptEA.sys_meter: _OptEA.sys_add("ai_command_squads", Time.get_ticks_usec() - _sys_t)

func _assault_time() -> bool:
	# Час штурма — от сценария (classic — AI_ASSAULT_AT_SEC; «Защита» — никогда)
	var at: float = scn.assault_at()
	if at < 0.0 or clock < at:
		return false
	if not _OptEA.red_no_army_swing:
		return army_ready() or _wave_out
	# ── БЕЗ КАЧЕЛИ (ТЗ 21.11.2026, red_no_army_swing): защёлка режима армии ──
	# Трасса save_1: после часа штурма «рубеж ↔ сбор волны» решал порог
	# army_ready (31 из 34 отрядов) каждый такт — потерял отряд → рубеж, нанял →
	# сбор, вся армия ходила на 170-180 м туда-сюда через 11-18 с. Теперь в
	# волну — при наборе, назад на рубеж — только когда армия ниже
	# RED_ASSAULT_KEEP_FRAC порога (волна разбита); в режиме не меньше RED_MODE_MIN_SEC
	var want: bool
	if _asl_on:
		want = _wave_out or squads.size() >= _assault_keep_n()
	else:
		want = army_ready() or _wave_out
	if want != _asl_on and clock - _asl_at >= _AICfg.RED_MODE_MIN_SEC:
		_asl_on = want
		_asl_at = clock
		army_mode_switches += 1
		last_action += "|режим армии: %s" % ("волна" if want else "рубеж")
	return _asl_on

## Защёлка режима армии (red_no_army_swing)
var _asl_on: bool = false
var _asl_at: float = -1.0e9
var army_mode_switches: int = 0

## Сколько отрядов держит армию в режиме волны: доля порога набора
func _assault_keep_n() -> int:
	var total: int = 0
	for t in _AICfg.combat_types():
		total += _Diff.ai_squad_limit(String(t))
	var frac: float = scn.assault_frac() if _OptEA.ai_assault_fraction else 1.0
	return int(ceil(float(total) * frac * _AICfg.RED_ASSAULT_KEEP_FRAC))

## Стартовый буст склада сценария: один раз за партию, в первом такте с крепостью
## (стартовый банк к этому часу уже выдан). Сохранение ставит boost_done
func _scenario_boost() -> void:
	if scn.boost_done:
		return
	scn.boost_done = true
	var k: float = scn.start_bonus()
	if k <= 0.0:
		return
	for res in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
			Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		var have: float = ResourceManager.get_amount(my_f, int(res))
		ResourceManager.set_amount(my_f, int(res), have * (1.0 + k))
	last_action += "|сценарий %s: стартовый склад +%d%%" % [scn.title(), int(k * 100.0)]

# ═════════════════════════════════════════════════════════════════════════════
# ОТВЕТНЫЙ УДАР (TOTAL_RETALIATION) И ПОДКРЕПЛЕНИЕ — ТЗ 19.09.2026-3, п. 2
# ═════════════════════════════════════════════════════════════════════════════
## Потери стороны считает GameManager.note_loss (из Unit._die); здесь — только
## сравнение счётчика с отметкой прошлого удара раз в такт. Пока удар идёт,
## ВСЯ полевая армия (все роли, кроме отхода разбитых) получает ROLE_ASSAULT
## к источнику потерь — точке последнего убийцы, — а без неё к базе игрока:
## это ATTACK-MOVE, по дороге отряды дерутся авто-агро и перехватом марша.
## Охрана крепости (HomeGuard) в удар не идёт: она и есть DEFEND_BASE
var retaliation_until: float = -1.0
var retaliation_target: Vector3 = Vector3.ZERO
## Замороженный курс ответного удара (red_retal_stable)
var _retal_course: Vector3 = Vector3.ZERO
var retaliations: int = 0
var retaliation_refusals: int = 0

## ── ОХРАНА В ДОЛГ (ТЗ 29.09.2026, п. 1) ──────────────────────────────────
var _lent_sids: Array = []
var retaliation_lent: int = 0
func _guard() -> Node:
	if main == null or not is_red():
		return null
	var g = main.get("enemy_guard")
	return g if g != null and is_instance_valid(g) and g.has_method("lend") else null

func _guard_lendable() -> int:
	var g := _guard()
	return int(g.lendable(_AICfg.RETALIATION_LEND_MIN_LEVEL)) if g != null else 0

## Бойцы охраны, которые пойдут в долг, — для сравнения силы у цели
func _lend_pending_men() -> Array:
	var out: Array = []
	var g := _guard()
	if g == null:
		return out
	for s in g.squads:
		var sid: int = int(s["sid"])
		if int(s.get("level", 0)) >= _AICfg.RETALIATION_LEND_MIN_LEVEL and g.is_asleep(sid):
			out.append(GameManager.squad_members(sid).size())
	return out

func _lend_for_retaliation() -> void:
	var g := _guard()
	if g == null:
		return
	var field := 0
	for s in squads:
		if String((s as Dictionary)["role"]) != ROLE_RETREAT:
			field += 1
	var need: int = maxi(_AICfg.RETALIATION_MIN_SQUADS - field, 0)
	if need <= 0:
		return
	_lent_sids = g.lend(need, _AICfg.RETALIATION_LEND_MIN_LEVEL)
	retaliation_lent += _lent_sids.size()
	# В записи армии — сразу, не дожидаясь такта: удар раздаётся ниже
	_regroup()

func _return_lent() -> void:
	if _lent_sids.is_empty():
		return
	var g := _guard()
	if g != null:
		g.take_back()
	_lent_sids.clear()
	_regroup()

## Почему удар сейчас не идёт; пустая строка — можно. Защита крепости
## (источник потерь у дома) — без проверки силы
func _retaliation_refusal(target: Vector3) -> String:
	var field := 0
	var men := 0
	for s in squads:
		var sq: Dictionary = s
		if String(sq["role"]) == ROLE_RETREAT:
			continue
		field += 1
		men += (sq["members"] as Array).size()
	# ── ПОРЯДОК ПРОВЕРОК (ТЗ 29.09.2026, п. 1) ─────────────────────────────
	# Защита своей крепости — БЕЗ проверки силы, и прежде счёта полевых: раньше
	# «полевых 0 < 8» отвергал и удар у собственного дома, вопреки шапке
	# spawn_config. Нечем бить вовсе (ни полевых, ни охраны в долг) — отказ
	var lend_ok: int = _guard_lendable()
	if _home_pos != Vector3.ZERO and target.distance_to(_home_pos) <= _AICfg.RETALIATION_HOME_R:
		return "" if field + lend_ok > 0 else "нечем бить: полевых 0, охраны в долг 0"
	# Полевых мало — добираем спящей охраной линий и периметра (одалживается
	# при начале удара, возвращается по его концу)
	if field + lend_ok < _AICfg.RETALIATION_MIN_SQUADS:
		return "полевых отрядов %d (+охраны в долг %d) < %d" % [field, lend_ok, _AICfg.RETALIATION_MIN_SQUADS]
	for sid_l in _lend_pending_men():
		men += int(sid_l)
	var foes: int = GameManager.unit_grid.enemy_count(target, _AICfg.RETALIATION_SCAN_R, my_f)
	if float(men) < float(foes) * _AICfg.RETALIATION_ADVANTAGE:
		return "в поле %d против %d у цели" % [men, foes]
	return ""
var _retal_next_ok: float = 0.0
## Ответный удар до часа штурма не идёт ближе стольких метров к крепости игрока
const RETAL_BASE_R := 110.0
var _retal_mark: int = 0

func retaliation_active() -> bool:
	return retaliation_until >= 0.0 and clock < retaliation_until

func _update_retaliation() -> void:
	var lost: int = GameManager.losses_of(my_f)
	if retaliation_until >= 0.0 and clock >= retaliation_until:
		retaliation_until = -1.0
		_retal_mark = lost
		_return_lent()
		# Удар кончился — планы переиздать: отряды стоят на чужой земле
		for s in squads:
			(s as Dictionary)["issued"] = false
			(s as Dictionary)["_fresh_why"] = "конец ответного удара"
		last_action += "|ответный удар окончен"
	if retaliation_until >= 0.0 or clock < _retal_next_ok:
		return
	# Волна уже вышла (red_no_army_swing): ответный удар её не срывает
	if _OptEA.red_no_army_swing and _asl_on:
		return
	if lost - _retal_mark < _AICfg.RETALIATION_LOSSES:
		return
	var src: Variant = GameManager.last_loss_from.get(my_f)
	var target: Vector3 = _player_base_pos()
	if src != null and (src as Vector3) != Vector3.ZERO:
		target = src
	if target == Vector3.ZERO:
		return
	# ── УМНЫЙ УДАР (аудит партий 19.09.2026): не по откату, а по силе ───────
	# Счёт потерь при отказе не сбрасывается — как только сила есть, удар идёт
	# ── ДО ЧАСА ШТУРМА БАЗУ ИГРОКА НЕ ТРОГАЕМ (ТЗ 04.11.2026) ───────────
	# «Полномасштабные штурмы игрока — после 30-й минуты»: ответный удар
	# отвечает в поле, а к крепости игрока раньше AI_ASSAULT_AT_SEC не идёт
	# ── СЦЕНАРИЙ «ЗАЩИТА»: ответ только у подножия своей базы ──────────────
	var reach: float = scn.retal_reach()
	if reach > 0.0 and _home_pos != Vector3.ZERO \
			and Vector2(target.x - _home_pos.x, target.z - _home_pos.z).length() > reach:
		_retal_next_ok = clock + _AICfg.RETALIATION_RECHECK_SEC
		retaliation_refusals += 1
		last_action += "|ответный удар отложен: сценарий %s, цель дальше %.0f м от крепости" % [scn.title(), reach]
		return
	var assault_at: float = scn.assault_at()
	if _OptEA.truce_strict and (assault_at < 0.0 or clock < assault_at):
		var pb: Vector3 = _player_base_pos()
		if pb != Vector3.ZERO and Vector2(target.x - pb.x, target.z - pb.z).length() < RETAL_BASE_R:
			_retal_next_ok = clock + _AICfg.RETALIATION_RECHECK_SEC
			retaliation_refusals += 1
			last_action += "|ответный удар отложен: база игрока до часа штурма"
			return
	var why: String = _retaliation_refusal(target)
	if why != "":
		_retal_next_ok = clock + _AICfg.RETALIATION_RECHECK_SEC
		retaliation_refusals += 1
		last_action += "|ответный удар отложен: " + why
		GameManager.tm_event("red_retaliation_skip", {"why": why, "lost": lost - _retal_mark})
		return
	_lend_for_retaliation()
	GameManager.tm_event("red_retaliation", {"lost": lost - _retal_mark, "at": [snappedf(target.x, 0.1), snappedf(target.z, 0.1)],
		"lent": _lent_sids.size()})
	retaliation_until = clock + _AICfg.RETALIATION_SEC
	_retal_next_ok = retaliation_until + _AICfg.RETALIATION_COOLDOWN_SEC
	_retal_mark = lost
	retaliation_target = target
	_retal_course = Vector3.ZERO
	retaliations += 1
	last_action += "|ОТВЕТНЫЙ УДАР: потеряно %d, вся армия на %s" % [lost, str(target.round())]

## Раскладка удара: фронт поперёк оси «армия → цель», отряды одного рода
## разведены шагом ширины отряда (та же арифметика, что у волны штурма)
func _command_retaliation(_castle: Castle) -> void:
	var target: Vector3 = retaliation_target
	var pool: Array = []
	for s in squads:
		if String((s as Dictionary)["role"]) != ROLE_RETREAT:
			pool.append(s)
	if pool.is_empty():
		_apply_orders()
		return
	var wave_c := _field_centroid(pool)
	var course := target - (wave_c if wave_c != Vector3.ZERO else _home_pos)
	course.y = 0.0
	if course.length() < 0.01:
		course = Vector3.FORWARD
	course = course.normalized()
	# ── УДАР БЕЗ ДРЕЙФА МЕСТ (ТЗ 21.11.2026, red_retal_stable): курс — с
	# гистерезисом, место внутри рода — по близости к прежнему (_stable_match),
	# а не порядковый номер: гибель/отход одного отряда не сдвигает соседей
	if _OptEA.red_retal_stable:
		if _retal_course != Vector3.ZERO and _retal_course.dot(course) >= cos(deg_to_rad(_AICfg.RED_RETAL_TURN_DEG)):
			course = _retal_course
		else:
			_retal_course = course
	var right := Vector3(-course.z, 0.0, course.x)
	var per_type_total: Dictionary = {}
	for s in pool:
		var uid: String = String((s as Dictionary)["type"])
		per_type_total[uid] = int(per_type_total.get(uid, 0)) + 1
	var slot_of: Dictionary = {}
	if _OptEA.red_retal_stable:
		var by_t: Dictionary = {}
		for pi0 in range(pool.size()):
			var u0: String = String((pool[pi0] as Dictionary)["type"])
			if not by_t.has(u0):
				by_t[u0] = []
			(by_t[u0] as Array).append(pi0)
		for u1 in by_t:
			var gi: Array = by_t[u1]
			var grp: Array = []
			for k0 in gi:
				grp.append(pool[int(k0)])
			var n1: int = grp.size()
			var pts: Array = []
			for k1 in range(n1):
				var sd: float = -1.0 if k1 % 2 == 0 else 1.0
				var o1 := _AICfg.tactic_offset(_tactic, String(u1), course, sd)
				var ce: float = float(k1) - float(n1 - 1) * 0.5
				o1 += right * (ce * maxf(SQUAD_LATERAL_STEP, _screen_step_for(String(u1))))
				pts.append(GameManager.land_target(target + o1))
			var mt: PackedInt32Array = _stable_match(grp, pts, ROLE_ASSAULT)
			for a1 in range(n1):
				slot_of[int(gi[a1])] = mt[a1]
	var per_type_idx: Dictionary = {}
	var pidx: int = -1
	for s in pool:
		pidx += 1
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var i: int = int(per_type_idx.get(uid, 0))
		per_type_idx[uid] = i + 1
		if slot_of.has(pidx) and int(slot_of[pidx]) >= 0:
			i = int(slot_of[pidx])
		var n: int = int(per_type_total[uid])
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var off := _AICfg.tactic_offset(_tactic, uid, course, side)
		var centered: float = float(i) - float(n - 1) * 0.5
		off += right * (centered * maxf(SQUAD_LATERAL_STEP, _screen_step_for(uid)))
		_keep_settled = true
		_set_role(sq, ROLE_ASSAULT, GameManager.land_target(target + off))
		_keep_settled = false
	_apply_orders()

## Одноразовое подкрепление на REINFORCE_AT_SEC часов ИИ: ставит Main
## (spawn_ai_reinforcements), отряды уходят под охрану крепости
var reinforced: bool = false
var reinforced_squads: int = 0

func _tick_reinforcement() -> void:
	if reinforced or clock < _AICfg.REINFORCE_AT_SEC:
		return
	reinforced = true
	if main != null and is_red() and main.has_method("spawn_ai_reinforcements"):
		reinforced_squads = int(main.spawn_ai_reinforcements())
		last_action += "|подкрепление: %d отрядов" % reinforced_squads

# ─────────────────────────────────────────────────────────────────────────────
# ВЕТЕРАНСКИЕ НАГРАДЫ ИИ
# Отряд игрока получает окно выбора в интерфейсе; у ИИ интерфейса нет, и без
# этого его награды копились неразобранными — при равных числах в конфиге
# игрок получал преимущество просто потому, что ему есть куда нажать.
# Выбор идёт по списку предпочтений из конфига, а не случайно: поведение
# воспроизводимо и его видно в отчёте стенда.
# ─────────────────────────────────────────────────────────────────────────────
func _auto_veteran() -> void:
	if not _AICfg.AI_AUTO_VETERAN:
		return
	# squads_of_faction возвращает ЗАПИСИ отряда, а не идентификаторы —
	# номер лежит в поле "id"
	for s in GameManager.squads_of_faction(my_f):
		var rec: Dictionary = s
		var sid: int = int(rec.get("id", 0))
		if sid <= 0:
			continue
		var unit_type: String = String(rec.get("type", ""))
		# Пока есть неразобранные уровни — берём по одному за такт-проход
		while GameManager.squad_pending(sid) > 0:
			var lvl: int = GameManager.squad_choosing_level(sid)
			var choices: Array = _UCfg.veteran_choices(unit_type, lvl)
			if choices.is_empty():
				break
			var pick := 0
			for want in _AICfg.AI_VETERAN_PREFERENCE:
				var found := -1
				for i in range(choices.size()):
					if String((choices[i] as Dictionary).get("stat", "")) == String(want):
						found = i
						break
				if found >= 0:
					pick = found
					break
			if not GameManager.apply_veteran_choice(sid, pick):
				break
			last_action += "|награда отряду %d (%s)" % [sid,
				String((choices[pick] as Dictionary).get("stat", "?"))]

# ─────────────────────────────────────────────────────────────────────────────
# ОТРЯДЫ: сборка из свежих бойцов, чистка выбитых
# ─────────────────────────────────────────────────────────────────────────────

## Живые боевые юниты ИИ, ещё не попавшие ни в один отряд, распределяются
## по неполным отрядам своего типа; не хватило места — заводится новый отряд.
## Бойцы выходят из ворот по порядку, поэтому отряд собирается связным.
func _regroup() -> void:
	# 1) выбитых — вон, пустые отряды — расформировать
	var kept: Array = []
	for s in squads:
		var sq: Dictionary = s
		var alive: Array = []
		for m in sq["members"]:
			# ГАРНИЗОННЫЕ ВЫБЫВАЮТ ИЗ СОСТАВА НАРАВНЕ С УБИТЫМИ. Отряд, ушедший
			# в замок на восстановление, физически ещё жив, но с карты снят
			# (Castle.absorb_unit гасит его и выводит из отрисовки) — оставь его
			# в составе, и ИИ вечно числил бы роль «отход», раздавал бы посты
			# невидимкам и не набирал бы замену. Вернувшихся из замка подберёт
			# шаг 3 этой же функции, как обычное пополнение
			if is_instance_valid(m) and not m.is_dead() and not (m as Unit).garrisoned \
					and not GameManager.squad_is_home_guard((m as Unit).squad_id):
				# Охрана (в т. ч. одолженная и вернувшаяся, HomeGuard.take_back) —
				# не армия: её ведёт HomeGuard
				alive.append(m)
		if alive.is_empty():
			continue
		sq["members"] = alive
		kept.append(sq)
	squads = kept

	# 2) кто уже в отряде
	var assigned: Dictionary = {}
	for s in squads:
		var sq: Dictionary = s
		for m in sq["members"]:
			assigned[(m as Node).get_instance_id()] = true

	# 3) новобранцев — в отряды.
	# ОТРЯД РЕЕСТРА НЕ РВЁТСЯ (ТЗ 27.10.2026, разд. 4, ручка ai_regroup_whole).
	# Партия из бараков и отряд, выпущенный замком после лечения, — ОДИН отряд
	# реестра (одно знамя, одна разметка, одна медиана сплочённости). Прежняя
	# поштучная раздача «в первую неполную группу своего типа» разносила одно
	# знамя по двум группам ИИ с разными постами: обе половины стояли «на
	# своих местах» в 20 м друг от друга (телеметрия 27.10: 142 разрыва
	# IDLE/IDLE у красного из 541), а подзыв сплочённости и пост группы
	# перетягивали меньшую половину туда-сюда. Теперь бойцы собираются по
	# squad_id реестра: целиком в группу, где их отряд уже есть; огрызок
	# меньше половины штата — в неполную группу своего рода РЯДОМ
	# (REGROUP_JOIN_R) с переводом в её отряд реестра; иначе — своя группа
	var by_sid: Dictionary = {}
	var loose: Array = []
	for n in main.get_tree().get_nodes_in_group(my_ug):
		if not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u is Worker or u.is_dead() or u.garrisoned:
			continue
		if assigned.has(u.get_instance_id()):
			continue
		# ОХРАНА КРЕПОСТИ — НЕ АРМИЯ (15.09.2026): её ведёт HomeGuard, а
		# роль от этого цикла (пост, заслон, рейд) сорвала бы её с места
		if GameManager.squad_is_home_guard(u.squad_id):
			continue
		# Свои стрелки крыши (roof_upgrade) — часть постройки, не армия
		if GameManager.squad_is_roof(u.squad_id):
			continue
		if _OptEA.ai_regroup_whole and u.squad_id > 0:
			var lst: Variant = by_sid.get(u.squad_id)
			if lst == null:
				lst = []
				by_sid[u.squad_id] = lst
			(lst as Array).append(u)
		else:
			loose.append(u)
	for sid_v in by_sid:
		var grp: Array = by_sid[sid_v]
		var uid0: String = (grp[0] as Unit).stat_id
		var want0: int = _UCfg.squad_size(uid0)
		var host: Dictionary = {}
		for s in squads:
			var sq: Dictionary = s
			if String(sq["type"]) != uid0:
				continue
			for m in sq["members"]:
				if is_instance_valid(m) and (m as Unit).squad_id == int(sid_v):
					host = sq
					break
			if not host.is_empty():
				break
		if host.is_empty() and grp.size() * 2 < want0:
			var gc: Vector3 = _squad_centroid(grp)
			var jr2: float = _AICfg.REGROUP_JOIN_R * _AICfg.REGROUP_JOIN_R
			for s in squads:
				var sq: Dictionary = s
				if String(sq["type"]) != uid0:
					continue
				var mem: Array = sq["members"]
				if mem.size() + grp.size() > want0 or mem.is_empty():
					continue
				var hc: Vector3 = _squad_centroid(mem)
				if (hc.x - gc.x) * (hc.x - gc.x) + (hc.z - gc.z) * (hc.z - gc.z) > jr2:
					continue
				host = sq
				break
			if not host.is_empty():
				# Огрызок вливается в отряд реестра группы: одно знамя
				var host_sid: int = _sid_of(host)
				if host_sid > 0:
					for u2 in grp:
						GameManager.add_to_squad(host_sid, u2)
					regroup_merges += 1
		if host.is_empty():
			squads.append({
				"type": uid0, "members": grp.duplicate(), "role": ROLE_GUARD,
				"target": (grp[0] as Unit).global_position, "issued": false,
				"flank_side": squad_count(uid0) % 2,
				"flank_close": false,
				"peak": 0,
			})
		else:
			(host["members"] as Array).append_array(grp)
			host["issued"] = false
			host["_fresh_why"] = "влился огрызок"
	for u in loose:
		var uid: String = u.stat_id
		var want: int = _UCfg.squad_size(uid)
		var placed := false
		for s in squads:
			var sq: Dictionary = s
			if String(sq["type"]) != uid:
				continue
			if (sq["members"] as Array).size() >= want:
				continue
			(sq["members"] as Array).append(u)
			sq["issued"] = false     # состав изменился — приказ переиздать
			sq["_fresh_why"] = "влился одиночка"
			placed = true
			break
		if not placed:
			squads.append({
				"type": uid, "members": [u], "role": ROLE_GUARD,
				"target": u.global_position, "issued": false,
				# Сторона обхода закрепляется за отрядом ОДИН РАЗ, при рождении.
				# Считай её каждый такт — два отряда мечников менялись бы краями
				# и топтались бы на месте вместо обхода (см. _try_flank)
				"flank_side": squad_count(uid) % 2,
				"flank_close": false,
				"peak": 0,
			})

	# 4) ПИК ЧИСЛЕННОСТИ — ЗНАМЕНАТЕЛЬ БОЕСПОСОБНОСТИ (см. _squad_strength).
	# Считается ПОСЛЕ добора новобранцев, а не в первом проходе: отряд, собранный
	# только что, в первом проходе ещё не существовал, и его пик остался бы
	# единицей до следующего такта. Практическая цена такой задержки — не
	# косметика: возьми отряд потери в это самое окно, и пик записался бы уже
	# УМЕНЬШЕННЫМ, то есть разгромленный отряд навсегда считался бы целым и
	# никогда не ушёл бы на восстановление. Стенд поймал это как «боеспособность
	# 60.00» у только что собранных шестидесяти копейщиков.
	# Пик только растёт: отряд обязан помнить, каким он был
	for s in squads:
		var sq2: Dictionary = s
		sq2["peak"] = maxi(int(sq2.get("peak", 0)), (sq2["members"] as Array).size())

## Сколько отрядов данного типа существует
func squad_count(unit_id: String) -> int:
	var n := 0
	for s in squads:
		if String((s as Dictionary)["type"]) == unit_id:
			n += 1
	return n

## Все боевые юниты ИИ в отрядах
func army_size() -> int:
	var n := 0
	for s in squads:
		n += ((s as Dictionary)["members"] as Array).size()
	return n

## Лимит набран по ВСЕМ типам — можно идти в общую атаку
func army_ready() -> bool:
	if squads.is_empty():
		return false
	# ШТУРМ ПО ДОЛЕ АРМИИ (ТЗ 27.10.2026, разд. 2, ручка ai_assault_fraction):
	# ждать последнего отряда последнего рода при лимите 29 значило бы ждать
	# до часа игры — волна идёт с ASSAULT_READY_FRACTION суммарного лимита
	if _OptEA.ai_assault_fraction:
		var total: int = 0
		for t in _AICfg.combat_types():
			total += _Diff.ai_squad_limit(String(t))
		return squads.size() >= int(ceil(float(total) * scn.assault_frac()))
	for t in _AICfg.combat_types():
		var uid: String = String(t)
		if squad_count(uid) < _Diff.ai_squad_limit(uid):
			return false
	return true

# ═════════════════════════════════════════════════════════════════════════════
# ЗАМОК ПАЛ: ОТСТРАИВАЕМСЯ И ДЕРЁМСЯ НА РУИНАХ
# ═════════════════════════════════════════════════════════════════════════════
# Два требования владельца, и оба про один момент — потерю крепости:
#   • рабочие пытаются заложить НОВУЮ неподалёку, если есть на что;
#   • защитники держатся у руин и дерутся до последнего, а не разбредаются.
#
# Второе делается НЕ новым кодом, а тем, который уже есть: _command_last_stand
# строит последний рубеж вокруг точки — стена копий фронтом, лучники за спиной,
# рыцари по флангам. Единственное, чего ему не хватало, — замка как якоря;
# теперь якорем служит запомненное место базы (_home_pos).
#
# Отход при этом запрещён в принципе: уходить некуда, а режим отхода глушит и
# авто-агро, и ответный удар — отряд просто шёл бы умирать молча (см.
# _try_retreat).

## Место своей базы. Пишется каждый такт, пока замок жив, и переживает его
var _home_pos: Vector3 = Vector3.ZERO

## ── ИЗЛИШКИ — В БАШНИ (ТЗ 16.12.2026, добавка B) ───────────────────────────
## Партия 15.12: союзник к 30-й минуте держал 64 тыс. дерева и 36 тыс. золота
## — армия у потолка, кузница изучена, тратить не на что. Каждые
## SURPLUS_TOWER_STEP меньшего из запасов (дерево, золото) сверх резерва
## поднимают потолок башен на одну, до SURPLUS_TOWER_MAX; встают они кольцом
## у крепости (_tower_spot). Только у союзника игрока: врагу-красному лишние
## башни меняют баланс штурма
## ── СОЮЗНИК НЕ СИДИТ 15 МИНУТ БЕЗ АРМИИ (ТЗ 16.12.2026, добавка B) ─────────
## Партия 15.12: союзнику выпал сценарий «Защита» (eco_until 900 с — чистая
## экономика), и до 12-й минуты у него не было ни одного отряда. Врагу это
## характер, союзнику — «пассивен, не помогает»: у союзника игрока окно без
## найма не длиннее ALLY_ECO_UNTIL_SEC
const ALLY_ECO_UNTIL_SEC := 300.0
func _eco_until() -> float:
	var v: float = scn.eco_until()
	if _OptEA.ally_eco_cap and v > ALLY_ECO_UNTIL_SEC and Constants.allied(my_f, Constants.FACTION_PLAYER):
		return ALLY_ECO_UNTIL_SEC
	return v

const SURPLUS_TOWER_STEP := 4000.0
const SURPLUS_TOWER_MAX := 6
func _surplus_towers() -> int:
	if not _OptEA.ai_surplus_towers or not Constants.allied(my_f, Constants.FACTION_PLAYER):
		return 0
	var lo: float = minf(ResourceManager.get_amount(my_f, Constants.RESOURCE_WOOD),
		ResourceManager.get_amount(my_f, Constants.RESOURCE_GOLD))
	return clampi(int(floor((lo - SURPLUS_TOWER_STEP) / SURPLUS_TOWER_STEP)), 0, SURPLUS_TOWER_MAX)

## ── ИЗЛИШКИ В АРМИЮ (ТЗ 16.12.2026, второе письмо, п. 2; ручка ally_surplus_army) ──
## Прогон коопа: союзник упирается в лимит отрядов к 15-й минуте (34 × сложность),
## дальше покупать нечего — к 24-й на складе 38.8 тыс. дерева. Каждые
## SURPLUS_ARMY_STEP меньшего из запасов дерева и золота поднимают лимит рода
## войск на отряд (копья и стрелки — на шаг, мечи — через шаг), до SURPLUS_ARMY_MAX
const SURPLUS_ARMY_STEP := 5000.0
const SURPLUS_ARMY_MAX := 6
func _surplus_squads(uid: String) -> int:
	if not _OptEA.ally_surplus_army or not Constants.allied(my_f, Constants.FACTION_PLAYER):
		return 0
	if uid != "spearman" and uid != "archer" and uid != "warrior":
		return 0
	var lo: float = minf(ResourceManager.get_amount(my_f, Constants.RESOURCE_WOOD),
		ResourceManager.get_amount(my_f, Constants.RESOURCE_GOLD))
	var k: int = clampi(int(floor(lo / SURPLUS_ARMY_STEP)), 0, SURPLUS_ARMY_MAX)
	return k / 2 if uid == "warrior" else k

func _no_castle() -> void:
	last_action += "|ЗАМОК ПОТЕРЯН"
	var anchor: Vector3 = _home_pos if _home_pos != Vector3.ZERO else _rally_point()
	# Старт без крепости (союзник игрока, ТЗ 16.12.2026, п. 2): базы ещё не
	# было — якорь берётся со своей точки старта, закладывает вся бригада
	var first_castle: bool = false
	if _home_pos == Vector3.ZERO and not _main_castle_had and main != null \
			and bool(main.get("ally_equal_start_used")):
		var ba: Vector3 = main.base_anchor_of(my_f)
		if ba.is_finite():
			anchor = ba
			first_castle = true
	# ── 1. НОВАЯ КРЕПОСТЬ, ЕСЛИ ЕСТЬ НА ЧТО ────────────────────────────────
	# Одна стройка за раз — общее правило ИИ. Площадка берётся чуть в стороне от
	# руин: на самих руинах стоит коллайдер обломков
	# ── СТРОИТЬ НЕКОМУ — НЕ ЗАКЛАДЫВАЕМ ВОВСЕ ──────────────────────────────
	# Жалоба владельца: последняя крепость снесена, живых у противника не
	# осталось, а она «уходит в режим повторной постройки», и партия не
	# кончается. Так и было: закладка проверяла только деньги. Фундамент
	# вставал, попадал в группу зданий фракции — и условие победы («у врага не
	# осталось ни зданий, ни юнитов») переставало выполняться НАВСЕГДА, потому
	# что достроить фундамент без единого рабочего нельзя.
	#
	# Деньги тут вообще ни при чём: строит здания РАБОЧИЙ (ConstructionSite
	# набирает бригаду), и без него закладка — это не отсрочка поражения, а
	# вечно недостроенный камень на карте
	# ── НЕ ПОД НОСОМ У ВРАГА И НЕ ЧАЩЕ ПАУЗЫ (ТЗ 21.10.2026) ────────────────
	# Аудит лога партии 21.10: после падения замка ИИ заложил крепость ТРИ раза
	# за 130 с в 9 м от руин — там, где стояла армия игрока; каждую снесли за
	# минуту, ушло 3600 дерева, 1200 золота, 2400 камня. Теперь закладка не
	# чаще CASTLE_REBUILD_COOLDOWN_SEC и только на площадке, где в
	# CASTLE_REBUILD_SAFE_R нет чужих боевых (игрок и орда); такой нет — ждём
	var rebuild_spot: Vector3 = Vector3.INF
	if _rebuild_cooldown_ok():
		rebuild_spot = _safe_castle_spot(anchor)
	if rebuild_spot != Vector3.INF and not _site_in_progress("castle") and _has_living_units():
		var cost: Dictionary = _UCfg.building_cost("castle")
		# ── БЕЗ ЕДИНОГО СКЛАДА КРЕПОСТЬ ЗАКЛАДЫВАЕТСЯ БЕСПЛАТНО (ТЗ 14.10.2026)
		# Рабочим некуда нести добычу (склад — только крепость и городской
		# центр), значит ресурсов на крепость не будет никогда, и ИИ «выключен»
		# до конца партии. Строит её всё равно рабочий — это не мгновенный
		# возврат, а шанс. Тот же приём, что REBUILD_BARRACKS_FREE
		var no_depot: bool = GameManager.get_nearest_dropoff(my_f, anchor) == null
		var free_ok: bool = _AICfg.AI_REBUILD_CASTLE_FREE and no_depot \
			and not ResourceManager.can_afford(my_f, cost)
		if free_ok or ResourceManager.can_afford(my_f, cost):
			var spot: Vector3 = rebuild_spot
			# Строить некому — беженцы (см. spawn_config.AI_REBUILD_REFUGEE_WAVES)
			if free_ok and _living_workers() == 0 					and refugee_waves < _AICfg.AI_REBUILD_REFUGEE_WAVES 					and main.has_method("_spawn_squad_block"):
				refugee_waves += 1
				for i in range(_AICfg.AI_REBUILD_CREW):
					var off := Vector3(float(i % 3) - 1.0, 0.0, float(i / 3)) * 1.2
					main.call("_spawn_squad_block", "worker", my_f,
						spot + Vector3(0, 0, 6.0) + off, Vector3.FORWARD, Vector3.RIGHT, 1, 1, 1.0)
				last_action += "|беженцы к новой крепости (%d)" % _AICfg.AI_REBUILD_CREW
			if _start_site("castle", spot, free_ok,
					_AICfg.start_workers() if first_castle else _AICfg.AI_REBUILD_CREW):
				rebuild_sites += 1
				_castle_site_ms = Unit.game_ms()
				last_action += "|закладывается новая крепость%s" % (" (бесплатно: склада нет)" if free_ok else "")
	# ── 2. ПОСЛЕДНИЙ РУБЕЖ У РУИН ──────────────────────────────────────────
	last_stand = true
	# ── БИТЬСЯ НЕ С КЕМ — РАССЕИВАЕМСЯ, А НЕ СТОИМ КУЧЕЙ В УГЛУ ───────────
	# Заказ владельца (10.09.2026): «при уничтожении всех зданий войска не
	# должны сбиваться в одну плотную точку в углу карты». Последний рубеж
	# собирает ВСЕ отряды к одному якорю, и без противника рядом это и есть
	# та самая куча: тысяча бойцов на пятачке в двадцать метров.
	# Противник рядом — рубеж как прежде (там куча оправдана: это строй)
	if _player_combat_near(anchor) > 0:
		_command_last_stand_at(anchor)
	else:
		_command_scatter_at(anchor)

## Есть ли место в замке (аудит лога 20.10.2026: ИИ слал отряд в полный
## замок каждые 2 с — 103 отказа «limit» за партию). Уже идущий/внутри — да
func _castle_has_room(castle: Castle, sid: int) -> bool:
	if castle == null or not is_instance_valid(castle):
		return false
	if castle._slot_of(sid) >= 0 or castle._incoming.has(sid):
		return true
	# Крепость 2 + 8 (ТЗ 23.11.2026): место — в «Лечении» и без очереди у стены
	if castle.split_slots():
		return castle.garrison_has_room()
	return castle.garrison.size() + castle._incoming.size() < castle.garrison_limit()

## Насколько в сторону от руин закладывается новая крепость, м
const CASTLE_REBUILD_OFFSET := 9.0
## ── ПЕРЕЗАКЛАДКА КРЕПОСТИ (ТЗ 21.10.2026) ─────────────────────────────────
## Пауза между закладками после потери замка, с
const CASTLE_REBUILD_COOLDOWN_SEC := 90.0
## Чужих боевых ближе этого к площадке — площадка не годится, м
const CASTLE_REBUILD_SAFE_R := 40.0
## Кольца поиска площадки вокруг руин, м
const CASTLE_REBUILD_RINGS := [9.0, 22.0, 36.0]
var _castle_site_ms: int = -1000000
## Сколько раз закладка отложена: враг у руин (стенды, лог)
var castle_rebuild_held: int = 0

func _rebuild_cooldown_ok() -> bool:
	if not _OptEA.castle_rebuild_safe:
		return true
	return Unit.game_ms() - _castle_site_ms >= int(CASTLE_REBUILD_COOLDOWN_SEC * 1000.0)

## Площадка под новую крепость: первая по кольцам вокруг руин, где нет
## чужих боевых в CASTLE_REBUILD_SAFE_R; Vector3.INF — такой нет.
## Ручка выключена — прежняя точка «9 м по диагонали» без проверки
func _safe_castle_spot(anchor: Vector3) -> Vector3:
	var legacy: Vector3 = GameManager.land_target(
		anchor + Vector3(CASTLE_REBUILD_OFFSET, 0.0, CASTLE_REBUILD_OFFSET))
	if not _OptEA.castle_rebuild_safe:
		return legacy
	var foes: Array = []
	for fac in Constants.other_factions(my_f):
		for n in main.get_tree().get_nodes_in_group(Constants.unit_group(fac)):
			if n == null or not is_instance_valid(n) or n is Worker:
				continue
			var u := n as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			var p: Vector3 = u.global_position
			if Vector2(p.x - anchor.x, p.z - anchor.z).length() <= CASTLE_REBUILD_SAFE_R + 40.0:
				foes.append(Vector2(p.x, p.z))
	var cands: Array = [legacy]
	for r in CASTLE_REBUILD_RINGS:
		for k in range(8):
			var a: float = TAU * float(k) / 8.0 + 0.39
			cands.append(GameManager.land_target(anchor + Vector3(cos(a), 0.0, sin(a)) * float(r)))
	for c in cands:
		var cp: Vector3 = c
		var ok := true
		for f in foes:
			if (f as Vector2).distance_to(Vector2(cp.x, cp.z)) < CASTLE_REBUILD_SAFE_R:
				ok = false
				break
		if ok:
			return cp
	castle_rebuild_held += 1
	return Vector3.INF
## Сколько раз за партию к закладке пришли беженцы (стенды, лог)
var refugee_waves: int = 0

func _living_workers() -> int:
	var n := 0
	for w in main.get_tree().get_nodes_in_group(my_ug):
		if is_instance_valid(w) and w is Worker and not (w as Worker).is_dead():
			n += 1
	return n

## Остался ли у ИИ хоть один живой юнит ЛЮБОГО рода — включая рабочих.
## Именно любого: крепость строит рабочий, а держит поле боец, и «фракция ещё
## жива» означает наличие хоть кого-то из них
func _has_living_units() -> bool:
	for n in main.get_tree().get_nodes_in_group(my_ug):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			return true
	return false

# ─────────────────────────────────────────────────────────────────────────────
# ЭКОНОМИКА
# ─────────────────────────────────────────────────────────────────────────────
const ECO_ASSIGN_USEC := 2000
const IDLE_MIN_PER_TICK := 3
var idle_assigned: int = 0
## Сколько раз рабочего отозвали от жилы у чужой крепости — стендам
var res_keepout_recalls: int = 0
var eco_assign_deferred: int = 0

func _economy(castle: Castle) -> void:
	var workers: Array = []
	for n in main.get_tree().get_nodes_in_group(my_ug):
		if is_instance_valid(n) and n is Worker and not (n as Worker).is_dead():
			workers.append(n)
	# простаивающий рабочий сразу идёт на ресурс.
	# БЮДЖЕТ ВРЕМЕНИ (ТЗ 13.11.2026, аудит, ai_think_split): поиск ближайшего
	# ресурса — до миллисекунды на рабочего, и после вырубки делянки или найма
	# пачкой десяток простоявших давал 12 мс в одном кадре; сверх
	# ECO_ASSIGN_USEC — следующим тактом (рабочий постоит ещё 2 с)
	var eco_deadline: int = Time.get_ticks_usec() + ECO_ASSIGN_USEC
	# Уже идущие к жиле у чужой крепости — переназначаются (ТЗ 28.11.2026, п. 10)
	var keep_pts: Array = main.res_keepout_points(my_f) if main.has_method("res_keepout_points") else []
	# ── РАЗБРОС ПО ДЕЛЯНКАМ (ТЗ 09.12.2026, п. 7, ручка ai_worker_spread) ──────
	# Скриншоты 7-8: десятки рабочих у одних и тех же деревьев — каждый
	# освободившийся брал ближайший к складу ствол. Теперь у узла потолок
	# рабочих, лишние уходят на соседний свободный; камень не пустует
	_crowd_build(workers)
	# ── БЕЗДЕЛЬНИКИ — ПЕРВЫМИ И С ГАРАНТИЕЙ (ТЗ 16.12.2026, п. 8) ───────────
	# Автосейв партии 15.12: 51 рабочий союзника из 105 стоял без дела (у
	# рудника, у вышки на броде, у ворот). Бюджет такта (2 мс) целиком съедал
	# «разброс по делянкам» выше по коду, и до простаивающих очередь не
	# доходила НИКОГДА. Теперь сначала они, и не меньше IDLE_MIN_PER_TICK за
	# такт даже сверх бюджета; разброс — на остаток
	var idle_done: int = 0
	if _OptEA.ai_idle_first:
		for w0 in workers:
			var wi := w0 as Worker
			if wi.state != Unit.State.IDLE or wi.garrisoned or (eco.on() and _RedEco.is_farmer(wi)):
				continue
			if wi.build_target != null and is_instance_valid(wi.build_target):
				continue
			if idle_done >= IDLE_MIN_PER_TICK and Time.get_ticks_usec() >= eco_deadline:
				eco_assign_deferred += 1
				break
			_assign_worker(wi)
			idle_done += 1
			idle_assigned += 1
	var moved: int = 0
	for w in workers:
		var wk := w as Worker
		if _OptEA.ai_worker_spread and moved < SPREAD_MOVES_PER_TICK and wk.gather_target != null 				and is_instance_valid(wk.gather_target) and wk.state != Unit.State.IDLE 				and int(_crowd.get(wk.gather_target, 0)) > _node_cap(wk.gather_target):
			if Time.get_ticks_usec() >= eco_deadline:
				break
			_crowd[wk.gather_target] = int(_crowd[wk.gather_target]) - 1
			moved += 1
			worker_spread_moves += 1
			_assign_worker(wk, wk.gather_target)
	for w in workers:
		var wk := w as Worker
		if not keep_pts.is_empty() and wk.gather_target != null and is_instance_valid(wk.gather_target) and main.res_unsafe(keep_pts, (wk.gather_target as Node3D).global_position):
			if Time.get_ticks_usec() >= eco_deadline:
				eco_assign_deferred += 1
				break
			res_keepout_recalls += 1
			_assign_worker(wk)
			continue
		if wk.state == Unit.State.IDLE and not (eco.on() and _RedEco.is_farmer(wk)):
			if Time.get_ticks_usec() >= eco_deadline:
				eco_assign_deferred += 1
				break
			_assign_worker(wk)
	# Пик бригады — цель восстановления после потерь
	_peak_workers = maxi(_peak_workers, workers.size())
	if castle == null:
		workers_short = false
		return
	# ── ВОССТАНОВЛЕНИЕ ПОСЛЕ РАЗГРОМА (ТЗ 27.11.2026, п. 4, ручка red_recovery) ──
	# Артель площадки назначалась один раз, при закладке: погибла — недострой
	# стоял вечно (73 %, 1 %) и держал лимит площадок; ремонта замка у ИИ не
	# было вовсе. Теперь каждый такт экономики: брошенной площадке — ближайший
	# свободный рабочий, битому замку (врага рядом нет) — один-два на ремонт
	_drop_unreachable_sites()
	if _OptEA.red_recovery:
		_staff_orphan_sites(workers)
		_repair_castle(castle, workers)
	var queued := _queued_count(castle, "worker")
	var wlimit: int = eco.worker_limit() if eco.on() else _Diff.ai_worker_limit()
	if workers.size() + queued >= wlimit:
		workers_short = false
		return
	# ── РАБОЧИЕ ПОСЛЕ ПОТЕРЬ — В ПРИОРИТЕТЕ (ТЗ 14.10.2026, п. 2) ───────────
	# Бригада ниже цели (пик, но не меньше AI_WORKER_REBUILD_MIN): рабочий
	# заказывается В ГОЛОВУ очереди замка, мимо занятости армией и мимо резерва
	# еды — без рабочих еда не придёт никогда
	var target: int = clampi(maxi(_peak_workers, _AICfg.AI_WORKER_REBUILD_MIN), 0, _Diff.ai_worker_limit())
	if eco.on():
		target = clampi(maxi(target, eco.worker_target()), 0, wlimit)
	workers_short = workers.size() + queued < target
	if workers_short:
		if castle.train_from_config("worker", true):
			worker_priority_hires += 1
			last_action += "|рабочий в приоритете (%d/%d)" % [workers.size() + queued + 1, target]
			return
	# Замок занят армией — рабочего нанимает свободная новая крепость (ТЗ
	# 05.11.2026, п. 7); свободной нет — рабочие ждут, КРОМЕ полного вымирания
	castle = castles.hire_castle(castle)
	if not castle.production_queue.is_empty() and workers.size() > 0:
		return
	# ── ЕДА — ПОД АРМИЮ (ТЗ 29.09.2026, п. 1) ───────────────────────────────
	# Рабочий стоит еду, отряд тоже; без резерва рабочие съедали всё к 140-й
	# секунде, и армия не нанималась до конца партии
	if workers.size() + queued >= _AICfg.AI_WORKER_FLOOR and not (eco.on() and eco.feeds_workers()):
		var wcost: float = float(_UCfg.TRAINING.get("castle", {}).get("worker", {}).get("cost_food", 50.0))
		if ResourceManager.get_amount(my_f, Constants.RESOURCE_FOOD) - wcost < _AICfg.AI_FOOD_RESERVE:
			return
	if castle.train_worker():
		last_action += "|найм рабочего"
		return
	# Не хватило дерева, а добывать уже некому — один «беженец» бесплатно,
	# иначе ИИ навсегда залипает без экономики
	if workers.size() + queued == 0:
		castle.queue_unit("worker", {}, 8.0)
		last_action += "|бесплатный рабочий (экономика вымерла)"
		return
	# Еды на рабочего нет и не будет (рынка нет, добытчиков 1-2) — «беженец» раз
	# в RED_REFUGEE_SEC, пока бригада меньше трёх (ручка red_recovery)
	# ── ПОД ДАВЛЕНИЕМ БРИГАДА ВОССТАНАВЛИВАЕТСЯ ДО РАБОЧЕГО МИНИМУМА (ТЗ 17.12.2026,
	# ручка red_eco_survive) ── сейв партии 17.12 (56-я минута): у красного 13.5 тыс.
	# золота, 2.7 тыс. дерева, 60 камня и 38 еды при трёх рабочих — рабочий стоит
	# 50 еды, дома (еда) снесены и стоят по 100 камня, камень добывать некому;
	# «беженец» приходил, только пока бригада меньше ТРЁХ. Теперь — пока она
	# меньше AI_WORKER_REBUILD_MIN, раз в SURVIVE_REFUGEE_SEC
	var ref_floor: int = 3
	var ref_gap: float = RED_REFUGEE_SEC
	if _OptEA.red_eco_survive:
		ref_floor = mini(_AICfg.AI_WORKER_REBUILD_MIN, wlimit)
		ref_gap = SURVIVE_REFUGEE_SEC
	if _OptEA.red_recovery and workers.size() + queued < ref_floor 			and Unit.game_sec - _refugee_t >= ref_gap:
		var wc: float = float(_UCfg.TRAINING.get("castle", {}).get("worker", {}).get("cost_food", 50.0))
		if ResourceManager.get_amount(my_f, Constants.RESOURCE_FOOD) < wc:
			_refugee_t = Unit.game_sec
			castle.queue_unit("worker", {}, 8.0)
			recovery_refugees += 1
			last_action += "|беженец-рабочий (еды нет, бригада %d)" % workers.size()

## ── ВОССТАНОВЛЕНИЕ ПОСЛЕ РАЗГРОМА (ручка red_recovery) ──────────────────────
const RED_REFUGEE_SEC := 60.0
## Темп «беженцев» под ручкой red_eco_survive, с
const SURVIVE_REFUGEE_SEC := 20.0
## Сколько раз экономика поставлена вперёд армейских построек (стендам)
var survive_steps: int = 0
var _refugee_t: float = -1e9

## ── ЭКОНОМИКА ВПЕРЁД АРМЕЙСКОЙ ЦЕПОЧКИ (ТЗ 17.12.2026, ручка red_eco_survive) ──
## Цепочка стройки строгая: нет кузницы и на неё не хватает — дальше не идёт
## ничего (ни дома, ни загоны, ни рынок, ни склады), а еда красного — это дома.
## Пока бригада ниже пола или еды нет на рабочего — сначала дом (до четырёх),
## затем шаг хозяйства; не вышло (цена) — цепочка идёт как прежде
func _survive_step(castle: Castle, crew: int, houses_q: int) -> bool:
	var food: float = ResourceManager.get_amount(my_f, Constants.RESOURCE_FOOD)
	var wcost: float = float(_UCfg.TRAINING.get("castle", {}).get("worker", {}).get("cost_food", 50.0))
	if _living_workers() >= _AICfg.AI_WORKER_FLOOR and food >= wcost:
		return false
	if houses_q < mini(4, _AICfg.AI_HOUSES) \
			and _start_site("house", _house_spot(castle, houses_q), false, mini(crew, 2)):
		survive_steps += 1
		last_action += "|дом вперёд цепочки (еды %d)" % int(food)
		return true
	if eco.on() and eco.build_step(castle, mini(crew, 2)):
		survive_steps += 1
		return true
	return false
var recovery_refugees: int = 0
var recovery_staffed: int = 0
var recovery_repairs: int = 0

func _crew_of(t: Node3D, workers: Array) -> int:
	var n := 0
	for w in workers:
		if (w as Worker).build_target == t:
			n += 1
	return n

func _free_worker_near(p: Vector3, workers: Array) -> Worker:
	var best: Worker = null
	var bd := INF
	for w in workers:
		var wk := w as Worker
		if wk.build_target != null and is_instance_valid(wk.build_target):
			continue
		var d: float = wk.global_position.distance_squared_to(p)
		if d < bd:
			bd = d
			best = wk
	return best

func _staff_orphan_sites(workers: Array) -> void:
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if not is_instance_valid(s) or not (s is Building):
			continue
		if (s as Building).faction != my_f or s.get("_done") == true:
			continue
		if (s as Building).is_dead() or (s as Node).has_meta("unreachable_giveups"):
			continue
		# Идущих тоже считаем (builder_count — только дошедшие)
		if _crew_of(s as Node3D, workers) > 0:
			continue
		var wk: Worker = _free_worker_near((s as Node3D).global_position, workers)
		if wk == null:
			return
		wk.command_build(s as Node3D)
		recovery_staffed += 1
		last_action += "|рабочий на брошенную стройку"

func _repair_castle(castle: Castle, workers: Array) -> void:
	if castle.is_dead() or not castle.needs_repair() or castle.current_health > castle.max_health * 0.97:
		return
	if GameManager.unit_grid != null 			and GameManager.unit_grid.enemy_at(castle.position, 25.0, my_f) != null:
		return
	var want: int = 1 if workers.size() < 6 else 2
	if _crew_of(castle, workers) >= want:
		return
	var wk: Worker = _free_worker_near(castle.global_position, workers)
	if wk != null:
		wk.command_build(castle)
		recovery_repairs += 1
		last_action += "|ремонт замка"

## Потолок рабочих на одно дерево / кусок руды; сколько переставлять за такт;
## минимум рабочих на камне, когда бригада велика (5–10 по заказу владельца)
const SPREAD_TREE_CAP := 3
const SPREAD_ORE_CAP := 5
const SPREAD_MOVES_PER_TICK := 4
const SPREAD_SEARCH_R := 70.0
const STONE_MIN_WORKERS := 6
const STONE_MIN_FROM := 18
var worker_spread_moves: int = 0
var worker_spread_picks: int = 0
var stone_forced: int = 0
## Узел → сколько моих рабочих на нём; тип ресурса → сколько рабочих
var _crowd: Dictionary = {}
var _crowd_type: Dictionary = {}
var _crowd_total: int = 0

func _crowd_build(workers: Array) -> void:
	_crowd.clear()
	_crowd_type.clear()
	_crowd_total = workers.size()
	for w in workers:
		var g = (w as Worker).gather_target
		if g == null or not is_instance_valid(g):
			continue
		_crowd[g] = int(_crowd.get(g, 0)) + 1
		var rt: int = int((g as ResourceNode).resource_type)
		_crowd_type[rt] = int(_crowd_type.get(rt, 0)) + 1

func _node_cap(n: Node) -> int:
	var rn := n as ResourceNode
	if rn == null:
		return 99
	return SPREAD_TREE_CAP if rn.resource_type == Constants.RESOURCE_WOOD else SPREAD_ORE_CAP

## Ближайший к from узел типа rt, где рабочих меньше потолка (avoid — запретные
## зоны, skip — узел, с которого уводим). null — свободного рядом нет
func _open_resource(from: Vector3, rt: int, avoid: Array, skip: Node) -> ResourceNode:
	var best: ResourceNode = null
	var bd: float = SPREAD_SEARCH_R * SPREAD_SEARCH_R
	for n in main.get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(n) or n == skip:
			continue
		var rn := n as ResourceNode
		if rn == null or rn.resource_type != rt or rn.remaining <= 0.0:
			continue
		var d: float = from.distance_squared_to(rn.global_position)
		if d >= bd:
			continue
		if int(_crowd.get(rn, 0)) >= _node_cap(rn):
			continue
		if not avoid.is_empty() and main.res_unsafe(avoid, rn.global_position):
			continue
		bd = d
		best = rn
	return best

func _gather_spread(w: Worker, t: ResourceNode) -> void:
	_crowd[t] = int(_crowd.get(t, 0)) + 1
	_crowd_type[t.resource_type] = int(_crowd_type.get(t.resource_type, 0)) + 1
	w.command_gather(t)

func _assign_worker(w: Worker, skip: Node = null) -> void:
	var order := [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
				  Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE]
	var start: int = w.get_instance_id() % order.size()
	# ── НА ТО, ЧЕГО НЕ ХВАТАЕТ (ТЗ 29.09.2026, п. 1) ──────────────────────
	# Раскладка «по номеру узла» копила золото (5000 к 10-й минуте) при
	# нуле дерева, а найм упирался в дерево. Первым пробуем ресурс с самым
	# малым запасом относительно его веса в тратах (дерево 1, золото 0.6,
	# камень 0.3), дальше — прежний круг
	var best_r: int = -1
	var best_v: float = INF
	for pair in [[Constants.RESOURCE_WOOD, 1.0], [Constants.RESOURCE_GOLD, 0.6], [Constants.RESOURCE_STONE, 0.3]]:
		var v: float = ResourceManager.get_amount(my_f, int(pair[0])) / float(pair[1])
		if v < best_v:
			best_v = v
			best_r = int(pair[0])
	# Жилы у чужой крепости не раздаются (ТЗ 28.11.2026, п. 10)
	var avoid: Array = main.res_keepout_points(my_f) if main.has_method("res_keepout_points") else []
	# Делянка — ближайшая к СКЛАДУ, у которого стоит рабочий, а не к самому
	# рабочему (ТЗ 02.12.2026, п. 3): иначе освободившийся у дальней жилы
	# брал соседнюю, ещё дальше от сдачи, и ходил через полкарты
	var from: Vector3 = w.global_position
	if _OptEA.ai_store_first:
		var dpw = GameManager.get_nearest_dropoff(my_f, w.global_position)
		if dpw != null and is_instance_valid(dpw):
			from = (dpw as Node3D).global_position
	# Камень не пустует: большой бригаде — не меньше STONE_MIN_WORKERS на камне
	if _OptEA.ai_worker_spread and _crowd_total >= STONE_MIN_FROM 			and int(_crowd_type.get(Constants.RESOURCE_STONE, 0)) < STONE_MIN_WORKERS 			and best_r != Constants.RESOURCE_STONE:
		var ts: ResourceNode = _open_resource(from, Constants.RESOURCE_STONE, avoid, skip)
		if ts != null:
			stone_forced += 1
			_gather_spread(w, ts)
			return
	if _OptEA.ai_worker_spread and best_r >= 0:
		var to: ResourceNode = _open_resource(from, best_r, avoid, skip)
		if to != null:
			worker_spread_picks += 1
			_gather_spread(w, to)
			return
	if best_r >= 0:
		var t0: ResourceNode = main.find_nearest_resource(from, best_r, avoid)
		if t0 != null:
			w.command_gather(t0)
			return
	for i in range(order.size()):
		var res_type: int = order[(start + i) % order.size()]
		# Тип указан явно: main объявлен как Node3D, поэтому := тут ничего не выводит
		var target: ResourceNode = main.find_nearest_resource(from, res_type, avoid)
		if target != null:
			w.command_gather(target)
			return

# ─────────────────────────────────────────────────────────────────────────────
# СТРОЙКА И ИССЛЕДОВАНИЯ
# ─────────────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────────────
# ИИ СТРОИТ ЧЕРЕЗ ФУНДАМЕНТ, КАК И ИГРОК
#
# Раньше здание ИИ появлялось ГОТОВЫМ прямо из вызова Barracks.new(): ни лесов,
# ни прогресса, ни рабочих — постройка возникала из воздуха за один кадр.
# Теперь ставится ConstructionSite (тот же класс, что у игрока), на него
# отправляется артель, и здание проходит все фазы стройки с растущим срубом
# внутри лесов. Побочно это выравнивает баланс: у ИИ постройка тоже занимает
# время и отвлекает рабочих от добычи.
# ─────────────────────────────────────────────────────────────────────────────
const _CSite := preload("res://scripts/ConstructionSite.gd")

## Сколько рабочих ИИ снимает с добычи на одну стройку
const BUILD_CREW := 3

## Идёт ли уже стройка этого здания (или любого, если id пуст)
func _site_in_progress(build_id: String = "") -> bool:
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if not is_instance_valid(s):
			continue
		if (s as Building).faction != my_f:
			continue
		if build_id.is_empty() or String(s.target_id) == build_id:
			return true
	return false

## Заложить фундамент и послать на него артель.
## free_build = true — ресурсы уже не списываются (аварийное восстановление)
func _start_site(build_id: String, at: Vector3, free_build: bool = false,
		crew_n: int = BUILD_CREW) -> bool:
	# ── ФУНДАМЕНТ ТОЛЬКО ТАМ, КУДА ДОЙДУТ СВОИ РАБОЧИЕ (ТЗ 10.12.2026, п. 3) ──
	# Скриншот владельца: недострой 1 % на каменном плато своей карты, рабочие
	# красного стоят у подножия без дела (abandon_unreachable_build бросал
	# стройку, а _staff_orphan_sites тут же слал на неё следующего). Игроку
	# такую точку запрещает Main.build_ground_ok с 09.12 — теперь и ИИ: плохая
	# точка сдвигается на ближайшую годную в кольцах до 24 м, нет такой — отказ
	if not at.is_finite():
		return false
	if main != null and main.has_method("build_ground_ok"):
		var bsize: Vector3 = _UCfg.building_size(build_id)
		if not bool(main.call("build_ground_ok", at.x, at.z, bsize, my_f)):
			var fixed: Vector3 = _ground_ok_near(build_id, at, bsize)
			if not fixed.is_finite():
				sites_ground_refused += 1
				return false
			sites_ground_moved += 1
			at = fixed
	if not free_build:
		# ПРОГРЕССИЯ ЦЕН ДЕЙСТВУЕТ И НА ИИ (ТЗ 23.09.2026). Правило партии, а
		# не интерфейса: оставь ИИ базовую цену — и «нельзя спамить бараками»
		# означало бы «нельзя ИГРОКУ», то есть одностороннее ограничение
		if not ResourceManager.spend(my_f,
				GameManager.build_cost_for(my_f, build_id)):
			return false
	var cfg: Dictionary = _UCfg.building_cfg(build_id)
	var site: Building = _CSite.new()
	if not free_build:
		site.set_meta("ai_paid", GameManager.build_cost_for(my_f, build_id).duplicate())
	site.faction     = my_f
	site.target_id   = build_id
	site.target_name = String(cfg.get("name", build_id))
	site.build_time  = _UCfg.building_stat(build_id, "build_time", 12.0)
	site.build_size  = _UCfg.building_size(build_id)
	main.world_add(site)
	site.global_position = Vector3(at.x, main.get_terrain_height(at.x, at.z), at.z)
	# Артель: ближайшие к площадке рабочие. ЗАНЯТЫЕ НА ДРУГОЙ СТРОЙКЕ — В
	# КОНЦЕ списка (ТЗ 14.10.2026): при параллельной перестройке вторая
	# площадка иначе забирала артель у первой (те же «ближайшие»), и бараки
	# оставались с двумя строителями
	var crew: Array = []
	for n in main.get_tree().get_nodes_in_group(my_ug):
		if is_instance_valid(n) and n is Worker and not (n as Worker).is_dead():
			crew.append(n)
	crew.sort_custom(func(a, b):
		var ba: bool = (a as Worker).build_target != null and is_instance_valid((a as Worker).build_target)
		var bb: bool = (b as Worker).build_target != null and is_instance_valid((b as Worker).build_target)
		if ba != bb:
			return bb
		return (a as Node3D).global_position.distance_squared_to(site.global_position) \
			< (b as Node3D).global_position.distance_squared_to(site.global_position))
	# Берём СВОБОДНЫХ; не хватило — отнимаем у чужих площадок ПО ОДНОМУ у
	# самой многолюдной, пока у неё больше, чем станет у нас + 1 (ровная
	# делёжка). Иначе шесть рабочих на три площадки оставляли первую с одним
	# строителем, а то и без единого — и она не достраивалась никогда
	var per_site: Dictionary = {}
	var free: Array = []
	var busy: Array = []
	for w in crew:
		var bt = (w as Worker).build_target
		if bt == null or not is_instance_valid(bt):
			free.append(w)
		else:
			busy.append(w)
			per_site[bt] = int(per_site.get(bt, 0)) + 1
	var want: int = maxi(crew_n, 1)
	var mine := 0
	for w2 in free:
		if mine >= want:
			break
		(w2 as Worker).command_build(site)
		mine += 1
	while mine < want:
		var best = null
		var best_n := 0
		for w3 in busy:
			var bt3 = (w3 as Worker).build_target
			var n3: int = int(per_site.get(bt3, 0))
			if n3 > best_n:
				best_n = n3
				best = w3
		if best == null or best_n <= mine + 1:
			break
		var bt4 = (best as Worker).build_target
		per_site[bt4] = best_n - 1
		busy.erase(best)
		(best as Worker).command_build(site)
		mine += 1
	return true

## Счётчики стендам: площадка сдвинута с недостижимого/мокрого места; отказ
var sites_ground_moved: int = 0
var sites_ground_refused: int = 0
var sites_unreachable_dropped: int = 0

## Ближайшая к at годная точка (грунт, достижимость, без наложения на
## постройки) в кольцах 4…24 м; Vector3.INF — нет
func _ground_ok_near(build_id: String, at: Vector3, bsize: Vector3) -> Vector3:
	var step: float = maxf(4.0, maxf(bsize.x, bsize.z) * 0.6)
	var r: float = step
	while r <= 24.0:
		var nd: int = maxi(8, int(TAU * r / step))
		for a in range(nd):
			var ang: float = TAU * float(a) / float(nd)
			var p := Vector3(at.x + cos(ang) * r, 0.0, at.z + sin(ang) * r)
			var c2: Vector2 = GameManager.clamp_to_map(p.x, p.z)
			if absf(c2.x - p.x) > 0.01 or absf(c2.y - p.z) > 0.01:
				continue
			if not bool(main.call("build_ground_ok", p.x, p.z, bsize, my_f)):
				continue
			if main.has_method("build_spot_free") \
					and not bool(main.call("build_spot_free", p.x, p.z, build_id, bsize)):
				continue
			return p
		r += step
	return Vector3.INF

## Площадка, которую рабочие бросили как недостижимую (Worker.
## abandon_unreachable_build ставит метку), сносится с возвратом цены: иначе
## _staff_orphan_sites слал на неё следующего рабочего, и бригада стояла у
## подножия плато без дела (ТЗ 10.12.2026, п. 3)
func _drop_unreachable_sites() -> void:
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if not is_instance_valid(s) or not (s is Building):
			continue
		var b := s as Building
		if b.faction != my_f or b.is_dead() or not b.has_meta("unreachable_giveups"):
			continue
		if int(b.get_meta("unreachable_giveups", 0)) < 1:
			continue
		# Возврат — ровно то, что было списано при закладке (метка ai_paid)
		var tid: String = String(s.get("target_id"))
		var c: Variant = b.get_meta("ai_paid", null)
		if c is Dictionary:
			for k in (c as Dictionary):
				ResourceManager.add_resource(my_f, int(k), float((c as Dictionary)[k]))
		sites_unreachable_dropped += 1
		last_action += "|снос недостижимой стройки %s" % tid
		for n in main.get_tree().get_nodes_in_group(my_ug):
			if is_instance_valid(n) and n is Worker and (n as Worker).build_target == s:
				(n as Worker).on_construction_finished()
		# Снос штатным путём здания (_die): фундамент снимает препятствие с
		# сетки навигации, слушатели died узнают о потере площадки
		b._die()

## Сколько стройплощадок ИИ сейчас (все, или только этого здания)
func _sites_count(build_id: String = "") -> int:
	var n := 0
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if not is_instance_valid(s) or (s as Building).faction != my_f:
			continue
		if build_id.is_empty() or String(s.target_id) == build_id:
			n += 1
	return n

## Башня ближе этого к замку — стартовая оборона крепости (spawn_config
## AI_HOME_TOWERS, до 20 м), а не пограничная: те стоят на трети пути к базе
## игрока (десятки метров). Считать домашние башни пограничными нельзя —
## ИИ решал бы, что граница уже укреплена, и не закладывал ни одной
const HOME_TOWER_RADIUS := 30.0

## Сколько ПОГРАНИЧНЫХ башен уже стоит или строится у ИИ (домашние не в счёт)
func _towers_count(castle: Castle = null) -> int:
	var n := 0
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b):
			continue
		var bld := b as Building
		if bld == null or bld.is_dead():
			continue
		var is_tower: bool = bld.building_id == "tower" \
			or (bld.get("target_id") != null and String(bld.get("target_id")) == "tower")
		if not is_tower:
			continue
		if castle != null and is_instance_valid(castle) \
				and bld.global_position.distance_to(castle.global_position) < HOME_TOWER_RADIUS:
			continue
		# Вышки новых крепостей (ТЗ 05.11.2026, п. 7) — тоже домашние, не граница
		if castles.on() and castles.near_any_stronghold(bld.global_position, HOME_TOWER_RADIUS):
			continue
		n += 1
	return n

## Точка очередной башни: на TOWER_BORDER_FRACTION пути от замка к базе игрока,
## по очереди слева и справа от оси на TOWER_SIDE
## Дома и площадки под дома у стороны ИИ
func _houses_count() -> int:
	var n := 0
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b):
			continue
		var bld := b as Building
		if bld == null or bld.is_dead():
			continue
		var bid: String = bld.building_id
		if bld.get("target_id") != null:
			bid = String(bld.get("target_id"))
		if _UCfg.HOUSE_IDS.has(bid):
			n += 1
	return n

## Точка дома: ряды по четыре ЗА замком (от фронта), шаг 5 м — в тылу, где
## нет ни линий охраны, ни выхода отрядов из барака
func _house_spot(castle: Castle, idx: int) -> Vector3:
	var f := castle.front_dir()
	var sd := Vector3(-f.z, 0.0, f.x)
	var col: int = idx % 4
	var row: int = idx / 4
	var p: Vector3 = castle.global_position - f * (13.0 + float(row) * 5.0) \
		+ sd * ((float(col) - 1.5) * 5.0)
	p.x = clampf(p.x, -main.GEN_HALF_X + 6.0, main.GEN_HALF_X - 6.0)
	p.z = clampf(p.z, -main.GEN_HALF_Z + 6.0, main.GEN_HALF_Z - 6.0)
	return GameManager.land_target(p)

## ── СЛОТЫ БАШЕН У ВХОДОВ, ПЕРВЫЙ СВОБОДНЫЙ (ТЗ 25.10.2026, третье письмо, п. 5)
## Было: точка — функция ЧИСЛА стоящих башен. Выбили башню №0 при живой №1 —
## счёт 1, индекс 1, и новая вставала вплотную к уцелевшей («две вышки в
## одной точке»). Теперь слоты — места у проходов в стене базы (по одному
## сбоку от каждого входа, изнутри, на кромке прохода — чтобы не запирать
## его), а точка — первый слот, у которого в TOWER_SLOT_BUSY_R нет живой
## башни или стройки. Стен нет — прежняя ось к игроку, слоты по очереди
## слева и справа (TOWER_SIDE), тот же выбор свободного
const TOWER_SLOT_BUSY_R := 9.0
const TOWER_EXIT_INSET := 6.0     # м внутрь базы от середины полосы стены
const TOWER_EXIT_FLANK := 4.0     # м за кромку прохода вдоль стены
func _tower_slots(castle: Castle) -> Array:
	var slots: Array = []
	var exits: Array = main.ai_base_exits() if is_red() and main.has_method("ai_base_exits") else []
	for ex in exits:
		var e: Dictionary = ex
		var p: Vector3 = e["p"]
		var inward: Vector3 = e["inward"]
		var along: Vector3 = e["along"]
		var half: float = float(e["half"])
		# Сторона прохода — ближняя к замку: башня прикрывает вход, а не
		# торчит в поле за ним
		var flank: float = main.WALL_GAP_W * 0.5 + TOWER_EXIT_FLANK
		var s: float = 1.0 if (castle.global_position - p).dot(along) >= 0.0 else -1.0
		slots.append(p + inward * (half + TOWER_EXIT_INSET) + along * flank * s)
		slots.append(p + inward * (half + TOWER_EXIT_INSET) - along * flank * s)
	if slots.is_empty():
		for k in range(maxi(_AICfg.AI_TOWERS, 2) * 2):
			slots.append(_tower_axis_spot(castle, k))
	# Сначала по одной башне на вход, потом вторые стороны
	if exits.size() >= 2:
		var ordered: Array = []
		for k in range(0, slots.size(), 2):
			ordered.append(slots[k])
		for k in range(1, slots.size(), 2):
			ordered.append(slots[k])
		slots = ordered
	# ── ВЫШКИ СЦЕНАРИЯ СВЕРХ ВХОДОВ (ТЗ 13.11.2026, «Защита»/«Пассив») ─────
	# Кольцо перед крепостью на SCN_TOWER_RING м (дальше HOME_TOWER_RADIUS —
	# вышка числится пограничной, счёт _towers_count её видит) в секторе
	# ±SCN_TOWER_ARC° вокруг курса обороны; слоты входов — первыми
	var extra: int = scn.towers_add()
	if extra > 0 and castle != null:
		var crs: Vector3 = _defense_course(castle)
		for k in range(extra * 2):
			var step: int = (k + 2) / 2 * (1 if k % 2 == 0 else -1)
			var a: float = deg_to_rad(SCN_TOWER_ARC) * float(step) / float(maxi(extra, 1))
			slots.append(castle.global_position + crs.rotated(Vector3.UP, a) * SCN_TOWER_RING)
	return slots

## Вышки сценария: радиус кольца у крепости и полусектор, градусы
const SCN_TOWER_RING := 34.0
const SCN_TOWER_ARC := 75.0

func _tower_spot(castle: Castle, _idx: int) -> Vector3:
	var busy: Array = []
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b):
			continue
		var bld := b as Building
		if bld != null and not bld.is_dead() and (bld.building_id == "tower" \
				or (bld.get("target_id") != null and String(bld.get("target_id")) == "tower")):
			busy.append(bld.global_position)
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and (s as Building).faction == my_f \
				and String(s.target_id) == "tower":
			busy.append((s as Node3D).global_position)
	var slots: Array = _tower_slots(castle)
	for sl in slots:
		var p: Vector3 = GameManager.land_target(sl)
		var free := true
		for q in busy:
			if Vector2(p.x - (q as Vector3).x, p.z - (q as Vector3).z).length() < TOWER_SLOT_BUSY_R:
				free = false
				break
		if free:
			return p
	# Все слоты заняты — башни НЕ ставим (прежде — последний слот, то есть
	# вплотную к стоящей: «две вышки в одной точке», если владелец поднимет
	# AI_TOWERS выше числа слотов у проходов)
	return Vector3.INF

func _tower_axis_spot(castle: Castle, idx: int) -> Vector3:
	var base: Vector3 = _player_base_pos()
	if base == Vector3.ZERO:
		base = main.PLAYER_BASE_ANCHOR
	var axis: Vector3 = base - castle.global_position
	axis.y = 0.0
	if axis.length() < 0.01:
		axis = Vector3.FORWARD
	var dist: float = axis.length() * _AICfg.TOWER_BORDER_FRACTION
	axis = axis.normalized()
	var side := Vector3(-axis.z, 0.0, axis.x) * (_AICfg.TOWER_SIDE if idx % 2 == 0 else -_AICfg.TOWER_SIDE)
	var p: Vector3 = castle.global_position + axis * dist + side
	return GameManager.land_target(p)

## Как часто проверять место под склад (поиск — обход рабочих и колец)
const STORE_TRY_SEC := 6.0
var _next_store_try: float = 0.0

func _construction(castle: Castle) -> void:
	var barracks: Building = null
	var smithy: Smithy = null
	var archery: Building = null
	var stable: Building = null
	var workshop: Building = null
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b):
			continue
		if b is Barracks:
			barracks = b as Building
		elif b is Smithy:
			smithy = b as Smithy
		elif b is Building and (b as Building).building_id == "archery":
			archery = b as Building
		elif b is Building and (b as Building).building_id == "stable":
			stable = b as Building
		elif b is Building and (b as Building).building_id == "siege_workshop":
			workshop = b as Building

	# ── ПАМЯТЬ О ПИКЕ И ПЕРЕСТРОЙКА (ТЗ 14.10.2026, п. 2) ───────────────────
	# Чего у базы БЫЛО больше, чем есть, — восстанавливается в приоритете:
	# стройки идут параллельно (до AI_REBUILD_SITES), артель больше
	# (AI_REBUILD_CREW). Обычное развитие — по-прежнему одна стройка за раз:
	# иначе ИИ закладывает фундаменты пачкой и снимает с добычи всю экономику
	var houses: int = _houses_count()
	var towers: int = _towers_count(castle)
	var now_cnt: Dictionary = {"barracks": 1 if barracks != null else 0, "smithy": 1 if smithy != null else 0,
		"archery": 1 if archery != null else 0, "house": houses, "tower": towers}
	for k in now_cnt:
		_peak_bld[k] = maxi(int(_peak_bld.get(k, 0)), int(now_cnt[k]))
	var lost: Array = []
	for k2 in now_cnt:
		if int(now_cnt[k2]) + _sites_count(String(k2)) < int(_peak_bld.get(k2, 0)):
			lost.append(String(k2))
	rebuilding = not lost.is_empty()
	var crew: int = _AICfg.AI_REBUILD_CREW if rebuilding else BUILD_CREW
	# Слоты перестройки — СВЕРХ уже идущих обычных строек: стрелковая или дом,
	# заложенные до удара, не должны отнимать у снесённых бараков их площадку
	var sites_max: int = 1
	if rebuilding:
		var lost_sites := 0
		for k3 in lost:
			lost_sites += _sites_count(String(k3))
		sites_max = _AICfg.AI_REBUILD_SITES + (_sites_count() - lost_sites)
	# ── СКЛАД У РЕСУРСОВ — ПЕРВЫМ И СВЕРХ ОЧЕРЕДИ (ТЗ 02.12.2026, п. 3, ручка
	# ai_store_first) ── склад стоял в очереди после бараков, кузницы,
	# стрелковой, конюшни, мастерской, загонов и рынка, по одной стройке за
	# раз: полпартии рабочие возили дерево к замку через полкарты и вокруг
	# леса. Теперь своя площадка (не больше одной стройки склада), как только
	# у дальних делянок собралась кучка добытчиков
	if _OptEA.ai_store_first and eco.on() and _sites_count("storehouse") == 0 \
			and clock >= _next_store_try:
		_next_store_try = clock + STORE_TRY_SEC
		if eco.store_step(crew):
			return
	if _sites_count() >= sites_max:
		return
	# Разгром: бригада ниже пола — сначала экономика (склад у ресурсов, загоны,
	# рынок обменять золото на еду), армейские постройки потом (red_recovery)
	if _OptEA.red_eco_survive and _survive_step(castle, crew, houses + _sites_count("house")):
		return
	if _OptEA.red_recovery and _living_workers() < _AICfg.AI_WORKER_FLOOR 			and eco.on() and eco.build_step(castle, mini(crew, 2)):
		return

	if barracks == null and not _site_in_progress("barracks"):
		# АВАРИЙНЫЙ БАРАК: без него ИИ не может нанимать пехоту вообще, поэтому
		# при потере армии он ставится в приоритете (и бесплатно, если разрешено)
		# «Армия потеряна» = она БЫЛА и её выбили. Первый барак партии всегда
		# покупается за ресурсы, как у игрока
		var broke: bool = _had_army and army_size() < _AICfg.ARMY_LOST_THRESHOLD
		var free_ok: bool = _AICfg.REBUILD_BARRACKS_FREE and broke
		# Барак — СО СТОРОНЫ ФРОНТА: отряды выходят из него лицом к противнику,
		# а не в тыловой угол карты
		var fdir := castle.front_dir()
		var side := Vector3(-fdir.z, 0.0, fdir.x)
		var spot: Vector3 = castle.global_position + fdir * 2.0 + side * 8.0
		if _start_site("barracks", spot, free_ok, crew):
			if "barracks" in lost:
				rebuild_sites += 1
			last_action += "|заложен барак%s" % (" (бесплатно)" if free_ok else "")
		return

	if smithy == null and not _site_in_progress("smithy"):
		var fdir2 := castle.front_dir()
		var side2 := Vector3(-fdir2.z, 0.0, fdir2.x)
		var spot2: Vector3 = castle.global_position + fdir2 * 2.0 - side2 * 8.0
		if _start_site("smithy", spot2, false, crew):
			if "smithy" in lost:
				rebuild_sites += 1
			last_action += "|заложена кузница"
		return
	if smithy == null:
		return

	# СТРЕЛКОВАЯ — ПОСЛЕ КУЗНИЦЫ (09.09.2026): лучники переехали из бараков,
	# и без неё ИИ нанимал бы их только в замке. Порядок барак → кузница →
	# стрелковая оставляет темп первых двух построек прежним (его стережёт
	# qa_ai); до стрелковой лучники идут из замка (см. _train_army)
	if archery == null and not _site_in_progress("archery"):
		var fdir3 := castle.front_dir()
		var side3 := Vector3(-fdir3.z, 0.0, fdir3.x)
		var spot3: Vector3 = castle.global_position + fdir3 * 2.0 + side3 * 16.0
		if _start_site("archery", spot3, false, crew):
			if "archery" in lost:
				rebuild_sites += 1
			last_action += "|заложена стрелковая"
		return
	if archery == null:
		return
	# ── КОНЮШНЯ И МАСТЕРСКАЯ (ТЗ 09.11.2026, второе письмо) — после
	# стрелковой и только при ненулевом лимите рода (spawn_config.AI_SQUAD_LIMIT)
	for pair in [["stable", "horseman", stable, 24.0], ["siege_workshop", "catapult", workshop, -16.0]]:
		var bid: String = String(pair[0])
		if pair[2] != null or _site_in_progress(bid) or _Diff.ai_squad_limit(String(pair[1])) <= 0:
			continue
		var fdir4 := castle.front_dir()
		var side4 := Vector3(-fdir4.z, 0.0, fdir4.x)
		var spot4: Vector3 = castle.global_position - fdir4 * 6.0 + side4 * float(pair[3])
		if _start_site(bid, spot4, false, crew):
			last_action += "|заложена постройка %s" % bid
		return
	# ── ЭКОНОМИКА v2: загоны, рынок, склады (RedEconomy, ручка ai_eco_v2) ──
	if eco.on() and eco.build_step(castle, crew):
		return
	# ── ВЫШКИ НА ОПОРНЫХ ТОЧКАХ: брод и рудник (RedTactics, ai_strongpoint) ──
	if tac.build_step(castle, crew):
		return

	# ── ДОМА — ЕДИНСТВЕННЫЙ ИСТОЧНИК ЕДЫ ИИ (ТЗ 29.09.2026, п. 1) ───────────
	# Первые четыре — сразу за стрелковой, остальные — вперемешку с башнями
	# (одна стройка за раз, см. выше), пока не наберётся AI_HOUSES.
	# Снесённый дом (houses ниже пика) отстраивается первым
	var houses_q: int = houses + _sites_count("house")
	# ── НОВЫЕ КРЕПОСТИ У РУДНИКОВ И ИХ ВЫШКИ (ТЗ 05.11.2026, п. 7) ──────────
	# После первых домов и пограничных башен, до остальных домов: одна стройка
	# за раз, крепость не чаще AI_CASTLE2_GAP_SEC — поток домов не запирается
	if castles.on() and houses >= _AICfg.AI_CASTLE2_HOUSES \
			and castles.build_step(castle, houses, towers + _sites_count("tower")):
		return
	if houses_q < _AICfg.AI_HOUSES and ("house" in lost or houses < 4 or towers >= scn.towers() \
			or ResourceManager.get_amount(my_f, Constants.RESOURCE_FOOD) < _AICfg.AI_FOOD_RESERVE):
		if _start_site("house", _house_spot(castle, houses_q), false, crew):
			if "house" in lost:
				rebuild_sites += 1
			last_action += "|заложен дом (%d)" % (houses_q + 1)
			return
	# ── БАШНИ НА ГРАНИЦЕ (спринт 17) ────────────────────────────────────────
	# После стрелковой: AI_TOWERS сторожевых башен на доле пути к базе игрока,
	# разнесённых вбок. Стройка одна за раз (см. выше), поэтому башни идут по
	# одной, а между ними — исследования кузницы по обычному кругу
	# Сценарий добавляет вышки (towers_add) — лишние встают кольцом у крепости
	if _AICfg.AI_BUILD_TOWERS and towers + _sites_count("tower") < scn.towers() + _surplus_towers():
		var spot4: Vector3 = _tower_spot(castle, towers + _sites_count("tower"))
		if spot4.x != INF and _start_site("tower", spot4, false, crew):
			if "tower" in lost:
				rebuild_sites += 1
			last_action += "|заложена башня на границе"
			return

	# Резерв дерева под найм — и для общих улучшений (см. _army_wood_ok)
	if not _army_wood_ok():
		_buy_squad_abilities()
		return
	for slot in _UCfg.UPGRADE_SLOTS:
		var d: Dictionary = slot
		var uid: String = String(d.get("id", ""))
		if GameManager.can_research(my_f, uid):
			if smithy.research(uid):
				last_action += "|исследование %s" % uid
				return

	_research_forge(smithy)
	_buy_squad_abilities()

# ═════════════════════════════════════════════════════════════════════════════
# СПОСОБНОСТИ-РЕЖИМЫ: ДОКУПИТЬ И ВКЛЮЧИТЬ
# ═════════════════════════════════════════════════════════════════════════════
# Двухступенчатая схема (исследование фракции + покупка отрядом) у игрока
# замыкается кликом по панели. У ИИ панели нет, и без этого прохода он честно
# исследовал бы «Залповый огонь» и не применил его ни разу.
#
# Включаем СРАЗУ после покупки: выбор «залпом или вразнобой» — это тактика на
# уровне, до которого ИИ не поднимался ни в одной другой механике, а залп по
# плотному строю выгоден почти всегда. Если понадобится разбор «когда выгодно» —
# это будет отдельное решение с отдельным замером, а не догадка здесь
func _buy_squad_abilities() -> void:
	if not _AICfg.AI_BUY_SQUAD_ABILITIES:
		return
	for sq in GameManager.squads_of_faction(my_f):
		var d: Dictionary = sq
		var sid: int = int(d.get("id", 0))
		var uid: String = String(d.get("type", ""))
		if sid <= 0 or uid.is_empty():
			continue
		var node: Dictionary = _FCfg.toggle_ability_of(uid)
		if node.is_empty():
			continue
		var nid: String = String(node.get("id", ""))
		if not GameManager.is_researched(my_f, nid):
			continue
		if not GameManager.squad_has_ability(sid, nid):
			# Резерв: прокачанный режим у трёх отрядов хуже, чем пополнение
			var gold: float = ResourceManager.get_amount(
				my_f, Constants.RESOURCE_GOLD)
			var cost: float = _FCfg.squad_unlock_cost(node)
			if gold - cost <= _AICfg.AI_ABILITY_GOLD_RESERVE:
				continue
			if not GameManager.squad_buy_ability(sid, nid):
				continue
			last_action += "|куплен режим %s отряду %d" % [nid, sid]
		if not GameManager.squad_ability_on(sid, nid):
			GameManager.squad_set_ability(sid, nid, true)

# ═════════════════════════════════════════════════════════════════════════════
# ДРЕВО КУЗНИЦЫ: ИИ ТОЖЕ УЧИТСЯ
# ═════════════════════════════════════════════════════════════════════════════
# Здесь была дыра, а не недоработка баланса. Цикл выше перебирает ПЛОСКИЕ слоты
# (_UCfg.UPGRADE_SLOTS) — наследство от старой кузницы, там всего несколько
# позиций, причём первая из них навсегда закрыта заглушкой "requires" (см.
# CLAUDE.md, «Never index UPGRADE_SLOTS[0]»). Вся настоящая наука переехала в
# древо (forge_config: 4 рода войск × 20 узлов), и ИИ не покупал из неё НИЧЕГО.
# На длинной партии это означало прокачанного игрока против ИИ с базовыми
# характеристиками — и списывалось на «ИИ слабый», хотя механика просто не была
# ему подключена.
#
# Узел древа И ЕСТЬ слот улучшения: _UCfg.get_upgrade_slot() падает в
# forge_config.get_node(), поэтому ни Smithy.research, ни GameManager.can_research
# менять не пришлось — доступность, цена, очередь и накопление бонусов работают
# ровно так же, как у игрока.
func _army_wood_ok() -> bool:
	if not _peace_over:
		return true
	return ResourceManager.get_amount(my_f, Constants.RESOURCE_WOOD) \
		> _AICfg.AI_RESEARCH_WOOD_RESERVE

func _research_forge(smithy: Smithy) -> void:
	if not _AICfg.AI_RESEARCH_FORGE or smithy == null:
		return
	# Резерв на найм: прокачанная армия из трёх человек проигрывает
	# необученной из тридцати
	if ResourceManager.get_amount(my_f, Constants.RESOURCE_GOLD) \
			<= _AICfg.AI_RESEARCH_GOLD_RESERVE:
		return
	if not _army_wood_ok():
		return
	var best_id := ""
	var best_score := 0.0
	# Только те рода войск, которые ИИ реально нанимает: качать ветку монаха,
	# которого нет в SQUAD_LIMIT, — это выкинутое золото. Плюс экономические
	# ветки из AI_FORGE_EXTRA_BRANCHES: рабочий в combat_types() не значится, но
	# он есть у ИИ всегда и с первой минуты
	var branches: Array = _AICfg.combat_types().duplicate()
	branches.append_array(_AICfg.AI_FORGE_EXTRA_BRANCHES)
	for t in branches:
		var uid: String = String(t)
		for n in _FCfg.tree(uid):
			var node: Dictionary = n
			var nid: String = String(node.get("id", ""))
			if nid.is_empty():
				continue
			# can_research сам проверит и предпосылки, и «весь ряд» у колонки D,
			# и то, что узел не куплен и не в очереди
			if not GameManager.can_research(my_f, nid):
				continue
			var score := 0.0
			# У экономических веток (рабочий) считается только экономика: HP и
			# броня рабочего — не повод для ИИ жечь золото раньше армии
			# (ТЗ 24.09.2026: живучесть рабочего переехала в его древо)
			var eco_only: bool = not _AICfg.combat_types().has(uid)
			for key in _AICfg.AI_FORGE_WEIGHTS:
				if eco_only and String(key) in ["bonus_health", "bonus_armor", "bonus_attack", "bonus_defense", "bonus_speed"]:
					continue
				score += float(node.get(String(key), 0.0)) * float(_AICfg.AI_FORGE_WEIGHTS[key])
			if score <= 0.0:
				continue
			# Дешёвое при равной пользе предпочтительнее: делим на цену золота,
			# чтобы ИИ шёл по древу снизу вверх, а не упирался в дорогой узел
			var gold: float = maxf(float(node.get("cost_gold", 0.0)), 1.0)
			score /= gold
			if score > best_score:
				best_score = score
				best_id    = nid
	if best_id.is_empty():
		return
	if smithy.research(best_id):
		last_action += "|исследование древа %s" % best_id

# ─────────────────────────────────────────────────────────────────────────────
# НАЙМ ВОЙСК ДО ЛИМИТОВ
# ─────────────────────────────────────────────────────────────────────────────
## Сколько заказов этого типа ИИ уже оформил и ещё не получил на руки.
## Считает и очередь производства, и отряд, который ПРЯМО СЕЙЧАС выходит из
## ворот шеренгами (см. Building.in_progress_count): без второго слагаемого ИИ
## в этом окне видел заказ пропавшим и набирал лишние отряды сверх лимита
func _queued_count(bld: Building, unit_id: String) -> int:
	return bld.in_progress_count(unit_id)

## Сколько заказов у здания «в работе». НЕ длина очереди: между окончанием
## производства и выходом отряда из ворот очередь уже пуста, а отряда на карте
## ещё нет (выход идёт шеренгами, см. Building.ROW_RELEASE_SEC). В это окно ИИ
## считал себя свободным и ставил дубль — замер qa_ai показывал семь отрядов
## копейщиков при лимите в три
func _queued_orders(bld: Building) -> int:
	return bld.orders_in_progress()

func _train_army(castle: Castle) -> void:
	# Бригада ниже пола — еда копится на рабочих, армия ждёт (red_recovery):
	# копейщик за 35 еды съедал каждую каплю, и до 50 на рабочего не доходило
	if _OptEA.red_recovery and workers_short and _living_workers() < _AICfg.AI_WORKER_FLOOR:
		return
	var barracks: Building = null
	var archery: Building = null
	var stable: Building = null
	var workshop: Building = null
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b):
			continue
		if b is Barracks:
			barracks = b as Building
		elif b is Building and (b as Building).building_id == "archery":
			archery = b as Building
		elif b is Building and (b as Building).building_id == "stable":
			stable = b as Building
		elif b is Building and (b as Building).building_id == "siege_workshop":
			workshop = b as Building

	# Всадники — из конюшни, катапульты — из мастерской (ТЗ 09.11.2026, второе письмо)
	for pair in [[stable, "horseman"], [workshop, "catapult"]]:
		var nb: Building = pair[0]
		if nb != null and _queued_orders(nb) < _AICfg.MAX_QUEUED_ORDERS:
			var nneed := _most_needed([String(pair[1])], nb)
			if nneed != "" and nb.train_from_config(nneed):
				last_action += "|заказ отряда %s (%s)" % [nneed, nb.building_id]

	# Копейщики идут из барака, лучники — из стрелковой (а до неё — из
	# замка), рыцари — из замка: очереди работают параллельно
	if barracks != null and _queued_orders(barracks) < _AICfg.MAX_QUEUED_ORDERS:
		var need := _most_needed(["spearman", "swordsman"], barracks)
		if need != "" and barracks.train_from_config(need):
			last_action += "|заказ отряда %s (барак)" % need

	if archery != null and _queued_orders(archery) < _AICfg.MAX_QUEUED_ORDERS:
		var aneed := _most_needed(["archer"], archery)
		if aneed != "" and archery.train_from_config(aneed):
			last_action += "|заказ отряда %s (стрелковая)" % aneed

	# Пока бригада ниже цели, очередь замка — рабочим (см. _economy)
	if not workers_short and _queued_orders(castle) < _AICfg.MAX_QUEUED_ORDERS:
		var kinds: Array = ["warrior"] if archery != null else ["warrior", "archer"]
		var wneed := _most_needed(kinds, castle)
		if wneed != "" and castle.train_from_config(wneed):
			last_action += "|заказ отряда %s (замок)" % wneed

## Какой тип нужнее: у кого больше не хватает отрядов до лимита.
## Уже заказанные отряды учитываются, иначе ИИ ставит их пачкой.
func _most_needed(types: Array, bld: Building) -> String:
	var best := ""
	var best_gap := 0
	for t in types:
		var uid: String = String(t)
		var limit: int = _Diff.ai_squad_limit(uid)
		if limit <= 0:
			continue
		if _OptEA.coop_ally_even and Constants.alliances_on and Constants.allied(my_f, Constants.FACTION_PLAYER):
			limit = maxi(int(roundf(float(limit) * _OptEA.coop_ally_army_k)), 1)
		else:
			limit += _surplus_squads(uid)
		var have: int = squad_count(uid) + _queued_count(bld, uid)
		var gap: int = limit - have
		if gap > best_gap:
			best_gap = gap
			best = uid
	return best

# ─────────────────────────────────────────────────────────────────────────────
# ПРИКАЗЫ ОТРЯДАМ
# ─────────────────────────────────────────────────────────────────────────────

## Мирная фаза: всё стоит дома и никого не трогает
func _hold_everyone_home(castle: Castle) -> void:
	# МИРНАЯ ФАЗА: все дома, кроме ОДНОЙ вылазки вне баз — на троллей ради
	# опыта (сценарий карты 13.09.2026: стычки только за пределами баз и не
	# больше SORTIE_ARMY_FRACTION армии; охотник — один отряд)
	var pool: Array = []
	for s0 in squads:
		if String((s0 as Dictionary)["role"]) != ROLE_RETREAT:
			pool.append(s0)
	if red.ai == null:
		red.ai = self
	pool = red.assign_hunt(pool, castle)
	_assign_home_posts(castle, pool)
	_apply_orders()

func _command_squads(castle: Castle) -> void:
	var rally := _rally_point()
	var ready := army_ready()
	if ready and not _lake_taken:
		# Лимит набран — волна пошла. Тактика выбирается на волну
		_tactic = _AICfg.tactic_for_wave(_wave_index)

	# Проверка «центр карты взят»: своих у озера есть, боевых игрока — нет
	if _AICfg.PUSH_BASE_AFTER_LAKE_WIN:
		_lake_taken = _own_near(rally) > 0 and _player_combat_near(rally) == 0

	# Гарнизон: первые HOME_GUARD_PER_TYPE отрядов каждого типа
	var per_type: Dictionary = {}
	var home: Array = []
	var field: Array = []
	for s in squads:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var seen: int = int(per_type.get(uid, 0))
		per_type[uid] = seen + 1
		if seen < _AICfg.home_guard(uid):
			home.append(sq)
		else:
			field.append(sq)

	# ── СБОР ПЕРЕД АТАКОЙ ───────────────────────────────────────────────────
	# Лимит набран — это ещё не волна: отряды в этот момент могут быть
	# размазаны от барака до озера. Пока на точке сбора не собралась
	# MUSTER_FRACTION волны, все идут К НЕЙ, а не на базу игрока.
	# Защёлка _wave_out нужна, чтобы уже вышедшая волна не разворачивалась
	# обратно, когда доля просядет из-за потерь
	if _AICfg.AI_MUSTER_BEFORE_ATTACK and not _wave_out:
		if (ready or _lake_taken) and _mustered(field, rally):
			_wave_out = true
			last_action += "|волна собрана, общий выход"
			_scn_wave_launched()
	if field.is_empty():
		_wave_out = false          # волны нет — сбор начинается заново
		march.reset()
	var attacking: bool = (ready or _lake_taken) 		and (_wave_out or not _AICfg.AI_MUSTER_BEFORE_ATTACK)

	# Куда идут излишки/волна
	var target_pos := rally
	var role := ROLE_FIELD
	if attacking:
		# Цель штурма: база игрока; сценарий «Атака» — по очереди волн и деревня орды
		var base := _scn_assault_base()
		if base != Vector3.ZERO:
			target_pos = base
			role = ROLE_ASSAULT
	elif not _AICfg.SEND_SURPLUS_TO_LAKE:
		# Излишки велено копить дома — они тоже встают на кольцо обороны
		for s in field:
			home.append(s)
		field = []

	# Посты раздаются, когда итоговое число домашних отрядов уже известно:
	# иначе индекс заворачивался по кругу и два отряда получали одну точку
	_assign_home_posts(castle, home)

	if field.is_empty():
		_apply_orders()
		return

	# ── ФРОНТОМ К АРМИИ ИГРОКА, А НЕ К ЕГО ЗДАНИЮ ───────────────────────────
	# Курс задаёт ориентацию ВСЕГО боевого порядка: по нему считаются и глубина
	# эшелонов, и разнос флангов, и направление взгляда каждого отряда. Пока он
	# брался от замка к замку, стена копий могла встретить армию боком — лучники
	# оказывались не за спинами своих, а сбоку. Точка прицеливания ищется от
	# ЦЕНТРА МАСС ВОЛНЫ и по уже собранной за этот кадр сетке, то есть стоит
	# один скан на такт, а не обход групп
	var wave_c := _field_centroid(field)
	if attacking and _AICfg.AI_FACE_PLAYER_ARMY and wave_c != Vector3.ZERO:
		var seen = GameManager.army.nearest_of_side(wave_c.x, wave_c.z,
			_foe_f, _AICfg.ARMY_AIM_RADIUS)
		if seen != null:
			target_pos = (seen as Node3D).global_position
			last_action += "|строй фронтом к армии игрока"
	# Курс волны и раскладка по тактике
	var course := target_pos - (wave_c if wave_c != Vector3.ZERO else castle.global_position)
	course.y = 0.0
	if course.length() < 0.01:
		course = Vector3.FORWARD
	course = course.normalized()
	var right := Vector3(-course.z, 0.0, course.x)

	# Сколько отрядов каждого типа идёт в волне — нужно, чтобы развести их
	# в ЛИНИЮ, а не свалить все в одну точку (раньше 4 отряда копейщиков
	# получали одну и ту же цель и лезли друг на друга)
	var per_type_total: Dictionary = {}
	for s in field:
		var uid: String = String((s as Dictionary)["type"])
		per_type_total[uid] = int(per_type_total.get(uid, 0)) + 1

	var per_type_idx: Dictionary = {}
	var plan: Array = []          # [sq, tgt, uid] — цели волны до разноса
	# Номер места внутри рода — по близости к прежней точке (red_stable_slots)
	var slot_of: Dictionary = {}
	if _OptEA.red_stable_slots:
		var by_t: Dictionary = {}
		for fi in range(field.size()):
			var u0: String = String((field[fi] as Dictionary)["type"])
			if not by_t.has(u0):
				by_t[u0] = []
			(by_t[u0] as Array).append(fi)
		for u1 in by_t:
			var gi: Array = by_t[u1]
			var grp: Array = []
			for fi2 in gi:
				grp.append(field[int(fi2)])
			var n1: int = grp.size()
			var pts: Array = []
			for k1 in range(n1):
				var sd: float = -1.0 if k1 % 2 == 0 else 1.0
				var o1 := _AICfg.tactic_offset(_tactic, String(u1), course, sd)
				var ce: float = float(k1) - float(n1 - 1) * 0.5
				o1 += right * (ce * maxf(SQUAD_LATERAL_STEP, _screen_step_for(String(u1))))
				pts.append(target_pos + o1)
			var mt: PackedInt32Array = _stable_match(grp, pts, role)
			for a1 in range(n1):
				slot_of[int(gi[a1])] = mt[a1]
	var fidx: int = -1
	for s in field:
		fidx += 1
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var i: int = int(per_type_idx.get(uid, 0))
		per_type_idx[uid] = i + 1
		if slot_of.has(fidx):
			i = int(slot_of[fidx])
		var n: int = int(per_type_total[uid])
		# Фланговые отряды одного типа делятся между левым и правым краем
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var off := _AICfg.tactic_offset(_tactic, uid, course, side)
		# Разнос по фронту внутри своего типа: центрируем ряд отрядов.
		# Шаг не уже самого отряда — иначе волна копейщиков схлопывается в
		# кучу ещё на марше (та же арифметика, что и у заслона)
		var centered: float = float(i) - float(n - 1) * 0.5
		off += right * (centered * maxf(SQUAD_LATERAL_STEP, _screen_step_for(uid)))
		plan.append([sq, target_pos + off, uid])
	# ── ОТРЯДЫ ОДНОГО РОДА НЕ ВСТАЮТ НА ОДНУ ТОЧКУ (аудит 27.10.2026) ──────
	# Фланговый сдвиг тактики (±flank) и центрированный ряд складываются, и
	# при 6-8 отрядах рода на полном лимите 29 соседние места ряда ложились
	# друг на друга (qa_ai 6 «deep_column»: зазор 0.2 м). Внутри рода места
	# разводятся по фронту не теснее шага ряда, середина ряда не сдвигается
	if _OptEA.ai_wave_despread:
		_despread_plan(plan, target_pos, right)
	# ── МАРШ ПРИВАЛАМИ (RedMarch, ai_wave_stages): пока волна на привале,
	# весь план стоит на точке привала, клещей нет
	var halting: bool = false
	if _OptEA.ai_wave_stages:
		if attacking:
			if not march.launched:
				march.launch(wave_c if wave_c != Vector3.ZERO else castle.global_position, target_pos)
			march.stage(plan, target_pos, wave_c)
			halting = march.active
			if halting:
				last_action += "|волна на привале %d" % (march.leg + 1)
		elif march.launched:
			march.reset()
	# ── БЛОК (RedFront, red_front_block): места кирпичом вокруг одного якоря с
	# одним курсом — на привале его ставит RedMarch, у цели и на точке сбора —
	# здесь, курс у цели замерзает (поворот больше RED_BLOCK_TURN_DEG)
	var blk: bool = _OptEA.red_front_block and not (attacking and scn.assault_group() > 0)
	if blk and not halting:
		front.layout(plan, front.steady_anchor(GameManager.land_target(target_pos)), front.steady_face(course))
	# ── КЛЕЩИ (RedTactics, ai_pincer): крылья за край чужого фронта и в тыл
	if attacking and not halting:
		tac.pincer(plan, target_pos, course, wave_c)
	# ── ШТУРМ ГРУППАМИ (сценарий «Атака»): группы по assault_group отрядов
	# выходят по очереди, остальные ждут на точке сбора резервом
	var grouped: bool = attacking and scn.assault_group() > 0
	var held: Dictionary = _scn_hold_groups(plan, rally, target_pos) if grouped else {}
	var pi: int = -1
	var released: Array = []
	for p in plan:
		pi += 1
		var sq: Dictionary = p[0]
		var tgt: Vector3 = p[1]
		if grouped:
			var hv: Variant = held.get(pi)
			if hv != null:
				_set_role(sq, ROLE_FIELD, hv as Vector3)
				continue
			released.append(sq)
			# Группа идёт сама: «ждать остальных» по центру волны (где стоит
			# резерв) задержало бы её у точки сбора
			if _OptEA.red_hq and _rhq_holds(sq):
				continue
			_set_role(sq, tac.wing_role(sq, role), tgt)
			continue
		# ── ВОЛНА ДЕРЖИТСЯ ВМЕСТЕ (ТЗ 27.10.2026, разд. 4, ручка ai_wave_hold) ─
		# Отряд, ушедший вперёд центра волны дальше WAVE_LEAD_MAX и не в
		# бою, ждёт остальных: цель — где стоит. Иначе волна приходила к
		# противнику по одному отряду (разные точки старта, стычки по пути)
		if attacking and not halting and _OptEA.ai_wave_hold and wave_c != Vector3.ZERO:
			var c0: Vector3 = _squad_centroid(sq["members"])
			var lead: float = (c0.x - wave_c.x) * course.x + (c0.z - wave_c.z) * course.z
			if lead > _AICfg.WAVE_LEAD_MAX and not _in_melee(sq) and not sq.has("wing"):
				tgt = c0
				wave_holds += 1
		# Заслон штаба держит свой пост-линию — роль волны его не перебивает
		if _OptEA.red_hq and attacking and _rhq_holds(sq):
			continue
		var bf: Vector3 = Vector3.ZERO
		if blk and not sq.has("wing"):
			bf = sq.get("blk_face", Vector3.ZERO)
		_keep_settled = true
		_set_role(sq, tac.wing_role(sq, role) if attacking else role, tgt, bf)
		_keep_settled = false
	# ── ШТАБ КРАСНЫХ (ТЗ 02.11.2026, ручка red_hq): на подходе к чужим — план
	# ArmyHQ поверх волны: цель каждому отряду, кулак/нажим/башни/заслон
	if _OptEA.red_hq and attacking and not halting:
		var sqs: Array = []
		for p2 in plan:
			sqs.append(p2[0])
		# Штурм группами: штаб планирует только выпущенные группы, от их центра
		if grouped:
			sqs = released
			if not released.is_empty():
				wave_c = _field_centroid(released)
		_red_hq_tick(sqs, wave_c, course)
	else:
		_red_hq_clear()
	_apply_orders()

# ═════════════════════════════════════════════════════════════════════════════
# ШТУРМ СЦЕНАРИЯ «АТАКА» (ТЗ 13.11.2026, scripts/ai/RedScenario.gd)
# ═════════════════════════════════════════════════════════════════════════════
## Волна собрана и выходит: счёт волн, выбор цели, группы — заново
func _scn_wave_launched() -> void:
	scn_waves += 1
	scn_groups_out = 0
	_scn_group_t = -1.0e9
	if not scn.goblin_targets():
		scn_objective = "player"
		return
	var pb: Vector3 = _player_base_pos()
	var gb: Vector3 = _goblin_base_pos()
	if gb == Vector3.ZERO:
		scn_objective = "player"
	elif pb == Vector3.ZERO:
		scn_objective = "goblin"
	elif scn_waves == 1:
		# Первая волна — на ближнюю из двух баз, дальше — по очереди
		scn_objective = "goblin" if _home_pos.distance_to(gb) < _home_pos.distance_to(pb) else "player"
	else:
		scn_objective = "player" if scn_objective == "goblin" else "goblin"
	last_action += "|волна %d: цель — %s" % [scn_waves, "деревня орды" if scn_objective == "goblin" else "база игрока"]

## Куда идёт штурм: база игрока (classic) или деревня орды (сценарий «Атака»)
func _scn_assault_base() -> Vector3:
	var pb: Vector3 = _player_base_pos()
	if not scn.goblin_targets() or scn_objective != "goblin":
		return pb
	var gb: Vector3 = _goblin_base_pos()
	return gb if gb != Vector3.ZERO else pb

## Ближняя к крепости живая хижина-крепость орды; Vector3.ZERO — деревни нет
func _goblin_base_pos() -> Vector3:
	var best := Vector3.ZERO
	var bd := INF
	for b in main.get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
		if not is_instance_valid(b) or not (b is Castle) or (b as Castle).is_dead():
			continue
		if not (b as Castle).is_stronghold():
			continue
		var d: float = _home_pos.distance_to((b as Node3D).global_position)
		if d < bd:
			bd = d
			best = (b as Node3D).global_position
	return best

## Какие отряды плана ещё ждут своей группы: номер в плане → точка ожидания
## (место плана, сжатое к точке сбора). Группа — assault_group отрядов по
## возрастанию sid (номер группы не скачет между тактами); следующая выходит
## через group_gap_sec после прошлой
func _scn_hold_groups(plan: Array, rally: Vector3, target_pos: Vector3) -> Dictionary:
	var g: int = maxi(scn.assault_group(), 1)
	var order: Array = []
	for i in range(plan.size()):
		order.append([_sid_of(plan[i][0]), i])
	order.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	var groups: int = int(ceil(float(plan.size()) / float(g)))
	if scn_groups_out <= 0:
		scn_groups_out = 1
		_scn_group_t = clock
		scn_group_launches += 1
		last_action += "|штурм: группа 1 из %d" % groups
	elif scn_groups_out < groups and clock - _scn_group_t >= scn.group_gap_sec():
		scn_groups_out += 1
		_scn_group_t = clock
		scn_group_launches += 1
		last_action += "|штурм: группа %d из %d" % [scn_groups_out, groups]
	var out: Dictionary = {}
	for rank in range(order.size()):
		if rank / g < scn_groups_out:
			continue
		var i: int = int(order[rank][1])
		var off: Vector3 = (plan[i][1] as Vector3) - target_pos
		out[i] = GameManager.land_target(rally + off * 0.5)
	return out

## Развести места одного рода по фронту: сортировка по боковой координате,
## соседи не теснее шага рода, середина ряда остаётся на месте
func _despread_plan(plan: Array, origin: Vector3, right: Vector3) -> void:
	var by_type: Dictionary = {}
	for k in range(plan.size()):
		var uid: String = plan[k][2]
		var lst: Variant = by_type.get(uid)
		if lst == null:
			lst = []
			by_type[uid] = lst
		(lst as Array).append(k)
	for uid in by_type:
		var idx: Array = by_type[uid]
		if idx.size() < 2:
			continue
		var step: float = maxf(SQUAD_LATERAL_STEP, _screen_step_for(String(uid)))
		var lat: Array = []
		for k in idx:
			var t: Vector3 = plan[k][1]
			lat.append([(t.x - origin.x) * right.x + (t.z - origin.z) * right.z, k])
		lat.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var mean0 := 0.0
		for e in lat:
			mean0 += float(e[0])
		mean0 /= float(lat.size())
		var fixed: Array = [float(lat[0][0])]
		for j in range(1, lat.size()):
			fixed.append(maxf(float(lat[j][0]), float(fixed[j - 1]) + step))
		var mean1 := 0.0
		for v in fixed:
			mean1 += float(v)
		mean1 /= float(fixed.size())
		for j in range(lat.size()):
			var k: int = int(lat[j][1])
			var shift: float = float(fixed[j]) - mean1 + mean0 - float(lat[j][0])
			if absf(shift) > 0.01:
				plan[k][1] = (plan[k][1] as Vector3) + right * shift

# ═════════════════════════════════════════════════════════════════════════════
# ОБОРОНИТЕЛЬНЫЙ РЕЖИМ (DEFENSIVE_MODE)
# ═════════════════════════════════════════════════════════════════════════════
# ИИ не ходит на базу игрока вовсе. Его задача — держать СВОЮ ПОЛОВИНУ КАРТЫ:
#   • HOME_GUARD_PER_TYPE отрядов каждого типа стоят кольцом у замка;
#   • PATROL_SQUADS отрядов ходят по кругу вдоль рубежа;
#   • всё остальное выстраивается ЗАСЛОНОМ поперёк направления на базу игрока,
#     на MAP_CONTROL_FRACTION пути от своего замка (при 0.5 — ровно центр карты,
#     то есть озеро).
# Контратака ограничена радиусом DEFENSE_ENGAGE_RADIUS вокруг рубежа: враг,
# зашедший в зону, получает бой, ушедший — не преследуется.
# ═════════════════════════════════════════════════════════════════════════════

## Точка рубежа обороны — на доле пути от своего замка к базе игрока
## Курс «на противника» от произвольной точки. Замка может не быть вовсе
func _course_from(home: Vector3) -> Vector3:
	var base := _player_base_pos()
	var c := base - home
	c.y = 0.0
	if c.length() < 0.01:
		return Vector3.FORWARD
	return c.normalized()

func _defense_center(castle: Castle) -> Vector3:
	if castle == null:
		return _rally_point()
	var base := _player_base_pos()
	if base == Vector3.ZERO:
		return _rally_point()
	var c := castle.global_position
	# Доля пути — от сценария («Защита» — у подножия базы; classic — конфиг)
	var p: Vector3 = c.lerp(base, clampf(scn.map_control(), 0.05, 0.95))
	p.y = 0.0
	# Рубеж не должен лечь в озеро: точка в воде недостижима
	return GameManager.land_target(p)

## Направление «на противника» от замка — вдоль него строится глубина заслона
func _defense_course(castle: Castle) -> Vector3:
	var base := _player_base_pos()
	if castle == null or base == Vector3.ZERO:
		return Vector3.FORWARD
	var course := base - castle.global_position
	course.y = 0.0
	if course.length() < 0.01:
		return Vector3.FORWARD
	return course.normalized()

# ═════════════════════════════════════════════════════════════════════════════
# ТАКТИЧЕСКИЙ СЦЕНАРИЙ 2: ПОСЛЕДНИЙ РУБЕЖ У ЗАМКА
# ═════════════════════════════════════════════════════════════════════════════
# Когда центр карты потерян и у игрока перевес, держать растянутый заслон
# посреди поля бессмысленно: его обходят и перемалывают по частям. ИИ отводит
# войска и собирает КОМПАКТНЫЙ порядок прямо перед своим замком:
#
#            ← фронт (на противника)
#     [рыцари]                          [рыцари]      ← фланги, манёвр
#          ██████ копейщики, стойка ЗАЩИТА ██████     ← щиты и фаланга
#                 ▒▒▒ лучники ▒▒▒                     ← за спиной пехоты
#                     [ЗАМОК]
#
# Копейщики в обороне держат фалангу и принимают удар, лучники стоят ЗА ними
# и стреляют из-за строя, рыцари стоят на флангах и оттуда же контратакуют.
# Как только противник входит в радиус контратаки, флангам разрешается бить —
# это и есть «плотная контратака» из задания.
# ═════════════════════════════════════════════════════════════════════════════

## Насколько силы игрока должны превосходить силы ИИ у рубежа, чтобы тот
## отступил к замку. 1.35 — «заметный перевес», а не случайный разведчик
const LAST_STAND_RATIO := 1.35
## Глубина построения перед замком, метры
const STAND_LINE_DIST  := 14.0   # шеренга копейщиков
const STAND_BOW_DIST   := 8.0    # лучники — ближе к замку, за спиной пехоты
const STAND_FLANK_DIST := 11.0   # рыцари — по краям
const STAND_FLANK_SIDE := 13.0   # разнос флангов от оси
## Ширина шеренги копейщиков, метры
const STAND_LINE_WIDTH := 20.0

## Идёт ли последний рубеж прямо сейчас (для отчёта стенда)
var last_stand: bool = false

## Центр потерян и у игрока перевес — пора отходить к замку.
## Гистерезис: выйти из режима труднее, чем войти, иначе ИИ метался бы между
## рубежом и замком на каждом такте размышления
func _should_last_stand(castle: Castle) -> bool:
	if castle == null:
		return false
	var center := _defense_center(castle)
	var mine: int = _own_near(center)
	var theirs: int = _player_combat_near(center)
	if last_stand:
		# Возвращаемся на рубеж, только когда противника там уже нет
		return theirs > 0
	if theirs <= 0:
		return false
	# Своих у рубежа не осталось вовсе — центр потерян
	if mine == 0:
		return true
	return float(theirs) >= float(mine) * LAST_STAND_RATIO

## Построение у замка: копейщики стеной, лучники за ними, рыцари по флангам
func _command_last_stand(castle: Castle) -> void:
	_command_last_stand_at(castle.global_position)

## Тот же последний рубеж, но вокруг ПРОИЗВОЛЬНОЙ точки: замка может уже не
## быть (см. _no_castle), а рубеж всё равно нужен
## ── РАССЕИВАНИЕ ПОСЛЕ БОЯ (заказ владельца 10.09.2026) ────────────────────
## Отряды расходятся ПО МЕСТНОСТИ вокруг якоря сеткой с шагом SCATTER_STEP и
## встают шеренгами (курс — от якоря наружу), а не сваливаются в одну точку.
## Точка каждого прогоняется через land_target: в воду и за край карты не
## уходит. Приказ — обычный марш строем (_issue_squad_move), поэтому дальше
## работает вся штатная механика: разметка, смыкание рядов, разведение отрядов
const SCATTER_STEP := 16.0
const SCATTER_COLS := 5

func _command_scatter_at(anchor: Vector3) -> void:
	var course := _course_from(anchor)
	var right := Vector3(-course.z, 0.0, course.x)
	var i := 0
	for s in squads:
		var sq: Dictionary = s
		var col: int = i % SCATTER_COLS
		var row: int = i / SCATTER_COLS
		var lateral: float = (float(col) - float(SCATTER_COLS - 1) * 0.5) * SCATTER_STEP
		var back: float = float(row) * SCATTER_STEP
		var spot: Vector3 = GameManager.land_target(
			anchor + right * lateral - course * back)
		_set_role(sq, ROLE_PATROL, spot, course)
		i += 1

func _command_last_stand_at(home: Vector3) -> void:
	var course := _course_from(home)
	var right := Vector3(-course.z, 0.0, course.x)

	# Раскладка по родам войск: у каждого своя линия и свой порядковый номер
	var idx: Dictionary = {}
	var total: Dictionary = {}
	for s in squads:
		var uid: String = String((s as Dictionary)["type"])
		total[uid] = int(total.get(uid, 0)) + 1

	for s in squads:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var i: int = int(idx.get(uid, 0))
		idx[uid] = i + 1
		var n: int = maxi(int(total.get(uid, 1)), 1)
		var centered: float = float(i) - float(n - 1) * 0.5
		# Шаг между отрядами одного рода — не уже самого отряда (см. _screen_step_for).
		# STAND_LINE_WIDTH при семи отрядах копейщиков давала 2.9 м на отряд
		# шириной 8.7 м: последний рубеж собирался в ту же кучу, от которой
		# лечили заслон у базы
		var stand_step: float = maxf(STAND_LINE_WIDTH / float(n), _screen_step_for(uid))
		var spot: Vector3
		match uid:
			"archer":
				# ЗА СПИНОЙ ПЕХОТЫ: стреляют из-за строя, сами под удар не идут
				spot = home + course * STAND_BOW_DIST + right * (centered * stand_step)
			"warrior":
				# ФЛАНГИ: рыцари чередуют левый и правый край
				var side: float = -1.0 if i % 2 == 0 else 1.0
				spot = home + course * STAND_FLANK_DIST \
					+ right * (side * STAND_FLANK_SIDE + centered * 2.0)
			_:
				# КОПЕЙЩИКИ — СТЕНА ЩИТОВ И ФАЛАНГА поперёк направления удара
				spot = home + course * STAND_LINE_DIST + right * (centered * stand_step)
		_keep_settled = true
		_set_role(sq, ROLE_LINE, GameManager.land_target(spot), course)
		_keep_settled = false
	_apply_orders()

# ═════════════════════════════════════════════════════════════════════════════
# МАКРО-СОСТОЯНИЕ: ОТВОЕВАТЬ ЦЕНТР КАРТЫ
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: игрок захватывает центр, ИИ садится в глухую оборону у базы
# и не выходит из неё, даже восстановив армию до лимита.
#
# Так и было устроено. DEFENSIVE_MODE знал два состояния, и оба оборонительные:
# «держать рубеж» (_command_squads_defensive) и «последний рубеж у замка»
# (_command_last_stand). Хуже того, переход между ними ОДНОСТОРОННИЙ по смыслу:
# _should_last_stand выходит из последнего рубежа, только когда противника у
# рубежа не осталось вовсе, — а он и не уйдёт, если центр его. Армия при этом
# исправно набиралась до полного лимита и стояла.
#
# ТРЕТЬЕ СОСТОЯНИЕ. Два условия, оба обязательны:
#   • центр карты контролирует игрок (его бойцы там есть, наших меньше);
#   • армия ИИ набрана от RECAP_ARMY_FRACTION лимита (по БОЙЦАМ, не по отрядам).
# Тогда дома остаётся RECAP_HOME_GUARD отрядов на род, а всё остальное идёт
# ЕДИНЫМ ФРОНТОМ на центр.
#
# ГИСТЕРЕЗИС ОБЯЗАТЕЛЕН и он ДВУСТОРОННИЙ: выйти из наступления можно либо
# отвоевав центр, либо растеряв армию ниже RECAP_ABORT_FRACTION. Без второго
# выхода разбитая волна продолжала бы ползти на центр по одному; без зазора
# между порогами ИИ менял бы решение на каждом такте, теряя по бойцу.
# ═════════════════════════════════════════════════════════════════════════════

## Идёт ли наступление на центр прямо сейчас (для отчёта стенда)
var recap_center: bool = false

## Доля набранной армии от полного лимита, 0..1. Считается ПО БОЙЦАМ: отряды у
## разных родов разного размера, и счёт по отрядам врал бы вдвое
func _army_fill() -> float:
	var cap: int = _Diff.ai_total_army_cap()
	if cap <= 0:
		return 0.0
	return float(army_size()) / float(cap)

## Держит ли центр карты игрок. «Держит» — это не «зашёл разведчик»: его бойцы
## там есть, и их не меньше наших
func _center_lost(center: Vector3) -> bool:
	var theirs: int = _player_combat_near(center)
	if theirs <= 0:
		return false
	return _own_near(center) < theirs

## Обновить решение о наступлении. Единственная точка, где меняется recap_center
func _update_recap() -> void:
	if not _AICfg.AI_RECAP_CENTER or not scn.recap():
		recap_center = false
		return
	var center := _rally_point()
	var fill: float = _army_fill()
	if recap_center:
		if fill < _AICfg.RECAP_ABORT_FRACTION:
			recap_center = false
			last_action += "|наступление свёрнуто: армия выбита (%d%%)" % int(fill * 100.0)
		elif _player_combat_near(center) == 0 and _own_near(center) > 0:
			recap_center = false
			last_action += "|ЦЕНТР ОТВОЁВАН"
		return
	if fill < _AICfg.RECAP_ARMY_FRACTION:
		return
	if not _center_lost(center):
		return
	recap_center = true
	last_action += "|ЦЕНТР У ИГРОКА, армия %d%% — ОБЩЕЕ НАСТУПЛЕНИЕ" % int(fill * 100.0)

## Вся накопленная армия идёт единым фронтом на центр карты.
## Раскладка та же, что и у боевой волны (_command_squads): роды разведены по
## глубине тактикой, отряды одного рода — по фронту, с шагом не уже отряда
func _command_recap_center(castle: Castle) -> void:
	var center := _rally_point()
	var home_pt: Vector3 = castle.global_position if castle != null else _home_pos
	var course := center - home_pt
	course.y = 0.0
	course = Vector3.FORWARD if course.length() < 0.01 else course.normalized()
	var right := Vector3(-course.z, 0.0, course.x)

	# Дома — только RECAP_HOME_GUARD отрядов на род войск. Именно это и значит
	# «не оставлять лишних юнитов в бесконечной обороне у замка»
	var per_type: Dictionary = {}
	var home: Array = []
	var wave: Array = []
	for s in squads:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var seen: int = int(per_type.get(uid, 0))
		per_type[uid] = seen + 1
		if seen < _AICfg.RECAP_HOME_GUARD:
			home.append(sq)
		else:
			wave.append(sq)
	_assign_home_posts(castle, home)

	var per_total: Dictionary = {}
	for s in wave:
		var uid2: String = String((s as Dictionary)["type"])
		per_total[uid2] = int(per_total.get(uid2, 0)) + 1
	# Блок (red_front_block): наступление на центр — кирпичом вокруг центра
	if _OptEA.red_front_block and not wave.is_empty():
		var bplan: Array = []
		for s5 in wave:
			bplan.append([s5, center, String((s5 as Dictionary)["type"])])
		front.layout(bplan, center, course)
		for e5 in bplan:
			_set_role(e5[0] as Dictionary, ROLE_RECAP, e5[1] as Vector3, course)
		last_action += "|наступление на центр блоком: в поле %d отрядов, дома %d" % [
			wave.size(), home.size()]
		_apply_orders()
		return
	var per_idx: Dictionary = {}
	for s in wave:
		var sq2: Dictionary = s
		var uid3: String = String(sq2["type"])
		var i: int = int(per_idx.get(uid3, 0))
		per_idx[uid3] = i + 1
		var n: int = maxi(int(per_total.get(uid3, 1)), 1)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var off := _AICfg.tactic_offset(_tactic, uid3, course, side)
		var centered: float = float(i) - float(n - 1) * 0.5
		off += right * (centered * maxf(SQUAD_LATERAL_STEP, _screen_step_for(uid3)))
		# Курс наступления задан планом и держится: волна идёт СТРОЕМ, а не
		# разворачивается вслед за каждым шевелением чужого облака
		_set_role(sq2, ROLE_RECAP, GameManager.land_target(center + off), course)
	last_action += "|наступление на центр: в поле %d отрядов, дома %d" % [
		wave.size(), home.size()]
	_apply_orders()

func _command_squads_defensive(castle: Castle) -> void:
	# ── СНАЧАЛА МАКРО-РЕШЕНИЕ: НЕ ПОРА ЛИ ОТВОЁВЫВАТЬ ЦЕНТР ─────────────────
	# Проверяется ДО последнего рубежа и это принципиально: оба состояния
	# срабатывают на одну и ту же обстановку («центр потерян»), и порядок
	# проверок и есть приоритет. Полная армия обязана идти вперёд, а не
	# садиться в осаду — ровно на обратное и жаловался владелец
	_update_recap()
	if recap_center:
		last_stand = false
		_command_recap_center(castle)
		return
	# СЛЕДОМ — НЕ ПОРА ЛИ ОТСТУПАТЬ. Потерянный центр и перевес
	# противника отменяют обычную раскладку по рубежу целиком
	last_stand = _should_last_stand(castle)
	if last_stand:
		_command_last_stand(castle)
		return
	var center := _defense_center(castle)
	# ── ЦЕНТР РУБЕЖА С ГИСТЕРЕЗИСОМ (ТЗ 21.11.2026, ручка red_line_calm) ────
	# Центр — доля пути к базе игрока, а «база игрока» плывёт с каждой новой
	# постройкой и вышедшим отрядом: рубеж ехал на 8-10 м, весь ряд получал
	# «новый план [сдвиг точки]» (зонд save_1, 4-9 за окно). Центр держится,
	# пока новый ближе RED_LINE_CENTRE_HOLD_M
	if _OptEA.red_line_calm:
		if _def_centre_cur.is_finite() and Vector2(center.x - _def_centre_cur.x,
				center.z - _def_centre_cur.z).length() < _AICfg.RED_LINE_CENTRE_HOLD_M:
			center = _def_centre_cur
			line_centre_holds += 1
		else:
			_def_centre_cur = center
	var course := _defense_course(castle)
	if _OptEA.red_line_calm:
		if _def_course_cur.is_finite() and course.dot(_def_course_cur) >= cos(deg_to_rad(_AICfg.RED_LINE_COURSE_HOLD_DEG)):
			course = _def_course_cur
		else:
			_def_course_cur = course
	var right := Vector3(-course.z, 0.0, course.x)

	# ── ЭКСПАНСИЯ И РЕЙДЫ — ПЕРВЫМ ДЕЛОМ (спринт 17) ────────────────────────
	# Отряд на рудник и рейд-отряд берутся ДО раздачи домашнего гарнизона:
	# при HOME_GUARD_PER_TYPE = 7 излишков у ИИ не бывает почти никогда, и
	# «экспансия первым делом» иначе не наступала бы вовсе
	var pool: Array = []
	for s0 in squads:
		if String((s0 as Dictionary)["role"]) != ROLE_RETREAT:
			pool.append(s0)
	if red.ai == null:
		red.ai = self
	# БОРЬБА ЗА БРОД — раньше прочих рудников: ударная группа строем
	pool = red.assign_ford_group(pool)
	pool = _assign_mine_squad(pool)
	pool = _assign_raid_squad(pool, castle)
	pool = red.assign_hunt(pool, castle)
	# Раздача ролей: сначала домашний гарнизон, затем патрули, остальное — заслон
	var per_type: Dictionary = {}
	var home: Array = []
	var rest: Array = []
	for s in pool:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		var seen: int = int(per_type.get(uid, 0))
		per_type[uid] = seen + 1
		if seen < _AICfg.home_guard(uid):
			home.append(sq)
		else:
			rest.append(sq)

	_assign_home_posts(castle, home)

	# ЗАСЛОН ВАЖНЕЕ ПАТРУЛЕЙ: в патруль уходит не больше половины излишков.
	# Без этой доли при четырёх свободных отрядах трое уходили гулять и рубеж
	# держал один-единственный отряд
	var patrols: int = mini(_AICfg.PATROL_SQUADS, rest.size() / 2)
	# Заслон строится по ширине рубежа, патрули ходят по кругу вокруг него
	var line_count: int = rest.size() - patrols
	# ── ШАГ РУБЕЖА ТОЖЕ НЕ МОЖЕТ БЫТЬ УЖЕ ОТРЯДА ────────────────────────────
	# DEFENSE_LINE_WIDTH делилась на число отрядов, и при десятке отрядов шаг
	# выходил 4.4 м — вдвое уже отряда копейщиков. Та же куча, что и у заслона
	# у базы, только посреди поля. Ширина рубежа — пожелание, ширина отряда —
	# факт: побеждает факт, рубеж просто растягивается
	var line_step: float = maxf(
		_AICfg.DEFENSE_LINE_WIDTH / float(maxi(line_count, 1)), _widest_step())
	# ── РУБЕЖ БЕЗ ПЕРЕСТАНОВОК (ТЗ 20.11.2026, ручка red_line_steady) ────────
	# Шаг рубежа — ширина / число отрядов: пришёл или ушёл один отряд — сдвинулся
	# весь ряд (зонд save_1: «сдвиг точки 30+ м» у line 12-20 за окно). Шаг
	# держится, пока новый отличается меньше чем на RED_LINE_STEP_HYST (и не
	# уже самого широкого отряда); отряд, чьё новое место рубежа ближе
	# RED_LINE_KEEP_FRAC шага к прежнему, остаётся на прежнем
	var steady: bool = _OptEA.red_line_steady
	if steady:
		var floor_w: float = _widest_step()
		if _line_step_cur > 0.0 and _line_step_cur >= floor_w and absf(line_step - _line_step_cur) <= _line_step_cur * _AICfg.RED_LINE_STEP_HYST:
			line_step = _line_step_cur
		_line_step_cur = line_step
	var kept: Array = []
	var line_sqs: Array = []
	# Рубеж и патруль держатся за отрядом (red_stable_slots): прежние стоящие на
	# рубеже — первыми на рубеж, прежние патрули — в патруль; места рубежа — по
	# близости к прежней точке
	if _OptEA.red_stable_slots and patrols > 0:
		var on_line: Array = []
		var others: Array = []
		var was_patrol: Array = []
		for s1 in rest:
			var r1: String = String((s1 as Dictionary)["role"])
			if r1 == ROLE_LINE:
				on_line.append(s1)
			elif r1 == ROLE_PATROL:
				was_patrol.append(s1)
			else:
				others.append(s1)
		rest = on_line + others + was_patrol
	if _OptEA.red_stable_slots and line_count > 0:
		var lpts: Array = []
		for i0 in range(line_count):
			var c0: float = float(i0) - float(maxi(line_count - 1, 1)) * 0.5
			lpts.append(center + right * (c0 * line_step))
		var lsq: Array = rest.slice(0, line_count)
		var mt: PackedInt32Array = _stable_match(lsq, lpts, ROLE_LINE)
		var reord: Array = []
		reord.resize(line_count)
		for a1 in range(line_count):
			reord[mt[a1]] = lsq[a1]
		for a2 in range(line_count):
			rest[a2] = reord[a2]
	for i in range(rest.size()):
		var sq: Dictionary = rest[i]
		if i < line_count:
			line_sqs.append(sq)
			# ЗАСЛОН: отряды растянуты поперёк курса, с шагом по ширине рубежа
			var centered: float = float(i) - float(maxi(line_count - 1, 1)) * 0.5
			var off := right * (centered * line_step)
			# Глубина по типу войск — та же раскладка, что и у тактик атаки
			off += _AICfg.tactic_offset(_tactic, String(sq["type"]), course, 0.0)
			var lt: Vector3 = GameManager.land_target(center + off)
			if steady and String(sq["role"]) == ROLE_LINE:
				var old: Vector3 = sq["target"]
				var keep_r: float = line_step * _AICfg.RED_LINE_KEEP_FRAC
				if old != Vector3.ZERO and Vector2(old.x - lt.x, old.z - lt.z).length() <= keep_r:
					var clash := false
					for kp in kept:
						if Vector2((kp as Vector3).x - old.x, (kp as Vector3).z - old.z).length() < line_step * 0.6:
							clash = true
							break
					if not clash:
						lt = old
						line_kept += 1
			kept.append(lt)
			_keep_settled = true
			_set_role(sq, ROLE_LINE, lt, course)
			_keep_settled = false
		else:
			# ПАТРУЛЬ: точка на дуге ПЕРЕД рубежом, смена по таймеру
			var pi: int = i - line_count
			_set_role(sq, ROLE_PATROL, _patrol_point(center, pi, patrols, course))
	# ── КОРПУС ПО СИГНАЛУ (RedTactics, ai_corps): стычка патруля/рейда —
	# заслон встаёт кирпичами перед ней и держит место
	# («Защита»: рубеж стоит у подножия, корпус к дальней стычке не выходит)
	tac.assign_corps(line_sqs if scn.corps() else [], center)
	_apply_orders()

# ═════════════════════════════════════════════════════════════════════════════
# ЭКСПАНСИЯ: РУДНИКИ (спринт 17)
# ═════════════════════════════════════════════════════════════════════════════
## Номер отряда GameManager у записи ИИ — по первому живому бойцу (записи
## ИИ своего id не держат, состав собирается пополнением)
## ── МЕСТА — ПО БЛИЗОСТИ К ПРЕЖНЕЙ ТОЧКЕ (ТЗ 20.11.2026, ручка red_stable_slots) ─
## Рубеж, волна и наступление раздавали места по НОМЕРУ отряда в списке, а
## список меняется (пополнение, павший, ушедший на рудник/рейд/брод): номера
## сдвигались, и весь ряд перебегал на соседние места — «мечется на месте».
## Здесь места pts сопоставляются отрядам sqs жадно по расстоянию от прежней
## точки отряда (её цели, если роль та же, иначе — центра). Ответ: номер
## места для каждого отряда (тот же размер, что sqs; лишним — -1)
func _stable_match(sqs: Array, pts: Array, role: String) -> PackedInt32Array:
	var n: int = sqs.size()
	var out := PackedInt32Array()
	out.resize(n)
	out.fill(-1)
	if n == 0 or pts.is_empty():
		return out
	var from: Array = []
	for sq in sqs:
		var d: Dictionary = sq
		var p: Vector3 = d["target"]
		if String(d.get("role", "")) != role or p == Vector3.ZERO:
			var c: Vector3 = _squad_centroid(d["members"])
			if c != Vector3.ZERO:
				p = c
		from.append(p)
	var pairs: Array = []
	for a in range(n):
		var fa: Vector3 = from[a]
		for b in range(pts.size()):
			var pb: Vector3 = pts[b]
			pairs.append([Vector2(fa.x - pb.x, fa.z - pb.z).length_squared(), a, b])
	pairs.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	var used: Dictionary = {}
	var left: int = mini(n, pts.size())
	for e in pairs:
		if left <= 0:
			break
		if out[int(e[1])] >= 0 or used.has(e[2]):
			continue
		out[int(e[1])] = int(e[2])
		used[e[2]] = true
		left -= 1
	return out

func _sid_of(sq: Dictionary) -> int:
	for m in sq.get("members", []):
		if m != null and is_instance_valid(m):
			return int((m as Unit).squad_id)
	return 0

## Рудники не в нашей собственности (ничьи, игрока, орды)
func _foreign_mines() -> Array:
	var out: Array = []
	for grp in ["neutral_buildings"] + Constants.enemy_building_groups(my_f):
		for b in main.get_tree().get_nodes_in_group(grp):
			if b == null or not is_instance_valid(b):
				continue
			if b is Mine and not (b as Building).target_gone():
				out.append(b)
	return out

func _own_mines() -> Array:
	var out: Array = []
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if b != null and is_instance_valid(b) and b is Mine and not (b as Building).target_gone():
			out.append(b)
	return out

## Куда идти за рудником: ближайший к замку не свой; все наши — ближайший свой
## (резерв на нём). null — рудников нет вовсе
func _mine_goal() -> Node3D:
	# Сценарий «Защита»: только НИЖНИЙ рудник (на нижней горушке у красного)
	if scn.mine_target() == "lower":
		return lower_mine()
	var best: Node3D = null
	var bd := INF
	var from: Vector3 = _home_pos
	var ford: Node3D = red.ford_mine() if _AICfg.AI_FORD_FIRST else null
	for m in _foreign_mines():
		if m == ford and not red.ford_group.is_empty():
			continue                  # его берёт ударная группа
		var d: float = from.distance_squared_to((m as Node3D).global_position)
		if d < bd:
			bd = d
			best = m
	if best != null:
		return best
	for m in _own_mines():
		var d2: float = from.distance_squared_to((m as Node3D).global_position)
		if d2 < bd:
			bd = d2
			best = m
	return best

## НИЖНИЙ ЗОЛОТОЙ РУДНИК (сценарий «Защита»): живой рудник, ближайший к точке
## нижней горушки красного (Main.ai_mine_spot); нет точки — ближайший к крепости.
## Чей он сейчас — неважно: чужой берётся, свой держится резервом
func lower_mine() -> Node3D:
	var spot: Vector3 = _home_pos
	if main != null and is_red() and main.has_method("ai_mine_spot"):
		spot = main.ai_mine_spot()
	var best: Node3D = null
	var bd := INF
	var pool: Array = _foreign_mines()
	pool.append_array(_own_mines())
	for m in pool:
		var d: float = Vector2((m as Node3D).global_position.x - spot.x,
			(m as Node3D).global_position.z - spot.z).length()
		if d < bd:
			bd = d
			best = m
	return best

## Отряд на рудник: один из излишков (пехота — первой). Возвращает остаток
func _assign_mine_squad(rest: Array) -> Array:
	if not _AICfg.AI_CAPTURE_MINES or rest.is_empty() or clock < scn.mine_from():
		mine_sid = 0
		return rest
	var pick: Dictionary = {}
	for s in rest:
		if _sid_of(s) == mine_sid and mine_sid > 0:
			pick = s
			break
	var goal: Node3D = null
	if not pick.is_empty():
		# Отряд уже за рудником: держит СВОЙ, пока тот наш (резерв на нём);
		# рудник отбит или снесён — снова ближайший не свой
		var mine_raw: Variant = pick.get("mine_node")
		if mine_raw != null and is_instance_valid(mine_raw) and not (mine_raw as Building).target_gone():
			goal = mine_raw as Node3D
			var ours: bool = (goal as Building).faction == my_f
			if ours and bool(pick.get("mine_pending", false)):
				pick["mine_pending"] = false
				mines_captured += 1
				last_action += "|рудник захвачен, резерв на нём"
			elif not ours and not bool(pick.get("mine_pending", false)):
				pick["mine_pending"] = true    # отбили — идём брать обратно
	if goal == null:
		goal = _mine_goal()
		if goal == null:
			mine_sid = 0
			return rest
		if pick.is_empty():
			for s in rest:
				var uid: String = String((s as Dictionary)["type"])
				if uid == "spearman" or uid == "warrior":
					pick = s
					break
			if pick.is_empty():
				pick = rest[0]
		pick["mine_node"] = goal
		pick["mine_pending"] = (goal as Building).faction != my_f
	mine_sid = _sid_of(pick)
	_set_role(pick, ROLE_MINE, GameManager.land_target(goal.global_position))
	var out: Array = []
	for s in rest:
		if s != pick:
			out.append(s)
	return out

# ═════════════════════════════════════════════════════════════════════════════
# РЕЙДЫ ПО ЭКОНОМИКЕ ИГРОКА (спринт 17)
# ═════════════════════════════════════════════════════════════════════════════
## Добыча рейда у базы игрока: рабочий, иначе одиночная постройка (не крепость)
func _raid_prey(base: Vector3) -> Node3D:
	var best: Node3D = null
	var bd: float = _AICfg.RAID_HUNT_RADIUS * _AICfg.RAID_HUNT_RADIUS
	for n in main.get_tree().get_nodes_in_group(_foe_ug):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned or not (u is Worker):
			continue
		var d: float = base.distance_squared_to(u.global_position)
		if d < bd:
			bd = d
			best = u
	if best != null:
		return best
	for b in main.get_tree().get_nodes_in_group(_foe_bg):
		if b == null or not is_instance_valid(b):
			continue
		var bld := b as Building
		if bld == null or bld.is_dead():
			continue
		if bld is Castle and (bld as Castle).is_stronghold():
			continue
		var d2: float = base.distance_squared_to(bld.global_position)
		if d2 < bd:
			bd = d2
			best = bld
	return best

## Боевых игрока рядом с точкой (сопротивление рейду)
func _player_combat_at(p: Vector3, r: float) -> int:
	var n := 0
	for m in GameManager.unit_grid.query_radius(p, r):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u is Worker or int(u.faction) != _foe_f:
			continue
		n += 1
	return n

## Рейд-отряд: раз в RAID_INTERVAL_SEC один из излишков идёт на экономику
## игрока; ведётся здесь же каждый такт. Возвращает остаток излишков
func _assign_raid_squad(rest: Array, castle: Castle) -> Array:
	if not _AICfg.AI_RAIDS or castle == null or not scn.raids():
		raid_sid = 0 if not scn.raids() else raid_sid
		return rest
	# Перемирие (ТЗ 04.11.2026, ручка truce_strict): рейдов на игрока нет, пока
	# оно идёт; мир красного (PEACE_SECONDS 600) кончается раньше
	if _OptEA.truce_strict and raid_sid == 0 and GameManager.truce_active():
		return rest
	var pick: Dictionary = {}
	for s in rest:
		if _sid_of(s) == raid_sid and raid_sid > 0:
			pick = s
			break
	# Рейд, выданный в этом такте, — приказ обязателен; идущему рейду приказ
	# переиздаётся только по новой жертве или сдвигу точки (ai_mission_sticky)
	var fresh_raid: bool = pick.is_empty() or not _OptEA.ai_mission_sticky
	if pick.is_empty():
		raid_sid = 0
		if rest.size() < _AICfg.RAID_MIN_FIELD or squads.size() < _AICfg.RAID_MIN_ARMY:
			return rest
		if clock - _raid_last < scn.raid_interval():
			return rest
		# ПЕРЕМИРИЕ (спринт 20): первые AI_TRUCE_SEC партии рейдов нет
		if GameManager.truce_enabled() and clock < _AICfg.AI_TRUCE_SEC:
			return rest
		for s in rest:
			if String((s as Dictionary)["type"]) == "warrior":
				pick = s
				break
		if pick.is_empty():
			pick = rest[0]
		raid_sid = _sid_of(pick)
		_raid_since = clock
		_raid_last = clock
		raids_launched += 1
		# РАЗВЕДКА 2:1 (13.09.2026): каждый третий рейд — без боя
		pick["recon"] = red.recon_mode(raids_launched)
		if bool(pick["recon"]):
			red.recon_runs += 1
		last_action += "|рейд №%d %s" % [raids_launched,
			"— разведка (вскрыть туман и уйти)" if bool(pick["recon"]) else "— разведка боем"]
	var base: Vector3 = _player_base_pos()
	var c: Vector3 = _squad_centroid(pick["members"])
	var recon: bool = bool(pick.get("recon", false))
	# Отход: сильное сопротивление, срок либо отряд уже разбит и отозван
	# (_try_retreat) — в замок лечиться. Разведчик уходит, ДОБЕЖАВ до точки
	var resisted: bool = _player_combat_at(c, _AICfg.RAID_FLEE_RADIUS) >= _AICfg.RAID_FLEE_FOES
	var expired: bool = clock - _raid_since > _AICfg.RAID_MAX_SEC
	if recon and base != Vector3.ZERO \
			and c.distance_to(red.recon_point(base)) <= _AICfg.RECON_ARRIVE:
		expired = true
	var broken: bool = String(pick.get("role", "")) == ROLE_RETREAT
	if resisted or expired or broken:
		raid_sid = 0
		raid_retreats += 1
		last_action += "|рейд отходит (%s)" % ("сопротивление" if resisted else "срок")
		var sid: int = _sid_of(pick)
		if sid > 0 and _castle_has_room(castle, sid) and castle.request_garrison(sid):
			pick["role"] = ROLE_RETREAT
			pick["retreat_until"] = Unit.game_ms() + int(_AICfg.RETREAT_MIN_SEC * 1000.0)
			pick["issued"] = true
		else:
			_set_role(pick, ROLE_GUARD, castle.global_position)
		var out0: Array = []
		for s in rest:
			if s != pick:
				out0.append(s)
		return out0
	if recon:
		# Чистая разведка: добежать, вскрыть туман, уйти — целей нет
		pick["raid_prey"] = null
		_set_role(pick, ROLE_RAID, red.recon_point(base if base != Vector3.ZERO else c))
		if fresh_raid:
			pick["issued"] = false
			pick["_fresh_why"] = "рейд"
		elif bool(pick["issued"]):
			mission_skips += 1
	else:
		# Разведка боем: самая слабая цель — рабочий, одиночка, раненый
		var prey: Node3D = red.weakest_prey(base if base != Vector3.ZERO else c)
		# Сравнение по номеру экземпляра на СЫРОЙ ссылке (правило 5)
		var old_v: Variant = pick.get("raid_prey")
		var old_id: int = (old_v as Object).get_instance_id() \
			if old_v != null and is_instance_valid(old_v) else 0
		var new_id: int = prey.get_instance_id() if prey != null else 0
		pick["raid_prey"] = prey
		_set_role(pick, ROLE_RAID, GameManager.land_target(prey.global_position if prey != null else base))
		if fresh_raid or old_id != new_id:
			pick["issued"] = false
			pick["_fresh_why"] = "рейд" if fresh_raid else "новая жертва рейда"
		elif bool(pick["issued"]):
			mission_skips += 1
	var out: Array = []
	for s in rest:
		if s != pick:
			out.append(s)
	return out

## ── ПАТРУЛЬ ХОДИТ ТОЛЬКО ПО ФРОНТОВОЙ ЗОНЕ ──────────────────────────────────
## Раньше патрульные точки лежали на ПОЛНОМ круге вокруг рубежа. Половина
## этого круга — собственный тыл ИИ, то есть угол карты с густым лесным
## массивом за крепостью: отряды исправно уходили туда, вставали среди
## деревьев и возвращались только через PATROL_DWELL. Со стороны это и есть
## «войска ИИ уходят и застревают в лесу за крепостью».
##
## Теперь патруль ходит по ДУГЕ ПЕРЕД рубежом — в секторе ±PATROL_ARC_DEG
## вокруг направления на противника. Тыл не патрулируется вовсе: там некого
## встречать, а лес только ломает строй.
##
## course — единичное направление «на противника».
const PATROL_ARC_DEG := 65.0

func _patrol_point(center: Vector3, idx: int, total: int, course: Vector3) -> Vector3:
	var steps := 4                      # четыре точки на дугу
	var slot: int = int(_patrol_phase) % steps
	# ── ПАТРУЛЬ БЕЗ СКАЧКОВ (ТЗ 20.11.2026, ручка red_patrol_calm) ───────────
	# Фаза 3 → 0 возвращала отряд через весь свой участок (≈¾ его ширины) раз
	# в 4 смены, и смена шла каждые PATROL_DWELL 12 с: отряд ходил туда-сюда
	# без дела. Теперь точка меняется не чаще RED_PATROL_HOLD_SEC и ходит
	# «маятником» 0-1-2-3-2-1 — шаг всегда на соседнюю точку
	if _OptEA.red_patrol_calm:
		var ph: int = int(clock / _AICfg.RED_PATROL_HOLD_SEC) % (steps * 2 - 2)
		slot = ph if ph < steps else steps * 2 - 2 - ph
	# Базовый угол сектора: разводим отряды по ширине фронта
	var arc := deg_to_rad(PATROL_ARC_DEG)
	var span: float = arc * 2.0
	var t_idx: float = (float(idx) + 0.5) / float(maxi(total, 1))
	var t_slot: float = float(slot) / float(steps)
	# Смещение по времени вдвое мельче, чем разнос между отрядами: каждый
	# ходит вдоль СВОЕГО участка фронта, а не пересекает чужие
	var off: float = -arc + span * t_idx + (span / float(maxi(total, 1))) * (t_slot - 0.5)
	var dir := course.rotated(Vector3.UP, off)
	var p := center + dir * _AICfg.PATROL_RADIUS
	p.y = 0.0
	return GameManager.land_target(p)

## Фаза патрулирования: растёт раз в PATROL_DWELL секунд
var _patrol_phase: int   = 0
var _patrol_timer: float = 0.0


## Позиция гарнизонного отряда: кольцо вокруг замка.
## Кольцо делится по ФАКТИЧЕСКОМУ числу отрядов, стоящих дома (guard_count),
## а не по лимиту из конфига: при SEND_SURPLUS_TO_LAKE=false домой садятся ВСЕ
## отряды, и индекс поста заворачивался по кругу — два отряда получали одну и
## ту же точку и лезли друг на друга.
## guard_count <= 0 — запасной путь: делим по числу из конфига.
# ═════════════════════════════════════════════════════════════════════════════
# ЗАСЛОН У БАЗЫ: ГАРНИЗОН СТОИТ СТРОЕМ, А НЕ КОЛЬЦОМ
# ═════════════════════════════════════════════════════════════════════════════
# _guard_post раздавал точки по ОКРУЖНОСТИ вокруг замка, одинаково всем родам
# войск. Половина гарнизона при этом стояла в тылу, спиной к противнику, а
# лучники с равной вероятностью оказывались перед копейщиками — то есть первыми
# под удар шли те, кому в ближнем бою нечем ответить.
#
# Теперь домашний гарнизон строится ЛИЦОМ к базе игрока:
#
#            ← фронт (на противника)
#     [мечники]                        [мечники]     ← фланги, манёвр
#         ██████ копейщики, ЗАЩИТА ██████            ← щиты и фаланга
#                ▒▒▒ лучники ▒▒▒                     ← за спинами пехоты
#                    [ЗАМОК]
#
# Это та же раскладка, что у последнего рубежа (_command_last_stand), и это
# намеренно: построение у своих стен не должно зависеть от того, каким путём ИИ
# в него пришёл — плановым гарнизоном или отходом под давлением.
#
# Номер отряда здесь ПО СВОЕМУ РОДУ ВОЙСК, а не сквозной: сквозной разносил бы
# три копейщика и одного лучника по одной шкале, и лучник вставал бы на край
# копейной шеренги
## ═══ ШТАБ КРАСНЫХ (ТЗ 02.11.2026): общий планировщик scripts/ai/ArmyHQ.gd ═══
## Тот же план, что у орды; роды красных: эшелон 0 кулака — мечники, по
## башням — мечники и копейщики, конницы нет. Исполнение — через поля записи
## отряда: hq_prey_sid (чужой отряд) / hq_node (постройка) читает выбор цели в
## _apply_orders; HOLD — пост-линия (ROLE_LINE). Пересмотр — по событию
const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const RHQ_SCAN_R := 70.0
const RHQ_SNAP_SEC := 3.0
const RHQ_REPLAN_MIN_SEC := 4.0
const RHQ_REPLAN_MAX_SEC := 45.0
const RHQ_REPLAN_SHIFT := 0.35
var _rhq: Dictionary = {}
var _rhq_rng := RandomNumberGenerator.new()
var rhq_last: Dictionary = {}
var rhq_plans: int = 0

func _rhq_holds(sq: Dictionary) -> bool:
	if _rhq.is_empty():
		return false
	var t: Variant = (_rhq["tasks"] as Dictionary).get(_sid_of(sq))
	return t != null and String((t as Dictionary)["t"]) == _HQ.T_HOLD

func _red_hq_clear() -> void:
	if _rhq.is_empty():
		return
	for sq in squads:
		(sq as Dictionary).erase("hq_prey_sid")
		(sq as Dictionary).erase("hq_node")
	_rhq = {}

func _red_hq_prey(sq: Dictionary, anchor: Vector3) -> Node3D:
	var fs: Variant = sq.get("hq_prey_sid")
	if fs != null and _HQ.alive_of(int(fs)) > 0:
		return GameManager.squad_pick_member(int(fs), anchor, null)
	var nd: Variant = sq.get("hq_node")
	if nd != null and is_instance_valid(nd) and not (nd as Building).is_dead():
		return nd as Node3D
	return null

func _red_hq_tick(sqs: Array, wave_c: Vector3, course: Vector3) -> void:
	if wave_c == Vector3.ZERO or sqs.is_empty():
		return
	var now: float = clock
	if _rhq.is_empty():
		_rhq = {"tasks": {}, "plan_t": -1.0e9, "snap_t": -1.0e9, "foes": [], "foe_p": 0.0}
		if rhq_plans == 0:
			var ws: Variant = GameManager.main.get("world_seed") if GameManager.main != null else null
			_rhq_rng.seed = (int(ws) if ws != null else 1) ^ 0x5244
	if now - float(_rhq["snap_t"]) >= RHQ_SNAP_SEC:
		_rhq["foes"] = _HQ.snapshot_foes(wave_c, RHQ_SCAN_R, [_foe_f])
		_rhq["snap_t"] = now
	var foes: Array = _rhq["foes"]
	if foes.is_empty():
		return
	var by_sid: Dictionary = {}
	for sq in sqs:
		if String((sq as Dictionary).get("role", "")) == ROLE_RETREAT:
			continue
		var sid: int = _sid_of(sq)
		if sid > 0:
			by_sid[sid] = sq
	var tasks: Dictionary = _rhq["tasks"]
	var free := false
	for sid in by_sid:
		var t: Variant = tasks.get(sid)
		if t == null:
			free = true
			break
		var f: int = int((t as Dictionary).get("foe", 0))
		if f > 0 and _HQ.alive_of(f) == 0:
			free = true
			break
	var fp: float = _HQ._sum(foes)
	var shift: float = absf(fp - float(_rhq["foe_p"])) / maxf(float(_rhq["foe_p"]), 1.0)
	var age: float = now - float(_rhq["plan_t"])
	if age >= RHQ_REPLAN_MAX_SEC or (age >= RHQ_REPLAN_MIN_SEC and (free or shift >= RHQ_REPLAN_SHIFT)):
		var mine: Array = []
		for sid2 in by_sid:
			var e: Dictionary = _HQ.entry(int(sid2))
			if not e.is_empty():
				mine.append(e)
		var fc := Vector3.ZERO
		for f2 in foes:
			fc += (f2["c"] as Vector3)
		fc /= float(foes.size())
		var blds: Array = []
		for b in get_tree().get_nodes_in_group(Constants.building_group(_foe_f)):
			if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
				continue
			if String((b as Building).building_id) != "tower":
				continue
			var bp: Vector3 = (b as Node3D).global_position
			if Vector2(bp.x - fc.x, bp.z - fc.z).length() <= RHQ_SCAN_R:
				blds.append({"node": b, "c": Vector3(bp.x, 0.0, bp.z), "kind": "tower"})
		var dir := Vector3(fc.x - wave_c.x, 0.0, fc.z - wave_c.z)
		if dir.length() < 1.0:
			dir = course
		var p: Dictionary = _HQ.plan(mine, foes, blds, {"dir": dir, "my_c": wave_c, "rng": _rhq_rng,
			"boss": false, "ech0": ["warrior"], "cav": [], "siege": ["warrior", "spearman"]})
		tasks = p["tasks"]
		_rhq["tasks"] = tasks
		_rhq["plan_t"] = now
		_rhq["foe_p"] = fp
		var n: Dictionary = {}
		for k in tasks:
			n[String(tasks[k]["t"])] = int(n.get(String(tasks[k]["t"]), 0)) + 1
		rhq_last = {"mode": p["mode"], "side": p["side"], "why": p["why"], "n": n}
		rhq_plans += 1
		if _OptEA.hq_log:
			print("[ШТАБ КРАСНЫХ] %s — %s; задачи %s; своих %d, чужих %d" % [String(p["mode"]),
				String(p["why"]), str(n), mine.size(), foes.size()])
	# Задачи — в записи отрядов (выбор цели читает их в _apply_orders)
	for sid3 in by_sid:
		var sq3: Dictionary = by_sid[sid3]
		var tv: Variant = tasks.get(sid3)
		sq3.erase("hq_prey_sid")
		sq3.erase("hq_node")
		if tv == null:
			continue
		var t3: Dictionary = tv
		match String(t3["t"]):
			_HQ.T_HOLD:
				_set_role(sq3, ROLE_LINE, GameManager.land_target(t3["pt"]), course)
			_HQ.T_TOWER:
				sq3["hq_node"] = t3.get("node")
			_:
				if int(t3.get("foe", 0)) > 0:
					sq3["hq_prey_sid"] = int(t3["foe"])

## ── ПОСТЫ НА ВХОДАХ В БАЗУ (ТЗ 02.11.2026, штаб красных, ручка red_gate_posts) ──
## Проходы в лесной стене базы (Main.ai_base_exits) — горло, через которое
## идёт любой штурм. Копейщики встают глубоким фронтом В ГОРЛЕ (второй отряд
## на том же входе — за первым), лучники — за ними; входы по очереди, первым —
## ближний к базе игрока. Лицом наружу, вдоль оси прохода
const GATE_SPEAR_IN := 3.0    # первый ряд копейщиков — внутрь от линии стены, м
const GATE_BOW_IN := 13.0     # лучники — внутрь от линии стены, м
const GATE_ROW := 6.0         # следующий отряд того же рода на том же входе — глубже, м

func _gate_exits() -> Array:
	var m = GameManager.main
	if m == null or not is_red() or not m.has_method("ai_base_exits"):
		return []
	var ex: Array = m.call("ai_base_exits")
	if ex.is_empty():
		return ex
	var pb: Vector3 = _player_base_pos() if main != null else Vector3.ZERO
	ex.sort_custom(func(a, b): return (a["p"] as Vector3).distance_squared_to(pb) < (b["p"] as Vector3).distance_squared_to(pb))
	return ex

## [точка, лицо] поста k рода uid
func _gate_post(uid: String, k: int, exits: Array) -> Array:
	var e: Dictionary = exits[k % exits.size()]
	var row: int = k / exits.size()
	var inward: Vector3 = (e["inward"] as Vector3).normalized()
	var base_in: float = GATE_SPEAR_IN if uid == "spearman" else GATE_BOW_IN
	var p: Vector3 = (e["p"] as Vector3) + inward * (base_in + GATE_ROW * float(row))
	p = GameManager.land_target(p)
	return [p, -inward]

func _assign_home_posts(castle: Castle, home: Array) -> void:
	if castle == null:
		return
	# Курс заслона — ОДИН на весь гарнизон и постоянный: он выведен из мест
	# замка и базы игрока, а они не двигаются вовсе
	var face := _defense_course(castle)
	if not _AICfg.AI_BASE_SCREEN:
		for i in range(home.size()):
			_set_role(home[i] as Dictionary, ROLE_GUARD,
				_guard_post(castle, i, home.size()), face)
		return
	var total: Dictionary = {}
	for s in home:
		var uid: String = String((s as Dictionary)["type"])
		total[uid] = int(total.get(uid, 0)) + 1
	# ── ПОСТ — БЛИЖАЙШИЙ К ПРЕЖНЕМУ, А НЕ ПО НОМЕРУ (ТЗ 02.11.2026) ───────────
	# «Перетасовка» красного: пост выдавался по номеру отряда в списке дома, а
	# список меняется (пришло пополнение, отряд ушёл в поле или пал) — номера
	# сдвигались, и ВЕСЬ гарнизон менялся постами, перебегая на 30+ м (зонд
	# 30-й минуты: 14 переездов за 3 мин, 0 возвратов). Теперь посты рода
	# считаются набором, и каждый отряд берёт ближайший к своей прежней точке
	var by_uid: Dictionary = {}
	for s in home:
		var u0: String = String((s as Dictionary)["type"])
		if not by_uid.has(u0):
			by_uid[u0] = []
		(by_uid[u0] as Array).append(s)
	for u1 in by_uid:
		var group: Array = by_uid[u1]
		var n: int = group.size()
		var posts: Array = []
		var faces: Array = []
		var exits: Array = _gate_exits() if _OptEA.red_gate_posts else []
		for k in range(n):
			var pp: Vector3 = Vector3.INF
			var ff: Vector3 = face
			if not exits.is_empty() and (u1 == "spearman" or u1 == "archer"):
				var gp: Array = _gate_post(u1, k, exits)
				pp = gp[0]
				ff = gp[1]
			if pp.x == INF and (u1 == "spearman" or u1 == "archer"):
				pp = red.perimeter_post(castle, u1, k, n)
			if pp.x == INF:
				pp = _screen_post(castle, u1, k, n)
			posts.append(pp)
			faces.append(ff)
		var pairs: Array = []
		for a in range(n):
			var t0: Vector3 = (group[a] as Dictionary)["target"]
			for b in range(n):
				var pb: Vector3 = posts[b]
				pairs.append([Vector2(t0.x - pb.x, t0.z - pb.z).length_squared(), a, b])
		pairs.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
		var sq_done: Dictionary = {}
		var post_done: Dictionary = {}
		for e in pairs:
			if sq_done.has(e[1]) or post_done.has(e[2]):
				continue
			sq_done[e[1]] = true
			post_done[e[2]] = true
			_set_role(group[int(e[1])] as Dictionary, ROLE_GUARD, posts[int(e[2])], faces[int(e[2])])
	return
	var idx: Dictionary = {}
	for s in home:
		var sq: Dictionary = s
		var uid2: String = String(sq["type"])
		var i2: int = int(idx.get(uid2, 0))
		idx[uid2] = i2 + 1
		# ПЕРИМЕТР У БАШЕН (13.09.2026): первые пары копейщиков и лучников
		# встают у башен, остальные — на заслон, как прежде
		var post: Vector3 = Vector3.INF
		if uid2 == "spearman" or uid2 == "archer":
			post = red.perimeter_post(castle, uid2, i2, int(total.get(uid2, 1)))
		if post.x == INF:
			post = _screen_post(castle, uid2, i2, int(total.get(uid2, 1)))
		_set_role(sq, ROLE_GUARD, post, face)

## Точка заслона для отряда рода `uid`, номер `idx` из `count` отрядов этого рода.
##
## ── ШИРИНА ЗАСЛОНА ПЛАНИРУЕТСЯ ПОД ПОЛНЫЙ ГАРНИЗОН, А НЕ ПОД НАЛИЧНЫЙ ──────
## Делитель брался из ЖИВОГО числа отрядов этого рода. Значит, каждый
## доучившийся отряд менял `centered` ВСЕМ своим собратьям — весь заслон
## переставлялся заново, и так на каждом такте размышления, пока идёт найм.
## На экране это ровно то, на что пожаловался владелец: защитники стоят
## «ступеньками» и всё время перетаптываются, вместо того чтобы держать ровный
## фронт.
##
## Теперь места размечены на ПОЛНЫЙ гарнизон (HOME_GUARD_PER_TYPE): пришедший
## отряд занимает своё место и никого не двигает, а недобранный заслон стоит
## пореже — что честно и показывает игроку, что оборона ещё не собрана
## ── ШАГ МЕЖДУ СОСЕДНИМИ ОТРЯДАМИ ЗАСЛОНА ──────────────────────────────────
## Не может быть меньше ширины самого отряда: иначе места перекрываются, отряды
## лезут друг в друга, и расталкивание разбрасывает их в стороны (разбор — в
## ai_start_army_limit.SCREEN_SQUAD_GAP).
##
## Ширина считается по ТОМУ ЖЕ построению, каким ИИ и разворачивает отряд:
## SQUAD_COLS колонок с интервалом SQUAD_SPACING (см. _issue_plan)
## Ближе этого к замку заслон не встаёт ни при каком числе эшелонов: пост в
## тылу не заслоняет ничего (см. qa_ai, «ни один пост не смотрит в тыл»)
const SCREEN_MIN_DEPTH := 4.0

## ── ШИРИНА ОТРЯДА СЧИТАЕТСЯ ПО ЕГО СОБСТВЕННОМУ ПОСТРОЕНИЮ ────────────────
## ЗДЕСЬ И ОСТАВАЛСЯ ИСТОЧНИК «КУЧИ», хотя шаг заслона уже выводился, а не
## стоял числом. Выводился он из ОБЩЕЙ шестёрки колонок (SQUAD_COLS), а
## разворачивает отряд _issue_plan СОВСЕМ ДРУГОЙ раскладкой: у копейщиков
## колонки считаются от числа шеренг (PHALANX_RANKS), и отряд в шестьдесят
## человек ложится в 15 колонок, то есть 8.7 м по фронту. Планировщик же
## разводил такие отряды на 5.68 м — места перекрывались на три метра с
## лишним, семь отрядов сходились в одно пятно, расталкивание их разбрасывало,
## следующий такт гнал обратно. Ровно тот же цикл «сжатие → выталкивание →
## сжатие», только этажом выше.
##
## Теперь ширина считается ТЕМ ЖЕ способом, каким отряд и строится, и считается
## по ПОЛНОМУ штату: доучившийся отряд занимает своё место и никого не двигает
func _squad_cols(uid: String, size: int) -> int:
	if uid == "spearman" and _AICfg.PHALANX_RANKS > 0:
		return maxi(1, int(ceil(float(size) / float(_AICfg.PHALANX_RANKS))))
	return SQUAD_COLS

## Ширина отряда рода `uid` по фронту, метры (по полному штату)
func _squad_width(uid: String) -> float:
	return float(_squad_cols(uid, _UCfg.squad_size(uid))) * _squad_spacing(uid)

## Строевой интервал рода: пехотный × широкий фронт рода (ТЗ 11.11.2026 —
## всадники, двуручники, катапульты красного тоже стоят шире)
func _squad_spacing(uid: String) -> float:
	return SQUAD_SPACING * _UCfg.formation_spacing_mult(uid)

## Шаг между соседними отрядами ЭТОГО рода: ширина отряда плюс просвет
func _screen_step_for(uid: String) -> float:
	return _squad_width(uid) + _AICfg.SCREEN_SQUAD_GAP

## Шаг для смешанной линии: по САМОМУ ШИРОКОМУ роду из присутствующих. Один шаг
## на всю линию, иначе места родов разъезжаются и снова начинают перекрываться
func _widest_step() -> float:
	var w: float = float(SQUAD_COLS) * SQUAD_SPACING
	for t in _AICfg.combat_types():
		w = maxf(w, _squad_width(String(t)))
	return w + _AICfg.SCREEN_SQUAD_GAP

## Шаг заслона «вообще» — по самому широкому роду войск. Стенды спрашивают
## именно его: свойство «шаг не меньше ширины отряда» обязано держаться на
## худшем случае, а не на среднем
func _screen_step() -> float:
	return _widest_step()

## Сколько отрядов ЭТОГО рода помещается в одну линию заслона
func _screen_per_row_for(uid: String) -> int:
	return maxi(int(floor(_AICfg.SCREEN_MAX_WIDTH / maxf(_screen_step_for(uid), 0.1))), 1)

## Сколько отрядов помещается в ОДНУ линию заслона (по худшему случаю)
func _screen_per_row() -> int:
	return maxi(int(floor(_AICfg.SCREEN_MAX_WIDTH / maxf(_screen_step(), 0.1))), 1)

## ── МЕСТО ОТРЯДА В ЗАСЛОНЕ ────────────────────────────────────────────────
## Отряды раскладываются ЛИНИЕЙ поперёк курса обороны, а не долями фиксированной
## ширины. Не поместившиеся в линию уходят во ВТОРОЙ ЭШЕЛОН — на SCREEN_ROW_DEPTH
## позади, со сдвигом на полшага, чтобы стоять в промежутках первой шеренги, а
## не в затылок ей.
##
## Порядок родов войск при этом прежний и заказанный: копейщики впереди,
## лучники за их спинами, мечники по флангам
func _screen_post(castle: Castle, uid: String, idx: int, count: int) -> Vector3:
	var course := _defense_course(castle)
	var right := Vector3(-course.z, 0.0, course.x)
	var home := castle.global_position
	var n: int = maxi(maxi(count, _AICfg.HOME_GUARD_PER_TYPE), 1)
	var spot: Vector3
	if uid == "warrior":
		# ── ФЛАНГИ РАСХОДЯТСЯ ВШИРЬ, А НЕ ВГЛУБЬ ───────────────────────────
		# Первая версия разносила мечников по ГЛУБИНЕ (каждая пара на
		# SCREEN_ROW_DEPTH назад), и на шести отрядах третья пара уходила ЗА
		# ЗАМОК: глубина по курсу на врага выходила −4 м. Это прямое нарушение
		# смысла заслона — он стоит МЕЖДУ замком и противником, — и стенд
		# qa_ai поймал это той самой проверкой «ни один пост не смотрит в тыл».
		#
		# Разносим по фронту: каждая следующая пара встаёт дальше от центра на
		# шаг отряда. Глубина у всех одна, фланг просто шире
		var side: float = -1.0 if idx % 2 == 0 else 1.0
		var out: float = _AICfg.SCREEN_FLANK_SIDE \
			+ float(idx / 2) * _screen_step_for(uid)
		spot = home + course * _AICfg.SCREEN_FLANK_DIST + right * (side * out)
		return GameManager.land_target(spot)
	var step: float = _screen_step_for(uid)
	var per_row: int = _screen_per_row_for(uid)
	# Ширину линии считаем по ПОЛНОМУ гарнизону, а не по наличному: иначе каждый
	# доучившийся отряд переставлял бы всех своих собратьев (та же оговорка, что
	# была и раньше — она остаётся в силе)
	var in_row: int = mini(n, per_row)
	var row: int = idx / per_row
	var col: int = idx % per_row
	var centered: float = float(col) - float(in_row - 1) * 0.5
	# Второй эшелон — в промежутках первого
	if row % 2 == 1:
		centered += 0.5
	var lateral: float = centered * step
	# ── КУДА УХОДИТ ЛИШНИЙ ЭШЕЛОН: ЗАВИСИТ ОТ РОДА ВОЙСК ───────────────────
	# Прежде эшелоны у всех уходили НАЗАД, к замку, и это было верно ровно до
	# тех пор, пока отряд копейщиков считался узким. Как только ширина стала
	# считаться честно (15 колонок вместо шести), в одну линию перестали
	# помещаться семь отрядов копейщиков — и второй эшелон уехал назад РОВНО НА
	# ЛИНИЮ ЛУЧНИКОВ: 13 − 7 = 6 м при лучниках на 7 м. Стенд поймал это сразу
	# двумя проверками, «копейщики впереди лучников» и «посты разнесены»
	# (зазор вышел 1.0 м), и обе — по делу: копейщики физически встали своим
	# стрелкам в затылок.
	#
	# Позади копейщиков МЕСТА НЕТ И БЫТЬ НЕ МОЖЕТ: там по замыслу стоят
	# лучники, а за ними замок. Поэтому лишние отряды ПЕРВОЙ ЛИНИИ уходят
	# ВПЕРЁД, наращивая глубину строя от противника, а не в тыл. Назад
	# эшелонируются только лучники — за их спиной действительно пусто, и там
	# глубину зажимает пол SCREEN_MIN_DEPTH, чтобы пост не оказался за замком
	var back: float
	if uid == "archer":
		back = maxf(_AICfg.SCREEN_BOW_DIST - float(row) * _AICfg.SCREEN_ROW_DEPTH,
			SCREEN_MIN_DEPTH)
	else:
		back = _AICfg.SCREEN_SPEAR_DIST + float(row) * _AICfg.SCREEN_ROW_DEPTH
	spot = home + course * back + right * lateral
	return GameManager.land_target(spot)

func _guard_post(castle: Castle, idx: int, guard_count: int = 0) -> Vector3:
	if castle == null:
		return Vector3.ZERO
	var total: int = guard_count
	if total <= 0:
		for ct in _AICfg.combat_types():
			total += _AICfg.home_guard(String(ct))
	total = maxi(total, 3)
	var ang: float = TAU * float(idx) / float(total) - TAU * 0.25
	var c := castle.global_position
	return Vector3(c.x + cos(ang) * GUARD_RING, 0.0, c.z + sin(ang) * GUARD_RING)

## Смена роли/цели помечает отряд как «надо переиздать приказ».
## Без этого приказ уходил бы каждый такт и сбивал бойцов с пути.
## ── ОТСТУПАЮЩЕМУ ДРУГОЙ РОЛИ НЕ ДАЮТ ──────────────────────────────────────
## Пока отметка жива и отряд не втянут в ближний бой, любая попытка переназначить
## ему роль отбивается. Это ЕДИНСТВЕННОЕ место, через которое роли вообще
## меняются, поэтому одной проверки здесь хватает на все пути: и на раздачу
## постов гарнизона, и на боевой порядок, и на тактические переопределения
func _retreat_locked(sq: Dictionary) -> bool:
	if String(sq.get("role", "")) != ROLE_RETREAT:
		return false
	if Unit.game_ms() >= int(sq.get("retreat_until", 0)) \
			and not (_OptEA.garrison_trip_lock and _heading_to_castle(sq)):
		return false
	# Догнали и навязали контакт — разворачиваться можно и нужно: отряд спиной
	# к врагу не отступает, а гибнет (та же оговорка, что у _try_retreat)
	return not _in_melee(sq)

## Отряд группы стоит в очереди замка (ТЗ 21.10.2026): срок роли истёк, а
## дорога ещё идёт — дорога ИИ в замок 30-65 с при сроке роли 12 с, и
## переназначение роли на полпути отменяло поход (аудит лога партии 21.10)
func _heading_to_castle(sq: Dictionary) -> bool:
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and not u.is_dead() and u.retreating \
				and GameManager.squad_is_to_castle(u.squad_id):
			return true
	return false

## ── КУРС СТРОЯ ЗАДАЁТ ПЛАНИРОВЩИК, А НЕ ОБСТАНОВКА ────────────────────────
## `face` — куда обязан смотреть строй отряда. Задаётся ВМЕСТЕ с постом и вместе
## с ним замерзает. Без него курс считался в момент выдачи через
## `_order_course` → `_enemy_front_normal`, то есть по ОБЛАКУ ЖИВЫХ БОЙЦОВ
## ИГРОКА: те шевелятся, главная ось их облака гуляет, и каждые две секунды
## заслон получал новый угол разметки. Стоящий гарнизон при этом честно
## переставлялся всем составом — это и есть «пульсация раз в секунду».
##
## Vector3.ZERO означает «курс не задан, считай по обстановке» — так ходят
## полевые отряды, которым разворот вдоль чужой шеренги как раз нужен.
## Гашение переизданий плана (ручка ai_reissue_damp)
const AI_REISSUE_EPS_M := 8.0
const AI_REISSUE_TURN_COS := 0.9      # ≈ 25°
const AI_REISSUE_MIN_SEC := 8.0
const AI_ROLE_DWELL_SEC := 10.0
var reissue_damped: int = 0
var order_skips: int = 0
const AI_NUDGE_MIN_SEC := 6.0
## Центр нового плана ближе стольких метров к прошлому выданному — тот же план
const AI_SAME_PLAN_M := 3.0
var same_plan_skips: int = 0
var mission_skips: int = 0
const AI_NUDGE_GIVEUP := 3
const AI_NUDGE_SAME_M := 4.0
const AI_NUDGE_PROGRESS_M := 2.0
const AI_NUDGE_NEAR_M := 6.0
var nudges_given_up: int = 0

## Можно ли подтолкнуть отряд к точке плана сейчас (см. вызов в _command_squads)
func _nudge_ok(sq: Dictionary, members: Array, center: Vector3) -> bool:
	# ── ПАУЗА ПОСЛЕ СВЕЖЕГО ПЛАНА (ТЗ 21.11.2026, red_nudge_after_plan) ──
	# Новая точка обнуляет лестницу остывания ниже, и подталкивание шло через
	# такт после каждого плана — тот же план второй раз, пока отряд ещё не тронулся
	if _OptEA.red_nudge_after_plan and clock - float(sq.get("_plan_at", -1.0e9)) < _AICfg.RED_NUDGE_AFTER_PLAN_SEC:
		nudge_fresh_skips += 1
		return false
	# Отряд уже у точки плана — одно дособирание на точку, дальше стоит
	# (трасса: два подталкивания подряд у стоящего в 1 м от точки)
	if _OptEA.red_nudge_after_plan:
		var c1: Vector3 = _squad_centroid(members)
		if Vector2(c1.x - center.x, c1.z - center.z).length() <= AI_NUDGE_NEAR_M:
			var op: Variant = sq.get("_nudge_once_pt")
			if op != null and Vector2((op as Vector3).x - center.x, (op as Vector3).z - center.z).length() <= AI_NUDGE_SAME_M:
				nudge_fresh_skips += 1
				return false
			sq["_nudge_once_pt"] = center
	var cc: Vector3 = _squad_centroid(members)
	var pt: Variant = sq.get("_nudge_pt")
	var n: int = int(sq.get("_nudge_n", 0))
	if pt == null or Vector2((pt as Vector3).x - center.x, (pt as Vector3).z - center.z).length() > AI_NUDGE_SAME_M:
		n = 0
		sq["_nudge_near_n"] = 0
	else:
		# Центр продвинулся к точке с прошлого подталкивания — серия не растёт
		var last_c: Vector3 = sq.get("_nudge_c", cc)
		var d_now: float = Vector2(cc.x - center.x, cc.z - center.z).length()
		var d_was: float = Vector2(last_c.x - center.x, last_c.z - center.z).length()
		if d_was - d_now >= AI_NUDGE_PROGRESS_M:
			n = maxi(n - 1, 0)
		# Сдаётся только застрявший в пути (центр дальше AI_NUDGE_NEAR_M):
		# отряд у места дособирает кирпич подталкиваниями с ровным остыванием
		# (qa_red_tactics B3 — разброс 4.8 м, когда сдавался и он)
		# У места — как раньше, без остывания: спам давали застрявшие в пути
		if d_now <= AI_NUDGE_NEAR_M:
			# ── У МЕСТА — ТОЖЕ С ОСТЫВАНИЕМ (ТЗ 13.11.2026, ai_settle_sleep) ──
			# «Отряд пришёл и перестраивается на месте каждую секунду»: у точки
			# подталкивание шло каждый такт ИИ (2 с) без остывания — весь план
			# заново, места по положению (_slot_order) перетасовывались. Теперь
			# 6 → 12 → 24 → 48 с между подталкиваниями в ту же точку: кирпич
			# дособирается первыми (qa_red_tactics B3), дальше отряд спит
			if _OptEA.ai_settle_sleep:
				var nn: int = int(sq.get("_nudge_near_n", 0))
				var cdn: float = AI_NUDGE_MIN_SEC * float(1 << mini(nn, 3))
				if nn > 0 and clock - float(sq.get("_nudge_at", -1e9)) < cdn:
					return false
				sq["_nudge_near_n"] = nn + 1
				sq["_nudge_n"] = 0
				sq["_nudge_at"] = clock
				sq["_nudge_pt"] = center
				sq["_nudge_c"] = cc
				return true
			sq["_nudge_n"] = 0
			sq["_nudge_at"] = clock
			return true
		if n >= AI_NUDGE_GIVEUP:
			return false
		var cd: float = AI_NUDGE_MIN_SEC * float(1 << mini(n, 3))
		if clock - float(sq.get("_nudge_at", -1e9)) < cd:
			return false
	n = mini(n + 1, AI_NUDGE_GIVEUP)
	if n >= AI_NUDGE_GIVEUP:
		nudges_given_up += 1
	sq["_nudge_n"] = n
	sq["_nudge_pt"] = center
	sq["_nudge_c"] = cc
	sq["_nudge_at"] = clock
	return true

func _set_role(sq: Dictionary, role: String, target: Vector3,
		face: Vector3 = Vector3.ZERO) -> void:
	if role != ROLE_RETREAT and _retreat_locked(sq):
		return
	var moved: bool = (sq["target"] as Vector3).distance_to(target) > 2.0
	# Смена курса — такая же причина переиздать приказ, как и смена точки:
	# порог в четверть радиана (≈14°) отсекает дрожание, но пропускает разворот
	var old_face: Vector3 = sq.get("face", Vector3.ZERO)
	var turned: bool = old_face.length_squared() > 1e-6 \
		and face.length_squared() > 1e-6 and old_face.dot(face) < 0.97
	var role_changed: bool = String(sq["role"]) != role
	# ── ГАШЕНИЕ ПЕРЕИЗДАНИЙ (ТЗ 04.11.2026, ручка ai_reissue_damp) ─────────
	# Зонд qa_order_spam: точка плана той же роли считается каждый такт от
	# ДВИЖУЩИХСЯ вещей (центр волны, ближайший боец игрока, место последней
	# потери, «ждать остальных» — центр самого отряда), и любой сдвиг > 2 м
	# или поворот курса на 14° переиздавал приказ ВСЕМУ отряду раз в 2 с:
	# штурм — 1290 приказов в минуту и 280 возвратов A→B→A, отряд скакал между
	# «штурмом» и «рудником». Теперь та же роль переиздаётся, только если
	# точка ушла дальше AI_REISSUE_EPS_M (или курс — дальше AI_REISSUE_TURN_COS),
	# и не чаще AI_REISSUE_MIN_SEC; смена роли держится AI_ROLE_DWELL_SEC
	# (отход — сразу). План, оставленный прежним, отряд просто дописывает.
	# ГАСИТСЯ ТОЛЬКО КАЧАНИЕ: возврат к ПРЕДЫДУЩЕЙ роли (A→B→A) раньше
	# AI_ROLE_DWELL_SEC и возврат к ПРЕДЫДУЩЕЙ точке раньше AI_REISSUE_MIN_SEC.
	# Новая роль и новая дальняя точка — сразу: это новый план (смена тактики,
	# пост), его задержка ломала расстановку (qa_ai 5-7)
	if _OptEA.ai_reissue_damp and String(sq["role"]) != "" and role != ROLE_RETREAT:
		var since: float = float(sq.get("_issued_at", -1e9))
		if role_changed:
			if String(sq["role"]) != ROLE_RETREAT and String(sq.get("_prev_role", "")) == role \
					and clock - float(sq.get("_role_at", -1e9)) < AI_ROLE_DWELL_SEC:
				reissue_damped += 1
				return
		elif moved or turned:
			var far: bool = (sq["target"] as Vector3).distance_to(target) > AI_REISSUE_EPS_M
			var swung: bool = old_face.length_squared() > 1e-6 and face.length_squared() > 1e-6 \
				and old_face.dot(face) < AI_REISSUE_TURN_COS
			var ptv: Variant = sq.get("_prev_target")
			var back: bool = ptv != null and (ptv as Vector3).distance_to(target) < AI_REISSUE_EPS_M * 0.6
			if (not far and not swung) or (back and clock - since < AI_REISSUE_MIN_SEC):
				reissue_damped += 1
				return
			# ── ОСТЫВАНИЕ ПЕРЕИЗДАНИЯ (ТЗ 21.11.2026, red_reissue_cooldown) ──
			# Трасса: точка той же роли ползла на 8-15 м каждые 2-7 с (центр
			# армии, номер места) — фильтр выше гасил только возврат назад.
			# Сдвиг меньше RED_REISSUE_BIG_M от точки, куда отряд УЖЕ идёт, —
			# не чаще RED_REISSUE_SAME_SEC от прошлого плана
			if _OptEA.red_reissue_cooldown and _keep_settled and (sq["target"] as Vector3).distance_to(target) < _AICfg.RED_REISSUE_BIG_M:
				if clock - since < _AICfg.RED_REISSUE_SAME_SEC or _settled_at(sq, sq["target"] as Vector3):
					reissue_damped += 1
					reissue_cd_skips += 1
					return
	sq["face"] = face
	if role_changed or moved or turned:
		sq["_fresh_why"] = "смена роли" if role_changed else ("сдвиг точки" if moved else "поворот курса")
		if role_changed:
			sq["_role_at"] = clock
			sq["_prev_role"] = String(sq["role"])
		sq["_prev_target"] = sq["target"]
		sq["_issued_at"] = clock
		sq["role"]   = role
		sq["target"] = target
		sq["issued"] = false

## Вызов _set_role из периодического пересчёта (рубеж, удар, волна) — только
## там пришедший отряд держит прежнюю точку; прямые задачи тактики и штаба — сразу
var _keep_settled: bool = false

## Отряд пришёл и стоит у своей точки плана: середина ближе AI_NUDGE_NEAR_M,
## стоят не меньше половины и никто не бьётся (red_reissue_cooldown) — такой
## отряд держит прежнюю точку, пока новая не ушла дальше RED_REISSUE_BIG_M
func _settled_at(sq: Dictionary, pt: Vector3) -> bool:
	var members: Array = sq["members"]
	if members.is_empty():
		return false
	var c: Vector3 = _squad_centroid(members)
	if c == Vector3.ZERO or Vector2(c.x - pt.x, c.z - pt.z).length() > AI_NUDGE_NEAR_M:
		return false
	var idle := 0
	for m in members:
		if not is_instance_valid(m):
			continue
		var u: Unit = m
		if u.state == Unit.State.ATTACKING:
			return false
		if u.state == Unit.State.IDLE:
			idle += 1
	return idle * 2 >= members.size()

## Разрешено ли ЭТОМУ отряду срываться с поста ради контратаки.
## В обычной обороне — всем. На последнем рубеже у замка — только рыцарям:
## иначе построение, ради которого войска и отводились, рассыпается сразу же
func _may_counter_attack(sq: Dictionary) -> bool:
	if not last_stand:
		return true
	return String(sq["type"]) == "warrior"

# ═════════════════════════════════════════════════════════════════════════════
# ТАКТИЧЕСКИЙ СЛОЙ: ЧТО ДЕЛАТЬ ПРЯМО СЕЙЧАС
# ═════════════════════════════════════════════════════════════════════════════
# Считается РАЗ В ТАКТ (THINK_INTERVAL = 2 с) и РАЗ НА ОТРЯД — не на бойца.
# Армия ИИ это десяток отрядов; те же решения, посчитанные поимённо, стоили бы
# в двадцать раз дороже и не изменили бы ни одного из них: отступает, обходит и
# прячется отряд целиком, а не отдельный человек.
#
# Вызывается из _apply_orders, а не из каждой ветки команд, НАМЕРЕННО:
# _apply_orders — единственное место, где приказы вообще уходят к бойцам, и
# тактика, привязанная к нему, не может быть забыта в новой ветке планирования.
#
# ПОРЯДОК ПРОВЕРОК = ПОРЯДОК ПРИОРИТЕТОВ. Выбитый отряд уходит, что бы ему ни
# планировали; уцелевшие лучники прячутся; мечники идут в обход. Каждый отряд
# получает не больше одной тактической роли за такт
func _tactical_overrides(castle: Castle) -> void:
	if not _peace_over:
		return
	for s in squads:
		var sq: Dictionary = s
		if (sq["members"] as Array).is_empty():
			continue
		var _tt: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
		if _try_retreat(sq, castle):
			if _OptEA.sys_meter: _OptEA.sys_add("ai_t_retreat", Time.get_ticks_usec() - _tt)
			continue
		if _OptEA.sys_meter: _OptEA.sys_add("ai_t_retreat", Time.get_ticks_usec() - _tt); _tt = Time.get_ticks_usec()
		match String(sq["type"]):
			"archer":
				_try_kite(sq)
				if _OptEA.sys_meter: _OptEA.sys_add("ai_t_kite", Time.get_ticks_usec() - _tt)
			"warrior":
				_try_flank(sq)
				if _OptEA.sys_meter: _OptEA.sys_add("ai_t_flank", Time.get_ticks_usec() - _tt)

## Боеспособность отряда: живое здоровье против здоровья того же отряда В ЕГО
## ЛУЧШЕМ СОСТАВЕ (sq["peak"] — наибольшая численность, которой он достигал).
##
## ЗДЕСЬ БЫЛА ЛОВУШКА, И ОНА СТОИЛА БЫ ИИ ВСЕЙ АРМИИ. Сначала знаменателем
## стояла ШТАТНАЯ численность (_UCfg.squad_size) — «доля от полного отряда».
## Звучит правильно, но отряды ИИ собираются пополнением: барак выпускает
## бойцов шеренгами, и _regroup заводит отряд с ОДНОГО человека, доливая
## остальных следующими тактами. По штатной мерке такой отряд боеспособен на
## 5%, то есть свежее пополнение, едва выйдя из ворот, разворачивалось и
## уходило обратно в замок — навсегда, потому что там оно снова становилось
## пополнением. Стенд поймал это на ровном месте: у шести мечников роль вышла
## «отход» вместо «обход».
##
## Отсчёт от собственного пика лишён этого порока и вдобавок точнее отвечает
## заказу («при КРИТИЧЕСКОМ УРОНЕ»): целый отряд любого размера боеспособен на
## единицу, а падает эта величина ровно от потерь и ран — от того, что и
## называется уроном
func _squad_strength(sq: Dictionary) -> float:
	var members: Array = sq["members"]
	if members.is_empty():
		return 0.0
	var sample: Unit = null
	var hp := 0.0
	for m in members:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		if sample == null:
			sample = u
		hp += u.current_health
	if sample == null:
		return 0.0
	var peak: int = maxi(int(sq.get("peak", members.size())), 1)
	var full_hp: float = float(peak) * maxf(sample.max_health, 1.0)
	return hp / full_hp

## НАИБОЛЬШИЙ РАНГ ВЕТЕРАНСТВА В ТАКТИЧЕСКОЙ ГРУППЕ.
## Группа ИИ — это НЕ отряд реестра: в неё может входить несколько отрядов, и
## ранги у них разные. «Есть ли что беречь» решает лучший из них.
## Ноль означает «новобранцы, ни одной лычки»
func _squad_vet_level(sq: Dictionary) -> int:
	var best := 0
	var seen: Dictionary = {}
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null:
			continue
		var sid: int = u.squad_id
		if sid <= 0 or seen.has(sid):
			continue
		seen[sid] = true
		best = maxi(best, GameManager.squad_level(sid))
	return best

## ── ОТСТУПЛЕНИЕ В КРЕПОСТЬ ──────────────────────────────────────────────────
## Выбитый отряд, оставленный в поле, доедают бесплатно. Отправленный в замок —
## лечится и пополняется до штатной численности и возвращается в строй.
##
## Отправка идёт ШТАТНЫМ механизмом гарнизона (Castle.request_garrison), а не
## своим приказом «идти к замку»: тот сам снимает разметку строя, переводит
## бойцов в режим отхода (без перехвата, без авто-агро, сквозь чужие строи) и
## впускает их внутрь. Своя реализация повторила бы всё это хуже.
##
## Номер отряда берётся У БОЙЦОВ, а не у записи ИИ: гарнизон оперирует отрядами
## GameManager, а запись ИИ — своя группировка, и в неё после потерь могут
## попасть остатки нескольких разных отрядов найма
## Есть ли у записи ИИ хоть один боец, до которого прямо сейчас достают оружием.
## Номера отрядов берутся У БОЙЦОВ, а не у записи ИИ: одна запись ИИ может
## содержать остатки нескольких отрядов найма (см. _try_retreat ниже)
func _in_melee(sq: Dictionary) -> bool:
	var seen: Dictionary = {}
	for m in sq["members"]:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		var sid: int = u.squad_id
		if sid <= 0 or seen.has(sid):
			continue
		seen[sid] = true
		if GameManager.squad_engaged(sid) > 0:
			return true
	return false

## ── НАГНАЛИ НА ОТХОДЕ — РАЗВОРОТ ВСЕМ ОТРЯДОМ (ручка red_retreat_turn) ────
## Разбор партии владельца 14.11 (зерно 1467703949, «Пассив»): в дороге к
## замку красный терял 20 % ушедших (501 боец, 23 отряда не дошли вовсе,
## средняя дорога 102 м) — шлейф тел по своей половине, «бегают одиночками».
## Оговорка «в рукопашной разворачиваться можно» (_retreat_locked) не
## срабатывала НИКОГДА: _in_melee читает squad_engaged — число бойцов С ЦЕЛЬЮ
## на длине оружия, а begin_retreat цель снимает, и режим отхода глушит и
## авто-агро, и ответный удар. Отходящий «в бою» не бывал по построению, а
## преследователь срезал его хвост поштучно.
## Признак «нагнали» — УДАРЫ ПО НАМ: не меньше RETREAT_TURN_HURT бойцов под
## ударом игрока за RETREAT_TURN_HURT_MS и чужой боец не дальше
## RETREAT_TURN_REACH от ударенного (стрела издалека — не повод вставать)
const RETREAT_TURN_HURT := 2
const RETREAT_TURN_HURT_MS := 1500
const RETREAT_TURN_REACH := 4.0
const RETREAT_TURN_DWELL_MS := 12000
var retreat_turns: int = 0

func _retreat_turn(sq: Dictionary) -> bool:
	var now: int = Unit.now_ms
	var hurt := 0
	var foe: Unit = null
	var alive: Array = []
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u._panicked:
			continue
		alive.append(u)
		if now - u._hurt_by_player_ms > RETREAT_TURN_HURT_MS:
			continue
		hurt += 1
		if foe == null:
			var p: Vector3 = u.global_position
			var f = GameManager.army.nearest_of_side(p.x, p.z,
				_foe_f, RETREAT_TURN_REACH)
			if f != null and is_instance_valid(f):
				foe = f as Unit
	if hurt < RETREAT_TURN_HURT or foe == null or alive.is_empty():
		return false
	# Отход снимается ПО ФАКТУ (force): замок отхода бойца держит исполнение,
	# а решение отменено здесь. Замок сам отменит поход, увидев бойцов не в
	# отходе и не в покое (Castle._process_garrison → garrison_cancel)
	for u in alive:
		(u as Unit).end_retreat(true)
		(u as Unit).command_attack(foe, true)
	sq["role"] = ROLE_FIELD
	sq["target"] = foe.global_position
	sq["retreat_until"] = 0
	sq["retreat_turn_ms"] = Unit.game_ms()
	sq["issued"] = true
	sq["_role_at"] = clock
	retreat_turns += 1
	last_action += "|разворот отходящего %s" % String(sq["type"])
	return true

func _try_retreat(sq: Dictionary, castle: Castle) -> bool:
	if not _AICfg.AI_SQUAD_RETREAT or castle == null:
		return false
	# Уже отступает: приказ отдан замком, переиздавать нечего. Роль спадёт сама,
	# когда бойцы уйдут внутрь (_regroup выкидывает их из состава)
	if String(sq["role"]) == ROLE_RETREAT:
		if _OptEA.red_retreat_turn and _retreat_turn(sq):
			return false
		return true
	# Развернувшийся отряд (см. _retreat_turn) RETREAT_TURN_DWELL_MS не отходит
	if _OptEA.red_retreat_turn \
			and Unit.game_ms() - int(sq.get("retreat_turn_ms", -10000000)) < RETREAT_TURN_DWELL_MS:
		return false
	# ── ПОРОГ ОТХОДА У ВЕТЕРАНОВ СВОЙ ───────────────────────────────────────
	# Заказ владельца: опытный отряд обязан уходить на восстановление, а не
	# погибать. Разбор, почему число отдельное, — в AICfg.RETREAT_STRENGTH_VETERAN.
	# Ранг берётся МАКСИМАЛЬНЫЙ по составу: тактическая группа ИИ (sq) может
	# держать несколько отрядов реестра, и «есть ли что беречь» решает лучший
	# из них, а не первый попавшийся
	var limit: float = _AICfg.RETREAT_STRENGTH
	if _squad_vet_level(sq) >= _AICfg.RETREAT_VETERAN_LEVEL:
		limit = maxf(limit, _AICfg.RETREAT_STRENGTH_VETERAN)
	var strength: float = _squad_strength(sq)
	# ── ДОКОМПЛЕКТАЦИЯ В ТИШИНЕ (ТЗ 27.10.2026, разд. 4, ручка ai_refill_home) ─
	# Отряд ниже RETREAT_REFILL_STRENGTH, рядом с которым нет противника,
	# идёт в замок лечиться и пополняться (замок это умеет: лечит, набирает до
	# штата, выпускает целым). Прежде такой отряд стоял огрызком на рубеже до
	# следующего боя — и на экране армия красного выглядела рассыпанной
	var refill: bool = false
	if strength > limit:
		if not (_OptEA.ai_refill_home and strength <= _AICfg.RETREAT_REFILL_STRENGTH):
			return false
		refill = true
	# ── ЗАВЯЗАЛСЯ В РУКОПАШНОЙ — ДЕРЁТСЯ ДО КОНЦА ───────────────────────────
	# Отряд, развернувшийся спиной посреди схватки, не отступает, а гибнет: он
	# идёт к воротам сквозь тех, кто до него достаёт, не отвечает (режим отхода
	# глушит и авто-агро, и ответный удар) и получает весь урон бесплатно. Это и
	# есть «трусость ИИ» из отчёта — механика отхода сама по себе верна, неверен
	# был момент её применения.
	#
	# Правило: отходить можно ДО контакта и ПОСЛЕ него, но не ИЗ него. Пока
	# оружие достаёт хотя бы до одного бойца отряда, решение об отходе просто не
	# принимается, и отряд дерётся обычным порядком. Уцелевшие уйдут в замок
	# следующим тактом, когда контакт разорвётся; полноценная система морали и
	# паники — отдельная работа, здесь её нет намеренно.
	#
	# «Контакт» берётся из бухгалтерии боя (GameManager.squad_engaged): она уже
	# считает это раз в 0.4 с на отряд, своего обхода бойцов не добавляется
	if _AICfg.AI_NO_RETREAT_IN_MELEE and _in_melee(sq):
		return false
	# Отступают ОТ КОГО-ТО. Уводить отряд с поста из-за старых ран, когда вокруг
	# тихо, значит оголить рубеж без всякой причины
	var anchor := _squad_centroid(sq["members"])
	if refill:
		# На докомплектацию — только когда вокруг тихо
		if _nearest_player_target(anchor, _AICfg.DEFENSE_ENGAGE_RADIUS) != null:
			return false
	elif _nearest_player_target(anchor, _AICfg.RETREAT_THREAT_RADIUS) == null:
		return false
	# ── У САМОГО ПРОТИВНИКА РЕШЕНИЕ ОБ АТАКЕ НЕ ОТМЕНЯЕТСЯ ─────────────────
	# Разбор — в AICfg.AI_NO_RETREAT_RANGE. Коротко: запрет по КОНТАКТУ выше
	# срабатывает уже после первого удара, а разворот случается раньше — отряд
	# дошёл на дистанцию выстрела, получил стрелу и пошёл обратно, ни разу не
	# ударив. Проверка стоит ПОСЛЕ поиска угрозы: тот же самый скан, второго не
	# добавляется
	if _AICfg.AI_NO_RETREAT_RANGE > 0.0 \
			and _nearest_player_target(anchor, _AICfg.AI_NO_RETREAT_RANGE) != null:
		return false
	var sent := false
	var seen: Dictionary = {}
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null:
			continue
		var sid: int = u.squad_id
		if sid <= 0 or seen.has(sid):
			continue
		seen[sid] = true
		if _castle_has_room(castle, sid) and castle.request_garrison(sid):
			sent = true
		elif _OptEA.castle_slots_2_8 and _OptEA.red_heal_queue and castle.split_slots() \
				and GameManager.squad_queue_at_castle(sid, castle):
			# Крепость 2 + 8 полна (ТЗ 23.11.2026): те же правила, что у игрока —
			# отряд встаёт в очередь у стены и заходит, когда освободится место
			sent = true
	if not sent:
		return false          # гарнизон полон — деремся там, где стоим
	if refill:
		refill_trips += 1
	_set_role(sq, ROLE_RETREAT, castle.global_position)
	# ── РЕШЕНИЕ ЗАФИКСИРОВАНО (см. AICfg.RETREAT_MIN_SEC) ──────────────────
	# До этой отметки отряду не выдадут никакой другой роли, сколько бы раз
	# такт размышления ни пересчитал цели. Именно пересчёт и разворачивал его
	# на полпути обратно в бой
	sq["retreat_until"] = Unit.game_ms() \
		+ int(_AICfg.RETREAT_MIN_SEC * 1000.0)
	sq["issued"] = true       # приказ уже отдан замком, свой поверх не нужен
	last_action += "|отход отряда %s в замок" % String(sq["type"])
	return true

## ── КАЙТ ЛУЧНИКОВ ───────────────────────────────────────────────────────────
## Лучник в ближнем бою бесполезен и умирает первым. Подошла пехота — отряд
## отходит ЗА СПИНУ ближайшей своей пехоты и стреляет оттуда.
## Если прикрывать некем, отходит просто от угрозы: даже голое отступление
## лучше, чем стоять и получать по зубам оружием, которым не ответишь
func _try_kite(sq: Dictionary) -> bool:
	if not _AICfg.AI_ARCHER_KITE:
		return false
	var anchor := _squad_centroid(sq["members"])
	var foe := _nearest_player_melee(anchor, _AICfg.KITE_TRIGGER_DIST)
	if foe == null:
		return false
	var fpos: Vector3 = foe.global_position
	var cover := _nearest_own_melee_centroid(anchor)
	var spot: Vector3
	if cover != Vector3.INF:
		# «За спиной» считается ОТ УГРОЗЫ, а не от лучников: прикрытие имеет
		# смысл только тогда, когда пехота оказывается МЕЖДУ ними
		var away := cover - fpos
		away.y = 0.0
		if away.length() < 0.01:
			away = anchor - fpos
			away.y = 0.0
		if away.length() < 0.01:
			away = Vector3.FORWARD
		spot = cover + away.normalized() * _AICfg.KITE_BACK_DIST
	else:
		var back := anchor - fpos
		back.y = 0.0
		if back.length() < 0.01:
			back = Vector3.FORWARD
		spot = anchor + back.normalized() * _AICfg.KITE_BACK_DIST
	_set_role(sq, ROLE_KITE, GameManager.land_target(spot))
	return true

## ── ФЛАНГОВЫЙ ОБХОД МЕЧНИКОВ ────────────────────────────────────────────────
## Мечник, пущенный в лоб на строй копейщиков, — это размен, который ИИ всегда
## проигрывает: у копья и досягаемость больше, и фаланга держит строй. Его дело
## — обойти стену по дуге и добраться до стрелков, у которых в ближнем бою нет
## ничего.
##
## Обход двухшаговый: пока далеко, отряд идёт в точку СБОКУ от стрелков (мимо
## лобового строя), и только вблизи переходит в атаку. Первый шаг отдаётся
## БЕГОМ (см. _apply_orders): бегущий отряд не перехватывается чужой линией и
## не втягивается в авто-бой — то есть действительно обходит, а не застревает в
## первой же стычке. Плата за это честная: на бегу мечники уязвимы
func _try_flank(sq: Dictionary) -> bool:
	if not _AICfg.AI_WARRIOR_FLANK:
		return false
	var anchor := _squad_centroid(sq["members"])
	# Стрелки ищутся рядом с ЦЕЛЬЮ ВОЛНЫ, а не рядом с самим отрядом: обход
	# затевается заранее, когда до чужого строя ещё далеко
	var prey := _nearest_player_ranged(sq["target"] as Vector3, _AICfg.FLANK_REACH)
	if prey == null:
		return false
	var ppos: Vector3 = prey.global_position
	var course := ppos - anchor
	course.y = 0.0
	var dist := course.length()
	if dist < 0.01:
		return false
	course = course.normalized()
	var right := Vector3(-course.z, 0.0, course.x)
	# Сторона обхода закреплена за отрядом навсегда (по номеру первого бойца):
	# иначе два отряда мечников каждый такт менялись бы краями и топтались
	var side: float = 1.0 if (int(sq.get("flank_side", 0)) == 0) else -1.0
	if dist > _AICfg.FLANK_TRIGGER_DIST:
		sq["flank_close"] = false
		var wp := ppos + right * (side * _AICfg.FLANK_ARC_RADIUS) - course * 4.0
		_set_role(sq, ROLE_FLANK, GameManager.land_target(wp))
	else:
		sq["flank_close"] = true
		_set_role(sq, ROLE_FLANK, ppos)
	return true

## Ближайший боец игрока БЛИЖНЕГО боя (порог дальности — из конфига, чтобы
## новый род войск подхватился сам)
func _nearest_player_melee(from: Vector3, radius: float) -> Node3D:
	return _nearest_player_unit(from, radius, false)

## Ближайший СТРЕЛОК игрока
func _nearest_player_ranged(from: Vector3, radius: float) -> Node3D:
	return _nearest_player_unit(from, radius, true)

## Обход группы здесь ОСТАВЛЕН СОЗНАТЕЛЬНО: нужен ближайший боец С ЗАДАННЫМ
## РОДОМ (стрелок или рукопашник), а сетка про род ничего не знает — она
## различает только стороны. Зато и зовут это редко: один раз на отряд в роли
## обхода, а не на бойца (см. _apply_orders). Радиус проверяется ПЕРВЫМ, до
## чтения свойств узла, — это отсекает подавляющее большинство кандидатов
func _nearest_player_unit(from: Vector3, radius: float, ranged: bool) -> Node3D:
	var best: Node3D = null
	var best_d := radius
	var fx: float = from.x
	var fz: float = from.z
	var rr: float = radius * radius
	if _OptEA.ai_pu_snapshot:
		_pu_snap()
		var want: int = PU_RANGED if ranged else 0
		for i in _pu_near(fx, fz, radius):
			var sdx: float = fx - _pu_x[i]
			var sdz: float = fz - _pu_z[i]
			var sd2: float = sdx * sdx + sdz * sdz
			if sd2 >= rr:
				continue
			var fl: int = _pu_flags[i]
			if (fl & PU_WORKER) != 0 or (fl & PU_RANGED) != want:
				continue
			var sd: float = sqrt(sd2)
			if sd < best_d:
				best_d = sd
				best = _pu_nodes[i]
		return best
	for n in main.get_tree().get_nodes_in_group(_foe_ug):
		if not is_instance_valid(n):
			continue
		var p: Vector3 = (n as Node3D).global_position
		var dx: float = fx - p.x
		var dz: float = fz - p.z
		var d2: float = dx * dx + dz * dz
		if d2 >= rr:
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u is Worker:
			continue
		var is_ranged: bool = u.attack_range >= _AICfg.RANGED_ATTACK_RANGE
		if is_ranged != ranged:
			continue
		var d: float = sqrt(d2)
		if d < best_d:
			best_d = d
			best = u
	return best

## Середина ближайшего СВОЕГО отряда ближнего боя — за его спину и прячутся
## лучники. Vector3.INF — прикрывать некем
func _nearest_own_melee_centroid(from: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d := INF
	for s in squads:
		var sq: Dictionary = s
		var uid: String = String(sq["type"])
		if uid == "archer":
			continue
		var members: Array = sq["members"]
		if members.is_empty():
			continue
		var c := _squad_centroid(members)
		var d: float = from.distance_to(c)
		if d < best_d:
			best_d = d
			best = c
	return best

# ─────────────────────────────────────────────────────────────────────────────
# ВЫДАЧА ПРИКАЗОВ РАЗМАЗАНА ПО КАДРАМ
#
# Такт размышления идёт раз в THINK_INTERVAL (2 с), и ВСЯ его работа падала в
# ОДИН кадр: решение по отряду плюс обход всех его бойцов с command_move/
# command_attack на каждого. На шести сотнях бойцов ИИ это заметный горб раз в
# две секунды — тот самый «синхронный пульс», который видно как рывок всей
# армии разом.
#
# Решение (дешёвая часть) по-прежнему принимается сразу и на все отряды —
# обстановка обязана быть согласованной, иначе половина отрядов планировала бы
# по одной картине мира, половина по другой. А вот РАЗДАЧА (дорогая часть)
# складывается в очередь и разбирается по ORDER_BUDGET_MEMBERS бойцов за кадр.
# При шести сотнях бойцов это три-четыре кадра, то есть 50-70 мс — на фоне
# двухсекундного такта задержка неощутима, а горб исчезает.
#
# Тот же приём, что и с фазами коридоров отрядов (GameManager._sweep_corridors):
# кадр держит работа В ОДНОМ КАДРЕ, а не за секунду.
# ─────────────────────────────────────────────────────────────────────────────

## План выдачи: по записи на отряд, каждая — уже принятое решение
var _order_queue: Array = []
var _order_at: int = 0

const ORDER_BUDGET_MEMBERS := 200
## ── БЮДЖЕТ РАЗДАЧИ ПО ВРЕМЕНИ, С ВОЗОБНОВЛЕНИЕМ ВНУТРИ ОТРЯДА (ТЗ 03.11.2026,
## пятое письмо: «падает FPS, когда нападают толпой») ─────────────────────────
## Зонд qa_log_1103/Probe (sys=1): первая порция раздачи — 20-64 мс в ОДНОМ
## кадре раз в такт размышления (2 с). Бюджет в 200 бойцов считался по
## отрядам целиком (план в 60 бойцов выдавался весь), а приказ бойцу стоит
## 0.1-0.25 мс (будит, стойка, цель отряда, дорога) — до 260 приказов за кадр.
## Теперь кадр отдаёт раздаче не больше ORDER_BUDGET_USEC, план отряда
## продолжается со следующего бойца в следующем кадре (раскладка мест
## посчитана один раз и лежит в плане). Ручка perf_config.ai_order_time_budget
const ORDER_BUDGET_USEC := 2000
static var order_frames_split: int = 0     # стендам: сколько раз план разрезан

## Разобрать очередь приказов. Зовётся КАЖДЫЙ кадр из _process
func _drain_orders() -> void:
	if _order_at >= _order_queue.size():
		return
	if _OptEA.ai_order_time_budget:
		var deadline: int = Time.get_ticks_usec() + ORDER_BUDGET_USEC
		while _order_at < _order_queue.size():
			var plan_t: Dictionary = _order_queue[_order_at]
			if not _issue_plan(plan_t, deadline):
				order_frames_split += 1
				break
			_order_at += 1
			if Time.get_ticks_usec() >= deadline:
				break
	else:
		var left: int = ORDER_BUDGET_MEMBERS
		while _order_at < _order_queue.size() and left > 0:
			var plan: Dictionary = _order_queue[_order_at]
			_order_at += 1
			_issue_plan(plan)
			left -= maxi((plan["members"] as Array).size(), 1)
	if _order_at >= _order_queue.size():
		_order_queue.clear()
		_order_at = 0

func _apply_orders() -> void:
	var _to: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	_tactical_overrides(_find_castle())
	if _OptEA.sys_meter: _OptEA.sys_add("ai_tactical", Time.get_ticks_usec() - _to)
	# Недоразобранный план прошлого такта выбрасывается целиком: обстановка
	# пересчитана, и выдавать поверх неё вчерашние приказы было бы хуже, чем
	# не выдать вовсе. Но отряд, чей план так и не роздан, обязан получить
	# его заново: иначе «issued» врёт, и он стоит без приказа (16.11.2026)
	# ── НЕРОЗДАННЫЙ ПЛАН ПРОДОЛЖАЕТСЯ, А НЕ ПЕРЕИЗДАЁТСЯ (ТЗ 20.11.2026, ручка
	# red_plan_carry) ─────────────────────────────────────────────────────────
	# Зонд qa_red_front/Save на сейве владельца: очередь за такт (2 с) не
	# успевала раздать планы 20+ отрядов (бюджет 2 мс на кадр), хвост
	# выбрасывался, отряд получал «приказ не отдан» и ВЕСЬ план заново — «план
	# не роздан (точка та же)» — больше половины переизданий красного; хвост
	# очереди при этом всегда тот же (порядок отрядов не меняется) и голодал.
	# Теперь недоразданный план встаёт первым в новую очередь и продолжается с
	# того бойца, где остановился; новый план отряду в этом такте его гасит
	var carried: Array = []
	if _OptEA.red_plan_carry:
		for qi in range(_order_at, _order_queue.size()):
			var cpl: Dictionary = _order_queue[qi]
			if bool(cpl.get("_dead", false)):
				continue
			var csq: Variant = cpl.get("sq")
			if csq != null:
				(csq as Dictionary)["_carry"] = cpl
				carried.append(cpl)
				plans_carried += 1
	elif _OptEA.ai_plan_lost_reissue:
		for qi in range(_order_at, _order_queue.size()):
			var lost: Variant = (_order_queue[qi] as Dictionary).get("sq")
			if lost != null:
				(lost as Dictionary)["issued"] = false
				(lost as Dictionary)["_fresh_why"] = "план не роздан"
	_order_queue.clear()
	_order_at = 0
	for cpl2 in carried:
		_order_queue.append(cpl2)
	# ── ПЛАНЫ ОТРЯДОВ — ПО БЮДЖЕТУ ВРЕМЕНИ, КАДРАМИ (ТЗ 19.11.2026) ─────────
	# Сторож тяжёлых кадров: разбор 28 отрядов одним кадром — 12-27 мс и после
	# снимка армии игрока. В партии (такт по частям) кадр отдаёт планам не
	# больше APPLY_BUDGET_USEC, остаток — следующими кадрами из _process.
	# Стенды, зовущие tick() / _apply_orders() руками, получают всё сразу
	if _OptEA.ai_apply_slice and _tk_stage_split:
		_ap_list = squads.duplicate()
		_ap_i = 0
		_apply_step(false)
		return
	_ap_list = []
	_ap_i = 0
	for s in squads:
		_apply_one(s)
	# Первую порцию выдаём сразу, в этом же кадре: отряды, попавшие в начало
	# очереди, не должны ждать следующего кадра без причины
	var _td: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	_drain_orders()
	if _OptEA.sys_meter: _OptEA.sys_add("ai_drain", Time.get_ticks_usec() - _td)

const APPLY_BUDGET_USEC := 2500
var _ap_list: Array = []
var _ap_i: int = 0
static var apply_frames_split: int = 0     # стендам: сколько раз разбор планов разрезан

## Порция разбора планов (см. _apply_orders). later — продолжение на следующем
## кадре: состав отряда мог потерять бойцов (правило 5)
func _apply_step(later: bool) -> void:
	var t0: int = Time.get_ticks_usec()
	var deadline: int = t0 + APPLY_BUDGET_USEC
	while _ap_i < _ap_list.size():
		var sq: Dictionary = _ap_list[_ap_i]
		_ap_i += 1
		if later:
			var mem: Array = sq["members"]
			var dirty := false
			for m in mem:
				if not is_instance_valid(m) or (m as Unit).is_dead():
					dirty = true
					break
			if dirty:
				var alive: Array = []
				for m2 in mem:
					if is_instance_valid(m2) and not (m2 as Unit).is_dead():
						alive.append(m2)
				sq["members"] = alive
		_apply_one(sq)
		if Time.get_ticks_usec() >= deadline:
			break
	if _ap_i >= _ap_list.size():
		_ap_list = []
		_ap_i = 0
	else:
		apply_frames_split += 1
	if _OptEA.sys_meter: _OptEA.sys_add("ai_apply", Time.get_ticks_usec() - t0)
	if not later:
		var _td: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
		_drain_orders()
		if _OptEA.sys_meter: _OptEA.sys_add("ai_drain", Time.get_ticks_usec() - _td)

## План одного отряда на такт: стойка, точка, курс, цель — в очередь раздачи
func _apply_one(sq: Dictionary) -> void:
	var members: Array = sq["members"]
	# Перенесённый план (red_plan_carry): в рукопашной и у отходящего гасится
	# с прежним «приказ не отдан» — план выдаст первый такт после схватки
	var carry: Variant = sq.get("_carry")
	if carry != null:
		sq.erase("_carry")
		if members.is_empty() or String(sq["role"]) == ROLE_RETREAT or _in_melee(sq):
			(carry as Dictionary)["_dead"] = true
			sq["issued"] = false
			sq["_fresh_why"] = "план не роздан"
			carry = null
	if members.is_empty():
		return
	var role: String = String(sq["role"])
	# ── ОТСТУПАЮЩИЙ ОТРЯД НИКАКИХ ПРИКАЗОВ ОТ ИИ НЕ ПОЛУЧАЕТ ────────────
	# Его ведёт замок (Castle.request_garrison): бойцы уже в режиме отхода и
	# идут к воротам. Любой приказ отсюда снял бы этот режим — command_move
	# без keep_retreat гасит retreating (см. Unit) — и отряд посреди дороги
	# снова полез бы драться, ради чего его и уводили
	if role == ROLE_RETREAT:
		return
	# Стойка: гарнизон и заслон держат строй, патруль/поле/штурм — в атаке.
	# Заслону приказ «атаковать» НЕ выдаётся сознательно: прямой приказ
	# переводит бойца в стойку АТАКА (см. Unit.command_attack), и рубеж
	# расползся бы вслед за первым же забредшим разведчиком. Стойка ЗАЩИТА
	# сама бьёт всё, до чего дотягивается, оставаясь на месте
	var holds: bool = (role == ROLE_GUARD or role == ROLE_LINE)
	# ─── КОНТРАТАКА ──────────────────────────────────────────────────────
	# ИИ больше не изображает статую. Заслон и патруль ДЕРЖАТ рубеж, пока
	# вокруг тихо, но стоит противнику войти в зону — вся секция снимается
	# с поста и дерётся, а не ждёт, пока её обойдут и перебьют по одному.
	# Раньше «оборона» означала «никогда не атаковать», и отряды стояли
	# столбами, пока рядом шла резня.
	#
	# НА ПОСЛЕДНЕМ РУБЕЖЕ КОНТРАТАКУЮТ НЕ ВСЕ. Если бы вся армия срывалась
	# с мест при появлении противника, построение у замка (стена копейщиков,
	# лучники за ней, рыцари по флангам) рассыпалось бы в ту же секунду,
	# ради чего его и строили. Поэтому с поста снимаются ТОЛЬКО рыцари —
	# это и есть манёвр флангами; копейщики держат стену, лучники бьют
	# из-за неё, не сходя с места
	var _th: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	var threat: Node3D = null
	if _AICfg.AI_COUNTER_ATTACK and _may_counter_attack(sq):
		var anchor: Vector3 = _squad_centroid(members)
		threat = _nearest_player_target(anchor, tac.engage_radius(sq))
	if threat != null:
		holds = false
	# ── СБОР ПОСЛЕ БОЯ (RedTactics, ai_regroup) ──────────────────────────
	# Враг в зоне — сбор снят, отряд дерётся; тихо — стоит кирпичом на месте
	# сбора в Защите, какую бы цель ни назначил план этого такта
	var regroup: bool = false
	if threat != null:
		tac.break_regroup(sq)
	elif tac.regrouping(sq):
		regroup = true
		holds = true
	var uid: String = String(sq["type"])
	var stance: String = _UCfg.STANCE_DEFENSE if holds else _UCfg.STANCE_ATTACK
	# ── ФАЛАНГА НА МАРШЕ ────────────────────────────────────────────────
	# Копья опускает СТОЙКА ЗАЩИТА (Spearman._spear_leveled: holds =
	# _stance_holds_ground() or _charging()), а марширующий отряд получал
	# стойку АТАКА и шёл щетиной вверх — копья опускались только в момент
	# приказа атаки, то есть уже в контакте. Пока противника нет рядом,
	# копейщики держат ЗАЩИТУ и идут блоком с опущенными копьями; при
	# контакте стойка возвращается к АТАКЕ, и отряд бьёт как обычно.
	# «Контакт» ищется один раз на отряд, не на бойца
	var contact: bool = threat != null
	if _AICfg.AI_SPEAR_PHALANX_ON_MARCH and uid == "spearman" and not holds:
		if not contact:
			contact = _nearest_player_target(_squad_centroid(members),
				_AICfg.CONTACT_RADIUS) != null
		if not contact:
			stance = _UCfg.STANCE_DEFENSE
	# Обходящие мечники бегут, а на бегу фаланги и стойки нет вовсе —
	# им стойка АТАКА нужна, чтобы по прибытии сразу вступить в бой
	if role == ROLE_FLANK:
		stance = _UCfg.STANCE_ATTACK
	if _OptEA.sys_meter: _OptEA.sys_add("ai_threat", Time.get_ticks_usec() - _th)
	var center: Vector3 = sq["target"]
	# ── КУРС БЕРЁТСЯ ИЗ ПЛАНА, ЕСЛИ ОН ТАМ ЕСТЬ ─────────────────────────
	# Гарнизону, заслону и последнему рубежу курс задаёт планировщик и
	# держит неизменным (см. _set_role). Пересчитывать его здесь нельзя:
	# _order_course зовёт _enemy_front_normal, а тот обходит ВСЮ группу
	# бойцов игрока — на каждый отряд. Двадцать отрядов ИИ при двух тысячах
	# бойцов игрока это сорок тысяч проверок расстояния в один кадр, и
	# они же гуляющим углом переставляли весь неподвижный строй
	var course: Vector3 = sq.get("face", Vector3.ZERO)
	if regroup:
		center = sq["rg_post"]
		course = sq["rg_face"]
	var course_frozen: bool = course.length_squared() > 1e-6
	# ГЛУБИНА СТРОЯ (13.09.2026): на марше широко, у брода глубоко —
	# смена глубины сама переиздаёт приказ (ranks_for снимает issued)
	var ranks: int = red.ranks_for(sq, uid, members)
	var cols: int = _squad_cols(uid, members.size()) if ranks <= 0 \
		else maxi(1, int(ceil(float(members.size()) / float(ranks))))
	# Интервал рода (широкий фронт конницы/двуручников/катапульт, ТЗ 11.11.2026)
	var sp: float = _squad_spacing(uid)
	# ── ЦЕНТР СТРОЯ — НЕ БЛИЖЕ ПОЛУРАЗМЕРА К КРОМКЕ (ТЗ 25.09.2026) ─────
	# Точку роли планировщик уже провёл через land_target, но тот зажимает
	# ЦЕНТР, а слоты от центра расходятся на полширины и всю глубину:
	# у левой кромки линия заслона из 9+ отрядов и разброс без замка
	# (_command_scatter_at, третий ряд за краем) ложились каждым бойцом на
	# бортик в одну нитку, а _posts_intact мерил их против НЕзажатых слотов
	# и переиздавал приказ каждый такт. Отступ считается тем же cols, по
	# которому строятся слоты, — одно место на все роли
	var rows_est: int = maxi(1, int(ceil(float(members.size()) / float(cols))))
	center = GameManager.squad_inside(center,
		float(cols) * sp * 0.5, float(rows_est) * sp * 0.5)
	# ── И НЕ В ЛЕСУ ВСЕМ СТРОЕМ (ТЗ 03.11.2026, пятое письмо) ────────────
	# Шеренги, легшие в лесной язык у прохода к базе игрока, давали цикл
	# «вызволение → сдача → переиздание» (см. GameManager.squad_fit_open)
	var _tf: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	var crs_fit: Vector3 = course if course_frozen else _order_course(members, center)
	# Кэш на отряд (ТЗ 04.11.2026, FPS): вписывание — до 31 проверки
	# полосы строя, а центр стоящего отряда от такта к такту тот же —
	# 8-9 мс на кадр планировщика (зонд qa_campaign/Long, sys_meter)
	var fit_key: Vector4 = Vector4(snappedf(center.x, 0.5), snappedf(center.z, 0.5),
		snappedf(atan2(crs_fit.x, crs_fit.z), 0.1), float(cols * 1000 + rows_est))
	var fk_v: Variant = sq.get("_fit_key")
	if fk_v != null and (fk_v as Vector4) == fit_key:
		center = sq["_fit_out"]
	else:
		center = GameManager.squad_fit_open(center, crs_fit,
			float(cols) * sp * 0.5, float(rows_est) * sp)
		sq["_fit_key"] = fit_key
		sq["_fit_out"] = center
	if _OptEA.sys_meter: _OptEA.sys_add("ai_fit", Time.get_ticks_usec() - _tf)
	var recon_run: bool = role == ROLE_RAID and bool(sq.get("recon", false)) and not regroup
	if recon_run:
		threat = null            # разведчик не ввязывается в бой
		holds = false
	var need_issue: bool = not bool(sq["issued"])
	# ── СМЕНА РОЛИ НЕ ВЫДЁРГИВАЕТ ОТРЯД ИЗ РУКОПАШНОЙ ───────────────────
	# Жалоба владельца: «подбегают, бьют, отбегают назад и снова бегут».
	#
	# Ниже такая защита уже стоит (см. _in_melee у ветки «подтолкнуть
	# бездельников»), но она срабатывает ТОЛЬКО когда приказ этому отряду
	# уже был отдан. А ролей у обороны три, и такт размышления меняет их на
	# ходу: сцепившийся отряд получал новую роль, вместе с ней свежий
	# command_move — а тот у бойца с живой целью цель СНИМАЕТ. Отряд
	# разворачивался спиной прямо в контакте, доходил до нового места,
	# авто-агро вело его обратно, и цикл повторялся.
	#
	# Пока отряд в контакте, новый план ему не выдаётся вовсе: sq["issued"]
	# остаётся ложью, и приказ уйдёт первым же тактом после того, как
	# схватка кончится. ОТХОД — единственное исключение, и оно обязательно:
	# разбитый отряд обязан уметь выйти из боя в замок
	if need_issue and role != ROLE_RETREAT and _in_melee(sq):
		return
	# ── ЗАМОРОЖЕННАЯ ЦЕЛЬ (STAGNANT TARGET) ─────────────────────────────
	# Цель отряда не менялась, курс задан планом, противника в зоне нет —
	# значит и раскладка мест не изменилась ни на сантиметр. Переиздавать
	# приказ такому отряду не просто бесполезно, а ВРЕДНО: _issue_plan
	# выдаёт каждому бойцу set_stance и command_move, будит его, метит позу
	# грязной и переводит в MOVING на один шаг. Раз в две секунды, всем
	# гарнизоном сразу — это и есть «пульсирующая мышца».
	#
	# Проверяем СВОЙСТВО, а не время: стоит ли строй по своим местам. Если
	# стоит — не трогаем вовсе; развалили (расталкивание, толчок конницы,
	# проход своих) — переиздаём. Проверка это арифметика по уже собранным
	# числам, без единого обращения к дереву сцены
	# ── ОТРЯД СТОИТ У ТОЧКИ ПЛАНА — НЕ ТРОГАТЬ (ТЗ 02.11.2026) ──────────
	# «Перетасовка»: раскладка мест ИИ (i % cols) и разметка смыкания рядов
	# (squad_close_ranks) — РАЗНЫЕ. Смыкание переставляло бойцов на свои
	# места, ИИ видел «строй съехал» (_posts_intact / бездельники) и слал
	# command_move на свои, смыкание снова собирало по-своему — зонд
	# 30-й минуты: отряд 225 за 180 с получил 648 приказов ИИ и 423
	# смыкания. Свойство здесь одно: все стоят и середина отряда у точки
	# плана — значит, план исполнен, как бы ни легли шеренги
	# Держащим пост (holds) это не нужно: их строй судит _posts_intact по
	# стабильной раскладке (_slot_order) — и он же собирает разброс кирпичом
	# (qa_red_tactics B3: «середина у точки» пропускала рассыпанный отряд)
	var _tp: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	if not need_issue and threat == null and not holds \
			and not recon_run and _squad_settled(members, center, cols, holds, sp):
		if _OptEA.sys_meter: _OptEA.sys_add("ai_posts", Time.get_ticks_usec() - _tp)
		return
	if not need_issue and holds and threat == null and course_frozen:
		if _posts_intact(members, center, course, cols, sp):
			if _OptEA.sys_meter: _OptEA.sys_add("ai_posts", Time.get_ticks_usec() - _tp)
			return
	if _OptEA.sys_meter: _OptEA.sys_add("ai_posts", Time.get_ticks_usec() - _tp)
	if not need_issue:
		# Приказ уже отдан: подтолкнуть только тех, кто встал без дела.
		#
		# ── НО НЕ ПОСРЕДИ СХВАТКИ ────────────────────────────────────────
		# Это второй источник «разворота спиной», и он тоньше первого.
		# В свалке отряд, который многочисленнее своего противника, наполовину
		# состоит из бойцов БЕЗ ЦЕЛИ: до врага дотягивается только передняя
		# шеренга, остальные честно стоят в State.IDLE. Условие «бездельников
		# больше половины» на такой картине срабатывает всегда, и отряд
		# получал command_move поверх идущего боя — а command_move у бойца с
		# живой целью эту цель СНИМАЕТ (см. Unit._disengaging). То есть
		# подталкивание тыла разворачивало и передний ряд тоже.
		#
		# Пока отряд в контакте, никаких подталкиваний: тыл подтянется сам
		# смыканием рядов, а передний ряд не бросит начатое
		if _in_melee(sq):
			return
		var idle := 0
		for m in members:
			if (m as Unit).state == Unit.State.IDLE:
				idle += 1
		if idle * 2 < members.size():
			return
		# ── ПОДТАЛКИВАНИЕ С ОСТЫВАНИЕМ (ТЗ 04.11.2026, ручка ai_reissue_damp) ──
		# Зонд qa_order_spam, 12-15-я минута: 71 подталкивание штурма «в ту
		# же точку» за три минуты — по ~60 приказов каждое, 1445 в минуту.
		# Отряд, упёршийся в лес или в своих, до точки не доходит, половина
		# стоит — и каждый такт (2 с) весь отряд снова слали туда же.
		# Теперь: не чаще AI_NUDGE_MIN_SEC, остывание удваивается с каждым
		# подталкиванием в ту же точку без продвижения центра; после
		# AI_NUDGE_GIVEUP таких — отряд считается вставшим до смены плана
		# ── СТОЯЩИЙ РУБЕЖ НЕ ПОДТАЛКИВАЕТСЯ (ТЗ 21.11.2026, ручка red_line_calm) ──
		# Зонд save_1: «line подталкивание (точка та же)» 12-14 за окно — отряд
		# рубежа уже у своей точки, а дособирание кирпича у места шло снова и
		# снова (остывание 6 → 48 с). Рубежу у места хватает одного
		# дособирания на план; дальше строй держит смыкание рядов
		if _OptEA.red_line_calm and role == ROLE_LINE and threat == null \
				and int(sq.get("_nudge_near_n", 0)) >= 1 \
				and Vector2((sq.get("_nudge_pt", Vector3.INF) as Vector3).x - center.x,
					(sq.get("_nudge_pt", Vector3.INF) as Vector3).z - center.z).length() <= AI_NUDGE_SAME_M:
			var ccl: Vector3 = _squad_centroid(members)
			if Vector2(ccl.x - center.x, ccl.z - center.z).length() <= AI_NUDGE_NEAR_M:
				line_nudge_skips += 1
				return
		if _OptEA.ai_reissue_damp and not _nudge_ok(sq, members, center):
			reissue_damped += 1
			return
	# ── ТОТ ЖЕ ПЛАН — НЕ ПЕРЕИЗДАВАТЬ (ТЗ 13.11.2026, ручка ai_mission_sticky) ──
	# Зонд qa_red_scenarios/Probe: «новый план [сдвиг точки] (точка та же)» —
	# точка роли ушла дальше AI_REISSUE_EPS_M (центр волны, жертва), но
	# центр строя после squad_inside/вписывания в лес лёг туда же, куда и в
	# прошлый раз: весь отряд получал тот же command_move (штурм — 89, заслон —
	# 32 таких за 5 минут, по 30-60 приказов каждое). Смена роли, поворот
	# курса, угроза и подталкивание идут прежним путём
	var fw: String = String(sq.get("_fresh_why", ""))
	if _OptEA.ai_mission_sticky and need_issue and threat == null and fw == "сдвиг точки":
		var ic: Variant = sq.get("_iss_c")
		if ic != null and String(sq.get("_iss_role", "")) == role \
				and Vector2(center.x - (ic as Vector3).x, center.z - (ic as Vector3).z).length() < AI_SAME_PLAN_M:
			sq["issued"] = true
			sq["_fresh_why"] = ""
			same_plan_skips += 1
			return
	sq["_iss_c"] = center
	sq["_iss_role"] = role
	sq["issued"] = true
	sq["_plan_at"] = clock
	# ── РОВНЫЕ ШЕРЕНГИ: КОЛОНКИ ВЫВОДЯТСЯ ИЗ ЧИСЛА ШЕРЕНГ ───────────────
	# Здесь была жёсткая шестёрка колонок на всех. Отряд копейщиков в 20
	# человек ложился в неё как 6+6+6+2 — три полных ряда и огрызок, то есть
	# ни «ровных шеренг», ни предсказуемой глубины фаланги. Теперь у
	# копейщиков задано ЧИСЛО ШЕРЕНГ (PHALANX_RANKS), а колонки считаются от
	# него: 20 человек на 4 шеренги — ровно 5×4, при любых потерях ряды
	# остаются одинаковой длины. Остальным родам шестёрка и подходит.
	# Считает это _squad_cols — тот же метод, каким планировщик меряет
	# ширину отряда, чтобы развести соседей (см. _screen_step_for)
	if not course_frozen:
		course = _order_course(members, center)
	var flank_close: bool = bool(sq.get("flank_close", false))
	# ── ЦЕЛЬ ИЩЕТСЯ РАЗ НА ОТРЯД, А НЕ НА БОЙЦА ─────────────────────────
	# Здесь стояли три вызова _nearest_player_target/_ranged ВНУТРИ цикла по
	# бойцам. Это было плохо дважды.
	#
	# По ЦЕНЕ: каждый вызов обходил обе группы игрока целиком (см. шапку
	# _nearest_player_target), и весь такт размышления укладывался в один
	# кадр — отсюда «пульс раз в две секунды» и просадка до 6 FPS в момент
	# первой стычки, когда отрядов становится много.
	#
	# По СМЫСЛУ: своя цель каждому бойцу — это ровно тот механизм, который
	# уже однажды разваливал отряд игрока (см. в CLAUDE.md разбор
	# SelectionManager: «каждому выделенному своя ближайшая цель» и есть
	# главный источник расползания). Один приказ на отряд разворачивается по
	# составу противника сам — этим занимается GameManager.squad_pick_member
	# внутри command_attack, и делает он это равномерно, а не «кто ближе».
	var _tq: int = Time.get_ticks_usec() if _OptEA.sys_meter else 0
	var anchor: Vector3 = _squad_centroid(members)
	var squad_prey: Node3D = null
	if role == ROLE_FLANK and flank_close:
		squad_prey = _nearest_player_ranged(anchor, _AICfg.FLANK_TRIGGER_DIST * 1.5)
		if squad_prey == null:
			squad_prey = _nearest_player_target(anchor, _AICfg.CONTACT_RADIUS)
	elif threat != null:
		squad_prey = _nearest_player_target(anchor,
			_AICfg.DEFENSE_ENGAGE_RADIUS * 1.5)
		if squad_prey == null:
			squad_prey = threat
	elif role == ROLE_RAID:
		var rp: Variant = sq.get("raid_prey")
		if recon_run:
			squad_prey = null
		elif rp != null and is_instance_valid(rp):
			squad_prey = rp as Node3D
		else:
			squad_prey = _nearest_player_target(anchor, 24.0)
	elif role == ROLE_HUNT:
		var hp: Variant = sq.get("hunt_prey")
		if hp != null and is_instance_valid(hp) and not (hp as Unit).is_dead():
			squad_prey = hp as Node3D
	elif role == ROLE_MINE:
		squad_prey = _nearest_player_target(anchor, _AICfg.DEFENSE_ENGAGE_RADIUS)
	elif not holds and role != ROLE_KITE and role != ROLE_PATROL:
		squad_prey = _nearest_player_target(anchor, 24.0)
	# Цель от штаба красных (ArmyHQ) — поверх выбора «ближайший»
	if _OptEA.red_hq and role != ROLE_KITE:
		var hq_p: Node3D = _red_hq_prey(sq, anchor)
		if hq_p != null:
			squad_prey = hq_p
	# ── ПРИОРИТЕТ ЦЕЛЕЙ ПО РОДУ (ТЗ 20.11.2026, ручка red_target_prio) ──────
	if _OptEA.red_target_prio and squad_prey != null and squad_prey is Unit and role != ROLE_RAID and role != ROLE_HUNT and role != ROLE_FLANK and not recon_run:
		squad_prey = _prio_prey(uid, anchor, squad_prey)
	if _OptEA.sys_meter: _OptEA.sys_add("ai_prey", Time.get_ticks_usec() - _tq)
	if _OptEA.cmd_meter:
		_meter_plan(sq, role, center, need_issue, threat != null, squad_prey)
	sq["_fresh_why"] = ""
	if carry != null:
		(carry as Dictionary)["_dead"] = true
	# Решение принято — раздача уходит в очередь (см. _drain_orders)
	_order_queue.append({
		"sq": sq, "members": members, "role": role, "stance": stance,
		"center": center, "course": course, "cols": cols, "sp": sp,
		"prey": squad_prey, "threat": threat, "holds": holds,
		"flank_close": flank_close, "run": recon_run,
	})

## Разослать один готовый план бойцам. Возвращает, скольким выдано (бюджет
## считается в бойцах, а не в отрядах: отряды бывают и по одному человеку, и по
## полсотни)
## Зонд качания плана (cmd_meter): переизданий, возвратов A→B→A, причины
var plan_issues: int = 0
var line_kept: int = 0              # red_line_steady: мест рубежа, оставленных прежними
var _line_step_cur: float = 0.0     # red_line_steady: действующий шаг рубежа
var reissue_cd_skips: int = 0       # red_reissue_cooldown: погашено переизданий сдвигом
var nudge_fresh_skips: int = 0      # red_nudge_after_plan: погашено подталкиваний после свежего плана
var line_nudge_skips: int = 0       # red_line_calm: погашено подталкиваний стоящего рубежа
var line_centre_holds: int = 0      # red_line_calm: тактов, когда центр рубежа удержан
var _def_centre_cur: Vector3 = Vector3.INF
var _def_course_cur: Vector3 = Vector3.INF
var plans_carried: int = 0          # red_plan_carry: планов, перенесённых в новую очередь
var plan_flips: int = 0
var plan_why: Dictionary = {}

## Трасса планов для зондов (только запись, решений не меняет): Callable(sid,
## роль, причина, точка, новый ли план, есть ли угроза, цель, отряд)
var plan_trace: Callable = Callable()

func _meter_plan(sq: Dictionary, role: String, center: Vector3, fresh: bool, has_threat: bool = false, prey: Variant = null) -> void:
	plan_issues += 1
	if plan_trace.is_valid():
		plan_trace.call(_sid_of(sq), role, String(sq.get("_fresh_why", "")) if fresh else "подталкивание", center, fresh, has_threat, prey, sq)
	var h: Array = sq.get("_mh", [])
	var key: String = "%s %s" % [role, "новый план" if fresh else "подталкивание"]
	if fresh:
		var fwm: String = String(sq.get("_fresh_why", ""))
		key += " [%s]" % ("без метки" if fwm == "" else fwm)
	if h.size() >= 1:
		var last: Vector3 = (h[h.size() - 1] as Array)[0]
		var dl: float = Vector2(center.x - last.x, center.z - last.z).length()
		key += " (точка %s)" % ("та же" if dl < 3.0 else "сдвиг %d м" % int(dl / 10.0 * 10.0) if dl < 30.0 else "сдвиг 30+ м")
		key += " роль была %s" % String((h[h.size() - 1] as Array)[1])
		if h.size() >= 2:
			var prev: Vector3 = (h[h.size() - 2] as Array)[0]
			if dl > 10.0 and Vector2(center.x - prev.x, center.z - prev.z).length() < 5.0:
				plan_flips += 1
				key += " ВОЗВРАТ"
	if not fresh:
		var cc: Vector3 = _squad_centroid(sq["members"])
		var dc: float = Vector2(cc.x - center.x, cc.z - center.z).length()
		var nav_ok: bool = GameManager.is_passable(center.x, center.z)
		var idle := 0
		for m in sq["members"]:
			if is_instance_valid(m) and (m as Unit).state == Unit.State.IDLE:
				idle += 1
		var k2: String = "   толчок: середина от точки %s, точка %s, стоят %d/%d, ед. %s" % [
			"<5 м" if dc < 5.0 else ("<20 м" if dc < 20.0 else ("<50 м" if dc < 50.0 else "50+ м")),
			"проходима" if nav_ok else "НЕПРОХОДИМА", idle, (sq["members"] as Array).size(),
			str(int(sq.get("sid", -1)) if sq.has("sid") else _sid_of(sq))]
		plan_why[k2] = int(plan_why.get(k2, 0)) + 1
	plan_why[key] = int(plan_why.get(key, 0)) + 1
	h.append([center, role])
	if h.size() > 3:
		h.pop_front()
	sq["_mh"] = h

## Зонд перетасовки (cmd_meter): стоящие, получившие место в строю, и путь до него
var plan_idle_n: int = 0
var plan_idle_m: float = 0.0
var plan_idle_far: int = 0

## true — план выдан целиком; false — кончилось время кадра (deadline > 0),
## продолжение со следующего бойца (plan["_i"]) в следующем кадре
func _issue_plan(plan: Dictionary, deadline: int = 0) -> bool:
	if bool(plan.get("_dead", false)):
		return true
	var members: Array = plan["members"]
	var role: String = plan["role"]
	# Зонд BigStand: источник приказов — красный ИИ (метку снимает физтик)
	if _OptEA.cmd_meter: _OptEA.cmd_src = "red:" + String(plan["role"])
	var stance: String = plan["stance"]
	var center: Vector3 = plan["center"]
	var course: Vector3 = plan["course"]
	var cols: int = plan["cols"]
	var sp: float = float(plan.get("sp", SQUAD_SPACING))
	var prey = plan["prey"]
	var threat = plan["threat"]
	var holds: bool = plan["holds"]
	var flank_close: bool = plan["flank_close"]
	var run: bool = bool(plan.get("run", false))
	# Цель могли убить, пока план ждал своей очереди. Проверка БЕЗ «!= null»:
	# освобождённый объект в Variant равен null, и «prey != null and not
	# is_instance_valid(prey)» пропускал мёртвую цель в command_attack —
	# SCRIPT ERROR в редакторе, 0xc0000005 в .exe (qa_mega_battle, 03.11:
	# план, разрезанный бюджетом времени, ждёт кадр — и цель гибнет)
	if not is_instance_valid(prey):
		prey = null
	if not is_instance_valid(threat):
		threat = null
	# Места — по положению, а не по номеру в списке (ТЗ 02.11.2026, см. _slot_order).
	# Раскладка считается ОДИН раз на план: продолжение в следующем кадре
	# обязано раздавать по той же (номер места = номер в этом списке)
	var start: int = int(plan.get("_i", 0))
	# ── ПОДХОД СТРОЕМ (ТЗ 15.11.2026, ручка ai_form_approach) ──────────────
	# Решается ОДИН раз на план (продолжение в следующем кадре раздаёт по
	# тому же решению): далёкая цель — центр и курс плана заменяются точкой
	# перед целью, и отряд идёт туда разметкой, а не command_attack поштучно
	if not plan.has("_ap"):
		plan["_ap"] = _form_approach(plan["members"], role, run, prey, threat, flank_close) \
			if _OptEA.ai_form_approach else null
	var ap: Variant = plan["_ap"]
	var approach: bool = ap != null
	if approach:
		center = (ap as Array)[0]
		course = (ap as Array)[1]
	if plan.has("_m"):
		members = plan["_m"]
	else:
		members = _slot_order(members, center, course, cols)
		plan["_m"] = members
	for i in range(start, members.size()):
		if deadline > 0 and i > start and (i - start) % 4 == 0 \
				and Time.get_ticks_usec() >= deadline:
			plan["_i"] = i
			return false
		# ПРОВЕРКА ДО ПРИВЕДЕНИЯ ТИПА, А НЕ ПОСЛЕ. `x as Unit` на освобождённом
		# объекте не возвращает null — он БРОСАЕТ «Trying to cast a freed
		# object», то есть страховка ниже физически не могла сработать. Здесь
		# это не теория: план ждёт своей очереди несколько кадров (см.
		# _drain_orders), и бойца за это время вполне могут добить — рядом
		# стоящая проверка prey/threat поставлена ровно по этой причине
		if not is_instance_valid(members[i]):
			continue
		var u := members[i] as Unit
		if u == null or u.is_dead():
			continue
		if u.stance != stance:
			u.set_stance(stance)
		var col: int = i % cols
		var row: int = i / cols
		if _OptEA.cmd_meter and u.state == Unit.State.IDLE and holds and threat == null:
			var sl: Vector3 = _slot_at(center, course,
				(float(col) - float(cols - 1) * 0.5) * sp, float(row) * sp)
			var dd: float = Vector2(sl.x - u.global_position.x, sl.z - u.global_position.z).length()
			plan_idle_n += 1
			plan_idle_m += dd
			if dd > 2.0:
				plan_idle_far += 1
		# ── МЕСТО В СТРОЮ ПОВОРАЧИВАЕТСЯ ВМЕСТЕ СО СТРОЕМ ───────────────────
		# Здесь смещения складывались прямо по мировым осям: off_x по X, off_z
		# по Z. То есть отряд ВСЕГДА строился решёткой «по горизонтали и
		# вертикали карты», как бы он ни шёл и куда бы ни смотрел. Курс при
		# этом честно вычислялся и честно передавался бойцам — но на РАЗМЕТКУ
		# не влиял, и диагональный подход давал столкновение углом.
		#
		# Теперь смещения раскладываются по осям самого строя: поперёк — вдоль
		# шеренги (right), вглубь — НАЗАД от неё (-course), чтобы нулевая
		# шеренга оставалась передней
		var off_x: float = (float(col) - float(cols - 1) * 0.5) * sp
		var off_z: float = float(row) * sp
		u.formation_row = row
		if approach:
			# Подход строем к далёкой цели: место в кирпиче у точки перед ней
			_hold_at(u, _slot_at(center, course, off_x, off_z), course)
		elif role == ROLE_FLANK:
			# ОБХОД. Пока далеко — БЕГОМ мимо чужого строя: бегущий отряд не
			# перехватывается вражеской линией и не втягивается в авто-бой
			# (см. Unit.sprinting), то есть действительно обходит, а не
			# застревает в первой стычке. Флаг спадает сам по прибытии
			if flank_close:
				u.command_attack(prey, true, true)
			else:
				u.command_move(_slot_at(center, course, off_x, off_z), false,
					course, false, false, true)
		elif role == ROLE_KITE:
			# ОТХОД ЗА СПИНУ СВОИХ. Не режим отхода (retreating): лучники
			# обязаны продолжать стрелять, а тот режим глушит авто-агро
			u.command_move(_slot_at(center, course, off_x, off_z), false, course)
		elif run:
			# РАЗВЕДКА: бегом к точке — бегущий не перехватывается и не
			# втягивается в авто-бой (Unit.sprinting)
			u.command_move(_slot_at(center, course, off_x, off_z), false,
				course, false, false, true)
		elif threat != null:
			# ПРОТИВНИК В ЗОНЕ — ДЕРЁМСЯ ВСЕЙ СЕКЦИЕЙ, ОДНОЙ ЦЕЛЬЮ НА ОТРЯД
			var tg: Node3D = prey if prey != null else threat
			if _OptEA.red_spread_targets:
				tg = _spread_pick(plan, tg, _slot_at(center, course, off_x, off_z))
			if not _busy_with(u, tg):
				u.command_attack(tg, true, true)
		elif holds:
			# Вокруг тихо: гарнизон и заслон встают на пост и держат его
			_hold_at(u, _slot_at(center, course, off_x, off_z), course)
		elif role == ROLE_PATROL:
			# Патруль обходит свою дугу; в бой втягивается авто-агро
			u.command_move(_slot_at(center, course, off_x, off_z), true, course)
		elif prey != null:
			var pg: Node3D = prey
			if _OptEA.red_spread_targets:
				pg = _spread_pick(plan, prey, _slot_at(center, course, off_x, off_z))
			if not _busy_with(u, pg):
				u.command_attack(pg, true, true)
		else:
			_hold_at(u, _slot_at(center, course, off_x, off_z), course)
	plan["_i"] = members.size()
	# ── РАЗМЕТКА ОТРЯДА = МЕСТА ПЛАНА ИИ (ТЗ 13.11.2026, аудит, ai_write_slots) ─
	# ИИ ставил бойцов на СВОИ места, а смыкание рядов GameManager
	# (_sweep_reform → squad_close_ranks) судило строй по СВОЕЙ разметке,
	# достроенной «где стоят»: смыкание переставляло бойцов, _posts_intact
	# видело «съехал» и переиздавало план, и так по кругу (разд. 10 ТЗ 13.11,
	# «второстепенный источник»). Теперь места плана пишутся в разметку
	# реестра — у обоих одна правда. Только для постов и марша без цели
	# (атака/обход/кайт/разведка строят не по разметке) и отряда-одного-знамени
	if approach or (_OptEA.ai_write_slots and threat == null and not run and role != ROLE_FLANK \
			and role != ROLE_KITE and (holds or prey == null)):
		_write_plan_slots(members, center, course, cols, sp)
	if approach:
		form_approaches += 1
	return true

## ── ПОДХОД СТРОЕМ К ДАЛЁКОЙ ЦЕЛИ (ТЗ 15.11.2026, скриншот 00:21) ───────────
## Разбор: план с целью (prey/threat) раздавал command_attack КАЖДОМУ бойцу с
## любой дистанции — у штаба красных (_red_hq_prey) это цель в радиусе
## RHQ_SCAN_R 70 м, у обороны — 45 м. Атакующий идёт к СВОЕЙ модели (после
## red_spread_targets — к разным), своим маршрутом _atk_route и своим темпом
## (рывок «вольно» на 13 м, обход своих), разметки у такого хода нет —
## отряд превращается в бредущую толпу (squad_split «MOVING / MOVING, бой
## false» — 80 из 101 разрыва вне боя в партии 14-15.11, 32 из них — красные
## копейщики). Теперь цель дальше AI_FORM_APPROACH_M — отряд идёт строем к
## точке AI_FORM_STANDOFF_M перед целью лицом к ней; встав, он попадает под
## подталкивание бездельников, и следующий план (цель уже близко) раздаёт атаку
## с места — «дошёл, выровнялся, ударил». Не для обхода (бег мимо строя),
## отхода за своих, разведки и постройки-цели; не для отряда, где кто-то уже
## бьёт на длине оружия (сорвать рубку ради строя нельзя)
const AI_FORM_APPROACH_M := 22.0
const AI_FORM_STANDOFF_M := 9.0
var form_approaches: int = 0         # стендам и зондам

## [центр, курс] подхода или null — атаковать как прежде
func _form_approach(members: Array, role: String, run: bool, prey, threat, flank_close: bool) -> Variant:
	if run or role == ROLE_FLANK or role == ROLE_KITE or role == ROLE_RETREAT or flank_close:
		return null
	var tg = prey if prey != null else threat
	if tg == null or not is_instance_valid(tg) or not (tg is Unit):
		return null
	var live := 0
	for m in members:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		live += 1
		if u.state == Unit.State.ATTACKING and u.attack_target != null and not u._target_out_of_reach():
			return null      # кто-то уже рубится — отряд в деле
	if live < 3:
		return null
	var c: Vector3 = _squad_centroid(members)
	var tp: Vector3 = (tg as Node3D).global_position
	var d := Vector2(tp.x - c.x, tp.z - c.z)
	if d.length() <= AI_FORM_APPROACH_M:
		return null
	var dir := Vector3(d.x, 0.0, d.y).normalized()
	var at: Vector3 = tp - dir * AI_FORM_STANDOFF_M
	at.y = GameManager.get_terrain_height(at.x, at.z)
	return [at, dir]

## Места плана → разметка отряда реестра (squad_set_formation), если вся группа
## ИИ — один отряд реестра; порядок мест — тот же, что у раздачи
func _write_plan_slots(members: Array, center: Vector3, course: Vector3, cols: int, sp: float) -> void:
	var sid: int = 0
	var slots: Array = []
	for i in range(members.size()):
		if not is_instance_valid(members[i]):
			continue
		var u := members[i] as Unit
		if u == null or u.is_dead():
			continue
		if sid == 0:
			sid = u.squad_id
		elif u.squad_id != sid:
			return
		var col: int = i % cols
		var row: int = i / cols
		slots.append(_slot_at(center, course, (float(col) - float(cols - 1) * 0.5) * sp, float(row) * sp))
	if sid <= 0 or slots.is_empty():
		return
	GameManager.squad_set_formation(sid, slots, course, false)
	plan_slots_written += 1

var plan_slots_written: int = 0

## ── ПРИКАЗ «СТОЙ, ГДЕ СТОИШЬ» НЕ ОТДАЁТСЯ ПОВТОРНО ─────────────────────────
## Такт размышления идёт раз в THINK_INTERVAL (2 с), и гарнизон получал
## command_move на СВОЙ ЖЕ пост каждые две секунды. Приказ будит бойца, метит
## позу грязной и переводит его в MOVING на один шаг — со стороны это ровно
## тот «нервный тик», на который пожаловался владелец: стоящая вражеская армия
## дёргается вся разом раз в пару секунд.
##
## Пропускаем приказ ТОЛЬКО стоящему и ТОЛЬКО уже пришедшему: идущий, отставший
## или сбитый с места получает его как прежде, иначе отряд перестал бы
## возвращаться на пост после стычки
const HOLD_EPS := 0.35
## Допуск «стоит на месте» шире допуска прибытия Unit.ARRIVE_RADIUS 0.48
## (ТЗ 13.11.2026): прибывший и притёртый соседями боец приказа не получает
const HOLD_EPS_SLEEP := 0.7

## ── СТОИТ ЛИ ОТРЯД ПО СВОИМ МЕСТАМ ────────────────────────────────────────
## Ответ на единственный вопрос заморозки: изменилось ли хоть что-нибудь с
## прошлого такта. Раскладка мест здесь та же, что и в _issue_plan, и считается
## тем же кодом — иначе проверка судила бы об одном строе, а приказ выдавал бы
## другой.
##
## Порог заметно шире допуска прибытия: боец, притёртый расталкиванием на
## полметра, стоит в строю, а не выпал из него. Спорить с расталкиванием
## приказами нельзя — оно всё равно победит, а отряд будет топтаться вечно.
const POST_DRIFT := 1.6
## Какой доле отряда надо съехать, чтобы строй считался развалившимся.
## Один оттеснённый боец — теснота, а не дыра в шеренге
const POST_DRIFT_FRACTION := 0.2

func _posts_intact(members: Array, center: Vector3, course: Vector3,
		cols: int, sp: float = SQUAD_SPACING) -> bool:
	var right := Vector3(-course.z, 0.0, course.x)
	var live := 0
	var drift := 0
	var lim: float = POST_DRIFT * POST_DRIFT
	members = _slot_order(members, center, course, cols)
	for i in range(members.size()):
		if not is_instance_valid(members[i]):
			continue
		var u := members[i] as Unit
		if u == null or u.is_dead():
			continue
		# Идущий отряд не «стоит по местам» — он ещё в пути, и переиздавать ему
		# приказ незачем: он и так исполняет прошлый
		if u.state != Unit.State.IDLE:
			return true
		live += 1
		var col: int = i % cols
		var row: int = i / cols
		var off_x: float = (float(col) - float(cols - 1) * 0.5) * sp
		var off_z: float = float(row) * sp
		var slot: Vector3 = center + right * off_x - course * off_z
		var dx: float = u.global_position.x - slot.x
		var dz: float = u.global_position.z - slot.z
		if dx * dx + dz * dz > lim:
			# Съехал по сырой разметке — сверка по той же проекции из леса,
			# что у раздачи (_slot_at); проба только у «съехавших»
			slot = GameManager.slot_open(slot)
			dx = u.global_position.x - slot.x
			dz = u.global_position.z - slot.z
		if dx * dx + dz * dz > lim:
			drift += 1
	if live == 0:
		return true
	return float(drift) < float(live) * POST_DRIFT_FRACTION

## Запас к полуширине строя: середина отряда ближе — отряд «у точки»
const SETTLE_PAD := 3.0

## Стоит ли отряд у точки плана: никто не идёт и не дерётся, медиана — в
## полуширине строя + SETTLE_PAD от центра. Не стоящий в обороне отряд ещё и
## не видит врага в 24 м (иначе переиздание отдало бы ему цель)
func _squad_settled(members: Array, center: Vector3, cols: int, holds: bool,
		sp: float = SQUAD_SPACING) -> bool:
	var live: Array = []
	for m in members:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		if u.state != Unit.State.IDLE:
			return false
		live.append(u)
	if live.is_empty():
		return true
	var c: Vector3 = GameManager._centroid_of(live)
	var r: float = float(cols) * sp * 0.5 + SETTLE_PAD
	if (c.x - center.x) * (c.x - center.x) + (c.z - center.z) * (c.z - center.z) > r * r:
		return false
	if not holds and _nearest_player_target(c, 24.0) != null:
		return false
	return true

## ── МЕСТО В СТРОЮ — ПО ПОЛОЖЕНИЮ, А НЕ ПО НОМЕРУ (ТЗ 02.11.2026) ────────────
## «Перетасовка»: место бойцу давал его номер в списке (i % cols, i / cols), а
## список меняется — павшие выбывают, новобранцы и огрызки вливаются. Любая
## смена сдвигала номера всех, кто дальше по списку, и на следующем переприказе
## весь блок бежал меняться местами: со стороны — «выстроились и забегали
## туда-сюда». Теперь живые раскладываются по шеренгам по глубине (ближе к
## фронту — ряд раньше), внутри шеренги — слева направо: каждый идёт на место
## рядом с тем, где стоит. Возвращает живых в порядке мест
func _slot_order(members: Array, center: Vector3, course: Vector3, cols: int) -> Array:
	var keyed: Array = []
	var flat: bool = course.length_squared() < 0.0001
	var right := Vector3(-course.z, 0.0, course.x)
	for m in members:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		var d: Vector3 = u.global_position - center
		var lat: float = d.x if flat else d.x * right.x + d.z * right.z
		var dep: float = d.z if flat else -(d.x * course.x + d.z * course.z)
		keyed.append([dep, lat, u])
	keyed.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	var c: int = maxi(cols, 1)
	var k := 0
	while k < keyed.size():
		var row: Array = keyed.slice(k, mini(k + c, keyed.size()))
		row.sort_custom(func(a, b): return float(a[1]) < float(b[1]))
		for e in row:
			out.append(e[2])
		k += c
	return out

func _hold_at(u: Unit, slot: Vector3, course: Vector3) -> void:
	if u.state == Unit.State.IDLE:
		var dx: float = u.global_position.x - slot.x
		var dz: float = u.global_position.z - slot.z
		var he: float = HOLD_EPS_SLEEP if _OptEA.ai_settle_sleep else HOLD_EPS
		if dx * dx + dz * dz <= he * he:
			return
	# Уже идёт ровно туда — повтор приказа только будит и перестраивает дорогу
	if _OptEA.ai_reissue_damp and u.state == Unit.State.MOVING and u._march_pending:
		var mx: float = u._march_target.x - slot.x
		var mz: float = u._march_target.z - slot.z
		if mx * mx + mz * mz <= HOLD_MOVING_EPS * HOLD_MOVING_EPS:
			order_skips += 1
			return
	u.command_move(slot, false, course)

## Идущему к месту новое место ближе стольких метров не выдаётся (ai_reissue_damp)
const HOLD_MOVING_EPS := 1.5

## Боец уже бьёт ТОТ ЖЕ отряд (или ту же постройку) — приказ атаки не повторять:
## он снял бы выбранную жертву и перевёл бойца на «наименее обстрелянного»
## ── ЦЕЛЬ ПО МЕСТУ В СТРОЮ, А НЕ ОДНА НА ОТРЯД (ТЗ 14.11.2026, п. 5) ───────
## План раздавал command_attack(prey) ВСЕМУ отряду с одной и той же моделью:
## бойцы шли в одну точку (строй схлопывался в ком), рывок «вольно» растягивал
## их по скорости, а с гибелью общей цели каждый брал своего авто-агро — отряд
## расходился одиночками. Теперь цель — боец ТОГО ЖЕ чужого отряда, ближайший
## к месту бойца в разметке плана, со штрафом за уже назначенных (как
## squad_attack_squad у игрока): левый фланг — на левый фланг. Чужой отряд
## собирается один раз на план (_foes)
func _spread_pick(plan: Dictionary, tg: Node3D, slot: Vector3) -> Node3D:
	if tg == null or not is_instance_valid(tg) or not (tg is Unit):
		return tg
	var fsid: int = (tg as Unit).squad_id
	if fsid <= 0:
		return tg
	if int(plan.get("_foes_sid", -1)) != fsid:
		var arr: Array = []
		var raw: Variant = GameManager.squads.get(fsid)
		if raw != null:
			for f in ((raw as Dictionary)["members"] as Array):
				if f != null and is_instance_valid(f) and not (f as Unit).is_dead() and not (f as Unit).garrisoned:
					arr.append(f)
		plan["_foes"] = arr
		plan["_foes_sid"] = fsid
		plan["_fcnt"] = {}
	var fa: Array = plan["_foes"]
	if fa.is_empty():
		return tg
	var cnt: Dictionary = plan["_fcnt"]
	var best: Unit = null
	var bs := INF
	for f2 in fa:
		if not is_instance_valid(f2):
			continue
		var fu: Unit = f2
		if fu.is_dead():
			continue
		var p: Vector3 = fu.global_position
		var sc: float = Vector2(p.x - slot.x, p.z - slot.z).length() + float(int(cnt.get(fu.get_instance_id(), 0))) * RED_SPREAD_CROWD_M
		if sc < bs:
			bs = sc
			best = fu
	if best == null:
		return tg
	var id: int = best.get_instance_id()
	cnt[id] = int(cnt.get(id, 0)) + 1
	return best

## Штраф за каждого уже назначенного на того же чужого бойца, м
const RED_SPREAD_CROWD_M := 1.5

func _busy_with(u: Unit, t: Node3D) -> bool:
	if not _OptEA.ai_reissue_damp or t == null or not is_instance_valid(t):
		return false
	var cur = u.attack_target
	if cur == null or not is_instance_valid(cur):
		return false
	if cur == t:
		order_skips += 1
		return true
	if cur is Unit and t is Unit and (cur as Unit).squad_id > 0 \
			and (cur as Unit).squad_id == (t as Unit).squad_id and not (cur as Unit).is_dead():
		order_skips += 1
		return true
	return false

## Центр масс всей полевой волны — от него считается курс боевого порядка
func _field_centroid(field: Array) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for s in field:
		for m in (s as Dictionary)["members"]:
			if not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead():
				continue
			c += u.global_position
			n += 1
	return c / float(n) if n > 0 else Vector3.ZERO

## Середина секции — от неё и считается «есть ли враг в зоне»
## ЦЕНТР ОТРЯДА — МЕДИАНА (тот же разбор, что в GameManager._centroid_of):
## у растянутого или расколотого надвое отряда среднее садится в пустое поле
## между группами, и туда же уезжает вся тактика ИИ — отход, кайт, обход
func _squad_centroid(members: Array) -> Vector3:
	var live: Array = []
	for m in members:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		live.append(u)
	if live.is_empty():
		return Vector3.ZERO
	return GameManager._centroid_of(live)

## ── МЕСТО В СТРОЮ, ПОВЁРНУТОМ ПО КУРСУ ─────────────────────────────────────
## off_x — поперёк шеренги, off_z — вглубь строя (номер шеренги). Раскладывает
## их по осям САМОГО СТРОЯ, а не по осям карты: right = перпендикуляр к курсу,
## глубина отсчитывается НАЗАД от фронта, чтобы нулевая шеренга оставалась
## передней. Пустой курс (отряд уже стоит в точке приказа) возвращает прежнюю
## раскладку по мировым осям — иначе строй схлопнулся бы в точку
func _slot_at(center: Vector3, course: Vector3, off_x: float, off_z: float) -> Vector3:
	var p: Vector3
	if course.length_squared() < 0.0001:
		p = center + Vector3(off_x, 0.0, off_z)
	else:
		var right := Vector3(-course.z, 0.0, course.x)
		p = center + right * off_x - course * off_z
	# Место в лесу — на ближайшую сушу (ТЗ 03.11.2026): одна функция и для
	# раздачи, и для проверки «строй цел» — иначе они судили бы о разном
	p = GameManager.slot_open(p)
	return p

func _order_course(members: Array, center: Vector3) -> Vector3:
	var centroid := Vector3.ZERO
	for m in members:
		centroid += (m as Node3D).global_position
	centroid /= float(members.size())
	# ── СТРОЙ ВСТАЁТ ПАРАЛЛЕЛЬНО ФРОНТУ ПРОТИВНИКА ──────────────────────────
	# Направление марша — не то же самое, что нужное направление СТРОЯ. Линия
	# игрока стоит под своим углом, и отряд, подходящий к ней по диагонали,
	# упирался в неё углом: первыми в бой входили два-три бойца с края, а
	# остальные толпились сзади. Отсюда и «неаккуратные столкновения углом».
	#
	# Если фронт противника читается (см. _enemy_front_normal), курс берём по
	# его нормали: шеренга ложится ВДОЛЬ чужой шеренги. Не читается — остаётся
	# прежнее поведение, направление марша
	var front := _enemy_front_normal(center, centroid)
	if front != Vector3.ZERO:
		return front
	var course := center - centroid
	course.y = 0.0
	if course.length() < 0.01:
		return Vector3.ZERO
	return course.normalized()

## ── КУДА СМОТРИТ ФРОНТ ПРОТИВНИКА ──────────────────────────────────────────
## Возвращает единичную НОРМАЛЬ к линии противника (то есть направление, в
## котором обязан смотреть наш строй), или Vector3.ZERO, если противника рядом
## слишком мало и линии не видно.
##
## Как считается. Берём людей игрока в радиусе FRONT_SCAN_R вокруг точки
## приказа и находим главную ось их облака — направление наибольшего разброса.
## Для шеренги это и есть линия фронта, под каким бы углом она ни стояла.
## Математика простая: два элемента ковариации по XZ и угол главной оси через
## atan2(2*Sxz, Sxx-Szz)/2 — ни матриц, ни итераций.
##
## Нормаль ориентируется НА противника: из двух перпендикуляров берём тот, что
## смотрит от нашего центра к центру их облака.
##
## Цена: один обход группы игрока на отряд в такт размышления (раз в две
## секунды), с ранним отсевом по квадрату расстояния. Это тот же порядок, что у
## соседнего _nearest_player_target, и на такте ИИ он уже оплачен
func _enemy_front_normal(center: Vector3, from: Vector3) -> Vector3:
	var sx := 0.0
	var sz := 0.0
	var n := 0
	var pts: Array = []
	var r2: float = FRONT_SCAN_R * FRONT_SCAN_R
	if _OptEA.ai_pu_snapshot:
		# Снимок армии игрока на кадр (см. _pu_snap): тот же порядок и тот же отбор
		_pu_snap()
		for i in _pu_near(center.x, center.z, FRONT_SCAN_R):
			var qx: float = _pu_x[i]
			var qz: float = _pu_z[i]
			var ddx: float = qx - center.x
			var ddz: float = qz - center.z
			if ddx * ddx + ddz * ddz > r2:
				continue
			pts.append(Vector2(qx, qz))
			sx += qx
			sz += qz
			n += 1
			if n >= FRONT_SCAN_MAX:
				break
	else:
		for u in main.get_tree().get_nodes_in_group(_foe_ug):
			if u == null or not is_instance_valid(u):
				continue
			var pu := u as Unit
			if pu == null or pu.is_dead():
				continue
			var p: Vector3 = pu.global_position
			var dx: float = p.x - center.x
			var dz: float = p.z - center.z
			if dx * dx + dz * dz > r2:
				continue
			pts.append(Vector2(p.x, p.z))
			sx += p.x
			sz += p.z
			n += 1
			if n >= FRONT_SCAN_MAX:
				break
	# Меньше трёх точек — это не линия, а случайные одиночки: угол по ним был
	# бы шумом, и строй разворачивало бы от каждого забредшего рабочего
	if n < 3:
		return Vector3.ZERO
	var mx: float = sx / float(n)
	var mz: float = sz / float(n)
	var cxx := 0.0
	var czz := 0.0
	var cxz := 0.0
	for q in pts:
		var v: Vector2 = q
		var ax: float = v.x - mx
		var az: float = v.y - mz
		cxx += ax * ax
		czz += az * az
		cxz += ax * az
	# Облако круглое (толпа, а не шеренга) — направления у него нет
	if absf(cxx - czz) < 0.01 and absf(cxz) < 0.01:
		return Vector3.ZERO
	var ang: float = 0.5 * atan2(2.0 * cxz, cxx - czz)
	# Главная ось — вдоль линии; нормаль к ней повёрнута на 90°
	var nrm := Vector3(-sin(ang), 0.0, cos(ang))
	# Ориентируем НА противника: иначе строй встал бы к нему спиной
	var to_them := Vector3(mx - from.x, 0.0, mz - from.z)
	if to_them.length() < 0.01:
		return Vector3.ZERO
	if nrm.dot(to_them.normalized()) < 0.0:
		nrm = -nrm
	return nrm.normalized()

# ─────────────────────────────────────────────────────────────────────────────
# ЦЕЛИ И ЗАМЕРЫ ОБСТАНОВКИ
# ─────────────────────────────────────────────────────────────────────────────
func _find_castle() -> Castle:
	if not _OptEA.ai_multi_castle:
		for b in main.get_tree().get_nodes_in_group(my_bg):
			if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold():
				return b as Castle
		return null
	# ── ГЛАВНАЯ — ПРЕЖНЯЯ, ПОКА ЖИВА (ТЗ 05.11.2026, п. 7) ──────────────────
	# Крепостей у красного может быть две-три; «первая в группе» прыгала бы
	# между ними. Пала главная — главной становится ближайшая живая к месту
	# базы, и якорь охраны переезжает к ней (HomeGuard.rebase); «новую главную»
	# _no_castle при живой второй не закладывает — сюда он просто не дойдёт.
	# Правило 5: ссылка сырая (Variant), проверка — до приведения
	var raw: Variant = _main_castle_ref
	if raw != null and is_instance_valid(raw) and not (raw as Castle).is_dead():
		return raw as Castle
	var anchor: Vector3 = _home_pos if _home_pos != Vector3.ZERO else my_anchor()
	var best: Castle = null
	var bd := INF
	for b in main.get_tree().get_nodes_in_group(my_bg):
		if not is_instance_valid(b) or not (b is Castle):
			continue
		var c := b as Castle
		if not c.is_stronghold() or c.is_dead():
			continue
		var d: float = c.global_position.distance_squared_to(anchor)
		if d < bd:
			bd = d
			best = c
	if best == null:
		return null
	var moved: bool = _main_castle_had
	_main_castle_had = true
	_main_castle_ref = best
	if moved:
		main_castle_moves += 1
		last_action += "|главная крепость — ближайшая живая"
		var g: Variant = main.get("enemy_guard") if is_red() else null
		if g != null and is_instance_valid(g) and (g as Object).has_method("rebase"):
			g.rebase(best)
	return best

## Главная крепость (сырая ссылка, см. _find_castle) и сколько раз она сменилась
var _main_castle_ref: Variant = null
var _main_castle_had: bool = false
var main_castle_moves: int = 0

## Точка сбора «в поле». Берётся у Main методом, а не через константу класса:
## EnemyAI подключается в Main через preload, и обратная ссылка на класс Main
## замкнула бы зависимость файлов друг на друга
func _rally_point() -> Vector3:
	if _AICfg.USE_LAKE_AS_RALLY and main.has_method("ai_rally_point"):
		var p: Vector3 = main.ai_rally_point()
		return p
	return _AICfg.RALLY_POINT_OVERRIDE

func _player_base_pos() -> Vector3:
	# Крепость, а не башня: та тоже Castle ради гарнизона, но базы не задаёт
	for b in main.get_tree().get_nodes_in_group(_foe_bg):
		if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold():
			return (b as Node3D).global_position
	for b in main.get_tree().get_nodes_in_group(_foe_bg):
		if is_instance_valid(b):
			return (b as Node3D).global_position
	for u in main.get_tree().get_nodes_in_group(_foe_ug):
		if is_instance_valid(u):
			return (u as Node3D).global_position
	return Vector3.ZERO

func _own_near(pos: Vector3) -> int:
	var r: float = _AICfg.LAKE_CONTEST_RADIUS
	var n := 0
	for s in squads:
		for m in (s as Dictionary)["members"]:
			if is_instance_valid(m) and (m as Node3D).global_position.distance_to(pos) <= r:
				n += 1
	return n

func _player_combat_near(pos: Vector3) -> int:
	var r: float = _AICfg.LAKE_CONTEST_RADIUS
	var n := 0
	if _OptEA.ai_pu_snapshot:
		_pu_snap()
		for i in _pu_near(pos.x, pos.z, r):
			if (_pu_flags[i] & PU_WORKER) == 0 and Vector3(_pu_x[i], _pu_y[i], _pu_z[i]).distance_to(pos) <= r:
				n += 1
		return n
	for u in main.get_tree().get_nodes_in_group(_foe_ug):
		if not is_instance_valid(u) or u is Worker:
			continue
		if (u as Unit).is_dead():
			continue
		if (u as Node3D).global_position.distance_to(pos) <= r:
			n += 1
	return n

# ─────────────────────────────────────────────────────────────────────────────
# ПОИСК ЦЕЛИ: СЕТКА ДЛЯ БОЙЦОВ, СНИМОК ЗА ТАКТ ДЛЯ ЗДАНИЙ
#
# Здесь стоял двойной обход групп `player_units` + `player_buildings`. Обе беды
# этого обхода видны только на большой армии:
#   • get_nodes_in_group КОПИРУЕТ внутренний массив на каждое обращение — при
#     1900 бойцах игрока это 1900 ссылок в новый Array;
#   • расстояние мерилось до КАЖДОГО, включая тех, кто на другом конце карты,
#     хотя радиус запроса — 24-40 м.
# А звали это из ПОШТУЧНОГО цикла по бойцам ИИ (см. _apply_orders), то есть один
# такт размышления при 600 бойцах ИИ стоил ~1.1 млн проверок расстояния и 1200
# копий массива — и всё это в ОДНОМ кадре. Это и был «пульс раз в две секунды».
#
# Бойцы теперь берутся из плоской сетки армии (ArmySoA.nearest_of_side): она уже
# собрана в этом кадре, и обходятся только непустые ячейки нужного радиуса.
# Здания в сетке не лежат — их мало, и их список снимается РАЗ ЗА ТАКТ
# (_refresh_target_cache), а не на каждый запрос.
# ─────────────────────────────────────────────────────────────────────────────

## ── СНИМОК АРМИИ ИГРОКА НА КАДР (ТЗ 19.11.2026, ручка ai_pu_snapshot) ──────
## Планировщик на КАЖДЫЙ свой отряд заново брал get_nodes_in_group("player_units")
## (копия массива на 3-5 тыс. ссылок) и мерил расстояние до каждого: фронт
## противника (_enemy_front_normal — дважды на отряд), ближайший стрелок/
## рукопашник, «есть ли чужой у рубежа», счёт у озера. Сторож тяжёлых кадров:
## такт красного 30-75 мс ОДНИМ кадром раз в 2 с при 28 отрядах. Теперь группа
## обходится раз за кадр: живые бойцы игрока в порядке группы, координаты
## колонками, клетки PU_CELL м. Запрос берёт клетки своего радиуса и идёт по
## номерам ПО ВОЗРАСТАНИЮ — порядок и отбор те же, что у прежнего обхода
const PU_CELL := 45.0
const PU_WORKER := 1
const PU_RANGED := 2
var _pu_frame: int = -1
var _pu_count: int = -1
var _pu_nodes: Array = []
var _pu_x := PackedFloat32Array()
var _pu_y := PackedFloat32Array()
var _pu_z := PackedFloat32Array()
var _pu_flags := PackedByteArray()
var _pu_cls := PackedByteArray()
var _pu_cells: Dictionary = {}

## ── ЦЕЛЬ ОТРЯДА ПО ПРИОРИТЕТУ РОДА (ТЗ 20.11.2026, четвёртое письмо, п. 3) ──
## План выбрал цель (ближайшую, угрозу или задачу штаба). Если в
## RED_PRIO_SCAN_R от отряда есть боец игрока класса из списка рода
## (RED_TARGET_PRIORITY) с весом ВЫШЕ, чем у выбранной, — цель отряда он
## (счёт = дистанция / вес, как в скане бойца). Цель того же или высшего
## приоритета не меняется — без качелей между равными
var _prio_rows: Dictionary = {}
var prio_switches: int = 0          # стендам: сколько раз приоритет сменил цель плана

func _prio_row(uid: String) -> PackedFloat32Array:
	var v: Variant = _prio_rows.get(uid)
	if v != null:
		return v
	var row := PackedFloat32Array()
	row.resize(16)
	row.fill(1.0)
	var k := 1
	for cls in _AICfg.PRIO_CLASSES:
		var first: String = String((_AICfg.PRIO_CLASSES[cls] as Array)[0])
		if k < 16:
			row[k] = _AICfg.prio_weight(uid, first)
		k += 1
	_prio_rows[uid] = row
	return row

func _prio_prey(uid: String, anchor: Vector3, cur: Node3D) -> Node3D:
	if not _AICfg.RED_TARGET_PRIORITY.has(uid):
		return cur
	var row: PackedFloat32Array = _prio_row(uid)
	var cu := cur as Unit
	var w_cur: float = 1.0
	if cu != null:
		w_cur = row[clampi(cu._prio_class_cached(), 0, 15)]
	_pu_snap()
	# Не дальше выбранной цели + RED_PRIO_EXTRA_R: рубеж и заслон не уводятся
	# приоритетом за свой радиус боя
	var dc: float = Vector2(cur.global_position.x - anchor.x, cur.global_position.z - anchor.z).length()
	var r: float = minf(_AICfg.RED_PRIO_SCAN_R, dc + _AICfg.RED_PRIO_EXTRA_R)
	var best: int = -1
	var bs: float = INF
	for i in _pu_near(anchor.x, anchor.z, r):
		var w: float = row[_pu_cls[i]]
		if w <= w_cur + 0.01:
			continue
		var dx: float = _pu_x[i] - anchor.x
		var dz: float = _pu_z[i] - anchor.z
		var d2: float = dx * dx + dz * dz
		if d2 > r * r:
			continue
		var sc: float = sqrt(d2) / w
		if sc < bs:
			bs = sc
			best = i
	if best < 0:
		return cur
	var bu = _pu_nodes[best]
	if not is_instance_valid(bu):
		return cur
	var bun := bu as Unit
	if bun == null or bun.is_dead():
		return cur
	prio_switches += 1
	if bun.squad_id > 0:
		var pm: Node3D = GameManager.squad_pick_member(bun.squad_id, anchor, null)
		if pm != null:
			return pm
	return bun

func _pu_snap() -> void:
	var tree := main.get_tree()
	var f: int = Engine.get_process_frames()
	var cnt: int = tree.get_node_count_in_group(_foe_ug)
	if f == _pu_frame and cnt == _pu_count:
		return
	_pu_frame = f
	_pu_count = cnt
	_pu_nodes.clear()
	_pu_x.clear()
	_pu_y.clear()
	_pu_z.clear()
	_pu_flags.clear()
	_pu_cls.clear()
	_pu_cells.clear()
	var rr: float = _AICfg.RANGED_ATTACK_RANGE
	for n in tree.get_nodes_in_group(_foe_ug):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		var p: Vector3 = u.global_position
		var i: int = _pu_nodes.size()
		_pu_nodes.append(u)
		_pu_x.append(p.x)
		_pu_y.append(p.y)
		_pu_z.append(p.z)
		_pu_flags.append((PU_WORKER if u is Worker else 0) | (PU_RANGED if u.attack_range >= rr else 0))
		_pu_cls.append(clampi(u._prio_class_cached(), 0, 15))
		var key: int = (int(floor(p.x / PU_CELL)) + 4096) * 8192 + int(floor(p.z / PU_CELL)) + 4096
		var cv: Variant = _pu_cells.get(key)
		if cv == null:
			_pu_cells[key] = PackedInt32Array([i])
		else:
			(cv as PackedInt32Array).append(i)
			# Каст Variant → PackedInt32Array даёт КОПИЮ: без записи назад в
			# ячейке оставался только первый боец игрока (ТЗ 20.11.2026, ручка
			# red_pu_cells_fix; проверено отдельным скриптом — словарь не меняется)
			if _OptEA.red_pu_cells_fix:
				var pa: PackedInt32Array = cv
				pa.append(i)
				_pu_cells[key] = pa
			_pu_cells[key] = cv

## Номера бойцов снимка в клетках, задетых кругом (x, z, r), по возрастанию
func _pu_near(x: float, z: float, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0: int = int(floor((x - r) / PU_CELL))
	var x1: int = int(floor((x + r) / PU_CELL))
	var z0: int = int(floor((z - r) / PU_CELL))
	var z1: int = int(floor((z + r) / PU_CELL))
	var parts: int = 0
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			var cv: Variant = _pu_cells.get((cx + 4096) * 8192 + cz + 4096)
			if cv != null:
				out.append_array(cv)
				parts += 1
	if parts > 1:
		out.sort()
	return out

## Снимок зданий игрока на текущий такт: [Node3D, x, z] тройками в плоском виде
var _pb_nodes: Array = []
var _pb_x := PackedFloat32Array()
var _pb_z := PackedFloat32Array()

func _refresh_target_cache() -> void:
	_pb_nodes.clear()
	_pb_x.clear()
	_pb_z.clear()
	if main == null:
		return
	for b in main.get_tree().get_nodes_in_group(_foe_bg):
		if not is_instance_valid(b):
			continue
		if b.has_method("is_dead") and b.is_dead():
			continue
		var p: Vector3 = (b as Node3D).global_position
		_pb_nodes.append(b)
		_pb_x.append(p.x)
		_pb_z.append(p.z)

func _nearest_player_target(from: Vector3, radius: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = radius
	var u = GameManager.army.nearest_of_side(from.x, from.z,
		_foe_f, radius)
	if u != null:
		best = u as Node3D
		best_d = from.distance_to(best.global_position)
	# Здания — коротким проходом по снимку такта. Их единицы, сетка тут не нужна
	for i in range(_pb_nodes.size()):
		var dx: float = from.x - _pb_x[i]
		var dz: float = from.z - _pb_z[i]
		var d: float = sqrt(dx * dx + dz * dz)
		if d < best_d:
			var b = _pb_nodes[i]
			if is_instance_valid(b):
				best_d = d
				best = b as Node3D
	return best

# ─────────────────────────────────────────────────────────────────────────────
# ДИАГНОСТИКА (используется стендом QA)
# ─────────────────────────────────────────────────────────────────────────────
func report() -> String:
	var parts: Array = []
	for t in _AICfg.combat_types():
		var uid: String = String(t)
		parts.append("%s %d/%d" % [uid, squad_count(uid), _Diff.ai_squad_limit(uid)])
	var roles: Dictionary = {}
	for s in squads:
		var r: String = String((s as Dictionary)["role"])
		roles[r] = int(roles.get(r, 0)) + 1
	return "режим=%s | отряды: %s | бойцов=%d | роли=%s | лимит набран=%s | тактика=%s | озеро взято=%s | последний рубеж=%s | отвоевание центра=%s (армия %d%% лимита)" % [
		"оборона" if _AICfg.DEFENSIVE_MODE else "атака",
		", ".join(parts), army_size(), str(roles), str(army_ready()),
		String(_tactic.get("id", "-")), str(_lake_taken), str(last_stand),
		str(recap_center), int(_army_fill() * 100.0)]
