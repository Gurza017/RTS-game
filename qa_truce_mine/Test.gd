extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ПЕРЕМИРИЕ И ОХРАНА РУДНИКА (01.12.2026 вечер, ручка truce_horde_calm)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба владельца: под перемирием игрок подходит к руднику / захватывает
## его — гоблины сами срываются в атаку. Агрессия — только при нарушении.
##   A — отряд игрока встаёт на рудник под охраной орды (захват) и проходит
##       вплотную к спящей охране: ни один гоблин орды не берёт цель-игрока,
##       охрана не просыпается в бой, бойцы игрока не бьют охрану сами;
##   B — игрок ударил бойца охраны (нарушение): охрана отвечает.
## A/B: -- knob=truce_horde_calm:false — блок A обязан краснеть.
## Запуск: godot --headless --path . res://qa_truce_mine/Test.tscn -- nowait=1

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _done: bool = false

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(240.0, true, false, true)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_truce_mine: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _alive(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _spawn(uid: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	var p: Vector3 = GameManager.land_target(Vector3(at.x, 0.0, at.z))
	u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	u.sync_row()
	return u

## Сколько бойцов орды (не тролли/гноллы) держат цель-игрока
func _horde_on_player() -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		if u == null or not is_instance_valid(u):
			continue
		var g := u as Unit
		if g == null or g.is_dead() or g.stat_id == "gnoll" or g.stat_id == "troll":
			continue
		var t = g.attack_target
		if t != null and is_instance_valid(t) and int(t.get("faction")) == Constants.FACTION_PLAYER:
			n += 1
	return n

func _player_on_horde(men: Array) -> int:
	var n := 0
	for m in men:
		if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		var t = (m as Unit).attack_target
		if t != null and is_instance_valid(t) and int(t.get("faction")) == Constants.FACTION_GOBLIN:
			n += 1
	return n

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.truce_override = 1
	GameManager.goblin_war_declared = false
	print("ручка truce_horde_calm = %s, truce_strict = %s" % [str(_Opt.truce_horde_calm), str(_Opt.truce_strict)])
	var ai = main.goblin_ai
	if ai == null:
		verdict("A0 орда в партии", false)
		_finish()
		return
	# Охрана заводится при старте; ждём, пока появится
	var t0: int = Unit.game_ms()
	while ai.guards.is_empty() and Unit.game_ms() - t0 < 10000:
		await pframes(10)
	# Рудник с охраной: берём тот, у которого охрана ближе всего
	var mine: Node3D = null
	var gsids: Array = []
	var best_d: float = INF
	var by_mine: Dictionary = {}
	for sid in ai.guards:
		var m = (ai.guards[sid] as Dictionary)["mine"]
		if m == null or not is_instance_valid(m):
			continue
		if not by_mine.has(m):
			by_mine[m] = []
		(by_mine[m] as Array).append(int(sid))
	for m in by_mine:
		for sid in by_mine[m]:
			var c: Vector3 = GameManager.squad_centroid(int(sid))
			var d: float = _xz(c, (m as Node3D).global_position)
			if d < best_d:
				best_d = d
				mine = m
				gsids = by_mine[m]
	verdict("A0 перемирие идёт, у рудника есть охрана орды", GameManager.truce_active() and mine != null and gsids.size() > 0,
		"осталось %.0f с, рудник %s, охраны %d" % [GameManager.truce_left(), str(mine), gsids.size()])
	if mine == null:
		_finish()
		return
	var mp: Vector3 = mine.global_position
	# Окружение: тролли и гноллы в 120 м — прочь (их охота перемирием не держится)
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		var w := u as Unit
		if w != null and is_instance_valid(w) and not w.is_dead() and (w.stat_id == "gnoll" or w.stat_id == "troll") \
				and _xz(w.global_position, mp) < 120.0:
			w.take_damage(1e9)
	await pframes(3)
	print("рудник: владелец %d, охрана %s, центр охраны в %.1f м" % [int(mine.faction), str(gsids), best_d])

	print("\n═════ A. ПОДХОД И ЗАХВАТ ПОД ПЕРЕМИРИЕМ ═════")
	var psid: int = GameManager.new_squad(Constants.FACTION_PLAYER, "spearman")
	var men: Array = []
	for i in range(12):
		var a: float = TAU * float(i) / 12.0
		var r: float = 3.5 + float(i % 2) * 1.5
		var u := _spawn("spearman", Constants.FACTION_PLAYER, mp + Vector3(cos(a) * r, 0.0, sin(a) * r))
		GameManager.add_to_squad(psid, u)
		men.append(u)
	var hp0: float = 0.0
	for m in men:
		hp0 += (m as Unit).current_health
	var worst_h: int = 0
	var worst_p: int = 0
	var fights: int = 0
	var alarms0: int = int(mine.get("alarms"))
	# 6 с на руднике (захват CAPTURE_SEC 3 с)
	t0 = Unit.game_ms()
	while Unit.game_ms() - t0 < 6000:
		await pframes(5)
		worst_h = maxi(worst_h, _horde_on_player())
		worst_p = maxi(worst_p, _player_on_horde(men))
	# Затем — вплотную мимо ближайшей охраны (в 2-3 м от её центра)
	var gc: Vector3 = GameManager.squad_centroid(int(gsids[0]))
	for sid in gsids:
		var c2: Vector3 = GameManager.squad_centroid(int(sid))
		if _xz(c2, mp) < _xz(gc, mp):
			gc = c2
	var dir: Vector3 = Vector3(gc.x - mp.x, 0.0, gc.z - mp.z).normalized()
	var goal: Vector3 = gc - dir * 3.0
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).command_move(goal)
	t0 = Unit.game_ms()
	var min_gd: float = INF
	while Unit.game_ms() - t0 < 10000:
		await pframes(5)
		worst_h = maxi(worst_h, _horde_on_player())
		worst_p = maxi(worst_p, _player_on_horde(men))
		var pc: Vector3 = GameManager.squad_centroid(psid)
		if pc.is_finite():
			min_gd = minf(min_gd, _xz(pc, gc))
	for sid in gsids:
		if String((ai.guards[sid] as Dictionary)["st"]) == "fight":
			fights += 1
	var hp1: float = 0.0
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			hp1 += (m as Unit).current_health
	print("  рудник: владелец %d (игрок %d), тревог рудника %d → %d, центр отряда ближе всего к охране %.1f м" % [
		int(mine.faction), Constants.FACTION_PLAYER, alarms0, int(mine.get("alarms")), min_gd])
	verdict("A1 ни один гоблин орды не взял цель-игрока", worst_h == 0, "пик %d" % worst_h)
	verdict("A2 охрана рудника не поднялась в бой", fights == 0, "в бою %d из %d" % [fights, gsids.size()])
	verdict("A3 бойцы игрока без приказа не бьют мирную охрану", worst_p == 0, "пик %d" % worst_p)
	verdict("A4 отряд игрока не потерял здоровья", hp1 >= hp0 - 0.5, "%.0f → %.0f" % [hp0, hp1])

	print("\n═════ B. НАРУШЕНИЕ: ИГРОК УДАРИЛ ОХРАНУ ═════")
	var striker: Unit = null
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			striker = m
			break
	var victims: Array = _alive(int(gsids[0]))
	if striker == null or victims.is_empty():
		verdict("B0 есть кому ударить и кого", false)
		_finish()
		return
	(victims[0] as Unit).take_damage(1.0, striker)
	var answered: int = 0
	t0 = Unit.game_ms()
	while Unit.game_ms() - t0 < 8000:
		await pframes(5)
		answered = maxi(answered, _horde_on_player())
		if answered > 0 and String((ai.guards[gsids[0]] as Dictionary)["st"]) == "fight":
			break
	verdict("B1 после удара игрока охрана отвечает (берёт цель-игрока)", answered > 0, "пик %d" % answered)
	verdict("B2 задетый отряд охраны в бою", String((ai.guards[gsids[0]] as Dictionary)["st"]) == "fight")
	verdict("B3 перемирие формально идёт (ответ — не по сроку)", GameManager.truce_active())
	GameManager.truce_override = -1
	_finish()
