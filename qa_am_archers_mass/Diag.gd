extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## УЧЁТ МОЛЧАНИЯ ЛУЧНИКОВ (ТЗ 22.11.2026, «лучники под [A] не стреляют»)
## ═══════════════════════════════════════════════════════════════════════════
## Общий для стенда qa_am_archers_mass/Test и зонда /Save. Раз в такт sample():
## для каждого стрелка — есть ли в дальности враг (боец или постройка), сколько
## он выстрелил (shots_fired), сколько молчит при враге в дальности. Эпизод
## молчания длиннее silent_ms снимается «фотографией причины» (состояние, цель,
## перезарядка, залп, [A], отход) — по ней и разбирали причины.

var silent_ms: int = 4000
var archers: Array = []          # стрелки под учётом (узлы)
var _last_shots: Dictionary = {} # iid → shots_fired
var _last_shot_ms: Dictionary = {}
var _can_since: Dictionary = {}  # iid → с какого момента враг в дальности (game ms)
var _ep_done: Dictionary = {}    # iid → эпизод уже сфотографирован
var reasons: Dictionary = {}     # причина → число эпизодов
var ex_by: Dictionary = {}       # причина → до 4 примеров
var can_samples := 0             # стрелко-тактов с врагом в дальности
var fired_recent := 0            # из них стрелявших за последние silent_ms
var max_silent_ms := 0
var episodes := 0
var shots_total := 0
var shots_bld := 0               # выстрелы стрелков, чья цель в момент учёта — постройка
var shots_at_sid: Dictionary = {}  # sid цели → выстрелы
var bld_targets := 0
var forest_hidden := 0           # стрелко-тактов, где враг в дальности только за лесом

func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## foes — массив живых чужих бойцов (узлы), blds — чужие постройки
static var last_blds: Array = []

func sample(foes: Array, blds: Array) -> void:
	last_blds = blds
	var now: int = Unit.game_ms()
	var fp := PackedVector2Array()
	for e in foes:
		var p: Vector3 = (e as Node3D).global_position
		fp.append(Vector2(p.x, p.z))
	for a in archers:
		if a == null or not is_instance_valid(a):
			continue
		var u := a as Unit
		if u.is_dead() or u.garrisoned:
			continue
		var iid: int = u.get_instance_id()
		var sh: int = int(u.get("shots_fired"))
		var prev: int = int(_last_shots.get(iid, sh))
		_last_shots[iid] = sh
		if sh > prev:
			shots_total += sh - prev
			_last_shot_ms[iid] = now
			_ep_done.erase(iid)
			var at = u.attack_target
			if at != null and is_instance_valid(at):
				if at is Building:
					shots_bld += sh - prev
				elif at is Unit:
					var tsid: int = (at as Unit).squad_id
					shots_at_sid[tsid] = int(shots_at_sid.get(tsid, 0)) + sh - prev
		var up: Vector3 = u.global_position
		var u2 := Vector2(up.x, up.z)
		var rng: float = u.attack_range
		var can := false
		var forest_only := false
		for q in fp:
			if u2.distance_squared_to(q) <= rng * rng:
				# Сквозь глухой лес цель не видна по правилам игры — не «враг в дальности»
				if u2.distance_to(q) > 3.5 and GameManager.forest_between(up, Vector3(q.x, 0.0, q.y)):
					forest_only = true
					continue
				can = true
				break
		if not can and forest_only:
			forest_hidden += 1
		if not can:
			for b in blds:
				if b == null or not is_instance_valid(b) or (b as Building).is_dead():
					continue
				if _xz(up, (b as Node3D).global_position) <= rng + (b as Building).ring_radius():
					can = true
					break
		if not can:
			_can_since.erase(iid)
			_ep_done.erase(iid)
			continue
		if not _can_since.has(iid):
			_can_since[iid] = now
		var ls: int = int(_last_shot_ms.get(iid, -1000000))
		# Судим такт, только если у стрелка было полное окно в дальности (или
		# он уже выстрелил): только что вошедший ещё не обязан был стрелять
		if now - ls <= silent_ms or now - int(_can_since[iid]) >= silent_ms:
			can_samples += 1
			if now - ls <= silent_ms:
				fired_recent += 1
		var since: int = maxi(int(_can_since[iid]), ls)
		var sil: int = now - since
		max_silent_ms = maxi(max_silent_ms, sil)
		if sil >= silent_ms and not _ep_done.has(iid):
			_ep_done[iid] = true
			episodes += 1
			var r: String = reason(u)
			var key: String = r.split(" |")[0]
			reasons[key] = int(reasons.get(key, 0)) + 1
			var ex: Variant = ex_by.get(key)
			if ex == null:
				ex = []
				ex_by[key] = ex
			if (ex as Array).size() < 4:
				(ex as Array).append("отр %d %s" % [u.squad_id, r])

static func state_name(s: int) -> String:
	match s:
		Unit.State.IDLE: return "IDLE"
		Unit.State.MOVING: return "MOVING"
		Unit.State.ATTACKING: return "ATTACKING"
	return "S%d" % s

## Короткая причина + подробности после « |»
static func reason(u: Unit) -> String:
	var sid: int = u.squad_id
	var at = u.attack_target
	var tg := "нет цели"
	var td := -1.0
	if at != null and is_instance_valid(at):
		var tp: Vector3 = (at as Node3D).global_position
		td = Vector2(tp.x - u.global_position.x, tp.z - u.global_position.z).length()
		if at is Building:
			tg = "цель-постройка"
			td -= (at as Building).ring_radius()
		elif at is Unit:
			tg = "цель-боец" if not (at as Unit).is_dead() else "цель мертва"
	var far: bool = td > u.attack_range + 0.5
	var vm: bool = sid > 0 and GameManager.squad_volley_mode(sid)
	var key: String = state_name(u.state) + "/" + tg
	if far:
		key += " за дальностью"
	if vm and tg != "нет цели" and not far and u._attack_timer <= 0.0:
		key += " (ждёт залпа)"
	if u.retreating:
		key = "отход/" + key
	var am: bool = sid > 0 and GameManager.am_marching.has(sid)
	if am:
		key = "[A] " + key
	var vs := ""
	if vm:
		var sq: Dictionary = GameManager.squads[sid]
		var al := 0
		var ab := 0
		var rd := 0
		for m in (sq["members"] as Array):
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			al += 1
			var mu := m as Unit
			var t = mu.attack_target
			if t != null and is_instance_valid(t) and t is Node3D:
				var dd: float = mu.global_position.distance_to((t as Node3D).global_position)
				var lim: float = mu.attack_range + ((t as Building).ring_radius() if t is Building else 0.0)
				if dd <= lim:
					ab += 1
					if mu._attack_timer <= 0.0:
						rd += 1
		var nw: int = Unit.game_ms()
		vs = " отряд: живых %d могут %d готовы %d, ждёт %d мс, с залпа %d мс, до next %d мс, sweep_tick? %s" % [al, ab, rd,
			nw - int(sq.get("volley_wait", nw)) if int(sq.get("volley_wait", 0)) > 0 else -1,
			nw - int(sq.get("volley_last", 0)), int(sq.get("volley_next", 0)) - nw, str(sq.get("volley_until", 0))]
	return "%s | src=%s d=%.1f r=%.1f atk_t=%.2f snooze=%s залп=%s окно=%s недавно=%s free=%s стойка=%s" % [
		key, u.dbg_src.substr(0, 90), td, u.attack_range, u._attack_timer, str(u._atk_snooze), str(vm),
		str(GameManager.squad_volley_open(sid)), str(GameManager.squad_volley_recent(sid, 6000)),
		str(GameManager.squad_volley_free(sid)), u.stance] + vs + (" | clear=%s sprint=%s idle_wait=%s aggro_t=%.2f radar=%s фаза=%d ход=%s" % [
		str(u._clear_enemy), str(u.sprinting), str(u._idle_wait), u._aggro_timer,
		str(GameManager.squad_radar_active(sid)), int(GameManager.squad_radar_phase(sid)), str(u.player_order_active())]) + _near_bld(u)

func report(title: String) -> void:
	var frac: float = float(fired_recent) / float(maxi(can_samples, 1))
	print("  %s: стрелко-тактов с врагом в дальности %d, из них стрелявших за %.1f с — %.0f %%; эпизодов молчания > %.1f с — %d, наибольшее молчание %.1f с; выстрелов %d (по постройкам %d)" % [
		title, can_samples, float(silent_ms) * 0.001, frac * 100.0, float(silent_ms) * 0.001, episodes,
		float(max_silent_ms) * 0.001, shots_total, shots_bld])
	print("    враг в дальности только за глухим лесом (не считается): %d стрелко-тактов" % forest_hidden)
	var rows: Array = []
	for k in reasons:
		rows.append([k, int(reasons[k])])
	rows.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	for r in rows:
		print("    причина %4d × %s" % [int(r[1]), String(r[0])])
		for e in (ex_by.get(r[0], []) as Array):
			print("        пример: %s" % String(e))

func fired_frac() -> float:
	return float(fired_recent) / float(maxi(can_samples, 1))


static func _near_bld(u: Unit) -> String:
	var best: Building = null
	var bd := INF
	for b in last_blds:
		if b == null or not is_instance_valid(b):
			continue
		var d: float = Vector2((b as Node3D).global_position.x - u.global_position.x, (b as Node3D).global_position.z - u.global_position.z).length() - (b as Building).ring_radius()
		if d < bd:
			bd = d
			best = b
	if best == null:
		return ""
	var near_u = u._find_nearest_enemy_in_range(u.attack_range, "diag")
	return " | постройка %s в %.1f м (кольцо %.1f), may=%s, скан=%s" % [best.get_script().resource_path.get_file(), bd, best.ring_radius(),
		str(u.may_attack_building(best)), ("нет" if near_u == null else String(near_u.name))]
