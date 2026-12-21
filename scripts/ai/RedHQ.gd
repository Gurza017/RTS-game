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
## ── КОРОБКА И КУЛАК (ТЗ 28.11.2026, письмо 2, п. 1; ручка red_fist) ────────
## РАЗВОРОТ «по 1-2 отряда» ТЗ 21.11: пачка — FIST_BATCH отрядов (ждёт
## BATCH_WAIT_SEC, потом идёт от двух), на финал — FIST_FINAL (после
## FIST_FINAL_WAIT_SEC — от FINAL_MIN). Строй пачки и сбора у базы — коробка:
## впереди до FIST_FRONT рукопашных (копья первыми), вторая линия в
## FIST_DEPTH м за ней — стрелки в середине, мечи и конница по краям
const FIST_BATCH := 4
const FIST_FINAL := 6
const FIST_FINAL_WAIT_SEC := 180.0
const FIST_FRONT := 4
const FIST_DEPTH := 11.0
## ── КУЛАК СОЮЗНИКА ИГРОКА (ТЗ 16.12.2026, второе письмо, п. 2; ручка ally_fist) ──
## Прогон коопа: 13 отправок по 4 отряда за 24 мин при 50 отрядах армии, каждый
## отряд идёт своим темпом — конница и мечи приходят первыми и гибнут порознь
## («отход, живых 1/30»). У союзника пачка крупнее (ALLY_BATCH, на финал
## ALLY_FINAL, фронт ALLY_FRONT), а пачка на марше держит ОБЩИЙ темп: отряд,
## ушедший по курсу дальше медианы пачки на FIST_LEAD_M, идёт на FIST_SLOW,
## пока хвост не подтянется (в бою и у цели темп снят)
const ALLY_BATCH := 6
const ALLY_FINAL := 10
const ALLY_FRONT := 5
const FIST_LEAD_M := 14.0
const FIST_SLOW := 0.55
const FIST_PACE_TTL_MS := 4000
var fist_paced: int = 0
var _lid: int = 0

## ── ПОТРЁПАННЫЙ ОТРЯД — В КРЕПОСТЬ (ручка ally_pull_weak) ──────────────────
## Лог партии 15.12: 46 отходов союзника с «живых 1/30 … 9/60» — отряд дрался
## до паники и приходил лечиться горсткой. Теперь отряд штаба, у которого
## осталось ≤ PULL_SHARE состава (вне боя) или ≤ PULL_SHARE_FIGHT (и в бою),
## уходит в свою крепость кнопкой «в замок»; повтор — не чаще PULL_CD_SEC
const PULL_SHARE := 0.45
const PULL_SHARE_FIGHT := 0.30
const PULL_CD_SEC := 30.0
var pulled: int = 0
var _pull_t: Dictionary = {}

func _pull_weak(live: Dictionary, healing: Dictionary) -> void:
	for sid in live:
		if healing.has(sid) or not state.has(sid):
			continue
		if int((state[sid] as Dictionary)["st"]) == ST_MUSTER:
			continue
		if ai.clock - float(_pull_t.get(sid, -1.0e9)) < PULL_CD_SEC:
			continue
		var full: int = GameManager.squad_full_size(int(sid))
		if full < 6:
			continue
		var alive: int = 0
		for m in ((live[sid] as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				alive += 1
		if alive <= 0:
			continue
		var share: float = float(alive) / float(full)
		var lim: float = PULL_SHARE_FIGHT if GameManager.squad_in_combat(int(sid)) else PULL_SHARE
		if share > lim or GameManager.squad_panicked(int(sid)):
			continue
		_pull_t[sid] = ai.clock
		if GameManager.squad_to_castle(int(sid)):
			pulled += 1

func _ally() -> bool:
	return _Opt.ally_fist and Constants.alliances_on and Constants.allied(F, Constants.FACTION_PLAYER)

## Общий темп пачек на марше: раз в такт штаба, без сканов
func _fist_pace(sc) -> void:
	var groups: Dictionary = {}
	for sid in state:
		var e: Dictionary = state[sid]
		if int(e["st"]) != ST_MARCH or not e.has("lid"):
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		if c == Vector2.INF:
			continue
		var to: Vector3 = e["to"]
		var c0: Vector3 = e["c0"]
		var pr: float = (c.x - c0.x) * to.x + (c.y - c0.z) * to.z
		var g: Variant = groups.get(int(e["lid"]))
		if g == null:
			g = []
			groups[int(e["lid"])] = g
		(g as Array).append([pr, int(sid)])
	var until: int = Unit.game_ms() + FIST_PACE_TTL_MS
	for lid in groups:
		var arr: Array = groups[lid]
		if arr.size() < 2:
			continue
		arr.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var med: float = float(arr[(arr.size() - 1) / 2][0])
		for it in arr:
			var sid2: int = int(it[1])
			var slow: bool = float(it[0]) > med + FIST_LEAD_M and not GameManager.squad_in_combat(sid2)
			var sq: Variant = GameManager.squads.get(sid2)
			if sq == null:
				continue
			var want: float = FIST_SLOW if slow else 1.0
			for m in ((sq as Dictionary)["members"] as Array):
				if m != null and is_instance_valid(m) and ((m as Unit).fist_pace != want or slow):
					(m as Unit).fist_pace = want
					(m as Unit)._fist_pace_until_ms = until
			if slow:
				fist_paced += 1
## ── ПЕРЕДОВЫЕ ВЫШКИ (ручка red_outposts) ── У взятой точки (брод, рудник):
## до OUTPOST_TOWERS вышек, у брода следом барак; стройка артелью
## OUTPOST_CREW, проверка раз в OUTPOST_CD_SEC, не больше одной площадки штаба
const OUTPOST_TOWERS := 2
const OUTPOST_CREW := 3
const OUTPOST_CD_SEC := 20.0
const OUTPOST_R := 24.0
const OUTPOST_DIST := 9.0
var _outpost_t: float = -1.0e9
var outposts_started: int = 0
## Почему форпост не заложен (счёт по причинам) — в строку штаба и стендам
var outpost_skip: Dictionary = {}
const OUTPOST_SITES_MAX := 3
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

## Сторона ИИ (EnemyAI.set_side); красный по умолчанию
var F: int = 1
var ai = null            # EnemyAI
## sid реестра → {"st", "obj", "t", "slot"}
var state: Dictionary = {}
var _muster_since: float = -1.0
## Счёт новобранцев этого такта по линиям коробки (state пишется после приказа)
var _muster_new: Dictionary = {}
## Точки: [{"kind", "pos", "node"}] — строятся один раз, узлы перечитываются
var _objs: Array = []
## Счётчики для стендов и отчёта
var orders_given: int = 0
## Отрядов, чья точка вписана в карту перед раздачей мест (red_am_fit)
var fitted: int = 0
var launches: int = 0
var launch_log: Array = []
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
	for grp in ["neutral_buildings", "player_buildings", Constants.building_group(F)]:
		for b in ai.main.get_tree().get_nodes_in_group(grp):
			if b != null and is_instance_valid(b) and b is Mine and not (b as Building).target_gone() \
					and not (grp == "player_buildings" and GameManager.red_allied_with_player()):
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
	return GameManager.unit_grid.enemy_at(p, OBJ_R, F) != null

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
	var healing: Dictionary = {}
	for s in ai.squads:
		var sq: Dictionary = s
		var mem: Array = sq["members"]
		if mem.is_empty() or not is_instance_valid(mem[0]):
			continue
		var sid: int = (mem[0] as Unit).squad_id
		if sid <= 0:
			continue
		# Идёт в крепость или ждёт места в лазарете (ТЗ 23.11.2026, red_heal_queue):
		# его ведёт очередь лечения — ни сбора, ни марша, учёт штаба не трогаем
		if _Opt.castle_slots_2_8 and _Opt.red_heal_queue \
				and (GameManager.squad_in_heal_queue(sid) or GameManager.squad_is_to_castle(sid)):
			if state.has(sid):
				live[sid] = sq
				healing[sid] = true
			continue
		live[sid] = sq
	for sid0 in state.keys():
		if not live.has(sid0):
			state.erase(sid0)
	# 2) новые — на сбор; дошедшие [A] — на удержание
	var muster: Array = []
	_muster_new.clear()
	for sid in live:
		if healing.has(sid):
			continue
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
			if queued(sid):
				continue               # марш ещё в очереди раздачи (red_hq_slice)
			if sc == null or not bool(sc.is_attack_moving(sid)):
				_to_hold(sid, live[sid], e)
		elif st == ST_MUSTER:
			muster.append(sid)
		elif st == ST_HOLD:
			# Унесённый боем далеко от точки — в следующую отправку (без приказа)
			var oi: int = int((e as Dictionary)["obj"])
			var c: Vector2 = GameManager.squad_centre_xz(sid)
			var op: Vector3 = _obj_pos(oi) if oi >= 0 and oi < _objs.size() else Vector3.INF
			# Своя вписанная точка (red_am_fit), а не точка интереса: рубеж у
			# кромки сдвинут от неё, и «отбился» срабатывал бы каждый такт
			if _Opt.red_am_fit and op != Vector3.INF and (e as Dictionary).has("at"):
				op = (e as Dictionary)["at"]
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
		print("[ШТАБ КРАСНОГО] t=%d сбор %d, марш %d, держат %d; цель %s; приказов %d, отправок %d, дошли %d, принято с поля %d; форпостов %d, отказы %s" % [
			int(ai.clock), nm, nmar, nh, String((_objs[g] as Dictionary)["kind"]) if g >= 0 else "-",
			orders_given, launches, arrivals, adopted, outposts_started, str(outpost_skip)])
	# Под перемирием соседей в бой не зовём (truce_red_calm): удар по игроку
	# начинает только задетый отряд — его ответ разрешён в Unit
	if sc != null and _Opt.red_hq_assist and not (peace and _Opt.truce_red_calm and GameManager.truce_active()):
		_assist(live, healing, sc)
	if _Opt.red_outposts and not peace:
		_outposts(castle)
	if sc != null and _ally():
		_fist_pace(sc)
	if _Opt.ally_pull_weak and Constants.alliances_on and Constants.allied(F, Constants.FACTION_PLAYER):
		_pull_weak(live, healing)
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
	var min_go: int = 1
	if _Opt.red_fist:
		need = FIST_FINAL if _final(goal) else FIST_BATCH
		min_go = 2
		if _ally():
			need = ALLY_FINAL if _final(goal) else ALLY_BATCH
			min_go = 3
	var pool: Array = muster.duplicate()
	# Финал и продвижение: держащие взятые точки (кроме одного) идут тоже
	if _final(goal) or goal > 0:
		for i in range(goal):
			var h: Array = _holders(i)
			if _taken(i) and h.size() > 1:
				for j in range(1, h.size()):
					pool.append(h[j])
	if _Opt.red_fist and _final(goal) and pool.size() < need \
			and ai.clock - _muster_since >= FIST_FINAL_WAIT_SEC and pool.size() >= FINAL_MIN:
		need = pool.size()
	if pool.size() < need and not (waited and not _final(goal) and pool.size() >= min_go):
		return
	_launch(pool, goal, sc)
	_muster_since = -1.0

## ── СОСЕДИ ВКЛЮЧАЮТСЯ В БОЙ (ТЗ 24.11.2026, п. 1, ручка red_hq_assist) ─────
## Скриншот 000449: отряды штаба стоят растянутой линией в «Защите», игрок бьёт
## в центр — фланги стоят. Стоящий в «Защите» берёт только того, кто перед его
## фронтом на длине оружия (_in_phalanx_front), а приказов штаб по HOLD не
## даёт вовсе. Теперь стоящий (HOLD) или собирающийся (MUSTER) отряд, у
## которого враг ближе ASSIST_R или сосед своей стороны в бою ближе
## ASSIST_ALLY_R, получает ОДИН марш [A] на этого врага (не чаще ASSIST_CD_SEC);
## бой ведёт командир, как у игрока, а дошедший снова встаёт держать (_to_hold).
## Цена: один запрос сетки на отряд в такт штаба (раз в THINK_INTERVAL)
const ASSIST_R := 26.0
const ASSIST_ALLY_R := 55.0
const ASSIST_FOE_R := 22.0
const ASSIST_CD_SEC := 8.0
var assists: int = 0

func _assist(live: Dictionary, healing: Dictionary, sc) -> void:
	var fighting: Array = []      # [центр XZ] своих отрядов в бою
	for sid in live:
		if healing.has(sid) or not GameManager.squad_in_combat(int(sid)):
			continue
		var cf: Vector2 = GameManager.squad_centre_xz(int(sid))
		if cf != Vector2.INF:
			fighting.append(cf)
	for sid in live:
		if healing.has(sid):
			continue
		var e: Variant = state.get(sid)
		if e == null:
			continue
		var ed: Dictionary = e
		var st: int = int(ed["st"])
		if st != ST_HOLD and st != ST_MUSTER:
			continue
		if ai.clock - float(ed.get("assist_t", -1.0e9)) < ASSIST_CD_SEC:
			continue
		if GameManager.squad_in_combat(int(sid)) or GameManager.squad_panicked(int(sid)):
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		if c == Vector2.INF:
			continue
		var cp := Vector3(c.x, 0.0, c.y)
		var foe = GameManager.unit_grid.enemy_at(cp, ASSIST_R, F)
		if foe == null:
			for fc in fighting:
				var f2: Vector2 = fc
				if f2.distance_to(c) > ASSIST_ALLY_R or f2.distance_to(c) < 1.0:
					continue
				foe = GameManager.unit_grid.enemy_at(Vector3(f2.x, 0.0, f2.y), ASSIST_FOE_R, F)
				if foe != null:
					break
		if foe == null or not is_instance_valid(foe):
			continue
		var fp: Vector3 = (foe as Node3D).global_position
		fp.y = 0.0
		var crs: Vector3 = fp - cp
		crs.y = 0.0
		crs = crs.normalized() if crs.length() > 0.1 else Vector3.FORWARD
		var sq: Variant = live[sid]
		var got: Vector3 = _march_squad(int(sid), sq, fp, crs, _UCfg.STANCE_ATTACK, sc)
		var hold_at: Variant = ed.get("at")
		state[sid] = {"st": ST_MARCH, "obj": int(ed["obj"]), "t": ai.clock, "assist_t": ai.clock,
			"at": hold_at if hold_at != null else got}
		assists += 1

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
	# Коробка у базы: рукопашные — передняя линия, прочие — вторая за ней;
	# место в линии — от середины к краям по счёту уже стоящих в ней
	var back: bool = false
	if _Opt.red_fist:
		back = _role_rank(sq) >= 2
		var same: int = 0
		for s3 in state.values():
			if int((s3 as Dictionary)["st"]) == ST_MUSTER and bool((s3 as Dictionary).get("back", false)) == back:
				same += 1
		lat = _centre_out(same % 5) * MUSTER_STEP
		depth = (FIST_DEPTH if back else 0.0) + float(same / 5) * (FIST_DEPTH * 2.0)
	# ── СБОР БЛОКОМ И НЕ ПОД НОСОМ У ОРДЫ (ТЗ 09.12.2026, п. 7, red_muster_block) ──
	# Скриншоты 7-8: линия по пять отрядов с шагом 14 м — полоса в 60 м,
	# смыкающаяся дугой вокруг крепости, и выдвинутая к лагерю орды за ручьём.
	# Теперь ряды по MUSTER_COLS, глубина рядов — шаг блока; точка сбора
	# отступает к крепости, пока в MUSTER_SAFE_R есть чужие или постройки орды
	if _Opt.red_muster_block:
		var line: int = 0
		for s4 in state.values():
			if int((s4 as Dictionary)["st"]) == ST_MUSTER and bool((s4 as Dictionary).get("back", false)) == back:
				line += 1
		lat = _centre_out(line % MUSTER_COLS) * MUSTER_STEP
		depth = (FIST_DEPTH if back else 0.0) + float(line / MUSTER_COLS) * MUSTER_ROW_STEP * (2.0 if _Opt.red_fist else 1.0)
	var lead: float = MUSTER_DIST
	if _Opt.red_muster_block:
		lead = _safe_lead(home, to)
	var at: Vector3 = home + to * (lead - depth) + right * lat
	at = GameManager.squad_inside(at, 8.0)
	at.y = 0.0
	_march_squad(sid, sq, at, to, _UCfg.STANCE_DEFENSE, null)
	state[sid] = {"st": ST_MUSTER, "obj": -1, "t": ai.clock, "back": back}

const MUSTER_COLS := 3
const MUSTER_ROW_STEP := 12.0
const MUSTER_SAFE_R := 40.0
var muster_pulled_back: int = 0

## Насколько выдвинуть сбор от крепости по курсу to: MUSTER_DIST, а если там
## рядом чужие бойцы или постройки орды — ближе к крепости (до 6 м)
func _safe_lead(home: Vector3, to: Vector3) -> float:
	var lead: float = MUSTER_DIST
	var gb: Vector3 = ai._goblin_base_pos()
	while lead > 6.0:
		var p: Vector3 = home + to * lead
		var bad: bool = false
		if GameManager.unit_grid != null and GameManager.unit_grid.enemy_at(p, MUSTER_SAFE_R, F) != null:
			bad = true
		if not bad and gb != Vector3.ZERO and Vector2(gb.x - p.x, gb.z - p.z).length() < MUSTER_SAFE_R + 30.0:
			bad = true
		if not bad:
			break
		lead -= 6.0
	if lead < MUSTER_DIST:
		muster_pulled_back += 1
	return lead

## Место в линии от середины к краям: 0, +1, −1, +2, −2
static func _centre_out(j: int) -> float:
	return float((j + 1) / 2) * (1.0 if j % 2 == 1 else -1.0)

## Ранг рода войск в коробке: 0 копья, 1 мечи, 2 конница, 3 стрелки и прочие
func _role_rank(sq: Dictionary) -> int:
	var t: String = String(sq.get("type", ""))
	if t == "" :
		var mem: Array = sq["members"]
		if not mem.is_empty() and is_instance_valid(mem[0]):
			t = String((mem[0] as Unit).stat_id)
	if t == "spearman":
		return 0
	if t == "warrior" or t == "swordsman":
		return 1
	if t == "horseman":
		return 2
	return 3

## Раскладка пачки коробкой: [[sid, вбок (в шагах), назад (м)], …]
func _box_layout(pool: Array) -> Array:
	var items: Array = []
	for sid in pool:
		var sq: Variant = _sq_of(int(sid))
		if sq == null:
			continue
		items.append([_role_rank(sq), int(sid)])
	items.sort_custom(func(a, b): return int(a[0]) < int(b[0]) if int(a[0]) != int(b[0]) else int(a[1]) < int(b[1]))
	var melee: int = 0
	for it in items:
		if int(it[0]) <= 1:
			melee += 1
	var nf: int = clampi(melee, 1, ALLY_FRONT if _ally() else FIST_FRONT)
	nf = mini(nf, items.size())
	var out: Array = []
	for i in range(nf):
		out.append([int(items[i][1]), float(i) - float(nf - 1) * 0.5, 0.0])
	# Вторая линия: стрелки (ранг 3) в середине, мечи и конница к краям
	var rest: Array = items.slice(nf)
	rest.sort_custom(func(a, b): return int(a[0]) > int(b[0]) if int(a[0]) != int(b[0]) else int(a[1]) < int(b[1]))
	for j in range(rest.size()):
		out.append([int(rest[j][1]), _centre_out(j % 5), FIST_DEPTH * float(1 + j / 5)])
	return out

## ── ПЕРЕДОВЫЕ ВЫШКИ И БАРАК У ВЗЯТЫХ ТОЧЕК ──────────────────────────────────
func _outposts(castle: Castle) -> void:
	if ai.clock - _outpost_t < OUTPOST_CD_SEC:
		return
	_outpost_t = ai.clock
	if castle == null:
		return
	if not ai._army_wood_ok():
		outpost_skip["дерево"] = int(outpost_skip.get("дерево", 0)) + 1
		return
	if ai._sites_count() >= OUTPOST_SITES_MAX:
		outpost_skip["стройки"] = int(outpost_skip.get("стройки", 0)) + 1
		return
	var home: Vector3 = castle.global_position
	for i in range(_objs.size()):
		var kind: String = String((_objs[i] as Dictionary)["kind"])
		if kind != "ford" and kind != "mine":
			continue
		if not _taken(i):
			outpost_skip["не взята"] = int(outpost_skip.get("не взята", 0)) + 1
			continue
		var op: Vector3 = _obj_pos(i)
		if op == Vector3.INF:
			continue
		var bid: String = ""
		var half: float = 1.7
		if ai.castles.towers_near(op, OUTPOST_R).size() < OUTPOST_TOWERS:
			bid = "tower"
		elif kind == "ford" and not _barracks_near(op, OUTPOST_R + 8.0):
			bid = "barracks"
			half = 3.2
		if bid == "":
			continue
		# Со своей стороны точки (к дому), веером
		var axis := Vector3(home.x - op.x, 0.0, home.z - op.z)
		var a0: float = atan2(axis.z, axis.x) if axis.length() > 0.1 else 0.0
		# Кольца 9 / 14 / 20 м: у брода ближние точки лежат в русле и на откосе
		for ring in [0.0, 5.0, 11.0]:
			for deg in [35.0, -35.0, 0.0, 70.0, -70.0, 110.0, -110.0]:
				var a: float = a0 + deg_to_rad(float(deg))
				var dist: float = OUTPOST_DIST + float(ring) + (5.0 if bid == "barracks" else 0.0)
				var p: Vector3 = GameManager.land_target(op + Vector3(cos(a), 0.0, sin(a)) * dist)
				p.y = 0.0
				if GameManager.has_method("in_riverbed") and GameManager.in_riverbed(p.x, p.z):
					continue
				if not ai.castles._footprint_ok(p, half) or not ai.castles._spot_free(p, half + 3.5):
					continue
				if ai._start_site(bid, p, false, OUTPOST_CREW):
					outposts_started += 1
					ai.last_action += "|форпост: %s у %s" % [bid, kind]
					print("[ШТАБ КРАСНОГО] t=%d форпост: %s у точки «%s»" % [int(ai.clock), bid, kind])
				else:
					outpost_skip["цена"] = int(outpost_skip.get("цена", 0)) + 1
				return
		outpost_skip["нет места"] = int(outpost_skip.get("нет места", 0)) + 1

func _barracks_near(p: Vector3, r: float) -> bool:
	for grp in [Constants.building_group(F), "construction_sites"]:
		for b in ai.main.get_tree().get_nodes_in_group(grp):
			if not is_instance_valid(b) or not (b is Building) or (b as Building).faction != F:
				continue
			var bid: String = (b as Building).building_id
			if b.get("target_id") != null:
				bid = String(b.get("target_id"))
			if bid != "barracks":
				continue
			var q: Vector3 = (b as Node3D).global_position
			if Vector2(q.x - p.x, q.z - p.z).length() < r:
				return true
	return false

func _launch(pool: Array, goal: int, sc) -> void:
	var dest: Vector3 = _obj_pos(goal)
	dest.y = 0.0
	var n: int = pool.size()
	# Вся пачка — внутрь карты на свою полуширину (red_am_fit): иначе крайние
	# рубежи у кромки зажимались в одну точку и отряды вставали друг на друга
	if _Opt.red_am_fit and n > 1:
		dest = GameManager.squad_inside(dest, float(n - 1) * 0.5 * MUSTER_STEP + 8.0)
		dest.y = 0.0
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
	var box: Array = _box_layout(pool) if _Opt.red_fist else []
	var rec: Array = []
	_lid += 1
	for i in range(n):
		var sid: int = int(pool[i])
		var sq: Variant = _sq_of(sid)
		if sq == null:
			continue
		var lat: float = (float(i) - float(n - 1) * 0.5) * MUSTER_STEP
		var at: Vector3 = dest + right * lat
		if _Opt.red_fist:
			for bx in box:
				if int(bx[0]) == sid:
					at = dest + right * (float(bx[1]) * MUSTER_STEP) - to * float(bx[2])
					break
		var got: Vector3 = _march_squad(sid, sq, at, to, _UCfg.STANCE_ATTACK, sc)
		state[sid] = {"st": ST_MARCH, "obj": goal, "t": ai.clock, "at": got, "lid": _lid, "to": to, "c0": c}
		rec.append([String((sq as Dictionary).get("type", "?")), _role_rank(sq), got])
	launches += 1
	# Журнал раскладок для зондов (qa_ai_loop/Smoke): цель, курс, точка, места
	launch_log.append([goal, to, dest, rec])
	if launch_log.size() > 32:
		launch_log.pop_front()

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

var _lq: Array = []
var _lq_now: bool = false
var sliced: int = 0                    # стендам: маршей, исполненных из очереди

func queued(sid: int) -> bool:
	for e in _lq:
		if int((e as Dictionary)["sid"]) == sid:
			return true
	return false

## Зовёт EnemyAI каждый кадр: один отряд из очереди маршей
func drain() -> void:
	if _lq.is_empty() or ai == null:
		return
	var e: Dictionary = _lq.pop_front()
	var sid: int = int(e["sid"])
	var sq: Variant = _sq_of(sid)
	if sq == null:
		return
	var sc = _sc() if bool(e["am"]) else null
	if bool(e["am"]) and sc == null:
		return
	_lq_now = true
	var got: Vector3 = _march_squad(sid, sq, e["at"], e["course"], String(e["stance"]), sc)
	_lq_now = false
	sliced += 1
	var st: Variant = state.get(sid)
	# Точку рубежа правит только отправка (в ней «at» — предварительная точка марша)
	if st != null and (st as Dictionary).has("at") and (st as Dictionary)["at"] == e["at"]:
		(st as Dictionary)["at"] = got

func _sq_of(sid: int) -> Variant:
	for s in ai.squads:
		var mem: Array = (s as Dictionary)["members"]
		if not mem.is_empty() and is_instance_valid(mem[0]) and (mem[0] as Unit).squad_id == sid:
			return s
	return null

## Марш отряда строем к точке: разметка кирпичом по курсу, раздача — очередью
## командира [A] (бюджет на кадр, без горба). sc != null — это [A]: отряд
## ставится на учёт командира, и бой по пути ведёт он
func _march_squad(sid: int, sq: Dictionary, at: Vector3, course: Vector3, stance: String, sc) -> Vector3:
	# ── РАЗДАЧА ПО ОТРЯДУ НА КАДР (ТЗ 08.12.2026 ночь, ручка red_hq_slice) ──────
	# Отправка кулака и сбор после загрузки раскладывали 4-20 отрядов одним тактом
	# (разметка, вписывание 50 мест, учёт [A], марш): кадр 30-60 мс. Решение
	# принимается сразу, исполнение — очередью, по отряду за кадр (drain)
	if _Opt.red_hq_slice and not _lq_now:
		for i0 in range(_lq.size() - 1, -1, -1):
			if int((_lq[i0] as Dictionary)["sid"]) == sid:
				_lq.remove_at(i0)
		_lq.append({"sid": sid, "at": at, "course": course, "stance": stance, "am": sc != null})
		return at
	var alive: Array = []
	for m in (sq["members"] as Array):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			alive.append(m)
	if alive.is_empty():
		return at
	var uid: String = String(sq.get("type", (alive[0] as Unit).stat_id))
	for m2 in alive:
		if String((m2 as Unit).stance) != stance:
			(m2 as Unit).set_stance(stance)
	GameManager.on_squad_stance(sid, stance)
	var cols: int = maxi(1, mini(ai._squad_cols(uid, alive.size()), alive.size()))
	var sp: float = ai._squad_spacing(uid)
	var right := Vector3(-course.z, 0.0, course.x)
	# ── ТОЧКА ВПИСЫВАЕТСЯ В КАРТУ ДО РАЗДАЧИ МЕСТ (ТЗ 22.11.2026, red_am_fit) ──
	# Рубеж у рудника под кромкой карты (сдвиг ±14-21 м вбок) лежал за краем:
	# места зажимались land_target на 25 м, командир [A] видел «потерянных» и
	# переиздавал марш всему отряду каждые 3 с — отряд метался по пустому полю
	if _Opt.red_am_fit:
		var rows_n: int = int(ceil(float(alive.size()) / float(cols)))
		var half_w: float = float(cols - 1) * 0.5 * sp
		var depth: float = float(maxi(rows_n - 1, 0)) * sp
		# Центр строя — середина глубины: вписываем его, фронт — вперёд на полглубины
		var mid: Vector3 = GameManager.squad_inside(at - course * (depth * 0.5), half_w, depth * 0.5)
		at = mid + course * (depth * 0.5)
		at.y = 0.0
	var slots: Array = []
	for i in range(alive.size()):
		var col: int = i % cols
		var row: int = i / cols
		slots.append(at + right * ((float(col) - float(cols - 1) * 0.5) * sp) - course * (float(row) * sp))
	var am_dest: Vector3 = at
	if _Opt.red_am_fit and not slots.is_empty():
		var acc := Vector3.ZERO
		for k in range(slots.size()):
			var lp: Vector3 = GameManager.land_target(slots[k])
			lp.y = 0.0
			slots[k] = lp
			acc += lp
		am_dest = acc / float(slots.size())
		am_dest.y = 0.0
		fitted += 1
	GameManager.squad_set_formation(sid, slots, course, false)
	var scm = sc if sc != null else _sc()
	if sc != null:
		sc._register_am({sid: true}, am_dest, false, false)
	if scm != null:
		scm._march_to_slots(alive, slots, course, false)
	else:
		for i2 in range(alive.size()):
			(alive[i2] as Unit).command_move(slots[i2], false, course)
	orders_given += 1
	return am_dest
