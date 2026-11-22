## БАЗОВЫЙ КЛАСС ПОСТРОЕНИЙ ("Combined Arms" и будущие типы стройов).
##
## Сейчас отвечает ровно за одну задачу — разложить смешанное по типам войск
## выделение на ЭШЕЛОНЫ (ranks), а не заставлять SelectionManager решать это
## инлайн. Раскладка бойцов ВНУТРИ эшелона (шеренги/ряды по отрядам) остаётся
## за SelectionManager._block_formation_slots — он уже умеет секции по отрядам
## и его незачем дублировать здесь.
##
## Файл НАМЕРЕННО без class_name (как ConstructionSite.gd/FormationPreview.gd):
## подключается через preload()/load(), поэтому не зависит от того, попала ли
## новая запись в global_script_class_cache.cfg.
##
## РАСШИРЕНИЕ: новый тип строя добавляется новой static-функцией здесь и одной
## веткой выбора на стороне вызывающего кода — сам класс ничего не хранит и не
## обращается к сцене, поэтому тестировать его можно без запуска игры.

## Порядок эшелонов "спереди назад" (вдоль направления атаки):
## копейщики держат фронт, лучники бьют из-за их спин, тяжёлая пехота — резерв.
## Типы, которых здесь нет (рабочие и т.п.), уходят одним общим эшелоном в тыл
const RANK_ORDER := ["spearman", "archer", "warrior"]
## ── АВАНГАРД ПО КРУГУ (клавиша [3] при растяге ПКМ, спринт 19) ──────────────
## Три порядка по тому, кто впереди: копейщики (по умолчанию) → мечники →
## лучники. Монахи и прочие — по-прежнему последним общим эшелоном
## (см. group_by_rank). Прежний инвертор из двух состояний (спринт 17) снят
## Новые рода (ТЗ 09.11.2026) — за тремя основными в каждом режиме: двуручники,
## затем конница, катапульты замыкают (орудие не идёт впереди пехоты)
const RANK_TAIL := ["swordsman", "horseman", "catapult"]
const RANK_ORDERS := [
	["spearman", "archer", "warrior", "swordsman", "horseman", "catapult"],   # 0: копейщики впереди
	["warrior", "archer", "spearman", "swordsman", "horseman", "catapult"],   # 1: мечники впереди
	["archer", "spearman", "warrior", "swordsman", "horseman", "catapult"],   # 2: лучники впереди
	["spearman", "warrior", "swordsman", "archer", "horseman", "catapult"],   # 3: глубокая фаланга
	["swordsman", "warrior", "spearman", "archer", "horseman", "catapult"],   # 4: таранный кулак
	["spearman", "archer", "warrior", "swordsman", "catapult", "horseman"],   # 5: конница на флангах
]
## ── ШЕСТЬ РАССТАНОВОК ПО КРУГУ, КЛАВИША [3] (ТЗ 18.11.2026, ночь) ──────────
## Номер расстановки — тот же formation_front: порядок эшелонов из RANK_ORDERS,
## deep — геометрия (широкий фронт [1] / глубокий [2]) ставится вместе с ней,
## flanks — конница не эшелоном, а двумя крыльями по краям фронта
const CAVALRY := ["horseman", "goblin_rider"]
const PRESETS := [
	{"name": "Классика", "desc": "копейщики, лучники, мечники · широкий фронт", "deep": false, "flanks": false},
	{"name": "Щиты вперёд", "desc": "мечники, лучники, копейщики · широкий фронт", "deep": false, "flanks": false},
	{"name": "Стрелковая завеса", "desc": "лучники, копейщики, мечники · широкий фронт", "deep": false, "flanks": false},
	{"name": "Глубокая фаланга", "desc": "копейщики, мечники, лучники в тылу · глубокий строй", "deep": true, "flanks": false},
	{"name": "Таранный кулак", "desc": "двуручники и мечники, копья, лучники · глубокий строй", "deep": true, "flanks": false},
	{"name": "Конница на флангах", "desc": "копейщики, лучники, мечники · всадники по краям", "deep": false, "flanks": true},
]

static func preset(front: int) -> Dictionary:
	return PRESETS[posmod(front, PRESETS.size())]

static func preset_flanks(front: int) -> bool:
	return bool(preset(front)["flanks"])

static func rank_order(front: int = 0) -> Array:
	return RANK_ORDERS[posmod(front, RANK_ORDERS.size())]

## Кто впереди при данном режиме (для интерфейса и стендов)
static func front_type(front: int) -> String:
	return String(rank_order(front)[0])

## Тип бойца для целей построения. squad_id не нужен — stat_id боец несёт
## сам по себе (см. Unit.gd), поэтому раскладка работает и для бойцов вне
## отряда
static func unit_type(u) -> String:
	if u == null or not is_instance_valid(u) or not (u is Unit):
		return ""
	return String((u as Unit).stat_id)

## Выделение содержит больше одного типа войск?
static func is_mixed(movable: Array) -> bool:
	var seen: Dictionary = {}
	for u in movable:
		seen[unit_type(u)] = true
		if seen.size() > 1:
			return true
	return false

## Разбить выделение на эшелоны в порядке RANK_ORDER (+ общий "прочие" эшелон
## последним). Порядок бойцов ВНУТРИ эшелона — порядок появления в movable,
## что совпадает с порядком отрядов в выделении (симметрично _split_into_blocks)
static func group_by_rank(movable: Array, front: int = 0) -> Array:
	var order: Array = rank_order(front)
	var buckets: Dictionary = {}
	var other: Array = []
	for u in movable:
		var t := unit_type(u)
		if t in order:
			if not buckets.has(t):
				buckets[t] = []
			(buckets[t] as Array).append(u)
		else:
			other.append(u)
	var out: Array = []
	for t in order:
		if buckets.has(t):
			out.append(buckets[t])
	if not other.is_empty():
		out.append(other)
	return out
