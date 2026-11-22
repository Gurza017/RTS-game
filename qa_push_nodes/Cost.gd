extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ЦЕНА УЗЛОВ СВАЛКИ (push_nodes) — A/B ЧЕРЕДОВАНИЕМ ПО tick_meter
## ═══════════════════════════════════════════════════════════════════════════
## ~4000 бойцов (по 66 отрядов × 30 на сторону: мечники и двуручники),
## бессмертные, в сплошной рубке по всей ширине фронта. Фазы по PHASE_FRAMES
## физкадров, база (push_nodes = false — прежний _sweep_mass) и правка
## подряд, порядок в раунде переворачивается (правило замера 3-4).
## Вердикта нет — измеритель. Запуск:
##   godot --headless --path . res://qa_push_nodes/Cost.tscn [-- rounds=6]

const _Opt := preload("res://scripts/perf_config.gd")

const PHASE_FRAMES := 120
const SQ_ACROSS := 22
const SQ_DEEP := 3
const MEN := 30
const COLS := 10
const GAP := 1.0

var main = null
var _all: Array = []
var _rounds: int = 6

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("rounds="):
			_rounds = int(String(a).substr(7))
	call_deferred("_run")
	var t := get_tree().create_timer(900.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 900 с")
		get_tree().quit())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(kind: String, fac: int, front: Vector3, dir_z: float) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(MEN):
		var p := front + Vector3((float(i % COLS) - float(COLS - 1) * 0.5) * GAP, 0.0,
			-dir_z * float(i / COLS) * GAP)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u.max_health = 1e9
		u.current_health = 1e9
		GameManager.add_to_squad(sid, u)
		_all.append(u)
	return sid

func _measure(on: bool) -> Array:
	_Opt.push_nodes = on
	await frames(30)
	_Opt.tick_reset()
	_Opt.sys_reset()
	_Opt.tick_meter = true
	_Opt.sys_meter = true
	await frames(PHASE_FRAMES)
	var ms: float = _Opt.tick_ms()
	_Opt.tick_meter = false
	_Opt.sys_meter = false
	# Хвост тика (_sweep_mass и узлы) лежит ВНЕ tick_meter — его часы t_mass
	# (sys_meter), весь физшаг GameManager — gm_physics
	var mass_tot := 0.0
	var mass_max := 0.0
	var phys_tot := 0.0
	for row in _Opt.sys_report():
		if String(row[0]) == "t_mass":
			mass_tot = float(row[1])
			mass_max = float(row[2])
		elif String(row[0]) == "gm_physics":
			phys_tot = float(row[1])
	return [ms, GameManager.push_nodes_n if on else 0, GameManager.mass_drift_squads,
		mass_tot / 1000.0 / float(PHASE_FRAMES), mass_max / 1000.0, phys_tot / 1000.0 / float(PHASE_FRAMES)]

func _run() -> void:
	seed(11)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	_Opt.truce_strict = false
	for n in get_tree().get_nodes_in_group("all_units"):
		(n as Node).queue_free()
	await frames(6)
	var fronts_p: Array = []
	var fronts_r: Array = []
	for row in range(SQ_DEEP):
		for c in range(SQ_ACROSS):
			var x: float = (float(c) - float(SQ_ACROSS - 1) * 0.5) * (float(COLS) * GAP + 0.8)
			var kind: String = "warrior" if (c + row) % 2 == 0 else "swordsman"
			var dz: float = 1.2 + float(row) * (float(MEN / COLS) * GAP + 1.5)
			var sp: int = _squad(kind, Constants.FACTION_PLAYER, Vector3(x, 0.0, -dz), 1.0)
			var sr: int = _squad(kind, Constants.FACTION_ENEMY, Vector3(x, 0.0, dz), -1.0)
			if row == 0:
				fronts_p.append(sp)
				fronts_r.append(sr)
	await frames(5)
	for i in range(fronts_p.size()):
		GameManager.squad_attack_squad(int(fronts_p[i]), int(fronts_r[i]), true)
		GameManager.squad_attack_squad(int(fronts_r[i]), int(fronts_p[i]), true)
	await frames(360)
	print("\n=== ЦЕНА push_nodes: A/B ЧЕРЕДОВАНИЕМ ===")
	print("  бойцов %d, отрядов %d, шардов %d, фаза %d физкадров, раундов %d" % [_all.size(),
		GameManager.squads.size(), _Opt.shards_for(GameManager.active_units()), PHASE_FRAMES, _rounds])
	var b_runs: Array = []
	var o_runs: Array = []
	var bm: Array = [0.0, 0.0, 0.0]
	var om: Array = [0.0, 0.0, 0.0]
	for r in range(_rounds):
		var b: Array
		var o: Array
		if r % 2 == 0:
			b = await _measure(false)
			o = await _measure(true)
		else:
			o = await _measure(true)
			b = await _measure(false)
		b_runs.append(float(b[0]))
		o_runs.append(float(o[0]))
		bm[0] += float(b[3]); bm[1] = maxf(float(bm[1]), float(b[4])); bm[2] += float(b[5])
		om[0] += float(o[3]); om[1] = maxf(float(om[1]), float(o[4])); om[2] += float(o[5])
		print("     масса (хвост) на физкадр: выкл %.3f мс (пик %.2f)  вкл %.3f мс (пик %.2f); весь физшаг GM выкл %.2f / вкл %.2f мс" % [
			b[3], b[4], o[3], o[4], b[5], o[5]])
		print("  раунд %d (%s): выкл %.3f мс  вкл %.3f мс  разница %+.3f мс  | узлов %d, сносимых отрядов выкл %d / вкл %d" % [
			r + 1, "выкл→вкл" if r % 2 == 0 else "вкл→выкл", b[0], o[0], float(o[0]) - float(b[0]),
			int(o[1]), int(b[2]), int(o[2])])
	var sb := 0.0
	var so := 0.0
	for v in b_runs: sb += float(v)
	for v in o_runs: so += float(v)
	sb /= float(maxi(1, b_runs.size()))
	so /= float(maxi(1, o_runs.size()))
	var nr: float = float(maxi(1, _rounds))
	print("  СРЕДНЕЕ tick_meter (обход бойцов + ядро): выкл %.3f мс, вкл %.3f мс, разница %+.3f мс" % [sb, so, so - sb])
	print("  СРЕДНЕЕ хвост массы на физкадр: выкл %.3f мс, вкл %.3f мс, разница %+.3f мс; пик такта выкл %.2f / вкл %.2f мс" % [
		bm[0] / nr, om[0] / nr, (om[0] - bm[0]) / nr, bm[1], om[1]])
	print("  СРЕДНЕЕ весь физшаг GameManager: выкл %.2f мс, вкл %.2f мс, разница %+.2f мс" % [bm[2] / nr, om[2] / nr, (om[2] - bm[2]) / nr])
	_Opt.push_nodes = true
	print("=== ЗОНД ЗАВЕРШЁН ===")
	get_tree().quit()
