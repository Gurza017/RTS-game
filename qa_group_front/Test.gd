extends Node
## ═══════════════════════════════════════════════════════════════════════
## СТЕНД: ЕДИНЫЙ ФРОНТ ГРУППЫ ОТРЯДОВ (ТЗ 18.11.2026, письмо 12, ручка
## group_line_align). Шесть отрядов копейщиков строятся протяжкой в линию, затем
## группа идёт приказом в точку под углом к своему фронту. Меряется ровность
## фронта по ЦЕНТРАМ РАЗМЕТКИ отрядов в рамке нового курса: разброс по глубине
## (ступеньки) и равенство интервалов. Сцена гоняется дважды: без ручки (база —
## печатается) и с ручкой (вердикты).
## Запуск: godot --headless --path . res://qa_group_front/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER

var main = null
var sm = null
var _pass: int = 0
var _fail: int = 0
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(400.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_group_front: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

func _squad(kind: String, at: Vector3, n: int, cols: int) -> Array:
	var sid: int = GameManager.new_squad(P, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-float(i / cols) * 0.7, 0.0, (float(i % cols) - float(cols - 1) * 0.5) * 0.7)
		var u: Unit = (Building.PRELOAD_SCENES.get(kind) as PackedScene).instantiate()
		u.faction = P
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _wait_still(men: Array, cap_sec: float) -> void:
	var t0: int = Unit.game_ms()
	while Unit.game_ms() < t0 + int(cap_sec * 1000.0):
		await pframes(20)
		var mv := 0
		for m in men:
			if is_instance_valid(m) and (m as Unit).state == Unit.State.MOVING:
				mv += 1
		if mv == 0 and Unit.game_ms() > t0 + 1500:
			return

## Центр разметки отряда (куда он идёт), не тел
func _slot_centre(sid: int) -> Vector3:
	var slots: Array = (GameManager.squads[sid] as Dictionary).get("slots", [])
	var c := Vector3.ZERO
	for s in slots:
		c += s as Vector3
	return c / float(maxi(slots.size(), 1))

## Сцена: линия протяжкой под углом line_deg, затем ход в точку по курсу go_deg.
## Возвращает [разброс глубины, разброс интервалов, шеренг]
func _scene(on: bool, go_deg: float, two_rows: bool) -> Array:
	_Opt.group_line_align = on
	var sids: Array = []
	var men: Array = []
	var kinds: Array = ["spearman", "spearman", "spearman", "spearman", "spearman", "spearman"]
	if two_rows:
		kinds = ["spearman", "spearman", "spearman", "spearman", "archer", "archer"]
	for i in range(kinds.size()):
		var r: Array = _squad(String(kinds[i]), _site + Vector3(-20.0, 0.0, float(i - 3) * 7.0), 30, 10)
		sids.append(r[0])
		men.append_array(r[1])
	await pframes(5)
	sm.selected_units.clear()
	for m in men:
		sm._select_one(m)
	GameManager.on_selection_changed(sm.selected_units)
	# 1. Протяжка: линия вдоль Z с наклоном 10° (как на скриншоте)
	var a: Vector3 = _site + Vector3(-3.0, 0.0, -22.0)
	var b: Vector3 = _site + Vector3(4.8, 0.0, 22.0)
	sm._execute_line_formation(a, b)
	sm.call("order_queue_flush")
	await _wait_still(men, 40.0)
	var ld: Vector3 = (b - a).normalized()
	var lf := Vector3(ld.z, 0.0, -ld.x)
	var l0: Array = []
	for sid0 in sids:
		var q0: Vector3 = _slot_centre(int(sid0)) - _site
		l0.append('%s (%.1f, %.1f)' % [GameManager.squad_type(int(sid0)), q0.dot(ld), q0.dot(lf)])
	print('     после протяжки (вдоль линии, по фронту): ', l0)
	# 2. Ход в точку: курс под углом к фронту линии
	var ang: float = deg_to_rad(go_deg)
	var dest: Vector3 = _site + Vector3(cos(ang), 0.0, sin(ang)) * 34.0
	sm.order_at_world(dest, false)
	sm.call("order_queue_flush")
	await pframes(10)
	var gc := Vector3.ZERO
	var cs: Array = []
	for sid in sids:
		var c: Vector3 = _slot_centre(int(sid))
		cs.append(c)
		gc += c
	gc /= float(cs.size())
	var course: Vector3 = (GameManager.squads[int(sids[0])] as Dictionary).get("course", Vector3.RIGHT)
	course.y = 0.0
	course = course.normalized()
	var across := Vector3(-course.z, 0.0, course.x)
	# шеренги: по глубине, порог 1.5 м
	var loc: Array = []
	for c2 in cs:
		loc.append(Vector2(((c2 as Vector3) - gc).dot(across), ((c2 as Vector3) - gc).dot(course)))
	loc.sort_custom(func(x, y): return (x as Vector2).y > (y as Vector2).y)
	var rows: Array = []
	for p in loc:
		if rows.is_empty() or float(((rows[rows.size() - 1] as Array)[0] as Vector2).y) - (p as Vector2).y > 1.5:
			rows.append([p])
		else:
			(rows[rows.size() - 1] as Array).append(p)
	var depth_spread := 0.0
	var gap_spread := 0.0
	for row in rows:
		var ys: Array = []
		var xs: Array = []
		for p2 in (row as Array):
			ys.append((p2 as Vector2).y)
			xs.append((p2 as Vector2).x)
		ys.sort(); xs.sort()
		depth_spread = maxf(depth_spread, float(ys[ys.size() - 1]) - float(ys[0]))
		var gmin := INF
		var gmax := -INF
		for k in range(1, xs.size()):
			gmin = minf(gmin, float(xs[k]) - float(xs[k - 1]))
			gmax = maxf(gmax, float(xs[k]) - float(xs[k - 1]))
		if xs.size() >= 3:
			gap_spread = maxf(gap_spread, gmax - gmin)
	print('     центры (поперёк, глубина): ', loc)
	await _wait_still(men, 60.0)
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).take_damage(1e12)
	await pframes(20)
	return [depth_spread, gap_spread, rows.size()]

func _run() -> void:
	_Opt.goblin_village = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	main._clear_area_of_resources(_site, 90.0)
	for n2 in get_tree().get_nodes_in_group("all_units"):
		var u := n2 as Unit
		if u != null and not u.is_dead() and u.global_position.distance_to(_site) < 130.0:
			u.take_damage(1e12)
	await pframes(5)
	sm = main.selection_manager
	var i := 0
	for row in [[35.0, false, "A"], [-50.0, false, "B"], [35.0, true, "C"]]:
		i += 1
		var base: Array = await _scene(false, float(row[0]), bool(row[1]))
		var fix: Array = await _scene(true, float(row[0]), bool(row[1]))
		print("  %s. курс %+.0f° к фронту%s: без ручки ступеньки %.2f м, интервалы ±%.2f м, шеренг %d; с ручкой %.2f м, ±%.2f м, шеренг %d" % [
			String(row[2]), float(row[0]), ", два эшелона" if bool(row[1]) else "",
			float(base[0]), float(base[1]), int(base[2]), float(fix[0]), float(fix[1]), int(fix[2])])
		verdict("%s1 фронт ровный: центры отрядов одной шеренги в 0.6 м по глубине" % String(row[2]), float(fix[0]) <= 0.6, "%.2f м (было %.2f)" % [float(fix[0]), float(base[0])])
		verdict("%s2 интервалы между отрядами равные (разница ≤ 1.5 м)" % String(row[2]), float(fix[1]) <= 1.5, "%.2f м (было %.2f)" % [float(fix[1]), float(base[1])])
		verdict("%s3 шеренг столько, сколько эшелонов" % String(row[2]), int(fix[2]) == (2 if bool(row[1]) else 1), "%d" % int(fix[2]))
	_Opt.group_line_align = true
	_finish()
