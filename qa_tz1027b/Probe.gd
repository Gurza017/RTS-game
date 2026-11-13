extends "res://qa_tz1027b/Test.gd"
## Зонд блока C (10.11.2026): туша против башни — почему 0 взмахов.
## Запуск: <godot> --headless --path . res://qa_tz1027b/Probe.tscn -- block=C

func _c_big_vs_building(base: Vector3) -> void:
	print("\n═════ C-ЗОНД. ТУША ПРОТИВ ЗДАНИЯ ═════")
	var tw: Building = _place(load("res://scripts/Tower.gd").new(), base + Vector3(0.0, 0.0, -20.0))
	await pframes(5)
	var bg: Unit = _spawn("big_goblin", GF, base + Vector3(0.0, 0.0, -14.0))
	await pframes(5)
	print("  башня %s hp %.0f size %s dead %s | туша %s range %.2f pad %.2f tick %s" % [
		str(tw.global_position), tw.current_health, str(tw.build_size), str(tw.is_dead()),
		str(bg.global_position), bg.attack_range, bg._pad_of(tw), str(bg.tick_on)])
	bg.command_attack(tw, true)
	var t_end: float = Unit.game_sec + 25.0
	var last: float = -1.0
	while Unit.game_sec < t_end and int(bg.get("_swings")) < 3:
		await pframes(10)
		if Unit.game_sec - last >= 1.0:
			last = Unit.game_sec
			var d: float = Vector2(tw.global_position.x - bg.global_position.x,
				tw.global_position.z - bg.global_position.z).length()
			print("  t=%.1f state %d target %s dist %.2f reach %.2f swings %d bld_hits %d snooze %s box_hold %s pending %s forced %s mt %s wp %s nav %s timer %.2f hp %.0f" % [
				Unit.game_sec, bg.state, str(bg.attack_target), d, bg.reach(),
				int(bg.get("_swings")), int(bg.get("building_hits")), str(bg._atk_snooze),
				str(bg.get("_box_hold")), str(bg.get("_atk_pending")), str(bg.get("_attack_is_forced")),
				str(bg.move_target), str(bg.get("_atk_waypoint")), str(bg.get("nav_active")),
				bg._attack_timer, bg.current_health])
	print("  итог: swings %d, урон башне %.0f" % [int(bg.get("_swings")), tw.max_health - tw.current_health])
	bg.take_damage(1e12)
	tw.take_damage(1e12)
	await pframes(10)
