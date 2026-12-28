extends Node
class_name SelectionManager
const _OptSys := preload("res://scripts/perf_config.gd")
const _BBPick := preload("res://scripts/BillboardUtil.gd")
## Тумблер «Баллисты на башнях» (курсор над башней с баллистой)
const _GSSel := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

const DRAG_THRESHOLD        := 6.0
const GROUP_DOUBLE_TAP_TIME := 0.35
const DOUBLE_CLICK_TIME     := 0.35  # сек — окно двойного клика ЛКМ
# Строй «плечом к плечу»: интервалы вдвое меньше прежних (было 1.0 / 1.1)
const UNIT_SPACING          := 0.58  # метров между юнитами в шеренге
const ROW_DEPTH             := 0.62  # метров между рядами

## Combined Arms: базовый класс раскладки по эшелонам (копейщики/лучники/
## мечники). Грузится через preload — новый файл, без class_name (см. шапку
## Formations.gd)
const _Formations := preload("res://scripts/Formations.gd")
## Разрыв между эшелонами разных типов войск, метры. Заметно больше ROW_DEPTH
## между шеренгами ОДНОГО отряда — это разные тактические линии, а не просто
## соседний ряд
const RANK_GAP              := 2.2

## ── ЗАПАС К РАСЧЁТНОМУ ГАБАРИТУ ОТРЯДА ─────────────────────────────────────
## Круг «той же площади, что и блок из n бойцов» — оценка снизу: реальный строй
## не идеальный круг, у него есть углы и неровный последний ряд. Полуторный
## запас оставляет форму узнаваемой и режет только настоящие выбросы.
## Меньше — и обычный прямоугольный строй начнёт сминаться в круг при каждом
## приказе; больше — и «колбаса» пролезет обратно (см. _issue_march_keeping_shape)
const SHAPE_CLAMP_SLACK := 1.5

## ═══════════════════════════════════════════════════════════════════════════
## РЕЖИМ АТАКИ ПО ПУТИ (клавиша A, ТЗ 23.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Нажали [A] — курсор становится прицелом, СЛЕДУЮЩИЙ клик (любой кнопкой)
## задаёт точку Attack-Move и режим гаснет. Второе нажатие [A] и Esc снимают
## режим, не отдавая приказа.
##
## ПОЧЕМУ ОДИН КЛИК, А НЕ «РЕЖИМ ДО ОТМЕНЫ». Так делают все RTS, и причина
## не в традиции: пока режим висит, ЛЮБОЙ клик игрока — это боевой приказ,
## включая клик по собственному рабочему или по кнопке панели. Один выстрел
## делает промах безобидным.
##
## ОДНО ПОЛЕ НА ВСЁ. Признак читают трое: обработчик клика (куда деть клик),
## HUD (подсветить кнопку [A]) и курсор. Второго признака заводить нельзя —
## разойдутся при первом же Esc
var attack_move_armed: bool = false
## Командир отрядных команд (S/C/A). Создаётся лениво: SelectionManager живёт
## и в стендах, которые про команды строя не знают вовсе
var _squad_commander: Node = null
const _SquadCommanderS := preload("res://scripts/SquadCommander.gd")

var camera: Camera3D
var selected_units: Array  = []
## ── ЧЬЕЙ СТОРОНОЙ УПРАВЛЯЕТ ВВОД (ТЗ 18.11.2026, песочница) ─────────────────
## В партии всегда игрок. В песочнице (free_control) сторона переключается
## сама: ЛКМ или рамка по отряду другой стороны — выделение и приказы уходят
## ей тем же вводом (ПКМ, [A], протяжка строя), без отдельных тумблеров
var ctl_fac: int = 0
## ── СЕТЬ (ТЗ 05.12.2026, scripts/net/NetSession.gd) ────────────────────────
## Клиент: приказ не исполняется у себя, а уходит хосту (net_sink получает
## словарь {op, pick|a|b|pos…}; выделение NetSession добавит само). Хост:
## net_pick подменяет выбор под курсором (_pick_at) и снимает проверку панели
## (_over_ui) на время переигрывания приказа клиента (net_replay)
var net_sink: Callable = Callable()
var net_pick: Dictionary = {}

## Переиграть приказ сетевого игрока: его бойцы на время — выделение, его
## сторона — ctl_fac; выбор под курсором — net_pick. Выделение хоста возвращается
func net_replay(fac: int, units: Array, msg: Dictionary) -> void:
	var keep_sel: Array = selected_units.duplicate()
	var keep_fac: int = ctl_fac
	var keep_am: bool = attack_move_armed
	selected_units.clear()
	_sel_set.clear()
	ctl_fac = fac
	for u in units:
		if u != null and is_instance_valid(u) and u is Unit and int((u as Unit).faction) == fac and not (u as Unit).is_dead() and not _sel_set.has(u):
			selected_units.append(u)
			_sel_set[u] = true
	var op: String = String(msg.get("op", ""))
	var pk: Variant = msg.get("pick")
	net_pick = pk if pk is Dictionary else {}
	if net_pick.is_empty() and (op == "rmb" or op == "amclick"):
		net_pick = {"target": null, "position": msg.get("pos", Vector3.ZERO)}
	# Строй клиента едет с приказом (ручка net_guard): на время переигровки
	var keep_fm: int = formation_mode
	var keep_ff: int = formation_front
	if msg.has("fm"):
		formation_mode = FORM_DEEP if int(msg["fm"]) == FORM_DEEP else FORM_WIDE
	if msg.has("ff"):
		formation_front = clampi(int(msg["ff"]), 0, FRONT_KINDS - 1)
	if not selected_units.is_empty():
		match op:
			"disband":
				disband_selected()
			"rmb":
				attack_move_armed = false
				_handle_right_click(Vector2.ZERO, bool(msg.get("run", false)))
			"amclick":
				attack_move_armed = true
				_consume_attack_move_click(Vector2.ZERO)
			"line":
				_execute_line_formation(msg.get("a", Vector3.ZERO), msg.get("b", Vector3.ZERO), bool(msg.get("keep_am", false)))
			"amline":
				attack_move_line(msg.get("a", Vector3.ZERO), msg.get("b", Vector3.ZERO))
			"world":
				order_at_world(msg.get("pos", Vector3.ZERO), bool(msg.get("am", false)))
			"halt":
				halt_selection()
			"stance":
				set_selection_stance(String(msg.get("id", "")))
	net_pick = {}
	formation_mode = keep_fm
	formation_front = keep_ff
	selected_units.clear()
	_sel_set.clear()
	ctl_fac = keep_fac
	attack_move_armed = keep_am
	for u in keep_sel:
		if u != null and is_instance_valid(u):
			selected_units.append(u)
			_sel_set[u] = true
	_sel_ver += 1
var free_control: bool = false
var free_switches: int = 0

func _free_switch(fac: int) -> void:
	if fac == ctl_fac:
		return
	_clear_selection()
	clear_recon()
	ctl_fac = fac
	free_switches += 1

## Чья сторона попала в рамку: своя, если есть; иначе первая другая с бойцом в ней
func _box_faction(rect: Rect2) -> int:
	var order: Array = [ctl_fac]
	for f in range(Constants.FACTION_COUNT):
		if f != ctl_fac:
			order.append(f)
	for f2 in order:
		for unit in get_tree().get_nodes_in_group(Constants.unit_group(int(f2))):
			if not is_instance_valid(unit) or (unit as Unit).is_dead() or (unit as Unit).garrisoned:
				continue
			var up: Vector3 = (unit as Node3D).global_position
			if camera.is_position_behind(up):
				continue
			if rect.has_point(camera.unproject_position(up)):
				return int(f2)
	return ctl_fac
## ── ЧЛЕНСТВО В ВЫДЕЛЕНИИ — СЛОВАРЁМ, А НЕ ПОИСКОМ ПО МАССИВУ ────────────────
## Тот же набор, что и selected_units, но ключами. Заведён ради одной строки:
## `_select_one` проверяла `node in selected_units`, то есть ЛИНЕЙНЫМ перебором
## всего выделения на каждого добавляемого бойца. Выделение армии целиком
## разворачивается по отрядам (клик по бойцу тянет весь его отряд), поэтому
## добавлений столько же, сколько бойцов, и стоимость выходила квадратичной.
## Замер (qa_fps, 2000 бойцов): разбор одного «выделить всё» — 1271 мс, то есть
## полторы секунды намертво замершей игры. Со словарём — единицы миллисекунд.
##
## Правится ТОЛЬКО вместе с selected_units и только в четырёх местах:
## _select_one, _purge_invalid, keep_only_type, _clear_selection
var _sel_set: Dictionary = {}
var drag_start: Vector2    = Vector2.ZERO
var drag_rect_ui: ColorRect

# ── Горячие группы ────────────────────────────────────────────────────────────
var _groups: Array = [[], [], [], [], [], [], [], [], []]
var _last_group_pressed:    int   = -1
var _last_group_press_time: float = 0.0

# ── ПКМ-формация ─────────────────────────────────────────────────────────────
var _rmb_down:         bool    = false
var _rmb_screen_start: Vector2 = Vector2.ZERO

## ── СВЁРТКА СОБЫТИЙ МЫШИ ДЛЯ ПРЕДПРОСМОТРА СТРОЯ ───────────────────────────
## Событий движения приходит больше, чем кадров; считать построение на каждое —
## чистая переплата. Копим последнюю точку и обрабатываем её раз в кадр
## ── РЕЖИМ ПОСТРОЕНИЯ ПРИ РАСТЯГЕ ПКМ (заказ спринта 17) ────────────────────
## Пока зажата и растянута ПКМ, клавиши 1/2/3 переключают геометрию:
##   [1] ШИРОКИЙ ФРОНТ — минимальная глубина, максимальная ширина (прежняя
##       раскладка по линии); [2] КОРОБОЧКА — блоки отрядов идут сеткой, ширину
##       и глубину блока задаёт его доля протяжки (ТЗ 20-21.10.2026); [3] ИНВЕРТОР — переворот порядка эшелонов
##       (копейщики ↔ мечники) поверх текущей геометрии.
## РЕЖИМ ЗАПОМИНАЕТСЯ между растягами и переживает смену выделения: игрок
## выбрал коробочку — следующий растяг тоже коробочка, пока он сам не нажмёт
## [1]. Превью перерисовывается тем же кадром (см. _formation_key), а текущий
## режим показан в верхней панели — иначе запомненный строй читается как
## самоволка игры (разбор — у места, где раньше стоял сброс)
const FORM_WIDE := 1
const FORM_DEEP := 2
var formation_mode: int = FORM_WIDE
## ── [3] — АВАНГАРД ПО КРУГУ (спринт 19): 0 копейщики, 1 мечники, 2 лучники
## впереди, остальные эшелоны — по Formations.rank_order. Прежний инвертор
## (два состояния) снят заказом владельца
var formation_front: int = 0
const FRONT_KINDS := 6    # шесть расстановок Formations.PRESETS (ТЗ 18.11.2026)
## Просвет между рядами блоков коробочки (метры, вдоль курса)
const DEEP_ROW_GAP := 2.0
## Сколько раз стенд/интерфейс переключали режим — для qa_formation_keys
var formation_key_presses: int = 0
## ── ПОДСКАЗКА ПОЗИЦИЙ ВНЕ РАСТЯГА ГАСНЕТ САМА (ТЗ 20.11.2026, четвёртое
## письмо, п. 1, ручка form_hint_auto_off) ── Жёлтые треугольники строя
## рисуются, пока тянется ПКМ, и снимаются по отпусканию. Но клик по плитке
## [1]/[2]/[3] над картой (вне растяга) перерисовывал превью от точки ПРОШЛОЙ
## протяжки — и оно висело на месте, где отряды уже встали, до следующего
## отпускания ПКМ, то есть вечно; то же — если отпускание съела панель.
## Теперь превью без живого растяга — подсказка: гаснет через FORM_HINT_SEC
const FORM_HINT_SEC := 5.0
var _fp_hint_t0: int = -1
## Стендам: сколько раз подсказку погасил срок
var form_hint_offs: int = 0

func _form_hint_tick() -> void:
	if not _OptSys.form_hint_auto_off or _fp == null or not _fp.preview_active():
		_fp_hint_t0 = -1
		return
	# Живой растяг: ПКМ ещё зажата. «Растяг» без зажатой кнопки — отпускание
	# съел интерфейс; тогда срок идёт, как у подсказки
	if _rmb_drag_active() and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_fp_hint_t0 = -1
		return
	# На паузе подсказка не гаснет (ТЗ 15.12.2026, п. 2): срок считается заново
	# после снятия паузы
	if get_tree().paused:
		_fp_hint_t0 = -1
		return
	var now: int = Time.get_ticks_msec()
	if _fp_hint_t0 < 0:
		_fp_hint_t0 = now
		return
	if float(now - _fp_hint_t0) >= FORM_HINT_SEC * 1000.0:
		_fp.hide_all()
		_fp_pending = false
		_fp_hint_t0 = -1
		form_hint_offs += 1

## Растяг ПКМ уже длиннее DRAG_THRESHOLD (маркеры на экране)
var _rmb_dragging: bool = false

var _fp_pending: bool    = false
var _fp_mouse:   Vector2 = Vector2.ZERO
var _fp_last:    Vector2 = Vector2(-1e9, -1e9)
## Сдвиг курсора, меньше которого пересчитывать нечего: треугольники сместятся
## меньше чем на пиксель, а стоит это полного перестроения раскладки
const FP_MIN_MOVE_SQ := 4.0
var _rmb_world_start:  Vector3 = Vector3.ZERO

# ── Двойной ПКМ = БЕГ ────────────────────────────────────────────────────────
## Время и экранная точка предыдущего одиночного ПКМ-клика. Второй клик в то же
## место в пределах RMB_DOUBLE_TIME включает бег (Unit.sprinting).
## Проверяется именно ЭКРАННАЯ точка, а не мировая: камера за 0.35 с сдвинуться
## успевает, и мировые координаты двух кликов «в одно место» разъезжаются
var _last_rmb_time: float   = -10.0
var _last_rmb_pos:  Vector2 = Vector2(-9999.0, -9999.0)
## Окно двойного клика ПКМ. Отдельная константа, а не общий DOUBLE_CLICK_TIME:
## это разные жесты, и подкручивать их приходится независимо
const RMB_DOUBLE_TIME := 0.35
## Насколько далеко по экрану может уехать второй клик, чтобы он всё ещё считался
## двойным. Заметно больше DRAG_THRESHOLD — мышь при быстром двойном щелчке
## всегда чуть смещается
const RMB_DOUBLE_SLOP := 24.0

# ── Двойной клик ЛКМ ─────────────────────────────────────────────────────────
var _last_lmb_click_time: float = -10.0
var _last_lmb_click_id:   int   = 0
## ── ВЫДЕЛЕННЫЕ ОВЦЫ (ТЗ 19.09.2026, блок 2) ────────────────────────────────
## Овца — не боец: в selected_units не входит (панель и приказы её не видят,
## ПКМ ей ничего не приказывает по построению — пустое выделение приказов не
## отдаёт), а живёт в своём списке. ЛКМ — подсветить, двойной ЛКМ — всё стадо
## того же загона (Sheep.flock_mates), Delete — утилизировать (Sheep.dispose).
## Выделяются только овцы игрока (owner_faction): дикое стадо тролля — нет
var selected_sheep: Array = []
var _last_sheep_click_id: int = 0
var _last_sheep_click_time: float = -10.0
## Стендам: сколько овец утилизировано клавишей Delete
var sheep_disposed: int = 0

func _clear_sheep_selection() -> void:
	for s in selected_sheep:
		if s != null and is_instance_valid(s) and s.has_method("set_selected"):
			s.call("set_selected", false)
	selected_sheep.clear()

func _sheep_selectable(s) -> bool:
	if s == null or not (s is Node) or not is_instance_valid(s):
		return false
	if not (s as Node).is_in_group("sheep"):
		return false
	if bool(s.get("eaten")):
		return false
	return int(s.get("owner_faction")) == ctl_fac

func _select_sheep(s) -> void:
	if not _sheep_selectable(s) or selected_sheep.has(s):
		return
	selected_sheep.append(s)
	s.call("set_selected", true)

## Клик по овце: одиночный — она одна, двойной — всё её стадо
func _click_sheep(s, additive: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var is_double: bool = s.get_instance_id() == _last_sheep_click_id \
		and (now - _last_sheep_click_time) < DOUBLE_CLICK_TIME
	_last_sheep_click_time = now
	_last_sheep_click_id = s.get_instance_id()
	if not additive:
		_clear_sheep_selection()
	if is_double and s.has_method("flock_mates"):
		for m in s.call("flock_mates"):
			_select_sheep(m)
	_select_sheep(s)

## Delete: выделенные овцы исчезают мгновенно
func _dispose_selected_sheep() -> int:
	var n := 0
	var doomed: Array = selected_sheep.duplicate()
	_clear_sheep_selection()
	for s in doomed:
		if s == null or not is_instance_valid(s) or bool(s.get("eaten")):
			continue
		if s.has_method("dispose"):
			s.call("dispose")
			n += 1
	sheep_disposed += n
	return n
var _fp                        = null   # FormationPreview — нетипизировано, чтобы не зависеть от кэша классов

func setup(p_camera: Camera3D, p_drag_rect: ColorRect) -> void:
	camera       = p_camera
	drag_rect_ui = p_drag_rect
	drag_rect_ui.visible = false

	var cl := CanvasLayer.new()
	cl.layer = 9
	add_child(cl)
	# Грузим скрипт напрямую — не требует FormationPreview в global_script_class_cache
	var fp_script = load("res://scripts/FormationPreview.gd")
	if fp_script:
		_fp = fp_script.new()
		_fp.visible = false
		cl.add_child(_fp)

# ═════════════════════════════════════════════════════════════════════════════
# ЖЕСТ, НАЧАВШИЙСЯ НА ИНТЕРФЕЙСЕ, МИРА НЕ КАСАЕТСЯ
#
# ЗДЕСЬ БЫЛА ПРИЧИНА «панель кузницы закрывается от любого клика внутри неё».
#
# Нажатие по кнопке (вкладка, узел улучшения) или по фону панели ПОГЛОЩАЕТ сам
# интерфейс, и до _unhandled_input оно не доходит вовсе. А drag_start писался
# ТОЛЬКО там — то есть оставался от прошлого клика по карте, где-нибудь за
# полэкрана. Стоило до обработчика добраться отпусканию, как расстояние
# «начало → конец» оказывалось огромным, клик уезжал в ветку РАМКИ ВЫДЕЛЕНИЯ,
# а она проверяла «это интерфейс?» по НАЧАЛЬНОЙ точке — то есть по той самой
# точке на карте. Проверка честно отвечала «нет», рамка отрабатывала, выделение
# слетало, кузница закрывалась. Геометрия панели тут ни при чём: сравнивалась
# не та точка.
#
# Поэтому точка нажатия пишется в _input(): он получает событие ДО интерфейса и
# ничего не поглощает, так что drag_start верен ВСЕГДА — и когда нажали по
# карте, и когда по кнопке. Заодно сразу запоминаем, был ли сам нажим над
# интерфейсом: этого хватает, чтобы отбросить весь жест целиком, каким бы
# длинным ни оказалось «перетаскивание».
# ═════════════════════════════════════════════════════════════════════════════
## Нажатие ЛКМ пришлось на интерфейс — отпускание мира не касается
var _press_over_ui: bool = false
## ЛКМ нажата и ещё не отпущена (жест идёт); кадр, в котором рамку уже исполнил _input
var _lmb_gesture: bool = false
var _box_done_frame: int = -1

func _input(event: InputEvent) -> void:
	# ── РАМКА РИСУЕТСЯ ОТСЮДА (ТЗ 27.11.2026, box_select_figure) ────────────
	# Движение мыши над панелью съедает GUI, до _unhandled_input оно не
	# доходит: рамка, заведённая в поле, «замерзала» у края панели, а
	# отпускание над кнопкой панели (MOUSE_FILTER_STOP) терялось вовсе
	if _OptSys.box_select_figure and camera != null and drag_rect_ui != null:
		var mm := event as InputEventMouseMotion
		if mm != null:
			if _lmb_gesture and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and not _press_over_ui \
					and not attack_move_armed and not GameManager.relic_mgr().armed:
				if drag_start.distance_to(mm.position) > DRAG_THRESHOLD:
					_update_drag_rect(drag_start, mm.position)
			return
		var mr := event as InputEventMouseButton
		if mr != null and not mr.pressed and mr.button_index == MOUSE_BUTTON_LEFT:
			# Отпускание над панелью после рамки из поля: GUI его съест —
			# рамку исполняем здесь. Клик (без растяга) идёт прежним путём
			var was: bool = _lmb_gesture
			_lmb_gesture = false
			# Отпускание, съеденное контролом вне панелей (мини-карта), рамку на экране не оставляет
			drag_rect_ui.set_deferred("visible", false)
			if was and drag_rect_ui.visible and not _press_over_ui and _over_ui(mr.position) \
					and not attack_move_armed and not GameManager.relic_mgr().armed \
					and drag_start.distance_to(mr.position) >= DRAG_THRESHOLD:
				drag_rect_ui.visible = false
				_handle_box_select(drag_start, mr.position, mr.shift_pressed)
				_box_done_frame = Engine.get_process_frames()
			return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		_lmb_gesture = true
	# Никаких set_input_as_handled: здесь только ЗАПОМИНАЕМ, но не перехватываем
	if mb.button_index == MOUSE_BUTTON_LEFT:
		drag_start = mb.position
		_press_over_ui = _over_ui(mb.position)
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		_rmb_press_over_ui = _over_ui(mb.position)

## То же самое для ПКМ: приказ не отдаётся, если жест начался на панели
var _rmb_press_over_ui: bool = false

func _unhandled_input(event: InputEvent) -> void:
	if camera == null:
		return

	# ── ВЫДАЧА РЕЛИКВИИ ВЗВЕДЕНА (ТЗ 10.10.2026, блок 5) ─────────────────────
	# ЛКМ по своему отряду — выдача, ПКМ и Esc — отмена. Стоит ПЕРВЫМ: во
	# взведённом режиме клик не выделяет и не приказывает
	if GameManager.relic_mgr().armed:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			GameManager.relic_mgr().arm(false)
			get_viewport().set_input_as_handled()
			return
		# ── КНОПКИ ПОМЕНЯЛИСЬ (ТЗ 24.10.2026, второе письмо, блок 1) ─────
		# «ПКМ — выдать отряду, ЛКМ/Esc — отмена»: ПКМ здесь и так значит
		# «приказ этому», а ЛКМ по пустому месту — «передумал». Промах ПКМ
		# (не свой отряд) взвод не снимает
		if event is InputEventMouseButton:
			var rmb := event as InputEventMouseButton
			if rmb.button_index == MOUSE_BUTTON_RIGHT:
				if not rmb.pressed and not _over_ui(rmb.position):
					var rt = _pick_at(rmb.position, Constants.LAYER_UNITS)["target"]
					if _OptSys.relic_hover_wide:
						var rsid: int = relic_squad_at(rmb.position)
						var rm: Unit = _relic_member(rsid)
						if rm != null:
							rt = rm
					GameManager.relic_mgr().click_unit(rt)
				_rmb_down = false
				get_viewport().set_input_as_handled()
				return
			if rmb.button_index == MOUSE_BUTTON_LEFT and not rmb.pressed:
				drag_rect_ui.visible = false
				if _press_over_ui:
					_press_over_ui = false
					return
				if not _over_ui(rmb.position):
					GameManager.relic_mgr().arm(false)
				get_viewport().set_input_as_handled()
				return

	# ── РАСФОРМИРОВАТЬ ВЫДЕЛЕННОЕ (Delete) ───────────────────────────────────
	# Заказ владельца: побитый отряд должен убираться с поля одним нажатием, а
	# не доживать свой век обузой. Стоит ПЕРЕД горячими группами — там разбор
	# идёт по цифрам, и пересечься они не могут, но порядок здесь читается как
	# приоритет: клавиша уничтожения не должна проваливаться никуда дальше
	if event is InputEventKey and event.pressed and not event.echo 			and (event.keycode == KEY_DELETE or event.physical_keycode == KEY_DELETE):
		disband_selected()
		get_viewport().set_input_as_handled()
		return

	# ── КОМАНДЫ ОТРЯДУ: [S] ДЕРЖАТЬ · [C] ВОЛЬНО · [A] АТАКА ПО ПУТИ ─────────
	# (ТЗ 23.09.2026). СТОЯТ ПОСЛЕ Delete, НО ПЕРЕД ГОРЯЧИМИ ГРУППАМИ и перед
	# клавишами строя — с цифрами они не пересекаются, а порядок здесь читается
	# как приоритет. ПРОВЕРЯЕТСЯ physical_keycode, а не keycode: на русской
	# раскладке keycode у этих клавиш — «ы», «с» и «ф», и команда молча
	# переставала работать ровно тогда, когда игрок печатал в чате
	if event is InputEventKey and event.pressed and not event.echo \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not selected_units.is_empty():
		var pk: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		match pk:
			KEY_S:
				set_attack_move_armed(false)
				_squad_cmd().stand_ground(self)
				AudioManager.play_ui("order_move")
				_order_marker(3)
				_hud_refresh_cmds()
				get_viewport().set_input_as_handled()
				return
			KEY_C:
				set_attack_move_armed(false)
				_squad_cmd().at_ease(self)
				AudioManager.play_ui("order_move")
				_hud_refresh_cmds()
				get_viewport().set_input_as_handled()
				return
			KEY_A:
				set_attack_move_armed(not attack_move_armed)
				get_viewport().set_input_as_handled()
				return
			# [R] — «Яростная атака» выделенным мечникам (ТЗ 23.10.2026, п. 6)
			KEY_R:
				if _OptSys.rage_hotkeys_off:
					return
				var started := 0
				for sid_r in selected_squad_ids():
					if GameManager.squad_start_rage(int(sid_r), false):
						started += 1
				if started > 0:
					AudioManager.play_ui("menu_button")
					_hud_refresh_cmds()
				get_viewport().set_input_as_handled()
				return
			# [F1] ОТСТУПИТЬ В ЗАМОК (ТЗ 10.10.2026, блок 4): та же точка
			# входа, что у кнопки с замком на панели
			KEY_F1:
				var hud_f1 = GameManager.main.hud if GameManager.main != null else null
				if hud_f1 != null and hud_f1.has_method("_on_squad_cmd"):
					hud_f1._on_squad_cmd("F1")
				get_viewport().set_input_as_handled()
				return
			# [Backspace] ЭКСТРЕННАЯ ОСТАНОВКА (ТЗ 14.11.2026, п. 9)
			KEY_BACKSPACE:
				if halt_selection() > 0:
					AudioManager.play_ui("order_move")
					_hud_refresh_cmds()
				get_viewport().set_input_as_handled()
				return
			KEY_ESCAPE:
				if attack_move_armed:
					set_attack_move_armed(false)
					get_viewport().set_input_as_handled()
					return

	# ── КЛАВИШИ СТРОЯ ПРИ РАСТЯГЕ ПКМ (спринт 17) ─────────────────────────────
	# Стоит ПЕРЕД горячими группами: цифры 1-3 те же, и пока идёт растяг,
	# они означают геометрию строя, а не вызов группы
	if event is InputEventKey and event.pressed and not event.echo and _rmb_drag_active():
		if _formation_key(event.keycode):
			get_viewport().set_input_as_handled()
			return

	# ── Горячие группы ────────────────────────────────────────────────────────
	if event is InputEventKey and event.pressed and not event.echo:
		var grp := _key_to_group_index(event.keycode)
		if grp >= 0:
			if event.ctrl_pressed:
				_save_group(grp)
			else:
				_recall_group(grp)
			get_viewport().set_input_as_handled()
			return

	# ── Мышь ─────────────────────────────────────────────────────────────────
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				pass          # точку нажатия уже записал _input() — см. шапку выше
			else:
				var drag_end: Vector2 = event.position
				# ЖЕСТ НАЧАЛСЯ НА ПАНЕЛИ — мира он не касается ни при каком
				# расстоянии. Именно этот случай и закрывал кузницу: нажатие
				# съедала кнопка, а отпускание уходило в ветку рамки
				if _press_over_ui:
					_press_over_ui = false
					drag_rect_ui.visible = false
					return
				# Рамку с отпусканием над панелью уже исполнил _input
				if _box_done_frame == Engine.get_process_frames():
					return
				# ── РЕЖИМ [A]: КЛИК — ЭТО ТОЧКА АТАКИ ПО ПУТИ ──────────────
				# Стоит ПОСЛЕ проверки панели и ДО разбора «клик или рамка»:
				# в режиме атаки рамка выделения не нужна вовсе, а промах по
				# панели обязан просто снять режим (см. _consume_attack_move_click)
				# ── ЛКМ ВО ВЗВЕДЁННОМ [A] — ОТМЕНА (ТЗ 12.10.2026, второе письмо)
				# Было: ЛКМ тоже задавал точку атаки. Теперь ЛКМ по карте
				# снимает режим И выделение, а точку марша с боем даёт ПКМ
				if attack_move_armed:
					drag_rect_ui.visible = false
					set_attack_move_armed(false)
					if not event.shift_pressed:
						if not selected_units.is_empty():
							call_deferred("_deselect_click_sfx")
						clear_selection()
					return
				if drag_start.distance_to(drag_end) < DRAG_THRESHOLD:
					var ui0l: int = AudioManager.ui_calls
					_handle_single_click(drag_end, event.shift_pressed)
					call_deferred("_click_feedback", ui0l)
				else:
					_handle_box_select(drag_start, drag_end, event.shift_pressed)
				drag_rect_ui.visible = false

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				# ── РЕЖИМ [A]: ПКМ ТОЖЕ ЗАДАЁТ ТОЧКУ АТАКИ ─────────────────
				# ТЗ говорит «следующий клик ЛКМ/ПКМ». Расходуется ПО НАЖАТИЮ,
				# а не по отпусканию: иначе нажатие успело бы завести растяг
				# строя (_rmb_down), и отпускание построило бы шеренгу вместо
				# приказа
				# ── ПКМ ВО ВЗВЕДЁННОМ [A]: КЛИК — ТОЧКА, ПРОТЯЖКА — СТРОЙ С БОЕМ
				# (ТЗ 12.10.2026, второе письмо). Нажатие больше не расходуется
				# сразу: жест разбирается при отпускании так же, как обычный ПКМ
				# (_rmb_am помнит, что это приказ с боем)
				_rmb_am = attack_move_armed
				# Нажатие на панели приказом не становится (см. _rmb_press_over_ui)
				if _rmb_press_over_ui:
					if _rmb_am:
						set_attack_move_armed(false)
						_rmb_am = false
					return
				_rmb_down = true
				_rmb_dragging = false
				_rmb_screen_start = event.position
				var hit := _screen_ray_hit(event.position, Constants.LAYER_GROUND)
				if hit.has("position"):
					_rmb_world_start = hit["position"]
					_rmb_world_start.y = 0.0
			else:
				if _fp:
					_fp.hide_all()
				# Отложенный пересчёт снимаем вместе с предпросмотром: иначе
				# движение мыши, пришедшее перед самым отпусканием, показало бы
				# треугольники уже ПОСЛЕ отданного приказа (см. _process)
				_fp_pending = false
				_fp_last = Vector2(-1e9, -1e9)
				# Жест ПКМ, начатый на панели, закончился — снимаем пометку.
				# Именно здесь, а не в _input: между нажатием и отпусканием
				# может прийти сколько угодно движений мыши
				if _rmb_press_over_ui:
					_rmb_press_over_ui = false
					_rmb_down = false
					return
				if _rmb_down and _rmb_am:
					_rmb_am = false
					var drag_am := _rmb_screen_start.distance_to(event.position)
					if drag_am < DRAG_THRESHOLD:
						_consume_attack_move_click(event.position)
					else:
						_last_rmb_time = -10.0
						var hit_am := _screen_ray_hit(event.position, Constants.LAYER_GROUND)
						set_attack_move_armed(false)
						if hit_am.has("position"):
							var we: Vector3 = hit_am["position"]
							we.y = 0.0
							if not _line_on_cliff(_rmb_world_start, we, event.position):
								attack_move_line(_rmb_world_start, we)
					_rmb_down = false
					_rmb_dragging = false
					return
				if _rmb_down:
					var drag_dist := _rmb_screen_start.distance_to(event.position)
					if drag_dist < DRAG_THRESHOLD and _am_repeat_click(event.position):
						_rmb_down = false
						_rmb_dragging = false
						return
					if drag_dist < DRAG_THRESHOLD:
						# БЕГ ПО ДВОЙНОМУ ПКМ СНЯТ ЦЕЛИКОМ (ТЗ 10.10.2026, п. 1): любой
						# клик — один стандартный шаг. Двойной ПКМ остаётся только
						# поводом для КУПЛЕННЫХ приёмов (рывок мечника, натиск
						# фаланги) — это способности, а не бег
						var dbl: bool = _consume_rmb_double(event.position)
						var ui0r: int = AudioManager.ui_calls
						_handle_right_click(event.position, false)
						_wpack_note()
						call_deferred("_click_feedback", ui0r)
						if dbl and not selected_units.is_empty():
							_trigger_double_rmb_abilities()
					else:
						# Протяжка сбрасывает счётчик: строй по линии — это не
						# половина двойного клика
						_last_rmb_time = -10.0
						var hit := _screen_ray_hit(event.position, Constants.LAYER_GROUND)
						if hit.has("position"):
							var world_end: Vector3 = hit["position"]
							world_end.y = 0.0
							if not _line_on_cliff(_rmb_world_start, world_end, event.position):
								_execute_line_formation(_rmb_world_start, world_end)
				# ── РЕЖИМ СТРОЯ ПЕРЕЖИВАЕТ РАСТЯГ (ТЗ 14.09.2026, п. 4) ──────
				# ПЯТЫЙ разворот одной ручки, и на этот раз требование записано
				# явно: «переключённый пресет запоминается; все последующие
				# растяги ПКМ строят сетку по текущему запомненному пресету,
				# пока игрок явно не переключит хоткей». История: запоминался →
				# один растяг (спринт 20) → запоминался (13.09 утро) → один
				# растяг (13.09 вечер) → запоминается (14.09). Сброса здесь НЕТ;
				# режим меняют только клавиши [1]/[2] (_formation_key), а в
				# верхней панели он написан (HUD._formation_label) — невидимый
				# запомненный строй и читался прежде как самоволка игры
				_rmb_down = false
				_rmb_dragging = false

	elif event is InputEventMouseMotion:
		# Рамку не рисуем вовсе, если жест начался на панели: иначе игрок,
		# промахнувшийся мимо кнопки кузницы, видит поверх интерфейса синий
		# прямоугольник выделения, который заведомо ничего не выделит
		if not _OptSys.box_select_figure and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _press_over_ui:
			if drag_start.distance_to(event.position) > DRAG_THRESHOLD:
				_update_drag_rect(drag_start, event.position)
		if _rmb_down and not selected_units.is_empty():
			if _rmb_screen_start.distance_to(event.position) > DRAG_THRESHOLD:
				# ── ПРЕДПРОСМОТР ПЕРЕСЧИТЫВАЕТСЯ НЕ ЧАЩЕ КАДРА ─────────────
				# Здесь стоял прямой вызов _update_formation_preview. События
				# движения мыши приходят С ЧАСТОТОЙ ОПРОСА МЫШИ, а не кадра —
				# это 5-10 событий на кадр на обычной мыши и вдвое больше на
				# игровой. Каждый пересчёт — луч в физику, слот на КАЖДОГО
				# выделенного бойца, unproject_position на каждого и две
				# примитивы отрисовки на каждого. На большом выделении это
				# тысячи вызовов в кадр, отсюда и падение с 60 до 29 к/с.
				# Теперь запоминаем последнюю точку, а считаем один раз за
				# кадр (см. _process): промежуточные положения курсора всё
				# равно никто не увидел бы — кадр между ними не рисовался
				_fp_pending = true
				_rmb_dragging = true
				_fp_mouse = event.position

# ─── Горячие группы ──────────────────────────────────────────────────────────

func _key_to_group_index(keycode: Key) -> int:
	match keycode:
		KEY_1: return 0
		KEY_2: return 1
		KEY_3: return 2
		KEY_4: return 3
		KEY_5: return 4
		KEY_6: return 5
		KEY_7: return 6
		KEY_8: return 7
		KEY_9: return 8
	return -1

## Идёт ли сейчас растяг ПКМ (жёлтые маркеры на экране)
func _rmb_drag_active() -> bool:
	return _rmb_down and _rmb_dragging and not _rmb_press_over_ui

## Клавиша строя во время растяга. true — клавиша наша, превью перерисовано
func _formation_key(keycode: Key) -> bool:
	var changed := false
	match keycode:
		KEY_1, KEY_KP_1:
			formation_mode = FORM_WIDE
			changed = true
		KEY_2, KEY_KP_2:
			formation_mode = FORM_DEEP
			changed = true
		KEY_3, KEY_KP_3:
			formation_front = (formation_front + 1) % FRONT_KINDS
			# ТЗ 20.11.2026 (п. 1, РАЗВОРОТ 18.11): [1] и [2] помнятся отдельно,
			# расстановка ложится на текущую геометрию; без ручки — несёт свою
			if not _OptSys.form_preset_keep_mode:
				formation_mode = FORM_DEEP if bool(_Formations.preset(formation_front)["deep"]) else FORM_WIDE
			changed = true
	if not changed:
		return false
	formation_key_presses += 1
	# ПРЕВЬЮ — ТЕМ ЖЕ КАДРОМ: сбрасываем «последнюю точку», иначе _process
	# счёл бы курсор неподвижным и ничего не перерисовал
	_fp_last = Vector2(-1e9, -1e9)
	_fp_pending = true
	_fp_hint_t0 = -1     # новая подсказка позиций — срок заново (form_hint_auto_off)
	return true

## ── КНОПКА СТРОЯ ПЕРЕСТРАИВАЕТ ВЫДЕЛЕННОЕ НА МЕСТЕ (ТЗ 23.11.2026, п. 4,
## ручка form_button_apply_now) ──────────────────────────────────────────────
## Режим [1]/[2]/[3] действовал только на следующую протяжку ПКМ. Теперь клик по
## кнопке над мини-картой (FormationPanel) сразу перестраивает выделенные БОЕВЫЕ
## отряды тем же путём, что протяжка ПКМ (_execute_line_formation → раскладка
## по режиму: [1] _block_formation_slots, [2] _deep_formation_slots эшелонами
## deep_row_counts, [3] _layered_formation_slots по formation_front). Линия
## протяжки — на передней кромке группы, поперёк курса строя (средний курс
## разметок отрядов; разметки нет — от камеры), длиной в штатную ширину
## отрядов (_staff_cols), а не в нынешний габарит: иначе [1] после [2] брал бы
## узкий фронт коробочки. Сам режим не меняется — только применяется сразу.
## false — перестраивать некого (нет выделенных боевых отрядов)
var form_inplace_orders: int = 0       # стендам
var form_inplace_line: Array = []      # [начало, конец] последней линии — стендам

func reform_selection_in_place() -> bool:
	if not _OptSys.form_button_apply_now:
		return false
	var line: Array = _inplace_line()
	if line.is_empty():
		return false
	form_inplace_line = line
	if _OptSys.form_inplace_per_squad and not net_sink.is_valid():
		var parts: Array = _inplace_lines()
		if parts.is_empty():
			return false
		form_inplace_parts = parts
		for i in range(parts.size()):
			var p: Array = parts[i]
			_execute_line_formation(p[0], p[1], false, p[2], i > 0)
		form_inplace_orders += 1
		return true
	_execute_line_formation(line[0], line[1])
	form_inplace_orders += 1
	return true

## ── КНОПКА СТРОЯ НЕ ТЯНЕТ АРМИЮ В ОДНУ ЛИНИЮ (ТЗ 19.12.2026, ручка
## form_inplace_per_squad; РАЗВОРОТ «одной линии в штатную ширину» 23.11) ──────
## Одна линия на всё выделение при 30-40 отрядах — это фронт в сотни метров:
## армия, стоявшая эшелонами, разъезжалась через лес и реку («растягивает в
## одну линию вместо сохранения строя»). Теперь каждый отряд перестраивается
## НА СВОЁМ МЕСТЕ: линия — у его переднего поста, поперёк его курса, шириной в
## его штатный фронт; расположение отрядов в группе не меняется.
## Ответ: [[начало, конец, бойцы отряда], …]
var form_inplace_parts: Array = []     # стендам

func _inplace_lines() -> Array:
	var movable: Array = _reformable_selection()
	var by: Dictionary = {}
	var order: Array = []
	for m in movable:
		var sid: int = (m as Unit).squad_id
		var g: Variant = by.get(sid)
		if g == null:
			g = []
			by[sid] = g
			order.append(sid)
		(g as Array).append(m)
	if order.size() < 2:
		return []
	var cam_course := Vector3.FORWARD
	if camera != null:
		cam_course = -camera.global_transform.basis.z
		cam_course.y = 0.0
		cam_course = cam_course.normalized() if cam_course.length_squared() > 1e-4 else Vector3.FORWARD
	var out: Array = []
	for sid2 in order:
		var men: Array = by[sid2]
		var course: Vector3 = GameManager.squad_course(int(sid2))
		course.y = 0.0
		course = course.normalized() if course.length_squared() > 1e-6 else cam_course
		var dir := Vector3(-course.z, 0.0, course.x)
		# Середина, передняя кромка и ШИРИНА — по разметке отряда (где он стоит
		# строем): фронт остаётся прежним. Разметки нет — по местам бойцов и
		# штатной ширине
		var lo := INF
		var hi := -INF
		var fmax := -INF
		var pts: Array = []
		var sl: Variant = (GameManager.squads.get(int(sid2), {}) as Dictionary).get("slots")
		if sl != null and not (sl as Array).is_empty():
			pts = sl
		else:
			for m2 in men:
				pts.append((m2 as Unit).global_position)
		for pp0 in pts:
			var pp: Vector3 = pp0
			lo = minf(lo, pp.dot(dir))
			hi = maxf(hi, pp.dot(dir))
			fmax = maxf(fmax, pp.dot(course))
		var w: float = float(_staff_cols(int(sid2), men.size())) * UNIT_SPACING * _block_mult(men)
		if sl != null and not (sl as Array).is_empty():
			w = maxf(w, hi - lo + UNIT_SPACING)
		# Запас в полшага: раскладка округляет число колонок вниз
		w = maxf(w, UNIT_SPACING * 2.0) + UNIT_SPACING * 0.5
		var mid: Vector3 = dir * ((lo + hi) * 0.5) + course * fmax
		var a: Vector3 = mid - dir * (w * 0.5)
		var b: Vector3 = mid + dir * (w * 0.5)
		a.y = 0.0
		b.y = 0.0
		out.append([a, b, men])
	return out

## Линия «протяжки на месте» [начало, конец] для выделенных боевых отрядов:
## её исполняет кнопка строя и по ней же рисуется жёлтая подсказка вне растяга
## (_update_formation_preview). Пусто — перестраивать некого
func _inplace_line() -> Array:
	var movable: Array = _reformable_selection()
	if movable.is_empty():
		return []
	var sids: Dictionary = {}
	for m in movable:
		sids[(m as Unit).squad_id] = true
	# ТЗ 24.11.2026: кнопки строя — только для 2+ боевых отрядов
	if sids.size() < 2:
		return []
	var center: Vector3 = GameManager._centroid_of(movable)
	center.y = 0.0
	var acc := Vector3.ZERO
	for sid in sids:
		var c: Vector3 = GameManager.squad_course(int(sid))
		c.y = 0.0
		if c.length_squared() > 1e-6:
			acc += c.normalized()
	if acc.length_squared() < 1e-4 and camera != null:
		acc = -camera.global_transform.basis.z
		acc.y = 0.0
	if acc.length_squared() < 1e-4:
		acc = Vector3.FORWARD
	var course: Vector3 = acc.normalized()
	# Линия протяжки: facing = (dir.z, 0, -dir.x) (_compute_line_slots) = course
	var dir := Vector3(-course.z, 0.0, course.x)
	var w := 0.0
	var nb := 0
	for b in _split_into_blocks(movable):
		var arr: Array = b
		if arr.is_empty() or not (arr[0] is Unit):
			continue
		w += float(_staff_cols((arr[0] as Unit).squad_id, arr.size())) * UNIT_SPACING * _block_mult(arr)
		nb += 1
	w += BLOCK_GAP * float(maxi(nb - 1, 0))
	w = maxf(w, UNIT_SPACING * 2.0)
	var front: Vector3
	if _OptSys.form_inplace_front_post:
		# ТЗ 24.11.2026, п. 4 («шаг вперёд к реке»): кромка — самый передний
		# ПОСТ строя (где отряды стоят по разметке), а не медиана + полгабарита:
		# отставший сзади боец удлинял габарит, и линия уезжала вперёд на эту
		# разницу. Боец без поста (ещё не получал приказа) — по месту
		var fmax := -INF
		for m in movable:
			var mu := m as Unit
			var pp: Vector3 = mu.post_pos if mu.post_pos != Vector3.ZERO else mu.global_position
			fmax = maxf(fmax, pp.dot(course))
		front = center + course * (fmax - center.dot(course))
	else:
		var ext: Vector2 = _squad_extent(movable, course, dir)
		front = center + course * (ext.y * 0.5)
	var a: Vector3 = front - dir * (w * 0.5)
	var b2: Vector3 = front + dir * (w * 0.5)
	a.y = 0.0
	b2.y = 0.0
	return [a, b2]

## Выделенные бойцы, которых перестраивает [1]/[2]/[3] на месте: свои, живые,
## в боевом отряде под управлением игрока (рабочих строй не касается)
func _reformable_selection() -> Array:
	_purge_invalid()
	var movable: Array = []
	for u in selected_units:
		if u == null or not is_instance_valid(u) or not (u is Unit) or u is Worker:
			continue
		var un := u as Unit
		if un.is_dead() or un.faction != ctl_fac or un.squad_id <= 0:
			continue
		if not un.has_method("command_move") or GameManager.squad_no_control(un.squad_id):
			continue
		movable.append(un)
	return movable

## ── КНОПКИ СТРОЯ ТОЛЬКО ДЛЯ 2+ БОЕВЫХ ОТРЯДОВ (ТЗ 24.11.2026, ручка
## form_button_apply_now) ────────────────────────────────────────────────────
## Плитки [1]/[2]/[3] над мини-картой действуют, когда выделено два и больше
## боевых отряда игрока (несколько отрядов, разные рода, армия). При одном
## отряде или пустом выделении клик не делает НИЧЕГО — ни перестройки, ни
## смены режима; плитки тусклые (FormationPanel). Клавиши 1/2/3 этого не
## касаются: при растяге ПКМ — режим превью, вне его — контрольные группы.
## Без ручки — прежнее поведение (кнопка всегда ставит режим)
func form_buttons_enabled() -> bool:
	if not _OptSys.form_button_apply_now:
		return true
	var sids: Dictionary = {}
	for u in selected_units:
		if u == null or not is_instance_valid(u) or not (u is Unit) or u is Worker:
			continue
		var un := u as Unit
		if un.is_dead() or un.faction != ctl_fac or un.squad_id <= 0:
			continue
		if GameManager.squad_no_control(un.squad_id):
			continue
		sids[un.squad_id] = true
		if sids.size() >= 2:
			return true
	return false

## Вычеркнуть бойца из всех групп Ctrl+1…9 (отступивший после паники)
func forget_in_groups(node: Node) -> void:
	for i in range(_groups.size()):
		var g: Array = _groups[i]
		if node in g:
			g.erase(node)

func _save_group(idx: int) -> void:
	_purge_invalid()
	_groups[idx] = selected_units.duplicate()
	_save_group_layout(idx)

func _recall_group(idx: int) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var double_tap := (_last_group_pressed == idx) and (now - _last_group_press_time < GROUP_DOUBLE_TAP_TIME)
	_last_group_pressed    = idx
	_last_group_press_time = now

	var grp: Array = _groups[idx].filter(func(u): return is_instance_valid(u) and not (u is Unit and GameManager.squad_no_control((u as Unit).squad_id)))
	_groups[idx] = grp
	if grp.is_empty():
		return

	_clear_selection()
	for u in grp:
		_select(u)
	GameManager.on_selection_changed(selected_units)

	if double_tap and camera is RTSCamera:
		var center := Vector3.ZERO
		for u in grp:
			center += (u as Node3D).global_position
		center /= float(grp.size())
		(camera as RTSCamera).pan_to(center)

# ─── Формация по линии ────────────────────────────────────────────────────────

# Вычисляет слоты в мировом пространстве по нарисованной линии.
# Длина линии определяет количество юнитов в шеренге → количество рядов.
const _SqFormSM := preload("res://scripts/units/SquadFormation.gd")
func _compute_line_slots(line_start: Vector3, line_end: Vector3, count: int,
		per_row_want: int = 0, k: float = 1.0) -> Array:
	var slots: Array = []
	if count == 0:
		return slots
	var line_vec    := line_end - line_start
	var line_length := line_vec.length()
	if line_length < 0.1:
		return slots
	# k — широкий фронт рода (Unit.formation_spacing_mult, ТЗ 11.11.2026):
	# интервал в шеренге и шаг рядов блока во столько раз шире пехотных
	var sp: float = UNIT_SPACING * k
	var rd: float = ROW_DEPTH * k
	var line_dir    := line_vec.normalized()
	# Юниты стоят на линии и смотрят "вперёд" (перпендикулярно линии, по часовой)
	var facing_dir  := Vector3(line_dir.z, 0.0, -line_dir.x)
	# Ряды располагаются ПОЗАДИ фронтальной линии (противоположно facing_dir)
	var row_offset  := -facing_dir

	# Сколько юнитов помещается в один ряд при данной длине линии.
	# per_row_want — ширина, которую вызывающий уже посчитал (коробочка:
	# линия блока = per_row × UNIT_SPACING, и floor(20 × 0.58 / 0.58) давал 19
	# — ряды мест расходились с рядами бойцов на одного, 2.5 % пар крест-накрест)
	var per_row := maxi(1, int(floor(line_length / sp)))
	if per_row_want > 0:
		per_row = per_row_want
	var rows    := int(ceil(float(count) / float(per_row)))

	for i in range(count):
		var rank := i / per_row
		var file := i % per_row
		# Неполный последний ряд — по центру (ТЗ 29.09.2026, блок 1): прижатый к
		# левому флангу хвост читался как «рваная шеренга»
		var in_row: int = mini(per_row, count - rank * per_row)
		var t    := (float(file) + 0.5 + float(per_row - in_row) * 0.5) / float(per_row)
		# Огрызок без немногих бойцов — на всю ширину шеренги (ТЗ 11.11.2026)
		if in_row < per_row:
			var ks: float = _SqFormSM.tail_spread(per_row, in_row)
			if ks != 1.0:
				t = 0.5 + (t - 0.5) * ks
		var pos  := line_start.lerp(line_end, t) + row_offset * (rank * rd)
		pos.y    = 0.0
		slots.append(pos)

	return slots

# ─────────────────────────────────────────────────────────────────────────────
# ФОРМАЦИЯ НЕСКОЛЬКИХ ОТРЯДОВ: СЕКЦИИ («КИРПИЧИКИ»)
#
# Раньше растянутая линия заполнялась ОДНИМ сплошным потоком: слот i получал
# боец i, и три отряда по 20 человек перемешивались между собой — в одной
# шеренге стояли вперемешку копейщики двух разных отрядов и лучники.
# Теперь линия сначала делится на блоки по числу бойцов в каждом отряде, между
# блоками оставляется зазор BLOCK_GAP, и КАЖДЫЙ отряд строится внутри своего
# блока по прежним правилам (шеренги по UNIT_SPACING, ряды по ROW_DEPTH).
# Порядок блоков — порядок появления отрядов в выделении, поэтому построение
# повторяемо: один и тот же набор отрядов встаёт одинаково.
# ─────────────────────────────────────────────────────────────────────────────
## Просвет между блоками соседних отрядов, метры
const BLOCK_GAP := 1.6

## Широкий фронт блока: множитель интервала по роду первого живого бойца
## (Unit.formation_spacing_mult; всадники 2.2, двуручники 1.5, катапульты 7 —
## ТЗ 11.11.2026). Блок — один отряд, то есть один род
static func _block_mult(block: Array) -> float:
	for u in block:
		if u is Unit and not (u as Unit).is_dead():
			return (u as Unit).formation_spacing_mult()
	return 1.0

## Самый широкий род в выделении: под общий габарит (куча по ПКМ, зажим формы)
static func _group_mult(movable: Array) -> float:
	var k: float = 1.0
	for u in movable:
		if u is Unit:
			k = maxf(k, (u as Unit).formation_spacing_mult())
	return k

## Разбить выделение на отряды, сохранив порядок первого появления.
## Ключ 0 — бойцы вне реестра отрядов, они образуют один общий блок
func _split_into_blocks(movable: Array) -> Array:
	var order: Array = []
	var by_squad: Dictionary = {}
	for u in movable:
		var sid: int = (u as Unit).squad_id if u is Unit else 0
		if not by_squad.has(sid):
			order.append(sid)
			by_squad[sid] = []
		(by_squad[sid] as Array).append(u)
	var blocks: Array = []
	for sid in order:
		blocks.append(by_squad[sid])
	return blocks

## ── ОТРЯДЫ РАСКЛАДЫВАЮТСЯ ПО ФАКТИЧЕСКОМУ ПОЛОЖЕНИЮ, А НЕ ПО ПОРЯДКУ ВЫДЕЛЕНИЯ
##
## _split_into_blocks отдаёт отряды в порядке ПОЯВЛЕНИЯ в выделении, то есть по
## сути в порядке реестра. Раздавать участки линии по нему нельзя: отряд,
## стоящий на левом фланге, легко получал участок справа и шёл туда НАСКВОЗЬ
## через соседей. На пяти отрядах это выглядит как перетасовка всей группы по
## дороге — жалоба «отряды меняются местами и линия фронта переворачивается».
##
## Сортируем по проекции центра масс на направление линии: кто стоял левее,
## тот левее и встанет. Векторы движения отрядов выходят параллельными, и пути
## не пересекаются по построению.
##
## Тот же приём уже применён к сетке групп (_issue_group_grid_move); здесь он
## был пропущен, а это ВТОРАЯ из двух веток, которыми игрок двигает группу
func _blocks_along(movable: Array, dir: Vector3) -> Array:
	var blocks := _split_into_blocks(movable)
	if blocks.size() < 2:
		return blocks
	var keys: Array = []
	for b in blocks:
		var arr: Array = b
		var c := Vector3.ZERO
		for u in arr:
			c += (u as Node3D).global_position
		c /= float(maxi(arr.size(), 1))
		keys.append(c.dot(dir))
	var idx: Array = []
	for i in range(blocks.size()):
		idx.append(i)
	idx.sort_custom(func(a, b): return float(keys[a]) < float(keys[b]))
	var out: Array = []
	for i in idx:
		out.append(blocks[int(i)])
	return out

# ─────────────────────────────────────────────────────────────────────────────
# ТОПОЛОГИЧЕСКИЙ ПОРЯДОК: КТО ГДЕ СТОЯЛ, ТОТ ТАМ И ВСТАНЕТ
#
# Слоты раскладываются строго по индексу (см. _compute_line_slots: сначала вся
# передняя шеренга слева направо, потом следующая), а бойцы приходили в этот
# список в порядке РЕЕСТРА ОТРЯДА. Связи с тем, кто где реально стоит, не было
# никакой: боец из последней шеренги мог получить слот в первой и шёл туда
# СКВОЗЬ весь свой отряд, а передний уходил назад. Отряд выворачивался
# наизнанку на каждом растягивании строя.
#
# Здесь состав пересортировывается ровно в порядке слотов: сперва по ГЛУБИНЕ
# (кто ближе к фронту — тот раньше), потом внутри каждой шеренги по её ширине
# слева направо. Пути перестают пересекаться: строй просто сдвигается.
#
# Сортировка двухуровневая, а не по одному ключу: единый ключ вида
# «глубина × K + ширина» требует знать масштаб обеих осей и разваливается на
# косом строе, а разбиение на шеренги по per_row — ровно та же нарезка,
# которой пользуется сама раскладка.
# ─────────────────────────────────────────────────────────────────────────────
func _topo_order(block: Array, line_dir: Vector3, facing_dir: Vector3,
		per_row: int) -> Array:
	# ── ШЕРЕНГА — ПО МЕТКЕ РЯДА ТЕКУЩЕГО СТРОЯ, А НЕ ЛОМТЯМИ ПО per_row
	# (ТЗ 13.10.2026, qa_squad_reordering_fix) ───────────────────────────────
	# Прежде состав сортировался по глубине и резался на ломти по per_row НОВОЙ
	# раскладки. Ломоть, захвативший хвост соседней шеренги (неполный задний
	# ряд при обратной протяжке, коробочка 20×3 против линии 11 в ряд),
	# сортировался по ширине ВМЕСТЕ с чужими — боковые ранги внутри ломтя
	# сдвигались, и соседи по шеренге получали места крест-накрест: 2.6-4.5 %
	# пар бойцов менялись местами, 50+ бойцов шли вбок раньше, чем вперёд
	# («выворачивается наизнанку»). Округлять глубину в ряды нельзя: в стоящем
	# строю разброс по глубине ±0.3 м при шаге ряда 0.62 (замер: 13-24 %
	# инверсий). Ряд бойца ИЗВЕСТЕН — formation_row его текущего строя: группы
	# по метке, порядок групп — по средней глубине вдоль НОВОГО фронта (так
	# обратная протяжка не меняет глубину местами), внутри — по ширине.
	# Метки несогласованы с геометрией (толпа после боя, разброс группы по
	# глубине шире ROW_DEPTH × 1.5) — прежнее деление ломтями
	var ordered: Array = block.duplicate()
	var n: int = ordered.size()
	if n < 2:
		return ordered
	var groups: Dictionary = {}
	for u in ordered:
		var r: int = int((u as Unit).formation_row) if u is Unit else 0
		if not groups.has(r):
			groups[r] = []
		(groups[r] as Array).append(u)
	var by_label: bool = groups.size() >= 2
	if by_label:
		for g in groups.values():
			var lo: float = INF
			var hi: float = -INF
			for u2 in (g as Array):
				var d: float = (u2 as Node3D).global_position.dot(facing_dir)
				lo = minf(lo, d)
				hi = maxf(hi, d)
			if hi - lo > ROW_DEPTH * 1.5:
				by_label = false
				break
	if by_label:
		var keys: Array = groups.keys()
		var mean: Dictionary = {}
		for k in keys:
			var acc := 0.0
			for u3 in (groups[k] as Array):
				acc += (u3 as Node3D).global_position.dot(facing_dir)
			mean[k] = acc / float((groups[k] as Array).size())
		keys.sort_custom(func(a, b): return float(mean[a]) > float(mean[b]))
		var out: Array = []
		for k2 in keys:
			var g2: Array = (groups[k2] as Array).duplicate()
			g2.sort_custom(func(a, b):
				return (a as Node3D).global_position.dot(line_dir) \
					< (b as Node3D).global_position.dot(line_dir))
			out.append_array(g2)
		# Ширина нового ряда может не совпасть со старой (компактный тыл —
		# 2 шеренги вместо 3, ТЗ 21.10.2026): новый ряд собирает хвост одного
		# старого и голову следующего — внутри ряда упорядочить по ширине,
		# иначе хвост справа шёл раньше головы слева (qa_squad_reordering_fix
		# C1/E1: 54 пары крест-накрест). Порядок групп по глубине не трогается
		var st: int = maxi(per_row, 1)
		var j := 0
		while j < n:
			var lj: int = mini(j + st, n)
			var sl: Array = out.slice(j, lj)
			sl.sort_custom(func(a, b):
				return (a as Node3D).global_position.dot(line_dir) \
					< (b as Node3D).global_position.dot(line_dir))
			for k4 in range(sl.size()):
				out[j + k4] = sl[k4]
			j = lj
		return out
	# По глубине: стоящий ближе к фронту (больше проекция на facing) — раньше
	ordered.sort_custom(func(a, b):
		return (a as Node3D).global_position.dot(facing_dir) \
			> (b as Node3D).global_position.dot(facing_dir))
	# Внутри каждой шеренги — слева направо вдоль линии
	var step: int = maxi(per_row, 1)
	var i := 0
	while i < n:
		var last: int = mini(i + step, n)
		var rank_slice: Array = ordered.slice(i, last)
		rank_slice.sort_custom(func(a, b):
			return (a as Node3D).global_position.dot(line_dir) \
				< (b as Node3D).global_position.dot(line_dir))
		for k3 in range(rank_slice.size()):
			ordered[i + k3] = rank_slice[k3]
		i = last
	return ordered

## Отряды от переднего к заднему (по проекции центра на фронт): порядок
## заполнения рядов сетки коробочки
func _blocks_by_depth(movable: Array, facing: Vector3) -> Array:
	var blocks := _split_into_blocks(movable)
	if blocks.size() < 2:
		return blocks
	var keys: Array = []
	for b in blocks:
		var arr: Array = b
		var c := Vector3.ZERO
		for u in arr:
			c += (u as Node3D).global_position
		c /= float(maxi(arr.size(), 1))
		keys.append(c.dot(facing))
	var idx: Array = []
	for i in range(blocks.size()):
		idx.append(i)
	idx.sort_custom(func(a, b): return float(keys[a]) > float(keys[b]))
	var out: Array = []
	for i in idx:
		out.append(blocks[int(i)])
	return out

## ── КОРОБОЧКА (клавиша [2], спринт 17) ──────────────────────────────────────
## Каждый отряд — блок, ширину которого задаёт его доля протяжки (ни роду
## войск, ни кузнице глубину не навязывают, ТЗ 20-21.10.2026), блоки идут слева направо вдоль линии и
## ПЕРЕНОСЯТСЯ на следующий ряд блоков, когда не влезают в нарисованную
## ширину (не уже одного блока). Так из шести отрядов выходит сетка 3×2, а не
## одна нитка в шесть отрядов — ровно «Скриншот 2» из заказа. Порядок блоков
## и бойцов внутри — те же, что у широкого фронта (_blocks_along, _topo_order)
func _deep_formation_slots(line_start: Vector3, line_end: Vector3, movable: Array) -> Dictionary:
	var out := {"slots": [], "rows": [], "flat": []}
	var line_vec := line_end - line_start
	var total_len := line_vec.length()
	if total_len < 0.1:
		return out
	var dir := line_vec / total_len
	var facing := Vector3(dir.z, 0.0, -dir.x)
	var back := -facing
	# ── БЛОКИ — ПО ГЛУБИНЕ, ЗАТЕМ ПО ШИРИНЕ (ТЗ 13.10.2026) ──────────────────
	# _blocks_along сортирует только по ширине: при двух рядах блоков (12
	# отрядов на одной линии) передние и задние отряды перемежались, и в
	# первый ряд сетки попадали задние — целые отряды шли вбок и наискось
	# сквозь соседей. Теперь порядок заполнения рядов — от переднего, а
	# внутри собранного ряда — слева направо (см. ниже, после разбивки)
	var blocks := _blocks_by_depth(movable, facing)
	if blocks.is_empty():
		return out
	var lat_keys: Array = []
	for b_l in blocks:
		var c_l := Vector3.ZERO
		for u_l in (b_l as Array):
			c_l += (u_l as Node3D).global_position
		c_l /= float(maxi((b_l as Array).size(), 1))
		lat_keys.append(c_l.dot(dir))
	# Ширина каждого блока
	var widths: Array = []
	var per_rows: Array = []
	var mults: Array = []
	var widest := 0.0
	var n_all := 0
	for b0 in blocks:
		n_all += (b0 as Array).size()
		mults.append(_block_mult(b0 as Array))
	for bi0 in range(blocks.size()):
		var b: Array = blocks[bi0]
		var n: int = b.size()
		var per_row: int
		var sp_b: float = UNIT_SPACING * float(mults[bi0])
		# ── ТРИ ШЕРЕНГИ КОПЕЙЩИКОВ СНЯТЫ НАВСЕГДА (ТЗ 20.10.2026, блок 1) ────
		# Жалоба: «после улучшения в кузнице копейщиков не растянуть ПКМ — отряд
		# залочен в три в ряд». Лочил его режим [2]: блок копейщиков держал
		# три шеренги при любой протяжке. Теперь ширину любому блоку задаёт
		# его доля нарисованной линии — сколько протянул, столько и рядов
		var share: float = total_len * float(n) / float(maxi(n_all, 1))
		per_row = _SqFormSM.brick_cols(n, clampi(int(floor(share / sp_b)), 1, n))
		per_rows.append(per_row)
		var w: float = float(per_row) * sp_b
		widths.append(w)
		widest = maxf(widest, w)
	var max_w: float = maxf(total_len, widest)
	# Раскладка блоков по рядам сетки: ряд = список индексов блоков
	var grid_rows: Array = []
	var cur: Array = []
	var cur_w := 0.0
	# ── ГЛУБОКИЙ ФРОНТ — 2-3 РАВНЫХ ЭШЕЛОНА (ТЗ 23.10.2026, второе письмо, п. 1)
	# Каждый блок брал долю линии по численности, и ряд набивался, пока влезал:
	# 11 отрядов вставали 9 + 2 (скриншоты 23.10). Теперь эшелонов
	# deep_echelons(n) — 2 до DEEP_TWO_MAX отрядов, дальше 3; передний не
	# меньше задних (ceil), ширина блока — линия поровну на передний ряд,
	# задние встают колоннами за ним: 7 → 4+3, 11 → 6+5, 15 → 5+5+5, 20 → 7+7+6.
	# Восьмой разворот [2], явный (ручка perf_config.deep_even_rows)
	if _OptSys.deep_even_rows and blocks.size() >= 2:
		var counts: Array = deep_row_counts(blocks.size())
		var k_front: int = int(counts[0])
		var bw: float = maxf((total_len - BLOCK_GAP * float(k_front - 1)) / float(k_front), UNIT_SPACING)
		for i_w in range(blocks.size()):
			var n_w: int = (blocks[i_w] as Array).size()
			var sp_w: float = UNIT_SPACING * float(mults[i_w])
			var pr: int = _SqFormSM.brick_cols(n_w, clampi(int(floor(bw / sp_w)), 1, n_w))
			per_rows[i_w] = pr
			widths[i_w] = float(pr) * sp_w
		var at := 0
		for c_r in counts:
			var row_r: Array = []
			for _j in range(int(c_r)):
				row_r.append(at)
				at += 1
			grid_rows.append(row_r)
	for i in range(blocks.size() if grid_rows.is_empty() else 0):
		var w: float = float(widths[i])
		var add: float = w + (BLOCK_GAP if not cur.is_empty() else 0.0)
		if not cur.is_empty() and cur_w + add > max_w + 0.01:
			grid_rows.append(cur)
			cur = []
			cur_w = 0.0
			add = w
		cur.append(i)
		cur_w += add
	if not cur.is_empty():
		grid_rows.append(cur)
	# Внутри ряда сетки — по фактической ширине: кто стоял левее, встанет левее
	for gr0 in grid_rows:
		(gr0 as Array).sort_custom(func(a, b): return float(lat_keys[int(a)]) < float(lat_keys[int(b)]))
	var mid := (line_start + line_end) * 0.5
	var depth_cursor := 0.0
	for gr in grid_rows:
		var row_idx: Array = gr
		var row_w := 0.0
		for i in row_idx:
			row_w += float(widths[int(i)])
		row_w += BLOCK_GAP * float(maxi(row_idx.size() - 1, 0))
		var cursor: float = -row_w * 0.5
		var deepest := 0
		var row_depth_m: float = ROW_DEPTH
		for i in row_idx:
			var bi: int = int(i)
			var block: Array = blocks[bi]
			var w: float = float(widths[bi])
			var per_row: int = int(per_rows[bi])
			var kb: float = float(mults[bi])
			var b_start: Vector3 = mid + dir * cursor + back * depth_cursor
			var b_end: Vector3 = b_start + dir * w
			var slots := _compute_line_slots(b_start, b_end, block.size(), per_row, kb)
			var ordered: Array = _topo_order(block, dir, facing, per_row)
			for k in range(ordered.size()):
				out["slots"].append(slots[k] if k < slots.size() else b_start)
				out["rows"].append(k / per_row)
				out["flat"].append(ordered[k])
				deepest = maxi(deepest, k / per_row)
			row_depth_m = maxf(row_depth_m, ROW_DEPTH * kb)
			cursor += w + BLOCK_GAP
		depth_cursor += float(deepest + 1) * row_depth_m + DEEP_ROW_GAP
	return out

## Сколько отрядов в каждом эшелоне глубокого фронта: 2 эшелона до
## DEEP_TWO_MAX отрядов, дальше 3; передний — ceil, остальные поровну
const DEEP_TWO_MAX := 12
static func deep_row_counts(n: int) -> Array:
	if n <= 1:
		return [n]
	var rows: int = 2 if n <= DEEP_TWO_MAX else 3
	var out: Array = []
	var left: int = n
	for r in range(rows):
		var c: int = int(ceil(float(left) / float(rows - r)))
		out.append(c)
		left -= c
	return out

## Раскладка ОДНОТИПНОГО выделения по текущему режиму (широкий фронт или
## коробочка) — единая точка выбора для превью и приказа
func _mono_formation_slots(line_start: Vector3, line_end: Vector3, movable: Array) -> Dictionary:
	var plan: Dictionary
	if formation_mode == FORM_DEEP:
		plan = _deep_formation_slots(line_start, line_end, movable)
	else:
		plan = _block_formation_slots(line_start, line_end, movable)
	_siege_pattern(plan, line_start, line_end)
	return plan

## ── БЛОК ОСАДНЫХ (ТЗ 13.11.2026, второе письмо, ручка siege_blocks) ───────
## Отряд катапульт (2-4 орудия) встаёт жёсткой сеткой, а не общей раскладкой
## пехоты: в широком строе [1] — ряд («3 в ряд»), в коробочке [2] — клин
## («1 впереди, 2 сзади»). Места пересаживаются ВНУТРИ своего отряда, ближайшему
## орудию — ближайшее место, номера плана (flat ↔ slots) не едут. Центр блока
## — центр мест, которые раскладка уже отвела отряду
const SIEGE_STEP := 4.2
func _siege_pattern(plan: Dictionary, line_start: Vector3, line_end: Vector3) -> void:
	var flat: Array = plan.get("flat", [])
	var slots: Array = plan.get("slots", [])
	if flat.is_empty() or slots.size() < flat.size():
		return
	var lv: Vector3 = line_end - line_start
	lv.y = 0.0
	if lv.length_squared() < 1e-4:
		return
	var across: Vector3 = lv.normalized()
	var face := Vector3(across.z, 0.0, -across.x)
	var groups: Dictionary = {}
	for i in range(flat.size()):
		var u = flat[i]
		if not (u is Unit) or (u as Unit).stat_id != "catapult" or (u as Unit).squad_id <= 0:
			continue
		var sid: int = (u as Unit).squad_id
		if not groups.has(sid):
			groups[sid] = []
		(groups[sid] as Array).append(i)
	for sid in groups:
		var idx: Array = groups[sid]
		var n: int = idx.size()
		if n < 2 or n > 4:
			continue
		var c := Vector3.ZERO
		for i in idx:
			c += slots[int(i)] as Vector3
		c /= float(n)
		var pts: Array = []
		if formation_mode == FORM_DEEP:
			# Клин: одно орудие впереди, остальные шеренгой за ним
			pts.append(face * (SIEGE_STEP * 0.5))
			var back: int = n - 1
			for b in range(back):
				pts.append(across * ((float(b) - float(back - 1) * 0.5) * SIEGE_STEP * 1.2)
					- face * (SIEGE_STEP * 0.5))
		else:
			for b in range(n):
				pts.append(across * ((float(b) - float(n - 1) * 0.5) * SIEGE_STEP))
		var free_i: Array = idx.duplicate()
		for p in pts:
			var want: Vector3 = c + (p as Vector3)
			var bk := 0
			var bd := INF
			for k in range(free_i.size()):
				var up: Vector3 = (flat[int(free_i[k])] as Node3D).global_position
				var d: float = Vector2(up.x - want.x, up.z - want.z).length_squared()
				if d < bd:
					bd = d
					bk = k
			var ii: int = int(free_i[bk])
			free_i.remove_at(bk)
			slots[ii] = GameManager.land_target(want)
	siege_blocks_built += groups.size()

var siege_blocks_built: int = 0       # стендам: сколько блоков осадных построено

## ── КОРОБОЧКА [2] — ВСЕМ РОДАМ ВОЙСК (спринт 19, письмо 9) ────────────────
## История в два хода: хотфикс спринта 18 ограничил коробочку эшелоном
## копейщиков со «Стеной копий» (режим [2] запоминался, и владелец увидел все
## отряды в три шеренги), а письмо 9 развернуло это обратно: «широкий/глубокий
## фронт — глобальная функция для ВСЕХ типов отрядов». Стена копий по стойке
## «Защита» (GameManager.on_squad_stance) как была копейщиками, так и осталась
## — это другая механика

## Слоты для всего выделения: линия делится на секции по отрядам.
## Возвращает {"slots": …, "rows": …, "flat": …} — все три в ОДНОМ порядке.
## `flat` обязателен к использованию вместо исходного movable: состав внутри
## каждого блока пересортирован по фактическому положению (см. _topo_order)
func _block_formation_slots(line_start: Vector3, line_end: Vector3, movable: Array) -> Dictionary:
	var out := {"slots": [], "rows": [], "flat": []}
	var line_vec := line_end - line_start
	var total_len := line_vec.length()
	if total_len < 0.1:
		return out
	var dir := line_vec / total_len
	# Участки линии раздаются СЛЕВА НАПРАВО по фактическому положению отрядов,
	# а не по порядку выделения (см. _blocks_along) — иначе отряды идут к своим
	# местам крест-накрест
	var blocks := _blocks_along(movable, dir)
	if blocks.is_empty():
		return out
	var total_men := 0
	for b in blocks:
		total_men += (b as Array).size()
	if total_men <= 0:
		return out
	# Зазоры съедают часть линии, но не больше её половины — иначе при пяти
	# отрядах на короткой линии на сами шеренги ничего бы не осталось
	var gaps: float = minf(float(blocks.size() - 1) * BLOCK_GAP, total_len * 0.5)
	var usable: float = total_len - gaps
	var gap_each: float = gaps / maxf(float(blocks.size() - 1), 1.0)

	# Фронт строя — перпендикуляр к линии, та же формула, что в _compute_line_slots
	var facing := Vector3(dir.z, 0.0, -dir.x)
	var cursor := 0.0
	# ── НЕСКОЛЬКО ОТРЯДОВ — ОБЩЕЕ ЧИСЛО ШЕРЕНГ (ТЗ 21.10.2026, письмо 4, п. 4) ──
	# Жалоба: «при глубокой протяжке первая линия слишком узкая, последующие
	# разбиты неравномерно». Обе беды — отсюда: просветы между блоками
	# вычитались из нарисованной длины (до ПОЛОВИНЫ её — на короткой линии
	# пять отрядов вставали вдвое уже протяжки), а ширина каждого блока
	# округлялась вниз от своей доли отдельно — у соседних отрядов выходило
	# 4, 5 и 6 шеренг. Теперь вся длина — под людей: общее число шеренг
	# R = ⌈бойцов / мест в ряду на линии⌉, каждому блоку ⌈n / R⌉ в ряд (все
	# блоки одной глубины), просветы — сверх линии, строй по её середине.
	# Один отряд — как был: во всю протяжку. Ручка perf_config.formation_balanced
	var balanced: bool = _OptSys.formation_balanced and blocks.size() >= 2
	var rows_all: int = 1
	# Широкий фронт рода (ТЗ 11.11.2026): интервал блока × множитель его рода
	var kg: float = _group_mult(movable)
	if balanced:
		var cap: int = maxi(1, int(floor(total_len / (UNIT_SPACING * kg))))
		rows_all = maxi(1, int(ceil(float(total_men) / float(cap))))
		# Только ГЛУБОКАЯ протяжка (от BALANCED_MIN_ROWS шеренг): на мелкой
		# ⌈n/R⌉ при R = 2 сузил бы фронт до двух третей линии (qa_formation_keys
		# A3: 60 бойцов на 30 м вставали в 20 м), а «фронт во всю протяжку» —
		# требование того же дня (qa_tz1021 A)
		if rows_all < BALANCED_MIN_ROWS:
			balanced = false
	if balanced:
		var layout_w := 0.0
		for b2 in blocks:
			layout_w += float(int(ceil(float((b2 as Array).size()) / float(rows_all)))) \
				* UNIT_SPACING * _block_mult(b2 as Array)
		layout_w += float(blocks.size() - 1) * BLOCK_GAP
		cursor = (total_len - layout_w) * 0.5
	for b in blocks:
		var block: Array = b
		var kb: float = _block_mult(block)
		var sp_b: float = UNIT_SPACING * kb
		var share: float = usable * float(block.size()) / float(total_men)
		var b_start := line_start + dir * cursor
		var b_end   := line_start + dir * (cursor + share)
		var slots: Array
		var per_row: int
		if balanced:
			per_row = _SqFormSM.brick_cols(block.size(), maxi(1, int(ceil(float(block.size()) / float(rows_all)))))
			share = float(per_row) * sp_b
			b_end = b_start + dir * share
			slots = _compute_line_slots(b_start, b_end, block.size(), per_row, kb)
		else:
			# Копейщики тянутся свободным прямоугольником, как все (ТЗ 14.10 и
			# 20.10.2026): прежняя ветка «стена копий строго в три шеренги» удалена
			# Одна ширина ряда и для мест, и для порядка состава: длина отрезка
			# b_end − b_start выходит на эпсилон короче share, и floor давал
			# местам на одного меньше, чем порядку (компактный тыл ТЗ 21.10 —
			# ширина ровно кратна шагу: qa_squad_reordering_fix C1/E1)
			var cap_pr: int = maxi(1, int(floor(share / sp_b)))
			per_row = _SqFormSM.brick_cols(block.size(), cap_pr)
			if per_row < cap_pr:
				# Кирпич уже протяжки: интервал штатный, блок — по центру своей доли
				var mid_b: Vector3 = b_start + dir * (share * 0.5)
				var w_b: float = float(per_row) * sp_b
				slots = _compute_line_slots(mid_b - dir * (w_b * 0.5), mid_b + dir * (w_b * 0.5), block.size(), per_row, kb)
			else:
				slots = _compute_line_slots(b_start, b_end, block.size(), per_row, kb)
		# Состав выстраивается в том же порядке, в каком лежат слоты
		var ordered: Array = _topo_order(block, dir, facing, per_row)
		for i in range(ordered.size()):
			out["slots"].append(slots[i] if i < slots.size() else b_start)
			out["rows"].append(i / per_row)
			out["flat"].append(ordered[i])
		cursor += share + (BLOCK_GAP if balanced else gap_each)
	return out

## Порядок бойцов, соответствующий раскладке по блокам
func _blocks_flat(movable: Array) -> Array:
	var flat: Array = []
	for b in _split_into_blocks(movable):
		flat.append_array(b as Array)
	return flat

# ─────────────────────────────────────────────────────────────────────────────
# COMBINED ARMS: РАСКЛАДКА ПО ЭШЕЛОНАМ (см. Formations.gd)
#
# Смешанное по типам выделение (копейщики + лучники + мечники) больше не
# делится на секции ВДОЛЬ линии (это осталось для однотипного выделения) —
# вместо этого линия целиком отдаётся под ПЕРВЫЙ эшелон (копейщики), а
# следующие типы строятся ТОЙ ЖЕ секционной раскладкой (свои отряды —
# side-by-side по ширине линии), но сдвинутой назад вдоль facing_dir на
# глубину предыдущего эшелона + RANK_GAP. Получается сетка в глубину: по
# фронту — секции отрядов одного типа, по глубине — сами типы войск.
# ─────────────────────────────────────────────────────────────────────────────
## Во сколько раз ТЫЛОВОЙ эшелон шире своей честной доли фронта (заказ
## владельца). Действует только на эшелоны ПОСЛЕ первого, то есть только в
## смешанном выделении
const BACK_ECHELON_WIDEN := 2.0
## Глубже скольких шеренг тыловому эшелону вставать нельзя
const BACK_ECHELON_MAX_ROWS := 3
## И мельче скольких — тоже (ТЗ 21.10.2026: малый тыл тянулся «струной»)
const BACK_ECHELON_MIN_ROWS := 2
## С какой глубины протяжка считается «глубокой» и отряды выравниваются по
## общему числу шеренг (_block_formation_slots)
const BALANCED_MIN_ROWS := 3

## Ширина линии, на которой эшелон уложится не глубже BACK_ECHELON_MAX_ROWS.
## Считается ТОЙ ЖЕ арифметикой, какой раскладывает места _block_formation_slots
## (доли по численности отрядов плюс просветы между блоками), иначе проверка
## судила бы об одном строе, а раскладка выдавала другой
func _echelon_flat_width(bucket: Array, rows: int = BACK_ECHELON_MAX_ROWS) -> float:
	var blocks := _split_into_blocks(bucket)
	if blocks.is_empty():
		return 0.0
	var men: int = bucket.size()
	var per_row: int = int(ceil(float(men) / float(maxi(rows, 1))))
	# +1 к каждому блоку: per_row в раскладке считается ПОЛОМ от доли, и без
	# запаса последний человек шеренги уезжал бы в следующую
	return float(per_row + blocks.size()) * UNIT_SPACING * _group_mult(bucket) \
		+ float(maxi(blocks.size() - 1, 0)) * BLOCK_GAP

## Возвращает {"slots": Array[Vector3], "rows": Array[int], "flat": Array}
## — все три в одном и том же порядке (rows/slots[i] относятся к flat[i])
func _layered_formation_slots(line_start: Vector3, line_end: Vector3, movable: Array) -> Dictionary:
	var out := {"slots": [], "rows": [], "flat": []}
	var line_vec := line_end - line_start
	var line_dir := Vector3.FORWARD
	if line_vec.length() > 0.001:
		line_dir = line_vec.normalized()
	var facing_dir := Vector3(line_dir.z, 0.0, -line_dir.x)
	var back_dir    := -facing_dir
	var depth_cursor := 0.0
	# ── ТЫЛОВЫЕ ЭШЕЛОНЫ ЦЕНТРИРУЮТСЯ ПО ФРОНТУ ПЕРВОГО ──────────────────────
	# Здесь КАЖДЫЙ эшелон получал ЛИНИЮ ЦЕЛИКОМ. Для копейщиков это правильно —
	# они и есть фронт, — а вот один отряд лучников, растянутый на ту же ширину,
	# что и четыре отряда копейщиков, ложится в ОДНУ шеренгу длиной во весь строй.
	# На экране это тонкая нитка позади блоков (видно на скриншоте предпросмотра),
	# и она же — источник жалобы «лучники встают с краю»: боец такой шеренги
	# оказывается где угодно, только не за спиной у своих.
	#
	# Ширина тылового эшелона теперь берётся по ЕГО численности относительно
	# первого, а сам он центрируется на середине фронта. Двадцать лучников за
	# восемьюдесятью копейщиками занимают четверть фронта ровно посередине и
	# ложатся в столько же шеренг, сколько и копейщики, — то есть плотность
	# строя у всех эшелонов одинаковая, а не «фронт блоками, тыл ниткой».
	var front_men := 0
	var mid_line := (line_start + line_end) * 0.5
	var full_len: float = line_vec.length()
	# ── КОННИЦА НА ФЛАНГАХ (расстановка 6, ТЗ 18.11.2026) ──
	# Всадники не встают эшелоном в тыл: их отряды расходятся двумя крыльями
	# по краям фронта (см. конец функции). Один отряд — правое крыло
	var cav_l: Array = []
	var cav_r: Array = []
	var body: Array = movable
	if _Formations.preset_flanks(formation_front) and full_len > 0.001:
		var rest: Array = []
		var side_of: Dictionary = {}
		for u in movable:
			if _Formations.unit_type(u) in _Formations.CAVALRY:
				var csid: int = (u as Unit).squad_id
				if not side_of.has(csid):
					side_of[csid] = side_of.size() % 2
				if int(side_of[csid]) == 0:
					cav_r.append(u)
				else:
					cav_l.append(u)
			else:
				rest.append(u)
		if rest.is_empty():
			cav_l = []
			cav_r = []
		else:
			body = rest
	for bucket in _Formations.group_by_rank(body, formation_front):
		var b: Array = bucket
		if b.is_empty():
			continue
		if front_men == 0:
			front_men = b.size()
		var seg_start := line_start
		var seg_end   := line_end
		var deep_b: bool = formation_mode == FORM_DEEP
		# Коробочка не режет линию на доли: ширину блокам задаёт численность.
		# Тыл смешанного строя — исключение (ТЗ 21.10.2026, письмо 4): под [2]
		# он ложился на всю линию одной шеренгой — та же «струна», что и в [1]
		var back_compact: bool = not deep_b or _OptSys.formation_balanced
		if back_compact and b.size() < front_men and full_len > 0.001:
			# Не уже, чем нужно на пару человек в шеренге: иначе крошечный
			# эшелон вырождается в колонну по одному, а при совсем малой длине
			# _block_formation_slots вернул бы пустой план и эшелон пропал бы
			# ── ТЫЛОВОЙ ЭШЕЛОН РАСТЯГИВАЕТСЯ ВДВОЕ ПРОТИВ СВОЕЙ ДОЛИ ───────
			# Жалоба владельца (скриншот растянутого фронта): копейщики стоят
			# широкой линией, а лучники и рыцари за ними — «колбасами» по
			# четыре-пять шеренг в глубину.
			#
			# Так и выходило по построению: доля ширины бралась ЧЕСТНО по
			# численности (двадцать лучников за восьмьюдесятью копейщиками —
			# четверть фронта), а глубина строя от доли и обратна. Честная
			# доля даёт одинаковую ПЛОТНОСТЬ, но игрок просит не плотность, а
			# ЛИНИЮ: тылу положено стоять в две-три шеренги, иначе стрелять
			# может только его передний ряд, а рыцарям некуда выехать.
			#
			# Считаются ДВА требования, берётся большее:
			#   • удвоенная доля — прямой заказ («коэффициент x2 по ширине»);
			#   • ширина, при которой эшелон физически не глубже
			#     BACK_ECHELON_MAX_ROWS шеренг.
			# Оба зажимаются длиной самой линии: шире фронта тыл не встанет.
			#
			# ОТДЕЛЬНО ВЫДЕЛЕННЫЙ ОТРЯД СТРЕЛКОВ СЮДА НЕ ПОПАДАЕТ ВОВСЕ: он
			# первый и единственный эшелон, front_men равен его численности, и
			# ветка не срабатывает — раскладка у него прежняя, слово в слово
			var want: float = full_len * float(b.size()) / float(front_men) 				* BACK_ECHELON_WIDEN
			want = maxf(want, _echelon_flat_width(b))
			# ── И НЕ МЕЛЬЧЕ ДВУХ ШЕРЕНГ (ТЗ 21.10.2026, письмо 4, п. 4) ──────
			# Удвоенная доля от длинной протяжки клала двадцать лучников или
			# десяток рыцарей в ОДНУ шеренгу длиной в полфронта — «струна».
			# Тыл — компактный прямоугольник по середине: от двух до
			# BACK_ECHELON_MAX_ROWS шеренг (ручка perf_config.formation_balanced)
			if _OptSys.formation_balanced:
				want = minf(want, _echelon_flat_width(b, BACK_ECHELON_MIN_ROWS))
			var half: float = maxf(want, UNIT_SPACING * _group_mult(b) * 3.0) * 0.5
			half = minf(half, full_len * 0.5)
			seg_start = mid_line - line_dir * half
			seg_end   = mid_line + line_dir * half
		var plan := _mono_formation_slots(seg_start, seg_end, b)
		var b_slots: Array = plan["slots"]
		var b_rows: Array  = plan["rows"]
		if b_slots.size() < b.size():
			continue    # линия слишком короткая для этого эшелона — пропускаем его целиком
		var max_row := 0
		for r in b_rows:
			max_row = maxi(max_row, int(r))
		# Порядок бойцов — из плана, а не исходный: внутри каждого блока состав
		# пересортирован по фактическому положению (см. _topo_order)
		var b_flat: Array = plan["flat"]
		for i in range(b_flat.size()):
			out["slots"].append((b_slots[i] as Vector3) + back_dir * depth_cursor)
			out["rows"].append(b_rows[i])
			out["flat"].append(b_flat[i])
		# Следующий эшелон встаёт позади уже занятой этим эшелоном глубины.
		# У коробочки глубина эшелона — по САМОМУ ДАЛЬНЕМУ слоту (ряды блоков
		# стоят друг за другом, и max_row это лишь глубина одного блока)
		var rd_b: float = ROW_DEPTH * _group_mult(b)
		var used: float = float(max_row + 1) * rd_b
		if deep_b:
			var far := 0.0
			for si in range(b_slots.size()):
				far = maxf(far, ((b_slots[si] as Vector3) - line_start).dot(back_dir))
			used = maxf(used, far + rd_b)
		depth_cursor += used + RANK_GAP
	for side in range(2):
		var wing: Array = cav_r if side == 0 else cav_l
		if wing.is_empty():
			continue
		var ww: float = maxf(_echelon_flat_width(wing, 3), UNIT_SPACING * _group_mult(wing) * 3.0)
		var wplan: Dictionary = {}
		for _try in range(3):
			var w0: Vector3 = line_end + line_dir * FLANK_GAP if side == 0 \
				else line_start - line_dir * (FLANK_GAP + ww)
			wplan = _mono_formation_slots(w0, w0 + line_dir * ww, wing)
			if (wplan["slots"] as Array).size() >= wing.size():
				break
			ww *= 1.5
		if (wplan["slots"] as Array).size() < wing.size():
			continue
		var wf: Array = wplan["flat"]
		for i in range(wf.size()):
			out["slots"].append(wplan["slots"][i])
			out["rows"].append(wplan["rows"][i])
			out["flat"].append(wf[i])
	return out

## Зазор между краем фронта и крылом конницы, м
const FLANK_GAP := 3.0

func _movable_count() -> int:
	var c := 0
	for u in selected_units:
		if is_instance_valid(u) and u.has_method("command_move"):
			c += 1
	return c

## Свёрнутые события мыши обрабатываются здесь — ровно один пересчёт за кадр
## отрисовки, и только если курсор реально сместился
func _process(_delta: float) -> void:
	if not _fa_pending.is_empty():
		_fa_tick()
	# Часы подсистемы (perf_config.sys_meter, qa_bigstand): одна проверка bool
	if not _OptSys.sys_meter:
		_process_timed(_delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_process_timed(_delta)
	_OptSys.sys_add("selection", Time.get_ticks_usec() - _sys_t0)

func _process_timed(_delta: float) -> void:
	if not _dec_add.is_empty():
		flush_sel_decals()
	if not _fb_wait.is_empty():
		_fb_flush()
	if not _order_q.is_empty():
		var _sd0: int = Time.get_ticks_usec() if _OptSys.sys_meter else 0
		_ob_drain()
		if _OptSys.sys_meter:
			_OptSys.sys_add("sel:раздача", Time.get_ticks_usec() - _sd0)
			_sd0 = Time.get_ticks_usec()
		# Очередь клика дописала разметку отрядов — контуры маркера [A] за ней
		if _am_flash_sids.size() > 0:
			_am_flash_refresh()
			if _OptSys.sys_meter:
				_OptSys.sys_add("sel:маркер [A]", Time.get_ticks_usec() - _sd0)
	elif _am_flash_sids.size() > 0:
		_am_flash_refresh()
		_am_flash_sids = []
	_form_hint_tick()
	if not _fp_pending:
		return
	_fp_pending = false
	if _fp_mouse.distance_squared_to(_fp_last) < FP_MIN_MOVE_SQ:
		return
	_fp_last = _fp_mouse
	_update_formation_preview(_fp_mouse)

## ═══════════════════════════════════════════════════════════════════════════
## ПРИЗРАК СТРОЯ В ТОЧКЕ ПРИКАЗА (ТЗ 23.09.2026, п. 4)
## ═══════════════════════════════════════════════════════════════════════════
## Заказ: «вместо банальных кружочков скопировать текущий боевой порядок и
## нарисовать силуэты в точке назначения».
##
## СТРОЙ КОПИРУЕТСЯ, А НЕ СТРОИТСЯ ЗАНОВО. Берутся ФАКТИЧЕСКИЕ смещения
## бойцов от их центра и переносятся в точку клика — то есть ровно то, что
## сделает сам приказ (_issue_march_keeping_shape переносит блок целиком).
## Построй я здесь «правильную» сетку — призрак обещал бы одно, а войска
## встали бы иначе, и это хуже, чем не показывать ничего.
##
## ЗАЖИМ ТОТ ЖЕ, ЧТО У ПРИКАЗА (SHAPE_CLAMP_SLACK): растянутый боем отряд
## переносит не «колбасу», а собранный блок, и призрак обязан показывать
## собранный.
##
## ПОТОЛОК ЧИСЛА СИЛУЭТОВ — ЭТО ПРОРЕЖИВАНИЕ, А НЕ ОТКАЗ РИСОВАТЬ.
## Первая версия выше порога показывала одно кольцо, и владелец увидел ровно
## это: «при 3+ отрядах жёлтые призраки пропадают» — три отряда копейщиков
## это 180 моделей против прежнего порога 120. Но и рисовать все 600 нельзя:
## это 600 unproject_position и жёлтая каша на пол-экрана.
##
## Поэтому силуэты ПРОРЕЖИВАЮТСЯ РАВНОМЕРНО: показывается каждый k-й слот,
## k = ceil(n / GHOST_MAX_SLOTS). Форма строя от этого не меняется — она
## задаётся расположением точек, а не их плотностью, — а число примитивов
## остаётся ограниченным при любом размере армии
const GHOST_MAX_SLOTS := 160

## Куда боец пойдёт по только что отданному приказу. `post_pos` переписывает
## ЛЮБОЙ command_move (см. CLAUDE.md, «post_pos — это НЕ разметка отряда»),
## поэтому сразу после приказа там лежит именно цель этого приказа
func _order_point_of(u: Node) -> Vector3:
	var un := u as Unit
	if un == null:
		return (u as Node3D).global_position
	var p: Vector3 = un.post_pos
	if p == Vector3.ZERO or p.x == INF:
		p = un.global_position
	p.y = 0.0
	return p

func _flash_destination(movable: Array, center: Vector3, run: bool = false) -> void:
	if _fp == null or camera == null or movable.is_empty():
		return
	var elev := Vector3(0.0, 0.5, 0.0)
	# ОДИНОЧКА (рабочий, монах, один боец) — кольцо, а не «строй из одного»
	if movable.size() == 1:
		_fp.flash_ping(camera.unproject_position(center + elev), run)
		return
	# Шаг прореживания: сколько бы ни было выделено, точек не больше потолка
	var step: int = maxi(int(ceil(float(movable.size()) / float(GHOST_MAX_SLOTS))), 1)
	var slots: Array = []
	var i := 0
	for u in movable:
		if i % step == 0:
			slots.append(camera.unproject_position(_order_point_of(u) + elev))
		i += 1
	if slots.is_empty():
		_fp.flash_ping(camera.unproject_position(center + elev), run)
		return
	# Курс — от центра ВЫДЕЛЕНИЯ к точке приказа; угол считается в ЭКРАННЫХ
	# координатах, как и у растяга: камера повёрнута, и мировой угол дал бы
	# треугольники, глядящие мимо
	var centroid: Vector3 = GameManager._centroid_of(movable)
	centroid.y = 0.0
	var course: Vector3 = center - centroid
	course.y = 0.0
	if course.length() < 0.01:
		course = Vector3.FORWARD
	course = course.normalized()
	var c_scr: Vector2 = camera.unproject_position(center + elev)
	var f_scr: Vector2 = camera.unproject_position(center + course * 2.0 + elev)
	_fp.flash_formation(slots, (f_scr - c_scr).angle() + PI * 0.5, run)

func _update_formation_preview(mouse_screen: Vector2) -> void:
	if _fp == null:
		return
	var cnt := _movable_count()
	# ПОДСКАЗКА ВНЕ РАСТЯГА — ПО МЕСТУ И КУРСУ ОТРЯДОВ (ТЗ 25.11.2026, п. 5,
	# ручка form_hint_inplace). Клавиша/кнопка строя без зажатой ПКМ рисовала
	# превью от точки ПРОШЛОЙ протяжки к курсору — линия ложилась как попало
	# («криво, не по направлению отрядов»). Теперь это та же линия на месте,
	# по которой перестраивает кнопка (_inplace_line)
	var w_start: Vector3 = _rmb_world_start
	var w_end := Vector3.ZERO
	var s_start: Vector2 = _rmb_screen_start
	var s_end: Vector2 = mouse_screen
	var hint: bool = _OptSys.form_hint_inplace and not _rmb_drag_active()
	if hint:
		var line: Array = _inplace_line()
		if cnt == 0 or line.is_empty():
			_fp.hide_all()
			return
		w_start = line[0]
		w_end = line[1]
		s_start = camera.unproject_position(w_start)
		s_end = camera.unproject_position(w_end)
	else:
		if cnt == 0 or _rmb_world_start == Vector3.ZERO:
			_fp.hide_all()
			return
		var hit := _screen_ray_hit(mouse_screen, Constants.LAYER_GROUND)
		if not hit.has("position"):
			_fp.hide_all()
			return
		w_end = hit["position"]

	var world_end: Vector3 = w_end
	world_end.y = 0.0
	var line_vec   := world_end - w_start
	if line_vec.length() < 0.1:
		_fp.hide_all()
		return
	# Растяг в скалу (ТЗ 15.12.2026, п. 2): мест не рисуем — знак запрета у
	# курсора, отпускание приказа не отдаст (_line_on_cliff)
	if not hint and (_cliff_at(world_end) or _cliff_at(w_start) or _cliff_at((w_start + world_end) * 0.5)):
		_fp.hide_all()
		if not _cursor_is_forbid():
			_fp.flash_forbid(mouse_screen)
		return

	# Превью считается ТОЙ ЖЕ раскладкой, что и сам приказ (секции или эшелоны
	# Combined Arms, см. _execute_line_formation), — иначе игрок видел бы одно
	# построение при растягивании и другое по отпусканию кнопки
	var movable: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u.has_method("command_move"):
			movable.append(u)
	var slots: Array
	var per_squad: Array = _inplace_lines() if (hint and _OptSys.form_inplace_per_squad and not net_sink.is_valid()) else []
	if not per_squad.is_empty():
		# Подсказка — те же места, что даст кнопка: каждый отряд на своём месте
		slots = []
		for pp in per_squad:
			slots.append_array(_mono_formation_slots(pp[0], pp[1], pp[2])["slots"])
	elif _Formations.is_mixed(movable):
		slots = _layered_formation_slots(w_start, world_end, movable)["slots"]
	else:
		slots = _mono_formation_slots(w_start, world_end, movable)["slots"]

	var line_dir   := line_vec.normalized()
	var facing_dir := Vector3(line_dir.z, 0.0, -line_dir.x)
	var mid_world  := (w_start + world_end) * 0.5
	var elev       := Vector3(0, 0.5, 0)
	var mid_scr    := camera.unproject_position(mid_world + elev)
	var face_scr   := camera.unproject_position(mid_world + facing_dir * 2.0 + elev)
	var facing_angle := (face_scr - mid_scr).angle() + PI * 0.5

	var screen_slots: Array = []
	for slot in slots:
		screen_slots.append(camera.unproject_position((slot as Vector3) + elev))

	_fp.show_formation(screen_slots, facing_angle, s_start, s_end)

# ═════════════════════════════════════════════════════════════════════════════
# РАСТЯНУТАЯ ЛИНИЯ = МАРШЕВЫЙ ШАГ СТРОЕМ.
#
# Два режима движения различаются ИМЕННО ЖЕСТОМ, а не составом выделения:
#   • короткий ПКМ по карте  → БЫСТРЫЙ ШАГ: отряд идёт полным ходом, строй
#     держит вольно (см. _issue_formation_move);
#   • ПКМ с растягиванием    → МАРШ: игрок сам нарисовал фронт, отряд идёт
#     шагом и держит нарисованный «кирпичик» на всём пути.
#
# РАНЬШЕ БЫЛО НАОБОРОТ: короткий клик уводил отряд маршем на половине скорости,
# а растянутая линия — бегом врассыпную. То есть жест, которым игрок задаёт
# строгий строй, этот строй как раз и ломал.
# ═════════════════════════════════════════════════════════════════════════════
## ── НИ ОДИН ВЫДЕЛЕННЫЙ БОЕЦ НЕ ОСТАЁТСЯ БЕЗ ПРИКАЗА ────────────────────────
## Жалоба владельца: из пяти выделенных отрядов один игнорирует команду и
## остаётся стоять с жёлтым кольцом. Так и было — и не в одном месте:
##   • эшелон, которому не хватило длины нарисованной линии, ПРОПУСКАЛСЯ
##     целиком (_layered_formation_slots, ветка `continue`);
##   • бойцы вне реестра отрядов (sid = 0) выпадали из сетки блоков
##     (_issue_group_grid_move) — а она при этом возвращала «приказ отдан»;
##   • несовпадение числа мест и бойцов ОТМЕНЯЛО ВЕСЬ приказ разом
##     (`if slots.size() < flat.size(): return`).
##
## Ловить каждый случай по отдельности бессмысленно — их будет ещё, раскладка
## строя живёт и меняется. Здесь стоит ОБЩАЯ страховка: кто не получил места в
## плане, идёт в точку приказа обычным шагом. Это хуже строя, но несравнимо
## лучше «отряд не пошёл».
##
## Возвращает, скольких пришлось спасать: число читает стенд qa_orders — в
## норме оно ноль, и рост означает, что раскладка снова начала терять людей
var last_unordered: int = 0

func _order_leftovers(movable: Array, served: Array, fallback: Vector3,
		course: Vector3, run: bool = false) -> int:
	var got: Dictionary = {}
	for u in served:
		got[u] = true
	var n := 0
	for u in movable:
		if got.has(u) or not is_instance_valid(u):
			continue
		u.command_move(fallback, false, course, false, true, run)
		n += 1
	last_unordered = n
	return n

## keep_am — вызов из строя по линии С БОЕМ (attack_move_line): режим [A]
## ставится следом, снимать его здесь нечего
## ── ИДУЩИЕ В КРЕПОСТЬ НЕ БЕРУТ ПРИКАЗ ОБЩЕГО ВЫДЕЛЕНИЯ (ТЗ 22.11.2026, день,
## п. 3, ручка castle_trip_keep) ─────────────────────────────────────────────
## Партия .exe 22.11: 9 отмен похода в крепость за 7 минут, все «MOVING, цели
## нет, приказ игрока» через 0.6-3.9 с после заявки — отряд, посланный «В
## замок» (или вставший в очередь лечения после паники и вернувший управление),
## оставался в общем выделении, и следующий клик игрока по армии отдавал приказ
## и ему: крепость видела «идёт без отхода по чужому приказу» и отменяла поход
## (Castle, сторож «ОТРЯД ОБЯЗАН ДОЙТИ»), всадники разворачивались в рубку.
## Теперь в СМЕШАННОМ выделении идущие в крепость перед раздачей приказа
## снимаются из выделения и продолжают путь; выделены ТОЛЬКО они — это явный
## приказ игрока, и он, как прежде, отменяет поход
var castle_bound_drops: int = 0     # стендам и телеметрии

func _castle_bound(u) -> bool:
	if u == null or not is_instance_valid(u) or not (u is Unit):
		return false
	var s: int = (u as Unit).squad_id
	return s > 0 and (GameManager.squad_is_to_castle(s) or GameManager.squad_in_heal_queue(s))

func drop_castle_bound() -> bool:
	if not _OptSys.castle_trip_keep or selected_units.is_empty():
		return false
	var bound := 0
	var free := 0
	if _OptSys.click_sel_memo:
		# Ответ один на отряд: два запроса к GameManager на бойца — 2-2.5 мс на
		# 1470 выделенных, и клик [A] звал это дважды
		var by_sid: Dictionary = {}
		for u in selected_units:
			if u == null or not is_instance_valid(u) or not (u is Unit):
				continue
			var s0: int = (u as Unit).squad_id
			var bv: Variant = by_sid.get(s0)
			if bv == null:
				bv = _castle_bound(u)
				by_sid[s0] = bv
			if bool(bv):
				bound += 1
			else:
				free += 1
	else:
		for u in selected_units:
			if u == null or not is_instance_valid(u) or not (u is Unit):
				continue
			if _castle_bound(u):
				bound += 1
			else:
				free += 1
	if bound == 0 or free == 0:
		return false
	var keep: Array = []
	for u2 in selected_units:
		if u2 != null and is_instance_valid(u2) and not _castle_bound(u2):
			keep.append(u2)
	_clear_selection()
	for u3 in keep:
		_select_one(u3)
	GameManager.on_selection_changed(selected_units, true)
	castle_bound_drops += bound
	return true

func _execute_line_formation(line_start: Vector3, line_end: Vector3, keep_am: bool = false,
		only: Array = [], quiet: bool = false) -> void:
	if net_sink.is_valid():
		net_sink.call({"op": "line", "a": line_start, "b": line_end, "keep_am": keep_am})
		return
	if not keep_am:
		drop_castle_bound()
	# ПРОТЯЖКА — ТОЖЕ ПРИКАЗ ИГРОКА: снимает Attack-Move, как ПКМ в точку
	# (ТЗ 28.10.2026, пятое письмо; прежде командир возвращал отряд к точке
	# [A] после первой же стычки, то есть отменял приказ игрока)
	if not keep_am and not quiet and _squad_commander != null and is_instance_valid(_squad_commander):
		_squad_commander.call("_cancel_for_selection", self)
	# only — перестройка одного отряда на месте (reform_selection_in_place):
	# раскладывается только он; quiet — реплики и снятие [A] уже отданы первым
	var movable: Array = []
	for u in (only if not only.is_empty() else selected_units):
		if is_instance_valid(u) and u.has_method("command_move"):
			movable.append(u)
	if movable.is_empty():
		return
	if (line_end - line_start).length() < 0.2:
		if only.is_empty():
			_issue_formation_move(line_start)   # клич подаст она сама
		return
	if not quiet:
		_order_battle_cry(movable)   # марш по линии — такой же приказ, те же правила
	# ── «ДЕРЖАТЬ СТРОЙ» — ТОЛЬКО НА БОЛЬШОМ ВЫДЕЛЕНИИ ───────────────────────
	# Растягивание ПКМ — единственный жест, которым игрок задаёт линию и
	# направление фронта, и звучит он в момент ОТПУСКАНИЯ кнопки: именно сюда
	# приходит завершённый жест (см. _unhandled_input).
	#
	# УСЛОВИЕ СУЖЕНО ПО ЗАКАЗУ ВЛАДЕЛЬЦА. Было «копейщики любой численностью
	# ЛИБО пять отрядов», и первая половина оказалась спамом: строй по линии —
	# это обычный микро-контроль, игрок растягивает им два-три отряда десятки
	# раз за бой, и на каждый растяг кричали. Осталось одно требование, то же,
	# что у прочих массовых реплик: пять отрядов и больше
	if not quiet and _mass_selection():
		AudioManager.play_voice("hold_line")
	var line_vec := line_end - line_start
	var flat: Array
	var slots: Array
	var rows: Array
	var _lf_t0: int = Time.get_ticks_usec()
	if _Formations.is_mixed(movable):
		# COMBINED ARMS: смешанное выделение строится эшелонами по типу войск
		# (копейщики / лучники / мечники), см. _layered_formation_slots
		var lplan := _layered_formation_slots(line_start, line_end, movable)
		flat  = lplan["flat"]
		slots = lplan["slots"]
		rows  = lplan["rows"]
	else:
		# СЕКЦИИ: каждый отряд получает свой участок линии и не перемешивается
		# с соседями (см. _block_formation_slots).
		# ПОРЯДОК БОЙЦОВ БЕРЁТСЯ ИЗ ПЛАНА, а не из _blocks_flat: внутри блока
		# состав пересортирован по фактическому положению, и старый «порядок
		# реестра» рассыпал бы соответствие слотов бойцам
		var plan := _mono_formation_slots(line_start, line_end, movable)
		flat  = plan["flat"]
		slots = plan["slots"]
		rows  = plan["rows"]
	# ── НЕСОВПАДЕНИЕ ЧИСЛА МЕСТ НЕ ОТМЕНЯЕТ ПРИКАЗ ──────────────────────────
	# Здесь стоял `return`: план вышел короче состава — и НИКТО никуда не шёл,
	# включая отряды, места которым посчитались нормально. Теперь обслуживаем
	# столько, сколько мест есть, а остальных подбирает страховка ниже
	var served: int = mini(slots.size(), flat.size())
	if _OptSys.sys_meter:
		_OptSys.sys_add("lf_plan", Time.get_ticks_usec() - _lf_t0)
	_lf_t0 = Time.get_ticks_usec()
	# ЕДИНЫЙ ФРОНТ: направление взгляда считается ОДИН РАЗ по нарисованной
	# линии и выдаётся всем бойцам. Тот же вектор рисует превью формации,
	# так что отряд встаёт ровно так, как игрок видел при растягивании
	var line_dir   := line_vec.normalized()
	var facing_dir := Vector3(line_dir.z, 0.0, -line_dir.x)
	# ── БОЛЬШОЙ РАСТЯГ РАЗДАЁТСЯ ПО ОТРЯДАМ ОЧЕРЕДЬЮ (ТЗ 20.11.2026, ручка
	# order_batch_line): растяг ПКМ шёл мимо order_batch — 480-1160 command_move
	# в обработчике ввода, кадры 50-110 мс «между кадрами» (партия 19.11: 35
	# таких кликов). Малый клик (до order_batch_min_men бойцов) — как раньше,
	# сразу: стенды и микроконтроль читают посты в том же кадре
	if _OptSys.order_batch and _OptSys.order_batch_line and served >= _OptSys.order_batch_min_men:
		var by_sq: Dictionary = {}
		for i in range(served):
			flat[i].formation_row = int(rows[i])
			var sq_i: int = (flat[i] as Unit).squad_id if flat[i] is Unit else 0
			var g: Variant = by_sq.get(sq_i)
			if g == null:
				g = [[], {}]
				by_sq[sq_i] = g
			((g as Array)[0] as Array).append(flat[i])
			((g as Array)[1] as Dictionary)[flat[i].get_instance_id()] = slots[i]
		for sq_k in by_sq:
			var men_s: Array = (by_sq[sq_k] as Array)[0]
			var slot_of: Dictionary = (by_sq[sq_k] as Array)[1]
			var sid_l: int = int(sq_k)
			var fn_one := func(x, _i: int) -> void:
				var sp: Variant = slot_of.get((x as Object).get_instance_id())
				if sp != null:
					x.command_move(sp, true, facing_dir, false, true)
			var fn := func(m: Array) -> void:
				# Отряд растяга — тоже по бюджету кадра (order_batch_split)
				if _OptSys.order_batch_split and _ob_running and sid_l > 0:
					_ob_each(sid_l, m, fn_one)
					return
				for x in m:
					fn_one.call(x, 0)
			if not _ob_hold(men_s, fn):
				fn.call(men_s)
	else:
		for i in range(served):
			# Ряд в фаланге — для порядка построения (глубина в шеренге)
			flat[i].formation_row = int(rows[i])
			# player_order = true: приказ игрока непрерываем FORCED_MOVE_SEC секунд
			# (см. Unit._move_lock) — иначе отряд, которому дали приказ вплотную к
			# врагу, перехватывается на первом же шаге и с места не уходит
			flat[i].command_move(slots[i], true, facing_dir, false, true)
	# РАЗМЕТКА ОСТАЁТСЯ ЗА ОТРЯДОМ. Благодаря ей после потерь можно сомкнуть
	# ряды: выживших пересаживают на первые места списка, и задняя шеренга
	# переходит вперёд на места павших (см. GameManager.squad_close_ranks)
	if _OptSys.sys_meter:
		_OptSys.sys_add("lf_issue", Time.get_ticks_usec() - _lf_t0)
	_lf_t0 = Time.get_ticks_usec()
	_remember_formation(flat, slots, facing_dir, true)
	if _OptSys.sys_meter:
		_OptSys.sys_add("lf_remember", Time.get_ticks_usec() - _lf_t0)
	_lf_t0 = Time.get_ticks_usec()
	# ── И НИКОГО НЕ ЗАБЫЛИ ──────────────────────────────────────────────────
	# Эшелон, которому не хватило длины линии, план пропускает целиком; после
	# этого его бойцы стояли с жёлтым кольцом и без приказа
	_order_leftovers(movable, flat.slice(0, served), line_start, facing_dir)
	if _OptSys.sys_meter:
		_OptSys.sys_add("lf_left", Time.get_ticks_usec() - _lf_t0)

# ─── Существующие методы ─────────────────────────────────────────────────────

func _update_drag_rect(a: Vector2, b: Vector2) -> void:
	drag_rect_ui.visible = true
	var pos  := Vector2(min(a.x, b.x), min(a.y, b.y))
	var size := Vector2(abs(a.x - b.x), abs(a.y - b.y))
	drag_rect_ui.position = pos
	drag_rect_ui.size     = size

func _screen_ray_hit(screen_pos: Vector2, mask: int) -> Dictionary:
	var from := camera.project_ray_origin(screen_pos)
	var to   := from + camera.project_ray_normal(screen_pos) * 1000.0
	var space_state := camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = mask
	var hit: Dictionary = space_state.intersect_ray(query)
	# ── ЗЕМЛЯ — РЕЛЬЕФ, А НЕ ПЛИТА y = 0 (ТЗ 26.11.2026, п. 4) ──────────────
	# Коллайдер земли плоский, а грунт — ±0.85 м гармоник, холмы и русло:
	# точка приказа уезжала вдоль взгляда на высоту/tan 45° (тот же сдвиг,
	# что 23.11 сняли у постройки). Уточняем тем же приёмом, что _pick_at
	if mask == Constants.LAYER_GROUND and _OptSys.order_ray_terrain and hit.has("position"):
		var dirn: Vector3 = camera.project_ray_normal(screen_pos)
		if absf(dirn.y) > 1e-4:
			var gp: Vector3 = hit["position"]
			for _it in range(4):
				var hy: float = GameManager.get_terrain_height(gp.x, gp.z)
				var t2: float = (hy - from.y) / dirn.y
				if t2 <= 0.0:
					break
				var gp2: Vector3 = from + dirn * t2
				var done: bool = gp2.distance_squared_to(gp) < 1e-4
				gp = gp2
				if done:
					break
			hit["position"] = Vector3(gp.x, GameManager.get_terrain_height(gp.x, gp.z), gp.z)
	return hit

# ─────────────────────────────────────────────────────────────────────────────
# ПРИОРИТЕТ КЛИКА: ЧТО ИМЕННО ПОД КУРСОРОМ
#
# Коллайдер дерева — цилиндр радиусом 1.35 и ВЫСОТОЙ 4.8 м: он обязан покрывать
# всю крону, иначе по кроне нельзя кликнуть. Но камера смотрит сверху под углом,
# поэтому этот столб воздуха накрывает и землю ПЕРЕД деревом: клик по жиле
# золота, лежащей у ствола, ловил дерево, и рабочий уходил рубить лес.
#
# intersect_ray возвращает только БЛИЖАЙШЕЕ попадание, поэтому идём по лучу
# насквозь (исключая уже найденные тела) и собираем всех кандидатов, пока не
# упрёмся в землю.
#
# ПРАВИЛО ВЫБОРА: побеждает тот, чьё ОСНОВАНИЕ ближе к точке, куда курсор
# показывает НА ЗЕМЛЕ. Луч продолжается до плоскости грунта, и дальше сравнение
# идёт в плане (по x/z), а не в воздухе:
#   • клик по жиле у ствола — точка земли лежит на жиле, она и выигрывает;
#   • клик по стволу — точка земли уходит за дерево, но комель всё равно ближе
#     к ней, чем соседняя жила, поэтому дерево остаётся выбранным;
#   • клик по верхушке крупного здания — из дистанции вычитается его габарит,
#     поэтому замок не проигрывает случайному бойцу у стены.
# При равенстве (обе дистанции внутри собственного габарита) выигрывает МЕНЬШИЙ
# объект: мелкая цель точнее, по крупной попасть проще в другом месте.
# ─────────────────────────────────────────────────────────────────────────────
const PICK_MAX_HITS := 8
## Разница счёта, ниже которой кандидаты считаются равными
const PICK_TIE := 0.01

## Высота туловища спрайта бойца: на неё считается поправка ракурса
const UNIT_BODY_H := 1.0
## ЛКМ: рамка фигуры бойца на земле под курсором. Вбок — полуширина фигуры,
## к камере от ступней — LMB_FRONT_PAD, вглубь кадра — рост × наклон луча +
## LMB_TOP_PAD (точка земли под курсором на макушке лежит за спиной бойца)
const LMB_SIDE := 0.85
const LMB_SIDE_CAV := 1.25
## Рамка: фигура бойца на экране от ступней до этой высоты, м (ручка box_select_figure)
const BOX_FIG_H := 1.2
const BOX_FIG_H_CAV := 1.6
## Полуширина фигуры для рамки, м
const BOX_FIG_HALF_W := 0.25
## Крупная фигура (pick_body_h > 0: всадник, катапульта): рост = pick_body_h ×
## BOX_BIG_H_MULT, полуширина = pick_radius + BOX_BIG_W_PAD (ручка box_select_body)
const BOX_BIG_H_MULT := 1.5
const BOX_BIG_W_PAD := 0.1
## Рамка не больше этого размера, никого не поймавшая, — небрежный клик (px)
const BOX_CLICK_MAX := 28.0
var box_as_click: int = 0         # стендам
const LMB_FRONT_PAD := 0.55
const LMB_TOP_PAD := 0.35
const LMB_BODY_H := 1.9
const LMB_BODY_H_CAV := 2.3
var lmb_miss_drops: int = 0       # стендам

func _lmb_on_figure(u: Unit, screen_pos: Vector2, ground: Vector3) -> bool:
	if camera == null or u == null or not is_instance_valid(u):
		return true
	if _lmb_on_figure_at(u, screen_pos, ground, u.global_position):
		return true
	# Фигура НАРИСОВАНА в draw_position (ТЗ 01.12.2026, вечер, box_select_body):
	# на ходу рисунок догоняет логическую точку — клик по нему тоже попадание
	if _OptSys.box_select_body:
		var dp: Vector3 = u.draw_position()
		if dp.distance_squared_to(u.global_position) > 1e-4:
			return _lmb_on_figure_at(u, screen_pos, ground, dp)
	return false

func _lmb_on_figure_at(u: Unit, screen_pos: Vector2, ground: Vector3, up: Vector3) -> bool:
	var dirn: Vector3 = camera.project_ray_normal(screen_pos)
	if absf(dirn.y) < 1e-4:
		return true
	var lean := Vector2(dirn.x, dirn.z) / absf(dirn.y)
	var ll: float = lean.length()
	var d := Vector2(ground.x - up.x, ground.z - up.z)
	var side_max: float = LMB_SIDE
	var h: float = LMB_BODY_H
	var big: float = u.pick_body_h()
	if big > 0.0:
		side_max = u.pick_radius() + 0.4
		h = big * 2.0
	elif u.is_cavalry():
		side_max = LMB_SIDE_CAV
		h = LMB_BODY_H_CAV
	if ll < 0.01:
		return d.length() <= side_max
	var ax: Vector2 = lean / ll
	var along: float = d.dot(ax)
	var side: float = absf(d.x * ax.y - d.y * ax.x)
	return side <= side_max and along >= -LMB_FRONT_PAD and along <= h * ll + LMB_TOP_PAD
## ── ЯКОРЬ КЛИКА ПЕХОТИНЦА — СЕРЕДИНА ТУЛОВИЩА, А НЕ СТУПНИ (ТЗ 18.09.2026, п. 3)
## Счёт кандидата — расстояние от якоря до ТОЧКИ ЗЕМЛИ под курсором минус
## радиус, и якорь стоял у ступней: круг попадания на экране был симметричен
## вокруг ног — половина его лежала в пустой траве ПОД спрайтом, а шлем и
## копьё на 1.5-2 м выше ступней оставались вне круга («клики попадают в
## пустую зону под спрайтом»). Якорь уходит за ступни на lean × UNIT_PICK_MID,
## как у тролля (pick_body_h): круг накрывает фигуру от колен до макушки
const UNIT_PICK_MID := 0.45
## Выше этой высоты по своему спрайту пехотинец курсор НЕ накрывает (макушка):
## кандидат, у которого «высота» больше, стоит перед точкой клика, а не под
## ней — сосед на метр ближе к камере перехватывал клик по туловищу заднего
## (qa_knights_push A0б). Сверх потолка отрыв идёт в счёт
const UNIT_PICK_TOP := 1.8
## Потолок поправки: при совсем пологой камере боец не должен «расползаться»
const UNIT_PICK_MAX := 2.5
## Запас радиуса сбора кандидатов под КРУПНОГО бойца (тролль): его якорь
## уезжает от ног на lean × pick_body_h, и круг у ног шире пехотного
const BIG_PICK_EXTRA := 4.0

## Габарит объекта в плане: на столько «прощается» промах по земле.
## unit_slack — габарит бойца с поправкой на наклон камеры (см. _pick_at)
func _pick_radius(node, unit_slack: float = 0.35) -> float:
	if node is Building:
		var s: Vector3 = (node as Building).build_size
		return maxf(s.x, s.z) * 0.5
	if node is ResourceNode:
		var rn := node as ResourceNode
		if rn.resource_type == Constants.RESOURCE_WOOD:
			# СТВОЛ, А НЕ КРОНА. Здесь стояло 1.35 — радиус прежнего коллайдера
			# «на весь спрайт». Кликбокс дерева ужат до ствола (см.
			# ResourceNode.TRUNK_PICK_RADIUS), и наземный круг обязан поехать
			# следом: иначе луч не находил бы дерево, а счёт всё равно считался
			# бы по кроне, и правило «что подсвечено, то и приказано» разъехалось
			return ResourceNode.TRUNK_PICK_RADIUS
		return 0.85 * rn.size_scale
	return unit_slack    # боец

## Кого предпочесть при РАВНОМ счёте. Боец важнее жилы и здания: маски
## столкновений везде нулевые, поэтому бойцы свободно стоят на габарите
## построек, и клик по бойцу внутри коробки замка обязан выбрать бойца.
##
## ── РУДА ВЫШЕ ДЕРЕВА, И ЭТО ПОЛОВИНА ЛЕЧЕНИЯ «КЛИКНУЛ ПО КАМНЮ — ПОШЁЛ РУБИТЬ
## СОСЕДНИЙ КУСТ» ────────────────────────────────────────────────────────────
## Раньше вся растительность и вся руда делили один ранг 1, и спор решался
## размером: «по мелкой цели попасть труднее, она и важнее». Звучит логично, но
## работает наоборот, потому что радиусы тут несравнимы. У дерева наземный круг
## ФИКСИРОВАННЫЕ 1.35 м (коллайдер накрывает всю крону, чтобы ПКМ по любой ветке
## отправлял рубить), а у куска руды — 0.85 × size_scale, то есть от 1.36 м у
## крупного самородка до 0.53 м у мелкого осколка. Осколок формально «мельче» и
## выигрывал спор — но лишь тогда, когда вообще до него доходило: чаще счёт у
## дерева оказывался строго лучше, потому что его круг вчетверо больше по
## площади и накрывал точку земли целиком.
##
## В лесу и на опушке — а руду генератор ставит именно там — куст или ствол
## почти всегда стоит в паре метров от кучи. Поэтому: если под курсором есть и
## руда, и дерево, выигрывает руда. Обратный случай безопасен — целясь в ствол
## посреди леса, игрок просто не наводит курсор на самородок, и руда в
## кандидатах не появляется вовсе
func _pick_rank(node) -> int:
	if node is Unit:
		return 0
	if node is Node and (node as Node).is_in_group("sheep"):
		return 1
	if node is ResourceNode:
		return 1 if (node as ResourceNode).resource_type != Constants.RESOURCE_WOOD else 2
	return 3

## Разбор клика: {"target": Node|null, "position": Vector3}
## position — точка на земле (или на ближайшем теле, если земли на луче нет)
## Зондам (qa_ford_stump): цель «под курсором», минуя луч — сейв владельца
## грузится без пластин клика у части построек. В игре всегда null
var qa_pick_override: Node3D = null

## fig (ТЗ 27.11.2026, ручка lmb_pick_figure): 1 — бойцы в кандидатах только те,
## чью фигуру накрывает курсор (_lmb_on_figure); 2 — то же и только свои.
## Раньше рамка фигуры сверялась у ОДНОГО победителя: в строю побеждал сосед
## сбоку, «накрытый выше», рамку не проходил — и клик по бойцу уходил в траву
func _pick_at(screen_pos: Vector2, mask: int, fig: int = 0) -> Dictionary:
	if not net_pick.is_empty():
		return net_pick
	if qa_pick_override != null and is_instance_valid(qa_pick_override):
		return {"target": qa_pick_override, "position": qa_pick_override.global_position}
	var out := {"target": null, "position": Vector3.ZERO}
	if camera == null:
		return out
	var from  := camera.project_ray_origin(screen_pos)
	var dirn  := camera.project_ray_normal(screen_pos)
	var to    := from + dirn * 1000.0
	var space := camera.get_world_3d().direct_space_state
	# ── БОЙЦЫ ИЩУТСЯ ПО СЕТКЕ, А НЕ ЛУЧОМ ───────────────────────────────────
	# У юнитов больше нет физических тел (см. шапку Unit.gd): тело стоило
	# 5.7 мкс на бойца в кадр только за факт своего существования в
	# PhysicsServer3D, при том что маски в проекте нулевые и ни с чем оно не
	# сталкивалось. Единственным его потребителем был вот этот клик.
	#
	# Правило выбора при этом не меняется НИ НА ЙОТУ: победитель и раньше
	# определялся расстоянием ОТ ОСНОВАНИЯ объекта ДО ТОЧКИ ЗЕМЛИ под курсором
	# (переменная ground ниже), а не геометрией коллайдера — луч лишь собирал
	# список кандидатов. Теперь тот же список для бойцов даёт запрос к
	# пространственной сетке вокруг той же самой точки земли.
	var want_units: bool = (mask & Constants.LAYER_UNITS) != 0
	var ray_mask: int = mask & ~Constants.LAYER_UNITS
	var exclude: Array[RID] = []
	var best: Node = null
	var best_score := INF
	var best_radius := INF
	var best_rank := 99
	## Насколько высоко по картинке победителя стоит курсор (см. разбор ниже)
	var best_height := -INF
	var first_pos := Vector3.ZERO
	var have_pos  := false
	# ТОЧКА ЗЕМЛИ ПОД КУРСОРОМ. Грунт плоский (get_terrain_height = 0), поэтому
	# пересечение с плоскостью y=0 считается аналитически и не зависит от того,
	# перехватил ли луч коллайдер земли
	var ground := Vector2(INF, INF)
	if absf(dirn.y) > 1e-4:
		var t_g: float = -from.y / dirn.y
		if t_g > 0.0:
			var gp := from + dirn * t_g
			# ── РЕЛЬЕФ (спринт 20, модуль 3.1) ─────────────────────────────
			# Плоскость y = 0 промахивалась по бойцу на плато: точка земли
			# уезжала на высоту/tan(наклон) за спину (тролль у пня на +0.8 м —
			# почти метр). Две-три итерации «высота в найденной точке →
			# пересечение с плоскостью этой высоты» сходятся на любом
			# склоне игры; стоит это один клик, не покадровый путь
			for _it in range(3):
				var hy: float = GameManager.get_terrain_height(gp.x, gp.z)
				var t2: float = (hy - from.y) / dirn.y
				if t2 <= 0.0:
					break
				var gp2 := from + dirn * t2
				if gp2.distance_squared_to(gp) < 1e-4:
					gp = gp2
					break
				gp = gp2
			ground = Vector2(gp.x, gp.z)
	# ПОПРАВКА РАКУРСА ДЛЯ БОЙЦА. Курсор наводят на туловище спрайта, а точка
	# земли под курсором уходит за спину бойца на высота/tan(наклон камеры) —
	# при пологой камере это больше метра. Без поправки боец всегда проигрывал
	# зданию, на габарите которого стоит
	var unit_slack := 0.35
	if absf(dirn.y) > 1e-4:
		var lean: float = Vector2(dirn.x, dirn.z).length() / absf(dirn.y)
		unit_slack = minf(0.35 + UNIT_BODY_H * lean, UNIT_PICK_MAX)
	# КАНДИДАТЫ СОБИРАЮТСЯ, ПОТОМ ОЦЕНИВАЮТСЯ. Раньше это был один цикл по лучу;
	# теперь источников два (луч — для построек, жил и грунта; сетка — для
	# бойцов), а правило выбора для них общее и должно применяться одинаково
	var cands: Array = []
	if ray_mask != 0:
		for _i in range(PICK_MAX_HITS):
			var q := PhysicsRayQueryParameters3D.create(from, to)
			q.collision_mask = ray_mask
			q.exclude = exclude
			var hit := space.intersect_ray(q)
			if not hit.has("collider"):
				break
			if hit.has("rid"):
				exclude.append(hit["rid"])
			var hit_pos: Vector3 = hit["position"]
			if not have_pos:
				first_pos = hit_pos
				have_pos  = true
			var node = _resolve_node(hit["collider"])
			if node == null:
				# Земля (или что-то, что не является сущностью игры) — за ней
				# смотреть нечего: всё дальше по лучу скрыто грунтом.
				# Коллайдер земли — плоская плита y = 0: точка на рельефе —
				# найденная выше ground (ТЗ 26.11.2026, п. 4, order_ray_terrain)
				if _OptSys.order_ray_terrain and ground.x != INF:
					out["position"] = Vector3(ground.x,
						GameManager.get_terrain_height(ground.x, ground.y), ground.y)
				else:
					out["position"] = hit_pos
				break
			cands.append(node)
	# Бойцы вокруг точки земли под курсором. Радиус берётся с запасом на
	# поправку ракурса (unit_slack): при пологой камере точка земли уходит
	# за спину бойца больше чем на метр
	if want_units and ground.x != INF:
		var gp3 := Vector3(ground.x, 0.0, ground.y)
		for n in GameManager.unit_grid.query_radius(gp3, unit_slack + 1.0 + BIG_PICK_EXTRA):
			var u := n as Unit
			if u == null or u.is_dead():
				continue
			if fig > 0:
				if fig == 2 and u.faction != ctl_fac:
					continue
				if not _lmb_on_figure(u, screen_pos, gp3):
					continue
			cands.append(u)
	# ── ПОПРАВКА РАКУРСА ДЛЯ ЖИЛ: ВТОРАЯ ПОЛОВИНА ЛЕЧЕНИЯ ───────────────────
	# Она же — корень жалобы «показал на камень, рабочий ушёл к соседнему кусту».
	# Точка земли под курсором лежит НЕ под тем, на что смотрит игрок: наведясь
	# на кусок руды, нарисованный на высоте ~0.6-1.0 м, при камере в 45° игрок
	# получает точку земли примерно на столько же метров ЗА камнем. У бойцов эта
	# поправка есть с самого начала (unit_slack выше), у жил её не было вовсе —
	# то есть кусок руды систематически «проигрывал» самому себе, а выигрывал тот,
	# кто стоял на метр дальше от камеры. В редколесье это почти всегда дерево.
	#
	# Поправка СДВИГАЕТ круг цели, а не раздувает его (как unit_slack). Это
	# принципиально: раздутый круг сделал бы мелкий осколок «жирной» целью и он
	# начал бы перехватывать клики соседей — ровно та болезнь, от которой лечим
	var lean := Vector2.ZERO
	if absf(dirn.y) > 1e-4:
		lean = Vector2(dirn.x, dirn.z) / absf(dirn.y)
	## Длина наклона в квадрате: делитель в пересчёте «отрыв по земле → высота
	## по картинке». Считается один раз на клик, а не на кандидата
	var lean_len2: float = lean.length_squared()
	for node in cands:
		var np: Vector3 = (node as Node3D).global_position
		var radius: float = _pick_radius(node, unit_slack)
		var rank: int = _pick_rank(node)
		var anchor := Vector2(np.x, np.z)
		if node is ResourceNode:
			var bh: float = (node as ResourceNode).pick_body_h()
			if bh > 0.0:
				anchor += lean * bh
		elif node is Unit:
			# КРУПНЫЙ БОЕЦ (тролль): зона клика — весь спрайт плюс круг у ног.
			# Якорь уходит под середину рисунка, радиус покрывает ноги и макушку
			var ubh: float = (node as Unit).pick_body_h()
			if ubh > 0.0:
				anchor += lean * ubh
				radius = (node as Unit).pick_radius() + ubh * lean.length()
			else:
				# Пехотинец: якорь под серединой фигуры (ТЗ 18.09.2026, п. 3)
				anchor += lean * UNIT_PICK_MID
		var score: float
		if ground.x == INF:
			# Луч смотрит горизонтально — сравниваем по расстоянию до основания
			score = maxf(np.distance_to(first_pos if have_pos else from) - radius, 0.0)
		elif node is Node and (node as Node).is_in_group("ruins"):
			# Руина попадает сюда ТОЛЬКО лучом по своей пластине (спринт 20):
			# попадание — факт, как у постройки
			score = 0.0
		elif node is Building:
			# ── ПОСТРОЙКА В СПИСКЕ КАНДИДАТОВ ОЗНАЧАЕТ, ЧТО КУРСОР НА ЕЁ
			# КАРТИНКЕ, И ЭТО НЕ ДОПУСК, А ФАКТ ───────────────────────────
			# Здания попадают сюда ТОЛЬКО лучом, а ловит луч пластину, подогнанную
			# под непрозрачную часть рисунка (Building._fit_pick_to_sprite):
			# попадание в пластину и попадание в картинку — одно и то же событие.
			# Считать зданию «промах по земле» после этого незачем и вредно
			score = 0.0
		else:
			score = maxf(anchor.distance_to(ground) - radius, 0.0)
		# ── ГДЕ ИМЕННО ПО КАРТИНКЕ КАНДИДАТА СТОИТ КУРСОР ──────────────────
		# Луч идёт под наклоном, поэтому вдоль него высота и глубина связаны
		# жёстко: точка земли под курсором лежит ровно на lean × h от основания
		# того, чей рисунок курсор накрыл на высоте h. Значит h считается из
		# одного вычитания — и это ЕДИНСТВЕННАЯ величина, по которой можно
		# сказать, кто нарисован ПОВЕРХ: чем выше по своему спрайту накрыт
		# кандидат, тем ближе он к камере
		var height: float = 0.0
		if lean_len2 > 0.0:
			height = maxf((ground - Vector2(np.x, np.z)).dot(lean) / lean_len2, 0.0)
		# Пехотинец: курсор выше макушки — это не он (ТЗ 18.09.2026, п. 3)
		if node is Unit and (node as Unit).pick_body_h() <= 0.0 and height > UNIT_PICK_TOP:
			score += height - UNIT_PICK_TOP
			height = 0.0
		var better := false
		if score < best_score - PICK_TIE:
			better = true
		elif absf(score - best_score) <= PICK_TIE:
			# ── СЧЁТ РАВНЫЙ: РЕШАЕТ, КТО НАРИСОВАН ПОВЕРХ ──────────────────
			# ЖАЛОБА ВЛАДЕЛЬЦА: «клик по крепости срабатывает с пятого-десятого
			# раза, буквально пролетает сквозь спрайт; если рядом пробегают
			# крестьяне, клик перехватывают они».
			#
			# ЗАМЕР (зонд qa_keep) объясняет всё. Курсор на стене замка, на 78%
			# высоты рисунка: точка земли под таким курсором лежит в 6.28 м ЗА
			# зданием, а из счёта здания вычитался полугабарит его КОРОБКИ —
			# всего 4 м. Оставалось 2.28, тогда как рабочему, случайно стоящему
			# в этой точке, доставался ноль. Замок проигрывал рабочему, которого
			# сам же и загораживает.
			#
			# Ранг («боец важнее здания») этого не спасал, а усугублял: он и есть
			# то правило, по которому рабочий выигрывал. Оно верно ровно в одном
			# случае — когда боец СТОИТ ПЕРЕД стеной, и тогда курсор накрывает
			# его выше, чем здание (у бойца h ≈ рост, у здания h ≈ 0). Поэтому
			# высота идёт ПЕРЕД рангом, а ранг решает при равной высоте — то
			# есть ровно тогда, когда оба нарисованы в одном месте
			if height > best_height + PICK_TIE:
				better = true
			elif height >= best_height - PICK_TIE:
				# Высота одинаковая: решает сначала ранг, затем размер — по
				# мелкой цели попасть труднее, она и важнее
				better = rank < best_rank or (rank == best_rank and radius < best_radius)
		if better:
			best_score = score
			best_radius = radius
			best_rank = rank
			best_height = height
			best = node
	out["target"] = best
	# Насколько курсор «промахнулся» мимо кандидата сверх его круга клика
	# (0 — попал в круг). Читает приказ монаху: клик по земле в полутора
	# метрах от своего бойца — марш в точку, а не приказ лечить его
	out["score"] = best_score if best != null else INF
	if (out["position"] as Vector3) == Vector3.ZERO:
		if ground.x != INF:
			out["position"] = Vector3(ground.x, 0.0, ground.y)
		elif have_pos:
			out["position"] = first_pos
	return out

func _resolve_node(collider: Node):
	var n := collider
	while n:
		if n is Unit or n is Building or n is ResourceNode:
			return n
		# Руина — не Building (намеренно: ни групп, ни здоровья, ни выделения),
		# но по ней отдаётся приказ «отстроить заново», поэтому кликом она
		# обязана распознаваться. Ловим по группе — типа у неё нет
		if n.is_in_group("ruins"):
			return n
		if n.is_in_group("sheep"):
			return n
		n = n.get_parent()
	return null

## КЛИК ПО ИНТЕРФЕЙСУ — НЕ КЛИК ПО МИРУ.
## Панель здания закрывается строго по Escape или по клику ВНЕ её границ
## (заказ владельца), поэтому любой клик, попавший в видимую панель, до разбора
## мира не доходит вовсе. Проверка геометрическая: одного лишь MOUSE_FILTER_STOP
## на кнопках мало — в панели полно прозрачных мест (подписи и иконки стоят в
## IGNORE, просветы между кнопками не накрыты ничем, у кузницы сетка узлов и
## холст стрелок — голые Control), и попадание МИМО кнопки проваливалось в мир,
## где читалось как «клик по пустой земле» и снимало выделение.
## См. HUD.point_over_ui — там же список панелей, которые держат фокус
func _over_ui(screen_pos: Vector2) -> bool:
	if not net_pick.is_empty():
		return false
	var hud = GameManager.main.hud if GameManager.main != null else null
	if hud == null or not is_instance_valid(hud):
		return false
	# Панели Dev Sandbox — тоже интерфейс (ТЗ 02.11.2026)
	var sb = GameManager.main.get("dev_sandbox")
	if sb != null and is_instance_valid(sb) and sb.point_over_ui(screen_pos):
		return true
	return hud.point_over_ui(screen_pos)

## Публичное снятие выделения (Escape в HUD). Внутренний _clear_selection
## только гасит кольца — панель об этом узнаёт из on_selection_changed
## ── БАЗОВЫЙ ЩЕЛЧОК НА ЛЮБОЙ КЛИК (ТЗ 03.11.2026, пятое письмо) ─────────────
## Выбор, сброс, приказ, клик по зданию (чинить, строить, зайти, выйти):
## ветка, у которой свой звук интерфейса, его и даёт; остальным — щелчок.
## Отложенно: часть веток звучит через call_deferred (_deselect_click_sfx),
## а отложенные вызовы идут по порядку постановки
var click_feedbacks: int = 0
func _click_feedback(ui0: int) -> void:
	if AudioManager.ui_calls != ui0:
		return
	click_feedbacks += 1
	AudioManager.play_ui("click_base")

func clear_selection() -> void:
	_clear_selection()
	GameManager.on_selection_changed(selected_units)

# ═════════════════════════════════════════════════════════════════════════════
# РАСФОРМИРОВАНИЕ ВЫДЕЛЕННЫХ ОТРЯДОВ (клавиша Delete)
# ═════════════════════════════════════════════════════════════════════════════
# Заказ владельца: выделил ослабленные отряды, нажал Delete — их нет.
#
# ЧТО ИМЕННО ДЕЛАЕМ. Боец получает СМЕРТЬ, а не queue_free: смерть — это
# единственный путь, на котором он снимает с себя строку в ядре армии, место в
# сетке, счётчик атакующих у своей цели и место в отряде, а на поле оставляет
# ТЕЛО (Unit._die → _leave_corpse). Прямое удаление узла обошло бы всё это:
# тела не осталось бы вовсе, а _exit_tree разбирал бы то же самое молча и позже.
# Урон берётся заведомо смертельный и идёт через take_damage — там же живёт
# порог пробития, из-за которого «просто обнулить current_health» ненадёжно.
#
# УБИЙЦЫ НЕТ (attacker = null). Расформирование — не бой: ни фрага, ни опыта
# отряду противника, ни ответного навала. credit_kill(null) это выдерживает.
#
# ТОЛЬКО СВОИ И ТОЛЬКО БОЙЦЫ. Здания в selected_units попадают (панель замка
# работает через то же выделение), и снос собственного замка по случайному
# нажатию Delete — не та цена, которую игрок готов платить за удобство.
# Чужие сюда попасть не могут по построению: разведанный вражеский отряд живёт
# в отдельном поле (см. _set_recon) и в selected_units не заходит.
#
# СПИСОК КОПИРУЕТСЯ ДО ПЕРВОЙ СМЕРТИ. Гибель бойца дёргает remove_from_squad,
# _disband_squad и on_selection_changed — то есть правит ровно тот массив, по
# которому шёл бы обход.
## Возвращает, сколько бойцов расформировано (нужно стенду)
## Стендам: сколько построек снесено клавишей Delete
var buildings_razed: int = 0

## [Backspace] ЭКСТРЕННАЯ ОСТАНОВКА (ТЗ 14.11.2026, п. 9): своим БОЕВЫМ
## (рабочие не трогаются — у них дело, а не приказ) снимается [A], замок цели,
## цель и ход; очередь лазарета отряда гаснет как от любого приказа игрока.
## Стойка не меняется. Возвращает число остановленных (нужно стенду)
## ═════════════════════════════════════════════════════════════════════════════
## ПОДХОД СТРОЕМ ПО ПКМ ИГРОКА (ТЗ 15.11.2026, ручка player_form_approach)
## ═════════════════════════════════════════════════════════════════════════════
## ПКМ по врагу раздавал command_attack каждому бойцу с любой дистанции: боец
## шёл к СВОЕЙ модели (squad_pick_member), своим путём и темпом, коробка
## (SquadBox) включалась только в ENGAGE_R — на подходе отряд был толпой (тот
## же корень, что «куча» красных, EnemyAI._form_approach). Теперь пеший
## рукопашный отряд, чья цель дальше PLAYER_FA_DIST, идёт КОРОБКОЙ
## (_issue_box_move — строевая разметка отряда, а не текущая каша) к точке
## PLAYER_FA_STANDOFF перед целью лицом к ней; атака с замком игрока
## (command_attack(t, true, true, true) — тот же приказ, что и был) выдаётся,
## когда отряд дошёл / подошёл ближе PLAYER_FA_ENGAGE / его ударили / кто-то
## уже сцепился / прошло PLAYER_FA_MAX_MS. Цель ушла — коробка переставляется
## (не чаще PLAYER_FA_RETARGET_MS). Новый приказ игрока (метка squad_orders
## сменилась), стоп, паника — отложенная атака снимается. Не для конницы
## (разгон), стрелков (бьют с места), двойного ПКМ (бег/спецприём), постройки
## и крупной цели (кольца мест), и не если кто-то уже рубится на длине оружия
const PLAYER_FA_DIST := 22.0
const PLAYER_FA_STANDOFF := 9.0
const PLAYER_FA_ENGAGE := 15.0
const PLAYER_FA_MAX_MS := 30000
const PLAYER_FA_RETARGET_MS := 1500
const PLAYER_FA_RETARGET_M := 5.0
const PLAYER_FA_TICK_MS := 200
const PLAYER_FA_OWN_MARK_M := 8.0
const PLAYER_FA_TYPES := {"spearman": true, "warrior": true, "swordsman": true}
var _fa_pending: Dictionary = {}     # sid → {t, foe, pt, tp, ms, re}
var _fa_next_ms: int = 0
var form_approach_orders: int = 0    # стендам
var form_approach_engages: int = 0
var form_approach_bld: int = 0       # стендам: подходов строем к постройке
## Постройка: подход строем, если до неё дальше PLAYER_FA_DIST + радиус × это
const PLAYER_FA_BLD_DIST_K := 2.0

func _fa_decide(sid: int, tgt, cache: Dictionary) -> Variant:
	if cache.has(sid):
		return cache[sid]
	var res: Variant = null
	cache[sid] = null
	if tgt == null or not is_instance_valid(tgt):
		return null
	# ── ДАЛЁКАЯ ПОСТРОЙКА ТОЖЕ — ПОДХОДОМ СТРОЕМ (ТЗ 24.11.2026, п. 3, ручка
	# player_form_approach_bld). ПКМ по пню через брод: все отряды шли в
	# ATTACKING к зданию, и каждый боец сам вёл обход (зонд nav_loop «8 раз за
	# 10 с пересчитал обход», 3.7 тыс. петель пути в минуту, просадка FPS до
	# брода). Коробкой отряд идёт ОДНОЙ дорогой (squad_leg) до точки перед
	# стеной, атака с замком — по приходу, как у бойца-цели
	var bld: bool = tgt is Building
	if bld:
		if not _OptSys.player_form_approach_bld or (tgt as Building).target_gone():
			return null
	elif not (tgt is Unit):
		return null
	else:
		var tu := tgt as Unit
		if tu.is_dead() or tu.fine_ring_radius() > 0.0:
			return null
	if not PLAYER_FA_TYPES.has(GameManager.squad_type(sid)):
		return null
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return null
	var live := 0
	for m in (sq as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		live += 1
		if u.state == Unit.State.ATTACKING and u.attack_target != null and not u._target_out_of_reach():
			return null
	if live < 3:
		return null
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if not c.is_finite():
		return null
	var tp: Vector3 = (tgt as Node3D).global_position
	var d := Vector2(tp.x - c.x, tp.z - c.y)
	var pad: float = _fa_pad(tgt)
	if d.length() <= PLAYER_FA_DIST + pad * (PLAYER_FA_BLD_DIST_K if bld else 1.0):
		return null
	var dir := Vector3(d.x, 0.0, d.y).normalized()
	res = tp - dir * (PLAYER_FA_STANDOFF + pad)
	if bld:
		res = GameManager.squad_inside(res, 6.0)
	res.y = GameManager.get_terrain_height(res.x, res.z)
	cache[sid] = res
	return res

func _fa_start(sid: int, men: Array, tgt, pt: Vector3) -> void:
	if men.is_empty() or tgt == null or not is_instance_valid(tgt):
		return
	var tp: Vector3 = (tgt as Node3D).global_position
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	var course := Vector3(tp.x - c.x, 0.0, tp.z - c.y) if c.is_finite() else tp - pt
	course.y = 0.0
	_issue_box_move(men, pt, course, _box_template(sid, men.size()), false, {})
	var now: int = Unit.game_ms()
	_fa_pending[sid] = {"t": tgt, "foe": (tgt as Unit).squad_id if tgt is Unit else 0, "pt": pt, "tp": tp,
		"ms": now, "re": now}
	form_approach_orders += 1
	if tgt is Building:
		form_approach_bld += 1

## Поправка подхода на размер цели: у постройки — радиус кольца (стена, а не
## центр коробки), у бойца — ноль
func _fa_pad(tgt) -> float:
	if tgt is Building:
		return (tgt as Building).ring_radius()
	return 0.0

## Цель подхода исчезла: боец пал, постройка снесена (правило 5 — сырая ссылка)
func _fa_gone(t) -> bool:
	if not is_instance_valid(t):
		return true
	if t is Building:
		return (t as Building).target_gone()
	return (t as Unit).is_dead()

func _fa_tick() -> void:
	var now: int = Unit.game_ms()
	if now < _fa_next_ms:
		return
	_fa_next_ms = now + PLAYER_FA_TICK_MS
	for sid_v in _fa_pending.keys():
		var sid: int = int(sid_v)
		var p: Dictionary = _fa_pending[sid]
		var raw: Variant = GameManager.squads.get(sid)
		if raw == null or GameManager.squad_panicked(sid):
			_fa_pending.erase(sid)
			continue
		# Цель пала на подходе — следующий из того же чужого отряда
		var t = p["t"]
		if _fa_gone(t):
			var foe: int = int(p["foe"])
			var c0: Vector2 = GameManager.squad_centre_xz(sid)
			t = null
			if foe > 0 and GameManager.squads.has(foe) and c0.is_finite():
				t = GameManager.squad_pick_member(foe, Vector3(c0.x, 0.0, c0.y), null)
			if t == null or not is_instance_valid(t):
				_fa_pending.erase(sid)
				continue
			p["t"] = t
			GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK, (t as Node3D).global_position, t)
		# Игрок отдал отряду другой приказ — подход снят. Метку ХОДА к своей
		# же точке подхода ставит сама коробка (_remember_formation, в том
		# числе отложенная очередью order_batch) — она не отмена, метка
		# возвращается к атаке
		var o: Variant = GameManager.squad_orders.get(sid)
		if o == null:
			_fa_pending.erase(sid)
			continue
		var ok: int = int((o as Dictionary).get("kind", -1))
		if ok == GameManager.ORDER_ATTACK:
			if (o as Dictionary).get("target") != t:
				_fa_pending.erase(sid)
				continue
		else:
			var op: Vector3 = (o as Dictionary).get("pos", Vector3.INF)
			var mp: Vector3 = p["pt"]
			if not op.is_finite() or Vector2(op.x - mp.x, op.z - mp.z).length() > PLAYER_FA_OWN_MARK_M:
				_fa_pending.erase(sid)
				continue
			GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK, (t as Node3D).global_position, t)
		var men: Array = []
		var idle := 0
		var engaged := false
		for m in (raw as Dictionary)["members"]:
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			men.append(u)
			if u.state == Unit.State.IDLE:
				idle += 1
			elif u.attack_target != null:
				engaged = true
		if men.is_empty():
			_fa_pending.erase(sid)
			continue
		var tp: Vector3 = (t as Node3D).global_position
		var c: Vector2 = GameManager.squad_centre_xz(sid)
		var near: bool = c.is_finite() and Vector2(tp.x - c.x, tp.z - c.y).length() <= PLAYER_FA_ENGAGE + _fa_pad(t)
		var arrived: bool = now - int(p["ms"]) > 1000 and idle * 2 >= men.size()
		# Срок подхода — для ПОДВИЖНОЙ цели (уходит — догоняем сами). Постройка
		# стоит: срок на далёкий марш (пень через брод, 150-200 м — минута хода)
		# обрывал подход на 30-й секунде, и отряд доходил поодиночке, каждый
		# своим обходом — ровно то, от чего подход строем заведён
		var late: bool = not (t is Building and _OptSys.fa_bld_no_deadline) and now - int(p["ms"]) > PLAYER_FA_MAX_MS
		if near or arrived or engaged or GameManager.squad_hit_recently(sid) or late:
			_fa_pending.erase(sid)
			form_approach_engages += 1
			for u2 in men:
				(u2 as Unit).command_attack(t, true, true, true)
			continue
		# Цель ушла — переставить коробку перед ней
		if now - int(p["re"]) >= PLAYER_FA_RETARGET_MS \
				and Vector2(tp.x - (p["tp"] as Vector3).x, tp.z - (p["tp"] as Vector3).z).length() > PLAYER_FA_RETARGET_M \
				and c.is_finite():
			var d := Vector2(tp.x - c.x, tp.z - c.y)
			var dir := Vector3(d.x, 0.0, d.y).normalized()
			var pt: Vector3 = tp - dir * PLAYER_FA_STANDOFF
			pt.y = GameManager.get_terrain_height(pt.x, pt.z)
			_issue_box_move(men, pt, dir, _box_template(sid, men.size()), false, {})
			p["pt"] = pt
			p["tp"] = tp
			p["re"] = now

func halt_selection() -> int:
	if net_sink.is_valid():
		set_attack_move_armed(false)
		net_sink.call({"op": "halt"})
		return selected_units.size()
	_purge_invalid()
	for u_h in selected_units:
		if is_instance_valid(u_h) and u_h is Unit:
			_fa_pending.erase((u_h as Unit).squad_id)
	set_attack_move_armed(false)
	var sids: Dictionary = {}
	var halted: int = 0
	for u in selected_units.duplicate():
		if not is_instance_valid(u) or not (u is Unit) or u is Worker:
			continue
		var un: Unit = u
		if un.faction != ctl_fac or un.is_dead():
			continue
		if un.squad_id > 0:
			sids[un.squad_id] = true
		halted += 1
	var sc: Node = _squad_cmd()
	for sid in sids:
		if sc != null and sc.has_method("cancel_squad"):
			sc.cancel_squad(int(sid))
		GameManager.squad_forget_combat(int(sid))
	for u in selected_units.duplicate():
		if is_instance_valid(u) and u is Unit and not (u is Worker) \
				and (u as Unit).faction == ctl_fac:
			(u as Unit).halt_order()
	return halted

func disband_selected() -> int:
	_purge_invalid()
	# Сетевой клиент: расформирование исполняет хост (у себя клиент убил бы только
	# свою картинку — на хосте отряд жил бы дальше); здания с клиента не сносятся
	if net_sink.is_valid() and _OptSys.net_guard:
		net_sink.call({"op": "disband"})
		return 0
	# Выделенные ОВЦЫ утилизируются тем же нажатием (ТЗ 19.09.2026, блок 2):
	# исчезают сразу, тела нет — это не боец, а живность
	var sheep_gone: int = _dispose_selected_sheep()
	if selected_units.is_empty():
		return sheep_gone
	var doomed: Array = []
	var razed: Array = []
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		# ── СНОС ВЫДЕЛЕННОГО ЗДАНИЯ (ТЗ 24.09.2026, второе письмо) ─────────
		# Прежде здания в выделении пропускались: «снос замка по случайному
		# нажатию». Заказ просит снос по Delete явно — и он идёт ТОЛЬКО когда
		# в выделении нет бойцов: рамка вокруг армии с зацепленной постройкой
		# казнит армию, а здание не трогает. Снос — штатная смерть (_die):
		# руина, реестры, условие победы — всё тем же путём, что от врага
		if u is Building:
			var b := u as Building
			# Клик по овце выделяет и её ферму (ТЗ 31.10.2026): Delete в таком
			# выделении утилизирует овец, а ферму не сносит
			if sheep_gone > 0:
				continue
			if b.faction == ctl_fac and not b.is_dead():
				razed.append(b)
			continue
		var un := u as Unit
		if un == null or un.is_dead():
			continue
		if un.faction != ctl_fac:
			continue
		doomed.append(un)
	if doomed.is_empty() and not razed.is_empty():
		_clear_selection()
		for b2 in razed:
			if is_instance_valid(b2):
				(b2 as Building).call("_die")
		buildings_razed += razed.size()
		GameManager.on_selection_changed(selected_units)
		return razed.size() + sheep_gone
	if doomed.is_empty():
		if sheep_gone > 0 and not selected_units.is_empty():
			_clear_selection()
			GameManager.on_selection_changed(selected_units)
		return sheep_gone
	# Выделение снимается ПЕРЕД казнью: кольца выделения гасятся штатным путём,
	# а панель получает пустой набор один раз, а не по разу на каждого павшего
	_clear_selection()
	for u in doomed:
		var un := u as Unit
		if not is_instance_valid(un) or un.is_dead():
			continue
		un.take_damage(un.max_health * 1000.0 + 1e6, null)
	GameManager.on_selection_changed(selected_units)
	return doomed.size() + sheep_gone

func _handle_single_click(screen_pos: Vector2, additive: bool) -> void:
	if _over_ui(screen_pos):
		return
	_purge_invalid()
	if not additive:
		# Сброс выделения кликом мимо — короткий «клац» (ТЗ 21.10.2026).
		# Проверка — после разбора клика (отложенно): попал в объект — звучит
		# его собственный звук выбора, а не сброс
		if not selected_units.is_empty():
			call_deferred("_deselect_click_sfx")
		_clear_selection()
	var fig_mode: int = 1 if (_OptSys.lmb_pick_strict and _OptSys.lmb_pick_figure) else 0
	var pick := _pick_at(screen_pos, Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS, fig_mode)
	# Под курсором чужой, а фигура своего тоже накрыта — выбираем своего:
	# ЛКМ прежде всего выделяет, карточка врага — когда своих под курсором нет
	if fig_mode > 0 and pick["target"] is Unit and (pick["target"] as Unit).faction != ctl_fac:
		var own_pick := _pick_at(screen_pos, Constants.LAYER_UNITS, 2)
		if own_pick["target"] is Unit:
			pick["target"] = own_pick["target"]
	# ── ЛКМ МИМО ФИГУРЫ — ЭТО ЗЕМЛЯ (ТЗ 25.11.2026, вечер, п. 2; ручка
	# lmb_pick_strict) ── _pick_at отдаёт БЛИЖАЙШЕГО бойца из круга сбора
	# кандидатов (5.3-7.5 м: запас под тролля), даже если курсор мимо его
	# круга клика: счёт промаха лежал в pick["score"], и ЛКМ его не читал —
	# клик по траве в 2-5 м от всадника выбирал отряд. Промах больше
	# LMB_MISS_MAX — под курсором никого
	# Круг клика к тому же раздут поправкой ракурса во ВСЕ стороны (до 2.5 м
	# при пологой камере), хотя фигура от неё вытянута только вглубь кадра:
	# сбоку от бойца он накрывал 1-2 м пустой травы. ЛКМ сверяет курсор с
	# рамкой фигуры: вбок — полуширина, вглубь — рост × наклон (_lmb_on_figure)
	if _OptSys.lmb_pick_strict and pick["target"] is Unit \
			and not _lmb_on_figure(pick["target"] as Unit, screen_pos, pick["position"]):
		pick["target"] = null
		lmb_miss_drops += 1
	# Знамя над отрядом сильнее бойца под ним (ТЗ 31.10.2026): клик по
	# полотнищу выбирает его отряд — как клик по его бойцу
	var by_banner: Unit = banner_unit_at(screen_pos)
	if by_banner != null:
		pick["target"] = by_banner
	# ── ЛКМ ПО ОВЦЕ — ПОДСВЕТКА (ТЗ 19.09.2026, блок 2) ──────────────────────
	# Тело овцы лежит на слое ресурсов (Sheep._build_pick_body), в маску бойцов
	# и зданий оно не входит; спрашиваем ОТДЕЛЬНО и только когда под курсором
	# не нашлось ни бойца, ни здания — прежний разбор клика не трогается.
	# Исключение — ЗАГОН: его форма попадания накрывает всю площадку, и клик по
	# овце внутри ограды отдавал бы загон; овца выигрывает у загона.
	# Овцы игрока: одиночный клик — одна, двойной — всё стадо загона; приказов
	# выделенным овцам нет вовсе (в selected_units они не входят)
	var sheep_hit = null
	if pick["target"] == null or (pick["target"] is Building
			and (pick["target"] as Building).has_method("accept_sheep")):
		var sp = _pick_at(screen_pos, Constants.LAYER_RESOURCES)["target"]
		if _sheep_selectable(sp):
			sheep_hit = sp
			pick["target"] = null
	# ── РАБОЧИЙ В СВОЕЙ ФЕРМЕ — ТОЛЬКО ПО ФИГУРЕ (ТЗ 18.11.2026, шестое письмо) ──
	# Зона клика бойца — круг у ног с запасом на ракурс: фермер у ограды
	# перехватывал клики по самой ферме. Мимо фигуры — клик фермы
	var pen_w: Building = _pen_instead_of_worker(pick["target"], screen_pos)
	if pen_w != null:
		pick["target"] = pen_w
		sheep_hit = null
		pen_splits += 1
	if pick["target"] != null:
		var target = pick["target"]
		# ── ЛКМ ПО ЧУЖОМУ ОТРЯДУ = РАЗВЕДКА, А НЕ ВЫДЕЛЕНИЕ ─────────────────
		# Раньше эта ветка просто не срабатывала: условие требовало своей
		# фракции, и клик по врагу молча снимал выделение. Теперь он открывает
		# карточку — но чужой отряд по-прежнему НЕ попадает в selected_units
		# (см. recon_units), поэтому приказать ему ничего нельзя
		if free_control and not additive and (target is Unit or target is Building) 				and int(target.faction) != ctl_fac and int(target.faction) != Constants.FACTION_NEUTRAL:
			_free_switch(int(target.faction))
		if target is Unit and (target as Unit).faction != ctl_fac:
			if _visible_to_player(target as Unit) and not additive:
				# ПОРЯДОК ВАЖЕН: сначала уведомляем о (пустом) своём выделении,
				# и только потом открываем разведку. Наоборот — карточка гасла
				# бы в тот же кадр, потому что show_selection сам сбрасывает
				# разведку (свои и чужие в панели не смешиваются)
				GameManager.on_selection_changed(selected_units)
				_set_recon(target as Unit)
				return
		elif (target is Unit or target is Building) and target.faction == ctl_fac:
			# Двойной клик по юниту → выделить всех однотипных юнитов на экране
			var now := Time.get_ticks_msec() / 1000.0
			# ТЗ 24.10.2026 (второе письмо, блок 4): двойной клик по БАШНЕ —
			# все свои башни в кадре камеры. ТЗ 27.10.2026 (UI/UX, п. 3): то же
			# у КАЗАРМ и СТРЕЛКОВОЙ — все постройки того же типа в кадре
			# (ручка bld_double_click); Ctrl+N хранит их как любое выделение
			var bid: String = String((target as Building).building_id) if target is Building else ""
			var is_multi_bld: bool = bid == "tower" \
				or (_OptSys.bld_double_click and (bid == "barracks" or bid == "archery"
					or bid == "stable" or bid == "siege_workshop"))
			var is_double: bool = (target is Unit or is_multi_bld) \
				and target.get_instance_id() == _last_lmb_click_id \
				and (now - _last_lmb_click_time) < DOUBLE_CLICK_TIME
			_last_lmb_click_time = now
			_last_lmb_click_id   = target.get_instance_id()
			if is_double and is_multi_bld:
				_select_buildings_on_screen(bid)
			elif is_double:
				_select_same_type_on_screen(target)
			else:
				_select(target)
				_click_ack(target)
	elif sheep_hit == null and _OptSys.pen_click_ack and _OptSys.pen_hover 			and _own_pen_for(null, pick["position"]) != null 			and not _own_pen_for(null, pick["position"]).is_in_group("construction_sites"):
		# ЛКМ по земле между овцами или по туше внутри ограды — тоже ферма
		# (ТЗ 14.11.2026, п. 8, ручка pen_click_ack): тело овцы ловит не всякий
		# клик, а мёртвая овца не выделяется вовсе
		_select(_own_pen_for(null, pick["position"]))
		_click_ack(_own_pen_for(null, pick["position"]))
	elif sheep_hit != null:
		_click_sheep(sheep_hit, additive)
		# Клик по своей овце открывает и её овцеферму (ТЗ 31.10.2026): овца
		# подсвечена (Delete по-прежнему её), панель — фермы
		if _OptSys.pen_hover:
			var pen_s := _own_pen_for(sheep_hit, pick["position"])
			if pen_s != null and not pen_s.is_in_group("construction_sites"):
				_select(pen_s)
				_click_ack(pen_s)
	# ── ЛКМ ПО РЕСУРСУ — КАРТОЧКА РЕСУРСА (ТЗ 23.11.2026, п. 2) ──────────────
	# Под курсором ни бойца, ни здания, ни овцы, выделение пусто: дерево /
	# кусок руды (тело на слое ресурсов) или промах в просвет кучи (тот же
	# эллипс, что у приказа добычи, _ore_in_cluster_zone). Открывается ПОСЛЕ
	# on_selection_changed — show_selection карточку закрывает
	var res_hit: ResourceNode = null
	if pick["target"] == null and sheep_hit == null and selected_units.is_empty():
		res_hit = resource_at_click(screen_pos, pick["position"])
	# Досюда доходит только клик, который разведкой НЕ стал (на чужой ветке
	# стоит return): значит открытую карточку пора закрыть
	clear_recon()
	GameManager.on_selection_changed(selected_units)
	if res_hit != null:
		var hd = GameManager.main.hud if GameManager.main != null else null
		if hd != null and is_instance_valid(hd) and hd.has_method("show_resource_info"):
			hd.show_resource_info(res_hit)
			res_info_clicks += 1

## Сколько раз ЛКМ открыл карточку ресурса — стендам
var res_info_clicks: int = 0

## Ресурс под ЛКМ: тело ресурса на слое ресурсов, иначе — куча по эллипсу
func resource_at_click(screen_pos: Vector2, ground) -> ResourceNode:
	var raw = _pick_at(screen_pos, Constants.LAYER_RESOURCES)["target"]
	if raw != null and is_instance_valid(raw) and raw is ResourceNode \
			and (raw as ResourceNode).is_gatherable():
		return raw as ResourceNode
	if ground is Vector3 and (ground as Vector3).is_finite():
		return _ore_in_cluster_zone(ground as Vector3)
	return null

# Двойной клик: выделить ВСЕ ОТРЯДЫ этого типа, видимые сейчас на экране
func _select_same_type_on_screen(sample: Unit) -> void:
	var vp_rect := get_viewport().get_visible_rect()
	for u in get_tree().get_nodes_in_group(Constants.unit_group(ctl_fac)):
		if not is_instance_valid(u):
			continue
		if u.get_script() != sample.get_script():
			continue
		var world_pos: Vector3 = (u as Node3D).global_position
		if camera.is_position_behind(world_pos):
			continue
		if vp_rect.has_point(camera.unproject_position(world_pos)):
			_select(u)   # развернётся на весь отряд

## Двойной клик по башне: все СВОИ живые башни, чей центр в кадре. Выделение
## укреплений уже умеет приказ гарнизону по ПКМ (_try_garrison_fire_order) —
## теперь залп всех башен в кадре отдаётся одним кликом
func _select_towers_on_screen() -> void:
	_select_buildings_on_screen("tower")

## Все СВОИ достроенные постройки вида bid, чей центр в кадре камеры (башни —
## ТЗ 24.10.2026; казармы и стрелковая — ТЗ 27.10.2026, UI/UX, п. 3). Отбор
## по building_id, а не по классу: казарма мечников (Barracks extends Castle)
## и стрелковая (Archery extends Building) — разные типы, и двойной клик по
## одной не должен собирать другую
func _select_buildings_on_screen(bid: String) -> void:
	var vp_rect := get_viewport().get_visible_rect()
	for b in GameManager.nodes_in_group_cached(Constants.building_group(ctl_fac)):
		if not is_instance_valid(b) or not (b is Building):
			continue
		var bb := b as Building
		if String(bb.building_id) != bid or bb.is_dead():
			continue
		if bb.is_in_group("construction_sites"):
			continue
		var wp: Vector3 = bb.global_position
		if camera.is_position_behind(wp):
			continue
		if vp_rect.has_point(camera.unproject_position(wp)):
			_select(bb)

# РАМКОЙ ВЫДЕЛЯЮТСЯ ОТРЯДЫ ЦЕЛИКОМ. Достаточно задеть рамкой одного бойца —
# в выделение попадёт весь его отряд, даже если остальные вне рамки. Иначе
# игрок отрывал бы от отряда «хвост» и управлял бы половинками строя
func _handle_box_select(a: Vector2, b: Vector2, additive: bool) -> void:
	# ПРАВИЛО ДЕРЖИТСЯ НА ОБОИХ КОНЦАХ РАМКИ. Начало на панели — это промах
	# мимо кнопки; конец на панели — это отпускание внутри «безопасной зоны», и
	# по требованию владельца оно тоже поглощается, а не сбрасывает выделение.
	#
	# Проверка продублирована здесь НАМЕРЕННО, хотя жест уже отсекается по
	# _press_over_ui в _unhandled_input: та защита знает, где было НАЖАТИЕ, а эта
	# работает от самих координат и потому верна при любом способе вызова
	# (в том числе из стендов). Дублирование дешёвое — два сравнения на клик
	# ── РАМКА ОТ ПОЛЯ ДО ПАНЕЛИ — РАМКА (ТЗ 27.11.2026, ручка box_select_figure) ──
	# Отпускание над панелью раньше гасило жест целиком: отряд у нижнего края
	# экрана рамкой не обводился вовсе (панель отряда — прямо под ним). Теперь
	# начало на панели — по-прежнему не жест мира, а конец на панели выбирает
	# то, что в рамке; пустая рамка с концом на панели выделение НЕ снимает
	var fig: bool = _OptSys.box_select_figure
	var end_ui: bool = _over_ui(b)
	if _over_ui(a) or (end_ui and not fig):
		return
	_purge_invalid()
	var rect := Rect2(Vector2(min(a.x, b.x), min(a.y, b.y)), Vector2(abs(a.x - b.x), abs(a.y - b.y)))
	if free_control and not additive:
		_free_switch(_box_faction(rect))
	# ── В РАМКЕ — ФИГУРА, А НЕ ТОЧКА У СТУПНЕЙ ──────────────────────────────
	# Боец считался пойманным, только если в рамку попали его СТУПНИ: рамка по
	# туловищам/головам заднего ряда и небольшая рамка «по бойцу» не ловили
	# никого. Теперь рамка сверяется с прямоугольником фигуры (ступни → грудь)
	var up_px := Vector2.ZERO
	var half_w: float = 0.0
	var px_m: float = 0.0
	if fig:
		var c0: Vector3 = camera.project_position(get_viewport().get_visible_rect().size * 0.5, 30.0)
		var s0: Vector2 = camera.unproject_position(c0)
		up_px = camera.unproject_position(c0 + Vector3.UP) - s0
		px_m = (camera.unproject_position(c0 + camera.global_transform.basis.x) - s0).length()
		half_w = px_m * BOX_FIG_HALF_W
	# ── ФИГУРА — СВОЕГО РАЗМЕРА И ТАМ, ГДЕ НАРИСОВАНА (ТЗ 01.12.2026, вечер,
	# ручка box_select_body) ── Рамка фигуры была одна на всех: полуширина
	# пехотинца 0.25 м, рост 1.2 (конница 1.6). Всадник (~2 × 2 м) и катапульта
	# (2.1 × 2.1 м) ловились лишь узкой полосой по середине рисунка: рамка,
	# прошедшая по их боку или голове коня, отряд не брала. Теперь у крупного
	# бойца (pick_body_h > 0) рост и ширина — свои; и сверяется ещё и
	# НАРИСОВАННАЯ точка (draw_position) — на ходу рисунок отстаёт от логики
	var body: bool = fig and _OptSys.box_select_body
	# Нарисованную точку (переход в ядро на бойца) спрашиваем только у тех, чья
	# логическая фигура рядом с рамкой: отставание рисунка — доли метра
	var near: Rect2 = rect.grow(px_m * 2.5 + up_px.length() * 2.5) if body else rect
	var caught: Array = []
	var touched: Dictionary = {}      # id уже развёрнутых отрядов
	for unit in get_tree().get_nodes_in_group(Constants.unit_group(ctl_fac)):
		if not is_instance_valid(unit):
			continue
		var up3: Vector3 = unit.global_position
		if camera.is_position_behind(up3):
			continue
		var sid: int = (unit as Unit).squad_id
		if sid > 0 and touched.has(sid):
			continue     # отряд уже целиком в выделении
		var screen_pos := camera.unproject_position(up3)
		if fig:
			var un := unit as Unit
			var fh: float = BOX_FIG_H_CAV if un.is_cavalry() else BOX_FIG_H
			var hw: float = half_w
			if body:
				var bh: float = un.pick_body_h()
				if bh > 0.0:
					fh = maxf(fh, bh * BOX_BIG_H_MULT)
					hw = maxf(hw, px_m * (un.pick_radius() + BOX_BIG_W_PAD))
			var hit: bool = rect.intersects(_box_fig_rect(screen_pos, up_px * fh, hw), true)
			if not hit and body and near.has_point(screen_pos):
				var dp: Vector3 = un.draw_position()
				if dp.distance_squared_to(up3) > 1e-4 and not camera.is_position_behind(dp):
					hit = rect.intersects(_box_fig_rect(camera.unproject_position(dp), up_px * fh, hw), true)
			if not hit:
				continue
		elif not rect.has_point(screen_pos):
			continue
		if sid > 0:
			touched[sid] = true
		caught.append(unit)
	if fig and caught.is_empty():
		# Небрежный клик: мышь уехала дальше DRAG_THRESHOLD, рамка крошечная и
		# пустая — разбираем как клик в точке НАЖАТИЯ (туда игрок и целился)
		if maxf(rect.size.x, rect.size.y) <= BOX_CLICK_MAX and not end_ui:
			box_as_click += 1
			_handle_single_click(a, additive)
			return
		if end_ui:
			return
	if not additive:
		_clear_selection()
	for unit in caught:
		_select(unit)
	GameManager.on_selection_changed(selected_units)

## Экранный прямоугольник фигуры: от ступней (feet) на up по росту, ± hw
func _box_fig_rect(feet: Vector2, up: Vector2, hw: float) -> Rect2:
	var top: Vector2 = feet + up
	return Rect2(Vector2(minf(feet.x, top.x) - hw, minf(feet.y, top.y)),
		Vector2(absf(top.x - feet.x) + hw * 2.0, absf(top.y - feet.y)))

func _purge_invalid() -> void:
	selected_units = selected_units.filter(func(u): return is_instance_valid(u))
	_sel_rebuild()

## Версия выделения: растёт при любой правке selected_units (память
## selected_squad_ids, ручка click_sel_memo)
var _sel_ver: int = 0
var _ssi_ver: int = -1
var _ssi_frame: int = -1
var _ssi_ids: Array = []
var _ssi_n: int = -1
var _ssi_a = null
var _ssi_b = null

## Пересобрать словарь членства по массиву. Зовётся везде, где массив меняют
## не добавлением одного узла
func _sel_rebuild() -> void:
	_sel_ver += 1
	_sel_set.clear()
	for u in selected_units:
		_sel_set[u] = true

# ─────────────────────────────────────────────────────────────────────────────
# ВЫДЕЛЕНИЕ ИДЁТ ОТРЯДАМИ, А НЕ БОЙЦАМИ
# Клик по одному солдату разворачивается на ВЕСЬ его отряд; выделить половину
# отряда невозможно в принципе. Поэтому и все приказы ниже по файлу
# (формация, марш, атака) всегда получает отряд целиком.
# Здания отрядами не являются — они выделяются поштучно, как и раньше.
# ─────────────────────────────────────────────────────────────────────────────

## Выделить ОТРЯД, в котором состоит node (для здания — само здание)
func _select(node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not (node is Unit):
		_select_one(node)
		return
	# Боец уже в выделении — его отряд уже развёрнут (ТЗ 28.11.2026: «выделить
	# всё» на 1300 бойцах разворачивало каждый отряд по 30 раз — 100 мс кадра)
	if _sel_set.has(node):
		return
	for m in GameManager.squad_of(node):
		_select_one(m)

## Один узел в выделение, без разворачивания на отряд
func _select_one(node) -> void:
	if _sel_set.has(node):
		return
	# ── УКРЫТЫЙ В ЗДАНИИ НЕ ВЫДЕЛЯЕТСЯ (ТЗ 19.09.2026-2, п. 1) ──────────────
	# Клик по отряду разворачивается на ВЕСЬ состав (squad_of), и в него
	# попадали бойцы, уже сидящие в бараке: кольцо им ставилось по
	# замёрзшей нарисованной точке — у ворот, на пустой траве («кольца висят
	# там, где стояли юниты»). Того, кого нет на карте, выделять нечем
	if node is Unit and (node as Unit).garrisoned:
		return
	# Отступивший после паники неуправляем (ТЗ 29.10.2026, п. 3)
	if node is Unit and GameManager.squad_no_control((node as Unit).squad_id):
		return
	selected_units.append(node)
	_sel_set[node] = true
	_sel_ver += 1
	# Кольцо — пачкой при сдаче выделения (sel_decal_batch, ТЗ 30.11.2026)
	if _OptSys.sel_decal_batch and node is Unit:
		var un := node as Unit
		if not un._selected:
			un._selected = true
			_dec_add.append(un)
		return
	if node.has_method("set_selected"):
		node.set_selected(true)

## ── КОЛЬЦА ВЫДЕЛЕНИЯ ПАЧКОЙ (ТЗ 30.11.2026, ручка sel_decal_batch) ───────────
## Поштучная постановка кольца — переход в ядро на бойца (~10 мкс): 1200 бойцов
## = 13-16 мс на клик, на Tab вдвое (снять + поставить). Признак выделения
## ставится сразу, кольца — одним переходом: в GameManager.on_selection_changed
## (до панели) и страховкой в _process. Снятый до сдачи боец пропускается
var _dec_add: Array = []
func flush_sel_decals() -> void:
	if _dec_add.is_empty():
		return
	var list: Array = []
	for u in _dec_add:
		if is_instance_valid(u) and (u as Unit)._selected and not (u as Unit).is_dead():
			list.append(u)
	_dec_add.clear()
	if not list.is_empty() and GameManager.main != null:
		GameManager.sel_decals.register_many(list, GameManager.main.world_root())

## ── ВЫЧЕРКНУТЬ БОЙЦА ИЗ ВЫДЕЛЕНИЯ ───────────────────────────────────────────
## Зовёт GameManager.forget_on_map, когда боец уходит с карты ЖИВЫМ (гарнизон).
## Кольцо снимает вызывающий: здесь только учёт, чтобы панель и приказы игрока
## не адресовались тому, кого на карте нет.
##
## СИГНАЛ ИДЁТ МОЛЧА (silent). Звук выделения означает КЛИК ИГРОКА, а вход в
## замок — событие игры (то же правило, что у закладки и достройки замка,
## см. GameManager.on_selection_changed)
func forget_unit(node: Node) -> void:
	if not _sel_set.has(node):
		return
	selected_units.erase(node)
	_sel_set.erase(node)
	_sel_ver += 1
	# ПАЧКОЙ, А НЕ НА КАЖДОГО (ТЗ 12.10.2026, мерцание подсказок): отряд входит
	# в замок по одному бойцу за кадр, и панель пересобиралась каждый кадр —
	# кнопка под курсором умирала вместе с подсказкой. Одна пересборка на
	# FORGET_FLUSH_SEC
	if _forget_pending:
		return
	_forget_pending = true
	get_tree().create_timer(FORGET_FLUSH_SEC, true).timeout.connect(_flush_forget)

const FORGET_FLUSH_SEC := 0.25
var _forget_pending: bool = false

func _flush_forget() -> void:
	_forget_pending = false
	GameManager.on_selection_changed(selected_units, true)

## ФИЛЬТР ПО ТИПУ: оставить в выделении только отряды указанного типа.
## Дёргается кнопкой на панели мульти-выбора (левый нижний угол)
func keep_only_type(unit_id: String) -> void:
	_purge_invalid()
	var keep: Array = []
	for u in selected_units:
		if not (u is Unit):
			# ПОСТРОЙКА В СМЕШАННОМ ВЫДЕЛЕНИИ (её добавляет Shift+клик по зданию)
			# фильтром по типу войск выбрасывается — и обязана погасить кольцо.
			# Раньше здесь стоял голый continue: здание пропадало из
			# selected_units, а подсветка под ним продолжала гореть
			if u.has_method("set_selected"):
				u.set_selected(false)
			continue
		var sid: int = (u as Unit).squad_id
		var t: String = GameManager.squad_type(sid) if sid > 0 else (u as Unit).stat_id
		if t == unit_id:
			keep.append(u)
		elif u.has_method("set_selected"):
			u.set_selected(false)
	selected_units = keep
	_sel_rebuild()
	GameManager.on_selection_changed(selected_units)

## Идентификаторы выделенных отрядов (для панелей интерфейса)
## Маркер приказа над выделенными отрядами (ТЗ 03.11.2026, третье письмо):
## меч — атака/Attack-Move, щит — [S]. Экспериментальный режим, тумблер в
## настройках; выключен — ни одного обращения к пулу
const _GSsm := preload("res://scripts/game_settings.gd")
## kind: 2 — атака на цель (один меч/копьё), 3 — защита (щит), 4 — [A] (накрест)
func _order_marker(kind: int) -> void:
	if not _GSsm.float_markers():
		return
	var fm = GameManager.float_markers()
	if fm == null:
		return
	fm.squads_order(selected_squad_ids(), kind)

func selected_squad_ids() -> Array:
	# Раз на кадр и версию выделения (click_sel_memo): клик [A] армией спрашивал
	# список 3-4 раза, каждый — обход всех выделенных бойцов (0.85 мс на 1470)
	var memo: bool = _OptSys.click_sel_memo
	var fr: int = Engine.get_process_frames()
	var n_sel: int = selected_units.size()
	# Стенды правят selected_units напрямую, мимо версии: сверяем ещё размер и края
	if memo and _ssi_ver == _sel_ver and _ssi_frame == fr and _ssi_n == n_sel 			and (n_sel == 0 or (is_same(_ssi_a, selected_units[0]) and is_same(_ssi_b, selected_units[n_sel - 1]))):
		return _ssi_ids.duplicate()
	var ids: Array = []
	var seen: Dictionary = {}
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0 and not seen.has(sid):
			seen[sid] = true
			ids.append(sid)
	if memo:
		_ssi_ver = _sel_ver
		_ssi_frame = fr
		_ssi_n = n_sel
		_ssi_a = selected_units[0] if n_sel > 0 else null
		_ssi_b = selected_units[n_sel - 1] if n_sel > 0 else null
		_ssi_ids = ids.duplicate()
	return ids

## ── ПОПОЛНЕНИЕ ВЫДЕЛЕННОГО ОТРЯДА ВХОДИТ В ВЫДЕЛЕНИЕ (ТЗ 05.11.2026, п. 3) ──
## Воскрешённый монахом (и новобранец из барака) приписывался к отряду, но в
## selected_units не попадал: приказы раздаются по этому списку, и поднятый
## стоял, пока игрок не кликнет отряд заново, — «неуправляемый». Зовёт
## GameManager.add_to_squad; выделение молчит (без звука клика)
var adopted_into_selection: int = 0
func adopt_into_selection(u: Node) -> void:
	if selected_units.is_empty() or u == null or not is_instance_valid(u) or not (u is Unit):
		return
	var sid: int = (u as Unit).squad_id
	if sid <= 0 or _sel_set.has(u):
		return
	var found := false
	for s in selected_units:
		if is_instance_valid(s) and s is Unit and (s as Unit).squad_id == sid:
			found = true
			break
	if not found:
		return
	_select_one(u)
	adopted_into_selection += 1
	GameManager.on_selection_changed(selected_units, true)

# ═════════════════════════════════════════════════════════════════════════════
# РАЗВЕДКА: ЧУЖОЙ ОТРЯД ПОД ЛУПОЙ
# ═════════════════════════════════════════════════════════════════════════════
# Разведанный отряд ЖИВЁТ В ОТДЕЛЬНОМ СПИСКЕ, а не в selected_units, и это не
# вопрос чистоты. _handle_right_click перебирает именно selected_units и раздаёт
# приказы всем, кто там лежит: вражеский боец в этом списке получил бы от игрока
# приказ идти и атаковать. Отдельный список делает это невозможным по
# построению, а не по внимательности.
#
# Кольца на разведанном отряде тоже не зажигаются: set_selected — это признак
# «мой и мною управляется». Чужой строй подсвечивается красным по НАВЕДЕНИЮ
# (см. enemy_squad_under_cursor), и это ровно тот же ответ, что даёт прицел
var recon_units: Array = []

## Виден ли этот боец игроку ПРЯМО СЕЙЧАС. Разведать можно только то, что
## видно: без этой проверки игрок тыкал бы в чёрное поле и получал полную
## карточку отряда, которого «не видит» — то есть находил бы армию противника
## наощупь, мимо всей механики тумана.
## Туман выключен (стенды, fog.enabled = false) — видно всё, как и раньше
func _visible_to_player(u: Unit) -> bool:
	if u == null or not is_instance_valid(u) or u.is_dead():
		return false
	var fog = GameManager.fog
	if fog == null or not is_instance_valid(fog) or not fog.enabled:
		return true
	return fog.is_lit(u.global_position.x, u.global_position.z)

## ── КЛИК ПО ЗНАМЕНИ — ВЫБОР ОТРЯДА (ТЗ 31.10.2026) ─────────────────────────
## В месиве по мелкому спрайту бойца легко промахнуться, а знамя висит над
## головами крупно. Ответ — живой боец отряда, чьё полотнище под курсором
## (верхние BANNER_CLOTH_FRAC квада, древко ниже не в счёт), или null. Квад
## повёрнут к камере вокруг вертикали и растянут шейдером на V_STRETCH —
## экранный прямоугольник считается теми же правилами. Один обход отрядов на
## клик, покадрового пути нет
const BANNER_CLOTH_FRAC := 0.6
const _BBUtilS := preload("res://scripts/BillboardUtil.gd")

func banner_unit_at(screen_pos: Vector2) -> Unit:
	if not _OptSys.banner_click or camera == null:
		return null
	var right: Vector3 = camera.global_transform.basis.x
	right.y = 0.0
	if right.length_squared() < 1e-6:
		return null
	right = right.normalized()
	var best: Unit = null
	var best_d := INF
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var b = sq.get("banner")
		if b == null or not is_instance_valid(b) or not (b as Node3D).is_visible_in_tree():
			continue
		var qm := (b as MeshInstance3D).mesh as QuadMesh
		if qm == null:
			continue
		var c: Vector3 = (b as Node3D).global_position
		if camera.is_position_behind(c):
			continue
		var half_h: float = qm.size.y * 0.5 * _BBUtilS.V_STRETCH
		var top: Vector2 = camera.unproject_position(c + Vector3.UP * half_h)
		var bot: Vector2 = camera.unproject_position(c - Vector3.UP * half_h)
		var l: Vector2 = camera.unproject_position(c - right * qm.size.x * 0.5)
		var r: Vector2 = camera.unproject_position(c + right * qm.size.x * 0.5)
		var y0: float = minf(top.y, bot.y)
		var y1: float = y0 + absf(bot.y - top.y) * BANNER_CLOTH_FRAC
		var bx0: float = minf(l.x, r.x)
		var bx1: float = maxf(l.x, r.x)
		if _OptSys.banner_click_cloth:
			# Только полотнище (SquadBanner.cloth_rect), а не верх квада во всю ширину
			var cr: Variant = (b as Node).get("cloth_rect")
			if cr is Rect2:
				var qh: float = absf(bot.y - top.y)
				var qw: float = bx1 - bx0
				y1 = y0 + qh * (cr as Rect2).end.y
				y0 = y0 + qh * (cr as Rect2).position.y
				bx1 = bx0 + qw * (cr as Rect2).end.x
				bx0 = bx0 + qw * (cr as Rect2).position.x
		if screen_pos.x < bx0 or screen_pos.x > bx1 \
				or screen_pos.y < y0 or screen_pos.y > y1:
			continue
		var d: float = screen_pos.distance_squared_to(Vector2((bx0 + bx1) * 0.5, (y0 + y1) * 0.5))
		if d >= best_d:
			continue
		# Состав — напрямую из словаря (squad_members() распускает пустой отряд)
		var pick_u: Unit = null
		for raw in sq.get("members", []):
			if raw == null or not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u != null and not u.is_dead() and not u.garrisoned:
				pick_u = u
				break
		if pick_u == null:
			continue
		if pick_u.faction != ctl_fac and not _visible_to_player(pick_u):
			continue
		best = pick_u
		best_d = d
	return best

## Чужой боец под курсором. `use_zone` — разрешить попадание «рядом со строем»
## (тот же SQUAD_CLICK_REACH, что у приказа атаки): игрок целится в отряд, а не
## в пиксель модели
func enemy_unit_under_cursor(screen_pos: Vector2, use_zone: bool = true) -> Unit:
	if camera == null or _over_ui(screen_pos):
		return null
	var pick := _pick_at(screen_pos, Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS
		| Constants.LAYER_GROUND)
	var u := pick["target"] as Unit
	if u != null and _foe_fac(u.faction) and _visible_to_player(u):
		return u
	# Луч нашёл грунт или своего — но рядом может стоять чужой строй
	if not use_zone:
		return null
	if u != null and _foe_fac(u.faction):
		return null      # чужой есть, но он в тумане — «рядом» искать нечего
	var pos: Vector3 = pick["position"]
	if pos == Vector3.ZERO and pick["target"] == null:
		return null
	var best: Unit = null
	var best_d := SQUAD_CLICK_REACH * SQUAD_CLICK_REACH
	for n in GameManager.unit_grid.query_radius(pos, SQUAD_CLICK_REACH):
		var e := n as Unit
		if e == null or not _foe_fac(e.faction):
			continue
		if not _visible_to_player(e):
			continue
		var dx: float = e.global_position.x - pos.x
		var dz: float = e.global_position.z - pos.z
		var d2: float = dx * dx + dz * dz
		if d2 < best_d:
			best_d = d2
			best   = e
	return best

## Весь чужой ОТРЯД под курсором — это он получает красные кольца и это он
## открывается в карточке разведки. Отряд, а не боец: игра оперирует отрядами,
## и подсветить одного человека из двадцати было бы враньём о том, что будет
## атаковано
## ── ЧУЖОЕ ЗДАНИЕ ПОД КУРСОРОМ ──────────────────────────────────────────────
## Отдельной функцией, а не веткой в enemy_unit_under_cursor: у той типизованный
## возврат Unit, и постройка в него не помещается по определению. Разбор луча
## общий — то есть подсветка и приказ по-прежнему смотрят на ОДИН И ТОТ ЖЕ
## разобранный клик, а не на два похожих
##
## ЗАЧЕМ ЭТО ВООБЩЕ. Здание и раньше было законной целью приказа: маска клика
## включает LAYER_BUILDINGS, ПКМ по чужой постройке доходит до command_attack,
## лучник по ней стреляет. Не было ровно ОБРАТНОЙ СВЯЗИ: наведясь на вражеский
## барак, игрок не видел ни красного кольца, ни какого-либо иного признака, что
## клик вообще что-то сделает, — потому что весь путь подсветки был написан под
## `pick["target"] as Unit` и на постройке молча отдавал null. С точки зрения
## игрока это и есть «здание нельзя выбрать целью»: единственный способ узнать,
## сработало ли, — кликнуть и смотреть, полетят ли стрелы
func enemy_building_under_cursor(screen_pos: Vector2) -> Building:
	if camera == null or _over_ui(screen_pos):
		return null
	var pick := _pick_at(screen_pos, Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS
		| Constants.LAYER_GROUND)
	var b := pick["target"] as Building
	if b == null or not _foe_fac(b.faction) or b.is_dead():
		return null
	# Неразведанная постройка снимает с себя слой столкновений (см.
	# Building.set_fog_hidden), поэтому в pick она не попадает вовсе. Проверка
	# по видимости всё равно стоит: слой снимается отложенно, и один кадр
	# между появлением здания и первым пересчётом тумана существует
	if not b.visible:
		return null
	return b

func enemy_squad_under_cursor(screen_pos: Vector2, use_zone: bool = true) -> Array:
	# ЗДАНИЕ РАЗБИРАЕТСЯ ПЕРВЫМ: на постройке enemy_unit_under_cursor отдаёт
	# null и уходит искать «кого-нибудь рядом» по сетке бойцов — то есть клик
	# по бараку подсветил бы случайного гоблина в трёх метрах от него
	var bld := enemy_building_under_cursor(screen_pos)
	if bld != null:
		return [bld]
	var u := enemy_unit_under_cursor(screen_pos, use_zone)
	if u == null:
		return []
	if u.squad_id <= 0:
		return [u]
	var out: Array = []
	for m in GameManager.squad_members(u.squad_id):
		var mu := m as Unit
		# В отряде подсвечиваем только тех, кого игрок реально видит: половина
		# строя может стоять в тумане, и рисовать кольца по ней — выдавать
		# позицию, которую туман как раз и скрывает
		if mu != null and _visible_to_player(mu):
			out.append(mu)
	return out if not out.is_empty() else [u]

## Открыть карточку разведки по этому бойцу. Возвращает false, если разведывать
## нечего (никого не видно) — тогда клик остаётся обычным «снять выделение»
func _set_recon(u: Unit) -> bool:
	var members: Array = []
	if u.squad_id > 0:
		for m in GameManager.squad_members(u.squad_id):
			var mu := m as Unit
			if mu != null and not mu.is_dead():
				members.append(mu)
	if members.is_empty():
		members = [u]
	recon_units = members
	GameManager.on_recon_changed(recon_units)
	return true

## Закрыть карточку разведки. Отдельного уведомления HUD НЕ шлёт намеренно:
## любой путь, который снимает разведку, тут же выделяет что-то своё (или
## пустоту), а show_selection гасит карточку сам. Лишний вызов заставил бы
## панель пересобираться дважды за клик
func clear_recon() -> void:
	recon_units.clear()

## Звук сброса выделения: тот же «клац», что у закрытия панели здания
## (menu_close; окно повтора 80 мс не даёт им прозвучать дважды)
func _deselect_click_sfx() -> void:
	if selected_units.is_empty():
		AudioManager.play_ui("menu_close")

func _clear_selection() -> void:
	# Овцы снимаются вместе с бойцами (ТЗ 19.09.2026, блок 2)
	_clear_sheep_selection()
	if _OptSys.sel_decal_batch:
		var drop: Array = []
		for u in selected_units:
			if not is_instance_valid(u):
				continue
			if u is Unit:
				if (u as Unit)._selected:
					(u as Unit)._selected = false
					drop.append(u)
			elif u.has_method("set_selected"):
				u.set_selected(false)
		GameManager.sel_decals.unregister_many(drop)
		selected_units.clear()
		_sel_set.clear()
		_sel_ver += 1
		return
	for u in selected_units:
		if is_instance_valid(u) and u.has_method("set_selected"):
			u.set_selected(false)
	selected_units.clear()
	_sel_set.clear()
	_sel_ver += 1

## ВЫДЕЛИТЬ СПИСОК ПРОГРАММНО (стенды, голос): как рамка — бойцы разворачиваются
## на отряды, звук выделения не звучит (событие игры, а не клик)
func select_units(list: Array) -> void:
	_clear_selection()
	for n in list:
		if n != null and is_instance_valid(n):
			_select(n)
	GameManager.on_selection_changed(selected_units, true)

## ЭТО ВТОРОЙ ПКМ ПОДРЯД В ТУ ЖЕ ТОЧКУ?
## Возвращает true и СБРАСЫВАЕТ счётчик (тройной клик — это не два бега подряд,
## а бег и новый первый клик). Иначе запоминает клик как первый половину пары
func _consume_rmb_double(screen_pos: Vector2) -> bool:
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var is_double: bool = (now - _last_rmb_time) <= RMB_DOUBLE_TIME \
		and _last_rmb_pos.distance_to(screen_pos) <= RMB_DOUBLE_SLOP
	if is_double:
		_last_rmb_time = -10.0
		_last_rmb_pos  = Vector2(-9999.0, -9999.0)
		return true
	_last_rmb_time = now
	_last_rmb_pos  = screen_pos
	return false

# ═════════════════════════════════════════════════════════════════════════════
# УМНЫЙ КЛИК ПО ЛЕСУ (SMART TARGETING)
#
# Дерево — цель ТОЛЬКО для рабочего. Коллайдер дерева это цилиндр радиусом 1.35
# и высотой 4.8 м, а камера смотрит под 45°, поэтому столб кроны накрывает
# несколько метров земли ПЕРЕД стволом. Для отряда солдат это означало, что
# приказ «иди/атакуй вон туда» в редколесье регулярно упирался в дерево и
# полностью пропадал: команды «рубить» у мечника нет, и клик просто съедался.
#
# Решение — на уровне МАСКИ ЛУЧА, а не фильтра результата: если в выделении нет
# ни одного рабочего, LAYER_RESOURCES в маску вообще не попадает. Тогда луч
# проходит сквозь лес до грунта, точка земли считается за деревьями, и вокруг
# неё как обычно ищутся вражеские бойцы (см. _pick_at) — то есть клик по врагу,
# стоящему В ЛЕСУ, работает сам собой, без отдельной ветки.
# ═════════════════════════════════════════════════════════════════════════════

## Есть ли в выделении хоть один рабочий. Публичная — её же читает
## Main._update_hover_cursor, чтобы курсор сбора показывался ровно тогда, когда
## клик по дереву действительно что-то сделает
## Насколько клик вправе промахнуться мимо бойца, чтобы монах прочёл его как
## «лечить этого»: промах больше — марш в точку (ТЗ 19.09.2026, блок 2)
const MONK_HEAL_PICK := 0.0

## Есть ли в выделении хоть один, кто вообще умеет бить (attack_damage > 0;
## монах — нет, рабочий — да): выделению без удара приказ атаки бессмыслен —
## оно идёт к точке маршем
func selection_can_attack() -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).attack_damage > 0.0 				and not (u as Unit).is_dead():
			return true
	return false
func selection_has_worker() -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Worker:
			return true
	return false

## ── ЖИЛА, ДО КОТОРОЙ НЕТ ДОРОГИ (ТЗ 17.12.2026, ручка worker_unreachable_refuse) ──
## Счётчики стендам: отказавшихся рабочих и кликов с «Huh?»; признак «уже
## сказали» живёт один разбор ПКМ (сбрасывает gather_refuse_begin)
var gather_refusals: int = 0
var gather_refuse_clicks: int = 0
var _gather_refused_said: bool = false

## Ни один выделенный рабочий до жилы не дойдёт — курсор над ней запрещающий
## (Main._update_hover_cursor, раз в CURSOR_POLL)
func gather_unreachable_for_selection(node: Node3D) -> bool:
	if not _OptSys.worker_unreachable_refuse or node == null or not is_instance_valid(node):
		return false
	var any := false
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Worker):
			continue
		any = true
		if not Worker.node_unreachable((u as Node3D).global_position, node):
			return false
	return any

## НАСКОЛЬКО ДАЛЕКО ОТ ТОЧКИ КЛИКА ИЩЕТСЯ ЧУЖОЙ СТРОЙ.
## Отряд — это блок из 20 моделей с интервалом 0.5 м, то есть плотное пятно
## примерно 3×2 м. Игрок целится «в отряд», а не в пиксель конкретного бойца, и
## промах на полтора шага мимо силуэта обязан читаться как приказ атаки, а не
## как «идите в эту точку» (после чего отряд встаёт вплотную к врагу и ждёт).
## 2.5 м = расстояние до соседней модели в блоке с запасом; больше брать нельзя,
## иначе станет невозможно приказать «встать РЯДОМ с врагом»
const SQUAD_CLICK_REACH := 2.5

## Ближайший ЧУЖОЙ боец в пределах SQUAD_CLICK_REACH от точки на земле.
## null — рядом никого, клик остаётся приказом движения.
## Через сетку, а не через группы: у юнитов нет физических тел (см. Unit.gd),
## и это тот же источник кандидатов, которым пользуется _pick_at
func _enemy_in_squad_zone(ground: Vector3) -> Node3D:
	if not _selection_can_attack():
		return null
	var best: Node3D = null
	var best_d := SQUAD_CLICK_REACH * SQUAD_CLICK_REACH
	for n in GameManager.unit_grid.query_radius(ground, SQUAD_CLICK_REACH):
		var u := n as Unit
		if u == null or u.is_dead() or not _foe_fac(u.faction):
			continue
		var dx: float = u.global_position.x - ground.x
		var dz: float = u.global_position.z - ground.z
		var d2: float = dx * dx + dz * dz
		if d2 < best_d:
			best_d = d2
			best   = u
	return best

# ═════════════════════════════════════════════════════════════════════════════
# ЛИНИЯ ФРОНТА: НЕСКОЛЬКО ОТРЯДОВ БЬЮТ ПО ШИРИНЕ, А НЕ В ОДНУ ТОЧКУ
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: выделяешь десять отрядов, кликаешь по врагу — и все десять
# лезут в одно место, спрессовываясь в комок размером в два отряда.
#
# ПОЧЕМУ ТАК БЫЛО. Приказ атаки намеренно сделан ОДНОЙ целью на всё выделение
# (см. разбор в _handle_right_click): раньше каждый боец получал СВОЮ ближайшую
# цель из полного списка врагов, и отряд разбегался. Лечение было правильным по
# духу и слишком буквальным по исполнению — «одна цель» превратилась в «одна
# точка на карте», к которой сходятся все.
#
# ЧТО ДЕЛАЕМ. Ровно то же самое, но с шагом посередине: цель по-прежнему одна
# НА ОТРЯД (внутри отряда её разбирает squad_pick_member, как и раньше), но
# разным отрядам достаются разные участки чужой линии. Левый наш отряд идёт на
# левый фланг противника, правый — на правый, средние — в центр.
#
# КАК СЧИТАЕТСЯ ЛИНИЯ. Тем же способом, которым его считает ИИ, когда
# разворачивает свой строй параллельно нашему (EnemyAI._enemy_front_normal):
# главная ось облака противника через два элемента ковариации по XZ и atan2.
# Ни матриц, ни итераций. Дальше и враги, и наши отряды проецируются на эту ось
# и раскладываются по порядку — фланги напротив флангов.
#
# ЦЕНА. Один скан сетки и одна сортировка НА КЛИК. Это не покадровый путь.
#
# КОГДА НЕ ДЕЛАЕМ ВОВСЕ: один отряд в выделении (делить нечего), меньше трёх
# врагов рядом (это не линия, а одиночки — угол по ним был бы шумом), цель не
# боец (по зданию распределять нечего). Во всех этих случаях возвращается
# пустой словарь, и приказ идёт прежним путём, слово в слово.

## В каком радиусе от указанной цели искать чужую линию. Заметно меньше, чем у
## ИИ (45 м): тот ищет фронт на подходе за полкарты, а здесь игрок ткнул в
## конкретный строй, и затягивать в замер соседний бой в тридцати метрах — это
## растащить приказ вместо того, чтобы его собрать
const FRONT_SCAN_R := 24.0
## Потолок числа точек в замере — главную ось задают первые же десятки
const FRONT_SCAN_MAX := 160

## Номера ВЫДЕЛЕННЫХ отрядов, каждый по одному разу
func _selected_squad_ids() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.squad_id <= 0:
			continue
		if seen.has(uu.squad_id):
			continue
		seen[uu.squad_id] = true
		out.append(uu.squad_id)
	return out

## Раздать выделенным отрядам участки чужой линии. Ответ: sid -> боец
## противника, с которого этому отряду начинать. Пустой словарь — распределять
## нечего, приказ идёт как обычно
var cav_fist_clicks: int = 0
## Кликов по цели без раскладки по фронту (click_target_all) — стендам
var click_target_all_n: int = 0

## Выделены только всадники (по роду отряда; рабочих и пехоты нет)
func _all_cavalry_selected() -> bool:
	var n: int = 0
	for u in selected_units:
		if u == null or not is_instance_valid(u) or not (u is Unit):
			return false
		var uu := u as Unit
		if uu.is_dead():
			continue
		if not uu.is_cavalry():
			return false
		n += 1
	return n > 0

func frontline_targets(focus: Node3D) -> Dictionary:
	var out: Dictionary = {}
	var fu := focus as Unit
	if fu == null or not is_instance_valid(fu) or fu.is_dead():
		return out
	var mine: Array = _selected_squad_ids()
	if mine.size() < 2:
		return out
	# ── ЧУЖАЯ ЛИНИЯ ─────────────────────────────────────────────────────────
	var at: Vector3 = fu.global_position
	var foes: Array = []
	var sx := 0.0
	var sz := 0.0
	for n in GameManager.unit_grid.query_radius(at, FRONT_SCAN_R):
		var e := n as Unit
		if e == null or not is_instance_valid(e) or e.is_dead():
			continue
		if not _foe_fac(e.faction):
			continue
		if not _visible_to_player(e):
			continue
		foes.append(e)
		sx += e.global_position.x
		sz += e.global_position.z
		if foes.size() >= FRONT_SCAN_MAX:
			break
	# Меньше трёх — это не линия, а случайные одиночки (та же оговорка и та же
	# граница, что у EnemyAI._enemy_front_normal)
	if foes.size() < 3:
		return out
	var cnt: float = float(foes.size())
	var mx: float = sx / cnt
	var mz: float = sz / cnt
	var cxx := 0.0
	var czz := 0.0
	var cxz := 0.0
	for e in foes:
		var p: Vector3 = (e as Unit).global_position
		var ax: float = p.x - mx
		var az: float = p.z - mz
		cxx += ax * ax
		czz += az * az
		cxz += ax * az
	# Облако круглое — направления у него нет, делить не по чему
	if absf(cxx - czz) < 0.01 and absf(cxz) < 0.01:
		return out
	var ang: float = 0.5 * atan2(2.0 * cxz, cxx - czz)
	# ГЛАВНАЯ ось (вдоль линии), а не нормаль: раскладываем по ШИРИНЕ фронта
	var axis := Vector2(cos(ang), sin(ang))
	# ── РАСКЛАДКА ───────────────────────────────────────────────────────────
	var foe_key: Array = []
	for e in foes:
		var p: Vector3 = (e as Unit).global_position
		foe_key.append([p.x * axis.x + p.z * axis.y, e])
	foe_key.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var my_key: Array = []
	for sid in mine:
		var c: Vector3 = GameManager.squad_centroid(int(sid))
		my_key.append([c.x * axis.x + c.z * axis.y, sid])
	my_key.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	# Каждому нашему отряду — СЕРЕДИНА своего участка чужой линии. Именно
	# середина, а не край: боец с краю участка стоит вплотную к соседнему
	# участку, и два наших отряда снова сошлись бы в одну точку
	var nf: int = foe_key.size()
	var nm: int = my_key.size()
	for k in range(nm):
		var idx: int = int((float(k) + 0.5) * float(nf) / float(nm))
		idx = clampi(idx, 0, nf - 1)
		out[int(my_key[k][1])] = foe_key[idx][1]
	return out

## Есть ли в выделении хоть кто-то, кому приказ атаки вообще осмыслен.
## Артель рабочих не должна превращать клик у вражеского строя в самоубийство:
## у рабочего attack_damage = 0, приказ атаки для него бессмыслен
func _selection_can_attack() -> bool:
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		if (u as Unit).attack_damage > 0.0:
			return true
	return false

# ═════════════════════════════════════════════════════════════════════════════
# ЖЁСТКИЙ КОНТРАКТ: ЧТО ПОДСВЕЧЕНО — ТО И БУДЕТ ПРИКАЗАНО
# ═════════════════════════════════════════════════════════════════════════════
# Маска луча вынесена в отдельную функцию, а разбор наведения ходит РОВНО ТЕМ ЖЕ
# путём, что и разбор клика. Это не «красиво», это единственный способ дать
# обещание, которое нельзя нарушить: подсветка не «показывает похожее», она
# показывает результат того же самого вычисления, которое через мгновение
# выполнит правая кнопка. Раньше наведение (Main._update_hover_cursor) и приказ
# (_handle_right_click) собирали свои маски по отдельности, и они уже разошлись:
# у наведения LAYER_RESOURCES стоял ВСЕГДА, а у приказа — только при выделенном
# рабочем. Курсор обещал сбор там, где клик его не отдавал
func order_pick_mask() -> int:
	# LAYER_RUINS есть ТОЛЬКО в маске правого клика: руину нельзя выделить,
	# но по ней можно отдать приказ «отстроить» (см. _try_rebuild_ruin)
	#
	# LAYER_RESOURCES — ТОЛЬКО ЕСЛИ В ВЫДЕЛЕНИИ ЕСТЬ РАБОЧИЙ (см. selection_has_worker)
	var mask: int = Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS \
		| Constants.LAYER_RUINS | Constants.LAYER_GROUND
	if selection_has_worker():
		mask |= Constants.LAYER_RESOURCES
	return mask

## КЛИК В ПРОСВЕТ МЕЖДУ САМОРОДКАМИ — ЭТО КЛИК ПО КУЧЕ.
## Куча руды это полтора десятка кусков с промежутками, и целится игрок в
## МЕСТОРОЖДЕНИЕ (именно его и обводит зелёный овал), а не в конкретный
## самородок. Попадание мимо куска, но внутрь овала, обязано читаться как приказ
## на добычу, иначе «клик по подсвеченной зоне» — обещание, которое сдерживается
## через раз. Это ровно тот же приём, которым промах мимо модели у вражеского
## строя читается как приказ атаки (см. _enemy_in_squad_zone).
##
## Проверка — ЭЛЛИПС, ровно тот, что рисует подсветка (Main.res_clusters.half
## плюс CLUSTER_RIM): обещание и его исполнение обязаны совпадать по геометрии,
## а не «примерно». Куч на карте пара десятков, цикл дешёвый и крутится только
## по наведению и по клику
func _ore_in_cluster_zone(ground: Vector3) -> ResourceNode:
	var m = GameManager.main
	if m == null or not is_instance_valid(m):
		return null
	var rim: float = m.CLUSTER_RIM
	var best_cid: int = 0
	var best_norm := 1.0
	for cid in m.res_clusters:
		var info: Dictionary = m.res_clusters[cid]
		var c: Vector3 = info["center"]
		var half: Vector2 = info["half"]
		var ax: float = half.x + rim
		var az: float = half.y + rim
		if ax <= 0.0 or az <= 0.0:
			continue
		var nx: float = (ground.x - c.x) / ax
		var nz: float = (ground.z - c.z) / az
		var norm: float = nx * nx + nz * nz
		# Внутри овала и ближе к его середине, чем предыдущий кандидат: кучи
		# могут перекрываться краями, и выигрывает та, в которую целились
		if norm <= 1.0 and norm < best_norm:
			best_norm = norm
			best_cid  = int(cid)
	if best_cid == 0:
		return null
	# Отдаём БЛИЖАЙШИЙ К ТОЧКЕ КЛИКА живой кусок этой кучи, а не первый попавшийся:
	# бригада должна начать с того края, куда показали
	var best: ResourceNode = null
	var best_d2 := INF
	for n in GameManager.nodes_in_group_cached("resource_nodes"):
		if not is_instance_valid(n):
			continue
		var rn := n as ResourceNode
		if rn == null or rn.cluster_id != best_cid or not rn.is_gatherable():
			continue
		var d2: float = Vector2(rn.global_position.x - ground.x,
			rn.global_position.z - ground.z).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best = rn
	return best

## ЖИЛА, НА КОТОРУЮ ПОКАЗЫВАЕТ ЭТОТ РАЗБОР КЛИКА. Единая точка: ею пользуется
## и подсветка наведения, и правый клик, поэтому «промах в просвет кучи»
## работает в обоих одинаково по построению, а не по совпадению
func gather_target_from_pick(pick: Dictionary) -> ResourceNode:
	var rn := pick["target"] as ResourceNode
	if rn != null:
		return rn if rn.is_gatherable() else null
	# Под курсором нашлось здание/боец/руина — это не приказ на добычу
	if pick["target"] != null:
		return null
	return _ore_in_cluster_zone(pick["position"])

## НА КАКУЮ ЖИЛУ СЕЙЧАС ПОКАЖЕТ ПРИКАЗ. null — ни на какую (курсор над
## интерфейсом, над своим бойцом, над зданием, над пустой землёй, или в
## выделении нет рабочего).
## Это ЕДИНСТВЕННЫЙ ответ на вопрос «по чему я сейчас кликну»: его рисует
## подсветка (Main._update_hover_highlight) и его же исполняет _handle_right_click
## ── «ПАЛЕЦ»: ПКМ ЗДЕСЬ ПОСАДИТ ИЛИ ПОСТАВИТ НА РАБОТУ (ТЗ 29.09.2026, п. 3) ──
## Лучники над своей башней, бараком или крепостью, которые их примут;
## рабочие над своим загоном — по ограде, по овце загона или по земле внутри.
## Ответ даёт тот же разбор, что и правый клик (_own_pen_for, _selection_fits)
func finger_under_cursor(screen_pos: Vector2) -> bool:
	if camera == null or _over_ui(screen_pos):
		return false
	_purge_invalid()
	if selected_units.is_empty():
		return false
	var pick := _pick_at(screen_pos, order_pick_mask())
	var t = pick["target"]
	if t != null and is_instance_valid(t) and t is Castle \
			and (t as Castle).faction == ctl_fac \
			and _selection_has_type("archer") and _selection_fits(t as Castle):
		return true
	if selection_has_worker() and _pen_for_click(t, pick["position"], screen_pos) != null:
		return true
	return false

## ── КАКОЙ КУРСОР ПОКАЗАТЬ (ТЗ 14.10.2026, п. 4) ───────────────────────────
## Ответ — вид из CursorArt (NONE/HAND/DOOR/FORBID/HAMMER); атаку (SWORD)
## решает Main по своему же разбору прицела (_update_enemy_hover), чтобы не
## бросать второй луч. Условия — те же, что исполнит _handle_right_click:
##   DOOR   — своё укрепление примет кого-то из выделенных (_selection_fits);
##   FORBID — выделены лучники, укрепление своё, но не примет (полно);
##   HAMMER — рабочими по своей стройке, руине или раненой постройке;
##   HAND   — рабочими по своему загону
const _CursorArt := preload("res://scripts/CursorArt.gd")

func hover_cursor_kind(screen_pos: Vector2) -> int:
	if camera == null or _over_ui(screen_pos):
		return _CursorArt.NONE
	_purge_invalid()
	if selected_units.is_empty():
		# Без выделения над построенной своей овцефермой (или её овцой) —
		# палец: клик откроет панель фермы (ТЗ 31.10.2026)
		if hover_pen(screen_pos) != null:
			return _CursorArt.FINGER
		# Над фигурой своего рабочего — тоже палец (ТЗ 18.11.2026)
		if _OptSys.pen_worker_split and _worker_under(screen_pos) != null:
			return _CursorArt.FINGER
		var t0 = _pick_at(screen_pos, order_pick_mask())["target"]
		# ТЗ 24.11.2026, п. 7 (ручка bld_finger_all): над ЛЮБЫМ зданием без
		# выделения — палец (клик откроет его панель), стрелы над башней нет
		if _OptSys.bld_finger_all:
			return _CursorArt.FINGER if hover_building(screen_pos) != null else _CursorArt.NONE
		# Своя башня с баллистой — стрела (ТЗ 05.11.2026, второе письмо, п. 8)
		if _ballista_tower(t0):
			return _CursorArt.ARROW
		return _CursorArt.NONE
	var pick := _pick_at(screen_pos, order_pick_mask())
	var t = pick["target"]
	# ── НАД СОЮЗНИКОМ — ПАЛЕЦ, НЕ МЕЧ (ТЗ 10.12.2026, п. 5) ─────────────────
	if _ally_target(t):
		return _CursorArt.FINGER
	# ── МОНАХ НАД РАНЕНЫМ СВОИМ ОТРЯДОМ — ЗНАК МЕДИЦИНЫ (ТЗ 22.10.2026) ────
	if t != null and is_instance_valid(t) and t is Unit and _selection_has_monk() \
			and _squad_hurt(t as Unit):
		return _CursorArt.MEDIC
	var has_worker: bool = selection_has_worker()
	# Рабочие над РАЗРУШЕННЫМ рудником (любой стороны) — киянка: ПКМ чинит
	# (ТЗ 03.11.2026, четвёртое письмо)
	if has_worker and t != null and is_instance_valid(t) and t is Mine and (t as Mine).needs_repair() 			and ((t as Mine).broken or (t as Mine).faction == ctl_fac):
		return _CursorArt.HAMMER
	# Рабочие над ничейным рудником — палец: ПКМ займёт его (ТЗ 09.12.2026, п. 3)
	if _OptSys.mine_worker_claim and _neutral_mine_for_workers(t):
		return _CursorArt.FINGER
	# Рабочие над своим золотым рудником — кирка: ПКМ поведёт их внутрь
	# (ТЗ 31.10.2026)
	if _OptSys.mine_confirm and has_worker and t != null and is_instance_valid(t) and t is Mine \
			and (t as Mine).faction == ctl_fac and not (t as Mine).is_dead():
		return _CursorArt.PICKAXE
	if t != null and is_instance_valid(t):
		if t is Castle and (t as Castle).faction == ctl_fac and not (t as Castle).is_dead():
			# ТЗ 20.10.2026, блок 6: открытая дверь — ЛУЧНИКАМ над укреплением,
			# которое их примет; пехоте и рабочим над своим замком — палец
			if _selection_has_type("archer"):
				return _CursorArt.DOOR if _selection_fits(t as Castle) else _CursorArt.FORBID
			# Башня с баллистой — стрела, кроме рабочих (у них ремонт и палец);
			# с ручкой bld_finger_all (ТЗ 24.11.2026) — палец, как у всех зданий
			if not has_worker and not _OptSys.bld_finger_all and _ballista_tower(t):
				return _CursorArt.ARROW
			# Пехота и рабочие над любым своим укреплением (замок, бараки,
			# башня) — палец; молоток раненой постройке ставит ветка ниже
			if not (has_worker and t is Building and (t as Building).has_method("needs_repair")
					and bool((t as Building).call("needs_repair"))):
				return _CursorArt.FINGER
		if has_worker:
			if (t as Node).is_in_group("ruins"):
				var any_side: bool = bool((t as Node).get_meta("ruin_any_faction", false))
				if any_side or int((t as Node).get_meta("ruin_faction", -1)) == ctl_fac:
					return _CursorArt.HAMMER
			if t is Building and (t as Building).faction == ctl_fac and not (t as Building).is_dead():
				var b := t as Building
				if b.is_in_group("construction_sites"):
					return _CursorArt.HAMMER
				if not (b is Mine) and b.has_method("needs_repair") and bool(b.call("needs_repair")):
					return _CursorArt.HAMMER
	if has_worker and _pen_for_click(t, pick["position"], screen_pos) != null:
		return _CursorArt.CLEAVER if _OptSys.cleaver_cursor else _CursorArt.KNIFE
	# Пехота и рабочие над своим зданием (не укреплением) — палец «сюда»
	if t != null and is_instance_valid(t) and t is Building \
			and (t as Building).faction == ctl_fac \
			and not (t as Building).is_dead() and not (t is Castle) \
			and not _selection_has_type("archer"):
		return _CursorArt.FINGER
	# ── НАД СКАЛОЙ — ЗНАК ЗАПРЕТА (ТЗ 15.12.2026, п. 2): ПКМ туда не исполнится
	# (_cliff_denied), а прежде отряды раскидывало вокруг скалы в разные стороны
	if (t == null or not is_instance_valid(t)) and _cliff_at(pick["position"]):
		return _CursorArt.FORBID
	return _CursorArt.NONE

## ── СКАЛА — НЕ ТОЧКА ПРИКАЗА (ТЗ 15.12.2026, п. 2) ─────────────────────────
## Непроходимая гора (маска скал ядра: плато своей карты, крутой склон) не
## принимает ни остановку, ни расстановку: бойцы, зажатые проходимостью по
## одному, расходились вокруг неё в разные стороны. Клик отклоняется со
## знаком запрета у курсора; растяг — если на скале конец, начало или середина
## линии. Сколько раз отклонено — стендам
var cliff_denies: int = 0

func _cliff_at(p) -> bool:
	if not (p is Vector3):
		return false
	var v: Vector3 = p
	if v == Vector3.ZERO or not v.is_finite():
		return false
	return GameManager.is_cliff(v.x, v.z)

func _line_on_cliff(a: Vector3, b: Vector3, screen_pos: Vector2) -> bool:
	for p in [b, a, (a + b) * 0.5]:
		if _cliff_denied(p, screen_pos):
			return true
	return false

func _cursor_is_forbid() -> bool:
	return GameManager.main != null and "_cursor_kind" in GameManager.main \
		and int(GameManager.main._cursor_kind) == _CursorArt.FORBID

func _cliff_denied(world: Vector3, screen_pos: Vector2) -> bool:
	if not _cliff_at(world):
		return false
	cliff_denies += 1
	# ОДИН ЗНАК (ТЗ 18.12.2026): курсор уже показывает запрет — вспышка у
	# точки клика рисовала второй знак рядом с ним
	if _fp != null and not _cursor_is_forbid():
		_fp.flash_forbid(screen_pos)
	AudioManager.play_ui("menu_close")
	return true

func _selection_has_monk() -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).has_method("command_heal") \
				and not (u as Unit).is_dead():
			return true
	return false

## Свой живой боец, в отряде которого кто-то ранен (HP < 100 %). Один обход
## состава — зовётся на смене наведения, не покадрово по армии
func _squad_hurt(u: Unit) -> bool:
	if u == null or u.is_dead() or u.faction != ctl_fac:
		return false
	if u.squad_id <= 0 or not GameManager.squads.has(u.squad_id):
		return u.current_health < u.max_health - 0.01
	for m in ((GameManager.squads[u.squad_id] as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var mu := m as Unit
		if mu != null and not mu.is_dead() and mu.current_health < mu.max_health - 0.01:
			return true
	return false

func _selection_has_type(uid: String) -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).squad_id > 0 \
				and GameManager.squad_type((u as Unit).squad_id) == uid:
			return true
	return false

## Свой загон, в который метит клик: сама ограда, овца ЭТОГО загона или
## земля внутри ограды (с полуметровым запасом). null — клик не про загон
var pen_clicks: int = 0     # стендам: сколько кликов прочитано как «на загон»
## Ферма для курсора и ПКМ: разбор _own_pen_for, а мимо — та же проба по слою
## построек, которой зажигается подсветка (hover_pen). Иначе у кромки рисунка
## ферма светилась, а нож не появлялся и рабочие вставали рядом
func _pen_for_click(target, pos: Vector3, screen_pos: Vector2) -> Building:
	var pen := _own_pen_for(target, pos)
	if pen != null or not _OptSys.pen_edge_pick:
		return pen
	if target != null and is_instance_valid(target) and target is Unit 			and (target as Unit).faction != ctl_fac:
		return null
	var bt = _pick_at(screen_pos, Constants.LAYER_BUILDINGS)["target"]
	if bt != null and is_instance_valid(bt) and bt is Building 			and (bt as Building).has_method("accept_sheep") and (bt as Building).faction == ctl_fac 			and not (bt as Building).is_dead() and not (bt as Node).is_in_group("construction_sites"):
		return bt as Building
	return null

func _own_pen_for(target, pos: Vector3) -> Building:
	if target != null and is_instance_valid(target):
		if target is Building and (target as Building).has_method("accept_sheep") \
				and (target as Building).faction == ctl_fac:
			return target as Building
		if target is Node and (target as Node).is_in_group("sheep"):
			var pen = (target as Node).get("pen")
			if pen != null and is_instance_valid(pen) and pen is Building \
					and (pen as Building).faction == ctl_fac:
				return pen as Building
			return null
		if target is Unit or (target is Building and not (target as Building).has_method("accept_sheep")):
			return null
	for p in get_tree().get_nodes_in_group("sheep_pens"):
		if p == null or not is_instance_valid(p) or not (p is Building):
			continue
		var b := p as Building
		if b.faction != ctl_fac or b.is_dead():
			continue
		var hx: float = b.build_size.x * 0.5 + 0.5
		var hz: float = b.build_size.z * 0.5 + 0.5
		if absf(pos.x - b.global_position.x) <= hx and absf(pos.z - b.global_position.z) <= hz:
			return b
	return null

## ── КЛИК: ФЕРМА ИЛИ РАБОЧИЙ (ТЗ 18.11.2026, шестое письмо) ────────────────
## Курсор на ФИГУРЕ бойца: ближе BODY_PICK_R м (в пикселях экрана) к отрезку
## «ноги — макушка» его рисунка
const BODY_PICK_H := 1.15
const BODY_PICK_R := 0.34
var pen_splits: int = 0        # стендам: кликов, отданных ферме мимо фигуры рабочего
var click_acks: int = 0        # стендам: подтверждений клика (ферма/рабочий)
func _cursor_on_body(u: Unit, screen_pos: Vector2) -> bool:
	if camera == null or u == null or not is_instance_valid(u):
		return false
	var foot: Vector3 = u.global_position
	var a: Vector2 = camera.unproject_position(foot)
	var b: Vector2 = camera.unproject_position(foot + Vector3(0.0, BODY_PICK_H, 0.0))
	var r: float = a.distance_to(camera.unproject_position(foot + camera.global_transform.basis.x * BODY_PICK_R))
	var ab: Vector2 = b - a
	var t: float = clampf((screen_pos - a).dot(ab) / maxf(ab.length_squared(), 1e-4), 0.0, 1.0)
	return screen_pos.distance_to(a + ab * t) <= maxf(r, 6.0)

## Клик пришёлся в своего рабочего, стоящего в зоне своей построенной
## овцефермы, но мимо его фигуры — ответ: эта ферма (иначе null)
func _pen_instead_of_worker(target, screen_pos: Vector2) -> Building:
	if not _OptSys.pen_worker_split or target == null or not is_instance_valid(target) \
			or not (target is Worker) or (target as Worker).faction != ctl_fac:
		return null
	var w := target as Worker
	var pen := _own_pen_for(null, w.global_position)
	if pen == null or pen.is_in_group("construction_sites") or _cursor_on_body(w, screen_pos):
		return null
	return pen

## Подтверждение клика: ферма моргает белым и щёлкает, рабочий коротко моргает
func _click_ack(node) -> void:
	if node == null or not is_instance_valid(node):
		return
	# ТЗ 24.11.2026, п. 7 (ручка bld_finger_all): клик по ЛЮБОМУ зданию — то же
	# мигание и щелчок, что у овцефермы
	if _OptSys.bld_finger_all and node is Building and not (node as Building).is_dead():
		(node as Building).flash_accept()
		AudioManager.play_ui("click_base")
		click_acks += 1
		return
	if not _OptSys.pen_worker_split:
		return
	if node is Building and (node as Building).has_method("accept_sheep"):
		(node as Building).flash_accept()
		AudioManager.play_ui("click_base")
		click_acks += 1
	elif node is Worker:
		(node as Worker)._ghost_blink()
		click_acks += 1

## Свой рабочий, на фигуре которого стоит курсор (null — нет)
func _worker_under(screen_pos: Vector2) -> Worker:
	var t = _pick_at(screen_pos, Constants.LAYER_UNITS)["target"]
	if t != null and is_instance_valid(t) and t is Worker and (t as Worker).faction == ctl_fac \
			and not (t as Worker).is_dead() and _cursor_on_body(t as Worker, screen_pos):
		return t as Worker
	return null

## Построенная своя овцеферма под курсором (по самой ферме или по её овце);
## null — нет или ручка pen_hover снята. Один разбор клика на опрос курсора
## Здание под курсором (любой стороны, не руина и не мёртвое) — палец и
## мягкая подсветка без выделения (ТЗ 24.11.2026, п. 7, bld_finger_all)
func hover_building(screen_pos: Vector2) -> Building:
	if camera == null or _over_ui(screen_pos):
		return null
	var pk := _pick_at(screen_pos, Constants.LAYER_BUILDINGS)
	var t = pk["target"]
	if t == null or not is_instance_valid(t) or not (t is Building):
		t = _own_pen_for(null, pk["position"]) if _OptSys.pen_hover else null
		if t == null:
			return null
	var b := t as Building
	if b.is_dead() or b.is_in_group("ruins"):
		return null
	if _OptSys.pen_worker_split and _worker_under(screen_pos) != null:
		return null
	return b

func hover_pen(screen_pos: Vector2) -> Building:
	if not _OptSys.pen_hover or camera == null or _over_ui(screen_pos):
		return null
	var pick := _pick_at(screen_pos, Constants.LAYER_BUILDINGS)
	var t = pick["target"]
	if t == null:
		var sp = _pick_at(screen_pos, Constants.LAYER_RESOURCES)["target"]
		if _sheep_selectable(sp):
			t = sp
	if t == null and not _OptSys.pen_click_ack:
		return null
	var pen := _own_pen_for(t, pick["position"])
	if pen == null or pen.is_in_group("construction_sites"):
		return null
	# Курсор на фигуре своего рабочего внутри фермы — это рабочий, не ферма
	if _OptSys.pen_worker_split and selected_units.is_empty() and _worker_under(screen_pos) != null:
		return null
	return pen

func resource_under_cursor(screen_pos: Vector2) -> ResourceNode:
	if camera == null or _over_ui(screen_pos):
		return null
	_purge_invalid()
	if selected_units.is_empty() or not selection_has_worker():
		return null
	var pk := _pick_at(screen_pos, order_pick_mask())
	var rn := gather_target_from_pick(pk)
	if rn == null and pk["target"] == null:
		rn = tree_sprite_under(screen_pos, pk["position"])
	return rn

## ── ДЕРЕВО ПО ВСЕМУ РИСУНКУ (ТЗ 28.11.2026, п. 3; ручка tree_pick_sprite) ──
## Кликбокс дерева — комель (см. ResourceNode._build_visual): по кроне луч
## уходил в землю за деревом, и рабочего надо было выцеливать в пенёк. Если
## под курсором грунт, а выделен рабочий — ищем дерево, чей РИСУНОК накрывает
## курсор (прямоугольник кадра на экране: высота TREE_HEIGHT × масштаб, с
## растяжкой наклона; ширина — доля высоты TREE_PICK_HALF_W). Из нескольких —
## переднее (комель ниже на экране). Здания, бойцы и руда решаются раньше
const TREE_PICK_HALF_W := 0.24
const TREE_PICK_REACH := 11.0
func tree_sprite_under(screen_pos: Vector2, ground) -> ResourceNode:
	if not _OptSys.tree_pick_sprite or camera == null or not (ground is Vector3):
		return null
	var g: Vector3 = ground
	if not g.is_finite():
		return null
	var best: ResourceNode = null
	var best_y := -INF
	var r2: float = TREE_PICK_REACH * TREE_PICK_REACH
	var right: Vector3 = camera.global_transform.basis.x
	for n in GameManager.nodes_in_group_cached("resource_nodes"):
		if not is_instance_valid(n):
			continue
		var rn := n as ResourceNode
		if rn == null or rn.resource_type != Constants.RESOURCE_WOOD:
			continue
		var bp: Vector3 = rn.global_position
		var dx: float = bp.x - g.x
		var dz: float = bp.z - g.z
		if dx * dx + dz * dz > r2 or not rn.is_gatherable():
			continue
		var h: float = ResourceNode.TREE_HEIGHT * rn.tree_scale * _BBPick.V_STRETCH
		var sb: Vector2 = camera.unproject_position(bp)
		var st: Vector2 = camera.unproject_position(bp + Vector3(0.0, h, 0.0))
		if screen_pos.y > sb.y or screen_pos.y < st.y:
			continue
		var hw: float = absf(camera.unproject_position(bp + right * (h * TREE_PICK_HALF_W)).x - sb.x)
		if absf(screen_pos.x - sb.x) > hw:
			continue
		if sb.y > best_y:
			best_y = sb.y
			best = rn
	return best

## Приказ ушёл выделению — пачка рабочих по Tab снимает выбранного (HUD.wpack_order_given)
func _wpack_note() -> void:
	var h = GameManager.main.hud if GameManager.main != null else null
	if h != null and is_instance_valid(h) and h.has_method("wpack_order_given"):
		h.wpack_order_given()

## ── ПРИКАЗ АТАКИ ПО ОРДЕ ПОД ПЕРЕМИРИЕМ — СНАЧАЛА ВОПРОС (ТЗ 25.11.2026,
## вечер, п. 5; ручка truce_war_confirm) ── true — приказ отложен до ответа.
## «Да» — война объявлена, приказ повторяется по той же цели; «Нет» — приказа
## нет. Стенд, подставивший цель через qa_pick_override, окна не получает
## (qa_truce_gate = true — получает)
var truce_war_asks: int = 0
var qa_truce_gate: bool = false
func _truce_war_gate(target, screen_pos: Vector2, run: bool) -> bool:
	if not _OptSys.truce_war_confirm or GameManager.goblin_war_declared or ctl_fac != Constants.FACTION_PLAYER:
		return false
	if target == null or not is_instance_valid(target) or not (target is Unit or target is Building):
		return false
	if int(target.get("faction")) != Constants.FACTION_GOBLIN or not GameManager.truce_active():
		return false
	if not selection_can_attack():
		return false
	if qa_pick_override != null and not qa_truce_gate:
		return false
	var hd = GameManager.main.hud if GameManager.main != null else null
	if hd == null or not is_instance_valid(hd) or not hd.has_method("ask_truce_war"):
		return false
	truce_war_asks += 1
	var tg = target
	hd.ask_truce_war(func():
		GameManager.goblin_war_declared = true
		if tg != null and is_instance_valid(tg):
			var keep = qa_pick_override
			qa_pick_override = tg
			_handle_right_click(screen_pos, run)
			qa_pick_override = keep)
	return true

func _handle_right_click(screen_pos: Vector2, run: bool = false) -> void:
	if net_sink.is_valid():
		if not _over_ui(screen_pos):
			net_sink.call({"op": "rmb", "pick": _pick_at(screen_pos, order_pick_mask()), "run": run})
		return
	if not _over_ui(screen_pos):
		drop_castle_bound()
	# ПКМ по панели — тоже не приказ миру (см. _over_ui): иначе правый клик по
	# ячейке очереди, снимающий заказ, заодно гнал бы выделенный отряд в точку
	# «под панелью», куда игрок вообще не показывал
	if _over_ui(screen_pos):
		return
	# ЛЮБОЙ НОВЫЙ ПРИКАЗ ОТМЕНЯЕТ АТАКУ ПО ПУТИ (ТЗ 23.09.2026). Иначе командир
	# продолжал бы возвращать отряд к прежней точке после каждой стычки — то
	# есть отменял бы приказ игрока, отданный только что
	if _squad_commander != null and is_instance_valid(_squad_commander):
		_squad_commander.call("_cancel_for_selection", self)
	_purge_invalid()
	if selected_units.is_empty():
		# ПКМ ПО СВОЕЙ БАШНЕ БЕЗ ВЫДЕЛЕНИЯ — выпустить лучников наружу
		# (заказ 09.09.2026). Единственный приказ, который отдаётся пустым
		# выделением: адресат — само здание, а не отряд
		var lone = _pick_at(screen_pos, order_pick_mask())["target"]
		if not _try_release_tower(lone):
			_try_release_mine(lone)
		return
	# Маска — общая с подсветкой наведения (см. order_pick_mask): то, что
	# подсвечено зелёным, обязано быть тем же самым узлом, что придёт сюда
	var pick := _pick_at(screen_pos, order_pick_mask())
	var target = pick["target"]
	var pos: Vector3 = pick["position"]
	if target == null and pos == Vector3.ZERO:
		return
	pos.y = 0.0
	# ── СОЮЗНИК — НЕ ЦЕЛЬ (ТЗ 10.12.2026, п. 5) ─────────────────────────────
	# ПКМ по союзному отряду или постройке читался атакой (проверки шли по
	# «не своя сторона»): меч на курсоре, маркер атаки, отряд шёл «бить»
	# союзника. Теперь такой клик — марш в точку клика
	if _ally_target(target):
		target = null
	if target == null and _cliff_denied(pos, screen_pos):
		return
	# ── НИЧЕЙНЫЙ РУДНИК РАБОЧИМИ — ЗАНЯТЬ И ВОЙТИ (ТЗ 09.12.2026, п. 3) ──────
	# Прежде клик читался атакой (рудник не свой), рабочие махали кирками по
	# стене. Теперь рабочие идут внутрь, первый вошедший ставит флажок стороны
	if _OptSys.mine_worker_claim and _neutral_mine_for_workers(target) and _try_enter_mine(target):
		return
	# ── ВЫДЕЛЕНО УКРЕПЛЕНИЕ С ГАРНИЗОНОМ, ПКМ ПО ВРАГУ — ПРИКАЗ ГАРНИЗОНУ ──
	# (ТЗ 19.09.2026, Garrison Manual Targeting). Стоит ДО точки сбора: клик
	# по чужому отряду или постройке — это цель для лучников на крыше, а не
	# место сбора новобранцев. Цель мертва / ушла — гарнизон сам вернётся к
	# авто-агро (RoofGarrison.tick)
	if _try_garrison_fire_order(target):
		return
	# ── ВЫДЕЛЕНЫ ТОЛЬКО БАШНИ, ПКМ В ТОЧКУ — ОГОНЬ ПО ВРАГУ У ТОЧКИ ──────────
	# (ТЗ 25.10.2026, третье письмо, п. 1: «бьют по клику в цель или точку»).
	# Башня не нанимает, точка сбора ей ни к чему: клик по земле рядом с
	# чужими — цель для гарнизона, ближайший к точке в TOWER_POINT_PICK_R
	if _OptSys.tower_point_fire and selection_towers_only():
		var foe: Node3D = _nearest_enemy_at(pos, TOWER_POINT_PICK_R)
		if foe != null and _try_garrison_fire_order(foe):
			return
	# ── ВЫДЕЛЕНО ЗДАНИЕ — ПКМ ЭТО ТОЧКА СБОРА, И ТОЧКА (спринт 19, письмо 9) ──
	# Прежде клик «съедали» боец или постройка под курсором: разбор шёл
	# сверху вниз через гарнизон, стройку, руину, и до точки сбора доходил
	# только клик по голой траве. Заказ: при выделенной своей постройке ПКМ
	# ставит точку сбора В КООРДИНАТАХ КЛИКА, кто бы там ни стоял
	if _rally_click(pos):
		return
	# ── ПКМ МОНАХОМ ПО СВОЕМУ БОЙЦУ — ПРИКАЗ ЛЕЧИТЬ (ТЗ 14.09.2026, п. 9) ────
	# Игрок вручную указал монаху отряд/бойца: автопоиск раненых сброшен,
	# монах лечит и поднимает павших ЭТОГО отряда до полного исполнения
	# (Monk.command_heal). Остальным выделенным — обычный марш к точке
	# ── ПРИКАЗ ЛЕЧИТЬ — ТОЛЬКО ПО КЛИКУ В САМОГО БОЙЦА (ТЗ 19.09.2026, блок 2) ─
	# Круг клика бойца щедрый (до 2.5 м у пологой камеры): ПКМ по земле между
	# двумя своими отрядами читался как «лечить», и монах шёл не в точку, а к
	# отряду. Лечить — когда курсор в фигуре (промах не больше MONK_HEAL_PICK)
	if target != null and target is Unit and target.faction == ctl_fac \
			and float(pick.get("score", 0.0)) <= MONK_HEAL_PICK \
			and _try_monk_heal_order(target as Unit):
		return
	# Монах (и вообще невооружённое выделение) по земле у чужого строя ИДЁТ, а
	# не «атакует»: command_attack у него пустой, и клик пропадал вовсе
	if target != null and target is Unit and target.faction == ctl_fac \
			and not selection_can_attack():
		target = null
	# ПКМ монахом по чужому бойцу — марш к нему, а не «атака» (у монаха
	# attack_damage 0, command_attack пуст, и клик пропадал вовсе)
	if target != null and target is Unit and target.faction != ctl_fac \
			and not selection_can_attack():
		target = null
	# ── КЛИК ПО ХИТБОКСУ ОТРЯДА, А НЕ ПО ЧЕЛОВЕЧКУ ──────────────────────────
	# Луч/сетка нашли под курсором только грунт (или своего), а рядом с этой
	# точкой стоит чужой строй — значит игрок целился в отряд и промазал мимо
	# конкретной модели на полтора шага. Это приказ атаки (см. SQUAD_CLICK_REACH)
	if target == null or (target is Unit and target.faction == ctl_fac):
		var zone := _enemy_in_squad_zone(pos)
		if zone != null and selection_can_attack():
			target = zone
	if _truce_war_gate(target, screen_pos, run):
		return

	# ПКМ ОТРЯДОМ ПО СВОЕМУ ЗАМКУ — завести отряд в гарнизон: там его лечат
	# и доукомплектовывают. Рабочих это не касается — им замок нужен как склад.
	# ПО БАШНЕ — то же самое для лучников; всем остальным ПКМ по башне
	# ВЫПУСКАЕТ её гарнизон (заказ 09.09.2026)
	# ОВЦА (10.09.2026): рабочие крадут её и ведут к складу; бойцам она не
	# цель — приказ по ней читается как марш в точку
	# СПРИНТ 19 (письмо 10): рабочие в приоритете (крадут живую / режут
	# тушу артелью); нет рабочих — любой боец ИДЁТ И РУБИТ живую овцу одним
	# ударом (Unit.command_hunt_sheep), туша остаётся мясу
	# ── КЛИК РАБОЧИМИ ПО ЗАГОНУ — ТРИ СЛУЧАЯ (ТЗ 29.09.2026, второе письмо, п. 3) ─
	# По овце ЭТОГО загона и по земле внутри ограды — то же, что по самой
	# ограде: рабочие встают на загон. Прежде земля внутри была маршем в центр
	# («встают в центре вольера и тупят»), а овца загона — кражей у самого себя.
	# Бродячая овца (без загона) по-прежнему крадётся — ветка ниже
	if selection_has_worker():
		var pen0: Building = _pen_for_click(target, pos, screen_pos)
		if pen0 != null and not (target is Building):
			var carrying := false
			for uc in selected_units:
				if is_instance_valid(uc) and uc is Worker and (uc as Worker).is_stealing_sheep():
					carrying = true
			if not carrying and _assign_pen_farmers(pen0) >= 0:
				pen_clicks += 1
				AudioManager.play_ui("order_move")
				return
			target = pen0
	if target != null and target is Node and (target as Node).is_in_group("sheep"):
		var thieves := 0
		for u in selected_units:
			if is_instance_valid(u) and u is Worker and not (u as Unit).garrisoned:
				(u as Worker).command_steal_sheep(target as Node3D)
				thieves += 1
		if thieves > 0:
			return
		var hunters := 0
		if not bool((target as Node).get("dead")):
			for u2 in selected_units:
				if not is_instance_valid(u2) or not (u2 is Unit) or u2 is Worker:
					continue
				var hu := u2 as Unit
				if hu.garrisoned or hu.is_dead() or hu.attack_damage <= 0.0:
					continue
				hu.command_hunt_sheep(target as Node3D)
				hunters += 1
		if hunters > 0:
			return
		target = null

	# ПКМ ПО СВОЕМУ ЗАГОНУ, ПОКА РАБОЧИЙ НЕСЁТ ОВЦУ (письмо 10): нести именно
	# в этот загон. Рабочим без овцы на руках — обычный марш
	if target != null and target is Building and (target as Building).has_method("accept_sheep") \
			and (target as Building).faction == ctl_fac:
		var routed := 0
		for u3 in selected_units:
			if is_instance_valid(u3) and u3 is Worker and (u3 as Worker).is_stealing_sheep():
				(u3 as Worker).set_sheep_dest(target as Node3D)
				routed += 1
		if routed > 0:
			return
		# ── ЗАГОН — КОЛОДЕЦ МЯСА: ПКМ РАБОЧИМИ СТАВИТ ИХ НА ЗАГОН (ТЗ 24.09.2026)
		# Мест на загоне SHEEP_PEN_WORKERS (5, по рабочему на овцу). Из
		# выделения берутся СЛУЧАЙНЫЕ рабочие ровно на свободные места; прочие
		# приказа НЕ получают и продолжают прежнюю работу. Уже стоящие на
		# этом загоне места не занимают заново
		if _assign_pen_farmers(target as Building) >= 0:
			pen_clicks += 1
			return

	# ── КЛИК ПО СВОИМ У СТЕНЫ — ЭТО КЛИК ПО КРЕПОСТИ (ТЗ 12.11.2026, п. 3) ──
	# Отряды у ворот (очередь лазарета, выход из гарнизона, сама толпа
	# выделенных) стоят на рисунке крепости, и клик по стене доставался своему
	# бойцу — то есть читался маршем в точку. Своя модель для боевого выделения
	# смысла приказа не несёт: если ЗА ней луч задел свою постройку, которая
	# выделенных принимает, приказ уходит ей
	if _OptSys.castle_click_queue and target != null and target is Unit \
			and (target as Unit).faction == ctl_fac:
		var bt = _pick_at(screen_pos, order_pick_mask() & ~Constants.LAYER_UNITS)["target"]
		if bt != null and is_instance_valid(bt) and bt is Castle \
				and (bt as Castle).faction == ctl_fac and _selection_fits(bt as Castle):
			target = bt
			castle_click_through += 1
	if target is Castle and target.faction == ctl_fac:
		if _try_garrison(target as Castle):
			return
		# Принимает, но мест нет (башня/бараки полны): клик съеден подсказкой,
		# а не марш в стену здания
		if _OptSys.castle_click_queue and _selection_fits(target as Castle) and not selection_has_worker():
			var hud0 = GameManager.main.get("hud") if GameManager.main != null else null
			if hud0 != null and is_instance_valid(hud0) and hud0.has_method("show_notice"):
				hud0.show_notice("Мест нет", 2.0)
			AudioManager.play_ui("menu_close")
			return
		# Выделены бойцы, которых здание ПРИНИМАЕТ, а сесть не вышло (полно,
		# крыша занята) — это не приказ «выпустить» (ТЗ 29.09.2026, блок 2:
		# «то садятся, то не садятся» — клик по полной башне выгонял гарнизон)
		# ── РАБОЧИЕ ГАРНИЗОН НЕ ВЫСАЖИВАЮТ (ТЗ 20.10.2026, блок 7) ─────────
		# Рабочим башня «не подходит», и ПКМ артелью по раненой башне попадал
		# сюда раньше ремонта (_try_repair ниже): лучники выходили наружу,
		# а рабочие шли в точку. Рабочие в выделении — это ремонт/стройка,
		# гарнизон остаётся внутри и стреляет
		if not _selection_fits(target as Castle) and not selection_has_worker() \
				and _try_release_tower(target):
			return

	# ПКМ ПО РУИНЕ — отстроить заново: на её месте сразу встаёт стройплощадка,
	# и вся выделенная артель бежит туда с молотками
	if _try_enter_mine(target):
		return

	if _try_rebuild_ruin(target):
		return

	# ПКМ РАБОЧИМ ПО ПОВРЕЖДЁННОМУ СВОЕМУ ЗДАНИЮ — РЕМОНТ (ТЗ 19.09.2026, п. 5)
	if _try_repair(target):
		return

	# ПКМ ПО СТРОЙПЛОЩАДКЕ — поставить выделенных рабочих на стройку.
	# Раньше недострой был обычным своим зданием: приказ проваливался в
	# «идти в точку», рабочий доходил до фундамента и вставал рядом без дела
	if _try_join_construction(target):
		return

	# ТОЧКА СБОРА ЗДАНИЯ: выделена своя постройка — ПКМ по карте назначает,
	# куда пойдут новые отряды (см. Building.set_rally_point)
	if _try_set_rally(pos, target):
		return

	# ── ПРОМАХ В ПРОСВЕТ КУЧИ РУДЫ = ПРИКАЗ НА КУЧУ ─────────────────────────
	# Только когда луч не нашёл вообще ничего (под курсором грунт) и только при
	# выделенном рабочем. Явный клик по дереву, зданию или бойцу здесь уже
	# отработал и не перебивается — см. gather_target_from_pick
	if target == null and selection_has_worker():
		var ore := _ore_in_cluster_zone(pos)
		if ore == null:
			ore = tree_sprite_under(screen_pos, pos)
		if ore != null:
			target = ore

	var is_gather_cmd: bool = target != null and target is ResourceNode
	_gather_refused_said = false
	# НИЧЕЙНЫЙ РУДНИК — НЕ ЦЕЛЬ ДЛЯ УДАРА (10.09.2026): его берут присутствием,
	# и приказ по нему — марш к нему
	if target is Building and target.faction == Constants.FACTION_NEUTRAL:
		target = null
	var is_attack_cmd: bool = target != null and (target is Unit or target is Building) and _foe_fac(int(target.faction))
	# Приказ в недостижимое место — «Huh?» (пакет 27.11.2026): приказ при этом
	# уходит как прежде (к ближней проходимой точке)
	if not is_gather_cmd and not is_attack_cmd:
		_huh_if_unreachable(pos)

	if is_gather_cmd or is_attack_cmd:
		# ═══════════════════════════════════════════════════════════════════════
		# ПРИКАЗ АТАКИ = ЗАМОК НА УКАЗАННЫЙ ОТРЯД (приоритет №1, см. Unit.target_lock)
		#
		# ЗДЕСЬ БЫЛ ГЛАВНЫЙ ИСТОЧНИК «ОТРЯД ДЕЛИТСЯ И РАЗБЕГАЕТСЯ»: для каждого
		# выделенного бойца собирался ПОЛНЫЙ список врагов на карте (все юниты +
		# все здания вражеской фракции), и боец получал приказ на СВОЮ ближайшую
		# цель из него. Кликнув по одному отряду противника, игрок фактически
		# отдавал N разных приказов: фланговые бойцы уходили на соседние отряды,
		# на пробегающего рабочего, на здание за спиной. Указанная цель при этом
		# могла не получить вообще никого.
		#
		# Теперь цель ОДНА для всех, а разбор чужого строя по моделям делает сам
		# Unit.command_attack через GameManager.squad_pick_member — то есть отряд
		# бьёт назначенный отряд сообща, но не сваливается всей толпой на одну модель
		# ═══════════════════════════════════════════════════════════════════════
		# ── УЧАСТКИ ЧУЖОЙ ЛИНИИ ПО ОТРЯДАМ (см. frontline_targets) ─────────
		# Считается ОДИН РАЗ на клик, до раздачи приказов: внутри цикла это был
		# бы скан сетки на каждого выделенного бойца
		var front: Dictionary = {}
		if is_attack_cmd:
			front = frontline_targets(target as Node3D)
			# ── КУЛАК КОННИЦЫ (ТЗ 22.11.2026, п. Б4, ручка cav_fist_click) ─────
			# 2-3 отряда конницы, посланные кликом по ОДНОМУ чужому отряду, бьют
			# именно его: раскладка по ширине чужого фронта разводила их на
			# соседние отряды («разлетаются по другим целям»). Отряды остаются
			# своими (замок и стяжка — по отряду), цель общая; по моделям её
			# разбирает squad_pick_member — центр и фланги цели
			if _OptSys.cav_fist_click and not front.is_empty() and _all_cavalry_selected():
				front.clear()
				cav_fist_clicks += 1
			# ── КЛИК ПО ЦЕЛИ — ВСЕ НА НЕЁ (ТЗ 22.11.2026, день, п. 3, ручка
			# click_target_all) ── «выбрал отряды и кликнул цель — все выбранные
			# ринулись по клику, не разбирая соседей вразнобой». Раскладка по
			# ширине чужого фронта разводила наши отряды на соседние чужие
			# отряды — для всех родов, не только для конницы (cav_fist_click).
			# Цель общая; по моделям её разбирает squad_pick_member. Кольцо у
			# постройки и разлив у туши (место, а не цель) — ниже, как были
			if _OptSys.click_target_all and not front.is_empty() and target is Unit:
				front.clear()
				click_target_all_n += 1
			# ── ЗДАНИЕ ОБЛЕПЛЯЕТСЯ СЕКТОРАМИ, А НЕ ТАРАНИТСЯ В ОДНУ ТОЧКУ ──
			# Раскладка по фронту (frontline_targets) делит ЧУЖИЕ ОТРЯДЫ, а у
			# постройки отряда нет — она не срабатывала вовсе, и все отряды шли
			# в одну и ту же точку: замер qa_mass_siege давал 1.6 м между
			# центрами пяти отрядов, то есть они стояли друг в друге.
			# Здесь каждый отряд получает СВОЙ сектор кольца вокруг здания
			# ── КРУПНАЯ ЦЕЛЬ (тролль): МЕСТ ВОКРУГ ТУШИ СТОЛЬКО, СКОЛЬКО ЕСТЬ
			# (спринт 20, модуль 3.3). Первые BIG_TARGET_SQUADS ближайших отрядов
			# идут на неё, остальным — ближайший враг в BIG_SPILL_R от отряда,
			# а без него — в BIG_SPILL_R от самой цели; иначе десять отрядов
			# толкались бы на одной точке
			if target is Unit and (target as Unit).fine_ring_radius() > 0.0:
				var big_spread: Dictionary = _big_target_spread(target as Unit)
				for sid_b in big_spread:
					front[sid_b] = big_spread[sid_b]
			if target is Building:
				# ── ЛИШНИЕ ОТРЯДЫ УХОДЯТ НА СОСЕДНИЕ ДОМА ──────────────
				# Раскладка возвращает «кому какой дом», и цель переписывается
				# ТЕМ ЖЕ полем `front`, каким раздаются участки чужого фронта:
				# второго пути назначения цели заводить нельзя
				var spread: Dictionary = _ring_squads_around(target as Building)
				for sid_r in spread:
					front[sid_r] = spread[sid_r]
		# Кому что досталось — нужно ещё раз ниже, для указателей приказа
		var atk_target: Dictionary = {}
		var atk_squads: Array = []
		var fa_dec: Dictionary = {}      # sid → точка подхода или null (одно решение на отряд)
		var fa_men: Dictionary = {}      # sid → бойцы, идущие строем
		# ── БОЛЬШАЯ АТАКА РАЗДАЁТСЯ ПО ОТРЯДАМ ОЧЕРЕДЬЮ (ТЗ 20.11.2026, ручка
		# order_batch_attack): 450-750 command_attack в обработчике ввода — кадр
		# 50-90 мс. Отряд копится здесь и уходит в ту же очередь, что и марш
		var ob_atk: bool = _OptSys.order_batch and _OptSys.order_batch_attack and is_attack_cmd 			and selected_units.size() >= _OptSys.order_batch_min_men
		var ob_men: Dictionary = {}      # sid → бойцы под отложенную атаку
		var ob_tgt: Dictionary = {}      # sid → цель отряда
		for u in selected_units:
			if not is_instance_valid(u): continue
			if is_gather_cmd and u is Worker:
				# Жила на скале/за водой (ТЗ 17.12.2026, ручка worker_unreachable_refuse):
				# рабочий не идёт упираться, а «не понял» — голос один на клик
				if _OptSys.worker_unreachable_refuse and target is Node3D \
						and Worker.node_unreachable((u as Node3D).global_position, target as Node3D):
					gather_refusals += 1
					if not _gather_refused_said:
						_gather_refused_said = true
						gather_refuse_clicks += 1
						AudioManager.play_voice("order_unreachable")
					continue
				u.command_gather(target)
			elif is_attack_cmd and u.has_method("command_attack"):
				var sid: int = (u as Unit).squad_id if u is Unit else 0
				# Свой участок фронта, если он есть; иначе — общая цель, как и
				# было. Замок при этом навешивается на ОТРЯД этого бойца
				# (см. Unit._arm_target_lock), то есть отряд по-прежнему бьёт
				# отряд, а не гонится за одной моделью
				var mine_t = target
				if sid > 0 and front.has(sid):
					mine_t = front[sid]
				# ── СТРЕЛКИ БЬЮТ РОВНО ТУДА, КУДА КЛИКНУЛИ (ТЗ 19.09.2026-2, п. 3) ─
				# Раскладка по фронту и разлив у крупной цели придуманы против
				# ТОЛЧЕИ пехоты у одной модели; стрелкам толпиться негде, а
				# «пять отрядов лучников по троллю — половина стреляет по
				# соседям» читалось как распыление огня. Цель-БОЕЦ у стрелкового
				# отряда не подменяется; кольцо у постройки остаётся (там
				# раскладка — про место, а не про цель)
				if sid > 0 and GameManager.squad_type(sid) == "archer":
					mine_t = target
					# Кольцо осады стрелкам не раздаётся (см. _ring_squads_around);
					# прежний сектор от старого приказа не должен тянуть их к стене
					if target is Building:
						GameManager.squad_clear_attack_anchor(sid)
				# lock = true — приказ игрока, держится до истребления цели.
				# Далёкая цель у пешего отряда — сперва подход строем
				# (ТЗ 15.11.2026, ручка player_form_approach, _fa_decide)
				# Новый приказ игрока — отложенные прежние устарели (order_gen_split)
				if u is Unit:
					(u as Unit).note_player_order()
				var fa_pt: Variant = _fa_decide(sid, mine_t, fa_dec) \
					if sid > 0 and _OptSys.player_form_approach and not run else null
				if fa_pt != null:
					if not fa_men.has(sid):
						fa_men[sid] = []
					(fa_men[sid] as Array).append(u)
				elif ob_atk and sid > 0:
					if not ob_men.has(sid):
						ob_men[sid] = []
						ob_tgt[sid] = mine_t
					(ob_men[sid] as Array).append(u)
				else:
					u.command_attack(mine_t, true, true, true)
				if sid > 0 and not (sid in atk_squads):
					atk_squads.append(sid)
					atk_target[sid] = mine_t
			elif is_gather_cmd and u.has_method("command_move"):
				# СОЛДАТ В СМЕШАННОМ ВЫДЕЛЕНИИ (рабочие + войска) по клику в лес
				# не остаётся без приказа: рубить он не умеет, значит идёт туда,
				# куда показали. Раньше такой боец просто игнорировал клик
				u.command_move(pos, false, Vector3.ZERO, false, true, run)
		for sid_o in ob_men:
			var t_o = ob_tgt[sid_o]
			var fn_o := func(m: Array) -> void:
				# Цель могла пасть, пока отряд ждал в очереди (правило 5 — сырая ссылка)
				if not is_instance_valid(t_o):
					return
				if _OptSys.order_batch_split and _ob_running:
					_ob_each(int(sid_o), m, func(xa, _ia: int) -> void:
						if is_instance_valid(t_o):
							xa.command_attack(t_o, true, true, true))
					return
				for x in m:
					x.command_attack(t_o, true, true, true)
			if not _ob_hold(ob_men[sid_o] as Array, fn_o):
				fn_o.call(ob_men[sid_o] as Array)
		for sid_f in fa_men:
			_fa_start(int(sid_f), fa_men[sid_f] as Array, atk_target.get(sid_f), fa_dec[sid_f] as Vector3)
		# Приказ АТАКИ горячей группе — такой же повод крикнуть, как и марш
		# (см. _order_battle_cry). Сбор ресурсов поводом не является
		if is_attack_cmd:
			_confirm_attack(target, selection_ranged_only())
			# ── ДВОЙНОЙ ПКМ ПО ВРАГУ ТОЖЕ ВКЛЮЧАЕТ ПРИЁМ (заказ спринта 14) ──
			# Заказ спринта 13 был исполнен только для клика ПО ЗЕМЛЕ: раздача
			# висела в _issue_formation_move, а приказ атаки идёт другой веткой
			# и до неё не доходит вовсе. А просят ровно обратного — «двойной
			# клик ПКМ ПО ВРАГУ: включается бег с ускорением». Точка одна и та
			# же (_trigger_double_rmb_abilities), поэтому два описания приёма
			# не заводятся
			if run:
				_trigger_double_rmb_abilities()
			_order_battle_cry(selected_units)
			# ГОЛОС АТАКИ: только на атаку — приказ собирать ресурсы поводом
			# трубить не является, поэтому вызов стоит внутри is_attack_cmd.
			# ПЛОТНОСТЬ РЕПЛИК (ТЗ 24.10.2026, звук): 1-4 отряда — короткая
			# голоса нет (только щелчок), 5+ — рог (AudioManager.order_voice, порог
			# ORDER_VOICE_MASS_SQUADS = MASS_ORDER_SQUADS, стережёт qa_voice_ack C1)
			AudioManager.order_voice(selected_combat_squad_count(), true)
			AudioManager.cav_attack_order(atk_squads)   # клич всадников (ТЗ 13.11.2026)
			# ── ЧТО ПРИКАЗАНО, ИГРОК ОБЯЗАН ВИДЕТЬ ──────────────────────────
			# Приказ запоминается за отрядом и подсвечивает цель красным
			# кольцом — в том числе ПОЗЖЕ, когда игрок вернётся к этому отряду
			# (см. GameManager._refresh_order_marks). Снимется сам, когда цель
			# истребят
			for sid2 in atk_squads:
				# Указатель показывает ТО, ЧТО ПРИКАЗАНО ЭТОМУ отряду, а не то,
				# куда ткнул курсор: при раскладке по фронту это разные цели, и
				# общая метка врала бы всем, кроме одного отряда
				var shown = atk_target.get(int(sid2), target)
				if not is_instance_valid(shown):
					shown = target
				GameManager.squad_note_order(int(sid2), GameManager.ORDER_ATTACK,
					(shown as Node3D).global_position, shown)
		# РАЗМЕТКУ СТРОЯ НА ВРЕМЯ АТАКИ НЕ СТИРАЕМ — ОНА ПРОСТО НЕ ДЕЙСТВУЕТ.
		# Смыкание рядов зовёт command_move каждому бойцу и сняло бы замок цели
		# посреди исполнения приказа, поэтому оно заблокировано, пока замок жив
		# (см. GameManager.squad_close_ranks). Но именно ЗАБЛОКИРОВАНО, а не
		# «слоты удалены»: форма строя нужна целой, чтобы отряд вернулся в неё
		# после боя (заказ владельца — «никаких застрявших фантомных солдат»).
		# Раньше здесь стоял squad_clear_formation, и отряд, сходивший в атаку,
		# терял свой строй навсегда
		return

	_issue_formation_move(pos, run)

# ОБЫЧНЫЙ ПКМ В ТОЧКУ = БЫСТРЫЙ ШАГ.
# Отряд идёт на полной скорости, форма строя переносится как есть, но держится
# вольно: это команда «быстро туда», а не «маршируйте». Строгий марш «кирпичиком»
# отдаётся другим жестом — растягиванием ПКМ (см. _execute_line_formation).
## run = true — ДВОЙНОЙ ПКМ: отряд бежит (Unit.SPRINT_SPEED_FACTOR), фаланга
## на время бега распускается, авто-бой игнорируется. Сбрасывается сам по
## прибытии (см. Unit._set_sprinting)
## ═══════════════════════════════════════════════════════════════════════════
## ПРИКАЗ НА ДВИЖЕНИЕ: ОБЁРТКА, ПОКАЗЫВАЮЩАЯ ПРИЗРАК ПО ФАКТУ
## ═══════════════════════════════════════════════════════════════════════════
## ПРИЗРАК СЧИТАЕТСЯ ПОСЛЕ ПРИКАЗА, А НЕ ВМЕСТО НЕГО (ТЗ 23.09.2026, п. 4).
## Первая версия строила предполагаемую раскладку САМА — переносила общий
## центр выделения. Для одного отряда это совпадало с приказом, а для трёх и
## больше — нет: там работает СЕТКА БЛОКОВ (_issue_group_grid_move), где у
## каждого отряда своя ячейка. Призрак обещал бы одно, войска встали бы иначе.
##
## Теперь точки берутся ОТТУДА, КУДА БОЙЦЫ РЕАЛЬНО ПОШЛИ: `command_move`
## записывает цель в `post_pos` каждому, и любая ветка приказа — сетка блоков,
## перенос строя, россыпь — оставляет там свою правду. Врать этот призрак не
## может по построению.
func _issue_formation_move(center: Vector3, run: bool = false) -> void:
	var movable: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u.has_method("command_move"):
			movable.append(u)
	if movable.is_empty():
		return
	# ЩЕЛЧОК ПОДТВЕРЖДЕНИЯ ПРИКАЗА (ТЗ 23.09.2026). Точка выбрана ЗДЕСЬ по той
	# же причине, по какой здесь же стоят клич и массовый марш: сюда сходятся
	# ВСЕ ветки приказа на движение (сетка блоков, марш строем, россыпь).
	# На кнопках мыши его ставить нельзя — щёлкало бы и на промахе по панели,
	# и на клике, который приказом не стал
	# Двойной клик (бег): не второй щелчок, а ОДИН изменённый (ТЗ 29.09.2026,
	# второе письмо, п. 3) — см. AudioManager.play_ui_variant
	# ОДНИ РАБОЧИЕ — РОТАЦИЯ ОТКЛИКА (ТЗ 24.10.2026, звук): щелчок → штатный
	# звук → пауза (AudioManager.worker_ack; голос снят 25.10.2026)
	if selected_combat_squad_count() == 0 and selection_has_worker():
		AudioManager.worker_ack("order")
	elif run:
		AudioManager.play_ui_variant("order_move")
	else:
		AudioManager.play_ui("order_move")
	var _fm_t: int = Time.get_ticks_usec() if _OptSys.sys_meter else 0
	_issue_formation_move_body(center, run, movable)
	if _OptSys.sys_meter:
		var _f1: int = Time.get_ticks_usec(); _OptSys.sys_add("fm_body", _f1 - _fm_t); _fm_t = _f1
	if _OptSys.flash_after_queue and not _order_q.is_empty():
		# Часть отрядов ждёт раздачи — их post_pos ещё старый; места рисуются,
		# когда очередь опустеет (_ob_drain)
		_flash_wait = [movable, center, run]
	else:
		_flash_wait = []
		_flash_destination(movable, center, run)
	if _OptSys.sys_meter:
		_OptSys.sys_add("fm_flash", Time.get_ticks_usec() - _fm_t)

func _issue_formation_move_body(center: Vector3, run: bool, movable: Array) -> void:
	_order_battle_cry(movable)
	# ── ДВОЙНОЙ ПКМ: СПЕЦПРИЁМ, ЕСЛИ ОН КУПЛЕН, ИНАЧЕ БЕГ ─────────────────
	# Заказ спринта 13 отдаёт двойной ПКМ двум способностям: «Яростный Набег»
	# мечника и «Натиск Фаланги» копейщика. Бег двойным ПКМ при этом НЕ
	# отменён — он остаётся у всех, у кого спецприёма нет вовсе (и у тех, кто
	# его выключил). Точка подключения та же, что у клича и у массового марша:
	# сюда сходятся ВСЕ ветки приказа на движение
	if run:
		_trigger_double_rmb_abilities()
	# МАССОВЫЙ МАРШ: пять и больше отрядов получили приказ идти.
	# Здесь, а не в _handle_right_click, и это важно: сюда сходятся ВСЕ ветки
	# приказа на движение (сетка блоков, марш строем, россыпь), и любая из них
	# — законный повод скомандовать. Двойной ПКМ (run) отсюда же: бег — это
	# тот же приказ идти, только быстрее
	# 1-4 отряда — без голоса, 5+ — массовый марш; без боевых
	# отрядов (рабочие) — молчит
	var _fb_t: int = Time.get_ticks_usec() if _OptSys.sys_meter else 0
	AudioManager.order_voice(selected_combat_squad_count(), false)
	if _OptSys.sys_meter:
		_OptSys.sys_add("fm_voice", Time.get_ticks_usec() - _fb_t)
	var count := movable.size()
	# ОТРЯД (Ctrl+1..9) ИДЁТ МАРШЕМ, СОХРАНЯЯ СВОЙ СТРОЙ.
	# Раньше здесь всегда строилась заново квадратная сетка ceil(√N), и
	# прямоугольник 30 копейщиков в 3 ряда по обычному ПКМ схлопывался
	# в квадрат 6×5. Теперь строй переносится КАК ЕСТЬ: у каждого бойца
	# берётся его смещение от центра отряда, и весь блок сдвигается в точку
	# приказа. Форма, интервалы и номера рядов сохраняются в точности.
	# ОТРЯД ИДЁТ МАРШЕМ, СОХРАНЯЯ СВОЙ СТРОЙ. Признак — выделен именно отряд,
	# а не сохранённая горячая группа: теперь выделение ВСЕГДА отрядное, и
	# требовать Ctrl+1..9 больше незачем (раньше строй 30 копейщиков по
	# обычному ПКМ схлопывался в квадрат, если группа не была назначена)
	# НЕСКОЛЬКО ОТРЯДОВ — СЕТКА БЛОКОВ, А НЕ ОБЩАЯ КУЧА (см. _issue_group_grid_move)
	if _issue_group_grid_move(movable, center, run):
		return
	if _selection_is_squad():
		_issue_march_keeping_shape(movable, center, false, run)   # false = быстрым шагом
		return

	var cols := maxi(1, int(ceil(sqrt(float(count)))))
	# Вдвое плотнее прежнего (было 1.0): по ПКМ отряд сбивается в тесную кучу;
	# широкий фронт рода — множителем (ТЗ 11.11.2026)
	var spacing := UNIT_SPACING * _group_mult(movable)
	# Курс движения = общее направление взгляда для всей кучи
	var course := _group_course(movable, center)
	for i in range(count):
		var col := i % cols
		var row := i / cols
		var offset_x := (col - (cols - 1) * 0.5) * spacing
		var offset_z := row * spacing
		movable[i].formation_row = row
		movable[i].command_move(center + Vector3(offset_x, 0.0, offset_z), false, course,
			false, true, run)     # player_order — см. Unit._move_lock

## Командир отрядных команд — один на менеджер, создаётся при первом спросе
## Перекрасить ряд A/C/S/F1 на панели (клавиши меняют режим мимо кнопок)
func _hud_refresh_cmds() -> void:
	var h = GameManager.main.hud if GameManager.main != null else null
	if h != null and h.has_method("_refresh_squad_cmd_bar"):
		h._refresh_squad_cmd_bar()

func _squad_cmd() -> Node:
	if _squad_commander != null and is_instance_valid(_squad_commander):
		return _squad_commander
	_squad_commander = _SquadCommanderS.new()
	_squad_commander.name = "SquadCommander"
	add_child(_squad_commander)
	return _squad_commander

## Публичный доступ (HUD рисует по нему подсветку кнопки, стенды — вердикты)
func squad_commander() -> Node:
	return _squad_cmd()

## Включить/снять режим атаки по пути. ЕДИНСТВЕННАЯ ТОЧКА, через которую
## признак меняется: курсор и подсветка кнопки обязаны ехать вместе с ним, а
## не обновляться «когда-нибудь потом»
func set_attack_move_armed(on: bool) -> void:
	if on and selected_units.is_empty():
		on = false
	if attack_move_armed == on:
		return
	attack_move_armed = on
	_apply_attack_cursor(on)
	if on:
		AudioManager.play_ui("order_attack_move")
	attack_move_changed.emit(on)
	var hud_am = GameManager.main.hud if GameManager.main != null else null
	if hud_am != null and hud_am.has_method("_refresh_squad_cmd_bar"):
		hud_am._refresh_squad_cmd_bar()

signal attack_move_changed(armed: bool)

## ── КУРСОР: ПРИЦЕЛ В РЕЖИМЕ АТАКИ ────────────────────────────────────────
## Готовой картинки прицела в наборе нет, и заводить ради неё ассет незачем:
## встроенная форма CURSOR_CROSS читается как «целься» на любом фоне и не
## зависит ни от темы, ни от размера курсора в системе
## ТЗ 10.10.2026, блок 3: в режиме [A] курсор — ДВА СКРЕЩЁННЫХ МЕЧА (рисуется
## кодом один раз, 32×32, горячая точка в перекрестии). Снятие режима
## возвращает ту форму, которую ведёт курсор-палец (_apply_finger_cursor)
var _swords_cursor: ImageTexture = null
var swords_cursor_on: bool = false
## В режиме [A] стоит стрела (выделены одни стрелки), а не мечи
var _swords_ranged: bool = false
## Вид скрещённых стрел в [A]: CursorArt.ARROWS_X (достают) / ARROWS_X_FAR
var _attack_arrows_kind: int = 13

## Main: досягаемость под курсором сменилась — перекрасить стрелы [A]
func set_attack_arrows_kind(kind: int) -> void:
	if kind == _attack_arrows_kind:
		return
	_attack_arrows_kind = kind
	if swords_cursor_on and _swords_ranged:
		_apply_attack_cursor(true)

## Вид курсора режима [A]: стрела у одних стрелков, мечи у пехоты и
## смешанного выделения (ТЗ 28.10.2026, пятое письмо; ручка am_ranged_cursor)
func attack_cursor_ranged() -> bool:
	return _OptSys.am_ranged_cursor and selection_ranged_only()

## Выделение сменилось при взведённом [A] — курсор перерисовать (зовёт
## Main._update_hover_cursor раз в CURSOR_POLL)
func refresh_attack_cursor() -> void:
	if swords_cursor_on and attack_cursor_ranged() != _swords_ranged:
		_apply_attack_cursor(true)

func _apply_attack_cursor(on: bool) -> void:
	swords_cursor_on = on
	if on:
		_swords_ranged = attack_cursor_ranged()
		var tex: Texture2D = null
		var hot := Vector2(16, 16)
		if _swords_ranged:
			# ТЗ 29.10.2026, п. 2: у одних стрелков — ДВЕ СКРЕЩЁННЫЕ СТРЕЛЫ;
			# оперение по досягаемости цели под курсором (вид ведёт Main)
			var kx: int = _attack_arrows_kind
			tex = _CursorArt.texture(kx)
			hot = _CursorArt.hotspot(kx)
		if tex == null:
			if _swords_cursor == null:
				_swords_cursor = _make_swords_cursor()
			tex = _swords_cursor
			hot = Vector2(16, 16)
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, hot)
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_POINTING_HAND, hot)
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	else:
		# Игровые стрелка и палец — обратно (их ставит UIAssets); курсор
		# наведения Main пересчитает форму на следующем опросе
		load("res://scripts/UIAssets.gd").install_cursor()
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		if GameManager.main != null and "_cursor_on_res" in GameManager.main:
			GameManager.main._cursor_on_res = false
			GameManager.main._cursor_kind = 0

## Два меча крест-накрест: клинок (светлая сталь с тёмной кромкой), гарда
## (золото), рукоять (коричневая). Чистая математика по пикселям, без ассета
static func _make_swords_cursor() -> ImageTexture:
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for diag in [0, 1]:
		for t in range(2, 30):
			var x: int = t if diag == 0 else sz - 1 - t
			var y: int = t
			var part: Color
			var w: int = 1
			if t < 21:
				part = Color(0.88, 0.90, 0.95)          # клинок
			elif t < 23:
				part = Color(0.93, 0.76, 0.24); w = 3   # гарда
			else:
				part = Color(0.45, 0.28, 0.14)          # рукоять
			for o in range(-w - 1, w + 2):
				var px: int = x + o
				var py: int = y - o if diag == 0 else y + o
				if px < 0 or py < 0 or px >= sz or py >= sz:
					continue
				var edge: bool = absi(o) > w
				var c: Color = Color(0.08, 0.08, 0.10) if edge else part
				if edge and img.get_pixel(px, py).a > 0.5:
					continue
				img.set_pixel(px, py, c)
	return ImageTexture.create_from_image(img)

## Клик в режиме атаки: точка приказа. true — клик израсходован
## ── ПОВТОРНЫЙ ПКМ ПОСЛЕ [A] НЕ ОТМЕНЯЕТ МАРШ С БОЕМ (ТЗ 17.11.2026) ────────
## [A] расходуется первым ПКМ; второй ПКМ рядом (двойной клик по привычке)
## шёл обычным приказом хода и снимал Attack-Move у выделения: отряд «просто
## шёл». Рукопашные при упоре всё равно дрались, лучники — нет («идут, не
## стреляют, враг убивает»). Теперь ПКМ в AM_REPEAT_MS после клика [A] и не
## дальше AM_REPEAT_PX от него — тот же приказ, а не новый. Часы интерфейса
const AM_REPEAT_MS := 900
const AM_REPEAT_PX := 90.0
var _am_click_ms: int = -100000
var _am_click_pos: Vector2 = Vector2.ZERO
var am_repeat_swallowed: int = 0

func _am_repeat_click(screen_pos: Vector2) -> bool:
	if not _OptSys.am_repeat_guard:
		return false
	if Time.get_ticks_msec() - _am_click_ms > AM_REPEAT_MS \
			or screen_pos.distance_to(_am_click_pos) > AM_REPEAT_PX:
		return false
	am_repeat_swallowed += 1
	return true

func _consume_attack_move_click(screen_pos: Vector2) -> bool:
	if not attack_move_armed:
		return false
	if net_sink.is_valid():
		set_attack_move_armed(false)
		if not _over_ui(screen_pos):
			net_sink.call({"op": "amclick", "pick": _pick_at(screen_pos, order_pick_mask())})
		return true
	set_attack_move_armed(false)
	_am_click_ms = Time.get_ticks_msec()
	_am_click_pos = screen_pos
	if not _over_ui(screen_pos):
		drop_castle_bound()
	if _over_ui(screen_pos):
		return true          # промах по панели: режим снят, приказа нет
	_purge_invalid()
	if selected_units.is_empty():
		return true
	# ── ПКМ ПО ВРАГУ ВО ВЗВЕДЁННОМ [A] — ПРИЦЕЛЬНАЯ АТАКА (ТЗ 25.10.2026,
	# третье письмо, п. 4). Было: клик всегда шёл в точку земли под курсором,
	# и указанный врагом отряд становился лишь «точкой марша с боем». Режим
	# уже снят выше; дальше — обычный ПКМ: он снимает Attack-Move у выделения
	# (SquadCommander._cancel_for_selection) и выдаёт замок цели
	if _OptSys.am_click_target:
		var foe = _pick_at(screen_pos, order_pick_mask()).get("target")
		# ── [A] ПО ПОСТРОЙКЕ — МАРШ С БОЕМ К НЕЙ (ТЗ 14.11.2026, узел 3) ─────
		# Было: ПКМ по постройке — вся армия (1300) получала цель-стену и шла к
		# ней полным автоматом боя, у кольца места на полсотни (зонд
		# qa_lair_assault: 60 → 38 к/с). Теперь — Attack-Move отрядами к точке
		# перед стеной на марше ядра; постройка — ЦЕЛЬ ГРУППЫ: у стены её бьют
		# порциями по ёмкости кольца, остальные ждут строем (SquadCommander,
		# ветка «цель группы»). Чужой БОЕЦ под курсором — прежний ПКМ
		if _OptSys.am_building_goal and foe is Building and _is_enemy_target(foe):
			var dest_b: Vector3 = _am_goal_dest(foe as Building)
			if _squad_cmd().attack_move(self, dest_b, false) > 0:
				_squad_cmd().set_group_goal(self, foe as Building)
				_flash_attack_move(dest_b)
				_flash_destination(selected_units, dest_b, false)
				_order_marker(4)
			return true
		if _is_enemy_target(foe):
			_handle_right_click(screen_pos, false)
			return true
	var hit := _screen_ray_hit(screen_pos, Constants.LAYER_GROUND)
	if not hit.has("position"):
		return true
	var pos: Vector3 = hit["position"]
	pos.y = 0.0
	if _cliff_denied(pos, screen_pos):
		return true
	if _squad_cmd().attack_move(self, pos, false) > 0:
		if _OptSys.click_feedback_defer:
			# Контуры, места и значок — следующим кадром (_process_timed): в
			# обработчике ввода остаются только разметка и регистрация [A]
			AudioManager.play_ui("click_base")
			_fb_wait = [pos, _sel_ver]
		else:
			_flash_attack_move(pos)
			_flash_destination(selected_units, pos, false)
			_order_marker(4)
	return true

## Точка [A] по постройке: центр группы встаёт так, чтобы её ПЕРЕДНИЙ край
## остановился в AM_GOAL_STANDOFF м от стены на стороне армии. Сетка блоков
## переносит форму группы вокруг медианы (_issue_group_grid_move), поэтому вынос
## переднего края от медианы берётся по нынешним местам бойцов
const AM_GOAL_STANDOFF := 7.0
func _am_goal_dest(b: Building) -> Vector3:
	var bp: Vector3 = b.global_position
	var xs: Array = []
	var zs: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			xs.append((u as Unit).global_position.x)
			zs.append((u as Unit).global_position.z)
	if xs.is_empty():
		return Vector3(bp.x, 0.0, bp.z)
	xs.sort(); zs.sort()
	var c := Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))
	var dir := Vector3(bp.x - c.x, 0.0, bp.z - c.z)
	var dist: float = dir.length()
	if dist < 0.5:
		return Vector3(bp.x, 0.0, bp.z)
	dir /= dist
	var front := 0.0
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			var p: Vector3 = (u as Unit).global_position
			front = maxf(front, (p.x - c.x) * dir.x + (p.z - c.z) * dir.z)
	var half: float = maxf(b.build_size.x, b.build_size.z) * 0.5
	var back: float = half + AM_GOAL_STANDOFF + front
	# Армия уже ближе, чем её точка, — идёт к стене с места, а не пятится
	back = minf(back, dist)
	return Vector3(bp.x - dir.x * back, 0.0, bp.z - dir.z * back)

## ── ОТКЛИК ПРИКАЗА [A] (ТЗ 04.11.2026, п. 1) ──────────────────────────────
## Звук подтверждения — свой («клинки», order_attack_move_go), а не тот же
## глухой удар, что у взвода режима клавишей: игрок слышит, что приказ УШЁЛ.
## Маркер — жёлтый контур вокруг мест армии, сжимающийся к ним, и скрещённые
## мечи в центре масс (FormationPreview.flash_attack). Точки — места бойцов
## по только что отданному приказу (post_pos), центр — их медиана
## Отряды последнего клика [A], чья разметка ещё дописывается очередью клика
## (order_batch): в миг клика slots у части отрядов СТАРЫЕ (где стоят), и
## контур вставал вокруг армии, а не у цели. Пока очередь не пуста, контуры
## перечитываются каждый кадр и ещё раз — когда она опустела
var _am_flash_sids: Array = []
var _am_flash_pos: Vector3 = Vector3.ZERO

## Отложенная обратная связь клика [A] (click_feedback_defer): [точка, версия
## выделения]. Выделение сменилось до кадра — рисовать нечего
var _fb_wait: Array = []
func _fb_flush() -> void:
	var fw: Array = _fb_wait
	_fb_wait = []
	if int(fw[1]) != _sel_ver:
		return
	if selected_units.is_empty():
		return
	var pos: Vector3 = fw[0]
	_flash_attack_move(pos, false)
	# Места отрядов, ждущих раздачи, рисует очередь (flash_after_queue)
	if _flash_wait.is_empty():
		_flash_destination(selected_units.filter(func(x): return is_instance_valid(x)), pos, false)
	_order_marker(4)

func _flash_attack_move(pos: Vector3, click_snd: bool = true) -> void:
	# Звук — базовый щелчок клика, а не «клинки»; маркер — контур разметки
	# КАЖДОГО отряда и красные сабли в точке клика (письмо 17.11.2026)
	if click_snd:
		AudioManager.play_ui("click_base")
	if _fp == null or camera == null:
		return
	_am_flash_pos = pos
	_am_flash_sids = selected_squad_ids()
	var g0: Array = _am_flash_groups()
	_fp.flash_attack(g0, pos, camera, _am_flash_courses)

func _am_flash_refresh() -> void:
	if _fp != null and is_instance_valid(_fp):
		var g1: Array = _am_flash_groups()
		_fp.set_attack_groups(g1, _am_flash_courses)

## Курсы разметки отрядов последнего _am_flash_groups (параллельный массив)
var _am_flash_courses: Array = []

func _am_flash_groups() -> Array:
	var groups: Array = []
	_am_flash_courses = []
	for sid in _am_flash_sids:
		var sqv: Variant = GameManager.squads.get(sid)
		if sqv == null:
			continue
		var sl: Array = (sqv as Dictionary).get("slots", []) as Array
		if not sl.is_empty():
			groups.append(sl)
			_am_flash_courses.append((sqv as Dictionary).get("course", Vector3.ZERO))
	if groups.is_empty():
		var pts: Array = []
		for u in selected_units:
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				pts.append(_order_point_of(u))
		if not pts.is_empty():
			groups.append(pts)
	return groups

## Центр масс точек по XZ (среднее): заказ — «центр масс армии»; медиана
## тянулась к густой первой линии копейщиков, и мечи вставали на фронте
func _median_xz(pts: Array) -> Vector3:
	var c := Vector3.ZERO
	for p in pts:
		c += p as Vector3
	c /= float(maxi(pts.size(), 1))
	c.y = 0.0
	return c

## ── ВРАГ ЛИ СТОРОНА (ТЗ 10.12.2026, п. 5) ──────────────────────────────────
## «Чужой» и «враг» — разное: союзник лобби (Constants.allied) не свой, но и не
## цель. Все проверки «цель ли это для удара/курсора меча» идут через эту
## функцию; без союзов (alliances_on = false) она в точности прежнее
## `faction != ctl_fac`
func _foe_fac(f: int) -> bool:
	return f != ctl_fac and not Constants.allied(ctl_fac, f)

## Союзник (не своя сторона, но в союзе) — над ним палец, приказ — марш
func _ally_target(t) -> bool:
	if t == null or not is_instance_valid(t) or not Constants.alliances_on:
		return false
	if t is Unit or t is Building:
		var f: int = int(t.faction)
		return f != ctl_fac and Constants.allied(ctl_fac, f)
	return false

## Живой вражеский боец или вражеская (не ничейная) постройка — законная цель ПКМ
func _is_enemy_target(t) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	if t is Unit:
		return _foe_fac((t as Unit).faction) and not (t as Unit).is_dead()
	if t is Building:
		var b := t as Building
		return _foe_fac(b.faction) and b.faction != Constants.FACTION_NEUTRAL and not b.is_dead()
	return false

## Жест ПКМ начат во взведённом [A] (разбирается при отпускании)
var _rmb_am: bool = false

## ── СТРОЙ ПО ЛИНИИ С БОЕМ (ТЗ 12.10.2026, второе письмо) ──────────────────
## Протяжка ПКМ во взведённом [A]: та же раскладка, что у обычной протяжки
## (_execute_line_formation — места, фронт, «никого не забыли»), и те же отряды
## переходят под командира Attack-Move с конечной точкой в середине линии.
## Возобновление марша после стычки идёт к местам разметки (_march_to_slots),
## то есть строй собирается там, где его нарисовали
func attack_move_line(line_start: Vector3, line_end: Vector3) -> int:
	if net_sink.is_valid():
		net_sink.call({"op": "amline", "a": line_start, "b": line_end})
		return selected_units.size()
	_purge_invalid()
	drop_castle_bound()
	if selected_units.is_empty():
		return 0
	_squad_cmd().prepare_attack_move(self)
	_execute_line_formation(line_start, line_end, true)
	var n: int = _squad_cmd().attack_move(self, (line_start + line_end) * 0.5, false, false)
	if n > 0:
		_flash_attack_move((line_start + line_end) * 0.5)
		_order_marker(4)
	return n

## ═══════════════════════════════════════════════════════════════════════════
## МАРШ ВЫДЕЛЕНИЯ В ТОЧКУ — ПУБЛИЧНЫЙ ВХОД (ТЗ 23.09.2026, Attack-Move)
## ═══════════════════════════════════════════════════════════════════════════
## Attack-Move обязан ходить ТЕМ ЖЕ способом, что и обычный ПКМ: та же сетка
## блоков, тот же перенос строя, та же проверка занятости точки. Заведи
## командиру свою раскладку — и отряд, отправленный по [A], встал бы иначе,
## чем тот же отряд, отправленный мышью, а игрок читал бы это как «игра
## по-разному понимает один и тот же клик»
func march_selection_to(center: Vector3, run: bool = false) -> void:
	_issue_formation_move(center, run)

## ПРИКАЗ ТОЧКОЙ МИРА (мини-карта, ТЗ 10.10.2026). ПКМ по мини-карте — марш,
## ПКМ или ЛКМ во взведённом [A] — Attack-Move. Возвращает true, если приказ
## ушёл хоть одному отряду. Режим [A] снимается здесь же, как и кликом по полю
func order_at_world(pos: Vector3, attack_move: bool) -> bool:
	if net_sink.is_valid():
		set_attack_move_armed(false)
		net_sink.call({"op": "world", "pos": pos, "am": attack_move or attack_move_armed})
		return not selected_units.is_empty()
	_purge_invalid()
	drop_castle_bound()
	if selected_units.is_empty():
		return false
	pos.y = 0.0
	_huh_if_unreachable(pos)
	if attack_move or attack_move_armed:
		set_attack_move_armed(false)
		if _squad_cmd().attack_move(self, pos, false) > 0:
			_flash_attack_move(pos)
			_order_marker(4)
			return true
		return false
	if _squad_commander != null and is_instance_valid(_squad_commander):
		_squad_commander.call("_cancel_for_selection", self)
	_issue_formation_move(pos, false)
	return true

# ═════════════════════════════════════════════════════════════════════════════
# СЕТКА ОТРЯДОВ: НЕСКОЛЬКО БЛОКОВ НЕ СВАЛИВАЮТСЯ В ОДНУ КУЧУ
#
# Жалоба владельца: выделяешь 2-5 отрядов, кликаешь в точку — и они лезут все в
# одно место. Так и было: приказ уводил ВСЁ выделение одним «кирпичом»
# (_issue_march_keeping_shape переносит общий центр масс), то есть форма группы
# бралась ИЗ ТОГО, КАК ОТРЯДЫ СТОЯЛИ ДО ПРИКАЗА. Стояли они друг на друге —
# придут друг на друга; шли из боя вперемешку — так и встанут.
#
# Теперь точка клика — это ЦЕНТР ГРУППЫ, а отряды раскладываются по ячейкам
# сетки, каждый СО СВОИМ строем внутри (внутренняя форма переносится как есть,
# см. _issue_march_keeping_shape):
#   • 1-2 отряда  — в один ряд: два блока встают бок о бок;
#   • 3-4 отряда  — ряд из трёх (центральный ровно в точке клика, соседи слева
#                   и справа), четвёртый уходит во второй ряд, назад;
#   • 5 и больше  — прямоугольник ceil(√n) в ширину: 3×2, 3×3 и так далее.
# Ряды центрируются каждый по себе, поэтому неполный последний ряд стоит
# посередине, а не прижимается к флангу.
# ═════════════════════════════════════════════════════════════════════════════

## Просвет между соседними блоками отрядов, метры.
##
## ИСТОРИЯ РУЧКИ: 3.0 → 1.0 (заказ «плотнее, группа расползается»)
## → снова вверх по новому заказу владельца: «выделить 2-3 отряда и
## отправить в точку — целевые точки накладываются, отряды наезжают
## друг на друга и дёргаются на месте».
##
## МЕТР БЫЛ МЕНЬШЕ, ЧЕМ ХОЧЕТ САМА ФИЗИКА. Бойцы РАЗНЫХ отрядов
## держатся шире своих — разбор наложения разводит их в Unit.SEP_CROSS_SQUAD
## раз сильнее (см. ArmyCore.BatchSeparation). Ставь блоки ближе, чем это
## расстояние, — и крайние шеренги соседних отрядов оказываются внутри
## чужого личного круга: каждый честно идёт в свою точку разметки, а
## расталкивание тут же выталкивает его обратно. Это и есть «дёргаются
## на месте» — цикл «сжатие → выталкивание», тот же самый, что ловился
## у заслона ИИ (см. EnemyAI._screen_step).
##
## ПОЭТОМУ ПРОСВЕТ ВЫВОДИТСЯ, А НЕ СТОИТ ЧИСЛОМ: он равен тому
## расстоянию, на котором чужие бойцы всё равно встанут сами, с небольшим
## запасом на шеренгу с каждой стороны. Правка баланса или плотности
## строя доедет сюда сама — точно так же, как шаг заслона у ИИ
const GROUP_CELL_GAP := Unit.SEP_CROSS_SQUAD * Unit.SEP_MIN_DIST + 2.0

## Потолок габарита ячейки, метры (см. разбор у cell_w). Двадцать метров — это
## заведомо больше любого компактного отряда и заведомо меньше растянутой в
## нитку колонны, из-за которой сетка и разъезжалась
const GROUP_CELL_MAX := 20.0
## Ниже этого разброса центров отрядов офсетов у группы нет (все в одной
## точке) — раскладываем сеткой; иначе блок переносится как есть
const GROUP_SHAPE_MIN_SPREAD := 3.0
## Стендам: сколько групповых приказов ушло блоком
var group_block_orders: int = 0

## Насколько отряды считаются стоящими НА ОДНОЙ ГЛУБИНЕ при раздаче ячеек.
## Больше обычного разброса центров масс у выровненной группы и заметно меньше
## расстояния между настоящими эшелонами
const GROUP_DEPTH_EPS := 6.0

## Сколько блоков в ряду сетки. 3 для трёх-четырёх отрядов — это прямое
## требование задания («центральный в точку клика, остальные слева, справа и
## сзади»), а не общая формула: при ceil(√4) = 2 четыре отряда встали бы
## квадратом 2×2, и НИ ОДИН не оказался бы в точке клика
func _group_grid_cols(n: int) -> int:
	if n <= 2:
		return maxi(n, 1)
	if n <= 4:
		return 3
	return int(ceil(sqrt(float(n))))

## Габарит отряда в системе координат марша: [ширина поперёк курса, глубина вдоль].
## Меряется по РЕАЛЬНЫМ позициям бойцов, а не по их числу: отряд, растянутый
## игроком в длинную шеренгу, и он же, сбитый в квадрат, требуют разного места
func _squad_extent(men: Array, course: Vector3, across: Vector3) -> Vector2:
	if men.is_empty():
		return Vector2.ZERO
	var min_a := INF; var max_a := -INF
	var min_c := INF; var max_c := -INF
	for u in men:
		var uu := u as Unit
		var p: Vector3 = uu.position if (uu != null and uu._local_xform) else (u as Node3D).global_position
		var a: float = p.dot(across)
		var c: float = p.dot(course)
		min_a = minf(min_a, a); max_a = maxf(max_a, a)
		min_c = minf(min_c, c); max_c = maxf(max_c, c)
	return Vector2(max_a - min_a, max_c - min_c)

## Расставить выделенные отряды сеткой вокруг точки клика.
## false — отрядов меньше двух, и раскладывать нечего: приказ отрабатывает
## прежним путём (перенос общего строя)
func _issue_group_grid_move(movable: Array, center: Vector3, run: bool) -> bool:
	var blocks := _split_into_blocks(movable)
	# Блок с sid = 0 — это бойцы вне реестра отрядов (одиночки, рабочие).
	# Сеткой их не строим: у них нет ни своего строя, ни курса
	var _gm_t0: int = Time.get_ticks_usec()
	var _gm_t: int = Time.get_ticks_usec() if _OptSys.sys_meter else 0
	var squads: Array = []
	for b in blocks:
		var arr: Array = b
		if arr.is_empty():
			continue
		var sid: int = (arr[0] as Unit).squad_id if arr[0] is Unit else 0
		if sid > 0:
			squads.append(arr)
	if squads.size() < 2:
		return false
	# ── ОДИНОЧКИ ИЗ ВЫДЕЛЕНИЯ НЕ ПРОПАДАЮТ ─────────────────────────────────
	# Блоки с sid = 0 (рабочие, бойцы вне реестра отрядов) сеткой не строятся —
	# у них нет ни своего строя, ни курса. Но приказ они получить ОБЯЗАНЫ:
	# раньше их просто отбрасывал фильтр выше, а функция возвращала «приказ
	# отдан», и вызывающий уходил, никого больше не спросив
	var loose: Array = []
	for b2 in blocks:
		var arr2: Array = b2
		if arr2.is_empty():
			continue
		var sid2: int = (arr2[0] as Unit).squad_id if arr2[0] is Unit else 0
		if sid2 <= 0:
			loose.append_array(arr2)

	# ── ГРУППА ИДЁТ ЕДИНЫМ БЛОКОМ: ОФСЕТЫ ОТРЯДОВ СОХРАНЯЮТСЯ (ТЗ 14.09.2026, п. 7)
	# Прежняя сетка ceil(√n) заново раскладывала отряды у точки клика: армия
	# из 18 отрядов, стоявшая в своём порядке (скриншот 7), у брода получала
	# другой порядок и ломала строй (скриншот 8). Теперь: центр группы —
	# медиана центров отрядов, точка клика — куда идёт ЭТОТ центр, каждый
	# отряд получает свою ячейку = клик + (свой центр − центр группы). Курс
	# один на всех (иначе фланги приходят веером); полосы брода раздаются
	# от центра группы со сжатием в ширину переправы (squad_set_ford_lane).
	# Сетка (_group_grid_cols) осталась для вырожденного случая — когда
	# отряды стоят друг на друге и офсетов у них нет
	if _OptSys.sys_meter:
		var _g1: int = Time.get_ticks_usec(); _OptSys.sys_add("gm_split", _g1 - _gm_t); _gm_t = _g1
	var course := _group_course(movable, center)
	if course.length_squared() < 1e-6:
		course = Vector3.FORWARD
	var across := Vector3(-course.z, 0.0, course.x)

	var n: int = squads.size()
	var cents: Array = []
	for s in squads:
		var c: Vector3 = GameManager._centroid_of(s as Array)
		c.y = 0.0
		cents.append(c)
	# Центр группы — медиана центров отрядов (устойчива к застрявшему
	# в стороне отряду, как и центр самого отряда)
	var xs: Array = []
	var zs: Array = []
	for c0 in cents:
		xs.append((c0 as Vector3).x)
		zs.append((c0 as Vector3).z)
	xs.sort(); zs.sort()
	var gc := Vector3(float(xs[n / 2]), 0.0, float(zs[n / 2]))

	# ── СВОИ ДРУГ ДРУГУ НЕ ПОМЕХА ──────────────────────────────────────────
	# Отряды, которым раздают приказ ЭТИМ ЖЕ кликом, уже разведены своими
	# офсетами. Считать их занятыми местами значило бы развести их дважды
	# (см. GameManager.free_squad_spot)
	var same_order: Dictionary = {}
	for b3 in squads:
		var arr3: Array = b3
		if not arr3.is_empty() and arr3[0] is Unit:
			same_order[(arr3[0] as Unit).squad_id] = true

	# Вырождение: все центры в одной точке (свежие заказы на одной площадке,
	# отряды друг на друге) — офсетов нет, раскладываем сеткой как прежде
	var spread := 0.0
	for c1 in cents:
		spread = maxf(spread, Vector2((c1 as Vector3).x - gc.x, (c1 as Vector3).z - gc.z).length())
	var offsets: Array = []
	var aligned := false
	if spread < GROUP_SHAPE_MIN_SPREAD:
		var cols: int = mini(_group_grid_cols(n), n)
		var cell_w := 0.0
		var cell_d := 0.0
		for s1 in squads:
			var e := _squad_extent(s1 as Array, course, across)
			cell_w = maxf(cell_w, e.x)
			cell_d = maxf(cell_d, e.y)
		cell_w = minf(cell_w, GROUP_CELL_MAX) + GROUP_CELL_GAP
		cell_d = minf(cell_d, GROUP_CELL_MAX) + GROUP_CELL_GAP
		for i in range(n):
			var row: int = i / cols
			var col: int = i % cols
			var in_row: int = mini(cols, n - row * cols)
			var off_a: float = (float(col) - float(in_row - 1) * 0.5) * cell_w
			offsets.append(across * off_a - course * (float(row) * cell_d))
	else:
		for c2 in cents:
			offsets.append((c2 as Vector3) - gc)
		if _OptSys.group_line_align:
			var ga0: int = group_aligns
			offsets = _group_align(squads, offsets, course, across)
			aligned = group_aligns > ga0

	# ── ПОЛОСЫ БРОДА ОТ ЦЕНТРА ГРУППЫ ─────────────────────────────────────
	# Вся группа по Z ужимается в проходимую ширину брода (k ≤ 1), порядок
	# отрядов по Z сохраняется: колонна, а не куча в одной полосе
	var z_min := INF
	var z_max := -INF
	for s2 in squads:
		for u2 in (s2 as Array):
			var uz := u2 as Unit
			var pz: float = uz.position.z if (uz != null and uz._local_xform) else (u2 as Node3D).global_position.z
			z_min = minf(z_min, pz)
			z_max = maxf(z_max, pz)
	var usable: float = 2.0 * maxf(float(GameManager.main.FORD_HALF) - float(GameManager.main.FORD_LANE_MARGIN), 1.0) \
		if GameManager.main != null else 28.0
	var k: float = 1.0
	if z_max - z_min > usable:
		k = usable / (z_max - z_min)
	for i2 in range(n):
		var sid_i: int = ((squads[i2] as Array)[0] as Unit).squad_id
		GameManager.squad_set_ford_lane(sid_i, ((cents[i2] as Vector3).z - gc.z) * k, k)
	group_block_orders += 1

	if _OptSys.sys_meter:
		var _g2: int = Time.get_ticks_usec(); _OptSys.sys_add("gm_offs", _g2 - _gm_t); _gm_t = _g2
	# ── КОРОБКИ, А НЕ КАША (ТЗ 23.10.2026, п. 2; ручка perf_config.squad_boxes)
	# Офсеты центров переносили кашу после свалки как есть: центры отрядов
	# в 3-8 м друг от друга, у каждого бойца половина соседей чужие — и так
	# после каждого клика (зонд qa_tz1023/Probe G: 0.49-0.50 чужих соседей
	# на третьем клике). Теперь у отряда КОРОБКА — его строевая разметка,
	# повёрнутая на общий курс (_box_template), коробки раздвигаются без
	# наложения с сохранением взаимного порядка (_separate_boxes), каждый
	# отряд строится в своей коробке. Сохранённый строй группы Ctrl+N
	# (_group_saved_layout) задаёт офсеты сам
	var boxes: Array = []
	if _OptSys.squad_boxes:
		var saved: Dictionary = _group_saved_layout(squads, course, across)
		for i in range(n):
			var men_i: Array = squads[i] as Array
			var sid_b: int = (men_i[0] as Unit).squad_id
			boxes.append(_box_template(sid_b, men_i.size()))
			# Сохранённая схема — всем или никому: половина отрядов по схеме, половина
			# «как стоят» давала рваную линию (ТЗ 18.11.2026, письмо 12)
			if saved.has(sid_b) and (saved.size() == n or not _OptSys.group_line_align):
				offsets[i] = saved[sid_b]
		if _OptSys.sys_meter:
			var _g5: int = Time.get_ticks_usec(); _OptSys.sys_add("gb_tpl", _g5 - _gm_t); _gm_t = _g5
		# Габарит для раздвижки: развален — коробка; цел — его настоящий габарит
		# (он переносится как есть, и раздвигать надо то, что придёт)
		var exts: Array = []
		for i_b in range(n):
			var bx: Dictionary = boxes[i_b]
			var men_b: Array = squads[i_b] as Array
			if _box_broken(men_b, bx, course, across):
				bx["broken"] = true
				exts.append(bx["half"])
			else:
				bx["broken"] = false
				var e_b: Vector2 = _squad_extent(men_b, _ga_c0, Vector3(-_ga_c0.z, 0.0, _ga_c0.x)) if aligned else _squad_extent(men_b, course, across)
				exts.append(Vector2(e_b.x * 0.5 + UNIT_SPACING * 0.5, e_b.y * 0.5 + ROW_DEPTH * 0.5))
		if _OptSys.sys_meter:
			var _g6: int = Time.get_ticks_usec(); _OptSys.sys_add("gb_broken", _g6 - _gm_t); _gm_t = _g6
		# Схема группы Ctrl+N снята с настоящих позиций, где отряды не
		# накладывались: раздвигать её — ломать заданную игроком форму
		var shapes_lock: Dictionary = _group_saved_shapes(squads) if saved.size() == n else {}
		if shapes_lock.size() == n:
			group_shape_uses += 1
			for i_s in range(n):
				var sid_s: int = ((squads[i_s] as Array)[0] as Unit).squad_id
				var bs: Dictionary = shapes_lock[sid_s]
				boxes[i_s] = {"pts": bs["pts"], "per_row": bs["per_row"],
					"half": (boxes[i_s] as Dictionary)["half"], "broken": true}
		else:
			# Выровненная схема — это строй, который игра сама и построила (эшелоны в 3.5 м):
			# с полным зазором коробок второй эшелон считался наложением и ломал линию
			offsets = _separate_boxes(offsets, exts, course, across, saved.is_empty(),
				GROUP_ALIGNED_GAP if aligned else BOX_GAP)
	if _OptSys.sys_meter:
		var _g3: int = Time.get_ticks_usec(); _OptSys.sys_add("gm_boxes", _g3 - _gm_t); _gm_t = _g3
	_ob_note_setup(_gm_t0)
	for i in range(n):
		var cell_centre: Vector3 = center + (offsets[i] as Vector3)
		# Целый строй (габарит бойцов не шире коробки) переносится как есть —
		# прежним путём, с тем же разбором путей; в коробку заново строится
		# только РАЗВАЛЕННЫЙ (после свалки). Перестраивать целый строй
		# незачем, а смена раскладки уводила крайнюю шеренгу на чужой торец
		# лесной стены (qa_forest_wall_navigation C3: отрыв 52 с)
		if not boxes.is_empty() and bool((boxes[i] as Dictionary).get("broken", false)):
			_issue_box_move(squads[i] as Array, cell_centre, course, boxes[i] as Dictionary, run, same_order)
			continue
		# Внутренний строй отряда переносится как есть; курс — общий на группу,
		# иначе фланговые блоки пришли бы веером (см. course_override)
		_issue_march_keeping_shape(squads[i] as Array, cell_centre, false, run,
			course, same_order)
	if _OptSys.sys_meter:
		var _g4: int = Time.get_ticks_usec(); _OptSys.sys_add("gm_issue", _g4 - _gm_t); _gm_t = _g4
	var rows_n: int = int(ceil(float(n) / float(maxi(_group_grid_cols(n), 1))))
	var cell_d_loose: float = GROUP_CELL_MAX + GROUP_CELL_GAP
	# Одиночки — своей ячейкой позади блока: строя у них нет, но приказ есть
	if not loose.is_empty():
		_issue_march_keeping_shape(loose,
			center - course * (float(rows_n) * cell_d_loose), false, run, course, same_order)
	return true

# ═════════════════════════════════════════════════════════════════════════════
# КОРОБКА ОТРЯДА (ТЗ 23.10.2026, п. 2-3)
#
# Коробка — строевая разметка отряда в его собственных осях (x — поперёк
# курса, y — вдоль, вперёд положительно), от передней шеренги к задней.
# Источник — последняя разметка отряда (squad_set_formation): форма, которую
# игрок ему задал протяжкой или кликом. Нет разметки или она меньше состава —
# блок по штатной ширине найма. Каша после свалки коробку не портит: она
# берётся из разметки, а не из того, где бойцы стоят сейчас
# ═════════════════════════════════════════════════════════════════════════════
## Просвет между коробками соседних отрядов, м: шире своего строевого шага —
## чужих расталкивание держит в SEP_CROSS_SQUAD раз дальше своих
const BOX_GAP := 1.6
## Проходов раздвижки коробок (обычно хватает 3-6: выход, когда наложений нет)
const BOX_PASSES := 48

func _box_template(sid: int, n: int) -> Dictionary:
	var pts: Array = []
	# Широкий фронт рода отряда (ТЗ 11.11.2026)
	var ks: float = _UCfg.formation_spacing_mult(GameManager.squad_type(sid))
	var sqv: Variant = GameManager.squads.get(sid)
	if sqv != null and n > 0:
		var sq: Dictionary = sqv
		var slots: Array = sq.get("slots", [])
		var oc: Vector3 = sq.get("course", Vector3.ZERO)
		oc.y = 0.0
		if slots.size() >= n and oc.length_squared() > 1e-6:
			oc = oc.normalized()
			var oa := Vector3(-oc.z, 0.0, oc.x)
			var loc: Array = []
			for s in slots:
				var sp: Vector3 = s
				loc.append(Vector2(sp.dot(oa), sp.dot(oc)))
			loc.sort_custom(func(p, q):
				if absf((p as Vector2).y - (q as Vector2).y) > ROW_DEPTH * 0.4:
					return (p as Vector2).y > (q as Vector2).y
				return (p as Vector2).x < (q as Vector2).x)
			pts = loc.slice(0, n)
			# Разметка, расползшаяся шире разумного (старый приказ «колбасой»),
			# коробкой не годится — блок по штату
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for p in pts:
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
			var lim: float = maxf(float(n) * UNIT_SPACING * ks * 1.2, 6.0)
			if hi.x - lo.x > lim or hi.y - lo.y > lim:
				pts = []
	if pts.is_empty() and n > 0:
		var cols: int = _staff_cols(sid, n)
		for i in range(n):
			var r: int = i / cols
			var in_row: int = mini(cols, n - r * cols)
			pts.append(Vector2((float(i % cols) - float(in_row - 1) * 0.5) * UNIT_SPACING * ks,
				-float(r) * ROW_DEPTH * ks))
	# Центр коробки — середина её габарита
	var lo2 := Vector2(INF, INF)
	var hi2 := Vector2(-INF, -INF)
	for p2 in pts:
		lo2 = Vector2(minf(lo2.x, p2.x), minf(lo2.y, p2.y))
		hi2 = Vector2(maxf(hi2.x, p2.x), maxf(hi2.y, p2.y))
	var mid: Vector2 = (lo2 + hi2) * 0.5 if not pts.is_empty() else Vector2.ZERO
	var out: Array = []
	for p3 in pts:
		out.append((p3 as Vector2) - mid)
	var per_row := 0
	if not out.is_empty():
		var y0: float = (out[0] as Vector2).y
		for p4 in out:
			if absf((p4 as Vector2).y - y0) <= ROW_DEPTH * 0.4:
				per_row += 1
	var half := Vector2.ZERO
	if not pts.is_empty():
		half = (hi2 - lo2) * 0.5 + Vector2(UNIT_SPACING, ROW_DEPTH) * 0.5
	return {"pts": out, "half": half, "per_row": maxi(per_row, 1)}

## Строй развален: бойцы занимают заметно больше места, чем их коробка (по
## любой оси, в осях нового курса). Целый строй стоит в своём габарите с
## запасом на шаг; после свалки отряд расползается на метры
const BOX_BROKEN_SLACK := 1.35
func _box_broken(men: Array, box: Dictionary, course: Vector3, across: Vector3) -> bool:
	var half: Vector2 = box["half"]
	var e: Vector2 = _squad_extent(men, course, across)
	var need_a: float = maxf(half.x, half.y) * 2.0
	var need_c: float = need_a
	# Отряд могли развернуть: сравниваем с большей стороной коробки по обеим осям
	return e.x > need_a * BOX_BROKEN_SLACK + 1.0 or e.y > need_c * BOX_BROKEN_SLACK + 1.0

## Где нанимается род (штатная ширина — из TRAINING этой постройки)
const _STAFF_BLD := {"archer": "archery", "horseman": "stable", "catapult": "siege_workshop"}

## Штатная ширина строя отряда (конфиг найма); нет записи — квадрат
func _staff_cols(sid: int, n: int) -> int:
	var kind: String = GameManager.squad_type(sid)
	var bld: String = String(_STAFF_BLD.get(kind, "barracks"))
	var cfg: Dictionary = _UCfg.train_cfg(bld, kind)
	var cols: int = int(cfg.get("cols", 0))
	if cols <= 0:
		cols = int(ceil(sqrt(float(n))))
	return _SqFormSM.brick_cols(n, clampi(cols, 1, maxi(n, 1)))

## Раздвинуть коробки (полуразмеры halfs в осях across/course) без наложения.
## Порядок отрядов по обеим осям сохраняется: толкаем по оси меньшего
## проникновения, в сторону, где сосед уже стоит. Общий центр не уезжает
func _separate_boxes(offsets: Array, halfs: Array, course: Vector3, across: Vector3,
		prefer_across: bool = true, gap: float = BOX_GAP) -> Array:
	var n: int = offsets.size()
	var a := PackedFloat32Array()
	var c := PackedFloat32Array()
	a.resize(n); c.resize(n)
	var ma := 0.0
	var mc := 0.0
	for i in range(n):
		a[i] = (offsets[i] as Vector3).dot(across)
		c[i] = (offsets[i] as Vector3).dot(course)
		ma += a[i]; mc += c[i]
	ma /= float(maxi(n, 1)); mc /= float(maxi(n, 1))
	# Полуразмеры — плоскими массивами (ТЗ 14.11.2026, order_batch): чтение
	# Vector2 из Array во внутреннем цикле пар (48 проходов × n²/2) стоило
	# основную долю кадра клика на 40+ отрядах; числа и порядок — те же
	var hxs := PackedFloat32Array()
	var hys := PackedFloat32Array()
	hxs.resize(n); hys.resize(n)
	for i in range(n):
		hxs[i] = (halfs[i] as Vector2).x
		hys[i] = (halfs[i] as Vector2).y
	# Тот же цикл в ядре (ArmyCore.SeparateBoxes, бит в бит): n² пар × 48
	# проходов на 86 отрядах — десятки мс GDScript в кадре клика
	var passes: int = BOX_PASSES
	if _OptSys.order_batch and GameManager.army != null and n > 1:
		var r: PackedFloat32Array = GameManager.army._c.SeparateBoxes(a, c, hxs, hys, BOX_PASSES, gap, prefer_across)
		a = r.slice(0, n)
		c = r.slice(n)
		passes = 0
	for _p in range(passes):
		var moved := false
		for i in range(n):
			var hix: float = hxs[i]
			var hiy: float = hys[i]
			for j in range(i + 1, n):
				var dx: float = a[j] - a[i]
				var dy: float = c[j] - c[i]
				var nx: float = hix + hxs[j] + gap
				var ny: float = hiy + hys[j] + gap
				if absf(dx) >= nx or absf(dy) >= ny:
					continue
				var px: float = nx - absf(dx)
				var py: float = ny - absf(dy)
				# Поперёк курса — дешевле: группа встаёт линией, а не колонной
				var go_x: bool = px <= py * (1.6 if prefer_across else 1.0)
				if go_x:
					var sx: float = signf(dx) if absf(dx) > 0.01 else (1.0 if j > i else -1.0)
					a[i] -= sx * px * 0.5
					a[j] += sx * px * 0.5
				else:
					var sy: float = signf(dy) if absf(dy) > 0.01 else -1.0
					c[i] -= sy * py * 0.5
					c[j] += sy * py * 0.5
				moved = true
		if not moved:
			break
	var na := 0.0
	var nc := 0.0
	for i in range(n):
		na += a[i]; nc += c[i]
	na = na / float(maxi(n, 1)) - ma
	nc = nc / float(maxi(n, 1)) - mc
	var out: Array = []
	for i in range(n):
		out.append(across * (a[i] - na) + course * (c[i] - nc))
	return out

# ═════════════════════════════════════════════════════════════════════════════
# ОЧЕРЕДЬ РАЗДАЧИ ПРИКАЗА ДВИЖЕНИЯ ПО ОТРЯДАМ (ТЗ 14.11.2026, order_batch)
#
# Приказ движения группе 1290 бойцов стоил ОДИН кадр в 270-330 мс (зонд
# qa_lair_assault mode=clk): command_move на бойца ~180 мкс (маршрут, посадка
# на сушу, скан билета прохода, бухгалтерия). Отряд целиком раздаётся в кадр
# (строй не рвётся), пока кадр укладывается в order_batch_ms; остальные отряды
# ждут в очереди и раздаются в следующие кадры тем же бюджетом. Точки отряда
# считаются в момент раздачи — тем же кодом, теми же аргументами. Боец,
# получивший за это время НОВЫЙ приказ игрока (Unit.player_gen), из отложенного
# выпадает; новый приказ тому же отряду вычёркивает его прежнюю запись
# ═════════════════════════════════════════════════════════════════════════════
var _order_q: Array = []        # [sid, Callable(men), men, gens]
## Отложенная вспышка мест приказа (flash_after_queue): [movable, center, run]
var _flash_wait: Array = []
var _ob_frame: int = -1
var _ob_spent: int = 0
var _ob_running: bool = false
## Стендам: бойцов, чей приказ ушёл в очередь, и записей, раздано из очереди
var order_q_deferred: int = 0
var order_q_drained: int = 0

func _ob_sid(men: Array) -> int:
	for m in men:
		if is_instance_valid(m) and m is Unit and (m as Unit).squad_id > 0:
			return (m as Unit).squad_id
	return 0

## true — приказ отряду отложен (или уже исполнен здесь же под часами); false —
## исполнять как обычно (ручка выключена или вызов из самой очереди)
func _ob_hold(men: Array, fn: Callable) -> bool:
	if not _OptSys.order_batch or _ob_running:
		return false
	var sid: int = _ob_sid(men)
	if sid > 0 and not _order_q.is_empty():
		for i in range(_order_q.size() - 1, -1, -1):
			if int((_order_q[i] as Array)[0]) == sid:
				_order_q.remove_at(i)
	var f: int = Engine.get_process_frames()
	if f != _ob_frame:
		_ob_frame = f
		_ob_spent = 0
	if _order_q.is_empty() and float(_ob_spent) < _ob_lim():
		# Малый клик (меньше order_batch_min_men бойцов) раздаётся сразу и
		# целиком, как до order_batch_split: приказ одному отряду не режется
		# на два кадра (qa_squad 5 читает move_target в кадре клика)
		_ob_nosplit = selected_units.size() < _OptSys.order_batch_min_men
		_ob_run(fn, men)
		_ob_nosplit = false
		return true
	var gens := PackedInt32Array()
	for m in men:
		gens.append((m as Unit).order_stamp() if is_instance_valid(m) and m is Unit else -1)
	_order_q.append([sid, fn, men.duplicate(), gens])
	order_q_deferred += men.size()
	return true

## Разметка группы (коробки, раздвижка, полосы брода) уже съела часть кадра
## клика — она идёт в счёт бюджета раздачи: тяжёлый клик раздаёт отряды со
## следующего кадра, а не добавляет к своей разметке ещё и бойцов
func _ob_note_setup(t0: int) -> void:
	if not _OptSys.order_batch or _ob_running:
		return
	var f: int = Engine.get_process_frames()
	if f != _ob_frame:
		_ob_frame = f
		_ob_spent = 0
	_ob_spent += Time.get_ticks_usec() - t0

## ── ОТРЯД РАЗДАЁТСЯ ПО БЮДЖЕТУ КАДРА, А НЕ ЦЕЛИКОМ (партия .exe 30.11.2026,
## ручка order_batch_split) ── Запись очереди — отряд; у брода приказ бойцу
## стоит 0.15-0.2 мс (две ноги дороги, разнос, посадка точки), отряд — 6-7 мс
## в среднем и до 15-18 мс, и так 40 кадров подряд после клика армией. Бойцы
## записи получают приказ, пока есть бюджет кадра; остаток уходит в ГОЛОВУ
## очереди и продолжается следующим кадром (разрыв внутри отряда — 1-3 кадра,
## меньше нарезки тика). fn_u(боец, номер) — приказ одному бойцу
const OB_MIN_CHUNK := 6
## Бюджет раздачи кадра, мкс
func _ob_lim() -> float:
	return (_OptSys.order_batch_split_ms if _OptSys.order_batch_split else _OptSys.order_batch_ms) * 1000.0
var _ob_t0: int = 0
var _ob_nosplit: bool = false
var order_q_splits: int = 0
func _ob_each(sid: int, men: Array, fn_u: Callable, i0: int = 0,
		stamps: PackedInt32Array = PackedInt32Array()) -> void:
	var n: int = men.size()
	var split: bool = _OptSys.order_batch_split and _ob_running and sid > 0 and not _ob_nosplit
	var lim: float = _ob_lim()
	var done := 0
	# Гарантия хода — только первой записи кадра; после другой работы кадра
	# остаток бюджета может быть нулевым, и тогда запись ждёт целиком
	var min_n: int = OB_MIN_CHUNK if _ob_spent <= 0 else 0
	for i in range(i0, n):
		if split and done >= min_n \
				and float(_ob_spent + Time.get_ticks_usec() - _ob_t0) >= lim:
			var st := PackedInt32Array()
			st.resize(n)
			var rest: Array = []
			var gens := PackedInt32Array()
			for j in range(i, n):
				var r = men[j]
				var g: int = -1
				if is_instance_valid(r) and r is Unit:
					g = (r as Unit).order_stamp()
					rest.append(r)
					gens.append(g)
				st[j] = g
			if not rest.is_empty():
				_order_q.push_front([sid, func(_m: Array) -> void: _ob_each(sid, men, fn_u, i, st), rest, gens])
				order_q_splits += 1
			return
		var raw = men[i]
		if not stamps.is_empty():
			# Продолжение: боец мог пасть или получить новый приказ (правило 5)
			if not is_instance_valid(raw):
				continue
			var uu := raw as Unit
			if uu == null or uu.is_dead() or uu.order_stamp() != stamps[i]:
				continue
		fn_u.call(raw, i)
		done += 1

func _ob_run(fn: Callable, men: Array) -> void:
	var t0: int = Time.get_ticks_usec()
	_ob_t0 = t0
	_ob_running = true
	fn.call(men)
	_ob_running = false
	_ob_spent += Time.get_ticks_usec() - t0

## Раздать очередь бюджетом кадра (из _process): первая запись кадра — всегда
func _ob_drain() -> void:
	var f: int = Engine.get_process_frames()
	if f != _ob_frame:
		_ob_frame = f
		_ob_spent = 0
	var lim_d: float = _ob_lim()
	# Новый отряд (разметка ~1-2 мс до первого бойца) не начинаем на остатке
	# бюджета — иначе кадр выходит за бюджет на всю разметку
	if _OptSys.order_batch_split:
		lim_d *= 0.6
	while not _order_q.is_empty():
		if _ob_spent > 0 and float(_ob_spent) >= lim_d:
			return
		var e: Array = _order_q.pop_front()
		var men: Array = e[2]
		var gens: PackedInt32Array = e[3]
		var live: Array = []
		for i in range(men.size()):
			var raw = men[i]
			if not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u == null or u.is_dead() or u.order_stamp() != gens[i]:
				continue
			live.append(u)
		if live.is_empty():
			continue
		_ob_run(e[1] as Callable, live)
		order_q_drained += 1
		# Отложенный марш лёг — командир [A] берёт точку отряда по его постам
		# (остаток отряда ещё в очереди — order_batch_split — ждём его)
		if int(e[0]) > 0 and _squad_commander != null and is_instance_valid(_squad_commander) \
				and not (_OptSys.order_batch_split and order_pending(int(e[0]))):
			_squad_commander.call("am_order_landed", int(e[0]))
	if not _flash_wait.is_empty():
		var fw: Array = _flash_wait
		_flash_wait = []
		var fm: Array = []
		for x in (fw[0] as Array):
			if is_instance_valid(x):
				fm.append(x)
		_flash_destination(fm, fw[1], fw[2])

## Идёт ли раздача приказа (очередь не пуста) — HUD на это время не пересчитывает панель
func orders_pending() -> bool:
	return not _order_q.is_empty()

## Ждёт ли приказ отряда в очереди раздачи
func order_pending(sid: int) -> bool:
	for e in _order_q:
		if int((e as Array)[0]) == sid:
			return true
	return false

## Стендам и командам: раздать всё отложенное сейчас (без бюджета)
func order_queue_flush() -> void:
	while not _order_q.is_empty():
		_ob_spent = 0
		_ob_frame = Engine.get_process_frames()
		_ob_drain()

## Отряд строится в своей коробке в точке centre: передняя шеренга бойцов —
## на переднюю шеренгу коробки, внутри шеренги — по порядку поперёк курса
## (пересечений путей внутри отряда почти нет)
var box_orders: int = 0
func _issue_box_move(men: Array, centre: Vector3, course: Vector3, box: Dictionary,
		run: bool, ignore: Dictionary) -> void:
	if _ob_hold(men, func(m: Array): _issue_box_move(m, centre, course, box, run, ignore)):
		return
	var my_sid: int = 0
	for u0 in men:
		if u0 is Unit and (u0 as Unit).squad_id > 0:
			my_sid = (u0 as Unit).squad_id
			break
	if my_sid > 0:
		centre = GameManager.free_squad_spot(my_sid, centre, ignore)
	course.y = 0.0
	course = course.normalized() if course.length_squared() > 1e-6 else Vector3.FORWARD
	var across := Vector3(-course.z, 0.0, course.x)
	var pts: Array = box["pts"]
	# Строй целиком на своём берегу (order_bank_fit): габарит — по местам коробки
	if _OptSys.order_bank_fit and not pts.is_empty():
		var bhw: float = 0.0
		var bhd: float = 0.0
		for bp in pts:
			bhw = maxf(bhw, absf((bp as Vector2).x))
			bhd = maxf(bhd, absf((bp as Vector2).y))
		centre = GameManager.squad_bank_fit(centre, course, bhw, bhd)
	var per_row: int = int(box["per_row"])
	var ordered: Array = men.duplicate()
	ordered.sort_custom(func(p, q):
		return (p as Node3D).global_position.dot(course) > (q as Node3D).global_position.dot(course))
	# Шеренги бойцов по порядку глубины, внутри — поперёк курса
	var rows_men: Array = []
	var k := 0
	while k < ordered.size():
		var row: Array = ordered.slice(k, mini(k + per_row, ordered.size()))
		row.sort_custom(func(p, q):
			return (p as Node3D).global_position.dot(across) < (q as Node3D).global_position.dot(across))
		rows_men.append_array(row)
		k += per_row
	var slots: Array = []
	if _OptSys.order_batch_split and _ob_running and my_sid > 0:
		# Места и разметка — сразу, приказы бойцам — по бюджету кадра (_ob_each)
		for i in range(rows_men.size()):
			var p_s: Vector2 = pts[mini(i, pts.size() - 1)]
			slots.append(GameManager.land_target(centre + across * p_s.x + course * p_s.y))
			(rows_men[i] as Unit).formation_row = i / per_row
		_remember_formation(rows_men, slots, course, false)
		box_orders += 1
		_ob_each(my_sid, rows_men, func(ub, ib: int) -> void:
			Unit.order_landed = true      # точка уже с суши (order_batch)
			(ub as Unit).command_move(slots[ib], false, course, false, true, run)
			Unit.order_landed = false)
		return
	Unit.order_landed = true      # точка уже с суши (order_batch)
	for i in range(rows_men.size()):
		var u: Unit = rows_men[i]
		var p: Vector2 = pts[mini(i, pts.size() - 1)]
		var slot: Vector3 = centre + across * p.x + course * p.y
		slot = GameManager.land_target(slot)
		slots.append(slot)
		u.formation_row = i / per_row
		u.command_move(slot, false, course, false, true, run)
	Unit.order_landed = false
	_remember_formation(rows_men, slots, course, false)
	box_orders += 1

# ═════════════════════════════════════════════════════════════════════════════
# СТРОЙ ГРУППЫ CTRL+N (ТЗ 23.10.2026, п. 3)
#
# Ctrl+N запоминает не только состав, но и взаимное расположение отрядов:
# центр каждого в осях группы (поперёк / вдоль общего курса). Пока выделение
# совпадает с группой, приказ движения и Attack-Move раскладывают отряды по
# этой схеме, повёрнутой на новый курс; наложения раздвигаются коробками
# ═════════════════════════════════════════════════════════════════════════════
var _group_layouts: Array = [{}, {}, {}, {}, {}, {}, {}, {}, {}]
var _group_shapes: Array = [{}, {}, {}, {}, {}, {}, {}, {}, {}]
var group_shape_uses: int = 0
var group_layout_uses: int = 0

func _save_group_layout(idx: int) -> void:
	_group_layouts[idx] = {}
	_group_shapes[idx] = {}
	var by_sid: Dictionary = {}
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).squad_id > 0 and not (u as Unit).is_dead():
			var s: int = (u as Unit).squad_id
			if not by_sid.has(s):
				by_sid[s] = []
			(by_sid[s] as Array).append(u)
	if by_sid.size() < 2:
		return
	var course := Vector3.ZERO
	var cents: Dictionary = {}
	var xs: Array = []
	var zs: Array = []
	for s2 in by_sid:
		var c: Vector3 = GameManager._centroid_of(by_sid[s2] as Array)
		cents[s2] = c
		xs.append(c.x); zs.append(c.z)
		course += GameManager.squad_course(int(s2))
	course.y = 0.0
	if course.length_squared() < 1e-4:
		course = Vector3.FORWARD
	course = course.normalized()
	var across := Vector3(-course.z, 0.0, course.x)
	xs.sort(); zs.sort()
	var gc := Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))
	var lay: Dictionary = {}
	var shapes: Dictionary = {}
	for s3 in cents:
		var d: Vector3 = (cents[s3] as Vector3) - gc
		d.y = 0.0
		lay[int(s3)] = Vector2(d.dot(across), d.dot(course))
		if _OptSys.group_shape_lock:
			shapes[int(s3)] = _shape_of(by_sid[s3] as Array, cents[s3] as Vector3, course, across)
	_group_layouts[idx] = lay
	_group_shapes[idx] = shapes

## ── ФОРМА ОТРЯДА В ОСЯХ ГРУППЫ (ТЗ 25.10.2026, третье письмо, п. 3) ───────
## Ctrl+N «жёстко запоминает форму группы (G, полукруг, линия)»: кроме центра
## отряда хранится место КАЖДОГО бойца относительно центра — куда он идёт
## (post_pos у идущего), иначе где стоит. Точки — в осях группы (x поперёк,
## y вдоль курса), спереди назад, в шеренге слева направо: так их читает
## _issue_box_move. При движении группа поворачивается на новый курс целиком,
## а внутренняя форма и взаимное расположение отрядов не меняются
func _shape_of(men: Array, centre: Vector3, course: Vector3, across: Vector3) -> Dictionary:
	var loc: Array = []
	for u in men:
		var uu := u as Unit
		var q: Vector3 = uu.post_pos if uu.state == Unit.State.MOVING else uu.global_position
		var d: Vector3 = q - centre
		loc.append(Vector2(d.dot(across), d.dot(course)))
	loc.sort_custom(func(p, q):
		if absf((p as Vector2).y - (q as Vector2).y) > ROW_DEPTH * 0.4:
			return (p as Vector2).y > (q as Vector2).y
		return (p as Vector2).x < (q as Vector2).x)
	var per_row := 0
	if not loc.is_empty():
		var y0: float = (loc[0] as Vector2).y
		for p2 in loc:
			if absf((p2 as Vector2).y - y0) <= ROW_DEPTH * 0.4:
				per_row += 1
	return {"pts": loc, "per_row": maxi(per_row, 1)}

## Офсеты отрядов по сохранённой схеме группы (повёрнутые на новый курс).
## Пусто — выделение не группа Ctrl+N или схемы нет
func _group_saved_layout(squads: Array, course: Vector3, across: Vector3) -> Dictionary:
	if not _OptSys.group_layout:
		return {}
	var gi: int = current_group_index()
	if gi < 0:
		return {}
	var lay: Dictionary = _group_layouts[gi]
	if lay.is_empty():
		return {}
	var out: Dictionary = {}
	for s in squads:
		var sid: int = ((s as Array)[0] as Unit).squad_id
		if lay.has(sid):
			var p: Vector2 = lay[sid]
			out[sid] = across * p.x + course * p.y
	if out.size() < 2:
		return {}
	# ── РАЗВОРОТ БЕЗ «КРЕСТ-НАКРЕСТ» (ТЗ 16.11.2026, скриншоты 8-11) ─────────
	# Схема хранится в осях курса и поворачивалась на новый курс ЖЁСТКО:
	# приказ «назад» — поворот на 180°, то есть отражение через центр группы.
	# Верхние отряды шли вниз, нижние вверх, все пути сходились в середине.
	# Теперь сравниваются две раскладки — повёрнутая и она же с зеркалом
	# поперёк курса (фланги остаются на своих сторонах карты, линии сохраняют
	# порядок по глубине: передняя снова впереди) — и берётся та, до которой
	# отрядам ближе идти. На поворотах до ~90° выигрывает прежняя
	if _OptSys.group_turn_mirror:
		var cur: Dictionary = {}
		var xs: Array = []
		var zs: Array = []
		for s2 in squads:
			var sid2: int = ((s2 as Array)[0] as Unit).squad_id
			if not out.has(sid2):
				continue
			var c: Vector3 = GameManager._centroid_of(s2 as Array)
			cur[sid2] = c
			xs.append(c.x); zs.append(c.z)
		if xs.size() >= 2:
			xs.sort(); zs.sort()
			var gc := Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))
			var cost_rot := 0.0
			var cost_mir := 0.0
			for sid3 in cur:
				var d: Vector3 = (cur[sid3] as Vector3) - gc
				d.y = 0.0
				var p2: Vector2 = lay[sid3]
				cost_rot += (d - (across * p2.x + course * p2.y)).length_squared()
				cost_mir += (d - (course * p2.y - across * p2.x)).length_squared()
			if cost_mir < cost_rot * GROUP_MIRROR_GAIN:
				for sid4 in out.keys():
					var p3: Vector2 = lay[sid4]
					out[sid4] = course * p3.y - across * p3.x
				group_turn_mirrors += 1
	group_layout_uses += 1
	return out

## Зеркало берётся, только если путь с ним заметно короче (не дёргать схему
## на поворотах около 90°, где обе раскладки равноценны)
const GROUP_MIRROR_GAIN := 0.8

## ── ЕДИНЫЙ ФРОНТ ГРУППЫ БЕЗ НОМЕРА (ТЗ 18.11.2026, письмо 12) ──────────────
## Скриншот владельца: восемь отрядов в линию встали ступеньками. Схема группы
## переносилась как есть (смещения центров в мире), а каждый отряд
## разворачивался по новому курсу: линия, стоявшая под углом к курсу, давала
## лесенку. Теперь смещения читаются в ПРЕЖНЕЙ рамке группы (общий курс
## разметки отрядов) и кладутся в новую — поворотом или зеркалом поперёк курса,
## что ближе (без «крест-накрест»); отряды одной шеренги (в GROUP_ROW_EPS по
## глубине) ровняются в один фронт. Курсы отрядов вразнобой — перенос как был
const GROUP_ALIGN_COS := 0.9
const GROUP_ROW_EPS := 1.5
## Зазор коробок у выровненной схемы (эшелоны игры стоят в 3.5 м — полный BOX_GAP их рвал)
const GROUP_ALIGNED_GAP := 0.3
## Прежний курс группы: габарит отряда меряется в ЕГО рамке (в новой развёрнутый
## на 35° широкий отряд выглядел «глубоким» и расталкивал соседей)
var _ga_c0: Vector3 = Vector3.ZERO
var group_aligns: int = 0

func _group_align(squads: Array, offsets: Array, course: Vector3, across: Vector3) -> Array:
	var n: int = squads.size()
	var sum := Vector3.ZERO
	for s in squads:
		var sqv: Variant = GameManager.squads.get(((s as Array)[0] as Unit).squad_id)
		if sqv == null:
			return offsets
		var oc: Vector3 = (sqv as Dictionary).get("course", Vector3.ZERO)
		oc.y = 0.0
		if oc.length_squared() < 1e-6:
			return offsets
		sum += oc.normalized()
	if sum.length() < GROUP_ALIGN_COS * float(n):
		return offsets
	var c0: Vector3 = sum.normalized()
	var a0 := Vector3(-c0.z, 0.0, c0.x)
	_ga_c0 = c0
	var loc: Array = []
	for o in offsets:
		loc.append(Vector2((o as Vector3).dot(a0), (o as Vector3).dot(c0)))
	# шеренги: близкие по глубине — в один фронт (по медиане шеренги)
	var order: Array = range(n)
	order.sort_custom(func(x, y): return (loc[x] as Vector2).y > (loc[y] as Vector2).y)
	var i := 0
	while i < n:
		var j := i
		var ys: Array = [(loc[order[i]] as Vector2).y]
		while j + 1 < n and float(ys[0]) - (loc[order[j + 1]] as Vector2).y <= GROUP_ROW_EPS:
			j += 1
			ys.append((loc[order[j]] as Vector2).y)
		var med: float = float(ys[ys.size() / 2])
		for k in range(i, j + 1):
			loc[order[k]] = Vector2((loc[order[k]] as Vector2).x, med)
		i = j + 1
	var cost_rot := 0.0
	var cost_mir := 0.0
	for k2 in range(n):
		var p: Vector2 = loc[k2]
		var d: Vector3 = offsets[k2]
		cost_rot += (d - (across * p.x + course * p.y)).length_squared()
		cost_mir += (d - (course * p.y - across * p.x)).length_squared()
	var mir: bool = _OptSys.group_turn_mirror and cost_mir < cost_rot * GROUP_MIRROR_GAIN
	var out: Array = []
	for k3 in range(n):
		var p3: Vector2 = loc[k3]
		out.append((course * p3.y - across * p3.x) if mir else (across * p3.x + course * p3.y))
	group_aligns += 1
	return out
var group_turn_mirrors: int = 0

## Сохранённая форма отрядов группы Ctrl+N (sid → {pts, per_row}); пусто —
## выделение не группа или формы нет. Отряд, у которого бойцов стало БОЛЬШЕ,
## чем точек (пополнение), формы не получает — строится коробкой
func _group_saved_shapes(squads: Array) -> Dictionary:
	if not _OptSys.group_layout or not _OptSys.group_shape_lock:
		return {}
	var gi: int = current_group_index()
	if gi < 0:
		return {}
	var shp: Dictionary = _group_shapes[gi]
	if shp.is_empty():
		return {}
	var out: Dictionary = {}
	for s in squads:
		var men: Array = s as Array
		var sid: int = (men[0] as Unit).squad_id
		var v: Variant = shp.get(sid)
		if v == null:
			continue
		var sh: Dictionary = v
		var pts: Array = sh["pts"]
		if pts.size() < men.size():
			continue
		out[sid] = {"pts": pts.slice(0, men.size()), "per_row": int(sh["per_row"])}
	return out

## ЗАПОМНИТЬ РАЗМЕТКУ ЗА КАЖДЫМ ОТРЯДОМ ВЫДЕЛЕНИЯ.
## Выделение может состоять из нескольких отрядов (построение секциями), и
## каждому достаётся ТОЛЬКО его кусок общего списка мест — иначе при потерях
## копейщики полезли бы смыкать ряды на слоты лучников
func _remember_formation(flat: Array, slots: Array, course: Vector3, slow: bool) -> void:
	var by_squad: Dictionary = {}
	for i in range(flat.size()):
		if i >= slots.size():
			break
		var u = flat[i]
		if not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid <= 0:
			continue
		if not by_squad.has(sid):
			by_squad[sid] = []
		(by_squad[sid] as Array).append(slots[i])
	for sid in by_squad:
		GameManager.squad_set_formation(int(sid), by_squad[sid], course, slow)
		# ── КУДА ОТРЯД ПОСЛАН, ИГРОК ОБЯЗАН ВИДЕТЬ ──────────────────────────
		# Метка ложится в СРЕДНЮЮ точку выданных отряду мест, а не в точку
		# клика: у нескольких отрядов, разведённых по ячейкам, точка клика одна
		# на всех, и метки легли бы стопкой в одном месте.
		# Снимется сама, когда отряд дойдёт (GameManager._refresh_order_marks)
		var acc := Vector3.ZERO
		for sp in by_squad[sid]:
			acc += sp as Vector3
		acc /= float((by_squad[sid] as Array).size())
		GameManager.squad_note_order(int(sid), GameManager.ORDER_MOVE, acc)

# Общее направление движения отряда: от его центра масс к точке приказа.
# Нужно, чтобы после прихода ВСЕ смотрели одинаково, а не каждый в свой слот
func _group_course(movable: Array, center: Vector3) -> Vector3:
	var centroid := Vector3.ZERO
	for u in movable:
		centroid += (u as Node3D).global_position
	centroid /= float(movable.size())
	var course := center - centroid
	course.y = 0.0
	if course.length() < 0.01:
		return Vector3.ZERO
	return course.normalized()

# Перенос строя без изменения его формы: смещения относительно центра отряда
# сохраняются, номер ряда пересчитывается по глубине вдоль курса марша.
# slow = true — маршевый шаг (половина скорости, строй держится жёстко),
# slow = false — быстрый шаг по обычному ПКМ
## course_override — ЕДИНЫЙ ФРОНТ ДЛЯ ВСЕЙ ГРУППЫ. Когда отряды расставляются
## сеткой (см. _issue_group_grid_move), каждый идёт в СВОЮ ячейку, и курс
## «от своего центра к своей точке» у фланговых отрядов расходится с курсом
## центрального на десятки градусов — группа приходит веером вместо строя.
## Пустой вектор = прежнее поведение (курс считает сам)
func _issue_march_keeping_shape(movable: Array, center: Vector3,
		slow: bool = true, run: bool = false,
		course_override: Vector3 = Vector3.ZERO,
		ignore: Dictionary = {}) -> void:
	if _ob_hold(movable, func(m: Array): _issue_march_keeping_shape(m, center, slow, run, course_override, ignore)):
		return
	# ── НЕ ВСТАЁМ НА ЧУЖОЕ МЕСТО ───────────────────────────────────────────
	# Точка приказа проверяется на занятость ОДИН РАЗ, здесь: занято — отряд
	# встанет рядом, вплотную, но не внутри чужой массы (см.
	# GameManager.free_squad_spot). Лечить это расталкиванием нельзя — оно
	# разводит тела, но не знает про отряды, и две сотни бойцов, которым велено
	# стоять в одной точке, оно будет разводить вечно
	# Приказ вне группы (course_override пуст) — полоса брода снова своя
	if course_override.length_squared() < 1e-6:
		for u_l in movable:
			if u_l is Unit and (u_l as Unit).squad_id > 0:
				GameManager.squad_set_ford_lane((u_l as Unit).squad_id, 0.0, 1.0)
				break
	var my_sid: int = 0
	for u0 in movable:
		if u0 is Unit and (u0 as Unit).squad_id > 0:
			my_sid = (u0 as Unit).squad_id
			break
	if my_sid > 0:
		center = GameManager.free_squad_spot(my_sid, center, ignore)
	# ── ЦЕНТР ОТРЯДА — МЕДИАНА, А НЕ СРЕДНЕЕ ───────────────────────────────
	# Среднее утаскивает один застрявший за полкарты: центр уезжает в пустое
	# поле, и вместе с ним уезжает вся разметка. Медиана к выбросам устойчива —
	# тем же способом и по той же причине считается центр отряда для приказов
	# (см. GameManager._centroid_of)
	var centroid: Vector3 = GameManager._centroid_of(movable)
	centroid.y = 0.0

	var course := center - centroid
	if course_override.length_squared() > 1e-6:
		course = course_override
	course.y = 0.0
	if course.length() < 0.01:
		course = Vector3.FORWARD
	course = course.normalized()

	# Порядок ОТ ПЕРЕДОВОЙ К ТЫЛУ: разметка отряда обязана начинаться с первой
	# шеренги, иначе смыкание рядов (SquadFormation.close_ranks) подтянет
	# выживших не вперёд, а назад
	var ordered: Array = movable.duplicate()
	ordered.sort_custom(func(a, b):
		return (a as Node3D).global_position.dot(course) \
			> (b as Node3D).global_position.dot(course))

	# ── ЗАЖИМ РАЗМЕТКИ: «КОЛБАСА» РОЖДАЕТСЯ ЗДЕСЬ ──────────────────────────
	# Отряд переносится «как есть»: слот бойца — это его ТЕКУЩЕЕ смещение от
	# центра, приложенное к точке приказа. Ограничения не было никакого, и
	# отсюда весь баг: если в момент приказа кто-то застрял в свалке в сорока
	# метрах, его слот оказывался в сорока метрах от цели — И СТАНОВИЛСЯ ЕГО
	# post_pos НАВСЕГДА. Дальше смыкание честно возвращало его в эту растянутую
	# форму, то есть один кривой приказ фиксировал «колбасу» до конца партии.
	# Замер qa_mass_siege до правки: разброс 21.9 м, растянутость самой
	# разметки 19.9 м.
	#
	# Радиус выводится из СОСТАВА, а не задан числом, и считать его надо по
	# ДИАГОНАЛИ БЛОКА, а не по кругу равной площади. Первая версия
	# брала корень(n) * 0.5 * интервал и вышла ТУЖЕ реального строя:
	# у шеренги 10x3 полудиагональ около 3.05 м, а круг равной
	# площади — 2.38 м, и зажим сминал в круг ОБЫЧНЫЙ приказ
	# (поймал qa_squad, проверка 5: габариты разъехались в 1.3 раза).
	# корень(n) * интервал — верхняя оценка полудиагонали при любой
	# раскладке блока; выбросы в десятки метров он всё так же режет.
	# Кто стоял дальше, получает слот НА ГРАНИЦЕ круга, в том же
	# направлении: форма сохраняется, отрезается только хвост
	var k_sh: float = _group_mult(movable)
	var shape_r: float = maxf(sqrt(float(movable.size())) * UNIT_SPACING * k_sh
		* SHAPE_CLAMP_SLACK, ROW_DEPTH * k_sh * 2.0)
	# Строй целиком на своём берегу (order_bank_fit): габарит — по смещениям
	# бойцов от центра (с тем же зажимом), иначе крайние места ложились в воду
	# и выносились поштучно — часть на чужой берег
	if _OptSys.order_bank_fit and my_sid > 0:
		var acr := Vector3(-course.z, 0.0, course.x)
		var mhw: float = 0.0
		var mhd: float = 0.0
		for u_b in movable:
			var ob: Vector3 = (u_b as Node3D).global_position - centroid
			ob.y = 0.0
			if ob.length() > shape_r:
				ob *= shape_r / ob.length()
			mhw = maxf(mhw, absf(ob.dot(acr)))
			mhd = maxf(mhd, absf(ob.dot(course)))
		center = GameManager.squad_bank_fit(center, course, mhw, mhd)
	var slots: Array = []
	var split_ob: bool = _OptSys.order_batch_split and _ob_running and my_sid > 0
	for u in ordered:
		var offset: Vector3 = (u as Node3D).global_position - centroid
		offset.y = 0.0
		var off_len: float = offset.length()
		if off_len > shape_r:
			offset *= shape_r / off_len
		# Ряд = глубина юнита вдоль курса: те, кто впереди по ходу марша,
		# получают ряд 0-1 и несут копья наперевес
		var depth: float = -offset.dot(course)
		u.formation_row = maxi(0, int(round((depth + ROW_DEPTH * k_sh * 0.5) / (ROW_DEPTH * k_sh))))
		var slot: Vector3 = center + offset
		slots.append(slot)
		# Весь отряд смотрит по курсу марша — единым фронтом
		if not split_ob:
			u.command_move(slot, slow, course, false, true, run)   # player_order
	_remember_formation(ordered, slots, course, slow)
	if split_ob:
		# Приказы бойцам — по бюджету кадра (_ob_each, order_batch_split)
		_ob_each(my_sid, ordered, func(um, im: int) -> void:
			(um as Unit).command_move(slots[im], slow, course, false, true, run))

# ─── Горячая группа: стойки и признак «выделен именно отряд» ─────────────────

## Индекс горячей группы, совпадающей с текущим выделением (-1 — не группа).
## Совпадением считается: все выделенные юниты входят в группу и наоборот.
func current_group_index() -> int:
	if selected_units.is_empty():
		return -1
	for idx in range(_groups.size()):
		var grp: Array = _groups[idx]
		if grp.is_empty() or grp.size() != selected_units.size():
			continue
		# Членство в группе — тоже словарём: перебор `u in grp` внутри цикла по
		# выделению давал ту же квадратичную стоимость, что и в _select_one
		var in_grp: Dictionary = {}
		for g in grp:
			in_grp[g] = true
		var same := true
		for u in selected_units:
			if not in_grp.has(u):
				same = false
				break
		if same:
			return idx
	return -1

## ПКМ монахом по своему бойцу: все выделенные монахи получают приказ лечить
## его отряд (Monk.command_heal). false — монахов в выделении нет
func _try_monk_heal_order(target: Unit) -> bool:
	var monks: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).has_method("command_heal") \
				and (u as Unit).faction == ctl_fac and not (u as Unit).is_dead():
			monks.append(u)
	if monks.is_empty():
		return false
	for m in monks:
		(m as Unit).call("command_heal", target)
	monk_heal_orders += 1
	# Мягкий звук снадобья (ТЗ 22.10.2026): пузырьки и тихий звон
	AudioManager.play_ui("monk_heal")
	# Не-монахи выделения идут к цели обычным маршем
	var rest: Array = []
	for u2 in selected_units:
		if is_instance_valid(u2) and not monks.has(u2) and u2.has_method("command_move"):
			rest.append(u2)
	if not rest.is_empty():
		var p: Vector3 = target.global_position
		p.y = 0.0
		var keep: Array = selected_units
		selected_units = rest
		_sel_ver += 1
		_issue_formation_move(p, false)
		selected_units = keep
		_sel_ver += 1
	return true
## Протяжка ПКМ строит копейщиков со «Стеной копий» строго в три шеренги.
## false с ТЗ 14.10.2026, п. 6 (свободный прямоугольник, как у всех)

## Стендам: сколько раз ПКМ монахом прочитан как приказ лечить
var monk_heal_orders: int = 0

## Есть ли в выделении отряд, который это здание берёт в гарнизон
func _selection_fits(c: Castle) -> bool:
	if c == null or not is_instance_valid(c):
		return false
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0 and c.garrison_accepts(GameManager.squad_type(sid)):
			return true
	return false

## ПКМ по своей башне с гарнизоном — лучники выходят. false — это не башня,
## не своя или внутри пусто
func _try_release_tower(target) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Castle):
		return false
	var c := target as Castle
	if c.faction != ctl_fac:
		return false
	# Крепость: ПКМ пустым выделением снимает ТОЛЬКО стрелков с крыши, лазарет
	# внутри не трогается (ТЗ 14.09.2026)
	if c.is_stronghold():
		return c.release_roof()
	if not c.has_method("release_all"):
		return false
	return bool(c.call("release_all"))

## Завести выделенные БОЕВЫЕ отряды в гарнизон замка.
## false — ни один отряд не годится (одни рабочие) или гарнизон полон,
## тогда правый клик отрабатывает как обычный приказ движения
## Своя живая башня, на которой стоит баллиста (и тумблер её не выключил)
func _ballista_tower(t) -> bool:
	if t == null or not is_instance_valid(t) or not (t is Castle):
		return false
	var c := t as Castle
	return c.faction == ctl_fac and not c.is_dead() \
		and c.has_method("ballista_installed") and bool(c.call("ballista_installed")) \
		and _GSSel.ballistae()

## Стендам: сколько раз посадка отбита баллистой
var ballista_refusals: int = 0
## Стендам: ПКМ по полной крепости поставил отряд в очередь лечения
var castle_click_queued: int = 0
## Стендам: клик по своему бойцу у стены отдан крепости за ним
var castle_click_through: int = 0
## Стендам: ПКМ лучниками по крепости 2 + 8 при полном «Гарнизоне» — отряд на лечение
var castle_roof_full_notes: int = 0

func _try_garrison(castle: Castle) -> bool:
	# ── БАЛЛИСТА ВМЕСТО ЛУЧНИКОВ (ТЗ 05.11.2026, второе письмо, п. 8) ───────
	# Лучники выделены, а на башне стоит (или ставится) баллиста: посадка
	# отбивается с подсказкой, клик съеден — отряд не уходит маршем к стене
	if castle.has_method("ballista_blocks_garrison") and bool(castle.call("ballista_blocks_garrison")) \
			and _selection_has_type("archer"):
		ballista_refusals += 1
		var hud = GameManager.main.get("hud") if GameManager.main != null else null
		if hud != null and is_instance_valid(hud) and hud.has_method("show_notice"):
			hud.show_notice("На башне баллиста — лучников не посадить", 3.0)
		AudioManager.play_ui("menu_close")
		return true
	var sent := 0
	for sid in selected_squad_ids():
		var members := GameManager.squad_members(int(sid))
		if members.is_empty():
			continue
		if members[0] is Worker:
			continue                       # рабочему в гарнизоне делать нечего
		# ПКМ по укреплению — ОБЫЧНЫМ шагом (ТЗ 10.10.2026: ускоренная посадка
		# лучников в башню снята вместе с бегом по двойному клику)
		GameManager.probes.ctx = "player_castle_click"   # источник отхода зонду (в .exe стек пуст)
		# Крепость 2 + 8 (ТЗ 23.11.2026): ручной ПКМ — единственный путь лучников
		# на крышу («Гарнизон»); крыша полна — отряд идёт в «Лечение» с подсказкой
		var roof_full: bool = castle.split_slots() and castle.roof_accepts(GameManager.squad_type(int(sid))) \
			and castle.roof_count() >= castle.roof_squads_max() \
			and castle._slot_of(int(sid)) < 0 and not castle._incoming.has(int(sid))
		var took: bool = castle.request_garrison(int(sid), false, true)
		GameManager.probes.ctx = ""
		if roof_full and castle.faction == ctl_fac:
			castle_roof_full_notes += 1
			var hud_rf = GameManager.main.get("hud") if GameManager.main != null else null
			if hud_rf != null and is_instance_valid(hud_rf) and hud_rf.has_method("show_notice"):
				hud_rf.show_notice("Гарнизон полон — отряд на лечение", 3.0)
		if took:
			sent += 1
		elif _OptSys.castle_click_queue and castle.is_stronghold() \
				and castle.garrison_accepts(GameManager.squad_type(int(sid))) \
				and GameManager.squad_queue_at_castle(int(sid), castle):
			# Мест нет — очередь у этой крепости, а не марш в стену (ТЗ 12.11.2026)
			sent += 1
			castle_click_queued += 1
	# Здание «отзывается» светлым морганием (ТЗ 14.10.2026, п. 4)
	if sent > 0 and castle.has_method("flash_accept"):
		castle.flash_accept()
	return sent > 0

## ПОДКЛЮЧИТЬ РАБОЧИХ К СТРОЙКЕ. Возвращает true, если приказ отдан хотя бы
## одному — тогда обычный приказ движения уже не нужен.
## Недострой опознаётся по группе construction_sites, а не по классу:
## ConstructionSite намеренно живёт без class_name (грузится через load)
## ПКМ РАБОЧИМИ ПО РУИНЕ: заменить её стройплощадкой и отправить туда артель.
##
## false — цель не руина, не своя, рабочих в выделении нет или не хватило
## ресурсов. В последнем случае приказ намеренно ПРОВАЛИВАЕТСЯ ДАЛЬШЕ и
## становится обычным «идти туда»: молча съесть клик хуже, чем сходить на место
## ── ЗОЛОТОЙ РУДНИК: РАБОЧИЕ ВНУТРЬ И НАРУЖУ (10.09.2026) ────────────────────
## ПКМ по СВОЕМУ руднику выделенными рабочими — внутрь (не больше свободных
## мест, идут тем же путём, что на стройку); ПКМ пустым выделением — все
## наружу (как у башни). Ничейный и чужой рудник рабочих не принимает
func _try_enter_mine(target) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Mine):
		return false
	var m := target as Mine
	var claim: bool = _OptSys.mine_worker_claim and _neutral_mine_for_workers(m)
	if (m.faction != ctl_fac and not claim) or m.is_dead():
		return false
	var room: int = m.WORKER_CAP - m.workers.size()
	var sent := 0
	for u in selected_units:
		if sent >= room:
			break
		if is_instance_valid(u) and u is Worker and not (u as Unit).garrisoned:
			(u as Worker).command_build(m as Node3D)
			sent += 1
	# Отклик приказа (ТЗ 31.10.2026): рудник мигает, рабочие отвечают
	# «Go / Come on» (своё окно повтора у реплики)
	if sent > 0 and _OptSys.mine_confirm:
		m.flash_accept()
		AudioManager.play_voice("worker_gold")
	return sent > 0

## Ничейный целый рудник, а в выделении есть рабочие (п. 3 ТЗ 09.12.2026)
func _neutral_mine_for_workers(target) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Mine):
		return false
	var m := target as Mine
	return m.is_neutral() and not m.broken and not m.is_dead() and selection_has_worker()

func _try_release_mine(target) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Mine):
		return false
	var m := target as Mine
	if m.faction != ctl_fac:
		return false
	return m.release_all()

func _try_rebuild_ruin(target) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not (target is Node) or not (target as Node).is_in_group("ruins"):
		return false
	# Руина рудника общая: отстроить может любой, и рудник достаётся ему
	var any_side: bool = bool((target as Node).get_meta("ruin_any_faction", false))
	if int((target as Node).get_meta("ruin_faction", -1)) != ctl_fac and not any_side:
		return false
	var crew: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u is Worker:
			crew.append(u)
	if crew.is_empty():
		return false
	if not _OptSys.ruin_rebuild_queue:
		var site0 = GameManager.rebuild_ruin(target as Node, ctl_fac)
		if site0 == null:
			return false
		for w0 in crew:
			(w0 as Worker).command_build(site0 as Node3D)
		return true
	# ── ОЧЕРЕДЬ ОТСТРОЙКИ (ТЗ 15.11.2026, п. 5, ручка ruin_rebuild_queue) ──
	# Не хватает ресурсов — отказ ЭТОЙ руине, клик съеден: провались он в марш,
	# command_move снял бы рабочим всю уже набранную очередь
	var site = GameManager.rebuild_ruin(target as Node, ctl_fac)
	if site == null:
		ruin_rebuild_refusals += 1
		var hud = GameManager.main.get("hud") if GameManager.main != null else null
		if hud != null and is_instance_valid(hud) and hud.has_method("show_notice"):
			hud.show_notice("Не хватает ресурсов на отстройку", 2.0)
		AudioManager.play_ui("menu_close")
		return true
	# Клик по руине, пока артель уже отстраивает другую (или с Shift), ставит
	# площадку в очередь: достроили — сами идут к следующей. Первый клик
	# (рабочий занят чем угодно, кроме отстройки) начинает очередь сразу
	var shift: bool = Input.is_key_pressed(KEY_SHIFT)
	for w in crew:
		var wk := w as Worker
		wk.command_build(site as Node3D, shift or _worker_rebuilding(wk))
	ruin_rebuild_orders += 1
	(site as Building).flash_accept()
	if _OptSys.build_click_ack:
		AudioManager.worker_build_ack()
	return true

## Стендам: сколько руин поставлено в отстройку / сколько отказано за цену
var ruin_rebuild_orders: int = 0
var ruin_rebuild_refusals: int = 0

## Рабочий сейчас отстраивает руину (площадка с меткой rebuild_site из
## GameManager.rebuild_ruin) — тогда следующая руина идёт ему в очередь
func _worker_rebuilding(w: Worker) -> bool:
	if w == null or not is_instance_valid(w) or w.state != Unit.State.BUILDING:
		return false
	var bt: Variant = w.build_target
	if bt == null or not is_instance_valid(bt) or (bt as Node).get("_done") == true:
		return false
	return (bt as Node).has_meta("rebuild_site")

## Ремонт готового здания (ТЗ 19.09.2026, п. 5): своё, повреждённое, не
## стройплощадка и не руина, в выделении есть рабочие → рабочие идут чинить
## тем же command_build (утиный контракт Building.work_position/add_builder);
## прочие выделенные идут к зданию маршем. Стоит ПОСЛЕ рудника и руины и
## ДО стройплощадки: у тех свой контракт
## Поставить рабочих выделения на загон (ТЗ 24.09.2026, п. 1). Ответ: -1 —
## рабочих в выделении нет (клик разбирается дальше как обычно), иначе число
## поставленных (0 — мест нет, но приказ поглощён: остальные не трогаются).
## Выбор СЛУЧАЙНЫЙ, как просил заказ; генератор свой — общий поток партии
## сеян, и лишний randi() сдвинул бы её жребии
var _pen_rng := RandomNumberGenerator.new()
func _assign_pen_farmers(pen: Building) -> int:
	if pen == null or not is_instance_valid(pen) or not pen.has_method("pick_sheep_for"):
		return -1
	var pool: Array = []
	var any_worker := false
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Worker):
			continue
		var w := u as Worker
		if w.garrisoned or w.is_dead():
			continue
		any_worker = true
		if w.farm_pen() == pen:
			continue    # уже на этом загоне
		pool.append(w)
	if not any_worker:
		return -1
	var free: int = _UCfg.SHEEP_PEN_WORKERS - int(pen.call("workers_here"))
	if free <= 0 or pool.is_empty():
		return 0
	# Тасовка Фишера-Йейтса своим генератором
	for i in range(pool.size() - 1, 0, -1):
		var j: int = _pen_rng.randi_range(0, i)
		var t = pool[i]
		pool[i] = pool[j]
		pool[j] = t
	var n: int = mini(free, pool.size())
	for k in range(n):
		(pool[k] as Worker).command_farm_pen(pen)
		if _OptSys.pen_worker_split:
			(pool[k] as Worker)._ghost_blink()   # назначенный на ферму моргает
	# Подтверждение (ТЗ 14.11.2026, п. 8): ферма моргает, удар ножа и ответ
	# рабочих — как у стройки и рудника (ручка pen_click_ack)
	if n > 0 and _OptSys.pen_click_ack:
		pen.flash_accept()
		AudioManager.play_3d("chop", pen.global_position)
		if _OptSys.build_click_ack:
			AudioManager.worker_build_ack()
	return n

## Стендам: сколько раз рабочих послали чинить разрушенный рудник
var mine_repair_orders: int = 0

## ── КОМУ ДОСТАНЕТСЯ ЗНАМЯ (ТЗ 19.11.2026, п. 8) ─────────────────────────────
## Отряд под курсором при взведённой выдаче: боец под лучом, иначе ближайший
## по экрану свой боец, знамя отряда или знаменосец в RELIC_PICK_PX. Один ответ
## и для подсветки (Main._update_enemy_hover), и для ПКМ — обводят того, кто
## получит знамя. 0 — никого. Только в режиме выдачи: обход своих бойцов
const RELIC_PICK_PX := 34.0
func relic_squad_at(mouse: Vector2) -> int:
	var rt = _pick_at(mouse, Constants.LAYER_UNITS)["target"]
	if rt != null and is_instance_valid(rt) and rt is Unit:
		var ru := rt as Unit
		if not ru.is_dead() and ru.faction == Constants.FACTION_PLAYER and ru.squad_id > 0 \
				and GameManager.squads.has(ru.squad_id):
			return ru.squad_id
	if camera == null:
		return 0
	var best: int = 0
	var bd: float = RELIC_PICK_PX * RELIC_PICK_PX
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER:
			continue
		var bn = sq.get("banner", null)
		if bn != null and is_instance_valid(bn) and (bn as Node3D).visible \
				and not camera.is_position_behind((bn as Node3D).global_position):
			var d0: float = camera.unproject_position((bn as Node3D).global_position).distance_squared_to(mouse)
			if d0 < bd * 2.25:
				bd = d0 / 2.25
				best = int(sid)
		for m in (sq["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			var wp: Vector3 = u.global_position + Vector3(0.0, 0.6, 0.0)
			if camera.is_position_behind(wp):
				continue
			var d: float = camera.unproject_position(wp).distance_squared_to(mouse)
			if d < bd:
				bd = d
				best = int(sid)
	return best

func _relic_member(sid: int) -> Unit:
	if sid <= 0 or not GameManager.squads.has(sid):
		return null
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return m as Unit
	return null

func _try_repair(target) -> bool:
	if target == null or not is_instance_valid(target) or not (target is Building):
		return false
	var b := target as Building
	# Разрушенный рудник чинит любая сторона — он ничей (ТЗ 03.11.2026)
	var broken_mine: bool = b is Mine and bool((b as Mine).broken)
	if (b.faction != ctl_fac and not broken_mine) or b.is_dead():
		return false
	if b.is_in_group("construction_sites") or b.is_in_group("ruins"):
		return false
	if not b.has_method("needs_repair") or not bool(b.call("needs_repair")):
		return false
	var crew: Array = []
	for u in selected_units:
		if is_instance_valid(u) and u is Worker:
			crew.append(u)
	if crew.is_empty():
		return false
	for w in crew:
		(w as Worker).command_build(b as Node3D)
		# ТЗ 19.11.2026, п. 7: починив это, идут к следующему повреждённому
		if _OptSys.repair_all and not (b is Mine):
			(w as Worker).repair_chain = true
	# Подтверждение: здание моргает (ТЗ 03.11.2026, пятое письмо — любое,
	# как рудник), у рудника рабочие ещё и отвечают «гоу»
	b.flash_accept()
	if b is Mine:
		AudioManager.play_voice("worker_gold")
	elif _OptSys.build_click_ack:
		AudioManager.worker_build_ack()
	if broken_mine:
		mine_repair_orders += 1
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and not (u is Worker) and u.has_method("command_move"):
			(u as Unit).command_move(b.work_position((u as Node3D).global_position), false,
				Vector3.ZERO, false, true)
	return true

func _try_join_construction(target) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not (target is Node) or not (target as Node).is_in_group("construction_sites"):
		return false
	if (target as Building).faction != ctl_fac:
		return false
	var sent := 0
	for u in selected_units:
		if is_instance_valid(u) and u is Worker:
			(u as Worker).command_build(target as Node3D)
			sent += 1
	# Недострой моргает, как рудник (ТЗ 03.11.2026, пятое письмо)
	if sent > 0:
		(target as Building).flash_accept()
		if _OptSys.build_click_ack:
			AudioManager.worker_build_ack()
	return sent > 0

## ТОЧКА СБОРА: если выделены ТОЛЬКО свои постройки, ПКМ по карте назначает им
## точку сбора, а не отдаёт приказ движения (двигать здание всё равно нечем).
## Клик по вражескому объекту сюда не попадает — там обычная логика атаки
## Выделение — только свои постройки: точка сбора ставится в точку земли под
## курсором безусловно (см. _handle_right_click). Здания без отрядов
## (рудник, дом) точку сбора не держат — им она ни к чему
## ПКМ по чужому отряду/постройке при выделенном СВОЁМ укреплении с гарнизоном
## на крыше: приказ огня гарнизону (Castle.order_roof_fire). false — в
## выделении есть не-здания, зданий с гарнизоном нет или цель не вражеская
var garrison_fire_orders: int = 0
## ── ПОДТВЕРЖДЕНИЕ ПРИКАЗА АТАКИ (ТЗ 24.10.2026, второе письмо, блок 1) ────
## Цель ОДИН раз мягко подмигивает белым: отряд целиком (Unit.wink), здание —
## своим морганием (Building.flash_accept). Стрелкам и башне — низкое «тум»
## (order_target); пехоте звучит её прежний клич/рог, второй звук поверх не
## кладётся. Одна точка на оба пути приказа: отряду и гарнизону крыши
var attack_confirms: int = 0      # стендам
## Есть ли в выделении свои лучники (пакет 27.11.2026)
func _selection_has_archers() -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Archer and (u as Unit).faction == Constants.FACTION_PLAYER:
			return true
	return false

## Точка приказа в воде, в сплошном лесу, в фундаменте или за краем карты —
## отряд «не понял» (пакет 27.11.2026). Только при выделенных своих бойцах
var huh_orders: int = 0
func _huh_if_unreachable(pos: Vector3) -> void:
	if not _OptSys.sound_pack_1127:
		return
	var any := false
	for u in selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).faction == Constants.FACTION_PLAYER:
			any = true
			break
	if not any:
		return
	var c: Vector2 = GameManager.clamp_to_map(pos.x, pos.z)
	var off: bool = absf(c.x - pos.x) > 0.5 or absf(c.y - pos.z) > 0.5
	if off or not GameManager.is_passable(pos.x, pos.z):
		huh_orders += 1
		AudioManager.play_voice("order_unreachable")

func _confirm_attack(target, ranged: bool) -> void:
	if target == null or not is_instance_valid(target):
		return
	attack_confirms += 1
	_order_marker(2)
	if ranged:
		AudioManager.play_ui("order_target")
		# «Ahh, shoot!» — лучникам в выделении (пакет 27.11.2026)
		if _OptSys.sound_pack_1127 and _selection_has_archers():
			AudioManager.play_voice("archer_shoot")
	if target is Unit:
		var tu := target as Unit
		var men: Array = []
		if tu.squad_id > 0 and GameManager.squads.has(tu.squad_id):
			men = GameManager.squads[tu.squad_id]["members"]
		else:
			men = [tu]
		for m in men:
			if is_instance_valid(m) and m is Unit:
				(m as Unit).wink()
	elif target is Building:
		(target as Building).flash_accept()

## ВЫДЕЛЕНЫ ТОЛЬКО СТРЕЛКИ: лучники и/или укрепления с гарнизоном на крыше.
## По нему курсор над врагом — стрела, а не меч, и звучит «тум» приказа
## Рода-стрелки для курсора и досягаемости: лучник и катапульта (ТЗ 09.11.2026)
const RANGED_IDS := ["archer", "catapult"]

func selection_ranged_only() -> bool:
	var any := false
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if u is Unit:
			if (u as Unit).is_dead():
				continue
			if not ((u as Unit).stat_id in RANGED_IDS):
				return false
			any = true
		elif u is Castle and (u as Castle).faction == ctl_fac:
			# ТЗ 29.10.2026, п. 2: среди нескольких выделенных башен пустая
			# НЕЙТРАЛЬНА — хватает одной со стрелками, чтобы курсор стал
			# стрелой (прежде пустая башня давала «не стрелки» и меч)
			if _fort_fire_range(u as Castle) > 0.0:
				any = true
		else:
			return false
	return any

## ── ДАЛЬНОСТЬ ОГНЯ УКРЕПЛЕНИЯ (ТЗ 15.11.2026, п. 4) ─────────────────────────
## Стрелки на крыше — их дальность; башня с баллистой — дальность арбалета.
## Прежде все проверки прицела знали только крышу, и башня с баллистой
## давала стрелу лишь над САМОЙ собой. 0 — стрелять нечем
func _fort_fire_range(c: Castle) -> float:
	if c == null or not is_instance_valid(c) or c.is_dead():
		return 0.0
	if c.has_roof_garrison():
		return float(c._roof.fire_range())
	if _OptSys.tower_aim_cursor and _ballista_tower(c):
		return float(c.call("ballista_range"))
	return 0.0

## ДОСЯГАЕМОСТЬ ЦЕЛИ ДЛЯ ВЫДЕЛЕННЫХ СТРЕЛКОВ (ТЗ 27.10.2026, UI/UX, п. 2):
## true — хотя бы один выделенный лучник или своё укрепление с гарнизоном
## достаёт до точки point (по XZ). Постройка-цель меряется до края её
## рисунка (Unit._pad_of — тем же правилом, что бой и RoofGarrison), боец и
## точка земли — как есть. Ответ красит оперение курсора-стрелы
## (CursorArt.ARROW / ARROW_FAR); сам приказ он не ограничивает
func selection_reaches(target, point: Vector3) -> bool:
	var pad: float = 0.0
	if target != null and is_instance_valid(target) and target is Node3D:
		pad = Unit._pad_of(target as Node3D)
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if u is Unit:
			var un := u as Unit
			if un.is_dead() or not (un.stat_id in RANGED_IDS):
				continue
			var p: Vector3 = un.global_position
			var d: float = Vector2(p.x - point.x, p.z - point.z).length()
			if d <= un.attack_range + pad:
				return true
		elif u is Castle and (u as Castle).faction == ctl_fac \
				and not (u as Castle).is_dead():
			var c := u as Castle
			var r: float = _fort_fire_range(c)
			if r <= 0.0:
				continue
			var cp: Vector3 = c.global_position
			var dc: float = Vector2(cp.x - point.x, cp.z - point.z).length()
			if dc <= r + pad:
				return true
	return false

## Точка земли под экранной точкой; Vector3.INF — луч мимо карты
func ground_under_cursor(screen_pos: Vector2) -> Vector3:
	var hit := _screen_ray_hit(screen_pos, Constants.LAYER_GROUND)
	if hit.is_empty():
		return Vector3.INF
	return hit["position"]

## В выделении есть своё укрепление со стрелками на крыше (башня, бараки,
## крепость). Нужно прицелу курсора (Main._update_enemy_hover): прежде он
## спрашивал только _selection_can_attack, а там лишь бойцы, — и с выделенными
## башнями курсор над врагом оставался обычным (ТЗ 25.10.2026, третье письмо)
func selection_has_fire_forts() -> bool:
	for u in selected_units:
		if is_instance_valid(u) and u is Castle and (u as Castle).faction == ctl_fac \
				and _fort_fire_range(u as Castle) > 0.0:
			return true
	return false

## Выделены ТОЛЬКО свои башни (одна, несколько, двойным кликом)
func selection_towers_only() -> bool:
	var any := false
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if not (u is Building) or (u as Building).faction != ctl_fac \
				or (u as Building).building_id != "tower":
			return false
		any = true
	return any

## Радиус, в котором ПКМ по земле с башнями ищет цель (м)
const TOWER_POINT_PICK_R := 8.0
## Ближайший к точке чужой (боец любой чужой стороны, иначе постройка)
func _nearest_enemy_at(pos: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var best_d2: float = r * r
	for f in Constants.other_factions(ctl_fac):
		var cand = GameManager.army.nearest_of_side(pos.x, pos.z, int(f), r)
		if cand == null or not is_instance_valid(cand):
			continue
		var u := cand as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var q: Vector3 = u.global_position
		var d2: float = (q.x - pos.x) * (q.x - pos.x) + (q.z - pos.z) * (q.z - pos.z)
		if d2 <= best_d2:
			best_d2 = d2
			best = u
	if best != null:
		return best
	for g in Constants.enemy_building_groups(ctl_fac):
		for b in get_tree().get_nodes_in_group(g):
			if not is_instance_valid(b) or (b as Building).is_dead() \
					or (b as Building).faction == Constants.FACTION_NEUTRAL:
				continue
			var q2: Vector3 = (b as Node3D).global_position
			var rr: float = r + (b as Building).ring_radius()
			var d2b: float = (q2.x - pos.x) * (q2.x - pos.x) + (q2.z - pos.z) * (q2.z - pos.z)
			if d2b <= rr * rr:
				return b as Node3D
	return null

func _try_garrison_fire_order(target) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var enemy: bool = false
	if target is Unit:
		enemy = _foe_fac((target as Unit).faction) and not (target as Unit).is_dead()
	elif target is Building:
		var tb := target as Building
		enemy = _foe_fac(tb.faction) and tb.faction != Constants.FACTION_NEUTRAL \
			and not tb.is_dead()
	if not enemy:
		return false
	var forts: Array = []
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if not (u is Building) or (u as Building).faction != ctl_fac:
			return false
		var fr: float = _fort_fire_range(u as Castle) if u is Castle else 0.0
		if fr <= 0.0:
			continue
		# ── ЦЕЛЬ ВНЕ РАДИУСА ОГНЯ — НЕ ПРИКАЗ ОГНЯ (ТЗ 18.12.2026, ручка
		# fort_fire_in_range): клик по врагу дальше дальности крыши/баллисты
		# прежде «съедался» приказом стрелкам, которые до цели не достают, и
		# точка сбора не ставилась. Теперь такой клик идёт дальше — в точку сбора
		if _OptSys.fort_fire_in_range:
			var cp: Vector3 = (u as Castle).global_position
			var tp: Vector3 = (target as Node3D).global_position
			var dd: float = Vector2(cp.x - tp.x, cp.z - tp.z).length()
			if dd > fr + Unit._pad_of(target as Node3D):
				continue
		forts.append(u)
	if forts.is_empty():
		return false
	var sent := 0
	for f in forts:
		var fc := f as Castle
		if fc.has_roof_garrison():
			if fc.order_roof_fire(target as Node3D):
				sent += 1
		elif fc.has_method("ballista_module") and target is Unit:
			var bm = fc.call("ballista_module")
			if bm != null and bool(bm.order_target(target)):
				sent += 1
	if sent > 0:
		garrison_fire_orders += 1
		_confirm_attack(target, true)
	# Подсветка цели — тем же слоем, что у приказа отряду: приказ записан за
	# отрядом крыши, а _refresh_order_marks читает отряды выделенных укреплений
	return sent > 0

func _rally_click(pos: Vector3) -> bool:
	var buildings: Array = []
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if not (u is Building) or (u as Building).faction != ctl_fac:
			return false
		buildings.append(u)
	if buildings.is_empty():
		return false
	var set_any := false
	for b in buildings:
		if (b as Building).squad_size > 1 or (b as Building).has_method("train_from_config"):
			(b as Building).set_rally_point(pos)
			set_any = true
	return set_any

func _try_set_rally(pos: Vector3, target) -> bool:
	if target != null and (target is Unit or target is ResourceNode):
		return false
	var buildings: Array = []
	for u in selected_units:
		if not is_instance_valid(u):
			continue
		if not (u is Building) or (u as Building).faction != ctl_fac:
			return false          # в выделении есть кто-то кроме своих зданий
		buildings.append(u)
	if buildings.is_empty():
		return false
	for b in buildings:
		(b as Building).set_rally_point(pos)
	return true

func _selection_is_hotkey_group() -> bool:
	return current_group_index() >= 0

# ═════════════════════════════════════════════════════════════════════════════
# БОЕВОЙ КЛИЧ НА ПРИКАЗ — ТОЛЬКО ГОРЯЧИМ ГРУППАМ И ЧЕРЕЗ РАЗ
#
# Раньше клич звучал на КАЖДЫЙ приказ движения любому выделению. Обычный
# микроконтроль — это десятки кликов по земле в минуту, и солдаты орали не
# замолкая; из «переклички перед атакой» звук превратился в фон, который
# хочется выключить.
#
# Теперь клич — признак ОСМЫСЛЕННОГО манёвра, а не любого клика:
#   • отряды должны быть сведены в горячую группу (Ctrl+1..9). Разовое
#     выделение рамкой командует молча — им игрок и пользуется чаще всего;
#   • даже у группы клич идёт с шансом и длинным откатом
#     (GameManager.CRY_ORDER_CHANCE / CRY_ORDER_COOLDOWN_MS).
#
# Смена стойки под это правило НЕ подпадает: она нажимается кнопкой, случается
# редко и отвечать на неё звуком нужно каждый раз (см. set_selection_stance).
# ═════════════════════════════════════════════════════════════════════════════
func _order_battle_cry(movable: Array) -> int:
	if not _selection_is_hotkey_group():
		return 0
	return GameManager.order_battle_cry(movable)

# ═════════════════════════════════════════════════════════════════════════════
# РЕПЛИКИ КОМАНД: «ВПЕРЁД, МАРШ», «ДЕРЖАТЬ СТРОЙ», РОГ К АТАКЕ
# ═════════════════════════════════════════════════════════════════════════════
# Условие у двух из трёх реплик — «выбрано 5 и более ОТРЯДОВ», и считать надо
# именно отряды, а не выделенных бойцов: пять отрядов копейщиков это триста
# человек, а триста человек могут оказаться и одним отрядом гоблинов. Разница
# не теоретическая — от неё зависит, орёт ли игра на каждый второй приказ.

## Сколько РАЗНЫХ отрядов в текущем выделении. Одиночки вне реестра
## (squad_id = 0: рабочие, гарнизонные) не считаются вовсе
# ═════════════════════════════════════════════════════════════════════════════
# СПЕЦПРИЁМЫ ПО ДВОЙНОМУ ПКМ (заказ спринта 13)
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО ЗДЕСЬ ЕСТЬ И ЧЕГО НЕТ. Здесь только РАЗДАЧА: какие отряды выделены, есть
# ли у них купленная и включённая способность, и вызов её у каждого бойца.
# Само поведение живёт у рода войск (Warrior.start_rage_dash,
# Spearman.start_phalanx_push) — второго описания приёма в проекте быть не
# должно.
#
# ПРИЁМ ИЩЕТСЯ ПО ТИПУ ОТРЯДА, А НЕ ПО ТИПУ БОЙЦА. Способности куплены на
# ОТРЯД (GameManager.squad_has_ability), и спрашивать их надо один раз на
# отряд, а не по разу на каждого из шестидесяти копейщиков.
#
# ВЫКЛЮЧЕННЫЙ ПРИЁМ НЕ СРАБАТЫВАЕТ: squad_ability_on — тот же переключатель,
# каким игрок гасит залп лучников.

## unit_id → [id узла способности, имя метода у бойца]
const DOUBLE_RMB_ABILITIES := {
	"warrior":  ["warrior_1d",  "start_rage_dash"],
	"swordsman": ["swordsman_1d", "start_rage_dash"],
	"spearman": ["spearman_4d", "start_phalanx_push"],
}

## Сколько бойцов получили приём (стенды)
var double_rmb_triggered: int = 0

func _trigger_double_rmb_abilities() -> void:
	double_rmb_triggered = 0
	if _OptSys.rage_hotkeys_off:
		return
	for sid in selected_squad_ids():
		var id: int = int(sid)
		if id <= 0:
			continue
		var utype: String = GameManager.squad_type(id)
		var rec: Variant = DOUBLE_RMB_ABILITIES.get(utype)
		if rec == null:
			continue
		var node_id: String = String((rec as Array)[0])
		var method: String = String((rec as Array)[1])
		if not GameManager.squad_has_ability(id, node_id):
			continue
		if not GameManager.squad_ability_on(id, node_id):
			continue
		# «Яростная атака» — с откатом на отряд (ТЗ 23.10.2026, п. 6);
		# у мечника и двуручника (ТЗ 09.11.2026)
		if GameManager.RAGE_NODES.has(utype):
			if GameManager.squad_start_rage(id, false):
				double_rmb_triggered += GameManager.squad_members(id).size()
			continue
		# СТРОЙ СМЫКАЕТСЯ ОДНИМ ОТРЯДНЫМ ДЕЙСТВИЕМ (заказ: «сомкнуть ряды»).
		# Поштучного возврата в проекте нет и не будет — разбор в CLAUDE.md
		if utype == "spearman" and not _OptSys.phalanx_series:
			# Смыкание — только без приказа атаки: его command_move каждому
			# снимал только что отданную атаку, и натиск уходил «в пустоту»
			# (ТЗ 29.10.2026, п. 5). Рывки строем ведёт GameManager
			var attacking := false
			for u0 in GameManager.squad_members(id):
				if u0 != null and is_instance_valid(u0) and (u0 as Unit).attack_target != null:
					attacking = true
					break
			if not attacking or not _OptSys.phalanx_shove:
				GameManager.squad_close_ranks(id, true)
			GameManager.squad_start_shove(id)
		for u in GameManager.squad_members(id):
			if u == null or not is_instance_valid(u):
				continue
			if not u.has_method(method):
				continue
			u.call(method)
			double_rmb_triggered += 1

func selected_squad_count() -> int:
	var seen: Dictionary = {}
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0:
			seen[sid] = true
	return seen.size()

## ── СКОЛЬКО ИЗ НИХ БОЕВЫХ ──────────────────────────────────────────────────
## ЖАЛОБА ВЛАДЕЛЬЦА: «выделяю рамкой пять крестьян — они издают громкий боевой
## клич, будто это фаланга копейщиков».
##
## САМ КЛИЧ (battle_cry) рабочим не доставался и раньше: GameManager.
## squad_battle_cry отсеивает отряды без оружия. Слышно было ДРУГОЕ — РЕПЛИКИ
## КОМАНД: «вперёд, марш», «держать строй», рог к атаке. Они раздаются, когда
## приказ считается МАССОВЫМ, а массовость считалась по ЧИСЛУ ОТРЯДОВ — и вот
## тут рабочие и пролезали: каждый из них числится отрядом ИЗ ОДНОГО ЧЕЛОВЕКА
## (учётная единица, иначе его не выделить и не показать в панели). Пять
## крестьян — это ровно пять «отрядов», то есть порог MASS_ORDER_SQUADS.
##
## Считаем поэтому БОЕВЫЕ отряды. Признак берём у GameManager (squad_is_combat)
## — тот же, по которому отсеивается и сам клич: два описания «кто здесь
## солдат» неминуемо разошлись бы
func selected_combat_squad_count() -> int:
	var seen: Dictionary = {}
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0 and not seen.has(sid) and GameManager.squad_is_combat(sid):
			seen[sid] = true
	return seen.size()

## С этого числа отрядов приказ считается МАССОВЫМ и озвучивается репликой.
## Заказ владельца: пять
const MASS_ORDER_SQUADS := 5

## МАССОВЫЙ ЛИ ПРИКАЗ. Считаются только БОЕВЫЕ отряды: реплики команд — это
## голос войска, и обозу они не полагаются (разбор — у
## selected_combat_squad_count)
func _mass_selection() -> bool:
	return selected_combat_squad_count() >= MASS_ORDER_SQUADS

## Есть ли в выделении копейщики. Нужно ровно одному правилу — «держать строй»
## кричат копейщикам ЛЮБОЙ численностью, потому что строй это про них
func _selection_has_spearmen() -> bool:
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		if (u as Unit).stat_id == "spearman":
			return true
	return false

## Выделен ли настоящий отряд (а не одиночка вне реестра). Боевые отряды
## всегда состоят больше чем из одного бойца, рабочий — отряд из одного,
## поэтому марш строем осмыслен от двух человек
func _selection_is_squad() -> bool:
	if selected_units.size() < 2:
		return false
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			return false
		if (u as Unit).squad_id <= 0:
			return false
	return true

## Переключить стойку всему текущему выделению (кнопки [АТАКА]/[ЗАЩИТА])
func set_selection_stance(stance_id: String) -> void:
	if net_sink.is_valid():
		net_sink.call({"op": "stance", "id": stance_id})
		return
	_purge_invalid()
	# КЛИЧ — ТОЛЬКО НА РЕАЛЬНУЮ СМЕНУ СТОЙКИ. Игрок, повторно ткнувший в уже
	# активную кнопку, ничего не переключает — и орать по этому поводу нечего.
	# Состояние снимаем ДО переключения, по каждому отряду отдельно: в выделении
	# отряды могут стоять в разных стойках, и «сменилось» у них тоже своё
	var was: Dictionary = {}
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0 and not was.has(sid):
			was[sid] = (u as Unit).stance
	for u in selected_units:
		if is_instance_valid(u) and u.has_method("set_stance"):
			u.set_stance(stance_id)
	var to_def: Array = []
	for sid2 in was:
		if String(was[sid2]) != stance_id:
			GameManager.squad_battle_cry(int(sid2))
			if stance_id == "defense":
				to_def.append(int(sid2))
		# Стена копий (спринт 18): в «Защите» отряд смыкается в три шеренги
		GameManager.on_squad_stance(int(sid2), stance_id)
	if not to_def.is_empty() and _GSsm.float_markers():
		var fm = GameManager.float_markers()
		if fm != null:
			fm.squads_order(to_def, fm.KIND_SHIELD)

## Стойка выделения: общая, если у всех одна; иначе пустая строка
func selection_stance() -> String:
	var result := ""
	for u in selected_units:
		if not is_instance_valid(u) or not ("stance" in u):
			continue
		var s: String = u.stance
		if result == "":
			result = s
		elif result != s:
			return ""
	return result

# ═════════════════════════════════════════════════════════════════════════════
# СЕКТОРНОЕ КОЛЬЦО ВОКРУГ ЗДАНИЯ
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: «пять отрядов при атаке здания спрессовываются в одну
# точечную массу, теряя визуальные границы отрядов».
#
# ПРИЧИНА. Приказ атаки раскладывается по фронту только для ОТРЯДОВ противника
# (frontline_targets делит их по squad_id). У постройки squad_id нет, раскладка
# не срабатывала вовсе — и каждый боец каждого отряда шёл к одной и той же точке,
# к центру здания. Пять отрядов приходили в одну точку.
#
# РЕШЕНИЕ — НЕ СИЛЫ, А ГЕОМЕТРИЯ. Межотрядного отталкивания в проекте нет и не
# будет: центр отряда — величина производная, и двигать по ней людей означало бы
# завести вторую систему перемещения с силами и затуханием. Вместо этого здание
# делится на СЕКТОРЫ по азимуту, и каждому отряду достаётся свой — тот, что
# ближе к его текущему месту, чтобы отряды не перекрещивались на подходе.
#
# Приказ на сектор отдаётся ПЕРЕД приказом атаки: он расставляет разметку и
# посты в своём секторе, а следом идущий command_attack ведёт бойцов в бой уже
# оттуда. Считается один раз на клик — покадрового пути здесь нет.

## Зазор от стены до кольца, метры: отряду надо где-то встать, не влезая в дом
const RING_STANDOFF := 4.5
# Ширина дуги, по которой раскладываются сектора у постройки. Полный круг
# не годится: сектор за зданием недостижим (поиска пути нет), см. разбор в
# _ring_squads_around. 150 градусов — это «полукруг с запасом»: при пяти
# отрядах и радиусе 7 м соседние центры расходятся на 4.5 м
const RING_ARC := 2.6180
## ── СКОЛЬКО ОТРЯДОВ ВООБЩЕ МОЖЕТ БИТЬ ЭТО ЗДАНИЕ ОДНОВРЕМЕННО ──────────────
## Считается не по кольцу подхода, а по РАБОЧЕЙ дуге — той, с которой до стены
## реально дотягиваются оружием. Кольцо подхода лежит на RING_STANDOFF (4.5 м
## от стены), а бьют с длины руки: у хижины гоблинов это дуга примерно в
## десять метров, то есть три отряда по тридцать человек и ни одним больше.
## Раздавать сектора по кольцу ПОДХОДА бессмысленно — дойдя до своей точки,
## отряд всё равно идёт к стене, и там опять все в одной куче
const RING_FIGHT_REACH := 2.0
## Глубина между рядами кольца, метры. Заметно больше просвета между отрядами
## одного ряда: это ВТОРАЯ линия, и ей положено стоять за спинами первой
const RING_ROW_DEPTH := 4.0
## Просвет между соседними секторами одного ряда, метры
const RING_SQUAD_GAP := 1.0

## Шаг между секторами: САМЫЙ ШИРОКИЙ из посланных отрядов плюс просвет.
## Шаг один на все отряды (а не свой каждому) по той же причине, по какой
## ячейка групповой сетки берётся по максимуму: неравные доли дуги пришлось бы
## раздавать после сортировки по азимуту, и порядок «кто слева, тот и встанет
## слева» перестал бы выполняться
func _ring_step(by_squad: Dictionary) -> float:
	var widest := 0.0
	for sid in by_squad:
		var men: Array = by_squad[sid]
		# Квадрат из n человек с интервалом UNIT_SPACING — та же оценка ширины,
		# что и у зажима формы (см. SHAPE_CLAMP_SLACK): корень из численности
		widest = maxf(widest, sqrt(float(maxi(men.size(), 1))) * UNIT_SPACING)
	return widest + RING_SQUAD_GAP

## ── КУДА РАЗЛИВАТЬСЯ ЛИШНИМ ОТРЯДАМ ────────────────────────────────────────
## Радиус, в котором ищется СОСЕДНИЙ ДОМ ТОГО ЖЕ ВИДА для отряда, которому не
## хватило места у первого. Число то же самое, что у перехода замка на соседнюю
## постройку (Unit.BUILDING_CHAIN_RANGE): это «тот же лагерь», а не «любая
## постройка на карте», и оба правила обязаны понимать под лагерем одно и то же
const RING_SPILL_RANGE := 26.0

## ── ЛИШНИЙ ОТРЯД ИДЁТ НА СОСЕДНИЙ ДОМ, А НЕ СТОИТ В ОЧЕРЕДИ ────────────────
## ЖАЛОБА ВЛАДЕЛЬЦА ПО СКРИНШОТУ: «отправляю три отряда на хаты гоблинов — один
## бьёт, а два встают в кольцо и бездействуют».
##
## Так и было ПО ЗАМЫСЛУ, и замысел этот тоже был заказан: «мест у стены
## столько, сколько их есть, остальные ждут» — иначе десять отрядов сходились в
## одну кучу у одной хижины. Но ждать имеет смысл, только когда бить больше
## нечего; в деревне гоблинов хижины стоят сеткой с шагом шесть метров, и рядом
## всегда есть свободный дом.
##
## Поэтому очередь остаётся ПОСЛЕДНИМ средством: сначала лишние отряды
## разливаются по соседним домам ТОГО ЖЕ ВИДА, и только если свободных не
## осталось — встают вторым рядом, как и раньше.
##
## ВОЗВРАЩАЕТ РАСКЛАДКУ `sid → постройка`: цель отряду переписывает вызывающий,
## тем же способом, каким он раздаёт участки чужого фронта (frontline_targets).
## Своего вызова command_attack здесь нет намеренно — иначе приказ отдавался бы
## из двух мест, и они разошлись бы на первом же изменении
## Сколько отрядов помещается вокруг крупной цели и где искать врага
## лишним (спринт 20, модуль 3.3)
const BIG_TARGET_SQUADS := 3
## ТЗ 19.09.2026-3 (п. 3): лишние отряды уходят ТОЛЬКО на СОСЕДНИХ ГИГАНТОВ
## (тролль, туша) в BIG_SPILL_R от туши; нет соседей — все фокусятся на ней.
## Прежний разлив «ближайший враг в 5 м» уводил отряды за гноллом-кайтером
## к пню («убегают за карту»)
const BIG_SPILL_R := 30.0
var big_spills: int = 0        # стендам: скольким отрядам цель переписана

func _big_target_spread(big: Unit) -> Dictionary:
	var out: Dictionary = {}
	var sids: Array = _selected_squad_ids()
	if sids.size() <= BIG_TARGET_SQUADS:
		return out
	var bp: Vector3 = big.global_position
	var giants: Array = _giants_near(bp, BIG_SPILL_R, big)
	if giants.is_empty():
		return out
	var order: Array = []
	for sid in sids:
		var c: Vector3 = GameManager.squad_centroid(int(sid))
		order.append([c.distance_squared_to(bp), int(sid), c])
	order.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var gi: int = 0
	for k in range(BIG_TARGET_SQUADS, order.size()):
		var sid2: int = int(order[k][1])
		out[sid2] = giants[gi % giants.size()]
		gi += 1
		big_spills += 1
	return out

## Живые чужие гиганты (крупная цель — fine_ring_radius > 0) в радиусе,
## кроме исключённого; ближние первыми
func _giants_near(p: Vector3, r: float, skip: Node3D) -> Array:
	var found: Array = []
	for n in GameManager.unit_grid.query_radius(p, r):
		if n == null or not is_instance_valid(n) or n == skip:
			continue
		var e := n as Unit
		if e == null or e.is_dead() or e.faction == ctl_fac or e.garrisoned:
			continue
		if e.fine_ring_radius() <= 0.0:
			continue
		found.append([e.global_position.distance_squared_to(p), e])
	found.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	for f in found:
		out.append(f[1])
	return out

## Ближайший живой чужой боец к точке (кроме исключённого)
func _nearest_hostile(p: Vector3, r: float, skip: Node3D) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for n in GameManager.unit_grid.query_radius(p, r):
		if n == null or not is_instance_valid(n) or n == skip:
			continue
		var e := n as Unit
		if e == null or e.is_dead() or e.faction == ctl_fac or e.garrisoned:
			continue
		var d: float = e.global_position.distance_squared_to(p)
		if d < bd and d <= r * r:
			bd = d
			best = e
	return best

func _ring_squads_around(b: Building) -> Dictionary:
	# Собираем выделенные отряды: сектор даётся ОТРЯДУ, а не бойцу
	var by_squad: Dictionary = {}
	var sum_x := 0.0
	var sum_z := 0.0
	var cnt := 0
	for u in selected_units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid <= 0:
			continue
		# ── СТРЕЛКИ У СТЕНЫ НЕ ТОЛПЯТСЯ — КОЛЬЦО И РАЗЛИВ НЕ ДЛЯ НИХ ─────
		# (ТЗ 19.09.2026, Garrison Archers). Дуга подхода и «лишние — на
		# соседний дом» придуманы против толчеи ПЕХОТЫ у одной стены; отряд
		# лучников бьёт с 20 м и места у стены не занимает. Десять отрядов
		# лучников по башне здесь получали: три — сектор у стены, остальные —
		# СОСЕДНИЕ здания того же вида либо «держать позицию» во втором ряду,
		# то есть теряли указанную цель (жалоба «лучники теряют фокус»)
		if _OptSys.ring_skip_ranged and (u as Unit)._is_ranged():
			# И прежний сектор снимается ЗДЕСЬ: иначе стрелковый отряд шёл бы
			# к точке ПРОШЛОЙ осады (qa_mass_siege S1: отставание 33 м у
			# лучников со старым якорем)
			GameManager.squad_clear_attack_anchor(sid)
			continue
		if not by_squad.has(sid):
			by_squad[sid] = []
		(by_squad[sid] as Array).append(u)
		var gp: Vector3 = (u as Node3D).global_position
		sum_x += gp.x
		sum_z += gp.z
		cnt += 1
	var n: int = by_squad.size()
	# Один отряд облеплять нечего — он и так подойдёт с той стороны, где стоит
	if n < 2 or cnt == 0:
		return {}
	var c: Vector3 = b.global_position
	# ── СЕКТОРА ТОЛЬКО НА ДУГЕ ПОДХОДА, А НЕ ПО ВСЕЙ ОКРУЖНОСТИ ────────────
	# Первая версия раздавала ровные доли ПОЛНОГО круга, и при пяти отрядах
	# двое получали точку ЗА постройкой. Поиска пути в игре нет вовсе: боец
	# идёт к своему сектору по прямой, упирается в стену, дальность удара
	# сходится — и он остаётся с ближней стороны, а его отряд при этом рвётся
	# надвое (замер qa_mass_siege: отставание 12.4 м у двух отрядов из пяти,
	# разброс отряда 41.6 м). Обходить постройку было бы нечем.
	# Поэтому дуга РАЗВЁРНУТА К ТЕМ, КТО ПРИШЁЛ: полукруг с той стороны, с
	# которой отряды подходят. Это и есть «облепить со всех ДОСТУПНЫХ сторон»
	var app_x: float = sum_x / float(cnt) - c.x
	var app_z: float = sum_z / float(cnt) - c.z
	var base_ang: float = atan2(app_z, app_x)
	# Сектор достаётся ПО ФАКТИЧЕСКОМУ АЗИМУТУ отряда: кто с какой стороны
	# подошёл, тот с той и бьёт. Иначе отряды менялись бы местами, пересекая
	# друг друга на подходе, — и это была бы та же куча, только в движении.
	# Азимут меряется ОТ ОСИ ПОДХОДА и приводится в (-PI, PI]: без этого
	# порядок рвался там, где угол переходит через PI
	var order: Array = []
	for sid2 in by_squad:
		var sc: Vector3 = GameManager.squad_centroid(int(sid2))
		var rel: float = wrapf(atan2(sc.z - c.z, sc.x - c.x) - base_ang, -PI, PI)
		order.append([int(sid2), rel])
	order.sort_custom(func(p, q): return float((p as Array)[1]) < float((q as Array)[1]))
	# ── СКОЛЬКО ОТРЯДОВ ВООБЩЕ ПОМЕЩАЕТСЯ НА ДУГЕ ──────────────────────────
	# Жалоба владельца (скриншот): десяток отрядов, посланных на одну хижину,
	# «сбиваются в одну точку, дёргаются и бесконечно перебегают».
	#
	# Так и выходило по арифметике. Дуга делилась на РОВНЫЕ доли по числу
	# отрядов, а её длина от этого числа не зависела вовсе: у хижины радиус
	# кольца 6.5 м, дуга 150° — это 17 м, и на десять отрядов приходилось по
	# 1.7 м на сектор при ширине отряда из пятнадцати человек около трёх.
	# Соседние сектора перекрывались вдвое, отряды приходили друг на друга,
	# расталкивание их разбрасывало, подход вёл обратно — ровно тот же цикл
	# «сжатие → выталкивание → сжатие», что когда-то ловился у заслона ИИ.
	#
	# ЛЕЧИТСЯ ТЕМ ЖЕ, ЧЕМ ТАМ: шаг между секторами ВЫВОДИТСЯ из ширины отряда,
	# а не из числа отрядов. Сначала кольцо раздвигается (до RING_MAX_EXTRA —
	# дальше отряд просто не достанет до стены и будет топтаться), а кто не
	# поместился, уходит во ВТОРОЙ ряд на RING_ROW_DEPTH дальше: он держит
	# позицию за спинами первого, а не лезет в занятое место
	var step: float = _ring_step(by_squad)
	# Вместимость РАБОЧЕЙ дуги: сколько отрядов физически помещается там, где
	# они достают до стены. Всё, что сверх, — лишние (см. разбор в шапке)
	var per_row: int = _ring_capacity(b, step)

	# ── РАЗЛИВАЕМ ЛИШНИХ ПО СОСЕДНИМ ДОМАМ ТОГО ЖЕ ВИДА ────────────────────
	# Порядок обхода — тот же азимутальный: кто подошёл с краю, тот и уйдёт на
	# соседний дом, а серединные останутся на первом. Иначе отряды пересекали
	# бы друг друга, меняясь местами
	var plan: Dictionary = {}          # sid → постройка, которую он бьёт
	var here: Array = []               # кто остаётся у b
	var spill: Array = []              # кому места не хватило
	for i in range(n):
		var sid_i: int = int((order[i] as Array)[0])
		plan[sid_i] = b
		if i < per_row:
			here.append(sid_i)
		else:
			spill.append(sid_i)
	if not spill.is_empty():
		var nearby: Array = _same_kind_buildings_near(b)
		var taken: Dictionary = {}     # постройка → сколько отрядов уже дали
		var left: Array = []
		for sid_s in spill:
			var got: Building = null
			for nb in nearby:
				var bb: Building = nb
				var cap: int = _ring_capacity(bb, step)
				if int(taken.get(bb, 0)) < cap:
					got = bb
					break
			if got == null:
				left.append(sid_s)      # свободных домов нет — встанет в очередь
				continue
			taken[got] = int(taken.get(got, 0)) + 1
			plan[sid_s] = got
		spill = left
	# У первого дома встают те, кто на нём остался, плюс не пристроенные —
	# этим достаются вторая и третья линии, как и раньше
	_ring_place(b, here + spill, per_row, step)
	# И каждому соседнему дому — свои отряды, тем же способом
	var by_house: Dictionary = {}
	for sid_p in plan:
		var house: Building = plan[sid_p]
		if house == b:
			continue
		if not by_house.has(house):
			by_house[house] = []
		(by_house[house] as Array).append(int(sid_p))
	for house2 in by_house:
		var hb: Building = house2
		_ring_place(hb, by_house[house2], _ring_capacity(hb, step), step)
	return plan

## Сколько отрядов помещается у стены этой постройки при таком шаге секторов
func _ring_capacity(b: Building, step: float) -> int:
	return maxi(1, int(floor(RING_ARC * (b.ring_radius() + RING_FIGHT_REACH) / step)))

## ── СОСЕДНИЕ ДОМА ТОГО ЖЕ ВИДА, ОТ БЛИЖНЕГО К ДАЛЬНЕМУ ────────────────────
## «Того же вида» — по building_id, а не «любая вражеская постройка»: отряд,
## посланный сносить лагерь, не должен вместо хижины уйти на замок, который
## игрок сносить не просил. Список короткий (деревня гоблинов — сетка с шагом
## шесть метров), считается ОДИН РАЗ НА КЛИК, покадрового пути здесь нет
func _same_kind_buildings_near(b: Building) -> Array:
	var out: Array = []
	var fac: int = ctl_fac
	for u in selected_units:
		if is_instance_valid(u) and u is Unit:
			fac = (u as Unit).faction
			break
	var r2: float = RING_SPILL_RANGE * RING_SPILL_RANGE
	for grp in Constants.enemy_building_groups(fac):
		for node in get_tree().get_nodes_in_group(String(grp)):
			if not is_instance_valid(node):
				continue
			var bb := node as Building
			if bb == null or bb == b or bb.is_dead():
				continue
			if bb.building_id != b.building_id:
				continue
			var dx: float = bb.global_position.x - b.global_position.x
			var dz: float = bb.global_position.z - b.global_position.z
			if dx * dx + dz * dz > r2:
				continue
			out.append(bb)
	out.sort_custom(func(p, q):
		var pp: Vector3 = (p as Building).global_position
		var qq: Vector3 = (q as Building).global_position
		return pp.distance_squared_to(b.global_position) \
			< qq.distance_squared_to(b.global_position))
	return out

## Разложить перечисленные отряды по секторам вокруг постройки.
## Порядок в `sids` значим: он уже отсортирован по азимуту подхода
func _ring_place(b: Building, sids: Array, per_row: int, step: float) -> void:
	if sids.is_empty():
		return
	var c: Vector3 = b.global_position
	# ── КОЛЬЦО ПОДХОДА СЧИТАЕТСЯ ОТ КОРОБКИ, А ДИСТАНЦИЯ УДАРА — ОТ РИСУНКА,
	# И ЭТО НЕ РАССОГЛАСОВАНИЕ ────────────────────────────────────────────
	# Соблазн свести их к одной величине был, и он проверен замером: с
	# ring_radius() кольцо у замка уезжает на 0.33 м дальше, и qa_mass_siege S1
	# краснеет (отставание от своего сектора 3.4 м против 2.8). Дело не в
	# пороге стенда: у двух чисел РАЗНЫЕ задачи.
	#   • ДИСТАНЦИЯ УДАРА отвечает на вопрос «дотягивается ли копьё до того,
	#     что игрок ВИДИТ» — значит, до края РИСУНКА (см. Unit._pad_of, там это
	#     и была жалоба «тыкают копьями в воздух»).
	#   • КОЛЬЦО ПОДХОДА отвечает на другой: «где отряду встать, не влезая в
	#     дом». «Дом» здесь — пятно РАЗМЕЩЕНИЯ, то есть build_size, по которому
	#     считается и сама постановка построек.
	# Зазор RING_STANDOFF = 4.5 м всё равно вчетверо больше их разницы, так что
	# на подходе она не значит ничего, а на дистанции удара значит всё
	var radius: float = maxf(b.build_size.x, b.build_size.z) * 0.5 + RING_STANDOFF
	# Ось подхода считается по ТЕМ, КОГО СЮДА ПОСЛАЛИ: у соседнего дома она
	# своя, и брать её у первого значило бы разворачивать дугу не туда
	var sx := 0.0
	var sz := 0.0
	var cnt := 0
	for sid in sids:
		var sc: Vector3 = GameManager.squad_centroid(int(sid))
		if sc == Vector3.ZERO:
			continue
		sx += sc.x - c.x
		sz += sc.z - c.z
		cnt += 1
	var base_ang: float = atan2(sz, sx) if cnt > 0 else 0.0
	var n: int = sids.size()
	var cap: int = maxi(per_row, 1)
	for i in range(n):
		var sid3: int = int(sids[i])
		var row: int = i / cap
		var in_row: int = i % cap
		# В последнем (неполном) ряду делим дугу на то, сколько в нём реально
		# стоит: иначе два отряда второго ряда жались бы к левому краю
		var row_n: int = mini(cap, n - row * cap)
		var r_i: float = radius + float(row) * RING_ROW_DEPTH
		var ang: float = base_ang + RING_ARC * ((float(in_row) + 0.5) / float(row_n) - 0.5)
		var spot := Vector3(c.x + cos(ang) * r_i, 0.0, c.z + sin(ang) * r_i)
		# Сектор кладём в кэш: его читает ПОДХОД бойца (см. Unit, RING_LEAD).
		# Одного приказа на движение мало — следующий же command_attack повёл бы
		# всех в центр здания, и куча вернулась бы
		# row > 0 — ВТОРАЯ ЛИНИЯ: дошёл до своего места и стоит, пока впереди
		# нет просвета. Без этого признака она честно доходила бы до кольца и
		# тут же шла к стене — то есть в ту самую кучу, ради ухода от которой
		# сектора и заводились
		GameManager.squad_set_attack_anchor(sid3, GameManager.land_target(spot), row > 0)
