extends Node
## ОКОННЫЕ СНИМКИ (вердиктов нет): what=menu|editor|worker, out=<путь без .png>
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _GS := preload("res://scripts/game_settings.gd")
var out := "user://ui"
var what := "menu"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="): out = String(a).substr(4)
		elif String(a).begins_with("what="): what = String(a).substr(5)
	_GS._view_loaded = true
	_GS._new_icons = true
	_GS._new_building_art = true
	call_deferred("_run")
	get_tree().create_timer(80.0, true, false, true).timeout.connect(func(): print("СТОРОЖ"); get_tree().quit(2))

func _snap(nm: String) -> void:
	for i in range(12): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [out, nm])

func _run() -> void:
	if what == "menu":
		var mm = load("res://scenes/MainMenu.tscn").instantiate()
		get_tree().root.add_child(mm)
		for i in range(5): await get_tree().process_frame
		mm.show_page("battle")
		mm.custom_map_pick("Main 2")
		await _snap("menu")
	elif what == "editor":
		var ed = load("res://scenes/MapEditor.tscn").instantiate()
		get_tree().root.add_child(ed)
		for i in range(6): await get_tree().process_frame
		ed.open_map("Main 2")
		ed._fill_brushes(12)
		await _snap("editor")
	else:
		var main = load("res://scenes/Main.tscn").instantiate()
		get_tree().root.add_child(main)
		for i in range(20): await get_tree().physics_frame
		GameManager.build_unlock[0] = 2
		var w: Array = []
		for u in GameManager._live_units:
			if u is Worker and int(u.faction) == 0: w.append(u)
		var sm = main.selection_manager
		sm._clear_selection()
		for n in w.slice(0, 5): sm._select(n)
		GameManager.on_selection_changed(sm.selected_units)
		var p: Vector3 = main.PLAYER_BASE_ANCHOR
		main._clear_trees(p, 14.0)
		for k in range(3):
			var tw = load("res://scripts/Tower.gd").new()
			tw.faction = 0
			main.world_add(tw)
			tw.global_position = Vector3(p.x - 6.0 + k * 6.0, main.get_terrain_height(p.x, p.z), p.z - 3.0)
			tw.apply_tower_kind("ballista")
			tw.fort_apply(k + 1)
		main._camera.jump_to(p + Vector3(0, 0, -1), 13.0)
		for i in range(60): await get_tree().physics_frame
		await _snap("worker")
	print("ГОТОВО")
	get_tree().quit()
