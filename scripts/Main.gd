extends Node3D
class_name Main

enum Phase { MAIN_MENU, PLACING_CASTLE, PLACING_BUILDING, PLAYING, VICTORY, DEFEAT }

const _BBUtil   := preload("res://scripts/BillboardUtil.gd")
const _UIAssets := preload("res://scripts/UIAssets.gd")
## Экран загрузки (ТЗ 21.10.2026): этапы сборки партии двигают его полосу.
## Без открытого экрана (стенды грузят Main.tscn напрямую) вызовы пустые
const _Loading  := preload("res://scripts/ui/LoadingScreen.gd")
const _UCfg     := preload("res://scripts/unit_stats_config.gd")
const _CSite    := preload("res://scripts/ConstructionSite.gd")
# ИИ вынесен в отдельный файл: логика в EnemyAI.gd, ЧИСЛА — в ai_start_army_limit.gd
const _EnemyAI  := preload("res://scripts/EnemyAI.gd")
const _AICfg    := preload("res://scripts/ai_start_army_limit.gd")
## Куча руды как единый объект. Через preload, а не по class_name: кэш
## глобальных классов в этом проекте уже ломал сборку (см. память проекта)
const _MineCluster := preload("res://scripts/MineCluster.gd")

const VICTORY_CHECK_INTERVAL := 3.0

# ─────────────────────────────────────────────────────────────────────────────
# РАЗМЕР МИРА
# Одно число управляет ВСЕМ: жёсткой границей, зоной генерации, привязками баз,
# пределами камеры и оформлением края. Раньше половина карты (75 м) была
# рассыпана литералами по десятку мест — трогать размер было нельзя.
# ─────────────────────────────────────────────────────────────────────────────
const MAP_HALF_LEGACY := 75.0          # как было (квадрат 150×150)
## ── КАРТА ВТРОЕ БОЛЬШЕ (заказ владельца, 09.09.2026) ────────────────────────
## «В 3 раза» читается ПО ПЛОЩАДИ: 2.25² = 5.06 против прежних 1.3² = 1.69, то
## есть ровно ×3.0 к площади поля. Линейное ×3 (карта 780 × 440 м, ×9 по
## площади) утроило бы стоимость тумана, леса и куч ресурсов сверх всякого
## запаса кадра — и марш через такую карту занимал бы шесть минут
const MAP_GROWTH      := 2.25          # ×2.25 по ширине и длине = ×3 по площади
## Половина стороны РАВНОВЕЛИКОГО КВАДРАТА. Прямая ссылка на прежний размер:
## прямоугольник ниже подобран так, чтобы площадь осталась ровно такой же
const MAP_HALF_EQUIV := MAP_HALF_LEGACY * MAP_GROWTH   # 97.5 → квадрат 195×195

# ── ФОРМА КАРТЫ: ПРЯМОУГОЛЬНИК 16:9 ──────────────────────────────────────────
# Поле вытянуто по горизонтали, как экран. ПЛОЩАДЬ СОХРАНЕНА от квадратной
# карты: 260 × 146.25 = 38 025 м² = 195². Значит ни плотность леса, ни число
# ресурсов, ни нагрузка на кадр от смены формы не поехали.
# Обе полуоси считаются из одного числа: MAP_HALF_EQUIV × √(16/9) и ÷ √(16/9).
const MAP_ASPECT := 16.0 / 9.0
## Половина ШИРИНЫ поля (ось X, длинная сторона) при масштабе 1.0
const MAP_HALF_X_BASE := 225.0   # MAP_HALF_EQUIV * sqrt(MAP_ASPECT) = 168.75 × 1.3333
## Половина ВЫСОТЫ поля (ось Z, короткая сторона) при масштабе 1.0
const MAP_HALF_Z_BASE := 126.5625   # MAP_HALF_EQUIV / sqrt(MAP_ASPECT) = 168.75 × 0.75
## ── МАСШТАБ КАРТЫ (ТЗ 03.12.2026, кооп, ручка perf_config.coop_map_scale) ──
## Полуоси и всё, что из них выведено (зоны генерации, зажимы, якоря баз), —
## статические поля, а не константы: их пересчитывает set_map_scale первой
## строкой Main._ready, до посадки мира. При масштабе 1.0 числа те же, что были
## константами. Русло, брод и пень стоят в абсолютных координатах центра —
## растут края: базы уезжают в углы, поля между базой и рекой шире
static var map_scale: float = 1.0
static var MAP_HALF_X: float = MAP_HALF_X_BASE
static var MAP_HALF_Z: float = MAP_HALF_Z_BASE
const MAP_SCALE_MAX := 1.6

static func set_map_scale(k: float) -> void:
	map_scale = clampf(k, 1.0, MAP_SCALE_MAX)
	_apply_map_half(MAP_HALF_X_BASE * map_scale, MAP_HALF_Z_BASE * map_scale)

## Своя карта (редактор, ТЗ 08.12.2026): полуоси любые, не кратные базовым
static func set_map_half(hx: float, hz: float) -> void:
	map_scale = hx / MAP_HALF_X_BASE
	_apply_map_half(hx, hz)

static func _apply_map_half(hx: float, hz: float) -> void:
	MAP_HALF_X = hx
	MAP_HALF_Z = hz
	GEN_HALF_X = MAP_HALF_X - 9.0
	GEN_HALF_Z = MAP_HALF_Z - 9.0
	RES_HALF_X = MAP_HALF_X - 13.0
	RES_HALF_Z = MAP_HALF_Z - 13.0
	MAP_CLAMP_X = MAP_HALF_X - 5.0
	MAP_CLAMP_Z = MAP_HALF_Z - 5.0
	PLAYER_BASE_ANCHOR = Vector3(
		-MAP_HALF_X + BASE_CORNER_INSET + PLAYER_START_SHIFT, 0.0,
		-MAP_HALF_Z + BASE_CORNER_INSET + PLAYER_START_SHIFT)
	ENEMY_BASE_ANCHOR = Vector3(
		-MAP_HALF_X + BASE_CORNER_INSET + PLAYER_START_SHIFT, 0.0,
		 MAP_HALF_Z - BASE_CORNER_INSET - PLAYER_START_SHIFT)
	SIDE3_BASE_ANCHOR = Vector3(
		 MAP_HALF_X - BASE_CORNER_INSET - PLAYER_START_SHIFT, 0.0,
		 MAP_HALF_Z - BASE_CORNER_INSET - PLAYER_START_SHIFT)
	SIDE4_BASE_ANCHOR = Vector3(MAP_HALF_X * SIDE4_X_FRAC, 0.0,
		-MAP_HALF_Z + BASE_CORNER_INSET + PLAYER_START_SHIFT)

## ── БАЗЫ СТОРОН СЛОТОВ 3–4 (ТЗ 05.12.2026, лобби на 4 слота) ──────────────
## Левый берег занят игроком (верх) и красным (низ), правый верхний угол —
## деревня орды. Слот-сторона 4 (FACTION_SIDE3) — правый нижний угол, зеркало
## красного через реку; сторона 5 (FACTION_SIDE4) — верхняя кромка правого
## берега между рекой и деревней орды (доля полуоси X). На карте 1.0 база 5
## в ~80 м от деревни — четыре стороны рассчитаны на карту ×1.3
## (perf_config.lobby_map_scale), там до деревни ~100 м
const SIDE4_X_FRAC := 0.35
static var SIDE3_BASE_ANCHOR: Vector3 = Vector3(
	 MAP_HALF_X_BASE - BASE_CORNER_INSET - PLAYER_START_SHIFT, 0.0,
	 MAP_HALF_Z_BASE - BASE_CORNER_INSET - PLAYER_START_SHIFT)
static var SIDE4_BASE_ANCHOR: Vector3 = Vector3(MAP_HALF_X_BASE * SIDE4_X_FRAC, 0.0,
	-MAP_HALF_Z_BASE + BASE_CORNER_INSET + PLAYER_START_SHIFT)

## Якорь базы стороны: игрок, красный, стороны слотов 3–4
static func base_anchor_of(f: int) -> Vector3:
	match f:
		Constants.FACTION_PLAYER: return PLAYER_BASE_ANCHOR
		Constants.FACTION_ENEMY: return ENEMY_BASE_ANCHOR
		Constants.FACTION_SIDE3: return SIDE3_BASE_ANCHOR
		Constants.FACTION_SIDE4: return SIDE4_BASE_ANCHOR
	return Vector3.INF

## Множитель плотности ресурсов и леса по площади (ручка map_density_scale):
## при масштабе 1.0 — ровно 1, карта прежняя
static func density_mult() -> float:
	return map_scale * map_scale if _OptS.map_density_scale else 1.0
const _OptS := preload("res://scripts/perf_config.gd")
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _CWorld := preload("res://scripts/map/CustomWorld.gd")
const _SpawnSpot := preload("res://scripts/map/SpawnSpot.gd")

# ─────────────────────────────────────────────────────────────────────────────
# РЕКА, БРОД, ГОРА (заказ владельца, 09.09.2026)
#
# Река идёт по центру карты ВДОЛЬ Z (между базами: игрок в −X, ИИ в +X) с
# лёгким меандром; вода непроходима. Посередине — ШИРОКИЙ БРОД: мелководье,
# по которому ходят, а в воде стоят камни (Tileset/Rocks). Поиска пути в игре
# нет, поэтому берег ВЕДЁТ К БРОДУ сам: шаг в воду скользит вдоль реки в ту
# сторону, где брод (см. slide_around_water). Гора — гауссов холм у замка
# игрока; за ней, «ниже» по экрану, логово тролля (goblin_config.LAIR_OFFSET)
# ─────────────────────────────────────────────────────────────────────────────
const RIVER_ENABLED := true
## Река-формула жива: выключатель и НЕ своя карта (ТЗ 08.12.2026, редактор
## карт — там вода задана клетками, scripts/map/CustomMap.gd). Все потребители
## русла спрашивают это, а не константу
static func river_live() -> bool:
	return RIVER_ENABLED and not _CMap.on
const RIVER_HALF_W := 9.0          # полуширина русла, м
## ── РУСЛО ДУГОЙ, А НЕ «РЕМНЁМ» (ТЗ 13.11.2026, вечер, по референсам) ────────
## Было 10·sin(0.025 z): на поле ±126 м это почти прямая полоса. Теперь —
## S-изгиб на всё поле (первая гармоника, полупериод ~180 м: вверху русло
## уходит к правому берегу, внизу — к левому) плюс мелкая излучина второй
## гармоникой. Наклон оси у брода ~0.27 (гармоники гасят друг друга), в
## худшей точке ~0.7 — откос и полоса воды меряются по X, как и прежде.
## ФОРМУЛА ОДНА В ЧЕТЫРЁХ МЕСТАХ: river_x здесь, ArmyCore.RiverX (C#,
## SetRiverShape2) и шейдеры воды/пены/песка/берега/земли (uniform
## meander, meander_k, meander2, meander2_k) — менять только вместе
const RIVER_MEANDER := -28.0       # амплитуда первой гармоники, м (знак — куда изгиб)
const RIVER_MEANDER_K := 0.0175    # частота первой гармоники, 1/м
const RIVER_MEANDER2 := 5.0        # амплитуда излучины, м
const RIVER_MEANDER2_K := 0.045    # частота излучины, 1/м
## РЕКА В НИЗИНЕ (заказ 10.09.2026 по референсу): русло просажено на полтора
## метра, берег — крутой откос в 3.5 м (уклон 0.43 > HILL_CLIFF_SLOPE, то есть
## рисовался СТЕНОЙ обрыва; с 13.11.2026 — травой: тайл стены по клеткам и
## давал «лесенку» над урезом), зеркало воды стоит на WATER_DROP глубины ниже
## кромки берега (water_surface_y). Брод по-прежнему по щиколотку
const RIVER_DEPTH := 1.5           # просадка дна глубокой воды, м (было 0.45)
const RIVER_BANK := 3.5            # полоса откоса берега, м (было 2.0)
const WATER_DROP := 0.2            # зеркало воды: доля глубины ниже кромки берега
const FORD_Z := 0.0                # середина брода по Z
const FORD_HALF := 18.0            # полуширина брода по Z, м (проходимая полоса)
const FORD_DEPTH := 0.14           # просадка брода: по щиколотку
const FORD_ROCKS := 26             # камней в воде брода
## Запас от края брода, в который полосы отряда не заходят: у самой кромки
## полосы лежит уже глубокая вода, и крайний боец отряда съезжал бы в неё
const FORD_LANE_MARGIN := 4.0
## ── НОГИ НА СУШЕ: СКОЛЬКО ГРУНТА ОБЯЗАНО ТОРЧАТЬ НАД ВОДОЙ, МЕТРЫ ─────────
## Жалоба владельца со скриншотом (спринт 15): «юниты сидят ногами в воде у
## береговой линии». Виновата была не проверка воды, а ЕЁ МЕРА: непроходимой
## считалась полоса RIVER_HALF_W + LAKE_MARGIN = 9.6 м от оси русла, а зеркало
## воды лежит ТАМ, ГДЕ ГРУНТ ОПУСКАЕТСЯ НИЖЕ НЕГО, и это совсем другое число.
## Арифметика: русло просажено на RIVER_DEPTH = 1.5 м, зеркало стоит на
## WATER_DROP = 0.2 доли ниже кромки берега, откос идёт RIVER_BANK = 3.5 м —
## значит грунт уходит под воду уже в 11.85 м от оси. Две с лишним метровых
## полосы воды были для ходьбы открыты, и ровно в них стоял отряд со скриншота.
##
## ТЕПЕРЬ ПРАВИЛО ВЫВОДИТСЯ ИЗ ТОГО ЖЕ, ЧЕМ РИСУЕТСЯ ВОДА (water_surface_y), а
## не подбирается числом: разойтись картинке и проходимости больше нечем.
## Запас сверху — чтобы ступни стояли над урезом, а не ровно в нём
const SHORE_DRY := 0.10

## Просадка дна, НАЧИНАЯ С КОТОРОЙ грунт скрыт зеркалом воды.
## Вывод: грунт = база − просадка, зеркало = база − RIVER_DEPTH * WATER_DROP
## + 0.02 (см. water_surface_y). Грунт ПОДНИМАЕТСЯ над зеркалом меньше чем на
## SHORE_DRY, когда просадка > RIVER_DEPTH * WATER_DROP − 0.02 − SHORE_DRY.
## ЗНАК ЗАПАСА ОТРИЦАТЕЛЬНЫЙ, И ПЕРВАЯ ВЕРСИЯ ОШИБЛАСЬ ИМЕННО В НЁМ: с плюсом
## порог РАСТЁТ, то есть запрет отодвигается ГЛУБЖЕ в воду, и полоса залитого
## грунта шириной в запас остаётся проходимой (поймал qa_map B2б: 24 точки под
## зеркалом, глубже всего 0.06 м — ровно этот запас)
static func wet_depth() -> float:
	return RIVER_DEPTH * WATER_DROP - 0.02 - SHORE_DRY
## ── ВОЗВЫШЕННОСТИ: ОБЩИЙ ВЫКЛЮЧАТЕЛЬ (ТЗ 23.09.2026) ───────────────
## Заказ: временно убрать холмы и горы — карта равнина, CPU свободен
## под экономику. ВЫКЛЮЧАТЕЛЬ ОДИН НА ВСЮ ЦЕПОЧКУ, и это главное:
## высота живёт В ДВУХ ЯЗЫКАХ (Main.get_terrain_height и ArmyCore.Height),
## и погаси я гору только здесь — ядро продолжало бы считать её, и бойцы
## ушли бы под землю на том самом месте, где гора была. Поэтому
## HIGHLANDS_ENABLED читают ВСЕ четыре потребителя: hill_height,
## plateau_list (а через неё и plateau_height/plateau_params), тайлы земли и
## GameManager._sync_world_bounds (set_hill в ядро).
## РЕКА ОСТАЁТСЯ: вода и брод — не рельеф, их заказ не трогал.
## Навигация при этом НЕ выключается: маска скал выходит ПУСТОЙ сама
## собой (на равнине нет уклона выше CLIFF_SLOPE), а сетка обхода ЗДАНИЙ
## строится по-прежнему — её заказ велел сохранить
const HIGHLANDS_ENABLED := false
## Гора: гауссов холм, высота и радиус (σ = радиус / 2)
const HILL_HEIGHT := 7.0
const HILL_RADIUS := 30.0
## ── ПЛАТО (заказ 10.09.2026 по референсу тайлсета) ─────────────────────────
## Плоские террасы с обрывами и ПЛАВНЫМИ проходимыми спусками. Высота сходит
## с плоской вершины (r_flat) к подножию smoothstep-ом за ширину склона, а
## ширина зависит от направления: в секторе спуска (±PLATEAU_RAMP_CONE от
## ramp_dir) она PLATEAU_RAMP_GENTLE — уклон ниже HILL_CLIFF_SLOPE, трава;
## в остальных направлениях PLATEAU_RAMP_STEEP — обрыв, тайл стены. Ступеней
## нет нигде: и обрыв — гладкая поверхность, боец пройдёт везде (поиска пути
## в игре нет, и непроходимых склонов быть не может), но обрыв РИСУЕТСЯ
## стеной, а спуск — травой. Список плато считается один раз (plateau_list)
## и теми же числами уезжает в ядро: высота живёт в двух языках
## (ArmyCore.Height), обе копии обязаны совпадать — сторожит qa_map F4
const PLATEAU_RAMP_GENTLE := 14.0
const PLATEAU_RAMP_STEEP := 4.5
const PLATEAU_RAMP_CONE := 0.75      # полуугол сектора спуска, рад
const PLATEAU_TILE_MIN := 0.55       # от этой высоты плато квад берёт тайлы плато
## Порог «стена» для тайлов ПЛАТО: спуск (уклон ~0.23 + гармоники до 0.36)
## обязан остаться травой, обрыв (0.71) — стеной; общий HILL_CLIFF_SLOPE 0.30
## лежит между ними слишком близко к спуску (qa_map F3: худший уклон 0.36)
const PLATEAU_WALL_SLOPE := 0.45
## Плато под ничейными рудниками: плоская вершина и высота
const PLATEAU_MINE_R := 15.0
const PLATEAU_MINE_H := 3.2
## Прочие плато: [x, z, r_flat, h]; спуск — к середине карты
const PLATEAU_SPECS := [
	[70.0, -80.0, 12.0, 2.6],
	[-75.0, 80.0, 12.0, 2.6],
]
var _plateaus: Array = []
## С какой доли высоты холма клетка земли считается «вершиной» (тайлы Elevation)
const HILL_TOP_FRAC := 0.35
## Крутизна, выше которой клетка холма рисуется тайлом обрыва
const HILL_CLIFF_SLOPE := 0.30

## ── ТАЙЛСЕТ ЗЕМЛИ (res://assets/environment/terrain/Tileset) ───────────────
const TILESET_DIR := "res://assets/environment/terrain/Tileset/"
const TILE_FLAT_PATH := TILESET_DIR + "Tilemap_Flat.png"
const TILE_ELEV_PATH := TILESET_DIR + "Tilemap_Elevation.png"
const TILE_WATER_PATH := TILESET_DIR + "Water.png"
const TILE_ROCKS_DIR := TILESET_DIR + "Rocks/"
## Сетка атласов: Flat 640×256 = 10×4 тайла по 64 px, Elevation 256×512 = 4×8
const TILE_PX := 64
const FLAT_COLS := 10
const FLAT_ROWS := 4
const ELEV_COLS := 4
const ELEV_ROWS := 8
## Какие тайлы — внутренние (без кромки): трава (1,1), песок (6,1) в Flat;
## площадка вершины (1,1) и стена обрыва (1,3) в Elevation
const TILE_GRASS := Vector2i(1, 1)
const TILE_SAND := Vector2i(6, 1)
const TILE_ELEV_TOP := Vector2i(1, 1)
const TILE_ELEV_WALL := Vector2i(1, 3)
## ── ОТТЕНКИ ТРАВЫ: Tilemap_colorN (9×6 тайлов) ────────────────────────────
## Пять листов одного рисунка в пяти оттенках: левый блок — трава над водой
## (внутренний тайл (1,1)), правый — трава на обрыве: вершина (6,1), кромка
## (6,3), стена (6,4). Плато — насыщенно-зелёный лист 3, берег реки — лист 2,
## пятна травы в низине — оливковый 4 и лист 2 поверх основного Tilemap_Flat
const TILE_COLOR_PATH := TILESET_DIR + "Tilemap_color%d.png"
const COLOR_COLS := 9
const COLOR_ROWS := 6
const TILE_COLOR_LOW := Vector2i(1, 1)
const TILE_COLOR_TOP := Vector2i(6, 1)
const TILE_COLOR_WALL := Vector2i(6, 4)
## Трава с «кучерявой» кромкой над камнем (средний тайл полосы правого блока) —
## кромка берега реки (shaders/bank_wall, ТЗ 13.11.2026, вечер)
const TILE_COLOR_EDGE := Vector2i(6, 3)
const COLOR_PLATEAU := 3
const COLOR_BANK := 2
const COLOR_PATCH_A := 4
const COLOR_PATCH_B := 2
## ── ЕДИНАЯ ТРАВА (ТЗ 11.10.2026, ч. 1 п. 3) ────────────────────────────────
## true — вся равнина одним листом GRASS_BASE_SHEET (зелёная трава середины
## карты); салатовый Tilemap_Flat и пятна grass_shade не рисуются. false —
## прежняя пятнистая раскладка
const GRASS_UNIFORM := true
const GRASS_BASE_SHEET := COLOR_PATCH_B
## Сколько метров земли на один тайл воды (Water.png 64×64 тянется повтором)
const WATER_TILE_M := 2.0

## Полоса у самой границы, в которую юнит уже не заходит (упор в стену)
const MAP_EDGE_MARGIN := 1.5
## Зона общей генерации (лес, кусты, кучи ресурсов)
## ── СКАЛЫ (спринт 18): боковые склоны возвышенностей непроходимы ──────────
## Маска ядра (ArmyCore.BuildCliffMask) по крутизне выше CLIFF_SLOPE — тот же
## порог, что у стены плато (PLATEAU_WALL_SLOPE): что рисуется обрывом, то и
## не проходится. Пологие спуски (PLATEAU_RAMP_GENTLE) остаются дорогой
const CLIFFS_ENABLED := true
const CLIFF_SLOPE := 0.45
const CLIFF_CELL := 1.0
static var GEN_HALF_X: float = MAP_HALF_X_BASE - 9.0
static var GEN_HALF_Z: float = MAP_HALF_Z_BASE - 9.0
## Зона разброса куч ресурсов
static var RES_HALF_X: float = MAP_HALF_X_BASE - 13.0
static var RES_HALF_Z: float = MAP_HALF_Z_BASE - 13.0
## Куда вообще можно ткнуть мышью на земле
static var MAP_CLAMP_X: float = MAP_HALF_X_BASE - 5.0
static var MAP_CLAMP_Z: float = MAP_HALF_Z_BASE - 5.0
## Полуразмер площадки, внутри которой игрок ставит свой замок.
## Отсчитывается ОТ ЯКОРЯ ЕГО БАЗЫ — то есть от нижнего левого угла карты
const PLAYER_PLACE_HALF := 30.0

# ── ОФОРМЛЕНИЕ КРАЯ МИРА ─────────────────────────────────────────────────────
## Ширина зелёного бортика (фаски) за игровым полем
const MAP_BEVEL := 3.5
## На сколько метров фаска опускается в черноту
const MAP_BEVEL_DROP := 2.5

# ЕДИНСТВЕННОЕ озеро карты. ВРЕМЕННО ОТКЛЮЧЕНО (LAKE_ENABLED = false):
# центр карты сделан сушей. Код озера НЕ удалён — вся геометрия, обход берега
# и поиск суши остаются на месте и включаются одним флагом.
const LAKE_ENABLED := false
const LAKE_CENTER := Vector3(-22.0, 0.0, -12.0)
const LAKE_RADIUS := 11.0    # средний радиус по X
const LAKE_SQUASH := 0.72    # сжатие по Z (озеро вытянутое, не круглое)
# Доля радиуса берега, на которой стоит кольцо камней — внутри воды, у кромки
const LAKE_ROCK_RING := 0.88
# Запас вокруг берега, куда юнит уже не заходит (камни у кромки + кромка сама)
const LAKE_MARGIN := 0.6

var hud: HUD
## Мини-карта в правом нижнем углу (ТЗ 10.10.2026, scripts/Minimap.gd)
var minimap: CanvasLayer = null
var selection_manager: SelectionManager
var enemy_ai: Node             = null     # см. scripts/EnemyAI.gd
## ── ТРЕТЬЯ СТОРОНА: ОРДА ГОБЛИНОВ ──────────────────────────────────────────
## Отдельный узел, а не второй EnemyAI: у гоблинов нет ни рабочих, ни кузницы,
## ни союзников, зато есть расписание (спячка до 30:00 и волны). Общего с
## красным ИИ у них только базовые механики бойца — а они живут в Unit
var goblin_ai: Node            = null     # см. scripts/goblin/GoblinAI.gd
const _GoblinAI  := preload("res://scripts/goblin/GoblinAI.gd")
## Сценарий глобального ИИ (13.09.2026): дремлющий резерв орды за лагерем и
## контроллер гноллов (зона ответственности, охота на рабочих)
var goblin_reserve: Node = null
var cav_commander: Node = null
## Походы пней и оживление (ТЗ 31.10.2026; scripts/goblin/LairDirector.gd)
var lair_director: Node = null
## Распорядитель обороны: автопосадка на крыши, авторемонт башен (ТЗ 04.12.2026)
var tower_director: Node = null
## Значки идущих исследований/улучшений над постройками игрока (bld_work_icon)
var work_badges: Node = null
## Мозг свинобосса (ТЗ 28.10.2026; scripts/entities/bosses/PigBossCommander.gd)
var pig_boss_cmd: Node = null
## Штурм базы игрока по часам (scripts/goblin/GoblinFortressAssaultEvent.gd)
var assault_event: Node = null
## Автосохранение партии по часам (scripts/Autosave.gd, ТЗ 13.10.2026, письмо 7)
var autosave: Node = null
var gnoll_ai: Node = null
## Охрана крепости красного ИИ (15.09.2026): спящие отряды за замком, будит
## только штурм. См. scripts/ai/HomeGuard.gd и _spawn_home_defense
var enemy_guard: Node = null
const _HomeGuard := preload("res://scripts/ai/HomeGuard.gd")
const _TowerS := preload("res://scripts/Tower.gd")
const _GnollAI := preload("res://scripts/goblin/GnollAI.gd")
const _GoblinHut := preload("res://scripts/goblin/GoblinHut.gd")
const _GoblinChiefHut := preload("res://scripts/goblin/GoblinChiefHut.gd")
const _GobForgeBonus := preload("res://scripts/economy/goblin_forge/GoblinForgeBonus.gd")   # кузница гоблинов (ТЗ 28.10.2026)
const _Spawn := preload("res://scripts/spawn_config.gd")
const _TrollLair := preload("res://scripts/goblin/TrollLair.gd")
const _GobCfg    := preload("res://scripts/goblin/goblin_config.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
## Сохранение и загрузка партии (см. start_game — применение слепка)
const _SaveLoad := preload("res://scripts/SaveLoadManager.gd")
const _Opt       := preload("res://scripts/perf_config.gd")
const _UnitCfgPW := preload("res://scripts/unit_stats_config.gd")
const _SSParserPW := preload("res://scripts/SpriteSheetParser.gd")
const _BlackBoxM := preload("res://scripts/BlackBox.gd")
const _GSM := preload("res://scripts/game_settings.gd")
## ── DEV SANDBOX (ТЗ 02.11.2026) ──────────────────────────────────────────────
## Чистая тестовая карта: без ресурсов, баз, рабочих, орды, ИИ, тумана и
## условий победы. Включает чекбокс настроек (только настоящая партия — Main
## текущая сцена) или `-- sandbox=1` в командной строке
var sandbox: bool = false
var dev_sandbox: Node = null
var _victory_timer     := 0.0
var _phase: int        = Phase.MAIN_MENU
var _ghost: MeshInstance3D    = null
var _camera: RTSCamera        = null

# ── БЕЗОПАСНЫЕ ЗОНЫ БАЗ ──────────────────────────────────────────────────────
# Пятачок вокруг каждой базы, куда генератор НЕ сажает ни деревьев, ни руды.
# Раньше замок вставал прямо в кучу камней: кластеры разбрасывались по карте,
# ничего не зная про базы. Теперь зоны резервируются ДО генерации, и все
# спавнеры их обходят.
const BASE_CLEAR_RADIUS := 11.0
## Радиус расчищенной площадки под деревню гоблинов. Больше базового: внутри
## десять хижин сеткой (см. goblin_config.hut_offsets), а вокруг них кольцо
## стартовых отрядов
const GOBLIN_VILLAGE_CLEAR := 34.0
# ── СТАРТОВЫЕ УГЛЫ: ИГРОК И ИИ НА ОДНОМ БЕРЕГУ (ТЗ 14.09.2026, п. 3) ─────────
# Игрок — ВЕРХНИЙ ЛЕВЫЙ угол экрана (−X, −Z), ИИ — НИЖНИЙ ЛЕВЫЙ (−X, +Z).
# Прежде ИИ стоял по диагонали, в нижнем правом углу, — то есть на берегу
# орды, в сотне метров от её деревни и в 42 м от своего пня: гоблины из
# ближайших зон вырезали его первым. Теперь оба человеческих замка на ЛЕВОМ
# берегу, река и деревня орды — по ту сторону брода; между замками, напротив
# брода, — «красный пень» (goblin_config.LAIR_AI_SPOT).
# Якоря отсчитываются ОТ УГЛОВ ПОЛЯ, а не литералами: изменится форма карты —
# базы сами останутся в своих углах. Отступ подобран так, чтобы расчищенная
# зона базы (BASE_CLEAR_RADIUS = 11) и кольцо своих ресурсов (15 м) целиком
# помещались внутрь поля и не упирались в бортик.
const BASE_CORNER_INSET := 24.0
## ── СТАРТ ИГРОКА СДВИНУТ ОТ УГЛА (заказ владельца 10.09.2026) ──────────────
## Игрок начинал ВПЛОТНУЮ к верхнему левому углу поля: камера упиралась в
## границы карты (зажим CAM_BOUND), и половина стартового круга обзора уходила
## в черноту за краем. Прибавка идёт к отступу ОБЕИХ осей — «правее и ниже» в
## экранных терминах и есть +X и +Z в мировых
const PLAYER_START_SHIFT := 20.0
static var PLAYER_BASE_ANCHOR: Vector3 = Vector3(
	-MAP_HALF_X_BASE + BASE_CORNER_INSET + PLAYER_START_SHIFT, 0.0,
	-MAP_HALF_Z_BASE + BASE_CORNER_INSET + PLAYER_START_SHIFT)
## ИИ — тот же сдвиг от угла, что у игрока: база ИИ стоит зеркально игроку
## по Z (равные стартовые условия)
static var ENEMY_BASE_ANCHOR: Vector3 = Vector3(
	-MAP_HALF_X_BASE + BASE_CORNER_INSET + PLAYER_START_SHIFT, 0.0,
	 MAP_HALF_Z_BASE - BASE_CORNER_INSET - PLAYER_START_SHIFT)
# Кольцо, на котором у базы стоят своя жила золота и своя каменоломня
const BASE_RESOURCE_DIST := 15.0

# Занятые круги: [{"c": Vector3, "r": float}, ...]
var _reserved: Array = []

var _castle_placed: bool       = false
## Крепость ИИ уже стояла на карте (спринт 17): победа засчитывается только
## над разбитым ИИ, у которого она БЫЛА. Пока он отстраивается, вырезанные
## гоблинами рабочие или сожжённый барак — не победа
var _ai_castle_placed: bool    = false
## Страховка: ИИ так и не заложил крепость, а живых у него нет уже столько
## секунд подряд — партия не должна висеть вечно
const AI_WIPED_GRACE_SEC := 300.0
var _ai_wiped_since: float = -1.0
var _match_clock: float = 0.0
var _placing_build_fn: Callable
var _placing_refund: Dictionary = {}
var _duck_node: Node3D         = null
# Контейнер всего контента карты; transform ВСЕГДА identity — не трогать
var _world: Node3D             = null

# ═════════════════════════════════════════════════════════════════════════════
# ЗЕРНО МИРА
# ═════════════════════════════════════════════════════════════════════════════
# КАРТА ВОСПРОИЗВОДИМА, И ЭТО НУЖНО НЕ РАДИ КРАСОТЫ. Сохранение партии не
# хранит ни одного дерева, ни одного камня и ни единой точки рельефа — оно
# хранит ЗЕРНО, и мир пересевается из него (см. SaveLoadManager). Тысячи
# деревьев в файле весили бы больше всей остальной партии, а читались бы
# дольше, чем генерируются заново.
#
# Побочная и не менее важная выгода: замер, сделанный на «той самой карте»,
# теперь можно повторить — достаточно записать зерно.
var world_seed: int = 0

## ЧАСЫ ПАРТИИ. Приращение — из игровых часов Unit.game_ms() (накопленная
## физическая дельта, аудит 22.10.2026), а не из delta отрисовки: на паузе
## войско не воюет, при просадке FPS мир замедляется, и расписание орды
## (перемирие, волны, штурм) обязано идти вместе со сроками бойцов, без
## расхождения. Загрузка ставит эти часы в сохранённое значение — иначе
## партия, поднятая с сороковой минуты, начинала бы отсчёт заново и усыпляла
## бы уже проснувшуюся орду
var _game_clock: float = 0.0
## Шаг игровых часов для часов партии (scripts/GameClockStep.gd)
var _clk = preload("res://scripts/GameClockStep.gd").new()

## Сколько секунд идёт партия
func game_clock() -> float:
	return _game_clock

## Поставить часы партии (загрузка сохранения)
func set_game_clock(t: float) -> void:
	_game_clock = maxf(t, 0.0)

## Довести часы партии до игровых часов бойцов (GameClockStep: сумма шагов
## равна пройденным Unit.game_ms(), дрейфа нет; разрыв больше 0.5 с — Main
## морозили (стенд), он отбрасывается, как прежде). Отдаёт приращение в секундах
func _advance_clocks() -> float:
	var gdt: float = _clk.step()
	_game_clock += gdt
	return gdt

func _ready() -> void:
	_gz_cache.clear()
	GameManager.goblin_war_declared = false
	# ЗЕРНО БЕРЁТСЯ ИЗ СЛЕПКА, ЕСЛИ ПАРТИЮ ГРУЗЯТ. Читать его надо ЗДЕСЬ и
	# больше нигде: лес, кусты и вода сажаются ниже по этой же функции, то есть
	# ДО start_game(), и зерно, поставленное позже, дало бы чужой рельеф под
	# сохранёнными постройками
	var pending: Dictionary = GameManager.pending_load
	var meta: Dictionary = pending.get("meta", {}) if not pending.is_empty() else {}
	# Зерно, заданное ДО входа в дерево (стенд: main.world_seed = N), слепок без
	# загрузки не затирает: прежде `meta.get(…, 0)` обнулял его, и все стенды с
	# «4242» шли на случайной карте (найдено 05.12.2026, qa_slots4 B3)
	if not pending.is_empty() or world_seed == 0:
		world_seed = int(meta.get("world_seed", 0))
	# Состав лобби — ДО масштаба и посадки мира: от него число сторон в ядре и
	# якоря баз слотов 3–4 под резерв леса (ТЗ 05.12.2026). Без ручки — классика
	GameManager.configure_lobby_sides(meta)
	# Масштаб карты — до посадки мира: из слепка (карта та же, что в сейве),
	# иначе по ручке coop_map_scale (1.0 — прежняя карта); неклассический
	# состав лобби (кооп, команды, слоты 3–4) — по ручке lobby_map_scale
	var _k_map: float = _Opt.coop_map_scale
	var _lbm = preload("res://scripts/lobby/LobbySetup.gd")
	if _Opt.lobby_slots and float(_lbm.map_scale) > 0.0:
		# размер карты, выбранный на странице «Мультиплеер»
		_k_map = float(_lbm.map_scale)
	elif _Opt.lobby_slots and not _lbm.is_classic():
		_k_map = maxf(_k_map, _Opt.lobby_map_scale)
	# ── СВОЯ КАРТА (ТЗ 08.12.2026, ручка map_editor) ─────────────────────────
	# Из слепка (сейв, сетевое приветствие) — meta.custom_map; новая партия —
	# выбранная в меню/лобби/редакторе. Пусто — генератор, как было
	var _cm: Dictionary = {}
	if _Opt.map_editor:
		if pending.is_empty():
			_cm = _CMap.selected
			# Стендам и зондам: `-- map=<имя>` — партия на своей карте из файла
			if _cm.is_empty():
				for a0 in OS.get_cmdline_user_args():
					if String(a0).begins_with("map="):
						_cm = _CMap.load_file(String(a0).substr(4))
		elif meta.get("custom_map") is Dictionary:
			_cm = meta.get("custom_map")
	# ── КАРТА-СНИМОК ГЕНЕРАТОРА (ТЗ 22.12.2026, map_gen_seed) ─────────────────
	# Main хранит и клетки (редактор, превью, основа Main 2), и зерно: партия на
	# ней строится прежним генератором — та же карта бит в бит, с прежними
	# рекой, рудниками и поведением ИИ. Правка в редакторе зерно снимает
	var _gen_seed: int = int(_cm.get("gen_seed", 0)) if _Opt.map_gen_seed and pending.is_empty() else 0
	if _gen_seed != 0:
		world_seed = _gen_seed
		_k_map = float(_cm.get("gen_scale", 1.0))
		print("[КАРТА] «%s»: генератор, зерно %d, масштаб %.2f" % [String(_cm.get("name", "")), _gen_seed, _k_map])
		_cm = {}
	if _CMap.activate(_cm):
		set_map_half(float(_CMap.data["half_x"]), float(_CMap.data["half_z"]))
		_cmap_anchors()
		print("[КАРТА] своя: «%s» %d×%d м, объектов %d" % [String(_CMap.data.get("name", "")),
			int(MAP_HALF_X * 2.0), int(MAP_HALF_Z * 2.0), (_CMap.data["objects"] as Array).size()])
	else:
		set_map_scale(float(meta.get("map_scale", 1.0)) if not pending.is_empty() else _k_map)
	# Стендам и A/B зондов: `-- seed=N` — та же карта в обеих фазах
	if world_seed == 0:
		for a in OS.get_cmdline_user_args():
			if String(a).begins_with("seed="):
				world_seed = int(String(a).substr(5))
	if world_seed == 0:
		# Новая партия: зерно случайное, но ЗАПОМНЕННОЕ — сохранение положит
		# в файл именно его
		world_seed = int(Time.get_unix_time_from_system() * 1000.0) & 0x7FFFFFFF
	seed(world_seed)
	GameManager.main = self
	_apply_custom_cursor()
	# АРХИТЕКТУРНОЕ ПРАВИЛО RTS: весь контент карты живёт под узлом World
	# с НУЛЕВОЙ и НИКОГДА не меняющейся трансформацией. Вращается только
	# CameraPivot (см. _setup_camera) — мир неподвижен.
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)
	# РЕЕСТР РАСТИТЕЛЬНОСТИ ОБНУЛЯЕТСЯ ИМЕННО ЗДЕСЬ, а не в start_game(): лес и
	# кусты сажаются из _setup_terrain/_setup_environment, то есть ДО
	# start_game() (тот же порядок, из-за которого регистрация стволов сделана
	# отложенной — см. ResourceNode._register_trunk). Чистка после посадки
	# оставила бы бакеты прошлой карты висеть в мире вторым комплектом.
	# Сами MultiMeshInstance3D уходят вместе со старым World; здесь снимается
	# только учёт занятых мест, который живёт в автозагрузке
	GameManager.veg.clear_bookkeeping()
	# Слои армии (бойцы, кольца/тени, полоски здоровья) тоже живут в
	# автозагрузке, а их узлы ушли со старым World: без этого «Играть заново»
	# давало невидимых рабочих (ТЗ 11.10.2026, стенд qa_restart)
	GameManager.far_units.reattach_world(_world)
	GameManager.sel_decals.reattach_world(_world)
	GameManager.hp_bars.reattach_world(_world)
	# И ядро армии: строки прошлой партии освобождаются в _exit_tree каждого
	# бойца, но старую сцену выгружают ДО построения новой, поэтому здесь
	# реестр уже пуст — сброс лишь гарантирует это на случай аварийного выхода
	GameManager.army.clear()
	# Лес-стена прошлой карты (ТЗ 24.09.2026): список кругов живёт в ядре
	GameManager.army.forest_clear()
	# И реестр тел павших: его бакеты тоже уходят вместе со старым World, а
	# учёт живёт в автозагрузке и без сброса пережил бы сцену со ссылками на
	# освобождённые узлы
	GameManager.corpses.clear()
	# Реестры выработки прошлой карты (сейв читает их при снятии слепка)
	ResourceNode.touched.clear()
	ResourceNode.gone = PackedFloat32Array()
	# Пределы карты снимаются ОДИН РАЗ и дальше живут числами в GameManager:
	# зажим границ стоит на самом горячем пути (шаг каждого бойца)
	GameManager.refresh_map_bounds()
	_Loading.stage("Генерация рельефа…", 0.38)
	_setup_environment()
	_setup_terrain()
	_Loading.stage("Туман войны…", 0.66)
	_setup_fog()
	_camera = _setup_camera()
	_Loading.stage("Подготовка интерфейса…", 0.70)
	hud = HUD.new()
	add_child(hud)
	selection_manager = SelectionManager.new()
	add_child(selection_manager)
	selection_manager.setup(_camera, hud.get_drag_rect())
	minimap = load("res://scripts/Minimap.gd").new()
	minimap.name = "Minimap"
	add_child(minimap)
	# Копилка опыта армии и её кнопка видны с первой секунды партии, а не с
	# первого убийства (менеджер реликвий иначе создаётся лениво)
	GameManager.relic_mgr()
	_Loading.stage("Пробуждение противника…", 0.74)
	enemy_ai = _EnemyAI.new()
	enemy_ai.name = "EnemyAI"
	add_child(enemy_ai)
	goblin_ai = _GoblinAI.new()
	goblin_ai.name = "GoblinAI"
	add_child(goblin_ai)
	gnoll_ai = _GnollAI.new()
	gnoll_ai.name = "GnollAI"
	add_child(gnoll_ai)
	gnoll_ai.setup(self)
	# Командир конницы орды (ТЗ 29.09.2026, третье письмо, п. 6)
	cav_commander = load("res://scripts/goblin/CavalryCommander.gd").new()
	cav_commander.name = "CavalryCommander"
	add_child(cav_commander)
	tower_director = load("res://scripts/defense/TowerDirector.gd").new()
	tower_director.name = "TowerDirector"
	add_child(tower_director)
	work_badges = load("res://scripts/fx/WorkBadges.gd").new()
	work_badges.name = "WorkBadges"
	add_child(work_badges)
	# Походы пней к броду и оживление снесённых (ТЗ 31.10.2026)
	lair_director = load("res://scripts/goblin/LairDirector.gd").new()
	lair_director.name = "LairDirector"
	lair_director.main = self
	add_child(lair_director)
	# Мозг свинобосса-полководца (ТЗ 28.10.2026)
	pig_boss_cmd = load("res://scripts/entities/bosses/PigBossCommander.gd").new()
	pig_boss_cmd.name = "PigBossCommander"
	add_child(pig_boss_cmd)
	# Штурм базы игрока от главной хаты орды по часам партии (ТЗ 13.10.2026)
	assault_event = load("res://scripts/goblin/GoblinFortressAssaultEvent.gd").new()
	assault_event.name = "GoblinFortressAssaultEvent"
	add_child(assault_event)
	assault_event.setup(self)
	# Автосохранение (ТЗ 13.10.2026, письмо 7): узел ALWAYS, отсчёт стоит на
	# паузе и вне живой партии (см. Autosave.gd)
	autosave = load("res://scripts/Autosave.gd").new()
	autosave.name = "Autosave"
	add_child(autosave)
	autosave.setup(self)
	_setup_pause_modes()
	start_game()
	_Loading.finish()

## Якоря баз — из точек старта своей карты; слот без точки остаётся в углу
## (формула генератора), но выносится на сухое
func _cmap_anchors() -> void:
	var anchors: Array = [PLAYER_BASE_ANCHOR, ENEMY_BASE_ANCHOR, SIDE3_BASE_ANCHOR, SIDE4_BASE_ANCHOR]
	for slot in range(4):
		var a: Vector3 = _CMap.start_of(_CMap.data, slot)
		if not a.is_finite():
			a = anchors[slot]
		a.x = clampf(a.x, -MAP_HALF_X + 12.0, MAP_HALF_X - 12.0)
		a.z = clampf(a.z, -MAP_HALF_Z + 12.0, MAP_HALF_Z - 12.0)
		var q: Vector2 = _CMap.nearest_dry(a.x, a.z)
		if q.is_finite():
			a = Vector3(q.x, 0.0, q.y)
		anchors[slot] = Vector3(a.x, 0.0, a.z)
	PLAYER_BASE_ANCHOR = anchors[0]
	ENEMY_BASE_ANCHOR = anchors[1]
	SIDE3_BASE_ANCHOR = anchors[2]
	SIDE4_BASE_ANCHOR = anchors[3]

## Идёт ли живая партия (не расстановка крепости, не победа и не поражение).
## Спрашивает автосохранение
func is_playing() -> bool:
	return _phase == Phase.PLAYING or _phase == Phase.PLACING_BUILDING 		or _phase == Phase.VICTORY

## ── ПОБЕДА НЕ ОСТАНАВЛИВАЕТ ПАРТИЮ (ТЗ 29.10.2026, п. 1) ─────────────────────
## Прежде победа ставила непрозрачный тёмно-зелёный экран поверх мира и
## блокировала ввод. Теперь мир живёт: игрок добивает гоблинов, строит,
## командует. Фаза VICTORY — «живая партия после победы» (is_playing,
## постройка, проверка поражения работают), баннер — HUD.show_victory.
## Флаг держит победу и тогда, когда расстановка постройки временно
## переводит фазу в PLACING_BUILDING
var _victory_won: bool = false

## Фаза, в которую партия возвращается после расстановки постройки
func _play_phase() -> int:
	return Phase.VICTORY if _victory_won else Phase.PLAYING

# ═════════════════════════════════════════════════════════════════════════════
# ТАКТИЧЕСКАЯ ПАУЗА: СТОИТ МИР, А НЕ ИГРА
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО БЫЛО. get_tree().paused = true останавливал ВСЁ, кроме HUD: панель
# рисовалась, но выделить отряд, отдать приказ, довести призрак постройки или
# подвинуть камеру было нельзя. То есть пауза годилась только на «отойти от
# компьютера», а не на то, ради чего тактическая пауза существует, — спокойно
# осмотреться и раздать приказы.
#
# ЧТО СТАЛО. Пауза перестала быть свойством ВСЕЙ сцены и стала свойством МИРА.
#
# ── ПОЧЕМУ ИМЕННО ТАК, А НЕ «ВСЕМУ UI ПОСТАВИТЬ ALWAYS» ─────────────────────
# process_mode НАСЛЕДУЕТСЯ ВНИЗ. Поставить ALWAYS на Main (а он нужен: в нём
# живут призрак постройки и наведение курсора) — значит поставить его и всем
# потомкам, включая _world со всей армией: игра не встала бы вовсе. Поэтому
# ветки перечислены явно и по отдельности:
#   • Main, камера, SelectionManager, HUD — ВСЕГДА: это интерфейс и ввод;
#   • _world (юниты, здания, ресурсы), enemy_ai, туман — ПАУЗУЕМЫЕ: это мир.
# GameManager в списке нет намеренно: он автозагрузка, лежит вне Main и на
# паузе останавливается сам — вместе с ним встают тик армии и вся отрисовка.
#
# ПРИКАЗЫ, ОТДАННЫЕ НА ПАУЗЕ, НЕ ТЕРЯЮТСЯ И НЕ ВЫПОЛНЯЮТСЯ РАНЬШЕ ВРЕМЕНИ:
# command_move и прочие только пишут поля бойцу, а шаг делает его тик — который
# стоит. На снятии паузы отряд трогается с уже готовым приказом.
func _setup_pause_modes() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _camera != null and is_instance_valid(_camera):
		_camera.process_mode = Node.PROCESS_MODE_ALWAYS
	if selection_manager != null and is_instance_valid(selection_manager):
		selection_manager.process_mode = Node.PROCESS_MODE_ALWAYS
	# hud уже ALWAYS у себя в _ready — повторять не нужно, но и не вредно
	if _world != null and is_instance_valid(_world):
		_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	if enemy_ai != null and is_instance_valid(enemy_ai):
		enemy_ai.process_mode = Node.PROCESS_MODE_PAUSABLE
	if goblin_ai != null and is_instance_valid(goblin_ai):
		goblin_ai.process_mode = Node.PROCESS_MODE_PAUSABLE
	# Остальные «мозги» мира — тоже паузуемые (ТЗ 20.10.2026, блок 7): они
	# дети Main и наследовали его ALWAYS — командир конницы, гноллы и движок
	# волн штурма тикали на паузе (таймеры выхода волн, горны)
	for n in [gnoll_ai, cav_commander, pig_boss_cmd, assault_event, telemetry]:
		if n != null and is_instance_valid(n):
			(n as Node).process_mode = Node.PROCESS_MODE_PAUSABLE
	if GameManager.fog != null and is_instance_valid(GameManager.fog):
		(GameManager.fog as Node).process_mode = Node.PROCESS_MODE_PAUSABLE

var telemetry: Node = null

func start_game() -> void:
	_BlackBoxM.mark("start_game (%s)" % ("загрузка слепка" if not GameManager.pending_load.is_empty() else "новая партия"))
	# Лобби (ручка lobby_slots): состав прочитан в _ready (configure_lobby_sides,
	# до посадки мира); здесь — лог старта. Союзы команд применяются ниже
	# (apply_lobby_alliances, ручка lobby_alliances), стороны слотов 3–4
	# расставляются в _spawn_slot_sides
	if _Opt.lobby_slots:
		var _lb = preload("res://scripts/lobby/LobbySetup.gd")
		print("[ЛОББИ] ", _lb.describe(), " · игрок↔красный союзники: ",
			_lb.allied(Constants.FACTION_PLAYER, Constants.FACTION_ENEMY))
	# Союзы сторон — сбрасываются и ставятся заново каждой партией (без ручек — сброс)
	GameManager.apply_lobby_alliances()
	# Реестр стволов переживает узлы (он не в дереве сцены), поэтому при новом
	# бое его надо обнулить руками — иначе на карте останутся невидимые
	# препятствия от прошлого леса
	GameManager.clear_trunks()
	# Пул стрел тоже переживает сцену (GameManager — автозагрузка), а лежащие в
	# нём узлы принадлежали прошлой карте
	GameManager.clear_arrow_pool()
	# Реестр куч живёт в Main, но переживает предыдущий бой ровно так же, как
	# реестр стволов: узлы прошлой карты уже мертвы, а их номера остались бы
	# годными, и рабочий искал бы соседний кусок в куче, которой нет
	res_clusters.clear()
	_cluster_seq = 0
	_setup_reserved_zones()
	ResourceManager.reset_resources()
	# Исследования прошлой партии (автозагрузка их переживает): без сброса
	# заказ прошлой партии висел «В очереди (-1)» (ТЗ 11.10.2026)
	GameManager.reset_research()
	# Новая партия — новый полководец орды (признак «пал» — из прошлой)
	GameManager.pig_boss_fallen = false
	GameManager.pig_boss_fallen_at = -1.0
	GameManager.build_unlock = {}
	GameManager.reset_squads()
	GameManager.fort_seals = {}
	var _fsv: Variant = (GameManager.pending_load.get("meta", {}) as Dictionary).get("fort_seals") if not GameManager.pending_load.is_empty() else null
	if _fsv is Dictionary:
		GameManager.fort_seals = (_fsv as Dictionary).duplicate()
	_victory_timer       = 0.0
	_castle_placed       = false
	# ЛИМИТ НАСЕЛЕНИЯ — ПРАВИЛО ПАРТИИ (см. GameManager.pop_limit_enabled):
	# включается, когда Main и есть текущая сцена, то есть в настоящей игре.
	# Стенды поднимают Main под своим узлом и нанимают как никто не нанимает
	GameManager.pop_limit_enabled = _UCfg.POP_LIMIT_ENABLED \
		and get_tree().current_scene == self
	sandbox = GameManager.pending_load.is_empty() and (OS.get_cmdline_user_args().has("sandbox=1")
		or Engine.has_meta("sandbox_force")
		or (_GSM.sandbox() and get_tree().current_scene == self))
	if sandbox:
		GameManager.pop_limit_enabled = false
	_Loading.stage("Закладка баз и ресурсов…", 0.80)
	if _CMap.on:
		# Своя карта: кучи руды — с карты, база красного — в его точке старта
		_CWorld.spawn_resources(self)
		if not sandbox and red_in_match():
			_spawn_enemy_base()
	elif not sandbox:
		_spawn_resource_nodes()
		# Своя жила и своя каменоломня рядом с каждой базой — на расчищенной
		# площадке, вне коллизии замка и не пересекаясь друг с другом
		_add_base_resource_clusters(PLAYER_BASE_ANCHOR)
		_add_base_resource_clusters(ENEMY_BASE_ANCHOR)
		# Красный — только если в составе лобби есть Компьютер на его месте
		# (без лобби — всегда, как было)
		if red_in_match():
			_spawn_enemy_base()
	# ── СТАРТ ВПЛОТНУЮ К ЗЕМЛЕ, В СВОЁМ УГЛУ ────────────────────────────────
	# Матч открывается на ПРЕДЕЛЕ ПРИБЛИЖЕНИЯ (min_height), в углу игрока.
	# Это разворот прежнего решения: раньше здесь стоял max_height («общий план
	# стартовой зоны») ровно потому, что при полном приближении игрок не видел
	# карты вокруг. Теперь ту же задачу решает туман войны — дальше пятачка
	# всё равно ничего не видно, а стартовая площадка под замок раскрыта
	# заранее (см. _setup_fog), поэтому выбирать место есть где и вслепую
	# игрок не остаётся. Дальше зум крутится колесом
	if _camera != null:
		_camera.jump_to(own_view_anchor(), _camera.min_height)
	_reveal_start_area()
	_prewarm_art()
	# Накопители телеметрии, навигации и потерь — с нуля: автозагрузка
	# переживает партию, и первая строка новой партии несла числа прошлой
	# (аудит 19.09.2026: срез с A* прошлой партии, ответный удар с первого такта)
	GameManager.tm_reset()
	# Зонды партии (ТЗ 19.09.2026): лог метрик раз в 10 с и срезы на просадке
	if _Opt.telemetry and telemetry == null:
		telemetry = load("res://scripts/TelemetryLogger.gd").new()
		telemetry.main = self
		# Файл пишет только настоящая партия (Main — текущая сцена): стенды
		# поднимают Main под своим узлом и засоряли бы user:// логами
		telemetry.write_file = get_tree().current_scene == self
		add_child(telemetry)
		telemetry.process_mode = Node.PROCESS_MODE_PAUSABLE
	_phase = Phase.PLAYING
	# Пыль, огонь и брызги (ТЗ 03.11.2026): общий слой эффектов под миром
	GameManager.ground_fx()
	# Индикаторы «!»/«?» над отрядами (ТЗ 05.11.2026, второе письмо, п. 4)
	GameManager.state_markers()
	# Лес заводится на весь бой; основная тема будет подмешиваться раз в 10 минут
	AudioManager.start_game_audio()
	hud.show_hud()
	# ── ПАРТИЯ НАЧИНАЕТСЯ С ПЯТИ РАБОЧИХ, БЕЗ КРЕПОСТИ (заказ 10.09.2026) ──
	# Прежде тут открывался фантом стартового замока, зажатый в угол игрока
	# (enter_castle_placement + clamp_to_player_start). Теперь на карту выходит
	# бригада, а крепость игрок закладывает КНОПКОЙ РАБОЧЕГО в любом месте, где
	# нет тумана (см. can_build_at). Механизм постановки замка фантомом оставлен
	# и работает для второй и следующих крепостей
	_Loading.stage("Размещение отрядов…", 0.88)
	if _CMap.on and _Opt.map_flood:
		# Поймы и шлюзы своей карты работают и в песочнице
		_CWorld.start_flood(self)
	if _CMap.on and _Opt.map_field_core:
		# Дороги орды по карте считаются под экраном загрузки, а не в партии
		_CWorld.key_point(self)
	if sandbox:
		dev_sandbox = load("res://scripts/sandbox/DevSandbox.gd").new()
		dev_sandbox.name = "DevSandbox"
		add_child(dev_sandbox)
		dev_sandbox.setup(self)
		return
	_spawn_starting_workers(PLAYER_BASE_ANCHOR)
	if enemy_ai != null and red_in_match() and not GameManager.net_puppet:
		enemy_ai.setup(self)
	_spawn_slot_sides()
	# Пинги и передача ресурсов союзнику (G, Shift/Ctrl+G) — и без сети
	if _Opt.net_play or (_Opt.lobby_slots and _Opt.lobby_alliances and Constants.alliances_on):
		# Отложенно: при старте прямо в сцену партии (хост `net=host` из
		# командной строки) корень ещё раскладывает детей, и add_child падал
		call_deferred("_ensure_net_session")
	_Loading.stage("Лагерь орды и логова…", 0.93)
	if _CMap.on:
		# Лагерь орды, логова, рудники, постройки, отряды и шлюзы — с карты
		_CWorld.spawn_objects(self)
	else:
		_spawn_goblin_village()
		_spawn_troll_lair()
		_spawn_gold_mines()
		_spawn_goblin_mine()
		_reveal_gold_mines()
		_spawn_lair_piles()
	# Листы, которые иначе читались бы с диска посреди боя (ТЗ 19.11.2026):
	# новые рода обеих людских сторон, ядро катапульты, кадры туши тролля.
	# В headless картинки нет — стендам прогрев не нужен
	# Полоска здоровья постройки: первый удар по зданию собирал её текстуры и
	# шейдер в кадре боя — 4 мс логики (зонд qa_tz1217/Hut; ручка ruin_prewarm)
	if _Opt.ruin_prewarm:
		load("res://scripts/UIAssets.gd").styled_bar_material(false, 4)
	if _Opt.art_prewarm and DisplayServer.get_name() != "headless":
		_Loading.stage("Подготовка войск…", 0.95)
		var _pw0: int = Time.get_ticks_usec()  # замер загрузки по стене (лог), не срок
		load("res://scripts/units/NewUnitArt.gd").prewarm([
			GameManager.color_of(Constants.FACTION_PLAYER), GameManager.color_of(Constants.FACTION_ENEMY)])
		load("res://scripts/units/CatapultStone.gd").prewarm()
		# Ленты копейщика: первый копейщик партии читал 12 листов с диска —
		# кадр 64 мс и +33.6 МБ текстур (сторож .exe 27.11.2026, t=295)
		for _pf in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
			var _lf: String = GameManager.unit_sprite_folder(_pf, "spearman")
			for _ln in ["Idle", "Run", "Down_Attack", "Up_Attack", "Right_Attack", "UpRight_Attack", "DownRight_Attack",
					"Down_Defence", "Up_Defence", "Right_Defence", "UpRight_Defence", "DownRight_Defence"]:
				_SSParserPW._load_texture(_lf + "/Lancer_" + _ln + ".png")
		# Картинки панели отряда/построек (партия .exe 27.11.2026, ui_tex_keep)
		load("res://scripts/HUD.gd").prewarm_panel_art()
		var _trs = load("res://scripts/goblin/Troll.gd")
		_trs.corpse_cut(false)
		_trs.corpse_cut(true)
		if _Opt.troll_club_scatter and _Opt.troll_club_parts:
			_trs.corpse_cut(false, true)
			_trs.corpse_cut(true, true)
			_trs.club_cut(0)
			_trs.club_cut(1)
		# Рывки 22.11.2026 (сторож .exe): 32 рисунка баллисты попиксельно —
		# 104-112 мс в миг первого выстрела (bld_ballista); перекрашенные
		# ленты Свинобосса — 90-97 мс в миг первой покупки (go_production)
		load("res://scripts/Ballista.gd").prewarm()
		load("res://scripts/entities/bosses/PigBoss.gd")._armored_frames()
		# Пулы значков над отрядами: 40 узлов с подписями заводились в миг
		# первого повышения ранга — 48 мс одним кадром (die_credit по сторожу)
		GameManager.float_markers()
		GameManager.state_markers()
		# Знамёна всех ступеней обеих людских сторон и вымпелы орды рисуются
		# попиксельно при первом появлении ступени — тоже под экраном загрузки
		var _ba = load("res://scripts/BannerArt.gd")
		for _lv in range(1, _UnitCfgPW.LEGEND_TIER + 1):
			_ba.texture_for(_lv, 0)
			_ba.texture_for(_lv, _ba.side_of(Constants.FACTION_ENEMY))
			_ba.goblin_tongue_texture(_lv)
		print("[прогрев листов] %d мс" % ((Time.get_ticks_usec() - _pw0) / 1000))
	# ── ЗАГРУЗКА ПАРТИИ: ПОСЛЕДНИМ ДЕЛОМ ────────────────────────────────────
	# Слепок применяется, когда карта уже готова и стартовая расстановка уже
	# сделана: apply() сносит живое (замки, рабочих, орду) и ставит сохранённое.
	# Раньше — нельзя: генератор карты ещё не отработал. Позже — некуда.
	if not GameManager.pending_load.is_empty():
		var state: Dictionary = GameManager.pending_load
		# ОЧИЩАЕМ ДО ПРИМЕНЕНИЯ, а не после: apply() трогает дерево сцены, и
		# оставленный слепок при любой ошибке внутри привёл бы к повторной
		# загрузке на следующем рестарте
		GameManager.pending_load = {}
		_Loading.stage("Восстановление сохранения…", 0.97)
		_SaveLoad.apply(self, state)
		# Охрана крепости ИИ приехала в слепке с признаком home_guard —
		# усыновить заново (см. HomeGuard.adopt_loaded)
		if _AICfg.HOME_DEFENSE_ENABLED:
			enemy_guard = _HomeGuard.new()
			enemy_guard.name = "EnemyHomeGuard"
			add_child(enemy_guard)
			enemy_guard.adopt_loaded(self)

## ТОЧКА СБОРА ИИ «В ПОЛЕ» — середина карты.
## Спрашивается из EnemyAI: тот не знает ни про озеро, ни про класс Main
func ai_rally_point() -> Vector3:
	if _CMap.on:
		return ford_point()
	if LAKE_ENABLED:
		var away := Vector3(1.0, 0.0, 1.0).normalized()
		var p := LAKE_CENTER + away * (LAKE_RADIUS + 6.0)
		return Vector3(p.x, 0.0, p.z)
	# Река с бродом — центр это сам брод (13.09.2026)
	if river_live():
		return ford_point()
	# Озера нет — центр карты это ровно середина между базами
	var mid := (PLAYER_BASE_ANCHOR + ENEMY_BASE_ANCHOR) * 0.5
	return Vector3(mid.x, 0.0, mid.z)

# ─────────────────────────────────────────────────────────────────────────────
# ГРАНИЦЫ МИРА
# Маски столкновений в проекте намеренно нулевые (см. README: включённые маски
# давали дрожание на грунте), поэтому физическая стена сама по себе никого не
# остановит. Настоящий упор — вот этот зажим: через него проходит КАЖДОЕ
# перемещение юнита (шаг, расталкивание, толчок чужой шеренги) и каждый приказ.
# Стены-коллайдеры ставятся отдельно (_build_world_edge) и работают как
# ограничитель для лучей выбора, чтобы клик мимо карты не давал точку в пустоте.
# ─────────────────────────────────────────────────────────────────────────────

## Точка, зажатая в границы мира. Пределы РАЗНЫЕ по осям: карта прямоугольная
func clamp_to_map(x: float, z: float) -> Vector2:
	var lx: float = MAP_HALF_X - MAP_EDGE_MARGIN
	var lz: float = MAP_HALF_Z - MAP_EDGE_MARGIN
	return Vector2(clampf(x, -lx, lx), clampf(z, -lz, lz))

## Точка вне игрового поля?
func is_outside_map(x: float, z: float) -> bool:
	return absf(x) > MAP_HALF_X - MAP_EDGE_MARGIN \
		or absf(z) > MAP_HALF_Z - MAP_EDGE_MARGIN

## СТАРТОВАЯ ПЛОЩАДКА ИГРОКА — НИЖНИЙ ЛЕВЫЙ УГОЛ КАРТЫ.
## Замок ставится кликом, но только внутри квадрата вокруг якоря своей базы:
## иначе игрок мог основать столицу хоть под носом у ИИ, и вся диагональная
## расстановка теряла смысл. Заодно точка не вылезает за границу поля
func clamp_to_player_start(x: float, z: float) -> Vector2:
	var a: Vector3 = PLAYER_BASE_ANCHOR
	var cx: float = clampf(x, a.x - PLAYER_PLACE_HALF, a.x + PLAYER_PLACE_HALF)
	var cz: float = clampf(z, a.z - PLAYER_PLACE_HALF, a.z + PLAYER_PLACE_HALF)
	return Vector2(clampf(cx, -MAP_CLAMP_X, MAP_CLAMP_X),
		clampf(cz, -MAP_CLAMP_Z, MAP_CLAMP_Z))

## Помещается ли декорация/ресурс в поле с запасом. Угловые лесные массивы
## разбрасывают деревья от центра рощи со случайным разлётом и легко
## выплёскиваются за границу — такое дерево оказалось бы в черноте
func _fits_in_map(x: float, z: float, margin: float = 2.0) -> bool:
	return absf(x) <= MAP_HALF_X - margin and absf(z) <= MAP_HALF_Z - margin

# ─────────────────────────────────────────────────────────────────────────────
# РЕЗЕРВНЫЕ ЗОНЫ
# Вызывается ДО любой генерации: и рельеф с лесом (_setup_terrain), и ресурсы
# (start_game) спрашивают _is_reserved() перед тем, как что-то поставить.
# ─────────────────────────────────────────────────────────────────────────────
func _setup_reserved_zones() -> void:
	_reserved.clear()
	if _CMap.on:
		return          # своя карта: лес и руда стоят там, где их поставил автор
	_reserve(PLAYER_BASE_ANCHOR, BASE_CLEAR_RADIUS)
	_reserve(ENEMY_BASE_ANCHOR,  BASE_CLEAR_RADIUS)
	# ДЕРЕВНЯ ГОБЛИНОВ — ТОЖЕ БАЗА, и лесу в ней делать нечего: без резерва
	# хижины вырастали прямо в чаще, деревня терялась среди крон, а орда, выходя
	# из неё, первым делом обтекала десяток стволов на собственной околице.
	# Точка детерминирована (goblin_village_center), поэтому её можно занять
	# здесь же, до посадки леса. Радиус — вся застройка плюс кольцо отрядов
	if _Opt.goblin_village:
		_reserve(goblin_village_center(), GOBLIN_VILLAGE_CLEAR)
		# Логово тролля — тоже площадка: дерево и кольцо кольев без леса
		_reserve(troll_lair_center(), _GobCfg.LAIR_CLEAR)
		# И второй пень у ИИ (спринт 18) — та же площадка; в секции у кромки
		# (ТЗ 31.10.2026, lair_layout_v2) — уже, лесные стены секции целы, и
		# пятачки горы золота и камня за ним
		if _GobCfg.LAIR_AI_ENABLED:
			if _Opt.lair_layout_v2:
				var c2: Vector3 = troll_lair_center_ai()
				_reserve(c2, _GobCfg.LAIR_CLEAR_V2)
				for o in [_GobCfg.LAIR_PILE_GOLD, _GobCfg.LAIR_PILE_STONE]:
					_reserve(c2 + Vector3(o.x, 0.0, o.y), 7.0)
				_reserve(lair_mirror_center(), _GobCfg.LAIR_CLEAR)
			else:
				_reserve(troll_lair_center_ai(), _GobCfg.LAIR_CLEAR)
	# Пятачки под СВОИ кучи руды резервируются ЗДЕСЬ, а не после их спавна.
	# Порядок вызовов: _ready() → _setup_terrain() сажает лес подковы, и только
	# потом start_game() ставит кучи. Резерв, выставленный вместе с кучей,
	# опаздывал — лес успевал вырасти прямо в жиле (замер QA: до 15 стволов
	# внутри кучи). Точки детерминированы, поэтому их можно занять заранее.
	for anchor in [PLAYER_BASE_ANCHOR, ENEMY_BASE_ANCHOR]:
		for spot in _base_resource_spots(anchor):
			_reserve(spot, BASE_ORE_CLEAR)
	# Базы сторон слотов 3–4 — та же площадка и свои кучи (ТЗ 05.12.2026)
	for f in Constants.extra_sides:
		var sa: Vector3 = base_anchor_of(int(f))
		_reserve(sa, BASE_CLEAR_RADIUS)
		for spot in _base_resource_spots(sa):
			_reserve(spot, BASE_ORE_CLEAR)
	for gm in gold_mine_spots():
		_reserve(gm, GOLD_MINE_CLEAR)
	if AI_MINE_ENABLED and not TERRITORY_MINES:
		_reserve(ai_mine_spot(), GOLD_MINE_CLEAR)

func _reserve(center: Vector3, radius: float) -> void:
	_reserved.append({"c": center, "r": radius})

## true — точка попадает в чью-то безопасную зону (с запасом margin)
func _is_reserved(x: float, z: float, margin: float = 0.0) -> bool:
	for e in _reserved:
		var d: Dictionary = e
		var c: Vector3 = d["c"]
		var r: float   = d["r"]
		if Vector2(x - c.x, z - c.z).length() < r + margin:
			return true
	return false

## Убрать ресурсы, оказавшиеся под зданием. Страховка для замка игрока:
## его точку выбирает игрок, и она может не совпасть с якорем базы
## Срубить деревья (ResourceNode дерева) в круге — посты охраны орды
func _clear_trees(center: Vector3, radius: float) -> void:
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn) or rn.resource_type != Constants.RESOURCE_WOOD:
			continue
		if Vector2(rn.global_position.x - center.x, rn.global_position.z - center.z).length() < radius:
			rn.queue_free()

func _clear_area_of_resources(center: Vector3, radius: float) -> void:
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn):
			continue
		var d := Vector2(rn.global_position.x - center.x, rn.global_position.z - center.z).length()
		if d < radius:
			rn.queue_free()

func on_selection_changed(units: Array) -> void:
	hud.show_selection(units)

## Открылась карточка разведки чужого отряда (или закрылась — пустым списком)
func on_recon_changed(units: Array) -> void:
	if hud != null and is_instance_valid(hud):
		hud.show_recon(units)

# Единственная точка добавления контента карты: всё — под World (identity transform)
const _OptFB := preload("res://scripts/perf_config.gd")
const _FrontDebug := preload("res://scripts/fx/FrontBandDebug.gd")
var _front_dbg: Node3D = null

func world_add(node: Node) -> void:
	_world.add_child(node)

# GameManager.far_units держит MultiMeshInstance3D дальних юнитов — этим узлам
# тоже нужен World как родитель (identity transform, как и всему остальному)
func world_root() -> Node3D:
	return _world

# ─────────────────────────────────────────────────────────────────────────────
# ТУМАН ВОЙНЫ И СТАРТОВАЯ ПЛОЩАДКА
# ─────────────────────────────────────────────────────────────────────────────

## Насколько раскрытая заранее площадка шире зоны, в которой разрешено ставить
## замок (PLAYER_PLACE_HALF). Запас нужен, чтобы у самой границы зоны игрок
## видел не кромку тумана, а землю за ней — иначе крайние точки выбираются
## вслепую. Радиус берётся по ПОЛУДИАГОНАЛИ квадрата зоны, а не по его
## полуширине: круг, вписанный в квадрат, оставил бы углы зоны в темноте
const START_REVEAL_PAD := 8.0

var fog: FogOfWar = null
## Зелёная подсветка «здесь можно поставить замок». Живёт только на время
## выбора места
var _start_zone: MeshInstance3D = null

func _setup_fog() -> void:
	fog = FogOfWar.new()
	fog.name = "FogOfWar"
	_world.add_child(fog)
	fog.setup(MAP_HALF_X, MAP_HALF_Z)
	GameManager.fog = fog

## ── НА СТАРТЕ ВИДНО ТОЛЬКО КРУГ ВОКРУГ РАБОЧИХ (заказ 10.09.2026) ──────────
## Здесь раскрывалась НАВСЕГДА вся стартовая площадка (полудиагональ квадрата
## под замок плюс запас) — на экране это был светлый прямоугольник в пол-карты
## ещё до появления первого рабочего. Теперь туман не раскрывается заранее
## вовсе: круг игроку дают сами рабочие (FogOfWar._collect_unit_sources,
## радиус vision_radius ≈ VISION_MIN), а крепость расширяет его до
## CASTLE_VISION, когда встанет
## ── ПРОГРЕВ КАРТИНОК, КОТОРЫЕ РИСУЮТСЯ КОДОМ (qa_melee_bench, 14.09.2026) ──
## Первое знамя, первый белый флаг и первая аура монаха собирались попиксельно
## В МОМЕНТ СОБЫТИЯ: первый срыв отряда в бою стоил кадра в 25 мс
## (tail_morale в пике — это refresh_squad_banner → BannerArt._render), первое
## лечение — 4-6 мс. Кэши у них статические, поэтому греем на старте партии,
## под экраном загрузки, а не в разгар боя
const _BannerArtM := preload("res://scripts/BannerArt.gd")
const _MonkM := preload("res://scripts/Monk.gd")
var _prewarm_hold: Array = []
func _prewarm_art() -> void:
	for lvl in range(1, 8):
		_BannerArtM.texture_for(lvl)
	_BannerArtM.white_flag_texture()
	# Знамёна орды (зелёные и белые) и золотой квадрат легенд (ТЗ 25.10.2026)
	for lv in [1, 4, 7]:
		_BannerArtM.goblin_tongue_texture(lv)
		_BannerArtM.goblin_tongue_texture(lv, true)
	_BannerArtM.legend_texture(0)
	# Без монаха (ТЗ 09.11.2026) его картинки не греются — монаха в партии нет
	if _GSM.no_monk():
		return
	_MonkM._aura_texture()
	# Лента лечения монаха: первый такт лечения стоил 3.8 мс (monk_build_vfx)
	# — это НЕ load() (он кэширован), а BillboardUtil._detect_frame_count:
	# get_image() плюс скан ширины листа по пикселям в GDScript ради числа
	# кадров. Кэш у него по пути — греем тем же вызовом
	for fac in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		var folder: String = GameManager.unit_sprite_folder(fac, "monk")
		var path: String = folder + "/Heal_Effect.png"
		if folder.is_empty() or not ResourceLoader.exists(path):
			path = _MonkM.HEAL_VFX_FALLBACK
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			if tex != null:
				_BBUtil.frame_count(tex)
				# Кэш ResourceLoader — СЛАБЫЙ: ресурс без единой ссылки выгружается
				# сразу, и load() в такте лечения снова шёл с диска (1.7 мс).
				# Держим ссылку до конца партии
				_prewarm_hold.append(tex)

func _ensure_net_session() -> void:
	load("res://scripts/net/NetSession.gd").ensure(get_tree())

## Угол «своей» базы для камеры: у сетевого клиента его сторона — 0 у себя, но
## якоря географические (по номерам хоста), и PLAYER_BASE_ANCHOR — база ХОСТА
## (живой запуск в двух окнах 05.12: клиент открывался на чужой базе)
func own_view_anchor() -> Vector3:
	if GameManager.net_puppet:
		var ns: Node = get_tree().root.get_node_or_null("NetSession")
		if ns != null and int(ns.get("my_fac")) > 0:
			var a: Vector3 = base_anchor_of(int(ns.get("my_fac")))
			if a.is_finite():
				return a
	return PLAYER_BASE_ANCHOR

func _reveal_start_area() -> void:
	if fog == null:
		return
	fog.reset()

## Зелёная плашка на земле: внутри неё можно ставить стартовый замок.
## Ровно тот же квадрат, что зажимает clamp_to_player_start, — подсказка не
## должна расходиться с правилом, которое она показывает
## ── ЗЕЛЁНОЙ ПЛАШКИ БОЛЬШЕ НЕТ (заказ владельца 10.09.2026) ────────────────
## Стартовый квадрат «здесь можно поставить замок» отменён вместе с самим
## правилом: строить теперь можно везде, где нет тумана (can_build_at), и
## подсвечивать нечего. Функция оставлена пустой, чтобы не разбирать вызовы в
## двух ветках постановки; ручка START_ZONE_SHOWN включает прежний вид
const START_ZONE_SHOWN := false

func _show_start_zone() -> void:
	_hide_start_zone()
	if not START_ZONE_SHOWN:
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(PLAYER_PLACE_HALF * 2.0, PLAYER_PLACE_HALF * 2.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# СВЕЧЕНИЕ, А НЕ ЗАЛИВКА, И ОЧЕНЬ СЛАБОЕ.
	# Первый заход красил плашку обычной альфой 0.16 — зелёное по зелёной
	# траве, подсветку было буквально не найти. Второй ушёл в другую крайность:
	# аддитивное свечение в полную силу, а партия открывается НА ПРЕДЕЛЕ
	# ПРИБЛИЖЕНИЯ, где вся видимая земля лежит внутри зоны — экран заливало
	# кислотно-зелёным целиком. Нужен именно лёгкий подмес: он читается как
	# «здесь можно», не споря с травой и не мешая разглядеть место
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode   = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.035, 0.11, 0.045, 1.0)
	mat.cull_mode    = BaseMaterial3D.CULL_DISABLED
	# Плашка лежит НА земле и обязана рисоваться поверх травы, но ПОД туманом
	# (иначе подсветка светилась бы сквозь пелену за пределами раскрытой зоны)
	mat.no_depth_test = true
	mat.render_priority = 4
	quad.material = mat
	_start_zone = MeshInstance3D.new()
	_start_zone.name = "StartZone"
	_start_zone.mesh = quad
	_start_zone.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_start_zone.position = Vector3(PLAYER_BASE_ANCHOR.x, 0.04, PLAYER_BASE_ANCHOR.z)
	_start_zone.extra_cull_margin = 4096.0
	_world.add_child(_start_zone)

func _hide_start_zone() -> void:
	if _start_zone != null and is_instance_valid(_start_zone):
		_start_zone.queue_free()
	_start_zone = null

# ─────────────────────────────────────────────────────────────────────────────
# CASTLE PLACEMENT  — использует _input(), чтобы клик не съедался UI
# ─────────────────────────────────────────────────────────────────────────────

## Начать выбор места под замок.
## free = true — СТАРТОВЫЙ замок: он не стоит ресурсов и ставится в начале
## партии, поэтому списывать за него нечего и возвращать при отмене тоже
func enter_castle_placement(free: bool = false) -> void:
	if _phase != Phase.PLAYING and _phase != Phase.VICTORY:
		return
	# ЗАМОК СТАВИТСЯ БЕСПЛАТНО — и стартовый, и любой следующий (заказ владельца).
	# Здесь списывалось 300 дерева и 200 золота, причём числами прямо в коде, мимо
	# балансной таблицы. Возвращать при отмене тоже нечего, поэтому _placing_refund
	# пуст в обоих случаях. Аргумент free оставлен: на него завязаны вызовы
	_placing_refund = {}
	_phase = Phase.PLACING_CASTLE
	_create_ghost()
	# Зелёная подсветка разрешённой площадки — только у СТАРТОВОГО замка:
	# он один зажат в угол игрока (clamp_to_player_start), последующие ставятся
	# где угодно, и рисовать им квадрат было бы прямой ложью
	if not _castle_placed:
		_show_start_zone()
	hud.show_placement_hint()

## СИНИЙ ФАНТОМ ЗАМКА. Сначала пробуем настоящий спрайт крепости, залитый
## синим и полупрозрачный, — игрок видит именно то здание, которое ставит.
## Если спрайта нет, остаётся прежний каркас из коробки и четырёх башен
func _create_ghost() -> void:
	_ghost = MeshInstance3D.new()
	_ghost.name = "CastleGhost"

	var sprite_path: String = GameManager.building_sprite_path(
		Constants.FACTION_PLAYER, "castle")
	if not sprite_path.is_empty() and ResourceLoader.exists(sprite_path):
		var tex := load(sprite_path) as Texture2D
		if tex != null:
			var size: Vector3 = _UCfg.building_size("castle")
			var quad := QuadMesh.new()
			# Пропорции — по самой картинке, как и у настоящей постройки
			# (см. Building.sprite_quad_size): фантом обязан выглядеть ровно
			# тем, что встанет на его место
			quad.size = Building.sprite_quad_size(tex, size)
			var gm := StandardMaterial3D.new()
			gm.albedo_texture   = tex
			# Синева и прозрачность: фантом читается как чертёж, а не как
			# готовая постройка, и не спорит с настоящими зданиями за внимание
			gm.albedo_color     = Color(0.35, 0.65, 1.0, 0.55)
			gm.shading_mode     = BaseMaterial3D.SHADING_MODE_UNSHADED
			gm.transparency     = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.cull_mode        = BaseMaterial3D.CULL_DISABLED
			gm.depth_draw_mode  = BaseMaterial3D.DEPTH_DRAW_DISABLED
			quad.material = gm
			var sp := MeshInstance3D.new()
			sp.name = "GhostSprite"
			sp.mesh = quad
			# Та же компенсация наклона камеры, что и у настоящей постройки
			# (BillboardUtil.V_STRETCH). У фантома обычный StandardMaterial3D,
			# а не cyl_billboard, поэтому тянем сам узел: фантом обязан
			# выглядеть ровно тем, что встанет на его место
			sp.scale.y = _BBUtil.V_STRETCH
			sp.position.y = quad.size.y * 0.5 * _BBUtil.V_STRETCH
			_ghost.add_child(sp)
			# Кольцо на земле: точно видно, КУДА встанет здание
			var foot := MeshInstance3D.new()
			var tor := TorusMesh.new()
			tor.inner_radius = maxf(size.x, size.z) * 0.5
			tor.outer_radius = maxf(size.x, size.z) * 0.5 + 0.35
			foot.mesh = tor
			var fm := StandardMaterial3D.new()
			fm.albedo_color   = Color(0.40, 0.75, 1.0, 0.75)
			fm.shading_mode   = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.transparency   = BaseMaterial3D.TRANSPARENCY_ALPHA
			foot.material_override = fm
			foot.position.y = 0.08
			_ghost.add_child(foot)
			_ghost.position.y = 0.0
			add_child(_ghost)
			return

	# Видимый полупрозрачный замок-призрак: большой box + 4 башни
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(8.0, 6.0, 8.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color  = Color(0.35, 0.65, 1.0, 0.55)
	mat.shading_mode  = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency  = BaseMaterial3D.TRANSPARENCY_ALPHA
	box_mesh.material = mat
	var keep_mi := MeshInstance3D.new()
	keep_mi.mesh = box_mesh; keep_mi.position.y = 3.0
	_ghost.add_child(keep_mi)

	for corner in [Vector3(-4,0,-4), Vector3(4,0,-4), Vector3(-4,0,4), Vector3(4,0,4)]:
		var t := MeshInstance3D.new()
		var tc := CylinderMesh.new(); tc.top_radius = 1.0; tc.bottom_radius = 1.0; tc.height = 7.5
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(0.30, 0.60, 1.0, 0.50)
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tc.material = tm; t.mesh = tc
		t.position  = corner + Vector3(0, 3.75, 0)
		_ghost.add_child(t)

	_ghost.position.y = 0.0
	add_child(_ghost)

func _input(event: InputEvent) -> void:
	# ── ALT: ТУМБЛЕР ПОЛОСОК ЗДОРОВЬЯ ───────────────────────────────────────
	# Ловим в _input, а не в _unhandled_input: над полем висит HUD, и клавиша,
	# нажатая пока курсор на панели, до необработанного ввода не доходила бы.
	# echo отсекаем обязательно — зажатый Alt сыплет повторами, и полоски
	# мигали бы с частотой автоповтора вместо одного переключения.
	# keycode ИЛИ physical_keycode: на не-латинских раскладках keycode едет,
	# physical привязан к самой клавише и покрывает и левый, и правый Alt
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		# Alt больше НЕ переключает полоски (ТЗ 14.10.2026, п. 5): у построек
		# полоска сама живёт от урона до полной починки, у бойцов урон виден
		# вспышкой и долей жизни на спрайте. API set_hp_bars_forced остался
		# для стендов
		# ── F7 / F8 / F9: ПАЛИТРА, ТЕНЬ И СОЧНОСТЬ КУЧИ ТЕЛ (ТЗ 01.11.2026) ─
		# Подбор контраста вживую: F7 — следующая палитра, F8 — следующий
		# уровень тени под телами, F9 — сочность −2…3, F10 — тон тени
		# (чёрная → алая, ТЗ 02.11.2026); Shift — назад.
		# Перекрашивает и уже лежащих
		var fk: Key = k.keycode if k.keycode != KEY_NONE else k.physical_keycode
		if (fk == KEY_F7 or fk == KEY_F8 or fk == KEY_F9 or fk == KEY_F10) \
				and GameManager.corpses != null:
			var back: int = -1 if k.shift_pressed else 1
			var cap: String
			if fk == KEY_F7:
				cap = GameManager.corpses.cycle_palette(back)
			elif fk == KEY_F8:
				cap = GameManager.corpses.cycle_shadow(back)
			elif fk == KEY_F10:
				cap = GameManager.corpses.cycle_shadow_red(back)
			else:
				cap = GameManager.corpses.cycle_vivid(back)
			print(cap)
			if hud:
				hud.show_notice(cap)
			get_viewport().set_input_as_handled()
			return
		# ── F6: ОТЛАДКА ЛЕНТЫ ФРОНТА (проект 27.11.2026, этап 1) ────────────
		if fk == KEY_F6 and k.shift_pressed:
			# Shift+F6 — удержание подпора и резерва (этап 2, ручка front_band_hold)
			_OptFB.front_band_hold = not _OptFB.front_band_hold
			var hcap: String = "Лента фронта: удержание тыла " + ("ВКЛ" if _OptFB.front_band_hold else "ВЫКЛ")
			print(hcap)
			if hud:
				hud.show_notice(hcap)
			get_viewport().set_input_as_handled()
			return
		if fk == KEY_F6:
			var fon: bool = not _OptFB.front_band_debug
			_OptFB.front_band_debug = fon
			_OptFB.front_band = fon
			if fon and (_front_dbg == null or not is_instance_valid(_front_dbg)):
				_front_dbg = _FrontDebug.new()
				world_add(_front_dbg)
			var fcap: String = "Лента фронта: " + ("показ ВКЛ (жёлтый — удар, оранжевый — подпор, зелёный — резерв)" if fon else "показ ВЫКЛ")
			print(fcap)
			if hud:
				hud.show_notice(fcap)
			get_viewport().set_input_as_handled()
			return
		# ── F3: ТУМБЛЕР СЧЁТЧИКА FPS ────────────────────────────────────────
		if (k.keycode == KEY_F3 or k.physical_keycode == KEY_F3) and hud:
			hud.toggle_fps_counter()
			get_viewport().set_input_as_handled()
			return
		# ── F11 / Alt+Enter: ТУМБЛЕР FULLSCREEN / WINDOWED ─────────────────
		var alt_enter: bool = (k.keycode == KEY_ENTER or k.physical_keycode == KEY_ENTER) \
			and (k.alt_pressed or Input.is_key_pressed(KEY_ALT))
		if k.keycode == KEY_F11 or k.physical_keycode == KEY_F11 or alt_enter:
			_toggle_fullscreen()
			get_viewport().set_input_as_handled()
			return
	# ── ОТПУСКАНИЕ ЛКМ ПОСЛЕ КЛИКА РАЗМЕЩЕНИЯ — ТОЖЕ НАШЕ (13.09.2026) ──────
	# Жалоба владельца: «поставил здание — панель построек рабочего тут же
	# закрывается». Нажатие ЛКМ здесь съедалось, а ОТПУСКАНИЕ шло дальше, в
	# SelectionManager._unhandled_input: тот видел «клик по пустой земле» и
	# СНИМАЛ ВЫДЕЛЕНИЕ с рабочих — панель пропадала вместе с ним. С зажатым
	# Shift клик аддитивный и выделение цело — потому «с Shift работает».
	# Проверка стоит ДО проверки фазы: без Shift размещение уже перевело
	# фазу в PLAYING к моменту, когда отпускание доезжает
	if _swallow_lmb_release and event is InputEventMouseButton \
			and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_swallow_lmb_release = false
		get_viewport().set_input_as_handled()
		return
	if _phase != Phase.PLACING_CASTLE and _phase != Phase.PLACING_BUILDING:
		return
	if event is InputEventMouseButton and event.pressed:
		# ── КЛИК ПО ИНТЕРФЕЙСУ — НЕ КЛИК ПО КАРТЕ (письмо 12) ───────────────
		# Этот _input идёт РАНЬШЕ разбора кнопок, и клик по иконке другого
		# дома в меню построек ставил фантом первого дома под курсором, а до
		# кнопки не доходил вовсе. Над панелью клик отдаётся интерфейсу
		if hud != null and hud.point_over_ui(event.position):
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			_swallow_lmb_release = true
			if _phase == Phase.PLACING_CASTLE:
				_try_place_castle(event.position)
			else:
				_try_place_building(event.position)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_or_keep_placing()
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_or_keep_placing()
		get_viewport().set_input_as_handled()

## ОТМЕНА РАЗМЕЩЕНИЯ — НО НЕ ДЛЯ ПЕРВОГО ЗАМКА.
## Пока стартовая крепость не поставлена, отменять нечего: без неё партия
## нежизнеспособна (нет ни производства рабочих, ни точки сдачи ресурсов), а
## обратно в режим постройки игрока никто не вернёт — случайный ПКМ в первую
## секунду матча оставлял его в тупике с пустой картой. Поэтому здесь ПКМ и
## Escape просто игнорируются, и фантом остаётся под курсором до успешной
## установки. Все ОСТАЛЬНЫЕ постройки (и замки после первого) отменяются как
## прежде, с возвратом ресурсов
func _cancel_or_keep_placing() -> void:
	if _phase == Phase.PLACING_CASTLE and not _castle_placed:
		return
	_refund_and_cancel()

func _cancel_placement() -> void:
	if _ghost:
		_ghost.queue_free(); _ghost = null
	_phase = _play_phase()
	hud.hide_placement_hint()
	_hide_start_zone()

func _refund_and_cancel() -> void:
	for res_type in _placing_refund:
		ResourceManager.add_resource(Constants.FACTION_PLAYER, res_type as int, _placing_refund[res_type] as float)
	_placing_refund = {}
	_cancel_placement()

# Called by GameManager when player clicks a build button for Smithy/Barracks/Mine
## Повторный фантом того же здания под Shift (письмо 12): кто нас позвал,
## тот и повторит заказ (GameManager.try_worker_build — списание, артель)
var _placing_repeat: Callable = Callable()
var placements_done: int = 0
## Нажатие ЛКМ ушло в размещение — его отпускание до выделения не доходит
var _swallow_lmb_release: bool = false

func enter_building_placement(cost: Dictionary, ghost_size: Vector3, build_fn: Callable,
		building_name: String = "Здание", building_id: String = "",
		repeat_fn: Callable = Callable()) -> void:
	# ── ПЕРЕКЛЮЧЕНИЕ ТИПА ПОСТРОЙКИ ПРЯМО ИЗ РЕЖИМА РАЗМЕЩЕНИЯ (письмо 12) ──
	# Игрок с фантомом дома №1 щёлкнул иконку дома №2: прежний заказ
	# отменяется с возвратом, новый встаёт под курсор
	if _phase == Phase.PLACING_BUILDING:
		_refund_and_cancel()
	if _phase != Phase.PLAYING and _phase != Phase.VICTORY:
		return
	_placing_build_fn = build_fn
	_placing_repeat   = repeat_fn
	_placing_refund   = cost
	_placing_id       = building_id
	_placing_size     = ghost_size
	_phase = Phase.PLACING_BUILDING
	_create_building_ghost(ghost_size, building_id)
	hud.show_placement_hint(building_name)

# ─────────────────────────────────────────────────────────────────────────────
# ЗОНА ЗАСТРОЙКИ
# Строить можно только рядом со своим замком: база растёт вокруг столицы, а не
# расползается кляксами по всей карте. Фантом сам показывает, можно ли здесь
# ставить — красный значит нельзя, и клик в этом месте не сработает.
# ─────────────────────────────────────────────────────────────────────────────
## Радиус застройки вокруг замка, метры. ИСТОРИЯ: правило «только рядом со
## своим замком» отменено заказом 10.09.2026 — строить можно везде, где открыт
## туман (см. can_build_at). Число оставлено: по нему по-прежнему считает свои
## площадки красный ИИ
const BUILD_RADIUS := 50.0
## Цвета фантома: разрешено / запрещено
const GHOST_OK   := Color(0.35, 0.65, 1.0, 0.55)
const GHOST_BAD  := Color(1.0, 0.25, 0.20, 0.55)

## Материалы фантома, которым надо перекрашиваться при движении курсора
var _ghost_mats: Array = []
## Разрешено ли строить в текущей точке под курсором
var _ghost_ok: bool = true

## ── СТРОИТЬ МОЖНО ВЕЗДЕ, ГДЕ НЕТ ТУМАНА (заказ владельца 10.09.2026) ──────
## Прежнее правило («только в BUILD_RADIUS от своей крепости») отменено вместе
## со стартовым замком: партия открывается пятью рабочими в чистом поле, и
## первую крепость ставить было бы негде. Новое правило одно и для крепости, и
## для башни, и для любого дома: точка обязана быть ОТКРЫТА — то есть её видит
## кто-то из своих прямо сейчас (fog.is_lit). Туман выключен (стенды, отладка)
## — разрешено всё поле.
##
## Имя in_build_radius сохранено: его зовут фантом (перекраска) и клик
## постановки, а смысл у него всё тот же — «здесь ставить можно»
## Сцена партии ушла — автозагрузка не держит ссылку на освобождённый узел
func _exit_tree() -> void:
	if GameManager.main == self:
		GameManager.main = null

func can_build_at(x: float, z: float) -> bool:
	if fog == null or not fog.enabled:
		return true
	return fog.is_lit(x, z)

func in_build_radius(x: float, z: float) -> bool:
	return can_build_at(x, z)

## Перекрасить фантом под текущее место: синий — можно, красный — нельзя
func _tint_ghost(ok: bool) -> void:
	if ok == _ghost_ok:
		return
	_ghost_ok = ok
	var col: Color = GHOST_OK if ok else GHOST_BAD
	for m in _ghost_mats:
		var mat := m as StandardMaterial3D
		if mat != null:
			mat.albedo_color = col

## ── ФАНТОМ — ПОЛУПРОЗРАЧНЫЙ СПРАЙТ САМОЙ ПОСТРОЙКИ (спринт 19, письмо 9) ──
## Крепость со спринта 12 ставит рабочий кнопкой панели, то есть ОБЩИМ путём
## enter_building_placement — а у него фантомом была коробка с овалом (скриншот
## владельца: голубой прямоугольник вместо замка). Теперь любая постройка с
## картинкой показывает СЕБЯ: тот же квад и та же компенсация наклона, что у
## настоящего здания (см. _create_ghost у стартового замка), синева и
## прозрачность — чертёж, а не готовый дом; краснеет вместе с кольцом, если
## ставить здесь нельзя (_tint_ghost). Коробка осталась запасным путём для
## постройки без картинки (рудник)
func _create_building_ghost(ghost_size: Vector3, building_id: String = "") -> void:
	if _ghost:
		_ghost.queue_free()
	_ghost_mats.clear()
	_ghost_ok = true
	_ghost = MeshInstance3D.new()
	_ghost.name = "BuildingGhost"
	if building_id != "":
		var sprite_path: String = GameManager.building_sprite_path(
			Constants.FACTION_PLAYER, building_id)
		if not sprite_path.is_empty() and ResourceLoader.exists(sprite_path):
			var tex := load(sprite_path) as Texture2D
			if tex != null:
				var quad := QuadMesh.new()
				quad.size = Building.sprite_quad_size(tex, ghost_size)
				var gm := StandardMaterial3D.new()
				gm.albedo_texture   = tex
				gm.albedo_color     = GHOST_OK
				gm.shading_mode     = BaseMaterial3D.SHADING_MODE_UNSHADED
				gm.transparency     = BaseMaterial3D.TRANSPARENCY_ALPHA
				gm.cull_mode        = BaseMaterial3D.CULL_DISABLED
				gm.depth_draw_mode  = BaseMaterial3D.DEPTH_DRAW_DISABLED
				quad.material = gm
				_ghost_mats.append(gm)
				var sp := MeshInstance3D.new()
				sp.name = "GhostSprite"
				sp.mesh = quad
				sp.scale.y = _BBUtil.V_STRETCH
				sp.position.z = Building.front_shift_for(building_id, tex, quad)
				sp.position.y = quad.size.y * 0.5 * _BBUtil.V_STRETCH
				_ghost.add_child(sp)
				var foot := MeshInstance3D.new()
				var tor := TorusMesh.new()
				tor.inner_radius = maxf(ghost_size.x, ghost_size.z) * 0.5
				tor.outer_radius = maxf(ghost_size.x, ghost_size.z) * 0.5 + 0.3
				foot.mesh = tor
				var fm := StandardMaterial3D.new()
				fm.albedo_color = GHOST_OK
				fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				foot.material_override = fm
				_ghost_mats.append(fm)
				foot.position.y = 0.08
				# Кольцо — вокруг середины фундамента, ровно под курсором (ТЗ 26.11)
				if _Opt.build_click_foundation:
					var fc: Vector2 = build_foundation_centre(building_id, ghost_size)
					foot.position.x = fc.x
					foot.position.z = fc.y
				_ghost.add_child(foot)
				add_child(_ghost)
				return
	var box := BoxMesh.new()
	box.size = ghost_size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = GHOST_OK
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box.material = mat
	_ghost_mats.append(mat)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.position.y = ghost_size.y * 0.5
	_ghost.add_child(mi)
	# Кольцо радиуса застройки под фантомом: видно, докуда вообще можно ставить
	var foot := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = maxf(ghost_size.x, ghost_size.z) * 0.5
	tor.outer_radius = maxf(ghost_size.x, ghost_size.z) * 0.5 + 0.3
	foot.mesh = tor
	var fm := StandardMaterial3D.new()
	fm.albedo_color = GHOST_OK
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foot.material_override = fm
	_ghost_mats.append(fm)
	foot.position.y = 0.08
	_ghost.add_child(foot)
	add_child(_ghost)


## ── КУРСОР — НА СЕРЕДИНЕ РИСУНКА, А НЕ НА ПОДОШВЕ (ТЗ 24.11.2026, п. 3,
## ручка build_cursor_centre) ──────────────────────────────────────────────
## Точка клика с 23.11 честно равна точке на рельефе, но начало координат
## постройки — середина ОСНОВАНИЯ, а рисунок растёт от него вверх на 4-8 м
## экрана: дом стоял «выше клика» на полрисунка. Камера ортографическая под
## 45°, экранная вертикаль точки v = y − z, поэтому середина рисунка ложится
## на курсор, если начало сдвинуть по Z на (низ + верх)/2 − плоскость рисунка
## и по X на −смещение рисунка. Одна функция на фантом и на клик — где фантом,
## там и здание. Рисунка нет (загон) — как было
func build_point(screen_pos: Vector2, id: String = "") -> Vector3:
	if _Opt.build_click_foundation:
		return _build_point_foundation(screen_pos, id if id != "" else _placing_id)
	var wp := _screen_to_world(screen_pos)
	if wp == Vector3.ZERO or not _Opt.build_cursor_centre:
		return wp
	var bid: String = id if id != "" else _placing_id
	if bid == "":
		return wp
	var m: PackedFloat32Array = build_draw_metrics(bid, _placing_size)
	if m.is_empty():
		return wp
	var dz: float = (m[3] + m[4]) * 0.5 - m[2]
	var x: float = clampf(wp.x - m[0], -MAP_CLAMP_X, MAP_CLAMP_X)
	var z: float = clampf(wp.z + dz, -MAP_CLAMP_Z, MAP_CLAMP_Z)
	# Подъём грунта в новой точке поднимает рисунок на экране — уводим на столько же по Z
	z = clampf(z + (get_terrain_height(x, z) - wp.y), -MAP_CLAMP_Z, MAP_CLAMP_Z)
	if _Opt.build_edge_footprint:
		var c: Vector2 = clamp_build_origin(x, z, bid, _build_size_of(bid))
		x = c.x
		z = c.y
	return Vector3(x, get_terrain_height(x, z), z)

## ── КУРСОР — НА СЕРЕДИНЕ ФУНДАМЕНТА (ТЗ 26.11.2026, п. 1, build_click_foundation)
## РАЗБОР. build_cursor_centre (24.11) ставил на курсор середину РИСУНКА
## ГОТОВОГО здания и уводил начало постройки к камере на (низ+верх)/2 − сдвиг
## рисунка: дом 2.4 м, бараки 2.0, замок 1.7, башня 4.0, кузница 4.75. А всё,
## что игрок видит «на земле», живёт от начала: кольцо фантома, фундамент
## (block_circles), точки строителей, ворота, навигация. Плюс по клику встаёт
## НЕДОСТРОЙ, чей рисунок в 1.3-1.9 раза ниже, — его середина ложилась ещё на
## 0.4-2.0 м ниже курсора. Отсюда «стройка встала в 2-3 м от клика».
## ТЕПЕРЬ под курсором середина нарисованного фундамента — та же для фантома,
## недостроя (site_foot_match) и готового здания, потому что от рисунка она
## не зависит; рисунок растёт над ней вверх, как у любой изометрии
func _build_size_of(bid: String) -> Vector3:
	if bid == _placing_id:
		return _placing_size
	return _UCfg.building_size(bid)

## Середина фундамента относительно начала постройки (x, z): по ширине —
## середина рисунка, по глубине — между передней гранью (подошва рисунка, как
## у Building.wall_front_z) и задней гранью коробки. Рисунка нет — (0, 0)
func build_foundation_centre(bid: String, size: Vector3) -> Vector2:
	var m: PackedFloat32Array = build_draw_metrics(bid, size) if bid != "" else PackedFloat32Array()
	if m.is_empty():
		return Vector2.ZERO
	var hz: float = size.z * 0.5
	var front: float = clampf(m[2] - m[3], -hz * 0.5, hz) if _Opt.block_front_draw else Building.BLOCK_FRONT
	return Vector2(m[0], (front - hz) * 0.5)

func _build_point_foundation(screen_pos: Vector2, bid: String) -> Vector3:
	if _camera == null:
		return Vector3.ZERO
	var from := _camera.project_ray_origin(screen_pos)
	var dir  := _camera.project_ray_normal(screen_pos)
	if abs(dir.y) < 0.001:
		return Vector3.ZERO
	var wp: Vector3 = ray_ground(from, dir)
	var lx: float = MAP_HALF_X - MAP_EDGE_MARGIN
	var lz: float = MAP_HALF_Z - MAP_EDGE_MARGIN
	wp.x = clampf(wp.x, -lx, lx)
	wp.z = clampf(wp.z, -lz, lz)
	wp.y = get_terrain_height(wp.x, wp.z)
	var size: Vector3 = _build_size_of(bid)
	var fc: Vector2 = build_foundation_centre(bid, size)
	var x: float = wp.x - fc.x
	var z: float = wp.z - fc.y
	# Фундамент встанет на высоту грунта в НОВОЙ точке: на экране он поднимется
	# на разницу — уводим на столько же по Z (камера 45°, v = y − z)
	z += get_terrain_height(x, z) - wp.y
	if _Opt.build_edge_footprint:
		var c: Vector2 = clamp_build_origin(x, z, bid, size)
		x = c.x
		z = c.y
	else:
		x = clampf(x, -MAP_CLAMP_X, MAP_CLAMP_X)
		z = clampf(z, -MAP_CLAMP_Z, MAP_CLAMP_Z)
	return Vector3(x, get_terrain_height(x, z), z)

## ── КРАЙ КАРТЫ ДЛЯ ПОСТРОЙКИ — ПО ФУНДАМЕНТУ (ТЗ 26.11.2026, п. 3) ─────────
## Было: начало постройки зажималось в MAP_HALF − 5 (MAP_CLAMP), и кромка дома
## вставала в 2-4 м от края поля ходьбы (MAP_HALF − MAP_EDGE_MARGIN), а сверху —
## ещё дальше: build_cursor_centre сдвигал начало к камере ПОСЛЕ зажима клика.
## Стало: коробка размещения (та же, что у проверки наложения, _bld_boxes:
## коробка build_size, ширина рисунка, подошва) целиком в поле ходьбы — и ни
## сантиметра запаса сверх этого
func clamp_build_origin(x: float, z: float, bid: String, size: Vector3) -> Vector2:
	var m: PackedFloat32Array = build_draw_metrics(bid, size) if bid != "" else PackedFloat32Array()
	var r: Rect2 = _bld_boxes(0.0, 0.0, 0.0, size, m)[0]
	var lx: float = MAP_HALF_X - MAP_EDGE_MARGIN
	var lz: float = MAP_HALF_Z - MAP_EDGE_MARGIN
	var x0: float = -lx - r.position.x
	var x1: float = lx - r.end.x
	var z0: float = -lz - r.position.y
	var z1: float = lz - r.end.y
	return Vector2(clampf(x, x0, maxf(x0, x1)), clampf(z, z0, maxf(z0, z1)))

func _try_place_building(screen_pos: Vector2) -> void:
	var world_pos := build_point(screen_pos)
	if world_pos == Vector3.ZERO:
		return
	# ВНЕ ЗОНЫ СТРОИТЬ НЕЛЬЗЯ. Режим постройки при этом НЕ сбрасывается: игрок
	# просто промахнулся мимо зоны, и отбирать у него фантом за это незачем —
	# пусть подведёт курсор ближе к замку и кликнет ещё раз
	if not can_build_at(world_pos.x, world_pos.z):
		hud.show_notice("Здесь туман войны — место не разведано!")
		return
	# Наложение на другую постройку (ТЗ 23.11.2026, п. 2а) — фантом уже красный,
	# режим размещения остаётся
	if not build_spot_free(world_pos.x, world_pos.z, _placing_id, _placing_size):
		build_overlap_rejects += 1
		hud.show_notice("Здесь мешает другая постройка")
		return
	if not build_ground_ok(world_pos.x, world_pos.z, _placing_size):
		build_ground_rejects += 1
		print("[СТРОЙКА] отказ %s в (%.1f, %.1f): %s" % [_placing_id, world_pos.x, world_pos.z, build_block_reason])
		var why: String = "Здесь вода — строить нельзя" if build_block_reason == "water" \
			else "Сюда рабочие не доберутся — строить нельзя"
		hud.show_notice(why)
		return
	last_build_point = world_pos
	if _ghost:
		_ghost.queue_free(); _ghost = null
	_ghost_mats.clear()
	_phase = _play_phase()
	hud.hide_placement_hint()
	var repeat: Callable = _placing_repeat
	_placing_repeat = Callable()
	_placing_refund = {}
	placements_done += 1
	_placing_build_fn.call(world_pos)
	AudioManager.play_ui("build_door")   # ТЗ 13.11.2026, п. 7: заложили — «дверь»
	# ── SHIFT: СЛЕДУЮЩИЙ ФАНТОМ ТОГО ЖЕ ЗДАНИЯ (письмо 12) ──────────────────
	# Зажат Shift — заказ повторяется (новое списание, та же артель), и
	# площадки встают в очередь строителям (Worker.command_build(queue))
	if Input.is_key_pressed(KEY_SHIFT) and repeat.is_valid():
		repeat.call()

func _screen_to_world(screen_pos: Vector2) -> Vector3:
	if _camera == null:
		return Vector3.ZERO
	var from := _camera.project_ray_origin(screen_pos)
	var dir  := _camera.project_ray_normal(screen_pos)
	if abs(dir.y) < 0.001:
		return Vector3.ZERO
	var wp := ray_ground(from, dir)
	wp.x = clampf(wp.x, -MAP_CLAMP_X, MAP_CLAMP_X)
	wp.z = clampf(wp.z, -MAP_CLAMP_Z, MAP_CLAMP_Z)
	wp.y = get_terrain_height(wp.x, wp.z)
	return wp

## ── ТОЧКА ЗЕМЛИ ПОД КУРСОРОМ — НА РЕЛЬЕФЕ (ТЗ 23.11.2026, п. 2б) ──────────
## Было: пересечение луча с плоскостью y = 0, а здание затем ставилось на
## высоту грунта в ЭТОЙ точке. Рельеф ±RELIEF_AMP (0.85 м) и борта русла
## уводили точку на высоту/tan 45° вдоль взгляда: на гребне +0.8 м дом
## вставал на 0.8 м дальше по Z и на 0.8 м выше — на экране «чуть выше
## клика», во впадине — ниже. Итерации «высота в точке → пересечение с
## плоскостью этой высоты» сходятся на любом склоне игры (тот же приём, что
## SelectionManager._pick_at); один вызов на кадр фантома
func ray_ground(from: Vector3, dir: Vector3) -> Vector3:
	var t: float = -from.y / dir.y
	var wp: Vector3 = from + dir * t
	if not _Opt.build_ray_terrain:
		return wp
	for _it in range(5):
		var hy: float = get_terrain_height(wp.x, wp.z)
		var t2: float = (hy - from.y) / dir.y
		if t2 <= 0.0:
			break
		var np: Vector3 = from + dir * t2
		var done: bool = absf(np.x - wp.x) + absf(np.z - wp.z) < 0.005
		wp = np
		if done:
			break
	return wp

# ─────────────────────────────────────────────────────────────────────────────
# ПОСТРОЙКИ НЕ НАЛЕЗАЮТ ДРУГ НА ДРУГА (ТЗ 23.11.2026, п. 2а)
#
# Скриншот владельца: два дома вплотную, крыша одного легла на другой. Проверки
# не было НИКАКОЙ — размещение смотрело только на туман (can_build_at). Два
# правила, оба по ВСЕМ постройкам карты (all_buildings: свои, чужие, недострои,
# рудники, пень):
#   1. основание: коробка build_size (вперёд — до земли, на которую на экране
#      ложится низ рисунка: z₀ − base_y) плюс зазор build_gap_m не пересекается
#      с чужой;
#   2. рисунок на экране: камера ортографическая под 45°, поэтому экранная
#      вертикаль точки — v = y − z (масштаб у высоты и глубины один, cos 45 =
#      sin 45), горизонталь — x. Непрозрачная часть рисунка — прямоугольник
#      x ∈ cx ± half_w, v ∈ [base_y − z₀, top_y − z₀] (z₀ — плоскость рисунка,
#      y — уже с V_STRETCH). Рисунки, перекрытые по x (с зазором), не должны
#      перекрываться по v больше BUILD_SCREEN_TOL_M: дом спереди не заходит
#      крышей на дом позади. Отсюда минимальный зазор по Z — высота рисунка
#      переднего (top_y − base_y); бок о бок — только зазор по x.
# ─────────────────────────────────────────────────────────────────────────────
const BUILD_SCREEN_TOL_M := 0.25
## Плотная застройка: допустимое перекрытие рисунков по экранной вертикали —
## доля высоты меньшего из двух
const BUILD_DENSE_FRAC := 0.45
## Зазор основания при плотной застройке, м (без неё — perf_config.build_gap_m)
const BUILD_DENSE_GAP_M := 0.25
var _placing_id: String = ""
var _placing_size: Vector3 = Vector3(3.0, 2.0, 3.0)
var _bld_metric_cache: Dictionary = {}
## Стендам: точка последней поставленной постройки, отказы по наложению,
## с кем пересеклось в последней проверке и почему
var last_build_point: Vector3 = Vector3.INF
var build_overlap_rejects: int = 0
var build_block_reason: String = ""
var build_block_with: Node = null

## Нарисованный габарит постройки id относительно её начала координат:
## [cx, half_w, z_рисунка, base_y, top_y] (м, y — с V_STRETCH); пусто — рисунка нет
func build_draw_metrics(id: String, size: Vector3, faction: int = Constants.FACTION_PLAYER) -> PackedFloat32Array:
	var key: String = "%s|%d|%.2f|%.2f" % [id, faction, size.x, size.z]
	var hit: Variant = _bld_metric_cache.get(key)
	if hit != null:
		return hit
	var out := PackedFloat32Array()
	var path: String = GameManager.building_sprite_path(faction, id) if id != "" else ""
	if path != "" and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			var quad := QuadMesh.new()
			quad.size = Building.sprite_quad_size(tex, size)
			var r: Rect2 = _BBUtil.opaque_rect(tex)
			var vs: float = _BBUtil.V_STRETCH
			out.append(quad.size.x * (r.position.x + r.size.x * 0.5 - 0.5))
			out.append(quad.size.x * r.size.x * 0.5)
			out.append(Building.front_shift_for(id, tex, quad))
			out.append(quad.size.y * (1.0 - r.end.y) * vs)
			out.append(quad.size.y * (1.0 - r.position.y) * vs)
	_bld_metric_cache[key] = out
	return out

## Габарит стоящей постройки: готовая — по своему обмеру, недострой — по
## рисунку того здания, которым он станет
func _bld_metrics_of(b: Building) -> PackedFloat32Array:
	if b.is_in_group("construction_sites"):
		var tid: Variant = b.get("target_id")
		return build_draw_metrics(String(tid) if tid != null else "", b.build_size, b.faction)
	if b._draw_half_w > 0.0 and b._draw_top_y > b._draw_base_y:
		return PackedFloat32Array([b._draw_cx, b._draw_half_w, b._draw_z, b._draw_base_y, b._draw_top_y])
	return PackedFloat32Array()

## Свободно ли место под постройку id с габаритом size в точке (x, z)
func build_spot_free(x: float, z: float, id: String, size: Vector3) -> bool:
	build_block_reason = ""
	build_block_with = null
	if not _Opt.build_no_overlap:
		return true
	var gap: float = BUILD_DENSE_GAP_M if _Opt.build_dense else _Opt.build_gap_m
	var m: PackedFloat32Array = build_draw_metrics(id, size)
	var a: Array = _bld_boxes(x, z, get_terrain_height(x, z), size, m)
	var fa: Rect2 = (a[0] as Rect2).grow(gap * 0.5)
	var sa: Rect2 = a[1]
	for n in get_tree().get_nodes_in_group("all_buildings"):
		if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		var b := n as Building
		if b == null or b._dead or not b.is_inside_tree():
			continue
		var bp: Vector3 = b.global_position
		var bm: PackedFloat32Array = _bld_metrics_of(b)
		var c: Array = _bld_boxes(bp.x, bp.z, bp.y, b.build_size, bm)
		if fa.intersects((c[0] as Rect2).grow(gap * 0.5)):
			build_block_reason = "footprint"
			build_block_with = b
			return false
		if not _Opt.build_screen_overlap or m.is_empty() or bm.is_empty():
			continue
		var sc: Rect2 = c[1]
		# По x — с зазором, по экранной вертикали — с допуском (касание крыши о подошву)
		var ox: float = minf(sa.end.x, sc.end.x) - maxf(sa.position.x, sc.position.x)
		var ov: float = minf(sa.end.y, sc.end.y) - maxf(sa.position.y, sc.position.y)
		# Плотная застройка (ТЗ 24.11.2026, п. 3, build_dense): крыше переднего
		# дома разрешено лечь на нижнюю часть заднего (как в любой изометрии),
		# запрещено — закрыть его больше чем на BUILD_DENSE_FRAC высоты
		var tol: float = BUILD_SCREEN_TOL_M
		if _Opt.build_dense:
			tol = maxf(tol, BUILD_DENSE_FRAC * minf(sa.size.y, sc.size.y))
		if ox > -gap and ov > tol:
			build_block_reason = "screen"
			build_block_with = b
			return false
	return true

## ── ГРУНТ ПОД ФУНДАМЕНТОМ (ТЗ 09.12.2026, п. 8, ручка build_ground_check) ──
## Скриншот владельца: недострой 1 % на каменном плато своей карты, рабочие
## стоят внизу. Проверки грунта не было вовсе — ни воды, ни скалы. Теперь:
## пять точек основания (центр и углы на 0.4 размера) — не вода и не скала, и
## центр лежит в той же компоненте связности сетки навигации, что хотя бы один
## свой рабочий или постройка (плато без спуска — другая компонента)
var build_ground_rejects: int = 0
var _bg_comps: Dictionary = {}
var _bg_comps_ms: int = -100000
## Те же компоненты для ИИ-сторон (ТЗ 10.12.2026, п. 3): фракция -> [мс, {comp: true}]
var _bg_comps_f: Dictionary = {}

## faction — чья стройка (ТЗ 10.12.2026, п. 3: красный закладывал фундамент на
## плато своей карты, его рабочие стояли у подножия). Игроку — прежний путь
func build_ground_ok(x: float, z: float, size: Vector3, faction: int = Constants.FACTION_PLAYER) -> bool:
	if not _Opt.build_ground_check or not GameManager.world_bounds_enabled:
		return true
	var hx: float = size.x * 0.4
	var hz: float = size.z * 0.4
	# Вода — под любой точкой основания. Скала своей карты — под центром или под тремя из
	# четырёх углов: крутой склон холма, задетый одним углом, — не «гора, куда
	# не дойти» (маска крутизны есть и на обычной карте, qa_build_place A)
	var cliff_corners: int = 0
	var k: int = 0
	for p in [Vector2(x, z), Vector2(x - hx, z - hz), Vector2(x + hx, z - hz),
			Vector2(x - hx, z + hz), Vector2(x + hx, z + hz)]:
		var v: Vector2 = p
		if GameManager.is_water(v.x, v.y):
			build_block_reason = "water"
			return false
		# ПОЙМА СВОЕЙ КАРТЫ (ТЗ 15.12.2026, п. 2): сейчас сухая, но паводок/шлюз
		# её зальёт — ферма, загон или дом оказались бы в воде
		if _CMap.on and _CMap.zone_at(v.x, v.y) != 0:
			build_block_reason = "flood"
			return false
		# Скала — только на своей карте (клетки «гора»): на генерированной маска
		# крутизны ловит откосы у реки, где строить всегда было можно
		if _CMap.on and GameManager.is_cliff(v.x, v.y):
			if k == 0:
				build_block_reason = "cliff"
				return false
			cliff_corners += 1
		k += 1
	if cliff_corners >= 3:
		build_block_reason = "cliff"
		return false
	if not GameManager.nav_on():
		return true
	var comp: int = GameManager.army.nav_comp_at(x, z, 3)
	# 0 — рядом нет свободной клетки сетки: обычно ЛЕС (клетка леса непроходима
	# для шага, но постройку в лесу ставить можно). Судить не о чем — пускаем;
	# скалу и воду уже отсекли проверки выше
	if comp == 0:
		return true
	var now: int = Time.get_ticks_msec()
	if faction != Constants.FACTION_PLAYER:
		var rec: Variant = _bg_comps_f.get(faction)
		if rec == null or now - int((rec as Array)[0]) > 1000:
			var cs: Dictionary = {}
			for n in get_tree().get_nodes_in_group(Constants.unit_group(faction)):
				var u2 := n as Node3D
				if u2 == null or not (n is Worker):
					continue
				cs[GameManager.army.nav_comp_at(u2.position.x, u2.position.z, 3)] = true
			for n in get_tree().get_nodes_in_group(Constants.building_group(faction)):
				var b2 := n as Node3D
				# Недострой не в счёт: сам он мог встать на недостижимое плато
				if b2 != null and not n.is_in_group("construction_sites"):
					cs[GameManager.army.nav_comp_at(b2.position.x, b2.position.z, 4)] = true
			cs.erase(0)
			rec = [now, cs]
			_bg_comps_f[faction] = rec
		var cf: Dictionary = (rec as Array)[1]
		if cf.is_empty() or cf.has(comp):
			return true
		build_block_reason = "unreachable"
		return false
	if now - _bg_comps_ms > 1000:
		_bg_comps_ms = now
		_bg_comps.clear()
		for n in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
			var u := n as Node3D
			if u == null or not (n is Worker):
				continue
			_bg_comps[GameManager.army.nav_comp_at(u.position.x, u.position.z, 3)] = true
		for n in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
			var b := n as Node3D
			if b != null:
				_bg_comps[GameManager.army.nav_comp_at(b.position.x, b.position.z, 4)] = true
		_bg_comps.erase(0)
	if _bg_comps.is_empty() or _bg_comps.has(comp):
		return true
	build_block_reason = "unreachable"
	return false

## Знак запрета над фантомом: виден, пока ставить нельзя
func _ghost_forbid(on: bool) -> void:
	if _ghost == null:
		return
	var s := _ghost.get_node_or_null("GhostForbid") as Sprite3D
	if s == null:
		if not on:
			return
		s = Sprite3D.new()
		s.name = "GhostForbid"
		s.texture = HUD._forbid_texture()
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.no_depth_test = true
		s.render_priority = 10
		s.pixel_size = maxf(_placing_size.x, 2.0) * 0.6 / 16.0
		s.position.y = maxf(_placing_size.y, 2.0) + 1.0
		# Гладкий, меньший и опущенный на сам рисунок (ТЗ 17.12.2026,
		# forbid_sign_smooth): знак 16 px, растянутый на полздания, шёл
		# лесенкой и висел над фантомом
		if _Opt.forbid_sign_smooth:
			s.texture = forbid_sign_texture()
			s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			s.pixel_size = maxf(_placing_size.x, 2.0) * 0.6 * FORBID_SIGN_SCALE / float(FORBID_SIGN_PX)
			s.position.y = maxf(_placing_size.y, 2.0) * FORBID_SIGN_Y
		_ghost.add_child(s)
	s.visible = on

## Гладкий запрещающий знак: кольцо с косой чертой, сглаженные кромки
## (покрытие считается по расстоянию до кромки), тёмная обводка
const FORBID_SIGN_PX := 128
const FORBID_SIGN_SCALE := 0.6
const FORBID_SIGN_Y := 0.95
static var _forbid_sign_tex: ImageTexture = null

static func forbid_sign_texture() -> Texture2D:
	if _forbid_sign_tex != null:
		return _forbid_sign_tex
	var n: int = FORBID_SIGN_PX
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var red := Color(0.90, 0.14, 0.12)
	var dark := Color(0.20, 0.03, 0.03)
	var c: float = float(n) * 0.5 - 0.5
	var r_out: float = float(n) * 0.44
	var r_in: float = float(n) * 0.33
	var bar: float = float(n) * 0.055
	var edge: float = float(n) * 0.022
	for y in range(n):
		for x in range(n):
			var dx: float = float(x) - c
			var dy: float = float(y) - c
			var r: float = sqrt(dx * dx + dy * dy)
			# Знаковое расстояние до красной фигуры (< 0 — внутри): кольцо ∪ черта
			var ring: float = maxf(r - r_out, r_in - r)
			var diag: float = maxf(absf(dx - dy) * 0.70710678 - bar, r - r_out)
			var sd: float = minf(ring, diag)
			var a_red: float = clampf(0.5 - sd, 0.0, 1.0)
			var a_all: float = clampf(0.5 - (sd - edge), 0.0, 1.0)
			if a_all <= 0.0:
				continue
			var col: Color = dark.lerp(red, a_red)
			col.a = a_all
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	_forbid_sign_tex = ImageTexture.create_from_image(img)
	return _forbid_sign_tex

## [основание (x, z) Rect2, рисунок на экране (x, v = y − z) Rect2]
static func _bld_boxes(x: float, z: float, y: float, size: Vector3, m: PackedFloat32Array) -> Array:
	var hx: float = size.x * 0.5
	var hz: float = size.z * 0.5
	var x0: float = x - hx
	var x1: float = x + hx
	var z1: float = z + hz
	var scr := Rect2()
	if not m.is_empty():
		x0 = minf(x0, x + m[0] - m[1])
		x1 = maxf(x1, x + m[0] + m[1])
		z1 = maxf(z1, z + m[2] - m[3])
		var z0p: float = z + m[2]
		scr = Rect2(x + m[0] - m[1], y + m[3] - z0p, m[1] * 2.0, m[4] - m[3])
	return [Rect2(x0, z - hz, x1 - x0, z1 - (z - hz)), scr]

func _try_place_castle(screen_pos: Vector2) -> void:
	if _camera == null:
		return
	var from := _camera.project_ray_origin(screen_pos)
	var dir  := _camera.project_ray_normal(screen_pos)
	if abs(dir.y) < 0.001:
		return
	var world_pos := ray_ground(from, dir)
	# ── ЗАМОК ЗАЖИМАЕТСЯ ТЕМ ЖЕ КРАЕМ, ЧТО И ЛЮБАЯ ДРУГАЯ ПОСТРОЙКА ─────────
	# Здесь стоял GameManager.clamp_to_map, а он держит предел ХОДЬБЫ БОЙЦА
	# (map_lim = MAP_HALF − MAP_EDGE_MARGIN). У построек край свой и ближе к
	# центру (MAP_CLAMP = MAP_HALF − 5), и клик далеко за краем ставил замок
	# на 223.5 м при строительном пределе 220 — то есть крайняя стена уезжала
	# в черноту. Поймал qa_world3 С10 («далеко за краем → МИМО»)
	world_pos.x = clampf(world_pos.x, -MAP_CLAMP_X, MAP_CLAMP_X)
	world_pos.z = clampf(world_pos.z, -MAP_CLAMP_Z, MAP_CLAMP_Z)
	world_pos.y   = get_terrain_height(world_pos.x, world_pos.z)
	# В ТУМАН СТАВИТЬ НЕЛЬЗЯ — то же правило, что у остальных построек
	if not can_build_at(world_pos.x, world_pos.z):
		hud.show_notice("Здесь туман войны — место не разведано!")
		return
	if not build_ground_ok(world_pos.x, world_pos.z, _placing_size):
		build_ground_rejects += 1
		hud.show_notice("Здесь строить нельзя — вода или недоступная гора")
		return

	if _ghost:
		_ghost.queue_free(); _ghost = null

	_castle_placed = true
	_placing_refund = {}
	# Точку замка выбирает игрок и может ткнуть прямо в рощу или в кучу камней.
	# Расчищаем пятно под здание: генератор про этот клик ничего не знал
	_clear_area_of_resources(world_pos, 7.5)
	_reserve(world_pos, BASE_CLEAR_RADIUS)
	# ЗАМОК СНАЧАЛА СТРОИТСЯ. Вместо готовой крепости на карту встаёт
	# стройплощадка с картинкой Castle_Construction, и уже она через
	# CASTLE_BUILD_SEC подменяет себя настоящим Замком (см. ConstructionSite).
	# Бригада ей не нужна (self_building): рабочих на карте ещё нет, их спавнит
	# сам старт партии, и требуй стройка людей — партия не началась бы вовсе
	var site = _CSite.new()
	site.faction     = Constants.FACTION_PLAYER
	site.target_id   = "castle"
	site.target_name = "Замок"
	site.build_size  = _UCfg.building_size("castle")
	site.build_time  = maxf(_UCfg.building_stat("castle", "build_time", 0.0),
		_UCfg.CASTLE_BUILD_SEC)
	site.self_building = true
	_world.add_child(site)
	site.global_position = world_pos
	site.built.connect(_on_castle_built)

	_phase = _play_phase()
	hud.hide_placement_hint()
	_hide_start_zone()

	# Переместить камеру к стройке, чтобы игрок видел, что происходит
	focus_camera_on(world_pos)

	if selection_manager:
		selection_manager._clear_selection()
		selection_manager._select(site)
		# ТИХО: игрок не кликал по площадке, её выбрала игра. Звук выделения
		# здесь читался как «щелчок из ниоткуда» при закладке крепости
		GameManager.on_selection_changed(selection_manager.selected_units, true)

	# ── БРИГАДУ НЕ РОЖДАЕМ ЗАНОВО, А СТАВИМ НА СТРОЙКУ ТУ, ЧТО ЕСТЬ ────────
	# До заказа 10.09.2026 партия начиналась ФАНТОМОМ ЗАМКА, и бригаду выдавал
	# именно этот путь — постановка первой крепости. Теперь пятеро выходят
	# сразу, в start_game(), а крепость игрок закладывает кнопкой рабочего, — и
	# прежний вызов оказался ВТОРЫМ: на карте было ДЕСЯТЬ рабочих вместо пяти,
	# из них пять взявшихся из ниоткуда и не считанных лимитом населения
	# (поймал qa_world3 С8: «рабочих 10, дальний 14.3 м»).
	#
	# ПРОСТО СНЯТЬ ВЫЗОВ НЕЛЬЗЯ: вместе с рождением он делал ВТОРУЮ вещь —
	# отправлял бригаду СТРОИТЬ ЗАМОК, и без неё пятеро продолжали рубить лес,
	# пока крепость поднималась сама (поймал qa_fog E4-E6). Это отдельное
	# свойство, и заказ его не отменял. Поэтому здесь теперь ровно оно:
	# существующая бригада получает приказ на стройку, а рождение остаётся
	# запасной дорогой для случая, когда рабочих у игрока нет вовсе
	# (стенды, ставящие замок первым действием, и загрузка старых слепков)
	_crew_to_first_castle(world_pos, site)

## Кого отправить на первую крепость. Если бригада ещё жива — ЕЁ; если у
## игрока рабочих нет вовсе — рождаем стартовую пятёрку, как раньше
func _crew_to_first_castle(origin: Vector3, site: Node3D) -> void:
	# ── ТОЛЬКО ПЕРВАЯ КРЕПОСТЬ, И ЭТО ВАЖНО ────────────────────────────────
	# Механизм постановки замка фантомом работает и для второй, и для третьей
	# крепости. Снимать с добычи пятерых рабочих КАЖДЫЙ раз нельзя: игрок,
	# закладывающий второй замок на другом конце карты, лишался бы бригады у
	# первого. Признак — живая крепость у игрока уже есть
	for b in get_tree().get_nodes_in_group(Constants.building_group(
			Constants.FACTION_PLAYER)):
		if b == null or not is_instance_valid(b):
			continue
		var c := b as Castle
		if c != null and not c.is_dead() and c.is_stronghold():
			return
	var crew: Array = _living_workers(Constants.FACTION_PLAYER,
		start_worker_count())
	if crew.is_empty():
		_spawn_starting_workers(origin, site)
		return
	# Список бригады переписывается на найденных: по нему _on_castle_built
	# разошлёт их по ресурсам, когда крепость встанет
	_start_crew = crew
	if site == null or not is_instance_valid(site):
		return
	for w in crew:
		if w != null and is_instance_valid(w) and w.has_method("command_build"):
			w.command_build(site)

## До limit живых рабочих стороны. Живых считаем проверкой is_dead(), а не
## размером группы: павший уходит из неё лишь в конце кадра
func _living_workers(faction: int, limit: int) -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(faction)):
		if u == null or not is_instance_valid(u):
			continue
		var w := u as Worker
		if w == null or w.is_dead():
			continue
		out.append(w)
		if out.size() >= limit:
			break
	return out

## Замок достроился: выделяем его вместо исчезнувшей площадки, иначе игрок
## остаётся с пустой панелью команд и без кнопок найма.
## И ТОЛЬКО ТЕПЕРЬ бригада расходится по ресурсам — до этого она строила
func _on_castle_built(made) -> void:
	if made == null or not is_instance_valid(made):
		return
	if selection_manager:
		selection_manager._clear_selection()
		selection_manager._select(made)
		# ТИХО по той же причине: замок достроился сам, клика не было
		GameManager.on_selection_changed(selection_manager.selected_units, true)
	_send_starting_workers_to_resources(made.global_position)

# ─────────────────────────────────────────────────────────────────────────────
# СТАРТОВАЯ БРИГАДА
#
# Рабочие появляются вместе с ФУНДАМЕНТОМ замка и первым делом СТРОЯТ ЕГО, а не
# разбегаются по жилам. Раньше стройка была self_building (сама себя копила,
# рабочие сразу уходили добывать) — со стороны это выглядело так, будто замок
# растёт сам по себе, пока бригада занимается чем-то другим.
#
# self_building у площадки ОСТАВЛЕН как страховка: если бригаду перебьют или
# игрок уведёт её приказом, стройка всё равно доползёт до конца и партия не
# встанет намертво. Пока рабочие на месте, ветка self_building не работает
# вовсе — ConstructionSite использует её только при builder_count() == 0.
# ─────────────────────────────────────────────────────────────────────────────

## Сколько рабочих даётся на старте и в каком порядке они потом расходятся по
## ресурсам. Длина массива И ЕСТЬ число рабочих — менять здесь, а не в range()
## ПЯТЬ РАБОЧИХ И НИ ОДНОЙ КРЕПОСТИ (заказ владельца 10.09.2026): партия
## открывается бригадой в чистом поле, замок ставит сам игрок кнопкой рабочего
const START_WORKER_RESOURCES := [
	Constants.RESOURCE_WOOD,
	Constants.RESOURCE_WOOD,
	Constants.RESOURCE_STONE,
	Constants.RESOURCE_GOLD,
	Constants.RESOURCE_WOOD,
]

## Стартовая бригада, пока строит замок. Список нужен, чтобы по готовности
## разослать ИМЕННО ЕЁ, а не всех рабочих на карте: к тому моменту замок мог
## успеть нанять ещё людей, и у них свои дела
var _start_crew: Array = []

## Сколько рабочих в стартовой бригаде игрока: 15 по ручке start_workers_15
## (unit_stats_config.PLAYER_START_WORKERS), иначе — по списку ресурсов (5).
## Ресурсы раздаются по START_WORKER_RESOURCES по кругу
func start_worker_count() -> int:
	if _Opt.start_workers_15:
		return maxi(_UCfg.PLAYER_START_WORKERS, 1)
	return START_WORKER_RESOURCES.size()

func _spawn_starting_workers(origin: Vector3, site: Node3D = null) -> void:
	_start_crew.clear()
	var n: int = start_worker_count()
	# Пятнадцать в одно кольцо 3.5 м стоят плечом к плечу — кольца по 8
	const RING_N := 8
	for i in range(n):
		var ring: int = i / RING_N
		var in_ring: int = mini(n - ring * RING_N, RING_N)
		var angle  := TAU * (float(i % RING_N) + 0.5 * float(ring)) / float(in_ring)
		var rad: float = 3.5 + 2.0 * float(ring)
		var offset := Vector3(cos(angle) * rad, 0.0, sin(angle) * rad)
		var w      := Worker.new()
		w.faction  = Constants.FACTION_PLAYER
		_world.add_child(w)
		# Высота — по земле с первого кадра (ТЗ 16.12.2026, п. 1): якорь базы
		# несёт y = 0, а старт своей карты бывает на подъёме — бригада стояла
		# «по шею в земле», пока первый приказ не пересчитывал высоту шагом
		var wp: Vector3 = origin + offset
		wp.y = get_terrain_height(wp.x, wp.z)
		w.global_position = wp
		# ОДИН РАБОЧИЙ = ОДИН ОТРЯД. Правило «игра оперирует только отрядами»
		# распространяется и на рабочих: иначе их нельзя было бы ни выделить,
		# ни посчитать в панели типов
		GameManager.add_to_squad(GameManager.new_squad(w.faction, "worker"), w)
		_start_crew.append(w)
		if site != null and is_instance_valid(site):
			w.command_build(site)
		elif GameManager.castle_count(Constants.FACTION_PLAYER) > 0:
			# Замок уже стоит готовым (так делают стенды): сразу на ресурсы
			_send_worker_to_resource(w, int(START_WORKER_RESOURCES[i % START_WORKER_RESOURCES.size()]))
		# ── КРЕПОСТИ НЕТ — БРИГАДА СТОИТ И ЖДЁТ (спринт 19, письмо 9) ──────
		# Партия открывается пятью рабочими в чистом поле, и они тут же
		# разбегались по лесу и руде без единого приказа. Заказ владельца:
		# на старте авто-сбора нет, рабочие ждут закладки крепости и приказов
		# игрока; по ресурсам их разошлёт _on_castle_built

## Замок готов — бригада возвращается к обычной работе. Порядок ресурсов тот
## же, что и раньше: двое на лес, один на камень, один на золото
func _send_starting_workers_to_resources(origin: Vector3) -> void:
	for i in range(_start_crew.size()):
		var w = _start_crew[i]
		if w == null or not is_instance_valid(w) or w.is_dead():
			continue
		_send_worker_to_resource(w, int(START_WORKER_RESOURCES[i % START_WORKER_RESOURCES.size()]))
	_start_crew.clear()

func _send_worker_to_resource(w, res_type: int) -> void:
	if w == null or not is_instance_valid(w):
		return
	var target := find_nearest_resource(w.global_position, res_type)
	if target == null:
		target = find_nearest_resource(w.global_position, Constants.RESOURCE_WOOD)
	if target:
		w.command_gather(target)

# ─────────────────────────────────────────────────────────────────────────────
# PROCESS / AI
# ─────────────────────────────────────────────────────────────────────────────

## Под курсором ресурс? Тогда показываем курсор №2 (рука/добыча).
## Опрос идёт РАЗ В CURSOR_POLL секунд, а не каждый кадр: разбор клика гоняет
## лучи по физике, и делать это 60 раз в секунду ради вида курсора незачем
const CURSOR_POLL := 0.08
var _cursor_timer: float = 0.0
var _cursor_on_res: bool = false
## Вид текущего курсора (CursorArt.*); −1 — пересоздать при следующем опросе
var _cursor_kind: int = -1
## Палец над интерфейсом поверх мечей [A] (см. _update_hover_cursor)
var _ui_finger: bool = false
## Цель под курсором, по которой стоит прицел (_update_enemy_hover): боец или
## постройка; по ней считается досягаемость для оперения стрелы
var _hover_aim: Node3D = null
const _CursorArt := preload("res://scripts/CursorArt.gd")

## Овцеферма под курсором при пустом выделении мягко светлеет (ТЗ 31.10.2026)
var _glow_pen: Building = null

func _update_pen_glow(mouse: Vector2) -> void:
	var pen: Building = null
	# Письмо 12.11.2026: рабочим над овцой/овцефермой загон с овцами тоже
	# светлеет (весь квадрат ограды), не только при пустом выделении
	if selection_manager.selected_units.is_empty() 			or (_Opt.cleaver_cursor and selection_manager.selection_has_worker()):
		pen = selection_manager.hover_pen(mouse)
		# ТЗ 24.11.2026, п. 7: без выделения светлеет ЛЮБОЕ здание под курсором
		if pen == null and _Opt.bld_finger_all and selection_manager.selected_units.is_empty():
			pen = selection_manager.hover_building(mouse)
	if pen == _glow_pen:
		return
	if _glow_pen != null and is_instance_valid(_glow_pen):
		_glow_pen.set_hover_glow(false)
	_glow_pen = pen
	if pen != null:
		pen.set_hover_glow(true)
	_pen_ring(pen)

## БЕЛАЯ ОБВОДКА ОВЦЕФЕРМЫ ПОД КУРСОРОМ (ТЗ 14.11.2026, п. 8, ручка
## pen_click_ack): тот же шейдер, что у кольца дерева, — овал по ограде
var _pen_hl: MeshInstance3D = null

func _pen_ring(pen: Building) -> void:
	if pen == null or not is_instance_valid(pen) or not _Opt.pen_click_ack or not _Opt.pen_hover_ring:
		if _pen_hl != null and is_instance_valid(_pen_hl):
			_pen_hl.visible = false
		return
	if _pen_hl == null or not is_instance_valid(_pen_hl):
		var quad := QuadMesh.new()
		quad.size = Vector2(1.0, 1.0)
		var m := ShaderMaterial.new()
		m.shader = _RES_HL_SHADER
		m.set_shader_parameter("tint", HOVER_RES_COLOR)
		quad.material = m
		_pen_hl = MeshInstance3D.new()
		_pen_hl.name = "PenHoverHighlight"
		_pen_hl.mesh = quad
		_pen_hl.rotation.x = -PI * 0.5
		_pen_hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(_world if _world != null else self).add_child(_pen_hl)
	var half := Vector2(pen.build_size.x * 0.5 + 0.6, pen.build_size.z * 0.5 + 0.6)
	var mat := (_pen_hl.mesh as QuadMesh).material as ShaderMaterial
	mat.set_shader_parameter("half_size", half)
	mat.set_shader_parameter("ring_width", HOVER_RING_W)
	var c: Vector3 = pen.global_position
	_pen_hl.global_position = Vector3(c.x, get_terrain_height(c.x, c.z) + HOVER_LIFT, c.z)
	_pen_hl.scale = Vector3(half.x * 2.0, half.y * 2.0, 1.0)
	_pen_hl.visible = true

func _update_hover_cursor(delta: float) -> void:
	_cursor_timer -= delta
	# ── СТРЕЛА БЕЗ ЗАДЕРЖКИ (ТЗ 29.10.2026, п. 2) ─────────────────────────
	# Пока курсор — стрела (цвет оперения отвечает на «достанут ли»), опрос
	# идёт каждый кадр: за 80 мс курсор пересекал радиус и ещё несколько
	# кадров показывал прежний цвет. Прочие виды — прежний опрос CURSOR_POLL
	var arrow_live: bool = _cursor_kind == _CursorArt.ARROW or _cursor_kind == _CursorArt.ARROW_FAR \
		or (selection_manager != null and selection_manager.swords_cursor_on \
			and selection_manager._swords_ranged)
	if _cursor_timer > 0.0 and not arrow_live:
		return
	_cursor_timer = CURSOR_POLL
	if selection_manager == null or _camera == null:
		return
	# КУРСОР СБОРА — ТОЛЬКО КОГДА КЛИК ДЕЙСТВИТЕЛЬНО СОБЕРЁТ РЕСУРС.
	# Дерево является целью лишь для рабочего (см. SelectionManager.selection_has_worker):
	# у отряда солдат ПКМ по лесу проходит сквозь него на землю, и обещать рукой
	# «здесь можно рубить» там нельзя — курсор врал бы про то, что произойдёт
	# ЕДИНСТВЕННЫЙ ИСТОЧНИК ОТВЕТА — тот же, которым воспользуется правая кнопка
	# (см. SelectionManager.resource_under_cursor). Здесь стоял отдельный _pick_at
	# со СВОЕЙ маской, в которой LAYER_RESOURCES был всегда: курсор обещал сбор
	# и тогда, когда клик его не отдал бы. Заодно тот разбор ничего не знал про
	# рабочих и про интерфейс
	var mouse := get_viewport().get_mouse_position()
	var hovered: ResourceNode = selection_manager.resource_under_cursor(mouse)
	_update_hover_highlight(hovered)
	_update_pen_glow(mouse)
	var aiming: bool = _update_enemy_hover(mouse, hovered != null)
	# ── ВИД КУРСОРА (ТЗ 14.10.2026, п. 4) ──────────────────────────────────
	# Жила под рукой — «рука» сбора; иначе разбор того, что сделает ПКМ:
	# дверь/запрет у укрепления, молоток у стройки и раненой постройки, рука у
	# загона; прицел на чужом отряде/здании — острие меча вниз
	var kind: int = _CursorArt.NONE
	if hovered != null:
		# ТЗ 20.10.2026, блок 6: инструмент по ресурсу — топор у дерева,
		# кирка у камня и золота, нож у мяса
		match int(hovered.resource_type):
			Constants.RESOURCE_WOOD: kind = _CursorArt.AXE
			Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD: kind = _CursorArt.PICKAXE
			Constants.RESOURCE_FOOD: kind = _CursorArt.CLEAVER if _Opt.cleaver_cursor else _CursorArt.KNIFE
			_: kind = _CursorArt.HAND
		# Дороги к жиле нет ни у одного выделенного рабочего — запрет (ТЗ 17.12.2026)
		if selection_manager.gather_unreachable_for_selection(hovered):
			kind = _CursorArt.FORBID
	else:
		kind = selection_manager.hover_cursor_kind(mouse)
		if kind == _CursorArt.NONE and aiming:
			# Только стрелки (лучники, башня с гарнизоном) — стрела; пехота
			# и смешанное выделение — меч (ТЗ 24.10.2026, второе письмо)
			var ranged: bool = selection_manager.selection_ranged_only()
			kind = _arrow_kind_for(mouse, true) if ranged else _CursorArt.SWORD
		elif kind == _CursorArt.NONE and selection_manager.selection_towers_only() \
				and (_Opt.tower_aim_cursor or selection_manager.selection_has_fire_forts()):
			# ТЗ 15.11.2026, п. 4: выбрана башня — прицел СРАЗУ и всюду; цвет
			# оперения — досягаемость (пустая башня не достаёт никуда — красное)
			# Выделены одни башни со стрелками: ПКМ по земле — огонь по врагу
			# у точки (SelectionManager.TOWER_POINT_PICK_R), курсор — стрела
			# всюду, не только над чужим (ТЗ 25.10.2026, третье письмо, п. 1)
			kind = _arrow_kind_for(mouse, false)
	# ── НАД ИНТЕРФЕЙСОМ — ПАЛЕЦ, А НЕ БОЕВОЙ КУРСОР (ТЗ 26.10.2026, блок 4) ─
	# Боевой вид подменяет роль CURSOR_ARROW, а её показывают и панели, и
	# меню, и всё, что не кнопка: стрела лучников висела над интерфейсом. В
	# режиме [A] мечи стоят ещё и на роли POINTING_HAND — то есть и над
	# кнопками. Над любым контролом, принимающим мышь, — перчатка-указатель
	# (Cursor_02), над полем — снова боевой вид. Опрос тот же, раз в CURSOR_POLL
	var over_ui: bool = _Opt.ui_finger_cursor and get_viewport().gui_get_hovered_control() != null
	# Режим [A]: курсор — скрещённые мечи, его ведёт SelectionManager
	if selection_manager.swords_cursor_on:
		if over_ui and not _ui_finger:
			_ui_finger = true
			var hand := _UIAssets.cursor(2)
			if hand != null:
				Input.set_custom_mouse_cursor(hand, Input.CURSOR_ARROW, _UIAssets.cursor_hotspot(2))
				Input.set_custom_mouse_cursor(hand, Input.CURSOR_POINTING_HAND, _UIAssets.cursor_hotspot(2))
		elif not over_ui and _ui_finger:
			_ui_finger = false
			selection_manager._apply_attack_cursor(true)
		elif not over_ui:
			selection_manager.refresh_attack_cursor()
			# Скрещённые стрелы [A]: красное оперение и крестик, если цель
			# под курсором не достать (без цели — зелёные: [A] идёт к точке)
			if selection_manager.attack_cursor_ranged():
				var far_x: bool = aiming and _arrow_kind_for(mouse, true) == _CursorArt.ARROW_FAR
				selection_manager.set_attack_arrows_kind(
					_CursorArt.ARROWS_X_FAR if far_x else _CursorArt.ARROWS_X)
		return
	_ui_finger = false
	if over_ui:
		kind = _CursorArt.HAND
	_cursor_on_res = kind != _CursorArt.NONE
	if kind == _cursor_kind:
		return
	_cursor_kind = kind
	# Меняем ИМЕННО стрелку: у Godot нет «текущего» курсора, форма выбирается
	# по состоянию, и подменять надо ту же роль, что стоит по умолчанию
	if kind == _CursorArt.NONE or kind == _CursorArt.HAND:
		var idx: int = 2 if kind == _CursorArt.HAND else 1
		var tex := _UIAssets.cursor(idx)
		if tex != null:
			Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW,
				_UIAssets.cursor_hotspot(idx))
		return
	var ct: Texture2D = _CursorArt.texture(kind)
	if ct != null:
		Input.set_custom_mouse_cursor(ct, Input.CURSOR_ARROW, _CursorArt.hotspot(kind))

# ═════════════════════════════════════════════════════════════════════════════
# ЗЕЛЁНАЯ ПОДСВЕТКА ЦЕЛИ СБОРА
# ═════════════════════════════════════════════════════════════════════════════
# Под комлем дерева — КОЛЬЦО, под кучей руды — ОВАЛ НА ВСЮ КУЧУ. Разная форма
# здесь не украшение, а честный ответ на разный приказ: дерево рубят поштучно
# (кликнул в этот ствол — рубишь этот ствол), а руду разрабатывают кучей
# (кликнул в самородок — бригада сядет на всё месторождение и будет брать
# соседние куски сама, см. Worker._auto_find_resource). Подсветка обязана
# показывать НАСТОЯЩУЮ область действия приказа, иначе она врёт.
#
# УЗЕЛ ОДИН НА ВСЮ ИГРУ. Под курсором всегда ровно одна цель, поэтому заводить
# по декали на жилу (сотни узлов на карте) незачем — хватает единственного
# квада, который переезжает и меняет размер. Ноль стоимости, когда ничего не
# подсвечено: узел просто невидим.
# ═════════════════════════════════════════════════════════════════════════════
# КРАСНЫЕ КОЛЬЦА ПРИЦЕЛА НА ЧУЖОМ ОТРЯДЕ
# ═════════════════════════════════════════════════════════════════════════════
# Ровно та же обратная связь, что жёлтые кольца под своими: наведясь на чужой
# строй, игрок видит, КОГО именно накроет приказ — весь отряд, а не того
# человечка, в которого он попал курсором.
#
# Условие «есть кому атаковать» обязательно: артель рабочих, наведённая на
# копейщиков, не должна обещать бой, которого не будет (у рабочего
# attack_damage = 0, и приказ атаки для него — самоубийство, см.
# SelectionManager._selection_can_attack).
#
# Опрос тот же самый, что у подсветки жил (CURSOR_POLL, 12 раз в секунду), а не
# отдельный: оба ответа нужны в один и тот же момент и оба стоят одного луча
## true — под курсором цель атаки (курсор «меч вниз», ТЗ 14.10.2026, п. 4)
func _update_enemy_hover(mouse: Vector2, on_resource: bool) -> bool:
	if GameManager.sel_decals == null:
		return false
	# Курсор уже занят жилой — прицел не рисуем: два разных обещания под одним
	# курсором противоречили бы друг другу
	if on_resource or selection_manager == null:
		GameManager.sel_decals.clear_hover()
		return false
	# ── ВЫДАЧА ЗНАМЕНИ ВЗВЕДЕНА (письмо 12.11.2026, вечер, п. 4): в свалке
	# ПКМ «выдавал не туда» — обводим ВЕСЬ свой отряд, который получит знамя
	# этим кликом (тот же разбор, что у ПКМ в SelectionManager._unhandled_input)
	if GameManager.relic_mgr().armed:
		var rt = selection_manager._pick_at(mouse, Constants.LAYER_UNITS)["target"]
		var mates: Array = []
		if _Opt.relic_hover_wide:
			rt = selection_manager._relic_member(selection_manager.relic_squad_at(mouse))
		if rt != null and is_instance_valid(rt) and rt is Unit:
			var ru := rt as Unit
			if not ru.is_dead() and ru.faction == Constants.FACTION_PLAYER and ru.squad_id > 0 \
					and GameManager.squads.has(ru.squad_id):
				for m in (GameManager.squads[ru.squad_id]["members"] as Array):
					if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
						mates.append(m)
		if mates.is_empty():
			GameManager.sel_decals.clear_hover()
		else:
			GameManager.sel_decals.set_hover_units(mates, world_root())
		_hover_aim = null
		return false
	# Своё укрепление со стрелками на крыше — тоже стрелок (ТЗ 25.10.2026,
	# третье письмо, п. 1): без этого с выделенной башней прицела не было вовсе
	if not selection_manager._selection_can_attack() \
			and not selection_manager.selection_has_fire_forts():
		GameManager.sel_decals.clear_hover()
		return false
	var foes: Array = selection_manager.enemy_squad_under_cursor(mouse)
	# Ничейный рудник рабочими — не цель, а «занять» (ТЗ 09.12.2026, п. 3)
	if not foes.is_empty() and _Opt.mine_worker_claim 			and selection_manager._neutral_mine_for_workers(foes[0]):
		foes = []
	# Только укрепления, враг за радиусом огня — клик поставит точку сбора
	# (ТЗ 18.12.2026, fort_fire_in_range): прицел не обещаем
	if not foes.is_empty() and _Opt.fort_fire_in_range \
			and not selection_manager._selection_can_attack():
		var f0: Node3D = foes[0] as Node3D
		if f0 != null and not selection_manager.selection_reaches(f0, f0.global_position):
			foes = []
	if foes.is_empty():
		GameManager.sel_decals.clear_hover()
		_hover_aim = null
		return false
	GameManager.sel_decals.set_hover_units(foes, world_root())
	_hover_aim = foes[0] as Node3D
	return true

## Вид курсора-стрелы по досягаемости (ТЗ 27.10.2026, UI/UX, п. 2): ARROW —
## зелёное оперение, выделенные стрелки/башни достают до цели под курсором
## (или до точки земли, когда прицела нет — башни по земле); ARROW_FAR —
## красное, цель за дальностью. Считается при каждом опросе CURSOR_POLL
## (80 мс), поэтому цвет меняется сразу, как курсор пересёк радиус
func _arrow_kind_for(mouse: Vector2, aiming: bool) -> int:
	if not _Opt.arrow_reach_tint:
		return _CursorArt.ARROW
	var aim: Node3D = _hover_aim if aiming and _hover_aim != null and is_instance_valid(_hover_aim) else null
	var pt: Vector3 = aim.global_position if aim != null else selection_manager.ground_under_cursor(mouse)
	if not pt.is_finite():
		return _CursorArt.ARROW
	return _CursorArt.ARROW if selection_manager.selection_reaches(aim, pt) else _CursorArt.ARROW_FAR

const _RES_HL_SHADER := preload("res://shaders/res_highlight.gdshader")

## СВЕТЛЫЙ, ПОЧТИ БЕЛЫЙ (заказ владельца, разворот вчерашнего тёмно-зелёного).
##
## Тёмно-зелёная линия решала ровно одну задачу — не спорить с травой — и
## решала её слишком хорошо: на самой траве она читалась, а на камне, золоте и в
## тени леса пропадала. Обводка обязана работать на ВСЕХ трёх подложках сразу, а
## единственный тон, который контрастен и с зелёным, и с серым, и с жёлтым, —
## светлый. Полупрозрачность (alpha_max в шейдере) держит её от превращения в
## жирную белую черту.
##
## С подмесом на СТВОЛЕ (veg_multimesh.highlight_tint) он намеренно не совпадает:
## подмес подкрашивает рисунок и остаётся зелёным, обводка размечает землю
const HOVER_RES_COLOR := Color(0.90, 0.94, 0.92)
## ТОЛЩИНА ЛИНИИ В МЕТРАХ — одна на кольцо у комля и на овал кучи (шейдер меряет
## расстояние до границы в метрах, см. res_highlight.gdshader). Пять сантиметров
## это один-два пикселя на рабочем отдалении камеры, то есть «максимально тонко»
## из заказа; тоньше шейдер всё равно не нарисует — он не даёт линии стать уже
## пикселя, иначе она рассыпалась бы на приближении
const HOVER_RING_W := 0.05
## РАДИУС КОЛЬЦА У КОМЛЯ, метры. Ровно вдвое меньше прежнего (было
## slot_radius() + 0.35 = 0.35 + 0.30 + 0.35 = 1.0 м). Прежнее кольцо шло по
## РАЗМЕТКЕ РАБОЧИХ МЕСТ, то есть по кругу, на котором стоят лесорубы, — оно и
## выглядело смещённым относительно ствола, потому что описывало не дерево, а
## бригаду вокруг него. Теперь оно описывает сам комель и потому центрируется на
## нём по построению
## ── РАДИУС СОКРАЩЁН ПО ЗАКАЗУ ВЛАДЕЛЬЦА («сам радиус сделать чуть меньше») ──
## Кольцо лежит НА ЗЕМЛЕ, и под камерой в 45° круг диаметром в метр под стволом
## шириной в полметра выглядит так: дальняя дуга режет комель, ближняя лежит на
## пустой траве. Чем меньше круг, тем меньше этот разнос — а обозначить дерево
## хватает и трети метра
const HOVER_TREE_RADIUS := 0.34
## Подъём над грунтом. Достаточно, чтобы не мерцать с рельефом (три синусоиды
## амплитудой 0.85 м, но с длиной волны ~13 м — на двух метрах квада это
## сантиметры), и мало, чтобы кольцо не «висело» над травой
const HOVER_LIFT := 0.09

var _hl_node: MeshInstance3D = null
var _hl_mat: ShaderMaterial = null
## Дерево, которому сейчас подмешан зелёный. Держим ссылку, чтобы погасить его
## при уходе курсора — иначе подсветка осталась бы на нём навсегда
var _hl_tree: ResourceNode = null

## Наименьшая вытянутость овала кучи руды (ore_oval_rot): «как у золота»
const HOVER_ORE_ASPECT := 1.35

func _ensure_highlight_node() -> void:
	if _hl_node != null and is_instance_valid(_hl_node):
		return
	var quad := QuadMesh.new()
	# Квад ЕДИНИЧНЫЙ: настоящий размер задаётся масштабом узла, поэтому меш
	# один и тот же и для кольца в 0.9 м, и для овала в шесть метров
	quad.size = Vector2(1.0, 1.0)
	_hl_mat = ShaderMaterial.new()
	_hl_mat.shader = _RES_HL_SHADER
	_hl_mat.set_shader_parameter("tint", HOVER_RES_COLOR)
	quad.material = _hl_mat
	_hl_node = MeshInstance3D.new()
	_hl_node.name = "ResourceHoverHighlight"
	_hl_node.mesh = quad
	# Квад стоит вертикально (плоскость XY) — кладём его на землю
	_hl_node.rotation.x = -PI * 0.5
	_hl_node.visible = false
	_hl_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root: Node3D = _world if _world != null else self
	root.add_child(_hl_node)

## Показать подсветку под наведённой жилой. null — погасить
func _update_hover_highlight(rn: ResourceNode) -> void:
	# Зелёный подмес на самом стволе снимаем с ПРЕЖНЕГО дерева всегда, даже если
	# новое — тоже дерево: иначе за курсором тянулся бы светящийся след
	if _hl_tree != null and is_instance_valid(_hl_tree) and _hl_tree != rn:
		_hl_tree.set_hover_highlight(false)
		_hl_tree = null
	if rn == null or not is_instance_valid(rn):
		if _hl_node != null and is_instance_valid(_hl_node):
			_hl_node.visible = false
		return
	_ensure_highlight_node()
	var center: Vector3
	var half: Vector2
	var yaw: float = 0.0
	## Подъём НАД грунтом сверх обычного HOVER_LIFT (у дерева — до комля)
	var lift: float = 0.0
	if rn.resource_type == Constants.RESOURCE_WOOD:
		# ДЕРЕВО: кольцо ровно вокруг КОМЛЯ. Узел ресурса и есть точка ствола на
		# земле (см. _plant_tree_now: дерево сажается в свой global_position), так
		# что центр обводки — это ровно основание ствола, а не круг бригады
		center = rn.global_position
		# ПОДЪЁМ К НАРИСОВАННОМУ КОМЛЮ. У Tree*.png под стволом есть прозрачные
		# поля, поэтому кольцо, честно положенное на грунт, оказывалось на траве
		# ПОД деревом. Величину поля меряет сама жила по своей текстуре
		# (ResourceNode.hover_ring_lift) — числом здесь её задавать нельзя,
		# у разных лент она разная
		lift = rn.hover_ring_lift()
		half = Vector2(HOVER_TREE_RADIUS, HOVER_TREE_RADIUS)
		rn.set_hover_highlight(true)
		_hl_tree = rn
	else:
		# РУДА: овал на всю кучу. Габариты — из реестра (Main.res_clusters), то
		# есть по РЕАЛЬНО ПОСТАВЛЕННЫМ кускам. Куча без номера (её быть не
		# должно, но подстраховаться дешевле, чем ловить исчезнувшую подсветку)
		# подсвечивается по себе самой
		var info: Dictionary = res_clusters.get(rn.cluster_id, {})
		if info.is_empty():
			center = rn.global_position
			var rr: float = rn.slot_radius()
			half = Vector2(rr, rr)
		elif _Opt.ore_oval_rot and info.has("oval_half"):
			center = info["oval_c"]
			var oh: Vector2 = info["oval_half"]
			half = oh + Vector2(CLUSTER_RIM, CLUSTER_RIM)
			# Ось квада X после поворота на yaw ложится на ось раскладки
			yaw = -float(info["oval_rot"])
		else:
			center = info["center"]
			var h: Vector2 = info["half"]
			half = h + Vector2(CLUSTER_RIM, CLUSTER_RIM)
	# ОБВОДКА КУЧИ — КРУГ НА ЗЕМЛЕ (ТЗ 25.11.2026, п. 7, ручка ore_ring_round):
	# овал по габариту кучи, вытянутый вглубь карты, под наклоном камеры
	# складывался на экране в ровный плоский круг. Круг на земле на экране —
	# всегда овал в перспективе, как кольца выделения
	if _Opt.ore_ring_round and rn.resource_type != Constants.RESOURCE_WOOD:
		var rr2: float = maxf(half.x, half.y)
		half = Vector2(rr2, rr2)
		yaw = 0.0
	# Полуоси уходят в шейдер В МЕТРАХ: только зная их, он может держать линию
	# одинаково тонкой по обеим осям вытянутого овала
	_hl_mat.set_shader_parameter("half_size", half)
	_hl_mat.set_shader_parameter("ring_width", HOVER_RING_W)
	_hl_node.global_position = Vector3(center.x,
		get_terrain_height(center.x, center.z) + HOVER_LIFT + lift, center.z)
	# Масштаб по локальным осям квада: после поворота на -90° локальный X — это
	# мировой X, а локальный Y — мировой Z
	_hl_node.scale = Vector3(half.x * 2.0, half.y * 2.0, 1.0)
	_hl_node.rotation = Vector3(-PI * 0.5, yaw, 0.0)
	_hl_node.visible = true

func _process(delta: float) -> void:
	# Часы подсистемы (perf_config.sys_meter, qa_bigstand): одна проверка bool
	if not _Opt.sys_meter:
		_process_timed(delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_process_timed(delta)
	_Opt.sys_add("main", Time.get_ticks_usec() - _sys_t0)

func _process_timed(delta: float) -> void:
	# ── ЧАСЫ ПАРТИИ — ПРИРАЩЕНИЕ ИГРОВЫХ ЧАСОВ (аудит 22.10.2026) ──────────
	# Main работает в PROCESS_MODE_ALWAYS (_setup_pause_modes), и прежде часы
	# партии шли на delta отрисовки: по ним перемирие, штурм базы, рейды орды,
	# гноллы у пней, горны волн. Пауза (ТЗ 20.10) была закрыта проверкой
	# paused, а просадка FPS и time_scale — нет. Теперь приращение — разность
	# Unit.game_ms(): на паузе она ноль, при просадке — медленнее стены
	var gdt: float = _advance_clocks()
	# ── ТАКТИЧЕСКАЯ ПАУЗА: ИНТЕРФЕЙС ЖИВЁТ, МИР СТОИТ ───────────────────────
	# Main работает и на паузе (см. _setup_pause_modes), поэтому всё, что здесь
	# СИМУЛЯЦИЯ, а не интерфейс, надо остановить руками. Призрак постройки и
	# наведение курсора — интерфейс и продолжают работать; проверка победы,
	# качание уточки и прочее «идёт время» — нет
	var frozen: bool = get_tree().paused
	_update_hover_cursor(delta)
	if not frozen and _duck_node and is_instance_valid(_duck_node):
		_duck_node.position.y = 0.45 + sin(Unit.game_ms() * 0.001 * PI) * 0.08
	if _phase == Phase.PLACING_CASTLE or _phase == Phase.PLACING_BUILDING:
		_update_ghost(delta)
	# ЧАСЫ ПАРТИИ ИДУТ И ПОКА ИГРОК СТАВИТ ПОСТРОЙКУ (лог партии 23.10.2026):
	# мир в PLACING_BUILDING живёт, а _match_clock стоял — к концу партии
	# время событий телеметрии отставало от часов ИИ и бойцов на 62 с.
	# Проверка победы — по-прежнему только в PLAYING (накопленный срок
	# сработает по возврату)
	if not frozen and is_playing():
		# ИИ тикает сам (EnemyAI._process по THINK_INTERVAL из конфига);
		# «волн усиления из воздуха» больше нет — армия только через найм
		_match_clock += gdt
		_victory_timer += gdt
		if not _remnants.is_empty():
			_remnant_tick(gdt)
		if (_phase == Phase.PLAYING or _phase == Phase.VICTORY) 				and _victory_timer >= VICTORY_CHECK_INTERVAL:
			_victory_timer = 0.0
			if not GameManager.net_puppet:
				_check_victory()

func _update_ghost(_delta: float) -> void:
	if _ghost == null or _camera == null:
		return
	var mouse   := get_viewport().get_mouse_position()
	var from    := _camera.project_ray_origin(mouse)
	var dir     := _camera.project_ray_normal(mouse)
	if abs(dir.y) > 0.001 and _Opt.build_ray_terrain:
		# ТЗ 23.11.2026, п. 2б: фантом стоит РОВНО там, где встанет здание по
		# клику — та же точка на рельефе и тот же зажим края (MAP_CLAMP), что у
		# _screen_to_world / _try_place_castle (clamp_to_map держит край ходьбы
		# бойца, на 3.5 м дальше строительного)
		var gp := build_point(mouse) if _phase == Phase.PLACING_BUILDING else _screen_to_world(mouse)
		_ghost.global_position = gp
		var ok: bool = can_build_at(gp.x, gp.z)
		if ok and _phase == Phase.PLACING_BUILDING:
			ok = build_spot_free(gp.x, gp.z, _placing_id, _placing_size)
		var ground_bad: bool = false
		if ok:
			ok = build_ground_ok(gp.x, gp.z, _placing_size)
			ground_bad = not ok
		_tint_ghost(ok)
		_ghost_forbid(ground_bad)
	elif abs(dir.y) > 0.001:
		var t := -from.y / dir.y
		var wp := from + dir * t
		# СТАРТОВЫЙ ЗАМОК зажимается в угол игрока, ОБЫЧНОЕ здание — только в
		# границы карты: его зону ограничивает не зажим, а радиус от замка,
		# и игрок должен видеть красный фантом там, куда ставить нельзя
		# ЗАЖИМ ТОЛЬКО В ГРАНИЦЫ КАРТЫ. Стартовый квадрат под замок отменён
		# (заказ 10.09.2026): крепость ставится там, где открыт туман, и
		# зажимать её в угол игрока больше нечем. clamp_to_player_start
		# оставлен — по нему считают стартовую площадку камера и стенды
		var gs: Vector2 = clamp_to_map(wp.x, wp.z)
		wp.x   = gs.x
		wp.z   = gs.y
		_ghost.global_position = Vector3(wp.x, get_terrain_height(wp.x, wp.z), wp.z)
		# Фантом красится по ОДНОМУ правилу для всех построек, включая замок:
		# синий там, где разведано, красный в тумане
		_tint_ghost(can_build_at(wp.x, wp.z))

# Системный курсор заменяется ассетом Cursor_01 из menu UI.
# HOTSPOT — НАСТОЯЩЕЕ ОСТРИЁ, а не угол кадра: точку считает
# UIAssets.cursor_hotspot() по альфе (самый левый непрозрачный пиксель верхней
# непрозрачной строки). С Vector2.ZERO курсор целился углом картинки, и клик
# уходил мимо на несколько пикселей — по краю юнита или мелкой жилы промах был
# стабильным.
## Навести объектив на точку карты. Единая точка входа для всех, кому нужно
## «показать вот это»: постановка замка, плашка простаивающих рабочих в HUD.
## Пределы карты зажимает сама камера (RTSCamera.pan_to)
func focus_camera_on(world_pos: Vector3) -> void:
	if _camera:
		_camera.pan_to(world_pos)

## ПЛАВНО перевести камеру. Отличается от focus_camera_on ровно тем, что не
## швыряет объектив одним кадром: камера доезжает сама, в том числе НА ПАУЗЕ
## (она в PROCESS_MODE_ALWAYS). Зовёт HUD по клику на значок заслуженного ранга
func glide_camera_to(world_pos: Vector3) -> void:
	if _camera:
		_camera.glide_to(world_pos)

func _apply_custom_cursor() -> void:
	# Один путь с меню (UIAssets.install_cursor): курсор ставится ещё в меню,
	# здесь только возвращается видимость после загрузочного экрана
	_UIAssets.install_cursor()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ─────────────────────────────────────────────────────────────────────────────
# КУРСОР НЕ ДОЛЖЕН УБЕГАТЬ НА ВТОРОЙ МОНИТОР
#
# БАГ: скролл краем экрана (RTSCamera._process) читает позицию курсора во
# вьюпорте. На двухмониторной системе курсор спокойно уезжает за правую границу
# окна на соседний экран — координата во вьюпорте при этом остаётся прижатой к
# краю, и камера УЕЗЖАЕТ САМА, пока игрок работает на другом мониторе.
#
# ЛЕЧЕНИЕ: пока окно игры в фокусе, курсор заперт в его пределах
# (MOUSE_MODE_CONFINED — видимый, но не покидающий окно). При потере фокуса
# ограничение СНИМАЕТСЯ, иначе Alt+Tab и переход на второй монитор стали бы
# невозможны, а окно превратилось бы в ловушку.
#
# Режим CONFINED, а не CONFINED_HIDDEN: свой курсор мы рисуем сами
# (см. _apply_custom_cursor), прятать его нельзя.
# ─────────────────────────────────────────────────────────────────────────────

## В headless-прогонах (стенды qa_*) окна нет вовсе — трогать DisplayServer там
## бессмысленно, а на некоторых сборках ещё и роняет прогон
func _has_window() -> bool:
	return DisplayServer.get_name() != "headless" and not OS.has_feature("headless")

## F11/Alt+Enter: переключение Fullscreen (exclusive) / Windowed. В headless
## прогонах DisplayServer недоступен — выходим сразу
func _toggle_fullscreen() -> void:
	if not _has_window():
		return
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)

## КУРСОР НЕ ЗАПИРАЕТСЯ В ОКНЕ. Здесь стоял _confine_mouse(), ставивший
## Input.MOUSE_MODE_CONFINED по фокусу окна — он лечил «скролл краем экрана
## срабатывает, когда курсор на втором мониторе», но заодно не выпускал курсор
## к полосе заголовка Windows: кнопки свернуть/развернуть/закрыть становились
## недоступны, окно ощущалось зависшим. Скролл краем и без того обесточен,
## когда курсор над любым Control (RTSCamera._process проверяет
## gui_get_hovered_control), так что запирать курсор незачем.

# ─────────────────────────────────────────────────────────────────────────────
# ИИ ПРОТИВНИКА ЖИВЁТ В scripts/EnemyAI.gd, а все его числа — в
# scripts/ai_start_army_limit.gd. Здесь остался только узел-контроллер
# (см. enemy_ai) и точка сбора ai_rally_point().
#
# Прежняя реализация лежала прямо в Main: пофазный найм («5 отрядов копейщиков,
# потом 2 лучников»), патрульные точки и БЕСПЛАТНЫЕ волны усиления из воздуха.
# Всё это убрано: армия ИИ теперь строится только за ресурсы и только до
# лимитов из конфига.
# ─────────────────────────────────────────────────────────────────────────────

## ── ЧТО СЧИТАЕТСЯ КОНЦОМ ПАРТИИ ────────────────────────────────────────────
## Прежнее условие требовало, чтобы у противника не осталось НИ ОДНОГО здания.
## Жалоба владельца: последняя крепость снесена, живых у врага нет, а игра не
## кончается. Причин было две, и обе честные:
##   • ИИ закладывал новую крепость и без рабочих (лечится там же, см.
##     EnemyAI._no_castle) — недостроенный фундамент считался зданием;
##   • даже без него на карте мог остаться барак или домик, до которого никто
##     не дошёл, и партия висела, пока игрок не обойдёт всю карту с зачисткой.
##
## Требование владельца прямое: нет живых юнитов И снесена ГЛАВНАЯ КРЕПОСТЬ —
## значит победа. Прежнее условие оставлено рядом как второй путь: фракция без
## единого здания и без единого юнита разбита в любом случае, даже если замка у
## неё почему-то не было вовсе.
##
## ЖИВЫЕ СЧИТАЮТСЯ ПРОВЕРКОЙ is_dead(), а не размером группы: павший уходит из
## неё лишь в конце кадра (queue_free отложен), и «группа пуста» на кадр
## запаздывает
## Сеть, этап 3 (ручка net_end): у клиента исход объявляет хост
## (NetSession._outcome_for) — 1 победа, 2 поражение; сам клиент не считает
func net_outcome(k: int) -> void:
	if k == 1 and not _victory_won:
		_victory_won = true
		_phase = Phase.VICTORY
		hud.show_victory()
	elif k == 2 and _phase != Phase.DEFEAT:
		hud.hide_victory()
		_phase = Phase.DEFEAT
		hud.show_defeat()

func _check_victory() -> void:
	# Песочница: ни победы, ни поражения — карта для опытов
	if sandbox:
		return
	# ── «КРЕПОСТЬ У ИГРОКА БЫЛА» — ПО ФАКТУ, А НЕ ПО СТАРТОВОМУ ФЛОУ ────────
	# Флаг гейтит проверку поражения (без него первые секунды партии, когда
	# крепости ещё нет, читались бы как разгром). Раньше его ставил стартовый
	# фантом замка; теперь замок ставит рабочий, и признак снимается с карты
	if not _castle_placed:
		for b in get_tree().get_nodes_in_group("player_buildings"):
			if not is_instance_valid(b) or not (b is Castle):
				continue
			var cc := b as Castle
			if not cc.is_dead() and cc.is_stronghold():
				_castle_placed = true
				break
	if not _ai_castle_placed:
		for b2 in get_tree().get_nodes_in_group("enemy_buildings"):
			if not is_instance_valid(b2) or not (b2 is Castle):
				continue
			var ce := b2 as Castle
			if not ce.is_dead() and ce.is_stronghold():
				_ai_castle_placed = true
				break
	_purge_off_map()
	# Лобби с командами/слотами 3–4 — победа и поражение по командам
	if teams_rules():
		_check_victory_teams()
		return
	# Победа объявляется ОДИН раз; дальше проверяется только поражение
	# (недобитая орда ещё может снести базу игрока)
	if _Opt.remnant_autoburn and _ai_castle_placed:
		_remnant_check(Constants.FACTION_ENEMY)
	if not _victory_won and _ai_beaten():
		_victory_won = true
		_phase = Phase.VICTORY
		hud.close_red_defeated()
		hud.show_victory()
	elif _Opt.red_defeat_modal and not _victory_won and not red_defeat_shown \
			and not GameManager.red_allied_with_player() and _red_beaten():
		# Красный разбит, орда жива — партия идёт дальше (ТЗ 30.10.2026)
		red_defeat_shown = true
		hud.show_red_defeated()
	elif _castle_placed and _player_defeated():
		hud.hide_victory()
		_phase = Phase.DEFEAT
		hud.show_defeat()

## ═════ СТОРОНЫ СЛОТОВ 3–4 И ПОБЕДА КОМАНДОЙ (ТЗ 05.12.2026) ═════════════════
const _LobbyM := preload("res://scripts/lobby/LobbySetup.gd")
## ИИ сторон слотов 3–4: фракция → EnemyAI
var extra_ai: Dictionary = {}

## Красный в партии: без лобби — всегда; с лобби — если есть Компьютер на его месте
func red_in_match() -> bool:
	return not _Opt.lobby_slots or _LobbyM.has_red()

## Правила победы командой: лобби не в классическом составе
func teams_rules() -> bool:
	return _Opt.lobby_slots and not _LobbyM.is_classic()

## База стороны слота 3–4: крепость и рабочие у якоря, кучи у базы; Компьютеру —
## свой EnemyAI (тот же код, что у красного, со своей фракцией). Сетевой Игрок
## получает ту же стартовую базу (крепость сразу: его найм и стройка — по сети)
func _spawn_slot_sides() -> void:
	extra_ai.clear()
	if not GameManager.pending_load.is_empty():
		pass
	for f0 in Constants.extra_sides:
		var f: int = int(f0)
		var anchor: Vector3 = base_anchor_of(f)
		if GameManager.pending_load.is_empty():
			if not _CMap.on:
				_add_base_resource_clusters(anchor)
			_spawn_side_castle(f, anchor)
		if Constants.is_ai_side(f) and not GameManager.net_puppet:
			var ai: Node = _EnemyAI.new()
			ai.name = "EnemyAI_%d" % f
			ai.set_side(f, anchor)
			add_child(ai)
			ai.process_mode = Node.PROCESS_MODE_PAUSABLE
			ai.setup(self)
			extra_ai[f] = ai
		print("[ЛОББИ] сторона %d (%s): база %s" % [f, "Компьютер" if Constants.is_ai_side(f) else "сетевой Игрок",
			str(Vector2(anchor.x, anchor.z).round())])

func _spawn_side_castle(f: int, anchor: Vector3) -> void:
	var castle := Castle.new()
	castle.faction = f
	_world.add_child(castle)
	castle.global_position = Vector3(anchor.x, get_terrain_height(anchor.x, anchor.z), anchor.z)
	var res_types := [Constants.RESOURCE_WOOD, Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE]
	var n: int = _AICfg.start_workers()
	# Ряды рабочих — от замка к центру карты (база может стоять в любом углу)
	var zs: float = -1.0 if anchor.z > 0.0 else 1.0
	for i in range(n):
		var w := Worker.new()
		w.faction = f
		_world.add_child(w)
		var wx: float = anchor.x - 6.0 + float(i % 5) * 3.0
		var wz: float = anchor.z + zs * (5.0 + float(i / 5) * 2.0)
		w.global_position = Vector3(wx, get_terrain_height(wx, wz), wz)
		GameManager.add_to_squad(GameManager.new_squad(f, "worker"), w)
		var target := find_nearest_resource(w.global_position, res_types[i % res_types.size()])
		if target == null:
			target = find_nearest_resource(w.global_position, Constants.RESOURCE_WOOD)
		if target:
			w.command_gather(target)

## Сторона разбита — те же два правила, что у игрока (_player_defeated), для
## любой людской фракции: ни построек, ни бойцов — сразу; крепости нет и
## отстроить нельзя (нет цены замка или живого рабочего)
func side_defeated(f: int) -> bool:
	var units := 0
	var workers := 0
	for n in get_tree().get_nodes_in_group(Constants.unit_group(f)):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			units += 1
			if n is Worker:
				workers += 1
	var buildings := 0
	var has_castle := false
	var castle_site := false
	for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
		if not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		buildings += 1
		if b is Castle and (b as Castle).is_stronghold():
			has_castle = true
	for s in get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and int(s.get("faction")) == f and String(s.get("target_id")) == "castle":
			castle_site = true
	if units == 0 and buildings == 0:
		return true
	if has_castle or castle_site:
		return false
	var cost: Dictionary = _UCfg.building_cost("castle")
	return not (ResourceManager.can_afford(f, cost) and workers > 0)

## Стороны партии по лобби (людские, занятые слоты)
func match_sides() -> Array:
	var out: Array = []
	for f in Constants.human_sides():
		if int(f) == Constants.FACTION_ENEMY and not red_in_match():
			continue
		if _LobbyM.slot_of_faction(int(f)) >= 0:
			out.append(int(f))
	return out

## Выбывшие стороны (зонды и стенды): фракция → true
var sides_out: Dictionary = {}
## Сторона уже держала крепость (до этого первые секунды без замка — не разгром)
var _side_had_castle: Dictionary = {}

## Победа командой: все людские стороны ДРУГИХ команд разбиты; если их не было
## вовсе (кооп: все в одной команде) — снесены постройки орды. Поражение — когда
## разбиты ВСЕ стороны команды игрока этого ПК (выбывший союзник не роняет партию)
func _check_victory_teams() -> void:
	for f in match_sides():
		if not _side_had_castle.get(f, false):
			for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
				if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold() and not (b as Castle).is_dead():
					_side_had_castle[f] = true
					break
		if _side_had_castle.get(f, false) and not sides_out.has(f) and side_defeated(f):
			sides_out[f] = true
			print("[ЛОББИ] сторона %d выбыла (%.0f с партии)" % [f, _match_clock])
	var my_team: Array = _LobbyM.team_factions(Constants.FACTION_PLAYER)
	var foes_left: int = 0
	var foes_total: int = 0
	var mine_left: int = 0
	for f in match_sides():
		var ours: bool = my_team.has(f) or Constants.allied(Constants.FACTION_PLAYER, f)
		if ours:
			if not sides_out.has(f):
				mine_left += 1
		else:
			foes_total += 1
			if not sides_out.has(f):
				foes_left += 1
	if not _victory_won:
		var won: bool = false
		if foes_total > 0:
			won = foes_left == 0
		else:
			var gob: int = _victory_buildings(Constants.building_group(Constants.FACTION_GOBLIN))
			if gob > 0:
				_gob_had_buildings = true
			won = gob == 0 and _gob_had_buildings
		if won:
			_victory_won = true
			_phase = Phase.VICTORY
			hud.show_victory()
			return
	if mine_left == 0 and _phase != Phase.DEFEAT:
		hud.hide_victory()
		_phase = Phase.DEFEAT
		hud.show_defeat()

## ── ПОРАЖЕНИЕ ИГРОКА: ДВА ПРАВИЛА (заказ 10.09.2026) ────────────────────────
## 1) крепость снесена И отстроить её нельзя — не хватает цены замка или
##    некому строить (нет живого рабочего и нет уже заложенной крепости);
## 2) не осталось НИ ОДНОЙ постройки и НИ ОДНОГО бойца — сразу.
## Пока крепость стоит — поражения нет; пока её можно отстроить — тоже
func _player_defeated() -> bool:
	var units := 0
	var workers := 0
	for n in get_tree().get_nodes_in_group("player_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			units += 1
			if n is Worker:
				workers += 1
	var buildings := 0
	var has_castle := false
	var castle_site := false
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		buildings += 1
		if b is Castle and (b as Castle).is_stronghold():
			has_castle = true
		if (b as Node).is_in_group("construction_sites") and String((b as Node).get("target_id")) == "castle":
			castle_site = true
	if units == 0 and buildings == 0:
		return true
	if has_castle or castle_site:
		return false
	var cost: Dictionary = _UCfg.building_cost("castle")
	var can_pay: bool = ResourceManager.can_afford(Constants.FACTION_PLAYER, cost)
	return not (can_pay and workers > 0)

## ── ПОБЕДА НАД ИИ (спринт 17) ───────────────────────────────────────────────
## Жалоба: «на 4:30-5:00 игра выдаёт Победу». Орда без спячки вырезала пять
## стартовых рабочих ИИ до того, как тот заложил крепость, — и «крепости нет,
## живых нет» читалось как разгром. Теперь победа — только над ИИ, у которого
## крепость УЖЕ БЫЛА; ИИ без крепости считается разбитым лишь после
## AI_WIPED_GRACE_SEC подряд без единого живого и без единой постройки
## ── ПОБЕДА (ТЗ 12.10.2026): СНЕСЕНЫ ВСЕ ПОСТРОЙКИ КРАСНОГО И ОРДЫ ────────────
## Жалоба «игра идёт бесконечно»: прежнее условие смотрело только на красного
## (крепость + живые), а бойцы — бродячие, спящая охрана, гноллы — держали
## партию вечно. Теперь считаются ТОЛЬКО ПОСТРОЙКИ: у красного и у гоблинов не
## осталось ни одной. Не считаются: юниты, пни троллей (логово —
## troll_lair), рудники (не умирают, сбрасываются в ничейные) и руины.
## Сторона, у которой построек НЕ БЫЛО НИКОГДА (стенд без орды, красный до
## закладки), условию не мешает; красный без единой постройки за всю партию
## судится прежним путём (_ai_beaten_legacy) — иначе пустой стенд не кончится.
var _red_had_buildings: bool = false
var _gob_had_buildings: bool = false

static func counts_for_victory(b: Node) -> bool:
	if b == null or not is_instance_valid(b) or not (b is Building):
		return false
	var bb := b as Building
	if bb.is_dead() or bb is Mine:
		return false
	# Постройка за кромкой карты недостижима и партию не держит (ТЗ 17.12.2026)
	# Только ИИ и орда: игроку стройку за кромкой не даёт проверка размещения,
	# а стенды ставят свои постройки за полотном (qa_tz0918, qa_economy_late)
	if _OptS.map_bounds_strict and int(bb.faction) != Constants.FACTION_PLAYER:
		var p: Vector3 = bb.position
		if not GameManager.inside_map(p.x, p.z):
			return false
	return String(bb.building_id) != "troll_lair"

## «Вне карты — не существует»: постройки любой стороны, чей центр за кромкой
## полотна, сносятся штатной смертью (снимают препятствие, группу, гарнизон).
## Партия 17.12: кузница орды встала в 5 м за левым краем своей карты
var off_map_purged: int = 0
func _purge_off_map() -> void:
	if not _OptS.map_bounds_strict:
		return
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if not is_instance_valid(b) or not (b is Building):
			continue
		var bb := b as Building
		if bb.is_dead() or bb is Mine or int(bb.faction) == Constants.FACTION_PLAYER:
			continue
		var p: Vector3 = bb.position
		if GameManager.inside_map(p.x, p.z):
			continue
		off_map_purged += 1
		print("[КАРТА] постройка за кромкой снесена: %s стороны %d у (%.1f, %.1f)" % [
			String(bb.building_id), int(bb.faction), p.x, p.z])
		bb.take_damage(1.0e12)

func _victory_buildings(group: String) -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group(group):
		if counts_for_victory(b):
			n += 1
	return n

## ── ОСТАТКИ РАЗБИТОЙ СТОРОНЫ ГОРЯТ САМИ (ТЗ 20.11.2026, третье письмо, п. 3) ──
## Жалоба: войск и целых построек у красного нет, а партия ждёт, пока игрок
## найдёт на карте склад или недострой. Правило: крепость у стороны БЫЛА, боевых
## юнитов нет, из построек остались только склады и недострои — остатки
## выгорают сами (урон долями запаса за REMNANT_BURN_SEC: дым и огонь идут
## обычными ступенями GroundFX, затем обычный снос), рабочие гибнут; дальше
## сторона разбита прежним правилом (_red_beaten). Дома, башни, бараки, рынок —
## целые постройки, их по-прежнему надо снести
const REMNANT_BURN_SEC := 6.0
const REMNANT_STAGGER_SEC := 1.5
var _remnants: Array = []            # [постройка, задержка до огня, с]
var remnants_doomed: int = 0

static func is_remnant(b: Node) -> bool:
	return b.is_in_group("construction_sites") or String(b.get("building_id")) == "storehouse"

func _remnant_check(fac: int) -> void:
	for n in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead() and not (n is Worker):
			return
	var rest: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if not counts_for_victory(b):
			continue
		if not is_remnant(b):
			return
		rest.append(b)
	for b2 in rest:
		var known := false
		for e in _remnants:
			if is_same((e as Array)[0], b2):
				known = true
				break
		if not known:
			_remnants.append([b2, REMNANT_STAGGER_SEC * float(_remnants.size())])
			remnants_doomed += 1
	# Рабочие без крепости и войска не отстроятся — гибнут вместе с остатками
	for w in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(w) and w is Worker and not (w as Unit).is_dead():
			(w as Unit).take_damage(1.0e12)

func _remnant_tick(dt: float) -> void:
	var i: int = _remnants.size() - 1
	while i >= 0:
		var e: Array = _remnants[i]
		var b: Variant = e[0]
		if b == null or not is_instance_valid(b) or (b as Building).is_dead():
			_remnants.remove_at(i)
		else:
			e[1] = float(e[1]) - dt
			if float(e[1]) <= 0.0:
				var bb := b as Building
				bb.take_damage(maxf(maxf(bb.max_health, bb.current_health), 100.0) * dt / REMNANT_BURN_SEC)
		i -= 1

## Красный разбит: постройки у него были, ни одной не осталось, живых нет
var red_defeat_shown: bool = false

func _red_beaten() -> bool:
	if _victory_buildings(Constants.building_group(Constants.FACTION_ENEMY)) > 0:
		_red_had_buildings = true
		return false
	if not _red_had_buildings:
		return false
	for n in get_tree().get_nodes_in_group("enemy_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			return false
	return true

func _ai_beaten() -> bool:
	var red: int = _victory_buildings(Constants.building_group(Constants.FACTION_ENEMY))
	var gob: int = _victory_buildings(Constants.building_group(Constants.FACTION_GOBLIN))
	# Кооп (лобби: красный в команде игрока): враг — только орда. Победа, когда
	# у орды были постройки и не осталось ни одной; союзник в счёт не идёт
	if GameManager.red_allied_with_player():
		if gob > 0:
			_gob_had_buildings = true
			return false
		return _gob_had_buildings
	if red > 0:
		_red_had_buildings = true
	if gob > 0:
		_gob_had_buildings = true
	if gob > 0 or red > 0:
		return false
	if _red_had_buildings:
		return true
	return _ai_beaten_legacy()

func _ai_beaten_legacy() -> bool:
	var beaten: bool = _faction_beaten("enemy_units", "enemy_buildings")
	if not beaten:
		_ai_wiped_since = -1.0
		return false
	if _ai_castle_placed:
		return true
	var any_alive := false
	for n in get_tree().get_nodes_in_group("enemy_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			any_alive = true
			break
	if not any_alive:
		for b in get_tree().get_nodes_in_group("enemy_buildings"):
			if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
				any_alive = true
				break
	if any_alive:
		_ai_wiped_since = -1.0
		return false
	if _ai_wiped_since < 0.0:
		_ai_wiped_since = _match_clock
	return _match_clock - _ai_wiped_since >= AI_WIPED_GRACE_SEC

## Разбита ли фракция: не осталось живых бойцов И (нет замка ИЛИ нет зданий)
func _faction_beaten(units_group: String, buildings_group: String) -> bool:
	for n in get_tree().get_nodes_in_group(units_group):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			return false
	var has_castle := false
	var has_any := false
	for b in get_tree().get_nodes_in_group(buildings_group):
		if not is_instance_valid(b) or not (b is Building):
			continue
		if (b as Building).is_dead():
			continue
		has_any = true
		# Крепость — это столица, а не башня (та тоже Castle ради гарнизона)
		if b is Castle and (b as Castle).is_stronghold():
			has_castle = true
	return not has_castle or not has_any

## ═══════════════════════════════════════════════════════════════════════════
## ТРИ РАЗНЫХ ВЫХОДА ИЗ ПАРТИИ, И ПУТАТЬ ИХ НЕЛЬЗЯ (ТЗ 23.09.2026, п. 1)
## ═══════════════════════════════════════════════════════════════════════════
## Здесь была ОДНА функция `restart_game`, и её звала кнопка «Выйти в меню» —
## то есть меню паузы перезапускало матч вместо выхода. Жалоба владельца
## «кнопка Выход перезапускает игру» описывает ровно это.
##   • restart_game()  — ЗАНОВО: тот же матч с нуля (новая кнопка [Заново]);
##   • quit_to_menu()  — В ГЛАВНОЕ МЕНЮ: смена сцены на MainMenu.tscn;
##   • quit_game()     — ЗАКРЫТЬ ПРИЛОЖЕНИЕ.
## ПАУЗУ СНИМАЕТ КАЖДЫЙ ИЗ ТРЁХ. Забытая пауза переживает и смену сцены
## (get_tree().paused — свойство ДЕРЕВА, а не сцены), и новая партия
## открывалась бы замороженной.

## ЗАНОВО: тот же матч с нуля. Зерно мира пересевается сценой заново
func restart_game() -> void:
	# Сетевая партия (ручка net_live): «Заново» в одиночку разошлось бы с
	# миром второго игрока — сессия закрывается, оба идут в меню
	if _net_close("Хост начал заново — сетевая партия закрыта"):
		return
	_BlackBoxM.mark("restart (Заново)")
	get_tree().paused = false
	# Слепок сохранённой партии не должен подхватиться перезапуском: «заново»
	# означает чистый старт, а не загрузку (см. GameManager.pending_load)
	GameManager.pending_load = {}
	_Loading.begin(get_tree(), "Перезапуск партии…").set_target(0.30)
	get_tree().reload_current_scene()

## Закрыть сетевую сессию (net_live). true — сессия была; to_menu — и уйти в меню
func _net_close(reason: String, to_menu: bool = true) -> bool:
	if not _Opt.net_live:
		return false
	var ns: Node = get_tree().root.get_node_or_null("NetSession")
	if ns == null or int(ns.get("role")) == 0:
		return false
	ns.call("shutdown", reason)
	if to_menu:
		quit_to_menu()
	return true

## В ГЛАВНОЕ МЕНЮ. Та же сцена, из которой партия и открывается
func quit_to_menu() -> void:
	_net_close("Хост вышел в меню — сетевая партия закрыта", false)
	_BlackBoxM.mark("quit_to_menu")
	get_tree().paused = false
	GameManager.pending_load = {}
	if _CMap.test_from_editor and _Opt.map_editor:
		# Партию запускал «Тест» редактора карт — возвращаемся в него
		get_tree().change_scene_to_file("res://scenes/MapEditor.tscn")
		return
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")

## ЗАКРЫТЬ ИГРУ. Пауза снимается и здесь: под паузой движок не обрабатывает
## штатное завершение у узлов, которым выставлен PROCESS_MODE_PAUSABLE
func quit_game() -> void:
	_BlackBoxM.mark("quit_game")
	get_tree().paused = false
	get_tree().quit()

# ─────────────────────────────────────────────────────────────────────────────
# RESOURCE HELPERS
# ─────────────────────────────────────────────────────────────────────────────

## ── РАБОЧИЕ ИИ НЕ ДОБЫВАЮТ У ЧУЖОЙ КРЕПОСТИ (ТЗ 28.11.2026, п. 10; ручка
## ai_res_keepout) ── Партия 28.11: свои жилы красного кончились, «ближайшая
## по карте» оказалась камнем на базе игрока — туда шла бригада за бригадой и
## там же закладывался склад. Точки запрета — крепости противника стороны fac
## (для красного — игрока); жила ближе AI_RES_KEEPOUT_M к любой
## из них рабочим ИИ не раздаётся
const AI_RES_KEEPOUT_M := 65.0
func res_keepout_points(fac: int) -> Array:
	var pts: Array = []
	if not Constants.is_ai_side(fac):
		return pts
	if _Opt.ai_res_keepout:
		for b in get_tree().get_nodes_in_group("player_buildings"):
			if b == null or not is_instance_valid(b) or not (b is Castle):
				continue
			if (b as Castle).is_stronghold():
				pts.append((b as Node3D).global_position)
	# ── БЕЗОПАСНАЯ ЗОНА ДОБЫЧИ (ТЗ 08.12.2026 ночь, ручка ai_gather_safe) ──────
	# Живой прогон кооп-карты: рабочие союзника шли за камнем за ручей на
	# 155-300 м, под удар орды. Жила годится рабочему ИИ, только если она не
	# дальше ai_gather_max_m от ближайшей своей крепости И прямая от этой
	# крепости до жилы не пересекает реку/ручей (броды — тоже переправа).
	# Зона едет в том же списке запретов последним элементом-словарём
	if _Opt.ai_gather_safe:
		var homes: Array = []
		for b2 in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if b2 != null and is_instance_valid(b2) and b2 is Castle and (b2 as Castle).is_stronghold() 					and not (b2 as Building).is_dead():
				homes.append((b2 as Node3D).global_position)
		if not homes.is_empty():
			pts.append({"fac": fac, "homes": homes})
	return pts

## Кэш зоны добычи: сторона → {подпись, клетка 4 м → небезопасно}
static var _gz_cache: Dictionary = {}
static var gz_checks: int = 0          # стендам: полных проверок (мимо кэша)

static func _gather_unsafe(zone: Dictionary, p: Vector3) -> bool:
	var homes: Array = zone["homes"]
	var fac: int = int(zone["fac"])
	var h0: Vector3 = homes[0]
	var sig: int = homes.size() * 1000003 + int(h0.x * 7.0) + int(h0.z * 13.0) + (1 if _CMap.on else 0)
	var fc: Variant = _gz_cache.get(fac)
	if fc == null or int((fc as Dictionary)["sig"]) != sig:
		fc = {"sig": sig, "cells": {}}
		_gz_cache[fac] = fc
	var cells: Dictionary = (fc as Dictionary)["cells"]
	var key := Vector2i(int(floor(p.x * 0.25)), int(floor(p.z * 0.25)))
	var hit: Variant = cells.get(key)
	if hit != null:
		return bool(hit)
	gz_checks += 1
	var best: Vector3 = h0
	var bd: float = INF
	for h in homes:
		var d: float = Vector2((h as Vector3).x - p.x, (h as Vector3).z - p.z).length()
		if d < bd:
			bd = d
			best = h
	var bad: bool = bd > _Opt.ai_gather_max_m
	if not bad:
		var n: int = int(ceil(bd / 2.5))
		for i in range(1, n):
			var t: float = float(i) / float(n)
			var x: float = lerpf(best.x, p.x, t)
			var z: float = lerpf(best.z, p.z, t)
			if _CMap.on:
				var ci: int = _CMap.cell_of(x, z)
				if ci >= 0 and _CMap.water[ci] != 0:
					bad = true
					break
			elif GameManager.in_riverbed(x, z):
				bad = true
				break
	cells[key] = bad
	return bad

static func res_unsafe(pts: Array, p: Vector3) -> bool:
	for q in pts:
		if q is Dictionary:
			if _gather_unsafe(q, p):
				return true
			continue
		var c: Vector3 = q
		var dx: float = c.x - p.x
		var dz: float = c.z - p.z
		if dx * dx + dz * dz < AI_RES_KEEPOUT_M * AI_RES_KEEPOUT_M:
			return true
	return false

func find_nearest_resource(from_pos: Vector3, res_type: int, avoid: Array = []) -> ResourceNode:
	var nearest: ResourceNode = null
	var best_dist := INF
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(n):
			continue
		if n.resource_type != res_type or n.remaining <= 0.0:
			continue
		var d := from_pos.distance_to(n.global_position)
		if d >= best_dist:
			continue
		# Запрет — после дальности: проверка зоны (ai_gather_safe) дороже сравнения
		if not avoid.is_empty() and res_unsafe(avoid, n.global_position):
			continue
		best_dist = d; nearest = n
	return nearest

# ═════════════════════════════════════════════════════════════════════════════
# ПОИСК СЛЕДУЮЩЕЙ ЖИЛЫ «ПОБЛИЗОСТИ», А НЕ «ГДЕ УГОДНО»
# ═════════════════════════════════════════════════════════════════════════════
# Это второй вход в тот же перебор, что и find_nearest_resource, но с потолком
# по расстоянию и (для руды) с привязкой к своей куче. Разделение намеренное:
# find_nearest_resource остаётся «ищи по всей карте» и им пользуется ИИ, когда
# у него действительно кончилось всё рядом; рабочий игрока ходит только этим.
#
# Почему потолок, а не «ближайший вообще». Выработав кучу, рабочий обязан
# ОСТАТЬСЯ на месте и попасть в счётчик простаивающих — это заказ владельца и
# ровно то, чего не бывает при поиске по всей карте: там всегда что-то найдётся,
# и бригада молча уходит за горизонт вместо того, чтобы попросить приказа.

## Радиус, в котором ищется следующее ДЕРЕВО. У леса нет номера кучи (деревья
## сажаются россыпью, а не композицией), поэтому «соседний ствол» — это просто
## ствол в пределах одной делянки. 26 м — примерно два радиуса лесного массива
## (_spawn_tree_cluster сажает кучи радиусом ~5.5 м, они стоят вплотную)
const WOOD_NEXT_RADIUS := 26.0

## Запас поверх радиуса кучи при поиске следующего куска руды. Куча выработана —
## значит выработана целиком, но пока в ней хоть что-то есть, рабочий обязан
## брать именно её, даже если стоит с краю
const CLUSTER_NEXT_PAD := 4.0

## Следующая жила ДЛЯ ЭТОГО ЖЕ РАБОЧЕГО: своя куча (руда) или ближайший ствол в
## пределах делянки (лес). null — работа рядом кончилась.
## `cluster_id` — номер кучи, на которой рабочий трудился; 0 — не знаем
## radius_scale — расширение радиуса поиска (рабочий не смог дойти до ближней
## жилы и ищет замену чуть шире, см. Worker.WIDE_SEARCH_SCALE).
## skip — эту жилу не предлагать: до неё как раз и не дошли
func find_next_resource_nearby(from_pos: Vector3, res_type: int,
		cluster_id: int = 0, radius_scale: float = 1.0,
		skip: ResourceNode = null, toward: Vector3 = Vector3.INF) -> ResourceNode:
	# ── ЛЕС ИИ — КРАЕМ К СКЛАДУ (ТЗ 03.12.2026, п. 2, ручка ai_store_reach) ──
	# «Ближайший ствол к прошлому» уводил лесорубов в глубь чащи, прочь от
	# склада: делянка уползала, ходка росла цепочкой. С точкой toward (склад)
	# из стволов в радиусе делянки берётся ближний к складу (с поправкой на
	# расстояние от прошлого ствола, чтобы не прыгать через всю делянку)
	if cluster_id == 0 and toward.x != INF:
		return _wood_toward(from_pos, res_type, WOOD_NEXT_RADIUS * radius_scale, skip, toward)
	# ── РУДА: СНАЧАЛА СВОЯ КУЧА ─────────────────────────────────────────────
	if cluster_id > 0 and res_clusters.has(cluster_id):
		var info: Dictionary = res_clusters[cluster_id]
		var lim: float = float(info.get("radius", 0.0)) + CLUSTER_NEXT_PAD
		var in_cluster := _nearest_gatherable(from_pos, res_type,
			lim * radius_scale, cluster_id, skip)
		if in_cluster != null:
			return in_cluster
		# Своя куча выработана. Дальше решает вызывающий (Worker): рабочему
		# игрока положено встать, рабочему ИИ — уйти на следующую кучу
		return null
	# ── ЛЕС: БЛИЖАЙШИЙ ЖИВОЙ СТВОЛ В ПРЕДЕЛАХ ДЕЛЯНКИ ───────────────────────
	return _nearest_gatherable(from_pos, res_type,
		WOOD_NEXT_RADIUS * radius_scale, 0, skip)

## Ствол в радиусе max_dist от from_pos с наименьшим «до склада + полпути от
## прошлого ствола» (ручка ai_store_reach); null — в радиусе пусто
const WOOD_TOWARD_SELF_W := 0.5
func _wood_toward(from_pos: Vector3, res_type: int, max_dist: float,
		skip: ResourceNode, toward: Vector3) -> ResourceNode:
	var best: ResourceNode = null
	var best_s := INF
	var lim2: float = max_dist * max_dist
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn):
			continue
		if rn.resource_type != res_type or rn.remaining <= 0.0 or rn == skip:
			continue
		var p: Vector3 = rn.global_position
		var dx: float = p.x - from_pos.x
		var dz: float = p.z - from_pos.z
		var d2: float = dx * dx + dz * dz
		if d2 >= lim2:
			continue
		var s: float = Vector2(p.x - toward.x, p.z - toward.z).length() + WOOD_TOWARD_SELF_W * sqrt(d2)
		if s < best_s:
			best_s = s
			best = rn
	return best

## Ближайший добываемый узел нужного типа в радиусе. cluster_id > 0 — ещё и
## строго из этой кучи; skip — узел, который не предлагать
func _nearest_gatherable(from_pos: Vector3, res_type: int, max_dist: float,
		cluster_id: int, skip: ResourceNode = null) -> ResourceNode:
	var nearest: ResourceNode = null
	var best_d2 := max_dist * max_dist
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn):
			continue
		if rn.resource_type != res_type or rn.remaining <= 0.0:
			continue
		if skip != null and rn == skip:
			continue
		if cluster_id > 0 and rn.cluster_id != cluster_id:
			continue
		var d2: float = from_pos.distance_squared_to(rn.global_position)
		if d2 < best_d2:
			best_d2 = d2
			nearest = rn
	return nearest

## СЛЕДУЮЩАЯ КУЧА ЦЕЛИКОМ — для рабочих ИИ, которым «застревать» запрещено.
## Возвращает ближайший кусок ЧУЖОЙ (не выработанной) кучи того же типа
func find_next_cluster_resource(from_pos: Vector3, res_type: int,
		exclude_cluster: int = 0, avoid: Array = []) -> ResourceNode:
	var best: ResourceNode = null
	var best_d2 := INF
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn):
			continue
		if rn.resource_type != res_type or rn.remaining <= 0.0:
			continue
		if not avoid.is_empty() and res_unsafe(avoid, rn.global_position):
			continue
		if exclude_cluster > 0 and rn.cluster_id == exclude_cluster:
			continue
		var d2: float = from_pos.distance_squared_to(rn.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = rn
	return best

# ─────────────────────────────────────────────────────────────────────────────
# SPAWNING
# ─────────────────────────────────────────────────────────────────────────────

func _spawn_resource_nodes() -> void:
	_spawn_gold_nodes()
	_spawn_stone_nodes()
	# Колодцы больше не ставятся: вода удалена из игры как ресурс

# Ресурсы по карте раскиданы КУЧАМИ, а не поштучно по заранее забитым точкам.
# Прежние списки координат давали ровные цепочки одинаковых камней — «заборы»;
# теперь центры куч выбираются случайно, а состав каждой кучи берётся из
# пресетов (см. CLUSTER_PRESETS)
const GOLD_CLUSTERS  := 5
const STONE_CLUSTERS := 7

func _spawn_gold_nodes() -> void:
	_scatter_clusters(Constants.RESOURCE_GOLD, int(round(float(GOLD_CLUSTERS) * density_mult())))

func _spawn_stone_nodes() -> void:
	_scatter_clusters(Constants.RESOURCE_STONE, int(round(float(STONE_CLUSTERS) * density_mult())))
	_add_corner_resource_clusters()

# Разбрасывает count куч по карте, обходя озеро, базу ИИ и уже занятые места
func _scatter_clusters(res_type: int, count: int) -> void:
	var centers: Array = []
	var placed := 0
	var attempts := 0
	while placed < count and attempts < 400:
		attempts += 1
		var cx := randf_range(-RES_HALF_X, RES_HALF_X)
		var cz := randf_range(-RES_HALF_Z, RES_HALF_Z)
		if LAKE_ENABLED and Vector2(cx - LAKE_CENTER.x, cz - LAKE_CENTER.z).length() \
				< LAKE_RADIUS * 1.4 + 5.0:
			continue
		if near_river(cx, cz, 10.0):
			continue                      # руда не в воде и не на берегу
		if _is_reserved(cx, cz, 8.0):
			continue                      # пятачок базы — не занимать
		if _in_base_zone(cx, cz, 6.0):
			continue                      # зона базы — фиксированный паттерн (ТЗ 11.10.2026)
		var too_close := false
		for q in centers:
			if Vector2(cx, cz).distance_to(q) < 16.0:
				too_close = true
				break
		if too_close:
			continue
		centers.append(Vector2(cx, cz))
		_spawn_resource_cluster(Vector3(cx, 0.0, cz), res_type)
		placed += 1

# ── ЖИВОПИСНЫЕ КЛАСТЕРЫ КАМНЯ И ЗОЛОТА В УГЛАХ КАРТЫ ─────────────────────────
# По одному кластеру каждого типа возле каждого угла (то есть рядом с базой
# игрока и базой ИИ). Кластер — не россыпь одинаковых кочек, а композиция:
# один КРУПНЫЙ самородок/валун, один средний и два-три мелких осколка вокруг.
# Варианты спрайтов (Gold Stone 1..6 / Rock1..4) разные внутри кластера.
# Центры отсчитываются ОТ УГЛОВ ПОЛЯ по каждой оси: карта прямоугольная,
# и общий множитель здесь дал бы кучи посреди поля по короткой оси
const CORNER_RES_INSET := 22.0
## Функция, а не константа: полуоси карты — статические поля (масштаб карты)
static func corner_res_centers() -> Array:
	return [
		Vector3(-MAP_HALF_X + CORNER_RES_INSET, 0.0, -MAP_HALF_Z + CORNER_RES_INSET),
		Vector3( MAP_HALF_X - CORNER_RES_INSET, 0.0, -MAP_HALF_Z + CORNER_RES_INSET),
		Vector3(-MAP_HALF_X + CORNER_RES_INSET, 0.0,  MAP_HALF_Z - CORNER_RES_INSET),
		Vector3( MAP_HALF_X - CORNER_RES_INSET, 0.0,  MAP_HALF_Z - CORNER_RES_INSET),
	]
# ── СОСТАВ КУЧИ: СЛУЧАЙНЫЙ ПРЕСЕТ ───────────────────────────────────────────
# Куча — не решётка и не цепочка, а СНОП: крупные куски в середине, мелочь
# осыпью вокруг, всё с плотным перекрытием. Три разных набора дают кучам
# заметно разную форму и «вес».
## КУЧИ СТАЛИ ЖИРНЕЕ И БОГАЧЕ. Прежние наборы (1-3 крупных куска и горстка
## мелочи) выглядели как случайно оброненные камешки. Теперь в каждой куче
## заметное ядро из крупных самородков и щедрая осыпь вокруг — жила читается
## как месторождение, к которому есть смысл вести бригаду
const CLUSTER_PRESETS := [
	{"big": 3, "mid": 4, "small": 8},
	{"big": 5, "mid": 4, "small": 5},
	{"big": 4, "mid": 2, "small": 10},
]

# ═════════════════════════════════════════════════════════════════════════════
# ФИКСИРОВАННЫЕ ШАБЛОНЫ КУЧИ (заказ владельца: «не сплошная куча, а отдельные
# читаемые куски рядом»)
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО БЫЛО. Куски раскидывались случайно по диску (r = R·√u) с проверкой
# просвета в PIECE_MIN_GAP = 0.42 м — заведомо МЕНЬШЕ их собственных радиусов,
# то есть перекрытие было целью. Плюс на золоте радиус дополнительно сжимался
# (GOLD_SPREAD_TIGHTEN). В сумме полтора десятка квадов ложились друг на друга
# и читались как нагромождение, а не как месторождение.
#
# ЧТО СТАЛО. Раскладка — РУЧНАЯ и постоянная: каждый шаблон это готовая
# композиция «крупные в ядре, средние по бокам, мелочь по краям», где расстояния
# между центрами заведомо больше половины ширины соседей. Куски соприкасаются,
# но ни один не наезжает на другой. Разнообразие даётся не случайным разбросом,
# а выбором шаблона, поворотом всей композиции и зеркалом — форма кучи при этом
# остаётся опрятной при любом розыгрыше.
#
# Координаты в метрах относительно центра кучи: [x, z, класс].
#
# ═════════════════════════════════════════════════════════════════════════════
# КУСКОВ В КУЧЕ РОВНО ВДВОЕ БОЛЬШЕ (заказ владельца: «золото выглядит скудно,
# добавить ровно в два раза, чтобы это был целый кластер»)
# ═════════════════════════════════════════════════════════════════════════════
# Все три шаблона выросли с 8 кусков до 16, и — что важнее — СОСТАВ ПО КЛАССАМ
# удвоен ровно: было 2 крупных + 3 средних + 3 мелких в каждом, стало 4 + 6 + 6
# (у «Гряды» 4 + 7 + 5).
#
# ЗАПАС КУЧИ ОТ ЧИСЛА КУСКОВ БОЛЬШЕ НЕ ЗАВИСИТ. Раньше зависел: запас куска
# задавался классом, и «вдвое больше кусков» автоматически означало вдвое больше
# ресурса. Теперь у кучи ОДИН общий пул из конфига (см. MineCluster и
# unit_stats_config.DEFAULT_CLUSTER_GOLD), а раскладка отвечает только за то,
# как месторождение выглядит и насколько крупным читается. Это и есть развязка,
# ради которой всё делалось: вид правится здесь, баланс — там.
#
# Размах композиции при этом вырос гораздо слабее, чем вдвое (примерно 5.2×2.1 м
# → 5.7×2.6 м): куски добавлены НЕ вширь, а вторым и третьим рядом по глубине.
# Расползись куча вдвое по обеим осям — она перестала бы быть кучей и накрыла бы
# полполяны, а кольца слотов соседних кусков (ResourceNode.slot_radius) и так
# смыкаются, то есть бригаде есть где встать.
#
# ПРАВИЛО РАССТОЯНИЙ ТО ЖЕ, ЧТО И БЫЛО, и оно проверено попарно: центр соседа
# не должен попадать внутрь силуэта куска. Практически это ≥1.05 м между
# крупными, ≥0.95 м крупный-средний, ≥0.85 м между средними и ≥0.7 м до мелкого.
# Куски соприкасаются и перекрываются краями (так куча и читается как навал), но
# ни один не садится другому в середину
# ═════════════════════════════════════════════════════════════════════════════
# СОСТАВ ПЕРЕВЁРНУТ С «МАССЫ КРУПНЯКА» НА «РОССЫПЬ» (заказ владельца, сент.
# 2026: «1-2 крупных самородка, пара средних и мелкие вокруг, вместо единой
# слипшейся массы»). Координаты кусков НЕ ТРОНУТЫ — проверенные попарные
# просветы сохраняются, — понижены только КЛАССЫ: крупных стало 1-2, средних
# 3, всё остальное ушло в мелочь. Запас кучи от этого не меняется вовсе
# (он общий, из конфига), меняется только чтение композиции: одно-два ядра
# и осыпь, а не сплошной навал одинаково больших глыб
# ═════════════════════════════════════════════════════════════════════════════
const CLUSTER_LAYOUTS := [
	# «Гряда» — вытянутая жила: два крупных в сердце цепи, средние по оси,
	# мелочь двумя рядами сверху и снизу
	[
		[-2.78,  0.18, "small"], [-1.75, -0.15, "mid"],  [-0.65,  0.15, "big"],
		[ 0.50, -0.15, "big"],   [ 1.60,  0.20, "mid"],  [ 2.60, -0.15, "small"],
		[-1.95,  1.15, "small"], [-0.85,  1.25, "mid"],  [ 0.30,  1.15, "small"],
		[ 1.30,  1.20, "small"], [ 2.15,  1.05, "small"],
		[-1.20, -1.25, "small"], [ 0.00, -1.30, "small"],[ 1.10, -1.20, "small"],
		[-2.20, -1.15, "small"], [ 2.95,  0.65, "small"],
	],
	# «Гнездо» — компактное ядро с осыпью: пара крупных кустом, средние
	# обходят их, мелочь осыпалась по краю
	[
		[ 0.00,  0.00, "big"],   [ 1.15,  0.25, "big"],  [ 0.55, -1.00, "mid"],
		[-1.10,  0.35, "mid"],   [ 1.85, -0.65, "small"],[-0.60, -1.20, "small"],
		[ 1.70,  1.20, "small"], [-1.80, -0.55, "mid"],  [ 0.35,  1.15, "small"],
		[-0.90,  1.35, "small"], [ 2.55,  0.35, "small"],[-2.25,  0.75, "small"],
		[ 1.45, -1.75, "small"], [-1.55, -1.55, "small"],[ 0.60,  2.05, "small"],
		[-2.30, -1.35, "small"],
	],
	# «Россыпь» — редкая цепочка вдоль склона: единственный крупный в узле
	# цепи, средние по бокам, остальное — искры
	[
		[-3.05, -0.15, "small"], [-2.00,  0.30, "mid"],  [-0.85, -0.10, "big"],
		[ 0.30,  0.25, "mid"],   [ 1.45, -0.10, "mid"],  [ 2.50,  0.30, "small"],
		[ 3.45, -0.20, "small"], [-1.45,  1.30, "small"],[ 0.90,  1.25, "small"],
		[-0.30, -1.25, "small"], [-2.45, -1.15, "small"],[ 1.95, -1.20, "small"],
		[-0.35,  1.35, "small"], [ 2.05,  1.20, "small"],[ 0.75, -1.30, "small"],
		[ 3.20,  1.05, "small"],
	],
]

## ── ПЛОТНАЯ КУЧА ЗОЛОТА (ТЗ 30.10.2026, скриншот 18:32) ─────────────────
## Общие шаблоны («Гряда», «Россыпь») растягивали золото облаком искр. Золото
## ложится навалом: крупные самородки впритык в ядре, средние подпирают их,
## мелочь осыпалась у подножия. Ручка perf_config.gold_dense_heap
const GOLD_LAYOUTS := [
	# «Курган» — пять крупных впритык, средние вокруг, осыпь у подножия
	[
		[ 0.00,  0.00, "big"],   [ 0.95,  0.10, "big"],  [-0.95,  0.15, "big"],
		[ 0.45, -0.70, "big"],   [-0.50, -0.65, "big"],  [ 1.55, -0.55, "mid"],
		[-1.55, -0.45, "mid"],   [ 0.05,  0.85, "mid"],  [ 1.45,  0.80, "mid"],
		[-1.40,  0.85, "mid"],   [ 2.10,  0.20, "small"],[-2.05,  0.10, "small"],
		[ 0.75,  1.35, "small"], [-0.70,  1.40, "small"],[ 0.00, -1.30, "small"],
	],
	# «Два холма» — два тесных узла крупных, перемычка из средних
	[
		[-0.75,  0.00, "big"],   [-1.45, -0.45, "big"],  [ 0.80,  0.10, "big"],
		[ 1.40, -0.50, "big"],   [ 0.00, -0.35, "mid"],  [-0.05,  0.55, "mid"],
		[-1.95,  0.35, "mid"],   [ 2.00,  0.35, "mid"],  [-0.95,  0.95, "small"],
		[ 0.95,  1.00, "small"], [-2.40, -0.40, "small"],[ 2.45, -0.30, "small"],
		[ 0.00,  1.25, "small"], [-0.30, -1.15, "small"],[ 0.45, -1.15, "small"],
	],
	# «Навал у жилы» — крупные с одного края, осыпь к другому
	[
		[-0.60,  0.00, "big"],   [ 0.30,  0.05, "big"],  [-0.15, -0.70, "big"],
		[ 1.10, -0.40, "mid"],   [-1.40, -0.30, "mid"],  [ 1.05,  0.55, "mid"],
		[-0.90,  0.80, "mid"],   [ 0.10,  0.85, "small"],[ 1.75,  0.15, "small"],
		[ 2.20,  0.70, "small"], [-1.95,  0.35, "small"],[ 0.70, -1.15, "small"],
		[-0.80, -1.20, "small"], [ 1.55,  1.15, "small"],
	],
]
## Размах плотной кучи золота (общие шаблоны — LAYOUT_SPAN_GOLD)
const LAYOUT_SPAN_GOLD_HEAP := 0.72

## ── ВАРИАНТ РИСУНКА ПРИВЯЗАН К КЛАССУ ───────────────────────────────────────
## Варианты заполняют свой кадр очень по-разному (Gold Stone 1 — 20% высоты,
## Gold Stone 6 — 57%; Rock1 — 38%, Rock4 — 61%). Пока вариант брался случайно,
## кусок класса "big" мог получить мелко нарисованный самородок, и до целевой
## высоты его дотягивал ЗУМ — то самое «крупнопиксельное растяжение». Теперь
## крупный класс берёт крупно НАРИСОВАННЫЕ варианты, мелкий — мелкие: размер
## делается артом, а зум остаётся в узком коридоре (ResourceNode.ZOOM_MAX)
const ORE_VARIANT_POOLS := {
	Constants.RESOURCE_GOLD:  {"big": [5, 6], "mid": [3, 4], "small": [1, 2]},
	Constants.RESOURCE_STONE: {"big": [2, 4], "mid": [1, 3], "small": [1, 3]},
}

# ── КЛАСС КУСКА — ЭТО ТЕПЕРЬ ТОЛЬКО РАЗМЕР ───────────────────────────────────
# Раньше здесь же лежал ЗАПАС куска (amount), и суммарный запас кучи получался
# как сумма по её составу: «добавить золота» означало править РАСКЛАДКУ, то есть
# внешний вид, и наоборот — правка вида молча меняла баланс. Запас переехал в
# конфиг единой цифрой на кучу (unit_stats_config.DEFAULT_CLUSTER_GOLD/_STONE,
# см. MineCluster), и поле amount отсюда убрано, а не оставлено выключенным:
# неиспользуемое число в балансной таблице рано или поздно кто-нибудь правит,
# ожидая эффекта. Заодно убраны jitter и spread — их перестала читать раскладка,
# когда та стала шаблонной (см. CLUSTER_LAYOUTS)
const PIECE_CLASSES := {
	"big":   {"scale": 1.60},
	"mid":   {"scale": 1.05},
	"small": {"scale": 0.62},
}

# Минимальный просвет между центрами кусков: намеренно МЕНЬШЕ их радиусов,
# чтобы спрайты перекрывались и куча читалась как единый навал, а не как
# аккуратно расставленные по кругу отдельные камни
const PIECE_MIN_GAP := 0.42

## НАСКОЛЬКО КУЧА ЗОЛОТА ТЕСНЕЕ КАМЕННОЙ — ДВА ОТДЕЛЬНЫХ МНОЖИТЕЛЯ.
##
## Раньше был один общий GOLD_CLUSTER_TIGHTEN = 0.55, применённый и к spread
## (радиус разброса), и к min_gap (просвет между центрами) СРАЗУ. Причина
## была верной — самородки мельче нарисованы, чем глыбы камня, и на радиусе
## камня расползались в редкую россыпь искр — но лекарство задело не то:
## сжатие РАДИУСА у пары десятков кусков "big"/"mid" в куче схлопывало их
## почти в одну точку, и billboard-квады (каждый ~2.5×size_scale м, у "big"
## все 4 м) укладывались друг на друга не вширь, а стопкой — с камеры кажется
## не куча, а «высокий узкий столб». ResourceNode._maybe_load_sprite теперь
## САМ раздувает квад так, чтобы нарисованный кусок был стабильного видимого
## размера независимо от того, сколько пустого поля вокруг него на холсте —
## лекарство от «искр» больше не нужно радиусу, только просвету между
## центрами (перекрытие спрайтов по-прежнему нужно для читаемости навала)
## РАЗМАХ ГОТОВОЙ КОМПОЗИЦИИ (см. CLUSTER_LAYOUTS). Заменил прежние
## GOLD_SPREAD_TIGHTEN / GOLD_GAP_TIGHTEN: сжимать было нечего — раскладка
## теперь не случайная, и «просвета между центрами» как параметра не
## существует. Осталось одно число на тип: у золота куски мельче, поэтому и
## композиция чуть плотнее
const LAYOUT_SPAN_STONE := 0.75
const LAYOUT_SPAN_GOLD  := 0.82

# ═════════════════════════════════════════════════════════════════════════════
# РЕЕСТР КУЧ (КЛАСТЕРОВ)
# ═════════════════════════════════════════════════════════════════════════════
# Куча всегда была только композицией на экране: куски рождались одним вызовом
# и тут же становились друг другу чужими. Из-за этого «выработал жилу — возьми
# соседнюю» было НЕВЫПОЛНИМО в принципе: единственный поиск, который существовал
# (find_nearest_resource), идёт по всей группе resource_nodes и честно отдаёт
# ближайший кусок ХОТЬ НА ДРУГОМ КОНЦЕ КАРТЫ. Рабочий уходил за горизонт не по
# ошибке — ему просто нечем было отличить «свою» кучу от чужой.
#
# id → {"type": int, "center": Vector3, "radius": float}. Заполняет
# _spawn_resource_cluster, читают Worker (авто-цикл) и подсветка наведения
var res_clusters: Dictionary = {}
var _cluster_seq: int = 0

## Запас радиуса овала подсветки поверх габарита по ЦЕНТРАМ кусков: крайний
## самородок нарисован шире своей точки, и овал по голым центрам обрезал бы его
const CLUSTER_RIM := 1.6

# ── РЕСУРСЫ БАЗЫ ─────────────────────────────────────────────────────────────
# Золото и камень стоят РЯДОМ с замком, но на расчищенном кольце: достаточно
# близко, чтобы рабочие не бегали через полкарты, и достаточно далеко, чтобы
# ни одна куча не пересекалась ни с замком, ни с соседней кучей.
# Ставятся с ТЫЛЬНОЙ стороны базы (от центра карты), чтобы не загораживать
# плац перед замком, откуда выходят войска.
# Радиус чистой земли вокруг СВОЕЙ кучи руды: жила не должна зарастать лесом
const BASE_ORE_CLEAR := 4.5

## Детерминированные точки двух базовых куч: [золото, камень].
## Вынесено в отдельную функцию, чтобы _setup_reserved_zones() могла занять их
## ДО посадки леса, а _add_base_resource_clusters() поставила туда же кучи.
func _base_resource_spots(anchor: Vector3) -> Array:
	var out: Array = []
	for e in _base_resource_plan(anchor):
		out.append((e as Dictionary)["p"])
	return out

## ── ФИКСИРОВАННЫЙ ПАТТЕРН РЕСУРСОВ СТАРТОВОЙ ЗОНЫ (ТЗ 11.10.2026, ч. 1 п. 4) ─
## У каждой базы (игрок и красный) РОВНО 2 золота и 2 камня:
##   • 1 золото и 1 камень возле крепости (прежнее кольцо BASE_RESOURCE_DIST);
##   • 2-й камень — в правом верхнем углу зоны базы (у стены, к внешней кромке);
##   • 2-е золото — в правом нижнем углу зоны (у стены, к центру карты).
## Зона базы — прямоугольник от углов карты до лесной стены (WALL_RIGHT_DX по
## X, WALL_BOTTOM_DZ по Z от якоря). Красный — зеркало игрока по Z: «верх»
## у него — его внешняя кромка, «низ» — к центру карты. Случайные кучи
## (_scatter_clusters) и угловые кучи карты в зоны баз больше не ложатся
## (_in_base_zone), поэтому паттерн не размывается розыгрышем
const BASE_ZONE_CORNER_INSET := 14.0
func _base_resource_plan(anchor: Vector3) -> Array:
	var outward := anchor - Vector3.ZERO
	outward.y = 0.0
	if outward.length() < 0.01:
		outward = Vector3.FORWARD
	outward = outward.normalized()
	var base_ang := atan2(outward.z, outward.x)
	var out: Array = []
	var near_types := [Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE]
	var k := 0
	# Две кучи у крепости разведены на 70° по кольцу: между ними остаётся проход
	for delta_deg in [-35.0, 35.0]:
		var ang: float = base_ang + deg_to_rad(delta_deg)
		var px: float = clampf(anchor.x + cos(ang) * BASE_RESOURCE_DIST, -MAP_CLAMP_X, MAP_CLAMP_X)
		var pz: float = clampf(anchor.z + sin(ang) * BASE_RESOURCE_DIST, -MAP_CLAMP_Z, MAP_CLAMP_Z)
		out.append({"p": Vector3(px, 0.0, pz), "t": near_types[k]})
		k += 1
	# Углы зоны у стены: X — у правой стены, Z — у внешней кромки / у нижней
	# стены (знак — от того, к какой кромке карты прижата база)
	var sz: float = signf(anchor.z) if absf(anchor.z) > 0.01 else -1.0
	var wall_x: float = anchor.x + WALL_RIGHT_DX - BASE_ZONE_CORNER_INSET
	var outer_z: float = sz * (MAP_HALF_Z - BASE_ZONE_CORNER_INSET)
	var inner_z: float = anchor.z - sz * (WALL_BOTTOM_DZ - BASE_ZONE_CORNER_INSET)
	out.append({"p": Vector3(wall_x, 0.0, outer_z), "t": Constants.RESOURCE_STONE})
	out.append({"p": Vector3(wall_x, 0.0, inner_z), "t": Constants.RESOURCE_GOLD})
	return out

## Точка в стартовой зоне игрока или красного (прямоугольник угол карты — стена)
func _in_base_zone(x: float, z: float, margin: float = 0.0) -> bool:
	for anchor in [PLAYER_BASE_ANCHOR, ENEMY_BASE_ANCHOR]:
		var a: Vector3 = anchor
		var sz: float = signf(a.z)
		if x > a.x + WALL_RIGHT_DX + margin:
			continue
		var inner: float = a.z - sz * WALL_BOTTOM_DZ
		if (z - inner) * sz >= -margin:
			return true
	return false

func _add_base_resource_clusters(anchor: Vector3) -> void:
	for e in _base_resource_plan(anchor):
		var p: Vector3 = (e as Dictionary)["p"]
		var t: int = int((e as Dictionary)["t"])
		# ── БАЗОВАЯ ЖИЛА СПАВНИТСЯ ВСЕГДА (заказ спринта 17) ────────────────
		# Точка в воде прежде ПРОПУСКАЛА кучу целиком — партия без золота у
		# базы. Теперь точка уводится на ближайшую сушу, а после посадки
		# проверяется, что хоть один кусок встал; нет — ставится одиночный
		if is_water(p.x, p.z):
			p = GameManager.land_target(p)
		# Пятачок уже зарезервирован (см. _setup_reserved_zones), но чужие
		# спавнеры могли поставить сюда что-то ДО резерва — подчищаем
		_clear_area_of_resources(p, BASE_ORE_CLEAR)
		_spawn_resource_cluster(p, t, true)
		if _resource_pieces_near(p, BASE_ORE_CLEAR * 1.5, t) == 0:
			var node := ResourceNode.new()
			node.resource_type = t
			_world.add_child(node)
			node.global_position = Vector3(p.x, get_terrain_height(p.x, p.z), p.z)
			node.add_to_group("resource_nodes")

## Сколько кусков ресурса данного типа лежит в радиусе r от точки
func _resource_pieces_near(p: Vector3, r: float, res_type: int) -> int:
	var n := 0
	for rn in get_tree().get_nodes_in_group("resource_nodes"):
		var node := rn as ResourceNode
		if node == null or not is_instance_valid(node) or node.resource_type != res_type:
			continue
		if Vector2(node.global_position.x - p.x, node.global_position.z - p.z).length() <= r:
			n += 1
	return n

# ── ЛЕСНОЙ КАРМАН ВОКРУГ БАЗЫ (ПОДКОВА) ──────────────────────────────────────
# Замок прикрыт густым лесом с ТРЁХ сторон, а перед ним остаётся открытый плац
# под выход войск и стройплощадки. Открытая сторона смотрит в центр карты —
# туда, откуда придёт противник и куда пойдут свои отряды.
# Общая генерация леса при этом не трогается: это ДОПОЛНИТЕЛЬНАЯ полоса.
const POCKET_INNER   := 13.0   # ближе этого к замку деревьев нет (плац + стройка)
const POCKET_OUTER   := 23.0   # внешний край полосы
const POCKET_OPEN_DEG := 120.0 # ширина открытого сектора перед замком
const POCKET_TREES   := 74     # попыток посадки на одну базу

func _add_base_forest_pocket(anchor: Vector3) -> void:
	# Открытая сторона — в центр карты
	var to_center := Vector3.ZERO - anchor
	to_center.y = 0.0
	if to_center.length() < 0.01:
		to_center = Vector3.FORWARD
	var open_ang := atan2(to_center.z, to_center.x)
	var half_open := deg_to_rad(POCKET_OPEN_DEG * 0.5)

	var placed: Array = []
	for _i in range(POCKET_TREES):
		# Угол В ПОДКОВЕ: равномерно по закрытым 240°, мимо открытого сектора
		var t := randf() * (TAU - half_open * 2.0)
		var ang := open_ang + half_open + t
		# Радиус со случайным разбросом — край полосы рваный, не циркульный
		var r := randf_range(POCKET_INNER, POCKET_OUTER)
		var px: float = anchor.x + cos(ang) * r
		var pz: float = anchor.z + sin(ang) * r
		# ГРАНИЦА — ЧЕРЕЗ _fits_in_map, ПО КАЖДОЙ ОСИ СВОЕЙ ПОЛУОСЬЮ.
		# Здесь стоял общий литерал 76.0 — остаток квадратной карты 75 м.
		# После перехода на прямоугольник 260×146.25 базы уехали в углы
		# (|x| якоря = 106), и условие |px| > 76 отбраковывало КАЖДОЕ дерево
		# подковы у обеих баз: все 74 попытки на базу давали ноль
		# посадок, замок стоял в чистом поле (замер qa_world3: в закрытых
		# секторах кольца оставались только деревья углового массива).
		# Заодно 76.0 было БОЛЬШЕ полуоси Z (73.125) — по короткой оси тот же
		# литерал, наоборот, выпускал бы деревья за край поля
		if not _fits_in_map(px, pz):
			continue
		if veg_river_blocked(px, pz):
			continue
		if _is_reserved(px, pz):
			continue
		# Плотно, но без совпадений стволов
		var cand := Vector2(px, pz)
		var ok := true
		for q in placed:
			if cand.distance_to(q) < 1.25:
				ok = false
				break
		if not ok:
			continue
		placed.append(cand)
		var tree := ResourceNode.new()
		tree.resource_type = Constants.RESOURCE_WOOD
		tree.remaining     = randf_range(480.0, 720.0) * TREE_WOOD_MULT
		tree.tree_variant  = randi_range(1, 4)
		_world.add_child(tree)
		tree.global_position = Vector3(px, get_terrain_height(px, pz), pz)

func _add_corner_resource_clusters() -> void:
	for c in corner_res_centers():
		var center: Vector3 = c
		# Углы стартовых зон — фиксированный паттерн 2 + 2 (ТЗ 11.10.2026)
		if _in_base_zone(center.x, center.z):
			continue
		# Угол вражеской базы: отодвигаем кластеры, чтобы не зарасти плац,
		# откуда выходят отряды (замок ИИ стоит в 55,55)
		if center.x > 0.0 and center.z > 0.0:
			center += Vector3(10.0, 0.0, -4.0)
		# Центр кластера отодвигаем от базы ЦЕЛИКОМ, а не режем по куску:
		# иначе угловая куча вставала вплотную к границе safe zone «откушенным»
		# краем и держалась только на пер-кусочной отсечке
		var gold_c := center + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
		if not _is_reserved(gold_c.x, gold_c.z, 8.0):
			_spawn_resource_cluster(gold_c, Constants.RESOURCE_GOLD)
		# Камень — поодаль от золота, чтобы кучи читались раздельно
		var away: float = -1.0 if center.x > 0.0 else 1.0
		var stone_c := center + Vector3(randf_range(9, 14) * away, 0, randf_range(-5, 5))
		if not _is_reserved(stone_c.x, stone_c.z, 8.0):
			_spawn_resource_cluster(stone_c, Constants.RESOURCE_STONE)

# Одна КУЧА: снопом, с плотным перекрытием и случайным составом.
# Крупные куски садятся у самого центра, средние чуть шире, мелочь — осыпью
# по краю. Куча слегка сплюснута в случайную сторону (эллипс), поэтому две
# соседние кучи никогда не выглядят одинаково.
# ignore_reserved = true — куча ставится В зарезервированный пятачок. Так
# спавнятся СВОИ базовые жилы: их пятачок занят специально под них (лес туда
# не лезет), и общая проверка _is_reserved отвергла бы каждый кусок.
func _spawn_resource_cluster(center: Vector3, res_type: int, ignore_reserved: bool = false) -> void:
	# ── РАСКЛАДКА БЕРЁТСЯ ИЗ ГОТОВОГО ШАБЛОНА (см. CLUSTER_LAYOUTS) ─────────
	# Разнообразие даёт выбор шаблона, поворот всей композиции и зеркало по X —
	# но НЕ случайный разброс кусков: именно он и сваливал их в кашу
	var dense: bool = res_type == Constants.RESOURCE_GOLD and _Opt.gold_dense_heap
	var layouts: Array = GOLD_LAYOUTS if dense else CLUSTER_LAYOUTS
	var layout: Array = layouts[randi() % layouts.size()]
	var rot: float = randf() * TAU
	var mirror: float = -1.0 if randf() < 0.5 else 1.0
	var ca := cos(rot)
	var sa := sin(rot)
	# Золото нарисовано мельче камня, поэтому его композиция чуть теснее.
	# Это ОДИН множитель на всю раскладку — форма кучи от него не меняется,
	# меняется только её общий размах
	var span: float = LAYOUT_SPAN_GOLD if res_type == Constants.RESOURCE_GOLD \
		else LAYOUT_SPAN_STONE
	if dense:
		span = LAYOUT_SPAN_GOLD_HEAP

	# ── КУЧА ПОЛУЧАЕТ НОМЕР И ПОПАДАЕТ В РЕЕСТР ─────────────────────────────
	# Ровно здесь, а не в ResourceNode: только эта функция вообще знает, что
	# полтора десятка узлов — одна куча. Дальше по номеру живут и авто-цикл
	# рабочего (выработал кусок — берёт соседний В СВОЕЙ куче), и зелёный овал
	# подсветки (он рисуется под кучей целиком, а не под одним самородком)
	_cluster_seq += 1
	var cid: int = _cluster_seq
	var placed_pts: Array = []
	var placed_nodes: Array = []

	for entry in layout:
		var e: Array = entry
		var lx: float = float(e[0]) * mirror * span
		var lz: float = float(e[1]) * span
		var cls_id: String = e[2]
		var pc: Dictionary = PIECE_CLASSES[cls_id]
		# Поворот композиции целиком
		var px: float = center.x + lx * ca - lz * sa
		var pz: float = center.z + lx * sa + lz * ca
		if is_water(px, pz):
			continue
		# Куски, попавшие на пятачок базы, не ставим — замок не должен
		# торчать из кучи камней
		if not ignore_reserved and _is_reserved(px, pz):
			continue
		var node := ResourceNode.new()
		node.resource_type = res_type
		# ── РАЗМЕР СТРОГО ПО КЛАССУ, БЕЗ СЛУЧАЙНОГО РАЗБРОСА ───────────────
		# Здесь стоял `base_scale * randf_range(1 - jitter, 1 + jitter)`, то
		# есть каждый кусок домножался на своё случайное число. Для пиксельного
		# арта это ровно то «процедурное масштабирование», от которого рисунок
		# и плыл: дробный масштаб пересэмплирует текселы неравномерно.
		# Разными куски делают ТРИ КЛАССА и 4-6 вариантов рисунка в каждом —
		# этого хватает, чтобы двух одинаковых рядом не стояло
		var sc: float = pc.get("scale", 1.0)
		node.size_scale  = sc
		# ЗАПАС КУСКУ БОЛЬШЕ НЕ ВЫДАЁТСЯ. Он общий на всю кучу и приходит из
		# конфига (_UStats.cluster_stock ниже); здесь только затравка, чтобы
		# узел до сборки кучи не считался выработанным. Дальше его remaining
		# держит MineCluster — как зеркало общего остатка
		node.remaining   = 1.0
		# Вариант рисунка — из пула СВОЕГО класса (см. ORE_VARIANT_POOLS):
		# крупный кусок обязан быть крупно нарисованным, а не надутым зумом
		var pools: Dictionary = ORE_VARIANT_POOLS.get(res_type, {})
		var pool: Array = pools.get(cls_id, [])
		node.res_variant = int(pool[randi() % pool.size()]) if not pool.is_empty() else 0
		node.cluster_id  = cid
		_world.add_child(node)
		node.global_position = Vector3(px, get_terrain_height(px, pz), pz)
		placed_pts.append(Vector2(px, pz))
		placed_nodes.append(node)

	# Габариты кучи считаются по РЕАЛЬНО ПОСТАВЛЕННЫМ кускам, а не по шаблону:
	# часть его точек отбраковывается водой и пятачком базы, и куча у берега
	# честно оказывается меньше и смещённой. Овал подсветки обязан лечь на то,
	# что стоит на карте, а не на то, что задумывалось
	if placed_pts.is_empty():
		_cluster_seq -= 1          # куча не состоялась — номер не расходуем
		return
	var cmin := Vector2(INF, INF)
	var cmax := Vector2(-INF, -INF)
	for p in placed_pts:
		var pv: Vector2 = p
		cmin.x = minf(cmin.x, pv.x); cmin.y = minf(cmin.y, pv.y)
		cmax.x = maxf(cmax.x, pv.x); cmax.y = maxf(cmax.y, pv.y)
	var mid_pt: Vector2 = (cmin + cmax) * 0.5
	var half: Vector2 = (cmax - cmin) * 0.5
	# ── ОВАЛ ПО ОСИ КУЧИ (ТЗ 21.11.2026, п. 4, ручка ore_oval_rot) ──────────
	# Раскладка повёрнута на случайный угол, и габарит по осям мира у кучи,
	# лёгшей наискось, выходил квадратом — подсветка становилась кругом
	# («в половине случаев»). Габарит берётся в осях самой раскладки
	var lmin := Vector2(INF, INF)
	var lmax := Vector2(-INF, -INF)
	for p in placed_pts:
		var dv: Vector2 = (p as Vector2) - Vector2(center.x, center.z)
		var lv := Vector2(dv.x * ca + dv.y * sa, -dv.x * sa + dv.y * ca)
		lmin.x = minf(lmin.x, lv.x); lmin.y = minf(lmin.y, lv.y)
		lmax.x = maxf(lmax.x, lv.x); lmax.y = maxf(lmax.y, lv.y)
	var lmid: Vector2 = (lmin + lmax) * 0.5
	var ohalf: Vector2 = (lmax - lmin) * 0.5
	if ohalf.x >= ohalf.y:
		ohalf.x = maxf(ohalf.x, ohalf.y * HOVER_ORE_ASPECT)
	else:
		ohalf.y = maxf(ohalf.y, ohalf.x * HOVER_ORE_ASPECT)
	var oc := Vector2(center.x + lmid.x * ca - lmid.y * sa, center.z + lmid.x * sa + lmid.y * ca)
	var mid3 := Vector3(mid_pt.x, get_terrain_height(mid_pt.x, mid_pt.y), mid_pt.y)
	# ── ГРЯДА ОБСАЖИВАЕТСЯ КУСТАМИ (заказ владельца) ────────────────────────
	# Здесь, а не в _spawn_bushes: только тут известны фактические габариты
	# поставленной кучи, а сажать надо ПО ЕЁ КРАЮ. Общие заросли к этому
	# моменту ещё не расставлены вовсе — их черёд позже, в _generate_world
	_scatter_cluster_bushes(mid_pt, half)

	# ── КУЧА СОБИРАЕТСЯ В ЕДИНЫЙ ОБЪЕКТ ─────────────────────────────────────
	# Ровно здесь, и только здесь: это единственное место, которое знает, что
	# полтора десятка узлов — одна жила. Ёмкость приходит из конфига одной
	# цифрой, а не складывается из запасов кусков (см. unit_stats_config.
	# DEFAULT_CLUSTER_GOLD): раньше «добавить золота» означало править РАСКЛАДКУ,
	# то есть внешний вид, и наоборот
	var kind: String = "gold" if res_type == Constants.RESOURCE_GOLD else "stone"
	var mine = _MineCluster.new()
	mine.setup(cid, res_type, mid3, half, CLUSTER_RIM,
		_UCfg.cluster_stock(kind), placed_nodes)
	for n in placed_nodes:
		(n as ResourceNode)._mine = mine

	res_clusters[cid] = {
		"type": res_type,
		"center": mid3,
		# Радиус — по большей полуоси плюс силуэт крайнего куска: подсветка и
		# поиск «в своей куче» обязаны накрывать нарисованное, а не только центры
		"radius": maxf(half.x, half.y) + CLUSTER_RIM,
		# Полуоси по отдельности: подсветка рисует ОВАЛ по форме кучи, а не круг
		# по её наибольшему габариту. Куча вытянутая («Гряда», «Россыпь»), и круг
		# по длинной оси захватил бы половину поляны рядом с ней
		"half": half,
		# Сам объект кучи. Реестр остаётся словарём (его геометрию читают
		# подсветка и поиск «в своей куче»), а логика добычи живёт здесь
		"mine": mine,
		# Овал подсветки в осях раскладки (ore_oval_rot)
		"oval_c": Vector3(oc.x, get_terrain_height(oc.x, oc.y), oc.y),
		"oval_half": ohalf,
		"oval_rot": rot,
	}

## ═════════════════════════════════════════════════════════════════════════════
## ДЕРЕВНЯ ГОБЛИНОВ — ПРАВЫЙ ВЕРХНИЙ УГОЛ
## ═════════════════════════════════════════════════════════════════════════════
## Хижины и стартовые отряды. Состав орды, численность каждого отряда и его
## РАНГ ПРИ РОЖДЕНИИ лежат одной таблицей — goblin_config.START_SQUADS; вновь
## нанятые ранга не получают вовсе (заказ владельца).
##
## Отряды спавнятся СРАЗУ и СРАЗУ ЗАСЫПАЮТ: до тридцатой минуты они не тикают
## ни физикой, ни картинкой (см. GoblinAI._set_dormant). Ставить их позже
## нельзя — тысяча бойцов, рождённая одним кадром на тридцатой минуте, дала бы
## фриз ровно в тот момент, когда начинается бой.
func goblin_village_center() -> Vector3:
	if _CMap.on:
		return _CWorld.camp_point(self)
	var a: Vector2 = _GobCfg.VILLAGE_ANCHOR
	var x: float = GEN_HALF_X * a.x
	var z: float = GEN_HALF_Z * a.y
	return Vector3(x, get_terrain_height(x, z), z)

func _spawn_goblin_village() -> void:
	# Массовые стенды деревню выключают — см. perf_config.goblin_village
	if not _Opt.goblin_village:
		return
	# Своя карта без лагеря орды — партия без орды
	if _CMap.on and not _CWorld.has_camp():
		return
	var center := goblin_village_center()
	# ── ЛАГЕРЬ ОРДЫ (ТЗ 11.10.2026, часть 2) ────────────────────────────────
	# В центре — ГЛАВНАЯ ХАТА (вдвое больше хижины, 20 000 запаса, сама
	# чинится): единственное место, где рождаются войска. Хижины — СЕРПОМ выше
	# неё (к -Z, вверх по экрану): дуга радиуса CAMP_ARC_R размахом
	# CAMP_ARC_DEG, они дают еду. Стартовой орды, гарнизона и спящего резерва
	# больше нет: на старте у орды только охрана рудников, войска покупаются за
	# еду и уходят волнами (GoblinAI)
	var chief = _GoblinChiefHut.new()
	chief.faction = Constants.FACTION_GOBLIN
	_world.add_child(chief)
	chief.global_position = Vector3(center.x, get_terrain_height(center.x, center.z), center.z)
	var n: int = _Spawn.CAMP_HUTS
	for i in range(n):
		var t: float = (float(i) / float(maxi(n - 1, 1)) - 0.5) * deg_to_rad(_Spawn.CAMP_ARC_DEG)
		var px: float = center.x + sin(t) * _Spawn.CAMP_ARC_R
		var pz: float = center.z - cos(t) * _Spawn.CAMP_ARC_R
		# Хижина серпа целиком в полотне карты (ТЗ 17.12.2026, map_bounds_strict):
		# лагерь у кромки своей карты ставил крайние хижины за край
		if _Opt.map_bounds_strict and _CMap.on:
			px = clampf(px, -MAP_HALF_X + _CWorld.HUT_EDGE_PAD, MAP_HALF_X - _CWorld.HUT_EDGE_PAD)
			pz = clampf(pz, -MAP_HALF_Z + _CWorld.HUT_EDGE_PAD, MAP_HALF_Z - _CWorld.HUT_EDGE_PAD)
		var hut = _GoblinHut.new()
		hut.faction = Constants.FACTION_GOBLIN
		_world.add_child(hut)
		hut.global_position = Vector3(px, get_terrain_height(px, pz), pz)
	if goblin_ai != null:
		goblin_ai.setup(self, center, chief)
	_decorate_goblin_camp(center)

## ═════════════════════════════════════════════════════════════════════════════
## ДЕКОР ЛАГЕРЯ ОРДЫ (ТЗ 13.11.2026, ночь)
## ═════════════════════════════════════════════════════════════════════════════
## Кусты внутри лагеря (между хижинами, мимо ворот главной хаты), тыквенные
## поля грядами и густые заросли левее и перед лагерем, «капище» — черепа на
## кольях кольцом вокруг кучи костей — в свободном углу, черепа на кольях у
## входа. ТОЛЬКО КАРТИНКА: общий VegetationRenderer (бакет на текстуру —
## один вызов отрисовки на вид), ни стволов, ни навигации.
## ЖРЕБИЙ — СВОЙ ГЕНЕРАТОР ОТ ЗЕРНА КАРТЫ: общий поток randf() сеет лес и
## руду, и лишний вызов в нём сдвинул бы карту у старых сохранений (по той же
## причине фаза ветра передаётся в plant() явно — иначе он тянет randf())
const CAMP_DECO_SALT := 0x6C6F6262
const CAMP_PUMPKIN_FIELDS := [Vector2(-44.0, 10.0), Vector2(-38.0, 30.0), Vector2(-16.0, 42.0)]
## Стендам: [центр поля, посажено] по каждому тыквенному полю
var camp_field_plants: Array = []
const CAMP_PUMPKIN_FIELDS_WIDE := [Vector2(-58.0, 6.0), Vector2(-30.0, 38.0), Vector2(18.0, 50.0)]
## ТЗ 25.11.2026, п. 1: три поля слиты в одно большое — левее золотого рудника орды
## (смещение от рудника; ручка pumpkin_field_one)
const CAMP_PUMPKIN_ONE_FROM_MINE := Vector2(-30.0, 0.0)
const CAMP_PUMPKIN_ONE_BLOBS := Vector2i(8, 10)   # куртин в большом поле
const CAMP_PUMPKIN_ONE_SPREAD := 15.0              # разлёт куртин от центра, м
const CAMP_THICKETS := [Vector2(-52.0, 24.0), Vector2(-28.0, 46.0), Vector2(-46.0, -4.0), Vector2(4.0, 48.0)]
const CAMP_SHRINE := Vector2(24.0, 22.0)    # «капище» — правый передний угол лагеря
const _SKULL_SPIKES := ["res://assets/factions/orc/Troll/Root Troll/Skull Spike_01.png",
	"res://assets/factions/orc/Troll/Root Troll/Skull Spike_02.png"]
const _TROLL_BONES := ["res://assets/factions/orc/Troll/Root Troll/Bones_01.png",
	"res://assets/factions/orc/Troll/Root Troll/Bones_02.png",
	"res://assets/factions/orc/Troll/Root Troll/Bones_03.png"]
var camp_deco_placed: int = 0        # стендам: сколько штук посажено

func _camp_tex_list(paths: Array) -> Array:
	var out: Array = []
	for p in paths:
		if ResourceLoader.exists(String(p)):
			var t := load(String(p)) as Texture2D
			if t != null:
				out.append(t)
	return out

## Свободна ли точка под декор лагеря: в карте, сухо, без ствола рядом, не на
## пятне хижины, не в воротах главной хаты и не в чужой зоне (своя — можно)
func _camp_spot_ok(x: float, z: float, center: Vector3, huts: Array) -> bool:
	if not _fits_in_map(x, z) or veg_river_blocked(x, z):
		return false
	# Пойма своей карты (ТЗ 15.12.2026, п. 2): «заливной луг» сух при посадке,
	# а паводок по часам заливает его — тыквенное поле плавало в воде. Пойма
	# с полосой 1.5 м — тыква у самой кромки тоже выглядела «в воде»
	if _CMap.on and (_CMap.zone_at(x, z) != 0 or _CMap.zone_at(x + 1.5, z) != 0
			or _CMap.zone_at(x - 1.5, z) != 0 or _CMap.zone_at(x, z + 1.5) != 0
			or _CMap.zone_at(x, z - 1.5) != 0 or _CMap.wet_at(x, z)):
		return false
	if GameManager.trunk_near(x, z, 1.4):
		return false
	for h in huts:
		var hv: Vector3 = h
		if Vector2(x - hv.x, z - hv.z).length() < hv.y:
			return false
	# Ворота главной хаты (рождаются войска, к +Z) — коридор свободен
	if absf(x - center.x) < 5.5 and z > center.z and z < center.z + 22.0:
		return false
	for e in _reserved:
		var d: Dictionary = e
		var c: Vector3 = d["c"]
		if Vector2(c.x - center.x, c.z - center.z).length() < 1.0:
			continue                         # зона самой деревни
		if Vector2(x - c.x, z - c.z).length() < float(d["r"]) + 1.0:
			return false
	return true

## Центр большого поля — на сухой земле вне поймы (ТЗ 15.12.2026, п. 2): поле
## у рудника орды ложилось на «заливной луг» своей карты. Ищем ближайшую точку
## по кольцам, где круг поля (8 проб по краю) сух и вне пойм; нет — прежняя
func _pumpkin_field_dry(fc: Vector2, center: Vector3) -> Vector2:
	if not _CMap.on:
		return fc
	var r: float = CAMP_PUMPKIN_ONE_SPREAD * 0.8
	for ring in range(0, 9):
		var rad: float = float(ring) * 6.0
		var steps: int = 1 if ring == 0 else 12
		for k in range(steps):
			var a: float = TAU * float(k) / float(steps)
			var c := fc + Vector2(cos(a), sin(a)) * rad
			if Vector2(c.x - center.x, c.y - center.z).length() < 14.0:
				continue
			var ok: bool = _fits_in_map(c.x, c.y)
			for j in range(9):
				if not ok:
					break
				var q: Vector2 = c if j == 8 else c + Vector2(cos(TAU * float(j) / 8.0), sin(TAU * float(j) / 8.0)) * r
				if _CMap.zone_at(q.x, q.y) != 0 or GameManager.is_water(q.x, q.y):
					ok = false
			if ok:
				return c
	return fc

func _camp_plant(rng: RandomNumberGenerator, tex: Texture2D, x: float, z: float, h: float,
		mirror: bool = false) -> void:
	if tex == null:
		return
	GameManager.veg.plant(tex, Vector3(x, veg_ground_y(x, z), z), h, _world, rng.randf(), rng.randf(), mirror)
	camp_deco_placed += 1

func _camp_bush_h(rng: RandomNumberGenerator, tex: Texture2D, lo: float, hi: float) -> float:
	return rng.randf_range(lo, hi) / maxf(_BBUtil.frame_aspect(tex), 0.01)

## ── ДИКОЕ ТЫКВЕННОЕ ПОЛЕ (ТЗ 14.11.2026, второе письмо, п. 4) ──────────────
## Гряды читались квадратами. Поле — 2-4 перекрывающиеся КУРТИНЫ-овала со
## своим поворотом; густота падает к краю куртины и гуляет «пятнами» (сумма
## синусов со случайными фазами — мягкий шум без лишних узлов), точки разведены
## отбором Пуассона (тыква от тыквы ≥ 0.8 м, ботва ≥ 0.55), в середине крупнее
## и спелее, по краю — ботва и мелочь, поодаль — одиночки и пара кустов.
## Билборд не поворачивается, поэтому разнообразие даёт зеркало рисунка
## (VegetationRenderer.plant, mirror) и разброс высоты. Жребий — rng лагеря
func _camp_pumpkin_wild(rng: RandomNumberGenerator, fc: Vector2, center: Vector3, huts: Array,
		pumpkins: Array, leaves: Array, bushes: Array, one_big: bool = false) -> void:
	var ph := Vector4(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	var placed: Array = []                       # Vector3(x, z, радиус чистоты)
	var blobs: Array = []                        # [центр, ось, полуоси]
	var nb: int = rng.randi_range(CAMP_PUMPKIN_ONE_BLOBS.x, CAMP_PUMPKIN_ONE_BLOBS.y) if one_big else rng.randi_range(2, 4)
	for _i in range(nb):
		var ba: float = rng.randf() * TAU
		var wide: float = 1.7 if _Opt.pumpkin_fields_wide else 1.0   # куртины поля врозь и шире
		# Большое поле: куртины равномерно по площади круга, а не кучкой у центра
		var bo: float = sqrt(rng.randf()) * CAMP_PUMPKIN_ONE_SPREAD if one_big else rng.randf_range(0.0, 4.5) * wide
		var bc: Vector2 = fc + Vector2(cos(ba), sin(ba)) * bo
		var rot: float = rng.randf() * PI
		var grow: float = 1.25 if _Opt.pumpkin_fields_wide else 1.0
		blobs.append([bc, Vector2(cos(rot), sin(rot)),
			Vector2(rng.randf_range(3.0, 5.5) * grow, rng.randf_range(2.2, 4.0) * grow)])
	for bl in blobs:
		var bc: Vector2 = bl[0]
		var bax: Vector2 = bl[1]
		var bay := Vector2(-bax.y, bax.x)
		var semi: Vector2 = bl[2]
		var darts: int = int(semi.x * semi.y * (3.4 if _Opt.pumpkin_fields_wide else 4.5))
		for _d in range(darts):
			# Точка в эллипсе, равномерно по площади
			var a: float = rng.randf() * TAU
			var rr: float = sqrt(rng.randf())
			var p: Vector2 = bc + bax * (cos(a) * rr * semi.x) + bay * (sin(a) * rr * semi.y)
			var noise: float = 0.5 + 0.28 * sin(p.x * 0.85 + ph.x) * sin(p.y * 0.75 + ph.y) + 0.22 * sin((p.x - p.y) * 0.5 + ph.z)
			var keep: float = pow(1.0 - rr * rr, 0.6) * (0.35 + noise)
			if rng.randf() > keep:
				continue
			var core: bool = rr < 0.6
			var is_pump: bool = rng.randf() < (0.72 if core else 0.45) or leaves.is_empty()
			var gap: float = 0.8 if is_pump else 0.55
			var ok := true
			for q in placed:
				var qv: Vector3 = q
				if Vector2(p.x - qv.x, p.y - qv.y).length() < maxf(gap, qv.z):
					ok = false
					break
			if not ok or not _camp_spot_ok(p.x, p.y, center, huts):
				continue
			placed.append(Vector3(p.x, p.y, gap))
			var mir: bool = rng.randf() < 0.5
			if is_pump:
				var big: bool = pumpkins.size() > 1 and rng.randf() < (0.5 if core else 0.2)
				var ph_h: float = rng.randf_range(1.0, 1.45) * (1.25 if big else 1.0)
				_camp_plant(rng, pumpkins[1 if big else 0], p.x, p.y, ph_h, mir)
			else:
				_camp_plant(rng, leaves[rng.randi() % leaves.size()], p.x, p.y,
					rng.randf_range(1.0, 1.6), mir)
	# Одиночки, откатившиеся от куртин, и пара кустов по краю — без строя
	for _k in range(rng.randi_range(4, 8)):
		var bl2: Array = blobs[rng.randi() % blobs.size()]
		var bc2: Vector2 = bl2[0]
		var semi2: Vector2 = bl2[2]
		var a2: float = rng.randf() * TAU
		var p2: Vector2 = bc2 + Vector2(cos(a2), sin(a2)) * semi2.x * rng.randf_range(1.05, 1.6)
		if _camp_spot_ok(p2.x, p2.y, center, huts):
			var tx: Texture2D = pumpkins[0] if rng.randf() < 0.6 or leaves.is_empty() else leaves[rng.randi() % leaves.size()]
			_camp_plant(rng, tx, p2.x, p2.y, rng.randf_range(0.95, 1.35), rng.randf() < 0.5)
	if not bushes.is_empty():
		for _e in range(rng.randi_range(2, 4)):
			var bl3: Array = blobs[rng.randi() % blobs.size()]
			var bc3: Vector2 = bl3[0]
			var semi3: Vector2 = bl3[2]
			var a3: float = rng.randf() * TAU
			var p3: Vector2 = bc3 + Vector2(cos(a3), sin(a3)) * (semi3.x + rng.randf_range(1.0, 2.5))
			if _camp_spot_ok(p3.x, p3.y, center, huts):
				var te: Texture2D = bushes[rng.randi() % bushes.size()]
				_camp_plant(rng, te, p3.x, p3.y, _camp_bush_h(rng, te, 1.8, 2.8), rng.randf() < 0.5)

func _decorate_goblin_camp(center: Vector3) -> void:
	if GameManager.veg == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(world_seed) ^ CAMP_DECO_SALT
	# Пятна хижин: x/z — центр, y — радиус чистоты
	var huts: Array = [Vector3(center.x, 8.5, center.z)]
	var n: int = _Spawn.CAMP_HUTS
	for i in range(n):
		var t: float = (float(i) / float(maxi(n - 1, 1)) - 0.5) * deg_to_rad(_Spawn.CAMP_ARC_DEG)
		huts.append(Vector3(center.x + sin(t) * _Spawn.CAMP_ARC_R, 4.6,
			center.z - cos(t) * _Spawn.CAMP_ARC_R))
	var bushes: Array = _bush_textures()
	var small_bush: Array = []
	for k in [7, 8, 9, 10, 11]:
		var tb: Texture2D = _deco_tex(k)
		if tb != null:
			small_bush.append(tb)
	var pumpkins: Array = []
	for k in [12, 13]:
		var tp: Texture2D = _deco_tex(k)
		if tp != null:
			pumpkins.append(tp)
	var leaves: Array = []
	for k in [10, 11]:
		var tl: Texture2D = _deco_tex(k)
		if tl != null:
			leaves.append(tl)
	var spikes: Array = _camp_tex_list(_SKULL_SPIKES)
	var bones: Array = _camp_tex_list(_TROLL_BONES)
	for k in [14, 15]:
		var tbn: Texture2D = _deco_tex(k)
		if tbn != null:
			bones.append(tbn)
	var sign_skull: Texture2D = _deco_tex(16)
	# ── 1. КУСТЫ ВНУТРИ ЛАГЕРЯ: группки по 2-4 между хижинами ─────────────
	if not bushes.is_empty():
		var groups := 0
		var tries := 0
		while groups < 24 and tries < 600:
			tries += 1
			var a: float = rng.randf() * TAU
			var r: float = 6.0 + rng.randf() * 26.0
			var gx: float = center.x + cos(a) * r
			var gz: float = center.z + sin(a) * r
			if not _camp_spot_ok(gx, gz, center, huts):
				continue
			groups += 1
			for _j in range(rng.randi_range(3, 5)):
				var bx: float = gx + rng.randf_range(-2.2, 2.2)
				var bz: float = gz + rng.randf_range(-1.6, 1.6)
				if not _camp_spot_ok(bx, bz, center, huts):
					continue
				if rng.randf() < 0.35 and not small_bush.is_empty():
					_camp_plant(rng, small_bush[rng.randi() % small_bush.size()], bx, bz,
						rng.randf_range(0.9, 1.3))
				else:
					var tex: Texture2D = bushes[rng.randi() % bushes.size()]
					_camp_plant(rng, tex, bx, bz, _camp_bush_h(rng, tex, 2.0, 3.2))
	# ── 2. ТЫКВЕННЫЕ ПОЛЯ: «дикое поле» куртинами (ТЗ 14.11) или грядами ──
	if not pumpkins.is_empty():
		camp_field_plants.clear()
		var fields: Array = CAMP_PUMPKIN_FIELDS_WIDE if _Opt.pumpkin_fields_wide else CAMP_PUMPKIN_FIELDS
		if _Opt.pumpkin_field_one:
			var ms: Vector3 = goblin_mine_spot()
			var one := Vector2(ms.x, ms.z) + CAMP_PUMPKIN_ONE_FROM_MINE
			one = _pumpkin_field_dry(one, center)
			var n0: int = camp_deco_placed
			_camp_pumpkin_wild(rng, one, center, huts, pumpkins, leaves, bushes, true)
			camp_field_plants.append([one, camp_deco_placed - n0])
			fields = []
		for f in fields:
			var fw: Vector2 = f
			var n_before: int = camp_deco_placed
			_camp_pumpkin_wild(rng, Vector2(center.x + fw.x, center.z + fw.y), center, huts,
				pumpkins, leaves, bushes)
			camp_field_plants.append([Vector2(center.x + fw.x, center.z + fw.y), camp_deco_placed - n_before])
	elif not pumpkins.is_empty():
		for f in CAMP_PUMPKIN_FIELDS:
			var fo: Vector2 = f
			var fc := Vector2(center.x + fo.x, center.z + fo.y)
			var ang: float = rng.randf_range(-0.5, 0.5)
			var ax := Vector2(cos(ang), sin(ang))
			var ay := Vector2(-ax.y, ax.x)
			var len_x: float = rng.randf_range(8.0, 12.0)
			var rows: int = rng.randi_range(4, 6)
			for row in range(rows):
				var oy: float = (float(row) - float(rows - 1) * 0.5) * 1.6
				var cx: float = -len_x * 0.5
				while cx < len_x * 0.5:
					var jx: float = cx + rng.randf_range(-0.25, 0.25)
					var jy: float = oy + rng.randf_range(-0.2, 0.2)
					var pp: Vector2 = fc + ax * jx + ay * jy
					cx += rng.randf_range(1.1, 1.6)
					if rng.randf() < 0.12:
						continue                 # прореха в грядке
					if not _camp_spot_ok(pp.x, pp.y, center, huts):
						continue
					if rng.randf() < 0.68:
						var big: bool = rng.randf() < 0.4 and pumpkins.size() > 1
						var ph: float = rng.randf_range(1.25, 1.6) * (1.15 if big else 1.0)
						_camp_plant(rng, pumpkins[1 if big else 0], pp.x, pp.y, ph)
					elif not leaves.is_empty():
						_camp_plant(rng, leaves[rng.randi() % leaves.size()], pp.x, pp.y,
							rng.randf_range(1.2, 1.5))
			if not bushes.is_empty():
				for _e in range(rng.randi_range(4, 7)):
					var side: float = 1.0 if rng.randf() < 0.5 else -1.0
					var ex0: float = rng.randf_range(-len_x * 0.55, len_x * 0.55)
					var ep: Vector2 = fc + ax * ex0 + ay * side * (float(rows) * 0.68 + 1.2)
					if _camp_spot_ok(ep.x, ep.y, center, huts):
						var te: Texture2D = bushes[rng.randi() % bushes.size()]
						_camp_plant(rng, te, ep.x, ep.y, _camp_bush_h(rng, te, 2.0, 3.0))
	# ── 3. ГУСТЫЕ ЗАРОСЛИ: плотные овалы кустов ───────────────────────────
	if not bushes.is_empty():
		for th in CAMP_THICKETS:
			var to: Vector2 = th
			var tc := Vector2(center.x + to.x, center.z + to.y)
			var rx: float = rng.randf_range(4.0, 6.5)
			var rz: float = rx * rng.randf_range(0.55, 0.9)
			for _k in range(rng.randi_range(14, 22)):
				var a2: float = rng.randf() * TAU
				var r2: float = sqrt(rng.randf())
				var bp := Vector2(tc.x + cos(a2) * r2 * rx, tc.y + sin(a2) * r2 * rz)
				if not _camp_spot_ok(bp.x, bp.y, center, huts):
					continue
				if rng.randf() < 0.25 and not small_bush.is_empty():
					_camp_plant(rng, small_bush[rng.randi() % small_bush.size()], bp.x, bp.y,
						rng.randf_range(1.0, 1.4))
				else:
					var tt: Texture2D = bushes[rng.randi() % bushes.size()]
					_camp_plant(rng, tt, bp.x, bp.y, _camp_bush_h(rng, tt, 2.4, 3.6))
	# ── 4. КАПИЩЕ: черепа на кольях кольцом, в середине кости и черепа ────
	var sc := Vector2(center.x + CAMP_SHRINE.x, center.z + CAMP_SHRINE.y)
	if not spikes.is_empty():
		var n_sp: int = 7
		var a0: float = rng.randf() * TAU
		for i in range(n_sp):
			var a3: float = a0 + TAU * (float(i) + rng.randf_range(-0.2, 0.2)) / float(n_sp)
			var rr: float = rng.randf_range(4.2, 5.2)
			var sp := Vector2(sc.x + cos(a3) * rr, sc.y + sin(a3) * rr)
			if _camp_spot_ok(sp.x, sp.y, center, huts):
				_camp_plant(rng, spikes[rng.randi() % spikes.size()], sp.x, sp.y,
					rng.randf_range(3.0, 3.6))
	if not bones.is_empty():
		for _b in range(20):
			var a4: float = rng.randf() * TAU
			var r4: float = sqrt(rng.randf()) * 3.0
			var bp2 := Vector2(sc.x + cos(a4) * r4, sc.y + sin(a4) * r4)
			if _camp_spot_ok(bp2.x, bp2.y, center, huts):
				_camp_plant(rng, bones[rng.randi() % bones.size()], bp2.x, bp2.y,
					rng.randf_range(1.1, 1.5))
		# Кости россыпью по всему лагерю — объедки
		for _b2 in range(22):
			var a5: float = rng.randf() * TAU
			var r5: float = 5.0 + rng.randf() * 30.0
			var bx2: float = center.x + cos(a5) * r5
			var bz2: float = center.z + sin(a5) * r5
			if _camp_spot_ok(bx2, bz2, center, huts):
				_camp_plant(rng, bones[rng.randi() % bones.size()], bx2, bz2,
					rng.randf_range(0.9, 1.2))
	if sign_skull != null and _camp_spot_ok(sc.x, sc.y, center, huts):
		_camp_plant(rng, sign_skull, sc.x, sc.y, 3.0)
	# ── 5. ВХОД: пары черепов на кольях вдоль коридора от главной хаты ────
	if not spikes.is_empty():
		for k2 in range(3):
			for sd in [-1.0, 1.0]:
				var ex: float = center.x + float(sd) * (6.5 + rng.randf_range(-0.3, 0.3))
				var ez: float = center.z + 11.0 + float(k2) * 5.0
				if _camp_spot_ok(ex, ez, center, huts):
					_camp_plant(rng, spikes[rng.randi() % spikes.size()], ex, ez,
						rng.randf_range(3.0, 3.4))

## ВЫПУСТИТЬ ОТРЯД ОРДЫ ТОЛПОЙ ВОКРУГ ТОЧКИ. Один путь на стартовую орду и на
## «месть гоблинов» (GoblinAI): раскладка по диску (goblin_config.horde_offset),
## строка ядра, реестр отряда. Возвращает id отряда, 0 — сцены такого нет
## ── ОЧЕРЕДЬ РОЖДЕНИЯ ОРДЫ (ТЗ 29.09.2026, второе письмо, п. 2) ────────────
## staggered = true — бойцы сверх бюджета кадра (perf_config.horde_spawn_budget)
## доходят очередью в следующих физкадрах. Отряд (sid) и первые бойцы есть
## сразу, так что вызывающий код — набег, разметка, регистрация — работает
## как прежде; опоздавший перенимает у старшего товарища спячку, приказ и
## награды отряда. По умолчанию — синхронно (стенды и стартовая раздача)
var _horde_q: Array = []            # {sid, uid, k, n, base, entry}
var _horde_frame: int = -1
var _horde_frame_n: int = 0
var horde_spawn_deferred: int = 0    # сколько бойцов родилось очередью
var horde_spawn_peak: int = 0        # больше всего рождений орды за кадр
var horde_cap_refusals: int = 0      # отказов спавна по потолку орды (стендам)

func _horde_budget_left() -> int:
	var f: int = Engine.get_physics_frames()
	if f != _horde_frame:
		_horde_frame = f
		_horde_frame_n = 0
	return _Opt.horde_spawn_budget - _horde_frame_n

func horde_spawn_pending() -> int:
	var n := 0
	for e in _horde_q:
		n += int(e.get("end", e["n"])) - int(e["k"])
	return n

## Добор отряда орды очередью (ТЗ 17.12.2026, ручка wave_spawn_ms): HordeMend
## рожал до 6 бойцов на отряд прямо в такте вожака — десять отрядов на лечении
## давали +64 узла и 36-40 мс в одном кадре раз в 2 с (лог партии 17.12,
## «go_waves 36»). Теперь бойцы k..k+cnt-1 из штата full встают в общую очередь
## рождения (бюджет horde_spawn_ms на физкадр)
func horde_enqueue_refill(sid: int, uid: String, k: int, cnt: int, full: int, at: Vector3) -> void:
	_horde_q.append({"sid": sid, "uid": uid, "k": k, "n": full, "end": k + cnt, "base": at})

## Сколько бойцов отряда ещё ждёт в очереди рождения
func horde_pending_of(sid: int) -> int:
	var n := 0
	for e in _horde_q:
		if int(e["sid"]) == sid:
			n += int(e.get("end", e["n"])) - int(e["k"])
	return n

func _physics_process(_delta: float) -> void:
	if not _entering.is_empty() and not get_tree().paused:
		_tick_entering()
	# Растяжка спавна орды — симуляция: на паузе не рожаем (Main — ALWAYS)
	if _horde_q.is_empty() or get_tree().paused:
		return
	var left: int = _horde_budget_left()
	# ── БЮДЖЕТ ВРЕМЕНИ (ТЗ 04.11.2026, FPS, ручка horde_spawn_ms) ──────────
	# Боец орды рождается за 1.5-3.5 мс (узел, спрайт, строка ядра, отряд),
	# и 40 штук за физкадр давали кадры 90-150 мс на 30-й минуте (зонд
	# qa_campaign/Long, кадры с +200 узлов). Рожаем, пока не истекло время,
	# но хотя бы одного — очередь обязана двигаться
	var t_end: int = Time.get_ticks_usec() + int(_Opt.horde_spawn_ms * 1000.0) if _Opt.horde_spawn_ms > 0.0 else 0
	var spawned_now: int = 0
	while left > 0 and not _horde_q.is_empty():
		if t_end > 0 and spawned_now > 0 and Time.get_ticks_usec() >= t_end:
			break
		var e: Dictionary = _horde_q[0]
		var sid: int = int(e["sid"])
		var raw: Variant = GameManager.squads.get(sid)
		var scene: PackedScene = Building.PRELOAD_SCENES.get(String(e["uid"]))
		if raw == null or scene == null or int(e["k"]) >= int(e.get("end", e["n"])):
			_horde_q.pop_front()        # отряд выбит до конца рождения — хвост не нужен
			continue
		var ref: Unit = null
		for m in (raw as Dictionary)["members"]:
			if is_instance_valid(m) and not (m as Unit).is_dead():
				ref = m
				break
		var k: int = int(e["k"])
		var u: Unit = _horde_one(scene, sid, k, int(e["n"]), e["base"], e.get("entry", Vector3.INF))
		e["k"] = k + 1
		horde_spawn_deferred += 1
		left -= 1
		spawned_now += 1
		_horde_late_join(u, sid, ref, e["base"])

## ═════════════════════════════════════════════════════════════════════════════
## ВХОД ОРДЫ ИЗ-ЗА КРОМКИ КАРТЫ (ТЗ 31.10.2026, ручка horde_edge_entry)
## ═════════════════════════════════════════════════════════════════════════════
## Отряд орды рождается не на своей точке (площадка сбора, кольцо пня, место
## набега), а у кромки карты: на том же берегу, вне обзора игрока, на сухой
## проходимой земле без леса и без чужих бойцов рядом — из точек, годных
## по этим правилам, ближайшая к назначению. Оттуда — маршем к своей точке
## (horde_goal), и там же отряд засыпает, если вожак его усыпил в пути.
## Охрана рудников, стартовый резерв и спящий резерв лагеря родятся на месте.
## Не нашлось годной — снимается правило обзора; нет и так — INF, на месте
var _entering: Array = []            # отряды орды на входе (sid)
var horde_entered: int = 0           # сколько бойцов вошло из-за кромки (стендам)

func horde_entry_point(goal: Vector3, n: int) -> Vector3:
	if _CMap.on and _Opt.horde_map_adapt:
		var ep: Vector3 = _CWorld.horde_entry(self, goal)
		if ep.is_finite():
			return ep
	var pad: float = _GobCfg.horde_radius(n) + _Spawn.HORDE_ENTRY_PAD
	var lx: float = GameManager.map_lim_x - pad
	var lz: float = GameManager.map_lim_z - pad
	if lx <= 0.0 or lz <= 0.0:
		return Vector3.INF
	var side: int = river_side(goal)
	# Точки кромки — по дальности от цели (Vector3(d², x, z): sort() упорядочит
	# по первой компоненте); проверяются по порядку до первой годной — обычно
	# единицы проверок, а не весь периметр (иначе 9 отрядов в кадр — пик 60+ мс)
	var step: float = _Spawn.HORDE_ENTRY_STEP
	var cands: Array = []
	var nx: int = int(ceil(2.0 * lx / step))
	var nz: int = int(ceil(2.0 * lz / step))
	for i in range(nx + 1):
		var x: float = -lx + 2.0 * lx * float(i) / float(nx)
		cands.append(Vector3((x - goal.x) * (x - goal.x) + (-lz - goal.z) * (-lz - goal.z), x, -lz))
		cands.append(Vector3((x - goal.x) * (x - goal.x) + (lz - goal.z) * (lz - goal.z), x, lz))
	for j in range(1, nz):
		var z: float = -lz + 2.0 * lz * float(j) / float(nz)
		cands.append(Vector3((-lx - goal.x) * (-lx - goal.x) + (z - goal.z) * (z - goal.z), -lx, z))
		cands.append(Vector3((lx - goal.x) * (lx - goal.x) + (z - goal.z) * (z - goal.z), lx, z))
	cands.sort()
	for strict in [true, false]:
		for c in cands:
			var v: Vector3 = c
			if _entry_ok(Vector2(v.y, v.z), side, strict):
				return Vector3(v.y, get_terrain_height(v.y, v.z), v.z)
	return Vector3.INF

func _entry_ok(p: Vector2, side: int, strict: bool) -> bool:
	var v := Vector3(p.x, 0.0, p.y)
	if side != 0:
		var s: int = river_side(v)
		if s != 0 and s != side:
			return false
	if GameManager.is_water(p.x, p.y) or not GameManager.is_passable(p.x, p.y):
		return false
	# Своя карта: вход — только в области, откуда есть дорога к лагерю орды
	if _CMap.on and _Opt.horde_map_adapt and not _CWorld.reachable(self, v):
		return false
	if GameManager.unit_grid != null \
			and GameManager.unit_grid.enemy_count(v, _Spawn.HORDE_ENTRY_CLEAR_R, Constants.FACTION_GOBLIN) > 0:
		return false
	if strict and fog != null and fog.enabled:
		var r: float = _Spawn.HORDE_ENTRY_LOOK_R
		for o in [Vector2.ZERO, Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r)]:
			var q: Vector2 = p + (o as Vector2)
			if fog.is_lit(q.x, q.y):
				return false
	return true

## Сторож входа — ПО ОТРЯДУ, раз в HORDE_ENTRY_TICK физкадров. Поштучно не
## годится: передние доходят первыми, а задних сплочённость зовёт к медиане,
## и отряд «терял» вход посреди поля. Дошёл — медиана входящих у точки
## заказа (в габарите толпы); тогда признак снят, и усыплённый в пути вожаком
## отряд засыпает весь (sq["entry_sleep"]). Вставший в пути снова отправлен
## к своей точке. Новый приказ (волна, набег, бой: точка хода далеко и от
## своей точки, и от медианы, или атака) — вход снят, сон не наступает.
## Срок HORDE_ENTRY_MAX_SEC — страховка от вечного входа у глухой стены
func _tick_entering() -> void:
	if Engine.get_physics_frames() % _Spawn.HORDE_ENTRY_TICK != 0:
		return
	var i: int = _entering.size() - 1
	while i >= 0:
		var sid: int = int(_entering[i])
		var raw: Variant = GameManager.squads.get(sid)
		if raw == null:
			_entering.remove_at(i)
			i -= 1
			continue
		var sq: Dictionary = raw
		var ent: Array = []
		for m in sq["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).horde_entering:
				ent.append(m)
		if ent.is_empty():
			sq.erase("entry_sleep")
			_entering.remove_at(i)
			i -= 1
			continue
		var xs: Array = []
		var zs: Array = []
		for m in ent:
			xs.append((m as Unit).global_position.x)
			zs.append((m as Unit).global_position.z)
		xs.sort()
		zs.sort()
		var mx: float = xs[xs.size() / 2]
		var mz: float = zs[zs.size() / 2]
		var gc: Vector3 = sq.get("entry_goal", Vector3.INF)
		var arrive_r: float = _GobCfg.horde_radius(ent.size()) + _Spawn.HORDE_ENTRY_ARRIVE_R
		var arrived: bool = not gc.is_finite() \
			or Vector2(mx - gc.x, mz - gc.z).length_squared() <= arrive_r * arrive_r
		var late: bool = Unit.game_ms() - int(sq.get("entry_ms", 0)) > int(_Spawn.HORDE_ENTRY_MAX_SEC * 1000.0)
		var reorder: bool = false
		for m in ent:
			var u := m as Unit
			if u.state == Unit.State.ATTACKING:
				reorder = true
				break
			if u.state == Unit.State.MOVING:
				var pp: Vector3 = u.post_pos
				var far_own: bool = Vector2(pp.x - u.horde_goal.x, pp.z - u.horde_goal.z).length_squared() > 144.0
				var far_mid: bool = Vector2(pp.x - mx, pp.z - mz).length_squared() > 144.0
				if far_own and far_mid:
					reorder = true
					break
		if arrived or reorder or late:
			var sleep: bool = bool(sq.get("entry_sleep", false)) and not reorder
			for m in ent:
				var u := m as Unit
				u.horde_entering = false
				if sleep:
					u.set_attack_target(null)
					if not u.dormant:
						u.set_dormant(true)
			sq.erase("entry_sleep")
			_entering.remove_at(i)
		else:
			for m in ent:
				var u := m as Unit
				if u.state == Unit.State.IDLE:
					u.command_move(GameManager.land_target(u.horde_goal))
		i -= 1

## Опоздавший перенимает у старшего товарища то, что отряд успел получить
## Медиана точек приказа идущих бойцов отряда (post_pos), запасной ответ —
## цель старшего. Зовётся только при дорождении — не покадровый путь
func _horde_order_centre(sid: int, ref: Unit) -> Vector3:
	var raw: Variant = GameManager.squads.get(sid)
	var xs: Array = []
	var zs: Array = []
	if raw != null:
		for m in (raw as Dictionary)["members"]:
			if is_instance_valid(m) and (m as Unit).state == Unit.State.MOVING:
				xs.append((m as Unit).post_pos.x)
				zs.append((m as Unit).post_pos.z)
	if xs.size() < 3:
		return ref.move_target
	xs.sort()
	zs.sort()
	return Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))

func _horde_late_join(u: Unit, sid: int, ref: Unit, base: Vector3) -> void:
	GameManager.apply_squad_bonuses_to(sid, u)
	# Стая пня, рождённая очередью (ТЗ 17.12.2026): опоздавший узнаёт свой пень
	var ln: Variant = (GameManager.squads[sid] as Dictionary).get("lair_node")
	if ln != null and is_instance_valid(ln):
		(ln as Node).call("adopt_gnoll", u)
	# Входящий из-за кромки уже идёт к своей точке; спит, если спит отряд
	if u.horde_entering:
		# Отряд уже дошёл и уснул — опоздавший доходит и засыпает тоже
		if ref != null and ref.dormant:
			GameManager.squads[sid]["entry_sleep"] = true
		return
	if ref == null:
		return
	if ref.dormant:
		u.set_dormant(true)
		return
	if ref.state == Unit.State.ATTACKING and ref.attack_target != null and is_instance_valid(ref.attack_target):
		u.command_attack(ref.attack_target, false)
	elif ref.state == Unit.State.MOVING:
		# Цель — ЦЕНТР ПРИКАЗА отряда (медиана post_pos идущих) плюс своё
		# смещение от точки рождения: так толпа приходит своей же формой.
		# Смещение от СТАРШЕГО не годится — он уже ушёл, и цель ложилась
		# позади опоздавшего (qa_horde_spawn A6: 87 из 96 «идут»)
		var gc: Vector3 = _horde_order_centre(sid, ref)
		var off: Vector3 = u.global_position - base
		off.y = 0.0
		u.command_move(GameManager.land_target(gc + off.limit_length(12.0)), false, Vector3.ZERO, false, true)
		u.sprinting = ref.sprinting

## ── ПОТОЛОК ОРДЫ (ТЗ 11.10.2026): живых бойцов фракции орды на карте ────
## Считается по группе отрядов орды, раз на вызов (спавн редкий, не
## покадровый путь): павшие ещё в группе до конца кадра — их отсекает is_dead
func horde_alive() -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			n += 1
	return n + horde_spawn_pending()

func spawn_goblin_squad(uid: String, n: int, base: Vector3, staggered: bool = false,
		cap_bonus: int = 0, enter: bool = true) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	if scene == null or n <= 0:
		return 0
	# ЕДИНСТВЕННАЯ ТОЧКА СПАВНА ОРДЫ — и единственное место потолка: охрана,
	# волны вожака, пни (гноллы, туши) — все идут сюда. Отряд урезается до
	# остатка потолка; ноль — отряд не рождается вовсе.
	# cap_bonus — прибавка к потолку для штурма по часам (ТЗ 13.10.2026,
	# spawn_config.ASSAULT_EVENT_CAP_EXTRA): к 30-й минуте резерв площадки,
	# охрана и волны вожака держат ~1700 из 1800, и 8-20 отрядов эвента в
	# потолок не влезали вовсе (стенд: 4 из 8, затем отказы)
	n = mini(n, _Spawn.horde_cap(_match_clock) + cap_bonus - horde_alive())
	if n <= 0:
		horde_cap_refusals += 1
		return 0
	var sid: int = GameManager.new_squad(Constants.FACTION_GOBLIN, uid)
	var entry: Vector3 = horde_entry_point(base, n) if enter and _Opt.horde_edge_entry else Vector3.INF
	if entry.is_finite():
		GameManager.squads[sid]["entry"] = entry
	var now_n: int = n
	if staggered and _Opt.horde_spawn_stagger:
		# Хотя бы четверо — сразу: отряд обязан существовать для набега
		now_n = clampi(_horde_budget_left(), mini(4, n), n)
		# Сразу — horde_spawn_now_n бойцов (было 4): каждый первый боец заказывает
		# дорогу от входа через карту, четверо в кадр — 9 мс в такте вожака
		var first_n: int = clampi(_Opt.horde_spawn_now_n, 1, 4)
		if _Opt.horde_spawn_ms > 0.0:
			now_n = mini(first_n, n)   # остальное — очередью по времени (см. _physics_process)
		if not _horde_q.is_empty():
			now_n = mini(n, first_n)   # очередь уже есть — встать в её конец
	for k in range(now_n):
		_horde_one(scene, sid, k, n, base, entry)
	if now_n < n:
		_horde_q.append({"sid": sid, "uid": uid, "k": now_n, "n": n, "base": base, "entry": entry})
	return sid

## ── ОТРЯД СВИНОБОССА (ТЗ 28.10.2026) ──────────────────────────────────────
## Босс + свита наездников (штат — spawn_config.GOBLIN_SQUAD_SIZE["pig_boss"]
## минус один), свита — ветераны ранга BOSS_ESCORT_VET с наградами тем же
## путём, что у игрока (grant_squad_veterancy). Тип отряда "pig_boss" —
## командир конницы его не берёт (он идёт только по "goblin_rider"), ведёт
## PigBossCommander. Второго живого босса не бывает: покупку держит
## GoblinAI._new_plan по GameManager.pig_boss_alive. Потолок орды — общий
func spawn_boss_squad(base: Vector3) -> int:
	if not _Opt.pig_boss or not GameManager.pig_boss_may_spawn():
		return 0
	var boss_scene: PackedScene = Building.PRELOAD_SCENES.get("pig_boss")
	var rider_scene: PackedScene = Building.PRELOAD_SCENES.get("goblin_rider")
	if boss_scene == null or rider_scene == null:
		return 0
	var n: int = int(_GobCfg.SQUAD_SIZE.get("pig_boss", 31))
	n = mini(n, _Spawn.horde_cap(_match_clock) - horde_alive())
	if n <= 0:
		horde_cap_refusals += 1
		return 0
	var sid: int = GameManager.new_squad(Constants.FACTION_GOBLIN, "pig_boss")
	GameManager.squads[sid]["boss"] = true
	var entry: Vector3 = horde_entry_point(base, n) if _Opt.horde_edge_entry else Vector3.INF
	if entry.is_finite():
		GameManager.squads[sid]["entry"] = entry
	_horde_one(boss_scene, sid, 0, n, base, entry)
	# ── СВИТА — ОЧЕРЕДЬЮ, А НЕ ОДНИМ КАДРОМ (ТЗ 20.11.2026, ручка
	# boss_spawn_slice): 30 всадников за кадр давали рывки 40-134 мс
	# (go_production, +63…71 узел; партия 19.11 — четыре раза). Четверо — сразу,
	# остальные — общей очередью рождения орды (_physics_process, бюджет
	# horde_spawn_ms); бонусы ранга опоздавшим даёт _horde_late_join
	var now_n: int = n
	if _Opt.boss_spawn_slice and _Opt.horde_spawn_stagger and n > 5:
		now_n = 5
	for k in range(1, now_n):
		_horde_one(rider_scene, sid, k, n, base, entry)
	if now_n < n:
		_horde_q.append({"sid": sid, "uid": "goblin_rider", "k": now_n, "n": n, "base": base, "entry": entry})
	grant_squad_veterancy(sid, _GobCfg.BOSS_ESCORT_VET, _GobCfg.BOSS_ESCORT_PICKS,
		["bonus_attack", "bonus_armor", "bonus_health"])
	GameManager.refresh_squad_banner(sid)
	return sid

## Новая свита босса на базе (ТЗ 29.10.2026, 2В): всадники до штата отряда
## босса, в пределах потолка орды. Ранг — у записи отряда (свита-ветераны).
## Возвращает число рождённых
func refill_boss_retinue(sid: int, at: Vector3) -> int:
	var rider_scene: PackedScene = Building.PRELOAD_SCENES.get("goblin_rider")
	var sq: Variant = GameManager.squads.get(sid)
	if rider_scene == null or sq == null:
		return 0
	var full: int = int(_GobCfg.SQUAD_SIZE.get("pig_boss", 31))
	var alive := 0
	for m in ((sq as Dictionary)["members"] as Array):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			alive += 1
	var n: int = mini(full - alive, _Spawn.horde_cap(_match_clock) - horde_alive())
	if n <= 0:
		return 0
	for k in range(n):
		var nu: Unit = _horde_one(rider_scene, sid, alive + k, full, at)
		# Новая свита — с прибавками ранга отряда (ручка horde_wave_vet)
		if _Opt.horde_wave_vet and nu != null:
			GameManager.apply_squad_bonuses_to(sid, nu)
	GameManager.refresh_squad_banner(sid)
	return n

func _horde_one(scene: PackedScene, sid: int, k: int, n: int, base: Vector3,
		entry: Vector3 = Vector3.INF) -> Unit:
	_horde_budget_left()
	_horde_frame_n += 1
	horde_spawn_peak = maxi(horde_spawn_peak, _horde_frame_n)
	if true:
		var u: Unit = scene.instantiate()
		u.faction = Constants.FACTION_GOBLIN
		_world.add_child(u)
		# ── ТОЛПА, А НЕ ПРЯМОУГОЛЬНИК ───────────────────────────────────────
		# Гоблины не держат шеренгу: места раздаются по диску (спираль
		# золотого угла + детерминированный сдвиг), см.
		# goblin_config.horde_offset. Прежняя раскладка по колонкам давала
		# ту самую «фалангу людской пехоты», которой у орды быть не должно
		var ho: Vector2 = _GobCfg.horde_offset_for(k, n, sid, String((GameManager.squads.get(sid, {}) as Dictionary).get("type", "")))
		var ux: float = base.x + ho.x
		var uz: float = base.z + ho.y
		var goal := Vector3(ux, get_terrain_height(ux, uz), uz)
		if entry.is_finite():
			# ── ВХОД ИЗ-ЗА КРОМКИ (ТЗ 31.10.2026) ──────────────────────────
			# Та же толпа, но у кромки вне обзора игрока; к своей точке — маршем
			var ex: float = entry.x + ho.x
			var ez: float = entry.z + ho.y
			var lim: Vector2 = GameManager.clamp_to_map(ex, ez)
			if not GameManager.is_passable(lim.x, lim.y):
				var np: Vector2 = GameManager.nearest_passable(lim.x, lim.y)
				if np.is_finite():
					lim = np
			u.global_position = Vector3(lim.x, get_terrain_height(lim.x, lim.y), lim.y)
		else:
			# Место в толпе легло на скалу/плато/за кромку (ТЗ 17.12.2026,
			# lair_spawn_passable) — боец рождается в точке отряда, она проверена
			if _Opt.lair_spawn_passable and _CMap.on and not _SpawnSpot.ok(ux, uz) and _SpawnSpot.ok(base.x, base.z):
				goal = Vector3(base.x, get_terrain_height(base.x, base.z), base.z)
			u.global_position = goal
		u.sync_row()
		# Кузница гоблинов (ТЗ 28.10.2026): запас жизни из «Орочьего допинга» — при рождении
		_GobForgeBonus.on_born(u)
		GameManager.add_to_squad(sid, u)
		if entry.is_finite():
			u.horde_entering = true
			u.horde_goal = goal
			u.command_move(GameManager.land_target(goal))
			horde_entered += 1
			var sq: Dictionary = GameManager.squads[sid]
			if not _entering.has(sid):
				_entering.append(sid)
				sq["entry_ms"] = Unit.game_ms()
			sq["entry_goal"] = base
		return u
	return null

## ═════════════════════════════════════════════════════════════════════════════
## ЛОГОВО ТРОЛЛЯ (заказ владельца, 09.09.2026)
## ═════════════════════════════════════════════════════════════════════════════
## За горой от замка игрока, «ниже» его по экрану (+Z): Замок → Гора → Логово.
## Смещения — goblin_config.LAIR_OFFSET / HILL_OFFSET от якоря базы игрока
## ── ПЕНЬ «ИГРОКА» ТЕПЕРЬ НА БЕРЕГУ ОРДЫ (ТЗ 14.09.2026, п. 3) ──────────────
## Обе человеческие базы переехали на левый берег, и середина между ними
## занята «красным пнём» (troll_lair_center_ai). Первому пню там места нет —
## он стоит на правом берегу, в бывшем углу ИИ: правый берег — земля орды
## (деревня вверху, пень внизу), и обе базы людей от него отделяет брод.
## Точка АБСОЛЮТНАЯ (goblin_config.LAIR_SPOT), а не смещение от якоря: якорь
## игрока на другом берегу, и смещение от него означало бы ничего
func troll_lair_center() -> Vector3:
	var o: Vector2 = _GobCfg.LAIR_SPOT
	var x: float = clampf(o.x, -GEN_HALF_X, GEN_HALF_X)
	var z: float = clampf(o.y, -GEN_HALF_Z, GEN_HALF_Z)
	return Vector3(x, get_terrain_height(x, z), z)

## ── НИЧЕЙНЫЕ ЗОЛОТЫЕ РУДНИКИ (заказ 10.09.2026) ─────────────────────────────
## Два рудника на пути между замками (доли GOLD_MINE_T), сдвинуты поперёк
## на GOLD_MINE_SIDE — вверх по экрану, прочь от логова тролля. Ничьи до
## захвата пехотой (Mine). Площадки зарезервированы от леса и руды
## (_setup_reserved_zones), точка уводится с воды land_target
const GOLD_MINE_T := [0.34, 0.66]
## Сдвиг ПОПЕРЁК пути между замками, в сторону реки (ТЗ 14.09.2026: путь
## теперь идёт вдоль левого края, и прежний сдвиг «по Z» лёг бы вдоль него)
const GOLD_MINE_SIDE := 110.0
const GOLD_MINE_CLEAR := 9.0
## ── РУДНИК КРАСНОГО ИИ НА НИЖНЕЙ ГОРУШКЕ (ТЗ 14.09.2026, п. 3) ─────────────
## Третий рудник стоит на вершине нижнего плато (PLATEAU_SPECS[1]) и с
## рождения принадлежит красному ИИ — его зона влияния. Захватить его может
## любая сторона, как и прочие рудники
const AI_MINE_ENABLED := true
func ai_mine_spot() -> Vector3:
	var s0: Array = PLATEAU_SPECS[1]
	return Vector3(float(s0[0]), 0.0, float(s0[1]))

## ── РУДНИК У БРОДА — ГЛАВНАЯ ТОЧКА КОНФЛИКТА (заказ 13.09.2026) ───────────
## Третий ничейный рудник стоит на песке брода, у его южной кромки
## (FORD_MINE_OFFSET по Z от середины): за него дерутся обе стороны и орда.
## Он же — «центр карты» для обоих ИИ (ai_rally_point)
## РАЗВЁРНУТО ВЛАДЕЛЬЦЕМ В ТОТ ЖЕ ДЕНЬ: «на самом броде рудника быть не
## должно». Механизм оставлен под выключателем; штатных ничейных рудника два
## (на плато у пути), плюс рудник орды у деревни. Центром карты для ИИ
## остаётся САМА ТОЧКА БРОДА (ford_point)
const FORD_MINE_ENABLED := false
const FORD_MINE_OFFSET_Z := 12.0

## Середина брода — точка на суше посреди переправы
func ford_point() -> Vector3:
	if _CMap.on:
		# Своя карта: переправа на дороге лагерь орды → база игрока
		return _CWorld.key_point(self)
	return Vector3(river_x(FORD_Z), 0.0, FORD_Z)

func ford_mine_spot() -> Vector3:
	var z: float = FORD_Z + FORD_MINE_OFFSET_Z
	return Vector3(river_x(z), 0.0, z)

## ── ДВА РУДНИКА: НА ТЕРРИТОРИИ ИГРОКА И КРАСНОГО (ТЗ 29.09.2026, третье
## письмо, п. 5) ─────────────────────────────────────────────────────────────
## «Убрать центральный рудник (напротив брода), оставить два: у Игрока и у
## Красного, их охраняют гоблины». Центральная пара (доли GOLD_MINE_T у
## прохода к броду) и рудник-на-холме красного снимаются; вместо них два
## зеркальных ничейных рудника на территориях сторон (точка холма красного и
## её отражение по Z), у каждого — охрана орды (GOBLIN_MINE_GUARD), которая
## патрулирует СВОЙ рудник. Рудник деревни орды — её хозяйство, не трогается.
## false — прежняя раскладка
const TERRITORY_MINES := true
func territory_mine_spots() -> Array:
	var s0: Array = PLATEAU_SPECS[1]
	return [Vector3(float(s0[0]), 0.0, -float(s0[1])), Vector3(float(s0[0]), 0.0, float(s0[1]))]

func gold_mine_spots() -> Array:
	if _CMap.on:
		return _CWorld.mine_spots()
	if TERRITORY_MINES:
		return territory_mine_spots()
	var out: Array = []
	# Поперечник пути, направленный к середине карты (к реке)
	var dir: Vector3 = ENEMY_BASE_ANCHOR - PLAYER_BASE_ANCHOR
	dir.y = 0.0
	if dir.length() < 0.01:
		dir = Vector3(0.0, 0.0, 1.0)
	dir = dir.normalized()
	var perp := Vector3(-dir.z, 0.0, dir.x)
	var mid: Vector3 = (PLAYER_BASE_ANCHOR + ENEMY_BASE_ANCHOR) * 0.5
	if perp.dot(Vector3(-mid.x, 0.0, -mid.z)) < 0.0:
		perp = -perp
	for t in GOLD_MINE_T:
		var p: Vector3 = PLAYER_BASE_ANCHOR.lerp(ENEMY_BASE_ANCHOR, float(t))
		p += perp * GOLD_MINE_SIDE
		p.x = clampf(p.x, -GEN_HALF_X, GEN_HALF_X)
		p.z = clampf(p.z, -GEN_HALF_Z, GEN_HALF_Z)
		out.append(Vector3(p.x, 0.0, p.z))
	if FORD_MINE_ENABLED and river_live():
		out.append(ford_mine_spot())
	return out

var _territory_mines: Array = []

## Охрана орды у рудников сторон: тот же состав, что у рудника деревни.
## Зовётся после появления вожака орды (_spawn_goblin_mine) — регистрации
## нужен goblin_ai
var territory_guard_squads: int = 0
func _spawn_territory_guards() -> void:
	if not TERRITORY_MINES or not _Opt.goblin_village:
		return
	for mm in _territory_mines:
		if mm == null or not is_instance_valid(mm):
			continue
		territory_guard_squads += _spawn_mine_guard(mm, _Spawn.TERRITORY_MINE_GUARD)

## ── ОХРАНА РУДНИКА: ПОСТЫ КОЛЬЦОМ, ДИСКИ НЕ НАКЛАДЫВАЮТСЯ (ТЗ 11.10.2026) ──
## Радиус кольца — такой, чтобы сумма диаметров толп с зазором уложилась в
## окружность, и не меньше GUARD_MINE_CLEAR + радиус толпы: ближний боец
## стоит вне радиуса захвата рудника (Mine.CAPTURE_RADIUS), иначе охрана
## захватила бы ничейный рудник себе. Отряд встаёт на пост и сразу засыпает
## (GoblinAI.register_mine_guard): ни патруля, ни переприказов
const GUARD_ARC_RAD := 1.5            # ширина дуги постов, рад
const GUARD_ARC_CLOCK := 0.61         # центр дуги: 35° над осью +X («1-2 часа»)
const GUARD_ARC_RING_MAX := 34.0      # дальше — охрана за поводком GoblinAI.GUARD_LEASH
func _spawn_mine_guard(mine: Node3D, roster: Array) -> int:
	var spot: Vector3 = mine.global_position
	var radii: Array = []
	var circ := 0.0
	var rmax := 0.0
	for row in roster:
		var uid: String = String((row as Dictionary)["unit"])
		var cnt: int = int((row as Dictionary)["count"])
		if cnt <= 0:
			cnt = int(_GobCfg.SQUAD_SIZE.get(uid, 20))
		var hr: float = _GobCfg.horde_radius(cnt) * (1.6 if uid == "big_goblin" else 1.0)
		radii.append(hr)
		circ += 2.0 * hr + 3.0
		rmax = maxf(rmax, hr)
	var ring: float = maxf(_Spawn.GUARD_MINE_CLEAR + rmax, circ / TAU)
	# ── ОХРАНА РУДНИКА СТОРОНЫ — ДУГОЙ НА «1-2 ЧАСА» (ТЗ 25.11.2026, вечер,
	# п. 5; ручка mine_guard_arc) ── кольцо вокруг рудника игрока открывалось
	# туманом у самого выхода с базы. Посты — дугой GUARD_ARC_RAD с центром
	# на «1-2 часа» (вправо и чуть вверх на экране: +X, −Z), дальше от рудника;
	# у рудника красного — зеркально по Z. Рудник лагеря орды — прежнее кольцо
	var arc_mode: bool = _Opt.mine_guard_arc and _territory_mines.has(mine)
	var arc_mid: float = 0.0
	if arc_mode:
		ring = clampf(circ / GUARD_ARC_RAD, _Spawn.GUARD_MINE_CLEAR + rmax, GUARD_ARC_RING_MAX)
		var zs: float = 1.0 if spot.distance_to(PLAYER_BASE_ANCHOR) <= spot.distance_to(ENEMY_BASE_ANCHOR) else -1.0
		arc_mid = atan2(-sin(GUARD_ARC_CLOCK) * zs, cos(GUARD_ARC_CLOCK))
	var made := 0
	var acc := 0.0
	for i in range(roster.size()):
		var row2: Dictionary = roster[i]
		var uid2: String = String(row2["unit"])
		var n2: int = int(row2["count"])
		if n2 <= 0:
			n2 = int(_GobCfg.SQUAD_SIZE.get(uid2, 20))
		var hr2: float = float(radii[i])
		# Посты — по всей окружности, с зазорами в долю суммы диаметров
		var ang: float = TAU * (acc + hr2 + 1.5) / maxf(circ, 0.001)
		if arc_mode:
			ang = arc_mid + GUARD_ARC_RAD * ((acc + hr2 + 1.5) / maxf(circ, 0.001) - 0.5)
		acc += 2.0 * hr2 + 3.0
		var base: Vector3 = GameManager.land_target(Vector3(spot.x + cos(ang) * ring, 0.0, spot.z + sin(ang) * ring))
		# Деревья под постом вырубаются: о стволы толпа не встаёт на свои места
		# (всадники охраны рудника игрока вызволялись у стволов после каждой
		# побудки, замер qa_campaign/Long 11.10.2026)
		_clear_trees(base, hr2 + 2.5)
		var sid: int = spawn_goblin_squad(uid2, n2, base, false, 0, false)
		if sid <= 0:
			continue
		made += 1
		if int(row2["vet"]) > 0:
			grant_squad_veterancy(sid, int(row2["vet"]), int(row2["picks"]),
				_GobCfg.VETERAN_PREFERENCE)
		if goblin_ai != null:
			goblin_ai.register_mine_guard(sid, mine, base)
	return made

func _spawn_gold_mines() -> void:
	for p in gold_mine_spots():
		var spot: Vector3 = GameManager.land_target(p)
		_clear_area_of_resources(spot, GOLD_MINE_CLEAR)
		var m := Mine.new()
		m.faction = Constants.FACTION_NEUTRAL
		_world.add_child(m)
		m.global_position = Vector3(spot.x, get_terrain_height(spot.x, spot.z), spot.z)
		if TERRITORY_MINES:
			_territory_mines.append(m)
	# Рудник красного ИИ на нижней горушке (ТЗ 14.09.2026, п. 3)
	if AI_MINE_ENABLED and not TERRITORY_MINES:
		var ap: Vector3 = GameManager.land_target(ai_mine_spot())
		_clear_area_of_resources(ap, GOLD_MINE_CLEAR)
		var am := Mine.new()
		am.faction = Constants.FACTION_NEUTRAL
		_world.add_child(am)
		am.global_position = Vector3(ap.x, get_terrain_height(ap.x, ap.z), ap.z)
		am.set_owner_faction(Constants.FACTION_ENEMY)
		GameManager.ai_mine = am

## ── ВСЕ РУДНИКИ ВИДНЫ С НАЧАЛА ПАРТИИ (ТЗ 18.09.2026, п. 10) ───────────────
## Рудники на всех холмах ставятся в _spawn_gold_mines с рождения карты, но
## два из трёх стояли под неразведанной пеленой и «появлялись из воздуха»,
## когда туда доходил игрок или орда. Вокруг каждого штампуется «разведано»
## (FogOfWar.add_explored): сам рудник и его состояние видны сразу, бойцы
## у него — только в обзоре. Захват и приход меняют состояние ЭТОГО объекта
## (владелец, флажок, руина), а не рождают новый
const GOLD_MINE_REVEAL_R := 14.0
## ── ШТАМПА «РАЗВЕДАНО» ВОКРУГ РУДНИКОВ БОЛЬШЕ НЕТ (ТЗ-C 19.09.2026) ────────
## Заказ 18.09 п. 10 показывал рудники с рождения карты; владелец развернул:
## «спрайт шахты полностью НЕВИДИМ на неисследованных ячейках и проявляется
## только при первом попадании в радиус обзора». Механизм оставлен под ручкой
const GOLD_MINE_REVEAL_ENABLED := false
var mines_revealed: int = 0

func _reveal_gold_mines() -> void:
	if not GOLD_MINE_REVEAL_ENABLED:
		return
	if fog == null or not is_instance_valid(fog):
		return
	var seen_nodes: Dictionary = {}
	for grp in ["neutral_buildings", "enemy_buildings", "goblin_buildings", "player_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			if b == null or not is_instance_valid(b) or not (b is Mine) or seen_nodes.has(b):
				continue
			seen_nodes[b] = true
			fog.add_explored((b as Node3D).global_position, GOLD_MINE_REVEAL_R)
			mines_revealed += 1

## ── РУДНИК ОРДЫ (заказ спринта 17) ─────────────────────────────────────────
## В MINE_OFFSET метрах от деревни к центру карты, с рождения захвачен ордой
## (золото капает в её банк), при нём охрана из трёх ветеранских отрядов —
## конный и два пеших. Их регистрирует вожак (GoblinAI.register_mine_guard):
## они патрулируют кольцом и не уходят в волны; удар по руднику или чужой на
## захвате — тревога, и к руднику идёт вся орда (GoblinAI._on_mine_attacked)
func goblin_mine_spot() -> Vector3:
	var c: Vector3 = goblin_village_center()
	var to_c: Vector3 = Vector3.ZERO - c
	to_c.y = 0.0
	if to_c.length() < 0.01:
		to_c = Vector3.FORWARD
	var p: Vector3 = c + to_c.normalized() * (_GobCfg.VILLAGE_RADIUS + _GobCfg.MINE_OFFSET)
	p.x = clampf(p.x, -GEN_HALF_X, GEN_HALF_X)
	p.z = clampf(p.z, -GEN_HALF_Z, GEN_HALF_Z)
	return Vector3(p.x, 0.0, p.z)

func _spawn_goblin_mine() -> void:
	if not _Opt.goblin_village:
		return
	var spot: Vector3 = GameManager.land_target(goblin_mine_spot())
	_clear_area_of_resources(spot, GOLD_MINE_CLEAR)
	var m := Mine.new()
	m.faction = Constants.FACTION_NEUTRAL
	_world.add_child(m)
	m.global_position = Vector3(spot.x, get_terrain_height(spot.x, spot.z), spot.z)
	m.set_owner_faction(Constants.FACTION_GOBLIN)
	GameManager.goblin_mine = m
	# Охрана рудника лагеря (ТЗ 11.10.2026): 2 пехоты, 3 туши, 3 конницы
	_spawn_mine_guard(m, _Spawn.CAMP_MINE_GUARD)
	if goblin_ai != null:
		goblin_ai.attach_mine(m)
	_spawn_territory_guards()

func _spawn_troll_lair() -> void:
	if not _Opt.goblin_village:
		return
	var c := troll_lair_center()
	var lair: Building = _TrollLair.new()
	lair.faction = Constants.FACTION_GOBLIN
	# ── ПЕНЬ ЗА РЕКОЙ ЗАМОРОЖЕН (ТЗ 19.09.2026, блок 3.2) ──────────────────
	# Признак ставится ДО add_child: отложенные спавны _ready (стая, отара,
	# стражи) увидят его и лягут в счётчики, не рождая ни одной ноды
	if lair_frozen_at(c):
		lair.call("freeze")
	_world.add_child(lair)
	lair.global_position = c
	GameManager.troll_lair = lair
	lair.set("side_faction", Constants.FACTION_PLAYER)
	GameManager.register_lair(lair)
	GameManager.lair_spots[Constants.FACTION_PLAYER] = c
	var gm: int = _TrollLair.guard_mult()
	lair.call("spawn_guards", _GobCfg.LAIR_START_TROLLS * gm)
	_dress_lair_glade(c)
	# ── ВТОРОЙ ПЕНЬ У КРАСНОГО ИИ (спринт 18) ──────────────────────────────
	# Зеркально первому: на стороне ИИ, перед рекой и внизу карты, чтобы
	# ИИ-человек взаимодействовал с троллем так же, как игрок
	if _GobCfg.LAIR_AI_ENABLED:
		var c2 := troll_lair_center_ai()
		var lair2: Building = _TrollLair.new()
		lair2.faction = Constants.FACTION_GOBLIN
		if lair_frozen_at(c2):
			lair2.call("freeze")
		_world.add_child(lair2)
		lair2.global_position = c2
		lair2.set("side_faction", Constants.FACTION_ENEMY)
		GameManager.register_lair(lair2)
		GameManager.lair_spots[Constants.FACTION_ENEMY] = c2
		lair2.call("spawn_guards", _GobCfg.LAIR_START_TROLLS * gm)
		_dress_lair_glade(c2)
		# ── ЗЕРКАЛЬНЫЙ ПЕНЬ НА ПРАВОМ БЕРЕГУ (ТЗ 31.10.2026, lair_layout_v2) ─
		# Пень «ничей» (side_faction — орда): его походы к броду ведёт
		# LairDirector, восстановления давлением овец у него нет
		if _Opt.lair_layout_v2:
			var c3 := lair_mirror_center()
			var lair3: Building = _TrollLair.new()
			lair3.faction = Constants.FACTION_GOBLIN
			if lair_frozen_at(c3):
				lair3.call("freeze")
			_world.add_child(lair3)
			lair3.global_position = c3
			lair3.set("side_faction", Constants.FACTION_GOBLIN)
			GameManager.register_lair(lair3)
			GameManager.lair_spots[Constants.FACTION_GOBLIN] = c3
			lair3.call("spawn_guards", _GobCfg.LAIR_START_TROLLS * gm)
			_dress_lair_glade(c3)

## ── НА КАКОМ БЕРЕГУ ТОЧКА: +1 справа от русла, −1 слева (ТЗ 19.09.2026) ───
## Функции «на каком берегу» в проекте не было; знак — тот же приём, что у
## брода (ford_route: signf(p.x − river_x(p.z)))
func river_side(p: Vector3) -> int:
	if not river_live() or not river_in_field(p.z):
		return 0
	return 1 if p.x >= river_x(p.z) else -1

## Пень на ЧУЖОМ берегу от базы игрока рождает войска «всухую», пока игрок не
## перешёл брод (см. TrollLair.frozen). Загруженная партия — по тому же
## правилу: бойцы игрока на том берегу разморозят его первым же тактом
func lair_frozen_at(c: Vector3) -> bool:
	if not _GobCfg.LAIR_FREEZE_ENABLED or not river_live():
		return false
	var home: int = river_side(PLAYER_BASE_ANCHOR)
	var here: int = river_side(c)
	return home != 0 and here != 0 and home != here

## Есть ли боевой боец игрока на берегу пня (за сухой кромкой русла)
func player_on_bank(side: int) -> bool:
	if side == 0:
		return false
	var margin: float = RIVER_HALF_W + RIVER_BANK + _GobCfg.LAIR_THAW_BANK_MARGIN
	for n in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var p: Vector3 = u.global_position
		if not river_in_field(p.z):
			continue
		var off: float = p.x - river_x(p.z)
		if side > 0 and off > margin:
			return true
		if side < 0 and off < -margin:
			return true
	return false

## ── ГЛУШЬ ВОКРУГ ПНЯ (спринт 20, модуль 1.2) ───────────────────────────────
## Поляна логова: грибы, камни, кости и кусты по кольцу вокруг пня плюс
## рощицы поодаль — «частичный лес». Декор идёт ОБЩЕЙ отрисовкой (бакеты
## VegetationRenderer по файлу — ноль новых вызовов), деревья — обычные
## ResourceNode (их можно рубить). Площадка пня зарезервирована от леса
## (LAIR_CLEAR), поэтому сажаем сами, минуя проверку резерва.
## ЖРЕБИЙ — СВОЙ ГЕНЕРАТОР ОТ ТОЧКИ ПНЯ: общий поток партии не трогается
## (иначе одно зерно давало бы другой мир и пришлось бы поднимать
## WORLD_GEN_VERSION), а два прогона дают одну поляну
var lair_glade_deco: int = 0
var lair_glade_trees: int = 0

func _dress_lair_glade(c: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(round(c.x * 73.0 + c.z * 131.0)) + 977
	var r0: float = _GobCfg.LAIR_GLADE_R0
	var r1: float = _GobCfg.LAIR_GLADE_R1
	var groups: Array = [
		[[1, 2, 3], _GobCfg.LAIR_GLADE_MUSHROOMS, Vector2(0.45, 0.8)],
		[[4, 5, 6], _GobCfg.LAIR_GLADE_STONES, Vector2(0.6, 1.1)],
		[[14, 15], _GobCfg.LAIR_GLADE_BONES, Vector2(0.5, 0.9)],
		[[7, 8, 9], _GobCfg.LAIR_GLADE_BUSHES, Vector2(0.9, 1.4)],
	]
	for g in groups:
		var ids: Array = g[0]
		var want: int = int(g[1])
		var hr: Vector2 = g[2]
		var placed := 0
		var tries := 0
		while placed < want and tries < want * 6:
			tries += 1
			var a: float = rng.randf() * TAU
			var r: float = rng.randf_range(r0, r1)
			var x: float = c.x + cos(a) * r
			var z: float = c.z + sin(a) * r
			if not _fits_in_map(x, z) or veg_river_blocked(x, z):
				continue
			var tex: Texture2D = _deco_tex(int(ids[rng.randi() % ids.size()]))
			if _deco_plant(tex, x, z, rng.randf_range(hr.x, hr.y)):
				placed += 1
		lair_glade_deco += placed
	# Рощицы поодаль — частичный лес: по дуге, не смыкаясь в кольцо
	var tr: float = _GobCfg.LAIR_GLADE_TREES_R
	var base_a: float = rng.randf() * TAU
	for k in range(_GobCfg.LAIR_GLADE_TREE_CLUSTERS):
		var ca: float = base_a + TAU * float(k) / float(_GobCfg.LAIR_GLADE_TREE_CLUSTERS) \
			+ rng.randf_range(-0.3, 0.3)
		var cc := Vector3(c.x + cos(ca) * tr, 0.0, c.z + sin(ca) * tr)
		var pts: Array = []
		for i in range(_GobCfg.LAIR_GLADE_TREES_PER):
			var pa: float = rng.randf() * TAU
			var pr: float = sqrt(rng.randf()) * 5.0
			var cand := Vector2(cos(pa) * pr, sin(pa) * pr)
			var ok := true
			for q in pts:
				if cand.distance_to(q) < 1.7:
					ok = false
					break
			if not ok:
				continue
			pts.append(cand)
			var px: float = cc.x + cand.x
			var pz: float = cc.z + cand.y
			if not _fits_in_map(px, pz) or veg_river_blocked(px, pz):
				continue
			# Рощица пня — не на отвесной стене своей карты (ТЗ 17.12.2026)
			if _Opt.editor_no_cliff_objects and _CMap.on and _CMap.steep_at(_CMap.data, px, pz):
				continue
			var tree := ResourceNode.new()
			tree.resource_type = Constants.RESOURCE_WOOD
			tree.remaining     = rng.randf_range(480.0, 720.0) * TREE_WOOD_MULT
			tree.tree_variant  = rng.randi_range(1, 4)
			_world.add_child(tree)
			tree.global_position = Vector3(px, get_terrain_height(px, pz), pz)
			lair_glade_trees += 1

## «КРАСНЫЙ ПЕНЬ» — СТРОГО МЕЖДУ БАЗАМИ ИГРОКА И ИИ, НАПРОТИВ БРОДА
## (ТЗ 14.09.2026, п. 3): по Z — середина между якорями (она же FORD_Z),
## по X — от середины на LAIR_AI_SPOT.x к реке. Точка выводится из якорей,
## а не стоит числом: сдвинутся базы — пень останется посередине
func troll_lair_center_ai() -> Vector3:
	var mid: Vector3 = (PLAYER_BASE_ANCHOR + ENEMY_BASE_ANCHOR) * 0.5
	var o: Vector2 = _GobCfg.LAIR_AI_SPOT_V2 if _Opt.lair_layout_v2 else _GobCfg.LAIR_AI_SPOT
	var x: float = clampf(mid.x + o.x, -GEN_HALF_X, GEN_HALF_X)
	var z: float = clampf(mid.z + o.y, -GEN_HALF_Z, GEN_HALF_Z)
	return Vector3(x, get_terrain_height(x, z), z)

## Зеркальный пень на правом берегу (ТЗ 31.10.2026) — точка абсолютная
func lair_mirror_center() -> Vector3:
	var o: Vector2 = _GobCfg.LAIR_MIRROR_SPOT
	var x: float = clampf(o.x, -GEN_HALF_X, GEN_HALF_X)
	var z: float = clampf(o.y, -GEN_HALF_Z, GEN_HALF_Z)
	return Vector3(x, get_terrain_height(x, z), z)

## Гора золота и камня за левым пнём (ТЗ 31.10.2026, lair_layout_v2).
## Ставится ПОСЛЕДНЕЙ в генерации: куча берёт общий randi(), и раньше она
## сдвинула бы жребий рудников
var lair_piles: int = 0
func _spawn_lair_piles() -> void:
	if not (_Opt.goblin_village and _Opt.lair_layout_v2 and _GobCfg.LAIR_AI_ENABLED):
		return
	var c2: Vector3 = troll_lair_center_ai()
	var spots: Array = [[_GobCfg.LAIR_PILE_GOLD, Constants.RESOURCE_GOLD],
		[_GobCfg.LAIR_PILE_STONE, Constants.RESOURCE_STONE]]
	for sp in spots:
		var o: Vector2 = sp[0]
		var x: float = c2.x + o.x
		var z: float = c2.z + o.y
		_spawn_resource_cluster(Vector3(x, get_terrain_height(x, z), z), int(sp[1]), true)
		lair_piles += 1

## ВЫДАТЬ ОТРЯДУ РАНГ ПРИ РОЖДЕНИИ И РАЗДАТЬ ЗА НЕГО НАГРАДЫ.
##
## ОБЩАЯ на все фракции: этим же путём выходят стартовые отряды красного ИИ
## (ai_start_army_limit.START_SQUADS) и орда гоблинов. Второй реализации
## раздачи наград в проекте быть не должно — она уже однажды разъехалась бы с
## панелью игрока, а так путь ровно один: apply_veteran_choice.
##
## prefer — порядок предпочтений по ключам модификаторов ("bonus_attack" и
## далее); чего на этом уровне не предлагают, то пропускается и берётся первая
## доступная награда
func grant_squad_veterancy(sid: int, level: int, picks: int, prefer: Array) -> void:
	if level <= 0 or not GameManager.squads.has(sid):
		return
	GameManager.squads[sid]["level"] = level
	GameManager.squads[sid]["pending"] = maxi(picks, 0)
	var utype: String = GameManager.squad_type(sid)
	for _step in range(maxi(picks, 0)):
		# Награды берутся ровно тем же путём, что и в панели игрока: список
		# зависит от УРОВНЯ, на котором отряд сейчас выбирает
		var lvl: int = GameManager.squad_choosing_level(sid)
		if lvl <= 0:
			break
		var choices: Array = _UCfg.veteran_choices(utype, lvl)
		if choices.is_empty():
			break
		var pick := 0
		for want in prefer:
			var found := -1
			for ci in range(choices.size()):
				var c: Dictionary = choices[ci]
				if float(c.get(String(want), 0.0)) != 0.0:
					found = ci
					break
			if found >= 0:
				pick = found
				break
		if not GameManager.apply_veteran_choice(sid, pick):
			break
	GameManager.refresh_squad_banner(sid)

## Стендам: красному-союзнику не выдана стартовая охрана
var ally_head_start_skipped: bool = false

## Красный-союзник начинает как игрок: без крепости (ТЗ 16.12.2026, п. 2)
func ally_equal_start() -> bool:
	return _Opt.ally_equal_start and _Opt.ally_no_head_start \
		and GameManager.red_allied_with_player() and GameManager.pending_load.is_empty()

var ally_equal_start_used: bool = false

func _spawn_enemy_base() -> void:
	var bare: bool = ally_equal_start()
	ally_equal_start_used = bare
	var castle: Castle = null
	if not bare:
		castle = Castle.new()
		castle.faction = Constants.FACTION_ENEMY
		_world.add_child(castle)
	# ЗАМОК СТАВИТСЯ РОВНО В СВОЙ ЯКОРЬ. Здесь стояли литералы (55, 55) — они
	# остались от карты 75 м и НЕ разъехались вместе с ENEMY_BASE_ANCHOR
	# (55 × MAP_GROWTH = 71.5). В итоге расчищенная зона базы, своя жила золота
	# и своя каменоломня (_setup_reserved_zones / _add_base_resource_clusters
	# считают всё от якоря) оказывались в 16 м от замка, а сам замок вырастал
	# посреди леса и камней, которые генератор спокойно сажал в незарезервированной
	# точке (55, 55)
	var anchor: Vector3 = ENEMY_BASE_ANCHOR
	if castle != null:
		castle.global_position = Vector3(anchor.x, get_terrain_height(anchor.x, anchor.z), anchor.z)

	# Стартовые рабочие — СТОЛЬКО ЖЕ, сколько у игрока (AICfg.START_WORKERS).
	# Типы ресурсов чередуются по кругу, чтобы никто не дублировал соседа
	var res_types := [
		Constants.RESOURCE_WOOD,
		Constants.RESOURCE_WOOD,
		Constants.RESOURCE_GOLD,
		Constants.RESOURCE_STONE,
	]
	var ai_n: int = _AICfg.start_workers()
	for i in range(ai_n):
		var w := Worker.new()
		w.faction = Constants.FACTION_ENEMY
		_world.add_child(w)
		# Смещения отсчитываются ОТ ЯКОРЯ базы, а не от прежних литералов:
		# рабочие обязаны появляться у своего замка, куда бы тот ни уехал
		var wx: float = anchor.x - 3.0 + float(i % 2) * 3.0
		var wz: float = anchor.z - 5.0 + float(i / 2) * 2.0
		if ai_n > 6:
			# 15 рабочих двумя колонками ушли бы рядами сквозь замок (z до +9):
			# пять колонок по 3 м, ряды ОТ замка (z −5, −7, −9)
			wx = anchor.x - 6.0 + float(i % 5) * 3.0
			wz = anchor.z - 5.0 - float(i / 5) * 2.0
		w.global_position = Vector3(wx, get_terrain_height(wx, wz), wz)
		# Стартовые рабочие ИИ — тоже отряды из одного (см. _spawn_starting_workers)
		GameManager.add_to_squad(GameManager.new_squad(w.faction, "worker"), w)
		var res_type: int = res_types[i % res_types.size()]
		var target := find_nearest_resource(w.global_position, res_type)
		if target == null:  # запасной вариант — дерево
			target = find_nearest_resource(w.global_position, Constants.RESOURCE_WOOD)
		# Без крепости нести некуда: бригада ждёт закладки (её делает EnemyAI
		# тем же путём, каким отстраивает потерянную крепость)
		if target and not bare:
			w.command_gather(target)
	if bare:
		return

	# ── СТАРТОВЫЕ ОТРЯДЫ ИИ ─────────────────────────────────────────────────
	# ПО УМОЛЧАНИЮ ИХ НЕТ: замок и рабочие, ровно как у игрока, а армия растёт
	# только через очередь найма и только за ресурсы (стенд qa_ai, проверка 2).
	# Таблица ai_start_army_limit.START_SQUADS пуста, и цикл ниже не делает ни
	# одного оборота — она существует ради сценариев и пресета сложности Hard,
	# который подставляет в неё свой список, не трогая кода
	# ── ФОРА — ТОЛЬКО ПРОТИВ ИГРОКА (ТЗ 09.12.2026, п. 4, ручка ally_no_head_start):
	# союзник игрока стартует как игрок — крепость и рабочие, без отрядов
	if not (_Opt.ally_no_head_start and GameManager.red_allied_with_player()):
		_spawn_start_squads(Constants.FACTION_ENEMY, _Diff.ai_start_squads(),
			anchor + ENEMY_START_SQUAD_OFFSET, _AICfg.START_VETERAN_PREFERENCE)
	# ── СТАРТОВАЯ ОБОРОНА КРЕПОСТИ (15.09.2026) ─────────────────────────────
	# Три башни с лучниками на кольце, лучники на крыше замка и спящая охрана
	# за ним. В загруженной партии не заводится: башни и охрана едут в слепке
	# (охрану усыновляет HomeGuard.adopt_loaded после SaveLoadManager.apply)
	if _AICfg.HOME_DEFENSE_ENABLED and GameManager.pending_load.is_empty():
		_spawn_home_defense(castle)

## ВЫВЕСТИ ОДИН ОТРЯД ПРЯМОУГОЛЬНИКОМ ПО ОСЯМ БАЗЫ. Колонки — вбок от оси,
## шеренги — ВГЛУБЬ (против front); `origin` — центр первой шеренги. Та же
## раскладка, по которой охрана возвращается на пост (HomeGuard.post_spot) —
## иначе «домой» она шла бы в другие места, чем стояла при рождении.
## Возвращает id отряда, 0 — сцены такого рода войск нет
func _spawn_squad_block(uid: String, faction: int, origin: Vector3, front: Vector3,
		side: Vector3, n: int, cols: int, spacing: float) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	if scene == null or n <= 0:
		return 0
	var sid: int = GameManager.new_squad(faction, uid)
	var c: int = maxi(cols, 1)
	var slots: Array = []
	var f: Vector3 = Vector3(front.x, 0.0, front.z)
	f = f.normalized() if f.length_squared() > 1e-6 else Vector3.FORWARD
	for k in range(n):
		var u: Unit = scene.instantiate()
		u.faction = faction
		_world.add_child(u)
		var lateral: float = (float(k % c) - float(c - 1) * 0.5) * spacing
		var depth: float = float(k / c) * spacing
		var p: Vector3 = origin + side * lateral - front * depth
		p = GameManager.land_target(Vector3(p.x, 0.0, p.z))
		u.global_position = Vector3(p.x, get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		# ВЗГЛЯД — ПО ФРОНТУ ПОСТА (ТЗ 12.10.2026: «красные стоят и смотрят
		# вниз»): боец рождался с взглядом по умолчанию, отряд — без курса, и
		# спящая охрана так и стояла лицом к нижней кромке экрана
		u._facing = f
		u.mark_flip_dirty()
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
	GameManager.squad_set_formation(sid, slots, f, false)
	return sid

## Точка стартовой обороны: в пределах карты, на суше, без леса вокруг.
## `half` — полуразмер строя, который встанет в эту точку: центр держится от
## кромки на полуразмер плюс GameManager.SQUAD_EDGE_PAD (squad_inside) — иначе
## слоты за краем зажимались бы по одному и строй ложился ниткой вдоль борта.
## clear_r <= 0 — ресурсы не трогать (посты кольца обходят жилы базы сами)
func _home_defense_spot(p: Vector3, clear_r: float, half: float = 0.0) -> Vector3:
	var q := Vector3(clampf(p.x, -MAP_CLAMP_X, MAP_CLAMP_X), 0.0,
		clampf(p.z, -MAP_CLAMP_Z, MAP_CLAMP_Z))
	if half > 0.0:
		q = GameManager.squad_inside(q, half)
	q = GameManager.land_target(q)
	if clear_r > 0.0:
		_clear_area_of_resources(q, clear_r)
	return Vector3(q.x, get_terrain_height(q.x, q.z), q.z)

## ── ОБОРОНА БАЗЫ ИИ В ТРИ УРОВНЯ (ТЗ 25.09.2026, п. 1) ─────────────────────
## Курс обороны — на базу игрока (та же ось, что у EnemyAI._defense_course):
## по нему строятся линии гарнизона и посты у башен. Прежняя раскладка шла по
## Building.front_dir() («к центру карты») и клала тыл в угол карты
func _home_course(cpos: Vector3) -> Vector3:
	var base: Vector3 = PLAYER_BASE_ANCHOR
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if not is_instance_valid(b):
			continue
		var c := b as Castle
		if c != null and c.is_stronghold() and not c.is_dead():
			base = c.global_position
			break
	var d := base - cpos
	d.y = 0.0
	if d.length() < 0.01:
		return Vector3.FORWARD
	return d.normalized()

## Полуразмер прямоугольного блока n бойцов в cols колонок (по диагонали —
## отступ от кромки обязан покрыть строй при любом повороте)
func _block_half(n: int, cols: int, spacing: float) -> float:
	var c: int = maxi(cols, 1)
	var rows: int = int(ceil(float(n) / float(c)))
	var w: float = float(c) * spacing
	var d: float = float(rows) * spacing
	return sqrt(w * w + d * d) * 0.5

## Уровень 1: пост кольца охраны — угол k из n по кольцу RING_DIST вокруг
## крепости, обходя башни и жилы базы (не ближе HOME_RING_CLEAR к ним).
## Возвращает [точка, фронт наружу]
func _home_ring_post(cpos: Vector3, k: int, n: int, half: float) -> Array:
	var blockers: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)):
		if not is_instance_valid(b):
			continue
		# В группе построек есть и рудник (StaticBody3D без is_stronghold — qa_squad)
		if b.has_method("is_stronghold") and b.is_stronghold():
			continue
		var bp: Vector3 = (b as Node3D).global_position
		if Vector2(bp.x - cpos.x, bp.z - cpos.z).length() < _AICfg.HOME_RING_DIST * 2.0:
			blockers.append(bp)
	# Жилы базы (золото, камень) обходим; ДЕРЕВЬЯ — тоже ресурс, но их под
	# постом просто вырубаем (clear_r ниже): кольцо на 13 м лежит за
	# расчищенным кругом базы (BASE_CLEAR_RADIUS 11), то есть в лесу
	for r in get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(r):
			continue
		var rn := r as ResourceNode
		if rn == null or rn.resource_type == Constants.RESOURCE_WOOD:
			continue
		var rp: Vector3 = rn.global_position
		if Vector2(rp.x - cpos.x, rp.z - cpos.z).length() < _AICfg.HOME_RING_DIST * 2.0:
			blockers.append(rp)
	var course: Vector3 = _home_course(cpos)
	var base_ang: float = atan2(course.z, course.x)
	var step: float = TAU / float(maxi(n, 1))
	var clear: float = _AICfg.HOME_RING_CLEAR + half
	# Первый пост — по курсу обороны; занятый угол сдвигается на 12° до 8 раз
	for tries in range(8):
		var ang: float = base_ang + step * float(k) + deg_to_rad(12.0 * float(tries))
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var p: Vector3 = cpos + dir * _AICfg.HOME_RING_DIST
		var free := true
		for bp in blockers:
			if Vector2(p.x - (bp as Vector3).x, p.z - (bp as Vector3).z).length() < clear:
				free = false
				break
		if free:
			return [_home_defense_spot(p, half + 0.5, half), dir]
	var dir0 := Vector3(cos(base_ang + step * float(k)), 0.0, sin(base_ang + step * float(k)))
	return [_home_defense_spot(cpos + dir0 * _AICfg.HOME_RING_DIST, half + 0.5, half), dir0]

## Уровни 2 и 3: посты гарнизона — линии поперёк курса обороны, остаток у
## передних башен. Возвращает список {"post", "front", "side"} на count отрядов
## блока n × cols
func _home_garrison_posts(cpos: Vector3, count: int, n: int, cols: int, spacing: float) -> Array:
	var out: Array = []
	var course: Vector3 = _home_course(cpos)
	var side := Vector3(-course.z, 0.0, course.x)
	var c: int = maxi(cols, 1)
	var rows: int = int(ceil(float(n) / float(c)))
	var block_w: float = float(c) * spacing + _AICfg.HOME_LINE_GAP
	var block_d: float = float(rows) * spacing + _AICfg.HOME_LINE_ROW_GAP
	var half: float = _block_half(n, c, spacing)
	var per_line: int = maxi(_AICfg.HOME_LINE_SQUADS, 1)
	var in_lines: int = mini(count, per_line * maxi(_AICfg.HOME_LINE_ROWS, 0))
	# Уровень 2: линии. Первая — дальняя (LINE_DIST), следующие ближе к замку
	for k in range(in_lines):
		var col: int = k % per_line
		var row: int = k / per_line
		var lateral: float = (float(col) - float(per_line - 1) * 0.5) * block_w
		var depth: float = _AICfg.HOME_LINE_DIST - float(row) * block_d
		var p: Vector3 = cpos + course * depth + side * lateral
		out.append({"post": _home_defense_spot(p, 4.5, half), "front": course, "side": side, "level": 2})
	# Уровень 3 — ВНЕШНИЙ ПЕРИМЕТР: посты у башен, стоящих ВПЕРЕДИ линий
	# (пограничные башни EnemyAI на трети пути к игроку). Домашние башни базы
	# стоят на 10-20 м от замка — внутри полосы линий (первый прогон стенда:
	# пост у такой башни ложился в 4.8 м от поста линии). Нет башен впереди —
	# посты «у въездов»: фланги первой линии, попеременно слева и справа
	var outer_from: float = _AICfg.HOME_LINE_DIST + block_d
	var towers: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)):
		if not is_instance_valid(b) or (b as Building).is_dead():
			continue
		var t := b as Castle
		if t == null or t.is_stronghold():
			continue
		var off: Vector3 = t.global_position - cpos
		if off.x * course.x + off.z * course.z >= outer_from:
			towers.append(t.global_position)
	var extra: int = count - in_lines
	for k in range(extra):
		var p: Vector3
		if towers.is_empty():
			# Фланги первой линии: k=0 справа, k=1 слева, дальше — следующие ячейки
			var sgn: float = 1.0 if k % 2 == 0 else -1.0
			var cell: float = float(per_line - 1) * 0.5 + 1.0 + float(k / 2)
			p = cpos + course * _AICfg.HOME_LINE_DIST + side * (sgn * cell * block_w)
		else:
			var tp: Vector3 = towers[k % towers.size()]
			# Вторая смена у той же башни — вбок от первой
			var shift: float = float(k / towers.size()) * block_w
			p = tp + course * _AICfg.HOME_TOWER_POST_DIST + side * shift
		out.append({"post": _home_defense_spot(p, 4.5, half), "front": course, "side": side, "level": 3})
	return out

func _spawn_home_defense(castle: Castle) -> void:
	var ef: int = Constants.FACTION_ENEMY
	var cpos: Vector3 = castle.global_position
	var front: Vector3 = castle.front_dir()
	var side := Vector3(-front.z, 0.0, front.x)
	# 1) БАШНИ НА КОЛЬЦЕ, В КАЖДОЙ — ОТРЯД ЛУЧНИКОВ. Отряд рождается у подножия
	#    и тем же кадром зачисляется внутрь (garrison_now): к воротам не идёт
	var n_ar: int = _UCfg.squad_size("archer")
	for row in _AICfg.HOME_TOWERS:
		var d: Dictionary = row
		var ang: float = deg_to_rad(float(d["angle_deg"]))
		var dist: float = float(d["dist"])
		var p: Vector3 = _home_defense_spot(
			cpos + front * (cos(ang) * dist) + side * (sin(ang) * dist), 3.5)
		var tower: Castle = _TowerS.new()
		tower.faction = ef
		_world.add_child(tower)
		tower.global_position = p
		for _k in range(_AICfg.HOME_TOWER_ARCHERS):
			var sid: int = _spawn_squad_block("archer", ef, p + side * 2.5, front, side,
				n_ar, START_SQUAD_COLS, START_SQUAD_SPACING)
			# Места нет (лимит башни — один отряд) — отряд остаётся у подножия
			if sid > 0:
				tower.garrison_now(sid)
	# 2) ЛУЧНИКИ НА КРЫШЕ КРЕПОСТИ (roof_accepts: стрелки садятся на крышу,
	#    а не в лазарет — см. RoofGarrison, LAYOUT_KEEP)
	# Свои стрелки крыши (roof_upgrade): стартовая крепость красного получает
	# ступень обороны вместо отдельного отряда — лучники встают на крышу сами
	var roof_free: int = _AICfg.HOME_CASTLE_ARCHERS
	if castle.roof_owned() and roof_free > 0:
		castle.def_apply(mini(roof_free, 2))
		roof_free = 0
	for _k in range(roof_free):
		var sid_c: int = _spawn_squad_block("archer", ef, cpos + front * 6.0, front, side,
			n_ar, START_SQUAD_COLS, START_SQUAD_SPACING)
		if sid_c > 0:
			# Явно на крышу: у крепости 2 + 8 «Гарнизон» — только по решению хозяина
			castle.garrison_now(sid_c, 1)
	# 3) ОХРАНА — УРОВЕНЬ 1: КОЛЬЦОМ ВОКРУГ КРЕПОСТИ, ЛИЦОМ НАРУЖУ (ТЗ
	#    25.09.2026). Прежняя колонна «за замком, по оси от центра карты»
	#    уходила в угол поля; посты кольца обходят башни и жилы базы
	#    (_home_ring_post) и держатся от кромки на полуразмер строя
	enemy_guard = _HomeGuard.new()
	enemy_guard.name = "EnemyHomeGuard"
	add_child(enemy_guard)
	enemy_guard.setup(self, castle)
	var guard_rows: Array = _AICfg.home_guard_squads()
	# Союзнику игрока охраны-форы нет (ТЗ 09.12.2026, п. 4): армию он нанимает сам
	if _Opt.ally_no_head_start and GameManager.red_allied_with_player():
		guard_rows = []
		ally_head_start_skipped = true
	var k_ring: int = 0
	for row in guard_rows:
		var d: Dictionary = row
		var uid: String = String(d["unit"])
		var n: int = int(d["count"])
		var cols: int = mini(START_SQUAD_COLS, maxi(n, 1))
		var half: float = _block_half(n, cols, START_SQUAD_SPACING)
		var rp: Array = _home_ring_post(cpos, k_ring, guard_rows.size(), half)
		k_ring += 1
		var post: Vector3 = rp[0]
		var g_front: Vector3 = rp[1]
		var g_side := Vector3(-g_front.z, 0.0, g_front.x)
		var sid: int = _spawn_squad_block(uid, ef, post, g_front, g_side, n, cols, START_SQUAD_SPACING)
		if sid <= 0:
			continue
		if int(d["vet"]) > 0:
			grant_squad_veterancy(sid, int(d["vet"]), int(d["picks"]),
				_AICfg.START_VETERAN_PREFERENCE)
		# Копейщики охраны стоят с опущенными копьями: стойка ставится ДО сна,
		# у стоящего отряда она строй не перестраивает (ТЗ 14.09.2026, п. 8)
		if uid == "spearman":
			for m in GameManager.squad_members(sid):
				(m as Unit).set_stance("defense")
		enemy_guard.adopt(sid, post, cols, START_SQUAD_SPACING, g_front, g_side, 1)

## ── ПОДКРЕПЛЕНИЕ КРАСНОГО ИИ (ТЗ 19.09.2026-3, п. 2) ───────────────────────
## REINFORCE_SQUADS отрядов REINFORCE_UNIT рождаются блоками в УГЛУ ЗА ЗАМКОМ
## (по оси от центра карты, глубже колонны охраны, вбок от неё) и уходят под
## охрану крепости (HomeGuard: DEFEND_BASE — спят, просыпаются только на
## штурм, лечатся на постах). Возвращает число поставленных отрядов
func spawn_ai_reinforcements() -> int:
	var ef: int = Constants.FACTION_ENEMY
	var castle: Castle = null
	for b in get_tree().get_nodes_in_group(Constants.building_group(ef)):
		if not is_instance_valid(b):
			continue
		var c := b as Castle
		if c != null and c.is_stronghold() and not c.is_dead():
			castle = c
			break
	if castle == null:
		return 0
	if enemy_guard == null or not is_instance_valid(enemy_guard):
		enemy_guard = _HomeGuard.new()
		enemy_guard.name = "EnemyHomeGuard"
		add_child(enemy_guard)
		enemy_guard.setup(self, castle)
	var cpos: Vector3 = castle.global_position
	var uid: String = _AICfg.REINFORCE_UNIT
	var n: int = _UCfg.squad_size(uid)
	var cols: int = mini(START_SQUAD_COLS, maxi(n, 1))
	# УРОВНИ 2 И 3 (ТЗ 25.09.2026): линии поперёк курса обороны, остаток — у
	# передних башен. Прежние блоки «в углу за замком» уходили за кромку и
	# ложились ниткой вдоль края (см. _home_garrison_posts)
	var posts: Array = _home_garrison_posts(cpos, _AICfg.REINFORCE_SQUADS, n, cols, START_SQUAD_SPACING)
	var placed: int = 0
	for rec in posts:
		var d: Dictionary = rec
		var post: Vector3 = d["post"]
		var g_front: Vector3 = d["front"]
		var g_side: Vector3 = d["side"]
		var sid: int = _spawn_squad_block(uid, ef, post, g_front, g_side, n, cols, START_SQUAD_SPACING)
		if sid <= 0:
			continue
		placed += 1
		if _AICfg.REINFORCE_VET > 0:
			grant_squad_veterancy(sid, _AICfg.REINFORCE_VET, _AICfg.REINFORCE_VET,
				_AICfg.START_VETERAN_PREFERENCE)
		if uid == "spearman":
			for m in GameManager.squad_members(sid):
				(m as Unit).set_stance("defense")
		enemy_guard.adopt(sid, post, cols, START_SQUAD_SPACING, g_front, g_side, int(d["level"]))
	return placed

## Куда становятся стартовые отряды ИИ относительно своего замка: между замком
## и центром карты, то есть лицом к противнику. Числом, а не «вокруг замка»:
## отряд за замком не прикрывает ничего (та же причина, что у заслона — см.
## EnemyAI, «ни один пост заслона не смотрит в тыл»)
const ENEMY_START_SQUAD_OFFSET := Vector3(-11.0, 0.0, -11.0)
## Просвет между соседними стартовыми отрядами, м
const START_SQUAD_GAP := 4.0
## Ширина строя стартового отряда в колонках
const START_SQUAD_COLS := 10
## Строевой интервал стартового отряда, м. То же число, что у барака
## (Building.squad_spacing): отряд, вышедший из здания, и отряд, поставленный
## сценарием, обязаны стоять одинаково плотно
const START_SQUAD_SPACING := 0.55

## ВЫВЕСТИ НА КАРТУ ГОТОВЫЕ ОТРЯДЫ ПО ТАБЛИЦЕ СТАРТОВОГО СОСТАВА.
##
## Общая на все фракции людей: строки таблицы приходят уже нормализованными
## (start_squads() подставил уставные размеры), поэтому «нулевой отряд» и
## незнакомый род войск сюда не доезжают. Ранг выдаётся тем же
## grant_squad_veterancy, каким его получает орда
func _spawn_start_squads(faction: int, roster: Array, at: Vector3,
		prefer: Array) -> void:
	if roster.is_empty():
		return
	var spacing: float = START_SQUAD_SPACING
	var line_x: float = 0.0
	for row in roster:
		var d: Dictionary = row
		var uid: String = String(d["unit"])
		var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
		if scene == null:
			continue
		var n: int = int(d["count"])
		var sid: int = GameManager.new_squad(faction, uid)
		var cols: int = mini(START_SQUAD_COLS, maxi(n, 1))
		for k in range(n):
			var u: Unit = scene.instantiate()
			u.faction = faction
			_world.add_child(u)
			var ux: float = at.x + line_x + float(k % cols) * spacing
			var uz: float = at.z + float(k / cols) * spacing
			u.global_position = Vector3(ux, get_terrain_height(ux, uz), uz)
			u.sync_row()
			GameManager.add_to_squad(sid, u)
		# Ширина занятой полосы + просвет: следующий отряд встаёт рядом, а не
		# поверх. Разметку отряда достроит первое же смыкание рядов
		line_x += float(cols) * spacing + START_SQUAD_GAP
		if int(d["vet"]) > 0:
			grant_squad_veterancy(sid, int(d["vet"]), int(d["picks"]), prefer)

# ─────────────────────────────────────────────────────────────────────────────
# ENVIRONMENT / TERRAIN
# ─────────────────────────────────────────────────────────────────────────────

# ─────────────────────────────────────────────────────────────────────────────
# СВЕТ: ОДНО СОЛНЦЕ И РОВНАЯ ЗАЛИВКА
#
# БЫЛО ДВА ВСТРЕЧНЫХ ИСТОЧНИКА: тёплое солнце с юго-запада и холодная синяя
# подсветка почти с противоположной стороны. На пологих волнах рельефа их
# вклады складывались в чередующиеся тёплые и холодные полосы вдоль гребней —
# то самое «полосатое/тигровое» поле из отчёта. Второй направленный свет
# делал ровно то, для чего в 3D обычно служит АМБИЕНТ, только неравномерно.
#
# СТАЛО КАК В «КАЗАКАХ 3»: ОДИН направленный источник под пологим углом с
# юго-запада плюс ровная полусферическая заливка неба. Тени от рельефа мягкие
# и однонаправленные, полос нет по построению — их нечему создавать.
#
# Вторая половина той же проблемы — нормали земли; они чинятся в
# _build_flat_terrain() (см. terrain_normal).
# ─────────────────────────────────────────────────────────────────────────────
## Угол солнца: наклон к горизонту и поворот. 48° — свет, при котором у
## построек читаются и фасад, и скат крыши, а спрайты не выглядят плоскими
const SUN_PITCH := -48.0
const SUN_YAW   := -40.0

func _setup_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(SUN_PITCH, SUN_YAW, 0.0)
	# Энергия чуть ниже прежней (было 1.4): вместе с поднятым амбиентом это даёт
	# ту же общую яркость, но без пересвета склонов, обращённых к солнцу
	sun.light_energy = 1.15
	sun.light_color = Color(1.0, 0.95, 0.86)
	# Тени от направленного света ВЫКЛЮЧЕНЫ СОЗНАТЕЛЬНО. Юниты, деревья и
	# постройки здесь — плоские билборды; они отбросили бы прямоугольные тени
	# от квадов, а не силуэты фигур. Плюс в GL Compatibility карта теней на
	# пологом рельефе даёт ступенчатую рябь — ровно тот эффект, от которого
	# мы тут избавляемся. Мягкая тень под ногами рисуется отдельно
	sun.shadow_enabled = false
	add_child(sun)

	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	# BG_SKY is not supported in GL Compatibility — use BG_COLOR instead
	env.background_mode  = Environment.BG_COLOR
	env.background_color = Color(0.38, 0.58, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Заливка холодная и РОВНАЯ — она заменила прежний встречный синий прожектор.
	# Ровная по определению: у амбиента нет направления, а значит нет и полос
	env.ambient_light_color  = Color(0.70, 0.77, 0.92)
	env.ambient_light_energy = 0.72
	env_node.environment = env
	add_child(env_node)

func _setup_terrain() -> void:
	var ground_body := StaticBody3D.new()
	ground_body.name = "Ground"
	ground_body.collision_layer = Constants.LAYER_GROUND
	ground_body.collision_mask  = 0
	var col   := CollisionShape3D.new()
	# Коллайдер земли ровно по игровому полю: клик за краем карты больше не
	# даёт точку на грунте и не превращается в приказ идти в черноту
	var shape := BoxShape3D.new()
	shape.size = Vector3(MAP_HALF_X * 2.0, 0.2, MAP_HALF_Z * 2.0)
	col.shape = shape; col.position.y = -0.1
	ground_body.add_child(col); _world.add_child(ground_body)
	if _CMap.on:
		# Своя карта: земля одним мешем по сетке карты, вода, лес и мелочь —
		# из её слоёв и объектов; генератор ниже не зовётся
		_CWorld.build_terrain(self)
		_build_world_edge()
		_setup_reserved_zones()
		_Loading.stage("Своя карта: вода, лес, мелочь…", 0.52)
		_CWorld.build_world(self)
		return
	_build_flat_terrain()
	_build_world_edge()
	_Loading.stage("Посадка лесов…", 0.46)
	# ЗОНЫ РЕЗЕРВИРУЮТСЯ ЗДЕСЬ, а не только в start_game(): лес сажается из
	# _ready() ДО start_game(), и раньше на момент посадки список зон был пуст —
	# роща спокойно вырастала прямо на пятачке базы игрока
	_setup_reserved_zones()
	_add_forest_clusters()
	_Loading.stage("Прокладка рек и бродов…", 0.56)
	_spawn_water_body()
	_spawn_river()
	_spawn_bushes()
	_scatter_deco()
	_spawn_clouds()

# ═════════════════════════════════════════════════════════════════════════════
# ДЕКОРАЦИИ Deco 01-18 (заказ спринта 13)
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО ЭТО. `assets/environment/resources/Deco/` — восемнадцать картинок:
# 01-15 — мелочь (грибы, камушки, кустики, тыквы, кости), 64×64; 16-17 —
# указатели, 64×128; 18 — пугало, 192×192.
#
# ── КАЖДЫЙ ФАЙЛ — ОДИН БАКЕТ ОБЩЕЙ ОТРИСОВКИ, А НЕ УЗЕЛ НА ШТУКУ ───────────
# Сажаются они тем же `VegetationRenderer.plant`, что и лес с кустами: бакет
# заводится ПО ТЕКСТУРЕ, поэтому тысяча грибов стоит РОВНО ОДИН вызов
# отрисовки, и туман войны с подсветкой достаются даром. Узел на каждую
# декорацию дал бы полторы тысячи вызовов — ровно та ошибка, из-за которой
# однажды пришлось переносить пену брода и камни в MultiMesh.
#
# ── КОСТИ И КАМНИ НЕ КАЧАЮТСЯ ──────────────────────────────────────────────
# Ветер у растительности — это ЛИСТАНИЕ ЛЕНТЫ (shaders/veg_multimesh), а не
# наклон геометрии, а у всех Deco по одному кадру. Значит, качаться им нечем
# по построению, и отдельного «статичного» материала заводить не надо.
#
# ── УКАЗАТЕЛИ ВДОЛЬ ДОРОГИ, ПУГАЛА У ЗОН ──────────────────────────────────
# Дорог на карте нет как объектов, но есть ГЛАВНЫЙ МАРШРУТ партии — прямая
# между базой игрока и базой ИИ, по которой ходят все волны. Указатели (16-17)
# ставятся вдоль неё с отступом в сторону, пугала (18) — по периметру
# зарезервированных зон баз, то есть на «краю поля». Точки, попавшие в воду,
# в резерв или за край карты, просто пропускаются.

## Мелочь: сколько всего штук на карту (масштабируется вместе с её площадью)
## ТЗ 24.09.2026, п. 13: «больше кустарников, костей, мелких деталей» (было 150)
const DECO_SMALL_PER_UNIT := 240
## Высота квада мелочи, метры. Кадр 64×64, рисунок занимает его частью —
## поэтому это ВЕРХНЯЯ оценка размера самой вещи
const DECO_SMALL_H := Vector2(0.65, 1.05)
## Указатели вдоль маршрута: шаг по дороге и отступ в сторону от неё
const DECO_SIGN_STEP := 46.0
const DECO_SIGN_SIDE := Vector2(5.0, 11.0)
const DECO_SIGN_H := 2.0
## Пугала по периметру зон
const DECO_CROW_PER_ZONE := 3
const DECO_CROW_RIM := Vector2(1.05, 1.28)
## Ниже этого радиуса зона пугала не получает (см. _scatter_deco_scarecrows)
const DECO_CROW_MIN_ZONE := 18.0
const DECO_CROW_H := 3.1

## Кэш загруженных лент: второй список load() по тем же путям завёл бы вторые
## бакеты (та же оговорка, что у кустов)
var _deco_cache: Dictionary = {}

func _deco_tex(n: int) -> Texture2D:
	if _deco_cache.has(n):
		return _deco_cache[n]
	var path: String = "res://assets/environment/resources/Deco/%02d.png" % n
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_deco_cache[n] = tex
	return tex

## Годится ли точка под декорацию: в карте, не в воде, не на пятачке базы
func _deco_spot_ok(x: float, z: float, margin: float = 0.0) -> bool:
	if not _fits_in_map(x, z):
		return false
	if veg_river_blocked(x, z):
		return false
	if _is_reserved(x, z, margin):
		return false
	return true

## ── ДЕКОР СТОИТ НА ГРУНТЕ (ТЗ 19.12.2026, ручка deco_on_ground) ──────────────
## Кусты и мелочь (грибы, тыквы, камушки) сажались на y = 0, а земля — волнами
## ±0.7 м: на бугре мелочь высотой 0.65-1.05 м уходила под грунт по шляпку
## («зона утопления», низ рисунка срезан ровной линией), в ложбине висела
func veg_ground_y(x: float, z: float) -> float:
	return get_terrain_height(x, z) if _Opt.deco_on_ground else 0.0

## Посадить одну декорацию высотой h метров (ширина считается по пропорции)
func _deco_plant(tex: Texture2D, x: float, z: float, h: float) -> bool:
	if tex == null or GameManager.veg == null:
		return false
	var fa: float = _BBUtil.frame_aspect(tex)
	if fa <= 0.01:
		fa = 1.0
	# plant() принимает ВЫСОТУ квада: ширина выходит из пропорции сама
	GameManager.veg.plant(tex, Vector3(x, veg_ground_y(x, z), z), h, _world)
	return true

func _scatter_deco() -> void:
	if GameManager.veg == null:
		return
	_scatter_deco_small()
	_scatter_deco_signs()
	_scatter_deco_scarecrows()

## 01-15 — мелочь по всей карте
func _scatter_deco_small() -> void:
	var texs: Array = []
	for n in range(1, 16):
		var t: Texture2D = _deco_tex(n)
		if t != null:
			texs.append(t)
	if texs.is_empty():
		return
	var want: int = int(float(DECO_SMALL_PER_UNIT) * MAP_GROWTH * MAP_GROWTH * map_scale * map_scale)
	var placed := 0
	var tries := 0
	while placed < want and tries < want * 6:
		tries += 1
		var x: float = randf_range(-GEN_HALF_X, GEN_HALF_X)
		var z: float = randf_range(-GEN_HALF_Z, GEN_HALF_Z)
		if not _deco_spot_ok(x, z, 1.5):
			continue
		var tex: Texture2D = texs[randi() % texs.size()]
		if _deco_plant(tex, x, z, randf_range(DECO_SMALL_H.x, DECO_SMALL_H.y)):
			placed += 1
	deco_small_placed = placed

## 16-17 — указатели вдоль главного маршрута (база игрока → база ИИ)
func _scatter_deco_signs() -> void:
	var texs: Array = []
	for n in [16, 17]:
		var t: Texture2D = _deco_tex(n)
		if t != null:
			texs.append(t)
	if texs.is_empty():
		return
	var a: Vector2 = Vector2(PLAYER_BASE_ANCHOR.x, PLAYER_BASE_ANCHOR.z)
	var b: Vector2 = Vector2(ENEMY_BASE_ANCHOR.x, ENEMY_BASE_ANCHOR.z)
	var road: Vector2 = b - a
	var road_len: float = road.length()
	if road_len < 1.0:
		return
	var dir: Vector2 = road / road_len
	var side: Vector2 = Vector2(-dir.y, dir.x)
	var placed := 0
	var t_along: float = DECO_SIGN_STEP
	var flip := 1.0
	while t_along < road_len - DECO_SIGN_STEP * 0.5:
		var off: float = randf_range(DECO_SIGN_SIDE.x, DECO_SIGN_SIDE.y) * flip
		var p: Vector2 = a + dir * t_along + side * off
		t_along += DECO_SIGN_STEP
		flip = -flip
		if not _deco_spot_ok(p.x, p.y, 3.0):
			continue
		var tex: Texture2D = texs[randi() % texs.size()]
		if _deco_plant(tex, p.x, p.y, DECO_SIGN_H):
			placed += 1
	deco_signs_placed = placed

## 18 — пугала по периметру зарезервированных зон («край поля»)
func _scatter_deco_scarecrows() -> void:
	var tex: Texture2D = _deco_tex(18)
	if tex == null:
		return
	var placed := 0
	for z in _reserved:
		var zone: Dictionary = z
		var cz: Vector3 = zone["c"]
		var c: Vector2 = Vector2(cz.x, cz.z)
		var r: float = float(zone["r"])
		# ТОЛЬКО КРУПНЫЕ ЗОНЫ (базы, деревня, логово): в _reserved лежат ещё и
		# пятачки под кучи руды радиусом в пару метров, и пугало у каждого
		# камня читалось бы как мусор, а не как край поля
		if r < DECO_CROW_MIN_ZONE:
			continue
		var base_a: float = randf() * TAU
		for i in range(DECO_CROW_PER_ZONE):
			var ang: float = base_a + TAU * (float(i) + randf_range(-0.15, 0.15)) \
				/ float(DECO_CROW_PER_ZONE)
			var k: float = randf_range(DECO_CROW_RIM.x, DECO_CROW_RIM.y)
			var px: float = c.x + cos(ang) * r * k
			var pz: float = c.y + sin(ang) * r * k
			# Пугало стоит СНАРУЖИ зоны, поэтому _is_reserved его и не должен
			# отвергать — проверяем только карту и воду
			if not _fits_in_map(px, pz) or veg_river_blocked(px, pz):
				continue
			if _deco_plant(tex, px, pz, DECO_CROW_H):
				placed += 1
	deco_crows_placed = placed

## Счётчики для стендов: сколько чего реально село
var deco_small_placed: int = 0
var deco_signs_placed: int = 0
var deco_crows_placed: int = 0

func _add_forest_clusters() -> void:
	# Естественные рощи: случайные центры по карте, деревья рассыпаны в диске,
	# размер и плотность рощи случайные — никаких прямых линий
	# ×2 к прежним 14 — карта заметно более лесистая
	# Плотность леса сохранена: площадь выросла на 69% (1.3² по двум осям),
	# столько же добавлено рощ — иначе расширенная карта вышла бы голой степью
	# ГУСТОЙ ЛЕС ПО ВСЕЙ КАРТЕ, А НЕ ТОЛЬКО У БАЗ. Раньше плотные массивы
	# росли только вокруг замков и в углах, а середина карты оставалась
	# редколесьем — «густые кластеры, как у замка» и просили распространить
	# на всё поле. Рощ стало в полтора раза больше, каждая — заметно плотнее
	var target_clusters := int(DECOR_GROVES_PER_UNIT * MAP_GROWTH * MAP_GROWTH * map_scale * map_scale)
	var placed   := 0
	var attempts := 0
	while placed < target_clusters and attempts < 1400:
		attempts += 1
		var cx := randf_range(-GEN_HALF_X, GEN_HALF_X)
		var cz := randf_range(-GEN_HALF_Z, GEN_HALF_Z)
		# Не заслонять озеро (радиус берега + запас на разброс рощи)
		if LAKE_ENABLED and Vector2(cx - LAKE_CENTER.x, cz - LAKE_CENTER.z).length() \
				< LAKE_RADIUS * 1.35 + 4.0:
			continue
		# Роща не садится на русло (деревья проверяются ещё и поштучно)
		if near_river(cx, cz, 6.0):
			continue
		# Не застраивать базу врага
		if cx > ENEMY_BASE_ANCHOR.x - 17.0 and cz > ENEMY_BASE_ANCHOR.z - 17.0:
			continue
		# Не сажать рощу на базу
		if _is_reserved(cx, cz, 6.0):
			continue
		# Внутри леса-стены и в её проходах декору не место
		if FOREST_WALL_ENABLED and _in_wall_zone(cx, cz, 6.0):
			continue
		# ── ЛЕС-ДЕКОР (ТЗ 24.09.2026, п. 13) ─────────────────────────────
		# Была сплошная чаща по 11-24 ствола в каждой из двухсот рощ — поле
		# превращалось в лабиринт. Теперь это РЕДКИЕ группы по 1-5 деревьев,
		# ПРОХОДИМЫЕ (ствола в реестре обхода нет): отряд идёт сквозь них.
		# Непроходимый лес — только стена (_add_forest_wall)
		_spawn_tree_cluster(Vector3(cx, 0.0, cz), randi_range(1, 5),
			randf_range(1.6, 3.4), 1.3, ResourceNode.FOREST_DECOR)
		placed += 1
	_add_forest_wall()
	if FOREST_WALL_ENABLED:
		_add_base_walls()
	_add_corner_forests()
	# Подкова густого леса вокруг каждой базы — ПОВЕРХ общей генерации,
	# ничего из неё не отменяя
	_add_base_forest_pocket(PLAYER_BASE_ANCHOR)
	_add_base_forest_pocket(ENEMY_BASE_ANCHOR)
	for f in Constants.extra_sides:
		_add_base_forest_pocket(base_anchor_of(int(f)))
	# ── ПЛОТНОСТЬ ЛЕСА ПО ПЛОЩАДИ (ТЗ 05.12.2026, ручка map_density_scale) ──
	# Основные массивы (стена, углы, подковы) заданы числом, и на карте ×1.3
	# стволов было всего на 3-7 % больше при площади +69 %. Добор — рощи-стены
	# в новой полосе у кромки (за прежней границей карты) и лишние пятна
	# угловых массивов (см. _add_corner_forests)
	_add_band_forests()

# ── ГУСТЫЕ ЛЕСНЫЕ МАССИВЫ В 4 УГЛАХ КАРТЫ ────────────────────────────────────
# Относительно обычной рощи: ПЛОЩАДЬ ×3 (радиус ×√3) и ПЛОТНОСТЬ ×2,
# то есть деревьев ×6. Минимальный просвет между стволами тоже вдвое меньше —
# без этого частокол упёрся бы в дистанцию 1.7 и плотность не выросла бы.
const CORNER_AREA_MULT    := 3.0
const CORNER_DENSITY_MULT := 2.0
# Центры массивов: чуть внутрь от границы карты (±80)
const CORNER_FOREST_INSET := 17.0
## Функция, а не константа: полуоси карты — статические поля (масштаб карты)
static func corner_centers() -> Array:
	return [
		Vector3(-MAP_HALF_X + CORNER_FOREST_INSET, 0.0, -MAP_HALF_Z + CORNER_FOREST_INSET),
		Vector3( MAP_HALF_X - CORNER_FOREST_INSET, 0.0, -MAP_HALF_Z + CORNER_FOREST_INSET),
		Vector3(-MAP_HALF_X + CORNER_FOREST_INSET, 0.0,  MAP_HALF_Z - CORNER_FOREST_INSET),
		Vector3( MAP_HALF_X - CORNER_FOREST_INSET, 0.0,  MAP_HALF_Z - CORNER_FOREST_INSET),
	]

# ═════════════════════════════════════════════════════════════════════════════
# ЛЕС-СТЕНА ВОКРУГ ЗОНЫ ИГРОКА (ТЗ 24.09.2026, п. 13)
# ═════════════════════════════════════════════════════════════════════════════
# Естественный забор человеческой локации: полоса леса по правой и нижней
# сторонам зоны базы игрока (левая и верхняя — край карты), с ДВУМЯ широкими
# проходами — вправо (к броду) и вниз (к центру и базе ИИ). Полоса не прямая:
# осевая линия гуляет двумя синусами, толщина дышит — есть утолщения и
# перехваты. Деревья разных видов и размеров. Каждое — FOREST_WALL: круг в
# маске скал ядра, шаг скользит вдоль кромки, A* обходит полосу как скалу.
# Рабочий прорубает кромку (FWorking лес не держит), пни — у каждого третьего.
# Кромка размыта редкими проходимыми деревьями декора снаружи полосы
## Выключатель леса-стены: false — ни полосы вокруг зоны игрока, ни стены в
## угловых массивах (они сажаются прежней проходимой чащей-«нормалью»)
const FOREST_WALL_ENABLED := true
## ЖИВУЧЕСТЬ ДЕРЕВА (ТЗ 12.10.2026): запас древесины ×10 — лесорубы не
## прорубают стену за минуту, пень появляется намного позже. Множитель к
## прежнему жребию, число вызовов RNG не меняется (зерно карты то же).
## ТЗ 09.11.2026 (второе письмо): ×10 → ×20 — дерево рубится вдвое дольше
const TREE_WOOD_MULT := 20.0
const DECOR_GROVES_PER_UNIT := 34.0
## Граница зоны игрока относительно его якоря: правая стена и нижняя стена
const WALL_RIGHT_DX := 64.0
const WALL_BOTTOM_DZ := 52.0
## Полутолщина полосы: база и размах «дыхания»
const WALL_HALF_MIN := 3.8
const WALL_HALF_VAR := 3.0
## Ширина проходов и где они (смещение вдоль стены от якоря игрока)
const WALL_GAP_W := 26.0
const WALL_GAP_RIGHT_AT := 0.0     # проход вправо — на уровне базы по Z
const WALL_GAP_DOWN_AT := 18.0     # проход вниз — чуть правее базы по X
## Шаг посадки внутри полосы (круги FOREST_WALL_R перекрываются)
const WALL_STEP := 1.9
var wall_trees_placed: int = 0

func _wall_right_x(z: float) -> float:
	return PLAYER_BASE_ANCHOR.x + WALL_RIGHT_DX + 4.0 * sin(z * 0.071) + 2.2 * sin(z * 0.19 + 1.3)

func _wall_bottom_z(x: float) -> float:
	return PLAYER_BASE_ANCHOR.z + WALL_BOTTOM_DZ + 4.0 * sin(x * 0.067 + 0.8) + 2.2 * sin(x * 0.21 + 2.1)

func _wall_half(t: float) -> float:
	return WALL_HALF_MIN + WALL_HALF_VAR * (0.5 + 0.5 * sin(t * 0.113 + 2.0)) 		+ 1.2 * maxf(0.0, sin(t * 0.29 + 0.4))

## Точка — в полосе леса-стены или в её проходе (с запасом margin): там не
## растёт ничего другого — ни чаща, ни роща-декор (проход обязан быть чистым)
func _in_wall_zone(x: float, z: float, margin: float) -> bool:
	var zb: float = _wall_bottom_z(x)
	var xr: float = _wall_right_x(z)
	# Правая стена: от верхнего края карты до угла с нижней
	if z <= zb + _wall_half(z) and absf(x - xr) <= _wall_half(z) + margin:
		return true
	# Нижняя стена: от левого края карты до угла с правой
	if x <= xr + _wall_half(x) and absf(z - zb) <= _wall_half(x) + margin:
		return true
	# Стены баз красного и орды (ТЗ 29.09.2026, второе письмо, п. 1)
	for sp in _wall_specs():
		var zb2: float = _wall_z_of(sp, x)
		var xr2: float = _wall_x_of(sp, z)
		var sx: float = float(sp["sx"])
		var sz: float = float(sp["sz"])
		if (z - zb2) * sz <= _wall_half(z) and absf(x - xr2) <= _wall_half(z) + margin:
			return true
		if (x - xr2) * sx <= _wall_half(x) and absf(z - zb2) <= _wall_half(x) + margin:
			return true
	return false

## ── ЛЕС-СТЕНА У БАЗ КРАСНОГО И ОРДЫ (ТЗ 29.09.2026, второе письмо, п. 1) ──
## «Такая же удобная закрытая зона из деревьев с двумя выходами, как у
## игрока». Та же полоса (толщина, синусы, шаг, кромка декора), зеркально по
## углу базы: sx/sz — в какую сторону от якоря стоят стены (игрок: +X, +Z).
## Красный — угол (−X, +Z): стены справа и сверху, проходы вправо (к броду)
## и вверх (к игроку). Орда — угол (+X, −Z): стены слева и снизу, проходы
## влево (к броду) и вниз. ph — свой узор изгибов у каждой базы
const BASE_WALLS_ALL := true
## ── ЗОНА ОРДЫ ОТКРЫТА (ТЗ 13.11.2026, вечер) ──────────────────────────────
## Сплошная стена леса вокруг деревни орды снята: правый берег — открытое поле
## для манёвра и разгона конницы. Стена базы красного (первая запись
## _wall_specs) НЕ тронута — его половина остаётся как была (оговорка владельца)
const GOBLIN_VILLAGE_WALL := false
## Угловые массивы правого берега — редкая ПРОХОДИМАЯ роща (FOREST_DECOR) с
## долей прежнего числа стволов; левые углы (игрок, красный) — лес-стена, как был
const EAST_CORNER_DENSITY := 0.22
func _wall_specs() -> Array:
	if not BASE_WALLS_ALL:
		return []
	var out: Array = [{"a": ENEMY_BASE_ANCHOR, "sx": 1.0, "sz": -1.0, "ph": 1.7}]
	if _Opt.goblin_village and GOBLIN_VILLAGE_WALL:
		var vc: Vector3 = goblin_village_center()
		out.append({"a": Vector3(vc.x, 0.0, vc.z), "sx": -1.0, "sz": 1.0, "ph": 3.1})
	return out

func _wall_x_of(sp: Dictionary, z: float) -> float:
	var a: Vector3 = sp["a"]
	var ph: float = float(sp["ph"])
	return a.x + float(sp["sx"]) * (WALL_RIGHT_DX + 4.0 * sin(z * 0.071 + ph) + 2.2 * sin(z * 0.19 + 1.3 + ph))

func _wall_z_of(sp: Dictionary, x: float) -> float:
	var a: Vector3 = sp["a"]
	var ph: float = float(sp["ph"])
	return a.z + float(sp["sz"]) * (WALL_BOTTOM_DZ + 4.0 * sin(x * 0.067 + 0.8 + ph) + 2.2 * sin(x * 0.21 + 2.1 + ph))

var base_wall_trees: int = 0
func _add_base_walls() -> void:
	base_wall_trees = 0
	for sp in _wall_specs():
		var a: Vector3 = sp["a"]
		var sx: float = float(sp["sx"])
		var sz: float = float(sp["sz"])
		var corner_z: float = _wall_z_of(sp, _wall_x_of(sp, a.z + sz * WALL_BOTTOM_DZ))
		var corner_x: float = _wall_x_of(sp, corner_z)
		var before: int = wall_trees_placed
		# Вертикальная полоса: от своей кромки карты по Z до угла
		var z: float = -MAP_HALF_Z + 1.0 if sz > 0.0 else MAP_HALF_Z - 1.0
		while (z - corner_z) * sz <= 2.0:
			if not _wall_gap(z, a.z + sz * WALL_GAP_RIGHT_AT):
				_wall_row(Vector2(_wall_x_of(sp, z), z), Vector2(1.0, 0.0), _wall_half(z))
			z += WALL_STEP * sz
		# Горизонтальная полоса: от своей кромки карты по X до угла
		var x: float = -MAP_HALF_X + 1.0 if sx > 0.0 else MAP_HALF_X - 1.0
		while (x - corner_x) * sx <= 2.0:
			if not _wall_gap(x, a.x + sx * WALL_GAP_DOWN_AT):
				_wall_row(Vector2(x, _wall_z_of(sp, x)), Vector2(0.0, 1.0), _wall_half(x))
			x += WALL_STEP * sx
		base_wall_trees += wall_trees_placed - before
	wall_trees_placed -= base_wall_trees     # счётчик игрока — прежний смысл (qa_tz0924)

## ── ПРОХОДЫ В СТЕНЕ БАЗЫ КРАСНОГО (ТЗ 25.10.2026, третье письмо, п. 5) ──
## Где сторожевым башням ИИ стоять «у входа»: середина каждого прохода, куда
## смотреть ВНУТРЬ базы (inward) и вдоль прохода (along). Пусто — стен нет
func ai_base_exits() -> Array:
	var out: Array = []
	if _CMap.on:
		return out      # лесной стены генератора на своей карте нет
	var specs: Array = _wall_specs()
	if specs.is_empty():
		return out
	var sp: Dictionary = specs[0]
	var a: Vector3 = sp["a"]
	var sx: float = float(sp["sx"])
	var sz: float = float(sp["sz"])
	var zg: float = a.z + sz * WALL_GAP_RIGHT_AT
	out.append({"p": Vector3(_wall_x_of(sp, zg), 0.0, zg), "inward": Vector3(-sx, 0.0, 0.0),
		"along": Vector3(0.0, 0.0, 1.0), "half": _wall_half(zg)})
	var xg: float = a.x + sx * WALL_GAP_DOWN_AT
	out.append({"p": Vector3(xg, 0.0, _wall_z_of(sp, xg)), "inward": Vector3(0.0, 0.0, -sz),
		"along": Vector3(1.0, 0.0, 0.0), "half": _wall_half(xg)})
	return out

func _wall_gap(along: float, gap_center: float) -> bool:
	return absf(along - gap_center) < WALL_GAP_W * 0.5

func _add_forest_wall() -> void:
	wall_trees_placed = 0
	if not FOREST_WALL_ENABLED:
		return
	var corner_z: float = _wall_bottom_z(_wall_right_x(PLAYER_BASE_ANCHOR.z + WALL_BOTTOM_DZ))
	var corner_x: float = _wall_right_x(corner_z)
	# Правая полоса: вдоль Z, от верхнего края до угла
	var z: float = -MAP_HALF_Z + 1.0
	while z <= corner_z + 2.0:
		if not _wall_gap(z, PLAYER_BASE_ANCHOR.z + WALL_GAP_RIGHT_AT):
			_wall_row(Vector2(_wall_right_x(z), z), Vector2(1.0, 0.0), _wall_half(z))
		z += WALL_STEP
	# Нижняя полоса: вдоль X, от левого края до угла
	var x: float = -MAP_HALF_X + 1.0
	while x <= corner_x + 2.0:
		if not _wall_gap(x, PLAYER_BASE_ANCHOR.x + WALL_GAP_DOWN_AT):
			_wall_row(Vector2(x, _wall_bottom_z(x)), Vector2(0.0, 1.0), _wall_half(x))
		x += WALL_STEP

## Один поперечный ряд полосы: сплошь FOREST_WALL, по краям — редкий декор
func _wall_row(mid: Vector2, across: Vector2, half: float) -> void:
	var v: float = -half
	while v <= half:
		var jx: float = randf_range(-0.45, 0.45)
		var jz: float = randf_range(-0.45, 0.45)
		var p: Vector2 = mid + across * v + Vector2(jx, jz)
		v += WALL_STEP
		if not _fits_in_map(p.x, p.y) or veg_river_blocked(p.x, p.y) or _is_reserved(p.x, p.y, 1.5):
			continue
		_plant_tree(p, ResourceNode.FOREST_WALL, randf_range(0.85, 1.35))
		wall_trees_placed += 1
	# Размытая кромка: редкие проходимые деревья снаружи полосы
	for side in [-1.0, 1.0]:
		if randf() < 0.30:
			var d: float = half + randf_range(1.6, 4.5)
			var q: Vector2 = mid + across * (d * float(side)) + Vector2(randf_range(-0.8, 0.8), randf_range(-0.8, 0.8))
			if _fits_in_map(q.x, q.y) and not veg_river_blocked(q.x, q.y) and not _is_reserved(q.x, q.y, 1.5):
				_plant_tree(q, ResourceNode.FOREST_DECOR, randf_range(0.75, 1.05))

func _plant_tree(p: Vector2, kind: int, scale: float) -> void:
	var tree := ResourceNode.new()
	tree.resource_type = Constants.RESOURCE_WOOD
	tree.remaining     = randf_range(480.0, 720.0) * TREE_WOOD_MULT
	tree.tree_variant  = randi_range(1, 4)
	tree.forest_kind   = kind
	tree.tree_scale    = scale
	_world.add_child(tree)
	tree.global_position = Vector3(p.x, get_terrain_height(p.x, p.y), p.y)

## ── РОЩИ В НОВОЙ ПОЛОСЕ У КРОМКИ (ТЗ 05.12.2026, ручка map_density_scale) ──
## Только на карте больше 1.0: центры — за прежней границей карты (полоса,
## которой на 1.0 нет), число — по приросту площади (на ×1.3 ≈ 22 рощи по
## 28-48 стволов). Левый берег — лес-стена (как угловые массивы людей),
## правый — редкий проходимый декор (зона орды, как у угловых массивов там)
var band_trees_placed: int = 0
func _add_band_forests() -> void:
	band_trees_placed = 0
	var extra: float = density_mult() - 1.0
	if extra <= 0.01:
		return
	var want: int = int(round(32.0 * extra))
	var bx: float = MAP_HALF_X_BASE - 9.0
	var bz: float = MAP_HALF_Z_BASE - 9.0
	var placed: int = 0
	var attempts: int = 0
	while placed < want and attempts < want * 40:
		attempts += 1
		var cx: float = randf_range(-GEN_HALF_X, GEN_HALF_X)
		var cz: float = randf_range(-GEN_HALF_Z, GEN_HALF_Z)
		if absf(cx) < bx and absf(cz) < bz:
			continue
		if _is_reserved(cx, cz, 12.0) or near_river(cx, cz, 10.0):
			continue
		if FOREST_WALL_ENABLED and _in_wall_zone(cx, cz, 8.0):
			continue
		var east: bool = cx > 0.0 and river_live()
		var n: int = randi_range(28, 48)
		if east:
			_spawn_tree_cluster(Vector3(cx, 0.0, cz), maxi(int(float(n) * 0.4), 4), randf_range(7.0, 10.0),
				2.4, ResourceNode.FOREST_DECOR)
		else:
			_spawn_tree_cluster(Vector3(cx, 0.0, cz), n, randf_range(7.0, 10.0), 1.6,
				ResourceNode.FOREST_WALL if FOREST_WALL_ENABLED else ResourceNode.FOREST_NORMAL)
		placed += 1
	band_trees_placed = placed
	print("[КАРТА] масштаб %.2f: рощ в новой полосе %d (попыток %d)" % [map_scale, placed, attempts])

func _add_corner_forests() -> void:
	var radius_mult: float = sqrt(CORNER_AREA_MULT)          # площадь ×3
	var count_mult:  float = CORNER_AREA_MULT * CORNER_DENSITY_MULT   # ×6 деревьев
	for c in corner_centers():
		var center: Vector3 = c
		# Угол вражеской базы (+X,+Z): массив сдвинут наружу, чтобы не зарасти
		# по замку и плацу, откуда выходят отряды
		if center.x > 0.0 and center.z > 0.0:
			center += Vector3(8.0, 0.0, 8.0)
		# Три перекрывающихся пятна вместо одного круга — край леса рваный,
		# без «циркульной» границы
		for i in range(int(round(3.0 * density_mult()))):
			var jspread: float = 7.0 * map_scale
			var jitter := Vector3(randf_range(-jspread, jspread), 0.0, randf_range(-jspread, jspread))
			var radius: float = randf_range(5.0, 8.0) * radius_mult
			var count:  int   = int(randf_range(7.0, 11.0) * count_mult)
			# Правый берег — зона орды: редкая проходимая роща вместо стены
			if c.x > 0.0 and river_live():
				_spawn_tree_cluster(center + jitter, maxi(int(float(count) * EAST_CORNER_DENSITY), 3),
					radius, 2.6, ResourceNode.FOREST_DECOR)
				continue
			# Угловые массивы — лес-стена (естественная граница карты)
			_spawn_tree_cluster(center + jitter, count, radius, 1.6,
				ResourceNode.FOREST_WALL if FOREST_WALL_ENABLED else ResourceNode.FOREST_NORMAL)

# Овальная роща: деревья рассыпаны по эллипсу со случайной ориентацией,
# с минимальной дистанцией между стволами — никаких рядов/«заборов».
# Каждое дерево — отдельный StaticBody3D (ResourceNode), зафиксированный
# в мировых координатах; billboard только на его собственном спрайте.
# min_gap — минимальный просвет между стволами: чем он меньше, тем гуще лес
func _spawn_tree_cluster(center: Vector3, count: int, radius: float = 5.5, min_gap: float = 1.7,
		kind: int = 0) -> void:
	var ell_ang   := randf() * TAU                 # ориентация эллипса рощи
	var rz_factor := randf_range(0.6, 1.0)         # сжатие: 1.0 = круг, 0.6 = овал
	var placed_pts: Array = []
	for i in range(count):
		var pt := Vector2.ZERO
		var ok := false
		for _attempt in range(10):
			# Равномерная точка в диске (r = R·√u) → эллипс → поворот
			var ang  := randf() * TAU
			var r    := sqrt(randf())
			var cand := Vector2(cos(ang) * r * radius, sin(ang) * r * radius * rz_factor).rotated(ell_ang)
			ok = true
			for q in placed_pts:
				if cand.distance_to(q) < min_gap:
					ok = false
					break
			if ok:
				pt = cand
				break
		if not ok:
			continue
		placed_pts.append(pt)
		# Дерево, попавшее на безопасную зону базы, просто не сажаем —
		# так роща обтекает базу, а не срезается ровным краем
		if _is_reserved(center.x + pt.x, center.z + pt.y):
			continue
		# И не сажаем за краем мира: угловые массивы с их разлётом легко
		# выплёскивались наружу, и стволы висели в черноте
		if not _fits_in_map(center.x + pt.x, center.z + pt.y):
			continue
		# И не в реку, и не на самую кромку: ствол в воде — не роща, а преграда
		if veg_river_blocked(center.x + pt.x, center.z + pt.y) \
				or near_river(center.x + pt.x, center.z + pt.y, 1.5):
			continue
		# Угловые массивы — тоже стена; всё прочее у стены не растёт
		if FOREST_WALL_ENABLED and kind != ResourceNode.FOREST_WALL and _in_wall_zone(center.x + pt.x, center.z + pt.y, 0.0):
			continue
		var tree := ResourceNode.new()
		tree.resource_type = Constants.RESOURCE_WOOD
		tree.remaining     = randf_range(480.0, 720.0) * TREE_WOOD_MULT   # 3x ёмкость
		tree.tree_variant  = randi_range(1, 4)
		tree.forest_kind   = kind
		if kind == ResourceNode.FOREST_DECOR:
			tree.tree_scale = randf_range(0.8, 1.1)
		elif kind == ResourceNode.FOREST_WALL:
			tree.tree_scale = randf_range(0.9, 1.35)
		_world.add_child(tree)
		var px := center.x + pt.x
		var pz := center.z + pt.y
		tree.global_position = Vector3(px, get_terrain_height(px, pz), pz)

func _setup_camera() -> RTSCamera:
	# Иерархия: Main → CameraPivot (Node3D, ЕДИНСТВЕННЫЙ вращающийся узел)
	#                    └── Camera3D (смотрит на пивот под углом)
	# Мир (World) при этом никогда не трансформируется.
	var pivot := Node3D.new()
	pivot.name = "CameraPivot"
	add_child(pivot)
	var camera := RTSCamera.new()
	pivot.add_child(camera)
	# Отдаём камере СЫРУЮ половину карты — сам отступ под текущий зум и
	# соотношение сторон экрана она теперь считает внутри (RTSCamera._clamp_focus)
	camera.set_bounds(MAP_HALF_X - MAP_EDGE_MARGIN, MAP_HALF_Z - MAP_EDGE_MARGIN)
	camera.make_current()
	# ТОЧКА СЛУХА — НА ЗЕМЛЕ В ФОКУСЕ, А НЕ НА КАМЕРЕ. В ортографии камера
	# унесена на 400 м назад (RTSCamera.ORTHO_DISTANCE), и как слушатель она
	# бесполезна: любой 3D-звук оказался бы дальше max_distance. Слушатель —
	# ребёнок пивота, то есть всегда стоит там, куда игрок смотрит. Отсюда и
	# нужное поведение: подвёл камеру к рабочим — слышно топоры, увёл — тишина
	var listener := AudioListener3D.new()
	listener.name = "Listener"
	listener.position = Vector3(0.0, 2.0, 0.0)
	pivot.add_child(listener)
	listener.make_current()
	return camera

# ─────────────────────────────────────────────────────────────────────────────
# РЕЛЬЕФ
#
# Поле было ОДНИМ квадратом сплошного цвета. В ортографии, где нет ни схождения
# перспективы, ни изменения размера с расстоянием, такая земля читается ровно
# как «плоская школьная доска»: ни одной опорной точки для глаза.
#
# Здесь земля становится настоящей поверхностью: сетка вершин с плавными
# пологими волнами. Свет падает на склоны под разными углами — и появляется
# светотень, то есть ОБЪЁМ. Никаких текстур для этого не нужно.
#
# ВЫСОТА СЧИТАЕТСЯ АНАЛИТИЧЕСКИ (сумма синусов), а не хранится в карте высот.
# Это принципиально: get_terrain_height() обязан возвращать РОВНО ту же высоту,
# что и вершина меша, иначе бойцы поедут под землю или повиснут в воздухе.
# Одна функция — один источник правды и для картинки, и для игры.
#
# АМПЛИТУДА НАМЕРЕННО МАЛА (RELIEF_AMP). Волны дают светотень, но не мешают
# игре: движение остаётся плоским по XZ, дистанции и формации не плывут,
# разбор клика по плоскости y=0 ошибается меньше чем на метр.
# ─────────────────────────────────────────────────────────────────────────────
## Выключатель рельефа. false — прежняя идеально плоская доска
const TERRAIN_RELIEF := true
## Высота волн, метры (от впадины до гребня — вдвое больше)
const RELIEF_AMP := 0.85
## Шаг сетки вершин, метры. Мельче — плавнее свет, но больше треугольников
const RELIEF_STEP := 2.5
## ── МАСШТАБ ТАЙЛА ТРАВЫ (заказ владельца 10.09.2026) ──────────────────────
## Клетка рельефа — 2.5 м, и на неё ложился РОВНО ОДИН тайл травы: рисунок
## читался как «гигантские пиксели». Клетка делится на GRASS_SUBDIV² подквадов,
## каждый со своим полным тайлом, — узор вдвое мельче при той же геометрии
## рельефа. Гора, песок брода и вода не дробятся: там тайл крупный по замыслу
const GRASS_SUBDIV := 2
## ── ЦВЕТ ТРАВЫ (заказ владельца 10.09.2026: «чисто зелёный насыщенный») ───
## Множитель поверх текстуры тайлсета: у Tiny Swords трава жёлто-оливковая, и
## на карте это читалось как выгоревшее поле. Красный и синий каналы срезаны,
## зелёный оставлен полным — палитра пиксель-арта сохраняется, оттенок уходит
## в чистую зелень
const GRASS_TINT := Color(0.62, 1.0, 0.52)
## Оттенок песчаных кос брода: тёплый, без зелёного множителя травы
const SAND_TINT := Color(1.0, 0.93, 0.78)

## ЕДИНСТВЕННЫЙ ИСТОЧНИК ВЫСОТЫ: и для меша земли, и для всего, что на ней стоит
func get_terrain_height(x: float, z: float) -> float:
	if not TERRAIN_RELIEF:
		return 0.0
	# Три несоизмеримые гармоники: узор не повторяется на глаз и не даёт
	# «стиральной доски» — ни одной прямой линии гребней
	return RELIEF_AMP * (
		  0.55 * sin(x * 0.031 + z * 0.017)
		+ 0.30 * sin(x * 0.013 - z * 0.041 + 1.7)
		+ 0.15 * sin(x * 0.077 + z * 0.059 + 3.1)) \
		+ hill_height(x, z) + plateau_height(x, z) - river_depth(x, z) \
		+ (_CMap.elev_at(x, z) if _CMap.on else 0.0)

## ── ПЛАТО ──────────────────────────────────────────────────────────────────
## [cx, cz, r_flat, h, ramp_dir] на каждое; первые — под ничейными рудниками,
## спуск повёрнут к ближнему замку (рудник берут пехотой — к нему должна
## вести дорога), остальные — к середине карты
func plateau_list() -> Array:
	# Пустой список гасит разом и высоту (plateau_height), и числа для ядра
	# (plateau_params), и декор кустов на вершинах. Координаты PLATEAU_SPECS
	# при этом живы: на них стоит рудник Красного ИИ (ai_mine_spot)
	if not HIGHLANDS_ENABLED:
		return []
	if not _plateaus.is_empty():
		return _plateaus
	# ПЛАТО ТОЛЬКО ПОД РУДНИКАМИ НА ПУТИ: рудник у брода стоит на песке
	# переправы, и плато под ним завалило бы реку и сам брод
	var spots: Array = gold_mine_spots().slice(0, GOLD_MINE_T.size())
	var toward: Array = [PLAYER_BASE_ANCHOR, ENEMY_BASE_ANCHOR]
	for i in range(spots.size()):
		var p: Vector3 = spots[i]
		var b: Vector3 = toward[i % 2]
		_plateaus.append([p.x, p.z, PLATEAU_MINE_R, PLATEAU_MINE_H, atan2(b.z - p.z, b.x - p.x)])
	for s in PLATEAU_SPECS:
		var sx: float = float(s[0])
		var sz: float = float(s[1])
		_plateaus.append([sx, sz, float(s[2]), float(s[3]), atan2(-sz, -sx)])
	return _plateaus

## Те же числа плоским массивом — для ядра (ArmyCore.SetPlateaus), по 5 на плато
func plateau_params() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in plateau_list():
		for v in p:
			out.append(float(v))
	return out

func plateau_height(x: float, z: float) -> float:
	var total := 0.0
	for p in plateau_list():
		var dx: float = x - float(p[0])
		var dz: float = z - float(p[1])
		var r_flat: float = float(p[2])
		var reach: float = r_flat + PLATEAU_RAMP_GENTLE
		if absf(dx) > reach or absf(dz) > reach:
			continue
		var h: float = float(p[3])
		var d: float = sqrt(dx * dx + dz * dz)
		if d <= r_flat:
			total += h
			continue
		var da: float = absf(wrapf(atan2(dz, dx) - float(p[4]), -PI, PI))
		var k: float = 1.0 - smoothstep(PLATEAU_RAMP_CONE, PLATEAU_RAMP_CONE + 0.6, da)
		var w: float = PLATEAU_RAMP_STEEP + (PLATEAU_RAMP_GENTLE - PLATEAU_RAMP_STEEP) * k
		var t: float = clampf((d - r_flat) / w, 0.0, 1.0)
		total += h * (1.0 - t * t * (3.0 - 2.0 * t))
	return total

## Зеркало воды: ровное поперёк русла, на WATER_DROP глубины ниже кромки
## берега; в броду — по щиколотку над дном
func water_surface_y(x: float, z: float) -> float:
	var full: float = FORD_DEPTH if in_ford(z) else RIVER_DEPTH
	return get_terrain_height(x, z) + river_depth(x, z) - full * WATER_DROP + 0.02

## Оттенок травы в низине: 0 — основной лист, 1 — оливковое пятно, 2 — тёмное
func grass_shade(x: float, z: float) -> int:
	var n: float = sin(x * 0.037 + z * 0.023) + 0.6 * sin(x * 0.011 - z * 0.049 + 2.0) \
		+ 0.4 * sin(x * 0.09 + z * 0.07)
	if n > 0.75:
		return 1
	if n < -0.95:
		return 2
	return 0

## Центр горы — от якоря базы игрока (goblin_config.HILL_OFFSET)
func hill_center() -> Vector2:
	var o: Vector2 = _GobCfg.HILL_OFFSET
	return Vector2(PLAYER_BASE_ANCHOR.x + o.x, PLAYER_BASE_ANCHOR.z + o.y)

## Подъём горы в точке: гауссов колокол, σ = HILL_RADIUS / 2
func hill_height(x: float, z: float) -> float:
	if not HIGHLANDS_ENABLED or HILL_HEIGHT <= 0.0:
		return 0.0
	var c := hill_center()
	var dx: float = x - c.x
	var dz: float = z - c.y
	var s: float = HILL_RADIUS * 0.5
	var q: float = (dx * dx + dz * dz) / (2.0 * s * s)
	if q > 12.0:
		return 0.0
	return HILL_HEIGHT * exp(-q)

## Ось русла: x середины реки на данной широте z
func river_x(z: float) -> float:
	return RIVER_MEANDER * sin(z * RIVER_MEANDER_K) + RIVER_MEANDER2 * sin(z * RIVER_MEANDER2_K)

## Наклон оси русла dx/dz (производная river_x)
func river_dx(z: float) -> float:
	return RIVER_MEANDER * RIVER_MEANDER_K * cos(z * RIVER_MEANDER_K) \
		+ RIVER_MEANDER2 * RIVER_MEANDER2_K * cos(z * RIVER_MEANDER2_K)

## Все параметры оси русла в материал (шейдеры воды, пены, песка, берега, земли)
func river_shader_params(m: ShaderMaterial) -> void:
	m.set_shader_parameter("meander", RIVER_MEANDER)
	m.set_shader_parameter("meander_k", RIVER_MEANDER_K)
	m.set_shader_parameter("meander2", RIVER_MEANDER2)
	m.set_shader_parameter("meander2_k", RIVER_MEANDER2_K)

## ── БИОМ ПРАВОГО БЕРЕГА — ЗОНА ОРДЫ (ТЗ 13.11.2026, вечер) ─────────────────
## Земля правее оси русла перекрашивается из травы в палитру выжженной земли
## (референс владельца — рыжая почва и скалы); узор тайла тот же. Только
## картинка: проходимость, лес и ресурсы от биома не зависят. Ту же палитру
## берут скалы и кромка травы правого берега (bank_wall) и мини-карта
const ORC_BIOME := true
const ORC_DARK := Color(0.33, 0.17, 0.10)
const ORC_MID := Color(0.62, 0.36, 0.20)
const ORC_LIGHT := Color(0.84, 0.58, 0.33)
## Скалы берега: левый (люди) — серо-бирюзовый камень тайлсета, правый —
## СТРОГО СЕРЫЙ и малоконтрастный (ТЗ 13.11.2026, ночь: «без оранжевого,
## почти не заметен»; высоту обрыва справа режет east_wall_k шейдера)
const ROCK_W_DARK := Color(0.25, 0.36, 0.38)
const ROCK_W_MID := Color(0.40, 0.57, 0.58)
const ROCK_W_LIGHT := Color(0.60, 0.78, 0.76)
const ROCK_E_DARK := Color(0.38, 0.38, 0.38)
const ROCK_E_MID := Color(0.46, 0.46, 0.46)
const ROCK_E_LIGHT := Color(0.54, 0.54, 0.54)
## ТЗ 14.11.2026, п. 1: правый берег — тёмно-зелёная трава того же тайла
## (множитель к GRASS_TINT; ручка perf_config.orc_dark_grass) и строго серый
## камень обоих берегов (ручка bank_rock_grey)
const ORC_GRASS_K := Color(0.70, 0.80, 0.66)
const ROCK_GREY_DARK := Color(0.33, 0.33, 0.34)
const ROCK_GREY_MID := Color(0.47, 0.47, 0.48)
const ROCK_GREY_LIGHT := Color(0.62, 0.62, 0.63)

## Вес биома орды в точке: 0 — левый берег, 1 — правый (шов под руслом)
func orc_biome(x: float, z: float) -> float:
	if not ORC_BIOME or not river_live():
		return 0.0
	return smoothstep(-4.0, 4.0, x - river_x(z))

func biome_shader_params(m: ShaderMaterial) -> void:
	river_shader_params(m)
	m.set_shader_parameter("biome_on", 1.0 if ORC_BIOME else 0.0)
	m.set_shader_parameter("orc_dark", ORC_DARK)
	m.set_shader_parameter("orc_mid", ORC_MID)
	m.set_shader_parameter("orc_light", ORC_LIGHT)
	m.set_shader_parameter("orc_grass", 1.0 if _Opt.orc_dark_grass else 0.0)
	m.set_shader_parameter("orc_grass_k", ORC_GRASS_K)

## В полосе брода (по Z)? Брод — мелководье, по нему ходят
func in_ford(z: float) -> bool:
	return absf(z - FORD_Z) < FORD_HALF

## ── КРОМКИ БРОДА — ВОДА (ТЗ 22.11.2026, п. Б1, ручка ford_drown_edge) ──────
## Шейдер мели (ford_water) переходит в глубокую воду за 7 м до края полосы,
## и крайние метры брода выглядели рекой, по которой ходят. Проходимая полоса
## уже на FORD_DROWN_EDGE с каждой стороны; кромки — вода по правилу русла:
## туда не ходят, столкнутый тонет. Рельеф, мель и картинка не меняются
const FORD_DROWN_EDGE := 4.0
static func ford_walk_half() -> float:
	return FORD_HALF - (FORD_DROWN_EDGE if _Opt.ford_drown_edge else 0.0)

func in_ford_walk(z: float) -> bool:
	return absf(z - FORD_Z) < ford_walk_half()

## Просадка дна: глубокая вода — RIVER_DEPTH, брод — FORD_DEPTH, берег
## сходит на нет за RIVER_BANK метров
## РУСЛО СУЩЕСТВУЕТ ТОЛЬКО В ПОЛЕ КАРТЫ. Формула по z бесконечна, а стенды
## ставят бойцов далеко за краем (z = ±400 при x ≈ 0 — обычный приём), и без
## этой оговорки они оказывались «в воде» и уезжали вдоль берега
func river_in_field(z: float) -> bool:
	return absf(z) <= MAP_HALF_Z

func river_depth(x: float, z: float) -> float:
	if _CMap.on:
		return _CMap.depth_at(x, z)
	if not river_live() or not river_in_field(z):
		return 0.0
	var d: float = absf(x - river_x(z))
	var edge: float = RIVER_HALF_W + RIVER_BANK
	if d >= edge:
		return 0.0
	var depth: float = FORD_DEPTH if in_ford(z) else RIVER_DEPTH
	var t: float = clampf((edge - d) / RIVER_BANK, 0.0, 1.0)
	return depth * t

## ── ДОРОГА ЧЕРЕЗ БРОД: ВХОД И ВЫХОД, С СОХРАНЕНИЕМ МЕСТА В СТРОЮ ─────────
## Жалоба владельца со скриншотом (спринт 15): «армия выстраивается в тонкую
## шеренгу по одному вдоль края воды». Виноват был не поиск пути (его нет
## вовсе), а ЕДИНСТВЕННАЯ ТОЧКА, к которой сходились все: боец, чей шаг упёрся
## в воду, скользил вдоль берега строго к середине брода (slide_around_water),
## и шестьдесят человек шли в одну и ту же щель друг за другом.
##
## ТЕПЕРЬ ДОРОГА ВЫДАЁТСЯ ПРИКАЗОМ, А НЕ ВЫТАЛКИВАНИЕМ, И У КАЖДОГО СВОЯ
## ПОЛОСА. `lane_dz` — смещение бойца от центра отряда вдоль русла; брод шириной
## 2 × FORD_HALF = 36 м вмещает любой строй целиком, поэтому отряд входит в воду
## тем же фронтом, каким шёл по берегу. Это тот же приём, что у переноса стены
## строя (Unit._wall_goal): всем один вектор, взаимное расположение не меняется.
##
## Возвращает [вход, выход] или пустой массив, если река на пути не лежит.
func ford_route(from_p: Vector3, to_p: Vector3, lane_dz: float) -> Array:
	if not river_live():
		return []
	# Река существует только в поле карты; за его краем дороги нет
	if not river_in_field(from_p.z) and not river_in_field(to_p.z):
		return []
	# ── БЕРЕГА РАЗНЫЕ? ────────────────────────────────────────────────────
	# Знак «с какой стороны от оси русла» — единственное, что здесь нужно:
	# берег один, значит река на пути не лежит и дорога не нужна вовсе
	var s_from: float = signf(from_p.x - river_x(from_p.z))
	var s_to: float = signf(to_p.x - river_x(to_p.z))
	if s_from == 0.0 or s_to == 0.0 or s_from == s_to:
		return []
	# Оба конца уже в полосе брода — отрезок между ними из неё не выходит
	# (полоса задана интервалом по Z и выпукла), и вести некуда
	if in_ford_walk(from_p.z) and in_ford_walk(to_p.z):
		return []
	# Своя полоса бойца, зажатая в проходимую ширину брода
	var lim: float = maxf(ford_walk_half() - FORD_LANE_MARGIN, 0.0)
	var lane_z: float = FORD_Z + clampf(lane_dz, -lim, lim)
	# Вход и выход — на сухих кромках откоса, по разные стороны русла
	var off: float = RIVER_HALF_W + RIVER_BANK
	var axis: float = river_x(lane_z)
	var a := Vector3(axis + s_from * off, 0.0, lane_z)
	var b := Vector3(axis - s_from * off, 0.0, lane_z)
	return [a, b]

## Точка ближе margin к руслу (включая само русло и брод)
## ── ЗАПРЕТ ПОСАДОК У ВОДЫ (ТЗ 24.09.2026, п. 10) ──────────────────────────
## is_water() считает брод СУШЕЙ — он для ходьбы, — и все садки, спрашивавшие
## только его, сажали грибы, кусты и деревья прямо в воду брода. Теперь
## растительность и декор не встают ни на зеркало воды (оно накрывает и откос,
## near_river(RIVER_BANK)), ни на песчаные косы у брода (FORD_BANK_CLEAR):
## там был «лес стеной прямо в воду»
const FORD_BANK_CLEAR := 7.0
func veg_river_blocked(x: float, z: float) -> bool:
	if is_water(x, z):
		return true
	if not river_live() or not river_in_field(z):
		return false
	if near_river(x, z, RIVER_BANK + 0.8):
		return true
	return absf(z - FORD_Z) < FORD_HALF + 4.0 and near_river(x, z, RIVER_BANK + FORD_BANK_CLEAR)

## ── КЛЕТКА ЗЕМЛИ ЦЕЛИКОМ ПОД ВОДОЙ (ТЗ 13.11.2026, урез без лесенки) ──────
## Прежде меш земли вырезал клетку по is_water ЦЕНТРА, и край выреза — ступени
## по 2.5 м — и был урезом: над вырезом виднелось зеркало, даже где откос уже
## выше воды. Теперь режется только клетка, у которой ВСЕ углы глубже зеркала
## на GROUND_DROWN_PAD (просадка вогнута по x — минимум на углах), а линию
## «земля/вода» рисует буфер глубины: зеркало ровное, откос наклонный, их
## пересечение — гладкий урез. Только картинка: is_water не тронут
const GROUND_DROWN_PAD := 0.25
func _ground_drowned(x0: float, z0: float, x1: float, z1: float) -> bool:
	var need: float = RIVER_DEPTH * WATER_DROP + GROUND_DROWN_PAD
	for p in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]:
		var q: Vector2 = p
		if not is_water(q.x, q.y) or river_depth(q.x, q.y) < need:
			return false
	return true

## Точка под зеркалом воды (там, где его рисует _spawn_river)
func in_water_mesh(x: float, z: float) -> bool:
	return river_live() and river_in_field(z) and near_river(x, z, RIVER_BANK)

## Песчаная коса у брода: неровная кромка (шум по Z), чтобы берег не был линейкой
func ford_sand(x: float, z: float) -> bool:
	if _CMap.on:
		return _CMap.ford_at(x, z) or _CMap.ground_at(x, z) == _CMap.G_SAND
	if not river_live() or absf(z - FORD_Z) > FORD_HALF + 3.0:
		return false
	var wob: float = 1.6 * sin(z * 0.37) + 1.1 * sin(z * 0.91 + 1.3)
	var edge_fade: float = clampf((FORD_HALF + 3.0 - absf(z - FORD_Z)) / 5.0, 0.0, 1.0)
	return near_river(x, z, RIVER_BANK + (3.0 + FORD_BANK_CLEAR * 0.6 + wob) * edge_fade)

## Клетка рельефа, которую может задеть коса ford_sand() (волна ≤ 2.7 м) —
## с запасом в клетку: кромку внутри режет ford_sand.gdshader (ТЗ 13.11.2026)
const SAND_LIFT := 0.02          # накладка песка над травой, м
func _ford_sand_cell(cx: float, cz: float) -> bool:
	var pad: float = RELIEF_STEP * 1.5
	if absf(cz - FORD_Z) > FORD_HALF + 3.0 + pad:
		return false
	return near_river(cx, cz, RIVER_BANK + 3.0 + FORD_BANK_CLEAR * 0.6 + 2.7 + pad)

func near_river(x: float, z: float, margin: float = 0.0) -> bool:
	if not river_live() or not river_in_field(z):
		return false
	return absf(x - river_x(z)) < RIVER_HALF_W + margin

# ─────────────────────────────────────────────────────────────────────────────
# НОРМАЛЬ ЗЕМЛИ — АНАЛИТИЧЕСКАЯ, А НЕ ПО ТРЕУГОЛЬНИКАМ
#
# ПОЧЕМУ ПОЛЕ БЫЛО «ПОЛОСАТЫМ». Меш земли собирается через SurfaceTool БЕЗ
# индексации: на каждый квад кладутся шесть отдельных вершин. У такой геометрии
# generate_normals() физически не может усреднить нормаль между соседями —
# он даёт ОДНУ нормаль на треугольник. В результате пологая волнистая земля
# разбивалась на 4 тысячи плоских граней со скачком освещённости на каждом
# стыке: глаз читал это как чешую или тигровые полосы по всему полю. Второй
# встречный источник света (см. _setup_environment) только усиливал рисунок.
#
# Высота задана формулой, значит и наклон можно взять ТОЧНО — производной по
# x и z, а не приближением по соседним вершинам. Нормаль получается идеально
# гладкой, свет ложится непрерывно, гранёности нет вовсе. И это ровно тот же
# «единственный источник правды», что и у get_terrain_height().
# ─────────────────────────────────────────────────────────────────────────────
func terrain_normal(x: float, z: float) -> Vector3:
	if not TERRAIN_RELIEF:
		return Vector3.UP
	# Высота стала СОСТАВНОЙ (гармоники + гора + русло, 09.09.2026), и
	# аналитическая производная перестала быть одной формулой. Берём наклон
	# центральной разностью с малым шагом: это по-прежнему ЕДИНЫЙ источник
	# правды (та же get_terrain_height), гладкость та же — шаг много меньше
	# клетки сетки, а зовётся это только при сборке меша
	var e: float = 0.25
	var dhdx: float = (get_terrain_height(x + e, z) - get_terrain_height(x - e, z)) / (2.0 * e)
	var dhdz: float = (get_terrain_height(x, z + e) - get_terrain_height(x, z - e)) / (2.0 * e)
	return Vector3(-dhdx, 1.0, -dhdz).normalized()

func _build_flat_terrain() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Playfield"
	var mat := StandardMaterial3D.new()
	mat.albedo_color   = Color(0.26, 0.50, 0.20)
	mat.roughness      = 0.90
	# Цвет вершин подмешивает лёгкую пятнистость луга поверх светотени
	mat.vertex_color_use_as_albedo = true

	if not TERRAIN_RELIEF:
		var plane := PlaneMesh.new()
		plane.size     = Vector2(MAP_HALF_X * 2.0, MAP_HALF_Z * 2.0)
		plane.material = mat
		mi.mesh        = plane
		mi.position.y  = 0.001
		add_child(mi)
		return

	# ── ЗЕМЛЯ ИЗ ТАЙЛОВ (заказ владельца, 09.09.2026) ───────────────────────
	# Та же сетка клеток RELIEF_STEP по рельефу, но каждая клетка получает
	# UV одного тайла атласа: трава (Tilemap_Flat), песок у брода, площадка
	# и стена обрыва на горе (Tilemap_Elevation), а вода — отдельным мешем с
	# Water.png повтором (см. _spawn_river). Три поверхности — три текстуры;
	# один вызов отрисовки на каждую. Пиксель-арт фильтруется NEAREST.
	# Без текстур на диске остаётся прежняя зелёная земля: визуал игру не роняет
	var grass_tex: Texture2D = load(TILE_FLAT_PATH) as Texture2D \
		if ResourceLoader.exists(TILE_FLAT_PATH) else null
	var elev_tex: Texture2D = load(TILE_ELEV_PATH) as Texture2D \
		if ResourceLoader.exists(TILE_ELEV_PATH) else null
	# Листы оттенков: свой SurfaceTool на каждый (материал — одна текстура)
	var color_tex: Dictionary = {}
	var color_st: Dictionary = {}
	for k in [COLOR_PLATEAU, COLOR_BANK, COLOR_PATCH_A, COLOR_PATCH_B]:
		var cp: String = TILE_COLOR_PATH % k
		if color_tex.has(k) or not ResourceLoader.exists(cp):
			continue
		var ct := load(cp) as Texture2D
		if ct == null:
			continue
		color_tex[k] = ct
		var cst := SurfaceTool.new()
		cst.begin(Mesh.PRIMITIVE_TRIANGLES)
		color_st[k] = cst
	var nx: int = int(ceil(MAP_HALF_X * 2.0 / RELIEF_STEP))
	var nz: int = int(ceil(MAP_HALF_Z * 2.0 / RELIEF_STEP))
	var dx: float = MAP_HALF_X * 2.0 / float(nx)
	var dz: float = MAP_HALF_Z * 2.0 / float(nz)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_hill := SurfaceTool.new()
	st_hill.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Песок брода — своим мешем: материал травы умножает всё на зелёный
	# GRASS_TINT, и песок выходил салатовым (ТЗ 24.09.2026, п. 10)
	var st_sand := SurfaceTool.new()
	st_sand.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sand_quads := 0
	var hill_quads := 0
	for iz in range(nz):
		for ix in range(nx):
			var x0: float = -MAP_HALF_X + float(ix) * dx
			var x1: float = x0 + dx
			var z0: float = -MAP_HALF_Z + float(iz) * dz
			var z1: float = z0 + dz
			var cx: float = (x0 + x1) * 0.5
			var cz: float = (z0 + z1) * 0.5
			# Вода — своим мешем (см. _spawn_river): дно здесь не рисуем.
			# Только клетку, ЦЕЛИКОМ ушедшую под зеркало (ТЗ 13.11.2026): вырез
			# по центру клетки давал урез лесенкой в 2.5 м — см. _ground_drowned
			if river_live() and _ground_drowned(x0, z0, x1, z1):
				continue
			var a := Vector3(x0, get_terrain_height(x0, z0), z0)
			var b := Vector3(x1, get_terrain_height(x1, z0), z0)
			var c := Vector3(x1, get_terrain_height(x1, z1), z1)
			var d := Vector3(x0, get_terrain_height(x0, z1), z1)
			# ── КАКОЙ ТАЙЛ ───────────────────────────────────────────────
			var hill_h: float = hill_height(cx, cz)
			var target: SurfaceTool = st
			var tile: Vector2i = TILE_GRASS
			var cols: int = FLAT_COLS
			var rows: int = FLAT_ROWS
			var nrm: Vector3 = terrain_normal(cx, cz)
			var slope: float = sqrt(nrm.x * nrm.x + nrm.z * nrm.z)
			var ph: float = plateau_height(cx, cz)
			var ford_here: bool = river_live() and in_ford(cz)
			var bank_here: bool = river_live() and not ford_here and river_depth(cx, cz) > 0.001
			if elev_tex != null and hill_h >= HILL_HEIGHT * HILL_TOP_FRAC:
				# Гора — камень (Tilemap_Elevation): площадка или стена по крутизне
				target = st_hill
				cols = ELEV_COLS
				rows = ELEV_ROWS
				tile = TILE_ELEV_WALL if slope > HILL_CLIFF_SLOPE else TILE_ELEV_TOP
				hill_quads += 1
			elif color_st.has(COLOR_PLATEAU) and ph >= PLATEAU_TILE_MIN:
				# Плато — трава на обрыве: спуск (пологий) травой, обрыв стеной
				target = color_st[COLOR_PLATEAU]
				cols = COLOR_COLS
				rows = COLOR_ROWS
				tile = TILE_COLOR_WALL if slope > PLATEAU_WALL_SLOPE else TILE_COLOR_TOP
			elif color_st.has(COLOR_BANK) and bank_here:
				# Откос берега — трава берегового листа. Тайл стены обрыва по
				# клетке снят (ТЗ 13.11.2026): с землёй под урезом он выглядывал
				# над водой полосами — «лесенка». Стена берега теперь — лента по
				# урезу поверх травы (_spawn_bank_walls, второй заход 13.11)
				target = color_st[COLOR_BANK]
				cols = COLOR_COLS
				rows = COLOR_ROWS
				tile = TILE_COLOR_LOW
			elif GRASS_UNIFORM and color_st.has(GRASS_BASE_SHEET):
				# ОДНА ТРАВА НА ВСЮ КАРТУ (ТЗ 11.10.2026, ч. 1 п. 3): основной —
				# зелёный лист середины карты, салатовый Tilemap_Flat по краям
				# и ступенчатые пятна оттенков сняты
				target = color_st[GRASS_BASE_SHEET]
				cols = COLOR_COLS
				rows = COLOR_ROWS
				tile = TILE_COLOR_LOW
			else:
				# Пятна травы другого оттенка поверх основного листа
				var shade: int = grass_shade(cx, cz)
				var ck: int = COLOR_PATCH_A if shade == 1 else COLOR_PATCH_B
				if shade != 0 and color_st.has(ck):
					target = color_st[ck]
					cols = COLOR_COLS
					rows = COLOR_ROWS
					tile = TILE_COLOR_LOW
			# Полпикселя внутрь от кромки тайла — иначе фильтрация тянет
			# соседний тайл атласа тонкой линией по швам
			var u0: float = (float(tile.x) + 0.5 / float(TILE_PX)) / float(cols)
			var u1: float = (float(tile.x) + 1.0 - 0.5 / float(TILE_PX)) / float(cols)
			var v0: float = (float(tile.y) + 0.5 / float(TILE_PX)) / float(rows)
			var v1: float = (float(tile.y) + 1.0 - 0.5 / float(TILE_PX)) / float(rows)
			var uvs: Array = [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1),
				Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)]
			# ── ТАЙЛ ТРАВЫ МЕЛЬЧЕ КЛЕТКИ РЕЛЬЕФА ───────────────────────────
			# Клетка режется на sub×sub подквадов, и КАЖДЫЙ получает полный
			# тайл: рисунок травы становится вдвое мельче, а сетка рельефа и
			# выбор тайла остаются те же. Гора и песок брода не дробятся
			var sub: int = 1
			if target != st_hill:
				sub = GRASS_SUBDIV
			for sz2 in range(sub):
				for sx2 in range(sub):
					var xa: float = x0 + dx * float(sx2) / float(sub)
					var xb: float = x0 + dx * float(sx2 + 1) / float(sub)
					var za: float = z0 + dz * float(sz2) / float(sub)
					var zb: float = z0 + dz * float(sz2 + 1) / float(sub)
					var verts: Array = [
						Vector3(xa, get_terrain_height(xa, za), za),
						Vector3(xb, get_terrain_height(xb, za), za),
						Vector3(xb, get_terrain_height(xb, zb), zb),
						Vector3(xa, get_terrain_height(xa, za), za),
						Vector3(xb, get_terrain_height(xb, zb), zb),
						Vector3(xa, get_terrain_height(xa, zb), zb),
					]
					for k in range(6):
						var p: Vector3 = verts[k]
						# Пятнистость привязана к координатам, а не к randf():
						# узор одинаков при каждом запуске и не мерцает
						var tint: float = 0.94 + 0.06 * sin(p.x * 0.21 + p.z * 0.33)
						target.set_color(Color(tint, tint, tint))
						# НОРМАЛЬ — ПО ФОРМУЛЕ РЕЛЬЕФА (см. terrain_normal):
						# generate_normals() на неиндексированной сетке даёт по
						# одной нормали на треугольник, и поле распадается на
						# тысячи плоских граней
						target.set_normal(terrain_normal(p.x, p.z))
						target.set_uv(uvs[k])
						target.add_vertex(p)
			# ── ПЕСЧАНАЯ КОСА БРОДА — НАКЛАДКОЙ ПОВЕРХ ТРАВЫ (ТЗ 13.11.2026) ──
			# (ТЗ 24.09.2026, п. 10: коса шире прежних 3 м, кромка неровная.)
			# Был тайл клетки вместо травы — кромка лесенкой по 2.5 м. Теперь
			# трава под косой есть всегда, а песок ложится отдельным мешем на
			# SAND_LIFT выше, клетками с запасом; кромку режет ford_sand.gdshader
			# по формуле ford_sand() — гладко
			if river_live() and _ford_sand_cell(cx, cz):
				var su0: float = (float(TILE_SAND.x) + 0.5 / float(TILE_PX)) / float(FLAT_COLS)
				var su1: float = (float(TILE_SAND.x) + 1.0 - 0.5 / float(TILE_PX)) / float(FLAT_COLS)
				var sv0: float = (float(TILE_SAND.y) + 0.5 / float(TILE_PX)) / float(FLAT_ROWS)
				var sv1: float = (float(TILE_SAND.y) + 1.0 - 0.5 / float(TILE_PX)) / float(FLAT_ROWS)
				# Дробится как трава (GRASS_SUBDIV), иначе выпуклость рельефа
				# между вершинами клетки протыкала накладку травой; тайл песка —
				# один на клетку, как прежде (UV делится вместе с подквадами)
				var corners2: Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1),
					Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
				for sz3 in range(GRASS_SUBDIV):
					for sx3 in range(GRASS_SUBDIV):
						for k in range(6):
							var c2: Vector2 = corners2[k]
							var fx: float = (float(sx3) + c2.x) / float(GRASS_SUBDIV)
							var fz: float = (float(sz3) + c2.y) / float(GRASS_SUBDIV)
							var qx: float = x0 + dx * fx
							var qz: float = z0 + dz * fz
							var sp := Vector3(qx, get_terrain_height(qx, qz) + SAND_LIFT, qz)
							var stint: float = 0.94 + 0.06 * sin(sp.x * 0.21 + sp.z * 0.33)
							st_sand.set_color(Color(stint, stint, stint))
							st_sand.set_normal(terrain_normal(sp.x, sp.z))
							st_sand.set_uv(Vector2(lerpf(su0, su1, fx), lerpf(sv0, sv1, fz)))
							st_sand.add_vertex(sp)
				sand_quads += 1
	if grass_tex != null:
		mat.albedo_color = GRASS_TINT
		mat.albedo_texture = grass_tex
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	for k in color_st.keys():
		# ── МЕШ ПРОВЕРЯЕТСЯ ДО СОЗДАНИЯ УЗЛА (ТЗ 23.09.2026) ───────────────
		# Здесь `MeshInstance3D.new()` стоял ВЫШЕ проверки, и пустой слой
		# уходил в `continue`, оставляя узел БЕЗ РОДИТЕЛЯ — то есть утечку
		# (Performance.OBJECT_ORPHAN_NODE_COUNT). Пока плато были на карте,
		# слой COLOR_PLATEAU не пустовал никогда, и баг не проявлялся;
		# погашенные возвышенности обнажили его сразу (qa_squad «7 нет утечки
		# узлов»: orphan=1). Узел заводится только тогда, когда его есть чем
		# наполнить
		var cmesh: ArrayMesh = (color_st[k] as SurfaceTool).commit()
		if cmesh == null or cmesh.get_surface_count() == 0:
			continue
		var cmi := MeshInstance3D.new()
		cmi.name = "TerrainColor%d" % int(k)
		cmi.mesh = cmesh
		if ORC_BIOME and river_live():
			# Правый берег — палитра выжженной земли (shaders/ground_biome)
			var bmat := ShaderMaterial.new()
			bmat.shader = load("res://shaders/ground_biome.gdshader") as Shader
			bmat.set_shader_parameter("tex", color_tex[k])
			bmat.set_shader_parameter("tint", GRASS_TINT)
			biome_shader_params(bmat)
			cmi.material_override = bmat
		else:
			var cmat := StandardMaterial3D.new()
			cmat.albedo_color = GRASS_TINT
			cmat.albedo_texture = color_tex[k]
			cmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			cmat.roughness = 0.90
			cmat.vertex_color_use_as_albedo = true
			cmi.material_override = cmat
		add_child(cmi)
	if sand_quads > 0 and grass_tex != null:
		var smi := MeshInstance3D.new()
		smi.name = "FordSand"
		# Кромка косы — в шейдере по формуле ford_sand() (ТЗ 13.11.2026)
		var smat := ShaderMaterial.new()
		smat.shader = load("res://shaders/ford_sand.gdshader") as Shader
		smat.set_shader_parameter("sand_tex", grass_tex)
		smat.set_shader_parameter("tint", SAND_TINT)
		river_shader_params(smat)
		smat.set_shader_parameter("ford_z", FORD_Z)
		smat.set_shader_parameter("ford_half", FORD_HALF)
		smat.set_shader_parameter("base_w", RIVER_HALF_W + RIVER_BANK)
		smat.set_shader_parameter("spread", 3.0 + FORD_BANK_CLEAR * 0.6)
		smi.mesh = st_sand.commit()
		smi.material_override = smat
		add_child(smi)
	if hill_quads > 0:
		var hmi := MeshInstance3D.new()
		hmi.name = "Hill"
		var hmat := StandardMaterial3D.new()
		hmat.albedo_texture = elev_tex
		hmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		hmat.roughness = 0.92
		hmat.vertex_color_use_as_albedo = true
		hmi.mesh = st_hill.commit()
		hmi.material_override = hmat
		add_child(hmi)

# ─────────────────────────────────────────────────────────────────────────────
# КРАЙ МИРА: ЗЕЛЁНЫЙ БОРТИК + ЧЕРНОТА (как в «Казаках»)
# Порядок по высоте: зелёное поле (y=0) → фаска, уходящая вниз и наружу →
# сплошная чёрная плоскость под ней и до горизонта.
# ─────────────────────────────────────────────────────────────────────────────
## Зелёный бортик за краем поля. Выключен заказом владельца (10.09.2026)
const WORLD_BEVEL_SHOWN := false

## Запас черноты под низшей точкой рельефа своей карты, м
const VOID_UNDER := 1.0

func _build_world_edge() -> void:
	# 1. ЧЕРНОТА. Заведомо больше поля, чтобы её край не попал в кадр даже на
	# максимальном отдалении камеры.
	# ЗАПАС СЧИТАН ПОД ЗАДРАННЫЙ НОС: при наклоне 45° и угле обзора 75° верхний
	# луч пирамиды идёт всего в 7.5° ниже горизонта и с высоты 40 м достаёт до
	# земли за ~300 м от камеры. Плюс сама камера уходит к краю (CAM_BOUND по
	# диагонали ~133 м) — итого до ~440 м от центра. Берём с большим запасом от
	# ДЛИННОЙ стороны: чернота обязана уходить за горизонт по всем направлениям
	var void_mi := MeshInstance3D.new()
	void_mi.name = "WorldVoid"
	var void_pl := PlaneMesh.new()
	var void_side: float = MAP_HALF_X * 12.0
	void_pl.size = Vector2(void_side, void_side)
	var vmat := StandardMaterial3D.new()
	vmat.albedo_color = Color(0.02, 0.02, 0.03)
	vmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	void_pl.material  = vmat
	void_mi.mesh      = void_pl
	void_mi.position.y = -MAP_BEVEL_DROP
	# ── ЧЁРНОЕ ПЯТНО У СКАЛ (ТЗ 17.12.2026, ручка cliff_black_fix) ──────────
	# Чернота лежит на −2.5 м, а кисть рельефа своей карты опускает землю
	# ниже (партия 17.12: низина у подножия скал, −2.8 м): плоскость
	# перекрывала землю гранёным чёрным многоугольником. Чернота уходит под
	# самую низкую точку рельефа своей карты
	if _Opt.cliff_black_fix and _CMap.on and _CWorld.terrain_min_y < -MAP_BEVEL_DROP + VOID_UNDER:
		void_mi.position.y = _CWorld.terrain_min_y - VOID_UNDER
	add_child(void_mi)

	# 2. БОРТИК — СНЯТ ЗАКАЗОМ ВЛАДЕЛЬЦА (10.09.2026): «за пределами карты
	# должна быть просто сплошная чёрная пустота». Зелёная фаска по периметру
	# читалась как нарисованная граница мира. Геометрия оставлена под ручкой:
	# она умеет садиться на рельеф и зашивать шов с полем
	if not WORLD_BEVEL_SHOWN:
		_build_world_walls()
		return
	# 2. БОРТИК: рамка между внутренним прямоугольником (край поля, y=0) и
	# внешним (край фаски, опущенный в черноту). Четыре трапеции со скошенными
	# углами. Полуоси РАЗНЫЕ — карта прямоугольная, общий множитель дал бы
	# бортик, вылезающий за поле по длинной оси и режущий его по короткой
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner: Array = []
	var outer: Array = []
	for c in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]:
		var s: Vector2 = c
		inner.append(Vector3(s.x * MAP_HALF_X, 0.0, s.y * MAP_HALF_Z))
		outer.append(Vector3(s.x * (MAP_HALF_X + MAP_BEVEL), -MAP_BEVEL_DROP,
			s.y * (MAP_HALF_Z + MAP_BEVEL)))
	# ── ШОВ С ПОЛЕМ ЗАШИТ ────────────────────────────────────────────────────
	# Внутренняя кромка бортика лежала на y = 0 ровной линией, а край самого
	# поля идёт ПО РЕЛЬЕФУ (get_terrain_height даёт до ±0.85 м). Между ними
	# оставалась щель переменной высоты: сквозь неё по всему периметру
	# просвечивала чернота — рваными полосами, тем шире, чем выше волна.
	# Теперь внутренняя кромка сажается ровно на рельеф и шов исчезает.
	#
	# Дробим каждую сторону на сегменты: одной трапеции на сторону мало —
	# кромка обязана повторять волну, а не срезать её хордой
	const EDGE_SEGMENTS := 24
	for i in range(4):
		var j: int = (i + 1) % 4
		for s2 in range(EDGE_SEGMENTS):
			var t0: float = float(s2) / float(EDGE_SEGMENTS)
			var t1: float = float(s2 + 1) / float(EDGE_SEGMENTS)
			var a: Vector3 = (inner[i] as Vector3).lerp(inner[j], t0)
			var b: Vector3 = (inner[i] as Vector3).lerp(inner[j], t1)
			a.y = get_terrain_height(a.x, a.z)
			b.y = get_terrain_height(b.x, b.z)
			var c2: Vector3 = (outer[i] as Vector3).lerp(outer[j], t1)
			var d: Vector3 = (outer[i] as Vector3).lerp(outer[j], t0)
			# Две стороны рамки смотрят наружу, две внутрь — cull отключён
			# у материала, поэтому порядок обхода на вид не влияет
			st.add_vertex(a); st.add_vertex(b); st.add_vertex(c2)
			st.add_vertex(a); st.add_vertex(c2); st.add_vertex(d)
	st.generate_normals()
	var bevel := MeshInstance3D.new()
	bevel.name = "WorldBevel"
	bevel.mesh = st.commit()
	var bmat := StandardMaterial3D.new()
	# Темнее поля: край читается как срез дёрна, а не как продолжение луга
	bmat.albedo_color = Color(0.17, 0.33, 0.13)
	bmat.roughness    = 0.95
	bmat.cull_mode    = BaseMaterial3D.CULL_DISABLED
	bevel.material_override = bmat
	add_child(bevel)

	_build_world_walls()

## ФИЗИЧЕСКИЕ СТЕНЫ ПЕРИМЕТРА — своей функцией: бортик отключаем, стены нет
func _build_world_walls() -> void:
	# 3. ФИЗИЧЕСКИЕ СТЕНЫ по периметру. Настоящий упор юнитов — зажим в
	# clamp_to_map() (маски в проекте нулевые, стена сама никого не держит).
	#
	# СЛОЙ ВЫБОРА У НИХ СНЯТ (было LAYER_GROUND). Стена высотой 12 м стоит
	# СНАРУЖИ поля, а камера на максимальном отдалении физически оказывается
	# ЗА ней (фокус до CAM_BOUND + вынос 60/tan60 ≈ 35 м, стена на MAP_HALF+0.5).
	# Луч к южной кромке карты шёл из-за стены и протыкал её на высоте ~6 м:
	# правый клик по полосе z ≳ 92 возвращал точку НА СТЕНЕ (ошибка до 5.6 м),
	# а разбор попаданий обрывался на ней — врага, жилу или своего бойца у
	# южного края нельзя было назначить целью вовсе (замер qa_world2, B6).
	# Ловить клик в черноту стена и не должна: точка земли считается
	# аналитически по плоскости y=0, а приказ всё равно зажимается
	# land_target()/clamp_to_map(). Тела оставлены как разметка периметра.
	var walls := StaticBody3D.new()
	walls.name = "WorldWalls"
	walls.collision_layer = 0
	walls.collision_mask  = 0
	var th: float = 1.0
	var h: float  = 12.0
	for side in range(4):
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var horiz: bool = side < 2
		bs.size = Vector3(MAP_HALF_X * 2.0 + th * 2.0, h, th) if horiz \
			else Vector3(th, h, MAP_HALF_Z * 2.0 + th * 2.0)
		cs.shape = bs
		var sign: float = 1.0 if (side % 2) == 0 else -1.0
		cs.position = Vector3(0.0, h * 0.5, sign * (MAP_HALF_Z + th * 0.5)) if horiz \
			else Vector3(sign * (MAP_HALF_X + th * 0.5), h * 0.5, 0.0)
		walls.add_child(cs)
	_world.add_child(walls)

# ─────────────────────────────────────────────────────────────────────────────
# ЛАНДШАФТ: ПРУД, КУСТЫ, ОБЛАКА
# ─────────────────────────────────────────────────────────────────────────────

# Форма берега озера: радиус в зависимости от угла — сумма гармоник,
# поэтому контур плавный, замкнутый и заведомо не круглый/не квадратный
func _lake_radius_at(angle: float) -> float:
	return LAKE_RADIUS * (1.0
		+ 0.17 * sin(angle * 2.0 + 0.7)
		+ 0.11 * sin(angle * 3.0 - 1.9)
		+ 0.06 * sin(angle * 5.0 + 2.6))

func _lake_point(angle: float) -> Vector2:
	var r := _lake_radius_at(angle)
	return Vector2(cos(angle) * r, sin(angle) * r * LAKE_SQUASH)

# Точка (x, z) внутри озера? Юниты по воде и камням в ней не ходят —
# движение проверяет это через GameManager.is_water().
#
# Аналитический тест вместо коллайдера: физические маски в проекте намеренно
# нулевые (см. README — включённые маски давали дрожание на грунте), а форма
# берега и так задана функцией, поэтому проверка точная и без узлов физики.
func is_water(x: float, z: float) -> bool:
	if _CMap.on:
		return _CMap.wet_at(x, z)
	# ── РЕКА: ВОДА — ЭТО ГДЕ ГРУНТ НИЖЕ ЗЕРКАЛА, А НЕ ПОЛОСА ВОКРУГ ОСИ ─────
	# Прежняя мера (RIVER_HALF_W + LAKE_MARGIN) оставляла проходимой всю верхнюю
	# часть откоса, уже залитую водой, — разбор и числа у SHORE_DRY. Брод
	# по-прежнему суша целиком: он для того и нарисован
	if river_live() and river_in_field(z) and not in_ford_walk(z):
		if in_ford(z):
			# Кромка брода: вода по откосу русла, а не по мели
			var dk: float = absf(x - river_x(z))
			var ek: float = RIVER_HALF_W + RIVER_BANK
			if dk < ek and RIVER_DEPTH * clampf((ek - dk) / RIVER_BANK, 0.0, 1.0) > wet_depth():
				return true
		elif river_depth(x, z) > wet_depth():
			return true
	# ОЗЕРО ВРЕМЕННО ОТКЛЮЧЕНО: воды на карте нет вовсе, центр — суша.
	# Одна проверка на самом верху отключает и обход берега, и поиск суши,
	# и все оговорки про воду в приказах — они просто перестают срабатывать
	if not LAKE_ENABLED:
		return false
	var dx := x - LAKE_CENTER.x
	var dz := z - LAKE_CENTER.z
	# Дешёвая отбраковка: подавляющее большинство юнитов далеко от озера
	var max_r := LAKE_RADIUS * 1.35 + LAKE_MARGIN
	if absf(dx) > max_r or absf(dz) > max_r:
		return false
	# Разжимаем по Z обратно — контур становится «радиусом от угла»
	var uz := dz / LAKE_SQUASH
	var dist := sqrt(dx * dx + uz * uz)
	if dist < 0.001:
		return true
	return dist <= _lake_radius_at(atan2(uz, dx)) + LAKE_MARGIN

# Обход озера: вернуть РАЗРЕШЁННЫЙ шаг из точки from. Если прямой шаг ведёт
# в воду — юнит идёт ВДОЛЬ берега по касательной в ту сторону, которая ближе
# к его цели. Покомпонентного скольжения по осям недостаточно: при движении
# строго вдоль X (step.z == 0) обе покомпонентные попытки отбраковывались
# и юнит намертво упирался в берег вместо обхода.
func slide_around_water(from: Vector3, step: Vector3) -> Vector3:
	if _CMap.on:
		return _CWorld.slide(from, step)
	# ЮНИТ УЖЕ СТОИТ В ВОДЕ — ВЫВОДИМ ЕГО НА БЕРЕГ.
	# Ходьбой в озеро не попасть: каждый шаг проверяется. Но юнита можно
	# ПОСТАВИТЬ туда напрямую — выходом отряда из гарнизона (Castle.release_unit
	# раскладывает бойцов по строю от ворот), спавном из ворот у самой кромки,
	# отладочной телепортацией. Обычный обход по касательной в этом случае
	# бесполезен: вокруг тоже вода, все шесть проб отбраковываются, функция
	# возвращала Vector3.ZERO — и боец оставался в озере НАВСЕГДА, не реагируя
	# ни на один приказ. Поэтому первым делом идём кратчайшим путём на сушу.
	if is_water(from.x, from.z):
		var shore := nearest_land(from.x, from.z)
		var out_dir := Vector3(shore.x - from.x, 0.0, shore.y - from.z)
		if out_dir.length() > 1e-4:
			return out_dir.normalized() * step.length()
		return step
	var to := from + step
	if not is_water(to.x, to.z):
		return step
	# ── БЕРЕГ РЕКИ ВЕДЁТ К БРОДУ ─────────────────────────────────────────────
	# Поиска пути нет; русло прямое (вдоль Z), значит касательная к берегу —
	# ось Z, и выбирать нужно ту сторону, где брод. Так отряд, посланный на
	# другой берег, сам доходит вдоль воды до брода и переходит. Подмес
	# «прочь от воды» — чтобы не тереться о кромку в изгибе меандра
	# ── «ЭТО РЕКА?» СПРАШИВАЕТСЯ ТЕМ ЖЕ ПРАВИЛОМ, ЧТО И САМА ВОДА ─────────
	# Стояло near_river(to, LAKE_MARGIN + 0.5), то есть полоса 10.1 м от оси —
	# прежняя мера русла. Со спринта 15 вода кончается там, где грунт выходит
	# из-под зеркала (12.1 м), и шаг в промежуток между этими числами до
	# здешней ветки НЕ ДОХОДИЛ: он проваливался в ветку ОЗЕРА и уезжал по
	# радиусу от LAKE_CENTER, то есть куда угодно, только не к броду
	# (поймал qa_map B7). Сюда попадает шаг, уже признанный водой выше, и
	# единственное, что осталось спросить, — река ли это
	if river_live() and river_in_field(to.z):
		var len_r: float = step.length()
		var toward: float = 1.0 if FORD_Z >= from.z else -1.0
		var away_x: float = 1.0 if from.x >= river_x(from.z) else -1.0
		var tries: Array = [Vector3(0.0, 0.0, toward), Vector3(away_x * 0.4, 0.0, toward),
			Vector3(away_x, 0.0, toward * 0.3), Vector3(away_x, 0.0, 0.0)]
		for t in tries:
			var dir_r: Vector3 = (t as Vector3).normalized()
			var cand_r: Vector3 = from + dir_r * len_r
			if not is_water(cand_r.x, cand_r.z):
				return dir_r * len_r
		return Vector3.ZERO
	# Наружу от центра озера (для вытянутого контура радиали достаточно)
	var outward := Vector3(from.x - LAKE_CENTER.x, 0.0, from.z - LAKE_CENTER.z)
	if outward.length_squared() < 1e-6:
		return Vector3.ZERO
	outward = outward.normalized()
	var tangent := Vector3(-outward.z, 0.0, outward.x)
	if tangent.dot(step) < 0.0:
		tangent = -tangent
	var len := step.length()
	# Пробуем чистую касательную, затем с подмешанным «отходом от воды».
	# Тип элемента задан явно: `for b in [...]` даёт Variant и ломает вывод типов
	var blends: Array[float] = [0.0, 0.35, 0.7]
	for blend in blends:
		var dir: Vector3  = (tangent + outward * blend).normalized()
		var cand: Vector3 = from + dir * len
		if not is_water(cand.x, cand.z):
			return dir * len
	# ОБРАТНАЯ КАСАТЕЛЬНАЯ. Первый набор ведёт в ту сторону берега, которая
	# ближе к цели, но в вогнутом кармане контура (озеро не круглое —
	# см. _lake_radius_at) все три попытки упираются в воду, и юнит вставал
	# намертво прямо у кромки: приказ есть, шаг нулевой, отряд «висит».
	# Пробуем обойти карман в другую сторону и, в самом крайнем случае, просто
	# отойти от воды — движение продолжается всегда.
	for blend in blends:
		var dir: Vector3  = (-tangent + outward * blend).normalized()
		var cand: Vector3 = from + dir * len
		if not is_water(cand.x, cand.z):
			return dir * len
	var back: Vector3 = from + outward * len
	if not is_water(back.x, back.z):
		return outward * len
	return Vector3.ZERO

# Ближайшая СУША к точке (x, z). Нужна, когда приказ пришёл в воду: цель
# переносится на берег, иначе юнит бесконечно упирается в кромку и не может
# «дойти» — дистанция до точки в озере никогда не станет меньше порога прибытия.
# Ищем по радиали от центра озера: контур задан радиусом от угла, поэтому
# достаточно вынести точку наружу вдоль того же луча.
const SHORE_STEP := 0.5      # шаг поиска берега, м
const SHORE_TRIES := 60      # максимум шагов (30 м — заведомо больше озера)

func nearest_land(x: float, z: float) -> Vector2:
	if _CMap.on:
		var qd: Vector2 = _CMap.nearest_dry(x, z)
		return qd if qd.is_finite() else Vector2(x, z)
	if not is_water(x, z):
		return Vector2(x, z)
	# ── РЕКА: ближний берег поперёк русла, ±X ───────────────────────────────
	if river_live() and near_river(x, z, LAKE_MARGIN + 0.5):
		var side: float = 1.0 if x >= river_x(z) else -1.0
		for i in range(1, SHORE_TRIES + 1):
			var px: float = x + side * float(i) * SHORE_STEP
			if not is_water(px, z):
				return Vector2(px + side * SHORE_STEP, z)
		return Vector2(x, z)
	var out := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.z)
	if out.length_squared() < 1e-6:
		out = Vector2(1.0, 0.0)      # ровно в центре — уходим куда угодно
	out = out.normalized()
	for i in range(1, SHORE_TRIES + 1):
		var p := Vector2(x, z) + out * (float(i) * SHORE_STEP)
		if not is_water(p.x, p.y):
			# Ещё полшага наружу: точно за кромкой, а не впритык к ней
			return p + out * SHORE_STEP
	return Vector2(x, z)

## ═════════════════════════════════════════════════════════════════════════════
## РЕКА: ВОДА, ПЕНА У БЕРЕГОВ, КАМНИ В БРОДЕ (заказ владельца, 09.09.2026)
## ═════════════════════════════════════════════════════════════════════════════
## Вода — те же клетки сетки, что у земли (просаженное дно), с Water.png
## повтором; в броде вода тоже рисуется (это мелководье), но по нему ходят.
## Пена — слитная лента вдоль уреза (river_foam.gdshader), стена берега —
## лента камня (bank_wall.gdshader), см. _spawn_bank_walls;
## камни в броде — анимированные листы Rocks_0N (8 кадров), стоят в воде и
## показывают, где переходить
func _spawn_river() -> void:
	if not river_live():
		return
	var water_tex: Texture2D = load(TILE_WATER_PATH) as Texture2D \
		if ResourceLoader.exists(TILE_WATER_PATH) else null
	var nx: int = int(ceil(MAP_HALF_X * 2.0 / RELIEF_STEP))
	var nz: int = int(ceil(MAP_HALF_Z * 2.0 / RELIEF_STEP))
	var dx: float = MAP_HALF_X * 2.0 / float(nx)
	var dz: float = MAP_HALF_Z * 2.0 / float(nz)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_ford := SurfaceTool.new()
	st_ford.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ford_quads := 0
	var quads := 0
	for iz in range(nz):
		for ix in range(nx):
			var x0: float = -MAP_HALF_X + float(ix) * dx
			var x1: float = x0 + dx
			var z0: float = -MAP_HALF_Z + float(iz) * dz
			var z1: float = z0 + dz
			var cx: float = (x0 + x1) * 0.5
			var cz: float = (z0 + z1) * 0.5
			# Клетка русла: и глубокая вода, и брод (там дно тоже под водой)
			# ЗЕРКАЛО ВОДЫ НАКРЫВАЕТ И ОТКОС: где грунт выше зеркала, он его
			# и перекроет (оба непрозрачные, решает буфер глубины); где ниже —
			# видна вода. Оттенок — по глубине: у берега и в броду светлее
			# Полоса шире откоса на WATER_MESH_PAD: клетка с центром за откосом
			# ещё задевает урез краем (ТЗ 13.11.2026). Лишнее над сушей прячет
			# буфер глубины (глубокая вода) или альфа кромки (брод)
			if not near_river(cx, cz, RIVER_BANK + WATER_MESH_PAD):
				continue
			var a := Vector3(x0, water_surface_y(x0, z0), z0)
			var b := Vector3(x1, water_surface_y(x1, z0), z0)
			var c := Vector3(x1, water_surface_y(x1, z1), z1)
			var d := Vector3(x0, water_surface_y(x0, z1), z1)
			# Мелководье брода — своим мешем и своим цветом (см. _ford_water_mat).
			# За концы брода мель заходит на FORD_BLEND_M над глубокой водой и
			# тает в шейдере волнистой линией: граница клеток in_ford давала
			# прямой шов по линейке (второй заход 13.11.2026). Высота мели —
			# по формуле брода и там: над глубоким зеркалом, под ней не тонет
			var ford_cell: bool = in_ford(cz)
			if ford_cell or absf(cz - FORD_Z) < FORD_HALF + FORD_BLEND_M:
				ford_quads += 1
				for vf in [a, b, c, a, c, d]:
					var pf: Vector3 = vf
					st_ford.set_normal(Vector3.UP)
					st_ford.set_uv(Vector2(pf.x / WATER_TILE_M, pf.z / WATER_TILE_M))
					st_ford.add_vertex(Vector3(pf.x, _ford_overlay_y(pf.x, pf.z), pf.z))
				if ford_cell:
					continue
			for v in [a, b, c, a, c, d]:
				var p: Vector3 = v
				var full: float = FORD_DEPTH if in_ford(p.z) else RIVER_DEPTH
				var deep: float = clampf(river_depth(p.x, p.z) / maxf(full, 0.01), 0.0, 1.0)
				var shade: Color = Color(0.84, 0.94, 1.0).lerp(Color(0.66, 0.82, 0.96), deep)
				if in_ford(p.z):
					shade = Color(0.90, 0.97, 1.0)
				st.set_color(shade)
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(p.x / WATER_TILE_M, p.z / WATER_TILE_M))
				st.add_vertex(p)
			quads += 1
	if quads > 0:
		var river := MeshInstance3D.new()
		river.name = "River"
		river.mesh = st.commit()
		river.material_override = _river_water_mat(water_tex)
		_world.add_child(river)
	if ford_quads > 0:
		var ford := MeshInstance3D.new()
		ford.name = "FordShallows"
		ford.mesh = st_ford.commit()
		ford.material_override = _ford_water_mat(water_tex)
		_world.add_child(ford)
	_spawn_river_foam()
	_spawn_bank_walls()
	_spawn_bank_boulders()
	_spawn_water_rocks()
	_spawn_ford_rocks()

## ── МЕЛКОВОДЬЕ БРОДА (ТЗ 24.09.2026, п. 10) ───────────────────────────────
## Вода брода рисовалась той же текстурой, что и глубокая, чуть светлее
## вершинным цветом — множитель не умеет СВЕТЛИТЬ, и брод на глаз не читался
## мелью. Здесь та же текстура подмешана к светлому бирюзово-зелёному
## (SHALLOW_COLOR, доля SHALLOW_MIX): рисунок волн сохраняется, тон — мель
## ТЗ 29.09.2026 (блок 8): «цвет воды на броде слишком глубокий» — тон
## светлее и теплее (песок сквозь воду), текстура волн только рисунком
const SHALLOW_COLOR := Color(0.62, 0.90, 0.82)
const SHALLOW_MIX := 0.62
const SHALLOW_SAND := Color(0.92, 0.88, 0.68)
## ТЗ 13.11.2026: мель ПОЛУПРОЗРАЧНА (песок дна сквозь воду), кромка у берега
## и течение — в shaders/ford_water.gdshader, по мировой точке, без клеток
const WATER_MESH_PAD := 1.5       # запас полосы меша воды за откосом, м
const FORD_EDGE_IN := 1.6         # кромка мели брода внутрь от края откоса, м
func _ford_water_mat(tex: Texture2D) -> Material:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/ford_water.gdshader") as Shader
	m.render_priority = -1
	m.set_shader_parameter("shallow", SHALLOW_COLOR)
	m.set_shader_parameter("sand", SHALLOW_SAND)
	m.set_shader_parameter("mix_k", SHALLOW_MIX)
	m.set_shader_parameter("has_tex", 1.0 if tex != null else 0.0)
	if tex != null:
		m.set_shader_parameter("water_tex", tex)
	_water_common_params(m)
	m.set_shader_parameter("edge", RIVER_HALF_W + RIVER_BANK - FORD_EDGE_IN)
	m.set_shader_parameter("deep_edge", shore_waterline() + 0.5)
	return m

## ── ГЛУБОКАЯ ВОДА (ТЗ 13.11.2026): течение, светлый урез, подход к броду ──
## shaders/river_water.gdshader; оттенок глубины — вершинный цвет, как был
func _river_water_mat(tex: Texture2D) -> Material:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/river_water.gdshader") as Shader
	m.set_shader_parameter("has_tex", 1.0 if tex != null else 0.0)
	if tex != null:
		m.set_shader_parameter("water_tex", tex)
	_water_common_params(m)
	# Урез — где откос выходит из-под зеркала (как у пены и стены)
	m.set_shader_parameter("waterline", shore_waterline())
	m.set_shader_parameter("shallow", SHALLOW_COLOR)
	return m

## Общее обоим материалам воды: ось русла, полоса брода, ручка течения
func _water_common_params(m: ShaderMaterial) -> void:
	river_shader_params(m)
	m.set_shader_parameter("ford_z", FORD_Z)
	m.set_shader_parameter("ford_half", FORD_HALF)
	m.set_shader_parameter("flow_on", 1.0 if _Opt.river_flow_fx else 0.0)
	m.set_shader_parameter("ripple", float(clampi(_Opt.water_ripple, 0, 2)))

## ── ПЕНА И КАМЕННАЯ СТЕНА У УРЕЗА (ТЗ 13.11.2026, второй заход по реке) ───
## Пена была лоскутами первого кадра Water Foam плашмя через 6 м. Середина того
## кадра — сплошной светлый квадрат (кадр 192 px — кольцо пены вокруг тайла
## 64 px: ассет рассчитан лечь ПОД тайл острова), и владелец видел «туман
## квадратиками». Теперь пена — слитная лента вдоль уреза, рисунок и анимацию
## считает shaders/river_foam.gdshader по мировой точке (полоса «дышит»,
## кольца отходят от берега). Лента лежит на зеркале, а над сушей — на рельефе,
## и заходит на кромку земли. Один меш, как и прежде (qa_map E5)
const FORD_BLEND_M := 7.0          # заход мели брода над глубокой водой, м
const SHORE_RIBBON_STEP := 0.625   # шаг ленты пены/стены вдоль русла, м
const BANK_WALL_H := 1.45          # средняя высота обрыва до кромки травы, м (гуляет ×0.65…1.35)
const BANK_WALL_LIFT := 0.012      # над травой, но ПОД песком брода (SAND_LIFT 0.02); точка ленты на изломе откоса

## Урез глубокой воды: |x − ось| там, где откос выходит из-под зеркала
func shore_waterline() -> float:
	return RIVER_HALF_W + RIVER_BANK * (1.0 - WATER_DROP)

## Высота мели брода — по формуле брода и за его концами (см. _spawn_river)
func _ford_overlay_y(x: float, z: float) -> float:
	return get_terrain_height(x, z) + river_depth(x, z) - FORD_DEPTH * WATER_DROP + 0.03

## Лента вдоль уреза вне брода: поперечные отступы qs от уреза (+ к суше),
## высота — max(зеркало, рельеф) + lift. Одна поверхность на оба берега
func _shore_ribbon(qs: Array, lift: float, on_water: bool, z_pad: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wl: float = shore_waterline()
	var nzs: int = int(ceil(MAP_HALF_Z * 2.0 / SHORE_RIBBON_STEP))
	# UV2 — координаты САМОГО БЕРЕГА (ТЗ 13.11.2026, вечер): x — длина дуги
	# вдоль оси русла, y — отступ от уреза ПО ПЕРПЕНДИКУЛЯРУ. Русло теперь
	# идёт дугой, и узор по мировым X/Z тянулся бы вдоль диагонали
	var arc := PackedFloat32Array()
	arc.resize(nzs + 1)
	arc[0] = 0.0
	for iz in range(nzs):
		var zm: float = -MAP_HALF_Z + (float(iz) + 0.5) * SHORE_RIBBON_STEP
		var dxz: float = river_dx(zm)
		arc[iz + 1] = arc[iz] + SHORE_RIBBON_STEP * sqrt(1.0 + dxz * dxz)
	var quads := 0
	for side_s in [-1.0, 1.0]:
		for iz in range(nzs):
			var za: float = -MAP_HALF_Z + float(iz) * SHORE_RIBBON_STEP
			var zb: float = minf(za + SHORE_RIBBON_STEP, MAP_HALF_Z)
			# У брода ни пены-ленты, ни стены (z_pad — до куда ещё нужна лента)
			if absf((za + zb) * 0.5 - FORD_Z) < FORD_HALF + z_pad:
				continue
			for j in range(qs.size() - 1):
				var pts: Array = []
				var uv2s: Array = []
				for k2 in range(2):
					var zz: float = za if k2 == 0 else zb
					var dz2: float = river_dx(zz)
					var cperp: float = 1.0 / sqrt(1.0 + dz2 * dz2)
					for qq in [float(qs[j]), float(qs[j + 1])]:
						var x: float = river_x(zz) + float(side_s) * (wl + qq)
						var y: float = get_terrain_height(x, zz)
						if on_water:
							y = maxf(y, water_surface_y(x, zz))
						pts.append(Vector3(x, y + lift, zz))
						uv2s.append(Vector2(arc[iz + k2], qq * cperp))
				# pts: [za q0, za q1, zb q0, zb q1]
				for idx in [0, 1, 3, 0, 3, 2]:
					var p: Vector3 = pts[idx]
					st.set_normal(terrain_normal(p.x, p.z) if not on_water else Vector3.UP)
					st.set_uv(Vector2(p.x, p.z))
					st.set_uv2(uv2s[idx])
					st.add_vertex(p)
				quads += 1
	if quads == 0:
		return null
	return st.commit()

func _spawn_river_foam() -> void:
	var mesh: ArrayMesh = _shore_ribbon([-2.6, -1.6, -0.8, -0.3, 0.0, 0.2, 0.45], 0.03, true, 0.0)
	if mesh == null:
		return
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/river_foam.gdshader") as Shader
	m.set_shader_parameter("waterline", shore_waterline())
	_water_common_params(m)
	var foam := MeshInstance3D.new()
	foam.name = "RiverFoam"
	foam.mesh = mesh
	foam.material_override = m
	foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(foam)

## Каменная стена у берегов глубокой воды (тайл Tilemap_color2 (6,5) — камень
## с пенной каймой, кромка травы с «кучеряшками» — в шейдере) — по просьбе
## владельца, в стиле уступов Tilemap_Elevation. Прежняя «стена обрыва» была
## тайлом клетки рельефа и лезла над урезом лесенкой; эта — лента по урезу,
## рисунок по мировой точке (shaders/bank_wall.gdshader). У брода её нет:
## он пологий песок. Только картинка — рельеф, is_water и навигация те же
func _spawn_bank_walls() -> void:
	var cp: String = TILE_COLOR_PATH % COLOR_BANK
	if not ResourceLoader.exists(cp):
		return
	var atlas := load(cp) as Texture2D
	if atlas == null:
		return
	var mesh: ArrayMesh = _shore_ribbon([-0.6, -0.2, 0.0, 0.35, RIVER_HALF_W + RIVER_BANK - shore_waterline(),
		1.0, 1.3, 1.6, 1.85, 2.1, 2.4, 2.7, 3.0, 3.3],
		BANK_WALL_LIFT, false, 0.5)
	if mesh == null:
		return
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/bank_wall.gdshader") as Shader
	m.set_shader_parameter("atlas", atlas)
	m.set_shader_parameter("grid", Vector2(COLOR_COLS, COLOR_ROWS))
	m.set_shader_parameter("tile_m", RELIEF_STEP / float(GRASS_SUBDIV))
	# Трава кромки — тот же тайл и та же сетка подквадов, что у рельефа
	# (_build_flat_terrain): шва с травой нет
	var gnx: int = int(ceil(MAP_HALF_X * 2.0 / RELIEF_STEP))
	var gnz: int = int(ceil(MAP_HALF_Z * 2.0 / RELIEF_STEP))
	m.set_shader_parameter("grass_tile", Vector2(TILE_COLOR_LOW))
	m.set_shader_parameter("grass_origin", Vector2(-MAP_HALF_X, -MAP_HALF_Z))
	m.set_shader_parameter("grass_cell", Vector2(MAP_HALF_X * 2.0 / float(gnx * GRASS_SUBDIV),
		MAP_HALF_Z * 2.0 / float(gnz * GRASS_SUBDIV)))
	m.set_shader_parameter("wall_h", BANK_WALL_H)
	m.set_shader_parameter("waterline", shore_waterline())
	river_shader_params(m)
	m.set_shader_parameter("ford_z", FORD_Z)
	m.set_shader_parameter("ford_half", FORD_HALF)
	m.set_shader_parameter("grass_tint", GRASS_TINT)
	# Скалистый берег (ТЗ 13.11.2026, вечер): кромка — тайл (6,3), скалы —
	# процедурные, палитра своя у каждого берега (правый — зона орды)
	m.set_shader_parameter("edge_tile", Vector2(TILE_COLOR_EDGE))
	m.set_shader_parameter("biome_on", 1.0 if ORC_BIOME else 0.0)
	m.set_shader_parameter("orc_dark", ORC_DARK)
	m.set_shader_parameter("orc_mid", ORC_MID)
	m.set_shader_parameter("orc_light", ORC_LIGHT)
	m.set_shader_parameter("orc_grass", 1.0 if _Opt.orc_dark_grass else 0.0)
	m.set_shader_parameter("orc_grass_k", ORC_GRASS_K)
	var grey: bool = _Opt.bank_rock_grey
	m.set_shader_parameter("rock_w_dark", ROCK_GREY_DARK if grey else ROCK_W_DARK)
	m.set_shader_parameter("rock_w_mid", ROCK_GREY_MID if grey else ROCK_W_MID)
	m.set_shader_parameter("rock_w_light", ROCK_GREY_LIGHT if grey else ROCK_W_LIGHT)
	m.set_shader_parameter("rock_e_dark", ROCK_GREY_DARK if grey else ROCK_E_DARK)
	m.set_shader_parameter("rock_e_mid", ROCK_GREY_MID if grey else ROCK_E_MID)
	m.set_shader_parameter("rock_e_light", ROCK_GREY_LIGHT if grey else ROCK_E_LIGHT)
	if grey:
		m.set_shader_parameter("outline", Color(0.11, 0.11, 0.115))
	var wall := MeshInstance3D.new()
	wall.name = "BankWall"
	wall.mesh = mesh
	wall.material_override = m
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(wall)

## ── ВАЛУНЫ У ПОДНОЖИЯ ОБРЫВА (ТЗ 13.11.2026, вечер: «объёмы и неровности») ──
## Глыбы Rocks_02-04 (анимированная пена вокруг) в воде у уреза глубокой воды,
## шагом 7-13 м вдоль каждого берега, у брода нет. Раскладка — хэшем от номера,
## НЕ randf(): общий поток сеет всю карту, лишний жребий сдвинул бы лес и руду.
## Только картинка: в воде и так не ходят.
## ТЗ 13.11.2026, ночь: на левом берегу размеры ВПЕРЕМЕШКУ и россыпью — кучки
## по 1-3 глыбы разного размера с неровным шагом и разным отступом от уреза
## (прежде — ровная цепочка по одной глыбе на 7-13 м). На правом камень
## строго серый (desaturate шейдера) и почти незаметен: мелкие, редкие,
## притоплены в воду.
## ЧИСЛО make_material НЕ МЕНЯТЬ: оно тянет randf() общего потока (фаза), а
## поток сеет лес — потому материалы создаются на все пары «лист × берег»
const BANK_BOULDER_STEP := 7.0
const BANK_BOULDER_EAST_GREY := Color(0.80, 0.80, 0.80)
func _hash01(i: int, salt: float) -> float:
	var v: float = sin(float(i) * 12.9898 + salt * 78.233) * 43758.5453
	return v - floor(v)

func _spawn_bank_boulders() -> void:
	var sheets: Array = []
	for p in [TILE_ROCKS_DIR + "Rocks_02.png", TILE_ROCKS_DIR + "Rocks_03.png",
			TILE_ROCKS_DIR + "Rocks_04.png"]:
		if ResourceLoader.exists(p):
			var tex := load(p) as Texture2D
			if tex != null:
				sheets.append([tex, maxf(_BBUtil.frame_aspect(tex), 0.1)])
	if sheets.is_empty():
		return
	var lists: Dictionary = {}       # "лист:берег" → Array[Transform3D]
	for side_i in [-1, 1]:
		for k0 in range(sheets.size()):
			lists["%d:%d" % [k0, side_i]] = []
	var wl: float = shore_waterline()
	var i := 0
	for side_s in [-1.0, 1.0]:
		var east_side: bool = side_s > 0.0 and ORC_BIOME
		var z: float = -MAP_HALF_Z + 4.0 + _hash01(i, float(side_s)) * BANK_BOULDER_STEP
		while z < MAP_HALF_Z - 4.0:
			i += 1
			var zc: float = z
			# Неровный шаг: от 3.5 до 15 м
			z += BANK_BOULDER_STEP * (0.5 + 1.6 * _hash01(i, 3.1))
			if absf(zc - FORD_Z) < FORD_HALF + 7.0:
				continue
			# Справа — редко (камень почти не виден)
			if east_side and _hash01(i, 11.3) < 0.6:
				continue
			# Кучка: 1-3 глыбы, размеры независимы
			var n_c: int = 1 + int(_hash01(i, 13.7) * 2.99)
			if east_side:
				n_c = 1
			for c in range(n_c):
				var ic: int = i * 7 + c
				var r: float = _hash01(ic, 5.7)
				var k: int = 0 if r < 0.4 else (1 if r < 0.75 else 2)
				if east_side:
					k = 0 if r < 0.7 else 1
				k = mini(k, sheets.size() - 1)
				var rec: Array = sheets[k]
				var w: float = [0.9, 1.5, 2.1][k] * (0.7 + 0.6 * _hash01(ic, 7.3))
				if east_side:
					w *= 0.7
				var h: float = w / float(rec[1])
				var zj: float = zc + (_hash01(ic, 17.1) - 0.5) * 3.2
				if absf(zj - FORD_Z) < FORD_HALF + 6.0:
					continue
				# Отступ от уреза — от самой кромки до 2.8 м в воду
				var off: float = 0.2 + 2.6 * pow(_hash01(ic, 9.9), 1.4)
				var x: float = river_x(zj) + float(side_s) * (wl - off)
				var y: float = water_surface_y(x, zj) + h * (0.04 if east_side else 0.1 + 0.18 * _hash01(ic, 19.3))
				if not _Opt.river_bank_boulders:
					continue
				(lists["%d:%d" % [k, int(side_s)]] as Array).append(
					Transform3D(Basis.IDENTITY.scaled(Vector3(w, w, w)), Vector3(x, y, zj)))
	var root := Node3D.new()
	root.name = "BankBoulders"
	_world.add_child(root)
	for key in lists.keys():
		var parts: PackedStringArray = String(key).split(":")
		var rec: Array = sheets[int(parts[0])]
		var east: bool = int(parts[1]) > 0 and ORC_BIOME
		var list: Array = lists[key]
		var mat: ShaderMaterial = _BBUtil.make_material(rec[0] as Texture2D,
			BANK_BOULDER_EAST_GREY if east else Color.WHITE, 0.5, 6.0)
		if east:
			mat.set_shader_parameter("desaturate", 1.0)
		if list.is_empty():
			continue
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.0 / float(rec[1]))
		q.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = q
		mm.instance_count = list.size()
		for j in range(list.size()):
			mm.set_instance_transform(j, list[j] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Boulders_" + String(key).replace(":", "_")
		mmi.multimesh = mm
		mmi.extra_cull_margin = 300.0
		root.add_child(mmi)

## ── КАМНИ В ВОДЕ ВДОЛЬ БЕРЕГОВ (ТЗ 13.11.2026, второе письмо, п. 5) ────────
## Вместо каменистых «лент» у уреза — живые камни: Water Rocks_01-04 (шит из
## 16 кадров — вода омывает камень). Два слоя: ПОЛУПОДВОДНЫЕ у самой кромки
## (кучками 1-3, макушка над зеркалом, низ под водой) и ПОДВОДНЫЕ дальше в
## русле (притоплены глубже, тон воды). Правый берег — строго серые (desaturate).
## Раскладка — хэшем от номера и зерна мира, НЕ randf(): общий поток сеет лес,
## поэтому и материалы строятся здесь без make_material (там randf фазы).
## Только картинка: в воде и так не ходят. Ручка river_water_rocks
const WATER_ROCK_STEP := 5.5
const WATER_ROCK_DEEP_TINT := Color(0.55, 0.78, 0.86)
func _rock_mat(tex: Texture2D, tint: Color, phase: float, grey: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _BBUtil._SHADER
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("modulate", tint)
	m.set_shader_parameter("alpha_scissor", 0.5)
	m.render_priority = 0
	m.set_shader_parameter("v_stretch", _BBUtil.V_STRETCH)
	var fc: int = _BBUtil.frame_count(tex)
	m.set_shader_parameter("frame_count", float(fc))
	m.set_shader_parameter("frame_fps", 6.0 if fc > 1 else 0.0)
	m.set_shader_parameter("frame_phase", phase * float(maxi(fc, 1)))
	if grey:
		m.set_shader_parameter("desaturate", 1.0)
	return m

var water_rocks_placed: int = 0   # стендам: сколько камней легло в воду

func _spawn_water_rocks() -> void:
	if not _Opt.river_water_rocks:
		return
	var sheets: Array = []
	for p in ["res://assets/environment/terrain/Water Rocks_01.png",
			"res://assets/environment/terrain/Water Rocks_02.png",
			"res://assets/environment/terrain/Water Rocks_03.png",
			"res://assets/environment/terrain/Water Rocks_04.png"]:
		if ResourceLoader.exists(p):
			var tex := load(p) as Texture2D
			if tex != null:
				sheets.append([tex, maxf(_BBUtil.frame_aspect(tex), 0.1)])
	if sheets.is_empty():
		return
	var salt0: float = float(world_seed % 9973) * 0.137
	# ключ "лист:берег:слой" → Array[Transform3D]; слой 0 — у кромки, 1 — подводный
	var lists: Dictionary = {}
	var wl: float = shore_waterline()
	var i := 0
	for side_s in [-1.0, 1.0]:
		var east_side: bool = side_s > 0.0 and ORC_BIOME
		var z: float = -MAP_HALF_Z + 3.0 + _hash01(i, salt0 + side_s) * WATER_ROCK_STEP
		while z < MAP_HALF_Z - 3.0:
			i += 1
			var zc: float = z
			z += WATER_ROCK_STEP * (0.45 + 1.4 * _hash01(i, salt0 + 2.3))
			if absf(zc - FORD_Z) < FORD_HALF + 5.0:
				continue
			var n_c: int = 1 + int(_hash01(i, salt0 + 4.1) * 2.99)
			for c in range(n_c):
				var ic: int = i * 5 + c
				var k: int = mini(int(_hash01(ic, salt0 + 6.7) * float(sheets.size())), sheets.size() - 1)
				var rec: Array = sheets[k]
				var deep: bool = _hash01(ic, salt0 + 8.9) < 0.35
				var w: float = (1.7 + 1.4 * _hash01(ic, salt0 + 10.3)) * (0.85 if east_side else 1.0)
				if deep:
					w *= 1.15
				var h: float = w / float(rec[1])
				var zj: float = zc + (_hash01(ic, salt0 + 12.7) - 0.5) * 2.6
				if absf(zj - FORD_Z) < FORD_HALF + 4.0:
					continue
				# Полуподводные — 0.1-1.6 м от уреза, подводные — 1.8-4.5 м в русло
				var off: float
				if deep:
					off = 1.8 + 2.7 * _hash01(ic, salt0 + 14.9)
				else:
					off = 0.1 + 1.5 * pow(_hash01(ic, salt0 + 16.1), 1.3)
				off = minf(off, wl - 0.5)
				var x: float = river_x(zj) + float(side_s) * (wl - off)
				# Центр квада: подводный утоплен почти целиком, полуподводный — наполовину
				var y: float = water_surface_y(x, zj) + h * (-0.1 if deep else 0.2)
				var key: String = "%d:%d:%d" % [k, int(side_s), 1 if deep else 0]
				if not lists.has(key):
					lists[key] = []
				(lists[key] as Array).append(
					Transform3D(Basis.IDENTITY.scaled(Vector3(w, w, w)), Vector3(x, y, zj)))
	var root := Node3D.new()
	root.name = "WaterRocks"
	_world.add_child(root)
	var keys: Array = lists.keys()
	keys.sort()
	for key in keys:
		var parts: PackedStringArray = String(key).split(":")
		var rec: Array = sheets[int(parts[0])]
		var east: bool = int(parts[1]) > 0 and ORC_BIOME
		var deep2: bool = int(parts[2]) == 1
		var list: Array = lists[key]
		var tint: Color = WATER_ROCK_DEEP_TINT if deep2 else Color.WHITE
		if east:
			tint = tint * Color(0.82, 0.82, 0.82)
		var mat := _rock_mat(rec[0] as Texture2D, tint,
			_hash01(int(parts[0]) * 3 + int(parts[2]), salt0 + float(parts[1])), east)
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.0 / float(rec[1]))
		q.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = q
		mm.instance_count = list.size()
		for j in range(list.size()):
			mm.set_instance_transform(j, list[j] as Transform3D)
		water_rocks_placed += list.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "WaterRocks_" + String(key).replace(":", "_")
		mmi.multimesh = mm
		mmi.extra_cull_margin = 300.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)

## Камни в воде брода — по ним видно, где переходить (анимированные Rocks_0N)
func _spawn_ford_rocks() -> void:
	# ── ТОЛЬКО МЕЛКАЯ ГАЛЬКА (ТЗ 24.09.2026, п. 10) ─────────────────────
	# Rocks_03/04 — крупные валуны (непрозрачная часть 65-80 % кадра): сняты.
	# Остались три мелких вида — Rocks_01/02 и «камень в воде» Water Rocks_01
	var paths: Array = []
	for p in [TILE_ROCKS_DIR + "Rocks_01.png", TILE_ROCKS_DIR + "Rocks_02.png",
			"res://assets/environment/terrain/Water Rocks_01.png"]:
		if ResourceLoader.exists(p):
			paths.append(p)
	if paths.is_empty():
		return
	var root := Node3D.new()
	root.name = "FordRocks"
	_world.add_child(root)
	# ── MultiMesh НА ЛИСТ, А НЕ УЗЕЛ НА КАМЕНЬ (09.09.2026) ────────────────
	# Двадцать шесть камней были двадцатью шестью вызовами отрисовки. Шейдер
	# билборда читает начало координат из MODEL_MATRIX, а у экземпляра
	# MultiMesh она своя — значит, камни одного листа рисуются одним вызовом,
	# размер уезжает в масштаб экземпляра (квад единичной ширины). Фаза
	# анимации общая на лист — у четырёх листов она разная
	var per_tex: Dictionary = {}     # путь → [Texture2D, aspect]
	var xforms: Dictionary = {}      # путь → Array[Transform3D]
	for i in range(FORD_ROCKS):
		var tp: String = String(paths[i % paths.size()])
		if not per_tex.has(tp):
			var tex := load(tp) as Texture2D
			if tex == null:
				continue
			per_tex[tp] = [tex, maxf(_BBUtil.frame_aspect(tex), 0.1)]
			xforms[tp] = []
		var aspect: float = float((per_tex[tp] as Array)[1])
		# Детерминированная россыпь по полосе брода
		var fz: float = FORD_Z + (float(i) / float(FORD_ROCKS) - 0.5) * 2.0 * (FORD_HALF - 2.0)
		var fx: float = river_x(fz) + sin(float(i) * 2.399) * (RIVER_HALF_W - 1.5)
		var w: float = 0.7 + 0.35 * absf(sin(float(i) * 1.7))
		var h: float = w / aspect
		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3(w, w, w)),
			Vector3(fx, get_terrain_height(fx, fz) + h * 0.5 - 0.05, fz))
		(xforms[tp] as Array).append(xf)
	for tp in per_tex.keys():
		var rec: Array = per_tex[tp]
		var list: Array = xforms[tp]
		if list.is_empty():
			continue
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.0 / float(rec[1]))
		q.material = _BBUtil.make_material(rec[0] as Texture2D, Color.WHITE, 0.5, 6.0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = q
		mm.instance_count = list.size()
		for j in range(list.size()):
			mm.set_instance_transform(j, list[j] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Rocks_" + String(tp).get_file().get_basename()
		mmi.multimesh = mm
		mmi.extra_cull_margin = 64.0
		root.add_child(mmi)

func _spawn_water_body() -> void:
	# ОЗЕРО И УТКА ВРЕМЕННО ОТКЛЮЧЕНЫ (LAKE_ENABLED). Вместе с водой не
	# создаются ни кольцо камней у кромки, ни резиновая утка — центр карты
	# остаётся чистой сушей. Вернуть всё обратно = поставить флаг в true
	if not LAKE_ENABLED:
		return
	# ЕДИНСТВЕННОЕ озеро на карте. Раньше собиралось из 4 перекрывающихся
	# QuadMesh — прямоугольники давали угловатые «ступеньки» по берегу.
	# Теперь это цельный полигон-веер с органическим контуром.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 96
	for i in range(segments):
		var a0 := TAU * float(i)       / float(segments)
		var a1 := TAU * float(i + 1)   / float(segments)
		var p0 := _lake_point(a0)
		var p1 := _lake_point(a1)
		# Обход по часовой в плоскости XZ — нормаль вверх
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3.ZERO)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p1.x, p1.y) / (LAKE_RADIUS * 2.0) + Vector2(0.5, 0.5))
		st.add_vertex(Vector3(p1.x, 0.0, p1.y))
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p0.x, p0.y) / (LAKE_RADIUS * 2.0) + Vector2(0.5, 0.5))
		st.add_vertex(Vector3(p0.x, 0.0, p0.y))

	var water_tex: Texture2D = null
	var water_path := "res://assets/environment/terrain/Water Background color.png"
	if ResourceLoader.exists(water_path):
		water_tex = load(water_path) as Texture2D
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.24, 0.58, 0.86, 0.92)
	if water_tex:
		pmat.albedo_texture = water_tex
		pmat.uv1_scale      = Vector3(3.0, 3.0, 1.0)
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.cull_mode    = BaseMaterial3D.CULL_DISABLED
	st.set_material(pmat)

	var lake := MeshInstance3D.new()
	lake.name = "Lake"
	lake.mesh = st.commit()
	lake.position = Vector3(LAKE_CENTER.x, 0.005, LAKE_CENTER.z)
	_world.add_child(lake)

	# Камни стоят ВНУТРИ воды, по внутреннему кольцу у самой кромки
	# (LAKE_ROCK_RING = доля от радиуса берега), а не на суше снаружи.
	var rock_paths := [
		"res://assets/environment/terrain/Water Rocks_01.png",
		"res://assets/environment/terrain/Water Rocks_02.png",
		"res://assets/environment/terrain/Water Rocks_03.png",
		"res://assets/environment/terrain/Water Rocks_04.png",
	]
	var rock_count := 18
	for i in range(rock_count):
		var rp: String = rock_paths[i % rock_paths.size()]
		if not ResourceLoader.exists(rp):
			continue
		var rtex := load(rp) as Texture2D
		if rtex == null:
			continue
		var rmi := MeshInstance3D.new()
		var rq  := QuadMesh.new()
		# Water Rocks_*.png — шит из 16 кадров: размер по одному кадру
		var rw := randf_range(1.2, 1.8)
		rq.size = Vector2(rw, rw / _BBUtil.frame_aspect(rtex))
		# Кадры ПРОИГРЫВАЮТСЯ (fps > 0): это анимация омывания камня водой,
		# ради которой шит и нарисован. Фаза у каждого камня своя (см.
		# make_material), поэтому кольцо не «пульсирует» синхронно.
		rq.material = _BBUtil.make_material(rtex, Color.WHITE, 0.5, 7.0)
		rmi.mesh    = rq
		var ra := TAU * float(i) / float(rock_count) + randf_range(-0.06, 0.06)
		var rpt := _lake_point(ra) * randf_range(LAKE_ROCK_RING - 0.05, LAKE_ROCK_RING + 0.03)
		rmi.position = Vector3(
			LAKE_CENTER.x + rpt.x,
			rq.size.y * 0.5 - 0.05,
			LAKE_CENTER.z + rpt.y)
		_world.add_child(rmi)

	# Резиновая утка в центре озера с покачиванием
	var duck_path := "res://assets/environment/terrain/Rubber duck.png"
	if ResourceLoader.exists(duck_path):
		var duck_tex := load(duck_path) as Texture2D
		if duck_tex:
			var duck_mi := MeshInstance3D.new()
			var duck_q  := QuadMesh.new()
			# Rubber duck.png — шит: размер по ОДНОМУ кадру
			duck_q.size = Vector2(1.0, 1.0 / _BBUtil.frame_aspect(duck_tex))
			duck_q.material = _BBUtil.make_material(duck_tex, Color.WHITE, 0.5, 0.0)
			duck_mi.mesh    = duck_q
			duck_mi.position = Vector3(LAKE_CENTER.x + 1.0, 0.45, LAKE_CENTER.z)
			_world.add_child(duck_mi)
			_duck_node = duck_mi

## ── ЛЕНТЫ КУСТОВ ГРУЗЯТСЯ ОДИН РАЗ ─────────────────────────────────────────
## Их спрашивают теперь ДВА места: заросли по карте (_spawn_bushes) и обвязка
## рудных гряд (_scatter_cluster_bushes). Второй список тех же четырёх load()
## разъехался бы с первым при добавлении пятой картинки, а кэш заодно снимает
## повторное обращение к ResourceLoader
var _bush_tex_cache: Array = []

func _bush_textures() -> Array:
	if not _bush_tex_cache.is_empty():
		return _bush_tex_cache
	var bush_paths := [
		"res://assets/environment/terrain/Bushe1.png",
		"res://assets/environment/terrain/Bushe2.png",
		"res://assets/environment/terrain/Bushe3.png",
		"res://assets/environment/terrain/Bushe4.png",
	]
	for p in bush_paths:
		if ResourceLoader.exists(p):
			var t := load(p) as Texture2D
			if t:
				_bush_tex_cache.append(t)
	return _bush_tex_cache

## ═════════════════════════════════════════════════════════════════════════════
## КУСТЫ ПО КРАЮ РУДНОЙ ГРЯДЫ
## ═════════════════════════════════════════════════════════════════════════════
## Заказ владельца по скриншоту: и каменная гряда, и золотая жила обязаны
## выходить из земли не голым пятном на траве, а с двумя-тремя мелколистными
## кустиками по краю — тогда камень читается как часть ландшафта.
##
## ПОЧЕМУ ПО КРАЮ, А НЕ ВНУТРИ. Куски руды кликают мышью и рубят рабочие;
## куст, поставленный между ними, перекрывал бы силуэт куска и мешал целиться.
## Точки берутся на ОВАЛЕ габарита кучи (те же полуоси, что у подсветки), с
## небольшим разбросом наружу — то есть заведомо снаружи последнего куска.
##
## РАЗМЕР МЕНЬШЕ, ЧЕМ У ЗАРОСЛЕЙ. Обычный куст на карте — 2.2-3.6, здесь
## 1.2-2.0: это подбивка под камень, а не отдельная поросль, и крупный куст
## закрыл бы саму гряду.
##
## Куст — экземпляр общего MultiMesh (см. VegetationRenderer.plant), поэтому
## два-три куста на каждую кучу не стоят ни одного лишнего вызова отрисовки
const CLUSTER_BUSH_MIN := 2
const CLUSTER_BUSH_MAX := 3
## Наружу от габарита кучи, доля полуоси
const CLUSTER_BUSH_RIM := Vector2(0.95, 1.30)
const CLUSTER_BUSH_SCALE := Vector2(1.2, 2.0)

func _scatter_cluster_bushes(mid: Vector2, half: Vector2) -> void:
	var texs := _bush_textures()
	if texs.is_empty():
		return
	# Полуоси у совсем мелкой кучи вырождаются в ноль (один кусок): подпираем
	# радиусом самого куска, иначе кусты сели бы прямо на него
	var rx: float = maxf(half.x, 1.2) 
	var rz: float = maxf(half.y, 1.2)
	var n: int = randi_range(CLUSTER_BUSH_MIN, CLUSTER_BUSH_MAX)
	# Углы разводятся по секторам: три куста, выпавшие в один угол, читаются
	# как один большой, и «по краям» не получается
	var base_a: float = randf() * TAU
	for i in range(n):
		var a: float = base_a + TAU * (float(i) + randf_range(-0.18, 0.18)) / float(n)
		var k: float = randf_range(CLUSTER_BUSH_RIM.x, CLUSTER_BUSH_RIM.y)
		var bx: float = mid.x + cos(a) * rx * k
		var bz: float = mid.y + sin(a) * rz * k
		if not _fits_in_map(bx, bz):
			continue
		if veg_river_blocked(bx, bz):
			continue
		# Пятачок базы: куст там мешал бы поставить здание ровно так же, как
		# кусок руды (см. отбраковку кусков выше)
		if _is_reserved(bx, bz):
			continue
		var tex: Texture2D = texs[randi() % texs.size()]
		var sc: float = randf_range(CLUSTER_BUSH_SCALE.x, CLUSTER_BUSH_SCALE.y)
		var fa: float = _BBUtil.frame_aspect(tex)
		GameManager.veg.plant(tex, Vector3(bx, veg_ground_y(bx, bz), bz), sc / maxf(fa, 0.01), _world)

func _spawn_bushes() -> void:
	var bush_textures := _bush_textures()
	if bush_textures.is_empty():
		return

	# Кусты растут ОКРУГЛЫМИ/овальными группами (как рощи), а не поодиночке
	# ТЗ 24.09.2026, п. 13: кустов больше (было 12 групп на единицу площади)
	var target_clusters := int(20.0 * MAP_GROWTH * MAP_GROWTH * map_scale * map_scale)
	var placed   := 0
	var attempts := 0
	while placed < target_clusters and attempts < 700:
		attempts += 1
		var cx := randf_range(-GEN_HALF_X, GEN_HALF_X)
		var cz := randf_range(-GEN_HALF_Z, GEN_HALF_Z)
		if Vector2(cx, cz).length() < 15.0:          # середина карты
			continue
		if cx > ENEMY_BASE_ANCHOR.x - 15.0 and cz > ENEMY_BASE_ANCHOR.z - 15.0:
			continue                                 # угол врага
		if LAKE_ENABLED and Vector2(cx - LAKE_CENTER.x, cz - LAKE_CENTER.z).length() \
				< LAKE_RADIUS * 1.35 + 2.0:
			continue                                     # озеро
		if near_river(cx, cz, 6.0):
			continue
		_spawn_bush_cluster(bush_textures, Vector3(cx, 0.0, cz), randi_range(3, 7))
		placed += 1
	# Декор плато (референс 10.09.2026): по паре кустов на вершине каждого
	for p in plateau_list():
		for _j in range(2):
			var ang: float = randf() * TAU
			var rr: float = randf_range(2.0, float(p[2]) * 0.7)
			_spawn_bush_cluster(bush_textures,
				Vector3(float(p[0]) + cos(ang) * rr, 0.0, float(p[1]) + sin(ang) * rr), randi_range(2, 4))

# Овальное пятно кустов; каждый куст — отдельный объект, зафиксированный
# в мировых координатах, billboard только на его собственном спрайте
func _spawn_bush_cluster(textures: Array, center: Vector3, count: int) -> void:
	var ell_ang := randf() * TAU
	var rx := randf_range(2.5, 5.0)
	var rz := rx * randf_range(0.55, 1.0)
	var placed_pts: Array = []
	for i in range(count):
		var pt := Vector2.ZERO
		var ok := false
		for _attempt in range(8):
			var ang  := randf() * TAU
			var r    := sqrt(randf())
			var cand := Vector2(cos(ang) * r * rx, sin(ang) * r * rz).rotated(ell_ang)
			ok = true
			for q in placed_pts:
				if cand.distance_to(q) < 1.6:
					ok = false
					break
			if ok:
				pt = cand
				break
		if not ok:
			continue
		placed_pts.append(pt)
		if not _fits_in_map(center.x + pt.x, center.z + pt.y):
			continue
		if veg_river_blocked(center.x + pt.x, center.z + pt.y):
			continue

		var tex: Texture2D = textures[randi() % textures.size()]
		# ── КУСТ БОЛЬШЕ НЕ УЗЕЛ, А ЭКЗЕМПЛЯР В ОБЩЕМ MultiMesh ──────────────
		# Раньше здесь строился MeshInstance3D со СВОИМ QuadMesh и СВОИМ
		# ShaderMaterial — материал был свой потому, что в нём сидели личные
		# фаза и темп колыхания. Личный материал означает отдельный вызов
		# отрисовки на каждый куст. Разброс теперь едет instance-цветом
		# (см. VegetationRenderer), вид не изменился, а весь ряд кустов одной
		# текстуры рисуется одним вызовом.
		#
		# ВАЖНО: Bushe*.png — шит из 8 кадров, пропорции берутся у ОДНОГО
		# кадра (кадр выбирает шейдер) — иначе куст рисовался плоской полосой
		# из 8 кустов («заборчик»). Это делает сам рендерер через frame_aspect
		var sc  := randf_range(2.2, 3.6)
		var b_fa: float = _BBUtil.frame_aspect(tex)
		# ОСНОВАНИЕ БЕРЁТСЯ НА y = 0, А НЕ НА РЕЛЬЕФЕ — ровно так же, как было
		# у прежнего узла (position.y = size.y * 0.5 от начала мира). Куст на
		# бугре из-за этого чуть тонет, в ложбине чуть висит; это давняя мелочь
		# самой посадки, и правкой отрисовки её менять нельзя — вид обязан
		# остаться прежним до кадра
		GameManager.veg.plant(tex,
			Vector3(center.x + pt.x, veg_ground_y(center.x + pt.x, center.z + pt.y), center.z + pt.y),
			sc / maxf(b_fa, 0.01), _world)

## ОБЛАКА ОТКЛЮЧЕНЫ ВМЕСТЕ С ПЕРЕХОДОМ НА ОРТОГРАФИЮ.
## В перспективе они висели высоко и уменьшались с расстоянием, читаясь как
## небо. В ортографии размер от расстояния не зависит вообще: облако на высоте
## 50 м рисуется того же размера, что дерево под ним, и выглядит белым пятном,
## лежащим прямо на поле. Код оставлен — вернётся, если появится настоящий
## слой неба (отдельный вьюпорт или перспективная камера заднего плана)
const CLOUDS_ENABLED := false

func _spawn_clouds() -> void:
	if not CLOUDS_ENABLED:
		return
	var cloud_paths := []   # нетипизированный массив — совместим со всеми версиями Godot 4
	for n in range(1, 9):
		var p := "res://assets/environment/terrain/Clouds_%02d.png" % n
		if ResourceLoader.exists(p):
			cloud_paths.append(p)
	if cloud_paths.is_empty():
		return

	var count := int(20.0 * MAP_GROWTH * MAP_GROWTH * map_scale * map_scale)
	for i in range(count):
		var p: String = cloud_paths[i % cloud_paths.size()]
		var tex := load(p) as Texture2D
		if tex == null:
			continue
		var cmi := MeshInstance3D.new()
		var cq  := QuadMesh.new()
		var sw  := randf_range(12.0, 28.0)
		cq.size = Vector2(sw, sw * 0.45)
		var cmat := StandardMaterial3D.new()
		cmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		cmat.shading_mode   = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmat.albedo_texture = tex
		cmat.albedo_color   = Color(1.0, 1.0, 1.0, 0.90)
		cmat.transparency   = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.cull_mode      = BaseMaterial3D.CULL_DISABLED
		cq.material = cmat
		cmi.mesh    = cq
		var cx := randf_range(-MAP_HALF_X, MAP_HALF_X)
		var cy := randf_range(40.0, 65.0)
		var cz := randf_range(-MAP_HALF_Z, MAP_HALF_Z)
		cmi.position = Vector3(cx, cy, cz)
		_world.add_child(cmi)
