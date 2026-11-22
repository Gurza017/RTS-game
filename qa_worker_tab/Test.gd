extends Node

## СТЕНД: ПАЧКА РАБОЧИХ ПО TAB (ТЗ 19.11.2026)
## Выделено 6 рабочих → Tab раскладывает карточки → клик по карточке — один
## рабочий → приказ (ход/рубка, «В замок», стройка) → он выпадает, счётчик
## 6→5→…, выделение — остаток; один остался — пачка закрыта; повторный Tab
## собирает пачку; чужое выделение пачку закрывает. SCRIPT ERROR — ноль.
## Запуск: godot --headless --path . res://qa_worker_tab/Test.tscn

var main: Node = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(180.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("═════ ИТОГ qa_worker_tab: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

func _tab(hud) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = true
	hud._input(e)
	await get_tree().process_frame

func _select(sm, list: Array) -> void:
	sm._clear_selection()
	for w in list:
		sm._select_one(w)
	GameManager.on_selection_changed(sm.selected_units)
	await get_tree().process_frame

func _cards(hud) -> int:
	if hud._wpack_row == null or not is_instance_valid(hud._wpack_row) or not hud._wpack_bar.visible:
		return 0
	var n := 0
	for c in hud._wpack_row.get_children():
		if not c.is_queued_for_deletion():
			n += 1
	return n

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(30):
		await get_tree().physics_frame
	var hud = main.hud
	var sm: SelectionManager = main.selection_manager
	var ws: Array = []
	for w in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if w is Worker and not (w as Worker).is_dead():
			ws.append(w)
	var at: Vector3 = main.PLAYER_BASE_ANCHOR + Vector3(12.0, 0.0, 12.0)
	while ws.size() < 6:
		var nw: Worker = Building.PRELOAD_SCENES["worker"].instantiate()
		nw.faction = Constants.FACTION_PLAYER
		main.world_add(nw)
		nw.global_position = Vector3(at.x + ws.size(), GameManager.get_terrain_height(at.x, at.z), at.z)
		nw.sync_row()
		GameManager.add_to_squad(GameManager.new_squad(Constants.FACTION_PLAYER, "worker"), nw)
		ws.append(nw)
	ws = ws.slice(0, 6)
	await _select(sm, ws)
	verdict("A0 выделено 6 рабочих", sm.selected_units.size() == 6, "%d" % sm.selected_units.size())
	await _tab(hud)
	verdict("A1 Tab разложил пачку: 6 карточек", hud.wpack_active() and _cards(hud) == 6, "карточек %d" % _cards(hud))
	verdict("A2 выделение не сломано — все 6", sm.selected_units.size() == 6, "%d" % sm.selected_units.size())
	verdict("A3 полоса пачки числится интерфейсом (клик не уходит в мир)",
		hud._focus_panels().has(hud._wpack_bar))
	# ── поштучная раздача ──
	var tree_node: Node = null
	for r in get_tree().get_nodes_in_group("resources"):
		if r is ResourceNode and is_instance_valid(r):
			tree_node = r
			break
	var expect := 6
	var sent: Array = []
	var step := 0
	while hud.wpack_active():
		var live: Array = hud.wpack_members()
		hud._wpack_card_pressed(0)
		await get_tree().process_frame
		var picked = hud._wpack_pick
		var one_ok: bool = sm.selected_units.size() == 1 and sm.selected_units[0] == picked
		# приказ: рубка / «В замок» / ход — разными путями
		match step % 3:
			0:
				if tree_node != null:
					(picked as Worker).command_gather(tree_node)
				else:
					(picked as Worker).command_move(at + Vector3(20, 0, 0))
				sm._wpack_note()
			1:
				hud._on_workers_shelter([picked])
				if hud.wpack_members().has(picked):
					sm._wpack_note()     # замка нет — приказ всё равно отдан
			2:
				(picked as Worker).command_move(at + Vector3(-20, 0, 5))
				sm._wpack_note()
		await get_tree().process_frame
		expect -= 1
		sent.append(picked)
		var sel_has: bool = sm.selected_units.has(picked)
		var rem: int = hud.wpack_members().size() if hud.wpack_active() else sm.selected_units.size()
		verdict("B%d выбран 1, после приказа выпал: осталось %d, в выделении его нет" % [step + 1, expect],
			one_ok and not sel_has and rem == expect and sm.selected_units.size() == expect,
			"выбран1=%s, в выделении=%s, пачка/выделение %d/%d" % [one_ok, sel_has, rem, sm.selected_units.size()])
		step += 1
		if step > 8:
			break
	verdict("B9 пачка разобрана до одного и закрыта чисто", not hud.wpack_active() and sm.selected_units.size() == 1
		and _cards(hud) == 0, "активна=%s, выделено %d" % [hud.wpack_active(), sm.selected_units.size()])
	# общий клик по оставшемуся не трогает выпавших: проверяем, что выпавшие не в выделении
	var leak := 0
	for s in sent:
		if sm.selected_units.has(s):
			leak += 1
	verdict("B10 выпавшие не получают следующие общие клики", leak == 0, "в выделении выпавших %d" % leak)
	# ── повторный Tab собирает пачку, чужое выделение закрывает ──
	await _select(sm, ws)
	await _tab(hud)
	hud._wpack_card_pressed(2)
	await get_tree().process_frame
	verdict("C0 клик по карточке — управление одним", sm.selected_units.size() == 1 and sm.selected_units[0] == ws[2])
	await _tab(hud)
	verdict("C1 Tab из одного рабочего — назад в разложенный список (6 карточек, все выделены)",
		hud.wpack_active() and hud._wpack_pick == null and _cards(hud) == 6 and sm.selected_units.size() == 6,
		"карточек %d, выделено %d" % [_cards(hud), sm.selected_units.size()])
	await _tab(hud)
	verdict("C1б Tab из списка — обратно в одну кучу (6 выделено, карточек нет)",
		not hud.wpack_active() and sm.selected_units.size() == 6 and _cards(hud) == 0,
		"выделено %d" % sm.selected_units.size())
	# Кнопка «Tab» делает то же, что клавиша
	for i in range(3):
		await get_tree().process_frame
	var tb = hud._tab_btn
	verdict("D1 при 6 выделенных видна кнопка «Tab»", tb != null and is_instance_valid(tb) and tb.visible)
	if tb != null and is_instance_valid(tb):
		var sb: StyleBoxFlat = tb.get_theme_stylebox("normal") as StyleBoxFlat
		var c: Color = sb.bg_color if sb != null else Color.WHITE
		verdict("D2 кнопка тёмно-коричневая", c.r > c.g and c.g > c.b and c.r < 0.4,
			"цвет %s" % c)
		var pr: Rect2 = hud._bottom_panel.get_global_rect()
		var br: Rect2 = tb.get_global_rect()
		verdict("D3 кнопка над левым верхним углом панели", absf(br.position.x - pr.position.x) < 2.0
			and br.end.y <= pr.position.y and br.end.y > pr.position.y - 12.0, "кнопка %s, панель %s" % [br, pr])
		verdict("D4 кнопка — интерфейс (клик не уходит в мир)", hud._focus_panels().has(tb))
		tb.pressed.emit()
		await get_tree().process_frame
		verdict("D5 нажатие кнопки раскладывает пачку", hud.wpack_active() and _cards(hud) == 6)
		for i in range(2):
			await get_tree().process_frame
		verdict("D6 после нажатия кнопка спрятана, пока пачка разложена", not tb.visible)
		await _tab(hud)
		for i in range(2):
			await get_tree().process_frame
		verdict("D6б Tab собрал кучу — кнопка снова видна", not hud.wpack_active() and sm.selected_units.size() == 6 and tb.visible)
		var gl: StyleBoxFlat = tb.get_theme_stylebox("normal") as StyleBoxFlat
		# ТЗ 20.11.2026 (п. 2, ручка tab_glow_once): после первого Tab в партии — без свечения
		if preload("res://scripts/perf_config.gd").tab_glow_once:
			verdict("D6в после первого Tab кнопка не светится (tab_glow_once)", gl != null and gl.shadow_size == 0)
		else:
			verdict("D6в кнопка светится (золотая тень)", gl != null and gl.shadow_size >= 4 and gl.shadow_color.a > 0.2)
	var fp: Control = main.minimap.formation_panel
	var pr2: Rect2 = hud._bottom_panel.get_global_rect()
	# ТЗ 22.11.2026, Б7б (form_panel_hide_workers): у одних рабочих окошка строя
	# нет вовсе — равнять не с чем; стенд проверяет, что оно спрятано
	if preload("res://scripts/perf_config.gd").form_panel_hide_workers:
		await get_tree().create_timer(0.4, true, false, true).timeout
		verdict("D7 у выделенных рабочих окошко строя [1][2][3] спрятано (form_panel_hide_workers)",
			not fp.visible, "visible=%s" % str(fp.visible))
	else:
		verdict("D7 верх панели рабочих вровень с окошком строя [1][2][3]",
			absf(pr2.position.y - fp.get_global_rect().position.y) <= 1.0,
			"панель %.0f, строй %.0f" % [pr2.position.y, fp.get_global_rect().position.y])
	await _select(sm, [ws[0]])
	for i in range(2):
		await get_tree().process_frame
	verdict("D8 при одном выделенном кнопки «Tab» нет", hud._tab_btn == null or not hud._tab_btn.visible)
	await _tab(hud)
	await _select(sm, [ws[0]])        # чужое выделение (не из карточек)... это часть пачки
	await _select(sm, [])
	verdict("C2 снятое выделение закрывает пачку", not hud.wpack_active())
	await _select(sm, [ws[1]])
	await _tab(hud)
	verdict("C3 Tab на одном рабочем пачку не раскладывает", not hud.wpack_active())
	# Пачка из 2: выбор одного, приказ — остаётся один, выделен он
	await _select(sm, [ws[0], ws[1]])
	await _tab(hud)
	hud._wpack_card_pressed(1)
	await get_tree().process_frame
	(ws[1] as Worker).command_move(at + Vector3(5, 0, -10))
	sm._wpack_note()
	await get_tree().process_frame
	verdict("C4 пачка из двух: после приказа выделен оставшийся, пачка закрыта",
		not hud.wpack_active() and sm.selected_units.size() == 1 and sm.selected_units[0] == ws[0])
	# Гибель рабочего в пачке не роняет HUD
	await _select(sm, ws)
	await _tab(hud)
	(ws[3] as Worker).take_damage(1e9)
	for i in range(3):
		await get_tree().physics_frame
	hud._wpack_card_pressed(0)
	await get_tree().process_frame
	verdict("C5 павший рабочий исчез из пачки без ошибок", hud.wpack_members().size() == 5,
		"%d" % hud.wpack_members().size())
	_finish()
