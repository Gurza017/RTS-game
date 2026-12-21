extends RefCounted
## СЛОЖНОСТЬ: множители поверх базовых таблиц; базовых чисел здесь нет.
## Заметки — docs/config_notes/game_difficulty_config.md (ранние — docs/CONFIG_NOTES_2026-09-14.md)

const _AICfg  := preload("res://scripts/ai_start_army_limit.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _UCfg   := preload("res://scripts/unit_stats_config.gd")

const EASY   := "easy"
const NORMAL := "normal"
const HARD   := "hard"

## Порядок в меню — он же порядок кнопок
const ORDER := [EASY, NORMAL, HARD]

## С чего начинается новая установка игры
const DEFAULT := NORMAL

## ── ПРЕСЕТЫ ──
## ⚠ Normal — эталон: все множители ровно 1.0, сдвигать нельзя (крутятся только лимиты и темп,
## урон/HP/броню ни один множитель не трогает)
const PRESETS := {
	EASY: {
		"name": "Лёгкая",
		"hint": "Противник копит вдвое меньшую армию и позже идёт в бой",
		# ── красный ИИ ──
		"ai_squad_mult":    0.55,   # лимит отрядов ИИ по родам войск
		"ai_worker_mult":   0.70,   # потолок рабочих ИИ
		"ai_resource_mult": 0.75,   # стартовый запас ИИ
		"ai_train_mult":    1.30,   # время найма отряда ИИ
		"ai_build_mult":    1.30,   # время стройки ИИ
		"ai_peace_mult":    1.50,   # длина мирной фазы ИИ
		"ai_start_squads":  [],     # стартовые отряды ИИ ([] — базовая таблица)
		# ── орда ──
		"goblin_dormant_mult": 1.35,  # срок мирной фазы (и спячки) орды
		"goblin_food_mult":    0.70,  # доход хижин орды
		"goblin_vet_shift":   -1,     # сдвиг ранга стартовых отрядов орды (новобранцы не трогаются)
		# ── игрок и дикие ──
		"player_resource_mult": 1.60, # стартовый запас игрока
		"mob_count_mult":       0.50, # число диких (тролли, гноллы) за волну
		"mob_gap_mult":         1.50, # срок между волнами диких (обратная: больше — реже)
	},
	NORMAL: {
		"name": "Обычная",
		"hint": "Баланс из таблиц: плотный бой к середине партии",
		"ai_squad_mult":    1.0,
		"ai_worker_mult":   1.0,
		"ai_resource_mult": 1.0,
		"ai_train_mult":    1.0,
		"ai_build_mult":    1.0,
		"ai_peace_mult":    1.0,
		"ai_start_squads":  [],
		"goblin_dormant_mult": 1.0,
		"goblin_food_mult":    1.0,
		"goblin_vet_shift":    0,
		"player_resource_mult": 1.0,
		"mob_count_mult":       1.0,
		"mob_gap_mult":         1.0,
	},
	HARD: {
		"name": "Тяжёлая",
		"hint": "Противник выходит с гарнизоном, копит больше и давит раньше",
		# ── красный ИИ ──
		"ai_squad_mult":    1.40,
		"ai_worker_mult":   1.35,
		"ai_resource_mult": 1.60,
		"ai_train_mult":    0.80,
		"ai_build_mult":    0.80,
		"ai_peace_mult":    0.60,
		# стартовый гарнизон ИИ: count 0 — уставной размер отряда, vet — ранг, picks — наград
		"ai_start_squads": [
			{"unit": "spearman", "count": 0, "vet": 2, "picks": 2},
			{"unit": "spearman", "count": 0, "vet": 1, "picks": 1},
			{"unit": "archer",   "count": 0, "vet": 1, "picks": 1},
		],
		# ── орда ──
		"goblin_dormant_mult": 0.65,
		"goblin_food_mult":    1.40,
		"goblin_vet_shift":    1,
		# ── игрок и дикие ──
		"player_resource_mult": 0.60,
		"mob_count_mult":       1.50,
		"mob_gap_mult":         0.70,
	},
}

# ── ТЕКУЩИЙ ВЫБОР (статика: нужна до автозагрузок и конфигам; хранится в user://difficulty.cfg) ──
static var _current: String = DEFAULT

const SETTINGS_PATH := "user://difficulty.cfg"

static func current() -> String:
	return _current if PRESETS.has(_current) else DEFAULT

static func set_current(id: String) -> void:
	_current = id if PRESETS.has(id) else DEFAULT

## Запись текущего пресета целиком (нужна меню для подписи и подсказки)
static func preset() -> Dictionary:
	return PRESETS.get(current(), PRESETS[DEFAULT]) as Dictionary

## Подпись уровня сложности для интерфейса
static func label(id: String = "") -> String:
	var key: String = id if PRESETS.has(id) else current()
	return String((PRESETS[key] as Dictionary).get("name", key))

## Строка-подсказка под кнопкой выбора
static func hint(id: String = "") -> String:
	var key: String = id if PRESETS.has(id) else current()
	return String((PRESETS[key] as Dictionary).get("hint", ""))

## Одно поле текущего пресета с нейтральным значением по умолчанию
static func _f(key: String, neutral: float = 1.0) -> float:
	return float(preset().get(key, neutral))

# ── МНОЖИТЕЛИ К БАЗОВЫМ ТАБЛИЦАМ (никто не читает PRESETS напрямую — только эти функции) ──

## Лимит отрядов данного рода войск с учётом сложности.
static func ai_squad_limit(unit_id: String) -> int:
	var base: int = _AICfg.squad_limit(unit_id)
	if base <= 0:
		return 0      # род войск выключен в базе — сложность его не включает
	return maxi(int(ceil(float(base) * _f("ai_squad_mult"))), 1)

## Полный лимит армии ИИ В ОТРЯДАХ (по нему он решает, что пора в атаку)
static func ai_total_squad_limit() -> int:
	var total := 0
	for uid in _AICfg.combat_types():
		total += ai_squad_limit(String(uid))
	return total

static func ai_total_army_cap() -> int:
	var cap := 0
	for uid in _AICfg.combat_types():
		cap += ai_squad_limit(String(uid)) * _UCfg.squad_size(String(uid))
	return cap

## Потолок рабочих ИИ
static func ai_worker_limit() -> int:
	return maxi(int(round(float(_AICfg.WORKER_LIMIT) * _f("ai_worker_mult"))), 1)

## Длительность мирной фазы ИИ, секунд
static func ai_peace_seconds() -> float:
	return maxf(_AICfg.PEACE_SECONDS * _f("ai_peace_mult"), 0.0)

## Стартовый запас фракции: у ИИ и у игрока свои множители; орда (без склада) — база как есть
static func starting_resources(faction: int, base: Dictionary) -> Dictionary:
	var m: float = 1.0
	if Constants.is_ai_side(faction):
		m = _f("ai_resource_mult")
	elif Constants.is_human_side(faction):
		m = _f("player_resource_mult")
	else:
		return base
	if is_equal_approx(m, 1.0):
		return base
	var out: Dictionary = {}
	for k in base:
		out[k] = float(base[k]) * m
	return out

## Число диких за волну с учётом сложности; пол — единица (механика не исчезает ни на одном уровне)
static func mob_count(base: int) -> int:
	if base <= 0:
		return base
	return maxi(int(round(float(base) * _f("mob_count_mult"))), 1)

## То же для дробных счётчиков (доли отрядов в волне)
static func mob_count_f(base: float) -> float:
	return maxf(base * _f("mob_count_mult"), 0.0)

## Срок между волнами, секунды. Обратная ручка: на Hard он МЕНЬШЕ
static func mob_gap(base: float) -> float:
	return maxf(base * _f("mob_gap_mult"), 1.0)

## Время найма ОДНОГО отряда с учётом сложности, секунд.
static func train_time(faction: int, base: float) -> float:
	if not Constants.is_ai_side(faction):
		return base
	return maxf(base * _f("ai_train_mult"), 0.5)

## Время отстройки здания с учётом сложности, секунд
static func build_time(faction: int, base: float) -> float:
	if not Constants.is_ai_side(faction):
		return base
	return maxf(base * _f("ai_build_mult"), 0.5)

## Стартовые отряды ИИ: список пресета, если он непуст, иначе базовая таблица.
static func ai_start_squads() -> Array:
	var over: Array = preset().get("ai_start_squads", []) as Array
	if over.is_empty():
		return _AICfg.start_squads()
	var out: Array = []
	for row in over:
		var d: Dictionary = row
		var uid: String = String(d.get("unit", ""))
		if uid.is_empty() or not _UCfg.STATS.has(uid):
			continue
		var n: int = int(d.get("count", 0))
		if n <= 0:
			n = _UCfg.squad_size(uid)
		out.append({
			"unit":  uid,
			"count": maxi(n, 1),
			"vet":   maxi(int(d.get("vet", 0)), 0),
			"picks": maxi(int(d.get("picks", 0)), 0),
		})
	return out

## Срок спячки орды, с от начала партии (в базе 0 — спячки нет)
static func goblin_dormant_sec() -> float:
	return maxf(_GobCfg.DORMANT_UNTIL_SEC * _f("goblin_dormant_mult"), 0.0)

## Мирная фаза орды (отстройка и патруль границ), секунд от начала партии:
static func goblin_peace_sec() -> float:
	return maxf(_GobCfg.PEACE_SEC * _f("goblin_dormant_mult"), 0.0)

## Доход одной хижины, еды в минуту
static func goblin_hut_food_per_min() -> float:
	return maxf(_GobCfg.HUT_FOOD_PER_MIN * _f("goblin_food_mult"), 0.0)

## Стартовая орда со сдвинутым рангом. Отряды-новобранцы (vet = 0) не трогаются:
static func goblin_start_squads() -> Array:
	var shift: int = int(preset().get("goblin_vet_shift", 0))
	var base: Array = _GobCfg.start_squads()
	if shift == 0:
		return base
	var out: Array = []
	for row in base:
		var d: Dictionary = (row as Dictionary).duplicate()
		var v: int = int(d["vet"])
		if v > 0:
			d["vet"] = clampi(v + shift, 1, 7)
			# Наград не может быть больше, чем ступеней ранга
			d["picks"] = mini(int(d["picks"]), int(d["vet"]))
		out.append(d)
	return out

# ── СЛОЖНОСТЬ ВОЛН ОРДЫ (ТЗ 09.12.2026, п. 10) ──────────────────────────────
# Отдельно от общего пресета: выбирается в меню матча. «Средняя» — эталон
# (волны и численность как прежде, все множители 1). «Лёгкая» — объём волны
# −30 %, пауза между волнами +15 %. «Сложная» — после 30-й минуты объём +30 %,
# пауза −30 %, ранг волн +1 к обычному (после 60-й — +2)
const WAVES_EASY := 0
const WAVES_NORMAL := 1
const WAVES_HARD := 2
const WAVES_LABELS := ["Лёгкая", "Средняя", "Сложная"]
const WAVES_HINTS := [
	"Волны орды на 30 % меньше, паузы между ними на 15 % длиннее",
	"Эталон: волны и численность орды как на основной карте",
	"Напор с 20-й минуты: волны ×1.5, к 25-й ×2.2, к 30-й ×3 и вдвое чаще; ранг +1 с 25-й, +2 с 60-й",
]
## ── РАМПА «СЛОЖНОЙ» (ТЗ 16.12.2026, п. 10, ручка perf_config.horde_hard_ramp) ──
## Партия 15.12: за 31 минуту орда выслала три волны и пала. Ступени по часам
## орды [с, объём, пауза]; между ступенями — линейно, после последней — полка
const HARD_RAMP := [[1200.0, 1.5, 0.80], [1500.0, 2.2, 0.65], [1800.0, 3.0, 0.50]]
const HARD_RAMP_VET_SEC := 1500.0
const _OptD := preload("res://scripts/perf_config.gd")

static func _hard_ramp(clock: float, col: int) -> float:
	if clock < float(HARD_RAMP[0][0]):
		return 1.0
	for i in range(HARD_RAMP.size() - 1):
		var a: Array = HARD_RAMP[i]
		var b: Array = HARD_RAMP[i + 1]
		if clock < float(b[0]):
			return lerpf(float(a[col]), float(b[col]), (clock - float(a[0])) / (float(b[0]) - float(a[0])))
	return float(HARD_RAMP[HARD_RAMP.size() - 1][col])
const WAVES_LATE_SEC := 1800.0
const WAVES_HOUR_SEC := 3600.0
static var _waves: int = WAVES_NORMAL

static func horde_waves() -> int:
	return _waves

static func set_horde_waves(v: int) -> void:
	_waves = clampi(v, WAVES_EASY, WAVES_HARD)

static func horde_waves_label(v: int = -1) -> String:
	return String(WAVES_LABELS[clampi(v if v >= 0 else _waves, 0, 2)])

## Множитель объёма волны (число отрядов в плане) на часах орды clock
static func wave_size_mult(clock: float) -> float:
	if _waves == WAVES_EASY:
		return 0.7
	if _waves == WAVES_HARD and _OptD.horde_hard_ramp:
		return _hard_ramp(clock, 1)
	if _waves == WAVES_HARD and clock >= WAVES_LATE_SEC:
		return 1.3
	return 1.0

## Множитель паузы между волнами
static func wave_gap_mult(clock: float) -> float:
	if _waves == WAVES_EASY:
		return 1.15
	if _waves == WAVES_HARD and _OptD.horde_hard_ramp:
		return _hard_ramp(clock, 2)
	if _waves == WAVES_HARD and clock >= WAVES_LATE_SEC:
		return 0.7
	return 1.0

## Надбавка к рангу волны сверх обычной ступени по часам
static func wave_vet_bonus(clock: float) -> int:
	if _waves != WAVES_HARD:
		return 0
	if clock >= WAVES_HOUR_SEC:
		return 2
	if clock >= (HARD_RAMP_VET_SEC if _OptD.horde_hard_ramp else WAVES_LATE_SEC):
		return 1
	return 0

# ── НАСТРОЙКА НА ДИСКЕ ──
static func load_saved() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		set_current(DEFAULT)
		set_horde_waves(WAVES_NORMAL)
		return
	set_current(String(cfg.get_value("game", "difficulty", DEFAULT)))
	set_horde_waves(int(cfg.get_value("game", "horde_waves", WAVES_NORMAL)))

static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "difficulty", current())
	cfg.set_value("game", "horde_waves", _waves)
	cfg.save(SETTINGS_PATH)
