extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_FORD_FRONT — армия через брод фронтом, а не «кишкой» (ТЗ 12.11.2026,
## п. 2). Headless. Группа SQUADS отрядов по MEN копейщиков выделена и послана
## ОДНИМ ПКМ игрока (sm.order_at_world) с берега на берег; старт в стороне от
## брода по Z, как в партии. Меряется в динамике:
##   ширина  — габарит по Z тех, кто сейчас в полосе русла (медиана по кадрам,
##             где в полосе ≥ BAND_MIN человек), против проходимой ширины брода;
##   время   — от первого вошедшего в полосу до последнего вышедшего;
##   вода    — худший кадр: людей в глубокой воде (is_water);
##   застрял — в полосе русла и не сдвинулся на 0.5 м за 3 с.
##   C1 перешли все (≥ 95 %);  C2 ширина ≥ WIDTH_FRAC брода;
##   C3 застрявших в воде нет;  C4 в глубокой воде никого.
## Запуск: godot --headless --path . res://qa_ford_front/Test.tscn [-- squads=6 men=30 dz=40]

const _Opt := preload("res://scripts/perf_config.gd")
const BAND_MIN := 30
const WIDTH_FRAC := 0.5
const LIMIT_SEC := 150.0

var main = null
var sm = null
var _pass := 0
var _fail := 0
var _log: Array = []
var SQUADS := 6
var MEN := 30
var DZ := 40.0
## ai=1 — приказ каждому отряду отдельно (как ИИ/орда), без группового ПКМ
var AI := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("squads="):
			SQUADS = int(s.substr(7))
		elif s.begins_with("men="):
			MEN = int(s.substr(4))
		elif s.begins_with("dz="):
			DZ = float(s.substr(3))
		elif s == "ai=1":
			AI = true
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_ford_front: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sm = main.selection_manager
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.world_bounds_enabled = true
	var z0: float = main.FORD_Z + main.FORD_HALF + DZ
	var ax: float = main.river_x(z0)
	var off: float = main.RIVER_HALF_W + main.RIVER_BANK + 25.0
	# Площадка чистится: чужие и деревья у брода и обоих стартов
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and Vector2((u as Node3D).global_position.x - ax,
				(u as Node3D).global_position.z - (main.FORD_Z + z0) * 0.5).length() < 120.0:
			(u as Unit).take_damage(1.0e9, null)
	await pframes(4)
	# Отряды блоком: SQUADS по Z, каждый 6 колонн × MEN/6 шеренг
	var sids: Array = []
	var all: Array = []
	var cols := 6
	for s in range(SQUADS):
		var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "spearman")
		sids.append(sid)
		var zc: float = z0 + (float(s) - float(SQUADS - 1) * 0.5) * 6.0
		for i in range(MEN):
			var px: float = ax - off - float(i / cols) * 1.0
			var pz: float = zc + (float(i % cols) - 2.5) * 0.9
			var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
			u.faction = Constants.FACTION_PLAYER
			main.world_add(u)
			u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
			u.sync_row()
			GameManager.add_to_squad(sid, u)
			all.append(u)
	await pframes(20)
	sm.selected_units = []
	for u in all:
		(u as Unit).set_selected(true)
		sm.selected_units.append(u)
	sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var dest := Vector3(ax + off, 0.0, z0)
	if AI:
		# Как ИИ: каждому отряду своя точка (блок поперёк курса), строй переносится целиком
		for s in range(SQUADS):
			var sid: int = int(sids[s])
			var c0: Vector2 = GameManager.squad_centre_xz(sid)
			var goal_s := Vector3(dest.x, 0.0, z0 + (float(s) - float(SQUADS - 1) * 0.5) * 8.0)
			for m in (GameManager.squads[sid]["members"] as Array):
				var pu: Vector3 = (m as Unit).global_position
				(m as Unit).command_move(GameManager.land_target(Vector3(goal_s.x + pu.x - c0.x, 0.0, goal_s.z + pu.z - c0.y)))
	else:
		sm.order_at_world(dest, false)
	var band: float = main.RIVER_HALF_W + main.RIVER_BANK
	var usable: float = 2.0 * (main.FORD_HALF - main.FORD_LANE_MARGIN)
	var widths: Array = []
	var t := 0.0
	var t_in := -1.0
	var t_out := -1.0
	var wet_max := 0
	var stuck_max := 0
	var last_pos: Dictionary = {}
	var last_t := 0.0
	var crossed := 0
	while t < LIMIT_SEC:
		await pframes(15)
		t += 0.25
		var zs: Array = []
		var wet := 0
		var in_band := 0
		crossed = 0
		var stuck := 0
		var snap := t - last_t >= 3.0
		for u in all:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var p: Vector3 = (u as Unit).global_position
			var rx: float = main.river_x(p.z)
			if p.x > rx + band:
				crossed += 1
			if absf(p.x - rx) < band:
				in_band += 1
				zs.append(p.z)
				if main.is_water(p.x, p.z):
					wet += 1
				if snap:
					var lp: Variant = last_pos.get(u.get_instance_id())
					if lp != null and Vector2(p.x - (lp as Vector3).x, p.z - (lp as Vector3).z).length() < 0.5:
						stuck += 1
			if snap:
				last_pos[u.get_instance_id()] = p
		if snap:
			last_t = t
			stuck_max = maxi(stuck_max, stuck)
		wet_max = maxi(wet_max, wet)
		if in_band > 0 and t_in < 0.0:
			t_in = t
		if in_band >= BAND_MIN:
			zs.sort()
			widths.append(float(zs[zs.size() - 1]) - float(zs[0]))
		if t_in >= 0.0 and in_band == 0 and crossed >= all.size() * 95 / 100:
			t_out = t
			break
	widths.sort()
	var wmed: float = float(widths[widths.size() / 2]) if not widths.is_empty() else 0.0
	var wmin: float = float(widths[0]) if not widths.is_empty() else 0.0
	print("\n  %d отрядов × %d, брод проходим на %.1f м" % [SQUADS, MEN, usable])
	print("  ширина фронта в русле: медиана %.1f м, минимум %.1f м (кадров %d)" % [wmed, wmin, widths.size()])
	print("  переправа: %.1f с (вход %.1f, выход %.1f), перешли %d из %d" % [
		(t_out - t_in) if t_out > 0.0 else -1.0, t_in, t_out, crossed, all.size()])
	print("  в глубокой воде худший кадр %d, застрявших в русле (3 с без сдвига) худший %d" % [wet_max, stuck_max])
	verdict("C1 перешли все (≥ 95 %)", crossed >= all.size() * 95 / 100, "%d из %d" % [crossed, all.size()])
	verdict("C2 фронт в русле ≥ %.0f %% проходимой ширины брода" % (WIDTH_FRAC * 100.0),
		wmed >= usable * WIDTH_FRAC, "медиана %.1f м из %.1f" % [wmed, usable])
	verdict("C3 застрявших в русле нет (≤ 2)", stuck_max <= 2, "%d" % stuck_max)
	verdict("C4 в глубокой воде никого (≤ 1)", wet_max <= 1, "%d" % wet_max)
	_finish()
