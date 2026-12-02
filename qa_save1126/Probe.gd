extends Node
## ЗОНД СЕЙВА ПАРТИИ .exe 25.11.2026: поднимает слепок (-- save=<путь>),
## печатает срез мира сразу после загрузки и после minutes=N игровых минут:
## склад, постройки, недострои, очереди, отряды, бойцы по состояниям,
## перемирие/фазы, выделение, бойцы в непроходимом, пустые и висячие отряды,
## бездельники-рабочие. Вердиктов нет — только срез. Запуск:
##   godot --headless --path . res://qa_save1126/Probe.tscn -- save=<путь> minutes=3 [speed=2]

const ST := ["IDLE", "MOVING", "ATTACKING", "GATHERING", "RETURNING", "DEAD", "BUILDING"]
var SAVE := ""
var MINUTES := 3.0
var SPEED := 2
var main = null

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("save="): SAVE = s.substr(5)
		elif s.begins_with("minutes="): MINUTES = float(s.substr(8))
		elif s.begins_with("speed="): SPEED = maxi(int(s.substr(6)), 1)
	get_tree().create_timer(1500.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился"); get_tree().quit())
	call_deferred("_run")

func _read_save(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _run() -> void:
	var st: Dictionary = _read_save(SAVE)
	print("  слепок %s: ключей %d, мета %s" % [SAVE, st.size(), str(st.get("meta", {}))])
	print("  в файле: бойцов %d, отрядов %d, построек %d, недостроев %d" % [
		(st.get("units", {}) as Dictionary).get("kind", []).size() if st.get("units") is Dictionary else -1,
		(st.get("squads", []) as Array).size() if st.get("squads") is Array else -1,
		(st.get("buildings", []) as Array).size() if st.get("buildings") is Array else -1,
		(st.get("sites", []) as Array).size() if st.get("sites") is Array else -1])
	_save_workers(st)
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	if main.autosave != null:
		main.autosave.suspended = true     # не перезаписывать автосейв владельца
	for _i in range(10):
		await get_tree().process_frame
	for _i in range(10):
		await get_tree().physics_frame
	_dump("ПОСЛЕ ЗАГРУЗКИ")
	Engine.time_scale = SPEED
	Engine.max_physics_steps_per_frame = 8 * SPEED
	var t_end: float = Unit.game_sec + MINUTES * 60.0
	var next_dump: float = Unit.game_sec + 60.0
	while Unit.game_sec < t_end:
		await get_tree().physics_frame
		_watch_idle()
		if Unit.game_sec >= next_dump:
			next_dump += 60.0
			_dump("t=%.0f" % Unit.game_sec)
	Engine.time_scale = 1.0
	_dump("КОНЕЦ")
	_idle_detail()
	print("\n═════ ИТОГ qa_save1126/Probe: провалов: 0 ═════")
	get_tree().quit()

func _dump(tag: String) -> void:
	print("\n══ СРЕЗ %s (game_sec %.1f, часы партии %.0f) ══" % [tag, Unit.game_sec, float(main.game_clock())])
	for f in range(Constants.FACTION_COUNT):
		var row: Array = []
		for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
			row.append(int(ResourceManager.get_amount(f, int(t))))
		print("  склад ф%d: дерево/золото/камень/еда %s" % [f, str(row)])
	print("  перемирие: включено %s, осталось %.0f с, война орде объявлена %s; фаза орды %s; часы ИИ %.0f" % [
		GameManager.truce_enabled(), GameManager.truce_left(), GameManager.goblin_war_declared,
		str(main.goblin_ai.get("phase")) if main.goblin_ai != null else "-",
		float(main.enemy_ai.get("clock")) if main.enemy_ai != null else -1.0])
	if main.goblin_ai != null:
		print("  орда: охрана рудников %d отр., площадка сбора %d, домой идут %d" % [
			(main.goblin_ai.guards as Dictionary).size(), (main.goblin_ai._muster_slot as Dictionary).size(),
			(main.goblin_ai._homing as Dictionary).size()])
	# Постройки и очереди
	for f in range(Constants.FACTION_COUNT):
		var kinds: Dictionary = {}
		var q := 0
		var dead_in_group := 0
		var in_bld_ok := 0
		for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
			if not is_instance_valid(b):
				continue
			var bb := b as Building
			if bb == null:
				continue
			if bb.is_dead():
				dead_in_group += 1
			var k: String = String(bb.get_script().resource_path.get_file().get_basename())
			kinds[k] = int(kinds.get(k, 0)) + 1
			q += bb.production_queue.size()
		print("  постройки ф%d: %s; в очередях найма %d; мёртвых в группе %d" % [f, str(kinds), q, dead_in_group])
	# Отряды
	var empty_sq := 0
	var sq_by_f: Dictionary = {}
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var live := 0
		for m in sq.get("members", []):
			if is_instance_valid(m) and not (m as Unit).is_dead():
				live += 1
		if live == 0:
			empty_sq += 1
		var fk: int = int(sq.get("faction", -1))
		sq_by_f[fk] = int(sq_by_f.get(fk, 0)) + 1
	print("  отрядов по фракциям %s; пустых (без живых) %d" % [str(sq_by_f), empty_sq])
	# Бойцы
	var by_state: Dictionary = {}
	var blocked: Array = []
	var in_bld: Array = []
	var orphan_sq := 0
	var idle_workers: Dictionary = {}
	var garr := 0
	var n := 0
	var all_u: Array = []
	for f in range(Constants.FACTION_COUNT):
		all_u.append_array(get_tree().get_nodes_in_group(Constants.unit_group(f)))
	for u in all_u:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var uu := u as Unit
		if uu.is_dead():
			continue
		n += 1
		if uu.garrisoned or not uu.visible:
			garr += 1
			continue
		var key := "ф%d %s" % [uu.faction, ST[int(uu.state)] if int(uu.state) < ST.size() else str(uu.state)]
		by_state[key] = int(by_state.get(key, 0)) + 1
		var p := uu.global_position
		if not GameManager.is_passable(p.x, p.z):
			blocked.append("%s ф%d %s (%.1f, %.1f) отр %d" % [uu.unit_type if "unit_type" in uu else uu.name, uu.faction, ST[int(uu.state)], p.x, p.z, uu.squad_id])
		if GameManager.in_building(p.x, p.z):
			in_bld.append("%s ф%d (%.1f, %.1f)" % [uu.name, uu.faction, p.x, p.z])
		if uu.squad_id > 0 and not GameManager.squads.has(uu.squad_id):
			orphan_sq += 1
		if uu is Worker and not (uu as Worker).has_job():
			idle_workers[uu.faction] = int(idle_workers.get(uu.faction, 0)) + 1
	print("  живых %d (в укрытии/невидимых %d); по состояниям %s" % [n, garr, str(by_state)])
	print("  висячих номеров отряда %d; рабочих без дела по фракциям %s" % [orphan_sq, str(idle_workers)])
	print("  в непроходимом %d: %s" % [blocked.size(), str(blocked.slice(0, 12))])
	print("  в фундаменте %d: %s" % [in_bld.size(), str(in_bld.slice(0, 8))])
	var sm = main.selection_manager
	if sm != null:
		print("  выделено %d" % (sm.selected_units as Array).size())

## Рабочие в САМОМ файле: (сторона, состояние, дело) — сравнить с живыми после загрузки
func _save_workers(st: Dictionary) -> void:
	var us: Variant = st.get("units")
	if not (us is Dictionary):
		return
	var u: Dictionary = us
	var types: Array = u.get("types", [])
	var col_t: PackedInt32Array = u.get("type", PackedInt32Array())
	var col_f: PackedInt32Array = u.get("faction", PackedInt32Array())
	var col_s: PackedInt32Array = u.get("state", PackedInt32Array())
	var col_j: PackedInt32Array = u.get("job", PackedInt32Array())
	print("  ключи units: %s; бойцов %d" % [str(u.keys()), col_t.size()])
	var agg: Dictionary = {}
	for i in range(col_t.size()):
		if col_t[i] >= types.size() or String(types[col_t[i]]) != "worker":
			continue
		var k := "ф%d %s дело %d" % [col_f[i] if i < col_f.size() else -1,
			ST[col_s[i]] if i < col_s.size() and col_s[i] < ST.size() else "?", col_j[i] if i < col_j.size() else -9]
		agg[k] = int(agg.get(k, 0)) + 1
	print("  рабочие в файле: %s" % str(agg))

func _idle_detail() -> void:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if u is Worker and is_instance_valid(u) and not (u as Unit).is_dead() and not (u as Worker).has_job():
			var w := u as Worker
			var dp := 1.0e9
			for pn in get_tree().get_nodes_in_group("sheep_pens"):
				if is_instance_valid(pn):
					dp = minf(dp, (pn as Node3D).global_position.distance_to(w.global_position))
			var dr := 1.0e9
			var rt := ""
			for rn in get_tree().get_nodes_in_group("resource_nodes"):
				if is_instance_valid(rn) and (rn as ResourceNode).is_gatherable():
					var dd: float = (rn as Node3D).global_position.distance_to(w.global_position)
					if dd < dr:
						dr = dd
						rt = str(rn.get("resource_type"))
			out.append("(%.0f,%.0f) груз %.0f загон %.0f м жила %.0f м (%s)" % [w.global_position.x, w.global_position.z, w.carrying_amount, dp, dr, rt])
	print("  бездельники игрока: %s" % str(out.slice(0, 40)))

var _wprev: Dictionary = {}     # id → [state, gather_target, build_target, pos]
var _idle_events := 0
func _watch_idle() -> void:
	for u in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if not (u is Worker) or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var w := u as Worker
		var id: int = w.get_instance_id()
		var pv: Variant = _wprev.get(id)
		var cur: Array = [int(w.state), w.gather_target, w.build_target, w.global_position]
		_wprev[id] = cur
		if pv == null or int(w.state) != Unit.State.IDLE or int((pv as Array)[0]) == Unit.State.IDLE:
			continue
		_idle_events += 1
		if _idle_events > 40:
			continue
		var gt: Variant = (pv as Array)[1]
		var gdesc := "нет"
		if gt != null and is_instance_valid(gt):
			var g := gt as ResourceNode
			var gp: Vector3 = g.global_position
			gdesc = "%s тип %s годна %s до неё %.1f м проход %s лес %s" % [g.name, str(g.get("resource_type")), g.is_gatherable(),
				gp.distance_to(w.global_position), GameManager.is_passable(gp.x, gp.z), str(GameManager.call("forest_at", gp.x, gp.z)) if GameManager.has_method("forest_at") else "?"]
		elif gt != null:
			gdesc = "освобождена"
		print("  [IDLE] t=%.1f рабочий %d у (%.1f, %.1f) было %s → IDLE; жила: %s; груз %.0f; отход %s" % [
			Unit.game_sec, id, w.global_position.x, w.global_position.z, ST[int((pv as Array)[0])], gdesc,
			w.carrying_amount, w.retreating])
