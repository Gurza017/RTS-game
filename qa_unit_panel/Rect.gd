extends Node
## Зонд: габарит нижней панели одного отряда по родам войск (ТЗ 20.11.2026)
## -- out=<путь без .png> — снимки панелей в окне
var main
func _ready() -> void:
	call_deferred("_run")

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(30):
		await get_tree().physics_frame
	var out: String = ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			out = String(a).substr(4)
	var sm: SelectionManager = main.selection_manager
	var base: Vector3 = Vector3.ZERO
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle:
			base = (b as Node3D).global_position
			break
	var k := 0
	var nsq: int = 1
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("sq="):
			nsq = int(String(a).substr(3))
	for kind in ["spearman", "warrior", "archer", "swordsman", "horseman", "catapult"]:
		if not Building.PRELOAD_SCENES.has(kind):
			continue
		var men: Array = []
		for q in range(nsq):
			var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, kind)
			for i in range(6):
				var u := _spawn(kind, Constants.FACTION_PLAYER, base + Vector3(20.0 + float(k) * 12.0 + float(q) * 4.0, 0.0, 20.0 + float(i) * 1.2))
				GameManager.add_to_squad(sid, u)
				men.append(u)
		k += 1
		if kind == "horseman" and nsq == 1:
			GameManager.squad_charge_cd_start(int(men[0].squad_id), Unit.game_ms() - 12000)
		await get_tree().physics_frame
		sm._clear_selection()
		for u in men:
			sm._select_one(u)
		GameManager.on_selection_changed(sm.selected_units)
		for i in range(6):
			await get_tree().process_frame
		var hud = main.hud
		var bp: Rect2 = hud._bottom_panel.get_global_rect()
		var tex = hud._portrait_icon.texture if hud._portrait_icon != null else null
		var title: String = hud.info_label.text.split("\n")[0] if hud.info_label != null else ""
		var parts: Array = []
		var row: Node = hud.button_container.get_parent()
		for ch in row.get_children():
			if ch is Control and (ch as Control).visible:
				var r: Rect2 = (ch as Control).get_global_rect()
				parts.append("%s[%d..%d]" % [ch.name, int(r.position.x), int(r.end.x)])
		var cdt: Node = hud.find_child("ChargeCdTile", true, false)
		print("    плитка разгона: %s" % ("есть" if cdt != null and (cdt as Control).is_visible_in_tree() else "нет"))
		print("ПАНЕЛЬ x%d %s: ширина %d высота %d портрет=%s заголовок=«%s» | %s" % [nsq, kind, int(bp.size.x), int(bp.size.y),
			"есть" if tex != null else "ПУСТО", hud._panel_title_text() if hud.has_method("_panel_title_text") else title, " ".join(parts)])
		if out != "":
			await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			var r2 := Rect2i(int(bp.position.x) - 4, int(bp.position.y) - 30, int(bp.size.x) + 8, int(bp.size.y) + 34)
			r2 = r2.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			img.get_region(r2).save_png(out + "_" + kind + "_" + str(nsq) + ".png")
	get_tree().quit()
