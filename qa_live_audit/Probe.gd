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
	call_deferred("_run")
	get_tree().create_timer(5400.0).timeout.connect(func():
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
	_summary()
	print("  ВЕРДИКТ L1 партия дожила до %.0f-й минуты: %s" % [MINUTES, "ПРОШЛО" if alive else "НЕ ПРОШЛО"])
	print("\n═════ ИТОГ qa_live_audit/Probe: провалов: %d ═════" % (0 if alive else 1))
	get_tree().quit()

func _set_speed(k: int) -> void:
	Engine.physics_ticks_per_second = 60 * k
	Engine.max_physics_steps_per_frame = _max_steps * k
	Engine.time_scale = float(k)

func _run() -> void:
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
	while GameManager.pop_army_cap(F) < 600 and _houses < 40:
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
	if m != _last_min:
		if _last_min >= 0:
			_minute_report(m, false)
		_last_min = m
		_minute_start()
		if m >= int(MINUTES):
			_finish(true)
			return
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
