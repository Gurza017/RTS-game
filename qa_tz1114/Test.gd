extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_TZ1114 — интерфейсная часть ТЗ 14.11.2026. Headless.
##   A  [Backspace] — выделенные бросают ход/цель, замок хода снят, стоят
##   B  кузница: связи вбок и наискось во всех ветках (forge_links_all)
##   C  строка цены: «Оплачено:» у заказанного, живой цвет нехватки
##   D  статы башни третьей строкой (укрепление, арбалет)
##   E  подсказки новичку: один раз за партию, тумблер гасит
##   F  квадратный радар прогресса (radar_square)
##   G  тексты: «Пример» у узлов рабочего, без «множителя склада»
## Запуск: godot --headless --path . res://qa_tz1114/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _Forge := preload("res://scripts/forge_config.gd")
const _GS := preload("res://scripts/game_settings.gd")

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
	_Opt.forge_links_all = true
	print("\n═════ ИТОГ qa_tz1114: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	sm = main.selection_manager
	hud = main.hud
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		GameManager.fog = null
	await frames(4)
	await _block_a()
	_block_b()
	_block_c()
	await _block_d()
	_block_e()
	await _block_f()
	_block_g()
	await _block_h()
	_finish()

func _spawn_squad(n: int, at: Vector3, fac: int = Constants.FACTION_PLAYER) -> int:
	var sid: int = GameManager.new_squad(fac, "spearman")
	for i in range(n):
		var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = at + Vector3(float(i % 5) * 0.7 - 1.4, 0.0, float(i / 5) * 0.7)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	return [] if sq == null else ((sq as Dictionary)["members"] as Array).duplicate()

func _select(sid: int) -> void:
	sm.selected_units = []
	for m in _members(sid):
		(m as Unit).set_selected(true)
		sm.selected_units.append(m)
	sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)

func _block_a() -> void:
	print("\n═════ A Backspace ═════")
	var site := Vector3(-120.0, 0.0, 120.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and Vector2((u as Node3D).global_position.x - site.x,
				(u as Node3D).global_position.z - site.z).length() < 80.0:
			(u as Unit).take_damage(1.0e9, null)
	await pframes(4)
	var mine: int = _spawn_squad(10, site)
	var foe: int = _spawn_squad(5, site + Vector3(30.0, 0.0, 0.0), Constants.FACTION_ENEMY)
	for f in _members(foe):
		(f as Unit).set_tick(false)
	await pframes(4)
	_select(mine)
	for m in _members(mine):
		(m as Unit).command_move(site + Vector3(0.0, 0.0, -40.0), false, Vector3.ZERO, false, true)
	var tgt: Unit = _members(foe)[0]
	(_members(mine)[0] as Unit).command_attack(tgt, true)
	await pframes(10)
	var moving0 := 0
	for m in _members(mine):
		if (m as Unit).state == Unit.State.MOVING:
			moving0 += 1
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_BACKSPACE
	ev.physical_keycode = KEY_BACKSPACE
	sm._unhandled_input(ev)
	await pframes(20)
	var locks := 0
	var moving := 0
	var tgts := 0
	var p0: Dictionary = {}
	for m in _members(mine):
		var u := m as Unit
		if u.player_order_active():
			locks += 1
		if u.state == Unit.State.MOVING:
			moving += 1
		if u.attack_target == tgt:
			tgts += 1
		p0[u] = u.global_position
	await pframes(30)
	var drift := 0.0
	for m in _members(mine):
		drift = maxf(drift, (m as Unit).global_position.distance_to(p0[m]))
	print("  до: идут %d; после: идут %d, замок хода %d, цель %d, сдвиг за 30 тактов %.2f м" % [
		moving0, moving, locks, tgts, drift])
	verdict("A0 до Backspace отряд шёл", moving0 >= 8, "%d" % moving0)
	verdict("A1 после Backspace замок хода снят у всех", locks == 0, "%d" % locks)
	verdict("A2 никто не идёт к прежней точке", moving == 0 and drift < 1.5, "идут %d, сдвиг %.2f" % [moving, drift])
	verdict("A3 цель приказа сброшена", tgts == 0, "%d" % tgts)
	for m in _members(mine) + _members(foe):
		(m as Unit).take_damage(1.0e9, null)
	sm.selected_units = []
	sm._sel_rebuild()
	await pframes(4)

func _block_b() -> void:
	print("\n═════ B связи кузницы ═════")
	var f: int = Constants.FACTION_PLAYER
	var n2a: Dictionary = _Forge.get_node("catapult_2a")
	print("  catapult_2a link_ids=%s diag_ids=%s" % [str(n2a.get("link_ids")), str(n2a.get("diag_ids"))])
	verdict("B1 у катапульты 2a есть связь вбок к 2b", "catapult_2b" in (n2a.get("link_ids", []) as Array))
	verdict("B2 у катапульты 2a есть диагональ из 1b", "catapult_1b" in (n2a.get("diag_ids", []) as Array))
	var n3b: Dictionary = _Forge.get_node("horseman_3b")
	verdict("B3 всадник 3b — диагонали из 2a и 2c", (n3b.get("diag_ids", []) as Array).size() == 2)
	var n2d: Dictionary = _Forge.get_node("catapult_2d")
	verdict("B4 колонка D без связей", (n2d.get("link_ids", []) as Array).is_empty() \
		and (n2d.get("diag_ids", []) as Array).is_empty())
	# Вход наискось: изучен только 1b → 2a открыт
	GameManager.researched[f] = (GameManager.researched.get(f, {}) as Dictionary).duplicate()
	var keep: Dictionary = (GameManager.researched[f] as Dictionary).duplicate()
	(GameManager.researched[f] as Dictionary)["catapult_1b"] = true
	var miss: Array = GameManager.research_blockers(f, n2a)
	verdict("B5 изучен 1b — 2a открыт наискось", miss.is_empty(), str(miss))
	(GameManager.researched[f] as Dictionary).erase("catapult_1b")
	var miss2: Array = GameManager.research_blockers(f, n2a)
	verdict("B6 ничего не изучено — 2a закрыт", not miss2.is_empty(), str(miss2))
	GameManager.researched[f] = keep
	_Opt.forge_links_all = false
	var off: Dictionary = _Forge.get_node("catapult_2a")
	verdict("B7 без ручки связей у катапульты нет", (off.get("link_ids", []) as Array).is_empty())
	_Opt.forge_links_all = true

func _block_c() -> void:
	print("\n═════ C строка цены ═════")
	var f: int = Constants.FACTION_PLAYER
	var have: float = ResourceManager.get_amount(f, Constants.RESOURCE_GOLD)
	var row: Control = hud._build_cost_row({Constants.RESOURCE_GOLD: have + 1000.0})
	hud.add_child(row)
	var lb: Label = null
	for c in row.get_children():
		if c is Label and (c as Label).has_meta("need"):
			lb = c
	var col0: Color = lb.get_theme_color("font_color")
	verdict("C1 нехватка — красным", col0.is_equal_approx(hud.COST_LACK_COLOR))
	ResourceManager.set_amount(f, Constants.RESOURCE_GOLD, have + 5000.0)
	hud._recolor_cost_row(row)
	var col1: Color = lb.get_theme_color("font_color")
	verdict("C2 ресурс пришёл — цвет живой (золотой)", col1.is_equal_approx(hud.COST_OK_COLOR))
	ResourceManager.set_amount(f, Constants.RESOURCE_GOLD, have)
	row.queue_free()
	var paid: Control = hud._build_cost_row({Constants.RESOURCE_GOLD: have + 1000.0}, true)
	var cap: String = ((paid.get_child(0)) as Label).text
	verdict("C3 заказанный узел — «Оплачено:»", cap == "Оплачено:", cap)
	paid.free()

func _block_d() -> void:
	print("\n═════ D статы башни ═════")
	var tw = load("res://scripts/Tower.gd").new()
	tw.faction = Constants.FACTION_PLAYER
	main.world_add(tw)
	tw.global_position = Vector3(-150.0, 0.0, 150.0)
	await pframes(4)
	var s0: String = hud._tower_stats_line(tw)
	tw.fort_apply(1)
	tw.ballista_apply(true, 2)
	await pframes(2)
	var s1: String = hud._tower_stats_line(tw)
	print("  без улучшений: «%s»\n  с улучшениями: «%s»" % [s0.strip_edges(), s1.strip_edges()])
	verdict("D1 укрепление в строке", s1.contains("Укрепление 1/"))
	verdict("D2 арбалет: уровень, дальность, перезарядка", s1.contains("Арбалет ур. 2") and s1.contains("перезарядка"))
	tw.take_damage(1.0e9, null)

func _block_e() -> void:
	print("\n═════ E подсказки ═════")
	var tt = hud.tutorial_tips
	tt.hold_sec = 0.0
	tt.gap_sec = 0.0
	verdict("E0 узел подсказок есть", tt != null)
	if tt == null:
		return
	var was: bool = _GS.tutorial_tips()
	_GS._tutorial_tips = true
	# РАЗВОРОТ (ТЗ 18.11.2026, третье письмо): десять советов удалены, остались три
	tt._plaque_close(false)
	tt.dismissed.clear()
	verdict("E1 подсказок ровно три: tab, front, backspace",
		tt.TIPS.size() == 3 and tt.TIPS.has("tab") and tt.TIPS.has("front") and tt.TIPS.has("backspace"), str(tt.TIPS.keys()))
	verdict("E1б прежние советы не ставятся", not tt.offer("tower") and not tt.offer("economy") and tt.current() == "")
	verdict("E3 «tab»: табличка слева, свёрнута", tt.offer("tab") and tt.current() == "tab" and not tt.is_open()
		and tt.plaque.position.x < 40.0 and tt.plaque.size.x < 260.0, "x %.0f, ширина %.0f" % [tt.plaque.position.x, tt.plaque.size.x])
	verdict("E3б клик по HUD-табличке — интерфейс, не мир", hud.point_over_ui(tt.plaque.get_global_rect().get_center()))
	tt.expand()
	var body = tt.plaque.find_child("Body", true, false)
	verdict("E4 раскрыта: текст, «Окей» и красный крестик", tt.is_open() and body != null
		and String(body.text) == "Нажмите кнопку Tab, чтобы развернуть панель выбранных юнитов"
		and tt.plaque.find_child("OkButton", true, false) != null and tt.plaque.find_child("CloseX", true, false) != null)
	(tt.plaque.find_child("OkButton", true, false) as Button).pressed.emit()
	verdict("E5 «Окей» закрывает, и в этой партии больше не зовётся", tt.current() == "" and not tt.offer("tab"))
	verdict("E6 «backspace»: табличка, текст по ТЗ", tt.offer("backspace") and tt.current() == "backspace"
		and String(tt.TIPS["backspace"][2]) == "Нажмите Backspace — мгновенно остановить армию, отряд или отряды")
	tt.expand()
	(tt.plaque.find_child("CloseX", true, false) as Button).pressed.emit()
	verdict("E6б крестик закрывает", tt.current() == "" and tt.dismissed.has("backspace"))
	verdict("E7 «front»: окно с двумя схемами и текстом", tt.offer("front") and tt.current() == "front"
		and tt._front_pics.size() == 2 and String(tt.TIPS["front"][2]) == "Для развёртывания войск нажмите 1 и 2")
	tt._front_mark(2)
	verdict("E7б активная схема подсвечена ([2] — глубокая)", not tt._front_pics[0].active and tt._front_pics[1].active)
	tt._front_hide()
	_GS._tutorial_tips = false
	tt.dismissed.clear()
	verdict("E2 тумблер снят — подсказка не ставится", not tt.offer("tab"))
	_GS._tutorial_tips = was
	tt.dismissed.clear()

func _block_f() -> void:
	print("\n═════ F радар ═════")
	var r = load("res://scripts/RadarProgress.gd").new()
	r.progress = 0.25
	hud.add_child(r)
	await frames(2)
	var mat: ShaderMaterial = r._sq_mat
	verdict("F1 квадратный размытый слой", mat != null)
	if mat != null:
		r.progress = 0.6
		verdict("F2 доля уходит в шейдер", absf(float(mat.get_shader_parameter("progress")) - 0.6) < 0.01)
	r.queue_free()

func _block_g() -> void:
	print("\n═════ G тексты ═════")
	var bad := 0
	var ex := 0
	for n in _Forge.tree("worker"):
		var d: String = String((n as Dictionary).get("desc", ""))
		if d.contains("множителя склада") or d.contains("растит"):
			bad += 1
		if not String((n as Dictionary).get("example", "")).is_empty():
			ex += 1
	verdict("G1 у рабочего нет «до множителя склада»", bad == 0, "%d" % bad)
	var info: Array = hud._eco_deposit_info(Constants.FACTION_PLAYER, "wood", 0.0, 0.25)
	var txt: String = str(info)
	# РАЗВОРОТ 19.11.2026 (письмо, п. 3, ручка tower_cards_clean): «Пример» снят,
	# эффект склада — одной строкой «+N % … за каждую ходку на склад»
	if preload("res://scripts/perf_config.gd").tower_cards_clean:
		verdict("G2 карточка склада — одна строка эффекта", info.size() == 1, "%d" % info.size())
		verdict("G3 карточка склада — «Эффект» за ходку, без «Пример» и «растит»",
			txt.contains("Эффект") and txt.contains("за каждую ходку") and not txt.contains("Пример")
			and not txt.contains("растит"), txt)
	else:
		verdict("G2 примеры «было → станет» есть", ex >= 4, "%d" % ex)
		verdict("G3 карточка склада — «Эффект» и «Пример», без «растит»",
			txt.contains("Эффект") and txt.contains("Пример") and not txt.contains("растит"), txt)

## ── H. ТРИ ПОДСКАЗКИ В ДЕЛЕ И ВЫПАДЕНИЕ ИЗ ПАНЕЛИ TAB (ТЗ 18.11.2026) ──────
func _block_h() -> void:
	print("
═════ H подсказки по триггерам, панель Tab и «В замок» ═════")
	var tt = hud.tutorial_tips
	tt.hold_sec = 0.0
	tt.gap_sec = 0.0
	var keep: Castle = null
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle and (b as Castle).is_stronghold() and not (b as Castle).is_dead():
			keep = b
			break
	# В партии замок ставит игрок, в стенде — сам стенд
	if keep == null:
		var cas: Building = load("res://scripts/ConstructionSite.gd").make_building("castle")
		cas.faction = Constants.FACTION_PLAYER
		main.world_add(cas)
		cas.global_position = Vector3(-120.0, GameManager.get_terrain_height(-120.0, 120.0), 120.0)
		await pframes(4)
		keep = cas as Castle
	verdict("H0 крепость игрока и узел подсказок есть", keep != null and tt != null)
	if keep == null or tt == null:
		return
	var was: bool = _GS.tutorial_tips()
	_GS._tutorial_tips = true
	tt._plaque_close(false)
	tt.dismissed.clear()
	var sids: Array = []
	var all: Array = []
	for i in range(4):
		var sid: int = _spawn_squad(10, keep.global_position + Vector3(14.0 + float(i) * 5.0, 0.0, 14.0))
		sids.append(sid)
		all.append_array(_members(sid))
	await pframes(5)
	sm.select_units(all.slice(0, 30))
	await frames(40)
	verdict("H1 три отряда пехоты — подсказки про Tab нет", tt.current() == "")
	sm.select_units(all)
	await frames(40)
	# ТЗ 20.11.2026: окно «Панель юнитов — Tab» снято (ручка tip_tab)
	if preload("res://scripts/perf_config.gd").tip_tab:
		verdict("H2 четыре отряда пехоты из бараков — табличка «Tab»", tt.current() == "tab" and not tt.is_open())
	else:
		verdict("H2 четыре отряда пехоты — окна «Tab» нет (tip_tab выкл.)", tt.current() != "tab")
	tt._plaque_close(true)
	# Панель Tab: раскрыть, сузить выделение до одного отряда, «В замок»
	var opened: bool = hud.cycle_expanded_type()
	var par: Array = hud._parent_sids.duplicate()
	sm._clear_selection()
	for m in _members(int(sids[0])):
		sm._select_one(m)
	hud._parent_sids = par
	GameManager.on_selection_changed(sm.selected_units)
	hud._parent_sids = par
	verdict("H3 панель Tab раскрыта, в наборе четыре отряда", opened and hud._parent_sids.size() == 4, "%d" % hud._parent_sids.size())
	hud._on_send_to_castle(sm)
	var left_sel := 0
	for u in sm.selected_units:
		if is_instance_valid(u) and u is Unit and (u as Unit).squad_id == int(sids[0]):
			left_sel += 1
	var sel_sids: Array = sm.selected_squad_ids()
	print("  после «В замок»: в наборе %s, выделено отрядов %d, бойцов ушедшего в выделении %d" % [str(hud._parent_sids), sel_sids.size(), left_sel])
	verdict("H4 ушедший в крепость отряд выпал из панели Tab", not hud._parent_sids.has(int(sids[0])) and hud._parent_sids.size() == 3)
	verdict("H5 …и из выделения; остальные три — под управлением", left_sel == 0 and sel_sids.size() == 3 and not sel_sids.has(int(sids[0])))
	# Приказ хода трём отрядам — табличка про Backspace
	tt._plaque_close(false)
	for u2 in sm.selected_units:
		if is_instance_valid(u2) and u2 is Unit:
			(u2 as Unit).command_move((u2 as Unit).global_position + Vector3(0.0, 0.0, 30.0), false, Vector3.ZERO, false, true)
	await frames(50)
	# РАЗВОРОТ 19.11.2026 (позднее письмо): табличка «Backspace» снята (tip_backspace)
	if preload("res://scripts/perf_config.gd").tip_backspace:
		verdict("H6 приказ хода нескольким отрядам — табличка «Backspace»", tt.current() == "backspace", tt.current())
	else:
		verdict("H6 табличка «Backspace» снята — не всплывает", tt.current() != "backspace", tt.current())
	tt._plaque_close(false)
	tt.dismissed.clear()
	_GS._tutorial_tips = was
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units)
