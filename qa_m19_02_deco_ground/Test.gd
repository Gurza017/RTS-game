extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 2: МЕЛКИЙ ДЕКОР (ГРИБЫ, ТЫКВЫ, КАМНИ) СТОИТ НА
## ГРУНТЕ. Декор сажался на высоту 0, а грунт под ним выше или ниже: рисунок
## тонул и обрезался по низу. Проверяется: у каждой мелкой декорации высота
## посадки равна высоте грунта под ней. Регрессия: деревья (крупные) на месте.
## A/B: knob=deco_on_ground:0 — декор на нулевой высоте, часть утоплена.
## godot --headless --path . res://qa_m19_02_deco_ground/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_02_deco_ground"

func _cases() -> void:
	var on: bool = _Opt.deco_on_ground
	print("deco_on_ground = ", on)
	var veg = GameManager.veg
	var small := 0
	var sunk := 0
	var worst := 0.0
	var big := 0
	var big_off := 0
	for s in veg._slots:
		if s == null or s.bucket == null:
			continue
		var g: float = GameManager.get_terrain_height(s.pos.x, s.pos.z)
		# Слот хранит СЕРЕДИНУ квада: низ рисунка — на полвысоты ниже
		var d: float = absf(s.pos.y - s.scale * 0.5 - g)
		if not s.is_tree:
			small += 1
			worst = maxf(worst, d)
			if d > 0.03:
				sunk += 1
		else:
			# деревья-ресурсы ставит ResourceNode — ручка их не касается
			big += 1
			if d > 0.03:
				big_off += 1
	print("  декора и кустов %d, не на грунте %d (худшее расхождение %.2f м); деревьев %d, не на грунте %d" % [small, sunk, worst, big, big_off])
	verdict("A0 на карте есть декор", small >= 50, "%d" % small)
	if on:
		verdict("A1 весь декор (грибы, тыквы, камни, кусты) стоит на грунте (расхождение ≤ 3 см)", sunk == 0, "не на грунте %d, худшее %.2f м" % [sunk, worst])
	else:
		verdict("A1 (ручка выкл.) часть декора не на грунте", sunk > 0, "%d, худшее %.2f м" % [sunk, worst])
	verdict("B1 деревья стоят на грунте, как стояли", big > 100 and big_off == 0, "%d из %d не на грунте" % [big_off, big])
