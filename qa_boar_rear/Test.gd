extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: СВИНОКОННИЦА В ТЫЛ/ФЛАНГ И ОТРЯДНОЕ АГРО (ТЗ 27.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A. Живой отряд кабанов на скаку в СПИНУ стоящим копейщикам: касания —
##      тыл/фланг, а не «лоб» (ручка boar_rear_charge), натиск состоялся
##   B. То же во ФЛАНГ
##   C. В ЛОБ: копья держат — касаний «тыл» нет
##   D. Отряд кабанов в покое сам замечает чужой отряд краем — в бой идёт
##      ВЕСЬ отряд, никто не стоит на месте и посередине (aggro_whole_squad)
## Ожидание — физкадрами (правило 11). Запуск:
##   godot --headless --path . res://qa_boar_rear/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _CavImpact := preload("res://scripts/units/CavalryImpactHandler.gd")
const RIDER := "res://scenes/units/GoblinPigRider.tscn"
const SPEAR := "res://scenes/units/Spearman.tscn"
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(300.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_boar_rear: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(path: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = load(path).instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## Блок cols×rows с шагом gap, фронт — +Z (курс отряда задаётся явно)
func _block(path: String, fac: int, kind: String, at: Vector3, cols: int, rows: int,
		gap: float, course: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	var side := Vector3(course.z, 0.0, -course.x)
	var slots: Array = []
	for i in range(cols * rows):
		var col: int = i % cols
		var row: int = i / cols
		var p := at + side * ((float(col) - float(cols - 1) * 0.5) * gap) - course * (float(row) * gap)
		var u := _spawn(path, fac, p)
		u.post_pos = u.global_position
		u._facing = course
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	# Разметка и стойка — как у песочницы (DevSandbox._spawn_block/spawn):
	# без разметки курса у отряда нет (squad_course → ноль)
	GameManager.squad_set_formation(sid, slots, course, false)
	if kind == "goblin_rider":
		for u2 in men:
			(u2 as Unit).set_stance("attack")
		GameManager.on_squad_stance(sid, "attack")
	return [sid, men]

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _alive(men: Array) -> Array:
	var o: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			o.append(u)
	return o

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.world_bounds_enabled = false
	await pframes(4)
	print("  ручки: boar_rear_charge=%s aggro_whole_squad=%s rider_cav_leash=%s boar_charge_strict=%s" % [
		str(_Opt.boar_rear_charge), str(_Opt.aggro_whole_squad), str(_Opt.rider_cav_leash),
		str(_Opt.boar_charge_strict)])
	await _charge_case("A", "тыл", Vector3(-1500.0, 0.0, -1500.0), Vector3(0.0, 0.0, -1.0))
	await _charge_case("B", "фланг", Vector3(-1500.0, 0.0, -1400.0), Vector3(1.0, 0.0, 0.0))
	await _charge_case("C", "лоб", Vector3(-1500.0, 0.0, -1300.0), Vector3(0.0, 0.0, 1.0))
	await _aggro_case()
	_finish()

## Отряд кабанов стартует в 24 м с указанной стороны от стоящих копейщиков
## (фронт +Z) и получает приказ на их отряд
func _charge_case(tag: String, what: String, p0: Vector3, side: Vector3) -> void:
	print("\n── %s. Натиск: %s ──" % [tag, what])
	var sp: Array = _block(SPEAR, P, "spearman", p0, 6, 3, 1.0, Vector3(0.0, 0.0, 1.0))
	var start: Vector3 = p0 + side * 24.0 + Vector3(0.0, 0.0, -1.0)
	var rd: Array = _block(RIDER, G, "goblin_rider", start, 4, 2, 1.6, -side)
	await pframes(10)
	var h0: PackedInt32Array = _CavImpact.hits.duplicate()
	var c0: int = Unit.boar_charges
	var hp0: float = 0.0
	for u in sp[1]:
		hp0 += (u as Unit).current_health
	GameManager.squad_attack_squad(int(rd[0]), int(sp[0]), true)
	await pframes(420)
	var dh := [_CavImpact.hits[0] - h0[0], _CavImpact.hits[1] - h0[1], _CavImpact.hits[2] - h0[2]]
	var hp1: float = 0.0
	for u in _alive(sp[1]):
		hp1 += (u as Unit).current_health
	var charges: int = Unit.boar_charges - c0
	print("  касаний: лоб %d, фланг %d, тыл %d; натисков %d; запас копейщиков %.0f → %.0f; отказов взвода %d, по скорости %d, взводов сбоку %d" % [
		dh[0], dh[1], dh[2], charges, hp0, hp1, Unit.boar_arm_rejects, Unit.boar_slow_rejects, Unit.boar_side_arms])
	if tag == "C":
		verdict("C1 в лоб касаний «тыл» нет (копья держат лоб)", dh[2] == 0, str(dh))
	else:
		var sidehits: int = dh[1] + dh[2]
		verdict("%s1 натиск состоялся (касаний > 0)" % tag, dh[0] + sidehits > 0, str(dh))
		verdict("%s2 касания %s засчитаны не «лбом» (не-лоб ≥ 70 %%)" % [tag, what],
			sidehits > 0 and float(sidehits) >= 0.7 * float(dh[0] + sidehits), str(dh))
		verdict("%s3 копейщики потеряли запас (удар прошёл)" % tag, hp1 < hp0 * 0.95,
			"%.0f → %.0f" % [hp0, hp1])
	_kill_all(sp[1])
	_kill_all(rd[1])
	await pframes(10)

## Отряд кабанов вытянут в линию 30 м; чужой отряд встаёт в 14 м от ОДНОГО
## края — его видят ближние, дальние за своим радиусом
func _aggro_case() -> void:
	print("\n── D. Отряд кабанов сам заметил врага краем ──")
	var p0 := Vector3(-1300.0, 0.0, -1500.0)
	var rd: Array = _block(RIDER, G, "goblin_rider", p0, 10, 1, 3.2, Vector3(0.0, 0.0, 1.0))
	var rsid: int = int(rd[0])
	await pframes(20)
	# Край линии — x = p0.x − 14.4; копейщики в 14 м за ним
	var foe: Array = _block(SPEAR, P, "spearman", p0 + Vector3(-30.0, 0.0, 0.0), 4, 3, 1.0,
		Vector3(1.0, 0.0, 0.0))
	var e0: int = GameManager.aggro_squad_engages
	var mid_idle := 0
	var stay_idle := 0
	var engaged := 0
	var fc := Vector3(p0.x - 30.0, 0.0, p0.z)
	await pframes(300)
	for u in _alive(rd[1]):
		var uu := u as Unit
		var d: float = Vector2(uu.global_position.x - fc.x, uu.global_position.z - fc.z).length()
		var busy: bool = uu.attack_target != null or d < 8.0
		if busy:
			engaged += 1
		elif d < 25.0:
			mid_idle += 1
		else:
			stay_idle += 1
	var n: int = _alive(rd[1]).size()
	print("  в бою/у врага %d, стоят на месте %d, висят посередине %d (из %d живых), отрядных вступлений %d" % [
		engaged, stay_idle, mid_idle, n, GameManager.aggro_squad_engages - e0])
	verdict("D1 в бой втянулся весь отряд (≥ 90 %% живых)", n > 0 and float(engaged) >= 0.9 * float(n),
		"%d из %d" % [engaged, n])
	verdict("D2 никто не висит посередине", mid_idle == 0, "%d" % mid_idle)
	verdict("D3 решение принято отрядом (squad_aggro_engage)", GameManager.aggro_squad_engages > e0 or not _Opt.aggro_whole_squad)
	_kill_all(rd[1])
	_kill_all(foe[1])
	await pframes(10)
