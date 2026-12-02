extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_am_ford_all — [A] ВСЕЙ АРМИИ У БРОДА ДОХОДИТ ДО КАЖДОГО ОТРЯДА
## (ТЗ 23.11.2026, жалоба Б)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: у брода [A] всей армии — часть отрядов пошла, часть ВСТАЛА на броде.
## Сцена: брод Main.ford_point(), SQUADS отрядов разных родов (копейщики,
## мечники, лучники, двуручники, конница, монахи) на своём берегу, на откосе и
## В САМОМ РУСЛЕ; половина — в «Защите». Выделены все, один [A] в точку за
## рекой (тот же вход, что у клика: SquadCommander.attack_move). Раз в 0.5 с —
## центр каждого отряда; через CHECK_SEC отряд «пошёл», если центр сдвинулся к
## цели ≥ GO_M (или дошёл). Не пошедшие печатаются с разбором: режим [A],
## запись командира, очередь раздачи, состояния бойцов, точка хода, пост.
##   B1 — все отряды поставлены командиром на учёт [A];
##   B2 — 100 % боевых отрядов пошли к цели за CHECK_SEC (монахи держатся сзади);
##   B3 — за LIMIT_SEC ≥ 95 % бойцов на том берегу (кроме монахов — те
##        держатся сзади);
##   B4 — никто не стоит в глубокой воде к концу;
##   B5 — (бой по [A] и монахи не в счёт) ни один отряд не стоит в русле (полоса реки) дольше STAND_SEC подряд.
## По умолчанию армия — горячая группа Ctrl+1 со схемой (grp=1) и с ордой (foes=1).
## Запуск: godot --headless --path . res://qa_am_ford_all/Test.tscn [-- squads=18 men=30 grp=0|1 foes=0|1 knob=…]

const P := Constants.FACTION_PLAYER
const CHECK_SEC := 12.0
const LIMIT_SEC := 70.0
const GO_M := 6.0
const STAND_SEC := 6.0

const _SafetyC := preload("res://scripts/qa/SafetyCounters.gd")
var _sc0: Dictionary = {}
var main = null
var sm = null
var cmd = null
var _pass := 0
var _fail := 0
var _done := false
var _log: Array = []
var SQUADS := 18
var MEN := 30
## foes=1 — орда на том берегу и в русле (бой на броде в миг клика)
var FOES := 1
## grp=1 — армия выделена горячей группой Ctrl+1 со схемой (линия держит фронт)
var GRP := 1
## trace=N — посекундная трасса N-го отряда (с нуля) у командира
var TRACE := -1
## stale=1 — отрядам, чей марш ещё в очереди раздачи, дать настоящий ответный удар
## (command_attack forced, как squad_counter_charge); stale=2 — поднять player_gen
## (как это делает ответный удар command_attack forced): запись очереди
## отсекает их — воспроизведение «встали в броде» без случайности стычки
var STALE := 0
var _foe_men: Array = []
## Роды по кругу; монах — опорный (не боец)
const KINDS := ["spearman", "warrior", "archer", "spearman", "swordsman", "horseman",
	"spearman", "archer", "warrior", "monk"]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("squads="):
			SQUADS = int(s.substr(7))
		elif s.begins_with("men="):
			MEN = int(s.substr(4))
		elif s.begins_with("foes="):
			FOES = int(s.substr(5))
		elif s.begins_with("grp="):
			GRP = int(s.substr(4))
		elif s.begins_with("stale="):
			STALE = int(s.substr(6))
		elif s.begins_with("trace="):
			TRACE = int(s.substr(6))
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		if not _done:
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

func _finish() -> void:
	if _done:
		return
	_done = true
	print(_SafetyC.line(_sc0, sm))
	print("\n═════ ИТОГ qa_am_ford_all: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

## Отряд дерётся: больше половины живых в ATTACKING с целью на длине оружия
func _fighting(sid: int) -> bool:
	var ms: Array = _members(sid)
	if ms.is_empty():
		return false
	var k := 0
	for u in ms:
		var un := u as Unit
		var tg = un.attack_target
		if un.state == Unit.State.ATTACKING and tg != null and is_instance_valid(tg) 				and un.global_position.distance_to((tg as Node3D).global_position) <= un.attack_range + 1.0:
			k += 1
	return k * 2 > ms.size()

func _nearest_foe(u: Unit) -> Unit:
	var best: Unit = null
	var bd := INF
	for g in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		if not is_instance_valid(g) or not (g is Unit) or (g as Unit).is_dead():
			continue
		var d: float = (g as Unit).global_position.distance_to(u.global_position)
		if d < bd:
			bd = d
			best = g as Unit
	return best

func _members(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	sm = main.selection_manager
	cmd = sm.squad_commander()
	_sc0 = _SafetyC.snap(sm)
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
	# Площадка: чужие, овцы и деревья у брода — долой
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
	# Отряды сеткой: колонки по X от берега до середины русла, ряды по Z
	var sids: Array = []
	var all: Array = []
	var cols_x := [ax - 46.0, ax - 36.0, ax - 26.0, ax - band - 2.0, ax - 4.0, ax + 3.0]
	var rows_z := [fz - 12.0, fz, fz + 12.0]
	var k := 0
	for ci in range(cols_x.size()):
		for ri in range(rows_z.size()):
			if k >= SQUADS:
				break
			var kind: String = String(KINDS[k % KINDS.size()])
			var sid: int = GameManager.new_squad(P, kind)
			var n: int = MEN if kind != "monk" else 8
			var cols := 6
			var sp: float = 0.9 * (2.2 if kind == "horseman" else 1.0)
			for i in range(n):
				var px: float = float(cols_x[ci]) - float(i / cols) * sp
				var pz: float = float(rows_z[ri]) + (float(i % cols) - 2.5) * sp
				var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
				u.faction = P
				main.world_add(u)
				u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
				u.sync_row()
				u.post_pos = u.global_position
				GameManager.add_to_squad(sid, u)
				all.append(u)
			sids.append(sid)
			k += 1
	await pframes(20)
	# Орда: три отряда на том берегу и два в русле — бой уже идёт в миг клика
	if FOES > 0:
		var spots := [Vector3(ax + 30.0, 0, fz - 10.0), Vector3(ax + 30.0, 0, fz), Vector3(ax + 30.0, 0, fz + 10.0),
			Vector3(ax + 8.0, 0, fz - 12.0), Vector3(ax + 8.0, 0, fz + 12.0)]
		for q in range(spots.size()):
			var gsid: int = GameManager.new_squad(Constants.FACTION_GOBLIN, "goblin_spearman")
			var nn: int = 20 if q < 3 else 15
			for i2 in range(nn):
				var sp2: Vector3 = (spots[q] as Vector3) + Vector3(float(i2 / 5) * 0.9, 0.0, (float(i2 % 5) - 2.0) * 0.9)
				var g: Unit = Building.PRELOAD_SCENES["goblin_spearman"].instantiate()
				g.faction = Constants.FACTION_GOBLIN
				main.world_add(g)
				g.global_position = Vector3(sp2.x, GameManager.get_terrain_height(sp2.x, sp2.z), sp2.z)
				g.sync_row()
				g.post_pos = g.global_position
				GameManager.add_to_squad(gsid, g)
				_foe_men.append(g)
		await pframes(120)
	# Половина отрядов — в «Защиту» (кнопкой, как игрок), остальные — «вольно»
	for j in range(sids.size()):
		if j % 2 == 0:
			sm.select_units(_members(int(sids[j])))
			await pframes(1)
			sm.set_selection_stance("defense")
	await pframes(60)
	sm.select_units(all)
	await pframes(2)
	if GRP > 0:
		sm._save_group(0)
		await pframes(2)
		print("  горячая группа Ctrl+1: схема на %d отрядов, совпадает с выделением: %s" % [
			(sm._group_layouts[0] as Dictionary).size(), str(sm.current_group_index() == 0)])
	var dest := Vector3(ax + 55.0, 0.0, fz)
	var c0: Dictionary = {}
	for sid in sids:
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		c0[int(sid)] = Vector3(c.x, 0.0, c.y)
	var n_reg: int = cmd.attack_move(sm, dest)
	sm.clear_selection()
	var reg := 0
	for sid in sids:
		if cmd.is_attack_moving(int(sid)):
			reg += 1
	print("  брод x=%.1f z=%.1f; отрядов %d (бойцов %d); [A] поставил на учёт %d, в режиме сразу %d; в очереди раздачи %d записей" % [
		ax, fz, sids.size(), all.size(), n_reg, reg, sm._order_q.size()])
	verdict("B1 все отряды на учёте [A]", reg == sids.size(), "%d из %d" % [reg, sids.size()])
	if STALE > 0:
		var bumped: Array = []
		for sid in sids:
			if not sm.order_pending(int(sid)):
				continue
			var near_ford: bool = false
			for u in _members(int(sid)):
				if absf((u as Unit).global_position.x - ax) < band + 8.0:
					near_ford = true
					break
			if not near_ford:
				continue
			# stale=1 — настоящий ответный удар: command_attack(враг, forced,
			# charge), как GameManager.squad_counter_charge; stale=2 — прямая
			# порча player_gen (старая модель сбоя)
			var foe: Unit = _nearest_foe(_members(int(sid))[0] as Unit) if STALE == 1 else null
			for u in _members(int(sid)):
				if STALE == 1:
					if foe != null:
						(u as Unit).command_attack(foe, true, true)
				else:
					(u as Unit).player_gen += 1
			bumped.append(int(sid))
		print("  stale=%d: ответный удар/порча номера у отрядов в очереди %s" % [STALE, str(bumped)])
	var t := 0.0
	var went: Dictionary = {}
	var progress: Dictionary = {}
	var still: Dictionary = {}      # sid → [центр, с какой секунды стоит в русле]
	var worst_stand: Dictionary = {}
	var fought_t: Dictionary = {}   # sid → секунд в бою по [A]
	while t < LIMIT_SEC:
		await pframes(30)
		t += 0.5
		for sid in sids:
			var c1: Vector2 = GameManager.squad_centre_xz(int(sid))
			if not c1.is_finite():
				continue
			var p0: Vector3 = c0[int(sid)]
			var to: Vector3 = (dest - p0)
			to.y = 0.0
			var dir: Vector3 = to.normalized()
			var pr: float = (c1.x - p0.x) * dir.x + (c1.y - p0.z) * dir.z
			progress[int(sid)] = pr
			# Стоит в русле: центр в полосе реки и не сдвинулся на 1 м
			var in_band: bool = absf(c1.x - main.river_x(c1.y)) < band
			# Ведёт бой по [A] (большинство бьёт цель на длине оружия) — это
			# исполнение приказа, а не стоянка: стрелки бьют гоблинов в русле
			if _fighting(int(sid)):
				fought_t[int(sid)] = float(fought_t.get(int(sid), 0.0)) + 0.5
				if not went.has(int(sid)):
					went[int(sid)] = t
				still.erase(int(sid))
				continue
			var rec: Variant = still.get(int(sid))
			if in_band and rec != null and Vector2(c1.x - (rec as Array)[0].x, c1.y - (rec as Array)[0].y).length() < 1.0:
				var ws: float = t - float((rec as Array)[1])
				if ws >= STAND_SEC and float(worst_stand.get(int(sid), 0.0)) < STAND_SEC:
					print("  t=%.1f отряд %d стоит в русле %.1f с:" % [t, int(sid), ws])
					_diag(int(sid), dest, pr)
				worst_stand[int(sid)] = maxf(float(worst_stand.get(int(sid), 0.0)), ws)
			elif in_band:
				still[int(sid)] = [c1, t]
			else:
				still.erase(int(sid))
			if pr >= GO_M or Vector2(c1.x - dest.x, c1.y - dest.z).length() < 8.0:
				if not went.has(int(sid)):
					went[int(sid)] = t
		if t == CHECK_SEC:
			var stalled: Array = []
			for sid in sids:
				if not went.has(int(sid)) and GameManager.squad_type(int(sid)) != "monk":
					stalled.append(int(sid))
			print("  t=%.1f пошли %d из %d; не пошли: %s" % [t, went.size(), sids.size(), str(stalled)])
			for sid_s in stalled:
				_diag(int(sid_s), dest, float(progress.get(int(sid_s), 0.0)))
			verdict("B2 100 %% отрядов пошли к цели за %.0f с" % CHECK_SEC, stalled.is_empty(),
				"не пошли %d: %s" % [stalled.size(), str(stalled)])
		if TRACE >= 0 and TRACE < sids.size() and int(t * 2.0) % 2 == 0:
			var tsid: int = int(sids[TRACE])
			var te: Variant = cmd._am.get(tsid)
			var tc: Vector2 = GameManager.squad_centre_xz(tsid)
			var pc: Vector3 = cmd._posts_centre(tsid, Vector3.INF)
			var tm: Array = _members(tsid)
			var sts := ""
			if te != null:
				var ted: Dictionary = te
				sts = "dest=(%.1f,%.1f) fight=%s arr=%s lost_n=%s stall_n=%s hold=%s" % [(ted["dest"] as Vector3).x, (ted["dest"] as Vector3).z,
					str(ted.get("fighting")), str(ted.get("arrived", false)), str(ted.get("lost_n", 0)), str(ted.get("stall_n", 0)), str(ted.get("hold"))]
			print("    ТРАССА t=%.1f отряд %d: центр (%.1f,%.1f) посты (%.1f,%.1f) стойка %s [A]=%s %s; lost_fits %d passed %d stall %d ret_fwd %d lost_re %d resumes %d leash %d" % [
				t, tsid, tc.x, tc.y, pc.x, pc.z, (tm[0] as Unit).stance if not tm.is_empty() else "-", str(cmd.is_attack_moving(tsid)), sts,
				int(cmd.lost_fits), int(cmd.passed_dest), int(cmd.stall_resumes), int(cmd.returns_fwd), int(cmd.lost_reissued), int(cmd.resumes), int(cmd.leash_breaks)])
		if int(t * 2.0) % 20 == 0:
			var row := ""
			for sid in sids:
				row += " %d:%.0f%s" % [int(sid), float(progress.get(int(sid), 0.0)), "A" if cmd.is_attack_moving(int(sid)) else "-"]
			print("    t=%4.1f%s" % [t, row])
	var crossed := 0
	var tot := 0
	var wet := 0
	var left: Array = []
	for sid in sids:
		var kind2: String = GameManager.squad_type(int(sid))
		for m in _members(int(sid)):
			var p: Vector3 = (m as Unit).global_position
			if main.is_water(p.x, p.z):
				wet += 1
			if kind2 == "monk":
				continue
			tot += 1
			if p.x > main.river_x(p.z) + band:
				crossed += 1
			elif not left.has(int(sid)):
				left.append(int(sid))
	print("  к %.0f с: на том берегу %d из %d бойцов; не перешли целиком отряды %s; в глубокой воде %d" % [t, crossed, tot, str(left), wet])
	for sid_l in left:
		_diag(int(sid_l), dest, float(progress.get(int(sid_l), 0.0)))
	verdict("B3 ≥ 95 %% бойцов на том берегу за %.0f с" % LIMIT_SEC, crossed * 100 >= tot * 95, "%d из %d" % [crossed, tot])
	verdict("B4 в глубокой воде к концу никого (≤ 1)", wet <= 1, "%d" % wet)
	var stood: Array = []
	for sid_w in worst_stand:
		if float(worst_stand[sid_w]) >= STAND_SEC:
			# Монахи держатся за отрядами-пациентами и ждут их у берега — не в счёт
			if GameManager.squad_type(int(sid_w)) == "monk":
				print("  монах %d ждал у русла %.1f с (поддержка, не в счёт)" % [int(sid_w), float(worst_stand[sid_w])])
				continue
			stood.append("%d:%.1fс" % [int(sid_w), float(worst_stand[sid_w])])
	print("  вели бой (с): %s" % str(fought_t))
	print("  стояли в русле ≥ %.0f с подряд: %s; остановок «линия держит фронт» %d; марш из очереди выброшен (am_landed_guard) %d" % [STAND_SEC, str(stood), int(cmd.line_halts), int(cmd.get("landed_lost") if cmd.get("landed_lost") != null else -1)])
	verdict("B5 ни один отряд не стоит в русле ≥ %.0f с подряд" % STAND_SEC, stood.is_empty(), str(stood))
	_finish()

func _diag(sid: int, dest: Vector3, pr: float) -> void:
	var men: Array = _members(sid)
	var st: Dictionary = {}
	var stance := ""
	var mv := 0
	var lock := 0
	var mt_far := 0
	var ret := 0
	var pan := 0
	var gar := 0
	var mt := Vector3.ZERO
	for m in men:
		var u := m as Unit
		var sn: String = Unit.State.keys()[u.state]
		st[sn] = int(st.get(sn, 0)) + 1
		stance = u.stance
		if u._mv_moving:
			mv += 1
		if u.target_lock:
			lock += 1
		if u.retreating:
			ret += 1
		if u._panicked:
			pan += 1
		if u.garrisoned:
			gar += 1
		mt += u.move_target
		if Vector2(u.move_target.x - dest.x, u.move_target.z - dest.z).length() > 25.0:
			mt_far += 1
	if not men.is_empty():
		mt /= float(men.size())
	var e: Variant = cmd._am.get(sid)
	var es := "нет записи"
	if e != null:
		var ed: Dictionary = e
		es = "line=%s fighting=%s arrived=%s dest_pending=%s dest=(%.0f,%.0f) foe=%s bld=%s" % [str(ed.get("line", false)), str(ed.get("fighting")), str(ed.get("arrived", false)),
			str(ed.has("dest_pending")), (ed["dest"] as Vector3).x, (ed["dest"] as Vector3).z, str(ed.get("foe") != null), str(ed.get("bld") != null)]
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	print("    отряд %d %s (%s, %d бойцов): продвинулся %.1f м, центр (%.0f,%.0f), [A]=%s {%s}; очередь раздачи %s, в очереди командира %s; состояния %s, идут %d, точка хода средн. (%.0f,%.0f), точка хода не у цели %d, замок %d, отход %d, паника %d, гарнизон %d, без управления %s, в бою %s" % [
		sid, GameManager.squad_type(sid), stance, men.size(), pr, c.x, c.y, str(cmd.is_attack_moving(sid)), es,
		str(sm.order_pending(sid)), str(cmd._has_pending(sid)), str(st), mv, mt.x, mt.z, mt_far, lock, ret, pan, gar,
		str(GameManager.squad_no_control(sid)) if GameManager.has_method("squad_no_control") else "?",
		str(GameManager.squad_in_combat(sid))])
