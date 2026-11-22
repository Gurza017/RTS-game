extends Node
## ═════════════════════════════════════════════════
## QA_TZ1118 — письма 18.11.2026 (шестое и седьмое). Headless.
##   A  овцеферма и рабочий: клик мимо фигуры рабочего внутри фермы — ферма,
##      по фигуре — рабочий; ферма моргает и щёлкает, рабочий моргает; палец
##      над рабочим; белого овала нет, светлеет сама ограда
##   B  «Come on!» рабочих чаще: каждый приказ стройки/фермы, каждый второй
##      приказ хода, своё окно COME_ON_GAP_SEC
##   C  кнопка постройки у лимита гаснет и загорается обратно (овцеферма,
##      кузница)
## Запуск: godot --headless --path . res://qa_tz1118/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _Cur := preload("res://scripts/CursorArt.gd")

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
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1118: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _place(b: Building, at: Vector3) -> void:
	b.faction = Constants.FACTION_PLAYER
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)

func _worker(at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES["worker"].instantiate()
	u.faction = Constants.FACTION_PLAYER
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	GameManager.add_to_squad(GameManager.new_squad(Constants.FACTION_PLAYER, "worker"), u)
	return u

func _screen(p: Vector3) -> Vector2:
	return get_viewport().get_camera_3d().unproject_position(p)

func _deselect() -> void:
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units)

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	sm = main.selection_manager
	hud = main.hud
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await frames(4)
	await _block_a()
	_block_b()
	await _block_c()
	_finish()

var _at := Vector3.ZERO
var _pen: Building = null

func _block_a() -> void:
	print("\n═════ A овцеферма и рабочий ═════")
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	_at = Vector3(a.x + 30.0, 0.0, a.z + 24.0)
	main._clear_area_of_resources(_at, 30.0)
	# Чужие и свои бойцы у площадки не нужны
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and Vector2((u as Node3D).global_position.x - _at.x,
				(u as Node3D).global_position.z - _at.z).length() < 40.0:
			(u as Unit).take_damage(1.0e12)
	_pen = _CSite.make_building("sheep_pen")
	_place(_pen, _at)
	await pframes(6)
	main.focus_camera_on(_at)
	await frames(6)
	main.set_process(false)
	if main._camera != null:
		(main._camera as Node).set_process(false)
	await frames(2)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var w := _worker(_at + Vector3(1.5, 0.0, 0.5))
	(w as Unit).set_tick(false)
	await pframes(3)
	var body: Vector2 = _screen(w.global_position + Vector3(0.0, 0.55, 0.0))
	var right: Vector3 = cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var beside: Vector2 = _screen(w.global_position + right * 0.62)
	var empty: Vector2 = _screen(_at + Vector3(-1.5, 0.0, -1.0))
	# База: без разделения клик рядом с фигурой берёт рабочего
	_Opt.pen_worker_split = false
	_deselect()
	sm._handle_single_click(beside, false)
	var base_worker: bool = sm.selected_units.has(w)
	_Opt.pen_worker_split = true
	_deselect()
	var fl0: int = int(_pen.accept_flashes)
	AudioManager._ui_last.clear()
	AudioManager.ui_last = ""
	sm._handle_single_click(beside, false)
	verdict("A1 клик рядом с фигурой рабочего внутри фермы — ферма (без правки — рабочий: %s)" % str(base_worker),
		sm.selected_units.has(_pen) and not sm.selected_units.has(w),
		"выделено %d, отдано ферме %d" % [sm.selected_units.size(), sm.pen_splits])
	verdict("A2 ферма по клику моргает белым и щёлкает", int(_pen.accept_flashes) == fl0 + 1
		and AudioManager._ui_last.has("click_base"),
		"морганий +%d, звук %s" % [int(_pen.accept_flashes) - fl0, AudioManager.ui_last])
	await frames(4)
	verdict("A2б вспышка идёт по материалу ограды", _pen.accept_flash_level() > 0.0,
		"flash %.2f" % _pen.accept_flash_level())
	_deselect()
	var acks0: int = sm.click_acks
	sm._handle_single_click(body, false)
	verdict("A3 клик по фигуре рабочего — рабочий, и он моргает", sm.selected_units.has(w)
		and not sm.selected_units.has(_pen) and sm.click_acks == acks0 + 1,
		"выделено %d" % sm.selected_units.size())
	_deselect()
	var k_body: int = sm.hover_cursor_kind(body)
	var k_empty: int = sm.hover_cursor_kind(empty)
	verdict("A4 курсор-палец над рабочим и над фермой", k_body == _Cur.FINGER and k_empty == _Cur.FINGER,
		"рабочий %d, ферма %d" % [k_body, k_empty])
	verdict("A5 под курсором на фигуре рабочего ферма не светится, на пустом месте — светится",
		sm.hover_pen(body) == null and sm.hover_pen(empty) == _pen)
	await get_tree().create_timer(0.6).timeout
	main._glow_pen = null
	main._update_pen_glow(empty)
	var ring = main.get("_pen_hl")
	var ring_on: bool = ring != null and is_instance_valid(ring) and (ring as Node3D).visible
	verdict("A6 белого овала нет, светлеет сама ограда", not ring_on and bool(_pen.hover_glow)
		and absf(_pen.accept_flash_level() - float(_pen.PEN_GLOW)) < 0.01,
		"овал %s, flash %.2f" % [str(ring_on), _pen.accept_flash_level()])
	main._update_pen_glow(body)
	verdict("A6б курсор ушёл на рабочего — ограда гаснет", not bool(_pen.hover_glow)
		and _pen.accept_flash_level() < 0.01)
	# Назначение на ферму: рабочие вне ограды, ПКМ-ветка _assign_pen_farmers
	var w2 := _worker(_at + Vector3(9.0, 0.0, 6.0))
	await pframes(2)
	_deselect()
	sm._select(w2)
	var fl1: int = int(_pen.accept_flashes)
	var n: int = sm._assign_pen_farmers(_pen)
	verdict("A7 назначение на ферму: ферма моргает, рабочий поставлен", n == 1 and int(_pen.accept_flashes) == fl1 + 1,
		"поставлено %d" % n)
	_deselect()

func _block_b() -> void:
	print("\n═════ B «Come on!» чаще ═════")
	var gap: float = AudioManager.COME_ON_GAP_SEC
	AudioManager._come_on_at = -999.0
	var v0: int = AudioManager.come_on_voices
	var r1: bool = AudioManager.worker_come_on(1000.0)
	var r2: bool = AudioManager.worker_come_on(1000.0 + gap * 0.5)
	var r3: bool = AudioManager.worker_come_on(1000.0 + gap + 0.1)
	verdict("B1 своё окно %.1f с: звучит, молчит внутри окна, звучит после" % gap, r1 and not r2 and r3,
		"%s %s %s" % [str(r1), str(r2), str(r3)])
	AudioManager._come_on_at = -999.0
	var first: bool = AudioManager.worker_build_ack()
	verdict("B2 приказ стройки/фермы — «Come on!» с первого же приказа (было — с третьего)", first)
	AudioManager._come_on_at = -999.0
	AudioManager._order_voice_n = 0
	var v1: int = AudioManager.come_on_voices
	for i in range(6):
		AudioManager.worker_ack("order", 5000.0 + float(i) * (gap + 0.5))
	verdict("B3 приказ хода рабочим — голос на каждый второй", AudioManager.come_on_voices - v1 == 3,
		"голосов %d из 6 приказов" % (AudioManager.come_on_voices - v1))
	_Opt.worker_voice_often = false
	AudioManager._build_ack_n = 0
	var old1: bool = AudioManager.worker_build_ack()
	_Opt.worker_voice_often = true
	verdict("B4 без ручки — прежнее «каждый третий»", not old1)
	verdict("B0 счётчик голосов рос", AudioManager.come_on_voices > v0)

func _btn(bid: String) -> Button:
	return hud.find_child("Build_" + bid, true, false) as Button

func _capped(b: Button) -> bool:
	return b != null and bool(b.get_meta("capped", false))

## Вид погашенной кнопки зависит от ручки build_cap_green (ТЗ 19.11.2026):
## зелёная приглушённая без знака запрета — или прежняя серая со знаком
func _dim_ok(b: Button) -> bool:
	# РАЗВОРОТ позднего письма 19.11: серая с замочком (build_cap_lock)
	if preload("res://scripts/perf_config.gd").build_cap_lock:
		return b.modulate.a > 0.99 and b.get_node_or_null("CapIcon") != null
	if preload("res://scripts/perf_config.gd").build_cap_green:
		return b.modulate.a > 0.99 and b.get_node_or_null("CapIcon") == null
	return b.modulate.a < 0.8 and b.get_node_or_null("CapIcon") != null

func _block_c() -> void:
	print("\n═════ C кнопка постройки у лимита ═════")
	# Крепость открывает постройки; в стенде её ставит стенд
	var has_keep := false
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle and (b as Castle).is_stronghold() and not (b as Castle).is_dead():
			has_keep = true
	if not has_keep:
		_place(_CSite.make_building("castle"), _at + Vector3(-30.0, 0.0, -20.0))
		await pframes(4)
	var w := _worker(_at + Vector3(12.0, 0.0, -8.0))
	await pframes(2)
	_deselect()
	sm._select(w)
	GameManager.on_selection_changed(sm.selected_units)
	await frames(3)
	var bp: Button = _btn("sheep_pen")
	var bs: Button = _btn("smithy")
	verdict("C0 кнопки овцефермы и кузницы есть и открыты", bp != null and bs != null
		and not bool(bp.get_meta("locked", false)) and not bool(bs.get_meta("locked", false)),
		"ферма %s, кузница %s" % [str(bp != null), str(bs != null)])
	if bp == null or bs == null:
		return
	var have: int = GameManager.sheep_pen_total(Constants.FACTION_PLAYER)
	verdict("C1 до лимита кнопки горят (ферм %d из %d)" % [have, _UCfg.SHEEP_PEN_MAX_COUNT],
		not _capped(bp) and bp.modulate.a > 0.99
		and _capped(bs) == GameManager.build_at_cap(Constants.FACTION_PLAYER, "smithy"))
	var extra: Array = []
	var i := 0
	while GameManager.sheep_pen_total(Constants.FACTION_PLAYER) < _UCfg.SHEEP_PEN_MAX_COUNT:
		var p: Building = _CSite.make_building("sheep_pen")
		_place(p, _at + Vector3(20.0 + float(i) * 14.0, 0.0, 20.0))
		extra.append(p)
		i += 1
	await get_tree().create_timer(0.5).timeout
	verdict("C2 ферм %d из %d — кнопка погасла: серая, полупрозрачная, знак запрета" % [
		GameManager.sheep_pen_total(Constants.FACTION_PLAYER), _UCfg.SHEEP_PEN_MAX_COUNT],
		_capped(bp) and _dim_ok(bp),
		"альфа %.2f, погашено кнопок %d" % [bp.modulate.a, hud.cap_dimmed])
	# Склад сменился — погашенная не перекрашивается в «хватает»
	ResourceManager.resources_changed.emit(Constants.FACTION_PLAYER)
	await frames(2)
	verdict("C3 смена склада погашенную не зажигает", _capped(bp) and _dim_ok(bp))
	GameManager.try_worker_build(w, "sheep_pen", [])
	verdict("C4 заказ у лимита отказан (режима размещения нет)", not bool(main.get("building_placement_active"))
		if main.get("building_placement_active") != null else true)
	if not extra.is_empty():
		(extra[0] as Building).take_damage(1.0e12)
		await pframes(4)
		await get_tree().create_timer(0.5).timeout
		verdict("C5 ферму снесли — кнопка загорелась снова", not _capped(bp) and bp.modulate.a > 0.99
			and bp.get_node_or_null("CapIcon") == null,
			"ферм %d" % GameManager.sheep_pen_total(Constants.FACTION_PLAYER))
	# Кузница: одна на сторону, заложенная тоже считается
	if not GameManager.build_at_cap(Constants.FACTION_PLAYER, "smithy"):
		verdict("C6 кузницы нет — кнопка горит", not _capped(bs) and bs.modulate.a > 0.99)
		_place(_CSite.make_building("smithy"), _at + Vector3(-14.0, 0.0, 22.0))
		await pframes(4)
		await get_tree().create_timer(0.5).timeout
	verdict("C7 кузница есть — кнопка погасла", _capped(bs) and _dim_ok(bs), "альфа %.2f" % bs.modulate.a)
	_deselect()
