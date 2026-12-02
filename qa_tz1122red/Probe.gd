extends Node

## ЗОНД qa_tz1122red/Probe — красные и орда на сейве владельца (ТЗ 22.11.2026).
## Грузит .tts НАПРЯМУЮ (file=<путь>), всё живое. Каждые win игровых секунд —
## по отрядам красных (не рабочие) и орды: род, состояние штаба, [A], охрана,
## ближайший чужой, путь центра, приказы по источникам; по рабочим красных —
## длина ходки «жила → точка сдачи» и склады. Вердиктов нет.
##   <godot> --headless --path . res://qa_tz1122red/Probe.tscn -- file=<.tts> [sec=180] [win=30] [speed=2]
const _Opt := preload("res://scripts/perf_config.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const E := Constants.FACTION_ENEMY
const G := Constants.FACTION_GOBLIN

var main = null
var _file := ""
var _sec := 180.0
var _win := 30.0
var _speed := 2.0
var _t0 := 0.0
var _next := 0.0
var _started := false
var _path: Dictionary = {}
var _lastc: Dictionary = {}
var _retreat_n: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="): _file = s.substr(5)
		elif s.begins_with("sec="): _sec = float(s.substr(4))
		elif s.begins_with("win="): _win = float(s.substr(4))
		elif s.begins_with("speed="): _speed = float(s.substr(6))
	var dog := Timer.new()
	dog.wait_time = 1500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit())
	add_child(dog)
	dog.start()
	call_deferred("_boot")

func _boot() -> void:
	var f := FileAccess.open(_file, FileAccess.READ)
	if f == null:
		print("ЗОНД: файл не читается ", _file)
		get_tree().quit(1)
		return
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	var st: Dictionary = d
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(20):
		await get_tree().physics_frame
	Engine.time_scale = _speed
	Engine.physics_ticks_per_second = int(60.0 * _speed)
	Engine.max_physics_steps_per_frame = int(8.0 * _speed)
	_Opt.cmd_meter = true
	_Opt.cmd_reset()
	print("ЗОНД qa_tz1122red/Probe: %s, часы %.0f с" % [_file.get_file(), float(main._match_clock)])
	_t0 = Unit.game_sec
	_next = _t0 + _win
	_started = true
	_report(true)

func _physics_process(_d: float) -> void:
	if not _started or Engine.get_physics_frames() % 15 != 0:
		return
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var fac: int = int(sq.get("faction", -1))
		if fac != E and fac != G:
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		if c == Vector2.INF:
			continue
		var lc: Variant = _lastc.get(sid)
		if lc != null:
			_path[sid] = float(_path.get(sid, 0.0)) + (c - (lc as Vector2)).length()
		_lastc[sid] = c
		var rn := 0
		for m in (sq["members"] as Array):
			if is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).retreating:
				rn += 1
		if rn > 0:
			_retreat_n[sid] = int(_retreat_n.get(sid, 0)) + 1

func _process(_d: float) -> void:
	if not _started:
		return
	if Unit.game_sec >= _next:
		_next = Unit.game_sec + _win
		_report(false)
	if Unit.game_sec - _t0 >= _sec:
		print("ИТОГ зонда qa_tz1122red/Probe")
		get_tree().quit()

func _nearest_foe_d(fac: int, c: Vector2) -> float:
	var best := INF
	for f in Constants.other_factions(fac):
		var u = GameManager.army.nearest_of_side(c.x, c.y, int(f), 200.0)
		if u != null and is_instance_valid(u):
			var p: Vector3 = (u as Node3D).global_position
			best = minf(best, Vector2(p.x - c.x, p.z - c.y).length())
	return best

func _report(first: bool) -> void:
	var sc = main.selection_manager.squad_commander() if main.selection_manager != null else null
	var ea = main.enemy_ai
	var gai = main.goblin_ai
	var rows: Array = _Opt.cmd_sid_report()
	var by_sid: Dictionary = {}
	for r in rows:
		var k: int = int(r[1])
		if not by_sid.has(k):
			by_sid[k] = []
		(by_sid[k] as Array).append("%s=%d" % [String(r[0]), int(r[2])])
	print("── окно t=%.0f (%s) ──" % [Unit.game_sec - _t0, "старт" if first else "%.0f с" % _win])
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var fac: int = int(sq.get("faction", -1))
		if fac != E and fac != G:
			continue
		var tp: String = String(sq.get("type", "?"))
		if tp == "worker":
			continue
		var n := 0
		var idle := 0
		var mov := 0
		var atk := 0
		var tgt_far := 0
		for m in (sq["members"] as Array):
			if not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var u := m as Unit
			n += 1
			match u.state:
				Unit.State.IDLE: idle += 1
				Unit.State.MOVING: mov += 1
				Unit.State.ATTACKING: atk += 1
			var t = u.attack_target
			if t != null and is_instance_valid(t) and u.global_position.distance_to((t as Node3D).global_position) > 25.0:
				tgt_far += 1
		if n == 0:
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		var hq_st := "-"
		if fac == E and ea != null and ea.hq != null:
			var e: Variant = ea.hq.state.get(int(sid))
			if e != null:
				hq_st = ["сбор", "марш", "держ"][int((e as Dictionary)["st"])] + ":" + str(int((e as Dictionary)["obj"]))
		var am: bool = sc != null and bool(sc.is_attack_moving(int(sid)))
		var amd := ""
		if am:
			var dd: Vector3 = sc.attack_move_dest(int(sid))
			amd = " →(%.0f,%.0f)" % [dd.x, dd.z]
		if am:
			var dd3: Vector3 = sc.attack_move_dest(int(sid))
			var pmax := 0.0
			var pin := 0
			for m3 in (sq["members"] as Array):
				if is_instance_valid(m3) and not (m3 as Unit).is_dead():
					var pp3: Vector3 = (m3 as Unit).post_pos
					pmax = maxf(pmax, Vector2(pp3.x - dd3.x, pp3.z - dd3.z).length())
					if not GameManager.is_passable(pp3.x, pp3.z):
						pin += 1
			amd += " пост-макс %.1f м, непрох. постов %d, точка прох. %s, sq_slots %d" % [pmax, pin,
				str(GameManager.is_passable(dd3.x, dd3.z)), ((sq.get("slots", []) as Array).size())]
		var hg: bool = GameManager.squad_is_home_guard(int(sid))
		var foe: float = _nearest_foe_d(fac, c)
		print("  %s отр %d %s n=%d i/m/a=%d/%d/%d цель>25м %d | у (%.0f,%.0f) путь %.0f м | штаб %s [A]%s%s охр %s | чужой %.0f м | отход-замеров %d | приказы %s" % [
			"КР" if fac == E else "ОР", int(sid), tp, n, idle, mov, atk, tgt_far, c.x, c.y,
			float(_path.get(sid, 0.0)), hq_st, "да" if am else "нет", amd, "да" if hg else "нет",
			foe, int(_retreat_n.get(sid, 0)), ",".join(by_sid.get(int(sid), []))])
	# Рабочие красных: ходки
	var nwk := 0
	var far := 0
	var dsum := 0.0
	for n2 in get_tree().get_nodes_in_group(Constants.unit_group(E)):
		if not is_instance_valid(n2) or not (n2 is Worker) or (n2 as Worker).is_dead():
			continue
		var w := n2 as Worker
		var gt = w.gather_target
		if gt == null or not is_instance_valid(gt):
			continue
		var gp: Vector3 = (gt as Node3D).global_position
		var dp = GameManager.get_nearest_dropoff(E, gp)
		if dp == null:
			continue
		var dd2: float = (dp as Node3D).global_position.distance_to(gp)
		nwk += 1
		dsum += dd2
		if dd2 > 28.0:
			far += 1
	var stores := 0
	for b in get_tree().get_nodes_in_group("enemy_buildings"):
		if is_instance_valid(b) and b is Building and String((b as Building).building_id) == "storehouse":
			stores += 1
	print("  РАБОЧИЕ КР: собирают %d, ходка ср %.1f м, дальше 28 м %d; складов %d, точек сдачи %d; эко stores_started %d" % [
		nwk, dsum / maxf(float(nwk), 1.0), far, stores, (GameManager.dropoffs.get(E, []) as Array).size(),
		int(ea.eco.stores_started) if ea != null else -1])
	_Opt.cmd_reset()
	_path.clear()
	_retreat_n.clear()
