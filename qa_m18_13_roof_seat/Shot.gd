extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 13 — ОКОННЫЕ СНИМКИ посадки на крышах: башня
## лучников и башня-баллиста на ступенях 0-3, бараки и крепость на 1-3.
## Вердиктов нет — снимки для глаз (headless слеп к отрисовке).
## godot --path . res://qa_m18_13_roof_seat/Shot.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка> [knob=roof_deck_fit:0]
var _out := "user://m18_roof"

func _init() -> void:
	STAND = "qa_m18_13_roof_seat/Shot"

func _snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = "%s/%s.png" % [_out, tag]
	img.save_png(p)
	print("СНИМОК ", ProjectSettings.globalize_path(p))

func _look(at: Vector3, zoom: float) -> void:
	var cam = main.get("_camera")
	if cam != null and cam.has_method("jump_to"):
		cam.set_process(false)
		cam.jump_to(at, zoom)
	await frames(10)

func _cases() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			_out = String(a).substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	if GameManager.fog != null:
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var at: Vector3 = flat_spot(80.0, 44.0)
	print("площадка ", at)
	if not at.is_finite():
		at = Vector3(120, 0, 120)
	var made: Array = []
	# Ряд 1: башни лучников 0-3; ряд 2: башни-баллисты 0-3
	for lv in [0, 1, 2, 3]:
		var ta := _bld("res://scripts/Tower.gd", P, at + Vector3(-18 + lv * 12, 0, -9)) as Castle
		var tb := _bld("res://scripts/Tower.gd", P, at + Vector3(-18 + lv * 12, 0, 9)) as Castle
		made.append(ta)
		made.append(tb)
		await frames(6)
		tb.call("apply_tower_kind", "ballista")
		await frames(4)
		if lv > 0:
			ta.call("fort_apply", lv)
			tb.call("fort_apply", lv)
	await frames(20)
	await pf(40)
	await _look(at + Vector3(0, 0, -13), 17.0)
	await _snap("1_towers_archers_0_3")
	await _look(at + Vector3(0, 0, 5), 17.0)
	await _snap("2_towers_ballista_0_3")
	for b in made:
		(b as Building).take_damage(9999999.0, null)
	for u in GameManager._live_units.duplicate():
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(999999.0, null)
	await frames(10)
	await pf(20)
	var bars: Array = []
	for lv in [1, 2, 3]:
		var bar := _bld("res://scripts/Barracks.gd", P, at + Vector3(-28 + lv * 14, 0, -10)) as Castle
		await frames(6)
		bar.def_apply(lv)
	for lv in [1, 2, 3]:
		var keep := _bld("res://scripts/Castle.gd", P, at + Vector3(-40 + lv * 20, 0, 10)) as Castle
		await frames(6)
		keep.def_apply(lv)
	await frames(20)
	await pf(60)
	await _look(at + Vector3(0, 0, -13), 17.0)
	await _snap("3_barracks_1_3")
	await _look(at + Vector3(-10, 0, 6), 17.0)
	await _snap("4_castle_1_2")
	await _look(at + Vector3(14, 0, 6), 17.0)
	await _snap("5_castle_2_3")
