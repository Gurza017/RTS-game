extends RefCounted
class_name Constants
## Общие константы: слои пикинга, фракции и их группы узлов, ресурсы.
## Заметки — docs/config_notes/Constants.md

## ── СЛОИ ПИКИНГА ──
const LAYER_GROUND    = 1
const LAYER_UNITS     = 2
const LAYER_BUILDINGS = 4
const LAYER_RESOURCES = 8
## Руины — свой слой: ловят ПКМ «отстроить», но не выделяются и не перехватывают луч поиска зданий
const LAYER_RUINS     = 16

## ── ФРАКЦИИ ──
const FACTION_PLAYER = 0
const FACTION_ENEMY  = 1
## Третья сторона, враждебная всем; в условии победы не участвует
const FACTION_GOBLIN = 2
## Ничейные постройки (рудник до захвата): строк ядра не имеют
const FACTION_NEUTRAL = 3
## ── СТОРОНЫ СЛОТОВ 3–4 ЛОББИ (ТЗ 05.12.2026, ручка perf_config.lobby_slots) ──
## Второй Игрок (сетевой клиент) и второй/третий Компьютер — отдельные
## фракции. Номера ПОСЛЕ нейтралов: 3 уже занят ничейными рудниками, и
## переставлять его значило бы трогать сейвы и ядро
const FACTION_SIDE3 = 4
const FACTION_SIDE4 = 5
## Число сторон партии: 3 (как было) или 6, когда лобби заводит стороны 4–5.
## Обход «всех сторон» — battle_factions(): в 0..FACTION_COUNT-1 при шести
## попадает и нейтрал 3. Ставит configure_sides ДО посадки мира (Main._ready)
const FACTION_COUNT_CLASSIC := 3
const FACTION_COUNT_SIDES := 6
static var FACTION_COUNT: int = FACTION_COUNT_CLASSIC
## Стороны 4–5, заведённые лобби (пусто — классика)
static var extra_sides: Array = []
## Стороны под Компьютером (EnemyAI): красный и Компьютеры слотов 3–4
static var ai_sides: Array = [FACTION_ENEMY]
## «Людские» стороны (игрок, красный, стороны слотов): цели орды, рудники
static var _human: Array = [FACTION_PLAYER, FACTION_ENEMY]
## Все боевые стороны без нейтрала
static var _battle: Array = [FACTION_PLAYER, FACTION_ENEMY, FACTION_GOBLIN]

## Завести стороны слотов. extra — фракции 4/5, ai — те из 1/4/5, что под
## Компьютером. Без лобби зовётся с пустыми — возврат к классике
static func configure_sides(extra: Array, ai: Array) -> void:
	extra_sides = extra.duplicate()
	ai_sides = ai.duplicate()
	FACTION_COUNT = FACTION_COUNT_SIDES if not extra_sides.is_empty() else FACTION_COUNT_CLASSIC
	_human = [FACTION_PLAYER, FACTION_ENEMY] + extra_sides
	_battle = [FACTION_PLAYER, FACTION_ENEMY, FACTION_GOBLIN] + extra_sides
	_ally_mask = 0
	alliances_on = false
	_enemy_bld_groups.clear()

## Людские стороны (только читать: общий массив)
static func human_sides() -> Array:
	return _human

## Боевые стороны партии без нейтрала (только читать)
static func battle_factions() -> Array:
	return _battle

static func is_ai_side(f: int) -> bool:
	return f == FACTION_ENEMY or (not extra_sides.is_empty() and ai_sides.has(f))

static func is_human_side(f: int) -> bool:
	return f == FACTION_PLAYER or f == FACTION_ENEMY or extra_sides.has(f)

## Группы узлов по фракциям — единственное место, где номер сопоставлен имени
const UNIT_GROUPS := {
	FACTION_PLAYER: "player_units",
	FACTION_ENEMY:  "enemy_units",
	FACTION_GOBLIN: "goblin_units",
	FACTION_NEUTRAL: "neutral_units",
	FACTION_SIDE3: "side3_units",
	FACTION_SIDE4: "side4_units",
}
const BUILDING_GROUPS := {
	FACTION_PLAYER: "player_buildings",
	FACTION_ENEMY:  "enemy_buildings",
	FACTION_GOBLIN: "goblin_buildings",
	FACTION_NEUTRAL: "neutral_buildings",
	FACTION_SIDE3: "side3_buildings",
	FACTION_SIDE4: "side4_buildings",
}

static func unit_group(faction: int) -> String:
	return String(UNIT_GROUPS.get(faction, "enemy_units"))

static func building_group(faction: int) -> String:
	return String(BUILDING_GROUPS.get(faction, "enemy_buildings"))

## ── СОЮЗЫ СТОРОН (ТЗ 03.12.2026, каркас лобби, ручка lobby_alliances) ──
## Матрица союзов партии битами (a * FACTION_COUNT + b). Пусто — как прежде:
## враг любая другая фракция. Ставит GameManager.apply_lobby_alliances на
## старте партии (он же передаёт пары в ядро армии); союзник выпадает из
## «чужих фракций» и «чужих зданий» ниже
static var _ally_mask: int = 0
static var alliances_on: bool = false

static func allied(a: int, b: int) -> bool:
	if a == b:
		return true
	if not alliances_on or a < 0 or b < 0 or a >= FACTION_COUNT or b >= FACTION_COUNT:
		return false
	return (_ally_mask >> (a * FACTION_COUNT + b)) & 1 == 1

static func set_allied(a: int, b: int, on: bool) -> void:
	if a == b or a < 0 or b < 0 or a >= FACTION_COUNT or b >= FACTION_COUNT:
		return
	var bits: int = (1 << (a * FACTION_COUNT + b)) | (1 << (b * FACTION_COUNT + a))
	_ally_mask = (_ally_mask | bits) if on else (_ally_mask & ~bits)
	alliances_on = _ally_mask != 0
	_enemy_bld_groups.clear()

static func clear_alliances() -> void:
	_ally_mask = 0
	alliances_on = false
	_enemy_bld_groups.clear()

## Все фракции, кроме своей (и союзных — при включённых союзах)
static func other_factions(faction: int) -> Array:
	var out: Array = []
	for f in _battle:
		if f != faction and not (alliances_on and allied(faction, int(f))):
			out.append(f)
	return out

## Группы чужих зданий по фракции — общий справочник, отдаётся тем же объектом (только читать):
## зовётся из поиска цели каждый кадр, новый массив на вызов недопустим
static var _enemy_bld_groups: Array = []

static func enemy_building_groups(faction: int) -> Array:
	if _enemy_bld_groups.is_empty():
		for f in range(FACTION_COUNT):
			var row: Array = []
			for o in other_factions(f):
				row.append(building_group(int(o)))
			_enemy_bld_groups.append(row)
	if faction < 0 or faction >= _enemy_bld_groups.size():
		return []
	return _enemy_bld_groups[faction]

## ── РЕСУРСЫ ──
const RESOURCE_WOOD  = 0
const RESOURCE_GOLD  = 1
const RESOURCE_STONE = 2
const RESOURCE_FOOD  = 3
