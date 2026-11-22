extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## ПРОСТОЙ ШТАБ КРАСНОГО (ТЗ 21.11.2026, ручка perf_config.red_hq_simple)
## ═══════════════════════════════════════════════════════════════════════════
## «Красный строит отряды (по 1-2), расставляет формацию у базы и выдаёт ОДИН
## приказ через [A] на точку интереса. Пока приказ не выполнен — никаких
## повторных приказов и пересчётов. Пришли — встали, держат позицию (оборона),
## бьют тех, кто рядом, ждут следующего приказа.»
##
## Вместо ролей (guard/field/line/patrol/recap/flank/kite/mine/raid/hunt),
## ответного удара, тактики (RedTactics) и блока волны (RedFront) — три
## состояния отряда:
##   MUSTER — новобранец: ОДИН приказ на место в строю у базы, стойка «Защита»;
##   MARCH  — [A] на точку (марш с боем ведёт SquadCommander, как у игрока);
##   HOLD   — дошёл: «Защита» на месте, приказов нет.
## Экономику, стройку, найм, кузницу и охрану базы (HomeGuard) ведёт EnemyAI как
## прежде. Точки по порядку: пень → брод → два рудника → база игрока → база орды.
## Точка «взята», когда на ней стоит наш отряд и в радиусе нет врага (пень —
## когда логово снесено). Занятая врагом точка с нашими на ней — подкрепление
## получает первым. Взятые точки держит по одному отряду, остальные идут дальше.

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")

const ST_MUSTER := 0
const ST_MARCH := 1
const ST_HOLD := 2

## Сбор у базы: в столько метров от замка в сторону ближайшей цели
const MUSTER_DIST := 26.0
## Шаг между отрядами на сборе (поперёк курса)
const MUSTER_STEP := 14.0
## Сколько отрядов уходит одним приказом и сколько ждать неполной пачки
const BATCH := 2
const BATCH_WAIT_SEC := 60.0
## Финальный штурм (база игрока/орды) — не меньше стольких отрядов разом
const FINAL_MIN := 4
## Радиус точки: враг ближе — точка занята; наш отряд ближе — точку держит
const OBJ_R := 30.0
## Отряд стоит дальше этого от своей точки — «отбился»: в следующую отправку
const STRAY_R := 45.0
## Потолок рабочих в режиме штаба (ТЗ: «условно до ~100»)
const WORKER_LIMIT := 100
## Отряд дальше этого от замка при первом взгляде штаба — уже в поле
const ADOPT_R := 60.0
var adopted: int = 0
var _log_t: float = -1.0e9

var ai = null            # EnemyAI
## sid реестра → {"st", "obj", "t", "slot"}
var state: Dictionary = {}
var _muster_since: float = -1.0
## Точки: [{"kind", "pos", "node"}] — строятся один раз, узлы перечитываются
var _objs: Array = []
## Счётчики для стендов и отчёта
var orders_given: int = 0
var launches: int = 0
var arrivals: int = 0

func reset() -> void:
	state = {}
	_objs = []
	_muster_since = -1.0
	orders_given = 0
	launches = 0
	arrivals = 0

static func on() -> bool:
	return _Opt.red_hq_simple

func _sc():
	var sm = ai.main.get("selection_manager")
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return null
	return sm.squad_commander()

## ── ТОЧКИ ИНТЕРЕСА ─────────────────────────────────────────────────────────
func _build_objs() -> void:
	_objs = []
	var lair: Node3D = ai.red.own_lair()
	if lair != null:
		_objs.append({"kind": "lair", "pos": lair.global_position, "node": lair})
	if ai.main.has_method("ford_point"):
		_objs.append({"kind": "ford", "pos": ai.main.ford_point(), "node": null})
	var mines: Array = []
	for grp in ["neutral_buildings", "player_buildings", "enemy_buildings"]:
		for b in ai.main.get_tree().get_nodes_in_group(grp):
			if b != null and is_instance_valid(b) and b is Mine and not (b as Building).target_gone():
				mines.append(b)
	var home: Vector3 = ai._home_pos
	mines.sort_custom(func(a, b): return home.distance_squared_to((a as Node3D).global_position) \
		< home.distance_squared_to((b as Node3D).global_position))
	for i in range(mini(2, mines.size())):
		_objs.append({"kind": "mine", "pos": (mines[i] as Node3D).global_position, "node": mines[i]})
	_objs.append({"kind": "player", "pos": Vector3.INF, "node": null})
	_objs.append({"kind": "goblin", "pos": Vector3.INF, "node": null})

func _obj_pos(i: int) -> Vector3:
	var o: Dictionary = _objs[i]
	match String(o["kind"]):
		"player":
			return ai._player_base_pos()
		"goblin":
			var g: Vector3 = ai._goblin_base_pos()
			return g if g != Vector3.ZERO else Vector3.INF
	return o["pos"]

## Ближайшая точка (не финальная) или -1
func _nearest_obj(p: Vector3) -> int:
	var best: int = -1
	var bd: float = INF
	for i in range(_objs.size()):
		if _final(i):
			continue
		var q: Vector3 = _obj_pos(i)
		if q == Vector3.INF:
			continue
		var d: float = Vector2(q.x - p.x, q.z - p.z).length()
		if d < bd:
			bd = d
			best = i
	return best

func _final(i: int) -> bool:
	var k: String = String((_objs[i] as Dictionary)["kind"])
	return k == "player" or k == "goblin"

func _foe_near(p: Vector3) -> bool:
	return GameManager.unit_grid.enemy_at(p, OBJ_R, Constants.FACTION_ENEMY) != null

func _holders(i: int) -> Array:
	var out: Array = []
	for sid in state:
		var e: Dictionary = state[sid]
		if int(e["st"]) == ST_HOLD and int(e["obj"]) == i:
			out.append(int(sid))
	return out

func _taken(i: int) -> bool:
	var o: Dictionary = _objs[i]
	# Пень: снесён — взят; стоит, но троллей у него нет и наш отряд там —
	# тоже взят (иначе вся армия навечно уходила бы к живучему пню)
	if String(o["kind"]) == "lair" and ai.red.own_lair() == null:
		return true
	if _final(i):
		return false
	return not _holders(i).is_empty() and not _foe_near(_obj_pos(i))

## ── ТАКТ ШТАБА (раз в THINK_INTERVAL, из EnemyAI._tick_c) ──────────────────
func tick(castle: Castle, peace: bool) -> void:
	if _objs.is_empty():
		_build_objs()
	var sc = _sc()
	# 1) состав: отряды реестра у EnemyAI
	var live: Dictionary = {}
	for s in ai.squads:
		var sq: Dictionary = s
		var mem: Array = sq["members"]
		if mem.is_empty() or not is_instance_valid(mem[0]):
			continue
		var sid: int = (mem[0] as Unit).squad_id
		if sid <= 0:
			continue
		live[sid] = sq
	for sid0 in state.keys():
		if not live.has(sid0):
			state.erase(sid0)
	# 2) новые — на сбор; дошедшие [A] — на удержание
	var muster: Array = []
	for sid in live:
		var e: Variant = state.get(sid)
		if e == null:
			# Отряд в поле (загрузка сейва, включение ручки на ходу) — домой
			# его не гоним: он держит ближайшую точку, приказа нет
			var c0: Vector2 = GameManager.squad_centre_xz(sid)
			if c0 != Vector2.INF and Vector2(c0.x - castle.global_position.x, c0.y - castle.global_position.z).length() > ADOPT_R:
				state[sid] = {"st": ST_HOLD, "obj": _nearest_obj(Vector3(c0.x, 0.0, c0.y)), "t": ai.clock}
				adopted += 1
				continue
			_order_muster(sid, live[sid], castle, muster.size())
			muster.append(sid)
			continue
		var st: int = int((e as Dictionary)["st"])
		if st == ST_MARCH:
			if sc == null or not bool(sc.is_attack_moving(sid)):
				_to_hold(sid, live[sid], e)
		elif st == ST_MUSTER:
			muster.append(sid)
		elif st == ST_HOLD:
			# Унесённый боем далеко от точки — в следующую отправку (без приказа)
			var oi: int = int((e as Dictionary)["obj"])
			var c: Vector2 = GameManager.squad_centre_xz(sid)
			var op: Vector3 = _obj_pos(oi) if oi >= 0 and oi < _objs.size() else Vector3.INF
			if oi < 0 or op == Vector3.INF or (c != Vector2.INF and Vector2(op.x - c.x, op.z - c.y).length() > STRAY_R):
				muster.append(sid)
	if ai.clock - _log_t >= 60.0:
		_log_t = ai.clock
		var nm: int = 0
		var nmar: int = 0
		var nh: int = 0
		for e2 in state.values():
			match int((e2 as Dictionary)["st"]):
				ST_MUSTER: nm += 1
				ST_MARCH: nmar += 1
				ST_HOLD: nh += 1
		var g: int = _pick_goal()
		print("[ШТАБ КРАСНОГО] t=%d сбор %d, марш %d, держат %d; цель %s; приказов %d, отправок %d, дошли %d, принято с поля %d" % [
			int(ai.clock), nm, nmar, nh, String((_objs[g] as Dictionary)["kind"]) if g >= 0 else "-",
			orders_given, launches, arrivals, adopted])
	if peace or sc == null:
		return
	# 3) пачка: куда и кем
	if muster.is_empty():
		_muster_since = -1.0
		return
	if _muster_since < 0.0:
		_muster_since = ai.clock
	var goal: int = _pick_goal()
	if goal < 0:
		return
	var need: int = FINAL_MIN if _final(goal) else BATCH
	var waited: bool = ai.clock - _muster_since >= BATCH_WAIT_SEC
	var pool: Array = muster.duplicate()
	# Финал и продвижение: держащие взятые точки (кроме одного) идут тоже
	if _final(goal) or goal > 0:
		for i in range(goal):
			var h: Array = _holders(i)
			if _taken(i) and h.size() > 1:
				for j in range(1, h.size()):
					pool.append(h[j])
	if pool.size() < need and not (waited and not _final(goal) and pool.size() >= 1):
		return
	_launch(pool, goal, sc)
	_muster_since = -1.0

## Цель отправки: занятая врагом точка с нашими на ней — подкрепление; иначе
## первая не взятая точка по порядку
func _pick_goal() -> int:
	for i in range(_objs.size()):
		if _final(i):
			continue
		if not _holders(i).is_empty() and _foe_near(_obj_pos(i)):
			return i
	for i in range(_objs.size()):
		if _obj_pos(i) == Vector3.INF:
			continue
		if not _taken(i):
			return i
	return -1

## ── ПРИКАЗЫ (каждый — ровно один на смену состояния) ───────────────────────
func _order_muster(sid: int, sq: Dictionary, castle: Castle, idx: int) -> void:
	var home: Vector3 = castle.global_position
	var to: Vector3 = Vector3.FORWARD
	if not _objs.is_empty():
		var p0: Vector3 = _obj_pos(0)
		if p0 != Vector3.INF:
			to = p0 - home
	to.y = 0.0
	to = to.normalized() if to.length() > 0.1 else Vector3.FORWARD
	var right := Vector3(-to.z, 0.0, to.x)
	var n_m: int = 0
	for s2 in state.values():
		if int((s2 as Dictionary)["st"]) == ST_MUSTER:
			n_m += 1
	var k: int = n_m + idx
	var lat: float = float((k % 5) - 2) * MUSTER_STEP
	var depth: float = float(k / 5) * 10.0
	var at: Vector3 = home + to * (MUSTER_DIST - depth) + right * lat
	at = GameManager.squad_inside(at, 8.0)
	at.y = 0.0
	_march_squad(sid, sq, at, to, _UCfg.STANCE_DEFENSE, null)
	state[sid] = {"st": ST_MUSTER, "obj": -1, "t": ai.clock}

func _launch(pool: Array, goal: int, sc) -> void:
	var dest: Vector3 = _obj_pos(goal)
	dest.y = 0.0
	var n: int = pool.size()
	var c := Vector3.ZERO
	var cn: int = 0
	for sid in pool:
		var cc: Vector2 = GameManager.squad_centre_xz(int(sid))
		if cc != Vector2.INF:
			c += Vector3(cc.x, 0.0, cc.y)
			cn += 1
	if cn > 0:
		c /= float(cn)
	var to: Vector3 = dest - c
	to.y = 0.0
	to = to.normalized() if to.length() > 0.1 else Vector3.FORWARD
	var right := Vector3(-to.z, 0.0, to.x)
	for i in range(n):
		var sid: int = int(pool[i])
		var sq: Variant = _sq_of(sid)
		if sq == null:
			continue
		var lat: float = (float(i) - float(n - 1) * 0.5) * MUSTER_STEP
		var at: Vector3 = dest + right * lat
		_march_squad(sid, sq, at, to, _UCfg.STANCE_ATTACK, sc)
		state[sid] = {"st": ST_MARCH, "obj": goal, "t": ai.clock}
	launches += 1

func _to_hold(sid: int, sq: Dictionary, e: Dictionary) -> void:
	e["st"] = ST_HOLD
	e["t"] = ai.clock
	arrivals += 1
	var ch := false
	for m in (sq["members"] as Array):
		if is_instance_valid(m) and not (m as Unit).is_dead() and String((m as Unit).stance) != _UCfg.STANCE_DEFENSE:
			(m as Unit).set_stance(_UCfg.STANCE_DEFENSE)
			ch = true
	if ch:
		GameManager.on_squad_stance(sid, _UCfg.STANCE_DEFENSE)

func _sq_of(sid: int) -> Variant:
	for s in ai.squads:
		var mem: Array = (s as Dictionary)["members"]
		if not mem.is_empty() and is_instance_valid(mem[0]) and (mem[0] as Unit).squad_id == sid:
			return s
	return null

## Марш отряда строем к точке: разметка кирпичом по курсу, раздача — очередью
## командира [A] (бюджет на кадр, без горба). sc != null — это [A]: отряд
## ставится на учёт командира, и бой по пути ведёт он
func _march_squad(sid: int, sq: Dictionary, at: Vector3, course: Vector3, stance: String, sc) -> void:
	var alive: Array = []
	for m in (sq["members"] as Array):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			alive.append(m)
	if alive.is_empty():
		return
	var uid: String = String(sq.get("type", (alive[0] as Unit).stat_id))
	for m2 in alive:
		if String((m2 as Unit).stance) != stance:
			(m2 as Unit).set_stance(stance)
	GameManager.on_squad_stance(sid, stance)
	var cols: int = maxi(1, mini(ai._squad_cols(uid, alive.size()), alive.size()))
	var sp: float = ai._squad_spacing(uid)
	var right := Vector3(-course.z, 0.0, course.x)
	var slots: Array = []
	for i in range(alive.size()):
		var col: int = i % cols
		var row: int = i / cols
		slots.append(at + right * ((float(col) - float(cols - 1) * 0.5) * sp) - course * (float(row) * sp))
	GameManager.squad_set_formation(sid, slots, course, false)
	var scm = sc if sc != null else _sc()
	if sc != null:
		sc._register_am({sid: true}, at, false, false)
	if scm != null:
		scm._march_to_slots(alive, slots, course, false)
	else:
		for i2 in range(alive.size()):
			(alive[i2] as Unit).command_move(slots[i2], false, course)
	orders_given += 1
