extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_defense_forest — «ЗАЩИТА» У КРОМКИ ЛЕСА ПОД [A] И ПКМ (ТЗ 23.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: отряды стояли в «Защите» у края леса, пошли гоблины, дали [A] —
## копейщики застряли в деревьях; переключили на «Вольно» — тут же обошли
## деревья и пошли в бой.
## Сцена: ровное поле, роща — ядро из лес-стены (FOREST_WALL, непроходимо) и
## кромка из проходимых стволов (FOREST_DECOR); 3 отряда копейщиков + 1
## мечников по 30 стоят в 3-5 м от кромки фронтом на рощу; за рощей 3 отряда
## гоблинов-копейщиков. Каждый случай — та же сцена, меняется стойка и приказ:
##   DA — «Защита» + [A] (SquadCommander.attack_move) в точку за гоблинами;
##   EA — «Вольно» + [A] — эталон;
##   DR — «Защита» + ПКМ по гоблину (путь _handle_right_click: подход строем
##        _fa_decide/_fa_start или command_attack с замком);
##   ER — «Вольно» + ПКМ — эталон;
## Метрики (раз в 0.5 с игровых): «застрял» — жив, враги живы, ближе
##   (длина оружия + 1.5 м) чужого нет, за последние 3 с сдвиг < STUCK_M, И
##   рядом лесное препятствие (ствол или ForestAt ближе FOREST_R), И не в
##   законном ожидании (стоит в коробке; за спиной своего ближе ALLY_AHEAD_M;
##   цель погибла и ищет новую < LOST_GRACE
##   с). Сырая мера без этих оговорок печатается справкой: на исходе боя она
##   считала толпу у последних гоблинов (ТЗ 23.11.2026); пик
##   доли застрявших и доля боец-замеров; «в лесу» — стоит в ForestAt; время
##   контакта каждого отряда (первый боец бьёт гоблина на длине оружия + 1 м).
## Вердикты (для D против E того же приказа):
##   1 пик застрявших в «Защите» ≤ STUCK_PEAK_MAX и ≤ «Вольно» + 10 п.п.;
##   2 все отряды «Защиты» вошли в контакт за LIMIT_SEC;
##   3 медиана времени контакта «Защиты» ≤ «Вольно» × 1.3 + 3 с;
##   4 никто не стоит в непроходимом лесу (ForestAt) к концу;
##   5 худший отряд «Защиты» в контакте ≤ «Вольно» × 1.5 + 5 с (мечники под
##     стеной щитов — справкой: их подход медленнее по замыслу, wall_charge).
## Запуск: godot --headless --path . res://qa_defense_forest/Test.tscn [-- only=DA,EA,DR,ER knob=…]

const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const LIMIT_SEC := 45.0
const STUCK_M := 0.4
const STUCK_WIN := 3.0
const STUCK_PEAK_MAX := 0.10
## Уточнённая мера «застрял» (ТЗ 23.11.2026): лесное препятствие ближе FOREST_R;
## без живой цели первые LOST_GRACE с — поиск новой, не застрял
const FOREST_R := 2.0
const LOST_GRACE := 2.0
## Свой впереди ближе — стоит в очереди за спинами, не застрял в лесу
const ALLY_AHEAD_M := 1.0
const SQ_N := 30
const SQ_COLS := 10
## Гоблины за рощей: ближе PLAYER_FA_DIST (22 м) от центров наших — ПКМ идёт
## прямым приказом атаки, без подхода строем (как у кромки в партии)
var GOB_X := 9.0
## trace=N — посекундная трасса N-го нашего отряда (с нуля)
var TRACE := -1

var main = null
var sm = null
var cmd = null
var _pass := 0
var _fail := 0
var _done := false
var _log: Array = []
var _c: Vector3 = Vector3.INF
var _only: Array = ["DA", "EA", "DR", "ER"]
var _res: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="):
			_only = Array(s.substr(5).split(","))
		elif s.begins_with("trace="):
			TRACE = int(s.substr(6))
		elif s.begins_with("gob_x="):
			GOB_X = float(s.substr(6))
	call_deferred("_run")
	get_tree().create_timer(1200.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 1200 с")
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
	print("\n═════ ИТОГ qa_defense_forest: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _free_rect(cx: float, cz: float, hx: float, hz: float) -> bool:
	var x: float = cx - hx
	while x <= cx + hx:
		var z: float = cz - hz
		while z <= cz + hz:
			if not GameManager.is_passable(x, z) or GameManager.army.forest_at(x, z) \
					or GameManager.is_water(x, z):
				return false
			z += 4.0
		x += 4.0
	return true

func _find_area(hx: float, hz: float) -> Vector3:
	var lx: float = float(GameManager.map_lim_x) - hx - 6.0
	var lz: float = float(GameManager.map_lim_z) - hz - 6.0
	var cands: Array = []
	var x: float = -lx
	while x <= lx:
		var z: float = -lz
		while z <= lz:
			cands.append(Vector3(x, absf(x) + absf(z), z))
			z += 8.0
		x += 8.0
	cands.sort_custom(func(a, b): return (a as Vector3).y < (b as Vector3).y)
	for c in cands:
		if _free_rect((c as Vector3).x, (c as Vector3).z, hx, hz):
			return Vector3((c as Vector3).x, 0.0, (c as Vector3).z)
	return Vector3.INF

## Роща: ядро-стена по эллипсу rx × rz (шаг 1.6 м), кромка — проходимые стволы
## в полосе 0.8-4.5 м снаружи ядра (шаг ~2.6 м, сеяно)
func _plant_grove() -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n := 0
	var rx := 5.0
	var rz := 13.0
	var x := -rx
	while x <= rx:
		var z := -rz
		while z <= rz:
			if (x * x) / (rx * rx) + (z * z) / (rz * rz) <= 1.0:
				main._plant_tree(Vector2(_c.x + x + rng.randf_range(-0.3, 0.3), _c.z + z + rng.randf_range(-0.3, 0.3)),
					ResourceNode.FOREST_WALL, 1.0)
				n += 1
			z += 1.6
		x += 1.6
	var k := 0
	while k < 70:
		k += 1
		var ang: float = rng.randf_range(0.0, TAU)
		var extra: float = rng.randf_range(0.8, 4.5)
		var px: float = cos(ang) * (rx + extra)
		var pz: float = sin(ang) * (rz + extra)
		main._plant_tree(Vector2(_c.x + px, _c.z + pz), ResourceNode.FOREST_DECOR, rng.randf_range(0.8, 1.1))
		n += 1
	return n

func _mk(fac: int, kind: String, at: Vector3, n: int, cols: int, face_x: float) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	var scene: PackedScene = Building.PRELOAD_SCENES[kind]
	for i in range(n):
		var u: Unit = scene.instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(-face_x * float(i / cols) * 0.8, 0.0, (float(i % cols) - float(cols - 1) * 0.5) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _wipe(sids: Array) -> void:
	for sid in sids:
		for u in _members(int(sid)):
			(u as Unit).set_tick(false)
			(u as Unit).take_damage(1.0e9, null)

func _run() -> void:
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
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u):
			(u as Unit).set_tick(false)
	_c = _find_area(50.0, 34.0)
	if _c == Vector3.INF:
		_c = _find_area(44.0, 30.0)
	if _c == Vector3.INF:
		verdict("A0 нашлась чистая площадка", false)
		_finish()
		return
	# Чужие и овцы с площадки — долой (ловушка «стенд на случайной карте»)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(_c) < 90.0:
				if u is Unit:
					(u as Unit).set_tick(false)
					(u as Unit).take_damage(1.0e9, null)
				else:
					u.queue_free()
	var rebuilds0: int = GameManager.forest_nav_rebuilds
	var trees: int = _plant_grove()
	var wait := 0
	while GameManager.forest_nav_rebuilds == rebuilds0 and wait < 600:
		await pframes(5)
		wait += 5
	await pframes(10)
	print("  площадка: центр рощи %.1f, %.1f; стволов %d; зерно %d; пересборок сетки %d" % [
		_c.x, _c.z, trees, int(main.world_seed), GameManager.forest_nav_rebuilds - rebuilds0])
	verdict("A1 ядро рощи непроходимо (ForestAt)", GameManager.army.forest_at(_c.x, _c.z)
		and GameManager.army.forest_at(_c.x, _c.z + 8.0))
	for tag in _only:
		await _case(String(tag))
	_judge("A", "DA", "EA")
	_judge("R", "DR", "ER")
	_finish()

func _case(tag: String) -> void:
	var defense: bool = tag.begins_with("D")
	var rmb: bool = tag.ends_with("R")
	print("\n═════ %s: %s + %s ═════" % [tag, "ЗАЩИТА" if defense else "ВОЛЬНО", "ПКМ по гоблину" if rmb else "[A] за рощу"])
	# Наши — фронтом на рощу (+X), передняя шеренга в 3-5 м от кромки
	var sids: Array = []
	var kinds := ["spearman", "spearman", "warrior", "spearman"]
	var zs := [-15.0, -5.0, 5.0, 15.0]
	for i in range(4):
		sids.append(_mk(F, String(kinds[i]), Vector3(_c.x - 11.0, 0.0, _c.z + float(zs[i])), SQ_N, SQ_COLS, 1.0))
	var gs: Array = []
	for j in range(3):
		gs.append(_mk(G, "goblin_spearman", Vector3(_c.x + GOB_X, 0.0, _c.z + float(j - 1) * 10.0), 20, 10, -1.0))
	await pframes(10)
	var all: Array = []
	for sid in sids:
		all.append_array(_members(int(sid)))
	sm.select_units(all)
	await pframes(2)
	sm.set_selection_stance("defense" if defense else "attack")
	await pframes(90)
	var st0: String = String((all[0] as Unit).stance)
	var foes: Array = []
	for g in gs:
		foes.append_array(_members(int(g)))
	if rmb:
		var victim: Unit = foes[foes.size() / 2]
		cmd._cancel_for_selection(sm)
		var front: Dictionary = sm.frontline_targets(victim)
		if _OptRef.click_target_all:
			front.clear()
		var fa_dec: Dictionary = {}
		var fa_men: Dictionary = {}
		for u in all:
			var sid_u: int = (u as Unit).squad_id
			var t3: Node3D = front.get(sid_u, victim)
			var fa_pt: Variant = sm._fa_decide(sid_u, t3, fa_dec) if _OptRef.player_form_approach else null
			if fa_pt != null:
				if not fa_men.has(sid_u):
					fa_men[sid_u] = []
				(fa_men[sid_u] as Array).append(u)
			else:
				(u as Unit).command_attack(t3, true, true, true)
		for sid_f in fa_men:
			sm._fa_start(int(sid_f), fa_men[sid_f] as Array, victim, fa_dec[sid_f] as Vector3)
	else:
		cmd.attack_move(sm, Vector3(_c.x + GOB_X + 22.0, 0.0, _c.z))
	await pframes(2)
	var st1: String = String((all[0] as Unit).stance)
	print("  стойка до приказа %s, после приказа %s; [A] у отрядов: %s" % [st0, st1,
		str(sids.map(func(s): return cmd.is_attack_moving(int(s))))])
	var hist: Dictionary = {}          # id → Array[Vector3] позиций по замерам
	var t := 0.0
	var contact: Array = [-1.0, -1.0, -1.0, -1.0]
	var peak := 0.0
	var peak_t := 0.0
	var stuck_sum := 0
	var tot_sum := 0
	var stuck_dump: Array = []
	var raw_peak := 0.0
	var raw_peak_t := 0.0
	var raw_why: Dictionary = {}      # сырые «застрявшие» по причине (боец-замеры)
	var lost_t: Dictionary = {}       # id → с какой секунды без живой цели
	var win: int = int(STUCK_WIN / 0.5)
	while t < LIMIT_SEC:
		await pframes(30)
		t += 0.5
		var alive_f: Array = []
		for f in foes:
			if is_instance_valid(f) and not (f as Unit).is_dead():
				alive_f.append(f)
		var stuck := 0
		var raw_stuck := 0
		var tot := 0
		for i in range(sids.size()):
			for m in _members(int(sids[i])):
				var u := m as Unit
				var p: Vector3 = u.global_position
				var id: int = u.get_instance_id()
				if not hist.has(id):
					hist[id] = []
				var h: Array = hist[id]
				h.append(p)
				if contact[i] < 0.0 and u.attack_target != null and is_instance_valid(u.attack_target) \
						and u.attack_target is Unit and (u.attack_target as Unit).faction == G \
						and p.distance_to((u.attack_target as Node3D).global_position) <= u.attack_range + 1.0:
					contact[i] = t
				if alive_f.is_empty() or h.size() <= win:
					continue
				var near := false
				var lim: float = u.attack_range + 1.5
				for f2 in alive_f:
					if p.distance_to((f2 as Node3D).global_position) <= lim:
						near = true
						break
				# Живой приказ: идёт, подходит к цели (в «Защите» — ход стены к
				# точке приказа), отряд под [A]. Фаланга, дошедшая до точки
				# приказа и стоящая по стойке, — не застрявшая
				var live: bool = u.state == Unit.State.MOVING or cmd.is_attack_moving(int(sids[i])) 					or (u.state == Unit.State.ATTACKING and u.attack_target != null 						and (u.stance != "defense" or (u._attack_is_forced and u._hold_goal_set)))
				if not live:
					continue
				tot += 1
				var p0: Vector3 = h[h.size() - 1 - win]
				# Цель погибла/пропала — ищет новую: первые LOST_GRACE с это не застрял
				var tg_ok: bool = u.attack_target != null and is_instance_valid(u.attack_target) \
					and not (u.attack_target is Unit and (u.attack_target as Unit).is_dead())
				if tg_ok:
					lost_t.erase(id)
				elif not lost_t.has(id):
					lost_t[id] = t
				if not near and Vector2(p.x - p0.x, p.z - p0.z).length() < STUCK_M:
					raw_stuck += 1
					# ── УТОЧНЁННАЯ МЕРА (ТЗ 23.11.2026): застрял В ЛЕСУ ─────────
					# Сырая мера считала и толпу у последних гоблинов на исходе
					# боя: стоят за спинами своих, ждут место в коробке, цель
					# только что погибла. Застрявшим в деревьях считается лишь
					# тот, у кого рядом лесное препятствие (ствол ближе FOREST_R
					# или закрытая лесом точка на кольце), и кто не в законном
					# ожидании: место в коробке, поиск новой цели < LOST_GRACE с
					var why_ok := ""
					if u._box_on and not u._box_moving:
						why_ok = "коробка"
					elif lost_t.has(id) and t - float(lost_t[id]) < LOST_GRACE:
						why_ok = "ищет цель"
					elif not _forest_near(p):
						why_ok = "не у леса"
					elif _ally_ahead(u, p):
						why_ok = "за спиной своих"
					raw_why[why_ok if why_ok != "" else "у леса"] = int(raw_why.get(why_ok if why_ok != "" else "у леса", 0)) + 1
					if why_ok != "":
						continue
					stuck += 1
					if stuck_dump.size() < 10 and t >= 6.0:
						stuck_dump.append("t=%.1f отр%d %s (%.1f,%.1f) сост %s стена=%s идёт=%s лес=%s ствол<1.5=%s цель=%s замок=%s [A]=%s стойка=%s mt=(%.1f,%.1f) post=(%.1f,%.1f)" % [
							t, i, u.stat_id, p.x - _c.x, p.z - _c.z, Unit.State.keys()[u.state], str(u._hold_goal_set), str(u._mv_moving),
							str(GameManager.army.forest_at(p.x, p.z)), str(GameManager.army.trunk_near(p.x, p.z, 1.5)),
							"есть" if u.attack_target != null and is_instance_valid(u.attack_target) else "нет",
							str(u.target_lock), str(cmd.is_attack_moving(int(sids[i]))), u.stance,
							u.move_target.x - _c.x, u.move_target.z - _c.z, u.post_pos.x - _c.x, u.post_pos.z - _c.z])
		if tot > 0:
			var fr: float = float(stuck) / float(tot)
			if fr > peak:
				peak = fr
				peak_t = t
			var frr: float = float(raw_stuck) / float(tot)
			if frr > raw_peak:
				raw_peak = frr
				raw_peak_t = t
			stuck_sum += stuck
			tot_sum += tot
		if int(t * 2.0) % 10 == 0:
			var row := ""
			for i2 in range(sids.size()):
				var c: Vector3 = GameManager._centroid_of(_members(int(sids[i2])))
				row += " [%.0f,%.0f %s %s]" % [c.x - _c.x, c.z - _c.z,
					"A" if cmd.is_attack_moving(int(sids[i2])) else "-",
					"S" if _members(int(sids[i2])).size() > 0 and String((_members(int(sids[i2]))[0] as Unit).stance) == "defense" else "c"]
			print("    t=%4.1f застряли %d из %d, гоблинов %d |%s" % [t, stuck, tot, alive_f.size(), row])
		if TRACE >= 0 and TRACE < sids.size() and int(t * 2.0) % 2 == 0:
			var tm: Array = _members(int(sids[TRACE]))
			var stc: Dictionary = {}
			var wall := 0
			var boxn := 0
			var goes := 0
			var lk := 0
			var dead_end := 0
			for m3 in tm:
				var u3 := m3 as Unit
				var sn: String = Unit.State.keys()[u3.state]
				stc[sn] = int(stc.get(sn, 0)) + 1
				if u3._hold_goal_set: wall += 1
				if u3._box_on: boxn += 1
				if u3._mv_moving: goes += 1
				if u3.target_lock: lk += 1
				if u3._nav_dead_end: dead_end += 1
			var tc: Vector3 = GameManager._centroid_of(tm)
			var u0: Unit = tm[0] if not tm.is_empty() else null
			print("    ТРАССА t=%4.1f отряд %d: центр (%.1f,%.1f) %s стена %d коробка %d идут %d замок %d тупик %d стойка %s mt0 (%.1f,%.1f) цель0 %s" % [
				t, TRACE, tc.x - _c.x, tc.z - _c.z, str(stc), wall, boxn, goes, lk, dead_end,
				u0.stance if u0 != null else "-", (u0.move_target.x - _c.x) if u0 != null else 0.0, (u0.move_target.z - _c.z) if u0 != null else 0.0,
				("(%.1f,%.1f)" % [(u0.attack_target as Node3D).global_position.x - _c.x, (u0.attack_target as Node3D).global_position.z - _c.z]) if u0 != null and u0.attack_target != null and is_instance_valid(u0.attack_target) else "нет"])
		if alive_f.is_empty():
			break
	var in_forest := 0
	for sid2 in sids:
		for m2 in _members(int(sid2)):
			var p2: Vector3 = (m2 as Unit).global_position
			if GameManager.army.forest_at(p2.x, p2.z):
				in_forest += 1
	var foes_left := 0
	for f3 in foes:
		if is_instance_valid(f3) and not (f3 as Unit).is_dead():
			foes_left += 1
	var cs: Array = []
	for v in contact:
		cs.append(float(v) if float(v) >= 0.0 else 999.0)
	cs.sort()
	var med: float = (float(cs[1]) + float(cs[2])) * 0.5
	for sd in stuck_dump:
		print("    застрял: " + String(sd))
	print("  %s: сырая мера (без учёта леса) — пик %.0f%% (t=%.1f); сырые боец-замеры по причине %s" % [tag, raw_peak * 100.0, raw_peak_t, str(raw_why)])
	print("  %s: пик застрявших У ЛЕСА %.0f%% (t=%.1f), доля боец-замеров %.1f%%; контакт по отрядам %s, медиана %.1f с; в лесу к концу %d; гоблинов осталось %d из %d за %.1f с" % [
		tag, peak * 100.0, peak_t, 100.0 * float(stuck_sum) / float(maxi(tot_sum, 1)), str(contact), med, in_forest, foes_left, foes.size(), t])
	_res[tag] = {"peak": peak, "contact": contact, "med": med, "forest": in_forest, "kinds": kinds}
	cmd._cancel_for_selection(sm)
	sm.clear_selection()
	_wipe(sids)
	_wipe(gs)
	await pframes(30)

const _OptRef := preload("res://scripts/perf_config.gd")

## Свой впереди вплотную (ближе ALLY_AHEAD_M по курсу к цели/точке хода): стоит
## в очереди за спинами — толпа у последних гоблинов, а не деревья
func _ally_ahead(u: Unit, p: Vector3) -> bool:
	var goal: Vector3 = u.move_target
	if u.attack_target != null and is_instance_valid(u.attack_target):
		goal = (u.attack_target as Node3D).global_position
	var to := Vector2(goal.x - p.x, goal.z - p.z)
	if to.length() < 0.1:
		return false
	to = to.normalized()
	for n in GameManager.unit_grid.query_radius(p, ALLY_AHEAD_M):
		var v := n as Unit
		if v == null or v == u or not is_instance_valid(v) or v.is_dead() or v.faction != u.faction:
			continue
		var d := Vector2(v.global_position.x - p.x, v.global_position.z - p.z)
		if d.length() > 0.05 and d.normalized().dot(to) > 0.5:
			return true
	return false

## Лесное препятствие рядом: ствол ближе FOREST_R или закрытая лесом точка на
## кольце FOREST_R (лес-стена — ForestAt, а не ствол-препятствие шага)
func _forest_near(p: Vector3) -> bool:
	if GameManager.army.trunk_near(p.x, p.z, FOREST_R) or GameManager.army.forest_at(p.x, p.z):
		return true
	for k in range(8):
		var a: float = TAU * float(k) / 8.0
		if GameManager.army.forest_at(p.x + cos(a) * FOREST_R, p.z + sin(a) * FOREST_R):
			return true
	return false

func _judge(k: String, d: String, e: String) -> void:
	if not _res.has(d):
		return
	var rd: Dictionary = _res[d]
	var re: Dictionary = _res.get(e, {})
	var pe: float = float(re.get("peak", 0.0))
	verdict("%s1 %s: пик застрявших ≤ %.0f %% и не хуже «Вольно» + 10 п.п." % [k, d, STUCK_PEAK_MAX * 100.0],
		float(rd["peak"]) <= STUCK_PEAK_MAX and float(rd["peak"]) <= pe + 0.10,
		"%.0f %% против %.0f %%" % [float(rd["peak"]) * 100.0, pe * 100.0])
	var all_c := true
	for v in (rd["contact"] as Array):
		if float(v) < 0.0:
			all_c = false
	verdict("%s2 %s: все отряды вошли в контакт за %.0f с" % [k, d, LIMIT_SEC], all_c, str(rd["contact"]))
	var me: float = float(re.get("med", 999.0))
	verdict("%s3 %s: медиана контакта ≤ «Вольно» × 1.3 + 3 с" % [k, d],
		float(rd["med"]) <= me * 1.3 + 3.0, "%.1f против %.1f" % [float(rd["med"]), me])
	verdict("%s4 %s: в непроходимом лесу никого" % [k, d], int(rd["forest"]) == 0, "%d" % int(rd["forest"]))
	# Мечники в «Защите» идут к цели ПОД ЩИТАМИ и срываются в рывок за 6-10 м
	# (ТЗ 15.11.2026, ручка wall_charge, GameManager._sweep_wall_charge) — их
	# подход медленнее «Вольно» по замыслу (12-17 с против 6-7.5, три прогона
	# 23.11.2026); в худший отряд вердикта 5 они не идут, время — справкой
	var wd := 0.0
	var kd: Array = rd.get("kinds", [])
	var wall_t: Array = []
	var ca: Array = rd["contact"]
	for i5 in range(ca.size()):
		var v2: float = float(ca[i5]) if float(ca[i5]) >= 0.0 else 999.0
		if _OptRef.wall_charge and d.begins_with("D") and i5 < kd.size() and String(kd[i5]) == "warrior":
			wall_t.append(v2)
			continue
		wd = maxf(wd, v2)
	var we := 0.0
	for v3 in (re.get("contact", []) as Array):
		we = maxf(we, float(v3) if float(v3) >= 0.0 else 999.0)
	if not wall_t.is_empty():
		print("  %s: мечники под щитами (стена щитов, вне вердикта 5) — контакт %s с" % [d, str(wall_t)])
	verdict("%s5 %s: худший отряд (кроме стены щитов) в контакте ≤ «Вольно» × 1.5 + 5 с" % [k, d], wd <= we * 1.5 + 5.0,
		"%.1f против %.1f" % [wd, we])
