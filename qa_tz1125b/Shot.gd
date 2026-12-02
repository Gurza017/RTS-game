extends Node

## ОКОННЫЕ СНИМКИ ТЗ 25.11.2026 (вечер): охрана рудника дугой, меню постройки,
## число в углу слота, карточка ресурса, секция «Гарнизон» башни и бараков,
## окно «Нарушение перемирия», картинка поражения. Вердиктов нет — глазами.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_tz1125b/Shot.tscn -- bg=1 nowait=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var _out := ""
var main = null
var cam = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _unit(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _unit(kind, fac, at + Vector3(float(i % cols) * step, 0.0, float(i / cols) * step))
		GameManager.add_to_squad(sid, u)
		u.set_tick(false)
		men.append(u)
	return men

func _bld(path: String, at: Vector3) -> Building:
	var b: Building = load(path).new()
	b.faction = F
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

func _snap(tag: String) -> void:
	await frames(6)
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://tz1125b")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	_GS.load_view_settings()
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
	cam = main.get("_camera")
	cam.min_height = 5.0
	cam.max_height = 260.0
	# ── 5. охрана рудника игрока: дуга на «1-2 часа» ──
	var mines: Array = main._territory_mines
	for m in mines:
		if not is_instance_valid(m):
			continue
		var mp: Vector3 = (m as Node3D).global_position
		if mp.distance_to(main.PLAYER_BASE_ANCHOR) > mp.distance_to(main.ENEMY_BASE_ANCHOR):
			continue
		var gx := 0.0
		var gz := 0.0
		var gn := 0
		for u in get_tree().get_nodes_in_group(Constants.unit_group(G)):
			var up: Vector3 = (u as Node3D).global_position
			if up.distance_to(mp) < 60.0:
				gx += up.x - mp.x
				gz += up.z - mp.z
				gn += 1
		if gn > 0:
			print("охрана рудника игрока: %d гоблинов, центр от рудника dx %.1f (вправо +), dz %.1f (вверх −), %.1f м" % [gn, gx / gn, gz / gn,
				Vector2(gx / gn, gz / gn).length()])
		cam.jump_to(mp + Vector3(8.0, 0.0, -6.0), 75.0)
		await frames(20)
		await _snap("mine_guard")
		break
	main.set_process(false)
	cam.set_process(false)
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var spot := Vector3(-40.0, 0.0, -20.0)
	main._clear_trees(spot, 45.0)
	cam.jump_to(spot, 40.0)
	await frames(10)
	var sm = main.selection_manager
	var hud = main.hud
	# ── 6. меню постройки ──
	var w: Unit = _unit("worker", F, spot)
	w.set_tick(false)
	await pframes(4)
	sm.select_units([w])
	await frames(10)
	await _snap("build_menu")
	sm._clear_selection()
	# ── 4. число в углу слота ──
	var army: Array = []
	var x := -20.0
	for kind in ["spearman", "archer", "warrior", "horseman"]:
		for _k in range(3 if kind == "spearman" else 2):
			army.append_array(_squad(kind, F, spot + Vector3(x, 0, 6.0), 12, 6, 0.9))
			x += 6.5
	await pframes(6)
	sm.select_units(army)
	await frames(10)
	await _snap("slots")
	sm._clear_selection()
	# ── 9. секция «Гарнизон» башни и бараков ──
	var tw: Building = _bld("res://scripts/Tower.gd", spot + Vector3(-12.0, 0.0, -12.0))
	var br: Building = _bld("res://scripts/Barracks.gd", spot + Vector3(4.0, 0.0, -14.0))
	await pframes(10)
	sm.select_units([tw])
	await frames(10)
	await _snap("gar_tower")
	sm.select_units([br])
	await frames(10)
	await _snap("gar_barracks")
	sm._clear_selection()
	# ── 8. карточка ресурса (жила выработана на 15 %) ──
	var n := 0
	for rn in get_tree().get_nodes_in_group("resource_nodes"):
		if not (rn is ResourceNode) or not (rn as ResourceNode).is_gatherable():
			continue
		if (rn as ResourceNode).resource_type != [Constants.RESOURCE_GOLD, Constants.RESOURCE_WOOD][n]:
			continue
		var r0 := rn as ResourceNode
		if r0._mine != null:
			r0._mine.stock = float(r0._mine.max_stock) * 0.85
		else:
			r0.remaining = r0._max_remaining * 0.85
		cam.jump_to((rn as Node3D).global_position, 34.0)
		await frames(6)
		hud.show_resource_info(rn)
		await frames(8)
		await _snap("resource_%d" % n)
		hud.hide_resource_info()
		n += 1
		if n >= 2:
			break
	# ── 5. окно «Нарушение перемирия» ──
	cam.jump_to(spot, 40.0)
	await frames(6)
	hud.ask_truce_war(func(): pass)
	await frames(10)
	await _snap("truce")
	hud.close_truce_war(false)
	await frames(4)
	# ── 10. картинка «игрок разбит» ──
	hud.show_side_defeated(F)
	await frames(30)
	await _snap("defeat")
	print("=== qa_tz1125b/Shot: снимки готовы ===")
	get_tree().quit(0)
