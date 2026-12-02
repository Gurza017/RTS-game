extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД ВЫДЕЛЕНИЯ РАМКОЙ — КРУПНЫЕ ФИГУРЫ И НА ХОДУ (ТЗ 01.12.2026, вечер)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: рамка по большой группе иногда не берёт часть отрядов — особенно
## недавно подошедших, конницу и катапульту; клик по ним ненадёжен.
##   A — одиночная фигура (копейщик / всадник / катапульта) стоит, только что
##       подошла, идёт на ходу: рамка по ЧАСТИ нарисованной фигуры (бок и
##       туловище, ступни вне рамки, на ходу — хвостовой бок) выбирает отряд;
##       ЛКМ по нарисованной фигуре выбирает отряд;
##   B — группа (2 пехоты, лучники, конница на скаку, только что вставшая
##       катапульта): рамка вокруг нарисованных фигур выбирает ВСЕ отряды —
##       вызов рамки тем же кадром и настоящий ввод (push_input).
## Фигура — НАРИСОВАННАЯ (draw_position), как её видит игрок; размеры — по
## листам спрайтов (пехота 1.7 м, всадник ~2 м и ~1.9 м в длину, катапульта
## 2.1 × 2.1 м). Тик нарезан на 3 шарда (как в партии от 1200 бойцов).
## Запуск: godot --headless --path . res://qa_select2/Test.tscn -- nowait=1 [only=ab]
##   A/B: -- knob=box_select_body:false

const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER

## Рост и полуширина НАРИСОВАННОЙ фигуры, м
const FIG := {
	"spearman": [1.7, 0.3], "archer": [1.7, 0.3], "warrior": [1.7, 0.3],
	"horseman": [1.95, 0.95], "catapult": [2.1, 1.0],
}

var main = null
var sm = null
var cam: Camera3D = null
var _only := "ab"
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false
var _base := Vector3.ZERO

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 400.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_finish())
	add_child(dog)
	dog.start()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_select2: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _unit(kind: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = F
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(F, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _unit(kind, at + Vector3(float(i % cols) * step, 0.0, float(i / cols) * step))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _wipe(list: Array) -> void:
	for u in list:
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			(u as Unit).set_tick(false)
			(u as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(u as Unit).sync_row()

func _sel_sids() -> Dictionary:
	var out: Dictionary = {}
	for u in sm.selected_units:
		if is_instance_valid(u) and u is Unit:
			out[(u as Unit).squad_id] = true
	return out

func _scr(world: Vector3) -> Vector2:
	return cam.unproject_position(world)

func _right() -> Vector3:
	var r: Vector3 = cam.global_transform.basis.x
	r.y = 0.0
	return r.normalized()

## Экранный прямоугольник куска нарисованной фигуры: вбок s × [x0..x1] × полуширина,
## по высоте [y0..y1] × рост
func _fig_part(u: Unit, kind: String, s: float, x0: float, x1: float, y0: float, y1: float) -> Rect2:
	var d: Vector3 = u.draw_position()
	var h: float = FIG[kind][0]
	var hw: float = FIG[kind][1]
	var rt: Vector3 = _right()
	var r := Rect2(_scr(d + rt * (s * x0 * hw) + Vector3.UP * (y0 * h)), Vector2.ZERO)
	for xx in [x0, x1]:
		for yy in [y0, y1]:
			r = r.expand(_scr(d + rt * (s * xx * hw) + Vector3.UP * (yy * h)))
	return r

func _box(r: Rect2) -> void:
	sm._clear_selection()
	sm._handle_box_select(r.position, r.end, false)

func _click(scr: Vector2) -> void:
	sm._clear_selection()
	sm._last_lmb_click_id = 0
	sm._handle_single_click(scr, false)

func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.tick_shards_force = 3
	print("  ручка box_select_body = %s, шардов тика %d" % [str(_Opt.box_select_body), _Opt.tick_shards_force])
	sm = main.selection_manager
	cam = sm.camera
	var ford: Vector3 = main.ford_point()
	_base = Vector3(ford.x - 90.0, 0.0, ford.z + 40.0)
	main._clear_trees(_base, 80.0)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).set_tick(false)
			(n as Unit).global_position = Vector3(400.0, 0.0, 400.0)
			(n as Unit).sync_row()
	await pframes(10)
	main.set_process(false)
	cam.set_process(false)
	# Рамка по куску фигуры при min_height 22 и окне 720 — до 28 px, то есть
	# «небрежный клик»; стенду нужна именно рамка — камера ниже
	cam.min_height = 8.0
	if "a" in _only: await _a_single()
	if "b" in _only: await _b_group()
	_finish()

func _look(at: Vector3, h: float) -> void:
	cam.jump_to(at, h)
	cam._update_position()
	await frames(3)

## Дождаться, пока боец встанет (свойство с потолком в физкадрах)
func _wait_stop(u: Unit, cap: int) -> int:
	var n := 0
	while n < cap:
		await get_tree().physics_frame
		n += 1
		if u.state == Unit.State.IDLE and u.real_velocity().length() < 0.05:
			return n
	return n

func _a_single() -> void:
	print("\n═════ A. ОДИНОЧНАЯ ФИГУРА: РАМКА ПО ЧАСТИ РИСУНКА, ЛКМ ═════")
	var at := _base + Vector3(-30.0, 0.0, 0.0)
	for kind in ["spearman", "horseman", "catapult"]:
		for phase in ["стоит", "только что подошёл", "на ходу"]:
			var men: Array = _squad(kind, at, 1, 1, 1.0)
			var u: Unit = men[0]
			var sid: int = u.squad_id
			await _look(at + Vector3(4.0, 0.0, 0.0), 9.0)
			if phase == "только что подошёл":
				u.command_move(at + Vector3(6.0, 0.0, 0.0), false, Vector3.ZERO, false, true)
				var nf: int = await _wait_stop(u, 900)
				print("    %s встал за %d физкадров" % [kind, nf])
			elif phase == "на ходу":
				u.command_move(at + Vector3(60.0, 0.0, 0.0), false, Vector3.ZERO, false, true, true)
				await pframes(40)
			else:
				await pframes(20)
			# ── всё ниже — ОДНИМ кадром ──
			var lag: Vector3 = u.global_position - u.draw_position()
			lag.y = 0.0
			var vel: Vector3 = u.real_velocity()
			var sides: Array = [1.0, -1.0]
			if vel.length() > 0.3:
				sides = [-signf(vel.dot(_right()))]    # хвостовой бок
			var ok := 0
			var tried := 0
			var as_click0: int = sm.box_as_click
			var small := 0
			for s in sides:
				for part in [[0.4, 0.9, 0.45, 0.9], [0.3, 0.95, 0.15, 0.6]]:
					var r: Rect2 = _fig_part(u, kind, s, part[0], part[1], part[2], part[3])
					if maxf(r.size.x, r.size.y) <= 30.0:
						small += 1
					tried += 1
					_box(r)
					if _sel_sids().has(sid):
						ok += 1
			var via_click: int = sm.box_as_click - as_click0
			verdict("A %s, %s: рамка по части нарисованной фигуры выбирает отряд" % [kind, phase],
				ok == tried and via_click == 0,
				"%d из %d, разобрано как клик %d, мелких рамок %d, отставание рисунка %.2f м, скорость %.1f" % [
					ok, tried, via_click, small, lag.length(), vel.length()])
			var cok := 0
			var ctried := 0
			for s in sides:
				for xx in [0.0, 0.5]:
					for yy in [0.35, 0.65, 0.85]:
						ctried += 1
						var d: Vector3 = u.draw_position()
						_click(_scr(d + _right() * (s * xx * FIG[kind][1]) + Vector3.UP * (yy * FIG[kind][0])))
						if _sel_sids().has(sid):
							cok += 1
			verdict("A %s, %s: ЛКМ по нарисованной фигуре выбирает отряд" % [kind, phase], cok == ctried,
				"%d из %d" % [cok, ctried])
			sm._clear_selection()
			_wipe(men)
			await pframes(4)

func _group_rect(groups: Array) -> Rect2:
	var r := Rect2()
	var first := true
	for g in groups:
		var kind: String = (g[0] as Unit).stat_id
		for u in g:
			var pr: Rect2 = _fig_part(u, kind, 1.0, -1.0, 1.0, 0.0, 1.0)
			r = pr if first else r.merge(pr)
			first = false
	return r

func _mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if pressed else 0)
	get_tree().root.push_input(e, true)

func _move(pos: Vector2, rel: Vector2, held: bool) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if held else 0)
	get_tree().root.push_input(e, true)

func _real_drag(a: Vector2, b: Vector2) -> void:
	_move(a, Vector2.ZERO, false)
	await frames(1)
	_mouse(a, true)
	await frames(1)
	for i in range(1, 9):
		_move(a.lerp(b, float(i) / 8.0), (b - a) / 8.0, true)
		await frames(1)
	_mouse(b, false)
	await frames(2)

func _b_group() -> void:
	print("\n═════ B. ГРУППА: РАМКА ВОКРУГ ВСЕХ ═════")
	var at := _base + Vector3(10.0, 0.0, 20.0)
	var sp1: Array = _squad("spearman", at, 30, 10, 0.55)
	var sp2: Array = _squad("spearman", at + Vector3(0.0, 0.0, 3.0), 30, 10, 0.55)
	var ar: Array = _squad("archer", at + Vector3(7.0, 0.0, 0.0), 30, 10, 0.55)
	var hs: Array = _squad("horseman", at + Vector3(-14.0, 0.0, 6.5), 10, 5, 1.6)
	var ct: Array = _squad("catapult", at + Vector3(13.0, 0.0, 4.0), 1, 1, 1.0)
	var groups: Array = [sp1, sp2, ar, hs, ct]
	await pframes(10)
	# Конница — разгон вправо по кромке группы, катапульта — подходит на 5 м
	for u in hs:
		(u as Unit).command_move((u as Unit).global_position + Vector3(40.0, 0.0, 0.0), false, Vector3.ZERO, false, true, true)
	(ct[0] as Unit).command_move((ct[0] as Unit).global_position + Vector3(0.0, 0.0, 5.0), false, Vector3.ZERO, false, true)
	await _look(at + Vector3(2.0, 0.0, 3.0), 45.0)
	await pframes(30)
	# ── тем же кадром ──
	var want: Dictionary = {}
	for g in groups:
		want[(g[0] as Unit).squad_id] = true
	var r: Rect2 = _group_rect(groups)
	_box(r.grow(4.0))
	var got: Dictionary = _sel_sids()
	var miss: Array = []
	for sid in want.keys():
		if not got.has(sid):
			miss.append(GameManager.squad_type(sid))
	verdict("B1 рамка вокруг всех нарисованных фигур (конница на скаку) выбирает все отряды", miss.is_empty(),
		"пропущены %s, рамка %s" % [str(miss), str(r)])
	# Рамка, срезанная по кромке: правый край по левому боку катапульты, левый —
	# по передней половине головных всадников (ступни обоих вне рамки)
	var cut := r
	var cd: Vector2 = _scr((ct[0] as Unit).draw_position())
	var pxm: float = (_scr((ct[0] as Unit).draw_position() + _right()) - cd).length()
	cut.end.x = minf(cut.end.x, cd.x - 0.45 * pxm)
	var hmax := -INF
	for u in hs:
		# и нарисованная, и логическая точка (на скаку логика впереди рисунка)
		hmax = maxf(hmax, maxf(_scr((u as Unit).draw_position()).x, _scr((u as Unit).global_position).x))
	cut.position.x = maxf(cut.position.x, hmax + 0.45 * pxm)
	_box(cut)
	got = _sel_sids()
	miss.clear()
	for sid in want.keys():
		if not got.has(sid):
			miss.append(GameManager.squad_type(sid))
	verdict("B2 рамка, срезающая крайние фигуры по середине, выбирает все отряды", miss.is_empty(),
		"пропущены %s" % str(miss))
	# Настоящий ввод: конница успевает встать
	var nf: int = await _wait_stop(hs[0], 900)
	await _wait_stop(ct[0], 300)
	await pframes(3)
	sm.clear_selection()
	await frames(2)
	r = _group_rect(groups)
	if r.position.x < 360.0:
		print("    левый край рамки %.0f px — под мини-картой, сдвиг камеры" % r.position.x)
	await _real_drag(r.position - Vector2(6, 6), r.end + Vector2(6, 6))
	got = _sel_sids()
	miss.clear()
	for sid in want.keys():
		if not got.has(sid):
			miss.append(GameManager.squad_type(sid))
	verdict("B3 настоящая рамка вокруг группы (конница встала %d физкадров назад) выбирает все отряды" % nf, miss.is_empty(),
		"пропущены %s, рамка %s" % [str(miss), str(r)])
	sm._clear_selection()
	for g in groups:
		_wipe(g)
	await pframes(4)
