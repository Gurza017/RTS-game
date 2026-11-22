extends Control
const _OptTT := preload("res://scripts/perf_config.gd")
## ── ПОДСКАЗКИ (ТЗ 18.11.2026, третье письмо: ПОЛНАЯ ПЕРЕРАБОТКА) ────────────
## Все десять прежних советов (ТЗ 14.11.2026) УДАЛЕНЫ. Остались РОВНО ТРИ:
##   "tab"       — выделено от TAB_MIN_SQUADS отрядов пехоты из бараков:
##                 табличка слева под иконками, по клику раскрывается (текст,
##                 «Окей», красный крестик);
##   "front"     — игрок тянет ПКМ и видит жёлтую сетку: окно с двумя схемами
##                 ([1] широкий фронт / [2] глубокий), активная подсвечена;
##   "backspace" — несколько отрядов получили приказ хода: табличка слева,
##                 по клику раскрывается.
## Табличка, которую не тронули, гаснет сама и появится на следующем поводе;
## закрытая «Окей»/крестиком в этой партии больше не показывается.
## Тумблер — game_settings.tutorial_tips. Опрос — раз в POLL_SEC стены
## (интерфейс, не игровое время). Без class_name — подключается preload-ом

const _GS := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const POLL_SEC := 0.25
## Нетронутая свёрнутая табличка живёт столько секунд
const CHIP_SEC := 20.0
const LEFT_X := 8.0
const TOP_FALLBACK := 96.0
const CHIP_GAP := 6.0
const OPEN_W := 300.0
## Сколько отрядов пехоты из бараков в выделении зовут совет про Tab
const TAB_MIN_SQUADS := 4
## Сколько отрядов под приказом хода зовут совет про Backspace
const MOVE_MIN_SQUADS := 2
## Окно схем строя показывается не больше стольких растягов за партию и
## пропадает насовсем, как только игрок нажал [1]/[2] во время растяга
const FRONT_MAX_SHOWS := 3
const FRONT_W := 380.0

## id → [клавиша-значок, короткая подпись свёрнутой таблички, полный текст]
const TIPS := {
	"tab": ["Tab", "Панель юнитов",
		"Нажмите кнопку Tab, чтобы развернуть панель выбранных юнитов"],
	"front": ["1 / 2", "Фронт строя",
		"Для развёртывания войск нажмите 1 и 2"],
	"backspace": ["Backspace", "Остановка",
		"Нажмите Backspace — мгновенно остановить армию, отряд или отряды"],
}

var shown: Dictionary = {}          # id → true: показывалась в этой партии
var dismissed: Dictionary = {}      # id → true: закрыта игроком, больше не зовём
## Табличка слева (подсказки "tab" и "backspace"); null — нет
var plaque: PanelContainer = null
var _plaque_id: String = ""
var _plaque_open: bool = false
var _plaque_left: float = 0.0
var _key_lbl: Label = null
var _blink: float = 0.0
var _poll: float = 0.0
## Окно схем строя
var _front: PanelContainer = null
var _front_pics: Array = []
var _front_shows: int = 0
var _front_mode0: int = -1
var _front_was: bool = false
## ── ОЧЕРЕДЬ И ПЛАВНОЕ ПОЯВЛЕНИЕ (ТЗ 18.11.2026, ночь) ──
## Повод обязан продержаться hold_sec, после закрытой таблички — пауза gap_sec:
## советы не выскакивают разом и не встают один на другой. Стенды обнуляют
var hold_sec: float = 0.4
var gap_sec: float = 4.0
const APPEAR_SEC := 0.35
const GLOW_SEC := 3.0
var _want_id: String = ""
var _want_ms: int = 0
var _gap_until_ms: int = 0
var _plaque_age: float = 0.0
var _plaque_style: StyleBoxFlat = null
var _top_cache: float = TOP_FALLBACK
## Сообщение о расстановке [3]
const PRESET_SEC := 3.0
var _preset: PanelContainer = null
var _preset_left: float = 0.0
var _preset_seen: int = -1

func _ready() -> void:
	name = "TutorialTips"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS

## Позвать подсказку. false — выключены, закрыта игроком или занято другой
func offer(id: String) -> bool:
	if not TIPS.has(id) or dismissed.has(id) or not _GS.tutorial_tips():
		return false
	if id == "front":
		return _front_show()
	if plaque != null and is_instance_valid(plaque):
		return false
	_plaque_build(id, false)
	return true

func _process(delta: float) -> void:
	var on: bool = _GS.tutorial_tips()
	if plaque != null and is_instance_valid(plaque):
		_blink += delta
		_plaque_age += delta
		if _key_lbl != null and is_instance_valid(_key_lbl):
			_key_lbl.modulate.a = 0.8 + 0.2 * absf(sin(_blink * 3.0))
		if not _plaque_open:
			_plaque_left -= delta
		if not on or _plaque_left <= 0.0:
			_plaque_close(false)
		else:
			# Плавное всплытие слева и мягкое свечение рамки первые секунды
			var k: float = clampf(_plaque_age / APPEAR_SEC, 0.0, 1.0)
			k = 1.0 - (1.0 - k) * (1.0 - k)
			plaque.modulate.a = k
			plaque.position = Vector2(_left_x() - (1.0 - k) * 16.0, _top_cache)
			if _plaque_style != null:
				var g: float = 0.0
				if _plaque_age < GLOW_SEC and not _plaque_open:
					g = (0.5 + 0.5 * sin(_plaque_age * 4.2)) * (1.0 - _plaque_age / GLOW_SEC)
				_plaque_style.border_color = Color(0.86, 0.70, 0.32).lerp(Color(1.0, 0.96, 0.66), g)
				_plaque_style.shadow_size = int(round(8.0 * g))
				_plaque_style.shadow_color = Color(1.0, 0.85, 0.35, 0.45 * g)
	_preset_tick(delta)
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL_SEC
	_top_cache = _left_top()
	if not on:
		_front_hide()
		return
	_scan()

func _scan() -> void:
	var main = GameManager.main
	if main == null or not is_instance_valid(main) or get_tree().paused:
		_front_hide()
		return
	if main.has_method("is_playing") and not bool(main.call("is_playing")):
		_front_hide()
		return
	var sm = main.get("selection_manager")
	if sm == null or not is_instance_valid(sm):
		return
	# ── 2. Сетка строя под ПКМ ──
	var drag: bool = sm.has_method("_rmb_drag_active") and bool(sm.call("_rmb_drag_active")) \
		and _has_combat(sm.get("selected_units"))
	if drag:
		var mode: int = int(sm.get("formation_mode"))
		if not _front_was and _OptTT.tip_front:
			_front_mode0 = mode
			offer("front")
		elif mode != _front_mode0:
			# Игрок переключил строй клавишей — совет усвоен
			dismissed["front"] = true
		_front_mark(mode)
	elif _front_was:
		_front_hide()
	_front_was = drag
	if plaque != null and is_instance_valid(plaque):
		return
	# ── 1 и 3. Выделение ──
	var inf: Dictionary = {}
	var moving: Dictionary = {}
	for u in sm.get("selected_units"):
		if u == null or not is_instance_valid(u) or not (u is Unit) or u is Worker:
			continue
		var un: Unit = u
		if un.is_dead() or un.squad_id <= 0:
			continue
		if not inf.has(un.squad_id) and not _UCfg.train_cfg("barracks", GameManager.squad_type(un.squad_id)).is_empty():
			inf[un.squad_id] = true
		if not moving.has(un.squad_id) and un.state == Unit.State.MOVING and un.player_order_active():
			moving[un.squad_id] = true
	var want: String = ""
	# Табличка «Backspace — Остановка» снята (ТЗ 19.11.2026, позднее письмо):
	# висела под иконкой рабочих поверх значка знамени
	if _OptTT.tip_backspace and moving.size() >= MOVE_MIN_SQUADS and not dismissed.has("backspace"):
		want = "backspace"
	# Окно «Панель юнитов — нажмите Tab» снято (ТЗ 20.11.2026): у панели
	# своя светящаяся кнопка «Tab»
	elif _OptTT.tip_tab and inf.size() >= TAB_MIN_SQUADS and not dismissed.has("tab"):
		want = "tab"
	var now: int = Time.get_ticks_msec()
	if want == "":
		_want_id = ""
		return
	if want != _want_id:
		_want_id = want
		_want_ms = now
	# Очередь: повод держится hold_sec, после прошлой таблички — пауза, окно
	# схем строя на экране — ждём
	if now - _want_ms < int(hold_sec * 1000.0) or now < _gap_until_ms \
			or (_front != null and is_instance_valid(_front)):
		return
	offer(want)

func _has_combat(sel: Variant) -> bool:
	if typeof(sel) != TYPE_ARRAY:
		return false
	for u in (sel as Array):
		if u != null and is_instance_valid(u) and u is Unit and not (u is Worker):
			return true
	return false

## Низ левого столбика иконок HUD (плашка «рабочие без дела» и всё под ней)
## В песочнице левый край занят списком родов «ИГРОК» (живая проверка
## 18.11.2026: табличка вставала под него и не нажималась) — встаём правее
const SANDBOX_X := 148.0
func _left_x() -> float:
	var main = GameManager.main
	if main != null and is_instance_valid(main) and bool(main.get("sandbox")):
		return SANDBOX_X
	return LEFT_X

## Ищем и ВНУТРИ контейнеров (колокол тревоги лежит в своём углу-контейнере:
## табличка вставала прямо на него — скриншот 18.11.2026). Раз в POLL_SEC
func _left_top() -> float:
	var hud := get_parent()
	if hud == null:
		return TOP_FALLBACK
	return _strip_bottom(hud, TOP_FALLBACK, 0)

func _strip_bottom(n: Node, y: float, depth: int) -> float:
	for c in n.get_children():
		if c == self:
			continue
		var ct := c as Control
		if ct == null:
			if depth < 3:
				y = _strip_bottom(c, y, depth + 1)
			continue
		if not ct.visible:
			continue
		var r: Rect2 = ct.get_global_rect()
		if r.size.x <= 140.0 and r.size.y <= 140.0:
			if r.position.x < 60.0 and r.end.x > 0.0 and r.position.y < 260.0 and r.size.y > 8.0:
				y = maxf(y, r.end.y + CHIP_GAP)
		elif depth < 3 and r.position.x < 60.0 and r.position.y < 260.0:
			y = _strip_bottom(ct, y, depth + 1)
	return y

func _style(border: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.07, 0.06, 0.05, 0.94)
	st.border_color = border
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.content_margin_left = 10; st.content_margin_right = 10
	st.content_margin_top = 6; st.content_margin_bottom = 6
	return st

func _key_badge(text: String) -> Label:
	var key := Label.new()
	key.name = "Key"
	key.text = text
	key.add_theme_font_size_override("font_size", 14)
	key.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
	var kst := StyleBoxFlat.new()
	kst.bg_color = Color(0.22, 0.18, 0.10)
	kst.border_color = Color(1.0, 0.85, 0.40)
	kst.set_border_width_all(2)
	kst.set_corner_radius_all(4)
	kst.content_margin_left = 7; kst.content_margin_right = 7
	kst.content_margin_top = 1; kst.content_margin_bottom = 1
	key.add_theme_stylebox_override("normal", kst)
	key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return key

## ── ТАБЛИЧКА СЛЕВА ─────────────────────────────────────────────────────────
func _plaque_build(id: String, open: bool) -> void:
	_plaque_drop()
	var t: Array = TIPS[id]
	plaque = PanelContainer.new()
	plaque.name = "Tip_" + id
	_plaque_style = _style(Color(0.86, 0.70, 0.32))
	plaque.add_theme_stylebox_override("panel", _plaque_style)
	plaque.mouse_filter = Control.MOUSE_FILTER_STOP
	_plaque_id = id
	_plaque_open = open
	_key_lbl = null
	if not open:
		# Свёрнутая: значок клавиши и короткая подпись; клик раскрывает
		plaque.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		plaque.tooltip_text = "Клик — раскрыть подсказку"
		plaque.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
					and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				expand())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plaque.add_child(row)
		_key_lbl = _key_badge(String(t[0]))
		row.add_child(_key_lbl)
		var cap := Label.new()
		cap.text = String(t[1]) + "  ▸"
		cap.add_theme_font_size_override("font_size", 13)
		cap.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cap)
	else:
		plaque.custom_minimum_size = Vector2(OPEN_W, 0)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		plaque.add_child(col)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		col.add_child(head)
		head.add_child(_key_badge(String(t[0])))
		var cap2 := Label.new()
		cap2.text = String(t[1])
		cap2.add_theme_font_size_override("font_size", 14)
		cap2.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
		cap2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(cap2)
		# Красный крестик в углу
		var x := Button.new()
		x.name = "CloseX"
		x.text = "✕"
		x.focus_mode = Control.FOCUS_NONE
		x.custom_minimum_size = Vector2(24, 24)
		x.add_theme_font_size_override("font_size", 14)
		x.add_theme_color_override("font_color", Color(1, 1, 1))
		for sn in ["normal", "hover", "pressed"]:
			var xs := StyleBoxFlat.new()
			xs.bg_color = Color(0.86, 0.14, 0.12) if sn == "hover" else Color(0.72, 0.10, 0.09)
			xs.set_corner_radius_all(4)
			x.add_theme_stylebox_override(sn, xs)
		x.pressed.connect(func(): _plaque_close(true))
		head.add_child(x)
		var body := Label.new()
		body.name = "Body"
		body.text = String(t[2])
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(OPEN_W - 24.0, 0)
		body.add_theme_font_size_override("font_size", 14)
		body.add_theme_color_override("font_color", Color(0.92, 0.92, 0.94))
		col.add_child(body)
		var ok := Button.new()
		ok.name = "OkButton"
		ok.text = "Окей"
		ok.focus_mode = Control.FOCUS_NONE
		ok.custom_minimum_size = Vector2(90, 28)
		ok.size_flags_horizontal = Control.SIZE_SHRINK_END
		ok.pressed.connect(func(): _plaque_close(true))
		col.add_child(ok)
	add_child(plaque)
	plaque.reset_size()
	_top_cache = _left_top()
	plaque.position = Vector2(_left_x(), _top_cache)
	_plaque_left = CHIP_SEC
	_blink = 0.0
	# Раскрытая по клику встаёт сразу; свёрнутая — всплывает
	_plaque_age = APPEAR_SEC if open else 0.0
	plaque.modulate.a = 1.0 if open else 0.0
	if not shown.has(id):
		shown[id] = true
		AudioManager.play_ui("menu_button")

## Раскрыть свёрнутую табличку (клик по ней; стендам — напрямую)
func expand() -> void:
	if plaque == null or not is_instance_valid(plaque) or _plaque_open:
		return
	AudioManager.play_ui("menu_tab")
	_plaque_build(_plaque_id, true)

func _plaque_drop() -> void:
	if plaque != null and is_instance_valid(plaque):
		remove_child(plaque)
		plaque.queue_free()
	plaque = null
	_key_lbl = null
	_plaque_style = null

## by_player — «Окей» или крестик: в этой партии больше не показываем
func _plaque_close(by_player: bool) -> void:
	if by_player and _plaque_id != "":
		dismissed[_plaque_id] = true
		AudioManager.play_ui("menu_close")
	_plaque_drop()
	_plaque_id = ""
	_plaque_open = false
	_gap_until_ms = Time.get_ticks_msec() + int(gap_sec * 1000.0)
	_want_id = ""

## ── ОКНО СХЕМ СТРОЯ ────────────────────────────────────────────────────────
## Мини-картинка строя: точки-бойцы. wide — две длинные шеренги, иначе —
## три глубоких блока-коробочки
class FrontPic extends Control:
	var wide: bool = true
	var active: bool = false
	func _init(w: bool) -> void:
		wide = w
		custom_minimum_size = Vector2(150, 74)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var bg := Color(0.16, 0.14, 0.08, 0.95) if active else Color(0.10, 0.10, 0.12, 0.9)
		var edge := Color(1.0, 0.85, 0.30) if active else Color(0.36, 0.36, 0.42)
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		draw_rect(Rect2(Vector2.ZERO, size), edge, false, 2.0)
		var dot := Color(1.0, 0.88, 0.25) if active else Color(0.72, 0.68, 0.48)
		var cx: float = size.x * 0.5
		var cy: float = size.y * 0.5
		if wide:
			for r in range(2):
				for c in range(16):
					draw_rect(Rect2(cx + (float(c) - 7.5) * 8.0 - 2.5, cy + (float(r) - 0.5) * 9.0 - 2.5, 5, 5), dot)
		else:
			for b in range(3):
				for r2 in range(5):
					for c2 in range(4):
						draw_rect(Rect2(cx + (float(b) - 1.0) * 42.0 + (float(c2) - 1.5) * 8.0 - 2.5,
							cy + (float(r2) - 2.0) * 9.0 - 2.5, 5, 5), dot)

func _front_show() -> bool:
	if _front != null and is_instance_valid(_front):
		return true
	if _front_shows >= FRONT_MAX_SHOWS:
		return false
	_front_shows += 1
	shown["front"] = true
	# Свёрнутая табличка слева уступает окну (не два совета разом)
	if plaque != null and is_instance_valid(plaque) and not _plaque_open:
		_plaque_close(false)
	_front = PanelContainer.new()
	_front.name = "Tip_front"
	_front.add_theme_stylebox_override("panel", _style(Color(1.0, 0.85, 0.30)))
	# Игрок держит ПКМ — окно мышь не ловит
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.custom_minimum_size = Vector2(FRONT_W, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.add_child(col)
	# Заголовок: «Для развёртывания войск нажмите [1] и [2]» — клавиши значками
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	head.add_child(_tip_text("Body", "Для развёртывания войск нажмите"))
	head.add_child(_key_badge("1"))
	head.add_child(_tip_text("And", "и"))
	head.add_child(_key_badge("2"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	_front_pics.clear()
	for i in range(2):
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cell)
		var pic := FrontPic.new(i == 0)
		cell.add_child(pic)
		_front_pics.append(pic)
		var cap := Label.new()
		cap.text = "[1] широкий фронт" if i == 0 else "[2] глубокий фронт"
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_theme_font_size_override("font_size", 13)
		cap.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(cap)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	foot.add_child(_key_badge("3"))
	foot.add_child(_tip_text("Third", "сменить расстановку родов войск (6 вариантов по кругу)"))
	add_child(_front)
	_front.reset_size()
	var vs: Vector2 = get_viewport_rect().size
	_front.position = Vector2(roundf((vs.x - _front.size.x) * 0.5), 64.0)
	return true

func _tip_text(node_name: String, text: String) -> Label:
	var l := Label.new()
	l.name = node_name
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.92, 0.92, 0.94))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## ── СООБЩЕНИЕ О РАССТАНОВКЕ [3] ────────────────────────────────────────────
## Клавиша [3] крутит шесть расстановок (Formations.PRESETS); при смене —
## компактная плашка «[3] Расстановка N/6: название — состав», гаснет сама
const _Formations := preload("res://scripts/Formations.gd")
func _preset_tick(delta: float) -> void:
	var main = GameManager.main
	if main != null and is_instance_valid(main):
		var sm = main.get("selection_manager")
		if sm != null and is_instance_valid(sm):
			var f: int = int(sm.get("formation_front"))
			if _preset_seen < 0:
				_preset_seen = f
			elif f != _preset_seen:
				_preset_seen = f
				preset_show(f)
	if _preset == null or not is_instance_valid(_preset):
		return
	_preset_left -= delta
	if _preset_left <= 0.0:
		remove_child(_preset)
		_preset.queue_free()
		_preset = null
		return
	var age: float = PRESET_SEC - _preset_left
	_preset.modulate.a = minf(minf(age / 0.2, 1.0), minf(_preset_left / 0.5, 1.0))

func preset_show(idx: int) -> void:
	if _preset != null and is_instance_valid(_preset):
		remove_child(_preset)
		_preset.queue_free()
	var pr: Dictionary = _Formations.preset(idx)
	_preset = PanelContainer.new()
	_preset.name = "PresetToast"
	_preset.add_theme_stylebox_override("panel", _style(Color(1.0, 0.85, 0.30)))
	_preset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preset.add_child(row)
	row.add_child(_key_badge("3"))
	var cap := Label.new()
	cap.name = "Cap"
	cap.text = "Расстановка %d/%d: %s" % [posmod(idx, _Formations.PRESETS.size()) + 1,
		_Formations.PRESETS.size(), String(pr["name"])]
	cap.add_theme_font_size_override("font_size", 15)
	cap.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(cap)
	row.add_child(_tip_text("Desc", "— " + preset_desc(idx)))
	add_child(_preset)
	_preset.reset_size()
	var vs: Vector2 = get_viewport_rect().size
	var y: float = 64.0
	if _front != null and is_instance_valid(_front):
		y = _front.position.y + _front.size.y + 8.0
	_preset.position = Vector2(roundf((vs.x - _preset.size.x) * 0.5), y)
	_preset_left = PRESET_SEC
	_preset.modulate.a = 0.0

## Состав расстановки для плашки. С ручкой form_preset_keep_mode (ТЗ 20.11.2026,
## п. 1) геометрию задаёт выбор [1]/[2], а не расстановка: своё «широкий фронт /
## глубокий строй» из описания снимается, дописывается текущий выбор
func preset_desc(idx: int) -> String:
	var desc: String = String(_Formations.preset(idx)["desc"])
	if not _OptTT.form_preset_keep_mode:
		return desc
	var parts: Array = []
	for p in desc.split(" · "):
		if p != "широкий фронт" and p != "глубокий строй":
			parts.append(p)
	var deep := false
	var main = GameManager.main
	if main != null and is_instance_valid(main):
		var sm = main.get("selection_manager")
		if sm != null and is_instance_valid(sm):
			deep = int(sm.formation_mode) == int(sm.FORM_DEEP)
	parts.append("[2] глубокий фронт" if deep else "[1] широкий фронт")
	return " · ".join(PackedStringArray(parts))

func _front_mark(mode: int) -> void:
	if _front == null or not is_instance_valid(_front):
		return
	for i in range(_front_pics.size()):
		var pic: FrontPic = _front_pics[i]
		var act: bool = (mode == 1) == (i == 0)
		if pic.active != act:
			pic.active = act
			pic.queue_redraw()

func _front_hide() -> void:
	if _front != null and is_instance_valid(_front):
		remove_child(_front)
		_front.queue_free()
	_front = null
	_front_pics.clear()

## Стендам: id подсказки на экране ("" — пусто); окно схем — "front"
func current() -> String:
	if plaque != null and is_instance_valid(plaque):
		return _plaque_id
	if _front != null and is_instance_valid(_front):
		return "front"
	return ""

func is_open() -> bool:
	return plaque != null and is_instance_valid(plaque) and _plaque_open
