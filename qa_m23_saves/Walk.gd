extends "res://qa_m23_saves/Spot.gd"
## Те же места, но ходом: одиночный боец идёт из точки лога в точку приказа (12 с)
func _run() -> void:
	var G = GameManager
	var mn = G.main
	for nm in ["enemy_ai", "goblin_ai", "cav_commander", "gnoll_ai", "lair_director", "assault_event", "pig_boss_cmd", "autosave"]:
		var n: Variant = mn.get(nm)
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
	for u in get_tree().get_nodes_in_group("all_units"): (u as Node).queue_free()
	for i in range(6): await get_tree().physics_frame
	var us: Array = []
	for p in PAIRS:
		var kind: String = {"troll": "troll", "gnoll": "gnoll", "spear": "spearman"}[p[0]]
		var u: Unit
		if kind == "troll":
			u = load("res://scripts/goblin/Troll.gd").new()
		elif Building.PRELOAD_SCENES.has(kind):
			u = Building.PRELOAD_SCENES[kind].instantiate()
		else:
			u = Building.PRELOAD_SCENES["spearman"].instantiate()
		u.faction = 2 if kind != "spearman" else 0
		mn.world_add(u)
		u.global_position = Vector3(p[1], G.get_terrain_height(p[1], p[2]), p[2])
		u.sync_row()
		us.append(u)
	await get_tree().physics_frame
	for i in range(PAIRS.size()):
		(us[i] as Unit).set("_patrol_t", 9999.0)
		(us[i] as Unit).command_move(G.land_target(Vector3(PAIRS[i][3], 0, PAIRS[i][4])))
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 14.0: await get_tree().physics_frame
	for i in range(PAIRS.size()):
		var u = us[i]
		if u == null or not is_instance_valid(u): continue
		var p = PAIRS[i]
		var d: float = Vector2(u.global_position.x - p[3], u.global_position.z - p[4]).length()
		print("ХОД %s (%.1f,%.1f)→(%.1f,%.1f): встал (%.1f,%.1f) h%.1f, до точки %.1f м, состояние %d%s" % [p[0], p[1], p[2], p[3], p[4], u.global_position.x, u.global_position.z, u.global_position.y, d, u.state, "  <<< НЕ ДОШЁЛ" if d > 1.5 else ""])
	get_tree().quit()
