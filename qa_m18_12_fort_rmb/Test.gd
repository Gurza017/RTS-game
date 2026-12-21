extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 13: ПКМ ВЫДЕЛЕННОЙ КРЕПОСТЬЮ/БАШНЕЙ.
## Враг в радиусе огня крыши — приказ огня; враг ДАЛЬШЕ радиуса — клик идёт
## в точку сбора (прежде «съедался» приказом огня, до цели не достававшим).
## Прицел над врагом вне радиуса не обещается (selection_reaches false).
## A/B: ручка fort_fire_in_range = false возвращает прежнее поведение.
## godot --headless --path . res://qa_m18_12_fort_rmb/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m18_12_fort_rmb"

## Тот же порядок, что _handle_right_click: огонь гарнизона, затем точка сбора
func _rmb(target: Node3D) -> String:
	var sm = main.selection_manager
	var p: Vector3 = target.global_position
	p.y = 0.0
	if sm._try_garrison_fire_order(target):
		return "fire"
	if sm._rally_click(p):
		return "rally"
	return "none"

func _cases() -> void:
	var o: Vector3 = flat_spot(120.0, 60.0)
	verdict("0 площадка", o.is_finite(), "")
	if not o.is_finite():
		return
	var castle := _bld("res://scripts/Castle.gd", P, o + Vector3(20, 0, 30)) as Castle
	await frames(4)
	castle.def_apply(1)
	await frames(6)
	var sm = main.selection_manager
	var fr: float = float(sm._fort_fire_range(castle))
	verdict("A0 у крепости стрелки на крыше и радиус огня", castle.has_roof_garrison() and fr > 5.0, "радиус %.1f м" % fr)
	var near: Unit = _unit("spearman", E, castle.global_position + Vector3(fr * 0.6, 0, 0))
	var far: Unit = _unit("spearman", E, castle.global_position + Vector3(fr + 25.0, 0, 0))
	near.set_tick(false)
	far.set_tick(false)
	await frames(3)
	_select([castle])
	print("\n═════ A. Крепость ═════")
	var r1: String = _rmb(near)
	verdict("A1 враг в радиусе — приказ огня", r1 == "fire", r1)
	var rp0: Vector3 = castle.rally_point
	var r2: String = _rmb(far)
	verdict("A2 враг за радиусом — точка сбора в точку клика", r2 == "rally"
		and Vector2(castle.rally_point.x - far.position.x, castle.rally_point.z - far.position.z).length() < 1.0,
		"%s, точка сбора %s (была %s)" % [r2, str(castle.rally_point), str(rp0)])
	verdict("A3 прицел за радиусом не обещан, в радиусе — обещан",
		not sm.selection_reaches(far, far.global_position) and sm.selection_reaches(near, near.global_position), "")
	_Opt.fort_fire_in_range = false
	var r3: String = _rmb(far)
	_Opt.fort_fire_in_range = true
	verdict("A4 без правки (A/B) клик за радиус «съедался» огнём", r3 == "fire", r3)

	print("\n═════ B. Башня ═════")
	var tw := _bld("res://scripts/Tower.gd", P, o + Vector3(80, 0, 30)) as Castle
	await frames(8)
	var tfr: float = float(sm._fort_fire_range(tw))
	verdict("B0 у башни лучники и радиус огня", tw.has_roof_garrison() and tfr > 5.0, "радиус %.1f м" % tfr)
	var tn: Unit = _unit("spearman", E, tw.global_position + Vector3(0, 0, tfr * 0.6))
	var tf: Unit = _unit("spearman", E, tw.global_position + Vector3(0, 0, -(tfr + 25.0)))
	tn.set_tick(false)
	tf.set_tick(false)
	await frames(3)
	_select([tw])
	var f0: int = sm.garrison_fire_orders
	var r4: String = _rmb(tn)
	verdict("B1 башня: враг в радиусе — огонь", r4 == "fire" and sm.garrison_fire_orders == f0 + 1, r4)
	var f1: int = sm.garrison_fire_orders
	var r5: String = _rmb(tf)
	verdict("B2 башня: враг за радиусом — не приказ огня", r5 != "fire" and sm.garrison_fire_orders == f1, r5)
