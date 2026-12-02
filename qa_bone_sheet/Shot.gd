extends Node
## ОКОННЫЙ СНИМОК + ПРОВЕРКИ: КОСТЬ ГНОЛЛА ЛИСТОМ (01.12.2026, perf_config.bone_sheet_anim)
##   B1 слой костей — весь лист Gnoll_Bone (4 кадра), кручения нет
##   B2 полёт ведёт ядро: летящих записей ядра > 0, узлов Arrow нет
##   B3 летящие кости в кадре видны (непрозрачные пиксели у точек полёта)
## Снимки (глазу): <out>_a/_b — два кадра полёта, <out>_c — лежащие на земле.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_bone_sheet/Shot.tscn -- nowait=1 bg=1 --out=<путь без .png>
const _Opt := preload("res://scripts/perf_config.gd")
var _out := ""
var _fail := 0
var main = null

func verdict(t: String, ok: bool, d: String = "") -> void:
	if not ok: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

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
		_out = ProjectSettings.globalize_path("user://bone_sheet")
	get_tree().create_timer(120.0).timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	DisplayServer.window_set_size(Vector2i(1280, 720))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	await get_tree().process_frame
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	if main.enemy_ai != null: main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null: main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var spot := Vector3(-60.0, 0.0, 0.0)
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		if (node as Node3D).global_position.distance_to(spot) < 30.0:
			(node as Node).queue_free()
	cam.jump_to(spot, 16.0)
	await frames(10)
	var par: Node = main.get_node_or_null("World")
	if par == null: par = main
	# Веер костей поперёк экрана, медленно (видно несколько кадров листа)
	for i in range(14):
		var z: float = spot.z - 5.0 + float(i) * 0.75
		var st := Vector3(spot.x - 7.0, GameManager.get_terrain_height(spot.x - 7.0, z) + 1.0, z)
		var en := Vector3(spot.x + 7.0, GameManager.get_terrain_height(spot.x + 7.0, z), z)
		GameManager.fire_projectile(par, st, en, st.distance_to(en), 4.0, 0.18, 0.0, null,
			Constants.FACTION_GOBLIN, true)
	await pframes(2)
	var lay = GameManager.bones_mm
	var m: ShaderMaterial = lay.mat
	var nfr: int = int(m.get_shader_parameter("sheet_frames")) if m != null else 0
	var spin: float = float(m.get_shader_parameter("spin_turns")) if m != null else -1.0
	var tex = m.get_shader_parameter("albedo_tex") if m != null else null
	var tw: int = (tex as Texture2D).get_width() if tex is Texture2D else 0
	if _Opt.bone_sheet_anim:
		verdict("B1 слой костей — лист из 4 кадров, кручения нет", nfr == 4 and spin == 0.0 and tw == 256,
			"кадров %d, кручение %.1f, ширина текстуры %d" % [nfr, spin, tw])
	else:
		verdict("B1 (ручка выкл) — прежний обрезанный кадр с кручением", nfr <= 1 and spin > 0.0, "кадров %d, кручение %.1f" % [nfr, spin])
	var core_n: int = GameManager.army.flights_on(lay.core_id)
	verdict("B2 полёт ведёт ядро (записи ядра, узлов нет)", core_n >= 14 and lay.legacy_flight_count() == 0,
		"ядро %d, узлов %d" % [core_n, lay.legacy_flight_count()])
	await pframes(40)
	await frames(2)
	var img_a := get_viewport().get_texture().get_image()
	img_a.save_png(_out + "_a.png")
	await frames(3)
	get_viewport().get_texture().get_image().save_png(_out + "_b.png")
	# Непрозрачные «не-трава» пиксели в полосе полёта: кость светлая (кремовая)
	var light := 0
	for y in range(0, img_a.get_height(), 2):
		for x in range(0, img_a.get_width(), 2):
			var c := img_a.get_pixel(x, y)
			if c.r > 0.7 and c.g > 0.62 and c.b > 0.45:
				light += 1
	verdict("B3 летящие кости видны в кадре", light > 20, "светлых пикселей %d" % light)
	await pframes(150)
	await frames(3)
	get_viewport().get_texture().get_image().save_png(_out + "_c.png")
	print("снимки: %s_a/_b/_c.png" % _out)
	print("═════ ИТОГ qa_bone_sheet: провалов: %d ═════" % _fail)
	get_tree().quit()
