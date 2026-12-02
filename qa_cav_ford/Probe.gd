extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД qa_cav_ford/Probe — КОННИЦА В БОЮ У БРОДА: КТО ЗАВОДИТ ЕЁ В РЕКУ
## (ТЗ 23.11.2026, «известный остаток» REPORT_2026-11-23)
## ═══════════════════════════════════════════════════════════════════════════
## Сцена: брод Main.ford_point(). Наши: конные отряды (horseman) и копейщики на
## западном берегу, у КРОМОК проходимой полосы брода (ford_walk_half); орда:
## копейщики в броде и на том берегу, свиноконница (goblin_rider). Наши — [A]
## за реку (как игрок), свиноконница — ПКМ на наших всадников. Каждый физкадр
## (узел идёт ПОСЛЕ GameManager) для каждого всадника обеих сторон: суша → вода
## — запись с разбором: что двигало его в прошлом кадре (разлёт _fling_vel,
## прорыв _tr_left, пахота _plowing, вклинивание _grind, тыловой шаг
## _rear_line) и какая ветка пакетного шага ядра дала вход (ArmyCore.WetDiag:
## прямой шаг / ствол / фундамент / касательная бегущего у чужого тела /
## скольжение у тела / пол своих). Вердиктов нет — зонд; итог: «конников в
## воде» (живых, вошедших в воду), секунд в воде, утонувших.
## Запуск: godot --headless --path . res://qa_cav_ford/Probe.tscn -- seed=1 [sec=50 knob=step_water_recheck:true]

const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const _OptP := preload("res://scripts/perf_config.gd")

var main = null
var sm = null
var cmd = null
var SEED := 1
var SEC := 50.0
## mode=am — [A] за реку (по умолчанию); rmb — ПКМ каждому отряду на отряд орды в броде
var MODE := "am"
var _done := false
var _cav: Array = []
var _prev: Dictionary = {}      # id → [pos, wet, fling, tr, plow, grind, rear, state, sprint, retreat, panic]
var _entries: Array = []
var _wet_alive_frames := 0
var _wet_ids: Dictionary = {}   # id → кадров в воде живым
var _cause: Dictionary = {}
const EDGE_R := 1.2
var _edge_samples := 0
var _edge_ids: Dictionary = {}
var _drowned: Dictionary = {}   # кто из всадников утонул и от чего
var _core_last: Array = [0, 0, 0, 0, 0, 0, 0, 0, 0]
var _drown0 := 0
var _push0 := 0
var _sep0 := 0
var _running := false
const BR := ["шаг-прямо", "скала", "ствол", "фундамент", "касат.бегущего", "скольж.у тела", "пол своих", "разведение", "упор(правка)"]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("seed="):
			SEED = int(s.substr(5))
		elif s.begins_with("mode="):
			MODE = s.substr(5)
		elif s.begins_with("sec="):
			SEC = float(s.substr(4))
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: зонд не завершился за 600 с")
			_report())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn(kind: String, fac: int, n: int, at: Vector3, cols: int, sp: float, rng: RandomNumberGenerator) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var px: float = at.x - float(i / cols) * sp * (1.0 if fac == P else -1.0) + rng.randf_range(-0.2, 0.2)
		var pz: float = at.z + (float(i % cols) - float(cols - 1) * 0.5) * sp + rng.randf_range(-0.2, 0.2)
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		if kind == "horseman" or kind == "goblin_rider":
			_cav.append(u)
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _run() -> void:
	seed(SEED)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	sm = main.selection_manager
	cmd = sm.squad_commander()
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander",
			"lair_director", "pig_boss_cmd", "autosave"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	GameManager.world_bounds_enabled = true
	var fz: float = main.FORD_Z
	var ax: float = main.river_x(fz)
	var band: float = main.RIVER_HALF_W + main.RIVER_BANK
	var wh: float = main.ford_walk_half()
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and Vector2((u as Node3D).global_position.x - ax,
					(u as Node3D).global_position.z - fz).length() < 130.0:
				if u is Unit:
					(u as Unit).set_tick(false)
					(u as Unit).take_damage(1.0e9, null)
				else:
					u.queue_free()
	main._clear_trees(Vector3(ax - 30.0, 0.0, fz), 50.0)
	main._clear_trees(Vector3(ax + 40.0, 0.0, fz), 40.0)
	await pframes(10)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var j := rng.randf_range(-3.0, 3.0)
	if MODE == "bank":
		await _bank(ax, fz, band, rng)
		return
	# Наши: всадники у обеих кромок полосы и в середине, копейщики между
	var ours: Array = []
	ours.append(_spawn("horseman", P, 20, Vector3(ax - band - 6.0, 0, fz - wh + 4.0 + j), 5, 2.0, rng))
	ours.append(_spawn("horseman", P, 20, Vector3(ax - band - 6.0, 0, fz + wh - 4.0 - j), 5, 2.0, rng))
	ours.append(_spawn("horseman", P, 20, Vector3(ax - band - 16.0, 0, fz + rng.randf_range(-4.0, 4.0)), 5, 2.0, rng))
	ours.append(_spawn("spearman", P, 30, Vector3(ax - band - 4.0, 0, fz + rng.randf_range(-3.0, 3.0)), 6, 0.9, rng))
	# Орда: копейщики в броде (у кромок и в центре) и на том берегу, свиноконница
	var foes: Array = []
	foes.append(_spawn("goblin_spearman", G, 20, Vector3(ax - 2.0, 0, fz - wh + 3.0 + rng.randf_range(0.0, 2.0)), 5, 0.9, rng))
	foes.append(_spawn("goblin_spearman", G, 20, Vector3(ax - 2.0, 0, fz + wh - 3.0 - rng.randf_range(0.0, 2.0)), 5, 0.9, rng))
	foes.append(_spawn("goblin_spearman", G, 20, Vector3(ax + 4.0, 0, fz + rng.randf_range(-3.0, 3.0)), 5, 0.9, rng))
	foes.append(_spawn("goblin_spearman", G, 20, Vector3(ax + band + 8.0, 0, fz + rng.randf_range(-6.0, 6.0)), 5, 0.9, rng))
	var riders: Array = []
	riders.append(_spawn("goblin_rider", G, 12, Vector3(ax + band + 14.0, 0, fz - wh + 5.0), 4, 2.0, rng))
	riders.append(_spawn("goblin_rider", G, 12, Vector3(ax + band + 14.0, 0, fz + wh - 5.0), 4, 2.0, rng))
	await pframes(30)
	var all: Array = []
	for sid in ours:
		all.append_array(_members(int(sid)))
	sm.select_units(all)
	await pframes(2)
	var dest := Vector3(ax + 50.0, 0.0, fz)
	if MODE == "rmb":
		sm.clear_selection()
		for k in range(ours.size()):
			var fm: Array = _members(int(foes[k % 3]))
			if fm.is_empty():
				continue
			for u in _members(int(ours[k])):
				(u as Unit).command_attack(fm[fm.size() / 2] as Unit, true, true)
	else:
		cmd.attack_move(sm, dest)
		sm.clear_selection()
	# Свиноконница — ПКМ на наших всадников (натиск)
	for ri in range(riders.size()):
		var tgt_sid: int = int(ours[ri])
		var tm: Array = _members(tgt_sid)
		if tm.is_empty():
			continue
		for u in _members(int(riders[ri])):
			(u as Unit).command_attack(tm[0] as Unit, true, true)
	print("  брод x=%.1f z=%.1f, проходимая полоса ±%.1f м (FORD_HALF %.1f); всадников %d; seed=%d; step_water_recheck=%s" % [
		ax, fz, wh, float(main.FORD_HALF), _cav.size(), SEED, str(_OptP.step_water_recheck)])
	GameManager.army.wet_diag(true)
	_drown0 = Unit.drowned_total
	_push0 = Unit.drown_by_push
	_sep0 = int(GameManager.army.drowned_by_sep())
	_snap_all()
	_running = true
	var t := 0.0
	while t < SEC:
		await pframes(60)
		t += 1.0
		if int(t) % 10 == 0:
			var wet_now := 0
			for u in _cav:
				if is_instance_valid(u) and not (u as Unit).is_dead() and main.is_water((u as Unit).global_position.x, (u as Unit).global_position.z):
					wet_now += 1
			var alive := 0
			for u in _cav:
				if is_instance_valid(u) and not (u as Unit).is_dead():
					alive += 1
			print("    t=%2.0f с: всадников живых %d, сейчас в воде %d, входов в воду %d" % [t, alive, wet_now, _entries.size()])
	_running = false
	_report()

## mode=bank — бой на берегу ВНЕ брода: орда спиной к руслу у кромки воды,
## наша конница бьёт её ПКМ с разгона в сторону реки
func _bank(ax: float, fz: float, band: float, rng: RandomNumberGenerator) -> void:
	main._clear_trees(Vector3(ax - 30.0, 0.0, fz + 45.0), 40.0)
	await pframes(5)
	var ours: Array = []
	var foes: Array = []
	for k in range(3):
		var z: float = fz + 32.0 + float(k) * 11.0 + rng.randf_range(-1.5, 1.5)
		var ex: float = main.river_x(z) - band
		ours.append(_spawn("horseman", P, 20, Vector3(ex - 26.0, 0, z), 5, 2.0, rng))
		foes.append(_spawn("goblin_spearman", G, 20, Vector3(ex - 1.5 - rng.randf_range(0.0, 1.5), 0, z), 5, 0.9, rng))
	foes.append(_spawn("goblin_rider", G, 12, Vector3(main.river_x(fz + 70.0) - band - 6.0, 0, fz + 70.0), 4, 2.0, rng))
	await pframes(30)
	for k in range(ours.size()):
		var fm: Array = _members(int(foes[k]))
		for u in _members(int(ours[k])):
			(u as Unit).command_attack(fm[fm.size() / 2] as Unit, true, true)
	var rm: Array = _members(int(foes[3]))
	for u in rm:
		var om: Array = _members(int(ours[2]))
		if not om.is_empty():
			(u as Unit).command_attack(om[0] as Unit, true, true)
	print("  БЕРЕГ: бой у кромки русла вне брода; всадников %d; seed=%d; step_water_recheck=%s" % [_cav.size(), SEED, str(_OptP.step_water_recheck)])
	GameManager.army.wet_diag(true)
	_drown0 = Unit.drowned_total
	_push0 = Unit.drown_by_push
	_sep0 = int(GameManager.army.drowned_by_sep())
	_snap_all()
	_running = true
	var t := 0.0
	while t < SEC:
		await pframes(60)
		t += 1.0
	_running = false
	_report()

func _snap(u: Unit) -> Array:
	var p: Vector3 = u.global_position
	return [p, main.is_water(p.x, p.z), u._fling_vel, u._tr_left, u._plowing, u._grind_until_ms > 0,
		u._rear_line, u.state, u.sprinting, u.retreating, u._panicked]

func _snap_all() -> void:
	for u in _cav:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			_prev[(u as Unit).get_instance_id()] = _snap(u as Unit)

func _physics_process(_d: float) -> void:
	if not _running:
		return
	# Ядро: входы в воду по ветке за этот кадр
	var core_new: Array = []
	for b in range(9):
		var c: int = GameManager.army.wet_entry(b)
		var dlt: int = c - int(_core_last[b])
		_core_last[b] = c
		for _k in range(dlt):
			core_new.append(b)
	for raw in _cav:
		if not is_instance_valid(raw):
			continue
		var u := raw as Unit
		var id: int = u.get_instance_id()
		var pv: Variant = _prev.get(id)
		if u.is_dead():
			if pv != null and u._drowning:
				var pd: Array = pv
				var fl0: Vector3 = pd[2]
				var dw: String = "фр%d %s: %s" % [u.faction, GameManager.squad_type(u.squad_id) if u.squad_id > 0 else "?",
					"разлёт" if (fl0.x != 0.0 or fl0.z != 0.0) else ("прорыв" if float(pd[3]) > 0.0 else "толчок/давление")]
				_drowned[dw] = int(_drowned.get(dw, 0)) + 1
			_prev.erase(id)
			continue
		var cur: Array = _snap(u)
		# Тело задевает воду: точка на кольце EDGE_R (полкорпуса коня) — вода.
		# Центр на суше, а рисунок уже над руслом — «конник в реке» на экране
		if not bool(cur[1]) and int(Engine.get_physics_frames()) % 6 == 0:
			var cp: Vector3 = cur[0]
			for k in range(8):
				var a: float = TAU * float(k) / 8.0
				if main.is_water(cp.x + cos(a) * EDGE_R, cp.z + sin(a) * EDGE_R):
					_edge_samples += 1
					_edge_ids[id] = true
					break
		if bool(cur[1]):
			_wet_alive_frames += 1
			_wet_ids[id] = int(_wet_ids.get(id, 0)) + 1
		if pv != null and not bool((pv as Array)[1]) and bool(cur[1]):
			var pa: Array = pv
			var why := ""
			var fl: Vector3 = pa[2]
			if fl.x != 0.0 or fl.z != 0.0:
				why = "разлёт"
			elif float(pa[3]) > 0.0:
				why = "прорыв(_tr)"
			elif bool(pa[4]):
				why = "пахота"
			elif bool(pa[5]):
				why = "вклинивание"
			elif bool(pa[6]):
				why = "тыловой шаг"
			elif not core_new.is_empty():
				why = "ядро:" + String(BR[int(core_new[0])])
			else:
				why = "иное(GD)"
			_cause[why] = int(_cause.get(why, 0)) + 1
			var tg = u.attack_target
			var tgs := "нет"
			if tg != null and is_instance_valid(tg):
				var tp: Vector3 = (tg as Node3D).global_position
				tgs = "%s %.1f м" % [("свой" if (tg is Unit and (tg as Unit).faction == u.faction) else "чужой"), Vector2(tp.x - u.global_position.x, tp.z - u.global_position.z).length()]
			var step: Vector3 = (cur[0] as Vector3) - (pa[0] as Vector3)
			var rec := "  ВХОД t=%.2f %s фр%d (%.1f,%.1f)→(%.1f,%.1f) шаг %.2f м; ветка: %s; было %s→%s бег=%s отход=%s паника=%s; цель %s; ядро в кадре %s" % [
				Unit.game_sec, GameManager.squad_type(u.squad_id), u.faction, (pa[0] as Vector3).x, (pa[0] as Vector3).z,
				(cur[0] as Vector3).x, (cur[0] as Vector3).z, step.length(), why,
				Unit.State.keys()[int(pa[7])], Unit.State.keys()[u.state], str(pa[8]), str(pa[9]), str(pa[10]), tgs, str(core_new)]
			_entries.append(rec)
			if _entries.size() <= 40:
				print(rec)
		_prev[id] = cur

func _report() -> void:
	if _done:
		return
	_done = true
	var dead_cav := 0
	for u in _cav:
		if not is_instance_valid(u) or (u as Unit).is_dead():
			dead_cav += 1
	var core_tot := ""
	for b in range(9):
		core_tot += " %s=%d" % [BR[b], GameManager.army.wet_entry(b)]
	print("\n═════ ИТОГ qa_cav_ford seed=%d step_water_recheck=%s ═════" % [SEED, str(_OptP.step_water_recheck)])
	print("  КОННИКОВ В ВОДЕ (вошли живыми): %d; входов %d; всадник-секунд в воде %.1f" % [
		_wet_ids.size(), _entries.size(), float(_wet_alive_frames) / 60.0])
	print("  ветки входа (по всадникам): %s" % str(_cause))
	print("  ядро, входы с суши в воду за прогон (все бойцы):%s" % core_tot)
	print("  утонуло всего %d (толчком %d, давлением ядра %d); всадников погибло %d из %d" % [
		Unit.drowned_total - _drown0, Unit.drown_by_push - _push0, int(GameManager.army.drowned_by_sep()) - _sep0, dead_cav, _cav.size()])
	print("  утонувшие всадники: %s" % str(_drowned))
	print("  ТЕЛО У ВОДЫ (центр на суше, кольцо %.1f м задевает воду): всадников %d, всадник-секунд %.1f" % [EDGE_R, _edge_ids.size(), float(_edge_samples) * 6.0 / 60.0])
	get_tree().quit()
