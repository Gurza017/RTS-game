extends Node

## ОКОННЫЙ СНИМОК ЕДИНОГО ТАКТА (ТЗ 24.11.2026, п. 7): паникующий отряд в
## тёмной (blink_level ≈ 0) и светлой (≈ 1) фазе — бойцы, флаг и «!» обязаны
## светлеть вместе. Вердиктов нет, PNG судит глаз.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_tz1124p7/Shot.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")

var _out := ""
var main = null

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
	GameManager.squads[sid]["level"] = 2
	return sid

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://blink_sync")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_GS._state_markers = true
	DisplayServer.window_set_size(Vector2i(1280, 720))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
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
	cam.jump_to(spot, 22.0)
	await frames(10)
	var sid: int = _mk_squad(Constants.FACTION_PLAYER, spot + Vector3(-1.5, 0.0, 2.0), 8)
	await pframes(20)
	GameManager._start_panic(sid)
	GameManager._drain_panic_queue(true)
	# Ступор, чтобы отряд стоял в кадре, а не бежал
	for m in GameManager.squads[sid]["members"]:
		(m as Unit).command_move((m as Unit).global_position, false)
	var sm = GameManager.state_markers()
	sm.view_cull = false
	sm.refresh_now()
	await frames(40)
	for want in [[0.0, "dark"], [1.0, "light"], [0.5, "mid"]]:
		var t0: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 3000:
			await get_tree().process_frame
			if absf(_SM.blink_level() - float(want[0])) < 0.03:
				break
		await get_tree().process_frame
		var path := "%s_%s.png" % [_out, String(want[1])]
		get_viewport().get_texture().get_image().save_png(path)
		print("снимок: %s  такт %.2f, паника %s, бойцов в такте %d" % [path, _SM.blink_level(),
			str(GameManager.squad_panicked(sid)), int(sm.blink_units)])
	# Карточка разведки чужого отряда с аурой монаха на половине строя и
	# подавлением боссом на другой половине (ауры — бирюзовым, подавленное — красным)
	var eid: int = _mk_squad(Constants.FACTION_ENEMY, spot + Vector3(8.0, 0.0, 2.0), 8)
	GameManager.squads[eid]["level"] = 3
	await pframes(5)
	var k := 0
	for m in GameManager.squads[eid]["members"]:
		(m as Unit).aura_apply(2.0, 3.0, 0.0, Unit.now_ms + 60000)
		if k % 2 == 1:
			(m as Unit)._suppressed_until_ms = Unit.now_ms + 60000
		k += 1
	main.hud.show_recon(GameManager.squads[eid]["members"])
	await frames(20)
	var rp := "%s_recon.png" % _out
	get_viewport().get_texture().get_image().save_png(rp)
	print("снимок: %s" % rp)
	print("=== qa_tz1124p7/Shot: снимки готовы ===")
	get_tree().quit(0)
