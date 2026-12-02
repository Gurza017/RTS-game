extends RefCounted
## Ручки производительности и измерители стендов: выключатели оптимизаций
## массового боя, лестница шардов тика, счётчики замеров. Поля СТАТИЧЕСКИЕ —
## их читает горячий путь десятки тысяч раз в секунду, автозагрузка тут не нужна.
## Подключение: const _Opt := preload("res://scripts/perf_config.gd")
## Любая ручка читается из командной строки стенда: `-- knob=имя:значение`.
## История замеров, A/B и разворотов — docs/config_notes/perf_config.md

# ── ПОИСК ЦЕЛИ И СОСТОЯНИЕ ОТРЯДА ──
## Скан врага делает первый спросивший боец отряда, остальные берут кэш отряда на squad_target_ttl
static var squad_target_cache: bool = true

## Ответ squad_in_combat кэшируется на физкадр (иначе квадрат по составу отряда); false — только для A/B
static var squad_combat_cache: bool = true

# ── ОТРИСОВКА: LOD И ОБЩИЙ MultiMesh ──
## Направленная поза и кадры анимации считаются только в lod_radius от фокуса камеры
static var sprite_lod: bool = true

## Нижняя граница LOD-радиуса от фокуса камеры, м (реальный радиус растёт с зумом)
static var lod_radius: float = 90.0

## Срок жизни общего результата поиска цели у отряда, с
static var squad_target_ttl: float = 0.4

## Вся армия (и ближние) рисуется общим MultiMesh; false — режим замеров, бойцы у камеры узлами и сплющены
static var mm_render_all: bool = true

# ── ИЗМЕРИТЕЛИ (вердиктов нет, включают стенды) ──
## Разбивка физтика по веткам парой часов на ветку бойца; завышает тик на 25-35 %, только для ранжирования
static var profile_physics: bool = false
## Трёхточечный радар отряда на марше: заслон щупают три точки фронта, личный blocker_reach молчит, пока пусто
static var march_radar: bool = true

## Таймерный скан заслона на марше (blocker_reach); false — измеритель потолка: только упор телом (`wall`)
static var march_blocker_scan: bool = true

## Скан целей у стрелков — один на отряд, 2 Гц, с фазой прицеливания; false — личный опрос + кэш с TTL
static var squad_radar: bool = true
## Радар лучников отдаёт приказ только тем, кто достаёт до цели (09.11.2026; false — всему отряду по дальности разведчика)
static var radar_reach_only: bool = true
## Дрёма перезарядки у цели без строки ядра (постройка) взводится и спит до срока (09.11.2026; false — не взводится, как по сути было до правки)
static var snooze_bld_hold: bool = true
## Гнолл, сбросивший цель вне зоны пня, снимает и приказ атаки (09.11.2026; false — прежняя петля взял/бросил)
static var gnoll_zone_drop_order: bool = true

## Счётчик сканов сетки (Unit._find_nearest_enemy_in_range): вызовы по меткам места вызова, без часов
static var scan_meter: bool = false
static var scan_calls: int = 0
## Метка места вызова → число сканов
static var scan_sites: Dictionary = {}

static func scan_reset() -> void:
	scan_calls = 0
	scan_sites = {}

static func scan_hit(site: String) -> void:
	scan_calls += 1
	scan_sites[site] = int(scan_sites.get(site, 0)) + 1

## [[метка, вызовов], …] по убыванию
static func scan_report() -> Array:
	var rows: Array = []
	for k in scan_sites:
		rows.append([String(k), int(scan_sites[k])])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	return rows

## Промах скана гнолла (кайт, оборона пня) взводит короткий интервал, фазы разведены по узлу; false — скан каждый физтик
static var gnoll_scan_gate: bool = true

## Часы тика по родам войск (stat_id) и по состояниям; дорого (две пары часов на бойца), включает стенд
static var class_meter: bool = false
static var _class_usec: Dictionary = {}
static var _class_ticks: Dictionary = {}
static var _class_frames: int = 0
## Время и число вызовов NavPath (меряется отдельно от классов)
static var nav_usec: int = 0
static var nav_calls: int = 0

static func class_reset() -> void:
	_class_usec = {}
	_class_ticks = {}
	_class_max = {}
	_class_frames = 0
	_state_usec = {}
	_state_ticks = {}
	nav_usec = 0
	nav_calls = 0

## Худший одиночный тик по классу [мкс, состояние бойца] — пики, а не средние
static var _class_max: Dictionary = {}

static func class_add(id: String, usec: int, state: int = -1) -> void:
	_class_usec[id] = int(_class_usec.get(id, 0)) + usec
	_class_ticks[id] = int(_class_ticks.get(id, 0)) + 1
	var m: Variant = _class_max.get(id)
	if m == null or usec > int((m as Array)[0]):
		_class_max[id] = [usec, state]
	# те же часы — раскладка по состояниям IDLE / MOVING / ATTACKING
	_state_usec[state] = int(_state_usec.get(state, 0)) + usec
	_state_ticks[state] = int(_state_ticks.get(state, 0)) + 1

# ── ЗОНДЫ BIGSTAND: состояния, приказы, расталкивание (одно сравнение bool на событие) ──
static var _state_usec: Dictionary = {}
static var _state_ticks: Dictionary = {}

## [[state, мс на кадр, мкс на тик, тиков], …] — считается от _class_frames
static func state_report() -> Array:
	var rows: Array = []
	var fr: float = float(maxi(_class_frames, 1))
	for st in _state_usec:
		var total: int = int(_state_usec[st])
		var ticks: int = int(_state_ticks.get(st, 1))
		rows.append([int(st), float(total) / 1000.0 / fr, float(total) / float(maxi(ticks, 1)), ticks])
	rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	return rows

## Счётчик Unit.command_move: класс бойца, состояние до приказа, источник (метка cmd_src ставится вызывающим; без метки — «other»)
static var cmd_meter: bool = false
static var cmd_src: String = ""
static var _cmd_counts: Dictionary = {}
static var cmd_total: int = 0

## Те же события по отрядам (src|sid → вызовов): виден отряд, которого дёргают каждую секунду
static var _cmd_sids: Dictionary = {}

## Разбор смыканий (зонд qa_order_spam): вызывающий → [событий, бойцов]; интервалы от прошлого смыкания отряда (с)
static var cr_events: Dictionary = {}
static var cr_gaps: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0, 0])
static var cr_sids: Dictionary = {}

static func cr_hit(sid: int, men: int, gap_ms: int, tag: String) -> void:
	var stk: Array = get_stack()
	var chain: PackedStringArray = PackedStringArray()
	for k in range(2, mini(stk.size(), 6)):
		chain.append(String((stk[k] as Dictionary).get("function", "?")))
	var ck: String = tag + " " + "<".join(chain)
	var v: Variant = cr_events.get(ck)
	if v == null:
		cr_events[ck] = PackedInt32Array([1, men])
	else:
		var a: PackedInt32Array = v
		a[0] += 1
		a[1] += men
		cr_events[ck] = a
	var g: float = float(gap_ms) / 1000.0
	var bi: int = 0 if g < 2.0 else (1 if g < 4.0 else (2 if g < 8.0 else (3 if g < 15.0 else (4 if g < 30.0 else 5))))
	cr_gaps[bi] += 1
	cr_sids[sid] = int(cr_sids.get(sid, 0)) + 1
	cr_trace(sid, "СМЫК %s gap %.1f %s" % [tag, g, chain[0] if chain.size() > 0 else "?"])

## Хронология событий строя по отряду (последние 40): смыкание, разметка, бой
static var cr_log: Dictionary = {}

static func cr_trace(sid: int, what: String) -> void:
	var v: Variant = cr_log.get(sid)
	var a: PackedStringArray = PackedStringArray() if v == null else v
	if a.size() >= 40:
		a.remove_at(0)
	a.append("%.1f %s" % [float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second), what])
	cr_log[sid] = a

static func cmd_reset() -> void:
	cr_events.clear()
	cr_sids.clear()
	cr_log.clear()
	cr_gaps = PackedInt32Array([0, 0, 0, 0, 0, 0])
	cmd_shift.clear()
	cmd_flip.clear()
	cmd_stacks.clear()
	_cmd_counts.clear()
	_cmd_sids.clear()
	cmd_total = 0

## Переносы точки: тот же боец получил точку дальше CMD_MOVE_EPS от прежней
## (src → число); и возвраты A→B→A (точка вернулась ближе EPS к позапрошлой)
const CMD_MOVE_EPS := 3.0
static var _cmd_last: Dictionary = {}
static var _cmd_prev: Dictionary = {}
static var cmd_shift: Dictionary = {}
static var cmd_flip: Dictionary = {}
## Выборка стеков приказов без метки (зонд qa_order_spam)
static var cmd_other_stacks: bool = false
static var cmd_stacks: Dictionary = {}

## Цепочка вызывающих (без cmd_hit/command_attack и самого места) — в копилку
## cmd_stacks под меткой src. У двух ближайших — ещё и строка: в _process_attack
## и _check_auto_aggro по десятку command_attack без метки (09.11.2026)
static func stack_sample(src: String) -> void:
	var stk: Array = get_stack()
	var chain: PackedStringArray = PackedStringArray()
	for k in range(2, mini(stk.size(), 7)):
		var fr: Dictionary = stk[k]
		if k <= 4:
			chain.append("%s:%d" % [String(fr.get("function", "?")), int(fr.get("line", 0))])
		else:
			chain.append(String(fr.get("function", "?")))
	var ck: String = src + "<" + "<".join(chain)
	cmd_stacks[ck] = int(cmd_stacks.get(ck, 0)) + 1

static func cmd_hit(cls: String, st: int, sid: int = -1, uid: int = 0, tgt: Vector3 = Vector3.INF) -> void:
	cmd_total += 1
	var src: String = cmd_src if cmd_src != "" else "other"
	if cmd_other_stacks and src.ends_with("other") and cmd_total % 7 == 0:
		stack_sample(src)
	if uid != 0 and tgt.is_finite():
		var last: Variant = _cmd_last.get(uid)
		if last != null and (last as Vector3).distance_to(tgt) > CMD_MOVE_EPS:
			cmd_shift[src] = int(cmd_shift.get(src, 0)) + 1
			var prev: Variant = _cmd_prev.get(uid)
			if prev != null and (prev as Vector3).distance_to(tgt) < CMD_MOVE_EPS:
				cmd_flip[src] = int(cmd_flip.get(src, 0)) + 1
			_cmd_prev[uid] = last
		_cmd_last[uid] = tgt
	var key: String = "%s|%s|%d" % [src, cls, st]
	_cmd_counts[key] = int(_cmd_counts.get(key, 0)) + 1
	var k2: String = "%s|%d" % [src, sid]
	_cmd_sids[k2] = int(_cmd_sids.get(k2, 0)) + 1

## [[src, sid, calls], …] по убыванию
static func cmd_sid_report() -> Array:
	var rows: Array = []
	for k in _cmd_sids:
		var p: PackedStringArray = String(k).split("|")
		rows.append([p[0], int(p[1]), int(_cmd_sids[k])])
	rows.sort_custom(func(a, b): return int(a[2]) > int(b[2]))
	return rows

## [[src, cls, state, calls], …] по убыванию
static func cmd_report() -> Array:
	var rows: Array = []
	for k in _cmd_counts:
		var p: PackedStringArray = String(k).split("|")
		rows.append([p[0], p[1], int(p[2]), int(_cmd_counts[k])])
	rows.sort_custom(func(a, b): return int(a[3]) > int(b[3]))
	return rows

## Сколько строк сдвинуло расталкивание (ArmyCore.BatchSeparation) за окно замера — «сколько тел трётся»
static var sep_meter: bool = false
static var sep_moved: int = 0
static var sep_frames: int = 0

static func sep_reset() -> void:
	sep_moved = 0
	sep_frames = 0

static func sep_add(n: int) -> void:
	sep_moved += n
	sep_frames += 1

static func class_max(id: String) -> Array:
	var m: Variant = _class_max.get(id)
	return (m as Array) if m != null else [0, -1]

static func class_frame() -> void:
	_class_frames += 1

## [[id, мс на кадр, мкс на тик, тиков], …] по убыванию мс на кадр
static func class_report() -> Array:
	var rows: Array = []
	var fr: float = float(maxi(_class_frames, 1))
	for id in _class_usec:
		var total: int = int(_class_usec[id])
		var ticks: int = int(_class_ticks.get(id, 1))
		rows.append([String(id), float(total) / 1000.0 / fr, float(total) / float(maxi(ticks, 1)), ticks])
	rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	return rows
## Копилки profile_physics: мкс и вызовы по веткам
static var _prof_usec: Dictionary = {}
static var _prof_calls: Dictionary = {}

## Лёгкий счётчик целого физтика армии: одна пара часов НА КАДР — единственное честное время тика
static var tick_meter: bool = false
static var _tick_usec: int = 0
static var _tick_frames: int = 0

static func tick_reset() -> void:
	_tick_usec = 0
	_tick_frames = 0

static func tick_add(usec: int) -> void:
	_tick_usec += usec
	_tick_frames += 1

## Средняя цена одного физического тика армии, мс. -1, если замеров не было
static func tick_ms() -> float:
	if _tick_frames <= 0:
		return -1.0
	return float(_tick_usec) / 1000.0 / float(_tick_frames)

static func tick_frames() -> int:
	return _tick_frames

## Тот же счётчик для КАДРОВОГО (визуального) обхода армии — отдельный бюджет, с физикой не складывать
static var vis_meter: bool = false
static var _vis_usec: int = 0
static var _vis_frames: int = 0

static func vis_reset() -> void:
	_vis_usec = 0
	_vis_frames = 0

static func vis_add(usec: int) -> void:
	_vis_usec += usec
	_vis_frames += 1

static func vis_ms() -> float:
	if _vis_frames <= 0:
		return -1.0
	return float(_vis_usec) / 1000.0 / float(_vis_frames)

# ── ШАРДЫ ТИКА АРМИИ ──
## Делитель частоты тика армии (движок остаётся на 60 Гц); 1 — полная частота. Половинный тик построен и выключен по замеру (пейсинг кадра)
static var army_tick_div: int = 1

static func army_hz() -> float:
	return float(Engine.physics_ticks_per_second) / float(maxi(army_tick_div, 1))

## Автоматическая лестница шардов по численности; false — всегда один шард
static var tick_shards_auto: bool = true
## Границы лестницы (бойцов): до 1-й — 1 шард (60 Гц на бойца), до 2-й — 2, до 3-й — 3, выше — tick_shards_max
static var tick_shard_1_max: int = 800
static var tick_shard_2_max: int = 1200
static var tick_shard_3_max: int = 2200
## Потолок дробления; 4 — 15 опросов в секунду на бойца (5 проверен и не взят: рывок виден)
static var tick_shards_max: int = 4
## Ручное число шардов (0 — считать по армии); стендам для сравнения с дроблением и без
static var tick_shards_force: int = 0

static func shards_for(unit_count: int) -> int:
	if tick_shards_force > 0:
		return tick_shards_force
	if not tick_shards_auto:
		return 1
	var s: int
	if unit_count <= tick_shard_1_max:
		s = 1
	elif unit_count <= tick_shard_2_max:
		s = mini(2, maxi(1, tick_shards_max))
	elif unit_count <= tick_shard_3_max:
		s = mini(3, maxi(1, tick_shards_max))
	else:
		s = maxi(1, tick_shards_max)
	# лестница настроена под 60 Гц: личная частота бойца (15 Гц) и его дельта
	# не зависят от частоты движка — при army_tick_div шарды пересчитываются
	var hz: float = army_hz()
	if hz < 59.0 and s > 1:
		s = maxi(1, int(round(float(s) * hz / 60.0)))
	return s

# ── ТАКТ ПОЗЫ ──
## Такт полного пересчёта позы (Unit.ANIM_EVERY) растягивается с anim_every_base до anim_every_max кадров по численности
static var anim_adaptive: bool = true
static var anim_every_base: int = 3
static var anim_every_max: int = 5
## С какого размера армии такт начинает растягиваться и где достигает предела
static var anim_stretch_from: int = 700
static var anim_stretch_full: int = 2000

static func anim_every_for(unit_count: int) -> int:
	if not anim_adaptive:
		return anim_every_base
	if unit_count <= anim_stretch_from:
		return anim_every_base
	if unit_count >= anim_stretch_full:
		return anim_every_max
	# Плавно между базовым и предельным, чтобы такт не прыгал на границе
	var t: float = float(unit_count - anim_stretch_from) \
		/ float(maxi(anim_stretch_full - anim_stretch_from, 1))
	return anim_every_base + int(round(t * float(anim_every_max - anim_every_base)))

# ── ДВИЖЕНИЕ: МАТРИЦА, ПАКЕТНЫЙ ШАГ, ВИЗУАЛЬНЫЕ ШАРДЫ ──
## Марш отряда одним якорем (боец = якорь + своё смещение); построено и ВЫКЛЮЧЕНО по замеру — условие «коридор чист» почти не выполняется
static var squad_matrix: bool = false
## Отряды меньше этого идут поштучно даже при включённой матрице
static var squad_matrix_min: int = 6

## Геометрия шага (вода, стволы, чужой строй, край, рельеф) — одним проходом ArmySoA.batch_move; false — поштучно, для A/B
static var batch_move: bool = true

## Лишние шарды визуального прохода сверх физических от vis_extra_from бойцов (1 → 2 → 4 утверждены владельцем по A/B)
static var vis_shards_extra: int = 4
## С какого размера армии визуальный проход получает лишние шарды
static var vis_extra_from: int = 2000

## Сколько шардов у ВИЗУАЛЬНОГО прохода при данной армии
static func vis_shards_for(unit_count: int) -> int:
	var s: int = shards_for(unit_count)
	if unit_count >= vis_extra_from:
		s += vis_shards_extra
	return maxi(1, s)

# ── БОЙ В ЯДРЕ ──
## Пакетный проход боя (ArmyCore.BatchCombat); построен и ВЫКЛЮЧЕН по замеру дважды — в рубке дороже, чем экономит
static var batch_combat: bool = false

## Дрёма перезарядки в ядре (Unit._atk_snooze + ArmyCore.TickSnooze); ручка снимает только ВЗВОД, для A/B
static var atk_snooze: bool = true

## Обход скал у хода без маршрута (Unit._nav_dir поверх _atk_waypoint), проверка прямой раз в NAV_RECHECK_SEC
static var nav_detour_move: bool = true
## Фундаменты построек непроходимы (круги в ядре + ячейки сетки); гасит ОБЕ половины правила разом
## ⚠ Выключено по заказу владельца (ТЗ 23.09.2026): проход сквозь здания; qa_building_navigation/qa_building_block красные ожидаемо
static var building_obstacles: bool = false
## Отступ у скал и воды шире, чем у домов (NavCliffExtra), угол нити — дугой (NavSmooth)
static var nav_cliff_arc: bool = true
## Урон наносится на кадре касания ленты удара, а не на замахе
static var melee_hit_delay: bool = true

## Стоящий отряд без чужих в коридоре снимает физтик с бойцов (Unit.sleep_physics)
static var squad_phys_sleep: bool = true
## Чужой под пеленой и не в бою тикает раз в N своих тактов с дельтой × N (ArmyCore.TickRows); 0 — выключено
static var fog_slow_div: int = 6
## Телеметрия партии (TelemetryLogger → user://performance_log_<дата>.json): период, с, и порог FPS для среза по родам войск
static var telemetry: bool = true
static var telemetry_sec: float = 10.0
static var telemetry_spike_fps: float = 30.0
## Глубокая телеметрия партии (аудит .exe 16.11.2026): секции кадра, подсистемы sys_meter, приказы по источникам, сканы и смены цели — в каждый образец; false — прежний состав образца
static var telemetry_deep: bool = true
## Стоящий, скрытый туманом, спит по картинке; будит GameManager._wake_returned_far_units
static var fog_sleep: bool = true

# ── КАРТИНКА В ЯДРЕ (BatchVisual, этапы C.1 / E1-E3) ──
## Сглаживание и запись позиций привязанных строк ведёт C#-проход; false — GDScript в tick_visual
static var vis_core_path: bool = true
## Кадр ленты листает ядро (параметры ленты уходят в строку по событию из Unit._set_anim)
static var anim_core: bool = true
## Кольца, тени и полоски здоровья в буферах Rb ядра; GDScript-обход — запасная дорога для бойца без слота
static var decal_core: bool = true
## Полный разбор позы взводят события (состояние, ряд, поворот, камера, цель); расписание — страховка в pose_safety_mult раз реже
static var pose_events: bool = true
static var pose_safety_mult: int = 6
## Полёт стрелы — запись в ядре (ArrowLaunch/BatchArrows), узел только для втыкания и пула; переключается на живой сцене
static var arrow_core: bool = true
## Радиус касания стрелы растёт с личным радиусом тела цели (потолок ×2, ArmyCore.HitBodyMax); у людей 0.35 м
static var arrow_body_hit: bool = true
## Упреждение стрелка по фактической скорости цели (Unit.real_velocity), а не по намерению velocity
static var lead_real_velocity: bool = true
## Память недостижимой точки после сдачи вызволения (Unit.GIVEUP_MEMORY_MS)
static var giveup_memory: bool = true

# ── ПАКЕТНЫЕ ПРОХОДЫ ЯДРА (этапы D1-D3, BigStand-5) ──
## Потоков Parallel.For у расчёта разведения и BatchVisual (результат от числа потоков не зависит); 1 — однопоточно
static var core_threads: int = 3

## Попиксельная часть маски тумана (штампы, «разведано», RGBA) — в C# (ArmyCore.FogRefresh)
static var fog_core: bool = true

## Тыловой напор: пехотинец ранга >= 2 в дерущемся отряде давит к свалке шагом ядра (RearPressPass), без GDScript-тика
static var rear_press: bool = true

## Автопилот подхода к цели в ядре (ArmyCore.AutopilotPass), GDScript-автомат — по расписанию AGGRO_INTERVAL_HOT
static var approach_autopilot: bool = true

## Диспетчер тика идёт по списку строк от ядра (ArmyCore.TickRows); ведомые ядром в GDScript-тик не входят
static var core_tick_list: bool = true

## Коридор отряда и бухгалтерия боя считаются ядром одним вызовом (SquadCorridor / SquadMelee)
static var squad_core_recalc: bool = true
## Стрелковые отряды не участвуют в кольце осады: цель — ровно кликнутое здание
static var ring_skip_ranged: bool = true

## Снаряд без узла: полёт, втыкание и прилёты пачкой — в ядре (ArmyCore.ProjectileFire)
static var projectile_core: bool = true
## 01.12.2026: кость гнолла в полёте — весь лист Gnoll_Bone (4 кадра) листает шейдер слоя
## (кадр от TIME и номера экземпляра, ноль работы на ЦП); false — первый кадр с кручением
static var bone_sheet_anim: bool = true

## GCSettings.LatencyMode = SustainedLowLatency (gen2 только фоном); ставится раз в GameManager._ready
static var gc_low_latency: bool = true
## Тихие строки: привязанная к отрисовке строка не входит в визуальный проход, пока ядро или боец её не разбудят (ArmyCore.VisQuiet)
static var vis_quiet_rows: bool = true
## GDScript-поле Unit._vis_quiet сбрасывается вместе с флагом ядра (иначе тишина утекала)
static var vis_quiet_sync: bool = true
## Удар и смена цели не будят картинку (вспышку и долю жизни пишет ядро); позу метит только зависящая от цели лента
static var vis_wake_lite: bool = true
## Боец вне LOD вправе быть тихим с отложенной позой; поза считается на входе в LOD (seen_now)
static var vis_lod_quiet: bool = true
## Таймер разлёта от тарана — колонка ядра (FlingSet), BatchVisual догоняет без порога телепорта
static var fling_core: bool = true
## Сбитый разлётом в воду (глубже брода) тонет: брызги, всплеск, без тела и возгласа (ТЗ 03.11.2026)
static var drown_fling: bool = true
## Вытолкнутый ЧУЖИМ напором (Unit._apply_push) в глубокую воду тонет, а не стоит у кромки (ТЗ 10.11.2026)
static var drown_push: bool = true
## Прижатый СВОЕЙ толпой к кромке и давимый в воду DROWN_PRESS_SEC подряд тонет (ядро, BatchSeparation; ТЗ 10.11.2026)
static var drown_crowd: bool = true
## Копейщик с направленными листами снимает _flip_dirty в _update_sprite_flip (ворота тишины открыты)
static var vis_dir_flip_clear: bool = true
## Выбор ленты (walk/idle, замок удара, принуждение подкласса, зеркало) и переезд между бакетами ведёт ArmyCore.LookPass
static var look_core: bool = true
## Сроки отрядных проходов — от прошлого срока + TTL, а не от now (после провала кадра не срабатывают одним кадром)
static var phase_keep: bool = true
## Хвост коридора отряда (состав, габариты, стволы, чужие, ряды, предотбор сна) — один вызов ArmyCore.SquadRecalc
static var squad_index_core: bool = true
## Боец в контакте, но вне досягаемости (Unit.ATK_HALF_ZONE), получает GDScript-автомат через тик (7.5 Гц вместо 15)
static var atk_half_contact: bool = true
## Аудит по родам, пакет 1: редкие сканы у туши (BIG_ESCORT_BACKOFF), всадника (RIDER_SWAP_EVERY) и копейщика (PHALANX_ADVANCE_SCAN_MS)
static var audit_pack: bool = true
## Пакет 2: конница в автопилоте до рубежа разгона; построено и ВЫКЛЮЧЕНО по замеру (в шуме — дорог контакт, не подход)
static var rider_autopilot: bool = false
## ТЗ 26.11.2026: цель за поводком отряда — подход всё равно ведёт ядро, будит выход бойца за поводок (ArmyCore.AutopilotLeash); false — шаг в GDScript каждый тик
static var approach_leash_core: bool = true
## Причины пробуждений строки / отказов объявить тишину (только при vis_meter); печатает qa_bigstand/VisAb
const VIS_WHY_NAMES := ["прочее", "pose_dirty", "flip_dirty", "_wake_process", "ход↔стоп (_mv_tick)",
	"разворот хода", "смена цели", "удар (анимация)", "смена ряда", "смена состояния",
	"take_damage", "command_move", "command_attack", "wake_for_lod", "стойка/бег", "приказ поста",
	"разворот взгляда (физтик)", "face_towards", "копейщик: ракурс/копьё", "мечник: щит/ярость", "рабочий"]
const VIS_NOQ_NAMES := ["нет core_dmg", "anim_core/mm_all/soa", "мёртв/летит", "pose_dirty",
	"flip_dirty", "dmg_dirty", "нет слота", "уже тихий", "туман без ядра", "не виден и pose_dirty"]
static var vis_why: PackedInt32Array = PackedInt32Array()
static var vis_noq: PackedInt32Array = PackedInt32Array()
## Почему тик бойца в досягаемости цели не ушёл в дрёму (только при tick_meter)
const ATK_WHY_NAMES := ["взвёл дрёму", "остаток ≤ запаса", "разгон", "нет строки", "ждёт залпа"]
static var atk_why: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0])
static var atk_dbg: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0])

static func vis_why_reset() -> void:
	vis_why.resize(VIS_WHY_NAMES.size()); vis_why.fill(0)
	vis_noq.resize(VIS_NOQ_NAMES.size()); vis_noq.fill(0)
	atk_why.fill(0)


# ── ОТРЯДНЫЕ ТАКТЫ ──
## Сроки коридора и связки боя растягиваются от числа ХОДЯЩИХ бойцов; потолок двойной — тройной задерживал смыкание на 1.5 с
static var squad_ttl_from: int = 2500     ## с какой численности начинается растяжение
static var squad_ttl_max: float = 2.0     ## во сколько раз максимум растягивать

## Множитель отрядных сроков при данном числе ходящих бойцов
static func squad_ttl_scale(active: int) -> float:
	if active <= squad_ttl_from:
		return 1.0
	return clampf(float(active) / float(maxi(squad_ttl_from, 1)), 1.0, squad_ttl_max)

## Линия соприкосновения: тыл подпирает фронт дешёвым шагом без сканов; построено и ВЫКЛЮЧЕНО по замеру (доля дерущихся падает втрое)
static var battle_lines: bool = false

## Нарисованная точка догоняет логическую (Unit._smoothed); false — рисовать по логике, рывками
static var visual_smoothing: bool = true

## Догон картинки отдельным проходом каждый кадр (Unit.tick_draw); построено и ВЫКЛЮЧЕНО по замеру (+6 мс кадра за 7 % рывка)
static var draw_catchup: bool = false

## Бухгалтерия боя на уровне отряда (с кем дерёмся, кто достаёт, подсказка цели); замок игрока выше подсказки
static var squad_melee: bool = true

## Деревня гоблинов в партии; выключают ТОЛЬКО массовые стенды (её угол растягивает сетку соседей)
static var goblin_village: bool = true
## Бойцы набега орды рождаются очередью по horde_spawn_budget в физкадр, а не одним кадром
static var horde_spawn_stagger: bool = true
static var horde_spawn_budget: int = 40
## ТЗ 04.11.2026 (FPS): очередь рождения орды — не дольше стольких мс за физкадр (минимум один боец); 0 — только счёт horde_spawn_budget
static var horde_spawn_ms: float = 4.0
## Удар с разгона у конницы — только первой линией; счётчик Unit.cav_double_hits считает в любом положении
static var cav_front_only: bool = true
## Прорыв конницы после удара, пересканирование цели, поводки от рубежа разгона (ТЗ 11.11.2026)
static var cav_breakthrough: bool = true
## ТЗ 26.11.2026: одиночный всадник (меньше двух своих в 8 м) в прорыве — энергия ≤ 3 тел и ≤ 2 удара (Unit.LONE_*); натиск строем прежний
static var cav_lone_cap: bool = true
## ТЗ 11.11.2026 (четвёртое письмо): катапульта не крутится в плоскости экрана — только зеркало влево/вправо, как у пехоты (разворот фазы 2 от 11.11); false — прежний поворот корпуса на любой угол
static var catapult_flip_only: bool = true
## ТЗ 11.11.2026: ядро катапульты при падении раскалывается (лист Stone Projectile) и остаётся торчать из земли наполовину; false — только пыль
static var catapult_stone_fx: bool = true
## 01.12.2026: ядро катапульты по тегам Stone Projectile.aseprite (кадр 100 мс): полёт Stone_Spinning 10 к/с,
## взрыв Stone Explosion — все 6 кадров по 0.1 с (последний не срезан), низ на грунте; выстрел — свистом как у
## баллисты (catapult_whoosh); снаряд не вылетает из разбитой катапульты; чужое ядро и взрыв прячет туман
static var catapult_stone_v2: bool = true
## ТЗ 11.11.2026 (пятое письмо): рабочий у ЦЕЛОГО рудника, в котором нет места (или рудник чужой), снимает задачу стройки; false — стоит у стены с молотком вечно
static var mine_full_release: bool = true
## ТЗ 11.11.2026 (пятое письмо): значки над отрядами («!», «?», меч, щит, +XP) едут за отрядом пружиной без рывков, проявляются с подъёмом и гаснут плавно; false — прежняя ступенчатая доводка
static var marker_smooth: bool = true
## Отрядом конницы решает CavalryCommander (один скан на отряд); false — личная охота каждого всадника каждый кадр
static var cav_commander: bool = true

# ── СВИНОБОСС (ТЗ 28.10.2026; PigBoss.gd, PigBossCommander.gd) ──
## Свинобосс-полководец: покупка отряда после BOSS_FROM_SEC (GoblinAI._new_plan), мозг PigBossCommander; false — не рождается и не командует
static var pig_boss: bool = true
## Аура подавления: чужие в BOSS_AURA_R не получают бонусов штандарта и аур монаха (Unit._suppressed_until_ms)
static var boss_aura: bool = true
## «Варварский клич»: замешательство раз на клич и ×BOSS_SCREECH_FOE_MULT чужим, ×ALLY_MULT своим на BOSS_SCREECH_SEC (PigBoss.screech)
static var boss_screech: bool = true
## Самосохранение: отход при BOSS_WITHDRAW_HP, возврат при BOSS_RETURN_HP с регенерацией в волне (PigBossCommander)
## ТЗ 02.11.2026 (разворот): босс не бежит с поля, стоит до конца — выключено
static var boss_withdraw: bool = false
## ТЗ 29.10.2026: клич стал «Гоблинским горном» — своим ×BOSS_HORN_ALLY_ATK_MULT атаки и ×FRAIL входящего урона, чужим ×FOE_ATK, горн и рык отрядов; false — прежний клич (×1.15 / ×0.85)
static var boss_horn: bool = true
## ТЗ 29.10.2026: «Удар Свинобосса» — таран строя копейщиков раз в BOSS_RAM_CD_SEC со свитой в прорыв (PigBoss.ram_*, PigBossCommander._tick_ram); копья и Стена копий его не держат
static var boss_ram: bool = true
## ТЗ 24.11.2026, п. 5: подавление аур людей видно — над отрядом в ауре босса красный «−» вместо зелёного «+» (RelicManager._update_aura_view), над гоблинами под кличем — фиолетовые «+» (PigBoss._tick_ally_icons)
static var boss_aura_icons: bool = true
## ТЗ 24.11.2026, п. 5: горн орды на каждый старт атаки отряда после паузы, [A] простого штаба и таран босса (AudioManager.play_attack_horn, окно горна 10 с на всю орду)
static var horde_attack_horn: bool = true
## ТЗ 29.10.2026: оружие босса — длина, урон и сектор взмаха туши (STATS["big_goblin"], BIG_SWEEP_*); false — своё (STATS["pig_boss"], BOSS_SWEEP_*)
static var boss_big_weapon: bool = true
## ТЗ 29.10.2026: зонд босса (приказы, горн, таран, отход, сводка hp/свиты) — строки «[ЗОНД boss_…]» и события телеметрии
static var boss_probe: bool = true
## ТЗ 29.10.2026, 2В: ярость при hp <= BOSS_RAGE_HP и исступление при <= BOSS_FRENZY_HP — скорость, темп ударов, рыки, красный накал (PigBoss._tick_rage)
static var boss_rage: bool = true
## ТЗ 29.10.2026, 2В: при hp <= BOSS_FLEE_HP (или после тарана в ярости) босс бросает свиту и бежит на базу, лечится, набирает новую свиту и возвращается (PigBossCommander._tick_flee); false — прежний отход к волне (BOSS_WITHDRAW_HP)
## ТЗ 02.11.2026 (разворот): босс не бежит с поля, стоит до конца — выключено
static var boss_flee_base: bool = false
## ТЗ 30.10.2026: отряд босса не усыпляется орой (_sleep_squad), сидящий без волны босс сам ведёт вылазку/встаёт в идущую волну, цели вылазок — брод и золотой рудник (GoblinAI._boss_*, PigBossCommander._tick_idle)
static var boss_sortie: bool = true
## Павший Свинобосс снова нанимается через goblin_config.BOSS_RESPAWN_SEC (ТЗ 02.11.2026, GameManager.pig_boss_may_spawn)
static var boss_respawn: bool = true
## Знамя Свинобосса — рваный зелёный штандарт полководца (BannerArt.goblin_rag_texture boss), всегда зелёный, и с реликвией (ТЗ 02.11.2026)
static var boss_rag_banner: bool = true
## Клич Свинобосса перед тараном и при кличе ауры — боевой клич гоблинов goblin_attack вместо boss_screech (ТЗ 02.11.2026)
static var boss_goblin_cry: bool = true
## Кузница копейщика по эскизу 02.11.2026: стена копий «Фаланги» бьёт 100 %, ×3 — только с «Приёмом копья»
## (Unit.spear_wall_mult), «Награды за заслуги» ускоряют ход на место в строю (bonus_reform_speed); false — прежние ×3 у фаланги
static var forge_spear_v2: bool = true
## Карточка узла кузницы по эталону владельца: название+иконка, цена, черта, эффект, статус снизу справа (без «Тип» и «Нужно…»)
static var forge_tip_v2: bool = true
## Штаб армии: план волны орды в бою пишет scripts/ai/ArmyHQ.gd (кулак/нажим/башни/обход/заслон), GoblinAI._hq_tick исполняет (ТЗ 02.11.2026)
static var army_hq: bool = true
## Печатать план штаба в лог при каждом пересмотре
static var hq_log: bool = true
## ТЗ 11.11.2026 (четвёртое письмо): штаб вводит волну в бой ПОРЦИЯМИ (ArmyHQ.stage): не больше HQ_DOSE новых отрядов, следующая порция — когда прежняя вступила в бой; остальные — резерв за линией; конница ждёт на фланге и бьёт в завязавшийся бой; false — задача каждому отряду сразу
static var hq_staged: bool = true
## Штаб красных: на подходе волны план ArmyHQ (цель каждому отряду, кулак мечниками, заслон) — EnemyAI._red_hq_tick
static var red_hq: bool = true
## Домашние копейщики и лучники красных встают на ВХОДАХ в базу (проходы лесной стены) глубоким фронтом — EnemyAI._gate_post
static var red_gate_posts: bool = true
## ТЗ 30.10.2026: таран — половина растоптанных выживает с BOSS_RAM_SURVIVE_HP запаса; в беге босс в ядре MOVING (свита его не выталкивает), срок бега BOSS_RAM_RUN_MAX_SEC
static var boss_ram_survive: bool = true
## ТЗ 02.11.2026: Свинобосс машет оружием на бегу тарана/рывка (goblin_config.BOSS_RAM_SWING_SEC); false — урон только полосой
static var boss_ram_swing: bool = true
## ТЗ 30.10.2026: после тарана рывки сквозь строй (BOSS_SURGE_*) и выход насквозь — не застревает в копейщиках (PigBoss._tick_surge)
static var boss_surge: bool = true
## ТЗ 29.10.2026: расширенные зонды для .exe — передача знамени и штандарта, отходы отрядов, сводка навигации и зондов раз в минуту
static var probes_ext: bool = true
## Штатная передача знамени («пал знаменосец — знамя у соседа») в лог не пишется, только счётчик сводки (ТЗ 20.11.2026: 26 % строк лога партии)
static var probe_banner_quiet: bool = true
## Шум зонда order_override_bug: исчерпанный замок по истреблённому отряду (wiped), паника, «упёрся — дерись» и стягивание конницы — заказ, а не сброс; в лог не идут (счётчики остаются)
static var probe_override_quiet: bool = true

# ── ATTACK-MOVE И ПРИКАЗЫ ──
## Скан командира [A] по расписанию состояния (бой ~0.9 с, марш ~1.75 с, покой ~3 с, ×0.8-1.2); false — каждые 0.3 с
static var am_adaptive: bool = true

## Приказы командира [A] бойцам — очередью с бюджетом времени на кадр (SquadCommander.ORDER_BUDGET_USEC)
static var am_order_queue: bool = true
## Вызволение застрявшего сбрасывает путь и цель; false — детектор только снимает стволы
static var unstick: bool = true
## Второе вызволение за Unit.UNSTICK_REPEAT_SEC = «цель недостижима», боец встаёт
static var unstick_giveup: bool = true
## Выход из непроходимого на EXIT_PAD за кромку с разносом соседей по касательной (GameManager.passable_exit)
static var unstick_exit_pad: bool = true
## Секунду не продвигается и ближе личного допуска (Unit._stall_arrive_r) к точке — прибыл, а не застрял
static var stall_arrive: bool = true
## Приказ движения отряду в бою ставит выход из боя (Unit._disengaging) каждому бойцу до точки приказа
static var retreat_squad_lock: bool = true
## В стойке «держать» боец отвечает оружию длиннее своего шагом навстречу не дальше Unit.HOLD_OUTREACH_STEP
static var hold_answer_outreach: bool = true
## Несколько отрядов на линии протяжки стоят одной глубины, малый тыл — 2-3 шеренги по середине
static var formation_balanced: bool = true
## Ветка вызволения «cliff» засчитывает стену только в секторе ±60° по ходу (Unit.UNSTICK_AHEAD_COS)
static var unstick_cliff_ahead: bool = true
## Проба леса в ветке «cliff» вызволения — не дальше своей точки хода (ТЗ 03.11.2026, пятое письмо: теснота у места рядом с лесом — не застревание)
static var unstick_goal_clip: bool = true
## …и не засчитывается, если боец на проходимой клетке, а прямая до следующего угла маршрута свободна — это затор (ТЗ 03.11.2026)
static var unstick_line_clear: bool = true
## Замок продлевает отход отряду в своей очереди (Castle._incoming) всю дорогу; приказ игрока снимает всегда
static var garrison_trip_lock: bool = true
## Перезакладка крепости ИИ не чаще CASTLE_REBUILD_COOLDOWN_SEC и без чужих боевых в CASTLE_REBUILD_SAFE_R
static var castle_rebuild_safe: bool = true

## Худший одиночный вызов ветки profile_physics (среднее прячет пики)
static var _prof_max: Dictionary = {}

static func prof_reset() -> void:
	_prof_usec.clear()
	_prof_calls.clear()
	_prof_max.clear()

static func prof_add(bucket: String, usec: int) -> void:
	_prof_usec[bucket]  = int(_prof_usec.get(bucket, 0)) + usec
	_prof_calls[bucket] = int(_prof_calls.get(bucket, 0)) + 1
	if usec > int(_prof_max.get(bucket, 0)):
		_prof_max[bucket] = usec

## Красный ИИ: армия игрока снимается раз за кадр, а не обходом группы на каждый запрос каждого отряда (EnemyAI._pu_snap; false — прежние обходы)
static var ai_pu_snapshot: bool = true
## Красный ИИ: планы отрядов такта разбираются по бюджету времени кадрами (EnemyAI._apply_step; false — все отряды одним кадром)
static var ai_apply_slice: bool = true
## Пробуждение спрятанных туманом идёт кадром позже пересчёта маски (FogOfWar; false — в том же кадре)
static var fog_wake_split: bool = true
## Ход короче ROUTE_SHORT_HOP_M по свободной прямой — без дороги отряда (GameManager.build_route; false — дорога строится всегда)
static var route_short_hop: bool = true
## Приказ «в замок»: ход к воротам раздаётся порциями по кадрам (Castle._gate_drain; false — всем одним кадром)
static var garrison_order_slice: bool = true
## Смыкание рядов: ходы сверх SquadFormation.REFORM_MOVES_NOW выдаются очередью по тактам (false — все одним тактом)
static var reform_move_slice: bool = true
## Журнал телеметрии пишется добавочно: в JSON превращаются только новые записи (TelemetryLogger._flush; false — весь журнал заново)
static var telemetry_inc_flush: bool = true
## [A]: пара подхода (чужой отряд, к которому идёт наш) держится SquadCommander.AM_PAIR_HOLD_MS (false — меняется каждый такт раскладки)
static var am_assist_pair_hold: bool = true
## [A]: идущему тем же курсом / в ту же ячейку линии приказ хода не переиздаётся (false — переиздаётся по сдвигу точки)
static var am_move_quiet_dir: bool = true
## Нанятый отряд выходит из постройки порциями по spawn_slice_n бойцов за кадр (false — весь одним кадром)
static var spawn_slice: bool = true
## Порция рождения отряда из бараков, бойцов за кадр (порция 10 = кадр ~25 мс; 4 пробовали 20.11.2026 и вернули — выигрыш не измерен)
static var spawn_slice_n: int = 10
## Свита Свинобосса рождается общей очередью орды, а не одним кадром (ТЗ 20.11.2026: рывки 40-134 мс)
static var boss_spawn_slice: bool = true
## Кадры туши тролля режутся один раз на партию (Troll.corpse_cut; false — на каждую гибель заново, с чтением листа)
static var troll_corpse_cache: bool = true
## 01.12.2026: цикл дубины тролля — Windup перед каждым ударом (из паузы удара, темп прежний),
## одышка после доигранной ленты последнего удара серии, без перебивания; false — прежний цикл
static var troll_windup_cycle: bool = true
## 01.12.2026: на туше тролля две половины сломанной дубины (Troll_ClubPart1/2) падают на землю кадр в кадр с Troll_Dead
static var troll_club_parts: bool = true
## Листы новых родов, ядра катапульты и туши тролля собираются под экраном загрузки (Main.start_game; false — в миг первого появления)
static var art_prewarm: bool = true
## ── РЫВКИ КАДРА ПО СТОРОЖУ (партии .exe 22.11.2026) ──────────────────────
## Обводка знамён маской и сдвигами blend_rect, бит в бит как прежняя (BannerArt._outline_fast; false — get_pixel по соседям, 30-50 мс на полотно)
static var banner_outline_fast: bool = true
## Поход пня выходит по одной группе (тролль / отряд гноллов) за кадр в бюджете lair_sortie_ms (LairDirector; false — весь поход одним кадром, 30-35 мс)
static var lair_sortie_slice: bool = true
static var lair_sortie_ms: float = 3.0
## Стартовый резерв орды — по отряду за такт вожака (GoblinAI._spawn_start_reserve; false — десять отрядов первым тактом, 61 мс)
static var horde_reserve_slice: bool = true
## Лучники на крыше: кадр листа режется один раз на папку, текстура общая (RoofGarrison; false — get_image листа на каждого, 36 мс на 30)
static var roof_sprite_cache: bool = true
## СТОРОЖ ТЯЖЁЛЫХ КАДРОВ (ТЗ 19.11.2026): кадр длиннее frame_watch_ms пишет в лог строку «[ТЯЖЁЛЫЙ КАДР]» с раскладкой по этапам (TelemetryLogger._fw_check); только настоящая партия под telemetry_deep
static var frame_watch: bool = true
static var frame_watch_ms: float = 45.0
## Листы, прочитанные с диска за текущий кадр (SpriteSheetParser, промах кэша): сторож называет их в строке тяжёлого кадра — лог .exe 24.11.2026 показывал прирост текстур на 1-33 МБ без имён
static var fw_art: PackedStringArray = PackedStringArray()
## Не чаще одной строки за столько секунд стены (пропущенные считаются)
static var frame_watch_gap_sec: float = 2.0
## Этап → мкс за ТЕКУЩИЙ кадр (чистит сторож на границе кадра)
static var _fw: Dictionary = {}
static var fw_phys_ticks: int = 0

## Сторож меряет тик КАЖДОГО бойца и называет самого долгого в тяжёлом кадре (две пары часов на бойца — ~0.3 мс на 3000; зондам)
static var frame_watch_units: bool = false
static var fw_unit_us: int = 0
static var fw_unit_desc: String = ""

static func fw_unit(u: Object, usec: int) -> void:
	if usec <= fw_unit_us or usec < 2000:
		return
	fw_unit_us = usec
	fw_unit_desc = "%s (%s), сторона %s, отряд %s, состояние %s" % [
		str(u.get("unit_type")), str(u.get("display_name")), str(u.get("faction")),
		str(u.get("squad_id")), str(u.get("state"))]

static func fw_add(bucket: String, usec: int) -> void:
	var fv: Variant = _fw.get(bucket)
	_fw[bucket] = usec if fv == null else int(fv) + usec
	if sys_meter:
		var tv: Variant = _fw_tot.get(bucket)
		_fw_tot[bucket] = usec if tv == null else int(tv) + usec

## Предпаника: на прежнем пороге паники (PREPANIC_ALIVE_FRAC) отряд только пугается — полый белый «!», бой продолжается; жребий бегства — с PANIC_ALIVE_FRAC (false — паника сразу на 30 % живых)
static var prepanic: bool = true
## Знамя отряда — узкий флаг с двумя языками и широкими галочками (набросок утверждён 27.11.2026; false — прежний треугольный вымпел)
static var banner_swallow: bool = true
## Поле знамени — по ЦВЕТУ стороны из настроек (GameManager.color_of): синий / красный / жёлтый (на жёлтом старшие галочки красные); прочие цвета и false — как раньше: игрок синий, противник красный
static var banner_side_color: bool = true
## Замес под дрёмой: упёршийся передний ряд дремлет всю перезарядку, шаг вжимания кладёт ядро (ArmyCore.AtkSnoozeArmMix; false — шаг замеса каждый такт из GDScript, дрёмы нет)
static var mix_core: bool = true
## Хвост тика считает по колонкам ядра: сводка отряда одним вызовом вместо обхода состава (смыкание, подтяг к бою, мораль), неизменный строй повторно не судится, масса сторон — ArmyCore.MassAcc (false — обходы members в GDScript)
static var tail_core: bool = true
## Части tail_core битами (A/B): 1 суд смыкания, 2 подтяг к бою, 4 мораль, 8 масса сторон
static var tail_core_parts: int = 15
## ЗАГЛУШКА ЗАМЕРА ПОТОЛКА (только стендам): хвост тика без смыкания, подтяга, морали и массы
static var tail_stub: bool = false
## Честная цена веток автомата боя (стендам): ОДНА пара часов на тик бойца, корзина — тег ветки (Unit._pa_tag) или 40 + состояние; внутренних часов профиля нет
static var tag_meter: bool = false
static var _tag_us: PackedInt64Array = PackedInt64Array()
static var _tag_n: PackedInt64Array = PackedInt64Array()
static func tag_add(tag: int, usec: int) -> void:
	if _tag_us.size() < 64:
		_tag_us.resize(64); _tag_n.resize(64)
	_tag_us[tag & 63] += usec
	_tag_n[tag & 63] += 1
static func tag_reset() -> void:
	_tag_us.fill(0); _tag_n.fill(0)

## Сумма этапов кадра за замер (стендам: честная раскладка тика четырьмя парами часов на кадр, без профиля)
static var _fw_tot: Dictionary = {}
static func fw_totals() -> Dictionary:
	return _fw_tot

## Часы _process подсистем (ИИ, туман, HUD, выделение, Main, GameManager._process); одна проверка bool, когда выключено
static var sys_meter: bool = false
static var _sys_usec: Dictionary = {}
static var _sys_max: Dictionary = {}
static var _sys_n: Dictionary = {}

static func sys_reset() -> void:
	_fw_tot.clear()
	tag_reset()
	_sys_usec.clear()
	_sys_max.clear()
	_sys_n.clear()

static func sys_add(bucket: String, usec: int) -> void:
	if frame_watch:
		var fv: Variant = _fw.get(bucket)
		_fw[bucket] = usec if fv == null else int(fv) + usec
	_sys_usec[bucket] = int(_sys_usec.get(bucket, 0)) + usec
	_sys_n[bucket] = int(_sys_n.get(bucket, 0)) + 1
	if usec > int(_sys_max.get(bucket, 0)):
		_sys_max[bucket] = usec

## [[bucket, total_usec, max_usec, calls], ...] по убыванию
static func sys_report() -> Array:
	var rows: Array = []
	for b in _sys_usec:
		rows.append([b, int(_sys_usec[b]), int(_sys_max.get(b, 0)), int(_sys_n.get(b, 0))])
	rows.sort_custom(func(a, c): return int(a[1]) > int(c[1]))
	return rows

## [[bucket, total_usec, calls, avg_usec, max_usec], ...] по убыванию total_usec
static func prof_report() -> Array:
	var rows: Array = []
	for bucket in _prof_usec:
		var total: int = int(_prof_usec[bucket])
		var calls: int = int(_prof_calls.get(bucket, 1))
		rows.append([bucket, total, calls, float(total) / float(maxi(calls, 1)),
			int(_prof_max.get(bucket, 0))])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	return rows

# ── ТЗ ОКТЯБРЯ 2026: ПОВЕДЕНИЕ ОТРЯДОВ И ИНТЕРФЕЙС (все — ручки A/B, false = прежнее поведение) ──
## Силуэт бойца сквозь постройку вторым проходом бакета (mm_unit_ghost); ставится при создании бакета, до старта партии
static var unit_ghost: bool = true

## Дорога атаки строится к центру отряда цели (Unit._atk_leg_goal) — отряд огибает рощу одним боком
static var atk_leg_shared: bool = true
## Поводок бойца игрока без ПКМ-замка: за целью не дальше Unit.CHASE_LEASH от точки старта (из строя — от поста)
static var squad_leash: bool = true
## Отряд в [A] сворачивает только на врага в секторе ±60° по ходу (AM_CONE_COS) или в контакте (AM_SIDE_CONTACT)
static var am_march_cone: bool = true
## Attack-Move сносит чужие постройки по ходу (SquadCommander._scan_building)
static var am_buildings: bool = true
## Монахи в [A] не идут на угрозу: встают за спинами, к пациенту подходят с тыльной стороны
static var monk_rear: bool = true
## Бойцы (не рабочие) в клетке леса-стены или скалы выводятся на проходимое порцией ArmyCore.TrappedRows за кадр
static var trap_sweep: bool = true

## Точка приказа в просвете лесной стены (клетка закрыта, маска стволов свободна) выносится, как со скалы (GameManager.nav_pocket)
static var nav_pocket_out: bool = true

## Перевод огня по приказу: стрелок стреляет не позже QUICK_RETARGET_SEC, остаток перезарядки уходит долгом
static var quick_retarget: bool = true
## Приказ группе: каждый отряд в своей строевой разметке, коробки раздвигаются без наложения (_issue_box_move)
static var squad_boxes: bool = true
## Ctrl+N запоминает взаимное расположение отрядов группы (_group_saved_layout)
static var group_layout: bool = true
## Разворот группы Ctrl+N без «крест-накрест» (ТЗ 16.11.2026): фланги схемы остаются на своих сторонах
static var group_turn_mirror: bool = true
## ТЗ 18.11.2026 (письмо 12): группа без номера, идущая приказом в точку, ПОВОРАЧИВАЕТ свою схему к новому курсу (раньше схема переносилась как есть, а отряды разворачивались по курсу — линия вставала ступеньками) и ровняет шеренги отрядов в один фронт; false — перенос как был
static var group_line_align: bool = true
## Золотое свечение отряда при повышении ранга (ТЗ 16.11.2026)
static var vet_gold_glow: bool = true
## «Яростная атака»: откат на отряд и самозапуск на первом ударе в ближнем бою (GameManager.squad_start_rage)
static var rage_cooldown: bool = true
static var rage_auto: bool = true
## «Фаланга» копейщиков встаёт сама, пока отряд в бою (Spearman._phalanx_auto_threat), без [S]
static var phalanx_auto: bool = true
## Тела светлее и с подтоном своей стороны (CorpseRenderer._set_faction_tint); false — серо-бурый ковёр
static var corpse_faction_tint: bool = true
## Палитра кучи тел (CorpseRenderer.CORPSE_PALETTES): 0 обычная, 1 мох (гибрид), 2 степь (итог); в партии — F7. Умолчание = «F7×2, F8×1, F9×3» от прежнего (ТЗ 03.11.2026, пятое письмо)
static var corpse_palette: int = 0
## Тень под кучей тел (CorpseRenderer.CORPSE_SHADOWS): 0 нет, 1 еле заметная, 2-4 промежуточные, 5-7 слабая…плотная; в партии — F8
static var corpse_shadow: int = 4
## Тон тени под телами (CorpseRenderer.CORPSE_SHADOW_TONES): 0 чёрная … 5 алая, размер не меняет; в партии — F10
static var corpse_shadow_red: int = 0
## Курсоры рабочего — инструменты из assets/environment/resources/Tools (киянка, топор, нож, кирка)
static var tool_cursors: bool = true
## Рудник ломается насовсем: 0 запаса, ни дохода, ни захвата — до ремонта рабочими (ТЗ 03.11.2026)
static var mine_breakable: bool = true
## Сочность кучи тел −2…3 (0 — как в палитре); в партии — F9
static var corpse_vivid: int = 3
## Охрана базы красного просыпается от удара по любой постройке в HomeGuard.BASE_ALARM_R от крепости
static var home_guard_buildings: bool = true
## Attack-Move кликом: у каждого отряда своя точка — середина его постов (SquadCommander.attack_move)
static var am_own_dest: bool = true
## Группа Ctrl+N в [A]: центр упёрся — остальные держат фронт строем, а не бегут к угрозе
## ⚠ Менять только по явному ТЗ владельца (разворотов: 1) — выключено 25.10.2026, код оставлен
static var group_line_hold: bool = false
## Глубокий фронт [2]: 2-3 равных эшелона, передний не меньше задних (SelectionManager.deep_row_counts)
## ⚠ Менять только по явному ТЗ владельца (разворотов: 8)
static var deep_even_rows: bool = true
## Воскрешённый встаёт только в рамке живого строя своего отряда, на проходимом (GameManager.raise_spot)
static var raise_in_frame: bool = true
## Запас жизни основных родов войск обеих сторон × TTK_HEALTH_MULT (unit_stats_config.TTK_UNITS)
static var ttk_press: bool = true
## Поздняя орда (после 30-й минуты) плотнее и чаще (spawn_config.LATE_*)
static var goblin_late_surge: bool = true
## Клетка навигации (2 м), закрытая лесом, непроходима целиком для шага, разведения, толчка и предиката (ArmyCore.ForestAt)
static var forest_nav_solid: bool = true
## Инициатива не видит цель сквозь глухой лес: авто-агро, охрана, орда (ТЗ 03.11.2026, письмо 4, п. 5)
static var aggro_forest_los: bool = true
## Глубина сплошного леса по линии взгляда, которая режет видимость, м
static var aggro_forest_run: float = 3.5
## Свободная клетка, с трёх сторон закрытая лесом, при сборке сетки становится лесом (NavFillForestPockets); читается при сборке
static var forest_pocket_fill: bool = true
## Пехотный толчок × INFANTRY_PRESS_MULT (конницы не касается)
static var infantry_press: bool = true
## Коробка отряда в бою (scripts/army/SquadBox): прямоугольник держит место каждого, бьют два передних ряда
## ⚠ Менять только по явному ТЗ владельца (разворотов: 1) — выключено 25.10.2026; qa_box_front включает сам
static var box_front: bool = false
## Натиск коробки: перевес напора по рядам теснит врагов полосы (SquadBox._press)
static var box_press: bool = true
## Зонды отрядов stuck_running / squad_split / order_override_bug (scripts/army/SquadProbes.gd): строки «[ЗОНД …]» и tm_event
static var squad_probes: bool = true
## Подход к постройке — автопилотом ядра «к точке» (Unit._arm_autopilot_building), а не GDScript-автоматом каждый кадр
static var bld_autopilot: bool = true
## Ручная цель гарнизона крыши держится, пока жива и в RoofGarrison.MANUAL_HOLD_K дальностей; вне — башня ждёт
static var tower_strict_target: bool = true
## Такт крыши (RoofGarrison.tick): состав один раз на такт, места из кэша, точка бойца пишется только на смену (05.11.2026, −1 мс кадра на 120 стрелках)
static var roof_fast: bool = true
## forge_config.toggle_ability_of из памяти по роду войск (squad_volley_mode на стрелка в такте; 05.11.2026)
static var forge_toggle_memo: bool = true
## ПКМ по земле с выделенными башнями — огонь по ближайшему врагу у точки (TOWER_POINT_PICK_R), а не точка сбора
static var tower_point_fire: bool = true
## ПКМ по врагу во взведённом [A] — прицельная атака этой цели (снимает Attack-Move)
static var am_click_target: bool = true
## Марш по приказу игрока не прерывается ударом сзади (Unit._march_ignores_blow)
static var player_march_hold: bool = true
## Группа Ctrl+N хранит место каждого бойца и ставит на него без раздвижки коробок (_shape_of / _group_saved_shapes)
static var group_shape_lock: bool = true
## Поводок погони — одно решение на отряд (Unit._end_squad_pursuit): сорвал один — отбой всем, кто гонит тот же отряд
static var leash_whole_squad: bool = true
## Подобранная реликвия сливается со знаменем отряда — один флагшток (GameManager.refresh_squad_banner)
static var relic_merge_banner: bool = true
## Пол сближения своих в бою (ArmyCore.SetAllyFloor): не теснее ALLY_FLOOR_OWN к своему отряду / ALLY_FLOOR_CROSS к чужому
static var ally_floor: bool = true
## Рукопашник у тролля/туши идёт к своему месту на кольце (Unit._ring_note), а не по прямой в спины своих
static var giant_ring: bool = true
## Отрядам у одного гиганта — свои секторы кольца, лишние ждут во второй линии (GameManager.giant_sector, ТЗ 20.11.2026)
static var giant_sectors: bool = false   # В РАБОТЕ: на qa_class_audit/TrollDef эффекта пока нет
## Курсор над интерфейсом — палец, боевой вид только над полем (Main._update_hover_cursor)
static var ui_finger_cursor: bool = true
## Оперение курсора-стрелы по досягаемости: зелёное — выделенные стрелки/башни достают до цели, красное — нет (SelectionManager.selection_reaches)
static var arrow_reach_tint: bool = true
## Двойной клик по казарме/стрелковой выделяет все свои постройки того же типа в кадре, как у башен (SelectionManager._select_buildings_on_screen)
static var bld_double_click: bool = true
## Открытое окно кузницы перерисовывается по сигналу GameManager.research_finished: изученный узел зеленеет и следующий из очереди показывает полосу без перезахода (HUD._on_research_finished)
static var forge_live_refresh: bool = true
## Численность выделения тикает вживую по сигналу GameManager.squad_members_changed: бейдж портрета, карточки отрядов, полоса родов, строка «Отрядов» (HUD._refresh_live_counts)
static var hud_live_counts: bool = true
## Засыпающий боец пишет своё состояние в строку ядра (Unit.set_dormant): спящая охрана не числится «бегущей на месте» 40 минут
static var dormant_state_sync: bool = true
## После сдачи вызволения авто-агро GIVEUP_MEMORY_MS не берёт цель, к которой надо идти (Unit._check_auto_aggro): без этого цикл «лес → сдача → новая цель за лесом»
static var giveup_aggro_hold: bool = true
## Переполненный буфер событий телеметрии сначала режет старейшую половину самого частого вида, а не всё подряд (GameManager.tm_event)
static var tm_trim_by_kind: bool = true
## Массовое лечение монаха не включается узлом 2d и не быстрее MONK_MASS_FULL_SEC на отряд (Monk.aoe_active / _care_squad)
static var monk_mass_gate: bool = true

## Засыпающий на ходу сперва встаёт (Unit.set_dormant), иначе застывал в MOVING с лентой ходьбы
static var dormant_halt: bool = true
## Сон стоящего отряда проверяет ЖИВОЕ состояние бойца, а не копию ядра (GameManager._squad_sleep_decide_rows)
static var sleep_live_state: bool = true
## Сплочённость не считает «на посту» бойца, чей пост сам дальше зоны от медианы отряда (GameManager._cohesion_guard)
static var cohesion_post_zone: bool = true
## Смыкание стоящего строя видит разъехавшиеся посты (GameManager._posts_scattered)
static var reform_post_scatter: bool = true
## Боец дальше NAV_LAT_MAX от центра отряда обходит препятствие своей дорогой, а не отрядной (GameManager.squad_leg)
static var straggler_own_leg: bool = true

## Поздние рейды орды каждые 4-5 мин после 30:00 и ступень «после часа» (spawn_config.LATE_RAID_* / HOUR_*)
static var goblin_late_raids: bool = true
## Бездельный отряд волны у базы игрока сносит постройку в GOBLIN_BASE_RAZE_R и не уходит домой, пока есть что сносить (GoblinAI._raze_near_base)
static var goblin_base_raze: bool = true
## Туша бьёт постройку: удар × BIG_BUILDING_DMG_MULT (свип накрывает только бойцов)
static var big_bld_damage: bool = true
## Рейд/штурм бьёт чужого без отряда (монах, одиночка) сам, а не стоит (GoblinFortressAssaultEvent._engage)
static var raid_lone_foe: bool = true
## У башни одна кнопка гарнизона («Выпустить»), кнопки одного размера (HUD.TOWER_BTN_SIZE)
static var tower_one_garrison_btn: bool = true

## Значки «+» и круг ауры каждый кадр идут за НАРИСОВАННОЙ точкой якоря (RelicManager._follow_aura_view); false — логический центр раз в 0.15 с
static var aura_follow_draw: bool = true
## Круги ауры и башни без теста глубины — холм их не режет
static var aura_ring_no_depth: bool = true
## Неполная последняя шеренга строя встаёт по центру (SquadFormation.centred_tail, GameManager._default_block_slots)
static var formation_centred_tail: bool = true
## ТЗ 11.11.2026: неполная последняя шеренга, которой не хватает немногих (SquadFormation.tail_spread), растягивается на всю ширину строя — отряд остаётся прямоугольником без огрызка; false — только по центру
static var formation_stretch_tail: bool = true
## ТЗ 11.11.2026: стоящий в «Защите» ждёт такт агро в ядре, как «Вольно» (GDScript-тик раз в 0.5-2 с, а не каждый кадр, пока рядом враг); закрывающий брешь тикает как прежде; false — каждый кадр
static var hold_idle_wait: bool = true
## Суровая сплочённость: дерущийся дальше COHESION_FIGHT_ZONES зон от отряда бросает бой и возвращается (_cohesion_guard)
static var cohesion_strict: bool = true

## Красный ИИ (ТЗ 27.10.2026, разд. 2 и 4): новобранцы распределяются ЦЕЛЫМИ отрядами реестра, огрызок меньше половины штата вливается в неполную группу рядом (EnemyAI._regroup)
static var ai_regroup_whole: bool = true
## Отряд ниже RETREAT_REFILL_STRENGTH без противника рядом идёт в замок лечиться и пополняться (EnemyAI._try_retreat)
static var ai_refill_home: bool = true
## Штурм красного — с ASSAULT_READY_FRACTION суммарного лимита отрядов, а не «все рода до последнего» (EnemyAI.army_ready)
static var ai_assault_fraction: bool = true
## Отряд волны, ушедший вперёд центра дальше WAVE_LEAD_MAX и не в бою, ждёт остальных (EnemyAI._command_squads)
static var ai_wave_hold: bool = true
## Места отрядов одного рода в волне красного разводятся по фронту не теснее шага ряда — при 6-8 отрядах рода фланговый сдвиг тактики клал соседей друг на друга (EnemyAI._despread_plan)
static var ai_wave_despread: bool = true
## Охрана крепости засыпает, только когда КАЖДЫЙ боец у своего места поста (HOME_GUARD_GATHER_R), отставшим — приказ на место; иначе по центру и спящие кучи в 15 м (HomeGuard._process_timed)
static var guard_sleep_gathered: bool = true
## Отряд реестра, в котором ещё никого не было (full == 0), геттер squad_members не распускает: бараки заводят запись до спавна, и такт ИИ между ними оставлял всю партию без отряда (GameManager.squad_members)
static var squad_keep_unborn: bool = true
## Разбор партии 29.10.2026: монах не поднимает павшего в отряд, у которого живых уже штат (squad_has_room) — крепость пополняла до 60, монахи добавляли тела с поля, отряд выходил 67-72 из 60
static var raise_squad_cap: bool = true
## ТЗ 29.10.2026: вектор бегства в панике — прочь от врагов вокруг отряда (скан сетки), без врагов — к своей крепости/хижине; false — прежний кэш курса копейщиков и «от центра карты» (гоблины у базы игрока бежали вперёд сквозь строй)
static var panic_away_enemy: bool = true

## Кузница гоблинов (ТЗ 28.10.2026): вожак орды копит дерево/золото, закладывает кузницу и заказывает исследования (GoblinForgeAI); false — орда кузницу не строит (само здание и древо работают)
static var goblin_forge: bool = true

## [A] из стойки ЗАЩИТА (ТЗ 28.10.2026, пятое письмо): прежняя стойка отряда хранится в записи режима и возвращается при снятии [A] — прибытие или любой приказ игрока (SquadCommander._register_am / cancel_squad); false — отряд остаётся в «атаке», как прежде
static var am_stance_restore: bool = true

## Группа [A] идёт одной дорогой: нить A* строится от центра ГРУППЫ клика к точке, у отряда своя только последняя точка (GameManager.squad_leg, am_group_of/am_group_centre); false — дорога на каждый отряд от его центра (фланги уходили в разные проходы стены)
static var am_group_route: bool = true

## Стрелки под [A] не получают приказ атаки по цели за дальностью: отряд подходит на 0.8 дальности строем (SquadCommander._tick_squad, ветка прямого скана); false — приказ атаки сразу, цель за дальностью стрелок бросал и замирал
static var am_archer_standoff: bool = true

## Курсор режима [A]: стрела, когда выделены одни стрелки (SelectionManager._apply_attack_cursor); false — всегда скрещённые мечи
static var am_ranged_cursor: bool = true

## Валидатор прибытия отряда (ТЗ 28.10.2026, вечер): доля отряда в 1 м от своих ячеек → отряд прибыл, упёршийся в тела в допуске встаёт в покой одним проходом, без таймеров (GameManager.squad_note_zone, Unit.settle_in_zone)
static var squad_arrive_validate: bool = true
## ТЗ 29.10.2026, п. 3: паникующий проходит сквозь тела и не перехватывается
static var panic_pass: bool = true
## ТЗ 29.10.2026, п. 5: натиск фаланги — отрядные синхронные рывки в замесе
static var phalanx_shove: bool = true
## ТЗ 29.10.2026, п. 4: [A] — запомненный враг проходит сектор марша, бегущий
## в панике не разворачивает отряд (откат за остатком волны)
static var am_cone_memory: bool = true
## ТЗ 04.11.2026: отряд [A], обогнавший бой своей группы (бой позади по ходу марша, в габарите группы), разворачивается к своим (SquadCommander._rear_fight); false — сектор марша отсекает
static var am_rear_assist: bool = true
## ТЗ 04.11.2026: стрелок [A] в ATTACKING, чья цель за дальностью, тоже подтягивается на 0.8 дальности (SquadCommander._archers_close_in); false — ATTACKING пропускается целиком
static var am_archer_reach_fix: bool = true
## ТЗ 05.11.2026 (п. 2а): сторож застоя [A] — отряд не в бою, центр 4 с не приближается к точке, половина стоит — марш заново к исходной точке (SquadCommander._stall_check); false — марш переиздавался только «потерянным»
static var am_stall_resume: bool = true
## ТЗ 05.11.2026 (п. 2а): отряд [A], дошедший и ушедший в бой за соседей, после боя возвращается к своей точке, если она ВПЕРЕДИ по курсу приказа дальше 6 м (SquadCommander._short_of_dest); точка позади — строится по месту боя, как прежде; false — всегда по месту боя
static var am_return_forward: bool = true
## ТЗ 05.11.2026 (п. 2б): отряд стрелков [A] в бою, у которого скан от медианы врага не видит (разорван на кучи), подтягивает не достающих к цели стреляющего (SquadCommander._engaged_foe → _archers_close_in); false — вторая куча стоит
static var am_archer_regroup: bool = true
## ТЗ 30.10.2026 (скриншот 01:29): пара раскладки фронта (front_pairs) берётся, только если она рядом с найденным врагом или не дальше его и в секторе марша; иначе — отряд самого врага (крайние отряды уходили к дальней волне сбоку)
static var am_front_guard: bool = true
## Опыт держит строй: жребий паники × (1 − vet_panic_resist(ранг)) (ТЗ 30.10.2026)
static var vet_panic_resist: bool = true
## Легенда при половине штата уходит в крепость восстановиться (ТЗ 30.10.2026)
static var legend_retreat: bool = true
## Знамя Свинобосса за спиной, а не в точке тела (ТЗ 30.10.2026)
static var boss_banner_back: bool = true
## Окно «Красный игрок разбит» с «Продолжить», пока орда жива (ТЗ 30.10.2026)
static var red_defeat_modal: bool = true
## ── ТЗ 30.10.2026, интерфейс и карта ──
## Мягкая тень у основания построек
static var building_shadow: bool = true
## Тень строго под центром фигуры: у живых — эллипс по корпусу ленты (shadow_table), у тел — под центром рисунка без сдвига к камере
static var shadow_centre: bool = true
## Плотная куча золота (GOLD_LAYOUTS) вместо общих шаблонов куч
static var gold_dense_heap: bool = true
## Ступенчатая разблокировка построек рабочего: крепость → овцеферма/дом/склад → всё (ТЗ 05.11.2026)
static var build_unlock: bool = true
## Овцеферма игрока строится рабочими (площадка), а не встаёт сразу
static var pen_construct: bool = true
## Панель рабочего сеткой в три колонки, без подписи
static var worker_grid_panel: bool = true
## Панель постройки: ряд кнопок резервирует место по ФАКТИЧЕСКОМУ числу кнопок — справа отступ как слева (ТЗ 03.11.2026)
static var panel_tight_right: bool = true
## Панель рабочего: портрет ячейкой в правом верхнем углу сетки (общий фон), «В замок» в стиле колокола
static var worker_panel_restyle: bool = true
## Панель армии: без строки «Отрядов: N — M», на портрете число отрядов
static var army_count_badge: bool = true
## Рабочие в смешанном выделении — своя группа в полосе родов
static var mixed_worker_group: bool = true
## Экономика красного v2: рынок, загоны, склады, кузница вне очереди строек (ТЗ 30.10.2026)
static var ai_eco_v2: bool = true
## Красный ИИ: перегруппировка после боя, корпус по сигналу, клещи штурма, опорные точки (ТЗ 30.10.2026)
static var ai_regroup: bool = true
static var ai_corps: bool = true
static var ai_pincer: bool = true
static var ai_strongpoint: bool = true
## Красный ИИ: вторая и третья крепости у золотых рудников с вышками, укреплением и баллистами (ТЗ 05.11.2026, п. 7)
static var ai_multi_castle: bool = true
## ТЗ 29.10.2026: замок цели игрока после истребления отряда-цели переходит на соседний вражеский отряд
static var lock_chain_squad: bool = true
## ТЗ 29.10.2026, знамёна: штандарт за общий опыт — свойство отряда (ранг не поднимает, один на отряд,
## дальше улучшение до STANDARD_MAX_LEVEL, носитель передаёт соседу), бордовый поверх золота легенды
static var standard_squad: bool = true
## ТЗ 29.10.2026: у орды престиж легенды — шевроны на рваном штандарте (знак без прибавок)
static var goblin_legend_marks: bool = true
## Шаг на последнем отрезке не длиннее остатка пути до точки приказа (перелёт при редком такте, 29.10.2026)
static var step_clamp: bool = true

## Монахи одного отряда без узлов массового лечения делят ОДНОГО пациента (Monk._care_squad): отряд монахов лечит по одному, а не по бойцу на монаха; false — каждый монах ведёт своего
static var monk_squad_focus: bool = true

## Большая армия ест дороже (ТЗ 28.10.2026, блок 2): сверх unit_stats_config.FOOD_UPKEEP_BIG_ARMY_HEADS голов ставка на голову растёт (food_upkeep_mult, GameManager._sweep_food, economy_model); false — линейно, как прежде
static var food_big_army: bool = true
## Ветка «выход мяса» кузницы (bonus_meat_pct) растит кусок за ходку фермера (Worker.meat_yield_mult); false — узлы изучаются, но кусок базовый
static var meat_yield_bonus: bool = true
## Улучшения склада (ТЗ 04.11.2026) — +доля ГРУЗА ходки (Worker.carry_capacity), а не темпа цикла; false — прежний темп цикла
static var eco_carry: bool = true
## Склад/загон — множитель ЭФФЕКТИВНОСТИ РАБОЧЕГО ПРИ СДАЧЕ (ТЗ 05.11.2026, п. 2; Worker.eco_deposit_mult): груз = база × кузница, сданное × склад, доход рудника × склад; false — множитель к грузу, как 04.11 (действует при eco_carry)
static var eco_deposit: bool = true
## Темп найма в бараках/стрелковой (ТЗ 04.11.2026, 05.11.2026): ступени train_* режут ВРЕМЯ найма (−20…−70 %), цена не растёт; false — прежний найм
static var train_upgrades: bool = true
## Кнопка «В замок» — в стиле колокола справа от портрета (ТЗ 04.11.2026): у рабочих (портрет слева сверху, крупнее; в сетке только постройки) и у боевых отрядов (как [F1]); false — дверь в сетке рабочего, как 03.11
static var side_door: bool = true
## «В замок» — в правом верхнем углу панели, на месте колокола крепости (ТЗ 13.11.2026), у рабочих и всех боевых отрядов; false — справа от портрета, как 04.11
static var side_door_corner: bool = true
## Строители готового загона игрока сами встают на него фермерами до вместимости (ТЗ 02.11.2026, ConstructionSite._complete)
static var pen_auto_hire: bool = true
## Узлы «темп исследований» (bonus_research_pct) ускоряют таймер Кузницы на всех вкладках (Smithy.research_speed_mult); false — секунда за секунду
static var forge_research_speed: bool = true

## «Последний выживший» (узел 3c пехоты, ТЗ 28.10.2026): последний боец выбитого отряда с шансом LAST_STAND_CHANCE уцелевает призраком — чужие его не видят, он уходит в крепость лечиться и выходит с отрядом, пополненным до штата (Unit._try_last_stand, ArmyCore.FGhost); false — последний гибнет всегда
static var last_stand: bool = true

## Сток эндгейма кузницы (ТЗ 28.10.2026, п. 2): ряды 3-5 дороже в forge_config.ROW_SINK_MULT раз по весам SINK_RES_WEIGHT; false — прежние цены рядов
static var forge_endgame_sink: bool = true

## ТЗ 31.10.2026: под ручным замком игрока поводок погони меряется от точки ПРИКАЗА (Unit.LOCK_CHASE_MAX), а «цель ушла из виду» замок не снимает, пока цель в этом радиусе; false — прежние 7 м от касания и порог _lock_sight_range
static var lock_chase: bool = true
## ТЗ 31.10.2026: Свинобосс в бегстве пробивает строй — чужие на пути к базе → рывок насквозь курсом бегства (PigBoss._tick_flee_break), между рывками тело идёт сквозь тела; false — бегство обычным ходом
static var boss_flee_break: bool = true
## ТЗ 02.11.2026: Свинобосс «Hit & Run» — таран насквозь, 2-3 точки в глубине, отход от стрелков
static var boss_hit_run: bool = true
## ТЗ 02.11.2026: урон всех атак Свинобосса ×BOSS_DMG_MULT
static var boss_dmg_x2: bool = true
## ТЗ 02.11.2026: отряд Свинобосса вне такта морали — ни паники, ни отхода по морали
static var boss_iron_morale: bool = true
## ТЗ 02.11.2026: чёрный ящик партии — строка в секунду с flush (scripts/BlackBox.gd)
static var black_box: bool = true
## ТЗ 31.10.2026 (армия в [A] идёт назад): пока отряд в [A] не дошёл, смыкание рядов (squad_close_ranks из выхода из боя, потерь и обхода _sweep_reform) его не трогает — строй собирает марш командира к местам у точки (_march_to_slots); иначе смыкание центрировало разметку по месту стычки и передние шли назад; false — прежнее
static var am_no_reform: bool = true
## ТЗ 31.10.2026: монахи одного отряда не расходятся друг от друга (Monk._tick_spacing) — их держит строй отряда; расстановка спорила со смыканием, монахи ходили туда-обратно; false — прежнее
static var monk_spacing_own_squad: bool = true
## ТЗ 31.10.2026: места строя раздаются ПО РЯДАМ (SquadFormation.rank_pairs: передние по курсу — в передние шеренги, в шеренге по порядку поперёк курса) — в смыкании и в марше [A] к местам у точки; false — жадно «место по порядку → ближайший» (крест-накрест, бойцы шли назад сквозь своих)
static var rank_match: bool = true
## ТЗ 31.10.2026: смыкание после боя ставит переднюю шеренгу у передних бойцов по курсу (GameManager._slots_recentered, REFORM_FRONT_Q), хвост подтягивается вперёд; false — разметка по центру масс, передние идут назад
static var reform_front_anchor: bool = true
## ТЗ 31.10.2026: обрыв поводка погони отряда игрока (Unit._leash_check) — к своему отряду: пост рядом с центром отряда — на пост, гнался весь отряд — встать на месте, строй собирает смыкание по месту; false — возврат к якорю/посту (ход назад через поле)
static var leash_hold_here: bool = true
## ТЗ 31.10.2026 (вечер, «догнал, уничтожил — собрался в строй»): пост, поставленный концом боя «где стою» (Unit._hold_loose: цель выбита/ушла, поводок, тупик), — «не в строю»; обход _sweep_reform смыкает такой отряд по месту, отряд без разметки получает её; false — пост «где стою» считался строем, разбросанные стояли
static var idle_form_up: bool = true
## ТЗ 31.10.2026 (знамёна по сторонам): знамя красного ИИ — красное поле с теми же лычками (BannerArt.side_of), знамя Свинобосса — зелёные язычки орды; false — все люди под синим, босс под синей шкалой
static var faction_banners: bool = true
## ТЗ 31.10.2026: клик по знамени над отрядом выбирает отряд (SelectionManager._banner_squad_at) — свой выделяется, чужой открывает разведку; false — знамя не кликается
static var banner_click: bool = true
## Клик по знамени ловит только полотнище (по непрозрачным точкам холста), а не верхние 60 % квада во всю ширину
static var banner_click_cloth: bool = true
## Картинки панели (значки приёмов, иконки построек, портреты) держатся в памяти: без этого каждое выделение читало их с диска заново (рывок 45-80 мс на клик)
static var ui_tex_keep: bool = true
## Приказ игрока у кромки воды: строй ложится целиком на свой берег (центр отходит от русла), а не раздаётся поштучно по обоим берегам
static var order_bank_fit: bool = true
## Общий фокус отряда не перебивает ход игрока: приказ проверяется у всех бойцов, а не у первого живого
static var focus_order_all: bool = true
## ТЗ 31.10.2026: овцеферма — клик по своей овце открывает её ферму, без выделения наведение на построенную ферму даёт палец и мягкую подсветку (Building.set_hover_glow); false — клик по овце выделяет овцу, наведения нет
static var pen_hover: bool = true
## ТЗ 31.10.2026: рабочие по своему золотому руднику — курсор кирка, рудник мигает (flash_accept), реплика «Go/Come on» (AudioManager «worker_gold»); false — палец и без отклика
static var mine_confirm: bool = true
## ТЗ 31.10.2026: орда входит на карту из-за кромки вне обзора игрока и маршем идёт к точке спавна
static var horde_edge_entry: bool = true
## ТЗ 31.10.2026: задний ряд без врага в длине оружия не обтекает своего впереди ближе ALLY_QUEUE_GAP — ждёт очереди
static var ally_queue: bool = true
## ТЗ 31.10.2026: ряды за спиной бойца прибавляют напор толчка (и упор у толкаемого)
static var rank_push: bool = false
## ТЗ 31.10.2026: пол сближения атакующих со своими 0.48 м (почти строевой шаг) вместо 0.333 — армии не сжимаются в кисель на подходе
static var ally_floor_wide: bool = true
## ТЗ 31.10.2026: волна орды идёт привалами (выход с базы, подступ к броду, за бродом) — сбор, строй, скан передовых (WaveMarch)
static var wave_stages: bool = true
## ТЗ 03.11.2026, п. 4: враг за рекой до перехода брода не разворачивает волну на своём берегу — переход, сбор за бродом, затем скан и бой
static var wave_ford_cross: bool = true
## ТЗ 31.10.2026: собравшийся на привале отряд спит до следующего этапа (удар будит)
static var wave_halt_sleep: bool = true
## ТЗ 31.10.2026: застрявшие и не собравшиеся на привале — строкой «[ВОЛНА …]» в лог и tm_event
static var wave_march_log: bool = true
## ТЗ 31.10.2026: волна вступает в бой дозами — 1-2 отряда на чужой отряд от центра, резерв, фланг, замена просевших, конница в брешь (WaveFeed)
static var wave_feed: bool = true
## ── ПНИ (ТЗ 31.10.2026, scripts/goblin/LairDirector.gd) ──
## Левобережный пень — в секцию у кромки, за ним золото и камень; зеркальный пень на правом берегу
static var lair_layout_v2: bool = true
## Охрана пня ×3: стражи, стартовая стая, потолки гноллов
static var lair_guard_x3: bool = true
## Гноллы и тролли пня выходят из самого пня, а не из-за кромки
static var lair_spawn_at_lair: bool = true
## Правобережные пни шлют к броду 3 тролля и 3 отряда гноллов (раз в 7 / 10 мин) держать пятак
static var lair_ford_sorties: bool = true
## Снесённый игроком пень: «дзынь», слиток «+5000» над пнём, камера к пню, золото на счёт
static var lair_reward: bool = true
## Пень оживает через 30 мин: внутри 7 троллей и 20 отрядов гноллов, вываливаются по одному в секунду при ударе
static var lair_revive: bool = true
## Гноллы не отступают: ни отхода после броска, ни кайта, ни бегства в пень
static var gnoll_no_retreat: bool = true
## ── МЕЧНИКИ И «ВОЛЬНО» (ТЗ 31.10.2026, второе письмо) ──
## Щит мечника не поднят постоянно: только под обстрелом (стрелы и кости гноллов −70 %),
## в стойке «Защита» и на последних метрах рывка
static var warrior_shield_dynamic: bool = true
## В рукопашной мечник между ударами под щитом (−50 %), после серии ударов открыт
static var warrior_melee_guard: bool = true
## ТЗ 26.11.2026: щит поднимает только ПОЛУЧЕННЫЙ урон (стрела, удар), без урона опущен — и в «Защите», и в «Ярости»
static var warrior_shield_on_hit: bool = true
## «Стена щитов» в «Защите»: −80 % и стрел, и стали, удары втрое реже
static var warrior_shield_wall: bool = true
## «Стена щитов» смыкает ряды: разметка мечников в «Защите» сжимается к передней
## шеренге до WALL_SPACING/WALL_DEPTH, выход из «Защиты» разжимает обратно
static var warrior_wall_tight: bool = true
## ── ТОЛЧОК МАССОЙ (ТЗ 31.10.2026, «главная мысль») ──
## Толчок по отряду × соотношение сил вокруг него (отряды чужой стороны против
## своих в MASS_R, каждый с весом живые/штат): кулак сносит одиночку, 1 на 1 —
## паритет, строй в три отряда вглубь конница не сдвинет
static var mass_push: bool = true
## Лента фронта (проект 27.11.2026), этапы 0-1: ядро 4 раза в секунду считает фронт отряда (точка, нормаль, полуширина) и пояс каждой строки — удар / подпор / резерв. ТОЛЬКО расчёт: бой и шаг его не читают
static var front_band: bool = false
## Отладочная отрисовка ленты (F6 в партии): линия фронта и точки поясов — жёлтый удар, оранжевый подпор, зелёный резерв
static var front_band_debug: bool = false
## Лента фронта, этап 2: рукопашный в подпоре/резерве к цели не идёт — стоит на своём месте за фронтом (ждёт в ядре), следует за фронтом, когда тот ушёл вперёд; будят смена пояса на «удар», чужой в длине руки, цель в досягаемости. Включает и расчёт front_band
static var front_band_hold: bool = true
## Лента фронта, этап 3: вес глубины — толчок удара переднего и вес отряда в узле свалки растут с глубиной колонны за ним (свои задние ряды и отряды резерва в цепочке). Действует только вместе с front_band_hold
static var front_band_press: bool = true
## Резерв ленты фронта в русле (брод) не удерживается — идёт дальше
static var front_band_ford_free: bool = true
## Этап 4: удержанный в ядре резерв не считает разведение тел
static var front_band_skip_sep: bool = true
## Зонду: цена GDScript-тика бойцов по поясам ленты (работает внутри tag_meter)
static var _band_us: PackedInt64Array = PackedInt64Array([0, 0, 0, 0])
static var _band_n: PackedInt64Array = PackedInt64Array([0, 0, 0, 0])
static func band_reset() -> void:
	_band_us.fill(0); _band_n.fill(0)
## Первые MASS_IMPACT_SEC контакта отряда толчок сильнее (удар с разгона)
static var mass_impact: bool = true
## ── MASS-PUSH (ТЗ 10.11.2026): вес отряда — головы × unit_stats_config.PUSH_WEIGHT, а не «живые/штат» ──
static var mass_weight_heads: bool = true
## Снос фронта: отряд, вокруг которого чужой массы больше своей в MASS_DRIFT_FROM раз, едет прочь от центра чужой массы (ядро MassDriftApply), разметка едет с ним
static var mass_drift: bool = true
## ── ПЛОТНОСТЬ ОРДЫ (ТЗ 31.10.2026, «главная мысль») ──
## Толпа орды плотнее (HORDE_DENSE_SPREAD вместо HORDE_SPREAD), туши — шире
## (BIG_WIDE_MULT к шагу их толпы)
static var horde_dense: bool = true
## Волна штурма красного ИИ идёт привалами (выход, подступ к броду, за бродом)
## всем боевым порядком и ждёт отставших (scripts/ai/RedMarch.gd)
static var ai_wave_stages: bool = true
## Свинобосс синхронно с дозами: вскрывает оборону — бьёт центральный чужой
## отряд (до BOSS_OPEN_MAX подряд), дозы идут туда же; пока идёт подача, его
## мозг не перехватывает отряды волны
static var boss_wave_sync: bool = true
## Поход пня к броду идёт привалом: тролли и гноллы сперва собираются у
## подступа к броду (LairDirector, числа HALT_* общие с ордой), ждут всех, затем
## на пятак; чужие ближе CONTACT_R — привал снят
static var lair_sortie_march: bool = true
## Подтягивание задних рядов в бою ведёт ядро арендой (Unit._arm_pullup):
## без стража «чужой рядом», с поводком по бойцу, до выхода цели из окна
static var pullup_core: bool = true
## Подтягивающийся (цель за дальностью) раз в AGGRO_INTERVAL_HOT ищет чужого
## в длине своего оружия и бьёт его, а не только при упоре шага в чужое тело
## (ТЗ 03.11.2026, п. 5: «стоят колом перед врагом»; зонд qa_melee_freeze)
static var pull_blocker_scan: bool = true
## Перехват заслона: тело, в которое упёрся шаг, — от ядра (ArmyCore._contactRow), плановый скан на подходе не идёт при чистом коридоре отряда (09.11.2026)
static var contact_row: bool = true
## Раз в столько окон шардов строка подтягивания ядра отдаётся автомату
## GDScript, чтобы скан заслона дошёл и до неё (0 — никогда)
static var pull_rescan: int = 6
## Выбор цели отряда по чужому отряду (squad_attack_squad): цикл «свой × чужие» считает ядро (ArmyCore.PickFoe)
static var sas_core: bool = true
## Пакетный шаг отсеивает далёких гигантов по снимку точек, не обходя всех на каждый скан тел
static var giant_cull: bool = true
## Боец в покое (IDLE) снимает флаг бега: бегущему авто-агро не положено,
## а в покой ведёт не только прибытие (гибель цели всадника на заходе)
static var idle_sprint_clear: bool = true
## Пробег разгона конницы копит ядро на время аренды подтягивания: всадник в
## разгоне и с потраченным натиском не входит в автомат каждый такт
static var charge_core: bool = true
## Страж «чужой рядом» у автопилота подхода — раз в 20 физтактов (3 Гц)
## вместо 12 (5 Гц); подтягивание (pullup_core) стража не имеет вовсе
static var guard_3hz: bool = true
## Марш идущих (MOVING) ведёт ядро арендой (Unit._arm_march): GDScript-автомат
## входит у угла маршрута, у конца пути, по упору, стражу и ближайшему таймеру
static var march_core: bool = true
## ТЗ 11.11.2026, письмо 8: роды «со своими часами» (лучник, катапульта, туша) под арендой марша не входят в GDScript до срока своих часов (Unit.march_clock_due); false — шаг ведёт ядро, но вход каждый такт остаётся
static var march_core_all: bool = true
## ТЗ 11.11.2026: аренда марша держит бойца и на отрезке ДО ВХОДА В БРОД (раньше там был запрет, и идущий к реке входил в GDScript каждый тик); «вход пройден по ходу / уже у русла» стережёт ядро (ArmyCore.AutopilotMarchFord); false — прежний запрет
static var march_core_ford: bool = true
## Смыкание рядов (squad_close_ranks) не трогает СПЯЩИЙ отряд: command_move спящему ставил MOVING при снятом тике — бег на месте до пробуждения (зонд qa_crash1101/Dorm: 220-1094 бойцов)
static var reform_skip_dormant: bool = true
## «Вольно» ([C]): копейщики и мечники агрятся ОТРЯДОМ на отряд, а не поодиночке
static var ease_squad_engage: bool = true
## Авто-агро отрядом (27.11.2026): рукопашный вне SquadFocus/«вольно» (конница) заметил чужого — целью для всех становится чужой отряд (squad_attack_squad forced, без замка игрока), раз в AGGRO_SQ_CD_MS
static var aggro_whole_squad: bool = true
## Свиновсадник без охоты берёт поводок погони конницы базы (два рубежа разгона), а не пехотные 7 м
static var rider_cav_leash: bool = true
## Рывок перед столкновением: за EASE_RUSH_DIST до цели шаг ×EASE_RUSH_MULT
static var ease_rush: bool = true
## ТЗ 02.11.2026: рывок и по приказу атаки отряду «вольно» (не только по авто-агро)
static var ease_rush_order: bool = true
## ТЗ 02.11.2026 (замирания/«стеночка»): передние ряды рукопашных в стойке «attack», достав цель, вжимаются в чужой строй до Unit.MIX_DIST узким телом (билет прохода) — ряды смешиваются; false — встают на длине оружия
static var ease_melee_mix: bool = true
## ТЗ 02.11.2026 (замирания): пустой ответ кэша цели отряда (скан знаменосца) — боец ищет сам; без этого фланг стоял столбом под ударами; false — прежнее
static var squad_cache_null_own: bool = true
## ТЗ 02.11.2026: очередь задних рядов (ally_queue) держит только тех, кому до цели ≤ дальности + столько метров; дальше идут в обход своих; 0 — прежнее (очередь без предела)
static var ally_queue_depth: float = 3.0
## ТЗ 02.11.2026: атакующий, упёршийся в своего ровно по курсу (пол сближения гасит шаг целиком), обходит его по касательной долей шага; 0 — прежнее (стоит)
static var ally_detour: float = 0.8
## ТЗ 11.11.2026 («красные стоят и не бьют»): свой, который сам ещё подходит к цели, для пола сближения и очереди не стена — к нему узкий пол 4r/3; куча, сходящаяся к одной цели, запирала сама себя широким полом 0.48 (ArmyCore.SetAllyFlow); false — прежнее
static var ally_flow: bool = true
## ТЗ 11.11.2026: снос массой (mass_drift) и удержание сносимого включаются, когда в чужие тела упёрлась эта ДОЛЯ живых отряда, а не один боец (GameManager._squad_pressed); 0 — прежнее «хоть один»
static var mass_press_frac: float = 0.0
## ТЗ 11.11.2026: «сносимый массой не шагает навстречу» держит только линию контакта (упёрся или цель не дальше длины оружия + GameManager.MASS_HOLD_FRONT_M), а не весь отряд; ВЫКЛЮЧЕНА по замеру 12.11 (снос фронта в qa_mass_push нестабилен, 1.0-4.4 м против 4.6-7.4), жалобу письма 6 закрывает mass_standing_no_push; false — удержание на весь отряд
static var mass_hold_front: bool = false
## ТЗ 11.11.2026, письмо 6: отряд, стоящий в «Защите», в перевес массы для сноса не входит (снос — напор наступающего); false — давит и стоящий
static var mass_standing_no_push: bool = true
## ТЗ 11.11.2026: поводок погони сорвал преследование — боец с незаконченным приказом марша продолжает марш, а не встаёт «где стою» (Unit._process_attack, _end_squad_pursuit); false — прежнее
static var leash_resume_march: bool = true
## ТЗ 02.11.2026 («перетасовка» красного): отряд ИИ, стоящий у точки плана без врага рядом, приказ не переиздаёт — раскладки ИИ и смыкания рядов разные и гоняли строй по кругу; false — прежнее
static var ai_settled_hold: bool = true
## ТЗ 02.11.2026: место в строю ИИ — по положению бойца (_slot_order), а не по номеру в списке; номер сдвигался с каждой потерей, и переприказ гонял весь блок меняться местами; false — прежнее
static var ai_slot_stable: bool = true
## Строй ИИ целиком на открытом месте: центр отряда сдвигается из лесного языка, места в лесу — на сушу (GameManager.squad_fit_open, ТЗ 03.11.2026, пятое письмо)
static var ai_fit_forest: bool = true
## ТЗ 04.11.2026 («красный дёргает отряды каждую секунду»): план отряда ИИ той же роли переиздаётся, только если точка ушла дальше AI_REISSUE_EPS_M и не чаще AI_REISSUE_MIN_SEC; смена роли — не чаще AI_ROLE_DWELL_SEC (отход и угроза — сразу); бойцу, уже идущему к своему месту или бьющему тот же отряд, приказ не повторяется; false — прежнее
static var ai_reissue_damp: bool = true
## ТЗ 04.11.2026: повторное смыкание отряда вскоре после прошлого удваивает остывание (GameManager.RESHUFFLE_BACKOFF_MAX_MS) — «бой → смыкание → авто-агро → бой» гонял строй; false — прежние 0.9 с
static var reform_backoff: bool = true
## ТЗ 04.11.2026: неудача смыкания судится окном 3 с + потолок остывания, если боя между ними не было (иначе REFORM_GIVEUP не срабатывал при reform_backoff)
static var reform_fail_span: bool = true
## ТЗ 04.11.2026 (FPS): вписывание строя красного в лес (squad_fit_open) кэшируется на отряд по центру/курсу/габариту
static var ai_fit_cache: bool = true
## ТЗ 04.11.2026: гноллы патрулируют стаей — шаг обхода считает вожак, стая идёт за ним, каждый на своё место; false — прежнее (каждый сам, раз в 7 с)
static var gnoll_pack_patrol: bool = true
## ТЗ 04.11.2026: разорванный отряд в бою не замирает — бойцы без цели вдали от своих дерущихся получают цель из того же чужого отряда (GameManager._sweep_join_fight); false — прежнее
static var squad_join_fight: bool = true
## ТЗ 04.11.2026 (скриншот 6): общий скан цели бойца (добор, радар стрелков, заслон), ответ на дальний обстрел и поиск гнолла не берут цель за глухим лесом (GameManager.forest_between, полоса aggro_forest_run); false — только авто-агро, как 03.11
static var forest_scan_los: bool = true
## ТЗ 23.11.2026 (лучники молчат у леса): лучший кандидат скана за глухим лесом — берётся ближайший видимый из 3 ближайших бойцов и ближайшего каждого отряда (до 8 проверок леса, Unit._nearest_visible_enemy), а не «никого»; стрелок, чей ответ отряда за лесом, ищет сам; false — прежнее
static var forest_los_next: bool = true
## ТЗ 23.11.2026: стрелок под замком, чья цель ушла за дальность, бьёт нефорсированно ближайшего в своей дальности из тех, кто идёт на наших (его цель — наш боец; самооборона; стоящую приманку не трогает — qa_target_lock F2; замок цел, вернулась цель — огонь на неё, Unit._lock_idle_fire); false — ждёт молча, как прежде
static var archer_lock_idle_fire: bool = true
## ТЗ 04.11.2026: перемирие соблюдается строго — пока оно идёт, ИИ (красный, орда, дикие) не нападает на постройки и рабочих игрока и не входит в TRUCE_BASE_R от его крепости (точка приказа выносится за круг, цель внутри не берётся); ответный удар красного до часа штурма не идёт к базе игрока; false — прежнее
static var truce_strict: bool = true
## Раздача приказов красного ИИ — бюджетом ВРЕМЕНИ на кадр (EnemyAI.ORDER_BUDGET_USEC), план отряда продолжается со следующего бойца; false — прежние 200 бойцов целыми отрядами (ТЗ 03.11.2026)
static var ai_order_time_budget: bool = true
## Бюджет раздачи приказов охраны базы — на КАДР, а не на каждый вызов (ТЗ 20.11.2026: 13 отрядов тревоги = 25 мс в кадре)
static var home_guard_frame_budget: bool = true
## ТЗ 02.11.2026: пост гарнизона красного — ближайший к прежней точке отряда, а не по номеру в списке (номера сдвигались с каждым пополнением/потерей, и весь гарнизон менялся постами); false — прежнее
static var ai_sticky_posts: bool = true
## Столкновение рывком на 1.5 с ускоряет звуки боя (pitch)
static var clash_audio_boost: bool = true
## ТЗ 31.10.2026: уведомления «Лагерь орды уничтожен» нет
static var horde_defeat_notice: bool = false
## ТЗ 03.11.2026 (п. 3): «Защита» [S] монолитна — подачи фаланги к врагу (_sweep_phalanx_press), контратаки отряда на удар и шага навстречу длинному оружию нет; отвечает только тот, кто достаёт; после стычки отряд возвращается на ИСХОДНУЮ разметку (hold_home); false — прежнее
static var hold_monolith: bool = true
## ТЗ 03.11.2026 (пятое письмо, п. 4): «Защита» отвечает и врагу сбоку/с тыла, если тот в длине копья без шага И бьёт наш отряд (цель врага — боец нашего отряда); случайного соседа по свалке за фронтом по-прежнему не берёт; false — только лобовой сектор
static var hold_answer_flank: bool = false
## ТЗ 03.11.2026 (пятое письмо, п. 4): боец в ОТХОДЕ (в замок после паники, «в замок», отход ИИ), который фактически не движется (упёрся в чужие тела) и получил удар в длину оружия, отвечает обидчику, не снимая отхода; пинок крепости переиздаёт отход, когда он снова встанет; false — отходящий не отвечает никогда
static var retreat_answer_stuck: bool = true
## ТЗ 03.11.2026 (шестое письмо): волна орды идёт ТРЕМЯ ЭШЕЛОНАМИ — на выходе с базы и за бродом три полосы поперёк курса (лево/центр/право), у подступа к броду колонной друг за другом; отправка эшелонов вразбежку (ECHELON_DELAY_SEC); центр эшелона снимается с леса (squad_fit_open); false — один блок волны
static var wave_echelons: bool = true
## ТЗ 10.11.2026: через брод волна идёт ГРУППАМИ по FORD_FILE_GROUP отрядов — следующая выходит, когда прошлая прошла брод (WaveMarch, spawn_config.FORD_FILE_*)
static var ford_file: bool = true
## ТЗ 20.11.2026 (п. 1, «гоблины идут кучей»): ТЕМП ОРДЫ — рейды по часам только до 60:00 (после часа остаются волны вожака и штурмы), паузы волн вожака длиннее (×0.8 / ×0.6 вместо ×0.65 / ×0.45), новая волна ждёт, пока прежние живы (PACE_BUSY_MEN) и пока выходит штурм (PACE_ASSAULT_CLEAR_SEC), эшелоны идут с разбегом PACE_ECHELON_DELAY_SEC (туши — без задержки), группы у брода — через PACE_FORD_FILE_GAP_SEC; числа — spawn_config.PACE_*; false — прежний темп
static var horde_pacing: bool = true
## ТЗ 20.11.2026: дорога орды ДОМОЙ (площадка сбора после лечения у хижины, волна по сроку, отбой тревоги лагеря) — обычным ходом, признак отхода только при враге ближе 35 м (GoblinAI._home_retreat): полные отряды у деревни получали «отход» по 3-7 раз за партию; false — всегда отход
static var horde_home_plain: bool = true
## ТЗ 20.11.2026 (второе письмо, п. 1): ФРОНТ ОРДЫ — у чужих отрядов волна (штурм по часам и волна вожака) встаёт линией в STANDOFF_M, вводит бой порциями по DOSE отрядов (центр в лоб, края в обход), конница ждёт на крыле и заходит шире; задние ждут и спят (scripts/goblin/HordeFront.gd); false — штурм поднимает все отряды в 110 м разом, волна вожака — прежний план штаба
static var horde_front: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 4): фронт орды вводит порцию по 3 отряда (было 4), туши и тролли — первыми и в лоб, цели по роду (HordeFront.PREF): туша/пехота/гнолл — копейщики и пехота, конница — стрелки и осадные
static var horde_front_prio: bool = true
## ТЗ 10.11.2026: лишние отряды штаба орды не спят заслоном, а ПРОЩУПЫВАЮТ фланги чужого фронта (ArmyHQ.T_PROBE, до HQ_PROBE_MAX отрядов)
static var hq_probe: bool = true
## ТЗ 05.11.2026 (п. 7): волна у брода делится на ЯКОРЬ (копейщики держат выход брода на своём берегу, поводок) и КРЫЛЬЯ (заход во фланг/тыл чужого фронта, конница глубже); врага нет — крылья к якорю (scripts/goblin/FordHold.gd); false — штаб шлёт всех в лоб
static var ford_hold: bool = true
## Красная волна идёт тремя эшелонами тем же порядком, что орда (RedMarch, ТЗ 03.11.2026)
static var red_echelons: bool = true
## ТЗ 03.11.2026 (п. 3): «Вольно» ищет цель сам — рукопашный отряд игрока в стойке «attack» видит врага на Unit.EASE_SEEK_RADIUS (не AGGRO_RADIUS) и выходит отрядом (ease_squad_engage); false — прежние 5 м
static var ease_seek: bool = true
## ТЗ 03.11.2026 (п. 2): стрелок под [A] встаёт, как только враг в его дальности (личная проверка на марше без замков приказа), цель за дальностью подменяет на достижимую, радар [A] не глушится замком командирского марша; false — прежнее (шёл маршем во врага)
static var am_archer_hold_fire: bool = true
## ТЗ 03.11.2026 (п. 4): первый угол нити не за спиной — срез углов позади при видимом следующем (Unit.command_move), центр группы [A] берётся для дороги только впереди и рядом (squad_leg), чужой кэшированный путь с углом за спиной не переиспользуется; false — прежнее
static var nav_no_backstep: bool = true
## Узкость (ТЗ 05.11.2026): точки входа/горла/выхода узкого прохода в нити отряда, колонна ужимается по ширине прохода и идёт по его оси (ArmyCore.NavPinch/NavSpread; стенд qa_forest_gap)
static var nav_pinch: bool = true
## Живая партия 10.11.2026 (петля «взял — бросил» командира [A]): squad_attack_squad держит живую цель в досягаемости (пехоте — AGGRO_RADIUS, стрелку — дальность) и не раздаёт ни паникующего за досягаемостью, ни стрелку цель за дальностью; пара фронта [A] не меняется, пока прежняя рядом; false — переназначение каждый такт
static var squad_atk_sticky: bool = true
## Гашение спама приказов атаки (аудит брода 18.11.2026): подтяг меняет цель не чаще
## раза в 0.6 с и только на достижимую; командир [A] не переназначает только что
## взятую цель и не раздаёт цель, которую поводок бросит тем же тиком
static var order_damp: bool = true
## Отрядный фокус (scripts/army/SquadFocus.gd, ТЗ 18.11.2026): цель отряда — чужой
## отряд; боец вне её берёт только того, кто на длине оружия
static var squad_focus: bool = true
## Лёгкое переключение цели (ТЗ 18.11.2026): дерущийся меняет противника внутри
## того же чужого отряда без полного приказа атаки
static var light_retarget: bool = true
## Подход командира [A] к угрозе не переиздаётся идущему в район той же точки
static var am_assist_area: bool = true
## Живая партия 10.11.2026: подход [A] к угрозе (_assist_move) по 2-секундному таймеру переиздаётся только вставшим и тем, чья точка уехала; дерущегося в досягаемости не трогает; false — всему отряду каждые 2 с
static var am_assist_quiet: bool = true
## Живая партия 10.11.2026 (ежекадровый мусор приказов): сторож гарнизона (Castle._process_garrison) дожимает вставшего не чаще раза в секунду на отряд, ожидание у лазарета и сборка паники не переиздают тот же приказ идущему, тролль не переиздаёт обед каждый такт, стартовый резерв орды рождается очередью по кадрам; false — прежнее
static var reissue_guard: bool = true
## Письмо 12.11.2026, 14:40 («мечники-статисты»): отряд в очереди лечения у полного замка, которого бьют или который в бою, к точке ожидания не переводится, а дерущийся боец приказа хода от очереди не получает (переспрос раз в 10 с срывал рубку у ворот: зонд qa_heal_wait); false — прежнее
static var heal_wait_fight: bool = true
## Письмо 12.11.2026: отряд после паники в очереди у ПОЛНОГО замка снова выделяется, если его бьют или ждёт дольше GameManager.HEAL_QUEUE_CONTROL_SEC (без неё — неуправляем до входа в лазарет, у полного замка — бесконечно); false — прежнее
static var heal_queue_control: bool = true
## Письмо 12.11.2026, скриншоты 14:55: цель приказа не получает второе кольцо наведения (два красных овала под Свинобоссом); false — оба кольца
static var single_target_ring: bool = true
## Письмо 12.11.2026: курсор-тесак мясника у рабочего над овцой/фермой/тушей и подсветка загона с овцами под рабочими; false — нож Tool_03, подсветка только при пустом выделении
static var cleaver_cursor: bool = false   # РАЗВОРОТ 18.11.2026: снова нож (новый рисунок)
## Ферма светится под курсором — значит, приказ и нож действуют (кромка рисунка)
static var pen_edge_pick: bool = true
## Письмо 12.11.2026: рык angry1-4 у рыцарей на «Яростной атаке» и у двуручников на ярости (разворот запрета 24.10); false — человеческий выкрик knight_angry, двуручник молчит
static var knight_roar: bool = true
## Письмо 12.11.2026: приказ марша 1-4 отрядам снова звучит «Go, go, go!»/«Come on!» (окно 9 с); false — голос только у 5+ отрядов (25.10)
static var squad_march_voice: bool = true
## Письмо 12.11.2026: рабочим на стройку/ремонт — щелчок на каждый приказ и «Come on!» у каждого третьего; недострой моргает белым (у него не было материала моргания); false — прежнее
static var build_click_ack: bool = true
## Партия 12.11.2026 16:22: «бег на месте» — качание тела туда-сюда (шаг — отжим) держало ленту шага при нулевом продвижении; путь ≥ Unit.JIT_GROSS_M за Unit.JIT_WIN_MS при чистом смещении < Unit.JIT_NET_FRAC пути гасит ленту до покоя (ядро LookPass и Unit.walk_anim_recently); false — прежнее
static var walk_jitter_guard: bool = true
## ТЗ 23.11.2026 (бег на месте у рудника): покачивание шага (bob) по ФАКТУ смещения — то же окно хода, что лента шага (ядро ArmyCore.LookWindow, GDScript walk_anim_recently); false — по velocity (намерению): упёршийся в MOVING подпрыгивал на месте
static var bob_fact: bool = true
## ТЗ 23.11.2026: поза копейщика с направленными листами (ядро её не ведёт) пересчитывается по событию «лента шага погасла/зажглась по факту» (Unit.walk_anim_recently) — и вне LOD; false — только по смене _mv_moving (порог 0.6 м/с) и расписанию, «бег» держался в покое
static var walk_pose_fact: bool = true
## ТЗ 23.11.2026: выключение тумана (песочница, стенды) показывает спрятанные под пеленой постройки — иначе рудник/чужая база оставались с collision_layer 0 и клик по рисунку не попадал; false — прежнее
static var fog_off_reveal: bool = true
## ТЗ 23.11.2026 (S5 qa_order_chase): угол маршрута в непроходимом (разнос дороги отряда смещением бойца клал угол в воду у берега) переносится на ближайшую проходимую точку в GameManager.ROUTE_DRY_R или выбрасывается; false — прежнее (мечник 120 с в MOVING к углу в воде)
static var route_dry: bool = true
## ТЗ 23.11.2026 (S4 qa_order_chase): прогресс к точке в лестнице застревания (Unit._tick_stuck) — от лучшей дистанции, а не от прошлого замера: орбита/качели у точки копят застой и кончаются вызволением/сдачей «встать здесь»; false — прежнее (90 с в MOVING по орбите)
static var stuck_best_progress: bool = true
## Партия 12.11.2026: «?» над отрядом гаснет, когда весь отряд встал в покой (IDLE, никто не хочет идти) — не раньше Unit-срока StateMarkers.STUCK_IDLE_MIN_MS; false — только по сроку 3 с/сдвигу/приказу
static var stuck_mark_idle_clear: bool = true
## Письмо 12.11.2026 (вечер): паника — всегда белый «!», мягкое дыхание StateMarkers.PANIC_SOFT_SEC 2.4 с, яркость не ниже PANIC_SOFT_MIN (бойцы вспыхивают раз в тот же период); отход/лечение — ровный жёлтый; false — мигание жёлтый↔белый 1.1 с (11.11)
static var panic_marker_soft: bool = true
## Письмо 12.11.2026 (вечер): во взведённой выдаче знамени (копилка) под курсором обводится кольцами наведения весь свой отряд, который получит знамя по ПКМ (Main._update_enemy_hover); false — без подсветки
static var relic_hover: bool = true
## Письмо 12.11.2026 (Attack-Move, раскол отряда): если хоть один боец отряда в [A] рубит живого чужого в досягаемости своего оружия, его цель — угроза ВСЕГО отряда (SquadCommander._contact_foe → подход строем, как дальняя угроза); без ручки командир видел врага только сканом от центра (~5 м), и хвост маршировал дальше; false — прежнее
static var am_squad_engage: bool = true
## ТЗ 12.11.2026, п. 3 (клик «в замок»): ПКМ по своему бойцу на рисунке крепости отдаётся крепости за ним; полная крепость ставит отряд в очередь лечения у себя (GameManager.squad_queue_at_castle), полная башня съедает клик подсказкой «Мест нет» вместо марша в стену; false — прежнее
static var castle_click_queue: bool = true
## ТЗ 12.11.2026, п. 1 (орда «комом»): штаб режет отряды с одной целью на группы по ArmyHQ.GROUP_MAX, у каждой свой сектор захода (точка via в VIA_M от цели, повёрнутая на APPROACH_DEG), лишняя пехота — на вышки по TOWER_INF_MAX; исполнение — GoblinAI._hq_via; false — прямая атака из центра волны
static var hq_groups: bool = true
## ТЗ 12.11.2026, п. 2 (брод «кишкой»): отряд без группового приказа игрока переходит брод не по оси, а там, где прямая «центр → цель отряда» пересекает русло, зажатым внутрь брода на полуширину строя (GameManager._ford_natural_shift); false — каждый отряд по оси брода
static var ford_lane_spread: bool = true
## ТЗ 13.11.2026, п. 1: редкий рык angry1 в рукопашной у копейщиков, мечников и двуручников людей (Unit._melee_angry, шанс и окно — AudioManager.MELEE_ANGRY_*); false — люди молчат на ударе
static var melee_angry_voice: bool = true
## ТЗ 13.11.2026, п. 1: пуш озвучен angry2-4 вперемешку, на 30 % тише рыка ярости — толчок удара (Unit._push_voice) и снос массой (GameManager._sweep_mass); false — пуш без голоса
static var push_voice: bool = true
## ТЗ 13.11.2026, п. 8: столкновение «стенка на стенку» — сгусток пыли в зоне контакта (GroundFX.clash_burst из GameManager._sweep_clash) и редкие клубы, пока рубка идёт; false — пыль только из-под ног
static var clash_fx: bool = true
## ТЗ 13.11.2026, п. 2: речь из medievalspeech — «Attack!» у мечников/двуручников людей в миг столкновения (_sweep_clash) и «Shields up!» при стене щитов (on_squad_stance); false — без речи
static var speech_voice: bool = true
## Письмо 15.11.2026, п. 1: рычание angry1-4 (рык схватки, пуш, рык ярости) — только у рыцарей и двуручников (AudioManager.ROAR_UNIT_IDS); false — рык схватки и пуш у всех людей (13.11)
static var roar_knights_only: bool = true
## Письмо 15.11.2026, п. 1: рычание в 2-3 раза реже — окно отряда открывается как прежде, жребий умножен на AudioManager.ROAR_RARE_KEEP; false — прежние шансы
static var roar_rare: bool = true
## Письмо 15.11.2026, п. 2: «Attack!» — только на приказ атаки игрока (ПКМ по врагу) отрядом рыцарей/двуручников (AudioManager.speech_attack_order), резче и громче (категория speech_attack_order); в миг столкновения речь молчит; false — «Attack!» на столкновении (13.11)
static var speech_attack_order: bool = true
## ТЗ 13.11.2026, вода: течение реки в шейдере — рисунок волн плывёт вдоль русла (TIME, без GDScript в кадре), редкие блики, мягкий урез у берега; false — вода стоит, как прежде
static var river_flow_fx: bool = true
## Красный ИИ у точки: подталкивание с остыванием 6→48 с и допуск места 0.7 м — отряд пришёл, встал и спит (ТЗ 13.11.2026); false — каждый такт ИИ
static var ai_settle_sleep: bool = true
## Поводок погони и у красных отрядов — одиночки не убегают за жертвой (ТЗ 13.11.2026); false — только игрок
static var red_leash: bool = true
## Макро-сценарий красного (ТЗ 13.11.2026, scripts/ai/RedScenario.gd): "auto" — жребий по зерну в партии из меню (стенды — classic); "defense" / "passive" / "attack" / "classic" — принудительно
static var red_scenario: String = "auto"
## Такт красного ИИ частями на трёх соседних кадрах (отряды/рабочие → стройка → найм и приказы), а не 20-50 мс в одном кадре раз в 2 с (ТЗ 13.11.2026, аудит); false — весь такт в одном кадре
static var ai_think_split: bool = true
## Красный ИИ не переиздаёт тот же план: идущий рейд/вылазка — только по новой жертве или сдвигу точки, «сдвиг точки» с центром строя на прежнем месте (< 3 м) — пропуск (ТЗ 13.11.2026, аудит); false — каждый такт ИИ всему отряду
static var ai_mission_sticky: bool = true
## Места плана красного ИИ пишутся в разметку отряда (squad_set_formation): смыкание рядов и посты ИИ судят строй по одной разметке (ТЗ 13.11.2026, аудит). ВЫКЛЮЧЕНА до A/B чередованием: зонд qa_red_scenarios/Probe расходится между прогонами (красный то уходит «последним рубежом», то нет — и с ней, и без неё), выигрыш не доказан; true — включить для разбора
static var ai_write_slots: bool = false
## У гоблинов-копейщиков нет стоппера конницы (ТЗ 13.11.2026); false — держат лоб, как люди
static var goblin_spear_no_stop: bool = true
## Синхронный разгон: один всадник на рубеже — разгоняется весь отряд (ТЗ 13.11.2026)
static var cav_sync_charge: bool = true
## Тролль, туша и Свинобосс не отлетают и не падают от ударов (ТЗ 13.11.2026: конница их ранит, но не сбивает)
static var giant_no_knock: bool = true
## Ребаланс конницы (ТЗ 13.11.2026, вечер): в окне подтягивания (reach + PULL_UP_MAX) конница идёт полным ходом и разгоном, а не на 0.55 (Unit.pull_up_speed); false — прежние 0.55
static var cav_full_pace: bool = true
## Разворот giant_no_knock для тарана (ТЗ 13.11.2026, вечер): тяжёлые (тролль, туша, Свинобосс) от тарана теряют долю HEAVY_CHARGE_FRAC с потолком, падают по доле HEAVY_KNOCK_SHARE, стоящее тяжёлое тело — стоп прорыва (Unit._charge_heavy_hit); false — прежнее (затоптан насмерть первым рядом, не падает)
static var cav_heavy_charge: bool = true
## Окно дома: сводка хозяйства и «Зал славы» отрядов с переходом к отряду (ТЗ 13.11.2026)
static var house_fame: bool = true
## Галоп конницы (ТЗ 13.11.2026, AudioManager._sweep_gallop): 2 — табун тремя слоями (фаза на треть, питч 1.00/0.94/1.06), 1 — цельный луп pwlpl, 0 — всадники и кабаны звучат маршем пехоты, как прежде
static var cav_gallop_audio: int = 2
## Починка галопа (27.11.2026): гистерезис GALLOP_HOLD_SEC, ход по факту, отход приказом и отбившийся дальше GALLOP_STRAY_M — одиночка (dragon studio), возврат голоса из хвоста без перезапуска лупа, одиночка громче
static var gallop_fix: bool = true
## Галоп (01.12.2026): голос рода переходит к соседнему отряду с места (фаза лупа и громкость те же) вместо затухания и перезапуска; false — перезапуск, как было
static var gallop_handover: bool = true
## Клич «Charge!» у всадников людей: приказ атаки ПКМ, начало рывка, столкновение — шанс и окно отряда (AudioManager.CAV_CRY_*); false — без клича
static var cav_charge_cry: bool = true
## Линия стрельбы (ТЗ 13.11.2026, ночь, «каша»): отряд стрелков [A], у которого четверть и больше не достают до врага, встаёт СТРОЕМ отряда (кирпич cols×rows, лицом к врагу) позади своего ближнего фронта в пределах дальности (SquadCommander._archers_fire_line); false — каждый стрелок идёт к ближайшему врагу сам на 0.8 дальности (дуга-«забор» за спинами своей пехоты)
static var archer_fire_line: bool = true
## Затор у брода (20.11.2026): командир [A] узнаёт стрелков по РОДУ войск (Unit.ranged_kind), а не по pursues_target() — тот ложен и у пехоты в «Защите», и копейщиков под [A] каждые 4 с строило «линией стрельбы» ходом, сбрасывающим цель (60 копейщиков стояли вокруг тролля без цели); false — прежнее
static var am_ranged_by_kind: bool = true
## Возврат на места в бою (ТЗ 13.11.2026, ночь, snap-to-offset): раз в COMBAT_PULL_MS свободный (IDLE, без цели и врага рядом) боец дерущегося отряда идёт на СВОЮ ячейку сетки отряда, перенесённую к текущему центру (GameManager._combat_slot_pull); у коробки (SquadBox) и конницы — нет; false — в бою строй не помнит мест до конца боя
static var combat_slot_pull: bool = true
## Якорь осадных (ТЗ 13.11.2026, второе письмо): катапульту не толкают и не сносят — расталкивание и снос массой в ядре (ArmyCore.SetAnchored), отброс/сбивание/толчок в Unit (is_anchored); false — сдвигается, как пехота
static var siege_anchor: bool = true
## Блок осадных (ТЗ 13.11.2026, второе письмо): отряд катапульт по приказу-растягу встаёт жёсткой сеткой — [1] ряд «3 в ряд», [2] клин «1 впереди, 2 сзади» (SelectionManager._siege_pattern); false — общей раскладкой пехоты
static var siege_blocks: bool = true
## Лог .exe 13.11.2026: перескан конницы после прорыва (Unit._cav_rescan) и широкий осмотр «горячего окна» не перехватывают всадника под свежим приказом хода игрока (player_order_active); false — перехватывали (34 «attack_over_move» за партию)
static var cav_rescan_respects_move: bool = true
## Лог .exe 13.11.2026: стрелок (не преследует) с живой целью ближе 1.6 дальности не вызволяется как «cliff» (Unit._may_unstick) — проба шла прямой до цели сквозь лес, 13 вызволений за 6 с; false — как было
static var unstick_ranged_target: bool = true
## Стрелок у цели, который НЕ достаёт её и стоит без продвижения дольше UNSTICK_RANGED_WAIT проверок, снова подлежит вызволению от препятствия (аудит .exe 16.11.2026: 8 лучников 3 минуты «на месте» под замком)
static var unstick_ranged_wait: bool = true
## Цепочка замка цели у стрелка ищет соседний отряд в дальности лука, а не в 16 м рукопашной (аудит .exe 16.11.2026)
static var lock_chain_ranged: bool = true
## Сторож гарнизона повторяет дожим одному вставшему бойцу в поле не чаще GARRISON_KICK_UNIT_MS (аудит 17.11.2026: приказ хода каждый кадр тому, кто его принять не может)
static var garrison_kick_unit: bool = true
## Приказ атаки (без замка игрока) по бегущему в панике дальше длины оружия+1 м / радиуса агро не берётся вовсе — раньше цель бралась и тем же тиком бросалась (аудит 17.11.2026)
static var panic_target_refuse: bool = true
## Лечение/пополнение гарнизона и такт стрелков на крыше — редким тактом с накопленным временем (0.25 с; крыша 0.1 с при цели, 0.3 с без), а не каждый кадр (аудит 17.11.2026)
static var garrison_slow_tick: bool = true
## Сторож признака «без управления» после паники: бьют / нет ни очереди лечения, ни заявки в замок / дольше 90 с — управление возвращается (письмо 17.11.2026)
static var no_control_guard: bool = true
## Отдых лечит: отряд вне боя, которого не били REST_REGEN_DELAY_SEC, возвращает раненым REST_REGEN_FRAC запаса раз в REST_REGEN_TICK_SEC (письмо 17.11.2026)
static var rest_regen: bool = true
## «Натиск Фаланги» (spearman_4d) — серия из 10 тяжёлых ударов с перезарядкой −30 %; без сомкнутого хода, оттеснения и рывков строем (ТЗ 17.11.2026, разворот)
static var phalanx_series: bool = true
## Аренда марша по маршруту: срок «взгляда за угол» не раньше, чем боец поравняется с углом по ходу колена (этап 3, 17.11.2026)
static var route_los_lazy: bool = true
## Аренда марша: потолок срока 2.5 с вместо 1 с, свободная прямая перепроверяется раз в 2.4 с (этап 3, 17.11.2026)
static var march_cad_long: bool = true
## Аренда марша: страж перехвата не взводится бегущему, безоружному, выходящему из боя, под замком приказа и остыванием поводка
static var march_guard_gate: bool = true
## Поводок погони: цель дальше поводка + оружие + 8 м от якоря бросаем сразу, а не у кромки поводка (17.11.2026)
static var leash_far_drop: bool = true
## Ударная волна всадника (ТЗ 17.11.2026, ночь): жребий гибели по площадке 9 ячеек, удар во второй отряд, без выезда вперёд, «танк» после прорыва, 30 % скорости сквозь чужих
static var cav_shock: bool = true
## Числа волны (ползунки песочницы, страница всадника)
static var shock_kill_light: float = 0.72      # гибель пехоты под ударом, середина (разброс ±0.10 по всаднику)
static var shock_kill_armored: float = 0.45    # гибель рыцарей (щиты и латы), середина (±0.05)
static var shock_second_k: float = 0.4         # множитель гибели во втором отряде за первым
static var shock_splash_r: float = 1.35        # радиус площадки удара вокруг тела под конём, м
static var shock_hurt_frac: float = 0.25       # рана уцелевшему, доля запаса
static var shock_stun_sec: float = 6.0         # шок сбитого конём после подъёма, с (ТЗ 18.11.2026: 6 с, любая конница)
## ── ТЗ 18.11.2026 (второе письмо) ──────────────────────────────────────────
## Кирпич: ширина шеренги подбирается так, чтобы отряд вставал цельным прямоугольником (SquadFormation.brick_cols); false — прежняя ширина «сколько влезло»
static var formation_brick: bool = true
## Сбитых конём несёт ВПЕРЁД по вектору удара: брызги вперёд, а лежачих и ошеломлённых на пути конь 12 с после тарана сметает перед собой (Unit._cav_sweep_tick); false — летят вбок, остаются за спиной
static var cav_carry: bool = true
static var cav_carry_half_w: float = 1.0       # полуширина полосы коня, в которой он гонит лежачих, м
static var cav_sweep_max_m: float = 20.0       # дальше стольких метров от места подхвата тело не метут
## Плавный разгон конницы: множитель натиска набирается за столько секунд (0 — скачком, как было); пыль натиска растёт вместе со скоростью
static var charge_accel_sec: float = 0.7
## Плавный старт конницы с места на марше: первые столько секунд хода скорость растёт от cav_start_k до полной (0 — нет)
static var cav_start_sec: float = 0.6
static var cav_start_k: float = 0.45
## [A] конницей: враг замечается с рубежа разгона + столько метров (иначе цель выдавалась за 5 м, и разгона не было); 0 — как у пехоты
static var am_cav_scan_pad: float = 5.0
static var shock_slow_k: float = 0.30          # скорость сквозь чужие ряды («танк» и приказ хода), доля хода
## ТЗ 18.11.2026 (письмо 9, покадровка): ТОРМОЖЕНИЕ ТАРАНА ВСАДНИКА. От первого касания у прорыва один участок инерции shock_inertia_m: скорость резко падает на первом отряде (shock_brake_first за SHOCK_BRAKE_M) и гаснет до нуля к концу участка. Один отряд — проехал и встал за ним; второй отряд ВНУТРИ участка — всадник встаёт в его середине (вторую линию не метёт и «танком» не давит — РАЗВОРОТ «танка» 17.11); второй отряд дальше участка — к нему не едет. После остановки — обычная рубка, новый разгон сам не взводится shock_recharge_sec (приказ игрока снимает)
static var shock_brake: bool = true
static var shock_inertia_m: float = 11.0        # участок инерции от первого касания, м (как на скриншотах: отряд + зазор + середина второго)
static var shock_brake_first: float = 0.45     # доля скорости, теряемая на первом отряде
static var shock_recharge_sec: float = 8.0     # после остановки тарана новый разгон сам не взводится столько секунд
## ТЗ 13.11.2026 (второе письмо, п. 5): анимированные полуподводные/подводные камни Water Rocks вдоль обоих берегов (Main._spawn_water_rocks); false — без них
static var river_water_rocks: bool = false   # ТЗ 14.11: выключено — ряды камней у уреза читались «дорожной разметкой»
## Лог .exe 14.11.2026: сдача вызволения (Unit._unstick, повтор в окне) под замком цели ИГРОКА не снимает приказ — боец встаёт, замок живёт, погоня замка (_check_auto_aggro) ждёт LOCK_GIVEUP_RETRY_MS и переспрашивает; false — сдача командой хода снимала замок («internal_move_over_lock», отряд 286 у логова тролля)
static var lock_giveup_keep: bool = true
## Лог .exe 14.11.2026: достройка по приказу игрока — приказ исполнен, замок хода снимается до выхода из-за рисунка (Worker.on_construction_finished); false — выход считался «internal_move_over_move» (10 рабочих за раз)
static var build_done_clears_lock: bool = true
## Лог .exe 14.11.2026: контратака всем отрядом (GameManager.squad_counter_charge) не берёт бойцов игрока под свежим приказом хода (player_order_active, FORCED_MOVE_SEC) — как уже не брала _disengaging и target_lock; false — один задетый разворачивал весь идущий отряд («attack_over_move» по 50-60 бойцов)
static var counter_respects_move: bool = true
## Лог .exe 14.11.2026: приказ игрока, снявший очередь лазарета (squad_forget_combat), ставит отряду вето — предел паник (PANIC_MAX_RUNS) не возвращает его в очередь на новой потере; снимают лечение и кнопка «в замок»; false — _tick_heal_queue уводил отряд в замок поверх приказа
static var heal_cap_player_veto: bool = true
## Лог .exe 14.11.2026: перескан конницы (Unit._cav_rescan) молчит под живым замком хода игрока и при оставшейся от прорыва цели (cav_rescan_respects_move смотрел только attack_target == null); false — как 13.11
static var cav_rescan_move_strict: bool = true
## ТЗ 14.11.2026, п. 1: валуны Rocks_02-04 в воде у подножия обрыва (Main._spawn_bank_boulders) — ряды камней у уреза читались «дорожной разметкой»; false — без них (материалы строятся всё равно: поток randf сеет лес)
static var river_bank_boulders: bool = false
## ТЗ 14.11.2026, п. 1: правый берег (зона орды) — тёмно-зелёная трава того же тайла (Main.ORC_GRASS_K) вместо выжженной рыжей палитры; false — палитра ТЗ 13.11 (ORC_DARK/MID/LIGHT)
static var orc_dark_grass: bool = true
## ТЗ 14.11.2026, п. 1: каменные берега единообразно строго серые с обеих сторон (Main.ROCK_GREY_*); false — левый серо-бирюзовый, как 13.11
static var bank_rock_grey: bool = true
## ТЗ 14.11.2026, п. 6: туша тролля (Troll._leave_corpse) сортируется как мусор на земле — глубина по грунту под пикселем (ground_decal в cyl_billboard): живые всегда поверх; false — глубина по точке гибели (туша в 11.8 м накрывала живых)
static var big_corpse_under: bool = true
## ТЗ 14.11.2026, п. 6: множитель яркости туши тролля (CorpseRenderer.troll_modulate) — чтобы не загораживала поле боя; 1.0 — как было
static var big_corpse_dim: float = 0.8
## ТЗ 14.11.2026 (п. 3, 12): радар прогресса на кнопках улучшений (RadarProgress) — тёмный размытый сектор по квадрату иконки по часовой стрелке, без жёлтого кольца и луча (shaders/ui_square_radar.gdshader); false — круглый радар с кольцом
static var radar_square: bool = true
## ТЗ 14.11.2026 (п. 3): статы башни третьей строкой шапки панели (HUD._tower_stats_line) — укрепление, арбалет, лучники гарнизона; false — только обзор и гарнизон
static var tower_stats_line: bool = true
## ТЗ 14.11.2026, п. 2: разбитый отряд орды (паника/уже отбегал) выходит из волны и бегом в отходе идёт к своей хижине (scripts/goblin/HordeMend.gd): очередь у занятой хижины, лечение и добор до штата ЗА ЕДУ, затем площадка сбора; false — по концу паники штаб снова гнал остаток в бой
static var horde_mend: bool = true
## ТЗ 14.11.2026 (п. 4): цвет «хватает/не хватает» в строке цены (HUD._build_cost_row) сверяется с кошельком раз в 0.3 с, пока строка на экране; узел кузницы в очереди/изучен — «Оплачено:» серым; false — цвет на миг открытия
static var cost_row_live: bool = true
## ТЗ 14.11.2026 (п. 4): во всех ветках кузницы ряды 2-5 колонок A-B-C связаны горизонтальными и диагональными стрелками (forge_config.tree: link/diag_ids; вход сверху, сбоку или наискось из ряда выше); false — связи только из таблицы (копейщик/мечник/лучник/монах, ряды 2-3)
static var forge_links_all: bool = true
## ТЗ 14.11.2026 (п. 8): овцеферма ловит ЛКМ и наведение и по земле внутри ограды (между овцами, по туше), а ПКМ рабочими на мясо — моргание фермы, удар ножа и ответ рабочих (SelectionManager._assign_pen_farmers); false — только ограда и живая овца, без подтверждения
static var pen_click_ack: bool = true
## ТЗ 14.11.2026 (п. 12): панель бараков — плитка темпа найма во всю ширину иконки, кнопки «Выгрузить» (стрелы) нет, секция гарнизона без подписи у верхнего края (подсказка — на слоте, клик выпускает); false — как 05.11
static var barracks_panel_v2: bool = true
## ТЗ 14.11.2026 (п. 10): узел подсказок новичку в HUD (scripts/ui/TutorialTips.gd; с 18.11.2026 — ровно три: Tab, фронт [1]/[2], Backspace; тумблер игрока — game_settings.tutorial_tips); false — узла нет
static var tutorial_tips_node: bool = true
## ТЗ 18.11.2026: при открытой панели Tab отряды, отправленные «В замок», сразу выпадают из списка и выделения (HUD._drop_sent_squads)
static var castle_drop_from_tab: bool = true
## Tab на выделении из одних рабочих раскладывает их карточками; рабочий с приказом выпадает из пачки (HUD.wpack_tab, ТЗ 19.11.2026)
## РАЗВОРОТ 22.11.2026 (п. 7): рабочих Tab на единички не раскладывает, верхней панели «Рабочих: N» нет
static var worker_tab_pack: bool = false
## Панель рабочих вровень с окошком строя над картой (HUD._sync_panel_height, ТЗ 19.11.2026)
static var worker_panel_align: bool = true
## Тёмно-коричневая кнопка «Tab» над портретом при выделении больше одного (HUD._tab_btn)
static var tab_button: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 2): кнопка «Tab» мигает жёлтым только до первого Tab в партии (HUD._tab_used), видна лишь там, где Tab что-то делает (2+ рода/отряда, пачка рабочих), и над полосой родов, когда нижней панели нет; false — свечение всегда, кнопка при любых 2+ бойцах
static var tab_glow_once: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 2): Tab по родам смешанного выделения после последнего рода сворачивает верхнюю панель (а не идёт по кругу); false — круг без сворачивания
static var tab_cycle_close: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 1): [3] не трогает выбор [1]/[2] — расстановка ложится на текущую геометрию (РАЗВОРОТ 18.11 «расстановка несёт геометрию»); false — расстановка ставит свой фронт
static var form_preset_keep_mode: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 1): жёлтая подсказка позиций без зажатой ПКМ (клик по плитке [1]/[2]/[3], отпускание съела панель) гаснет через SelectionManager.FORM_HINT_SEC 5 с; false — висит до следующего отпускания ПКМ
static var form_hint_auto_off: bool = true
## Табличка-подсказка «Backspace — Остановка» (TutorialTips) — снята по письму 19.11.2026
static var tip_backspace: bool = false
## Окно «Для развёртывания войск нажмите [1] и [2]» по центру экрана (TutorialTips "front") — снято по письму 20.11.2026
static var tip_front: bool = false
## Окно «Панель юнитов — нажмите Tab» (TutorialTips "tab") — снято по письму 20.11.2026
static var tip_tab: bool = false
## Подсказка «Отряд … — N бойцов. Клик — выделить только этот отряд» у карточек отрядов — снята (20.11.2026)
static var squad_card_tip_off: bool = true
## 01.12 ночь: наведение на карточку отряда в нижней панели — карточка его характеристик со значками
## (здоровье/атака/броня/защита/скорость/интервал/дальность, итог с кузницей и рангом; HUD._squad_stats_card)
static var squad_card_stats_tip: bool = true
## 01.12 ночь: новая партия — 15 стартовых рабочих (unit_stats_config.PLAYER_START_WORKERS), потолок рабочих
## без крепости не ниже стартовой бригады (GameManager.pop_worker_cap)
static var start_workers_15: bool = true
## Панель отряда — ряд приёмов по фактическому числу кнопок, а не резерв на BTN_COLS (20.11.2026)
static var squad_panel_tight: bool = true
## Несколько отрядов одного рода — панель того же габарита, что у одного: заголовок рода и шкала опыта (20.11.2026)
static var squad_panel_uniform: bool = true
## Squad markers follow the mean DRAWN point of anchor soldiers in the same frame (FloatMarkers._follow_drawn), not a spring after the stepped median (20.11.2026)
static var marker_follow_draw: bool = true
## Squad markers in one style: bright yellow outline, transparent inside, dark rim, yellow spark (assets/ui/markers/outline, 20.11.2026)
static var marker_yellow_outline: bool = true
## Cavalry: charge cooldown tile in the squad panel (HUD._maybe_add_charge_cd, CooldownRadial mode "charge"), 20.11.2026
static var charge_cd_icon: bool = true
## Туша: темп ленты ходьбы по её шагу (BigGoblin.walk_anim_mult) и множитель шага, 20.11.2026
static var big_walk_stride: bool = true
## Подтяг: «шаг к своей цели» без поиска — только пока шаг двигает (Unit._pull_keep_pos), 20.11.2026
static var pull_keep_stuck: bool = true
static var big_walk_speed_mult: float = 1.0
## ТЗ 20.11.2026 (четвёртое письмо, п. 6): туши в отряде держат ~3 м друг от друга — шаг разметки big_spot_m без сдвига и пара «туша к туше» в ядре не ближе big_gap_m
static var big_spacing: bool = true
static var big_spot_m: float = 3.5
static var big_gap_m: float = 2.8
## ТЗ 20.11.2026 (четвёртое письмо, п. 6): зеркало идущей туши меняется, только если новая сторона хода держится big_flip_hold_ms подряд; доворот прибытия поперёк экрана знак не меняет
static var big_flip_steady: bool = true
static var big_flip_hold_ms: int = 250
## ТЗ 18.11.2026: белый «!» ошеломления и красный «?» над отрядом пульсируют постоянно (StateMarkers.MARK_PULSE_*); false — загораются и стоят
static var marker_pulse: bool = true
## ТЗ 18.11.2026 (шестое письмо): белый овал-обводка овцефермы под курсором (Main._pen_ring) — СНЯТ; ферма светлеет сама (set_hover_glow)
static var pen_hover_ring: bool = false
## ТЗ 18.11.2026: рабочий внутри своей овцефермы берётся кликом только ПО ФИГУРЕ (SelectionManager._cursor_on_body); мимо фигуры — клик фермы. Клик по ферме — вспышка и щелчок, по рабочему — вспышка рабочего; над рабочим курсор-палец
static var pen_worker_split: bool = true
## ТЗ 18.11.2026: «Come on!» рабочих чаще — на каждый приказ стройки/фермы (был каждый третий) и на каждый второй приказ хода/добычи; окно голоса 4 → 2 с
static var worker_voice_often: bool = true
## ТЗ 18.11.2026 (седьмое письмо): кнопка постройки, упёршейся в лимит (овцеферма 3 из 3, кузница одна, крепости), гаснет — серая, полупрозрачная, со знаком запрета; живая (HUD._tick_build_caps); заложенная кузница тоже занимает лимит
static var build_cap_dim: bool = true
## Кнопка у лимита — зелёная с подмесом серого без знака запрета, подсказки «только одну/три» и «Лимит постройки» (ТЗ 19.11.2026; false — серая со знаком)
static var build_cap_green: bool = true
## РАЗВОРОТ 19.11.2026 (позднее письмо): у лимита кнопка серая с замочком, как закрытая ступенью (HUD._set_build_capped); перекрывает build_cap_green
static var build_cap_lock: bool = true
## Без надписи над полем при попытке построить сверх лимита (GameManager._cap_notice)
static var build_cap_silent: bool = true
## Кузница и склад поменяны местами в меню рабочего (ТЗ 19.11.2026, п. 1) — РАЗВОРОТ позднего письма: false, на прежних местах
static var forge_swap_store: bool = false
## Значки над отрядами: без жёлтого «!» — паника белым мигающим, отход белым ровным; аккуратные листы вдвое меньше (ТЗ 19.11.2026)
static var marker_white_alert: bool = true
## Карточки башни, баллисты и склада без «Работы N с», «Пример», «Линия N клеток» и дублей прочности (ТЗ 19.11.2026)
static var tower_cards_clean: bool = true
## Откат чарджа всадников и свиноконницы на отряд: после первого удара charge_cd_sec без разгона и импульса, приказ не сбрасывает (ТЗ 19.11.2026)
static var charge_cd: bool = true
static var charge_cd_sec: float = 15.0  # ТЗ 22.11.2026, Б6: было 30
## Облегчённая серия (срыв стены щитов, [A]) делит откат 30 с с «Яростью»; на откате рывка нет вовсе (ТЗ 19.11.2026)
static var ability_cd_strict: bool = true
## Пехота не отбрасывает ударом и бойца без отряда (одиночки, остатки орды); отброс — только туши, тролли, конница (ТЗ 19.11.2026)
static var push_mass_any: bool = true
## ТЗ 20.11.2026 (третье письмо, п. 4): гоблины ударом не отбрасывают — ни взмах туши (BIG_KNOCKBACK), ни толчок удара; РАЗВОРОТ «отброс у туш»; тролль, конница и Свинобосс — как были
static var goblin_no_knockback: bool = true
## ТЗ 20.11.2026 (третье письмо, п. 3): у красного нет войск и целых построек, остались склад/недострой — они сгорают сами (Main._remnant_check), рабочие гибнут, красный разбит
static var remnant_autoburn: bool = true
## ТЗ 20.11.2026 (третье письмо, п. 5): три тыквенных поля лагеря орды разнесены шире (Main.CAMP_PUMPKIN_FIELDS_WIDE), куртины каждого поля — реже и шире
static var pumpkin_fields_wide: bool = true
## ТЗ 25.11.2026, п. 1: три тыквенных поля слиты в одно большое левее золотого рудника орды (Main.CAMP_PUMPKIN_ONE_*). false — три поля, как было
static var pumpkin_field_one: bool = true
## ТЗ 20.11.2026 (третье письмо, п. 2): карточка слота гарнизона — название отряда, иконка, состав и шкала лечения с остатком времени (HUD._garrison_card) вместо «Гарнизон 30/30»
static var garrison_heal_card: bool = true
## Рабочие по приказу «чинить» после этого здания сами чинят все повреждённые свои постройки по очереди, ближайшее первым (ТЗ 19.11.2026)
static var repair_all: bool = true
## Значок заказа баллисты на башне прячется, пока в башне гарнизон лучников (ТЗ 19.11.2026)
static var ballista_hide_garrison: bool = true
## Выдача знамени: отряд под курсором — и по своему бойцу рядом с курсором, и по стоящему знамени (подсветка и ПКМ — один ответ; ТЗ 19.11.2026)
static var relic_hover_wide: bool = true
## Сломанная катапульта заметно темнее (ТЗ 19.11.2026)
static var catapult_broken_dim: bool = true
## [A] по врагу без отряда (тролль, туша): своя живая цель не дальше новой на 4 м — своя; ту же цель тому же бойцу — не чаще 2.5 с (зонд qa_lair_route, ТЗ 19.11.2026)
static var am_foe_sticky: bool = true
## Детектор перебора целей: боец выбрал цель больше 10 раз за 5 с — строка tgt_spam в лог и счётчик в сводке (ТЗ 19.11.2026)
static var tgt_spam_probe: bool = true
## Рабочий несёт груз дёшево: склад и ворота — на ходку (освежение раз в 1 с), шаг — пакетом ядра, а не поштучным _move_blocked (ТЗ 19.11.2026, аудит классов)
static var worker_lite: bool = true
## Стяжка всадников в кулак не перебирает цели: выданная ею цель держится 2.5 с (ТЗ 19.11.2026, детектор tgt_spam)
static var cav_cohesion_sticky: bool = true
## Упор в чужое тело в атаке гасит бег: бегущий в атаке не перехватывал заслон и стоял «статуей» (ТЗ 19.11.2026)
static var attack_sprint_contact: bool = true
## Залп ждёт не дольше 3 с: дальше окно для всех готовых (лучники молчали в свалке, ТЗ 19.11.2026)
static var volley_hard_cap: bool = true
## Орда не повторяет тот же приказ отряду чаще 3 с и не переиздаёт атаку бойцу, уже бьющему тот же чужой отряд (ТЗ 19.11.2026, поток до 958/с)
static var horde_order_damp: bool = true
## Лучник с целью в 4 м стреляет по готовности, не дожидаясь залпа (ТЗ 19.11.2026)
static var volley_point_blank: bool = true
## ТЗ 14.11.2026 (второе письмо, п. 3): масштаб пепелища хижины орды (GoblinHut.ruin_scale) — 1.7 (ТЗ 13.11, ночь) давал руины крупнее живого шатра, кольцо «камней» вокруг лагеря; меньше живой хижины, как руины людских домов
static var goblin_ruin_scale: float = 0.85
## 01.12.2026: пепелище орды — свой спрайт Goblin_House_Destroyed (хижина, дом вождя, кузница); false — людское House_Destroyed
static var goblin_ruin_sprite: bool = true
## доп. множитель пепелища крупных построек орды (дом вождя ×2 коробки, кузница ×1.6) поверх goblin_ruin_scale
static var goblin_ruin_big_mult: float = 1.2
## ТЗ 14.11.2026 (второе письмо, п. 4): тыквы лагеря орды — «дикое поле» (Main._camp_pumpkin_wild): плотные куртины с редеющим краем, отбор Пуассона, разный размер, зеркало рисунка; false — гряды ТЗ 13.11
static var pumpkin_wild_field: bool = true

## ТЗ 14.11.2026 (п. 5, «ветрянка» красного): план ИИ раздаёт отряду атаку не на ОДНУ модель, а каждому — бойца того же чужого отряда у его места в разметке со штрафом за назначенных (EnemyAI._spread_pick); false — весь отряд на одну модель
static var red_spread_targets: bool = true
## ТЗ 14.11.2026 (п. 5): очередь у полного замка встаёт строем — прямоугольник лицом от замка, ряды по удалению, шаг HEAL_WAIT_SPACING (GameManager._heal_wait_grid); false — смещение от центра с зажимом 4 м (ком/кольцо у кромки)
static var heal_wait_form: bool = true
## ТЗ 14.11.2026 (второе письмо, п. 2, «перестают бить и отплывают»): сносимый массой боец с личной целью за досягаемостью берёт ближайшего чужого на длине оружия и под замком игрока (Unit._process_attack); отряд в «Яростной атаке» [R] массой не сносится (GameManager._rage_squad); false — как 13.11 (стенд qa_melee_stall)
static var melee_reach_fight: bool = true
## ТЗ 14.11.2026 (новое письмо, п. 5, «38 FPS у пустого пня»): подтягивание к ПОСТРОЙКЕ — аренда ядра «к точке перед стеной» на скорости подтягивания (Unit._arm_pullup_building); без неё у здания нет строки цели, и толпа за кольцом шла полным автоматом каждый тик (зонд qa_lair_assault); false — как прежде
static var bld_pullup_core: bool = true
## ТЗ 14.11.2026 (третье письмо, узел 3, «[A] по пню — 38 FPS»): [A] по чужой ПОСТРОЙКЕ — марш с боем отрядами к точке перед стеной (SelectionManager._am_goal_dest), постройка — цель группы: у стены бьёт порция по ёмкости кольца, остальные ждут строем (SquadCommander._goal_turn); false — ПКМ по постройке всей армией (am_click_target)
static var am_building_goal: bool = true
## ТЗ 14.11.2026 (третье письмо, узел 1, «рыхлый отряд целиком отплывает»): снос массой и удержание «не шагать навстречу» — только у ЛИНИИ КОНТАКТА (упёрся или чужой на длине оружия + 1.5 м, точно по ядру), тыл без контакта не сносится и идёт к фронту — гармошка (GameManager._mass_drift_apply); false — снос и удержание всему отряду с первого упёршегося (рыхлый тыл в 10 м плыл назад и стоял)
static var mass_front_only: bool = true
## ТЗ 14.11.2026 (третье письмо, узел 1): при mass_front_only удержание «не шагать навстречу» — у бойца с чужим не дальше длины оружия + столько метров (остальные сносимые доступают сами); замер qa_mass_push/qa_loose_squad: 0.5 — снос 0.60 м (C2 красный), 1.5 — «тупят» 13-26 %, 1.0 — снос 1.91 м и «тупят» 1-4 %
static var mass_hold_band: float = 1.0
## ТЗ 14.11.2026 («FPS при приказе большой группе»): приказ движения игрока раздаётся дёшево — точка с суши не пересаживается второй раз (Unit.order_landed), скан билета прохода — раз на отряд (GameManager.squad_no_foe_within), прямая своя дорога без A* (squad_leg), остаток сверх бюджета — очередью по отрядам (SelectionManager._order_q); false — как прежде, всё в кадр клика
static var order_batch: bool = true
## Бюджет раздачи приказа движения за кадр, мс (отряд целиком; первый отряд — всегда)
static var order_batch_ms: float = 2.5
## Очередь раздачи покрывает и растяг ПКМ (линия), и ПКМ-атаку большой группой (ТЗ 20.11.2026: клики 50-110 мс); малый клик (меньше order_batch_min_men бойцов) раздаётся сразу, как раньше
static var order_batch_line: bool = true
## Указатели приказов (кольца цели и точки хода) при большом выделении пересобираются реже: период 6 кадров + 1 на 60 выделенных бойцов, потолок 30 (ТЗ 20.11.2026: 7.7 мс в каждом шестом кадре при выделенной армии)
static var order_marks_adaptive: bool = true
## Периодика хвоста физтика (масса, пыль столкновений, марш-аудио) переносится на следующий кадр, если хвост в этом кадре уже потратил 2 мс (ТЗ 20.11.2026: пики «тик:хвост» 8-9.5 мс от совпадения таймеров)
static var tail_spread: bool = true
## Точка патруля гнолла выносится из непроходимой клетки (лес-стена, вода) через nearest_passable (ТЗ 20.11.2026: 180 nav_loop и 30 вызволений за партию у трёх стай)
static var gnoll_patrol_passable: bool = true
static var order_batch_attack: bool = true
## Партия .exe 30.11.2026 (рывок на клике атаки / [A] у брода): запись очереди раздачи — отряд — исполняется по бойцам, пока есть бюджет кадра order_batch_ms; остаток уходит в голову очереди на следующий кадр (SelectionManager._ob_each). Было: отряд целиком за кадр, 6-7 мс в среднем и до 15-18 мс на отряд у брода; false — как было
static var order_batch_split: bool = true
## Бюджет раздачи за кадр при order_batch_split, мс: больше — армия получает приказ быстрее, но кадры после клика тяжелее (3.5 мс: 41 отряд у брода — ~1.3 с, +3.5 мс к кадру)
static var order_batch_split_ms: float = 3.5
## Партия .exe 30.11.2026: обратная связь клика [A] (контуры разметки, места, значок над отрядами) рисуется в следующем кадре, а не в обработчике ввода; false — как было
static var click_feedback_defer: bool = true
## Партия .exe 30.11.2026: список отрядов выделения считается раз на кадр и версию выделения (SelectionManager.selected_squad_ids), «идёт в замок» — раз на отряд, а не на бойца (drop_castle_bound); false — как было
static var click_sel_memo: bool = true
static var order_batch_min_men: int = 150
## Партия .exe 01.12.2026: колокол «рабочие в замок» раздаёт приказ порциями по 3 за кадр (false — всем в кадре клика: 70 рабочих = ввод 29 мс)
static var shelter_slice: bool = true
## Партия .exe 01.12.2026: порция рождения spawn_slice_n — ОДНА НА КАДР на все постройки (false — у каждой постройки своя: два барака в кадре = 20 бойцов, хвост кадра 22 мс)
static var spawn_slice_shared: bool = true
## ТЗ 14.11.2026 (третье письмо, утверждённая архитектура пуша): УЗЛЫ СВАЛКИ — пары контакта отрядов в ядре (ArmyCore.PushContacts), связные группы, вес «живые × род × мораль × стойка» с вливанием и рывком, сглаженный баланс P с мёртвой зоной, гармошка проигравшего до половины глубины, наступление победителя, «Защита» несдвигаема при живом переднем ряде (GameManager._push_nodes_tick); false — снос 10.11 (_sweep_mass: свой круг 14 м, перевес 1.3)
static var push_nodes: bool = true
## ТЗ 14.11.2026 (третье письмо, узел 2, «красные гибнут поштучно на своей половине»): отходящий в замок отряд ИИ, которого НАГНАЛИ (≥2 бойцов под ударом игрока за 1.5 с и чужой в 4 м от ударенного), разворачивается и дерётся ВСЕМ отрядом (EnemyAI._retreat_turn) и 12 с отход не начинает; false — как прежде: отход спиной (без ответа и авто-агро) до ворот, «в бою» его не видел никто — у отходящего нет цели, squad_engaged = 0
static var red_retreat_turn: bool = true
## Наступление победителя в узле свалки (push_nodes): фронт стороны с P ≥ мёртвой зоны идёт за отходящим (режим 3); false — победитель стоит, отходит только проигравший
static var push_follow: bool = true
## 01.12.2026: гармошка расправляется — вне проигрыша тыл отходит до строевой глубины (GameManager.PUSH_CMP_RELAX), и следующий толчок снова сжимает строй, а не пятит его целиком
static var push_cmp_relax: bool = true
## 01.12.2026 вечер, решения владельца по гармошке: сжатый до предела отряд пятится медленнее (GameManager.PUSH_BLOCK_SLOW)
static var push_block_slow: bool = true
## «Защита» упруго поджимается до PUSH_WALL_CMP_MIN глубины и стоит (РАЗВОРОТ «массой не сдвигается» 14.11)
static var push_wall_cmp: bool = true
## победитель наступает гармошкой: перед впереди, строй тянется до PUSH_EXT_MAX, тыл догоняет
static var push_win_cmp: bool = true
## 01.12.2026 вечер: скачка конницы громче на AudioManager.GALLOP_LOUD_DB (6 дБ) — «в игре почти не слышно»
static var gallop_loud: bool = true
## 01.12.2026: выстрел баллисты башни — два свиста (ballista_shot_01/02.mp3) вразнобой; false — прежний синтез
static var ballista_whoosh: bool = true
## ТЗ 15.11.2026 (скриншот 00:21, «отряд копейщиков идёт кучей»): план красного ИИ с целью дальше AI_FORM_APPROACH_M от центра отряда (и никто ещё не рубится) ведёт отряд КИРПИЧОМ к точке AI_FORM_STANDOFF_M перед целью, атака — следующим тактом с места (EnemyAI._form_approach); false — command_attack каждому бойцу с любой дистанции (каждый идёт своим путём и темпом — «куча»)
static var ai_form_approach: bool = true
## ТЗ 15.11.2026 (п. 5, очередь отстройки руин): ПКМ рабочими по своей руине при уже идущей отстройке другой руины (или с Shift) ставит новую площадку в ОЧЕРЕДЬ рабочих (Worker._build_queue), а не перебивает текущую; цена — build_cost_for (как у новой), нет ресурсов — отказ с подсказкой, клик съеден; false — каждый клик по руине снимает рабочих на новую площадку, цена — базовая building_cost, отказ проваливается в марш
static var ruin_rebuild_queue: bool = true
## ТЗ 15.11.2026 (п. 3, башни): нижняя панель башни — только HP и кнопки улучшений; обзор, гарнизон, укрепление, баллиста и описание — карточкой при наведении на портрет (HUD._tower_card); false — три строки в шапке (ТЗ 14.11)
static var tower_panel_compact: bool = true
## ТЗ 15.11.2026 (п. 4): выбрана своя башня — курсор-стрела сразу и всюду, оперение зелёное/красное по досягаемости; башня с баллистой считается стрелком в прицеле, досягаемости и ручном приказе (SelectionManager._fort_fire_range, Ballista.order_target); false — стрела только у башни со стрелками на крыше
static var tower_aim_cursor: bool = true
## ТЗ 15.11.2026 (аудит CPU): радар выдаёт стрелку цель только на RADAR_REACH_MARGIN м внутри его дальности — дебаунс «радар выдал на кромке — боец бросил» (лучник до 28 смен/мин); false — по самой кромке
static var radar_reach_margin: bool = true
## ТЗ 15.11.2026 (аудит .exe: объекты 24.9 → 95 тыс. за партию при ровных узлах): реестр тел к подъёму и кучи тел чистятся при добавлении (CorpseRenderer._raisable_add, _piles_gc) — без монаха их не читал никто, и каждое павшее тело человека жило до конца партии; false — чистка только чтением монаха
static var raisable_gc: bool = true
## ТЗ 15.11.2026: ПКМ игрока по далёкой цели (> PLAYER_FA_DIST) пешим рукопашным отрядом — сперва подход коробкой к точке перед целью, атака с замком по приходу/контакту (SelectionManager._fa_*); false — command_attack каждому сразу
static var player_form_approach: bool = true
## ТЗ 15.11.2026: мечники в «Защите» под приказом атаки игрока за 10 м до цели (6 м без «Яростной атаки») всем отрядом бросают стену щитов и идут в рывок, «Защита» возвращается после боя (GameManager._sweep_wall_charge, Warrior.start_wall_charge); false — идут под щитами до контакта
static var wall_charge: bool = true
## ТЗ 18.11.2026 (письмо 12): срыв из «Защиты» в рывок — и под [A] (отряд на марше с боем), и у двуручников (щита нет: облегчённая серия или «Ярость»); false — только мечники под прямым ПКМ
static var wall_charge_am: bool = true
## После срыва из «Защиты» отряд столько секунд давит сильнее (напор и сдвиг ×WALL_LIGHT_PUSH_MULT и после конца серии ударов): рубка не стоит на месте; 0 — только пока идёт серия
static var wall_push_sec: float = 10.0
## Вес отряда в узле свалки (push_nodes) на время окна wall_push_sec после срыва в рывок: фронт едет на врага, а не стоит в клинче; 1.0 — без прибавки
static var rush_push_k: float = 2.5
## ТЗ 18.11.2026 (письмо 13, «враги отлетают как резиновые мячики»): пехота не двигает чужого бойца КАЖДЫМ ударом (и не бросает его в серии ярости/срыва) — строй теснит только масса узла свалки (push_nodes), плавно и единым фронтом; конница, гиганты и одиночки — как было. false — толчок на удар как был
static var push_mass_only: bool = true
## ТЗ 15.11.2026 («идут неестественно медленно»): темп колонны [A] (Unit.pace_mult 0.75/1.25) живёт PACE_TTL_MS без подтверждения командиром и снимается сам — отряд, вышедший из [A] мимо cancel_squad, не остаётся на 0.75 шага; false — темп держится до явного сброса
static var pace_ttl: bool = true
## ТЗ 15.11.2026 («лучники перестают стрелять по идущему на них»): линия стрельбы (SquadCommander._archers_fire_line) не снимает с цели стрелка, который уже стреляет по врагу в дальности, — в линию идут только не достающие; false — стреляющий с ячейкой дальше 2.5 м уходит перестраиваться
static var fire_line_keep_shooters: bool = true
## Масс-прогоны 15.11.2026: клик [A] большой группой при order_batch — точка [A] отряда, чей марш ждёт в очереди раздачи, берётся после раздачи (SquadCommander.am_order_landed), до неё командир ждёт; false — точка = место, где отряд стоит, и режим [A] снимается «по прибытии» у всей группы
static var am_dest_after_queue: bool = true
## Масс-прогоны 15.11.2026: тишина волны орды (12 с → домой) не копится, пока хоть один её отряд в бою (GoblinAI._wave_engage); false — считаются только враги в 45 м от точки цели, и волна, встреченная в поле, уходит домой из рубки
static var wave_calm_by_fight: bool = true
## Масс-прогоны 15.11.2026: конный командир орды не уводит на разгон/отход всадника с чужим телом на длине руки — тот рубится дальше (CavalryCommander._move_squad); false — приказ хода всем, упёршиеся «бегут на месте»
static var cav_contact_fights: bool = true
## ТЗ 15.11.2026 (залп лучников): готовый стрелок, прождавший окно залпа дольше VOLLEY.patience_ms, стреляет сам и подгоняет перезарядку к следующему залпу; при цели в дальности меньше чем у 70 % живых потолок ожидания VOLLEY.force_partial_ms; отряд меньше VOLLEY.min_men или с долей достающих ниже min_able_frac стреляет по готовности (unit_stats_config.VOLLEY); false — ждут окна без срока, потолок 2.5 с
static var volley_patience: bool = true
## ТЗ 15.11.2026 (тыл идёт в атаку сквозь свои ряды): атакующий с целью дальше длины оружия + ALLY_PASS_DEPTH проходит между бойцами чужого союзного отряда, который не рубится, с узким полом (ArmyCore.SetAllyPass); дерущихся не продавливает; false — пол по габариту идущего (конница за своей линией стоит)
static var ally_pass: bool = true
## ТЗ 15.11.2026: красный «?» не зажигается у отряда, стоящего в очереди за дерущимися своими (цель в 14 м и её отряд бьют — StateMarkers._queued_behind); false — вторая линия у занятого фронта получает «?» как тупик
static var stall_mark_queue: bool = true
## ТЗ 15.11.2026 (чардж конницы и свиноконницы): прорыв по импульсу — энергия и глубина растут с разгоном (charge_penetration_power), каждое тело на пути отнимает энергию и долю скорости (push_velocity_decay), пехота разлетается вбок импульсом (infantry_scatter_force), всадник не встаёт о тело после лимита растоптанных; false — прорыв 11.11: постоянная скорость, тело после лимита — стена
static var charge_momentum: bool = true
## ТЗ 16.11.2026 (таран по эталону Total War): всадник в прорыве вязнет в чужом строю — проходит внутри тел charge_wedge_depth метров с плавным затуханием скорости и встаёт там же в рубку; раскиданная без урона пехота падает, её соседей отжимает веером от оси коня; false — проезд 15.11 (charge_run_dist насквозь, раскиданные стоят)
static var cav_wedge: bool = true
## ТЗ 16.11.2026 (шестое письмо): урон тарана — по физическому контакту: удар с разгона площадного урона не наносит, всадник уходит в прорыв и бьёт (урон, отлёт, падение) того, в кого въехал конём, в такт касания, с силой от остатка импульса; false — удар по кругу charge_splash в кадре контакта (первый ряд насмерть, второй — доля запаса и отлёт)
static var cav_contact_charge: bool = true
## ТЗ 16.11.2026 (седьмое письмо, п. 2): живой щит — таран конницы (круг удара, толчок соседей, веер, прорыв) действует только на отряд, в который пришёлся; бойцы другого отряда за ним не получают ни урона, ни отлёта, а их тела останавливают прорыв; false — круг и прорыв не различают отрядов (удар по копейщикам раскидывал лучников за ними)
static var charge_shield: bool = true
## ТЗ 16.11.2026 (письмо 11, «живой таран»): копья останавливают натиск, только если копейщик СТОИТ (в «Защите» — 0.3 с, иначе spear_brace_sec без шага своими ногами; не бежит, не отходит, не лежит) и удар пришёл в лоб СТРОЯ (курс разметки, без неё — взгляд бойца); идущий, бегущий, атакованный с фланга/тыла — обычная пехота; false — прежнее «любой копейщик лицом к удару»
static var spear_brace: bool = true
static var spear_brace_sec: float = 1.5
## Взаимный удар в лоб на упёртые копья: всадник вклинивается на spear_wedge_m, теснит и валит первый ряд (доля контактов spear_front_kill — копейщик убит, spear_front_wound — ранен на spear_front_wound_frac запаса и сбит), сам получает контрудар (доля spear_counter_kill всадников гибнет, остальные теряют spear_counter_wound запаса; с «Приёмом копья» гибель ×3) и встаёт в рубку; false — прежние волны (50 % запаса / каждый второй насмерть, копейщики целы)
static var spear_mutual: bool = true
static var spear_counter_kill: float = 0.11
static var spear_counter_wound: float = 0.20
static var spear_front_kill: float = 0.17
static var spear_front_wound: float = 0.17
static var spear_front_wound_frac: float = 0.45
static var spear_wedge_m: float = 1.0
## «Приём копья» ×3 по КОННИЦЕ — только контрударом при встрече натиска (spear_mutual); в затяжной рубке копейщик бьёт всадника обычным уроном; по троллям, тушам и Свинобоссу ×3 остаётся; false — ×3 каждым ударом и по коннице
static var spear_cav_counter_only: bool = true
## Затаптывание: вперёд отлетает только принявший удар на острие коня; стоящие у траектории (ближе trample_fall_r от оси) не разлетаются вбок, а падают и встают, доля trample_side_kill гибнет под копытами; false — соседей отжимает вбок стоя, раскиданные летят вбок
static var cav_trample_fall: bool = true
static var trample_fall_r: float = 1.0
static var trample_side_kill: float = 0.06
## ТЗ 16.11.2026 (письмо 12, скриншоты): в мечников, рыцарей, лучников конница ВЛЕТАЕТ НАСКВОЗЬ — не вязнет и не встаёт на глубине charge_wedge_depth (проезд charge_run_dist, гасит только импульс); останавливают её только упёртые копья; false — вклинивание 16.11 с остановкой внутри строя
static var cav_fly_through: bool = true
## ТЗ 17.11.2026 (письмо 13, п. 1): сбитые с ног встают вразнобой — срок лежания ×0.7…1.5 по бойцу (false — все разом); после подъёма ошеломление stand_stun_sec секунд (не бьёт, не идёт, конницу в прорыве не держит; мигает, над отрядом белый «!» на 2 с), 0 — нет
static var knock_stagger: bool = true
static var stand_stun_sec: float = 1.0
## П. 3: конницу и свиновсадников не сбить с ног (урон и толчок остаются); false — падают, как пехота
static var cav_no_knockdown: bool = true
## П. 6: за столько секунд до расчётного контакта всадник на разгоне переходит на ленту атаки (копья вперёд) и держит её до удара; 0 — нет
static var charge_lance_sec: float = 0.8
## П. 4: мечники, двуручники и конница проходят сквозь своих копейщиков и стрелков ДРУГОГО отряда, даже дерущихся (те чуть расступаются — van_yield_m, м толчка вбок; 0 — без толчка)
static var van_pass: bool = true
static var van_yield_m: float = 0.22
## П. 2: конница под приказом хода расталкивает чужую пехоту и выезжает из свалки (кого отжимает, кого бросает, кого топчет); копейщик лицом к всаднику — стена. plow_speed_k — доля скорости, plow_throw/plow_trample — доли брошенных и растоптанных, plow_dmg — урон растоптанному долей запаса
static var cav_plow: bool = true
static var plow_speed_k: float = 0.6
static var plow_throw: float = 0.28
static var plow_trample: float = 0.12
static var plow_dmg: float = 0.35
## П. 5: свиноконница орды рубится до конца — из первой рубки выходит только от копий в лоб и при потере половины отряда (смена вектора удара); false — прежние выходы по времени 4 с, потерям 20 % и «увязли»
static var boar_fight_on: bool = true
## П. 6: на взводе разгона всадник берёт цель в своей полосе (отряд идёт параллельно, а не разлетается по чужому строю), полосы сжаты к центру отряда в charge_fist_k раз; false — цели как были
static var charge_fist: bool = true
static var charge_fist_k: float = 0.8
## ТЗ 17.11.2026 (лучники под [A]): повторный ПКМ рядом с кликом [A] в течение 0.9 с — тот же приказ, а не обычный ход, отменяющий марш с боем (SelectionManager._am_repeat_click)
static var am_repeat_guard: bool = true
## Стрелки под [A] замечают чужую постройку с дальности лука и вне сектора марша (было 12 м и ±60° по ходу)
static var am_archer_bld_range: bool = true
## Жалоба 20.11.2026: отряд лучников под [A], у которого в (дальность лука + 28 м) дерётся свой отряд, сам подходит строем на рубеж стрельбы за тыл своих (было: «дошёл» до точки [A] за фронтом и встал в покой за дальностью, не стреляя)
static var am_archer_support: bool = true
## Жалоба 20.11.2026: отряд лучников игрока, дошедший по [A], остаётся в дозоре до следующего приказа — бой своих в (дальность + 28 м) заново взводит [A] «где стою» (подход на рубеж стрельбы); «Защита» с места не сходит
## ВЫКЛЮЧЕНО по решению владельца 21.11.2026: дошедшие лучники стоят и бьют тех, кто в радиусе, никуда не ходят
static var am_archer_watch: bool = false
## ТЗ 21.11.2026 (решение владельца по лучникам): поддержка своих (am_archer_support) — только на марше [A] по ходу движения; дошедший до точки отряд стрелков с места не сходит и бьёт тех, кто в дальности лука
static var am_archer_hold_at_dest: bool = true
## Жалоба 20.11.2026: линия стрельбы за своим фронтом — шеренг столько, чтобы последняя была не дальше 0.95 дальности лука (было: 2-3-я шеренги ложились за дальность и молчали)
static var fire_line_rows_reach: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 5): кнопка [A] панели команд горит, пока у выделения выполняется марш с боем (HUD._tick_squad_cmd_live, раз в 0.25 с; горит и когда идёт часть выделения); false — ряд перекрашивается только по событиям (клик [A] гасил кнопку до постановки на учёт)
static var am_button_live: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 5): [A] игрока снимает «Защиту» — отряд переводится в «вольно», как кнопкой стойки, и по прибытии стойка не возвращается (SquadCommander._drop_defense); РАЗВОРОТ «[A] в Защите» 31.10 (ручка am_keep_defense и _def_forced сняты 23.11.2026 как недостижимые); false — на марш «Защита» снимается и возвращается по прибытии (28.10)
static var am_drop_defense: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 5): командир [A] не сворачивает на бегущего в панике (белый флаг) позади курса приказа, стрелки — и на бегущего за дальностью; добивание бегущих не держит отряд «в бою» (SquadCommander._flee_skip/_any_engaged); false — прежнее
static var am_no_panic_chase: bool = true
## Отряд под [A], которого бой унёс дальше 16 м от его точки, не считается «прошедшим точку» и возвращается к ней маршем с боем (было: оставался стоять, где кончился бой)
static var am_passed_near: bool = true
## Хвост шлюза 16.11.2026: отряд, чью гибель первым заметил геттер squad_members (в кадре смерти последнего), получает событие «отряд выбит» (клич победителя, хор орды) до распуска; false — распускается молча, событие теряется
static var squad_wiped_by_getter: bool = true
## Хвост шлюза 16.11.2026: после обрыва поводка погони боец, идущий на пост, 5 с не перехватывает чужого по таймеру (только по упору телом) — перехват брал того же врага и ставил новый якорь поводка в точке обрыва, отряд уходил на 2 поводка (qa_squad_leash_test C); false — перехват сразу
static var leash_no_reintercept: bool = true
## Хвост шлюза 16.11.2026: план красного ИИ, не розданный очередью до следующего такта, возвращает отряду «приказ не отдан» (EnemyAI._apply_orders) — иначе отряд стоял у ворот в «вольно» и ждал подталкивания с остыванием; false — выброшенный хвост очереди числится розданным
static var ai_plan_lost_reissue: bool = true
## Хвост шлюза 16.11.2026: слепок бойцов автосейва пишется по индексу в заранее размеренные колонки, координаты тройками, блок рабочего только рабочим (SaveLoadManager._capture_units; результат побитно прежний); false — прежний цикл с append
static var save_fast_units: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): нерозданный план красного не выбрасывается и не переиздаётся заново, а продолжается с того бойца, где остановился, первым в новой очереди (EnemyAI._apply_orders); false — хвост очереди выбрасывается и переиздаётся целиком (ai_plan_lost_reissue)
static var red_plan_carry: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): места рубежа, волны и наступления красного раздаются отрядам по близости к прежней точке, роли рубеж/патруль держатся за отрядом (EnemyAI._stable_match); false — по номеру в списке (сдвиг номеров гонял отряды по линии)
static var red_stable_slots: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): волна, сбор и наступление красного встают БЛОКОМ — один якорь (привал RedMarch / цель / точка сбора) и замороженный курс, места отрядов кирпичом по роду (копья в центре, ударная пехота по флангам, лучники сзади, конница крыльями) и держатся за отрядом (scripts/ai/RedFront.gd); false — каждому отряду своя точка сдвигом рода от цели
static var red_front_block: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): приоритеты целей красного по роду (ai_start_army_limit.RED_TARGET_PRIORITY) — и в плане отряда, и в скане бойца (режим 3 ядра); false — ближайшая цель
static var red_target_prio: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): патруль красного меняет точку дуги не чаще RED_PATROL_HOLD_SEC и только на соседнюю (маятник; было каждые PATROL_DWELL 12 с со скачком через весь участок); false — прежний таймер
static var red_patrol_calm: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): снимок армии игрока у красного ИИ (EnemyAI._pu_snap) хранит в ячейке 45 м ВСЕХ бойцов — прежний `(cv as PackedInt32Array).append` писал в копию, и в ячейке оставался только первый (цели, угрозы и приоритеты видели одного бойца на 45 м); false — прежний снимок
static var red_pu_cells_fix: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): сбор красного после боя без качелей — отряды у своей точки роли не собираются, новый сбор отряда не раньше RG_COOLDOWN_SEC, место сбора/конец сбора там же, где стоит, — плана заново нет (RedTactics._maybe_regroup/_clear_rg); false — прежний сбор
static var red_regroup_calm: bool = true
## ТЗ 20.11.2026 (четвёртое письмо, п. 3): рубеж красного без перестановок — шаг рубежа с гистерезисом по числу отрядов (RED_LINE_STEP_HYST), отряд остаётся на прежнем месте, если новое ближе RED_LINE_KEEP_FRAC шага (EnemyAI._command_squads_defensive); false — шаг и места пересчитываются каждый такт
static var red_line_steady: bool = true
## ТЗ 21.11.2026 (дожим красного): стоящий у своей точки отряд рубежа не подталкивается повторно (одно дособирание кирпича на план), центр рубежа держится, пока сдвиг < 12 м, курс — пока поворот < 8° (было: «подталкивание (точка та же)» 12-14 и «сдвиг точки 8-10 м» 4-9 за окно на save_1)
static var red_line_calm: bool = true
## ТЗ 21.11.2026 (разбор повторов, вариант 1): ответный удар раскладывает места внутри рода по близости к прежним (_stable_match), курс удара держится, пока поворот < RED_RETAL_TURN_DEG (EnemyAI._command_retaliation); false — номер места = порядок в списке, курс от центра армии каждый такт
static var red_retal_stable: bool = true
## ТЗ 21.11.2026 (вариант 2): та же роль переиздаётся сдвигом точки не чаще RED_REISSUE_SAME_SEC от прошлого плана, если точка ушла меньше RED_REISSUE_BIG_M от той, куда отряд уже идёт (EnemyAI._set_role); false — любой сдвиг > 8 м сразу
static var red_reissue_cooldown: bool = true
## ТЗ 21.11.2026 (вариант 3): подталкивания нет раньше RED_NUDGE_AFTER_PLAN_SEC после свежего плана (EnemyAI._nudge_ok); false — подталкивание через такт после сдвига
static var red_nudge_after_plan: bool = true
## ТЗ 21.11.2026 (вариант 4): режим армии после часа штурма — защёлка: в волну при army_ready, обратно на рубеж только когда армия ниже RED_ASSAULT_KEEP_FRAC порога волны; в каждом режиме не меньше RED_MODE_MIN_SEC (EnemyAI._assault_time); false — рубеж ↔ сбор по порогу каждый такт
static var red_no_army_swing: bool = true
## ТЗ 21.11.2026: конница в блоке красного держит свой фланг (сторона по прежнему месту, новая — на более короткое крыло; RedFront.layout); false — по чётности номера, отряд перебегал с крыла на крыло на 80+ м
static var red_block_cav_side: bool = true
## ТЗ 21.11.2026 (разгрузка CPU): простой штаб красного (scripts/ai/RedHQ.gd) — новобранцы ОДНИМ приказом встают на сбор у базы, пачка 1-2 отрядов получает ОДИН [A] на точку (пень → брод → два рудника → база игрока → база орды), дошедшие держат точку в «Защите» без новых приказов; роли, ответный удар, тактика и блок волны не работают; рабочих до 100; false — прежний ИИ с ролями
static var red_hq_simple: bool = true
## ТЗ 22.11.2026 (партия .exe, п. A): волна простого штаба орды не бросает [A] — без ложного отхода (feint давал отход 100/100), «тишина» у точки цели не копится и срок волны не истекает, пока отряды идут маршем [A]; дорога домой снимает режим [A] у командира; false — прежнее
static var horde_simple_steady: bool = true
## ТЗ 22.11.2026 (п. C): красный ставит склад у СКОПЛЕНИЯ дальних делянок (не у медианы всех дальних — она ложилась между лесом и рудником), место кольцами вокруг, потолок ECO_STOREHOUSES_NEAR (цена — как у игрока); false — медиана и ECO_STOREHOUSES
static var red_store_near: bool = true
## ТЗ 22.11.2026 (п. B): точка [A] простого штаба красного (и орды) вписывается в карту и на проходимое ДО раздачи мест (squad_inside по габариту строя), а точка марша — середина вписанных мест: рубежи по ±14-21 м вбок у рудника под кромкой карты лежали за краем, места зажимались на 25 м, и командир [A] переиздавал марш всему отряду каждые 3 с (600 приказов за 30 с, «бегают по пустой карте»); false — прежнее
static var red_am_fit: bool = true
## ТЗ 22.11.2026 (п. B, страховка в SquadCommander): отряд [A], которому марш переиздан «потерянным»/«застоем» AM_LOST_FIT_N раз подряд без продвижения, берёт точкой середину своих мест — недостижимая точка больше не крутит марш вечно (у всех сторон); false — прежнее
static var am_lost_fit: bool = true
## ТЗ 21.11.2026 (разбор партии, п. 1а): командир [A] не переназначает бойца, у которого враг уже на длине оружия + 1 м (SquadCommander: squad_attack_squad/фронт на фронт); false — переназначает, если тот не из пары
static var am_keep_engaged: bool = true
## ТЗ 21.11.2026 (п. 1б): подход к угрозе (_assist_move) не шлётся отряду, у которого рубится не меньше AM_BUSY_FRAC бойцов; false — шлётся
static var am_assist_busy: bool = true
## ТЗ 21.11.2026 (п. 1в): марш [A] после стычки назад не ведёт, если точка позади больше чем на 45° от курса (AM_RESUME_BACK_COS) — строится на месте; false — прежние 75° — ВЫКЛ 21.11: краснит qa_tz1120am A2/B2 (откат 7.9 м)
static var am_resume_back45: bool = false
## ТЗ 21.11.2026 (п. 2): проверка «стою на месте в шаге от удара» — для всех родов (было только конница): сдвиг < 0.15 м с прошлой проверки — бить ближайшего врага в длине оружия + 0.8 м, а не тянуться к своей цели (Unit, pull_keep_stuck) — ВЫКЛ 21.11: краснит qa_target_lock A5 (цель замка не добивается)
static var pull_stuck_all: bool = false
## ТЗ 21.11.2026 (разгрузка CPU): орда думает реже — такт вожака 1 → 2.5 с, снимок поля штаба 3 → 7.5 с, пересмотр плана по событию 4 → 10 с, тот же приказ тому же отряду не чаще 7.5 с (GoblinAI.CALM_K), фронт орды: снимок 3 → 6 с, повтор удара вставшему 6 → 12 с (HordeFront); false — прежние сроки
static var horde_calm: bool = true
## ТЗ 21.11.2026 (четвёртое письмо, п. 1): простой штаб орды по образцу red_hq_simple — волна на месте получает ОДИН [A] на точку интереса группами по 1-3 отряда (у каждой группы своя точка), без пересмотра плана, фронта орды и якоря брода; вставшему без дела вне точки — тот же [A] не чаще 30 с (GoblinAI._simple_tick)
static var horde_hq_simple: bool = true
## ТЗ 21.11.2026 (письмо UI, п. 1): во всех древах кузницы нет диагональных стрелок, в двух нижних рядах нет горизонтальных связок (и стрелки C → D) — нижние ряды открываются только сверху; false — связи ТЗ 14.11 (forge_links_all). РАЗВОРОТ 24.11.2026 (решение владельца по REPORT_2026-11-23, п. 1): false — диагонали между рядами и ↔ в нижних рядах снова есть, путь изучения не обрывается
static var forge_links_trim: bool = false
## ТЗ 24.11.2026 (скриншоты 142415 / 233058): связи кузницы строго по зелёным меткам владельца — ↔ A-B и B-C в рядах 1-4, диагонали только ромбом B2 → A3/C3 → B4, C → D во всех рядах; сплошной сетки диагоналей нет (forge_config.MARKED_DIAGS); false — сетка forge_links_all/forge_links_trim
static var forge_links_marked: bool = true
## ТЗ 23.11.2026 (кузница, скриншот с зелёными пометками): каждая связь древа — стрелка с наконечником в обводке, выведенная из данных (вертикаль prerequisites ↓, связка link ↔, диагональ diag_ids, ворота ряда C → D во ВСЕХ рядах — снимает сокрытие C → D ручки forge_links_trim, сама зависимость row_gate не менялась); цвет: зелёный — путь открыт, серый — закрыт (HUD._draw_forge_arrows_v2); false — прежние стрелки
static var forge_arrow_heads: bool = true
## ТЗ 21.11.2026 (п. 1): вкладки кузницы двуручника, всадника и катапульты закрыты замком, пока не изучено улучшение замка (keep_twohand / keep_stable / keep_siege) — игрок
static var forge_tech_lock: bool = true
## ТЗ 21.11.2026 (п. 7): рудник берут ЗАХВАТОМ, а не ударами — авто-агро и цепочка замка на постройке не берут рудник целью, свои по своему руднику не бьют, после захвата атакующие его бросают; ПКМ игрока по чужому руднику по-прежнему бьёт
static var mine_capture_no_hit: bool = true
## ТЗ 21.11.2026 (п. 8): лечение в гарнизоне не дольше 90 с у пехоты и 120 с у конницы — темп лечения и пополнения подтягивается под потолок (Castle.HEAL_CAP_*); false — прежние 1.43 HP/с и 3.5 с на модель
static var garrison_heal_cap: bool = true
## ТЗ 21.11.2026 (п. 4): подсветка кучи руды — овал по повёрнутой раскладке (ось кучи, а не габарит по осям мира, который у повёрнутой кучи выходил кругом), вытянутость не меньше 1.35
static var ore_oval_rot: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 1): отряд, выпущенный из крепости, строится с шагом своего рода (двуручники ×1.5, всадники ×2.2) — раньше выходил базовой сеткой 0.35 и стоял вдвое теснее нанятого
static var release_spacing_kind: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 2): курсор полосы родов не теряется при пересчёте выделения — подвыбор того же рода сохраняет развёрнутый род (жёлтая рамка на нём, кнопка Tab спрятана)
static var tab_keep_cursor: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 2): Tab на рабочих полосы родов только ставит курсор (панель построек), лента рабочих сверху открывается ЛКМ по ярлыку рабочих
static var worker_ribbon_click: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 3): туша не тормозит от дальних выстрелов — удар стрелка с крыши/из гарнизона и дальний обстрел на марше не разворачивают её на стрелка
static var big_no_brake: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 4): карточка-подсказка кнопки без своей иконки берёт иконку самой кнопки (рабочие загона/рудника, команды)
static var card_icon_auto: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 5): жёлтые места приказа рисуются после раздачи очереди order_batch — раньше отложенные отряды показывали места, где они стоят
static var flash_after_queue: bool = true
## ТЗ 21.11.2026 (третье письмо, п. 6): значок атаки у пехоты и конницы — простые скрещённые мечи (у стрелков — стрелы)
static var marker_swords_only: bool = true
## ТЗ 21.11.2026 вечер: двойного ПКМ и [R] у способностей нет — «Яростная атака» и натиск фаланги вызываются только кнопкой на панели отряда и сами в бою
static var rage_hotkeys_off: bool = true
## ТЗ 21.11.2026 вечер: строка «Пример: было → станет» снята из всех карточек
static var card_no_example: bool = true
## ТЗ 21.11.2026 вечер: идущее улучшение найма — светлая зелёная кнопка вместо почти чёрной
static var train_busy_visible: bool = true
## ТЗ 21.11.2026 вечер: кнопка найма рыцаря в крепости — на зелёном фоне, как у рабочих (была серой и казалась неактивной)
static var keep_knight_green: bool = true
## ТЗ 21.11.2026 вечер: [A] замечает чужую постройку с 20 м (было 12) и вбок от хода с 14 м (было 6)
static var am_bld_wide: bool = true
## ТЗ 21.11.2026 вечер: конница орды, ввязавшись в рубку, выходит только при потере половины (выход «копья в лоб» через 1 с снят)
static var cav_fight_to_half: bool = true
## ТЗ 21.11.2026 вечер (РАЗВОРОТ 20.11 «стойка по прибытии не возвращается»): [A] снимает «Защиту» на ход и бой и возвращает её по приходу; так же у отрядов штаба красного и орды
static var am_defense_return: bool = true
## ТЗ 21.11.2026 вечер: дистанции начала рывка «вольно»/ярости, срыва стены щитов и окна разгона конницы ×1.2
static var rush_range_k: float = 1.2
## ТЗ 21.11.2026 вечер: задние ряды догоняют авангард — темп хвоста [A] ×1.4 с отставания 4 м (было ×1.25 с 6 м), подтяжка хвоста к местам ×1.3 (было ×1.15)
static var tail_catch_up: bool = true
## ТЗ 21.11.2026 вечер: у постройки бьют ряды 0-1 рукопашного отряда, задние стоят строем на глубине своего ряда
static var bld_rear_hold: bool = true
## ТЗ 21.11.2026 вечер: правило «свои — не цель» (раскладка фронта [A] по стороне отряда, отказ squad_attack_squad/command_attack по своим) — только для A/B
static var ff_guard: bool = true
## Зонд: стек вызова у отказанного приказа «цель — свой» (Unit.ff_stacks; только headless-зонд qa_ff)
static var ff_trace: bool = false
## ТЗ 22.11.2026, п. Б7: древа всадника и катапульты в кузнице под замком, пока не изучено улучшение замка, открывающее их постройку
static var forge_lock_all: bool = true
## ТЗ 22.11.2026, п. Б6: откат чарджа (15 с) взводится в начале разгона отряда, синхронно с кличем/рывком/копьём; опоздавшие всадники захода разгоняются в окне синхронизации, начавший разгон бьёт без проверки «пройденных метров»
static var cav_cd_on_start: bool = true
## ТЗ 22.11.2026, п. Б2: паника — крупный скруглённый белый «!» со знамя, мигает гирляндой вместе с флагом отряда (белый ↔ флаг стороны)
static var panic_garland: bool = true
## ТЗ 22.11.2026 (день), п. 6: гирлянда без рывков — флаг плавно переливается цвет стороны → белый → цвет стороны (шейдер mix_amt), «!» светится в такт
static var panic_garland_smooth: bool = true
## ТЗ 22.11.2026 (день), п. 6: «!» отхода в крепость того же размера и вида, что у паники, но без мигания
static var retreat_alert_big: bool = true
## ТЗ 23.11.2026, п. 1: белый «!» ошеломления (тролль, туши, натиск конницы) и мягкой паники — тот же крупный скруглённый лист паники 1.35 м, а не мелкий 0.62 м
static var white_mark_big: bool = true
## ТЗ 25.11.2026, п. 3: знак ошеломления (сбитые встали) — КРАСНЫЙ «!»; паника, отход и очередь в лазарет — белые. Подпись — по роду ударившего (Unit.SHOCK_SRC_*)
static var shock_mark_red: bool = true
## ТЗ 23.11.2026, п. 2а: постройки не налезают друг на друга — основание с зазором (build_gap_m) и рисунок на экране (крыша переднего дома не заходит на задний)
static var build_no_overlap: bool = true
static var build_screen_overlap: bool = true
static var build_gap_m: float = 0.5
## ТЗ 23.11.2026, п. 2б: точка постройки — пересечение луча курсора с РЕЛЬЕФОМ, а не с плоскостью y = 0 (здание вставало «выше» клика на высоту/tan 45°)
static var build_ray_terrain: bool = true
## ТЗ 23.11.2026, п. 2: передняя грань кругов фундамента (block_circles) — у земли под низом рисунка, а не BLOCK_FRONT 0.35 (у замка было на 2 м позади нарисованной стены); действует при building_obstacles
static var block_front_draw: bool = true
## ТЗ 22.11.2026 (день), п. 3: отряды, идущие в крепость (поход/очередь лечения), в смешанном выделении не берут приказ — снимаются из выделения и доходят (SelectionManager.drop_castle_bound)
static var castle_trip_keep: bool = true
## ТЗ 22.11.2026 (день), п. 3: клик игрока по чужому бойцу — все выбранные отряды на ЕГО отряд, без раскладки по ширине чужого фронта (SelectionManager, frontline_targets); РАЗВОРОТ раскладки 2026-08
static var click_target_all: bool = true
## ТЗ 22.11.2026, п. Б2: подпись значка при наведении — сразу целиком («Паникует»), без бегущей строки, плашка по длине слова
static var marker_tip_instant: bool = true
## ТЗ 22.11.2026, п. Б1: крайние 4 м брода сверху и снизу — вода (как русло): там не ходят, столкнутый тонет; давление в воду топит за 0.9 с (было 2.5); всплеск +30 %
static var ford_drown_edge: bool = true
## ТЗ 23.11.2026, конница в реке: обход в пакетном шаге (касательная у чужого тела, ствол, фундамент, пол своих) разворачивал проверенный на воду шаг в кромку брода — итог перепроверяется, в воду с суши не входит (ArmyCore.StepWaterRecheck); у конницы шаг и разведение мерят воду ещё и передом корпуса (Unit.CAV_WATER_PAD 1 м, ArmyCore.SetWetPad); зонд qa_cav_ford/Probe
static var step_water_recheck: bool = true
## ТЗ 22.11.2026, п. Б7: при выделении одних рабочих окошко строя [1]/[2]/[3] над мини-картой прячется
static var form_panel_hide_workers: bool = true
## ТЗ 23.11.2026, п. 4: клик по кнопке [1]/[2]/[3] над мини-картой сразу перестраивает ВЫДЕЛЕННЫЕ отряды на месте (тот же путь, что протяжка ПКМ: фронт по передней кромке группы, курс строя, ширина по штату). ТЗ 24.11.2026: кнопки действуют только при 2+ выделенных боевых отрядах (SelectionManager.form_buttons_enabled), при одном отряде или пустом выделении плитки тусклые и клик не делает ничего; клавиши 1/2/3 — как прежде (растяг ПКМ — режим превью, вне его — контрольные группы); false — кнопка всегда только ставит режим
static var form_button_apply_now: bool = true
## ТЗ 22.11.2026, п. Б3: рабочий после сдачи груза берёт у кучи ближайшее свободное место (а не прежнее с дальней стороны — шёл сквозь камни и дрожал)
static var worker_slot_near: bool = true
## ТЗ 22.11.2026, п. Б3: рабочий, зажатый внутри контура кучи по дороге к месту на кольце, через 0.5 с начинает работать там, где стоит (не продирается сквозь камни)
static var worker_pile_stop: bool = true
## ТЗ 22.11.2026, п. Б3: дошедшие под [A] стрелки подходят к бою своих, если он не дальше дальности лука + 10 м (с 21.11 стояли, пока враг не войдёт в дальность сам)
static var am_archer_dest_scan: bool = true
## ТЗ 22.11.2026, п. Б5: прорыв конницы гаснет у упёртого копья сбоку от пути (не протекает в щели между отрядами копейщиков)
static var cav_gap_stop: bool = true
## ТЗ 22.11.2026, п. Б5: стоящий в телах всадник с целью за длиной оружия ищет врага рядом (pull_stuck_all — только для конницы)
static var pull_stuck_cav: bool = true
## ТЗ 22.11.2026, п. Б4: клик несколькими отрядами конницы по чужому отряду — все бьют его («кулак»), без раскладки по ширине чужого фронта
static var cav_fist_click: bool = true
## ТЗ 22.11.2026, п. Б3: «стоят в шаге от удара» — поиск врага в длине оружия у вставшего бойца для красного ИИ и орды (у игрока pull_stuck_all выключена — краснила qa_tz1120am/qa_target_lock)
static var pull_stuck_ai: bool = true
## ТЗ 22.11.2026 (лучники молчат под [A]): стрелок в покое, которому радар отряда (дальность от знаменосца) не дал цели, сам ищет врага в своей дальности — передние ряды и фланг линии стрельбы стояли без цели при враге в дальности; false — только ответ радара
static var archer_own_scan: bool = true
## ТЗ 22.11.2026 (лучники молчат под [A]): линия стрельбы (SquadCommander._archers_fire_line) не уводит на ячейку стрелка, у которого в дальности есть любой враг (не только отряд-цель), — он получает цель и бьёт с места; «не достающими» считаются только те, кому стрелять не в кого; false — уводились все, кто в этот миг не стрелял по отряду-цели
static var fire_line_in_range_stay: bool = true
## ТЗ 22.11.2026 (задние лучники в кашу): свежая линия стрельбы отряда — бронь на FIRE_LINE_HOLD_MS×2; линия соседнего отряда стрелков сдвигается от неё вдоль фронта (не отходя от врага), а не ложится в ту же точку (приказ линии в очереди ещё не переписал посты, free_squad_spot их не видел); false — только free_squad_spot
static var fire_line_reserve: bool = true
## ТЗ 22.11.2026 (лучники молчат под [A]): в режиме залпа готовый стрелок с целью в дальности ждёт окна не дольше Archer.VOLLEY_WAIT_CAP_MS (1.5 с, свой отсчёт, не сбрасываемый миганием «редкого строя» и пропуском опроса) — дальше бьёт сам; false — ожидание держат только порог/потолок отряда и терпение
static var volley_wait_cap: bool = true
## ТЗ 22.11.2026 (лучники молчат): стрелок, бросающий цель, ушедшую за дальность, берёт другого врага в дальности и вне [A] (марш, оставшийся от командира, не продолжается при враге рядом); под ходом игрока (замок хода) — по-прежнему идёт; false — только под [A]
static var archer_retarget_any: bool = true
## ТЗ 22.11.2026 (задние лучники в кашу): отряд стрелков под [A], вошедший в стоящий отряд стрелков своей стороны (центры ближе 0.75 суммы габаритов) и стоящий дальше от врага, строит линию стрельбы «с силой» в стороне вдоль фронта (не чаще 9 с; SquadCommander._archers_declump); живые центры стоящих отрядов стрелков — бронь для линий; false — как было
static var archer_declump: bool = false
## ТЗ 22.11.2026 (вечер): линия стрелков при наложении на соседа встаёт ПОЗАДИ него (если достаёт) или в первое свободное место вбок; расцепка стоящих отрядов — тем же путём (SquadCommander._line_free_spot)
static var archer_line_behind: bool = true
## Под archer_line_behind: расцепка уже СТОЯЩИХ отрядов (ход на свободное место с силой)
static var archer_line_declump: bool = false
## ТЗ 22.11.2026 (вечер): стрелок под [A], упёршийся в стоящего стрелка ЧУЖОГО отряда по ходу, встаёт за ним (задний отряд колонны не входит в передний; Unit._archer_ahead_standing)
static var archer_queue_stop: bool = true
## ТЗ 22.11.2026 (вечер): долг перезарядки после быстрого перевода огня гасится частями (≤ 0.25 cd за выстрел), а не целиком следующей — разрыв ≤ 1.25 cd вместо ~2 cd (Unit._process_attack)
static var reload_debt_spread: bool = true
## ТЗ 23.11.2026 (застряли в деревьях в «Защите»): ход стены фаланги к точке приказа (Unit._phalanx_march) идёт в обход по сетке A* (_nav_dir), точка стены в лесу/воде/фундаменте садится на проходимое; false — прямой ход в точку, как было
static var def_wall_nav: bool = true
## ТЗ 23.11.2026 («ПКМ по пню — 33-38 FPS, [A] туда же — 70+»): ждущие у постройки (вторая линия осады и задние ряды bld_rear_hold) стоят в ядре (автопилот «стоять», такт AGGRO_INTERVAL_HOT), точка второй линии — от кэша центра отряда, а не от медианы на бойца (Unit._process_attack, зонд qa_stump_click); false — как было
static var bld_wait_core: bool = true
## ТЗ 23.11.2026 (брод): марш [A] выброшен из очереди (player_gen) — точка не «где стою», а клик со сдвигом отряда и марш заново (SquadCommander.am_order_landed); false — как было
static var am_landed_guard: bool = true
## ТЗ 23.11.2026 (брод, корень): очередь раздачи сверяет Unit.order_gen — его поднимают только приказы игрока (ход player_order, ПКМ-атака); forced-атаки ИИ и ответный удар не выбрасывают отложенный марш; false — сверка по player_gen, как было
static var order_gen_split: bool = true
## ТЗ 23.11.2026, макет «Гарнизон / Лечение» (docs/castle_slots_mockup_2026-11-23): у главной крепости (building_id "castle", обе стороны) 2 места «Гарнизон» (крыша, ТОЛЬКО ручной ПКМ лучниками) + 8 мест «Лечение» раздельно; полное лечение — очередь у стены (точки ожидания по кругу, белый «!», первый в очереди заходит сам); башня, бараки, хижины — как было
static var castle_slots_2_8: bool = true
## ТЗ 23.11.2026, тот же макет: очередь лечения и у красного ИИ (после паники, отход легенды, отход EnemyAI при полной крепости); простой штаб (RedHQ) стоящих в очереди не трогает. Действует при castle_slots_2_8
static var red_heal_queue: bool = true
## ТЗ 24.11.2026, п. 1 (паника жёлтых/гоблинов/туш): срыв в панику снимает марш [A] командира с отряда (иначе по концу ступора командир возобновлял марш к точке приказа — отряд разворачивался обратно на врага); ИИ (не игрок) по концу паники уходит БЕГОМ в режиме отхода к своей крепости (squad_to_castle), без ответа на удар; false — как было
static var panic_drop_am: bool = true
## ТЗ 24.11.2026, п. 1 («жёлтые стоят растянутой линией и не реагируют на атаку в центр»): стоящий отряд простого штаба (RedHQ, ST_HOLD) с врагом в RED_HQ_ASSIST_R от себя или с соседом своей стороны в бою ближе RED_HQ_ASSIST_ALLY_R выходит на него маршем [A]; по концу стычки снова держит; false — держали только «перед фронтом в пределах оружия»
static var red_hq_assist: bool = true
## ТЗ 24.11.2026, п. 3 (ПКМ по пню через брод — FPS падает до брода): далёкая ПОСТРОЙКА у пешего рукопашного отряда — тоже подход строем (SelectionManager._fa_*): коробка одной дорогой отряда до точки перед стеной, атака с замком по приходу; false — command_attack каждому бойцу сразу (каждый ведёт свой обход)
static var player_form_approach_bld: bool = true
## ТЗ 24.11.2026, п. 3 (застройка): плотно — крыша переднего дома может лечь на нижние 45 % заднего, зазор основания 0.25 м (Main.build_spot_free); false — рисунки не перекрываются вовсе (> 0.25 м), зазор build_gap_m
static var build_dense: bool = true
## ТЗ 24.11.2026, п. 3 («постройка выше клика»): курсор приходится на середину рисунка постройки, а не на середину основания (Main.build_point — фантом и клик); false — начало постройки в точке клика
static var build_cursor_centre: bool = true
## ТЗ 26.11.2026 (застройка), п. 1: под курсором — середина ФУНДАМЕНТА (круги block_circles: рабочие, ворота, навигация), кольцо фантома там же; build_cursor_centre уводил фундамент на 1.7-4.8 м к камере, а короткий рисунок недостроя ложился ниже фантома. Сильнее build_cursor_centre (РАЗВОРОТ п. 3 ТЗ 24.11)
static var build_click_foundation: bool = true
## ТЗ 26.11.2026, п. 1: рисунок недостроя стоит подошвой на линии земли готового здания (фантом → стройка → здание без скачка; сдвиг считался по ширине картинки стройки — у замка подошва на 0.7 м ближе)
static var site_foot_match: bool = true
## Недострой постройки без своего рисунка (овцеферма) — серединой лесов на центр площадки (ТЗ 28.11.2026)
static var site_centre_flat: bool = true
## Стройка убирает кусты и деревья под своим фундаментом (ТЗ 28.11.2026, п. 7)
static var site_clear_veg: bool = true
## Рабочие красного не добывают и не ставят склад у крепости игрока (ТЗ 28.11.2026, п. 10)
static var ai_res_keepout: bool = true
## Кольцо выделения ставится и снимается одним переходом в ядро (ТЗ 28.11.2026: выделение всей армии — рывок 100+ мс)
static var decal_one_call: bool = true
## Удержанный резерв ленты стоит только в плотной глубине за фронтом своего отряда, дальний хвост подтягивается (ТЗ 28.11.2026, письмо 2, п. 2)
static var front_band_compact: bool = true
## Кулак конницы туже: круг 3.5 + 0.15 на всадника, рубящийся — до 1.2 круга (ТЗ 28.11.2026, письмо 2, п. 3)
static var cav_fist_tight: bool = true
## Стоящий без цели боец дерущегося отряда берёт ближайшую цель товарищей (ТЗ 28.11.2026, письмо 2, п. 2; зонд qa_tail)
static var tail_join: bool = true
## Резерв ленты не стоит, если цель в FB_NEAR_FREE_M за длиной оружия (qa_mass_ford: «статуй» −25…−50 %, тик в шуме; ВЫКЛ: хвост qa_tail 1.0 → 2-3, qa_squad_leash_test E — решение владельца)
static var front_band_near_free: bool = false
## Красный идёт коробкой (копья впереди, стрелки и мечи за ними) пачками по 4 и ставит вышки/барак у взятых точек (ТЗ 28.11.2026, письмо 2, п. 1)
static var red_fist: bool = true
static var red_outposts: bool = true
## ТЗ 26.11.2026, п. 2: точка Y-сортировки рисунка постройки — земля под низом рисунка, а не под кромкой квада (на _draw_base_y ближе); рабочие стройки/ремонта встают у передней грани фундамента + Building.STAND_FRONT_GAP, без двойного отступа
static var build_stand_close: bool = true
## ТЗ 26.11.2026, п. 3: предел постройки у края — фундамент (коробка размещения) целиком в поле ходьбы (MAP_HALF − MAP_EDGE_MARGIN), а не начало постройки в MAP_HALF − 5
static var build_edge_footprint: bool = true
## ТЗ 26.11.2026, п. 4: точка приказа по земле (ПКМ, растяжка, [A]) — пересечение луча с РЕЛЬЕФОМ, а не с плоским коллайдером y = 0 (на гребне +0.8 м точка уезжала на 0.8 м)
static var order_ray_terrain: bool = true
## ТЗ 24.11.2026, п. 3: рабочий, бросивший работу ради самообороны/артели (не приказ игрока), по концу боя (без дела 1.5 с, врага в 9 м нет) возвращается к ней (Worker._fight_resume_tick, снимок shelter_snapshot); false — стоит без дела
static var worker_resume_after_fight: bool = true
## ТЗ 25.11.2026, п. 7: обводка кучи руды/камня под курсором — круг на земле (на экране овал в перспективе), а не овал по габариту кучи, который под наклоном камеры выглядел плоским кругом
static var ore_ring_round: bool = true
## ТЗ 25.11.2026, п. 9: фигуры в слотах панели — в одном масштабе, ориентир копейщик (HUD.unit_slot_figure дополняет кадр полем до его высоты); false — каждая вписана по своей большей стороне
static var slot_fig_same_scale: bool = true
## ТЗ 26.11.2026, п. 2: ориентир масштаба слота — мечник, копьё копейщика обрезается сверху (фигуры крупнее)
static var slot_fig_crop: bool = true
## ТЗ 25.11.2026, п. 10: рабочие стороны под ИИ в бой не ходят — ни артелью (GameManager.workers_rally), ни ответом на удар, ни авто-агро (Worker.command_attack без замка — отказ); false — как у игрока
static var ai_workers_no_fight: bool = true
## ТЗ 25.11.2026, п. 2: предел погони под замком игрока не меньше дистанции до цели в миг приказа + запас (Unit._lock_lim: подход к далёкому отряду не снимает замок через 45 м); стрелок, не бивший цель замка, доходит до неё и из покоя (_lock_reached)
static var lock_approach_far: bool = true
## ТЗ 25.11.2026, п. 5: жёлтая подсказка строя вне растяга ПКМ (клавиша/кнопка [1]/[2]/[3]) — по линии на месте и курсу отрядов (SelectionManager._inplace_line), а не от точки прошлой протяжки к курсору
static var form_hint_inplace: bool = true
## ТЗ 24.11.2026, п. 4: кнопки [1]/[2]/[3] перестраивают на месте от самого переднего ПОСТА строя (SelectionManager.reform_selection_in_place); false — от медианы + полгабарита (отставший сзади сдвигал линию вперёд)
static var form_inplace_front_post: bool = true
## ТЗ 24.11.2026, п. 3 («бег на месте» по концу приказа): отряд объявил прибытие, а боец 2 с не продвигается к слоту (до 18 м) — встаёт где стоит (Unit._crowd_arrived); false — бежит в спины своих до смены приказа
static var crowd_arrive: bool = true
## ТЗ 24.11.2026, п. 7: над любым зданием без выделения — палец и мягкая подсветка (SelectionManager.hover_building, Main._update_pen_glow), стрелы над башней нет; ЛКМ по зданию — мигание и щелчок (_click_ack); false — палец только у овцефермы/своих укреплений, стрела над башней с баллистой
static var bld_finger_all: bool = true
## ТЗ 24.11.2026, п. 7: карточка разведки чужого отряда — флажок ранга с опытом, значок приёма, значки статов в таблице (HUD._build_recon_panel/_show_stat_panel); false — как было
static var recon_card_full: bool = true
## ТЗ 24.11.2026, п. 7: итог статов своего/чужого отряда с аурами — штандарт, монах, клич Свинобосса бирюзовым отрезком, подавленное боссом — красной рамкой вне итога (HUD._squad_aura_parts); false — база+кузница+опыт
static var stat_aura_seg: bool = true
## ТЗ 24.11.2026, п. 7 (скриншот 235346): боец, его флажок и белый «!» мигают одной фазой от Unit.game_ms — синусоида 1 с (StateMarkers.blink_level/_blink_units_tick); false — раздельные часы
static var blink_sync: bool = true
## ТЗ 24.11.2026, п. 7: при blink_sync белый «!» очереди в лазарет (KIND_QUEUE) тоже дышит в общем такте; false — горит ровно, как по макету 23.11
static var blink_sync_queue: bool = false
## 24.11.2026 (FPS партии с Жёлтыми): сцены res://qa_* (стенды, зонды, снимки) ЖДУТ, пока открыт экспорт игры владельца (.exe из export_presets.cfg; GameManager._qa_wait_owner_game; `-- nowait=1` — не ждать); false — стартуют сразу
static var qa_wait_owner_game: bool = true
## Лог .exe 24.11.2026: зонд nav_loop пишет строку только бойцу, который за окно пересчитал обход 8+ раз И не сдвинулся на 4 м (Unit._nav_rebuild_note); false — прежнее «8 пересчётов за 10 с» (любой длинный обход: 1446 строк за партию, из них стояли 11)
static var nav_loop_progress: bool = true
## Лог .exe 24.11.2026: подход строем к ПОСТРОЙКЕ (player_form_approach_bld) не обрывается по сроку PLAYER_FA_MAX_MS 30 с — цель стоит, далёкий марш дольше; false — обрывался, и отряд доходил поодиночке
static var fa_bld_no_deadline: bool = true
## Лог .exe 24.11.2026: замок игрока на ПОСТРОЙКЕ не снимается, когда боец встал в покой дальше обзора (стычка по дороге) — подход возобновляется тем же приказом (Unit._check_auto_aggro); false — замок снимался «lock_lost_sight», отряд оставался на полпути
static var lock_bld_resume: bool = true
## ТЗ 25.11.2026 (вечер), п. 6: меню постройки рабочего — 11 кнопок в порядке HUD.BUILD_MENU_ORDER
static var build_menu_order: bool = true
## ТЗ 25.11.2026 (вечер), п. 3: рабочий игрока, достроив площадку при пустой очереди Shift, идёт к ближайшему недострою своей стороны (Worker._next_site)
static var build_all_sites: bool = true
## ТЗ 25.11.2026 (вечер), п. 4: число отрядов рода — внутри слота, в правом верхнем углу (HUD._filter_slot), строки под рамкой нет
static var slot_count_corner: bool = true
## Фигуры в слотах родов — один масштаб по росту (широкий силуэт режется по краям, а не ужимается); число отрядов мельче и в самом углу
static var slot_fig_fit_height: bool = true
## Секция «Гарнизон» бараков — как у башни: крупный слот 44 px и подпись 14 pt (была мини-слотом)
static var barracks_gar_like_tower: bool = true
## Секция «Гарнизон» башни и бараков — сразу за портретом (ТЗ 28.11.2026, п. 5)
static var gar_post_left: bool = true
## ПКМ рабочим по любой части рисунка дерева, а не только по комлю (ТЗ 28.11.2026, п. 3)
static var tree_pick_sprite: bool = true
## Отряд из бараков/замка идёт к точке сбора режимом [A] (бьёт встреченных по пути, потом идёт дальше)
static var rally_attack_move: bool = true
## Песочница: нетронутый ползунок из файла не перебивает конфиг, «КОНФИГ» действует сразу, вкладки мечников/двуручников/лучников
static var sandbox_cfg_chain: bool = true
## Красный после разгрома: брошенные стройки получают рабочих, замок чинится, еда — рабочим, склад под 1-2 добытчиков, фермеры ≤ трети бригады
static var red_recovery: bool = true
## Свиноконница: шок только от настоящего тарана — взвод с местом для разбега, удар после своего пробега на скорости, свой откат всадника
static var boar_charge_strict: bool = true
## Лучники под [A]: страж марша ядра не гаснет от приказов командира — враг в 0.95 дальности будит и останавливает стрелка
static var am_archer_guard_keep: bool = true
## Лучники под замком (ПКМ) на подходе отвечают: 0 — нет, 1 — тем, кто бьёт их отряд, 2 — тем, кто бьёт любого нашего
static var lock_archer_way_fire: int = 1
## Звуковой пакет 27.11.2026: удар щитов (строй под ударом и замес), обрушение постройки, «Huh?» на недостижимый приказ, «Ahh, shoot!» лучникам, виолончель первой встречи, клич «Ages» при выборе/марше, камень у рабочих
static var sound_pack_1127: bool = true
## Удар по щиту/доспеху (из пакета 27.11) — ВЫКЛ 29.11.2026 по заказу владельца: однообразно, «барабан». Вернуть только с 3-4+ тембрами, рандомом pitch/volume и кулдауном на источник/свалку
static var shield_hit_snd: bool = false
## Брызги на воде (27.11.2026): точка всплеска уводится от кромки вглубь, пока круг брызг весь над водой; несколько утонувших разносятся по номеру бойца; звуки одновременных всплесков — очередью со сдвигом SPLASH_STAGGER_SEC, каждый в своей точке
static var splash_on_water: bool = true
static var boar_runup_tol: float = 0.7       # доля charge_min_runup к зачёту (опоздание шардированного тика)
static var boar_charge_speed_k: float = 0.8  # средняя скорость своего пробега ≥ доли базовой скорости
static var boar_charge_cd_sec: float = 8.0   # откат натиска каждого всадника, с
## Натиск во фланг/тыл (27.11.2026): сектор удара — по курсу строя жертвы (как «копья держат лоб»), а не по направлению на ближайшего врага; вне лба строгий пробег — доля boar_rear_runup_k; откат отряда — с удавшегося тарана
static var boar_rear_charge: bool = true
static var boar_rear_runup_k: float = 0.5    # доля charge_min_runup к зачёту при заходе во фланг/тыл
## ТЗ 25.11.2026 (вечер), п. 7: горн орды на атаку — только крупная группа (≥ 5 отрядов за 8 с) или бой после передышки 60 с, не чаще 45 с (GoblinAI._horn_note); раньше — каждый отряд, вступивший в бой (151 горн за партию)
static var horn_sparse: bool = true
## ТЗ 25.11.2026 (вечер), п. 8: карточка ресурса — шкала жёлтая (остаток) + синяя (выработано), строка «Осталось: N из M»
static var res_bar_yellow_blue: bool = true
## 01.12: карточка «Золотая жила» — иконка крупных золотых камней (Gold Stone 6, обрезка по рисунку)
static var res_card_big_icon: bool = true
## 01.12: панель башни одного габарита (гарнизон — в пустом резерве очереди, место под обе кнопки, высота TOWER_PANEL_H)
static var tower_panel_fixed: bool = true
## 01.12 ночь: секция «Гарнизон» башни компактная — тёмный фон, тонкая фиолетовая рамка, подпись 9 px,
## высота вровень с иконкой башни, прижата к иконке (HUD._show_garrison_post, константы TOWER_GAR_*)
static var tower_gar_compact: bool = true
## ТЗ 25.11.2026 (вечер), п. 9: у башни и бараков игрока — секция «Гарнизон» как у крепости (места видны и пустые, «n/N»; HUD._show_garrison_post)
static var gar_section_posts: bool = true
## ТЗ 25.11.2026 (вечер), п. 5: охрана рудников сторон — дугой на «1-2 часа» дальше от рудника (Main._spawn_mine_guard)
static var mine_guard_arc: bool = true
## ТЗ 25.11.2026 (вечер), п. 5: под перемирием охрану рудника будит только чужой у самого рудника (добыча) или удар; мимо проходящие — нет
static var guard_wake_strict: bool = true
## ТЗ 25.11.2026 (вечер), п. 5: приказ атаки по орде под перемирием — окно «Нарушение перемирия» (Да — GameManager.goblin_war_declared)
static var truce_war_confirm: bool = true
## ТЗ 25.11.2026 (вечер), п. 2: ЛКМ мимо круга клика бойца (промах > SelectionManager.LMB_MISS_MAX) — клик по земле, а не выбор ближайшего в 5-7 м
static var lmb_pick_strict: bool = true
## ЛКМ: рамку фигуры проходят ВСЕ кандидаты клика, а не один победитель (в строю побеждал сосед сбоку и клик по бойцу уходил в траву); свой под курсором сильнее чужого
static var lmb_pick_figure: bool = true
## Рамка выделения: ловит фигуру бойца (ступни → грудь), а не точку ступней; крошечная пустая рамка = клик; отпускание над панелью рамку не гасит; рамка рисуется из _input
static var box_select_figure: bool = true
## ТЗ 01.12.2026 (вечер): рамка и ЛКМ сверяют НАРИСОВАННУЮ фигуру (draw_position, плюс логическая точка) её габаритом — всадник и катапульта шире и выше пехотинца (pick_body_h/pick_radius)
static var box_select_body: bool = true
## ТЗ 25.11.2026 (вечер), п. 1: место у флажка занимает пост отряда, только пока отряд на нём или идёт к нему; ушедший (рабочий к жиле, отряд в бой) место не держит (GameManager._squad_spot_centre)
static var spot_by_fact: bool = true
## ТЗ 25.11.2026 (вечер), п. 1: терпение у дверей гарнизона (широкий допуск входа 5 м) считается от прихода первого бойца к дверям, а не от клика (Castle._door_secs) — бойцы доходят до стены, а не пропадают в 5 м от ворот
static var door_patience_at_gate: bool = true
## ТЗ 25.11.2026 (вечер), п. 11: шаг «замеса» без сближения (упёрся в чужое тело) снимает замес на Unit.MIX_STALL_MS — боец в упоре дремлет до удара, а не шагает на месте каждый тик
static var mix_stall_snooze: bool = false
## ТЗ 26.11.2026, п. 5: отряд игрока после стычки смыкается в разметку своего приказа (≤ 30 м), а не по месту боя — РАЗВОРОТ правила 29.10
static var reform_return_post: bool = true
## ТЗ 30.11.2026 (партия 29.11): стяжка конницы в кулак (Unit._shock_cohesion) не трогает всадника под ПКМ-замком цели игрока; false — перебивала замок (52 «internal_move_over_lock» за партию)
static var cav_fist_respect_lock: bool = true
## ТЗ 30.11.2026 (партия 29.11): темп колонны на ОБЫЧНОМ марше отряда игрока (GameManager._march_pace) — голова за просветом идёт медленнее, хвост быстрее, пока колонна не сомкнётся (как у [A]); false — куски шли одной скоростью и не смыкались до конца марша
static var march_pace: bool = true
## ТЗ 30.11.2026 (партия 29.11): «Вольно — в бой отрядом» (GameManager.squad_ease_engage) не срывает отряд, у кого-либо в котором живой приказ игрока (ход, замок цели, отход); false — весь идущий отряд уходил в бой («attack_over_move» по 27-30 бойцов)
static var ease_engage_order_guard: bool = true
## ТЗ 30.11.2026 (партия 29.11): кольца выделения ставятся и снимаются ПАЧКОЙ, одним переходом в ядро (SelectionManager.flush_sel_decals, SelectionDecalRenderer.register_many/unregister_many); false — поштучно (~10 мкс на бойца: 13-16 мс на выделение 1200, вдвое на Tab)
static var sel_decal_batch: bool = true
## ТЗ 30.11.2026: HUD помнит список отрядов выделения и группы по родам на кадр (HUD._selected_squad_ids/_selection_groups) — панель спрашивала их 6-10 раз за клик обходом всего выделения; false — считать каждый раз
static var hud_sel_memo: bool = true
## ТЗ 30.11.2026: Tab по родам собирает панель ОДИН раз (HUD._expand_type_from_parent) — раньше show_selection строил её, и сразу же её пересобирали под раскрытый род; false — дважды
static var tab_single_build: bool = true
## ТЗ 30.11.2026: GameManager.free_squad_spot считает центр чужого отряда раз на вызов и пропускает заведомо далёкие отряды (по первому живому бойцу и его посту) — было 6.3 мс на приказ одному отряду при 100 отрядах; false — обход всех составов в каждом из трёх проходов
static var spot_cheap: bool = true
## 01.12.2026 вечер: под перемирием орда (не тролли/гноллы) не начинает бой с игроком сама — ни подход/захват рудника (тревога рудника, побудка охраны, тревога лагеря), ни авто-агро; отвечает только отряд, задетый игроком (удар по бойцу/отряду/охраняемому руднику), и бойцы игрока без приказа (замка) не берут целью мирную орду. Требует truce_strict; война объявлена (goblin_war_declared) — прежнее поведение
static var truce_horde_calm: bool = true
