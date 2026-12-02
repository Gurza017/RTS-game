extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД 02.12.2026: ЛУЧНИКИ ПОД [A] НА ШТУРМЕ БАЗЫ ГОБЛИНОВ (сейвы «test»/«test 2»)
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот игрока, выделяет ВСЕХ лучников игрока (или всю армию, all=1) и
## отдаёт [A] в центр базы орды тем же путём, что клик игрока
## (SelectionManager.order_at_world). Учёт молчания — qa_archer_assault/Meter
## (враг в дальности > перезарядки + 2.5 с без выстрела → снимок причины);
## враги — живые чужие бойцы И постройки орды. Раз в 5 с — состояния,
## выстрелы, ближайший враг/постройка. Измеритель, вердиктов нет.
##   <godot> --headless --path . res://qa_test_saves/Archers.tscn -- nowait=1 slot=6 sec=60 [all=1] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Meter := preload("res://qa_archer_assault/Meter.gd")
const _DiagT := preload("res://qa_am_archers_mass/Diag.gd")
var slot := 6
var sec := 60.0
var all := false
## near=N — перенести выделенных строем на N м от центра базы орды (со стороны игрока)
var near := 0.0
## wipe=1 — перед приказом перебить всех бойцов орды (конец партии: остались постройки)
var wipe := false
## nomine=1 — рудник и логово троллей не считать целями (их и командир [A] не берёт)
var nomine := false
## goal=1 — [A] по постройке (дом вождя) как клик игрока: марш к стене + цель группы
var goal := false
var goal_id := "goblin_chief_hut"
var is_driver := false
var _wall0 := 0

func _ready() -> void:
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		call_deferred("_run")
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s == "all=1": all = true
		elif s.begins_with("near="): near = float(s.substr(5))
		elif s == "wipe=1": wipe = true
		elif s == "nomine=1": nomine = true
		elif s == "goal=1": goal = true
		elif s.begins_with("goal="):
			goal = true
			goal_id = s.substr(5)
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_test_saves/Archers.gd").new()
	drv.set("is_driver", true)
	drv.set("sec", sec)
	drv.set("all", all)
	drv.set("near", near)
	drv.set("wipe", wipe)
	drv.set("nomine", nomine)
	drv.set("goal", goal)
	drv.set("goal_id", goal_id)
	get_tree().root.add_child.call_deferred(drv)

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _foes() -> Array:
	var out: Array = []
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for e in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
				out.append(e)
	return out

func _gob_blds() -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_GOBLIN)):
		if is_instance_valid(b) and not (b as Building).is_dead():
			out.append(b)
	return out

func _run() -> void:
	get_tree().create_timer(sec + 240.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(2))
	while GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		await get_tree().process_frame
	await pframes(30)
	var main = GameManager.main
	var blds: Array = _gob_blds()
	if blds.is_empty():
		print("ЗОНД: построек орды нет")
		get_tree().quit()
		return
	var bc := Vector3.ZERO
	for b in blds:
		bc += (b as Node3D).global_position
	bc /= float(blds.size())
	var arch: Array = []
	var men: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if not is_instance_valid(u) or (u as Unit).is_dead() or (u as Unit).garrisoned:
			continue
		var su := u as Unit
		if su.stat_id == "worker":
			continue
		if su.stat_id == "archer":
			arch.append(u)
		if all or su.stat_id == "archer":
			men.append(u)
	var ac := Vector3.ZERO
	for a in arch:
		ac += (a as Node3D).global_position
	ac /= maxf(float(arch.size()), 1.0)
	var gob_units := 0
	var gob_gar := 0
	for e in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		if is_instance_valid(e) and not (e as Unit).is_dead():
			gob_units += 1
			if (e as Unit).garrisoned:
				gob_gar += 1
	print("[старт] лучников игрока %d (центр %s), под приказом %d бойцов; построек орды %d (центр %s), до базы %.0f м; гоблинов %d (в гарнизонах %d)" % [
		arch.size(), str(ac.snapped(Vector3.ONE)), men.size(), blds.size(), str(bc.snapped(Vector3.ONE)),
		Vector2(bc.x - ac.x, bc.z - ac.z).length(), gob_units, gob_gar])
	var kinds := {}
	for b in blds:
		var k: String = String((b as Building).building_id)
		kinds[k] = int(kinds.get(k, 0)) + 1
	print("  постройки орды: %s" % str(kinds))
	if wipe:
		var killed := 0
		for e in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
			if is_instance_valid(e) and not (e as Unit).is_dead():
				(e as Unit).take_damage(1e9, null)
				killed += 1
		await pframes(30)
		print("  орда перебита: %d бойцов; построек осталось %d" % [killed, _gob_blds().size()])
	if near > 0.0:
		var mc := Vector3.ZERO
		for u in men:
			mc += (u as Node3D).global_position
		mc /= maxf(float(men.size()), 1.0)
		var dir := Vector3(mc.x - bc.x, 0.0, mc.z - bc.z).normalized()
		var dst: Vector3 = bc + dir * near
		for u in men:
			var su := u as Unit
			var off: Vector3 = (su.global_position - mc) * 0.5
			var np: Vector3 = dst + Vector3(off.x, 0.0, off.z)
			var pp: Vector2 = GameManager.nearest_passable(np.x, np.z)
			if pp.is_finite():
				np = Vector3(pp.x, 0.0, pp.y)
			np.y = GameManager.get_terrain_height(np.x, np.z)
			su.global_position = np
			su.sync_row()
		await pframes(20)
		print("  перенесены на %.0f м от центра базы (точка %s)" % [near, str(dst.snapped(Vector3.ONE))])
	var sm = main.selection_manager
	sm.selected_units = []
	for u in men:
		(u as Unit).set_selected(true)
		sm.selected_units.append(u)
	if sm.has_method("_sel_rebuild"):
		sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var ok := false
	if goal:
		var gb: Building = null
		for b1 in blds:
			if String((b1 as Building).building_id) == goal_id:
				gb = b1
		var dest_b: Vector3 = sm._am_goal_dest(gb)
		ok = sm._squad_cmd().attack_move(sm, dest_b, false) > 0
		if ok:
			sm._squad_cmd().set_group_goal(sm, gb)
		bc = gb.global_position
		print("  [A] по %s (цель группы), точка у стены %s, hp=%s" % [goal_id, str(dest_b.snapped(Vector3.ONE)), str(gb.get("health"))])
	else:
		ok = sm.order_at_world(bc, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	print("  [A] в центр базы орды: принят=%s" % str(ok))
	var meter = _Meter.new(arch)
	var hz: int = Engine.physics_ticks_per_second
	var f := 0
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < sec:
		await get_tree().physics_frame
		f += 1
		if f % (hz / 2) != 0:
			continue
		var fa: Array = _foes()
		var bl: Array = _gob_blds()
		var blt: Array = []
		for b0 in bl:
			if not (b0 is Mine) and String((b0 as Building).building_id) != "troll_lair":
				blt.append(b0)
		meter.sample(fa, blt if nomine else bl)
		if f % (hz * 5) == 0:
			var st := {}
			var tg := {}
			var am := 0
			var near_e := INF
			var near_b := INF
			var live := 0
			for a in arch:
				if a == null or not is_instance_valid(a) or (a as Unit).is_dead():
					continue
				var u := a as Unit
				live += 1
				var k: String = _DiagT.state_name(u.state)
				st[k] = int(st.get(k, 0)) + 1
				var t = u.attack_target
				var tk := "нет"
				if t != null and is_instance_valid(t):
					tk = "постройка" if t is Building else String((t as Unit).stat_id)
				tg[tk] = int(tg.get(tk, 0)) + 1
				if u.squad_id > 0 and GameManager.am_marching.has(u.squad_id):
					am += 1
			# ближайший враг и постройка к центру лучников
			var c2 := Vector3.ZERO
			var n2 := 0
			for a in arch:
				if a != null and is_instance_valid(a) and not (a as Unit).is_dead():
					c2 += (a as Node3D).global_position
					n2 += 1
			c2 /= maxf(float(n2), 1.0)
			for e in fa:
				near_e = minf(near_e, Vector2((e as Node3D).global_position.x - c2.x, (e as Node3D).global_position.z - c2.z).length())
			for b in bl:
				near_b = minf(near_b, Vector2((b as Node3D).global_position.x - c2.x, (b as Node3D).global_position.z - c2.z).length() - (b as Building).ring_radius())
			var sc = main.selection_manager._squad_cmd()
			var sids := {}
			for a2 in arch:
				if a2 != null and is_instance_valid(a2) and not (a2 as Unit).is_dead():
					sids[(a2 as Unit).squad_id] = true
			for sid in sids:
				var e2: Variant = sc._am.get(int(sid))
				var cxz: Vector2 = GameManager.squad_centre_xz(int(sid))
				var cp := Vector3(cxz.x, 0.0, cxz.y)
				var nb := INF
				var nk := ""
				for b in bl:
					var bb := b as Building
					var dd3: float = Vector2(bb.global_position.x - cp.x, bb.global_position.z - cp.z).length() - maxf(bb.build_size.x, bb.build_size.z) * 0.5
					if dd3 < nb:
						nb = dd3
						nk = "%s ruins=%s hp=%s" % [String(bb.building_id), str(bb.is_in_group("ruins")), str(bb.get("health"))]
				print("       ближайшая: %s; в списке целей командира %d из %d" % [nk, sc._enemy_buildings(Constants.FACTION_PLAYER).size(), bl.size()])
				if e2 == null:
					print("     отр %d: не в [A]; до стены от центра %.1f м" % [int(sid), nb])
					continue
				var d2: Dictionary = e2
				var lead2: Unit = sc._first_alive(GameManager.squads[int(sid)])
				var sb2 = sc._scan_building(d2, lead2, cp) if lead2 != null else null
				print("     отр %d: fighting=%s bld=%s arrived=%s до стены %.1f м скан=%s до next_scan %d мс dest %.0f м hold=%s" % [int(sid), str(d2.get("fighting")), str(d2.get("bld") != null), str(d2.get("arrived")), nb, str(sb2 != null), int(d2.get("next_scan", 0)) - Unit.game_ms(), cp.distance_to(d2.get("dest", cp)), str(d2.get("hold"))])
			print("  %3.0f с | живых %d | %s | цели %s | под [A] %d | выстрелов %d | ближ. враг %.0f м, постройка %.0f м | до базы %.0f м | молчавших %d" % [
				Unit.game_sec - t0, live, str(st), str(tg), am, meter.diag.shots_total, near_e, near_b,
				Vector2(bc.x - c2.x, bc.z - c2.z).length(), meter.silent.size()])
	meter.diag.report("ИТОГ лучники под [A] на базу орды")
	print("  молчавших стрелков %d из видевших врага %d" % [meter.silent.size(), meter.engaged_n()])
	var i := 0
	for iid in meter.silent:
		print("    молчал: %s" % String(meter.silent[iid]))
		i += 1
		if i >= 12:
			break
	get_tree().quit()
