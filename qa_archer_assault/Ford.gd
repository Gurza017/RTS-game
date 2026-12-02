extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ЛУЧНИКИ ПОД [A] ЧЕРЕЗ БРОД (жалоба владельца 23.11.2026, скриншот брода)
## ═══════════════════════════════════════════════════════════════════════════
## Настоящая карта (река, брод, границы мира — world_bounds_enabled), ИИ и
## орда выключены, площадка у брода вычищена. Армия игрока на западном
## берегу: 10 отрядов лучников (кузница как в партии), 5 мечников,
## 5 копейщиков; на восточном у выхода из брода — орда (4 отряда гоблинов,
## большой гоблин, два тролля). Игрок выделяет всех и даёт [A] за орду (тем же
## путём, что клик: order_at_world(…, true)). Сцена a — орда стоит у брода
## («Защита»), сцена b — орда идёт навстречу в брод.
## Учёт и вердикты — как в qa_archer_assault/Test (Meter.gd).
##   godot --headless --path . res://qa_archer_assault/Ford.tscn -- [only=a|b]

const _Opt := preload("res://scripts/perf_config.gd")
const _Meter := preload("res://qa_archer_assault/Meter.gd")
const _DiagT := preload("res://qa_am_archers_mass/Diag.gd")
const _SqForm := preload("res://scripts/units/SquadFormation.gd")

var main = null
var _only: Array = []
var _forge: Array = ["archer_1a", "archer_2a", "archer_3a", "archer_1d"]
var _pass := 0
var _fail := 0
var _fails: Array = []
var _sum: Array = []
var _spawned: Array = []

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:
		_fail += 1
		_fails.append(t)
	print("  ВЕРДИКТ %s: %s  — %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", d])

func _ready() -> void:
	Unit.dbg_order_src = true
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="): _only = Array(s.substr(5).split(","))
	var dog := Timer.new()
	dog.wait_time = 900.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился — НЕ ПРОШЛО; провалов: %d" % (_fail + 1))
		get_tree().quit(1))
	add_child(dog)
	dog.start()
	call_deferred("_run")

func _alive(sids: Array) -> Array:
	var out: Array = []
	for sid in sids:
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				out.append(m)
	return out

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	for n in [main.enemy_ai, main.goblin_ai, main.get("gnoll_ai"), main.get("cav_commander"),
			main.get("lair_director"), main.get("pig_boss_cmd"), main.get("assault_event"), main.get("autosave")]:
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
	GameManager.world_bounds_enabled = true
	for nid in _forge:
		GameManager.finish_research(Constants.FACTION_PLAYER, String(nid))
	for sc in ["a", "b", "m", "l"]:
		if not _only.is_empty() and not (sc in _only):
			continue
		await _scene(sc)
		_wipe()
		await pframes(40)
	print("\n═════ СВОДКА qa_archer_assault/Ford ═════")
	for l in _sum:
		print("  " + String(l))
	for t in _fails:
		print("  НЕ ПРОШЛО: %s" % String(t))
	print("═════ ИТОГ qa_archer_assault/Ford: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(0)

## Сносится только поставленное стендом: стражи пня нужны следующей сцене
func _wipe() -> void:
	for u in _alive(_spawned):
		(u as Unit).take_damage(1.0e9, null)
	_spawned.clear()

## Чистка площадки: чужие и деревья не нужны — только живые бойцы у брода
func _clear_area(cx: float, cz: float, r: float) -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() \
				and Vector2((u as Node3D).global_position.x - cx, (u as Node3D).global_position.z - cz).length() < r:
			(u as Unit).take_damage(1.0e9, null)

## Отряд блоком (как песочница): ряды поперёк курса f, без лужи и брода
func _spawn(kind: String, fac: int, origin: Vector3, f: Vector3, n: int = 0) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	if scene == null:
		print("  нет сцены для ", kind)
		return 0
	if n <= 0:
		n = maxi(load("res://scripts/unit_stats_config.gd").squad_size(kind), 1)
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(-f.z, 0.0, f.x)
	var sp: float = 3.2 if kind in ["troll", "big_goblin"] else 0.9
	var c: int = _SqForm.brick_cols(n, mini(maxi(int(ceil(sqrt(float(n) * 2.0))), 1), n))
	var slots: Array = []
	for k in range(n):
		var u: Unit = scene.instantiate()
		u.faction = fac
		main.world_add(u)
		var in_row: int = mini(c, n - (k / c) * c)
		var lateral: float = (float(k % c) - float(in_row - 1) * 0.5) * sp
		var depth: float = float(k / c) * sp
		var p: Vector3 = origin + side * lateral - f * depth
		p = GameManager.land_target(Vector3(p.x, 0.0, p.z))
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		u._facing = f
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
	GameManager.squad_set_formation(sid, slots, f, false)
	if GameManager.has_method("refresh_squad_banner"):
		GameManager.refresh_squad_banner(sid)
	_spawned.append(sid)
	return sid

func _set_stance(sids: Array, st: String) -> void:
	for sid in sids:
		for m in _alive([sid]):
			(m as Unit).set_stance(st)
		GameManager.on_squad_stance(int(sid), st)

func _foes_now() -> Array:
	var out: Array = []
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for e in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
				out.append(e)
	return out

## Армия игрока по курсу f от точки o: копейщики впереди, мечники, две линии
## лучников (по 5 отрядов) позади; only_arch — без рукопашных
func _army(o: Vector3, f: Vector3, only_arch: bool) -> Array:
	var side := Vector3(-f.z, 0.0, f.x)
	var arch: Array = []
	var melee: Array = []
	for i in range(5):
		var lat: Vector3 = side * ((float(i) - 2.0) * 12.0)
		if not only_arch:
			melee.append(_spawn("spearman", Constants.FACTION_PLAYER, o + lat, f))
			melee.append(_spawn("warrior", Constants.FACTION_PLAYER, o + lat - f * 8.0, f))
		arch.append(_spawn("archer", Constants.FACTION_PLAYER, o + lat - f * 18.0, f))
		arch.append(_spawn("archer", Constants.FACTION_PLAYER, o + lat - f * 26.0, f))
	return [arch, melee]

func _select_all(men: Array) -> void:
	var sm = main.selection_manager
	sm.selected_units = []
	for u in men:
		(u as Unit).set_selected(true)
		sm.selected_units.append(u)
	if sm.has_method("_sel_rebuild"):
		sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)

func _attack_nearest(foes: Array, ours: Array) -> void:
	var ml: Array = _alive(ours)
	for fo in _alive(foes):
		var fu := fo as Unit
		var best: Unit = null
		var bd := INF
		for m in ml:
			var d: float = fu.global_position.distance_to((m as Unit).global_position)
			if d < bd:
				bd = d
				best = m
		if best != null:
			fu.command_attack(best, true)

func _scene(sc: String) -> void:
	var z0: float = main.FORD_Z
	var ax: float = main.river_x(z0)
	var band: float = main.RIVER_HALF_W + main.RIVER_BANK
	var X := Vector3(1.0, 0.0, 0.0)
	var arch: Array = []
	var melee: Array = []
	var foes: Array = []
	var dest := Vector3.INF
	var title := ""
	var go_ms := -1
	var lair_sc: bool = sc == "l" or sc == "m"
	if not lair_sc:
		_clear_area(ax, z0, 150.0)
		await pframes(6)
		var west: float = ax - band - 30.0
		var east: float = ax + band + 12.0
		var am: Array = _army(Vector3(west, 0.0, z0), X, false)
		arch = am[0]
		melee = am[1]
		for i in range(4):
			foes.append(_spawn("goblin_spearman", Constants.FACTION_GOBLIN, Vector3(east + 6.0, 0.0, z0 + (float(i) - 1.5) * 9.0), -X))
		foes.append(_spawn("big_goblin", Constants.FACTION_GOBLIN, Vector3(east + 16.0, 0.0, z0 - 6.0), -X, 1))
		foes.append(_spawn("troll", Constants.FACTION_GOBLIN, Vector3(east + 14.0, 0.0, z0 + 10.0), -X, 1))
		foes.append(_spawn("troll", Constants.FACTION_GOBLIN, Vector3(east + 18.0, 0.0, z0 - 14.0), -X, 1))
		dest = Vector3(east + 60.0, 0.0, z0)
		title = "Ford %s: [A] через брод за орду, орда %s" % [sc, "стоит у брода (Защита)" if sc == "a" else "идёт навстречу"]
		if sc == "b":
			go_ms = 240
	else:
		# ── У ПНЯ (скриншот владельца): стражи пня — тролли и стая, плюс два
		# отряда гоблинов у поляны; армия подходит со стороны базы игрока
		var lair = GameManager.troll_lair
		if lair == null or not is_instance_valid(lair):
			print("  НЕТ ПНЯ — сцена %s пропущена" % sc)
			return
		if lair.get("frozen") == true and lair.has_method("thaw_now"):
			lair.call("thaw_now")
		var c: Vector3 = (lair as Node3D).global_position
		var f: Vector3 = main.PLAYER_BASE_ANCHOR - c
		f.y = 0.0
		f = -f.normalized()
		var side := Vector3(-f.z, 0.0, f.x)
		# Чужие (кроме стражей пня) у места армии — прочь, чтобы сцена была про пень
		for u in get_tree().get_nodes_in_group("all_units"):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				var up: Vector3 = (u as Node3D).global_position
				if Vector2(up.x - c.x, up.z - c.z).length() > 45.0 						and Vector2(up.x - (c.x - f.x * 60.0), up.z - (c.z - f.z * 60.0)).length() < 50.0:
					(u as Unit).take_damage(1.0e9, null)
		await pframes(6)
		var o: Vector3 = c - f * (60.0 if sc == "l" else 30.0)
		var am2: Array = _army(o + f * 26.0 if sc == "m" else o, f, sc == "m")
		arch = am2[0]
		melee = am2[1]
		foes.append(_spawn("goblin_spearman", Constants.FACTION_GOBLIN, c - f * 10.0 + side * 14.0, -f))
		foes.append(_spawn("goblin_spearman", Constants.FACTION_GOBLIN, c - f * 10.0 - side * 14.0, -f))
		for t in (lair.get("trolls") as Array):
			if t != null and is_instance_valid(t) and not (t as Unit).is_dead():
				foes.append((t as Unit).squad_id)
		if sc == "l":
			dest = c + f * 20.0
			title = "Lair l: [A] сквозь пень (тролли, стая, гоблины)"
		else:
			title = "Lair m: лучники стоят у поляны пня, гоблины и тролли подходят"
			go_ms = 120
	await pframes(20)
	if sc == "a":
		_set_stance(foes, "defense")
	if dest.is_finite():
		_select_all(_alive(arch + melee))
		await pframes(2)
		var sm = main.selection_manager
		sm.order_at_world(dest, true)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
	var a0: Array = _alive(arch)
	var meter = _Meter.new(a0)
	print("
═════ %s: лучников %d, рукопашных %d, дальность %.1f м, залп %s, окно %.1f с ═════" % [
		title, a0.size(), _alive(melee).size(), (a0[0] as Unit).attack_range,
		str(GameManager.squad_volley_mode(int(arch[0]))), float(meter.silent_ms) * 0.001])
	var frames_n: int = 70 * 60
	var f := 0
	while f < frames_n:
		await get_tree().physics_frame
		f += 1
		if go_ms >= 0 and f == go_ms:
			go_ms = -1
			_attack_nearest(foes, melee if not melee.is_empty() else arch)
		if f % 30 != 0:
			continue
		var fa: Array = _foes_now()
		meter.sample(fa, [])
		if f % 300 == 0:
			var st := {}
			var wet := 0
			for a in _alive(arch):
				var k: String = _DiagT.state_name((a as Unit).state)
				st[k] = int(st.get(k, 0)) + 1
				if absf((a as Node3D).global_position.x - main.river_x((a as Node3D).global_position.z)) < band:
					wet += 1
			print("  %4.0f с | лучников %s (в русле %d) | стрелявших %.0f %% | молчавших %d из %d | выстрелов %d | лес закрыл %d" % [
				float(f) / 60.0, str(st), wet, meter.diag.fired_frac() * 100.0, meter.silent.size(), meter.engaged_n(),
				meter.diag.shots_total, meter.diag.forest_hidden])
		if _alive(arch).is_empty():
			break
		if _alive(foes).is_empty() and f > 600:
			print("  %4.0f с: врагов сцены не осталось" % (float(f) / 60.0))
			break
	meter.report("учёт %s" % sc)
	var tag: String = "M" + sc.to_upper()
	verdict("%s0 сцена дала контакт: ≥ 30 стрелков видели врага в дальности" % tag, meter.engaged_n() >= 30,
		"%d" % meter.engaged_n())
	verdict("%s1 доля молчащих ≤ 5 %%" % tag, meter.silent_frac() <= 0.05,
		"%d из %d (%.0f %%)" % [meter.silent.size(), meter.engaged_n(), meter.silent_frac() * 100.0])
	verdict("%s2 стрелявших за окно ≥ 80 %% стрелко-тактов" % tag, meter.diag.fired_frac() >= 0.80,
		"%.0f %% из %d" % [meter.diag.fired_frac() * 100.0, meter.diag.can_samples])
	verdict("%s3 никто не молчит дольше 10 с" % tag, meter.diag.max_silent_ms <= 10000,
		"наибольшее %.1f с" % (float(meter.diag.max_silent_ms) * 0.001))
	_sum.append("%s: молчавших %d из %d (%.0f %%), стрелявших %.0f %%, макс. молчание %.1f с, выстрелов %d" % [
		title, meter.silent.size(), meter.engaged_n(), meter.silent_frac() * 100.0, meter.diag.fired_frac() * 100.0,
		float(meter.diag.max_silent_ms) * 0.001, meter.diag.shots_total])
