extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ШТАБ АРМИИ — ОБЩИЙ ПЛАНИРОВЩИК СТОРОН (ТЗ 02.11.2026, решение владельца)
## ═══════════════════════════════════════════════════════════════════════════
## «Мозг — узел штаб, Свинобосс — лицо и усилитель; один штаб на обе стороны».
## Файл — ЧИСТЫЙ ПЛАНИРОВЩИК: на входе свои отряды, чужие отряды и постройки
## (снимок), на выходе — задача каждому своему отряду. Исполняет сторона
## (у орды — GoblinAI._hq_tick через свою очередь приказов), поэтому код один,
## а привычки исполнения у сторон свои.
##
## ЗАДАЧИ:
##   KULAK   — «кулак»: удар массой в фланг/центр чужого фронта; эшелон 0
##             (туши) идёт сразу, эшелон 1 (конница, пехота) — за ним
##   PIN     — ввязать в бой соседние чужие отряды, пока бьёт кулак
##   PRESS   — давить чужой отряд СОРАЗМЕРНО: на цель идёт сила ≈ PRESS_K×её
##   TOWER   — снести башню (туши первыми)
##   FLANK   — конница в обход: к лучникам в тылу, иначе к руднику
##   HOLD    — заслон: встать на фланге, держать, спать до угрозы
##
## «КУЛАК» (решение владельца 02.11): перевес ≥ KULAK_RATIO, ИЛИ чужой фронт
## широкий и тонкий (≥ KULAK_WIDE_SQUADS отрядов, ширина ≥ KULAK_WIDE_K ×
## глубины), ИЛИ жребий KULAK_RANDOM (с полководцем — KULAK_RANDOM_BOSS).
## Сторона удара — фланг (у широкого фронта) или жребий лево/центр/право.

const T_KULAK := "kulak"
const T_PIN := "pin"
const T_PRESS := "press"
const T_TOWER := "tower"
const T_FLANK := "flank"
const T_HOLD := "hold"
## ПРОЩУПЫВАНИЕ (ТЗ 10.11.2026, ручка perf_config.hq_probe): лишний отряд не
## спит заслоном, а идёт к точке сбоку от края чужого фронта; дошёл без
## встречи — задача исчерпана, штаб пересматривает план
const T_PROBE := "probe"
## Точки прощупывания: от края чужого фронта вбок на столько м (+ PROBE_ROW_M
## каждой следующей) и чуть вглубь за линию фронта; пробующих отрядов — не
## больше PROBE_MAX (остальные лишние — заслон, как раньше)
const PROBE_SIDE_M := 26.0
const PROBE_ROW_M := 18.0
const PROBE_FWD_M := 8.0
static var PROBE_MAX: int = 3

static var KULAK_RATIO: float = 3.0
static var KULAK_WIDE_SQUADS: int = 5
static var KULAK_WIDE_K: float = 3.0
static var KULAK_RANDOM: float = 0.20
static var KULAK_RANDOM_BOSS: float = 0.50
## Сила кулака — во столько раз больше силы цели и её соседей
static var KULAK_POWER_K: float = 3.0
## Соседи цели кулака — в этом радиусе от неё, м
const KULAK_NEAR_R := 14.0
## Соразмерный нажим: на чужой отряд — сила в PRESS_K раз больше его
static var PRESS_K: float = 1.75
## Заслон встаёт от центра своей армии вбок на столько, м
const HOLD_SIDE_M := 22.0
## ...и на столько назад от линии удара, м
const HOLD_BACK_M := 6.0
## Башен берём в задачу не дальше стольких метров от центра чужого фронта
const TOWER_R := 45.0

## Вес головы по роду войск (сила = живые × вес)
const WEIGHT := {
	"pig_boss": 25.0, "troll": 8.0, "big_goblin": 4.0, "goblin_rider": 2.2,
	"gnoll": 1.2, "goblin_spearman": 1.0, "spearman": 1.2, "warrior": 1.6,
	"archer": 0.8, "monk": 0.5, "worker": 0.2,
}

static func weight(t: String) -> float:
	return float(WEIGHT.get(t, 1.0))

## Живые отряда (без перебора узлов дерева)
static func alive_of(sid: int) -> int:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0
	var n := 0
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
			n += 1
	return n

## Сила отряда: живые × вес рода × (1 + 0.1 за ступень ветеранства)
static func power_of(sid: int) -> float:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0.0
	var vet: float = float((sq as Dictionary).get("vet_level", 0))
	return float(alive_of(sid)) * weight(String((sq as Dictionary).get("type", ""))) * (1.0 + 0.1 * vet)

## Запись отряда для плана: {sid, type, c, power}
static func entry(sid: int) -> Dictionary:
	var c2: Vector2 = GameManager.squad_centre_xz(sid)
	if c2.x == INF:
		return {}
	var p: float = power_of(sid)
	if p <= 0.0:
		return {}
	return {"sid": sid, "type": GameManager.squad_type(sid), "c": Vector3(c2.x, 0.0, c2.y), "power": p}

## Чужие отряды в радиусе: один проход по реестру отрядов (их десятки-сотни,
## раз в такт штаба). hostile — массив враждебных фракций
static func snapshot_foes(around: Vector3, radius: float, hostile: Array) -> Array:
	var out: Array = []
	var r2: float = radius * radius
	for k in GameManager.squads:
		var sq: Dictionary = GameManager.squads[k]
		if not hostile.has(int(sq.get("faction", -1))):
			continue
		var t: String = String(sq.get("type", ""))
		if t == "sheep" or t == "worker":
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(int(k))
		if c2.x == INF or Vector2(c2.x - around.x, c2.y - around.z).length_squared() > r2:
			continue
		var e: Dictionary = entry(int(k))
		if not e.is_empty():
			out.append(e)
	return out

## Форма чужого фронта относительно направления удара dir:
## {lat (ось поперёк), width, depth, centre, spear_n}
static func front_shape(foes: Array, dir: Vector3) -> Dictionary:
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length() > 0.01 else Vector3.FORWARD
	var lat := Vector3(-d.z, 0.0, d.x)
	var c := Vector3.ZERO
	for f in foes:
		c += (f["c"] as Vector3)
	c /= float(maxi(foes.size(), 1))
	var lmin := INF; var lmax := -INF; var dmin := INF; var dmax := -INF
	var spear := 0
	for f in foes:
		var o: Vector3 = (f["c"] as Vector3) - c
		var l: float = o.dot(lat)
		var a: float = o.dot(d)
		lmin = minf(lmin, l); lmax = maxf(lmax, l)
		dmin = minf(dmin, a); dmax = maxf(dmax, a)
		if String(f["type"]) == "spearman":
			spear += 1
	return {"lat": lat, "dir": d, "centre": c, "width": maxf(lmax - lmin, 0.0),
		"depth": maxf(dmax - dmin, 0.0), "spear_n": spear}

static func _sum(arr: Array) -> float:
	var s := 0.0
	for e in arr:
		s += float(e["power"])
	return s

## Взять из пула отряд по предпочтению родов prefs, ближайший к точке at
static func _take(pool: Array, prefs: Array, at: Vector3) -> Dictionary:
	var best_i := -1
	var best_rank := 999
	var best_d := INF
	for i in range(pool.size()):
		var e: Dictionary = pool[i]
		var rank: int = prefs.find(String(e["type"]))
		if rank < 0:
			if prefs.has("*"):
				rank = prefs.find("*")
			else:
				continue
		var dd: float = (e["c"] as Vector3).distance_squared_to(at)
		if rank < best_rank or (rank == best_rank and dd < best_d):
			best_i = i; best_rank = rank; best_d = dd
	if best_i < 0:
		return {}
	var out: Dictionary = pool[best_i]
	pool.remove_at(best_i)
	return out

## ═══ ПЛАН ═══════════════════════════════════════════════════════════════
## mine  — свои отряды (entry), без полководца
## foes  — чужие отряды (entry)
## blds  — чужие постройки-цели: [{node, c, kind: "tower"|"mine"|...}]
## ctx   — {dir, my_c, rng, boss: bool; роды стороны (умолчание — орда):
##          ech0 — эшелон 0 кулака, cav — конница в обход, siege — по башням}
## Ответ: {mode: "kulak"|"press"|"none", side: "L"|"C"|"R"|"", why: String,
##         tasks: {sid: {t, foe?, node?, pt?, ech?}}}
static func plan(mine: Array, foes: Array, blds: Array, ctx: Dictionary) -> Dictionary:
	var tasks: Dictionary = {}
	var out := {"mode": "none", "side": "", "why": "", "tasks": tasks}
	if mine.is_empty():
		return out
	var my_c: Vector3 = ctx.get("my_c", Vector3.ZERO)
	var rng: RandomNumberGenerator = ctx.get("rng")
	var pool: Array = mine.duplicate()
	var hold_i := 0
	var siege: Array = ctx.get("siege", ["big_goblin", "troll"])
	var cav_types: Array = ctx.get("cav", ["goblin_rider"])
	if foes.is_empty():
		# Чужих отрядов нет — башни, потом рудник; остальным держать
		_assign_buildings(pool, blds, tasks, my_c, true, siege)
		for e in pool:
			tasks[int(e["sid"])] = {"t": T_HOLD, "pt": _hold_point(ctx, hold_i)}
			hold_i += 1
		out["mode"] = "press"
		out["why"] = "чужих отрядов нет — постройки"
		return out
	var sh: Dictionary = front_shape(foes, ctx.get("dir", Vector3.FORWARD))
	var my_p: float = _sum(mine)
	var foe_p: float = _sum(foes)
	var ratio: float = my_p / maxf(foe_p, 0.001)
	var wide: bool = foes.size() >= KULAK_WIDE_SQUADS and int(sh["spear_n"]) >= KULAK_WIDE_SQUADS \
		and float(sh["width"]) >= KULAK_WIDE_K * maxf(float(sh["depth"]), 6.0)
	var roll: float = rng.randf() if rng != null else 1.0
	var chance: float = KULAK_RANDOM_BOSS if bool(ctx.get("boss", false)) else KULAK_RANDOM
	var kulak: bool = mine.size() >= 4 and (ratio >= KULAK_RATIO or wide or roll < chance)
	var why := ""
	# Конница — в обход к лучникам в тылу (раньше кулака: иначе её забирал
	# второй эшелон, и обхода не было вовсе)
	var rear: Dictionary = _rear_archers(foes, sh)
	if not rear.is_empty():
		for i in range(pool.size() - 1, -1, -1):
			var e: Dictionary = pool[i]
			if cav_types.has(String(e["type"])):
				tasks[int(e["sid"])] = {"t": T_FLANK, "foe": int(rear["sid"]), "pt": rear["c"]}
				pool.remove_at(i)
	if kulak:
		why = "перевес ×%.1f" % ratio if ratio >= KULAK_RATIO else ("широкий фронт" if wide else "жребий")
		_plan_kulak(pool, foes, sh, wide, rng, tasks, out, ctx.get("ech0", ["big_goblin", "troll"]))
		out["why"] = why + ", удар " + String(out["side"])
	else:
		out["mode"] = "press"
		out["why"] = "соразмерный нажим (перевес ×%.1f)" % ratio
	# Башни и рудники — туши/пехота из остатка (у кулака остаток мал)
	_assign_buildings(pool, blds, tasks, sh["centre"], false, siege)
	if kulak:
		# Остальные ввязывают в бой соседей цели по флангам
		_assign_pin(pool, foes, tasks, out)
	else:
		_assign_press(pool, foes, tasks)
	# Лишняя пехота — на штурм вышек группами (ТЗ 12.11.2026, ручка hq_groups):
	# прежде вышки брали только туши в TOWER_R, и вся пехота шла в одну свалку
	if bool(ctx.get("groups", false)):
		_assign_towers_inf(pool, blds, tasks)
	# Кого не позвали — заслон на фланге, спать до угрозы; с прощупыванием
	# (ctx.probe) первые PROBE_MAX лишних идут щупать фланги чужого фронта
	var probe: bool = bool(ctx.get("probe", false))
	var probe_i := 0
	for e in pool:
		if probe and probe_i < PROBE_MAX:
			tasks[int(e["sid"])] = {"t": T_PROBE, "pt": _probe_point(sh, probe_i)}
			probe_i += 1
			continue
		tasks[int(e["sid"])] = {"t": T_HOLD, "pt": _hold_point(ctx, hold_i)}
		hold_i += 1
	if probe_i > 0:
		out["probe_n"] = probe_i
	return out

## Точка прощупывания k: поочерёдно лево/право от края чужого фронта, дальше
## с каждым рядом, и на PROBE_FWD_M вглубь за линию фронта
static func _probe_point(sh: Dictionary, k: int) -> Vector3:
	var lat: Vector3 = sh["lat"]
	var d: Vector3 = sh["dir"]
	var c: Vector3 = sh["centre"]
	var s: float = -1.0 if k % 2 == 0 else 1.0
	var row: int = k / 2
	var off: float = float(sh.get("width", 0.0)) * 0.5 + PROBE_SIDE_M + PROBE_ROW_M * float(row)
	return c + lat * s * off + d * PROBE_FWD_M

static func _plan_kulak(pool: Array, foes: Array, sh: Dictionary, wide: bool,
		rng: RandomNumberGenerator, tasks: Dictionary, out: Dictionary, ech0: Array) -> void:
	var side: String
	if wide:
		side = "L" if (rng == null or rng.randf() < 0.5) else "R"
	else:
		var r: float = rng.randf() if rng != null else 0.5
		side = "L" if r < 0.34 else ("C" if r < 0.67 else "R")
	var lat: Vector3 = sh["lat"]
	var c: Vector3 = sh["centre"]
	var tgt: Dictionary = {}
	var best := INF
	for f in foes:
		var l: float = ((f["c"] as Vector3) - c).dot(lat)
		var score: float = l if side == "L" else (-l if side == "R" else absf(l))
		if score < best:
			best = score; tgt = f
	var near_p := 0.0
	for f in foes:
		if (f["c"] as Vector3).distance_to(tgt["c"]) <= KULAK_NEAR_R:
			near_p += float(f["power"])
	var need: float = KULAK_POWER_K * near_p
	var got := 0.0
	# Эшелон 0 — туши (и тролли): все, сколько есть
	var at: Vector3 = tgt["c"]
	while true:
		var e: Dictionary = _take(pool, ech0, at)
		if e.is_empty():
			break
		tasks[int(e["sid"])] = {"t": T_KULAK, "foe": int(tgt["sid"]), "ech": 0}
		got += float(e["power"])
	# Эшелон 1 — конница и пехота до нужной силы
	while got < need:
		var e1: Dictionary = _take(pool, ["goblin_spearman", "gnoll", "warrior", "spearman", "goblin_rider", "*"], at)
		if e1.is_empty():
			break
		tasks[int(e1["sid"])] = {"t": T_KULAK, "foe": int(tgt["sid"]), "ech": 1}
		got += float(e1["power"])
	out["mode"] = "kulak"
	out["side"] = side
	out["kulak_foe"] = int(tgt["sid"])

## Вязать бой: по одному своему на каждый чужой отряд, кроме цели кулака
static func _assign_pin(pool: Array, foes: Array, tasks: Dictionary, out: Dictionary) -> void:
	var kf: int = int(out.get("kulak_foe", 0))
	for f in foes:
		if int(f["sid"]) == kf:
			continue
		var e: Dictionary = _take(pool, ["goblin_spearman", "gnoll", "spearman", "warrior", "goblin_rider", "*"], f["c"])
		if e.is_empty():
			return
		tasks[int(e["sid"])] = {"t": T_PIN, "foe": int(f["sid"])}

## Соразмерный нажим: самые сильные чужие — первыми; туши — на копейщиков
static func _assign_press(pool: Array, foes: Array, tasks: Dictionary) -> void:
	var order: Array = foes.duplicate()
	order.sort_custom(func(a, b): return float(a["power"]) > float(b["power"]))
	for f in order:
		var need: float = PRESS_K * float(f["power"])
		var got := 0.0
		var prefs: Array = ["big_goblin", "troll", "goblin_spearman", "gnoll", "*"] \
			if String(f["type"]) == "spearman" else ["goblin_spearman", "gnoll", "big_goblin", "goblin_rider", "*"]
		while got < need:
			var e: Dictionary = _take(pool, prefs, f["c"])
			if e.is_empty():
				return
			tasks[int(e["sid"])] = {"t": T_PRESS, "foe": int(f["sid"])}
			got += float(e["power"])

## Башни: по отряду туш на башню (пехота — если туш нет и all_in); рудник — пехоте
static func _assign_buildings(pool: Array, blds: Array, tasks: Dictionary, near: Vector3, all_in: bool,
		siege: Array) -> void:
	for b in blds:
		if (b["c"] as Vector3).distance_to(near) > TOWER_R and not all_in:
			continue
		var prefs: Array = siege.duplicate()
		if all_in:
			prefs.append("*")
		var e: Dictionary = _take(pool, prefs, b["c"])
		if e.is_empty():
			continue
		tasks[int(e["sid"])] = {"t": T_TOWER, "node": b["node"]}

## ═══ ГРУППЫ И СЕКТОРЫ ЗАХОДА (ТЗ 12.11.2026, п. 1, ручка hq_groups) ═══════
## Жалоба: «штаб собирает орду в монолитный ком, давящий в одну точку».
## План раздавал цели по чужим ОТРЯДАМ, но исполнение — прямой приказ атаки из
## центра волны: все шли одной дорогой и сливались в кучу у первого контакта.
## Теперь отряды с одной целью режутся на группы по GROUP_MAX, и у каждой
## группы свой СЕКТОР ЗАХОДА: точка via в VIA_M от цели, повёрнутая от оси
## «волна → цель» на угол из APPROACH_DEG (номер сектора — от младшего sid
## группы, чтобы пересмотр плана не перекидывал группу с фланга на фланг).
## Сначала марш к via, потом атака (исполнитель — GoblinAI._hq_via).
## Туши эшелона 0 идут прямо — они таран, а не группа.
const GROUP_MAX := 3
const VIA_M := 24.0
const APPROACH_DEG := [0.0, 45.0, -45.0, 80.0, -80.0, 25.0, -25.0]
## Вышек на пехоту: групп не больше стольких отрядов на вышку
const TOWER_INF_MAX := 2

static func spread_groups(tasks: Dictionary, mine: Array, foes: Array, ctx: Dictionary) -> int:
	var my_c: Vector3 = ctx.get("my_c", Vector3.ZERO)
	var foe_c: Dictionary = {}
	for f in foes:
		foe_c[int(f["sid"])] = f["c"]
	var by_tgt: Dictionary = {}       # ключ цели → [sid...]
	var tgt_c: Dictionary = {}
	for e in mine:
		var sid: int = int(e["sid"])
		var tv: Variant = tasks.get(sid)
		if tv == null:
			continue
		var t: Dictionary = tv
		var kind: String = String(t["t"])
		var key: String = ""
		var c := Vector3.INF
		if kind == T_KULAK or kind == T_PIN or kind == T_PRESS:
			if kind == T_KULAK and int(t.get("ech", 1)) == 0:
				continue
			var fs: int = int(t.get("foe", 0))
			if not foe_c.has(fs):
				continue
			key = "f%d" % fs
			c = foe_c[fs]
		elif kind == T_TOWER:
			var node: Variant = t.get("node")
			if node == null or not is_instance_valid(node):
				continue
			key = "b%d" % (node as Node).get_instance_id()
			var np: Vector3 = (node as Node3D).global_position
			c = Vector3(np.x, 0.0, np.z)
		else:
			continue
		if not by_tgt.has(key):
			by_tgt[key] = []
			tgt_c[key] = c
		(by_tgt[key] as Array).append(sid)
	var groups := 0
	for key in by_tgt:
		var sids: Array = by_tgt[key]
		sids.sort()
		var c: Vector3 = tgt_c[key]
		var base := Vector3(c.x - my_c.x, 0.0, c.z - my_c.z)
		if base.length() < 1.0:
			continue
		base = base.normalized()
		var i := 0
		var gk := 0
		while i < sids.size():
			var chunk: Array = sids.slice(i, i + GROUP_MAX)
			i += GROUP_MAX
			# Сектор — от младшего sid на цель плюс номер группы: группы одной
			# цели заходят с РАЗНЫХ сторон, и пересмотр плана их не перекидывает
			var ang: float = float(APPROACH_DEG[(int(sids[0]) + gk) % APPROACH_DEG.size()])
			gk += 1
			var d: Vector3 = base.rotated(Vector3.UP, deg_to_rad(ang))
			var via: Vector3 = c - d * VIA_M
			for s in chunk:
				var t2: Dictionary = tasks[int(s)]
				t2["via"] = via
				t2["grp"] = int(chunk[0])
			groups += 1
	return groups

## Пехота на вышки: каждой вышке из blds — до TOWER_INF_MAX отрядов (считая уже
## посланных туш), из того, что осталось в пуле после нажима
static func _assign_towers_inf(pool: Array, blds: Array, tasks: Dictionary) -> void:
	# По кругу: сначала по отряду на КАЖДУЮ вышку, потом добор до TOWER_INF_MAX —
	# иначе весь остаток уходил на первую вышку списка
	for level in range(1, TOWER_INF_MAX + 1):
		for b in blds:
			if String(b.get("kind", "")) != "tower":
				continue
			var have := 0
			for k in tasks:
				if String(tasks[k]["t"]) == T_TOWER and tasks[k].get("node") == b["node"]:
					have += 1
			if have >= level:
				continue
			var e: Dictionary = _take(pool, ["goblin_spearman", "gnoll", "big_goblin", "troll", "spearman", "warrior"], b["c"])
			if e.is_empty():
				return
			tasks[int(e["sid"])] = {"t": T_TOWER, "node": b["node"]}

## Лучники в тылу чужого фронта (дальше всех по оси удара); нет — {}
static func _rear_archers(foes: Array, sh: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var bd := -INF
	for f in foes:
		if String(f["type"]) != "archer":
			continue
		var a: float = ((f["c"] as Vector3) - (sh["centre"] as Vector3)).dot(sh["dir"])
		if a > bd:
			bd = a; best = f
	return best

## ═══ ПОЭТАПНЫЙ ВВОД (ТЗ 11.11.2026, четвёртое письмо) ═══════════════════════
## Жалоба по партии: «волна сваливается в единую кучу, конница вперемешку с
## пехотой». План выше раздаёт боевую задачу КАЖДОМУ отряду разом (волна 15
## партии: 3 якоря, 4 крыла и обход — все 8 отрядов одним тактом), а конница
## идёт вторым эшелоном «кулака» вместе с пехотой.
## stage() — фильтр поверх готового плана:
##   • ПОРЦИЯ: боевую задачу (KULAK/PIN/PRESS/TOWER и offensive из ctx)
##     сохраняют уже введённые (commit) и не больше HQ_DOSE новых; новая
##     порция — только когда прежняя вступила в бой (или ждёт дольше
##     HQ_DOSE_WAIT_SEC). Туши (эшелон 0) — первыми, дальше ближние к врагу;
##   • РЕЗЕРВ: остальным — HOLD рядами за центром своей армии (спят до
##     угрозы, как заслон), свою задачу получат следующей порцией;
##   • КОННИЦА отдельно: обход к лучникам в тылу остаётся; иначе ждёт на
##     фланге (HOLD), а когда чужой отряд связан боем — FLANK на самого
##     слабого из дерущихся («прорыв»), не больше HQ_CAV_STRIKE отрядов за план.
## commit — словарь стороны (sid → время ввода), живёт между планами.
## engaged — {sid: true} отрядов в бою (своих и чужих); now — часы стороны.
## Ответ: {new, active, reserve, cav_wait, cav_strike} — числа для лога
static var HQ_DOSE: int = 3
static var HQ_DOSE_WAIT_SEC: float = 25.0
static var HQ_CAV_STRIKE: int = 2
const RESERVE_BACK_M := 14.0
const RESERVE_ROW_M := 9.0
const RESERVE_SIDE_M := 11.0
const CAV_WAIT_SIDE_M := 30.0
## Щупы (T_PROBE) порцией не режутся: их и так не больше PROBE_MAX, и это та же
## «порция на фланги» из заказа (иначе qa_horde_file B1: лишние не щупают)
const OFFENSIVE := [T_KULAK, T_PIN, T_PRESS, T_TOWER]

static func stage(tasks: Dictionary, mine: Array, foes: Array, ctx: Dictionary,
		commit: Dictionary, engaged: Dictionary, now: float) -> Dictionary:
	var out := {"new": 0, "active": 0, "reserve": 0, "cav_wait": 0, "cav_strike": 0}
	if foes.is_empty() or mine.is_empty():
		return out
	var cav_types: Array = ctx.get("cav", ["goblin_rider"])
	var ech0: Array = ctx.get("ech0", ["big_goblin", "troll"])
	var off: Array = OFFENSIVE.duplicate()
	for x in ctx.get("offensive", []):
		off.append(x)
	var type_of: Dictionary = {}
	var pos_of: Dictionary = {}
	for e in mine:
		type_of[int(e["sid"])] = String(e["type"])
		pos_of[int(e["sid"])] = e["c"]
	# Выбывшие из волны из commit уходят
	for k in commit.keys():
		if not type_of.has(int(k)):
			commit.erase(k)
	var fc := Vector3.ZERO
	for f in foes:
		fc += (f["c"] as Vector3)
	fc /= float(foes.size())
	# Самый слабый из чужих, связанных боем, — цель прорыва конницы
	var breach: Dictionary = {}
	for f in foes:
		if engaged.has(int(f["sid"])) and (breach.is_empty() or float(f["power"]) < float(breach["power"])):
			breach = f
	# ── Конница: обход / ожидание на фланге / прорыв ──
	var cav_i := 0
	for e in mine:
		var sid: int = int(e["sid"])
		if not cav_types.has(String(e["type"])):
			continue
		var t: Variant = tasks.get(sid)
		if t != null and String((t as Dictionary)["t"]) == T_FLANK:
			continue                      # обход к лучникам — её дело
		if commit.has(sid):
			continue                      # уже брошена в прорыв — доводит
		if not breach.is_empty() and int(out["cav_strike"]) < HQ_CAV_STRIKE:
			tasks[sid] = {"t": T_FLANK, "foe": int(breach["sid"]), "pt": breach["c"]}
			commit[sid] = now
			out["cav_strike"] = int(out["cav_strike"]) + 1
		else:
			tasks[sid] = {"t": T_HOLD, "pt": _cav_wait_point(ctx, cav_i)}
			cav_i += 1
			out["cav_wait"] = int(out["cav_wait"]) + 1
	# ── Пехота и туши: порция ──
	var pending := 0
	for k in commit:
		if cav_types.has(String(type_of.get(int(k), ""))):
			continue
		if not engaged.has(int(k)) and now - float(commit[k]) < HQ_DOSE_WAIT_SEC:
			pending += 1
	var cand: Array = []
	for e in mine:
		var sid2: int = int(e["sid"])
		if cav_types.has(String(e["type"])):
			continue
		var t2: Variant = tasks.get(sid2)
		if t2 == null or not off.has(String((t2 as Dictionary)["t"])):
			continue
		if commit.has(sid2):
			out["active"] = int(out["active"]) + 1
			continue
		cand.append(e)
	# Туши — первыми, дальше ближние к центру чужого фронта
	cand.sort_custom(func(a, b):
		var ra: int = 0 if ech0.has(String(a["type"])) else 1
		var rb: int = 0 if ech0.has(String(b["type"])) else 1
		if ra != rb:
			return ra < rb
		return (a["c"] as Vector3).distance_squared_to(fc) < (b["c"] as Vector3).distance_squared_to(fc))
	var room: int = HQ_DOSE if pending == 0 else 0
	var res_i := 0
	for e in cand:
		var sid3: int = int(e["sid"])
		if room > 0:
			room -= 1
			commit[sid3] = now
			out["new"] = int(out["new"]) + 1
			out["active"] = int(out["active"]) + 1
		else:
			tasks[sid3] = {"t": T_HOLD, "pt": _reserve_point(ctx, res_i), "reserve": true}
			res_i += 1
			out["reserve"] = int(out["reserve"]) + 1
	return out

## Резерв: рядами по три за центром своей армии
static func _reserve_point(ctx: Dictionary, i: int) -> Vector3:
	var d: Vector3 = ctx.get("dir", Vector3.FORWARD)
	d = Vector3(d.x, 0.0, d.z).normalized() if Vector3(d.x, 0.0, d.z).length() > 0.01 else Vector3.FORWARD
	var lat := Vector3(-d.z, 0.0, d.x)
	var c: Vector3 = ctx.get("my_c", Vector3.ZERO)
	var col: int = i % 3
	var row: int = i / 3
	return c - d * (RESERVE_BACK_M + RESERVE_ROW_M * float(row)) + lat * (float(col - 1) * RESERVE_SIDE_M)

## Конница ждёт на флангах: поочерёдно лево/право, дальше заслонов
static func _cav_wait_point(ctx: Dictionary, i: int) -> Vector3:
	var d: Vector3 = ctx.get("dir", Vector3.FORWARD)
	d = Vector3(d.x, 0.0, d.z).normalized() if Vector3(d.x, 0.0, d.z).length() > 0.01 else Vector3.FORWARD
	var lat := Vector3(-d.z, 0.0, d.x)
	var s: float = -1.0 if i % 2 == 0 else 1.0
	var c: Vector3 = ctx.get("my_c", Vector3.ZERO)
	return c + lat * s * (CAV_WAIT_SIDE_M + 10.0 * float(i / 2)) - d * HOLD_BACK_M

## Точка заслона: поочерёдно лево/право от центра своей армии, чуть назад
static func _hold_point(ctx: Dictionary, i: int) -> Vector3:
	var d: Vector3 = ctx.get("dir", Vector3.FORWARD)
	d = Vector3(d.x, 0.0, d.z).normalized() if Vector3(d.x, 0.0, d.z).length() > 0.01 else Vector3.FORWARD
	var lat := Vector3(-d.z, 0.0, d.x)
	var s: float = -1.0 if i % 2 == 0 else 1.0
	var row: int = i / 2
	var c: Vector3 = ctx.get("my_c", Vector3.ZERO)
	return c + lat * s * (HOLD_SIDE_M + 8.0 * float(row)) - d * HOLD_BACK_M
