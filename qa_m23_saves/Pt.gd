extends "res://qa_m23_saves/Spot.gd"
func _run() -> void:
	for i in range(10): await get_tree().physics_frame
	_map(-128, -106, -36, -16)
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if is_instance_valid(b) and Vector2(b.global_position.x + 118, b.global_position.z + 26).length() < 16: print("РЯДОМ ", (b as Building).building_id, " ф", (b as Building).faction, " ", b.global_position)
	get_tree().quit()
