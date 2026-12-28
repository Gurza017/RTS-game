extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 8: БАШНЯ — ЧЕТЫРЕ СТУПЕНИ БЕЗ ПРОВАЛОВ.
## Ступень 0 → рисунок L1, 1 → L2, 2 → L3, 3 → L3 крупнее (×tower_l3_scale);
## цена ступеней растёт; размер рисунка не убывает от ступени к ступени; на
## ступени 3 баллистная башня несёт ДВЕ баллисты (на 0-2 — одну). Ручки
## tower_stage3_big / tower_twin_ballista выкл. — прежний вид.
## godot --headless --path . res://qa_m18_08_tower_stages/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m18_08_tower_stages"

func _quad(b: Building) -> Vector2:
	var spr := b.get_node_or_null("BuildingSprite") as MeshInstance3D
	return (spr.mesh as QuadMesh).size if spr != null and spr.mesh is QuadMesh else Vector2.ZERO

func _cost(i: int) -> float:
	var d: Dictionary = _UCfg.TOWER_FORT_LEVELS[i]
	return float(d.get("cost_wood", 0.0)) + float(d.get("cost_stone", 0.0))

func _cases() -> void:
	# РАЗВОРОТ 22.12.2026: на 3-й ступени по умолчанию один арбалет; стенд судит механизм двух
	_Opt.tower_twin_ballista = true
	print("\n═════ A. Цена ступеней ═════")
	var n: int = _UCfg.TOWER_FORT_LEVELS.size()
	verdict("A1 ступеней укрепления три (вместе с нулевой — четыре)", n == 3, "%d" % n)
	verdict("A2 цена растёт: %.0f < %.0f < %.0f" % [_cost(0), _cost(1), _cost(2)],
		_cost(0) < _cost(1) and _cost(1) < _cost(2), "")

	for kind in ["archers", "ballista"]:
		print("\n═════ B. Башня «%s»: рисунок и размер по ступеням ═════" % kind)
		var tw := _bld("res://scripts/Tower.gd", P, Vector3(120 + (0 if kind == "archers" else 40), 0, 120)) as Castle
		await frames(6)
		if kind == "ballista":
			tw.call("apply_tower_kind", "ballista")
			await frames(4)
		var paths: Array = []
		var sizes: Array = []
		var twins: Array = []
		for lv in [0, 1, 2, 3]:
			if lv > 0:
				tw.call("fort_apply", lv)
				await frames(4)
			paths.append(String(tw.get("_evo_shown")).get_file())
			sizes.append(_quad(tw))
			var bm = tw.call("ballista_module")
			twins.append(bm != null and bm.sprite2() != null)
		print("  рисунки: %s; кварды: %s" % [str(paths), str(sizes)])
		verdict("B1 %s: L1 → L2 → L3 → L3" % kind, paths[0].ends_with("_L1.png") and paths[1].ends_with("_L2.png")
			and paths[2].ends_with("_L3.png") and paths[3].ends_with("_L3.png"), str(paths))
		var grow: bool = true
		for i in range(1, 4):
			if (sizes[i] as Vector2).y < (sizes[i - 1] as Vector2).y - 0.01:
				grow = false
		var k: float = (sizes[3] as Vector2).y / maxf((sizes[2] as Vector2).y, 0.001)
		verdict("B2 %s: размер не убывает, ступень 3 крупнее 2-й в ×%.2f" % [kind, _Opt.tower_l3_scale],
			grow and absf(k - _Opt.tower_l3_scale) < 0.02, "×%.3f" % k)
		if kind == "ballista":
			verdict("B3 баллиста: на ступенях 0-2 одна, на 3 — две", twins == [false, false, false, true], str(twins))
			_Opt.tower_twin_ballista = false
			tw.call("_fort_look")
			await frames(2)
			var bm2 = tw.call("ballista_module")
			verdict("B4 tower_twin_ballista=false — одна баллиста", bm2 != null and bm2.sprite2() == null, "")
			_Opt.tower_twin_ballista = true
		_Opt.tower_stage3_big = false
		tw.call("_fort_look")
		await frames(2)
		var k2: float = _quad(tw).y / maxf((sizes[2] as Vector2).y, 0.001)
		verdict("B5 %s: tower_stage3_big=false — ступень 3 как 2-я" % kind, absf(k2 - 1.0) < 0.02, "×%.3f" % k2)
		_Opt.tower_stage3_big = true
		tw.call("_fort_look")
