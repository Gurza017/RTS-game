extends Node
## Оконный снимок окна «Сохранить игру»: выбран слот 1, имя подставлено,
## курсор в поле. Запуск: godot --audio-driver Dummy --windowed --position
## -5000,-5000 --path . res://qa_save_full/Shot.tscn -- --out=<путь без .png> bg=1
var main = null
var _out := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			_out = String(a).substr(6)
	call_deferred("_run")

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(30)
	var hud = main.hud
	hud._show_save_menu(true)
	await frames(4)
	var b := hud._overlay.find_child("SaveSlot1", true, false) as Button
	if b != null:
		b.pressed.emit()
	await frames(8)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out + ".png")
	print("  снимок ", _out)
	get_tree().quit()
