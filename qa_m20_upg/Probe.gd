extends "res://qa_lib/Base.gd"
## ЗОНД 21.12.2026 (вердиктов нет): МАССОВЫЕ УЛУЧШЕНИЯ — ПРОСАДКИ И УТЕЧКИ.
## База игрока: 3 крепости, 10 бараков, 10 башен, 6 складов, кузница и 600
## копейщиков. Три круга: ступень обороны заказывается во ВСЕХ постройках
## одним кадром, идёт 3 с, завершается у всех одним кадром. Затем пачка
## кузницы — все узлы одним кадром. Печатает кадр заказа, худший кадр
## завершения, счётчики узлов/объектов/памяти после каждого круга.
## godot --headless --path . res://qa_m20_upg/Probe.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m20_upg"

func _mem() -> String:
	return "память %.1f МБ, объектов %d, узлов %d, сирот %d, ресурсов %d" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))]

func _census() -> String:
	var gar := 0
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and (u as Unit).garrisoned:
			gar += 1
	return "бойцов %d (на крышах %d), тел %d, стрел-узлов %d" % [GameManager._live_units.size(), gar,
		get_tree().get_nodes_in_group("corpses").size(), get_tree().get_nodes_in_group("arrows").size()]

## Кадры за sec игровых секунд: медиана и худший, мс
func _span(sec: float) -> String:
	var t0: float = Unit.game_sec
	var last: int = Time.get_ticks_usec()
	var ft: Array = []
	while Unit.game_sec - t0 < sec:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		ft.append(float(now - last) * 0.001)
		last = now
	ft.sort()
	return "кадров %d, медиана %.2f мс, худший %.1f мс" % [ft.size(), ft[ft.size() / 2], ft[ft.size() - 1]]

func _cases() -> void:
	GameManager.truce_override = 0
	var o: Vector3 = flat_spot(140.0, 90.0)
	main._clear_area_of_resources(o + Vector3(70, 0, 45), 110.0)
	_rich(P, 50000000.0)
	var blds: Array = []
	for i in range(3):
		blds.append(_bld("res://scripts/Castle.gd", P, o + Vector3(15.0 + 45.0 * float(i), 0, 12)))
	for i in range(10):
		blds.append(_bld("res://scripts/Barracks.gd", P, o + Vector3(8.0 + 13.0 * float(i), 0, 34)))
	for i in range(10):
		blds.append(_bld("res://scripts/Tower.gd", P, o + Vector3(8.0 + 13.0 * float(i), 0, 50)))
	for i in range(6):
		blds.append(_bld("res://scripts/Storehouse.gd", P, o + Vector3(8.0 + 13.0 * float(i), 0, 62)))
	blds.append(_bld("res://scripts/Smithy.gd", P, o + Vector3(100, 0, 62)))
	for k in range(20):
		_squad("spearman", P, o + Vector3(6.0 + float(k % 10) * 8.0, 0, 72.0 + float(k / 10) * 6.0), 30, 10)
	await frames(30)
	print("  СЦЕНА: построек %d, бойцов %d; %s" % [blds.size(), GameManager._live_units.size(), _mem()])
	print("  ПОКОЙ 3 с: ", await _span(3.0))
	print("  ПОКОЙ ещё 10 с (база роста счётчиков): ", await _span(10.0), " | ", _mem(), " | ", _census())
	for round_i in range(3):
		var ordered := 0
		var t0: int = Time.get_ticks_usec()
		for b in blds:
			if is_instance_valid(b) and b.has_method("def_start") and b.def_start():
				ordered += 1
		var t_order: float = float(Time.get_ticks_usec() - t0) * 0.001
		var t1: int = Time.get_ticks_usec()
		await get_tree().process_frame
		var f1: float = float(Time.get_ticks_usec() - t1) * 0.001
		print("  КРУГ %d: ступень обороны заказана в %d постройках — заказ %.2f мс, следующий кадр %.1f мс" % [round_i + 1, ordered, t_order, f1])
		print("    идут 3 с: ", await _span(3.0))
		var fin := 0
		for b in blds:
			if is_instance_valid(b) and b.get("_def_left") != null and float(b.get("_def_left")) > 0.0:
				b.set("_def_left", 0.02)
				fin += 1
		var worst := 0.0
		var sum := 0.0
		for i in range(40):
			var tf: int = Time.get_ticks_usec()
			await get_tree().process_frame
			var d: float = float(Time.get_ticks_usec() - tf) * 0.001
			worst = maxf(worst, d)
			sum += d
		print("    завершено разом %d — худший кадр из 40: %.1f мс (сумма %.0f мс)" % [fin, worst, sum])
		print("    после 3 с: ", await _span(3.0), " | ", _mem())
	# ── Пачка кузницы ──
	var forge = load("res://scripts/forge_config.gd")
	var ids: Array = []
	for nd in forge.all_nodes():
		var id: String = String((nd as Dictionary).get("id", ""))
		if id != "" and not GameManager.is_researched(P, id):
			ids.append(id)
	var t2: int = Time.get_ticks_usec()
	for id in ids:
		GameManager.finish_research(P, id)
	var t_forge: float = float(Time.get_ticks_usec() - t2) * 0.001
	var t3: int = Time.get_ticks_usec()
	await get_tree().process_frame
	print("  КУЗНИЦА: %d узлов одним кадром — %.1f мс, следующий кадр %.1f мс" % [ids.size(), t_forge, float(Time.get_ticks_usec() - t3) * 0.001])
	print("    после 3 с: ", await _span(3.0), " | ", _mem())
	for k in range(4):
		print("    ещё 10 с:  ", await _span(10.0), " | ", _mem(), " | ", _census())
