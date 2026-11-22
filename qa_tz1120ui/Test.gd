extends Node

## СТЕНД: ТЗ 20.11.2026, четвёртое письмо, п. 1-2 (кнопки строя и кнопка Tab)
##   A — [1]/[2] помнятся отдельно: [3] (клавиша при растяге и плитка над
##       картой) листает расстановку, не трогая выбор [1]/[2]; геометрия
##       раскладки идёт за [1]/[2]; плашка расстановки называет текущий выбор
##       (ручка form_preset_keep_mode);
##   B — жёлтая подсказка позиций без зажатой ПКМ (клик по плитке, потерянное
##       отпускание) гаснет через 5 с; живой растяг с зажатой ПКМ не гаснет
##       (ручка form_hint_auto_off);
##   C — кнопка «Tab»: видна от 2 родов/отрядов (над полосой родов, если нижней
##       панели нет), мигает жёлтым до первого Tab, прячется, пока верхняя
##       панель поднята, после сворачивания Tab — снова видна, без свечения
##       (ручки tab_glow_once, tab_cycle_close).
## Запуск: godot --headless --path . res://qa_tz1120ui/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var sm = null
var hud = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func wait_ms(ms: int) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1120ui: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _squad(uid: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, uid)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		var p := at + Vector3(float(i % 5) * 0.7, 0.0, float(i / 5) * 0.7)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	sm._unhandled_input(ev)

func _tab() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = true
	hud._input(e)
	await frames(3)

func _panel_click(cell: int) -> void:
	var fp = main.minimap.formation_panel
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = fp._cell_rect(cell).get_center()
	fp._gui_input(ev)

func _select(list: Array) -> void:
	sm.select_units([])
	await frames(2)
	sm.select_units(list)
	await frames(4)
	await wait_ms(300)     # кэш «Tab что-то делает» — раз в 250 мс

func _depth(slots: Array, a: Vector3, b: Vector3) -> float:
	var ld: Vector3 = (b - a).normalized()
	var f := Vector3(ld.z, 0.0, -ld.x)
	var lo := INF
	var hi := -INF
	for s in slots:
		var d: float = (s as Vector3).dot(f)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return hi - lo

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	await pframes(30)
	sm = main.selection_manager
	hud = main.hud
	var base: Vector3 = main.PLAYER_BASE_ANCHOR + Vector3(30.0, 0.0, 30.0)
	main._clear_area_of_resources(base, 40.0)
	var sp1: Array = _squad("spearman", base + Vector3(-10, 0, 0), 15)
	var sp2: Array = _squad("spearman", base + Vector3(-2, 0, 0), 15)
	var ar1: Array = _squad("archer", base + Vector3(8, 0, 0), 10)
	var wr1: Array = _squad("warrior", base + Vector3(16, 0, 0), 10)
	await pframes(4)
	for u in sp1 + sp2 + ar1 + wr1:
		(u as Unit).set_tick(false)
	await _block_a(sp1 + sp2, ar1, wr1, base)
	await _block_b(sp1 + ar1, base)
	await _block_c(sp1, sp2, ar1)
	_finish()

# ── A. [1]/[2] ОТДЕЛЬНО ОТ [3] ───────────────────────────────────────────────
func _block_a(sp: Array, ar: Array, wr: Array, base: Vector3) -> void:
	print("\n═════ A. [1]/[2] ПОМНЯТСЯ ОТДЕЛЬНО ОТ [3] ═════")
	verdict("A0 ручка form_preset_keep_mode включена по умолчанию", _Opt.form_preset_keep_mode)
	var mixed: Array = sp + ar + wr
	sm.selected_units = mixed.duplicate()
	sm.formation_front = 0
	sm.formation_mode = sm.FORM_DEEP
	# Клавиши строя действуют при растяге ПКМ (_rmb_drag_active)
	sm._rmb_down = true
	sm._rmb_dragging = true
	sm._rmb_press_over_ui = false
	var deep_kept := true
	var fronts: Array = []
	for _k in range(6):
		_key(KEY_3)
		fronts.append(int(sm.formation_front))
		if int(sm.formation_mode) != int(sm.FORM_DEEP):
			deep_kept = false
	verdict("A1 выбран [2]: шесть нажатий [3] прошли все расстановки, [2] не сброшен на [1] ни разу",
		deep_kept and fronts == [1, 2, 3, 4, 5, 0], "расстановки %s, режим %d" % [str(fronts), sm.formation_mode])
	sm.formation_mode = sm.FORM_WIDE
	sm.formation_front = 2
	_key(KEY_3)    # → 3 «Глубокая фаланга» (у расстановки свой «глубокий строй»)
	verdict("A2 выбран [1]: [3] на «Глубокую фалангу» не подменяет [1] на [2]",
		int(sm.formation_front) == 3 and int(sm.formation_mode) == int(sm.FORM_WIDE),
		"расстановка %d, режим %d" % [sm.formation_front, sm.formation_mode])
	sm._rmb_down = false
	sm._rmb_dragging = false
	# Плитка [3] над картой — тот же путь
	sm.formation_mode = sm.FORM_DEEP
	sm.formation_front = 0
	_panel_click(2)
	verdict("A3 плитка [3] над картой: расстановка 2, [2] остался",
		int(sm.formation_front) == 1 and int(sm.formation_mode) == int(sm.FORM_DEEP))
	_panel_click(0)
	verdict("A4 плитка [1] меняет только геометрию: расстановка та же",
		int(sm.formation_front) == 1 and int(sm.formation_mode) == int(sm.FORM_WIDE))
	_panel_click(1)
	verdict("A5 возврат к [2]: глубокий фронт, расстановка та же (не подменён на [1])",
		int(sm.formation_front) == 1 and int(sm.formation_mode) == int(sm.FORM_DEEP))
	# Геометрия раскладки идёт за [1]/[2], расстановка — за [3]
	var a := base + Vector3(-5, 0, 30)
	var b := base + Vector3(5, 0, 30)
	sm.formation_front = 3
	sm.formation_mode = sm.FORM_WIDE
	var pw: Dictionary = sm._layered_formation_slots(a, b, mixed)
	sm.formation_mode = sm.FORM_DEEP
	var pd: Dictionary = sm._layered_formation_slots(a, b, mixed)
	var dw: float = _depth(pw["slots"], a, b)
	var dd: float = _depth(pd["slots"], a, b)
	var same := true
	var sw: Array = pw["slots"]
	var sd: Array = pd["slots"]
	if sw.size() != sd.size():
		same = false
	else:
		for i in range(sw.size()):
			if (sw[i] as Vector3).distance_to(sd[i] as Vector3) > 0.05:
				same = false
				break
	verdict("A6 одна расстановка под [1] и под [2] ложится разной раскладкой (геометрию задаёт [1]/[2])",
		not same and sw.size() == mixed.size() and sd.size() == mixed.size(),
		"глубина %.1f / %.1f м, мест %d / %d" % [dw, dd, sw.size(), sd.size()])
	var tt = hud.tutorial_tips
	if tt != null and tt.has_method("preset_desc"):
		sm.formation_mode = sm.FORM_WIDE
		var d1: String = tt.preset_desc(3)
		sm.formation_mode = sm.FORM_DEEP
		var d2: String = tt.preset_desc(1)
		verdict("A7 плашка расстановки называет выбор [1]/[2], а не свою геометрию",
			d1.find("[1] широкий фронт") >= 0 and d1.find("глубокий строй") < 0
			and d2.find("[2] глубокий фронт") >= 0 and d2.find("[1] широкий фронт") < 0,
			"«%s» / «%s»" % [d1, d2])
	else:
		verdict("A7 узел подсказок найден", false)
	sm.formation_front = 0
	sm.formation_mode = sm.FORM_WIDE

# ── B. ПОДСКАЗКА ПОЗИЦИЙ ГАСНЕТ ЧЕРЕЗ 5 С ────────────────────────────────────
func _block_b(units: Array, base: Vector3) -> void:
	print("\n═════ B. ЖЁЛТАЯ ПОДСКАЗКА ПОЗИЦИЙ ГАСНЕТ ЧЕРЕЗ 5 С ═════")
	main.focus_camera_on(base)
	await frames(6)
	main.set_process(false)
	if main._camera != null:
		(main._camera as Node).set_process(false)
	await frames(2)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var fpv = sm._fp
	await _select(units)
	# «Прошлая протяжка» — как после отданного приказа: точка начала, конец под курсором
	var a := base + Vector3(-8, 0, 12)
	var b := base + Vector3(8, 0, 12)
	sm._rmb_down = false
	sm._rmb_dragging = false
	sm._rmb_world_start = a
	sm._rmb_screen_start = cam.unproject_position(a)
	sm._fp_mouse = cam.unproject_position(b)
	fpv.hide_all()
	await frames(2)
	_panel_click(1)        # плитка [2] вне растяга
	await frames(3)
	var offs0: int = int(sm.form_hint_offs)
	verdict("B1 клик по плитке вне растяга показал подсказку позиций", fpv.preview_active())
	await wait_ms(3000)
	verdict("B2 через 3 с подсказка ещё видна", fpv.preview_active())
	await wait_ms(2600)
	verdict("B3 через 5 с подсказка погасла сама (раньше висела до следующего ПКМ)",
		not fpv.preview_active() and int(sm.form_hint_offs) == offs0 + 1,
		"видна=%s, гашений %d" % [fpv.preview_active(), int(sm.form_hint_offs) - offs0])
	# Повторный клик — новая подсказка и новый срок
	_panel_click(2)
	await frames(3)
	var re_on: bool = fpv.preview_active()
	await wait_ms(5600)
	verdict("B4 повторный клик — подсказка снова и снова гаснет через 5 с", re_on and not fpv.preview_active())
	_panel_click(0)    # [1], расстановка 1 → снова 0 не нужна; вернём front ниже
	await frames(3)
	sm.formation_front = 0
	# Потерянное отпускание: «растяг» без зажатой ПКМ (отпускание съела панель)
	sm._rmb_down = true
	sm._rmb_dragging = true
	sm._rmb_press_over_ui = false
	sm._fp_last = Vector2(-1e9, -1e9)
	sm._fp_pending = true
	sm._fp_hint_t0 = -1
	await frames(3)
	var lost_on: bool = fpv.preview_active()
	await wait_ms(5600)
	verdict("B5 растяг, отпускание которого потерялось, гаснет через 5 с", lost_on and not fpv.preview_active(),
		"было видно=%s" % lost_on)
	# Живой растяг: ПКМ зажата (состояние Input) — подсказка не гаснет
	var pe := InputEventMouseButton.new()
	pe.button_index = MOUSE_BUTTON_RIGHT
	pe.pressed = true
	pe.button_mask = MOUSE_BUTTON_MASK_RIGHT
	pe.position = Vector2(-50000, -50000)
	Input.parse_input_event(pe)
	await frames(3)
	var held: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if not held:
		verdict("B6 headless: зажатую ПКМ в Input не поставить — живой растяг не проверен", false)
	else:
		sm._rmb_down = true
		sm._rmb_dragging = true
		sm._rmb_press_over_ui = false
		sm._rmb_world_start = a
		sm._rmb_screen_start = cam.unproject_position(a)
		sm._fp_mouse = cam.unproject_position(b)
		sm._fp_last = Vector2(-1e9, -1e9)
		sm._fp_pending = true
		await frames(3)
		var live_on: bool = fpv.preview_active()
		await wait_ms(6000)
		verdict("B6 живой растяг с зажатой ПКМ: подсказка видна и через 6 с", live_on and fpv.preview_active(),
			"в начале=%s" % live_on)
	sm._rmb_down = false
	var re := InputEventMouseButton.new()
	re.button_index = MOUSE_BUTTON_RIGHT
	re.pressed = false
	re.position = Vector2(-50000, -50000)
	Input.parse_input_event(re)
	await frames(3)
	sm._unhandled_input(re)
	await frames(2)
	verdict("B7 отпускание ПКМ гасит превью сразу", not fpv.preview_active())
	_Opt.form_hint_auto_off = false
	sm._rmb_down = false
	sm._rmb_dragging = false
	_panel_click(1)
	await frames(3)
	await wait_ms(5600)
	verdict("B8 без ручки form_hint_auto_off — подсказка висит, как раньше", fpv.preview_active())
	_Opt.form_hint_auto_off = true
	fpv.hide_all()
	sm.formation_mode = sm.FORM_WIDE
	sm.formation_front = 0
	main.set_process(true)
	if main._camera != null:
		(main._camera as Node).set_process(true)

# ── C. КНОПКА TAB ────────────────────────────────────────────────────────────
func _glow_max(tb: Button, n: int) -> Array:
	var best := 0
	var col := Color(0, 0, 0, 0)
	for _i in range(n):
		await get_tree().process_frame
		var sb: StyleBoxFlat = tb.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null and sb.shadow_size > best:
			best = sb.shadow_size
			col = sb.shadow_color
	return [best, col]

func _block_c(sp1: Array, sp2: Array, ar1: Array) -> void:
	print("\n═════ C. КНОПКА «TAB» ═════")
	verdict("C0 ручки tab_glow_once и tab_cycle_close включены", _Opt.tab_glow_once and _Opt.tab_cycle_close)
	hud._tab_used = false
	await _select(sp1)
	verdict("C1 один отряд — кнопки «Tab» нет (Tab тут ничего не делает)",
		hud._tab_btn == null or not hud._tab_btn.visible)
	var mixed: Array = sp1 + ar1
	await _select(mixed)
	var tb: Button = hud._tab_btn
	var vis: bool = tb != null and is_instance_valid(tb) and tb.visible
	verdict("C2 два рода — кнопка «Tab» видна", vis, "нижняя панель %s, полоса родов %s" % [
		hud._bottom_panel.visible, hud._overbar.visible])
	if not vis:
		return
	var ob: Rect2 = hud._overbar.get_global_rect()
	var br: Rect2 = tb.get_global_rect()
	verdict("C3 без нижней панели кнопка стоит над полосой родов", absf(br.position.x - ob.position.x) < 2.0
		and br.end.y <= ob.position.y + 0.5 and br.end.y > ob.position.y - 14.0, "кнопка %s, полоса %s" % [br, ob])
	var g: Array = await _glow_max(tb, 90)
	var gc: Color = g[1]
	verdict("C4 до первого Tab кнопка мигает жёлтым", int(g[0]) >= 6 and gc.r > 0.9 and gc.g > 0.75 and gc.b < 0.4 and gc.a > 0.5,
		"тень %d, цвет %s" % [int(g[0]), gc])
	await _tab()
	await frames(2)
	var e1: String = hud._expanded_type
	var bpr: Rect2 = hud._bottom_panel.get_global_rect()
	var ob1: Rect2 = hud._overbar.get_global_rect()
	verdict("C5 Tab поднял верхнюю панель родов над нижней панелью", e1 != "" and hud._bottom_panel.visible
		and hud._overbar.visible and ob1.end.y <= bpr.position.y + 0.5, "род «%s», полоса %s, панель %s" % [e1, ob1, bpr])
	verdict("C6 пока верхняя панель поднята — кнопки «Tab» нет", not tb.visible)
	await _tab()
	await frames(2)
	var e2: String = hud._expanded_type
	verdict("C7 второй Tab — следующий род, кнопки по-прежнему нет", e2 != "" and e2 != e1 and not tb.visible,
		"%s → %s" % [e1, e2])
	await _tab()
	await frames(3)
	verdict("C8 третий Tab опустил панель: вся армия, кнопка «Tab» снова видна",
		hud._expanded_type == "" and sm.selected_units.size() == mixed.size() and tb.visible,
		"род «%s», выделено %d из %d" % [hud._expanded_type, sm.selected_units.size(), mixed.size()])
	var g2: Array = await _glow_max(tb, 60)
	verdict("C9 после первого Tab — без жёлтого свечения", int(g2[0]) == 0, "тень %d" % int(g2[0]))
	# Два отряда одного рода — нижняя панель есть, кнопка над ней, свечения нет
	await _select(sp1 + sp2)
	var vis2: bool = tb.visible
	var pr: Rect2 = hud._bottom_panel.get_global_rect()
	var br2: Rect2 = tb.get_global_rect()
	verdict("C10 два отряда одного рода — кнопка над нижней панелью", vis2 and hud._bottom_panel.visible
		and absf(br2.position.x - pr.position.x) < 2.0 and br2.end.y <= pr.position.y + 0.5, "кнопка %s, панель %s" % [br2, pr])
	var g3: Array = await _glow_max(tb, 40)
	verdict("C11 новое выделение в той же партии — свечение не вернулось", int(g3[0]) == 0)
	tb.pressed.emit()
	await frames(3)
	verdict("C12 нажатие кнопки = Tab: карточки отрядов, кнопка спрятана", hud._expanded_type == "spearman" and not tb.visible)
	await _tab()
	await frames(3)
	verdict("C13 повторный Tab свернул — кнопка снова видна", hud._expanded_type == "" and tb.visible)
	# Без ручки tab_cycle_close — Tab по родам идёт по кругу (прежнее)
	_Opt.tab_cycle_close = false
	await _select(mixed)
	await _tab()
	var r1: String = hud._expanded_type
	await _tab()
	await _tab()
	verdict("C14 без tab_cycle_close: третий Tab — снова первый род (круг)", hud._expanded_type == r1 and r1 != "",
		"%s / %s" % [r1, hud._expanded_type])
	_Opt.tab_cycle_close = true
	# Без ручки tab_glow_once — свечение всегда
	_Opt.tab_glow_once = false
	await _select([])
	await _select(sp1 + sp2)
	var g4: Array = await _glow_max(tb, 60)
	verdict("C15 без tab_glow_once — кнопка светится всегда (прежнее)", tb.visible and int(g4[0]) >= 4)
	_Opt.tab_glow_once = true
