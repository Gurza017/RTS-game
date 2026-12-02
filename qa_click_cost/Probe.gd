extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЦЕНА КЛИКА» (партия .exe 27.11.2026): сколько стоит обработчик ввода
## ═══════════════════════════════════════════════════════════════════════════
## Сторож тяжёлых кадров показал 42 рывка по 45-80 мс «между кадрами» — это
## обработка ввода (DisplayServer.process_events): клик → выделение → панель.
## Зонд повторяет действия игрока и печатает на каждое: время обработчика,
## прирост узлов и КАКИЕ текстуры появились/ушли (texture_debug_usage).
## Оконный (в headless памяти текстур нет):
##   godot --audio-driver Dummy --windowed --resolution 1920x1080 --position -5000,-5000
##         --path . res://qa_click_cost/Probe.tscn -- bg=1 nowait=1
## Вердиктов нет — измеритель.

const F := Constants.FACTION_PLAYER

var main = null
var sm = null
var hud = null
var cam: Camera3D = null
var _base := Vector3.ZERO
var _rows: Array = []

func _ready() -> void:
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 400.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 400 с")
		get_tree().quit())
	add_child(dog)
	dog.start()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _unit(kind: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = F
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	u.set_tick(false)
	return u

func _squad(kind: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(F, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _unit(kind, at + Vector3(float(i % 10) * 0.55, 0.0, float(i / 10) * 0.55))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

## Снимок кэша ресурсов: какие картинки проекта сейчас в памяти
var _png: PackedStringArray = PackedStringArray()

func _scan(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_scan(dir + "/" + sub)
	for f in d.get_files():
		if f.get_extension().to_lower() in ["png", "jpg", "webp"]:
			_png.append(dir + "/" + f)

func _tex_snap() -> Dictionary:
	if _png.is_empty():
		_scan("res://assets")
	var out: Dictionary = {}
	for q in _png:
		if ResourceLoader.has_cached(q):
			out[q] = true
	return out

func _tex_diff(a: Dictionary, b: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in b:
		if not a.has(k):
			var t: Texture2D = load(k) as Texture2D
			parts.append("+%s (%dx%d)" % [String(k).trim_prefix("res://assets/"), t.get_width() if t != null else 0, t.get_height() if t != null else 0])
	for k in a:
		if not b.has(k):
			parts.append("-%s" % String(k).trim_prefix("res://assets/"))
	return "; ".join(parts)

func _mem_kb() -> int:
	return int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1024)

## Действие: время самого вызова, затем 3 кадра (отложенные вызовы, отрисовка) —
## время первого кадра после, прирост узлов и памяти, разница текстур
func act(title: String, fn: Callable) -> void:
	await frames(3)
	var s0: Dictionary = _tex_snap()
	var m0: int = _mem_kb()
	var n0: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var t0: int = Time.get_ticks_usec()
	fn.call()
	var t1: int = Time.get_ticks_usec()
	await get_tree().process_frame
	var t2: int = Time.get_ticks_usec()
	await get_tree().process_frame
	var t3: int = Time.get_ticks_usec()
	await frames(2)
	var d: String = _tex_diff(s0, _tex_snap())
	var ms: float = float(t1 - t0) * 0.001
	_rows.append([title, ms])
	print("  %-46s вызов %6.1f мс | кадр после %5.1f, следующий %5.1f | узлов %+4d | текстуры %+6d КБ%s" % [
		title, ms, float(t2 - t1) * 0.001, float(t3 - t2) * 0.001,
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - n0, _mem_kb() - m0,
		("  ← " + d) if d != "" else ""])

func _pick(men: Array) -> void:
	sm._clear_selection()
	for u in men:
		sm._select(u)
	GameManager.on_selection_changed(sm.selected_units)

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(30)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = main.selection_manager
	hud = main.hud
	cam = sm.camera
	var ford: Vector3 = main.ford_point()
	_base = Vector3(ford.x - 90.0, 0.0, ford.z + 40.0)
	var castle: Castle = Castle.new()
	castle.faction = F
	main.world_add(castle)
	var far: float = 0.0
	for a0 in OS.get_cmdline_user_args():
		if String(a0).begins_with("far="):
			far = float(String(a0).substr(4))
	castle.global_position = Vector3(_base.x + far, GameManager.get_terrain_height(_base.x + far, _base.z - 22.0), _base.z - 22.0)
	var blds: Array = [castle]
	await frames(6)
	main._clear_trees(_base, 30.0)
	var squads: Dictionary = {}
	var x: float = -30.0
	for kind in ["spearman", "warrior", "archer", "horseman", "swordsman", "worker"]:
		if not Building.PRELOAD_SCENES.has(kind):
			continue
		squads[kind] = [_squad(kind, _base + Vector3(x, 0.0, 0.0), 30), _squad(kind, _base + Vector3(x, 0.0, 6.0), 30)]
		x += 10.0
	cam.jump_to(_base, 45.0)
	await frames(60)
	print("\n═════ ЗОНД qa_click_cost: память текстур %d КБ ═════" % [_mem_kb()])

	print("\n── A. Выделение отряда (первый раз и повторно) ──")
	for kind in squads:
		await act("выделить %s (впервые)" % kind, _pick.bind(squads[kind][0]))
		await act("выделить второй %s" % kind, _pick.bind(squads[kind][1]))
		await act("снять выделение", func():
			sm._clear_selection()
			GameManager.on_selection_changed(sm.selected_units))
	print("\n── B. Ветераны и несколько отрядов ──")
	if squads.has("spearman"):
		var sid: int = (squads["spearman"][0][0] as Unit).squad_id
		main.grant_squad_veterancy(sid, 4, 2, [])
		await act("выделить копейщиков-ветеранов (ранг 4)", _pick.bind(squads["spearman"][0]))
		main.grant_squad_veterancy((squads["spearman"][1][0] as Unit).squad_id, 7, 0, [])
		await act("выделить копейщиков-легенду (ранг 7)", _pick.bind(squads["spearman"][1]))
	var many: Array = []
	for kind in squads:
		if kind != "worker":
			many.append_array(squads[kind][0])
			many.append_array(squads[kind][1])
	await act("выделить всё войско (%d бойцов)" % many.size(), _pick.bind(many))
	await act("снять выделение", func():
		sm._clear_selection()
		GameManager.on_selection_changed(sm.selected_units))
	await act("выделить всё войско повторно", _pick.bind(many))
	if castle != null and squads.has("spearman"):
		print("\n── C. «В замок» ──")
		await act("выделить копейщиков", _pick.bind(squads["spearman"][0]))
		await act("кнопка «В замок»", func(): hud._on_send_to_castle(sm))
		await act("выделить мечников+лучников", _pick.bind(squads["warrior"][0] + squads["archer"][0]))
		await act("кнопка «В замок» (2 отряда)", func(): hud._on_send_to_castle(sm))
	print("\n── D. Постройки ──")
	var seen: Dictionary = {}
	for b in blds:
		if not is_instance_valid(b):
			continue
		var key: String = String((b as Node).get("building_id")) if (b as Node).get("building_id") != null else (b as Node).get_class()
		var first: bool = not seen.has(key)
		if int(seen.get(key, 0)) >= 2:
			continue
		seen[key] = int(seen.get(key, 0)) + 1
		await act("выделить постройку %s%s" % [key, " (впервые)" if first else ""], _pick.bind([b]))
	for b in blds:
		if is_instance_valid(b) and b is Smithy:
			await act("открыть кузницу", func(): hud.show_forge(b))
			await act("открыть кузницу повторно", func(): hud.show_forge(b))
			break
	await act("снять выделение", func():
		sm._clear_selection()
		GameManager.on_selection_changed(sm.selected_units))
	print("\n── E. Меню паузы ──")
	await act("пауза", func(): hud.toggle_pause())
	await act("снять паузу", func(): hud.toggle_pause())

	_rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	print("\n═════ САМЫЕ ДОРОГИЕ ВЫЗОВЫ ═════")
	for i in range(mini(10, _rows.size())):
		print("  %6.1f мс  %s" % [float(_rows[i][1]), String(_rows[i][0])])
	get_tree().quit()
