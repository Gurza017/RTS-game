extends Node

## ОКОННЫЕ СНИМКИ ТЗ 25.11.2026 (п. 1, 4-9): слоты родов в одном масштабе,
## карточка разведки орды, жёлтая подсказка строя на месте, обводка кучи камня,
## окно «игрок разбит», Зал славы, тыквенное поле. Вердиктов нет — глазами.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_tz1125/Shot.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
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
		u.set_tick(false)
		men.append(u)
	return men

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
		_out = ProjectSettings.globalize_path("user://tz1125")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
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
	# ── 1. тыквенное поле (до чистки карты) ──
	var fp: Array = main.camp_field_plants
	if not fp.is_empty():
		var fc: Vector2 = fp[0][0]
		var ms: Vector3 = main.goblin_mine_spot()
		print("поле: центр (%.0f, %.0f), посажено %d; рудник (%.0f, %.0f)" % [fc.x, fc.y, int(fp[0][1]), ms.x, ms.z])
		cam.jump_to(Vector3((fc.x + ms.x) * 0.5, 0.0, fc.y), 70.0)
		await frames(20)
		await _snap("field")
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
	# ── 9. слоты родов ──
	var army: Array = []
	var x := -20.0
	for kind in ["spearman", "archer", "warrior", "swordsman", "horseman"]:
		for _k in range(2):
			army.append_array(_squad(kind, F, spot + Vector3(x, 0, 4.0), 12, 6, 0.9))
			x += 7.0
	await pframes(6)
	sm.select_units(army)
	await frames(8)
	await _snap("slots")
	# ── 5. подсказка строя на месте (клавиша 3 вне растяга) ──
	sm._formation_key(KEY_3)
	await frames(6)
	await _snap("hint")
	sm._fp.hide_all()
	# ── 4. карточка разведки ──
	var n := 0
	for kind in ["gnoll", "troll", "goblin_rider", "big_goblin", "goblin_spearman"]:
		var foes: Array = _squad(kind, G, spot + Vector3(-18.0 + float(n) * 9.0, 0, -10.0), 1 if kind == "troll" else 7, 4, 1.2)
		sm._clear_selection()
		hud.show_recon(foes)
		await frames(8)
		hud._set_stat_hover_portrait(true)
		await _snap("recon_" + kind)
		hud._set_stat_hover_portrait(false)
		n += 1
	hud.show_recon([])
	# ── 7. обводка кучи камня ──
	var best: ResourceNode = null
	for rn in get_tree().get_nodes_in_group("resource_nodes"):
		if rn is ResourceNode and (rn as ResourceNode).resource_type == Constants.RESOURCE_STONE:
			best = rn
			break
	if best != null:
		cam.jump_to(best.global_position, 30.0)
		await frames(6)
		main._update_hover_highlight(best)
		await _snap("ore_ring")
		main._update_hover_highlight(null)
	else:
		print("камня не нашлось (группа resources)")
	# ── 8. Зал славы ──
	var house: Building = load("res://scripts/House.gd").new()
	house.faction = F
	main.world_add(house)
	house.global_position = spot + Vector3(6.0, 0.0, -22.0)
	await frames(6)
	# Ветераны с длинными названиями: счёт убийств поднимает ранг
	for sid in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq["faction"]) != F or String(sq["type"]) == "worker":
			continue
		var mm: Array = sq["members"]
		if mm.is_empty() or not is_instance_valid(mm[0]):
			continue
		for _i in range(40 + int(sid) % 7 * 60):
			GameManager.credit_kill(mm[0], null)
	sm.select_units([house])
	await frames(12)
	var fpn: Control = hud.fame_panel()
	if fpn != null:
		fpn.call("refresh")
		await frames(4)
		var r: Rect2 = fpn.get_global_rect()
		print("зал славы: окно %s" % str(r))
	await _snap("fame")
	sm._clear_selection()
	# ── 6. окно «игрок разбит» ──
	hud.show_red_defeated()
	await frames(30)
	await _snap("defeat")
	print("=== qa_tz1125/Shot: снимки готовы ===")
	get_tree().quit(0)
