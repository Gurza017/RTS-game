extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 13.11.2026, ночь): лагерь орды целиком
## (кусты, тыквенные поля, кости и пики), руина хижины гоблинов рядом с живой
## и берега реки (валуны вперемешку, правый берег серый). Вердиктов нет.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_goblin_camp/Shot.tscn -- --out=<путь без .png> bg=1

const _GoblinHutS := preload("res://scripts/goblin/GoblinHut.gd")

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _shot(name: String) -> void:
	await frames(20)
	var path := "%s_%s.png" % [_out, name]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://goblin_camp")
	var dog := Timer.new()
	dog.wait_time = 150.0
	dog.one_shot = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	await get_tree().process_frame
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
	await pframes(8)
	var c: Vector3 = main.goblin_village_center()
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
		(b as Building).set_fog_hidden(false)
	# Одна хижина — в руину штатным путём (Building.spawn_ruin)
	var best = null
	var bd := INF
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
		if b is _GoblinHutS and not (b as Node).get_script() == null:
			var d: float = (b as Node3D).global_position.distance_to(c)
			if (b as Building).building_id == "goblin_hut" and d < bd:
				bd = d
				best = b
	if best != null:
		var bp: Vector3 = (best as Node3D).global_position
		print("руина хижины в ", bp)
		(best as Building).spawn_ruin()
		best.get_parent().remove_child(best)
		best.queue_free()
		await pframes(6)
		cam.jump_to(bp, 22.0)
		await _shot("ruin_close")
	cam.jump_to(c, 70.0)
	await _shot("camp")
	cam.jump_to(c + Vector3(-40.0, 0.0, 22.0), 35.0)
	await _shot("pumpkins")
	cam.jump_to(c + Vector3(main.CAMP_SHRINE.x, 0.0, main.CAMP_SHRINE.y), 25.0)
	await _shot("shrine")
	cam.jump_to(c + Vector3(-25.0, 0.0, 15.0), 110.0)
	await _shot("camp_wide")
	# Берега реки вдали от брода
	var z0: float = main.FORD_Z + 60.0
	var x0: float = main.river_x(z0)
	cam.jump_to(Vector3(x0, 0.0, z0), 45.0)
	await _shot("banks")
	cam.jump_to(Vector3(x0, 0.0, z0 - 140.0), 45.0)
	await _shot("banks2")
	print("=== qa_goblin_camp: снимки готовы ===")
	get_tree().quit(0)
