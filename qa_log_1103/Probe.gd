extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД ПАРТИИ 03.11.2026 (пятое письмо): автосейв → живая партия
## ═══════════════════════════════════════════════════════════════════════════
## Грузит user://autosave.tts (или -- save=<путь>), снимает автосейв и каждые
## WIN секунд печатает: тик армии (tick_meter), вызволения по сторонам, а по
## каждому отряду красных/орды в поле — сколько бойцов идут в НЕПРОХОДИМУЮ
## точку (move_target / post_pos в лесу), состояния и центр.
## Вердиктов нет. Запуск:
##   godot --headless --path . res://qa_log_1103/Probe.tscn -- minutes=4

const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var minutes: float = 4.0
var win: float = 10.0
var save_path: String = ""
var map_at: Vector3 = Vector3.INF
var map_r: float = 40.0
var assault: bool = false
var quiet: bool = false
var sysm: bool = false
var nopeace: bool = false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="): minutes = float(s.substr(8))
		elif s.begins_with("win="): win = float(s.substr(4))
		elif s.begins_with("save="): save_path = s.substr(5)
		elif s == "assault=1": assault = true
		elif s == "quiet=1": quiet = true
		elif s == "sys=1": sysm = true
		elif s == "nopeace=1": nopeace = true
		elif s.begins_with("map="):
			var pp: PackedStringArray = s.substr(4).split(",")
			map_at = Vector3(float(pp[0]), 0.0, float(pp[1]))
			if pp.size() > 2: map_r = float(pp[2])
	call_deferred("_run")

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _load() -> Dictionary:
	var p: String = save_path if save_path != "" else "user://autosave.tts"
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {"__error": "нет файла " + p}
	if f.get_32() != _Save.MAGIC:
		return {"__error": "не сейв"}
	f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d if d is Dictionary else {"__error": "битый"}

func _run() -> void:
	var st: Dictionary = _load()
	if st.has("__error"):
		print("ЗОНД: ", st["__error"]); get_tree().quit(); return
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	if main.get("autosave") != null and is_instance_valid(main.autosave):
		main.autosave.set_process(false)
		main.autosave.set_physics_process(false)
	var pc = null
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle and (b as Castle).is_stronghold():
			pc = b
	print("ЗОНД: загружено, часы %.1f, база игрока %s" % [float(main.get("_match_clock")),
		str((pc as Node3D).global_position) if pc != null else "?"])
	if map_at.is_finite():
		_dump_map()
	if assault:
		# Орда и дикие сняты: меряется штурм красных через лесной проход
		for u0 in get_tree().get_nodes_in_group("all_units"):
			if u0 is Unit and not (u0 as Unit).is_dead() and (u0 as Unit).faction == Constants.FACTION_GOBLIN:
				(u0 as Unit).take_damage(1.0e12)
		if main.get("goblin_ai") != null:
			main.goblin_ai.set_process(false)
		await pframes(4)
		var ai = main.enemy_ai
		# После загрузки ИИ заново в мирной фазе (сейв её не хранит) — снять
		ai._peace_over = true
		ai.retaliation_target = (pc as Node3D).global_position if pc != null else Vector3(-178, 0, -86)
		ai.retaliation_until = float(ai.clock) + minutes * 60.0 + 60.0
		print("ЗОНД: штурм красных на %s" % str(ai.retaliation_target))
	if nopeace and main.enemy_ai != null:
		main.enemy_ai._peace_over = true
	_Opt.sys_meter = sysm
	var t_end: float = minutes * 60.0
	var t := 0.0
	var u0: Dictionary = {}
	while t < t_end:
		_Opt.tick_reset()
		_Opt.tick_meter = true
		_Opt.sys_reset()
		var un0: Array = _unstuck_by_fac()
		var w0: int = Time.get_ticks_usec()
		var fr := 0
		while fr < int(win * 60.0):
			await get_tree().physics_frame
			fr += 1
		var wall: float = float(Time.get_ticks_usec() - w0) / 1000.0 / float(fr)
		_Opt.tick_meter = false
		t += win
		print("\n── t=%.0f  клок %.1f  тик армии %.2f мс  стена физкадра %.2f мс  живых %d" % [t,
			float(main.get("_match_clock")), _Opt.tick_ms(), wall, GameManager.active_units()])
		if sysm:
			var line := "   подсистемы, мс/физкадр (макс мс):"
			for r in _Opt.sys_report():
				if int(r[1]) > fr * 20:
					line += "  %s %.2f (%.1f)" % [String(r[0]), float(r[1]) / 1000.0 / float(fr), float(r[2]) / 1000.0]
			print(line)
			var units: Dictionary = {}
			for u in get_tree().get_nodes_in_group("all_units"):
				if u is Unit and not (u as Unit).is_dead():
					var k: String = "f%d %s" % [(u as Unit).faction, Unit.State.keys()[(u as Unit).state]]
					units[k] = int(units.get(k, 0)) + 1
			print("   состав: ", units, "  тел ", GameManager.corpses.call("count") if GameManager.corpses.has_method("count") else -1)
		_report_squads()
	get_tree().quit()

var _unst_seen: int = 0
func _unstuck_by_fac() -> Array:
	return [Unit.unstuck_total]

func _report_squads() -> void:
	var ev: Array = GameManager.tm_events
	var by := {}
	for i in range(_unst_seen, ev.size()):
		var e: Array = ev[i]
		if String(e[1]) == "unstuck" or String(e[1]) == "unstuck_giveup":
			var d: Dictionary = e[2]
			var k: String = "%s f%d %s" % [String(e[1]), int(d.get("fac", -1)), String(d.get("type", ""))]
			by[k] = int(by.get(k, 0)) + 1
	_unst_seen = ev.size()
	print("   вызволения: ", by)
	if assault:
		var tgt: Vector3 = main.enemy_ai.retaliation_target
		var near := 0
		var mid := 0
		var far := 0
		var sq_near := {}
		for u in get_tree().get_nodes_in_group("enemy_units"):
			if u is Unit and not (u as Unit).is_dead() and not (u as Unit).garrisoned and not (u is Worker):
				var dd: float = Vector2((u as Unit).position.x - tgt.x, (u as Unit).position.z - tgt.z).length()
				if dd < 40.0:
					near += 1
					sq_near[(u as Unit).squad_id] = true
				elif dd < 90.0: mid += 1
				else: far += 1
		print("   красные у базы игрока (<40 м) %d в %d отрядах, на подступе %d, далеко %d, сдвигов строя %d, затор вместо вызволения %d" % [
			near, sq_near.size(), mid, far, GameManager.fit_open_shifts, Unit.unstick_crowd_skips])
	if quiet:
		return
	for sid in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[sid]
		var fac: int = int(sq["faction"])
		if fac != Constants.FACTION_ENEMY and fac != Constants.FACTION_GOBLIN:
			continue
		var men: Array = sq["members"]
		var n := 0
		var mv := 0
		var bad_mt := 0
		var bad_post := 0
		var atk := 0
		var stc := {}
		var cx := 0.0
		var cz := 0.0
		for m in men:
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u.is_dead() or u.garrisoned:
				continue
			n += 1
			cx += u.position.x
			cz += u.position.z
			var sn: String = Unit.State.keys()[u.state]
			stc[sn] = int(stc.get(sn, 0)) + 1
			if u.state == Unit.State.MOVING and u.move_target != Vector3.ZERO \
					and not GameManager.is_passable(u.move_target.x, u.move_target.z):
				bad_mt += 1
			if u.post_pos != Vector3.ZERO and not GameManager.is_passable(u.post_pos.x, u.post_pos.z):
				bad_post += 1
		if n == 0:
			continue
		cx /= n; cz /= n
		# Только активные: кто-то идёт/дерётся или есть точки в лесу
		if stc.get("MOVING", 0) == 0 and stc.get("ATTACKING", 0) == 0 and bad_post == 0:
			continue
		print("   отряд %d %s f%d n=%d у (%.0f, %.0f) %s  в лес: ход %d пост %d" % [sid,
			String(sq["type"]), fac, n, cx, cz, str(stc), bad_mt, bad_post])

## Карта проходимости клетками 2 м: '#' — непроходимо (лес/вода), 'B' — здание
## игрока, 'b' — красного, '.' — проходимо. Север (−Z) вверху
func _dump_map() -> void:
	var bpos: Array = []
	for b in get_tree().get_nodes_in_group("all_buildings"):
		if b is Building and not (b as Building).is_dead():
			bpos.append(b)
	print("КАРТА вокруг %s r=%.0f (x слева направо, z сверху вниз)" % [str(map_at), map_r])
	var z := map_at.z - map_r
	while z <= map_at.z + map_r:
		var line := "%5.0f " % z
		var x := map_at.x - map_r
		while x <= map_at.x + map_r:
			var ch := "."
			if not GameManager.is_passable(x, z):
				ch = "#"
			for b in bpos:
				var bb := b as Building
				if absf(bb.global_position.x - x) < 1.0 and absf(bb.global_position.z - z) < 1.0:
					ch = "B" if bb.faction == Constants.FACTION_PLAYER else ("b" if bb.faction == Constants.FACTION_ENEMY else "n")
			line += ch
			x += 2.0
		print(line)
		z += 2.0
