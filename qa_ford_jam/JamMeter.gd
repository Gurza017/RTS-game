extends RefCounted
## ИЗМЕРИТЕЛЬ ЗАТОРА У БРОДА (общий для qa_ford_jam/Probe и /Mass): кто из
## отрядов игрока перешёл русло, кто стоит на своём берегу (сдвиг центра
## < 1.5 м за выборку) и почему — состояния, стойка, поля командира [A],
## признаки бойцов, ветка подхода (при profile_physics), точка хода, маршрут.
## sample(t) зовётся раз в STEP_SEC игровых секунд.

const _Opt := preload("res://scripts/perf_config.gd")
const FLAGS := ["_auto_pilot", "_pursuit_anchored", "_melee_grip", "_enemy_contact", "_rear_press",
	"_wall_hold", "_ally_wait", "_queue_wait", "_nav_dead_end", "_pull_up", "_march_leased",
	"_approach_hold", "target_lock", "_phys_asleep", "_mixing", "_box_moving"]
const STEP_SEC := 5.0

var main = null
var sc = null
var _h_units: Array = []
var _h_sids: Array = []
var _g_units: Array = []
var _band := 12.5
var _prev_c: Dictionary = {}     # sid → центр выборку назад
var _stand_sec: Dictionary = {}  # sid → сколько секунд подряд стоит у входа
var _stand_tot: Dictionary = {}  # sid → всего секунд «стоит у входа»
var _cross_t: Dictionary = {}    # sid → когда центр перешёл русло
var _timeline: Array = []

func setup(m, commander, h_units: Array, h_sids: Array, g_units: Array) -> void:
	main = m
	sc = commander
	_h_units = h_units
	_h_sids = h_sids
	_g_units = g_units
	_band = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	for sid in _h_sids:
		var al: Array = _members(int(sid))
		if not al.is_empty():
			_prev_c[int(sid)] = _centre(al)

func _alive(list: Array) -> Array:
	var out: Array = []
	for u in list:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _members(sid: int) -> Array:
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return []
	return _alive((raw as Dictionary)["members"] as Array)

var _standing_now: Array = []
func sample(t: float) -> void:
	_standing_now = []
	for sid_v in _h_sids:
		var sid: int = int(sid_v)
		var al: Array = _members(sid)
		if al.is_empty():
			continue
		var c: Vector2 = _centre(al)
		var pc: Vector2 = _prev_c.get(sid, c)
		_prev_c[sid] = c
		var rx: float = main.river_x(c.y)
		if c.x > rx + _band:
			if not _cross_t.has(sid):
				_cross_t[sid] = t
			_stand_sec[sid] = 0.0
			continue
		if c.x < rx - _band and c.distance_to(pc) < 1.5:
			_stand_sec[sid] = float(_stand_sec.get(sid, 0.0)) + STEP_SEC
			_stand_tot[sid] = float(_stand_tot.get(sid, 0.0)) + STEP_SEC
			_standing_now.append(sid)
		else:
			_stand_sec[sid] = 0.0

func _centre(al: Array) -> Vector2:
	var xs: Array = []
	var zs: Array = []
	for u in al:
		xs.append((u as Unit).global_position.x)
		zs.append((u as Unit).global_position.z)
	xs.sort(); zs.sort()
	return Vector2(float(xs[xs.size() / 2]), float(zs[zs.size() / 2]))

func counts() -> Array:
	var west := 0
	var band := 0
	var east := 0
	for u in _alive(_h_units):
		var p: Vector3 = (u as Unit).global_position
		var rx: float = main.river_x(p.z)
		if p.x > rx + _band: east += 1
		elif p.x < rx - _band: west += 1
		else: band += 1
	return [west, band, east]

func line(t: float) -> void:
	var c: Array = counts()
	var sq_live := 0
	for sid in _h_sids:
		if not _members(int(sid)).is_empty():
			sq_live += 1
	var long_n := 0
	for sid in _standing_now:
		if float(_stand_sec.get(sid, 0.0)) >= 15.0:
			long_n += 1
	_timeline.append([t, c[0], c[1], c[2], _cross_t.size(), _standing_now.size(), long_n])
	print("  t=%3.0f с: бойцов запад %d / русло %d / перешло %d (живых %d) | отрядов перешло %d из %d, стоит у входа %d (из них ≥15 с — %d) | орды %d" % [
		t, c[0], c[1], c[2], int(c[0]) + int(c[1]) + int(c[2]), _cross_t.size(), sq_live, _standing_now.size(), long_n,
		_alive(_g_units).size()])

func _flags(u: Unit) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if u._box_on: parts.append("коробка")
	if u._mass_hold_until > Unit.game_ms(): parts.append("удержание_сноса")
	if u.get("_atk_snooze") == true: parts.append("дрёма")
	if u.retreating: parts.append("отход")
	if u.sprinting: parts.append("бег")
	if u.pace_mult != 1.0: parts.append("темп%.2f" % u.pace_mult)
	for k in FLAGS:
		var v: Variant = u.get(k)
		if v == null:
			continue
		if (v is bool and bool(v)) or ((v is int or v is float) and float(v) > 0.0):
			parts.append(String(k))
	if _Opt.profile_physics and u.state == Unit.State.ATTACKING:
		parts.append(String(Unit.PA_TAGS[u._pa_tag]) if u._pa_tag < Unit.PA_TAGS.size() else "pa%d" % u._pa_tag)
	return ",".join(parts)

## Чужой боец: род, сторона, отряд, где, сколько до центра нашего отряда, берег
func _foe_desc(raw, c: Vector2) -> String:
	if raw == null or typeof(raw) != TYPE_OBJECT or not is_instance_valid(raw):
		return "нет"
	var f := raw as Unit
	if f == null:
		return "не боец"
	var p: Vector3 = f.global_position
	var rx: float = main.river_x(p.z)
	var bank: String = "восток" if p.x > rx + _band else ("запад" if p.x < rx - _band else "русло")
	return "%s/ф%d/отр%d%s HP %.0f%% у (%.0f, %.0f) %s, до центра %.0f м" % [f.stat_id, f.faction, f.squad_id,
		"/мёртв" if f.is_dead() else "", 100.0 * f.current_health / maxf(f.max_health, 1.0), p.x, p.z, bank, Vector2(p.x - c.x, p.z - c.y).length()]

func _sq_desc(fsid: int, c: Vector2) -> String:
	var al: Array = _members(fsid)
	if al.is_empty():
		return "%d(пуст)" % fsid
	var fc: Vector2 = GameManager.squad_centre_xz(fsid)
	var rx: float = main.river_x(fc.y)
	var bank: String = "восток" if fc.x > rx + _band else ("запад" if fc.x < rx - _band else "русло")
	return "%d(%s×%d у (%.0f, %.0f) %s, до центра %.0f м)" % [fsid, GameManager.squad_type(fsid), al.size(),
		fc.x, fc.y, bank, Vector2(fc.x - c.x, fc.y - c.y).length()]

func _top(h: Dictionary, n: int) -> String:
	var keys: Array = h.keys()
	keys.sort_custom(func(a, b): return int(h[a]) > int(h[b]))
	var out: PackedStringArray = PackedStringArray()
	for k in keys.slice(0, n):
		out.append("%s×%d" % [String(k), int(h[k])])
	return "; ".join(out)

func dump(t: float, west_only: bool = false) -> void:
	print("  ── РАЗБОР ОТРЯДОВ t=%.0f с (на своём берегу или в русле) ──" % t)
	var am: Dictionary = sc.get("_am")
	for sid_v in _h_sids:
		var sid: int = int(sid_v)
		var al: Array = _members(sid)
		if al.is_empty():
			continue
		var c: Vector2 = _centre(al)
		var rx: float = main.river_x(c.y)
		if c.x > rx + _band or (west_only and c.x >= rx - _band):
			continue
		var st: Dictionary = {}
		var fl: Dictionary = {}
		var stn: Dictionary = {}
		var mt_d := 0.0
		var mt_x := 0.0
		var mt_z := 0.0
		var n_mt := 0
		var ri: Dictionary = {}
		var tgt_far := 0
		var tgt_n := 0
		for raw in al:
			var u := raw as Unit
			var k: String = Unit.State.keys()[u.state]
			st[k] = int(st.get(k, 0)) + 1
			stn[u.stance] = int(stn.get(u.stance, 0)) + 1
			var f: String = _flags(u)
			fl[f] = int(fl.get(f, 0)) + 1
			if u.state == Unit.State.MOVING:
				var d := Vector2(u.move_target.x - u.global_position.x, u.move_target.z - u.global_position.z)
				mt_d += d.length()
				mt_x += u.move_target.x
				mt_z += u.move_target.z
				n_mt += 1
				var rk: String = "%d/%d(брод %d)" % [u._route_i, u._route.size(), u._route_ford_i]
				ri[rk] = int(ri.get(rk, 0)) + 1
			var tg = u.attack_target
			if tg != null and is_instance_valid(tg):
				tgt_n += 1
				if u.global_position.distance_to((tg as Node3D).global_position) > u.attack_range + 3.0:
					tgt_far += 1
		var e: Variant = am.get(sid)
		var ams := "нет [A]"
		if e != null:
			var ed: Dictionary = e
			var d0: Vector3 = sc.attack_move_dest(sid)
			var parts: PackedStringArray = PackedStringArray()
			for k2 in ["fighting", "hold", "wait", "clear", "arrived", "assist_p", "leash", "grp"]:
				if ed.has(k2):
					parts.append("%s=%s" % [k2, str(ed[k2])])
			parts.append("foe=%s" % _foe_desc(ed.get("foe"), c))
			for k3 in ["as_fsid", "ap_sid", "csid"]:
				if ed.has(k3) and int(ed[k3]) > 0:
					parts.append("%s:%s" % [k3, _sq_desc(int(ed[k3]), c)])
			var gt: Variant = (sc.get("_grp_threat") as Dictionary).get(int(ed.get("grp", 0)))
			if gt != null:
				parts.append("угроза_группы=%s (%d мс назад)" % [_foe_desc((gt as Dictionary).get("foe"), c),
					Unit.game_ms() - int((gt as Dictionary).get("t", 0))])
			ams = "[A]→(%.0f,%.0f) %s" % [d0.x, d0.z, " ".join(parts)]
		var where: String = "русло" if c.x >= rx - _band else "запад %.0f м до входа" % (rx - _band - c.x)
		print("    отряд %d %s ×%d центр (%.0f, %.0f) %s, стоит %.0f с | %s | стойка %s | %s" % [
			sid, GameManager.squad_type(sid).substr(0, 5), al.size(), c.x, c.y, where,
			float(_stand_sec.get(sid, 0.0)), str(st), str(stn), ams])
		print("        идущих %d: до точки %.1f м, точка (%.0f, %.0f), маршрут %s | с целью %d (дальше оружия+3 м: %d)" % [
			n_mt, mt_d / maxf(n_mt, 1), mt_x / maxf(n_mt, 1), mt_z / maxf(n_mt, 1), _top(ri, 3), tgt_n, tgt_far])
		print("        признаки: %s" % _top(fl, 4))
		# Кто без цели при живом враге отряда: насколько далеко от него стоит
		var fr: Variant = (e as Dictionary).get("foe") if e != null else null
		if fr != null and typeof(fr) == TYPE_OBJECT and is_instance_valid(fr) and fr is Unit:
			var fpz: Vector3 = (fr as Unit).global_position
			var hist: Dictionary = {}
			var onit := 0
			var struck := 0
			for m2 in al:
				var u2: Unit = m2
				var d2: float = Vector2(u2.global_position.x - fpz.x, u2.global_position.z - fpz.z).length()
				if u2.attack_target == fr:
					onit += 1
					if d2 <= u2.reach() + 0.3:
						struck += 1
					continue
				if u2.attack_target != null and is_instance_valid(u2.attack_target):
					continue
				var kk: String = "%s %s" % [Unit.State.keys()[u2.state], "<3" if d2 < 3.0 else ("3-6" if d2 < 6.0 else ("6-10" if d2 < 10.0 else ">10"))]
				hist[kk] = int(hist.get(kk, 0)) + 1
			print("        на враге отряда %d (достают %d); без цели по дальности до него, м: %s" % [onit, struck, _top(hist, 6)])

## Итоговые строки: кто стоял у входа и сводка по t=60/120
func summary(tag: String) -> void:
	var c: Array = counts() if main != null else [0, 0, 0]
	var stood: Array = []
	for sid in _stand_tot:
		if float(_stand_tot[sid]) >= 15.0:
			stood.append("%d:%.0fс" % [int(sid), float(_stand_tot[sid])])
	var ct: Array = _cross_t.values()
	ct.sort()
	var at60 := [0, 0, 0, 0, 0, 0, 0]
	var at120 := at60
	for r in _timeline:
		if int(r[0]) == 60: at60 = r
		if int(r[0]) == 120: at120 = r
	var tot := 0.0
	for sid2 in _stand_tot:
		tot += float(_stand_tot[sid2])
	print("
  стояли у входа ≥ 15 с (всего): %d отрядов — %s; отрядо-секунд стояния %.0f" % [stood.size(), ", ".join(PackedStringArray(stood)), tot])
	print("  ИТОГ ЗАТОРА %s sq=%d: t=60 перешло бойцов %d, отрядов %d, стоит у входа %d | t=120 бойцов %d, отрядов %d, стоит %d | конец: бойцов запад %d / русло %d / перешло %d, отрядов перешло %d (последний на %.0f с), орды %d" % [
		tag, _h_sids.size(), int(at60[3]), int(at60[4]), int(at60[5]), int(at120[3]), int(at120[4]), int(at120[5]),
		int(c[0]), int(c[1]), int(c[2]), _cross_t.size(), float(ct[ct.size() - 1]) if not ct.is_empty() else -1.0,
		_alive(_g_units).size()])
