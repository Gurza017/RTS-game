extends Node
## ═════════════════════════════════════════════════
## ОКОННЫЙ ПРОГОН ПЕСОЧНИЦЫ (письма 18.11.2026): три подсказки вживую
## (Tab, фронт [1]/[2], Backspace) настоящим вводом, подсветка и моргание
## овцефермы, погасшие кнопки построек у лимита. Снимки — глазами, плюс
## вердикты по состоянию.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##   res://qa_tz1118/Shot.tscn -- --out=<папка> bg=1

const _GS := preload("res://scripts/game_settings.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var _out: String = "user://tz1118"
var main = null
var sm = null
var hud = null
var tt = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
		elif s == "mode=pen":
			_pen_mode = true
	DirAccess.make_dir_recursive_absolute(_out)
	get_tree().create_timer(200.0).timeout.connect(func():
		print("  СТОРОЖ: прогон не завершился за 200 с")
		_finish())
	call_deferred("_run")

var _pen_mode := false

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_tz1118/Shot: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, nm])
	print("  снимок %s/%s.png" % [_out, nm])

func _mouse_btn(pos: Vector2, btn: int, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	get_tree().root.push_input(e, true)

func _mouse_move(pos: Vector2, rel: Vector2, mask: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = mask
	get_tree().root.push_input(e, true)

func _key(code: Key) -> void:
	for p in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = p
		get_tree().root.push_input(e, true)

func _moving(units: Array) -> int:
	var n := 0
	for u in units:
		if u != null and is_instance_valid(u) and (u as Unit).state == Unit.State.MOVING:
			n += 1
	return n

func _run() -> void:
	if _pen_mode:
		await _run_pen()
		return
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	var sb = main.get("dev_sandbox")
	sm = main.selection_manager
	hud = main.hud
	tt = hud.tutorial_tips
	tt.hold_sec = 0.0
	tt.gap_sec = 0.0
	if sb == null or tt == null:
		print("  песочница или узел подсказок не поднялись")
		_finish()
		return
	_GS._tutorial_tips = true
	var c: Vector3 = sb.center
	var sids: Array = []
	for i in range(4):
		sids.append(sb.spawn("spearman", 0, c + Vector3(-6.0 + float(i) * 7.0, 0.0, 6.0), 0, Vector3(0.0, 0.0, -1.0)))
	await frames(10)
	main.focus_camera_on(c)
	await frames(10)
	var vp: Vector2 = get_viewport().get_visible_rect().size
	print("  окно %s" % str(vp))
	# ── 1. Tab: четыре отряда пехоты в выделении ──
	var all: Array = []
	for sid in sids:
		for m in (GameManager.squads[sid]["members"] as Array):
			sm._select_one(m)
			all.append(m)
	GameManager.on_selection_changed(sm.selected_units)
	await wait(0.7)
	verdict("1а четыре отряда пехоты — табличка Tab слева, свёрнутая", tt.current() == "tab" and not tt.is_open(),
		"сейчас «%s»" % tt.current())
	await _shot("1_tab_chip")
	var pr: Rect2 = (tt.plaque as Control).get_global_rect() if tt.plaque != null else Rect2()
	# Клик настоящим вводом по табличке — разворачивается
	_mouse_btn(pr.get_center(), MOUSE_BUTTON_LEFT, true)
	_mouse_btn(pr.get_center(), MOUSE_BUTTON_LEFT, false)
	await frames(6)
	verdict("1б клик по табличке разворачивает её, выделение цело", tt.is_open() and sm.selected_units.size() == all.size(),
		"выделено %d из %d" % [sm.selected_units.size(), all.size()])
	await _shot("1_tab_open")
	tt._plaque_close(true)
	await frames(4)
	# ── 2. Растяг ПКМ: жёлтая сетка и окно [1]/[2] ──
	var p0 := Vector2(vp.x * 0.55, vp.y * 0.34)
	var p1 := Vector2(vp.x * 0.86, vp.y * 0.40)
	_mouse_btn(p0, MOUSE_BUTTON_RIGHT, true)
	for k in range(1, 9):
		var p: Vector2 = p0.lerp(p1, float(k) / 8.0)
		_mouse_move(p, (p1 - p0) / 8.0, MOUSE_BUTTON_MASK_RIGHT)
		await frames(1)
	await wait(0.6)
	var fr = tt.get("_front")
	var fr_on: bool = fr != null and is_instance_valid(fr) and (fr as Control).visible
	verdict("2а растяг ПКМ: окно «[1] широкий / [2] глубокий» на экране", bool(sm._rmb_drag_active()) and fr_on,
		"растяг %s, окно %s, строй %d" % [str(sm._rmb_drag_active()), str(fr_on), int(sm.formation_mode)])
	await _shot("2_front_mode1")
	var m0: int = int(sm.formation_mode)
	_key(KEY_2 if m0 != 2 else KEY_1)
	await wait(0.4)
	verdict("2б клавиша строя во время растяга переключает строй и подсветку схемы", int(sm.formation_mode) != m0,
		"строй %d → %d" % [m0, int(sm.formation_mode)])
	await _shot("2_front_mode2")
	_mouse_btn(p1, MOUSE_BUTTON_RIGHT, false)
	await wait(0.5)
	fr = tt.get("_front")
	verdict("2в отпустили ПКМ — окно ушло, отряды пошли", not (fr != null and is_instance_valid(fr) and (fr as Control).visible)
		and _moving(all) > 0, "идут %d из %d" % [_moving(all), all.size()])
	# ── 3. Backspace: табличка и сама остановка ──
	await wait(0.6)
	verdict("3а отряды в движении — табличка Backspace слева", tt.current() == "backspace", "сейчас «%s»" % tt.current())
	await _shot("3_backspace_chip")
	tt.expand()
	await frames(6)
	await _shot("3_backspace_open")
	var mv0: int = _moving(all)
	_key(KEY_BACKSPACE)
	await wait(0.5)
	verdict("3б Backspace настоящей клавишей останавливает армию", mv0 > 0 and _moving(all) == 0,
		"шли %d → идут %d" % [mv0, _moving(all)])
	tt._plaque_close(true)
	_finish()

## Обычная партия (не песочница): овцеферма под курсором, моргание, панель
## рабочего с погашенной кнопкой
func _run_pen() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	sm = main.selection_manager
	hud = main.hud
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var nn = main.get(k)
		if nn != null and is_instance_valid(nn):
			nn.set_process(false)
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	var at := Vector3(a.x + 30.0, 0.0, a.z + 24.0)
	main._clear_area_of_resources(at, 34.0)
	var keep: Building = _CSite.make_building("castle")
	keep.faction = Constants.FACTION_PLAYER
	main.world_add(keep)
	keep.global_position = at + Vector3(-34.0, 0.0, -24.0)
	var pens: Array = []
	for i in range(_UCfg.SHEEP_PEN_MAX_COUNT):
		var pen: Building = _CSite.make_building("sheep_pen")
		pen.faction = Constants.FACTION_PLAYER
		pen.set("stock_on_ready", true)
		main.world_add(pen)
		pen.global_position = at + Vector3(float(i - 1) * 9.0, 0.0, 0.0)
		pens.append(pen)
	var w: Unit = Building.PRELOAD_SCENES["worker"].instantiate()
	w.faction = Constants.FACTION_PLAYER
	main.world_add(w)
	w.global_position = at + Vector3(1.5, 0.0, 0.5)
	w.sync_row()
	GameManager.add_to_squad(GameManager.new_squad(Constants.FACTION_PLAYER, "worker"), w)
	await frames(10)
	main.focus_camera_on(at)
	await frames(20)
	main.set_process(false)
	if main._camera != null:
		(main._camera as Node).set_process(false)
	await frames(4)
	await _shot("4_pen_plain")
	(pens[1] as Building).set_hover_glow(true)
	await frames(4)
	await _shot("4_pen_hover")
	(pens[1] as Building).flash_accept()
	await wait(0.14)
	await _shot("4_pen_flash")
	(pens[1] as Building).set_hover_glow(false)
	sm._select(w)
	GameManager.on_selection_changed(sm.selected_units)
	await wait(0.5)
	var bp := hud.find_child("Build_sheep_pen", true, false) as Button
	verdict("4 три фермы из трёх — кнопка овцефермы погашена", bp != null and bool(bp.get_meta("capped", false)))
	await _shot("4_worker_panel_capped")
	_finish()
