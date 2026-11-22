extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ДОЛГАЯ ПАРТИЯ → СЕЙВ → ЗАГРУЗКА» (ТЗ 16.11.2026, пятое письмо)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: полтора часа игры — 40-60 к/с, сохранил, загрузил — 120.
## Зонд поднимает сейв владельца, СТАРИТ партию (все ИИ живые, ускорение),
## затем в одном процессе:
##   1) окно замера «состаренная» (секции кадра, подсистемы sys_meter);
##   2) A/B на месте: тела сняты / возвращены (слепок тел);
##   3) опись ВСЕХ контейнеров скриптов дерева, узлов с _process, мониторов;
##   4) слепок → новая сцена Main из слепка → то же окно и та же опись;
##   5) разность описей: что схлопнулось при загрузке.
## V-Sync выключен, потолка кадров нет. Вердиктов нет.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_load_good/Leak.tscn -- bg=1 [file=<.tts>] [age=15] [speed=3] [win=8]

const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var _file := "user://save_1.tts"
var _age_min := 15.0
var _speed := 3.0
var _win := 8.0
var main = null
var _vp_rid: RID

var _t_phys0: int = 0
var _t_proc0: int = 0
var _t_proc1: int = 0
var _t_prev_proc0: int = 0
var _acc := {}
var _frames := 0
var _deltas: PackedFloat32Array = PackedFloat32Array()
var _measuring := false

class _Edge extends Node:
	var probe = null
	var last := false
	func _process(_d: float) -> void:
		if probe != null:
			probe._edge_proc(last)
	func _physics_process(_d: float) -> void:
		if probe != null and not last:
			probe._edge_phys()

func _edge_phys() -> void:
	if _t_phys0 == 0:
		_t_phys0 = Time.get_ticks_usec()

func _add(k: String, v: int) -> void:
	_acc[k] = int(_acc.get(k, 0)) + v

func _edge_proc(is_last: bool) -> void:
	var now: int = Time.get_ticks_usec()
	if is_last:
		_t_proc1 = now
		if _measuring:
			_add("proc", now - _t_proc0)
		return
	_t_proc0 = now
	if _measuring and _t_prev_proc0 > 0:
		var start_next: int = _t_phys0 if _t_phys0 > 0 else now
		_add("frame", now - _t_prev_proc0)
		_add("phys", (now - _t_phys0) if _t_phys0 > 0 else 0)
		_add("post", start_next - _t_proc1)
		_add("rcpu", int(1000.0 * (RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid)
			+ RenderingServer.get_frame_setup_time_cpu())))
		_add("rgpu", int(1000.0 * RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)))
		_add("draws", int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		_add("prims", int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000)
		_add("objs", int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
		_deltas.append(float(now - _t_prev_proc0) * 0.001)
		_frames += 1
	_t_prev_proc0 = now
	_t_phys0 = 0

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d as Dictionary if typeof(d) == TYPE_DICTIONARY else {}

func _boot(st: Dictionary) -> void:
	if main != null and is_instance_valid(main):
		main.get_parent().remove_child(main)
		main.queue_free()
		await frames(5)
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st.duplicate(true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(30)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)

func _activity() -> String:
	var mv := 0; var at := 0; var idle := 0; var n := 0
	for u in GameManager._live_units:
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.is_dead():
			continue
		n += 1
		if uu.state == Unit.State.MOVING: mv += 1
		elif uu.state == Unit.State.ATTACKING: at += 1
		else: idle += 1
	return "бойцов %d (идут %d, бьются %d, прочие %d), отрядов %d, тел %d, obj %d, node %d, res %d" % [
		n, mv, at, idle, GameManager.squads.size(), GameManager.corpses.count(),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))]

func _window(tag: String) -> Dictionary:
	await frames(30)
	_Opt.tick_reset()
	_Opt.vis_reset()
	_Opt.sys_reset()
	_acc = {}
	_frames = 0
	_deltas = PackedFloat32Array()
	_measuring = true
	var t0 := Time.get_ticks_usec()
	while (Time.get_ticks_usec() - t0) < int(_win * 1e6):
		await get_tree().process_frame
	_measuring = false
	var n: float = maxf(1.0, float(_frames))
	var r := {}
	for k in _acc:
		r[k] = float(_acc[k]) / n / (1.0 if k in ["draws", "prims", "objs"] else 1000.0)
	for k in ["frame", "phys", "proc", "post", "rcpu", "rgpu", "draws", "prims", "objs"]:
		if not r.has(k): r[k] = 0.0
	var srt: Array = Array(_deltas)
	srt.sort()
	var med: float = float(srt[srt.size() / 2]) if not srt.is_empty() else 0.0
	var p95: float = float(srt[int(float(srt.size() - 1) * 0.95)]) if not srt.is_empty() else 0.0
	r["med"] = med
	var sl := ""
	for row in _Opt.sys_report():
		var ms: float = float(row[1]) / 1000.0 / n
		r["sys_" + String(row[0])] = ms
		if ms >= 0.08:
			sl += " %s %.2f" % [String(row[0]), ms]
	print("%s\n    к/с %.1f | кадр %.2f мс (медиана %.2f, p95 %.1f) = phys %.2f [тик армии %.2f] + proc %.2f [визуал %.2f] + post %.2f [рендер CPU %.2f, GPU %.2f] | вызовов %.0f, объектов %.0f, треуг. %.0fk" % [
		tag, 1000.0 / maxf(0.001, float(r["frame"])), r["frame"], med, p95, r["phys"], _Opt.tick_ms(),
		r["proc"], _Opt.vis_ms(), r["post"], r["rcpu"], r["rgpu"], r["draws"], r["objs"], r["prims"]])
	print("    " + _activity())
	print("    подсистемы:" + sl)
	return r

## ── ОПИСЬ ───────────────────────────────────────────────────────────────────
func _size_of(v: Variant) -> int:
	match typeof(v):
		TYPE_ARRAY: return (v as Array).size()
		TYPE_DICTIONARY: return (v as Dictionary).size()
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, \
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, \
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			return v.size()
	return -1

func _census() -> Dictionary:
	var out := {}
	var stack: Array = [get_tree().root]
	var total := 0; var proc := 0; var phys := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(true):
			stack.append(c)
		total += 1
		var sc: Script = n.get_script()
		var nm: String = sc.resource_path.get_file() if sc != null else n.get_class()
		out["узлов: " + nm] = int(out.get("узлов: " + nm, 0)) + 1
		if n.is_processing():
			proc += 1
			out["_process: " + nm] = int(out.get("_process: " + nm, 0)) + 1
		if n.is_physics_processing():
			phys += 1
			out["_physics: " + nm] = int(out.get("_physics: " + nm, 0)) + 1
		if sc == null or n == self:
			continue
		var s: Script = sc
		while s != null:
			for p in s.get_script_property_list():
				var pn: String = String(p["name"])
				var sz: int = _size_of(n.get(pn))
				if sz > 0:
					var key: String = "%s.%s" % [nm, pn]
					out[key] = int(out.get(key, 0)) + sz
			s = s.get_base_script()
	out["ВСЕГО узлов"] = total
	out["ВСЕГО с _process"] = proc
	out["ВСЕГО с _physics_process"] = phys
	for pair in [["OBJECT_COUNT", Performance.OBJECT_COUNT], ["OBJECT_NODE_COUNT", Performance.OBJECT_NODE_COUNT],
			["OBJECT_ORPHAN", Performance.OBJECT_ORPHAN_NODE_COUNT], ["OBJECT_RESOURCE", Performance.OBJECT_RESOURCE_COUNT],
			["MEMORY_STATIC_MB", Performance.MEMORY_STATIC], ["RENDER_VIDEO_MEM_MB", Performance.RENDER_VIDEO_MEM_USED],
			["RENDER_TEXTURE_MEM_MB", Performance.RENDER_TEXTURE_MEM_USED], ["RENDER_BUFFER_MEM_MB", Performance.RENDER_BUFFER_MEM_USED]]:
		var v: float = Performance.get_monitor(pair[1])
		out["монитор " + String(pair[0])] = int(v / 1048576.0) if String(pair[0]).ends_with("_MB") else int(v)
	if GameManager.army != null:
		out["ядро: строк (Top)"] = int(GameManager.army.top()) if GameManager.army.has_method("top") else -1
	out["tweens"] = get_tree().get_processed_tweens().size()
	return out

func _diff(a: Dictionary, b: Dictionary) -> void:
	var rows: Array = []
	var keys := {}
	for k in a: keys[k] = true
	for k in b: keys[k] = true
	for k in keys:
		var x: int = int(a.get(k, 0)); var y: int = int(b.get(k, 0))
		var d: int = x - y
		if absi(d) < 40:
			continue
		var ratio: float = float(maxi(x, 1)) / float(maxi(y, 1))
		if ratio < 1.3 and ratio > 0.77:
			continue
		rows.append([d, k, x, y])
	rows.sort_custom(func(p, q): return absi(int(p[0])) > absi(int(q[0])))
	print("\n═════ РАЗНОСТЬ ОПИСЕЙ: до сейва → после загрузки (|Δ| ≥ 40 и ≥ 30 %%), строк %d ═════" % rows.size())
	for i in range(mini(rows.size(), 70)):
		var r: Array = rows[i]
		print("  %-58s %9d → %9d  (%+d)" % [String(r[1]), int(r[2]), int(r[3]), -int(r[0])])
	print("  мониторы и итоги:")
	for k in a:
		if String(k).begins_with("монитор") or String(k).begins_with("ВСЕГО") or String(k) == "tweens" or String(k).begins_with("ядро"):
			print("    %-40s %9d → %9d" % [String(k), int(a[k]), int(b.get(k, 0))])

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="): _file = s.substr(5)
		elif s.begins_with("age="): _age_min = float(s.substr(4))
		elif s.begins_with("speed="): _speed = float(s.substr(6))
		elif s.begins_with("win="): _win = float(s.substr(4))
	var dog := Timer.new()
	dog.wait_time = 3000.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	get_tree().root.content_scale_size = Vector2i(1920, 1080)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var first := _Edge.new()
	first.probe = self
	first.process_priority = -1000000
	first.process_physics_priority = -1000000
	add_child(first)
	var last := _Edge.new()
	last.probe = self
	last.last = true
	last.process_priority = 1000000
	add_child(last)
	_Opt.sys_meter = true
	_Opt.tick_meter = true
	_Opt.vis_meter = true
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	await _boot(st)
	var cam := main.get("_camera") as RTSCamera
	print("V-Sync %d, max_fps %d; старим партию %.0f игровых минут на ×%.0f" % [
		DisplayServer.window_get_vsync_mode(), Engine.max_fps, _age_min, _speed])
	await _window("═════ 0. СРАЗУ ПОСЛЕ ЗАГРУЗКИ СЕЙВА ВЛАДЕЛЬЦА ═════")
	# ── Старение ────────────────────────────────────────────────────────────
	Engine.time_scale = _speed
	var g0: float = Unit.game_sec
	var next_note: float = g0 + 120.0
	while Unit.game_sec - g0 < _age_min * 60.0:
		await get_tree().process_frame
		if Unit.game_sec >= next_note:
			next_note += 120.0
			print("  +%4.0f с: к/с %3.0f | %s" % [Unit.game_sec - g0, Engine.get_frames_per_second(), _activity()])
	Engine.time_scale = 1.0
	await frames(120)
	# Камера — туда, где тел гуще всего (как у игрока, который смотрит на бой)
	var cap0: Dictionary = GameManager.corpses.capture()
	var n0: int = int(cap0.get("n", 0))
	if n0 > 0 and cam != null:
		var pp: PackedFloat32Array = cap0["pos"]
		var xs: Array = []; var zs: Array = []
		for i in range(n0):
			xs.append(pp[i * 3]); zs.append(pp[i * 3 + 2])
		xs.sort(); zs.sort()
		cam.jump_to(Vector3(float(xs[n0 / 2]), 0.0, float(zs[n0 / 2])), 60.0)
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var a1: Dictionary = await _window("═════ 1. СОСТАРЕННАЯ ПАРТИЯ (до сейва) ═════")
	# ── A/B на месте: тела ──────────────────────────────────────────────────
	var caps: Dictionary = GameManager.corpses.capture()
	GameManager.corpses.wipe()
	await _window("═════ 1б. та же партия, ТЕЛА СНЯТЫ ═════")
	GameManager.corpses.restore(caps, main.world_root())
	await _window("═════ 1в. та же партия, тела ВОЗВРАЩЕНЫ из слепка ═════")
	var c1: Dictionary = _census()
	# ── Сейв → загрузка ─────────────────────────────────────────────────────
	var t0 := Time.get_ticks_msec()
	var st2: Dictionary = _Save.capture(main)
	print("\nслепок снят за %d мс; загрузка…" % (Time.get_ticks_msec() - t0))
	await _boot(st2)
	cam = main.get("_camera") as RTSCamera
	if cam != null:
		cam.global_position = cam_pos
	await frames(60)
	var a2: Dictionary = await _window("═════ 2. СРАЗУ ПОСЛЕ ЗАГРУЗКИ ЭТОГО СЛЕПКА ═════")
	var c2: Dictionary = _census()
	_diff(c1, c2)
	print("\n═════ ИТОГ: кадр %.2f → %.2f мс (%.0f → %.0f к/с); phys %.2f → %.2f, proc %.2f → %.2f, post %.2f → %.2f ═════" % [
		a1["frame"], a2["frame"], 1000.0 / float(a1["frame"]), 1000.0 / float(a2["frame"]),
		a1["phys"], a2["phys"], a1["proc"], a2["proc"], a1["post"], a2["post"]])
	var keys := {}
	for k in a1:
		if String(k).begins_with("sys_"): keys[k] = true
	for k in a2:
		if String(k).begins_with("sys_"): keys[k] = true
	var rows: Array = []
	for k in keys:
		rows.append([float(a1.get(k, 0.0)) - float(a2.get(k, 0.0)), k])
	rows.sort_custom(func(p, q): return absf(float(p[0])) > absf(float(q[0])))
	for i in range(mini(rows.size(), 14)):
		var k2: String = String(rows[i][1])
		print("  %-34s %.3f → %.3f мс/кадр" % [k2.substr(4), float(a1.get(k2, 0.0)), float(a2.get(k2, 0.0))])
	await _window("═════ 3. через минуту после загрузки ═════")
	print("=== qa_load_good/Leak: готово ===")
	get_tree().quit(0)
