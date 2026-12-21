extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 5: ЖЁСТКАЯ ШИРИНА НИЖНЕЙ ПАНЕЛИ ПОСТРОЙКИ.
## Старт/очередь/отмена улучшения не меняют ширину панели и размер кнопок
## улучшений (склад, загон, бараки, замок, башня). Регрессия: пустая очередь
## не расширяет панель у построек без найма и улучшений (дом).
## godot --headless --path . res://qa_m18_05_panel_width/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m18_05_panel_width"

func _panel_w() -> float:
	var pr := hud_node("PanelRoot") as Control
	return grect(pr).size.x if pr != null else -1.0

func _btn_sizes(prefix: String) -> Dictionary:
	var out := {}
	for b in hud_nodes(prefix):
		if b is Control:
			out[String(b.name)] = grect(b as Control).size
	return out

func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	for k in a:
		if not b.has(k) or not (a[k] as Vector2).is_equal_approx(b[k]):
			return false
	return true

var _house: Building = null

func _case(tag: String, b: Building, prefix: String, order: Callable, order2: Callable, cancel: Callable) -> void:
	# Сначала постройка без очереди (дом): рамка очереди скрыта, как в игре
	# после выделения чего угодно другого; иначе стенд наследует резерв
	if _house == null:
		_house = _bld("res://scripts/House.gd", P, Vector3(100, 0, 150))
		await frames(4)
	_select([_house])
	await pf(5)
	_select([b])
	await pf(5)
	var w0: float = _panel_w()
	var s0: Dictionary = _btn_sizes(prefix)
	# Панель остаётся открытой, как в игре: заказ — кнопкой, перестройку
	# очереди ведёт сам HUD (переоткрытие маскировало расползание)
	order.call()
	await pf(8)
	var w1: float = _panel_w()
	var s1: Dictionary = _btn_sizes(prefix)
	order2.call()
	await pf(8)
	var w2: float = _panel_w()
	cancel.call()
	await pf(8)
	var w3: float = _panel_w()
	var s3: Dictionary = _btn_sizes(prefix)
	verdict("%s: ширина панели до/работы/очередь/отмена одна" % tag,
		w0 > 0.0 and absf(w1 - w0) <= 1.0 and absf(w2 - w0) <= 1.0 and absf(w3 - w0) <= 1.0,
		"%.0f / %.0f / %.0f / %.0f" % [w0, w1, w2, w3])
	verdict("%s: кнопки улучшений не сжимаются" % tag, _same(s0, s1) and _same(s0, s3),
		"%s → %s" % [str(s0.values()), str(s1.values())])

func _cases() -> void:
	var sh := _bld("res://scripts/Storehouse.gd", P, Vector3(120, 0, 120))
	await frames(4)
	await _case("A склад", sh, "EcoUpg_",
		func(): GameManager.eco_buy(P, "wood", sh),
		func(): GameManager.eco_buy(P, "stone", sh),
		func():
			GameManager.eco_cancel(P, "stone")
			GameManager.eco_cancel(P, "wood"))
	var pen := _bld("res://scripts/SheepPen.gd", P, Vector3(150, 0, 120))
	await frames(4)
	await _case("B загон", pen, "EcoUpg_",
		func(): GameManager.eco_buy(P, "meat", pen),
		func(): pass,
		func(): GameManager.eco_cancel(P, "meat"))
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(180, 0, 120)) as Castle
	await frames(4)
	await _case("C бараки", bar, "DefUpgradeBtn",
		func(): bar.def_start(),
		func(): GameManager.eco_buy(P, "train_spearman", bar),
		func():
			while not bar.production_queue.is_empty():
				bar.cancel_order_at(0))
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(210, 0, 135)) as Castle
	await frames(4)
	await _case("D замок", keep, "DefUpgradeBtn",
		func(): keep.def_start(),
		func(): keep.train_from_config("worker"),
		func():
			while not keep.production_queue.is_empty():
				keep.cancel_order_at(0))
	var tw := _bld("res://scripts/Tower.gd", P, Vector3(240, 0, 120)) as Castle
	await frames(6)
	await _case("E башня", tw, "TowerFortBtn",
		func(): tw.call("fort_start"),
		func(): pass,
		func(): tw.call("fort_cancel"))
