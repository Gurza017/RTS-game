extends "res://qa_lib/Base.gd"
## ЗОНД (вердиктов нет): ПЕТЛЯ «ОТБЕЖАЛ — РАЗВЕРНУЛСЯ — СНОВА В АТАКУ» в свалке.
## 4 отряда мечников + 2 копейщиков игрока под [A] против орды у хижины.
## По каждому бойцу игрока считается цикл: отошёл от места боя на ≥ CYC м и
## вернулся на ≥ CYC м. Печатает циклы по родам и рядам, приказы по источникам
## (cmd_meter) и состояния бойцов в миг начала отхода.
## godot --headless --path . res://qa_m19_probe/Melee.tscn -- nowait=1 [sec=45] [foes=6] [mode=am|rmb]
const G := Constants.FACTION_GOBLIN
const CYC := 1.5

func _init() -> void:
	STAND = "qa_m19_probe/Melee"

func _cases() -> void:
	var sec := 45.0
	var foes_n := 6
	var mode := "am"
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("foes="): foes_n = int(s.substr(5))
		elif s.begins_with("mode="): mode = s.substr(5)
	GameManager.truce_override = 0
	var at: Vector3 = flat_spot(90.0, 70.0) + Vector3(45, 0, 35)
	var mine: Array = []
	var sids: Array = []
	for k in range(6):
		var kind: String = "warrior" if k < 4 else "spearman"
		var sid: int = _squad(kind, P, at + Vector3(-12.0 + float(k % 3) * 9.0, 0, 14.0 + float(k / 3) * 6.0), 30, 6)
		sids.append(sid)
		mine.append_array(_members(sid))
	var foes: Array = []
	for k in range(foes_n):
		var fs: int = _squad("goblin_spearman", G, at + Vector3(-10.0 + float(k % 3) * 8.0, 0, -10.0 - float(k / 3) * 5.0), 40, 8)
		foes.append_array(_members(fs))
	var hut: Building = null
	if mode == "hut" or mode == "amhut":
		hut = _bld("res://scripts/goblin/GoblinHut.gd", G, at + Vector3(0, 0, -16.0))
		await frames(20)
		hut.current_health = 5.0e7
	await frames(10)
	var sm = main.selection_manager
	_select(mine)
	await frames(2)
	var fc := Vector3.ZERO
	for f in foes:
		fc += (f as Unit).global_position
	fc /= float(foes.size())
	_Opt.cmd_meter = true
	_Opt.cmd_reset()
	if mode == "hut":
		for m in mine:
			(m as Unit).command_attack(hut, true, true, true)
	elif mode == "amhut":
		print("  [A] в хижину: ", sm.order_at_world(hut.global_position + Vector3(0, 0, 3.0), true))
	elif mode == "rmb":
		for m in mine:
			(m as Unit).command_attack(foes[0], true, true, true)
	else:
		print("  [A] в ", fc, ": ", sm.order_at_world(fc, true))
	# Трекер циклов
	var st: Dictionary = {}       # id → [d_min, d_max, фаза(0 — у боя, 1 — отошёл), циклы]
	var notes: Dictionary = {}
	var t0: float = Unit.game_sec
	var fights := false
	var t_fight := 0.0
	while Unit.game_sec - t0 < sec:
		await frames(6)
		var cx := 0.0
		var cz := 0.0
		var cn := 0
		for f in foes:
			if is_instance_valid(f) and not (f as Unit).is_dead():
				cx += (f as Unit).position.x
				cz += (f as Unit).position.z
				cn += 1
		if cn == 0 and hut == null:
			break
		if hut != null:
			cx = hut.global_position.x
			cz = hut.global_position.z
		else:
			cx /= float(cn)
			cz /= float(cn)
		for m in mine:
			if not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			var u: Unit = m
			if u.state == Unit.State.ATTACKING and not fights:
				fights = true
				t_fight = Unit.game_sec - t0
			if not fights:
				continue
			var d: float = Vector2(u.position.x - cx, u.position.z - cz).length()
			var id: int = u.get_instance_id()
			var r: Variant = st.get(id)
			if r == null:
				st[id] = [d, d, 0, 0, u.stat_id]
				continue
			var ra: Array = r
			if int(ra[2]) == 0:
				ra[0] = minf(float(ra[0]), d)
				if d - float(ra[0]) >= CYC:
					ra[2] = 1
					ra[1] = d
					var key: String = "%s ряд%d сост=%d цель=%s идёт=%s" % [u.stat_id, mini(u._live_rank, 3), int(u.state),
						str(u.attack_target != null and is_instance_valid(u.attack_target)), str(u.velocity.length() > 0.3)]
					notes[key] = int(notes.get(key, 0)) + 1
			else:
				ra[1] = maxf(float(ra[1]), d)
				if float(ra[1]) - d >= CYC:
					ra[2] = 0
					ra[0] = d
					ra[3] = int(ra[3]) + 1
	var dur: float = Unit.game_sec - t0 - t_fight
	var tot := 0
	var loopers := 0
	var by: Dictionary = {}
	for id in st:
		var ra: Array = st[id]
		tot += int(ra[3])
		if int(ra[3]) >= 2:
			loopers += 1
		by[ra[4]] = int(by.get(ra[4], 0)) + int(ra[3])
	var alive := 0
	for m in mine:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			alive += 1
	print("  бой с %.1f с, наблюдение %.1f с; живых своих %d из %d" % [t_fight, dur, alive, mine.size()])
	print("  ЦИКЛОВ «отошёл ≥ %.1f м — вернулся»: %d (%.2f на бойца в минуту); бойцов с ≥ 2 циклами: %d; по родам: %s" % [
		CYC, tot, float(tot) / float(maxi(st.size(), 1)) / maxf(dur, 1.0) * 60.0, loopers, str(by)])
	var nk: Array = notes.keys()
	nk.sort_custom(func(a, b): return int(notes[a]) > int(notes[b]))
	print("  в миг начала отхода:")
	for k in nk.slice(0, 10):
		print("    %4d  %s" % [int(notes[k]), k])
	print("  приказы по источникам (cmd_meter), всего ", _Opt.cmd_total, ":")
	var rep: Array = _Opt.cmd_report()
	for row in rep.slice(0, 16):
		print("    %5d  %-26s %-16s сост=%d" % [int(row[3]), String(row[0]), String(row[1]), int(row[2])])
