extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_pig_hitrun — СВИНОБОСС «HIT & RUN» (ТЗ 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A ТАРАН НАСКВОЗЬ — бег за последний ряд строя-цели; полоса 3 клетки
##     (BOSS_LANE_CELL): средняя гибнет вся, боковые — доля BOSS_LANE_SIDE_DEATH
##     гибнет, выжившие с уроном BOSS_LANE_SIDE_FRAC отлетают вбок.
##   B НАЛЁТ — после тарана драка на точке и рывки к 2-3 точкам в глубине
##     (BOSS_HR_POINTS), не дольше BOSS_HR_RAID_SEC.
##   C ОТХОД — бегом к своим, точка вне BOSS_HR_SAFE_R от стрелков; дошёл.
##   D УРОН ×2 — свип по манекену (ручка boss_dmg_x2, D0 — выключена).
##   E РУЧКА boss_hit_run=false — прежний таран (встаёт перед третьим рядом).
## Числа — из конфигов (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_pig_hitrun/Test.tscn

const F := Constants.FACTION_PLAYER
const GF := Constants.FACTION_GOBLIN
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var cmd = null
var gai = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _base: Vector3 = Vector3.ZERO
var _boss = null
var _boss_sid: int = 0

func _ready() -> void:
	# Свита босса рождается очередью (ТЗ 20.11.2026, boss_spawn_slice) — стенд читает состав сразу
	load("res://scripts/perf_config.gd").boss_spawn_slice = false
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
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
	print("\n═════ ИТОГ qa_pig_hitrun: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, sp: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _spawn(kind, fac, Vector3(
			at.x + (float(i % cols) - float(cols - 1) * 0.5) * sp, 0.0,
			at.z + float(i / cols) * sp))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return []
	var out: Array = []
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _kill_all_but_player_and(keep: Array) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not keep.has(n) and not (n as Unit).is_dead():
			(n as Unit).take_damage(1e12)

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h := 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h := 0.0
			for d in [Vector3.ZERO, Vector3(40.0, 0.0, 0.0), Vector3(-40.0, 0.0, 0.0),
					Vector3(0.0, 0.0, 40.0), Vector3(0.0, 0.0, -40.0)]:
				var q: Vector3 = p + (d as Vector3)
				h = maxf(h, absf(GameManager.get_terrain_height(q.x, q.z)))
				if GameManager.is_water(q.x, q.z) or GameManager.is_cliff(q.x, q.z) \
						or not GameManager.is_passable(q.x, q.z):
					h = 1e9
			if h < best_h:
				best_h = h
				best = p
	return best

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	gai = main.get("goblin_ai")
	if gai != null:
		gai.set_process(false)
	if main.get("cav_commander") != null:
		main.cav_commander.set_process(false)
	cmd = main.get("pig_boss_cmd")
	if cmd != null:
		cmd.set_process(false)
	if main.get("assault_event") != null:
		main.assault_event.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and (n as Unit).faction != F:
			(n as Unit).set_tick(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	_base = _flat_spot(Vector3(-40.0, 0.0, -30.0))
	main._clear_area_of_resources(_base, 80.0)
	await pframes(6)
	print("  площадка (%.0f, %.0f)" % [_base.x, _base.z])
	await _abc_raid()
	await _d_damage()
	await _e_knob_off()
	await _f_swing()
	_finish()

func _boss_at(p: Vector3) -> void:
	GameManager.pig_boss_fallen = false
	_boss_sid = int(main.spawn_boss_squad(p))
	_boss = null
	for m in _members(_boss_sid):
		if (m as Unit).is_pig_boss():
			_boss = m
	for m in _members(_boss_sid):
		if m != _boss:
			(m as Unit).set_tick(false)
	if _boss != null:
		_boss.max_health = 1e9
		_boss.current_health = 1e9
		_boss._soa_push_stats()

func _spacing() -> float:
	var probe_b := Building.new()
	var spc: float = probe_b.squad_spacing
	probe_b.free()
	return spc

# ═════════════════════════════════════════════════════════════════════════════
# A-C. ТАРАН НАСКВОЗЬ, НАЛЁТ, ОТХОД
# ═════════════════════════════════════════════════════════════════════════════
func _abc_raid() -> void:
	print("\n═════ A-C. HIT & RUN ═════")
	_Opt.boss_hit_run = true
	# Боковые клетки есть только у полосы шире одной клетки (в партии с 12.11
	# BOSS_LANE_CELLS = 1): механику стережём на полосе в 3 клетки
	var cells_was: int = _GobCfg.BOSS_LANE_CELLS
	_GobCfg.BOSS_LANE_CELLS = 3
	_boss_at(_base + Vector3(0.0, 0.0, -14.0))
	verdict("A0 отряд босса есть", _boss != null)
	if _boss == null:
		_GobCfg.BOSS_LANE_CELLS = cells_was
		return
	var spc: float = _spacing()
	# Строй-цель 10×5, за ним ещё строй копейщиков и стрелки — «точки в глубине»
	var sp: Array = _squad("spearman", F, _base + Vector3(0.0, 0.0, 8.0), 50, 10, spc)
	var tsid: int = int(sp[0])
	var spear: Array = sp[1]
	for u in spear:
		(u as Unit)._facing = Vector3(0.0, 0.0, -1.0)
	var sp2: Array = _squad("spearman", F, _base + Vector3(9.0, 0.0, 18.0), 40, 8, spc)
	var ar: Array = _squad("archer", F, _base + Vector3(-8.0, 0.0, 20.0), 20, 5, 0.7)
	var asid: int = int(ar[0])
	await pframes(10)
	cmd.tick_now()
	verdict("A1 мозг начал таран по строю копейщиков", not cmd.ram.is_empty()
		and int(cmd.ram.get("target", 0)) == tsid, str(cmd.ram))
	verdict("A2 откат тарана налёта BOSS_HR_RAM_CD_SEC: %.0f с" % _boss.ram_ready_in(),
		absf(_boss.ram_ready_in() - _GobCfg.BOSS_HR_RAM_CD_SEC) < 1.0)
	var f := 0
	while f < 600 and _boss.ram_phase() != _boss.RAM_RUN:
		await pframes(1)
		f += 1
		gai._drain_orders()
	var origin: Vector3 = _boss._ram_origin
	var dir: Vector3 = _boss._ram_dir
	var side := Vector3(-dir.z, 0.0, dir.x)
	var rows: PackedFloat32Array = _boss.ram_rows
	var snap: Array = []
	for u in spear:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			var off: Vector3 = (u as Unit).global_position - origin
			snap.append([off.x * dir.x + off.z * dir.z, off.x * side.x + off.z * side.z, u])
	# До конца тарана
	f = 0
	while f < 900 and _boss.ram_phase() != _boss.RAM_NONE:
		await pframes(1)
		f += 1
		gai._drain_orders()
	_GobCfg.BOSS_LANE_CELLS = cells_was
	var end_t: int = Unit.game_ms()
	var last_row: float = rows[rows.size() - 1] if not rows.is_empty() else 0.0
	verdict("A3 таран насквозь: по ходу %.2f м за последним рядом %.2f (причина «%s»)" % [
		_boss.ram_end_along, last_row, _boss.ram_end_reason],
		not rows.is_empty() and _boss.ram_end_along > last_row)
	var cell: float = _GobCfg.BOSS_LANE_CELL
	var c_n := 0
	var c_dead := 0
	var s_n := 0
	var s_dead := 0
	var s_hurt_ok := 0
	var s_alive := 0
	for rec in snap:
		var al: float = absf(float(rec[1]))
		var u = rec[2]
		var dead: bool = not is_instance_valid(u) or (u as Unit).is_dead()
		if float(rec[0]) > _boss.ram_end_along:
			continue
		if al <= cell * 0.5 - 0.05:
			c_n += 1
			if dead:
				c_dead += 1
		elif al > cell * 0.5 + 0.05 and al <= cell * 1.5 - 0.05:
			s_n += 1
			if dead:
				s_dead += 1
			else:
				s_alive += 1
				if (u as Unit).current_health <= (u as Unit).max_health * (1.0 - _GobCfg.BOSS_LANE_SIDE_FRAC) + 0.5:
					s_hurt_ok += 1
	# ТЗ 02.11.2026: «половина растоптанных встаёт» — гибнет доля
	# BOSS_LANE_CENTER_DEATH (взмахи на бегу могут добить сверху), но не все
	var cd: float = _GobCfg.BOSS_LANE_CENTER_DEATH
	verdict("A4 средняя клетка: погибли %d из %d (доля гибели %.2f, встали %d)" % [c_dead, c_n, cd,
		_boss.lane_center_up], c_n > 0 and float(c_dead) >= floor(float(c_n) * (cd - 0.2))
		and (cd >= 1.0 or (c_dead < c_n and _boss.lane_center_up > 0)))
	var share: float = float(s_dead) / maxf(float(s_n), 1.0)
	verdict("A5 боковые клетки: погибло %d из %d (доля %.2f, ждём %.2f ±0.2)" % [s_dead, s_n, share,
		_GobCfg.BOSS_LANE_SIDE_DEATH], s_n >= 4 and absf(share - _GobCfg.BOSS_LANE_SIDE_DEATH) <= 0.2)
	verdict("A6 выжившие боковые ранены на %.0f %% запаса: %d из %d" % [_GobCfg.BOSS_LANE_SIDE_FRAC * 100.0,
		s_hurt_ok, s_alive], s_alive > 0 and s_hurt_ok == s_alive)
	# ── НАЛЁТ ──
	var pts: Array = [_boss.global_position]
	var last_phase: int = _boss.hit_run_phase()
	var retreat_ms: int = -1
	var archers_at_retreat := Vector3.INF
	f = 0
	while f < 60 * 70 and _boss.hit_run_phase() != _boss.HR_NONE:
		await pframes(1)
		f += 1
		gai._drain_orders()
		if f % 60 == 0:
			cmd.tick_now()
		var ph: int = _boss.hit_run_phase()
		if ph != last_phase:
			if ph == _boss.HR_FIGHT:
				pts.append(_boss.global_position)
			if ph == _boss.HR_OUT and retreat_ms < 0:
				retreat_ms = Unit.game_ms()
				var am: Array = _members(asid)
				var s := Vector3.ZERO
				for a in am:
					s += (a as Unit).global_position
				if not am.is_empty():
					archers_at_retreat = s / float(am.size())
			last_phase = ph
	var spread := 0.0
	for p in pts:
		spread = maxf(spread, Vector2((p as Vector3).x - pts[0].x, (p as Vector3).z - pts[0].z).length())
	verdict("B1 налёт: точек удара %d (нужно 2..%d), разнос точек %.1f м" % [_boss._hr_points,
		_GobCfg.BOSS_HR_POINTS, spread], _boss._hr_points >= 2 and _boss._hr_points <= _GobCfg.BOSS_HR_POINTS
		and pts.size() >= 2 and spread >= 4.0)
	var raid_sec: float = float(retreat_ms - end_t) * 0.001 if retreat_ms > 0 else -1.0
	verdict("B2 отход начат через %.1f с после тарана (не позже %.0f с)" % [raid_sec, _GobCfg.BOSS_HR_RAID_SEC + 1.0],
		retreat_ms > 0 and raid_sec <= _GobCfg.BOSS_HR_RAID_SEC + 1.0)
	verdict("C1 отход завершён у точки «своих» (дошёл %d раз)" % _boss.hr_home_reached, _boss.hr_home_reached >= 1)
	var home: Vector3 = _boss.hit_run_home()
	var d_arch: float = Vector2(home.x - archers_at_retreat.x, home.z - archers_at_retreat.z).length() \
		if archers_at_retreat.x != INF else 999.0
	var arch_range := 20.0
	var am2: Array = _members(asid)
	if not am2.is_empty():
		arch_range = (am2[0] as Unit).attack_range
	verdict("C2 точка отхода вне досягаемости стрелков: %.1f м (дальность %.1f, нужно ≥ %.0f)" % [d_arch,
		arch_range, _GobCfg.BOSS_HR_SAFE_R], d_arch >= minf(_GobCfg.BOSS_HR_SAFE_R, arch_range + 5.0) - 0.5)
	verdict("C3 после отхода приказы снова принимаются (фаза NONE, не в бою)",
		_boss.hit_run_phase() == _boss.HR_NONE and not _boss.brawling())
	print("    полоса: средняя %d, боковые гибель %d / ранены %d; рывков к точкам %d" % [
		_boss.lane_center_kills, _boss.lane_side_kills, _boss.lane_side_hurt, _boss.hr_points_total])
	_kill_all_but_player_and([])
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
# D. УРОН ×2
# ═════════════════════════════════════════════════════════════════════════════
func _d_hit(knob: bool) -> float:
	_Opt.boss_dmg_x2 = knob
	var p: Vector3 = _base + Vector3(30.0, 0.0, -10.0)
	var dummy: Unit = _spawn("spearman", F, p + Vector3(0.0, 0.0, 1.5))
	dummy.max_health = 1e6
	dummy.current_health = 1e6
	dummy.armor = 0.0
	dummy._soa_push_stats()
	_boss.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	_boss.sync_row()
	_boss._facing = Vector3(0.0, 0.0, 1.0)
	await pframes(3)
	var h0: float = dummy.current_health
	_boss._rage = _boss.RAGE_NONE
	_boss._sweep_now()
	var lost: float = h0 - dummy.current_health
	dummy.take_damage(1e12)
	return lost

func _d_damage() -> void:
	print("\n═════ D. УРОН ×2 ═════")
	if _boss == null or not is_instance_valid(_boss):
		_boss_at(_base + Vector3(30.0, 0.0, -10.0))
	_boss.set_tick(false)
	var on: float = await _d_hit(true)
	var off: float = await _d_hit(false)
	_Opt.boss_dmg_x2 = true
	verdict("D1 свип с ручкой ×%.1f: %.1f против %.1f без неё" % [_GobCfg.BOSS_DMG_MULT, on, off],
		off > 0.0 and absf(on / off - _GobCfg.BOSS_DMG_MULT) < 0.05)
	verdict("D2 множитель рывков и здания — тот же _dmg_mult (%.1f)" % _boss._dmg_mult(),
		is_equal_approx(_boss._dmg_mult(), _GobCfg.BOSS_DMG_MULT))
	_boss.set_tick(true)

# ═════════════════════════════════════════════════════════════════════════════
# E. РУЧКА ВЫКЛЮЧЕНА — ПРЕЖНИЙ ТАРАН
# ═════════════════════════════════════════════════════════════════════════════
func _e_knob_off() -> void:
	print("\n═════ E. boss_hit_run = false ═════")
	_Opt.boss_hit_run = false
	var surge0: bool = _Opt.boss_surge
	_Opt.boss_surge = false
	if _boss != null and is_instance_valid(_boss):
		_boss.take_damage(1e15)
	await pframes(5)
	var b2: Vector3 = _base + Vector3(0.0, 0.0, 40.0)
	_boss_at(b2 + Vector3(0.0, 0.0, -14.0))
	var sp: Array = _squad("spearman", F, b2 + Vector3(0.0, 0.0, 8.0), 50, 10, _spacing())
	await pframes(10)
	cmd.ram = {}
	cmd.tick_now()
	var f := 0
	while f < 1200 and (_boss.ram_phase() != _boss.RAM_NONE or f < 10):
		await pframes(1)
		f += 1
		gai._drain_orders()
	var rows: PackedFloat32Array = _boss.ram_rows
	var pr: int = _GobCfg.BOSS_RAM_PIERCE_ROWS
	verdict("E1 без ручки таран встаёт перед рядом №%d (%.2f м, причина «%s»), налёта нет" % [pr + 1,
		_boss.ram_end_along, _boss.ram_end_reason],
		rows.size() > pr and _boss.ram_end_reason == "rows" and _boss.ram_end_along < rows[pr]
		and _boss.hit_run_phase() == _boss.HR_NONE and _boss.hr_raids == 0)
	_Opt.boss_hit_run = true
	_Opt.boss_surge = surge0

# ═════════════════════════════════════════════════════════════════════════════
# F. УДАРЫ НА БЕГУ (ТЗ 02.11.2026, ручка boss_ram_swing)
# ═════════════════════════════════════════════════════════════════════════════
## Один таран на строй 10×5: [взмахов, накрыто взмахами, потеря HP строя,
## раненых ВНЕ полосы давления (вне BOSS_LANE_CELLS клеток)]
func _f_ram(swing: bool, at: Vector3) -> Array:
	_Opt.boss_ram_swing = swing
	if _boss != null and is_instance_valid(_boss):
		_boss.take_damage(1e15)
	await pframes(5)
	_boss_at(at + Vector3(0.0, 0.0, -14.0))
	var sp: Array = _squad("spearman", F, at + Vector3(0.0, 0.0, 8.0), 50, 10, _spacing())
	var men: Array = sp[1]
	for u in men:
		(u as Unit)._facing = Vector3(0.0, 0.0, -1.0)
	await pframes(10)
	var hp0 := 0.0
	for u in men:
		hp0 += (u as Unit).max_health
	# Таран напрямую, как кнопка СТАРТ песочницы: мозг между двумя таранами
	# держит свой откат и мог уже начать налёт — сбросить и то и другое
	if _boss.has_method("_hr_cancel"):
		_boss._hr_cancel()
	_boss._ram_ready_ms = 0
	var began: bool = _boss.ram_begin(int(sp[0]))
	if not began:
		print("    таран не начат (ram_ready=%s фаза=%d отход=%s hr=%d)" % [str(_boss.ram_ready()),
			_boss.ram_phase(), str(_boss._withdrawing), int(_boss._hr)])
	var f := 0
	while f < 600 and _boss.ram_phase() != _boss.RAM_RUN:
		await pframes(1)
		f += 1
		gai._drain_orders()
	var origin: Vector3 = _boss._ram_origin
	var dir: Vector3 = _boss._ram_dir
	var side := Vector3(-dir.z, 0.0, dir.x)
	var lat0: Dictionary = {}
	for u in men:
		var off: Vector3 = (u as Unit).global_position - origin
		lat0[u] = absf(off.x * side.x + off.z * side.z)
	f = 0
	while f < 900 and _boss.ram_phase() != _boss.RAM_NONE:
		await pframes(1)
		f += 1
		gai._drain_orders()
	var hp1 := 0.0
	var outside := 0
	var lane_half: float = _GobCfg.BOSS_LANE_CELL * float(_GobCfg.BOSS_LANE_CELLS) * 0.5
	for u in men:
		var alive: bool = is_instance_valid(u) and not (u as Unit).is_dead()
		if alive:
			hp1 += (u as Unit).current_health
		if float(lat0.get(u, 0.0)) > lane_half + 0.3 and (not alive 				or (u as Unit).current_health < (u as Unit).max_health - 0.5):
			outside += 1
	var r: Array = [_boss.ram_swings, _boss.ram_swing_hits, hp0 - hp1, outside]
	_kill_all_but_player_and([])
	await pframes(10)
	return r

func _f_swing() -> void:
	print("\n═════ F. УДАРЫ НА БЕГУ ═════")
	var sw0: bool = _Opt.boss_ram_swing
	var b3: Vector3 = _base + Vector3(-30.0, 0.0, 0.0)
	var on: Array = await _f_ram(true, b3)
	var off: Array = await _f_ram(false, b3)
	_Opt.boss_ram_swing = sw0
	print("    с ручкой: взмахов %d, накрыто %d, строй потерял %.0f HP, ранено вне полосы %d" % on)
	print("    без ручки: взмахов %d, накрыто %d, строй потерял %.0f HP, ранено вне полосы %d" % off)
	var per: float = _GobCfg.BOSS_RAM_SWING_SEC
	verdict("F1 босс машет на бегу: взмахов %d (период %.2f с)" % [int(on[0]), per], int(on[0]) >= 2)
	verdict("F2 взмахи на бегу бьют копейщиков: накрыто %d" % int(on[1]), int(on[1]) >= 3)
	verdict("F3 прорыв наказывает сильнее полосы: потеря HP %.0f против %.0f без взмахов" % [float(on[2]), float(off[2])],
		float(on[2]) > float(off[2]) * 1.1)
	verdict("F4 без ручки взмахов нет: %d" % int(off[0]), int(off[0]) == 0)
