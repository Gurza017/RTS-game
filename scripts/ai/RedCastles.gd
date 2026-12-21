extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ВТОРАЯ И ТРЕТЬЯ КРЕПОСТИ КРАСНОГО (ТЗ 05.11.2026, второе письмо, п. 7)
## ═══════════════════════════════════════════════════════════════════════════
## Ручка perf_config.ai_multi_castle. Красный ставит до AI_CASTLES_MAX крепостей
## (главная в счёте), каждая новая — СТРОГО у золотого рудника (Mine) в
## AI_CASTLE2_MINE_MIN..MAX м от него, не ближе AI_CASTLE2_HOME_MIN к своей
## главной и AI_CASTLE2_FOE_MIN к чужой базе, на проходимой площадке.
##
## Условия закладки (все сразу):
##   • главная база отстроена: барак, кузница, стрелковая, не меньше
##     AI_CASTLE2_HOUSES домов, пограничные башни AI_TOWERS поставлены;
##   • банк покрывает цену следующей крепости × AI_CASTLE2_RESERVE_MULT
##     (цена — общая build_cost_for с прогрессией, как у игрока);
##   • армия не потеряна и ничего ключевого не перестраивается;
##   • не чаще одной закладки в AI_CASTLE2_GAP_SEC, одна стройка крепости за раз;
##   • рудник жив и не сломан, у него ещё нет своей крепости.
## Стройка — артелью AI_REBUILD_CREW, тем же EnemyAI._start_site.
##
## Новая крепость сразу укрепляется: AI_CASTLE2_TOWERS вышек на
## AI_CASTLE2_TOWER_DIST м со стороны противника (стройка — в общем потоке, по
## одной), затем работы по одной за такт: облицовка до AI_CASTLE2_FORT_LEVEL
## (Tower.fort_start) и баллиста (Tower.ballista_*, только через has_method —
## API баллист может не быть) — когда деньги сверх резерва армии.
##
## Склад и найм: крепость — is_dropoff, рабочие сдают добычу в ближайшую
## (GameManager.get_nearest_dropoff); рабочего нанимает свободная крепость,
## если очередь главной занята (EnemyAI._economy → hire_castle).
## Главная — EnemyAI._find_castle: пала главная — главной становится
## ближайшая живая, якорь охраны переезжает (HomeGuard.rebase).

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _GS := preload("res://scripts/game_settings.gd")

## Сторона ИИ (EnemyAI.set_side); красный по умолчанию
var F: int = 1

var ai = null                      # EnemyAI

## Стенды и телеметрия
var castles_started: int = 0
var towers_started: int = 0
var fort_starts: int = 0
var ballista_starts: int = 0
var held_no_spot: int = 0
## Когда заложена последняя новая крепость (игровые мс)
var last_castle_ms: int = -1000000000

## Радиус «вышка этой крепости», м
const OUTPOST_TOWER_R := 20.0
## Рудник уже «занят» своей крепостью, если она ближе этого, м
const MINE_TAKEN_R := 30.0
## Свободное место вокруг площадки крепости и вышки, м
const CASTLE_CLEAR_R := 9.0
const TOWER_CLEAR_R := 5.0
## Полугабарит крепости для проверки проходимости углов, м
const CASTLE_HALF := 4.0
## Углы перебора площадки вокруг рудника
const SPOT_ANGLES := 16

func reset() -> void:
	castles_started = 0
	towers_started = 0
	fort_starts = 0
	ballista_starts = 0
	held_no_spot = 0
	last_castle_ms = -1000000000

func on() -> bool:
	return _Opt.ai_multi_castle

func _tree() -> SceneTree:
	return ai.main.get_tree()

## Живые крепости красного (главная в их числе)
func strongholds() -> Array:
	var out: Array = []
	for b in _tree().get_nodes_in_group(Constants.building_group(F)):
		if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold() \
				and not (b as Castle).is_dead():
			out.append(b)
	return out

## Новые крепости (все живые, кроме главной)
func outposts(main_castle: Castle) -> Array:
	var out: Array = []
	for c in strongholds():
		if c != main_castle:
			out.append(c)
	return out

func _is_tower(b: Node) -> bool:
	if not (b is Building):
		return false
	var bid: String = (b as Building).building_id
	if b.get("target_id") != null:
		bid = String(b.get("target_id"))
	return bid == "tower"

## Вышки (стоящие и стройки) у точки
func towers_near(p: Vector3, r: float) -> Array:
	var out: Array = []
	for grp in [Constants.building_group(F), "construction_sites"]:
		for b in _tree().get_nodes_in_group(grp):
			if not is_instance_valid(b) or int(b.get("faction")) != F or (b as Building).is_dead():
				continue
			if not _is_tower(b):
				continue
			var q: Vector3 = (b as Node3D).global_position
			if Vector2(q.x - p.x, q.z - p.z).length() < r:
				out.append(b)
	return out

## Точка вблизи ЛЮБОЙ крепости красного — домашняя (для счёта пограничных башен)
func near_any_stronghold(p: Vector3, r: float) -> bool:
	for c in strongholds():
		var q: Vector3 = (c as Node3D).global_position
		if Vector2(q.x - p.x, q.z - p.z).length() < r:
			return true
	return false

# ─────────────────────────────────────────────────────────────────────────────
# ШАГ СТРОЙКИ (из EnemyAI._construction, одна стройка за раз)
# ─────────────────────────────────────────────────────────────────────────────
## true — площадка заложена, такт стройки на этом кончается
func build_step(main_castle: Castle, houses: int, border_towers: int) -> bool:
	if not on() or main_castle == null:
		return false
	if _castle_step(main_castle, houses, border_towers):
		return true
	return _tower_step(main_castle)

## Готова ли главная база к экспансии; пусто — готова, иначе причина (стенды)
func base_ready(houses: int, border_towers: int) -> String:
	var bar := false
	var smi := false
	var arc := false
	for b in _tree().get_nodes_in_group(Constants.building_group(F)):
		if not is_instance_valid(b) or (b as Building).is_dead():
			continue
		if b is Barracks:
			bar = true
		elif b is Smithy:
			smi = true
		elif (b as Building).building_id == "archery":
			arc = true
	if not (bar and smi and arc):
		return "нет барака/кузницы/стрелковой"
	if houses < _AICfg.AI_CASTLE2_HOUSES:
		return "домов %d" % houses
	if _AICfg.AI_BUILD_TOWERS and border_towers < _AICfg.AI_TOWERS:
		return "пограничных башен %d" % border_towers
	return ""

## Почему крепость сейчас не закладывается; пусто — можно (стенды, лог)
var last_hold: String = ""

func _castle_step(main_castle: Castle, houses: int, border_towers: int) -> bool:
	last_hold = ""
	# Потолок и пауза — от сценария партии (classic — числа конфига)
	if strongholds().size() + ai._sites_count("castle") >= ai.scn.castles_max():
		last_hold = "предел крепостей"
		return false
	if ai._site_in_progress("castle"):
		last_hold = "крепость уже строится"
		return false
	if Unit.game_ms() - last_castle_ms < int(ai.scn.castle_gap_sec() * 1000.0):
		last_hold = "пауза между закладками"
		return false
	var why: String = base_ready(houses, border_towers)
	if not why.is_empty():
		last_hold = why
		return false
	if ai.rebuilding:
		last_hold = "перестройка"
		return false
	if ai._had_army and ai.army_size() < _AICfg.ARMY_LOST_THRESHOLD:
		last_hold = "армия потеряна"
		return false
	var cost: Dictionary = GameManager.build_cost_for(F, "castle")
	var need: Dictionary = {}
	for k in cost:
		need[k] = ceilf(float(cost[k]) * _AICfg.AI_CASTLE2_RESERVE_MULT)
	if not ResourceManager.can_afford(F, need):
		last_hold = "нет запаса на крепость"
		return false
	var spot: Vector3 = castle_spot(main_castle)
	if spot.x == INF:
		held_no_spot += 1
		last_hold = "нет площадки у рудника"
		return false
	if not ai._start_site("castle", spot, false, _AICfg.AI_REBUILD_CREW):
		last_hold = "закладка отклонена"
		return false
	castles_started += 1
	last_castle_ms = Unit.game_ms()
	ai.last_action += "|заложена крепость у рудника"
	return true

## Чужие базы: крепости игрока и хижины орды
func _foe_bases() -> Array:
	var out: Array = []
	for fac in Constants.other_factions(F):
		for b in _tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold() \
					and not (b as Castle).is_dead():
				out.append((b as Node3D).global_position)
	return out

## Золотые рудники-кандидаты: живые, не сломанные, ничьи или свои
func gold_mines() -> Array:
	var out: Array = []
	for grp in ["neutral_buildings", Constants.building_group(F)]:
		for b in _tree().get_nodes_in_group(grp):
			if not is_instance_valid(b) or not (b is Mine) or (b as Building).is_dead():
				continue
			if bool(b.get("broken")):
				continue
			out.append(b)
	return out

static func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Площадка новой крепости: ближайший к главной подходящий рудник, точка на
## кольце MINE_MIN..MAX вокруг него, первые углы — к своей главной (тыл);
## Vector3.INF — подходящей нет
func castle_spot(main_castle: Castle) -> Vector3:
	var home: Vector3 = main_castle.global_position
	var foes: Array = _foe_bases()
	var owned: Array = strongholds()
	for s in _tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and int(s.get("faction")) == F and String(s.get("target_id")) == "castle":
			owned.append(s)
	var mines: Array = gold_mines()
	# Сценарий «Защита»: крепость — только у НИЖНЕГО рудника (EnemyAI.lower_mine)
	if ai.scn.mine_target() == "lower":
		var lm: Node3D = ai.lower_mine()
		mines = [lm] if lm != null and mines.has(lm) else []
	mines.sort_custom(func(a, b): return _d2((a as Node3D).global_position, home) \
		< _d2((b as Node3D).global_position, home))
	for m in mines:
		var mp: Vector3 = (m as Node3D).global_position
		var taken := false
		for c in owned:
			if _d2((c as Node3D).global_position, mp) < MINE_TAKEN_R:
				taken = true
				break
		if taken:
			continue
		var p: Vector3 = _ring_spot(mp, home, foes, owned)
		if p.x != INF:
			return p
	return Vector3.INF

func _ring_spot(mp: Vector3, home: Vector3, foes: Array, owned: Array) -> Vector3:
	var to_home := Vector3(home.x - mp.x, 0.0, home.z - mp.z)
	var a0: float = atan2(to_home.z, to_home.x) if to_home.length() > 0.1 else 0.0
	var mid: float = (_AICfg.AI_CASTLE2_MINE_MIN + _AICfg.AI_CASTLE2_MINE_MAX) * 0.5
	for r in [mid, _AICfg.AI_CASTLE2_MINE_MIN + 0.5, _AICfg.AI_CASTLE2_MINE_MAX - 0.5]:
		for k in range(SPOT_ANGLES):
			# 0, +1, -1, +2, -2 … шага от направления к дому
			var step: int = (k + 1) / 2 * (1 if k % 2 == 1 else -1)
			var a: float = a0 + TAU * float(step) / float(SPOT_ANGLES)
			var raw := Vector3(mp.x + cos(a) * float(r), 0.0, mp.z + sin(a) * float(r))
			var p: Vector3 = GameManager.land_target(raw)
			var dm: float = _d2(p, mp)
			# land_target мог вынести точку — кольцо проверяется по факту
			if dm < _AICfg.AI_CASTLE2_MINE_MIN or dm > _AICfg.AI_CASTLE2_MINE_MAX:
				continue
			if _d2(p, home) < _AICfg.AI_CASTLE2_HOME_MIN:
				continue
			var bad := false
			for f in foes:
				if _d2(p, f) < _AICfg.AI_CASTLE2_FOE_MIN:
					bad = true
					break
			if bad:
				continue
			for c in owned:
				if _d2(p, (c as Node3D).global_position) < _AICfg.AI_CASTLE2_HOME_MIN:
					bad = true
					break
			if bad or not _footprint_ok(p, CASTLE_HALF):
				continue
			if not _spot_free(p, CASTLE_CLEAR_R):
				continue
			return p
	return Vector3.INF

## Центр и четыре угла габарита проходимы (не лес, не вода, не фундамент)
func _footprint_ok(p: Vector3, half: float) -> bool:
	if not GameManager.is_passable(p.x, p.z):
		return false
	for o in [Vector2(half, half), Vector2(-half, half), Vector2(half, -half), Vector2(-half, -half)]:
		var v: Vector2 = o
		if not GameManager.is_passable(p.x + v.x, p.z + v.y):
			return false
	if ai.main.has_method("is_water") and bool(ai.main.call("is_water", p.x, p.z)):
		return false
	return true

## Ни одной постройки (любой стороны), стройки и рудника ближе r
func _spot_free(p: Vector3, r: float) -> bool:
	for grp in [Constants.building_group(F), "construction_sites", "sheep_pens", "neutral_buildings",
			"player_buildings", "goblin_buildings"]:
		for b in _tree().get_nodes_in_group(grp):
			if not is_instance_valid(b) or not (b is Node3D):
				continue
			if _d2((b as Node3D).global_position, p) < r:
				return false
	return true

## Вышки вокруг новых крепостей: по одной стройке за шаг
func _tower_step(main_castle: Castle) -> bool:
	if not ai._army_wood_ok():
		return false
	for c in outposts(main_castle):
		var cp: Vector3 = (c as Node3D).global_position
		var have: int = towers_near(cp, OUTPOST_TOWER_R).size()
		if have >= _AICfg.AI_CASTLE2_TOWERS:
			continue
		var spot: Vector3 = tower_spot(c as Castle)
		if spot.x == INF:
			continue
		if ai._start_site("tower", spot, false, ai.BUILD_CREW):
			towers_started += 1
			ai.last_action += "|вышка у новой крепости"
			return true
		return false            # не по карману — ждём, следующей не трогаем
	return false

## Точка вышки: на AI_CASTLE2_TOWER_DIST от крепости, на стороне к противнику
## (к базе игрока), веером 0 / +50° / −50° / +100° / −100°
func tower_spot(c: Castle) -> Vector3:
	var cp: Vector3 = c.global_position
	var foe: Vector3 = ai._player_base_pos()
	if foe == Vector3.ZERO:
		foe = ai.main.PLAYER_BASE_ANCHOR
	var axis := Vector3(foe.x - cp.x, 0.0, foe.z - cp.z)
	var a0: float = atan2(axis.z, axis.x) if axis.length() > 0.1 else 0.0
	var busy: Array = towers_near(cp, OUTPOST_TOWER_R + 6.0)
	for deg in [0.0, 50.0, -50.0, 100.0, -100.0, 150.0, -150.0]:
		var a: float = a0 + deg_to_rad(float(deg))
		var p: Vector3 = GameManager.land_target(cp + Vector3(cos(a), 0.0, sin(a)) * _AICfg.AI_CASTLE2_TOWER_DIST)
		if _d2(p, cp) > OUTPOST_TOWER_R - 1.0:
			continue
		var clash := false
		for t in busy:
			if _d2((t as Node3D).global_position, p) < 7.0:
				clash = true
				break
		if clash or not _footprint_ok(p, 1.7) or not _spot_free(p, TOWER_CLEAR_R):
			continue
		return p
	return Vector3.INF

# ─────────────────────────────────────────────────────────────────────────────
# ТАКТ: УКРЕПЛЕНИЕ И БАЛЛИСТЫ — ОДНА РАБОТА ЗА ТАКТ
# ─────────────────────────────────────────────────────────────────────────────
func tick(main_castle: Castle) -> void:
	if not on() or main_castle == null:
		return
	if not _money_ok():
		return
	var ballista_on: bool = ballista_enabled()
	for c in outposts(main_castle):
		for t in towers_near((c as Node3D).global_position, OUTPOST_TOWER_R):
			if (t as Node).is_in_group("construction_sites"):
				continue
			if _work_on(t as Building, ballista_on):
				return

## Деньги сверх резерва армии: дерево (как у науки) и золото
func _money_ok() -> bool:
	if not ai._army_wood_ok():
		return false
	return ResourceManager.get_amount(F, Constants.RESOURCE_GOLD) > _AICfg.AI_RESEARCH_GOLD_RESERVE

## Одна работа на вышке; true — заказана
func _work_on(t: Building, ballista_on: bool) -> bool:
	if t.has_method("fort_start") and int(t.get("fort_level")) < _AICfg.AI_CASTLE2_FORT_LEVEL:
		if bool(t.call("fort_busy")):
			return false
		if bool(t.call("fort_start")):
			fort_starts += 1
			ai.last_action += "|укрепление вышки"
			return true
		return false
	if not ballista_on or not t.has_method("ballista_start"):
		return false
	var installed: bool = t.has_method("ballista_installed") and bool(t.call("ballista_installed"))
	if not installed:
		if t.has_method("ballista_can_install") and not bool(t.call("ballista_can_install")):
			return false
		if bool(t.call("ballista_start")):
			ballista_starts += 1
			ai.last_action += "|баллиста на вышку"
			return true
		return false
	if t.has_method("ballista_upgrade_start") and bool(t.call("ballista_upgrade_start")):
		ballista_starts += 1
		ai.last_action += "|улучшение баллисты"
		return true
	return false

## Тумблер баллист в game_settings: метода нет — считаем включённым (решает
## сама башня через ballista_can_install)
static var _bal_checked: bool = false
static var _bal_has: bool = false
static func ballista_enabled() -> bool:
	if not _bal_checked:
		_bal_checked = true
		for m in (_GS as GDScript).get_script_method_list():
			# Тумблер «Баллисты на башнях» — game_settings.ballistae()
			if String((m as Dictionary).get("name", "")) == "ballistae":
				_bal_has = true
				break
	if not _bal_has:
		return true
	# Через Variant: метода может не быть при разборе этого файла
	var gs: Variant = _GS
	return bool((gs as Object).call("ballistae"))

## Крепость для найма рабочего: главная, а занята её очередь — свободная новая
func hire_castle(main_castle: Castle) -> Castle:
	if not on() or main_castle == null or main_castle.production_queue.is_empty():
		return main_castle
	for c in outposts(main_castle):
		if (c as Castle).production_queue.is_empty():
			return c as Castle
	return main_castle
