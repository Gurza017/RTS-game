extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 03.11.2026, п. 1-2): руина крепости целиком
## (не срезана грунтом) и полоски здоровья из ассетов menu ui — над крышей
## крепости и над бойцами. Вердиктов нет, PNG судит глаз.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_ruin_hpbar/Shot.tscn -- --out=<путь без .png> bg=1

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://ruin_hpbar")
	var dog := Timer.new()
	dog.wait_time = 120.0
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
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		(node as Node).queue_free()
	await pframes(8)
	var spot := Vector3(0.0, 0.0, 0.0)
	for r in range(0, 80, 4):
		var found := false
		for k in range(16):
			var ang: float = TAU * float(k) / 16.0
			var p := Vector3(cos(ang) * float(r), 0.0, sin(ang) * float(r))
			var wet := false
			for dx in [-25.0, 0.0, 25.0]:
				for dz in [-15.0, 0.0, 15.0]:
					if main.near_river(p.x + dx, p.z + dz, main.RIVER_BANK + 3.0):
						wet = true
			if not wet:
				spot = p
				found = true
				break
		if found:
			break
	# Живая крепость с половиной здоровья — полоска над крышей
	var keep := Castle.new()
	keep.faction = Constants.FACTION_PLAYER
	main.world_add(keep)
	keep.global_position = Vector3(spot.x - 14.0, GameManager.get_terrain_height(spot.x - 14.0, spot.z), spot.z)
	# Вторая крепость — сразу в руину (штатный путь Building.spawn_ruin)
	var doomed := Castle.new()
	doomed.faction = Constants.FACTION_ENEMY
	main.world_add(doomed)
	doomed.global_position = Vector3(spot.x + 14.0, GameManager.get_terrain_height(spot.x + 14.0, spot.z), spot.z)
	await pframes(4)
	doomed.spawn_ruin()
	doomed.get_parent().remove_child(doomed)
	doomed.queue_free()
	await pframes(6)
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(4)
	keep.take_damage(keep.max_health * 0.5, null)
	# Раненые копейщики перед крепостью — полоски бойцов
	var sp_scene := load("res://scenes/units/Spearman.tscn") as PackedScene
	var men: Array = []
	for i in range(6):
		var u := sp_scene.instantiate() as Unit
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		var x: float = spot.x - 20.0 + float(i) * 1.6
		var z: float = spot.z + 9.0
		u.global_position = Vector3(x, GameManager.get_terrain_height(x, z), z)
		await pframes(1)
		u.take_damage(u.max_health * (0.75 - 0.12 * float(i)), null)
		men.append(u)
	GameManager.set_hp_bars_forced(true)     # тумблер Alt — полоски у всех
	await pframes(30)
	await frames(10)
	for h in [38.0, 60.0]:
		cam.jump_to(Vector3(spot.x, 0.0, spot.z), h)
		await frames(20)
		var img := get_viewport().get_texture().get_image()
		var path := "%s_h%d.png" % [_out, int(h)]
		img.save_png(path)
		print("снимок: ", path)
	# Панель: отряд копейщиков (шкала опыта) и крепость с наймом (производство)
	var sm = main.selection_manager
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "spearman")
	for m in men:
		GameManager.add_to_squad(sid, m)
	if GameManager.squads.has(sid):
		GameManager.squads[sid]["kills"] = 5
	sm.select_units(men)
	await frames(15)
	get_viewport().get_texture().get_image().save_png("%s_panel_squad.png" % _out)
	keep.queue_unit("worker", {}, 30.0)
	sm.select_units([keep])
	await pframes(120)
	await frames(10)
	get_viewport().get_texture().get_image().save_png("%s_panel_keep.png" % _out)
	print("=== qa_ruin_hpbar: снимки готовы ===")
	get_tree().quit(0)
