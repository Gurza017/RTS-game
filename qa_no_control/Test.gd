extends Node

## СТЕНД: «без управления» после паники не зависает + отдых лечит (17.11.2026)
##   A. Признак no_control без очереди лечения и без заявки в замок (поход
##      сорван сторожем ворот) снимается тактом морали, отход вставшим снят.
##   B. В очереди лечения признак держится; отряд бьют — управление возвращается.
##   C. Без ручки no_control_guard признак висит (стенд видит дефект).
##   D. Отдых лечит: не сразу после удара, медленно, без ручки — нет.
## Запуск: godot --headless --path . res://qa_no_control/Test.tscn
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _dbg := false

func _ready() -> void:
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: стенд не завершился")
		print("провалов: %d" % (_fail + 1))
		get_tree().quit())
	call_deferred("_run")

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(title: String, ok: bool, detail: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [title, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + detail) if detail != "" else ""])

func _new(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit
	match kind:
		"archer":  u = Archer.new()
		"warrior": u = Warrior.new()
		_:         u = Spearman.new()
	u.faction = fac
	main.world_add(u)
	u.global_position = at
	return u

func _squad(kind: String, fac: int, center: Vector3, count: int) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(count):
		var p := center + Vector3(float(i % 5) * 0.6, 0.0, float(i / 5) * 0.6)
		var u := _new(kind, fac, p)
		u.post_pos = p
		u.set("_post_valid", true)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _run() -> void:
	seed(4242)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(5)
	for nm in ["enemy_ai", "goblin_ai"]:
		var ai = main.get(nm)
		if ai != null:
			ai.set_process(false)
			ai.set_physics_process(false)
	for n in get_tree().get_nodes_in_group("all_units"):
		(n as Node).queue_free()
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await frames(5)
	var sm = main.get("selection_manager")

	print("── A. «без управления» без очереди и заявки (сорванный поход в замок) ──")
	var men: Array = _squad("spearman", Constants.FACTION_PLAYER, Vector3(40, 0, 40), 10)
	await frames(10)
	var sid: int = (men[0] as Unit).squad_id
	var sq: Dictionary = GameManager.squads[sid]
	sq["no_control"] = true
	for u in men:
		(u as Unit).begin_retreat()
	verdict("A0 с признаком отряд не выделяется (стенд видит дефект)", GameManager.squad_no_control(sid))
	var back0: int = GameManager.no_control_back
	await frames(60)
	verdict("A1 управление вернулось само", not GameManager.squad_no_control(sid) and GameManager.no_control_back == back0 + 1)
	var still := 0
	for u in men:
		if (u as Unit).retreating:
			still += 1
	verdict("A2 вставшим снят отход (отвечают на удар)", still == 0, "в отходе %d из %d" % [still, men.size()])
	sm.call("_select", men[0])
	verdict("A3 боец выделяется", (sm.selected_units as Array).has(men[0]))
	sm.call("clear_selection")

	print("── B. в очереди лечения, но отряд бьют ──")
	sq["no_control"] = true
	sq["heal_queue"] = true
	sq["heal_next_ms"] = Unit.game_ms() + 600000
	await frames(30)
	verdict("B0 в очереди без ударов — признак держится", GameManager.squad_no_control(sid))
	sq["last_hit_ms"] = Unit.game_ms()
	await frames(40)
	verdict("B1 под ударом управление вернулось", not GameManager.squad_no_control(sid))
	sq.erase("heal_queue")

	print("── C. без ручки признак висит ──")
	_Opt.no_control_guard = false
	sq["no_control"] = true
	await frames(60)
	verdict("C1 без правки отряд остаётся без управления", GameManager.squad_no_control(sid))
	_Opt.no_control_guard = true
	await frames(40)

	print("── D. отдых лечит ──")
	var w: Unit = men[1]
	w.current_health = w.max_health * 0.5
	sq["last_hit_ms"] = Unit.game_ms()
	var hp0: float = w.current_health
	var wait_f: int = int(GameManager._UCfg.REST_REGEN_DELAY_SEC * 60.0 * 0.6)
	await frames(wait_f)
	verdict("D1 сразу после удара не лечится", is_equal_approx(w.current_health, hp0), "%.1f → %.1f" % [hp0, w.current_health])
	await frames(int((GameManager._UCfg.REST_REGEN_DELAY_SEC * 0.4 + GameManager._UCfg.REST_REGEN_TICK_SEC * 3.0) * 60.0) + 60)
	var per: float = w.max_health * GameManager._UCfg.REST_REGEN_FRAC
	verdict("D2 после отдыха запас растёт, медленно", w.current_health > hp0 + per * 0.9 and w.current_health < hp0 + per * 6.0,
		"%.1f → %.1f (такт %.1f)" % [hp0, w.current_health, per])
	var hp1: float = w.current_health
	_Opt.rest_regen = false
	await frames(int(GameManager._UCfg.REST_REGEN_TICK_SEC * 2.5 * 60.0))
	verdict("D3 без ручки не лечится", is_equal_approx(w.current_health, hp1))
	_Opt.rest_regen = true

	print("")
	print("ИТОГ: прошло %d, провалов: %d" % [_pass, _fail])
	get_tree().quit()
