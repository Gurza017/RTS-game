extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: КТО ДЁРГАЕТ ОТРЯДЫ (ТЗ 04.11.2026, «красный дёргает отряды каждую
## секунду»). Живая сцена Main без игрока, ускорение ×4. Каждые WINDOW_MIN
## игровых минут — приказы по источникам: всего, ПЕРЕНОСОВ точки (тот же боец
## получил точку дальше 3 м от прежней) и ВОЗВРАТОВ A→B→A; горячие отряды
## (сторона, роль/состояние); выборка стеков приказов без метки.
## Вердиктов нет — измеритель.
## Запуск: godot --headless --path . res://qa_order_spam/Probe.tscn -- minutes=16 window=2
## ═══════════════════════════════════════════════════════════════════════════

const _Opt := preload("res://scripts/perf_config.gd")
const TICKS_MULT := 4
var MINUTES := 16.0
var WINDOW_MIN := 2.0
var main = null
var _next_cut: float = 0.0
var _done := false
var _phys_frames: int = 0
var _phys_usec: int = 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="): MINUTES = float(s.substr(8))
		if s.begins_with("window="): WINDOW_MIN = float(s.substr(7))
	call_deferred("_run")
	get_tree().create_timer(4000.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился"); _finish())

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	_Opt.cmd_meter = true
	_Opt.cmd_other_stacks = true
	_Opt.cmd_reset()
	Engine.physics_ticks_per_second = 60 * TICKS_MULT
	Engine.max_physics_steps_per_frame = 8 * TICKS_MULT
	Engine.time_scale = float(TICKS_MULT)
	_next_cut = WINDOW_MIN * 60.0
	print("  зонд qa_order_spam: %.0f мин, окно %.0f мин" % [MINUTES, WINDOW_MIN])

func _finish() -> void:
	if _done: return
	_done = true
	print("\n═════ КОНЕЦ qa_order_spam ═════")
	get_tree().quit()

func _sq_desc(sid: int) -> String:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return "отряд %d (нет)" % sid
	var d: Dictionary = sq
	var mem: Array = d["members"]
	var kind := "?"
	var st := -1
	for m in mem:
		if is_instance_valid(m) and m is Unit:
			kind = (m as Unit).stat_id
			st = int((m as Unit).state)
			break
	var role := ""
	if main.enemy_ai != null:
		for s in main.enemy_ai.squads:
			if int(s.get("sid", -1)) == sid:
				role = String(s.get("role", ""))
	return "отряд %d фр.%d %s×%d сост.%d %s" % [sid, int(d.get("faction", -1)), kind, mem.size(), st, role]

func _report() -> void:
	var clock: float = float(main._match_clock)
	print("\n── окно до %d:%02d ── приказов движения/атаки всего %d" % [int(clock / 60), int(clock) % 60, _Opt.cmd_total])
	var by_src: Dictionary = {}
	for r in _Opt.cmd_report():
		by_src[r[0]] = int(by_src.get(r[0], 0)) + int(r[3])
	var keys: Array = by_src.keys()
	keys.sort_custom(func(a, b): return int(by_src[a]) > int(by_src[b]))
	var mins: float = WINDOW_MIN
	for k in keys:
		print("  %-22s %6d  (%5.0f/мин)  переносов %5d  возвратов %4d" % [k, int(by_src[k]),
			float(by_src[k]) / mins, int(_Opt.cmd_shift.get(k, 0)), int(_Opt.cmd_flip.get(k, 0))])
	var rows: Array = _Opt.cmd_sid_report()
	print("  горячие отряды:")
	for r in rows.slice(0, 10):
		print("    %-18s %5d  %s" % [r[0], int(r[2]), _sq_desc(int(r[1]))])
	var st: Array = _Opt.cmd_stacks.keys()
	st.sort_custom(func(a, b): return int(_Opt.cmd_stacks[a]) > int(_Opt.cmd_stacks[b]))
	if not st.is_empty():
		print("  стеки без метки (выборка 1/7):")
		for k in st.slice(0, 10):
			print("    %4d  %s" % [int(_Opt.cmd_stacks[k]), k])
	var ce: Array = _Opt.cr_events.keys()
	if not ce.is_empty():
		ce.sort_custom(func(a, b): return (_Opt.cr_events[a] as PackedInt32Array)[0] > (_Opt.cr_events[b] as PackedInt32Array)[0])
		var g: PackedInt32Array = _Opt.cr_gaps
		print("  смыканий-событий %d в %d отрядах; интервал от прошлого <2с %d, 2-4 %d, 4-8 %d, 8-15 %d, 15-30 %d, 30+ %d; строй принят как есть (всего) %d" % [
			int(g[0] + g[1] + g[2] + g[3] + g[4] + g[5]), _Opt.cr_sids.size(), g[0], g[1], g[2], g[3], g[4], g[5], int(GameManager.formation_settles)])
		for k in ce.slice(0, 8):
			var a: PackedInt32Array = _Opt.cr_events[k]
			print("    смык %4d (бойцов %6d)  %s" % [a[0], a[1], k])
		var hs: Array = _Opt.cr_sids.keys()
		hs.sort_custom(func(a, b): return int(_Opt.cr_sids[a]) > int(_Opt.cr_sids[b]))
		for sid in hs.slice(0, 5):
			print("    смык-отряд %3d раз  %s" % [int(_Opt.cr_sids[sid]), _sq_desc(int(sid))])
		for sid in hs.slice(0, 2):
			var lg: Variant = _Opt.cr_log.get(sid)
			if lg != null:
				print("    хроника отряда %d:" % int(sid))
				for ln in (lg as PackedStringArray):
					print("      " + ln)
	var ea = main.enemy_ai
	if ea != null:
		print("  красный: погашено переизданий %d, повторов приказа бойцу пропущено %d, возвратов плана %d" % [
			int(ea.get("reissue_damped")), int(ea.get("order_skips")), int(ea.get("plan_flips"))])
		var pw: Dictionary = ea.get("plan_why")
		var ks: Array = pw.keys()
		ks.sort_custom(func(a, b): return int(pw[a]) > int(pw[b]))
		for k in ks.slice(0, 8):
			print("    план: %4d  %s" % [int(pw[k]), k])
		pw.clear()
	print("  перемирие: осталось %.0f с; отказов цели %d, выносов точки %d; ближе всех чужой к крепости %.1f м; потерь игрока за перемирие %d" % [
		GameManager.truce_left(), int(GameManager.get("truce_refusals")), int(GameManager.get("truce_pushouts")),
		_truce_min_d, _truce_losses])
	print("  красный: отрядов %d; орда: фаза %s; тик физики ср. %.2f мс" % [
		main.enemy_ai.squads.size() if main.enemy_ai != null else -1,
		str(main.goblin_ai.get("phase")) if main.goblin_ai != null else "-",
		float(_phys_usec) / 1000.0 / float(maxi(_phys_frames, 1))])
	_phys_usec = 0
	_phys_frames = 0
	_Opt.cmd_reset()

var _truce_min_d: float = 1e9
var _truce_losses: int = 0
var _loss0: int = -1
var _scan_t: int = 0

func _physics_process(_d: float) -> void:
	if main == null or _done:
		return
	_scan_t += 1
	if _scan_t % 120 != 0:
		return
	if GameManager.truce_left() <= 0.0:
		return
	var lost: int = GameManager.losses_of(Constants.FACTION_PLAYER)
	if _loss0 < 0:
		_loss0 = lost
	_truce_losses = lost - _loss0
	var c: Vector3 = Vector3.INF
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold():
			c = (b as Node3D).global_position
			break
	if not c.is_finite():
		return
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		var n = GameManager.army.nearest_of_side(c.x, c.z, f, 120.0)
		if n != null and is_instance_valid(n):
			var d: float = Vector2((n as Node3D).global_position.x - c.x, (n as Node3D).global_position.z - c.z).length()
			if d < _truce_min_d:
				_truce_min_d = d
				print("  [перемирие] чужой у крепости: %.1f м, %s фр.%d отряд %d, t=%.0f" % [d, (n as Unit).stat_id,
					(n as Unit).faction, (n as Unit).squad_id, float(main._match_clock)])

func _process(_delta: float) -> void:
	if main == null or _done:
		return
	if _Opt.tick_meter:
		pass
	var clock: float = float(main._match_clock)
	if clock >= _next_cut:
		_next_cut += WINDOW_MIN * 60.0
		_report()
	if clock >= MINUTES * 60.0:
		_finish()
