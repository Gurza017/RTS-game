extends "res://qa_m19_01_roof_rows/Test.gd"
## МАТРИЦА 19.12.2026, правка 14: ВЕРХНЯЯ СТУПЕНЬ — НАСТИЛ ЗАНЯТ ЦЕЛИКОМ.
## Крепость и бараки на 3-й ступени обороны: стрелков столько, сколько вмещает
## настил по строевой сетке; ряды полные и равные (нет одиночки и дыр), все на
## досках, ряды занимают ширину и глубину настила, потолок отрядов крыши равен
## числу мест (павшие возвращаются до полного настила). Ступени 1-2 не тронуты.
## A/B: knob=roof_fill_top:0 — на 3-й ступени людей столько же, сколько на 2-й.
## godot --headless --path . res://qa_m19_14_roof_fill_top/Test.tscn -- nowait=1
const _TTech := preload("res://scripts/defense/TowerTech.gd")

func _init() -> void:
	STAND = "qa_m19_14_roof_fill_top"

func _roof_cap_sum(b: Castle) -> int:
	var n := 0
	for g in b.garrison:
		if bool((g as Dictionary).get("roof", false)):
			var sq: Variant = GameManager.squads.get(int((g as Dictionary)["sid"]))
			if sq != null:
				n += int((sq as Dictionary).get("roof_cap", 0))
	return n

## Доля ширины и глубины главной зоны настила (за вычетом полей), занятая рядами
func _cover(b: Building, pts: Array) -> Vector2:
	var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
	var z: Array = deck[2]
	var x0 := INF
	var x1 := -INF
	var y0 := INF
	var y1 := -INF
	for p in pts:
		var v: Vector2 = p
		if absf(v.x - float(z[0])) > float(z[2]) or absf(v.y - float(z[1])) > float(z[3]) + 2.0:
			continue
		x0 = minf(x0, v.x)
		x1 = maxf(x1, v.x)
		y0 = minf(y0, v.y)
		y1 = maxf(y1, v.y)
	var w: float = 2.0 * (float(z[2]) - _RG.DECK_SIDE_PAD)
	var d: float = 2.0 * float(z[3]) - _RG.DECK_FRONT_PAD - _RG.DECK_BACK_PAD
	return Vector2((x1 - x0) / w, (y1 - y0) / d)

func _cases() -> void:
	var on: bool = _Opt.roof_fill_top
	print("roof_fill_top = ", on)
	var at: Vector3 = flat_spot(120.0, 60.0)
	if not at.is_finite():
		at = Vector3(120, 0, 120)
	var i := 0
	for sc in ["res://scripts/Barracks.gd", "res://scripts/Castle.gd"]:
		var nm: String = "бараки" if i == 0 else "крепость"
		print("\n═════ %s ═════" % nm)
		var b := _bld(sc, P, at + Vector3(20.0 + 65.0 * float(i), 0, 20)) as Castle
		i += 1
		await frames(8)
		var men: Array = []
		for lv in range(1, b.def_max() + 1):
			b.def_apply(lv)
			await frames(8)
			await pf(8)
			await _settled(b)
			men.append(_seats(b).size())
		var pts: Array = _seats(b)
		# Ряды главной зоны (прямоугольный настил)
		var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
		var z: Array = deck[2]
		var mid: Array = []
		for p in pts:
			if absf((p as Vector2).x - float(z[0])) <= float(z[2]) and absf((p as Vector2).y - float(z[1])) <= float(z[3]) + 2.0:
				mid.append(p)
		var rows: Array = _rows(mid)
		var mx := 0
		var mn := 999
		for r in rows:
			mx = maxi(mx, int(r))
			mn = mini(mn, int(r))
		var cv: Vector2 = _cover(b, pts)
		var roof = b.get("_roof")
		print("  стрелков по ступеням %s; ступень 3: ряды настила %s, занято ширины %.0f %%, глубины %.0f %%, мест по сетке %d, потолок отрядов %d, вне настила %d" % [
			str(men), str(rows), cv.x * 100.0, cv.y * 100.0, int(roof.deck_capacity()), _roof_cap_sum(b), _off_deck(b, pts)])
		if on:
			verdict("A %s: на 3-й ступени стрелков больше, чем на 2-й" % nm, int(men[2]) > int(men[1]), "%d → %d" % [men[1], men[2]])
			verdict("B %s: стрелков ровно столько, сколько мест настила" % nm, int(men[2]) == int(roof.deck_capacity()), "%d из %d" % [men[2], int(roof.deck_capacity())])
			verdict("C %s: ряды полные и равные (нет одиночки и хвоста)" % nm, rows.size() >= 2 and mx == mn, str(rows))
			verdict("D %s: ряды занимают настил (ширина ≥ 90 %%, глубина ≥ 80 %%)" % nm, cv.x >= 0.9 and cv.y >= 0.8, "%.0f %% / %.0f %%" % [cv.x * 100.0, cv.y * 100.0])
			verdict("E %s: все на досках настила" % nm, _off_deck(b, pts) == 0, "")
			verdict("F %s: потолок отрядов крыши = числу мест (павшие вернутся до полного)" % nm, _roof_cap_sum(b) == int(men[2]), "%d" % _roof_cap_sum(b))
		else:
			verdict("A (ручка выкл.) %s: на 3-й ступени людей столько же, сколько на 2-й" % nm, int(men[2]) == int(men[1]), "%d → %d" % [men[1], men[2]])
		verdict("G %s: ступени 1-2 не тронуты" % nm, int(men[0]) == _TTech.roof_men(b.building_id) and int(men[1]) == _TTech.roof_men(b.building_id) * (2 if nm == "крепость" else 1), "%d, %d" % [men[0], men[1]])
		# Павший возвращается (темп гарнизона — секунды на бойца): убираем троих,
		# ждём двоих — выше прежнего потолка отряда
		if on:
			var sid: int = 0
			for g in b.garrison:
				if bool((g as Dictionary).get("roof", false)):
					sid = int((g as Dictionary)["sid"])
			var mem: Array = (GameManager.squads[sid]["members"] as Array).duplicate()
			for k in range(3):
				(mem[k] as Unit)._die()
			await pf(4)
			var low: int = b.roof_men_now()
			var t := 0
			while b.roof_men_now() < low + 2 and t < 3600:
				await pf(10)
				t += 10
			verdict("H %s: павшие возвращаются и выше прежнего потолка отряда" % nm, low < int(men[2]) and b.roof_men_now() >= low + 2 and b.roof_men_now() > int(men[1]),
				"%d → %d (прежний потолок %d)" % [low, b.roof_men_now(), int(men[1])])
