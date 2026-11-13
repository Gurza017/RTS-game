extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД qa_free_attack/Probe — «СТОЯТ СТОЛБОМ» (скриншот владельца 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Наш отряд копейщиков в «Атаке» (вольно) стоит длинной линией в 2 ряда;
## красный отряд бьёт его в торец. Раз в секунду: сколько наших в бою, сколько
## стоят без цели, когда враг на длине руки («столб») или в 5 м, сколько
## вошли внутрь чужого строя (ближе 0.6 м к чужому телу), потери.
## Запуск: godot --headless --path . res://qa_free_attack/Probe.tscn [-- secs=30 kind=spearman]

const F := Constants.FACTION_PLAYER
const GF := Constants.FACTION_GOBLIN
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _base: Vector3 = Vector3.ZERO
var _only: String = "abcde"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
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
	print("\n═════ ИТОГ qa_free_attack/Probe: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

## Строй: колонки по X, ряды по −Z от точки at
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, sp: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = _spawn(kind, fac, Vector3(at.x + (float(i % cols) - float(cols - 1) * 0.5) * sp, 0.0, at.z - float(i / cols) * sp))
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	var out: Array = []
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _immortal(u: Unit) -> void:
	u.max_health = 1e9
	u.current_health = 1e9
	u._soa_push_stats()

func _face(men: Array, d: Vector3) -> void:
	for m in men:
		(m as Unit)._facing = d
		(m as Unit)._flip_dirty = true

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h := 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h := 0.0
			for dz in [-20.0, 0.0, 20.0]:
				for dx in [-20.0, 0.0, 20.0]:
					var q: Vector3 = p + Vector3(dx, 0.0, dz)
					h = maxf(h, absf(GameManager.get_terrain_height(q.x, q.z)))
					if GameManager.is_water(q.x, q.z) or not GameManager.is_passable(q.x, q.z):
						h = 1e9
			if h < best_h:
				best_h = h
				best = p
	return best

func _clean() -> void:
	main._clear_area_of_resources(_base, 50.0)
	main._clear_trees(_base, 50.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() \
				and (u as Node3D).global_position.distance_to(_base) < 60.0:
			(u as Unit).take_damage(1e12)
	await pframes(20)

var _dbg2 := 0
var _dbg := 0

func _run() -> void:
	var secs := 30
	var kind := "spearman"
	var foe_kind := "spearman"
	var st := "attack"
	var foe_at := Vector3(-12.0, 0.0, -14.0)
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("secs="): secs = int(s.substr(5))
		if s.begins_with("kind="): kind = s.substr(5)
		if s.begins_with("foe="): foe_kind = s.substr(4)
		if s.begins_with("stance="): st = s.substr(7)
		if s.begins_with("flank="): foe_at = Vector3(26.0, 0.0, 2.0)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	for n2 in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n2) and n2 is Unit and (n2 as Unit).faction != F:
			(n2 as Unit).set_tick(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	_base = _flat_spot(Vector3(-40.0, 0.0, -50.0))
	await _clean()
	# Наша линия: 30 колонок × 2 ряда вдоль X, фронт −Z
	var mine: Array = _squad(kind, F, _base + Vector3(0.0, 0.0, 0.0), 60, 30, 0.7)
	var red: Array = _squad(foe_kind, Constants.FACTION_ENEMY, _base + foe_at, 60, 10, 0.7)
	var msid: int = mine[0]
	var men: Array = mine[1]
	for m in men:
		(m as Unit).set_stance(st)
	_face(men, Vector3(0, 0, -1))
	await pframes(30)
	var r := GameManager.squad_attack_squad(red[0], msid, true)
	print("  красным выдано целей: %d" % r)
	var hp_m0 := 0.0
	var hp_r0 := 0.0
	print("  t | наших жив | в бою | столб(враг≤2м, без цели) | ждут(враг≤5м, без цели) | внутри(≤0.6м) | красных жив")
	var last_pos: Dictionary = {}
	var frozen_sum := 0
	var near_sum := 0
	var had: Dictionary = {}
	var drops: Dictionary = {}
	var acq := 0
	for t in range(secs):
		for _f in range(60):
			await get_tree().physics_frame
			for m0 in men:
				if m0 == null or not is_instance_valid(m0) or (m0 as Unit).is_dead():
					continue
				var u0 := m0 as Unit
				var ht: bool = u0.attack_target != null
				var was: bool = had.get(u0, false)
				if ht and not was:
					acq += 1
				elif was and not ht:
					var k: String = "tag%d st%d" % [u0._pa_tag, u0.state]
					drops[k] = int(drops.get(k, 0)) + 1
				had[u0] = ht
		var alive := _alive(men)
		var eng := 0
		var frozen := 0
		var waiting := 0
		var inside := 0
		var reach_n := 0
		var dsum := 0.0
		var dn := 0
		var hp_m := 0.0
		for m in alive:
			var u := m as Unit
			var tgt = u.attack_target
			var has_t: bool = tgt != null and is_instance_valid(tgt) and not (tgt as Unit).is_dead() if (tgt != null and is_instance_valid(tgt) and tgt is Unit) else false
			hp_m += u.current_health
			if has_t or u.state == Unit.State.ATTACKING:
				eng += 1
			if has_t:
				var dd: float = u.global_position.distance_to((tgt as Unit).global_position)
				dsum += dd
				dn += 1
				if dd <= u.reach() + 0.1:
					reach_n += 1
				elif t % 5 == 4 and _dbg < 12:
					_dbg += 1
					var mv: float = u.global_position.distance_to(last_pos.get(u, u.global_position))
					var eb = GameManager.unit_grid.enemy_at(u.global_position, 1.0, F)
					var eb_d: float = u.global_position.distance_to((eb as Node3D).global_position) if eb != null else -1.0
					var ab := 99.0
					for o in alive:
						if o != u:
							ab = minf(ab, u.global_position.distance_to((o as Unit).global_position))
					if _dbg <= 3:
						var to: Vector3 = ((tgt as Unit).global_position - u.global_position).normalized()
						var nb := ""
						for o2 in alive:
							if o2 != u:
								var rel: Vector3 = (o2 as Unit).global_position - u.global_position
								if rel.length() < 1.3:
									# вдоль курса / поперёк
									nb += " (%.2f,%.2f st%d)" % [rel.dot(to), rel.x * to.z - rel.z * to.x, (o2 as Unit).state]
						print("    соседи [вдоль, поперёк]:" + nb)
					print("    враг≤1м: %s (%.2f, это цель: %s), ближайший свой %.2f" % [str(eb != null), eb_d, str(eb == tgt), ab])
					print("    стоит: d=%.2f reach=%.2f tag=%d state=%d moved1s=%.2f grip=%s contact=%s rank=%d forced=%s sprint=%s rush=%s" % [dd, u.reach(), u._pa_tag, u.state, mv, str(u._melee_grip), str(u._enemy_contact), u._live_rank, str(u._attack_is_forced), str(u.sprinting), str(u._rush_on)])
			var p: Vector3 = u.global_position
			var e2 = GameManager.unit_grid.enemy_at(p, 2.0, F)
			var e5 = GameManager.unit_grid.enemy_at(p, 5.0, F)
			var e06 = GameManager.unit_grid.enemy_at(p, 0.6, F)
			if e06 != null:
				inside += 1
			if not has_t and e5 != null and t % 5 == 4 and _dbg2 < 6:
				_dbg2 += 1
				var sc = u._squad_cached_enemy(7.0)
				var fn = u._find_nearest_enemy_in_range(7.0, "probe")
				print("    кэш отряда: %s (%.2f) скан: %s (%.2f) ease_engages=%d" % [str(sc != null), p.distance_to((sc as Node3D).global_position) if sc != null else -1.0, str(fn != null), p.distance_to((fn as Node3D).global_position) if fn != null else -1.0, GameManager.ease_engages])
				print("    без цели: d2=%s state=%d stance=%s clear_enemy=%s aggro_t=%.2f idle_wait=%s rank=%d giveup=%s aggroR=%.1f infight=%s post=%s leash=%.1f e5d=%.2f" % [str(e2 != null), u.state, u.stance, str(u._clear_enemy), u._aggro_timer, str(u._idle_wait), u._live_rank, str(u._giveup_hold_until_ms > Unit.game_ms()), u.aggro_radius(), str(GameManager.squad_in_combat(u.squad_id)), str(u._post_valid), u.aggro_leash(), p.distance_to((e5 as Node3D).global_position)])
			if not has_t and e2 != null:
				frozen += 1
			elif not has_t and e5 != null:
				waiting += 1
		for m2 in alive:
			last_pos[m2] = (m2 as Unit).global_position
		_dbg = 0
		_dbg2 = 0
		frozen_sum += frozen
		near_sum += waiting
		var hp_r := 0.0
		for q in _alive(red[1]):
			hp_r += (q as Unit).current_health
		print("  %2d | %3d | %3d | %3d | %3d | %3d | %3d | достают %d, ср.дист %.2f, HP наших %.0f красных %.0f" % [t + 1, alive.size(), eng, frozen, waiting, inside, _alive(red[1]).size(), reach_n, dsum / maxf(dn, 1), hp_m, hp_r])
	print("  взято целей %d, потери цели по участкам: %s; ядро: обходов %d, очередь %d" % [acq, str(drops), GameManager.army.ally_detours(), GameManager.army.queue_holds()])
	print("  ИТОГ ЗОНДА: столбо-секунд %d, ждущих-секунд %d, наших %d, красных %d" % [frozen_sum, near_sum, _alive(men).size(), _alive(red[1]).size()])
	_finish()
