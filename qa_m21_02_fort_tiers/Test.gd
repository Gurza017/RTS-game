extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026: ярусы крепости проходимы по ступеням, стены — нет.
## Другая карта: "fort=Main 3".
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_02_fort_tiers"

func _go(sid: int, to: Vector3, sec: float) -> Vector2:
	var sm = main.selection_manager
	_select(_members(sid))
	sm.order_at_world(to, false)
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < sec:
		await gsec(1.0)
		if _near(sid, to, 9.0) >= 0.9: break
	return Vector2(_near(sid, to, 9.0), Unit.game_sec - t0)

func _near(sid: int, to: Vector3, r: float) -> float:
	var ms: Array = _members(sid)
	var k := 0
	for u in ms:
		if Vector2(u.global_position.x - to.x, u.global_position.z - to.z).length() < r: k += 1
	return float(k) / float(maxi(ms.size(), 1))

func _run() -> void:
	var nm := "Main 2"
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("fort="): nm = String(a).substr(5)
	_CMap.selected = _CMap.load_file(nm)
	Engine.max_fps = 0
	GameManager.truce_override = 0
	await _boot()
	await _cases()
	_finish()

func _cases() -> void:
	var ct: Dictionary = _CMap.objects_of(_CMap.data, "citadel")[0]
	var c := Vector3(float(ct["x"]), 0.0, float(ct["z"]) + 5.0)
	var h := func(lx: float, lz: float) -> float: return GameManager.get_terrain_height(c.x + lx, c.z + lz)
	verdict("A1 ярусы: низ, середина, верх", h.call(34.0, 50.0) < 1.6 and absf(h.call(0.0, 24.0) - 4.0) < 1.2 and absf(h.call(0.0, 2.0) - 8.0) < 1.2,
		"%.1f / %.1f / %.1f м" % [h.call(34.0, 50.0), h.call(0.0, 24.0), h.call(0.0, 2.0)])
	var steep := 0
	for q in [[-34.0, 38.0], [34.0, 38.0], [0.0, 14.0], [-32.0, -2.0], [32.0, -2.0]]:
		for d in range(-5, 6):
			if GameManager.is_cliff(c.x + float(q[0]) + (float(d) if absf(float(q[0])) != 32.0 else 0.0), c.z + float(q[1]) + (float(d) if absf(float(q[0])) == 32.0 else 0.0)): steep += 1
	verdict("A2 подъёмы — не скала", steep == 0, "точек скалы %d" % steep)
	verdict("A3 кромка яруса — скала", GameManager.is_cliff(c.x + 18.0, c.z + 32.5) or GameManager.is_cliff(c.x + 18.0, c.z + 33.5), "")
	var wall := Vector2(c.x - 19.0, c.z + 28.8)
	verdict("A4 стена непроходима, рядом — проходимо", not GameManager.is_passable(wall.x, wall.y) and GameManager.is_passable(wall.x, wall.y - 4.0), "")
	# Отряды с двух берегов: копейщики на верх, лучники на балкон — разом
	var w1: Vector3 = Vector3(c.x - 34.0, 0, c.z + 68.0)
	var e1: Vector3 = Vector3(c.x + 34.0, 0, c.z + 68.0)
	var s1: int = _squad("spearman", P, w1, 30, 10)
	var s2: int = _squad("archer", P, e1, 30, 10)
	await frames(10)
	var top := Vector3(c.x - 4.0, 0, c.z + 2.0)
	var bal := Vector3(c.x + 40.0, 0, c.z + 12.0)
	_select(_members(s1)); main.selection_manager.order_at_world(top, false)
	_select(_members(s2)); main.selection_manager.order_at_world(bal, false)
	Engine.time_scale = 3.0
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 75.0 and (_near(s1, top, 9.0) < 0.9 or _near(s2, bal, 9.0) < 0.9):
		await gsec(1.0)
	Engine.time_scale = 1.0
	verdict("B1 копейщики поднялись на верхний ярус", _near(s1, top, 9.0) >= 0.9, "%.0f %% за %.0f с" % [_near(s1, top, 9.0) * 100.0, Unit.game_sec - t0])
	verdict("B2 лучники встали на балкон", _near(s2, bal, 9.0) >= 0.9, "%.0f %%" % (_near(s2, bal, 9.0) * 100.0))
	var low := 0
	var inw := 0
	for u in _members(s1) + _members(s2):
		if u.global_position.y < 2.5: low += 1
		if GameManager.army.bld_depth(u.global_position.x, u.global_position.z, 0.0) > 0.15: inw += 1
	verdict("B3 никто не остался внизу и не стоит в стене", low <= 2 and inw == 0, "внизу %d, в стене %d" % [low, inw])
	var mpos: Vector3 = main.PLAYER_BASE_ANCHOR
	var route = GameManager.nav_route(mpos, top) if GameManager.has_method("nav_route") else null
	verdict("C1 дорога от базы игрока к цитадели есть", GameManager.army.nav_comp_at(mpos.x, mpos.z, 4) == GameManager.army.nav_comp_at(top.x, top.z, 4), "")
	verdict("C2 дорога от базы красного есть", GameManager.army.nav_comp_at(main.ENEMY_BASE_ANCHOR.x, main.ENEMY_BASE_ANCHOR.z, 4) == GameManager.army.nav_comp_at(top.x, top.z, 4), "")
