extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ОТХОД В КРЕПОСТЬ НЕ СРЫВАЕТСЯ (ТЗ 22.11.2026, день, п. 3)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба владельца (скриншот 123707): два всадника отступали в крепость
## лечиться и посреди дороги сбросили отход и поскакали обратно в рубку.
##   A  кнопка «В замок» (HUD → GameManager.squad_to_castle) отряду всадников
##      в рубке с гоблинами: все живые доходят до гарнизона, ни один не
##      снимает отход вне крепости и не поворачивает назад к бою;
##   B  то же через очередь лечения (как после паники: squad_queue_heal);
##   C  то же для копейщиков (контроль — пехота);
##   D  ПРИЧИНА ИЗ ПАРТИИ: всадники ушли «В замок», игрок выделил их ВМЕСТЕ с
##      другим отрядом и отдал приказ хода (мини-карта, ПКМ, [A]) — всадники
##      не берут приказ и доходят, второй отряд идёт (castle_trip_keep);
##      выделены ТОЛЬКО всадники — приказ игрока поход отменяет (как прежде).
## Печатает стеки снятия отхода (Unit.retreat_break_trace).
## Запуск: godot --headless --path . res://qa_cav_castle/Test.tscn

const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _done := false
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 600 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	Unit.retreat_break_trace = false
	print("\n═════ ИТОГ qa_cav_castle: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit(1 if _fail > 0 else 0)

func _spawn(kind: String, at: Vector3, fac: int) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, fac: int, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var out: Array = []
	for k in range(n):
		var u := _spawn(kind, at + Vector3(float(k % cols) * step, 0, float(k / cols) * step), fac)
		GameManager.add_to_squad(sid, u)
		out.append(u)
	return out

func _clear(at: Vector3, r: float) -> void:
	main._clear_trees(at, r)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(at) < r:
				u.queue_free()

func _free(men: Array) -> void:
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			m.queue_free()

func _sid(men: Array) -> int:
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return (m as Unit).squad_id
	return 0

var _own_castle: Castle = null
func _castle() -> Castle:
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if b is Castle and not (b as Castle).is_dead() and (b as Castle).is_stronghold():
			return b
	if _own_castle == null:
		var a: Vector3 = main.PLAYER_BASE_ANCHOR
		main._clear_trees(a, 14.0)
		_own_castle = Castle.new()
		_own_castle.faction = F
		main.world_add(_own_castle)
		_own_castle.global_position = Vector3(a.x, GameManager.get_terrain_height(a.x, a.z), a.z)
	return _own_castle

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if main.fog != null:
		main.fog.enabled = false
	GameManager.pop_limit_enabled = false
	Unit.retreat_break_trace = true
	await _case("A", "horseman", 10, "button")
	await _case("B", "horseman", 6, "queue")
	await _case("C", "spearman", 20, "button")
	await _case_d()
	print("\n  СТЕКИ СНЯТИЯ ОТХОДА ВНЕ КРЕПОСТИ (за весь стенд):")
	for k in Unit.retreat_break_log:
		print("    %d × %s" % [int(Unit.retreat_break_log[k]), String(k)])
	_finish()

func _case(tag: String, kind: String, n: int, how: String) -> void:
	print("\n═════ %s. %s ×%d, отход «%s» из рубки ═════" % [tag, kind, n, how])
	var cs: Castle = _castle()
	if cs == null:
		verdict(tag + "0 у игрока есть крепость", false)
		return
	# Гарнизон пуст — место есть
	for gsid in cs.garrison_squads() if cs.has_method("garrison_squads") else []:
		cs.release_garrison(int(gsid))
	var cp: Vector3 = cs.global_position
	var out: Vector3 = Vector3(-cp.x, 0.0, -cp.z).normalized()
	var at: Vector3 = cp + out * 45.0
	_clear(at, 30.0)
	await pframes(5)
	Unit.retreat_break_log.clear()
	var men: Array = _squad(kind, at, n, F, 5, 1.6)
	var gobs: Array = _squad("goblin_spearman", at + out * 6.0, 50, G, 10, 0.8)
	var sid: int = _sid(men)
	# Ввязать в рубку: приказ атаки игрока на отряд гоблинов
	for m in men:
		(m as Unit).command_attack(gobs[0], true)
	var t := 0
	while t < 600 and not GameManager.squad_in_combat(sid):
		await pframes(5)
		t += 5
	await pframes(90)
	sid = _sid(men)
	if sid <= 0:
		verdict(tag + "0 отряд жив к отходу", false)
		_free(gobs)
		return
	print("  в бою %s через %.1f с, живых %d" % [str(GameManager.squad_in_combat(sid)), float(t) / 60.0, (GameManager.squads[sid]["members"] as Array).size()])
	GameManager.probes.ctx = "player_to_castle"
	if how == "button":
		GameManager.squad_to_castle(sid)
	else:
		GameManager.squad_queue_heal(sid)
	GameManager.probes.ctx = ""
	# Слежение: снял ли кто-то отход вне крепости, поворачивал ли к бою
	var broke: Dictionary = {}
	var turned: Dictionary = {}
	var best_d: Dictionary = {}
	var t0: int = Unit.game_ms()
	var inside := false
	t = 0
	while t < 60 * 60:
		await pframes(6)
		t += 6
		var all_in := true
		var any_alive := false
		for m in men:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var u: Unit = m
			any_alive = true
			if u.garrisoned:
				continue
			all_in = false
			var id: int = u.get_instance_id()
			var d: float = Vector2(u.global_position.x - cp.x, u.global_position.z - cp.z).length()
			if Unit.game_ms() - t0 > 1500 and not u.retreating:
				broke[id] = true
			var bd: float = float(best_d.get(id, d))
			if d < bd:
				best_d[id] = d
			elif d > bd + 6.0:
				turned[id] = true
		if not any_alive or all_in:
			inside = any_alive
			break
	var alive := 0
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			alive += 1
	verdict(tag + "1 никто не снял отход вне крепости", broke.is_empty(),
		"сорвались %d, стеки: %s" % [broke.size(), str(Unit.retreat_break_log)])
	verdict(tag + "2 никто не повернул обратно к бою (> 6 м от лучшей точки)", turned.is_empty(), "повернули %d" % turned.size())
	verdict(tag + "3 живые дошли до гарнизона", inside or alive == 0, "живых %d, за %.1f с" % [alive, float(t) / 60.0])
	var sid2: int = _sid(men)
	if sid2 > 0:
		cs.release_garrison(sid2)
	await pframes(20)
	_free(men)
	_free(gobs)
	await pframes(20)

func _case_d() -> void:
	print("
═════ D. в замок + общий приказ смешанному выделению ═════")
	var cs: Castle = _castle()
	var cp: Vector3 = cs.global_position
	var out: Vector3 = Vector3(-cp.x, 0.0, -cp.z).normalized()
	var side: Vector3 = Vector3(-out.z, 0.0, out.x)
	var at: Vector3 = cp + out * 45.0
	_clear(at, 30.0)
	await pframes(5)
	Unit.retreat_break_log.clear()
	var riders: Array = _squad("horseman", at, 4, F, 4, 1.6)
	var foot: Array = _squad("spearman", at + side * 10.0, 12, F, 4, 0.8)
	await pframes(10)
	var rsid: int = _sid(riders)
	var fsid: int = _sid(foot)
	GameManager.probes.ctx = "player_to_castle"
	GameManager.squad_to_castle(rsid)
	GameManager.probes.ctx = ""
	await pframes(30)
	var sm = main.selection_manager
	sm.select_units(riders + foot)
	var goal: Vector3 = at + out * 25.0
	sm.order_at_world(goal, false)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	await pframes(60)
	var keep_ret := 0
	var alive := 0
	for m in riders:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			alive += 1
			if (m as Unit).retreating or (m as Unit).garrisoned:
				keep_ret += 1
	var on := preload("res://scripts/perf_config.gd").castle_trip_keep
	print("  контроль: всадников в отходе/внутри %d из %d (ручка castle_trip_keep=%s)" % [keep_ret, alive, str(on)])
	if on:
		verdict("D1 всадники в замок не взяли общий приказ — отход держится", alive > 0 and keep_ret == alive,
			"в отходе/внутри %d из %d, снято из выделения %d" % [keep_ret, alive, int(sm.castle_bound_drops)])
		var fmove := 0
		for f in foot:
			if f != null and is_instance_valid(f) and (f as Unit).state == Unit.State.MOVING:
				fmove += 1
		verdict("D2 второй отряд приказ взял (идёт)", fmove >= 6, "идут %d из %d" % [fmove, foot.size()])
	# Доходят
	var t := 0
	var inside := false
	while t < 60 * 40:
		await pframes(10)
		t += 10
		var all_in := true
		for m in riders:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				all_in = false
		if all_in:
			inside = true
			break
	if on:
		verdict("D3 всадники дошли до гарнизона", inside, "за %.1f с" % (float(t) / 60.0))
	cs.release_garrison(rsid)
	await pframes(30)
	# Только всадники выделены — явный приказ игрока поход отменяет
	GameManager.squad_to_castle(rsid)
	await pframes(30)
	sm.select_units(riders.filter(func(r): return r != null and is_instance_valid(r)))
	sm.order_at_world(goal, false)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	await pframes(90)
	var still := 0
	for m in riders:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).retreating:
			still += 1
	verdict("D4 выделены только всадники — приказ игрока снимает поход", still == 0, "в отходе %d" % still)
	_free(riders)
	_free(foot)
	await pframes(20)
