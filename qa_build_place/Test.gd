extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: РАЗМЕЩЕНИЕ ПОСТРОЕК (ТЗ 23.11.2026, п. 2)
##   A — точка здания == точка клика на РЕЛЬЕФЕ (каждый тип построек людей),
##       фантом стоит там же; прежний путь (плоскость y = 0) — для сравнения
##   B — второй дом вплотную (бок о бок, спереди, сзади) — отказ, фантом
##       красный; на честном зазоре — можно
##   C — обмер основания: block_circles и коробка проверки против низа рисунка
## headless — вердикты; в окне с `-- --out=<путь без .png>` — снимок ряда домов.
## Запуск: godot --headless --path . res://qa_build_place/Test.tscn
##         godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##               res://qa_build_place/Test.tscn -- --out=<путь> bg=1
## ═══════════════════════════════════════════════════════════════════════════

const F := Constants.FACTION_PLAYER
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const IDS := ["house", "house2", "house3", "barracks", "archery", "smithy", "tower",
	"storehouse", "market", "stable", "siege_workshop", "sheep_pen", "castle"]

var main = null
var cam: Camera3D = null
var _out := ""
var passed := 0
var failed: Array = []
var _placed: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			_out = String(a).substr(6)
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: стенд не уложился в 240 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])
	if ok:
		passed += 1
	else:
		failed.append(t)

func _finish() -> void:
	print("\n═════ ИТОГ qa_build_place: прошло %d, провалов: %d ═════" % [passed, failed.size()])
	for t in failed:
		print("  НЕ ПРОШЛО: %s" % t)
	get_tree().quit()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

## Режим размещения постройки id; клик ставит недострой (как GameManager.try_worker_build)
func _enter(id: String) -> void:
	var size: Vector3 = _UCfg.building_size(id)
	main.enter_building_placement({}, size, func(pos: Vector3):
		var site: Building = _CSite.new()
		site.faction = F
		site.target_id = id
		site.target_name = id
		site.build_time = 999.0
		site.build_size = size
		main.world_add(site)
		site.global_position = pos
		_placed.append(site), id, id)

## Экранная точка земли P в том же кадре (камера заморожена)
func _scr(p: Vector3) -> Vector2:
	return cam.unproject_position(p)

## Старый путь: плоскость y = 0
func _old_point(sp: Vector2) -> Vector3:
	var from: Vector3 = cam.project_ray_origin(sp)
	var dir: Vector3 = cam.project_ray_normal(sp)
	var wp: Vector3 = from + dir * (-from.y / dir.y)
	return Vector3(wp.x, main.get_terrain_height(wp.x, wp.z), wp.z)

func _clear_world() -> void:
	for b in _placed:
		if is_instance_valid(b):
			b.get_parent().remove_child(b)
			b.queue_free()
	_placed.clear()

## Сухая точка поля с заметным рельефом (|h| ≥ hmin) и без построек в 40 м
func _spot(hmin: float, sign_h: float) -> Vector3:
	var best := Vector3.INF
	for ix in range(-18, 19):
		for iz in range(-12, 13):
			var x: float = float(ix) * 10.0
			var z: float = float(iz) * 10.0
			var h: float = main.get_terrain_height(x, z)
			if h * sign_h < hmin:
				continue
			if main.is_water(x, z) or main.is_water(x, z + 8.0) or main.is_water(x, z - 8.0):
				continue
			var far := true
			for n in get_tree().get_nodes_in_group("all_buildings"):
				if (n as Node3D).global_position.distance_to(Vector3(x, h, z)) < 40.0:
					far = false
					break
			if far:
				return Vector3(x, h, z)
	return best

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	for n in ["enemy_ai", "goblin_ai", "gnoll_ai"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	cam = main.get("_camera")
	var P: Vector3 = _spot(0.45, 1.0)
	if not P.is_finite():
		P = _spot(0.2, 1.0)
	print("Точка опыта: (%.1f, %.2f, %.1f)" % [P.x, P.y, P.z])
	main.focus_camera_on(P)
	await frames(40)
	cam.set_process(false)
	main.set_process(false)
	await _block_a(P)
	_clear_world()
	await frames(2)
	await _block_b(P)
	await _block_c(P)
	_clear_world()
	await frames(2)
	await _block_d(P)
	_clear_world()
	await frames(2)
	await _block_e(P)
	_clear_world()
	await frames(2)
	await _block_f()
	_clear_world()
	if _out != "":
		await _shot(P)
	_finish()

# ─── A: точка здания == точка клика ─────────────────────────────────────────
func _block_a(P: Vector3) -> void:
	print("\n── A: точка постройки == точка клика (рельеф) ──")
	var worst := 0.0
	var worst_old := 0.0
	var worst_ghost := 0.0
	var worst_px := 0.0
	var k := 0
	for id in IDS:
		# Каждому типу — своя точка на склоне вокруг P (разные высоты рельефа)
		var q := Vector3(P.x - 24.0 + float(k % 5) * 12.0, 0.0, P.z - 6.0 + float(k / 5) * 12.0)
		q.y = main.get_terrain_height(q.x, q.z)
		k += 1
		_enter(id)
		var sp: Vector2 = _scr(q)
		var ghost_p: Vector3 = main.build_point(sp)
		var old_p: Vector3 = _old_point(sp)
		var want: Vector3 = main.build_point(sp)
		var n0: int = _placed.size()
		main._try_place_building(sp)
		var got: Vector3 = (_placed.back() as Node3D).global_position if _placed.size() > n0 else Vector3.INF
		var d: float = Vector2(got.x - want.x, got.z - want.z).length() if got.is_finite() else INF
		var dold: float = Vector2(old_p.x - q.x, old_p.z - q.z).length()
		# ТЗ 24.11.2026 (build_cursor_centre): под курсором — середина РИСУНКА;
		# ТЗ 26.11.2026 (build_click_foundation): середина ФУНДАМЕНТА на земле
		var mm: PackedFloat32Array = main.build_draw_metrics(String(id), _UCfg.building_size(String(id)))
		if got.is_finite():
			var mid: Vector3 = got
			if _Opt.build_click_foundation:
				var fc: Vector2 = main.build_foundation_centre(String(id), _UCfg.building_size(String(id)))
				mid = Vector3(got.x + fc.x, got.y, got.z + fc.y)
			elif not mm.is_empty() and _Opt.build_cursor_centre:
				mid = Vector3(got.x + mm[0], got.y + (mm[3] + mm[4]) * 0.5, got.z + mm[2])
			worst_px = maxf(worst_px, _scr(mid).distance_to(sp))
		var dgh: float = Vector2(ghost_p.x - got.x, ghost_p.z - got.z).length() if got.is_finite() else INF
		# Экранный сдвиг низа рисунка от точки клика, px
		var px_new: float = _scr(got).distance_to(sp) if got.is_finite() else INF
		var px_old: float = _scr(old_p).distance_to(sp)
		print("  %-15s h=%+.2f  новое: %.3f м (%.1f px)  прежнее y=0: %.3f м (%.1f px)  фантом↔здание %.3f м" % [
			id, q.y, d, px_new, dold, px_old, dgh])
		worst = maxf(worst, d)
		worst_old = maxf(worst_old, dold)
		worst_ghost = maxf(worst_ghost, dgh)
	verdict("A1 здание встаёт в точку размещения курсора (build_point, все %d типов, ≤ 0.05 м)" % IDS.size(),
		worst <= 0.05, "худшее %.3f м; прежний путь давал до %.3f м" % [worst, worst_old])
	verdict("A1б под курсором %s (≤ 6 px)" % ("середина фундамента" if _Opt.build_click_foundation
		else "середина рисунка постройки"), worst_px <= 6.0, "худшее %.1f px" % worst_px)
	verdict("A2 фантом стоит там же, где встанет здание (≤ 0.01 м)", worst_ghost <= 0.01,
		"%.4f м" % worst_ghost)
	verdict("A3 прежний путь y = 0 действительно смещал (рельеф стенда ≥ 0.2 м)", worst_old > 0.15,
		"%.3f м" % worst_old)

# ─── B: наложение ───────────────────────────────────────────────────────────
func _block_b(P: Vector3) -> void:
	print("\n── B: второй дом вплотную ──")
	var size: Vector3 = _UCfg.building_size("house")
	var m: PackedFloat32Array = main.build_draw_metrics("house", size)
	print("  дом: коробка %.2f×%.2f, рисунок cx=%.2f half_w=%.2f z=%.2f низ=%.2f верх=%.2f (м)" % [
		size.x, size.z, m[0], m[1], m[2], m[3], m[4]])
	_enter("house")
	main._try_place_building(_scr(P))
	await frames(3)
	var first: Building = _placed.back()
	var gp: Vector3 = first.global_position
	var w: float = maxf(size.x, m[1] * 2.0)
	var gap: float = _Opt.build_gap_m
	var hdraw: float = m[4] - m[3]
	var cases := [
		["B1 бок о бок вплотную (шаг = ширине)", Vector3(w, 0, 0), false],
		["B2 бок о бок внахлёст на полдома", Vector3(w * 0.5, 0, 0), false],
		["B3 спереди в 2 м (крыша переднего на заднем)", Vector3(0, 0, 2.0), false],
		["B4 сзади в 3 м (основания врозь; при плотной застройке можно — крыша на 37 % заднего)", Vector3(0, 0, -3.0), _Opt.build_dense],
		# Плотная застройка (ТЗ 24.11.2026, build_dense): крыша переднего дома
		# вправе лечь на нижнюю часть заднего — в 4 м МОЖНО; без ручки — нельзя
		["B4б спереди в 4 м: основания врозь, крыша на нижней части заднего", Vector3(0, 0, 4.0), _Opt.build_dense],
		["B4в сзади в 4 м: то же с другой стороны", Vector3(0, 0, -4.0), _Opt.build_dense],
		["B4г спереди в 2.4 м: крыша закрывает задний больше чем наполовину", Vector3(0, 0, 2.4), false],
		["B5 бок о бок с зазором", Vector3(w + gap + 0.15, 0, 0), true],
		["B6 спереди на высоту рисунка + допуск", Vector3(0, 0, hdraw + 0.6), true],
		["B7 по диагонали (вбок с зазором и чуть вперёд)", Vector3(w + gap + 0.15, 0, 1.5), true],
	]
	for c in cases:
		var off: Vector3 = c[1]
		var q: Vector3 = gp + off
		var ok: bool = main.build_spot_free(q.x, q.z, "house", size)
		verdict(String(c[0]), ok == bool(c[2]), "свободно=%s (%s) смещение (%.2f, %.2f)" % [
			ok, main.build_block_reason, off.x, off.z])
	# Клик вплотную настоящим путём: отказ, режим размещения не сброшен, фантом красный
	var rej0: int = main.build_overlap_rejects
	var n0: int = _placed.size()
	_enter("house")
	var q2: Vector3 = gp + Vector3(w, 0, 0)
	q2.y = main.get_terrain_height(q2.x, q2.z)
	main._try_place_building(_scr(q2))
	verdict("B8 клик вплотную — отказ, площадка не встала", _placed.size() == n0 \
		and main.build_overlap_rejects == rej0 + 1, "отказов +%d, площадок +%d" % [
		main.build_overlap_rejects - rej0, _placed.size() - n0])
	verdict("B9 режим размещения не сброшен отказом", main._phase == main.Phase.PLACING_BUILDING)
	var ghost_ok: bool = main.build_spot_free(q2.x, q2.z, main._placing_id, main._placing_size)
	main._tint_ghost(ghost_ok)
	verdict("B10 фантом в этой точке красный", not main._ghost_ok)
	var q3: Vector3 = gp + Vector3(w + gap + 0.15, 0, 0)
	q3.y = main.get_terrain_height(q3.x, q3.z)
	main._try_place_building(_scr(q3))
	verdict("B11 на зазоре дом ставится", _placed.size() == n0 + 1)
	# Готовое здание (не недострой) тоже держит место, и чужое тоже
	var red: Building = _CSite.make_building("barracks")
	red.faction = Constants.FACTION_ENEMY
	main.world_add(red)
	var rp := gp + Vector3(0, 0, -14.0)
	red.global_position = Vector3(rp.x, main.get_terrain_height(rp.x, rp.z), rp.z)
	_placed.append(red)
	await frames(3)
	verdict("B12 чужое готовое здание тоже держит место",
		not main.build_spot_free(rp.x + 1.0, rp.z, "house", size), main.build_block_reason)
	if main._phase == main.Phase.PLACING_BUILDING:
		main._refund_and_cancel()

# ─── C: основание против низа рисунка ───────────────────────────────────────
func _block_c(P: Vector3) -> void:
	print("\n── C: основание (block_circles, коробка проверки) против низа рисунка ──")
	var k := 0
	var worst_x := 0.0
	var worst_cover := 0.0
	var worst_foot := 0.0
	for id in IDS:
		var b: Building = _CSite.make_building(id)
		if b == null:
			continue
		b.faction = F
		main.world_add(b)
		var q := Vector3(P.x + 40.0 + float(k % 4) * 16.0, 0.0, P.z + 30.0 + float(k / 4) * 16.0)
		k += 1
		b.global_position = Vector3(q.x, main.get_terrain_height(q.x, q.z), q.z)
		_placed.append(b)
		await frames(2)
		if b._draw_half_w <= 0.0:
			print("  %-15s рисунка нет — пропуск" % id)
			continue
		var c: PackedFloat32Array = b.block_circles()
		var bx0 := INF
		var bx1 := -INF
		var bz0 := INF
		var bz1 := -INF
		var i := 0
		while i + 2 < c.size():
			bx0 = minf(bx0, c[i] - c[i + 2]); bx1 = maxf(bx1, c[i] + c[i + 2])
			bz0 = minf(bz0, c[i + 1] - c[i + 2]); bz1 = maxf(bz1, c[i + 1] + c[i + 2])
			i += 3
		var gp: Vector3 = b.global_position
		var dx0: float = gp.x + b._draw_cx - b._draw_half_w
		var dx1: float = gp.x + b._draw_cx + b._draw_half_w
		# Низ рисунка на экране ложится на землю в z₀ − base_y (v = y − z, 45°)
		var foot_z: float = gp.z + b._draw_z - b._draw_base_y
		var mm: PackedFloat32Array = main._bld_metrics_of(b)
		var boxes: Array = main._bld_boxes(gp.x, gp.z, gp.y, b.build_size, mm)
		var fr: Rect2 = boxes[0]
		var ex: float = maxf(absf(bx0 - dx0), absf(bx1 - dx1)) if c.size() > 0 else -1.0
		print("  %-15s рисунок x[%.2f..%.2f] низ на земле z=%.2f | круги x[%.2f..%.2f] z[%.2f..%.2f] (перед кругов − низ рисунка = %+.2f м) | коробка проверки x[%.2f..%.2f] z[%.2f..%.2f]" % [
			id, dx0 - gp.x, dx1 - gp.x, foot_z - gp.z, bx0 - gp.x, bx1 - gp.x, bz0 - gp.z, bz1 - gp.z,
			(bz1 - foot_z) if c.size() > 0 else 0.0,
			fr.position.x - gp.x, fr.end.x - gp.x, fr.position.y - gp.z, fr.end.y - gp.z])
		if c.size() > 0:
			worst_x = maxf(worst_x, ex)
			worst_foot = maxf(worst_foot, absf(bz1 - foot_z))
		# Коробка проверки обязана покрыть нарисованное основание (ширину и низ)
		var cover: float = maxf(maxf(fr.position.x - dx0, dx1 - fr.end.x), foot_z - fr.end.y)
		worst_cover = maxf(worst_cover, cover)
	verdict("C1 круги фундамента по ширине = нарисованной ширине (± BLOCK_INSET + 0.05)",
		worst_x <= Building.BLOCK_INSET + 0.05, "худшее %.3f м" % worst_x)
	verdict("C1б перед кругов фундамента — у низа рисунка на земле (± 0.5 м)",
		worst_foot <= 0.5, "худшее %.3f м" % worst_foot)
	verdict("C2 коробка проверки размещения покрывает низ рисунка (ширину и подошву)",
		worst_cover <= 0.001, "худшее %.3f м" % worst_cover)

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

## Смертью, а не queue_free: строка ядра, сетка и отряд снимаются только так
func _kill(u) -> void:
	if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
		(u as Unit).take_damage(1e9)

# ─── D: фантом → стройка → готовое здание — одна линия земли ──────────────
## ТЗ 26.11.2026, п. 1: прежде рисунок недостроя сдвигался к камере по ширине
## СВОЕЙ картинки (front_shift_for по Castle_Construction / House_Construction),
## и его подошва ложилась не туда, где у фантома и готового здания
func _block_d(P: Vector3) -> void:
	print("\n── D: подошва рисунка: фантом (готовое здание) против недостроя ──")
	var worst := 0.0
	var k := 0
	for id in IDS:
		var size: Vector3 = _UCfg.building_size(String(id))
		var m: PackedFloat32Array = main.build_draw_metrics(String(id), size)
		if m.is_empty():
			continue
		var q := Vector3(P.x - 30.0 + float(k % 5) * 14.0, 0.0, P.z - 14.0 + float(k / 5) * 14.0)
		k += 1
		q.y = main.get_terrain_height(q.x, q.z)
		var site: Building = _CSite.new()
		site.faction = F
		site.target_id = String(id)
		site.target_name = String(id)
		site.build_time = 999.0
		site.build_size = size
		main.world_add(site)
		site.global_position = q
		_placed.append(site)
		var made: Building = _CSite.make_building(String(id))
		made.faction = F
		main.world_add(made)
		made.global_position = q + Vector3(0.0, 0.0, -40.0 if P.z > 0.0 else 40.0)
		_placed.append(made)
		await frames(2)
		if site._draw_half_w < 0.0:
			continue
		var f_ghost: float = m[2] - m[3]
		var f_site: float = site._draw_z - site._draw_base_y
		var f_made: float = made._draw_z - made._draw_base_y if made._draw_half_w >= 0.0 else f_ghost
		var v_ghost: float = (m[3] + m[4]) * 0.5 - m[2]
		var v_site: float = (site._draw_base_y + site._draw_top_y) * 0.5 - site._draw_z
		print("  %-15s подошва на земле: фантом %+.2f  стройка %+.2f  здание %+.2f м | середина рисунка на экране: фантом %+.2f  стройка %+.2f (м над началом)" % [
			id, f_ghost, f_site, f_made, v_ghost, v_site])
		worst = maxf(worst, maxf(absf(f_site - f_ghost), absf(f_made - f_ghost)))
	if _Opt.site_foot_match:
		verdict("D1 подошва недостроя и готового здания — на линии фантома (≤ 0.05 м)", worst <= 0.05,
			"худшее %.3f м" % worst)
	else:
		print("  (site_foot_match выключен — худший разнос %.3f м)" % worst)

# ─── E: рабочие на стройке — зазор до передней грани фундамента ──────────
func _block_e(P: Vector3) -> void:
	print("\n── E: рабочий на стройке — зазор до передней грани фундамента ──")
	main._clear_trees(P, 45.0)
	var ids := ["house", "barracks", "smithy", "tower", "castle"]
	var workers: Array = []
	var worst := 0.0
	var worst_old := 0.0
	var push_bad := 0
	var k := 0
	for id in ids:
		var size: Vector3 = _UCfg.building_size(id)
		var q := Vector3(P.x - 30.0 + float(k) * 15.0, 0.0, P.z + 6.0)
		k += 1
		q.y = main.get_terrain_height(q.x, q.z)
		var site: Building = _CSite.new()
		site.faction = F
		site.target_id = id
		site.target_name = id
		site.build_time = 9999.0
		site.build_size = size
		main.world_add(site)
		site.global_position = q
		_placed.append(site)
		await pframes(2)
		var w: Unit = load("res://scenes/units/Worker.tscn").instantiate()
		w.faction = F
		main.world_add(w)
		var s0 := q + Vector3(0.3, 0.0, 7.0)
		w.global_position = Vector3(s0.x, main.get_terrain_height(s0.x, s0.z), s0.z)
		w.sync_row()
		workers.append(w)
		(w as Worker).command_build(site)
		var still := 0
		var last: Vector3 = w.global_position
		for _f in range(900):
			await get_tree().physics_frame
			var p: Vector3 = w.global_position
			still = still + 1 if p.distance_to(last) < 0.001 else 0
			last = p
			if (w as Worker)._build_settled and still >= 30:
				break
		var front: float = site.wall_front_z()
		var gap: float = w.global_position.z - (q.z + front)
		# Прежняя формула: max(FRONT_EDGE, _draw_z) + WORK_PAD и добор до
		# BUILD_STAND_PAD + SLOT_SETTLE не доходя (двойной отступ)
		var old_gap: float = maxf(_CSite.FRONT_EDGE, site._draw_z) + _CSite.WORK_PAD \
			+ Worker.BUILD_STAND_PAD + 0.12 - front
		var ss = site.get("_site_sprite")
		var mat: ShaderMaterial = null
		if ss != null and is_instance_valid(ss):
			mat = ((ss as MeshInstance3D).mesh as QuadMesh).material as ShaderMaterial
		var push: float = float(mat.get_shader_parameter("depth_push")) if mat != null else 0.0
		var want_push: float = Building.sort_push(site._draw_base_y) if _Opt.build_stand_close else 0.0
		if absf(push - want_push) > 0.01:
			push_bad += 1
		print("  %-9s settled=%s  зазор до передней грани %.2f м (прежняя формула ~%.2f м)  сдвиг сортировки %.2f (ждали %.2f)" % [
			id, str((w as Worker)._build_settled), gap, old_gap, push, want_push])
		worst = maxf(worst, absf(gap - Building.STAND_FRONT_GAP) if _Opt.build_stand_close else gap)
		worst_old = maxf(worst_old, old_gap)
	if _Opt.build_stand_close:
		verdict("E1 рабочий стоит у передней грани фундамента (%.2f ± 0.15 м)" % Building.STAND_FRONT_GAP,
			worst <= 0.15, "худшее отклонение %.2f м; прежняя формула давала до %.2f м" % [worst, worst_old])
		verdict("E2 точка сортировки рисунка стройки — у подошвы (depth_push = низ × cos наклона)",
			push_bad == 0, "расхождений %d" % push_bad)
	for w in workers:
		_kill(w)
	await pframes(3)

# ─── F: край карты ─────────────────────────────────────────────────────────
func _block_f() -> void:
	print("\n── F: постройка у края карты ──")
	var lx: float = main.MAP_HALF_X - main.MAP_EDGE_MARGIN
	var lz: float = main.MAP_HALF_Z - main.MAP_EDGE_MARGIN
	var worst := 0.0
	var worst_old := 0.0
	for id in ["house", "barracks", "castle", "tower", "market"]:
		var size: Vector3 = _UCfg.building_size(id)
		var m: PackedFloat32Array = main.build_draw_metrics(id, size)
		var line := "  %-9s зазор фундамент → край ходьбы:" % id
		for side in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
			var c: Vector2 = main.clamp_build_origin(side.x * 1000.0, side.y * 1000.0, id, size)
			var fr: Rect2 = main._bld_boxes(c.x, c.y, 0.0, size, m)[0]
			var o: Rect2 = main._bld_boxes(side.x * main.MAP_CLAMP_X, side.y * main.MAP_CLAMP_Z, 0.0, size, m)[0]
			var gap: float
			var gap_old: float
			if side.x < 0.0:
				gap = fr.position.x + lx; gap_old = o.position.x + lx
			elif side.x > 0.0:
				gap = lx - fr.end.x; gap_old = lx - o.end.x
			elif side.y < 0.0:
				gap = fr.position.y + lz; gap_old = o.position.y + lz
			else:
				gap = lz - fr.end.y; gap_old = lz - o.end.y
			line += "  %s %.2f (было %.2f)" % [["лево", "право", "верх", "низ"][[Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)].find(side)], gap, gap_old]
			worst = maxf(worst, absf(gap))
			worst_old = maxf(worst_old, gap_old)
		print(line)
	if _Opt.build_edge_footprint:
		verdict("F1 фундамент встаёт вплотную к краю поля ходьбы со всех сторон (≤ 0.05 м)", worst <= 0.05,
			"худшее %.3f м; прежний предел MAP_CLAMP давал до %.2f м" % [worst, worst_old])
	# Настоящим курсором: левый верхний угол, курсор за краем карты
	var corner := Vector3(-lx + 6.0, 0.0, -lz + 6.0)
	(cam as RTSCamera).jump_to(corner, 26.0)
	await frames(6)
	_enter("house")
	var size_h: Vector3 = _UCfg.building_size("house")
	var outside := Vector3(-lx - 3.0, 0.0, -lz - 3.0)
	var sp: Vector2 = _scr(outside)
	var gp: Vector3 = main.build_point(sp)
	var fr2: Rect2 = main._bld_boxes(gp.x, gp.z, 0.0, size_h, main.build_draw_metrics("house", size_h))[0]
	var n0: int = _placed.size()
	main._try_place_building(sp)
	var placed: bool = _placed.size() > n0
	print("  угол курсором: начало (%.2f, %.2f), фундамент x %.2f..%.2f z %.2f..%.2f, поставлено=%s" % [
		gp.x, gp.z, fr2.position.x, fr2.end.x, fr2.position.y, fr2.end.y, str(placed)])
	if _Opt.build_edge_footprint:
		verdict("F2 угол карты настоящим курсором: фундамент у краёв (≤ 0.05 м), дом ставится",
			placed and absf(fr2.position.x + lx) <= 0.05 and absf(fr2.position.y + lz) <= 0.05,
			"лево %.3f верх %.3f" % [fr2.position.x + lx, fr2.position.y + lz])
	if main._phase == main.Phase.PLACING_BUILDING:
		main._refund_and_cancel()

# ─── Снимок: ряд домов бок о бок + дом спереди на допустимом зазоре ─────────
func _shot(P: Vector3) -> void:
	_clear_world()
	var size: Vector3 = _UCfg.building_size("house")
	var m: PackedFloat32Array = main.build_draw_metrics("house", size)
	var w: float = maxf(size.x, m[1] * 2.0) + _Opt.build_gap_m + 0.15
	var hdraw: float = m[4] - m[3]
	var pts := [Vector3(-w, 0, 0), Vector3(0, 0, 0), Vector3(w, 0, 0), Vector3(0, 0, hdraw + 0.6),
		Vector3(-2.0 * w, 0, hdraw + 0.6)]
	var ids := ["house", "house2", "house3", "barracks", "tower"]
	# Каждую ставим в ближайшее СВОБОДНОЕ место от желаемой точки (шаг 0.25 м
	# вправо для ряда, вперёд для второго ряда) — так, как разрешит игра
	for i in range(pts.size()):
		var qq: Vector3 = P + pts[i]
		var step: Vector3 = Vector3(0.25, 0, 0) if pts[i].z == 0.0 else Vector3(0, 0, 0.25)
		var tries := 0
		while not main.build_spot_free(qq.x, qq.z, ids[i], _UCfg.building_size(ids[i])) and tries < 80:
			qq += step
			tries += 1
		print("  снимок: %s в (%+.2f, %+.2f) от точки опыта, сдвиг до свободного %.2f м" % [ids[i],
			qq.x - P.x, qq.z - P.z, float(tries) * 0.25])
		var b: Building = _CSite.make_building(ids[i])
		b.faction = F
		main.world_add(b)
		b.global_position = Vector3(qq.x, main.get_terrain_height(qq.x, qq.z), qq.z)
		_placed.append(b)
	main._clear_trees(P, 30.0)
	(cam as RTSCamera).jump_to(P + Vector3(0, 0, 3), 26.0)
	await frames(30)
	# Фантом дома вплотную справа — красный
	_enter("house")
	var q2: Vector3 = (_placed[2] as Node3D).global_position + Vector3(1.8, 0, 0)
	q2.y = main.get_terrain_height(q2.x, q2.z)
	main._ghost.global_position = q2
	main._tint_ghost(main.build_spot_free(q2.x, q2.z, "house", size))
	await frames(10)
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(_out + ".png")
	print("СНИМОК: %s.png" % _out)
