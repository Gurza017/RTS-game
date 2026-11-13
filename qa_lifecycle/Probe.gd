extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ЖИЗНЕННЫЙ ЦИКЛ КОПЕЙЩИКА (ТЗ 11.11.2026, третье письмо)
## ═══════════════════════════════════════════════════════════════════════════
## Армия копейщиков игрока (по умолчанию 20 отрядов × 50) на живой карте без
## мозгов сторон. Фазы, по каждой — что бойцы «спрашивают» у движка в секунду:
##   1. покой «Защита»      (никого рядом)
##   2. покой «Вольно»      (никого рядом)
##   3. [A] через карту     (лес, брод; у цели — орда)
##   4. бой у цели
##   5. после боя           (строй собран? тики и сканы вернулись к покою?)
##   6. дальность агро «Вольно» (стоячая цель в 4…14 м перед отрядом)
##   7. обстрел стоящего в «Защите» и в «Вольно»
##   8. удар конницы во фланг «Защиты» и в лоб «Вольно»
## Счётчики — готовые измерители perf_config: тики GDScript по состояниям
## (class_meter), сканы сетки по местам вызова (scan_meter), приказы по
## источникам (cmd_meter), запросы пути, взятия/сбросы цели, смыкания.
## Вердиктов нет — это измеритель; отчёт читается глазами.
##
## Запуск: godot --headless --path . res://qa_lifecycle/Probe.tscn
##   -- squads=20 men=50 idle=60 march=240 fight=90 after=60 foes=600 [knob=…]

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const E := Constants.FACTION_ENEMY
const GAP := 0.55
const COLS := 10

var main = null
var _args: Dictionary = {}
var _mine: Dictionary = {}
var _sids: Array = []
var _men: Array = []
var _frames: int = 0
var _active_sum: int = 0
var _site: Vector3 = Vector3.ZERO

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	get_tree().create_timer(1700.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 1700 с")
		get_tree().quit())

## Почему идущий НЕ под арендой марша: первое условие Unit._arm_march, которое
## его не пускает (снимок по всем живым; условия повторены дословно)
func _lease_why(fi: int) -> void:
	var tally: Dictionary = {}
	for x in _alive(_men):
		var u := x as Unit
		var why := "может взвестись (ждёт своего тика)"
		if u.state != Unit.State.MOVING:
			why = "не в ХОДЕ"
		elif u._auto_pilot:
			why = "ПОД АРЕНДОЙ"
		elif u._matrix_driven:
			why = "ведёт матрица отряда"
		elif not u._bm_on:
			why = "пакетный шаг выключен"
		elif u.retreating or u._panicked or u._sprint_after_pass or u.breaks_bodies:
			why = "отход/паника/таран"
		elif u._trunk_ignore > 0.0:
			why = "вызволение из стволов (_trunk_ignore)"
		elif u._fling_vel.x != 0.0 or u._fling_vel.z != 0.0 or u._down_until_ms > 0:
			why = "разлёт/лежит"
		elif u._forced_move_pass() or u._retreat_pass():
			why = "билет прохода"
		else:
			var mp: Vector3 = u.position
			var dist: float = Vector2(u.move_target.x - mp.x, u.move_target.z - mp.z).length()
			var route: bool = u._route_i < u._route.size()
			var sp: float = Vector2(u.velocity.x, u.velocity.z).length()
			if route and u._route_i == u._route_ford_i:
				why = "идёт ко входу в брод"
			elif route and u._route_los_t < Unit.MARCH_CORE_MIN_CAD:
				why = "маршрут: срок взгляда за угол мал"
			elif route and dist <= Unit.ROUTE_WP_RADIUS:
				why = "маршрут: у угла"
			elif not route and u._atk_route_i < u._atk_route.size():
				why = "обход по нити (_atk_route)"
			elif not route and dist <= Unit.SQUAD_ARRIVE_TOL + Unit.MARCH_CORE_LAST + Unit.MARCH_CORE_PAD:
				why = "зона прибытия"
			elif not route and u._nav_t < Unit.MARCH_CORE_MIN_CAD:
				why = "прямой ход: срок проверки обхода мал"
			elif sp <= 0.01:
				why = "скорость ноль"
			else:
				why = "может взвестись (%s)" % ("маршрут" if route else "прямой ход")
		tally[why] = int(tally.get(why, 0)) + 1
	print("  АРЕНДА МАРША, кадр %d: %s" % [fi, str(tally)])

func _arg(k: String, d: float) -> float:
	return float(_args.get(k, str(d)))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _physics_process(_d: float) -> void:
	if main == null:
		return
	_frames += 1
	_active_sum += GameManager.active_units()
	if _frames % 30 == 0:
		_purge_wild()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	_mine[u.get_instance_id()] = true
	return u

## Отряд прямоугольником: фронт по f, ряды уходят назад; разметка записана
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, f: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(-f.z, 0.0, f.x)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - f * (float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u._facing = f
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	GameManager.squad_set_formation(sid, slots, f, false)
	return [sid, men]

func _stance(sid: int, st: String) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).set_stance(st)
	GameManager.on_squad_stance(sid, st)

func _alive(men: Array) -> Array:
	var out: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _kill(men: Array) -> void:
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _purge_wild() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

## Самая ровная сухая площадка в полосе x ∈ [x0, x1]
func _flat_spot(x0: float, x1: float) -> Vector3:
	var best := Vector3.ZERO
	var best_s := 1e9
	var hz: float = main.MAP_CLAMP_Z - 45.0
	var x: float = x0
	while x <= x1:
		var z: float = -hz
		while z <= hz:
			var h0: float = GameManager.get_terrain_height(x, z)
			var worst := 0.0
			var bad := false
			for ix in range(-3, 4):
				for iz in range(-3, 4):
					var qx: float = x + float(ix) * 10.0
					var qz: float = z + float(iz) * 10.0
					if GameManager.is_water(qx, qz) or GameManager.is_cliff(qx, qz):
						bad = true
					worst = maxf(worst, absf(GameManager.get_terrain_height(qx, qz) - h0))
			if not bad and worst < best_s:
				best_s = worst
				best = Vector3(x, 0.0, z)
			z += 12.0
		x += 12.0
	return best

# ── ИЗМЕРЕНИЕ ФАЗЫ ───────────────────────────────────────────────────────────
var _t0_frames: int = 0
var _nav0: Array = []
var _sn0: PackedInt32Array = PackedInt32Array()

func _begin() -> void:
	_frames = 0
	_active_sum = 0
	_Opt.tick_reset()
	_Opt.cmd_reset()
	_Opt.scan_reset()
	_Opt.class_reset()
	Unit.tgt_reset()
	_nav0 = [GameManager.nav_routes_built, GameManager.nav_miss_key, GameManager.nav_miss_reuse, GameManager.nav_blocked_calls]
	_sn0 = GameManager.army.snooze_wake_report()

const STATE_NAMES := {0: "ПОКОЙ", 1: "ХОД", 2: "БОЙ", 3: "сбор", 4: "сдача", 5: "мёртв", 6: "стройка"}

func _end(title: String) -> void:
	var fr: int = maxi(_frames, 1)
	var secs: float = float(fr) / 60.0
	var live: int = GameManager._live_units.size()
	print("\n══════ %s — %.0f с, бойцов на карте %d ══════" % [title, secs, live])
	print("  физтик армии %.3f мс; тикают в GDScript в среднем %.0f из %d (%.1f %%)" % [
		_Opt.tick_ms(), float(_active_sum) / float(fr), live, 100.0 * float(_active_sum) / float(fr) / maxf(float(live), 1.0)])
	var sl := "  ТИКИ GDScript по состояниям, в секунду:"
	var tot_ticks := 0
	for r in _Opt.state_report():
		sl += "  %s %.0f (%.1f мкс)" % [String(STATE_NAMES.get(int(r[0]), str(r[0]))), float(r[3]) / secs, float(r[2])]
		tot_ticks += int(r[3])
	print(sl + "  │ всего %.0f/с = %.2f на бойца в секунду" % [float(tot_ticks) / secs, float(tot_ticks) / secs / maxf(float(live), 1.0)])
	var sc := "  СКАНЫ сетки %d (%.1f/с):" % [_Opt.scan_calls, float(_Opt.scan_calls) / secs]
	var sr: Array = _Opt.scan_report()
	for i in range(mini(sr.size(), 8)):
		sc += "  %s %.1f/с;" % [String(sr[i][0]), float(sr[i][1]) / secs]
	print(sc)
	var cl := "  ПРИКАЗЫ %d (%.1f/с):" % [_Opt.cmd_total, float(_Opt.cmd_total) / secs]
	var cr: Array = _Opt.cmd_report()
	for i in range(mini(cr.size(), 8)):
		cl += "  %s|%s|st%d %d;" % [String(cr[i][0]), String(cr[i][1]), int(cr[i][2]), int(cr[i][3])]
	print(cl)
	if not _Opt.cr_events.is_empty():
		print("  СМЫКАНИЯ: %s" % str(_Opt.cr_events))
	print("  ЦЕЛИ: взял %d, сменил %d, бросил %d, качели %d (%.1f/с)" % [Unit.tgt_sets, Unit.tgt_switches,
		Unit.tgt_drops, Unit.tgt_flipflops, float(Unit.tgt_sets + Unit.tgt_switches + Unit.tgt_drops) / secs])
	print("  ПУТЬ: A* %d (%.2f/с), мимо кэша: ячейка %d, концы %d; проверок прямой %d (%.1f/с), NavPath %d" % [
		GameManager.nav_routes_built - int(_nav0[0]), float(GameManager.nav_routes_built - int(_nav0[0])) / secs,
		GameManager.nav_miss_key - int(_nav0[1]), GameManager.nav_miss_reuse - int(_nav0[2]),
		GameManager.nav_blocked_calls - int(_nav0[3]), float(GameManager.nav_blocked_calls - int(_nav0[3])) / secs, _Opt.nav_calls])
	var sn: PackedInt32Array = GameManager.army.snooze_wake_report()
	var d := PackedInt32Array()
	for i in range(mini(sn.size(), _sn0.size())):
		d.append(sn[i] - _sn0[i])
	print("  ПРОБУЖДЕНИЯ ядра (дрёма/аренды): %s" % str(d))

## Строй: доля бойцов в покое и у своего поста, растяжка отрядов
func _formation_report(tag: String) -> void:
	var idle := 0
	var at_post := 0
	var n := 0
	var loose := 0
	var ragged := 0
	for sid in _sids:
		var sq: Variant = GameManager.squads.get(int(sid))
		if sq == null:
			continue
		if GameManager._squad_has_loose(sq as Dictionary):
			loose += 1
		var rows: Dictionary = {}
		var crs: Vector3 = (sq as Dictionary).get("course", Vector3.FORWARD)
		for m in (sq as Dictionary)["members"]:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var u: Unit = m
			n += 1
			if u.state == Unit.State.IDLE:
				idle += 1
			if Vector2(u.global_position.x - u.post_pos.x, u.global_position.z - u.post_pos.z).length() <= 0.7:
				at_post += 1
			var rk: int = int(round((u.post_pos.x * crs.x + u.post_pos.z * crs.z) / GAP))
			var lat: float = u.post_pos.x * -crs.z + u.post_pos.z * crs.x
			var e: Variant = rows.get(rk)
			if e == null:
				rows[rk] = [lat, lat, 1]
			else:
				rows[rk] = [minf(float(e[0]), lat), maxf(float(e[1]), lat), int(e[2]) + 1]
		# «Огрызок»: шеренга из 2+ бойцов заметно уже самой широкой (контур не прямоугольник)
		var widest := 0.0
		for k in rows:
			widest = maxf(widest, float(rows[k][1]) - float(rows[k][0]))
		for k in rows:
			if int(rows[k][2]) >= 2 and float(rows[k][1]) - float(rows[k][0]) < widest - GAP * 0.8:
				ragged += 1
				break
	print("  СТРОЙ [%s]: живых %d, в покое %d (%.0f %%), у своего поста %d (%.0f %%); отрядов «не в строю» %d, с огрызком в шеренге %d из %d" % [
		tag, n, idle, 100.0 * float(idle) / maxf(float(n), 1.0), at_post, 100.0 * float(at_post) / maxf(float(n), 1.0),
		loose, ragged, _sids.size()])

## ── «КВАДРАТ»: потери из 50 → смыкание → ширины шеренг ─────────────────────
func _tail_check(f: Vector3) -> void:
	print("\n══════ СТРОЙ ПОСЛЕ ПОТЕРЬ: ширина шеренг (м), formation_stretch_tail=%s ══════" % str(_Opt.formation_stretch_tail))
	var side := Vector3(-f.z, 0.0, f.x)
	for lost in [1, 2, 3, 4, 6, 13]:
		var r: Array = _squad("spearman", P, _site + Vector3(0.0, 0.0, -40.0 + float(lost) * 6.0), 50, COLS, GAP, f)
		var men: Array = r[1]
		await pframes(30)
		# Потери — из середины первой шеренги: дыры обязаны уехать в хвост
		for i in range(lost):
			(men[3 + i] as Unit).take_damage(1e12)
		await pframes(20)
		GameManager.squad_close_ranks(int(r[0]), true)
		await pframes(60 * 6)
		var rows: Dictionary = {}
		var idle := 0
		var front := -INF
		for uf in _alive(men):
			front = maxf(front, (uf as Unit).post_pos.x * f.x + (uf as Unit).post_pos.z * f.z)
		for u0 in _alive(men):
			var u: Unit = u0
			if u.state == Unit.State.IDLE:
				idle += 1
			var rk: int = int(round((front - (u.post_pos.x * f.x + u.post_pos.z * f.z)) / GAP))
			var lat: float = u.post_pos.dot(side)
			var e: Variant = rows.get(rk)
			if e == null:
				rows[rk] = [lat, lat, 1]
			else:
				rows[rk] = [minf(float(e[0]), lat), maxf(float(e[1]), lat), int(e[2]) + 1]
		var keys: Array = rows.keys()
		keys.sort()
		var line := "  потеряно %2d → шеренги (бойцов × ширина):" % lost
		for k in keys:
			line += "  %d × %.2f" % [int(rows[k][2]), float(rows[k][1]) - float(rows[k][0])]
		print(line + "  │ в покое %d из %d" % [idle, _alive(men).size()])
		_kill(men)
		await pframes(10)

## Кто не встал после боя: состояние, цель, признаки — по отрядам
func _stuck_report() -> void:
	var rows: Dictionary = {}
	for u0 in _alive(_men):
		var u: Unit = u0
		if u.state == Unit.State.IDLE:
			continue
		var tg = u.attack_target
		var td := "нет"
		if tg != null and is_instance_valid(tg):
			var d: float = Vector2(tg.global_position.x - u.global_position.x, tg.global_position.z - u.global_position.z).length()
			td = "%s %s в %.0f м" % [("постройка" if tg is Building else "боец"), String(tg.get("stat_id") if tg is Unit else tg.name), d]
		var key := "отряд %d: %s, цель %s, замок %s, приказ атаки %s, марш отложен %s, отход %s, [A] %s" % [u.squad_id,
			String(STATE_NAMES.get(int(u.state), "?")), td, str(u.target_lock), str(u._attack_is_forced),
			str(u._march_pending), str(u.retreating), str(main.selection_manager.squad_commander()._am.has(u.squad_id))]
		rows[key] = int(rows.get(key, 0)) + 1
	if rows.is_empty():
		print("  НЕ ВСТАЛИ: никого — все в покое")
		return
	print("  НЕ ВСТАЛИ после боя:")
	for k in rows:
		print("    ×%d  %s" % [int(rows[k]), String(k)])

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq", "autosave"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	# Логова и хижины орды плодят стаи (гноллы) — постройки орды и красных долой
	for fac in [G, E]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b.has_method("take_damage"):
				b.take_damage(1e12)
	_purge_wild()
	await pframes(120)
	_purge_wild()
	await pframes(5)
	_Opt.tick_meter = true
	_Opt.cmd_meter = true
	_Opt.scan_meter = true
	_Opt.class_meter = true

	var n_sq: int = int(_arg("squads", 20))
	var n_men: int = int(_arg("men", 50))
	_site = _flat_spot(60.0, main.MAP_CLAMP_X - 60.0)
	main._clear_trees(_site, 60.0)
	main._clear_area_of_resources(_site, 60.0)
	await pframes(3)
	var f := Vector3(-1.0, 0.0, 0.0)    # фронт — к середине карты
	var per_line: int = 10
	for k in range(n_sq):
		var at: Vector3 = _site + Vector3(float(k / per_line) * 7.0, 0.0,
			(float(k % per_line) - float(mini(n_sq, per_line) - 1) * 0.5) * 8.5)
		var r: Array = _squad(String(_args.get("kind", "spearman")), int(_arg("fac", P)), at, n_men, COLS, GAP * _arg("gap", 1.0), f)
		_sids.append(r[0])
		_men.append_array(r[1])
	if _args.has("tail"):
		await _tail_check(f)
		get_tree().quit()
		return
	print("\nЗОНД ЖИЗНЕННОГО ЦИКЛА: %d отрядов × %d копейщиков, площадка %s; EASE_SEEK_RADIUS %.1f, AGGRO_RADIUS %.1f, ease_seek=%s" % [
		n_sq, n_men, str(_site), Unit.EASE_SEEK_RADIUS, Unit.AGGRO_RADIUS, str(_Opt.ease_seek)])

	# ── 1. ПОКОЙ «ЗАЩИТА» ──
	for sid in _sids:
		_stance(int(sid), "defense")
	await pframes(180)
	_begin()
	await pframes(int(_arg("idle", 60) * 60.0))
	_end("1. ПОКОЙ «ЗАЩИТА», врагов нет")

	# ── 2. ПОКОЙ «ВОЛЬНО» ──
	for sid in _sids:
		_stance(int(sid), "attack")
	await pframes(180)
	_begin()
	await pframes(int(_arg("idle", 60) * 60.0))
	_end("2. ПОКОЙ «ВОЛЬНО», врагов нет")
	_formation_report("перед маршем")

	# ── 3. [A] ЧЕРЕЗ КАРТУ: лес, брод; у цели — орда ──
	var dest: Vector3 = _flat_spot(-(main.MAP_CLAMP_X - 60.0), -60.0)
	# open=1 — марш по открытому полю на своём берегу (без брода и леса):
	# контроль аренды марша в ядре (march_core)
	if _args.has("open"):
		var sg: float = -1.0 if _site.z > 0.0 else 1.0
		dest = _site + Vector3(0.0, 0.0, sg * _arg("open_m", 150.0))
		for cz in [50.0, 100.0, 150.0, 200.0]:
			if cz <= _arg("open_m", 150.0) + 50.0:
				main._clear_trees(_site + Vector3(0.0, 0.0, sg * cz), 60.0)
				main._clear_area_of_resources(_site + Vector3(0.0, 0.0, sg * cz), 60.0)
		await pframes(3)
	var foes: Array = []
	var n_foe: int = int(_arg("foes", 600))
	var fk := 0
	while fk * 50 < n_foe:
		var fr: Array = _squad("goblin_spearman", G, dest + Vector3(-6.0 - float(fk / 6) * 7.0, 0.0, (float(fk % 6) - 2.5) * 9.0),
			50, 10, 1.0, Vector3(1.0, 0.0, 0.0))
		foes.append_array(fr[1])
		fk += 1
	for u in foes:
		(u as Unit).set_tick(false)       # спят до подхода: марш меряется без боя
	var sc = main.selection_manager.squad_commander()
	var shift: Vector3 = dest - _site
	var face: Vector3 = Vector3(shift.x, 0.0, shift.z).normalized()
	_begin()
	if _args.has("prof"):
		_Opt.prof_reset()
		_Opt.profile_physics = true
	for sid in _sids:
		sc._drop_defense({int(sid): true})
		for m in GameManager.squads[int(sid)]["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				var p: Vector3 = (m as Unit).global_position + shift
				(m as Unit).command_move(GameManager.land_target(Vector3(p.x, 0.0, p.z)), false, face)
		sc._register_am({int(sid): true}, dest, false, true)
	var march_max: int = int(_arg("march", 240) * 60.0)
	var contact := false
	for fi in range(march_max):
		await get_tree().physics_frame
		if _args.has("prof") and fi in [300, 900, 1800, 3000]:
			_lease_why(fi)
		if fi % 30 == 0:
			var near := 0
			for u in _alive(_men):
				if Vector2((u as Unit).global_position.x - dest.x, (u as Unit).global_position.z - dest.z).length() < 45.0:
					near += 1
			if near >= 20:
				contact = true
				break
	if _args.has("prof"):
		print("  ВЕТКИ ТИКА на марше (ранжирование; профиль завышает на 25-35 %):")
		var pr: Array = _Opt.prof_report()
		for i in range(mini(pr.size(), 16)):
			print("    %-28s %7.1f мс всего, %8d вызовов, %5.2f мкс/вызов" % [String(pr[i][0]), float(pr[i][1]) / 1000.0, int(pr[i][2]), float(pr[i][3])])
		# Счётчики аренды марша (время 0 — в ранжирование не попадают)
		for i in range(pr.size()):
			if String(pr[i][0]).begins_with("mv_C") or String(pr[i][0]).begins_with("mv_r") or String(pr[i][0]).begins_with("mv_ "):
				print("    аренда марша: %-24s %8d раз" % [String(pr[i][0]), int(pr[i][2])])
		print("    причины пробуждения автопилота [цель, срок, дистанция, чужой, окно, застрял]: %s" % str(GameManager.army.ap_why_take()))
		_Opt.profile_physics = false
	_end("3. [A]-МАРШ через карту (%.0f м по прямой), до подхода к цели%s" % [Vector2(shift.x, shift.z).length(),
		"" if contact else " — НЕ ДОШЛИ за отведённое время"])
	_formation_report("конец марша")

	# ── 4. БОЙ У ЦЕЛИ ──
	for u in foes:
		if is_instance_valid(u):
			(u as Unit).set_tick(true)
	_begin()
	var fight_max: int = int(_arg("fight", 90) * 60.0)
	for fi in range(fight_max):
		await get_tree().physics_frame
		if fi % 60 == 0 and _alive(foes).is_empty():
			break
	_end("4. БОЙ у цели: наших %d из %d, орды %d из %d" % [_alive(_men).size(), _men.size(), _alive(foes).size(), foes.size()])
	_kill(foes)
	await pframes(10)

	# ── 5. ПОСЛЕ БОЯ ──
	_begin()
	await pframes(600)
	_end("5а. ПОСЛЕ БОЯ: первые 10 с (сбор строя)")
	_formation_report("10 с после боя")
	_begin()
	await pframes(int(_arg("after", 60) * 60.0))
	_end("5б. ПОСЛЕ БОЯ: следующие %.0f с (должен быть чистый покой)" % _arg("after", 60))
	_formation_report("%.0f с после боя" % (10.0 + _arg("after", 60)))
	_stuck_report()
	_kill(_men)
	_sids.clear()
	await pframes(30)
	if _args.has("short"):
		print("
══════ ЗОНД ЗАВЕРШЁН (короткий) ══════")
		get_tree().quit()
		return

	# ── 6. ДАЛЬНОСТЬ АГРО «ВОЛЬНО» ──
	print("\n══════ 6. ДАЛЬНОСТЬ АГРО «ВОЛЬНО»: стоячая цель перед отрядом ══════")
	main._clear_trees(dest, 70.0)
	var line := "  цель в м → сорвалось бойцов из 50 за 8 с:"
	var di := 0
	for dist in [4.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0]:
		var at2: Vector3 = dest + Vector3(0.0, 0.0, -48.0 + float(di) * 16.0)
		di += 1
		var r2: Array = _squad("spearman", P, at2, 50, COLS, GAP, Vector3(1.0, 0.0, 0.0))
		_stance(int(r2[0]), "attack")
		await pframes(60)
		var dummy: Array = _squad("goblin_spearman", G, at2 + Vector3(dist, 0.0, 0.0), 5, 5, 1.0, Vector3(-1.0, 0.0, 0.0))[1]
		for u in dummy:
			(u as Unit).set_tick(false)
			(u as Unit).max_health *= 1000.0
			(u as Unit).current_health = (u as Unit).max_health
		await pframes(480)
		var went := 0
		for u in _alive(r2[1]):
			if (u as Unit).state != Unit.State.IDLE or Vector2((u as Unit).global_position.x - (u as Unit).post_pos.x,
					(u as Unit).global_position.z - (u as Unit).post_pos.z).length() > 1.0:
				went += 1
		line += "  %.0f м → %d;" % [dist, went]
		_kill(dummy)
		_kill(r2[1])
		await pframes(20)
	print(line)

	# ── 7. ОБСТРЕЛ СТОЯЩЕГО ──
	for st in ["defense", "attack"]:
		var at3: Vector3 = dest + Vector3(0.0, 0.0, 0.0)
		var r3: Array = _squad("spearman", P, at3, 50, COLS, GAP, Vector3(1.0, 0.0, 0.0))
		_stance(int(r3[0]), st)
		var arch: Array = _squad("archer", E, at3 + Vector3(17.0, 0.0, 0.0), 20, 10, 0.8, Vector3(-1.0, 0.0, 0.0))
		await pframes(10)
		_begin()
		GameManager.squad_attack_squad(int(arch[0]), int(r3[0]), true)
		await pframes(900)
		var moved := 0
		var atk := 0
		var far := 0.0
		for u in _alive(r3[1]):
			var dd: float = Vector2((u as Unit).global_position.x - at3.x, (u as Unit).global_position.z - at3.z).length()
			far = maxf(far, dd)
			if (u as Unit).state == Unit.State.ATTACKING:
				atk += 1
			if (u as Unit).global_position.x - at3.x > 3.0:
				moved += 1
		_end("7. ОБСТРЕЛ 15 с, отряд в «%s»: живых %d из 50, лучников %d из 20; в бою %d, ушло вперёд > 3 м %d, дальний в %.1f м от места" % [
			"Защите" if st == "defense" else "Вольно", _alive(r3[1]).size(), _alive(arch[1]).size(), atk, moved, far])
		_kill(arch[1])
		_kill(r3[1])
		await pframes(30)

	# ── 8. УДАР КОННИЦЫ ──
	for mode in [["defense", "во фланг"], ["attack", "в лоб"]]:
		var at4: Vector3 = dest
		var r4: Array = _squad("spearman", P, at4, 50, COLS, GAP, Vector3(1.0, 0.0, 0.0))
		_stance(int(r4[0]), String(mode[0]))
		var from: Vector3 = at4 + (Vector3(0.0, 0.0, 40.0) if String(mode[0]) == "defense" else Vector3(42.0, 0.0, 0.0))
		var cav: Array = _squad("goblin_rider", G, from, 20, 10, 1.3, (at4 - from).normalized())
		await pframes(10)
		_begin()
		for u in cav[1]:
			(u as Unit).command_attack(r4[1][25], true, true, true)
		await pframes(900)
		var fighting := 0
		var fled := 0
		var no_tgt := 0
		var cc: Vector2 = GameManager.squad_centre_xz(int(cav[0]))
		for u in _alive(r4[1]):
			var uu: Unit = u
			if uu.state == Unit.State.ATTACKING and uu.attack_target != null and is_instance_valid(uu.attack_target):
				fighting += 1
			else:
				no_tgt += 1
			# «Бежит в противоположную сторону»: идёт и удаляется от конницы
			if cc != Vector2.INF and uu.state == Unit.State.MOVING:
				var away := Vector2(uu.global_position.x - cc.x, uu.global_position.z - cc.y)
				if away.length() > 8.0 and uu.velocity.length() > 0.3 \
						and Vector2(uu.velocity.x, uu.velocity.z).dot(away) > 0.0:
					fled += 1
		_end("8. УДАР КОННИЦЫ %s, отряд в «%s», 15 с: копейщиков %d из 50 (паника отряда: %s), всадников %d из 20; дерутся %d, без цели %d, уходят прочь %d" % [
			String(mode[1]), "Защите" if String(mode[0]) == "defense" else "Вольно", _alive(r4[1]).size(),
			str(GameManager.squad_panicked(int(r4[0]))), _alive(cav[1]).size(), fighting, no_tgt, fled])
		_kill(cav[1])
		_kill(r4[1])
		await pframes(30)
	print("\n══════ ЗОНД ЗАВЕРШЁН ══════")
	get_tree().quit()
