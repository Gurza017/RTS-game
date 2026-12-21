extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 7: У БАРАКОВ НЕТ БЛОКА ГАРНИЗОНА.
## После улучшения обороны (ступени 1-3) в панели бараков нет секции
## гарнизона и значка посадки; лучники на крыше стоят сами, ручная посадка
## отказана. Ручка barracks_no_garrison=false — прежняя секция (регрессия ручки).
## Крепость своё лечение/гарнизон не теряет.
## godot --headless --path . res://qa_m18_07_barracks_roof/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m18_07_barracks_roof"

func _gar_nodes() -> PackedStringArray:
	var out: PackedStringArray = []
	for n in hud_nodes("Garrison"):
		out.append(String(n.name))
	return out

func _cases() -> void:
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(120, 0, 120)) as Castle
	await frames(4)
	var arch: int = _squad("archer", P, bar.global_position + Vector3(0, 0, 9))
	for lv in [0, 1, 2, 3]:
		if lv > 0:
			bar.def_apply(lv)
			await frames(6)
		_select([bar])
		await pf(6)
		var g: PackedStringArray = _gar_nodes()
		verdict("A%d бараки, ступень %d: секции гарнизона в панели нет" % [lv + 1, lv], g.is_empty(), ", ".join(g))
	verdict("A5 лучники на крыше стоят сами (ступень 3)", bar.roof_men_now() > 0, "лучников %d" % bar.roof_men_now())
	verdict("A6 ручная посадка отказана", not bar.request_garrison(arch, true, true), "")
	print("\n═════ B. Ручка выключена — прежняя секция ═════")
	_Opt.barracks_no_garrison = false
	_select([])
	_select([bar])
	await pf(6)
	var g2: PackedStringArray = _gar_nodes()
	_Opt.barracks_no_garrison = true
	verdict("B1 barracks_no_garrison=false — секция гарнизона снова есть", not g2.is_empty(), ", ".join(g2))
	print("\n═════ C. Крепость не задета ═════")
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(170, 0, 130)) as Castle
	await frames(4)
	keep.def_apply(1)
	await frames(4)
	_select([keep])
	await pf(6)
	verdict("C1 у крепости секция гарнизона/лечения на месте", not _gar_nodes().is_empty(), ", ".join(_gar_nodes()))
