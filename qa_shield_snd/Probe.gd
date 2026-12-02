extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «СТУК ЩИТА НА ФОНЕ» (партия .exe 01.12.2026, сейв ~6-й минуты)
## Грузит слот, включает AudioManager.sfx_trace и SEC секунд стены пишет, что
## РЕАЛЬНО прозвучало: категория, файл, кто рядом с точкой звука, дальность до
## слушателя. Измеритель, вердиктов нет.
##   <godot> --headless --path . res://qa_shield_snd/Probe.tscn -- nowait=1 slot=7 sec=60
## ═══════════════════════════════════════════════════════════════════════════
const _Save := preload("res://scripts/SaveLoadManager.gd")
var slot := 7
var sec := 60.0
var is_driver := false
var _started := false
var _wall0 := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_shield_snd/Probe.gd").new()
	drv.set("is_driver", true)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		return
	_started = true
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("sec="): sec = float(s.substr(4))
	_run()

func _who(at: Vector3) -> String:
	var best: Array = []
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.is_dead():
			continue
		var d: float = Vector2(un.position.x - at.x, un.position.z - at.z).length()
		if d < 3.0:
			best.append([d, "%s/f%d/st%d" % [un.stat_id, un.faction, int(un.state)]])
	best.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	var out: Array = []
	for b in best:
		if out.size() >= 2:
			break
		out.append(String(b[1]))
	return ",".join(out) if not out.is_empty() else "никого в 3 м"

func _run() -> void:
	for _i in range(120):
		await get_tree().physics_frame
	var lis: Node3D = AudioManager._listener_node()
	AudioManager.sfx_trace = true
	AudioManager.sfx_trace_counts.clear()
	AudioManager.sfx_play_trace.clear()
	var t0: int = Time.get_ticks_msec()
	var g0: float = Unit.game_sec
	var rows: Dictionary = {}
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().process_frame
		if AudioManager.sfx_play_trace.is_empty():
			continue
		var lp: Vector3 = lis.global_position if lis != null and is_instance_valid(lis) else Vector3.ZERO
		for e in AudioManager.sfx_play_trace:
			var key: String = "%s | %s" % [e[0], e[1]]
			var at: Vector3 = e[2]
			if not rows.has(key):
				rows[key] = {"n": 0, "who": {}, "dmin": INF, "dmax": 0.0}
			var r: Dictionary = rows[key]
			r["n"] += 1
			var d: float = lp.distance_to(at)
			r["dmin"] = minf(r["dmin"], d)
			r["dmax"] = maxf(r["dmax"], d)
			var w: String = _who(at)
			r["who"][w] = int(r["who"].get(w, 0)) + 1
		AudioManager.sfx_play_trace.clear()
	var gs: float = Unit.game_sec - g0
	print("\n═════ ЗОНД qa_shield_snd: слот %d, стена %.0f с, игровых %.0f с, живых %d, слушатель %s ═════" % [slot, sec, gs, GameManager._live_units.size(), str(lis.global_position) if lis != null else "нет"])
	var keys: Array = rows.keys()
	keys.sort_custom(func(a, b): return int(rows[a]["n"]) > int(rows[b]["n"]))
	for k in keys:
		var r: Dictionary = rows[k]
		var wl: Array = []
		var wk: Array = r["who"].keys()
		wk.sort_custom(func(a, b): return int(r["who"][a]) > int(r["who"][b]))
		for w in wk.slice(0, 4):
			wl.append("%s×%d" % [w, int(r["who"][w])])
		print("  %-60s %4d раз (%.1f/с), до слушателя %.0f-%.0f м | %s" % [k, int(r["n"]), float(r["n"]) / maxf(gs, 0.1), r["dmin"], r["dmax"], "; ".join(wl)])
	print("  вызовов play_3d по категориям (до фильтров): ", AudioManager.sfx_trace_counts)
	print("═════ КОНЕЦ ═════")
	get_tree().quit()
