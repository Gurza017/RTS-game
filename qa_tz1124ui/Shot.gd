extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ОКОННЫЙ ЗОНД ТЗ 24.11.2026 (интерфейс): полоса родов армии (фигуры целиком в
## слотах, число под слотом), кнопка Tab у одних рабочих, колокол тревоги в
## панели крепости и его карточка, кнопки башни (щит и арбалет).
## Снимки: a_workers, b_army, b_army_few, c_castle, c_castle_bell, d_tower.
## Вердиктов нет — строки «ЗОНД:» печатают факты для глаза.
## Запуск: godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##         res://qa_tz1124ui/Shot.tscn -- --out=<путь без .png> bg=1

const F := Constants.FACTION_PLAYER
var main = null
var _out := ""

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: зонд не уложился в 240 с")
		get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _shot(suffix: String) -> void:
	await frames(6)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if not _out.is_empty():
		img.save_png("%s_%s.png" % [_out, suffix])
	print("  снимок %s" % suffix)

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
		var u := _spawn(kind, at + Vector3(float(k % 5) * 0.9, 0, float(k / 5) * 0.9), fac)
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sids: Array) -> Array:
	var out: Array = []
	for sid in sids:
		out.append_array((GameManager.squads[int(sid)]["members"] as Array).duplicate())
	return out

func _tab_visible() -> bool:
	var tb = main.hud.find_child("TabButton", true, false)
	return tb != null and (tb as Control).visible

func _report_slots() -> void:
	var row = main.hud.get("_overbar_row")
	if row == null:
		print("ЗОНД: полосы родов нет")
		return
	for vb in (row as Node).get_children():
		var r: Rect2 = (vb as Control).get_global_rect()
		var fig = (vb as Node).find_child("GroupFigure", true, false)
		var cnt = (vb as Node).find_child("GroupCount", true, false)
		var fr: Rect2 = (fig as Control).get_global_rect() if fig != null else Rect2()
		var cr: Rect2 = (cnt as Control).get_global_rect() if cnt != null else Rect2()
		print("ЗОНД: %s слот=%s фигура=%s число=«%s» %s (под фигурой: %s)" % [
			vb.name, r, fr, (cnt as Label).text if cnt != null else "-", cr,
			str(cnt != null and fig != null and cr.position.y >= fr.end.y - 1.0)])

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
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander", "enemy_guard"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	GameManager.pop_limit_enabled = false
	for r in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(F, r, 50000.0)
	var cam = main.get("_camera")
	cam.set_process(false)
	main.set_process(false)
	var sm = main.selection_manager
	var base := Vector3(-60.0, 0.0, 60.0)
	main._clear_trees(base, 50.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Node3D).global_position.distance_to(base) < 70.0:
			u.queue_free()
	await frames(5)
	cam.jump_to(base, 34.0)

	# A. старт: одни рабочие — кнопки Tab нет
	var workers: Array = []
	for i in range(5):
		var w := _spawn("worker", base + Vector3(2.0 + float(i), 0, 2))
		GameManager.add_to_squad(GameManager.new_squad(F, "worker"), w)
		workers.append(w)
	await frames(10)
	sm.select_units(workers.duplicate())
	await frames(16)
	print("ЗОНД: рабочие ×5 — кнопка Tab видна: %s" % str(_tab_visible()))
	await _shot("a_workers")

	# B. армия всех родов + рабочие
	var sids: Array = []
	sids.append(_squad("spearman", base + Vector3(-12, 0, 6), 15))
	sids.append(_squad("spearman", base + Vector3(-18, 0, 6), 15))
	sids.append(_squad("archer", base + Vector3(-12, 0, -8), 12))
	sids.append(_squad("warrior", base + Vector3(8, 0, -8), 6))
	sids.append(_squad("swordsman", base + Vector3(14, 0, -8), 12))
	sids.append(_squad("horseman", base + Vector3(14, 0, 8), 4))
	sids.append(_squad("catapult", base + Vector3(20, 0, 0), 1))
	sids.append(_squad("monk", base + Vector3(4, 0, 10), 4))
	await frames(20)
	var army: Array = _members(sids)
	army.append_array(workers)
	sm.select_units(army)
	await frames(16)
	_report_slots()
	print("ЗОНД: армия — кнопка Tab видна: %s" % str(_tab_visible()))
	await _shot("b_army")
	# B2. три рода, новые
	sm.select_units(_members([sids[4], sids[5], sids[6]]))
	await frames(16)
	_report_slots()
	await _shot("b_army_few")

	# C. крепость и колокол
	sm.select_units([])
	var keep := Castle.new()
	_place(keep, base + Vector3(-10, 0, -24))
	var tw: Building = load("res://scripts/Tower.gd").new()
	_place(tw, base + Vector3(16, 0, -26))
	cam.jump_to(base + Vector3(0, 0, -22), 30.0)
	await frames(20)
	sm.select_units([keep])
	await frames(16)
	await _shot("c_castle")
	var bell = main.hud.get("_bell_btn")
	if bell != null and is_instance_valid(bell):
		var br: Rect2 = (bell as Control).get_global_rect()
		var pr: Rect2 = (main.hud.get("_bottom_panel") as Control).get_global_rect()
		print("ЗОНД: колокол=%s панель=%s (внутри панели: %s)" % [br, pr, str(pr.encloses(br))])
		(bell as Button).mouse_entered.emit()
		await frames(10)
		var card = main.hud.get("_stat_card")
		if card != null and is_instance_valid(card):
			print("ЗОНД: карточка колокола=%s" % (card as Control).get_global_rect())
		await _shot("c_castle_bell")
		(bell as Button).mouse_exited.emit()
	else:
		print("ЗОНД: колокола нет")

	# D. башня
	sm.select_units([tw])
	await frames(16)
	for nm in ["TowerFortBtn", "TowerBallistaBtn"]:
		var b = main.hud.find_child(nm, true, false)
		if b != null:
			var kids: Array = []
			for c in (b as Node).get_children():
				kids.append("%s:%s vis=%s" % [c.name, c.get_class(), str((c as CanvasItem).visible) if c is CanvasItem else "-"])
			print("ЗОНД: %s rect=%s disabled=%s дети=%s" % [nm, (b as Control).get_global_rect(), str((b as Button).disabled), str(kids)])
	await _shot("d_tower")
	# D2. баллиста стоит, идёт её улучшение (как на скриншоте 144854)
	tw.call("ballista_apply", true, 0)
	await frames(6)
	sm.select_units([])
	await frames(2)
	sm.select_units([tw])
	await frames(6)
	print("ЗОНД: улучшение баллисты начато: %s" % str(tw.call("ballista_upgrade_start")))
	main.hud._reselect_now()
	main.set_process(true)
	for _i in range(40):
		await get_tree().physics_frame
	main.set_process(false)
	var bb = main.hud.find_child("TowerBallistaBtn", true, false)
	if bb != null:
		var rd = (bb as Node).find_child("BallistaRadar", true, false)
		print("ЗОНД: баллиста disabled=%s радар=%s прогресс=%.2f" % [str((bb as Button).disabled),
			str(rd != null and (rd as CanvasItem).visible), float(tw.call("ballista_progress"))])
	await _shot("d_tower_busy")
	print("=== QA_TZ1124UI SHOT DONE ===")
	get_tree().quit()
