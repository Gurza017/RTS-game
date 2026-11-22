extends "res://qa_big_goblin_pair/Test.gd"
## СТЕНД qa_big_walk — ТЗ 20.11.2026: «туши идут в бой развёрнутыми не туда
## (задом/вниз вместо влево) и заметно тормозят на ходу».
## Отряд туш (7, как в партии) и для сравнения отряд гоблинов-копейщиков
## получают приказ хода ВЛЕВО по экрану (против оси camera_right) и вбок-вниз.
## Каждый кадр отрисовки: зеркало спрайта (_flip_h_state) против фактического
## хода, доля скорости от своей и простои.
## Запуск: godot --headless --path . res://qa_big_walk/Test.tscn [-- knob=…]

func _finish() -> void:
	print("\n═════ ИТОГ qa_big_walk: прошло %d, провалов: %d ═════" % [_pass, _fail])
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
	print("  площадка (%.0f, %.0f)" % [_base.x, _base.z])
	if not GameManager.camera_axes_valid():
		verdict("0 оси камеры", false)
		_finish()
		return
	var cr: Vector3 = GameManager.camera_right()
	var cf: Vector3 = GameManager.camera_forward()
	print("  камера: вправо %s, вглубь %s" % [str(cr), str(cf)])
	for kind in ["big_goblin", "goblin_spearman"]:
		for dname in ["влево", "влево-вниз", "вправо"]:
			var d: Vector3 = -cr
			if dname == "влево-вниз":
				d = (-cr - cf).normalized()
			elif dname == "вправо":
				d = cr
			await _walk(kind, d, dname)
			await _walk(kind, d, dname + " (атака)", true)
	_finish()

func _walk(kind: String, d: Vector3, dname: String, attack: bool = false) -> void:
	var cr: Vector3 = GameManager.camera_right()
	print("\n═════ %s: ход %s ═════" % [kind, dname])
	var n: int = 7 if kind == "big_goblin" else 20
	var sp: float = 2.4 if kind == "big_goblin" else 0.9
	var start: Vector3 = _base - d * 14.0
	if attack:
		start = _base - d * 6.0
	var r: Array = _squad(kind, GF, start, n, 4 if kind == "big_goblin" else 5, sp)
	var men: Array = r[1]
	await pframes(20)
	var goal: Vector3 = _base + d * 14.0
	var foes: Array = []
	if attack:
		var fr: Array = _squad("spearman", F, _base + d * 22.0, 20, 5, 0.9)
		foes = fr[1]
		_immortal(foes)
		for f in foes:
			(f as Unit).set_tick(false)
		await pframes(4)
		for u in men:
			(u as Unit).command_attack(foes[0], true)
	else:
		for u in men:
			(u as Unit).command_move(GameManager.land_target((u as Unit).global_position + d * 28.0))
	var frames := 0
	var wrong := 0
	var tot := 0
	var p0: Dictionary = {}
	for u in men:
		p0[u] = (u as Unit).global_position
	var t0: float = Unit.game_sec
	var prev: Dictionary = {}
	var stall := 0
	var samples := 0
	while frames < 900:
		await get_tree().process_frame
		frames += 1
		var moving := 0
		for u in men:
			var un: Unit = u
			if un.state == Unit.State.MOVING or (attack and _xz(un.global_position, (foes[0] as Unit).global_position) > un.reach() + 1.5):
				moving += 1
			var q: Vector3 = un.draw_position()
			var pv: Variant = prev.get(un)
			prev[un] = q
			if pv == null:
				continue
			var dv: Vector3 = q - (pv as Vector3)
			dv.y = 0.0
			if dv.length() < 0.004:
				continue
			tot += 1
			var side: float = cr.dot(dv.normalized())
			# Лист гоблина нарисован лицом ВПРАВО: flip=true — лицом влево
			var flip: bool = un._flip_h_state
			if un._soa >= 0 and GameManager.army.row_rb_b(un._soa) >= 0:
				var sl: PackedFloat32Array = GameManager.army.rb_slot(GameManager.army.row_rb_b(un._soa), GameManager.army.row_rb_i(un._soa))
				if sl.size() > 13:
					flip = sl[13] > 0.5
			if (side < -0.25 and not flip) or (side > 0.25 and flip):
				wrong += 1
		if moving == 0 and frames > 10:
			break
	var dt: float = maxf(0.001, Unit.game_sec - t0)
	var dist := 0.0
	for u in men:
		dist += Vector2((u as Unit).global_position.x - (p0[u] as Vector3).x,
			(u as Unit).global_position.z - (p0[u] as Vector3).z).length()
	dist /= float(men.size())
	var full: float = (men[0] as Unit)._effective_speed() if (men[0] as Unit).has_method("_effective_speed") else (men[0] as Unit).move_speed
	var v: float = dist / dt
	print("    путь %.1f м за %.1f с: %.2f м/с при своей %.2f (move_speed %.2f), кадров %d" % [dist, dt, v, full, (men[0] as Unit).move_speed, frames])
	verdict("%s %s: зеркало по ходу (ошибок ≤ 5 %%)" % [kind, dname], tot > 0 and float(wrong) / float(tot) <= 0.05,
		"против хода %d из %d (%.0f %%)" % [wrong, tot, 100.0 * float(wrong) / float(maxi(1, tot))])
	# В атаке пехота орды срывается в рывок (эталон скорости на конце пути — рывок):
	# скорость судим только на марше, в атаке — печать
	if not attack:
		verdict("%s %s: идёт не медленнее 85 %% своей скорости" % [kind, dname], v >= full * 0.85, "%.2f из %.2f" % [v, full])
	_kill(men)
	_kill(foes)
	await pframes(30)
