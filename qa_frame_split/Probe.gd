extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ИЗ ЧЕГО СОСТОИТ КАДР» (05.11.2026, аудит телеметрии партии .exe)
## ═══════════════════════════════════════════════════════════════════════════
## Телеметрия партии владельца: кадр 18.6 мс при физтике 5.2 и визуальном
## проходе 1.6 — двенадцать миллисекунд «где-то ещё». Зонд режет КАЖДЫЙ кадр
## стенными часами на секции главного цикла движка:
##   phys  — от первого _physics_process кадра до первого _process (все физшаги
##           кадра, включая сервер физики и отложенные вызовы между ними);
##   proc  — от первого до последнего _process (приоритеты ±1e6);
##   post  — от последнего _process до начала следующего кадра: очередь
##           отложенных вызовов, отрисовка RenderingServer, swap, ожидание GPU.
## Внутри post — отрисовка CPU/GPU вьюпорта (честный замер движка), внутри
## proc — подсистемы sys_meter и визуальный проход vis_meter.
## Сцена — слепок партии (save=), тела догоняются до corpses= (5000 — как в
## партии владельца), камера над самым густым боем. Затем:
##   ab=ручка:значение,...   — A/B ЧЕРЕДОВАНИЕМ по ручкам perf_config
##   off=имя,...             — A/B «выключить подсистему» (см. _toggle)
## Вердиктов нет.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path . \
##     res://qa_frame_split/Probe.tscn -- bg=1 save=user://save_3.tts corpses=5000 \
##     warm=20 win=4 wins=3 rounds=3 res=1920x1080 out=<путь> [off=corpses,fog] [ab=...]
const _Opt := preload("res://scripts/perf_config.gd")
var main: Node
var _save := "user://save_3.tts"
var _corpses := 5000
var _warm := 20.0
var _win := 4.0
var _wins := 3
var _rounds := 3
var _res := Vector2i(1920, 1080)
var _out := ""
var _ab: Array = []
var _off: Array = []
var _census := false
var _prof := false
var _takeover := false
## Перехваченные узлы: [узел, имя, был ли _process, был ли _physics_process]
var _taken: Array = []
var _take_us: Dictionary = {}
var _log: FileAccess = null
var _vp_rid: RID

# ── СЕКЦИИ КАДРА ────────────────────────────────────────────────────────────
var _t_phys0: int = 0          # первый _physics_process кадра (0 — физшага не было)
var _t_proc0: int = 0
var _t_proc1: int = 0
var _t_prev_proc0: int = 0
var _t_prev_proc1: int = 0
var _acc := {}                 # сумма по окну
var _frames := 0
var _deltas: PackedFloat32Array = PackedFloat32Array()
var _measuring := false

class _Edge extends Node:
	var probe = null
	var last := false
	func _process(_d: float) -> void:
		if probe != null:
			probe._edge_proc(last)
	func _physics_process(_d: float) -> void:
		if probe != null and not last:
			probe._edge_phys()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("save="): _save = s.substr(5)
		elif s.begins_with("corpses="): _corpses = int(s.substr(8))
		elif s.begins_with("warm="): _warm = float(s.substr(5))
		elif s.begins_with("win="): _win = float(s.substr(4))
		elif s.begins_with("wins="): _wins = int(s.substr(5))
		elif s.begins_with("rounds="): _rounds = int(s.substr(7))
		elif s.begins_with("out="): _out = s.substr(4)
		elif s.begins_with("res="):
			var p := s.substr(4).split("x")
			if p.size() == 2: _res = Vector2i(int(p[0]), int(p[1]))
		elif s.begins_with("ab="):
			for kv in s.substr(3).split(","): _ab.append(String(kv))
		elif s == "census=1": _census = true
		elif s == "prof=1": _prof = true
		elif s == "take=1": _takeover = true
		elif s.begins_with("off="):
			for kv in s.substr(4).split(","): _off.append(String(kv))
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		DisplayServer.window_set_size(_res)
	var first := _Edge.new()
	first.probe = self
	first.process_priority = -1000000
	first.process_physics_priority = -1000000
	add_child(first)
	var last := _Edge.new()
	last.probe = self
	last.last = true
	last.process_priority = 1000000
	add_child(last)
	get_tree().create_timer(900.0).timeout.connect(func():
		_note("СТОРОЖ: зонд не завершился")
		get_tree().quit())
	call_deferred("_run")

func _edge_phys() -> void:
	if _t_phys0 == 0:
		_t_phys0 = Time.get_ticks_usec()

func _edge_proc(is_last: bool) -> void:
	var now: int = Time.get_ticks_usec()
	if is_last:
		_t_proc1 = now
		if _measuring:
			_add("proc", now - _t_proc0)
		return
	_t_proc0 = now
	if _measuring and _t_prev_proc0 > 0:
		var start_next: int = _t_phys0 if _t_phys0 > 0 else now
		_add("frame", now - _t_prev_proc0)
		_add("phys", (now - _t_phys0) if _t_phys0 > 0 else 0)
		# _t_proc1 ещё от ПРОШЛОГО кадра: последний край этого кадра не прошёл
		_add("post", start_next - _t_proc1)
		_add("rcpu", int(1000.0 * (RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid)
			+ RenderingServer.get_frame_setup_time_cpu())))
		_add("rgpu", int(1000.0 * RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)))
		_add("draws", int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		_add("prims", int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000)
		_deltas.append(float(now - _t_prev_proc0) * 0.001)
		_frames += 1
	_t_prev_proc0 = now
	_t_prev_proc1 = _t_proc1
	_t_phys0 = 0

func _add(k: String, v: int) -> void:
	_acc[k] = int(_acc.get(k, 0)) + v

func _note(line: String) -> void:
	print(line)
	if _log != null:
		_log.store_line(line)
		_log.flush()

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _hot_spot() -> Vector3:
	var xs: Array = []
	var zs: Array = []
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and (u as Unit).state == Unit.State.ATTACKING:
			xs.append((u as Unit).position.x)
			zs.append((u as Unit).position.z)
	if xs.size() < 20:
		for u in GameManager._live_units:
			if u != null and is_instance_valid(u):
				xs.append((u as Unit).position.x)
				zs.append((u as Unit).position.z)
	if xs.is_empty():
		return Vector3.INF
	xs.sort(); zs.sort()
	return Vector3(xs[xs.size() / 2], 0.0, zs[zs.size() / 2])

## Тела — как в партии: павшие лежат там, где стоит армия. Шаблон — живой
## боец (поза мертвого берётся у него), тело сдвигается в случайную точку
## около него (move_now); seed свой, общий поток партии не трогаем
func _fill_corpses() -> void:
	var cr = GameManager.corpses
	if cr == null or _corpses <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var live: Array = []
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			live.append(u)
	if live.is_empty():
		return
	var wr: Node3D = main.world_root()
	var guard := 0
	while cr.count() < _corpses and guard < _corpses * 2:
		guard += 1
		var u: Unit = live[rng.randi() % live.size()]
		var p: Vector3 = u.position
		var c = cr.spawn(u, wr, GameManager.get_terrain_height(p.x, p.z))
		if c != null:
			var a: float = rng.randf() * TAU
			var r: float = 3.0 + rng.randf() * 25.0
			cr.move_now(c, p + Vector3(cos(a) * r, 0.0, sin(a) * r))
	cr.flush()

func _window(tag: String) -> Dictionary:
	_Opt.tick_reset()
	_Opt.vis_reset()
	_Opt.sys_reset()
	_acc = {}
	_frames = 0
	_deltas = PackedFloat32Array()
	_measuring = true
	var t0 := Time.get_ticks_usec()
	while (Time.get_ticks_usec() - t0) < int(_win * 1e6):
		await get_tree().process_frame
	_measuring = false
	var n: float = maxf(1.0, float(_frames))
	var r := {}
	for k in _acc:
		r[k] = float(_acc[k]) / n / (1.0 if k == "draws" or k == "prims" else 1000.0)
	for k in ["frame", "phys", "proc", "post", "rcpu", "rgpu", "draws", "prims"]:
		if not r.has(k): r[k] = 0.0
	r["fps"] = 1000.0 / maxf(0.001, float(r["frame"]))
	r["tick"] = _Opt.tick_ms()
	r["vis"] = _Opt.vis_ms()
	var srt: Array = Array(_deltas)
	srt.sort()
	r["p95"] = float(srt[int(float(srt.size() - 1) * 0.95)]) if not srt.is_empty() else 0.0
	r["worst"] = float(srt[srt.size() - 1]) if not srt.is_empty() else 0.0
	var sys: Array = _Opt.sys_report()
	var sl := ""
	var sys_sum := 0.0
	for row in sys:
		var ms: float = float(row[1]) / 1000.0 / n
		r["sys_" + String(row[0])] = ms
		if not String(row[0]).begins_with("ai_") and not String(row[0]).begins_with("cm_") \
				and not String(row[0]).begins_with("br_") and not String(row[0]).begins_with("ld_"):
			sys_sum += ms
		if ms >= 0.05:
			sl += " %s %.2f" % [String(row[0]), ms]
	r["sys_sum"] = sys_sum
	_note("%s: FPS %.1f кадр %.2f (p95 %.1f, худш %.1f) | phys %.2f [тик армии %.2f] | proc %.2f [визуал %.2f] | post %.2f [рендер CPU %.2f GPU %.2f] вызовов %.0f, треуг. %.0fk | бойцов %d тел %d" % [
		tag, r["fps"], r["frame"], r["p95"], r["worst"], r["phys"], r["tick"], r["proc"], r["vis"],
		r["post"], r["rcpu"], r["rgpu"], r["draws"], r["prims"],
		GameManager._live_units.size(), GameManager.corpses.count() if GameManager.corpses != null else -1])
	_note("    sys:" + sl)
	return r

func _set_knob(kv: String) -> String:
	var p: PackedStringArray = kv.split(":")
	var name: String = p[0]
	var oi = _Opt.new()
	var old: Variant = oi.get(name)
	var v: Variant = p[1]
	if typeof(old) == TYPE_BOOL:
		v = p[1] == "1" or p[1] == "true"
	elif typeof(old) == TYPE_INT:
		v = int(p[1])
	elif typeof(old) == TYPE_FLOAT:
		v = float(p[1])
	oi.set(name, v)
	return "%s:%s" % [name, str(old)]

## Выключатели подсистем: on=false — выключить. Возвращает false, если имени нет
var _hidden: Array = []
func _toggle(name: String, on: bool) -> bool:
	match name:
		"corpses":
			_vis_of_script("res://scripts/CorpseRenderer.gd", on)
		"units_draw":
			var far = GameManager.far_units
			for b in (far.get("_buckets") as Dictionary).values():
				if b != null and ("mmi" in b) and b.mmi != null:
					(b.mmi as Node3D).visible = on
		"fog":
			if GameManager.fog != null:
				GameManager.fog.enabled = on
				(GameManager.fog as Node3D).visible = on
		"hud":
			if main.hud != null:
				(main.hud as CanvasLayer).visible = on
				(main.hud as Node).set_process(on)
		"minimap":
			if main.minimap != null:
				main.minimap.visible = on
				main.minimap.set_process(on)
		"canvas":
			for n in _all_nodes():
				if n is CanvasLayer:
					if not on:
						if (n as CanvasLayer).visible:
							_hidden.append(n)
							(n as CanvasLayer).visible = false
			if on:
				for n2 in _hidden:
					if is_instance_valid(n2): (n2 as CanvasLayer).visible = true
				_hidden.clear()
		"veg":
			if GameManager.veg != null and GameManager.veg is Node:
				for c in (GameManager.veg as Node).find_children("*", "MultiMeshInstance3D", true, false):
					(c as Node3D).visible = on
			else:
				_vis_of_script("res://scripts/VegetationRenderer.gd", on)
		"ai":
			for f in ["enemy_ai", "goblin_ai"]:
				var nd = main.get(f)
				if nd != null:
					(nd as Node).set_process(on)
					(nd as Node).set_physics_process(on)
		"arrows":
			_vis_of_script("res://scripts/ArrowRenderer.gd", on)
		"pause":
			# Всё дерево на паузе: остаток кадра — движок, отрисовка и сам зонд
			process_mode = Node.PROCESS_MODE_ALWAYS
			get_tree().paused = not on
		"physserver":
			PhysicsServer3D.set_active(on)
		"world":
			var w: Node3D = main.world_root()
			w.visible = on
		_:
			return false
	return true

func _all_nodes() -> Array:
	var out: Array = []
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		out.append(nd)
		for c in nd.get_children(true):
			stack.append(c)
	return out

## Скрыть все MultiMeshInstance3D, которые завёл объект скрипта: их родитель —
## мир, а владелец — RefCounted-рендерер; ищем по полям mmi в его бакетах
func _vis_of_script(path: String, on: bool) -> void:
	var owner_obj = null
	match path:
		"res://scripts/CorpseRenderer.gd": owner_obj = GameManager.corpses
		"res://scripts/ArrowRenderer.gd": owner_obj = GameManager.arrows_mm
	if owner_obj == null:
		return
	if "mmi" in owner_obj and owner_obj.mmi != null:
		(owner_obj.mmi as Node3D).visible = on
	if "_buckets" in owner_obj:
		for b in (owner_obj.get("_buckets") as Dictionary).values():
			if b != null and ("mmi" in b) and b.mmi != null:
				(b.mmi as Node3D).visible = on
	if "_shadows" in owner_obj and owner_obj.get("_shadows") != null:
		var sh = owner_obj.get("_shadows")
		if "mmi" in sh and sh.mmi != null:
			(sh.mmi as Node3D).visible = on

func _ab_pair(tag: String, apply: Callable, revert: Callable) -> void:
	var dsum := {}
	for rnd in range(_rounds):
		var flip: bool = rnd % 2 == 1
		var b: Dictionary
		var e: Dictionary
		if not flip:
			b = await _window("%s р%d база" % [tag, rnd + 1])
			apply.call()
			await get_tree().process_frame
			e = await _window("%s р%d правка" % [tag, rnd + 1])
			revert.call()
		else:
			apply.call()
			await get_tree().process_frame
			e = await _window("%s р%d правка" % [tag, rnd + 1])
			revert.call()
			await get_tree().process_frame
			b = await _window("%s р%d база" % [tag, rnd + 1])
		for k in ["frame", "phys", "proc", "post", "rcpu", "rgpu", "tick", "vis", "fps"]:
			dsum[k] = float(dsum.get(k, 0.0)) + float(e[k]) - float(b[k])
	var rr: float = float(maxi(1, _rounds))
	_note("  ИТОГ %s (среднее Δ правка−база за %d раундов): кадр %+.2f мс, FPS %+.1f | phys %+.2f (тик %+.2f) | proc %+.2f (визуал %+.2f) | post %+.2f (рендер CPU %+.2f GPU %+.2f)" % [
		tag, _rounds, dsum["frame"] / rr, dsum["fps"] / rr, dsum["phys"] / rr, dsum["tick"] / rr,
		dsum["proc"] / rr, dsum["vis"] / rr, dsum["post"] / rr, dsum["rcpu"] / rr, dsum["rgpu"] / rr])

func _run() -> void:
	if _out != "":
		_log = FileAccess.open(_out, FileAccess.WRITE)
	var st := _read(_save)
	if st.is_empty():
		_note("слепка нет: " + _save)
		get_tree().quit()
		return
	_Opt.tick_meter = true
	_Opt.vis_meter = true
	_Opt.sys_meter = true
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(60):
		await get_tree().physics_frame
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(_warm * 1000.0):
		await get_tree().process_frame
	_fill_corpses()
	var hs: Vector3 = _hot_spot()
	var cam = main.get("_camera")
	if hs.x != INF and cam != null:
		cam.jump_to(hs)
		_note("камера над боем (%.0f, %.0f)" % [hs.x, hs.z])
	for _i in range(60):
		await get_tree().process_frame
	_note("окно %dx%d, драйвер %s, слепок %s" % [get_viewport().size.x, get_viewport().size.y,
		RenderingServer.get_video_adapter_name(), _save])
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if is_instance_valid(b) and "garrison" in b and b.is_processing():
			var rf = b.get("_roof")
			_note("  гарнизон %s фр.%d: отрядов %d, идут %d, укрыты %d, на крыше %d" % [String(b.get("building_id")),
				int(b.get("faction")), (b.get("garrison") as Array).size(), (b.get("_incoming") as Array).size(),
				(b.get("_shelter_in") as Array).size(), int(rf.men()) if rf != null else -1])
	_note("  спящих под пеленой %d, спящих по картинке %d, живых %d" % [
		(GameManager.get("_fog_sleepers") as Dictionary).size(),
		(GameManager.get("_sleepers") as Dictionary).size(), GameManager._live_units.size()])
	for i in range(_wins):
		await _window("окно %d" % (i + 1))
	# Несколько ручек разом — через «+»: ab=roof_fast:0+forge_toggle_memo:0
	for kv in _ab:
		var parts: PackedStringArray = String(kv).split("+")
		var back: Array = []
		await _ab_pair("ручка " + kv, func():
			back.clear()
			for p1 in parts: back.append(_set_knob(p1)),
			func():
				for b1 in back: _set_knob(b1))
	if _prof:
		await _profile()
	if _takeover:
		await _take_all()
	if _census:
		await _census_scripts()
	for nm in _off:
		var nm_s: String = nm
		await _ab_pair("без " + nm_s, func(): _toggle(nm_s, false), func(): _toggle(nm_s, true))
	_note("=== КОНЕЦ ===")
	get_tree().quit()

## ── ПЕРЕПИСЬ ТИКАЮЩИХ УЗЛОВ ПО СКРИПТАМ ─────────────────────────────────────
## Узлы, у которых включён _process/_physics_process, группой по скрипту:
## сколько их и что стоит погасить их всех (A/B чередованием). Армия, сам
## зонд и автозагрузка GameManager (физтик и визуал армии) не гасятся —
## их цена известна по tick_meter/vis_meter
func _census_scripts() -> void:
	var by: Dictionary = {}
	for n in _all_nodes():
		if n is Unit or n == self or n.get_parent() == self or n.get_script() == null or n == GameManager:
			continue
		var pp: bool = n.is_processing() and n.has_method("_process")
		var ph: bool = n.is_physics_processing() and n.has_method("_physics_process")
		if not pp and not ph:
			continue
		var key: String = (n.get_script() as Script).resource_path.get_file()
		if not by.has(key):
			by[key] = []
		(by[key] as Array).append(n)
	var keys: Array = by.keys()
	keys.sort_custom(func(x, y): return (by[x] as Array).size() > (by[y] as Array).size())
	var line := "  ТИКАЮЩИЕ УЗЛЫ:"
	for k in keys:
		line += " %s×%d" % [k, (by[k] as Array).size()]
	_note(line)
	for k in keys:
		var nodes: Array = by[k]
		var was: Array = []
		await _ab_pair("узлы " + String(k), func():
			was.clear()
			for n in nodes:
				if is_instance_valid(n):
					was.append([n, n.is_processing(), n.is_physics_processing()])
					n.set_process(false)
					n.set_physics_process(false),
			func():
				for w in was:
					if is_instance_valid(w[0]):
						(w[0] as Node).set_process(bool(w[1]))
						(w[0] as Node).set_physics_process(bool(w[2])))

## Разбивка физтика и визуала по веткам (profile_physics) — ТОЛЬКО ранжирование:
## пара get_ticks_usec вокруг ветки, идущей тысячу раз в кадр, завышает её
func _profile() -> void:
	_Opt.profile_physics = true
	_Opt.prof_reset()
	# Счётчики причин пробуждения в ядре копятся с запуска — обнулить
	GameManager.army.ap_why_take()
	GameManager.army.march_why_take()
	var f0: int = Engine.get_process_frames()
	for _i in range(180):
		await get_tree().physics_frame
	var nf: float = float(maxi(1, Engine.get_process_frames() - f0))
	_Opt.profile_physics = false
	var rows: Array = _Opt.prof_report()
	_note("  ПРОФИЛЬ (180 физкадров, %d кадров отрисовки; мс на кадр отрисовки | вызовов | мкс):" % int(nf))
	var shown := 0
	for row in rows:
		if shown >= 40:
			break
		shown += 1
		_note("    %-22s %7.3f | %8d | %7.2f" % [String(row[0]), float(row[1]) / 1000.0 / nf,
			int(row[2]), float(row[3])])
	# Счётчики-метки марша (время 0): взводы аренды, отказы и их причины
	_note("  МАРШ: метки (вызовов за 180 физкадров)")
	for row2 in rows:
		var nm: String = String(row2[0])
		if nm.begins_with("mv_x") or nm.begins_with("mv_C") or nm.begins_with("mv_r") or nm.begins_with("mv_e") or nm.begins_with("mv_w") or nm.begins_with("mv_n") or nm.begins_with("mv_c") or nm.begins_with("apw"):
			_note("    %-34s %8d" % [nm, int(row2[2])])

## ── ТОЧНАЯ ЦЕНА КОЛБЭКОВ: ЗОНД ЗОВЁТ ИХ САМ ────────────────────────────────
## Гашение по одному тонет в шуме живого боя (±1.5 мс на окно). Здесь у каждого
## тикающего узла вне армии отбирается свой _process/_physics_process, и зонд
## зовёт его из своего колбэка между двумя get_ticks_usec — та же работа в том
## же кадре, только порядок внутри секции другой. Шума замера нет вовсе
func _process(delta: float) -> void:
	if _taken.is_empty():
		return
	for t in _taken:
		var n = t[0]
		if bool(t[2]) and is_instance_valid(n) and n.is_inside_tree():
			# Узел вправе сам уснуть (set_process(false) внутри колбэка): включаем
			# флаг на время вызова и читаем его после — уснул, значит выбыл
			n.set_process(true)
			var t0: int = Time.get_ticks_usec()
			n._process(delta)
			if not n.is_processing():
				t[2] = false
			n.set_process(false)
			var k: String = String(t[1]) + " proc"
			_take_us[k] = int(_take_us.get(k, 0)) + Time.get_ticks_usec() - t0

func _physics_process(delta: float) -> void:
	if _taken.is_empty():
		return
	for t in _taken:
		var n = t[0]
		if bool(t[3]) and is_instance_valid(n) and n.is_inside_tree():
			# Узел вправе сам уснуть (set_physics_process(false) внутри колбэка): включаем
			# флаг на время вызова и читаем его после — уснул, значит выбыл
			n.set_physics_process(true)
			var t0: int = Time.get_ticks_usec()
			n._physics_process(delta)
			if not n.is_physics_processing():
				t[3] = false
			n.set_physics_process(false)
			var k: String = String(t[1]) + " phys"
			_take_us[k] = int(_take_us.get(k, 0)) + Time.get_ticks_usec() - t0

func _take_all() -> void:
	for n in _all_nodes():
		if n is Unit or n == self or n.get_parent() == self or n.get_script() == null:
			continue
		var pp: bool = n.is_processing() and n.has_method("_process")
		var ph: bool = n.is_physics_processing() and n.has_method("_physics_process")
		if not pp and not ph:
			continue
		var nm: String = (n.get_script() as Script).resource_path.get_file()
		if n == GameManager:
			nm = "GameManager"
		_taken.append([n, nm, pp, ph])
	_taken.sort_custom(func(a, b): return (a[0] as Node).process_priority < (b[0] as Node).process_priority)
	for t in _taken:
		(t[0] as Node).set_process(false)
		(t[0] as Node).set_physics_process(false)
	set_process(true)
	set_physics_process(true)
	for _i in range(30):
		await get_tree().process_frame
	_take_us = {}
	var f0: int = Engine.get_process_frames()
	var r: Dictionary = await _window("перехват")
	var nf: float = float(maxi(1, Engine.get_process_frames() - f0))
	var keys: Array = _take_us.keys()
	keys.sort_custom(func(a, b): return int(_take_us[a]) > int(_take_us[b]))
	_note("  ЦЕНА КОЛБЭКОВ (мс на кадр отрисовки, %d кадров):" % int(nf))
	var sum := 0.0
	for k in keys:
		var ms: float = float(_take_us[k]) / 1000.0 / nf
		sum += ms
		if ms >= 0.01:
			_note("    %-40s %6.3f" % [String(k), ms])
	_note("    сумма %.2f мс; кадр %.2f = phys %.2f + proc %.2f + post %.2f" % [sum, r["frame"], r["phys"], r["proc"], r["post"]])
	for t in _taken:
		if is_instance_valid(t[0]):
			(t[0] as Node).set_process(bool(t[2]))
			(t[0] as Node).set_physics_process(bool(t[3]))
	_taken.clear()
