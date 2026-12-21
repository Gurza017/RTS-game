extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ФРОНТ ОРДЫ (ТЗ 20.11.2026, второе письмо, п. 1; ручка perf_config.horde_front)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба по скриншотам: орда идёт и дерётся слипшейся кучей. Штурм по часам
## (GoblinFortressAssaultEvent) штабом не управлялся вовсе: угроза любого отряда
## поднимала ВСЕ отряды волны в 110 м, и 8-20 отрядов шли в одну точку разом;
## у волн вожака резерв штаба вставал колонной «по три» за центром волны.
## Здесь — одна боевая логика на обе дороги:
##   1. ОСТАНОВКА И ФРОНТ: чужие отряды найдены — волна встаёт ЛИНИЕЙ поперёк
##      курса в STANDOFF_M от них: пехота рядами по LINE_MAX отрядов (туши в
##      центре первого ряда), шаг — диаметр толпы; конница — за краями линии.
##      Место — один приказ хода, дошёл — спит (удар будит отряд).
##   2. ПОРЦИИ: раз в DOSE_GAP_SEC, когда прошлая порция уже дерётся (или ждёт
##      дольше DOSE_WAIT_SEC), штаб снимает с линии DOSE отрядов: центр — в лоб
##      (цели по ширине чужого фронта, GameManager.front_pairs), крайние —
##      в обход: точка захода за краем чужого фронта, оттуда удар во фланг.
##      Перевес уже OVERKILL× — порции не идут: задние ждут.
##   3. КОННИЦА: ждёт на крыле; когда чужой отряд связан боем — заходит шире
##      пехоты и глубже за фронт: на лучников в тылу, иначе на слабейшего из
##      связанных боем.
##   4. Приказ — ОДИН на этап: место, заход, удар; новый — только когда цель
##      выбита (ближайший живой чужой отряд) или отряд встал без дела.
##      Ждущий на линии отряд, к которому подошли на THREAT_M или которого
##      бьют, вступает сам (в счёт порций не идёт).
##   5. Чужих не осталось CALM_SEC — фронт снят, волна идёт дальше своим ходом.
## Скан — снимок чужих отрядов раз в SNAP_SEC (ArmyHQ.snapshot_foes), один на
## волну. Исполняет вожак (GoblinAI._order_*, своя очередь с бюджетом).

const _Spawn := preload("res://scripts/spawn_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const _Opt := preload("res://scripts/perf_config.gd")

## Линия встаёт в стольких м от ближнего чужого отряда (по курсу)
static var STANDOFF_M: float = 34.0
## Отрядов в одном ряду линии
static var LINE_MAX: int = 6
## Порция: отрядов за раз; из них в обход (по одному на каждый край)
static var DOSE: int = 4
static var DOSE_FLANK: int = 2
## horde_front_prio (ТЗ 20.11.2026, четвёртое письмо): порция 2-3 отряда
static var DOSE_PRIO: int = 3
static var DOSE_FLANK_PRIO: int = 1
## Кого бьёт род орды в первую очередь (по убыванию); нет таких рядом — ближайший/пара фронта
const PREF := {
	"big_goblin": ["spearman", "warrior", "swordsman"],
	"troll": ["spearman", "warrior", "swordsman"],
	"goblin_spearman": ["spearman", "warrior"],
	"gnoll": ["spearman", "archer"],
	"goblin_rider": ["archer", "catapult", "monk", "swordsman", "warrior"],
}
## Следующая порция — не раньше стольких с после прошлой
static var DOSE_GAP_SEC: float = 10.0
## Порция, не вступившая в бой за столько с, следующую не держит
static var DOSE_WAIT_SEC: float = 25.0
## Первая порция — когда на местах эта доля первого ряда или прошло FORM_SEC
static var FORM_SHARE: float = 0.7
static var FORM_SEC: float = 16.0
## Сила введённых больше силы чужих во столько раз — порции не идут
static var OVERKILL: float = 2.2
## Конницы в обход за одну порцию
static var CAV_PER_DOSE: int = 2
const SLOT_ARRIVE_M := 8.0
const THREAT_M := 15.0
const FLANK_OUT_M := 24.0      # заход пехоты: вбок от края чужого фронта
const FLANK_FWD_M := 4.0       # ...и за линию фронта
const CAV_OUT_M := 34.0        # конница заходит шире
const CAV_FWD_M := 14.0        # ...и глубже
const CAV_WING_M := 12.0       # крыло конницы — за краем своей линии
const CAV_BACK_M := 6.0        # ...и позади неё; следующие отряды крыла — ещё на CAV_ROW_M назад
const CAV_ROW_M := 13.0
const SLOT_W_MIN := 11.0       # уже этого место на линии не бывает
const BIG_WIDE := 1.6          # туши стоят шире своей толпы
const SLOT_SHIFT_MAX := 7.0    # место увело на проходимое дальше — встаём за линией
const VIA_ARRIVE_M := 8.0
const VIA_MAX_SEC := 35.0
const SCAN_R := 80.0
const TRIGGER_R := 55.0       # фронт встаёт, когда чужой отряд ближе этого к любому своему
const CLUSTER_R := 45.0
const SNAP_SEC := 3.0
const CALM_SEC := 8.0
const REORDER_SEC := 6.0       # вставшему без дела введённому — повтор удара не чаще
const NEAR_FRONT_M := 60.0     # новый фронт рядом с чужим живым встаёт за ним
## ── УДАР В РАЗРЕЗ (ТЗ 16.12.2026, п. 1; ручка horde_wedge, только волны «Сложной») ──
## Туши и тролли порции идут не на чужой отряд в лоб, а в СТЫК двух соседних
## чужих отрядов (самый широкий просвет по фронту, не уже WEDGE_GAP_MIN): точка
## захода — середина стыка, цель — стрелки за линией, иначе слабейший из двух
## соседей. Первая порция обязана оставить хотя бы один отряд в лоб
const WEDGE_GAP_MIN := 9.0
const WEDGE_FWD_M := 3.0

## Счётчики стендам и зондам
static var fronts_made: int = 0
static var fronts_done: int = 0
static var doses: int = 0
static var sent_front: int = 0
static var sent_flank: int = 0
static var sent_cav: int = 0
static var threat_commits: int = 0
## Удар в разрез (ТЗ 16.12.2026, ручка horde_wedge): туш/троллей, посланных в стык чужих отрядов
static var sent_wedge: int = 0
static var retargets: int = 0
static var slot_orders: int = 0
static var attack_orders: int = 0
static var via_orders: int = 0
static var scans: int = 0
static var prio_picks: int = 0
## Туш/троллей в первой порции и всего «больших» на линии к ней (стенд qa_horde_front F9)
static var first_dose_bigs: int = 0
static var first_dose_bigs_avail: int = 0
## Живые фронты (чтобы вторая волна не вставала на места первой)
static var _active: Array = []

## Новая партия: фронты прошлой не живут (счётчики стендов не трогает)
static func drop_all() -> void:
	_active.clear()

static func reset_counters() -> void:
	fronts_made = 0; fronts_done = 0; doses = 0; sent_front = 0; sent_flank = 0; sent_cav = 0; sent_wedge = 0
	threat_commits = 0; retargets = 0; slot_orders = 0; attack_orders = 0; via_orders = 0; scans = 0; prio_picks = 0; first_dose_bigs = 0; first_dose_bigs_avail = 0
	_active.clear()

static func _is_cav(ty: String) -> bool:
	return ty == "goblin_rider"

static func _is_big(ty: String) -> bool:
	return ty == "big_goblin" or ty == "troll"

static func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

## Чужие отряды у точки; same_bank — без тех, кто за рекой (ford_route даёт брод)
static func _foes(gai, at: Vector3, from: Vector3, same_bank: bool) -> Array:
	scans += 1
	var raw: Array = _HQ.snapshot_foes(at, SCAN_R, Constants.human_sides())
	if not same_bank or gai.main == null or not gai.main.has_method("river_side"):
		return raw
	var side: int = int(gai.main.call("river_side", from))
	var out: Array = []
	for f in raw:
		if int(gai.main.call("river_side", f["c"])) == side:
			out.append(f)
	return out

## Начать фронт: {} — чужих отрядов рядом нет (решает прежняя логика).
## opts: same_bank (не видеть чужих за рекой), cav_release (дошедшую конницу
## отдать командиру конницы), label
static func start(gai, sids: Array, around: Vector3, opts: Dictionary = {}) -> Dictionary:
	var my_c: Vector3 = _mean(gai, sids)
	if my_c.x == INF:
		return {}
	var same_bank: bool = bool(opts.get("same_bank", false))
	var foes: Array = _foes(gai, around, my_c, same_bank)
	if foes.is_empty():
		return {}
	# Чужие дальше trigger_r от ближнего своего отряда — рано: волна идёт дальше
	var trig: float = float(opts.get("trigger_r", TRIGGER_R))
	var close := false
	for s in sids:
		var cs: Vector3 = gai._centre(int(s))
		if cs.x == INF:
			continue
		for f in foes:
			if _flat((f["c"] as Vector3) - cs) <= trig:
				close = true
				break
		if close:
			break
	if not close:
		return {}
	var st := {"t0": float(gai.clock), "snap_t": float(gai.clock), "foes": foes, "sent": {},
		"slot": {}, "row": {}, "lat_of": {}, "ordered": {}, "asleep": {}, "cav": {},
		"dose_t": -1.0e9, "dose_k": 0, "calm": 0.0, "formed": false, "last_t": float(gai.clock),
		"same_bank": same_bank, "cav_release": bool(opts.get("cav_release", false)),
		"label": String(opts.get("label", "")), "n_slots": 0, "n_cav": 0}
	_layout(gai, st, sids, my_c)
	fronts_made += 1
	_active.append(st)
	if preload("res://scripts/perf_config.gd").hq_log:
		print("[ФРОНТ ОРДЫ %s] t=%.0f встаёт линией: отрядов %d (рядов %d по %d, конницы %d), чужих отрядов %d, до них %.0f м" % [
			String(st["label"]), float(gai.clock), sids.size(), int(st["rows"]), int(st["per_row"]),
			int(st["n_cav"]), foes.size(), float(st["dist0"])])
	return st

static func _mean(gai, sids: Array) -> Vector3:
	var acc := Vector3.ZERO
	var k := 0
	for s in sids:
		var c: Vector3 = gai._centre(int(s))
		if c.x != INF:
			acc += c
			k += 1
	return acc / float(k) if k > 0 else Vector3.INF

## Центр ближней группы чужих (в CLUSTER_R от ближайшего к from)
static func _cluster(foes: Array, from: Vector3) -> Array:
	var near: Dictionary = {}
	var bd := INF
	for f in foes:
		var d: float = _flat((f["c"] as Vector3) - from)
		if d < bd:
			bd = d; near = f
	var out: Array = []
	for f2 in foes:
		if _flat((f2["c"] as Vector3) - (near["c"] as Vector3)) <= CLUSTER_R:
			out.append(f2)
	return out

static func _layout(gai, st: Dictionary, sids: Array, my_c: Vector3) -> void:
	var foes: Array = st["foes"]
	var cl: Array = _cluster(foes, my_c)
	var fc := Vector3.ZERO
	for f in cl:
		fc += (f["c"] as Vector3)
	fc /= float(maxi(cl.size(), 1))
	var dir := Vector3(fc.x - my_c.x, 0.0, fc.z - my_c.z)
	dir = dir.normalized() if dir.length() > 0.5 else Vector3.FORWARD
	var lat := Vector3(-dir.z, 0.0, dir.x)
	var dn := INF
	for f3 in cl:
		dn = minf(dn, ((f3["c"] as Vector3) - my_c).dot(dir))
	var c: Vector3 = my_c + dir * maxf(dn - STANDOFF_M, -15.0)
	var inf: Array = []
	var cav: Array = []
	var wid: Dictionary = {}
	var rmax := 0.0
	for s in sids:
		var sid: int = int(s)
		var ty: String = gai._type(sid)
		if _is_cav(ty):
			cav.append(sid)
		else:
			inf.append(sid)
		# Туши с разносом ~3 м (ручка big_spacing) — габарит их собственной спирали
		var r: float = _GobCfg.horde_radius_for(gai._alive_n(sid), ty) if _GobCfg.big_layout(ty) \
			else _GobCfg.horde_radius(gai._alive_n(sid)) * (BIG_WIDE if _is_big(ty) else 1.0)
		wid[sid] = maxf(2.0 * r + _Spawn.HALT_SQUAD_PAD, SLOT_W_MIN)
		rmax = maxf(rmax, r)
	var gap: float = maxf(2.0 * rmax + _Spawn.HALT_SQUAD_PAD, _Spawn.HALT_GAP_MIN)
	var per_row: int = clampi(inf.size(), 1, LINE_MAX)
	var rows: int = int(ceil(float(inf.size()) / float(per_row))) if not inf.is_empty() else 0
	# Чужой живой фронт рядом — встаём за ним (вторая половина сдвоенной волны)
	for o in _active:
		var od: Dictionary = o
		if float(gai.clock) - float(od.get("last_t", -1.0e9)) > 5.0:
			continue
		var oc: Vector3 = od["c"]
		if _flat(oc - c) < NEAR_FRONT_M:
			c = oc - (od["dir"] as Vector3) * (float(od["rows"]) * float(od["gap"]) + gap)
			dir = od["dir"]
			lat = od["lat"]
	st["c"] = c; st["dir"] = dir; st["lat"] = lat; st["fc"] = fc
	st["gap"] = gap; st["per_row"] = per_row; st["rows"] = rows; st["halfw"] = 0.0
	st["dist0"] = dn
	st["wid"] = wid
	# Ряды: ближние к врагу — в первый; туши — в центр первого
	var along: Dictionary = {}
	var across: Dictionary = {}
	for s2 in inf:
		var cc: Vector3 = gai._centre(int(s2))
		along[s2] = (cc - my_c).dot(dir) if cc.x != INF else -1.0e6
		across[s2] = (cc - my_c).dot(lat) if cc.x != INF else 0.0
	inf.sort_custom(func(a, b):
		var ba: bool = _is_big(gai._type(int(a)))
		var bb: bool = _is_big(gai._type(int(b)))
		if ba != bb:
			return ba
		return float(along[a]) > float(along[b]))
	var i := 0
	var row := 0
	while i < inf.size():
		var n: int = mini(per_row, inf.size() - i)
		var chunk: Array = inf.slice(i, i + n)
		var bigs: Array = []
		var rest: Array = []
		for s3 in chunk:
			if _is_big(gai._type(int(s3))):
				bigs.append(s3)
			else:
				rest.append(s3)
		rest.sort_custom(func(a, b): return float(across[a]) < float(across[b]))
		bigs.sort_custom(func(a, b): return float(across[a]) < float(across[b]))
		var order: Array = rest.slice(0, rest.size() / 2)
		order.append_array(bigs)
		order.append_array(rest.slice(rest.size() / 2))
		# Места — по ширине каждого отряда (отряд туш уже сотни копий)
		var total := 0.0
		for s4 in order:
			total += float(wid[s4])
		var x: float = -total * 0.5
		for s5 in order:
			var w5: float = float(wid[s5])
			_put(st, int(s5), x + w5 * 0.5, row)
			x += w5
		if row == 0:
			st["halfw"] = total * 0.5
		i += n
		row += 1
	st["n_slots"] = inf.size()
	# Конница — на крылья, по своей стороне
	cav.sort_custom(func(a, b):
		var ca: Vector3 = gai._centre(int(a))
		var cb: Vector3 = gai._centre(int(b))
		return (ca - my_c).dot(lat) < (cb - my_c).dot(lat))
	for j in range(cav.size()):
		_put_cav(st, int(cav[j]), j, cav.size())
	st["n_cav"] = cav.size()
	if OS.get_cmdline_user_args().has("frontdbg=1"):
		for s9 in sids:
			var c9: Vector3 = gai._centre(int(s9))
			var p9: Vector3 = (st["slot"] as Dictionary)[int(s9)]
			print("   dbg %d %s: сейчас вдоль %.0f поперёк %.0f → место вдоль %.0f поперёк %.0f; фронт чужих вдоль %.0f" % [int(s9), gai._type(int(s9)),
				(c9 - my_c).dot(dir), (c9 - my_c).dot(lat), (p9 - my_c).dot(dir), (p9 - my_c).dot(lat), dn])

static func _put(st: Dictionary, sid: int, off: float, row: int) -> void:
	var q: Vector3 = (st["c"] as Vector3) + (st["lat"] as Vector3) * off - (st["dir"] as Vector3) * float(row) * float(st["gap"])
	(st["slot"] as Dictionary)[sid] = _open(q, st, off)
	(st["row"] as Dictionary)[sid] = row
	(st["lat_of"] as Dictionary)[sid] = off

## Место на проходимом; увело дальше SLOT_SHIFT_MAX (река, лес, кромка) — место
## за линией, на той же стороне, ближе к центру
static func _open(q: Vector3, st: Dictionary, off: float) -> Vector3:
	var p: Vector3 = GameManager.slot_open(GameManager.land_target(q))
	if _flat(p - q) <= SLOT_SHIFT_MAX:
		return p
	var depth: float = float(maxi(int(st["rows"]), 1)) * float(st["gap"]) + 6.0
	var back: Vector3 = (st["c"] as Vector3) + (st["lat"] as Vector3) * off * 0.4 - (st["dir"] as Vector3) * depth
	return GameManager.slot_open(GameManager.land_target(back))

## Конница j из n: левая половина — на левое крыло, правая — на правое; крыло —
## сразу за краем линии и чуть позади неё
static func _put_cav(st: Dictionary, sid: int, j: int, n: int) -> void:
	var left: bool = j < (n + 1) / 2
	var k: int = j if left else j - (n + 1) / 2
	var s: float = -1.0 if left else 1.0
	var off: float = s * (float(st["halfw"]) + CAV_WING_M)
	var q: Vector3 = (st["c"] as Vector3) + (st["lat"] as Vector3) * off - (st["dir"] as Vector3) * (CAV_BACK_M + CAV_ROW_M * float(k))
	(st["slot"] as Dictionary)[sid] = _open(q, st, off)
	(st["row"] as Dictionary)[sid] = 0
	(st["lat_of"] as Dictionary)[sid] = off
	(st["cav"] as Dictionary)[sid] = true

## Отряд фронта ещё под штабом (командир конницы и снос у базы его не берут)
static func owns(st: Dictionary, sid: int) -> bool:
	var r: Variant = (st["sent"] as Dictionary).get(sid)
	if r != null:
		return not bool((r as Dictionary).get("rel", false))
	return (st["slot"] as Dictionary).has(sid)

## Сколько отрядов ждёт на линии / введено
static func waiting_n(st: Dictionary) -> int:
	return (st["slot"] as Dictionary).size()

static func sent_n(st: Dictionary) -> int:
	return (st["sent"] as Dictionary).size()

static func _nearest_foe(st: Dictionary, from: Vector3, r: float = INF) -> Dictionary:
	var best: Dictionary = {}
	var bd := r
	for f in (st["foes"] as Array):
		if _HQ.alive_of(int(f["sid"])) == 0:
			continue
		var d: float = _flat((f["c"] as Vector3) - from)
		if d < bd:
			bd = d; best = f
	return best

## Ближайший живой чужой отряд из списка предпочтений рода (по порядку списка)
static func _pref_foe(st: Dictionary, ty: String, from: Vector3, r: float) -> Dictionary:
	var pref: Variant = PREF.get(ty)
	if pref == null:
		return {}
	for want in (pref as Array):
		var best: Dictionary = {}
		var bd := r
		for f in (st["foes"] as Array):
			if String(f["type"]) != String(want) or _HQ.alive_of(int(f["sid"])) == 0:
				continue
			var d: float = _flat((f["c"] as Vector3) - from)
			if d < bd:
				bd = d; best = f
		if not best.is_empty():
			return best
	return {}

static func _attack(gai, st: Dictionary, sid: int, foe_sid: int, kind: String, via: Vector3 = Vector3.INF) -> void:
	(st["slot"] as Dictionary).erase(sid)
	(st["asleep"] as Dictionary).erase(sid)
	var rec := {"kind": kind, "foe": foe_sid, "t": float(gai.clock), "ot": float(gai.clock)}
	gai._wake_squad(sid)
	if via.x != INF:
		rec["via"] = via
		gai._order_move(sid, via, kind == "cav")
		via_orders += 1
	else:
		gai._order_attack_squad(sid, foe_sid)
		attack_orders += 1
	(st["sent"] as Dictionary)[sid] = rec

## Такт фронта. true — бой идёт (волной правит фронт); false — чужих нет, снят
static func tick(gai, st: Dictionary, sids: Array) -> bool:
	var now: float = float(gai.clock)
	var dt: float = maxf(now - float(st["last_t"]), 0.0)
	st["last_t"] = now
	var slot: Dictionary = st["slot"]
	var sent: Dictionary = st["sent"]
	var live: Dictionary = {}
	for s in sids:
		if gai._alive_n(int(s)) > 0:
			live[int(s)] = true
	for k in slot.keys():
		if not live.has(int(k)):
			slot.erase(k)
			(st["cav"] as Dictionary).erase(k)
	for k2 in sent.keys():
		if not live.has(int(k2)):
			sent.erase(k2)
	# Подкрепление волны — в хвост линии (конница — на крыло)
	for sid0 in live:
		if slot.has(sid0) or sent.has(sid0):
			continue
		if _is_cav(gai._type(sid0)):
			_put_cav(st, sid0, int(st["n_cav"]), int(st["n_cav"]) + 1)
			st["n_cav"] = int(st["n_cav"]) + 1
		else:
			var idx: int = int(st["n_slots"])
			var pr: int = int(st["per_row"])
			st["rows"] = maxi(int(st["rows"]), idx / pr + 1)
			_put(st, sid0, (float(idx % pr) - float(pr - 1) * 0.5) * float(st["gap"]), idx / pr)
			st["n_slots"] = idx + 1
	if live.is_empty():
		_end(st)
		return false
	# ── СНИМОК ЧУЖИХ ──
	if now - float(st["snap_t"]) >= (SNAP_SEC * 2.0 if _Opt.horde_calm else SNAP_SEC):
		st["snap_t"] = now
		var mid: Vector3 = ((st["c"] as Vector3) + (st["fc"] as Vector3)) * 0.5
		st["foes"] = _foes(gai, mid, st["c"], bool(st["same_bank"]))
		var cl: Array = st["foes"]
		if not cl.is_empty():
			var fc := Vector3.ZERO
			for f in cl:
				fc += (f["c"] as Vector3)
			st["fc"] = fc / float(cl.size())
	var foes: Array = st["foes"]
	var any_fight := false
	# ── ВВЕДЁННЫЕ: заход → удар; цель выбита → ближайшая живая ──
	for sid1 in sent:
		var rec: Dictionary = sent[sid1]
		if bool(rec.get("rel", false)):
			continue
		var c1: Vector3 = gai._centre(int(sid1))
		if c1.x == INF:
			continue
		var fighting: bool = GameManager.squad_in_combat(int(sid1))
		any_fight = any_fight or fighting
		var foe_sid: int = int(rec["foe"])
		if _HQ.alive_of(foe_sid) == 0:
			var nf: Dictionary = _nearest_foe(st, c1)
			if nf.is_empty():
				continue
			rec["foe"] = int(nf["sid"])
			foe_sid = int(nf["sid"])
			retargets += 1
			if not rec.has("via") or bool(rec.get("via_ok", false)):
				gai._order_attack_squad(int(sid1), foe_sid)
				attack_orders += 1
				rec["ot"] = now
			continue
		if rec.has("via") and not bool(rec.get("via_ok", false)):
			var via: Vector3 = rec["via"]
			var fc2: Vector2 = GameManager.squad_centre_xz(foe_sid)
			var tgt := Vector3(fc2.x, 0.0, fc2.y) if fc2.x != INF else via
			if _flat(c1 - via) <= VIA_ARRIVE_M or fighting or now - float(rec["t"]) >= VIA_MAX_SEC \
					or _flat(c1 - tgt) <= _flat(via - tgt) * 0.8:
				rec["via_ok"] = true
				gai._order_attack_squad(int(sid1), foe_sid)
				attack_orders += 1
				rec["ot"] = now
				if String(rec["kind"]) == "cav" and bool(st["cav_release"]):
					rec["rel"] = true
			continue
		if not fighting and now - float(rec["ot"]) >= (REORDER_SEC * 2.0 if _Opt.horde_calm else REORDER_SEC) and gai._squad_idle(int(sid1)):
			gai._order_attack_squad(int(sid1), foe_sid)
			attack_orders += 1
			rec["ot"] = now
	# ── ЖДУЩИЕ: место (один приказ), сон; угроза вплотную — вступает сам ──
	var arrived0 := 0
	var row0 := 0
	for sid2 in slot.keys():
		var c2: Vector3 = gai._centre(int(sid2))
		if c2.x == INF:
			continue
		var is_cav: bool = (st["cav"] as Dictionary).has(sid2)
		var hit: bool = GameManager.squad_in_combat(int(sid2))
		var near: Dictionary = _nearest_foe(st, c2, THREAT_M)
		if hit or not near.is_empty():
			if near.is_empty():
				near = _nearest_foe(st, c2)
			if not near.is_empty():
				threat_commits += 1
				if preload("res://scripts/perf_config.gd").hq_log:
					print("[ФРОНТ ОРДЫ %s] t=%.0f отряд %d (%s) вступает сам: %s, чужой отряд в %.0f м, до своего места %.0f м" % [
						String(st["label"]), now, int(sid2), gai._type(int(sid2)), "его бьют" if hit else "враг вплотную",
						_flat((near["c"] as Vector3) - c2), _flat(c2 - (slot[sid2] as Vector3))])
				(st["cav"] as Dictionary).erase(sid2)
				_attack(gai, st, int(sid2), int(near["sid"]), "threat")
				any_fight = true
				continue
		var p: Vector3 = slot[sid2]
		var at: bool = _flat(c2 - p) <= SLOT_ARRIVE_M
		if not is_cav and int((st["row"] as Dictionary).get(sid2, 0)) == 0:
			row0 += 1
			if at:
				arrived0 += 1
		if not (st["ordered"] as Dictionary).has(sid2):
			(st["ordered"] as Dictionary)[sid2] = true
			if not at:
				gai._wake_squad(int(sid2))
				gai._order_move(int(sid2), p, false)
				slot_orders += 1
		elif at and not (st["asleep"] as Dictionary).has(sid2) and gai._squad_idle(int(sid2)):
			gai._sleep_squad(int(sid2))
			(st["asleep"] as Dictionary)[sid2] = true
	# ── ТИШИНА ──
	if foes.is_empty() and not any_fight:
		st["calm"] = float(st["calm"]) + dt
		if float(st["calm"]) >= CALM_SEC:
			_end(st)
			return false
		return true
	st["calm"] = 0.0
	if foes.is_empty():
		return true
	# ── ПОРЦИЯ ──
	if not bool(st["formed"]):
		if row0 == 0 or float(arrived0) >= float(row0) * FORM_SHARE or now - float(st["t0"]) >= FORM_SEC:
			st["formed"] = true
	if bool(st["formed"]) and now - float(st["dose_t"]) >= DOSE_GAP_SEC and not slot.is_empty():
		var pending := 0
		var my_p := 0.0
		for sid3 in sent:
			var r3: Dictionary = sent[sid3]
			my_p += _HQ.power_of(int(sid3))
			if String(r3["kind"]) == "threat" or String(r3["kind"]) == "cav":
				continue
			if not GameManager.squad_in_combat(int(sid3)) and now - float(r3["t"]) < DOSE_WAIT_SEC:
				pending += 1
		var foe_p: float = _HQ._sum(foes)
		if pending == 0 and my_p < OVERKILL * foe_p:
			_dose(gai, st)
	return true

static func _dose(gai, st: Dictionary) -> void:
	var slot: Dictionary = st["slot"]
	var cavs: Dictionary = st["cav"]
	var row: Dictionary = st["row"]
	var lat_of: Dictionary = st["lat_of"]
	var foes: Array = st["foes"]
	var lat: Vector3 = st["lat"]
	var dir: Vector3 = st["dir"]
	var fc: Vector3 = st["fc"]
	var wait: Array = []
	for sid in slot:
		if not cavs.has(sid):
			wait.append(int(sid))
	# Центр первого доступного ряда — первыми; с horde_front_prio туши и тролли
	# идут на пролом первой же порцией, в лоб
	var prio: bool = _Opt.horde_front_prio
	var bigs_w: Dictionary = {}
	if prio:
		for sb in wait:
			if _is_big(gai._type(int(sb))):
				bigs_w[sb] = true
	wait.sort_custom(func(a, b):
		if bigs_w.has(a) != bigs_w.has(b):
			return bigs_w.has(a)
		if int(row[a]) != int(row[b]):
			return int(row[a]) < int(row[b])
		return absf(float(lat_of[a])) < absf(float(lat_of[b])))
	var n: int = mini(DOSE_PRIO if prio else DOSE, wait.size())
	var n_flank: int = 0
	if n >= 3:
		n_flank = mini(DOSE_FLANK_PRIO if prio else DOSE_FLANK, n - 1)
	# Края чужого фронта
	var edge_l: Dictionary = {}
	var edge_r: Dictionary = {}
	var lmin := INF
	var lmax := -INF
	for f in foes:
		if _HQ.alive_of(int(f["sid"])) == 0:
			continue
		var l: float = ((f["c"] as Vector3) - fc).dot(lat)
		if l < lmin:
			lmin = l; edge_l = f
		if l > lmax:
			lmax = l; edge_r = f
	if edge_l.is_empty():
		return
	var front: Array = wait.slice(0, n - n_flank)
	if int(st["dose_k"]) == 0:
		for sbg in wait:
			if _is_big(gai._type(int(sbg))):
				first_dose_bigs_avail += 1
				if front.has(sbg):
					first_dose_bigs += 1
	# В обход — крайние ждущие самого переднего ряда, слева и справа
	var flank: Array = []
	if n_flank > 0:
		var r0: int = int(row[wait[0]])
		var cand: Array = []
		for s in wait:
			if int(row[s]) == r0 and not front.has(s) and not bigs_w.has(s):
				cand.append(s)
		if cand.size() < n_flank:
			for s2 in wait:
				if not front.has(s2) and not cand.has(s2) and not bigs_w.has(s2):
					cand.append(s2)
		cand.sort_custom(func(a, b): return float(lat_of[a]) < float(lat_of[b]))
		var take_left := true
		while flank.size() < n_flank and not cand.is_empty():
			flank.append(cand.pop_front() if take_left else cand.pop_back())
			take_left = not take_left
	# В разрез: стык чужих отрядов для туш и троллей порции
	var wedge: Dictionary = {}
	if _Opt.horde_wedge and preload("res://scripts/game_difficulty_config.gd").horde_waves() == 2:
		wedge = _seam(st, foes, fc, lat, dir)
	if not wedge.is_empty():
		var lobe := 0
		for sw0 in front:
			if not _is_big(gai._type(int(sw0))):
				lobe += 1
		var keep: Array = []
		for sw in front:
			var big: bool = _is_big(gai._type(int(sw)))
			# Все в порции — туши: первый идёт в лоб (связать), остальные в разрез
			if big and (lobe > 0 or not keep.is_empty() or int(st["dose_k"]) > 0):
				_attack(gai, st, int(sw), int(wedge["sid"]), "wedge", wedge["via"])
				sent_wedge += 1
			else:
				keep.append(sw)
		front = keep
	# В лоб: цели по ширине чужого фронта
	if not front.is_empty():
		var pairs: Dictionary = GameManager.front_pairs(front, fc, CLUSTER_R + 20.0, Constants.FACTION_GOBLIN)
		for s3 in front:
			var foe_sid: int = int(pairs.get(s3, 0))
			if prio:
				var pf: Dictionary = _pref_foe(st, gai._type(int(s3)), gai._centre(int(s3)), CLUSTER_R + 20.0)
				if not pf.is_empty():
					foe_sid = int(pf["sid"])
					prio_picks += 1
			if foe_sid <= 0 or _HQ.alive_of(foe_sid) == 0:
				var nf: Dictionary = _nearest_foe(st, gai._centre(int(s3)))
				if nf.is_empty():
					continue
				foe_sid = int(nf["sid"])
			_attack(gai, st, int(s3), foe_sid, "front")
			sent_front += 1
	for s4 in flank:
		var left: bool = float(lat_of[s4]) < 0.0
		var e: Dictionary = edge_l if left else edge_r
		var sg: float = -1.0 if left else 1.0
		var via: Vector3 = (e["c"] as Vector3) + lat * sg * FLANK_OUT_M + dir * FLANK_FWD_M
		var via_p: Vector3 = _on_map(via)
		if _flat(via_p - via) > SLOT_SHIFT_MAX:
			# За краем чужого фронта хода нет (река, лес, кромка) — в лоб на крайнего
			_attack(gai, st, int(s4), int(e["sid"]), "front")
			sent_front += 1
			continue
		_attack(gai, st, int(s4), int(e["sid"]), "flank", via_p)
		sent_flank += 1
	# Конница: когда чужой связан боем (или линии больше нет) — шире и глубже
	var engaged: Dictionary = {}
	for f2 in foes:
		if _HQ.alive_of(int(f2["sid"])) > 0 and GameManager.squad_in_combat(int(f2["sid"])):
			if engaged.is_empty() or float(f2["power"]) < float(engaged["power"]):
				engaged = f2
	if not cavs.is_empty() and (not engaged.is_empty() or wait.size() <= n):
		var rear: Dictionary = {}
		var bd := -INF
		for f3 in foes:
			if String(f3["type"]) != "archer" or _HQ.alive_of(int(f3["sid"])) == 0:
				continue
			var a: float = ((f3["c"] as Vector3) - fc).dot(dir)
			if a > bd:
				bd = a; rear = f3
		var k := 0
		for cs in cavs.keys():
			if k >= CAV_PER_DOSE:
				break
			var left2: bool = float(lat_of[cs]) < 0.0
			var tgt: Dictionary = rear if not rear.is_empty() else (engaged if not engaged.is_empty() else (edge_l if left2 else edge_r))
			if prio and rear.is_empty():
				var pc: Dictionary = _pref_foe(st, "goblin_rider", gai._centre(int(cs)), INF)
				if not pc.is_empty():
					tgt = pc
					prio_picks += 1
			var sg2: float = -1.0 if left2 else 1.0
			var e2: Dictionary = edge_l if left2 else edge_r
			var via2: Vector3 = (e2["c"] as Vector3) + lat * sg2 * CAV_OUT_M + dir * CAV_FWD_M
			var via2_p: Vector3 = _on_map(via2)
			if _flat(via2_p - via2) > SLOT_SHIFT_MAX:
				# Глубокий заход закрыт — заход пехотный, мельче
				via2_p = _on_map((e2["c"] as Vector3) + lat * sg2 * FLANK_OUT_M)
			cavs.erase(cs)
			_attack(gai, st, int(cs), int(tgt["sid"]), "cav", via2_p)
			sent_cav += 1
			k += 1
	st["dose_t"] = float(gai.clock)
	st["dose_k"] = int(st["dose_k"]) + 1
	doses += 1
	if preload("res://scripts/perf_config.gd").hq_log:
		print("[ФРОНТ ОРДЫ %s] t=%.0f порция %d: в лоб %d, в обход %d, ждут на линии %d (конницы %d), введено %d" % [
			String(st["label"]), float(gai.clock), int(st["dose_k"]), front.size(), flank.size(),
			slot.size(), cavs.size(), (st["sent"] as Dictionary).size()])

## Стык чужого фронта: {via, sid} или пусто. Отряды по оси фронта, самый
## широкий просвет между соседями; цель — стрелки глубже линии, иначе
## слабейший из двух соседей стыка
static func _seam(st: Dictionary, foes: Array, fc: Vector3, lat: Vector3, dir: Vector3) -> Dictionary:
	var line: Array = []
	var all: Array = []
	for f in foes:
		if _HQ.alive_of(int(f["sid"])) > 0:
			all.append(f)
			# Стрелки — цель за линией, а не её стена
			if String(f["type"]) != "archer":
				line.append(f)
	if line.size() < 2:
		return {}
	line.sort_custom(func(a, b): return ((a["c"] as Vector3) - fc).dot(lat) < ((b["c"] as Vector3) - fc).dot(lat))
	var best := -1
	var bw := WEDGE_GAP_MIN
	for i in range(line.size() - 1):
		var w: float = (((line[i + 1]["c"]) as Vector3) - ((line[i]["c"]) as Vector3)).dot(lat)
		if w > bw:
			bw = w
			best = i
	if best < 0:
		return {}
	var a: Dictionary = line[best]
	var b: Dictionary = line[best + 1]
	var mid: Vector3 = ((a["c"] as Vector3) + (b["c"] as Vector3)) * 0.5 + dir * WEDGE_FWD_M
	var via: Vector3 = _on_map(mid)
	if _flat(via - mid) > SLOT_SHIFT_MAX:
		return {}
	var tgt: Dictionary = a if float(a["power"]) <= float(b["power"]) else b
	var bd := 0.0
	for f2 in all:
		if String(f2["type"]) != "archer":
			continue
		var dp: float = ((f2["c"] as Vector3) - mid).dot(dir)
		if dp > bd and _flat((f2["c"] as Vector3) - mid) < CLUSTER_R:
			bd = dp
			tgt = f2
	return {"via": via, "sid": int(tgt["sid"])}

static func _on_map(p: Vector3) -> Vector3:
	var lim: Vector2 = GameManager.clamp_to_map(p.x, p.z)
	return GameManager.land_target(Vector3(lim.x, 0.0, lim.y))

static func _end(st: Dictionary) -> void:
	fronts_done += 1
	for i in range(_active.size() - 1, -1, -1):
		if is_same(_active[i], st):
			_active.remove_at(i)
