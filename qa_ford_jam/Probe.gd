extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЗАТОР У БРОДА» (жалоба: «пол-армии застревает и не может зайти в брод»)
## ═══════════════════════════════════════════════════════════════════════════
## Живая сцена Main (река, границы мира). Армия игрока (по умолчанию 22 отряда:
## 17 копейщиков, 3 лучника, 2 мечника) стоит на западном берегу в DIST м от
## входа в брод и получает [A] ОДНОЙ ГРУППОЙ тем же путём, что клик игрока
## (SelectionManager.order_at_world(dest, true)) в точку в BEYOND м за бродом.
##   foe=0 — берег за бродом пуст;
##   foe=1 — за выходом из брода стоит орда (GOB отрядов гоблинов-копейщиков);
##   foe=2 — та же орда идёт навстречу, ко входу в брод.
## Раз в 10 с: бойцов перешло / в русле / на своём берегу, отрядов перешло,
## отрядов «стоит у входа» (центр на своём берегу, сдвиг центра < 1.5 м за 5 с).
## По стоящим — ПОЧЕМУ: состояния, стойка, режим [A] и поля командира, признаки
## бойцов, ветка подхода (knob=profile_physics:1), точка хода и индекс маршрута.
## Запуск: godot --headless --path . res://qa_ford_jam/Probe.tscn --
##   [foe=0|1|2] [sq=22] [gob=10] [dist=50] [beyond=60] [dz=0] [sec=180]
##   [speed=2] [seed=7] [stance=defense] [gx=22 — орда в скольких м за выходом]
##   [clear=0 — лес партии не чистить] [flush=0 — очередь клика не досылать] [row=6 — отрядов в ряду]
##   [reclick=N — повторять клик [A] каждые N с] [depth=8 — шаг рядов отрядов в глубину, м:
##   troll=N — N троллей на своём берегу между армией и входом (thp=K — запас ×K);
##   depth=25 при row=5 — армия, растянутая на 100+ м (подкрепления тянутся от базы)] [dump=40,90] [knob=имя:значение]

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var FOE := 0
var SQ := 22
var GOB := 10
var DIST := 50.0
var BEYOND := 60.0
var DZ := 0.0
var SEC := 180.0
var SPEED := 2
var SEED := 7
var STANCE := ""
var DUMPS: Array = [40, 90]
var GX := 22.0
var CLEAR := 1
var FLUSH := 1
var ROW := 6
var RECLICK := 0.0
var DEPTH := 8.0
var TROLL := 0
var THP := 1.0
var _dest := Vector3.ZERO

var main = null
var sm = null
var sc = null
var ga = null
var _h_units: Array = []
var _h_sids: Array = []
var _g_units: Array = []
var _g_sids: Array = []
var _done := false
var _band := 12.5
var _jm = null

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"foe": FOE = int(kv[1])
			"sq": SQ = maxi(int(kv[1]), 1)
			"gob": GOB = maxi(int(kv[1]), 1)
			"dist": DIST = float(kv[1])
			"beyond": BEYOND = float(kv[1])
			"dz": DZ = float(kv[1])
			"sec": SEC = float(kv[1])
			"speed": SPEED = maxi(int(kv[1]), 1)
			"seed": SEED = int(kv[1])
			"stance": STANCE = kv[1]
			"gx": GX = float(kv[1])
			"clear": CLEAR = int(kv[1])
			"flush": FLUSH = int(kv[1])
			"row": ROW = maxi(int(kv[1]), 1)
			"reclick": RECLICK = float(kv[1])
			"depth": DEPTH = float(kv[1])
			"troll": TROLL = int(kv[1])
			"thp": THP = float(kv[1])
			"dump":
				DUMPS = []
				for s in kv[1].split(","):
					DUMPS.append(int(s))
	call_deferred("_run")
	get_tree().create_timer(1500.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 1500 с стены")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn_unit(uid: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = P
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _h_squad(uid: String, at: Vector3) -> void:
	var n: int = maxi(_UCfg.squad_size(uid), 1)
	var cols := 10
	var gap := 0.7
	var sid: int = GameManager.new_squad(P, uid)
	for i in range(n):
		var p := Vector3(at.x - float(i / cols) * gap, 0.0, at.z + (float(i % cols) - float(cols - 1) * 0.5) * gap)
		GameManager.add_to_squad(sid, _spawn_unit(uid, p))
	for m in (GameManager.squads[sid]["members"] as Array):
		_h_units.append(m)
	_h_sids.append(sid)

func _g_squad(base: Vector3) -> void:
	var uid := "goblin_spearman"
	var scene: PackedScene = Building.PRELOAD_SCENES.get(uid)
	var n: int = int(_GobCfg.SQUAD_SIZE.get(uid, 20))
	var sid: int = GameManager.new_squad(G, uid)
	for k in range(n):
		var u: Unit = main._horde_one(scene, sid, k, n, base)
		if u != null:
			_g_units.append(u)
	if ga != null:
		ga._set_horde_formation(sid, base, n, Vector3(-1.0, 0.0, 0.0))
	_g_sids.append(sid)

func _alive(list: Array) -> Array:
	var out: Array = []
	for u in list:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _members(sid: int) -> Array:
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return []
	return _alive((raw as Dictionary)["members"] as Array)

func _run() -> void:
	seed(SEED)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	await pframes(30)
	GameManager.truce_override = 0
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "raid_manager", "lair_director", "goblin_reserve",
			"enemy_guard", "goblin_ai"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd) and nd is Node:
			(nd as Node).process_mode = Node.PROCESS_MODE_DISABLED
	ga = main.goblin_ai
	sm = main.selection_manager
	sc = sm.squad_commander()
	GameManager.world_bounds_enabled = true
	GameManager.pop_limit_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	# Чужие и дикие — прочь со всей карты
	for raw in get_tree().get_nodes_in_group("all_units"):
		if raw != null and is_instance_valid(raw) and raw is Unit and not (raw as Unit).is_dead():
			(raw as Unit).take_damage(1e12)
	await pframes(6)
	var fz: float = float(main.FORD_Z)
	var ax: float = main.river_x(fz)
	_band = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	var entry_x: float = ax - _band
	if CLEAR == 1:
		main._clear_area_of_resources(Vector3(entry_x - DIST - 20.0, 0.0, fz + DZ), 75.0)
		main._clear_area_of_resources(Vector3(ax, 0.0, fz), 50.0)
		main._clear_area_of_resources(Vector3(ax + _band + BEYOND, 0.0, fz), 75.0)
	else:
		# Лес партии остаётся; чистится только площадка самой армии
		main._clear_area_of_resources(Vector3(entry_x - DIST - 20.0, 0.0, fz + DZ), 45.0)
	await pframes(4)
	# ── Армия игрока: ряды по 6 отрядов, копья впереди, мечи и луки сзади ──
	var list: Array = []
	var n_arch: int = 3 if SQ >= 8 else 0
	var n_war: int = 2 if SQ >= 8 else 0
	for _i in range(SQ - n_arch - n_war):
		list.append("spearman")
	for _i in range(n_war):
		list.append("warrior")
	for _i in range(n_arch):
		list.append("archer")
	var per_row := ROW
	var i := 0
	while i < list.size():
		var row_n: int = mini(per_row, list.size() - i)
		for j in range(row_n):
			var at := Vector3(entry_x - DIST - float(i / per_row) * DEPTH, 0.0,
				fz + DZ + (float(j) - float(row_n - 1) * 0.5) * 9.0)
			_h_squad(String(list[i + j]), at)
		i += row_n
	# ── Орда за бродом ──────────────────────────────────────────────────────
	if FOE > 0:
		var rows: int = 2
		var per: int = int(ceil(float(GOB) / float(rows)))
		for k in range(GOB):
			var r: int = k / per
			var c: int = k % per
			var in_row: int = mini(per, GOB - r * per)
			var gp := Vector3(ax + _band + GX + float(r) * 12.0, 0.0, fz + (float(c) - float(in_row - 1) * 0.5) * 11.0)
			_g_squad(GameManager.land_target(gp))
	# ── Тролли на СВОЁМ берегу между армией и входом (troll=N, запас ×thp) ──
	for k in range(TROLL):
		var tp := Vector3(entry_x - DIST * 0.45, 0.0, fz + DZ + (float(k) - float(TROLL - 1) * 0.5) * 12.0)
		var tr: Unit = Building.PRELOAD_SCENES["troll"].instantiate()
		tr.faction = G
		main.world_add(tr)
		tr.global_position = Vector3(tp.x, GameManager.get_terrain_height(tp.x, tp.z), tp.z)
		tr.sync_row()
		tr.post_pos = tr.global_position
		tr.max_health *= THP
		tr.current_health = tr.max_health
		GameManager.add_to_squad(GameManager.new_squad(G, "troll"), tr)
		_g_units.append(tr)
	await pframes(30)
	var men: Array = _alive(_h_units)
	if STANCE != "":
		sm.select_units(men)
		sm.set_selection_stance(STANCE)
		await pframes(20)
	print("  зонд qa_ford_jam: foe=%d, отрядов %d (бойцов %d) в %.0f м от входа (x=%.1f), dz=%.0f; орда %d отрядов (%d голов); брод x=%.1f z=%.1f, полуширина %.0f" % [
		FOE, _h_sids.size(), men.size(), DIST, entry_x, DZ, _g_sids.size(), _alive(_g_units).size(), ax, fz, float(main.FORD_HALF)])
	sm.select_units(men)
	await pframes(2)
	var dest := Vector3(ax + _band + BEYOND, 0.0, fz + DZ * 0.3)
	var ok: bool = sm.order_at_world(dest, true)
	if FLUSH == 1 and sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	_dest = dest
	print("  [A] в %s: принят=%s, отрядов в режиме %d из %d" % [str(dest), str(ok), int(sc.active_count), _h_sids.size()])
	if FOE == 2:
		for u in _alive(_g_units):
			var gu := u as Unit
			gu.command_move(GameManager.land_target(Vector3(entry_x - 10.0, 0.0, gu.global_position.z * 0.6)))
	_jm = load("res://qa_ford_jam/JamMeter.gd").new()
	_jm.setup(main, sc, _h_units, _h_sids, _g_units)
	Engine.physics_ticks_per_second = 60 * SPEED
	Engine.max_physics_steps_per_frame = 2
	Engine.time_scale = float(SPEED)
	var t := 0.0
	while t < SEC:
		await pframes(300)
		t += 5.0
		if RECLICK > 0.0 and fmod(t, RECLICK) < 0.01:
			# Повторный клик [A] тем же выделением в ту же точку (игрок «дожимает»)
			sm.select_units(_alive(_h_units))
			sm.order_at_world(_dest, true)
			if FLUSH == 1 and sm.has_method("order_queue_flush"):
				sm.order_queue_flush()
		_jm.sample(t)
		if int(t) % 10 == 0:
			_jm.line(t)
		if DUMPS.has(int(t)):
			_jm.dump(t)
	_jm.dump(t)
	_finish()
func _finish() -> void:
	if _done:
		return
	_done = true
	if _jm != null:
		_jm.summary("foe=%d" % FOE)
	get_tree().quit()
