extends Node
## ОКОННЫЙ СНИМОК КРЕПОСТИ (вердиктов нет): крепость целиком, вблизи, башни L3.
##   <godot> --path . --audio-driver Dummy --windowed --resolution 1600x1000 --position -5000,-5000
##       res://qa_m21_shot/Shot.tscn -- bg=1 "map=Main 2" out=<путь без .png>
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _GS := preload("res://scripts/game_settings.gd")
var main = null
var out := "user://fort"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="): out = String(a).substr(4)
	_GS._view_loaded = true
	_GS._new_icons = true
	_GS._new_building_art = true
	call_deferred("_run")
	get_tree().create_timer(100.0, true, false, true).timeout.connect(func(): print("СТОРОЖ"); get_tree().quit(2))

func _snap(nm: String, at: Vector3, h: float) -> void:
	main._camera.jump_to(at, h)
	for i in range(25): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [out, nm])

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(20): await get_tree().physics_frame
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		for n in GameManager.fog.get_children(): if n is Node3D: n.visible = false
		GameManager.fog.visible = false
	for b in get_tree().get_nodes_in_group("all_buildings"): b.set_fog_hidden(false)
	var ct: Node3D = null
	for b2 in get_tree().get_nodes_in_group("all_buildings"):
		if String(b2.building_id) == "citadel": ct = b2
	var c: Vector3 = ct.global_position if ct != null else Vector3.ZERO
	await _snap("all", c + Vector3(0, 0, 30), 75.0)
	await _snap("top", c + Vector3(0, 0, 8), 28.0)
	await _snap("ramp", c + Vector3(-34, 0, 46), 30.0)
	# Башня-баллиста 3-й ступени, колья, ежи — на поляне базы
	var p: Vector3 = main.PLAYER_BASE_ANCHOR
	main._clear_trees(p, 14.0)
	var tw = load("res://scripts/Tower.gd").new()
	tw.faction = 0
	main.world_add(tw)
	tw.global_position = Vector3(p.x, main.get_terrain_height(p.x, p.z), p.z)
	tw.apply_tower_kind("ballista") if tw.has_method("apply_tower_kind") else null
	tw.fort_apply(3)
	var k := 0
	for id in ["stakes", "hedgehog", "stakes", "hedgehog"]:
		var fw = load("res://scripts/ConstructionSite.gd").make_building(id)
		fw.faction = 0
		main.world_add(fw)
		var q := Vector3(p.x - 5.0 + float(k) * 3.2, 0, p.z + 6.0)
		fw.global_position = Vector3(q.x, main.get_terrain_height(q.x, q.z), q.z)
		k += 1
	await _snap("tower", p + Vector3(0, 0, 2), 14.0)
	print("ГОТОВО")
	get_tree().quit()
