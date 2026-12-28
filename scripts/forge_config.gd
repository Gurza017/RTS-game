extends RefCounted
## ДРЕВО КУЗНИЦЫ: UNITS[unit][cell] — узел = слот улучшения; подключение — preload.
## Заметки — docs/config_notes/forge_config.md (ранние — docs/CONFIG_NOTES_2026-09-14.md)

const ROWS := 5
const COLS := ["a", "b", "c", "d"]
## Колонка спец-способностей: открывается не стрелкой, а полным рядом A+B+C
const ABILITY_COL := "d"

## Порядок вкладок кузницы — он же порядок иконок в верхней полосе («economy» слита в «worker»)
const UNIT_TABS := ["worker", "warrior", "spearman", "archer", "monk",
	"swordsman", "horseman", "catapult"]
const _GSForge := preload("res://scripts/game_settings.gd")

## Вкладки, видимые в этой партии: без монаха (тумблер «Играть без монаха»,
## ТЗ 09.11.2026) его вкладки нет. UNIT_TABS — полный реестр (стенды, all_nodes)
static func visible_tabs() -> Array:
	var out: Array = []
	# «Башни» стоят сразу после лучников (ТЗ 19.12.2026, ручка forge_tab_order);
	# прежде — последней вкладкой
	var after_archer: bool = _Opt.forge_tower_tab and _Opt.forge_tab_order
	for t in UNIT_TABS:
		if String(t) != "monk" or _GSForge.monk_enabled():
			out.append(t)
		if after_archer and String(t) == "archer":
			out.append("tower")
	# Вкладка «Башни» (ТЗ 04.12.2026) — только под ручкой
	if _Opt.forge_tower_tab and not after_archer:
		out.append("tower")
	return out

## К каким юнитам применяются бонусы вкладки; нет записи — к своему роду войск
const TAB_APPLIES := {
	"economy": ["all"],
}

## ── ЦЕНА РЯДА ──
## Множитель ко всем ценам узла (дерево, золото, камень, еда) по номеру ряда; время исследования не трогает
const ROW_COST_MULT := {1: 0.60, 2: 0.90, 3: 1.30, 4: 2.00, 5: 2.60}
## Ряды 4-5 дороже прежних (ТЗ 22.12.2026, ручка perf_config.forge_steep): вершина ветки — выбор, а не галочка
const ROW_COST_MULT_STEEP := {1: 0.60, 2: 0.90, 3: 1.40, 4: 2.60, 5: 3.90}
const _COST_KEYS := ["cost_wood", "cost_gold", "cost_stone", "cost_food"]

## Множитель ко всем ценам каждого узла (поверх UNITS и ROW_COST_MULT) и доля еды в цене узла
## (от суммы прочих цен; заданная явно еда берётся, если больше)
const FORGE_PRICE_MULT := 1.6
const FORGE_FOOD_SHARE := 0.35

## ── СТОК ЭНДГЕЙМА (ТЗ 28.10.2026, п. 2) ──
## Множитель «стока» по ряду поверх ROW_COST_MULT (ряды 1-2 — без стока); ручка perf_config.forge_endgame_sink
const ROW_SINK_MULT := {3: 4.0, 4: 6.0, 5: 10.0}
## Вес стока по ресурсу: цена = ядро × (1 + (сток − 1) × вес); дерево копится сильнее всего, камень не трогается
const SINK_RES_WEIGHT := {"cost_wood": 1.0, "cost_gold": 0.5, "cost_food": 0.5, "cost_stone": 0.0}
## Потолок времени исследования любого узла, с (граница владельца — полторы минуты)
const RESEARCH_TIME_MAX := 90.0

const _Opt := preload("res://scripts/perf_config.gd")

static func row_cost_mult(row: int) -> float:
	return float((ROW_COST_MULT_STEEP if _Opt.forge_steep else ROW_COST_MULT).get(row, 1.0))

## Множитель стока ряда (1.0 — сток не действует: ряды 1-2 или ручка выключена)
static func row_sink_mult(row: int) -> float:
	if not _Opt.forge_endgame_sink:
		return 1.0
	return float(ROW_SINK_MULT.get(row, 1.0))

## Множитель стока для одного ключа цены в ряду row
static func sink_mult(row: int, cost_key: String) -> float:
	var s: float = row_sink_mult(row)
	return 1.0 + (s - 1.0) * float(SINK_RES_WEIGHT.get(cost_key, 1.0))

static func tab_applies_to(unit_id: String) -> Array:
	var lst: Variant = TAB_APPLIES.get(unit_id)
	if lst == null:
		return [unit_id]
	return (lst as Array).duplicate()

## ── ДРЕВО ──
## Узел: icon, prereq (ячейки-предпосылки), link (горизонтальные стрелки), name, desc,
## cost_gold/cost_wood/cost_stone[/cost_food], research_time (с), bonus_* (прибавки к статам;
## боевые узлы несут полный список, ненужное — 0.0), toggle (способность-режим),
## squad_unlock_cost (признак способности отряда в колонке D), toggle_lines (строки плашки режима)
const UNITS := {
# ── РАБОЧИЙ — ЭКОНОМИЧЕСКАЯ ВЕТКА ──
"worker": {
	# Все прибавки — доли. Колонки: a — промыслы ПО ОДНОМУ ресурсу на узел (bonus_gather_wood/_stone/_gold),
	# b — мясо (bonus_gather_food — темп ножа, bonus_meat_pct — выход с туши), c — ДОБЫЧА ЗА ОДИН СБОР
	# (bonus_carry_pct — база груза ДО множителя склада, ТЗ 05.11.2026), ход с грузом (bonus_walk_loaded_pct) и стройка (bonus_build), d — найм рабочих (bonus_train,
	# bonus_hire_cost — доля цены в еде) и темп самой Кузницы (bonus_research_pct, все вкладки).
	# Ряды 3-5 — глубокие исследования эндгейма (ТЗ 28.10.2026, блок 2): 60-90 с, не дольше полутора минут
	"1a": {"icon": "icon_axe.png", "prereq": [], "link": [],
		"name": "Лесопилка", "desc": "Сбор ресурсов быстрее на 15 %",
		"cost_gold": 150.0, "cost_wood": 250.0, "cost_stone": 0.0, "research_time": 20.0,
		"bonus_gather_wood": 0.15},
	"1b": {"icon": "icon_drop.png", "prereq": [], "link": [],
		"name": "Мясницкий нож", "desc": "Забой мяса быстрее на 15 %",
		"cost_gold": 150.0, "cost_wood": 250.0, "cost_stone": 0.0, "research_time": 20.0,
		"bonus_gather_food": 0.15},
	"1c": {"icon": "icon_luck_horseshoe.png", "prereq": [], "link": [],
		"name": "Крепкие лямки", "desc": "+10 % к скорости рабочего с грузом",
		"cost_gold": 150.0, "cost_wood": 250.0, "cost_stone": 0.0, "research_time": 20.0,
		"bonus_walk_loaded_pct": 0.1},
	"1d": {"icon": "icon_might.png", "prereq": [], "link": [],
		"name": "Артельный подряд", "desc": "Время найма рабочего +20 %",
		"cost_gold": 150.0, "cost_wood": 250.0, "cost_stone": 0.0, "research_time": 20.0,
		"bonus_train": 0.2},
	"2a": {"icon": "icon_hammer.png", "prereq": ["1a"], "link": [],
		"name": "Каменоломня", "desc": "Добыча ресурсов быстрее на 15 %",
		"cost_gold": 260.0, "cost_wood": 400.0, "cost_stone": 100.0, "research_time": 32.0,
		"bonus_gather_stone": 0.15},
	"2b": {"icon": "icon_trader.png", "prereq": ["1b"], "link": [],
		"name": "Заплечные корзины", "desc": "Увеличение сбора ресурсов +10 %",
		"cost_gold": 260.0, "cost_wood": 400.0, "cost_stone": 100.0, "research_time": 32.0,
		"bonus_carry_pct": 0.1},
	"2c": {"icon": "icon_luck_horseshoe.png", "prereq": ["1c"], "link": [],
		"name": "Торные тропы", "desc": "Скорость рабочего с грузом +10 %, скорость стройки +15 %",
		"cost_gold": 260.0, "cost_wood": 400.0, "cost_stone": 100.0, "research_time": 32.0,
		"bonus_walk_loaded_pct": 0.1, "bonus_build": 0.15},
	"2d": {"icon": "icon_might.png", "prereq": ["1d"], "link": [],
		"name": "Верстаки Крепости", "desc": "Найм рабочих +20 %",
		"cost_gold": 260.0, "cost_wood": 400.0, "cost_stone": 100.0, "cost_food": 60.0, "research_time": 32.0,
		"bonus_train": 0.2},
	"3a": {"icon": "icon_gold.png", "prereq": ["2a"], "link": [],
		"name": "Промывка породы", "desc": "Добыча золота +15 %",
		"cost_gold": 420.0, "cost_wood": 620.0, "cost_stone": 200.0, "research_time": 60.0,
		"bonus_gather_gold": 0.15},
	"3b": {"icon": "icon_drop.png", "prereq": ["2b"], "link": [],
		"name": "Разделка туши", "desc": "Увеличение добычи мяса +10 %",
		"cost_gold": 420.0, "cost_wood": 620.0, "cost_stone": 200.0, "research_time": 60.0,
		"bonus_meat_pct": 0.1},
	"3c": {"icon": "icon_trader.png", "prereq": ["2c"], "link": [],
		"name": "Тачки", "desc": "Увеличение добычи ресурсов +20 %",
		"cost_gold": 420.0, "cost_wood": 620.0, "cost_stone": 200.0, "research_time": 60.0,
		"bonus_carry_pct": 0.2},
	"3d": {"icon": "icon_might.png", "prereq": ["2d"], "link": [],
		"name": "Учёт и порядок", "desc": "Найм рабочих +15 %, стоимость найма дешевле на 10 %",
		"cost_gold": 420.0, "cost_wood": 620.0, "cost_stone": 200.0, "cost_food": 110.0, "research_time": 60.0,
		"bonus_train": 0.15, "bonus_hire_cost": 0.1},
	"4a": {"icon": "icon_gold.png", "prereq": ["3a"], "link": [],
		"name": "Золотые лотки", "desc": "Добыча золота +20 %",
		"cost_gold": 800.0, "cost_wood": 1100.0, "cost_stone": 380.0, "research_time": 75.0,
		"bonus_gather_gold": 0.2},
	"4b": {"icon": "icon_drop.png", "prereq": ["3b"], "link": [],
		"name": "Коптильня", "desc": "Разделка мяса увеличивается на 20 %",
		"cost_gold": 800.0, "cost_wood": 1100.0, "cost_stone": 380.0, "research_time": 75.0,
		"bonus_meat_pct": 0.2},
	"4c": {"icon": "icon_luck_horseshoe.png", "prereq": ["3c"], "link": [],
		"name": "Мощёные дороги", "desc": "Скорость рабочего с грузом +10 %, скорость стройки +15 %",
		"cost_gold": 800.0, "cost_wood": 1100.0, "cost_stone": 380.0, "research_time": 75.0,
		"bonus_walk_loaded_pct": 0.1, "bonus_build": 0.15},
	"4d": {"icon": "icon_might.png", "prereq": ["3d"], "link": [],
		"name": "Чертёжная", "desc": "Скорость исследований +20 %",
		"cost_gold": 800.0, "cost_wood": 1100.0, "cost_stone": 380.0, "cost_food": 220.0, "research_time": 75.0,
		"bonus_research_pct": 0.2},
	"5a": {"icon": "icon_axe.png", "prereq": ["4a"], "link": [],
		"name": "Вековой лес", "desc": "Рубка дерева +20 %",
		"cost_gold": 1200.0, "cost_wood": 1700.0, "cost_stone": 560.0, "research_time": 90.0,
		"bonus_gather_wood": 0.2},
	"5b": {"icon": "icon_drop.png", "prereq": ["4b"], "link": [],
		"name": "Солонина", "desc": "Скорость добычи мяса +30 %",
		"cost_gold": 1200.0, "cost_wood": 1700.0, "cost_stone": 560.0, "research_time": 90.0,
		"bonus_meat_pct": 0.3},
	"5c": {"icon": "icon_trader.png", "prereq": ["4c"], "link": [],
		"name": "Крытые повозки", "desc": "Объём добычи ресурсов +30 %",
		"cost_gold": 1200.0, "cost_wood": 1700.0, "cost_stone": 560.0, "research_time": 90.0,
		"bonus_carry_pct": 0.3},
	"5d": {"icon": "icon_might.png", "prereq": ["4d"], "link": [],
		"name": "Королевская академия", "desc": "Исследования кузницы +30 %",
		"cost_gold": 1200.0, "cost_wood": 1700.0, "cost_stone": 560.0, "cost_food": 340.0, "research_time": 90.0,
		"bonus_research_pct": 0.3},
},
# ── БОЕВЫЕ ВЕТКИ ──
"warrior": {
	"1a": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Щиты", "desc": "+1 к броне",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 0.0, "bonus_armor": 1.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1b": {"icon": "icon_sword.png", "prereq": [], "link": [],
		"name": "Точило", "desc": "+1.5 к урону",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 1.5, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1c": {"icon": "icon_heart.png", "prereq": [], "link": [],
		"name": "Шлемы", "desc": "+12 к запасу HP",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 12.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Яростная Атака — способность отряда (двойной ПКМ)
	"1d": {"icon": "icon_dual_sword.png", "prereq": [], "link": [],
		"name": "Яростная Атака", "desc": "рывок и серия из 10 быстрых ударов (15 с «Неистовством»), затем обычный темп.",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0, "squad_unlock_cost": 400.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2a": {"icon": "icon_hand.png", "prereq": ["1a"], "link": ["2b"],
		"name": "Наручи", "desc": "+1 к броне",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 0.0, "bonus_armor": 1.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2b": {"icon": "icon_fire_hand.png", "prereq": ["1b"], "link": ["2a", "2c"],
		"name": "Хват огня", "desc": "+2 к урону",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 2.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2c": {"icon": "icon_might.png", "prereq": ["1c"], "link": ["2b"],
		"name": "Мощь", "desc": "+0.9 к напору",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.9,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Рассечение: bonus_cleave — число задетых соседей цели, bonus_cleave_dmg — доля урона им
	"2d": {"icon": "icon_broken_sword.png", "prereq": ["1d"], "link": [],
		"name": "Рассечение", "desc": "Удар по площади: каждый удар рыцаря задевает до 2 врагов рядом с целью (50 % урона)",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_cleave": 2.0, "bonus_cleave_dmg": 0.5,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# скорости у мечника в древе нет — броня и напор
	"3a": {"icon": "icon_shield.png", "prereq": ["2a"], "link": ["3b"],
		"name": "Тяжёлые латы", "desc": "+1.5 к броне, +0.4 к напору",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 1.5, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.4,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3b": {"icon": "icon_fireball.png", "prereq": ["2b"], "link": ["3a", "3c"],
		"name": "Огненный шар", "desc": "+2 к урону",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 2.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Последний выживший (ТЗ 28.10.2026, блок 3): механика в Unit._try_last_stand, числа — unit_stats_config.LAST_STAND_*
	"3c": {"icon": "icon_healing_potion.png", "prereq": ["2c"], "link": ["3b"],
		"name": "Последний выживший", "desc": "+16 HP\nЕсли отряд уничтожен, с шансом 40 % уцелеет один солдат, который отступит в крепость и восстановит отряд",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 16.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# bonus_rage_hits — прибавка ударов к серии «Яростной Атаки»
	"3d": {"icon": "icon_dual_sword.png", "prereq": ["2d"], "link": [],
		"name": "Неистовство", "desc": "«Яростная Атака»: серия длиннее на 5 ударов (10 → 15)",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_rage_hits": 5.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4a": {"icon": "icon_trader.png", "prereq": ["3a"], "link": [],
		"name": "Муштра рыцарей", "desc": "Найм рыцарей вдвое быстрее (−50 % времени), +16 к морали",
		"cost_gold": 2400.0, "cost_wood": 2800.0, "cost_stone": 600.0, "research_time": 60.0,
		"bonus_train": 1.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 16.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4b": {"icon": "icon_skull.png", "prereq": ["3b"], "link": [],
		"name": "Устрашение", "desc": "+1.2 к напору",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 1.2,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4c": {"icon": "icon_gold.png", "prereq": ["3c"], "link": [],
		"name": "Трофеи", "desc": "+20 к запасу HP",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 20.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# прибавки к «Рассечению»: +1 цель, +0.25 к доле урона соседям
	"4d": {"icon": "icon_fire_hand.png", "prereq": ["3d"], "link": [],
		"name": "Стальной вихрь", "desc": "«Рассечение»: задевает на одного врага больше (3), соседям 75 % урона",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_cleave": 1.0, "bonus_cleave_dmg": 0.25,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5a": {"icon": "icon_trap.png", "prereq": ["4a"], "link": [],
		"name": "Осадный опыт", "desc": "+2.5 к броне",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 0.0, "bonus_armor": 2.5, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5b": {"icon": "icon_demon.png", "prereq": ["4b"], "link": [],
		"name": "Чёрный рыцарь", "desc": "+2.5 к урону",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 2.5, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5c": {"icon": "icon_dual_sword.png", "prereq": ["4c"], "link": [],
		"name": "Парные клинки", "desc": "+2.5 к урону, +16 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 2.5, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 16.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# bonus_berserk — доля усиления удара при запасе ниже половины
	"5d": {"icon": "icon_demon.png", "prereq": ["4d"], "link": [],
		"name": "Кровь берсерка", "desc": "«Яростная Атака»: серия 20 стремительных ударов (15 → 20), затем обычный темп; при запасе ниже половины удары сильнее на 25 %",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_berserk": 0.25, "bonus_rage_hits": 5.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
},
"spearman": {
	# РЯДЫ 1-2 ПО ЭСКИЗУ ВЛАДЕЛЬЦА (ТЗ 02.11.2026, письмо 9): имена, иконки, бонусы и ИТОГОВЫЕ цены
	# (fixed_cost — мимо ROW_COST_MULT/FORGE_PRICE_MULT/стока/доли еды). Описание = механика 1:1
	"1a": {"icon": "icon_sword.png", "prereq": [], "link": [],
		"name": "Сержант", "desc": "+2 к урону",
		"fixed_cost": true, "cost_wood": 300.0, "cost_gold": 200.0, "cost_food": 300.0, "research_time": 25.0,
		"bonus_attack": 2.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1b": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Стёганка", "desc": "+2 к броне",
		"fixed_cost": true, "cost_wood": 200.0, "cost_gold": 300.0, "cost_food": 500.0, "research_time": 25.0,
		"bonus_attack": 0.0, "bonus_armor": 2.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1c": {"icon": "icon_heart.png", "prereq": [], "link": [],
		"name": "Закалка", "desc": "+12 к запасу HP",
		"fixed_cost": true, "cost_wood": 300.0, "cost_gold": 300.0, "cost_food": 600.0, "research_time": 25.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 12.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Фаланга — способность-режим (toggle): стена копий 100 % удара, гасит натиск (Unit.spear_wall_strike)
	"1d": {"icon": "icon_tripple_arrows_2.png", "prereq": [], "link": [], "toggle": true,
		"name": "Фаланга", "desc": "Умение строиться фалангой: 100% урона против натиска конницы и крупных целей.",
		"fixed_cost": true, "cost_wood": 1000.0, "cost_gold": 1000.0, "cost_food": 1000.0, "research_time": 25.0, "squad_unlock_cost": 400.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2a": {"icon": "icon_trap_spears.png", "prereq": ["1a"], "link": ["2b"],
		"name": "Длинное древко", "desc": "+2 к урону, +2 к напору",
		"fixed_cost": true, "cost_wood": 700.0, "cost_stone": 300.0, "cost_gold": 500.0, "cost_food": 700.0, "research_time": 40.0,
		"bonus_attack": 2.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 2.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2b": {"icon": "icon_broken_sword.png", "prereq": ["1b"], "link": ["2a", "2c"],
		"name": "Кольчуги", "desc": "+2 к броне, +10 к морали",
		"fixed_cost": true, "cost_wood": 1500.0, "cost_stone": 300.0, "cost_gold": 700.0, "cost_food": 800.0, "research_time": 40.0,
		"bonus_attack": 0.0, "bonus_armor": 2.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 10.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# «+30 % к скорости построения»: ход к месту в строю при смыкании/перестроении (Unit._effective_speed)
	"2c": {"icon": "icon_gold.png", "prereq": ["1c"], "link": ["2b"],
		"name": "Награды за заслуги", "desc": "+20 к запасу HP, +30 % к скорости построения",
		"fixed_cost": true, "cost_wood": 800.0, "cost_stone": 300.0, "cost_gold": 650.0, "cost_food": 900.0, "research_time": 40.0,
		"bonus_reform_speed": 0.3, "bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 20.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Приём копья: ×3 рукопашного по всадникам/тушам/троллям и ×3 удара стены копий (Unit.spear_wall_mult)
	"2d": {"icon": "icon_spear_receive.png", "prereq": ["1d"], "link": [],
		"name": "Приём копья", "desc": "300 % урона по всадникам и крупным целям",
		"fixed_cost": true, "cost_wood": 1200.0, "cost_stone": 1400.0, "cost_gold": 1200.0, "cost_food": 2200.0, "research_time": 40.0,
		"bonus_giant_melee": 2.0, "bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3a": {"icon": "icon_luck_horseshoe.png", "prereq": ["2a"], "link": ["3b"],
		"name": "Лёгкий шаг", "desc": "+0.2 к скорости атаки",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.2, "bonus_spread": 0.0, "bonus_push": 0.8,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3b": {"icon": "icon_fire_hand.png", "prereq": ["2b"], "link": ["3a", "3c"],
		"name": "Огненные жала", "desc": "+2 к урону",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 2.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Последний выживший (ТЗ 28.10.2026, блок 3): механика в Unit._try_last_stand, числа — unit_stats_config.LAST_STAND_*
	"3c": {"icon": "icon_healing_potion.png", "prereq": ["2c"], "link": ["3b"],
		"name": "Последний выживший", "desc": "+16 HP\nЕсли отряд уничтожен, с шансом 40 % уцелеет один солдат, который отступит в крепость и восстановит отряд",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 16.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3d": {"icon": "icon_shield.png", "prereq": ["2d"], "link": [],
		"name": "Тяжёлые латы", "desc": "+5 к броне: копейщик становится тяжёлой пехотой",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 5.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4a": {"icon": "icon_trader.png", "prereq": ["3a"], "link": [],
		"name": "Снабжение", "desc": "+16 к морали",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 16.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4b": {"icon": "icon_might.png", "prereq": ["3b"], "link": [],
		"name": "Боевой клич", "desc": "+0.8 к напору",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.8,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4c": {"icon": "icon_gold.png", "prereq": ["3c"], "link": [],
		"name": "Добыча", "desc": "+20 к запасу HP",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 20.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Натиск Фаланги — способность отряда (двойной ПКМ): серия из 10 тяжёлых ударов, перезарядка −30 % (Spearman.start_phalanx_push, ТЗ 17.11.2026)
	"4d": {"icon": "icon_skull.png", "prereq": ["3d"], "link": [],
		"name": "Натиск Фаланги", "desc": "Серия тяжёлых ударов копьями",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0, "squad_unlock_cost": 1200.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5a": {"icon": "icon_shield.png", "prereq": ["4a"], "link": [],
		"name": "Ветеранский строй", "desc": "+2 к броне",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 0.0, "bonus_armor": 2.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5b": {"icon": "icon_trap_spears.png", "prereq": ["4b"], "link": [],
		"name": "Копьё смерти", "desc": "+2.5 к урону",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 2.5, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5c": {"icon": "icon_dual_sword.png", "prereq": ["4c"], "link": [],
		"name": "Двойной удар", "desc": "+2.5 к урону, +16 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 2.5, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 16.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5d": {"icon": "icon_trap_spikes.png", "prereq": ["4d"], "link": [],
		"name": "Муштра копейщиков", "desc": "+20 к запасу HP",
		"cost_gold": 2400.0, "cost_wood": 2800.0, "cost_stone": 600.0, "research_time": 75.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0,
		"bonus_health": 20.0, "bonus_speed": 0.0, "bonus_range": 0.0,
		"bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0,
		"bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
},
"archer": {
	# Колонки: A — дальность и бронепробитие, B — темп и урон по крупным, C — урон стрелы,
	# D — залп и снайперы. Доли (0.1 = 10 %): bonus_cooldown_pct, bonus_armor_pen,
	# bonus_giant (+0.5 = ×1.5), bonus_snipers (число), bonus_snipe_cd
	"1a": {"icon": "icon_bow.png", "prereq": [], "link": [],
		"name": "Длинная тетива I", "desc": "+2.5 м к дальности (15 → 17.5)",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_range": 2.5,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1b": {"icon": "icon_tripple_arrows_2.png", "prereq": [], "link": [],
		"name": "Быстрая рука I", "desc": "Перезарядка −10 %",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_cooldown_pct": 0.1,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"1c": {"icon": "icon_fire_hand.png", "prereq": [], "link": [],
		"name": "Тугая тетива", "desc": "+1.5 к урону стрелы",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 1.5,
		"bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Залповый огонь — способность-режим (toggle): отряд бьёт разом навесом по области
	"1d": {"icon": "icon_rain_of_arrows.png", "prereq": [], "link": [], "toggle": true, "squad_unlock_cost": 400.0,
		"name": "Залповый огонь", "desc": "Отряд бьёт разом, кучно, навесом; +1 м дальности",
		# toggle_lines — строки плашки режима в HUD, свои у узла
		"toggle_lines": ["Отряд стреляет разом, а не по мере перезарядки",
			"Стрелы ложатся кучно в центр вражеского строя",
			"Выключено — каждый стрелок бьёт сам, с обычным разбросом"],
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_range": 1.0, "bonus_cooldown": 0.12,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2a": {"icon": "icon_bow.png", "prereq": ["1a"], "link": ["2b"],
		"name": "Длинная тетива II", "desc": "+2.5 м к дальности (17.5 → 20)",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_range": 2.5,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2b": {"icon": "icon_tripple_arrows_2.png", "prereq": ["1b"], "link": ["2a", "2c"],
		"name": "Быстрая рука II", "desc": "Перезарядка −20 % всего",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_cooldown_pct": 0.1,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"2c": {"icon": "icon_fire_hand.png", "prereq": ["1c"], "link": ["2b"],
		"name": "Зажигательные", "desc": "+2 к урону стрелы",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 2.0,
		"bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	# Снайперский выстрел: трое стрелков отряда бьют прямой наводкой на 25 м по отступающим и одиночкам
	"2d": {"icon": "icon_crossbow.png", "prereq": ["1d"], "link": [], "squad_unlock_cost": 700.0,
		"name": "Снайперский выстрел", "desc": "3 снайпера в отряде: прямой выстрел на 25 м, насмерть по пехоте",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3a": {"icon": "icon_bow.png", "prereq": ["2a"], "link": ["3b"],
		"name": "Большой лук", "desc": "+5 м к дальности (20 → 25)",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_range": 5.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3b": {"icon": "icon_tripple_arrows_2.png", "prereq": ["2b"], "link": ["3a", "3c"],
		"name": "Быстрая рука III", "desc": "Перезарядка −30 % всего",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_cooldown_pct": 0.1,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3c": {"icon": "icon_fireball.png", "prereq": ["2c"], "link": ["3b"],
		"name": "Огненный залп", "desc": "+2 к урону стрелы",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_attack": 2.0,
		"bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"3d": {"icon": "icon_crossbow.png", "prereq": ["2d"], "link": [], "squad_unlock_cost": 900.0,
		"name": "Частота снайперов", "desc": "Снайперов 3 → 5, их перезарядка −35 %",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_snipers": 2.0, "bonus_snipe_cd": 0.35,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4a": {"icon": "icon_skull.png", "prereq": ["3a"], "link": [],
		"name": "Бронебойные I", "desc": "Стрела игнорирует 25 % брони цели",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_armor_pen": 0.25,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4b": {"icon": "icon_trap.png", "prereq": ["3b"], "link": [],
		"name": "Гроза великанов I", "desc": "Урон ×1.5 по тушам, троллям и коннице",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_giant": 0.5,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4c": {"icon": "icon_fire_hand.png", "prereq": ["3c"], "link": [],
		"name": "Стальные наконечники", "desc": "+2.5 к урону стрелы",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 2.5,
		"bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"4d": {"icon": "icon_drop.png", "prereq": ["3d"], "link": [], "squad_unlock_cost": 1200.0,
		"name": "Школа лучников", "desc": "Найм лучников вдвое быстрее (−50 % времени)",
		"cost_gold": 2400.0, "cost_wood": 2800.0, "cost_stone": 600.0, "research_time": 60.0,
		"bonus_train": 1.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5a": {"icon": "icon_skull.png", "prereq": ["4a"], "link": [],
		"name": "Бронебойные II", "desc": "Стрела игнорирует 50 % брони цели",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_armor_pen": 0.25,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5b": {"icon": "icon_trap.png", "prereq": ["4b"], "link": [],
		"name": "Гроза великанов II", "desc": "Урон ×2.0 по тушам, троллям и коннице",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_giant": 0.5,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5c": {"icon": "icon_gold.png", "prereq": ["4c"], "link": [],
		"name": "Мастер-лучник", "desc": "+2.5 к урону, +16 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 2.5, "bonus_morale": 16.0,
		"bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
	"5d": {"icon": "icon_tripple_arrows_2.png", "prereq": ["4d"], "link": [], "squad_unlock_cost": 1600.0,
		"name": "Стрелы-шипы", "desc": "Пробивает строй",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0},
},
"monk": {
	# Колонки: A — радиус ауры (bonus_heal_radius, м), B — темп и объём лечения (bonus_heal_rate,
	# bonus_heal_amount — доли), C — стойкость, D — платная последовательная ветка
	# (открывается рядом A+B+C и предыдущим узлом D)
	"1a": {"icon": "icon_hand.png", "prereq": [], "link": [],
		"name": "Расширение Ауры I", "desc": "+3 м к радиусу ауры (5 → 8 м)",
		"cost_gold": 100.0, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 15.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 3},
	"1b": {"icon": "icon_fire_hand.png", "prereq": [], "link": [],
		"name": "Быстрое Снадобье I", "desc": "Такт −20 %, +2 HP к исцелению",
		"cost_gold": 100.0, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 15.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.25, "bonus_heal_amount": 0.1, "bonus_heal_radius": 0.0},
	"1c": {"icon": "icon_heart.png", "prereq": [], "link": [],
		"name": "Самохил I", "desc": "Монах лечит себя на 30 % отданного",
		"cost_gold": 100.0, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 15.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"1d": {"icon": "icon_healing_potion.png", "prereq": [], "link": [],
		"name": "Троичный Поток", "desc": "Лечит троих раненых в ауре разом",
		"cost_gold": 150.0, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 20.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"2a": {"icon": "icon_luck_horseshoe.png", "prereq": ["1a"], "link": ["2b"],
		"name": "Расширение Ауры II", "desc": "+4 м к радиусу (8 → 12 м), скан вдвое реже",
		"cost_gold": 215.6, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 30.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 4},
	"2b": {"icon": "icon_might.png", "prereq": ["1b"], "link": ["2a", "2c"],
		"name": "Сила Веры", "desc": "+50 % к исцелению за такт, такт −15 %",
		"cost_gold": 215.6, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 30.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.176, "bonus_heal_amount": 0.5, "bonus_heal_radius": 0.0},
	"2c": {"icon": "icon_trader.png", "prereq": ["1c"], "link": ["2b"],
		"name": "Подвижность", "desc": "+20 % к шагу монаха, −10 % к отбросу",
		"cost_gold": 215.6, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 30.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.2, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"2d": {"icon": "icon_drop.png", "prereq": ["1d"], "link": [],
		"name": "Первое Чудо", "desc": "Воскрешение: раз в 15 с, павший встаёт с 30 % запаса",
		"cost_gold": 301.9, "cost_wood": 0.0, "cost_stone": 0.0, "research_time": 35.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"3a": {"icon": "icon_fireball.png", "prereq": ["2a"], "link": ["3b"],
		"name": "Расширение Ауры III", "desc": "+5 м к радиусу (12 → 17 м)",
		"cost_gold": 507.5, "cost_wood": 50.8, "cost_stone": 0.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 5},
	"3b": {"icon": "icon_rain_of_arrows.png", "prereq": ["2b"], "link": ["3a", "3c"],
		"name": "Концентрированное Благословение", "desc": "+100 % к исцелению за такт",
		"cost_gold": 507.5, "cost_wood": 50.8, "cost_stone": 0.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 1, "bonus_heal_radius": 0.0},
	"3c": {"icon": "icon_shield.png", "prereq": ["2c"], "link": ["3b"],
		"name": "Опека Строя", "desc": "+3 к броне монаха, иммунитет к замедлению",
		"cost_gold": 507.5, "cost_wood": 50.8, "cost_stone": 0.0, "research_time": 45.0,
		"bonus_attack": 0.0, "bonus_armor": 3, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"3d": {"icon": "icon_heart.png", "prereq": ["2d"], "link": [],
		"name": "Опека и Самовоскрешение", "desc": "Лечит ВЕСЬ отряд разом; одно самовоскрешение за бой (50 % запаса)",
		"cost_gold": 710.5, "cost_wood": 81.2, "cost_stone": 0.0, "research_time": 50.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"4a": {"icon": "icon_gold.png", "prereq": ["3a"], "link": [],
		"name": "Расширение Ауры IV", "desc": "+6 м к радиусу",
		"cost_gold": 1235.0, "cost_wood": 0.0, "cost_stone": 185.2, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 6},
	"4b": {"icon": "icon_trap_spears.png", "prereq": ["3b"], "link": ["4c"],
		"name": "Непрерывный Поток", "desc": "Такт лечения 0.3 с — почти непрерывно",
		"cost_gold": 1235.0, "cost_wood": 0.0, "cost_stone": 185.2, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"4c": {"icon": "icon_shield.png", "prereq": ["3c"], "link": ["4b"],
		"name": "Святой Щит", "desc": "Щит на 150 HP, восстанавливается вне боя",
		"cost_gold": 1235.0, "cost_wood": 0.0, "cost_stone": 185.2, "research_time": 60.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"4d": {"icon": "icon_skull.png", "prereq": ["3d"], "link": [],
		"name": "Массовое Воскрешение", "desc": "Поднимает двоих разом каждые 12 с (50 % запаса)",
		"cost_gold": 1729.0, "cost_wood": 0.0, "cost_stone": 247.0, "research_time": 70.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"5a": {"icon": "icon_dual_sword.png", "prereq": ["4a"], "link": [],
		"name": "Глобальный Покров", "desc": "Аура на всю карту",
		"cost_gold": 2880.0, "cost_wood": 0.0, "cost_stone": 432.0, "research_time": 90.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"5b": {"icon": "icon_demon.png", "prereq": ["4b"], "link": [],
		"name": "Абсолютное Целительство", "desc": "Каждый такт восполняет живым 100 % запаса",
		"cost_gold": 2880.0, "cost_wood": 0.0, "cost_stone": 432.0, "research_time": 90.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"5c": {"icon": "icon_broken_sword.png", "prereq": ["4c"], "link": [],
		"name": "Второе Дыхание", "desc": "Смертельный удар оставляет 1 HP и 5 с неуязвимости",
		"cost_gold": 2880.0, "cost_wood": 0.0, "cost_stone": 432.0, "research_time": 90.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
	"5d": {"icon": "icon_fireball.png", "prereq": ["4d"], "link": [],
		"name": "Дух-Спас", "desc": "Пока в отряде жив хоть один — поднимает по 3-4 павших каждые 3 с",
		"cost_gold": 3600.0, "cost_wood": 0.0, "cost_stone": 576.0, "research_time": 90.0,
		"bonus_attack": 0.0, "bonus_armor": 0.0, "bonus_defense": 0.0, "bonus_health": 0.0, "bonus_speed": 0.0, "bonus_range": 0.0, "bonus_cooldown": 0.0, "bonus_spread": 0.0, "bonus_push": 0.0, "bonus_morale": 0.0, "bonus_carry": 0.0, "bonus_gather": 0.0, "bonus_build": 0.0, "bonus_train": 0.0, "bonus_heal_rate": 0.0, "bonus_heal_amount": 0.0, "bonus_heal_radius": 0.0},
},
# ── ДВУРУЧНИК: a — броня/HP, b — урон, c — темп/найм, d — взмах (ТЗ 09.11.2026): колонка D — пассивные особые свойства рода ──
"swordsman": {
	"1a": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Кольчужный ворот", "desc": "+1 к броне",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_armor": 1.0},
	"1b": {"icon": "icon_sword.png", "prereq": [], "link": [],
		"name": "Точильный круг", "desc": "+3 к урону",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 3.0},
	"1c": {"icon": "icon_luck_horseshoe.png", "prereq": [], "link": [],
		"name": "Лёгкая перевязь", "desc": "+0.15 к скорости",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_speed": 0.15},
	# squad_unlock_cost делает узел СПОСОБНОСТЬЮ отряда (как warrior_1d): «Яростная
	# атака» двуручника — Swordsman.start_rage_dash, раздача — GameManager.RAGE_NODES
	"1d": {"icon": "icon_dual_sword.png", "prereq": [], "link": [],
		"name": "Яростная Атака", "desc": "Рывок и серия из восьми стремительных ударов",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0, "squad_unlock_cost": 400.0},
	"2a": {"icon": "icon_hand.png", "prereq": ["1a"], "link": [],
		"name": "Латные наплечи", "desc": "+1 к броне",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_armor": 1.0},
	"2b": {"icon": "icon_sword.png", "prereq": ["1b"], "link": [],
		"name": "Двуручная заточка", "desc": "+3 к урону",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 3.0},
	"2c": {"icon": "icon_might.png", "prereq": ["1c"], "link": [],
		"name": "Фехтовальный двор", "desc": "Найм двуручников быстрее на 15 %",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_train": 0.15},
	"2d": {"icon": "icon_fire_hand.png", "prereq": ["1d"], "link": [],
		"name": "Тяжёлый эфес", "desc": "Удар задевает до 3 целей: цель и двух рядом стоящих (по 35 % урона от цели)",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_sweep_targets": 1.0},
	"3a": {"icon": "icon_heart.png", "prereq": ["2a"], "link": [],
		"name": "Стёганый поддоспешник", "desc": "+40 к запасу HP",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_health": 40.0},
	"3b": {"icon": "icon_broken_sword.png", "prereq": ["2b"], "link": [],
		"name": "Рассекающий клинок", "desc": "Удар игнорирует 15 % брони",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_armor_pen": 0.15},
	"3c": {"icon": "icon_luck_horseshoe.png", "prereq": ["2c"], "link": [],
		"name": "Выучка замаха", "desc": "Перезарядка удара −8 %",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_cooldown_pct": 0.08},
	"3d": {"icon": "icon_dual_sword.png", "prereq": ["2d"], "link": [],
		"name": "Мельница", "desc": "Рядом стоящим +10 % урона (итого 45 % от урона цели)",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_sweep_dmg": 0.1},
	"4a": {"icon": "icon_shield.png", "prereq": ["3a"], "link": [],
		"name": "Готический доспех", "desc": "+2 к броне",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_armor": 2.0},
	"4b": {"icon": "icon_sword.png", "prereq": ["3b"], "link": [],
		"name": "Клинок-фламберг", "desc": "+5 к урону",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 5.0},
	"4c": {"icon": "icon_might.png", "prereq": ["3c"], "link": [],
		"name": "Натиск плечом", "desc": "+0.15 к скорости, +2 к напору",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_speed": 0.15, "bonus_push": 2.0},
	"4d": {"icon": "icon_fire_hand.png", "prereq": ["3d"], "link": [],
		"name": "Сокрушающий замах", "desc": "Рядом стоящим +15 % урона (итого 60 % от урона цели)",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_sweep_dmg": 0.15},
	"5a": {"icon": "icon_heart.png", "prereq": ["4a"], "link": [],
		"name": "Ветераны турниров", "desc": "+60 к запасу HP, +10 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_health": 60.0, "bonus_morale": 10.0},
	"5b": {"icon": "icon_broken_sword.png", "prereq": ["4b"], "link": [],
		"name": "Палаческий удар", "desc": "+4 к урону, ещё 15 % брони долой",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 4.0, "bonus_armor_pen": 0.15},
	"5c": {"icon": "icon_luck_horseshoe.png", "prereq": ["4c"], "link": [],
		"name": "Мастер меча", "desc": "Перезарядка удара ещё −12 %",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_cooldown_pct": 0.12},
	"5d": {"icon": "icon_demon.png", "prereq": ["4d"], "link": [],
		"name": "Вихрь стали", "desc": "Рядом стоящим +15 % урона (итого 75 % от урона цели)",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_sweep_dmg": 0.15},
},
# ── ВСАДНИК: a — броня/HP, b — урон, c — ход/найм/напор, d — таран (ТЗ 09.11.2026): колонка D — пассивные особые свойства рода ──
"horseman": {
	"1a": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Кольчуга всадника", "desc": "+1 к броне",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_armor": 1.0},
	"1b": {"icon": "icon_sword.png", "prereq": [], "link": [],
		"name": "Тяжёлый палаш", "desc": "+3 к урону",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_attack": 3.0},
	"1c": {"icon": "icon_luck_horseshoe.png", "prereq": [], "link": [],
		"name": "Подковы", "desc": "+0.2 к скорости",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_speed": 0.2},
	"1d": {"icon": "icon_trap_spears.png", "prereq": [], "link": [],
		"name": "Копья наперевес", "desc": "Таран с разгона — 300 % урона",
		"cost_gold": 200.0, "cost_wood": 300.0, "cost_stone": 0.0, "research_time": 25.0,
		"bonus_charge": 2.0},
	"2a": {"icon": "icon_heart.png", "prereq": ["1a"], "link": [],
		"name": "Конский доспех", "desc": "+40 к запасу HP",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_health": 40.0},
	"2b": {"icon": "icon_sword.png", "prereq": ["1b"], "link": [],
		"name": "Кавалерийская рубка", "desc": "+3 к урону",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_attack": 3.0},
	"2c": {"icon": "icon_might.png", "prereq": ["1c"], "link": [],
		"name": "Конюшни", "desc": "Найм всадников быстрее на 15 %",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_train": 0.15},
	"2d": {"icon": "icon_trap_spears.png", "prereq": ["1d"], "link": [],
		"name": "Высокое седло", "desc": "Таран ещё +15 %",
		"cost_gold": 345.0, "cost_wood": 474.4, "cost_stone": 129.4, "research_time": 40.0,
		"bonus_charge": 0.15},
	"3a": {"icon": "icon_shield.png", "prereq": ["2a"], "link": [],
		"name": "Латы", "desc": "+2 к броне",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_armor": 2.0},
	"3b": {"icon": "icon_broken_sword.png", "prereq": ["2b"], "link": [],
		"name": "Гранёный клинок", "desc": "Удар игнорирует 15 % брони",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_armor_pen": 0.15},
	"3c": {"icon": "icon_luck_horseshoe.png", "prereq": ["2c"], "link": [],
		"name": "Резвые кони", "desc": "+0.2 к скорости",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_speed": 0.2},
	"3d": {"icon": "icon_trap_spears.png", "prereq": ["2d"], "link": [],
		"name": "Стремена", "desc": "Таран ещё +20 %, +3 к напору",
		"cost_gold": 507.5, "cost_wood": 710.5, "cost_stone": 203.0, "research_time": 45.0,
		"bonus_charge": 0.2, "bonus_push": 3.0},
	"4a": {"icon": "icon_heart.png", "prereq": ["3a"], "link": [],
		"name": "Боевые кони", "desc": "+60 к запасу HP",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_health": 60.0},
	"4b": {"icon": "icon_sword.png", "prereq": ["3b"], "link": [],
		"name": "Меч-бастард", "desc": "+5 к урону",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_attack": 5.0},
	"4c": {"icon": "icon_might.png", "prereq": ["3c"], "link": [],
		"name": "Навал", "desc": "+4 к напору",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_push": 4.0},
	"4d": {"icon": "icon_trap_spears.png", "prereq": ["3d"], "link": [],
		"name": "Клин", "desc": "Таран ещё +20 %",
		"cost_gold": 988.0, "cost_wood": 1235.0, "cost_stone": 370.5, "research_time": 60.0,
		"bonus_charge": 0.2},
	"5a": {"icon": "icon_shield.png", "prereq": ["4a"], "link": [],
		"name": "Рыцарский доспех", "desc": "+2 к броне, +15 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_armor": 2.0, "bonus_morale": 15.0},
	"5b": {"icon": "icon_broken_sword.png", "prereq": ["4b"], "link": [],
		"name": "Рыцарский удар", "desc": "+4 к урону, ещё 15 % брони долой",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_attack": 4.0, "bonus_armor_pen": 0.15},
	"5c": {"icon": "icon_might.png", "prereq": ["4c"], "link": [],
		"name": "Королевский манеж", "desc": "Найм ещё +20 %, +10 к морали",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_train": 0.2, "bonus_morale": 10.0},
	"5d": {"icon": "icon_demon.png", "prereq": ["4d"], "link": [],
		"name": "Сокрушительный таран", "desc": "Таран ещё +30 %",
		"cost_gold": 1440.0, "cost_wood": 1872.0, "cost_stone": 576.0, "research_time": 75.0,
		"bonus_charge": 0.3},
},
# ── КАТАПУЛЬТА: a — живучесть, b — ядро/осада, c — перезарядка/дальность, d — площадь (ТЗ 09.11.2026): колонка D — пассивные особые свойства рода ──
"catapult": {
	"1a": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Окованная рама", "desc": "+1 к броне",
		"cost_gold": 200.0, "cost_wood": 240.0, "cost_stone": 60.0, "research_time": 25.0,
		"bonus_armor": 1.0},
	"1b": {"icon": "icon_hammer.png", "prereq": [], "link": [],
		"name": "Тёсаные ядра", "desc": "+8 к урону ядра",
		"cost_gold": 200.0, "cost_wood": 240.0, "cost_stone": 60.0, "research_time": 25.0,
		"bonus_attack": 8.0},
	"1c": {"icon": "icon_trap.png", "prereq": [], "link": [],
		"name": "Храповик ворота", "desc": "Перезарядка −10 %",
		"cost_gold": 200.0, "cost_wood": 240.0, "cost_stone": 60.0, "research_time": 25.0,
		"bonus_cooldown_pct": 0.1},
	"1d": {"icon": "icon_fireball.png", "prereq": [], "link": [],
		"name": "Связки камней", "desc": "Радиус удара +0.6 м",
		"cost_gold": 200.0, "cost_wood": 240.0, "cost_stone": 60.0, "research_time": 25.0,
		"bonus_splash_radius": 0.6},
	"2a": {"icon": "icon_heart.png", "prereq": ["1a"], "link": [],
		"name": "Дубовый лафет", "desc": "+80 к запасу HP",
		"cost_gold": 345.0, "cost_wood": 379.5, "cost_stone": 161.8, "research_time": 40.0,
		"bonus_health": 80.0},
	"2b": {"icon": "icon_hammer.png", "prereq": ["1b"], "link": [],
		"name": "Тяжёлые ядра", "desc": "+8 к урону ядра",
		"cost_gold": 345.0, "cost_wood": 379.5, "cost_stone": 161.8, "research_time": 40.0,
		"bonus_attack": 8.0},
	"2c": {"icon": "icon_might.png", "prereq": ["1c"], "link": [],
		"name": "Осадная мастерская", "desc": "Найм катапульт быстрее на 15 %",
		"cost_gold": 345.0, "cost_wood": 379.5, "cost_stone": 161.8, "research_time": 40.0,
		"bonus_train": 0.15},
	"2d": {"icon": "icon_fireball.png", "prereq": ["1d"], "link": [],
		"name": "Щебень", "desc": "Радиус удара ещё +0.6 м",
		"cost_gold": 345.0, "cost_wood": 379.5, "cost_stone": 161.8, "research_time": 40.0,
		"bonus_splash_radius": 0.6},
	"3a": {"icon": "icon_shield.png", "prereq": ["2a"], "link": [],
		"name": "Щиты расчёта", "desc": "+2 к броне",
		"cost_gold": 507.5, "cost_wood": 568.4, "cost_stone": 253.8, "research_time": 45.0,
		"bonus_armor": 2.0},
	"3b": {"icon": "icon_skull.png", "prereq": ["2b"], "link": [],
		"name": "Стенобитные ядра", "desc": "По постройкам ×5 вместо ×4",
		"cost_gold": 507.5, "cost_wood": 568.4, "cost_stone": 253.8, "research_time": 45.0,
		"bonus_siege": 1.0},
	"3c": {"icon": "icon_trap.png", "prereq": ["2c"], "link": [],
		"name": "Слаженный расчёт", "desc": "Перезарядка ещё −10 %",
		"cost_gold": 507.5, "cost_wood": 568.4, "cost_stone": 253.8, "research_time": 45.0,
		"bonus_cooldown_pct": 0.1},
	"3d": {"icon": "icon_luck_horseshoe.png", "prereq": ["2d"], "link": [],
		"name": "Колёса на оси", "desc": "+0.3 к скорости",
		"cost_gold": 507.5, "cost_wood": 568.4, "cost_stone": 253.8, "research_time": 45.0,
		"bonus_speed": 0.3},
	"4a": {"icon": "icon_heart.png", "prereq": ["3a"], "link": [],
		"name": "Железные скрепы", "desc": "+120 к запасу HP",
		"cost_gold": 988.0, "cost_wood": 988.0, "cost_stone": 463.1, "research_time": 60.0,
		"bonus_health": 120.0},
	"4b": {"icon": "icon_hammer.png", "prereq": ["3b"], "link": [],
		"name": "Гранитные ядра", "desc": "+12 к урону ядра",
		"cost_gold": 988.0, "cost_wood": 988.0, "cost_stone": 463.1, "research_time": 60.0,
		"bonus_attack": 12.0},
	"4c": {"icon": "icon_crossbow.png", "prereq": ["3c"], "link": [],
		"name": "Длинное плечо", "desc": "+2 м к дальности",
		"cost_gold": 988.0, "cost_wood": 988.0, "cost_stone": 463.1, "research_time": 60.0,
		"bonus_range": 2.0},
	"4d": {"icon": "icon_fireball.png", "prereq": ["3d"], "link": [],
		"name": "Глиняные горшки", "desc": "Радиус удара ещё +0.8 м",
		"cost_gold": 988.0, "cost_wood": 988.0, "cost_stone": 463.1, "research_time": 60.0,
		"bonus_splash_radius": 0.8},
	"5a": {"icon": "icon_shield.png", "prereq": ["4a"], "link": [],
		"name": "Осадный навес", "desc": "+2 к броне, +15 к морали",
		"cost_gold": 1440.0, "cost_wood": 1497.6, "cost_stone": 720.0, "research_time": 75.0,
		"bonus_armor": 2.0, "bonus_morale": 15.0},
	"5b": {"icon": "icon_skull.png", "prereq": ["4b"], "link": [],
		"name": "Крушитель стен", "desc": "По постройкам ещё +1.5 (до ×6.5)",
		"cost_gold": 1440.0, "cost_wood": 1497.6, "cost_stone": 720.0, "research_time": 75.0,
		"bonus_siege": 1.5},
	"5c": {"icon": "icon_crossbow.png", "prereq": ["4c"], "link": [],
		"name": "Противовес", "desc": "+2 м к дальности, перезарядка ещё −10 %",
		"cost_gold": 1440.0, "cost_wood": 1497.6, "cost_stone": 720.0, "research_time": 75.0,
		"bonus_range": 2.0, "bonus_cooldown_pct": 0.1},
	"5d": {"icon": "icon_demon.png", "prereq": ["4d"], "link": [],
		"name": "Огненный град", "desc": "Радиус удара ещё +0.8 м, +10 к урону",
		"cost_gold": 1440.0, "cost_wood": 1497.6, "cost_stone": 720.0, "research_time": 75.0,
		"bonus_splash_radius": 0.8, "bonus_attack": 10.0},
},
## ── ВКЛАДКА «БАШНИ» (ТЗ 04.12.2026, ручка forge_tower_tab) ──────────────────
## Узлы без bonus_*: действие читает scripts/defense/TowerTech.gd по факту изучения
## (GameManager.is_researched). В UNIT_TABS вкладки нет — её добавляет visible_tabs()
## под ручкой; пустые ячейки (ряды 4–5, колонка D) в древо не попадают (tree)
"tower": {
	"1a": {"icon": "icon_shield.png", "prereq": [], "link": [],
		"name": "Каменная кладка", "desc": "Запас башен +15 %",
		"cost_gold": 150.0, "cost_wood": 200.0, "cost_stone": 260.0, "research_time": 25.0},
	"1b": {"icon": "icon_crossbow.png", "prereq": [], "link": [],
		"name": "Тяжёлые болты", "desc": "Урон баллисты +1 ступень",
		"cost_gold": 200.0, "cost_wood": 240.0, "cost_stone": 120.0, "research_time": 25.0},
	"1c": {"icon": "icon_hammer.png", "prereq": [], "link": [],
		"name": "Бойницы", "desc": "Урон стрелков на крышах башен и крепости +10 %",
		"cost_gold": 180.0, "cost_wood": 220.0, "cost_stone": 140.0, "research_time": 25.0},
	"2a": {"icon": "icon_heart.png", "prereq": ["1a"], "link": [],
		"name": "Каменщики", "desc": "Постройки чинятся сами быстрее: башни 0.4 % в секунду, прочие 0.15 %",
		"cost_gold": 300.0, "cost_wood": 300.0, "cost_stone": 380.0, "research_time": 40.0},
	"2b": {"icon": "icon_trap.png", "prereq": ["1b"], "link": [],
		"name": "Ворот с собачкой", "desc": "Перезарядка баллисты −15 %",
		"cost_gold": 320.0, "cost_wood": 340.0, "cost_stone": 200.0, "research_time": 40.0},
	"2c": {"icon": "icon_might.png", "prereq": ["1c"], "link": [],
		"name": "Дозорные", "desc": "Дальность огня с крыш башен и крепости +10 %",
		"cost_gold": 300.0, "cost_wood": 320.0, "cost_stone": 220.0, "research_time": 40.0},
	"3a": {"icon": "icon_fireball.png", "prereq": ["2c"], "link": [],
		"name": "Огненные стрелы", "desc": "Урон стрелков на крышах +25 %",
		"cost_gold": 480.0, "cost_wood": 520.0, "cost_stone": 300.0, "research_time": 45.0},
	"3b": {"icon": "icon_skull.png", "prereq": ["2b"], "link": [],
		"name": "Двойной заряд", "desc": "Баллиста бьёт двумя болтами по двум целям",
		"cost_gold": 500.0, "cost_wood": 520.0, "cost_stone": 320.0, "research_time": 45.0},
	"3c": {"icon": "icon_shield.png", "prereq": ["2a"], "link": [],
		"name": "Цитадель", "desc": "Запас башен ещё +15 %",
		"cost_gold": 450.0, "cost_wood": 480.0, "cost_stone": 600.0, "research_time": 45.0},
	# IV ступень (ТЗ 07.12.2026 вечер, п. 10): ремонт всех построек
	"4a": {"icon": "icon_hammer.png", "prereq": ["3c"], "link": [],
		"name": "Ремонтные артели", "desc": "Постройки чинятся сами вдвое быстрее: башни 0.6 % в секунду, прочие 0.3 %",
		"cost_gold": 650.0, "cost_wood": 700.0, "cost_stone": 700.0, "research_time": 55.0},
	"4b": {"icon": "icon_heart.png", "prereq": ["3c"], "link": [],
		"name": "Строительные леса", "desc": "Починка начинается через 4 с после удара вместо 8",
		"cost_gold": 600.0, "cost_wood": 800.0, "cost_stone": 500.0, "research_time": 55.0},
	"4c": {"icon": "icon_might.png", "prereq": ["3a"], "link": [],
		"name": "Смена караула", "desc": "Павшие лучники на крышах возвращаются вдвое быстрее",
		"cost_gold": 600.0, "cost_wood": 600.0, "cost_stone": 400.0, "research_time": 55.0},
},
}

## ── СБОРКА ДЕРЕВА ──

## Кэш собранных деревьев: тип → Array узлов в порядке 1a,1b,1c,1d,2a,…
static var _tree_cache: Dictionary = {}
## id узла → готовый узел, для быстрого поиска из GameManager
static var _node_cache: Dictionary = {}
## Положение ручки стока, под которое собран кэш (−1 — не собран): переключили — кэш пересобирается
static var _cache_sink: int = -1
## Род войск → узел способности-режима ({} — нет), см. toggle_ability_of
static var _toggle_cache: Dictionary = {}

## Диагонали по меткам владельца (ТЗ 24.11.2026): ячейка → ячейки ряда выше,
## из которых она открывается наискось (ромб B2 → A3/C3 → B4)
const MARKED_DIAGS := {"3a": ["2b"], "3c": ["2b"], "4b": ["3a", "3c"]}

static func _sync_cache() -> void:
	var s: int = (1 if _Opt.forge_endgame_sink else 0) + (2 if _Opt.forge_links_all else 0) \
		+ (4 if _Opt.forge_links_trim else 0) + (8 if _Opt.forge_links_marked else 0)
	if s != _cache_sink:
		_tree_cache.clear()
		_node_cache.clear()
		_toggle_cache.clear()
		_cache_sink = s

## Полный id узла по типу войск и ячейке: ("warrior", "3b") → "warrior_3b"
static func node_id(unit_id: String, cell: String) -> String:
	return "%s_%s" % [unit_id, cell]

## Ячейки в порядке чтения сетки: 1a,1b,1c,1d,2a,…,5d
static func cells() -> Array:
	var out: Array = []
	for r in range(1, ROWS + 1):
		for c in COLS:
			out.append("%d%s" % [r, String(c)])
	return out

## Три ячейки характеристик того же ряда, что и данная ячейка колонки D.
static func ability_row_cells(cell: String) -> Array:
	if cell.length() < 2 or not cell.ends_with(ABILITY_COL):
		return []
	var row: String = cell.substr(0, cell.length() - 1)
	var out: Array = []
	for c in COLS:
		var col: String = String(c)
		if col != ABILITY_COL:
			out.append(row + col)
	return out

static func tree(unit_id: String) -> Array:
	_sync_cache()
	if _tree_cache.has(unit_id):
		return _tree_cache[unit_id]
	var per_unit: Dictionary = UNITS.get(unit_id, {})
	var out: Array = []
	for c in cells():
		var cell: String = String(c)
		var data: Dictionary = per_unit.get(cell, {})
		# Вкладка «Башни» заполнена не целиком — пустых ячеек в древе нет
		if data.is_empty() and unit_id == "tower":
			continue
		var node: Dictionary = data.duplicate()
		node["id"]       = node_id(unit_id, cell)
		node["cell"]     = cell
		node["row"]      = int(cell.substr(0, cell.length() - 1))
		var rk: float = row_cost_mult(int(node["row"]))
		# Итоговая цена от владельца (fixed_cost): ни множителей ряда, ни стока, ни доли еды
		if bool(node.get("fixed_cost", false)):
			var core_f: Dictionary = {}
			for ckf in _COST_KEYS:
				if node.has(ckf):
					core_f[ckf] = float(node[ckf])
			node["core_cost"] = core_f
			rk = 1.0
		if rk != 1.0:
			for ck in _COST_KEYS:
				if node.has(ck):
					node[ck] = round(float(node[ck]) * rk)
		if (node.has("cost_gold") or node.has("cost_wood")) and not bool(node.get("fixed_cost", false)):
			var other: float = float(node.get("cost_wood", 0.0)) + float(node.get("cost_gold", 0.0)) \
				+ float(node.get("cost_stone", 0.0))
			node["cost_food"] = maxf(float(node.get("cost_food", 0.0)), round(other * FORGE_FOOD_SHARE))
			# Ядро цены (без стока) — для модели партии: бригада считается под ядро, сток — под излишек
			var core: Dictionary = {}
			for ck2 in _COST_KEYS:
				if node.has(ck2):
					core[ck2] = round(float(node[ck2]) * FORGE_PRICE_MULT)
					node[ck2] = round(float(node[ck2]) * FORGE_PRICE_MULT * sink_mult(int(node["row"]), String(ck2)))
			node["core_cost"] = core
		node["research_time"] = minf(float(node.get("research_time", 0.0)), RESEARCH_TIME_MAX)
		node["col"]      = cell.substr(cell.length() - 1, 1)
		node["unit"]     = unit_id
		node["icon"]     = String(data.get("icon", ""))
		node["applies_to"] = tab_applies_to(unit_id)
		# Зависимости — полными id, чтобы GameManager не знал про ячейки
		var reqs: Array = []
		for p in data.get("prereq", []):
			reqs.append(node_id(unit_id, String(p)))
		node["prerequisites"] = reqs
		# горизонтальные стрелки: ячейками (link) и полными id (link_ids)
		var links: Array = []
		var link_ids: Array = []
		for l in data.get("link", []):
			links.append(String(l))
			link_ids.append(node_id(unit_id, String(l)))
		# ── СВЯЗИ ВБОК ВО ВСЕХ ВЕТКАХ (ТЗ 14.11.2026, п. 4, ручка forge_links_all):
		# в рядах 2-5 колонки A-B-C связаны горизонталью (как у копейщика) и
		# ДИАГОНАЛЬЮ из соседней колонки ряда выше — узел открывается сверху,
		# сбоку или наискось. Колонка D по-прежнему открывается рядом целиком
		var diag_ids: Array = []
		var col_i: int = COLS.find(cell.substr(cell.length() - 1, 1))
		var row_i: int = int(cell.substr(0, cell.length() - 1))
		# ── СВЯЗИ СТРОГО ПО ЗЕЛЁНЫМ МЕТКАМ ВЛАДЕЛЬЦА (ТЗ 24.11.2026, скриншот
		# 142415, ручка forge_links_marked): связки ↔ A-B и B-C в рядах 1-4
		# (в ряду 5 — нет), диагонали только «ромбом» — B2 → A3, B2 → C3,
		# A3 → B4, C3 → B4; C → D во всех рядах (row_gate, рисует forge_arrow_heads)
		if _Opt.forge_links_marked and col_i >= 0 and col_i <= 2 \
				and not per_unit.is_empty():
			if row_i <= ROWS - 1:
				for dc in [-1, 1]:
					var mj: int = col_i + dc
					if mj < 0 or mj > 2:
						continue
					var mside: String = "%d%s" % [row_i, String(COLS[mj])]
					if not (mside in links):
						links.append(mside)
						link_ids.append(node_id(unit_id, mside))
			for dsrc in MARKED_DIAGS.get("%d%s" % [row_i, String(COLS[col_i])], []):
				diag_ids.append(node_id(unit_id, String(dsrc)))
		elif _Opt.forge_links_all and col_i >= 0 and col_i <= 2 and row_i >= 2 \
				and not per_unit.is_empty():
			for dc in [-1, 1]:
				var nj: int = col_i + dc
				if nj < 0 or nj > 2:
					continue
				var side: String = "%d%s" % [row_i, String(COLS[nj])]
				if not (side in links):
					links.append(side)
					link_ids.append(node_id(unit_id, side))
				if not _Opt.forge_links_trim:
					diag_ids.append(node_id(unit_id, "%d%s" % [row_i - 1, String(COLS[nj])]))
		# ── БЕЗ ДИАГОНАЛЕЙ И БЕЗ СВЯЗОК В ДВУХ НИЖНИХ РЯДАХ (ТЗ 21.11.2026,
		# ручка forge_links_trim): нижние ряды открываются только сверху
		if _Opt.forge_links_trim and not _Opt.forge_links_marked and row_i >= ROWS - 1:
			links = []
			link_ids = []
		node["link"] = links
		node["link_ids"] = link_ids
		node["diag_ids"] = diag_ids
		if node["col"] == ABILITY_COL:
			if float(data.get("squad_unlock_cost", 0.0)) > 0.0:
				node["is_unit_ability"] = true
			var gate: Array = []
			for g in ability_row_cells(cell):
				gate.append(node_id(unit_id, String(g)))
			node["row_gate"] = gate
		out.append(node)
		_node_cache[String(node["id"])] = node
	_tree_cache[unit_id] = out
	return out

static func get_node(id: String) -> Dictionary:
	_sync_cache()
	if _node_cache.has(id):
		return _node_cache[id]
	var sep: int = id.rfind("_")
	if sep <= 0:
		return {}
	var unit_id: String = id.substr(0, sep)
	if not UNITS.has(unit_id):
		return {}
	tree(unit_id)               # собирает и наполняет _node_cache
	return _node_cache.get(id, {})

## Все узлы всех вкладок (для стендов и общих проверок)
static func all_nodes() -> Array:
	var out: Array = []
	for u in UNIT_TABS:
		out.append_array(tree(String(u)))
	return out

## Способности колонки D для данного типа войск — то, что отряд может докупить
static func ability_nodes(unit_id: String) -> Array:
	var out: Array = []
	for n in tree(unit_id):
		var d: Dictionary = n
		if bool(d.get("is_unit_ability", false)):
			out.append(d)
	return out

## Доплата золотом за способность конкретному отряду; сейчас 0 — второй оплаты нет
static func squad_unlock_cost(_node: Dictionary) -> float:
	return 0.0

## СПОСОБНОСТЬ-РЕЖИМ: куплена — и дальше её включает и выключает игрок.
static func is_toggle_ability(node: Dictionary) -> bool:
	return bool(node.get("toggle", false))

## Первая купленная способность-режим этого рода войск, или {} — таких нет.
static func toggle_ability_of(unit_id: String) -> Dictionary:
	# ── ОТВЕТ ИЗ ПАМЯТИ (05.11.2026, зонд qa_frame_split) ────────────────────
	# Зовётся из squad_volley_mode — на стрелка в такте боя и на каждого из
	# сотни стрелков крыш в каждом кадре; обход двадцати узлов с новым
	# массивом ability_nodes стоил ~2 мкс на вызов. Древо — константа
	# (меняется только ручкой стока, и тогда _sync_cache сбрасывает и эту
	# память). Узел — та же ссылка из _tree_cache, что и прежде; «нет
	# режима» — по-прежнему новый пустой словарь, общий отдавать нельзя
	_sync_cache()
	var got: Variant = _toggle_cache.get(unit_id)
	if got == null:
		got = {}
		for n in ability_nodes(unit_id):
			var d: Dictionary = n
			if is_toggle_ability(d):
				got = d
				break
		_toggle_cache[unit_id] = got
	var gd: Dictionary = got
	return gd if not gd.is_empty() else {}

# ── ВИД УЗЛА ДЛЯ HUD ──
const _BONUS_VIEW := {
	"bonus_attack": "attack", "bonus_armor": "armor", "bonus_health": "health",
	"bonus_speed": "speed", "bonus_push": "push", "bonus_morale": "morale",
	"bonus_gather": "gather", "bonus_carry": "carry",
}
const _COST_VIEW := {"cost_gold": "gold", "cost_wood": "wood", "cost_stone": "stone"}

static func node_view(id: String) -> Dictionary:
	var n: Dictionary = get_node(id)
	if n.is_empty():
		return {}
	var cost: Dictionary = {}
	for k in _COST_VIEW:
		var cv: float = float(n.get(k, 0.0))
		if cv > 0.0:
			cost[String(_COST_VIEW[k])] = cv
	var bonus: Dictionary = {}
	for b in _BONUS_VIEW:
		var bv: float = float(n.get(b, 0.0))
		if bv != 0.0:
			bonus[String(_BONUS_VIEW[b])] = bv
	return {
		"id":            String(n.get("id", id)),
		"unit_id":       String(n.get("unit", "")),
		"cell":          String(n.get("cell", "")),
		"title":         String(n.get("name", id)),
		"description":   String(n.get("desc", "")),
		"icon":          _UCfgRef().smith_icon_path(String(n.get("icon", ""))),
		"cost":          cost,
		"research_time": float(n.get("research_time", 0.0)),
		"prerequisites": (n.get("prerequisites", []) as Array).duplicate(),
		"links":         (n.get("link_ids", []) as Array).duplicate(),
		"stat_bonus":    bonus,
		"is_unit_ability":   bool(n.get("is_unit_ability", false)),
		"squad_unlock_cost": squad_unlock_cost(n),
	}

## Всё древо одной вкладки в развёрнутом виде — для стендов и внешних читателей
static func tree_view(unit_id: String) -> Array:
	var out: Array = []
	for n in tree(unit_id):
		out.append(node_view(String((n as Dictionary).get("id", ""))))
	return out

static func _UCfgRef():
	return load("res://scripts/unit_stats_config.gd")
