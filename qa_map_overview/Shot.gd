extends Node

## ОКОННЫЙ ОБЗОР КАРТЫ (ТЗ 13.11.2026, вечер: русло, берега, зона орды).
## Снимки: вся карта (<out>_all), правый берег (<out>_east), изгиб русла
## (<out>_bend), берег крупно (<out>_bank), брод (<out>_ford), стык биомов
## (<out>_seam). Туман и мозги сторон выключены. Вердиктов нет — картинка.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path . res://qa_map_overview/Shot.tscn -- bg=1 --out=<путь без .png>

var main = null
var _out: String = ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	call_deferred("_run")
	get_tree().create_timer(150.0).timeout.connect(func():
		print("  СТОРОЖ: обзор не завершился за 150 с")
		get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _shot(cam: Camera3D, at: Vector3, size: float, tag: String) -> void:
	main.focus_camera_on(at)
	(main._camera as Node).set_process(true)
	await frames(6)
	(main._camera as Node).set_process(false)
	cam.size = size
	await frames(3)
	await RenderingServer.frame_post_draw
	if _out != "":
		get_viewport().get_texture().get_image().save_png(_out + "_" + tag + ".png")
		print("  снимок: %s_%s.png" % [_out, tag])

func _run() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(10)
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n) and n.has_method("set_process"):
			n.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam: Camera3D = get_viewport().get_camera_3d() as Camera3D
	cam.far = maxf(cam.far, 2000.0)
	await _shot(cam, Vector3(0.0, 0.0, 0.0), 300.0, "all")
	await _shot(cam, Vector3(main.MAP_HALF_X * 0.55, 0.0, 0.0), 170.0, "east")
	await _shot(cam, Vector3(main.river_x(-75.0), 0.0, -75.0), 90.0, "bend")
	var bz: float = 55.0
	await _shot(cam, Vector3(main.river_x(bz), 0.0, bz), 26.0, "bank")
	var wl: float = main.shore_waterline()
	await _shot(cam, Vector3(main.river_x(bz) - wl, 0.0, bz), 11.0, "bank_w")
	await _shot(cam, Vector3(main.river_x(-bz) + wl, 0.0, -bz), 11.0, "bank_e")
	await _shot(cam, Vector3(main.river_x(main.FORD_Z), 0.0, main.FORD_Z), 45.0, "ford")
	await _shot(cam, Vector3(main.river_x(-40.0) + 20.0, 0.0, -40.0), 45.0, "seam")
	print("ОБЗОР ГОТОВ")
	get_tree().quit()
