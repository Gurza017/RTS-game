extends Node
## ЗОНД (вердиктов нет): куда встаёт заказ относительно флажка точки сбора.
## Рабочий из крепости и лучники/копейщики из своих построек; флажок — слева-
## снизу и прямо снизу от ворот. Печатает: точка сбора, центр отряда (медиана),
## габарит, смещение центра от флажка, положение маркера.
var main: Node

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _bld(path: String, at: Vector3) -> Building:
	var b: Building = load(path).new()
	b.faction = Constants.FACTION_PLAYER
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	return b

func _case(tag: String, b: Building, kind: String, flag: Vector3, k: int) -> void:
	b.set_rally_point(flag)
	b.set_selected(true)
	await pframes(2)
	var before: Array = get_tree().get_nodes_in_group("player_units").duplicate()
	for _i in range(k):
		b.queue_unit(kind, {}, 0.01)
	for j in b.production_queue:
		(j as Dictionary)["time"] = 0.01
	for _f in range(60 * 25):
		await get_tree().physics_frame
	var groups: Dictionary = {}
	for n in get_tree().get_nodes_in_group("player_units"):
		if n in before or not is_instance_valid(n):
			continue
		var sid: int = (n as Unit).squad_id
		if not groups.has(sid):
			groups[sid] = []
		(groups[sid] as Array).append(n)
	var mk = b.get("_rally_marker")
	var mp: Vector3 = (mk as Node3D).global_position if mk != null and is_instance_valid(mk) else Vector3.INF
	print("%s: флажок (%.1f, %.1f), маркер (%.1f, %.1f), ворота (%.1f, %.1f), постройка (%.1f, %.1f)" % [tag, flag.x, flag.z, mp.x, mp.z,
		b._gate_position().x, b._gate_position().z, b.global_position.x, b.global_position.z])
	for sid in groups:
		var men: Array = groups[sid]
		var xs: Array = []
		var zs: Array = []
		var moving := 0
		for m in men:
			xs.append((m as Unit).global_position.x)
			zs.append((m as Unit).global_position.z)
			if (m as Unit).state == Unit.State.MOVING:
				moving += 1
		xs.sort(); zs.sort()
		var cx: float = xs[xs.size() / 2]
		var cz: float = zs[zs.size() / 2]
		print("   отряд %d (%d): центр (%.1f, %.1f), X %.1f…%.1f, Z %.1f…%.1f; от флажка dx %.1f dz %.1f; идут %d" % [sid, men.size(),
			cx, cz, xs[0], xs[-1], zs[0], zs[-1], cx - flag.x, cz - flag.z, moving])

func _ready() -> void:
	get_tree().create_timer(500.0).timeout.connect(func():
		print("СТОРОЖ"); get_tree().quit(1))
	call_deferred("_run")

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for nm in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager"]:
		var nd = main.get(nm)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.add_resource(Constants.FACTION_PLAYER, int(t), 1000000.0)
	var ford: Vector3 = main.ford_point()
	var base := Vector3(ford.x - 90.0, 0, ford.z + 40.0)
	main._clear_trees(base, 60.0)
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Node3D).global_position.distance_to(base) < 60.0:
			u.queue_free()
	await pframes(5)
	var castle: Building = _bld("res://scripts/Castle.gd", base)
	var arch: Building = _bld("res://scripts/Barracks.gd", base + Vector3(30, 0, 0))
	arch.building_id = "archery"
	await pframes(10)
	await _case("крепость/рабочий, флажок слева-снизу", castle, "worker", castle.global_position + Vector3(-14, 0, 9), 1)
	await _case("крепость/рабочий ×3, тот же флажок", castle, "worker", castle.global_position + Vector3(-14, 0, 9), 3)
	await _case("бараки/копейщики, флажок снизу 14 м", arch, "spearman", arch.global_position + Vector3(0, 0, 14), 1)
	await _case("бараки/копейщики, второй заказ туда же", arch, "spearman", arch.global_position + Vector3(0, 0, 14), 1)
	await _case("бараки/копейщики, флажок справа-снизу", arch, "spearman", arch.global_position + Vector3(16, 0, 10), 1)
	get_tree().quit(0)
