extends Node
## Карта местности база → пень (вспомогательный зонд): ASCII по 4 м
func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(10):
		await get_tree().process_frame
	var b: Vector3 = main.PLAYER_BASE_ANCHOR
	var l: Vector3 = main.troll_lair_center()
	print("БАЗА ", b, " ПЕНЬ ", l, " ПНИ ", GameManager.lair_spots, " зерно ", main.world_seed)
	var x0: float = minf(b.x, l.x) - 60.0
	var x1: float = maxf(b.x, l.x) + 60.0
	var z0: float = minf(b.z, l.z) - 60.0
	var z1: float = maxf(b.z, l.z) + 60.0
	print("x %.0f..%.0f  z %.0f..%.0f, шаг 4 м; # лес/непроходимо, ~ вода, B база, L пень" % [x0, x1, z0, z1])
	var z := z0
	while z <= z1:
		var row := ""
		var x := x0
		while x <= x1:
			var ch := "."
			if Vector2(x - b.x, z - b.z).length() < 3.0: ch = "B"
			elif Vector2(x - l.x, z - l.z).length() < 3.0: ch = "L"
			elif main.is_water(x, z): ch = "~"
			elif not GameManager.is_passable(x, z): ch = "#"
			row += ch
			x += 4.0
		print("%5.0f %s" % [z, row])
		z += 4.0
	get_tree().quit()
