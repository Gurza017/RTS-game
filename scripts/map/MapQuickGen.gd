extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## БЫСТРАЯ ГЕНЕРАЦИЯ ЗАГОТОВКИ КАРТЫ ДЛЯ РЕДАКТОРА (ТЗ 10.12.2026, кнопка «Сгенерировать»)
## ═════════════════════════════════════════════════════════════════════════════
## Собирает играбельную заготовку в формате CustomMap (тот же словарь, что рисует
## редактор и пишет в *.ttsmap): рельеф (холмы, скальные гряды), река с бродами,
## по желанию — поймы со шлюзами и заливной луг с паводком, старты сторон,
## ресурсы у баз и спорные в центре, рудники, лагеря орды, входы волн, логова,
## лес и декор. Карта ЦЕНТРАЛЬНО-СИММЕТРИЧНА (x, z) → (−x, −z): у слотов 1 и 2
## (и 3 и 4) одинаковые условия. Дальше её правят руками и сохраняют.
## Всё случайное — от зерна: одно зерно = одна карта (стенд qa_map_editor).
##
##   generate(half_x, half_z, seed, river, sides, forest) → Dictionary
##     river  — 0 без реки, 1 река с бродами, 2 река + поймы со шлюзами + луг
##     sides  — 2 или 4 старта
##     forest — густота леса 0.4…1.6

const _CMap := preload("res://scripts/map/CustomMap.gd")
const _BM := preload("res://scripts/map/BuiltinMaps.gd")

const RIVER_R := 5.0          # полуширина русла (глубокая вода), м
const BANK_R := 9.0           # тёмный берег
const FORD_R := [9.0, 6.5, 9.0]
const ZONE_R := 15.0

static func generate(half_x: float, half_z: float, seed: int, river: int = 1, sides: int = 2, forest: float = 1.0) -> Dictionary:
	var m: Dictionary = _CMap.new_map(half_x, half_z, "Новая карта")
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var four: bool = sides >= 4
	m["title"] = "Заготовка %d" % (seed % 100000)
	m["mode"] = ""
	m["desc"] = "Быстрая генерация: %s, %d стороны." % [["без реки", "река с бродами", "река, поймы и шлюзы"][clampi(river, 0, 2)], 4 if four else 2]
	var water: PackedByteArray = m["water"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var ground: PackedByteArray = m["ground"]
	var objs: Array = m["objects"]

	# ── старты ───────────────────────────────────────────────────────────────
	var starts: Array = []
	if four:
		starts = [Vector2(-0.76 * hx, 0.6 * hz), Vector2(0.76 * hx, -0.6 * hz), Vector2(-0.76 * hx, -0.6 * hz), Vector2(0.76 * hx, 0.6 * hz)]
	else:
		var dz: float = rng.randf_range(-0.12, 0.12) * hz
		starts = [Vector2(-0.75 * hx, dz), Vector2(0.75 * hx, -dz)]
	for s in range(starts.size()):
		objs.append({"t": "start", "slot": s, "x": snappedf((starts[s] as Vector2).x, 0.1), "z": snappedf((starts[s] as Vector2).y, 0.1)})

	# ── река: нечётная по z кривая x(z) — сама себе зеркальна ───────────────
	var fords: Array = []
	var river_pts: Array = []
	if river > 0:
		var amp: float = rng.randf_range(0.04, 0.10) * hx
		var k1: float = rng.randf_range(1.2, 2.2) * PI / hz
		var amp2: float = rng.randf_range(0.0, 0.04) * hx
		var k2: float = rng.randf_range(2.5, 3.5) * PI / hz
		var n: int = 24
		for i in range(n + 1):
			var z: float = lerpf(-hz - 6.0, hz + 6.0, float(i) / float(n))
			river_pts.append(Vector2(amp * sin(k1 * z) + amp2 * sin(k2 * z), z))
		_BM._stroke(m, river_pts, RIVER_R, func(i: int): water[i] = _CMap.W_DEEP)
		_BM._stroke(m, river_pts, BANK_R, func(i: int):
			if water[i] == 0:
				ground[i] = _CMap.G_DARK)
		for t in [-0.55, 0.0, 0.55]:
			var fz: float = t * hz
			fords.append(Vector2(amp * sin(k1 * fz) + amp2 * sin(k2 * fz), fz))
		for f in range(fords.size()):
			var fr: float = float(FORD_R[f])
			for i in _BM._disc(m, fords[f], fr):
				if water[i] == _CMap.W_DEEP:
					water[i] = _CMap.W_FORD
			for i in _BM._disc(m, fords[f], fr + 6.0):
				if water[i] == 0:
					ground[i] = _CMap.G_SAND
		if river >= 2:
			# Крайние броды — в поймах 1 и 2; шлюз 1 на западном берегу, 2 — на восточном
			for zi in [0, 2]:
				for i in _BM._disc(m, fords[zi], ZONE_R):
					zone[i] = 1 if zi == 0 else 2
					if water[i] == 0:
						ground[i] = _CMap.G_DARK
			objs.append({"t": "sluice", "zone": 1, "x": snappedf((fords[0] as Vector2).x - 26.0, 0.1), "z": snappedf((fords[0] as Vector2).y + 4.0, 0.1)})
			objs.append({"t": "sluice", "zone": 2, "x": snappedf((fords[2] as Vector2).x + 26.0, 0.1), "z": snappedf((fords[2] as Vector2).y - 4.0, 0.1)})
	m["water"] = water
	m["ground"] = ground
	m["zone"] = zone

	# ── заливной луг (пойма 3) с паводком: низина в стороне от реки ─────────
	var meadow := Vector2.INF
	if river >= 2:
		meadow = Vector2(0.42 * hx, (0.62 if not four else 0.0) * hz * (1.0 if rng.randf() < 0.5 else -1.0))
		if four:
			meadow = Vector2(0.36 * hx, 0.0)
		for c in [meadow, meadow + Vector2(12.0, 5.0), meadow + Vector2(-10.0, 4.0)]:
			for i in _BM._disc(m, c, 13.0):
				if water[i] == 0 and zone[i] == 0:
					zone[i] = 3
					ground[i] = _CMap.G_DARK
		(m["zones"] as Array)[2] = {"flooded": false, "auto_min": 6.0}
		m["zone"] = zone
		m["ground"] = ground

	# Точки, у которых держим чисто (рельеф, скалы, лес)
	var keep: Array = starts.duplicate()
	var placed: Array = []          # всё поставленное: не друг на друга
	var free_at := func(p: Vector2, r: float) -> bool:
		if absf(p.x) > hx - 8.0 or absf(p.y) > hz - 8.0:
			return false
		for i in _BM._disc(m, p, r):
			if water[i] != 0 or zone[i] != 0 or (m["block"] as PackedByteArray)[i] != 0:
				return false
		for q in placed:
			if (q as Vector2).distance_to(p) < 12.0:
				return false
		return true
	# Поставить пару: точку и её зеркало (или одну, если mirror=false)
	var put := func(t: Dictionary, p: Vector2, r: float, mirror: bool) -> bool:
		var q: Vector2 = p
		for tries in range(14):
			if free_at.call(q, r) and (not mirror or free_at.call(-q, r)):
				var o: Dictionary = t.duplicate()
				o["x"] = snappedf(q.x, 0.1)
				o["z"] = snappedf(q.y, 0.1)
				objs.append(o)
				placed.append(q)
				keep.append(q)
				if mirror:
					var o2: Dictionary = t.duplicate()
					o2["x"] = snappedf(-q.x, 0.1)
					o2["z"] = snappedf(-q.y, 0.1)
					objs.append(o2)
					placed.append(-q)
					keep.append(-q)
				return true
			var a: float = rng.randf() * TAU
			q = p + Vector2(cos(a), sin(a)) * (6.0 + 3.0 * float(tries))
		return false

	# ── рельеф: холмы и скальные гряды, зеркально ───────────────────────────
	var far_from := func(p: Vector2, pts: Array, d: float) -> bool:
		for q in pts:
			if (q as Vector2).distance_to(p) < d or (q as Vector2).distance_to(-p) < d:
				return false
		return true
	var n_hills: int = 2 + int(hx * hz / 9000.0)
	for _h in range(n_hills):
		for _t in range(20):
			var c := Vector2(rng.randf_range(-0.9, 0.0) * hx, rng.randf_range(-0.85, 0.85) * hz)
			var r: float = rng.randf_range(15.0, 26.0)
			if not far_from.call(c, starts, r + 26.0) or not far_from.call(c, fords, r + 18.0):
				continue
			if river > 0 and _near_line(c, river_pts, r + 12.0):
				continue
			var h: float = rng.randf_range(1.25, 3.0)
			_BM._hill(m, elev, c, r, h)
			_BM._hill(m, elev, -c, r, h)
			break
	m["elev"] = elev
	var n_ridges: int = 1 + int(hx * hz / 14000.0)
	for _g in range(n_ridges):
		for _t in range(24):
			var c2 := Vector2(rng.randf_range(-0.8, -0.12) * hx, rng.randf_range(-0.8, 0.8) * hz)
			if not far_from.call(c2, starts, 46.0) or not far_from.call(c2, fords, 30.0):
				continue
			if river > 0 and _near_line(c2, river_pts, 18.0):
				continue
			var a2: float = rng.randf() * PI
			var dir := Vector2(cos(a2), sin(a2))
			var pts: Array = []
			for k in range(rng.randi_range(2, 4)):
				pts.append(c2 + dir * 6.0 * float(k))
			var mir: Array = []
			for q in pts:
				mir.append(-(q as Vector2))
			_BM._rocks(m, pts + mir, rng.randf_range(5.5, 7.0))
			break
	ground = m["ground"]

	# ── ресурсы: у каждой базы своё, зеркально; спорное — ближе к центру ────
	var half_n: int = 2 if four else 1
	for s in range(half_n):
		var b: Vector2 = starts[s * 2] if four else starts[0]
		var to_c: Vector2 = (-b).normalized()
		var side := Vector2(-to_c.y, to_c.x)
		put.call({"t": "ore", "res": "gold"}, b + to_c * 40.0 + side * 30.0, 5.0, true)
		put.call({"t": "ore", "res": "gold"}, b - to_c * 6.0 - side * 44.0, 5.0, true)
		put.call({"t": "ore", "res": "stone"}, b + side * 42.0 - to_c * 4.0, 5.0, true)
		put.call({"t": "ore", "res": "stone"}, b - side * 36.0 + to_c * 34.0, 5.0, true)
		put.call({"t": "ore", "res": "stone"}, b - to_c * 30.0 + side * 8.0, 5.0, true)
		put.call({"t": "mine", "own": -1, "guard": false}, b + to_c * 0.32 * hx + side * 0.36 * hz, 7.0, true)
	put.call({"t": "mine", "own": -1, "guard": true}, Vector2(-0.22 * hx, 0.34 * hz), 7.0, true)
	put.call({"t": "ore", "res": "gold"}, Vector2(-0.18 * hx, -0.28 * hz), 5.0, true)
	if meadow.is_finite():
		put.call({"t": "ore", "res": "gold"}, meadow + Vector2(0.0, -21.0), 4.0, false)
		put.call({"t": "ore", "res": "gold"}, -(meadow + Vector2(0.0, -21.0)), 4.0, false)

	# ── орда: главный лагерь и малый, входы волн, логова ────────────────────
	var camp: Vector2 = Vector2(0.82 * hx, -0.74 * hz) if not four else Vector2(0.3 * hx, -0.8 * hz)
	put.call({"t": "camp"}, camp, 12.0, false)
	put.call({"t": "camp"}, -camp, 10.0, false)
	ground = m["ground"]
	for c3 in _CMap.objects_of(m, "camp"):
		for i in _BM._disc(m, Vector2(float(c3["x"]), float(c3["z"])), 26.0):
			if water[i] == 0 and (m["block"] as PackedByteArray)[i] == 0:
				ground[i] = _CMap.G_SCORCH
	m["ground"] = ground
	for p in [Vector2(0.3 * hx, -hz + 6.0), Vector2(-0.3 * hx, hz - 6.0), Vector2(hx - 6.0, -0.2 * hz)]:
		objs.append({"t": "entry", "x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
		keep.append(p)
	put.call({"t": "lair"}, Vector2(0.24 * hx, -0.5 * hz), 8.0, true)

	# ── лес и декор ──────────────────────────────────────────────────────────
	var pl = _BM.Planter.new()
	pl.m = m
	pl.rng = rng
	pl.objs = objs
	pl.keep = keep
	pl.n_bases = starts.size()
	var roads: Array = []
	for s2 in starts:
		for f2 in fords:
			roads.append([s2, f2])
		for c4 in _CMap.objects_of(m, "camp"):
			roads.append([s2, Vector2(float(c4["x"]), float(c4["z"]))])
	if fords.is_empty():
		for i in range(starts.size()):
			for j in range(i + 1, starts.size()):
				roads.append([starts[i], starts[j]])
	pl.roads = roads
	var dens: float = clampf(forest, 0.4, 1.6) * hx * hz / 26400.0
	# Пояса по западной и восточной кромке и рощи вокруг, зеркально
	var hash: Dictionary = {}
	for sg in [-1.0, 1.0]:
		_grove(pl, hash, Vector2((hx - 10.0) * sg, 0.0), 8.0, hz * 0.6, int(220.0 * dens))
	for _g2 in range(int(5 + 3 * dens)):
		var gc := Vector2(rng.randf_range(-0.95, 0.0) * hx, rng.randf_range(-0.9, 0.9) * hz)
		var rx: float = rng.randf_range(10.0, 22.0)
		var rz: float = rng.randf_range(8.0, 16.0)
		var cnt: int = int(rng.randf_range(50.0, 110.0) * clampf(forest, 0.4, 1.6))
		_grove(pl, hash, gc, rx, rz, cnt)
		_grove(pl, hash, -gc, rx, rz, cnt)
	for s3 in starts:
		pl.deco(s3, 55.0, [0, 1, 2, 3, 10, 11, 4, 12], 40)
	for f3 in fords:
		pl.deco(f3, 26.0, [7, 8, 9, 1, 10], 18)
	for c5 in _CMap.objects_of(m, "camp"):
		pl.deco(Vector2(float(c5["x"]), float(c5["z"])), 36.0, [14, 15, 4, 6], 26)
	pl.deco(Vector2.ZERO, minf(hx, hz) * 0.8, [0, 4, 5, 6, 10, 11], int(60.0 * dens))
	for f4 in fords:
		var sp: Vector2 = (f4 as Vector2) + Vector2(-20.0, 8.0)
		if pl.clear_at(sp, 0.0):
			objs.append({"t": "deco", "k": 16, "s": 1.0, "x": snappedf(sp.x, 0.1), "z": snappedf(sp.y, 0.1)})
	m["objects"] = objs
	# Заготовка соблюдает те же правила, что кисти (ТЗ 17.12.2026): природа не на
	# стене скалы, габарит лагеря/пня/жилы целиком в полотне
	m["objects"] = _CMap.fit_objects(m, true)
	return m

## Роща как Planter.grove, но соседи ищутся по сетке 3 м, а не перебором всех
## деревьев (на огромной карте 3000+ деревьев — квадрат перебора давал ~9 с)
static func _grove(pl, hash: Dictionary, c: Vector2, rx: float, rz: float, count: int) -> void:
	var tries := 0
	var put := 0
	while put < count and tries < count * 12:
		tries += 1
		var p := Vector2(c.x + pl.rng.randf_range(-rx, rx), c.y + pl.rng.randf_range(-rz, rz))
		if not pl.clear_at(p, 34.0):
			continue
		var kx: int = int(floor(p.x / 3.0))
		var kz: int = int(floor(p.y / 3.0))
		var ok := true
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var lst: Variant = hash.get(Vector2i(kx + dx, kz + dz))
				if lst == null:
					continue
				for q in lst:
					if (q as Vector2).distance_to(p) < 2.4:
						ok = false
						break
				if not ok:
					break
			if not ok:
				break
		if not ok:
			continue
		var key := Vector2i(kx, kz)
		if not hash.has(key):
			hash[key] = []
		(hash[key] as Array).append(p)
		pl.trees.append(p)
		pl.objs.append({"t": "tree", "k": pl.rng.randi_range(1, 4), "s": snappedf(pl.rng.randf_range(0.9, 1.2), 0.05), "f": 0,
			"x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
		put += 1

static func _near_line(p: Vector2, pts: Array, d: float) -> bool:
	for i in range(pts.size() - 1):
		if _BM._seg_dist(p, pts[i], pts[i + 1]) < d or _BM._seg_dist(-p, pts[i], pts[i + 1]) < d:
			return true
	return false
