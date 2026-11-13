extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: «ВСТАЛИ КОЛОМ В ЗАМЕСЕ» (ТЗ 03.11.2026, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: в долгом замесе часть бойцов стоит прямо перед врагом и не бьёт,
## соседи дерутся. Сцена: люди (копейщики, мечники, лучники) против орды
## (гоблины, конница, туши) и красных (мечники, копейщики), три стороны в
## одной свалке, все с приказом атаки на ближнего; часть отрядов без приказа
## (только авто-агро). Раз в SAMPLE_SEC по каждому живому бойцу: враг в
## пределах attack_range + REACH_PAD (ядро, nearest_enemy_offset) И счётчик
## ударов _strike_count не вырос за FREEZE_SEC — «стоит колом». Исключены
## спящие (dormant), гарнизон, паника, отход, призрак, лежащие, стрелки
## (не дерутся вплотную по построению) и монахи.
## Печатает долю «колом» по окнам и разбор причин по признакам бойца.
## Вердикт один: доля «колом» среди бойцов в контакте не выше FREEZE_MAX.
## Запуск: godot --headless --path . res://qa_melee_freeze/Probe.tscn -- secs=90 mult=3

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")

const SAMPLE_SEC := 1.0
const FREEZE_SEC := 3.0
## «В пределах удара»: центр чужого не дальше attack_range + REACH_PAD
const REACH_PAD := 0.05
const FREEZE_MAX := 0.03

var SECS := 90.0
var MULT := 3
var main = null
var _done := false
var _all: Array = []
## instance_id → [последний _strike_count, game_ms последнего роста]
var _seen: Dictionary = {}
var _knobs: Dictionary = {}
var _detail_left: int = 25

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"secs": SECS = float(kv[1])
			"mult": MULT = int(kv[1])
	call_deferred("_run")
	get_tree().create_timer(SECS * 3.0 + 240.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: зонд не завершился")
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
		_all.append(u)
	return [men, sid]

func _nearest_live(from: Vector3, fac: int) -> Unit:
	var best: Unit = null
	var bd := INF
	for raw in _all:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u.is_dead() or u.faction == fac:
			continue
		var d: float = from.distance_to(u.global_position)
		if d < bd:
			bd = d
			best = u
	return best

func _order(sq: Array) -> void:
	var men: Array = sq[0]
	var c: Vector2 = GameManager.squad_centre_xz(int(sq[1]))
	if c.x == INF or men.is_empty():
		return
	var fac: int = -1
	for raw in men:
		if raw != null and is_instance_valid(raw) and not (raw as Unit).is_dead():
			fac = (raw as Unit).faction
			break
	if fac < 0:
		return
	var t: Unit = _nearest_live(Vector3(c.x, 0.0, c.y), fac)
	if t == null:
		return
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).command_attack(t, true, false, false)

func _run() -> void:
	seed(11)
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
	main._clear_area_of_resources(Vector3.ZERO, 100.0)
	GameManager.pop_limit_enabled = false
	var pf: int = Constants.FACTION_PLAYER
	var ef: int = Constants.FACTION_ENEMY
	var gf: int = Constants.FACTION_GOBLIN
	var sq_all: Array = []
	var gs: Dictionary = _GobCfg.SQUAD_SIZE
	for k in range(MULT):
		var x: float = -36.0 + float(k) * 26.0
		sq_all.append(_squad("spearman", pf, Vector3(x, 0.0, -14.0), _UCfg.squad_size("spearman"), 10, 0.6))
		sq_all.append(_squad("warrior", pf, Vector3(x + 12.0, 0.0, -14.0), _UCfg.squad_size("warrior"), 10, 0.6))
		sq_all.append(_squad("archer", pf, Vector3(x + 6.0, 0.0, -26.0), _UCfg.squad_size("archer"), 10, 0.8))
		sq_all.append(_squad("goblin_spearman", gf, Vector3(x, 0.0, 14.0), int(gs["goblin_spearman"]), 12, 0.9))
		sq_all.append(_squad("goblin_rider", gf, Vector3(x + 14.0, 0.0, 20.0), int(gs["goblin_rider"]), 8, 1.2))
		sq_all.append(_squad("big_goblin", gf, Vector3(x + 8.0, 0.0, 26.0), int(gs["big_goblin"]), 3, 2.4))
		sq_all.append(_squad("warrior", ef, Vector3(-60.0, 0.0, float(k) * 12.0 - 10.0), _UCfg.squad_size("warrior"), 8, 0.6))
		sq_all.append(_squad("spearman", ef, Vector3(60.0, 0.0, float(k) * 12.0 - 10.0), _UCfg.squad_size("spearman"), 8, 0.6))
	await pframes(10)
	# Две трети — с приказом атаки, треть — только авто-агро (стоят и ждут)
	for i in range(sq_all.size()):
		if i % 3 != 2:
			_order(sq_all[i])
	print("  сцена: бойцов %d, отрядов %d, mult=%d, %.0f с" % [_all.size(), sq_all.size(), MULT, SECS])
	var t_end: int = Unit.game_ms() + int(SECS * 1000.0)
	var t_next: int = Unit.game_ms()
	var reorder_next: int = Unit.game_ms() + 15000
	var tot_contact := 0
	var tot_frozen := 0
	var why: Dictionary = {}
	var samples: Array = []
	var win_c := 0
	var win_f := 0
	var win_t0: int = Unit.game_ms()
	while Unit.game_ms() < t_end:
		await get_tree().physics_frame
		var now: int = Unit.game_ms()
		# Как в партии: раз в 15 с отряды без дела получают новый приказ
		if now >= reorder_next:
			reorder_next = now + 15000
			for i in range(sq_all.size()):
				if i % 3 == 2:
					continue
				var sid: int = int(sq_all[i][1])
				if not GameManager.squads.has(sid) or GameManager.squad_in_combat(sid):
					continue
				_order(sq_all[i])
		if now < t_next:
			continue
		t_next = now + int(SAMPLE_SEC * 1000.0)
		var c_n := 0
		var f_n := 0
		for raw in _all:
			if raw == null or not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u.is_dead() or u._soa < 0:
				continue
			var id: int = u.get_instance_id()
			var rec: Variant = _seen.get(id)
			if rec == null or int((rec as Array)[0]) != u._strike_count:
				_seen[id] = [u._strike_count, now]
				rec = _seen[id]
			if u.dormant or u.garrisoned or u._panicked or u.retreating or u.is_ghost() \
					or u._down_until_ms > now or u.attack_range > 5.0 or u.stat_id == "monk":
				_seen[id] = [u._strike_count, now]
				continue
			var off: Vector3 = GameManager.army.nearest_enemy_offset(u._soa, u.attack_range + REACH_PAD + 0.6)
			var d: float = Vector2(off.x, off.z).length()
			if off.length_squared() < 1e-8 or d > u.attack_range + REACH_PAD:
				# Вне контакта часы «колом» не идут: подошедший к врагу после
				# погони получает полный срок на первый удар (иначе его время
				# считалось от удара, сделанного до погони)
				_seen[id] = [u._strike_count, now]
				continue
			c_n += 1
			# Порог — не меньше FREEZE_SEC и не меньше полутора кулдаунов плюс
			# шаг опроса: у туши кулдаун 2.7 с, и голые 3 с ловили перезарядку
			var lim_s: float = maxf(FREEZE_SEC, u._effective_cooldown() * 1.5 + SAMPLE_SEC)
			if now - int((rec as Array)[1]) < int(lim_s * 1000.0):
				continue
			f_n += 1
			var key: String = _reason(u, now)
			why[key] = int(why.get(key, 0)) + 1
		tot_contact += c_n
		tot_frozen += f_n
		win_c += c_n
		win_f += f_n
		if now - win_t0 >= 10000:
			samples.append([float(now - win_t0) * 0.001, win_c, win_f])
			print("  окно %.0f с: в контакте %d бойцо-замеров, колом %d (%.1f %%)" % [
				float(now) * 0.001, win_c, win_f, 100.0 * float(win_f) / maxf(float(win_c), 1.0)])
			win_c = 0
			win_f = 0
			win_t0 = now
	var share: float = float(tot_frozen) / maxf(float(tot_contact), 1.0)
	print("\n═════ РАЗБОР «КОЛОМ» (замеров %d) ═════" % tot_frozen)
	var keys: Array = why.keys()
	keys.sort_custom(func(a, b): return int(why[a]) > int(why[b]))
	for k in keys.slice(0, 40):
		print("  %6d  %s" % [int(why[k]), String(k)])
	var ok: bool = share <= FREEZE_MAX
	print("  ВЕРДИКТ F1 доля «колом» среди бойцов в контакте %.2f %% ≤ %.0f %%: %s" % [
		share * 100.0, FREEZE_MAX * 100.0, "ПРОШЛО" if ok else "НЕ ПРОШЛО"])
	print("\n═════ ИТОГ qa_melee_freeze: провалов: %d ═════" % (0 if ok else 1))
	_done = true
	get_tree().quit(0 if ok else 1)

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
