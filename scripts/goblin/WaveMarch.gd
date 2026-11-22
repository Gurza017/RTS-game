extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## МАРШ ВОЛНЫ ЭТАПАМИ (ТЗ 31.10.2026, «главная мысль» владельца)
## ═══════════════════════════════════════════════════════════════════════════
## Прежде волна шла от площадки сбора одним приказом прямо к точке
## развёртывания: отряды растягивались по скорости родов, у брода сбивались в
## ком, к врагу приходили кучей по одному (скриншот 30.10, 1:29:39).
## Теперь путь разбит на ПРИВАЛЫ:
##   1. выход с базы       — HALT_EXIT_DIST от центра волны к цели;
##   2. подступ к броду    — HALT_FORD_APPROACH до входа в брод (свой берег);
##   3. за бродом          — HALT_FORD_EXIT за выходом (пятак чужого берега);
##   затем — прежняя точка развёртывания (GoblinAI._assign_points).
## На привале каждый отряд получает своё место в БЛОКЕ волны (ряды поперёк
## курса: туши в центре первого ряда, пехота по краям, конница сзади) — тем же
## отрядным приказом, что и марш: «отряд сам себе кликает под нос», без
## поводков и стягиваний. Дошедший и вставший отряд СПИТ (тик погашен, удар
## будит весь отряд — Unit.take_damage → wake_dormant_squad): накопленная
## волна FPS не ест. Дальше волна идёт, когда собрались все или вышел срок;
## опоздавшие и порвавшиеся — в лог («[ВОЛНА …]») с причиной.
## Скан — передовые отряды (центр и углы первого ряда, 1-5), раз в
## SCAN_SEC; увидели врага — чаще (SCAN_HOT_SEC); враг ближе CONTACT_R —
## развёртывание здесь же. Фазы сканов волн разведены по номеру волны.
## Ручка perf_config.wave_stages.

const _Spawn := preload("res://scripts/spawn_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _OptWM := preload("res://scripts/perf_config.gd")

## Точки привалов волны: w["legs"] — Array[Vector3]; пусто — привалов нет
static func build_legs(gai, w: Dictionary) -> void:
	var t: Vector3 = w["pos"]
	var c: Vector3 = gai._wave_centre(w)
	var legs: Array = []
	var dir0: Vector3 = t - c
	dir0.y = 0.0
	if dir0.length() < 1.0:
		w["legs"] = legs
		return
	dir0 = dir0.normalized()
	var raw: Array = [c + dir0 * _Spawn.HALT_EXIT_DIST]
	var main = gai.main
	if main != null and main.has_method("ford_route"):
		var fr: Array = main.call("ford_route", c, t, 0.0)
		if fr.size() == 2:
			var a: Vector3 = fr[0]
			var b: Vector3 = fr[1]
			var across: Vector3 = b - a
			across.y = 0.0
			across = across.normalized() if across.length() > 0.1 else dir0
			raw.append(a - across * _Spawn.HALT_FORD_APPROACH)
			raw.append(b + across * _Spawn.HALT_FORD_EXIT)
			w["ford_ab"] = [a, b]
	# Привал ближе HALT_MIN_GAP к прошлому, не ближе к цели, чем прошлый, или
	# в зоне развёртывания — снимается (короткий поход идёт без лишних стоянок)
	var prev: Vector3 = c
	var stage_r: float = _Spawn.WAVE_STAGE_DIST + _Spawn.HALT_MIN_GAP * 0.5
	var ford_leg: int = -1
	var kinds: Array = []
	for ri in range(raw.size()):
		var q: Vector3 = raw[ri]
		var dq: float = _flat(q - t)
		if _flat(q - prev) < _Spawn.HALT_MIN_GAP or dq >= _flat(prev - t) or dq < stage_r:
			continue
		legs.append(GameManager.land_target(q))
		kinds.append(ri)          # 0 выход с базы, 1 подступ к броду, 2 за бродом
		prev = q
		if ri >= 1:
			ford_leg = legs.size() - 1     # последний привал у брода (за бродом, если он есть)
	w["legs"] = legs
	w["leg_kind"] = kinds
	w["ford_leg"] = ford_leg
	w["leg"] = -1
	w["pend"] = []
	_split_echelons(gai, w)
	w["scan_ph"] = float(int(w["id"]) % 4) * 1.7     # фаза скана — шахматкой по волнам
	w["scan_t"] = -1.0e9
	w["scan_hot"] = false
	w["halt_log"] = {}

static func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

## Следующий привал: места блока и приказ каждому отряду (спящих будит _issue)
static func next_leg(gai, w: Dictionary) -> void:
	w["leg"] = int(w["leg"]) + 1
	w["leg_t"] = gai.clock
	w["gather_t"] = -1.0
	w["halt_log"] = {}
	var legs: Array = w["legs"]
	var li: int = int(w["leg"])
	if li >= legs.size():
		return
	var p: Vector3 = legs[li]
	# Длина этапа — от центра волны в момент приказа (срок этапа от неё)
	w["leg_len"] = _flat(p - (gai._wave_centre(w) as Vector3))
	w["settled"] = {}
	var nxt: Vector3 = legs[li + 1] if li + 1 < legs.size() else (w["pos"] as Vector3)
	var dir: Vector3 = nxt - p
	dir.y = 0.0
	if dir.length() < 1.0:
		dir = w.get("dir", Vector3.FORWARD)
	dir = dir.normalized()
	w["leg_dir"] = dir
	var hp: Dictionary
	var due: Dictionary = {}
	if _echeloned(w):
		hp = _echelon_points(gai, w, li, p, dir, due)
	else:
		hp = block_points(gai, w["sids"], p, dir)
	w["hpts"] = hp
	# ── БРОД ГРУППАМИ (ТЗ 10.11.2026, ручка ford_file) ──────────────────────
	# Этап «за бродом» — через горло. Все отряды разом (три эшелона с разбегом
	# 6 с) сбивались в горле и на углах брода в одну массу (скриншоты 1:32).
	# Теперь отряды идут группами по FORD_FILE_GROUP: группа g выходит не
	# раньше g × GAP и только когда прошлая прошла брод (см. _drain_pend)
	var kinds2: Array = w.get("leg_kind", [])
	var ford_leg: bool = _OptWM.ford_file and li < kinds2.size() and int(kinds2[li]) == 2 \
		and w.has("ford_ab") and hp.size() >= _Spawn.FORD_FILE_MIN_SQUADS
	var grp_of: Dictionary = {}
	w["leg_extra"] = 0.0
	if ford_leg:
		var a0: Vector3 = (w["ford_ab"] as Array)[0]
		var order: Array = hp.keys()
		order.sort_custom(func(x, y):
			var ex: int = _ech_of(w, int(x))
			var ey: int = _ech_of(w, int(y))
			if ex != ey:
				return ex < ey
			return _flat(gai._centre(int(x)) - a0) < _flat(gai._centre(int(y)) - a0))
		var groups: Dictionary = {}
		for gi in range(order.size()):
			var g: int = gi / _Spawn.FORD_FILE_GROUP
			grp_of[int(order[gi])] = g
			if not groups.has(g):
				groups[g] = []
			(groups[g] as Array).append(int(order[gi]))
		w["ford_groups"] = groups
		w["leg_extra"] = float(groups.size() - 1) * _Spawn.FORD_FILE_MAX_WAIT_SEC
		ford_files += 1
		_log(gai, w, "брод группами: %d групп по %d" % [groups.size(), _Spawn.FORD_FILE_GROUP])
	var track: Dictionary = {}
	var pend: Array = []
	for sid in hp:
		var t_due: float = gai.clock + float(due.get(sid, 0.0))
		var g2: int = int(grp_of.get(int(sid), 0))
		if ford_leg and g2 > 0:
			# Группа g: не раньше g × GAP, выход — по проходу прошлой группы
			t_due = maxf(t_due, gai.clock + float(g2) * _Spawn.ford_file_gap())
			pend.append([int(sid), hp[sid], t_due, g2])
			# Срок застревания — от самого позднего выхода: переприказ по
			# «стоит без хода» обошёл бы ворота группы
			t_due += _Spawn.FORD_FILE_MAX_WAIT_SEC
		elif t_due <= gai.clock:
			gai._order_move(int(sid), hp[sid], false)
		else:
			pend.append([int(sid), hp[sid], t_due])
		# Отложенный эшелон «в пути» с минуты своего выхода: срок застревания
		# от неё (t в будущем), иначе он числился бы стоящим без хода
		track[sid] = {"c": gai._centre(int(sid)), "t": t_due, "told": false}
	# Срок этапа растёт на самый поздний выход эшелона (ручка horde_pacing:
	# разбег 16 с × 2 иначе съедал бы срок короткого этапа)
	if _OptWM.horde_pacing:
		var d_max: float = 0.0
		for sd in due:
			d_max = maxf(d_max, float(due[sd]))
		w["leg_extra"] = float(w["leg_extra"]) + d_max
	w["pend"] = pend
	w["htrack"] = track
	gai.halts_ordered += 1

## Группа прошла брод: центры всех её живых отрядов в FORD_FILE_CLEAR_M от
## выхода брода или дальше по ходу
static func _group_crossed(gai, w: Dictionary, g: int) -> bool:
	var groups: Dictionary = w.get("ford_groups", {})
	var grp: Variant = groups.get(g)
	if grp == null:
		return true
	var ab: Array = w["ford_ab"]
	var a: Vector3 = ab[0]
	var b: Vector3 = ab[1]
	var across: Vector3 = b - a
	across.y = 0.0
	var len_ab: float = across.length()
	if len_ab < 0.1:
		return true
	across /= len_ab
	for s in (grp as Array):
		var sid: int = int(s)
		if gai._alive_n(sid) == 0:
			continue
		var c: Vector3 = gai._centre(sid)
		if c.x == INF:
			continue
		var along: float = (c - a).dot(across)
		if along < len_ab - _Spawn.FORD_FILE_CLEAR_M:
			return false
	return true
static var ford_files: int = 0          # стендам: сколько раз брод шли группами
static var ford_group_waits: int = 0    # группы, ждавшие прохода прошлой

## ── ЭШЕЛОНЫ (ТЗ 03.11.2026, шестое письмо) ────────────────────────────────
## Жалоба по скриншотам: «огромная масса сбивается в единое стадо, застревает
## у леса и на броду, FPS проседает». Волна на каждом привале вставала ОДНИМ
## блоком в одной точке, и все приказы уходили в один такт. Теперь волна —
## ECHELON_N эшелонов, роды разложены по ним поровну (туши, пехота, конница —
## каждый эшелон самостоятелен). Выход с базы и пятак за бродом — полосы
## поперёк курса (лево/центр/право, ECHELON_LANE_GAP: волна занимает
## пространство, а не тайл); подступ к броду — колонна (передний эшелон
## ближе к броду, следующие за ним через ECHELON_DEPTH) — брод проходят по
## очереди. Каждый следующий эшелон получает приказ на ECHELON_DELAY_SEC
## позже: раздача приказов и подход к узкости разнесены по времени
static var echelon_splits: int = 0      # стендам и логу
static var echelon_orders_delayed: int = 0

static func _echeloned(w: Dictionary) -> bool:
	return _OptWM.wave_echelons and w.has("ech") \
		and (w["sids"] as Array).size() >= _Spawn.ECHELON_MIN_SQUADS

static func _split_echelons(gai, w: Dictionary) -> void:
	var sids: Array = w["sids"]
	if not _OptWM.wave_echelons or sids.size() < _Spawn.ECHELON_MIN_SQUADS:
		return
	var big: Array = []
	var inf: Array = []
	var cav: Array = []
	for s in sids:
		var ty: String = gai._type(int(s))
		if ty == "goblin_rider" or ty == "pig_boss":
			cav.append(int(s))
		elif ty == "big_goblin" or ty == "troll":
			big.append(int(s))
		else:
			inf.append(int(s))
	var ech: Dictionary = {}
	var k := 0
	for grp in [big, inf, cav]:
		for sid in grp:
			ech[sid] = k % _Spawn.ECHELON_N
			k += 1
	w["ech"] = ech
	echelon_splits += 1
	_log(gai, w, "волна делится на %d эшелона: отрядов %d" % [_Spawn.ECHELON_N, sids.size()])

## Номер эшелона отряда; подкрепление (WaveFeed) — по номеру отряда
static func _ech_of(w: Dictionary, sid: int) -> int:
	# Волна без деления на эшелоны (мало отрядов/ручка выкл.) ключа "ech" не
	# имеет, а брод группами сортирует по эшелону всегда (SCRIPT ERROR 14.11)
	var ech: Variant = w.get("ech")
	var e: Variant = (ech as Dictionary).get(sid) if ech is Dictionary else null
	return int(e) if e != null else sid % _Spawn.ECHELON_N

static func _echelon_points(gai, w: Dictionary, li: int, p: Vector3, dir: Vector3, due: Dictionary) -> Dictionary:
	var kinds: Array = w.get("leg_kind", [])
	var kind: int = int(kinds[li]) if li < kinds.size() else 0
	var side := Vector3(-dir.z, 0.0, dir.x)
	var groups: Array = []
	for _g in range(_Spawn.ECHELON_N):
		groups.append([])
	for s in (w["sids"] as Array):
		(groups[_ech_of(w, int(s))] as Array).append(int(s))
	var out: Dictionary = {}
	var mid: float = float(_Spawn.ECHELON_N - 1) * 0.5
	for g in range(_Spawn.ECHELON_N):
		var grp: Array = groups[g]
		if grp.is_empty():
			continue
		var c: Vector3
		var order_g: int = g
		if kind == 1:
			# Подступ к броду — колонна: эшелон 0 у самого подступа
			c = p - dir * float(g) * _Spawn.ECHELON_DEPTH
		else:
			# Выход с базы, пятак за бродом — полосы: центр, лево, право
			# (центральный эшелон — первым: он ближе к прямой)
			var lane: int = [1, 0, 2][g] if _Spawn.ECHELON_N == 3 else g
			c = p + side * (float(lane) - mid) * _Spawn.ECHELON_LANE_GAP
		var rmax: float = 0.0
		for sid in grp:
			rmax = maxf(rmax, _GobCfg.horde_radius(gai._alive_n(sid)))
		var gap: float = maxf(2.0 * rmax + _Spawn.HALT_SQUAD_PAD, _Spawn.HALT_GAP_MIN)
		var cols: int = mini(_Spawn.ECHELON_COLS, grp.size())
		var rows: int = int(ceil(float(grp.size()) / float(maxi(cols, 1))))
		c = GameManager.squad_fit_open(GameManager.land_target(c), dir,
			float(cols) * gap * 0.5, float(rows) * gap)
		var pts: Dictionary = _block(gai, grp, c, dir, cols, gap)
		for sid2 in pts:
			out[sid2] = _apart(pts[sid2], out, dir, gap)
			var d: float = float(order_g) * _Spawn.echelon_delay()
			# Туши — без задержки (ручка horde_pacing): самые медленные выходят
			# первыми, и привал не ждёт их весь срок этапа («big_goblin не
			# собрался за 85 с» — в партии 19.11 на каждой третьей волне)
			if _OptWM.horde_pacing:
				var ty_d: String = gai._type(int(sid2))
				if ty_d == "big_goblin" or ty_d == "troll":
					d = 0.0
			if d > 0.0:
				due[sid2] = d
				echelon_orders_delayed += 1
	return out

## Место, легшее ближе HALT_GAP_MIN к уже розданному (сдвиг с леса и
## проекция на проходимое сводят точки соседних эшелонов), отходит назад по
## курсу шагом в полшага блока, не больше шести раз
static func _apart(q: Vector3, taken: Dictionary, dir: Vector3, gap: float) -> Vector3:
	var lim: float = _Spawn.HALT_GAP_MIN
	for _t in range(6):
		var clash := false
		for k in taken:
			var o: Vector3 = taken[k]
			if Vector2(o.x - q.x, o.z - q.z).length() < lim:
				clash = true
				break
		if not clash:
			return q
		q = GameManager.slot_open(GameManager.land_target(q - dir * gap * 0.5))
	return q

## Блок одного эшелона: как block_points, но cols и шаг заданы
static func _block(gai, sids: Array, p: Vector3, dir: Vector3, cols: int, gap: float) -> Dictionary:
	var big: Array = []
	var inf: Array = []
	var cav: Array = []
	for s in sids:
		var ty: String = gai._type(int(s))
		if ty == "goblin_rider" or ty == "pig_boss":
			cav.append(int(s))
		elif ty == "big_goblin" or ty == "troll":
			big.append(int(s))
		else:
			inf.append(int(s))
	var front: Array = []
	front.append_array(big)
	front.append_array(inf)
	var side := Vector3(-dir.z, 0.0, dir.x)
	var out: Dictionary = {}
	var row := 0
	# Конница — ОТДЕЛЬНЫМИ задними рядами эшелона, не в ряд с пехотой
	for order in [front, cav]:
		var i := 0
		while i < (order as Array).size():
			var n: int = mini(cols, (order as Array).size() - i)
			var lat: Array = _centre_out(n)
			for k in range(n):
				var q: Vector3 = p + side * float(lat[k]) * gap - dir * float(row) * gap
				out[order[i + k]] = GameManager.slot_open(GameManager.land_target(q))
			i += n
			row += 1
	return out

## Отложенные приказы эшелонов: выдать те, чей срок вышел
static func _drain_pend(gai, w: Dictionary) -> void:
	var pend: Array = w.get("pend", [])
	if pend.is_empty():
		return
	var keep: Array = []
	for e in pend:
		if float(e[2]) <= gai.clock:
			# Группа брода (4-й элемент): ждёт прохода прошлой группы, но не
			# дольше FORD_FILE_MAX_WAIT_SEC от своего срока
			if (e as Array).size() >= 4 and gai.clock - float(e[2]) < _Spawn.FORD_FILE_MAX_WAIT_SEC \
					and not _group_crossed(gai, w, int(e[3]) - 1):
				ford_group_waits += 1
				keep.append(e)
				continue
			if gai._alive_n(int(e[0])) > 0:
				gai._order_move(int(e[0]), e[1], false)
		else:
			keep.append(e)
	w["pend"] = keep

## БЛОК ВОЛНЫ НА ПРИВАЛЕ: ряды по HALT_COLS отрядов поперёк курса, шаг по
## диаметру самой крупной толпы. Первый ряд — туши в центре, пехота к
## краям; конница и полководец — в задних рядах
static func block_points(gai, sids: Array, p: Vector3, dir: Vector3) -> Dictionary:
	var big: Array = []
	var inf: Array = []
	var cav: Array = []
	var rmax: float = 0.0
	for s in sids:
		var sid: int = int(s)
		var ty: String = gai._type(sid)
		if ty == "goblin_rider" or ty == "pig_boss":
			cav.append(sid)
		elif ty == "big_goblin" or ty == "troll":
			big.append(sid)
		else:
			inf.append(sid)
		rmax = maxf(rmax, _GobCfg.horde_radius(gai._alive_n(sid)))
	# Первый ряд: центр — туши, края — пехота (порядок «из центра наружу»)
	var order: Array = []
	order.append_array(big)
	order.append_array(inf)
	order.append_array(cav)
	var gap: float = maxf(2.0 * rmax + _Spawn.HALT_SQUAD_PAD, _Spawn.HALT_GAP_MIN)
	var side := Vector3(-dir.z, 0.0, dir.x)
	var cols: int = mini(_Spawn.HALT_COLS, maxi(order.size(), 1))
	var out: Dictionary = {}
	var i := 0
	var row := 0
	while i < order.size():
		var n: int = mini(cols, order.size() - i)
		var lat: Array = _centre_out(n)
		for k in range(n):
			var off: float = float(lat[k]) * gap
			var q: Vector3 = p + side * off - dir * float(row) * gap
			out[order[i + k]] = GameManager.land_target(q)
		i += n
		row += 1
	return out

## Места ряда из n по порядку «из центра наружу», в шагах: нечётный ряд —
## 0, -1, +1, -2, +2 …; чётный — -0.5, +0.5, -1.5, +1.5 …
static func _centre_out(n: int) -> Array:
	var out: Array = []
	var base: float = 0.0 if n % 2 == 1 else 0.5
	if n % 2 == 1:
		out.append(0.0)
	var k := 0 if n % 2 == 0 else 1
	while out.size() < n:
		out.append(-(base + float(k)))
		if out.size() < n:
			out.append(base + float(k))
		k += 1
	return out

## Такт марша. Возвращает:
##   "march"   — идём/стоим на привале;
##   "done"    — привалы пройдены, дальше прежний марш к развёртыванию;
##   "contact" — скан нашёл врага ближе CONTACT_R: развёртываться здесь
static func tick(gai, w: Dictionary) -> String:
	var legs: Array = w["legs"]
	if int(w["leg"]) < 0:
		next_leg(gai, w)
	var li: int = int(w["leg"])
	if li >= legs.size():
		return "done"
	_drain_pend(gai, w)
	if _scan(gai, w):
		_wake_all(gai, w)
		_log(gai, w, "скан: враг в %.0f м у головы — развёртывание на привале %d" % [float(w.get("scan_d", 0.0)), li + 1])
		return "contact"
	var hp: Dictionary = w["hpts"]
	var track: Dictionary = w["htrack"]
	var settled := 0
	var live: Array = w["sids"]
	for s in live:
		var sid: int = int(s)
		if not hp.has(sid):
			continue
		var goal: Vector3 = hp[sid]
		var c: Vector3 = gai._centre(sid)
		if c.x == INF:
			continue
		var d: float = _flat(c - goal)
		var men: Array = gai._alive(sid)
		var still := 0
		var asleep := 0
		for m in men:
			var u := m as Unit
			if u.dormant:
				asleep += 1
			if u.state != Unit.State.MOVING:
				still += 1
		var near: bool = d < _Spawn.HALT_ARRIVE_R
		var tr: Dictionary = track.get(sid, {"c": c, "t": gai.clock, "told": false})
		# У точки дольше HALT_SETTLE_GRACE_SEC — собран, даже если толпа ещё
		# доталкивается до мест: сон ставит идущих на месте (Unit.set_dormant)
		if near and not tr.has("near_t"):
			tr["near_t"] = gai.clock
		elif not near:
			tr.erase("near_t")
		var grace: bool = near and gai.clock - float(tr.get("near_t", gai.clock)) > _Spawn.HALT_SETTLE_GRACE_SEC
		track[sid] = tr
		if near and (grace or float(still) >= float(men.size()) * _Spawn.HALT_SETTLE_SHARE):
			settled += 1
			(w["settled"] as Dictionary)[sid] = true
			if asleep < men.size() and _sleeps(gai, sid):
				gai._sleep_squad(sid)
			continue
		# Прогресс: не сдвинулся на STUCK_M за HALT_STUCK_SEC — в лог и переприказ
		var pc: Vector3 = tr["c"]
		if pc.x == INF or _flat(c - pc) > _Spawn.HALT_STUCK_M:
			tr["c"] = c
			tr["t"] = gai.clock
		elif gai.clock - float(tr["t"]) > _Spawn.HALT_STUCK_SEC:
			tr["t"] = gai.clock
			gai.halt_stuck += 1
			if not bool(tr["told"]):
				tr["told"] = true
				_log(gai, w, "отряд %d (%s) стоит %.0f с в %.0f м от привала %d: %s" % [
					sid, gai._type(sid), _Spawn.HALT_STUCK_SEC, d, li + 1, _why(gai, sid, men, goal)])
			gai._order_move(sid, goal, false)
		track[sid] = tr
	var n_live: int = 0
	for s2 in live:
		if hp.has(int(s2)):
			n_live += 1
	if settled > 0 and float(w["gather_t"]) < 0.0:
		w["gather_t"] = gai.clock
	var all_in: bool = settled >= n_live
	var leg_len: float = float(w.get("leg_len", 0.0))
	# Отставших ждём, пока они ИДУТ (медленные туши — хвост, его подтягивают);
	# стоящий без хода HALT_STUCK_SEC отставший срок ожидания не продлевает
	var progressing := false
	for s4 in live:
		var tr4: Variant = track.get(int(s4))
		if tr4 != null and not (w["settled"] as Dictionary).has(int(s4)) and ((tr4 as Dictionary).has("near_t") \
				or gai.clock - float((tr4 as Dictionary)["t"]) < _Spawn.HALT_STUCK_SEC):
			progressing = true
	var waited: bool = float(w["gather_t"]) >= 0.0 and gai.clock - float(w["gather_t"]) > _Spawn.HALT_WAIT_MAX_SEC \
		and not progressing
	var leg_over: bool = gai.clock - float(w["leg_t"]) > _Spawn.HALT_LEG_BASE_SEC + leg_len / _Spawn.HALT_LEG_SPEED \
		+ float(w.get("leg_extra", 0.0))
	# Привал держится не меньше HALT_MIN_SEC от сбора последнего — «встали,
	# подтянули хвосты, построились, обнюхались»
	if all_in and gai.clock - float(w["gather_t"]) < _Spawn.HALT_MIN_SEC:
		return "march"
	if all_in or waited or leg_over:
		if not all_in:
			for s3 in live:
				var sid3: int = int(s3)
				if not hp.has(sid3):
					continue
				var c3: Vector3 = gai._centre(sid3)
				if c3.x == INF:
					continue
				var men3: Array = gai._alive(sid3)
				var d3: float = _flat(c3 - (hp[sid3] as Vector3))
				if not (w["settled"] as Dictionary).has(sid3):
					gai.halt_late += 1
					_log(gai, w, "привал %d: отряд %d (%s) не собрался за %.0f с — %.0f м, %s" % [
						li + 1, sid3, gai._type(sid3), gai.clock - float(w["leg_t"]), d3, _why(gai, sid3, men3, hp[sid3])])
		gai.halts_done += 1
		_log(gai, w, "привал %d пройден за %.0f с (этап %.0f м): %s" % [li + 1, gai.clock - float(w["leg_t"]), leg_len,
			"все собрались" if all_in else ("ждать некого" if waited else "вышел срок")])
		next_leg(gai, w)
		if int(w["leg"]) >= legs.size():
			_wake_all(gai, w)
			return "done"
	return "march"

static func _settled_men(men: Array) -> bool:
	var still := 0
	for m in men:
		if (m as Unit).state != Unit.State.MOVING:
			still += 1
	return float(still) >= float(men.size()) * _Spawn.HALT_SETTLE_SHARE

## Спит ли отряд на привале: полководец — никогда (его ведёт свой мозг)
static func _sleeps(gai, sid: int) -> bool:
	return preload("res://scripts/perf_config.gd").wave_halt_sleep and not gai._is_boss_sid(sid)

static func _wake_all(gai, w: Dictionary) -> void:
	for s in (w["sids"] as Array):
		gai._wake_squad(int(s))

## Почему отряд не дошёл: разброс (порвался), доля в MOVING, ближайший к
## месту и дальний боец
static func _why(_gai, _sid: int, men: Array, goal: Vector3) -> String:
	if men.is_empty():
		return "пуст"
	var moving := 0
	var dmin := INF
	var dmax := 0.0
	for m in men:
		var u := m as Unit
		if u.state == Unit.State.MOVING:
			moving += 1
		var d: float = Vector2(u.position.x - goal.x, u.position.z - goal.z).length()
		dmin = minf(dmin, d)
		dmax = maxf(dmax, d)
	var tags: Array = []
	if dmax - dmin > _Spawn.HALT_TORN_M:
		tags.append("порвался (разброс %.0f м)" % (dmax - dmin))
	if moving * 2 > men.size():
		tags.append("идут %d/%d" % [moving, men.size()])
	else:
		tags.append("стоят %d/%d" % [men.size() - moving, men.size()])
	var u0 := men[0] as Unit
	if not GameManager.is_passable(u0.position.x, u0.position.z):
		tags.append("в непроходимом")
	return ", ".join(tags)

## Скан передовых: центр и углы первого ряда блока (до SCAN_HEADS отрядов);
## раз в SCAN_SEC, после находки — раз в SCAN_HOT_SEC. true — враг у головы
## ближе CONTACT_R
static func _scan(gai, w: Dictionary) -> bool:
	var every: float = _Spawn.SCAN_HOT_SEC if bool(w["scan_hot"]) else _Spawn.SCAN_SEC
	if gai.clock + float(w["scan_ph"]) - float(w["scan_t"]) < every:
		return false
	w["scan_t"] = gai.clock + float(w["scan_ph"])
	gai.scans_done += 1
	var dir: Vector3 = w.get("leg_dir", w.get("dir", Vector3.FORWARD))
	var heads: Array = _heads(gai, w, dir)
	var hot := false
	var best := INF
	for h in heads:
		var c: Vector3 = gai._centre(int(h))
		if c.x == INF:
			continue
		var probe: Vector3 = c + dir * _Spawn.SCAN_AHEAD
		var foe: Node3D = gai._nearest_foe(probe, _Spawn.SCAN_R)
		if foe == null:
			continue
		hot = true
		# ── ВРАГ ЗА РЕКОЙ — НЕ ПОВОД РАЗВОРАЧИВАТЬСЯ (ТЗ 03.11.2026, п. 4) ──
		# Пока волна не прошла привал у брода, враг на том берегу виден, но
		# развёртывание на своём берегу вело к лавине через брод: отряды по
		# одному лезли в воду под удар. Теперь волна идёт привалами дальше —
		# переходит брод, собирается на пятаке чужого берега и уже оттуда
		# сканирует и разворачивается
		if _foe_across(gai, w, c, foe.global_position):
			continue
		best = minf(best, _flat(foe.global_position - c))
	w["scan_hot"] = hot
	w["scan_d"] = best
	return best < _Spawn.CONTACT_R

## Враг на другом берегу, а привал за бродом ещё впереди (ручка wave_ford_cross)
static func _foe_across(gai, w: Dictionary, c: Vector3, foe_p: Vector3) -> bool:
	if not preload("res://scripts/perf_config.gd").wave_ford_cross:
		return false
	if int(w.get("leg", -1)) > int(w.get("ford_leg", -1)):
		return false
	var main = gai.main
	if main == null or not main.has_method("ford_route"):
		return false
	return (main.call("ford_route", c, foe_p, 0.0) as Array).size() == 2

## Передовые: отряды, ближайшие к следующему привалу по курсу — центр и
## крайние слева/справа (1-5 по числу отрядов)
static func _heads(gai, w: Dictionary, dir: Vector3) -> Array:
	var live: Array = w["sids"]
	var nh: int = clampi(1 + live.size() / 4, 1, _Spawn.SCAN_HEADS)
	if live.size() <= nh:
		return live
	var side := Vector3(-dir.z, 0.0, dir.x)
	var rows: Array = []
	for s in live:
		var c: Vector3 = gai._centre(int(s))
		if c.x == INF:
			continue
		rows.append(Vector3(-(c.x * dir.x + c.z * dir.z), float(int(s)), c.x * side.x + c.z * side.z))
	rows.sort()
	# Центров нет (отряды волны в гарнизоне/выбиты в этом такте) — скан молчит
	if rows.is_empty():
		return []
	var front: Array = rows.slice(0, mini(rows.size(), maxi(nh, _Spawn.HALT_COLS)))
	# В первой линии: центр и края по поперечной координате
	front.sort_custom(func(a, b): return (a as Vector3).z < (b as Vector3).z)
	var out: Array = []
	var pick: Array = [front.size() / 2, 0, front.size() - 1, front.size() / 4, front.size() * 3 / 4]
	for k in pick:
		var sid: int = int((front[k] as Vector3).y)
		if not out.has(sid):
			out.append(sid)
		if out.size() >= nh:
			break
	return out

static func _log(gai, w: Dictionary, text: String) -> void:
	if not preload("res://scripts/perf_config.gd").wave_march_log:
		return
	print("[ВОЛНА %d %s] t=%.0f %s" % [int(w["id"]), String(w["name"]), gai.clock, text])
	if GameManager.has_method("tm_event"):
		GameManager.tm_event("wave_march", {"wave": int(w["id"]), "msg": text})
