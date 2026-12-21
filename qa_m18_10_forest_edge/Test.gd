extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 11: КРАЙНИЙ СЛОЙ ЛЕСА ПРОХОДИМ ДЛЯ ПЕШИХ.
## Клетка навигации 2 м закрывалась, если ствол задевал её краем, — вокруг
## рощи лежала «обтекаемая стена» пустой травы. Теперь крайняя клетка рощи
## проходима (вне кругов стволов) для пехоты и лучников, клик туда не даёт
## запрета; глубина рощи закрыта; конница/гиганты — как прежде.
## C — три отряда копейщиков растяжкой в проходе между рощами на выходе из базы.
## godot --headless --path . res://qa_m18_10_forest_edge/Test.tscn -- nowait=1
const TREE_R := 1.25
const STEP := 2.6

var _o := Vector3.ZERO

func _init() -> void:
	STAND = "qa_m18_10_forest_edge"

## Роща: прямоугольник стволов [x0..x1]×[z0..z1]
func _grove(x0: float, x1: float, z0: float, z1: float) -> void:
	var x: float = x0
	while x <= x1:
		var z: float = z0
		while z <= z1:
			GameManager.forest_wall_add(Vector3(x, 0, z), TREE_R)
			z += STEP
		x += STEP

## Толщина запрета перед крайним стволом: от точки p_tree наружу по dir —
## сколько метров до первой открытой точки (шаг 0.05)
func _wall(p_tree: Vector3, dir: Vector3) -> float:
	var d := 0.0
	while d < 6.0:
		var q: Vector3 = p_tree + dir * d
		if not GameManager.is_cliff(q.x, q.z):
			return d
		d += 0.05
	return 6.0

## Сколько точек (шаг 0.25 м) в полосе 3 м снаружи рощи закрыто
func _band(x0: float, x1: float, z0: float, z1: float) -> int:
	var xl: float = x0 + floorf((x1 - x0) / STEP) * STEP
	var zl: float = z0 + floorf((z1 - z0) / STEP) * STEP
	var n := 0
	var x: float = x0 - 3.0
	while x <= xl + 3.0:
		var z: float = z0 - 3.0
		while z <= zl + 3.0:
			var outside: bool = x < x0 or x > xl or z < z0 or z > zl
			if outside and GameManager.is_cliff(x, z):
				n += 1
			z += 0.25
		x += 0.25
	return n

## Худшая толщина по четырём кромкам рощи (на нескольких рядах)
func _wall_max(x0: float, x1: float, z0: float, z1: float) -> float:
	var xl: float = x0 + floorf((x1 - x0) / STEP) * STEP
	var zl: float = z0 + floorf((z1 - z0) / STEP) * STEP
	var w := 0.0
	for k in range(2, 6):
		var zr: float = z0 + float(k) * STEP
		var xr: float = x0 + float(k) * STEP
		w = maxf(w, _wall(Vector3(x0, 0, zr), Vector3(-1, 0, 0)))
		w = maxf(w, _wall(Vector3(xl, 0, zr), Vector3(1, 0, 0)))
		w = maxf(w, _wall(Vector3(xr, 0, z0), Vector3(0, 0, -1)))
		w = maxf(w, _wall(Vector3(xr, 0, zl), Vector3(0, 0, 1)))
	return w

func _cases() -> void:
	_o = flat_spot(90.0, 70.0)
	verdict("0 сухая ровная площадка 90×70 м", _o.is_finite(), str(_o))
	if not _o.is_finite():
		return
	# Роща А: x от o+40.3 до o+60, z от o+10.3 до o+60 (стволы). Смещение
	# 0.3 м — кромка рощи не совпадает с сеткой клеток (в игре деревья
	# стоят где придётся; совпадение прятало бы «стену»)
	var gx0: float = floorf(_o.x) + 41.3
	_grove(gx0, _o.x + 60.0, floorf(_o.z) + 10.3, _o.z + 60.0)
	GameManager._forest_nav_rebuild()
	await frames(2)
	var zc: float = floorf(_o.z) + 10.3 + STEP * 9.5
	print("\n═════ A. Толщина «стены» перед стволами ═════")
	var gz0: float = floorf(_o.z) + 10.3
	var w_on: float = _wall_max(gx0, _o.x + 60.0, gz0, _o.z + 60.0)
	var band_on: int = _band(gx0, _o.x + 60.0, gz0, _o.z + 60.0)
	GameManager.army.set_forest_edge_open(false)
	var w_off: float = _wall_max(gx0, _o.x + 60.0, gz0, _o.z + 60.0)
	var band_off: int = _band(gx0, _o.x + 60.0, gz0, _o.z + 60.0)
	GameManager.army.set_forest_edge_open(true)
	print("  закрытой травы в полосе 3 м вокруг рощи: с правкой %d, без %d точек" % [band_on, band_off])
	verdict("A1 запрет кончается у круга ствола (≤ %.2f м от ствола) на всех кромках" % (TREE_R + 0.8),
		w_on <= TREE_R + 0.8, "худшая толщина: с правкой %.2f м, без %.2f м" % [w_on, w_off])
	verdict("A2 без правки «стена» толще (A/B): закрытой травы у опушки больше",
		w_off > w_on + 0.3 and band_off > band_on, "толщина %.2f / %.2f м, точек %d / %d" % [w_on, w_off, band_on, band_off])
	var w_off_v: float = w_off
	verdict("A3 глубина рощи закрыта", GameManager.is_cliff(_o.x + 50.0, zc), "")
	var edge_pt := Vector3(gx0 - TREE_R - 0.3, 0, zc)
	var deny0: int = main.selection_manager.cliff_denies
	var denied: bool = main.selection_manager._cliff_denied(edge_pt, Vector2(400, 300))
	verdict("A4 клик по траве у опушки — без запрета", not denied and main.selection_manager.cliff_denies == deny0, "")

	print("\n═════ B. Кто входит в опушку ═════")
	var sp: Unit = _unit("spearman", P, Vector3(gx0 - 8.0, 0, zc))
	var ar: Unit = _unit("archer", P, Vector3(gx0 - 8.0, 0, zc + 3.0))
	var hm: Unit = _unit("horseman", P, Vector3(gx0 - 8.0, 0, zc - 4.0))
	await frames(3)
	var tgt_sp := Vector3(gx0 - TREE_R - 0.2, 0, zc)
	var tgt_ar := Vector3(gx0 - TREE_R - 0.2, 0, zc + STEP)
	var tgt_hm := Vector3(gx0 - TREE_R - 0.2, 0, zc - STEP)
	sp.command_move(tgt_sp)
	ar.command_move(tgt_ar)
	hm.command_move(tgt_hm)
	await gsec(8.0)
	var d_sp: float = Vector2(sp.position.x - tgt_sp.x, sp.position.z - tgt_sp.z).length()
	var d_ar: float = Vector2(ar.position.x - tgt_ar.x, ar.position.z - tgt_ar.z).length()
	verdict("B1 копейщик вошёл в крайний слой (до точки ≤ 0.8 м)", d_sp <= 0.8, "%.2f м" % d_sp)
	verdict("B2 лучник вошёл в крайний слой", d_ar <= 0.8, "%.2f м" % d_ar)
	verdict("B3 всадник в опушку не вошёл", not GameManager.army.forest_edge_at(hm.position.x, hm.position.z),
		"всадник x=%.2f, ствол %.2f" % [hm.position.x, gx0])
	verdict("B4 ни один не внутри круга ствола", not GameManager.is_cliff(sp.position.x, sp.position.z)
		and not GameManager.is_cliff(ar.position.x, ar.position.z), "")
	for u in [sp, ar, hm]:
		u.queue_free()
	await frames(2)

	print("\n═════ C. Проход на выходе из базы: три отряда копейщиков растяжкой ═════")
	# Роща Б напротив: проход 12 м между стволами рощ (по оси Z)
	var gz_top: float = floorf(_o.z) + 10.3  # нижний ряд стволов рощи А
	_grove(_o.x + 10.0, _o.x + 60.0, gz_top - 12.0 - 10.0, gz_top - 12.0)
	GameManager._forest_nav_rebuild()
	await frames(2)
	var mid_z: float = gz_top - 6.0
	var sids: Array = []
	for i in 3:
		sids.append(_squad("spearman", P, Vector3(_o.x + 2.0 + float(i) * 6.0, 0, mid_z - 2.0), 15, 5))
	await frames(3)
	var men: Array = []
	for s in sids:
		men.append_array(_members(s))
	_select(men)
	var deny1: int = main.selection_manager.cliff_denies
	var a := Vector3(_o.x + 30.0, 0, gz_top - 12.0 + TREE_R + 0.3)
	var b := Vector3(_o.x + 30.0, 0, gz_top - TREE_R - 0.3)
	main.selection_manager._execute_line_formation(a, b)
	await gsec(25.0)
	var placed := 0
	var in_wood := 0
	for u2 in men:
		if not is_instance_valid(u2):
			continue
		var un := u2 as Unit
		if Vector2(un.position.x - un.move_target.x, un.position.z - un.move_target.z).length() <= 1.5:
			placed += 1
		if GameManager.is_cliff(un.position.x, un.position.z):
			in_wood += 1
	verdict("C1 растяжка от опушки до опушки не отклонена", main.selection_manager.cliff_denies == deny1, "")
	verdict("C2 ≥ 90 %% бойцов на своих местах в проходе", placed >= int(men.size() * 0.9),
		"на местах %d из %d" % [placed, men.size()])
	verdict("C3 никто не стоит в стволах", in_wood == 0, "в стволах %d" % in_wood)
