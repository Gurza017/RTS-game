extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ОКНО ДОМА — СВОДКА ХОЗЯЙСТВА И «ЗАЛ СЛАВЫ» (ТЗ 13.11.2026)
## headless — вердикты; в окне с `-- --out=<путь без .png>` — ещё и снимок.
## Запуск: godot --headless --path . res://qa_house_fame/Test.tscn
##         godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##               res://qa_house_fame/Test.tscn -- --out=<путь> bg=1
## ═══════════════════════════════════════════════════════════════════════════

const F := Constants.FACTION_PLAYER
var main = null
var _out := ""
var passed := 0
var failed: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			_out = String(a).substr(6)
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: стенд не уложился в 240 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])
	if ok:
		passed += 1
	else:
		failed.append(t)

func _finish() -> void:
	print("\n═════ ИТОГ qa_house_fame: прошло %d, провалов: %d ═════" % [passed, failed.size()])
	for t in failed:
		print("  НЕ ПРОШЛО: %s" % t)
	get_tree().quit()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _place(b: Building, at: Vector3, fac: int = F) -> void:
	b.faction = fac
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)

func _spawn(kind: String, at: Vector3, fac: int = F) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, fac: int = F) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for k in range(n):
		var u := _spawn(kind, at + Vector3(float(k % 5) * 0.7, 0, float(k / 5) * 0.7), fac)
		GameManager.add_to_squad(sid, u)
	return sid

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	for n in ["enemy_ai", "goblin_ai", "gnoll_ai"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	var cam = main.get("_camera")
	cam.set_process(false)
	main.set_process(false)
	var sm = main.selection_manager
	var hud = main.hud
	var base := Vector3(-60.0, 0.0, 60.0)
	main._clear_trees(base, 45.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Node3D).global_position.distance_to(base) < 70.0:
			u.queue_free()
	await frames(5)
	ResourceManager.gather_resource(F, Constants.RESOURCE_GOLD, 1234.0)
	var s_sp: int = _squad("spearman", base + Vector3(-10, 0, 6), 15)
	var s_ar: int = _squad("archer", base + Vector3(8, 0, 6), 10)
	var s_wr: int = _squad("warrior", base + Vector3(-10, 0, -8), 10)
	# Счёт убийств: мечники 7 (из них тролль), лучники 3, копейщики 0
	var killer_wr: Unit = (GameManager.squads[s_wr]["members"] as Array)[0]
	var killer_ar: Unit = (GameManager.squads[s_ar]["members"] as Array)[0]
	var troll: Unit = _spawn("troll", base + Vector3(30, 0, 30), Constants.FACTION_GOBLIN)
	troll.set_tick(false)
	var k0: int = GameManager.player_kills_total
	GameManager.credit_kill(killer_wr, troll)
	for i in range(6):
		GameManager.credit_kill(killer_wr, null)
	for i in range(3):
		GameManager.credit_kill(killer_ar, null)
	verdict("A1 счёт игрока растёт с каждым убийством", GameManager.player_kills_total - k0 == 10,
		"+%d" % (GameManager.player_kills_total - k0))
	verdict("A2 тролль записан в трофеи", int(GameManager.player_kills_by.get("troll", 0)) >= 1)
	var house: Building = load("res://scripts/House.gd").new()
	_place(house, base + Vector3(6, 0, -22))
	cam.jump_to(base + Vector3(0, 0, -10), 30.0)
	await frames(10)
	sm.select_units([house])
	await frames(12)
	var fp: Control = hud.fame_panel()
	verdict("B1 клик по дому открывает окно", fp != null and fp.is_visible_in_tree())
	if fp == null:
		_finish()
		return
	fp.call("refresh")
	var rows: Array = fp.get("rows")
	verdict("B2 в зале славы три отряда, первыми — мечники (7), затем лучники (3)",
		rows.size() == 3 and int(rows[0]["sid"]) == s_wr and int(rows[1]["sid"]) == s_ar,
		str(rows.map(func(e): return [int(e["sid"]), int(e["kills"])])))
	var gold_got: String = ((fp.get("_res_lbls") as Dictionary)[Constants.RESOURCE_GOLD][1] as Label).text
	verdict("B3 «добыто» золота из счётчика добычи", int(gold_got) >= 1234, gold_got)
	verdict("B4 трофеи и общий счёт в окне", String((fp.get("_troph_lbl") as Label).text).contains("тролли") \
		and String((fp.get("_kills_lbl") as Label).text).contains(str(GameManager.player_kills_total)))
	var ui_rect: Rect2 = fp.get_global_rect()
	verdict("B5 окно не наезжает на нижнюю панель", ui_rect.end.y <= hud._bottom_panel.get_global_rect().position.y + 1.0,
		"%s / %s" % [ui_rect, hud._bottom_panel.get_global_rect()])
	if not _out.is_empty():
		await frames(4)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out + "_house.png")
		print("  снимок house")
	# C. клик по строке — к отряду
	var cam_before: Vector3 = cam.global_position
	var ok: bool = fp.call("show_squad", s_ar)
	await frames(10)
	var sel: Array = sm.selected_units
	var all_ar := sel.size() == 10
	for u in sel:
		if not (u is Unit) or (u as Unit).squad_id != s_ar:
			all_ar = false
	verdict("C1 клик по отряду выделяет его целиком", ok and all_ar, "выделено %d" % sel.size())
	verdict("C2 камера переехала к отряду", cam.global_position.distance_to(cam_before) > 3.0,
		"сдвиг %.1f м" % cam.global_position.distance_to(cam_before))
	verdict("C3 окно дома закрылось — открыта панель отряда", hud.fame_panel() == null)
	if not _out.is_empty():
		await frames(4)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out + "_squad.png")
		print("  снимок squad")
	_finish()
