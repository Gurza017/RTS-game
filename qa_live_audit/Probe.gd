extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД ЖИВОЙ ПАРТИИ: ПЕТЛИ «ВЗЯЛ — БРОСИЛ», ЕЖЕКАДРОВЫЙ МУСОР, РАДАРЫ, ПРИКАЗЫ
## (ТЗ 10.11.2026 — «полевое тестирование»)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main со ВСЕМИ ИИ (красный, орда, пни, гноллы, Свинобосс) и
## БОТОМ ИГРОКА: крепость, бараки, стрелковая, дома; найм настоящим
## queue_unit с ценой конфига; приказы по минутам — [S] у базы, [A] на
## рудник/базу красного и деревню орды, ПКМ-замок на ближайший чужой отряд,
## [F1] в замок, снова в поле. Время ×TICKS_MULT, MINUTES игровых минут.
## РАЗ В ИГРОВУЮ МИНУТУ печатается срез телеметрии (все счётчики — разность
## за минуту):
##   • ПРИКАЗЫ по источникам и по отрядам (cmd_meter), переносы/возвраты точки;
##   • ЦЕПОЧКИ безымянных приказов и сбросов цели с номерами строк (cmd_other_stacks);
##   • СМЕНЫ ЦЕЛИ по родам и ПОИМЁННО (Unit.tgt_by_unit): кто качается;
##   • ДРЁМА перезарядки — пробуждения по причинам (ядро);
##   • СКАНЫ сетки по местам вызова (scan_meter);
##   • НАВИГАЦИЯ: A*, промахи кэша, провалы, худший;
##   • СМЫКАНИЯ: кто зовёт, интервалы, отряды (cr_*);
##   • ПОДСИСТЕМЫ (_process/_physics): мс/кадр и ВЫЗОВОВ/КАДР — всё, что идёт
##     чаще раза в кадр без дросселя, помечается «!!! каждый кадр»;
##   • GC/объекты: КБ C# на кадр, сборки, прирост объектов и узлов, сироты;
##   • события телеметрии (паника, вызволения, тревоги) по видам;
##   • каждую PROF_EVERY-ю минуту — профиль веток тика с ВЫЗОВАМИ на кадр.
## В конце — сводка подозреваемых за партию. Вердикт один: SCRIPT ERROR нет
## и партия дожила. Запуск:
##   godot --headless --path . res://qa_live_audit/Probe.tscn -- minutes=30 [speed=4]

const TICKS_MULT_DEF := 4
const PROF_EVERY := 5
const F := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const G := Constants.FACTION_GOBLIN
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const TRAIN_SCALE := 0.5

var MINUTES := 30.0
var SPEED := TICKS_MULT_DEF
var main = null
var sm = null
var cmd = null
var _done := false
var _last_min := -1
var _max_steps := 8
var _castle: Building = null
var _barracks: Array = []
var _archery: Building = null
var _houses := 0
var _bot_step := 0
var _army_out := false
# ── копилки за минуту ──
var _m_t0_usec := 0
var _m_frames := 0
var _walls: PackedFloat32Array = PackedFloat32Array()
var _wall_prev := 0
var _sn0: PackedInt32Array = PackedInt32Array([0, 0, 0])
var _nav0: Array = [0, 0, 0, 0, 0]
var _gc0: Array = [0, 0, 0, 0]
var _obj0 := 0
var _node0 := 0
var _orph0 := 0
var _tm0 := 0
var _unst0 := 0
var _giveup0 := 0
var _deaths0: Dictionary = {}
var _prof_on := false
# ── сводка за партию ──
var _agg_stacks: Dictionary = {}
var _agg_cmd: Dictionary = {}
var _agg_scan: Dictionary = {}
var _agg_sys_calls: Dictionary = {}
var _agg_sys_us: Dictionary = {}
var _agg_churn_cls: Dictionary = {}
var _agg_events: Dictionary = {}
var _agg_snooze: Array = [0, 0, 0]
var _agg_nav: Array = [0, 0, 0, 0]
var _agg_minutes := 0
var _errors := 0
var _worst_units: Array = []     # [n, описание] за партию
var _reform_agg: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="):
			MINUTES = float(s.substr(8))
		elif s.begins_with("speed="):
			SPEED = maxi(int(s.substr(6)), 1)
		elif s.begins_with("save="):
			SAVE = s.substr(5)
		elif s == "ford=1":
			FORD = true
		elif s == "red=1":
			RED = true
			Unit.dbg_order_src = true
	call_deferred("_run")
	get_tree().create_timer(21000.0 if FORD else 5400.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился")
		_finish(false))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _finish(alive: bool) -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	if FORD:
		_ford_summary()
	_summary()
	_scatter_final()
	_red_report(true)
	print("  ВЕРДИКТ L1 партия дожила до %.0f-й минуты: %s" % [MINUTES, "ПРОШЛО" if alive else "НЕ ПРОШЛО"])
	print("\n═════ ИТОГ qa_live_audit/Probe: провалов: %d ═════" % (0 if alive else 1))
	get_tree().quit()

func _set_speed(k: int) -> void:
	Engine.physics_ticks_per_second = 60 * k
	Engine.max_physics_steps_per_frame = _max_steps * k
	Engine.time_scale = float(k)

func _read_save(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32()
	f.get_32()
	f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _run() -> void:
	if SAVE != "":
		var st: Dictionary = _read_save(SAVE)
		print("  слепок %s: ключей %d" % [SAVE, st.size()])
		GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	await pframes(6)
	sm = main.selection_manager
	cmd = sm.squad_commander()
	_max_steps = Engine.max_physics_steps_per_frame
	# Измерители — на всю партию (одна проверка bool на событие)
	_Opt.tick_meter = true; _Opt.tick_reset()
	_Opt.vis_meter = true; _Opt.vis_reset()
	_Opt.cmd_meter = true; _Opt.cmd_reset()
	_Opt.cmd_other_stacks = true
	_Opt.scan_meter = true; _Opt.scan_reset()
	_Opt.sys_meter = true; _Opt.sys_reset()
	Unit.tgt_reset()
	_minute_start()
	_set_speed(SPEED)
	print("  зонд живой партии: %.0f игровых минут, ускорение ×%d; все ИИ живы, бот игрока включён" % [MINUTES, SPEED])
	if SAVE == "":
		await _bot_setup()

# ═════════════════════════════════════════════════════════════════════════════
# БОТ ИГРОКА
# ═════════════════════════════════════════════════════════════════════════════
func _place(script_path: String, at: Vector3) -> Building:
	main._clear_area_of_resources(at, 9.0)
	main._clear_trees(at, 9.0)
	var b: Building = load(script_path).new()
	b.faction = F
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

func _player_castle() -> Building:
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if is_instance_valid(b) and b is Castle and String((b as Node).get_script().resource_path).ends_with("/Castle.gd"):
			return b
	return null

func _bot_setup() -> void:
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	_castle = _player_castle()
	if _castle == null:
		_castle = _place("res://scripts/Castle.gd", base)
	await pframes(4)
	_barracks.append(_place("res://scripts/Barracks.gd", base + Vector3(22.0, 0, 14.0)))
	_barracks.append(_place("res://scripts/Barracks.gd", base + Vector3(22.0, 0, -6.0)))
	_archery = _place("res://scripts/Archery.gd", base + Vector3(8.0, 0, 26.0))
	if FORD:
		_barracks.append(_place("res://scripts/Barracks.gd", base + Vector3(22.0, 0, 34.0)))
	while GameManager.pop_army_cap(F) < (1000 if FORD else 600) and _houses < (90 if FORD else 40):
		_place("res://scripts/House.gd", base + Vector3(-14.0 + float(_houses % 6) * 4.0, 0, -26.0 - float(_houses / 6) * 4.0))
		_houses += 1
	await pframes(4)
	print("  бот: крепость, 2 барака, стрелковая, домов %d, лимит армии %d" % [_houses, GameManager.pop_army_cap(F)])

## Доход артели (рабочие партии не водятся ботом): раз в минуту — как сдача
func _bot_income() -> void:
	for rt in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_FOOD, Constants.RESOURCE_STONE]:
		ResourceManager.add_resource(F, int(rt), 1200.0)

## Найм: каждая пустая очередь получает заказ (настоящий queue_unit, цена
## конфига, время ×TRAIN_SCALE)
func _bot_recruit() -> void:
	# Брод-аудит: армия бота под стать красной (второй прогон без потолка дал 6000
	# бойцов игрока к 25-й минуте — сценарий не партия, а стресс числом)
	if FORD and _count_fac(F) >= clampi(int(float(_count_fac(E)) * 1.1), 600, 2200):
		return
	var k := 0
	for b in _barracks + [_archery]:
		if b == null or not is_instance_valid(b) or (b as Building).is_dead():
			continue
		var bb := b as Building
		if not bb.production_queue.is_empty():
			continue
		var bld: String = "archery" if bb == _archery else "barracks"
		var kind: String = "archer" if bb == _archery else (["spearman", "spearman", "warrior"][k % 3])
		var cfg: Dictionary = _UCfg.train_cfg(bld, kind)
		bb.squad_size = int(cfg.get("squad", 20))
		bb.squad_cols = int(cfg.get("cols", 5))
		bb.queue_unit(kind, _UCfg.train_cost(bld, kind), float(cfg.get("time", 20.0)) * TRAIN_SCALE)
		k += 1

func _army_sids() -> Array:
	var o: Array = []
	for key in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[key]
		if int(sq.get("faction", -1)) != F:
			continue
		if String(sq.get("type", "")) in ["spearman", "warrior", "archer", "swordsman", "horseman"]:
			if _members(int(key)).size() >= 3:
				o.append(int(key))
	return o

func _members(sid: int) -> Array:
	var o: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return o
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
			o.append(m)
	return o

func _select_army() -> int:
	var all: Array = []
	var sids: Array = _army_sids()
	for s in sids:
		all.append_array(_members(s))
	if sm == null:
		return 0
	sm.select_units(all)
	return sids.size()

func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		get_tree().root.push_input(e, true)
		await get_tree().process_frame
	await get_tree().process_frame

func _dry(p: Vector3) -> Vector3:
	if not main.is_water(p.x, p.z):
		return p
	for ring in range(1, 8):
		for k in range(12):
			var a: float = TAU * float(k) / 12.0
			var q := p + Vector3(cos(a), 0.0, sin(a)) * float(ring) * 5.0
			if not main.is_water(q.x, q.z):
				return q
	return p

## Ближайший к точке чужой отряд (красный или орда) — для ПКМ-замка
func _nearest_foe_squad(from: Vector3) -> Array:
	var best: Array = []
	var bd := 1.0e9
	for key in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[key]
		var fac: int = int(sq.get("faction", -1))
		if fac == F or fac < 0:
			continue
		var men: Array = _members(int(key))
		if men.size() < 3:
			continue
		var c: Vector3 = (men[0] as Unit).global_position
		var d: float = Vector2(c.x - from.x, c.z - from.z).length()
		if d < bd:
			bd = d
			best = men
	return best

## Сценарий по минутам: держать базу → в поле → замок цели → домой → снова
func _bot_minute(m: int) -> void:
	_bot_income()
	_bot_recruit()
	if FORD:
		await _bot_ford(m)
		return
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	var red: Vector3 = main.ENEMY_BASE_ANCHOR
	var village: Vector3 = main.goblin_village_center()
	village.y = 0.0
	var mid: Vector3 = (base + red) * 0.5
	var n: int = _select_army()
	if n == 0:
		return
	var what := ""
	match m:
		4:
			await _key(KEY_S)
			sm.order_at_world(_dry(base + Vector3(30.0, 0.0, 0.0)), false)
			what = "[S] заслон у базы (+30 м)"
		8:
			await _key(KEY_C)
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(mid), true)
			what = "[A] на середину карты"
		11:
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(red + Vector3(-30.0, 0.0, 0.0)), true)
			what = "[A] к базе красного (−30 м)"
		14:
			var foe: Array = _nearest_foe_squad(mid)
			if not foe.is_empty():
				for s in _army_sids():
					for u in _members(s):
						(u as Unit).command_attack(foe[0], true)
				what = "ПКМ-замок на отряд %s/%d (%d бойцов)" % [(foe[0] as Unit).stat_id, (foe[0] as Unit).faction, foe.size()]
		17:
			await _key(KEY_F1)
			what = "[F1] все в замок"
		20:
			# Выпуск из гарнизона — командой крепости, как кнопкой
			if _castle != null and is_instance_valid(_castle) and not _castle.is_dead():
				var inside: Array = []
				for g in (_castle.get("garrison") as Array):
					inside.append(int((g as Dictionary)["sid"]))
				for sid in inside:
					_castle.call("release_garrison", sid)
			await pframes(10)
			_select_army()
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(village + Vector3(-25.0, 0.0, 0.0)), true)
			what = "выпуск из замка, [A] на деревню орды"
		24:
			await _key(KEY_S)
			sm.order_at_world(_dry(mid + Vector3(0.0, 0.0, 20.0)), false)
			what = "[S] посреди карты"
		27:
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(red), true)
			what = "[A] на базу красного"
	if what != "":
		print("  бот (мин %d, отрядов %d): %s" % [m, n, what])

# ═════════════════════════════════════════════════════════════════════════════
# ТЕЛЕМЕТРИЯ
# ═════════════════════════════════════════════════════════════════════════════
func _minute_start() -> void:
	_m_t0_usec = Time.get_ticks_usec()
	_m_frames = 0
	_walls = PackedFloat32Array()
	_wall_prev = 0
	_Opt.tick_reset()
	_Opt.vis_reset()
	_Opt.cmd_reset()
	_Opt.scan_reset()
	_Opt.sys_reset()
	Unit.tgt_reset()
	_sn0 = GameManager.army.snooze_wake_report()
	_nav0 = [_Opt.nav_calls, GameManager.nav_routes_built, GameManager.nav_routes_failed, GameManager.nav_miss_key, GameManager.nav_miss_reuse]
	_Opt.nav_calls = 0
	_Opt.nav_usec = 0
	GameManager.nav_worst_usec = 0
	GameManager.nav_req_class.clear()
	_gc0 = [GameManager.army.gc_allocated(), GameManager.army.gc_count(0), GameManager.army.gc_count(1), GameManager.army.gc_count(2)]
	_obj0 = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	_node0 = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_orph0 = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_tm0 = GameManager.tm_events.size()
	_unst0 = Unit.unstuck_total
	_giveup0 = Unit.unstuck_giveups
	var m_next: int = _last_min + 1
	_prof_on = (m_next > 0 and m_next % PROF_EVERY == 0)
	_Opt.profile_physics = _prof_on
	_Opt.prof_reset()

func _physics_process(_d: float) -> void:
	if main == null or _done:
		return
	var now: int = Time.get_ticks_usec()
	if _wall_prev > 0:
		_walls.append(float(now - _wall_prev) * 0.001)
	_wall_prev = now
	_m_frames += 1
	if _m_frames % 120 == 0:
		_scatter_sample()
		if FORD:
			_ford_sample()
	if RED and _m_frames % RL_EVERY == 0:
		_red_sample()

## ── ОДИНОЧКИ КРАСНОГО (ТЗ 14.11.2026, повтор узла 2 «ветрянка») ──────────
## Аргумент red=1. Раз в RL_EVERY физкадров: КАЖДЫЙ живой красный боец (не
## рабочий, не в гарнизоне), у которого НИ ОДНОГО красного в RL_MATE_M, —
## «прыщ». Категория по отряду (без отряда / остаток 1-3 / оторван от отряда
## ≥ 4), состояние, и ИСТОЧНИК ПОСЛЕДНЕГО ПРИКАЗА (Unit.dbg_src — цепочка
## вызывающих command_move/command_attack). Гибель одиночки — по пропаже
## между выборками; копится «как погиб» и сколько он был один.
const RL_EVERY := 60
const RL_MATE_M := 5.0
var RED := false
## save=<путь> — поднять слепок партии (то же зерно — та же карта), без бота игрока
var SAVE := ""
var _min0 := -1
var _rl_now: Dictionary = {}     # uid → [один?, ключ, мс начала одиночества]
var _rl_first: Dictionary = {}   # uid → мс начала одиночества
var _rl_hist: Dictionary = {}    # ключ → выборок
var _rl_dead: Dictionary = {}    # ключ → гибелей в одиночку
var _rl_dur: Dictionary = {}     # ведро длительности → гибелей
var _rl_dead_tot := 0
var _rl_dead_grp := 0
var _rl_samples := 0
var _rl_units := 0
var _rl_alone := 0
var _rl_new_alone := 0           # родился/появился сразу одиночкой
var _rl_agg_hist: Dictionary = {}
var _rl_agg_dead: Dictionary = {}
var _rl_pos: Dictionary = {}     # uid → [x, z, ближайший свой м, отн. удаление от медианы, sid, src, рыхлый]
var _rl_dnear: Dictionary = {}   # ведро ближайшего своего у погибших
var _rl_dfar: Dictionary = {}    # ведро удаления от медианы отряда (в нормах)
var _rl_dsrc: Dictionary = {}    # источник приказа у погибших «вдали от отряда» (> 2 норм)
var _rl_dretr := 0               # погибло в режиме отхода (в замок)
var _rl_dloose := 0              # погибло в рыхлом отряде (p80 > 2.5 нормы)
var _rl_loose: Dictionary = {}   # роль|состояние|род|источник → выборок бойцов рыхлого отряда дальше 2 норм
var _rl_loose_agg: Dictionary = {}
var _rl_loose_n := 0

func _rl_src(u: Unit) -> String:
	var s: String = u.dbg_src
	if s == "":
		return "нет_приказа"
	var p: PackedStringArray = s.split("<")
	var out: PackedStringArray = PackedStringArray()
	for i in range(mini(p.size(), 4)):
		out.append(p[i])
	return "<".join(out)

func _red_sample() -> void:
	_rl_samples += 1
	var now: int = Unit.game_ms()
	var units: Array = []
	var grid: Dictionary = {}
	for n in get_tree().get_nodes_in_group(Constants.unit_group(E)):
		if not is_instance_valid(n) or not (n is Unit):
			continue
		var u := n as Unit
		if u.is_dead() or u.garrisoned or u is Worker:
			continue
		units.append(u)
		var p: Vector3 = u.global_position
		var c := Vector2i(floori(p.x / RL_MATE_M), floori(p.z / RL_MATE_M))
		if not grid.has(c):
			grid[c] = []
		(grid[c] as Array).append(u)
	var seen: Dictionary = {}
	var sqc: Dictionary = {}   # sid → [cx, cz, норма, рыхлый]
	for sid0 in GameManager.squads:
		var sqd: Dictionary = GameManager.squads[sid0]
		if int(sqd.get("faction", -1)) != E:
			continue
		var xs: Array = []
		var zs: Array = []
		for m in sqd.get("members", []):
			if is_instance_valid(m) and m is Unit and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				xs.append((m as Unit).global_position.x)
				zs.append((m as Unit).global_position.z)
		if xs.is_empty():
			continue
		xs.sort(); zs.sort()
		var cx0: float = float(xs[xs.size() / 2])
		var cz0: float = float(zs[zs.size() / 2])
		var ds0: Array = []
		for i in range(xs.size()):
			pass
		for m in sqd.get("members", []):
			if is_instance_valid(m) and m is Unit and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				var gp0: Vector3 = (m as Unit).global_position
				ds0.append(Vector2(gp0.x - cx0, gp0.z - cz0).length())
		ds0.sort()
		var nrm: float = maxf(sqrt(float(xs.size())) * 1.1 * 0.75, 2.0)
		var p80: float = float(ds0[int(float(ds0.size() - 1) * 0.8)])
		sqc[int(sid0)] = [cx0, cz0, nrm, p80 > nrm * 2.5]
	var rolemap: Dictionary = {}
	var eai = main.enemy_ai
	if eai != null and is_instance_valid(eai):
		for g in eai.squads:
			for m in (g as Dictionary).get("members", []):
				if is_instance_valid(m) and m is Unit:
					rolemap[(m as Unit).squad_id] = String((g as Dictionary).get("role", "?"))
	for u0 in units:
		var u: Unit = u0
		var uid: int = u.get_instance_id()
		seen[uid] = true
		_rl_units += 1
		# ближайший свой (любой красный) в 3×3 клетках по 5 м
		var pp: Vector3 = u.global_position
		var cc := Vector2i(floori(pp.x / RL_MATE_M), floori(pp.z / RL_MATE_M))
		var best: float = 99.0
		for ddx in range(-1, 2):
			for ddz in range(-1, 2):
				var cl: Variant = grid.get(cc + Vector2i(ddx, ddz))
				if cl == null:
					continue
				for w0 in cl:
					if w0 == u0:
						continue
					var qq: Vector3 = (w0 as Unit).global_position
					best = minf(best, Vector2(qq.x - pp.x, qq.z - pp.z).length())
		var rel: float = 0.0
		var loose := false
		var sc: Variant = sqc.get(u.squad_id)
		if sc != null:
			rel = Vector2(pp.x - float(sc[0]), pp.z - float(sc[1])).length() / float(sc[2])
			loose = bool(sc[3])
		_rl_pos[uid] = [best, rel, loose, _rl_src(u), u.stat_id, u.retreating]
		if loose and rel >= 2.0:
			_rl_loose_n += 1
			var st2 := "покой"
			if u.is_panicked(): st2 = "паника"
			elif u.retreating: st2 = "отход"
			elif u.state == Unit.State.ATTACKING:
				var tt = u.attack_target
				var tdd := 99.0
				if tt != null and is_instance_valid(tt):
					tdd = pp.distance_to((tt as Node3D).global_position)
				st2 = ("атака<3" if tdd < 3.0 else ("атака<10" if tdd < 10.0 else "атака≥10")) + ("_пр" if u._attack_is_forced else "_агро")
			elif u.state == Unit.State.MOVING: st2 = "ход"
			var lk := "%s|%s|%s|%s" % [String(rolemap.get(u.squad_id, "без_группы_ИИ")), st2, u.stat_id, _rl_src(u)]
			_rl_loose[lk] = int(_rl_loose.get(lk, 0)) + 1
			_rl_loose_agg[lk] = int(_rl_loose_agg.get(lk, 0)) + 1
		var p: Vector3 = u.global_position
		var c := Vector2i(floori(p.x / RL_MATE_M), floori(p.z / RL_MATE_M))
		var mate := false
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var cell: Variant = grid.get(c + Vector2i(dx, dz))
				if cell == null:
					continue
				for v0 in cell:
					if v0 == u0:
						continue
					var q: Vector3 = (v0 as Unit).global_position
					if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < RL_MATE_M * RL_MATE_M:
						mate = true
						break
				if mate: break
			if mate: break
		if mate:
			_rl_first.erase(uid)
			_rl_now[uid] = [false, "", 0]
			continue
		_rl_alone += 1
		var sid: int = u.squad_id
		var sq: Variant = GameManager.squads.get(sid) if sid > 0 else null
		var cat := "без_отряда"
		if sq != null:
			var live := 0
			for m in (sq as Dictionary).get("members", []):
				if is_instance_valid(m) and m is Unit and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
					live += 1
			cat = "остаток_%d" % live if live <= 3 else "оторван"
			if bool((sq as Dictionary).get("heal_queue", false)): cat += "+лаз"
			if bool((sq as Dictionary).get("to_castle", false)): cat += "+в_замок"
		var st := "покой"
		if u.is_panicked(): st = "паника"
		elif u.retreating: st = "отход"
		elif u.state == Unit.State.ATTACKING: st = "атака" + ("_пр" if u._attack_is_forced else "_агро")
		elif u.state == Unit.State.MOVING: st = "ход"
		var key := "%s|%s|%s|%s" % [cat, st, u.stat_id, _rl_src(u)]
		_rl_hist[key] = int(_rl_hist.get(key, 0)) + 1
		if not _rl_first.has(uid):
			_rl_first[uid] = now
			if not _rl_now.has(uid):
				_rl_new_alone += 1
		_rl_now[uid] = [true, key, int(_rl_first[uid])]
	# Пропавшие между выборками: погибли?
	for uid in _rl_now.keys():
		if seen.has(uid):
			continue
		var rec: Array = _rl_now[uid]
		_rl_now.erase(uid)
		_rl_first.erase(uid)
		var o: Object = instance_from_id(int(uid))
		var died: bool = o == null or not is_instance_valid(o) or ((o is Unit) and (o as Unit).is_dead())
		if not died:
			continue
		_rl_dead_tot += 1
		var ps: Variant = _rl_pos.get(uid)
		if ps != null:
			var nb: float = float(ps[0])
			var bk: String = "<1.5" if nb < 1.5 else ("<3" if nb < 3.0 else ("<5" if nb < 5.0 else ("<8" if nb < 8.0 else "≥8")))
			_rl_dnear[bk] = int(_rl_dnear.get(bk, 0)) + 1
			var rl: float = float(ps[1])
			var fk: String = "<1н" if rl < 1.0 else ("<2н" if rl < 2.0 else ("<4н" if rl < 4.0 else "≥4н"))
			_rl_dfar[fk] = int(_rl_dfar.get(fk, 0)) + 1
			if rl >= 2.0:
				var sk: String = "%s|%s" % [String(ps[4]), String(ps[3])]
				_rl_dsrc[sk] = int(_rl_dsrc.get(sk, 0)) + 1
			if bool(ps[2]):
				_rl_dloose += 1
			if ps.size() > 5 and bool(ps[5]):
				_rl_dretr += 1
		_rl_pos.erase(uid)
		if bool(rec[0]):
			var k: String = String(rec[1])
			_rl_dead[k] = int(_rl_dead.get(k, 0)) + 1
			var dur: float = float(now - int(rec[2])) / 1000.0
			var b: String = "<5с" if dur < 5.0 else ("<20с" if dur < 20.0 else ("<60с" if dur < 60.0 else "≥60с"))
			_rl_dur[b] = int(_rl_dur.get(b, 0)) + 1
		else:
			_rl_dead_grp += 1

func _rl_print(h: Dictionary, title: String, top: int) -> void:
	var rows: Array = []
	for k in h:
		rows.append([String(k), int(h[k])])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var line := "    %s:" % title
	for i in range(mini(rows.size(), top)):
		line += "\n      %5d  %s" % [int(rows[i][1]), String(rows[i][0])]
	print(line)

func _red_report(final: bool) -> void:
	if not RED:
		return
	var h: Dictionary = _rl_agg_hist if final else _rl_hist
	var d: Dictionary = _rl_agg_dead if final else _rl_dead
	if not final:
		for k in _rl_hist: _rl_agg_hist[k] = int(_rl_agg_hist.get(k, 0)) + int(_rl_hist[k])
		for k in _rl_dead: _rl_agg_dead[k] = int(_rl_agg_dead.get(k, 0)) + int(_rl_dead[k])
	var dead_alone := 0
	for k in d: dead_alone += int(d[k])
	print("  ОДИНОЧКИ КРАСНОГО%s: выборок %d, боец-выборок %d, одиночек %d (%.2f %%), впервые одиночкой %d; погибло %d — в одиночку %d, в группе %d; длительность одиночества у погибших %s" % [
		" ЗА ПАРТИЮ" if final else "", _rl_samples, _rl_units, _rl_alone, 100.0 * float(_rl_alone) / float(maxi(_rl_units, 1)),
		_rl_new_alone, _rl_dead_tot, dead_alone, _rl_dead_grp, str(_rl_dur)])
	_rl_print(h, "одиночки: категория|состояние|род|источник приказа (выборки)", 14 if final else 6)
	_rl_print(d, "ПОГИБЛИ В ОДИНОЧКУ: категория|состояние|род|источник", 14 if final else 6)
	print("    РЫХЛЫЕ: бойцов дальше 2 норм в рыхлых отрядах — %d выборок" % _rl_loose_n)
	_rl_print(_rl_loose_agg if final else _rl_loose, "кто разлетается: роль группы ИИ|состояние|род|источник приказа", 16 if final else 8)
	if not final:
		_rl_loose.clear()
	if true:
		print("    ГИБЕЛЬ: ближайший свой (м) %s; удаление от медианы отряда (нормы) %s; в рыхлом отряде %d; В ОТХОДЕ %d; разворотов отходящих %d" % [str(_rl_dnear), str(_rl_dfar), _rl_dloose, _rl_dretr, int(main.enemy_ai.get("retreat_turns")) if main != null and main.get("enemy_ai") != null and main.enemy_ai.get("retreat_turns") != null else -1])
		_rl_print(_rl_dsrc, "ПОГИБЛИ ДАЛЬШЕ 2 НОРМ ОТ ОТРЯДА: род|источник приказа", 14 if final else 5)
	if not final:
		_rl_hist.clear()
		_rl_dead.clear()

## ── РАССЕЯНИЕ ОТРЯДОВ (ТЗ 14.11.2026, п. 5 «ветрянка» красного) ──────────
## Раз в 120 физкадров: бойцы отрядов (≥ 4 живых) дальше SCAT_FAR_M от медианы
## отряда И без однополчанина в SCAT_MATE_M — «одиночки». Копится по сторонам
## и по причинам (паника/отход/атака: цель дальше 6 м/атака рядом/ход/покой),
## печатается в минутном срезе строкой «РАССЕЯНИЕ».
const SCAT_FAR_M := 12.0
const SCAT_MATE_M := 5.0
var _scat: Dictionary = {}      # "фракция|причина" → счёт
var _scat_tot: Dictionary = {}  # фракция → бойцов в выборках
var _scat_samples := 0
var _scat_agg: Dictionary = {}
var _scat_agg_tot: Dictionary = {}

func _scatter_sample() -> void:
	_scat_samples += 1
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var fac: int = int(sq.get("faction", -1))
		var live: Array = []
		for m in sq.get("members", []):
			if is_instance_valid(m) and m is Unit and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				live.append(m)
		if live.size() < 4:
			continue
		var xs: Array = []
		var zs: Array = []
		for u in live:
			xs.append((u as Unit).global_position.x)
			zs.append((u as Unit).global_position.z)
		xs.sort()
		zs.sort()
		var cx: float = float(xs[xs.size() / 2])
		var cz: float = float(zs[zs.size() / 2])
		_scat_tot[fac] = int(_scat_tot.get(fac, 0)) + live.size()
		# ── ФОРМА ОТРЯДА: размер, разметка, разлёт против нормы ──
		var szk: String = "мал" if live.size() <= 8 else ("сред" if live.size() <= 20 else "полн")
		_form_add(fac, "отр_" + szk, 1)
		var slots: Array = sq.get("slots", [])
		if slots.is_empty():
			_form_add(fac, "бойцов_без_разметки", live.size())
		_form_add(fac, "бойцов", live.size())
		var ds: Array = []
		for u in live:
			var gp: Vector3 = (u as Unit).global_position
			ds.append(Vector2(gp.x - cx, gp.z - cz).length())
		ds.sort()
		var p80: float = float(ds[int(float(ds.size() - 1) * 0.8)])
		# Норма — радиус квадрата из n бойцов с шагом 1.1 м
		var norm: float = maxf(sqrt(float(live.size())) * 1.1 * 0.75, 2.0)
		if p80 > norm * 2.5:
			_form_add(fac, "отр_рыхлых", 1)
			_form_add(fac, "бойцов_в_рыхлых", live.size())
		for u in live:
			if (u as Unit).state == Unit.State.ATTACKING:
				_form_add(fac, "в_атаке", 1)
		for u0 in live:
			var u: Unit = u0
			var p: Vector3 = u.global_position
			if (p.x - cx) * (p.x - cx) + (p.z - cz) * (p.z - cz) < SCAT_FAR_M * SCAT_FAR_M:
				continue
			var mate := false
			for v0 in live:
				if v0 == u0:
					continue
				var q: Vector3 = (v0 as Unit).global_position
				if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < SCAT_MATE_M * SCAT_MATE_M:
					mate = true
					break
			if mate:
				continue
			var why := "покой"
			if u.is_panicked():
				why = "паника"
			elif u.retreating:
				why = "отход"
			elif u.state == Unit.State.ATTACKING:
				var t = u.attack_target
				var td := 0.0
				if t != null and is_instance_valid(t):
					td = p.distance_to((t as Node3D).global_position)
				why = ("атака_далеко" if td > 6.0 else "атака_рядом") + ("_пр" if u._attack_is_forced else "_агро")
			elif u.state == Unit.State.MOVING:
				var md: float = Vector2(u.move_target.x - cx, u.move_target.z - cz).length()
				why = "ход_к_своим" if md < SCAT_FAR_M else "ход_прочь"
			var k := "%d|%s" % [fac, why]
			_scat[k] = int(_scat.get(k, 0)) + 1

var _form: Dictionary = {}
var _form_agg: Dictionary = {}
func _form_add(fac: int, k: String, n: int) -> void:
	var key := "%d|%s" % [fac, k]
	_form[key] = int(_form.get(key, 0)) + n
	_form_agg[key] = int(_form_agg.get(key, 0)) + n

func _form_line(d: Dictionary, fac: int) -> String:
	var keys: Array = d.keys()
	keys.sort()
	var s := ""
	for k in keys:
		if String(k).begins_with("%d|" % fac):
			s += " %s %d," % [String(k).substr(2), int(d[k])]
	return s

func _scatter_report() -> void:
	for fac0 in [F, E, G]:
		print("    ФОРМА стороны %d:%s" % [fac0, _form_line(_form, fac0)])
	_form.clear()
	var line := "  РАССЕЯНИЕ (выборок %d, одиночки > %.0f м от медианы без соседа %.0f м):" % [_scat_samples, SCAT_FAR_M, SCAT_MATE_M]
	for fac in [F, E, G]:
		var tot: int = int(_scat_tot.get(fac, 0))
		var n := 0
		var parts := ""
		var keys: Array = _scat.keys()
		keys.sort()
		for k in keys:
			if String(k).begins_with("%d|" % fac):
				n += int(_scat[k])
				parts += " %s %d," % [String(k).substr(2), int(_scat[k])]
				_scat_agg[k] = int(_scat_agg.get(k, 0)) + int(_scat[k])
		_scat_agg_tot[fac] = int(_scat_agg_tot.get(fac, 0)) + tot
		line += "\n    сторона %d: %d из %d (%.1f %%) —%s" % [fac, n, tot, 100.0 * float(n) / float(maxi(tot, 1)), parts]
	print(line)
	_scat.clear()
	_scat_tot.clear()
	_scat_samples = 0

func _scatter_final() -> void:
	for fac0 in [F, E, G]:
		print("  ФОРМА ЗА ПАРТИЮ стороны %d:%s" % [fac0, _form_line(_form_agg, fac0)])
	var line := "  РАССЕЯНИЕ ЗА ПАРТИЮ:"
	for fac in [F, E, G]:
		var tot: int = int(_scat_agg_tot.get(fac, 0))
		var n := 0
		var parts := ""
		var keys: Array = _scat_agg.keys()
		keys.sort()
		for k in keys:
			if String(k).begins_with("%d|" % fac):
				n += int(_scat_agg[k])
				parts += " %s %d," % [String(k).substr(2), int(_scat_agg[k])]
		line += "\n    сторона %d: %d из %d (%.2f %%) —%s" % [fac, n, tot, 100.0 * float(n) / float(maxi(tot, 1)), parts]
	print(line)

func _process(_d: float) -> void:
	if main == null or _done:
		return
	var ph: int = int(main._phase)
	if ph == main.Phase.VICTORY or ph == main.Phase.DEFEAT:
		print("  конец партии на %.0f с (фаза %d)" % [float(main._match_clock), ph])
		_minute_report(_last_min + 1, true)
		_finish(false)
		return
	var clock: float = float(main._match_clock)
	var m: int = int(clock / 60.0)
	if _min0 < 0:
		_min0 = m
	if m != _last_min:
		if _last_min >= 0:
			_minute_report(m, false)
			if FORD:
				_ford_minute(m)
		_last_min = m
		_minute_start()
		if m - _min0 >= int(MINUTES):
			_finish(true)
			return
		if SAVE == "":
			_bot_minute(m)

func _pct(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var s: Array = Array(a)
	s.sort()
	return float(s[int(float(s.size() - 1) * q)])

func _count_fac(fac: int) -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			n += 1
	return n

func _squads_fac(fac: int) -> int:
	var n := 0
	for key in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[key]
		if int(sq.get("faction", -1)) == fac and _members(int(key)).size() > 0:
			n += 1
	return n

func _unit_desc(uid: int) -> String:
	var o: Object = instance_from_id(uid)
	if o == null or not is_instance_valid(o) or not (o is Unit):
		return "(погиб/снят)"
	var u := o as Unit
	var t: Variant = u.attack_target
	var ts := "нет"
	if t != null and is_instance_valid(t):
		ts = ("%s/%d" % [(t as Unit).stat_id, (t as Unit).faction]) if t is Unit else (t as Node).get_class()
	var p: Vector3 = u.global_position
	return "%s/%d отряд %d сост %d (%.0f, %.0f) цель %s %s%s%s%s" % [u.stat_id, u.faction, u.squad_id, int(u.state), p.x, p.z, ts,
		"дрёма " if u._atk_snooze else "", "отход " if u.retreating else "", "паника " if u._panicked else "",
		"AM " if (u.squad_id > 0 and cmd.is_attack_moving(u.squad_id)) else ""]

func _minute_report(m: int, final: bool) -> void:
	var fr: int = maxi(_m_frames, 1)
	var secs: float = float(fr) / 60.0
	var wall_s: float = float(Time.get_ticks_usec() - _m_t0_usec) / 1.0e6
	_agg_minutes += 1
	var gai = main.goblin_ai
	var gph: String = String(gai.phase) if gai != null and is_instance_valid(gai) else "?"
	var bank: String = "%.0f/%.0f/%.0f/%.0f" % [ResourceManager.get_amount(F, Constants.RESOURCE_WOOD), ResourceManager.get_amount(F, Constants.RESOURCE_GOLD),
		ResourceManager.get_amount(F, Constants.RESOURCE_FOOD), ResourceManager.get_amount(F, Constants.RESOURCE_STONE)]
	print("\n══════ МИНУТА %d%s (физкадров %d, стена %.0f с, перемирие %s, орда «%s») ══════" % [
		m, " (конец)" if final else "", fr, wall_s, str(GameManager.truce_active()), gph])
	print("  бойцов: игрок %d (отр %d) / красный %d (отр %d) / орда %d (отр %d); тикают %d из %d; казна игрока %s" % [
		_count_fac(F), _squads_fac(F), _count_fac(E), _squads_fac(E), _count_fac(G), _squads_fac(G),
		GameManager.active_units(), GameManager._live_units.size(), bank])
	_scatter_report()
	_red_report(false)
	print("  физтик %.2f мс, кадр логики %.2f мс; физкадр стены p50 %.1f / p95 %.1f / худший %.1f мс; шардов %d" % [
		_Opt.tick_ms(), _Opt.vis_ms(), _pct(_walls, 0.5), _pct(_walls, 0.95), _pct(_walls, 1.0), _Opt.shards_for(GameManager.active_units())])
	# ── ПРИКАЗЫ ──
	var cr: Array = _Opt.cmd_report()
	var cl := "  ПРИКАЗЫ %d (%.1f/с):" % [_Opt.cmd_total, float(_Opt.cmd_total) / secs]
	for i in range(mini(cr.size(), 8)):
		var r: Array = cr[i]
		cl += "  %s|%s|st%d %d;" % [String(r[0]), String(r[1]), int(r[2]), int(r[3])]
		var ak: String = "%s|%s" % [String(r[0]), String(r[1])]
		_agg_cmd[ak] = int(_agg_cmd.get(ak, 0)) + int(r[3])
	print(cl)
	var sr: Array = _Opt.cmd_sid_report()
	var hot := ""
	for i in range(mini(sr.size(), 6)):
		var r: Array = sr[i]
		if int(r[2]) >= 60:
			hot += "  %s|отряд %d (%s/%d) %d;" % [String(r[0]), int(r[1]), GameManager.squad_type(int(r[1])),
				int((GameManager.squads.get(int(r[1]), {}) as Dictionary).get("faction", -1)), int(r[2])]
	if hot != "":
		print("    !!! отряды, которых дёргают ≥ 1/с:" + hot)
	if not _Opt.cmd_shift.is_empty() or not _Opt.cmd_flip.is_empty():
		print("    переносы точки > 3 м: %s; возвраты A→B→A: %s" % [str(_Opt.cmd_shift), str(_Opt.cmd_flip)])
	var stks: Dictionary = _Opt.cmd_stacks
	if not stks.is_empty():
		var sk: Array = stks.keys()
		sk.sort_custom(func(x, y): return int(stks[x]) > int(stks[y]))
		print("  ЦЕПОЧКИ (×7) безымянных приказов и сбросов цели:")
		for i in range(mini(sk.size(), 8)):
			print("    ×%-5d %s" % [int(stks[sk[i]]) * 7, String(sk[i])])
		for k in sk:
			_agg_stacks[k] = int(_agg_stacks.get(k, 0)) + int(stks[k]) * 7
	# ── СМЕНЫ ЦЕЛИ ──
	print("  СМЕНЫ ЦЕЛИ: взял %d, сменил %d, бросил %d, качнулся назад <3 с %d (%.1f/с)" % [
		Unit.tgt_sets, Unit.tgt_switches, Unit.tgt_drops, Unit.tgt_flipflops, float(Unit.tgt_switches + Unit.tgt_drops) / secs])
	var tc: Dictionary = Unit.tgt_by_class
	var tk: Array = tc.keys()
	tk.sort_custom(func(x, y): return int((tc[x] as PackedInt32Array)[1]) + int((tc[x] as PackedInt32Array)[2]) > int((tc[y] as PackedInt32Array)[1]) + int((tc[y] as PackedInt32Array)[2]))
	var tl := ""
	for k in tk:
		var r: PackedInt32Array = tc[k]
		tl += "  %s взял %d сменил %d бросил %d кач %d;" % [String(k), r[0], r[1], r[2], r[3]]
		_agg_churn_cls[k] = int(_agg_churn_cls.get(k, 0)) + r[1] + r[2]
	if tl != "":
		print("   " + tl)
	var bu: Dictionary = Unit.tgt_by_unit
	if not bu.is_empty():
		var uk: Array = bu.keys()
		uk.sort_custom(func(x, y): return int(bu[x]) > int(bu[y]))
		var shown := 0
		for i in range(mini(uk.size(), 5)):
			var n: int = int(bu[uk[i]])
			if n < 12:
				break
			if shown == 0:
				print("    !!! качаются поимённо (смен+сбросов за минуту ≥ 12):")
			print("      ×%-4d %s" % [n, _unit_desc(int(uk[i]))])
			_worst_units.append([n, "мин %d: %s" % [m, _unit_desc(int(uk[i]))]])
			shown += 1
	# ── ДРЁМА ──
	var sn1: PackedInt32Array = GameManager.army.snooze_wake_report()
	var sn: Array = [sn1[0] - _sn0[0], sn1[1] - _sn0[1], sn1[2] - _sn0[2]]
	for i in range(3):
		_agg_snooze[i] += int(sn[i])
	print("  ДРЁМА: пробуждений %d (%.1f/с): срок %d, цель потеряна %d, за досягаемостью %d%s" % [
		int(sn[0]) + int(sn[1]) + int(sn[2]), float(int(sn[0]) + int(sn[1]) + int(sn[2])) / secs, int(sn[0]), int(sn[1]), int(sn[2]),
		"   !!! «цель потеряна» чаще срока" if int(sn[1]) > int(sn[0]) * 2 + 50 else ""])
	# ── СКАНЫ ──
	var sc: Array = _Opt.scan_report()
	var sl := "  СКАНЫ сетки %d (%.0f/с):" % [_Opt.scan_calls, float(_Opt.scan_calls) / secs]
	for i in range(mini(sc.size(), 8)):
		sl += "  %s %d;" % [String(sc[i][0]), int(sc[i][1])]
		_agg_scan[String(sc[i][0])] = int(_agg_scan.get(String(sc[i][0]), 0)) + int(sc[i][1])
	print(sl)
	# ── НАВИГАЦИЯ ──
	var navc: int = _Opt.nav_calls
	var navb: int = GameManager.nav_routes_built - int(_nav0[1])
	var navf: int = GameManager.nav_routes_failed - int(_nav0[2])
	var mk: int = GameManager.nav_miss_key - int(_nav0[3])
	var mr: int = GameManager.nav_miss_reuse - int(_nav0[4])
	_agg_nav[0] += navc; _agg_nav[1] += navb; _agg_nav[2] += navf; _agg_nav[3] = maxi(_agg_nav[3], GameManager.nav_worst_usec)
	print("  НАВИГАЦИЯ: NavPath %d (%.2f мс/кадр), построено %d, провалено %d, мимо кэша: ячейка %d / концы %d, худший %.2f мс; кто: %s" % [
		navc, float(_Opt.nav_usec) / 1000.0 / float(fr), navb, navf, mk, mr, float(GameManager.nav_worst_usec) / 1000.0, str(GameManager.nav_req_class)])
	# ── СМЫКАНИЯ ──
	if not _Opt.cr_events.is_empty():
		var ck: Array = _Opt.cr_events.keys()
		ck.sort_custom(func(x, y): return int((_Opt.cr_events[x] as PackedInt32Array)[0]) > int((_Opt.cr_events[y] as PackedInt32Array)[0]))
		var rl := "  СМЫКАНИЯ: интервалы <2/<4/<8/<15/<30/≥30 с = %s;" % str(_Opt.cr_gaps)
		for i in range(mini(ck.size(), 4)):
			var v: PackedInt32Array = _Opt.cr_events[ck[i]]
			rl += "  %s ×%d (%d бойцов);" % [String(ck[i]), v[0], v[1]]
			_reform_agg[ck[i]] = int(_reform_agg.get(ck[i], 0)) + v[0]
		print(rl)
		var sk2: Array = _Opt.cr_sids.keys()
		sk2.sort_custom(func(x, y): return int(_Opt.cr_sids[x]) > int(_Opt.cr_sids[y]))
		var hot2 := ""
		for i in range(mini(sk2.size(), 4)):
			if int(_Opt.cr_sids[sk2[i]]) >= 10:
				hot2 += "  отряд %d (%s) ×%d;" % [int(sk2[i]), GameManager.squad_type(int(sk2[i])), int(_Opt.cr_sids[sk2[i]])]
		if hot2 != "":
			print("    !!! отряды, смыкающиеся ≥ 10 раз в минуту:" + hot2)
	# ── ПОДСИСТЕМЫ ──
	var srows: Array = _Opt.sys_report()
	var pl := "  ПОДСИСТЕМЫ (мс/кадр, вызовов/кадр, худший мс):"
	var every := ""
	for i in range(srows.size()):
		var r: Array = srows[i]
		var calls_pf: float = float(r[3]) / float(fr)
		var ms_pf: float = float(r[1]) / 1000.0 / float(fr)
		_agg_sys_calls[String(r[0])] = float(_agg_sys_calls.get(String(r[0]), 0.0)) + calls_pf
		_agg_sys_us[String(r[0])] = int(_agg_sys_us.get(String(r[0]), 0)) + int(r[1])
		if i < 10:
			pl += "  %s %.2f/%.1f/%.1f;" % [String(r[0]), ms_pf, calls_pf, float(r[2]) / 1000.0]
		# Ветки, у которых по смыслу есть дроссель (ИИ, туман, HUD, выделение)
		if calls_pf > 1.5 and not String(r[0]) in ["gm_process", "gm_physics", "main", "fog_core", "fog_upload", "cm_pre", "cm_land", "cm_route", "cm_tail", "br_ford", "br_nav", "br_spread", "audio", "bld_base", "bld_garrison", "bld_roof"]:
			every += "  %s %.1f/кадр;" % [String(r[0]), calls_pf]
	print(pl)
	if every != "":
		print("    !!! чаще раза в кадр:" + every)
	# ── GC / ОБЪЕКТЫ ──
	var gkb: float = float(GameManager.army.gc_allocated() - int(_gc0[0])) / 1024.0 / float(fr)
	print("  GC/ОБЪЕКТЫ: C# %.1f КБ/кадр, сборок gen0/1/2 %d/%d/%d; объектов %+d, узлов %+d, сирот %+d (всего узлов %d)" % [
		gkb, GameManager.army.gc_count(0) - int(_gc0[1]), GameManager.army.gc_count(1) - int(_gc0[2]), GameManager.army.gc_count(2) - int(_gc0[3]),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)) - _obj0, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - _node0,
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - _orph0, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	# ── СОБЫТИЯ ──
	var ev: Dictionary = {}
	var evs: Array = GameManager.tm_events
	for i in range(mini(_tm0, evs.size()), evs.size()):
		var kind: String = String((evs[i] as Array)[1])
		ev[kind] = int(ev.get(kind, 0)) + 1
		_agg_events[kind] = int(_agg_events.get(kind, 0)) + 1
	print("  СОБЫТИЯ: %s; вызволений %d, отказов от цели %d" % [str(ev), Unit.unstuck_total - _unst0, Unit.unstuck_giveups - _giveup0])
	var dp: Dictionary = Unit.death_pairs
	if not dp.is_empty():
		var dk: Array = dp.keys()
		dk.sort_custom(func(x, y): return int(dp[x]) > int(dp[y]))
		var dl := ""
		var tot := 0
		for k in dk:
			tot += int(dp[k])
		for i in range(mini(dk.size(), 6)):
			dl += "%s ×%d; " % [String(dk[i]), int(dp[dk[i]])]
		print("  ГИБЕЛИ %d: %s" % [tot, dl])
	# ── ПРОФИЛЬ ──
	if _prof_on:
		var pr: Array = _Opt.prof_report()
		print("  ПРОФИЛЬ веток тика (мс/кадр, вызовов/кадр, мкс/вызов, худший мкс) — только ранжирование:")
		var line := "   "
		for i in range(mini(pr.size(), 16)):
			var r: Array = pr[i]
			line += " %s %.2f/%.0f/%.1f/%d;" % [String(r[0]), float(r[1]) / 1000.0 / float(fr), float(r[2]) / float(fr), float(r[3]), int(r[4])]
			if i % 4 == 3:
				print(line)
				line = "   "
		if line != "   ":
			print(line)
		_Opt.profile_physics = false

func _summary() -> void:
	print("\n📋 **СВОДКА ЖИВОЙ ПАРТИИ (qa_live_audit/Probe, %d минут)**" % _agg_minutes)
	var sk: Array = _agg_stacks.keys()
	sk.sort_custom(func(x, y): return int(_agg_stacks[x]) > int(_agg_stacks[y]))
	print("  Цепочки безымянных приказов и сбросов цели за партию (×7):")
	for i in range(mini(sk.size(), 14)):
		print("    ×%-6d %s" % [int(_agg_stacks[sk[i]]), String(sk[i])])
	var ck: Array = _agg_cmd.keys()
	ck.sort_custom(func(x, y): return int(_agg_cmd[x]) > int(_agg_cmd[y]))
	var cl := "  Приказы по источникам за партию:"
	for i in range(mini(ck.size(), 10)):
		cl += "  %s %d;" % [String(ck[i]), int(_agg_cmd[ck[i]])]
	print(cl)
	var sck: Array = _agg_scan.keys()
	sck.sort_custom(func(x, y): return int(_agg_scan[x]) > int(_agg_scan[y]))
	var scl := "  Сканы сетки по местам за партию:"
	for i in range(mini(sck.size(), 10)):
		scl += "  %s %d;" % [String(sck[i]), int(_agg_scan[sck[i]])]
	print(scl)
	var chk: Array = _agg_churn_cls.keys()
	chk.sort_custom(func(x, y): return int(_agg_churn_cls[x]) > int(_agg_churn_cls[y]))
	var chl := "  Смены+сбросы цели по родам за партию:"
	for k in chk:
		chl += "  %s %d;" % [String(k), int(_agg_churn_cls[k])]
	print(chl)
	print("  Дрёма за партию: срок %d, цель потеряна %d, за досягаемостью %d" % [_agg_snooze[0], _agg_snooze[1], _agg_snooze[2]])
	print("  Навигация за партию: NavPath %d, построено %d, провалено %d, худший %.2f мс" % [_agg_nav[0], _agg_nav[1], _agg_nav[2], float(_agg_nav[3]) / 1000.0])
	var syk: Array = _agg_sys_calls.keys()
	syk.sort_custom(func(x, y): return float(_agg_sys_calls[x]) > float(_agg_sys_calls[y]))
	var syl := "  Подсистемы: вызовов/кадр (среднее по минутам) и мс всего:"
	for i in range(mini(syk.size(), 12)):
		syl += "  %s %.1f (%.0f мс);" % [String(syk[i]), float(_agg_sys_calls[syk[i]]) / float(maxi(_agg_minutes, 1)), float(_agg_sys_us[syk[i]]) / 1000.0]
	print(syl)
	var rk: Array = _reform_agg.keys()
	rk.sort_custom(func(x, y): return int(_reform_agg[x]) > int(_reform_agg[y]))
	var rl := "  Смыкания по вызывающим за партию:"
	for i in range(mini(rk.size(), 6)):
		rl += "  %s %d;" % [String(rk[i]), int(_reform_agg[rk[i]])]
	print(rl)
	print("  События за партию: %s" % str(_agg_events))
	_worst_units.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	if not _worst_units.is_empty():
		print("  Худшие «качели» поимённо за партию:")
		for i in range(mini(_worst_units.size(), 10)):
			print("    ×%-4d %s" % [int(_worst_units[i][0]), String(_worst_units[i][1])])

# ════════════════════════════════════════════════════════════════════
# РЕЖИМ «БРОД» (ТЗ 18.11.2026, письмо 11): ford=1 — бот полтора часа воюет за
# брод ([S] у брода, [A] через брод, ПКМ-замок, [F1]); раз в 2 игровые секунды
# сборщики: залипшие на ходу, «слепые» (стоят у врага), идущие мимо врага,
# молчащие башни, значки отрядов. Крепости игрока и красного чинятся раз в
# минуту — партия не кончается раньше срока. Код игры не трогается.
var FORD := false
var _fs: Dictionary = {}       # uid → [x, z, залип, слеп, мимо, фракция, род, выборка]
var _fs_n := 0
var _fe_agg: Dictionary = {}   # "вид|фракция|род|место" → [эпизодов, сумма с, макс с]
var _fe_top: Array = []        # [с, текст]
var _fe_min: Dictionary = {}   # вид → выборок бойцов за минуту
var _fm: Dictionary = {}       # sid → [вид, мс начала, x, z, фракция, род, гистограмма]
var _fm_agg: Dictionary = {}
var _fm_top: Array = []
var _fm_peak: Array = [0, 0, 0, 0]
var _ft: Dictionary = {}       # башня → [выстрелов, выборок молчания]
var _ft_agg: Dictionary = {}
const FS_SEC := 2.0
const FS_MIN_N := 3
const FAC_NAME := ["игрок", "красный", "орда"]
const MARK_NAME := ["", "паника «!»", "растерян «?»", "шок «!»"]

func _place_of(x: float, z: float) -> String:
	var dx: float = absf(x - float(main.river_x(z)))
	if dx < 16.0 and absf(z - float(main.FORD_Z)) < float(main.FORD_HALF) + 6.0:
		return "брод"
	if GameManager.is_water(x, z):
		return "вода"
	if dx < 10.0:
		return "берег"
	if not GameManager.army.nav_free(x, z):
		return "лес/стена"
	return "поле"

func _foe_near(u: Unit, p: Vector3, r: float) -> bool:
	for n in GameManager.unit_grid.query_radius(p, r):
		var e := n as Unit
		if e != null and is_instance_valid(e) and not e.is_dead() and e.faction != u.faction and not e.garrisoned:
			return true
	return false

func _ep_close(cat: String, n: int, r: Array) -> void:
	if n < FS_MIN_N:
		return
	var sec: float = float(n) * FS_SEC
	var pl: String = _place_of(float(r[0]), float(r[1]))
	var key: String = "%s|%s|%s|%s" % [cat, FAC_NAME[int(r[5])], String(r[6]), pl]
	var a: Variant = _fe_agg.get(key)
	if a == null:
		a = [0, 0.0, 0.0]
		_fe_agg[key] = a
	a[0] += 1
	a[1] += sec
	a[2] = maxf(float(a[2]), sec)
	if sec >= 20.0:
		_fe_top.append([sec, "%s %s/%s у (%.0f, %.0f) %s, конец на %.1f мин" % [cat, FAC_NAME[int(r[5])], String(r[6]),
			float(r[0]), float(r[1]), pl, float(main._match_clock) / 60.0]])
		if _fe_top.size() > 400:
			_fe_top.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
			_fe_top.resize(60)

func _ford_sample() -> void:
	_fs_n += 1
	# Крепости чинятся каждую выборку (первый прогон: красный снёс крепость игрока
	# между минутными починками — партия кончилась на 33-й минуте); найм и доход
	# бота — раз в 10 с, а не раз в минуту: армия игрока под стать красной
	_keep_castles()
	if _fs_n % 5 == 0:
		_bot_income()
		_bot_recruit()
	for fac in [F, E, G]:
		for n in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
			if n == null or not is_instance_valid(n):
				continue
			var u := n as Unit
			if u == null or u.is_dead() or u.garrisoned or u.stat_id == "worker":
				continue
			var p: Vector3 = u.global_position
			var id: int = u.get_instance_id()
			var rv: Variant = _fs.get(id)
			var r: Array
			if rv == null:
				r = [p.x, p.z, 0, 0, 0, fac, u.stat_id, _fs_n]
				_fs[id] = r
				continue
			r = rv
			var st: int = int(u.state)
			var free: bool = not u._panicked and not u.retreating
			var dx: float = p.x - float(r[0])
			var dz: float = p.z - float(r[1])
			# залип на ходу: идёт, а за 2 с сдвинулся меньше 0.5 м
			if st == 1 and dx * dx + dz * dz < 0.25:
				r[2] += 1
				_fe_min["залип"] = int(_fe_min.get("залип", 0)) + 1
			else:
				_ep_close("залип на ходу", int(r[2]), r)
				r[2] = 0
				r[0] = p.x
				r[1] = p.z
			# слепой: стоит в покое, а чужой рядом (стрелку — в 0.9 дальности)
			var rr: float = 5.0 if u.attack_range < 6.0 else u.attack_range * 0.9
			if st == 0 and free and _foe_near(u, p, rr):
				r[3] += 1
				_fe_min["слеп"] = int(_fe_min.get("слеп", 0)) + 1
			else:
				_ep_close("стоит у врага", int(r[3]), r)
				r[3] = 0
			# мимо: идёт без цели, чужой в 4 м
			if st == 1 and free and (u.attack_target == null or not is_instance_valid(u.attack_target)) and _foe_near(u, p, 4.0):
				r[4] += 1
				_fe_min["мимо"] = int(_fe_min.get("мимо", 0)) + 1
			else:
				_ep_close("идёт мимо врага", int(r[4]), r)
				r[4] = 0
			r[7] = _fs_n
	if _fs_n % 30 == 0:
		var gone: Array = []
		for id2 in _fs:
			if int((_fs[id2] as Array)[7]) != _fs_n:
				gone.append(id2)
		for id3 in gone:
			var r3: Array = _fs[id3]
			_ep_close("залип на ходу", int(r3[2]), r3)
			_ep_close("стоит у врага", int(r3[3]), r3)
			_ep_close("идёт мимо врага", int(r3[4]), r3)
			_fs.erase(id3)
	# значки отрядов (чтение полей отряда, без вызова логики значков)
	var now: int = Unit.game_ms()
	var cnt: Array = [0, 0, 0, 0]
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if (sq["members"] as Array).is_empty():
			continue
		var kind := 0
		if GameManager.squad_panicked(int(sid)):
			kind = 1
		elif sq.get("stuck_ms") != null:
			kind = 2
		elif sq.get("shock_ms") != null and now < int(sq.get("shock_until_ms", 0)):
			kind = 3
		cnt[kind] += 1
		var mv: Variant = _fm.get(sid)
		if mv != null and int((mv as Array)[0]) != kind:
			_mark_close(mv as Array, now)
			_fm.erase(sid)
			mv = null
		if kind != 0 and mv == null:
			var c: Vector2 = GameManager.squad_centre_xz(int(sid))
			var hist: Array = [0, 0, 0]
			for m in (sq["members"] as Array):
				if m != null and is_instance_valid(m) and int((m as Unit).state) <= 2:
					hist[int((m as Unit).state)] += 1
			_fm[sid] = [kind, now, c.x if c.is_finite() else 0.0, c.y if c.is_finite() else 0.0, int(sq["faction"]), String(sq["type"]), hist]
	for k in range(1, 4):
		_fm_peak[k] = maxi(int(_fm_peak[k]), int(cnt[k]))
	var dead: Array = []
	for sid2 in _fm:
		if not GameManager.squads.has(sid2):
			dead.append(sid2)
	for sid3 in dead:
		_mark_close(_fm[sid3] as Array, now)
		_fm.erase(sid3)
	# башни: гарнизон есть, чужой в 0.85 дальности, а выстрелов не прибавилось
	for fac2 in [F, E]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac2)):
			if b == null or not is_instance_valid(b) or not b.has_method("fire_range") or not b.has_method("has_garrison"):
				continue
			if (b as Building).is_dead() or not bool(b.call("has_garrison")):
				continue
			var bid: int = b.get_instance_id()
			var shots: int = int(b.get("shots_fired"))
			var tv: Variant = _ft.get(bid)
			var foe := false
			for n4 in GameManager.unit_grid.query_radius((b as Node3D).global_position, float(b.call("fire_range")) * 0.85):
				var e4 := n4 as Unit
				if e4 != null and is_instance_valid(e4) and not e4.is_dead() and e4.faction != fac2 and not e4.garrisoned:
					foe = true
					break
			if tv == null:
				_ft[bid] = [shots, 0]
			elif foe and shots == int((tv as Array)[0]):
				(tv as Array)[1] += 1
				if int((tv as Array)[1]) == 5:
					var tk: String = "%s у (%.0f, %.0f)" % [FAC_NAME[fac2], (b as Node3D).global_position.x, (b as Node3D).global_position.z]
					_ft_agg[tk] = int(_ft_agg.get(tk, 0)) + 1
			else:
				(tv as Array)[0] = shots
				(tv as Array)[1] = 0

func _mark_close(mv: Array, now: int) -> void:
	var sec: float = float(now - int(mv[1])) / 1000.0
	var key: String = "%s|%s|%s" % [MARK_NAME[int(mv[0])], FAC_NAME[int(mv[4])], String(mv[5])]
	var a: Variant = _fm_agg.get(key)
	if a == null:
		a = [0, 0.0, 0.0]
		_fm_agg[key] = a
	a[0] += 1
	a[1] += sec
	a[2] = maxf(float(a[2]), sec)
	if sec >= 15.0:
		_fm_top.append([sec, "%s %s/%s у (%.0f, %.0f) %s, покой/ход/бой на старте %s, конец на %.1f мин" % [MARK_NAME[int(mv[0])],
			FAC_NAME[int(mv[4])], String(mv[5]), float(mv[2]), float(mv[3]), _place_of(float(mv[2]), float(mv[3])), str(mv[6]),
			float(main._match_clock) / 60.0]])

func _ford_minute(m: int) -> void:
	print("  БРОД-АУДИТ мин %d: бойцо-выборок залип %d, стоит у врага %d, мимо врага %d | пик значков: паника %d, «?» %d, шок %d | бойцов игрок %d / красный %d / орда %d" % [m,
		int(_fe_min.get("залип", 0)), int(_fe_min.get("слеп", 0)), int(_fe_min.get("мимо", 0)),
		int(_fm_peak[1]), int(_fm_peak[2]), int(_fm_peak[3]), _count_fac(F), _count_fac(E), _count_fac(G)])
	_fe_min.clear()
	_fm_peak = [0, 0, 0, 0]

func _ford_print(title: String, d: Dictionary, top: int) -> void:
	print("  %s (эпизодов / сумма с / макс с):" % title)
	var ks: Array = d.keys()
	ks.sort_custom(func(x, y): return float((d[x] as Array)[1]) > float((d[y] as Array)[1]))
	for i in range(mini(ks.size(), top)):
		var a: Array = d[ks[i]]
		print("    %5d / %7.0f / %5.0f  %s" % [int(a[0]), float(a[1]), float(a[2]), String(ks[i])])

func _ford_summary() -> void:
	var now: int = Unit.game_ms()
	for id in _fs:
		var r: Array = _fs[id]
		_ep_close("залип на ходу", int(r[2]), r)
		_ep_close("стоит у врага", int(r[3]), r)
		_ep_close("идёт мимо врага", int(r[4]), r)
	for sid in _fm:
		_mark_close(_fm[sid] as Array, now)
	print("\n📋 **БРОД-АУДИТ: СВОДКА**")
	_ford_print("Эпизоды бойцов ≥ 6 с", _fe_agg, 60)
	_fe_top.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	print("  Самые долгие эпизоды бойцов:")
	for i in range(mini(_fe_top.size(), 40)):
		print("    %5.0f с  %s" % [float(_fe_top[i][0]), String(_fe_top[i][1])])
	_ford_print("Значки отрядов", _fm_agg, 40)
	_fm_top.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	print("  Самые долгие значки:")
	for i in range(mini(_fm_top.size(), 40)):
		print("    %5.0f с  %s" % [float(_fm_top[i][0]), String(_fm_top[i][1])])
	print("  Башни с гарнизоном, молчавшие ≥ 10 с при враге в 0.85 дальности (случаев): %s" % str(_ft_agg))

func _keep_castles() -> void:
	for fac in [F, E]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if b != null and is_instance_valid(b) and b.get_script() != null \
					and String(b.get_script().resource_path).ends_with("/Castle.gd") and not (b as Building).is_dead():
				(b as Building).current_health = (b as Building).max_health

func _bot_ford(m: int) -> void:
	_keep_castles()
	if m < 5:
		return
	var ph: int = (m - 5) % 12
	var fp: Vector3 = main.ford_point()
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	var sgn: float = 1.0 if base.x >= fp.x else -1.0
	var what := ""
	if ph == 0 and _castle != null and is_instance_valid(_castle) and not _castle.is_dead():
		var inside: Array = []
		for g in (_castle.get("garrison") as Array):
			inside.append(int((g as Dictionary)["sid"]))
		for sid in inside:
			_castle.call("release_garrison", sid)
		await pframes(10)
	var n: int = _select_army()
	if n == 0:
		return
	match ph:
		0:
			await _key(KEY_S)
			sm.order_at_world(_dry(fp + Vector3(sgn * 28.0, 0.0, 0.0)), false)
			what = "[S] у брода на своём берегу"
		2:
			await _key(KEY_C)
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(fp + Vector3(-sgn * 40.0, 0.0, 0.0)), true)
			what = "[A] через брод (+40 м за реку)"
		4, 9:
			var foe: Array = _nearest_foe_squad(fp)
			if not foe.is_empty():
				for s in _army_sids():
					for u in _members(s):
						(u as Unit).command_attack(foe[0], true)
				what = "ПКМ-атака на ближайший к броду отряд %s/%d (%d бойцов)" % [(foe[0] as Unit).stat_id, (foe[0] as Unit).faction, foe.size()]
		6:
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(fp + Vector3(-sgn * 45.0, 0.0, 10.0)), true)
			what = "[A] через брод со сдвигом (+45 м, z +10)"
		8:
			sm.set_attack_move_armed(true)
			sm.order_at_world(_dry(fp + Vector3(sgn * 22.0, 0.0, -8.0)), true)
			what = "[A] назад на свой берег"
		11:
			if ((m - 5) / 12) % 2 == 1:
				await _key(KEY_F1)
				what = "[F1] все в замок"
	if what != "":
		print("  бот-брод (мин %d, отрядов %d): %s" % [m, n, what])
