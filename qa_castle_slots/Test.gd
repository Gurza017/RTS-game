extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_CASTLE_SLOTS — крепость 2 + 8 (ТЗ 23.11.2026, макет
## docs/castle_slots_mockup_2026-11-23, ручки castle_slots_2_8 / red_heal_queue).
## Headless. Ждёт physics_frame, сторож-таймер.
## ═══════════════════════════════════════════════════════════════════════════
##   A  ПКМ лучниками → «Гарнизон» (крыша); третий отряд лучников → «Лечение»
##      с подсказкой; мечники ПКМ → «Лечение»; [F1] лучниками → «Лечение».
##   B  10 раненых отрядов «в замок»: 8 в «Лечении», 2 в очереди у стены на
##      своих местах, стоят (RunInPlaceCheck), белый «!» 1.35 м, подсказка
##      «Жду свою очередь в лазарет» (и над отрядом); место освободилось —
##      заходит голова очереди, пришедший позже встаёт в хвост.
##   C  то же у красного (стартовые лучники — на крыше явно).
##   D  башня и бараки — прежнее правило (крыша по любому пути, лимит 1).
##   K  контроль без ручки — печать, вердикта нет.
## Запуск: godot --headless --path . res://qa_castle_slots/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const _RIP := preload("res://scripts/qa/RunInPlaceCheck.gd")
const _GS := preload("res://scripts/game_settings.gd")
const _TowerS := preload("res://scripts/Tower.gd")
const _HutS := preload("res://scripts/goblin/GoblinHut.gd")
const F := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY

var main = null
var sel = null
var marks = null
var keep: Castle = null
var red: Castle = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _sm_was: bool = false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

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
	_Opt.castle_slots_2_8 = true
	_GS._state_markers = _sm_was
	print("\n═════ ИТОГ qa_castle_slots: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

## Ждать условие не дольше max_pf физкадров; true — дождались
func until(cond: Callable, max_pf: int, rip = null) -> bool:
	for _i in range(max_pf):
		if bool(cond.call()):
			return true
		await get_tree().physics_frame
		if rip != null:
			rip.sample()
	return bool(cond.call())

func _spawn(kind: String, at: Vector3, fac: int) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	var p: Vector3 = GameManager.land_target(at)
	u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, fac: int, hp_frac: float = 1.0) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for k in range(n):
		var u := _spawn(kind, at + Vector3(float(k % 4) * 0.8, 0, float(k / 4) * 0.8), fac)
		GameManager.add_to_squad(sid, u)
		if hp_frac < 1.0:
			u.current_health = u.max_health * hp_frac
	return sid

func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	return [] if sq == null else ((sq as Dictionary)["members"] as Array).duplicate()

func _kill(sid: int) -> void:
	for m in _members(sid):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).take_damage(1.0e9, null)

func _select(sid: int) -> void:
	var list: Array = []
	for m in _members(sid):
		if is_instance_valid(m) and not (m as Unit).is_dead():
			list.append(m)
	sel.select_units(list)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if not c.is_finite():
		var m: Vector3 = GameManager._centroid_of(_members(sid))
		return Vector3(m.x, 0.0, m.z)
	return Vector3(c.x, 0.0, c.y)

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Весь отряд стоит в пределах r от точки и никто не идёт
func _settled_at(sid: int, p: Vector3, r: float) -> bool:
	var mem: Array = _members(sid)
	if mem.is_empty():
		return false
	if _flat(_centre(sid), p) > r:
		return false
	for m in mem:
		var u := m as Unit
		if u.is_dead() or u.garrisoned:
			continue
		if u.state == Unit.State.MOVING:
			return false
	return true

func _all_inside(c: Castle, sids: Array) -> bool:
	for s in sids:
		if c._slot_of(int(s)) < 0:
			return false
	return true

## Расчистить круг: чужие и дикие — смерть, свои вне гарнизона — тоже
func _clear_around(p: Vector3, r: float) -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and not (u as Unit).garrisoned \
				and _flat((u as Node3D).global_position, p) < r:
			(u as Unit).take_damage(1.0e9, null)

func _release_all(c: Castle) -> void:
	for rec in c.garrison.duplicate():
		c.release_garrison(int((rec as Dictionary)["sid"]))

func _run() -> void:
	_sm_was = _GS._state_markers
	_GS._state_markers = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander", "enemy_guard"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sel = main.selection_manager
	marks = GameManager.state_markers()
	if marks != null:
		marks.view_cull = false
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if b is Castle and (b as Castle).building_id == "castle" and not (b as Castle).is_dead():
			keep = b
	for b2 in get_tree().get_nodes_in_group(Constants.building_group(E)):
		if b2 is Castle and (b2 as Castle).building_id == "castle" and not (b2 as Castle).is_dead():
			red = b2
	if keep == null:
		# Партия стенда без расстановки: крепость игрока ставим у якоря базы
		var a: Vector3 = main.PLAYER_BASE_ANCHOR
		main._clear_trees(a, 30.0)
		keep = Castle.new()
		keep.faction = F
		main.world_add(keep)
		keep.global_position = Vector3(a.x, GameManager.get_terrain_height(a.x, a.z), a.z)
		await pframes(6)
	if red == null and main.enemy_ai != null:
		red = main.enemy_ai._find_castle()
	print("  крепость игрока %s, красного %s; зданий игрока %d, красного %d" % [str(keep), str(red),
		get_tree().get_nodes_in_group(Constants.building_group(F)).size(),
		get_tree().get_nodes_in_group(Constants.building_group(E)).size()])
	verdict("P0 обе крепости на месте, ручка включена", keep != null and red != null and _Opt.castle_slots_2_8)
	if keep == null or red == null:
		_finish()
		return
	_clear_around(keep.global_position, 90.0)
	await pframes(10)
	verdict("P1 крепость 2 + 8: лимиты раздельные",
		keep.split_slots() and keep.roof_squads_max() == 2 and keep.heal_limit() == 8 and keep.garrison_limit() == 10,
		"крыша %d, лечение %d, всего %d" % [keep.roof_squads_max(), keep.heal_limit(), keep.garrison_limit()])
	await _case_a()
	await _case_b()
	await _case_c()
	await _case_d()
	await _case_k()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
func _case_a() -> void:
	print("\n═════ A. ПКМ ЛУЧНИКАМИ — ГАРНИЗОН, ОСТАЛЬНОЕ — ЛЕЧЕНИЕ ═════")
	var face: Vector3 = keep.facade_dir()
	var side := Vector3(-face.z, 0.0, face.x)
	var base: Vector3 = keep.global_position + face * (keep.ring_radius() + 14.0)
	var f1: int = _squad("archer", base + side * 12.0, 8, F, 0.5)
	var a1: int = _squad("archer", base - side * 12.0, 8, F)
	var a2: int = _squad("archer", base - side * 4.0, 8, F)
	var a3: int = _squad("archer", base + side * 4.0, 8, F)
	var w1: int = _squad("warrior", base + face * 6.0, 8, F, 0.5)
	await pframes(4)
	# [F1] лучниками — не крыша
	GameManager.squad_to_castle(f1)
	await pframes(2)
	verdict("A0 [F1] лучниками — в «Лечение», не на крышу",
		keep._incoming.has(f1) and not keep.squad_on_roof(f1), "крыша %d" % keep.roof_count())
	var notes0: int = int(sel.castle_roof_full_notes)
	_select(a1)
	await frames(2)
	sel._try_garrison(keep)
	_select(a2)
	await frames(2)
	sel._try_garrison(keep)
	await pframes(2)
	verdict("A1 ПКМ лучниками — оба отряда в «Гарнизон» (крыша)",
		keep.squad_on_roof(a1) and keep.squad_on_roof(a2) and keep.roof_count() == 2,
		"крыша %d" % keep.roof_count())
	_select(a3)
	await frames(2)
	sel._try_garrison(keep)
	await pframes(2)
	verdict("A2 третий отряд лучников при полном гарнизоне — в «Лечение» с подсказкой",
		keep._incoming.has(a3) and not keep.squad_on_roof(a3) and int(sel.castle_roof_full_notes) == notes0 + 1,
		"идёт %s, крыша %s, подсказок +%d" % [str(keep._incoming.has(a3)), str(keep.squad_on_roof(a3)),
			int(sel.castle_roof_full_notes) - notes0])
	_select(w1)
	await frames(2)
	sel._try_garrison(keep)
	await pframes(2)
	verdict("A3 мечники ПКМ по крепости — «Лечение», не гарнизон",
		keep._incoming.has(w1) and not keep.squad_on_roof(w1) and keep.roof_count() == 2)
	sel.select_units([])
	var all5: Array = [f1, a1, a2, a3, w1]
	var ok_in: bool = await until(func(): return _all_inside(keep, all5), 60 * 45)
	var roof_n := 0
	var heal_n := 0
	for rec in keep.garrison:
		if bool((rec as Dictionary).get("roof", false)):
			roof_n += 1
		else:
			heal_n += 1
	verdict("A4 все вошли: крыша 2, лечение 3", ok_in and roof_n == 2 and heal_n == 3,
		"внутри %d (крыша %d, лечение %d)" % [keep.garrison.size(), roof_n, heal_n])
	await pframes(20)
	var roof_sids: Dictionary = {}
	for u in keep._roof.roof_units():
		roof_sids[(u as Unit).squad_id] = true
	verdict("A5 на крыше стоят только отряды «Гарнизона»",
		roof_sids.size() == 2 and roof_sids.has(a1) and roof_sids.has(a2), "отряды крыши %s" % str(roof_sids.keys()))
	_release_all(keep)
	await pframes(4)
	for s in all5:
		_kill(int(s))
	await pframes(20)

# ─────────────────────────────────────────────────────────────────────────────
func _case_b() -> void:
	print("\n═════ B. 10 РАНЕНЫХ ОТРЯДОВ — 8 В ЛЕЧЕНИИ, 2 В ОЧЕРЕДИ ═════")
	await _queue_case(keep, F, "B")

func _case_c() -> void:
	print("\n═════ C. КРАСНЫЙ: ТЕ ЖЕ ПРАВИЛА ═════")
	var start_roof := 0
	var start_archers := 0
	for rec in red.garrison:
		if String((rec as Dictionary)["type"]) == "archer":
			start_archers += 1
			if bool((rec as Dictionary).get("roof", false)):
				start_roof += 1
	verdict("C0 стартовые лучники красного — на крыше (явная посадка)",
		start_archers > 0 and start_roof == start_archers and red.split_slots(),
		"лучников %d, на крыше %d" % [start_archers, start_roof])
	_clear_around(red.global_position, 90.0)
	await pframes(10)
	var face: Vector3 = red.facade_dir()
	var ra: int = _squad("archer", red.global_position + face * (red.ring_radius() + 14.0), 8, E, 0.5)
	await pframes(4)
	GameManager.squad_to_castle(ra)
	await pframes(2)
	verdict("C0б отход лучников красного — в «Лечение», не на крышу",
		red._incoming.has(ra) and not red.squad_on_roof(ra))
	await until(func(): return red._slot_of(ra) >= 0, 60 * 30)
	red.release_garrison(ra)
	await pframes(2)
	_kill(ra)
	# Стартовые лучники красного сходят с крыши, чтобы очередь мерилась на пустой крепости
	_release_all(red)
	await pframes(6)
	_clear_around(red.global_position, 90.0)
	await pframes(10)
	await _queue_case(red, E, "C")

## Общий сценарий очереди: 10 раненых «в замок», 8 внутри, 2 ждут
func _queue_case(c: Castle, fac: int, tag: String) -> void:
	var face: Vector3 = c.facade_dir()
	var side := Vector3(-face.z, 0.0, face.x)
	var sids: Array = []
	for i in range(10):
		var col: int = i % 5
		var row: int = i / 5
		var at: Vector3 = c.global_position + face * (c.ring_radius() + 22.0 + float(row) * 9.0) \
			+ side * (float(col) - 2.0) * 9.0
		# Площадка — в поле карты и на проходимом (ловушка «ряд за кромкой»:
		# у крепости красного крайний отряд вставал у кромки и бежал на месте)
		var lx: float = GameManager.map_lim_x - 12.0
		var lz: float = GameManager.map_lim_z - 12.0
		at.x = clampf(at.x, -lx, lx)
		at.z = clampf(at.z, -lz, lz)
		var np: Vector2 = GameManager.nearest_passable(at.x, at.z, lx, lz)
		if np.is_finite():
			at = Vector3(np.x, 0.0, np.y)
		sids.append(_squad("warrior" if i % 2 == 0 else "spearman", at, 6, fac, 0.3))
	await pframes(6)
	for s in sids:
		GameManager.squad_to_castle(int(s))
	await pframes(4)
	var heal8: Array = sids.slice(0, 8)
	var q: Array = sids.slice(8, 10)
	var all_heal: bool = true
	for s in heal8:
		if not c._incoming.has(int(s)) and c._slot_of(int(s)) < 0:
			all_heal = false
	verdict("%s1 первые 8 — в «Лечение», 2 — в очереди по порядку" % tag,
		all_heal and c.heal_count() == 8 and c.heal_wait_list() == q
			and GameManager.squad_heal_waiting(int(q[0])) and GameManager.squad_heal_waiting(int(q[1])),
		"лечение %d, очередь %s (ждали %s)" % [c.heal_count(), str(c.heal_wait_list()), str(q)])
	var s0: Vector3 = c.heal_wait_spot(int(q[0]))
	var s1: Vector3 = c.heal_wait_spot(int(q[1]))
	verdict("%s2 места ожидания разные и не у ворот" % tag,
		s0.is_finite() and s1.is_finite() and _flat(s0, s1) >= 10.0
			and _flat(s0, c._gate_position()) >= 8.0 and _flat(s1, c._gate_position()) >= 8.0,
		"между местами %.1f м, до ворот %.1f / %.1f м" % [_flat(s0, s1), _flat(s0, c._gate_position()), _flat(s1, c._gate_position())])
	# Дошли и встали
	var arrived: bool = await until(func(): return _settled_at(int(q[0]), s0, 4.0) and _settled_at(int(q[1]), s1, 4.0), 60 * 40)
	verdict("%s3 ждущие дошли до своих мест и стоят" % tag, arrived,
		"центры в %.1f / %.1f м от мест" % [_flat(_centre(int(q[0])), s0), _flat(_centre(int(q[1])), s1)])
	var inside8: bool = await until(func(): return _all_inside(c, heal8), 60 * 30)
	verdict("%s4 восемь отрядов внутри, лечение 8/8" % tag, inside8 and c.heal_count() == 8, "лечение %d" % c.heal_count())
	# Стоят, а не бегут на месте: 5 с наблюдения
	var rip = _RIP.new()
	var men: Array = []
	men.append_array(_members(int(q[0])))
	men.append_array(_members(int(q[1])))
	rip.track(men)
	var c0: Vector3 = _centre(int(q[0]))
	var c1: Vector3 = _centre(int(q[1]))
	for _k in range(300):
		await get_tree().physics_frame
		rip.sample()
	var gate_min := 999.0
	for m in men:
		gate_min = minf(gate_min, _flat((m as Unit).global_position, c._gate_position()))
	print(rip.report(6))
	verdict("%s5 в очереди стоят: ни бега на месте, ни ухода с места, у ворот не толпятся" % tag,
		rip.violations() == 0 and _flat(_centre(int(q[0])), c0) < 1.0 and _flat(_centre(int(q[1])), c1) < 1.0
			and gate_min >= 5.0 and int(rip.samples) > 0,
		"нарушений %d, сдвиг центров %.2f / %.2f м, ближе всех к воротам %.1f м, проб %d (шаг %d)" % [
			rip.violations(), _flat(_centre(int(q[0])), c0), _flat(_centre(int(q[1])), c1), gate_min,
			int(rip.samples), int(rip.walk_samples)])
	# Значок и подсказка
	if marks != null:
		marks.refresh_now()
		var k0: int = marks.kind_of(int(q[0]))
		var k1: int = marks.kind_of(int(q[1]))
		var h0: float = marks.icon_world_h(int(q[0]))
		verdict("%s6 над ждущими крупный белый «!» (%.2f м)" % [tag, h0],
			k0 == _SM.KIND_QUEUE and k1 == _SM.KIND_QUEUE and absf(h0 - _SM.PANIC_ICON_H) < 0.05,
			"знаки %d/%d" % [k0, k1])
		verdict("%s7 подпись знака — «Жду свою очередь в лазарет»" % tag,
			marks.tip_for(int(q[0])) == "Жду свою очередь в лазарет", "«%s»" % marks.tip_for(int(q[0])))
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			var cc: Vector3 = _centre(int(q[0]))
			var cam_ok: bool = false
			var gp := Vector3(cc.x, GameManager.get_terrain_height(cc.x, cc.z) + 0.8, cc.z)
			# Камера стоит не над очередью — наведём её
			if main.has_method("focus_camera_on"):
				main.focus_camera_on(gp)
				await frames(30)
				var cr = main.get("_camera")
				if cr != null:
					cam = cr as Camera3D
			if not cam.is_position_behind(gp):
				var scr: Vector2 = cam.unproject_position(gp)
				cam_ok = marks.tip_at(scr, cam) == int(q[0])
			verdict("%s8 подпись и при наведении на сам отряд (не только на знак)" % tag, cam_ok)
	# Освободилось место — первый в очереди заходит
	var free_sid: int = int(heal8[0])
	c.release_garrison(free_sid)
	var admitted: bool = await until(func(): return c._incoming.has(int(q[0])) or c._slot_of(int(q[0])) >= 0, 60 * 3)
	verdict("%s9 освободилось место — заходит голова очереди, хвост ждёт" % tag,
		admitted and not GameManager.squad_heal_waiting(int(q[0])) and c.heal_wait_list() == [q[1]]
			and c._slot_of(int(q[1])) < 0 and not c._incoming.has(int(q[1])),
		"голова идёт %s, очередь %s" % [str(admitted), str(c.heal_wait_list())])
	if marks != null:
		marks.refresh_now()
		verdict("%s10 у вошедшего знак очереди снят, у ждущего — остаётся" % tag,
			marks.kind_of(int(q[0])) != _SM.KIND_QUEUE and marks.kind_of(int(q[1])) == _SM.KIND_QUEUE)
	# Пришедший позже — в хвост, а не вперёд
	var late: int = _squad("warrior", c.global_position + face * (c.ring_radius() + 30.0), 6, fac, 0.3)
	await pframes(4)
	GameManager.squad_to_castle(late)
	await pframes(4)
	verdict("%s11 опоздавший встаёт в хвост очереди" % tag,
		c.heal_wait_list() == [q[1], late] and not c._incoming.has(late),
		"очередь %s" % str(c.heal_wait_list()))
	# Уборка
	GameManager.squad_cancel_heal_queue(int(q[1]))
	GameManager.squad_cancel_heal_queue(late)
	_release_all(c)
	await pframes(4)
	for s in sids:
		_kill(int(s))
	_kill(free_sid)
	_kill(late)
	await pframes(20)

# ─────────────────────────────────────────────────────────────────────────────
func _case_d() -> void:
	print("\n═════ D. БАШНЯ И БАРАКИ — ПРЕЖНЕЕ ПРАВИЛО ═════")
	var face: Vector3 = keep.facade_dir()
	var side := Vector3(-face.z, 0.0, face.x)
	var tp: Vector3 = GameManager.land_target(keep.global_position - face * 26.0 + side * 18.0)
	var bp: Vector3 = GameManager.land_target(keep.global_position - face * 26.0 - side * 18.0)
	main._clear_trees(tp, 8.0)
	main._clear_trees(bp, 10.0)
	var tower: Castle = _TowerS.new()
	tower.faction = F
	main.world_add(tower)
	tower.global_position = Vector3(tp.x, GameManager.get_terrain_height(tp.x, tp.z), tp.z)
	var bar: Castle = Barracks.new()
	bar.faction = F
	main.world_add(bar)
	bar.global_position = Vector3(bp.x, GameManager.get_terrain_height(bp.x, bp.z), bp.z)
	var hut = _HutS.new()
	hut._configure()
	await pframes(6)
	verdict("D0 башня, бараки, хижина — не 2 + 8",
		not tower.split_slots() and not bar.split_slots() and not hut.split_slots()
			and tower.garrison_limit() == 1 and bar.garrison_limit() == 1,
		"лимит башни %d, бараков %d" % [tower.garrison_limit(), bar.garrison_limit()])
	hut.free()
	var t1: int = _squad("archer", tp + face * 10.0, 8, F)
	var t2: int = _squad("archer", tp + face * 14.0, 8, F)
	var b1: int = _squad("archer", bp + face * 10.0, 8, F)
	await pframes(4)
	# НЕ ручной путь (как отход/ИИ): башня и бараки сажают на крышу, как раньше
	var ok1: bool = tower.request_garrison(t1)
	var ok2: bool = tower.request_garrison(t2)
	var ok3: bool = bar.request_garrison(b1)
	verdict("D1 башня: лучники на крышу любым путём, второй отряд — отказ (лимит 1)",
		ok1 and tower.squad_on_roof(t1) and not ok2)
	verdict("D2 бараки: лучники на крышу любым путём", ok3 and bar.squad_on_roof(b1))
	var inside: bool = await until(func(): return tower._slot_of(t1) >= 0 and bar._slot_of(b1) >= 0, 60 * 30)
	verdict("D3 вошли и стоят на крыше", inside and tower.has_roof_garrison() and bar.has_roof_garrison())
	tower.release_garrison(t1)
	bar.release_garrison(b1)
	await pframes(4)
	for s in [t1, t2, b1]:
		_kill(int(s))
	await pframes(10)

# ─────────────────────────────────────────────────────────────────────────────
func _case_k() -> void:
	print("\n═════ K. КОНТРОЛЬ БЕЗ РУЧКИ (печать) ═════")
	_Opt.castle_slots_2_8 = false
	var face: Vector3 = keep.facade_dir()
	var a: int = _squad("archer", keep.global_position + face * (keep.ring_radius() + 14.0), 8, F, 0.5)
	await pframes(4)
	GameManager.squad_to_castle(a)
	await pframes(2)
	print("  K без ручки: [F1] лучниками → крыша %s, лимит %d" % [str(keep.squad_on_roof(a)), keep.garrison_limit()])
	GameManager.squad_cancel_heal_queue(a)
	_kill(a)
	await pframes(6)
	_Opt.castle_slots_2_8 = true
