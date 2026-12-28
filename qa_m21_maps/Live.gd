extends "res://qa_lib/Base.gd"
## ЖИВАЯ ПАРТИЯ НА КАРТЕ КРЕПОСТИ + КРУГОВОЙ РЕЙС СЕЙВА (ТЗ 22.12.2026)
##   -- "map=Main 2" sec=420 speed=6 — мир живой (ИИ, орда), перемирие снято;
##   в середине — слепок, в конце — новая сцена из него.
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _SL := preload("res://scripts/SaveLoadManager.gd")
func _init() -> void:
	STAND = "qa_m21_maps/Live"

func _cit():
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if is_instance_valid(b) and String(b.building_id) == "citadel" and main.is_ancestor_of(b): return b
	return null

func _sum() -> String:
	var n := [0, 0, 0]
	var moving := [0, 0, 0]
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or u.is_dead() or int(u.faction) > 2: continue
		n[u.faction] += 1
		if u.state == Unit.State.MOVING: moving[u.faction] += 1
	return "живых %s, идут %s" % [n, moving]

func _run() -> void:
	var nm := "Main 2"; var sec := 420.0; var sp := 6.0
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("map="): nm = String(a).substr(4)
		elif String(a).begins_with("sec="): sec = float(String(a).substr(4))
		elif String(a).begins_with("speed="): sp = float(String(a).substr(6))
	_CMap.selected = _CMap.load_file(nm)
	Engine.max_fps = 0
	GameManager.truce_override = 0
	keep_world = true
	await _boot()
	var ct = _cit()
	verdict("A1 цитадель под ордой", ct != null and int(ct.faction) == 2, "")
	Engine.time_scale = sp
	Engine.max_physics_steps_per_frame = 8
	for k in range(4):
		await gsec(sec / 4.0)
		print("  t=%.0f %s, цитадель: %d" % [Unit.game_sec, _sum(), ct.faction])
	Engine.time_scale = 1.0
	var outside := 0
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and not u.is_dead() and not u.garrisoned \
				and not GameManager.is_passable(u.global_position.x, u.global_position.z): outside += 1
	verdict("A2 в стенах и скалах никто не застрял", outside <= 6, "в непроходимом %d" % outside)
	GameManager.fort_seals = {0: 3}
	var fac: int = int(ct.faction)
	_SL.SAVE_DIR = "user://qa_saves/"
	DirAccess.make_dir_recursive_absolute("user://qa_saves")
	var err: String = String(_SL.save_game(main, 91, "qa_m21"))
	verdict("B1 сейв записан", err == "", err)
	var st: Dictionary = _SL.load_state(91)
	var props: int = _CMap.objects_of(_CMap.data, "prop").size()
	main.queue_free()
	await frames(4)
	verdict("B2 стены снесены вместе с партией", not GameManager.fort_solid and GameManager.army.obstacle_count() == 0, "кругов-записей %d" % GameManager.army.obstacle_count())
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	var c2 = _cit()
	verdict("B3 карта та же: предметы, стены", _CMap.on and _CMap.objects_of(_CMap.data, "prop").size() == props and GameManager.fort_solid, "%d" % props)
	verdict("B4 цитадель вернулась с хозяином", c2 != null and int(c2.faction) == fac, "сторона %s" % (str(c2.faction) if c2 != null else "нет"))
	verdict("B5 печати вернулись", GameManager.fort_seal_count(0) >= 3, "%d" % GameManager.fort_seal_count(0))
	_finish()
