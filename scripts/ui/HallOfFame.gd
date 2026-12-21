extends PanelContainer
## ОКНО ДОМА: СВОДКА ХОЗЯЙСТВА И «ЗАЛ СЛАВЫ» (ТЗ 13.11.2026).
##
## Живёт, пока выделен ОДИН свой жилой дом (HUD._sync_fame_panel), стоит над
## нижней панелью у левого края — там же, где окно рынка.
## Левая колонка — ресурсы: в казне сейчас и добыто за партию
## (ResourceManager.gathered_total). Правая — армия: бойцов в строю, всего
## побеждено врагов (GameManager.player_kills_total — счёт идёт и за павшие
## отряды), ценные трофеи (тролли, туши, свиновсадники, гноллы, Свинобосс —
## GameManager.player_kills_by), топ-5 живых отрядов по убийствам и под ним —
## график численности армий по ходу партии (ArmyChart по истории ArmyHistory,
## узел-ребёнок HUD).
## Клик по строке отряда — выделить его и навести на него камеру; детальная
## панель отряда открывается обычным путём выделения.
##
## Освежается раз в REFRESH_SEC игрового времени окна (не покадрово): обход
## отрядов игрока — десятки словарей, а не тысячи бойцов.

const _MUI := preload("res://scripts/ui/MedievalUI.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

const RES := [
	{"t": Constants.RESOURCE_WOOD,  "name": "Дерево", "icon": "res://assets/factions/humans/icons/hud/Woods.png"},
	{"t": Constants.RESOURCE_STONE, "name": "Камень", "icon": "res://assets/environment/resources/Rock2.png"},
	{"t": Constants.RESOURCE_GOLD,  "name": "Золото", "icon": "res://assets/environment/resources/Gold Stone 3.png"},
	{"t": Constants.RESOURCE_FOOD,  "name": "Еда",    "icon": "res://assets/factions/humans/icons/hud/Meat.png"},
]
## Ценные цели: род жертвы → подпись в строке трофеев
const TROPHIES := [
	["troll", "тролли"], ["big_goblin", "туши"], ["goblin_rider", "свиновсадники"],
	["gnoll", "гноллы"], ["pig_boss", "Свинобосс"], ["horseman", "всадники"],
	["knight", "рыцари"],
]
## Подпись рода, которого нет в HUD._squad_title (новые рода)
const _UNIT_PL := {"swordsman": "Отряд двуручников", "horseman": "Отряд всадников",
	"catapult": "Катапульты", "monk": "Монахи"}
const _ChartS := preload("res://scripts/ui/ArmyChart.gd")
const _HistS := preload("res://scripts/ui/ArmyHistory.gd")
## ТОП-5 (ТЗ 13.11.2026, вечер: десять строк уезжали вниз мимо «Хозяйства»)
const TOP_N := 5
const REFRESH_SEC := 0.5
const ICON := 28.0
const ROW_ICON := 24.0
## Ширина правой колонки: строка топа и график одной ширины
## Строка шире и число бойцов — своим столбцом (ТЗ 25.11.2026, п. 8): название
## «Отряд ветеранов лучников (30)» резалось до «…(3…»
const ROW_W := 390.0
const ROW_MEN_W := 26.0
const ROW_TITLE_FS := 13
const ROW_TITLE_FS_MIN := 10
const ROW_H := 28.0
const CHART_H := 160.0
const COL_DIM := Color(0.78, 0.74, 0.64)
const COL_GOLD := Color(0.98, 0.84, 0.42)
const COL_GAIN := Color(0.55, 0.88, 0.50)

var hud: Node = null
var house: Node = null
var _res_lbls: Dictionary = {}
var _army_lbl: Label = null
var _kills_lbl: Label = null
var _troph_lbl: Label = null
var _list: VBoxContainer = null
var _sig: String = ""
## График численности (стендам — тоже)
var chart: Control = null
var _t: float = 0.0
## Стендам: строки топа в порядке вывода [{sid, kills}]
var rows: Array = []

func _ready() -> void:
	name = "HallOfFame"
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", _MUI.frame_style(18.0))
	theme = _MUI.theme()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	add_child(h)
	# ── Хозяйство ─────────────────────────────────────────────────────────
	var eco := VBoxContainer.new()
	eco.add_theme_constant_override("separation", 4)
	h.add_child(eco)
	eco.add_child(_title("Хозяйство"))
	var hdr := HBoxContainer.new()
	hdr.add_child(_spacer(ICON + 70.0))
	hdr.add_child(_cell("в казне", 64.0, COL_DIM, 12))
	hdr.add_child(_cell("добыто", 64.0, COL_DIM, 12))
	eco.add_child(hdr)
	for r in RES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.add_child(_icon(String(r["icon"])))
		row.add_child(_cell(String(r["name"]), 66.0, COL_DIM, 14))
		var have := _cell("0", 64.0, Color.WHITE, 15)
		var got := _cell("0", 64.0, COL_GAIN, 15)
		row.add_child(have)
		row.add_child(got)
		eco.add_child(row)
		_res_lbls[int(r["t"])] = [have, got]
	eco.add_child(_MUI.divider(200.0))
	_army_lbl = _cell("", 200.0, Color.WHITE, 14)
	_kills_lbl = _cell("", 200.0, COL_GOLD, 14)
	_troph_lbl = _cell("", 200.0, COL_DIM, 12)
	_troph_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	eco.add_child(_army_lbl)
	eco.add_child(_kills_lbl)
	eco.add_child(_troph_lbl)
	# ── Зал славы ─────────────────────────────────────────────────────────
	var fame := VBoxContainer.new()
	fame.add_theme_constant_override("separation", 3)
	var fm := MarginContainer.new()
	fm.add_theme_constant_override("margin_right", 6)
	fm.add_child(fame)
	h.add_child(fm)
	fame.add_child(_title("Зал славы"))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 1)
	_list.custom_minimum_size = Vector2(ROW_W, (ROW_H + 1.0) * TOP_N)
	fame.add_child(_list)
	# ── Численность армий по ходу партии (scripts/ui/ArmyHistory.gd) ──────
	fame.add_child(_MUI.divider(ROW_W))
	fame.add_child(_cell("Численность армий", 0.0, COL_GOLD, 14))
	# Легенда с живыми числами рисуется в углу самого графика (ArmyChart.live)
	chart = _ChartS.new()
	chart.custom_minimum_size = Vector2(ROW_W, CHART_H)
	if hud != null and is_instance_valid(hud):
		chart.history = (hud as Node).get_node_or_null("ArmyHistory")
	fame.add_child(chart)
	refresh()

func _process(delta: float) -> void:
	_t += delta
	if _t < REFRESH_SEC:
		return
	_t = 0.0
	if house == null or not is_instance_valid(house):
		return
	refresh()

func refresh() -> void:
	var f: int = Constants.FACTION_PLAYER
	for t in _res_lbls:
		var pair: Array = _res_lbls[t]
		(pair[0] as Label).text = _num(ResourceManager.get_amount(f, int(t)))
		(pair[1] as Label).text = _num(ResourceManager.gathered_total(f, int(t)))
	# Армия: бойцы в отрядах (рабочие — не армия)
	var men := 0
	var top: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq["faction"]) != f:
			continue
		var typ: String = String(sq["type"])
		if typ == "worker" or typ.is_empty():
			continue
		var alive := 0
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				alive += 1
		if alive <= 0:
			continue
		men += alive
		top.append({"sid": int(sid), "kills": int(sq["kills"]), "type": typ,
			"level": int(sq.get("level", 0)), "men": alive})
	top.sort_custom(func(a, b): return int(a["kills"]) > int(b["kills"]) \
		or (int(a["kills"]) == int(b["kills"]) and int(a["sid"]) < int(b["sid"])))
	# По одному лучшему отряду на род войск (ТЗ 17.12.2026, ручка hall_by_class):
	# список уже по убыванию счёта — берём первого встреченного каждого класса
	if _OptH.hall_by_class:
		var seen: Dictionary = {}
		var uniq: Array = []
		for e0 in top:
			var cls: String = fame_class(String(e0["type"]))
			if seen.has(cls):
				continue
			seen[cls] = true
			uniq.append(e0)
		top = uniq
	if top.size() > TOP_N:
		top.resize(TOP_N)
	_army_lbl.text = "Армия: %d бойцов, %d отр." % [men, _squad_count(f)]
	_kills_lbl.text = "Побеждено врагов: %d" % int(GameManager.player_kills_total)
	var tr: PackedStringArray = []
	for p in TROPHIES:
		var n: int = int(GameManager.player_kills_by.get(String(p[0]), 0))
		if n > 0:
			tr.append("%s %d" % [String(p[1]), n])
	_troph_lbl.text = ("Трофеи: " + ", ".join(tr)) if not tr.is_empty() else "Трофеев пока нет"
	# Легенда графика — живые числа сейчас, линии — снятая история
	if chart != null:
		chart.call("set_live", _HistS.count_sides())
	# Список пересобирается только на смену состава/счёта
	var sig := ""
	for e in top:
		sig += "%d:%d:%d:%d," % [int(e["sid"]), int(e["kills"]), int(e["men"]), int(e["level"])]
	if sig == _sig:
		return
	_sig = sig
	rows = top.duplicate()
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if top.is_empty():
		_list.add_child(_cell("Отрядов пока нет", 260.0, COL_DIM, 13))
		return
	var place := 1
	for e in top:
		_list.add_child(_squad_row(place, e))
		place += 1
	# Число строк поменялось — окно растёт вверх от панели, HUD ставит его заново
	if hud != null and is_instance_valid(hud) and hud.has_method("_place_fame_panel"):
		hud.call_deferred("_place_fame_panel")

const _OptH := preload("res://scripts/perf_config.gd")
## Класс рода войск для Зала славы: рыцари и двуручники — один класс
## («мечники»), остальные рода — каждый сам себе класс
static func fame_class(typ: String) -> String:
	if typ == "warrior" or typ == "swordsman":
		return "sword"
	return typ

func _squad_count(f: int) -> int:
	var n := 0
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq["faction"]) == f and String(sq["type"]) != "worker":
			n += 1
	return n

func _squad_row(place: int, e: Dictionary) -> Control:
	# Строка — кнопка ФИКСИРОВАННОЙ ширины ROW_W; название режется многоточием,
	# столбец убийств прижат вправо внутри рамки (на 10 строках числа
	# выезжали за правую рамку: дети HBox шире минимума кнопки)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.flat = true
	b.custom_minimum_size = Vector2(ROW_W, ROW_H)
	b.tooltip_text = "Показать отряд"
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 2.0
	h.offset_right = -6.0
	b.add_child(h)
	h.add_child(_cell("%d." % place, 20.0, COL_GOLD if place <= 3 else COL_DIM, 14))
	var typ: String = String(e["type"])
	var path: String = ""
	if hud != null and hud.has_method("unit_icon_path"):
		path = String(hud.call("unit_icon_path", typ, Constants.FACTION_PLAYER))
	var ic := _icon(path)
	ic.custom_minimum_size = Vector2(ROW_ICON, ROW_ICON)
	h.add_child(ic)
	var title: String = ""
	if hud != null and is_instance_valid(hud) and hud.has_method("_squad_title_ranked"):
		title = String(hud.call("_squad_title_ranked", typ, int(e["level"])))
	if title.is_empty() or title == "Отряд":
		title = _UNIT_PL.get(typ, "")
	if title.is_empty():
		title = "Отряд №%d" % int(e["sid"])
	var tl := _cell(title, 0.0, Color.WHITE, ROW_TITLE_FS)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Длинное звание не режется, а ужимается кеглем под ширину столбца
	var room: float = ROW_W - 8.0 - 20.0 - ROW_ICON - ROW_MEN_W - 16.0 - 38.0 - 6.0 * 6.0
	var font: Font = tl.get_theme_font("font")
	var fs: int = ROW_TITLE_FS
	while fs > ROW_TITLE_FS_MIN and font != null 			and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	tl.add_theme_font_size_override("font_size", fs)
	tl.tooltip_text = title
	h.add_child(tl)
	var ml := _cell("%d" % int(e["men"]), ROW_MEN_W, COL_DIM, 12)
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(ml)
	var sw := _cell("⚔", 16.0, COL_GOLD, 14)
	sw.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(sw)
	var kl := _cell("%d" % int(e["kills"]), 38.0, COL_GOLD, 14)
	kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	h.add_child(kl)
	var sid: int = int(e["sid"])
	b.pressed.connect(func(): show_squad(sid))
	return b

## Выделить отряд и навести камеру (клик по строке; стендам — напрямую)
func show_squad(sid: int) -> bool:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return false
	var live: Array = []
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			live.append(m)
	if live.is_empty():
		return false
	var main = GameManager.main
	if main == null or not is_instance_valid(main):
		return false
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if not c.is_finite():
		var p0: Vector3 = (live[0] as Node3D).global_position
		c = Vector2(p0.x, p0.z)
	var cam = main.get("_camera")
	if cam != null and is_instance_valid(cam) and cam.has_method("jump_to"):
		cam.jump_to(Vector3(c.x, GameManager.get_terrain_height(c.x, c.y), c.y))
	var sm = main.get("selection_manager")
	if sm != null and is_instance_valid(sm):
		sm.select_units(live)
	AudioManager.play_ui("click_base")
	return true

# ── мелочи ────────────────────────────────────────────────────────────────
func _num(v: float) -> String:
	var n: int = int(round(v))
	if n >= 100000:
		return "%dк" % int(n / 1000)
	return str(n)

func _title(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", COL_GOLD)
	return l

func _cell(t: String, w: float, col: Color, fs: int) -> Label:
	var l := Label.new()
	l.text = t
	l.custom_minimum_size = Vector2(w, 0.0)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _spacer(w: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 1.0)
	return c

func _icon(path: String) -> Control:
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(ICON, ICON)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not path.is_empty() and ResourceLoader.exists(path):
		tr.texture = load(path)
	return tr
