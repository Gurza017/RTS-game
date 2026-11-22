extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_army_hq — ШТАБ АРМИИ (ТЗ 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A ПЛАНИРОВЩИК (синтетика, scripts/ai/ArmyHQ.gd):
##     A1 широкий тонкий фронт копейщиков — «кулак» во фланг, туши эшелоном 0
##     A2 перевес ×3 — «кулак»
##     A3 равные силы, узкий фронт, без жребия — соразмерный нажим, лишние в заслоне
##     A4 конница — в обход к лучникам в тылу
##     A5 башни — тушам
##   B ЖИВАЯ ВОЛНА на чистой карте: 6 отрядов копейщиков широким фронтом и
##     лучники; орда 11 отрядов. План — кулак; туши бьют цель кулака; конница
##     идёт к лучникам; заслоны засыпают; цель кулака несёт потери.
##   C ВОЗРОЖДЕНИЕ полководца через BOSS_RESPAWN_SEC.
## Запуск: godot --headless --path . res://qa_army_hq/Test.tscn

const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	# Стенд стережёт ПРЕЖНИЙ штаб орды; простой штаб (ТЗ 21.11.2026) — qa_horde_simple
	preload("res://scripts/perf_config.gd").horde_hq_simple = false
	# Стенд стережёт план штаба ArmyHQ; фронт орды (ТЗ 20.11.2026) берёт волну от 3 отрядов на себя — qa_horde_front
	preload("res://scripts/perf_config.gd").horde_front = false
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool) -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО"])

func _finish() -> void:
	print("\n═════ ИТОГ qa_army_hq: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _e(sid: int, t: String, x: float, z: float, p: float) -> Dictionary:
	return {"sid": sid, "type": t, "c": Vector3(x, 0, z), "power": p}

func _count(tasks: Dictionary, kind: String) -> int:
	var n := 0
	for k in tasks:
		if String(tasks[k]["t"]) == kind:
			n += 1
	return n

func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var r0: float = _HQ.KULAK_RANDOM
	var rb: float = _HQ.KULAK_RANDOM_BOSS
	_HQ.KULAK_RANDOM = 0.0
	_HQ.KULAK_RANDOM_BOSS = 0.0
	print("═════ A. ПЛАНИРОВЩИК ═════")
	# Свои: 3 туши, 2 конницы, 6 копейщиков орды; у Z = 0, удар по +Z
	var mine: Array = []
	for i in range(3): mine.append(_e(100 + i, "big_goblin", -10 + 10 * i, 0, 40.0))
	for i in range(2): mine.append(_e(110 + i, "goblin_rider", -30 + 60 * i, 0, 30.0))
	for i in range(6): mine.append(_e(120 + i, "goblin_spearman", -25 + 10 * i, -5, 20.0))
	# Чужие: 6 копейщиков в линию шириной 60 м, лучники в тылу
	var wide: Array = []
	for i in range(6): wide.append(_e(200 + i, "spearman", -30 + 12 * i, 50, 36.0))
	wide.append(_e(210, "archer", 0, 62, 20.0))
	var ctx := {"dir": Vector3(0, 0, 1), "my_c": Vector3.ZERO, "rng": rng, "boss": false}
	var p1: Dictionary = _HQ.plan(mine, wide, [], ctx)
	var t1: Dictionary = p1["tasks"]
	var big_k := 0
	for sid in [100, 101, 102]:
		if t1.has(sid) and String(t1[sid]["t"]) == _HQ.T_KULAK and int(t1[sid]["ech"]) == 0:
			big_k += 1
	var kf: int = int(p1.get("kulak_foe", 0))
	verdict("A1 широкий фронт: %s %s (%s), туш в эшелоне 0: %d, цель — край линии (%d)" % [
		p1["mode"], p1["side"], p1["why"], big_k, kf],
		String(p1["mode"]) == "kulak" and (String(p1["side"]) == "L" or String(p1["side"]) == "R")
		and big_k == 3 and (kf == 200 or kf == 205))
	var small: Array = [_e(300, "spearman", 0, 50, 30.0), _e(301, "spearman", 10, 50, 30.0)]
	var p2: Dictionary = _HQ.plan(mine, small, [], ctx)
	verdict("A2 перевес ×%.1f — %s" % [_HQ._sum(mine) / 60.0, p2["mode"]], String(p2["mode"]) == "kulak")
	var eq: Array = []
	for i in range(3): eq.append(_e(400 + i, "spearman", -8 + 8 * i, 50, 60.0))
	var p3: Dictionary = _HQ.plan(mine, eq, [], ctx)
	var t3: Dictionary = p3["tasks"]
	var ok3 := String(p3["mode"]) == "press"
	var per: Dictionary = {}
	for k in t3:
		if String(t3[k]["t"]) == _HQ.T_PRESS:
			var f: int = int(t3[k]["foe"])
			for e in mine:
				if int(e["sid"]) == int(k):
					per[f] = float(per.get(f, 0.0)) + float(e["power"])
	var met := 0
	for f in per:
		if float(per[f]) >= _HQ.PRESS_K * 60.0:
			met += 1
	verdict("A3 равный узкий фронт: %s, нажим по силе: целей с силой ≥ %.2f× — %d, заслон %d, обход %d" % [
		p3["mode"], _HQ.PRESS_K, met, _count(t3, _HQ.T_HOLD), _count(t3, _HQ.T_FLANK)],
		ok3 and met >= 1 and per.size() >= 1)
	var fl := 0
	for sid in [110, 111]:
		if t1.has(sid) and String(t1[sid]["t"]) == _HQ.T_FLANK and int(t1[sid]["foe"]) == 210:
			fl += 1
		elif t3.has(sid) and String(t3[sid]["t"]) == _HQ.T_FLANK:
			fl += 1
	var p4: Dictionary = _HQ.plan(mine, wide + [], [], ctx)
	var cav_ok := false
	for sid in [110, 111]:
		if (p4["tasks"] as Dictionary).has(sid) and String(p4["tasks"][sid]["t"]) in [_HQ.T_FLANK, _HQ.T_KULAK]:
			cav_ok = true
	verdict("A4 конница при лучниках в тылу — обход к ним или в кулаке", cav_ok)
	var blds: Array = [{"node": null, "c": Vector3(-20, 0, 55), "kind": "tower"}, {"node": null, "c": Vector3(20, 0, 55), "kind": "tower"}]
	var p5: Dictionary = _HQ.plan(mine, eq, blds, ctx)
	var tw := 0
	for k in (p5["tasks"] as Dictionary):
		if String(p5["tasks"][k]["t"]) == _HQ.T_TOWER and int(k) >= 100 and int(k) <= 102:
			tw += 1
	verdict("A5 две башни — по отряду туш на каждую (%d)" % tw, tw == 2)
	print("═════ A2. ПОЭТАПНЫЙ ВВОД (ТЗ 11.11.2026) ═════")
	# Равный узкий фронт без лучников: нажим; конница не в обходе
	var commit: Dictionary = {}
	var st_p1: Dictionary = _HQ.plan(mine, eq, [], ctx)
	var st_t1: Dictionary = st_p1["tasks"]
	var off_before := 0
	for k in st_t1:
		if String(st_t1[k]["t"]) in _HQ.OFFENSIVE:
			off_before += 1
	var s1: Dictionary = _HQ.stage(st_t1, mine, eq, ctx, commit, {}, 100.0)
	var off1 := 0
	var cav_hold := 0
	var res1 := 0
	for k in st_t1:
		var tk: String = String(st_t1[k]["t"])
		if tk in _HQ.OFFENSIVE:
			off1 += 1
		if int(k) in [110, 111] and tk == _HQ.T_HOLD:
			cav_hold += 1
		if bool(st_t1[k].get("reserve", false)):
			res1 += 1
	verdict("S1 первая порция: боевых задач было %d, осталось %d (HQ_DOSE %d), в резерве %d" % [off_before, off1, _HQ.HQ_DOSE, res1],
		off_before > _HQ.HQ_DOSE and off1 == _HQ.HQ_DOSE and int(s1["new"]) == _HQ.HQ_DOSE and res1 >= 1 and res1 == int(s1["reserve"]))
	var big_first := 0
	for sid in [100, 101, 102]:
		if commit.has(sid):
			big_first += 1
	verdict("S2 в первой порции — туши (%d из %d введённых)" % [big_first, commit.size()], big_first == mini(3, _HQ.HQ_DOSE))
	verdict("S3 конница не в порции: ждёт на флангах (%d из 2), по разные стороны" % cav_hold,
		cav_hold == 2 and (st_t1[110]["pt"] as Vector3).x * (st_t1[111]["pt"] as Vector3).x < 0.0)
	# Тот же такт, порция ещё идёт (не в бою) — новых не вводим
	var st_p2: Dictionary = _HQ.plan(mine, eq, [], ctx)
	var s2: Dictionary = _HQ.stage(st_p2["tasks"], mine, eq, ctx, commit, {}, 105.0)
	verdict("S4 порция в пути — следующая не вводится (новых %d)" % int(s2["new"]), int(s2["new"]) == 0)
	# Порция вступила в бой: следующая порция и конница в прорыв по связанному боем
	var eng: Dictionary = {}
	for k in commit:
		eng[int(k)] = true
	eng[401] = true
	var st_p3: Dictionary = _HQ.plan(mine, eq, [], ctx)
	var s3: Dictionary = _HQ.stage(st_p3["tasks"], mine, eq, ctx, commit, eng, 110.0)
	var cav_strike := 0
	for sid in [110, 111]:
		if String(st_p3["tasks"][sid]["t"]) == _HQ.T_FLANK and int(st_p3["tasks"][sid]["foe"]) == 401:
			cav_strike += 1
	verdict("S5 порция в бою — вводится следующая (+%d), конница бьёт по связанному боем отряду (%d)" % [int(s3["new"]), cav_strike],
		int(s3["new"]) >= 1 and int(s3["new"]) <= _HQ.HQ_DOSE and cav_strike >= 1)
	# Порция застряла в пути дольше HQ_DOSE_WAIT_SEC — резерв не ждёт вечно
	var commit2: Dictionary = {}
	var st_p4: Dictionary = _HQ.plan(mine, eq, [], ctx)
	_HQ.stage(st_p4["tasks"], mine, eq, ctx, commit2, {}, 0.0)
	var st_p5: Dictionary = _HQ.plan(mine, eq, [], ctx)
	var s5: Dictionary = _HQ.stage(st_p5["tasks"], mine, eq, ctx, commit2, {}, _HQ.HQ_DOSE_WAIT_SEC + 1.0)
	verdict("S6 порция не вступила в бой за %.0f с — вводится следующая (+%d)" % [_HQ.HQ_DOSE_WAIT_SEC, int(s5["new"])], int(s5["new"]) >= 1)

	_HQ.KULAK_RANDOM = r0
	_HQ.KULAK_RANDOM_BOSS = rb

	print("═════ B. ЖИВАЯ ВОЛНА ═════")
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	var sb = main.get("dev_sandbox")
	var gai = main.goblin_ai
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var fwd := Vector3(0, 0, -1)    # орда идёт на -Z
	var side := Vector3(1, 0, 0)
	var foe_sids: Array = []
	for i in range(6):
		foe_sids.append(main._spawn_squad_block("spearman", P, c + Vector3(-35.0 + 14.0 * i, 0, -20.0), -fwd, side, 24, 8, 0.6))
	var arch: int = main._spawn_squad_block("archer", P, c + Vector3(0, 0, -36.0), -fwd, side, 20, 10, 0.6)
	var mine_s: Array = []
	for i in range(3): mine_s.append(main._spawn_squad_block("big_goblin", G, c + Vector3(-12.0 + 12.0 * i, 0, 30.0), fwd, side, 6, 3, 1.4))
	for i in range(2): mine_s.append(main._spawn_squad_block("goblin_rider", G, c + Vector3(-40.0 + 80.0 * i, 0, 32.0), fwd, side, 12, 4, 1.0))
	for i in range(6): mine_s.append(main._spawn_squad_block("goblin_spearman", G, c + Vector3(-30.0 + 12.0 * i, 0, 40.0), fwd, side, 24, 6, 0.8))
	await pframes(10)
	for s in foe_sids + [arch]:
		for m in GameManager.squads[s]["members"]:
			(m as Unit).stance = "defense"
	var w := {"id": 900, "tpl": "qa", "sids": mine_s.duplicate(), "name": "player_base",
		"pos": c + Vector3(0, 0, -20.0), "node": null, "tactic": "front", "stage": "march",
		"t0": gai.clock, "st_t": gai.clock, "men0": 0, "feint_done": false, "calm": 0.0,
		"pts": {}, "roles": {}, "dir": fwd, "track": {}}
	gai.waves.append(w)
	var alive0: Dictionary = {}
	for s in foe_sids + [arch]:
		alive0[s] = _HQ.alive_of(int(s))
	gai._deploy(w)
	var lp: Dictionary = gai.hq_last
	verdict("B1 план волны: %s %s — %s, задачи %s" % [lp.get("mode", "?"), lp.get("side", ""), lp.get("why", ""), str(lp.get("n", {}))],
		String(lp.get("mode", "")) == "kulak")
	var tasks: Dictionary = (w["hq"] as Dictionary)["tasks"]
	var kfoe := -1
	for k in tasks:
		if String(tasks[k]["t"]) == _HQ.T_KULAK:
			kfoe = int(tasks[k]["foe"])
	var flank_to_arch := false
	for k in tasks:
		if String(tasks[k]["t"]) == _HQ.T_FLANK and int(tasks[k]["foe"]) == arch:
			flank_to_arch = true
	var ticks := 0
	var big_on_k := 0
	var slept_max := 0
	for f in range(60 * 70):
		await get_tree().physics_frame
		gai._drain_orders()
		if f % 60 == 0:
			gai.clock += 1.0
			gai._hq_tick(w)
			ticks += 1
			slept_max = maxi(slept_max, ((w["hq"] as Dictionary)["slept"] as Dictionary).size())
			if f == 60 * 6:
				for s in mine_s:
					if GameManager.squad_type(int(s)) != "big_goblin":
						continue
					for m in GameManager.squads[s]["members"]:
						var t = (m as Unit).attack_target
						if t != null and is_instance_valid(t) and (t as Unit).squad_id == kfoe:
							big_on_k += 1
	verdict("B2 туши бьют цель кулака (бойцов-туш с этой целью: %d)" % big_on_k, big_on_k > 0)
	verdict("B3 конница идёт в обход к лучникам (задача обхода на отряд лучников)", flank_to_arch)
	var lost_k: float = 1.0 - float(_HQ.alive_of(kfoe)) / float(maxi(int(alive0.get(kfoe, 1)), 1))
	var lost_o := 0.0
	var n_o := 0
	for s in foe_sids:
		if int(s) == kfoe:
			continue
		lost_o += 1.0 - float(_HQ.alive_of(int(s))) / float(maxi(int(alive0[s]), 1))
		n_o += 1
	lost_o /= float(maxi(n_o, 1))
	verdict("B4 цель кулака выбита сильнее прочих: %.0f %% против %.0f %%" % [lost_k * 100.0, lost_o * 100.0], lost_k > lost_o)
	print("  планов штаба за 70 с: %d, заслонов спало (макс.): %d" % [gai.hq_plans, slept_max])
	verdict("B5 план не перетасовывается каждый такт (планов %d за %d тактов)" % [gai.hq_plans, ticks], gai.hq_plans <= ticks / 3)

	print("═════ C. ВОЗРОЖДЕНИЕ ПОЛКОВОДЦА ═════")
	GameManager.pig_boss_fallen = true
	GameManager.pig_boss_fallen_at = Unit.game_sec - 10.0
	var early: bool = GameManager.pig_boss_may_spawn()
	GameManager.pig_boss_fallen_at = Unit.game_sec - _GobCfg.BOSS_RESPAWN_SEC - 1.0
	var late: bool = GameManager.pig_boss_may_spawn()
	verdict("C1 через 10 с после гибели — нельзя (%s), через %d с — можно (%s)" % [str(early), int(_GobCfg.BOSS_RESPAWN_SEC), str(late)],
		not early and late)
	GameManager.pig_boss_fallen = false
	GameManager.pig_boss_fallen_at = -1.0

	print("═════ D. ШТАБ КРАСНЫХ ═════")
	var eai = main.enemy_ai
	var exits: Array = main.ai_base_exits()
	if exits.is_empty():
		print("  (в песочнице стены базы нет — входы проверяются по геометрии ai_base_exits ниже не будут)")
	else:
		var ex: Array = eai._gate_exits()
		var g0: Array = eai._gate_post("spearman", 0, ex)
		var g1: Array = eai._gate_post("spearman", ex.size(), ex)
		var b0: Array = eai._gate_post("archer", 0, ex)
		var e0: Dictionary = ex[0]
		var inw: Vector3 = (e0["inward"] as Vector3).normalized()
		var d_sp: float = ((g0[0] as Vector3) - (e0["p"] as Vector3)).dot(inw)
		var d_sp2: float = ((g1[0] as Vector3) - (e0["p"] as Vector3)).dot(inw)
		var d_bw: float = ((b0[0] as Vector3) - (e0["p"] as Vector3)).dot(inw)
		verdict("D1 вход в базу: копейщики в горле (%.1f м), второй отряд глубже (%.1f), лучники за ними (%.1f), лицом наружу" % [d_sp, d_sp2, d_bw],
			d_sp > 0.0 and d_sp < 6.0 and d_sp2 > d_sp and d_bw > d_sp and (g0[1] as Vector3).dot(inw) < -0.9)
	# Красная волна против игрока: записи отрядов как у EnemyAI
	sb.clear_all()
	await pframes(10)
	var E := Constants.FACTION_ENEMY
	var rsq: Array = []
	var rs: Array = []
	for i in range(2): rs.append(main._spawn_squad_block("warrior", E, c + Vector3(-10.0 + 20.0 * i, 0, 25.0), fwd, side, 20, 5, 0.6))
	for i in range(3): rs.append(main._spawn_squad_block("spearman", E, c + Vector3(-15.0 + 15.0 * i, 0, 32.0), fwd, side, 24, 6, 0.6))
	rs.append(main._spawn_squad_block("archer", E, c + Vector3(0, 0, 40.0), fwd, side, 20, 10, 0.6))
	var ps: Array = []
	for i in range(6): ps.append(main._spawn_squad_block("spearman", P, c + Vector3(-35.0 + 14.0 * i, 0, -15.0), -fwd, side, 24, 8, 0.6))
	await pframes(10)
	for s in rs:
		var sqd := {"type": GameManager.squad_type(int(s)), "members": (GameManager.squads[s]["members"] as Array).duplicate(),
			"role": "assault", "target": c, "face": Vector3.ZERO, "issued": false}
		rsq.append(sqd)
	eai.squads = rsq
	eai._rhq = {}
	var rr0: float = _HQ.KULAK_RANDOM
	eai._red_hq_tick(rsq, c + Vector3(0, 0, 32.0), fwd)
	_HQ.KULAK_RANDOM = rr0
	var rl: Dictionary = eai.rhq_last
	var war_k := 0
	var prey_ok := 0
	for sq in rsq:
		var sid: int = eai._sid_of(sq)
		var t = (eai._rhq["tasks"] as Dictionary).get(sid)
		if t != null and String(sq["type"]) == "warrior" and String(t["t"]) == _HQ.T_KULAK and int(t["ech"]) == 0:
			war_k += 1
		var pr = eai._red_hq_prey(sq, c)
		if pr != null and pr is Unit and ps.has((pr as Unit).squad_id):
			prey_ok += 1
	verdict("D2 план красных: %s %s — %s, задачи %s; мечники в эшелоне 0: %d" % [rl.get("mode", "?"), rl.get("side", ""), rl.get("why", ""), str(rl.get("n", {})), war_k],
		String(rl.get("mode", "")) == "kulak" and war_k == 2)
	verdict("D3 цель штаба доходит до выбора добычи (_red_hq_prey): отрядов с целью %d из %d" % [prey_ok, rsq.size()], prey_ok >= 4)
	eai._red_hq_clear()
	verdict("D4 вне атаки поля штаба сняты", not (rsq[0] as Dictionary).has("hq_prey_sid"))
	_finish()
