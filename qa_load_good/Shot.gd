extends Node

## ЗОНД ЗАГРУЗКИ НАСТОЯЩЕГО СЕЙВА ВЛАДЕЛЬЦА (ТЗ 16.11.2026): поднимает Main из
## файла сохранения (по умолчанию user://save_1.tts — партия «good»), печатает
## сводку «что было в файле — что встало на карте» и снимает кадры.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_load_good/Shot.tscn -- --out=<путь без .png> bg=1
##     [file=<путь .tts>] [resave=1] [sec=N] [shots=0]
## resave=1 — снять слепок с загруженной партии, загрузить ЕГО и сверить
## (цепочка сейв → загрузка → сейв → загрузка).

const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")

var _out := ""
var _file := "user://save_1.tts"
var _resave := false
var _sec := 6.0
var _shots := true
var _nofog := false
var _corpse_ab := false
var _mine_want := 0
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d as Dictionary if typeof(d) == TYPE_DICTIONARY else {}

func _file_summary(st: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for b in st.get("buildings", []):
		var k := "b%d:%s" % [int(b["faction"]), String(b["id"])]
		out[k] = int(out.get(k, 0)) + 1
	var u: Dictionary = st.get("units", {})
	var ct: PackedInt32Array = u.get("type", PackedInt32Array())
	var cf: PackedInt32Array = u.get("faction", PackedInt32Array())
	var types: Array = u.get("types", [])
	for i in range(ct.size()):
		var k2 := "u%d:%s" % [cf[i], String(types[ct[i]])]
		out[k2] = int(out.get(k2, 0)) + 1
	return out

func _live_summary() -> Dictionary:
	var out: Dictionary = {}
	var st: Dictionary = _Save.capture(main)
	return _file_summary(st)

func _diff(tag: String, a: Dictionary, b: Dictionary) -> int:
	var bad := 0
	var keys: Dictionary = {}
	for k in a: keys[k] = true
	for k in b: keys[k] = true
	var ks: Array = keys.keys()
	ks.sort()
	for k in ks:
		var x: int = int(a.get(k, 0))
		var y: int = int(b.get(k, 0))
		if x != y:
			bad += 1
			print("  РАСХОЖДЕНИЕ %s: %s было %d → стало %d" % [tag, k, x, y])
	print("%s: расхождений %d (ключей %d)" % [tag, bad, ks.size()])
	return bad

func _boot(st: Dictionary) -> void:
	if main != null and is_instance_valid(main):
		main.get_parent().remove_child(main)
		main.queue_free()
		await frames(3)
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	await pframes(30)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
		elif s.begins_with("file="):
			_file = s.substr(5)
		elif s == "resave=1":
			_resave = true
		elif s.begins_with("sec="):
			_sec = float(s.substr(4))
		elif s == "shots=0":
			_shots = false
		elif s == "corpse_ab=1":
			_corpse_ab = true
		elif s == "fog=0":
			_nofog = true
	if _out == "":
		_out = ProjectSettings.globalize_path("user://load_good")
	var dog := Timer.new()
	dog.wait_time = 600.0
	dog.one_shot = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	get_tree().root.content_scale_size = Vector2i(1920, 1080)
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	var fsum: Dictionary = _file_summary(st)
	print("файл: ", _file, " meta.clock ", (st["meta"] as Dictionary).get("clock"))
	await _boot(st)
	var fails: int = _diff("A файл → карта", fsum, _live_summary())
	_report("после загрузки", st)
	if _shots:
		await _shoot("load")
	await _fps("после загрузки")
	if _resave:
		# Положить тела: каждый седьмой боец гибнет (все рода и стороны)
		var k := 0
		var killed := 0
		for un in get_tree().get_nodes_in_group("all_units"):
			k += 1
			if is_instance_valid(un) and un is Unit and (un as Unit).squad_id % 3 == 0 and not (un is Worker) and not (un as Unit).is_dead():
				(un as Unit).take_damage((un as Unit).max_health * 100.0, null)
				killed += 1
		# Артель в рудник игрока: шесть рабочих заходят внутрь — должны пережить сейв
		var pm: Mine = null
		for bb in get_tree().get_nodes_in_group("player_buildings"):
			if bb is Mine and is_instance_valid(bb):
				pm = bb
		var put := 0
		if pm != null:
			for un2 in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
				if put >= 6 or not pm.has_room():
					break
				if un2 is Worker and not (un2 as Unit).is_dead() and not (un2 as Unit).garrisoned:
					pm._absorb(un2 as Unit)
					put += 1
			_mine_want = pm.workers.size()
		print("в рудник игрока посажено %d, внутри %d" % [put, _mine_want])
		await pframes(90)
		print("убито %d, тел на карте %d" % [killed, GameManager.corpses.count()])
		fsum = _live_summary()
		await _shot1("bodies_before")
		var st2: Dictionary = _Save.capture(main)
		# Через байты — как через файл
		st2 = bytes_to_var(_Save.encode_state(st2))
		var f2: Dictionary = _file_summary(st2)
		print("второй слепок: тел ", _corpse_n(st2), ", жилы: ", _res_n(st2), " (в первом файле тел ",
			_corpse_n(st), ", жилы: ", _res_n(st), ")")
		await _boot(st2)
		fails += _diff("C второй слепок → карта", f2, _live_summary())
		var want: int = _corpse_n(st2)
		var got: int = GameManager.corpses.count()
		print("D тела: в слепке %d, на карте после загрузки %d — %s" % [want, got,
			"ПРОШЛО" if (want > 0 and absi(got - want) <= 5) else "НЕ ПРОШЛО"])
		if not (want > 0 and absi(got - want) <= 5):
			fails += 1
		var got_m := 0
		for bb2 in get_tree().get_nodes_in_group("player_buildings"):
			if bb2 is Mine and is_instance_valid(bb2):
				got_m = (bb2 as Mine).workers.size()
		var ok_m: bool = _mine_want > 0 and got_m == _mine_want
		print("E рабочие рудника игрока: было %d, после загрузки %d — %s" % [_mine_want, got_m, "ПРОШЛО" if ok_m else "НЕ ПРОШЛО"])
		if not ok_m:
			fails += 1
		var hud = main.get("hud")
		var hs: float = float(hud.get("_match_seconds")) if hud != null else -1.0
		var ok_h: bool = absf(hs - float((st2["meta"] as Dictionary).get("match_clock", 0.0))) < 5.0 and hs > 60.0
		print("F табло времени после загрузки %.0f с (в слепке %.0f) — %s" % [hs, float((st2["meta"] as Dictionary).get("match_clock", 0.0)), "ПРОШЛО" if ok_h else "НЕ ПРОШЛО"])
		if not ok_h:
			fails += 1
		await _shot1("bodies_after")
		# ── A/B ПО ТЕЛАМ НА ОДНОЙ СЦЕНЕ: с телами → без них → снова замер ──
		if _corpse_ab:
			await frames(240)
			await _fps("A: с телами")
			GameManager.corpses.wipe()
			await frames(30)
			await _fps("B: тела сняты")
		_report("после второй загрузки", st2)
	print("провалов: %d" % fails)
	print("=== qa_load_good: готово ===")
	get_tree().quit(0)

func _corpse_n(st: Dictionary) -> int:
	var c: Variant = st.get("corpses")
	if c is Dictionary:
		return int((c as Dictionary).get("n", 0))
	return 0

func _res_n(st: Dictionary) -> String:
	var rn: Dictionary = st.get("res_nodes", {})
	return "%d узлов / %d куч / %d исчезнувших" % [(rn.get("left", PackedFloat32Array()) as PackedFloat32Array).size(),
		(rn.get("mines", []) as Array).size(), (rn.get("gone", PackedFloat32Array()) as PackedFloat32Array).size() / 2]

func _report(tag: String, st: Dictionary) -> void:
	var pens: int = get_tree().get_nodes_in_group("sheep_pens").size()
	var idle := 0
	var workers := 0
	for un in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if is_instance_valid(un) and un is Worker and not (un as Unit).is_dead():
			workers += 1
			if int((un as Unit).state) == int(Unit.State.IDLE):
				idle += 1
	var in_mines := 0
	for grp in ["neutral_buildings", "enemy_buildings", "goblin_buildings", "player_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			if b is Mine and is_instance_valid(b):
				print("    рудник фракции %d: рабочих внутри %d" % [int((b as Mine).faction), (b as Mine).workers.size()])
				in_mines += (b as Mine).workers.size()
	var stumps := 0
	for n in ResourceNode.touched.values():
		if n != null and is_instance_valid(n) and (n as ResourceNode).remaining <= 0.0:
			stumps += 1
	print("[%s] загонов %d, рабочих игрока %d (без дела %d), тел на карте %d (в файле %d), пней %d, жилы в файле: %s" % [
		tag, pens, workers, idle, GameManager.corpses.count(), _corpse_n(st), stumps, _res_n(st)])

func _shoot(tag: String) -> void:
	var cam := main.get("_camera") as RTSCamera
	if _nofog and GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	# Центр армии игрока
	var sx := 0.0; var sz := 0.0; var n := 0
	for un in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if is_instance_valid(un) and not (un is Worker):
			sx += (un as Node3D).global_position.x; sz += (un as Node3D).global_position.z; n += 1
	var c := Vector3(sx / maxf(1.0, float(n)), 0.0, sz / maxf(1.0, float(n)))
	print("центр армии игрока ", c)
	cam.max_height = 400.0
	var k := 0
	for spec in [[c, 70.0], [c, 160.0], [Vector3(0, 0, 0), 300.0], [Vector3(-120, 0, 0), 300.0], [Vector3(120, 0, 0), 300.0], [Vector3(-20, 0, 20), 120.0], [Vector3(-20, 0, -40), 120.0]]:
		cam.jump_to(spec[0], spec[1])
		await frames(12)
		var path := "%s_%s_%d.png" % [_out, tag, k]
		get_viewport().get_texture().get_image().save_png(path)
		print("снимок: ", path)
		k += 1

func _fps(tag: String) -> void:
	var t0: int = Time.get_ticks_usec()
	var fr := 0
	while float(Time.get_ticks_usec() - t0) / 1e6 < _sec:
		await get_tree().process_frame
		fr += 1
	var dt: float = float(Time.get_ticks_usec() - t0) / 1e6
	print("[%s] кадров/с %.1f за %.1f с, бойцов %d, тел %d" % [tag, float(fr) / dt, dt,
		get_tree().get_nodes_in_group("all_units").size(), GameManager.corpses.count()])

func _shot1(tag: String) -> void:
	var cam := main.get("_camera") as RTSCamera
	if _nofog and GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	cam.max_height = 400.0
	cam.jump_to(Vector3(-108.0, 0.0, -57.0), 45.0)
	await frames(12)
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)
