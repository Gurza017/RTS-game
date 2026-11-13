extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 03.11.2026): пыль бега, марша толпой и
## конницы; огонь на повреждённом замке; всплеск в реке. Вердиктов нет.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_dust_fx/Shot.tscn -- --out=<путь без .png> bg=1

const _GS := preload("res://scripts/game_settings.gd")

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _mk_squad(fac: int, kind: String, scene: String, at: Vector3, n: int, cols: int) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = load(scene).instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % cols) * 0.9, 0.0, float(i / cols) * 0.9)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _go(sid: int, d: Vector3, run: bool) -> void:
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m):
			(m as Unit).command_move((m as Unit).global_position + d)
			(m as Unit).sprinting = run

func _snap(tag: String) -> void:
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _wait_game(sec: float) -> void:
	var t0: float = Unit.game_sec
	var cap: int = 2000
	while Unit.game_sec - t0 < sec and cap > 0:
		await get_tree().process_frame
		cap -= 1

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://dust_fx")
	get_tree().create_timer(150.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_GS._dust_fx = true
	_GS._fire_fx = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var fx = GameManager.ground_fx()

	# ── 1. ПЫЛЬ ──────────────────────────────────────────────────────────────
	var spot := Vector3(-40.0, 0.0, -20.0)
	cam.jump_to(spot, 34.0)
	await frames(10)
	var run := _mk_squad(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn",
		spot + Vector3(-22.0, 0.0, -6.0), 24, 6)
	var walk := _mk_squad(Constants.FACTION_GOBLIN, "goblin_spearman", "res://scenes/units/GoblinSpearman.tscn",
		spot + Vector3(-22.0, 0.0, 3.0), 30, 6)
	var cav := _mk_squad(Constants.FACTION_GOBLIN, "goblin_rider", "res://scenes/units/GoblinPigRider.tscn",
		spot + Vector3(-24.0, 0.0, 10.0), 6, 3)
	await pframes(8)
	_go(run, Vector3(50.0, 0.0, 0.0), true)
	_go(walk, Vector3(50.0, 0.0, 0.0), false)
	_go(cav, Vector3(50.0, 0.0, 0.0), false)
	await _wait_game(4.0)
	_snap("dust_a")
	var c: Vector2 = GameManager.squad_centre_xz(run)
	if c.is_finite():
		cam.jump_to(Vector3(c.x, 0.0, c.y + 4.0), 16.0)
	await _wait_game(1.0)
	_snap("dust_close")
	var c2: Vector2 = GameManager.squad_centre_xz(cav)
	if c2.is_finite():
		cam.jump_to(Vector3(c2.x, 0.0, c2.y), 16.0)
	await _wait_game(0.8)
	_snap("dust_cav")
	print("пыль: облачков %d, у потолка %d" % [int(fx.dust_spawned), int(fx.dust_capped)])

	# ── 2. ОГОНЬ ─────────────────────────────────────────────────────────────
	var bld: Building = null
	for n in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)):
		if n is Building and not (n as Building).is_dead():
			bld = n
			break
	if bld != null:
		bld._fog_hidden = false
		bld.visible = true
		# Ступени ТЗ 05.11 (п. 7): дым → дым в 2-3 точках → очаги → пламя
		cam.jump_to(bld.global_position, 26.0)
		await frames(6)
		for st in [[0.78, "smoke_1"], [0.55, "smoke_2"], [0.35, "fire_a"], [0.15, "fire_b"]]:
			bld.current_health = bld.max_health * float(st[0])
			await _wait_game(3.0)
			_snap(String(st[1]))
		print("огонь: языков %d, клубов дыма %d" % [int(fx.fire_spawned), int(fx.smoke_spawned)])
		bld.current_health = bld.max_health

	# ── 2б. ВОЗРОЖДЕНИЕ И ПАДЕНИЕ ТРОЛЛЯ (ТЗ 05.11, пп. 5 и 9) ─────────────────
	# Суша без воды: место старта колонн (они ушли на 50 м вперёд)
	var rs := spot + Vector3(-14.0, 0.0, -2.0)
	cam.jump_to(rs, 14.0)
	await frames(8)
	var ru: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
	ru.faction = Constants.FACTION_PLAYER
	main.world_add(ru)
	ru.global_position = Vector3(rs.x, GameManager.get_terrain_height(rs.x, rs.z), rs.z)
	ru.sync_row()
	await frames(4)
	fx.raise_cloud(ru.global_position, ru)
	await _wait_game(0.15)
	_snap("raise_a")
	await _wait_game(0.35)
	_snap("raise_b")
	await _wait_game(0.8)
	_snap("raise_c")
	var tr: Unit = load("res://scenes/units/Troll.tscn").instantiate()
	tr.faction = Constants.FACTION_GOBLIN
	main.world_add(tr)
	var tp := rs + Vector3(8.0, 0.0, -2.0)
	tr.global_position = Vector3(tp.x, GameManager.get_terrain_height(tp.x, tp.z), tp.z)
	tr.sync_row()
	cam.jump_to(tp, 22.0)
	await frames(8)
	tr.set_tick(false)
	tr.take_damage(999999.0, null)
	await get_tree().create_timer(0.85).timeout
	_snap("troll_fall")

	# ── 3. ВСПЛЕСК ───────────────────────────────────────────────────────────
	var wet := Vector3.INF
	var x: float = -150.0
	while x < 150.0 and not wet.is_finite():
		var z: float = -60.0
		while z < 60.0:
			if GameManager.is_water(x, z) and not GameManager.is_water(x + 2.0, z):
				wet = Vector3(x - 1.0, 0.0, z)
				break
			z += 4.0
		x += 2.0
	if wet.is_finite():
		cam.jump_to(wet, 16.0)
		await frames(6)
		fx.splash(wet.x, wet.z, 3.0)
		fx.splash(wet.x - 3.0, wet.z + 2.5, 3.0)
		await _wait_game(0.3)
		_snap("splash")
	print("=== qa_dust_fx/Shot: снимки готовы ===")
	get_tree().quit(0)
