extends Node2D
class_name FormationPreview

var _slot_screen:  Array   = []   # Vector2 — позиции слотов в экранных координатах
var _facing_angle: float   = 0.0  # угол поворота треугольников (радианы)
var _line_a:       Vector2 = Vector2.ZERO
var _line_b:       Vector2 = Vector2.ZERO
var _active:       bool    = false

## ═══════════════════════════════════════════════════════════════════════════
## ПРИЗРАК ФОРМАЦИИ ПОСЛЕ КЛИКА (ТЗ 23.09.2026, п. 4)
## ═══════════════════════════════════════════════════════════════════════════
## Заказ: «в точке назначения мгновенно отображается призрак формации — не
## кружочки, а силуэты на местах, чтобы игрок видел, КАК встанут войска».
## Растяг ПКМ это и так показывает (_slot_screen выше), но у ОБЫЧНОГО клика
## растяга нет вовсе: приказ отдаётся и исчезает без следа.
##
## ЭТО ОТДЕЛЬНОЕ СОСТОЯНИЕ, А НЕ «show_formation с таймером». Причина: растяг
## и призрак живут ОДНОВРЕМЕННО — игрок успевает начать новый растяг, пока
## гаснет призрак прошлого приказа, и общий буфер точек затирался бы на
## полпути. Два набора точек, один _draw.
##
## ЦВЕТ ГАСНЕТ, А НЕ РАЗМЕР. Расползающийся строй читался бы как «войска
## разбегаются» — ровно противоположное тому, что показывают
var _ghost_screen: Array = []
var _ghost_angle: float = 0.0
var _ghost_left: float = 0.0
## Одиночки (рабочий, монах): вместо строя — расходящееся кольцо в точке.
## Строить «формацию из одного треугольника» бессмысленно, а отклик на клик
## нужен и им (заказ прямо просит «минималистичную плавную анимацию»)
var _ping_screen: Vector2 = Vector2.ZERO
var _ping_left: float = 0.0

const GHOST_SEC := 0.85          # сколько живёт призрак строя
const PING_SEC := 0.55           # сколько живёт кольцо одиночки
const PING_R0 := 5.0             # начальный радиус кольца, px
const PING_R1 := 22.0            # конечный
const PING_COL := Color(0.99, 0.94, 0.35, 0.9)
## ── ДВОЙНОЙ КЛИК (БЕГ) — ОДИН ПУЛЬСАР С ОТТЕНКОМ (ТЗ 29.09.2026, п. 3) ────
## Второй клик пары не перезапускает вспышку первого (прежде было два
## пульсара подряд), а перекрашивает её в цвет бега и досчитывает её время
const RUN_TINT := Color(1.0, 0.50, 0.18)
var _run_tint: bool = false
var run_flashes: int = 0          # стендам: сколько вспышек ушло в цвет бега
var flash_starts: int = 0         # стендам: сколько вспышек стартовало с нуля

## Показать призрак строя в точке приказа. slots — те же экранные точки, что
## и у растяга: раскладку считает вызывающий ТЕМ ЖЕ кодом, каким отдаёт приказ
var _ghost_t0: int = -100000
var _am_t0: int = -200000
func flash_formation(slots: Array, facing_angle_rad: float, run: bool = false) -> void:
	_ghost_t0 = Time.get_ticks_msec()
	if slots.is_empty():
		return
	_ghost_screen = slots
	_ghost_angle = facing_angle_rad
	_set_run_tint(run)
	if not (run and _ghost_left > 0.0):
		_ghost_left = GHOST_SEC
		flash_starts += 1
	visible = true
	set_process(true)
	queue_redraw()

## Кольцо в точке клика — для одиночек и для случая, когда строя нет
func flash_ping(screen_pos: Vector2, run: bool = false) -> void:
	_ping_screen = screen_pos
	_set_run_tint(run)
	if not (run and _ping_left > 0.0):
		_ping_left = PING_SEC
		flash_starts += 1
	visible = true
	set_process(true)
	queue_redraw()

## ── ЗНАК ЗАПРЕТА У КУРСОРА (ТЗ 15.12.2026, п. 2) ────────────────────────
## Приказ в скалу отклонён: красное кольцо с косой чертой, гаснет за FORBID_SEC
const FORBID_SEC := 0.9
const FORBID_R := 8.0    # ТЗ 18.12.2026: было 13 — знак крупнее курсора
const FORBID_COL := Color(0.92, 0.16, 0.12, 0.95)
var _forbid_screen: Vector2 = Vector2.ZERO
var _forbid_left: float = 0.0
var forbid_flashes: int = 0       # стендам

func flash_forbid(screen_pos: Vector2) -> void:
	_forbid_screen = screen_pos
	_forbid_left = FORBID_SEC
	forbid_flashes += 1
	visible = true
	set_process(true)
	queue_redraw()

func _draw_forbid() -> void:
	if _forbid_left <= 0.0:
		return
	var k: float = clampf(_forbid_left / FORBID_SEC, 0.0, 1.0)
	var col := FORBID_COL
	col.a *= minf(1.0, k * 2.0)
	var sh := Color(0.0, 0.0, 0.0, 0.55 * col.a)
	var c := _forbid_screen
	var d := Vector2(FORBID_R, -FORBID_R).normalized() * FORBID_R
	draw_arc(c, FORBID_R, 0.0, TAU, 24, sh, 4.0, true)
	draw_line(c - d, c + d, sh, 4.0, true)
	draw_arc(c, FORBID_R, 0.0, TAU, 24, col, 2.0, true)
	draw_line(c - d, c + d, col, 2.0, true)

func _set_run_tint(run: bool) -> void:
	_run_tint = run
	if run:
		run_flashes += 1

func _process(delta: float) -> void:
	# ПАУЗА ДЕРЖИТ ПРЕВЬЮ (ТЗ 15.12.2026, п. 2): узел живёт под ALWAYS-родителем
	# (SelectionManager), и призрак строя/вспышка [A] догорали за 1-2 с паузы —
	# снять скриншот расстановки было нельзя. На паузе сроки стоят
	if get_tree() != null and get_tree().paused:
		return
	var busy := false
	if _ghost_left > 0.0:
		_ghost_left -= delta
		busy = true
		if _ghost_left <= 0.0:
			_ghost_left = 0.0
			_ghost_screen = []
	if _ping_left > 0.0:
		_ping_left -= delta
		busy = true
		if _ping_left <= 0.0:
			_ping_left = 0.0
	if _am_tick(delta):
		busy = true
	if _forbid_left > 0.0:
		_forbid_left = maxf(_forbid_left - delta, 0.0)
		busy = true
	if busy:
		queue_redraw()
	else:
		# ГАСНЕМ ПОЛНОСТЬЮ: узел без дела не тикает и не перерисовывается.
		# Видимость при этом снимаем, только если и растяг не идёт — иначе
		# погасший призрак утащил бы за собой живое превью
		set_process(false)
		if not _active:
			visible = false
		queue_redraw()

func show_formation(slots: Array, facing_angle_rad: float, a: Vector2, b: Vector2) -> void:
	_slot_screen  = slots
	_facing_angle = facing_angle_rad
	_line_a       = a
	_line_b       = b
	_active       = true
	visible       = true
	queue_redraw()

## Рисуется ли превью растяга (жёлтые треугольники мест) — стендам и сроку
## подсказки (SelectionManager._form_hint_tick)
func preview_active() -> bool:
	return _active and not _slot_screen.is_empty()

func hide_all() -> void:
	_active = false
	# ВИДИМОСТЬ СНИМАЕТСЯ, ТОЛЬКО ЕСЛИ НЕЧЕГО ПОКАЗЫВАТЬ. hide_all зовётся по
	# отпусканию ПКМ — то есть ровно в тот миг, когда приказ отдан и призрак
	# ТОЛЬКО ЧТО зажёгся. Гаси мы узел безусловно, призрак не увидел бы никто
	if _ghost_left <= 0.0 and _ping_left <= 0.0 and _am_left <= 0.0 and _forbid_left <= 0.0:
		visible = false
	queue_redraw()

# ─────────────────────────────────────────────────────────────────────────────
# ТОЛЬКО ТРЕУГОЛЬНИКИ. Жёлтая полоса вдоль линии формации и крупная
# стрелка-ромб посередине убраны: полоса выглядела грубо и перечёркивала
# карту. Теперь при растягивании ПКМ игрок видит ровно то, что расставляет —
# по треугольнику на место каждого бойца, остриём в заданном направлении.
# ─────────────────────────────────────────────────────────────────────────────
const TRI_SIZE := 6.5
const TRI_FILL    := Color(0.99, 0.94, 0.35, 0.85)
const TRI_OUTLINE := Color(0.35, 0.28, 0.02, 0.75)

# ─────────────────────────────────────────────────────────────────────────────
# ВЕСЬ СТРОЙ — ДВА ВЫЗОВА ОТРИСОВКИ, А НЕ ДВА НА БОЙЦА
#
# Было: на каждое место draw_colored_polygon + draw_polyline, то есть 2N
# примитивов на кадр. На выделении в несколько сотен бойцов это сотни
# отдельных элементов канваса, и вместе с пересчётом на каждое событие мыши
# (см. SelectionManager._process) давало падение с 60 до 29 к/с при
# растягивании линии.
#
# Стало: все треугольники собираются в ОДИН индексированный массив и уходят
# одним canvas_item_add_triangle_array, а все контуры — одним draw_multiline.
# Картинка та же до пикселя: те же вершины, те же цвета, та же толщина.
#
# Вершины считаются БЕЗ Vector2.rotated() на каждую точку: синус и косинус
# угла общие для всего строя, поэтому берутся один раз до цикла
# ─────────────────────────────────────────────────────────────────────────────
func _draw() -> void:
	# ПРИЗРАК И КОЛЬЦО РИСУЮТСЯ ВСЕГДА, независимо от растяга: они и заведены
	# ради клика, у которого растяга нет
	_draw_am()
	_draw_forbid()
	# Призрак строя клика [A] не рисуется: его места считаны ДО очереди клика и
	# расходились с контурами отрядов (ТЗ 18.11.2026, письмо 13) — треугольники
	# [A] рисует сам маркер, по той же разметке, что и контур
	if _ghost_left > 0.0 and not (_am_left > 0.0 and absi(_ghost_t0 - _am_t0) < 400):
		var k: float = clampf(_ghost_left / GHOST_SEC, 0.0, 1.0)
		_draw_triangles(_ghost_screen, _ghost_angle, k * k, _run_tint)
	if _ping_left > 0.0:
		var t: float = 1.0 - clampf(_ping_left / PING_SEC, 0.0, 1.0)
		var r: float = PING_R0 + (PING_R1 - PING_R0) * t
		var col := PING_COL
		if _run_tint:
			col = Color(RUN_TINT.r, RUN_TINT.g, RUN_TINT.b, PING_COL.a)
		col.a *= (1.0 - t) * (1.0 - t)
		draw_arc(_ping_screen, r, 0.0, TAU, 24, col, 1.6, true)
	if not _active or _slot_screen.is_empty():
		return
	_draw_triangles(_slot_screen, _facing_angle, 1.0)

## Весь строй — два вызова отрисовки (разбор ниже). fade — доля непрозрачности
func _draw_triangles(slots: Array, angle: float, fade: float, run: bool = false) -> void:
	if slots.is_empty() or fade <= 0.01:
		return
	var _facing_angle_local := angle
	var s := TRI_SIZE
	var ca := cos(_facing_angle_local)
	var sa := sin(_facing_angle_local)
	# Три вершины треугольника в местных осях (остриё вверх)
	var lx0 := 0.0;         var ly0 := -s
	var lx1 := -s * 0.62;   var ly1 := s * 0.75
	var lx2 := s * 0.62;    var ly2 := s * 0.75
	# Поворот местных вершин — общий для всех мест
	var rx0 := lx0 * ca - ly0 * sa; var ry0 := lx0 * sa + ly0 * ca
	var rx1 := lx1 * ca - ly1 * sa; var ry1 := lx1 * sa + ly1 * ca
	var rx2 := lx2 * ca - ly2 * sa; var ry2 := lx2 * sa + ly2 * ca

	var fill := TRI_FILL
	if run:
		fill = Color(RUN_TINT.r, RUN_TINT.g, RUN_TINT.b, TRI_FILL.a)
	var outline := TRI_OUTLINE
	fill.a *= fade
	outline.a *= fade
	var n := slots.size()
	var pts := PackedVector2Array()
	pts.resize(n * 3)
	var cols := PackedColorArray()
	cols.resize(n * 3)
	var idx := PackedInt32Array()
	idx.resize(n * 3)
	# Контуры: draw_multiline рисует ОТДЕЛЬНЫЕ отрезки парами точек, поэтому на
	# треугольник приходится три пары
	var lines := PackedVector2Array()
	lines.resize(n * 6)
	for i in range(n):
		var c: Vector2 = slots[i]
		var a := Vector2(c.x + rx0, c.y + ry0)
		var b := Vector2(c.x + rx1, c.y + ry1)
		var d := Vector2(c.x + rx2, c.y + ry2)
		var o := i * 3
		pts[o] = a;      pts[o + 1] = b;      pts[o + 2] = d
		cols[o] = fill; cols[o + 1] = fill; cols[o + 2] = fill
		idx[o] = o;      idx[o + 1] = o + 1;  idx[o + 2] = o + 2
		var l := i * 6
		lines[l] = a;     lines[l + 1] = b
		lines[l + 2] = b; lines[l + 3] = d
		lines[l + 4] = d; lines[l + 5] = a
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), idx, pts, cols)
	draw_multiline(lines, outline, 1.0)

# ═════════════════════════════════════════════════════════════════════════════
# ВСПЫШКА ATTACK-MOVE (ТЗ 04.11.2026, п. 1)
# ═════════════════════════════════════════════════════════════════════════════
# «Звук клика и маркер на земле: скрещённые мечи или жёлтый контур центра
# масс». Обычный ход показывает призрак строя (треугольники) — у [A] он тот
# же, а поверх: ЖЁЛТЫЙ КОНТУР вокруг места, где встанет армия (выпуклая
# оболочка точек приказа с запасом AM_HULL_PAD), СЖИМАЕТСЯ к нему из
# AM_HULL_GROW — «сходимся сюда», — и СКРЕЩЁННЫЕ МЕЧИ в центре масс
# выскакивают с отскоком. Точки хранятся В МИРЕ и проецируются каждый кадр:
# маркер живёт дольше призрака, и камера за это время уезжает
var _am_world: PackedVector3Array = PackedVector3Array()
var _am_centre: Vector3 = Vector3.INF
var _am_left: float = 0.0
var _am_cam: Camera3D = null
var am_flashes: int = 0            # стендам: сколько вспышек [A] стартовало

const AM_SEC := 1.25
const AM_HULL_PAD := 0.7           # запас контура наружу от крайних мест отряда, м
## Сабли в точке клика — красные (письмо 17.11.2026)
const AM_SABRE_COL := Color(0.95, 0.16, 0.12, 0.97)
const AM_SABRE_STEEL := Color(1.0, 0.42, 0.34, 0.97)
var _am_hulls: Array = []          # по контуру (PackedVector3Array) на отряд
const AM_HULL_GROW := 1.35         # контур рождается шире и сжимается к 1.0
const AM_COL := Color(1.0, 0.86, 0.22, 0.95)
const AM_SHADOW := Color(0.20, 0.13, 0.0, 0.55)
const AM_SWORD_PX := 15.5          # полудлина клинка на экране, px

## ── МАРКЕР [A]: КОНТУР НА ОТРЯД И КРАСНЫЕ САБЛИ В ТОЧКЕ КЛИКА (17.11.2026) ──
## Было: один общий контур вокруг мест всей группы, сжимающийся к ним, и
## жёлтые мечи в центре масс — владелец: «неправильная разметка, выключи».
## Стало: groups — по массиву мест на КАЖДЫЙ отряд (его разметка по только
## что отданному приказу), у каждого свой чёткий жёлтый контур без сжатия —
## видно, как отряды встанут относительно друг друга; click — точка клика
## (или середина протянутой линии), в ней красные скрещённые сабли
func flash_attack(groups: Array, click: Vector3, cam: Camera3D, courses: Array = []) -> void:
	if cam == null or click == Vector3.INF:
		return
	_am_cam = cam
	_am_t0 = Time.get_ticks_msec()
	_am_click = Vector3(click.x, 0.5, click.z)
	_am_centre = _am_click
	set_attack_groups(groups, courses)
	_am_world = PackedVector3Array()
	_am_left = AM_SEC
	am_flashes += 1
	visible = true
	set_process(true)
	queue_redraw()

## Контуры отрядов идущей вспышки [A] (разметка дописывается очередью клика)
## courses — курс разметки каждого отряда (параллельно groups): с ним контур —
## ровный прямоугольник по строю, а треугольники мест смотрят по курсу
func set_attack_groups(groups: Array, courses: Array = []) -> void:
	_am_hulls = []
	_am_slots = []
	_am_dirs = []
	var best := INF
	_am_centre = _am_click
	for gi in range(groups.size()):
		var pts: Array = groups[gi]
		if pts.is_empty():
			continue
		var c := Vector3.ZERO
		for p in pts:
			c += p as Vector3
		c /= float(pts.size())
		var crs := Vector3.ZERO
		if gi < courses.size():
			crs = courses[gi]
			crs.y = 0.0
		if crs.length_squared() > 1e-6:
			crs = crs.normalized()
			var box: Array = _am_box(pts, crs)
			_am_hulls.append(box[0])
			c = box[1]
		else:
			_am_hulls.append(_am_hull(pts, Vector3(c.x, 0.5, c.z)))
		var wp := PackedVector3Array()
		for p3 in pts:
			wp.append(Vector3((p3 as Vector3).x, 0.5, (p3 as Vector3).z))
		_am_slots.append(wp)
		_am_dirs.append(crs)
		# Мечи — в центре зоны отряда, ближайшей к клику (а не поперёк контура)
		var d2: float = Vector2(c.x - _am_click.x, c.z - _am_click.z).length_squared()
		if d2 < best:
			best = d2
			_am_centre = Vector3(c.x, 0.5, c.z)
	queue_redraw()

var _am_click: Vector3 = Vector3.INF
var _am_slots: Array = []          # места отряда (PackedVector3Array) — треугольники
var _am_dirs: Array = []           # курс отряда (Vector3; ноль — неизвестен)

## Прямоугольник по строю: оси — курс и поперёк, запас AM_HULL_PAD. [контур, центр]
func _am_box(points: Array, crs: Vector3) -> Array:
	var ax := Vector3(-crs.z, 0.0, crs.x)
	var a0 := INF; var a1 := -INF; var c0 := INF; var c1 := -INF
	for p in points:
		var v: Vector3 = p
		var a: float = v.x * ax.x + v.z * ax.z
		var c: float = v.x * crs.x + v.z * crs.z
		a0 = minf(a0, a); a1 = maxf(a1, a); c0 = minf(c0, c); c1 = maxf(c1, c)
	a0 -= AM_HULL_PAD; a1 += AM_HULL_PAD; c0 -= AM_HULL_PAD; c1 += AM_HULL_PAD
	var out := PackedVector3Array()
	for q in [[a0, c0], [a1, c0], [a1, c1], [a0, c1]]:
		var w: Vector3 = ax * float(q[0]) + crs * float(q[1])
		out.append(Vector3(w.x, 0.5, w.z))
	var mid: Vector3 = ax * ((a0 + a1) * 0.5) + crs * ((c0 + c1) * 0.5)
	return [out, Vector3(mid.x, 0.5, mid.z)]

## Выпуклая оболочка точек по XZ с запасом наружу от центра. Меньше трёх
## точек — круг вокруг центра (одиночка, линия)
func _am_hull(points: Array, c: Vector3) -> PackedVector3Array:
	var flat := PackedVector2Array()
	for p in points:
		var v: Vector3 = p
		flat.append(Vector2(v.x, v.z))
	var out := PackedVector3Array()
	var hull := PackedVector2Array()
	if flat.size() >= 3:
		hull = Geometry2D.convex_hull(flat)
	if hull.size() < 4:
		# convex_hull замыкает контур (первая точка повторена) — меньше 4
		# значит вырожденный: все в линию или одна точка
		var r := AM_HULL_PAD * 2.0
		for p2 in flat:
			r = maxf(r, Vector2(p2.x - c.x, p2.y - c.z).length() + AM_HULL_PAD)
		for i in range(20):
			var a: float = TAU * float(i) / 20.0
			out.append(Vector3(c.x + cos(a) * r, 0.5, c.z + sin(a) * r))
		return out
	for i in range(hull.size() - 1):
		var h: Vector2 = hull[i]
		var d := Vector2(h.x - c.x, h.y - c.z)
		var l: float = d.length()
		if l > 0.01:
			h += d / l * AM_HULL_PAD
		out.append(Vector3(h.x, 0.5, h.y))
	return out

func _am_tick(delta: float) -> bool:
	if _am_left <= 0.0:
		return false
	_am_left -= delta
	if _am_left <= 0.0:
		_am_left = 0.0
		_am_world = PackedVector3Array()
		_am_hulls = []
		_am_slots = []
		_am_dirs = []
	return true

func _draw_am() -> void:
	if _am_left <= 0.0 or _am_cam == null or not is_instance_valid(_am_cam):
		return
	var t: float = 1.0 - clampf(_am_left / AM_SEC, 0.0, 1.0)
	# Гаснет только последняя треть — первые две трети маркер ярок
	var fade: float = clampf((1.0 - t) / 0.35, 0.0, 1.0)
	if _am_cam.is_position_behind(_am_centre):
		return
	var cs: Vector2 = _am_cam.unproject_position(_am_centre)
	# ── МЕСТА БОЙЦОВ: треугольники по той же разметке, что и контур, — всегда внутри ──
	for si in range(_am_slots.size()):
		var wp: PackedVector3Array = _am_slots[si]
		if wp.is_empty():
			continue
		var scr: Array = []
		var mid := Vector3.ZERO
		for w0 in wp:
			scr.append(_am_cam.unproject_position(w0))
			mid += w0
		mid /= float(wp.size())
		var ang := 0.0
		var dir: Vector3 = _am_dirs[si]
		if dir.length_squared() > 1e-6:
			ang = (_am_cam.unproject_position(mid + dir * 2.0) - _am_cam.unproject_position(mid)).angle() + PI * 0.5
		_draw_triangles(scr, ang, fade * 0.55)
	# ── КОНТУРЫ ОТРЯДОВ: чёткие, без сжатия ───────────────────────────────
	for hv in _am_hulls:
		var hull: PackedVector3Array = hv
		if hull.size() < 3:
			continue
		var pts := PackedVector2Array()
		for w in hull:
			pts.append(_am_cam.unproject_position(w))
		pts.append(pts[0])
		var sh := AM_SHADOW
		sh.a *= fade
		var col := AM_COL
		col.a *= fade
		draw_polyline(pts, sh, 4.0, true)
		draw_polyline(pts, col, 2.0, true)
	# ── СКРЕЩЁННЫЕ МЕЧИ: отскок 1.6 → 0.9 → 1.0 за первые 30 % ──────────────
	var p: float = clampf(t / 0.3, 0.0, 1.0)
	var pop: float = 1.0 + 0.6 * (1.0 - p) * (1.0 - p) - 0.1 * sin(p * PI)
	_draw_sword(cs, PI * 0.25, AM_SWORD_PX * pop, fade)
	_draw_sword(cs, -PI * 0.25, AM_SWORD_PX * pop, fade)

## Клинок крест-накрест: лезвие, гарда, рукоять. ang — наклон от вертикали
func _draw_sword(c: Vector2, ang: float, half: float, fade: float) -> void:
	var up := Vector2(sin(ang), -cos(ang))
	var side := Vector2(-up.y, up.x)
	var tip: Vector2 = c + up * half
	var hilt: Vector2 = c - up * half * 0.55
	var pommel: Vector2 = c - up * half
	var sh := AM_SHADOW
	sh.a *= fade
	var col := AM_SABRE_COL
	col.a *= fade
	var steel := AM_SABRE_STEEL
	steel.a *= fade
	# Тень-обводка
	draw_line(tip + Vector2(1, 1), pommel + Vector2(1, 1), sh, 4.0, true)
	# Лезвие (сталь) и рукоять (золото)
	draw_line(tip, hilt, steel, 2.2, true)
	draw_line(hilt, pommel, col, 2.2, true)
	# Гарда поперёк
	draw_line(hilt - side * half * 0.32, hilt + side * half * 0.32, col, 2.2, true)
	draw_circle(pommel, 1.6, col)
