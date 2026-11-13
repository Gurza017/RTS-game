extends Node

## ЗОНД: «НАШИ КОПЕЙЩИКИ СТОЯТ, ПОКА ИХ БЬЮТ ТРИ КРАСНЫХ» (ТЗ 03.11.2026,
## пятое письмо, п. 4). Отряд копейщиков игрока сначала добивает гоблинов,
## затем с фланга/тыла заходят три красных копейщика с приказом атаки.
## Раз в секунду: наш боец, у которого живой красный в пределах reach и
## ударов за FREEZE_SEC не прибавилось, — «ступор». Печать причин.
## Запуск: godot --headless --path . res://qa_spear_stupor/Probe.tscn -- stance=attack side=flank

const _Opt := preload("res://scripts/perf_config.gd")
const FREEZE_SEC := 3.0
var STANCE := "attack"
var SIDE := "flank"
var LOCK := 0
var MODE := "side"
var REDS := 6
var main = null
var _ours: Array = []
var _reds: Array = []
var _seen: Dictionary = {}
var _detail_left := 12

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"stance": STANCE = kv[1]
			"side": SIDE = kv[1]
			"lock": LOCK = int(kv[1])
			"mode": MODE = kv[1]
			"reds": REDS = int(kv[1])
	call_deferred("_run_retreat" if MODE == "retreat" else "_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ")
		get_tree().quit(2))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _g(p: Vector3) -> Vector3:
	return Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)

func _spawn(uid: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = _g(at)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(uid: String, fac: int, at: Vector3, n: int, cols: int, gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, uid)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * gap, 0.0, float(i / cols) * gap)
		var u := _spawn(uid, fac, p)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [men, sid]

func _alive(arr: Array) -> Array:
	var r: Array = []
	for raw in arr:
		if raw != null and is_instance_valid(raw) and not (raw as Unit).is_dead():
			r.append(raw)
	return r

## Сценарий «в замок сквозь красных»: отряд копейщиков игрока зовут в замок
## (как после паники — _tick_heal_queue → request_garrison), между ним и
## воротами стоят REDS красных копейщиков с приказом атаки на отряд
func _run_retreat() -> void:
	seed(7)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(8)
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai"]:
		if main.get(k) != null:
			(main.get(k) as Node).set_process(false)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			(n as Unit).take_damage(1.0e12)
	await pframes(6)
	GameManager.pop_limit_enabled = false
	var pf: int = Constants.FACTION_PLAYER
	var ef: int = Constants.FACTION_ENEMY
	var castle := Castle.new()
	castle.faction = pf
	main.world_add(castle)
	castle.global_position = _g(Vector3(-20, 0, -20))
	main._clear_area_of_resources(Vector3(-20, 0, -20), 50.0)
	await pframes(4)
	if castle == null:
		print("  НЕТ КРЕПОСТИ")
		get_tree().quit(1)
		return
	var gate: Vector3 = castle._gate_position()
	var out: Vector3 = Vector3(gate.x - castle.global_position.x, 0, gate.z - castle.global_position.z).normalized()
	var at: Vector3 = gate + out * 24.0
	var mid: Vector3 = gate + out * 17.0
	main._clear_area_of_resources(gate + out * 15.0, 25.0)
	var our := _squad("spearman", pf, at, 18, 6, 0.6)
	_ours = our[0]
	var side := Vector3(out.z, 0, -out.x)
	var red := _squad("spearman", ef, mid - side * 1.5, REDS, REDS, 0.7)
	_reds = red[0]
	await pframes(10)
	for r in _reds:
		(r as Unit).command_attack(_ours[0], true, false, false)
	# Контакт
	var t0: int = Unit.game_ms()
	while Unit.game_ms() - t0 < 10000:
		await pframes(10)
		var hit := false
		for o in _alive(_ours):
			if (o as Unit).current_health < (o as Unit).max_health - 0.01:
				hit = true
				break
		if hit:
			break
	var ok: bool = castle.request_garrison(int(our[1]))
	print("  в замок: принят=%s, контакт через %.1f с" % [str(ok), (Unit.game_ms() - t0) / 1000.0])
	var s0: int = 0
	for o in _ours:
		s0 += (o as Unit)._strike_count
	var a0: int = Unit.retreat_stuck_answers
	var t1: int = Unit.game_ms()
	while Unit.game_ms() - t1 < 30000:
		await pframes(30)
		if _alive(_reds).is_empty():
			break
	var s1: int = 0
	var inside: int = 0
	for o in _ours:
		if is_instance_valid(o):
			s1 += (o as Unit)._strike_count
			if (o as Unit).garrisoned:
				inside += 1
	print("  через %.1f с: красных живых %d из %d, наших живых %d из 18 (в замке %d), наших ударов %d, ответов застрявшего %d" % [
		(Unit.game_ms() - t1) / 1000.0, _alive(_reds).size(), REDS, _alive(_ours).size(), inside, s1 - s0, Unit.retreat_stuck_answers - a0])
	# Дойдут ли оставшиеся после боя
	var t2: int = Unit.game_ms()
	while Unit.game_ms() - t2 < 30000:
		await pframes(30)
		inside = 0
		for o in _ours:
			if is_instance_valid(o) and (o as Unit).garrisoned:
				inside += 1
		if inside >= _alive(_ours).size():
			break
	print("  в замке через %.1f с после боя: %d из живых %d" % [(Unit.game_ms() - t2) / 1000.0, inside, _alive(_ours).size()])
	get_tree().quit(0)

func _run() -> void:
	seed(7)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(8)
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai"]:
		if main.get(k) != null:
			(main.get(k) as Node).set_process(false)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			(n as Unit).take_damage(1.0e12)
	await pframes(6)
	main._clear_area_of_resources(Vector3.ZERO, 60.0)
	GameManager.pop_limit_enabled = false
	var pf: int = Constants.FACTION_PLAYER
	var ef: int = Constants.FACTION_ENEMY
	var gf: int = Constants.FACTION_GOBLIN
	var our := _squad("spearman", pf, Vector3(0, 0, 0), 30, 10, 0.6)
	_ours = our[0]
	for u in _ours:
		(u as Unit).set_stance(STANCE)
	var gob := _squad("goblin_spearman", gf, Vector3(0, 0, 8), 8, 8, 0.9)
	await pframes(10)
	for g in gob[0]:
		(g as Unit).command_attack(_ours[5], true, false, false)
	if LOCK == 1:
		for u in _ours:
			(u as Unit).command_attack(gob[0][0], true, false, false)
	# Ждём, пока гоблины кончатся (потолок 40 с)
	var t0: int = Unit.game_ms()
	while not _alive(gob[0]).is_empty() and Unit.game_ms() - t0 < 40000:
		await pframes(10)
	print("  гоблины выбиты за %.1f с, наших %d" % [(Unit.game_ms() - t0) / 1000.0, _alive(_ours).size()])
	await pframes(60)
	# Три красных с фланга (+X) или тыла (-Z)
	var c: Vector2 = GameManager.squad_centre_xz(int(our[1]))
	var at := Vector3(c.x + 9.0, 0, c.y) if SIDE == "flank" else Vector3(c.x, 0, c.y - 9.0)
	var red := _squad("spearman", ef, at, 3, 3, 0.7)
	_reds = red[0]
	await pframes(4)
	var al: Array = _alive(_ours)
	for r in _reds:
		var best: Unit = null
		var bd := INF
		for o in al:
			var d: float = (o as Unit).global_position.distance_to((r as Unit).global_position)
			if d < bd:
				bd = d
				best = o
		(r as Unit).command_attack(best, true, false, false)
	var t1: int = Unit.game_ms()
	var tot_c := 0
	var tot_f := 0
	var reasons: Dictionary = {}
	while Unit.game_ms() - t1 < 30000 and not _alive(_reds).is_empty():
		await pframes(60)
		var now: int = Unit.game_ms()
		var lr: Array = _alive(_reds)
		for raw in _alive(_ours):
			var u := raw as Unit
			var id: int = u.get_instance_id()
			var rec: Variant = _seen.get(id)
			if rec == null or int(rec[0]) != u._strike_count:
				_seen[id] = [u._strike_count, now]
				rec = _seen[id]
			var near: Unit = null
			for rr in lr:
				var dd: float = Vector2((rr as Unit).global_position.x - u.global_position.x, (rr as Unit).global_position.z - u.global_position.z).length()
				if dd <= u.attack_range + u._pad_of(rr):
					near = rr
					break
			if near == null:
				_seen[id] = [u._strike_count, now]
				continue
			tot_c += 1
			if now - int(rec[1]) >= int(FREEZE_SEC * 1000.0):
				tot_f += 1
				if _detail_left > 0 and u.state == Unit.State.IDLE:
					_detail_left -= 1
					var ah = u._find_nearest_enemy_in_range(u.attack_range, "probe")
					var nt = near.attack_target
					var nts: String = "нет"
					if nt != null and is_instance_valid(nt) and nt is Unit:
						nts = "отряд %d ф%d" % [(nt as Unit).squad_id, (nt as Unit).faction]
					print("    IDLE: d=%.2f range=%.2f at_hand=%s front=%s hits=%s aggro_t=%.2f near.state=%d near.target=%s мой отряд %d" % [
						Vector2(near.global_position.x - u.global_position.x, near.global_position.z - u.global_position.z).length(),
						u.attack_range, str(ah != null), str(u._in_phalanx_front(near)), str(u._hits_my_squad(near)),
						u._aggro_timer, int(near.state), nts, u.squad_id])
				var key := _reason(u, now)
				reasons[key] = int(reasons.get(key, 0)) + 1
	var hp: Array = []
	for r in _reds:
		hp.append("мёртв" if (not is_instance_valid(r) or (r as Unit).is_dead()) else "%.0f" % (r as Unit).current_health)
	print("  красные через %.1f с: %s; наших %d" % [(Unit.game_ms() - t1) / 1000.0, ", ".join(hp), _alive(_ours).size()])
	print("  в контакте замеров %d, ступор %d (%.1f %%)" % [tot_c, tot_f, 100.0 * tot_f / maxf(tot_c, 1)])
	var keys: Array = reasons.keys()
	keys.sort_custom(func(a, b): return reasons[a] > reasons[b])
	for k in keys.slice(0, 12):
		print("    %4d  %s" % [reasons[k], k])
	get_tree().quit(0)

## Признаки бойца, стоящего колом, одной строкой (ключ разбора)
func _reason(u: Unit, now: int) -> String:
	var parts: Array = []
	parts.append(u.stat_id)
	parts.append("ф%d" % u.faction)
	parts.append(String(Unit.State.keys()[int(u.state)]))
	if u._box_on:
		parts.append("коробка ряд %d" % u._box_row)
	if u._atk_snooze:
		parts.append("дрёма")
	if u._phys_asleep:
		parts.append("сон")
	if not u.tick_on:
		parts.append("тик выкл")
	var t = u.attack_target
	if t == null or not is_instance_valid(t):
		parts.append("цели нет")
	else:
		var tn := t as Node3D
		var td: float = Vector2(tn.global_position.x - u.global_position.x, tn.global_position.z - u.global_position.z).length()
		var tu := t as Unit
		var tag: String = "цель %s" % ("здание" if tu == null else tu.stat_id)
		if tu != null and tu.is_dead():
			tag += " мёртв"
		if tu != null and (tu.is_ghost() or tu.garrisoned):
			tag += " призрак/гарнизон"
		parts.append("%s %.0f м" % [tag, snappedf(td, 1.0)])
	if t != null and is_instance_valid(t):
		var tn2 := t as Node3D
		var td2: float = Vector2(tn2.global_position.x - u.global_position.x, tn2.global_position.z - u.global_position.z).length()
		parts.append("достаёт" if td2 <= u.reach() else ("подтяг" if u._should_pull_up(td2) else "не подтяг"))
		if td2 <= u.reach() and _detail_left > 0 and u.state == Unit.State.ATTACKING and u._engaged_once:
			_detail_left -= 1
			var _need: int = -1
			if u._soa >= 0 and u._soa < GameManager.atk_need.size():
				_need = GameManager.atk_need[u._soa]
			print("    ПОДРОБНО need=%d engaged=%s reach=%.2f d=%.2f | %s ф%d: таймер %.4f кд %.2f, ударов %d, замеш %d, рывок %d, полутакт %s, коробка %s, касание %d, дрёма %s, тик назад %d" % [
				_need, str(u._engaged_once), u.reach(), td2, u.stat_id, u.faction, u._attack_timer, u._effective_cooldown(), u._strike_count, u._hesitate_until_ms - now_ms_probe(), u._rush_until_ms,
				str(u._atk_half), str(u._box_on), u._hit_pend_ms, str(u._atk_snooze), Unit.phys_frame - u._last_pf])
	var age: int = Unit.phys_frame - u._last_pf
	parts.append("тик≤3" if age <= 3 else ("тик≤30" if age <= 30 else "тика нет"))
	if _Opt.profile_physics:
		parts.append("ветка %d" % u._pa_tag)
	if u._auto_pilot:
		parts.append("ядро")
	if u._rear_press:
		parts.append("напор")
	if u._melee_grip:
		parts.append("сцепка")
	if u._stance_holds_ground():
		parts.append("держит место")
	if u.holds_ground_on_aggro():
		parts.append("стоит на агро")
	if u._hit_pend_ms > 0:
		parts.append("касание ждёт")
	if u._attack_timer <= 0.0:
		parts.append("готов")
	if u.stance != "attack":
		parts.append("стойка " + u.stance)
	if u.player_order_active():
		parts.append("приказ")
	if u.target_lock:
		parts.append("замок")
	if u.sprinting:
		parts.append("бег")
	if u._hesitate_until_ms > now:
		parts.append("замешательство")
	if u.squad_id > 0 and GameManager.squad_in_combat(u.squad_id):
		parts.append("отряд в бою")
	return ", ".join(parts)


func now_ms_probe() -> int:
	return Unit.game_ms()
