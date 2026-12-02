extends PanelContainer

## ── ИНФО-ОКНО РЕСУРСА (ТЗ 23.11.2026, п. 2) ──────────────────────────────────
## ЛКМ по дереву / камню / золоту / ягодам (ResourceNode, у жилы в куче — её
## MineCluster) открывает компактную карточку на месте нижней панели:
## иконка и название, шкала остатка В ПРОЦЕНТАХ без сырых чисел (закрашенная
## часть цветом ресурса «75%», выработанная — серым «25%»), сколько рабочих
## игрока на нём сейчас, приток в минуту. Приток — тот же статический расчёт,
## что у верхней плашки (Worker.nominal_income_per_sec × рабочие на ресурсе),
## а не сдача за окно: по факту число прыгало бы ходками.
## Обновление — раз в REFRESH_MS по часам интерфейса; выработанный ресурс
## карточку закрывает. Открывает/закрывает HUD (show_resource_info)

const REFRESH_MS := 400
const BAR_W := 190.0
const BAR_H := 16.0
const SPENT_COL := Color(0.36, 0.36, 0.38)
## ТЗ 25.11.2026 (вечер), п. 8 (ручка res_bar_yellow_blue): шкала у ЛЮБОГО
## ресурса — остаток жёлтым, выработанное синим; строкой — остаток числом
const _OptRI := preload("res://scripts/perf_config.gd")
const LEFT_COL := Color(0.98, 0.80, 0.16)
const SPENT_BLUE := Color(0.24, 0.46, 0.86)

## Цвет, иконка и имя по роду ресурса (иконки — те же, что у верхней плашки)
const DEFS := {
	Constants.RESOURCE_WOOD:  {"col": Color(0.46, 0.68, 0.24), "name": "Дерево",
		"ipath": "res://assets/factions/humans/icons/hud/Woods.png"},
	Constants.RESOURCE_STONE: {"col": Color(0.66, 0.64, 0.60), "name": "Камень",
		"ipath": "res://assets/environment/resources/Rock2.png"},
	Constants.RESOURCE_GOLD:  {"col": Color(1.00, 0.78, 0.10), "name": "Золото",
		"ipath": "res://assets/factions/humans/icons/hud/Gold_Resource.png",
		# 01.12: на карточке жилы — крупные золотые камни из ассетов (у
		# Gold_Resource.png рисунок 24 из 128 пикселей — на карточке точка)
		"ipath_card": "res://assets/environment/resources/Gold Stone 6.png",
		"crop": Rect2(17, 17, 92, 81)},
	Constants.RESOURCE_FOOD:  {"col": Color(0.86, 0.32, 0.30), "name": "Еда",
		"ipath": "res://assets/factions/humans/icons/hud/Meat.png"},
}

var node = null            # ResourceNode (сырая ссылка — правило 5)
var _icon: TextureRect
var _title: Label
var _fill: ColorRect
var _spent: ColorRect
var _fill_lbl: Label
var _spent_lbl: Label
var _workers_lbl: Label
var _rate_lbl: Label
var _stock_lbl: Label
## Остаток и полный запас числом — стендам
var last_left: float = -1.0
var last_max: float = -1.0
var _next_ms: int = 0
## Последний расчёт — стендам
var last_frac: float = -1.0
var last_workers: int = -1
var last_rate_min: float = 0.0

func _ready() -> void:
	name = "ResourceInfoPanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.04, 0.09, 0.94)
	st.border_color = Color(0.30, 0.25, 0.15)
	st.border_width_left = 2; st.border_width_right = 2
	st.border_width_top = 2; st.border_width_bottom = 2
	st.corner_radius_top_left = 6; st.corner_radius_top_right = 6
	st.corner_radius_bottom_left = 6; st.corner_radius_bottom_right = 6
	st.content_margin_left = 8; st.content_margin_right = 8
	st.content_margin_top = 5; st.content_margin_bottom = 5
	add_theme_stylebox_override("panel", st)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(44, 44) if _OptRI.res_card_big_icon else Vector2(38, 38)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_icon)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	row.add_child(col)
	_title = _label(13, Color(0.93, 0.84, 0.62))
	col.add_child(_title)
	# Шкала: две плашки встык — цвет ресурса (остаток) и серая (выработано),
	# подпись процента внутри каждой
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 0)
	bar.custom_minimum_size = Vector2(BAR_W, BAR_H)
	col.add_child(bar)
	_fill = ColorRect.new()
	_spent = ColorRect.new()
	_spent.color = SPENT_COL
	for r in [_fill, _spent]:
		(r as ColorRect).custom_minimum_size = Vector2(0, BAR_H)
		(r as ColorRect).mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(r)
	_fill_lbl = _label(11, Color(0.08, 0.06, 0.03))
	_spent_lbl = _label(11, Color(0.86, 0.86, 0.86))
	for pair in [[_fill, _fill_lbl], [_spent, _spent_lbl]]:
		var lb: Label = pair[1]
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.set_anchors_preset(Control.PRESET_FULL_RECT)
		lb.clip_text = true
		(pair[0] as ColorRect).add_child(lb)
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 14)
	col.add_child(info)
	_stock_lbl = _label(12, Color(0.93, 0.88, 0.70))
	_stock_lbl.visible = _OptRI.res_bar_yellow_blue
	col.add_child(_stock_lbl)
	col.move_child(_stock_lbl, col.get_child_count() - 2)
	_workers_lbl = _label(12, Color(0.85, 0.90, 0.95))
	_rate_lbl = _label(12, Color(0.55, 0.92, 0.45))
	info.add_child(_workers_lbl)
	info.add_child(_rate_lbl)

func _label(fs: int, c: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", c)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Открыть на ресурсе. false — не ресурс или уже выработан
func bind(n) -> bool:
	if n == null or not is_instance_valid(n) or not (n is ResourceNode):
		return false
	if not (n as ResourceNode).is_gatherable():
		return false
	node = n
	var d: Dictionary = DEFS.get((n as ResourceNode).resource_type, DEFS[Constants.RESOURCE_WOOD])
	var p: String = String(d["ipath"])
	if _OptRI.res_card_big_icon and d.has("ipath_card") and ResourceLoader.exists(String(d["ipath_card"])):
		var at := AtlasTexture.new()
		at.atlas = load(String(d["ipath_card"]))
		at.region = d["crop"]
		_icon.texture = at
	else:
		_icon.texture = load(p) if ResourceLoader.exists(p) else null
	_fill.color = LEFT_COL if _OptRI.res_bar_yellow_blue else d["col"]
	_spent.color = SPENT_BLUE if _OptRI.res_bar_yellow_blue else SPENT_COL
	_title.text = title_of(n as ResourceNode)
	_next_ms = 0
	refresh()
	return true

## Имя: жила в куче — «Золотая жила» / «Каменоломня», одиночный узел — род
static func title_of(rn: ResourceNode) -> String:
	var t: int = rn.resource_type
	if rn._mine != null:
		if t == Constants.RESOURCE_GOLD:
			return "Золотая жила"
		if t == Constants.RESOURCE_STONE:
			return "Каменоломня"
	if t == Constants.RESOURCE_FOOD:
		return "Ягоды"
	return String((DEFS.get(t, DEFS[Constants.RESOURCE_WOOD]) as Dictionary)["name"])

## Доля остатка 0..1: у жилы в куче — общий запас кучи
static func remaining_frac(rn: ResourceNode) -> float:
	if rn._mine != null:
		var mx: float = float(rn._mine.max_stock)
		return clampf(float(rn._mine.stock) / mx, 0.0, 1.0) if mx > 0.0 else 0.0
	var m: float = rn._max_remaining
	return clampf(rn.remaining / m, 0.0, 1.0) if m > 0.0 else 0.0

## Остаток и полный запас числом: у жилы в куче — общий запас кучи
static func stock_of(rn: ResourceNode) -> Vector2:
	if rn._mine != null:
		return Vector2(float(rn._mine.stock), float(rn._mine.max_stock))
	return Vector2(rn.remaining, rn._max_remaining)

## Рабочие игрока, чья цель добычи — этот узел (или любой кусок той же кучи)
static func workers_on(rn: ResourceNode, tree: SceneTree) -> Array:
	var out: Array = []
	var mine = rn._mine
	for w in tree.get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if w == null or not is_instance_valid(w) or not (w is Worker):
			continue
		var wk := w as Worker
		if wk.is_dead():
			continue
		var g = wk.gather_target
		if g == null or not is_instance_valid(g):
			continue
		if g == rn or (mine != null and (g as ResourceNode)._mine == mine):
			out.append(wk)
	return out

func refresh() -> void:
	if node == null or not is_instance_valid(node) or not (node as ResourceNode).is_gatherable():
		node = null
		visible = false
		return
	var rn := node as ResourceNode
	var f: float = remaining_frac(rn)
	var ws: Array = workers_on(rn, get_tree())
	var rate: float = 0.0
	for w in ws:
		rate += (w as Worker).nominal_income_per_sec()
	last_frac = f
	last_workers = ws.size()
	last_rate_min = rate * 60.0
	var pct: int = int(round(f * 100.0))
	var fw: float = round(BAR_W * float(pct) / 100.0)
	_fill.custom_minimum_size.x = fw
	_spent.custom_minimum_size.x = BAR_W - fw
	_fill.visible = fw > 0.0
	_spent.visible = BAR_W - fw > 0.0
	_fill_lbl.text = ("%d%%" % pct) if fw >= 28.0 else ""
	_spent_lbl.text = ("%d%%" % (100 - pct)) if BAR_W - fw >= 28.0 else ""
	var sk: Vector2 = stock_of(rn)
	last_left = sk.x
	last_max = sk.y
	_stock_lbl.text = "Осталось: %d из %d" % [int(round(sk.x)), int(round(sk.y))]
	_workers_lbl.text = "Рабочих: %d" % ws.size()
	_rate_lbl.text = ("+%d / мин" % int(round(last_rate_min))) if ws.size() > 0 else "+0 / мин"

func _process(_dt: float) -> void:
	if not visible:
		return
	var now: int = Time.get_ticks_msec()
	if now < _next_ms:
		return
	_next_ms = now + REFRESH_MS
	refresh()
