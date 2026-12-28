extends Node
## СНИМОК КАРТЫ ГЕНЕРАТОРА В ФАЙЛ (ТЗ 22.12.2026): maps/Main.ttsmap
## Зерно и масштаб — из сейва владельца (слот 7, «test»); мир поднимается новой
## партией на том же зерне и переписывается в клетки и объекты своей карты.
##   <godot> --headless --path . res://qa_m21_maps/Capture.tscn -- slot=7
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _CMap := preload("res://scripts/map/CustomMap.gd")
var main = null

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0, true, false, true).timeout.connect(func():
		print("СТОРОЖ"); get_tree().quit(2))

func _run() -> void:
	var slot := 7
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("slot="): slot = int(String(a).substr(5))
	_Save.SAVE_DIR = "user://"
	var st: Dictionary = _Save.load_state(slot)
	var meta: Dictionary = st.get("meta", {})
	print("СЕЙВ: имя «%s», зерно %s, масштаб %s, своя карта %s" % [meta.get("name", ""), meta.get("world_seed", 0), meta.get("map_scale", 1.0), meta.has("custom_map")])
	var seed_v: int = int(meta.get("world_seed", 0))
	var scale_v: float = float(meta.get("map_scale", 1.0))
	if seed_v == 0 or meta.has("custom_map"):
		print("зерна нет — выход"); get_tree().quit(1); return
	main = load("res://scenes/Main.tscn").instantiate()
	main.world_seed = seed_v
	preload("res://scripts/perf_config.gd").coop_map_scale = scale_v
	get_tree().root.add_child(main)
	for i in range(8):
		await get_tree().physics_frame
	var m: Dictionary = _CMap.new_map(float(main.MAP_HALF_X), float(main.MAP_HALF_Z), "Main")
	m["gen_seed"] = seed_v
	m["gen_scale"] = scale_v
	_cells(m)
	_objects(m)
	DirAccess.make_dir_recursive_absolute("res://maps")
	var f := FileAccess.open("res://maps/Main.ttsmap", FileAccess.WRITE)
	f.store_string(_CMap.to_json(m))
	f.close()
	var cnt: Dictionary = {}
	for o in m["objects"]:
		cnt[o["t"]] = int(cnt.get(o["t"], 0)) + 1
	print("ЗАПИСАНО %d×%d м: %s" % [int(m["half_x"] * 2), int(m["half_z"] * 2), str(cnt)])
	get_tree().quit()

func _cells(m: Dictionary) -> void:
	var w: PackedByteArray = m["water"]
	var g: PackedByteArray = m["ground"]
	var cols: int = m["cols"]
	for r in range(int(m["rows"])):
		for c in range(cols):
			var x: float = -float(m["half_x"]) + (float(c) + 0.5) * 2.0
			var z: float = -float(m["half_z"]) + (float(r) + 0.5) * 2.0
			var i: int = r * cols + c
			var d: float = main.river_depth(x, z)
			if main.in_ford_walk(z):
				if d > main.FORD_DEPTH * 0.4: w[i] = _CMap.W_FORD
			elif absf(x - main.river_x(z)) < main.RIVER_HALF_W + main.RIVER_BANK * 0.5:
				w[i] = _CMap.W_DEEP
			if w[i] == 0 and main.ford_sand(x, z): g[i] = _CMap.G_SAND
			elif w[i] == 0 and main.grass_shade(x, z) == 2: g[i] = _CMap.G_DARK
	m["water"] = w
	m["ground"] = g

func _r(v: float) -> float:
	return snappedf(v, 0.01)

func _objects(m: Dictionary) -> void:
	var o: Array = m["objects"]
	var anchors: Array = [main.PLAYER_BASE_ANCHOR, main.ENEMY_BASE_ANCHOR, main.SIDE3_BASE_ANCHOR, main.SIDE4_BASE_ANCHOR]
	for s in range(4):
		o.append({"t": "start", "slot": s, "x": _r(anchors[s].x), "z": _r(anchors[s].z)})
	var camp: Vector3 = main.goblin_village_center()
	o.append({"t": "camp", "x": _r(camp.x), "z": _r(camp.z)})
	var skip: Array = [[camp, 42.0]]
	for grp in ["neutral_buildings", "goblin_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			var p: Vector3 = (b as Node3D).global_position
			if b is Mine:
				if b == GameManager.goblin_mine:
					o.append({"t": "mine", "own": 2, "guard": true, "x": _r(p.x), "z": _r(p.z)})
				else:
					o.append({"t": "mine", "own": -1, "guard": main._territory_mines.has(b), "x": _r(p.x), "z": _r(p.z)})
			elif String((b as Building).building_id) == "troll_lair":
				o.append({"t": "lair", "x": _r(p.x), "z": _r(p.z)})
				skip.append([p, 15.0])
	for cid in main.res_clusters:
		var rc: Dictionary = main.res_clusters[cid]
		var cp: Vector3 = rc["center"]
		o.append({"t": "ore", "res": "gold" if int(rc["type"]) == Constants.RESOURCE_GOLD else "stone", "x": _r(cp.x), "z": _r(cp.z)})
		skip.append([cp, float(rc["radius"]) + 3.0])
	var st: Array = [main.world_root()]
	while not st.is_empty():
		var n: Node = st.pop_back()
		for ch in n.get_children(): st.append(ch)
		if n is ResourceNode and int(n.resource_type) == Constants.RESOURCE_WOOD:
			var tp: Vector3 = (n as Node3D).global_position
			o.append({"t": "tree", "k": int(n.tree_variant), "f": int(n.forest_kind), "s": _r(float(n.tree_scale)), "x": _r(tp.x), "z": _r(tp.z)})
	# Кусты и мелочь — из общего слоя растительности по имени картинки. Возле
	# жил, лагеря и пней их сажает сама партия — здесь были бы двойники
	for s2 in GameManager.veg._slots:
		if s2 == null or s2.is_tree or s2.bucket == null: continue
		var tx: Texture2D = s2.bucket.mat.get_shader_parameter("albedo_tex")
		var path: String = tx.resource_path if tx != null else ""
		var near := false
		for sk in skip:
			if Vector2(s2.pos.x - sk[0].x, s2.pos.z - sk[0].z).length() < float(sk[1]):
				near = true
				break
		if near: continue
		var fn: String = path.get_file().get_basename()
		if fn.begins_with("Bushe"):
			o.append({"t": "bush", "k": int(fn.substr(5)), "s": _r(s2.scale / 2.9), "x": _r(s2.pos.x), "z": _r(s2.pos.z)})
		elif path.contains("/Deco/"):
			var k: int = int(fn)
			var h: float = main.DECO_SIGN_H if k == 16 or k == 17 else (main.DECO_CROW_H if k == 18 else 0.85)
			o.append({"t": "deco", "k": k, "s": _r(s2.scale / h), "x": _r(s2.pos.x), "z": _r(s2.pos.z)})
