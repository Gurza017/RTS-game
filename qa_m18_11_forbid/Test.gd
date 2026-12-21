extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 12: ЗНАК ЗАПРЕТА МЕНЬШЕ И ОДИН.
## Клик/растяжка в скалу или чащу при курсоре-запрете не рисует второй знак
## у точки клика; курсор «запрет» показан — вспышки нет; курсор обычный —
## вспышка есть (регрессия: обратная связь не пропала). Знак меньше прежнего.
## godot --headless --path . res://qa_m18_11_forbid/Test.tscn -- nowait=1
const _CA := preload("res://scripts/CursorArt.gd")
const _FP := preload("res://scripts/FormationPreview.gd")

func _init() -> void:
	STAND = "qa_m18_11_forbid"

func _opaque_box(t: Texture2D) -> Vector2i:
	var img: Image = t.get_image()
	var x0 := 999
	var y0 := 999
	var x1 := -1
	var y1 := -1
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.3:
				x0 = mini(x0, x); y0 = mini(y0, y); x1 = maxi(x1, x); y1 = maxi(y1, y)
	return Vector2i(x1 - x0 + 1, y1 - y0 + 1)

func _cases() -> void:
	var o: Vector3 = flat_spot(40.0, 40.0)
	verdict("0 площадка", o.is_finite(), "")
	if not o.is_finite():
		return
	# Чаща — гарантированная «скала» для приказа
	var x: float = o.x + 10.0
	while x <= o.x + 26.0:
		var z: float = o.z + 10.0
		while z <= o.z + 26.0:
			GameManager.forest_wall_add(Vector3(x, 0, z), 1.25)
			z += 2.4
		x += 2.4
	GameManager._forest_nav_rebuild()
	await frames(2)
	var deep := Vector3(o.x + 18.0, 0, o.z + 18.0)
	var sm = main.selection_manager
	var fp = sm.get("_fp")
	verdict("A0 центр чащи — запрет приказа", GameManager.is_cliff(deep.x, deep.z) and fp != null, "")
	var f0: int = int(fp.get("forbid_flashes"))
	main._cursor_kind = _CA.FORBID
	sm._cliff_denied(deep, Vector2(500, 400))
	var f1: int = int(fp.get("forbid_flashes"))
	verdict("A1 курсор уже «запрет» — второго знака у точки клика нет", f1 == f0, "вспышек +%d" % (f1 - f0))
	main._cursor_kind = _CA.NONE
	sm._cliff_denied(deep, Vector2(500, 400))
	var f2: int = int(fp.get("forbid_flashes"))
	verdict("A2 курсор обычный — знак у клика есть (обратная связь не пропала)", f2 == f1 + 1, "вспышек +%d" % (f2 - f1))
	var box: Vector2i = _opaque_box(_CA.texture(_CA.FORBID))
	verdict("B1 курсор-запрет не крупнее 19 px (было ~27)", box.x <= 19 and box.y <= 19, str(box))
	verdict("B2 знак у клика — радиус ≤ 9 px (было 13)", _FP.FORBID_R <= 9.0, "%.1f" % _FP.FORBID_R)
