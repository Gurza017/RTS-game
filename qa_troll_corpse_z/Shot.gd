extends Node

## ОКОННЫЙ СНИМОК (ТЗ 14.11.2026, п. 6): живые поверх туши тролля.
## Тролль гибнет, копейщики встают НА тушу — за точкой гибели (дальше от
## камеры, где прежде их накрывал рисунок) и перед ней. Вердикт по пикселям:
## доля «синих» (цвет игрока) пикселей в рамке заднего ряда на туше. A/B — `knob=big_corpse_under:0`.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path . res://qa_troll_corpse_z/Shot.tscn -- bg=1 --out=<путь без .png>

var main = null
var _out: String = ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	call_deferred("_run")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ"); get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _blue_frac(img: Image, r: Rect2i) -> float:
	var n := 0
	var b := 0
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			var c: Color = img.get_pixel(x, y)
			n += 1
			if c.b > c.r + 0.08 and c.b > 0.35:
				b += 1
	return float(b) / float(maxi(n, 1))

func _run() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.call_deferred("thaw_lairs_now")
	await frames(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	var lair = GameManager.troll_lair
	var troll: Unit = null
	if lair != null:
		for t in lair.trolls:
			if is_instance_valid(t):
				troll = t
				break
	if troll == null:
		print("тролля нет"); get_tree().quit(); return
	var base := Vector3(0.0, 0.0, -40.0)
	troll.global_position = Vector3(base.x, GameManager.get_terrain_height(base.x, base.z), base.z)
	troll.sync_row()
	troll.set_tick(false)
	main.focus_camera_on(base)
	await frames(4)
	(main._camera as Node).set_process(false)
	(get_viewport().get_camera_3d() as Camera3D).size = 26.0
	troll.take_damage(troll.max_health * 10.0, null)
	await pframes(150)
	# Копейщики встают на тушу: ряд за точкой гибели (накрывал прежде) и ряд перед
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "spearman")
	var scene: PackedScene = Building.PRELOAD_SCENES["spearman"]
	for i in range(16):
		var u: Unit = scene.instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		var px: float = base.x + float(i % 8) * 0.9 - 3.2
		var pz: float = base.z - 1.5 + float(i / 8) * 2.5
		u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
		u.set_tick(false)
	await frames(30)
	var img: Image = get_viewport().get_texture().get_image()
	var cam := get_viewport().get_camera_3d()
	var c0: Vector2 = cam.unproject_position(base + Vector3(0.0, 0.0, -1.5))
	var r := Rect2i(int(c0.x) - 100, int(c0.y) - 45, 150, 50)   # левее реки: вода тоже «синяя»
	var f: float = _blue_frac(img, r)
	print("  синих в рамке за точкой гибели: %.3f" % f)
	print("  ВЕРДИКТ Z1 копейщики на туше видны: %s  — доля %.3f (порог 0.06)" % ["ПРОШЛО" if f > 0.06 else "НЕ ПРОШЛО", f])
	if _out != "":
		img.save_png(_out + ".png")
		print("снимок: %s.png" % _out)
	print("=== QA_TROLL_CORPSE_Z DONE ===")
	get_tree().quit()
