extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## МАКРО-СЦЕНАРИЙ КРАСНОГО ИИ (ТЗ 13.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Сценарий — НАБОР ПАРАМЕТРОВ И ВОРОТ поверх готовых модулей (EnemyAI, RedAI,
## RedCastles, RedTactics), а не третья копия ИИ: тот же принцип, что у
## game_difficulty_config (множители поверх базы). Никто не читает TABLE
## напрямую — EnemyAI и модули спрашивают методы ниже, а те отдают базовое
## число конфига, если сценарий его не трогает.
##
##   • ЗАЩИТА (defense) — первые DEFENSE eco_until с чистой экономики (армия
##     не нанимается), лёгкий стартовый буст склада; база застраивается
##     вышками; потом — захват НИЖНЕГО золотого рудника (Main.ai_mine_spot,
##     рудник на нижней горушке у красного), крепость и вышки у него. Войска
##     в глухой обороне: рубеж у подножия базы, патрули только там, ни
##     рейдов, ни вылазок, ни брода, ни генерального штурма; ответный удар —
##     только по тем, кто пришёл к подножию.
##   • ПАССИВ (passive) — вышки сверх обычного, рудник и брод планомерно,
##     редкие вылазки и рейды, поздний штурм полной армией.
##   • АТАКА (attack) — копит резервы, расширяется (три крепости, чаще),
##     штурм раньше и ГРУППАМИ по assault_group отрядов с интервалом
##     group_gap_sec; цель штурма — база игрока или деревня орды (по очереди
##     волн, ближняя первой).
##   • КЛАССИКА (classic) — поведение до сценариев слово в слово: все методы
##     отдают числа конфига. Её получают стенды, запускающие Main.tscn
##     напрямую (см. ниже), — их вердикты сняты до сценариев.
##
## ВЫБОР. Ручка perf_config.red_scenario: "auto" (по умолчанию) — в партии,
## начатой из главного меню (menu_match ставит MainMenu._on_start), сценарий
## тянется из зерна партии СВОИМ RandomNumberGenerator (world_seed ^ соль) —
## глобальный randf() не трогается (новый потребитель сдвинул бы все сеяные
## лотереи); вне меню (стенды, дым) — classic. Явное имя ручки — принудительно
## (`-- knob=red_scenario:defense`). Сохранение кладёт имя в meta.phases
## (SaveLoadManager), загрузка ставит его назад через force().

const DEFENSE := "defense"
const PASSIVE := "passive"
const ATTACK := "attack"
const CLASSIC := "classic"
## Порядок жребия: номер = rng.randi_range(0, 2)
const DRAW := [DEFENSE, PASSIVE, ATTACK]
const SEED_SALT := 0x5ED5CE
const TITLES := {"defense": "Защита", "passive": "Пассив", "attack": "Атака", "classic": "Классика"}

## Таблица сценариев. Пустой ключ (нет в словаре) = число конфига.
##   eco_until        — до этого часа ИИ (с) армия не нанимается (0 — как обычно)
##   start_bonus      — доля стартового склада, добавляемая один раз в начале
##   towers_add       — вышек сверх AI_TOWERS (лишние — кольцом у крепости)
##   mine_target      — "lower": рудник на нижней горушке; "" — ближайший (как было)
##   mine_from        — с какого часа ИИ отряд идёт на рудник
##   castles_max      — потолок крепостей (главная в счёте)
##   castle_gap_mult  — множитель паузы между закладками крепостей
##   raids / hunts / ford / recap / corps — ворота модулей
##   raid_mult / hunt_mult — множители интервалов рейда и вылазки
##   map_control      — доля пути «крепость → база игрока» для рубежа обороны
##   retal_reach      — ответный удар только по цели ближе стольких м к крепости (0 — везде)
##   assault_at       — час генерального штурма (с); < 0 — штурма нет
##   assault_frac     — доля лимита армии, с которой штурм готов
##   assault_group    — штурм группами по стольку отрядов (0 — всей волной)
##   group_gap_sec    — следующая группа выходит через столько секунд после прошлой
##   goblin_targets   — штурм идёт и на деревню орды (по очереди волн)
const TABLE := {
	"defense": {
		"eco_until": 900.0, "start_bonus": 0.25, "towers_add": 3,
		"mine_target": "lower", "mine_from": 900.0,
		"castles_max": 2, "castle_gap_mult": 1.0,
		"raids": false, "hunts": false, "ford": false, "recap": false, "corps": false,
		"map_control": 0.12, "retal_reach": 60.0,
		"assault_at": -1.0,
	},
	"passive": {
		"towers_add": 1, "mine_from": 720.0,
		"castles_max": 2, "castle_gap_mult": 1.5,
		"raid_mult": 3.0, "hunt_mult": 2.5,
		"map_control": 0.35,
		"assault_at": 2700.0, "assault_frac": 0.9,
	},
	"attack": {
		"castles_max": 3, "castle_gap_mult": 0.6,
		"assault_at": 1200.0, "assault_frac": 0.5,
		"assault_group": 4, "group_gap_sec": 20.0,
		"goblin_targets": true,
	},
	"classic": {},
}

## Партия начата из главного меню — "auto" тянет жребий (стенды — classic)
static var menu_match: bool = false

const _Opt := preload("res://scripts/perf_config.gd")
const _AICfg := preload("res://scripts/ai_start_army_limit.gd")

var name: String = CLASSIC
var p: Dictionary = {}
## Как выбран: "зерно", "ручка", "сохранение", "вне меню"
var how: String = ""
## Стартовый буст уже выдан (сохранение ставит true)
var boost_done: bool = false

func _init() -> void:
	p = TABLE[CLASSIC]

## Жребий сценария по зерну партии. Свой генератор — общий поток не трогается
static func draw_for_seed(world_seed: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(world_seed) ^ SEED_SALT
	return String(DRAW[rng.randi_range(0, DRAW.size() - 1)])

## Выбрать сценарий в начале партии
func pick(world_seed: int) -> void:
	var k: String = String(_Opt.red_scenario)
	if TABLE.has(k):
		_use(k, "ручка")
	elif menu_match:
		_use(draw_for_seed(world_seed), "зерно %d" % world_seed)
	else:
		_use(CLASSIC, "вне меню")
	boost_done = false

## Поставить сценарий из сохранения (буста уже не будет)
func force(k: String, why: String = "сохранение") -> void:
	if not TABLE.has(k):
		return
	_use(k, why)
	boost_done = true

func _use(k: String, why: String) -> void:
	name = k
	p = TABLE[k]
	how = why

func title() -> String:
	return String(TITLES.get(name, name))

func log_line() -> String:
	return "[КРАСНЫЙ ИИ] сценарий: %s (%s), выбор: %s" % [title(), name, how]

func is_classic() -> bool:
	return name == CLASSIC

# ── ЧИСЛА И ВОРОТА: базовое число конфига, если сценарий его не задаёт ──────
func _f(key: String, base: float) -> float:
	var v: Variant = p.get(key)
	return base if v == null else float(v)

func _b(key: String, base: bool = true) -> bool:
	var v: Variant = p.get(key)
	return base if v == null else bool(v)

func eco_until() -> float:
	return _f("eco_until", 0.0)

func start_bonus() -> float:
	return _f("start_bonus", 0.0)

func towers() -> int:
	return _AICfg.AI_TOWERS + int(_f("towers_add", 0.0))

func towers_add() -> int:
	return int(_f("towers_add", 0.0))

func mine_target() -> String:
	var v: Variant = p.get("mine_target")
	return "" if v == null else String(v)

func mine_from() -> float:
	return _f("mine_from", 0.0)

func castles_max() -> int:
	return int(_f("castles_max", float(_AICfg.AI_CASTLES_MAX)))

func castle_gap_sec() -> float:
	return _AICfg.AI_CASTLE2_GAP_SEC * _f("castle_gap_mult", 1.0)

func raids() -> bool:
	return _b("raids")

func hunts() -> bool:
	return _b("hunts")

func ford() -> bool:
	return _b("ford")

func recap() -> bool:
	return _b("recap")

func corps() -> bool:
	return _b("corps")

func raid_interval() -> float:
	return _AICfg.RAID_INTERVAL_SEC * _f("raid_mult", 1.0)

func hunt_interval() -> float:
	return _AICfg.HUNT_INTERVAL_SEC * _f("hunt_mult", 1.0)

func map_control() -> float:
	return _f("map_control", _AICfg.MAP_CONTROL_FRACTION)

func retal_reach() -> float:
	return _f("retal_reach", 0.0)

## Час генерального штурма; < 0 — штурма нет вовсе
func assault_at() -> float:
	return _f("assault_at", _AICfg.AI_ASSAULT_AT_SEC)

func assault_frac() -> float:
	return _f("assault_frac", _AICfg.ASSAULT_READY_FRACTION)

func assault_group() -> int:
	return int(_f("assault_group", 0.0))

func group_gap_sec() -> float:
	return _f("group_gap_sec", 20.0)

func goblin_targets() -> bool:
	return _b("goblin_targets", false)

## «Подножие базы»: радиус от крепости, в котором стоят рубеж и патрули
## сценария обороны — рубеж (доля map_control пути) плюс дуга патруля и запас
## на ширину строя. Стенды меряют им «не выводит отрядов за подножие»
func foot_radius(path_len: float) -> float:
	return path_len * map_control() + _AICfg.PATROL_RADIUS + _AICfg.SCREEN_MAX_WIDTH * 0.5
