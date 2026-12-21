extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 4: ЯЧЕЙКИ ОЧЕРЕДИ НАЙМА И УЛУЧШЕНИЙ +30 %.
## Сторона ячейки при 1..10 заказах — не меньше 26 px (было 20), сетка не
## вылезает за рамку очереди, при 11+ заказах ячейки не мельче прежнего.
## godot --headless --path . res://qa_m18_04_queue_size/Test.tscn -- nowait=1
const OLD_SIDE := 20.0

func _init() -> void:
	STAND = "qa_m18_04_queue_size"

func _cells() -> Array:
	var qb: Control = main.hud.get("_queue_box")
	var out: Array = []
	if qb == null:
		return out
	for c in qb.get_children():
		if c is Control and (c as Control).visible:
			out.append(c)
	return out

func _run_bld(tag: String, b: Building, kind: String) -> void:
	_select([b])
	for n in [1, 3, 5, 6, 10, 12]:
		while b.production_queue.size() < n:
			if not b.train_from_config(kind):
				break
		_select([])
		_select([b])
		await pf(5)
		var cs: Array = _cells()
		var mn := 9999.0
		var fits := true
		var qb: Control = main.hud.get("_queue_box")
		var frame: Rect2 = grect(qb.get_parent() as Control) if qb != null and qb.get_parent() is Control else Rect2()
		for c in cs:
			var r: Rect2 = grect(c as Control)
			mn = minf(mn, minf(r.size.x, r.size.y))
			if frame.size.x > 0.0 and not frame.grow(1.0).encloses(r):
				fits = false
		var need: float = OLD_SIDE * 1.3 - 0.6 if n <= 10 else OLD_SIDE * 0.95
		verdict("%s: %d заказов — ячейки ≥ %.0f px и в рамке" % [tag, n, need], cs.size() > 0 and mn >= need and fits,
			"ячеек %d, наименьшая %.1f px, в рамке %s" % [cs.size(), mn, str(fits)])

func _cases() -> void:
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(120, 0, 120)) as Castle
	await frames(4)
	await _run_bld("A бараки", bar, "spearman")
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(170, 0, 130)) as Castle
	await frames(4)
	var kind := "warrior"
	if not keep.train_from_config(kind):
		kind = "worker"
	else:
		keep.cancel_order_at(0)
	await _run_bld("B крепость (%s)" % kind, keep, kind)
