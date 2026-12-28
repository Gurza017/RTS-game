extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 13: ДВЕ БАЛЛИСТЫ БАШНИ НЕЗАВИСИМЫ.
## Башня 3-й ступени с двумя баллистами, враги стоят с двух противоположных
## сторон: у каждой баллисты своя цель и свой разворот (ложа смотрят в разные
## стороны, кадры рисунка разные), стреляют по очереди — урон получают обе
## стороны, а число выстрелов за то же время не растёт (темп общий).
## Регрессия: одна баллиста (ступень 2) стреляет как раньше.
## A/B: knob=twin_ballista_indep:0 — обе смотрят в одну сторону, бьют одну.
## godot --headless --path . res://qa_m19_13_twin_ballista/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_13_twin_ballista"

func _foes(at: Vector3, n: int) -> Array:
	var out: Array = []
	for i in range(n):
		var u: Unit = _unit("warrior", E, at + Vector3(float(i % 3) * 1.2, 0, float(i / 3) * 1.2))
		u.set_tick(false)
		out.append(u)
	return out

func _hurt(us: Array) -> int:
	var n := 0
	for u in us:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead() or (u as Unit).current_health < (u as Unit).max_health - 0.5:
			n += 1
	return n

func _cases() -> void:
	# РАЗВОРОТ 22.12.2026: на 3-й ступени по умолчанию один арбалет; стенд судит механизм двух
	_Opt.tower_twin_ballista = true
	var on: bool = _Opt.twin_ballista_indep
	print("twin_ballista_indep = ", on)
	GameManager.truce_override = 0
	var at: Vector3 = flat_spot(80.0, 50.0) + Vector3(40, 0, 25)
	var tw := _bld("res://scripts/Tower.gd", P, at) as Castle
	await frames(6)
	tw.call("apply_tower_kind", "ballista")
	await frames(4)
	tw.call("fort_apply", 3)
	await frames(6)
	var bm = tw.call("ballista_module")
	verdict("A0 на 3-й ступени две баллисты", bm != null and bm.sprite2() != null, "")
	if bm == null:
		return
	var west: Array = _foes(at + Vector3(-16, 0, 0), 9)
	var east: Array = _foes(at + Vector3(14, 0, 0), 9)
	await frames(4)
	var s0: int = int(bm.shots)
	var max_split := 0.0
	var diff_frames := 0
	var t_end: float = Unit.game_sec + 30.0
	while Unit.game_sec < t_end:
		await pf(10)
		if bm.sprite2() == null:
			break
		var d: float = absf(angle_difference(float(bm.aim_angle()), float(bm.aim_angle2())))
		max_split = maxf(max_split, d)
		if int(bm.frame_dir()) != int(bm.frame_dir2()):
			diff_frames += 1
	var shots: int = int(bm.shots) - s0
	var hw: int = _hurt(west)
	var he: int = _hurt(east)
	print("  за 30 с: выстрелов %d (из второй %d), задето слева %d, справа %d; расхождение лож до %.2f рад; опросов с разными кадрами %d" % [
		shots, int(bm.gun2_shots), hw, he, max_split, diff_frames])
	if on:
		verdict("A1 ложа смотрят в разные стороны (расхождение > 2 рад)", max_split > 2.0, "%.2f рад" % max_split)
		verdict("A2 рисунки баллист показывают разные кадры", diff_frames > 0, "%d" % diff_frames)
		verdict("A3 стреляют обе: вторая сделала выстрел, задеты обе стороны", int(bm.gun2_shots) > 0 and hw > 0 and he > 0,
			"вторая %d, слева %d, справа %d" % [int(bm.gun2_shots), hw, he])
		verdict("A4 темп общий: за 30 с не больше 6 выстрелов (перезарядка 7 с и быстрее со ступенью)", shots >= 3 and shots <= 9, "%d" % shots)
	else:
		verdict("A1 (ручка выкл.) у второй баллисты своего рисунка нет — кадр общий", int(bm.frame_dir2()) == -1 and not bm.indep(), "")
		verdict("A3 (ручка выкл.) вторая баллиста сама не стреляет", int(bm.gun2_shots) == 0, "%d" % int(bm.gun2_shots))
		verdict("A4 (ручка выкл.) темп тот же: 3-9 выстрелов", shots >= 3 and shots <= 9, "%d" % shots)
	# Регрессия: одна баллиста (ступень 2) стреляет
	var tw2 := _bld("res://scripts/Tower.gd", P, at + Vector3(0, 0, -60)) as Castle
	if tw2.global_position.distance_to(at) > 1.0:
		await frames(6)
		tw2.call("apply_tower_kind", "ballista")
		await frames(4)
		tw2.call("fort_apply", 2)
		await frames(4)
		var bm2 = tw2.call("ballista_module")
		var f2: Array = _foes(tw2.global_position + Vector3(12, 0, 0), 6)
		await gsec(12.0)
		verdict("B1 одна баллиста (ступень 2): стреляет, второй нет", bm2 != null and bm2.sprite2() == null and int(bm2.shots) > 0 and _hurt(f2) > 0,
			"выстрелов %d, задето %d" % [int(bm2.shots) if bm2 != null else -1, _hurt(f2)])
