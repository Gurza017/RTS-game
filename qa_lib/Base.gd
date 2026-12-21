extends Node
## ════════════════════════════════════════════════════════════════════════
## ОБЩИЙ КАРКАС СТЕНДОВ МАТРИЦЫ 1-К-1 (ТЗ 18.12.2026)
## Каждый стенд qa_m18_* проверяет РОВНО одну правку и её регрессии. Каркас
## поднимает настоящую сцену Main с новыми иконками и рисунками построек
## (как у владельца), глушит ИИ/орду/автосейв, даёт помощники и итог.
## Наследник задаёт STAND и переопределяет _cases().
## Итог печатается строкой «провалов: N»; сторож — 600 с.
const _Opt := preload("res://scripts/perf_config.gd")
const _GS := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

const P: int = Constants.FACTION_PLAYER
const E: int = Constants.FACTION_ENEMY
const RES := [Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD, Constants.RESOURCE_FOOD]

var STAND := "qa_m18"
var main = null
var _pass := 0
var _fail := 0
var _done := false
## Оставить ИИ и мир живыми (стенды поведения на живой карте)
var keep_world := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")
	get_tree().create_timer(600.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_fail += 1
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", d])

func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	print("═════ ИТОГ %s: прошло %d, провалов: %d ═════" % [STAND, _pass, _fail])
	get_tree().quit()

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func pf(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func gsec(sec: float) -> void:
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < sec:
		await get_tree().physics_frame

func _bld(path: String, fac: int, at: Vector3) -> Building:
	var b: Building = load(path).new()
	b.faction = fac
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

func _unit(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int = 6, cols: int = 3) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in n:
		GameManager.add_to_squad(sid, _unit(kind, fac,
			at + Vector3(float(i % cols) * 0.8, 0, float(i / cols) * 0.8)))
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _rich(f: int, v: float = 500000.0) -> void:
	for r in RES:
		ResourceManager.set_amount(f, r, v)

func _bank(f: int) -> float:
	var s := 0.0
	for r in RES:
		s += ResourceManager.get_amount(f, r)
	return s

func _select(nodes: Array) -> void:
	var sm = main.selection_manager
	sm._clear_selection()
	for n in nodes:
		sm._select(n)
	GameManager.on_selection_changed(sm.selected_units)

func _quiet() -> void:
	for nm in ["enemy_ai", "goblin_ai", "cav_commander", "gnoll_ai", "lair_director", "assault_event",
			"pig_boss_cmd", "autosave"]:
		var n: Variant = main.get(nm)
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)

## Сухая ровная площадка без скал и леса размером w×h м (левый нижний угол
## возвращается; Vector3.INF — не нашлось). Стенд на случайной карте обязан
## сам выбрать окружение (ловушка «стенд на случайной карте»)
func flat_spot(w: float, h: float) -> Vector3:
	var best := Vector3.INF
	var best_s := 1e9
	var hx: float = float(main.MAP_CLAMP_X) - w - 10.0
	var hz: float = float(main.MAP_CLAMP_Z) - h - 10.0
	var x: float = -hx
	while x <= hx:
		var z: float = -hz
		while z <= hz:
			var h0: float = GameManager.get_terrain_height(x, z)
			var worst := 0.0
			var bad := false
			var qx: float = x
			while qx <= x + w and not bad:
				var qz: float = z
				while qz <= z + h:
					if GameManager.is_water(qx, qz) or GameManager.is_cliff(qx, qz) \
							or GameManager.in_riverbed(qx, qz):
						bad = true
						break
					worst = maxf(worst, absf(GameManager.get_terrain_height(qx, qz) - h0))
					qz += 4.0
				qx += 4.0
			if not bad and worst < best_s:
				best_s = worst
				best = Vector3(x, 0.0, z)
			z += 16.0
		x += 16.0
	return best

## Узел HUD по имени (первый в дереве)
func hud_node(nm: String) -> Node:
	return main.hud.find_child(nm, true, false)

## Все узлы HUD, имя которых начинается с prefix (видимые)
func hud_nodes(prefix: String) -> Array:
	var out: Array = []
	var st: Array = [main.hud]
	while not st.is_empty():
		var n: Node = st.pop_back()
		if String(n.name).begins_with(prefix) and (not (n is CanvasItem) or (n as CanvasItem).is_visible_in_tree()):
			out.append(n)
		for c in n.get_children():
			st.append(c)
	return out

## Прямоугольник Control в координатах экрана
func grect(c: Control) -> Rect2:
	return c.get_global_rect()

func _boot() -> void:
	# Стенды матрицы судят игру владельца: новые иконки и рисунки построек
	_GS._view_loaded = true
	_GS._new_icons = true
	_GS._new_building_art = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(14)
	if not keep_world:
		_quiet()
		# Дикие и стартовые армии вмешиваются в замер (замороженные — всё
		# равно цели): поле стенда чистое
		for n in get_tree().get_nodes_in_group("all_units"):
			(n as Node).queue_free()
		if GameManager.fog != null:
			GameManager.fog.enabled = false
	await frames(4)

func _run() -> void:
	Engine.max_fps = 0
	GameManager.truce_override = 0
	await _boot()
	_rich(P)
	await _cases()
	_finish()

## Переопределяется стендом
func _cases() -> void:
	pass
