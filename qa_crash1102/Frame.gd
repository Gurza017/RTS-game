extends Node
## ЗОНД КАДРА 30-Й МИНУТЫ (ТЗ 02.11.2026): слепок (автосейв 30:00 — красные,
## орда и игрок в одной каше), камера над самым густым боем, окно. Раз в
## окно win= с: FPS, тик армии (tick_meter), визуальный тик (vis_meter),
## отрисовка CPU/GPU вьюпорта (честный замер движка), вызовы отрисовки, тела.
## Затем A/B блоками: ручки ab=имя:значение по очереди «база / правка / база».
## Вердиктов нет.
##   godot --path . res://qa_crash1102/Frame.tscn -- save=<путь> warm=20 win=5 wins=6 out=<путь> [ab=имя:0,имя2:0]
const _Opt := preload("res://scripts/perf_config.gd")
var main: Node
var _save := "user://autosave.tts"
var _warm := 20.0
var _win := 5.0
var _wins := 6
var _out := ""
var _ab: Array = []
var _log: FileAccess = null
var _vp_rid: RID

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("save="): _save = s.substr(5)
		elif s.begins_with("warm="): _warm = float(s.substr(5))
		elif s.begins_with("win="): _win = float(s.substr(4))
		elif s.begins_with("wins="): _wins = int(s.substr(5))
		elif s.begins_with("out="): _out = s.substr(4)
		elif s.begins_with("ab="):
			for kv in s.substr(3).split(","):
				_ab.append(String(kv))
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	call_deferred("_run")

func _note(line: String) -> void:
	print(line)
	if _log != null:
		_log.store_line(line)
		_log.flush()

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _hot_spot() -> Vector3:
	var xs: Array = []
	var zs: Array = []
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and (u as Unit).state == Unit.State.ATTACKING:
			xs.append((u as Unit).global_position.x)
			zs.append((u as Unit).global_position.z)
	if xs.is_empty():
		return Vector3.INF
	xs.sort(); zs.sort()
	return Vector3(xs[xs.size() / 2], 0.0, zs[zs.size() / 2])

func _window(tag: String) -> Dictionary:
	_Opt.tick_reset()
	_Opt.vis_reset()
	var t0 := Time.get_ticks_usec()
	var frames := 0
	var cpu := 0.0
	var gpu := 0.0
	var draws := 0.0
	var proc := 0.0
	while (Time.get_ticks_usec() - t0) < int(_win * 1e6):
		await get_tree().process_frame
		frames += 1
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var wall: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var r := {"fps": frames * 1000.0 / wall, "frame": wall / frames, "tick": _Opt.tick_ms(),
		"vis": _Opt.vis_ms(), "rcpu": cpu / frames, "rgpu": gpu / frames, "draws": draws / frames,
		"proc": proc / frames}
	_note("%s: FPS %.1f, кадр %.2f мс | тик армии %.2f, визуал %.2f | отрисовка CPU %.2f GPU %.2f, вызовов %.0f | _process %.2f | бойцов %d, тел %d" % [
		tag, r["fps"], r["frame"], r["tick"], r["vis"], r["rcpu"], r["rgpu"], r["draws"], r["proc"],
		GameManager._live_units.size(), GameManager.corpses.count() if GameManager.corpses != null else -1])
	return r

func _set_knob(kv: String) -> String:
	var p: PackedStringArray = kv.split(":")
	var name: String = p[0]
	var old: Variant = _Opt.get(name)
	var v: Variant = p[1]
	if typeof(old) == TYPE_BOOL:
		v = p[1] == "1" or p[1] == "true"
	elif typeof(old) == TYPE_INT:
		v = int(p[1])
	elif typeof(old) == TYPE_FLOAT:
		v = float(p[1])
	_Opt.set(name, v)
	return "%s:%s" % [name, str(old)]

func _run() -> void:
	if _out != "":
		_log = FileAccess.open(_out, FileAccess.WRITE)
	var st := _read(_save)
	if st.is_empty():
		_note("слепка нет")
		get_tree().quit()
		return
	_Opt.tick_meter = true
	_Opt.vis_meter = true
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(60):
		await get_tree().physics_frame
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(_warm * 1000.0):
		await get_tree().process_frame
	var hs: Vector3 = _hot_spot()
	var cam = main.get("_camera")
	if hs.x != INF and cam != null:
		cam.jump_to(hs)
		_note("камера над боем (%.0f, %.0f)" % [hs.x, hs.z])
	for _i in range(30):
		await get_tree().process_frame
	for i in range(_wins):
		await _window("окно %d" % (i + 1))
	for kv in _ab:
		for rnd in range(2):
			var b: Dictionary = await _window("A/B %s раунд %d — база" % [kv, rnd + 1])
			var back: String = _set_knob(kv)
			var e: Dictionary = await _window("A/B %s раунд %d — правка" % [kv, rnd + 1])
			_set_knob(back)
			_note("   Δ кадра %.2f мс, Δ FPS %+.1f" % [float(e["frame"]) - float(b["frame"]), float(e["fps"]) - float(b["fps"])])
	_note("=== КОНЕЦ ===")
	get_tree().quit()
