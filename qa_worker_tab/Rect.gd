extends Node
## Зонд: верх панели рабочих против верха окошка строя над мини-картой
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(30):
		await get_tree().physics_frame
	var sm: SelectionManager = main.selection_manager
	var ws: Array = []
	for w in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if w is Worker:
			ws.append(w)
	sm._clear_selection()
	for w in ws:
		sm._select_one(w)
	GameManager.on_selection_changed(sm.selected_units)
	for i in range(6):
		await get_tree().process_frame
	var bp: Rect2 = main.hud._bottom_panel.get_global_rect()
	var fp: Rect2 = (main.minimap.formation_panel as Control).get_global_rect()
	var mr: Rect2 = main.minimap.panel_rect()
	print("ЗОНД рабочих %d: панель %s  строй %s  карта %s  окно %s" % [ws.size(), bp, fp, mr, get_viewport().get_visible_rect().size])
	var out: String = ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			out = String(a).substr(4)
	if out != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out + "_heap.png")
		main.hud.press_tab()
		for i in range(4):
			await get_tree().process_frame
		main.hud._wpack_card_pressed(1)
		for i in range(4):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out + "_list.png")
	get_tree().quit()
