extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 05.11.2026, второе письмо, п. 8): башня с
## баллистой, повёрнутой к цели, болт в полёте и круг перезарядки над крышей.
## Вердиктов нет.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_ballista/Shot.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
const _Tower := preload("res://scripts/Tower.gd")

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _snap(tag: String) -> void:
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	u.set_tick(false)
	return u

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://ballista")
	get_tree().create_timer(150.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_GS._ballistae = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			(nd as Node).set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	var spot := Vector3(-40.0, 0.0, -20.0)
	main._clear_trees(spot, 40.0)
	for node in get_tree().get_nodes_in_group("all_units"):
		var u := node as Unit
		if u != null and not u.is_dead() and u.global_position.distance_to(spot) < 45.0:
			u.take_frac_damage(10.0)
	await pframes(6)
	var tw: Castle = _Tower.new()
	tw.faction = Constants.FACTION_PLAYER
	main.world_add(tw)
	tw.global_position = Vector3(spot.x, GameManager.get_terrain_height(spot.x, spot.z), spot.z)
	await pframes(4)
	tw.call("ballista_apply", true, 1)
	# Раненая башня: полоска жизни видна — круг перезарядки обязан стоять
	# НАД ней и не перекрывать (ТЗ 13.11.2026, «Визуал защитной вышки»)
	tw.current_health = tw.max_health * 0.55
	tw.call("refresh_hp_bar")
	# Цель справа-спереди: баллиста довернёт к ней
	var foes: Array = []
	for i in range(8):
		foes.append(_spawn("goblin_spearman", Constants.FACTION_GOBLIN,
			spot + Vector3(14.0 + float(i % 4), 0.0, 8.0 + float(i / 4))))
	cam.jump_to(spot + Vector3(4.0, 0.0, 3.0), 18.0)
	await frames(10)
	var mod = tw.call("ballista_module")
	# Выстрел пошёл — снимок с болтом в полёте и началом перезарядки
	var t := 0
	while int(mod.shots) == 0 and t < 600:
		await get_tree().process_frame
		t += 1
	await frames(6)
	_snap("flight")
	# Середина перезарядки — круг над крышей
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < float(tw.call("ballista_reload_sec")) * 0.45:
		await get_tree().process_frame
	_snap("reload")
	print("баллиста: выстрелов %d, попаданий %d, кадр %d, круг виден=%s, перерисовок круга %d" % [
		int(mod.shots), int(mod.hits), int(mod.frame_dir()), str(mod.ring_visible()), int(mod.ring_redraws)])
	# Крупно: цель слева сзади — поворот в другую сторону
	for f in foes:
		if is_instance_valid(f) and not (f as Unit).is_dead():
			(f as Unit).take_frac_damage(10.0)
	_spawn("goblin_spearman", Constants.FACTION_GOBLIN, spot + Vector3(-15.0, 0.0, -10.0))
	cam.jump_to(spot, 10.0)
	mod.reload_left = 0.0
	var s0: int = int(mod.shots)
	t = 0
	while int(mod.shots) == s0 and t < 600:
		await get_tree().process_frame
		t += 1
	await frames(3)
	_snap("close")
	print("=== qa_ballista/Shot: снимки готовы ===")
	get_tree().quit(0)
