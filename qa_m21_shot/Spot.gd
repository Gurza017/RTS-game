extends Node
## ОКОННЫЙ СНИМОК места карты: "map=…" at=x,z,высота out=<путь>
var main = null
func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(80.0, true, false, true).timeout.connect(func(): get_tree().quit(2))
func _run() -> void:
	var out := "user://spot"; var pts: Array = []
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="): out = String(a).substr(4)
		elif String(a).begins_with("at="): pts.append(Array(String(a).substr(3).split_floats(",")))
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(20): await get_tree().physics_frame
	GameManager.fog.enabled = false
	GameManager.fog.visible = false
	for b in get_tree().get_nodes_in_group("all_buildings"): b.set_fog_hidden(false)
	for k in range(pts.size()):
		main._camera.jump_to(Vector3(pts[k][0], 0, pts[k][1]), pts[k][2])
		for i in range(25): await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [out, k])
	print("ГОТОВО"); get_tree().quit()
