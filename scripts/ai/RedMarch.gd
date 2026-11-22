extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## МАРШ ВОЛНЫ КРАСНЫХ ПРИВАЛАМИ (ТЗ 31.10.2026, «главная мысль», ручка
## perf_config.ai_wave_stages)
## ═══════════════════════════════════════════════════════════════════════════
## Тот же порядок, что у орды (scripts/goblin/WaveMarch.gd), но для красного
## ИИ: волна штурма идёт к цели этапами — выход с базы, подступ к броду, за
## бродом — и на каждом привале встаёт ВСЕМ боевым порядком (план волны
## EnemyAI._command_squads переносится на точку привала целиком: ряды, крылья
## и разнос родов сохраняются). Дальше — когда собрались все (центр каждого
## отряда ближе HALT_ARRIVE_R к своему месту) и простояли RED_HALT_MIN_SEC,
## либо вышел срок этапа. Скан — по центру волны раз в такт ИИ: игрок ближе
## CONTACT_R — привалы снимаются, волна развёртывается к цели.
## Числа — блок HALT_* в spawn_config (общие с ордой) и RED_HALT_MIN_SEC.

const _Spawn := preload("res://scripts/spawn_config.gd")

## Стоянка на привале после сбора всех, с
const RED_HALT_MIN_SEC := 5.0

var ai = null                    # EnemyAI
var legs: Array = []
var leg: int = -1
var leg_t: float = 0.0
var leg_len: float = 0.0
var gather_t: float = -1.0
var launched: bool = false
var active: bool = false
# Счётчики стендам
var launches: int = 0
var halts_done: int = 0
var halts_timeout: int = 0
var contacts: int = 0
## Номер привала у брода (последний из ford_route), -1 — брода на пути нет
var ford_leg: int = -1
## Род привала: 0 выход с базы, 1 подступ к броду, 2 за бродом (эшелоны)
var leg_kinds: Array = []
## Откуда шёл текущий этап (курс эшелонов)
var leg_from: Vector3 = Vector3.ZERO
## Счётчик стендам: этапов, разведённых эшелонами
var echelon_stages: int = 0

func reset() -> void:
	legs = []
	leg = -1
	launched = false
	active = false
	gather_t = -1.0

func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

## Выход волны: привалы от центра волны к цели
func launch(wave_c: Vector3, target: Vector3) -> void:
	launched = true
	launches += 1
	legs = []
	var dir0: Vector3 = target - wave_c
	dir0.y = 0.0
	if dir0.length() < 1.0:
		active = false
		return
	dir0 = dir0.normalized()
	var raw: Array = [wave_c + dir0 * _Spawn.HALT_EXIT_DIST]
	var raw_kind: Array = [0]
	var main = ai.main
	if main != null and main.has_method("ford_route"):
		var fr: Array = main.call("ford_route", wave_c, target, 0.0)
		if fr.size() == 2:
			var a: Vector3 = fr[0]
			var b: Vector3 = fr[1]
			var across: Vector3 = b - a
			across.y = 0.0
			across = across.normalized() if across.length() > 0.1 else dir0
			raw.append(a - across * _Spawn.HALT_FORD_APPROACH)
			raw.append(b + across * _Spawn.HALT_FORD_EXIT)
			raw_kind.append(1)
			raw_kind.append(2)
	var prev: Vector3 = wave_c
	var stage_r: float = _Spawn.WAVE_STAGE_DIST + _Spawn.HALT_MIN_GAP * 0.5
	ford_leg = -1
	leg_kinds = []
	for ri in range(raw.size()):
		var q: Vector3 = raw[ri]
		var dq: float = _flat(q - target)
		if _flat(q - prev) < _Spawn.HALT_MIN_GAP or dq >= _flat(prev - target) or dq < stage_r:
			continue
		legs.append(GameManager.land_target(q))
		leg_kinds.append(int(raw_kind[ri]))
		prev = q
		if ri >= 1:
			ford_leg = legs.size() - 1
	active = not legs.is_empty()
	if active:
		_next(wave_c, 0)

func _next(from: Vector3, li: int) -> void:
	leg = li
	leg_from = from
	leg_t = ai.clock
	gather_t = -1.0
	if leg >= legs.size():
		active = false
		return
	leg_len = _flat((legs[leg] as Vector3) - from)

## Подменить цели плана волны точками привала; plan — [sq, tgt, uid]
func stage(plan: Array, target_pos: Vector3, wave_c: Vector3) -> void:
	if not active or leg < 0 or leg >= legs.size():
		return
	if wave_c != Vector3.ZERO:
		var foe = ai._nearest_player_target(wave_c, _Spawn.CONTACT_R)
		# Враг за рекой до перехода брода — не контакт (ТЗ 03.11.2026, п. 4):
		# волна переходит брод привалами и разворачивается с чужого берега
		if foe != null and is_instance_valid(foe) and not _across(wave_c, (foe as Node3D).global_position):
			contacts += 1
			active = false
			return
	var p: Vector3 = legs[leg]
	var shift: Vector3 = p - target_pos
	shift.y = 0.0
	var all_in := true
	var ech: bool = _OptRM.red_echelons and plan.size() >= _Spawn.ECHELON_MIN_SQUADS
	# Блок волны (ТЗ 20.11.2026, red_front_block): на привале — кирпич вокруг
	# точки привала лицом по ходу этапа; эшелоны и сдвиг плана не нужны
	var blk: bool = _OptRM.red_front_block and ai.front != null
	if blk:
		var ld: Vector3 = p - leg_from
		ld.y = 0.0
		if ld.length() < 1.0:
			ld = p - wave_c
			ld.y = 0.0
		ai.front.layout(plan, p, ld)
		ech = true
	elif ech:
		_echelon_targets(plan, p)
	for e in plan:
		var t: Vector3 = e[1] if ech else GameManager.land_target((e[1] as Vector3) + shift)
		e[1] = t
		var c: Vector3 = ai._squad_centroid((e[0] as Dictionary)["members"])
		if c == Vector3.ZERO or _flat(c - t) > _Spawn.HALT_ARRIVE_R:
			all_in = false
	if all_in and gather_t < 0.0:
		gather_t = ai.clock
	var over: bool = ai.clock - leg_t > _Spawn.HALT_LEG_BASE_SEC + leg_len / _Spawn.HALT_LEG_SPEED
	if (all_in and ai.clock - gather_t >= RED_HALT_MIN_SEC) or over:
		if all_in:
			halts_done += 1
		else:
			halts_timeout += 1
		_next(p, leg + 1)

## ── ЭШЕЛОНЫ КРАСНОЙ ВОЛНЫ (ТЗ 03.11.2026, шестое письмо, ручка red_echelons)
## Тот же порядок, что у орды (WaveMarch._echelon_points): волна от
## ECHELON_MIN_SQUADS отрядов — ECHELON_N эшелонов, роды поровну; на выходе
## с базы и за бродом — полосы поперёк курса через ECHELON_LANE_GAP (центр,
## лево, право), у подступа к броду — колонна через ECHELON_DEPTH (брод по
## очереди). Внутри эшелона — блок по ECHELON_COLS: пехота впереди, стрелки
## сзади; центр снимается с леса, места — на проходимое и разводятся
const _WM := preload("res://scripts/goblin/WaveMarch.gd")
const _OptRM := preload("res://scripts/perf_config.gd")

static func _rank_of(uid: String) -> int:
	return 1 if uid == "archer" or uid == "monk" else 0

func _echelon_targets(plan: Array, p: Vector3) -> void:
	var dir: Vector3 = p - leg_from
	dir.y = 0.0
	if dir.length() < 1.0:
		dir = Vector3(0.0, 0.0, 1.0)
	dir = dir.normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	var kind: int = int(leg_kinds[leg]) if leg < leg_kinds.size() else 0
	var n_e: int = _Spawn.ECHELON_N
	# Роды поровну: по родам в порядке плана, номер эшелона — по кругу
	var by_uid: Dictionary = {}
	var uids: Array = []
	for e in plan:
		var u: String = String(e[2])
		if not by_uid.has(u):
			by_uid[u] = []
			uids.append(u)
		(by_uid[u] as Array).append(e)
	var groups: Array = []
	for _g in range(n_e):
		groups.append([])
	var k := 0
	for u in uids:
		for e in (by_uid[u] as Array):
			(groups[k % n_e] as Array).append(e)
			k += 1
	var mid: float = float(n_e - 1) * 0.5
	var taken: Dictionary = {}
	var idx := 0
	for g in range(n_e):
		var grp: Array = groups[g]
		if grp.is_empty():
			continue
		grp.sort_custom(func(a, b): return _rank_of(String(a[2])) < _rank_of(String(b[2])))
		var c: Vector3
		if kind == 1:
			c = p - dir * float(g) * _Spawn.ECHELON_DEPTH
		else:
			var lane: int = [1, 0, 2][g] if n_e == 3 else g
			c = p + side * (float(lane) - mid) * _Spawn.ECHELON_LANE_GAP
		var gap: float = _Spawn.HALT_GAP_MIN
		for e in grp:
			gap = maxf(gap, ai._screen_step_for(String(e[2])))
		var cols: int = mini(_Spawn.ECHELON_COLS, grp.size())
		var rows: int = int(ceil(float(grp.size()) / float(maxi(cols, 1))))
		c = GameManager.squad_fit_open(GameManager.land_target(c), dir,
			float(cols) * gap * 0.5, float(rows) * gap)
		for i in range(grp.size()):
			var row: int = i / cols
			var n_row: int = mini(cols, grp.size() - row * cols)
			var lat: Array = _WM._centre_out(n_row)
			var q: Vector3 = c + side * float(lat[i % cols]) * gap - dir * float(row) * gap
			q = GameManager.slot_open(GameManager.land_target(q))
			q = _WM._apart(q, taken, dir, gap)
			taken[idx] = q
			idx += 1
			(grp[i] as Array)[1] = q
	echelon_stages += 1

## Цель на другом берегу, а привал за бродом ещё впереди (ручка wave_ford_cross)
func _across(a: Vector3, b: Vector3) -> bool:
	if not preload("res://scripts/perf_config.gd").wave_ford_cross or leg > ford_leg:
		return false
	var main = ai.main
	if main == null or not main.has_method("ford_route"):
		return false
	return (main.call("ford_route", a, b, 0.0) as Array).size() == 2

## Точка текущего привала (Vector3.INF — привалов нет)
func halt_point() -> Vector3:
	if not active or leg < 0 or leg >= legs.size():
		return Vector3.INF
	return legs[leg]
