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
	# D. ТОП-5 (ТЗ 13.11.2026, вечер): отрядов больше пяти — строк пять
	var extra: Array = []
	for k in range(4):
		var sx: int = _squad("spearman" if k % 2 == 0 else "archer", base + Vector3(-22 + k * 7, 0, 18), 8)
		extra.append(sx)
		var kk: Unit = (GameManager.squads[sx]["members"] as Array)[0]
		for i in range(12 + k * 5):
			GameManager.credit_kill(kk, null)
	fp.call("refresh")
	await frames(3)
	rows = fp.get("rows")
	var lst: VBoxContainer = fp.get("_list")
	verdict("D1 в зале славы не больше пяти строк при семи отрядах", rows.size() == 5 and lst.get_child_count() == 5,
		"строк %d, узлов %d" % [rows.size(), lst.get_child_count()])
	verdict("D2 первым — отряд с наибольшим счётом", int(rows[0]["sid"]) == int(extra[3]),
		str(rows.map(func(e): return int(e["kills"]))))
	hud._place_fame_panel()
	await frames(3)
	var pr: Rect2 = fp.get_global_rect()
	var inside := true
	var worst := ""
	for row in lst.get_children():
		for lb in (row as Control).find_children("*", "Label", true, false):
			var r: Rect2 = (lb as Control).get_global_rect()
			if r.end.x > pr.end.x - 12.0:
				inside = false
				worst = "%s: %.0f > %.0f" % [(lb as Label).text, r.end.x, pr.end.x - 12.0]
	verdict("D3 столбец убийств внутри рамки окна", inside, worst)
	# E. график численности армий
	var ah: Node = hud.get_node_or_null("ArmyHistory")
	var ch: Control = fp.get("chart")
	verdict("E1 у HUD есть история численности, в окне — график", ah != null and ch != null \
		and ch.is_visible_in_tree() and ch.get("history") == ah and ch.size.x >= 300.0 and ch.size.y >= 120.0,
		"график %s" % (str(ch.size) if ch != null else "нет"))
	var n0: int = int(ah.call("size")) if ah != null else 0
	var mc0: float = float(main.get("_match_clock"))
	main.set("_match_clock", mc0 + 60.0)
	ah.call("sample_now")
	main.set("_match_clock", mc0 + 120.0)
	ah.call("sample_now")
	var live_p := 0
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq["faction"]) == F and String(sq["type"]) != "worker":
			live_p += (sq["members"] as Array).size()
	var n1: int = int(ah.call("size"))
	verdict("E2 сэмплер получает точки по часам партии", n1 >= n0 + 2 and n1 >= 2, "%d → %d" % [n0, n1])
	verdict("E3 точка игрока = живые бойцы в отрядах", int(ah.call("value", n1 - 1, 0)) == live_p,
		"%d / %d" % [int(ah.call("value", n1 - 1, 0)), live_p])
	# Шаг снимка — по игровым часам: без хода игры точек не прибавляется
	var n2: int = int(ah.call("size"))
	await frames(10)
	verdict("E4 без хода часов партии новых точек нет", int(ah.call("size")) <= n2 + 1, "%d → %d" % [n2, int(ah.call("size"))])
	# Переполнение кольца — прореживание вдвое
	var hist2: Node = load("res://scripts/ui/ArmyHistory.gd").new()
	add_child(hist2)
	for i in range(800):
		main.set("_match_clock", 1000.0 + float(i) * 12.0)
		hist2.call("sample_now")
	verdict("E5 кольцо не длиннее 720 точек, шаг вырос", int(hist2.call("size")) <= 720 \
		and float(hist2.get("step")) > 12.0, "%d точек, шаг %.0f с" % [int(hist2.call("size")), float(hist2.get("step"))])
	main.set("_match_clock", mc0 + 120.0)
	# Сейв: история в слепке и восстанавливается
	var st: Dictionary = load("res://scripts/SaveLoadManager.gd").capture(main)
	var hist3: Node = load("res://scripts/ui/ArmyHistory.gd").new()
	add_child(hist3)
	hist3.call("restore", st.get("army_history"))
	verdict("E6 история едет в слепке сохранения", st.has("army_history") \
		and int(hist3.call("size")) == int(ah.call("size")) \
		and int(hist3.call("value", n1 - 1, 0)) == int(ah.call("value", n1 - 1, 0)))
	hist2.queue_free()
	hist3.queue_free()
	# Для снимка — правдоподобная партия на 42 минуты (сэмплы стенда не в счёт)
	var tt := PackedFloat32Array()
	var cc := PackedInt32Array()
	for i in range(211):
		var m: float = float(i) * 0.2
		tt.append(m)
		var pl: float = 60.0 + 34.0 * m - 160.0 * exp(-pow(m - 24.0, 2.0) / 6.0) - 120.0 * exp(-pow(m - 35.0, 2.0) / 3.0)
		var rd: float = 60.0 + 26.0 * m - 380.0 * exp(-pow(m - 30.0, 2.0) / 8.0) * (1.0 if m > 22.0 else 0.0)
		var hd: float = 320.0 + 260.0 * sin(m * 0.35) + 10.0 * m - (180.0 if m > 33.0 else 0.0)
		cc.append(maxi(0, int(pl)))
		cc.append(maxi(0, int(rd)))
		cc.append(maxi(0, int(hd)))
	ah.call("restore", {"t": tt, "n": cc, "step": 12.0})
	fp.call("refresh")
	await frames(3)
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
