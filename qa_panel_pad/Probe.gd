extends Node

## ЗОНД: дерево нижней панели постройки с минимальными ширинами — где лишнее
## поле справа (ТЗ 03.11.2026, четвёртое письмо). Вердиктов нет.
##   godot --headless --path . res://qa_panel_pad/Probe.tscn -- bld=storehouse

const _CSite := preload("res://scripts/ConstructionSite.gd")
var main = null

func _dump(n: Node, depth: int) -> void:
	var c := n as Control
	if c != null and c.visible:
		print("%s%s [%s] pos=%.0f w=%.0f min=%.0f" % ["  ".repeat(depth), c.name, c.get_class(),
			c.global_position.x, c.size.x, c.get_combined_minimum_size().x])
		if depth < 7:
			for ch in n.get_children():
				_dump(ch, depth + 1)

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func(): get_tree().quit(1))
	var bid := "storehouse"
	var out := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("bld="):
			bid = String(a).substr(4)
		if String(a).begins_with("out="):
			out = String(a).substr(4)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(6):
		await get_tree().physics_frame
	var sel: Array = []
	if bid == "worker":
		for w in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
			if w is Worker and sel.size() < 2:
				sel.append(w)
	else:
		var b: Building = _CSite.make_building(bid)
		b.faction = Constants.FACTION_PLAYER
		main.world_add(b)
		b.global_position = Vector3(0, 0, 30)
		sel = [b]
	for _i in range(3):
		await get_tree().physics_frame
	main.selection_manager.select_units(sel)
	GameManager.on_selection_changed(sel, true)
	for _i in range(6):
		await get_tree().process_frame
	var hud = main.get("hud")
	_dump(hud.get("_bottom_panel"), 0)
	if out != "":
		for _i in range(10):
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var r: Rect2 = (hud.get("_bottom_panel") as Control).get_global_rect().grow(30)
		img.get_region(Rect2i(r.intersection(Rect2(Vector2.ZERO, Vector2(img.get_size()))))).save_png(out)
		print("снимок: ", out)
	get_tree().quit(0)
