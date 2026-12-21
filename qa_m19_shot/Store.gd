extends "res://qa_lib/Base.gd"
## ТЗ 19.12.2026 — ОКОННЫЕ СНИМКИ СКЛАДА И КУЗНИЦЫ (для глаз, вердиктов нет):
## панель склада во всех состояниях (пусто / идёт / очередь / второй склад),
## значки работ над складами, вкладки кузницы.
## godot --path . res://qa_m19_shot/Store.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка>
var _out := "user://m19_shot"

func _init() -> void:
	STAND = "qa_m19_shot_store"

func _snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = "%s/%s.png" % [_out, tag]
	img.save_png(p)
	print("СНИМОК ", ProjectSettings.globalize_path(p))

func _look(at: Vector3, zoom: float = 30.0) -> void:
	var cam = main.get("_camera")
	if cam == null:
		cam = get_viewport().get_camera_3d()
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
	_rich(P)
	var o: Vector3 = flat_spot(60.0, 40.0)
	var c: Vector3 = o + Vector3(30, 0, 20)
	var a := _bld("res://scripts/Storehouse.gd", P, c + Vector3(-7, 0, 0))
	var b := _bld("res://scripts/Storehouse.gd", P, c + Vector3(7, 0, 0))
	await frames(6)
	await _look(c)
	_select([a])
	await frames(8)
	await _snap("s01_store_idle")
	GameManager.eco_buy(P, "wood", a)
	await frames(8)
	await gsec(2.0)
	await _snap("s02_store_one_active")
	GameManager.eco_buy(P, "stone", a)
	GameManager.eco_buy(P, "gold", a)
	await frames(8)
	await gsec(2.0)
	await _snap("s03_store_queue3")
	_select([b])
	await frames(8)
	await _snap("s04_second_store_selected")
	_select([])
	await frames(8)
	await _snap("s05_badges_world")
	var sm := _bld("res://scripts/Smithy.gd", P, c + Vector3(0, 0, 9))
	await frames(6)
	_select([sm])
	await frames(10)
	if main.hud != null and main.hud.has_method("show_forge"):
		main.hud.call("show_forge", sm)
	await frames(10)
	await _snap("s06_forge_tabs")
	if main.hud != null and main.hud.has_method("forge_set_tab"):
		main.hud.call("forge_set_tab", "tower")
	await frames(10)
	await _snap("s07_forge_tower_tab")
