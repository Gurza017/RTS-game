extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## ЯДРО АРМИИ — ФАСАД НАД C#-СОЛВЕРОМ (csharp/ArmyCore.cs)
## ═══════════════════════════════════════════════════════════════════════════
## ЗДЕСЬ БОЛЬШЕ НЕТ НИ ОДНОЙ КОЛОНКИ И НИ ОДНОГО СКАНА. Всё это переехало в
## ArmyCore.cs; этот файл — тонкая переадресация, сохранённая ради того, чтобы
## ни один вызывающий не заметил переезда. На него ссылаются Unit, Worker,
## Castle, Arrow, SelectionManager, GameManager, SpatialGrid и полтора десятка
## стендов — переписывать их всех ради смены языка вычислителя незачем и опасно.
##
## ПОЧЕМУ КОЛОНКАМИ ВЛАДЕЕТ C#, А НЕ GDScript. На границе языков в Godot 4
## Packed*Array маршалится КОПИЕЙ. Если бы массивы жили здесь, каждый пакетный
## проход означал бы копирование десятка массивов по три тысячи чисел в кадр —
## то есть солвер вернул бы весь свой выигрыш обратно на переходе границы.
## Массивы живут у солвера и наружу не выходят; отсюда уходят только числа.
##
## ЧТО ОСТАЛОСЬ В GDScript: ничего из математики. Автоматы бойцов, приказы,
## отряды, ИИ и интерфейс — как были.
##
## СНИМКИ КОЛОНОК (px/py/pz/flags/st/fac) отдают КОПИЮ и предназначены только
## для ХОЛОДНЫХ читателей — стендов, сверяющих строки с узлами. Покадровый код
## обязан брать pos_of()/pos_x()/pos_z(): одно число за вызов вместо копии
## всего массива. Это не удобство, а разница между 0.1 мкс и 12 килобайтами.

const _CORE := preload("res://csharp/ArmyCore.cs")
const _Opt := preload("res://scripts/perf_config.gd")

var _c = _CORE.new()

## Прямая ссылка на солвер. Нужна пакетным проходам GameManager, чтобы не
## платить за лишний слой переадресации в покадровом коде
func core():
	return _c

# ── БИТЫ ПРИЗНАКОВ ──────────────────────────────────────────────────────────
# Номера обязаны совпадать с ArmyCore.F* и с литеральными сдвигами в Unit —
# сходимость сторожит qa_army A1
const F_POS_VALID   := 1 << 0
const F_RETREATING  := 1 << 1
const F_SPRINTING   := 1 << 2
const F_SETTLED     := 1 << 3
const F_DISENGAGE   := 1 << 4
const F_LOCKED      := 1 << 5
const F_GARRISONED  := 1 << 6
const F_CLEAR_TRUNK := 1 << 7
const F_CLEAR_ENEMY := 1 << 8
const F_SELECTED    := 1 << 9
const F_WORKING     := 1 << 10
const F_STEP_PENDING := 1 << 11
const F_TRUNK_IGNORE := 1 << 12
## Мировая матрица родителя единична — можно писать локальный трансформ.
## Раньше это было поле бойца и читалось пакетным проходом через Variant на
## каждого сдвинутого; в колонке это один бит
const F_LOCAL_XFORM := 1 << 13
## Бой этого бойца можно считать пакетно (см. ArmyCore.FAtkSimple)
const F_ATK_SIMPLE := 1 << 14
## ── ПРИКАЗ ИГРОКА ПРОХОДИТ СКВОЗЬ ЧУЖИЕ ТЕЛА ────────────────────────────────
## Живёт ровно столько, сколько тикает замок приказа игрока минус его хвост
## (Unit._forced_move_pass): полторы секунды, за которые из свалки выходят, но
## сквозь оборону не проходят. Второй и последний признак, дающий сквозной
## проход, — F_RETREATING. Битов 15 и 16 не берём: там спячка и сон отрисовки
const F_ORDER_PASS := 1 << 17

## Во сколько раз теснее обычного разрешено стоять работающему у жилы
const WORK_OVERLAP := 0.62

## Номер состояния «мёртв». Присваивание уходит в солвер: там он сравнивается
## с каждым кандидатом внутри сканов
var _dead_state: int = 5
var dead_state: int:
	get:
		return _dead_state
	set(v):
		_dead_state = v
		_c.SetDeadState(v)

# ── СНИМКИ КОЛОНОК: ХОЛОДНЫЙ ПУТЬ, СМ. ШАПКУ ────────────────────────────────
var px: PackedFloat32Array:
	get: return _c.SnapshotPx()
var py: PackedFloat32Array:
	get: return _c.SnapshotPy()
var pz: PackedFloat32Array:
	get: return _c.SnapshotPz()
var flags: PackedInt32Array:
	get: return _c.SnapshotFlags()
var st: PackedInt32Array:
	get: return _c.SnapshotSt()
var fac: PackedInt32Array:
	get: return _c.SnapshotFac()
var hp: PackedFloat32Array:
	get: return _c.SnapshotHp()
var sq: PackedInt32Array:
	get: return _c.SnapshotSq()

# ── ГОРЯЧЕЕ ЧТЕНИЕ: ОДНО ЧИСЛО ЗА ВЫЗОВ ─────────────────────────────────────
func pos_of(i: int) -> Vector3:
	return _c.Pos(i)

## Точка строки, если она настоящая; иначе — переданная запасная (позиция узла).
## Один вызов вместо «проверь флаг, потом собери вектор из трёх колонок»
func pos_or(i: int, fallback: Vector3) -> Vector3:
	return _c.PosOr(i, fallback)

func pos_x(i: int) -> float:
	return _c.PosX(i)

func pos_z(i: int) -> float:
	return _c.PosZ(i)

func state_of(i: int) -> int:
	return _c.State(i)

func faction_of(i: int) -> int:
	return _c.Faction(i)

func flags_of(i: int) -> int:
	return _c.Flags(i)

func hp_of(i: int) -> float:
	return _c.Hp(i)

func squad_of(i: int) -> int:
	return _c.Squad(i)

# ── РАСПРЕДЕЛЕНИЕ СТРОК ─────────────────────────────────────────────────────
func capacity() -> int:
	return _c.Capacity()

func used() -> int:
	return _c.Used()

## За этим номером занятых строк нет. По нему, а не по ёмкости, идут покадровые
## проходы солвера (см. ArmyCore._top): ёмкость растёт под ПИК армии и назад не
## сжимается, и после большой рубки обход по ней перебирал бы впустую в разы
## больше строк, чем есть бойцов
## GC-зонд (стенды): байт выделено в C# за всё время, сборок по поколению
func gc_allocated() -> int:
	return int(_c.GcAllocated())
func gc_count(gen: int) -> int:
	return int(_c.GcCount(gen))
## Сведения о последней сборке (см. ArmyCore.GcInfo)
func gc_info() -> PackedFloat64Array:
	return _c.GcInfo()
func gc_probe() -> PackedFloat64Array:
	return _c.GcProbe()
func gc_set_latency(mode: int) -> int:
	return _c.GcSetLatency(mode)

func top() -> int:
	return _c.Top()

func alloc_for(u) -> int:
	return _c.AllocFor(u)

func alloc() -> int:
	return _c.Alloc()

func release(i: int) -> void:
	_c.Release(i)

func clear() -> void:
	_c.Clear()

# ── ЗАПИСЬ ──────────────────────────────────────────────────────────────────
func set_pos(i: int, x: float, y: float, z: float) -> void:
	_c.SetPos(i, x, y, z)

func set_vel(i: int, x: float, z: float) -> void:
	_c.SetVel(i, x, z)

func set_hp(i: int, cur: float, mx: float) -> void:
	_c.SetHp(i, cur, mx)

func set_state(i: int, s: int) -> void:
	_c.SetState(i, s)

## Сколько сторон держит сетка соседей (см. ArmyCore.Factions). Ответ нужен
## стенду: игра знает Constants.FACTION_COUNT, солвер — своё число, и разойтись
## Бит «спящий» (см. ArmyCore.FDormant). Спящего бойца пакетное расталкивание
## пропускает: он неподвижен, и разводить его не с кем и незачем
const F_DORMANT := 1 << 15

## Боец вне карты (гарнизон): координата «ненастоящая», в сетку не попадает
func set_off_map(i: int, on: bool) -> void:
	_c.SetOffMap(i, on)

func set_dormant(i: int, on: bool) -> void:
	_c.SetFlag(i, F_DORMANT, on)

## они не имеют права
func grid_factions() -> int:
	return _c.GridFactions()

## Союз двух сторон (каркас лобби, ручка lobby_alliances): союзник выпадает из
## поиска целей, счёта чужих и блока тел ядра
func set_allied(a: int, b: int, allied: bool) -> void:
	_c.SetAllied(a, b, allied)

## Число списков сетки по фракциям (лобби на 4 слота: 6, классика: 4).
## Сбрасывает союзы в ядре — звать ДО apply_lobby_alliances
func set_faction_count(n: int) -> void:
	_c.SetFactionCount(n)

## Общий туман команды: маска фракций-источников обзора (0 — только своя)
func set_fog_team(mask: int) -> void:
	_c.SetFogTeam(mask)

func hostile(a: int, b: int) -> bool:
	return _c.Hostile(a, b)


func set_faction(i: int, f: int) -> void:
	_c.SetFaction(i, f)

func set_squad(i: int, s: int) -> void:
	_c.SetSquad(i, s)

## ЛИЧНЫЙ РАДИУС РАСТАЛКИВАНИЯ строки. Ноль — «как у всех», то есть общая
## дистанция из аргумента batch_separation. Ставится ОДИН РАЗ при рождении
## бойца: в покадровый путь этот вызов не входит и границу не греет
## Гора и река — в формулу высоты и проверку воды ядра (см. ArmyCore.SetHill)
func set_hill(cx: float, cz: float, h: float, radius: float) -> void:
	_c.SetHill(cx, cz, h, radius)

func set_plateaus(data: PackedFloat32Array, gentle: float, steep: float, cone: float) -> void:
	_c.SetPlateaus(data, gentle, steep, cone)

## Скалы (спринт 18): маска непроходимых склонов по крутизне высоты ядра
func build_cliff_mask(ox: float, oz: float, cell: float, cols: int, rows: int,
		relief_amp: float, slope_thr: float) -> int:
	_c.BuildCliffMask(ox, oz, cell, cols, rows, relief_amp, slope_thr)
	return int(_c.CliffCells)

## Лес-стена (ТЗ 24.09.2026, п. 13): круги деревьев в маске скал ядра
func forest_add(x: float, z: float, r: float) -> void:
	_c.ForestAdd(x, z, r)

func forest_remove(x: float, z: float) -> void:
	_c.ForestRemove(x, z)

func forest_clear() -> void:
	_c.ForestClear()

func forest_cells() -> int:
	return int(_c.ForestCells)

func forest_at(x: float, z: float) -> bool:
	return bool(_c.ForestAt(x, z))

## Сплошная полоса глухого леса не короче min_run по отрезку (ТЗ 03.11.2026)
func forest_line_blocked(x0: float, z0: float, x1: float, z1: float, min_run: float) -> bool:
	return bool(_c.ForestLineBlocked(x0, z0, x1, z1, min_run))

func set_cliff_enabled(on: bool) -> void:
	_c.SetCliffEnabled(on)

func is_cliff(x: float, z: float) -> bool:
	return bool(_c.IsCliffAt(x, z))

## Компонента связности сетки навигации у точки (0 — нет свободной клетки рядом)
func nav_comp_at(x: float, z: float, rad: int = 2) -> int:
	return int(_c.NavCompAt(x, z, rad))

## ── НАВИГАЦИЯ (спринт 19, письмо 11): сетка проходимости и A* ядра ───────
## Строится ПОСЛЕ маски скал и реки (из них и складывается); зовётся из
## приказа, не из кадра
func build_nav_grid(cell: float) -> int:
	_c.SetForestPocketFill(_Opt.forest_pocket_fill)
	return int(_c.BuildNavGrid(cell))

func set_nav_enabled(on: bool) -> void:
	_c.SetNavEnabled(on)

## Отступ у скал и скругление углов нити (ТЗ 20.09.2026, п. 1): ручка A/B
func set_nav_arc(on: bool) -> void:
	_c.SetNavArc(on)

## Концы маршрута у обрыва: клетка того же яруса, прямая сквозь склон занята (nav_cliff_ends)
func set_nav_cliff_ends(on: bool) -> void:
	_c.SetNavCliffEnds(on)

## Точки узкости и сжатие колонны по ширине прохода (ТЗ 05.11.2026, п. 1)
func set_nav_pinch(on: bool) -> void:
	_c.SetNavPinch(on)

func nav_pinches() -> int:
	return _c.NavPinches

func nav_free(x: float, z: float) -> bool:
	return bool(_c.NavFree(x, z))

## Проходимость точки и поиск ближайшей проходимой — целиком в ядре, один
## переход (ArmyCore.Passable / NearestPassable; маска — GameManager.passable_mask).
## Не нашлось — Vector2(INF, INF)
func passable(x: float, z: float, mask: int, bld_clear: float, pocket_pad: float, gm: Object) -> bool:
	return bool(_c.Passable(x, z, mask, bld_clear, pocket_pad, gm))

func nearest_passable(x: float, z: float, lim_x: float, lim_z: float, mask: int,
		bld_clear: float, pocket_pad: float, step: float, r_max: float, gm: Object) -> Vector2:
	return _c.NearestPassable(x, z, lim_x, lim_z, mask, bld_clear, pocket_pad, step, r_max, gm)

func nav_line_blocked(x0: float, z0: float, x1: float, z1: float, clear: float = 0.0) -> bool:
	if clear > 0.0:
		return bool(_c.NavLineBlockedC(x0, z0, x1, z1, clear))
	return bool(_c.NavLineBlocked(x0, z0, x1, z1))

## Слой стволов сетки навигации: пересчёт по флагу рубки (ТЗ 19.09.2026)
func nav_trees_dirty() -> bool:
	return bool(_c.NavTreesDirty())

func nav_refresh_trees() -> int:
	return int(_c.NavRefreshTrees())

## Концы чужой нити видны с точек бойца (см. GameManager._nav_reusable)
func nav_reusable(ax: float, az: float, bx: float, bz: float, p0: Vector3, pl: Vector3, clear: float = 1.5) -> bool:
	return bool(_c.NavReusable(ax, az, bx, bz, p0.x, p0.z, pl.x, pl.z, clear))

## Боковой разнос точек маршрута одним вызовом (см. GameManager._nav_spread)
func nav_spread(flat: PackedFloat32Array, fx: float, fz: float, latx: float, latz: float, max_off: float, clear: float = 1.5) -> PackedFloat32Array:
	return PackedFloat32Array(_c.NavSpread(flat, fx, fz, latx, latz, max_off, clear))

## Плоский массив [x, z, x, z, …] промежуточных точек; пусто — путь прямой
## (nav_last_found = true) либо пути нет (false). Длина нити — nav_last_length
## clear — отступ агента от стены (Unit.nav_clearance: пехота 1.5, конница
## 2.2, гиганты 3.5-4.0): штраф у стены, зазор нити, отжим угла и видимость
## half_w — полуширина строя: угол отжимается от стены и на неё
func nav_path(x0: float, z0: float, x1: float, z1: float, clear: float = 1.5, half_w: float = 0.0) -> PackedFloat32Array:
	return PackedFloat32Array(_c.NavPath(x0, z0, x1, z1, clear, half_w))

func nav_last_found() -> bool:
	return bool(_c.NavLastFound)

func nav_last_length() -> float:
	return float(_c.NavLastLength)

func nav_calls() -> int:
	return int(_c.NavCalls)

## Сколько запросов отбито компонентами связности (пути нет — без A*)
func nav_unreach() -> int:
	return int(_c.NavUnreach)

func nav_comp_count() -> int:
	return int(_c.NavCompCount)

## Отступ нити маршрута от стен, м (ТЗ 19.09.2026, п. 2)
func nav_wall_margin() -> float:
	return float(_c.NavWallMargin())

## Высота по формуле ядра (стенды сверяют с Main.get_terrain_height)
func height_at(x: float, z: float, relief_amp: float) -> float:
	return _c.HeightAt(x, z, relief_amp)

func set_river(on: bool, half_w: float, meander: float, k: float, ford_z: float,
		ford_half: float, depth: float, ford_depth: float, bank: float, margin: float,
		half_z: float, wet_depth: float) -> void:
	_c.SetRiver(on, half_w, meander, k, ford_z, ford_half, depth, ford_depth, bank,
		margin, half_z, wet_depth)

## Своя карта (редактор карт, ТЗ 08.12.2026): сетка клеток в ядро — глубина,
## подъём, скалы, вода. Массивы уходят копией (маршалинг Packed → C#)
func set_custom_map(on: bool, ox: float, oz: float, cell: float, cols: int, rows: int,
		bed_ford: PackedFloat32Array, bed_sunk: PackedFloat32Array, elev: PackedFloat32Array,
		block: PackedByteArray, wet: PackedByteArray, soft: PackedFloat32Array = PackedFloat32Array()) -> void:
	_c.SetCustomMap(on, ox, oz, cell, cols, rows, bed_ford, bed_sunk, elev, block, wet)
	# Мягкий вес воды (ТЗ 15.12.2026, п. 3): пусто — прежняя глубина клетками
	_c.SetCustomSoft(soft)

## Затопление/осушение поймы: новый признак воды клеток
func set_custom_wet(wet: PackedByteArray) -> void:
	_c.SetCustomWet(wet)

## Поле достижимости своей карты: шаги от клетки src по свободным клеткам (−1 — нет дороги)
func cm_solid(wet: PackedByteArray, block: PackedByteArray, elev: PackedFloat32Array, cols: int, rows: int, dh: float) -> PackedByteArray:
	return _c.CmSolid(wet, block, elev, cols, rows, dh)

func cm_field(solid: PackedByteArray, cols: int, rows: int, src: int) -> PackedInt32Array:
	return _c.CmField(solid, cols, rows, src)

## Проходимая полуширина брода (кромки — вода, ТЗ 22.11.2026, Б1)
func set_ford_walk(walk_half: float) -> void:
	_c.SetFordWalk(walk_half)

## Излучина русла — вторая гармоника оси (Main.RIVER_MEANDER2)
func set_river_shape2(meander2: float, k2: float) -> void:
	_c.SetRiverShape2(meander2, k2)

func set_sep_radius(i: int, r: float) -> void:
	_c.SetSepRadius(i, r)

## Тяжёлая строка: опушка леса для неё — лес (ТЗ 18.12.2026)
func set_forest_heavy(i: int, on: bool) -> void:
	_c.SetForestHeavy(i, on)

func set_forest_edge_open(on: bool) -> void:
	_c.SetForestEdgeOpen(on)

func forest_edge_cells() -> int:
	return int(_c.ForestEdgeCells)

func forest_edge_at(x: float, z: float) -> bool:
	return bool(_c.ForestEdgeAt(x, z))

## Дистанция «туша к туше» (ТЗ 20.11.2026, п. 6): 0 — нет
func set_giant_gap(i: int, r: float) -> void:
	_c.SetGiantGap(i, r)

## Удержание зеркала идущего, мс (туши, ТЗ 20.11.2026, п. 6): 0 — нет
func set_look_flip_hold(i: int, ms: int) -> void:
	_c.SetLookFlipHold(i, ms)

## Якорь строки: расталкивание и снос массой её не двигают (осадные, ТЗ 13.11.2026)
func set_anchored(i: int, on: bool) -> void:
	_c.SetAnchored(i, on)

## Личный обзор строки, м (0 — от дальности): туман из ядра (ТЗ 09.11.2026)
func set_vision_radius(i: int, r: float) -> void:
	_c.SetVisionRadius(i, r)

## Тело гиганта: добавка к радиусу блокировки чужого шага (ТЗ 19.09.2026-3)
func set_body_radius(i: int, r: float) -> void:
	_c.SetBodyRadius(i, r)

func get_sep_radius(i: int) -> float:
	return _c.GetSepRadius(i)

func set_combat(i: int, dmg: float, rng: float, spd: float) -> void:
	_c.SetCombat(i, dmg, rng, spd)

## Вес цели для стрелков (ТЗ 14.09.2026, п. 10; см. Unit.target_weight)
func set_target_weight(i: int, w: float) -> void:
	_c.SetTargetWeight(i, w)

## Вес цели для конницы (ТЗ 18.09.2026, п. 4; см. Unit.cav_target_weight)
func set_cav_weight(i: int, w: float) -> void:
	_c.SetCavWeight(i, w)

## Класс строки и таблица весов для выбора цели по приоритету родов (режим 3,
## красный ИИ — ТЗ 20.11.2026, четвёртое письмо, п. 3)
func set_prio_class(i: int, c: int) -> void:
	_c.SetPrioClass(i, c)

func set_prio_table(tab: PackedFloat32Array) -> void:
	_c.SetPrioTable(tab)

var _prio_tab_core: Object = null

## Таблица весов приоритетов ставится в ядро один раз на каждое ядро (конфиг — константы)
func ensure_prio_table() -> void:
	if _prio_tab_core == _c:
		return
	_prio_tab_core = _c
	_c.SetPrioTable(preload("res://scripts/ai_start_army_limit.gd").prio_table(16))

func set_slot(i: int, off_x: float, off_z: float) -> void:
	_c.SetSlot(i, off_x, off_z)

## Сколько бойцов уже целится в этого. Раньше best_enemy читал поле у объекта;
## из солвера такое чтение — обращение через Variant на КАЖДОГО кандидата
func set_attackers(i: int, n: int) -> void:
	_c.SetAttackers(i, n)

func write_pose(i: int, p: Vector3, v: Vector3, state: int) -> void:
	_c.WritePose(i, p, v, state)

## Позы ПАЧКОЙ: один переход границы на кадр вместо одного на бойца.
## Разбор — в шапке ArmyCore.WritePoseBatch
func write_pose_batch(rows: PackedInt32Array, xs: PackedFloat32Array,
		ys: PackedFloat32Array, zs: PackedFloat32Array,
		vxs: PackedFloat32Array, vzs: PackedFloat32Array,
		sts: PackedInt32Array, gates: PackedInt32Array,
		eff: PackedFloat32Array) -> int:
	return _c.WritePoseBatch(rows, xs, ys, zs, vxs, vzs, sts, gates, eff, -1)

## ПАКЕТНЫЙ ПРОХОД БОЯ. Возвращает бойцов, которых пакет НЕ закрыл, — им нужен
## полный автомат. Разбор — в шапке ArmyCore.BatchCombat
func batch_combat(delta: float, attacking_state: int, pull_up_speed: float,
		pull_up_max: float, shards: int, phase: int) -> PackedByteArray:
	return _c.BatchCombat(delta, attacking_state, pull_up_speed, pull_up_max,
		shards, phase)

## Строка цели атаки (пишется по событию из Unit.set_attack_target)
func set_target(i: int, t: int) -> void:
	_c.SetTarget(i, t)
func set_target_has(i: int, t: int, has: bool) -> void:
	_c.SetTargetHas(i, t, has)
func squad_any_target(sid: int) -> int:
	return _c.SquadAnyTarget(sid)

## ── ДРЁМА ПЕРЕЗАРЯДКИ В ЯДРЕ (этап C, сент. 2026) ──────────────────────────
## Пока строка под F_ATK_SNOOZE, таймер удара и стражу цели ведёт TickSnooze по
## колонкам, а GDScript-автомат боя у бойца — голый return. Взвод и снятие —
## события; покадровый путь — один вызов tick_snooze на весь мир
const F_ATK_SNOOZE := 1 << 18

func atk_snooze_arm(i: int, cd: float, reach: float) -> void:
	_c.AtkSnoozeArm(i, cd, reach)

## Сводка отряда для хвоста тика: строк | живых<<12 | покой<<24 | идут<<36 | в атаке<<48 (ручка tail_core)
func squad_tail_scan(sid: int, st_idle: int, st_moving: int, st_attacking: int) -> int:
	return _c.SquadTailScan(sid, st_idle, st_moving, st_attacking)

## Подпись состава последнего squad_tail_scan (состояния и точки до 5 см)
func squad_tail_sig() -> int:
	return _c.SquadTailSig()

func mass_acc(xs: PackedFloat32Array, zs: PackedFloat32Array, fs: PackedInt32Array, ws: PackedFloat32Array, on: PackedByteArray, r2: float, nf: int) -> PackedFloat32Array:
	return _c.MassAcc(xs, zs, fs, ws, on, r2, nf)

## Дрёма с замесом: шаг к цели до mix_d кладёт ядро (ручка mix_core)
func atk_snooze_arm_mix(i: int, cd: float, reach: float, mix_v: float, mix_d: float, max_rank: int) -> void:
	_c.AtkSnoozeArmMix(i, cd, reach, mix_v, mix_d, max_rank)

func atk_snooze_clear(i: int) -> float:
	return _c.AtkSnoozeClear(i)

## Возвращает ЧИСЛО проснувшихся; сам список забирается take_woken() и только
## при ненулевом счёте — в тихий кадр ни одной аллокации
func tick_snooze(delta: float, spare: float) -> int:
	return _c.TickSnooze(delta, spare)

## Нарастающие счётчики причин пробуждения дрёмы [срок вышел, цель потеряна,
## цель за досягаемостью] — аудит стенда берёт разность (ТЗ 09.11.2026)
func snooze_wake_report() -> PackedInt32Array:
	return PackedInt32Array(_c.SnoozeWakeReport())

## Пары [строка, остаток кулдауна] плоско (без Godot-обёртки — этап 4)
func take_woken_f() -> PackedFloat32Array:
	return _c.TakeWokenF()

func march_why_f_take() -> PackedInt32Array:
	return PackedInt32Array(_c.MarchWhyFTake())

func ap_why_take() -> PackedInt32Array:
	return _c.ApWhyTake()

func march_why_take() -> PackedInt32Array:
	return _c.MarchWhyTake()

func press_woken_count() -> int:
	return _c.PressWokenCount()

## Пары [строка, секунд с взвода] плоско
func take_press_woken_f() -> PackedFloat32Array:
	return _c.TakePressWokenF()

func take_woken() -> Array:
	return _c.TakeWoken()

## ── ОБЩАЯ ОТРИСОВКА: БУФЕРЫ БАКЕТОВ И ПОКАДРОВЫЙ ДОГОН (этап C.1) ──────────
## Буферы MultiMesh и покадровый догон картинки живут в ядре; GDScript
## (FarUnitRenderer) остаётся владельцем жизненного цикла бакетов и редких
## записей. Разбор — в шапке ArmyCore, раздел «ОБЩАЯ ОТРИСОВКА»
const F_VIS_SELF := 1 << 19
## Тыловой напор (этап D1): строка давит к точке боя без входа в GDScript.
## Аренда из GameManager._recalc_melee, шаг — ArmyCore.RearPressPass
const F_REAR_PRESS := 1 << 21

## Маска тумана войны (этап D3): попиксельная часть в ядре
func fog_setup(cols: int, rows: int, half_x: float, half_z: float,
		mask_cell: float, edge_feather: float) -> void:
	_c.FogSetup(cols, rows, half_x, half_z, mask_cell, edge_feather)

func fog_reset() -> void:
	_c.FogReset()

## Штамп «разведано» без «видно» (ориентир на карте, ТЗ 18.09.2026, п. 10)
func fog_stamp_seen(x: float, z: float, r: float) -> void:
	_c.FogStampSeen(x, z, r)

## Источники плоскими тройками [x, z, r]; возвращает [lit, seen, rgba]
func fog_refresh(src: PackedFloat32Array) -> Array:
	return _c.FogRefresh(src)

## Источники по бойцам собирает ядро (живые строки фракции с настоящей
## координатой, радиус обзора от attack_range, слияние по ячейке src_cell);
## extra — дополнительные тройки [x, z, r] (постройки, постоянные засветы)
func fog_refresh_rows(faction: int, vis_mult: float, vis_min: float,
		src_cell: float, pad: float, extra: PackedFloat32Array) -> Array:
	return _c.FogRefreshRows(faction, vis_mult, vis_min, src_cell, pad, extra)

## Пересчёт без Godot-обёртки в ответе; маски — fog_lit/fog_seen/fog_rgba
func fog_refresh_rows_packed(faction: int, vis_mult: float, vis_min: float,
		src_cell: float, pad: float, extra: PackedFloat32Array) -> int:
	return _c.FogRefreshRowsPacked(faction, vis_mult, vis_min, src_cell, pad, extra)
## Спящие по картинке чужие строки на освещённом месте (см. ArmyCore.FogSleepLitRows)
func fog_sleep_lit_rows(player_fac: int) -> PackedInt32Array:
	return _c.FogSleepLitRows(player_fac)
func sleep_mark(i: int, hidden: bool) -> void:
	_c.SleepMark(i, hidden)
func sleep_wake_rows(vx: float, vz: float, vr2: float, player_fac: int, fog_on: bool, near_cap: int) -> PackedInt32Array:
	return _c.SleepWakeRows(vx, vz, vr2, player_fac, fog_on, near_cap)
func fog_lit() -> PackedByteArray:
	return _c.FogLit()
func fog_seen() -> PackedByteArray:
	return _c.FogSeen()
func fog_rgba() -> PackedByteArray:
	return _c.FogRgba()

## Кадр мини-карты одним вызовом (см. ArmyCore.MinimapPaint, Minimap.gd)
func minimap_paint(bg: PackedByteArray, w: int, h: int, half_x: float, half_z: float,
		fog_on: bool, my_fac: int, pal: PackedByteArray,
		marks: PackedFloat32Array) -> PackedByteArray:
	return _c.MinimapPaint(bg, w, h, half_x, half_z, fog_on, my_fac, pal, marks)
func minimap_dots() -> int:
	return _c.MinimapDots

func fog_source_count() -> int:
	return _c.FogSourceCount()

## Число потоков пакетных проходов ядра (этап D2). Потокам разрешена только
## чистая математика по колонкам; вода/узлы/подача — главный поток
func set_threads(t: int) -> void:
	_c.SetThreads(t)

## Лес-стена сплошная на шаге навигации (perf_config.forest_nav_solid)
func set_forest_solid(on: bool) -> void:
	_c.SetForestSolid(on)

## Сколько лесных карманов залито при сборке сетки (стенды, отчёт)
func forest_pockets() -> int:
	return int(_c.ForestPockets)

func rear_press_arm(i: int, tx: float, tz: float, speed: float, stop: float) -> void:
	_c.RearPressArm(i, tx, tz, speed, stop)

func rear_press_arm_batch(rows: PackedInt32Array, data: PackedFloat32Array) -> void:
	_c.RearPressArmBatch(rows, data)

## Модель в отряде-цели: строка или -1 (crowd > 0 — со штрафом за атакующих)
func squad_pick(sid: int, x: float, z: float, crowd: float) -> int:
	return _c.SquadPick(sid, x, z, crowd)

func rear_press_clear(i: int) -> void:
	_c.RearPressClear(i)

func rear_press_pass(delta: float, shards: int, phase: int) -> int:
	return _c.RearPressPass(delta, shards, phase)

## ── Mass-Push: снос фронта (ТЗ 10.11.2026) ──────────────────────────────────
## Скорость сноса строки, м/с (ноль — снять); дельта кадра ставится раз в
## кадр перед пакетным шагом (ноль — прохода нет)
func mass_drift_set(i: int, vx: float, vz: float) -> void:
	_c.MassDriftSet(i, vx, vz)

func set_mass_drift_delta(delta: float) -> void:
	_c.MassDriftDelta = delta

func mass_drift_rows() -> int:
	return _c.MassDriftRows

## ── Узлы свалки (ТЗ 14.11.2026, push_nodes) ────────────────────────────────
## Пары контакта «отряд ↔ отряд» записями по 5 float (см. ArmyCore.PushContacts)
func push_contacts(pad: float, melee_max: float) -> PackedFloat32Array:
	return _c.PushContacts(pad, melee_max)

## Целевые скорости сноса строкам отрядов (по 6 float на отряд); ответ —
## контактные строки проигрывающих
func push_assign(sids: PackedInt32Array, prm: PackedFloat32Array) -> PackedInt32Array:
	return _c.PushAssign(sids, prm)

func set_push_smooth(on: bool, tau: float) -> void:
	_c.PushSmooth = on
	_c.PushTau = tau

func push_contact(i: int) -> bool:
	return _c.PushContact(i)

func push_target(i: int) -> Vector2:
	return _c.PushTarget(i)

func push_vel(i: int) -> Vector2:
	return _c.PushVel(i)

func push_contact_rows() -> int:
	return _c.PushContactRows

## ── Утопление давлением толпы (ТЗ 10.11.2026) ──────────────────────────────
## Секунды сильного давления в воду подряд до гибели; 0 — выключено
func set_drown_press(sec: float) -> void:
	_c.DrownPressSec = sec

## Обход в шаге (ствол, тело, пол своих) перепроверяет воду (ТЗ 23.11.2026)
func set_step_water_recheck(on: bool) -> void:
	_c.StepWaterRecheck = on

## Полкорпуса над водой: шаг и разведение мерят воду передом корпуса (конница)
func set_wet_pad(i: int, r: float) -> void:
	_c.SetWetPad(i, r)

## Диагностика входов в воду по ветке шага (зонд qa_cav_ford)
func wet_diag(on: bool) -> void:
	_c.WetDiag = on
	_c.WetDiagReset()

func wet_entry(branch: int) -> int:
	return _c.WetEntryAt(branch)

func drowned_by_sep() -> int:
	return _c.DrownedBySep

## Наибольшая сырая поправка разведения, ушедшая в воду (м) с прошлого чтения
func wet_press_max_take() -> float:
	var v: float = sqrt(maxf(float(_c.WetPressMax), 0.0))
	_c.WetPressMax = 0.0
	return v

func wet_press_rows() -> int:
	return _c.WetPressRows

## Упёршихся в воду шагом за кадр и утонувших из них (ТЗ 10.11.2026)
func wade_stuck() -> int:
	return _c.WadeStuck

func drowned_by_wade() -> int:
	return _c.DrownedByWade

## Запасная дорога шага (Unit._move_blocked): шаг в воду не прошёл
func wade_mark(i: int) -> void:
	_c.WadeMark(i)

## Автопилот подхода (этап D1): дальняя дорога к назначенной цели без входа
## в GDScript-автомат; направление — на живую строку цели каждый такт
const F_AUTOPILOT := 1 << 22

## BigStand, этап 4: темп подтягивания и его порог, плановый возврат в
## GDScript раз в cadence, сторона обхода своих — всё, чем ядро заменяет
## покадровый вход в _process_attack у идущего к цели
## Аренда подтягивания (ручка pullup_core): только в окне pull_lim, поводок —
## якорь и радиус (leash_r <= 0 — нет)
func autopilot_arm_pull(i: int, speed: float, pull_speed: float, stop: float,
		pull_lim: float, cadence: float, side_sign: float, lx: float, lz: float,
		leash_r: float) -> void:
	_c.AutopilotArmPull(i, speed, pull_speed, stop, pull_lim, cadence, side_sign, lx, lz, leash_r)

## Аренда подтягивания с пробегом разгона конницы (ручка charge_core)
func autopilot_arm_charge(i: int, speed: float, pull_speed: float, stop: float,
		pull_lim: float, cadence: float, side_sign: float, lx: float, lz: float,
		leash_r: float, c_lx: float, c_lz: float, c_path: float) -> void:
	_c.AutopilotArmCharge(i, speed, pull_speed, stop, pull_lim, cadence, side_sign,
		lx, lz, leash_r, c_lx, c_lz, c_path)

## Пробег разгона из ядра: (x, путь, z); не вёлся — Vector3.INF
func charge_track_take(i: int) -> Vector3:
	return _c.ChargeTrackTake(i)

## Аренда марша (ручка march_core): к точке, стоп за stop, срок cadence
func autopilot_arm_march(i: int, speed: float, gx: float, gz: float, stop: float,
		cadence: float, scan_r: float, stuck: bool, quiet: bool = false) -> void:
	_c.AutopilotArmMarch(i, speed, gx, gz, stop, cadence, scan_r, stuck, quiet)

## Аренда марша ко входу в брод: событие «вход пройден» (см. ArmyCore)
func autopilot_march_ford(i: int, px: float, pz: float, dx: float, dz: float, s_thr: float,
		ax: float, aw: float) -> void:
	_c.AutopilotMarchFord(i, px, pz, dx, dz, s_thr, ax, aw)

func march_ford_wakes() -> int:
	return _c.MarchFordWakes

func set_march_stuck(sec: float, prog: float) -> void:
	_c.SetMarchStuck(sec, prog)

## Будил ли строку детектор застревания марша (признак снимается)
func march_stall_take(i: int) -> bool:
	return _c.MarchStallTake(i)

func autopilot_arm(i: int, speed: float, pull_speed: float, stop: float,
		pull_lim: float, cadence: float, side_sign: float) -> void:
	_c.AutopilotArm(i, speed, pull_speed, stop, pull_lim, cadence, side_sign)

## Поводок подхода: будит выход бойца за leash_r от якоря — см. ArmyCore.AutopilotLeash
func autopilot_leash(i: int, lx: float, lz: float, leash_r: float) -> void:
	_c.AutopilotLeash(i, lx, lz, leash_r)

## «Стоять» на своей точке со взглядом (fx, fz) — см. ArmyCore.AutopilotArmStand
func autopilot_arm_stand(i: int, fx: float, fz: float, cadence: float) -> void:
	_c.AutopilotArmStand(i, fx, fz, cadence)

## Марш стены к точке (Unit._phalanx_march): стоп на ARRIVE_RADIUS
func autopilot_arm_goal(i: int, speed: float, gx: float, gz: float,
		stop: float, cadence: float) -> void:
	_c.AutopilotArmGoal(i, speed, gx, gz, stop, cadence)

func autopilot_clear(i: int) -> void:
	_c.AutopilotClear(i)

func autopilot_pass(delta: float, shards: int, phase: int,
		tick: int, scan_mod: int, scan_r: float,
		flank_trig: float, flank_recheck: int, flank_strength: float) -> int:
	return _c.AutopilotPass(delta, shards, phase, tick, scan_mod, scan_r,
		flank_trig, flank_recheck, flank_strength)

func take_press_woken() -> Array:
	return _c.TakePressWoken()

## ── СПИСОК СТРОК, КОТОРЫМ НУЖЕН GDSCRIPT-ТИК (BigStand-5, этап 1) ─────────
## Диспетчер GameManager идёт по этому списку, а не по реестру узлов: ведомые
## ядром (автопилот, напор, дрёма в ATTACKING, матрица отряда) в него не
## попадают и в интерпретатор не входят вовсе. Биты — зеркало Unit.tick_on
## (F_TICK_ON), «в тике свои часы» (F_TICK_ALWAYS, may_sleep_physics = false)
## и «отряд ведёт матрицей» (F_MATRIX_LED). Разбор — ArmyCore.TickRows
const F_TICK_ON := 1 << 23
const F_TICK_ALWAYS := 1 << 24
const F_MATRIX_LED := 1 << 25
## Ожидание такта агро в ядре (этап 1б): таймер тикает в TickRows
const F_IDLE_WAIT := 1 << 26

## ── ПРИЗРАК «ПОСЛЕДНЕГО ВЫЖИВШЕГО» (ТЗ 28.10.2026, блок 3) ─────────────────
## Биты 0..30 заняты (27-30 — зеркала тишины картинки в ядре), бит 31 —
## знаковый: числом наружу не выдаётся, ядро ставит и читает его своими
## SetGhost/IsGhost (см. ArmyCore.FGhost). Строка под ним для ЧУЖИХ не цель и
## не тело: выбор цели, стрелы, счёт чужих и проверка чужих тел на шаге её
## пропускают; свои (разведение, монах, строй) видят как прежде
func set_ghost(i: int, on: bool) -> void:
	_c.SetGhost(i, on)

func is_ghost(i: int) -> bool:
	return _c.IsGhost(i)

## ── ОТРЯДНЫЕ ПЕРЕСЧЁТЫ ОДНИМ ВЫЗОВОМ (BigStand-5, этап 2) ────────────────
## Коридор: [n, cx, cz, far, watch, fac, clear_trunk, clear_enemy] — габариты,
## стволы и чужие за один переход границы, ответ плоским массивом
func squad_corridor(rows: PackedInt32Array, dead: int, aggro_r: float,
		intercept: float, margin: float) -> PackedFloat32Array:
	return _c.SquadCorridor(rows, dead, aggro_r, intercept, margin)

## ── ПЕРЕСЧЁТ ОТРЯДА ОДНИМ ВЫЗОВОМ ПО ИНДЕКСУ СТРОК ЯДРА (этап 2, 28.09.2026) ──
## Ответ: [n, cx, cz, far, watch, fac, clearTrunk, clearEnemy, nRows, nRankChg,
## nAsleep, nCand, строки…, пары (строка, ряд)…, спящие…, кандидаты на сон…]
const SQR_HEAD := 12
func squad_recalc(sid: int, dead: int, idle: int, aggro_r: float, intercept: float,
		margin: float, dir: Vector3, look: float, half_w: float,
		do_ranks: bool, do_sleep: bool) -> PackedFloat32Array:
	return _c.SquadRecalc(sid, dead, idle, aggro_r, intercept, margin,
		dir.x, dir.z, look, half_w, do_ranks, do_sleep)

## Строк в списке отряда ядра (стендам)
func squad_rows(sid: int) -> int:
	return _c.SquadRows(sid)

func rank_of(i: int) -> int:
	return _c.Rank(i)

## Ряд, назначенный разметкой линии, — в колонку, чтобы SquadRecalc видел его
func set_rank(i: int, r: int) -> void:
	_c.SetRank(i, r)

## Бухгалтерия боя отряда по колонкам (см. ArmyCore.SquadMelee): снимков
## px/pz больше нет — они стоили 32 КБ управляемых аллокаций на пересчёт
func squad_melee(rows: PackedInt32Array, attacking_state: int) -> PackedInt32Array:
	return _c.SquadMelee(rows, attacking_state)

## Отрицательный номер (−i−1) — строка скрыта туманом и тикает реже: дельта
## × fog_slow_div (ТЗ 19.09.2026, Fog-of-War Sleep)
func tick_rows(shards: int, phase: int, attacking_state: int, idle_state: int,
		delta: float, army_ticks: int = 0, player_fac: int = 0, fog_slow_div: int = 0) -> PackedInt32Array:
	return _c.TickRows(shards, phase, attacking_state, idle_state, delta, army_ticks, player_fac, fog_slow_div)

func tick_hidden() -> int:
	return int(_c.TickHidden)

func tick_slowed() -> int:
	return int(_c.TickSlowed)

func idle_wait_arm(i: int, t: float) -> void:
	_c.IdleWaitArm(i, t)

## Возвращает остаток таймера агро — поле бойца на время ожидания заморожено
func idle_wait_clear(i: int) -> float:
	return _c.IdleWaitClear(i)

## Сколько строк ядро оставило себе последним TickRows (стендам)
func tick_skipped() -> int:
	return int(_c.TickSkipped)

func tick_listed() -> int:
	return int(_c.TickListed)

## Полутакт решений боя (этап 4): признак строки и счётчик пропущенных
## Род со своими часами молчит до конца дрёмы перезарядки (ArmyCore.TickRows)
func own_quiet_set(i: int, on: bool) -> void:
	_c.OwnQuietSet(i, on)

func atk_half_set(i: int, on: bool) -> void:
	_c.AtkHalfSet(i, on)

func tick_halved() -> int:
	return int(_c.TickHalved)

## Состав списка на тик: [удар, контакт, подход, покой, прочее]
func tick_lstat(k: int) -> int:
	return int(_c.TickLStat(k))


func rb_create(mm_rid: RID) -> int:
	return _c.RbCreate(mm_rid)

func rb_ensure(b: int, instances: int) -> void:
	_c.RbEnsure(b, instances)

func rb_write_full(b: int, idx: int, pos: Vector3, frame: int, mirror: bool,
		flash: float, hp: float) -> void:
	_c.RbWriteFull(b, idx, pos.x, pos.y, pos.z, frame, mirror, flash, hp)

func rb_write_pos(b: int, idx: int, pos: Vector3) -> void:
	_c.RbWritePos(b, idx, pos.x, pos.y, pos.z)

func rb_write_frame(b: int, idx: int, frame: int) -> void:
	_c.RbWriteFrame(b, idx, frame)

func rb_write_color(b: int, idx: int, r: float, g: float, bl: float, a: float) -> void:
	_c.RbWriteColor(b, idx, r, g, bl, a)

func rb_write_dmg(b: int, idx: int, flash: float, hp: float) -> void:
	_c.RbWriteDmg(b, idx, flash, hp)

func rb_hide_slot(b: int, idx: int) -> void:
	_c.RbHideSlot(b, idx)

func rb_hide_all(b: int) -> void:
	_c.RbHideAll(b)

## Окно чтения слота для стендов: 16 float как есть (не покадровый путь)
func rb_slot(b: int, idx: int) -> PackedFloat32Array:
	return _c.RbSlot(b, idx)

func rb_dirty(b: int) -> bool:
	return _c.RbDirty(b)

func rb_clear_dirty(b: int) -> void:
	_c.RbClearDirty(b)

func rb_flush() -> void:
	_c.RbFlush()

func row_bind(i: int, b: int, idx: int, base_y: float,
		draw: Vector3, draw_init: bool) -> void:
	_c.RowBind(i, b, idx, base_y, draw.x, draw.y, draw.z, draw_init)

func row_unbind(i: int) -> void:
	_c.RowUnbind(i)

func draw_pos(i: int) -> Vector3:
	return _c.DrawPos(i)

func row_sync_draw(i: int, p: Vector3) -> void:
	_c.RowSyncDraw(i, p.x, p.y, p.z)

func batch_visual(delta: float, lerp_k: float, snap_sq: float,
		bob_amp: float, bob_sprint: float, anim_core: bool, decal_core: bool,
		now_ms: int, view_x: float, view_z: float, view_r2: float,
		fog_watch: bool, player_fac: int, flash_sec: float,
		walk_min: float, move_min: float, turn_cos2: float,
		look_core: bool = false, cam_right: Vector3 = Vector3.ZERO, cam_ok: bool = false) -> void:
	_c.BatchVisual(delta, lerp_k, snap_sq, bob_amp, bob_sprint, anim_core, decal_core,
		now_ms, view_x, view_z, view_r2, fog_watch, player_fac, flash_sec,
		walk_min, move_min, turn_cos2, look_core, cam_right.x, cam_right.z, cam_ok)

## ── ВЫБОР ЛЕНТЫ В ЯДРЕ (этап 1, 28.09.2026; perf_config.look_core) ────────
## Таблица лент вида: по 6 float на ленту [бакет, кадров, к/с, loop, base_y, 0]
func look_table_add(packed: PackedFloat32Array) -> int:
	return _c.LookTableAdd(packed)

func row_look_bind(i: int, table: int, idle: int, walk: int, cur: int,
		walk_min2: float, anim_off: float, mirror: bool) -> void:
	_c.RowLookBind(i, table, idle, walk, cur, walk_min2, anim_off, mirror)

func row_look_unbind(i: int) -> void:
	_c.RowLookUnbind(i)

func row_look_bound(i: int) -> bool:
	return _c.RowLookBound(i)

func row_look_cur(i: int) -> int:
	return _c.RowLookCur(i)

## Разовая лента (удар) до until_ms; потом ядро само возвращает walk/idle
func row_look_play(i: int, strip: int, until_ms: int) -> void:
	_c.RowLookPlay(i, strip, until_ms)

## Принудительная лента подкласса (−1 — снять)
func row_look_force(i: int, strip: int) -> void:
	_c.RowLookForce(i, strip)

func row_look_mirror(i: int, mirror: bool) -> void:
	_c.RowLookMirror(i, mirror)

## Поворот спрайта строки в плоскости билборда, радианы (катапульта, ТЗ
## 11.11.2026); no_mirror — ядро не ставит этой строке зеркало
func row_turn(i: int, ang: float, no_mirror: bool = true) -> void:
	_c.RowTurn(i, ang, no_mirror)

## Текущий бакет/слот строки (после переезда ядром GDScript-копия устарела)
func row_rb_b(i: int) -> int:
	return _c.RowRbB(i)

func row_rb_i(i: int) -> int:
	return _c.RowRbI(i)

## Бакеты, которым не хватило слотов под переезд, — растить (обнуляет)
func look_grow_take() -> PackedInt32Array:
	return _c.LookGrowTake()

func set_idle_state(s: int) -> void:
	_c.SetIdleState(s)

## Предохранитель качания ленты шага (ТЗ 12.11.2026, «бег на месте»)
func set_look_jitter(on: bool, ms: int, gross: float, net_frac: float) -> void:
	_c.SetLookJitter(on, ms, gross, net_frac)

## Покачивание шага по факту смещения (ТЗ 23.11.2026, perf_config.bob_fact)
func set_bob_fact(on: bool) -> void:
	_c.BobFact = on

## Покачивание шага в слоте строки сейчас, м (стендам)
func row_bob(i: int) -> float:
	return _c.RowBob(i)

func row_jitter(i: int) -> bool:
	return _c.RowJitter(i)

func look_jitter_sets() -> int:
	return _c.LookJitterSets

## Все слоты бакета — снова свободны (сброс партии)
func rb_reset_free(b: int) -> void:
	_c.RbResetFree(b)

func look_migrations() -> int:
	return _c.LookMigrations

func look_decisions() -> int:
	return _c.LookDecisions

## Зонд «бег на месте» (ТЗ 25.10.2026): строки с лентой ходьбы, сместившиеся
## меньше min_dist за window_ms need_hits окон подряд (ArmyCore.ProbeStuckRows)
func probe_stuck_rows(now_ms: int, min_dist: float, window_ms: int, need_hits: int,
		move_state: int) -> PackedInt32Array:
	return _c.ProbeStuckRows(now_ms, min_dist, window_ms, need_hits, move_state)

## ── ТИХИЕ СТРОКИ (BigStand-5, этап 5) ─────────────────────────────────────
## Боец объявляет себя тихим: GDScript-тик картинки не идёт, пока ядро не
## заметит повод (срок, туман, LOD, ходьба, взгляд ведомого)
func vis_quiet(i: int, look_x: float, look_z: float, moving: bool, moving2: bool,
		seen: bool, lit: bool, wake_at_ms: int, now_ms: int) -> void:
	_c.VisQuiet(i, look_x, look_z, moving, moving2, seen, lit, wake_at_ms, now_ms)

func vis_wake(i: int) -> void:
	_c.VisWake(i)

func vis_is_quiet(i: int) -> bool:
	return _c.VisIsQuiet(i)

## Вспышка попадания у привязанной строки — гасит ядро
func vis_hit(i: int, peak: float, sec: float) -> void:
	_c.VisHit(i, peak, sec)

## Золотое свечение повышения ранга (ТЗ 16.11.2026): таймер и огибающую ведёт ядро
func vis_gold(i: int) -> void:
	_c.VisGold(i)

func vis_gold_left(i: int) -> float:
	return _c.VisGoldLeft(i)

func set_gold_glow(hold: float, fade: float, rise: float, peak: float) -> void:
	_c.SetGoldGlow(hold, fade, rise, peak)

## Строки, которым нужен GDScript-тик картинки на этом шарде
func vis_rows(shards: int, phase: int) -> PackedInt32Array:
	return _c.VisRows(shards, phase)

func vis_listed() -> int:
	return _c.VisListed

func vis_quiet_count() -> int:
	return _c.VisQuietN

## Разлёт в ядре (perf_config.fling_core): таймер секунд, догон без порога
func fling_set(i: int, sec: float) -> void:
	_c.FlingSet(i, sec)

func fling_left(i: int) -> float:
	return _c.FlingLeft(i)

## Поводы пробуждения тихих строк ядром с прошлого вызова (обнуляет):
## [срок, туман, LOD, ход↔стоп лента, ход↔стоп факт, разворот, взгляд ведомого]
func vis_wake_why() -> PackedInt32Array:
	return _c.VisWakeWhyTake()

## Очередь задних рядов (ArmyCore.SetAllyQueue, ТЗ 31.10.2026); gap = 0 — выключена
func set_ally_queue(gap: float, cos_ahead: float, reach_pad: float) -> void:
	_c.SetAllyQueue(gap, cos_ahead, reach_pad)

## Глубина очереди: ждёт только тот, кому до цели ≤ дальности + depth; 0 — без предела
func set_ally_queue_depth(depth: float) -> void:
	_c.SetAllyQueueDepth(depth)

## Поток подходящих (ArmyCore.SetAllyFlow, ТЗ 11.11.2026): узкий пол к своему,
## который сам ещё идёт к цели; 0 — выключено
func set_ally_flow(tight: float) -> void:
	_c.SetAllyFlow(tight)

## Билет прохода своих (ArmyCore.SetAllyPass, ТЗ 15.11.2026): пол к не
## дерущемуся бойцу чужого союзного отряда у идущего к далёкой цели; 0 — выкл.
func set_ally_pass(lim: float, depth: float) -> void:
	_c.SetAllyPass(lim, depth)

## Авангард сквозь дерущихся своих (ArmyCore.SetVanPass, ТЗ 17.11.2026): < 0 — выкл.
func set_van_pass(depth: float) -> void:
	_c.SetVanPass(depth)

func set_van_class(i: int, cls: int) -> void:
	_c.SetVanClass(i, cls)

func van_passes() -> int:
	return _c.BmVanPass

func ally_passes() -> int:
	return int(_c.BmAllyPass)

func ally_flow_passed() -> int:
	return _c.BmAllyFlow

## Обход своего при лобовом упоре под полом сближения: доля шага по касательной; 0 — стоять
func set_ally_detour(frac: float) -> void:
	_c.SetAllyDetour(frac)

## Стендам: сколько шагов ушло в обход своего (накопительно)
func ally_detours() -> int:
	return int(_c.BmAllyDetour)

## Стендам: сколько шагов встало в очередь (накопительно)
func queue_holds() -> int:
	return int(_c.BmQueueHold)

## Свои за спиной строки row против (dx, dz) — опора рядов толчка
func support_behind(row: int, dx: float, dz: float, rng: float, cos_min: float, cap: int) -> int:
	return int(_c.SupportBehind(row, dx, dz, rng, cos_min, cap))

## Пол сближения своих в бою (см. ArmyCore.SetAllyFloor); own = 0 — выключен.
## base — норма, от которой выведен пол (личный радиус крупных — той же долей)
func set_ally_floor(own: float, cross: float, attacking_state: int, base: float) -> void:
	_c.SetAllyFloorBase(base)
	_c.SetAllyFloor(own, cross, attacking_state)

## Стендам: сколько шагов срезал пол сближения своих (накопительно)
func ally_floor_blocked() -> int:
	return _c.BmAllyBlocked

## ── ДЕКЛАРАТИВНЫЕ СТРЕЛЫ (хак физтика №1) ─────────────────────────────────
## Измерительная ручка: проверка чужих тел на шаге выключена (потолок хака №2)
func set_skip_body_scan(on: bool) -> void:
	_c.SkipBodyScan = on

## Лента фронта, этап 4: удержанный резерв разведение тел не считает
func set_front_skip_sep(on: bool) -> void:
	_c.FrontSkipSep = on

## Пересмотр подтягивания: раз в n окон строка подтягивания уходит в автомат
## GDScript (скан заслона). 0 — выключено. ТЗ 03.11.2026, п. 5
## Быстрый отсев гигантов в пакетном шаге (perf_config.giant_cull)
func set_giant_cull(on: bool) -> void:
	_c.GiantCull = on

## Выбор цели отряда по чужому отряду (см. ArmyCore.PickFoe): чужие — раз на вызов
func pick_foe_begin(pos: PackedVector3Array, panic: PackedByteArray, att: PackedInt32Array) -> void:
	_c.PickFoeBegin(pos, panic, att)

func pick_foe_att(att: PackedInt32Array) -> void:
	_c.PickFoeAtt(att)

func pick_foe(up: Vector3, far_lim: float, panic_r: float, ranged: bool, urng: float, crowd: float) -> Vector2:
	return _c.PickFoe(up, far_lim, panic_r, ranged, urng, crowd)

func set_pull_rescan(n: int) -> void:
	_c.PullRescan = n

## ax_k — масштаб оси: единица у стрелы, меньше у кости гнолла (признак
## кувырка в полёте, разбор — в ArmyCore._afAxK и mm_arrow.gdshader)
func arrow_launch(id: int, b: int, slot: int, s: Vector3, e: Vector3,
		arc_h: float, rate: float, fac: int, ax_k: float = 1.0) -> void:
	_c.ArrowLaunch(id, b, slot, s, e, arc_h, rate, fac, ax_k)

func arrow_cancel(id: int) -> void:
	_c.ArrowCancel(id)

func arrow_flights() -> int:
	return _c.ArrowFlights()

func batch_arrows(delta: float, hit_radius: float) -> void:
	_c.BatchArrows(delta, hit_radius, 0.0)

## [id, жертва|null, точка, ось] × N
func take_arrow_events() -> Array:
	return _c.TakeArrowEvents()

## ── СНАРЯДЫ БЕЗ УЗЛА (BigStand-5, этап 3) ────────────────────────────────
## Флаги полёта — те же биты, что ArmyCore.Pf*
const PF_SNIPE := 1 << 1
const PF_TARGET := 1 << 2
const PF_BONE := 1 << 3

## Выстрел: слот слоя ядро берёт само; −1 — в слое нет свободного слота
## (вызывающий растит слой rb_grow и повторяет)
func projectile_fire(b: int, s: Vector3, e: Vector3, arc_h: float, rate: float,
		fac: int, ax_k: float, dmg: float, shooter_id: int, tgt_id: int, flags: int,
		length: float, life: float, fade: float, max_age: float) -> int:
	return _c.ProjectileFire(b, s, e, arc_h, rate, fac, ax_k, dmg, shooter_id,
		tgt_id, flags, length, life, fade, max_age)

func batch_arrows_relief(delta: float, hit_radius: float, relief_amp: float) -> void:
	# Хитбокс по телу (ТЗ 20.10.2026, блок 7): ручка читается каждый кадр —
	# её переключают на живой сцене для A/B; база тела — общий SEP_MIN_DIST
	_c.ArrowBodyHit = _Opt.arrow_body_hit
	_c.HitBodyBase = Unit.SEP_MIN_DIST
	_c.BatchArrows(delta, hit_radius, relief_amp)

func has_projectile_events() -> bool:
	return _c.HasProjectileEvents()

## [id, тип, строка жертвы, id стрелка, id цели, флаги, слой, слот] × N
func take_projectile_events_i() -> PackedInt64Array:
	return _c.TakeProjectileEventsI()

## [x, y, z, ax, ay, az, урон, длина] × N
func take_projectile_events_f() -> PackedFloat32Array:
	return _c.TakeProjectileEventsF()

## [n, x, y, z] × групп промахов за кадр (клетки 32 м) или пусто
func take_miss_sound() -> PackedFloat32Array:
	return _c.TakeMissSound()

## Промах / посадка у здания: втыкание в грунт целиком в ядре → id торчащей
func projectile_land(b: int, slot: int, pos: Vector3, axis: Vector3,
		length: float, life: float, fade: float, relief_amp: float, src_id: int = 0) -> int:
	return _c.ProjectileLand(b, slot, pos.x, pos.y, pos.z, axis.x, axis.y, axis.z,
		length, life, fade, relief_amp, src_id)

## В тело (in_corpse — без срока, гасит тело) или декором с сроком
func projectile_stick(b: int, slot: int, at: Vector3, dir: Vector3, length: float,
		in_corpse: bool, life: float, fade: float) -> int:
	return _c.ProjectileStick(b, slot, at.x, at.y, at.z, dir.x, dir.y, dir.z,
		length, in_corpse, life, fade)

func projectile_drop(b: int, slot: int) -> void:
	_c.ProjectileDrop(b, slot)

func projectile_config(max_stuck: int, evict_fade: float, min_down: float,
		exposed: float, jitter: float) -> void:
	_c.ProjectileConfig(max_stuck, evict_fade, min_down, exposed, jitter)

func flights_on(b: int) -> int:
	return _c.FlightsOn(b)

## Стендам: [id, слой, слот, флаги] × N
func flight_list() -> PackedInt32Array:
	return _c.FlightList()

## Стендам: [sx, sy, sz, ex, ey, ez, t, возраст, дуга, темп, урон] или пусто
func flight_info(id: int) -> PackedFloat32Array:
	return _c.FlightInfo(id)

## Стендам: instance id стрелка полёта (0 — нет)
func flight_shooter(id: int) -> int:
	return _c.FlightShooter(id)

func stuck_tick(delta: float) -> void:
	_c.StuckTick(delta)

func stuck_fade(id: int, secs: float) -> void:
	_c.StuckFade(id, secs)

func stuck_remove(id: int) -> void:
	_c.StuckRemove(id)

func stuck_count() -> int:
	return _c.StuckCount()

func projectiles_reset() -> void:
	_c.ProjectilesReset()

func stuck_fading_count() -> int:
	return _c.StuckFadingCount()

func stuck_left(id: int) -> float:
	return _c.StuckLeft(id)

func stuck_is_fading(id: int) -> bool:
	return _c.StuckIsFading(id)

func stuck_in_corpse(id: int) -> bool:
	return _c.StuckInCorpse(id)

## Стендам: [id, слой, слот, вТеле, id полёта] × N в порядке вставки
func stuck_list() -> PackedInt32Array:
	return _c.StuckList()

func rb_acquire(b: int) -> int:
	return _c.RbAcquire(b)

func rb_release(b: int, idx: int) -> void:
	_c.RbRelease(b, idx)

func rb_grow(b: int, new_cap: int) -> void:
	_c.RbGrow(b, new_cap)

func rb_free_count(b: int) -> int:
	return _c.RbFreeCount(b)

## Лента строки: кадров, к/с, зацикленность, стартовая фаза (в кадрах). Кадр
## дальше листает BatchVisual (этап E1)
func row_anim(i: int, frames: int, fps: float, loop: bool, phase: float) -> void:
	_c.RowAnim(i, frames, fps, loop, phase)

## Смещения по высоте колец, теней и полосок — один раз
func decal_config(ring_y: float, shadow_y: float, hp_y: float) -> void:
	_c.DecalConfig(ring_y, shadow_y, hp_y)

func decal_bind(i: int, ring_b: int, sh_b: int, idx: int) -> void:
	_c.DecalBind(i, ring_b, sh_b, idx)

func decal_place(i: int, ring_b: int, sh_b: int, idx: int, kx: float, kz: float,
		shk: float, x: float, y: float, z: float) -> void:
	_c.DecalPlace(i, ring_b, sh_b, idx, kx, kz, shk, x, y, z)

func decal_place_row(i: int, ring_b: int, sh_b: int, idx: int, kx: float, kz: float, shk: float) -> void:
	_c.DecalPlaceRow(i, ring_b, sh_b, idx, kx, kz, shk)

func decal_drop(i: int, ring_b: int, sh_b: int, idx: int) -> void:
	_c.DecalDrop(i, ring_b, sh_b, idx)

## Пачкой — один переход на всё выделение (ручка sel_decal_batch)
func decal_place_rows(rows: PackedInt32Array, ring_b: int, sh_b: int, idx: PackedInt32Array, k: PackedFloat32Array) -> void:
	_c.DecalPlaceRows(rows, ring_b, sh_b, idx, k, rows.size())

func decal_drops(rows: PackedInt32Array, ring_b: int, sh_b: int, idx: PackedInt32Array) -> void:
	_c.DecalDrops(rows, ring_b, sh_b, idx, rows.size())

func decal_unbind(i: int) -> void:
	_c.DecalUnbind(i)

func hp_bind(i: int, b: int, idx: int) -> void:
	_c.HpBind(i, b, idx)

func hp_unbind(i: int) -> void:
	_c.HpUnbind(i)

## Полный трансформ слота (базис + точка), цвет не трогается
func rb_write_xform(b: int, idx: int, b0: Vector3, b1: Vector3, b2: Vector3,
		pos: Vector3) -> void:
	_c.RbWriteXform(b, idx, b0, b1, b2, pos)

## Направление, посчитанное пакетным боем
func facing_x(i: int) -> float:
	return _c.FacingX(i)

func facing_z(i: int) -> float:
	return _c.FacingZ(i)

func set_flag(i: int, bit: int, on: bool) -> void:
	_c.SetFlag(i, bit, on)

func has_flag(i: int, bit: int) -> bool:
	return _c.HasFlag(i, bit)

func pos_ready(i: int) -> bool:
	return _c.PosReady(i)

# ── СЕТКА ───────────────────────────────────────────────────────────────────
func rebuild_grid() -> void:
	_c.RebuildGrid()

func grid_cells() -> int:
	return _c.GridCells()

func grid_units() -> int:
	return _c.GridUnits()

func grid_cell_size() -> float:
	return _c.GridCellSize()

# ── СКАНЫ СОСЕДЕЙ ───────────────────────────────────────────────────────────
func enemy_near(x: float, z: float, my_faction: int, radius: float) -> bool:
	return _c.EnemyNear(x, z, my_faction, radius)

func allies_count_near(row: int, at_x: float, at_z: float, radius: float,
		limit: int) -> int:
	return _c.AlliesCountNear(row, at_x, at_z, radius, limit)

func ally_overlap(row: int, at_x: float, at_z: float, min_dist: float,
		max_push: float) -> Vector3:
	return _c.AllyOverlap(row, at_x, at_z, min_dist, max_push)

func enemy_block(row: int, tx: float, tz: float, min_dist: float, away_ok: bool = false) -> Vector3:
	return _c.EnemyBlock(row, tx, tz, min_dist, away_ok)

## Окно для стендов: сколько живых С ЭТИМИ БИТАМИ стоят ближе radius к чужому
func enemy_overlap_count_flagged(radius: float, mask: int) -> int:
	return _c.EnemyOverlapCountFlagged(radius, mask)

## Окно для стендов: сколько живых стоят ближе radius к чужому телу
## (инвариант твёрдости строя, см. ArmyCore.EnemyOverlapCount)
func enemy_overlap_count(radius: float) -> int:
	return _c.EnemyOverlapCount(radius)

## ── ЛЕНТА ФРОНТА (проект 27.11.2026, этапы 0-1: только расчёт) ─────────────
func front_pass(reach_slack: float, melee_cap: float, strike_def: float,
		support_depth: float, inherit_r: float, coherence: float, phases: int, phase: int) -> Variant:
	return _c.FrontPass(reach_slack, melee_cap, strike_def, support_depth, inherit_r, coherence, phases, phase)
func front_rows() -> PackedFloat32Array:
	return _c.FrontRows()
func front_bands() -> PackedByteArray:
	return _c.FrontBands()
func front_stat() -> PackedFloat32Array:
	return _c.FrontStat()
func front_stat_reset() -> void:
	_c.FrontStatReset()
func front_set_squad_depth(sid: int, depth: float) -> void:
	_c.FrontSetSquadDepth(sid, depth)
func front_band_of(i: int) -> int:
	return _c.FrontBandOf(i)
func front_set_squad(sid: int, rows: int, col_w: float) -> void:
	_c.FrontSetSquad(sid, rows, col_w)
func front_hold_mark(i: int) -> void:
	_c.FrontHoldMark(i)
func front_hold_arm(i: int, stop: float, cadence: float, side_sign: float, thr: float) -> void:
	_c.FrontHoldArm(i, stop, cadence, side_sign, thr)
func front_wake_flush() -> int:
	return _c.FrontWakeFlush()
func front_depths() -> PackedFloat32Array:
	return _c.FrontDepths()
func contact_probe(ally_r: float, attacking: int, far_r: float) -> PackedFloat32Array:
	return _c.ContactProbe(ally_r, attacking, far_r)

func allies_ahead(row: int, dx_dir: float, dz_dir: float, look: float,
		half_width: float) -> int:
	return _c.AlliesAhead(row, dx_dir, dz_dir, look, half_width)

func nearest_enemy_offset(row: int, radius: float) -> Vector3:
	return _c.NearestEnemyOffset(row, radius)

func best_enemy(row: int, radius: float, crowd_penalty: float):
	return _c.BestEnemy(row, radius, crowd_penalty)

## Чужое живое тело, в которое упёрся последний заблокированный шаг строки
## (ядро запомнило при блокировке); null — нет или устарело (09.11.2026)
func contact_unit(row: int):
	return _c.ContactUnit(row)

func best_enemy_w(row: int, radius: float, crowd_penalty: float, use_prio: bool):
	return _c.BestEnemyW(row, radius, crowd_penalty, use_prio)

## prio: 0 — ближайший, 1 — вес стрелка, 2 — вес конницы
func best_enemy_prio(row: int, radius: float, crowd_penalty: float, prio: int):
	return _c.BestEnemyPrio(row, radius, crowd_penalty, prio)

func nearest_of_side(x: float, z: float, want_side: int, radius: float):
	return _c.NearestOfSide(x, z, want_side, radius)

## Самый раненый свой (доля запаса) в радиусе, без массива; null — раненых нет
func most_wounded_of_side(x: float, z: float, side: int, radius: float, exclude_row: int):
	return _c.MostWoundedOfSide(x, z, side, radius, exclude_row)

## Узлы собирает GDScript по строкам (SpatialGrid.query_radius, этап 4):
## Godot-массив узлов из C# — финализируемая обёртка на каждый элемент
func query_radius(x: float, z: float, radius: float) -> Array:
	return GameManager.unit_grid.query_radius(Vector3(x, 0.0, z), radius)

## Те же бойцы — СТРОКАМИ ядра (PackedInt32Array, без финализируемых
## обёрток на элемент; BigStand-5, этап 4). Узел по строке — GameManager._row_units
func query_radius_rows(x: float, z: float, radius: float) -> PackedInt32Array:
	return _c.QueryRadiusRows(x, z, radius)

## Порция живых строк, стоящих в клетке скалы/леса-стены (ТЗ 22.10.2026)
func trapped_rows(budget: int) -> PackedInt32Array:
	return _c.TrappedRows(budget)

## Счёт живых чужих в радиусе без массива
func enemy_count(x: float, z: float, radius: float, fac: int) -> int:
	return _c.EnemyCount(x, z, radius, fac, Unit.State.DEAD)

# ── РЕЕСТР СТВОЛОВ ──────────────────────────────────────────────────────────
# Переехал сюда из GameManager вместе с колонками: это был последний вызов
# наружу, остававшийся ВНУТРИ шага. Теперь пакетный проход не пересекает
# границу языков вовсе
func register_trunk(pos: Vector3, radius: float) -> void:
	_c.RegisterTrunk(pos, radius)

func unregister_trunk(pos: Vector3) -> void:
	_c.UnregisterTrunk(pos)

func clear_trunks() -> void:
	_c.ClearTrunks()

func trunk_count() -> int:
	return _c.TrunkCount()

func trunk_block(x: float, z: float, body_r: float) -> Vector3:
	return _c.TrunkBlock(x, z, body_r)

func trunk_near(x: float, z: float, radius: float) -> bool:
	return _c.TrunkNear(x, z, radius)

# ── ФУНДАМЕНТЫ ПОСТРОЕК (ТЗ 19.09.2026 «коллизии зданий») ──────────────────
# Постройка — ряд кругов (x, z, r), ключ — instance id; блокируют шаг любой
# стороны (скольжение вдоль, стоящий внутри выходит) и режут сетку навигации
func register_obstacle(id: int, flat: PackedFloat32Array) -> void:
	_c.RegisterObstacle(id, flat)

func unregister_obstacle(id: int) -> void:
	_c.UnregisterObstacle(id)

func clear_obstacles() -> void:
	_c.ClearObstacles()

func obstacle_count() -> int:
	return int(_c.ObstacleCount())

## Вектор выталкивания из ближайшего фундамента (как trunk_block)
func bld_block(x: float, z: float, body_r: float) -> Vector3:
	return _c.BldBlock(x, z, body_r)

## Глубина проникновения точки в фундамент; 0 — свободно
func bld_depth(x: float, z: float, body_r: float) -> float:
	return float(_c.BldDepth(x, z, body_r))

func bld_near(x: float, z: float, radius: float) -> bool:
	return bool(_c.BldNear(x, z, radius))

## Сколько ячеек сетки навигации заняли постройки (стендам)
func nav_bld_cells() -> int:
	return int(_c.NavBldCells)

# ── ПАКЕТНЫЕ ПРОХОДЫ ────────────────────────────────────────────────────────
func batch_move(lim_x: float, lim_z: float, bounds_on: bool, water_on: bool,
		block_r: float, trunk_clear: float, relief_amp: float, gm) -> int:
	return _c.BatchMove(lim_x, lim_z, bounds_on, water_on, block_r, trunk_clear,
		relief_amp, gm)

func request_step(i: int, sx: float, sz: float, fl: int) -> void:
	_c.RequestStep(i, sx, sz, fl)

## Заявки на шаг ПАЧКОЙ: один переход границы на кадр вместо одного на бойца.
## Разбор — в шапке ArmyCore.BatchMoveQueued
func batch_move_queued(rows: PackedInt32Array, xs: PackedFloat32Array,
		zs: PackedFloat32Array, fls: PackedInt32Array,
		lim_x: float, lim_z: float, bounds_on: bool, water_on: bool,
		block_r: float, trunk_clear: float, relief_amp: float, gm) -> int:
	return _c.BatchMoveQueued(rows, xs, zs, fls, lim_x, lim_z, bounds_on,
		water_on, block_r, trunk_clear, relief_amp, gm, -1)

## cross_squad — во сколько раз шире держатся бойцы РАЗНЫХ отрядов
## (см. Unit.SEP_CROSS_SQUAD и разбор в ArmyCore.BatchSeparation)
func batch_separation(delta: float, min_dist: float, max_step: float,
		interval: float, lim_x: float, lim_z: float, moving_state: int,
		attacking_state: int, water_on: bool, gm, deadzone: float = 0.0,
		relief_amp: float = 0.0, cross_squad: float = 1.0,
		pass_relief: float = 1.0, trunk_clear: float = 0.0) -> int:
	return _c.BatchSeparation(delta, min_dist, max_step, interval, lim_x, lim_z,
		moving_state, attacking_state, water_on, gm, deadzone, relief_amp,
		cross_squad, pass_relief, trunk_clear)

func advance_matrix(rows: PackedInt32Array, ax: float, az: float, ny: float,
		cx: float, cz: float, amp: float = 0.0) -> int:
	return _c.AdvanceMatrix(rows, ax, az, ny, cx, cz, amp)

func push_to_nodes(rows: PackedInt32Array) -> void:
	_c.PushToNodes(rows)

## ГАБАРИТЫ ОТРЯДА ПО СТРОКАМ. Возвращает [n, cx, cz, radius, watch, faction].
##
## Здесь был harvest_squad, который принимал СПИСОК ОБЪЕКТОВ и снимал точки из
## узлов. С переездом колонок в солвер это стало худшим местом всего перехода:
## три чтения свойства через Variant на каждого бойца — ветка squad_corridor
## подорожала с 615 до 2977 мкс на кадр. Снимать точки из узлов больше не нужно
## вовсе — колонку ведут пакетный шаг и разбор наложения. Остался один переход
## границы на ОТРЯД вместо трёх на БОЙЦА
func squad_bounds(rows: PackedInt32Array, dead: int,
		aggro_r: float, intercept: float) -> Array:
	return _c.SquadBounds(rows, dead, aggro_r, intercept)

# ── ДИАГНОСТИКА ПАКЕТНОГО ШАГА (читают стенды) ──────────────────────────────
var bm_pending: int:
	get: return _c.GetBmPending()
var bm_trunk_calls: int:
	get: return _c.GetBmTrunkCalls()
var bm_enemy_scans: int:
	get: return _c.GetBmEnemyScans()
var bm_blocked: int:
	get: return _c.GetBmBlocked()
