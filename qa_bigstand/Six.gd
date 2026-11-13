extends "res://qa_bigstand/Test.gd"
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД 6000: ТРИ АРМИИ В ОДНОЙ СВАЛКЕ (ТЗ 09.11.2026, третье письмо, п. 1-2)
## ═══════════════════════════════════════════════════════════════════════════
## ЖИВАЯ ПАРТИЯ КАК ЕСТЬ (туман, HUD, орда и гноллы, крепости красного), у пня
## партии ставятся три армии:
##   • игрок PLAYER — копейщики, лучники, мечники, ДВУРУЧНИКИ, ВСАДНИКИ,
##     КАТАПУЛЬТЫ (монахи — только при monk=1: умолчание партии «без монаха»);
##   • красный RED — тот же состав (ИИ красного по умолчанию ВЫКЛЮЧЕН: его
##     _regroup усыновил бы отряды и увёл их домой — redai=1 оставляет живым);
##   • орда HORDE — гоблины, свиноконница, туши, гноллы, тролли пня.
## Фазы: A IDLE, B MARCH (игрок строем 25 м), C CLASH (все на всех, с
## профилем по веткам при detail=1), D CLASH-LATE (та же свалка позже, ЧЕСТНО).
## Метрики фаз — _measure/_summary базового стенда (физтик, кадр логики, стена
## кадра, GC, приказы, сканы, навигация, дрожание). СВОЁ — АУДИТ «под капотом»:
##   • СМЕНЫ ЦЕЛИ (Unit.tgt_*: взял / сменил / бросил / качнулся назад за 3 с),
##     по родам войск; «стоит с целью вне досягаемости и не идёт» — по снимку;
##   • ЗАСТРЕВАНИЯ ПО МЕСТУ: MOVING, сместился < 0.2 м за 0.5 с — ячейки 10 м
##     с разбором причины (лес, вода, фундамент, чужое тело, свои тела);
##   • РАЗРЫВЫ ОТРЯДОВ: бойцов дальше 2.5 полуширины (не ближе 10 м) от медианы
##     отряда; отрядов «разорванных» (> 25 % оторвавшихся), по сторонам.
## Вердикты: НЕ ПРОШЛО только на инвариантах (боя не было; SCRIPT ERROR ищет
## запускающий). Честный FPS — ТОЛЬКО В ОКНЕ.
## Запуск: godot --headless --path . res://qa_bigstand/Six.tscn -- player=2400
##   red=1800 horde=1800 secs=25 late=15 idle=6 march=10 detail=1 monk=0 redai=0

const _GS := preload("res://scripts/game_settings.gd")
const OWN_D := 40.0
const STUCK_WIN := 30            # окно снимка застреваний, физкадров (0.5 с)
const STUCK_MOVE := 0.20         # м за окно — «на месте»
const STUCK_CELL := 10.0
const TORN_FRAC := 0.25

var PLAYER := 2400
var RED := 1800
var HORDE := 1800
var LATE_SEC := 15.0
var MONK := 0
var REDAI := 0
var _own_big: Array = []
var _own_horde: Array = []
var _six_lair = null
var _audits: Array = []
var _no_monk0 := true

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		var kv: PackedStringArray = s.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"player": PLAYER = maxi(int(kv[1]), 10)
			"red": RED = maxi(int(kv[1]), 0)
			"horde": HORDE = maxi(int(kv[1]), 0)
			"late": LATE_SEC = float(kv[1])
			"monk": MONK = int(kv[1])
			"redai": REDAI = int(kv[1])
	super._ready()

func _run() -> void:
	_no_monk0 = _GS.no_monk()
	if MONK == 1:
		_GS.set_no_monk(false)
	if not await _setup():
		_GS.set_no_monk(_no_monk0)
		get_tree().quit()
		return
	var headless: bool = DisplayServer.get_name() == "headless"
	await pframes(WARM)
	var rs: Array = []
	rs.append(await _measure_a("A IDLE (стоят)", IDLE_SEC, headless, true))
	_march(_p_all, Vector3(0.0, 0.0, 25.0), true)
	await pframes(WARM / 2)
	rs.append(await _measure_a("B MARCH (игрок 25 м к орде)", MARCH_SEC, headless, true))
	_stop_all(_p_all)
	await pframes(WARM / 2)
	var k0: Array = _alive3()
	_start_clash()
	await pframes(WARM)
	rs.append(await _measure_a("C CLASH (три армии)", CLASH_SEC, headless, true))
	var k1: Array = _alive3()
	# Приказы переиздаются: отряды, чья цель погибла, снова получают ближайшего
	_start_clash()
	await pframes(WARM / 2)
	rs.append(await _measure_a("D CLASH-LATE", LATE_SEC, headless, false))
	var k2: Array = _alive3()
	_summary(rs, headless)
	_audit_summary(rs)
	var fails := 0
	print("\n═══ ХОД БОЯ: живых игрок / красный / орда: старт %s → после C %s → после D %s ═══" % [str(k0), str(k1), str(k2)])
	if int(k1[0]) + int(k1[1]) + int(k1[2]) >= int(k0[0]) + int(k0[1]) + int(k0[2]):
		fails += 1
		print("  НЕ ПРОШЛО: за CLASH никто не погиб — боя не было")
	print("═════ ИТОГ qa_bigstand/Six: провалов: %d ═════" % fails)
	_GS.set_no_monk(_no_monk0)
	get_tree().quit()

## Все на всех: игрок — на ближайшего из орды и красных, красный — на игрока и
## орду, орда и туши — на ближайшего из людей
func _start_clash() -> void:
	_freeze_wild(false)
	for nm in ["goblin_ai", "gnoll_ai", "cav_commander"]:
		var ai = main.get(nm)
		if ai != null and is_instance_valid(ai) and ai is Node:
			(ai as Node).process_mode = Node.PROCESS_MODE_INHERIT
	var foes_p: Array = _g_all + _r_all
	var foes_r: Array = _p_all + _g_all
	var men: Array = _p_all + _r_all
	for g in _six_lair.get("gnolls"):
		if g != null and is_instance_valid(g):
			foes_p.append(g)
			foes_r.append(g)
	_order_attack(_p_sq, foes_p)
	_order_attack(_r_sq, foes_r)
	_order_attack(_own_horde + _own_big, men)

func _alive3() -> Array:
	return [_alive(_p_all), _alive(_r_all), _alive(_g_all)]

# ── ПОСТАНОВКА ──────────────────────────────────────────────────────────────
func _setup() -> bool:
	seed(7)
	Engine.max_fps = CAP_FPS
	if not DisplayServer.get_name().begins_with("headless"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var opt_inst = _Opt.new()
	for k in _knobs:
		var v: String = String(_knobs[k])
		var cur: Variant = opt_inst.get(k)
		if cur == null:
			print("  ручки %s в perf_config нет" % k)
			continue
		if cur is bool:
			opt_inst.set(k, v == "1" or v == "true")
		elif cur is int:
			opt_inst.set(k, int(v))
		elif cur is float:
			opt_inst.set(k, float(v))
		else:
			opt_inst.set(k, v)
		print("  ручка %s = %s" % [k, str(opt_inst.get(k))])
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.call_deferred("thaw_lairs_now")
	await frames(8)
	await pframes(6)
	# ── МОЗГИ СТОРОН МОЛЧАТ ДО БОЯ ─────────────────────────────────────────
	# Штаб орды берёт в подчинение КАЖДЫЙ новый гоблинский отряд и шлёт его на
	# людей (второй прогон: в фазе покоя 487 гоблинов шли в атаку, 120
	# гибелей за 6 с). Узлы гасятся целиком, с детьми (process_mode, а не
	# set_process: у EnemyAI дети RedMarch/RedTactics тикают сами). Штаб орды
	# и гноллы включаются обратно в CLASH — бой трёх армий идёт с живым
	# мышлением орды; красный ИИ — только при redai=1
	for nm in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard", "cav_commander", "pig_boss_cmd"]:
		var ai = main.get(nm)
		if ai != null and is_instance_valid(ai) and ai is Node:
			(ai as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if REDAI == 1 and main.enemy_ai != null and is_instance_valid(main.enemy_ai):
		(main.enemy_ai as Node).process_mode = Node.PROCESS_MODE_INHERIT
	var lair = GameManager.troll_lair
	if lair == null or not is_instance_valid(lair):
		print("  пня партии нет — сценарий не поставить")
		return false
	_six_lair = lair
	var lp: Vector3 = lair.global_position
	# ── ГЕОМЕТРИЯ ВОСТОЧНОГО БЕРЕГА (зонд qa_bigstand/LairProbe, 09.11.2026) ──
	# Река x = 10·sin(0.025 z) ± 9 (кромка воды не дальше x ≈ 19), карта
	# ±225 × ±126.6, пень орды (105, 85). Первая раскладка «от пня на запад»
	# клала лучников игрока в реку, а орду при z = 151 — за кромкой карты.
	# Три армии — три стороны берега: игрок при z < −22 ФРОНТОМ К ОРДЕ (+z),
	# тыл к z = −67; красный на востоке (x ≥ 178) фронтом на запад; орда у
	# своего пня при z ∈ [36, 108] (пень — её сторона, тролли и гноллы пня в
	# IDLE/MARCH заморожены, иначе забредают к людям).
	# Зазор между армиями ≥ 40 м: дальность катапульты 34 м, и при 23-29 м
	# катапульты игрока били красных в фазе ПОКОЯ (первый прогон, 84 гибели).
	# Второй прогон: фронт игрока смотрел ОТ орды, и задние ряды (катапульты,
	# z = +23) оказались в 13 м от гоблинов — 70 гибелей «в покое»
	var p_origin := Vector3(85.0, 0.0, -22.0)     # фронт игрока, x ∈ [33, 137] (катапульты ±52), тыл до z = −67
	var r_origin := Vector3(178.0, 0.0, 0.0)      # фронт красного, z ∈ [−44, 44], x до 208
	var g_centre := Vector3(80.0, 0.0, 72.0)      # орда: x ∈ [30, 131], z ∈ [36, 108]
	var centre := Vector3(110.0, 0.0, 10.0)
	main._clear_area_of_resources(Vector3(85.0, 0.0, -48.0), 80.0)
	main._clear_area_of_resources(Vector3(193.0, 0.0, 0.0), 70.0)
	main._clear_area_of_resources(g_centre, 70.0)
	var pf: int = Constants.FACTION_PLAYER
	var rf: int = Constants.FACTION_ENEMY
	GameManager.pop_limit_enabled = false
	for fac in [pf, rf]:
		GameManager.finish_research(fac, _Forge.node_id("archer", "1d"))
		GameManager.finish_research(fac, _Forge.node_id("spearman", "1d"))
		GameManager.finish_research(fac, _Forge.node_id("warrior", "1d"))
		GameManager.finish_research(fac, _Forge.node_id("swordsman", "1d"))
	# Игрок — эшелоны от фронта в тыл: копья, мечи и двуручники, всадники,
	# лучники, катапульты, монахи
	var mix_p: Array = [["spearman", 0.30], ["warrior", 0.14], ["swordsman", 0.16],
		["horseman", 0.12], ["archer", 0.20], ["catapult", 0.04]]
	if MONK == 1:
		mix_p.append(["monk", 0.04])
	var p_fwd := Vector3(0.0, 0.0, 1.0)
	_lay_army(mix_p, pf, PLAYER, p_origin, p_fwd, _p_sq)
	var mix_r: Array = [["spearman", 0.36], ["warrior", 0.14], ["swordsman", 0.12],
		["horseman", 0.12], ["archer", 0.20], ["catapult", 0.06]]
	var r_fwd := Vector3(-1.0, 0.0, 0.0)
	_lay_army(mix_r, rf, RED, r_origin, r_fwd, _r_sq)
	for sq in _p_sq:
		_p_all.append_array(sq[0])
	for sq in _r_sq:
		_r_all.append_array(sq[0])
	# Орда — толпами по рядам вдоль x, ряды с юга (фронт) на север
	var gs: Dictionary = _GobCfg.SQUAD_SIZE
	var g_sp: int = int(gs["goblin_spearman"])
	var g_rd: int = int(gs["goblin_rider"])
	var g_bg: int = int(gs["big_goblin"])
	var g_gn: int = int(gs["gnoll"])
	var k_gsp: int = maxi(int(round(float(HORDE) * 0.55 / float(g_sp))), 1)
	var k_grd: int = maxi(int(round(float(HORDE) * 0.30 / float(g_rd))), 1)
	var k_gbg: int = 4
	var k_ggn: int = maxi(int(round(float(HORDE - k_gsp * g_sp - k_grd * g_rd - k_gbg * g_bg) / float(g_gn))), 1)
	var gx0: float = g_centre.x - 50.0
	var zs: float = g_centre.z - 36.0
	for k in range(k_gsp):
		_own_horde.append(_horde("goblin_spearman", Vector3(gx0 + float(k % 8) * 14.0, 0.0, zs + float(k / 8) * 15.0), g_sp))
	for k in range(k_grd):
		_own_horde.append(_horde("goblin_rider", Vector3(gx0 + float(k % 9) * 12.0, 0.0, zs + 30.0 + float(k / 9) * 12.0), g_rd))
	for k in range(k_gbg):
		_own_big.append(_horde("big_goblin", Vector3(gx0 + 10.0 + float(k) * 12.0, 0.0, zs + 56.0), g_bg))
	for k in range(k_ggn):
		_own_horde.append(_horde("gnoll", Vector3(gx0 + float(k % 9) * 6.0, 0.0, zs + 66.0 + float(k / 9) * 6.0), g_gn))
	_trolls = lair.spawn_guards(4)
	for sq in _own_horde + _own_big:
		_g_all.append_array(sq[0])
	_g_all.append_array(_trolls)
	# Чужие карты (стаи гноллов зоны, охрана рудников) внутри площадок игрока и
	# красного — вон: замороженный боец остаётся целью (сетка ядра), и красные
	# рыцари в ПОКОЕ рубили гноллов, стоящих между их рядами (38 гибелей)
	var alien := 0
	var mine: Dictionary = {}
	for u in _p_all + _r_all + _g_all:
		if u != null and is_instance_valid(u):
			mine[(u as Node).get_instance_id()] = true
	for w in _wild_list():
		if w != null and is_instance_valid(w):
			mine[(w as Node).get_instance_id()] = true
	for raw in GameManager._live_units.duplicate():
		if raw == null or not is_instance_valid(raw):
			continue
		var au := raw as Unit
		if au == null or au.is_dead() or mine.has(au.get_instance_id()):
			continue
		var ap: Vector3 = au.global_position
		var in_p: bool = ap.x > 15.0 and ap.x < 155.0 and ap.z > -110.0 and ap.z < 0.0
		var in_r: bool = ap.x > 150.0 and ap.z > -70.0 and ap.z < 70.0
		if in_p or in_r:
			au.set_tick(false)
			au.queue_free()
			alien += 1
	await pframes(2)
	print("  чужих на площадках игрока/красного убрано: %d" % alien)
	# Дикие сначала останавливаются (иначе замороженный в MOVING гнолл
	# «бежит на месте» у зонда stuck_running), потом замораживаются
	_stop_all(_wild_list())
	await pframes(24)            # тик бойца шардирован — до прибытия нужно несколько тактов
	_freeze_wild(true)
	for sq in _p_sq:
		for u in sq[0]:
			if is_instance_valid(u):
				(u as Unit).command_move((u as Unit).global_position, false, p_fwd)
	for sq in _r_sq:
		for u in sq[0]:
			if is_instance_valid(u):
				(u as Unit).command_move((u as Unit).global_position, false, r_fwd)
	var sm = main.selection_manager
	if sm != null:
		sm.selected_units.clear()
		for u in _p_all:
			sm.selected_units.append(u)
		sm._sel_rebuild()
		GameManager.on_selection_changed(sm.selected_units, true)
	main.focus_camera_on(centre)
	if main._camera != null:
		main._camera._update_position()
		main._camera.set_process(false)
	GameManager.update_view_point(centre, 130.0, 0.5)
	_all = _p_all + _r_all + _g_all
	var total := 0
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			total += 1
	print("  сцена 6000: игрок %d (отрядов %d), красный %d (отрядов %d, ИИ красного %s), орда %d (гоб %d×%d, всадн %d×%d, туш %d, гноллов %d×%d, троллей %d); всего бойцов на карте %d; орда, гноллы, туман, HUD — живые" % [
		_alive(_p_all), _p_sq.size(), _alive(_r_all), _r_sq.size(), "ВКЛ" if REDAI == 1 else "выкл",
		_alive(_g_all), k_gsp, g_sp, k_grd, g_rd, k_gbg, k_ggn, g_gn, _trolls.size(), total])
	return true

## Армия СПЛОШНОЙ сеткой отрядов: доля рода → число отрядов уставного размера,
## список отрядов в порядке эшелонов (копья впереди … катапульты сзади) кладётся
## рядами по per_row поперёк фронта, ряд за рядом вглубь от origin против fwd.
## Эшелоны с полупустыми рядами (первая версия) растягивали 2400 бойцов на 100 м
## вглубь — лучники вставали в реку
const ROW_STEP := 7.5
const ROW_PITCH := 8.0
func _lay_army(mix: Array, fac: int, n_total: int, origin: Vector3, fwd: Vector3, out: Array, per_row: int = 12) -> void:
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var plan: Array = []                       # [uid, cols, gap] на каждый отряд
	for e in mix:
		var uid: String = String(e[0])
		var sz: int = maxi(_UCfg.squad_size(uid), 1)
		var k: int = maxi(int(round(float(n_total) * float(e[1]) / float(sz))), 1)
		var cols: int = 3 if uid == "catapult" else (5 if uid == "horseman" else (1 if uid == "monk" else 8))
		var gap: float = 2.4 if uid == "catapult" else (1.1 if uid == "horseman" else 0.7)
		for _i in range(k):
			plan.append([uid, sz, cols, gap])
	var i := 0
	while i < plan.size():
		var row_n: int = mini(per_row, plan.size() - i)
		var depth: float = float(i / per_row) * ROW_STEP
		var wide: bool = false
		for j in range(row_n):
			if String(plan[i + j][0]) == "catapult":
				wide = true
		var pitch: float = 9.5 if wide else ROW_PITCH
		for j in range(row_n):
			var e: Array = plan[i + j]
			var lat: float = (float(j) - float(row_n - 1) * 0.5) * pitch
			out.append(_squad(String(e[0]), fac, origin - fwd * depth + side * lat, int(e[1]), int(e[2]), float(e[3])))
		i += row_n

## Дикие пня (тролли, гноллы) в IDLE/MARCH стоят, иначе забредают к людям и
## замер покоя становится замером стычки; в CLASH их отпускают
func _wild_list() -> Array:
	var wild: Array = []
	wild.append_array(_trolls)
	if _six_lair != null and is_instance_valid(_six_lair):
		var gl: Variant = _six_lair.get("gnolls")
		if gl is Array:
			wild.append_array(gl)
	return wild

func _freeze_wild(on: bool) -> void:
	for w in _wild_list():
		if w != null and is_instance_valid(w) and w is Unit and not (w as Unit).is_dead():
			(w as Unit).set_tick(not on)

# ── ЗАМЕР С АУДИТОМ ─────────────────────────────────────────────────────────
func _measure_a(label: String, secs: float, headless: bool, detail0: bool) -> Dictionary:
	Unit.tgt_reset()
	var sn0: PackedInt32Array = GameManager.army.snooze_wake_report()
	var r: Dictionary = await _measure(label, secs, headless, detail0)
	var sn1: PackedInt32Array = GameManager.army.snooze_wake_report()
	var a: Dictionary = {}
	a["snooze"] = [sn1[0] - sn0[0], sn1[1] - sn0[1], sn1[2] - sn0[2]]
	a["stacks"] = _Opt.cmd_stacks.duplicate()   # Test._summary чистит копилку
	a["label"] = label
	a["secs"] = secs
	a["tgt"] = [Unit.tgt_sets, Unit.tgt_switches, Unit.tgt_drops, Unit.tgt_flipflops]
	a["tgt_cls"] = Unit.tgt_by_class.duplicate()
	a["deaths"] = Unit.death_pairs.duplicate()
	a["deaths_first"] = Unit.death_first.duplicate()
	a["stuck"] = await _stuck_snapshot()
	a["torn"] = _cohesion_snapshot()
	a["idle_tgt"] = _idle_target_snapshot()
	_audits.append(a)
	return r

## Застревания: MOVING и сместился < STUCK_MOVE за STUCK_WIN физкадров; кучи
## по ячейкам STUCK_CELL с разбором причины
func _stuck_snapshot() -> Dictionary:
	var prev: Dictionary = {}
	for raw in _all:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.state != Unit.State.MOVING:
			continue
		prev[u.get_instance_id()] = u.position if u._local_xform else u.global_position
	await pframes(STUCK_WIN)
	var stuck: Array = []
	var moving := 0
	var cells: Dictionary = {}
	for raw in _all:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.state != Unit.State.MOVING:
			continue
		moving += 1
		var pv: Variant = prev.get(u.get_instance_id())
		if pv == null:
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var q: Vector3 = pv
		if Vector2(p.x - q.x, p.z - q.z).length() >= STUCK_MOVE:
			continue
		stuck.append(u)
		var key := Vector2i(int(floor(p.x / STUCK_CELL)), int(floor(p.z / STUCK_CELL)))
		var cv: Variant = cells.get(key)
		if cv == null:
			cv = []
			cells[key] = cv
		(cv as Array).append(u)
	# Причины по каждому застрявшему
	var army = GameManager.army
	var why: Dictionary = {"лес": 0, "вода": 0, "фундамент": 0, "чужое тело": 0, "свои тела": 0, "сплошной бег на месте": 0, "неясно": 0}
	var by_cls: Dictionary = {}
	var by_fac: Array = [0, 0, 0]
	var top: Array = []
	for key in cells:
		top.append([key, (cells[key] as Array).size()])
	top.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	for u0 in stuck:
		var u := u0 as Unit
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var cause: String = _stuck_cause(u, p, army)
		why[cause] = int(why[cause]) + 1
		by_cls[u.stat_id] = int(by_cls.get(u.stat_id, 0)) + 1
		if u.faction >= 0 and u.faction < 3:
			by_fac[u.faction] += 1
	var top_rows: Array = []
	for i in range(mini(top.size(), 6)):
		var key: Vector2i = top[i][0]
		var lst: Array = cells[key]
		var cw: Dictionary = {}
		for u0 in lst:
			var u := u0 as Unit
			var p: Vector3 = u.position if u._local_xform else u.global_position
			var c: String = _stuck_cause(u, p, army)
			cw[c] = int(cw.get(c, 0)) + 1
		top_rows.append([key, lst.size(), cw])
	return {"moving": moving, "stuck": stuck.size(), "why": why, "by_cls": by_cls, "by_fac": by_fac, "top": top_rows}

func _stuck_cause(u: Unit, p: Vector3, army) -> String:
	# Порядок — от рельефа к телам: рельеф «сильнее» и объясняет и тела тоже
	var d: Vector3 = u.velocity
	var ahead: Vector3 = p
	if d.length_squared() > 1e-4:
		ahead = p + Vector3(d.x, 0.0, d.z).normalized() * 1.0
	if army.forest_at(ahead.x, ahead.z) or army.forest_at(p.x, p.z):
		return "лес"
	if GameManager.is_water(ahead.x, ahead.z):
		return "вода"
	if GameManager.in_building(ahead.x, ahead.z):
		return "фундамент"
	if GameManager.unit_grid.enemy_count(p, 1.3, u.faction) > 0:
		return "чужое тело"
	if GameManager.unit_grid.allies_count_near(u, p, 0.7, 3) >= 2:
		return "свои тела"
	if u._mv_moving:
		return "сплошной бег на месте"
	return "неясно"

## Разрывы отрядов: бойцов дальше max(10 м, 2.5 полуширины) от медианы отряда
func _cohesion_snapshot() -> Dictionary:
	var per_fac: Array = []
	for _f in range(3):
		per_fac.append({"squads": 0, "torn": 0, "men": 0, "far": 0, "worst": 0.0, "worst_sid": 0, "worst_type": ""})
	for key in GameManager.squads.keys():
		var sid: int = int(key)
		var sq: Dictionary = GameManager.squads[key]
		var mem: Variant = sq.get("members")
		if mem == null:
			continue
		var live: Array = []
		for m in (mem as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				live.append(m)
		if live.size() < 5:
			continue
		var fac: int = int(sq.get("faction", 0))
		if fac < 0 or fac > 2:
			continue
		var c: Vector3 = GameManager._centroid_of(live)
		var lim: float = maxf(10.0, 2.5 * maxf(GameManager.squad_half_w(sid), 1.0))
		var far := 0
		var worst := 0.0
		for m in live:
			var up: Vector3 = (m as Unit).position if (m as Unit)._local_xform else (m as Unit).global_position
			var dd: float = Vector2(up.x - c.x, up.z - c.z).length()
			worst = maxf(worst, dd)
			if dd > lim:
				far += 1
		var rec: Dictionary = per_fac[fac]
		rec["squads"] = int(rec["squads"]) + 1
		rec["men"] = int(rec["men"]) + live.size()
		rec["far"] = int(rec["far"]) + far
		if float(far) > TORN_FRAC * float(live.size()):
			rec["torn"] = int(rec["torn"]) + 1
		if worst > float(rec["worst"]):
			rec["worst"] = worst
			rec["worst_sid"] = sid
			rec["worst_type"] = String(sq.get("type", ""))
	return {"fac": per_fac}

## «Стоит с целью и не идёт»: ATTACKING, цель жива и дальше досягаемости на
## 0.5 м, сам не двигается и не дремлет — потерянное время боя
func _idle_target_snapshot() -> Dictionary:
	var n_att := 0
	var stand := 0
	var by_cls: Dictionary = {}
	var pairs: Dictionary = {}
	for raw in _all:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.state != Unit.State.ATTACKING:
			continue
		n_att += 1
		var t: Variant = u.attack_target
		# Кто на кого: класс/сторона → класс/сторона цели, с пометками «цель
		# без строки ядра» (=), «цель заморожена» (~) — ловля ложных
		# пробуждений дрёмы «цель потеряна» (09.11.2026)
		var tk: String = "%s/%d → " % [u.stat_id, u.faction]
		if t == null or not is_instance_valid(t):
			tk += "нет"
		elif t is Unit:
			var tu := t as Unit
			tk += "%s/%d%s%s" % [tu.stat_id, tu.faction, "=" if tu._soa < 0 else "", "~" if not tu.tick_on else ""]
		else:
			tk += (t as Node).get_class()
		pairs[tk] = int(pairs.get(tk, 0)) + 1
		if t == null or not is_instance_valid(t) or u._mv_moving or u._atk_snooze:
			continue
		var tp: Vector3 = (t as Node3D).global_position
		var up: Vector3 = u.position if u._local_xform else u.global_position
		if Vector2(tp.x - up.x, tp.z - up.z).length() > u.reach() + 0.5:
			stand += 1
			by_cls[u.stat_id] = int(by_cls.get(u.stat_id, 0)) + 1
	return {"attacking": n_att, "stand": stand, "by_cls": by_cls, "pairs": pairs}

func _audit_summary(_rs: Array) -> void:
	print("\n📋 **АУДИТ «ПОД КАПОТОМ» (qa_bigstand/Six)**")
	for a in _audits:
		var d: Dictionary = a
		var secs: float = float(d["secs"])
		var t: Array = d["tgt"]
		print("\n═══ %s ═══" % String(d["label"]))
		print("  СМЕНЫ ЦЕЛИ за %.0f с: взял %d (%.1f/с), сменил %d (%.1f/с), бросил %d (%.1f/с), качнулся назад за <3 с %d (%.1f/с)" % [
			secs, int(t[0]), float(t[0]) / secs, int(t[1]), float(t[1]) / secs, int(t[2]), float(t[2]) / secs, int(t[3]), float(t[3]) / secs])
		var tc: Dictionary = d["tgt_cls"]
		var keys: Array = tc.keys()
		keys.sort_custom(func(x, y): return int((tc[x] as PackedInt32Array)[1]) > int((tc[y] as PackedInt32Array)[1]))
		for k in keys:
			var r: PackedInt32Array = tc[k]
			print("    %-18s взял %5d  сменил %5d  бросил %5d  качнулся %4d" % [_class_label(String(k)), r[0], r[1], r[2], r[3]])
		var sn: Array = d.get("snooze", [0, 0, 0])
		var sn_all: int = int(sn[0]) + int(sn[1]) + int(sn[2])
		print("  ДРЁМА ПЕРЕЗАРЯДКИ: пробуждений %d (%.0f/с): срок вышел %d, цель потеряна %d, цель за досягаемостью %d" % [
			sn_all, float(sn_all) / secs, int(sn[0]), int(sn[1]), int(sn[2])])
		var stks: Dictionary = d.get("stacks", {})
		if not stks.is_empty():
			var sk: Array = stks.keys()
			sk.sort_custom(func(x, y): return int(stks[x]) > int(stks[y]))
			print("  ЦЕПОЧКИ (×7): безымянные приказы и сбросы цели")
			for i in range(mini(sk.size(), 12)):
				print("    ×%-5d %s" % [int(stks[sk[i]]) * 7, String(sk[i])])
		var dp: Dictionary = d.get("deaths", {})
		if not dp.is_empty():
			var dk: Array = dp.keys()
			dk.sort_custom(func(x, y): return int(dp[x]) > int(dp[y]))
			var total_d := 0
			for k in dk:
				total_d += int(dp[k])
			var dl := ""
			for i in range(mini(dk.size(), 12)):
				dl += "%s ×%d; " % [String(dk[i]), int(dp[dk[i]])]
			print("  ГИБЕЛИ %d (жертва/сторона ← убийца/сторона): %s" % [total_d, dl])
			print("    первые: %s" % "; ".join(PackedStringArray(d.get("deaths_first", []))))
		var it: Dictionary = d["idle_tgt"]
		var ic: Dictionary = it["by_cls"]
		var is_s := ""
		for k in ic:
			is_s += "%s %d; " % [_class_label(String(k)), int(ic[k])]
		print("  СТОЯТ С ЦЕЛЬЮ ВНЕ ДОСЯГАЕМОСТИ (конец фазы): %d из %d атакующих  [%s]" % [int(it["stand"]), int(it["attacking"]), is_s])
		var prs: Dictionary = it.get("pairs", {})
		if not prs.is_empty():
			var pk: Array = prs.keys()
			pk.sort_custom(func(x, y): return int(prs[x]) > int(prs[y]))
			var ps := ""
			for i in range(mini(pk.size(), 10)):
				ps += "%s ×%d; " % [String(pk[i]), int(prs[pk[i]])]
			print("    кто на кого (= цель без строки ядра, ~ цель заморожена): %s" % ps)
		var st: Dictionary = d["stuck"]
		var why: Dictionary = st["why"]
		var ws := ""
		for k in why:
			if int(why[k]) > 0:
				ws += "%s %d; " % [String(k), int(why[k])]
		var bf: Array = st["by_fac"]
		print("  ЗАСТРЯВШИЕ (MOVING, < %.2f м за %.1f с): %d из %d идущих; игрок %d / красный %d / орда %d; причины: %s" % [
			STUCK_MOVE, float(STUCK_WIN) / 60.0, int(st["stuck"]), int(st["moving"]), int(bf[0]), int(bf[1]), int(bf[2]), ws])
		var bc: Dictionary = st["by_cls"]
		var bcs := ""
		for k in bc:
			bcs += "%s %d; " % [_class_label(String(k)), int(bc[k])]
		if not bcs.is_empty():
			print("    по родам: %s" % bcs)
		for row in st["top"]:
			var key: Vector2i = row[0]
			var cw: Dictionary = row[2]
			var cws := ""
			for k in cw:
				cws += "%s %d; " % [String(k), int(cw[k])]
			print("    куча у (%.0f, %.0f): %d застрявших — %s" % [float(key.x) * STUCK_CELL + STUCK_CELL * 0.5, float(key.y) * STUCK_CELL + STUCK_CELL * 0.5, int(row[1]), cws])
		var co: Dictionary = d["torn"]
		var pf: Array = co["fac"]
		var names := ["игрок", "красный", "орда"]
		for f in range(3):
			var rec: Dictionary = pf[f]
			if int(rec["squads"]) == 0:
				continue
			print("  СТРОЙ %-8s отрядов %3d, разорванных (> %.0f %% оторвавшихся) %3d; оторвавшихся бойцов %4d из %5d (%.1f %%); худший отряд #%d (%s): боец в %.0f м от центра" % [
				names[f], int(rec["squads"]), TORN_FRAC * 100.0, int(rec["torn"]), int(rec["far"]), int(rec["men"]),
				100.0 * float(rec["far"]) / float(maxi(int(rec["men"]), 1)), int(rec["worst_sid"]), _class_label(String(rec["worst_type"])), float(rec["worst"])])
