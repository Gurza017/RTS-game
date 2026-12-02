extends Node

## ОКОННЫЙ СТЕНД: КАРТОЧКА ХАРАКТЕРИСТИК ОТРЯДА ПРИ НАВЕДЕНИИ (01.12.2026,
## скриншот владельца 230103; ручка perf_config.squad_card_stats_tip).
## Два отряда рыцарей: новобранцы и ранг 3 с наградами на атаку/броню.
##   T1 наведение на карточку отряда открывает карточку характеристик
##   T2 в карточке строки со значками: здоровье, атака, броня, скорость, интервал
##   T3 у ранга 3 итог атаки/брони выше, чем у новобранцев, и есть прибавка «★»
##   T4 уход курсора снимает карточку
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_squad_tip/Shot.tscn -- nowait=1 bg=1 --out=<путь без .png>

var _out := ""
var main = null
var _fails := 0

func verdict(t: String, ok: bool, d: String = "") -> void:
	if not ok:
		_fails += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _spawn_squad(kind: String, at: Vector3, n: int) -> int:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, kind)
	for k in range(n):
		var u: Unit = (Building.PRELOAD_SCENES[kind] as PackedScene).instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		u.global_position = at + Vector3(float(k % 6), 0.0, float(k / 6))
		GameManager.add_to_squad(sid, u)
	return sid

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://squad_tip")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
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
	var s0: int = _spawn_squad("warrior", spot, 12)
	var s1: int = _spawn_squad("warrior", spot + Vector3(8.0, 0.0, 0.0), 12)
	main.grant_squad_veterancy(s1, 3, 3, ["attack", "armor"])
	await frames(4)
	cam.jump_to(spot, 30.0)
	var sm = main.selection_manager
	var hud = main.get("hud")
	sm._clear_selection()
	var all: Array = []
	for sid in [s0, s1]:
		for m in GameManager.squads[sid]["members"]:
			all.append(m)
	for u in all:
		sm._select(u)
	GameManager.on_selection_changed(sm.selected_units)
	await frames(10)
	# Род развёрнут в карточки отрядов (как клик по ячейке рода / Tab)
	if String(hud.get("_expanded_type")) != "warrior":
		hud.call("_expand_type_from_parent", "warrior")
	await frames(6)
	var bp: Node = hud.get("_bottom_panel")
	var strip = hud.get("_squad_strip")
	print("  выделено %d, подпись «%s», полоса %s, детей %d" % [sm.selected_units.size(),
		(hud.get("info_label") as Label).text if hud.get("info_label") != null else "?",
		str(strip), (strip as Node).get_child_count() if strip != null and is_instance_valid(strip) else -1])
	if strip != null and is_instance_valid(strip):
		for ch in (strip as Node).get_children():
			print("    ", ch.name)
	var cards: Array = []
	for sid in [s0, s1]:
		var c: Node = bp.find_child("SquadCard%d" % sid, true, false)
		cards.append(c)
	if cards[0] == null or cards[1] == null:
		verdict("T0 карточки отрядов в панели", false, "карточек нет: %s" % str(cards))
		print("провалов: %d" % _fails)
		get_tree().quit()
		return
	var datas: Array = []
	for sid in [s0, s1]:
		datas.append(hud.call("_squad_stats_card", sid))
	var b1: Button = null
	for ch in (cards[1] as Node).get_children():
		if ch is Button:
			b1 = ch
	b1.mouse_entered.emit()
	await frames(6)
	var card = hud.get("_stat_card")
	var shown: bool = card != null and is_instance_valid(card) and (card as Control).is_visible_in_tree()
	verdict("T1 наведение открывает карточку характеристик", shown)
	var keys: Array = []
	for r in (datas[1] as Dictionary).get("stats", []):
		keys.append(String((r as Dictionary)["label"]))
	var need := ["Здоровье", "Атака", "Броня", "Скорость", "Интервал атаки, с"]
	var have_all := true
	for k in need:
		have_all = have_all and keys.has(k)
	var icons_ok := true
	for r in (datas[1] as Dictionary).get("stats", []):
		icons_ok = icons_ok and hud.call("_icon_texture", String((r as Dictionary)["icon"])) != null
	verdict("T2 строки со значками", have_all and icons_ok, str(keys))
	var v0: Dictionary = {}
	var v1: Dictionary = {}
	var star := false
	for r in (datas[0] as Dictionary)["stats"]:
		v0[String(r["label"])] = float(String(r["value"]))
	for r in (datas[1] as Dictionary)["stats"]:
		v1[String(r["label"])] = float(String(r["value"]))
		star = star or String(r["bonus"]).contains("★")
	var better: bool = v1["Атака"] + v1["Броня"] > v0["Атака"] + v0["Броня"]
	verdict("T3 ранг 3 сильнее новобранцев, прибавка ранга видна", better and star,
		"новобранцы %s / ранг 3 %s" % [str(v0), str(v1)])
	var path := "%s_tip.png" % _out
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)
	b1.mouse_exited.emit()
	await frames(4)
	var gone: bool = hud.get("_stat_card") == null
	verdict("T4 уход курсора снимает карточку", gone)
	print("провалов: %d" % _fails)
	get_tree().quit()
