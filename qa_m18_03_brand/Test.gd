extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 3: ЗАКАЗАННОЕ/ИДУЩЕЕ УЛУЧШЕНИЕ — ФИРМЕННОГО ЦВЕТА.
## Запертая кнопка (в очереди или идут работы) не темнеет: подложка
## «disabled» того же цвета, что «normal», кнопка и значок не притушены;
## «радар» прогресса поверх идущего улучшения не гасит её (затемнение ≤ 0.3,
## было 0.62 — в окне кнопка выглядела чёрной).
## godot --headless --path . res://qa_m18_03_brand/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m18_03_brand"

func _bg(sb: StyleBox) -> Color:
	return (sb as StyleBoxFlat).bg_color if sb is StyleBoxFlat else Color(-1, -1, -1)

func _dim(c: Color) -> bool:
	return c.r < 0.95 or c.g < 0.95 or c.b < 0.95

const _RADAR := preload("res://scripts/RadarProgress.gd")

## Наибольшее затемнение видимого «радара» в кнопке (0 — радара нет)
func _radar_dim(b: Node) -> float:
	var worst := 0.0
	var st: Array = [b]
	while not st.is_empty():
		var c: Node = st.pop_back()
		if c.get_script() == _RADAR and (c as CanvasItem).visible:
			var m = c.get("_sq_mat")
			var dm: float = float((m as ShaderMaterial).get_shader_parameter("dim")) if m != null else _Opt.radar_dim
			worst = maxf(worst, dm)
		st.append_array(c.get_children())
	return worst

func _check(tag: String, nm: String) -> void:
	var b := hud_node(nm) as Button
	if b == null:
		verdict(tag, false, "кнопки %s нет" % nm)
		return
	var n: Color = _bg(b.get_theme_stylebox("normal"))
	var d: Color = _bg(b.get_theme_stylebox("disabled"))
	var same: bool = n.is_equal_approx(d)
	var icon_dim := false
	for c in b.get_children():
		if c is TextureRect and not String(c.name).ends_with("Arrow") and _dim((c as CanvasItem).modulate):
			icon_dim = true
	# РАЗВОРОТ 19.12.2026: сектор индикатора темнее (0.50 вместо 0.26), но не
	# «чёрная кнопка» 0.62; цвет самой кнопки и значка по-прежнему не гасится
	var rd: float = _radar_dim(b)
	verdict(tag, b.disabled and same and not _dim(b.modulate) and not _dim(b.self_modulate) and not icon_dim
		and rd <= 0.58, "заперта %s, подложка normal %s / disabled %s, кнопка %s, значок притушен %s, радар %.2f" % [
			str(b.disabled), str(n), str(d), str(b.modulate), str(icon_dim), rd])

func _cases() -> void:
	print("\n═════ A. Бараки: в очереди ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(120, 0, 120)) as Castle
	await frames(4)
	bar.train_from_config("spearman")
	bar.def_start()
	GameManager.eco_buy(P, "train_spearman", bar)
	_select([bar])
	await pf(6)
	_check("A1 оборона бараков «в очереди» — своего цвета", "DefUpgradeBtn")
	_check("A2 темп найма «в очереди» — своего цвета", "TrainSpeed_train_spearman")
	bar.cancel_order_at(0)
	await pf(6)
	_check("A3 оборона бараков «идут работы» — своего цвета", "DefUpgradeBtn")

	print("\n═════ B. Склад ═════")
	var sh := _bld("res://scripts/Storehouse.gd", P, Vector3(150, 0, 120))
	await frames(4)
	GameManager.eco_buy(P, "wood", sh)
	GameManager.eco_buy(P, "stone", sh)
	_select([sh])
	await pf(6)
	_check("B1 дерево «идут работы» — своего цвета", "EcoUpg_wood")
	_check("B2 камень «в очереди» — своего цвета", "EcoUpg_stone")

	print("\n═════ C. Башня и замок ═════")
	var tw := _bld("res://scripts/Tower.gd", P, Vector3(215, 0, 120)) as Castle
	await frames(6)
	tw.call("fort_start")
	_select([tw])
	await pf(6)
	_check("C1 укрепление башни идёт — своего цвета", "TowerFortBtn")
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(180, 0, 135)) as Castle
	await frames(4)
	_select([keep])
	await pf(6)
	var b0 := hud_node("DefUpgradeBtn") as Button
	var c0: Color = _bg(b0.get_theme_stylebox("normal")) if b0 != null else Color.BLACK
	keep.def_start()
	_select([])
	_select([keep])
	await pf(6)
	_check("C2 оборона замка идёт — своего цвета", "DefUpgradeBtn")
	var b1 := hud_node("DefUpgradeBtn") as Button
	var c1: Color = _bg(b1.get_theme_stylebox("disabled")) if b1 != null else Color.BLACK
	verdict("C3 «идут работы» не темнее «до заказа» (яркость ≥ 75 %)",
		c1.get_luminance() >= c0.get_luminance() * 0.75 and c1.g >= c1.r,
		"до %s → работы %s" % [str(c0), str(c1)])
