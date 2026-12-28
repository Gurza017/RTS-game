extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## КАРТЫ «MAIN 2» И «MAIN 3» (ТЗ 22.12.2026)
## ═════════════════════════════════════════════════════════════════════════════
## Собираются этим кодом в res://maps/<имя>.ttsmap сценой qa_m21_maps/Build.tscn.
## Main снимает qa_m21_maps/Capture.tscn с зерна сейва владельца — здесь её нет.
##
## MAIN 2 (450 × 329 м) — Main плюс полосы по 38 м сверху и снизу. Река, брод,
## базы, рудники, пни и лагерь орды — на прежних местах. В верховье реки —
## гора с разрушенной крепостью: река вытекает из-под её южной стены.
##
## MAIN 3 «Гиблый лес» (460 × 300 м) — кооп: два старта на юге, река с тремя
## бродами поперёк, за ней тёмный лес с развалинами, пни троллей, два лагеря
## орды и крепость на холме в середине севера.
##
## ── КРЕПОСТЬ (_fort): ТРИ ЯРУСА, местные координаты (lx вправо, lz к камере) ──
##   низ 0 м    — земля у подножия, рвы (−0.75 м) и колья перед подъёмами;
##   средний 4 м — |lx| ≤ 58, lz −18…32: балконы и двор, стена по южной кромке;
##   верх 8 м   — |lx| ≤ 26, lz −12…8: цитадель в (0, −5);
##   хребет 12 м за крепостью. Подъёмы 14 м шириной, уклон 1:3 (порог скалы
##   0.45): низ → середина в lx = ±34, середина → верх в lx = 0 и с боков.
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _Kit := preload("res://scripts/map/BuiltinMaps.gd")

const TITLES := ["Main 2", "Main 3", "Main 4"]
const H_MID := 4.0
const H_TOP := 8.0
const H_RIDGE := 12.0
const RAMP_W := 7.0
const RAMP_X := 34.0
const GROW_Z := 38.0
const FORT2 := Vector2(32.0, -136.0)
const FORT3 := Vector2(6.0, -84.0)

static func build(nm: String) -> Dictionary:
	if nm == "Main 2":
		return _main2()
	if nm == "Main 3":
		return _main3()
	if nm == "Main 4":
		return _main4()
	return {}

# ── крепость ─────────────────────────────────────────────────────────────────
## Высота яруса в местной точке; −1 — земля вне горы
static func fort_h(lx: float, lz: float) -> float:
	var ax: float = absf(lx)
	if lz < -18.0:
		return H_RIDGE if ax <= 62.0 and lz >= -30.0 else -1.0
	if ax <= 26.0 and lz >= -12.0 and lz <= 8.0:
		return H_TOP
	if ax <= RAMP_W and lz > 8.0 and lz <= 20.0:
		return H_TOP - (H_TOP - H_MID) * (lz - 8.0) / 12.0
	if ax > 26.0 and ax <= 38.0 and lz >= -9.0 and lz <= 5.0:
		return H_TOP - (H_TOP - H_MID) * (ax - 26.0) / 12.0
	# Бока неровные, передние углы срезаны — гора, а не помост
	if ax <= 57.0 + 2.5 * sin(lz * 0.31 + signf(lx)) and lz <= 32.0 and ax + lz * 0.7 <= 76.0:
		return H_MID
	if absf(ax - RAMP_X) <= RAMP_W and lz > 32.0 and lz <= 44.0:
		return H_MID * (1.0 - (lz - 32.0) / 12.0)
	return -1.0

static func _p(objs: Array, c: Vector2, id: String, lx: float, lz: float, s: float = 1.0, m: int = 0, r: int = 0) -> void:
	var o: Dictionary = {"t": "prop", "id": id, "x": snappedf(c.x + lx, 0.01), "z": snappedf(c.y + lz, 0.01), "s": s}
	if m != 0: o["m"] = 1
	if r != 0: o["r"] = r
	objs.append(o)

static func _fort(m: Dictionary, c: Vector2) -> void:
	var elev: PackedByteArray = m["elev"]
	var ground: PackedByteArray = m["ground"]
	var water: PackedByteArray = m["water"]
	var block: PackedByteArray = m["block"]
	for i in range(elev.size()):
		var p: Vector2 = _Kit._cell_pos(m, i) - c
		if absf(p.x) > 70.0 or p.y < -40.0 or p.y > 68.0:
			continue
		var h: float = fort_h(p.x, p.y)
		if h < 0.0 and p.y < -30.0 and absf(p.x) <= 62.0:
			# хребет до кромки карты (Main 2); на Main 3 за горой — земля
			if c.y + p.y < -float(m["half_z"]) + 6.0: h = H_RIDGE
		if h >= 0.0:
			elev[i] = 128 + int(round(h / _CMap.ELEV_Q))
			water[i] = 0
			block[i] = 0
			ground[i] = _CMap.G_STONE if h >= H_TOP - 0.1 or (p.y > -18.0 and h != H_MID) or h == H_RIDGE else _CMap.G_DARK
			continue
		# Рвы перед подъёмами: дуги по 12 м с проходом 10 м посередине
		if water[i] == 0:
			var dx: float = absf(absf(p.x) - RAMP_X)
			var zc: float = 57.0 - dx * 0.18
			if dx >= 5.0 and dx <= 17.0 and absf(p.y - zc) <= 2.0:
				elev[i] = 128 - 3
				ground[i] = _CMap.G_SCORCH
			elif dx <= 19.0 and p.y > 44.0 and p.y < 62.0:
				ground[i] = _CMap.G_SCORCH if dx < 5.0 else _CMap.G_DARK
	m["elev"] = elev; m["ground"] = ground; m["water"] = water; m["block"] = block
	var o: Array = m["objects"]
	o.append({"t": "citadel", "guard": true, "x": c.x, "z": c.y - 5.0})
	# ── ВЕРХ: плиты, задняя стена, башни, остатки парапета ──
	for px in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		_p(o, c, "paving", px, -2.0, 1.0, 0 if int(px / 8.0) % 2 == 0 else 1)
	_p(o, c, "wall_vines", -19.0, -10.6)
	_p(o, c, "arcade_ruin", 18.0, -10.6)
	_p(o, c, "tower_round", -23.0, 5.0)
	_p(o, c, "tower_round", 23.0, 5.0, 1.0, 1)
	# Парапет — в 2.5 м от кромки: ближе рисунок сползает по стене обрыва
	_p(o, c, "ruin_left", -18.0, 5.4, 0.8)
	_p(o, c, "ruin_gap", -12.6, 5.4, 0.7)
	_p(o, c, "ruin_split", 12.4, 5.4, 0.75)
	_p(o, c, "ruin_right", 18.0, 5.4, 0.8)
	for sx in [-1.0, 1.0]:
		_p(o, c, "fire_stone", 9.6 * sx, 4.5)
		_p(o, c, "flag_yellow", 12.0 * sx, -4.0, 1.3)
		_p(o, c, "gargoyle_b" if sx < 0.0 else "gargoyle_c", 10.2 * sx, 21.4)
		# Ступени: два полотна на подъём
		for h2 in [-3.5, 3.5]:
			_p(o, c, "stairs", h2, 14.0) if sx > 0.0 else null
			_p(o, c, "stairs", RAMP_X * sx + h2, 38.0)
			_p(o, c, "stairs", 32.0 * sx, -2.0 + h2, 1.0, 0, 1 if sx < 0.0 else 3)
	# ── СРЕДНИЙ ЯРУС: стена по кромке (проходы у подъёмов), двор ──
	for w in [["ruin_window", -47.0, 0.85], ["ruin_edge", -23.5, 0.9], ["wall_moss", -19.0, 0.85],
			["ruin_breach", -12.2, 0.85], ["ruin_gap", -5.0, 0.8], ["wall_vines", 1.4, 0.85], ["ruin_left", 6.8, 0.85],
			["wall_low", 13.0, 0.85], ["broken_f", 17.4, 0.9], ["broken_e", 22.0, 0.9], ["ruin_vines", 47.0, 0.75]]:
		_p(o, c, String(w[0]), float(w[1]), 29.4, float(w[2]))
	for sx2 in [-1.0, 1.0]:
		_p(o, c, "tower_round", 53.5 * sx2, 23.0, 0.9, 0 if sx2 < 0.0 else 1)
		_p(o, c, "fire_a", (RAMP_X - 8.6) * sx2, 28.6)
		_p(o, c, "fire_b", (RAMP_X + 8.6) * sx2, 28.6)
		_p(o, c, "barrels", 45.0 * sx2, 16.0)
		_p(o, c, "crate", 47.4 * sx2, 17.0)
		_p(o, c, "rubble_c", 20.0 * sx2, 24.0)
		_p(o, c, "stakes_a", 50.0 * sx2, 8.0)
		_p(o, c, "wall_bastion", 48.0 * sx2, -15.6)
		_p(o, c, "keep_wall", 34.0 * sx2, -15.6, 0.9)
		_p(o, c, "flag_torn", 40.0 * sx2, 12.0)
		_p(o, c, "campfire", 22.0 * sx2, 14.5)
		_p(o, c, "paving", 38.0 * sx2, 22.0)
		_p(o, c, "paving", 30.0 * sx2, 22.0, 1.0, 1)
		# ── ПОДНОЖИЕ: рогатки, ежи, колья, валуны ──
		for q in [[-13.0, "stakes_b"], [-10.0, "stakes_c"], [10.0, "stakes_a"], [13.0, "stakes_b"]]:
			_p(o, c, String(q[1]), RAMP_X * sx2 + float(q[0]), 49.0)
		for q2 in [[-8.0, "hedgehog_a"], [8.0, "hedgehog_b"], [-15.0, "hedgehog_c"], [15.0, "hedgehog_a"]]:
			_p(o, c, String(q2[1]), RAMP_X * sx2 + float(q2[0]), 61.5)
		_p(o, c, "torch", RAMP_X * sx2 - 6.0, 55.0)
		_p(o, c, "torch", RAMP_X * sx2 + 6.0, 55.0)
		_p(o, c, "rock_big", 62.5 * sx2, 34.0, 1.0, 0 if sx2 < 0.0 else 1)
		_p(o, c, "rock_a", 64.0 * sx2, 12.0, 1.2)
		_p(o, c, "rock_c", 63.0 * sx2, -6.0, 1.2)
		_p(o, c, "rock_d", 52.0 * sx2, 37.0)
		_p(o, c, "rubble_d", 24.0 * sx2, 36.5)
		_p(o, c, "ruin_right" if sx2 < 0.0 else "ruin_left", 48.0 * sx2, 46.0, 0.9)

## Развалины вне крепости: кусок стены с обломками вокруг точки
static func _ruins(m: Dictionary, c: Vector2, kind: int) -> void:
	var o: Array = m["objects"]
	var sets: Array = [
		[["ruin_vines", 0.0, 0.0], ["ruin_left", 7.5, 1.0], ["stones", -5.5, 2.0], ["flag_torn", 3.0, 2.6]],
		[["arcade_ruin", 0.0, 0.0], ["rubble_c", 6.5, 2.0], ["gargoyle_a", -7.0, 1.6]],
		[["tower_round", 0.0, 0.0], ["ruin_split", 5.0, 0.6], ["rubble_d", -4.4, 1.4], ["torch", 2.6, 2.4]],
		[["broken_b", -3.0, 0.0], ["broken_h", 1.6, 0.4], ["rubble_a", 5.4, 1.2], ["barrels", -6.0, 1.4]],
		[["palisade_broken", -2.6, 0.0], ["stakes_c", 1.4, 0.8], ["hedgehog_b", 5.0, 1.4], ["fire_barrel", -5.6, 1.0]],
		[["gate_old", 0.0, 0.0], ["ruin_right", -6.6, 0.2], ["ruin_left", 6.6, 0.2], ["rock_b", 9.4, 1.6]]]
	for q in sets[kind % sets.size()]:
		_p(o, c, String(q[0]), float(q[1]), float(q[2]))

# ═════════════════════════════════════════════════════════════════════════════
# MAIN 2
# ═════════════════════════════════════════════════════════════════════════════
## Ось русла — формула генератора (Main.river_x), чтобы новая вода продолжила старую
static func river_x(z: float) -> float:
	return -28.0 * sin(z * 0.0175) + 5.0 * sin(z * 0.045)

static func _main2() -> Dictionary:
	var src: Dictionary = _CMap.from_json(FileAccess.get_file_as_string("res://maps/Main.ttsmap"))
	if src.is_empty():
		return {}
	var hz0: float = float(src["half_z"])
	var m: Dictionary = _CMap.new_map(float(src["half_x"]), hz0 + GROW_Z, "Main 2")
	for k in ["water", "ground", "block", "elev"]:
		var a: PackedByteArray = m[k]
		var b: PackedByteArray = src[k]
		for i in range(a.size()):
			var p: Vector2 = _Kit._cell_pos(m, i)
			if absf(p.y) < hz0 - 0.5:
				a[i] = b[_Kit._cell_at(src, p)]
			elif k == "water" and absf(p.x - river_x(p.y)) < 10.75:
				a[i] = _CMap.W_DEEP
			elif k == "ground" and sin(p.x * 0.037 + p.y * 0.023) + 0.6 * sin(p.x * 0.011 - p.y * 0.049 + 2.0) < -0.9:
				a[i] = _CMap.G_DARK
		m[k] = a
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	var objs: Array = m["objects"]
	for o0 in src["objects"]:
		var o: Dictionary = (o0 as Dictionary).duplicate()
		var x: float = float(o["x"])
		var z: float = float(o["z"])
		var t: String = String(o["t"])
		if _in_fort(Vector2(x, z), FORT2):
			if t != "start":
				continue
		# Старт слота 4 стоял у подножия будущей крепости
		if t == "start" and int(o["slot"]) == 3:
			o["x"] = 70.0
			o["z"] = 138.0
		# Старая кромка леса — теперь середина: две трети стены убираются
		if t == "tree" and absf(z) > hz0 - 16.0 and rng.randf() < 0.66:
			continue
		objs.append(o)
	# Новые полосы: жилы, каменоломни, лес, мелочь
	var pl := _Kit.Planter.new()
	pl.m = m; pl.rng = rng; pl.objs = objs
	pl.keep = [Vector2(70.0, 138.0)]
	pl.n_bases = 1
	for q in [["gold", -120.0, -146.0], ["stone", -90.0, -150.0], ["gold", 150.0, -146.0], ["stone", 126.0, -150.0],
			["gold", -110.0, 146.0], ["stone", -80.0, 150.0], ["gold", 140.0, 146.0], ["stone", 28.0, 148.0]]:
		objs.append({"t": "ore", "res": String(q[0]), "x": float(q[1]), "z": float(q[2])})
		pl.keep.append(Vector2(float(q[1]), float(q[2])))
	pl.roads = [[Vector2(-150.0, -132.0), Vector2(-40.0, -132.0)], [Vector2(110.0, -132.0), Vector2(190.0, -132.0)],
		[Vector2(-190.0, 134.0), Vector2(-30.0, 134.0)], [Vector2(0.0, 134.0), Vector2(200.0, 134.0)]]
	_fort(m, FORT2)
	for g in [[-190.0, -148.0, 30.0, 12.0, 170], [-60.0, -154.0, 18.0, 8.0, 60], [196.0, -146.0, 26.0, 14.0, 130],
			[-190.0, 150.0, 30.0, 10.0, 150], [-40.0, 156.0, 24.0, 6.0, 60], [100.0, 156.0, 22.0, 6.0, 60], [198.0, 148.0, 24.0, 12.0, 130]]:
		pl.grove(Vector2(float(g[0]), float(g[1])), float(g[2]), float(g[3]), int(g[4]))
	for z2 in [-144.0, 146.0]:
		for x2 in [-160.0, -90.0, 110.0, 170.0]:
			pl.deco(Vector2(x2, z2), 28.0, [0, 1, 2, 4, 5, 6, 10, 11, 14], 26)
	_ruins(m, Vector2(-40.0, -118.0), 2)
	_ruins(m, Vector2(112.0, -120.0), 0)
	_ruins(m, Vector2(-60.0, 142.0), 3)
	_ruins(m, Vector2(-66.0, -128.0), 5)
	_drop_nature_on_props(m)
	return m

static func _in_fort(p: Vector2, c: Vector2) -> bool:
	var q: Vector2 = p - c
	return absf(q.x) <= 68.0 and q.y <= 66.0 and q.y >= -34.0

## Деревья и кусты, выросшие в стенах и на ступенях
static func _drop_nature_on_props(m: Dictionary) -> void:
	var props: Array = _CMap.objects_of(m, "prop")
	var out: Array = []
	for o in m["objects"]:
		var d: Dictionary = o
		var t: String = String(d["t"])
		var bad := false
		if t == "tree" or t == "bush" or t == "deco":
			for q in props:
				if absf(float(q["x"]) - float(d["x"])) < 5.0 and absf(float(q["z"]) - float(d["z"])) < 3.0:
					bad = true
					break
		if not bad:
			out.append(d)
	m["objects"] = out

# ═════════════════════════════════════════════════════════════════════════════
# MAIN 3 — ГИБЛЫЙ ЛЕС
# ═════════════════════════════════════════════════════════════════════════════
const M3_STARTS := [Vector2(-120.0, 112.0), Vector2(120.0, 112.0), Vector2(-200.0, 96.0), Vector2(200.0, 96.0)]
const M3_FORDS := [-140.0, 6.0, 146.0]
const M3_CAMP := Vector2(176.0, -104.0)
const M3_CAMP2 := Vector2(-176.0, -110.0)

static func _m3_river(x: float) -> float:
	return 34.0 + 9.0 * sin(x * 0.021 + 0.6) + 4.0 * sin(x * 0.053)

static func _main3() -> Dictionary:
	var m: Dictionary = _CMap.new_map(230.0, 150.0, "Main 3")
	var water: PackedByteArray = m["water"]
	var ground: PackedByteArray = m["ground"]
	var elev: PackedByteArray = m["elev"]
	# Холмы — до воды: пологие (подъём 2.5-4 м на 26-34 м), ходят везде
	for h in [[-88.0, -12.0, 28.0, 3.5], [84.0, -14.0, 30.0, 3.5], [-128.0, -52.0, 34.0, 4.0], [120.0, -50.0, 30.0, 3.5],
			[-60.0, 84.0, 28.0, 2.5], [60.0, 84.0, 28.0, 2.5], [-206.0, -20.0, 26.0, 3.0], [208.0, -18.0, 26.0, 3.0]]:
		_Kit._hill(m, elev, Vector2(float(h[0]), float(h[1])), float(h[2]), float(h[3]))
	for i in range(water.size()):
		var p: Vector2 = _Kit._cell_pos(m, i)
		var n: float = sin(p.x * 0.041 + p.y * 0.027) + 0.7 * sin(p.x * 0.017 - p.y * 0.053 + 1.0)
		# Север — мёртвая земля, юг живее
		ground[i] = _CMap.G_DARK if n > -0.7 else (_CMap.G_SCORCH if p.y < 20.0 else _CMap.G_GRASS)
		var d: float = absf(p.y - _m3_river(p.x))
		if d < 15.0:
			elev[i] = 128 + int(round(float(int(elev[i]) - 128) * clampf((d - 9.0) / 6.0, 0.0, 1.0)))
		if d < 8.5:
			water[i] = _CMap.W_DEEP
			for f in M3_FORDS:
				if absf(p.x - float(f)) <= 15.0:
					water[i] = _CMap.W_FORD
					ground[i] = _CMap.G_SAND
	m["water"] = water; m["ground"] = ground; m["elev"] = elev
	_fort(m, FORT3)
	# Скальные гряды по бокам крепости: к ней — с юга или долгим обходом
	_Kit._rocks(m, [Vector2(-92.0, -92.0), Vector2(-96.0, -80.0), Vector2(-90.0, -106.0), Vector2(104.0, -92.0), Vector2(108.0, -80.0), Vector2(102.0, -106.0)], 7.0)
	var objs: Array = m["objects"]
	for s in range(4):
		objs.append({"t": "start", "slot": s, "x": M3_STARTS[s].x, "z": M3_STARTS[s].y})
	objs.append({"t": "camp", "x": M3_CAMP.x, "z": M3_CAMP.y})
	objs.append({"t": "camp", "x": M3_CAMP2.x, "z": M3_CAMP2.y})
	for e in [Vector2(226.0, -60.0), Vector2(-226.0, -70.0), Vector2(150.0, -146.0), Vector2(-150.0, -146.0)]:
		objs.append({"t": "entry", "x": e.x, "z": e.y})
	var rng := RandomNumberGenerator.new()
	rng.seed = 66613
	var pl := _Kit.Planter.new()
	pl.m = m; pl.rng = rng; pl.objs = objs
	pl.keep = M3_STARTS.duplicate()
	pl.n_bases = 2
	for l in [Vector2(-70.0, -52.0), Vector2(90.0, -48.0)]:
		objs.append({"t": "lair", "x": l.x, "z": l.y})
		pl.keep.append(l)
	for mn in [[-60.0, 58.0, -1, true], [66.0, 60.0, -1, true], [136.0, -92.0, 2, true]]:
		objs.append({"t": "mine", "own": int(mn[2]), "guard": bool(mn[3]), "x": float(mn[0]), "z": float(mn[1])})
		pl.keep.append(Vector2(float(mn[0]), float(mn[1])))
	for q in [["gold", -146.0, 128.0], ["stone", -96.0, 132.0], ["gold", 146.0, 128.0], ["stone", 96.0, 132.0], ["gold", -10.0, 128.0],
			["stone", 14.0, 130.0], ["gold", -212.0, 118.0], ["stone", 212.0, 118.0], ["gold", -150.0, -20.0], ["stone", -110.0, -8.0],
			["gold", 156.0, -20.0], ["stone", 126.0, -6.0], ["gold", 6.0, 2.0]]:
		objs.append({"t": "ore", "res": String(q[0]), "x": float(q[1]), "z": float(q[2])})
		pl.keep.append(Vector2(float(q[1]), float(q[2])))
	pl.keep.append_array([M3_CAMP, M3_CAMP2])
	pl.roads = [[M3_STARTS[0], Vector2(-140.0, 34.0)], [M3_STARTS[1], Vector2(146.0, 34.0)], [M3_STARTS[0], Vector2(6.0, 60.0)],
		[M3_STARTS[1], Vector2(6.0, 60.0)], [Vector2(6.0, 60.0), Vector2(6.0, -10.0)], [Vector2(6.0, -10.0), Vector2(-28.0, -30.0)],
		[Vector2(6.0, -10.0), Vector2(40.0, -30.0)], [Vector2(-140.0, 34.0), Vector2(-140.0, -60.0)], [Vector2(146.0, 34.0), Vector2(150.0, -60.0)],
		[Vector2(-140.0, -60.0), M3_CAMP2], [Vector2(150.0, -60.0), M3_CAMP], [Vector2(-140.0, -30.0), Vector2(-28.0, -20.0)],
		[Vector2(148.0, -30.0), Vector2(40.0, -20.0)], [M3_STARTS[2], M3_STARTS[0]], [M3_STARTS[3], M3_STARTS[1]]]
	for ruin in [[-104.0, 4.0, 0], [-36.0, 14.0, 3], [52.0, 12.0, 1], [112.0, 12.0, 2], [-168.0, -44.0, 1], [184.0, -40.0, 0],
			[-120.0, 62.0, 4], [120.0, 60.0, 4], [0.0, 92.0, 2], [-140.0, 4.0, 5], [146.0, 2.0, 5], [-124.0, -90.0, 3], [150.0, -128.0, 3], [-30.0, -132.0, 1]]:
		var rp := Vector2(float(ruin[0]), float(ruin[1]))
		_ruins(m, rp, int(ruin[2]))
		pl.keep.append(rp)
	# Крепость держит поляну вокруг себя
	for kx in [-60.0, -34.0, 0.0, 34.0, 60.0]:
		for kz in [-20.0, 0.0, 20.0, 40.0, 56.0]:
			pl.keep.append(FORT3 + Vector2(kx, kz))
	for g in [[-100.0, -24.0, 34.0, 16.0, 190], [104.0, -30.0, 34.0, 16.0, 190], [-200.0, -40.0, 24.0, 40.0, 260], [204.0, -40.0, 22.0, 40.0, 240],
			[-120.0, -130.0, 40.0, 14.0, 180], [90.0, -134.0, 40.0, 12.0, 160], [-196.0, 44.0, 30.0, 20.0, 190], [196.0, 44.0, 30.0, 20.0, 190],
			[-56.0, 106.0, 24.0, 20.0, 130], [62.0, 108.0, 24.0, 20.0, 130], [-150.0, 78.0, 18.0, 14.0, 80], [150.0, 78.0, 18.0, 14.0, 80],
			[-30.0, -8.0, 20.0, 10.0, 60], [44.0, -6.0, 18.0, 8.0, 50], [-180.0, 140.0, 44.0, 7.0, 110], [180.0, 140.0, 44.0, 7.0, 110], [0.0, 143.0, 60.0, 5.0, 90]]:
		pl.grove(Vector2(float(g[0]), float(g[1])), float(g[2]), float(g[3]), int(g[4]))
	for z3 in [-60.0, 0.0, 70.0, 120.0]:
		for x3 in [-180.0, -100.0, -20.0, 60.0, 140.0, 200.0]:
			pl.deco(Vector2(x3, z3), 40.0, [14, 15, 4, 5, 6, 10, 1] if z3 < 20.0 else [0, 1, 2, 3, 10, 11, 5], 16)
	for sg in [Vector2(-8.0, 64.0), Vector2(-134.0, 66.0), Vector2(138.0, 66.0)]:
		objs.append({"t": "deco", "k": 16, "s": 1.0, "x": sg.x, "z": sg.y})
	# Мрачный сеттинг: хвойный лес вместо жёлтых берёз, на севере — сухостой
	m["mood"] = "gloom"
	for o in objs:
		if String(o["t"]) == "tree" and int(o["k"]) > 2 and rng.randf() < 0.85:
			o["k"] = int(o["k"]) - 2
	for _i in range(70):
		var dp := Vector2(rng.randf_range(-215.0, 215.0), rng.randf_range(-140.0, 10.0))
		if pl.clear_at(dp, 34.0) and not _in_fort(dp, FORT3):
			_p(objs, dp, "dead_tree", 0.0, 0.0, snappedf(rng.randf_range(0.8, 1.3), 0.05), rng.randi() % 2)
	_drop_nature_on_props(m)
	return m

# ═════════════════════════════════════════════════════════════════════════════
# MAIN 4 — РАЗВАЛИНЫ (ТЗ 22.12.2026, второе письмо): кооп без крепости и захвата
# ═════════════════════════════════════════════════════════════════════════════
## 440 × 300 м. Река наискось с юго-запада на северо-восток, три брода. Союзники —
## на юго-востоке, орда — на северо-западе и севере. Вместо крепости — пять мест
## с развалинами на дорогах: застава, деревня, круг камней, мост, старый тракт
const M4_STARTS := [Vector2(150.0, 104.0), Vector2(60.0, 116.0), Vector2(190.0, 20.0), Vector2(-40.0, 120.0)]
const M4_CAMP := Vector2(-160.0, -96.0)
const M4_CAMP2 := Vector2(60.0, -118.0)
## Ось реки: z по x; броды — по x
const M4_FORDS := [-120.0, 4.0, 128.0]

static func _m4_river(x: float) -> float:
	return 14.0 - x * 0.24 + 11.0 * sin(x * 0.024) + 4.0 * sin(x * 0.061 + 1.0)

static func _main4() -> Dictionary:
	var m: Dictionary = _CMap.new_map(220.0, 150.0, "Main 4")
	var water: PackedByteArray = m["water"]
	var ground: PackedByteArray = m["ground"]
	var elev: PackedByteArray = m["elev"]
	for h in [[-60.0, -36.0, 34.0, 4.0], [58.0, -52.0, 30.0, 3.5], [-150.0, -30.0, 30.0, 3.5], [150.0, -78.0, 34.0, 4.5],
			[-10.0, 74.0, 28.0, 3.0], [104.0, 52.0, 26.0, 2.5], [-140.0, 104.0, 34.0, 4.0], [-206.0, 60.0, 24.0, 3.0], [-40.0, -110.0, 30.0, 3.5]]:
		_Kit._hill(m, elev, Vector2(float(h[0]), float(h[1])), float(h[2]), float(h[3]))
	for i in range(water.size()):
		var p: Vector2 = _Kit._cell_pos(m, i)
		var n: float = sin(p.x * 0.036 + p.y * 0.029) + 0.7 * sin(p.x * 0.015 - p.y * 0.047 + 2.2)
		if n < -0.8:
			ground[i] = _CMap.G_DARK
		elif n > 1.25 and p.y < _m4_river(p.x):
			ground[i] = _CMap.G_SCORCH
		var d: float = absf(p.y - _m4_river(p.x)) * 0.96
		if d < 16.0:
			elev[i] = 128 + int(round(float(int(elev[i]) - 128) * clampf((d - 10.0) / 6.0, 0.0, 1.0)))
		if d < 8.5:
			water[i] = _CMap.W_DEEP
			for f in M4_FORDS:
				if absf(p.x - float(f)) <= 15.0:
					water[i] = _CMap.W_FORD
					ground[i] = _CMap.G_SAND
		elif d < 11.0:
			for f2 in M4_FORDS:
				if absf(p.x - float(f2)) <= 16.0:
					ground[i] = _CMap.G_SAND
	m["water"] = water; m["ground"] = ground; m["elev"] = elev
	# Короткие скальные гряды: ущелья, а не стены
	_Kit._rocks(m, [Vector2(-96.0, -66.0), Vector2(-90.0, -76.0), Vector2(18.0, -84.0), Vector2(12.0, -94.0), Vector2(-60.0, 40.0), Vector2(-66.0, 50.0)], 6.0)
	var objs: Array = m["objects"]
	for s in range(4):
		objs.append({"t": "start", "slot": s, "x": M4_STARTS[s].x, "z": M4_STARTS[s].y})
	objs.append({"t": "camp", "x": M4_CAMP.x, "z": M4_CAMP.y})
	objs.append({"t": "camp", "x": M4_CAMP2.x, "z": M4_CAMP2.y})
	for e in [Vector2(-216.0, -40.0), Vector2(-90.0, -146.0), Vector2(120.0, -146.0), Vector2(-216.0, 30.0)]:
		objs.append({"t": "entry", "x": e.x, "z": e.y})
	var rng := RandomNumberGenerator.new()
	rng.seed = 440300
	var pl := _Kit.Planter.new()
	pl.m = m; pl.rng = rng; pl.objs = objs
	pl.keep = M4_STARTS.duplicate()
	pl.n_bases = 2
	for l in [Vector2(-20.0, -62.0), Vector2(-176.0, 24.0)]:
		objs.append({"t": "lair", "x": l.x, "z": l.y})
		pl.keep.append(l)
	for mn in [[104.0, 76.0, -1, true], [10.0, 56.0, -1, true], [-116.0, -92.0, 2, true]]:
		objs.append({"t": "mine", "own": int(mn[2]), "guard": bool(mn[3]), "x": float(mn[0]), "z": float(mn[1])})
		pl.keep.append(Vector2(float(mn[0]), float(mn[1])))
	for q in [["gold", 178.0, 122.0], ["stone", 128.0, 130.0], ["gold", 86.0, 134.0], ["stone", 34.0, 132.0], ["gold", 200.0, 66.0], ["stone", 176.0, 56.0],
			["gold", -78.0, 134.0], ["stone", -10.0, 134.0], ["gold", 100.0, -56.0], ["stone", 190.0, -60.0], ["gold", -100.0, -8.0], ["stone", -60.0, -80.0], ["gold", -190.0, -30.0]]:
		objs.append({"t": "ore", "res": String(q[0]), "x": float(q[1]), "z": float(q[2])})
		pl.keep.append(Vector2(float(q[1]), float(q[2])))
	pl.keep.append_array([M4_CAMP, M4_CAMP2])
	var fz := func(x: float) -> Vector2: return Vector2(x, _m4_river(x))
	pl.roads = [[M4_STARTS[0], fz.call(128.0)], [M4_STARTS[0], M4_STARTS[1]], [M4_STARTS[1], fz.call(4.0)], [M4_STARTS[1], fz.call(-120.0)],
		[fz.call(128.0), Vector2(110.0, -80.0)], [Vector2(110.0, -80.0), M4_CAMP2], [fz.call(4.0), Vector2(-4.0, -40.0)], [Vector2(-4.0, -40.0), Vector2(36.0, -74.0)],
		[Vector2(36.0, -74.0), M4_CAMP2], [Vector2(-4.0, -40.0), Vector2(-110.0, -52.0)], [Vector2(-110.0, -52.0), M4_CAMP], [fz.call(-120.0), Vector2(-124.0, -40.0)],
		[Vector2(-124.0, -40.0), M4_CAMP], [M4_STARTS[2], M4_STARTS[0]], [M4_STARTS[3], M4_STARTS[1]]]
	# ── МЕСТА: застава у среднего брода, деревня, круг камней, мост, тракт ──
	for q2 in [["ruin_window", -9.0, 0.0], ["wall_moss", -3.6, 0.0], ["tower_round", -14.0, 1.0], ["ruin_gap", 2.4, 0.4], ["ruin_right", 7.4, 0.0],
			["spike_fence", -8.0, 6.0], ["stakes_b", 5.0, 5.0], ["torch", -1.0, 4.0], ["barrels", -12.0, 4.4], ["flag_torn", 9.4, 2.4]]:
		_p(objs, Vector2(30.0, 34.0), String(q2[0]), float(q2[1]), float(q2[2]))
	for q3 in [["broken_a", -10.0, -4.0], ["broken_h", -6.0, -3.6], ["rubble_a", -8.0, 2.0], ["broken_d", 4.0, -5.0], ["broken_g", 8.0, -4.6], ["campfire", 0.0, 3.0],
			["crate", 3.0, 4.4], ["barrels", -3.4, 5.0], ["palisade_broken", 10.0, 3.0], ["rubble_c", -13.0, 3.0], ["dead_tree", 14.0, -2.0]]:
		_p(objs, Vector2(-70.0, 86.0), String(q3[0]), float(q3[1]), float(q3[2]))
	for k in range(8):
		var a: float = TAU * float(k) / 8.0
		_p(objs, Vector2(-64.0, -26.0), ["rock_a", "gargoyle_a", "rock_c", "gargoyle_b", "rock_b", "gargoyle_c", "rock_d", "gargoyle_a"][k], cos(a) * 11.0, sin(a) * 8.0)
	_p(objs, Vector2(-64.0, -26.0), "campfire", 0.0, 0.0)
	for q4 in [["gate_old", 0.0, 0.0], ["ruin_breach", -9.0, 0.4], ["ruin_left", 6.6, 0.2], ["fire_stone", -5.4, 3.0], ["stones", 9.0, 3.0]]:
		_p(objs, Vector2(136.0, -36.0), String(q4[0]), float(q4[1]), float(q4[2]))
	for q5 in [["arcade_ruin", 0.0, 0.0], ["wall_vines", 8.6, 0.6], ["ruin_split", -7.6, 0.6], ["gargoyle_a", -4.0, 4.0], ["flag_yellow", 4.0, 3.6]]:
		_p(objs, Vector2(-150.0, 74.0), String(q5[0]), float(q5[1]), float(q5[2]))
	for ruin in [[110.0, -96.0, 1], [176.0, -20.0, 0], [-30.0, -92.0, 3], [-196.0, 100.0, 2], [-110.0, 120.0, 3], [4.0, 96.0, 4], [-190.0, -64.0, 4], [84.0, -10.0, 5]]:
		_ruins(m, Vector2(float(ruin[0]), float(ruin[1])), int(ruin[2]))
	for q6 in _CMap.objects_of(m, "prop"):
		pl.keep.append(Vector2(float(q6["x"]), float(q6["z"])))
	for g in [[196.0, 134.0, 22.0, 12.0, 120], [206.0, 92.0, 12.0, 18.0, 90], [104.0, 104.0, 14.0, 14.0, 60], [16.0, 138.0, 24.0, 8.0, 70], [-100.0, 74.0, 24.0, 20.0, 150],
			[-196.0, 126.0, 22.0, 20.0, 150], [160.0, -40.0, 30.0, 22.0, 190], [190.0, -110.0, 26.0, 34.0, 240], [-10.0, -120.0, 30.0, 22.0, 180], [-100.0, -122.0, 26.0, 20.0, 150],
			[-206.0, -10.0, 12.0, 40.0, 130], [70.0, -26.0, 20.0, 14.0, 80], [-40.0, 4.0, 18.0, 12.0, 60], [-160.0, 80.0, 26.0, 14.0, 90], [130.0, 28.0, 14.0, 10.0, 50], [60.0, 72.0, 16.0, 12.0, 60]]:
		pl.grove(Vector2(float(g[0]), float(g[1])), float(g[2]), float(g[3]), int(g[4]))
	for z4 in [-100.0, -40.0, 60.0, 120.0]:
		for x4 in [-180.0, -100.0, -20.0, 60.0, 130.0, 190.0]:
			pl.deco(Vector2(x4, z4), 40.0, [14, 15, 4, 5, 6, 10] if z4 < 20.0 else [0, 1, 2, 3, 10, 11, 7, 8, 12], 16)
	for sg in [Vector2(44.0, 60.0), Vector2(136.0, 60.0), Vector2(-108.0, 96.0)]:
		objs.append({"t": "deco", "k": 16, "s": 1.0, "x": sg.x, "z": sg.y})
	_drop_nature_on_props(m)
	_CMap.rule_fix(m)
	return m
