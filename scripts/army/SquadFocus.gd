extends RefCounted
## ═══════════════════════════════════════════════════════════════════════
## ОТРЯДНЫЙ ФОКУС (ТЗ 18.11.2026, письмо «отряд против отряда», ручка
## perf_config.squad_focus). Цель у ОТРЯДА — чужой отряд, а не у каждого бойца
## своя:
##   • первый контакт (или приказ атаки на отряд) делает чужой отряд общей целью;
##   • боец без приказа игрока цель ВНЕ общей не берёт — кроме того, кто уже на
##     длине его оружия (развернулся и отбивается на месте);
##   • ответ на удар всем отрядом (контратака) идёт только по общей цели;
##   • свободные бойцы добираются из общей цели раз в MOB_MS, отставшие
##     ускоряются (CATCHUP_MULT), чтобы войти в бой вместе с отрядом;
##   • reconnect() — сброс цели, шаг к центру отряда и цель заново; звавшее
##     его лечение бега на месте (SquadProbes._rip_note) снято 23.11.2026.
## Рода — KINDS (пехота и стрелки людей и орды). Конница, гиганты, гноллы,
## монахи, рабочие и одиночки живут по-прежнему.
## Владелец записей — этот объект (GameManager.focus); в отряде ничего не лежит.

const _Opt := preload("res://scripts/perf_config.gd")

## Стрелков нет намеренно: стрелок бьёт то, что достаёт (у туши дальность огня
## больше attack_range — фокус глушил лучников: «молчат» 67 → 138 эпизодов)
const KINDS := {"spearman": true, "warrior": true, "swordsman": true, "goblin_spearman": true}
## Чужой не из общей цели берётся, только если он ближе длины оружия + это
const SELF_DEF_M := 1.2
## Общая цель снимается: центры дальше DROP_R (+ дальность оружия), никто из
## отряда не держал цель из неё IDLE_MS, чужой отряд выбит
const DROP_R := 26.0
const IDLE_MS := 5000
const CHECK_MS := 500
## Добор свободных бойцов и подгон отставших
const MOB_MS := 1500
const TICK_PER_FRAME := 6
const CATCHUP_LAG_M := 3.0
const CATCHUP_MS := 1600
const CATCHUP_MULT := 1.3

## sid → [чужой sid, game_ms взятия, game_ms последнего касания, срок проверки, срок добора]
var _f: Dictionary = {}
var _keys: Array = []
var _ki: int = 0

# Счётчики (зонд order_stats, стенды)
var sets: int = 0
var refuses: int = 0
var self_defs: int = 0
var drops: int = 0
var mobs: int = 0
var catchups: int = 0
var reconnects: int = 0
var counter_blocks: int = 0

func reset() -> void:
	_f.clear()
	_keys.clear()
	_ki = 0
	sets = 0; refuses = 0; self_defs = 0; drops = 0; mobs = 0; catchups = 0
	reconnects = 0; counter_blocks = 0

func clear(sid: int) -> void:
	if _f.erase(sid):
		drops += 1

## Действующая общая цель отряда (чужой sid) или 0. Проверка — раз в CHECK_MS
func of(sid: int) -> int:
	var rv: Variant = _f.get(sid)
	if rv == null:
		return 0
	var r: Array = rv
	var now: int = Unit.game_ms()
	if now >= int(r[3]):
		r[3] = now + CHECK_MS
		if not _valid(sid, r, now):
			_f.erase(sid)
			drops += 1
			return 0
	return int(r[0])

func _valid(sid: int, r: Array, now: int) -> bool:
	var fs: int = int(r[0])
	var fsq: Variant = GameManager.squads.get(fs)
	if fsq == null or not GameManager.squads.has(sid):
		return false
	# Жив и не бежит: разбитый (паника, отход) отряд общей целью не остаётся —
	# за бегущим не гонятся
	var alive: bool = false
	for m in (fsq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() 				and not (m as Unit)._panicked and not (m as Unit).retreating:
			alive = true
			break
	if not alive:
		return false
	if now - int(r[2]) > IDLE_MS:
		return false
	var a: Vector2 = GameManager.squad_centre_xz(sid)
	var b: Vector2 = GameManager.squad_centre_xz(fs)
	if not a.is_finite() or not b.is_finite():
		return false
	var lim: float = DROP_R + float(r[5])
	return a.distance_squared_to(b) <= lim * lim

func _take(sid: int, fs: int, rng: float) -> void:
	var now: int = Unit.game_ms()
	_f[sid] = [fs, now, now, now + CHECK_MS, now, rng]
	sets += 1

## Вправе ли боец взять цель t. forced — приказ (игрок, план ИИ, «вольно»):
## он и назначает общую цель. Зовёт Unit.command_attack
func admit(u: Unit, t: Unit, forced: bool) -> bool:
	var ts: int = t.squad_id
	var sid: int = u.squad_id
	if ts <= 0:
		return true
	var f: int = of(sid)
	if forced or f == 0:
		if f != ts:
			_take(sid, ts, u.attack_range)
		else:
			_touch(sid)
		return true
	if ts == f:
		_touch(sid)
		return true
	# Чужой не из общей цели: отбиваемся, только если он на длине оружия
	var up: Vector3 = u.position if u._local_xform else u.global_position
	var tp: Vector3 = t.position if t._local_xform else t.global_position
	var dx: float = tp.x - up.x
	var dz: float = tp.z - up.z
	var lim: float = u.attack_range + SELF_DEF_M
	if dx * dx + dz * dz <= lim * lim:
		self_defs += 1
		return true
	refuses += 1
	return false

func _touch(sid: int) -> void:
	var rv: Variant = _f.get(sid)
	if rv != null:
		(rv as Array)[2] = Unit.game_ms()

## Контратака всем отрядом — только по общей цели (GameManager.squad_counter_charge)
func counter_ok(sid: int, threat: Node3D) -> bool:
	var f: int = of(sid)
	if f == 0 or not (threat is Unit):
		return true
	if (threat as Unit).squad_id == f:
		return true
	counter_blocks += 1
	return false

## Такт: по TICK_PER_FRAME отрядов с общей целью за физкадр
func tick() -> void:
	if _f.is_empty():
		return
	var now: int = Unit.game_ms()
	for _i in range(TICK_PER_FRAME):
		if _ki >= _keys.size():
			_keys = _f.keys()
			_ki = 0
			return
		var sid: int = int(_keys[_ki])
		_ki += 1
		var rv: Variant = _f.get(sid)
		if rv == null:
			continue
		var r: Array = rv
		if now < int(r[4]):
			continue
		r[4] = now + MOB_MS
		if of(sid) == 0:
			continue
		_mobilize(sid, int(r[0]), r, now)

func _mobilize(sid: int, fs: int, r: Array, now: int) -> void:
	# Отряд мог быть распущен проверкой выше (squad_centre_xz → состав пуст)
	var sqv: Variant = GameManager.squads.get(sid)
	if sqv == null:
		_f.erase(sid)
		return
	var sq: Dictionary = sqv
	# Поводок погони сорван — отряд собирается, добора нет до конца остывания
	if now < int(sq.get("chase_cd_ms", 0)):
		return
	var fc: Vector2 = GameManager.squad_centre_xz(fs)
	if not fc.is_finite():
		return
	var men: Array = []
	var ds: Array = []
	var free := 0
	var lead: Unit = null
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned or u._panicked or u.retreating:
			continue
		if lead == null:
			lead = u
		var p: Vector3 = u.position if u._local_xform else u.global_position
		men.append(u)
		ds.append(Vector2(p.x, p.z).distance_to(fc))
		var t = u.attack_target
		if t == null or not is_instance_valid(t):
			free += 1
		elif t is Unit and (t as Unit).squad_id == fs:
			r[2] = now
	if lead == null:
		return
	# Стоящих в «Защите», идущих по приказу игрока и марш [A] не трогаем: у
	# них свой хозяин (стойка, игрок, командир [A])
	if lead._stance_holds_ground() or lead.player_order_active() or lead._disengaging \
			or GameManager.am_marching.has(sid):
		return
	# Приказ игрока проверяется у ВСЕХ, а не у первого живого (партия .exe
	# 27.11.2026: «attack_over_move, вызов squad_focus» — 75 бойцов ушли с хода:
	# у первого замок приказа истёк/не дошёл очередью, остальные ещё шли)
	if _Opt.focus_order_all:
		for m in men:
			if (m as Unit).player_order_active():
				return
	# Пеший отряд игрока за конницей добором не гоняется (foot_no_chase_cav):
	# всадника бьёт тот, до кого он дошёл сам
	if free > 0 and _Opt.foot_no_chase_cav and lead.faction == Constants.FACTION_PLAYER and not lead.is_cavalry():
		for fm in (GameManager.squads.get(fs, {}) as Dictionary).get("members", []):
			if fm != null and is_instance_valid(fm) and not (fm as Unit).is_dead():
				if (fm as Unit).is_cavalry():
					free = 0
				break
	if free > 0:
		mobs += 1
		var pc: String = GameManager.probes.ctx
		GameManager.probes.ctx = "squad_focus"
		if _Opt.cmd_meter: _Opt.cmd_src = "squad_focus"
		GameManager.squad_attack_squad(sid, fs, false)
		if _Opt.cmd_meter: _Opt.cmd_src = ""
		GameManager.probes.ctx = pc
	# Отставшие ускоряются: дальше медианы на CATCHUP_LAG_M
	if men.size() >= 4 and lead.pursues_target():
		var srt: Array = ds.duplicate()
		srt.sort()
		var med: float = float(srt[srt.size() / 2])
		for i in range(men.size()):
			if float(ds[i]) > med + CATCHUP_LAG_M:
				var mu: Unit = men[i]
				if mu.state != Unit.State.IDLE:
					mu._catchup_until_ms = now + CATCHUP_MS
					catchups += 1

## Предохранитель: боец общей цели застрял дольше 2 с — сброс цели, шаг к
## центру своего отряда, цель выдаст следующий добор. true — сработал
func reconnect(u: Unit) -> bool:
	var sid: int = u.squad_id
	if sid <= 0 or of(sid) == 0 or u.target_lock or u.player_order_active() or u.retreating \
			or u._panicked or u._stance_holds_ground():
		return false
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if not c.is_finite():
		return false
	var p: Vector3 = u.position if u._local_xform else u.global_position
	var to := Vector2(c.x - p.x, c.y - p.z)
	var d: float = to.length()
	if d < 1.5:
		return false
	reconnects += 1
	u.set_attack_target(null)
	u._reset_stuck()
	u._cmd_backoff_ms = 0
	# Не в самую середину (там свои тела), а на две трети пути к ней
	var g: Vector2 = Vector2(p.x, p.z) + to * 0.66
	var pc: String = GameManager.probes.ctx
	GameManager.probes.ctx = "squad_focus"
	if _Opt.cmd_meter: _Opt.cmd_src = "squad_focus"
	u.command_move(GameManager.land_target(Vector3(g.x, p.y, g.y)))
	if _Opt.cmd_meter: _Opt.cmd_src = ""
	GameManager.probes.ctx = pc
	var rv2: Variant = _f.get(sid)
	if rv2 != null:
		(rv2 as Array)[4] = Unit.game_ms() + 600
	return true
