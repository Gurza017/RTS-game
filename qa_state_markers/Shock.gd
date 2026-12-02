extends Node

## ОКОННЫЙ СНИМОК (ТЗ 23.11.2026, п. 1): все белые «!» одного размера.
## Слева направо: паника (гирлянда), ошеломлённые копейщики, гоблины, тролль,
## мечники красного после настоящего натиска конницы игрока. Печатает высоту
## каждого значка в метрах мира и в пикселях экрана (по проекции верха/низа).
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_state_markers/Shock.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var _out := ""
var main = null
var cam: Camera3D = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % cols) * step, 0.0, float(i / cols) * step)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

## Высота значка на экране, px: проекция верха и низа спрайта
func _px_h(sid: int, sm) -> float:
	var sv: Variant = sm._by_key.get(sid)
	if sv == null:
		return 0.0
	var spr: Sprite3D = sv.spr
	var h: float = sm.icon_world_h(sid)
	var c: Vector3 = spr.global_position
	return cam.unproject_position(c + Vector3(0, h * 0.5, 0)).distance_to(cam.unproject_position(c - Vector3(0, h * 0.5, 0)))

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://shock_markers")
	get_tree().create_timer(150.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_GS._state_markers = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for n in ["enemy_ai", "goblin_ai", "gnoll_ai", "assault_event", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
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
	await pframes(6)
	var spot := Vector3(-40.0, 0.0, -20.0)
	main._clear_trees(spot, 40.0)
	cam.jump_to(spot, 44.0)
	await frames(10)
	var sm = GameManager.state_markers()
	# Паника — гирлянда
	var pa: Array = _squad("spearman", F, spot + Vector3(-22.0, 0, 2.0), 8, 4, 0.9)
	var sh: Array = _squad("spearman", F, spot + Vector3(-11.0, 0, 2.0), 8, 4, 0.9)
	var gb: Array = _squad("goblin_spearman", G, spot + Vector3(-1.0, 0, 2.0), 8, 4, 1.0)
	var tr: Array = _squad("troll", G, spot + Vector3(10.0, 0, 2.0), 1, 1, 1.0)
	for grp in [pa, sh, gb, tr]:
		for m in grp[1]:
			(m as Unit).set_tick(false)
	# Натиск: конница игрока в мечников красного справа
	var foes: Array = _squad("warrior", Constants.FACTION_ENEMY, spot + Vector3(24.0, 0, -2.0), 24, 6, 0.75)
	var cav: Array = _squad("horseman", F, spot + Vector3(-6.0, 0, -14.0), 12, 6, 1.0)
	await pframes(10)
	for m0 in cav[1]:
		(m0 as Unit).command_attack((foes[1] as Array)[8], true, true, true)
	GameManager._start_panic(int(pa[0]))
	var fsid: int = int(foes[0])
	var t := 0
	while t < 60 * 20:
		await pframes(10)
		t += 10
		var now: int = Unit.game_ms()
		for grp in [sh, gb, tr]:
			GameManager.squads[int(grp[0])]["shock_ms"] = now
		if sm.kind_of(fsid) == _SM.KIND_SHOCK:
			break
	print("натиск: «!» над мечниками красного = %s через %.1f с" % [sm.kind_of(fsid) == _SM.KIND_SHOCK, float(t) / 60.0])
	sm.refresh_now()
	await frames(30)
	var names := ["паника", "копейщики (шок)", "гоблины (шок)", "тролль (шок)", "мечники после чарджа"]
	var sids := [int(pa[0]), int(sh[0]), int(gb[0]), int(tr[0]), fsid]
	for i in range(sids.size()):
		print("  %-22s вид %d  высота %.2f м  на экране %.1f px" % [names[i], sm.kind_of(sids[i]),
			sm.icon_world_h(sids[i]), _px_h(sids[i], sm)])
	var path := "%s.png" % _out
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)
	print("=== qa_state_markers/Shock: снимок готов ===")
	get_tree().quit(0)
