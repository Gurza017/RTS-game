extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ИНВАРИАНТ «БЕГ НА МЕСТЕ» И «ЗАСТРЯЛ» ДЛЯ СТЕНДОВ (ТЗ 23.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Переиспользуемый измеритель: стенд зовёт track(бойцы), затем sample() раз в
## физкадр (или чаще — лишние вызовы в том же физкадре отбрасываются), в конце
## report()/violations(). Покадровому пути игры не принадлежит.
##
## «Бег на месте»: показана лента шага (Unit.shows_walk — то, что НАРИСОВАНО,
## у копейщика с направленными листами — его поза), а чистое смещение за
## последние WIN_MS меньше NET_M. Нарушение — такое состояние подряд дольше
## BAD_MS (по умолчанию 1.5 с).
## «Застрял»: живой приказ хода (MOVING) и смещение за STUCK_WIN_MS меньше
## STUCK_NET_M дольше STUCK_BAD_MS; либо под ногами непроходимо (лес/скала/
## вода в самой точке — предикат шага, не клетка A*) дольше STUCK_BAD_MS.
##
## Пример:
##   var rip = preload("res://scripts/qa/RunInPlaceCheck.gd").new()
##   rip.track(men)
##   while ...: await get_tree().physics_frame; rip.sample()
##   print(rip.report()); verdict("...", rip.violations() == 0)

var WIN_MS: int = 1000
var NET_M: float = 0.40
var BAD_MS: int = 1500
var STUCK_WIN_MS: int = 3000
var STUCK_NET_M: float = 0.30
var STUCK_BAD_MS: int = 3000
## Высота покачивания шага (bob, ArmyCore.RowBob) за окно, выше которой рисунок «шагает»
var BOB_M: float = 0.03

## id → запись бойца
var _rec: Dictionary = {}
var _last_frame: int = -1
## Нарушения: [вид, id, род, длительность мс, разбор]
var events: Array = []
## Проб всего и проб с показанной лентой шага (контроль, что измеритель зряч)
var samples: int = 0
var walk_samples: int = 0

func reset() -> void:
	_rec.clear()
	events.clear()
	_last_frame = -1
	samples = 0
	walk_samples = 0

func track(units: Array) -> void:
	for u in units:
		if u == null or not is_instance_valid(u):
			continue
		var id: int = (u as Object).get_instance_id()
		if _rec.has(id):
			continue
		_rec[id] = {"u": u, "hist": [], "rip_ms": -1, "rip_max": 0, "rip_told": false, "hop_ms": -1, "hop_max": 0, "hop_told": false,
			"stk_ms": -1, "stk_max": 0, "stk_told": false,
			"bad_ms": -1, "bad_max": 0, "bad_told": false}

## Снять историю (новый шаг стенда): прежние сдвиги не засчитываются новому
## приказу, накопленные нарушения остаются
func rebase() -> void:
	for id in _rec:
		var r: Dictionary = _rec[id]
		(r["hist"] as Array).clear()
		r["rip_ms"] = -1
		r["stk_ms"] = -1
		r["bad_ms"] = -1
		r["hop_ms"] = -1
		r["hop_told"] = false
		r["rip_told"] = false
		r["stk_told"] = false
		r["bad_told"] = false

static func _p(u: Unit) -> Vector3:
	return u.position if u._local_xform else u.global_position

func _net(hist: Array, now: int, win: int, p: Vector3) -> float:
	# Самая старая точка в окне [now - win, now]; окна мало — INF (не судим)
	var old: Variant = null
	for h in hist:
		if int(h[0]) >= now - win:
			old = h
			break
	if old == null or now - int((old as Array)[0]) < win - 120:
		return INF
	return Vector2(p.x - float(old[1]), p.z - float(old[2])).length()

func sample() -> void:
	var f: int = Engine.get_physics_frames()
	if f == _last_frame:
		return
	_last_frame = f
	var now: int = Unit.game_ms()
	var keep_ms: int = maxi(WIN_MS, STUCK_WIN_MS) + 200
	for id in _rec:
		var r: Dictionary = _rec[id]
		var raw = r["u"]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u.is_dead() or u.garrisoned:
			(r["hist"] as Array).clear()
			r["rip_ms"] = -1
			r["stk_ms"] = -1
			r["bad_ms"] = -1
			continue
		var p: Vector3 = _p(u)
		var hist: Array = r["hist"]
		# Высота нарисованного слота над телом — покачивание шага (bob) в буфере
		var ry: float = GameManager.army.row_bob(u._soa) if u._soa >= 0 else NAN
		hist.append([now, p.x, p.z, ry])
		while hist.size() > 2 and int(hist[0][0]) < now - keep_ms:
			hist.pop_front()
		# ── бег на месте ──
		var net1: float = _net(hist, now, WIN_MS, p)
		var sw: bool = u.shows_walk()
		samples += 1
		if sw:
			walk_samples += 1
		var rip: bool = sw and net1 < NET_M
		_streak(r, "rip", rip, now, u, BAD_MS, "бег на месте", net1)
		# ── подпрыгивает на месте: размах высоты рисунка за окно > BOB_M ──
		var hi := 0.0
		for h in hist:
			if int(h[0]) >= now - WIN_MS and not is_nan(float(h[3])):
				hi = maxf(hi, absf(float(h[3])))
		var hop: bool = hi > BOB_M and net1 < NET_M
		_streak(r, "hop", hop, now, u, BAD_MS, "подпрыгивает на месте", net1)
		# ── застрял с живым приказом ──
		var net3: float = _net(hist, now, STUCK_WIN_MS, p)
		var stk: bool = u.state == Unit.State.MOVING and net3 < STUCK_NET_M
		_streak(r, "stk", stk, now, u, STUCK_BAD_MS, "застрял с приказом", net3)
		# ── под ногами непроходимо ──
		# По ПРЕДИКАТУ ШАГА (вода/скала/лес в самой точке), а не по клетке A*:
		# клетка навигации 2 м, задетая руслом, закрыта целиком, а сухая точка
		# берега в ней законна — шаг туда пускает, стоять там можно
		var bad: bool = GameManager.is_water(p.x, p.z) or GameManager.army.is_cliff(p.x, p.z) or GameManager.army.forest_at(p.x, p.z)
		_streak(r, "bad", bad, now, u, STUCK_BAD_MS, "стоит в непроходимом", net3)

func _streak(r: Dictionary, k: String, on: bool, now: int, u: Unit, lim: int, kind: String, net: float) -> void:
	var ks: String = k + "_ms"
	if not on:
		r[ks] = -1
		r[k + "_told"] = false
		return
	if int(r[ks]) < 0:
		r[ks] = now
	var dur: int = now - int(r[ks])
	if dur > int(r[k + "_max"]):
		r[k + "_max"] = dur
	if dur >= lim and not bool(r[k + "_told"]):
		r[k + "_told"] = true
		events.append([kind, u.get_instance_id(), u.stat_id, dur, explain(u, net)])

## Разбор бойца одной строкой: состояние, расстояние до точки, бег, контакт
static func explain(u: Unit, net: float = -1.0) -> String:
	var p: Vector3 = _p(u)
	var g: Vector3 = u.move_target
	var tgt = u.attack_target
	var tgt_s: String = "нет"
	if tgt != null and is_instance_valid(tgt):
		tgt_s = "%.1f м" % Vector2((tgt as Node3D).global_position.x - p.x, (tgt as Node3D).global_position.z - p.z).length()
	return "у (%.1f, %.1f), nav_free %s, скала %s, state %d, до точки %.2f м, до поста %.2f м, смещ %.2f, бег %s, контакт %s, отход %s, цель %s, settled %s, sq_arrived %s, маршрут %d/%d, лес %s, проход %s, скорость-намерение %.2f, факт %.2f, тик %s, сон %s, вода %s, ядро state %d, плуг %s/%s" % [
		p.x, p.z, str(GameManager.army.nav_free(p.x, p.z)), str(GameManager.army.is_cliff(p.x, p.z)), int(u.state), Vector2(g.x - p.x, g.z - p.z).length(),
		Vector2(u.post_pos.x - p.x, u.post_pos.z - p.z).length(), net,
		str(u.sprinting), str(u._enemy_contact), str(u.retreating), tgt_s,
		str(u._settled), str(u._squad_arrived), u._route_i, u._route.size(),
		str(GameManager.army.forest_at(p.x, p.z)), str(GameManager.is_passable(p.x, p.z)),
		Vector2(u.velocity.x, u.velocity.z).length(), u._mv_speed, str(u.tick_on), str(u._proc_sleeping),
		str(GameManager.is_water(p.x, p.z)), GameManager.army.state_of(u._soa) if u._soa >= 0 else -1,
		str(u.plow_order), str(u._plowing)] + _explain_more(u, p)

## Дополнение к разбору: застревание, вызволения, точки маршрута, курс к цели
static func _explain_more(u: Unit, p: Vector3) -> String:
	var g: Vector3 = u.move_target
	var to := Vector2(g.x - p.x, g.z - p.z)
	var v := Vector2(u.velocity.x, u.velocity.z)
	var cosv: float = to.normalized().dot(v.normalized()) if to.length() > 0.01 and v.length() > 0.01 else 0.0
	var rs: String = ""
	for i in range(u._route.size()):
		var q: Vector3 = u._route[i]
		rs += "(%.1f,%.1f%s)" % [q.x, q.z, "" if GameManager.army.nav_free(q.x, q.z) and GameManager.is_passable(q.x, q.z) else "!"]
	var lt: Vector3 = GameManager.land_target(g)
	var wt: String = " вода(Main) %s, суша-приказа (%.1f, %.1f) %s, пост (%.1f, %.1f)%s, поста ход %s" % [str(GameManager.main.is_water(g.x, g.z)), lt.x, lt.z,
		"проходима" if GameManager.is_passable(lt.x, lt.z) else "НЕПРОХОДИМА", u.post_pos.x, u.post_pos.z,
		"" if GameManager.is_passable(u.post_pos.x, u.post_pos.z) else "!", str(u._route_ford_i)]
	return wt + ", цель-точка (%.1f, %.1f)%s, cos(скор,к точке) %.2f, застой %d, вызволений %d (%s), тупик %s, маршрут %s" % [
		g.x, g.z, "" if GameManager.is_passable(g.x, g.z) else "!НЕПРОХОДИМА", cosv,
		u._stuck_streak, u.unstuck_count, u._unstick_why, str(u._nav_dead_end), rs]

## Сколько нарушений вида kind ("" — всех)
func violations(kind: String = "") -> int:
	var n := 0
	for e in events:
		if kind == "" or String(e[0]) == kind:
			n += 1
	return n

## Худшая непрерывная длительность по виду ("rip" / "stk" / "bad"), мс
func worst_ms(k: String = "rip") -> int:
	var w := 0
	for id in _rec:
		w = maxi(w, int((_rec[id] as Dictionary)[k + "_max"]))
	return w

func report(max_lines: int = 12) -> String:
	var s: String = "  RunInPlaceCheck: бойцов %d, бег на месте %d (худший %.1f с), подпрыгивает на месте %d (худший %.1f с), застрял с приказом %d (худший %.1f с), в непроходимом %d; проб %d, с лентой шага %d" % [
		_rec.size(), violations("бег на месте"), float(worst_ms("rip")) * 0.001,
		violations("подпрыгивает на месте"), float(worst_ms("hop")) * 0.001,
		violations("застрял с приказом"), float(worst_ms("stk")) * 0.001, violations("стоит в непроходимом"), samples, walk_samples]
	var k := 0
	for e in events:
		if k >= max_lines:
			s += "\n    … ещё %d" % (events.size() - k)
			break
		s += "\n    [%s] %s #%d %.1f с: %s" % [String(e[0]), String(e[2]), int(e[1]) % 100000, float(e[3]) * 0.001, String(e[4])]
		k += 1
	return s
