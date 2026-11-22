extends Node

## ОКОННЫЙ СНИМОК ДЛЯ ГЛАЗА (ТЗ 03.11.2026, третье письмо): маркеры над
## отрядами — «+XP Level» со знаменем, меч приказа, щит стойки — и золото пня
## из того же пула. Вердиктов нет, PNG судит глаз.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_float_markers/Shot.tscn -- --out=<путь без .png> bg=1

const _GS := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")

var _out := ""
var main = null
var _was: bool = false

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
		_out = ProjectSettings.globalize_path("user://float_markers")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_was = _GS._float_markers
	_GS._float_markers = true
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
	cam.jump_to(spot, 40.0)
	await frames(10)
	var sids: Array = []
	for k in range(4):
		sids.append(_mk_squad(Constants.FACTION_PLAYER, spot + Vector3(float(k) * 9.0 - 14.0, 0.0, 4.0), 8))
	await pframes(20)
	var need := 1
	while _UCfg.veteran_level_for_kills("spearman", need) < 1 and need < 5000:
		need += 1
	var fm = GameManager.float_markers()
	GameManager.credit_kills(int(sids[0]), need)
	fm.squads_order([sids[1], sids[2]], fm.KIND_SWORD)
	fm.squads_order([sids[3]], fm.KIND_SHIELD)
	for i in range(fm.ICON_NAMES.size()):
		fm.spawn(spot + Vector3(float(i) * 4.6 - 18.0, 3.2, -6.0), load(fm.ICON_DIR + fm.ICON_NAMES[i] + ".png"), "", Color.WHITE, 3.0, 0.45, fm.STATE_ICON_H if i >= 7 else fm.ORDER_ICON_H, 100 + i)
	var ingot: Texture2D = load("res://assets/factions/humans/icons/hud/Gold_Resource.png")
	fm.spawn(spot + Vector3(0.0, 4.0, -8.0), ingot, "+%d" % _Spawn.LAIR_REWARD_GOLD,
		Color(1.0, 0.85, 0.25), _Spawn.LAIR_REWARD_SEC, _Spawn.LAIR_REWARD_RISE, 1.2, fm.KIND_GOLD)
	for t in [0.35, 1.1]:
		var t0: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < int(t * 1000.0) - (350 if t > 1.0 else 0):
			await get_tree().process_frame
		var path := "%s_%02d.png" % [_out, int(t * 10.0)]
		get_viewport().get_texture().get_image().save_png(path)
		print("снимок: ", path)
	_GS._float_markers = _was
	print("=== qa_float_markers/Shot: снимки готовы ===")
	get_tree().quit(0)
