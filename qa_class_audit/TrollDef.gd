extends Node
## ═════════════════════════════════════════════════════════════════════════════
## ЗОНД ТЗ 19.11.2026: копейщики в «Защите» против тролля — 1, 2, 3, 4, 5 отрядов
## по очереди (ПКМ игрока всеми отрядами по троллю). Для каждого состава:
##   • угловое распределение копейщиков в 6 м вокруг тролля (секторы по 45°,
##     сколько занято) — «делят пространство», а не «60 на 60 кучей»;
##   • отрыв краёв: доля бойцов дальше 4 м от разметки своего отряда и
##     наибольший разброс отряда (поперёк) против начального;
##   • смешение отрядов: доля бойцов, чей ближайший сосед — из ЧУЖОГО отряда;
##   • приказы/смены цели/перебор (>10 за 5 с), тик GDScript по родам;
##   • время до гибели тролля, потери.
## Тролль бессмертен на время окна (hp поднят), чтобы мерить устойчивое кольцо.
## Запуск: godot --headless --path . res://qa_class_audit/TrollDef.tscn [-- sec=25 men=30]

const P := Constants.FACTION_PLAYER
const _Opt := preload("res://scripts/perf_config.gd")
var main = null

func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with(k + "="):
			return s.substr(k.length() + 1)
	return d

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: зонд завис")
		get_tree().quit(2))

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _purge(at: Vector3, r: float) -> void:
	for u in GameManager._live_units.duplicate():
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead() \
				and (u as Unit).global_position.distance_to(at) < r:
			(u as Unit).take_damage(1e12)
	for _i in range(3):
		await get_tree().physics_frame

func _run() -> void:
	_Opt.cmd_meter = true
	_Opt.scan_meter = true
	_Opt.class_meter = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	var at := Vector3(main.PLAYER_BASE_ANCHOR.x + 60.0, 0.0, main.PLAYER_BASE_ANCHOR.z + 60.0)
	main._clear_area_of_resources(at, 70.0)
	var men: int = int(_arg("men", "30"))
	var sec: float = float(_arg("sec", "25"))
	var rows: Array = []
	for nsq in [1, 2, 3, 4, 5]:
		await _purge(at, 300.0)
		var troll := _spawn("troll", Constants.FACTION_GOBLIN, at + Vector3(0.0, 0.0, 14.0))
		troll.max_health *= 50.0
		troll.current_health = troll.max_health
		troll.set_tick(false)          # стоит на месте: меряем кольцо, а не погоню
		var squads: Array = []
		for i in range(nsq):
			var sid: int = GameManager.new_squad(P, "spearman")
			var base := at + Vector3((float(i) - float(nsq - 1) * 0.5) * 9.5, 0.0, -6.0)
			var list: Array = []
			for j in range(men):
				var u := _spawn("spearman", P, base + Vector3((float(j % 10) - 4.5) * 0.8, 0.0, -float(j / 10) * 0.8))
				GameManager.add_to_squad(sid, u)
				u.set_stance("defense")
				list.append(u)
			squads.append([sid, list])
		for _i in range(5):
			await get_tree().physics_frame
		_Opt.cmd_reset()
		_Opt.class_reset()
		Unit.tgt_reset()
		var spam0: int = GameManager.probes.tgt_spam_units
		for sq in squads:
			for u in sq[1]:
				(u as Unit).command_attack(troll, true, false, true)
		var t0: int = Unit.game_ms()
		var worst_far: float = 0.0
		var samples := 0
		var sum_sect := 0.0
		var sum_far := 0.0
		var sum_mix := 0.0
		var sum_ring := 0.0
		while float(Unit.game_ms() - t0) / 1000.0 < sec:
			await get_tree().physics_frame
			if Unit.game_ms() - t0 < 6000 or (Unit.game_ms() - t0) % 1000 > 20:
				continue
			# Замер раз в ~1 с после 6 с подхода
			var tp: Vector3 = troll.global_position
			var sect: Dictionary = {}
			var ring := 0
			var far := 0
			var mix := 0
			var tot := 0
			var pts: Array = []
			for sq in squads:
				for u in sq[1]:
					if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
						continue
					pts.append(u)
			for u in pts:
				var uu := u as Unit
				var p: Vector3 = uu.global_position
				tot += 1
				var dx: float = p.x - tp.x
				var dz: float = p.z - tp.z
				var d: float = sqrt(dx * dx + dz * dz)
				if d < 6.0:
					ring += 1
					sect[int(floor((atan2(dz, dx) + PI) / (PI / 4.0))) % 8] = true
				# отрыв края: дальше STRAY_M от медианы СВОЕГО отряда (коробка 30
				# бойцов 10×3 даёт до ~5 м от центра до угла)
				var c2: Vector2 = GameManager.squad_centre_xz(uu.squad_id)
				var off: float = Vector2(p.x - c2.x, p.z - c2.y).length() if c2.is_finite() else 0.0
				if off > 7.0:
					far += 1
				worst_far = maxf(worst_far, off)
				# ближайший сосед — из чужого отряда?
				var best: float = 1e9
				var bs: int = -1
				for v in pts:
					if v == u:
						continue
					var q: Vector3 = (v as Unit).global_position
					var dd: float = (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z)
					if dd < best:
						best = dd
						bs = (v as Unit).squad_id
				if bs >= 0 and bs != uu.squad_id:
					mix += 1
			samples += 1
			sum_sect += float(sect.size())
			sum_ring += float(ring)
			sum_far += float(far) / float(maxi(tot, 1))
			sum_mix += float(mix) / float(maxi(tot, 1))
		var alive := 0
		for sq in squads:
			for u in sq[1]:
				if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
					alive += 1
		var cls_ms := 0.0
		var cls_us := 0.0
		for r in _Opt.class_report():
			if String(r[0]) == "spearman":
				cls_ms = float(r[1])
				cls_us = float(r[2])
		var row := [nsq, sum_sect / maxf(samples, 1), sum_ring / maxf(samples, 1), 100.0 * sum_far / maxf(samples, 1),
			worst_far, 100.0 * sum_mix / maxf(samples, 1), _Opt.cmd_total, Unit.tgt_switches, Unit.tgt_flipflops,
			GameManager.probes.tgt_spam_units - spam0, cls_ms, cls_us, alive, nsq * men]
		rows.append(row)
		print("  отрядов %d: секторов занято %.1f из 8, у тролля (6 м) %.0f, дальше 7 м от центра отряда %.1f %% (худший %.1f м), сосед из чужого отряда %.1f %%, приказов %d, смен цели %d, качелей %d, перебор %d, тик копейщика %.2f мс/кадр (%.1f мкс), живы %d из %d" % row)
		troll.take_damage(1e12)
	print("\n═════ КОПЕЙЩИКИ В «ЗАЩИТЕ» ПРОТИВ ТРОЛЛЯ (1-5 отрядов) ═════")
	var bad := 0
	for r in rows:
		var ok_spam: bool = int(r[9]) == 0
		var ok_far: bool = float(r[3]) < 10.0
		print("  %d отр.: секторов %.1f, отрыв %.1f %%, смешение %.1f %%, перебор %d — %s" % [r[0], r[1], r[3], r[5], r[9],
			"ПРОШЛО" if ok_spam and ok_far else "НЕ ПРОШЛО"])
		if not (ok_spam and ok_far):
			bad += 1
	print("  провалов: %d" % bad)
	get_tree().quit()
