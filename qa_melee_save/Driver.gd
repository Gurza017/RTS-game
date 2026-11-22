extends "res://qa_melee_save/Probe.gd"
## Ведёт зонд после смены сцены: часы игры, выборка раз в секунду, [A], выход
var _t0: float = -1.0
var _next: float = 0.0
var _am_done := false
var _wall0: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()

func _list_squads() -> void:
	var fl: Array = foes()
	var by: Dictionary = {}
	for m in watched():
		var u: Unit = m
		if not by.has(u.squad_id):
			by[u.squad_id] = []
		(by[u.squad_id] as Array).append(u)
	for sid in by:
		var mem: Array = by[sid]
		var c := Vector3.ZERO
		for u in mem:
			c += (u as Unit).global_position
		c /= float(mem.size())
		var nb: Array = _nearest(c, fl)
		var u0: Unit = mem[0]
		print("  отряд %d %s: %d бойцов, центр (%.0f, %.0f), ближайший враг %.1f м (%s фр%d), состояние %s, [A] %s" % [
			sid, u0.stat_id, mem.size(), c.x, c.z, float(nb[0]), (nb[1] as Unit).stat_id if nb[1] != null else "—",
			(nb[1] as Unit).faction if nb[1] != null else -1, Unit.State.keys()[u0.state],
			str(GameManager.main.selection_manager.squad_commander().attack_move_dest(sid)) if GameManager.main.selection_manager.squad_commander() != null else "?"])

func _physics_process(_d: float) -> void:
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Engine.time_scale != speed:
		Engine.time_scale = speed
	var t: float = Unit.game_sec
	if _t0 < 0.0:
		_t0 = t
		_next = t + 1.0
		print("ЗОНД: сейв загружен, часы %.0f с, бойцов рода %s стороны %d: %d" % [t, ",".join(kinds), fac, watched().size()])
		_list_squads()
		return
	if am and not _am_done and t - _t0 > 3.0:
		_am_done = true
		_issue_am()
	if t >= _next:
		_next += 1.0
		if watch_r > 0.0 and int(t - _t0) % 10 == 0:
			_print_watch(t - _t0)
		if not lite:
			sample(t - _t0)
	if t - _t0 >= sec or Time.get_ticks_msec() - _wall0 > int(sec * 1000.0 * 4.0 / maxf(speed, 0.25)) + 120000:
		_list_squads()
		report()
		get_tree().quit()

## Живые в круге watch (x, z, r) по сторонам и родам — размен в точке боя
func _print_watch(t: float) -> void:
	var cnt: Dictionary = {}
	var hp: Dictionary = {}
	for f in range(Constants.FACTION_COUNT):
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if not is_instance_valid(u) or not (u is Unit) or (u as Unit).is_dead():
				continue
			var p: Vector3 = (u as Unit).global_position
			if Vector2(p.x - watch_c.x, p.z - watch_c.y).length() > watch_r:
				continue
			var k: String = "фр%d %s" % [f, (u as Unit).stat_id]
			cnt[k] = int(cnt.get(k, 0)) + 1
			hp[k] = float(hp.get(k, 0.0)) + (u as Unit).current_health
	var keys: Array = cnt.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k in keys:
		parts.append("%s %d (HP %.0f)" % [k, int(cnt[k]), float(hp[k])])
	print("КРУГ t=%.0f: %s" % [t, ", ".join(parts)])

func _issue_am() -> void:
	var sm = GameManager.main.selection_manager
	var fl: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_ENEMY)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() and (u as Unit).stat_id == "spearman":
			fl.append(u)
	if fl.is_empty():
		print("ЗОНД: красных копейщиков нет — [A] не выдан")
		return
	var men: Array = watched()
	var c := Vector3.ZERO
	for u in men:
		c += (u as Unit).global_position
	c /= float(maxi(men.size(), 1))
	var nb: Array = _nearest(c, fl)
	var foe: Unit = nb[1]
	var dest: Vector3 = foe.global_position
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	sm.order_at_world(dest, true)
	print("ЗОНД: [A] выдан %d бойцам к красному копейщику отр%d в %.0f м, точка (%.0f, %.0f)" % [men.size(), foe.squad_id, float(nb[0]), dest.x, dest.z])
