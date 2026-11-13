extends Node
## Зонд геометрии: где пень партии, река и границы карты (постановка Six)

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.call_deferred("thaw_lairs_now")
	for _i in range(10):
		await get_tree().process_frame
	for _i in range(6):
		await get_tree().physics_frame
	var lair = GameManager.troll_lair
	if lair == null:
		print("  пня нет")
		get_tree().quit()
		return
	var lp: Vector3 = lair.global_position
	print("  пень: (%.1f, %.1f); река x при z пня: %.1f, полуширина %.1f; карта ±%.1f × ±%.1f" % [
		lp.x, lp.z, main.river_x(lp.z), main.RIVER_HALF_W, main.MAP_HALF_X, main.MAP_HALF_Z])
	for dx in [-20, -40, -60, -80, -100, -120, -140]:
		var x: float = lp.x + float(dx)
		var row := ""
		for dz in [-100, -60, -30, 0, 30, 60, 100]:
			var z: float = lp.z + float(dz)
			row += "%s" % ("~" if GameManager.is_water(x, z) else ("#" if not GameManager.is_passable(x, z) else "."))
		print("  x=%.0f: %s" % [x, row])
	for g in ["castle", "enemy_castle"]:
		pass
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_ENEMY)):
		if b is Castle:
			print("  красная крепость: (%.1f, %.1f)" % [b.global_position.x, b.global_position.z])
	get_tree().quit()
