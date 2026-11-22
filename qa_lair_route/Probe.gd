extends Node
## ═════════════════════════════════════════════════════════════════════════════
## ЗОНД ТЗ 19.11.2026, п. 9: [A] ПО ПНЮ В ОБХОД РОЩИ. Headless, измеритель +
## вердикты-ориентиры (печатает «ВЕРДИКТ», стенд в шлюз не входит).
## Карта по зерну 1957312996: база игрока (-181, -82), под ней поперёк — роща
## (x -225..-177, z -43..-19), проход между рощами x -173..-153, пень (-196, 0)
## под рощей. Армия стоит ЛЕВЕЕ прохода над рощей; [A] по пню — тем же путём,
## что клик игрока (attack_move к _am_goal_dest + цель группы). Путь: вправо к
## проходу, вниз, налево к пню.
## Меряет: застрявших (жив, не в бою, сдвиг < 0.4 м за 3 с, далеко от пня) и
## где они стоят (клетки 8 м, у леса ли), разрывы отрядов (probes.split_reports),
## приказы по источникам (cmd_meter), смены/сбросы целей, время прихода и сноса.
## A/B ручки am_foe_sticky (19.11.2026, по 3 прогона): с ней пень снесён за 54-61 с,
## потерь 0, качелей 0; без неё — 57 / 110 с / армия выбита тремя троллями (161 гибель).
## Туши орды и гноллы, забредающие к пню, снимаются (wild=1 — оставить): они и
## давали «бимодальные» прогоны
## Запуск: godot --headless --path . res://qa_lair_route/Probe.tscn -- seed=1957312996
##         [knob=cmd_meter:1 knob=scan_meter:1] [wild=1] [sec=150] [mix=inf|all]

const P := Constants.FACTION_PLAYER
const _Opt := preload("res://scripts/perf_config.gd")
const LAIR_XZ := Vector2(-196.0, 0.0)
const ARMY_AT := Vector2(-212.0, -64.0)

var main = null
var sm = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: зонд завис")
		get_tree().quit(2))

func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with(k + "="):
			return s.substr(k.length() + 1)
	return d

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _spawn(kind: String, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = P
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, cols: int) -> Array:
	var sid: int = GameManager.new_squad(P, kind)
	var gap: float = 0.8 * float(_UCfgSpacing(kind))
	var men: Array = []
	for i in range(n):
		var p := at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * gap, 0.0, -float(i / cols) * gap)
		var u := _spawn(kind, p)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _UCfgSpacing(kind: String) -> float:
	return float(preload("res://scripts/unit_stats_config.gd").FORMATION_SPACING_MULT.get(kind, 1.0))

func _alive(men: Array) -> Array:
	return men.filter(func(u): return u != null and is_instance_valid(u) and not (u as Unit).is_dead())

func _med(men: Array) -> Vector3:
	var xs: Array = []
	var zs: Array = []
	for m in _alive(men):
		xs.append((m as Unit).global_position.x)
		zs.append((m as Unit).global_position.z)
	if xs.is_empty():
		return Vector3.INF
	xs.sort(); zs.sort()
	return Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))

func _near_blocked(p: Vector3, r: float) -> bool:
	for a in range(8):
		var ang: float = TAU * float(a) / 8.0
		if not GameManager.is_passable(p.x + cos(ang) * r, p.z + sin(ang) * r):
			return true
	return false

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	sm = main.selection_manager
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.truce_strict = false
	# Пень у базы игрока
	var lair: Node3D = null
	var bd := 1e9
	for g in Constants.enemy_building_groups(P):
		for b in get_tree().get_nodes_in_group(g):
			var d: float = Vector2((b as Node3D).global_position.x - LAIR_XZ.x, (b as Node3D).global_position.z - LAIR_XZ.y).length()
			if d < bd and d < 20.0:
				bd = d
				lair = b
	if lair == null:
		print("  пня у %s нет — карта не та (нужно -- seed=1957312996)" % str(LAIR_XZ))
		get_tree().quit(1)
		return
	print("  пень %s у %s, запас %.0f" % [lair.name, str(lair.global_position), float(lair.get("current_health"))])
	# Дикие: тролли пня остаются (их и сносит армия), прочих снимаем (wild=1 — оставить)
	var keep_wild: bool = _arg("wild", "0") == "1"
	var trolls := 0
	for u in GameManager._live_units.duplicate():
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead() or (u as Unit).faction == P:
			continue
		var uu := u as Unit
		var dl: float = Vector2(uu.global_position.x - LAIR_XZ.x, uu.global_position.z - LAIR_XZ.y).length()
		if (uu.stat_id == "troll" or uu.stat_id == "big_goblin") and dl < 45.0:
			trolls += 1
			continue
		if not keep_wild and Vector2(uu.global_position.x - ARMY_AT.x, uu.global_position.z - ARMY_AT.y).length() < 160.0:
			uu.take_damage(1e12)
	print("  у пня троллей %d" % trolls)
	# Армия левее прохода над рощей
	var mix: String = _arg("mix", "all")
	var kinds: Array = ["spearman", "spearman", "spearman", "warrior", "warrior", "archer", "archer", "swordsman"]
	if mix == "inf":
		kinds = ["spearman", "spearman", "warrior", "warrior"]
	var squads: Array = []
	for i in range(kinds.size()):
		var at := Vector3(ARMY_AT.x + float(i % 4) * 9.0 - 13.5, 0.0, ARMY_AT.y - float(i / 4) * 9.0)
		var cols: int = 10 if String(kinds[i]) != "swordsman" else 6
		squads.append(_squad(String(kinds[i]), at, 30, cols))
	for _i in range(20):
		await get_tree().physics_frame
	sm._clear_selection()
	for r in squads:
		for m in r[1]:
			sm._select(m)
	GameManager.on_selection_changed(sm.selected_units)
	_Opt.cmd_reset()
	Unit.tgt_reset()
	var split0: int = GameManager.probes.split_reports
	var stuck0: int = GameManager.probes.stuck_reports
	var dest: Vector3 = sm._am_goal_dest(lair)
	var n_am: int = sm.squad_commander().attack_move(sm, dest, false)
	sm.squad_commander().set_group_goal(sm, lair)
	sm.order_queue_flush()
	print("  [A] по пню: отрядов %d, точка %s" % [n_am, str(dest)])
	# ── Замер ────────────────────────────────────────────────────────────────
	var sec: float = float(_arg("sec", "150"))
	var t0: int = Unit.game_ms()
	var last_pos: Dictionary = {}       # id → [pos, ms]
	var stuck_s: Dictionary = {}        # id → накоплено секунд застоя
	var cells: Dictionary = {}          # "x,z" → [бойцо-секунд, у леса]
	var first_arrive := -1.0
	var razed := -1.0
	var max_spread: Dictionary = {}
	var through_gap: Dictionary = {}    # sid → прошёл ли полосу z -19 правее x -177
	var into_forest := 0
	var stuck_st: Dictionary = {}
	var stuck_tg: Dictionary = {}
	var step := 0
	while float(Unit.game_ms() - t0) / 1000.0 < sec:
		for _i in range(30):
			await get_tree().physics_frame
		step += 1
		# Гноллы (стаи ходят логикой бойца и подходят позже) травят замер: снимаем
		# всех диких, кроме стражи пня (wild=1 — оставить)
		if not keep_wild:
			for wu in GameManager._live_units.duplicate():
				if wu == null or not is_instance_valid(wu) or (wu as Unit).is_dead() or (wu as Unit).faction == P:
					continue
				var w2 := wu as Unit
				if w2.stat_id == "troll" and Vector2(w2.global_position.x - LAIR_XZ.x,
						w2.global_position.z - LAIR_XZ.y).length() < 45.0:
					continue
				if Vector2(w2.global_position.x - ARMY_AT.x, w2.global_position.z - ARMY_AT.y).length() < 160.0:
					w2.take_damage(1e12)
		var now: int = Unit.game_ms()
		var ts: float = float(now - t0) / 1000.0
		if razed < 0.0 and (not is_instance_valid(lair) or bool(lair.call("is_dead"))):
			razed = ts
		for r in squads:
			var sid: int = r[0]
			var c := _med(r[1])
			if not c.is_finite():
				continue
			if first_arrive < 0.0 and Vector2(c.x - LAIR_XZ.x, c.z - LAIR_XZ.y).length() < 22.0:
				first_arrive = ts
			var spread := 0.0
			for m in _alive(r[1]):
				var u := m as Unit
				var p: Vector3 = u.global_position
				spread = maxf(spread, Vector2(p.x - c.x, p.z - c.z).length())
				if not GameManager.is_passable(p.x, p.z):
					into_forest += 1
				if p.z > -19.0:
					through_gap[sid] = true
				var id: int = u.get_instance_id()
				var lp = last_pos.get(id)
				if lp == null or now - int(lp[1]) >= 3000:
					if lp != null:
						var mv: float = Vector2(p.x - (lp[0] as Vector3).x, p.z - (lp[0] as Vector3).z).length()
						var far_lair: bool = Vector2(p.x - LAIR_XZ.x, p.z - LAIR_XZ.y).length() > 16.0
						var fighting: bool = u.state == Unit.State.ATTACKING and u.attack_target != null \
							and is_instance_valid(u.attack_target) \
							and Vector2(u.global_position.x - (u.attack_target as Node3D).global_position.x,
								u.global_position.z - (u.attack_target as Node3D).global_position.z).length() <= u.reach() + 1.5
						# Стоящий в покое строй (ждёт очереди к пню) — не застрял: застрял тот,
						# кто ИДЁТ или атакует, а с места не сдвинулся
						if mv < 0.4 and far_lair and not fighting and razed < 0.0 and u.state != Unit.State.IDLE:
							stuck_st[u.State.keys()[u.state]] = int(stuck_st.get(u.State.keys()[u.state], 0)) + 1
							var tg = u.attack_target
							var tk: String = "нет цели"
							if tg != null and is_instance_valid(tg):
								tk = ("пень" if tg == lair else (String(tg.get("stat_id")) if tg is Unit else String(tg.name))) 									+ " %d м" % int(u.global_position.distance_to((tg as Node3D).global_position) / 5.0 * 5.0)
							var key2: String = u.stat_id + " → " + tk + (" обход" if not u._atk_route.is_empty() else " прямо")
							stuck_tg[key2] = int(stuck_tg.get(key2, 0)) + 1
							stuck_s[id] = float(stuck_s.get(id, 0.0)) + 3.0
							var ck := "%d,%d" % [int(floor(p.x / 8.0)) * 8, int(floor(p.z / 8.0)) * 8]
							var cv: Array = cells.get(ck, [0.0, false])
							cv[0] = float(cv[0]) + 3.0
							cv[1] = bool(cv[1]) or _near_blocked(p, 2.0)
							cells[ck] = cv
					last_pos[id] = [p, now]
			max_spread[sid] = maxf(float(max_spread.get(sid, 0.0)), spread)
		if step % 10 == 0:
			var line := "  t=%5.1f " % ts
			for r in squads:
				var c := _med(r[1])
				line += "| %s%d %s " % [String(GameManager.squad_type(int(r[0]))).substr(0, 3), _alive(r[1]).size(),
					("(%.0f,%.0f)" % [c.x, c.z]) if c.is_finite() else "—"]
			print(line + "| пень %.0f" % (float(lair.get("current_health")) if is_instance_valid(lair) else 0.0))
		if razed >= 0.0 and ts > razed + 5.0:
			break
	# ── Итог ─────────────────────────────────────────────────────────────────
	var stuck_units := 0
	var stuck_long := 0
	var stuck_total := 0.0
	for id in stuck_s:
		stuck_units += 1
		stuck_total += float(stuck_s[id])
		if float(stuck_s[id]) >= 9.0:
			stuck_long += 1
	var men_total := 0
	for r in squads:
		men_total += (r[1] as Array).size()
	print("\n═════ ИТОГ МАРША [A] ПО ПНЮ ═════")
	print("  пришли к пню (центр отряда в 22 м): %s; пень снесён: %s" % [
		("%.1f с" % first_arrive) if first_arrive >= 0.0 else "нет", ("%.1f с" % razed) if razed >= 0.0 else "нет"])
	print("  застой вне боя (сдвиг < 0.4 м за 3 с): бойцов %d из %d, дольше 9 с — %d, всего %.0f бойцо-с" % [
		stuck_units, men_total, stuck_long, stuck_total])
	var ck_rows: Array = []
	for k in cells:
		ck_rows.append([k, float(cells[k][0]), bool(cells[k][1])])
	ck_rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	for i in range(mini(8, ck_rows.size())):
		print("    клетка %s: %.0f бойцо-с%s" % [ck_rows[i][0], ck_rows[i][1], "  (у леса/препятствия)" if ck_rows[i][2] else ""])
	print("  состояния застрявших (замеров): %s" % str(stuck_st))
	print("  у кого застряли и на ком цель: %s" % str(stuck_tg))
	print("  в непроходимом (бойцо-замеров): %d" % into_forest)
	var spr := ""
	for r in squads:
		spr += "%s %.1f м; " % [GameManager.squad_type(int(r[0])), float(max_spread.get(int(r[0]), 0.0))]
	print("  наибольший разброс от центра: %s" % spr)
	print("  разрывов отрядов (зонд squad_split): %d, сводок «бег на месте»: %d" % [
		GameManager.probes.split_reports - split0, GameManager.probes.stuck_reports - stuck0])
	print("  приказов всего %d; смен цели %d, сбросов %d, качелей %d" % [_Opt.cmd_total, Unit.tgt_switches,
		Unit.tgt_drops, Unit.tgt_flipflops])
	var rows: Array = _Opt.cmd_report()
	for i in range(mini(10, rows.size())):
		print("    %s %s/%d: %d" % [rows[i][0], rows[i][1], int(rows[i][2]), int(rows[i][3])])
	var st_rows: Array = []
	for k in _Opt.cmd_stacks:
		st_rows.append([k, int(_Opt.cmd_stacks[k])])
	st_rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	for i in range(st_rows.size()):
		if i < 8 or String(st_rows[i][0]).begins_with("AMMOVE"):
			print("    стек ×%d: %s" % [st_rows[i][1], st_rows[i][0]])
	print("  пропущено повторных выдач цели (am_foe_sticky): %d" % int(sm.squad_commander().foe_regive_skips))
	print("  гибели «жертва ← убийца»: %s" % str(Unit.death_pairs))
	var left := 0
	for r in squads:
		left += _alive(r[1]).size()
	print("  живых наших в конце: %d из %d" % [left, men_total])
	print("  переносы точки: %s, возвраты A→B→A: %s" % [str(_Opt.cmd_shift), str(_Opt.cmd_flip)])
	var minutes: float = maxf(float(Unit.game_ms() - t0) / 60000.0, 0.1)
	verdict("R1 пень снесён", razed >= 0.0)
	verdict("R2 все отряды обошли рощу через проход", through_gap.size() == squads.size(),
		"%d из %d" % [through_gap.size(), squads.size()])
	verdict("R3 застрявших дольше 9 с вне боя ≤ 3 % армии", stuck_long <= int(0.03 * men_total),
		"%d из %d" % [stuck_long, men_total])
	verdict("R4 разрывов отрядов ≤ 2", GameManager.probes.split_reports - split0 <= 2,
		"%d" % (GameManager.probes.split_reports - split0))
	if _Opt.cmd_meter:
		verdict("R5 приказов на бойца за всю операцию ≤ 10", float(_Opt.cmd_total) / float(men_total) <= 10.0,
			"%.1f" % (float(_Opt.cmd_total) / float(men_total)))
	verdict("R6 качелей цели (вернулся к прежней за 3 с) ≤ 20", Unit.tgt_flipflops <= 20, "%d" % Unit.tgt_flipflops)
	var alive_end := 0
	for r in squads:
		alive_end += _alive(r[1]).size()
	verdict("R7 армия цела: потерь ≤ 10 % от трёх троллей", alive_end >= int(0.9 * men_total),
		"%d из %d" % [alive_end, men_total])
	print("\n═════ ИТОГ qa_lair_route: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()
