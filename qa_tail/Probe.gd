extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ХВОСТ ОТРЯДА» (ТЗ 28.11.2026, письмо 2, п. 2)
## ═══════════════════════════════════════════════════════════════════════════
## Скриншоты 142626 / 142706: мечники бьют копейщиков, задние стоят кучками и
## одиночками в 4-8 м за линией при свободном месте. Сцена: отряд мечников
## игрока РЫХЛЫМ строем (шаг gap) получает ПКМ по стоящему отряду копейщиков.
## Раз в 2 с печатает: живых, в бою, глубину отряда вдоль оси удара (90-й
## перцентиль и максимум от переднего бойца), оторванных (дальше 5 м от медианы),
## счётчики удержания. A/B — knob=front_band_compact:false.
##   godot --headless --path . res://qa_tail/Probe.tscn -- nowait=1 [n=30] [gap=1.6] [kind=swordsman] [sec=24]
## Вердиктов нет — измеритель.

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _args: Dictionary = {}
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _mine: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(300.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 300 с")
		get_tree().quit())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		_mine[u.get_instance_id()] = true
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	var out: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	main._clear_area_of_resources(_site, 80.0)
	for nn in get_tree().get_nodes_in_group("all_units"):
		var w := nn as Unit
		if w != null and is_instance_valid(w) and not w.is_dead():
			w.take_damage(1e12)
	await pframes(3)
	var n_men: int = int(_args.get("n", "30"))
	var gap: float = float(_args.get("gap", "1.6"))
	var kind: String = String(_args.get("kind", "swordsman"))
	var sec: float = float(_args.get("sec", "24"))
	var a: Array = _squad(kind, Constants.FACTION_PLAYER, _site, n_men, 6, gap, 1.0)
	var b: Array = _squad("spearman", Constants.FACTION_ENEMY, _site + Vector3(16.0, 0.0, 0.0), 24, 8, 0.7, -1.0)
	var men: Array = a[1]
	var foes: Array = b[1]
	for f in foes:
		(f as Unit).max_health *= 6.0
		(f as Unit).current_health = (f as Unit).max_health
	await pframes(10)
	var sm = main.selection_manager
	sm.select_units(men)
	sm.command_attack_target(foes[0]) if sm.has_method("command_attack_target") else GameManager.squad_attack_squad(int(a[0]), int(b[0]), true)
	print("ЗОНД qa_tail: %s ×%d шагом %.1f м, ручка front_band_compact=%s, удержание=%s" % [
		kind, n_men, gap, str(_Opt.front_band_compact), str(_Opt.front_band_hold)])
	var t := 0.0
	var worst_far := 0
	var sum_far := 0
	var sum_p90 := 0.0
	var wins := 0
	while t < sec:
		await pframes(120)
		t += 2.0
		var live: Array = _alive(men)
		if live.is_empty():
			break
		var xs: Array = []
		var zs: Array = []
		var atk := 0
		for u in live:
			var p: Vector3 = (u as Unit).global_position
			xs.append(p.x)
			zs.append(p.z)
			if (u as Unit).state == Unit.State.ATTACKING:
				atk += 1
		var sx: Array = xs.duplicate()
		sx.sort()
		var szz: Array = zs.duplicate()
		szz.sort()
		var mx: float = sx[sx.size() / 2]
		var mz: float = szz[szz.size() / 2]
		var front: float = sx[sx.size() - 1]
		var p10: float = sx[int(float(sx.size()) * 0.1)]
		var far := 0
		for i in range(xs.size()):
			if Vector2(float(xs[i]) - mx, float(zs[i]) - mz).length() > 5.0:
				far += 1
		var in_reach := 0
		for u2 in live:
			var uu := u2 as Unit
			if uu.attack_target != null and is_instance_valid(uu.attack_target):
				var d: float = uu.global_position.distance_to((uu.attack_target as Node3D).global_position)
				if d <= uu.attack_range + 0.6:
					in_reach += 1
		print("  t=%4.1f живых %d, в бою %d, достают %d; глубина: 90%% бойцов в %.1f м от переднего, самый дальний %.1f м; оторваны (>5 м от медианы) %d; удержаний %d, подтянуто правилом %d" % [
			t, live.size(), atk, in_reach, front - p10, front - float(sx[0]), far, Unit.fb_holds, Unit.fb_compacts])
		if t >= sec - 0.1 or (_args.has("dbg") and t >= 14.0 and far >= 3):
			for u3 in live:
				var w3 := u3 as Unit
				var p3: Vector3 = w3.global_position
				if front - p3.x < 6.0:
					continue
				var bd: int = GameManager.front_bands_snap[w3._soa] if w3._soa >= 0 and w3._soa < GameManager.front_bands_snap.size() else -9
				var dp: float = GameManager.front_depth_snap[w3._soa] if w3._soa >= 0 and w3._soa < GameManager.front_depth_snap.size() else -9.0
				var td: float = -1.0
				if w3.attack_target != null and is_instance_valid(w3.attack_target):
					td = p3.distance_to((w3.attack_target as Node3D).global_position)
				print("    отставший: до переднего %.1f м, состояние %d, цель в %.1f м, пояс %d, глубина ленты %.1f, автопилот %s, замок %s, приказ %s, упор %s, тег %s" % [
					front - p3.x, w3.state, td, bd, dp, str(w3._auto_pilot), str(w3.target_lock), str(w3.player_order_active()),
					str(w3._enemy_contact), str(w3.get("_pa_tag"))])
		if t >= 8.0:
			wins += 1
			sum_far += far
			sum_p90 += front - p10
			worst_far = maxi(worst_far, far)
	print("ИТОГ qa_tail (с 8-й секунды): оторванных в среднем %.1f (пик %d), глубина 90 %% бойцов в среднем %.1f м" % [
		float(sum_far) / float(maxi(wins, 1)), worst_far, sum_p90 / float(maxi(wins, 1))])
	get_tree().quit()
