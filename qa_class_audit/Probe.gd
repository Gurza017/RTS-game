extends Node
## ═════════════════════════════════════════════════════════════════════════════
## ЗОНД ТЗ 19.11.2026 (аудит по классам): что делает класс «под капотом» —
## цена тика GDScript (class_meter, по состояниям), приказы по источникам
## (cmd_meter), смены/сбросы цели и детектор перебора (>10 выборов за 5 с),
## маршруты A* по заказчику, свои счётчики класса. Headless, измеритель.
##   cls=worker  — бригады на дереве / камне / золоте у замка игрока + починка
##   cls=gnoll   — стаи гноллов против отрядов игрока
##   cls=troll   — тролли и туши против отрядов (скорость, цели)
## Окно: sec (по умолчанию 60) после прогрева warm (5 с).
## Запуск: godot --headless --path . res://qa_class_audit/Probe.tscn -- cls=worker [n=150] [sec=60]

const P := Constants.FACTION_PLAYER
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var cls: String = "worker"

func _ready() -> void:
	cls = _arg("cls", "worker")
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: зонд завис")
		get_tree().quit(2))

func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with(k + "="):
			return s.substr(k.length() + 1)
	return d

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * gap, 0.0, -float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	return men.filter(func(u): return u != null and is_instance_valid(u) and not (u as Unit).is_dead())

func _purge_wild(at: Vector3, r: float, keep: Array) -> void:
	for u in GameManager._live_units.duplicate():
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead() or (u as Unit).faction == P:
			continue
		if keep.has(u):
			continue
		if (u as Unit).global_position.distance_to(at) < r:
			(u as Unit).take_damage(1e12)

func _run() -> void:
	_Opt.class_meter = true
	_Opt.cmd_meter = true
	_Opt.scan_meter = true
	_Opt.tick_meter = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.truce_strict = false
	var keep: Array = []
	match cls:
		"worker": keep = await _scene_worker()
		"gnoll": keep = await _scene_fight("gnoll")
		"troll": keep = await _scene_fight("troll")
		"big_goblin": keep = await _scene_fight("big_goblin")
		"goblin_rider", "goblin_spearman", "goblin":
			keep = await _scene_fight(cls)
		_:
			print("  неизвестный cls=%s" % cls)
			get_tree().quit(1)
			return
	await _measure(keep)
	get_tree().quit()

# ── РАБОЧИЕ ───────────────────────────────────────────────────────────────────
var _workers: Array = []
func _scene_worker() -> Array:
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	_purge_wild(a, 220.0, [])
	# Склад: крепость игрока, если её нет (иначе бригады рубят «в никуда»)
	var has_keep := false
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle and not (b as Castle).is_dead():
			has_keep = true
	if not has_keep:
		var c: Building = load("res://scripts/ConstructionSite.gd").make_building("castle")
		c.faction = P
		main.world_add(c)
		c.global_position = Vector3(a.x, GameManager.get_terrain_height(a.x, a.z), a.z)
		for _i in range(4):
			await get_tree().physics_frame
	print("  складов у игрока: %d" % (GameManager.dropoffs.get(P, []) as Array).size())
	var n: int = int(_arg("n", "150"))
	var types: Array = [Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD]
	var per: int = n / 3
	var nodes: Dictionary = {}
	for t in types:
		var cand: Array = []
		for rn in get_tree().get_nodes_in_group("resource_nodes"):
			var r := rn as ResourceNode
			if r != null and r.resource_type == t and r.is_gatherable():
				cand.append([r.global_position.distance_to(a), r])
		cand.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
		nodes[t] = cand
		print("  ресурс %d: ближайший в %.0f м, узлов %d" % [t, float(cand[0][0]) if not cand.is_empty() else -1.0, cand.size()])
	var k := 0
	for t in types:
		var cand: Array = nodes[t]
		if cand.is_empty():
			continue
		for i in range(per):
			var w: Unit = _spawn("worker", P, a + Vector3(8.0 + float(k % 15) * 0.8, 0.0, 6.0 + float(k / 15) * 0.8))
			k += 1
			_workers.append(w)
			var node: ResourceNode = cand[mini(i / 4, cand.size() - 1)][1]
			w.command_gather(node)
	# Починка: 3 повреждённых дома и 6 рабочих
	for i in range(3):
		var h: Building = load("res://scripts/ConstructionSite.gd").make_building("house")
		h.faction = P
		main.world_add(h)
		var hp := a + Vector3(-20.0 + float(i) * 11.0, 0.0, 26.0)
		h.global_position = Vector3(hp.x, GameManager.get_terrain_height(hp.x, hp.z), hp.z)
	await get_tree().physics_frame
	print("  рабочих %d на %d типах ресурса" % [_workers.size(), types.size()])
	return []

# ── БОЙ КЛАССА ПРОТИВ ОТРЯДОВ ИГРОКА ───────────────────────────────────────────
var _foes: Array = []
var _ours: Array = []
func _scene_fight(kind: String) -> Array:
	var at := Vector3(main.PLAYER_BASE_ANCHOR.x + 60.0, 0.0, main.PLAYER_BASE_ANCHOR.z + 60.0)
	main._clear_area_of_resources(at, 70.0)
	_purge_wild(at, 260.0, [])
	var nf: int = int(_arg("n", "40" if kind == "gnoll" else "6"))
	var fac: int = Constants.FACTION_GOBLIN
	# Гоблины — отрядами по 20, как в партии (орда без отряда не ходит)
	var gsid: int = 0
	for i in range(nf):
		var u := _spawn(kind, fac, at + Vector3(20.0 + float(i % 8) * 2.5, 0.0, (float(i / 8) - 2.0) * 3.0))
		if kind.begins_with("goblin"):
			if i % 20 == 0:
				gsid = GameManager.new_squad(fac, kind)
			GameManager.add_to_squad(gsid, u)
		_foes.append(u)
	var squads: int = int(_arg("sq", "4"))
	for i in range(squads):
		var r: Array = _squad("spearman" if i % 2 == 0 else "warrior", P, at + Vector3(-14.0, 0.0, (float(i) - 1.5) * 9.0), 30, 10, 0.8)
		_ours.append(r)
	await get_tree().physics_frame
	# Игрок: ПКМ по ближайшему врагу каждым отрядом (одна команда)
	for r in _ours:
		for m in r[1]:
			(m as Unit).command_attack(_foes[0], true, false, true)
	return _foes

# ── ЗАМЕР ──────────────────────────────────────────────────────────────────────
func _measure(keep: Array) -> void:
	var warm: float = float(_arg("warm", "5"))
	var sec: float = float(_arg("sec", "60"))
	var t0: int = Unit.game_ms()
	while float(Unit.game_ms() - t0) / 1000.0 < warm:
		await get_tree().physics_frame
	_Opt.class_reset()
	_Opt.cmd_reset()
	_Opt.tick_reset()
	Unit.tgt_reset()
	GameManager.nav_req_class.clear()
	var nav_b0: int = GameManager.nav_routes_built
	var spam0: int = GameManager.probes.tgt_spam_units
	var wf0: int = Worker.audit_finds
	var wd0: int = GameManager.dropoff_lookups
	var res0: Dictionary = {}
	for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD]:
		res0[t] = ResourceManager.gathered_total(P, t)
	var frames := 0
	var wall0: int = Time.get_ticks_usec()
	var worst_us := 0
	var last_us: int = wall0
	var t1: int = Unit.game_ms()
	var speed_samples: Dictionary = {}   # класс → [сумма факт, сумма номинал]
	var prev_pos: Dictionary = {}
	var spd_t: int = t1
	while float(Unit.game_ms() - t1) / 1000.0 < sec:
		await get_tree().physics_frame
		frames += 1
		var nu: int = Time.get_ticks_usec()
		worst_us = maxi(worst_us, nu - last_us)
		last_us = nu
		# Скорость идущих (MOVING без боя): раз в 1 с, по факту смещения
		if Unit.game_ms() - spd_t >= 1000:
			var dt: float = float(Unit.game_ms() - spd_t) / 1000.0
			spd_t = Unit.game_ms()
			for u in GameManager._live_units:
				if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
					continue
				var uu := u as Unit
				var id: int = uu.get_instance_id()
				var pp: Variant = prev_pos.get(id)
				prev_pos[id] = [uu.global_position, uu.state]
				if pp == null or uu.state != Unit.State.MOVING or int((pp as Array)[1]) != Unit.State.MOVING:
					continue
				var d: float = Vector2(uu.global_position.x - ((pp as Array)[0] as Vector3).x,
					uu.global_position.z - ((pp as Array)[0] as Vector3).z).length()
				var ss: Array = speed_samples.get(uu.stat_id, [0.0, 0.0, 0])
				ss[0] = float(ss[0]) + d / dt
				ss[1] = float(ss[1]) + uu.move_speed
				ss[2] = int(ss[2]) + 1
				speed_samples[uu.stat_id] = ss
	var wall_ms: float = float(Time.get_ticks_usec() - wall0) / 1000.0
	var game_s: float = float(Unit.game_ms() - t1) / 1000.0
	print("\n═════ АУДИТ КЛАССА %s: окно %.0f с игры, %d физкадров ═════" % [cls, game_s, frames])
	print("  кадр (headless, стена): средний %.2f мс (≈ %.0f к/с CPU), худший %.1f мс; тик армии %.2f мс" % [
		wall_ms / float(maxi(frames, 1)), 1000.0 * float(frames) / maxf(wall_ms, 1.0), float(worst_us) / 1000.0, _Opt.tick_ms()])
	print("  ── тик GDScript по родам (мс/кадр, мкс/тик, тиков) ──")
	for r in _Opt.class_report():
		print("    %-14s %.3f мс/кадр  %.1f мкс/тик  %d тиков" % [r[0], float(r[1]), float(r[2]), int(r[3])])
	print("  ── по состояниям ──")
	for r in _Opt.state_report():
		print("    %s" % str(r))
	print("  ── приказы (%d всего) ──" % _Opt.cmd_total)
	var rows: Array = _Opt.cmd_report()
	for i in range(mini(12, rows.size())):
		print("    %s %s/%d: %d" % [rows[i][0], rows[i][1], int(rows[i][2]), int(rows[i][3])])
	print("  переносы точки %s, возвраты %s" % [str(_Opt.cmd_shift), str(_Opt.cmd_flip)])
	var st_rows: Array = []
	for k in _Opt.cmd_stacks:
		st_rows.append([k, int(_Opt.cmd_stacks[k])])
	st_rows.sort_custom(func(x, y): return int(x[1]) > int(y[1]))
	for i in range(mini(14, st_rows.size())):
		print("    стек ×%d: %s" % [st_rows[i][1], st_rows[i][0]])
	print("  цели: взято %d, смен %d, сбросов %d, качелей %d; по родам %s" % [Unit.tgt_sets, Unit.tgt_switches,
		Unit.tgt_drops, Unit.tgt_flipflops, str(Unit.tgt_by_class)])
	print("  перебор цели (>10 за 5 с): %d бойцов, по родам %s" % [GameManager.probes.tgt_spam_units - spam0,
		str(GameManager.probes.tgt_spam_by_class)])
	print("  A* построено %d, по заказчику %s" % [GameManager.nav_routes_built - nav_b0, str(GameManager.nav_req_class)])
	var sp := ""
	for k in speed_samples:
		var ss: Array = speed_samples[k]
		sp += "%s %.2f из %.2f (%d замеров); " % [k, float(ss[0]) / float(ss[2]), float(ss[1]) / float(ss[2]), int(ss[2])]
	print("  скорость идущих (факт из номинала): %s" % sp)
	if cls == "worker":
		var inc := ""
		for t in res0:
			inc += "%d: +%.0f; " % [t, ResourceManager.gathered_total(P, t) - float(res0[t])]
		var st: Dictionary = {}
		for w in _alive(_workers):
			var key: String = Unit.State.keys()[(w as Unit).state]
			st[key] = int(st.get(key, 0)) + 1
		print("  рабочие: поисков ресурса %d (%.2f на рабочего в мин), поисков склада %d (%.1f на рабочего в с); доход %s; состояния %s" % [
			Worker.audit_finds - wf0, float(Worker.audit_finds - wf0) / float(maxi(_workers.size(), 1)) / (game_s / 60.0),
			GameManager.dropoff_lookups - wd0, float(GameManager.dropoff_lookups - wd0) / float(maxi(_workers.size(), 1)) / game_s,
			inc, str(st)])
	if not _foes.is_empty():
		var al := 0
		for r in _ours:
			al += _alive(r[1]).size()
		print("  враги живы %d из %d, наши %d из %d" % [_alive(_foes).size(), _foes.size(), al, _ours.size() * 30])
