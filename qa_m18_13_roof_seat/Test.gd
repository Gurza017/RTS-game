extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 13: ПОСАДКА НА КРЫШАХ ПО СТУПЕНЯМ.
## Стрелки и баллисты стояли криво: ряды уходили назад от одной «высоты ног»
## и вставали на зубцы, у 1-й ступени нового рисунка настил не был задан.
## Проверяется на КАЖДОЙ ступени башни лучников, башни-баллисты, бараков и
## крепости: ноги каждого стрелка — внутри досок настила своего рисунка
## (game_settings.EVO_DECK, px кадра); нарисованный спрайт и боец стоят на
## своём месте и после смены ступени (старых смещений не остаётся); баллиста
## (и обе на ступени 3) — на настиле. A/B: roof_deck_fit=false — прежняя посадка.
## godot --headless --path . res://qa_m18_13_roof_seat/Test.tscn -- nowait=1
const _BBu := preload("res://scripts/BillboardUtil.gd")
const _RG := preload("res://scripts/RoofGarrison.gd")
const _BL := preload("res://scripts/Ballista.gd")

func _init() -> void:
	STAND = "qa_m18_13_roof_seat"

func _quad(b: Building) -> Vector2:
	var spr := b.get_node_or_null("BuildingSprite") as MeshInstance3D
	return (spr.mesh as QuadMesh).size if spr != null and spr.mesh is QuadMesh else Vector2.ZERO

## Локальная точка ног → px кадра показанного рисунка
func _to_px(b: Building, deck: Array, loc: Vector3) -> Vector2:
	var q: Vector2 = _quad(b)
	# Место позади плоскости рисунка на экране выше: камера 45°, метр глубины = метр высоты
	var back: float = (0.08 + float(b.get("_draw_z"))) - loc.z
	var y_eq: float = loc.y + back * tan(deg_to_rad(RTSCamera.FIXED_PITCH))
	return Vector2((loc.x / q.x + 0.5) * float(deck[0]),
		float(deck[1]) * (1.0 - y_eq / (q.y * _BBu.V_STRETCH)))

## Внутри ли точка досок какой-нибудь зоны (допуск tol px)
func _on_deck(deck: Array, p: Vector2, tol: float = 1.5) -> bool:
	for z in deck.slice(2):
		var dx: float = absf(p.x - float(z[0])) / (float(z[2]) + tol)
		var dy: float = absf(p.y - float(z[1])) / (float(z[3]) + tol)
		if int(z[4]) == 1:
			if dx * dx + dy * dy <= 1.0:
				return true
		elif dx <= 1.0 and dy <= 1.0:
			return true
	return false

## Сводка по постройке на её текущей ступени: [вне настила, всего, расхождение спрайтов м, расхождение бойцов м]
func _audit(b: Building) -> Array:
	var roof = b.get("_roof")
	var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
	var men: int = int(b.call("roof_men_now")) if b.has_method("roof_men_now") else 0
	var n: int = mini(men, int(roof.cap))
	var out := 0
	var mid := Vector2.ZERO
	for i in range(n):
		var px: Vector2 = _to_px(b, deck, roof.slot_local(i))
		mid += px
		if not _on_deck(deck, px):
			out += 1
	# Смещение центра гарнизона от середины настила, в долях полуоси (одна зона)
	var off := 0.0
	if n > 0 and deck.size() == 3:
		mid /= float(n)
		var z: Array = deck[2]
		# по оси — в обе стороны, по глубине — только уход НАЗАД (ближняя половина законна)
		off = maxf(absf(mid.x - float(z[0])) / float(z[2]), (float(z[1]) - mid.y) / float(z[3]))
	var spr_err := 0.0
	var k := 0
	for ch in roof.get("_sprites"):
		if ch != null and is_instance_valid(ch) and (ch as MeshInstance3D).visible:
			var m := ch as MeshInstance3D
			var feet := Vector3(m.position.x, m.position.y + float(roof.foot_pad_m()) - _RG.SPRITE_SIZE_M * 0.5, m.position.z)
			var best := INF
			for i in range(int(roof.cap)):
				best = minf(best, feet.distance_to(roof.slot_local(i)))
			spr_err = maxf(spr_err, best)
			k += 1
	var unit_err := 0.0
	var us: Array = roof.roof_units()
	for i in range(mini(us.size(), int(roof.cap))):
		unit_err = maxf(unit_err, (us[i] as Unit).global_position.distance_to(b.to_global(roof.slot_local(i))))
	return [out, n, spr_err, unit_err, k, off]

func _levels(b: Building, tag: String, is_tower: bool, max_lv: int) -> void:
	var prev: Vector3 = Vector3.INF
	for lv in range(0, max_lv + 1):
		if lv > 0:
			b.call("fort_apply" if is_tower else "def_apply", lv)
		await frames(8)
		await pf(8)
		var a: Array = await _settled(b)
		var roof = b.get("_roof")
		var p0: Vector3 = roof.slot_local(0)
		verdict("%s ступень %d (%s): ноги всех %d стрелков на досках настила" % [tag, lv, String(b.get("_evo_shown")).get_file(), int(a[1])],
			int(a[1]) > 0 and int(a[0]) == 0, "вне настила %d" % int(a[0]))
		verdict("%s ступень %d: спрайты (%d) и бойцы стоят на местах этой ступени" % [tag, lv, int(a[4])],
			int(a[4]) > 0 and float(a[2]) < 0.02 and float(a[3]) < 0.02, "спрайт %.3f м, боец %.3f м" % [float(a[2]), float(a[3])])
		verdict("%s ступень %d: гарнизон стоит на ближней половине настила, по оси (уход назад < 0.3 полуоси)" % [tag, lv], float(a[5]) < 0.3, "%.2f" % float(a[5]))
		if lv > 0 and lv < 3:
			verdict("%s ступень %d: место 0 переехало вместе с рисунком" % [tag, lv], p0.distance_to(prev) > 0.05, "%.2f м" % p0.distance_to(prev))
		prev = p0

## Гарнизон крыши доезжает за несколько тактов — ждём, пока сводка не встанет
func _settled(b: Building) -> Array:
	var a: Array = _audit(b)
	for _i in range(40):
		if int(a[1]) > 0 and int(a[4]) >= int(a[1]) and float(a[3]) < 0.02:
			break
		await pf(4)
		await frames(2)
		a = _audit(b)
	return a

func _cases() -> void:
	# РАЗВОРОТ 22.12.2026: на 3-й ступени по умолчанию один арбалет; стенд судит механизм двух
	_Opt.tower_twin_ballista = true
	var at: Vector3 = flat_spot(120.0, 60.0)
	if not at.is_finite():
		at = Vector3(120, 0, 120)
	print("\n═════ A. Башня лучников ═════")
	var ta := _bld("res://scripts/Tower.gd", P, at + Vector3(-40, 0, 0)) as Castle
	await frames(8)
	await _levels(ta, "A башня", true, 3)

	print("\n═════ B. Бараки ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, at + Vector3(-15, 0, 0)) as Castle
	await frames(8)
	bar.def_apply(1)
	await _levels_from(bar, "B бараки")

	print("\n═════ C. Крепость ═════")
	var keep := _bld("res://scripts/Castle.gd", P, at + Vector3(15, 0, 0)) as Castle
	await frames(8)
	keep.def_apply(1)
	await _levels_from(keep, "C крепость")

	print("\n═════ D. Башня-баллиста ═════")
	var tb := _bld("res://scripts/Tower.gd", P, at + Vector3(40, 0, 0)) as Castle
	await frames(8)
	tb.call("apply_tower_kind", "ballista")
	await frames(6)
	for lv in [0, 1, 2, 3]:
		if lv > 0:
			tb.call("fort_apply", lv)
		await frames(6)
		var deck: Array = _GS.evo_deck(String(tb.call("evo_art_key")), int(tb.call("evo_art_level")))
		var bm = tb.call("ballista_module")
		var pts: Array = []
		for s in [bm.get("_sprite"), bm.sprite2()]:
			if s != null and is_instance_valid(s):
				var m := s as MeshInstance3D
				pts.append(_to_px(tb, deck, Vector3(m.position.x, m.position.y + _BL.SPRITE_M * (1.0 - _BL.PIVOT.y / 48.0) - _BL.SPRITE_M * 0.5, m.position.z - 0.02)))
		var ok := not pts.is_empty()
		for p in pts:
			if not _on_deck(deck, p):
				ok = false
		var z0: Array = deck[2]
		var mid := Vector2.ZERO
		for p in pts:
			mid += p
		mid /= float(maxi(pts.size(), 1))
		verdict("D баллиста ступень %d (%s): ось %d шт. на досках настила" % [lv, String(tb.get("_evo_shown")).get_file(), pts.size()], ok, str(pts))
		verdict("D баллиста ступень %d: стоит по середине настила" % lv,
			absf(mid.x - float(z0[0])) < 2.0 and absf(mid.y - float(z0[1])) < 2.0, "середина %s, настил (%d, %d)" % [str(mid), int(z0[0]), int(z0[1])])

	print("\n═════ E. Ручка выключена — прежняя посадка (A/B) ═════")
	_Opt.roof_deck_fit = false
	for b in [ta, bar, keep]:
		b.get("_roof").relayout()
		b.get("_roof").sync()
	await frames(4)
	await pf(4)
	var o_t: Array = _audit(ta)
	var o_b: Array = _audit(bar)
	var o_k: Array = _audit(keep)
	verdict("E1 roof_deck_fit=false: башня — гарнизон сбит к дальней кромке", float(o_t[5]) >= 0.4, "сдвиг %.2f полуоси" % float(o_t[5]))
	verdict("E2 roof_deck_fit=false: бараки и крепость — стрелки вне настила", int(o_b[0]) > 0 and int(o_k[0]) > 0,
		"бараки %d из %d, крепость %d из %d" % [int(o_b[0]), int(o_b[1]), int(o_k[0]), int(o_k[1])])
	_Opt.roof_deck_fit = true
	for b in [ta, bar, keep]:
		b.get("_roof").relayout()
		b.get("_roof").sync()
	await frames(4)
	await pf(4)
	var on: Array = _audit(ta)
	var on_b: Array = _audit(bar)
	verdict("E3 ручка включена обратно: все на настиле, спрайты переехали", int(on[0]) == 0 and float(on[2]) < 0.02 and int(on_b[0]) == 0 and float(on_b[2]) < 0.02,
		"башня вне %d, спрайт %.3f м; бараки вне %d, спрайт %.3f м" % [int(on[0]), float(on[2]), int(on_b[0]), float(on_b[2])])

## Бараки и крепость: стрелки появляются с 1-й ступени обороны (рисунок L2),
## дальше L3; на ступени 0 крыша пуста — её рисунок L1 проверяется местами cap
func _levels_from(b: Castle, tag: String) -> void:
	var prev: Vector3 = Vector3.INF
	for lv in range(1, b.def_max() + 1):
		if lv > 1:
			b.def_apply(lv)
		await frames(8)
		await pf(8)
		var a: Array = await _settled(b)
		var p0: Vector3 = b.get("_roof").slot_local(0)
		verdict("%s ступень %d (%s): ноги всех %d стрелков на досках настила" % [tag, lv, String(b.get("_evo_shown")).get_file(), int(a[1])],
			int(a[1]) > 0 and int(a[0]) == 0, "вне настила %d" % int(a[0]))
		verdict("%s ступень %d: спрайты (%d) и бойцы стоят на местах этой ступени" % [tag, lv, int(a[4])],
			int(a[4]) > 0 and float(a[2]) < 0.02 and float(a[3]) < 0.02, "спрайт %.3f м, боец %.3f м" % [float(a[2]), float(a[3])])
		if tag.begins_with("B"):
			verdict("%s ступень %d: гарнизон стоит на ближней половине настила, по оси (уход назад < 0.3 полуоси)" % [tag, lv], float(a[5]) < 0.3, "%.2f" % float(a[5]))
		if prev.is_finite() and String(b.get("_evo_shown")) != "":
			print("    место 0 сдвинулось на %.2f м" % p0.distance_to(prev))
		prev = p0
	# Все места cap (а не только занятые) — тоже на досках
	var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
	var roof = b.get("_roof")
	var out := 0
	for i in range(int(roof.cap)):
		if not _on_deck(deck, _to_px(b, deck, roof.slot_local(i))):
			out += 1
	verdict("%s: все %d мест крыши (полный гарнизон) на досках" % [tag, int(roof.cap)], out == 0, "вне настила %d" % out)
