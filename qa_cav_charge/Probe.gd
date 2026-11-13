extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: НАТИСК КОННИЦЫ В СТРОЙ ПЕХОТЫ (ТЗ 11.11.2026, «чардж кавалерии»)
## ═══════════════════════════════════════════════════════════════════════════
## 30 всадников на полном скаку врезаются в живой строй пехоты. Раз в полсекунды
## печатается: сколько всадников живо, чем заняты (покой / ход / бой), сколько
## в разгоне, сколько достают цель, сколько ударов нанесено за окно, глубина
## проникновения (мин / медиана / макс по оси удара от переднего края чужого
## строя), растяжка отряда, паникующие, живые враги и снос их строя.
## В конце — вердикты: прорыв, непрерывность боя, целостность отряда, паника.
##
## Запуск: godot --headless --path . res://qa_cav_charge/Probe.tscn
##   -- cav=horseman|goblin_rider foe=warrior|archer|spearman|goblin_spearman
##      n=30 foes=90 rows=6 sec=40 hp=1.0 (множитель запаса врага)

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _args: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(500.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 500 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_cav_charge: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## Отряд: фронт к dir_x по оси X, ряды уходят назад
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float,
		hp_mult: float = 1.0) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		if hp_mult != 1.0:
			u.max_health *= hp_mult
			u.current_health = u.max_health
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

## Чужие сцене (дикие, охрана, рабочие) — вон со всей карты: гноллы и тролли
## вмешиваются в замер (ловушка «дикие»)
var _mine: Dictionary = {}
func _purge_wild(_around: Vector3, _r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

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
	_purge_wild(_site, 120.0)
	await pframes(3)

	var cav_kind: String = String(_args.get("cav", "horseman"))
	var foe_kind: String = String(_args.get("foe", "warrior"))
	var n_cav: int = int(_args.get("n", "30"))
	var n_foe: int = int(_args.get("foes", "90"))
	var rows: int = int(_args.get("rows", "6"))
	var sec: float = float(_args.get("sec", "22"))
	var hp_mult: float = float(_args.get("hp", "1.0"))
	var cav_fac: int = Constants.FACTION_PLAYER
	var foe_fac: int = Constants.FACTION_ENEMY
	if cav_kind == "goblin_rider":
		cav_fac = Constants.FACTION_GOBLIN
		foe_fac = Constants.FACTION_PLAYER
	if foe_kind == "goblin_spearman":
		foe_fac = Constants.FACTION_GOBLIN
	# Тяжёлые цели (ТЗ 13.11.2026, вечер): туша, тролль, Свинобосс — орда людям,
	# красные кабанам (свои своих не бьют)
	var heavy_foe: bool = foe_kind in ["big_goblin", "troll", "pig_boss"]
	if heavy_foe and cav_fac != Constants.FACTION_GOBLIN:
		foe_fac = Constants.FACTION_GOBLIN

	# Враг: фронт к −X, передний ряд на x0, ряды уходят в +X
	var x0: float = _site.x
	var fr: Array = _squad(foe_kind, foe_fac, _site, n_foe, maxi(n_foe / rows, 1),
		2.2 if heavy_foe else 0.6, -1.0, hp_mult)
	var foe_sid: int = fr[0]
	var foes: Array = fr[1]
	# Тролль без логова усыновляет пень партии и уходит к нему — держим на месте
	for fu in foes:
		if (fu as Unit).get("ford_hold") != null:
			(fu as Unit).set("ford_hold", (fu as Unit).global_position)
	# Конница: в 45 м, фронт к +X, два ряда
	var cgap: float = 0.55 * _UStats.formation_spacing_mult(cav_kind)
	var cr: Array = _squad(cav_kind, cav_fac, _site + Vector3(-45.0, 0.0, 0.0), n_cav, maxi(n_cav / 2, 1), cgap, 1.0)
	var cav_sid: int = cr[0]
	var cav: Array = cr[1]
	await pframes(5)
	print("\n═════ %d × %s → %d × %s (%d рядов, запас ×%.1f), %.0f с ═════" % [
		n_cav, cav_kind, n_foe, foe_kind, rows, hp_mult, sec])
	# Приказ — как ПКМ игрока: цель одна на отряд, замок приказа
	for m0 in cav:
		(m0 as Unit).command_attack(foes[n_foe / rows / 2], true, true, true)
	# Враг видит конницу и встаёт к ней лицом (иначе сектор удара — «фланг»
	# по случайному взгляду, и строй выкашивает долями запаса за секунду)
	if String(_args.get("foe_order", "1")) == "1":
		GameManager.squad_attack_squad(foe_sid, cav_sid, true)
	var foe_depth: float = float(rows - 1) * 0.6
	var foe_x_start: float = _median_x(foes)

	var t_contact: float = -1.0
	var strikes_prev: int = 0
	var impacts0: int = Unit.cav_impacts_dealt
	var max_panic: int = 0
	var idle_samples: int = 0      # выборок «всадник без дела рядом с врагом»
	var samples: int = 0
	var fight_samples: int = 0     # выборок после контакта
	var active_sum: float = 0.0    # доля всадников, занятых боем/движением к врагу
	var last_strike: Dictionary = {}   # id → [счётчик ударов, время последнего]
	var stale_max: int = 0
	var max_spread: float = 0.0
	var deepest_med: float = -INF
	var foe_alive_at_contact: int = n_foe
	var foe_x_contact: float = INF     # медиана чужого строя в миг контакта
	var foe_push: float = 0.0          # на сколько его сдвинуло по ходу удара за 5 с
	var max_x: Dictionary = {}         # id всадника → самая дальняя точка по ходу
	var frames: int = int(sec * 60.0)
	for f in range(frames):
		await get_tree().physics_frame
		if f % 120 == 0:
			_purge_wild(_site, 0.0)
		if f % 30 != 0:
			continue
		var t: float = float(f) / 60.0
		var ca: Array = _alive(cav)
		var fa: Array = _alive(foes)
		if ca.is_empty() or fa.is_empty():
			print("  %5.1f с: бой окончен — всадников %d, врагов %d" % [t, ca.size(), fa.size()])
			break
		var st := [0, 0, 0]
		var charging := 0
		var reach := 0
		var panic := 0
		var flying := 0
		var no_tgt := 0
		var locked := 0
		var in_run := 0
		var xs: Array = []
		var strikes := 0
		var stale := 0
		var now: int = Unit.game_ms()
		for m in ca:
			var u: Unit = m
			var s: int = int(u.state)
			if s >= 0 and s <= 2:
				st[s] += 1
			if u.is_charging:
				charging += 1
			if u.is_panicked():
				panic += 1
			if u.target_lock:
				locked += 1
			if u.in_breakthrough():
				in_run += 1
			if u.is_flinging():
				flying += 1
			xs.append(u.global_position.x - x0)
			var idm: int = u.get_instance_id()
			max_x[idm] = maxf(float(max_x.get(idm, -INF)), u.global_position.x)
			strikes += int(u._strike_count)
			var tg = u.attack_target
			if tg == null or not is_instance_valid(tg):
				no_tgt += 1
			else:
				var d: float = Vector2(tg.global_position.x - u.global_position.x,
					tg.global_position.z - u.global_position.z).length()
				if d <= u.attack_range + 0.3:
					reach += 1
			var id: int = u.get_instance_id()
			var ls: Variant = last_strike.get(id)
			if ls == null or int(ls[0]) != int(u._strike_count):
				last_strike[id] = [int(u._strike_count), now]
			elif t_contact >= 0.0 and now - int(ls[1]) > 5000:
				stale += 1
		xs.sort()
		var med: float = float(xs[xs.size() / 2])
		var spread: float = float(xs[xs.size() - 1]) - float(xs[0])
		if t_contact < 0.0 and (Unit.cav_impacts_dealt > impacts0 or strikes > 0):
			t_contact = t
			foe_alive_at_contact = fa.size()
			foe_x_contact = _median_x(foes)
			for k in last_strike.keys():
				last_strike[k] = [int(last_strike[k][0]), now]
		max_panic = maxi(max_panic, panic)
		samples += 1
		if t_contact >= 0.0 and float(fa.size()) >= float(n_foe) * 0.15:
			fight_samples += 1
			active_sum += float(reach + charging) / float(ca.size())
			stale_max = maxi(stale_max, stale)
			max_spread = maxf(max_spread, spread)
			deepest_med = maxf(deepest_med, med)
			idle_samples += st[0]
			if t - t_contact <= 5.0:
				foe_push = maxf(foe_push, _median_x(foes) - foe_x_contact)
		var foe_fly := 0
		for fm in fa:
			if (fm as Unit).is_flinging() or (fm as Unit).is_down():
				foe_fly += 1
		if (t_contact < 0.0 and f % 180 == 0) or (t_contact >= 0.0 and f % 60 == 0):
			print("  %5.1f с | всадн %2d: покой %2d ход %2d бой %2d | разгон %2d достают %2d без цели %2d замок %2d прорыв %2d | ударов Σ%3d | x мин %6.1f мед %6.1f макс %6.1f | 5с без удара %2d | паника %2d || врагов %3d (летят/лежат %2d) мед.x %+5.1f | таранов %d" % [
				t, ca.size(), st[0], st[1], st[2], charging, reach, no_tgt, locked, in_run, strikes,
				float(xs[0]), med, float(xs[xs.size() - 1]), stale, panic, fa.size(), foe_fly,
				_median_x(foes) - foe_x_start, Unit.cav_impacts_dealt - impacts0])
		strikes_prev = strikes

	var ca2: Array = _alive(cav)
	var fa2: Array = _alive(foes)
	print("\n── Итог: всадников %d из %d, врагов %d из %d, таранов %d, «двойных» %d, пик паники %d ──" % [
		ca2.size(), n_cav, fa2.size(), n_foe, Unit.cav_impacts_dealt - impacts0, Unit.cav_double_hits, max_panic])
	print("   прорывов %d, растоптано в прорыве %d, пересканирований %d; концы прорыва [проехал, тело, копья, рельеф, тяжёлый] %s" % [Unit.cav_runs, Unit.cav_run_hits, Unit.cav_rescans, str(Unit.cav_run_ends)])
	verdict("1 контакт состоялся", t_contact >= 0.0, "на %.1f с" % t_contact)
	var passed := 0
	for k in max_x.keys():
		if float(max_x[k]) > foe_x_contact + 1.0:
			passed += 1
	verdict("2 прорыв: за середину чужого строя прошло ≥ 40 % всадников", float(passed) >= float(n_cav) * 0.4,
		"%d из %d" % [passed, n_cav])
	verdict("2б масса: чужой строй сдвинут по ходу удара ≥ 0.5 м за 5 с", foe_push >= 0.5, "%.2f м" % foe_push)
	var act: float = active_sum / maxf(float(fight_samples), 1.0)
	verdict("3 непрерывность: в среднем ≥ 60 % всадников достают цель или в разгоне", act >= 0.6,
		"%.0f %%" % (act * 100.0))
	verdict("4 никто не стоит без удара дольше 5 с (допуск 3 всадника)", stale_max <= 3,
		"пик %d" % stale_max)
	verdict("5 отряд не рвётся (растяжка по оси удара ≤ 18 м)", max_spread <= 18.0, "пик %.1f м" % max_spread)
	verdict("6 паника в бою: не больше 5 всадников разом", max_panic <= 5, "пик %d" % max_panic)
	verdict("7 боеспособность: выбита ≥ половина врагов или цела ≥ половина всадников",
		float(fa2.size()) <= float(n_foe) * 0.5 or float(ca2.size()) >= float(n_cav) * 0.5,
		"врагов %d из %d, всадников %d из %d" % [fa2.size(), n_foe, ca2.size(), n_cav])
	# ── Потолок паники: жребий 100 %, потери до 8 живых — паники нет; до
	# потолка рода — бегут только оставшиеся
	var cap: int = _UStats.panic_alive_cap(cav_kind)
	if cap > 0 and ca2.size() > 8 and not fa2.is_empty():
		GameManager.panic_chance_override = 1.0
		for i in range(ca2.size() - 8):
			(ca2[i] as Unit).take_damage(1e12)
		var p8 := 0
		for f2 in range(240):
			await get_tree().physics_frame
			if f2 % 20 == 0:
				p8 = maxi(p8, _panicked(cav))
		var left8: int = _alive(cav).size()
		verdict("8 осталось %d из %d при жребии 100 %% — паники нет" % [left8, n_cav], p8 == 0, "паникуют %d" % p8)
		var ca3: Array = _alive(cav)
		for i in range(maxi(ca3.size() - cap, 0)):
			(ca3[i] as Unit).take_damage(1e12)
		var pc := 0
		for f3 in range(360):
			await get_tree().physics_frame
			if f3 % 20 == 0:
				pc = maxi(pc, _panicked(cav))
		verdict("9 у потолка (%d живых) паникуют не больше %d" % [cap, cap], pc <= cap, "паникуют %d" % pc)
		GameManager.panic_chance_override = -1.0
	else:
		print("  (блок паники пропущен: всадников %d, врагов %d, потолок %d)" % [ca2.size(), fa2.size(), cap])
	_finish()

func _panicked(men: Array) -> int:
	var n := 0
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and (u as Unit).is_panicked():
			n += 1
	return n

func _median_x(men: Array) -> float:
	var xs: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			xs.append((u as Unit).global_position.x)
	if xs.is_empty():
		return INF
	xs.sort()
	return float(xs[xs.size() / 2])
