extends "res://qa_big_goblin_pair/Test.gd"
## ЗОНД qa_tz1120big/Probe — ТЗ 20.11.2026 (четвёртое письмо, п. 6): туши.
## Отряд туш (7, как в партии) рождается штатно (Main.spawn_goblin_squad),
## марширует штатной разметкой орды (GoblinAI._set_horde_formation) в одну
## сторону; сцены: чистое поле, сквозь толпу своих гоблинов, подход атакой к
## далёкому отряду. Печатает: дистанции между тушами (мин./медиана ближайшего
## соседа) в покое и на марше, смены зеркала по буферу ядра rb_slot[13] на
## тушу за 10 с и по каждой смене — состояние и ход.
## Запуск: godot --headless --path . res://qa_tz1120big/Probe.tscn [-- knob=…]

var _flip_log: Array = []

func _finish() -> void:
	print("\n═════ ИТОГ qa_tz1120big/Probe ═════")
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
	var cr: Vector3 = GameManager.camera_right()
	var cf: Vector3 = GameManager.camera_forward()
	print("  площадка (%.0f, %.0f), камера вправо %s" % [_base.x, _base.z, str(cr)])
	if OS.get_cmdline_user_args().has("wave=1"):
		await _wave()
		_finish()
		return
	var scs: Array = ["поле", "толпа", "атака", "бой"]
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("sc="):
			scs = String(a).substr(3).split(",")
	for sc in scs:
		for dname in (["влево", "вправо"] if sc == "бой" else ["влево", "вправо", "вглубь"]):
			var d: Vector3 = -cr
			if dname == "вправо":
				d = cr
			elif dname == "вглубь":
				d = Vector3(cf.x, 0.0, cf.z).normalized()
			await _scene(sc, d, dname)
	_finish()

func _mirror(u: Unit) -> int:
	if u._soa < 0:
		return -1
	var b: int = GameManager.army.row_rb_b(u._soa)
	if b < 0:
		return -1
	var sl: PackedFloat32Array = GameManager.army.rb_slot(b, GameManager.army.row_rb_i(u._soa))
	if sl.size() <= 13:
		return -1
	return 1 if sl[13] > 0.5 else 0

func _dists(men: Array) -> Vector2:
	var mn := INF
	var nn: Array = []
	for a in men:
		if not is_instance_valid(a) or (a as Unit).is_dead():
			continue
		var best := INF
		for b in men:
			if b == a or not is_instance_valid(b) or (b as Unit).is_dead():
				continue
			best = minf(best, _xz((a as Unit).global_position, (b as Unit).global_position))
		if best < INF:
			nn.append(best)
			mn = minf(mn, best)
	nn.sort()
	return Vector2(mn, nn[nn.size() / 2] if not nn.is_empty() else INF)

func _scene(sc: String, d: Vector3, dname: String) -> void:
	print("\n═════ %s, ход %s ═════" % [sc, dname])
	var start: Vector3 = _base - d * 18.0
	var sid: int = main.spawn_goblin_squad("big_goblin", 7, start, false, 0, false)
	var men: Array = (GameManager.squads[sid]["members"] as Array).duplicate()
	for u in men:
		(u as Unit).set_tick(true)
	var crowd: Array = []
	if sc == "толпа" or sc == "бой":
		var cs: int = main.spawn_goblin_squad("goblin_spearman", 30, start + d * 4.0, false, 0, false)
		crowd = (GameManager.squads[cs]["members"] as Array).duplicate()
	await pframes(150)
	var ds: Vector2 = _dists(men)
	print("    покой после рождения: мин %.2f м, медиана ближайшего %.2f м (sep_radius %.2f)" % [ds.x, ds.y, (men[0] as Unit).sep_radius()])
	var foes: Array = []
	var goal: Vector3 = _base + d * 22.0
	if sc == "бой":
		_immortal(men)
		_immortal(crowd)
		var fr2: Array = _squad("spearman", F, start + d * 16.0, 30, 10, 0.9)
		foes = fr2[1]
		_immortal(foes)
		await pframes(4)
		for u in men:
			(u as Unit).command_attack(foes[0], true)
		for u in crowd:
			(u as Unit).command_attack(foes[0], true)
	elif sc == "атака":
		var fr: Array = _squad("spearman", F, _base + d * 30.0, 20, 5, 0.9)
		foes = fr[1]
		_immortal(foes)
		for f in foes:
			(f as Unit).set_tick(false)
		await pframes(4)
		for u in men:
			(u as Unit).command_attack(foes[0], true)
	else:
		var course: Vector3 = d
		var slots: Array = main.goblin_ai._set_horde_formation(sid, goal, men.size(), course)
		for i in range(men.size()):
			(men[i] as Unit).command_move(GameManager.land_target(slots[i]))
		if not crowd.is_empty():
			var cs2: int = (crowd[0] as Unit).squad_id
			var sl2: Array = main.goblin_ai._set_horde_formation(cs2, goal + d * 2.0, crowd.size(), course)
			for i in range(crowd.size()):
				(crowd[i] as Unit).command_move(GameManager.land_target(sl2[i]))
	var last: Dictionary = {}
	var flips: Dictionary = {}
	var t0: float = Unit.game_sec
	var mn_march := INF
	var frames := 0
	var printed := 0
	var dur: float = 30.0 if sc == "бой" else 10.0
	var fl_mv := 0
	var fl_st := 0
	while Unit.game_sec - t0 < dur and frames < 12000:
		await get_tree().process_frame
		frames += 1
		for u in men:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var un: Unit = u
			var m: int = _mirror(un)
			var pv: Variant = last.get(un)
			last[un] = m
			if pv != null and int(pv) != m and m >= 0 and int(pv) >= 0:
				flips[un] = int(flips.get(un, 0)) + 1
				if un._mv_moving:
					fl_mv += 1
				else:
					fl_st += 1
				if printed < (40 if sc == "бой" else 14):
					printed += 1
					var side: float = GameManager.camera_right().dot(un._mv_dir)
					var fside: float = GameManager.camera_right().dot(un._facing)
					print("      смена #%d t=%.2f: %d→%d state=%d mv=%s mv_side=%.2f facing_side=%.2f tgt=%s gdflip=%s hunting=%s" % [
						un.get_instance_id() % 1000, Unit.game_sec - t0, int(pv), m, un.state, str(un._mv_moving), side, fside,
						str(un.attack_target != null), str(un._flip_h_state), str(un.hunting)])
		if frames % 10 == 0:
			var dm: Vector2 = _dists(men)
			mn_march = minf(mn_march, dm.x)
	var tot := 0
	var mx := 0
	for u in flips:
		tot += int(flips[u])
		mx = maxi(mx, int(flips[u]))
	var de: Vector2 = _dists(men)
	print("    из них на ходу %d, стоя %d" % [fl_mv, fl_st])
	print("    за %.1f с: смен зеркала всего %d (макс. на тушу %d), мин. дистанция на ходу %.2f м, в конце мин %.2f / медиана %.2f" % [
		Unit.game_sec - t0, tot, mx, mn_march, de.x, de.y])
	if sc == "атака" or sc == "бой":
		var sw := 0
		for u in men:
			if is_instance_valid(u):
				sw += int(u.get("swept_total"))
		print("    накрыто свипом: %d" % sw)
	_kill(men)
	_kill(crowd)
	_kill(foes)
	await pframes(40)

## Живая волна орды: две туши-отряда и два отряда копейщиков-гоблинов у
## деревни, штатный _launch, мозг орды работает; 90 с счёта смен зеркала
func _wave() -> void:
	var gai = main.goblin_ai
	var v: Vector3 = gai.village
	print("
═════ волна орды от деревни (%.0f, %.0f) ═════" % [v.x, v.z])
	var sids: Array = []
	var bigs: Array = []
	for k in range(4):
		var uid: String = "big_goblin" if k % 2 == 0 else "goblin_spearman"
		var at: Vector3 = v + Vector3(-30.0 - float(k) * 8.0, 0.0, float(k % 2) * 10.0)
		var np: Vector2 = GameManager.nearest_passable(at.x, at.z)
		if np.is_finite():
			at = Vector3(np.x, 0.0, np.y)
		var sid: int = main.spawn_goblin_squad(uid, 7 if uid == "big_goblin" else 30, at, false, 0, false)
		sids.append(sid)
		for u in GameManager.squads[sid]["members"]:
			(u as Unit).set_tick(true)
			if uid == "big_goblin":
				bigs.append(u)
	gai.clock = maxf(gai.clock, 2400.0)
	gai.set_process(true)
	await pframes(30)
	gai._launch("main", sids)
	var last: Dictionary = {}
	var flips: Dictionary = {}
	var back: Dictionary = {}
	var last_t: Dictionary = {}
	var t0: float = Unit.game_sec
	var printed := 0
	var win_t: float = t0
	var win_n := 0
	var mn := INF
	var frames := 0
	while Unit.game_sec - t0 < 90.0:
		await get_tree().process_frame
		frames += 1
		for u in bigs:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var un: Unit = u
			var m: int = _mirror(un)
			var pv: Variant = last.get(un)
			last[un] = m
			if pv != null and int(pv) != m and m >= 0 and int(pv) >= 0:
				flips[un] = int(flips.get(un, 0)) + 1
				win_n += 1
				var lt: Variant = last_t.get(un)
				if lt != null and Unit.game_sec - float(lt) < 2.0:
					back[un] = int(back.get(un, 0)) + 1
				last_t[un] = Unit.game_sec
				if printed < 40:
					printed += 1
					print("      смена #%d t=%.2f: %d→%d state=%d mv=%s mv_side=%.2f facing_side=%.2f tgt=%s hunting=%s settled=%s" % [
						un.get_instance_id() % 1000, Unit.game_sec - t0, int(pv), m, un.state, str(un._mv_moving),
						GameManager.camera_right().dot(un._mv_dir), GameManager.camera_right().dot(un._facing),
						str(un.attack_target != null), str(un.hunting), str(un._settled)])
		if frames % 10 == 0:
			for sid in sids:
				if GameManager.squads.has(sid) and String(GameManager.squads[sid].get("unit_type", "")) == "big_goblin":
					pass
			var dm: Vector2 = _dists(bigs.slice(0, 7))
			mn = minf(mn, dm.x)
		if Unit.game_sec - win_t >= 10.0:
			var st: Dictionary = {}
			for u in bigs:
				if is_instance_valid(u):
					st[(u as Unit).state] = int(st.get((u as Unit).state, 0)) + 1
			print("    окно %.0f-%.0f с: смен зеркала %d (на тушу %.1f), состояния %s, мин. дист. отряда 1 %.2f" % [
				win_t - t0, Unit.game_sec - t0, win_n, float(win_n) / float(maxi(1, bigs.size())), str(st), mn])
			win_t = Unit.game_sec
			win_n = 0
			mn = INF
	var tot := 0
	var tb := 0
	for u in flips:
		tot += int(flips[u])
	for u in back:
		tb += int(back[u])
	print("    итог 90 с: смен %d на %d туш, из них обратных в 2 с: %d" % [tot, bigs.size(), tb])
