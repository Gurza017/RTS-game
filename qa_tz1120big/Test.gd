extends "res://qa_big_goblin_pair/Test.gd"
## СТЕНД qa_tz1120big — ТЗ 20.11.2026 (четвёртое письмо, п. 6): туши.
##   A ДИСТАНЦИЯ — отряд туш (7, штатное рождение Main.spawn_goblin_squad):
##     ближайший сосед в покое и на марше не теснее big_gap_m − допуск, и
##     медиана ближайшего ≈ 3 м (не меньше 2.5).
##   B ЗЕРКАЛО — марш в одну сторону (влево и вправо по экрану): после
##     первого разворота смен зеркала по буферу ядра rb_slot[13] нет.
##   C БОЙ — туша по-прежнему бьёт пехоту (свип накрывает, не отжата), а
##     свои копейщики-гоблины рядом с тушей стоят теснее big_gap_m (разнос
##     только «туша к туше»).
## Числа — из конфигов (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_tz1120big/Test.tscn [-- knob=…]

const _OptT := preload("res://scripts/perf_config.gd")
const GAP_SLACK := 0.35

func _finish() -> void:
	print("\n═════ ИТОГ qa_tz1120big: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			(n as Unit).set_tick(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	_base = _flat_spot(Vector3(-40.0, 0.0, -30.0))
	main._clear_area_of_resources(_base, 80.0)
	await pframes(6)
	print("  площадка (%.0f, %.0f); big_spacing=%s, big_gap_m=%.2f" % [_base.x, _base.z, str(_OptT.big_spacing), _OptT.big_gap_m])
	if not GameManager.camera_axes_valid():
		verdict("0 оси камеры", false)
		_finish()
		return
	var cr: Vector3 = GameManager.camera_right()
	await _march(-cr, "влево")
	await _march(cr, "вправо")
	await _fight(-cr)
	_finish()

func _mirror(u: Unit) -> int:
	if u._soa < 0:
		return -1
	var b: int = GameManager.army.row_rb_b(u._soa)
	if b < 0:
		return -1
	var sl: PackedFloat32Array = GameManager.army.rb_slot(b, GameManager.army.row_rb_i(u._soa))
	return (1 if sl[13] > 0.5 else 0) if sl.size() > 13 else -1

## [мин., медиана] ближайшего соседа среди живых men
func _nn(men: Array) -> Vector2:
	var nn: Array = []
	for a in men:
		if not is_instance_valid(a) or (a as Unit).is_dead():
			continue
		var best := INF
		for b in men:
			if b != a and is_instance_valid(b) and not (b as Unit).is_dead():
				best = minf(best, _xz((a as Unit).global_position, (b as Unit).global_position))
		if best < INF:
			nn.append(best)
	if nn.is_empty():
		return Vector2(INF, INF)
	nn.sort()
	return Vector2(float(nn[0]), float(nn[nn.size() / 2]))

func _march(d: Vector3, dname: String) -> void:
	print("\n═════ A/B. марш %s ═════" % dname)
	var start: Vector3 = _base - d * 18.0
	var sid: int = main.spawn_goblin_squad("big_goblin", 7, start, false, 0, false)
	var men: Array = (GameManager.squads[sid]["members"] as Array).duplicate()
	for u in men:
		(u as Unit).set_tick(true)
	await pframes(150)
	var rest: Vector2 = _nn(men)
	var lim: float = _OptT.big_gap_m - GAP_SLACK
	verdict("A %s: в покое ближайший сосед ≥ %.2f м" % [dname, lim], rest.x >= lim, "мин %.2f, медиана %.2f" % [rest.x, rest.y])
	verdict("A %s: в покое медиана ближайшего ≥ 2.5 м" % dname, rest.y >= 2.5, "%.2f" % rest.y)
	var slots: Array = main.goblin_ai._set_horde_formation(sid, _base + d * 22.0, men.size(), d)
	for i in range(men.size()):
		(men[i] as Unit).command_move(GameManager.land_target(slots[i]))
	var last: Dictionary = {}
	var first: Dictionary = {}
	var extra := 0
	var mn := INF
	var t0: float = Unit.game_sec
	var frames := 0
	while Unit.game_sec - t0 < 10.0 and frames < 6000:
		await get_tree().process_frame
		frames += 1
		for u in men:
			var un: Unit = u
			var m: int = _mirror(un)
			var pv: Variant = last.get(un)
			last[un] = m
			if pv == null or m < 0 or int(pv) < 0 or int(pv) == m:
				continue
			# Первая смена — разворот в сторону хода (рождены лицом по умолчанию)
			if not first.has(un):
				first[un] = true
			else:
				extra += 1
		if frames % 10 == 0:
			mn = minf(mn, _nn(men).x)
	var side_ok := 0
	for u in men:
		var m2: int = _mirror(u)
		var want: int = 1 if GameManager.camera_right().dot(d) < 0.0 else 0
		if m2 == want:
			side_ok += 1
	verdict("A %s: на марше ближайший сосед ≥ %.2f м" % [dname, lim], mn >= lim, "мин %.2f" % mn)
	verdict("B %s: смен зеркала после разворота — 0" % dname, extra == 0, "лишних %d на %d туш" % [extra, men.size()])
	verdict("B %s: зеркало по ходу у всех" % dname, side_ok == men.size(), "%d из %d" % [side_ok, men.size()])
	_kill(men)
	await pframes(40)

func _fight(d: Vector3) -> void:
	print("\n═════ C. бой ═════")
	var start: Vector3 = _base - d * 10.0
	var sid: int = main.spawn_goblin_squad("big_goblin", 7, start, false, 0, false)
	var men: Array = (GameManager.squads[sid]["members"] as Array).duplicate()
	var cs: int = main.spawn_goblin_squad("goblin_spearman", 30, start + d * 3.0, false, 0, false)
	var crowd: Array = (GameManager.squads[cs]["members"] as Array).duplicate()
	for u in men + crowd:
		(u as Unit).set_tick(true)
	_immortal(men)
	_immortal(crowd)
	var fr: Array = _squad("spearman", F, start + d * 14.0, 30, 10, 0.9)
	var foes: Array = fr[1]
	_immortal(foes)
	await pframes(4)
	for u in men + crowd:
		(u as Unit).command_attack(foes[0], true)
	var near_inf := INF
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 25.0:
		await pframes(10)
		for b in men:
			for g in crowd:
				near_inf = minf(near_inf, _xz((b as Unit).global_position, (g as Unit).global_position))
	var sw := 0
	var fighting := 0
	for u in men:
		sw += int(u.get("swept_total"))
		if _in_fight(u):
			fighting += 1
	var mf := INF
	for u in men:
		for f in foes:
			mf = minf(mf, _xz((u as Unit).global_position, (f as Unit).global_position))
	verdict("C туши бьют пехоту (свип накрыл)", sw > 0, "накрыто %d, в контакте %d из %d" % [sw, fighting, men.size()])
	verdict("C туша не отжата от врага (ближайший враг ≤ досягаемости)", mf <= (men[0] as Unit).reach() + 1.0, "%.2f м" % mf)
	verdict("C свои гоблины у туши теснее big_gap_m (разнос только туша к туше)", near_inf < _OptT.big_gap_m - 0.5, "%.2f м" % near_inf)
	_kill(men)
	_kill(crowd)
	_kill(foes)
	await pframes(40)
