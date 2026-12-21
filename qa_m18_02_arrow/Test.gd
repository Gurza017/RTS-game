extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 2: ЗЕЛЁНАЯ СТРЕЛКА УЛУЧШЕНИЯ — СТРОГО В ПРАВОМ
## НИЖНЕМ УГЛУ своей кнопки/ячейки и не закрывает значок. Все стрелки панели
## (замок, бараки, склад, башня) и ячеек общей очереди, во всех состояниях:
## до заказа, в очереди, идут работы, после отмены.
## godot --headless --path . res://qa_m18_02_arrow/Test.tscn -- nowait=1
const ARROWS := ["TechUpArrow", "EcoUpArrow", "DefUpArrow", "FortUpArrow", "BallistaUpArrow", "UpgArrow"]

func _init() -> void:
	STAND = "qa_m18_02_arrow"

## Проверка всех видимых стрелок панели; печать худшей
func _scan(tag: String) -> void:
	var n := 0
	var bad: PackedStringArray = []
	for nm in ARROWS:
		for a in hud_nodes(nm):
			if not (a is Control):
				continue
			var ar := a as Control
			var host := ar.get_parent() as Control
			if host == null:
				continue
			n += 1
			var r: Rect2 = grect(ar)
			var h: Rect2 = grect(host)
			var inside: bool = h.grow(0.5).encloses(r)
			var corner: bool = absf(h.end.x - r.end.x) <= 3.0 and absf(h.end.y - r.end.y) <= 3.0
			var small: bool = r.get_area() <= h.get_area() * 0.25 + 1.0
			# Значок кнопки (первый TextureRect не-стрелка): его центр не под стрелкой
			var icon_free := true
			for c in host.get_children():
				if c is TextureRect and c != ar and not String(c.name).ends_with("Arrow") \
						and (c as TextureRect).texture != null and (c as Control).visible:
					if r.has_point(grect(c as Control).get_center()):
						icon_free = false
			if not (inside and corner and small and icon_free):
				bad.append("%s/%s: внутри %s, угол %s, мала %s, значок свободен %s" % [host.name, nm,
					str(inside), str(corner), str(small), str(icon_free)])
	verdict("%s: стрелок %d, все в правом нижнем углу, значок открыт" % [tag, n], n > 0 and bad.is_empty(),
		"; ".join(bad))

func _cases() -> void:
	print("\n═════ A. Бараки ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(120, 0, 120)) as Castle
	await frames(4)
	_select([bar])
	await pf(5)
	await _scan("A1 бараки до заказа")
	bar.train_from_config("spearman")
	bar.def_start()
	GameManager.eco_buy(P, "train_spearman", bar)
	await pf(6)
	await _scan("A2 бараки: найм идёт, оборона и темп в очереди")
	bar.cancel_order_at(0)
	await pf(6)
	await _scan("A3 бараки: найм отменён, оборона идёт")
	bar.cancel_order_at(0)
	bar.cancel_order_at(0)
	await pf(6)
	await _scan("A4 бараки после отмены всего")

	print("\n═════ B. Склад ═════")
	var sh := _bld("res://scripts/Storehouse.gd", P, Vector3(150, 0, 120))
	await frames(4)
	_select([sh])
	await pf(5)
	await _scan("B1 склад до заказа")
	GameManager.eco_buy(P, "wood", sh)
	GameManager.eco_buy(P, "stone", sh)
	await pf(6)
	await _scan("B2 склад: дерево идёт, камень в очереди")
	GameManager.eco_cancel(P, "wood")
	GameManager.eco_cancel(P, "stone")
	await pf(6)
	await _scan("B3 склад после отмены")

	print("\n═════ C. Замок ═════")
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(180, 0, 130)) as Castle
	await frames(4)
	_select([keep])
	await pf(5)
	await _scan("C1 замок до заказа")
	keep.def_start()
	await pf(6)
	await _scan("C2 замок: оборона идёт")
	keep.cancel_order_at(0)
	await pf(6)
	await _scan("C3 замок после отмены")

	print("\n═════ D. Башня ═════")
	var tw := _bld("res://scripts/Tower.gd", P, Vector3(215, 0, 120)) as Castle
	await frames(6)
	_select([tw])
	await pf(5)
	await _scan("D1 башня до заказа")
	tw.call("fort_start")
	await pf(6)
	await _scan("D2 башня: укрепление идёт")
	tw.call("fort_cancel")
	await pf(6)
	await _scan("D3 башня после отмены")
