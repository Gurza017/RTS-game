extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «СПАМ КРАСНОГО» В ФАЗЕ ВОЙНЫ (ТЗ 13.11.2026, аудит перед сценариями)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main со всеми ИИ, но БЕЗ мирной фазы красного: перемирие снято
## (truce_override 0), мир красного окончен, на базу красного выведено
## RED_SQUADS отрядов (та же раскладка родов, что в лимитах), склад красного
## полон — он строит и нанимает. Игроку раз в WAVE_SEC выходят по 2 отряда в
## 40 м перед рубежом красного и идут на него: красный воюет всё окно замера.
## РАЗ В ИГРОВУЮ МИНУТУ — срез ТОЛЬКО по красному:
##   • приказы бойцам красного по источникам (cmd_meter: red:<роль>, cohesion,
##     close_ranks, other…) — в минуту и «!!!» ≥ 60/мин (раз в секунду);
##   • подсистемы ИИ (sys_meter: red_ai, ai_*, home_guard) — мс и ВЫЗОВЫ за
##     минуту, «!!!» — вызовов больше кадров (чаще раза в кадр) или ≥ 60/мин у
##     такта решений;
##   • A* по классам (nav_req_class) и всего; переизданий плана/погашено.
## Вердиктов нет — измеритель; база и правка гоняются ПОСЛЕДОВАТЕЛЬНО.
## Запуск: godot --headless --path . res://qa_red_scenarios/Probe.tscn -- minutes=8 [speed=4] [skip=1]
##   skip — сколько первых минут не печатать (разгон)

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const R := Constants.FACTION_ENEMY
const P := Constants.FACTION_PLAYER
const WAVE_SEC := 75.0
const RED_ROSTER := ["spearman", "spearman", "spearman", "spearman", "spearman", "spearman",
	"archer", "archer", "archer", "archer", "warrior", "warrior", "warrior", "warrior",
	"swordsman", "horseman"]
const PLAYER_WAVE := ["spearman", "archer"]

var MINUTES := 8.0
var SPEED := 2
var SKIP := 1
var main = null
var ai = null
var _done := false
var _t0_clock := 0.0
var _next_min := 1
var _next_wave := 0.0
var _frames := 0
var _nav0: Dictionary = {}
var _navb0 := 0
var _plan0 := 0
var _damp0 := 0
var _skip0 := 0
var _agg: Dictionary = {}       # источник → приказов за всё окно (после skip)
var _agg_sys: Dictionary = {}   # подсистема → [usec, calls]
var _agg_min := 0
var _waves := 0
var _red_prev := 0
var _spk: Array = [0, 0, 0]        # кадров красного ≥4 / ≥8 / ≥16 мс за минуту
var _agg_spk: Array = [0, 0, 0]
var _agg_think := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="): MINUTES = float(s.substr(8))
		elif s.begins_with("speed="): SPEED = maxi(int(s.substr(6)), 1)
		elif s.begins_with("skip="): SKIP = int(s.substr(5))
	call_deferred("_run")
	get_tree().create_timer(3600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	_summary()
	print("\n═════ КОНЕЦ qa_red_scenarios/Probe ═════")
	get_tree().quit()

func _spawn_squad(uid: String, fac: int, at: Vector3, face: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var n: int = _UCfg.squad_size(uid)
	var cols := 10
	var right := Vector3(-face.z, 0.0, face.x)
	var men: Array = []
	for i in range(n):
		var p: Vector3 = at + right * ((float(i % cols) - 4.5) * 0.7) - face * (float(i / cols) * 0.7)
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	await pframes(6)
	ai = main.enemy_ai
	GameManager.truce_override = 0
	ai._peace_over = true
	var castle: Castle = ai._find_castle()
	if castle == null:
		print("  нет крепости красного")
		_finish()
		return
	for res in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(R, res, 20000.0)
	var front: Vector3 = ai._defense_course(castle)
	var right := Vector3(-front.z, 0.0, front.x)
	var c0: Vector3 = castle.global_position + front * 22.0
	for i in range(RED_ROSTER.size()):
		var col: int = i % 4
		var row: int = i / 4
		var p: Vector3 = c0 + right * ((float(col) - 1.5) * 12.0) + front * (float(row) * 9.0)
		_spawn_squad(String(RED_ROSTER[i]), R, GameManager.land_target(p), front)
	print("  зонд: %.0f мин ×%d, красному %d отрядов, волна игрока раз в %.0f с, сценарий %s" % [
		MINUTES, SPEED, RED_ROSTER.size(), WAVE_SEC, str(ai.get("scenario_name"))])
	_Opt.cmd_meter = true
	_Opt.cmd_other_stacks = true
	_Opt.sys_meter = true
	_Opt.cmd_reset()
	_Opt.sys_reset()
	Engine.physics_ticks_per_second = 60 * SPEED
	# 7 тактов на кадр: шаг часов ИИ ≤ 0.47 с (GameClockStep отбрасывает разрыв > 0.5 с —
	# на ×4 и низком FPS ИИ иначе пропускает такты размышления)
	Engine.max_physics_steps_per_frame = 7 * SPEED
	Engine.time_scale = float(SPEED)
	_t0_clock = Unit.game_sec
	_next_wave = 30.0
	_nav0 = GameManager.nav_req_class.duplicate()
	_navb0 = GameManager.nav_routes_built
	_plan0 = int(ai.plan_issues)
	_damp0 = int(ai.reissue_damped)
	_skip0 = int(ai.order_skips)

func _player_wave() -> void:
	var castle: Castle = ai._find_castle()
	if castle == null:
		return
	var rc: Vector3 = ai._defense_center(castle)
	var front: Vector3 = ai._defense_course(castle)
	var at: Vector3 = GameManager.land_target(rc + front * 40.0)
	var k := 0
	for uid in PLAYER_WAVE:
		var right := Vector3(-front.z, 0.0, front.x)
		var men: Array = _spawn_squad(String(uid), P, GameManager.land_target(at + right * (float(k) - 0.5) * 12.0), -front)
		k += 1
		for m in men:
			(m as Unit).set_stance(_UCfg.STANCE_ATTACK)
			(m as Unit).command_move(rc, true)
	_waves += 1

func _red_sid(sid: int) -> bool:
	var sq: Variant = GameManager.squads.get(sid)
	return sq != null and int((sq as Dictionary).get("faction", -1)) == R

func _process(_d: float) -> void:
	if main == null or _done or ai == null:
		return
	_frames += 1
	# Пики кадра красного: разность копилки red_ai за кадр (sys_meter)
	var acc: int = int(_Opt._sys_usec.get("red_ai", 0))
	var dfr: int = acc - _red_prev
	_red_prev = acc
	if dfr >= 4000: _spk[0] += 1
	if dfr >= 8000: _spk[1] += 1
	if dfr >= 16000: _spk[2] += 1
	var t: float = Unit.game_sec - _t0_clock
	if t >= _next_wave:
		_next_wave += WAVE_SEC
		_player_wave()
	if t >= float(_next_min) * 60.0:
		_report(_next_min)
		_next_min += 1
	if t >= MINUTES * 60.0:
		_finish()

func _report(minute: int) -> void:
	var counted: bool = minute > SKIP
	print("\n── минута %d (кадров %d, волн игрока %d) ──" % [minute, _frames, _waves])
	# Приказы бойцам красного по источникам
	var by_src: Dictionary = {}
	var red_total := 0
	for r in _Opt.cmd_sid_report():
		var sid: int = int(r[1])
		if not _red_sid(sid):
			continue
		var src: String = String(r[0])
		by_src[src] = int(by_src.get(src, 0)) + int(r[2])
		red_total += int(r[2])
	var keys: Array = by_src.keys()
	keys.sort_custom(func(a, b): return int(by_src[a]) > int(by_src[b]))
	var sqn := 0
	for s in ai.squads:
		sqn += 1
	print("  ПРИКАЗЫ бойцам красного: %d за минуту, отрядов ИИ %d" % [red_total, sqn])
	for k in keys:
		var n: int = int(by_src[k])
		print("    %-22s %6d/мин  %5.1f/с%s" % [k, n, float(n) / 60.0, "  !!!" if n >= 60 * 10 else ""])
		if counted:
			_agg[k] = int(_agg.get(k, 0)) + n
	# Горячие отряды красного
	var hot: Array = []
	for r in _Opt.cmd_sid_report():
		if _red_sid(int(r[1])):
			hot.append(r)
	for r in hot.slice(0, 5):
		print("    горячий: %-18s отряд %d — %d/мин" % [r[0], int(r[1]), int(r[2])])
	# Подсистемы
	print("  ПОДСИСТЕМЫ ИИ (мс за минуту, вызовов):")
	for r in _Opt.sys_report():
		var b: String = String(r[0])
		if not (b.begins_with("red") or b.begins_with("ai_") or b == "home_guard"):
			continue
		var calls: int = int(r[3])
		var mark: String = ""
		if calls > _frames:
			mark = "  !!! чаще кадра"
		elif b != "red_ai" and b != "home_guard" and calls >= 60:
			mark = "  !!! ≥1/с"
		print("    %-28s %8.2f мс  макс %6.2f  вызовов %6d%s" % [b, float(r[1]) / 1000.0, float(r[2]) / 1000.0, calls, mark])
		if counted:
			var a: Array = _agg_sys.get(b, [0, 0])
			a[0] = int(a[0]) + int(r[1])
			a[1] = int(a[1]) + calls
			_agg_sys[b] = a
	# Навигация
	var nav_line := ""
	for k in GameManager.nav_req_class:
		var d: int = int(GameManager.nav_req_class[k]) - int(_nav0.get(k, 0))
		if d > 0:
			nav_line += " %s %d" % [k, d]
	print("  A*: построено %d;%s" % [GameManager.nav_routes_built - _navb0, nav_line])
	print("  план: переизданий %d, погашено %d, повторов бойцу пропущено %d" % [
		int(ai.plan_issues) - _plan0, int(ai.reissue_damped) - _damp0, int(ai.order_skips) - _skip0])
	print("  план: тот же план пропущен %d (всего), рейд/вылазка без переиздания %d (всего)" % [
		int(ai.same_plan_skips), int(ai.mission_skips)])
	var roles: Dictionary = {}
	for s in ai.squads:
		var rl: String = String((s as Dictionary).get("role", "?"))
		roles[rl] = int(roles.get(rl, 0)) + 1
	var st: Array = _Opt.cmd_stacks.keys()
	st.sort_custom(func(a, b): return int(_Opt.cmd_stacks[a]) > int(_Opt.cmd_stacks[b]))
	for k in st.slice(0, 6):
		print("    стек (все стороны, 1/7) %4d  %s" % [int(_Opt.cmd_stacks[k]), k])
	var pw: Dictionary = ai.plan_why
	var pk: Array = pw.keys()
	pk.sort_custom(func(a, b): return int(pw[a]) > int(pw[b]))
	for k in pk.slice(0, 12):
		print("    план: %4d  %s" % [int(pw[k]), k])
	pw.clear()
	print("  роли: %s; последний рубеж %s, отвоевать центр %s, ответный удар %s, волна %s; последнее: %s" % [
		str(roles), str(ai.last_stand), str(ai.recap_center), str(ai.retaliation_active()), str(ai._wave_out),
		ai.last_action.left(160)])
	var thinks: int = 0
	for r2 in _Opt.sys_report():
		if String(r2[0]) == "ai_regroup":
			thinks = int(r2[3])
	print("  ПИКИ кадра красного: ≥4 мс %d, ≥8 мс %d, ≥16 мс %d кадров; тактов размышления %d" % [_spk[0], _spk[1], _spk[2], thinks])
	if counted:
		_agg_min += 1
		_agg_think += thinks
		for i in range(3):
			_agg_spk[i] += _spk[i]
	_spk = [0, 0, 0]
	_red_prev = 0
	_nav0 = GameManager.nav_req_class.duplicate()
	_navb0 = GameManager.nav_routes_built
	_plan0 = int(ai.plan_issues)
	_damp0 = int(ai.reissue_damped)
	_skip0 = int(ai.order_skips)
	_frames = 0
	_Opt.cmd_reset()
	_Opt.sys_reset()

func _summary() -> void:
	var m: float = float(maxi(_agg_min, 1))
	print("\n═════ СВОДКА за %d мин (без первых %d) — среднее в минуту ═════" % [_agg_min, SKIP])
	var keys: Array = _agg.keys()
	keys.sort_custom(func(a, b): return int(_agg[a]) > int(_agg[b]))
	for k in keys:
		print("  СВОДКА приказы %-22s %8.1f/мин  %5.2f/с" % [k, float(_agg[k]) / m, float(_agg[k]) / m / 60.0])
	print("  СВОДКА пики кадра красного ≥4/≥8/≥16 мс: %.1f / %.1f / %.1f кадров в мин; тактов %.1f в мин" % [
		float(_agg_spk[0]) / m, float(_agg_spk[1]) / m, float(_agg_spk[2]) / m, float(_agg_think) / m])
	var sk: Array = _agg_sys.keys()
	sk.sort_custom(func(a, b): return int(_agg_sys[a][0]) > int(_agg_sys[b][0]))
	for k in sk:
		var a: Array = _agg_sys[k]
		print("  СВОДКА система %-28s %8.2f мс/мин  вызовов %8.1f/мин" % [k, float(a[0]) / 1000.0 / m, float(a[1]) / m])
