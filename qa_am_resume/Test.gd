extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: [A] ДОВОДИТ ДО ТОЧКИ ПОСЛЕ БОЯ, ЛУЧНИКИ СТРЕЛЯЮТ ВСЕ (ТЗ 05.11.2026, п. 2)
## ═══════════════════════════════════════════════════════════════════════════
## Песочница (sandbox_force). Игрок: 2 отряда копейщиков и 2 отряда лучников.
## На пути — заслон красных (2 отряда копейщиков), за ним лесная стена с
## проходом сбоку и пара домов; точка [A] — за стеной. Один клик [A] тем же
## путём, что клавиша (SelectionManager.order_at_world).
##   B1 заслон выбит;
##   B2 [A] не снят ни с одного отряда раньше, чем отряд дошёл до своей точки
##      (снятие вдали от точки = «игроку приходится вести вручную»);
##   B3 доля отрядов у своей точки (≤ ARRIVE_M) после победы — все;
##   B4 режим [A] снят со всех (дошли и встали);
##   C1 из лучников, живых к концу боя, стрелял каждый (shots_fired > 0) —
##      допуск IDLE_SHOT_FRAC;
##   C2 «стоит в стороне»: лучник без выстрела за окно STALE_SEC при живом
##      враге в его дальности — не больше SIDE_FRAC выборок за бой.
## Запуск: godot --headless --path . res://qa_am_resume/Test.tscn [-- reds=2 men=16 wall=1]

const ARRIVE_M := 12.0
const IDLE_SHOT_FRAC := 0.1
const SIDE_FRAC := 0.08
## Окно без выстрела — две перезарядки стрелка (читается у бойца, не число конфига)
var STALE_SEC := 6.0

var main = null
var sb = null
var _pass := 0
var _fail := 0
var _log: Array = []
var REDS := 2
var MEN := 16
var WALL := true
var LIMIT := 260.0
var RARCH := 0
var RWALL := false
## Заслон за лесной стеной (а не перед ней): дорога к нему — через проход
var BWALL := false
## Отряд красных во фланге (лучники бьют сбоку, вне сектора марша)
var FLANK := 0
## Заслон у самой точки назначения (бой в 10-20 м до неё)
var NEAR := false
## Сколько секунд отряд [A] вправе стоять «не в бою, не у точки» (стенд B5)
const STALL_SEC := 8.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("reds="):
			REDS = int(s.substr(5))
		elif s.begins_with("men="):
			MEN = int(s.substr(4))
		elif s.begins_with("wall="):
			WALL = int(s.substr(5)) != 0
		elif s.begins_with("rarch="):
			RARCH = int(s.substr(6))
		elif s.begins_with("flank="):
			FLANK = int(s.substr(6))
		elif s.begins_with("near="):
			NEAR = int(s.substr(5)) != 0
		elif s.begins_with("bwall="):
			BWALL = int(s.substr(6)) != 0
		elif s.begins_with("rwall="):
			RWALL = int(s.substr(6)) != 0
		elif s.begins_with("limit="):
			LIMIT = float(s.substr(6))
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_am_resume: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _alive(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _alive_fac(fac: int) -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			out.append(u)
	return out

## Кто-то из отряда держит живую цель в дальности (отряд в перестрелке)
func _squad_shooting(sid: int) -> bool:
	for m in _alive(sid):
		var u := m as Unit
		var tt = u.attack_target
		if u.state == Unit.State.ATTACKING and tt != null and is_instance_valid(tt) \
				and u.global_position.distance_to((tt as Node3D).global_position) <= u.attack_range:
			return true
	return false

## Отряд ПРОШЁЛ свою точку по ходу марша (+X) и стоит не дальше 2·ARRIVE_M вбок
func _passed(cc: Vector2, d: Vector3) -> bool:
	return cc != Vector2.INF and cc.x - d.x > 0.0 and absf(cc.y - d.z) <= ARRIVE_M * 2.0

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	if sb == null:
		verdict("A0 песочница поднялась", false)
		_finish()
		return
	var c: Vector3 = sb.center
	c.y = 0.0
	# ── Препятствие: лесная стена поперёк хода с проходом сбоку, два дома ──
	if WALL:
		var z := -36.0
		while z <= 36.0:
			if z < 12.0 or z > 22.0:
				main._plant_tree(Vector2(c.x + 22.0, c.z + z), ResourceNode.FOREST_WALL, 1.0)
				main._plant_tree(Vector2(c.x + 23.4, c.z + z + 0.9), ResourceNode.FOREST_WALL, 1.0)
			z += 1.8
		var _House := load("res://scripts/House.gd")
		for k in range(2):
			var h: Building = _House.new()
			h.faction = Constants.FACTION_PLAYER
			main.world_add(h)
			h.global_position = Vector3(c.x + 30.0, 0.0, c.z + 6.0 - 12.0 * float(k))
		await pframes(150)
	# ── Армии ───────────────────────────────────────────────────────────────
	var fx := Vector3(1, 0, 0)
	var sp1: int = sb.spawn("spearman", 0, c + Vector3(-34, 0, -6), 0, fx)
	var sp2: int = sb.spawn("spearman", 0, c + Vector3(-34, 0, 6), 0, fx)
	var ar1: int = sb.spawn("archer", 0, c + Vector3(-44, 0, -6), 0, fx)
	var ar2: int = sb.spawn("archer", 0, c + Vector3(-44, 0, 6), 0, fx)
	sb.set("_right_faction", Constants.FACTION_ENEMY)
	var reds: Array = []
	for i in range(REDS):
		var zz: float = (float(i) - float(REDS - 1) * 0.5) * 9.0
		reds.append(sb.spawn("spearman", 1, c + Vector3(30.0 if BWALL else -2.0, 0, zz), MEN, -fx))
	for i in range(RARCH):
		reds.append(sb.spawn("archer", 1, c + Vector3(36.0 if BWALL else 8.0, 0, (float(i) - float(RARCH - 1) * 0.5) * 9.0), 0, -fx))
	# Второй заслон — у прохода в лесной стене, за ним точка
	for i in range(FLANK):
		reds.append(sb.spawn("archer", 1, c + Vector3(6.0 + 10.0 * float(i), 0, 26), 0, Vector3(0, 0, -1)))
	if NEAR:
		reds.append(sb.spawn("spearman", 1, c + Vector3(40, 0, -4), MEN, -fx))
		reds.append(sb.spawn("archer", 1, c + Vector3(46, 0, 6), 0, -fx))
	if RWALL:
		reds.append(sb.spawn("spearman", 1, c + Vector3(28, 0, 17), MEN, -fx))
	await pframes(30)
	var mine: Array = [sp1, sp2, ar1, ar2]
	var archers: Array = []
	for sid in [ar1, ar2]:
		archers.append_array(_alive(sid))
	if not archers.is_empty():
		STALE_SEC = 2.0 * float((archers[0] as Unit).call("_effective_cooldown")) + 0.5
	print("  игрок: отряды %s (%d бойцов, лучников %d); красные %s (%d бойцов)" % [str(mine),
		_alive_fac(Constants.FACTION_PLAYER).size(), archers.size(), str(reds),
		_alive_fac(Constants.FACTION_ENEMY).size()])
	var sm = main.selection_manager
	var sc = sm.squad_commander()
	sm.selected_units = _alive_fac(Constants.FACTION_PLAYER)
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var dest: Vector3 = c + Vector3(48, 0, 0)
	sm.order_at_world(dest, true)
	# Очередь раздачи клика (order_batch) — до конца: точка [A] известна после неё
	sm.order_queue_flush()
	var dests: Dictionary = {}
	for sid in mine:
		dests[sid] = sc.attack_move_dest(sid)
	verdict("A1 [A] взял все четыре отряда", int(sc.active_count) == 4, "в режиме %d" % int(sc.active_count))
	# ── Бой и марш ──────────────────────────────────────────────────────────
	var lost_far: Dictionary = {}      # sid -> [t, дистанция до точки, врагов живых]
	var was_am: Dictionary = {}
	for sid in mine:
		was_am[sid] = true
	var side_samples := 0
	var idle_side := 0
	var all_samples := 0
	var side_max_frac := 0.0
	var last_shots: Dictionary = {}    # instance_id -> [shots, t последнего роста]
	var t := 0.0
	var step := 30
	var t_win := -1.0
	var stall_run: Dictionary = {}
	var stall_max := 0.0
	var stall_who := ""
	var lastc: Dictionary = {}
	while t < LIMIT:
		await pframes(step)
		t += float(step) / 60.0
		var foes: Array = _alive_fac(Constants.FACTION_ENEMY)
		if foes.is_empty() and t_win < 0.0:
			t_win = t
		# Снятие [A]: где отряд был в этот момент
		for sid in mine:
			if bool(was_am[sid]) and not sc.is_attack_moving(sid):
				was_am[sid] = false
				var cc: Vector2 = GameManager.squad_centre_xz(sid)
				var d: Vector3 = dests[sid]
				var dd: float = Vector2(cc.x - d.x, cc.y - d.z).length() if cc != Vector2.INF else -1.0
				var along: float = cc.x - d.x if cc != Vector2.INF else 0.0
				print("  t=%.1f отряд %d: [A] снят в %.1f м от точки (по ходу %+.1f м, врагов %d)" % [t, sid, dd, along, foes.size()])
				# Бой унёс ЗА точку — строится на месте (правило 31.10.2026), это не недоход
				if dd > ARRIVE_M and not _passed(cc, d):
					lost_far[sid] = [t, dd, foes.size()]
		# Застой: [A] жив, отряд не в бою, не у точки и не сдвинулся за такт
		for sid in mine:
			var ccs: Vector2 = GameManager.squad_centre_xz(sid)
			if not sc.is_attack_moving(sid) or ccs == Vector2.INF:
				stall_run[sid] = 0.0
				continue
			var ds: Vector3 = dests[sid]
			var far_d: float = Vector2(ccs.x - ds.x, ccs.y - ds.z).length()
			var moved: float = (ccs - (lastc.get(sid, ccs) as Vector2)).length()
			lastc[sid] = ccs
			var busy := false
			for m in _alive(sid):
				if (m as Unit).state != Unit.State.IDLE:
					busy = true
					break
			if not busy and far_d > ARRIVE_M * 0.5 and moved < 0.3:
				stall_run[sid] = float(stall_run.get(sid, 0.0)) + float(step) / 60.0
				if float(stall_run[sid]) > stall_max:
					stall_max = float(stall_run[sid])
					stall_who = "отряд %d в %.1f м от точки, врагов %d, fighting=%s" % [sid, far_d, foes.size(), str(sc.is_fighting(sid))]
			else:
				stall_run[sid] = 0.0
		# Лучники: кто «стоит в стороне» — враг в дальности, а выстрела нет за STALE_SEC
		if not foes.is_empty():
			var side_now := 0
			var n_now := 0
			for a in archers:
				if not is_instance_valid(a) or (a as Unit).is_dead():
					continue
				var u := a as Unit
				n_now += 1
				var id: int = u.get_instance_id()
				var sh: int = int(u.get("shots_fired"))
				var rec: Variant = last_shots.get(id)
				if rec == null or int((rec as Array)[0]) != sh:
					last_shots[id] = [sh, t]
					continue
				if t - float((rec as Array)[1]) < STALE_SEC:
					continue
				# C3: стоит без цели, хотя свой отряд стреляет (часть отряда «в стороне»)
				if u.state == Unit.State.IDLE and _squad_shooting(u.squad_id):
					idle_side += 1
				var f = GameManager.army.nearest_of_side(u.global_position.x, u.global_position.z,
					Constants.FACTION_ENEMY, u.attack_range)
				if f != null and is_instance_valid(f):
					side_now += 1
					if int(t * 2.0) % 10 == 0:
						var at = u.attack_target
						var atd: float = u.global_position.distance_to((at as Node3D).global_position) if at != null and is_instance_valid(at) else -1.0
						print("    в стороне: отр.%d %s до цели %.1f, до ближ. врага %.1f м (дальн. %.1f) отказов %d lock=%s" % [u.squad_id,
							Unit.State.keys()[u.state], atd,
							u.global_position.distance_to((f as Node3D).global_position), u.attack_range,
							int(u.get("shots_refused_range")), str(u.target_lock)])
						print("      таймер %.2f engaged=%s snooze=%s may=%s залп=%s ведёт ядро=%s forced=%s" % [float(u.get("_attack_timer")),
							str(u.get("_engaged_once")), str(u.get("_atk_snooze")), str(u.call("_may_strike_now")),
							str(GameManager.squad_volley_mode(u.squad_id)), str(u.call("_core_led")),
							str(u.get("_attack_is_forced"))])
			all_samples += n_now
			side_samples += side_now
			if n_now > 0:
				side_max_frac = maxf(side_max_frac, float(side_now) / float(n_now))
		if int(t) % 10 == 0 and abs(t - round(t)) < 0.01:
			var line := ""
			for sid in mine:
				var cc2: Vector2 = GameManager.squad_centre_xz(sid)
				var st: Dictionary = {}
				for m in _alive(sid):
					var k: String = Unit.State.keys()[(m as Unit).state]
					st[k] = int(st.get(k, 0)) + 1
				line += " | %d (%.0f,%.0f) am=%s %s" % [sid, cc2.x - c.x, cc2.y - c.z, str(sc.is_attack_moving(sid)), str(st)]
			print("  t=%3.0f врагов %d%s" % [t, foes.size(), line])
		if foes.is_empty() and int(sc.active_count) == 0 and t - t_win > 3.0:
			break
	print("  конец t=%.0f, победа на t=%.0f" % [t, t_win])
	GameManager.probes.flush_now()
	verdict("B1 заслон выбит", _alive_fac(Constants.FACTION_ENEMY).is_empty(),
		"красных живых %d" % _alive_fac(Constants.FACTION_ENEMY).size())
	verdict("B2 [A] не снят вдали от точки", lost_far.is_empty(), str(lost_far))
	var arrived := 0
	var total := 0
	var worst := ""
	for sid in mine:
		if _alive(sid).is_empty():
			continue
		total += 1
		var cc3: Vector2 = GameManager.squad_centre_xz(sid)
		var d3: Vector3 = dests[sid]
		var dd3: float = Vector2(cc3.x - d3.x, cc3.y - d3.z).length()
		if dd3 <= ARRIVE_M or _passed(cc3, d3):
			arrived += 1
		else:
			worst += " отряд %d в %.1f м (по ходу %+.1f);" % [sid, dd3, cc3.x - d3.x]
	verdict("B3 у своих точек все отряды (≤ %.0f м)" % ARRIVE_M, total > 0 and arrived == total,
		"дошли %d из %d (%.0f %%)%s" % [arrived, total, 100.0 * arrived / maxf(total, 1), worst])
	verdict("B5 [A] не застревает «все стоят, не у точки» дольше %.0f с" % STALL_SEC, stall_max <= STALL_SEC,
		"дольше всех %.1f с — %s" % [stall_max, stall_who])
	for u in _alive_fac(Constants.FACTION_ENEMY):
		print("  живой красный: %s у (%.0f, %.0f) %s паника=%s" % [(u as Unit).stat_id, (u as Unit).global_position.x - c.x,
			(u as Unit).global_position.z - c.z, Unit.State.keys()[(u as Unit).state], str((u as Unit)._panicked)])
	print("  командир: боёв %d, возобновлений %d, сторож застоя %d, построились за точкой %d, срывов поводка %d" % [
		int(sc.engagements), int(sc.resumes), int(sc.get("stall_resumes")), int(sc.passed_dest), int(sc.leash_breaks)])
	verdict("B4 режим [A] снят со всех", int(sc.active_count) == 0, "в режиме %d" % int(sc.active_count))
	var shot_n := 0
	var alive_a := 0
	var shots_all := 0
	var hist: Array = []
	for a in archers:
		if not is_instance_valid(a):
			continue
		var sh2: int = int((a as Unit).get("shots_fired"))
		hist.append(sh2)
		shots_all += sh2
		if (a as Unit).is_dead():
			continue
		alive_a += 1
		if sh2 > 0:
			shot_n += 1
	hist.sort()
	print("  выстрелов по лучникам: %s (всего %d)" % [str(hist), shots_all])
	verdict("C1 стрелял каждый живой лучник (не стрелявших ≤ %.0f %%)" % (IDLE_SHOT_FRAC * 100.0),
		alive_a > 0 and float(alive_a - shot_n) <= float(alive_a) * IDLE_SHOT_FRAC,
		"стреляли %d из %d живых" % [shot_n, alive_a])
	var frac3: float = float(idle_side) / maxf(float(all_samples), 1.0)
	verdict("C3 отряд стреляет, а лучник стоит без цели и без выстрела ≤ %.0f %% выборок" % (SIDE_FRAC * 100.0),
		frac3 <= SIDE_FRAC, "%d из %d выборок (%.1f %%), подтягиваний командира %d" % [idle_side, all_samples, frac3 * 100.0,
		int(sc.get("archer_regroups")) if sc.get("archer_regroups") != null else -1])
	var frac: float = float(side_samples) / maxf(float(all_samples), 1.0)
	verdict("C2 «в стороне» при враге в дальности ≤ %.0f %% выборок" % (SIDE_FRAC * 100.0), frac <= SIDE_FRAC,
		"%d из %d выборок (%.1f %%), худший миг %.0f %% отряда" % [side_samples, all_samples, frac * 100.0, side_max_frac * 100.0])
	_finish()
