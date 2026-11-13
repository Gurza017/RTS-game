extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 04.11.2026, п. 1): маркер клика [A] — жёлтый
## контур мест армии, сжимающийся к ним, и скрещённые мечи в центре масс.
## Три кадра по ходу вспышки. Вердикт один: вспышка зажглась.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_am_army/Shot.tscn -- --out=<путь без .png> bg=1

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _snap(tag: String) -> void:
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://am_marker")
	get_tree().create_timer(90.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(15)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	var sb = main.get("dev_sandbox")
	var made: int = sb.spawn_army(0)
	print("армия: отрядов %d" % made)
	await frames(30)
	var sm = main.selection_manager
	var men: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if u is Unit and not (u as Unit).is_dead():
			men.append(u)
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	var dest: Vector3 = sb.center + Vector3(30.0, 0.0, 0.0)
	var cam := main.get("_camera") as RTSCamera
	main.set_process(false)
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	cam.jump_to(dest, 60.0)
	await frames(10)
	var fp = sm.get("_fp")
	var f0: int = int(fp.get("am_flashes"))
	sm.order_at_world(dest, true)
	await frames(4)
	_snap("am_0")
	await frames(20)
	_snap("am_1")
	await frames(35)
	_snap("am_2")
	var ok: bool = int(fp.get("am_flashes")) == f0 + 1
	print("  ВЕРДИКТ S1 вспышка [A] зажглась: %s" % ("ПРОШЛО" if ok else "НЕ ПРОШЛО"))
	print("═════ ИТОГ qa_am_army/Shot: провалов: %d ═════" % (0 if ok else 1))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()
