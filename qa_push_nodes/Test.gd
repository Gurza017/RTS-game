extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: УЗЛЫ СВАЛКИ, ПЛАВНАЯ ИНИЦИАТИВА И ГАРМОШКА (ТЗ 14.11.2026, третье
## письмо — утверждённая архитектура пуша, ручка push_nodes)
## ═══════════════════════════════════════════════════════════════════════════
##   A. 2 на 2 равными (двуручники по 30): |P| в мёртвой зоне, сноса нет,
##      обе стороны бьют
##   B. +1 отряд нашим: инициатива переходит за ≤ B_SWITCH_SEC без скачка
##      (P красных монотонно падает), проигравший СЖИМАЕТСЯ — глубина
##      уменьшается раньше, чем сдвигается тыл (тыл < 0.3 м до исчерпания
##      сжатия), сжатие не глубже половины; победитель сокращает дистанцию
##   C. +2 отряда красным — вектор разворачивается
##   D. «Защита» [S] копейщиков при живом переднем ряде массой не сдвигается
##   E. Проигрывающие бьют: удары/с ≥ 80 % клинча, «без удара 3 с при враге
##      в досягаемости» ≈ 0
##   F. Рывок свежего удара гаснет (вес вошедшего через 1 с больше, чем через 5 с)
## Пороги — из GameManager.PUSH_* (правило 10). Жизни ×LIFE — меряется поведение.
## Запуск: godot --headless --path . res://qa_push_nodes/Test.tscn [-- knob=push_nodes:0]

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")
const P := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const LIFE := 200.0
const KIND := "swordsman"
const B_SWITCH_SEC := 1.5
const STALL_SEC := 3.0

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _all: Array = []

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(420.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 420 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_push_nodes: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	# Взмах двуручника отбрасывает три цели своей механикой оружия
	# (Swordsman._sweep_knock → apply_knockback) — это не масса; стенд судит
	# массу и отброс взмахом снимает
	if "_sweep_knock" in u:
		u.set("_sweep_knock", 0.0)
	return u

## Отряд n бойцов, cols в шеренге, фронт по dir_x (+1 — к +X), ряды вглубь
func _squad(kind: String, fac: int, front: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := front + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u.max_health *= LIFE
		u.current_health = u.max_health
		GameManager.add_to_squad(sid, u)
		men.append(u)
		_all.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	return men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead())

func _kill_all() -> void:
	for u in _all:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)
	_all.clear()

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

func _st(sid: int) -> Array:
	var v: Variant = GameManager.push_state.get(sid)
	return v if v != null else []

func _p(sid: int) -> float:
	var a: Array = _st(sid)
	return float(a[0]) if not a.is_empty() else 0.0

func _mode(sid: int) -> int:
	var a: Array = _st(sid)
	return int(a[1]) if not a.is_empty() else 0

func _strikes(men: Array) -> int:
	var n := 0
	for m in _alive(men):
		n += (m as Unit)._strike_count
	return n

func _pct(xs: Array, q: float) -> float:
	if xs.is_empty():
		return 0.0
	var s: Array = xs.duplicate()
	s.sort()
	return float(s[clampi(int(float(s.size() - 1) * q), 0, s.size() - 1)])

func _xs(men: Array) -> Array:
	var xs: Array = []
	for m in _alive(men):
		xs.append((m as Unit).global_position.x)
	return xs

## Ближайший живой чужой (по сетке узлов), INF — нет в r
func _foe_dist(u: Unit, r: float) -> float:
	var best: float = INF
	var p: Vector3 = u.global_position
	for n in GameManager.unit_grid.query_radius(p, r):
		var v := n as Unit
		if v == null or v.is_dead() or v.faction == u.faction:
			continue
		best = minf(best, Vector2(v.global_position.x - p.x, v.global_position.z - p.z).length())
	return best

## Ждать игровых секунд, по физкадрам, с потолком
func _wait_sec(sec: float) -> void:
	var t0: int = Unit.game_ms()
	var g := 0
	while Unit.game_ms() < t0 + int(sec * 1000.0) and g < int(sec * 200.0) + 600:
		await pframes(5)
		g += 5

func _wait_in_state(sids: Array, sec: float) -> bool:
	var t0: int = Unit.game_ms()
	var g := 0
	while Unit.game_ms() < t0 + int(sec * 1000.0) and g < 6000:
		var all_in := true
		for s in sids:
			if not GameManager.push_state.has(int(s)):
				all_in = false
		if all_in:
			return true
		await pframes(5)
		g += 5
	return false

## «Замерли»: живой с чужим в досягаемости и без удара STALL_SEC; доля замеров
class Freeze:
	var last_c: Dictionary = {}
	var last_t: Dictionary = {}
	var zone := 0
	var frozen := 0
	func sample(men: Array, now: int, owner) -> void:
		for m in men:
			if not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var u: Unit = m
			var id: int = u.get_instance_id()
			if not last_c.has(id) or int(last_c[id]) != u._strike_count:
				last_c[id] = u._strike_count
				last_t[id] = now
			var fd: float = owner._foe_dist(u, 6.0)
			if fd <= u.reach() + 0.3:
				zone += 1
				if now - int(last_t[id]) >= int(3000):
					frozen += 1
	func frac() -> float:
		return float(frozen) / float(maxi(zone, 1))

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
	_Opt.mass_push = not ("nomass" in OS.get_cmdline_user_args())
	_Opt.mass_drift = true
	main._clear_area_of_resources(_site, 80.0)
	_purge_wild(_site, 110.0)
	await pframes(5)
	print("  ручка push_nodes = %s; мёртвая зона %.2f, τ %.1f с, сжатие до %.2f" % [
		str(_Opt.push_nodes), GameManager.PUSH_DEAD, GameManager.PUSH_TAU, GameManager.PUSH_CMP_MIN])
	if not _Opt.push_nodes:
		print("  (ручка выключена — вердикты судят новую архитектуру и ожидаемо краснеют)")
	var only: String = ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			only = String(a).substr(5)
	if only == "" or only != "D":
		await _blocks_abcef()
	_kill_all()
	await pframes(20)
	_purge_wild(_site, 110.0)
	await pframes(5)
	await _block_d()
	_kill_all()
	_finish()

func _blocks_abcef() -> void:
	# ── A. 2 на 2 равными ───────────────────────────────────────────────────
	print("\n── A. 2 × 30 двуручников против 2 × 30 — клинч ──")
	var fp := _site + Vector3(-1.2, 0.0, 0.0)
	var fr := _site + Vector3(1.2, 0.0, 0.0)
	var p1: Array = _squad(KIND, P, fp + Vector3(0, 0, -5.2), 30, 10, 1.0, 1.0)
	var p2: Array = _squad(KIND, P, fp + Vector3(0, 0, 5.2), 30, 10, 1.0, 1.0)
	var r1: Array = _squad(KIND, R, fr + Vector3(0, 0, -5.2), 30, 10, 1.0, -1.0)
	var r2: Array = _squad(KIND, R, fr + Vector3(0, 0, 5.2), 30, 10, 1.0, -1.0)
	var P1: int = p1[0]; var P2: int = p2[0]; var R1: int = r1[0]; var R2: int = r2[0]
	var pm: Array = (p1[1] as Array) + (p2[1] as Array)
	var rm: Array = (r1[1] as Array) + (r2[1] as Array)
	await pframes(5)
	GameManager.squad_attack_squad(P1, R1, true)
	GameManager.squad_attack_squad(P2, R2, true)
	GameManager.squad_attack_squad(R1, P1, true)
	GameManager.squad_attack_squad(R2, P2, true)
	var met: bool = await _wait_in_state([P1, P2, R1, R2], 15.0)
	await _wait_sec(3.0)
	var root_same: bool = met and int(_st(P1)[3]) == int(_st(R1)[3]) and int(_st(P1)[3]) == int(_st(P2)[3])
	var pmax := 0.0
	var moving_ticks := 0
	var ticks := 0
	var tk0: int = GameManager.push_ticks
	var hp0: int = _strikes(pm)
	var hr0: int = _strikes(rm)
	var t0: int = Unit.game_ms()
	var fz_a := Freeze.new()
	while Unit.game_ms() < t0 + 8000:
		await pframes(5)
		fz_a.sample(rm + pm, Unit.game_ms(), self)
		if GameManager.push_ticks != tk0:
			tk0 = GameManager.push_ticks
			ticks += 1
			var mv := false
			for s in [P1, P2, R1, R2]:
				pmax = maxf(pmax, absf(_p(s)))
				if _mode(s) != 0:
					mv = true
			if mv:
				moving_ticks += 1
	var dt_a: float = float(Unit.game_ms() - t0) * 0.001
	var rate_r_a: float = float(_strikes(rm) - hr0) / dt_a
	var rate_p_a: float = float(_strikes(pm) - hp0) / dt_a
	print("  A: узел один=%s, |P| до %.3f, тактов со сносом %d из %d, удары/с наши %.1f, красные %.1f" % [
		str(root_same), pmax, moving_ticks, ticks, rate_p_a, rate_r_a])
	verdict("A1 четыре отряда — один узел свалки", root_same)
	verdict("A2 равные силы — |P| в мёртвой зоне (< %.2f)" % GameManager.PUSH_DEAD, pmax < GameManager.PUSH_DEAD,
		"|P| до %.3f" % pmax)
	verdict("A3 сноса нет (тактов со сносом ≤ 10 %)", moving_ticks <= maxi(1, ticks / 10),
		"%d из %d" % [moving_ticks, ticks])
	verdict("A4 обе стороны бьют", rate_p_a > 1.0 and rate_r_a > 1.0, "наши %.1f/с, красные %.1f/с" % [rate_p_a, rate_r_a])

	# ── B. +1 отряд нашим ───────────────────────────────────────────────────
	print("\n── B. +1 отряд двуручников нашим (во фланг R1) ──")
	var p3: Array = _squad(KIND, P, fp + Vector3(-1.0, 0, -16.0), 30, 10, 1.0, 1.0)
	var P3: int = p3[0]
	pm += p3[1] as Array
	await pframes(3)
	GameManager.squad_attack_squad(P3, R1, true)
	var joined: bool = await _wait_in_state([P3], 20.0)
	var t_join: int = Unit.game_ms()
	# Гармошка — по отряду R1 (если он не проигрывает — по R2)
	var r1m: Array = r1[1]
	# Всё — вдоль оси сноса R1 («прочь» = скорость сноса), а не по X: удар во
	# фланг поворачивает фронт. Ось берётся с первого такта сноса
	var p_in: Dictionary = {}
	for m in _alive(r1m):
		var gp: Vector3 = (m as Unit).global_position
		p_in[(m as Unit).get_instance_id()] = Vector2(gp.x, gp.z)
	var away := Vector2.ZERO
	var pmed0: float = _pct(_xs(pm), 0.5)
	var t_switch: float = INF
	var ps: Array = []          # P красного R1 по тактам после входа
	var dbg: Array = []
	var rear_at_exhaust: float = INF
	var exhausted := false
	var max_rear_before := 0.0
	tk0 = GameManager.push_ticks
	var hr1: int = _strikes(rm)
	var fz_b := Freeze.new()
	var tb: int = Unit.game_ms()
	var t_impulse_1 := -1.0
	var w_1 := 0.0
	var w_5 := 0.0
	while Unit.game_ms() < t_join + 14000:
		await pframes(5)
		var now: int = Unit.game_ms()
		fz_b.sample(rm, now, self)
		if GameManager.push_ticks != tk0:
			tk0 = GameManager.push_ticks
			var pr: float = minf(_p(R1), _p(R2))
			ps.append(_p(R1))
			var cmpv: Variant = GameManager._push_cmp.get(R1)
			dbg.append("%d/%s" % [_mode(R1), "-" if cmpv == null else str(snappedf(float(cmpv), 0.01))])
			if t_switch == INF and pr <= -GameManager.PUSH_DEAD:
				t_switch = float(now - t_join) * 0.001
		if away != Vector2.ZERO:
			for m in _alive(r1m):
				var ub: Unit = m
				var idb: int = ub.get_instance_id()
				var gb: Vector3 = ub.global_position
				var lb: Variant = _b_last.get(idb)
				_b_last[idb] = Vector2(gb.x, gb.z)
				if lb == null or not p_in.has(idb):
					continue
				var dd: float = (Vector2(gb.x, gb.z) - (lb as Vector2)).dot(away)
				var third: int = 0
				var a0b: float = (p_in[idb] as Vector2).dot(away)
				if a0b >= _b_thr.y: third = 2
				elif a0b >= _b_thr.x: third = 1
				var key: String = "%d:%s" % [third, "отлёт" if (ub._fling_vel.x != 0.0 or ub._fling_vel.z != 0.0) else (
					"снос" if GameManager.army.push_vel(ub._soa).length() > 0.001 else "шаг")]
				_b_by[key] = float(_b_by.get(key, 0.0)) + dd
		if away == Vector2.ZERO:
			var stv: Variant = GameManager.push_state.get(R1)
			if stv != null and ((stv as Array)[2] as Vector2).length() > 0.001:
				away = ((stv as Array)[2] as Vector2).normalized()
				var pz: Array = []
				for idz in p_in:
					pz.append((p_in[idz] as Vector2).dot(away))
				_b_thr = Vector2(_pct(pz, 0.33), _pct(pz, 0.67))
		# Тыл R1 до исчерпания сжатия
		if not exhausted and away != Vector2.ZERO:
			var cv: Variant = GameManager._push_cmp.get(R1)
			var pr0: Array = []
			for id0 in p_in:
				pr0.append((p_in[id0] as Vector2).dot(away))
			var thr_r: float = _pct(pr0, 0.67)
			var rsum := 0.0
			var rn := 0
			for m in _alive(r1m):
				var id: int = (m as Unit).get_instance_id()
				if p_in.has(id) and (p_in[id] as Vector2).dot(away) >= thr_r:
					var gq: Vector3 = (m as Unit).global_position
					rsum += (Vector2(gq.x, gq.z) - (p_in[id] as Vector2)).dot(away)
					rn += 1
			var rmean: float = rsum / float(maxi(rn, 1))
			max_rear_before = maxf(max_rear_before, rmean)
			if cv != null and float(cv) <= GameManager.PUSH_CMP_MIN + 0.01:
				exhausted = true
				rear_at_exhaust = rmean
		# Вес вошедшего — через 1.2 с и через 5 с
		var sqv: Variant = GameManager.squads.get(P3)
		if sqv != null:
			if w_1 == 0.0 and now - t_join >= 1200:
				w_1 = GameManager._push_weight(P3, sqv, now).x
			if w_5 == 0.0 and now - t_join >= 5000:
				w_5 = GameManager._push_weight(P3, sqv, now).x
	var dt_b: float = float(Unit.game_ms() - tb) * 0.001
	var rate_r_b: float = float(_strikes(rm) - hr1) / dt_b
	if away == Vector2.ZERO:
		away = Vector2(1.0, 0.0)
	var pa0: Array = []
	for id0 in p_in:
		pa0.append((p_in[id0] as Vector2).dot(away))
	var pa1: Array = []
	for m in _alive(r1m):
		var gq1: Vector3 = (m as Unit).global_position
		pa1.append(Vector2(gq1.x, gq1.z).dot(away))
	var depth0: float = _pct(pa0, 0.9) - _pct(pa0, 0.1)
	var depth1: float = _pct(pa1, 0.9) - _pct(pa1, 0.1)
	# Разбор по третям глубины (вдоль оси на входе): перед / середина / тыл
	var thr_f: float = _pct(pa0, 0.33)
	var thr: float = _pct(pa0, 0.67)
	var g3 := [0.0, 0.0, 0.0]
	var n3 := [0, 0, 0]
	for m in _alive(r1m):
		var id3: int = (m as Unit).get_instance_id()
		if not p_in.has(id3):
			continue
		var a_0: float = (p_in[id3] as Vector2).dot(away)
		var gi: int = 0 if a_0 < thr_f else (2 if a_0 >= thr else 1)
		var gq3: Vector3 = (m as Unit).global_position
		g3[gi] += (Vector2(gq3.x, gq3.z) - (p_in[id3] as Vector2)).dot(away)
		n3[gi] += 1
	print("     ось сноса R1 (%.2f, %.2f)" % [away.x, away.y])
	var bk: Array = _b_by.keys()
	bk.sort()
	var bs: Array = []
	for k in bk:
		bs.append("%s %+.1f" % [k, float(_b_by[k])])
	print("     сумма сдвигов R1 по третям (0 перед) и причине: %s" % ", ".join(bs))
	print("     R1 сдвиг вдоль оси (+ прочь): перед %+.2f, середина %+.2f, тыл %+.2f м" % [
		g3[0] / maxf(n3[0], 1), g3[1] / maxf(n3[1], 1), g3[2] / maxf(n3[2], 1)])
	var pmed1: float = _pct(_xs(pm), 0.5)
	# Монотонность: P красного не растёт больше чем на шум между тактами,
	# пока не дошёл до своего минимума
	var mono := true
	var jumps := 0.0
	var pmin_i := 0
	for i in range(ps.size()):
		if float(ps[i]) < float(ps[pmin_i]):
			pmin_i = i
	for i in range(1, pmin_i + 1):
		var dlt: float = float(ps[i]) - float(ps[i - 1])
		if dlt > 0.03:
			mono = false
		jumps = maxf(jumps, absf(dlt))
	print("  B: вошёл=%s, смена инициативы через %.2f с, P R1 по тактам %s" % [str(joined), t_switch,
		str(ps.slice(0, mini(ps.size(), 14)).map(func(v): return snappedf(float(v), 0.01)))])
	print("     R1 режим/сжатие по тактам: %s" % str(dbg.slice(0, mini(dbg.size(), 28))))
	print("     глубина R1 %.2f → %.2f м, тыл до исчерпания сжатия до %.2f м (в миг исчерпания %s), сжатие исчерпано=%s" % [
		depth0, depth1, max_rear_before, "—" if rear_at_exhaust == INF else "%.2f м" % rear_at_exhaust, str(exhausted)])
	print("     медиана наших по X %.2f → %.2f (к красным +), удары красных/с %.1f (клинч %.1f), «замерли» красных %.0f %%" % [
		pmed0, pmed1, rate_r_b, rate_r_a, 100.0 * fz_b.frac()])
	verdict("B1 инициатива перешла за ≤ %.1f с после входа подкрепления" % B_SWITCH_SEC,
		joined and t_switch <= B_SWITCH_SEC, "%.2f с" % t_switch)
	verdict("B2 без скачка: P красных монотонно падает (рост между тактами ≤ 0.03, шаг ≤ 0.2)",
		mono and jumps <= 0.2 and ps.size() >= 3, "наибольший шаг %.3f" % jumps)
	verdict("B3 проигравший сжимается: глубина уменьшилась (≥ 0.3 м)", depth1 <= depth0 - 0.3,
		"%.2f → %.2f м" % [depth0, depth1])
	verdict("B4 тыл стоит, пока сжатие не исчерпано (< 0.3 м)", max_rear_before < 0.3,
		"до %.2f м" % max_rear_before)
	verdict("B5 сжатие не глубже половины строя", depth1 >= depth0 * GameManager.PUSH_CMP_MIN - 0.4,
		"%.2f при начале %.2f" % [depth1, depth0])
	verdict("B6 победитель сокращает дистанцию (медиана наших к красным ≥ 0.3 м)", pmed1 - pmed0 >= 0.3,
		"%+.2f м" % (pmed1 - pmed0))
	print("\n── E. Проигрывающие бьют ──")
	verdict("E1 удары проигрывающих/с ≥ 80 % клинча", rate_r_b >= rate_r_a * 0.8,
		"%.1f против %.1f" % [rate_r_b, rate_r_a])
	verdict("E2 без удара %d с при враге в досягаемости ≤ 5 %%" % int(STALL_SEC), fz_b.frac() <= 0.05,
		"%.0f %% (клинч %.0f %%)" % [100.0 * fz_b.frac(), 100.0 * fz_a.frac()])
	print("\n── F. Рывок свежего удара гаснет ──")
	var sq3: Variant = GameManager.squads.get(P3)
	var base: float = 0.0
	if sq3 != null:
		base = float((sq3 as Dictionary)["members"].size()) * _UStats.push_weight(KIND) \
			* (GameManager.PUSH_MORALE_MIN + (1.0 - GameManager.PUSH_MORALE_MIN) * GameManager.squad_morale_frac(P3))
	print("  F: вес вошедшего через 1.2 с %.1f, через 5 с %.1f, база %.1f" % [w_1, w_5, base])
	verdict("F1 через 1.2 с вес больше, чем через 5 с (рывок)", w_1 > w_5 * 1.1, "%.1f против %.1f" % [w_1, w_5])
	verdict("F2 через 5 с рывок погас (вес ≈ база, ±5 %)", base > 0.0 and absf(w_5 - base) <= base * 0.05,
		"%.1f против %.1f" % [w_5, base])

	# ── C. +2 отряда красным ────────────────────────────────────────────────
	print("\n── C. +2 отряда красным (по 45) ──")
	var r3: Array = _squad(KIND, R, fr + Vector3(3.0, 0, -18.0), 45, 15, 1.0, -1.0)
	var r4: Array = _squad(KIND, R, fr + Vector3(3.0, 0, 17.0), 45, 15, 1.0, -1.0)
	var R3: int = r3[0]; var R4: int = r4[0]
	await pframes(3)
	GameManager.squad_attack_squad(R3, P3, true)
	GameManager.squad_attack_squad(R4, P2, true)
	var cj: bool = await _wait_in_state([R3, R4], 20.0)
	var t_c: int = Unit.game_ms()
	var flipped := false
	var t_flip: float = INF
	while Unit.game_ms() < t_c + 8000:
		await pframes(5)
		var pp: float = minf(_p(P1), minf(_p(P2), _p(P3)))
		var rr: float = maxf(_p(R1), _p(R2))
		if pp <= -GameManager.PUSH_DEAD and rr >= GameManager.PUSH_DEAD:
			flipped = true
			t_flip = float(Unit.game_ms() - t_c) * 0.001
			break
	print("  C: вошли=%s, P наших %.2f/%.2f/%.2f, красных %.2f/%.2f, разворот через %.2f с" % [
		str(cj), _p(P1), _p(P2), _p(P3), _p(R1), _p(R2), t_flip])
	verdict("C1 подкрепление красных разворачивает вектор (наши P ≤ −зоны, красные ≥ +зоны)", flipped,
		"%.2f с" % t_flip)

var _b_last: Dictionary = {}
var _b_by: Dictionary = {}
var _b_thr := Vector2.ZERO
var _d_fling := 0
var _d_back := 0.0
var _d_by: Dictionary = {}
var _d_last: Dictionary = {}

## Мечники, а не двуручники: взмах двуручника отбрасывает три цели своей
## механикой оружия (Swordsman._sweep_knock → apply_knockback) — это не масса,
## и D судит именно массу
const D_FOE := "warrior"

func _block_d() -> void:
	print("\n── D. «Защита» [S]: 2 × 30 копейщиков против 3 × 30 мечников ──")
	var fp := _site + Vector3(-1.2, 0.0, 0.0)
	var fr := _site + Vector3(1.2, 0.0, 0.0)
	var s1: Array = _squad("spearman", P, fp + Vector3(0, 0, -5.0), 30, 10, 0.9, 1.0)
	var s2: Array = _squad("spearman", P, fp + Vector3(0, 0, 5.0), 30, 10, 0.9, 1.0)
	var sm: Array = (s1[1] as Array) + (s2[1] as Array)
	for m in sm:
		(m as Unit).set_stance("defense")
	var foes: Array = []
	var foes_u: Array = []
	for k in range(3):
		var r: Array = _squad(D_FOE, R, fr + Vector3(float(k) * 3.5, 0, (float(k) - 1.0) * 4.0), 30, 10, 1.0, -1.0)
		foes.append(r[0])
		foes_u += r[1]
	await pframes(5)
	for k in range(3):
		GameManager.squad_attack_squad(int(foes[k]), int(s1[0]) if k < 2 else int(s2[0]), true)
	var met: bool = await _wait_in_state([int(s1[0])], 15.0)
	await _wait_sec(1.0)
	var x0: float = _pct(_xs(sm), 0.5)
	var post0: Dictionary = {}
	for m in _alive(sm):
		post0[(m as Unit).get_instance_id()] = (m as Unit).global_position.x
	var pmin := 0.0
	var t0: int = Unit.game_ms()
	while Unit.game_ms() < t0 + 10000:
		await pframes(5)
		pmin = minf(pmin, minf(_p(int(s1[0])), _p(int(s2[0]))))
		for m in _alive(sm):
			var uu: Unit = m
			if uu._fling_vel.x != 0.0 or uu._fling_vel.z != 0.0:
				_d_fling += 1
			var idq: int = uu.get_instance_id()
			var lp: Variant = _d_last.get(idq)
			if lp != null:
				var ddx: float = uu.global_position.x - float(lp)
				if ddx < -0.005:
					_d_back += ddx
					var kst: String = "%d/%s" % [int(uu.state), str(uu._fling_vel.x != 0.0)]
					_d_by[kst] = float(_d_by.get(kst, 0.0)) + ddx
			_d_last[idq] = uu.global_position.x
		if (Unit.game_ms() - t0) % 5000 < 90:
			var vmax := 0.0
			var held := 0
			var dsum := 0.0
			var dn := 0
			for m in _alive(sm):
				var u: Unit = m
				vmax = maxf(vmax, GameManager.army.push_vel(u._soa).length())
				if u._mass_hold_until > Unit.game_ms():
					held += 1
				var id1: int = u.get_instance_id()
				if post0.has(id1):
					dsum += u.global_position.x - float(post0[id1])
					dn += 1
			var slx := 0.0
			var sln := 0
			for sl in (GameManager.squads[int(s1[0])] as Dictionary).get("slots", []):
				slx += (sl as Vector3).x
				sln += 1
			var front := -1e9
			var fu: Unit = null
			for m in _alive(sm):
				if (m as Unit).global_position.x > front:
					front = (m as Unit).global_position.x
					fu = m
			var fx := 0.0
			for m in _alive(foes_u):
				fx += (m as Unit).global_position.x
			print("    D диаг t=%.1f: |v| макс %.3f, удержано %d, ср. сдвиг %.2f, сост %d, разметка x %.2f, фронт S %.2f, ср. x врагов %.2f, цель фронта %s" % [
				float(Unit.game_ms() - t0) / 1000.0, vmax, held, dsum / maxf(1.0, float(dn)), int((sm[0] as Unit).state),
				slx / maxf(1.0, float(sln)), front, fx / maxf(1.0, float(_alive(foes_u).size())),
				str(fu.attack_target != null and is_instance_valid(fu.attack_target))])
	# Сдвиг — по каждому выжившему от его же точки (медиана живых едет и от
	# гибели переднего ряда, без всякого сноса)
	var dxs: Array = []
	for m in _alive(sm):
		var id0: int = (m as Unit).get_instance_id()
		if post0.has(id0):
			dxs.append((m as Unit).global_position.x - float(post0[id0]))
	dxs.sort()
	var dmed: float = float(dxs[dxs.size() / 2]) if not dxs.is_empty() else 0.0
	# Передний ряд — треть бойцов с наибольшим X в начале окна: масса давит
	# фронт; тыл и фланги при охвате законно разворачиваются к обходящим
	var x0s: Array = post0.values()
	x0s.sort()
	var fr_cut: float = float(x0s[int(x0s.size() * 2 / 3)]) if not x0s.is_empty() else 0.0
	var fdx: Array = []
	for m in _alive(sm):
		var id2: int = (m as Unit).get_instance_id()
		if post0.has(id2) and float(post0[id2]) >= fr_cut:
			fdx.append((m as Unit).global_position.x - float(post0[id2]))
	fdx.sort()
	var fmed: float = float(fdx[fdx.size() / 2]) if not fdx.is_empty() else 0.0
	print("  D диаг: кадров с отлётом %d, назад суммарно %.2f м, по состоянию/отлёту %s" % [_d_fling, _d_back, str(_d_by)])
	print("  D: сдвиг выживших — весь строй %.2f м, передний ряд (%d) %.2f м" % [dmed, fdx.size(), fmed])
	var x1: float = x0 + fmed
	print("  D: выживших %d из %d, медиана живых по X %.2f" % [dxs.size(), post0.size(), _pct(_xs(sm), 0.5)])
	print("  D: стена=%s/%s, коробка=%s, сдвиг ударом выключен" % [str(GameManager.push_immovable(int(s1[0]))),
		str(GameManager.push_immovable(int(s2[0]))), str(not GameManager.box.box_of(int(s1[0])).is_empty())])
	print("  D: в узле=%s, P [S] до %.2f, медиана копейщиков по X %.2f → %.2f, режимы %d/%d" % [
		str(met), pmin, x0, x1, _mode(int(s1[0])), _mode(int(s2[0]))])
	verdict("D1 «Защита» проигрывает по весу (P ≤ −зоны) — сцена воспроизведена", pmin <= -GameManager.PUSH_DEAD,
		"P до %.2f" % pmin)
	# 01.12.2026 (push_wall_cmp, решение владельца): «Защита» упруго поджимается —
	# передний ряд отходит не дальше запаса сжатия, тыл стоит
	var dep0: float = (float(x0s[x0s.size() - 1]) - float(x0s[0])) if x0s.size() > 1 else 0.0
	var budget: float = (dep0 * (1.0 - GameManager.PUSH_WALL_CMP_MIN) + 0.3) if _Opt.push_wall_cmp else 0.3
	verdict("D2 «Защита»: передний ряд при живом строе не дальше упругого поджатия (< %.2f м)" % budget,
		absf(x1 - x0) < budget, "%.2f м (глубина %.2f)" % [x1 - x0, dep0])
	if _Opt.push_wall_cmp:
		var rr_cut: float = float(x0s[int(x0s.size() / 3)]) if not x0s.is_empty() else 0.0
		var rdx: Array = []
		for m in _alive(sm):
			var id3: int = (m as Unit).get_instance_id()
			if post0.has(id3) and float(post0[id3]) <= rr_cut:
				rdx.append((m as Unit).global_position.x - float(post0[id3]))
		rdx.sort()
		var rmed: float = float(rdx[rdx.size() / 2]) if not rdx.is_empty() else 0.0
		print("  D: тыл «Защиты» (%d) %.2f м" % [rdx.size(), rmed])
		verdict("D3 «Защита»: тыл не отступает целиком (< 0.3 м)", absf(rmed) < 0.3, "%.2f м" % rmed)
