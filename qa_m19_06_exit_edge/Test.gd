extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 6: ОТРЯДЫ ИЗ КРЕПОСТИ НЕ КУЧКУЮТСЯ У КРАЯ КАРТЫ.
## Вылеченные отряды выходили один за другим: место каждого следующего
## выталкивалось от предыдущего в одну сторону, цепочка упиралась в кромку
## карты, и там отряды складывались друг на друга. Теперь место, легшее у
## кромки или на соседа, ищется кругами внутри карты (GameManager.free_squad_spot).
## Проверяется: 8 отрядов по очереди получают место у точки в 10 м от северной
## кромки — все места не ближе габарита к кромке и не наложены; то же в поле
## (вдали от кромки) — места рядом с заказанной точкой, как раньше.
## A/B: knob=spot_free_ring:0 — прежняя цепочка в кромку.
## godot --headless --path . res://qa_m19_06_exit_edge/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_06_exit_edge"

var _park := Vector3.ZERO

func _place(sid: int, at: Vector3) -> void:
	var men: Array = _members(sid)
	for i in range(men.size()):
		var u: Unit = men[i]
		var p: Vector3 = at + Vector3((float(i % 6) - 2.5) * 0.6, 0, (float(i / 6) - 2.0) * 0.6)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()

## [мин. расстояние до кромки, мин. расстояние между местами, макс. уход от заказа]
func _run_series(wanted: Vector3, n: int) -> Array:
	var spots: Array = []
	var rad := 0.0
	for i in range(n):
		var sid: int = _squad("spearman", P, _park + Vector3(10.0, 0, 10.0), 30, 6)
		await frames(2)
		rad = GameManager.squad_spot_radius(sid)
		var s: Vector3 = GameManager.free_squad_spot(sid, wanted)
		_place(sid, s)
		spots.append(s)
		await frames(2)
	var edge := INF
	var pair := INF
	var far := 0.0
	for i in range(spots.size()):
		var a: Vector3 = spots[i]
		edge = minf(edge, minf(GameManager.map_lim_x - absf(a.x), GameManager.map_lim_z - absf(a.z)))
		far = maxf(far, Vector2(a.x - wanted.x, a.z - wanted.z).length())
		for j in range(i + 1, spots.size()):
			pair = minf(pair, Vector2(a.x - (spots[j] as Vector3).x, a.z - (spots[j] as Vector3).z).length())
	return [edge, pair, far, rad]

func _cases() -> void:
	var on: bool = _Opt.spot_free_ring
	_park = flat_spot(80.0, 80.0)
	print("spot_free_ring = ", on, "; полуоси карты ", GameManager.map_lim_x, " × ", GameManager.map_lim_z)
	# У северной кромки: ищем сухую точку в 10 м от неё
	var wanted := Vector3.INF
	for x in range(-200, 201, 10):
		var p := Vector3(float(x), 0, -(GameManager.map_lim_z - 10.0))
		if GameManager.is_passable(p.x, p.z) and GameManager.is_passable(p.x, p.z + 30.0):
			wanted = p
			break
	verdict("A0 точка у северной кромки найдена", wanted.is_finite(), str(wanted))
	if not wanted.is_finite():
		return
	var r: Array = await _run_series(wanted, 8)
	print("  у кромки: до кромки %.1f м, ближайшая пара мест %.1f м, уход от заказа до %.1f м, габарит отряда %.1f м" % r)
	if on:
		verdict("A1 ни одно место не лежит у кромки (≥ габарит + 7.5 м)", float(r[0]) >= float(r[3]) + 7.5, "%.1f м" % float(r[0]))
		verdict("A2 места не наложены (пара ≥ 2 габаритов)", float(r[1]) >= 2.0 * float(r[3]), "%.1f м" % float(r[1]))
		verdict("A3 места рядом с заказом (≤ 45 м)", float(r[2]) <= 45.0, "%.1f м" % float(r[2]))
	else:
		verdict("A1 (ручка выкл.) прежняя цепочка: место у кромки или наложение",
			float(r[0]) < float(r[3]) + 7.5 or float(r[1]) < 2.0 * float(r[3]), "до кромки %.1f, пара %.1f" % [float(r[0]), float(r[1])])
	for u in GameManager._live_units.duplicate():
		if u != null and is_instance_valid(u):
			(u as Node).queue_free()
	await frames(6)
	# В поле: поведение прежнее — места рядом, без наложения
	var mid: Vector3 = _park + Vector3(45, 0, 55)
	var r2: Array = await _run_series(mid, 5)
	print("  в поле: ближайшая пара мест %.1f м, уход от заказа до %.1f м" % [float(r2[1]), float(r2[2])])
	verdict("B1 в поле места рядом и не наложены", float(r2[1]) >= 2.0 * float(r2[3]) and float(r2[2]) <= 30.0,
		"пара %.1f, уход %.1f" % [float(r2[1]), float(r2[2])])
