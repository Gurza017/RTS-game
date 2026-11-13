extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ СНИМОК НОВЫХ РОДОВ (ТЗ 09.11.2026) — без вердиктов, для глаз
## ═══════════════════════════════════════════════════════════════════════════
## Ряд для сравнения масштаба: копейщик, мечник, двуручник, всадник,
## катапульта — синие спереди, красные сзади; затем катапульта бросает ядро
## (второй снимок — ядро в полёте).
## Запуск (окно, без звука, вне экрана):
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_new_units/Shot.tscn -- --out=<абс. путь без .png>

var main = null
var cam = null
var _out: String = ""

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: снимок не завершился")
		get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _grab(tag: String) -> void:
	for _i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png("%s_%s.png" % [_out, tag])
	print("снимок: %s_%s.png" % [_out, tag])

func _spawn(path: String, at: Vector3, fac: int) -> Unit:
	var u: Unit = load(path).instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://new_units")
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
	cam = main.get("_camera")
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		(node as Node).queue_free()
	await pframes(8)
	var spot := Vector3(10.0, 0.0, 20.0)
	for r in range(0, 80, 4):
		var p := Vector3(float(r), 0.0, 20.0)
		if not main.is_water(p.x, p.z) and not main.near_river(p.x, p.z, main.RIVER_BANK + 6.0):
			spot = p
			break
	var row := [
		"res://scenes/units/Spearman.tscn",
		"res://scenes/units/Warrior.tscn",
		"res://scenes/units/Swordsman.tscn",
		"res://scenes/units/Horseman.tscn",
		"res://scenes/units/Catapult.tscn"]
	var all: Array = []
	for i in range(row.size()):
		var x: float = (float(i) - 2.0) * 3.2
		all.append(_spawn(row[i], spot + Vector3(x, 0.0, 2.5), Constants.FACTION_PLAYER))
		all.append(_spawn(row[i], spot + Vector3(x, 0.0, -2.5), Constants.FACTION_ENEMY))
	await pframes(6)
	for u in all:
		(u as Unit).set_tick(false)
	cam.jump_to(spot, 14.0)
	await frames(10)
	await _grab("lineup")
	# Бросок: катапульта (синяя) по красному копейщику в 24 м
	var cat: Unit = _spawn("res://scenes/units/Catapult.tscn", spot + Vector3(0.0, 0.0, 26.0), Constants.FACTION_PLAYER)
	await pframes(4)
	cat.command_attack(all[1], true, false, true)
	cam.jump_to(spot + Vector3(0.0, 0.0, 12.0), 26.0)
	for _k in range(60 * 10):
		await get_tree().physics_frame
		if get_tree().root.find_child("CatapultStone", true, false) != null:
			break
	await pframes(30)
	await _grab("stone")
	# ── Доворот корпуса (ТЗ 11.11.2026, фаза 2): три катапульты, цели справа
	# (+X), севернее (−Z) и слева (−X) в 18 м; через 8 с — снимок сверху и
	# углы корпуса в логе (0 = на цель)
	for u in all:
		if is_instance_valid(u):
			(u as Unit).queue_free()
	if is_instance_valid(cat):
		cat.queue_free()
	await pframes(6)
	var fspot: Vector3 = spot + Vector3(0.0, 0.0, 40.0)
	var cats: Array = []
	var tg: Array = []
	var offs: Array = [Vector3(18.0, 0.0, 0.0), Vector3(0.0, 0.0, -18.0), Vector3(-18.0, 0.0, 0.0)]
	for i in range(3):
		var at: Vector3 = fspot + Vector3((float(i) - 1.0) * 16.0, 0.0, 0.0)
		var c2: Unit = _spawn("res://scenes/units/Catapult.tscn", at, Constants.FACTION_PLAYER)
		var t2: Unit = _spawn("res://scenes/units/Spearman.tscn", at + offs[i], Constants.FACTION_ENEMY)
		t2.set_tick(false)
		t2.max_health *= 100.0
		t2.current_health = t2.max_health
		cats.append(c2)
		tg.append(t2)
	await pframes(4)
	for i in range(3):
		(cats[i] as Unit).command_attack(tg[i], true, false, true)
	cam.jump_to(fspot + Vector3(0.0, 0.0, -4.0), 34.0)
	GameManager.update_view_point(fspot, 80.0)
	await pframes(60 * 8)
	for i in range(3):
		var c3: Unit = cats[i]
		var want: Vector3 = (offs[i]).normalized()
		print("катапульта %d: цель %s, корпус cur=%.2f goal=%.2f (рад), facing=%s" % [i, str(offs[i]),
			float(c3.get("_turn_cur")), float(c3.get("_turn_goal")), str(c3.get("_facing"))])
	await _grab("facing")
	get_tree().quit()
