extends "res://qa_load_good/Leak.gd"

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД V0: СКОЛЬКО СТОИТ НЕВИДИМАЯ ВОЙНА (ТЗ 16.11.2026, виртуальные битвы)
## ═══════════════════════════════════════════════════════════════════════════
## Ворота проекта docs/DESIGN_2026-11-16_VIRTUAL_BATTLES.md: строить фоновый
## обсчёт, только если заморозка невидимых бойцов даёт ≥ 3 мс кадра.
## Сейв владельца → старение (ИИ живые) → камера на крепость игрока → раунды
## ЧЕРЕДОВАНИЕМ: окно «как есть» / окно «невидимые заморожены» (set_dormant:
## ни тика, ни шага, ни расталкивания — потолок выигрыша, бой при этом стоит).
## «Невидимый» = не игрок, клетка тумана не освещена ни в его точке, ни в
## PAD м вокруг, и ближе NEAR м нет ни бойца, ни постройки игрока.
## Между раундами — пауза `rest` с, чтобы размороженные снова сошлись.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_virtual/V0.tscn -- bg=1 [file=<.tts>] [age=8] [speed=3] [win=6]
##     [rounds=3] [rest=20] [pad=25] [near=45]

var _rounds := 3
var _rest := 20.0
var _pad := 25.0
var _near := 45.0

func _hidden_units() -> Array:
	var fog = main.get("fog")
	var mine_pts: PackedVector2Array = PackedVector2Array()
	for u in GameManager._live_units:
		if is_instance_valid(u) and (u as Unit) != null and (u as Unit).faction == Constants.FACTION_PLAYER \
				and not (u as Unit).is_dead():
			var p: Vector3 = (u as Unit).global_position
			mine_pts.append(Vector2(p.x, p.z))
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if is_instance_valid(b):
			var bp: Vector3 = (b as Node3D).global_position
			mine_pts.append(Vector2(bp.x, bp.z))
	# Грубая сетка точек игрока 45 м — близость без квадрата
	var cells: Dictionary = {}
	for q in mine_pts:
		cells[Vector2i(int(floor(q.x / _near)), int(floor(q.y / _near)))] = true
	var out: Array = []
	for u in GameManager._live_units:
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.is_dead() or uu.faction == Constants.FACTION_PLAYER:
			continue
		var p: Vector3 = uu.global_position
		var lit: bool = false
		for o in [Vector2.ZERO, Vector2(_pad, 0), Vector2(-_pad, 0), Vector2(0, _pad), Vector2(0, -_pad)]:
			if fog != null and fog.is_lit(p.x + o.x, p.z + o.y):
				lit = true
				break
		if lit:
			continue
		var c := Vector2i(int(floor(p.x / _near)), int(floor(p.z / _near)))
		var near := false
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				if cells.has(c + Vector2i(dx, dz)):
					near = true
		if near:
			continue
		out.append(uu)
	return out

func _describe(hid: Array) -> String:
	var by := {}
	var act := 0; var atk := 0; var dorm := 0
	for u in hid:
		var uu := u as Unit
		by[uu.faction] = int(by.get(uu.faction, 0)) + 1
		if uu.dormant:
			dorm += 1
		elif uu.state == Unit.State.ATTACKING:
			atk += 1; act += 1
		elif uu.state == Unit.State.MOVING:
			act += 1
	return "невидимых %d (по сторонам %s): бьются %d, идут %d, стоят %d, уже спят %d" % [
		hid.size(), str(by), atk, act - atk, hid.size() - act - dorm, dorm]

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("rounds="): _rounds = int(s.substr(7))
		elif s.begins_with("rest="): _rest = float(s.substr(5))
		elif s.begins_with("pad="): _pad = float(s.substr(4))
		elif s.begins_with("near="): _near = float(s.substr(5))
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	await _boot(st)
	var cam := main.get("_camera") as RTSCamera
	# Камера — на крепость игрока: «сижу на базе и строю экономику»
	var home := Vector3.ZERO
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		if b is Castle:
			home = (b as Node3D).global_position
			break
	if cam != null:
		cam.jump_to(home, 60.0)
	print("сейв %s; камера на базе игрока %s; старим %.0f мин на ×%.0f" % [_file, str(home), _age_min, _speed])
	await _window("═════ 0. сразу после загрузки ═════")
	Engine.time_scale = _speed
	var g0: float = Unit.game_sec
	var note: float = g0 + 120.0
	while Unit.game_sec - g0 < _age_min * 60.0:
		await get_tree().process_frame
		if Unit.game_sec >= note:
			note += 120.0
			print("  +%4.0f с: к/с %3.0f | %s | %s" % [Unit.game_sec - g0, Engine.get_frames_per_second(),
				_activity(), _describe(_hidden_units())])
	Engine.time_scale = 1.0
	await frames(120)
	var sa := {}
	var sb := {}
	var n_frozen := 0
	for r in range(_rounds):
		var hid: Array = _hidden_units()
		print("\n── раунд %d: %s" % [r + 1, _describe(hid)])
		var a: Dictionary = await _window("  A. как есть")
		# Замораживаем только тех, кто не спал сам
		var frozen: Array = []
		for u in hid:
			if is_instance_valid(u) and not (u as Unit).is_dead() and not (u as Unit).dormant:
				(u as Unit).set_dormant(true)
				frozen.append(u)
		n_frozen += frozen.size()
		await frames(20)
		var b: Dictionary = await _window("  B. невидимые заморожены (%d бойцов)" % frozen.size())
		var woke := 0
		for u in frozen:
			if is_instance_valid(u) and not (u as Unit).is_dead():
				if not (u as Unit).dormant:
					woke += 1
				(u as Unit).set_dormant(false)
		print("    за окно B мозги сторон разбудили %d из %d" % [woke, frozen.size()])
		for k in ["frame", "phys", "proc", "post", "med"]:
			sa[k] = float(sa.get(k, 0.0)) + float(a[k])
			sb[k] = float(sb.get(k, 0.0)) + float(b[k])
		sa["tick"] = float(sa.get("tick", 0.0)) + float(a.get("tick", 0.0))
		if r < _rounds - 1:
			var t0 := Time.get_ticks_usec()
			while (Time.get_ticks_usec() - t0) < int(_rest * 1e6):
				await get_tree().process_frame
	var n: float = float(_rounds)
	print("\n═════ ИТОГ V0 (среднее по %d раундам, заморожено в среднем %d бойцов) ═════" % [_rounds, int(float(n_frozen) / n)])
	for k in ["frame", "med", "phys", "proc", "post"]:
		print("  %-6s как есть %6.2f мс → заморожены %6.2f мс  (выигрыш %+.2f мс)" % [
			k, sa[k] / n, sb[k] / n, (sa[k] - sb[k]) / n])
	var gain: float = (sa["frame"] - sb["frame"]) / n
	print("  к/с: %.1f → %.1f" % [1000.0 / (sa["frame"] / n), 1000.0 / (sb["frame"] / n)])
	print("  ВОРОТА V0 (выигрыш ≥ 3 мс кадра): %s — %.2f мс" % ["ПРОЙДЕНЫ" if gain >= 3.0 else "НЕ ПРОЙДЕНЫ", gain])
	get_tree().quit(0)
