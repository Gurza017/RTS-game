extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ЯКОРЬ И КРЫЛЬЯ У БРОДА (ТЗ 05.11.2026, п. 7; ручка perf_config.ford_hold)
## ═══════════════════════════════════════════════════════════════════════════
## «Орда не должна идти тупой сплошной толпой. Если брод захвачен, часть войск
## держит позицию и обороняется, а атакует флангами, а не мясом в лоб».
##
## КАК БЫЛО. Волна ford_assault/ford_patrol на развёртывании отдавалась штабу
## (ArmyHQ.plan): при чужих отрядах план — «кулак» (KULAK + PIN) или
## «соразмерный нажим» (PRESS), то есть КАЖДЫЙ отряд волны получал атаку на
## чужой отряд; заслон (HOLD) доставался только тем, кого не позвали (почти
## никому). Атака — command_attack по бойцам: толпа шла кратчайшим путём к
## центру цели, а цель у брода одна — все отряды сходились в узкость брода
## одной кучей («сплошное мясо в лоб»). Пересмотр плана (раз в 4-45 с) обнулял
## hq.issued, и все получали те же приказы заново (волна 19 партии 05.11 — 12
## планов за 4 минуты, каждый — «все в бой»).
##
## КАК СТАЛО. Поверх плана штаба (GoblinAI._hq_replan → reshape):
##   ЯКОРЬ  — FORD_ANCHOR_SHARE отрядов (копейщики первого эшелона первыми)
##            встают на СВОЁМ берегу у выхода брода (FORD_ANCHOR_BANK_M от оси,
##            через FORD_ANCHOR_GAP_M вдоль русла). Отвечает чужому отряду у
##            позиции (FORD_ANCHOR_ENGAGE_R), дальше FORD_ANCHOR_LEASH_M от
##            позиции — назад на позицию; выбор якоря липкий на всю волну.
##   КРЫЛЬЯ — остальные (кроме башен и обхода конницы к лучникам штаба): точка
##            захода сбоку от края чужого фронта (лево/право поровну, сторона
##            липкая), конница — глубже за фронт; дошли (или враг рядом, или
##            срок) — удар по ближнему чужому отряду с фланга.
##   ВРАГА НЕТ — крылья встают за якорем и спят (дальше прежняя логика волны:
##            WAVE_FORD_HOLD_SEC и домой).
## Приказы — через очередь вожака (_order_*), повтор только стоящему без дела
## и не чаще FORD_REISSUE_SEC; отряд в бою приказов не получает (кроме
## поводка якоря). Решения — раз в такт вожака (1 с), по отряду; покадрового
## пути здесь нет.

const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _HQ := preload("res://scripts/ai/ArmyHQ.gd")

const T_ANCHOR := "ford_anchor"
const T_WING := "ford_wing"
const T_REJOIN := "ford_rejoin"

## Брод в стольких м от оси — ещё вода/откос (RIVER_HALF_W + RIVER_BANK + запас)
const RIVER_EDGE_M := 13.0
## Добор цели ударившего крыла — в этом радиусе (как HQ_SCAN_R вожака), м
const SCAN_R := 90.0

## ── СЧЁТЧИКИ (стендам и логу) ──
static var splits: int = 0
static var wing_strikes: int = 0
static var anchor_backs: int = 0
static var anchor_answers: int = 0
static var rejoins: int = 0

static func is_ford_wave(w: Dictionary) -> bool:
	# Своя карта (редактор карт): якорь и крылья считаны по руслу-формуле —
	# там «брод» ведёт обычный штаб волны
	if preload("res://scripts/map/CustomMap.gd").on:
		return false
	var nm: String = String(w["name"])
	return nm == "ford_assault" or nm == "ford_patrol"

## Делить ли волну: ручка, волна брода, отрядов хватает (раз поделили — до конца волны)
static func applies(w: Dictionary, mine: Array) -> bool:
	if not _Opt.ford_hold or not is_ford_wave(w):
		return false
	if w.has("fh"):
		return true
	return mine.size() >= _Spawn.FORD_HOLD_MIN_SQUADS

static func _ford(ai) -> Vector3:
	if ai.main != null and ai.main.has_method("ford_point"):
		var fp: Vector3 = ai.main.call("ford_point")
		if fp.is_finite():
			return fp
	return ai.village

static func _river_x(ai, z: float, fallback: float) -> float:
	if ai.main != null and ai.main.has_method("river_x"):
		return float(ai.main.call("river_x", z))
	return fallback

static func _water(ai, p: Vector3) -> bool:
	return ai.main != null and ai.main.has_method("is_water") and bool(ai.main.call("is_water", p.x, p.z))

static func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

static func _log(ai, w: Dictionary, text: String) -> void:
	if not _Opt.wave_march_log:
		return
	print("[ВОЛНА %d %s] t=%.0f %s" % [int(w["id"]), String(w["name"]), ai.clock, text])

## Точки якоря: свой берег ПО БОКАМ выхода брода (горло брода свободно — по нему
## идут крылья; враг, вышедший из брода, попадает между двумя половинами якоря):
## поочерёдно ±FORD_ANCHOR_MOUTH_M вдоль русла, дальше через FORD_ANCHOR_GAP_M.
## Отряд в якоре один — в горле, чуть глубже
static func _anchor_points(ai, fp: Vector3, s: float, n: int) -> Array:
	var out: Array = []
	for i in range(n):
		var z: float = fp.z
		var back: float = 0.0
		if n == 1:
			back = _Spawn.FORD_ANCHOR_GAP_M * 0.5
		else:
			var zs: float = 1.0 if i % 2 == 0 else -1.0
			z = fp.z + zs * (_Spawn.FORD_ANCHOR_MOUTH_M + float(i / 2) * _Spawn.FORD_ANCHOR_GAP_M)
		var x: float = _river_x(ai, z, fp.x) + s * (_Spawn.FORD_ANCHOR_BANK_M + back)
		out.append(GameManager.land_target(Vector3(x, 0.0, z)))
	return out

## Выбор якоря: копейщики первого эшелона, затем прочие копейщики, затем любая
## пехота/туши; конница и полководец — никогда. Ближние к позиции — первыми
static func _pick_anchors(ai, w: Dictionary, mine: Array, base: Vector3) -> Array:
	var n: int = mine.size()
	var want: int = clampi(int(round(float(n) * _Spawn.FORD_ANCHOR_SHARE)), 1, maxi(n - 1, 1))
	var ech: Dictionary = w.get("ech", {})
	var cand: Array = []
	for e in mine:
		var t: String = String(e["type"])
		if t == "goblin_rider" or t == "pig_boss":
			continue
		var r: int = 0 if t == "goblin_spearman" else 2
		var ev: Variant = ech.get(int(e["sid"]))
		if ev != null and int(ev) != 0:
			r += 1
		cand.append([r, _d2(e["c"] as Vector3, base), int(e["sid"])])
	cand.sort_custom(func(a, b): return int(a[0]) < int(b[0]) or (int(a[0]) == int(b[0]) and float(a[1]) < float(b[1])))
	var out: Array = []
	for c in cand:
		if out.size() >= want:
			break
		out.append(int(c[2]))
	return out

## ═══ ПЕРЕКРОЙКА ПЛАНА ШТАБА ═════════════════════════════════════════════════
## p — ответ ArmyHQ.plan (меняются только p.tasks и p.why); mine — свои записи
## штаба (без полководца и свиты); foes — снимок чужих отрядов
static func reshape(ai, w: Dictionary, p: Dictionary, mine: Array, foes: Array) -> void:
	var fp: Vector3 = _ford(ai)
	var fh: Dictionary = w.get("fh", {})
	if fh.is_empty():
		var sx: float = signf(ai.village.x - fp.x)
		fh = {"s": sx if sx != 0.0 else 1.0, "anchors": {}, "side": {}, "st": {}, "fwd": Vector3.ZERO, "fc": fp}
		w["fh"] = fh
	var s: float = float(fh["s"])
	var anchors: Dictionary = fh["anchors"]
	var alive: Dictionary = {}
	for e in mine:
		alive[int(e["sid"])] = e
	for a in anchors.keys():
		if not alive.has(a):
			anchors.erase(a)
	if anchors.is_empty():
		var base: Vector3 = Vector3(fp.x + s * _Spawn.FORD_ANCHOR_BANK_M, 0.0, fp.z)
		var pick: Array = _pick_anchors(ai, w, mine, base)
		var pts: Array = _anchor_points(ai, fp, s, pick.size())
		for i in range(pick.size()):
			anchors[int(pick[i])] = pts[i]
			(fh["st"] as Dictionary).erase(int(pick[i]))
		if not pick.is_empty():
			splits += 1
	var tasks: Dictionary = p["tasks"]
	var ac := Vector3.ZERO
	for a2 in anchors:
		ac += (anchors[a2] as Vector3)
	ac = ac / float(anchors.size()) if not anchors.is_empty() else Vector3(fp.x + s * _Spawn.FORD_ANCHOR_BANK_M, 0.0, fp.z)
	# Ось фронта: от якоря к чужим; чужих нет — через брод на тот берег
	var fwd := Vector3(-s, 0.0, 0.0)
	var sh: Dictionary = {}
	if not foes.is_empty():
		var fc := Vector3.ZERO
		for f in foes:
			fc += (f["c"] as Vector3)
		fc /= float(foes.size())
		var dv := Vector3(fc.x - ac.x, 0.0, fc.z - ac.z)
		if dv.length() > 1.0:
			fwd = dv.normalized()
		sh = _HQ.front_shape(foes, fwd)
		fh["fc"] = sh["centre"]
	fh["fwd"] = fwd
	var lat := Vector3(-fwd.z, 0.0, fwd.x)
	var sides: Dictionary = fh["side"]
	var n_side := {1: 0, -1: 0}
	for k in sides:
		if alive.has(k) and not anchors.has(k):
			n_side[int(sides[k])] = int(n_side[int(sides[k])]) + 1
	var j_side := {1: 0, -1: 0}
	var n_wing := 0
	var r_i := 0
	for e2 in mine:
		var sid: int = int(e2["sid"])
		if anchors.has(sid):
			tasks[sid] = {"t": T_ANCHOR, "pt": anchors[sid]}
			continue
		var cur: Variant = tasks.get(sid)
		var ct: String = String((cur as Dictionary)["t"]) if cur != null else ""
		if ct == _HQ.T_TOWER or ct == _HQ.T_FLANK:
			continue
		if foes.is_empty():
			var off: float = (float(r_i / 2) + 0.5) * _Spawn.FORD_ANCHOR_GAP_M * (1.0 if r_i % 2 == 0 else -1.0)
			var rp: Vector3 = ac - fwd * _Spawn.FORD_REJOIN_BACK_M + lat * off
			tasks[sid] = {"t": T_REJOIN, "pt": GameManager.land_target(rp)}
			r_i += 1
			continue
		if not sides.has(sid):
			var sd: int = 1 if int(n_side[1]) <= int(n_side[-1]) else -1
			sides[sid] = sd
			n_side[sd] = int(n_side[sd]) + 1
		var side: int = int(sides[sid])
		var cav: bool = String(e2["type"]) == "goblin_rider"
		var wp: Vector3 = _wing_point(ai, fp, sh, fwd, lat, float(side), cav, int(j_side[side]))
		j_side[side] = int(j_side[side]) + 1
		tasks[sid] = {"t": T_WING, "pt": wp, "side": side, "cav": cav}
		n_wing += 1
	p["why"] = String(p.get("why", "")) + ", брод: якорь %d, крыльев %d" % [anchors.size(), n_wing]
	if not bool(fh.get("logged", false)) and not anchors.is_empty():
		fh["logged"] = true
		_log(ai, w, "брод: якорь %s на своём берегу, крыльев %d" % [str(anchors.keys()), n_wing])

## Точка захода крыла: сбоку от края чужого фронта (конница — глубже за фронт);
## легла в воду — вдоль оси фронта на сушу (враг в броде — на свой берег)
static func _wing_point(ai, fp: Vector3, sh: Dictionary, fwd: Vector3, lat: Vector3, side: float,
		cav: bool, j: int) -> Vector3:
	var c: Vector3 = sh["centre"]
	var half: float = float(sh["width"]) * 0.5
	var out: float = half + _Spawn.FORD_WING_OUT_M + float(j) * 14.0
	var depth: float = (float(sh["depth"]) * 0.5 + _Spawn.FORD_WING_REAR_M) if cav else _Spawn.FORD_WING_DEPTH_M
	var p: Vector3 = c + lat * side * out + fwd * depth
	var in_ford: bool = absf(c.x - _river_x(ai, c.z, fp.x)) < RIVER_EDGE_M
	var step: Vector3 = (-fwd if in_ford else fwd) * 4.0
	for _i in range(20):
		if not _water(ai, p):
			break
		p += step
	var lim: Vector2 = GameManager.clamp_to_map(p.x, p.z)
	return GameManager.land_target(Vector3(lim.x, 0.0, lim.y))

## Полоса перехода крыла: выход брода на чужом берегу у края брода со стороны
## точки захода (FORD_WING_LANE_M от середины брода вдоль русла). INF — точка
## захода не за рекой (переход не нужен)
static func _lane_point(ai, fh: Dictionary, pt: Vector3) -> Vector3:
	var fp: Vector3 = _ford(ai)
	var s: float = float(fh["s"])
	var rxp: float = _river_x(ai, pt.z, fp.x)
	if signf(pt.x - rxp) != -s:
		return Vector3.INF
	var zs: float = signf(pt.z - fp.z)
	if zs == 0.0:
		zs = 1.0
	var z: float = fp.z + zs * _Spawn.FORD_WING_LANE_M
	var x: float = _river_x(ai, z, fp.x) - s * (RIVER_EDGE_M + 5.0)
	return GameManager.land_target(Vector3(x, 0.0, z))

## Ближний живой чужой отряд снимка к точке (в радиусе r); {} — нет
static func _nearest_foe(foes: Array, at: Vector3, r: float) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = r
	for f in foes:
		var d: float = _d2(f["c"] as Vector3, at)
		if d < bd and _HQ.alive_of(int(f["sid"])) > 0:
			bd = d
			best = f
	return best

static func _state(fh: Dictionary, sid: int, ph: String, now: float) -> Dictionary:
	var st: Dictionary = fh["st"]
	var v: Variant = st.get(sid)
	if v != null:
		return v
	var s := {"ph": ph, "t": -1.0e9, "t0": now, "back_t": -1.0e9, "foe": 0, "pt": Vector3.INF}
	st[sid] = s
	return s

## Строгое перемирие: чужой отряд в круге базы игрока не цель (Unit.command_attack
## отказал бы всё равно — приказ не тратим)
static func _shielded(f: Dictionary) -> bool:
	return GameManager.has_method("truce_shielded") and bool(GameManager.truce_shielded(f["c"] as Vector3))

## ═══ ИСПОЛНЕНИЕ (из GoblinAI._hq_execute, раз в такт вожака) ═══════════════
static func exec_anchor(ai, w: Dictionary, sid: int, t: Dictionary, foes: Array) -> void:
	var fh: Dictionary = w["fh"]
	var s: Dictionary = _state(fh, sid, "", ai.clock)
	if String(s["ph"]) == "":
		ai._hq_wake(sid)
		s["ph"] = "new"
	var pt: Vector3 = t["pt"]
	var c: Vector3 = ai._centre(sid)
	if c.x == INF:
		return
	var d: float = _d2(c, pt)
	var idle: bool = ai._squad_idle(sid)
	var ph: String = s["ph"]
	var since: float = ai.clock - float(s["t"])
	# ПОВОДОК: дальше позиции — назад, даже из боя (за врагом не бежим)
	if d > _Spawn.FORD_ANCHOR_LEASH_M:
		var walking: bool = ph == "go" or ph == "back"
		if not walking or (idle and since >= _Spawn.FORD_REISSUE_SEC):
			if ph == "fight" or ph == "hold":
				anchor_backs += 1
				s["back_t"] = ai.clock
				s["ph"] = "back"
			elif not walking:
				s["ph"] = "go"
			ai._order_move(sid, pt, false)
			s["t"] = ai.clock
		return
	if not idle:
		return               # дерётся или идёт — приказов нет
	# ОБОРОНА: чужой отряд у позиции — встретить
	var near: Dictionary = _nearest_foe(foes, pt, _Spawn.FORD_ANCHOR_ENGAGE_R)
	if not near.is_empty() and not _shielded(near):
		var close: bool = _d2(near["c"] as Vector3, pt) < _Spawn.FORD_ANCHOR_CONTACT_M
		if close or ai.clock - float(s["back_t"]) >= _Spawn.FORD_ANCHOR_BACK_COOL_SEC:
			if ph != "fight" or int(s["foe"]) != int(near["sid"]) or since >= _Spawn.FORD_REISSUE_SEC:
				ai._order_attack_squad(sid, int(near["sid"]))
				s["ph"] = "fight"
				s["foe"] = int(near["sid"])
				s["t"] = ai.clock
				anchor_answers += 1
			return
	if d > _Spawn.FORD_WING_ARRIVE_M:
		if (ph != "go" and ph != "back") or since >= _Spawn.FORD_REISSUE_SEC:
			ai._order_move(sid, pt, false)
			s["ph"] = "go"
			s["t"] = ai.clock
		return
	s["ph"] = "hold"

static func exec_wing(ai, w: Dictionary, sid: int, t: Dictionary, foes: Array) -> void:
	var fh: Dictionary = w["fh"]
	var s: Dictionary = _state(fh, sid, "go", ai.clock)
	var ph: String = s["ph"]
	if ph != "go" and ph != "hit":
		# Был у якоря (врага не было) — снова в заход
		s["ph"] = "go"
		s["t0"] = ai.clock
		s["t"] = -1.0e9
		ph = "go"
	var c: Vector3 = ai._centre(sid)
	if c.x == INF:
		return
	var idle: bool = ai._squad_idle(sid)
	var since: float = ai.clock - float(s["t"])
	if ph == "go":
		var pt: Vector3 = t["pt"]
		# ПЕРЕХОД: точка захода за рекой — сначала по своей полосе у края брода
		# (не горлом в лоб чужому фронту), потом вдоль чужого фланга
		var lane: bool = false
		if not bool(s.get("crossed", false)):
			var lp: Vector3 = _lane_point(ai, fh, pt)
			var rx: float = _river_x(ai, c.z, float((fh["fc"] as Vector3).x))
			var over: bool = signf(c.x - rx) == -float(fh["s"]) and absf(c.x - rx) > RIVER_EDGE_M
			if lp.x == INF or over or _d2(c, lp) <= _Spawn.FORD_WING_ARRIVE_M:
				s["crossed"] = true
				s["t0"] = ai.clock
				s["t"] = -1.0e9
				since = 1.0e9
			else:
				lane = true
				pt = lp
		var near: Dictionary = _nearest_foe(foes, c, 1.0e9)
		var arrived: bool = not lane and _d2(c, pt) <= _Spawn.FORD_WING_ARRIVE_M
		var close: bool = not lane and not near.is_empty() and _d2(near["c"] as Vector3, c) <= _Spawn.FORD_WING_HIT_M
		# Срок захода — только после перехода: застрявший в броде не бьёт в лоб,
		# а продолжает переход (повтор приказа стоящему ниже)
		var late: bool = not lane and ai.clock - float(s["t0"]) > _Spawn.FORD_WING_GO_MAX_SEC
		var fighting: bool = not idle and GameManager.squad_in_combat(sid)
		if (arrived or close or late or fighting) and not near.is_empty():
			s["why"] = "arrived" if arrived else ("close" if close else ("late" if late else "fight"))
			s["at"] = c
			if fighting:
				# Втянули в бой на заходе — приказ не нужен, удар засчитан
				s["ph"] = "hit"
				s["foe"] = int(near["sid"])
				s["t"] = ai.clock
				_note_strike(fh, s, c)
				return
			if _shielded(near):
				return
			ai._order_attack_squad(sid, int(near["sid"]))
			s["ph"] = "hit"
			s["foe"] = int(near["sid"])
			s["t"] = ai.clock
			_note_strike(fh, s, c)
			return
		var old: Vector3 = s["pt"]
		var moved: bool = old.x == INF or _d2(old, pt) > _Spawn.FORD_WING_REPOINT_M
		if (moved and since >= _Spawn.FORD_REISSUE_SEC) or float(s["t"]) < -1.0e8 \
				or (idle and since >= _Spawn.FORD_REISSUE_SEC):
			ai._order_move(sid, pt, bool(t.get("cav", false)))
			s["pt"] = pt
			s["t"] = ai.clock
		return
	# УДАР НАНЕСЁН: стоящему без дела — ближний чужой, не чаще FORD_REISSUE_SEC
	if not idle or since < _Spawn.FORD_REISSUE_SEC:
		return
	var tgt: Dictionary = _nearest_foe(foes, c, SCAN_R)
	if tgt.is_empty() or _shielded(tgt):
		return
	ai._order_attack_squad(sid, int(tgt["sid"]))
	s["foe"] = int(tgt["sid"])
	s["t"] = ai.clock

## Угол захода (стендам и логу): между «от центра чужого фронта к крылу» и
## «от центра фронта к якорю» (лобовое направление); 0° — в лоб, 90° — фланг
static func _note_strike(fh: Dictionary, s: Dictionary, c: Vector3) -> void:
	wing_strikes += 1
	var fc: Vector3 = fh["fc"]
	var fwd: Vector3 = fh["fwd"]
	var v := Vector2(c.x - fc.x, c.z - fc.z)
	var f := Vector2(-fwd.x, -fwd.z)
	if v.length() < 0.5 or f.length() < 0.5:
		s["ang"] = 0.0
		return
	s["ang"] = rad_to_deg(absf(v.normalized().angle_to(f.normalized())))

static func exec_rejoin(ai, w: Dictionary, sid: int, t: Dictionary) -> void:
	var fh: Dictionary = w["fh"]
	var s: Dictionary = _state(fh, sid, "back", ai.clock)
	var ph: String = s["ph"]
	var pt: Vector3 = t["pt"]
	var c: Vector3 = ai._centre(sid)
	if c.x == INF:
		return
	var idle: bool = ai._squad_idle(sid)
	var since: float = ai.clock - float(s["t"])
	if ph != "back" and ph != "rest":
		s["ph"] = "back"
		ph = "back"
		s["t"] = -1.0e9
		since = 1.0e9
		rejoins += 1
	if ph == "rest":
		return
	if _d2(c, pt) <= _Spawn.FORD_WING_ARRIVE_M:
		if idle:
			ai._sleep_squad(sid)
			s["ph"] = "rest"
		return
	if not idle and float(s["t"]) > -1.0e8:
		return
	if since >= _Spawn.FORD_REISSUE_SEC:
		ai._order_move(sid, pt, false)
		s["t"] = ai.clock
