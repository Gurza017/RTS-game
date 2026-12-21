extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 1: ОДИН ЗНАЧОК УЛУЧШЕНИЯ НА ВСЕ МЕСТА.
## Мясо — разные значки без «курицы» и капли; кнопка панели, ячейка общей
## очереди, значок над зданием — один файл; во всех состояниях: до заказа,
## в очереди, идут работы, после отмены.
## godot --headless --path . res://qa_m18_01_icons/Test.tscn -- nowait=1
const _NI := preload("res://scripts/ui/NewIcons.gd")
const _Forge := preload("res://scripts/forge_config.gd")

func _init() -> void:
	STAND = "qa_m18_01_icons"

## Пути текстур в поддереве (TextureRect, Button.icon, атлас — его источник)
func _paths(n: Node) -> PackedStringArray:
	var out: PackedStringArray = []
	var st: Array = [n]
	while not st.is_empty():
		var c: Node = st.pop_back()
		var t: Texture2D = null
		if c is TextureRect:
			t = (c as TextureRect).texture
		elif c is Button:
			t = (c as Button).icon
		if t != null:
			if t is AtlasTexture and (t as AtlasTexture).atlas != null:
				out.append((t as AtlasTexture).atlas.resource_path)
			out.append(t.resource_path)
		for k in c.get_children():
			st.append(k)
	return out

func _badge(b: Building) -> String:
	for j in main.work_badges.jobs_of(P):
		if (j as Array)[0] == b:
			return String((j as Array)[1])
	return ""

func _cases() -> void:
	print("\n═════ A. Мясо: разные значки, без «курицы» и капли ═════")
	var meat_forge: Array = []
	for cell in (_Forge.UNITS["worker"] as Dictionary):
		var d: Dictionary = _Forge.UNITS["worker"][cell]
		if String(d.get("name", "")) in ["Мясницкий нож", "Разделка туши", "Коптильня", "Солонина"]:
			meat_forge.append(_NI.of(d))
	var meat_pen: Array = []
	for lv in (_UCfg.ECO_UPGRADES["meat"]["levels"] as Array):
		meat_pen.append(_NI.of(lv as Dictionary))
	var uniq := {}
	for p in meat_forge:
		uniq[p] = true
	var bad: bool = false
	for p2 in meat_forge + meat_pen:
		if String(p2).find("butchery") >= 0 or String(p2).find("icon_drop") >= 0 or not ResourceLoader.exists(String(p2)):
			bad = true
	verdict("A1 столбец мяса кузницы — 4 разных значка", meat_forge.size() == 4 and uniq.size() == 4, str(meat_forge))
	var uniq2 := {}
	for p3 in meat_pen:
		uniq2[p3] = true
	verdict("A2 ступени загона — без дублей", uniq2.size() == meat_pen.size(), str(meat_pen))
	verdict("A3 нет «курицы»/капли, файлы на месте", not bad, "")

	print("\n═════ B. Склад: кнопка = очередь = значок над зданием ═════")
	var sh := _bld("res://scripts/Storehouse.gd", P, Vector3(120, 0, 120))
	await frames(4)
	await _check_eco(sh, "wood", "EcoUpg_wood")
	print("\n═════ C. Загон: мясо ═════")
	var pen := _bld("res://scripts/SheepPen.gd", P, Vector3(150, 0, 120))
	await frames(4)
	await _check_eco(pen, "meat", "EcoUpg_meat")

	print("\n═════ D. Бараки: оборона и темп найма ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(180, 0, 120)) as Castle
	await frames(4)
	var want_def: String = _NI.upg_icon("def", "", bar)
	_select([bar])
	await pf(4)
	var dbtn := hud_node("DefUpgradeBtn")
	verdict("D1 кнопка обороны до заказа — «Усиленные стены»", dbtn != null and _paths(dbtn).has(want_def)
		and want_def.find("stone_walls") >= 0, want_def)
	bar.def_start()
	await pf(6)
	var cell := hud_node("QueueUpg_def")
	verdict("D2 обороны в работе: ячейка очереди и значок над зданием — тот же файл",
		cell != null and _paths(cell).has(want_def) and _badge(bar) == want_def,
		"ячейка %s, над зданием «%s»" % [str(cell != null and _paths(cell).has(want_def)), _badge(bar)])
	var key := "train_spearman"
	var want_tr: String = _NI.upg_icon("eco", key, bar)
	GameManager.eco_buy(P, key, bar)
	await pf(6)
	var cell2 := hud_node("QueueUpg_eco_" + key)
	var tb := hud_node("TrainSpeed_" + key)
	verdict("D3 темп найма в очереди: ячейка и колонка кнопки — портрет рода",
		cell2 != null and _paths(cell2).has(want_tr) and tb != null and _paths(tb.get_parent()).has(want_tr),
		want_tr)
	bar.cancel_order_at(bar.production_queue.size() - 1)
	await pf(6)
	var tb2 := hud_node("TrainSpeed_" + key)
	verdict("D4 после отмены: кнопка с тем же значком, ячейки нет",
		tb2 != null and _paths(tb2.get_parent()).has(want_tr) and hud_node("QueueUpg_eco_" + key) == null, "")

	print("\n═════ E. Башня: укрепление и баллиста ═════")
	var tw := _bld("res://scripts/Tower.gd", P, Vector3(210, 0, 120)) as Castle
	await frames(6)
	_select([tw])
	await pf(4)
	var want_f: String = _NI.upg_icon("fort", "", tw)
	var fb := hud_node("TowerFortBtn")
	verdict("E1 кнопка укрепления до заказа", fb != null and _paths(fb).has(want_f), want_f)
	tw.call("fort_start")
	await pf(6)
	verdict("E2 укрепление идёт: значок над башней тот же", _badge(tw) == want_f, _badge(tw))
	tw.call("fort_cancel")
	await pf(6)
	verdict("E3 после отмены значка над башней нет", _badge(tw) == "", _badge(tw))

	print("\n═════ F. Кузница: узел, очередь и прогресс ═════")
	var sm := _bld("res://scripts/Smithy.gd", P, Vector3(240, 0, 120)) as Smithy
	await frames(4)
	var uid := "worker_1b"
	var slot: Dictionary = _UCfg.get_upgrade_slot(uid)
	var want_s: String = _NI.of(slot)
	sm.research(uid)
	_select([sm])
	await pf(6)
	var rs := hud_node("ResearchSlot_" + uid)
	verdict("F1 исследование «Мясницкий нож»: ячейка и значок над кузницей — нож",
		rs != null and _paths(rs).has(want_s) and _badge(sm) == want_s and want_s.find("meat_cleaver") >= 0,
		"%s / %s" % [want_s, _badge(sm)])
	await _block_g()

## G — панель отряда копейщиков (скриншот 003542): ряд команд [A]/[C]/[S] и
## кнопки умений одного набора; размер кнопок команд прежний
func _block_g() -> void:
	print("\n═════ G. Панель отряда копейщиков ═════")
	for cell in (_Forge.UNITS["spearman"] as Dictionary).keys():
		GameManager.finish_research(P, "spearman_" + String(cell))
	var sid: int = _squad("spearman", P, Vector3(260, 0, 150), 12, 4)
	await frames(3)
	_select(_members(sid))
	await pf(6)
	var bar := hud_node("SquadCmdBar")
	var cmd: PackedStringArray = _paths(bar) if bar != null else PackedStringArray()
	var all_new := cmd.size() >= 3
	for q in cmd:
		if not q.begins_with(_NI.DIR):
			all_new = false
	verdict("G1 ряд команд — плитки нового набора", all_new, str(cmd))
	var uniq := {}
	for q2 in cmd:
		uniq[q2] = true
	verdict("G2 у трёх команд три разных плитки", uniq.size() == cmd.size(), "")
	var slot := hud_node("ButtonSlot")
	var ab: PackedStringArray = _paths(slot) if slot != null else PackedStringArray()
	var ab_new := ab.size() >= 1
	for q3 in ab:
		if not q3.begins_with(_NI.DIR):
			ab_new = false
	var dup := false
	for q4 in ab:
		if uniq.has(q4):
			dup = true
	verdict("G3 кнопки умений — тот же набор, без совпадений с командами", ab_new and not dup, str(ab))
	var b0 := hud_node("SquadCmdBtn_A") as Control
	verdict("G4 кнопки команд прежнего размера (%d px)" % main.hud.SCMD_BTN,
		b0 != null and is_equal_approx(b0.size.x, float(main.hud.SCMD_BTN)), str(b0.size if b0 != null else Vector2.ZERO))

func _check_eco(b: Building, key: String, btn_name: String) -> void:
	var want: String = _NI.upg_icon("eco", key, b)
	_select([b])
	await pf(4)
	var btn := hud_node(btn_name)
	verdict("%s до заказа: кнопка — %s" % [key, want.get_file()], btn != null and _paths(btn).has(want), "")
	var ok_buy: bool = GameManager.eco_buy(P, key, b)
	await pf(6)
	var cell := hud_node("QueueUpg_eco_" + key)
	var btn2 := hud_node(btn_name)
	verdict("%s в работе: ячейка очереди, кнопка и значок над зданием — один файл" % key,
		ok_buy and cell != null and _paths(cell).has(want) and btn2 != null and _paths(btn2).has(want)
		and _badge(b) == want, "ячейка %s, над зданием «%s»" % [str(cell != null), _badge(b)])
	GameManager.eco_cancel(P, key)
	await pf(6)
	verdict("%s после отмены: значок над зданием снят, кнопка прежняя" % key,
		_badge(b) == "" and hud_node(btn_name) != null and _paths(hud_node(btn_name)).has(want), "")
