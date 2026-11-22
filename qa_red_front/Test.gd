extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_red_front — СТРОЙ И ЦЕЛИ КРАСНОГО ИИ (ТЗ 20.11.2026, четвёртое
## письмо, п. 3)
## ═══════════════════════════════════════════════════════════════════════════
##   A — метаний нет: рубеж обороны из шести отрядов стоит 60 с, в списке
##       отрядов идёт тасовка (новый отряд встаёт в голову списка, павший
##       уходит) — переносов точки отряда больше 3 м и приказов хода на отряд
##       в стоящем ожидании почти нет (red_stable_slots, red_plan_carry);
##       A0 — то же с ручками выключенными (для сравнения, без вердикта).
##   B — блок идёт строем (red_front_block): девять отрядов разных родов
##       россыпью — кирпич: копья в центре первой линии, рыцари/двуручники по
##       её флангам, лучники позади, конница крыльями; повторная раскладка
##       с другим порядком отрядов и курсом в пределах порога даёт те же
##       места; через 45 с центры отрядов у своих мест.
##   C — приоритеты по родам (red_target_prio): план и ядро выбирают цель по
##       таблице RED_TARGET_PRIORITY, ручка выключена — ближайшую.
## Запуск: godot --headless --path . res://qa_red_front/Test.tscn [-- only=abc]

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const R := Constants.FACTION_ENEMY
const P := Constants.FACTION_PLAYER

var main = null
var ai = null
var castle: Castle = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only := "abc"
var _done := false
var _mine: Array = []
var _a_on_cmd: float = 0.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	print("\n═════ ИТОГ qa_red_front: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _unit(uid: String, at: Vector3, fac: int = R) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	_mine.append(u)
	return u

func _squad(uid: String, at: Vector3, n: int, fac: int = R, spread: float = 0.0) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var men: Array = []
	for i in range(n):
		var p: Vector3 = at + Vector3((float(i % 6) - 2.5) * 0.65, 0.0, float(i / 6) * 0.65)
		if spread > 0.0:
			var a: float = float(i) * 2.399
			var r: float = spread * sqrt(float(i + 1) / float(n))
			p = at + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var u: Unit = _unit(uid, p, fac)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _place_at(u: Unit, p: Vector3) -> void:
	u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	u.post_pos = u.global_position
	u.sync_row()

func _group(uid: String, men: Array, role: String, target: Vector3) -> Dictionary:
	var sq := {
		"type": uid, "members": men.duplicate(), "role": role,
		"target": target, "issued": false,
		"flank_side": 0, "flank_close": false, "peak": men.size(),
	}
	ai.squads.append(sq)
	return sq

func _kill_all() -> void:
	for u in _mine:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1.0e12)
	_mine.clear()
	ai.squads.clear()

func _field_spot(near: Vector3) -> Vector3:
	for r in [0.0, 20.0, 40.0, 60.0, 90.0]:
		for k in range(8):
			var a: float = float(k) * TAU / 8.0
			var p: Vector3 = near + Vector3(cos(a) * r, 0.0, sin(a) * r)
			var ok := true
			for dx in [-40.0, 0.0, 40.0]:
				for dz in [-40.0, 0.0, 40.0]:
					if GameManager.is_water(p.x + dx, p.z + dz) or not GameManager.is_passable(p.x + dx, p.z + dz):
						ok = false
			if ok:
				return GameManager.land_target(p)
	return GameManager.land_target(near)

func _clear(c: Vector3, r: float) -> void:
	main._clear_trees(c, r)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(c) < r and not (u is Worker):
				u.queue_free()

## Чужие (не наши) бойцы и дикие — заморожены: не вмешиваются в замер
func _freeze_strangers() -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and not (u in _mine) and u is Unit:
			(u as Unit).set_tick(false)

func _run() -> void:
	seed(2011)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	_Opt.squad_probes = false
	ai = main.enemy_ai
	ai.set_process(false)
	if ai.red.ai == null:
		ai.red.ai = ai
	castle = ai._find_castle()
	if castle == null:
		verdict("0 крепость красного есть", false)
		_finish()
		return
	_freeze_strangers()
	if "a" in _only:
		await _a_calm(true)
		await _a_calm(false)
	if "b" in _only:
		await _b_block()
	if "c" in _only:
		await _c_prio()
	_finish()

## Такт ИИ: drain каждый физкадр, план раз в THINK_INTERVAL
func _run_ai(sec: float, tick: Callable) -> void:
	var t := 0.0
	var acc := _AICfg.THINK_INTERVAL
	while t < sec:
		var d: float = 1.0 / float(Engine.physics_ticks_per_second)
		if acc >= _AICfg.THINK_INTERVAL:
			acc = 0.0
			tick.call(t)
		ai._drain_orders()
		await pframes(1)
		t += d
		acc += d
		ai.clock += d

# ═════════════════════════════════════════════════════════════════════════════
# A. СТОЯЩИЙ РУБЕЖ НЕ МЕЧЕТСЯ
# ═════════════════════════════════════════════════════════════════════════════
func _a_calm(knob: bool) -> void:
	var tag: String = "A" if knob else "A0"
	print("\n═════ %s. Рубеж обороны стоит (ручки %s) ═════" % [tag, "ВКЛ" if knob else "ВЫКЛ"])
	_Opt.red_stable_slots = knob
	_Opt.red_plan_carry = knob
	_Opt.red_patrol_calm = knob
	_kill_all()
	await pframes(3)
	var center: Vector3 = ai._defense_center(castle)
	var course: Vector3 = ai._defense_course(castle)
	var right := Vector3(-course.z, 0.0, course.x)
	_clear(center, 50.0)
	await pframes(3)
	var kinds := ["spearman", "spearman", "archer", "warrior", "spearman", "archer"]
	var groups: Array = []
	for i in range(kinds.size()):
		var at: Vector3 = GameManager.land_target(center + right * (float(i) - 2.5) * 9.0 - course * 6.0)
		var s: Array = _squad(kinds[i], at, 20)
		groups.append(_group(kinds[i], s[1], "home", at))
	# Запасной отряд для тасовки списка — далеко за базой
	var spare_at: Vector3 = GameManager.land_target(castle.global_position - course * 25.0)
	var spare: Array = _squad("spearman", spare_at, 20)
	var spare_g := {"type": "spearman", "members": (spare[1] as Array).duplicate(), "role": "home",
		"target": spare_at, "issued": false, "flank_side": 0, "flank_close": false, "peak": 20}
	ai._peace_over = true
	var settle := 20.0
	var total := 60.0
	var tshift: Array = [0]
	var last_t: Dictionary = {}
	var cmd0: Array = [0]
	var flips: Array = [0]
	var prev_st: Dictionary = {}
	var shuffles: Array = [0]
	_Opt.cmd_meter = true
	await _run_ai(total, func(t: float):
		# Тасовка: каждые 10 с после сбора — запасной отряд в голову списка / прочь
		if t > settle and int(t / 10.0) > shuffles[0]:
			shuffles[0] = int(t / 10.0)
			if ai.squads.has(spare_g):
				ai.squads.erase(spare_g)
			else:
				ai.squads.push_front(spare_g)
		if t <= settle + 0.01 and t + _AICfg.THINK_INTERVAL > settle:
			cmd0[0] = _Opt.cmd_total
			for g in groups:
				last_t[g] = g["target"]
		ai._command_squads_defensive(castle)
		if t > settle:
			for g2 in groups:
				var lt: Variant = last_t.get(g2)
				var nt: Vector3 = g2["target"]
				if lt != null and Vector2(nt.x - (lt as Vector3).x, nt.z - (lt as Vector3).z).length() > 3.0:
					tshift[0] += 1
				last_t[g2] = nt
			for g3 in groups:
				for m in g3["members"]:
					if is_instance_valid(m) and not (m as Unit).is_dead():
						var mv: bool = (m as Unit).state == Unit.State.MOVING
						var pv: Variant = prev_st.get(m)
						if pv != null and bool(pv) != mv:
							flips[0] += 1
						prev_st[m] = mv)
	_Opt.cmd_meter = false
	var cmds: int = _Opt.cmd_total - int(cmd0[0])
	var sq_min: float = float(groups.size()) * (total - settle) / 60.0
	var cmd_rate: float = float(cmds) / 20.0 / sq_min
	var shift_rate: float = float(tshift[0]) / sq_min
	var flip_rate: float = float(flips[0]) / (20.0 * sq_min)
	var roles: Array = []
	for g4 in groups:
		roles.append(String(g4["role"]))
	print("  %s: тасовок %d; переносов точки > 3 м %d (%.2f /отряд·мин), приказов хода %d (%.1f на бойца отряда·мин), смен IDLE↔MOVING %.2f /бойца·мин; роли %s" % [
		tag, shuffles[0], tshift[0], shift_rate, cmds, cmd_rate, flip_rate, str(roles)])
	if knob:
		verdict("A1 точка стоящего отряда не переносится при тасовке списка: %.2f /отряд·мин (≤ 0.5)" % shift_rate, shift_rate <= 0.5)
		_a_on_cmd = cmd_rate
	else:
		verdict("A2 приказов хода в ожидании не больше, чем без ручек: %.1f против %.1f на бойца отряда·мин" % [_a_on_cmd, cmd_rate], _a_on_cmd <= cmd_rate * 1.1 + 0.3)
	if knob:
		verdict("A3 бойцы не перебегают: смен IDLE↔MOVING %.2f /бойца·мин (≤ 0.5)" % flip_rate, flip_rate <= 0.5)
	for m2 in spare[1]:
		if is_instance_valid(m2) and not (m2 as Unit).is_dead():
			(m2 as Unit).take_damage(1.0e12)
	_Opt.red_stable_slots = true
	_Opt.red_plan_carry = true
	_Opt.red_patrol_calm = true

# ═════════════════════════════════════════════════════════════════════════════
# B. БЛОК ИДЁТ СТРОЕМ
# ═════════════════════════════════════════════════════════════════════════════
func _b_block() -> void:
	print("\n═════ B. Блок волны (red_front_block) ═════")
	_kill_all()
	await pframes(3)
	var spot: Vector3 = _field_spot((castle.global_position + ai._player_base_pos()) * 0.5)
	_clear(spot, 90.0)
	await pframes(3)
	_freeze_strangers()
	var base: Vector3 = ai._player_base_pos()
	var face := Vector3(base.x - spot.x, 0.0, base.z - spot.z).normalized()
	var right := Vector3(-face.z, 0.0, face.x)
	var kinds := ["archer", "spearman", "warrior", "horseman", "spearman", "swordsman", "archer", "spearman", "horseman"]
	var plan: Array = []
	for i in range(kinds.size()):
		var at: Vector3 = GameManager.land_target(spot - face * 30.0 + right * (float(i) - 4.0) * 7.0 + face * float((i * 7) % 11))
		var s: Array = _squad(kinds[i], at, 20, R, 4.0)
		var g: Dictionary = _group(kinds[i], s[1], ai.ROLE_FIELD, at)
		plan.append([g, spot, kinds[i]])
	var anchor: Vector3 = GameManager.land_target(spot)
	ai.front.reset()
	var bf: Vector3 = ai.front.steady_face(face)
	ai.front.layout(plan, anchor, bf)
	# Ключ — номер записи плана: словарь отряда меняется (_set_role), и как
	# ключ Dictionary он «теряется» (хэш по содержимому)
	var slots: Array = []
	var proj: Array = []
	for e in plan:
		var p: Vector3 = e[1]
		(e[0] as Dictionary)["_qa_i"] = slots.size()
		slots.append(p)
		var d: Vector3 = p - anchor
		proj.append([d.dot(bf), d.dot(right), String(e[2]), int((e[0] as Dictionary)["blk_row"])])
	var sp_lat: Array = []
	var sp_rows: Dictionary = {}
	var fl_lat: Array = []
	var bow_dep: Array = []
	var inf_dep: Array = []
	var cav_lat: Array = []
	for pr0 in proj:
		var pr: Array = pr0
		match String(pr[2]):
			"spearman":
				if int(pr[3]) == 0:
					sp_lat.append(absf(float(pr[1])))
				inf_dep.append(float(pr[0]))
			"warrior", "swordsman":
				fl_lat.append(absf(float(pr[1])))
				inf_dep.append(float(pr[0]))
			"archer":
				bow_dep.append(float(pr[0]))
			"horseman":
				cav_lat.append(absf(float(pr[1])))
	var sp_max: float = sp_lat.max() if not sp_lat.is_empty() else 0.0
	var fl_min: float = fl_lat.min() if not fl_lat.is_empty() else 0.0
	var cav_min: float = cav_lat.min() if not cav_lat.is_empty() else 0.0
	var all_inf_lat: float = maxf(sp_max, fl_lat.max() if not fl_lat.is_empty() else 0.0)
	print("  копья первой линии |поперёк| ≤ %.1f; рыцари/двуручники ≥ %.1f; конница ≥ %.1f; глубина пехоты %s, лучников %s" % [
		sp_max, fl_min, cav_min, str(inf_dep), str(bow_dep)])
	verdict("B1 копья в центре первой линии, ударная пехота по её флангам", fl_min > sp_max)
	verdict("B2 лучники позади всей пехоты", not bow_dep.is_empty() and bow_dep.max() < inf_dep.min() - 1.0,
		"лучники %s, пехота %s" % [str(bow_dep), str(inf_dep)])
	verdict("B3 конница крыльями за краями пехоты", cav_min >= all_inf_lat)
	# Повторная раскладка: другой порядок отрядов, курс повёрнут на 12° — те же места
	var plan2: Array = plan.duplicate()
	plan2.reverse()
	var bf2: Vector3 = ai.front.steady_face(face.rotated(Vector3.UP, deg_to_rad(12.0)))
	ai.front.layout(plan2, anchor, bf2)
	var moved := 0.0
	for e2 in plan2:
		var q: Vector3 = e2[1]
		var p0: Vector3 = slots[int((e2[0] as Dictionary)["_qa_i"])]
		moved = maxf(moved, Vector2(q.x - p0.x, q.z - p0.z).length())
	verdict("B4 курс в пределах %.0f° и порядок списка места не двигают: сдвиг до %.2f м" % [_AICfg.RED_BLOCK_TURN_DEG, moved], moved < 0.5)
	# Ход: роли с местами, раздача, 45 с
	for e3 in plan:
		ai._set_role(e3[0] as Dictionary, ai.ROLE_FIELD, slots[int((e3[0] as Dictionary)["_qa_i"])], bf)
	ai._apply_orders()
	await _run_ai(45.0, func(_t: float): pass)
	var errs: Array = []
	for e4 in plan:
		var c: Vector3 = ai._squad_centroid((e4[0] as Dictionary)["members"])
		var p4: Vector3 = slots[int((e4[0] as Dictionary)["_qa_i"])]
		errs.append(snappedf(Vector2(c.x - p4.x, c.z - p4.z).length(), 0.1))
		print("    %s: до места %.1f м, роль %s, жив %d" % [String(e4[2]), errs.back(), String((e4[0] as Dictionary)["role"]), ((e4[0] as Dictionary)["members"] as Array).size()])
	# Вердикт — по пехоте первой линии: стрелков ведёт своя механика линии
	# стрельбы (archer_fire_line), конницу — свой командир
	var inf: Array = []
	for k5 in range(plan.size()):
		if String(plan[k5][2]) in ["spearman", "warrior", "swordsman"]:
			inf.append(errs[k5])
	inf.sort()
	errs.sort()
	var med: float = float(inf[inf.size() / 2])
	print("  через 45 с: отклонение центров от мест %s м, пехота %s" % [str(errs), str(inf)])
	verdict("B5 пехота блока встала по схеме: медиана отклонения %.1f м (≤ 3), худший %.1f (≤ 6)" % [med, float(inf.back())],
		med <= 3.0 and float(inf.back()) <= 6.0)
	_kill_all()
	await pframes(5)

# ═════════════════════════════════════════════════════════════════════════════
# C. ПРИОРИТЕТЫ ЦЕЛЕЙ ПО РОДАМ
# ═════════════════════════════════════════════════════════════════════════════
func _c_prio() -> void:
	print("\n═════ C. Приоритеты целей (red_target_prio) ═════")
	_kill_all()
	await pframes(3)
	var spot: Vector3 = _field_spot((castle.global_position + ai._player_base_pos()) * 0.5 + Vector3(40.0, 0.0, 0.0))
	_clear(spot, 70.0)
	await pframes(3)
	_freeze_strangers()
	# Чужие отряды по кругу 18-26 м: ближайший — тот, кого роду НЕ надо
	var foes := {}
	var kinds := ["warrior", "spearman", "archer", "horseman", "swordsman"]
	for i in range(kinds.size()):
		var a: float = float(i) * TAU / float(kinds.size())
		var at: Vector3 = GameManager.land_target(spot + Vector3(cos(a), 0.0, sin(a)) * (18.0 + 2.0 * float(i)))
		var s: Array = _squad(kinds[i], at, 6, P)
		for u in s[1]:
			(u as Unit).set_tick(false)
		foes[kinds[i]] = s[1]
	await pframes(4)
	# Ожидания: род красного → класс (stat_id первого в классе) цели
	var expect := {
		"swordsman": "spearman", "warrior": "spearman", "horseman": "archer",
		"spearman": "horseman",
	}
	for fk in foes:
		var f0: Unit = (foes[fk] as Array)[0]
		print("  чужой %s: %.1f м, класс %d, в группе игрока %s, жив %s" % [fk, f0.global_position.distance_to(spot),
			f0._prio_class_cached(), str(f0.is_in_group("player_units")), str(not f0.is_dead())])
	for knob in [true, false]:
		_Opt.red_target_prio = knob
		for uid in expect:
			# Ближайший к отряду — warrior (на 18 м): отдаём его плану как «выбранную»
			var near_u: Unit = (foes["warrior"] as Array)[0]
			if uid == "warrior":
				near_u = (foes["archer"] as Array)[0]
			var got: Node3D = ai._prio_prey(String(uid), spot, near_u) if knob else near_u
			var gid: String = (got as Unit).stat_id if got is Unit else "?"
			if knob:
				verdict("C1 план %s: цель %s (ждём %s)" % [uid, gid, expect[uid]], gid == String(expect[uid]))
		# Ядро: боец красного выбирает цель сам, враги на равных 3 м
		var probe_kinds := {"swordsman": "spearman", "spearman": "horseman"}
		for uid2 in probe_kinds:
			var me: Array = _squad(String(uid2), spot + Vector3(0.0, 0.0, 60.0), 1, R)
			var mu: Unit = (me[1] as Array)[0]
			# Свой такт выключен: боец, сам взявший цель, добавил бы ей штраф
			# толпы (_attackers) — замер шёл бы не по таблице
			mu.set_tick(false)
			var c0: Vector3 = mu.global_position
			var near2: Array = _squad("warrior", c0 + Vector3(2.6, 0.0, 0.0), 1, P)
			var pri2: Array = _squad(String(probe_kinds[uid2]), c0 + Vector3(-3.4, 0.0, 0.0), 1, P)
			# Точно на заданных дистанциях (раскладка отряда сдвигает первого бойца)
			_place_at((near2[1] as Array)[0], c0 + Vector3(2.6, 0.0, 0.0))
			_place_at((pri2[1] as Array)[0], c0 + Vector3(-3.4, 0.0, 0.0))
			for f in (near2[1] as Array) + (pri2[1] as Array):
				(f as Unit).set_tick(false)
				(f as Unit).sync_row()
			mu.sync_row()
			await pframes(3)
			mu._soa_push_stats()
			var pick: Node3D = mu._find_nearest_enemy_in_range(6.0, "qa")
			var pid: String = (pick as Unit).stat_id if pick is Unit else "нет"
			print("  [%s] ядро: %s выбрал %s (рядом warrior 2.6 м, %s 3.4 м), режим %d" % [
				"вкл" if knob else "выкл", uid2, pid, probe_kinds[uid2], mu.target_prio_mode()])
			if knob:
				verdict("C2 ядро: %s бьёт %s, а не ближайшего" % [uid2, probe_kinds[uid2]], pid == String(probe_kinds[uid2]))
			else:
				verdict("C0 ручка выкл: %s бьёт ближайшего (warrior)" % uid2, pid == "warrior")
			for x in (me[1] as Array) + (near2[1] as Array) + (pri2[1] as Array):
				if is_instance_valid(x):
					(x as Unit).take_damage(1.0e12)
			await pframes(3)
	_Opt.red_target_prio = true
	_kill_all()
