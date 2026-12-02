extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ СНИМОК ПАНЕЛИ КРЕПОСТИ 2 + 8 (ТЗ 23.11.2026, макет
## docs/castle_slots_mockup_2026-11-23). Вердиктов нет — их даёт qa_castle_slots/Test.
## Снимки: <out>_a.png — как на макете (гарнизон 1/2, лечение 4/8, 1 идёт),
##         <out>_b.png — всё полно, очередь 2 у стены с белыми «!», рабочие в убежище.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##         res://qa_castle_slots/Shot.tscn -- bg=1 --out=<путь без .png>

const F := Constants.FACTION_PLAYER
const _GS := preload("res://scripts/game_settings.gd")
var main = null
var _out := ""

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("СТОРОЖ: снимок не уложился в 300 с")
		get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _shot(suffix: String) -> void:
	await frames(8)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if not _out.is_empty():
		img.save_png("%s_%s.png" % [_out, suffix])
	print("  снимок %s" % suffix)

func _spawn(kind: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = F
	main.world_add(u)
	var p: Vector3 = GameManager.land_target(at)
	u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, hp: float) -> int:
	var sid: int = GameManager.new_squad(F, kind)
	for k in range(n):
		var u := _spawn(kind, at + Vector3(float(k % 4) * 0.8, 0, float(k / 4) * 0.8))
		GameManager.add_to_squad(sid, u)
		u.current_health = u.max_health * hp
	return sid

func _run() -> void:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
		if s == "bg=1":
			GameManager._apply_background_window()
	_GS._state_markers = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander", "enemy_guard"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	GameManager.pop_limit_enabled = false
	var cam = main.get("_camera")
	var sm = main.selection_manager
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	main._clear_trees(base, 45.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Node3D).global_position.distance_to(base) < 80.0:
			(u as Unit).take_damage(1.0e9, null)
	var keep := Castle.new()
	keep.faction = F
	main.world_add(keep)
	keep.global_position = Vector3(base.x, GameManager.get_terrain_height(base.x, base.z), base.z)
	await pframes(10)
	var face: Vector3 = keep.facade_dir()
	var side := Vector3(-face.z, 0.0, face.x)
	var near: Vector3 = keep.global_position + face * (keep.ring_radius() + 3.0)
	# A — как на макете: гарнизон 1/2, лечение 4/8, один идёт
	keep.garrison_now(_squad("archer", near, 20, 1.0), 1)
	keep.garrison_now(_squad("spearman", near + side * 3.0, 24, 0.35), 0)
	keep.garrison_now(_squad("archer", near - side * 3.0, 14, 0.6), 0)
	keep.garrison_now(_squad("warrior", near + side * 6.0, 12, 0.5), 0)
	var walker: int = _squad("warrior", keep.global_position + face * (keep.ring_radius() + 40.0), 10, 0.5)
	await pframes(4)
	GameManager.squad_to_castle(walker)
	await pframes(10)
	cam.jump_to(keep.global_position + face * 10.0, 40.0)
	cam.set_process(false)
	main.set_process(false)
	sm.select_units([keep])
	await frames(20)
	await _shot("a")
	# Б — всё полно, очередь у стены
	keep.garrison_now(_squad("archer", near, 20, 1.0), 1)
	for i in range(4):
		keep.garrison_now(_squad("spearman" if i % 2 == 0 else "warrior", near + side * float(i), 10, 0.4), 0)
	var w := _spawn("worker", near - side * 6.0)
	GameManager.add_to_squad(GameManager.new_squad(F, "worker"), w)
	keep._shelter_absorb(w)
	var waiters: Array = []
	for j in range(2):
		var s2: int = _squad("spearman", keep.global_position + face * (keep.ring_radius() + 22.0) + side * (float(j) * 12.0 - 6.0), 16, 0.3)
		waiters.append(s2)
	await pframes(4)
	for s3 in waiters:
		GameManager.squad_to_castle(int(s3))
	main.set_process(true)
	cam.set_process(true)
	sm.select_units([keep])
	# Дать дойти до мест ожидания (≈ 20 с)
	for _k in range(60 * 20):
		await get_tree().physics_frame
	cam.jump_to(keep.global_position + face * 12.0, 30.0)
	await frames(30)
	cam.set_process(false)
	main.set_process(false)
	var mk = GameManager.state_markers()
	if mk != null:
		mk.refresh_now()
	sm.select_units([keep])
	await frames(30)
	print("  гарнизон %d/2, лечение %d/8, очередь %s" % [keep.roof_count(), keep.heal_count(), str(keep.heal_wait_list())])
	await _shot("b")
	get_tree().quit()
