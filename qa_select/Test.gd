extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД ВЫДЕЛЕНИЯ (ТЗ 27.11.2026): клик по бойцу плотного строя, рамка,
## небрежный клик, настоящий ввод мыши, кто съедает клик
## ═══════════════════════════════════════════════════════════════════════════
##   A — ЛКМ по фигуре КАЖДОГО бойца строя (колено / туловище / голова) выбирает
##       его отряд, на трёх зумах;
##   B — ЛКМ по траве рядом со строем никого не выбирает;
##   C — два отряда вплотную: клик по бойцу одного не выбирает другой; свой
##       сильнее чужого под тем же курсором;
##   D — рамка: вокруг строя, по туловищам, небрежный клик-рамка 8-20 px, рамка
##       по траве, отпускание над панелью;
##   E — настоящий ввод (push_input): клик, рамка, рамка с отпусканием над
##       панелью; карта экрана «контрол под курсором, которого нет в point_over_ui».
## Запуск: godot --headless --path . res://qa_select/Test.tscn -- [only=abcde]
##   A/B: -- knob=lmb_pick_figure:false knob=box_select_figure:false

const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const PICK := Constants.LAYER_UNITS | Constants.LAYER_BUILDINGS

var main = null
var sm = null
var hud = null
var cam: Camera3D = null
var _only := "abcde"
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false
var _base := Vector3.ZERO

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 500 с")
		_finish())
	add_child(dog)
	dog.start()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_select: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _unit(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	u.set_tick(false)
	return u

## Строй cols × rows с шагом step (0.55 — уставной интервал)
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, step: float = 0.55) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _unit(kind, fac, at + Vector3(float(i % cols) * step, 0.0, float(i / cols) * step))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _wipe(list: Array) -> void:
	for u in list:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			(u as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(u as Unit).sync_row()

func _sel_sids() -> Dictionary:
	var out: Dictionary = {}
	for u in sm.selected_units:
		if is_instance_valid(u) and u is Unit:
			out[(u as Unit).squad_id] = true
	return out

func _scr(world: Vector3) -> Vector2:
	return cam.unproject_position(world)

func _click(scr: Vector2) -> void:
	sm._clear_selection()
	sm._last_lmb_click_id = 0
	sm._handle_single_click(scr, false)

func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = main.selection_manager
	hud = main.hud
	cam = sm.camera
	var ford: Vector3 = main.ford_point()
	_base = Vector3(ford.x - 90.0, 0.0, ford.z + 40.0)
	main._clear_trees(_base, 70.0)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	await pframes(10)
	main.set_process(false)
	cam.set_process(false)
	if "a" in _only: await _a_dense()
	if "b" in _only: await _b_grass()
	if "c" in _only: await _c_neighbours()
	if "d" in _only: await _d_box()
	if "e" in _only: await _e_real()
	_finish()

func _look(at: Vector3, h: float) -> void:
	cam.jump_to(at, h)
	cam._update_position()
	await frames(4)

func _a_dense() -> void:
	print("\n═════ A. КЛИК ПО БОЙЦУ ПЛОТНОГО СТРОЯ ═════")
	var at := _base + Vector3(20.0, 0.0, 10.0)
	for kind in ["spearman", "warrior", "archer", "horseman"]:
		var cols: int = 10
		var step: float = 0.55 if kind != "horseman" else 1.1
		var men: Array = _squad(kind, F, at, 30, cols, step)
		await pframes(4)
		var sid: int = (men[0] as Unit).squad_id
		for h in [22.0, 45.0, 88.0]:
			await _look(at + Vector3(2.5, 0.0, 0.8), h)
			var tried := 0
			var hit := 0
			var none := 0
			for u in men:
				var p: Vector3 = (u as Unit).global_position
				for dy in [0.3, 0.9, 1.4]:
					tried += 1
					_click(_scr(p + Vector3(0.0, dy, 0.0)))
					if _sel_sids().has(sid):
						hit += 1
					elif sm.selected_units.is_empty():
						none += 1
			verdict("A %s, зум %d: клик по фигуре выбирает отряд" % [kind, int(h)], hit == tried,
				"%d из %d (мимо всех %d), отброшено строгой рамкой %d" % [hit, tried, none, sm.lmb_miss_drops])
			sm.lmb_miss_drops = 0
		sm._clear_selection()
		_wipe(men)
		await pframes(4)

func _b_grass() -> void:
	print("\n═════ B. КЛИК ПО ТРАВЕ У СТРОЯ ═════")
	var at := _base + Vector3(-20.0, 0.0, 10.0)
	var men: Array = _squad("spearman", F, at, 30, 10)
	await pframes(4)
	await _look(at + Vector3(2.5, 0.0, 0.8), 45.0)
	var hits := 0
	var tried := 0
	# Строй занимает x 0..4.95, z 0..1.1; трава — в 2.5-4 м от крайних бойцов
	for off in [Vector3(-3.0, 0, 0.5), Vector3(8.0, 0, 0.5), Vector3(2.5, 0, 4.5), Vector3(2.5, 0, -4.5),
			Vector3(-2.5, 0, -2.5), Vector3(7.5, 0, 3.5)]:
		tried += 1
		_click(_scr(at + off))
		if not sm.selected_units.is_empty():
			hits += 1
			print("    выбрал при смещении %s" % str(off))
	verdict("B1 клик по траве в 2.5-4 м от строя никого не выбирает", hits == 0, "выбрал в %d из %d" % [hits, tried])
	sm._clear_selection()
	_wipe(men)
	await pframes(4)

func _c_neighbours() -> void:
	print("\n═════ C. СОСЕДНИЕ ОТРЯДЫ ═════")
	var at := _base + Vector3(20.0, 0.0, -20.0)
	var a: Array = _squad("spearman", F, at, 30, 10)
	var b: Array = _squad("warrior", F, at + Vector3(0.0, 0.0, 3.0), 30, 10)
	var c: Array = _squad("archer", F, at + Vector3(6.5, 0.0, 0.0), 30, 10)
	await pframes(4)
	await _look(at + Vector3(4.0, 0.0, 1.5), 45.0)
	var wrong := 0
	var miss := 0
	var tried := 0
	for grp in [a, b, c]:
		var sid: int = (grp[0] as Unit).squad_id
		for u in grp:
			tried += 1
			_click(_scr((u as Unit).global_position + Vector3(0.0, 0.8, 0.0)))
			var s: Dictionary = _sel_sids()
			if s.is_empty():
				miss += 1
			elif not s.has(sid):
				wrong += 1
	verdict("C1 клик по туловищу бойца выбирает ЕГО отряд", wrong == 0 and miss == 0,
		"чужой отряд %d, мимо %d из %d" % [wrong, miss, tried])
	sm._clear_selection()
	_wipe(b)
	_wipe(c)
	# Враг вплотную перед своим строем (ближе к камере): курсор на своём — свой
	var foes: Array = _squad("spearman", R, at + Vector3(0.0, 0.0, 1.7), 10, 10)
	var far_foes: Array = _squad("spearman", R, at + Vector3(0.0, 0.0, 5.0), 10, 10)
	await pframes(4)
	var own := 0
	tried = 0
	for i in range(10, 20):
		tried += 1
		_click(_scr((a[i] as Unit).global_position + Vector3(0.0, 1.0, 0.0)))
		if _sel_sids().has((a[0] as Unit).squad_id):
			own += 1
	verdict("C2 свой боец под курсором сильнее чужого, стоящего перед ним", own == tried, "%d из %d" % [own, tried])
	var rec := 0
	for i in range(10):
		_click(_scr((far_foes[i] as Unit).global_position + Vector3(0.0, 0.8, 0.0)))
		if sm.selected_units.is_empty() and not sm.recon_units.is_empty():
			rec += 1
	verdict("C3 клик по чужому (своих под курсором нет) — карточка врага", rec >= 8, "%d из 10" % rec)
	sm.clear_recon()
	sm._clear_selection()
	_wipe(a)
	_wipe(foes)
	_wipe(far_foes)
	await pframes(4)

func _bbox(men: Array, top: float) -> Rect2:
	var r := Rect2(_scr((men[0] as Unit).global_position), Vector2.ZERO)
	for u in men:
		r = r.expand(_scr((u as Unit).global_position))
		r = r.expand(_scr((u as Unit).global_position + Vector3(0.0, top, 0.0)))
	return r

func _d_box() -> void:
	print("\n═════ D. РАМКА ═════")
	var at := _base + Vector3(-20.0, 0.0, -20.0)
	var a: Array = _squad("spearman", F, at, 30, 10)
	var b: Array = _squad("archer", F, at + Vector3(9.0, 0.0, 0.0), 30, 10)
	await pframes(4)
	await _look(at + Vector3(6.0, 0.0, 0.5), 45.0)
	var sa: int = (a[0] as Unit).squad_id
	var sb: int = (b[0] as Unit).squad_id
	var ra: Rect2 = _bbox(a, 1.6)
	sm._clear_selection()
	sm._handle_box_select(ra.position - Vector2(6, 6), ra.end + Vector2(6, 6), false)
	verdict("D1 рамка вокруг строя выбирает его и только его", _sel_sids().has(sa) and not _sel_sids().has(sb), str(_sel_sids().keys()))
	# Рамка только по туловищам/головам заднего ряда — ступни вне рамки
	var top_row: Array = a.slice(0, 10)
	var feet: Rect2 = _bbox(top_row, 0.0)
	var up: float = (_scr((a[0] as Unit).global_position) - _scr((a[0] as Unit).global_position + Vector3(0, 1.0, 0))).y
	sm._clear_selection()
	sm._handle_box_select(Vector2(feet.position.x, feet.position.y - up * 1.3), Vector2(feet.end.x, feet.position.y - up * 0.35), false)
	verdict("D2 рамка по туловищам (ступни вне рамки) выбирает отряд", _sel_sids().has(sa), "px на метр роста %.1f" % up)
	# Небрежный клик: мышь уехала на 8-20 px между нажатием и отпусканием
	var ok := 0
	var tried := 0
	for i in [3, 14, 27]:
		for d in [Vector2(8, 0), Vector2(-12, 6), Vector2(5, -18), Vector2(14, 14)]:
			tried += 1
			var p: Vector2 = _scr((a[i] as Unit).global_position + Vector3(0.0, 0.9, 0.0))
			sm._clear_selection()
			sm._handle_box_select(p, p + d, false)
			if _sel_sids().has(sa):
				ok += 1
	verdict("D3 небрежный клик (сдвиг 8-20 px) по бойцу выбирает отряд", ok == tried, "%d из %d" % [ok, tried])
	# Рамка по траве — никого, прежнее выделение снято
	sm._clear_selection()
	sm._select(a[0])
	var g0: Vector2 = _scr(at + Vector3(2.0, 0.0, 6.0))
	sm._handle_box_select(g0, g0 + Vector2(120, 60), false)
	verdict("D4 рамка по траве снимает выделение", sm.selected_units.is_empty(), "выбрано %d" % sm.selected_units.size())
	# Обе группы одной рамкой
	var rb: Rect2 = _bbox(b, 1.6)
	sm._handle_box_select(ra.position - Vector2(4, 4), rb.end + Vector2(4, 4), false)
	verdict("D5 одна рамка на два отряда выбирает оба", _sel_sids().has(sa) and _sel_sids().has(sb), str(_sel_sids().keys()))
	# Рамка, отпущенная над нижней панелью (панель отряда открыта, строй над ней)
	var pr: Rect2 = await _above_panel(a)
	if pr.size.x > 4.0:
		ra = _bbox(a, 1.6)
		var endp := Vector2(ra.end.x + 8.0, pr.position.y + pr.size.y * 0.5)
		sm._handle_box_select(ra.position - Vector2(6, 6), endp, false)
		verdict("D6 рамка от поля до панели (отпускание над панелью) выбирает отряд", _sel_sids().has(sa) and hud.point_over_ui(endp),
			"панель %s, конец %s, над панелью=%s" % [str(pr), str(endp), str(hud.point_over_ui(endp))])
		var keep: int = sm.selected_units.size()
		sm._handle_box_select(Vector2(pr.end.x - 40.0, ra.position.y - 120.0), Vector2(pr.end.x - 10.0, pr.position.y + 20.0), false)
		verdict("D7 пустая рамка, отпущенная над панелью, выделение не снимает", sm.selected_units.size() == keep and keep > 0, "было %d, стало %d" % [keep, sm.selected_units.size()])
	else:
		verdict("D6 рамка от поля до панели", false, "нижняя панель не открыта")
	sm._clear_selection()
	_wipe(a)
	_wipe(b)
	await pframes(4)

func _mouse(pos: Vector2, pressed: bool, btn: int = MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if pressed else 0)
	get_tree().root.push_input(e, true)

func _move(pos: Vector2, rel: Vector2, held: bool) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if held else 0)
	get_tree().root.push_input(e, true)

func _real_click(p: Vector2) -> void:
	_move(p, Vector2.ZERO, false)
	await frames(1)
	_mouse(p, true)
	await frames(1)
	_mouse(p, false)
	await frames(2)

func _real_drag(a: Vector2, b: Vector2) -> void:
	_move(a, Vector2.ZERO, false)
	await frames(1)
	_mouse(a, true)
	await frames(1)
	for i in range(1, 9):
		var p: Vector2 = a.lerp(b, float(i) / 8.0)
		Input.action_press("ui_select") if false else null
		_move(p, (b - a) / 8.0, true)
		await frames(1)
	_mouse(b, false)
	await frames(2)

func _e_real() -> void:
	print("\n═════ E. НАСТОЯЩИЙ ВВОД ═════")
	var at := _base + Vector3(20.0, 0.0, 35.0)
	var a: Array = _squad("spearman", F, at, 30, 10)
	await pframes(4)
	# Строй — правее центра кадра (левую часть экрана в headless накрывает мини-карта)
	await _look(at + Vector3(-3.0, 0.0, 0.5), 45.0)
	var sa: int = (a[0] as Unit).squad_id
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units)
	await frames(2)
	var ok := 0
	var tried := 0
	for i in [2, 7, 15, 22, 29]:
		tried += 1
		sm._clear_selection()
		GameManager.on_selection_changed(sm.selected_units)
		await frames(1)
		await _real_click(_scr((a[i] as Unit).global_position + Vector3(0.0, 0.9, 0.0)))
		if _sel_sids().has(sa):
			ok += 1
	verdict("E1 настоящий ЛКМ по бойцу выбирает отряд (панель закрыта/открыта)", ok == tried, "%d из %d" % [ok, tried])
	var ra: Rect2 = _bbox(a, 1.6)
	sm.clear_selection()
	await frames(2)
	await _real_drag(ra.position - Vector2(10, 10), ra.end + Vector2(10, 10))
	verdict("E2 настоящая рамка вокруг строя выбирает его", _sel_sids().has(sa), "рамка видна после отпускания=%s" % str(sm.drag_rect_ui.visible))
	# Панель отряда открыта: рамка заново, отпускание над панелью
	var pr: Rect2 = await _above_panel(a)
	if pr.size.x > 4.0:
		ra = _bbox(a, 1.6)
		var endp := Vector2(ra.end.x + 8.0, pr.position.y + pr.size.y * 0.5)
		sm._clear_selection()
		await _real_drag(ra.position - Vector2(10, 10), endp)
		verdict("E3 настоящая рамка с отпусканием над панелью выбирает отряд", _sel_sids().has(sa) and hud.point_over_ui(endp),
			"панель %s, конец %s, над панелью=%s" % [str(pr), str(endp), str(hud.point_over_ui(endp))])
		verdict("E4 после жеста рамка убрана с экрана", not sm.drag_rect_ui.visible)
	else:
		verdict("E3 рамка с отпусканием над панелью", false, "нижняя панель не открыта")
	# ── Карта экрана: кто получит клик ───────────────────────────────────────
	for mode in ["выделен отряд", "ничего не выделено"]:
		if mode == "ничего не выделено":
			sm.clear_selection()
		else:
			sm._clear_selection()
			sm._select(a[0])
			GameManager.on_selection_changed(sm.selected_units)
		await frames(3)
		var eaten: Dictionary = {}
		var total := 0
		var ui := 0
		var hidden := 0
		var y := 8.0
		while y < 720.0:
			var x := 8.0
			while x < 1280.0:
				total += 1
				var p := Vector2(x, y)
				_move(p, Vector2.ZERO, false)
				var c: Control = get_viewport().gui_get_hovered_control()
				var over: bool = hud.point_over_ui(p)
				if over:
					ui += 1
				if c != null and not over:
					hidden += 1
					var nm: String = "%s (%s)" % [str(c.get_path()).right(70), c.get_class()]
					eaten[nm] = int(eaten.get(nm, 0)) + 1
				x += 16.0
			y += 16.0
		print("  [%s] точек %d: интерфейс по point_over_ui %d (%.0f %%), контрол под курсором ВНЕ point_over_ui %d (%.1f %%)" % [
			mode, total, ui, 100.0 * ui / total, hidden, 100.0 * hidden / total])
		var keys: Array = eaten.keys()
		keys.sort_custom(func(k1, k2): return int(eaten[k1]) > int(eaten[k2]))
		for k in keys.slice(0, 12):
			print("      %5d  %s" % [int(eaten[k]), k])
	_move(Vector2(900, 300), Vector2.ZERO, false)
	sm._clear_selection()
	_wipe(a)
	await pframes(4)

## Выделить отряд (панель отряда открыта) и поставить камеру так, чтобы строй
## стоял на экране прямо над панелью. Ответ — прямоугольник панели
func _above_panel(men: Array) -> Rect2:
	sm._clear_selection()
	sm._select(men[0])
	GameManager.on_selection_changed(sm.selected_units)
	await frames(4)
	var panel: Control = hud._bottom_panel
	if panel == null or not panel.visible:
		return Rect2()
	var pr: Rect2 = panel.get_global_rect()
	for _k in range(3):
		var r: Rect2 = _bbox(men, 1.6)
		var want := Vector2(pr.position.x + pr.size.x * 0.5 - r.size.x * 0.5 - 20.0, pr.position.y - 90.0)
		var d: Vector2 = r.get_center() - want
		if d.length() < 6.0:
			break
		var c: Vector3 = (men[0] as Unit).global_position
		var w0: Vector3 = cam.project_position(_scr(c), 40.0)
		var w1: Vector3 = cam.project_position(_scr(c) + d, 40.0)
		var sh: Vector3 = w1 - w0
		var dirn: Vector3 = cam.project_ray_normal(_scr(c))
		# сдвиг фокуса по земле: проекция экранного сдвига на плоскость y = const
		if absf(dirn.y) > 1e-4:
			sh -= dirn * (sh.y / dirn.y)
		cam.jump_to(cam._focus + sh if "_focus" in cam else c + sh, 45.0)
		cam._update_position()
		await frames(3)
		pr = panel.get_global_rect()
	return pr
