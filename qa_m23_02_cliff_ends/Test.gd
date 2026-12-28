extends "res://qa_lib/Base.gd"
## Партия 22.12.2026, Main 2, ручка nav_cliff_ends. Места из лога (отряды 173, 219).
## A — с верхнего яруса в точку у его кромки боец под стену не уходит;
## B — из-под стены наверх прямой нет, дорога есть; C — ход по ярусу и подъём прежние
const _CMap := preload("res://scripts/map/CustomMap.gd")
func _run() -> void:
	_CMap.selected = _CMap.load_file("Main 2")
	Engine.max_fps = 0
	GameManager.truce_override = 0
	await _boot()
	await _cases()
	_finish()
func _go(list: Array, sec: float) -> Array:
	var us: Array = []
	for q in list:
		var u: Unit = _unit("spearman", P, Vector3(q[0], 0, q[1]))
		us.append(u)
	await frames(3)
	for i in range(list.size()):
		(us[i] as Unit).command_move(GameManager.land_target(Vector3(list[i][2], 0, list[i][3])))
	var low := []
	for _i in list: low.append(99.0)
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < sec:
		await get_tree().physics_frame
		for i in range(us.size()): low[i] = minf(low[i], us[i].global_position.y)
	var out: Array = []
	for i in range(us.size()):
		var p: Vector3 = us[i].global_position
		out.append([low[i], p.y, Vector2(p.x - list[i][2], p.z - list[i][3]).length(), p])
		us[i].queue_free()
	await frames(3)
	return out
func _cases() -> void:
	STAND = "qa_m23_02_cliff_ends"
	verdict("0 карта Main 2", GameManager.get_terrain_height(32, -141) > 6.0, "высота цитадели %.1f" % GameManager.get_terrain_height(32, -141))
	var top: Array = [[9.6, -139.5, 9.5, -130.3], [6.9, -135.5, 8.8, -130.3], [5.6, -135.3, 11.8, -131.3], [54.4, -139.5, 54.5, -130.3]]
	var r: Array = await _go(top, 14.0)
	var bad := 0
	var s := ""
	for q in r:
		if q[0] < 6.5: bad += 1
		s += "низ %.1f, до точки %.1f м; " % [q[0], q[2]]
	verdict("A с яруса под стену не уходят", bad == 0, s)
	var blocked := 0
	var ok := 0
	for q in [[6.5, -127.1, 8.1, -129.9], [5.1, -127.4, 8.1, -129.9], [58.0, -127.2, 56.0, -130.0]]:
		if GameManager.nav_blocked(Vector3(q[0], 0, q[1]), Vector3(q[2], 0, q[3]), 1.5): blocked += 1
		if GameManager.nav_route(Vector3(q[0], 0, q[1]), Vector3(q[2], 0, q[3]), 1.5).size() > 0: ok += 1
	verdict("B из-под стены: прямой нет, обход есть", blocked == 3 and ok == 3, "прямая занята %d из 3, обход %d из 3" % [blocked, ok])
	var r2: Array = await _go([[32, -118, 32, -138], [16.1, -133.4, 14.6, -135.4], [-34.5, -120.5, -43.2, -116.7]], 14.0)
	verdict("C подъём и обычный ход", r2[0][1] > 7.0 and r2[0][2] < 1.5 and r2[1][2] < 1.5 and r2[2][2] < 1.5, "подъём: высота %.1f, до точки %.1f м; ход %.1f и %.1f м" % [r2[0][1], r2[0][2], r2[1][2], r2[2][2]])
