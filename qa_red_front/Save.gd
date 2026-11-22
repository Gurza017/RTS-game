extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «КРАСНЫЙ МЕЧЕТСЯ НА МЕСТЕ» НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 20.11.2026, четвёртое
## письмо, п. 3 и п. 7)
## ═══════════════════════════════════════════════════════════════════════════
## Грузит файл .tts НАПРЯМУЮ (file=<путь>, только чтение — слоты владельца не
## трогаются), игрок без приказов, все мозги живые. Окнами по win игровых
## секунд печатает по КРАСНЫМ отрядам:
##   • приказы бойцам красных (все источники и «red:*» — план ИИ), на отряд в мин;
##   • «ТИХИЕ» отряды (врага ближе CALM_R нет два замера подряд): путь центра
##     (м на отряд в мин), смены состояния IDLE↔MOVING (на бойца в мин), приказы
##     ИИ тихим — это и есть «перебегает и перестраивается без дела»;
##   • смены цели у красных бойцов (на бойца в мин) и гистограмма «кто кого бьёт»;
##   • тик армии (tick_meter), время красного ИИ (sys red_ai) мс/кадр, стена кадра.
## ab=имя1,имя2 — ручки perf_config, которые переключаются ВКЛ/ВЫКЛ через окно
## (чередование в одном прогоне; первое окно — ВКЛ). Вердиктов нет — измеритель.
##   <godot> --headless --path . res://qa_red_front/Save.tscn -- file=E:/…/save_1.tts
##     [sec=360] [win=30] [speed=2] [ab=red_front_hold,red_target_prio] [warm=10]
const _Opt := preload("res://scripts/perf_config.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const E := Constants.FACTION_ENEMY
const CALM_R := 30.0
const SAMPLE_SEC := 0.5

var main = null
var _file := ""
var _sec := 360.0
var _win := 30.0
var _speed := 2.0
var _warm := 10.0
var _ab: PackedStringArray = PackedStringArray()
var _ab_on := true
var _t0 := -1.0
var _next_win := 0.0
var _next_sample := 0.0
var _started := false
var _done := false
var _opt_inst = null
# Трасса по отрядам (trace=1): события планов и приказы бойцам по источникам
var _trace := false
var _ev: Dictionary = {}           # sid → [{t, why, role, fresh, d, idle, n, thr, prey, shift}]
var _sid_src: Dictionary = {}      # sid → {источник: приказов бойцам}
var _sid_sec: Dictionary = {}      # sid → отрядо-секунд под замером
var _sid_info: Dictionary = {}     # sid → "род/роль"
var _last_pt: Dictionary = {}      # sid → прошлая точка плана
var _sid_state: Dictionary = {}    # sid → {"стоит"/"идёт"/"бой": секунд}
const FIGHT_R := 20.0

## Состояние отряда: «бой» — кто-то рубится/стреляет или враг ближе FIGHT_R;
## «идёт» — идут ≥ 30 % бойцов; иначе «стоит»
static func _st_of(n: int, idle: int, atk: int, foe: float) -> String:
	if atk > 0 or foe <= FIGHT_R:
		return "бой"
	if n > 0 and float(n - idle - atk) >= 0.3 * float(n):
		return "идёт"
	return "стоит"

# Окно
var _w_samples := 0
var _calm_path := 0.0
var _calm_sq_sec := 0.0      # отрядо-секунд в тишине
var _calm_flips := 0          # смен IDLE↔MOVING у бойцов тихих отрядов
var _calm_men_sec := 0.0
var _busy_sq_sec := 0.0
var _tgt_changes := 0
var _red_men_sec := 0.0
var _tgt_hist: Dictionary = {}
var _wall_us := 0
var _wall_n := 0
var _last_wall := 0
# Состояние замеров
var _prev_c: Dictionary = {}       # sid → Vector3
var _prev_calm: Dictionary = {}    # sid → bool
var _prev_st: Dictionary = {}      # iid → state
var _prev_tg: Dictionary = {}      # iid → target iid
var _seg: Dictionary = {}          # sid → [начало отрезка Vector3, путь, время] (тихий отрезок 10 с)
var _calm_waste := 0.0              # путь минус смещение по тихим отрезкам 10 с — «туда-сюда»
var _waste_role: Dictionary = {}
const SEG_SEC := 10.0
## Развороты: смещения центра за 2 с подряд (больше REV_MIN_M каждое) смотрят
## в противоположные стороны (косинус < -0.5) — «туда-сюда» в любом состоянии
const REV_MIN_M := 1.5
var _rev_hist: Dictionary = {}      # sid → [точка 2 с назад, прошлое смещение, отсчёт]
var _rev_calm := 0
var _rev_busy := 0
var _rev_role: Dictionary = {}
# Итог по фазам ВКЛ/ВЫКЛ
var _tot: Dictionary = {"on": {}, "off": {}}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="): _file = s.substr(5)
		elif s.begins_with("sec="): _sec = float(s.substr(4))
		elif s.begins_with("win="): _win = float(s.substr(4))
		elif s.begins_with("speed="): _speed = float(s.substr(6))
		elif s.begins_with("warm="): _warm = float(s.substr(5))
		elif s.begins_with("ab="): _ab = s.substr(3).split(",", false)
		elif s == "trace=1": _trace = true
	var dog := Timer.new()
	dog.wait_time = 3000.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут зонда"); _finish())
	add_child(dog)
	dog.start()
	call_deferred("_boot")

func _boot() -> void:
	var f := FileAccess.open(_file, FileAccess.READ)
	if f == null:
		print("ЗОНД: файл не читается ", _file)
		get_tree().quit(1)
		return
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		print("ЗОНД: файл повреждён")
		get_tree().quit(1)
		return
	var st: Dictionary = d
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(20):
		await get_tree().physics_frame
	_opt_inst = _Opt.new()
	Engine.time_scale = _speed
	Engine.physics_ticks_per_second = int(60.0 * _speed)
	Engine.max_physics_steps_per_frame = int(8.0 * _speed)
	_Opt.cmd_meter = true
	_Opt.sys_meter = true
	_Opt.tick_meter = true
	var ea = main.enemy_ai
	print("ЗОНД qa_red_front/Save: %s, часы %.0f с, красных отрядов %d, сценарий %s, ab=%s" % [
		_file.get_file(), float(main._match_clock), ea.squads.size() if ea != null else -1,
		str(ea.scn.name) if ea != null else "?", ",".join(_ab)])
	_t0 = Unit.game_sec
	if _trace and ea != null:
		ea.plan_trace = _on_plan
	_next_win = _t0 + _warm
	_next_sample = _t0
	_started = true

func _set_ab(on: bool) -> void:
	_ab_on = on
	for k in _ab:
		_opt_inst.set(k, on)

func _process(_d: float) -> void:
	if not _started or _done:
		return
	var now_us: int = Time.get_ticks_usec()
	if _last_wall > 0 and Unit.game_sec - _t0 > _warm:
		_wall_us += now_us - _last_wall
		_wall_n += 1
	_last_wall = now_us
	var t: float = Unit.game_sec
	if t >= _next_sample:
		_next_sample = t + SAMPLE_SEC
		_sample()
	if t >= _next_win:
		if t - _t0 > _warm + 1.0:
			_report()
		else:
			_reset_win()
			if not _ab.is_empty():
				_set_ab(true)
		_next_win = t + _win
		if not _ab.is_empty() and t - _t0 > _warm + 1.0:
			_set_ab(not _ab_on)
	if t - _t0 >= _sec + _warm:
		_finish()

func _physics_process(_d: float) -> void:
	if not _started or _done or Engine.get_physics_frames() % 4 != 0:
		return
	for n in get_tree().get_nodes_in_group(Constants.unit_group(E)):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u is Worker:
			continue
		var iid: int = u.get_instance_id()
		var tg = u.attack_target
		var tid: int = 0
		if tg != null and is_instance_valid(tg):
			tid = (tg as Object).get_instance_id()
		var pv: Variant = _prev_tg.get(iid)
		if pv != null and int(pv) != tid and tid != 0:
			_tgt_changes += 1
			if tg is Unit:
				var key := "%s→%s" % [u.stat_id, (tg as Unit).stat_id]
				_tgt_hist[key] = int(_tgt_hist.get(key, 0)) + 1
		_prev_tg[iid] = tid

func _sample() -> void:
	var ea = main.enemy_ai
	if ea == null:
		return
	_w_samples += 1
	for s in ea.squads:
		var sq: Dictionary = s
		var mem: Array = sq["members"]
		if String(sq.get("role", "")) == "retreat":
			continue
		var sid: int = ea._sid_of(sq)
		if sid <= 0:
			continue
		var c := Vector3.ZERO
		var n := 0
		for m in mem:
			if not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			c += u.global_position
			n += 1
		if n == 0:
			continue
		c /= float(n)
		_red_men_sec += float(n) * SAMPLE_SEC
		if Unit.game_sec - _t0 > _warm:
			_sid_sec[sid] = float(_sid_sec.get(sid, 0.0)) + SAMPLE_SEC
			_sid_info[sid] = "%s/%s" % [String(sq.get("type", "?")), String(sq.get("role", "?"))]
			if _trace:
				var i0 := 0
				var a0 := 0
				for m0 in mem:
					if not is_instance_valid(m0):
						continue
					var u0 := m0 as Unit
					if u0 == null or u0.is_dead():
						continue
					if u0.state == Unit.State.IDLE: i0 += 1
					elif u0.state == Unit.State.ATTACKING: a0 += 1
				var fd := INF
				for fac0 in [Constants.FACTION_PLAYER, Constants.FACTION_GOBLIN]:
					var fu0 = GameManager.army.nearest_of_side(c.x, c.z, fac0, FIGHT_R)
					if fu0 != null:
						fd = 0.0
				var stn: String = _st_of(n, i0, a0, fd)
				var dst: Dictionary = _sid_state.get(sid, {})
				dst[stn] = float(dst.get(stn, 0.0)) + SAMPLE_SEC
				_sid_state[sid] = dst
		var calm: bool = true
		for fac in [Constants.FACTION_PLAYER, Constants.FACTION_GOBLIN]:
			if GameManager.army.nearest_of_side(c.x, c.z, fac, CALM_R) != null:
				calm = false
				break
		var was_calm: bool = bool(_prev_calm.get(sid, false))
		var pc: Variant = _prev_c.get(sid)
		if calm and was_calm and pc != null:
			var stepm: float = Vector2(c.x - (pc as Vector3).x, c.z - (pc as Vector3).z).length()
			_calm_path += stepm
			var sg: Variant = _seg.get(sid)
			if sg == null:
				_seg[sid] = [pc, stepm, SAMPLE_SEC]
			else:
				var a: Array = sg
				a[1] = float(a[1]) + stepm
				a[2] = float(a[2]) + SAMPLE_SEC
				if float(a[2]) >= SEG_SEC:
					var st0: Vector3 = a[0]
					var w: float = maxf(float(a[1]) - Vector2(c.x - st0.x, c.z - st0.z).length(), 0.0)
					_calm_waste += w
					var rl: String = String(sq.get("role", ""))
					_waste_role[rl] = float(_waste_role.get(rl, 0.0)) + w
					_seg[sid] = [c, 0.0, 0.0]
			_calm_sq_sec += SAMPLE_SEC
			_calm_men_sec += float(n) * SAMPLE_SEC
			for m in mem:
				if not is_instance_valid(m):
					continue
				var u2 := m as Unit
				if u2 == null or u2.is_dead():
					continue
				var iid: int = u2.get_instance_id()
				var mv: bool = u2.state == Unit.State.MOVING
				var pst: Variant = _prev_st.get(iid)
				if pst != null and bool(pst) != mv:
					_calm_flips += 1
				_prev_st[iid] = mv
		else:
			_seg.erase(sid)
			if not calm:
				_busy_sq_sec += SAMPLE_SEC
		_prev_c[sid] = c
		_prev_calm[sid] = calm
		# Развороты (раз в 2 с — каждый 4-й замер)
		var rh: Variant = _rev_hist.get(sid)
		if rh == null:
			_rev_hist[sid] = [c, Vector2.ZERO, 0]
		else:
			var ra: Array = rh
			ra[2] = int(ra[2]) + 1
			if int(ra[2]) >= 4:
				var p0: Vector3 = ra[0]
				var dv := Vector2(c.x - p0.x, c.z - p0.z)
				var pv: Vector2 = ra[1]
				if dv.length() > REV_MIN_M and pv.length() > REV_MIN_M and dv.normalized().dot(pv.normalized()) < -0.5:
					if calm:
						_rev_calm += 1
					else:
						_rev_busy += 1
					var rl2: String = String(sq.get("role", ""))
					_rev_role[rl2] = int(_rev_role.get(rl2, 0)) + 1
				ra[0] = c
				ra[1] = dv
				ra[2] = 0

func _reset_win() -> void:
	_w_samples = 0
	_calm_path = 0.0
	_calm_waste = 0.0
	_waste_role.clear()
	_rev_calm = 0
	_rev_busy = 0
	_rev_role.clear()
	_calm_sq_sec = 0.0
	_calm_flips = 0
	_calm_men_sec = 0.0
	_busy_sq_sec = 0.0
	_tgt_changes = 0
	_red_men_sec = 0.0
	_tgt_hist.clear()
	_wall_us = 0
	_wall_n = 0
	_Opt.cmd_reset()
	_Opt.sys_reset()
	_Opt.tick_reset()

func _red_orders() -> Array:
	var all := 0
	var ai := 0
	var by: Dictionary = {}
	for r in _Opt.cmd_sid_report():
		var sid: int = int(r[1])
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null or int((sq as Dictionary).get("faction", -1)) != E:
			continue
		all += int(r[2])
		var src: String = String(r[0])
		if _trace:
			var dd: Dictionary = _sid_src.get(sid, {})
			dd[src] = int(dd.get(src, 0)) + int(r[2])
			_sid_src[sid] = dd
		if src.begins_with("red:"):
			ai += int(r[2])
		by[src] = int(by.get(src, 0)) + int(r[2])
	return [all, ai, by]

func _report() -> void:
	var phase: String = "" if _ab.is_empty() else ("ВКЛ" if _ab_on else "ВЫКЛ")
	var ro: Array = _red_orders()
	var mins: float = _win / 60.0
	var sq_min: float = (_calm_sq_sec + _busy_sq_sec) / 60.0
	var red_ai_us := 0
	for r in _Opt.sys_report():
		if String(r[0]) == "red_ai":
			red_ai_us = int(r[1])
	var frames: int = maxi(_wall_n, 1)
	var row := {
		"orders_sq_min": float(ro[0]) / maxf(sq_min, 0.01),
		"ai_orders_sq_min": float(ro[1]) / maxf(sq_min, 0.01),
		"calm_path_sq_min": _calm_path / maxf(_calm_sq_sec / 60.0, 0.01),
		"calm_waste_sq_min": _calm_waste / maxf(_calm_sq_sec / 60.0, 0.01),
		"rev_sq_min": float(_rev_calm + _rev_busy) / maxf(sq_min, 0.01),
		"rev_busy_sq_min": float(_rev_busy) / maxf(_busy_sq_sec / 60.0, 0.01),
		"calm_flips_man_min": float(_calm_flips) / maxf(_calm_men_sec / 60.0, 0.01),
		"tgt_man_min": float(_tgt_changes) / maxf(_red_men_sec / 60.0, 0.01),
		"tick_ms": _Opt.tick_ms(),
		"red_ai_ms": float(red_ai_us) / 1000.0 / float(frames),
		"frame_ms": float(_wall_us) / 1000.0 / float(frames),
	}
	print("[ОКНО %s t=%.0f] приказов красным %d (план ИИ %d) — %.1f/отряд·мин (ИИ %.1f); тихих отрядо-мин %.1f, путь центра тихих %.1f м/отряд·мин (туда-сюда %.1f), смен IDLE↔MOVING %.2f /бойца·мин; смен цели %.2f /бойца·мин; тик армии %.2f мс, красный ИИ %.3f мс/кадр, кадр %.2f мс" % [
		phase, Unit.game_sec - _t0, int(ro[0]), int(ro[1]), row["orders_sq_min"], row["ai_orders_sq_min"],
		_calm_sq_sec / 60.0, row["calm_path_sq_min"], row["calm_waste_sq_min"], row["calm_flips_man_min"], row["tgt_man_min"],
		row["tick_ms"], row["red_ai_ms"], row["frame_ms"]])
	var by: Dictionary = ro[2]
	var ks: Array = by.keys()
	ks.sort_custom(func(a, b): return int(by[a]) > int(by[b]))
	var parts: PackedStringArray = PackedStringArray()
	for k in ks.slice(0, 8):
		parts.append("%s %d" % [k, int(by[k])])
	print("   источники: " + ", ".join(parts))
	print("   туда-сюда по ролям (м): %s; разворотов центра: тихих %d, у врага %d (%.2f /отряд·мин, у врага %.2f), по ролям %s" % [
		str(_waste_role), _rev_calm, _rev_busy, row["rev_sq_min"], row["rev_busy_sq_min"], str(_rev_role)])
	var hk: Array = _tgt_hist.keys()
	hk.sort_custom(func(a, b): return int(_tgt_hist[a]) > int(_tgt_hist[b]))
	var hp: PackedStringArray = PackedStringArray()
	for k in hk.slice(0, 10):
		hp.append("%s %d" % [k, int(_tgt_hist[k])])
	print("   кто кого: " + ", ".join(hp))
	var ea = main.enemy_ai
	if ea != null:
		var roles: Dictionary = {}
		for s in ea.squads:
			var r0: String = String((s as Dictionary).get("role", ""))
			roles[r0] = int(roles.get(r0, 0)) + 1
		print("   роли: %s; погашено переизданий %d, тот же план %d" % [str(roles), int(ea.reissue_damped), int(ea.same_plan_skips)])
		var pw: Dictionary = ea.get("plan_why")
		var pk: Array = pw.keys()
		pk.sort_custom(func(a, b): return int(pw[a]) > int(pw[b]))
		for k in pk.slice(0, 6):
			print("    план: %4d  %s" % [int(pw[k]), k])
		pw.clear()
	var key: String = "on" if (_ab.is_empty() or _ab_on) else "off"
	var acc: Dictionary = _tot[key]
	for k in row:
		var v: float = float(row[k])
		if v >= 0.0:
			acc[k] = float(acc.get(k, 0.0)) + v
	acc["n"] = int(acc.get("n", 0)) + 1
	_reset_win()

func _on_plan(sid: int, role: String, why: String, center: Vector3, fresh: bool, thr: bool, prey: Variant, sq: Dictionary) -> void:
	if Unit.game_sec - _t0 <= _warm:
		return
	var c := Vector3.ZERO
	var n := 0
	var idle := 0
	var atk := 0
	for m in (sq["members"] as Array):
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		c += u.global_position
		n += 1
		if u.state == Unit.State.IDLE: idle += 1
		elif u.state == Unit.State.ATTACKING: atk += 1
	if n > 0:
		c /= float(n)
	var foe_d := INF
	for fac in [Constants.FACTION_PLAYER, Constants.FACTION_GOBLIN]:
		var fu = GameManager.army.nearest_of_side(c.x, c.z, fac, 80.0)
		if fu != null and is_instance_valid(fu):
			foe_d = minf(foe_d, Vector2((fu as Node3D).global_position.x - c.x, (fu as Node3D).global_position.z - c.z).length())
	var lp: Variant = _last_pt.get(sid)
	var shift: float = -1.0 if lp == null else Vector2(center.x - (lp as Vector3).x, center.z - (lp as Vector3).z).length()
	_last_pt[sid] = center
	var a: Array = _ev.get(sid, [])
	a.append({"t": Unit.game_sec - _t0, "why": why, "role": role, "fresh": fresh,
		"d": Vector2(c.x - center.x, c.z - center.z).length(), "idle": idle, "atk": atk, "n": n,
		"thr": thr, "prey": prey != null, "shift": shift, "foe": foe_d,
		"ab": "ВКЛ" if (_ab.is_empty() or _ab_on) else "ВЫКЛ",
		"blk": _blk_info(sq)})
	_ev[sid] = a

## Состояние блока/марша волны в миг плана: сколько отрядов в волне (роль
## assault/field), привал, якорь блока, ряд и место отряда в блоке
func _blk_info(sq: Dictionary) -> String:
	var ea = main.enemy_ai
	var nw := 0
	for s2 in ea.squads:
		var r2: String = String((s2 as Dictionary).get("role", ""))
		if r2 == "assault" or r2 == "field" or r2 == "flank":
			nw += 1
	var halt: String = "—"
	if ea.march != null and bool(ea.march.active):
		halt = "привал %d" % (int(ea.march.leg) + 1)
	var anc: String = "—"
	if ea.front != null and (ea.front.anchor_at as Vector3) != Vector3.INF:
		var a: Vector3 = ea.front.anchor_at
		anc = "(%.0f,%.0f)" % [a.x, a.z]
	var bl: String = "ряд %s место %s" % [str(sq.get("blk_row", "—")), ("%.1f" % float(sq["blk_lat"])) if sq.has("blk_lat") else "—"]
	return "волна %d отр., %s, якорь %s, %s" % [nw, halt, anc, bl]

func _trace_report() -> void:
	# ── КАЧЕЛЬ: моменты, когда ≥ 10 отрядов за 3 с сменили роль со сдвигом > 60 м
	var big: Array = []
	for sid0 in _ev:
		for e0 in (_ev[sid0] as Array):
			if String(e0["why"]) == "смена роли" and float(e0.get("shift", 0.0)) > 60.0:
				big.append(float(e0["t"]))
	big.sort()
	var swings := 0
	var i0 := 0
	var last_sw := -1.0e9
	for j0 in range(big.size()):
		while float(big[j0]) - float(big[i0]) > 3.0:
			i0 += 1
		if j0 - i0 + 1 >= 10 and float(big[j0]) - last_sw > 6.0:
			swings += 1
			last_sw = float(big[j0])
	var ea0 = main.enemy_ai
	print("
═════ КАЧЕЛЬ: массовых смен роли (≥10 отрядов за 3 с, сдвиг > 60 м): %d; переключений режима армии %d; погашено: сдвигом %d, подталкиваний после плана %d, рубежа %d ═════" % [
		swings, int(ea0.get("army_mode_switches")), int(ea0.get("reissue_cd_skips")),
		int(ea0.get("nudge_fresh_skips")), int(ea0.get("line_nudge_skips"))])
	var rows: Array = []
	for sid in _sid_sec:
		var sec: float = float(_sid_sec[sid])
		if sec < 30.0:
			continue
		var src: Dictionary = _sid_src.get(sid, {})
		var ai := 0
		var all := 0
		for k in src:
			all += int(src[k])
			if String(k).begins_with("red:"):
				ai += int(src[k])
		var plans: int = (_ev.get(sid, []) as Array).size()
		rows.append([sid, float(ai) / (sec / 60.0), float(all) / (sec / 60.0), float(plans) / (sec / 60.0), sec, String(_sid_info.get(sid, "?"))])
	rows.sort_custom(func(x, y): return float(x[1]) > float(y[1]))
	print("
═════ ТРАССА: приказы бойцам ПЛАНА ИИ на отряд в минуту, по отрядам (%d отрядов) ═════" % rows.size())
	var vals: Array = []
	for r in rows:
		vals.append(float(r[1]))
	if not vals.is_empty():
		var sv: Array = vals.duplicate()
		sv.sort()
		var sum := 0.0
		for v in sv:
			sum += float(v)
		print("   мин %.1f, медиана %.1f, среднее %.1f, макс %.1f" % [float(sv[0]), float(sv[sv.size() / 2]), sum / float(sv.size()), float(sv[sv.size() - 1])])
	for r in rows:
		var src2: Dictionary = _sid_src.get(int(r[0]), {})
		var ks: Array = src2.keys()
		ks.sort_custom(func(a1, b1): return int(src2[a1]) > int(src2[b1]))
		var parts: PackedStringArray = PackedStringArray()
		for k in ks.slice(0, 6):
			parts.append("%s %d" % [k, int(src2[k])])
		var ss: Dictionary = _sid_state.get(int(r[0]), {})
		print("   отряд %4d %-22s ИИ %6.1f/мин, всего %6.1f/мин, планов %4.1f/мин (под замером %3.0f с: стоит %3.0f, идёт %3.0f, бой %3.0f) | %s" % [int(r[0]), String(r[5]), float(r[1]), float(r[2]), float(r[3]), float(r[4]),
			float(ss.get("стоит", 0.0)), float(ss.get("идёт", 0.0)), float(ss.get("бой", 0.0)), ", ".join(parts)])
	# Сводка причин планов по всем отрядам
	var why: Dictionary = {}
	for sid in _ev:
		for e in (_ev[sid] as Array):
			var k: String = "%s · %s" % [String(e["role"]), String(e["why"])]
			why[k] = int(why.get(k, 0)) + 1
	var wk: Array = why.keys()
	wk.sort_custom(func(a2, b2): return int(why[a2]) > int(why[b2]))
	# Разрез по состоянию отряда в миг плана
	var st_min: Dictionary = {}
	var st_plans: Dictionary = {}
	var st_why: Dictionary = {}
	var st_men: Dictionary = {}
	for sid in _sid_state:
		for k in (_sid_state[sid] as Dictionary):
			st_min[k] = float(st_min.get(k, 0.0)) + float(_sid_state[sid][k]) / 60.0
	for sid in _ev:
		for e in (_ev[sid] as Array):
			var stn: String = _st_of(int(e["n"]), int(e["idle"]), int(e["atk"]), float(e["foe"]))
			e["st"] = stn
			st_plans[stn] = int(st_plans.get(stn, 0)) + 1
			st_men[stn] = int(st_men.get(stn, 0)) + int(e["n"])
			var wd: Dictionary = st_why.get(stn, {})
			var kk: String = "%s · %s" % [String(e["role"]), String(e["why"])]
			wd[kk] = int(wd.get(kk, 0)) + 1
			st_why[stn] = wd
	print("   ── по состоянию отряда в миг плана (стоит / идёт / бой — враг ≤ %.0f м или кто-то бьётся) ──" % FIGHT_R)
	for stn in ["стоит", "идёт", "бой"]:
		var mn: float = float(st_min.get(stn, 0.0))
		var pl: int = int(st_plans.get(stn, 0))
		print("   %-5s: отрядо-минут %.1f, планов %d — %.2f плана на отряд в минуту, бойцов в плане в среднем %.0f" % [
			stn, mn, pl, float(pl) / maxf(mn, 0.01), float(st_men.get(stn, 0)) / maxf(float(pl), 1.0)])
		var wd2: Dictionary = st_why.get(stn, {})
		var wk2: Array = wd2.keys()
		wk2.sort_custom(func(a3, b3): return int(wd2[a3]) > int(wd2[b3]))
		for k in wk2.slice(0, 6):
			print("          %4d  %s" % [int(wd2[k]), k])
	# Распределение планов в минуту по отрядам и по состояниям
	for stn in ["стоит", "идёт", "бой"]:
		var rates: Array = []
		for sid in _sid_state:
			var sec2: float = float((_sid_state[sid] as Dictionary).get(stn, 0.0))
			if sec2 < 20.0:
				continue
			var np := 0
			for e in (_ev.get(sid, []) as Array):
				if String(e.get("st", "")) == stn:
					np += 1
			rates.append(float(np) / (sec2 / 60.0))
		if rates.is_empty():
			continue
		rates.sort()
		var sm := 0.0
		for v in rates:
			sm += float(v)
		print("   планов/мин по отрядам, состояние «%s» (%d отрядов ≥ 20 с): мин %.2f, медиана %.2f, среднее %.2f, макс %.2f" % [
			stn, rates.size(), float(rates[0]), float(rates[rates.size() / 2]), sm / float(rates.size()), float(rates[rates.size() - 1])])
	print("   причины планов (все отряды): ")
	for k in wk.slice(0, 14):
		print("      %4d  %s" % [int(why[k]), k])
	# Хронология: два верхних и медианный
	var pick: Array = []
	if rows.size() > 0: pick.append(int(rows[0][0]))
	if rows.size() > 1: pick.append(int(rows[1][0]))
	if rows.size() > 4: pick.append(int(rows[rows.size() / 2][0]))
	for sid in pick:
		print("
   ── ХРОНОЛОГИЯ отряда %d (%s) ──" % [sid, String(_sid_info.get(sid, "?"))])
		var prev_t := -1.0
		for e in (_ev.get(sid, []) as Array):
			var dt: float = -1.0 if prev_t < 0.0 else float(e["t"]) - prev_t
			prev_t = float(e["t"])
			print("      t=%6.1f  +%5.1f с  [%s] {%s} %-7s %-24s сдвиг точки %s, середина от точки %.1f м, стоят %d / бьются %d из %d, враг %s, угроза %s, цель %s" % [
				float(e["t"]), maxf(dt, 0.0), String(e["ab"]), String(e.get("st", "?")), String(e["role"]), String(e["why"]),
				"—" if float(e["shift"]) < 0.0 else "%.1f м" % float(e["shift"]), float(e["d"]),
				int(e["idle"]), int(e["atk"]), int(e["n"]),
				"нет в 80 м" if float(e["foe"]) == INF else "%.0f м" % float(e["foe"]),
				"да" if bool(e["thr"]) else "нет", "да" if bool(e["prey"]) else "нет"])
			print("                      └ %s" % String(e["blk"]))

func _finish() -> void:
	if _done:
		return
	_done = true
	if _trace:
		_trace_report()
	for key in ["on", "off"]:
		var acc: Dictionary = _tot[key]
		var n: int = int(acc.get("n", 0))
		if n == 0:
			continue
		var parts: PackedStringArray = PackedStringArray()
		for k in ["orders_sq_min", "ai_orders_sq_min", "calm_path_sq_min", "calm_waste_sq_min", "rev_sq_min", "rev_busy_sq_min", "calm_flips_man_min", "tgt_man_min", "tick_ms", "red_ai_ms", "frame_ms"]:
			parts.append("%s %.3f" % [k, float(acc.get(k, 0.0)) / float(n)])
		print("ИТОГ %s (окон %d): %s" % ["ВКЛ" if key == "on" else "ВЫКЛ", n, ", ".join(parts)])
	print("═════ КОНЕЦ qa_red_front/Save ═════")
	get_tree().quit()
