extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 5: ДЛИННЫЙ СРОК АРЕНДЫ МАРША НА ПРЯМОЙ БЕЗ ЧУЖИХ
## (ручка march_cad_straight_sec, 5 с вместо 2.5).
## Идущего ведёт ядро, а в GDScript он возвращается по сроку аренды — раз в
## 2.5 с без единого дела (на марше армии — треть возвратов). Если прошлая
## аренда истекла сама (чужих рядом не было), следующая берёт срок 5 с. Угол
## дороги, брод, упор и чужого по-прежнему стережёт ядро и будит раньше срока.
##   S — прямой марш 80 м: длинная аренда берётся, отряды доходят и встают на посты не хуже и не дольше;
##   T — поворот приказом на ходу: отряд сразу слушается и встаёт на посты;
##   F — брод (дорога с углами): переходят все, встают на посты, не дольше;
##   I — чужой на пути: бой начинается не позже, чем без ручки.
## godot --headless --path . res://qa_m20_05_march_lease/Test.tscn -- nowait=1
const N := 60

func _init() -> void:
	STAND = "qa_m20_05_march_lease"

func _kill(arr: Array) -> void:
	for u in arr:
		if u != null and is_instance_valid(u):
			(u as Node).queue_free()
	await pf(8)

## Итог марша: дошли ли все, дальний от поста, время, наибольший заказанный срок
func _wait_arrive(men: Array, limit: float, t0: float, long_seen: Array) -> Dictionary:
	var arrived := false
	while Unit.game_sec - t0 < limit:
		await pf(6)
		var moving := 0
		for u in men:
			if u == null or not is_instance_valid(u):
				continue
			var un := u as Unit
			if un.state == Unit.State.MOVING:
				moving += 1
				if un._auto_pilot and un._march_cad_asked > 2.6:
					long_seen[0] = int(long_seen[0]) + 1
		if moving == 0 and Unit.game_sec - t0 > 2.0:
			arrived = true
			break
	var off := 0.0
	var alive := 0
	var dbg := {}
	var far := 0
	for u in men:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		alive += 1
		var un2 := u as Unit
		var d2: float = Vector2(un2.position.x - un2.post_pos.x, un2.position.z - un2.post_pos.z).length()
		off = maxf(off, d2)
		if d2 > 1.0:
			far += 1
			var k := "st%d pv%s" % [int(un2.state), str(un2._post_valid)]
			dbg[k] = int(dbg.get(k, 0)) + 1
	if far > 0 or alive < men.size():
		print("    отладка: далеко от поста %d %s; всего %d, живых %d, невалидных ссылок %d" % [far, str(dbg), men.size(), alive, men.filter(func(x): return x == null or not is_instance_valid(x)).size()])
	return {"arrived": arrived, "off": off, "sec": Unit.game_sec - t0, "alive": alive, "long": int(long_seen[0])}

func _spawn(o: Vector3, squads: int) -> Array:
	var men: Array = []
	for k in range(squads):
		var sid: int = _squad("spearman", P, o + Vector3(float(k % 2) * 6.0, 0, float(k / 2) * 9.0), N, 6)
		men.append_array(_members(sid))
	await pf(8)
	return men

func _straight(on: bool, o: Vector3, turn: bool) -> Dictionary:
	_Opt.march_cad_straight_sec = 5.0 if on else 0.0
	var men: Array = await _spawn(o, 4)
	_select(men)
	await frames(2)
	var t0: float = Unit.game_sec
	var long_seen := [0]
	main.selection_manager.order_at_world(o + Vector3(80, 0, 6), false)
	if turn:
		# Девять секунд хода (аренда уже длинная), затем приказ под прямым углом
		while Unit.game_sec - t0 < 9.0:
			await pf(6)
			for u in men:
				if (u as Unit)._auto_pilot and (u as Unit)._march_cad_asked > 2.6:
					long_seen[0] = int(long_seen[0]) + 1
		var c := Vector3.ZERO
		for u in men:
			c += (u as Unit).position
		c /= float(men.size())
		var goal := Vector3(c.x, 0, c.z + 34.0)
		_select(men)
		await frames(1)
		main.selection_manager.order_at_world(goal, false)
		var tt: float = Unit.game_sec
		# Через 1.5 с все, кто идёт, идут к новой цели (скорость смотрит в +z)
		while Unit.game_sec - tt < 1.5:
			await pf(3)
		var wrong := 0
		var going := 0
		for u in men:
			var un := u as Unit
			if un.state == Unit.State.MOVING and un.velocity.length() > 0.2:
				going += 1
				if un.velocity.z < 0.3 * un.velocity.length():
					wrong += 1
		var r: Dictionary = await _wait_arrive(men, 90.0, t0, long_seen)
		r["wrong"] = wrong
		r["going"] = going
		await _kill(men)
		return r
	var res: Dictionary = await _wait_arrive(men, 90.0, t0, long_seen)
	await _kill(men)
	return res

func _start_z(x0: float) -> float:
	for zc in [24.0, -30.0, 28.0, -34.0, 34.0, -40.0]:
		var z0: float = float(main.FORD_Z) + zc
		var ok := true
		for i in N:
			if not GameManager.is_passable(x0 + float(i % 6) * 0.8, z0 + float(i / 6) * 0.8):
				ok = false
				break
		if ok and not main.in_ford_walk(z0) and not main.in_ford_walk(z0 + 8.0):
			return z0
	return INF

func _ford(on: bool) -> Dictionary:
	_Opt.march_cad_straight_sec = 5.0 if on else 0.0
	var axis: float = main.river_x(float(main.FORD_Z))
	var x0: float = axis + float(main.RIVER_HALF_W) + float(main.RIVER_BANK) + 26.0
	var z0: float = _start_z(x0)
	if not is_finite(z0):
		return {}
	var sid: int = _squad("spearman", P, Vector3(x0, 0, z0), N, 6)
	var men: Array = _members(sid)
	await pf(8)
	_select(men)
	await frames(2)
	var t0: float = Unit.game_sec
	var long_seen := [0]
	main.selection_manager.order_at_world(Vector3(axis - float(main.RIVER_HALF_W) - float(main.RIVER_BANK) - 30.0, 0, float(main.FORD_Z)), false)
	var res: Dictionary = await _wait_arrive(men, 120.0, t0, long_seen)
	var cx := 0.0
	for u in men:
		if is_instance_valid(u):
			cx += (u as Unit).position.x
	res["crossed"] = cx / float(maxi(men.size(), 1)) < axis - float(main.RIVER_HALF_W)
	await _kill(men)
	return res

## Чужой отряд стоит на пути: через сколько секунд игры начинается бой
func _intercept(on: bool, o: Vector3) -> float:
	_Opt.march_cad_straight_sec = 5.0 if on else 0.0
	var men: Array = await _spawn(o, 2)
	var foes: Array = _members(_squad("warrior", E, o + Vector3(62, 0, 2), 30, 3))
	await pf(8)
	_select(men)
	await frames(2)
	var t0: float = Unit.game_sec
	main.selection_manager.order_at_world(o + Vector3(84, 0, 4), false)
	var at := -1.0
	while Unit.game_sec - t0 < 60.0:
		await pf(3)
		var fight := 0
		for u in men:
			if u != null and is_instance_valid(u) and (u as Unit).state == Unit.State.ATTACKING:
				fight += 1
		if fight >= 5:
			at = Unit.game_sec - t0
			break
	await _kill(men)
	await _kill(foes)
	return at

func _cases() -> void:
	var was: float = _Opt.march_cad_straight_sec
	var o: Vector3 = flat_spot(110.0, 84.0) + Vector3(12, 0, 12)
	main._clear_area_of_resources(o + Vector3(45, 0, 30), 100.0)
	# Чужие постройки у точки приказа отряд берёт авто-агро и на пост не встаёт — поле стенда без них
	for g in Constants.enemy_building_groups(P):
		for b in get_tree().get_nodes_in_group(g):
			(b as Node).queue_free()
	await frames(4)
	print("\n═════ S. Прямой марш 80 м ═════")
	var s1: Dictionary = await _straight(true, o, false)
	var s0: Dictionary = await _straight(false, o, false)
	print("  с ручкой: %.1f с, дальний от поста %.2f м, длинных аренд замечено %d | без: %.1f с, %.2f м, длинных %d" % [
		float(s1["sec"]), float(s1["off"]), int(s1["long"]), float(s0["sec"]), float(s0["off"]), int(s0["long"])])
	verdict("S1 длинная аренда на прямой берётся (и только с ручкой)", int(s1["long"]) > 50 and int(s0["long"]) == 0, "%d / %d" % [int(s1["long"]), int(s0["long"])])
	verdict("S2 отряды дошли и встали, все живы", bool(s1["arrived"]) and int(s1["alive"]) == 4 * N, "за %.1f с, живых %d" % [float(s1["sec"]), int(s1["alive"])])
	verdict("S3 на постах не хуже, чем без ручки (≤ 1.0 м)", float(s1["off"]) <= maxf(1.0, float(s0["off"]) + 0.2), "%.2f против %.2f м" % [float(s1["off"]), float(s0["off"])])
	verdict("S4 марш не дольше (+5 %)", float(s1["sec"]) <= float(s0["sec"]) * 1.05 + 0.5, "%.1f против %.1f с" % [float(s1["sec"]), float(s0["sec"])])
	print("\n═════ T. Поворот приказом на ходу ═════")
	var t1: Dictionary = await _straight(true, o, true)
	var t0d: Dictionary = await _straight(false, o, true)
	print("  с ручкой: не туда идут %d из %d через 1.5 с, %.1f с, от поста %.2f м | без: %d из %d, %.1f с, %.2f м" % [
		int(t1["wrong"]), int(t1["going"]), float(t1["sec"]), float(t1["off"]), int(t0d["wrong"]), int(t0d["going"]), float(t0d["sec"]), float(t0d["off"])])
	verdict("T1 через 1.5 с после приказа не туда идёт не больше, чем без ручки (+3)", int(t1["going"]) > 100 and int(t1["wrong"]) <= int(t0d["wrong"]) + 3,
		"%d против %d" % [int(t1["wrong"]), int(t0d["wrong"])])
	verdict("T2 после поворота дошли и встали на посты", bool(t1["arrived"]) and float(t1["off"]) <= maxf(1.0, float(t0d["off"]) + 0.2),
		"%.2f против %.2f м" % [float(t1["off"]), float(t0d["off"])])
	print("\n═════ F. Брод ═════")
	if main.river_live() and main.has_method("river_x"):
		var f1: Dictionary = await _ford(true)
		var f0: Dictionary = await _ford(false)
		verdict("F0 площадка у брода нашлась", not f1.is_empty() and not f0.is_empty())
		if not f1.is_empty() and not f0.is_empty():
			print("  с ручкой: %.1f с, от поста %.2f м, длинных аренд %d | без: %.1f с, %.2f м" % [
				float(f1["sec"]), float(f1["off"]), int(f1["long"]), float(f0["sec"]), float(f0["off"])])
			verdict("F1 отряд перешёл брод и встал, все живы", bool(f1["arrived"]) and bool(f1["crossed"]) and int(f1["alive"]) == N,
				"за %.1f с, живых %d" % [float(f1["sec"]), int(f1["alive"])])
			verdict("F2 за рекой на постах не хуже (≤ 1.0 м)", float(f1["off"]) <= maxf(1.0, float(f0["off"]) + 0.2), "%.2f против %.2f м" % [float(f1["off"]), float(f0["off"])])
			verdict("F3 переход не дольше (+5 %)", float(f1["sec"]) <= float(f0["sec"]) * 1.05 + 1.0, "%.1f против %.1f с" % [float(f1["sec"]), float(f0["sec"])])
	else:
		verdict("F0 река и брод на карте есть", false)
	print("\n═════ I. Чужой на пути ═════")
	var i1: float = await _intercept(true, o)
	var i0: float = await _intercept(false, o)
	verdict("I1 бой начался в обоих случаях", i1 > 0.0 and i0 > 0.0, "%.1f и %.1f с" % [i1, i0])
	verdict("I2 с ручкой бой начинается не позже (+0.6 с)", i1 > 0.0 and i1 <= i0 + 0.6, "%.1f против %.1f с" % [i1, i0])
	_Opt.march_cad_straight_sec = was
