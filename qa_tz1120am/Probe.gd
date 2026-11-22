extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: [A] ВСЕЙ АРМИЕЙ НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 20.11.2026, четвёртое письмо, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
## Грузит файл сейва (читает напрямую, в слоты не пишет), даёт [A] всем боевым
## отрядам игрока не дальше near м от чужих — каждому к ближайшему чужому + 20 м
## (как игрок тянет армию вперёд). Каждые 2 с печатает:
##   стоят        — бойцы MOVING, сдвинувшиеся < 0.3 м за 2 с («бег на месте»),
##                  из них у золота (≤ 4 м от куска золотой жилы) и у ствола;
##   тыл          — рукопашные бойцы отряда в бою дальше 9 м от ближайшего чужого и не идущие;
##   назад        — стрелки, у которых цель — бегущий в панике позади курса;
##   метания      — бойцы со сменой знака хода по курсу ≥ 3 раз за окно 6 с;
##   «Защита»     — отрядов в «Защите» под [A].
##   godot --headless --path . res://qa_tz1120am/Probe.tscn -- [file=<.tts>] [sec=60] [near=80] [knob=…]

const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var main = null
var _file := "E:/Games/_tts_saves_backup_1120b/save_2.tts"
var _sec := 60.0
var _near := 80.0

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="): _file = s.substr(5)
		elif s.begins_with("sec="): _sec = float(s.substr(4))
		elif s.begins_with("near="): _near = float(s.substr(5))
	var dog := Timer.new()
	dog.wait_time = 1500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	call_deferred("_run")

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d as Dictionary if typeof(d) == TYPE_DICTIONARY else {}

func _alive_of(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).is_inside_tree():
			out.append(m)
	return out

var _fg: Dictionary = {}
func _grid_build() -> void:
	_fg.clear()
	for u in GameManager._live_units:
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.is_dead() or uu.faction == Constants.FACTION_PLAYER or uu.dormant or uu.garrisoned:
			continue
		var p: Vector3 = uu.global_position
		var k := Vector2i(int(floor(p.x / 8.0)), int(floor(p.z / 8.0)))
		if not _fg.has(k):
			_fg[k] = []
		(_fg[k] as Array).append(uu)

func _nearest_foe(p: Vector3, lim: float = 96.0) -> Unit:
	var c := Vector2i(int(floor(p.x / 8.0)), int(floor(p.z / 8.0)))
	var best: Unit = null
	var bd := INF
	var rings: int = int(ceil(lim / 8.0))
	for r in range(rings + 1):
		if best != null and float(r - 1) * 8.0 > bd:
			break
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cell: Variant = _fg.get(c + Vector2i(dx, dz))
				if cell == null:
					continue
				for f in (cell as Array):
					if not is_instance_valid(f) or (f as Unit).is_dead():
						continue
					var fp: Vector3 = (f as Unit).global_position
					var d: float = Vector2(fp.x - p.x, fp.z - p.z).length()
					if d < bd:
						bd = d
						best = f
	return best

var _gold: Array = []
func _near_gold(p: Vector3) -> bool:
	for g in _gold:
		if Vector2((g as Vector3).x - p.x, (g as Vector3).z - p.z).length() <= 4.0:
			return true
	return false

func _run() -> void:
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(60)
	for rn in get_tree().get_nodes_in_group("resource_nodes"):
		if is_instance_valid(rn) and int(rn.get("resource_type")) == Constants.RESOURCE_GOLD:
			_gold.append((rn as Node3D).global_position)
	print("\n═════ сейв %s: бойцов %d, отрядов %d, время %.0f с, кусков золота %d ═════" % [
		_file.get_file(), GameManager._live_units.size(), GameManager.squads.size(), Unit.game_sec, _gold.size()])
	_grid_build()
	var sm = main.selection_manager
	var sc = sm.squad_commander()
	var sids: Array = []
	var def_n := 0
	for k in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[k]
		if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER:
			continue
		var al: Array = _alive_of(int(k))
		if al.is_empty() or not (al[0] as Unit).is_combatant() or (al[0] as Unit).garrisoned:
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(int(k))
		if c2 == Vector2.INF:
			continue
		var nf: Unit = _nearest_foe(Vector3(c2.x, 0, c2.y), 200.0)
		if nf == null or Vector2(nf.global_position.x - c2.x, nf.global_position.z - c2.y).length() > _near:
			continue
		sids.append(int(k))
		if String((al[0] as Unit).stance) == _UCfg.STANCE_DEFENSE:
			def_n += 1
	print("── отрядов игрока у врага (%.0f м): %d, из них в «Защите» %d ──" % [_near, sids.size(), def_n])
	var course: Dictionary = {}
	for sid in sids:
		var c2: Vector2 = GameManager.squad_centre_xz(sid)
		var cp := Vector3(c2.x, 0, c2.y)
		var nf: Unit = _nearest_foe(cp, 200.0)
		var to: Vector3 = nf.global_position - cp
		to.y = 0.0
		var dest: Vector3 = cp + to.normalized() * (to.length() + 20.0)
		course[sid] = to.normalized()
		sm.selected_units = _alive_of(sid)
		GameManager.on_selection_changed(sm.selected_units)
		sm.order_at_world(dest, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	await pframes(2)
	var def_after := 0
	for sid in sids:
		var al: Array = _alive_of(sid)
		if not al.is_empty() and String((al[0] as Unit).stance) == _UCfg.STANCE_DEFENSE:
			def_after += 1
	print("  [A] роздан %d отрядам; в «Защите» после клика %d" % [sids.size(), def_after])
	var prev: Dictionary = {}
	var hist: Dictionary = {}      # iid -> [последний знак, PackedInt32Array времён смены]
	var t0: float = Unit.game_sec
	var nxt: float = t0 + 2.0
	var tot_stuck := 0.0
	var tot_gold := 0.0
	var tot_tail := 0.0
	var tot_back := 0.0
	var tot_flip := 0.0
	var samples := 0
	while Unit.game_sec - t0 < _sec:
		await get_tree().physics_frame
		if Unit.game_sec < nxt:
			continue
		nxt += 2.0
		_grid_build()
		var stuck := 0; var stuck_gold := 0; var tail := 0; var back := 0; var flip := 0; var men := 0; var am_n := 0
		for sid in sids:
			var al: Array = _alive_of(sid)
			if al.is_empty():
				continue
			if sc.is_attack_moving(sid):
				am_n += 1
			var cv: Vector3 = course[sid]
			var fighting := false
			for m in al:
				var u := m as Unit
				var tt = u.attack_target
				if u.state == Unit.State.ATTACKING and tt != null and is_instance_valid(tt) \
						and u.global_position.distance_to((tt as Node3D).global_position) <= u.attack_range + 1.0:
					fighting = true
					break
			for m in al:
				var u := m as Unit
				men += 1
				var iid: int = u.get_instance_id()
				var p: Vector3 = u.global_position
				var p0: Variant = prev.get(iid)
				prev[iid] = p
				if p0 != null:
					var dv: Vector3 = p - (p0 as Vector3)
					dv.y = 0.0
					if u.state == Unit.State.MOVING and dv.length() < 0.3:
						stuck += 1
						if _near_gold(p):
							stuck_gold += 1
					var pr: float = dv.dot(cv)
					var sg: int = 1 if pr > 0.4 else (-1 if pr < -0.4 else 0)
					var h: Variant = hist.get(iid)
					if h == null:
						hist[iid] = [sg, []]
					elif sg != 0:
						var ha: Array = h
						if int(ha[0]) != 0 and sg != int(ha[0]):
							(ha[1] as Array).append(Unit.game_sec)
						ha[0] = sg
						var keep: Array = []
						for tq in (ha[1] as Array):
							if Unit.game_sec - float(tq) <= 6.5:
								keep.append(tq)
						ha[1] = keep
						if keep.size() >= 3:
							flip += 1
				if fighting and u.state != Unit.State.MOVING and not u.ranged_kind():
					var nf: Unit = _nearest_foe(p, 40.0)
					if nf == null or Vector2(nf.global_position.x - p.x, nf.global_position.z - p.z).length() > 9.0:
						tail += 1
				if u.ranged_kind():
					var tg = u.attack_target
					if tg != null and is_instance_valid(tg) and tg is Unit and (tg as Unit).is_panicked() \
							and ((tg as Unit).global_position - p).dot(cv) < 0.0:
						back += 1
		samples += 1
		tot_stuck += stuck; tot_gold += stuck_gold; tot_tail += tail; tot_back += back; tot_flip += flip
		print("  %4.0f с | бойцов %4d, [A] у %2d отр | стоят на ходу %3d (у золота %2d) | тыл без дела %3d | стрелков с бегущим позади в цели %2d | метались %3d" % [
			Unit.game_sec - t0, men, am_n, stuck, stuck_gold, tail, back, flip])
	var n: float = maxf(float(samples), 1.0)
	print("\n═════ ИТОГ: средние за замер — стоят на ходу %.1f (у золота %.1f), тыл без дела %.1f, стрелков за бегущими позади %.1f, метались %.1f; отказов «бегущий» %d, защит снято %d ═════" % [
		tot_stuck / n, tot_gold / n, tot_tail / n, tot_back / n, tot_flip / n,
		int(sc.get("panic_skips")) if "panic_skips" in sc else -1, int(sc.get("defense_drops")) if "defense_drops" in sc else -1])
	get_tree().quit(0)
