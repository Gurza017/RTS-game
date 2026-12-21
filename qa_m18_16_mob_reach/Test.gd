extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 16: ДОБОР ОБЩЕЙ ЦЕЛИ НЕ ДЁРГАЕТ ИДУЩЕГО МАРШЕМ
## (ручка mob_reach_only). Добор (SquadFocus._mobilize → squad_attack_squad,
## forced=false) выдавал идущему бойцу цель за длиной оружия; тот её бросал и
## возобновлял марш полным приказом хода — и так каждые 1.5 с.
## A — правило: идущему без досягаемости цель не выдаётся (A/B: без ручки —
##     выдаётся, бросается, марш возобновляется);
## B — границы правила: достающий, принудительный приказ и стоящий отряд — как прежде;
## C — живой бой: отряд, идущий маршем в чужой строй, вступает в бой не хуже
##     (серия чередованием; саму петлю лобовой бой не воспроизводит — её мерит A
##     и зонд qa_m18_saves/Probe ord=1 на сейвах).
## godot --headless --path . res://qa_m18_16_mob_reach/Test.tscn -- nowait=1
const N := 30
const COLS := 10

func _init() -> void:
	STAND = "qa_m18_16_mob_reach"

func _kill_all(sids: Array) -> void:
	for sid in sids:
		for u in _members(int(sid)):
			(u as Node).queue_free()
	await pf(6)

func _count(sid: int, st: int) -> int:
	var n := 0
	for u in _members(sid):
		if (u as Unit).state == st:
			n += 1
	return n

## Отряд игрока идёт маршем вдоль x; замок приказа игрока снят (как у долгого марша)
func _marchers(at: Vector3, far: float) -> int:
	var sid: int = GameManager.new_squad(P, "spearman")
	for i in N:
		GameManager.add_to_squad(sid, _unit("spearman", P, at + Vector3(float(i / COLS) * 0.58, 0, float(i % COLS) * 0.58)))
	await pf(6)
	_select(_members(sid))
	main.selection_manager.order_at_world(at + Vector3(far, 0, 2.6), false)
	for k in range(120):
		await pf(1)
		if _count(sid, Unit.State.MOVING) >= N:
			break
	for u in _members(sid):
		(u as Unit)._move_lock = 0.0
	return sid

func _foes(at: Vector3, n: int, frozen: bool, kind: String = "warrior") -> int:
	var fs: int = GameManager.new_squad(E, kind)
	for i in n:
		var w: Unit = _unit(kind, E, at + Vector3(float(i % 6) * 0.7, 0, float(i / 6) * 0.7))
		GameManager.add_to_squad(fs, w)
		if frozen:
			w.set_tick(false)
	return fs

## Одна раздача добора идущему отряду мимо стоящего в 9 м чужого
func _deal(spot: Vector3, on: bool) -> Dictionary:
	_Opt.mob_reach_only = on
	var sid: int = await _marchers(spot + Vector3(4, 0, 4), 45.0)
	var fs: int = _foes(spot + Vector3(14, 0, 19), 12, true)
	await pf(4)
	var moving0: int = _count(sid, Unit.State.MOVING)
	var pend := 0
	for u in _members(sid):
		if (u as Unit)._march_pending:
			pend += 1
	_Opt.cmd_un[0] = 0
	var d0: int = Unit.tgt_drop_n
	var sk0: int = GameManager.mob_reach_skips
	var n: int = GameManager.squad_attack_squad(sid, fs, false)
	var atk_now: int = _count(sid, Unit.State.ATTACKING)
	await gsec(0.8)
	var res := {"n": n, "moving0": moving0, "pend": pend, "atk_now": atk_now, "drops": Unit.tgt_drop_n - d0,
		"resumes": int(_Opt.cmd_un[0]), "skips": GameManager.mob_reach_skips - sk0, "moving1": _count(sid, Unit.State.MOVING)}
	await _kill_all([sid, fs])
	return res

## Живой бой: марш прямо в стоящий чужой отряд (чужие живые, бьются)
func _fight(spot: Vector3, on: bool) -> Dictionary:
	_Opt.mob_reach_only = on
	var sid: int = await _marchers(spot + Vector3(4, 0, 8), 45.0)
	var fs: int = _foes(spot + Vector3(20, 0, 8), 12, false, "spearman")
	var foes0: int = _members(fs).size()
	_Opt.cmd_un[0] = 0
	var a0: int = Unit.atk_orders_n
	var d0: int = Unit.tgt_drop_n
	var k0: int = GameManager.mob_reach_skips
	var t0: float = Unit.game_sec
	var first_hit := -1.0
	var peak_atk := 0
	while Unit.game_sec - t0 < 40.0:
		await pf(10)
		for u in _members(sid):
			(u as Unit)._move_lock = 0.0
		peak_atk = maxi(peak_atk, _count(sid, Unit.State.ATTACKING))
		if first_hit < 0.0 and _members(fs).size() < foes0:
			first_hit = Unit.game_sec - t0
		if _members(fs).is_empty():
			break
	var res := {"foes_dead": foes0 - _members(fs).size(), "foes0": foes0, "own": _members(sid).size(), "sec": Unit.game_sec - t0,
		"first": first_hit, "peak": peak_atk, "atk": Unit.atk_orders_n - a0, "drops": Unit.tgt_drop_n - d0, "resumes": int(_Opt.cmd_un[0]), "skips": GameManager.mob_reach_skips - k0}
	await _kill_all([sid, fs])
	return res

func _cases() -> void:
	var spot: Vector3 = flat_spot(70.0, 36.0)
	verdict("0 ровная площадка 70×36 м нашлась", spot.is_finite(), "")
	if not spot.is_finite():
		return
	var saved: bool = _Opt.mob_reach_only
	var saved_p: bool = _Opt.cmd_atk_probe
	_Opt.cmd_atk_probe = true      # счётчик возобновлений марша (cmd_un[0])
	print("\n═════ A. Добор идущему мимо отряду (чужой стоит в 9 м от пути) ═════")
	var a: Dictionary = await _deal(spot, true)
	var b: Dictionary = await _deal(spot, false)
	print("  с правкой: выдано %d, пропущено %d, сбросов цели %d, возобновлений марша %d | без: выдано %d, сразу в ATTACKING %d, сбросов %d, возобновлений %d" % [
		int(a["n"]), int(a["skips"]), int(a["drops"]), int(a["resumes"]), int(b["n"]), int(b["atk_now"]), int(b["drops"]), int(b["resumes"])])
	verdict("A0 отряд идёт маршем, приказ незакончен (оба прогона)", int(a["moving0"]) == N and int(a["pend"]) == N and int(b["moving0"]) == N,
		"идут %d и %d из %d, с незаконченным маршем %d" % [int(a["moving0"]), int(b["moving0"]), N, int(a["pend"])])
	verdict("A1 идущему цель за длиной оружия не выдаётся", int(a["n"]) == 0 and int(a["skips"]) >= N * 8 / 10, "выдано %d, пропущено %d" % [int(a["n"]), int(a["skips"])])
	verdict("A2 никто не сошёл с марша и цель не бросал", int(a["moving1"]) == N and int(a["drops"]) == 0 and int(a["resumes"]) == 0,
		"идут %d, сбросов %d, возобновлений %d" % [int(a["moving1"]), int(a["drops"]), int(a["resumes"])])
	verdict("A3 A/B: без ручки цель выдана, брошена и марш возобновлён (не меньше половины отряда)", int(b["n"]) >= N * 8 / 10 and int(b["drops"]) >= N / 2 and int(b["resumes"]) >= N / 2,
		"выдано %d, сбросов %d, возобновлений %d" % [int(b["n"]), int(b["drops"]), int(b["resumes"])])
	print("\n═════ B. Границы правила (ручка включена) ═════")
	_Opt.mob_reach_only = true
	# B1: чужой вплотную перед строем — достающие получают цель
	var sid: int = await _marchers(spot + Vector3(4, 0, 4), 45.0)
	var lead := Vector3.ZERO
	for u in _members(sid):
		if (u as Unit).position.x > lead.x or lead == Vector3.ZERO:
			lead = (u as Unit).position
	var fs: int = _foes(Vector3(lead.x + 1.6, 0, lead.z - 1.5), 6, true)
	await pf(2)
	var n1: int = GameManager.squad_attack_squad(sid, fs, false)
	verdict("B1 достающий до чужого цель получает", n1 >= 1 and n1 < N, "выдано %d из %d" % [n1, N])
	await _kill_all([sid, fs])
	# B2: принудительная раздача (вольная атака, авто-агро отрядом) — всем
	sid = await _marchers(spot + Vector3(4, 0, 4), 45.0)
	fs = _foes(spot + Vector3(14, 0, 19), 12, true)
	await pf(4)
	var n2: int = GameManager.squad_attack_squad(sid, fs, true)
	verdict("B2 принудительная раздача цели — всем, как прежде", n2 == N, "выдано %d из %d" % [n2, N])
	await _kill_all([sid, fs])
	# B3: стоящий отряд (марша нет) — добор как прежде
	sid = GameManager.new_squad(P, "spearman")
	for i in N:
		GameManager.add_to_squad(sid, _unit("spearman", P, spot + Vector3(4.0 + float(i / COLS) * 0.58, 0, 4.0 + float(i % COLS) * 0.58)))
	fs = _foes(spot + Vector3(14, 0, 19), 12, true)
	await pf(8)
	var n3: int = GameManager.squad_attack_squad(sid, fs, false)
	verdict("B3 стоящему отряду добор выдаёт цель, как прежде", n3 >= N * 8 / 10, "выдано %d из %d" % [n3, N])
	await _kill_all([sid, fs])
	print("\n═════ C. Живой бой: марш в чужой строй (12 копейщиков красных), 3 пары прогонов чередованием ═════")
	var sum := {true: {"foes_dead": 0, "own": 0, "first": 0.0, "resumes": 0, "atk": 0, "drops": 0, "skips": 0, "sec": 0.0, "nofight": 0},
		false: {"foes_dead": 0, "own": 0, "first": 0.0, "resumes": 0, "atk": 0, "drops": 0, "skips": 0, "sec": 0.0, "nofight": 0}}
	for rnd in range(3):
		for on in ([true, false] if rnd % 2 == 0 else [false, true]):
			var r: Dictionary = await _fight(spot, on)
			var acc: Dictionary = sum[on]
			for k in ["foes_dead", "own", "resumes", "atk", "drops", "skips"]:
				acc[k] = int(acc[k]) + int(r[k])
			acc["sec"] = float(acc["sec"]) + float(r["sec"])
			if float(r["first"]) < 0.0:
				acc["nofight"] = int(acc["nofight"]) + 1
			else:
				acc["first"] = float(acc["first"]) + float(r["first"])
			print("  раунд %d, %s: выбито %d из %d за %.0f с (первая потеря на %.1f с), своих живых %d; приказов атаки %d, сбросов %d, возобновлений марша %d, пропусков добора %d" % [
				rnd + 1, "с правкой" if on else "без", int(r["foes_dead"]), int(r["foes0"]), float(r["sec"]), float(r["first"]), int(r["own"]),
				int(r["atk"]), int(r["drops"]), int(r["resumes"]), int(r["skips"])])
	var c: Dictionary = sum[true]
	var d: Dictionary = sum[false]
	print("  СУММА за 3 раунда — с правкой: выбито %d, своих %d, бой %.0f с, приказов атаки %d, сбросов %d, возобновлений %d | без: выбито %d, своих %d, бой %.0f с, приказов %d, сбросов %d, возобновлений %d" % [
		int(c["foes_dead"]), int(c["own"]), float(c["sec"]), int(c["atk"]), int(c["drops"]), int(c["resumes"]),
		int(d["foes_dead"]), int(d["own"]), float(d["sec"]), int(d["atk"]), int(d["drops"]), int(d["resumes"])])
	verdict("C1 отряд вступил в бой во всех раундах", int(c["nofight"]) == 0, "раундов без боя %d" % int(c["nofight"]))
	verdict("C2 первая потеря чужих не позже, чем без правки (+2 с на раунд)", float(c["first"]) <= float(d["first"]) + 6.0, "сумма %.1f против %.1f с" % [float(c["first"]), float(d["first"])])
	verdict("C3 выбито не меньше 90 % от прогонов без правки", int(c["foes_dead"]) * 10 >= int(d["foes_dead"]) * 9, "%d против %d" % [int(c["foes_dead"]), int(d["foes_dead"])])
	verdict("C4 своих живых не меньше, чем без правки (допуск 2 на раунд)", int(c["own"]) >= int(d["own"]) - 6, "%d против %d" % [int(c["own"]), int(d["own"])])
	_Opt.mob_reach_only = saved
	_Opt.cmd_atk_probe = saved_p
