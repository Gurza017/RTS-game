extends Control
## ГРАФИК ЧИСЛЕННОСТИ АРМИЙ В ОКНЕ ДОМА (ТЗ 13.11.2026).
## Рисует историю scripts/ui/ArmyHistory.gd через _draw: три линии (игрок
## синим, красный ИИ красным, орда зелёным), лёгкая сетка, подписи минут по
## низу и численности слева. Перерисовка — только по смене версии истории
## (HallOfFame.refresh раз в полсекунды зовёт sync), не покадрово.

const COL_BG := Color(0.07, 0.05, 0.035, 0.92)
const COL_FRAME := Color(0.62, 0.50, 0.26, 0.85)
const COL_GRID := Color(0.85, 0.72, 0.42, 0.13)
const COL_AXIS := Color(0.85, 0.72, 0.42, 0.55)
const COL_TEXT := Color(0.78, 0.74, 0.64)
const SIDE_COL := [Color(0.38, 0.62, 1.0), Color(0.95, 0.32, 0.26), Color(0.48, 0.86, 0.36)]
const PAD_L := 40.0
const PAD_R := 10.0
const PAD_T := 24.0
const PAD_B := 20.0
const FS := 11

const SIDE_NAME := ["Вы", "Красные", "Орда"]
const _GSc := preload("res://scripts/game_settings.gd")

## Цвет и имя стороны — по выбранным в партии цветам (ТЗ 26.11.2026, п. 3):
## ИИ за жёлтых — «Жёлтые» жёлтой линией, а не всегда «Красные»
func _side_col(k: int) -> Color:
	if k == 0 or k == 1:
		var c: String = GameManager.player_color if k == 0 else GameManager.ai_color
		return _GSc.color_tint(c).lerp(Color.WHITE, 0.25)
	return SIDE_COL[k]

func _side_name(k: int) -> String:
	if k == 1:
		var i: int = _GSc.COLORS.find(_GSc.normalize_color(GameManager.ai_color))
		if i >= 0:
			return String(_GSc.COLOR_LABELS[i])
	return String(SIDE_NAME[k])

var history: Node = null
## Живые числа сторон сейчас — для легенды
var live: PackedInt32Array = PackedInt32Array([0, 0, 0])
var _ver: int = -1

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

## Перерисовать, если в истории появились точки
func sync() -> void:
	var v: int = int(history.get("version")) if history != null and is_instance_valid(history) else -2
	if v != _ver:
		_ver = v
		queue_redraw()

## Живые числа для легенды; перерисовка — только если они сменились
func set_live(c: PackedInt32Array) -> void:
	if c != live:
		live = c
		_ver = -3
	sync()

## «Круглый» верх оси: 1-2-5 × 10^k не меньше v
static func nice_ceil(v: float) -> float:
	if v <= 0.0:
		return 10.0
	var e: float = pow(10.0, floor(log(v) / log(10.0)))
	for m in [1.0, 2.0, 2.5, 5.0, 10.0]:
		if m * e >= v - 0.0001:
			return m * e
	return 10.0 * e

## Шаг подписей минут: ~4-6 делений
static func nice_step(span: float) -> float:
	for s in [1.0, 2.0, 5.0, 10.0, 15.0, 20.0, 30.0, 60.0, 120.0]:
		if span / s <= 6.0:
			return s
	return 240.0

func _draw() -> void:
	var sz: Vector2 = size
	var font: Font = get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, sz), COL_BG, true)
	draw_rect(Rect2(Vector2(0.5, 0.5), sz - Vector2.ONE), COL_FRAME, false, 1.0)
	var plot := Rect2(PAD_L, PAD_T, sz.x - PAD_L - PAD_R, sz.y - PAD_T - PAD_B)
	var n: int = 0
	if history != null and is_instance_valid(history):
		n = int(history.call("size"))
	var t_max: float = 1.0
	var v_max: float = 10.0
	if n > 0:
		var times: PackedFloat32Array = history.get("times")
		t_max = maxf(1.0, times[n - 1])
		v_max = nice_ceil(float(int(history.call("peak"))) * 1.05)
	# Сетка и подписи численности: 0, ¼ … верх
	for i in range(5):
		var y: float = plot.end.y - plot.size.y * float(i) / 4.0
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), COL_GRID if i > 0 else COL_AXIS, 1.0)
		if i % 2 == 0:
			var s: String = _short(v_max * float(i) / 4.0)
			var w: float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
			draw_string(font, Vector2(plot.position.x - 5.0 - w, y + 4.0), s,
				HORIZONTAL_ALIGNMENT_LEFT, -1, FS, COL_TEXT)
	# Минуты по низу
	var st: float = nice_step(t_max)
	var m: float = 0.0
	while m <= t_max + 0.001:
		var x: float = plot.position.x + plot.size.x * m / t_max
		draw_line(Vector2(x, plot.position.y), Vector2(x, plot.end.y), COL_GRID, 1.0)
		var lab: String = "%d" % int(m)
		var lw: float = font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
		draw_string(font, Vector2(clampf(x - lw * 0.5, plot.position.x - 2.0, sz.x - lw - 2.0), sz.y - 5.0),
			lab, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, COL_TEXT)
		m += st
	draw_line(Vector2(plot.position.x, plot.position.y), Vector2(plot.position.x, plot.end.y), COL_AXIS, 1.0)
	var unit: String = "мин"
	var uw: float = font.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
	draw_string(font, Vector2(plot.end.x - uw, 16.0), unit,
		HORIZONTAL_ALIGNMENT_LEFT, -1, FS, Color(COL_TEXT, 0.6))
	if n < 2:
		var msg := "История копится…"
		var mw: float = font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(font, plot.get_center() + Vector2(-mw * 0.5, 4.0), msg,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
		_draw_legend(font, plot)
		return
	var tt: PackedFloat32Array = history.get("times")
	var cc: PackedInt32Array = history.get("counts")
	# Линии: сначала орда и красный, игрок поверх
	for side in [2, 1, 0]:
		var pts := PackedVector2Array()
		pts.resize(n)
		for i in range(n):
			pts[i] = Vector2(plot.position.x + plot.size.x * tt[i] / t_max,
				plot.end.y - plot.size.y * float(cc[i * 3 + side]) / v_max)
		var col: Color = _side_col(side)
		# Мягкая подложка под линией — та же линия шире и прозрачнее
		draw_polyline(pts, Color(col, 0.18), 5.0, true)
		draw_polyline(pts, col, 2.0, true)
		draw_circle(pts[n - 1], 3.0, col)
	_draw_legend(font, plot)

## Легенда в левом верхнем углу поля: плашка, цветной квадрат, имя и число
func _draw_legend(font: Font, plot: Rect2) -> void:
	var x: float = plot.position.x + 6.0
	var y: float = 4.0
	var w_all: float = 0.0
	var texts: Array = []
	for k in range(3):
		var s: String = "%s %d" % [_side_name(k), live[k] if k < live.size() else 0]
		texts.append(s)
		w_all += 12.0 + font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + 10.0
	draw_rect(Rect2(x - 4.0, y - 1.0, w_all, 16.0), Color(COL_BG, 0.85), true)
	for k in range(3):
		var col: Color = _side_col(k)
		draw_rect(Rect2(x, y + 4.0, 8.0, 8.0), col, true)
		draw_string(font, Vector2(x + 12.0, y + 12.0), String(texts[k]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, FS, col.lerp(Color.WHITE, 0.25))
		x += 12.0 + font.get_string_size(String(texts[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + 10.0

static func _short(v: float) -> String:
	if v >= 10000.0:
		return "%dк" % int(round(v / 1000.0))
	if v >= 1000.0 and fmod(v, 1000.0) != 0.0:
		return "%.1fк" % (v / 1000.0)
	if v >= 1000.0:
		return "%dк" % int(v / 1000.0)
	return "%d" % int(round(v))
