extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 10: ПЕШИЙ ОТРЯД ЗА КОННИЦЕЙ САМ НЕ БЕГАЕТ.
## Сейв 18.12: налётчики орды на кабанах кружат у строя, заметивший их боец
## срывал весь отряд, всадники уезжали, отряд шёл назад строиться — и так по
## кругу («отбегают, разворачиваются, снова в атаку»). Проверяется: всадники
## четыре раза проезжают в 5-6 м от стоящих мечников — с места сходит не больше
## двух бойцов; всадников, напавших на отряд, отряд бьёт; по приказу игрока
## (замок цели) отряд за всадниками идёт.
## A/B: knob=foot_no_chase_cav:0 — отряд срывается за проезжающими.
## godot --headless --path . res://qa_m19_10_foot_cav/Test.tscn -- nowait=1
const G: int = Constants.FACTION_GOBLIN

func _init() -> void:
	STAND = "qa_m19_10_foot_cav"

func _alive(us: Array) -> Array:
	var out: Array = []
	for u in us:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _cases() -> void:
	var on: bool = _Opt.foot_no_chase_cav
	print("foot_no_chase_cav = ", on)
	GameManager.truce_override = 0
	var at: Vector3 = flat_spot(90.0, 60.0) + Vector3(45, 0, 30)
	var sid: int = _squad("swordsman", P, at, 20, 5)
	var men: Array = _members(sid)
	await frames(6)
	GameManager.squad_close_ranks(sid, true)
	await gsec(3.0)
	var p0: Dictionary = {}
	var front_z: float = INF
	var cx := 0.0
	for m in men:
		p0[m] = (m as Unit).global_position
		front_z = minf(front_z, (m as Unit).global_position.z)
		cx += (m as Unit).global_position.x / float(men.size())
	# Всадники ездят вдоль фронта в 5.5 м от первой шеренги, туда и обратно
	var lane_z: float = front_z - 5.5
	var rs: int = _squad("goblin_rider", G, Vector3(cx - 26.0, 0, lane_z), 6, 6)
	var riders: Array = _members(rs)
	verdict("A0 кабаны — конница, мечники — нет", (riders[0] as Unit).is_cavalry() and not (men[0] as Unit).is_cavalry(), "")
	await frames(4)
	var far: Dictionary = {}
	var side := 1.0
	var passes := 0
	var min_gap := INF
	var t_end: float = Unit.game_sec + 60.0
	var goal := Vector3(cx + 26.0 * side, 0, lane_z)
	for r in riders:
		(r as Unit).command_move(goal + Vector3(0, 0, 0))
	while Unit.game_sec < t_end and passes < 4:
		await pf(6)
		riders = _alive(riders)
		if riders.is_empty():
			break
		var rc := Vector3.ZERO
		for r in riders:
			rc += (r as Unit).global_position / float(riders.size())
		for m in _alive(men):
			var mu := m as Unit
			far[m] = maxf(float(far.get(m, 0.0)), mu.global_position.distance_to(p0[m]))
			for r in riders:
				min_gap = minf(min_gap, mu.global_position.distance_to((r as Unit).global_position))
		if absf(rc.x - goal.x) < 5.0:
			passes += 1
			side = -side
			goal = Vector3(cx + 26.0 * side, 0, lane_z)
			for r in riders:
				(r as Unit).command_move(goal)
	var moved := 0
	var worst := 0.0
	for m in far:
		worst = maxf(worst, float(far[m]))
		if float(far[m]) >= 3.0:
			moved += 1
	print("  проездов %d, ближе всего всадник был в %.1f м; сошли с места (≥ 3 м) %d из %d, дальше всех %.1f м; отказов погони %d" % [
		passes, min_gap, moved, men.size(), worst, Unit.foot_cav_holds])
	if on:
		verdict("A1 сценарий состоялся: 4 проезда, всадники были в 4-8 м от строя", passes >= 4 and min_gap > 3.0 and min_gap < 8.0, "%d, %.1f м" % [passes, min_gap])
		verdict("A2 отряд за проезжающими не срывается (сошли ≤ 2)", moved <= 2, "%d, до %.1f м" % [moved, worst])
	else:
		verdict("A2 (ручка выкл.) отряд срывается на проезжающих (сошли ≥ 3 или дошло до свалки)", moved >= 3 or min_gap < 2.0, "%d, до %.1f м, сближение %.1f м" % [moved, worst, min_gap])
	# Всадники нападают — отряд отвечает
	riders = _alive(riders)
	if riders.is_empty():
		# Ручка выкл.: всадников перебили ещё на проезде — добираем свежих
		rs = _squad("goblin_rider", G, Vector3(cx - 20.0, 0, lane_z), 6, 6)
		riders = _members(rs)
		await frames(4)
	var hp0 := 0.0
	for r in riders:
		hp0 += (r as Unit).current_health
	var n0: int = riders.size()
	var tgt: Array = _alive(men)
	for i in range(riders.size()):
		(riders[i] as Unit).command_attack(tgt[i % tgt.size()], true)
	await gsec(14.0)
	var hp1 := 0.0
	for r in _alive(riders):
		hp1 += (r as Unit).current_health
	verdict("B1 напавших всадников отряд бьёт", hp1 < hp0 - 1.0 or _alive(riders).size() < n0, "запас %.0f → %.0f, всадников %d → %d" % [hp0, hp1, n0, _alive(riders).size()])
	# По приказу игрока (замок цели) отряд за конницей идёт
	var at2: Vector3 = at + Vector3(0, 0, 26)
	var sid2: int = _squad("swordsman", P, at2, 12, 4)
	var men2: Array = _members(sid2)
	var rs2: int = _squad("goblin_rider", G, at2 + Vector3(16, 0, 0), 3, 3)
	var r2: Array = _members(rs2)
	for r in r2:
		(r as Unit).set_tick(false)
	await frames(6)
	var q0: Dictionary = {}
	for m in men2:
		q0[m] = (m as Unit).global_position
		(m as Unit).command_attack(r2[0], true, false, true)
	await gsec(5.0)
	var went := 0
	for m in _alive(men2):
		if (m as Unit).global_position.distance_to(q0[m]) >= 3.0:
			went += 1
	verdict("C1 приказ игрока на всадника исполняется (пошли ≥ половины)", went * 2 >= men2.size(), "%d из %d" % [went, men2.size()])
