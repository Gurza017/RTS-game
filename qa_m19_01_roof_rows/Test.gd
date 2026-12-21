extends "res://qa_m18_13_roof_seat/Test.gd"
## МАТРИЦА 19.12.2026, правка 1: ПОСАДКА СТРЕЛКОВ РЯДАМИ И КОЛЬЦОМ.
## Бараки: ровные полные шеренги на всю ширину настила, без одиночки в
## отдельном ряду и без дыр после улучшения. Башня: один в центре, остальные
## кольцом через равные углы. Крепость: середина и обе полубашни заняты,
## полубашни — поровну. Все ноги — на досках настила (помощники стенда 18-13).
## A/B: knob=roof_seat_rows:0 — прежняя ромбовая раскладка (одиночки в рядах).
## godot --headless --path . res://qa_m19_01_roof_rows/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_01_roof_rows"

## Места гарнизона в px кадра
func _seats(b: Building) -> Array:
	var roof = b.get("_roof")
	var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
	var men: int = int(b.call("roof_men_now")) if b.has_method("roof_men_now") else 0
	var out: Array = []
	for i in range(mini(men, int(roof.cap))):
		out.append(_to_px(b, deck, roof.slot_local(i)))
	return out

## Ряды: места с одной высотой (допуск 2 px) → размеры рядов сверху вниз
func _rows(pts: Array) -> Array:
	var ys: Array = []
	var ns: Array = []
	for p in pts:
		var hit := -1
		for i in range(ys.size()):
			if absf(float(ys[i]) - (p as Vector2).y) <= 2.0:
				hit = i
				break
		if hit < 0:
			ys.append((p as Vector2).y)
			ns.append(1)
		else:
			ns[hit] = int(ns[hit]) + 1
	return ns

func _off_deck(b: Building, pts: Array) -> int:
	var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
	var n := 0
	for p in pts:
		if not _on_deck(deck, p):
			n += 1
	return n

func _cases() -> void:
	var on: bool = _Opt.roof_seat_rows
	print("roof_seat_rows = ", on)
	var at: Vector3 = flat_spot(120.0, 60.0)
	if not at.is_finite():
		at = Vector3(120, 0, 120)
	print("\n═════ A. Бараки: полные шеренги ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, at + Vector3(20, 0, 20)) as Castle
	await frames(8)
	var lone_total := 0
	for lv in range(1, bar.def_max() + 1):
		bar.def_apply(lv)
		await frames(8)
		await pf(8)
		await _settled(bar)
		var pts: Array = _seats(bar)
		var rows: Array = _rows(pts)
		var lone := 0
		for r in rows:
			if int(r) == 1 and pts.size() > 1:
				lone += 1
		lone_total += lone
		var mx := 0
		var mn := 999
		for r in rows:
			mx = maxi(mx, int(r))
			mn = mini(mn, int(r))
		print("  ступень %d: стрелков %d, ряды %s, вне настила %d" % [lv, pts.size(), str(rows), _off_deck(bar, pts)])
		if on:
			verdict("A бараки ступень %d: нет одиночки в отдельном ряду, ряды ровные (разница ≤ 1)" % lv, pts.size() > 0 and lone == 0 and mx - mn <= 1, str(rows))
			verdict("A бараки ступень %d: все на досках настила" % lv, _off_deck(bar, pts) == 0, "")
	if not on:
		verdict("A (ручка выкл.) у бараков есть одиночка в отдельном ряду", lone_total > 0, "%d" % lone_total)

	print("\n═════ B. Башня: центр и кольцо ═════")
	var tw := _bld("res://scripts/Tower.gd", P, at + Vector3(50, 0, 20)) as Castle
	await frames(8)
	for lv in [0, 3]:
		if lv > 0:
			tw.call("fort_apply", lv)
		await frames(8)
		await pf(8)
		await _settled(tw)
		var pts2: Array = _seats(tw)
		var deck: Array = _GS.evo_deck(String(tw.call("evo_art_key")), int(tw.call("evo_art_level")))
		var z: Array = deck[2]
		var rr: Array = []
		var ring: Array = []
		var centre := 0
		for p in pts2:
			# В осях кольца раскладки (доли полуосей настила RING_AX / RING_AY)
			var dx: float = ((p as Vector2).x - float(z[0])) / (float(z[2]) * _RG.RING_AX)
			var dy: float = ((p as Vector2).y - float(z[1])) / (float(z[3]) * _RG.RING_AY)
			var r: float = sqrt(dx * dx + dy * dy)
			if r < 0.2:
				centre += 1
			else:
				rr.append(r)
				ring.append([atan2(dy, dx), p])
		var rmin := INF
		var rmax := 0.0
		for r in rr:
			rmin = minf(rmin, float(r))
			rmax = maxf(rmax, float(r))
		# Соседи по кольцу — на равных промежутках (хорда в px кадра)
		ring.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
		var gmin := INF
		var gmax := 0.0
		for i in range(ring.size()):
			var g: float = ((ring[(i + 1) % ring.size()] as Array)[1] as Vector2).distance_to((ring[i] as Array)[1] as Vector2)
			gmin = minf(gmin, g)
			gmax = maxf(gmax, g)
		print("  ступень %d: стрелков %d — в центре %d, на кольце %d (радиус %.2f-%.2f от кольца раскладки, промежуток %.1f-%.1f px), вне настила %d" % [
			lv, pts2.size(), centre, rr.size(), rmin, rmax, gmin, gmax, _off_deck(tw, pts2)])
		if on:
			verdict("B башня ступень %d: один в центре, остальные на одном кольце" % lv, centre == 1 and rr.size() >= 3 and rmin > 0.75 and rmax < 1.2,
				"центр %d, кольцо %d, радиус %.2f-%.2f" % [centre, rr.size(), rmin, rmax])
			verdict("B башня ступень %d: по кольцу без сгущений и дыр (соседние промежутки на экране различаются меньше чем в 1,75 раза)" % lv, rr.size() >= 3 and gmax <= gmin * 1.75, "%.1f-%.1f px" % [gmin, gmax])
			verdict("B башня ступень %d: все на досках настила" % lv, _off_deck(tw, pts2) == 0, "")
		elif lv == 0:
			verdict("B (ручка выкл.) башня — не кольцо", not (centre == 1 and rr.size() >= 3 and rmin > 0.75 and rmax < 1.2 and gmax <= gmin * 1.75), "центр %d, радиус %.2f-%.2f" % [centre, rmin, rmax])

	print("\n═════ C. Крепость: середина и полубашни ═════")
	var keep := _bld("res://scripts/Castle.gd", P, at + Vector3(85, 0, 20)) as Castle
	await frames(8)
	for lv in range(1, keep.def_max() + 1):
		keep.def_apply(lv)
		await frames(8)
		await pf(8)
		await _settled(keep)
		var pts3: Array = _seats(keep)
		var deck3: Array = _GS.evo_deck(String(keep.call("evo_art_key")), int(keep.call("evo_art_level")))
		var cnt: Array = [0, 0, 0]
		for p in pts3:
			var best := 0
			var bd := INF
			for zi in range(3):
				var zz: Array = deck3[2 + zi]
				var d: float = Vector2(((p as Vector2).x - float(zz[0])) / float(zz[2]), ((p as Vector2).y - float(zz[1])) / float(zz[3])).length()
				if d < bd:
					bd = d
					best = zi
			cnt[best] = int(cnt[best]) + 1
		print("  ступень %d: стрелков %d — середина %d, левая полубашня %d, правая %d; вне настила %d" % [lv, pts3.size(), cnt[0], cnt[1], cnt[2], _off_deck(keep, pts3)])
		if on:
			verdict("C крепость ступень %d: середина занята, полубашни поровну" % lv, int(cnt[0]) > 0 and int(cnt[1]) == int(cnt[2]), str(cnt))
			verdict("C крепость ступень %d: все на досках настила" % lv, _off_deck(keep, pts3) == 0, "")
			if lv == keep.def_max():
				verdict("C крепость, последняя ступень: заняты и середина, и обе полубашни", int(cnt[0]) > 0 and int(cnt[1]) > 0 and int(cnt[2]) > 0, str(cnt))
