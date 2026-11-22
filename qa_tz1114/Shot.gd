extends Node2D
## Оконный снимок квадратного радара (ТЗ 14.11.2026, п. 3/12): три иконки с
## долями 0.15 / 0.5 / 0.85 и ручкой radar_square, рядом — прежний круглый.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path . res://qa_tz1114/Shot.tscn -- --out=<путь без .png>
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _Radar := preload("res://scripts/RadarProgress.gd")

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.2, 0.35, 0.2))
	var ui := CanvasLayer.new()
	add_child(ui)
	var x := 20.0
	for sq in [true, false]:
		_Opt.radar_square = sq
		for p in [0.15, 0.5, 0.85]:
			var b := Button.new()
			b.position = Vector2(x, 40)
			b.size = Vector2(72, 72)
			var tr := TextureRect.new()
			tr.texture = load(_UCfg.smith_icon_path("icon_shield.png"))
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			b.add_child(tr)
			var r = _Radar.new()
			r.progress = p
			b.add_child(r)
			ui.add_child(b)
			x += 90.0
	_Opt.radar_square = true
	for _i in range(20):
		await get_tree().process_frame
	var out := "user://tz1114_radar"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	get_viewport().get_texture().get_image().save_png(out + ".png")
	print("снимок: " + out + ".png")
	get_tree().quit()
