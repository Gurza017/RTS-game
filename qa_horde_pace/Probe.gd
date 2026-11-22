extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД ТЕМПА ОРДЫ (ТЗ 20.11.2026, п. 1 — «гоблины идут одной кучей»)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main со всеми ИИ; часы партии, вожака и расписания рейдов
## ПЕРЕВЕДЕНЫ на from= минуту (по умолчанию 58: ступень «после часа» — штурмы
## 60:00 и 75:00, рейды, волны вожака). У игрока — крепость (чинится раз в
## такт: партия не кончается) и заслон из DEF отрядов у базы, павшие отряды
## заслона возрождаются раз в минуту — орде есть с кем драться, как в партии.
## Раз в игровую минуту: гоблинов на карте, в волнах вожака, волн в поле,
## запусков, сроков расписания (рейды/штурмы), придержаний, в атаке, тикающих.
## В конце — средние и пики. Вердиктов нет (измеритель); A/B — ручкой:
##   godot --headless --path . res://qa_horde_pace/Probe.tscn -- from=58 minutes=30
##     [speed=4] [def=14] [knob=horde_pacing:false knob=horde_home_plain:false]

const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var FROM_MIN := 58.0
var MINUTES := 30.0
var SPEED := 4
var DEF := 14

var main = null
var _done := false
var _ready_ok := false
var _last_min := -1
var _castle: Building = null
var _def: Array = []            # [{sid, uid, at}]
var _rows: Array = []           # [мин, орда, поле, волн, в атаке, всего]
var _retreats0 := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("from="): FROM_MIN = float(s.substr(5))
		elif s.begins_with("minutes="): MINUTES = float(s.substr(8))
		elif s.begins_with("speed="): SPEED = int(s.substr(6))
		elif s.begins_with("def="): DEF = int(s.substr(4))
	call_deferred("_run")

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if is_instance_valid(b) and b is Castle:
			_castle = b
	if _castle == null:
		main._clear_area_of_resources(base, 9.0)
		main._clear_trees(base, 9.0)
		_castle = load("res://scripts/Castle.gd").new()
		_castle.faction = F
		main.world_add(_castle)
		_castle.global_position = Vector3(base.x, GameManager.get_terrain_height(base.x, base.z), base.z)
	# Часы — на FROM_MIN
	var t0: float = FROM_MIN * 60.0
	main._match_clock = t0
	var gai = main.goblin_ai
	gai.clock = t0
	var ev = main.assault_event
	if ev != null and is_instance_valid(ev):
		ev.set_clock(t0)
		var sched: Array = ev.schedule()
		var i := 0
		while i < sched.size() and float(sched[i]["t"]) < t0:
			i += 1
		ev._next_i = i
	# Заслон у базы: к деревне орды
	var gv: Vector3 = gai.village
	var fwd := Vector3(gv.x - base.x, 0.0, gv.z - base.z).normalized()
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	for k in range(DEF):
		var uid: String = "archer" if k % 4 == 3 else "spearman"
		var row: int = 1 if uid == "archer" else 0
		var at: Vector3 = base + fwd * (26.0 - 9.0 * float(row)) + side * ((float(k) - float(DEF - 1) * 0.5) * 9.0)
		at = GameManager.land_target(at)
		main._clear_trees(at, 6.0)
		_def.append({"sid": _squad(uid, at, fwd), "uid": uid, "at": at, "fwd": fwd})
	Engine.physics_ticks_per_second = 60 * SPEED
	Engine.max_physics_steps_per_frame = 8 * SPEED
	Engine.time_scale = float(SPEED)
	_retreats0 = int(GameManager.probes.retreat_reports) if GameManager.get("probes") != null else 0
	print("  зонд темпа орды: с %.0f-й минуты, %.0f минут, ×%d, заслон %d отрядов; horde_pacing=%s horde_home_plain=%s" % [
		FROM_MIN, MINUTES, SPEED, DEF, str(preload("res://scripts/perf_config.gd").horde_pacing),
		str(preload("res://scripts/perf_config.gd").horde_home_plain)])
	_ready_ok = true

func _squad(uid: String, at: Vector3, fwd: Vector3) -> int:
	var n: int = maxi(_UCfg.squad_size(uid), 1)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var sid: int = GameManager.new_squad(F, uid)
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % 10) - 4.5) * 0.7) - fwd * (float(i / 10) * 0.7)
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = F
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
	return sid

func _sq_alive(sid: int) -> int:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0
	var n := 0
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
	return n

func _process(_delta: float) -> void:
	if not _ready_ok or _done:
		return
	if _castle != null and is_instance_valid(_castle) and not _castle.is_dead():
		_castle.current_health = _castle.max_health
	var clock: float = float(main._match_clock)
	var m: int = int(clock / 60.0)
	if m == _last_min:
		return
	_last_min = m
	# Заслон: павшие отряды — заново
	for d in _def:
		if _sq_alive(int(d["sid"])) == 0:
			d["sid"] = _squad(String(d["uid"]), d["at"], d["fwd"])
	var gai = main.goblin_ai
	var ev = main.assault_event
	var gob := 0
	var atk := 0
	var total := 0
	var pl := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		total += 1
		if (u as Unit).faction == G:
			gob += 1
		elif (u as Unit).faction == F:
			pl += 1
		if (u as Unit).state == Unit.State.ATTACKING:
			atk += 1
	var raids := 0
	var assaults := 0
	if ev != null and is_instance_valid(ev):
		for f in ev.fired:
			if String(f["kind"]) == "raid": raids += 1
			else: assaults += 1
	var wave_men := 0
	for w in gai.waves:
		for sid in (w["sids"] as Array):
			wave_men += _sq_alive(int(sid))
	_rows.append([m, gob, wave_men, gai.waves.size(), atk, total])
	print("  [%3d мин] орда %4d (в волнах вожака %4d, волн %d, поле %4d) · запусков волн %2d · рейдов %2d штурмов %2d · придержано %3d · игрок %4d · в атаке %4d · всего %4d · тикают %4d · %s" % [
		m, gob, wave_men, gai.waves.size(), int(gai.field_units), int(gai.waves_launched), raids, assaults,
		int(gai.get("pace_holds")) if gai.get("pace_holds") != null else 0, pl, atk, total,
		GameManager.active_units(), String(gai.last_action)])
	if clock >= (FROM_MIN + MINUTES) * 60.0:
		_finish()

func _finish() -> void:
	_done = true
	var gai = main.goblin_ai
	var n: int = maxi(_rows.size(), 1)
	var s_g := 0; var p_g := 0; var s_a := 0; var p_a := 0; var p_t := 0; var s_w := 0; var p_w := 0
	var over2k := 0
	for r in _rows:
		s_g += int(r[1]); p_g = maxi(p_g, int(r[1]))
		s_w += int(r[2]); p_w = maxi(p_w, int(r[2]))
		s_a += int(r[4]); p_a = maxi(p_a, int(r[4]))
		p_t = maxi(p_t, int(r[5]))
		if int(r[1]) >= 2000: over2k += 1
	var retreats: int = (int(GameManager.probes.retreat_reports) - _retreats0) if GameManager.get("probes") != null else -1
	print("\n  ИТОГ ТЕМПА ОРДЫ: минут %d · гоблинов на карте ср %d / пик %d (минут с 2000+: %d) · в волнах вожака ср %d / пик %d · в атаке ср %d / пик %d · всего на карте пик %d · запусков волн %d · куплено отрядов %d · отходов (зонд squad_retreat, все стороны) %d" % [
		_rows.size(), s_g / n, p_g, over2k, s_w / n, p_w, s_a / n, p_a, p_t, int(gai.waves_launched), int(gai.squads_bought), retreats])
	var ev = main.assault_event
	if ev != null and is_instance_valid(ev):
		var labels: Array = []
		for f in ev.fired:
			labels.append("%s@%.0f" % [String(f["label"]), float(f["at"]) / 60.0])
		print("  СРОКИ РАСПИСАНИЯ: %s; рождено отрядов расписанием %d, отказов потолка %d" % [", ".join(labels), (ev.spawned as Array).size(), int(ev.spawn_refusals)])
	print("═════ ИТОГ qa_horde_pace/Probe: измеритель, провалов: 0 ═════")
	get_tree().quit()
