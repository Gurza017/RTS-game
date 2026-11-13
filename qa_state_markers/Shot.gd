extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 05.11.2026, второе письмо, п. 4): над одним
## отрядом жёлтый «!» (после бегства идёт в замок), над другим — красный «?»
## (застрял), третий — без значка. Вердиктов нет, PNG судит глаз.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_state_markers/Shot.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")

var _out := ""
var main = null
var _was: bool = true

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _mk_squad(fac: int, at: Vector3, n: int) -> int:
	var sid: int = GameManager.new_squad(fac, "spearman")
	for i in range(n):
		var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 4) * 0.9, 0.0, float(i / 4) * 0.9)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://state_markers")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_was = _GS._state_markers
	_GS._state_markers = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var spot := Vector3(-40.0, 0.0, -20.0)
	main._clear_trees(spot, 25.0)
	cam.jump_to(spot, 34.0)
	await frames(10)
	var sa: int = _mk_squad(Constants.FACTION_PLAYER, spot + Vector3(-11.0, 0.0, 3.0), 12)
	var sb: int = _mk_squad(Constants.FACTION_PLAYER, spot + Vector3(-1.5, 0.0, 3.0), 12)
	_mk_squad(Constants.FACTION_PLAYER, spot + Vector3(8.0, 0.0, 3.0), 12)
	await pframes(20)
	var sm = GameManager.state_markers()
	GameManager.squads[sa]["no_control"] = true
	GameManager.squad_note_alert(sa)
	GameManager.squad_note_stuck(sb)
	sm.refresh_now()
	for t in [0.4, 1.2]:
		var t0: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < int(t * 1000.0) - (400 if t > 1.0 else 0):
			await get_tree().process_frame
		var path := "%s_%02d.png" % [_out, int(t * 10.0)]
		get_viewport().get_texture().get_image().save_png(path)
		print("снимок: ", path, "  значки: «!» %d, «?» %d, всего %d" % [sm.kind_of(sa), sm.kind_of(sb), sm.active_count()])
	_GS._state_markers = _was
	print("=== qa_state_markers/Shot: снимки готовы ===")
	get_tree().quit(0)
