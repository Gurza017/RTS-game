extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ЛУЧНИКИ ПОД ATTACK-MOVE (ТЗ 16.11.2026, седьмое письмо, п. 1)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: «под [A] лучники просто идут к точке и не стреляют либо стреляют
## плохо, игнорируя врагов в досягаемости». Песочница, отряд(ы) лучников игрока,
## [A] кликом (тот же путь, что у игрока) в точку за 70 м. Сценарии `sc=`:
##   side   — чужой отряд стоит В СТОРОНЕ от маршрута, в дальности лука на траверзе;
##   front  — чужой отряд стоит НА маршруте;
##   live   — чужой отряд живой, сам идёт на лучников;
##   mixed  — лучники второй линией за двумя отрядами копейщиков, враг на маршруте;
##   far    — враг в стороне ЗА дальностью (контроль: стрелять не должны, идут).
## Каждые 0.5 с: у скольких лучников чужой В ДАЛЬНОСТИ («могут»), сколько из них
## с целью, выстрелов за окно. Итог — «темп огня от возможного»: выстрелы /
## (секунды-лучники с врагом в дальности / перезарядка).
##   godot --headless --path . res://qa_am_archers/Probe.tscn -- sc=side [squads=2] [off=13]
##   A/B: knob=имя:значение

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var sb = null
var _sc := "side"
var _squads := 2
var _off := 13.0
var _sec := 45.0
var _foe := "goblin_spearman"
var _stance := ""
var _forge: Array = []
var _pass := 0
var _fail := 0

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", d])

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("sc="): _sc = s.substr(3)
		elif s.begins_with("squads="): _squads = int(s.substr(7))
		elif s.begins_with("off="): _off = float(s.substr(4))
		elif s.begins_with("sec="): _sec = float(s.substr(4))
		elif s.begins_with("foe="): _foe = s.substr(4)
		elif s.begins_with("stance="): _stance = s.substr(7)
		elif s.begins_with("forge="): _forge = Array(s.substr(6).split(","))
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(1))
	call_deferred("_run")

func _alive(sids: Array) -> Array:
	var out: Array = []
	for sid in sids:
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				out.append(m)
	return out

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	if sb == null:
		print("НЕ ПРОШЛО: песочница не поднялась")
		get_tree().quit(1)
		return
	var c: Vector3 = sb.center
	# Кузница лучников до спавна: `forge=archer_1a,archer_2a,archer_1d`
	for nid in _forge:
		GameManager.finish_research(Constants.FACTION_PLAYER, String(nid))
	var X := Vector3(1.0, 0.0, 0.0)
	var Z := Vector3(0.0, 0.0, 1.0)
	var arch: Array = []
	var melee: Array = []
	for i in range(_squads):
		var z: float = (float(i) - float(_squads - 1) * 0.5) * 9.0
		arch.append(sb.spawn("archer", 0, c - X * 34.0 + Z * z, 0, X))
	if _sc == "mixed":
		for i in range(2):
			var z2: float = (float(i) - 0.5) * 12.0
			melee.append(sb.spawn("spearman", 0, c - X * 28.0 + Z * z2, 0, X))
	var foes: Array = []
	var fpos: Vector3 = c + Z * _off
	if _sc == "front" or _sc == "mixed":
		fpos = c + X * 6.0
	elif _sc == "live":
		fpos = c + X * 20.0
	elif _sc == "far":
		fpos = c + Z * 30.0
	elif _sc == "rear":
		# Сбоку-сзади от лучников, в дальности лука, ВНЕ сектора марша
		fpos = c - X * 38.0 + Z * _off
	elif _sc == "flank":
		# Живой враг заходит с фланга (вне сектора ±60° по ходу)
		fpos = c - X * 20.0 + Z * 35.0
	var tower: Building = null
	if _sc == "bld":
		# Чужая башня сбоку от маршрута, в дальности лука; бойцов врага нет
		tower = load("res://scripts/Tower.gd").new()
		tower.faction = Constants.FACTION_ENEMY
		main.world_add(tower)
		var tp: Vector3 = c + Z * _off
		tower.global_position = Vector3(tp.x, GameManager.get_terrain_height(tp.x, tp.z), tp.z)
		fpos = c + Z * 300.0
	if _sc == "chain":
		# Три заслона по маршруту: сбоку слева, сбоку справа, в лоб — после
		# каждого марш обязан возобновиться и огонь открыться заново
		foes.append(sb.spawn(_foe, 1, c - X * 12.0 + Z * 12.0, 0, -Z))
		foes.append(sb.spawn(_foe, 1, c + X * 8.0 - Z * 12.0, 0, Z))
		foes.append(sb.spawn(_foe, 1, c + X * 30.0, 0, -X))
	else:
		foes.append(sb.spawn(_foe, 1, fpos, 0, -X if _sc != "side" and _sc != "far" else -Z))
	if _stance != "":
		for sid0 in arch:
			GameManager.on_squad_stance(sid0, _stance)
	await pframes(20)
	if _sc == "flank":
		for f in _alive(foes):
			(f as Unit).command_attack(_alive(arch)[0], true)
	if _sc != "live" and _sc != "flank":
		for f in _alive(foes):
			(f as Unit).set_tick(false)
	var sm = main.selection_manager
	var men: Array = _alive(arch + melee)
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var dest: Vector3 = c + X * 40.0
	sm.order_at_world(dest, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	var ar0: Array = _alive(arch)
	var rng: float = (ar0[0] as Unit).attack_range
	var cd: float = (ar0[0] as Unit).attack_cooldown
	print("\n═════ лучники под [A]: сценарий %s, отрядов %d (%d чел.), дальность %.1f м, перезарядка %.2f с; враг %s × %d ═════" % [
		_sc, _squads, ar0.size(), rng, cd, _foe, _alive(foes).size()])
	var can_sum := 0.0          # секунды-лучники с врагом в дальности
	var tgt_sum := 0.0          # из них с целью удара
	var shots0 := 0
	var shot_by: Dictionary = {}
	var first_can := -1.0
	var first_shot := -1.0
	var prev_shots := shots0
	var closest_min := INF
	var foes0: int = _alive(foes).size()
	var frames_n: int = int(_sec * 60.0)
	for f in range(frames_n):
		await get_tree().physics_frame
		if f % 30 != 0:
			continue
		var t: float = float(f) / 60.0
		var aa: Array = _alive(arch)
		var fa: Array = _alive(foes)
		if aa.is_empty() or fa.is_empty():
			print("  %5.1f с: конец — лучников %d, врагов %d" % [t, aa.size(), fa.size()])
			break
		var can := 0; var with_t := 0; var mv := 0; var atk := 0; var idle := 0
		var shots := 0
		var cx := 0.0
		for a in aa:
			var u := a as Unit
			shot_by[u.get_instance_id()] = int(u.get("shots_fired"))
			var up: Vector3 = u.global_position
			cx += up.x - c.x
			var best := INF
			for e in fa:
				var ep: Vector3 = (e as Unit).global_position
				best = minf(best, Vector2(ep.x - up.x, ep.z - up.z).length())
			closest_min = minf(closest_min, best)
			if best <= rng:
				can += 1
				if u.attack_target != null and is_instance_valid(u.attack_target):
					with_t += 1
			match int(u.state):
				Unit.State.MOVING: mv += 1
				Unit.State.ATTACKING: atk += 1
				_: idle += 1
		shots = shots0
		for k in shot_by:
			shots += int(shot_by[k])
		can_sum += float(can) * 0.5
		tgt_sum += float(with_t) * 0.5
		if can > 0 and first_can < 0.0:
			first_can = t
		if shots > shots0 and first_shot < 0.0:
			first_shot = t
		if f % 120 == 0 or (can > 0 and f % 60 == 0):
			print("  %5.1f с | лучн %3d: идут %3d бой %3d покой %3d | враг в дальности у %3d, с целью %3d | выстрелов за 0.5 с %3d (Σ %4d) | x отряда %+6.1f | врагов %3d | в [A] %d" % [
				t, aa.size(), mv, atk, idle, can, with_t, shots - prev_shots, shots - shots0,
				cx / float(aa.size()), fa.size(), int(GameManager.am_marching.size())])
		prev_shots = shots
	for a in _alive(arch):
		shot_by[(a as Unit).get_instance_id()] = int((a as Unit).get("shots_fired"))
	var shots_end := shots0
	for k in shot_by:
		shots_end += int(shot_by[k])
	var fired: int = shots_end - shots0
	var ideal: float = can_sum / maxf(cd, 0.1)
	print("\n── Итог: выстрелов %d; секунд-лучников с врагом в дальности %.0f (с целью %.0f, %.0f %%); возможных выстрелов ≈ %.0f; темп от возможного %.0f %% ──" % [
		fired, can_sum, tgt_sum, 100.0 * tgt_sum / maxf(can_sum, 1.0), ideal, 100.0 * float(fired) / maxf(ideal, 1.0)])
	print("   враг впервые в дальности на %.1f с, первый выстрел на %.1f с (задержка %.1f с); ближе всего к врагу %.1f м; врагов выбито %d из %d" % [
		first_can, first_shot, first_shot - first_can if first_shot >= 0.0 and first_can >= 0.0 else -1.0,
		closest_min, foes0 - _alive(foes).size(), foes0])
	print("   счётчики: остановок стрелка под [A] %d, подмен цели %d" % [int(Unit.am_archer_stops), int(Unit.am_archer_retargets)])
	if _sc == "bld":
		var hp: float = 0.0 if tower == null or not is_instance_valid(tower) or tower.is_dead() else tower.current_health / tower.max_health
		verdict("B1 башню сбоку от маршрута обстреляли (запас ≤ 80 % или снесена)", hp <= 0.8, "запас башни %.0f %%, лучников %d" % [hp * 100.0, _alive(arch).size()])
	elif _sc == "far":
		verdict("F1 враг за дальностью — не стреляют и идут", fired == 0, "выстрелов %d" % fired)
	else:
		verdict("1 огонь открыт не позже 2.5 с после входа врага в дальность",
			first_shot >= 0.0 and first_can >= 0.0 and first_shot - first_can <= 2.5,
			"задержка %.1f с" % (first_shot - first_can))
		verdict("2 с целью ≥ 80 % секунд-лучников, у которых враг в дальности",
			tgt_sum >= can_sum * 0.8, "%.0f %%" % (100.0 * tgt_sum / maxf(can_sum, 1.0)))
		verdict("3 темп огня ≥ 60 % возможного", float(fired) >= ideal * 0.6,
			"%d из ≈ %.0f" % [fired, ideal])
		verdict("4 в рукопашную не въехали (ближе 4 м к врагу никто)", closest_min >= 4.0 or _sc == "live" or _sc == "flank",
			"минимум %.1f м" % closest_min)
	print("═════ ИТОГ qa_am_archers (%s): прошло %d, провалов: %d ═════" % [_sc, _pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit(0)
