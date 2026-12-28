extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026: рабочий строит колья и ежи; свои проходят, чужих ранит, коннице сбивает разгон.
## A/B: knob=field_works:0 — кнопок нет.
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_05_field_works"

func _cases() -> void:
	var on: bool = _Opt.field_works
	verdict("A1 колья и ежи в панели рабочего", GameManager.worker_buildings().has("stakes") == on and GameManager.worker_buildings().has("hedgehog") == on, "")
	if not on: return
	var p: Vector3 = flat_spot(50.0, 30.0)
	main._clear_trees(p + Vector3(25, 0, 15), 30.0)
	var w: Unit = _unit("worker", P, p + Vector3(6, 0, 15))
	_select([w])
	await pf(4)
	var btn = hud_node("Build_stakes")
	var btn2 = hud_node("Build_hedgehog")
	verdict("A2 кнопки на панели", btn != null and btn2 != null, "")
	var b0: float = _bank(P)
	verdict("A3а до крепости закрыты, после — открыты", GameManager.build_unlock_need("stakes") == 1, "")
	GameManager.build_unlock[P] = 1
	GameManager.try_worker_build(w, "stakes", [w])
	var laid = GameManager._lay_build(P, "stakes", "Колья", 5.0, Vector3(2.4, 1.2, 1.4), false, p + Vector3(10, 0, 15), [w], false)
	verdict("A3 ресурсы списаны", _bank(P) < b0, "%.0f" % (b0 - _bank(P)))
	var st = null
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < 25.0 and st == null:
		await gsec(0.5)
		for b in get_tree().get_nodes_in_group(Constants.building_group(P)):
			if String(b.building_id) == "stakes": st = b
	verdict("A4 рабочий построил колья", st != null, "за %.0f с" % (Unit.game_sec - t0))
	# Свои проходят, чужая конница теряет разгон и ранится
	var line: Array = []
	for i in range(5):
		var fw: Building = preload("res://scripts/ConstructionSite.gd").make_building("stakes" if i % 2 == 0 else "hedgehog")
		fw.faction = P
		main.world_add(fw)
		fw.global_position = Vector3(p.x + 30.0, GameManager.get_terrain_height(p.x + 30.0, p.z + 10.0 + i * 1.6), p.z + 10.0 + i * 1.6)
		line.append(fw)
	var own: int = _squad("warrior", P, p + Vector3(26, 0, 12), 6, 3)
	await frames(5)
	_select(_members(own)); main.selection_manager.order_at_world(p + Vector3(36, 0, 13), false)
	await gsec(7.0)
	var passed := _members(own).filter(func(u): return u.global_position.x > p.x + 31.5).size()
	var hp_own := _members(own).all(func(u): return u.current_health >= u.max_health - 0.1)
	verdict("B1 свои проходят насквозь невредимы", passed >= 5 and hp_own, "прошли %d из 6" % passed)
	for u in _members(own): u.queue_free()
	var cav: int = _squad("horseman", E, p + Vector3(44, 0, 11), 8, 2)
	var bait: int = _squad("spearman", P, p + Vector3(20, 0, 12), 8, 2)
	for u2 in _members(bait): u2.set_tick(false)
	await frames(5)
	for u3 in _members(cav): u3.command_attack(_members(bait)[0], true)
	await gsec(6.0)
	var stops := 0
	var wear := 0.0
	for f in line:
		if is_instance_valid(f):
			stops += f.cav_stops
			wear += f.max_health - f.current_health
	verdict("B2 конница остановлена кольями", stops >= 4, "остановок %d" % stops)
	var hurt := 0
	for u4 in _members(cav):
		if u4.current_health < u4.max_health: hurt += 1
	verdict("B3 всадники ранены, укрепления сточены", (hurt >= 3 or _members(cav).size() < 8) and wear > 0.0, "ранено %d, живых %d, износ %.0f" % [hurt, _members(cav).size(), wear])
	var one = line[0] if is_instance_valid(line[0]) else line[1]
	one.take_damage(1e6, null)
	await frames(4)
	var ruins := get_tree().get_nodes_in_group("ruins").filter(func(r): return (r as Node3D).global_position.distance_to(Vector3(p.x + 30.0, 0, p.z + 10.0)) < 6.0).size()
	verdict("B4 после гибели пепелища нет", not is_instance_valid(one) and ruins == 0, "руин %d" % ruins)
