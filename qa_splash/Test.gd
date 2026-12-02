extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: БРЫЗГИ НА ВОДЕ И ВСПЛЕСКИ ПОРОЗНЬ (ТЗ 27.11.2026, ручка splash_on_water)
## ═══════════════════════════════════════════════════════════════════════════
##   A. Трое сброшены в реку в одном кадре: точка брызг каждого — на воде, и
##      весь круг брызг над водой (а не на каменной кромке), брызги разнесены
##   B. Звук: первый всплеск сразу, остальные — очередью, каждый в своей точке;
##      через 0.7 с все три прозвучали
##   C. Ручка снята — прежнее: брызги в точке кромки, один звук на кадр
## Ожидание по стенным часам — очередь звука идёт по Time.get_ticks_msec.
## Запуск: godot --headless --path . res://qa_splash/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _bank: Vector3 = Vector3.ZERO
var _z0: float = -70.0

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(240.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func wall_wait(ms: int) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_splash: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _find_bank(z0: float) -> Vector3:
	var x: float = main.river_x(z0)
	var steps := 0
	while main.is_water(x, z0) and steps < 400:
		x += 0.1
		steps += 1
	x -= 0.1
	steps = 0
	while main.is_water(x, z0) and steps < 20:
		x += 0.01
		steps += 1
	return Vector3(x, 0.0, z0)

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Трое на кромке, каждого «сбросило» на 0.3 м в воду по −X — как разлёт натиска
func _three() -> Array:
	var men: Array = []
	for i in range(3):
		var u := _spawn("spearman", P, _bank + Vector3(0.15, 0.0, (float(i) - 1.0) * 0.6))
		u.set_tick(false)
		men.append(u)
	return men

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	AudioManager.sfx_trace = true
	if main.has_method("river_dx"):
		var best: float = 1e9
		var zz: float = -112.0
		while zz <= -40.0:
			var sl: float = absf(float(main.river_dx(zz)))
			if sl < best:
				best = sl
				_z0 = zz
			zz += 1.0
	_bank = _find_bank(_z0)
	main._clear_area_of_resources(_bank, 30.0)
	_purge_wild(_bank, 60.0)
	await pframes(5)
	print("  кромка x=%.2f z=%.1f, ручка splash_on_water=%s" % [_bank.x, _bank.z, str(_Opt.splash_on_water)])

	# ── A/B: ручка включена ──
	_Opt.splash_on_water = true
	var men: Array = _three()
	await pframes(3)
	var pts: Array = []
	for u in men:
		var at: Vector3 = (u as Unit).global_position + Vector3(-0.3, 0.0, 0.0)
		pts.append((u as Unit)._splash_point(at, 3.0))
	var a0: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	var q0: int = AudioManager.splash_queued
	for u in men:
		var at2: Vector3 = (u as Unit).global_position + Vector3(-0.3, 0.0, 0.0)
		(u as Unit).drown(at2)
	var a1: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	print("\n── A. Брызги на воде ──")
	var on_water := true
	var full := true
	var off_edge := true
	var info: Array = []
	for p in pts:
		var pp: Vector3 = p
		on_water = on_water and main.is_water(pp.x, pp.z)
		full = full and main.is_water(pp.x - 3.0 * 0.45, pp.z)
		off_edge = off_edge and pp.x < _bank.x - 1.0
		info.append("(%.2f, %.2f)" % [pp.x, pp.z])
	verdict("A1 точка брызг каждого — на воде", on_water, str(info))
	verdict("A2 круг брызг целиком над водой (полрадиуса дальше — тоже вода)", full)
	verdict("A3 брызги отошли от кромки больше чем на 1 м", off_edge, "кромка x=%.2f" % _bank.x)
	var dmin: float = 1e9
	for i in range(pts.size()):
		for j in range(i + 1, pts.size()):
			dmin = minf(dmin, Vector2((pts[i] as Vector3).x - (pts[j] as Vector3).x,
				(pts[i] as Vector3).z - (pts[j] as Vector3).z).length())
	verdict("A4 брызги троих разнесены (≥ 0.6 м друг от друга)", dmin >= 0.6, "минимум %.2f м" % dmin)
	var dead := 0
	for u in men:
		if not is_instance_valid(u) or (u as Unit).is_dead():
			dead += 1
	verdict("A5 все трое утонули", dead == 3, "%d из 3" % dead)

	print("\n── B. Звук порознь ──")
	verdict("B1 первый всплеск прозвучал сразу, один", a1 == a0 + 1, "%d → %d" % [a0, a1])
	verdict("B2 два других ушли в очередь", AudioManager.splash_queued == q0 + 2,
		"в очереди %d" % (AudioManager.splash_queued - q0))
	await wall_wait(700)
	var a2: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	verdict("B3 через 0.7 с прозвучали все три", a2 == a0 + 3, "%d → %d" % [a0, a2])

	# ── C: ручка снята — прежнее ──
	print("\n── C. Ручка снята ──")
	_Opt.splash_on_water = false
	await wall_wait(200)
	var men2: Array = _three()
	await pframes(3)
	var c0: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	for u in men2:
		(u as Unit).drown((u as Unit).global_position + Vector3(-0.3, 0.0, 0.0))
	var c1: int = int(AudioManager.sfx_trace_counts.get("water_splash", 0))
	verdict("C1 без ручки звук прежним путём (play_3d на каждого, окно глотает)", c1 > c0, "%d → %d" % [c0, c1])
	_Opt.splash_on_water = true
	AudioManager.sfx_trace = false
	_finish()
