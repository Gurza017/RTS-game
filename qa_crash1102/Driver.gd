extends Node
## Водитель зонда qa_crash1102: живёт в корне дерева, сцены меняются под ним
var save_path := ""
var run_sec := 40.0
var cycles := 3
var out_path := ""
var mode := "restart"
var _log: FileAccess = null

func _note(line: String) -> void:
	var s := "[%7.1f с] %s" % [Time.get_ticks_msec() / 1000.0, line]
	print(s)
	if _log != null:
		_log.store_line(s)
		_log.flush()

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if out_path != "":
		_log = FileAccess.open(out_path, FileAccess.WRITE)
	call_deferred("_go")

func _wait_main() -> Node:
	for _i in range(20000):
		await get_tree().process_frame
		var m := get_tree().current_scene
		if m != null and m.has_method("is_playing") and bool(m.call("is_playing")):
			return m
	return null

func _state(tag: String) -> void:
	_note("%s: часы %.0f (game_sec %.0f), бойцов %d, отрядов %d, тел %d, память %.0f МБ, объектов %d, узлов %d, сирот %d" % [
		tag, float(get_tree().current_scene.call("game_clock")) if get_tree().current_scene != null and get_tree().current_scene.has_method("game_clock") else -1.0,
		Unit.game_sec, GameManager._live_units.size(), GameManager.squads.size(),
		GameManager.corpses.count() if GameManager.corpses != null else -1,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])

func _play(sec: float, tag: String) -> void:
	var t0 := Time.get_ticks_msec()
	var next := 5.0
	while (Time.get_ticks_msec() - t0) / 1000.0 < sec:
		await get_tree().physics_frame
		var el := (Time.get_ticks_msec() - t0) / 1000.0
		if el >= next:
			_state("%s +%.0f с" % [tag, el])
			next += 5.0 if el < 20.0 else 10.0

func _go() -> void:
	var st := _read(save_path)
	if st.is_empty():
		_note("слепка нет: " + save_path)
		get_tree().quit()
		return
	_Opt.squad_probes = true
	_note("слепок %s, режим %s" % [save_path, mode])
	GameManager.pending_load = st
	get_tree().change_scene_to_file("res://scenes/Main.tscn")
	var m: Node = await _wait_main()
	_state("загружен")
	await _play(run_sec, "партия 0")
	for c in range(cycles):
		m = get_tree().current_scene
		_note("=== цикл %d: %s ===" % [c + 1, mode])
		if mode == "load":
			GameManager.pending_load = st
			get_tree().paused = false
			get_tree().change_scene_to_file("res://scenes/Main.tscn")
		elif mode == "menu":
			m.call("quit_to_menu")
			for _i in range(30):
				await get_tree().process_frame
			GameManager.pending_load = {}
			get_tree().change_scene_to_file("res://scenes/Main.tscn")
		else:
			m.call("restart_game")
		m = await _wait_main()
		_state("цикл %d старт" % (c + 1))
		await _play(run_sec, "цикл %d" % (c + 1))
	_note("=== ДОШЁЛ ДО КОНЦА БЕЗ ВЫЛЕТА ===")
	get_tree().quit()

const _Opt := preload("res://scripts/perf_config.gd")
