extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ СНИМОК ДРЕВА КУЗНИЦЫ (ТЗ 23.11.2026): стрелки связей на каждой
## вкладке. Снимки <out>_<вкладка>.png (вырезка панели, ×2) и
## <out>_locked.png (вкладки двуручника/всадника/катапульты под замком).
## Вердикты:
##   A1 без улучшений замка закрыты вкладки swordsman/horseman/catapult
##   A2 после улучшений замка все вкладки открыты
##   B* на каждой вкладке каждая зависимость данных (prerequisites одной
##      колонки, link, diag_ids, row_gate C → D) нарисована стрелкой
##      (журнал _forge_link_log), и стрелок без зависимости нет
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##         res://qa_forge_links/Shot.tscn -- --out=<путь без .png> bg=1

const F := Constants.FACTION_PLAYER
const _Forge := preload("res://scripts/forge_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
var main = null
var hud = null
var _out := ""
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(200.0).timeout.connect(func():
		print("СТОРОЖ: зонд не уложился в 200 с")
		get_tree().quit())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _shot(suffix: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var panel: Control = hud._forge_panel
	if panel != null and panel.visible:
		var vr: Vector2 = get_viewport().get_visible_rect().size
		var k: float = float(img.get_width()) / vr.x
		var r: Rect2 = panel.get_global_rect()
		var ri := Rect2i(int(r.position.x * k), int(r.position.y * k), int(r.size.x * k), int(r.size.y * k))
		ri = ri.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if ri.size.x > 0 and ri.size.y > 0:
			img = img.get_region(ri)
			img.resize(img.get_width() * 2, img.get_height() * 2, Image.INTERPOLATE_NEAREST)
	if not _out.is_empty():
		img.save_png("%s_%s.png" % [_out, suffix])
	print("  снимок %s" % suffix)

func _run() -> void:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
		if s == "bg=1":
			GameManager._apply_background_window()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	for n in ["enemy_ai", "goblin_ai"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	for r in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(F, r, 500000.0)
	var cam = main.get("_camera")
	cam.set_process(false)
	main.set_process(false)
	hud = main.get("hud")
	var smithy := Smithy.new()
	smithy.faction = F
	main.world_add(smithy)
	smithy.global_position = Vector3(-60.0, 0.0, 60.0)
	await frames(5)
	# Улучшений замка нет — замки на вкладках
	if GameManager.eco_levels.has(F):
		for k in _UCfg.CASTLE_TECHS:
			(GameManager.eco_levels[F] as Dictionary).erase(String(k))
	hud.show_selection([smithy])
	await frames(6)
	var locked: Array = []
	for t in _Forge.visible_tabs():
		if hud._forge_tab_locked(String(t)):
			locked.append(String(t))
	locked.sort()
	verdict("A1 без улучшений замка закрыты двуручник, всадник, катапульта",
		locked == ["catapult", "horseman", "swordsman"], str(locked))
	hud.forge_set_tab("archer")
	await _shot("locked")
	# Улучшения замка изучены — все вкладки открыты
	if not GameManager.eco_levels.has(F):
		GameManager.eco_levels[F] = {}
	for k in _UCfg.CASTLE_TECHS:
		(GameManager.eco_levels[F] as Dictionary)[String(k)] = 1
	hud._rebuild_forge()
	await frames(3)
	var still: Array = []
	for t in _Forge.visible_tabs():
		if hud._forge_tab_locked(String(t)):
			still.append(String(t))
	verdict("A2 после улучшений замка все вкладки открыты", still.is_empty(), str(still))
	# Часть узлов изучена — видно и зелёные, и серые стрелки
	for t in _Forge.visible_tabs():
		for cell in ["1a", "1b", "1c", "2a", "2b", "3b", "1d"]:
			var nid: String = _Forge.node_id(String(t), cell)
			if not _Forge.get_node(nid).is_empty() and not GameManager.is_researched(F, nid):
				GameManager.finish_research(F, nid)
	for t in _Forge.visible_tabs():
		var tab: String = String(t)
		hud.forge_set_tab(tab)
		await frames(2)
		hud.set("_forge_link_log", [])
		(hud._forge_arrows as Control).queue_redraw()
		await RenderingServer.frame_post_draw
		_check_links(tab)
		await _shot(tab)
	print("\n═════ ИТОГ qa_forge_links: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

## Ожидаемые связи из данных против нарисованных (журнал HUD._forge_link_log:
## [from_cell, to_cell, двусторонняя])
func _check_links(tab: String) -> void:
	var want: Dictionary = {}
	for n in _Forge.tree(tab):
		var node: Dictionary = n
		var cell: String = String(node.get("cell", ""))
		for p in node.get("prerequisites", []):
			var pc: String = String(_Forge.get_node(String(p)).get("cell", ""))
			if pc.substr(pc.length() - 1) == cell.substr(cell.length() - 1):
				want["%s>%s" % [pc, cell]] = true
		for l in node.get("link", []):
			var a: String = cell if cell < String(l) else String(l)
			var b: String = String(l) if cell < String(l) else cell
			want["%s<>%s" % [a, b]] = true
		for dg in node.get("diag_ids", []):
			want["%s>%s" % [String(_Forge.get_node(String(dg)).get("cell", "")), cell]] = true
		if not (node.get("row_gate", []) as Array).is_empty():
			want["%sc>%s" % [cell.substr(0, cell.length() - 1), cell]] = true
	var got: Dictionary = {}
	var log: Variant = hud.get("_forge_link_log")
	if log == null:
		verdict("B %s журнал стрелок есть" % tab, false, "нет _forge_link_log")
		return
	for e in log:
		var ea: Array = e
		got["%s%s%s" % [String(ea[0]), "<>" if bool(ea[2]) else ">", String(ea[1])]] = true
	var miss: Array = []
	for k in want:
		if not got.has(k):
			miss.append(k)
	var extra: Array = []
	for k2 in got:
		if not want.has(k2) and not String(k2).begins_with("root"):
			extra.append(k2)
	verdict("B %s: все %d связей данных — стрелками, лишних нет" % [tab, want.size()],
		miss.is_empty() and extra.is_empty(), "нет: %s, лишние: %s" % [str(miss), str(extra)])
