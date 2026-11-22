extends Node
## ИСТОРИЯ ЧИСЛЕННОСТИ АРМИЙ (ТЗ 13.11.2026, окно дома — график под «Залом славы»).
##
## Раз в STEP_SEC ИГРОВОГО времени (Unit.game_sec — на паузе стоит) снимает
## число живых бойцов в отрядах каждой стороны: игрок, красный ИИ, орда.
## Рабочие — не армия. Счёт — по реестру отрядов (GameManager.squads, состав
## читается напрямую, НЕ squad_members(): тот распускает пустые отряды):
## павший вычёркивается из отряда в die(), поэтому размер массива состава и
## есть число живых — обход идёт по отрядам (десятки-сотни), а не по бойцам.
##
## Ось времени — часы партии Main._match_clock (сейв их хранит, на паузе и в
## меню стоят). Кольцо до MAX_POINTS точек; при переполнении история
## прореживается вдвое, а шаг снимка удваивается — два часа и дальше влезают.
## Живёт ребёнком HUD (HUD._ready); слепок — SaveLoadManager, ключ
## "army_history" с умолчанием.

const STEP_SEC := 12.0
const MAX_POINTS := 720
const SIDES := 3                       # игрок, красный ИИ, орда
const FACTIONS := [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]

## Время точки, минуты партии
var times: PackedFloat32Array = PackedFloat32Array()
## Численность: SIDES чисел на точку подряд
var counts: PackedInt32Array = PackedInt32Array()
## Текущий шаг снимка (растёт при прореживании)
var step: float = STEP_SEC
## Растёт на каждую новую точку — графику знать, когда перерисоваться
var version: int = 0
var _next: float = -1.0

func _ready() -> void:
	name = "ArmyHistory"
	# Первый снимок — через пару секунд игры: к этому времени start_game
	# расставил стартовые отряды (и загрузка применила слепок)
	_next = Unit.game_sec + 2.0

func _process(_delta: float) -> void:
	if Unit.game_sec < _next:
		return
	_next = Unit.game_sec + step
	sample_now()

## Часы партии в минутах
func match_minutes() -> float:
	var main = GameManager.main
	if main != null and is_instance_valid(main):
		var mc: Variant = main.get("_match_clock")
		if mc != null:
			return float(mc) / 60.0
	return maxf(0.0, Unit.game_sec - Unit.GAME_CLOCK_ORIGIN_SEC) / 60.0

## Число живых бойцов в отрядах по сторонам [игрок, красный, орда]
static func count_sides() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(SIDES)
	out.fill(0)
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var f: int = int(sq["faction"])
		var k: int = FACTIONS.find(f)
		if k < 0:
			continue
		var typ: String = String(sq["type"])
		if typ == "worker" or typ.is_empty():
			continue
		out[k] += (sq["members"] as Array).size()
	return out

## Снять точку сейчас. Точка с тем же временем (часы партии стоят: пауза,
## расстановка) заменяет последнюю, а не копится
func sample_now() -> void:
	var t: float = match_minutes()
	var c: PackedInt32Array = count_sides()
	var n: int = times.size()
	if n > 0 and t <= times[n - 1] + 0.001:
		for k in range(SIDES):
			counts[(n - 1) * SIDES + k] = c[k]
		version += 1
		return
	times.append(t)
	counts.append_array(c)
	if times.size() > MAX_POINTS:
		_decimate()
	version += 1

## Прореживание вдвое: остаются чётные точки и самая свежая
func _decimate() -> void:
	var n: int = times.size()
	var nt := PackedFloat32Array()
	var nc := PackedInt32Array()
	for i in range(0, n, 2):
		nt.append(times[i])
		for k in range(SIDES):
			nc.append(counts[i * SIDES + k])
	if (n - 1) % 2 != 0:
		nt.append(times[n - 1])
		for k in range(SIDES):
			nc.append(counts[(n - 1) * SIDES + k])
	times = nt
	counts = nc
	step *= 2.0

func size() -> int:
	return times.size()

func value(i: int, side: int) -> int:
	return counts[i * SIDES + side]

## Наибольшая численность за всю историю (масштаб оси)
func peak() -> int:
	var m: int = 0
	for v in counts:
		m = maxi(m, v)
	return m

# ── сохранение ────────────────────────────────────────────────────────────
func capture() -> Dictionary:
	return {"t": times.duplicate(), "n": counts.duplicate(), "step": step}

func restore(d: Variant) -> void:
	if not (d is Dictionary):
		return
	var dd: Dictionary = d
	var t: Variant = dd.get("t")
	var c: Variant = dd.get("n")
	if not (t is PackedFloat32Array) or not (c is PackedInt32Array):
		return
	if (c as PackedInt32Array).size() != (t as PackedFloat32Array).size() * SIDES:
		return
	times = (t as PackedFloat32Array).duplicate()
	counts = (c as PackedInt32Array).duplicate()
	step = maxf(STEP_SEC, float(dd.get("step", STEP_SEC)))
	version += 1
	_next = Unit.game_sec + 2.0

## Узел истории партии (ребёнок HUD) или null
static func of_main(main: Node) -> Node:
	if main == null or not is_instance_valid(main):
		return null
	var hud = main.get("hud")
	if hud == null or not is_instance_valid(hud):
		return null
	return (hud as Node).get_node_or_null("ArmyHistory")
