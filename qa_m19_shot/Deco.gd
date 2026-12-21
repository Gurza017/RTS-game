extends "res://qa_lib/Base.gd"
## ТЗ 19.12.2026 — ОКОННЫЕ СНИМКИ мелкого декора крупным планом (грибы, тыквы):
## «тонут и обрезаются по краю». Вердиктов нет — снимки для глаз.
## godot --path . res://qa_m19_shot/Deco.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка>
var _out := "user://m19_deco"

func _init() -> void:
	STAND = "qa_m19_shot/Deco"

func _snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = "%s/%s.png" % [_out, tag]
	img.save_png(p)
	print("СНИМОК ", ProjectSettings.globalize_path(p))

func _cases() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			_out = String(a).substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	if GameManager.fog != null:
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam = main.get("_camera")
	cam.set_process(false)
	var veg = GameManager.veg
	var shots := 0
	var seen := {}
	for s in veg._slots:
		if s == null or s.bucket == null or s.scale > 1.1:
			continue
		var key: int = s.bucket.get_instance_id()
		if int(seen.get(key, 0)) >= 1:
			continue
		seen[key] = int(seen.get(key, 0)) + 1
		var at := Vector3(s.pos.x, 0.0, s.pos.z)
		print("декор ", at, " h=", s.scale, " y=", s.pos.y, " грунт=", GameManager.get_terrain_height(at.x, at.z))
		cam.jump_to(at, 3.0)
		await frames(6)
		await _snap("deco_%02d" % shots)
		shots += 1
		if shots >= 12:
			break
