extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 12: СКЛАД — ОДНА ОЧЕРЕДЬ НА ВСЕ СКЛАДЫ, КОМПАКТНАЯ
## ПАНЕЛЬ, ЗНАЧОК ОЧЕРЕДИ БЕЗ СПЛЮЩИВАНИЯ, РАЗМЫТИЕ ИНДИКАТОРА.
## Два склада: заказ со второго встаёт в очередь первого (хозяина) и ждёт, а не
## идёт параллельно; панель второго показывает ту же очередь; значок работ —
## только над хозяином; очередь доходит до конца, после неё хозяином становится
## тот склад, с которого закажут. Панель: одна строка подписи, ширина одна во
## всех состояниях; значок улучшения в ячейке очереди — во всю ячейку.
## A/B: knob=eco_queue_shared:0 — у каждого склада своя очередь, работы разом.
## godot --headless --path . res://qa_m19_12_store_queue/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_12_store_queue"

func _panel_w() -> float:
	var pr := hud_node("PanelRoot") as Control
	return grect(pr).size.x if pr != null else -1.0

func _upg_n(b: Building) -> int:
	var n := 0
	for o in b.production_queue:
		if (o as Dictionary).has("upg"):
			n += 1
	return n

func _badge_hosts() -> Array:
	var out: Array = []
	for j in main.work_badges.jobs_of(P):
		out.append((j as Array)[0])
	return out

func _cases() -> void:
	var on: bool = _Opt.eco_queue_shared
	print("eco_queue_shared = ", on, "; store_panel_compact = ", _Opt.store_panel_compact)
	_rich(P)
	var house := _bld("res://scripts/House.gd", P, Vector3(100, 0, 150))
	var a := _bld("res://scripts/Storehouse.gd", P, Vector3(120, 0, 120))
	var b := _bld("res://scripts/Storehouse.gd", P, Vector3(140, 0, 120))
	await frames(6)
	_select([house])
	await pf(5)
	_select([a])
	await pf(6)
	var w_idle: float = _panel_w()
	var info: Label = main.hud.info_label
	if _Opt.store_panel_compact:
		verdict("P1 панель склада — одна строка подписи", not ("\n" in info.text) and info.text.begins_with("Склад"), info.text)
	# Заказы: дерево — со склада A, камень и золото — со склада B
	_select([a])
	await pf(4)
	main.hud.call("_on_eco_buy", P, "wood")
	await pf(4)
	_select([b])
	await pf(4)
	main.hud.call("_on_eco_buy", P, "stone")
	main.hud.call("_on_eco_buy", P, "gold")
	await pf(6)
	var busy_stone: bool = GameManager.eco_busy(P, "stone")
	print("  после заказов: у A улучшений %d, у B %d; камень идёт=%s, дерево идёт=%s" % [_upg_n(a), _upg_n(b), str(busy_stone), str(GameManager.eco_busy(P, "wood"))])
	var cells_b: int = hud_nodes("QueueUpg_").size()
	var w_b: float = _panel_w()
	_select([a])
	await pf(6)
	var cells_a: int = hud_nodes("QueueUpg_").size()
	var w_a: float = _panel_w()
	await gsec(1.0)
	var hosts: Array = _badge_hosts()
	if on:
		verdict("A1 заказы со второго склада встали в очередь первого", _upg_n(a) == 3 and _upg_n(b) == 0, "A %d, B %d" % [_upg_n(a), _upg_n(b)])
		verdict("A2 работы идут по одной: камень ждёт своей очереди", GameManager.eco_busy(P, "wood") and not busy_stone, "")
		verdict("A3 панель любого склада показывает одну и ту же очередь (3 ячейки)", cells_a == 3 and cells_b == 3, "A %d, B %d" % [cells_a, cells_b])
		verdict("A4 значок работ — только над складом-хозяином", hosts.has(a) and not hosts.has(b), "значков %d" % hosts.size())
	else:
		verdict("A1 (ручка выкл.) у каждого склада своя очередь", _upg_n(a) == 1 and _upg_n(b) == 2, "A %d, B %d" % [_upg_n(a), _upg_n(b)])
		verdict("A2 (ручка выкл.) дерево и камень идут разом", GameManager.eco_busy(P, "wood") and busy_stone, "")
	verdict("P2 ширина панели одна: пусто / очередь / другой склад", absf(w_idle - w_a) < 0.5 and absf(w_a - w_b) < 0.5,
		"%.0f / %.0f / %.0f px" % [w_idle, w_a, w_b])
	# Значок в ячейке очереди — во всю ячейку
	var cells: Array = hud_nodes("QueueUpg_")
	if not cells.is_empty() and _Opt.queue_upg_icon_full:
		var cell := cells[0] as Control
		var ic: TextureRect = null
		for ch in cell.get_children():
			if ch is TextureRect and String(ch.name) != "UpgArrow":
				ic = ch
				break
		var r: Rect2 = grect(ic) if ic != null else Rect2()
		var cr: Rect2 = grect(cell)
		verdict("P3 значок улучшения в очереди — квадрат во всю ячейку", ic != null and absf(r.size.x - r.size.y) < 0.5 and r.size.x >= cr.size.x - 3.0,
			"значок %.0f×%.0f в ячейке %.0f" % [r.size.x, r.size.y, cr.size.x])
	# РАЗВОРОТ 19.12.2026 вечер (qa_m19_16_radar_contrast): размытие узкое, значок читается — было «≥ 2 px»
	verdict("P4 индикатор времени размыт узко (0 < radar_blur_px ≤ 1.5)", _Opt.radar_blur_px > 0.0 and _Opt.radar_blur_px <= 1.5, "%.1f px" % _Opt.radar_blur_px)
	# Отмена ждущего заказа возвращает цену
	var bank0: float = _bank(P)
	var ok_c: bool = GameManager.eco_cancel(P, "gold")
	await pf(4)
	verdict("B1 отмена ждущего заказа: снят из очереди, цена возвращена", ok_c and _bank(P) > bank0 and GameManager.bq_locate(P, "eco", "gold").is_empty(),
		"+%.0f" % (_bank(P) - bank0))
	# Очередь доходит до конца
	var t_end: float = Unit.game_sec + 240.0
	while Unit.game_sec < t_end and (_upg_n(a) + _upg_n(b) > 0 or GameManager.eco_busy(P, "wood") or GameManager.eco_busy(P, "stone")):
		var per: Variant = GameManager.eco_research.get(P)
		if per != null:
			for k in (per as Dictionary):
				((per as Dictionary)[k] as Array)[0] = minf(float(((per as Dictionary)[k] as Array)[0]), 0.3)
		await pf(10)
	verdict("B2 очередь выполнена: дерево и камень улучшены, очереди пусты", GameManager.eco_level(P, "wood") == 1 and GameManager.eco_level(P, "stone") == 1
		and _upg_n(a) + _upg_n(b) == 0, "дерево %d, камень %d" % [GameManager.eco_level(P, "wood"), GameManager.eco_level(P, "stone")])
	if on:
		_select([b])
		await pf(4)
		main.hud.call("_on_eco_buy", P, "gold")
		await pf(6)
		await gsec(1.0)
		verdict("B3 очередь кончилась — новым хозяином стал склад, с которого заказали", _upg_n(b) == 1 and _upg_n(a) == 0 and _badge_hosts().has(b), "A %d, B %d" % [_upg_n(a), _upg_n(b)])
