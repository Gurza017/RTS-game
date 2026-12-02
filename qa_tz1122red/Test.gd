extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_tz1122red — ТРИ БАГА ПАРТИИ .exe 22.11.2026
## ═══════════════════════════════════════════════════════════════════════════
## A (horde_simple_steady): волна простого штаба орды с тактикой «feint» идёт
##   [A] к цели в 110 м, по дороге — заслон игрока. Свойства: полный отряд
##   (≥ 90 %) не уходит в отход; волна не уходит домой, пока отряды идут к
##   своим точкам; отряды доходят; дорога домой снимает [A] у командира.
## B (red_am_fit, am_lost_fit): отряд красного получает [A] простым штабом на
##   точку ЗА кромкой карты. Свойства: точка марша вписана в карту; приказов
##   хода не больше 3 на бойца за 30 с (было 10 — переиздание каждые 3 с);
##   отряд дошёл. Страховка командира: [A] в точку за краем в обход штаба —
##   точка заменяется серединой мест, приказы гаснут.
## C (red_store_near): у красного две кучки дальних делянок (по 5 рабочих)
##   в разных концах — место склада у одной из кучек (прежняя медиана —
##   между ними), второе место — у второй; потолок складов выше двух; цена
##   склада у красного та же, что у игрока.
## Запуск: godot --headless --path . res://qa_tz1122red/Test.tscn [-- only=a|b|c]

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _AICfg := preload("res://scripts/ai_start_army_limit.gd")
const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const G := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _only := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="):
			_only = s.substr(5)
	_Opt.horde_hq_simple = true
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_tz1122red: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	if _only == "" or _only == "a":
		await _block_a()
		_wipe()
		await pframes(5)
	if _only == "" or _only == "b":
		await _block_b()
		_wipe()
		await pframes(5)
	if _only == "" or _only == "c":
		_block_c()
	_finish()

## Снести всех бойцов прошлого блока смертью
func _wipe() -> void:
	for sid in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[sid]
		for m in (sq["members"] as Array).duplicate():
			if is_instance_valid(m) and not (m as Unit).is_dead():
				(m as Unit).take_damage(1.0e9, null)
	var sc = main.selection_manager.squad_commander()
	if sc != null:
		for sid2 in (sc.get("_am") as Dictionary).keys():
			sc.cancel_squad(int(sid2))

func _alive(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in ((sq as Dictionary)["members"] as Array):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c != Vector2.INF else Vector3.INF

# ─────────────────────────────────────────────────────────────────────────────
# A. ОРДА НЕ БРОСАЕТ [A]
# ─────────────────────────────────────────────────────────────────────────────
func _block_a() -> void:
	print("── A: волна простого штаба орды, тактика feint, заслон на пути ──")
	var sb = main.get("dev_sandbox")
	var gai = main.goblin_ai
	var sc = main.selection_manager.squad_commander()
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var fwd := Vector3(0, 0, -1)
	var side := Vector3(1, 0, 0)
	var start: Vector3 = c + Vector3(0, 0, 55.0)
	var target: Vector3 = c + Vector3(0, 0, -55.0)
	var blk: int = main._spawn_squad_block("spearman", P, c + Vector3(0, 0, 5.0), -fwd, side, 14, 7, 0.7)
	var mine_s: Array = []
	for i in range(4):
		mine_s.append(main._spawn_squad_block("goblin_spearman", G, start + Vector3(-24.0 + 16.0 * i, 0, 0), fwd, side, 24, 6, 0.8))
	await pframes(10)
	var w := {"id": 921, "tpl": "qa", "sids": mine_s.duplicate(), "name": "player_base",
		"pos": target, "node": null, "tactic": "feint", "stage": "march",
		"t0": gai.clock, "st_t": gai.clock, "men0": 96, "feint_done": false, "calm": 0.0,
		"pts": {}, "roles": {}, "dir": fwd, "track": {}}
	gai.waves.append(w)
	gai._deploy(w)
	var full: Dictionary = {}
	for s in mine_s:
		full[s] = _alive(int(s)).size()
	var full_retreat := 0
	var early_stage := ""
	var arrived_t := -1.0
	var frames := 0
	var dt := 0.5
	while frames < 60 * 100:
		await get_tree().physics_frame
		frames += 1
		gai._drain_orders()
		if frames % 30 == 0:
			gai.clock += dt
			gai._waves_tick(dt)
			# Полный отряд в отходе?
			for s in mine_s:
				var al: Array = _alive(int(s))
				if float(al.size()) < 0.9 * float(full[s]):
					continue
				for m in al:
					if (m as Unit).retreating:
						full_retreat += 1
						break
			var st: String = String(w.get("stage", ""))
			var far_n := 0
			var pts: Dictionary = (w.get("simple", {"pts": {}}) as Dictionary)["pts"]
			for s2 in mine_s:
				if _alive(int(s2)).is_empty() or not pts.has(s2):
					continue
				var cc: Vector3 = _centre(int(s2))
				if cc.x != INF and Vector2(cc.x - (pts[s2] as Vector3).x, cc.z - (pts[s2] as Vector3).z).length() > 25.0:
					far_n += 1
			if (st == "home" or st == "feint" or not gai.waves.has(w)) and far_n > 0 and early_stage == "":
				early_stage = "%s на %.0f с, вдали от точки %d отрядов" % [st, float(frames) / 60.0, far_n]
			if far_n == 0 and arrived_t < 0.0:
				arrived_t = float(frames) / 60.0
				break
	verdict("A1 полный отряд орды (≥ 90 %) не уходит в отход", full_retreat == 0, "замеров с отходом %d" % full_retreat)
	verdict("A2 волна не уходит домой/в ложный отход, пока отряды идут к точкам", early_stage == "",
		early_stage if early_stage != "" else "этап %s" % String(w.get("stage", "?")))
	verdict("A3 отряды дошли до своих точек у цели (25 м)", arrived_t > 0.0,
		"за %.0f с" % arrived_t if arrived_t > 0.0 else "не дошли за 100 с")
	verdict("A3б заслон на пути разбит", _alive(blk).size() < 14, "живых %d из 14" % _alive(blk).size())
	# Дорога домой снимает [A]
	for s3 in mine_s:
		if not _alive(int(s3)).is_empty():
			sc._register_am({int(s3): true}, target, false, false)
	if gai.waves.has(w):
		gai._wave_home(w)
	var am_left := 0
	for s4 in mine_s:
		if bool(sc.is_attack_moving(int(s4))):
			am_left += 1
	verdict("A4 дорога домой снимает [A] у командира", am_left == 0, "в режиме [A] осталось %d" % am_left)
	gai.waves.erase(w)

# ─────────────────────────────────────────────────────────────────────────────
# B. КРАСНЫЙ НЕ МЕЧЕТСЯ У НЕДОСТИЖИМОЙ ТОЧКИ
# ─────────────────────────────────────────────────────────────────────────────
func _moves_of(sid: int) -> int:
	var n := 0
	for r in _Opt.cmd_sid_report():
		if int(r[1]) == sid:
			n += int(r[2])
	return n

func _block_b() -> void:
	print("── B: [A] простого штаба красного на точку за кромкой карты ──")
	var sb = main.get("dev_sandbox")
	var ea = main.enemy_ai
	var sc = main.selection_manager.squad_commander()
	ea.hq.ai = ea
	var lim_z: float = float(GameManager.map_lim_z)
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var edge := Vector3(c.x, 0.0, lim_z - 30.0)
	main._clear_trees(edge + Vector3(0, 0, 10.0), 45.0)
	await pframes(3)
	var course := Vector3(0, 0, 1)
	var side := Vector3(1, 0, 0)
	var sid: int = main._spawn_squad_block("spearman", E, edge - course * 6.0, course, side, 60, 12, 0.9)
	await pframes(10)
	var sq := {"type": "spearman", "members": _alive(sid)}
	# Точка интереса под самой кромкой и сдвиг вбок — как рубеж у рудника
	var at := Vector3(c.x + 14.0, 0.0, lim_z + 22.0)
	_Opt.cmd_meter = true
	_Opt.cmd_reset()
	var dest: Vector3 = ea.hq._march_squad(sid, sq, at, course, _UCfg.STANCE_ATTACK, sc)
	var amd: Vector3 = sc.attack_move_dest(sid)
	verdict("B1 точка марша вписана в карту", amd.is_finite() and absf(amd.z) <= lim_z and absf(dest.z) <= lim_z,
		"точка (%.1f, %.1f), предел z %.1f" % [amd.x, amd.z, lim_z])
	await pframes(60 * 30)
	var n_men: int = maxi(_alive(sid).size(), 1)
	var per: float = float(_moves_of(sid)) / float(n_men)
	verdict("B2 приказов хода за 30 с — не больше 3 на бойца", per <= 3.0, "%.1f на бойца" % per)
	var cc: Vector3 = _centre(sid)
	var arrived: bool = not bool(sc.is_attack_moving(sid)) or (cc.x != INF and cc.distance_to(sc.attack_move_dest(sid)) <= 6.0)
	verdict("B3 отряд дошёл до вписанной точки", arrived,
		"центр (%.1f, %.1f), [A] %s" % [cc.x, cc.z, str(sc.is_attack_moving(sid))])
	# Страховка командира: [A] в обход штаба прямо за край
	_wipe()
	await pframes(5)
	var sid2: int = main._spawn_squad_block("spearman", E, edge - course * 6.0, course, side, 60, 12, 0.9)
	await pframes(10)
	var al2: Array = _alive(sid2)
	var far_pt := Vector3(c.x, 0.0, lim_z + 25.0)
	var slots: Array = []
	for i in range(al2.size()):
		slots.append(far_pt + side * (float(i % 12) - 5.5) * 0.9 - course * float(i / 12) * 0.9)
	GameManager.squad_set_formation(sid2, slots, course, false)
	sc._register_am({sid2: true}, far_pt, false, false)
	sc._march_to_slots(al2, slots, course, false)
	var fits0: int = int(sc.lost_fits)
	await pframes(60 * 15)
	_Opt.cmd_reset()
	await pframes(60 * 15)
	var per2: float = float(_moves_of(sid2)) / float(maxi(_alive(sid2).size(), 1))
	verdict("B4 недостижимая точка [A]: точка заменена серединой мест, приказы гаснут",
		int(sc.lost_fits) > fits0 and per2 <= 1.5,
		"замен %d, приказов на бойца за 15 с %.1f" % [int(sc.lost_fits) - fits0, per2])
	_Opt.cmd_meter = false

# ─────────────────────────────────────────────────────────────────────────────
# C. СКЛАД У СКОПЛЕНИЯ ДАЛЬНИХ ДЕЛЯНОК
# ─────────────────────────────────────────────────────────────────────────────
var _made: Array = []
func _tree_at(p: Vector3) -> ResourceNode:
	var t := ResourceNode.new()
	t.resource_type = Constants.RESOURCE_WOOD
	t.forest_kind = ResourceNode.FOREST_DECOR
	t.remaining = 500.0
	main.world_add(t)
	t.global_position = p
	_made.append(t)
	return t

func _worker_at(p: Vector3, gt: ResourceNode) -> Worker:
	var w: Worker = (Building.PRELOAD_SCENES["worker"] as PackedScene).instantiate()
	w.faction = E
	main.world_add(w)
	w.global_position = p
	w.set_tick(false)
	w.gather_target = gt
	_made.append(w)
	return w

func _block_c() -> void:
	print("── C: склад у скопления дальних делянок ──")
	var sb = main.get("dev_sandbox")
	var ea = main.enemy_ai
	if ea.main == null:
		ea.main = main
	if ea.eco.ai == null:
		ea.eco.ai = ea
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var home: Vector3 = GameManager.land_target(c + Vector3(-40.0, 0, -40.0))
	ea._home_pos = home
	var drop := Node3D.new()
	main.world_add(drop)
	drop.global_position = home
	GameManager.register_dropoff(E, drop)
	var ca: Vector3 = GameManager.land_target(home + Vector3(60.0, 0, 0))
	var cb: Vector3 = GameManager.land_target(home + Vector3(0, 0, 70.0))
	for i in range(5):
		var ta: ResourceNode = _tree_at(ca + Vector3(float(i) * 2.0 - 4.0, 0, 3.0))
		_worker_at(ca + Vector3(float(i) * 2.0 - 4.0, 0, 6.0), ta)
		var tb: ResourceNode = _tree_at(cb + Vector3(3.0, 0, float(i) * 2.0 - 4.0))
		_worker_at(cb + Vector3(6.0, 0, float(i) * 2.0 - 4.0), tb)
	var old_p: Vector3 = ea.eco._store_spot()
	var p1: Vector3 = ea.eco._store_spot_near()
	var da: float = Vector2(p1.x - ca.x, p1.z - ca.z).length() if p1.x != INF else INF
	var db: float = Vector2(p1.x - cb.x, p1.z - cb.z).length() if p1.x != INF else INF
	var od: float = INF
	if old_p.x != INF:
		od = minf(Vector2(old_p.x - ca.x, old_p.z - ca.z).length(), Vector2(old_p.x - cb.x, old_p.z - cb.z).length())
	print("  прежнее место склада: %s, до ближайшей кучки %.1f м (справка)" % [str(old_p), od])
	verdict("C1 место склада — у одной из кучек (≤ 14 м)", minf(da, db) <= 14.0,
		"до кучки A %.1f м, до B %.1f м" % [da, db])
	# Склад встал у первой кучки — второе место у второй
	var drop2 := Node3D.new()
	main.world_add(drop2)
	drop2.global_position = p1 if p1.x != INF else ca
	GameManager.register_dropoff(E, drop2)
	var p2: Vector3 = ea.eco._store_spot_near()
	var other: Vector3 = cb if da <= db else ca
	var d2: float = Vector2(p2.x - other.x, p2.z - other.z).length() if p2.x != INF else INF
	verdict("C2 второе место — у второй кучки (≤ 14 м)", d2 <= 14.0, "%.1f м" % d2)
	verdict("C3 потолок складов красного выше прежних двух", _AICfg.ECO_STOREHOUSES_NEAR > _AICfg.ECO_STOREHOUSES,
		"%d против %d" % [_AICfg.ECO_STOREHOUSES_NEAR, _AICfg.ECO_STOREHOUSES])
	var ce: Dictionary = GameManager.build_cost_for(E, "storehouse")
	var cp: Dictionary = GameManager.build_cost_for(P, "storehouse")
	verdict("C4 цена склада у красного — как у игрока", str(ce) == str(cp), "%s / %s" % [str(ce), str(cp)])
	GameManager.unregister_dropoff(E, drop)
	GameManager.unregister_dropoff(E, drop2)
	for n in _made:
		if is_instance_valid(n):
			(n as Node).queue_free()
	_made.clear()
