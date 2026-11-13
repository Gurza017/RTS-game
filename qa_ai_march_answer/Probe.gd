extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «КРАСНЫЕ ИДУТ СПИНОЙ И НЕ ОТВЕЧАЮТ» (ТЗ 11.11.2026, шестое письмо, п. 3)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба со скриншотом: колонна красных рыцарей уходит мимо наших копейщиков,
## те колют её в спину, рыцари не отвечают. Лог партии: отряд 331 (warrior,
## красные) — 26 из 27 MOVING к точке в 106 м, «бой true», 29 → 7 живых.
## Сценарий: красные мечники завязали бой с приманкой, ИИ выдаёт им приказ
## марша (command_move, как EnemyAI._deploy) в точку за нашим строем копейщиков
## в «Защите». Зонд считает: сколько красных идёт под признаком _disengaging,
## сколько дерётся, потери сторон.
##   -- [reissue=2] [sec=45] [kind=warrior] [knob=ai_disengage_expire:0]
## Вердиктов нет.

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const E := Constants.FACTION_ENEMY

var main = null
var _args: Dictionary = {}
var _mine: Dictionary = {}
var _site: Vector3 = Vector3.ZERO
var _frames: int = 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 600 с")
		get_tree().quit())

func _arg(k: String, d: float) -> float:
	return float(_args.get(k, str(d)))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _physics_process(_d: float) -> void:
	if main == null:
		return
	_frames += 1
	if _frames % 30 == 0:
		_purge_wild()

func _purge_wild() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	_mine[u.get_instance_id()] = true
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, f: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(-f.z, 0.0, f.x)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - f * (float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u._facing = f
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	GameManager.squad_set_formation(sid, slots, f, false)
	return [sid, men]

func _stance(sid: int, st: String) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).set_stance(st)
	GameManager.on_squad_stance(sid, st)

func _alive(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _flat_spot(x0: float, x1: float) -> Vector3:
	var best := Vector3.ZERO
	var best_s := 1e9
	var hz: float = main.MAP_CLAMP_Z - 60.0
	var x: float = x0
	while x <= x1:
		var z: float = -hz
		while z <= hz:
			var h0: float = GameManager.get_terrain_height(x, z)
			var worst := 0.0
			var bad := false
			for ix in range(-4, 5):
				for iz in range(-3, 4):
					var qx: float = x + float(ix) * 10.0
					var qz: float = z + float(iz) * 10.0
					if GameManager.is_water(qx, qz) or GameManager.is_cliff(qx, qz):
						bad = true
					worst = maxf(worst, absf(GameManager.get_terrain_height(qx, qz) - h0))
			if not bad and worst < best_s:
				best_s = worst
				best = Vector3(x, 0.0, z)
			z += 12.0
		x += 12.0
	return best

func _order_march(men: Array, goal: Vector3, course: Vector3, cols: int) -> void:
	var side := Vector3(-course.z, 0.0, course.x)
	var i := 0
	for x in men:
		if x == null or not is_instance_valid(x) or (x as Unit).is_dead():
			continue
		var p: Vector3 = goal + side * ((float(i % cols) - float(cols - 1) * 0.5) * 0.7) - course * (float(i / cols) * 0.7)
		(x as Unit).command_move(p, false, course)
		i += 1

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq", "autosave"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	for fac in [G, E, P]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b.has_method("take_damage"):
				b.take_damage(1e12)
	_purge_wild()
	await pframes(120)
	_purge_wild()
	await pframes(5)

	_site = _flat_spot(70.0, main.MAP_CLAMP_X - 90.0)
	main._clear_trees(_site, 90.0)
	main._clear_area_of_resources(_site, 90.0)
	await pframes(5)

	var kind: String = String(_args.get("kind", "warrior"))
	var fr := Vector3(-1.0, 0.0, 0.0)          # красные идут по −X
	var red: Array = _squad(kind, E, _site + Vector3(40.0, 0.0, 0.0), 30, 6, 0.6, fr)
	# Приманка: пятеро наших мечников вплотную — красные берут цель
	var bait: Array = _squad("warrior", P, _site + Vector3(37.5, 0.0, 0.0), 5, 5, 0.6, -fr)
	# Наш строй в «Защите» — сбоку от дороги красных, фронтом к ней: колонна
	# проходит вдоль фронта на длине копья
	var pl: Array = _squad("spearman", P, _site + Vector3(8.0, 0.0, 3.2), 60, 20, 0.55, Vector3(0.0, 0.0, -1.0))
	_stance(int(pl[0]), "defense")
	await pframes(150)
	var with_tgt := 0
	for x in _alive(int(red[0])):
		if (x as Unit).attack_target != null and is_instance_valid((x as Unit).attack_target):
			with_tgt += 1
	print("\nЗОНД «МАРШ ИИ ПОД УДАРОМ»: площадка %s, род %s; у красных с целью перед приказом %d из %d" % [
		str(_site), kind, with_tgt, _alive(int(red[0])).size()])

	var goal: Vector3 = _site + Vector3(-60.0, 0.0, 0.0)
	_order_march(_alive(int(red[0])), goal, fr, 6)
	var reissue: float = _arg("reissue", 0.0)
	var secs: int = int(_arg("sec", 45))
	var pl0: int = _alive(int(pl[0])).size()
	var red0: int = _alive(int(red[0])).size()
	var dis_sum := 0
	var atk_sum := 0
	var stuck_sum := 0
	var tags: Dictionary = {}
	var held_sum := 0
	for s in range(secs):
		await pframes(60)
		if reissue > 0.0 and s > 0 and (s % int(reissue)) == 0:
			var mv: Array = []
			for x in _alive(int(red[0])):
				if (x as Unit).state != Unit.State.ATTACKING:
					mv.append(x)
			_order_march(mv, goal, fr, 6)
		var men: Array = _alive(int(red[0]))
		var dis := 0
		var atk := 0
		var mov := 0
		var mx := 0.0
		for x in men:
			var u := x as Unit
			if u._disengaging:
				dis += 1
			if u.state == Unit.State.ATTACKING:
				atk += 1
			elif u.state == Unit.State.MOVING:
				mov += 1
			mx += u.global_position.x - _site.x
		dis_sum += dis
		atk_sum += atk
		if s == 12:
			_Opt.profile_physics = true
		var stuck := 0
		var held := 0
		for x in men:
			var u2 := x as Unit
			if u2.state == Unit.State.ATTACKING and not u2.moved_recently() and u2.attack_target != null and is_instance_valid(u2.attack_target) 					and u2.global_position.distance_to((u2.attack_target as Node3D).global_position) > u2.attack_range + 1.5:
				stuck += 1
				if _Opt.profile_physics:
					var tg: String = String(Unit.PA_TAGS[u2._pa_tag]) if u2._pa_tag < Unit.PA_TAGS.size() else str(u2._pa_tag)
					tags[tg] = int(tags.get(tg, 0)) + 1
				if int(u2.get("_mass_hold_until")) > Unit.game_ms():
					held += 1
		stuck_sum += stuck
		held_sum += held
		if s % 3 == 0 or men.is_empty():
			print("  t=%2d с: красных %2d (идут %2d, дерутся %2d, «вывод из боя» %2d), средний x %+.1f; наших копейщиков %d" % [
				s + 1, men.size(), mov, atk, dis, (mx / float(men.size())) if not men.is_empty() else 0.0,
				_alive(int(pl[0])).size()])
		if men.is_empty():
			break
	print("  ИТОГ: красных %d → %d, наших копейщиков %d → %d; бойцо-секунд «вывод из боя» %d, в бою %d; СТОЯТ С ЦЕЛЬЮ ЗА ДОСЯГАЕМОСТЬЮ %d (из них под удержанием сноса %d)" % [
		red0, _alive(int(red[0])).size(), pl0, _alive(int(pl[0])).size(), dis_sum, atk_sum, stuck_sum, held_sum])
	print("  ветки автомата боя у стоящих: %s" % str(tags))
	var shown := 0
	for x in _alive(int(red[0])):
		if shown >= 4:
			break
		shown += 1
		var u := x as Unit
		print("     красный: %s, x %+.1f, до поста %.1f м, марш отложен %s (до цели марша %.1f м), отход %s, стойка %s, цель %s, якорь поводка %s" % [
			str(u.state), u.global_position.x - _site.x, u.global_position.distance_to(u.post_pos),
			str(u._march_pending), u.global_position.distance_to(u._march_target), str(u.retreating), str(u.stance),
			"есть" if u.attack_target != null else "нет", str(u._leash_from)])
	_Opt.profile_physics = true
	await pframes(40)
	# Геометрия кучи стоящих: до ближайшего своего, свои впереди по курсу к цели
	var allr: Array = _alive(int(red[0]))
	for x in allr:
		var u := x as Unit
		if u.state != Unit.State.ATTACKING or u.attack_target == null or not is_instance_valid(u.attack_target):
			continue
		var tp: Vector3 = (u.attack_target as Node3D).global_position
		var d: Vector3 = tp - u.global_position
		d.y = 0.0
		var dl: float = d.length()
		if dl < u.attack_range + 1.5:
			continue
		d /= dl
		var near := 1e9
		var ahead := 1e9
		var ahead_st := -1
		var in_floor := 0
		for y in get_tree().get_nodes_in_group("all_units"):
			if y == x or not is_instance_valid(y) or (y as Unit).is_dead() or (y as Unit).faction != u.faction:
				continue
			var q: Vector3 = (y as Unit).global_position - u.global_position
			q.y = 0.0
			var ql: float = q.length()
			near = minf(near, ql)
			if ql < 0.48:
				in_floor += 1
			if ql > 1e-3 and q.dot(d) / ql > 0.5 and ql < ahead:
				ahead = ql
				ahead_st = int((y as Unit).state)
		print("     стоит: (%+.1f, %+.1f) цель в %.1f м по курсу (%+.2f, %+.2f); ближайший свой %.2f м, в полу 0.48 — %d, свой впереди %.2f м (сост. %d), ряд %d, тег %d" % [
			u.global_position.x - _site.x, u.global_position.z - _site.z, dl, d.x, d.z, near, in_floor, ahead, ahead_st, int(u.get("_live_rank")), u._pa_tag])
	print("  пол сближения гасил шаг (счётчик ядра): %d" % GameManager.army.ally_floor_blocked())
	var n_atk := 0
	for x in _alive(int(red[0])):
		var u := x as Unit
		if u.state != Unit.State.ATTACKING or n_atk >= 6:
			continue
		n_atk += 1
		var t = u.attack_target
		var td: float = -1.0
		var tk: String = "?"
		if t != null and is_instance_valid(t):
			td = u.global_position.distance_to((t as Node3D).global_position)
			tk = String((t as Unit).stat_id) if t is Unit else "постройка"
		var extra: Dictionary = {}
		for k in ["_pa_tag", "_auto_pilot", "_charge_core", "_mass_hold_until", "_pursuit_anchored", "_gate_mode", "_dormant", "_melee_grip", "_attack_is_forced", "_enemy_contact", "_rear_press", "_atk_snooze", "_wall_hold", "_ally_wait", "_queue_wait", "_nav_dead_end", "_pull_up", "_live_rank", "_march_leased", "_approach_hold", "target_lock", "_trunk_ignore"]:
			var v = u.get(k)
			if v != null:
				extra[k] = v
		print("     дерущийся: (%+.1f, %+.1f), цель %s в %.1f м (досягаемость %.2f), двигался %s, обход %d; %s" % [
			u.global_position.x - _site.x, u.global_position.z - _site.z, tk, td, u.attack_range,
			str(u.moved_recently()), u._atk_route.size() - u._atk_route_i, str(extra)])
	get_tree().quit()
