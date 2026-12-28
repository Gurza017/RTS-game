extends Node
## Зонд партии 22.12 (Main 2): что на местах застреваний + цена выпуска отряда из крепости
##   -- nowait=1 slot=7
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const PAIRS := [
	["troll", 7.2, 26.9, 4.0, 24.4], ["troll", 10.3, 25.9, 4.0, 24.4], ["troll", -9.2, -25.0, -4.4, -24.3],
	["troll", 22.0, -22.3, 18.0, -23.6], ["troll", 19.6, -13.1, 16.0, -17.6], ["troll", -11.3, -19.4, -6.0, -17.6],
	["troll", -22.7, 23.1, -18.0, 24.4], ["troll", 3.4, 33.2, 2.0, 30.4],
	["gnoll", 4.7, 4.3, 6.2, 13.3], ["gnoll", -18.5, 6.4, -15.1, 13.9], ["gnoll", 15.2, 17.1, 6.6, 17.9],
	["spear", -24.5, 23.6, -16.0, 18.4], ["spear", -10.8, 9.1, -5.6, 5.7], ["spear", -24.7, 13.4, -15.3, 19.4],
	["spear", 9.6, -139.5, 9.5, -130.3], ["spear", 6.9, -135.5, 8.8, -130.3], ["spear", 5.6, -135.3, 11.8, -131.3],
	["spear", 6.5, -127.1, 8.1, -129.9], ["spear", 5.1, -127.4, 8.1, -129.9], ["spear", 16.1, -133.4, 14.6, -135.4],
	["spear", -34.5, -120.5, -43.2, -116.7], ["spear", -116.7, -26.1, -119.4, -24.7]]
var slot := 7
var is_driver := false
var _started := false
var _wall0 := 0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver: return
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("slot="): slot = int(String(a).substr(5))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("не загружен: ", err)
		get_tree().quit(1)
		return
	var drv: Node = (get_script() as GDScript).new()
	drv.set("is_driver", true)
	drv.set("slot", slot)
	get_tree().root.add_child.call_deferred(drv)
func _process(_d: float) -> void:
	if not is_driver or _started: return
	if Time.get_ticks_msec() - _wall0 > 250000:
		print("СТОРОЖ")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0: return
	_started = true
	_run()
func _ms(t0: int) -> float:
	return float(Time.get_ticks_usec() - t0) * 0.001
func _ch(x: float, z: float) -> String:
	var G = GameManager
	if G.is_water(x, z): return "~"
	if G.is_cliff(x, z): return "#"
	if G.in_building(x, z): return "B"
	if not G.is_passable(x, z): return "x"
	if not G.army.nav_free(x, z): return "o"
	return "."
func _map(x0: float, x1: float, z0: float, z1: float) -> void:
	print("карта x %.0f…%.0f, z %.0f…%.0f: ~вода #скала/лес Bпредмет xкарман oклетка сетки занята" % [x0, x1, z0, z1])
	var z := z0
	while z <= z1:
		var s := ""
		var x := x0
		while x <= x1:
			s += _ch(x, z)
			x += 1.0
		print("%6.0f %s" % [z, s])
		z += 1.0
func _run() -> void:
	for i in range(60): await get_tree().physics_frame
	var G = GameManager
	var bx: PackedStringArray = []
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if is_instance_valid(b) and (b as Building).faction == 2:
			bx.append("%s(%.0f,%.0f)" % [(b as Building).building_id, b.global_position.x, b.global_position.z])
	print("постройки орды: ", ", ".join(bx))
	for p in PAIRS:
		var a := Vector3(p[1], 0, p[2])
		var b := Vector3(p[3], 0, p[4])
		var cl: float = 4.0 if p[0] == "troll" else 1.5
		var r: PackedVector3Array = G.nav_route(a, b, cl)
		var lt: Vector3 = G.land_target(b)
		print("%s (%.1f,%.1f)[%s h%.1f] → (%.1f,%.1f)[%s h%.1f] land→(%.1f,%.1f) прямая занята %s, маршрут %d точек, дорога есть %s" % [p[0], a.x, a.z, _ch(a.x, a.z), G.get_terrain_height(a.x, a.z), b.x, b.z, _ch(b.x, b.z), G.get_terrain_height(b.x, b.z), lt.x, lt.z, str(G.nav_blocked(a, b, cl * 0.5)), r.size(), str(G.nav_last_ok)])
	_map(-34, 34, -36, 36)
	_map(-2, 66, -154, -106)
	# ── выпуск отряда ──
	var fr_list := [0, 1]
	for f in fr_list:
		for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
			if not (b is Castle) or not (b as Castle).is_stronghold(): continue
			var c := b as Castle
			var sids: Array = []
			for sid in G.squads.keys():
				var sq: Dictionary = G.squads[sid]
				if int(sq["faction"]) == f and String(sq["type"]) == "spearman" and (sq["members"] as Array).size() >= 40 and sids.size() < 6:
					sids.append(int(sid))
			for sid in sids:
				var ms: Array = G.squad_members(sid)
				for m in ms:
					if not (m as Unit).garrisoned: c.absorb_unit(m)
				await get_tree().physics_frame
				var gate: Vector3 = c._gate_position()
				var dest: Vector3 = c.rally_point if c.has_rally else gate
				var t0 := Time.get_ticks_usec()
				G.free_squad_spot(sid, dest)
				var t1: float = _ms(t0)
				t0 = Time.get_ticks_usec()
				c._release_members(sid)
				var t2: float = _ms(t0)
				await get_tree().physics_frame
				print("ВЫПУСК ф%d %s n=%d флажок %s: место %.2f мс, весь выпуск %.2f мс" % [f, sid, ms.size(), str(c.has_rally), t1, t2])
	get_tree().quit()
