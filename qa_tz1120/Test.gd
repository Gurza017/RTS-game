extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_TZ1120 — третье письмо 20.11.2026 (п. 2-5). Headless.
##   A  туша взмахом и ударом не отбрасывает (goblin_no_knockback); без ручки —
##      отбрасывает (чувствительность замера)
##   B  остатки разбитого красного (склад, недострой) сгорают сами; дом или
##      живой боец — правило молчит (remnant_autoburn)
##   C  карточка отряда в гарнизоне: название, иконка, состав, шкала лечения,
##      остаток времени; шкала живая (garrison_heal_card)
##   D  три тыквенных поля лагеря орды, разнесены (pumpkin_fields_wide)
## Запуск: godot --headless --path . res://qa_tz1120/Test.tscn [-- only=ABCD]

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _GFX := preload("res://scripts/fx/GroundFX.gd")
const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const G := Constants.FACTION_GOBLIN

var main = null
var hud = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only: String = ""
var _base := Vector3.ZERO
var _done := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2 and kv[0] == "only":
			_only = kv[1].to_upper()
	call_deferred("_run")
	get_tree().create_timer(560.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 560 с")
		verdict("Z сторож", false)
		_finish())

func _on(k: String) -> bool:
	return _only == "" or _only.find(k) >= 0

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1120: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _place(b: Building, at: Vector3, fac: int = P) -> void:
	b.faction = fac
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)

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
	await frames(8)
	hud = main.hud
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard", "assault_event", "lair_director"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.set_process(false)
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.truce_strict = false
	_Opt.red_defeat_modal = false
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	_base = Vector3(a.x + 34.0, 0.0, a.z + 30.0)
	main._clear_area_of_resources(_base, 60.0)
	if _on("D"): _block_d()
	for n in GameManager._live_units.duplicate():
		if n == null or not is_instance_valid(n):
			continue
		var wu := n as Unit
		if wu != null and not wu.is_dead() and wu.faction != P:
			wu.take_damage(1e12)
	await frames(4)
	if _on("A"): await _block_a()
	if _on("C"): await _block_c()
	if _on("B"): await _block_b()
	_finish()

# ─── A. Отброс ────────────────────────────────────────────────────────────────
func _knock_round(at: Vector3) -> Array:
	var bg: Unit = _spawn("big_goblin", G, at)
	var men: Array = []
	for i in range(4):
		var u: Unit = _spawn("archer", P, at + Vector3(2.2, 0.0, (float(i) - 1.5) * 0.7))
		u.max_health = 1.0e6
		u.current_health = 1.0e6
		men.append(u)
	await pframes(3)
	var p0: Array = []
	for m in men:
		p0.append((m as Unit).global_position)
	bg.command_attack(men[1])
	var worst := 0.0
	for _f in range(60 * 14):
		await get_tree().physics_frame
		for i2 in range(men.size()):
			var q: Vector3 = (men[i2] as Unit).global_position
			worst = maxf(worst, Vector2(q.x - (p0[i2] as Vector3).x, q.z - (p0[i2] as Vector3).z).length())
	var sw: int = int(bg.get("sweeps"))
	bg.take_damage(1e12)
	for m2 in men:
		(m2 as Unit).take_damage(1e12)
	await pframes(4)
	return [worst, sw]

func _block_a() -> void:
	print("\n═════ A туша не отбрасывает ═════")
	var r1: Array = await _knock_round(_base + Vector3(0.0, 0.0, 40.0))
	verdict("A1 лучники под взмахами туши стоят на месте", int(r1[1]) > 0 and float(r1[0]) < 0.15,
		"взмахов %d, наибольший сдвиг %.2f м" % [int(r1[1]), float(r1[0])])
	_Opt.goblin_no_knockback = false
	var r2: Array = await _knock_round(_base + Vector3(20.0, 0.0, 40.0))
	_Opt.goblin_no_knockback = true
	verdict("A2 без ручки тот же замер видит отброс", int(r2[1]) > 0 and float(r2[0]) > 0.3,
		"взмахов %d, наибольший сдвиг %.2f м" % [int(r2[1]), float(r2[0])])
	# Толчок удара туши (напор 10 проходил порог push_mass_only)
	var at := _base + Vector3(-20.0, 0.0, 40.0)
	var bg: Unit = _spawn("big_goblin", G, at)
	var v: Unit = _spawn("warrior", P, at + Vector3(1.5, 0.0, 0.0))
	bg.set_tick(false)
	v.set_tick(false)
	await pframes(3)
	var p0: Vector3 = v.global_position
	for _i in range(6):
		bg._apply_push(v, Vector3(1, 0, 0))
		await pframes(2)
	var d: float = Vector2(v.global_position.x - p0.x, v.global_position.z - p0.z).length()
	verdict("A3 удар туши мечника не сдвигает", d < 0.05, "сдвиг %.2f м" % d)
	bg.take_damage(1e12)
	v.take_damage(1e12)
	await pframes(3)

# ─── B. Остатки разбитого красного ────────────────────────────────────────────
func _site(at: Vector3) -> Building:
	var site = _CSite.new()
	site.faction = E
	site.target_id = "barracks"
	site.target_name = "Бараки"
	site.build_size = _UCfg.building_size("barracks")
	site.build_time = 600.0
	main.world_add(site)
	site.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return site

func _block_b() -> void:
	print("\n═════ B остатки разбитого красного сгорают сами ═════")
	for b in get_tree().get_nodes_in_group(Constants.building_group(E)):
		if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
			(b as Building).take_damage(1e12)
	for n in get_tree().get_nodes_in_group(Constants.unit_group(E)):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).take_damage(1e12)
	await pframes(4)
	main._ai_castle_placed = true
	var at := _base + Vector3(40.0, 0.0, -10.0)
	var store: Building = _CSite.make_building("storehouse")
	_place(store, at, E)
	var site: Building = _site(at + Vector3(12.0, 0.0, 0.0))
	var house: Building = _CSite.make_building("house")
	_place(house, at + Vector3(0.0, 0.0, 14.0), E)
	await pframes(4)
	main._check_victory()
	verdict("B1 дом цел — остатки не трогаются", main.remnants_doomed == 0, "обречено %d" % main.remnants_doomed)
	house.take_damage(1e12)
	var sol: Unit = _spawn("warrior", E, at + Vector3(-6.0, 0.0, 0.0))
	sol.set_tick(false)
	await pframes(4)
	main._check_victory()
	verdict("B2 жив боец — остатки не трогаются", main.remnants_doomed == 0, "обречено %d" % main.remnants_doomed)
	sol.take_damage(1e12)
	var wk: Unit = _spawn("worker", E, at + Vector3(-6.0, 0.0, 4.0))
	wk.set_tick(false)
	await pframes(4)
	main._check_victory()
	verdict("B3 войск и целых построек нет — склад и недострой обречены, рабочий гибнет",
		main.remnants_doomed == 2 and wk.is_dead(), "обречено %d, рабочий мёртв %s" % [main.remnants_doomed, str(wk.is_dead())])
	var playing: bool = main.is_playing()
	var stage_max := 0
	var t := 0
	while t < 60 * 20 and ((is_instance_valid(store) and not store.is_dead()) or (is_instance_valid(site) and not site.is_dead())):
		await get_tree().physics_frame
		t += 1
		if not playing:
			main._remnant_tick(1.0 / 60.0)
		if is_instance_valid(store) and not store.is_dead():
			stage_max = maxi(stage_max, _GFX.fire_stage(store))
	var gone: bool = (not is_instance_valid(store) or store.is_dead()) and (not is_instance_valid(site) or site.is_dead())
	verdict("B4 остатки сгорели сами, с дымом и огнём", gone and stage_max >= 3,
		"за %.1f с, ступень горения склада до %d, партия идёт %s" % [float(t) / 60.0, stage_max, str(playing)])
	await pframes(4)
	verdict("B5 красный разбит без поиска склада", main._red_beaten())

# ─── C. Карточка гарнизона ────────────────────────────────────────────────────
func _block_c() -> void:
	print("\n═════ C карточка отряда в гарнизоне ═════")
	var at := _base + Vector3(-30.0, 0.0, -20.0)
	var keep: Building = _CSite.make_building("castle")
	_place(keep, at)
	await pframes(4)
	var sid: int = GameManager.new_squad(P, "spearman")
	var men: Array = []
	var full: int = _UCfg.squad_size("spearman")
	for i in range(full):
		var u: Unit = _spawn("spearman", P, at + Vector3(10.0 + float(i / 10) * 0.7, 0.0, float(i % 10) * 0.7))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	await pframes(3)
	for i2 in range(5):
		(men[i2] as Unit).take_damage(1e12)
	for i3 in range(5, 15):
		(men[i3] as Unit).current_health = (men[i3] as Unit).max_health * 0.5
	await pframes(3)
	var c := keep as Castle
	var ok: bool = c.garrison_now(sid)
	var info: Dictionary = c.garrison_heal_info(sid)
	verdict("C1 сводка лечения: состав и доля запаса", ok and int(info["have"]) == full - 5 and int(info["want"]) == full
		and absf(float(info["frac"]) - float(full - 10) / float(full)) < 0.03 and float(info["eta"]) > 5.0,
		"в гарнизоне %s, %d/%d, доля %.2f, осталось %.0f с" % [str(ok), int(info["have"]), int(info["want"]), float(info["frac"]), float(info["eta"])])
	var data: Dictionary = hud._garrison_card(c, sid)
	var title: String = String(data.get("title", ""))
	verdict("C2 карточка: название отряда и иконка, без «Гарнизон N/M»",
		title.find("копейщик") >= 0 and title.find("Гарнизон") < 0 and data.get("icon_tex") != null, "«%s»" % title)
	var panel: Control = hud._card_panel(data, 300.0)
	hud.add_child(panel)
	await frames(3)
	var done := panel.find_child("HealDone", true, false) as Control
	var left := panel.find_child("HealLeft", true, false) as Control
	var eta := panel.find_child("HealEta", true, false) as Label
	var hm := panel.find_child("HealMen", true, false) as Label
	var has_all: bool = done != null and left != null and eta != null and hm != null
	var r0: float = done.size_flags_stretch_ratio if has_all else -1.0
	verdict("C3 шкала из двух слитых частей, состав и остаток времени", has_all and absf(r0 - float(info["frac"])) < 0.05
		and left.visible and hm.text.find("%d / %d" % [full - 5, full]) >= 0 and eta.text.find("осталось") >= 0,
		"«%s» · «%s» · залечено %.2f" % [hm.text if has_all else "", eta.text if has_all else "", r0])
	await pframes(60 * 8)
	await frames(30)
	var info2: Dictionary = c.garrison_heal_info(sid)
	var r1: float = done.size_flags_stretch_ratio if has_all else -1.0
	verdict("C4 шкала живая: лечение идёт, доля растёт, остаток падает", float(info2["frac"]) > float(info["frac"]) + 0.02
		and float(info2["eta"]) < float(info["eta"]) and r1 > r0 + 0.02,
		"доля %.2f → %.2f, осталось %.0f → %.0f с, шкала %.2f → %.2f, «%s»" % [float(info["frac"]), float(info2["frac"]),
			float(info["eta"]), float(info2["eta"]), r0, r1, eta.text if has_all else ""])
	panel.queue_free()
	await frames(2)

# ─── D. Тыквенные поля ────────────────────────────────────────────────────────
func _block_d() -> void:
	print("\n═════ D три тыквенных поля, разнесены ═════")
	var f: Array = main.camp_field_plants
	var dmin := INF
	var nmin := 1 << 30
	var desc := ""
	for i in range(f.size()):
		nmin = mini(nmin, int(f[i][1]))
		desc += " (%.0f, %.0f): %d" % [(f[i][0] as Vector2).x, (f[i][0] as Vector2).y, int(f[i][1])]
		for j in range(i + 1, f.size()):
			dmin = minf(dmin, ((f[i][0] as Vector2) - (f[j][0] as Vector2)).length())
	if _Opt.pumpkin_field_one:
		# РАЗВОРОТ ТЗ 25.11.2026: одно большое поле левее золотого рудника орды
		var ms: Vector3 = main.goblin_mine_spot()
		var one_ok: bool = f.size() == 1 and (f[0][0] as Vector2).x < ms.x - 10.0 and int(f[0][1]) >= 120
		verdict("D1 поле одно, большое, левее золотого рудника орды", one_ok,
			"полей %d, рудник x %.0f, посажено:%s" % [f.size(), ms.x, desc])
		return
	verdict("D1 полей три, между центрами не меньше 35 м, на каждом посажено", f.size() == 3 and dmin >= 35.0 and nmin >= 20,
		"полей %d, ближайшие центры %.0f м, посажено:%s" % [f.size(), dmin, desc])
