extends Node
## ═══════════════════════════════════════════════════════════════════════════
## МАССОВЫЙ ЗОНД «АРМИЯ НА АРМИЮ ЧЕРЕЗ АТАКУ» (ТЗ 15.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main (река, границы мира, туман, HUD). Две армии одновременно
## получают ход-через-атаку в точку ЗА СПИНОЙ друг друга:
##   • люди (игрок) — копейщики, мечники, двуручники, лучники, всадники,
##     катапульты отрядами уставного размера; приказ — тем же путём, что клик
##     игрока во взведённом [A] (SelectionManager.order_at_world(dest, true));
##   • орда — гоблины-копейщики, свиноконница, туши (в сценарии «брод» ещё и
##     Свинобосс со свитой); приказ — штатным путём вожака: GoblinAI._launch →
##     привалы WaveMarch → развёртывание и бой по плану штаба (ArmyHQ),
##     конный командир и командир Свинобосса живы.
## Сценарий задаёт наследник: SCN = "am" (поле, восточный берег) или "ford"
## (qa_mass_ford: армии по разные стороны реки, орда ×2.5 по головам).
## Мозги красного ИИ, гноллов, рейдов, пней и штурма по часам выключены; дикие
## и красные бойцы убраны и добиваются по ходу (set_tick(false) не убирает
## бойца из целей). Перемирие снято (truce_override = 0).
##
## ЧТО МЕРИТСЯ (выборка раз в STEP физкадров = 0.5 игровой секунды):
##   1. застревания: «бег на месте» (MOVING, смещение < 0.1 м за выборку, > 3 с),
##      «статуи» (ATTACKING, цель жива и дальше досягаемости + 0.5 м, не идёт и
##      не бьёт > 5 с), «игнорирует врага» (IDLE, враг ≤ 8 м, > 4 с), «лучник
##      молчит» (враг в пределах attack_range, не стрелял > 4 с) — по родам;
##   2. скорость идущих против номинала шага (_base_speed) вне контакта (враг
##      дальше 12 м): доля бойцо-выборок < 60 % номинала; темп ударов;
##   3. спам: приказы по источникам и отрядам (cmd_meter), смены цели поимённо
##      (Unit.tgt_by_unit), A*, сканы — окнами по WIN с;
##   4. строй: отряды игрока, расколотые на кучи (разрыв > 12 м), в конце боя и
##      через 15 с; дошли ли до точки [A]; утонувшие;
##   5. кадр: физтик (tick_meter), худший физтик (sys_meter gm_physics).
## Итог — одна машинная строка «ИТОГ seed=…», строки «АТР …» (гистограммы
## признаков аномалий), «ПРИМЕР …», вердикты и «провалов: N».
## Запуск: godot --headless --path . res://qa_mass_am/Probe.tscn -- seed=7
##   [sec=180] [speed=4] [steps=2] [forge=0|1] [prof=1] [post=45]
##   [hold=1] [hsq=N] [knob=order_batch:0]
## hold=1 — волна орды не уходит домой по «у цели чисто 12 с» (стенд гасит
## её счётчик calm): бой идёт до конца. hsq=N — не больше N отрядов людей.
## knob=order_batch:0 — без очереди клика (с ней режим [A] теряется, вердикт M0).
## Строка «ДОП hold=… t_home=… arch8=… arch_max=…» — добавка к «ИТОГ».
## seed читает и Main (зерно карты). steps — физшагов на кадр отрисовки (2 —
## мозги сторон думают как при 30 FPS; ускорение без этого потолка даёт им
## такт раз в полсекунды игры).

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Forge := preload("res://scripts/forge_config.gd")
const _WM := preload("res://scripts/goblin/WaveMarch.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

const STEP := 30                 # физкадров между выборками (0.5 с игры)
const WIN := 10.0                # окно телеметрии, с
const RUN_SEC := 3.0
const RUN_EPS := 0.10
const STAT_SEC := 5.0
const IDLE_SEC := 4.0
const IDLE_R := 8.0
const ARCH_SEC := 4.0
const CAT_SEC := 10.0
const CONTACT_R := 12.0
const SLOW_FRAC := 0.6
const SPLIT_GAP := 12.0
const ARRIVE_R := 25.0
const ARRIVE_FRAC := 0.8
const QUIET_SEC := 15.0          # бой затих: столько секунд без единого удара
const EX_MAX := 8
const FLAGS := ["_auto_pilot", "_charge_core", "_pursuit_anchored", "_melee_grip", "_enemy_contact",
	"_rear_press", "_wall_hold", "_ally_wait", "_queue_wait", "_nav_dead_end", "_pull_up", "_march_leased",
	"_approach_hold", "target_lock", "_phys_asleep",
	"_mixing", "_box_moving", "horde_entering", "_drowning"]

var SCN := "am"
var SEED := 1
var SEC := 0.0
var SPEED := 4
var STEPS := 2
var FORGE := -1
var PROF := 0
## hold=1 — волна орды не уходит домой по «у цели чисто 12 с» (стенд гасит счётчик calm)
var HOLD := 0
## hsq=N — не больше N отрядов людей (порог потери [A] при order_batch)
var HSQ := 0
var POST_MAX := 45.0

var main = null
var ga = null
var sm = null
var sc = null
var rng := RandomNumberGenerator.new()
var _done := false
var _pass := 0
var _fail := 0
var _log: Array = []

var _h_units: Array = []
var _g_units: Array = []
var _h_sids: Array = []
var _g_sids: Array = []
var _keep: Dictionary = {}
var _dests: Dictionary = {}
var _wave: Dictionary = {}
var _w_stage := ""
var _t_home := -1.0
var _arch8 := 0
var _zone := Vector3.ZERO
var _h_dest := Vector3.ZERO
var _g_dest := Vector3.ZERO
var _tactic := ""

# ── трекер бойцов: id → [px, pz, run, stat, idle, arch, acts, bits, prev_state, arch_d0] ──
var _tr: Dictionary = {}
var _ev: Dictionary = {}          # "тип|род" → событий
var _ev_sig: Dictionary = {}      # "тип" → {подпись → n}
var _ev_ex: Dictionary = {}       # "тип" → [строки примеров]
var _ev_max: Dictionary = {}      # "тип" → худшая длительность, с
var _mov: Dictionary = {}         # "род|фаза" → [выборок MOVING, вне контакта, медленных вне контакта, сумма доли скорости вне контакта]
var _slow_sig: Dictionary = {}
var _slow_ex: Array = []
var _reach_t: Dictionary = {}     # род → бойцо-секунд «цель на длине оружия»
var _acts_n: Dictionary = {}      # род → ударов/выстрелов
var _cd: Dictionary = {}          # род → attack_cooldown
var _phase := 0                   # 0 до контакта, 1 бой, 2 после боя
var _t := 0.0
var _t_contact := -1.0
var _t_end := -1.0
var _last_act_t := 0.0
var _fin := ""
var _h0 := 0
var _g0 := 0
var _arch0 := 0
var _drown0 := 0
var _drown_push0 := 0
# ── окна ──
var _w_t0 := 0.0
var _w_frames := 0
var _tick_sum := 0.0
var _tick_n := 0
var _tick_peak := 0.0
var _tick_win_max := 0.0
var _cmd_sq_top: Array = []       # [raw/с, норм/с, sid, род, сторона, источник, t]
var _cmd_sq_flag_raw := 0
var _cmd_sq_flag_norm := 0
var _cmd_sq_windows := 0
var _cmd_src_max: Dictionary = {} # источник → макс/с
var _cmd_src_tot: Dictionary = {} # источник → всего
var _cmd_src_flag := 0
var _cmd_total := 0
var _tgt_top: Array = []          # [n/с, описание, t]
var _tgt_hot := 0                 # бойцо-окон со сменами цели ≥ 1/с
var _tgt_tot: Array = [0, 0, 0, 0]
var _tgt_cls: Dictionary = {}
var _nav_calls := 0
var _nav_built := 0
var _nav_max_ps := 0.0
var _nav_worst := 0
var _nav_built0 := 0
var _scan_tot := 0
var _scan_max_ps := 0.0
var _scan_sites: Dictionary = {}
var _stacks: Dictionary = {}
var _sys_us: Dictionary = {}
var _frames_total := 0
var _split_end: Array = [0, 0, ""]
var _split_15: Array = [0, 0, ""]
var _arr_g_best := 0.0
var _am0 := -1                    # отрядов в режиме [A] через AM_CHECK_SEC после приказа
var _am_issued := 0
## ТЗ 19.11.2026: множитель армий (mul=2.4 → ~6000 у брода) и часы кадра
var MUL := 1.0
var _clock = null
var _fps_rows: Array = []          # [t, физ мс, proc мс, FPS_cpu, худший мс, в бою, живых, подсистемы окна]
const AM_CHECK_SEC := 3.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		var kv: PackedStringArray = s.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"seed": SEED = int(kv[1])
			"sec": SEC = float(kv[1])
			"speed": SPEED = maxi(int(kv[1]), 1)
			"steps": STEPS = maxi(int(kv[1]), 1)
			"forge": FORGE = int(kv[1])
			"prof": PROF = int(kv[1])
			"hold": HOLD = int(kv[1])
			"hsq": HSQ = int(kv[1])
			"post": POST_MAX = float(kv[1])
			"mul": MUL = maxf(float(kv[1]), 0.1)
	if SEC <= 0.0:
		SEC = 240.0 if SCN == "ford" else 180.0
	if FORGE < 0:
		FORGE = SEED % 2
	rng.seed = SEED * 7919 + 17
	call_deferred("_run")
	get_tree().create_timer(2400.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 2400 с стены")
		_fin = "сторож"
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _set_speed(k: int) -> void:
	Engine.physics_ticks_per_second = 60 * k
	Engine.max_physics_steps_per_frame = STEPS
	Engine.time_scale = float(k)

# ═════════════════════════════════════════════════════════════════════════════
# ПОСТАНОВКА
# ═════════════════════════════════════════════════════════════════════════════
func _spawn_unit(uid: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

## Отряд людей: блок cols колонок, фронт по fwd, at — центр первой шеренги
func _h_squad(uid: String, at: Vector3, fwd: Vector3) -> void:
	var n: int = maxi(_UCfg.squad_size(uid), 1)
	var cols: int = 3 if uid == "catapult" else (6 if uid == "horseman" else 10)
	var gap: float = 2.4 if uid == "catapult" else (1.1 if uid == "horseman" else 0.7)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var sid: int = GameManager.new_squad(P, uid)
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - fwd * (float(i / cols) * gap)
		var u := _spawn_unit(uid, P, p)
		GameManager.add_to_squad(sid, u)
		_h_units.append(u)
	_h_sids.append(sid)

## Армия людей рядами по per_row отрядов: копья впереди … катапульты сзади
func _lay_humans(plan: Array, origin: Vector3, fwd: Vector3, per_row: int) -> void:
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var list: Array = []
	for e in plan:
		for _i in range(int(e[1])):
			list.append(String(e[0]))
	var i := 0
	while i < list.size():
		var row_n: int = mini(per_row, list.size() - i)
		var depth: float = float(i / per_row) * 8.0
		for j in range(row_n):
			var lat: float = (float(j) - float(row_n - 1) * 0.5) * 9.0
			var at: Vector3 = origin - fwd * depth + side * lat
			_h_squad(String(list[i + j]), at, fwd)
		i += row_n

## Отряд орды — тем же кодом, каким его рождает партия (Main._horde_one), но
## мимо потолка орды: потолок стережёт партию, а не стенд
func _g_squad(uid: String, n: int, base: Vector3, course: Vector3) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	if scene == null:
		return 0
	var sid: int = GameManager.new_squad(G, uid)
	for k in range(n):
		var u: Unit = main._horde_one(scene, sid, k, n, base)
		if u != null:
			_g_units.append(u)
	ga._set_horde_formation(sid, base, n, course)
	_g_sids.append(sid)
	return sid

func _boss_squad(base: Vector3, course: Vector3) -> int:
	var boss_scene: PackedScene = Building.PRELOAD_SCENES.get("pig_boss")
	var rider_scene: PackedScene = Building.PRELOAD_SCENES.get("goblin_rider")
	if boss_scene == null or rider_scene == null:
		return 0
	var n: int = int(_GobCfg.SQUAD_SIZE.get("pig_boss", 31))
	var sid: int = GameManager.new_squad(G, "pig_boss")
	GameManager.squads[sid]["boss"] = true
	var b: Unit = main._horde_one(boss_scene, sid, 0, n, base)
	if b != null:
		_g_units.append(b)
	for k in range(1, n):
		var u: Unit = main._horde_one(rider_scene, sid, k, n, base)
		if u != null:
			_g_units.append(u)
	main.grant_squad_veterancy(sid, _GobCfg.BOSS_ESCORT_VET, _GobCfg.BOSS_ESCORT_PICKS,
		["bonus_attack", "bonus_armor", "bonus_health"])
	GameManager.refresh_squad_banner(sid)
	ga._set_horde_formation(sid, base, n, course)
	_g_sids.append(sid)
	return sid

func _lay_horde(plan: Array, origin: Vector3, fwd: Vector3) -> void:
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var depth := 0.0
	for e in plan:
		var uid: String = String(e[0])
		var k: int = int(e[1])
		var per_row: int = int(e[2])
		var pitch: float = float(e[3])
		var row_d: float = float(e[4])
		var i := 0
		while i < k:
			var row_n: int = mini(per_row, k - i)
			for j in range(row_n):
				var lat: float = (float(j) - float(row_n - 1) * 0.5) * pitch
				var at: Vector3 = GameManager.land_target(origin - fwd * depth + side * lat)
				if uid == "pig_boss":
					_boss_squad(at, fwd)
				else:
					_g_squad(uid, int(_GobCfg.SQUAD_SIZE.get(uid, 20)), at, fwd)
			i += row_n
			depth += row_d

func _kill_strangers(around: Vector3, r: float) -> int:
	var n := 0
	for raw in get_tree().get_nodes_in_group("all_units"):
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.faction == P:
			continue
		if _keep.has(u.squad_id):
			continue
		var p: Vector3 = u.global_position
		if r > 0.0 and Vector2(p.x - around.x, p.z - around.z).length() > r:
			continue
		u.take_damage(1e12)
		n += 1
	return n

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	await pframes(30)
	GameManager.truce_override = 0
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "raid_manager", "lair_director", "goblin_reserve", "enemy_guard"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd) and nd is Node:
			(nd as Node).process_mode = Node.PROCESS_MODE_DISABLED
	ga = main.goblin_ai
	sm = main.selection_manager
	sc = sm.squad_commander()
	if ga == null or sm == null or sc == null:
		print("  мозгов сцены нет — сценарий не поставить")
		_fin = "нет_сцены"
		_finish()
		return
	ga._reserve_done = true
	ga._plan = {}
	ga._ready_q.clear()
	var killed: int = _kill_strangers(Vector3.ZERO, 0.0)
	await pframes(6)
	ga.guards.clear()
	GameManager.pop_limit_enabled = false
	if FORGE == 1:
		for cell in [["archer", "1d"], ["spearman", "1d"], ["warrior", "1d"], ["swordsman", "1d"]]:
			GameManager.finish_research(P, _Forge.node_id(String(cell[0]), String(cell[1])))
	# ── ГЕОМЕТРИЯ ──────────────────────────────────────────────────────────
	var jz: float = rng.randf_range(-8.0, 8.0)
	var jg: float = rng.randf_range(-8.0, 8.0)
	var jd: float = rng.randf_range(-10.0, 10.0)
	var h_origin: Vector3
	var g_origin: Vector3
	var h_fwd := Vector3(1.0, 0.0, 0.0)
	var g_fwd := Vector3(-1.0, 0.0, 0.0)
	var h_plan: Array
	var g_plan: Array
	var per_row := 9
	if SCN == "ford":
		# Люди — на своём (западном) берегу, орда — на восточном; брод (0, 0),
		# полоса ±18 по Z. Центры армий ВНЕ полосы брода по Z: у концов в полосе
		# ford_route дороги не даёт, и привалы «подступ/за бродом» не строятся
		h_origin = Vector3(-58.0 + jg * 0.5, 0.0, -24.0 + jz)
		g_origin = Vector3(60.0 - jg * 0.5, 0.0, 26.0 - jz * 0.5)
		_h_dest = Vector3(78.0, 0.0, 16.0 + jd)
		_g_dest = Vector3(-78.0, 0.0, -24.0 + jd)
		per_row = 7
		h_plan = [["spearman", 5], ["warrior", 4], ["swordsman", 3], ["horseman", 2], ["archer", 4], ["catapult", 2]]
		g_plan = [["goblin_spearman", 10, 5, 16.0, 16.0], ["goblin_rider", 13, 7, 11.0, 12.0],
			["big_goblin", 8, 8, 9.0, 12.0], ["pig_boss", 1, 1, 0.0, 0.0]]
		_zone = Vector3(0.0, 0.0, 0.0)
		main._clear_area_of_resources(Vector3(-78.0, 0.0, -24.0), 62.0)
		main._clear_area_of_resources(Vector3(0.0, 0.0, 0.0), 50.0)
		main._clear_area_of_resources(Vector3(92.0, 0.0, 24.0), 72.0)
	else:
		# Поле восточного берега: люди фронтом на восток, орда — навстречу
		h_origin = Vector3(80.0 + jg * 0.5, 0.0, 5.0 + jz)
		g_origin = Vector3(150.0 - jg * 0.5, 0.0, 5.0 - jz * 0.5)
		_h_dest = Vector3(196.0, 0.0, 5.0 + jd)
		_g_dest = Vector3(48.0, 0.0, 5.0 - jd)
		h_plan = [["spearman", 8], ["warrior", 5], ["swordsman", 4], ["horseman", 3], ["archer", 5], ["catapult", 2]]
		g_plan = [["goblin_spearman", 9, 5, 16.0, 16.0], ["goblin_rider", 8, 8, 11.0, 12.0],
			["big_goblin", 6, 6, 10.0, 0.0]]
		_zone = Vector3(120.0, 0.0, 5.0)
		main._clear_area_of_resources(Vector3(80.0, 0.0, 5.0), 78.0)
		main._clear_area_of_resources(Vector3(160.0, 0.0, 5.0), 78.0)
	if MUL != 1.0:
		var sq_k: float = sqrt(MUL)
		for e in h_plan:
			e[1] = maxi(int(round(float(e[1]) * MUL)), 1)
		for e in g_plan:
			if String(e[0]) != "pig_boss":
				e[1] = maxi(int(round(float(e[1]) * MUL)), 1)
				e[2] = maxi(int(round(float(e[2]) * sq_k)), 1)
		per_row = int(round(float(per_row) * sq_k))
		if SCN == "ford":
			main._clear_area_of_resources(Vector3(-78.0, 0.0, -24.0), 62.0 * sq_k)
			main._clear_area_of_resources(Vector3(92.0, 0.0, 24.0), 72.0 * sq_k)
	if HSQ > 0:
		var left: int = HSQ
		var cut: Array = []
		for e in h_plan:
			var k: int = mini(int(e[1]), left)
			if k > 0:
				cut.append([e[0], k])
			left -= k
		h_plan = cut
	await pframes(4)
	_lay_humans(h_plan, h_origin, h_fwd, per_row)
	_lay_horde(g_plan, g_origin, g_fwd)
	for sid in _g_sids:
		_keep[int(sid)] = true
	await pframes(30)
	_h0 = _alive_n(_h_units)
	_g0 = _alive_n(_g_units)
	for u in _h_units:
		if is_instance_valid(u) and (u as Unit).stat_id == "archer":
			_arch0 += 1
	print("  сцена «%s» seed=%d forge=%d: люди %d (отрядов %d) у %s → %s; орда %d (отрядов %d) у %s → %s; чужих убрано %d; Свинобосс %s" % [
		SCN, SEED, FORGE, _h0, _h_sids.size(), str(h_origin), str(_h_dest), _g0, _g_sids.size(), str(g_origin), str(_g_dest), killed,
		str(GameManager.pig_boss_alive())])
	# ── ИЗМЕРИТЕЛИ ─────────────────────────────────────────────────────────
	_Opt.tick_meter = true; _Opt.tick_reset()
	_Opt.cmd_meter = true; _Opt.cmd_reset()
	_Opt.cmd_other_stacks = true
	_Opt.scan_meter = true; _Opt.scan_reset()
	_Opt.sys_meter = true; _Opt.sys_reset()
	_clock = load("res://qa_mass_am/FrameClock.gd").make(get_tree().root)
	_clock.on = true
	if PROF == 1:
		_Opt.profile_physics = true
	Unit.tgt_reset()
	_drown0 = Unit.drowned_total
	_drown_push0 = Unit.drown_by_push
	_nav_built0 = GameManager.nav_routes_built
	_Opt.nav_calls = 0
	GameManager.nav_worst_usec = 0
	# ── ПРИКАЗЫ: ОБЕ АРМИИ ОДНОВРЕМЕННО ────────────────────────────────────
	var men: Array = []
	for u in _h_units:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			men.append(u)
	sm.select_units(men)
	await pframes(2)
	var ok_am: bool = sm.order_at_world(_h_dest, true)
	for sid in _h_sids:
		_dests[int(sid)] = sc.attack_move_dest(int(sid))
	_launch_horde()
	var dl := ""
	for sid in _h_sids:
		var c0: Vector2 = GameManager.squad_centre_xz(int(sid))
		var d0: Vector3 = _dests[int(sid)]
		dl += " %d(%s):(%.0f,%.0f)→(%.0f,%.0f)" % [int(sid), GameManager.squad_type(int(sid)).substr(0, 3), c0.x, c0.y, d0.x, d0.z]
	print("  точки [A] отрядов:" + dl)
	print("  [A] людям: принят=%s, отрядов в режиме %d из %d; орда: волна %s, тактика «%s», привалов %d (виды %s), брод в пути %s" % [
		str(ok_am), int(sc.active_count), _h_sids.size(), str(_wave.get("id", -1)), _tactic,
		(_wave.get("legs", []) as Array).size(), str(_wave.get("leg_kind", [])), str(_wave.has("ford_ab"))])
	_am_issued = int(sc.active_count)
	_set_speed(SPEED)
	await _battle()
	_finish()

## Волна орды штатным путём вожака; цель подменяется точкой за спиной людей
func _launch_horde() -> void:
	var n0: int = ga.waves.size()
	var ws: bool = _Opt.wave_stages
	_Opt.wave_stages = false
	ga._launch("big_a", _g_sids.duplicate())
	_Opt.wave_stages = ws
	if ga.waves.size() <= n0:
		print("  волна орды не вышла")
		return
	var w: Dictionary = ga.waves[ga.waves.size() - 1]
	ga._oq.clear()
	w["name"] = "mass_probe"
	w["pos"] = GameManager.land_target(_g_dest)
	w["node"] = null
	if String(w["tactic"]) == "raid":
		w["tactic"] = "front"
	_tactic = String(w["tactic"])
	ga._assign_points(w)
	if ws:
		_WM.build_legs(ga, w)
		w["leg"] = -1
		w["legs_done"] = false
	var staged: bool = w.has("legs") and not (w["legs"] as Array).is_empty()
	if not staged:
		for sid in (w["sids"] as Array):
			var pts: Dictionary = w["pts"]
			if pts.has(sid):
				ga._order_move(int(sid), pts[sid]["stage"], false)
	_wave = w

# ═════════════════════════════════════════════════════════════════════════════
# БОЙ И ВЫБОРКА
# ═════════════════════════════════════════════════════════════════════════════
func _alive_n(list: Array) -> int:
	var n := 0
	for u in list:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			n += 1
	return n

func _field_n(list: Array) -> int:
	var n := 0
	for u in list:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and not (u as Unit).garrisoned:
			n += 1
	return n

func _dump_side(nm: String, list: Array) -> void:
	var alive := 0
	var garr := 0
	var pan := 0
	var ret := 0
	var sx := 0.0
	var st := [0, 0, 0, 0, 0, 0, 0, 0]
	for raw in list:
		if raw == null or not is_instance_valid(raw) or (raw as Unit).is_dead():
			continue
		var u := raw as Unit
		alive += 1
		if u.garrisoned:
			garr += 1
			continue
		if u.is_panicked(): pan += 1
		if u.retreating: ret += 1
		sx += u.global_position.x
		if u.state >= 0 and u.state < st.size(): st[u.state] += 1
	var fld: int = alive - garr
	var parts: Array = []
	var keys: Array = Unit.State.keys()
	for i in range(mini(st.size(), keys.size())):
		if int(st[i]) > 0:
			parts.append("%s %d" % [String(keys[i]), int(st[i])])
	print("  СОСТАВ %s: живых %d, в гарнизоне %d, в поле %d (паника %d, отход %d), средний x %.0f; %s" % [
		nm, alive, garr, fld, pan, ret, sx / float(maxi(fld, 1)), ", ".join(parts)])

func _battle() -> void:
	_w_t0 = 0.0
	var dt: float = float(STEP) / 60.0
	var purge_t := 0.0
	var split15_done := false
	var guard := 0
	while guard < 200000:
		guard += 1
		await pframes(STEP)
		_t += dt
		_w_frames += STEP
		_frames_total += STEP
		_sample(dt)
		if _am0 < 0 and _t >= AM_CHECK_SEC:
			_am0 = int(sc.active_count)
			print("  через %.0f с после приказа: отрядов людей в режиме [A] %d из %d (order_batch=%s, отложено бойцов %s)" % [
				AM_CHECK_SEC, _am0, _h_sids.size(), str(_Opt.order_batch), str(sm.get("order_q_deferred"))])
		purge_t += dt
		if purge_t >= 1.0:
			purge_t = 0.0
			_kill_strangers(_zone, 190.0)
			ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 0.0)
			if HOLD == 1 and not _wave.is_empty():
				_wave["calm"] = 0.0
			if not _wave.is_empty() and String(_wave.get("stage", "")) != _w_stage:
				_w_stage = String(_wave.get("stage", ""))
				print("  ВОЛНА t=%.0f: стадия «%s»" % [_t, _w_stage])
				if _w_stage == "home" and _t_home < 0.0:
					_t_home = _t
		if _t - _w_t0 >= WIN - 0.001:
			_window()
		var hn: int = _field_n(_h_units)
		var gn: int = _field_n(_g_units)
		if _phase < 2:
			var why := ""
			if hn == 0:
				why = "люди_выбиты"
			elif gn == 0:
				why = "орда_выбита"
			elif _t_contact >= 0.0 and _t - _last_act_t >= QUIET_SEC:
				why = "бой_затих"
			elif _t >= SEC:
				why = "срок"
			if why != "":
				_fin = why
				_t_end = _t
				_phase = 2
				_split_end = _split_report(_h_sids)
				print("  КОНЕЦ БОЯ t=%.0f с (%s): люди %d, орда %d; расколотых отрядов людей %d из %d %s" % [
					_t, why, hn, gn, int(_split_end[0]), int(_split_end[1]), String(_split_end[2])])
				_dump_side("люди", _h_units)
				_dump_side("орда", _g_units)
		else:
			var since: float = _t - _t_end
			if not split15_done and since >= 15.0:
				split15_done = true
				_split_15 = _split_report(_h_sids)
				print("  +15 с после боя: расколотых отрядов людей %d из %d %s" % [int(_split_15[0]), int(_split_15[1]), String(_split_15[2])])
			var am_left: int = int(sc.active_count)
			if split15_done and (am_left == 0 or since >= POST_MAX or hn == 0):
				break
	if _t - _w_t0 > 1.0:
		_window()

func _is_ranged(kind: String) -> bool:
	return kind == "archer" or kind == "catapult"

func _acts(u: Unit, kind: String) -> int:
	if kind == "archer" or kind == "catapult":
		var sf: Variant = u.get("shots_fired")
		return int(sf) if sf != null else 0
	return u._strike_count

func _sample(dt: float) -> void:
	var army = GameManager.army
	var any_act := false
	for side in range(2):
		var list: Array = _h_units if side == 0 else _g_units
		var foe_side: int = G if side == 0 else P
		for raw in list:
			if raw == null or not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u.is_dead() or u.garrisoned:
				continue
			var id: int = u.get_instance_id()
			var p: Vector3 = u.global_position
			var kind: String = u.stat_id
			var st: int = u.state
			var acts: int = _acts(u, kind)
			var rv: Variant = _tr.get(id)
			if rv == null:
				_tr[id] = [p.x, p.z, 0.0, 0.0, 0.0, 0.0, acts, 0, st, 0.0]
				continue
			var r: Array = rv
			var d: float = Vector2(p.x - float(r[0]), p.z - float(r[1])).length()
			var acted: bool = acts != int(r[6])
			if acted:
				any_act = true
				_acts_n[kind] = int(_acts_n.get(kind, 0)) + (acts - int(r[6]))
			var ranged: bool = _is_ranged(kind)
			var rad: float = maxf(CONTACT_R, u.attack_range) if ranged else CONTACT_R
			var f = army.nearest_of_side(p.x, p.z, foe_side, rad)
			var dn: float = 1.0e9
			if f != null and is_instance_valid(f):
				var fp: Vector3 = (f as Node3D).global_position
				dn = Vector2(fp.x - p.x, fp.z - p.z).length()
			var bits: int = int(r[7])
			var prev_st: int = int(r[8])
			var t = u.attack_target
			var has_t: bool = t != null and is_instance_valid(t) and not (t is Unit and (t as Unit).is_dead())
			var td: float = 1.0e9
			if has_t:
				var tp: Vector3 = (t as Node3D).global_position
				td = Vector2(tp.x - p.x, tp.z - p.z).length()
			# ── 1а. бег на месте ──
			if st == Unit.State.MOVING and prev_st == Unit.State.MOVING and d < RUN_EPS:
				r[2] = float(r[2]) + dt
				if float(r[2]) > RUN_SEC:
					if bits & 1 == 0:
						bits |= 1
						_event("бег_на_месте", u, kind, dn, td, has_t, _run_cause(u, p))
					_ev_max["бег_на_месте"] = maxf(float(_ev_max.get("бег_на_месте", 0.0)), float(r[2]))
			else:
				r[2] = 0.0
				bits &= ~1
			# ── 1б. статуя ──
			if st == Unit.State.ATTACKING and has_t and td > u.reach() + 0.5 and d < RUN_EPS and not acted:
				r[3] = float(r[3]) + dt
				if float(r[3]) > STAT_SEC:
					if bits & 2 == 0:
						bits |= 2
						_event("статуя", u, kind, dn, td, has_t, "")
					_ev_max["статуя"] = maxf(float(_ev_max.get("статуя", 0.0)), float(r[3]))
			else:
				r[3] = 0.0
				bits &= ~2
			# ── 1в. игнорирует врага ──
			if st == Unit.State.IDLE and dn <= IDLE_R and not u.dormant:
				r[4] = float(r[4]) + dt
				if float(r[4]) > IDLE_SEC:
					if bits & 4 == 0:
						bits |= 4
						_event("игнор_врага", u, kind, dn, td, has_t, "")
					_ev_max["игнор_врага"] = maxf(float(_ev_max.get("игнор_врага", 0.0)), float(r[4]))
			else:
				r[4] = 0.0
				bits &= ~4
			# ── 1г. стрелок молчит ──
			if ranged:
				var lo: float = 0.0
				var lim: float = ARCH_SEC
				var typ: String = "лучник_молчит"
				if kind == "catapult":
					lo = _UCfg.stat("catapult", "min_range", 6.0) + 1.0
					lim = CAT_SEC
					typ = "катапульта_молчит"
				if dn <= u.attack_range and dn >= lo and not acted:
					if float(r[5]) == 0.0:
						r[9] = dn
					r[5] = float(r[5]) + dt
					if float(r[5]) > lim:
						if bits & 8 == 0:
							bits |= 8
							var appr: String = "враг_идёт_на_него" if float(r[9]) - dn > 1.5 else ("враг_уходит" if dn - float(r[9]) > 1.5 else "враг_на_месте")
							_event(typ, u, kind, dn, td, has_t, appr)
						_ev_max[typ] = maxf(float(_ev_max.get(typ, 0.0)), float(r[5]))
						if kind == "archer" and float(r[5]) > 8.0 and bits & 16 == 0:
							bits |= 16
							_arch8 += 1
							_event("лучник_молчит_8с", u, kind, dn, td, has_t, "")
				else:
					r[5] = 0.0
					bits &= ~24
			# ── 2. скорость идущих и темп ударов ──
			if st == Unit.State.MOVING and prev_st == Unit.State.MOVING:
				var nominal: float = u._base_speed()
				var v: float = d / dt
				var mk: String = "%s|%d" % [kind, _phase]
				var mv: Variant = _mov.get(mk)
				if mv == null:
					mv = [0, 0, 0, 0.0]
					_mov[mk] = mv
				var ma: Array = mv
				ma[0] = int(ma[0]) + 1
				if dn > CONTACT_R:
					ma[1] = int(ma[1]) + 1
					ma[3] = float(ma[3]) + v / maxf(nominal, 0.1)
					if v < SLOW_FRAC * nominal:
						ma[2] = int(ma[2]) + 1
						_slow_event(u, kind, v, nominal, p)
			if st == Unit.State.ATTACKING and has_t and td <= u.reach() + 0.3:
				_reach_t[kind] = float(_reach_t.get(kind, 0.0)) + dt
				if not _cd.has(kind):
					_cd[kind] = u.attack_cooldown
			r[0] = p.x
			r[1] = p.z
			r[6] = acts
			r[7] = bits
			r[8] = st
	if any_act:
		_last_act_t = _t
		if _t_contact < 0.0:
			_t_contact = _t
			_phase = 1
			print("  КОНТАКТ t=%.1f с" % _t)
	if _phase == 2 and not _wave.is_empty():
		var wp: Vector3 = _wave["pos"]
		var near := 0
		var tot := 0
		for raw in _g_units:
			if raw == null or not is_instance_valid(raw) or (raw as Unit).is_dead() or (raw as Unit).garrisoned:
				continue
			tot += 1
			var gp: Vector3 = (raw as Unit).global_position
			if Vector2(gp.x - wp.x, gp.z - wp.z).length() <= 35.0:
				near += 1
		if tot > 0:
			_arr_g_best = maxf(_arr_g_best, float(near) / float(tot))

func _run_cause(u: Unit, p: Vector3) -> String:
	var army = GameManager.army
	var mt: Vector3 = u.move_target
	var dir := Vector3(mt.x - p.x, 0.0, mt.z - p.z)
	var ahead: Vector3 = p
	if dir.length() > 0.2:
		ahead = p + dir.normalized() * 1.0
	var dist_goal: float = dir.length()
	var g: String = "цель≤1м" if dist_goal <= 1.0 else ("цель≤3м" if dist_goal <= 3.0 else ("цель≤15м" if dist_goal <= 15.0 else "цель>15м"))
	var c := "неясно"
	if army.forest_at(ahead.x, ahead.z) or army.forest_at(p.x, p.z):
		c = "лес"
	elif GameManager.is_water(ahead.x, ahead.z) or GameManager.is_water(p.x, p.z):
		c = "вода"
	elif GameManager.in_building(ahead.x, ahead.z):
		c = "фундамент"
	elif GameManager.unit_grid.enemy_count(p, 1.3, u.faction) > 0:
		c = "чужое_тело"
	elif GameManager.unit_grid.allies_count_near(u, p, 0.8, 3) >= 2:
		c = "свои_тела"
	return c + "," + g

func _am_tag(u: Unit) -> String:
	if u.faction != P or u.squad_id <= 0:
		return ""
	if not sc.is_attack_moving(u.squad_id):
		return "AM:нет"
	return "AM:бой" if sc.is_fighting(u.squad_id) else "AM:марш"

func _flags(u: Unit) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if u._box_on: parts.append("коробка_ряд%d" % u._box_row)
	if u._mass_hold_until > Unit.game_ms(): parts.append("удержание_сноса")
	if u._atk_snooze: parts.append("дрёма")
	if u.retreating: parts.append("отход")
	if u.is_panicked(): parts.append("паника")
	if u.sprinting: parts.append("бег")
	if u.is_charging: parts.append("разгон")
	if u.stance != "attack": parts.append("стойка_" + u.stance)
	if u.pace_mult != 1.0: parts.append("темп%.1f" % u.pace_mult)
	if u.march_slow: parts.append("шагом")
	if u._slow_until_ms > Unit.game_ms(): parts.append("замедлен")
	if u._attack_is_forced: parts.append("приказ")
	if not u.tick_on: parts.append("тик_выкл")
	for k in FLAGS:
		var v: Variant = u.get(k)
		if v == null:
			continue
		if (v is bool and bool(v)) or ((v is int or v is float) and float(v) > 0.0):
			parts.append(String(k))
	if PROF == 1 and u.state == Unit.State.ATTACKING:
		parts.append(String(Unit.PA_TAGS[u._pa_tag]) if u._pa_tag < Unit.PA_TAGS.size() else "pa%d" % u._pa_tag)
	return ",".join(parts)

func _event(typ: String, u: Unit, kind: String, dn: float, td: float, has_t: bool, extra: String) -> void:
	var ek: String = "%s|%s" % [typ, kind]
	_ev[ek] = int(_ev.get(ek, 0)) + 1
	var tgt := "цели_нет"
	if has_t:
		var t = u.attack_target
		var tk: String = (t as Unit).stat_id if t is Unit else "здание"
		var over: float = td - u.reach()
		tgt = "цель_%s_%s" % [tk, "достаёт" if over <= 0.0 else ("за_досяг≤3м" if over <= 3.0 else ("за_досяг≤10м" if over <= 10.0 else "за_досяг>10м"))]
	var near: String = "враг≤3м" if dn <= 3.0 else ("враг≤8м" if dn <= 8.0 else ("враг≤12м" if dn <= 12.0 else "враг_далее"))
	var ph: String = ["до_контакта", "бой", "после_боя"][_phase]
	var vd: Array = []
	if typ.begins_with("лучник_молчит") and kind == "archer" and u.squad_id > 0:
		vd = _volley_diag(u.squad_id)
		extra += "," + String(vd[0])
	var sig: String = "%s|%s|%s|%s|%s|%s|%s|%s" % [kind, String(Unit.State.keys()[u.state]), ph, _am_tag(u), tgt, near, extra, _flags(u)]
	var sv: Variant = _ev_sig.get(typ)
	if sv == null:
		sv = {}
		_ev_sig[typ] = sv
	(sv as Dictionary)[sig] = int((sv as Dictionary).get(sig, 0)) + 1
	var ev: Variant = _ev_ex.get(typ)
	if ev == null:
		ev = []
		_ev_ex[typ] = ev
	if (ev as Array).size() < EX_MAX:
		var p: Vector3 = u.global_position
		var vol := ""
		if kind == "archer" and u.squad_id > 0:
			vol = " залп=%s таймер=%.2f отказов_дальн=%s" % [str(GameManager.squad_volley_mode(u.squad_id)), u._attack_timer, str(u.get("shots_refused_range"))]
			if vd.size() > 1:
				vol += " [" + String(vd[1]) + "]"
		(ev as Array).append("t=%.1f sid=%d (%.0f,%.0f) dn=%.1f td=%.1f%s %s" % [_t, u.squad_id, p.x, p.z, minf(dn, 99.0), minf(td, 99.0), vol, sig])

## Состояние залпа отряда тем же счётом, что GameManager._sweep_volleys:
## [метка для подписи, подробная строка]
func _volley_diag(sid: int) -> Array:
	var sqv: Variant = GameManager.squads.get(sid)
	if sqv == null:
		return ["отряда_нет", ""]
	if not GameManager.squad_volley_mode(sid):
		return ["по_готовности", ""]
	var sq: Dictionary = sqv
	var now: int = Unit.game_ms()
	var alive := 0
	var able := 0
	var ready := 0
	var nr_mov := 0
	var nr_doze := 0
	var nr_other := 0
	for m in (sq.get("members", []) as Array):
		if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		var a := m as Unit
		alive += 1
		var tr = a.attack_target
		if tr == null or not is_instance_valid(tr):
			continue
		if tr is Unit:
			if (tr as Unit).is_dead() or a.global_position.distance_to((tr as Unit).global_position) > a.attack_range:
				continue
		else:
			continue
		able += 1
		if a._attack_timer > 0.0:
			if a._atk_snooze: nr_doze += 1
			elif a.state != Unit.State.ATTACKING: nr_mov += 1
			else: nr_other += 1
			continue
		ready += 1
	var wait: int = int(sq.get("volley_wait", 0))
	var tag := "залп_порог_не_набран" if float(ready) < float(able) * 0.7 else ("залп_порог_набран_но_окна_нет" if now >= int(sq.get("volley_next", 0)) else "залп_пауза")
	var det := "живых %d, с целью в дальности %d, готовы %d, не готовы: дремлют %d / не в ATTACKING %d / перезарядка %d; ждёт залпа %.1f с; до volley_next %d мс, окно до %d мс" % [
		alive, able, ready, nr_doze, nr_mov, nr_other, (float(now - wait) / 1000.0) if wait > 0 else -1.0,
		int(sq.get("volley_next", 0)) - now, int(sq.get("volley_until", 0)) - now]
	return [tag, det]

func _slow_event(u: Unit, kind: String, v: float, nominal: float, p: Vector3) -> void:
	var b: String = "стоит" if v < 0.1 * nominal else ("<30%" if v < 0.3 * nominal else "<60%")
	var where := "поле"
	if GameManager.is_water(p.x, p.z):
		where = "вода"
	elif main.has_method("ford_sand") and bool(main.call("ford_sand", p.x, p.z)):
		where = "брод"
	elif GameManager.army.forest_at(p.x, p.z):
		where = "лес"
	var crowd: String = "теснота" if GameManager.unit_grid.allies_count_near(u, p, 0.8, 3) >= 2 else "свободно"
	var ph: String = ["до_контакта", "бой", "после_боя"][_phase]
	var sig: String = "%s|%s|%s|%s|%s|%s|%s" % [kind, b, ph, _am_tag(u), where, crowd, _flags(u)]
	_slow_sig[sig] = int(_slow_sig.get(sig, 0)) + 1
	if _slow_ex.size() < EX_MAX and _phase == 2:
		_slow_ex.append("t=%.1f sid=%d (%.0f,%.0f) v=%.2f из %.2f %s" % [_t, u.squad_id, p.x, p.z, v, nominal, sig])

# ── окно телеметрии ──────────────────────────────────────────────────────────
func _sq_alive(sid: int) -> int:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return 0
	var n := 0
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
	return n

func _sq_fac(sid: int) -> int:
	var sq: Variant = GameManager.squads.get(sid)
	return int((sq as Dictionary).get("faction", -1)) if sq != null else -1

func _unit_desc(uid: int) -> String:
	var o: Object = instance_from_id(uid)
	if o == null or not is_instance_valid(o) or not (o is Unit):
		return "(погиб)"
	var u := o as Unit
	return "%s/%d sid=%d %s %s" % [u.stat_id, u.faction, u.squad_id, String(Unit.State.keys()[u.state]), _flags(u)]

func _window() -> void:
	var secs: float = maxf(_t - _w_t0, 0.5)
	var tick: float = _Opt.tick_ms()
	var peak := 0.0
	for row in _Opt.sys_report():
		var r: Array = row
		_sys_us[String(r[0])] = int(_sys_us.get(String(r[0]), 0)) + int(r[1])
		if String(r[0]) == "gm_physics":
			peak = float(r[2]) / 1000.0
	if tick >= 0.0:
		_tick_sum += tick * float(_w_frames)
		_tick_n += _w_frames
		_tick_win_max = maxf(_tick_win_max, tick)
	_tick_peak = maxf(_tick_peak, peak)
	# приказы по источникам
	var by_src: Dictionary = {}
	for row in _Opt.cmd_report():
		var r: Array = row
		by_src[String(r[0])] = int(by_src.get(String(r[0]), 0)) + int(r[3])
	var src_line := ""
	var src_keys: Array = by_src.keys()
	src_keys.sort_custom(func(a, b): return int(by_src[a]) > int(by_src[b]))
	for i in range(src_keys.size()):
		var k: String = String(src_keys[i])
		var ps: float = float(by_src[k]) / secs
		_cmd_src_tot[k] = int(_cmd_src_tot.get(k, 0)) + int(by_src[k])
		_cmd_src_max[k] = maxf(float(_cmd_src_max.get(k, 0.0)), ps)
		if ps > 100.0:
			_cmd_src_flag += 1
		if i < 4:
			src_line += " %s %.0f/с%s;" % [k, ps, "!!!" if ps > 100.0 else ""]
	_cmd_total += _Opt.cmd_total
	# приказы по отрядам
	var by_sid: Dictionary = {}
	var top_src: Dictionary = {}
	for row in _Opt.cmd_sid_report():
		var r: Array = row
		var sid: int = int(r[1])
		if sid <= 0 or not (_keep.has(sid) or _dests.has(sid)):
			continue
		if not by_sid.has(sid):
			top_src[sid] = String(r[0])
		by_sid[sid] = int(by_sid.get(sid, 0)) + int(r[2])
	var worst_raw := 0.0
	var worst_desc := ""
	for sid in by_sid:
		var raw: float = float(by_sid[sid]) / secs
		var alive: int = maxi(_sq_alive(int(sid)), 1)
		var norm: float = raw / float(alive)
		_cmd_sq_windows += 1
		if raw > 3.0:
			_cmd_sq_flag_raw += 1
		if norm > 1.0:
			_cmd_sq_flag_norm += 1
		_cmd_sq_top.append([raw, norm, int(sid), GameManager.squad_type(int(sid)), _sq_fac(int(sid)), String(top_src[sid]), _t])
		if raw > worst_raw:
			worst_raw = raw
			worst_desc = "sid=%d %s/%d %.0f/с (%.2f на бойца, %s)" % [int(sid), GameManager.squad_type(int(sid)), _sq_fac(int(sid)), raw, norm, String(top_src[sid])]
	_cmd_sq_top.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	if _cmd_sq_top.size() > 10:
		_cmd_sq_top.resize(10)
	for k in _Opt.cmd_stacks:
		_stacks[k] = int(_stacks.get(k, 0)) + int(_Opt.cmd_stacks[k]) * 7
	# смены цели
	_tgt_tot[0] += Unit.tgt_sets
	_tgt_tot[1] += Unit.tgt_switches
	_tgt_tot[2] += Unit.tgt_drops
	_tgt_tot[3] += Unit.tgt_flipflops
	for k in Unit.tgt_by_class:
		var tr: PackedInt32Array = Unit.tgt_by_class[k]
		_tgt_cls[k] = int(_tgt_cls.get(k, 0)) + tr[1] + tr[2]
	var bu: Dictionary = Unit.tgt_by_unit
	var tgt_worst := 0.0
	for uid in bu:
		var ps: float = float(bu[uid]) / secs
		if ps >= 1.0:
			_tgt_hot += 1
		if ps > tgt_worst:
			tgt_worst = ps
		if ps >= 0.5:
			_tgt_top.append([ps, _unit_desc(int(uid)), _t])
	_tgt_top.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	if _tgt_top.size() > 10:
		_tgt_top.resize(10)
	# навигация и сканы
	var navc: int = _Opt.nav_calls
	_nav_calls += navc
	_nav_max_ps = maxf(_nav_max_ps, float(navc) / secs)
	_nav_worst = maxi(_nav_worst, GameManager.nav_worst_usec)
	_scan_tot += _Opt.scan_calls
	_scan_max_ps = maxf(_scan_max_ps, float(_Opt.scan_calls) / secs)
	for row in _Opt.scan_report():
		_scan_sites[String(row[0])] = int(_scan_sites.get(String(row[0]), 0)) + int(row[1])
	var ev_n := 0
	for k in _ev:
		ev_n += int(_ev[k])
	print("  ОКНО t=%3.0f ф%d: люди %d, орда %d, в [A] %d | тик %.2f мс (худший %.1f) | приказов %.0f/с:%s худший отряд: %s | смен цели %.0f/с (худший боец %.1f/с) | A* %.1f/с (худший %.2f мс) | сканов %.0f/с | аномалий всего %d" % [
		_t, _phase, _field_n(_h_units), _field_n(_g_units), int(sc.active_count), tick, peak, float(_Opt.cmd_total) / secs, src_line, worst_desc,
		float(Unit.tgt_switches + Unit.tgt_drops) / secs, tgt_worst, float(navc) / secs, float(GameManager.nav_worst_usec) / 1000.0,
		float(_Opt.scan_calls) / secs, ev_n])
	if _clock != null:
		var fw: Array = _clock.take_window()
		var fighting := 0
		var alive := 0
		for arr in [_h_units, _g_units]:
			for u in arr:
				if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
					alive += 1
					if (u as Unit).state == Unit.State.ATTACKING:
						fighting += 1
		var wsys: Dictionary = {}
		for row in _Opt.sys_report():
			wsys[String(row[0])] = int(row[1])
		_fps_rows.append([_t, fw[0], fw[1], fw[2], fw[3], fighting, alive, _top_line_ms(wsys, 6), secs])
		print("  КАДР t=%3.0f: физкадр %.2f мс + кадр отрисовки %.2f мс → FPS_cpu %.0f, худший физкадр %.1f мс; в бою %d из %d живых" % [
			_t, fw[0], fw[1], fw[2], fw[3], fighting, alive])
	_w_t0 = _t
	_w_frames = 0
	_Opt.tick_reset()
	_Opt.cmd_reset()
	_Opt.scan_reset()
	_Opt.sys_reset()
	Unit.tgt_reset()
	_Opt.nav_calls = 0
	_Opt.nav_usec = 0
	GameManager.nav_worst_usec = 0

# ── строй ────────────────────────────────────────────────────────────────────
## [расколотых, отрядов, "sid(род:кучи)…"]: отряд расколот, если вторая по
## величине куча (связность по SPLIT_GAP) не меньше max(2, 10 % живых)
func _split_report(sids: Array) -> Array:
	var split := 0
	var total := 0
	var who := ""
	for s in sids:
		var sid: int = int(s)
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		var pts: Array = []
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				pts.append((m as Unit).global_position)
		if pts.size() < 4:
			continue
		total += 1
		var sizes: Array = _clusters(pts)
		if sizes.size() >= 2 and int(sizes[1]) >= maxi(2, int(ceil(float(pts.size()) * 0.1))):
			split += 1
			if who.length() < 160:
				who += " %d(%s:%s)" % [sid, String((sq as Dictionary).get("type", "")), str(sizes)]
	return [split, total, who]

func _clusters(pts: Array) -> Array:
	var n: int = pts.size()
	var mark: PackedInt32Array = PackedInt32Array()
	mark.resize(n)
	mark.fill(-1)
	var sizes: Array = []
	var g2: float = SPLIT_GAP * SPLIT_GAP
	for i in range(n):
		if mark[i] >= 0:
			continue
		var cid: int = sizes.size()
		var stack: Array = [i]
		mark[i] = cid
		var cnt := 0
		while not stack.is_empty():
			var a: int = int(stack.pop_back())
			cnt += 1
			var pa: Vector3 = pts[a]
			for b in range(n):
				if mark[b] >= 0:
					continue
				var pb: Vector3 = pts[b]
				if (pa.x - pb.x) * (pa.x - pb.x) + (pa.z - pb.z) * (pa.z - pb.z) <= g2:
					mark[b] = cid
					stack.append(b)
		sizes.append(cnt)
	sizes.sort()
	sizes.reverse()
	return sizes

# ═════════════════════════════════════════════════════════════════════════════
# ИТОГ
# ═════════════════════════════════════════════════════════════════════════════
func _ev_n(typ: String) -> int:
	var n := 0
	for k in _ev:
		if String(k).begins_with(typ + "|"):
			n += int(_ev[k])
	return n

func _ev_kinds(typ: String) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in _ev:
		if String(k).begins_with(typ + "|"):
			parts.append("%s:%d" % [String(k).get_slice("|", 1), int(_ev[k])])
	return ",".join(parts) if parts.size() > 0 else "-"

func _print_hist(tag: String, typ: String, h: Dictionary, top: int) -> void:
	var keys: Array = h.keys()
	keys.sort_custom(func(a, b): return int(h[a]) > int(h[b]))
	for i in range(mini(keys.size(), top)):
		print("%s %s %d %s" % [tag, typ, int(h[keys[i]]), String(keys[i])])

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	if main == null or sc == null or _h0 == 0:
		print("ИТОГ seed=%d scn=%s fin=%s" % [SEED, SCN, _fin if _fin != "" else "сбой_постановки"])
		print("\n═════ ИТОГ qa_mass_%s/Probe: прошло 0, провалов: 1 ═════" % SCN)
		get_tree().quit()
		return
	var hn: int = _field_n(_h_units)
	var gn: int = _field_n(_g_units)
	# ── дошли ли люди до своих точек [A] ──
	var near := 0
	var tot := 0
	for raw in _h_units:
		if raw == null or not is_instance_valid(raw) or (raw as Unit).is_dead() or (raw as Unit).garrisoned:
			continue
		var u := raw as Unit
		var dv: Variant = _dests.get(u.squad_id)
		var d: Vector3 = dv if dv != null and (dv as Vector3).is_finite() else _h_dest
		tot += 1
		var p: Vector3 = u.global_position
		if Vector2(p.x - d.x, p.z - d.z).length() <= ARRIVE_R:
			near += 1
	var arr_h: float = float(near) / float(maxi(tot, 1))
	var h_won: bool = hn > 0 and (_fin == "орда_выбита" or (_fin == "бой_затих" and gn * 5 < hn))
	var g_won: bool = gn > 0 and (_fin == "люди_выбиты" or (_fin == "бой_затих" and hn * 5 < gn))
	var winner: String = "люди" if h_won else ("орда" if g_won else "нет")
	# ── скорость ──
	var mov_tot: Array = [0, 0, 0]
	var by_kind: Dictionary = {}
	var post_kind: Dictionary = {}
	for k in _mov:
		var a: Array = _mov[k]
		var kind: String = String(k).get_slice("|", 0)
		var ph: int = int(String(k).get_slice("|", 1))
		mov_tot[0] += int(a[0]); mov_tot[1] += int(a[1]); mov_tot[2] += int(a[2])
		var bk: Array = by_kind.get(kind, [0, 0, 0.0])
		bk[0] = int(bk[0]) + int(a[1]); bk[1] = int(bk[1]) + int(a[2]); bk[2] = float(bk[2]) + float(a[3])
		by_kind[kind] = bk
		if ph == 2:
			var pk: Array = post_kind.get(kind, [0, 0, 0.0])
			pk[0] = int(pk[0]) + int(a[1]); pk[1] = int(pk[1]) + int(a[2]); pk[2] = float(pk[2]) + float(a[3])
			post_kind[kind] = pk
	var slow_share: float = 100.0 * float(mov_tot[2]) / float(maxi(int(mov_tot[1]), 1))
	var slow_kinds: PackedStringArray = PackedStringArray()
	for kind in by_kind:
		var bk: Array = by_kind[kind]
		if int(bk[0]) >= 40:
			slow_kinds.append("%s:%.1f%%/v%.2f" % [String(kind), 100.0 * float(bk[1]) / float(bk[0]), float(bk[2]) / float(bk[0])])
	var post_kinds: PackedStringArray = PackedStringArray()
	var post_out := 0
	var post_slow := 0
	for kind in post_kind:
		var pk: Array = post_kind[kind]
		post_out += int(pk[0]); post_slow += int(pk[1])
		if int(pk[0]) >= 40:
			post_kinds.append("%s:%.1f%%/v%.2f" % [String(kind), 100.0 * float(pk[1]) / float(pk[0]), float(pk[2]) / float(pk[0])])
	var post_share: float = 100.0 * float(post_slow) / float(maxi(post_out, 1))
	var tempo: PackedStringArray = PackedStringArray()
	for kind in _reach_t:
		var rt: float = float(_reach_t[kind])
		if rt >= 30.0:
			tempo.append("%s:%.2f" % [String(kind), float(_acts_n.get(kind, 0)) / rt * float(_cd.get(kind, 1.0))])
	var n_run: int = _ev_n("бег_на_месте")
	var n_stat: int = _ev_n("статуя")
	var n_idle: int = _ev_n("игнор_врага")
	var n_arch: int = _ev_n("лучник_молчит")
	var n_cat: int = _ev_n("катапульта_молчит")
	var heads: int = _h0 + _g0
	var tick_avg: float = _tick_sum / float(maxi(_tick_n, 1))
	var src_max := 0.0
	var src_max_name := "-"
	for k in _cmd_src_max:
		if float(_cmd_src_max[k]) > src_max:
			src_max = float(_cmd_src_max[k])
			src_max_name = String(k)
	var sq_raw_max := 0.0
	var sq_norm_max := 0.0
	for row in _cmd_sq_top:
		sq_raw_max = maxf(sq_raw_max, float(row[0]))
		sq_norm_max = maxf(sq_norm_max, float(row[1]))
	var tgt_max: float = float(_tgt_top[0][0]) if not _tgt_top.is_empty() else 0.0
	var dur: float = maxf(_t, 1.0)
	var drowned: int = Unit.drowned_total - _drown0
	var drown_push: int = Unit.drown_by_push - _drown_push0
	var split_end_pct: float = 100.0 * float(_split_end[0]) / float(maxi(int(_split_end[1]), 1))
	var split_15_pct: float = 100.0 * float(_split_15[0]) / float(maxi(int(_split_15[1]), 1))
	# ── отчёт ──
	print("\n📋 **СВОДКА qa_mass_%s/Probe seed=%d**" % [SCN, SEED])
	print("  ход: контакт на %.0f с, конец боя на %.0f с (%s), всего %.0f с игры; люди %d → %d, орда %d → %d; победитель: %s" % [
		_t_contact, _t_end, _fin, _t, _h0, hn, _g0, gn, winner])
	print("  аномалии (эпизодов): бег на месте >%.0f с %d [%s]; статуи >%.0f с %d [%s]; игнор врага >%.0f с %d [%s]; лучник молчит >%.0f с %d из %d лучников; катапульта молчит >%.0f с %d" % [
		RUN_SEC, n_run, _ev_kinds("бег_на_месте"), STAT_SEC, n_stat, _ev_kinds("статуя"), IDLE_SEC, n_idle, _ev_kinds("игнор_врага"),
		ARCH_SEC, n_arch, _arch0, CAT_SEC, n_cat])
	print("  худшая длительность, с: %s" % str(_ev_max))
	print("  скорость вне контакта: медленнее %.0f %% номинала %.1f %% бойцо-выборок (%d из %d); по родам (доля/средняя доля номинала): %s" % [
		SLOW_FRAC * 100.0, slow_share, int(mov_tot[2]), int(mov_tot[1]), ", ".join(slow_kinds)])
	print("  скорость ПОСЛЕ БОЯ вне контакта: медленных %.1f %% (%d из %d): %s" % [post_share, post_slow, post_out, ", ".join(post_kinds)])
	print("  темп ударов (факт/номинал при цели на длине оружия): %s" % ", ".join(tempo))
	print("  приказы: всего %d (%.0f/с); по источникам (всего, макс/с): %s" % [_cmd_total, float(_cmd_total) / dur, _src_line()])
	print("  отряды с самым частым приказом (вызовов/с на отряд, на бойца, отряд, источник, t):")
	for row in _cmd_sq_top:
		print("    %.0f/с  %.2f/бойца/с  sid=%d %s/%d  %s  t=%.0f" % [float(row[0]), float(row[1]), int(row[2]), String(row[3]), int(row[4]), String(row[5]), float(row[6])])
	print("  смены цели: взял %d, сменил %d, бросил %d, качнулся %d; по родам (смен+сбросов): %s" % [int(_tgt_tot[0]), int(_tgt_tot[1]), int(_tgt_tot[2]), int(_tgt_tot[3]), str(_tgt_cls)])
	for row in _tgt_top:
		print("    %.1f/с  %s  t=%.0f" % [float(row[0]), String(row[1]), float(row[2])])
	print("  A*: NavPath %d (макс %.1f/с), построено %d, худший %.2f мс; сканов сетки %d (макс %.0f/с): %s" % [
		_nav_calls, _nav_max_ps, GameManager.nav_routes_built - _nav_built0, float(_nav_worst) / 1000.0, _scan_tot, _scan_max_ps, _top_line(_scan_sites, 6)])
	print("  подсистемы, мс всего: %s" % _top_line_ms(_sys_us, 8))
	var os_rows: Array = []
	var gai_cls = load("res://scripts/goblin/GoblinAI.gd")
	for k in gai_cls.order_sites:
		os_rows.append([k, gai_cls.order_sites[k]])
	os_rows.sort_custom(func(x, y): return int((x[1] as Array)[1]) > int((y[1] as Array)[1]))
	print("  приказы орды по месту выдачи (заказов отряду, бойцов):")
	for i in range(mini(14, os_rows.size())):
		print("    %6d бойцов  %5d заказов  %s" % [int((os_rows[i][1] as Array)[1]), int((os_rows[i][1] as Array)[0]), String(os_rows[i][0])])
	print("  правки 19.11: бег снят упором %d, залп по потолку %d, стяжка удержала цель %d, повторов орды погашено %d (бойцам %d), заслон оставлен в бою %d, задач сохранено %d, выстрелов в упор %d" % [
		Unit.sprint_contact_drops, GameManager.volley_hard_opens, Unit.coh_keep_skips, int(gai_cls.orders_damped), int(gai_cls.men_damped), int(gai_cls.hq_hold_keeps), int(gai_cls.hq_task_keeps), Archer.point_blank_shots])
	if _clock != null:
		var fs: Dictionary = _clock.summary()
		if not fs.is_empty():
			print("  ═ FPS (процессор, без отрисовки GPU): средний %.0f (физкадр %.2f + кадр %.2f мс), 1 %% худших %.0f (физкадр %.1f мс), минимальный %.0f (худший физкадр %.1f мс), физкадров %d" % [
				fs["fps"], fs["phys"], fs["proc"], fs["fps_1low"], fs["p99"], fs["fps_min"], fs["worst"], fs["frames"]])
		var peak: Array = []
		for r in _fps_rows:
			if peak.is_empty() or int(r[5]) > int(peak[5]):
				peak = r
		if not peak.is_empty():
			print("  ═ ПИК ЗАМЕСА t=%.0f: в бою %d из %d живых — FPS_cpu %.0f (физкадр %.2f + кадр %.2f мс, худший %.1f мс); нагрузка окна (мс за %.0f с): %s" % [
				float(peak[0]), int(peak[5]), int(peak[6]), float(peak[3]), float(peak[1]), float(peak[2]), float(peak[4]), float(peak[8]), String(peak[7])])
	print("  строй людей: расколотых в конце боя %d из %d%s; через 15 с %d из %d%s" % [int(_split_end[0]), int(_split_end[1]), String(_split_end[2]),
		int(_split_15[0]), int(_split_15[1]), String(_split_15[2])])
	print("  у точек [A] (≤ %.0f м): людей %.0f %%, отрядов ещё в режиме [A] %d; орда у своей точки (лучшее) %.0f %%; утонуло %d (из них от толчка %d)" % [
		ARRIVE_R, arr_h * 100.0, int(sc.active_count), _arr_g_best * 100.0, drowned, drown_push])
	for typ in _ev_sig:
		_print_hist("АТР", String(typ), _ev_sig[typ], 12)
	_print_hist("АТР", "медленный_шаг", _slow_sig, 14)
	for typ in _ev_ex:
		for line in (_ev_ex[typ] as Array):
			print("ПРИМЕР %s seed=%d %s" % [String(typ), SEED, String(line)])
	for line in _slow_ex:
		print("ПРИМЕР медленный_шаг seed=%d %s" % [SEED, String(line)])
	_print_hist("ЦЕП", "×", _stacks, 14)
	var hot: Dictionary = {}
	for hk in _stacks:
		if String(hk).begins_with("HOT") or String(hk).begins_with("AMMOVE"):
			hot[hk] = _stacks[hk]
	_print_hist("ГОРЯЧИЕ", "×", hot, 60)
	# ── вердикты ──
	print("")
	verdict("M0 режим [A] жив через %.0f с после приказа (≥ 90 %% отрядов)" % AM_CHECK_SEC, _am0 * 10 >= _h_sids.size() * 9,
		"%d из %d, принято при клике %d; order_batch=%s" % [_am0, _h_sids.size(), _am_issued, str(_Opt.order_batch)])
	verdict("M1 бой состоялся", _t_contact >= 0.0 and (hn < _h0 or gn < _g0), "контакт %.0f с, потери %d/%d" % [_t_contact, _h0 - hn, _g0 - gn])
	verdict("M2 «бег на месте» > %.0f с: эпизодов ≤ 1 %% голов" % RUN_SEC, n_run * 100 <= heads, "%d из %d" % [n_run, heads])
	verdict("M3 «статуи» > %.0f с: эпизодов ≤ 1 %% голов" % STAT_SEC, n_stat * 100 <= heads, "%d из %d" % [n_stat, heads])
	verdict("M4 «игнорирует врага» > %.0f с: эпизодов ≤ 1 %% голов" % IDLE_SEC, n_idle * 100 <= heads, "%d из %d" % [n_idle, heads])
	verdict("M5 лучники не молчат > %.0f с при враге в дальности: эпизодов ≤ 5 %% лучников" % ARCH_SEC, n_arch * 20 <= maxi(_arch0, 1), "%d из %d" % [n_arch, _arch0])
	verdict("M6 шаг вне контакта: медленнее %.0f %% номинала ≤ 10 %% выборок" % (SLOW_FRAC * 100.0), slow_share <= 10.0, "%.1f %%" % slow_share)
	verdict("M7 приказы: ни одного отряда > 1 приказа на бойца в с за окно и ни одного источника > 100/с", _cmd_sq_flag_norm == 0 and _cmd_src_flag == 0,
		"отрядо-окон > 1/бойца/с %d (> 3 вызовов/с на отряд %d из %d), окон источника > 100/с %d (макс %s %.0f/с)" % [_cmd_sq_flag_norm, _cmd_sq_flag_raw, _cmd_sq_windows, _cmd_src_flag, src_max_name, src_max])
	verdict("M8 смены цели: нет бойца ≥ 1 смены/с за окно", _tgt_hot == 0, "бойцо-окон %d, худший %.1f/с" % [_tgt_hot, tgt_max])
	verdict("M9 строй: через 15 с после боя расколото ≤ 20 %% отрядов людей", int(_split_15[1]) == 0 or split_15_pct <= 20.0, "%.0f %% (в конце боя %.0f %%)" % [split_15_pct, split_end_pct])
	if h_won:
		verdict("M10 победитель дошёл до точки [A] (≥ %.0f %% живых в %.0f м)" % [ARRIVE_FRAC * 100.0, ARRIVE_R], arr_h >= ARRIVE_FRAC, "%.0f %%, в режиме [A] осталось %d" % [arr_h * 100.0, int(sc.active_count)])
	else:
		print("  M10 не судится: победитель «%s» (у орды после победы штатный путь — домой)" % winner)
	print("ДОП hold=%d t_home=%d arch8=%d arch_max=%.1f" % [HOLD, int(_t_home), _arch8, float(_ev_max.get("лучник_молчит", 0.0))])
	print("ИТОГ seed=%d scn=%s batch=%d am0=%d forge=%d tactic=%s fin=%s win=%s t_contact=%.0f t_end=%.0f t_all=%.0f h0=%d g0=%d h1=%d g1=%d run=%d stat=%d idle=%d arch=%d arch_n=%d cat=%d run_k=%s stat_k=%s idle_k=%s slow=%.1f slow_post=%.1f slow_k=%s tempo=%s cmd_ps=%.0f sq_raw_max=%.0f sq_norm_max=%.2f sq_flag_raw=%d sq_flag_norm=%d src_max=%s:%.0f src_flag=%d tgt_ps=%.1f tgt_max=%.1f tgt_hot=%d nav_ps=%.1f nav_worst_ms=%.2f scan_ps=%.0f tick=%.2f tick_win_max=%.2f tick_peak=%.1f split_end=%.0f split_15=%.0f arr_h=%.0f arr_g=%.0f am_left=%d drowned=%d drown_push=%d fails=%d" % [
		SEED, SCN, 1 if _Opt.order_batch else 0, _am0, FORGE, _tactic if _tactic != "" else "-", _fin, winner, _t_contact, _t_end, _t, _h0, _g0, hn, gn,
		n_run, n_stat, n_idle, n_arch, _arch0, n_cat, _ev_kinds("бег_на_месте"), _ev_kinds("статуя"), _ev_kinds("игнор_врага"),
		slow_share, post_share, ",".join(slow_kinds) if slow_kinds.size() > 0 else "-", ",".join(tempo) if tempo.size() > 0 else "-",
		float(_cmd_total) / dur, sq_raw_max, sq_norm_max, _cmd_sq_flag_raw, _cmd_sq_flag_norm, src_max_name, src_max, _cmd_src_flag,
		float(int(_tgt_tot[1]) + int(_tgt_tot[2])) / dur, tgt_max, _tgt_hot, float(_nav_calls) / dur, float(_nav_worst) / 1000.0,
		float(_scan_tot) / dur, tick_avg, _tick_win_max, _tick_peak, split_end_pct, split_15_pct, arr_h * 100.0, _arr_g_best * 100.0,
		int(sc.active_count), drowned, drown_push, _fail])
	print("\n═════ ИТОГ qa_mass_%s/Probe: прошло %d, провалов: %d ═════" % [SCN, _pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _src_line() -> String:
	var keys: Array = _cmd_src_tot.keys()
	keys.sort_custom(func(a, b): return int(_cmd_src_tot[a]) > int(_cmd_src_tot[b]))
	var s := ""
	for i in range(mini(keys.size(), 10)):
		s += " %s %d (%.0f/с)%s;" % [String(keys[i]), int(_cmd_src_tot[keys[i]]), float(_cmd_src_max[keys[i]]), "!!!" if float(_cmd_src_max[keys[i]]) > 100.0 else ""]
	return s

func _top_line(h: Dictionary, top: int) -> String:
	var keys: Array = h.keys()
	keys.sort_custom(func(a, b): return int(h[a]) > int(h[b]))
	var s := ""
	for i in range(mini(keys.size(), top)):
		s += " %s %d;" % [String(keys[i]), int(h[keys[i]])]
	return s

func _top_line_ms(h: Dictionary, top: int) -> String:
	var keys: Array = h.keys()
	keys.sort_custom(func(a, b): return int(h[a]) > int(h[b]))
	var s := ""
	for i in range(mini(keys.size(), top)):
		s += " %s %.0f;" % [String(keys[i]), float(h[keys[i]]) / 1000.0]
	return s
