extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: РЫВКИ КАДРА ПО СТОРОЖУ .exe 22.11.2026 (измеритель, вердиктов нет)
## ═══════════════════════════════════════════════════════════════════════════
## Меряет цену разовых событий, которые сторож [ТЯЖЁЛЫЙ КАДР] ловил в партии:
##  L — поход пня (ld_sorties): одним кадром против очереди lair_sortie_slice;
##  R — стартовый резерв орды (go_prune): весь сразу против отряда за такт;
##  B — рисунок штандарта (elite_texture): get_pixel-обводка против маски;
##  T — лучники на крыше (bld_roof): кадр листа на каждого против общего;
##  P — рисунки баллисты и ленты Свинобосса (то, что ушло в прогрев).
## T и P имеют смысл только в окне (в headless нет текстур):
##   <godot> --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_spikes1122/Probe.tscn -- bg=1
const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _BA := preload("res://scripts/BannerArt.gd")
const _Roof := preload("res://scripts/RoofGarrison.gd")
const G := Constants.FACTION_GOBLIN

var main = null

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 600 с")
		get_tree().quit())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _ms(us: int) -> String:
	return "%.1f" % (float(us) / 1000.0)

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	await _block_l()
	await _block_r()
	_block_b()
	_block_t()
	_block_p()
	print("ЗОНД qa_spikes1122: готово")
	get_tree().quit()

func _kill_goblins() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var wu := n as Unit
		if wu != null and wu.faction == G and not wu.is_dead():
			wu.take_damage(1e12)
	await pframes(6)

## ── L. Поход пня ────────────────────────────────────────────────────────────
func _block_l() -> void:
	var dir: Node = main.lair_director
	var near: Node = GameManager.lair_for(Constants.FACTION_PLAYER)
	if dir == null or near == null:
		print("L: нет пня/директора")
		return
	await _kill_goblins()
	for rnd in range(3):
		# Одним кадром
		dir.patch_trolls.clear()
		dir.patch_gnoll_squads.clear()
		var t0: int = Time.get_ticks_usec()
		var r: Array = dir.launch_sortie(near, false)
		var sync_us: int = Time.get_ticks_usec() - t0
		await _kill_goblins()
		# Очередью
		dir.patch_trolls.clear()
		dir.patch_gnoll_squads.clear()
		var d0: int = int(main.horde_spawn_deferred)
		t0 = Time.get_ticks_usec()
		var r2: Array = dir.launch_sortie(near, true)
		var launch_us: int = Time.get_ticks_usec() - t0
		var worst := 0
		var frames := 0
		for _f in range(600):
			if (dir._spawn_q as Array).is_empty() and (dir._gnoll_fix as Dictionary).is_empty():
				break
			var t1: int = Time.get_ticks_usec()
			dir._drain_spawn()
			worst = maxi(worst, Time.get_ticks_usec() - t1)
			frames += 1
			await get_tree().physics_frame
		var gn_ok := true
		for sid in dir.patch_gnoll_squads:
			var sq: Variant = GameManager.squads.get(int(sid))
			if sq == null:
				continue
			for m in (sq as Dictionary)["members"]:
				if is_instance_valid(m) and not (m as Unit).is_dead():
					gn_ok = gn_ok and m.get("lair") == null and Vector3(m.get("home_pos")).is_finite()
		print("L раунд %d: одним кадром %s мс (%s); очередью — вызов %s мс, худший кадр очереди пня %s мс за %d кадров, хвостов гноллов очередью Main %d (бюджет horde_spawn_ms %.1f), дом у всех: %s (%s)" % [
			rnd, _ms(sync_us), str(r), _ms(launch_us), _ms(worst), frames,
			int(main.horde_spawn_deferred) - d0, _Opt.horde_spawn_ms, str(gn_ok), str(r2)])
		await _kill_goblins()

## ── R. Стартовый резерв орды ─────────────────────────────────────────────────
func _block_r() -> void:
	var ga: Node = main.goblin_ai
	if ga == null:
		print("R: нет вожака")
		return
	await _kill_goblins()
	for rnd in range(2):
		for lim in [1, -1]:
			ga._prune()
			ga.muster.clear()
			ga._muster_slot.clear()
			ga.field_units = 0
			ga._reserve_i = 0
			ga._reserve_done = false
			ga.reserve_spawned = 0
			var worst := 0
			var calls := 0
			while not bool(ga._reserve_done) and calls < 20:
				var t0: int = Time.get_ticks_usec()
				ga._spawn_start_reserve(lim)
				worst = maxi(worst, Time.get_ticks_usec() - t0)
				calls += 1
				await pframes(2)
			print("R раунд %d, limit=%d: худший вызов %s мс, вызовов %d, отрядов %d" % [
				rnd, lim, _ms(worst), calls, int(ga.reserve_spawned)])
			await pframes(120)
			await _kill_goblins()

## ── B. Штандарт ─────────────────────────────────────────────────────────────
func _block_b() -> void:
	for fast in [false, true, false, true]:
		_Opt.banner_outline_fast = fast
		_BA.clear_cache()
		var t0: int = Time.get_ticks_usec()
		for v in range(0, 6):
			_BA.elite_texture(1, v, 0)
		print("B banner_outline_fast=%s: штандарт %s мс за штуку" % [str(fast), _ms((Time.get_ticks_usec() - t0) / 6)])
	_Opt.banner_outline_fast = true

## ── T. Лучники на крыше ─────────────────────────────────────────────────────
func _block_t() -> void:
	var castle: Node = null
	var nb := 0
	for b in get_tree().get_nodes_in_group("all_buildings"):
		nb += 1
		if b.get("_roof") != null and int(b.get("faction")) != G:
			castle = b
			break
	if castle == null:
		print("T: нет постройки с крышей (построек %d)" % nb)
		return
	var roof = castle.get("_roof")
	for cached in [false, true, false, true]:
		_Opt.roof_sprite_cache = cached
		_Roof._frame_cache.clear()
		var made: Array = []
		var t0: int = Time.get_ticks_usec()
		for i in range(30):
			var mi = roof._build_sprite(i % maxi(int(roof.cap), 1))
			if mi != null:
				made.append(mi)
		var us: int = Time.get_ticks_usec() - t0
		for mi in made:
			(mi as Node).get_parent().remove_child(mi)
			(mi as Node).queue_free()
		print("T roof_sprite_cache=%s: 30 часовых %s мс (собрано %d)" % [str(cached), _ms(us), made.size()])
	_Opt.roof_sprite_cache = true

## ── P. Что ушло в прогрев ───────────────────────────────────────────────────
func _block_p() -> void:
	var bs = load("res://scripts/Ballista.gd")
	(bs._tex_cache as Array).clear()
	var t0: int = Time.get_ticks_usec()
	bs.prewarm()
	print("P рисунки баллисты (32 кадра): %s мс" % _ms(Time.get_ticks_usec() - t0))
	var pb = load("res://scripts/entities/bosses/PigBoss.gd")
	pb._boss_frames = null
	pb._boss_frames_tried = false
	t0 = Time.get_ticks_usec()
	var f = pb._armored_frames()
	print("P ленты Свинобосса: %s мс (собраны: %s)" % [_ms(Time.get_ticks_usec() - t0), str(f != null)])
