extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: КЛИК ИГРОКА ПО ЦЕЛИ — ВСЕ ВЫБРАННЫЕ НА НЕЁ (ТЗ 22.11.2026, день, п. 3)
## ═══════════════════════════════════════════════════════════════════════════
## Три наших отряда (копейщики, мечники, всадники) выделены вместе; перед ними
## линией три чужих отряда. Настоящий ПКМ (_pick_at → _handle_right_click) по
## бойцу СРЕДНЕГО отряда.
##   A1 под курсором — боец среднего отряда (проверка самого клика);
##   A2 все три наших отряда получили цель из ОТРЯДА, по которому кликнули
##      (ручка click_target_all): по каждому ≥ 80 % на цели, на соседях ≤ 10 %
##      (крайний, упёршийся в соседа телом, берёт его как заслон — законно);
##   A4 под [A] деление чужого фронта сохранилось (front_pairs);
##   A3 через 8 с никто из наших не бьёт чужие отряды-соседи вместо цели
##      (доля бойцов с целью-соседом ≤ 10 %).
##   K  контроль без ручки — печатает прежнюю раскладку по фронту.
## Запуск: godot --headless --path . res://qa_click_target/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY

var main = null
var sm = null
var cam: Camera3D = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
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

func _finish() -> void:
	if _done:
		return
	_done = true
	_Opt.click_target_all = true
	print("\n═════ ИТОГ qa_click_target: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit(1 if _fail > 0 else 0)

func _spawn_squad(kind: String, fac: int, n: int, at: Vector3, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var out: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		var p: Vector3 = at + Vector3(float(i % cols) * step - float(cols - 1) * step * 0.5, 0.0, float(i / cols) * step)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		out.append(u)
	return out

func _run() -> void:
	Unit.dbg_order_src = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	sm = main.selection_manager
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	await _case(false)
	await _case(true)
	_finish()

func _case(on: bool) -> void:
	_Opt.click_target_all = on
	print("\n═════ %s ═════" % ("A. С РУЧКОЙ click_target_all" if on else "K. КОНТРОЛЬ БЕЗ РУЧКИ"))
	var site := Vector3(-60.0, 0.0, 60.0) if on else Vector3(60.0, 0.0, -60.0)
	main._clear_trees(site, 45.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and Vector2((u as Node3D).global_position.x - site.x,
				(u as Node3D).global_position.z - site.z).length() < 50.0:
			(u as Unit).take_damage(1.0e9, null)
	await pframes(6)
	var ours: Array = []
	ours.append(_spawn_squad("spearman", F, 12, site + Vector3(-8.0, 0, 12.0), 6, 0.8))
	ours.append(_spawn_squad("warrior", F, 12, site + Vector3(0.0, 0, 12.0), 6, 0.8))
	ours.append(_spawn_squad("horseman", F, 6, site + Vector3(8.0, 0, 12.0), 6, 1.6))
	var foes: Array = []
	for k in range(3):
		foes.append(_spawn_squad("warrior", R, 12, site + Vector3(float(k - 1) * 9.0, 0, -10.0), 6, 0.8))
	# Чужие стоят (не двигают замер): тик выключен, целью остаются
	for g in foes:
		for f in g:
			(f as Unit).set_tick(false)
	await pframes(10)
	var tsid: int = (foes[1][0] as Unit).squad_id
	var foe_sids: Array = [(foes[0][0] as Unit).squad_id, tsid, (foes[2][0] as Unit).squad_id]
	cam = main.get("_camera") as Camera3D
	main.set_process(true)
	cam.set_process(true)
	main.focus_camera_on(site + Vector3(4.0, 0.0, 0.0))
	await pframes(10)
	await frames(6)
	main.set_process(false)
	cam.set_process(false)
	sm._clear_selection()
	var all: Array = []
	for g in ours:
		all.append_array(g)
	sm.select_units(all)
	await pframes(2)
	# Клик по бойцу среднего отряда: ищем точку, где луч берёт именно его
	var hit = null
	var scr := Vector2.ZERO
	for f in foes[1]:
		for dy in [1.0, 0.7, 1.3, 0.4]:
			scr = cam.unproject_position((f as Unit).global_position + Vector3(0.0, dy, 0.0))
			hit = sm._pick_at(scr, sm.order_pick_mask())["target"]
			if hit is Unit and (hit as Unit).squad_id == tsid:
				break
		if hit is Unit and (hit as Unit).squad_id == tsid:
			break
	if on:
		verdict("A1 под курсором — боец среднего чужого отряда", hit is Unit and (hit as Unit).squad_id == tsid,
			"под курсором %s" % str(hit))
	sm._handle_right_click(scr, false)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	# Пехота дальше 22 м идёт к цели строем и берёт её по приходу
	# (player_form_approach) — цель читаем через 7 с
	await pframes(420)
	var per: Array = []
	var all_ok := true
	for g in ours:
		var on_t := 0
		var on_n := 0
		var n := 0
		for m in g:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			n += 1
			var at = (m as Unit).attack_target
			if at != null and is_instance_valid(at) and at is Unit:
				if (at as Unit).squad_id == tsid:
					on_t += 1
				elif foe_sids.has((at as Unit).squad_id):
					on_n += 1
					var lk = (m as Unit).target_lock
					print("    на соседе: %s src=%s замок=%s сост=%d" % [(m as Unit).stat_id, (m as Unit).dbg_src,
						str((lk as Unit).squad_id) if lk != null and is_instance_valid(lk) and lk is Unit else str(lk), (m as Unit).state])
		per.append("%s: на цель %d, на соседей %d из %d" % [GameManager.squad_type((g[0] as Unit).squad_id), on_t, on_n, n])
		# Крайний, упёршийся телом в соседний чужой отряд, вправе взять его как
		# заслон (приоритет №2 — «заслон, в который упёрлись телом»): допуск 10 %
		if on_n * 10 > n or on_t * 10 < n * 8:
			all_ok = false
	print("  " + "; ".join(per))
	if on:
		verdict("A2 все три отряда взяли целью отряд, по которому кликнули", all_ok, "; ".join(per))
	await pframes(60)
	var nb := 0
	var tot := 0
	for g in ours:
		for m in g:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			tot += 1
			var at2 = (m as Unit).attack_target
			if at2 != null and is_instance_valid(at2) and at2 is Unit and (at2 as Unit).squad_id != tsid \
					and foe_sids.has((at2 as Unit).squad_id):
				nb += 1
	print("  через 8 с: бьют соседей %d из %d" % [nb, tot])
	if on:
		verdict("A3 через 8 с соседей бьют не больше 10 %% бойцов", nb * 10 <= tot, "%d из %d" % [nb, tot])
		# [A] делит чужой фронт по-прежнему (п. 3 ТЗ 22.11 вечер): тот же расчёт,
		# что у командира Attack-Move (GameManager.front_pairs), на этой расстановке
		var my_sids: Array = []
		for g2 in ours:
			my_sids.append((g2[0] as Unit).squad_id)
		var pairs: Dictionary = GameManager.front_pairs(my_sids, site, 40.0, F)
		var got: Dictionary = {}
		for k2 in pairs:
			var v = pairs[k2]
			if v is Unit and is_instance_valid(v):
				got[(v as Unit).squad_id] = true
			elif v is int:
				got[int(v)] = true
		verdict("A4 под [A] отряды по-прежнему делят чужой фронт (≥ 2 разных чужих отряда)", got.size() >= 2,
			"пар %d, разных чужих отрядов %d" % [pairs.size(), got.size()])
	for g in ours + foes:
		for m in g:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				(m as Unit).take_damage(1.0e9, null)
	main.set_process(true)
	cam.set_process(true)
	await pframes(20)
