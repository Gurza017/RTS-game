extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_ORDER_CHASE — «гоняльный» стенд приказов (ТЗ 23.11.2026, жалоба: шесть
## отрядов пришли к золотому руднику, стоят в строю, часть бойцов бежит на
## месте). Headless.
## ═══════════════════════════════════════════════════════════════════════════
## Шесть отрядов (копейщики ×2, мечники, лучники, всадники, двуручники) по
## очереди гоняются настоящими приказами игрока (SelectionManager): к руднику
## (ПКМ по рисунку рудника), к крепости, к броду, к врагу (бой под кликом), к
## другому своему отряду, «в замок» на лечение и выход, [A]-марш, ПКМ-растяжка
## фронта. После каждого шага — ожидание завершения (physics_frame, потолок)
## и инвариант scripts/qa/RunInPlaceCheck.gd на всём шаге и 4 с после:
##   «бег на месте» — лента шага показана, чистое смещение за 1 с < 0.4 м,
##                    подряд дольше 1.5 с — 0 таких;
##   «застрял»      — MOVING и смещение за 3 с < 0.3 м дольше 3 с, либо под
##                    ногами непроходимо дольше 3 с — 0 таких.
## Площадку у рудника стенд чистит сам: дикие и охрана орды в 70 м убиты, лес
## в 22 м от рудника и крепости срезан (у рудника на живой карте — опушка).
## Ручки корня (perf_config.bob_fact): A/B — `-- knob=bob_fact:false`.
## Запуск: godot --headless --path . res://qa_order_chase/Test.tscn [-- only=12345678]

const _Opt := preload("res://scripts/perf_config.gd")
const _RIP := preload("res://scripts/qa/RunInPlaceCheck.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY

const _SafetyC := preload("res://scripts/qa/SafetyCounters.gd")
var _sc0: Dictionary = {}
var main = null
var sm = null
var cam: Camera3D = null
var keep: Castle = null
var mine: Building = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false
var _only: String = "g123456789a"
var squads: Array = []         # [sid, ...]
var rip = null
var _cam_follow: bool = true
var _cam_at: Vector3 = Vector3.INF

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
		if String(a) == "follow=0":
			_cam_follow = false
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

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
	print("\n═════ ИТОГ qa_order_chase: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit(1 if _fail > 0 else 0)

# ─────────────────────────────────────────────────────────────────────────────
func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return []
	var out: Array = []
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _all_men() -> Array:
	var out: Array = []
	for sid in squads:
		out.append_array(_members(int(sid)))
	return out

func _spawn_squad(kind: String, fac: int, n: int, at: Vector3, cols: int, step: float) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		var p: Vector3 = at + Vector3(float(i % cols) * step - float(cols - 1) * step * 0.5, 0.0, float(i / cols) * step)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
	return sid

func _kill_near(c: Vector3, r: float) -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() \
				and Vector2((u as Node3D).global_position.x - c.x, (u as Node3D).global_position.z - c.z).length() < r:
			(u as Unit).take_damage(1.0e9, null)
	for s in get_tree().get_nodes_in_group("sheep"):
		if is_instance_valid(s) and (s as Node3D).global_position.distance_to(c) < r:
			s.queue_free()

func _select(sids: Array) -> void:
	sm._clear_selection()
	var all: Array = []
	for sid in sids:
		all.append_array(_members(int(sid)))
	sm.select_units(all)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.is_finite() else Vector3.INF

## Камера на точку, заморозка, клик ПКМ по точке мира в том же кадре
func squads_men_centre() -> Vector3:
	var a := Vector3.ZERO
	var n := 0
	for u in _all_men():
		a += (u as Unit).position
		n += 1
	return a / maxf(float(n), 1.0)

func _rclick(world: Vector3, want = null) -> bool:
	main.set_process(true)
	cam.set_process(true)
	main.focus_camera_on(world)
	await pframes(4)
	await frames(6)
	main.set_process(false)
	cam.set_process(false)
	var scr := Vector2.ZERO
	var hit = null
	for dy in [1.2, 0.8, 1.8, 2.5, 0.4, 3.2]:
		scr = cam.unproject_position(world + Vector3(0.0, dy, 0.0))
		hit = sm._pick_at(scr, sm.order_pick_mask())["target"]
		if want == null or hit == want or (want is Unit and hit is Unit and (hit as Unit).squad_id == (want as Unit).squad_id):
			break
	if want != null and hit != want:
		print("    клик: под курсором %s вместо %s (экран %s)" % [str(hit), str(want), str(scr)])
	sm._handle_right_click(scr, false)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	return want == null or hit == want or (want is Unit and hit is Unit and (hit as Unit).squad_id == (want as Unit).squad_id)

## Ждать завершения шага: никто не MOVING (и не ATTACKING, если fight), потолок
## в физкадрах; всё это время и ещё tail_sec после — пробы инварианта
func _wait_done(cap_sec: float, fight: bool = false, tail_sec: float = 4.0) -> float:
	var t0: float = Unit.game_sec
	var done_at: float = -1.0
	_follow(true)
	while Unit.game_sec - t0 < cap_sec:
		await get_tree().physics_frame
		rip.track(_all_men())
		rip.sample()
		if Engine.get_physics_frames() % 10 != 0:
			continue
		_follow(false)
		var busy := 0
		for u in _all_men():
			var uu := u as Unit
			if uu.garrisoned:
				continue
			if uu.state == Unit.State.MOVING or (fight and uu.state == Unit.State.ATTACKING):
				busy += 1
		if busy == 0:
			done_at = Unit.game_sec - t0
			break
	var t1: float = Unit.game_sec
	while Unit.game_sec - t1 < tail_sec:
		await get_tree().physics_frame
		rip.sample()
		if Engine.get_physics_frames() % 10 == 0:
			_follow(false)
	return done_at

## Камера ведёт армию, как игрок, который смотрит на свои отряды: бойцы вне
## LOD-радиуса камеры позу не пересчитывают (seen = false), и судить их
## картинку, которой никто не видит, нельзя
func _follow(force: bool) -> void:
	if not _cam_follow:
		return
	var xs: Array = []
	var zs: Array = []
	for u in _all_men():
		if not (u as Unit).garrisoned:
			xs.append((u as Node3D).global_position.x)
			zs.append((u as Node3D).global_position.z)
	if xs.is_empty():
		return
	xs.sort()
	zs.sort()
	var c := Vector3(xs[xs.size() / 2], 0.0, zs[zs.size() / 2])
	if force or _cam_at.distance_to(c) > 8.0:
		_cam_at = c
		main.set_process(true)
		cam.set_process(true)
		main.focus_camera_on(c)

func _moving_left() -> String:
	var mv := 0
	var at := 0
	var sample: String = ""
	for u in _all_men():
		var uu := u as Unit
		if uu.state == Unit.State.MOVING:
			mv += 1
			if sample == "":
				sample = "%s: %s" % [uu.stat_id, _RIP.explain(uu)]
		elif uu.state == Unit.State.ATTACKING:
			at += 1
	return "MOVING %d, ATTACKING %d%s" % [mv, at, ("; пример " + sample) if sample != "" else ""]

func _step(tag: String, title: String, cap: float, fight: bool, body: Callable) -> void:
	print("\n═════ %s. %s ═════" % [tag, title])
	rip.reset()
	rip.track(_all_men())
	await body.call()
	var done: float = await _wait_done(cap, fight)
	print("  завершено за %s; остаток: %s" % [("%.1f с" % done) if done >= 0.0 else "НЕ ЗАВЕРШЕНО за %.0f с" % cap, _moving_left()])
	print(rip.report())
	verdict("%s1 %s: приказ завершён в потолок" % [tag, title], done >= 0.0, _moving_left())
	verdict("%s2 %s: бег/подскоки на месте дольше 1.5 с — 0" % [tag, title],
		rip.violations("бег на месте") + rip.violations("подпрыгивает на месте") == 0,
		"лента шага %d (худший %.1f с), покачивание %d (худший %.1f с)" % [rip.violations("бег на месте"), float(rip.worst_ms("rip")) * 0.001,
			rip.violations("подпрыгивает на месте"), float(rip.worst_ms("hop")) * 0.001])
	verdict("%s3 %s: застрявших (приказ без смещения / в непроходимом) — 0" % [tag, title],
		rip.violations("застрял с приказом") + rip.violations("стоит в непроходимом") == 0,
		"с приказом %d, в непроходимом %d" % [rip.violations("застрял с приказом"), rip.violations("стоит в непроходимом")])

## ── G. ГЕОМЕТРИЯ: логическая точка / нарисованная (спрайт+кольцо) / основание
## постройки / фундамент / точка приказа у рудника. Числа — владельцу
func _bld_geo(b: Building, tag: String) -> void:
	var o: Vector3 = b.global_position
	var circ: PackedFloat32Array = b.block_circles()
	var zmin := INF
	var zmax := -INF
	var xmin := INF
	var xmax := -INF
	for k in range(0, circ.size(), 3):
		zmin = minf(zmin, circ[k + 1] - circ[k + 2] - o.z)
		zmax = maxf(zmax, circ[k + 1] + circ[k + 2] - o.z)
		xmin = minf(xmin, circ[k] - circ[k + 2] - o.x)
		xmax = maxf(xmax, circ[k] + circ[k + 2] - o.x)
	var rc: Vector3 = b.ring_center() - o
	var gate: Vector3 = b.deposit_point() - o
	print("  %s: рисунок сдвинут к камере _draw_z %.2f м, по X _draw_cx %.2f, полуширина %.2f; кольцо (%.2f, %.2f) r %.2f; фундамент кругами x [%.2f, %.2f] z [%.2f, %.2f] (держит тела: %s, building_obstacles %s); ворота/сдача (%.2f, %.2f); коробка %s" % [
		tag, b._draw_z, b._draw_cx, b._draw_half_w, rc.x, rc.z, b.ring_radius(), xmin, xmax, zmin, zmax,
		str(b.blocks_movement()), str(_Opt.building_obstacles), gate.x, gate.z, str(b.build_size)])
	if b._draw_half_w >= 0.0 and circ.size() > 0:
		print("    сдвиг «нарисованное основание (z=_draw_z) − передняя грань фундамента (z=%.2f)» = %.2f м" % [zmax, b._draw_z - zmax])

func _geometry(mp: Vector3) -> void:
	print("
═════ G. ГЕОМЕТРИЯ: тело / рисунок / основание / точка приказа ═════")
	_bld_geo(mine, "рудник")
	_bld_geo(keep, "крепость")
	# Точка приказа: клик в центр рудника и в рисунок над ним
	var lt: Vector3 = GameManager.land_target(mp)
	print("  точка приказа в центр рудника → land_target сдвиг %.2f м; in_building %s; is_passable %s; лес %s" % [
		Vector2(lt.x - mp.x, lt.z - mp.z).length(), str(GameManager.in_building(mp.x, mp.z)),
		str(GameManager.is_passable(mp.x, mp.z)), str(GameManager.army.forest_at(mp.x, mp.z))])
	# Тело и рисунок у стоящих (после 30 кадров покоя)
	var worst := 0.0
	var n := 0
	for u in _all_men():
		var uu := u as Unit
		if uu._soa < 0:
			continue
		var dp: Vector3 = GameManager.army.draw_pos(uu._soa)
		var lp: Vector3 = uu.global_position
		worst = maxf(worst, Vector2(dp.x - lp.x, dp.z - lp.z).length())
		n += 1
	print("  стоящие: |нарисованная точка (спрайт, ноги, кольцо) − логическая| худший %.3f м по %d бойцам" % [worst, n])
	verdict("G1 у стоящих спрайт/кольцо там же, где тело (≤ 0.05 м)", worst <= 0.05, "%.3f м" % worst)
	# На ходу: шаг 20 м, середина пути
	_select([squads[0]])
	var c0: Vector3 = _centre(int(squads[0]))
	sm.order_at_world(c0 + Vector3(0.0, 0.0, 20.0), false)
	await pframes(90)
	var wm := 0.0
	var wsum := 0.0
	var wn := 0
	for u in _members(int(squads[0])):
		var uu := u as Unit
		var dp: Vector3 = GameManager.army.draw_pos(uu._soa)
		var lp: Vector3 = uu.global_position
		var d: float = Vector2(dp.x - lp.x, dp.z - lp.z).length()
		wm = maxf(wm, d)
		wsum += d
		wn += 1
	print("  на ходу: отставание рисунка от тела среднее %.3f м, худшее %.3f м (сглаживание VIS_SMOOTH_TAU, шардов %d)" % [
		wsum / maxf(float(wn), 1.0), wm, _Opt.shards_for(GameManager.active_units())])
	await _wait_done(30.0, false, 1.0)

# ─────────────────────────────────────────────────────────────────────────────
func _run() -> void:
	rip = _RIP.new()
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	await pframes(20)
	sm = main.selection_manager
	_sc0 = _SafetyC.snap(sm)
	cam = main.get("_camera") as Camera3D
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.squad_probes = false
	# ── рудник: ближайший к центру ничейный ──
	var best_d := INF
	for b in get_tree().get_nodes_in_group("neutral_buildings"):
		if is_instance_valid(b) and b is Mine:
			var d: float = Vector2((b as Node3D).global_position.x, (b as Node3D).global_position.z).length()
			if d < best_d:
				best_d = d
				mine = b
	if mine == null:
		verdict("Z0 на карте есть ничейный рудник", false)
		_finish()
		return
	var mp: Vector3 = mine.global_position
	print("  рудник %s в (%.0f, %.0f); брод (%.0f, %.0f)" % [mine.name, mp.x, mp.z, main.ford_point().x, main.ford_point().z])
	_kill_near(mp, 70.0)
	main._clear_trees(mp, 22.0)
	# ── своя крепость в 40 м от рудника, на проходимом ──
	var kp: Vector3 = Vector3.INF
	for ang in [0.0, 90.0, 180.0, 270.0, 45.0, 135.0, 225.0, 315.0]:
		var c: Vector3 = mp + Vector3(40.0, 0.0, 0.0).rotated(Vector3.UP, deg_to_rad(ang))
		var ok := true
		for dx in [-8.0, 0.0, 8.0]:
			for dz in [-8.0, 0.0, 8.0]:
				if GameManager.is_water(c.x + dx, c.z + dz):
					ok = false
		if ok:
			kp = c
			break
	if kp == Vector3.INF:
		kp = mp + Vector3(40.0, 0.0, 0.0)
	_kill_near(kp, 40.0)
	main._clear_trees(kp, 22.0)
	keep = Castle.new()
	keep.faction = F
	main.world_add(keep)
	keep.global_position = Vector3(kp.x, GameManager.get_terrain_height(kp.x, kp.z), kp.z)
	await pframes(10)
	# ── шесть отрядов между крепостью и рудником ──
	var mid: Vector3 = (mp + kp) * 0.5
	var side := (kp - mp).normalized().cross(Vector3.UP)
	main._clear_trees(mid, 26.0)
	var plan := [["spearman", 24, 6, 0.8], ["warrior", 24, 6, 0.8], ["archer", 24, 6, 0.8],
		["horseman", 12, 4, 1.6], ["swordsman", 24, 6, 0.8], ["spearman", 24, 6, 0.8]]
	for i in range(plan.size()):
		var p: Vector3 = mid + side * (float(i) - 2.5) * 7.0
		squads.append(_spawn_squad(String(plan[i][0]), F, int(plan[i][1]), p, int(plan[i][2]), float(plan[i][3])))
	await pframes(30)
	print("  отряды: %s" % str(squads))
	if "g" in _only:
		await _geometry(mp)
	if "1" in _only:
		await _step("S1", "к руднику (ПКМ по рисунку рудника)", 60.0, false, func():
			_select(squads)
			var ok: bool = await _rclick(mp, mine)
			var ps: CollisionShape3D = mine._pick_shape
			var fg = GameManager.fog
			var c0: Vector3 = (squads_men_centre())
			print("  туман: включён %s, рудник разведан %s, центр армии %s разведан %s, до рудника %.1f м" % [str(fg.enabled),
				str(fg.is_seen(mine.global_position.x, mine.global_position.z)), str(c0),
				str(fg.is_seen(c0.x, c0.z)), Vector2(c0.x - mine.global_position.x, c0.z - mine.global_position.z).length()])
			print("  под курсором рудник: %s (туман скрыл %s, слой %d, пластина %s размер %s, маска %d)" % [str(ok),
				str(mine._fog_hidden), mine.collision_layer,
				str(ps.global_position) if ps != null else "нет",
				str((ps.shape as BoxShape3D).size) if ps != null else "-", sm.order_pick_mask()])
			verdict("S10 ПКМ по рисунку рудника попадает в рудник", ok, "туман %s, слой %d" % [str(mine._fog_hidden), mine.collision_layer]))
	if "2" in _only:
		await _step("S2", "к крепости (точка перед воротами)", 60.0, false, func():
			_select(squads)
			sm.order_at_world(keep.global_position + keep.facade_dir() * 14.0, false))
	if "3" in _only:
		await _step("S3", "к броду", 150.0, false, func():
			_select(squads)
			sm.order_at_world(main.ford_point(), false))
	if "4" in _only:
		var at: Vector3 = _centre(int(squads[0]))
		if not at.is_finite():
			at = mid
		var foe_at: Vector3 = at + Vector3(0.0, 0.0, -22.0)
		_kill_near(foe_at, 10.0)
		var fsid: int = _spawn_squad("warrior", R, 18, foe_at, 6, 0.8)
		for m in _members(fsid):
			(m as Unit).max_health = 30.0
			(m as Unit).current_health = 30.0
		await pframes(5)
		await _step("S4", "к врагу (ПКМ по чужому отряду, бой)", 90.0, true, func():
			_select(squads)
			var fm: Array = _members(fsid)
			var ok: bool = await _rclick((fm[fm.size() / 2] as Unit).global_position, fm[fm.size() / 2])
			print("  под курсором чужой отряд: %s" % str(ok)))
		for m in _members(fsid):
			(m as Unit).take_damage(1.0e9, null)
	if "5" in _only:
		await _step("S5", "к другому своему отряду", 60.0, false, func():
			_select(squads.slice(1))
			var c: Vector3 = _centre(int(squads[0]))
			sm.order_at_world(c, false))
	if "6" in _only:
		var pair: Array = [squads[1], squads[0]]
		for sid in pair:
			for m in _members(int(sid)):
				(m as Unit).take_damage((m as Unit).max_health * 0.4, null)
		await _step("S6", "в замок (ПКМ по крепости) и выход", 120.0, false, func():
			_select(pair)
			var ok: bool = await _rclick(keep.global_position + keep.facade_dir() * 1.0, keep)
			print("  под курсором крепость: %s" % str(ok))
			# Ждём, пока сядут (потолок 40 с), 3 с внутри — выпустить
			var t0: float = Unit.game_sec
			while Unit.game_sec - t0 < 40.0:
				await get_tree().physics_frame
				rip.sample()
				var inside := 0
				for sid in pair:
					if keep._slot_of(int(sid)) >= 0:
						inside += 1
				if inside == pair.size():
					break
			print("  внутри отрядов: %d из %d за %.1f с" % [
				int(keep._slot_of(int(pair[0])) >= 0) + int(keep._slot_of(int(pair[1])) >= 0), pair.size(), Unit.game_sec - t0])
			await pframes(180)
			for sid in pair:
				keep.release_garrison(int(sid))
			await pframes(10))
	if "7" in _only:
		var c7: Vector3 = _centre(int(squads[2]))
		if not c7.is_finite():
			c7 = mid
		var dst: Vector3 = c7 + (mp - c7).normalized() * 30.0 if (mp - c7).length() > 1.0 else c7 + Vector3(30, 0, 0)
		var f7: Vector3 = dst + (dst - c7).normalized() * 6.0
		_kill_near(f7, 8.0)
		var fsid7: int = _spawn_squad("spearman", R, 12, f7, 6, 0.8)
		for m in _members(fsid7):
			(m as Unit).max_health = 30.0
			(m as Unit).current_health = 30.0
		await _step("S7", "[A]-марш через чужой отряд", 90.0, true, func():
			_select(squads)
			sm.order_at_world(dst, true))
		for m in _members(fsid7):
			(m as Unit).take_damage(1.0e9, null)
	if "8" in _only:
		await _step("S8", "ПКМ-растяжка фронта", 60.0, false, func():
			_select(squads)
			var c8: Vector3 = _centre(int(squads[0]))
			if not c8.is_finite():
				c8 = mid
			var a8: Vector3 = c8 + Vector3(-25.0, 0.0, 12.0)
			var b8: Vector3 = c8 + Vector3(25.0, 0.0, 12.0)
			sm._execute_line_formation(a8, b8))
	if "9" in _only:
		await _step("S9", "шесть отрядов к руднику по одному (клик за кликом)", 60.0, false, func():
			for sid in squads:
				_select([sid])
				sm.order_at_world(mp + Vector3(0.0, 0.0, 3.0), false)
				await pframes(45))
	if "a" in _only:
		# Второй рудник — БЕЗ вырубки леса (живая опушка): ближайший к армии
		var c10: Vector3 = _centre(int(squads[0]))
		var m2: Building = null
		var bd := INF
		for b in get_tree().get_nodes_in_group("neutral_buildings"):
			if is_instance_valid(b) and b is Mine and b != mine:
				var d: float = (b as Node3D).global_position.distance_to(c10)
				if d < bd:
					bd = d
					m2 = b
		if m2 != null:
			var p2: Vector3 = m2.global_position
			_kill_near(p2, 45.0)
			var trees := 0
			for k in range(24):
				var q: Vector3 = p2 + Vector3(float(k % 5) * 7.5 - 15.0, 0, float(k / 5) * 7.5 - 15.0)
				if GameManager.army.forest_at(q.x, q.z):
					trees += 1
			print("  второй рудник (%.0f, %.0f), %.0f м от армии; лес в 15 м: %d из 24 проб" % [p2.x, p2.z, bd, trees])
			await _step("SA", "шесть отрядов к руднику у живого леса", 150.0, false, func():
				_select(squads)
				sm.order_at_world(p2, false))
	_finish()
