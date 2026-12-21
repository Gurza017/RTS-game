extends Node
const _SysM := preload("res://scripts/perf_config.gd")
## ═══════════════════════════════════════════════════════════════════════════
## ПНИ: ПОХОДЫ К БРОДУ И ОЖИВЛЕНИЕ (ТЗ 31.10.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Походы (ручка lair_ford_sorties): пни ПРАВОГО берега раз в
## LAIR_SORTIE_NEAR_SEC (ближний, сторона игрока) / LAIR_SORTIE_FAR_SEC
## (дальний, зеркальный) выпускают LAIR_SORTIE_TROLLS троллей и
## LAIR_SORTIE_GNOLLS отрядов гноллов на пятак за бродом на левом берегу.
## Вышедшие пню больше не принадлежат: тролль держит пятак (Troll.ford_hold),
## гнолл — дом на пятаке (home_pos, lair = null). Потолок живых на пятаке —
## свой (LAIR_PATCH_*), потолков пней походы не занимают. Левый пень не ходит.
## Пень замороженный — поход всё равно идёт: пятак держат и до перехода игрока.
##
## Оживление (ручка lair_revive): снесённый пень через LAIR_REVIVE_SEC встаёт на
## своей точке запечатанным (GameManager.restore_lair(f, true)): внутри
## LAIR_REVIVE_TROLLS и LAIR_REVIVE_GNOLLS отрядов, выходят по одному от удара.
##
## Такт — раз в TICK_SEC по часам партии (Main.game_clock: на паузе стоят).
## Состояние в сохранение не идёт: после загрузки сроки отсчитываются заново.

const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _TrollScene := preload("res://scenes/units/Troll.tscn")

const TICK_SEC := 1.0

var main: Node = null
var _next_tick: float = 0.0
## пень (instance id) → часы следующего похода
var _sortie_at: Dictionary = {}
## Вышедшие на пятак (стенды, потолок)
var patch_trolls: Array = []
var patch_gnoll_squads: Array = []
var sorties: int = 0
var sortie_trolls: int = 0
var sortie_gnolls: int = 0
var revives: int = 0
## Походы на привале (lair_sortie_march): {"halt", "t0", "first", "all_t",
## "len", "trolls": [[тролль, пятак]], "gnolls": [[sid, дом]]}
var marches: Array = []
var march_halts: int = 0
var march_timeouts: int = 0
var march_contacts: int = 0

func _clock() -> float:
	if main != null and is_instance_valid(main) and main.has_method("game_clock"):
		return float(main.call("game_clock"))
	return Unit.game_sec

## Замер подсистемы (perf_config.sys_meter, зонд qa_log_1103): одна проверка bool
func _process(_delta: float) -> void:
	if not _SysM.sys_meter:
		_process_sysm(_delta)
		return
	var _t0: int = Time.get_ticks_usec()
	_process_sysm(_delta)
	_SysM.sys_add("lair_dir", Time.get_ticks_usec() - _t0)

func _process_sysm(_delta: float) -> void:
	if not _spawn_q.is_empty() or not _gnoll_fix.is_empty():
		_drain_spawn()
	var now: float = _clock()
	if now < _next_tick:
		return
	_next_tick = now + TICK_SEC
	if main == null or not is_instance_valid(main) or not _Opt.goblin_village:
		return
	var t0: int = Time.get_ticks_usec() if _SysM.sys_meter else 0
	if _Opt.lair_ford_sorties:
		_tick_sorties(now)
	if _SysM.sys_meter:
		_SysM.sys_add("ld_sorties", Time.get_ticks_usec() - t0)
		t0 = Time.get_ticks_usec()
	if not marches.is_empty():
		_tick_marches(now)
	if _SysM.sys_meter:
		_SysM.sys_add("ld_marches", Time.get_ticks_usec() - t0)
		t0 = Time.get_ticks_usec()
	if _Opt.troll_ford_cut and not GameManager.truce_active() \
			and preload("res://scripts/game_difficulty_config.gd").horde_waves() == 2:
		_tick_cut(now)
	if _Opt.lair_revive:
		_tick_revive(now)
	if _SysM.sys_meter:
		_SysM.sys_add("ld_revive", Time.get_ticks_usec() - t0)

# ── ПОХОДЫ ──────────────────────────────────────────────────────────────────

## Пятак: сухая кромка левого берега на оси брода + LAIR_PATCH_OUT
func patch_point() -> Vector3:
	# Выход брода на левом берегу — тем же путём, каким брод ведёт бойцов
	var r: Array = main.call("ford_route", Vector3(60.0, 0.0, 0.0), Vector3(-60.0, 0.0, 0.0), 0.0)
	var b: Vector3 = r[1] if r.size() >= 2 else Vector3(-12.5, 0.0, 0.0)
	return GameManager.land_target(b + Vector3(-_Spawn.LAIR_PATCH_OUT, 0.0, 0.0))

const _CMapL := preload("res://scripts/map/CustomMap.gd")
const CUSTOM_FORD_MIN := 30.0
const CUSTOM_FORD_MAX := 260.0
var _ford_of: Dictionary = {}

## Переправа пня на своей карте: сухой брод с наименьшей суммой «пень → брод →
## база игрока» (то есть лежащий на дороге к игроку), не ближе 30 и не дальше
## 260 м от пня. Vector3.INF — такой нет. Кэш на пень; залитый брод не годится
func custom_ford(l: Node) -> Vector3:
	var key: int = l.get_instance_id()
	var got: Variant = _ford_of.get(key)
	if got != null:
		return got
	var at: Vector3 = (l as Node3D).global_position
	var home: Vector3 = main.PLAYER_BASE_ANCHOR
	var best: Vector3 = Vector3.INF
	var bd := INF
	for f in _CMapL.ford_centres():
		var fp: Vector3 = f
		if _CMapL.wet_at(fp.x, fp.z):
			continue
		var d1: float = Vector2(fp.x - at.x, fp.z - at.z).length()
		if d1 < CUSTOM_FORD_MIN or d1 > CUSTOM_FORD_MAX:
			continue
		var d: float = d1 + Vector2(fp.x - home.x, fp.z - home.z).length()
		if d < bd:
			bd = d
			best = fp
	if best.is_finite():
		best = GameManager.land_target(best)
	_ford_of[key] = best
	return best

## Куда идёт поход пня: пятак у брода (классика) или переправа своей карты
func patch_for(l: Node) -> Vector3:
	if _CMapL.on:
		return custom_ford(l)
	return patch_point()

## Период похода пня; < 0 — пень не ходит (левый берег, чужая сторона)
func sortie_period(l: Node) -> float:
	if _CMapL.on:
		# Своя карта (ручка lair_ford_custom): реки-оси нет, пень ходит к
		# ближайшей сухой переправе на пути к базе игрока; нет такой — не ходит
		if not _Opt.lair_ford_custom or not custom_ford(l).is_finite():
			return -1.0
		var sfc: int = int(l.get("side_faction"))
		if sfc == Constants.FACTION_GOBLIN:
			return _Spawn.LAIR_SORTIE_FAR_SEC
		if sfc == Constants.FACTION_PLAYER or Constants.allied(sfc, Constants.FACTION_PLAYER):
			return _Spawn.LAIR_SORTIE_NEAR_SEC
		return -1.0
	var side: int = int(main.call("river_side", (l as Node3D).global_position))
	if side <= 0:
		return -1.0
	var sf: int = int(l.get("side_faction"))
	if sf == Constants.FACTION_PLAYER:
		return _Spawn.LAIR_SORTIE_NEAR_SEC
	if sf == Constants.FACTION_GOBLIN:
		return _Spawn.LAIR_SORTIE_FAR_SEC
	return -1.0

func _tick_sorties(now: float) -> void:
	for l in GameManager.troll_lairs:
		if l == null or not is_instance_valid(l) or (l as Building).is_dead() or not (l as Node).is_inside_tree():
			continue
		var per: float = sortie_period(l)
		if per <= 0.0:
			continue
		var key: int = l.get_instance_id()
		if not _sortie_at.has(key):
			_sortie_at[key] = now + per
			continue
		if now < float(_sortie_at[key]):
			continue
		_sortie_at[key] = now + per
		launch_sortie(l, _Opt.lair_sortie_slice)

func _alive_patch_trolls() -> int:
	var keep: Array = []
	for t in patch_trolls:
		if t != null and is_instance_valid(t) and not (t as Unit).is_dead():
			keep.append(t)
	patch_trolls = keep
	return keep.size()

func _alive_patch_gnolls() -> int:
	var keep: Array = []
	for sid in patch_gnoll_squads:
		var sq: Variant = GameManager.squads.get(int(sid))
		if sq == null:
			continue
		for m in (sq as Dictionary)["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				keep.append(int(sid))
				break
	patch_gnoll_squads = keep
	return keep.size()

## Выпустить поход из пня (стенды зовут напрямую). Возвращает [троллей, отрядов].
## sliced (ручка lair_sortie_slice, такт по сроку): группы встают в очередь
## _spawn_q и рождаются по одной за кадр в бюджете lair_sortie_ms — весь поход
## одним кадром (3 тролля + 36 гноллов, +78 узлов) давал рывки 29-35 мс раз в
## 2-7 минут (сторож .exe 22.11.2026, ld_sorties). Отряд гноллов при этом
## рождается очередью Main._horde_q, опоздавшим дом на пятаке ставит _fix_gnolls
func launch_sortie(l: Node, sliced: bool = false) -> Array:
	if l == null or not is_instance_valid(l) or (l as Building).is_dead():
		return [0, 0]
	var at: Vector3 = (l as Node3D).global_position
	var goal: Vector3 = patch_for(l)
	if not goal.is_finite():
		return [0, 0]
	var nt: int = mini(_Spawn.LAIR_SORTIE_TROLLS, _Spawn.LAIR_PATCH_TROLLS_MAX - _alive_patch_trolls() - _queued("troll"))
	var ng: int = mini(_Spawn.LAIR_SORTIE_GNOLLS, _Spawn.LAIR_PATCH_GNOLLS_MAX - _alive_patch_gnolls() - _queued("gnoll"))
	nt = maxi(nt, 0)
	ng = maxi(ng, 0)
	var parent: Node = (l as Node).get_parent()
	# Привал у подступа к броду: вышедшие идут сперва туда (lair_sortie_march)
	var halt: Vector3 = halt_point(at) if _Opt.lair_sortie_march and not _CMapL.on else Vector3.INF
	var mr := {"halt": halt, "t0": _clock(), "first": -1.0, "all_t": -1.0,
		"len": Vector2(halt.x - at.x, halt.z - at.z).length() if halt.is_finite() else 0.0,
		"trolls": [], "gnolls": [], "pending": 0}
	var made_t := 0
	var made_g := 0
	for i in range(nt):
		var job := {"kind": "troll", "at": at, "goal": goal, "halt": halt, "parent": parent, "mr": mr}
		if sliced:
			_spawn_q.append(job)
			mr["pending"] = int(mr["pending"]) + 1
			made_t += 1
		elif _spawn_job(job):
			made_t += 1
	for i in range(ng):
		var job2 := {"kind": "gnoll", "at": at, "goal": goal, "halt": halt, "mr": mr, "sliced": sliced}
		if sliced:
			_spawn_q.append(job2)
			mr["pending"] = int(mr["pending"]) + 1
			made_g += 1
		elif _spawn_job(job2):
			made_g += 1
	if halt.is_finite() and made_t + made_g > 0:
		marches.append(mr)
	if made_t + made_g > 0:
		sorties += 1
		GameManager.tm_event("lair_sortie", {"lair": int(l.get("side_faction")),
			"trolls": made_t, "gnolls": made_g})
	return [made_t, made_g]

## Очередь рождения похода: {kind, at, goal, halt, parent, mr}
var _spawn_q: Array = []
## Отряды гноллов похода, чьи опоздавшие ещё рождаются очередью Main._horde_q:
## sid → {"home": дом сейчас (привал или пятак), "done": {iid: true}}
var _gnoll_fix: Dictionary = {}

func _queued(kind: String) -> int:
	var n := 0
	for j in _spawn_q:
		if String((j as Dictionary)["kind"]) == kind:
			n += 1
	return n

## Кадр очереди: группы, пока не истёк бюджет (хотя бы одна — очередь движется)
func _drain_spawn() -> void:
	if get_tree() != null and get_tree().paused:
		return
	if not _spawn_q.is_empty():
		var t_end: int = Time.get_ticks_usec() + int(_Opt.lair_sortie_ms * 1000.0)
		var done := 0
		while not _spawn_q.is_empty():
			if done > 0 and Time.get_ticks_usec() >= t_end:
				break
			var job: Dictionary = _spawn_q.pop_front()
			var mr: Dictionary = job["mr"]
			mr["pending"] = maxi(int(mr.get("pending", 0)) - 1, 0)
			_spawn_job(job)
			done += 1
	if not _gnoll_fix.is_empty():
		_fix_gnolls()

## Родить одну группу похода; false — не родилась (пень снесён, потолок орды)
func _spawn_job(job: Dictionary) -> bool:
	if main == null or not is_instance_valid(main):
		return false
	var at: Vector3 = job["at"]
	var goal: Vector3 = job["goal"]
	var halt: Vector3 = job["halt"]
	var mr: Dictionary = job["mr"]
	if String(job["kind"]) == "troll":
		var parent = job["parent"]
		if parent == null or not is_instance_valid(parent):
			return false
		var u: Unit = _TrollScene.instantiate()
		u.faction = Constants.FACTION_GOBLIN
		u.set("ford_hold", _spread(goal, sortie_trolls, 6.0))
		(parent as Node).add_child(u)
		var a: float = TAU * float(sortie_trolls) * 0.618
		var px: float = at.x + cos(a) * 9.0
		var pz: float = at.z + sin(a) * 9.0
		u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
		u.sync_row()
		var sid: int = GameManager.new_squad(Constants.FACTION_GOBLIN, "troll")
		GameManager.add_to_squad(sid, u)
		if halt.is_finite():
			var hp: Vector3 = _spread(halt, sortie_trolls, 6.0)
			mr["trolls"].append([u, u.get("ford_hold"), hp])
			u.set("ford_hold", hp)
		u.post_pos = u.get("ford_hold")
		u.command_move(GameManager.land_target(u.get("ford_hold")))
		patch_trolls.append(u)
		sortie_trolls += 1
		return true
	var size: int = int(_GobCfg.SQUAD_SIZE.get("gnoll", 12))
	var a2: float = TAU * float(sortie_gnolls) * 0.618 + 1.3
	var base: Vector3 = GameManager.land_target(at + Vector3(cos(a2) * 11.0, 0.0, sin(a2) * 11.0))
	var sliced: bool = bool(job.get("sliced", false))
	var sid2: int = int(main.call("spawn_goblin_squad", "gnoll", size, base, sliced, 0, false))
	if sid2 <= 0:
		return false
	var home: Vector3 = _spread(goal, sortie_gnolls + 1, 12.0)
	if halt.is_finite():
		var gh: Vector3 = _spread(halt, sortie_gnolls + 1, 12.0)
		mr["gnolls"].append([sid2, home, gh])
		home = gh
	var fix := {"home": home, "done": {}}
	_apply_gnoll_home(sid2, fix)
	if sliced:
		_gnoll_fix[sid2] = fix
	patch_gnoll_squads.append(sid2)
	sortie_gnolls += 1
	return true

## Дом и приказ тем бойцам отряда, кому их ещё не давали
func _apply_gnoll_home(sid: int, fix: Dictionary) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	var done: Dictionary = fix["done"]
	var home: Vector3 = fix["home"]
	for m in (sq as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var key: int = (m as Node).get_instance_id()
		if done.has(key):
			continue
		done[key] = true
		m.set("lair", null)
		m.set("home_pos", home)
		(m as Unit).post_pos = home
		(m as Unit).command_move(GameManager.land_target(home))

## Опоздавшие гноллы (очередь Main._horde_q): запись снимается, когда хвост
## отряда родился весь
func _fix_gnolls() -> void:
	var q: Variant = main.get("_horde_q") if main != null and is_instance_valid(main) else null
	var waiting: Dictionary = {}
	if q is Array:
		for e in (q as Array):
			waiting[int((e as Dictionary)["sid"])] = true
	for sid in _gnoll_fix.keys():
		if not GameManager.squads.has(int(sid)):
			_gnoll_fix.erase(sid)
			continue
		_apply_gnoll_home(int(sid), _gnoll_fix[sid])
		if not waiting.has(int(sid)):
			_gnoll_fix.erase(sid)

## ── ПРИВАЛ ПОХОДА (ТЗ 31.10.2026, lair_sortie_march) ──────────────────────
## Подступ к броду: вход брода с берега пня минус HALT_FORD_APPROACH поперёк
## реки. INF — дороги через брод нет или пень ближе HALT_MIN_GAP к привалу
func halt_point(from: Vector3) -> Vector3:
	var goal: Vector3 = patch_point()
	var fr: Array = main.call("ford_route", from, goal, 0.0)
	if fr.size() != 2:
		return Vector3.INF
	var a: Vector3 = fr[0]
	var across: Vector3 = (fr[1] as Vector3) - a
	across.y = 0.0
	if across.length() < 0.1:
		return Vector3.INF
	var h: Vector3 = a - across.normalized() * _Spawn.HALT_FORD_APPROACH
	if Vector2(h.x - from.x, h.z - from.z).length() < _Spawn.HALT_MIN_GAP:
		return Vector3.INF
	return GameManager.land_target(h)

func _tick_marches(now: float) -> void:
	var keep: Array = []
	for mr in marches:
		if not _march_step(mr, now):
			keep.append(mr)
	marches = keep

## Такт одного похода; true — привал снят (дальше на пятак)
func _march_step(mr: Dictionary, now: float) -> bool:
	var alive := 0
	var there := 0
	var sx := 0.0
	var sz := 0.0
	var cnt := 0
	if not mr.has("arrived"):
		mr["arrived"] = {}
	var arrived: Dictionary = mr["arrived"]
	for e in mr["trolls"]:
		var t = e[0]
		if t == null or not is_instance_valid(t) or (t as Unit).is_dead():
			continue
		alive += 1
		var p: Vector3 = (t as Node3D).global_position
		sx += p.x
		sz += p.z
		cnt += 1
		# Дошедший отмечается раз: дальше он патрулирует вокруг привала
		# (радиус патруля больше HALT_ARRIVE_R) и «уходом» это не считается
		var hp: Vector3 = e[2]
		var key: int = (t as Node).get_instance_id()
		if Vector2(p.x - hp.x, p.z - hp.z).length() <= _Spawn.HALT_ARRIVE_R:
			arrived[key] = true
		if arrived.has(key):
			there += 1
	for e2 in mr["gnolls"]:
		var sq: Variant = GameManager.squads.get(int(e2[0]))
		if sq == null:
			continue
		var gh: Vector3 = e2[2]
		var n := 0
		var near := 0
		for m in (sq as Dictionary)["members"]:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			n += 1
			var q: Vector3 = (m as Node3D).global_position
			sx += q.x
			sz += q.z
			cnt += 1
			if Vector2(q.x - gh.x, q.z - gh.z).length() <= _Spawn.HALT_ARRIVE_R + 6.0:
				near += 1
		if n == 0:
			continue
		alive += 1
		if float(near) >= float(n) * _Spawn.HALT_SETTLE_SHARE:
			arrived[-int(e2[0])] = true
		if arrived.has(-int(e2[0])):
			there += 1
	mr["there"] = there
	mr["alive"] = alive
	if alive == 0:
		# Поход ещё рождается очередью (lair_sortie_slice) — привал не снят
		return int(mr.get("pending", 0)) <= 0
	var why := ""
	var c := Vector3(sx / float(cnt), 0.0, sz / float(cnt))
	if _foe_near(c, _Spawn.CONTACT_R):
		why = "contact"
		march_contacts += 1
	if why == "" and there > 0 and float(mr["first"]) < 0.0:
		mr["first"] = now
	if why == "" and there >= alive:
		if float(mr["all_t"]) < 0.0:
			mr["all_t"] = now
		if now - float(mr["all_t"]) >= _Spawn.HALT_MIN_SEC:
			why = "gathered"
			march_halts += 1
	if why == "" and ((float(mr["first"]) >= 0.0 and now - float(mr["first"]) >= _Spawn.HALT_WAIT_MAX_SEC)
			or now - float(mr["t0"]) >= _Spawn.HALT_LEG_BASE_SEC + float(mr["len"]) / _Spawn.HALT_LEG_SPEED):
		why = "timeout"
		march_timeouts += 1
	if why == "":
		return false
	_march_release(mr)
	GameManager.tm_event("lair_sortie_halt", {"why": why, "groups": alive})
	return true

## Привал снят: тролли — на свой пятак, гноллы — дом на пятаке
func _march_release(mr: Dictionary) -> void:
	for e in mr["trolls"]:
		var t = e[0]
		if t == null or not is_instance_valid(t) or (t as Unit).is_dead():
			continue
		var u := t as Unit
		u.set("ford_hold", e[1])
		u.post_pos = e[1]
		u.command_move(GameManager.land_target(e[1]))
	for e2 in mr["gnolls"]:
		var sq: Variant = GameManager.squads.get(int(e2[0]))
		if sq == null:
			continue
		# Опоздавшие из очереди рождения — сразу к пятаку
		if _gnoll_fix.has(int(e2[0])):
			(_gnoll_fix[int(e2[0])] as Dictionary)["home"] = e2[1]
		for m in (sq as Dictionary)["members"]:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			m.set("home_pos", e2[1])
			(m as Unit).post_pos = e2[1]
			(m as Unit).command_move(GameManager.land_target(e2[1]))

func _foe_near(c: Vector3, r: float) -> bool:
	for f in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		if GameManager.army.nearest_of_side(c.x, c.z, f, r) != null:
			return true
	return false

## Точка вокруг центра пятака: вышедшие не встают друг на друга
func _spread(c: Vector3, i: int, r: float) -> Vector3:
	if i <= 0:
		return c
	var a: float = TAU * float(i) * 0.618
	return GameManager.land_target(c + Vector3(cos(a) * r, 0.0, sin(a) * r))

# ── ТРОЛЛИ РЕЖУТ ПОТОК (ТЗ 16.12.2026, п. 1; ручка troll_ford_cut, «Сложная») ──
## Тролль пятака у брода и страж пня без цели: чужие отряды в CUT_R от его
## центра патруля — бьёт не ближнего, а СРЕДНИЙ по ходу потока отряд (колонна
## рвётся надвое, голова остаётся без хвоста). Приказ — не чаще CUT_CD_SEC на
## тролля; поводок погони тролля (TROLL_CHASE_RADIUS) вернёт его на место
const CUT_R := 46.0
const CUT_CD_SEC := 6.0
const _HQc := preload("res://scripts/ai/ArmyHQ.gd")
var _cut_t: Dictionary = {}
var cuts: int = 0

func _tick_cut(now: float) -> void:
	var pool: Array = []
	for t in patch_trolls:
		pool.append(t)
	for l in GameManager.troll_lairs:
		if l == null or not is_instance_valid(l) or (l as Building).is_dead():
			continue
		var lt: Variant = l.get("trolls")
		if lt is Array:
			for t2 in (lt as Array):
				pool.append(t2)
	for t3 in pool:
		if t3 == null or not is_instance_valid(t3) or (t3 as Unit).is_dead():
			continue
		var u: Unit = t3
		if u.faction != Constants.FACTION_GOBLIN or not u.is_inside_tree():
			continue
		var at: Variant = u.attack_target
		if at != null and is_instance_valid(at):
			continue
		var key: int = u.get_instance_id()
		if now - float(_cut_t.get(key, -1.0e9)) < CUT_CD_SEC:
			continue
		var c: Vector3 = u.call("_patrol_centre")
		if not c.is_finite():
			continue
		var foes: Array = _HQc.snapshot_foes(c, CUT_R, Constants.human_sides())
		if foes.is_empty():
			continue
		_cut_t[key] = now
		# Ось потока — от дальнего от тролля отряда к ближнему; цель — средний
		var far: Vector3 = (foes[0]["c"] as Vector3)
		var near: Vector3 = far
		for f in foes:
			var fcn: Vector3 = f["c"]
			if fcn.distance_squared_to(c) > far.distance_squared_to(c):
				far = fcn
			if fcn.distance_squared_to(c) < near.distance_squared_to(c):
				near = fcn
		var ax: Vector3 = near - far
		ax.y = 0.0
		foes.sort_custom(func(a, b): return ((a["c"] as Vector3) - far).dot(ax) < ((b["c"] as Vector3) - far).dot(ax))
		var pick: Dictionary = foes[foes.size() / 2]
		var sq: Variant = GameManager.squads.get(int(pick["sid"]))
		if sq == null:
			continue
		var best: Unit = null
		var bd := INF
		for m in ((sq as Dictionary)["members"] as Array):
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var d: float = (m as Unit).global_position.distance_squared_to(u.global_position)
			if d < bd:
				bd = d
				best = m
		if best != null:
			u.command_attack(best)
			cuts += 1

# ── ОЖИВЛЕНИЕ ───────────────────────────────────────────────────────────────

func _tick_revive(now: float) -> void:
	for f in GameManager.lair_spots:
		if GameManager.lair_for(int(f)) != null:
			continue
		if not GameManager.lair_fell_at.has(f):
			continue
		if now - float(GameManager.lair_fell_at[f]) < _Spawn.LAIR_REVIVE_SEC:
			continue
		revive(int(f))

## Поставить пень стороны f запечатанным (стенды зовут напрямую)
func revive(f: int) -> Node:
	var l: Node = GameManager.restore_lair(f, true)
	if l != null:
		GameManager.lair_fell_at.erase(f)
		revives += 1
		GameManager.tm_event("lair_revive", {"side": f})
	return l
