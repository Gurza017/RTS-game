extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 3: СМЕНА ЖИВОГО РЯДА БУДИТ КАРТИНКУ КОПЕЙЩИКА,
## ТОЛЬКО ЕСЛИ ПЕРЕСЕКАЕТ ПОРОГ, КОТОРЫЙ ЧИТАЕТ ЛЕНТА (ряды 0-3).
## На марше ряд в глубине колонны скачет постоянно (5 → 7 → 6), лента от этого
## не меняется, а «тихую» строку ядра будило каждое изменение: на сейве
## «test 2 Fps» 31 тыс. пробуждений за 15 с, картинка бойцов 4.0 → 2.3 мс/кадр.
## Сцена: 8 отрядов копейщиков по 60 (6 колонок × 10 рядов) идут 50 м туда
## и обратно несколько раз: один и тот же переход без ручки, с ручкой и снова без.
##   A — без ручки копейщика будит любая смена ряда;
##   B/B2/B3 — с ручкой: в глубине (оба ряда ≥ 3) не будит, через пороги 0-3 будит, мечника не будит;
##   C — на марше с ручкой у тихой строки порог ряда на картинке равен живому (лента не устарела).
## Счёт пробуждений марша печатается справочно: в ровной колонне он в разбросе.
## godot --headless --path . res://qa_m20_03_rank_wake/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m20_03_rank_wake"

func _march(men: Array, to: Vector3, check: bool) -> Array:
	_Opt.vis_why_reset()
	_select(men)
	await frames(2)
	main.selection_manager.order_at_world(to, false)
	var stale := 0
	var seen_q := 0
	for i in range(60):
		await pf(10)
		if not check:
			continue
		for u in men:
			if u == null or not is_instance_valid(u):
				continue
			var un := u as Unit
			if un.is_dead() or not un._vis_quiet or un._pose_rank < 0:
				continue
			seen_q += 1
			if mini(un._pose_rank, 3) != mini(un._live_rank, 3):
				stale += 1
	return [int(_Opt.vis_why[8]), stale, seen_q]

func _cases() -> void:
	GameManager.truce_override = 0
	var o: Vector3 = flat_spot(110.0, 60.0) + Vector3(15, 0, 15)
	main._clear_area_of_resources(o + Vector3(40, 0, 15), 80.0)
	var men: Array = []
	for k in range(8):
		var sid: int = _squad("spearman", P, o + Vector3(float(k % 4) * 5.0, 0, float(k / 4) * 8.0), 60, 6)
		men.append_array(_members(sid))
	await frames(10)
	var was: bool = _Opt.rank_wake_by_look
	_Opt.vis_meter = true
	_Opt.rank_wake_by_look = false
	# Один и тот же переход дважды (туда — назад без замера — снова туда) и в обратном порядке ручки
	var far: Vector3 = o + Vector3(38, 0, 8)
	var near: Vector3 = o + Vector3(8, 0, 8)
	await _march(men, far, false)
	await _march(men, near, false)
	var a: Array = await _march(men, far, false)
	await _march(men, near, false)
	_Opt.rank_wake_by_look = true
	var b: Array = await _march(men, far, true)
	await _march(men, near, false)
	_Opt.rank_wake_by_look = false
	var a2: Array = await _march(men, far, false)
	a[0] = int(a[0]) + int(a2[0])
	b[0] = int(b[0]) * 2
	_Opt.vis_meter = false
	print("  марш стенда: пробуждений по ряду без ручки %d (два перехода), с ручкой %d (×2); в ровной колонне разница в разбросе, в толпе сейва — в 8 раз" % [int(a[0]), int(b[0])])
	var sp := men[0] as Unit
	var wr: Unit = _unit("warrior", P, o + Vector3(70, 0, 30))
	await frames(2)
	_Opt.rank_wake_by_look = false
	verdict("A без ручки копейщика будит любая смена ряда (как было)", sp._rank_look_differs(5, 7) and sp._rank_look_differs(1, 0))
	_Opt.rank_wake_by_look = true
	verdict("B с ручкой смена ряда в глубине (за порогом 3) картинку не будит",
		not sp._rank_look_differs(5, 7) and not sp._rank_look_differs(9, 3) and not sp._rank_look_differs(3, 4))
	verdict("B2 переход через пороги 0-3 будит", sp._rank_look_differs(3, 2) and sp._rank_look_differs(2, 1) and sp._rank_look_differs(0, 1) and sp._rank_look_differs(6, 0))
	verdict("B3 мечника ряд не будит при любой ручке", not wr._rank_look_differs(0, 5))
	_Opt.rank_wake_by_look = was
	verdict("C на марше у тихой строки порог ряда на картинке равен живому", int(b[1]) == 0 and int(b[2]) > 100,
		"устаревших %d из %d проверок тихих строк" % [int(b[1]), int(b[2])])
