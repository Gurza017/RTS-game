extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ СНИМОК РЕКИ: БЕРЕГА, БРОД, ТЕЧЕНИЕ (ТЗ 13.11.2026, вода)
## ═══════════════════════════════════════════════════════════════════════════
## Четыре кадра: брод целиком (<out>_ford), русло вдаль (<out>_wide), берег крупно
## (<out>_bank), тот же берег через 1.5 с (<out>_bank_t2 — рисунок течения
## обязан сдвинуться; порог 150 точек — без течения меняется 30-70 от
## анимации декора, с течением 330+). Вердикты: оба меша воды на месте, материал реки —
## шейдер с течением, стена берега и пена — ленты с шейдером (A4), кадры
## t1/t2 различаются в полосе воды. Запуск:
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path . res://qa_river_vis/Shot.tscn -- bg=1 --out=<путь без .png>

const _Opt := preload("res://scripts/perf_config.gd")
var main = null
var _out: String = ""
var _pass: int = 0
var _fail: int = 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	call_deferred("_run")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 120 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_river_vis: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

func _shot(cam: Camera3D, at: Vector3, size: float, tag: String) -> Image:
	main.focus_camera_on(at)
	(main._camera as Node).set_process(true)
	await frames(6)
	(main._camera as Node).set_process(false)
	cam.size = size
	await frames(3)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if _out != "":
		img.save_png(_out + "_" + tag + ".png")
		print("  снимок: %s_%s.png" % [_out, tag])
	return img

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
	var world: Node = main.get("_world")
	var river: MeshInstance3D = world.get_node_or_null("River") as MeshInstance3D if world != null else null
	var ford: MeshInstance3D = world.get_node_or_null("FordShallows") as MeshInstance3D if world != null else null
	verdict("A1 меши реки и брода на месте", river != null and ford != null)
	var flow_ok: bool = river != null and river.material_override is ShaderMaterial
	verdict("A2 материал реки — шейдер с течением", flow_ok)
	# Второй заход 13.11: стена берега и слитная пена — лентами с шейдером
	var wall: MeshInstance3D = world.get_node_or_null("BankWall") as MeshInstance3D if world != null else null
	var foam: MeshInstance3D = world.get_node_or_null("RiverFoam") as MeshInstance3D if world != null else null
	verdict("A4 каменная стена берега и пена у уреза — ленты с шейдером",
		wall != null and wall.material_override is ShaderMaterial
		and foam != null and foam.material_override is ShaderMaterial)
	main.set_process(false)
	var cam: Camera3D = get_viewport().get_camera_3d() as Camera3D
	var fz: float = main.FORD_Z
	await _shot(cam, Vector3(main.river_x(fz), 0.0, fz), 40.0, "ford")
	await _shot(cam, Vector3(main.river_x(-70.0), 0.0, -70.0), 60.0, "wide")
	var bz: float = 60.0
	var bank := Vector3(main.river_x(bz) + main.RIVER_HALF_W * 0.6, 0.0, bz)
	var i1: Image = await _shot(cam, bank, 18.0, "bank")
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1500:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var i2: Image = get_viewport().get_texture().get_image()
	if _out != "":
		i2.save_png(_out + "_bank_t2.png")
		print("  снимок: %s_bank_t2.png" % _out)
	var diff := 0
	var w: int = mini(i1.get_width(), i2.get_width())
	var h: int = mini(i1.get_height(), i2.get_height())
	for y in range(0, h, 8):
		for x in range(0, w, 8):
			var c1: Color = i1.get_pixel(x, y)
			var c2: Color = i2.get_pixel(x, y)
			if absf(c1.r - c2.r) + absf(c1.g - c2.g) + absf(c1.b - c2.b) > 0.06:
				diff += 1
	var want_flow: bool = _Opt.river_flow_fx
	verdict("A3 течение двигает рисунок воды (сменилось %d точек)" % diff,
		(diff > 150) == want_flow, "river_flow_fx=%s" % str(want_flow))
	_finish()
