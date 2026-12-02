extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ОТРЯД В ОЧЕРЕДИ В ПОЛНЫЙ ЗАМОК ДЕРЁТСЯ (письмо 12.11.2026, 14:40,
## «мечники-статисты стоят в центре боя и не отвечают»)
## ═══════════════════════════════════════════════════════════════════════════
## Партия 12.11: к 46-й минуте 11-12 отрядов игрока после паники стояли в
## очереди лечения (heal_queue, no_control) у полного замка (отказ «limit»
## каждые 20 с), а штурм красных шёл прямо у ворот. Очередь раз в
## PANIC_HEAL_RETRY_SEC переиздавала command_move к точке ожидания всем, кто
## не MOVING/IDLE, — дерущийся бросал цель и шёл в чужие тела.
##   A. Контроль: тот же отряд мечников без очереди — урон по красным
##   B. Очередь, бой У точки ожидания — урон не меньше доли контроля
##   C. Очередь, бой в 14 м от точки ожидания — урон не меньше доли контроля,
##      приказов «к точке ожидания» дерущимся нет
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_heal_wait/Test.tscn

const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const FIGHT_SEC := 40.0
const SERIES := 3
const _UCfgT := preload("res://scripts/unit_stats_config.gd")

class FullCastle extends Castle:
	func garrison_limit() -> int:
		return 0
	# Крепость 2 + 8 (ТЗ 23.11.2026, castle_slots_2_8): «Лечение» считается
	# отдельно от garrison_limit — полная крепость = ноль мест лечения
	func heal_limit() -> int:
		return 0
	# Неуязвима: красные, добив мечников, сносили крепость, и следующая сцена
	# получала освобождённый объект (SCRIPT ERROR в _scene, 12.11)
	func take_damage(_amount: float, _attacker: Node = null) -> void:
		pass

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(1500.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 1500 с")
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
	print("\n═════ ИТОГ qa_heal_wait: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Запас жизни живых (павшие — ноль)
func _hp_sum(men: Array) -> float:
	var s := 0.0
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			s += (u as Unit).current_health
	return s

## Сцена: мечники игрока в off м от кольца замка по +X, два отряда рыцарей
## красных идут на них с +X. queue — отряд в очереди лечения после паники
func _scene(castle: Castle, off: float, queue: bool) -> Dictionary:
	_purge_wild(_site, 70.0)
	await pframes(3)
	var cp: Vector3 = castle.global_position
	var at: Vector3 = cp + Vector3(castle.ring_radius() + off, 0.0, 0.0)
	var rp: Array = _squad("swordsman", P, at, 30, 10, 0.9, 1.0)
	var psid: int = rp[0]
	var pmen: Array = rp[1]
	var e1: Array = _squad("warrior", E, at + Vector3(10.0, 0.0, -4.0), 30, 10, 0.7, -1.0)
	var e2: Array = _squad("warrior", E, at + Vector3(10.0, 0.0, 4.0), 30, 10, 0.7, -1.0)
	var emen: Array = (e1[1] as Array) + (e2[1] as Array)
	await pframes(5)
	if queue:
		GameManager._end_panic(psid)
	var sq: Dictionary = GameManager.squads[psid]
	print("  отряд %d: очередь %s, без управления %s, «!» %s" % [psid, str(sq.get("heal_queue", false)),
		str(sq.get("no_control", false)), str(sq.get("alert_ms") != null)])
	GameManager.squad_attack_squad(int(e1[0]), psid, true)
	GameManager.squad_attack_squad(int(e2[0]), psid, true)
	var e_hp0: float = _hp_sum(emen)
	var p_hp0: float = _hp_sum(pmen)
	var t0: int = Unit.game_ms()
	var g := 0
	var samples := 0
	var striking := 0
	var idle_hit := 0
	var cut := 0            # дерущийся получил приказ хода (ATTACKING → MOVING)
	var prev: Dictionary = {}
	var hist: Dictionary = {}
	var w0: int = GameManager.heal_queue_waits
	while Unit.game_ms() < t0 + int(FIGHT_SEC * 1000.0) and g < 6000:
		await pframes(5)
		g += 5
		for u in pmen:
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var m := u as Unit
			var st: int = m.state
			var was: Variant = prev.get(m.get_instance_id())
			if was != null and int(was) == Unit.State.ATTACKING and st == Unit.State.MOVING and m.attack_target == null:
				cut += 1
			prev[m.get_instance_id()] = st
		if g % 30 == 0:
			for u2 in pmen:
				if not is_instance_valid(u2) or (u2 as Unit).is_dead():
					continue
				var m2 := u2 as Unit
				samples += 1
				var key: String = "%s%s%s%s%s" % [["IDLE", "MOVING", "ATTACKING"][mini(m2.state, 2)] if m2.state <= 2 else str(m2.state),
					"/отход" if m2.retreating else "", "/бег" if m2.sprinting else "",
					"/без цели" if m2.attack_target == null else ("/цель далеко" if m2._target_out_of_reach() else "/бьёт"),
					"/сдвиг" if m2.moved_recently() else ""]
				hist[key] = int(hist.get(key, 0)) + 1
				if m2.state == Unit.State.ATTACKING and not m2._target_out_of_reach():
					striking += 1
				elif m2.recently_hit() if m2.has_method("recently_hit") else false:
					idle_hit += 1
	var out := {
		"dmg_out": e_hp0 - _hp_sum(emen),
		"dmg_in": p_hp0 - _hp_sum(pmen),
		"strike": float(striking) / float(maxi(samples, 1)),
		"cut": cut,
		"alive": pmen.filter(func(x): return is_instance_valid(x) and not (x as Unit).is_dead()).size(),
		"queue_end": bool((GameManager.squads.get(psid, {}) as Dictionary).get("heal_queue", false)),
		"noctl_end": bool((GameManager.squads.get(psid, {}) as Dictionary).get("no_control", false)),
	}
	print("  разбор: урон по красным %.0f, по нам %.0f, бьёт на длине оружия %.0f %%, срывов боя приказом хода %d, живых %d, очередь в конце %s" % [
		float(out["dmg_out"]), float(out["dmg_in"]), float(out["strike"]) * 100.0, int(out["cut"]),
		int(out["alive"]), str(out["queue_end"])])
	out["moving_free"] = float(hist.get("MOVING/без цели/сдвиг", 0)) / float(maxi(samples, 1))
	var keys: Array = hist.keys()
	keys.sort_custom(func(x, y): return int(hist[x]) > int(hist[y]))
	for k in keys:
		print("    %-40s %5.1f %%" % [k, 100.0 * float(hist[k]) / float(maxi(samples, 1))])
	print("    приказов ожидания у замка: %d" % (GameManager.heal_queue_waits - w0))
	_kill_all(pmen)
	_kill_all(emen)
	await pframes(10)
	return out

func _run() -> void:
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
	var _Opt = load("res://scripts/perf_config.gd")
	var truce0: bool = _Opt.truce_strict
	_Opt.truce_strict = false
	var pco: float = GameManager.panic_chance_override
	GameManager.panic_chance_override = 0.0
	main._clear_area_of_resources(_site, 70.0)
	_purge_wild(_site, 90.0)
	await pframes(3)
	var castle := FullCastle.new()
	castle.faction = P
	main.world_add(castle)
	castle.global_position = Vector3(_site.x - 20.0, GameManager.get_terrain_height(_site.x - 20.0, _site.z), _site.z)
	await pframes(5)
	print("  замок: кольцо %.1f м, точка ожидания в %.1f м от кольца, переспрос %.0f с" % [
		castle.ring_radius(), _UCfgT.PANIC_HEAL_WAIT_R, _UCfgT.PANIC_HEAL_RETRY_SEC])
	var wait_off: float = _UCfgT.PANIC_HEAL_WAIT_R

	# Серия: SERIES прогонов, конфигурации чередуются (разброс одного прогона ±25 %)
	var cfgs: Array = [["A", 0.0, false, true], ["B", 0.0, true, true], ["C", 14.0, true, true],
		["B0", 0.0, true, false], ["C0", 14.0, true, false]]
	var acc: Dictionary = {}
	var hwf0: bool = _Opt.heal_wait_fight
	for k in range(SERIES):
		for cf in cfgs:
			print("\n── прогон %d, %s: очередь %s, от точки ожидания %.0f м, heal_wait_fight %s ──" % [
				k, String(cf[0]), str(cf[2]), float(cf[1]), str(cf[3])])
			_Opt.heal_wait_fight = bool(cf[3])
			var r: Dictionary = await _scene(castle, wait_off + float(cf[1]), bool(cf[2]))
			var e: Dictionary = acc.get(cf[0], {"dmg": 0.0, "cut": 0, "mf": 0.0})
			e["dmg"] = float(e["dmg"]) + float(r["dmg_out"]) / float(SERIES)
			e["cut"] = int(e["cut"]) + int(r["cut"])
			e["mf"] = float(e["mf"]) + float(r["moving_free"]) / float(SERIES)
			e["noctl"] = int(e.get("noctl", 0)) + (1 if bool(r["noctl_end"]) else 0)
			acc[cf[0]] = e
	_Opt.heal_wait_fight = hwf0
	print("\n── Итог серии (%d прогонов, среднее) ──" % SERIES)
	for key in ["A", "B", "C", "B0", "C0"]:
		var e2: Dictionary = acc[key]
		print("  %-3s урон по красным %6.0f, срывов боя %3d, к точке без цели %4.1f %%" % [key, float(e2["dmg"]),
			int(e2["cut"]), float(e2["mf"]) * 100.0])
	print("  переспросов очереди, пропущенных из-за боя: %d" % GameManager.heal_wait_fights)
	var ref: float = maxf(float(acc["A"]["dmg"]), 1.0)
	verdict("A1 контроль дрался (урон по красным > 0)", float(acc["A"]["dmg"]) > 0.0)
	verdict("B1 в очереди у точки ожидания урон ≥ 0.75 контроля", float(acc["B"]["dmg"]) >= 0.75 * ref,
		"%.0f против %.0f" % [float(acc["B"]["dmg"]), ref])
	verdict("C1 в очереди вдали от точки урон ≥ 0.75 контроля", float(acc["C"]["dmg"]) >= 0.75 * ref,
		"%.0f против %.0f" % [float(acc["C"]["dmg"]), ref])
	verdict("C2 очередь не срывает бой приказом хода (≤ 1 срыва на прогон)", int(acc["C"]["cut"]) <= SERIES,
		"%d" % int(acc["C"]["cut"]))
	verdict("B3 отряд в очереди под ударами снова управляем (no_control снят во всех прогонах)",
		int(acc["B"].get("noctl", 0)) == 0 and int(acc["C"].get("noctl", 0)) == 0,
		"без управления в конце: B %d, C %d из %d" % [int(acc["B"].get("noctl", 0)), int(acc["C"].get("noctl", 0)), SERIES])
	verdict("B2 очередь не срывает бой приказом хода (≤ 1 срыва на прогон)", int(acc["B"]["cut"]) <= SERIES,
		"%d" % int(acc["B"]["cut"]))
	_Opt.truce_strict = truce0
	GameManager.panic_chance_override = pco
	_finish()
