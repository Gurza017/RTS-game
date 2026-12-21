extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## РАЗБИТЫЙ ОТРЯД ОРДЫ УХОДИТ ЛЕЧИТЬСЯ В ЛАГЕРЬ (ТЗ 14.11.2026, п. 2,
## ручка perf_config.horde_mend)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба (скриншот 2): разбитый отряд гоблинов отбегал в панике, а по её концу
## снова лез в мясорубку кучками по 5-10 и гиб. Корень: паника у орды кончалась
## ничем — очередь лечения (GameManager._enter_heal_queue) только для игрока,
## гарнизона у хижин нет (ТЗ 11.10.2026, GoblinHut.garrison_limit = 0), и отряд
## оставался в волне: штаб (_hq_execute) видел «отряд без дела» и тут же
## выдавал ему атаку прежней цели, снимая отход.
##
## Теперь отряд, сорвавшийся в панику (или уже отбегавший), ВЫХОДИТ ИЗ ВОЛНЫ:
##   panic — ждёт конца ступора (бегство ведёт мораль, приказов не слушает);
##   go    — бегом в режиме отхода к своей хижине (на удары не разворачивается);
##   wait  — хижина занята другим отрядом: стоит в очереди у неё;
##   mend  — у хижины: лечится и доукомплектовывается ЗА ЕДУ (цена головы —
##           SQUAD_PRICE / штат: бесплатный добор и был причиной снятия
##           гарнизона 11.10), затем — на площадку сбора (_to_muster) и в
##           следующие волны как «вернувшийся».
## Одна хижина лечит один отряд за раз; остальные ждут очередью на луче от неё.

const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Spawn  := preload("res://scripts/spawn_config.gd")
const _OptHM  := preload("res://scripts/perf_config.gd")

## Точка лечения — от центра хижины, м
const MEND_SERVE_R := 7.0
## Шаг очереди ожидания на луче от хижины, м
const MEND_QUEUE_STEP := 10.0
## Дошёл до своей точки (центр отряда), м
const MEND_ARRIVE_M := 7.0
## Лечение — доля запаса жизни в секунду
const MEND_HEAL_FRAC_SEC := 0.05
## Новобранцев в секунду у хижины
const MEND_REFILL_PER_SEC := 3
## Дольше у хижины не держим (дорого или потолок орды), с
const MEND_MAX_SEC := 60.0
## Вставший без дела в дороге получает приказ снова не чаще, с
const MEND_REISSUE_SEC := 8.0
## Штраф выбора хижины за каждый отряд, уже закреплённый за ней, м
const MEND_HUT_BUSY_M := 25.0

## Отряд разбит: в панике или уже отбегал (panic_runs). Отряд полководца
## отходит своим мозгом (PigBossCommander) — не наш
static func broken(ai, sid: int) -> bool:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null or bool((sq as Dictionary).get("boss", false)) or ai._is_boss_sid(sid):
		return false
	if String((sq as Dictionary).get("type", "")) == "pig_boss":
		return false
	return GameManager.squad_panicked(sid) or int((sq as Dictionary).get("panic_runs", 0)) > 0

static func start(ai, sid: int) -> void:
	if ai._mend.has(sid):
		return
	ai._mend[sid] = {"st": "panic", "t": ai.clock, "hut": null, "k": 0, "iss": -1.0e9, "ms": 0.0}
	ai.mend_started += 1
	ai._drop_orders(sid)

static func tick(ai, dt: float) -> void:
	if ai._mend.is_empty():
		return
	for sid in ai._mend.keys():
		var r: Dictionary = ai._mend[sid]
		if ai._alive_n(int(sid)) == 0:
			_release(ai, int(sid), r)
			ai._mend.erase(sid)
			continue
		match String(r["st"]):
			"panic":
				if GameManager.squad_panicked(int(sid)):
					continue
				if not _pick_hut(ai, int(sid), r):
					_finish(ai, int(sid), r)     # лечиться негде — домой как есть
					continue
				r["st"] = "go"
				_go(ai, int(sid), r, true)
			"go", "wait":
				if not _hut_ok(r["hut"]) and not _pick_hut(ai, int(sid), r):
					_finish(ai, int(sid), r)
					continue
				var hut: Node3D = r["hut"]
				var key: int = hut.get_instance_id()
				var owner: int = int(ai._mend_hut.get(key, 0))
				if owner == 0 or owner == int(sid) or ai._alive_n(owner) == 0 or not ai._mend.has(owner):
					ai._mend_hut[key] = int(sid)
					r["st"] = "mend"
					r["ms"] = 0.0
					_go(ai, int(sid), r, false)
					continue
				var c: Vector3 = ai._centre(int(sid))
				var qp: Vector3 = _queue_point(ai, int(sid), r)
				if c.x != INF and Vector2(c.x - qp.x, c.z - qp.z).length() <= MEND_ARRIVE_M:
					if String(r["st"]) == "go":
						r["st"] = "wait"
						ai.mend_waits += 1
						_go(ai, int(sid), r, false)   # в очереди отход снят: у лагеря отбивается
				elif ai._squad_idle(int(sid)) and ai.clock - float(r["iss"]) >= MEND_REISSUE_SEC:
					_go(ai, int(sid), r, String(r["st"]) == "go")
			"mend":
				if not _hut_ok(r["hut"]):
					r["st"] = "go"
					if not _pick_hut(ai, int(sid), r):
						_finish(ai, int(sid), r)
					else:
						_go(ai, int(sid), r, true)
					continue
				var c2: Vector3 = ai._centre(int(sid))
				var sp: Vector3 = _serve_point(r)
				if c2.x == INF or Vector2(c2.x - sp.x, c2.z - sp.z).length() > MEND_ARRIVE_M + 4.0:
					if ai._squad_idle(int(sid)) and ai.clock - float(r["iss"]) >= MEND_REISSUE_SEC:
						_go(ai, int(sid), r, false)
					continue
				r["ms"] = float(r["ms"]) + dt
				var healed: bool = _heal(ai, int(sid), dt)
				var full: bool = _refill(ai, int(sid), sp, dt)
				if (healed and full) or float(r["ms"]) >= MEND_MAX_SEC:
					ai.mend_done += 1
					_finish(ai, int(sid), r)

static func _hut_ok(h) -> bool:
	return h != null and is_instance_valid(h) and not (h as Building).is_dead()

## Ближайшая живая хижина (малая или главная хата) с поправкой на занятость
static func _pick_hut(ai, sid: int, r: Dictionary) -> bool:
	_release(ai, sid, r)
	var c: Vector3 = ai._centre(sid)
	if c.x == INF:
		return false
	var best: Node3D = null
	var bd := INF
	var load: Dictionary = {}
	for s in ai._mend:
		var h = (ai._mend[s] as Dictionary).get("hut")
		if _hut_ok(h):
			var k: int = (h as Node).get_instance_id()
			load[k] = int(load.get(k, 0)) + 1
	for h2 in ai._huts_alive():
		var p: Vector3 = (h2 as Node3D).global_position
		var d: float = Vector2(p.x - c.x, p.z - c.z).length() \
			+ MEND_HUT_BUSY_M * float(load.get((h2 as Node).get_instance_id(), 0))
		if d < bd:
			bd = d
			best = h2
	if best == null:
		return false
	r["hut"] = best
	# Луч очереди — от хижины к отряду (со стороны, откуда пришёл)
	var hp: Vector3 = best.global_position
	var dir := Vector3(c.x - hp.x, 0.0, c.z - hp.z)
	if dir.length_squared() < 1e-4:
		dir = Vector3.BACK
	r["dir"] = dir.normalized()
	r["k"] = int(load.get(best.get_instance_id(), 0))
	return true

static func _serve_point(r: Dictionary) -> Vector3:
	var hp: Vector3 = (r["hut"] as Node3D).global_position
	return GameManager.land_target(hp + (r["dir"] as Vector3) * MEND_SERVE_R)

static func _queue_point(_ai, _sid: int, r: Dictionary) -> Vector3:
	var hp: Vector3 = (r["hut"] as Node3D).global_position
	var k: int = maxi(int(r["k"]), 1)
	return GameManager.land_target(hp + (r["dir"] as Vector3) * (MEND_SERVE_R + MEND_QUEUE_STEP * float(k)))

## run — бегом в отходе (дорога из боя); иначе шагом и без отхода (у лагеря)
static func _go(ai, sid: int, r: Dictionary, run: bool) -> void:
	var goal: Vector3 = _serve_point(r) if String(r["st"]) == "mend" else _queue_point(ai, sid, r)
	ai._wake_squad(sid)
	ai._order_move(sid, goal, run, run)
	r["iss"] = ai.clock

static func _release(ai, sid: int, r: Dictionary) -> void:
	var h = r.get("hut")
	if h != null and is_instance_valid(h):
		var k: int = (h as Node).get_instance_id()
		if int(ai._mend_hut.get(k, 0)) == sid:
			ai._mend_hut.erase(k)

static func _finish(ai, sid: int, r: Dictionary) -> void:
	_release(ai, sid, r)
	ai._mend.erase(sid)
	# Выход из лечения — свежий отряд: паника снова положена (как у игрока)
	GameManager.squad_note_healed(sid)
	ai._to_muster(sid)

## true — все живые с полным запасом
static func _heal(ai, sid: int, dt: float) -> bool:
	var all_full := true
	for m in ai._alive(sid):
		var u := m as Unit
		if u.current_health < u.max_health:
			u.current_health = minf(u.max_health, u.current_health + u.max_health * MEND_HEAL_FRAC_SEC * dt)
			ai.mend_healed_hp += 1
			if u.current_health < u.max_health:
				all_full = false
	return all_full

## Добор до штата за еду; true — штат полон или добрать нечем (еда/потолок)
static func _refill(ai, sid: int, at: Vector3, dt: float) -> bool:
	var t: String = ai._type(sid)
	# Штат — сколько в отряде было (squads[sid]["full"]): потолок орды мог
	# урезать покупку, и добор до уставных 100 рождал бы бойцов сверх купленного
	var full: int = mini(GameManager.squad_full_size(sid), int(_GobCfg.SQUAD_SIZE.get(t, 0)))
	var alive: int = ai._alive_n(sid)
	var mn = ai.main if ai.main != null else GameManager.main
	var queued: bool = _OptHM.wave_spawn_ms > 0.0 and mn != null and mn.has_method("horde_enqueue_refill")
	if queued:
		# Заказанные, но ещё не родившиеся (очередь рождения) — уже в штате
		var pend: int = int(mn.call("horde_pending_of", sid))
		if pend > 0 and full <= alive + pend:
			return false
		alive += pend
	if full <= alive or mn == null:
		return true
	var scene: PackedScene = Building.PRELOAD_SCENES.get(t)
	if scene == null:
		return true
	var per_head: float = float((_Spawn.SQUAD_PRICE as Dictionary).get(t, 300.0)) / float(maxi(full, 1))
	var food: float = ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD)
	var n: int = mini(full - alive, maxi(int(ceil(float(MEND_REFILL_PER_SEC) * dt)), 1))
	n = mini(n, int(floor(food / maxf(per_head, 0.01))))
	n = mini(n, _Spawn.horde_cap(ai.clock) - int(mn.call("horde_alive")))
	if n <= 0:
		return true
	if queued:
		mn.call("horde_enqueue_refill", sid, t, alive, n, full, at)
	for i in range(0 if queued else n):
		var nu = mn.call("_horde_one", scene, sid, alive + i, full, at)
		# Добор отряда с рангом получает его прибавки (ручка horde_wave_vet): прежде
		# новобранец в ветеранском отряде шёл без них
		if _OptHM.horde_wave_vet and nu != null and is_instance_valid(nu):
			GameManager.apply_squad_bonuses_to(sid, nu)
	ResourceManager.set_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_FOOD, food - per_head * float(n))
	ai.food_spent += per_head * float(n)
	ai.mend_refilled += n
	GameManager.refresh_squad_banner(sid)
	return alive + n >= full
