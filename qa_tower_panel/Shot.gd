extends Node

## ОКОННЫЙ СНИМОК ПАНЕЛИ БАШНИ (01.12.2026, скриншоты владельца 160719/160724):
## башня без баллисты (секция «Гарнизон») и с баллистой (секции нет) — ширина
## и высота панели обязаны совпасть. Печатает габарит панели; вердикт один.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_tower_panel/Shot.tscn -- bg=1 --out=<путь без .png>

const _GS := preload("res://scripts/game_settings.gd")
const _Tower := preload("res://scripts/Tower.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var _out := ""
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _snap(tag: String) -> void:
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _dump(n: Node, d: int) -> void:
	if d > 5:
		return
	var c := n as Control
	if c != null:
		print("%s%s [%s] %.0fx%.0f @%.0f vis=%s min=%s" % ["  ".repeat(d), n.name, n.get_class(), c.size.x, c.size.y, c.global_position.x, str(c.visible), str(c.custom_minimum_size)])
	for ch in n.get_children():
		_dump(ch, d + 1)

func _panel_info(hud) -> Rect2:
	var bp: Control = hud.get("_bottom_panel")
	return Rect2(bp.global_position, bp.size)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://tower_panel")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_GS._ballistae = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			(nd as Node).set_process(false)
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	var spot := Vector3(-40.0, 0.0, -20.0)
	main._clear_trees(spot, 30.0)
	var tw: Castle = _Tower.new()
	tw.faction = Constants.FACTION_PLAYER
	main.world_add(tw)
	tw.global_position = Vector3(spot.x, GameManager.get_terrain_height(spot.x, spot.z), spot.z)
	await frames(4)
	cam.jump_to(spot, 30.0)
	var sm = main.selection_manager
	var hud = main.get("hud")
	if hud == null:
		hud = main.get("_hud")
	var rects: Array = []
	var gboxes: Array = []
	var port_r := Rect2()
	for st in ["garrison", "garrison_full", "ballista"]:
		if st == "garrison_full":
			# Отряд лучников, идущий в гарнизон: «0/1» → «1/1» (V2)
			var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "archer")
			for k in range(3):
				var a: Unit = (Building.PRELOAD_SCENES["archer"] as PackedScene).instantiate()
				a.faction = Constants.FACTION_PLAYER
				main.world_add(a)
				a.global_position = tw.global_position + Vector3(6.0 + float(k), 0.0, 6.0)
				GameManager.add_to_squad(sid, a)
			tw.request_garrison(sid, false, true)
		if st == "ballista":
			tw._incoming.clear()
			tw.call("ballista_apply", true, 1)
		sm._clear_selection()
		await frames(2)
		sm._select(tw)
		GameManager.on_selection_changed(sm.selected_units)
		await frames(8)
		var r: Rect2 = _panel_info(hud)
		rects.append(r)
		var cap: Control = hud.get("_castle_caption")
		print("%s: панель %.0fx%.0f у (%.0f, %.0f); подпись «%s»" % [st, r.size.x, r.size.y,
			r.position.x, r.position.y, (cap as Label).text.replace("\n", " ⏎ ") if cap != null else ""])
		var bc: Control = hud.get("button_container")
		for ch in bc.get_children():
			print("    кнопка %s %.0fx%.0f" % [ch.name, (ch as Control).size.x, (ch as Control).size.y])
		var gb: Control = (hud.get("_bottom_panel") as Node).find_child("GarrisonBox", true, false) as Control
		var pb: Control = (hud.get("_bottom_panel") as Node).find_child("PortraitBadges", true, false) as Control
		if pb != null:
			port_r = Rect2(pb.global_position, pb.size)
		if st != "ballista":
			var cnt: Label = (hud.get("_bottom_panel") as Node).find_child("GarrisonRoofCount", true, false) as Label
			gboxes.append([Rect2(gb.global_position, gb.size) if gb != null else Rect2(), cnt.text if cnt != null else "?"])
		if OS.get_cmdline_user_args().has("tree=1"):
			_dump(hud.get("_bottom_panel"), 0)
		_snap(st)
	var same := true
	for rr in rects:
		same = same and (rr as Rect2).size.is_equal_approx((rects[0] as Rect2).size)
	print("%s V1 габарит панели башни один: гарнизон 0/1, 1/1 и баллиста (%s)" % [
		"ПРОШЛО" if same else "НЕ ПРОШЛО", str(rects.map(func(r): return "%.0fx%.0f" % [r.size.x, r.size.y]))])
	var fails: int = 0 if same else 1
	var g0: Rect2 = gboxes[0][0]
	var g1: Rect2 = gboxes[1][0]
	var stable: bool = g0.size.x > 0.0 and g0.is_equal_approx(g1) and String(gboxes[0][1]) != String(gboxes[1][1])
	print("%s V2 секция «Гарнизон» не шевелится при %s → %s (%s / %s)" % ["ПРОШЛО" if stable else "НЕ ПРОШЛО",
		gboxes[0][1], gboxes[1][1], str(g0), str(g1)])
	if not stable:
		fails += 1
	if _Opt.tower_gar_compact:
		var tight: bool = g0.size.y <= port_r.size.y + 2.0 and g0.position.x - port_r.end.x <= 12.0 			and absf(g0.end.y - port_r.end.y) <= 2.0
		print("%s V3 компактно: высота %.0f при иконке %.0f, зазор до иконки %.0f px, низ вровень (%.0f / %.0f)" % [
			"ПРОШЛО" if tight else "НЕ ПРОШЛО", g0.size.y, port_r.size.y, g0.position.x - port_r.end.x, g0.end.y, port_r.end.y])
		if not tight:
			fails += 1
	print("провалов: %d" % fails)
	get_tree().quit()
