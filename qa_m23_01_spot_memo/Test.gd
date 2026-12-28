extends "res://qa_lib/Base.gd"
## Партия 22.12.2026, ручка spot_memo: место у флажка считается по описи отрядов.
## A — ответ тот же, что у прежнего обхода (место и блок); B — дешевле в разы;
## C — опись не живёт дольше операции (сдвинутый отряд виден следующему вызову)
func _cases() -> void:
	STAND = "qa_m23_01_spot_memo"
	var o: Vector3 = flat_spot(70, 60)
	var c: Vector3 = o + Vector3(35, 0, 30)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var sids: Array = []
	for i in range(70):
		var ring: float = 4.0 + float(i) * 0.36
		var a: float = float(i) * 2.4
		sids.append(_squad("spearman", P if i % 5 != 0 else E, c + Vector3(cos(a) * ring, 0, sin(a) * ring * 0.8), 20, 5))
	await frames(6)
	var b: Building = _bld("res://scripts/Barracks.gd", P, o + Vector3(4, 0, 4))
	await frames(3)
	var wr: float = sqrt(60.0) * 0.5 * GameManager.SQUAD_SPOT_SPACING + 0.4
	var diff := 0
	var worst_d := 0.0
	var us := [0, 0]
	var mx := [0, 0]
	var n := 0
	for k in range(24):
		var at: Vector3 = c + Vector3(rng.randf_range(-22, 22), 0, rng.randf_range(-18, 18))
		var res := [[], []]
		for pas in range(2):
			var m: int = pas if k % 2 == 0 else 1 - pas
			_Opt.spot_memo = m == 1
			b._rally_cells.clear()
			var t0 := Time.get_ticks_usec()
			if m == 1: GameManager.spot_memo_begin()
			var s1: Vector3 = GameManager.free_squad_spot(sids[1], at, {}, wr)
			var s2: Vector3 = b._rally_block_spot(sids[1], at, wr, s1)
			if m == 1: GameManager.spot_memo_end()
			var dt: int = Time.get_ticks_usec() - t0
			us[m] += dt
			mx[m] = maxi(mx[m], dt)
			res[m] = [s1, s2]
		n += 1
		var d: float = maxf((res[0][0] as Vector3).distance_to(res[1][0]), (res[0][1] as Vector3).distance_to(res[1][1]))
		worst_d = maxf(worst_d, d)
		if d > 0.01: diff += 1
	verdict("A место и блок те же", diff == 0, "разошлось %d из %d, худшее %.3f м" % [diff, n, worst_d])
	verdict("B дешевле хотя бы втрое", us[1] * 3 < us[0], "прежний %.2f мс (пик %.1f), опись %.2f мс (пик %.1f)" % [us[0] * 0.001 / n, mx[0] * 0.001, us[1] * 0.001 / n, mx[1] * 0.001])
	_Opt.spot_memo = true
	var far: Vector3 = o + Vector3(66, 0, 56)
	var s_far: Vector3 = GameManager.free_squad_spot(sids[1], far, {}, 2.0)
	for u in _members(sids[2]):
		(u as Unit).global_position = far
		(u as Unit).hold_post(far)
		(u as Unit).sync_row()
	var s_far2: Vector3 = GameManager.free_squad_spot(sids[1], far, {}, 2.0)
	verdict("C опись свежая на каждый приказ", s_far2.distance_to(far) > s_far.distance_to(far) + 1.0 and GameManager._spot_rows.is_empty(), "сдвиг до %.1f м, после %.1f м" % [s_far.distance_to(far), s_far2.distance_to(far)])
