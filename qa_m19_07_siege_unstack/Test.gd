extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 7: КАТАПУЛЬТЫ НЕ СЛИПАЮТСЯ В ОДИН СПРАЙТ.
## Орудие заякорено (расталкивание его не двигает), и два якоря, оказавшиеся в
## одной точке, не разводил никто. Теперь стоящее орудие отходит от соседнего.
## Проверяется: три отряда по 3 орудия, все девять поставлены в одну точку —
## через 12 с ближайшая пара не теснее 2.0 м, никто не ушёл дальше 12 м;
## орудия, стоящие врозь (4.2 м), не двигаются вовсе; приказ хода исполняется.
## A/B: knob=siege_unstack:0 — орудия остаются друг в друге.
## godot --headless --path . res://qa_m19_07_siege_unstack/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_07_siege_unstack"

func _min_pair(us: Array) -> float:
	var m := INF
	for i in range(us.size()):
		for j in range(i + 1, us.size()):
			m = minf(m, (us[i] as Unit).global_position.distance_to((us[j] as Unit).global_position))
	return m

func _cases() -> void:
	var on: bool = _Opt.siege_unstack
	print("siege_unstack = ", on)
	var at: Vector3 = flat_spot(70.0, 60.0) + Vector3(20, 0, 30)
	var guns: Array = []
	for k in range(3):
		var sid: int = _squad("catapult", P, at + Vector3(float(k) * 0.1, 0, 0), 3, 3)
		guns.append_array(_members(sid))
	for g in guns:
		(g as Unit).global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
		(g as Unit).sync_row()
	await frames(4)
	print("  до: ближайшая пара %.2f м" % _min_pair(guns))
	await gsec(12.0)
	var mp: float = _min_pair(guns)
	var far := 0.0
	for g in guns:
		far = maxf(far, (g as Unit).global_position.distance_to(at))
	print("  через 12 с: ближайшая пара %.2f м, дальше всех %.1f м от точки" % [mp, far])
	if on:
		verdict("A1 девять орудий из одной точки разошлись (пара ≥ 2.0 м)", mp >= 2.0, "%.2f м" % mp)
		verdict("A2 никто не ушёл далеко (≤ 12 м)", far <= 12.0, "%.1f м" % far)
	else:
		verdict("A1 (ручка выкл.) орудия остались друг в друге (пара < 0.5 м)", mp < 0.5, "%.2f м" % mp)
	# Стоящие врозь не двигаются
	var sid2: int = _squad("catapult", P, at + Vector3(-18, 0, 0), 3, 3)
	var apart: Array = _members(sid2)
	for i in range(apart.size()):
		var p: Vector3 = at + Vector3(-18.0 + float(i) * 4.2, 0, 0)
		(apart[i] as Unit).global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		(apart[i] as Unit).sync_row()
	await frames(4)
	var p0: Array = []
	for g in apart:
		p0.append((g as Unit).global_position)
	await gsec(5.0)
	var drift := 0.0
	for i in range(apart.size()):
		if not is_instance_valid(apart[i]):
			verdict("B0 орудие стенда живо", false, "орудие %d погибло — окружение стенда" % i)
			return
		drift = maxf(drift, (apart[i] as Unit).global_position.distance_to(p0[i]))
	verdict("B1 орудия, стоящие врозь (4.2 м), не двигаются", drift < 0.05, "сдвиг %.2f м" % drift)
	# Приказ хода исполняется
	var goal: Vector3 = at + Vector3(-18.0, 0, 14.0)
	for i in range(apart.size()):
		(apart[i] as Unit).command_move(goal + Vector3(float(i) * 4.2, 0, 0), false)
	await gsec(14.0)
	var miss := 0.0
	for i in range(apart.size()):
		miss = maxf(miss, (apart[i] as Unit).global_position.distance_to(goal + Vector3(float(i) * 4.2, 0, 0)))
	verdict("B2 приказ хода исполнен (до места ≤ 1.5 м)", miss <= 1.5, "%.2f м" % miss)
