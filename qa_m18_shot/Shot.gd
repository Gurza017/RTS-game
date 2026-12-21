extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026 — ОКОННЫЕ СНИМКИ (headless слеп к отрисовке): панели во
## всех состояниях и башни по ступеням. Вердиктов нет — снимки для глаз.
## godot --path . res://qa_m18_shot/Shot.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка>
var _out := "user://m18_shot"

func _init() -> void:
	STAND = "qa_m18_shot"

func _snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = "%s/%s.png" % [_out, tag]
	img.save_png(p)
	print("СНИМОК ", ProjectSettings.globalize_path(p))

func _look(at: Vector3) -> void:
	var cam = main.get("_camera")
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam != null and cam.has_method("jump_to"):
		cam.set_process(false)
		cam.jump_to(at, 38.0)
	await frames(10)

func _cases() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			_out = String(a).substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	if GameManager.fog != null:
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var o: Vector3 = flat_spot(80.0, 50.0)
	var c: Vector3 = o + Vector3(40, 0, 25)
	# Башни: баллиста L2, баллиста L3, лучники L3
	var t2 := _bld("res://scripts/Tower.gd", P, c + Vector3(-12, 0, -4)) as Castle
	var t3 := _bld("res://scripts/Tower.gd", P, c + Vector3(0, 0, -4)) as Castle
	var ta := _bld("res://scripts/Tower.gd", P, c + Vector3(12, 0, -4)) as Castle
	await frames(6)
	t2.call("apply_tower_kind", "ballista")
	t3.call("apply_tower_kind", "ballista")
	await frames(4)
	t2.call("fort_apply", 2)
	t3.call("fort_apply", 3)
	ta.call("fort_apply", 3)
	await frames(6)
	await _look(c)
	_select([])
	await _snap("01_towers_L2_L3")
	var sid: int = _squad("spearman", P, c + Vector3(0, 0, 10), 20, 5)
	await frames(4)
	_select(_members(sid))
	await frames(8)
	await _snap("02_spearman_panel")
	var keep := _bld("res://scripts/Castle.gd", P, c + Vector3(-25, 0, 14)) as Castle
	await frames(4)
	_select([keep])
	await frames(6)
	await _snap("03_castle_idle")
	keep.def_start()
	keep.train_from_config("worker")
	keep.train_from_config("worker")
	await frames(8)
	await _snap("04_castle_queue")
	var bar := _bld("res://scripts/Barracks.gd", P, c + Vector3(25, 0, 14)) as Castle
	await frames(4)
	_select([bar])
	await frames(6)
	await _snap("05_barracks_idle")
	bar.def_start()
	GameManager.eco_buy(P, "train_spearman", bar)
	bar.train_from_config("spearman")
	await frames(8)
	await _snap("06_barracks_queue")
	bar.def_apply(1)
	_select([])
	_select([bar])
	await frames(8)
	await _snap("07_barracks_roof")
	var sh := _bld("res://scripts/Storehouse.gd", P, c + Vector3(0, 0, 22)) as Building
	await frames(4)
	_select([sh])
	await frames(6)
	await _snap("08_store_idle")
	GameManager.eco_buy(P, "wood", sh)
	GameManager.eco_buy(P, "stone", sh)
	await frames(8)
	await _snap("09_store_upg")
	GameManager.eco_cancel(P, "stone")
	await frames(6)
	await _snap("10_store_cancel1")
	_select([t3])
	await frames(6)
	await _snap("11_tower_L3_panel")
	_select([])
	await _look(c + Vector3(0, 0, 8))
	await _snap("12_badges")
