extends "res://qa_volley/Test.gd"

## ЗОНД (вердиктов нет): темп огня отряда в режиме залпа — полная дальность и
## частичная (цель достают 2 колонки из 5). A/B: `-- knob=volley_patience:0`.
## Печатает выстрелы за 40 с, долю от «по готовности» (достающие × время / кд),
## пик пачки за кадр и счётчики терпения/редкого строя

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(5)
	GameManager.world_bounds_enabled = false
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await frames(3)
	await _a_access()
	await _case("ПОЛНАЯ ДАЛЬНОСТЬ", Vector3(0.0, 0.0, -460.0), 9.0, 20)
	await _case("ЧАСТИЧНАЯ ДАЛЬНОСТЬ", Vector3(0.0, 0.0, -560.0), -1.0, 20)
	await _case("РЕДКИЙ СТРОЙ (6)", Vector3(0.0, 0.0, -660.0), 9.0, 6)
	print("\n=== QA_VOLLEY TEMPO DONE ===")
	get_tree().quit(0)

func _case(title: String, at: Vector3, gap: float, n: int) -> void:
	print("\n═════ %s ═════" % title)
	var nid: String = String(_node().get("id", ""))
	var f: int = Constants.FACTION_PLAYER
	var sid: int = await _make_squad("archer", f, n, at)
	var men: Array = _members(sid)
	var a0: Unit = men[0]
	var rng: float = a0.attack_range
	var cd: float = a0._effective_cooldown()
	var cols: int = maxi(int(ceil(sqrt(float(n)))), 1)
	# gap < 0 — цель ставится так, чтобы её доставали две ближние колонки
	var fx: float = at.x + float(cols - 1) * 0.7 + (gap if gap > 0.0 else rng - 1.0)
	var foe: int = await _make_squad("spearman", Constants.FACTION_ENEMY, 4, Vector3(fx, 0.0, at.z))
	for m in _members(foe):
		var e: Unit = m
		e.set_tick(false)
		e.max_health = 1000000.0
		e.current_health = 1000000.0
		e.global_position = Vector3(fx, 0.0, e.global_position.z)
		e.sync_row()
	ResourceManager.add_resource(f, Constants.RESOURCE_GOLD, 99999.0)
	GameManager.squad_buy_ability(sid, nid)
	GameManager.squad_set_ability(sid, nid, true)
	# Частичная дальность: авто-агро так далеко не смотрит — цель выдаётся тем,
	# кто достаёт, приказом без принуждения (стрелок не преследует)
	if gap < 0.0:
		var foes: Array = _members(foe)
		var k := 0
		for m in men:
			var a: Unit = m
			if a.global_position.x >= fx - rng + 0.2:
				a.command_attack(foes[k % foes.size()], false)
				k += 1
	await frames(240)                 # разогрев: цели взяты, первый залп ушёл
	var able := 0
	for m in men:
		var u: Unit = m
		if u.global_position.distance_to(Vector3(fx, 0.0, u.global_position.z)) <= rng + 0.3:
			able += 1
	var p0: int = Archer.patience_shots
	var f0: int = Archer.free_shots
	var s0: int = GameManager.arrows_fired
	var prev: int = s0
	var peak := 0
	var busy := 0
	var frames_n := 2400
	for _i in range(frames_n):
		await get_tree().physics_frame
		var now: int = GameManager.arrows_fired
		if now > prev:
			busy += 1
			peak = maxi(peak, now - prev)
		prev = now
	var shots: int = GameManager.arrows_fired - s0
	var sec: float = float(frames_n) / 60.0
	var ideal: float = float(able) * sec / maxf(cd, 0.1)
	print("  стрелков %d, достают ~%d, дальность %.1f, перезарядка %.2f с" % [n, able, rng, cd])
	print("  выстрелов за %.0f с: %d (по готовности было бы ~%.0f) — темп %.2f" % [sec, shots, ideal, float(shots) / maxf(ideal, 1.0)])
	print("  пик пачки за кадр: %d; кадров со стрельбой: %d из %d" % [peak, busy, frames_n])
	print("  по терпению: %d, редким строем: %d" % [Archer.patience_shots - p0, Archer.free_shots - f0])
	_kill_squad(sid)
	_kill_squad(foe)
	await frames(10)
