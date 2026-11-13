extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ СНИМОК ПЕСОЧНИЦЫ (ТЗ 11.11.2026): списки сторон и панель кавалерии
## ═══════════════════════════════════════════════════════════════════════════
## Поднимает Main в режиме песочницы, ставит всадников против мечников, выбирает
## род в эквалайзере и сохраняет кадр. Вердиктов нет — глазами.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##   res://qa_sandbox/Shot.tscn -- --out=<путь без .png> [kind=horseman|goblin_rider]

var _out: String = "user://sandbox_shot"
var _kind: String = "horseman"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
		elif s.begins_with("kind="):
			_kind = s.substr(5)
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: снимок не снят за 120 с")
		get_tree().quit())
	call_deferred("_run")

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(20):
		await get_tree().process_frame
	var sb = main.get("dev_sandbox")
	if sb == null:
		print("  песочница не поднялась")
		get_tree().quit()
		return
	sb.spawn("warrior", 1, sb.center + Vector3(8.0, 0.0, 0.0), 0, Vector3(-1.0, 0.0, 0.0))
	sb.spawn(_kind, 0, sb.center - Vector3(12.0, 0.0, 0.0), 0, Vector3(1.0, 0.0, 0.0))
	sb._show_kind(_kind)
	sb._show_tab("atk")
	for _i in range(40):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(_out + ".png")
	print("  снимок: %s.png (%dx%d)" % [_out, img.get_width(), img.get_height()])
	Engine.remove_meta("sandbox_force")
	get_tree().quit()
