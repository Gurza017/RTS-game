extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## СПРАЙТЫ КРЕПОСТИ (ТЗ 22.12.2026) — ОДНА ТАБЛИЦА НА ИГРУ И РЕДАКТОР КАРТ
## ═════════════════════════════════════════════════════════════════════════════
## Нарезка набора Stronhold — tools/slice_stronghold.py. Объект карты —
## {"t": "prop", "id", "x", "z", "s" масштаб, "m" зеркало, "r" четверть оборота}.
##   up   — стоячий спрайт (общая отрисовка растительности), размер = точки / PPM × k;
##   flat — лежит на земле по рельефу (плиты, ступени, яма), размер w × d метров;
##   block — доля ширины, непроходимая для бойцов (0 — ходят насквозь).
const DIR := "res://assets/environment/stronghold/"
const PPM := 30.0
const _BB := preload("res://scripts/BillboardUtil.gd")

const ITEMS := {
	"wall_clean":  {"n": "Стена", "block": 0.96},
	"wall_moss":   {"n": "Стена во мху", "block": 0.96},
	"wall_low":    {"n": "Стена без зубцов", "block": 0.96},
	"wall_vines":  {"n": "Стена в плюще", "block": 0.96},
	"wall_bastion": {"n": "Стена с бастионами", "block": 0.96},
	"arcade_ruin": {"n": "Аркада", "block": 0.94},
	"ruin_edge":   {"n": "Край стены", "block": 0.8},
	"ruin_breach": {"n": "Стена с проломом", "block": 0.8},
	"ruin_window": {"n": "Стена с окном", "block": 0.9},
	"ruin_left":   {"n": "Обломок левый", "block": 0.7},
	"ruin_right":  {"n": "Обломок правый", "block": 0.7},
	"ruin_vines":  {"n": "Руина в плюще", "block": 0.8},
	"ruin_gap":    {"n": "Пролом (проходим)", "block": 0.0},
	"ruin_split":  {"n": "Развал (проходим)", "block": 0.0},
	"broken_a": {"n": "Руина 1", "block": 0.8}, "broken_b": {"n": "Руина 2", "block": 0.8},
	"broken_c": {"n": "Руина 3", "block": 0.85}, "broken_d": {"n": "Руина 4", "block": 0.7},
	"broken_e": {"n": "Руина 5", "block": 0.7}, "broken_f": {"n": "Руина 6", "block": 0.85},
	"broken_g": {"n": "Руина 7", "block": 0.8}, "broken_h": {"n": "Руина 8", "block": 0.85},
	"tower_round": {"n": "Башня круглая", "block": 0.9},
	"keep_wall":   {"n": "Стена с башнями", "block": 0.94},
	"gate_old":    {"n": "Старые ворота (проходимы)", "k": 1.35, "block": 0.0},
	"gate_closed": {"n": "Ворота закрытые", "block": 0.92},
	"watchtower":  {"n": "Дозорная вышка", "block": 0.5},
	"palisade":    {"n": "Частокол", "k": 0.8, "block": 0.96},
	"palisade_broken": {"n": "Частокол сломан", "k": 0.8, "block": 0.0},
	"mantlet":     {"n": "Щит из досок", "k": 0.75, "block": 0.0},
	"rubble_a": {"n": "Завал 1", "block": 0.0}, "rubble_b": {"n": "Завал 2", "block": 0.0},
	"rubble_c": {"n": "Камни 1", "k": 0.8, "block": 0.0}, "rubble_d": {"n": "Остов кладки", "block": 0.5},
	"stones":   {"n": "Камни 2", "k": 0.7, "block": 0.0},
	"rock_big": {"n": "Утёс", "block": 0.75},
	"rock_a": {"n": "Валун 1", "block": 0.6}, "rock_b": {"n": "Валун 2", "block": 0.6},
	"rock_c": {"n": "Валун 3", "block": 0.6}, "rock_d": {"n": "Валун 4", "block": 0.6},
	"gargoyle_a": {"n": "Горгулья 1", "block": 0.6}, "gargoyle_b": {"n": "Горгулья 2", "block": 0.6},
	"gargoyle_c": {"n": "Горгулья 3", "block": 0.6},
	"stakes_a": {"n": "Колья 1", "k": 0.75, "block": 0.0}, "stakes_b": {"n": "Колья 2", "k": 0.75, "block": 0.0},
	"stakes_c": {"n": "Колья 3", "k": 0.75, "block": 0.0},
	"hedgehog_a": {"n": "Ежи 1", "block": 0.0}, "hedgehog_b": {"n": "Ежи 2", "block": 0.0},
	"hedgehog_c": {"n": "Ежи 3", "block": 0.0}, "spike_fence": {"n": "Рогатка", "block": 0.0},
	"campfire": {"n": "Костёр", "k": 0.7, "block": 0.0}, "torch": {"n": "Факел", "k": 0.8, "block": 0.0},
	"fire_a": {"n": "Жаровня 1", "k": 0.9, "block": 0.0}, "fire_b": {"n": "Жаровня 2", "k": 0.9, "block": 0.0},
	"fire_stone": {"n": "Жаровня каменная", "k": 0.9, "block": 0.0},
	"fire_barrel": {"n": "Бочка с огнём", "k": 0.75, "block": 0.0},
	"barrels": {"n": "Бочки", "k": 0.6, "block": 0.0}, "crate": {"n": "Ящик", "k": 0.8, "block": 0.0},
	"banner_duo": {"n": "Штандарт", "block": 0.0}, "flag_torn": {"n": "Рваный флаг", "block": 0.0},
	"flag_red": {"n": "Флаг красный", "block": 0.0}, "flag_green": {"n": "Флаг зелёный", "block": 0.0},
	"flag_yellow": {"n": "Флаг жёлтый", "block": 0.0},
	"dead_tree": {"n": "Мёртвое дерево", "path": "res://assets/factions/orc/Troll/Root Troll/Dead Tree.png", "k": 0.5, "block": 0.12},
	"paving":    {"n": "Плиты двора", "flat": true, "w": 8.0, "d": 12.0},
	"stairs":    {"n": "Ступени", "flat": true, "w": 7.0, "d": 12.0},
	"spike_pit": {"n": "Яма с кольями", "flat": true, "w": 5.2, "d": 4.2},
}

static func has(id: String) -> bool:
	return ITEMS.has(id)

static func title(id: String) -> String:
	return String((ITEMS.get(id, {}) as Dictionary).get("n", id))

static func is_flat(id: String) -> bool:
	return bool((ITEMS.get(id, {}) as Dictionary).get("flat", false))

static func tex(id: String) -> Texture2D:
	var p: String = String((ITEMS.get(id, {}) as Dictionary).get("path", DIR + id + ".png"))
	if not ResourceLoader.exists(p):
		return null
	# Широкая стена по пропорции сошла бы за ленту кадров (BillboardUtil делит
	# лист на квадраты): у набора кадр всегда один
	_BB._fc_cache[p] = 1
	return load(p) as Texture2D

## Размер рисунка, м (ширина × высота; у плоских — ширина × глубина)
static func size_of(id: String, s: float = 1.0) -> Vector2:
	var d: Dictionary = ITEMS.get(id, {})
	if d.is_empty():
		return Vector2.ONE
	if bool(d.get("flat", false)):
		return Vector2(float(d["w"]), float(d["d"])) * s
	var t: Texture2D = tex(id)
	if t == null:
		return Vector2.ONE
	return t.get_size() / PPM * float(d.get("k", 1.0)) * s

## Непроходимые круги предмета (x, z, r подряд). Рисунок стоит низом в точке
## объекта — круги лежат за передней гранью
static func circles(id: String, x: float, z: float, s: float, out: PackedFloat32Array) -> void:
	var d: Dictionary = ITEMS.get(id, {})
	var k: float = float(d.get("block", 0.0))
	if k <= 0.0:
		return
	var w: float = size_of(id, s).x * k
	var r: float = clampf(w * 0.5, 0.35, 0.7) if w < 4.5 and not id.begins_with("tower") else 0.7
	if id == "tower_round" or id == "rock_big":
		r = w * 0.5
	var span: float = maxf(w * 0.5 - r, 0.0)
	var n: int = maxi(int(ceil(span * 2.0 / r)) + 1, 1)
	for i in range(n):
		var t: float = 0.0 if n == 1 else float(i) / float(n - 1) * 2.0 - 1.0
		out.append(x + t * span)
		out.append(z - r * 0.8)
		out.append(r)
