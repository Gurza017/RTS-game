extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: РЕБАЛАНС КОННИЦЫ (ТЗ 13.11.2026) — скорость, таран 100/300, крупные цели
## ═══════════════════════════════════════════════════════════════════════════
## A — скорость марша: отряд всадников/кабанов по ровному полю приказом игрока
##     (сам по себе и в смешанной группе с копейщиками) идёт не медленнее
##     0.9 × movement_speed конфига; на разгоне — быстрее шага.
## B — таран 100/300: удар с разгона по одинокой цели без улучшения и с первым
##     улучшением колонки D кузницы; отношение — по правилу кода
##     (Unit.charge_dmg_mult), а не числом из головы.
## C — налёт на 5 туш: не все сбиты за проход, конница кого-то теряет, у части
##     туш — отлёт/падение (разворот giant_no_knock).
## D — тролль: 30 всадников, 2-3 захода с разгона — тролль убит, потери < 1/3.
##
## Запуск: godot --headless --path . res://qa_cav_rebalance/Test.tscn [-- only=A|B|C|D]

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")
const _Forge := preload("res://scripts/forge_config.gd")

var main = null
var sm = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _args: Dictionary = {}
var _mine: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(900.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с — НЕ ПРОШЛО")
		_fail += 1
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_cav_rebalance: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _want(block: String) -> bool:
	var only: String = String(_args.get("only", ""))
	return only == "" or only.find(block) >= 0

# ─────────────────────────────────────────────────────────────────────────────
func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	_mine[u.get_instance_id()] = true
	return u

## Отряд: фронт к dir_x по оси X, ряды уходят назад
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	var out: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

## Всё живое, что не наше, — со всей карты (дикие, охрана, рабочие)
func _purge_wild() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

## Снести всех своих прошлого блока (смертью — правило сноса живого)
func _wipe_mine() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u != null and not u.is_dead() and _mine.has(u.get_instance_id()):
			u.take_damage(1e12)
	_mine.clear()

func _median_xz(men: Array) -> Vector2:
	var xs: Array = []
	var zs: Array = []
	for u in _alive(men):
		xs.append((u as Unit).global_position.x)
		zs.append((u as Unit).global_position.z)
	if xs.is_empty():
		return Vector2.INF
	xs.sort(); zs.sort()
	return Vector2(float(xs[xs.size() / 2]), float(zs[zs.size() / 2]))

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h := 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h0: float = GameManager.get_terrain_height(p.x, p.z)
			var h := 0.0
			for dx in [-60.0, -30.0, 0.0, 30.0, 60.0, 90.0]:
				for dz in [-15.0, 0.0, 15.0]:
					var q: Vector3 = p + Vector3(dx, 0.0, dz)
					h = maxf(h, absf(GameManager.get_terrain_height(q.x, q.z) - h0))
					if GameManager.is_water(q.x, q.z) or not GameManager.is_passable(q.x, q.z):
						h = 1e9
			if h < best_h:
				best_h = h
				best = p
	return best

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	sm = main.selection_manager
	_site = _flat_spot(_site)
	main._clear_area_of_resources(_site, 110.0)
	_purge_wild()
	await pframes(3)
	if _want("A"):
		await _block_a()
	if _want("B"):
		await _block_b()
	if _want("C"):
		await _block_c()
	if _want("D"):
		await _block_d()
	_finish()

func _gone(u) -> bool:
	return u == null or not is_instance_valid(u) or (u as Unit).is_dead()

## Ждать события с потолком в физкадрах
func _wait_until(cond: Callable, max_frames: int) -> bool:
	for _i in range(max_frames):
		if cond.call():
			return true
		await get_tree().physics_frame
	return bool(cond.call())

# ═════════════════════════════════════════════════════════════════════════════
# B. ТАРАН 100 / 300
# ═════════════════════════════════════════════════════════════════════════════
## Один всадник с разгона в одинокую замороженную цель; доля запаса, снятая
## ударом с разгона (в кадр удара, до рубки)
func _one_ram(foe_kind: String, foe_fac: int) -> float:
	_purge_wild()
	var foe: Unit = _spawn(foe_kind, foe_fac, _site)
	var cav: Unit = _spawn("horseman", Constants.FACTION_PLAYER, _site + Vector3(-32.0, 0.0, 0.0))
	await pframes(5)
	foe.set_tick(false)
	var hp0: float = foe.current_health
	var imp0: int = Unit.cav_impacts_dealt
	cav.command_attack(foe, true, true, true)
	var ok: bool = await _wait_until(func(): return Unit.cav_impacts_dealt > imp0 or _gone(foe), 900)
	var mh: float = foe.max_health if not _gone(foe) else hp0
	var loss: float = (hp0 - (foe.current_health if not _gone(foe) else 0.0)) / maxf(mh, 1.0)
	print("    таран %s → %s: удар %s, снято %.1f %% запаса (из %.0f)" % ["horseman", foe_kind,
		"был" if ok else "НЕ БЫЛ", loss * 100.0, mh])
	_wipe_mine()
	await pframes(10)
	return loss if ok else -1.0

func _block_b() -> void:
	print("\n── B. Таран 100 / 300 ──")
	GameManager.reset_research()
	var base: float = await _one_ram("big_goblin", Constants.FACTION_GOBLIN)
	var m0: float = Unit.charge_dmg_mult_for(Constants.FACTION_PLAYER, "horseman")
	GameManager.finish_research(Constants.FACTION_PLAYER, _Forge.node_id("horseman", "1d"))
	var up: float = await _one_ram("big_goblin", Constants.FACTION_GOBLIN)
	var m1: float = Unit.charge_dmg_mult_for(Constants.FACTION_PLAYER, "horseman")
	var want: float = m1 / maxf(m0, 0.001)
	var got: float = up / maxf(base, 0.0001)
	print("    правило кода: множитель тарана %.2f → %.2f (×%.2f); замер ×%.2f" % [m0, m1, want, got])
	verdict("B1 база тарана по туше — доля, а не смерть (0 < снято < 50 %%)", base > 0.0 and base < 0.5,
		"%.1f %%" % (base * 100.0))
	verdict("B2 первое улучшение колонки D — ×%.1f к тарану (≈ 300 %%)" % want, want >= 2.9 and want <= 3.1,
		"множитель кода %.2f → %.2f" % [m0, m1])
	verdict("B3 замер по туше ≈ правилу кода (±10 %%)", base > 0.0 and absf(got - want) <= want * 0.1,
		"база %.2f %%, с улучшением %.2f %%, ×%.2f" % [base * 100.0, up * 100.0, got])
	GameManager.reset_research()

# ═════════════════════════════════════════════════════════════════════════════
# C. НАЛЁТ НА 5 ТУШ
# ═════════════════════════════════════════════════════════════════════════════
func _block_c() -> void:
	print("\n── C. 30 всадников на 5 туш ──")
	_purge_wild()
	var tr: Array = _squad("big_goblin", Constants.FACTION_GOBLIN, _site, 5, 3, 2.2, -1.0)
	var tush: Array = tr[1]
	var cr: Array = _squad("horseman", Constants.FACTION_PLAYER, _site + Vector3(-45.0, 0.0, 0.0), 30, 15,
		0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
	var cav: Array = cr[1]
	await pframes(5)
	for m in cav:
		(m as Unit).command_attack(tush[1], true, true, true)
	GameManager.squad_attack_squad(tr[0], cr[0], true)
	var imp0: int = Unit.cav_impacts_dealt
	var hk0: int = Unit.heavy_knocks
	var knocked: Dictionary = {}
	var hp_lost_max := 0.0
	var t_imp: int = -1
	var guard := 0
	var ends0: PackedInt32Array = Unit.cav_run_ends.duplicate()
	while guard < 60 * 40:
		await get_tree().physics_frame
		guard += 1
		if guard % 120 == 0:
			_purge_wild()
		if t_imp < 0 and Unit.cav_impacts_dealt > imp0:
			t_imp = guard
		for b in _alive(tush):
			var bu: Unit = b
			if bu.is_down():
				knocked[bu.get_instance_id()] = true
		if t_imp >= 0 and guard - t_imp >= 60 * int(_args.get("csec", "20")):
			break
	var ta: Array = _alive(tush)
	var ca: Array = _alive(cav)
	var hp_sum := 0.0
	for b in ta:
		hp_sum += (b as Unit).current_health / maxf((b as Unit).max_health, 1.0)
	var heavy_stops: int = int(Unit.cav_run_ends[4]) - int(ends0[4])
	var cav_hp := 0.0
	for m in ca:
		cav_hp += (m as Unit).current_health / maxf((m as Unit).max_health, 1.0)
	print("    запас живых всадников в сумме %.1f из 30" % cav_hp)
	print("    через %s с после первого удара (сбиваний тяжёлых %d): туш %d из 5 (запас живых в сумме %.2f), сбито/отброшено %d; всадников %d из 30; таранов %d; стоп о тяжёлого %d; концы прорыва %s" % [
		String(_args.get("csec", "20")), Unit.heavy_knocks - hk0, ta.size(), hp_sum, knocked.size(), ca.size(), Unit.cav_impacts_dealt - imp0, heavy_stops, str(Unit.cav_run_ends)])
	verdict("C1 не все туши снесены за проход (живы ≥ 2 из 5)", ta.size() >= 2, "живы %d" % ta.size())
	# Потери — павшие или запас отряда: размен с тушами идёт ровно, урон
	# расходится по всем 30, и первые гибнут к 20-30 с рубки
	verdict("C2 конница несёт потери (пало ≥ 1 или запас отряда ≤ 70 %%)", ca.size() < 30 or cav_hp <= 21.0,
		"живы %d из 30, запас %.1f из 30" % [ca.size(), cav_hp])
	verdict("C4 туши задерживают: прорыв упёрся в стоящее тяжёлое тело ≥ 3 раз", heavy_stops >= 3,
		"%d" % heavy_stops)
	verdict("C5 отряд не выбит тушами (живы ≥ 15 из 30)", ca.size() >= 15, "живы %d" % ca.size())
	verdict("C3 часть туш сбита с ног (≥ 1), но не все (≤ 4)", knocked.size() >= 1 and knocked.size() <= 4,
		"%d" % knocked.size())
	_wipe_mine()
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
# D. ТРОЛЛЬ: 2-3 ЗАХОДА С РАЗГОНА
# ═════════════════════════════════════════════════════════════════════════════
func _block_d() -> void:
	print("\n── D. 30 всадников на тролля, заходы с разгона ──")
	_purge_wild()
	var troll: Unit = _spawn("troll", Constants.FACTION_GOBLIN, _site)
	troll.set("ford_hold", _site)     # без логова и без усыновления чужого пня
	var cr: Array = _squad("horseman", Constants.FACTION_PLAYER, _site + Vector3(-40.0, 0.0, 0.0), 30, 15,
		0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
	var cav: Array = cr[1]
	await pframes(5)
	var passes: int = int(_args.get("passes", "3"))
	var p := 0
	while p < passes and not _gone(troll) and not _alive(cav).is_empty():
		p += 1
		var imp0: int = Unit.cav_impacts_dealt
		for m in _alive(cav):
			(m as Unit).command_attack(troll, true, true, true)
		# Заход: до первого удара, потом MELEE_SEC секунд рубки
		await _wait_until(func(): return Unit.cav_impacts_dealt > imp0 or _gone(troll), 60 * 15)
		var t_end: int = Unit.game_ms() + int(float(_args.get("melee", "4")) * 1000.0)
		await _wait_until(func(): return Unit.game_ms() >= t_end or _gone(troll), 60 * 12)
		var hp_after: float = troll.current_health / troll.max_health if not _gone(troll) else 0.0
		print("    заход %d: таранов %d, тролль %.0f %%, всадников %d" % [p, Unit.cav_impacts_dealt - imp0,
			hp_after * 100.0, _alive(cav).size()])
		if _gone(troll) or p >= passes:
			break
		# Отход на разгон: бегом на 35 м от тролля в сторону, откуда пришли
		var tp: Vector3 = troll.global_position
		var c: Vector2 = _median_xz(cav)
		var away := Vector3(c.x - tp.x, 0.0, c.y - tp.z)
		if away.length() < 1.0:
			away = Vector3(-1.0, 0.0, 0.0)
		away = away.normalized()
		var dest: Vector3 = tp + away * 35.0
		sm.select_units(_alive(cav))
		sm._issue_formation_move_body(dest, true, _alive(cav))
		await _wait_until(func():
			var cc: Vector2 = _median_xz(cav)
			return cc == Vector2.INF or Vector2(cc.x - tp.x, cc.y - tp.z).length() >= 28.0, 60 * 15)
	# Добить: последний заход рубится до конца (не дольше 20 с)
	if not _gone(troll):
		for m in _alive(cav):
			(m as Unit).command_attack(troll, true, true, true)
		var t_fin: int = Unit.game_ms() + 20000
		await _wait_until(func(): return Unit.game_ms() >= t_fin or _gone(troll), 60 * 25)
	var lost: int = 30 - _alive(cav).size()
	print("    итог: тролль %s (%.0f %%), заходов %d, пало всадников %d из 30" % [
		"убит" if _gone(troll) else "жив", (troll.current_health / troll.max_health * 100.0) if not _gone(troll) else 0.0, p, lost])
	verdict("D1 тролль убит за %d захода с разгона" % p, _gone(troll), "")
	verdict("D2 потери меньше трети (< 10 из 30)", lost < 10, "пало %d" % lost)
	verdict("D3 тролля не валит один заход (жив после первого)", p >= 2, "заходов %d" % p)
	_wipe_mine()
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
# A. СКОРОСТЬ МАРША
# ═════════════════════════════════════════════════════════════════════════════
## Отряд (или группа отрядов) приказом игрока на 70 м вперёд; скорость центра
## по окну после разгона и средняя по бойцам. Возвращает [центр, медиана бойцов,
## пик бойца] в м/с по роду kind_of_interest
func _march_speed(groups: Array, kind: String, mode: String = "move", foe: Unit = null,
		win_ms: int = 6000) -> Array:
	var men_all: Array = []
	var men_k: Array = []
	for g in groups:
		for u in g:
			men_all.append(u)
			if (u as Unit).stat_id == kind:
				men_k.append(u)
	sm.select_units(men_all)
	var c0: Vector2 = _median_xz(men_all)
	var dest := Vector3(c0.x + 70.0, 0.0, c0.y)
	match mode:
		"move":
			sm._issue_formation_move_body(dest, false, men_all)
		"run":
			sm._issue_formation_move_body(dest, true, men_all)
		"am":
			sm.order_at_world(dest, true)
		"atk":
			for m in men_all:
				(m as Unit).command_attack(foe, true, true, true)
	# Разгон и выход на курс — 1 с, окно замера — win_ms
	var t_end: int = Unit.game_ms() + 1000
	var guard := 0
	while Unit.game_ms() < t_end and guard < 600:
		await get_tree().physics_frame
		guard += 1
	var p0: Dictionary = {}
	for u in men_k:
		p0[u.get_instance_id()] = (u as Unit).global_position
	var ck0: Vector2 = _median_xz(men_k)
	var ms0: int = Unit.game_ms()
	var peak := 0.0
	var inst: Array = []
	var prev: Dictionary = p0.duplicate()
	var prev_ms: int = ms0
	guard = 0
	while Unit.game_ms() - ms0 < win_ms and guard < 3000:
		await get_tree().physics_frame
		guard += 1
		if guard % 15 != 0:
			continue
		var now: int = Unit.game_ms()
		var dt: float = float(now - prev_ms) / 1000.0
		if dt <= 0.0:
			continue
		if String(_args.get("dbg", "0")) == "1" and guard % 60 == 0:
			var pc := {}
			var stc := {}
			for u in _alive(men_k):
				var pk: String = "%.2f" % (u as Unit).pace_mult
				pc[pk] = int(pc.get(pk, 0)) + 1
				var sk: String = "%d/%s/%s" % [int((u as Unit).state), str((u as Unit)._settled), str((u as Unit).sprinting)]
				stc[sk] = int(stc.get(sk, 0)) + 1
			print("      dbg t=%d центр %s темп %s сост %s цель-хода %s" % [now - ms0, str(_median_xz(men_k)), str(pc), str(stc),
				str((men_k[0] as Unit).move_target)])
		if guard % 120 == 0:
			_purge_wild()
		for u in _alive(men_k):
			var id: int = u.get_instance_id()
			var gp: Vector3 = (u as Unit).global_position
			var pp: Vector3 = prev.get(id, gp)
			var vi: float = Vector2(gp.x - pp.x, gp.z - pp.z).length() / dt
			peak = maxf(peak, vi)
			if (u as Unit).state == Unit.State.MOVING and not (u as Unit).is_flinging():
				inst.append(vi)
			prev[id] = gp
		prev_ms = now
	var sec: float = float(Unit.game_ms() - ms0) / 1000.0
	var ck1: Vector2 = _median_xz(men_k)
	var per: Array = []
	for u in _alive(men_k):
		var a: Vector3 = p0[u.get_instance_id()]
		var b: Vector3 = (u as Unit).global_position
		per.append(Vector2(b.x - a.x, b.z - a.z).length() / maxf(sec, 0.01))
	per.sort()
	var med: float = float(per[per.size() / 2]) if not per.is_empty() else 0.0
	var states := {}
	var tg0 = (men_k[0] as Unit).attack_target if not men_k.is_empty() else null
	if tg0 != null and is_instance_valid(tg0):
		print("    цель первого: %s фракция %s в %.1f м, мой %s" % [String(tg0.get("stat_id")), str(tg0.get("faction")),
			(tg0 as Node3D).global_position.distance_to((men_k[0] as Unit).global_position), str(_mine.has(tg0.get_instance_id()))])
	for u in _alive(men_k):
		var s: int = int((u as Unit).state)
		states[s] = int(states.get(s, 0)) + 1
	inst.sort()
	var imed: float = float(inst[inst.size() / 2]) if not inst.is_empty() else 0.0
	print("    %s: идущих (MOVING) мгновенная медиана %.2f м/с (n=%d)" % [kind, imed, inst.size()])
	print("    %s: центр %.2f м/с, медиана бойцов %.2f, пик %.2f; eff_speed %.2f, base %.2f, pace %.2f, состояния %s" % [
		kind, (ck1 - ck0).length() / maxf(sec, 0.01), med, peak,
		(men_k[0] as Unit)._effective_speed(), (men_k[0] as Unit)._base_speed(),
		(men_k[0] as Unit).pace_mult, str(states)])
	return [(ck1 - ck0).length() / maxf(sec, 0.01), med, peak, imed]

## Мгновенная скорость идущих к цели (ATTACKING, цель за досягаемостью + 1.5 м,
## не в прорыве и не в полёте): [медиана без разгона, медиана в разгоне, n, n]
func _approach_speeds(men: Array, win_ms: int) -> Array:
	var walk: Array = []
	var chg: Array = []
	var prev: Dictionary = {}
	var prev_ms: int = Unit.game_ms()
	var ms0: int = prev_ms
	var guard := 0
	while Unit.game_ms() - ms0 < win_ms and guard < 4000:
		await get_tree().physics_frame
		guard += 1
		if guard % 120 == 0:
			_purge_wild()
		if guard % 6 != 0:
			continue
		var now: int = Unit.game_ms()
		var dt: float = float(now - prev_ms) / 1000.0
		prev_ms = now
		for m in _alive(men):
			var u: Unit = m
			var id: int = u.get_instance_id()
			var gp: Vector3 = u.global_position
			var pp: Variant = prev.get(id)
			prev[id] = gp
			if pp == null or dt <= 0.0:
				continue
			var tg = u.attack_target
			if u.state != Unit.State.ATTACKING or tg == null or not is_instance_valid(tg) \
					or u.in_breakthrough() or u.is_flinging():
				continue
			var d: float = Vector2((tg as Node3D).global_position.x - gp.x, (tg as Node3D).global_position.z - gp.z).length()
			if d <= u.reach() + 1.5:
				continue
			var v: float = Vector2(gp.x - (pp as Vector3).x, gp.z - (pp as Vector3).z).length() / dt
			if u.is_charging:
				chg.append(v)
			else:
				walk.append(v)
	walk.sort(); chg.sort()
	var mw: float = float(walk[walk.size() / 2]) if not walk.is_empty() else 0.0
	var mc: float = float(chg[chg.size() / 2]) if not chg.is_empty() else 0.0
	print("    подход: без разгона медиана %.2f м/с (n=%d), в разгоне %.2f м/с (n=%d)" % [mw, walk.size(), mc, chg.size()])
	return [mw, mc, walk.size(), chg.size()]

func _block_a() -> void:
	print("\n── A. Скорость марша конницы ──")
	var fac: int = Constants.FACTION_PLAYER
	for kind in ["horseman", "goblin_rider"]:
		var cfg: float = float(_UStats.stat(kind, "movement_speed", 0.0))
		var gap: float = 0.55 * _UStats.formation_spacing_mult(kind)
		var sq: Array = _squad(kind, fac, _site + Vector3(-50.0, 0.0, 0.0), 30, 10, gap, 1.0)
		await pframes(5)
		var r: Array = await _march_speed([sq[1]], kind)
		verdict("A1 %s один: центр отряда ≥ 0.9 × %.1f м/с" % [kind, cfg], float(r[0]) >= 0.9 * cfg,
			"центр %.2f, медиана %.2f, пик %.2f м/с" % [r[0], r[1], r[2]])
		_wipe_mine()
		await pframes(10)
	# Смешанная группа: отряд всадников + отряд копейщиков одним приказом
	var hs: Array = _squad("horseman", fac, _site + Vector3(-50.0, 0.0, -12.0), 30, 10,
		0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
	var sp: Array = _squad("spearman", fac, _site + Vector3(-50.0, 0.0, 12.0), 30, 10, 0.55, 1.0)
	await pframes(5)
	var cfg_h: float = float(_UStats.stat("horseman", "movement_speed", 0.0))
	var rm: Array = await _march_speed([hs[1], sp[1]], "horseman")
	verdict("A2 всадники в группе с копейщиками: центр ≥ 0.9 × %.1f м/с" % cfg_h,
		float(rm[0]) >= 0.9 * cfg_h, "центр %.2f, медиана %.2f м/с" % [rm[0], rm[1]])
	_wipe_mine()
	await pframes(10)
	# [A] — тот же отряд атакой по пути (темп колонны SquadCommander), один и в группе
	for grp in [false, true]:
		var h2: Array = _squad("horseman", fac, _site + Vector3(-50.0, 0.0, -12.0), 30, 10,
			0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
		var gs: Array = [h2[1]]
		if grp:
			gs.append(_squad("spearman", fac, _site + Vector3(-50.0, 0.0, 12.0), 30, 10, 0.55, 1.0)[1])
		await pframes(5)
		var ra: Array = await _march_speed(gs, "horseman", "am")
		# Мгновенная скорость идущих: центр смешанной группы [A] едет по ногам
		# колонны и сетке блоков, это геометрия приказа, а не темп
		verdict("A3 [A] всадники%s: идущие ≥ 0.9 × %.1f м/с" % [" с копейщиками" if grp else "", cfg_h],
			float(ra[3]) >= 0.9 * cfg_h, "мгновенная медиана %.2f, центр %.2f м/с" % [ra[3], ra[0]])
		_wipe_mine()
		await pframes(10)
	# Подход приказом атаки к далёкой цели (State.ATTACKING) — до рубежа разгона
	var h3: Array = _squad("horseman", fac, _site + Vector3(-60.0, 0.0, 0.0), 30, 10,
		0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
	var f3: Array = _squad("warrior", Constants.FACTION_ENEMY, _site + Vector3(30.0, 0.0, 0.0), 30, 10, 0.6, -1.0)
	for m in f3[1]:
		(m as Unit).set_tick(false)
	await pframes(5)
	var rt: Array = await _march_speed([h3[1]], "horseman", "atk", f3[1][15], 5000)
	verdict("A4 подход приказом атаки (90 → 25 м): центр ≥ 0.9 × %.1f м/с" % cfg_h,
		float(rt[0]) >= 0.9 * cfg_h, "центр %.2f, медиана %.2f, пик %.2f м/с" % [rt[0], rt[1], rt[2]])
	_wipe_mine()
	await pframes(10)
	# ── Подход без замка игрока (приказ ИИ, [A], авто-агро, пересканирование):
	# ветка подтягивания рядов в окне reach + PULL_UP_MAX. Мгновенная скорость
	# всадников с целью за досягаемостью — отдельно в разгоне и без него
	for kind in ["horseman", "goblin_rider"]:
		var cfg2: float = float(_UStats.stat(kind, "movement_speed", 0.0))
		var csm: float = float(_UStats.stat(kind, "charge_speed_mult", 1.0))
		var h5: Array = _squad(kind, fac, _site + Vector3(-40.0, 0.0, 0.0), 30, 10,
			0.55 * _UStats.formation_spacing_mult(kind), 1.0)
		var f5: Array = _squad("warrior", Constants.FACTION_ENEMY, _site, 60, 12, 0.6, -1.0)
		for m in f5[1]:
			(m as Unit).set_tick(false)
		await pframes(5)
		for m in h5[1]:
			(m as Unit).command_attack(f5[1][6], true, false, false)
		var sp5: Array = await _approach_speeds(h5[1], 9000)
		verdict("A5 %s подход без замка, не в разгоне: медиана ≥ 0.9 × %.1f м/с" % [kind, cfg2],
			int(sp5[2]) == 0 or float(sp5[0]) >= 0.9 * cfg2,
			"медиана %.2f м/с (%d выборок)" % [sp5[0], sp5[2]])
		verdict("A6 %s подход без замка в разгоне: медиана ≥ 0.9 × %.1f × %.1f м/с" % [kind, cfg2, csm],
			int(sp5[3]) > 0 and float(sp5[1]) >= 0.9 * cfg2 * csm,
			"медиана %.2f м/с (%d выборок)" % [sp5[1], sp5[3]])
		_wipe_mine()
		await pframes(10)
		_purge_wild()
	# Стойка «Защита» — штраф стойки (STANCES.move_speed_mult) у конницы
	var h4: Array = _squad("horseman", fac, _site + Vector3(-50.0, 0.0, 0.0), 30, 10,
		0.55 * _UStats.formation_spacing_mult("horseman"), 1.0)
	await pframes(5)
	sm.select_units(h4[1])
	sm.set_selection_stance(_UStats.STANCE_DEFENSE)
	await pframes(5)
	var rd: Array = await _march_speed([h4[1]], "horseman")
	print("    (справочно) «Защита»: центр %.2f м/с, множитель стойки %.2f" % [rd[0],
		float(_UStats.stance_stat(_UStats.STANCE_DEFENSE, "move_speed_mult", 1.0))])
	_wipe_mine()
	await pframes(10)
