extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## ДВЕ ВСТРОЕННЫЕ КАРТЫ (ТЗ 09.12.2026): «ШЛЮЗОВАЯ ДОЛИНА» И «ЗОЛОТОЙ ХОЛМ»
## ═════════════════════════════════════════════════════════════════════════════
## Карты собираются этим кодом и пишутся в res://maps/<имя>.ttsmap сценой
## qa_new_maps/Build.tscn (как «Оплот у ручья» — CoopBastionMap.gd). Правка
## карты — здесь и пересборка, либо руками в редакторе карт.
##
## ШЛЮЗОВАЯ ДОЛИНА (sluice_valley, 440 × 240 м) — тактика переправ. Река делит
## карту пополам с севера на юг; базы на западе и востоке. Три брода:
##   • СЕВЕРНЫЙ — в пойме 1, шлюз на ЗАПАДНОМ берегу (его держит слот 1);
##   • СРЕДНИЙ — узкий, между скал, не перекрывается ничем;
##   • ЮЖНЫЙ — в пойме 2, шлюз на ВОСТОЧНОМ берегу (его держит слот 2).
## Пойма 3 — «Заливной луг» на северо-востоке: низина с золотом по кромкам,
## которую паводок по часам заливает и открывает каждые 6 минут. Орда — лагерь на
## северо-востоке и малый на юго-западе: под ударом обе стороны.
##
## ЗОЛОТОЙ ХОЛМ (gold_hill, 480 × 270 м) — динамичная карта на 2-4 стороны.
## Четыре старта по углам (слоты 1 и 2 — по диагонали). В центре холм с тремя
## золотыми жилами и рудником под охраной орды; к нему ведут четыре прохода
## между двумя скальными грядами. Фланги — дороги вдоль северной и южной
## кромок: северную перекрывает пойма 1 (шлюз стоит НА ХОЛМЕ — кто держит
## центр, тот закрывает фланг), южную — болото-пойма 2 с паводком раз в
## 8 минут. Середина отделена от фланговых коридоров стенами: в неё — только
## через проходы гряд. Лагерь орды — в северном коридоре, малый — в южном.

const _CMap := preload("res://scripts/map/CustomMap.gd")

## Имя файла → подпись в меню (порядок — порядок в списке)
const TITLES := {
	"sluice_valley": "Шлюзовая долина (переправы)",
	"gold_hill": "Золотой холм (2-4 стороны)",
}

static func build(map_name: String) -> Dictionary:
	if map_name == "sluice_valley":
		return _sluice_valley()
	if map_name == "gold_hill":
		return _gold_hill()
	return {}

# ── помощники ────────────────────────────────────────────────────────────────
static func _disc(m: Dictionary, c: Vector2, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var c0: int = maxi(int(floor((c.x - r + hx) / _CMap.CELL)), 0)
	var c1: int = mini(int(floor((c.x + r + hx) / _CMap.CELL)), cols - 1)
	var r0: int = maxi(int(floor((c.y - r + hz) / _CMap.CELL)), 0)
	var r1: int = mini(int(floor((c.y + r + hz) / _CMap.CELL)), rows - 1)
	for rr in range(r0, r1 + 1):
		for cc in range(c0, c1 + 1):
			var p := Vector2(-hx + (float(cc) + 0.5) * _CMap.CELL, -hz + (float(rr) + 0.5) * _CMap.CELL)
			if p.distance_to(c) <= r:
				out.append(rr * cols + cc)
	return out

static func _cell_pos(m: Dictionary, i: int) -> Vector2:
	var cols: int = int(m["cols"])
	return Vector2(-float(m["half_x"]) + (float(i % cols) + 0.5) * _CMap.CELL,
		-float(m["half_z"]) + (float(i / cols) + 0.5) * _CMap.CELL)

static func _cell_at(m: Dictionary, p: Vector2) -> int:
	var c: int = clampi(int(floor((p.x + float(m["half_x"])) / _CMap.CELL)), 0, int(m["cols"]) - 1)
	var r: int = clampi(int(floor((p.y + float(m["half_z"])) / _CMap.CELL)), 0, int(m["rows"]) - 1)
	return r * int(m["cols"]) + c

## Пологий холм: высота h (м) в центре, спад к радиусу r
static func _hill(m: Dictionary, elev: PackedByteArray, c: Vector2, r: float, h: float) -> void:
	for i in _disc(m, c, r):
		var d: float = _cell_pos(m, i).distance_to(c) / r
		var k: float = 0.5 + 0.5 * cos(d * PI)
		elev[i] = maxi(int(elev[i]), 128 + int(round(h * k / _CMap.ELEV_Q)))

## Полоса кругов вдоль ломаной: каждой клетке — вызов fn(i)
static func _stroke(m: Dictionary, pts: Array, r: float, fn: Callable) -> void:
	for s in range(pts.size() - 1):
		var a: Vector2 = pts[s]
		var b: Vector2 = pts[s + 1]
		var n: int = int(a.distance_to(b) / 1.5) + 1
		for k in range(n + 1):
			for i in _disc(m, a.lerp(b, float(k) / float(n)), r):
				fn.call(i)

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var t: float = clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 0.01), 0.0, 1.0)
	return p.distance_to(a.lerp(b, t))

## Сажает лес и декор. keep — точки, вокруг которых чисто: первые n_bases — базы
## (поляна base_r), остальные — 11 м; roads — отрезки, вдоль которых 9 м чисто
class Planter:
	var m: Dictionary
	var rng: RandomNumberGenerator
	var keep: Array = []
	var n_bases: int = 0
	var roads: Array = []
	var trees: Array = []
	var objs: Array

	func clear_at(p: Vector2, base_r: float) -> bool:
		var hx: float = float(m["half_x"])
		var hz: float = float(m["half_z"])
		if absf(p.x) > hx - 3.0 or absf(p.y) > hz - 3.0:
			return false
		var c: int = clampi(int(floor((p.x + hx) / 2.0)), 0, int(m["cols"]) - 1)
		var r: int = clampi(int(floor((p.y + hz) / 2.0)), 0, int(m["rows"]) - 1)
		var i: int = r * int(m["cols"]) + c
		if (m["water"] as PackedByteArray)[i] != 0 or (m["block"] as PackedByteArray)[i] != 0 \
				or (m["zone"] as PackedByteArray)[i] != 0:
			return false
		for k in range(keep.size()):
			if p.distance_to(keep[k]) < (base_r if k < n_bases else 11.0):
				return false
		for rd in roads:
			var a: Vector2 = rd[0]
			var b: Vector2 = rd[1]
			var t: float = clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 0.01), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) < 9.0:
				return false
		return true

	func grove(c: Vector2, rx: float, rz: float, count: int) -> void:
		var tries := 0
		var put := 0
		while put < count and tries < count * 12:
			tries += 1
			var p := Vector2(c.x + rng.randf_range(-rx, rx), c.y + rng.randf_range(-rz, rz))
			if not clear_at(p, 34.0):
				continue
			var ok := true
			for q in trees:
				if absf((q as Vector2).x - p.x) < 2.4 and (q as Vector2).distance_to(p) < 2.4:
					ok = false
					break
			if not ok:
				continue
			trees.append(p)
			objs.append({"t": "tree", "k": rng.randi_range(1, 4), "s": snappedf(rng.randf_range(0.9, 1.2), 0.05), "f": 0,
				"x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			put += 1

	func deco(c: Vector2, r: float, ks: Array, count: int) -> void:
		for _k in range(count * 4):
			if count <= 0:
				break
			var a: float = rng.randf() * TAU
			var p := c + Vector2(cos(a), sin(a)) * sqrt(rng.randf()) * r
			if not clear_at(p, 20.0):
				continue
			var k: int = int(ks[rng.randi() % ks.size()])
			if k == 0:
				objs.append({"t": "bush", "k": rng.randi_range(1, 4), "s": 1.0, "x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			else:
				objs.append({"t": "deco", "k": k, "s": 1.0, "x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			count -= 1

static func _rocks(m: Dictionary, centres: Array, r: float) -> void:
	var water: PackedByteArray = m["water"]
	var zone: PackedByteArray = m["zone"]
	var block: PackedByteArray = m["block"]
	var ground: PackedByteArray = m["ground"]
	for c in centres:
		for i in _disc(m, c, r):
			if water[i] == 0 and zone[i] == 0:
				block[i] = 1
				ground[i] = _CMap.G_STONE
	m["block"] = block
	m["ground"] = ground

# ═════════════════════════════════════════════════════════════════════════════
# ШЛЮЗОВАЯ ДОЛИНА
# ═════════════════════════════════════════════════════════════════════════════
# Старты разведены от лагерей орды (ТЗ 15.12.2026, п. 1): прежние (∓166, ±6)
# стояли в 87 м от лагеря своего угла, хижины — в 60 м от бараков союзника
const SV_P := Vector2(-166.0, -16.0)        # слот 1 — запад
const SV_E := Vector2(166.0, 16.0)          # слот 2 — восток
const SV_FORD_N := Vector2(-11.0, -72.0)    # северный брод (пойма 1)
const SV_FORD_M := Vector2(9.0, 0.0)        # средний брод
const SV_FORD_S := Vector2(-9.0, 74.0)      # южный брод (пойма 2)
const SV_MEADOW := Vector2(98.0, -78.0)     # заливной луг (пойма 3, паводок)
const SV_CAMP := Vector2(182.0, -92.0)
const SV_CAMP2 := Vector2(-182.0, 92.0)
const SV_RIVER := [Vector2(-22.0, -122.0), Vector2(-12.0, -80.0), Vector2(4.0, -40.0), Vector2(10.0, 0.0),
	Vector2(2.0, 40.0), Vector2(-10.0, 80.0), Vector2(-4.0, 122.0)]

static func _sluice_valley() -> Dictionary:
	var m: Dictionary = _CMap.new_map(220.0, 120.0, "sluice_valley")
	m["title"] = TITLES["sluice_valley"]
	m["mode"] = ""
	m["desc"] = "Река делит карту. Три брода: северный и южный перекрываются шлюзами, средний — узкий проход между скал."
	var water: PackedByteArray = m["water"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var ground: PackedByteArray = m["ground"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261210
	# ── река и тёмные берега ─────────────────────────────────────────────────
	_stroke(m, SV_RIVER, 5.2, func(i: int): water[i] = _CMap.W_DEEP)
	_stroke(m, SV_RIVER, 9.5, func(i: int):
		if water[i] == 0:
			ground[i] = _CMap.G_DARK)
	# ── броды: крайние широкие (в поймах), средний узкий ─────────────────────
	for f in [[SV_FORD_N, 10.0], [SV_FORD_M, 6.5], [SV_FORD_S, 10.0]]:
		for i in _disc(m, f[0], float(f[1])):
			if water[i] == _CMap.W_DEEP:
				water[i] = _CMap.W_FORD
		for i in _disc(m, f[0], float(f[1]) + 6.0):
			if water[i] == 0:
				ground[i] = _CMap.G_SAND
	for i in _disc(m, SV_FORD_N, 15.0):
		zone[i] = 1
		if water[i] == 0:
			ground[i] = _CMap.G_DARK
	for i in _disc(m, SV_FORD_S, 15.0):
		zone[i] = 2
		if water[i] == 0:
			ground[i] = _CMap.G_DARK
	# ── заливной луг: низина с золотом, паводок по часам ─────────────────────
	for c in [SV_MEADOW, SV_MEADOW + Vector2(14.0, 6.0), SV_MEADOW + Vector2(-12.0, 5.0)]:
		for i in _disc(m, c, 15.0):
			zone[i] = 3
			ground[i] = _CMap.G_DARK
	(m["zones"] as Array)[2] = {"flooded": false, "auto_min": 6.0}
	m["water"] = water
	m["zone"] = zone
	m["ground"] = ground
	# ── скалы: «ворота» среднего брода на обоих берегах и гряды у баз ────────
	_rocks(m, [Vector2(-14.0, -14.0), Vector2(-20.0, -20.0), Vector2(-12.0, 16.0), Vector2(-18.0, 22.0),
		Vector2(30.0, -16.0), Vector2(36.0, -22.0), Vector2(28.0, 14.0), Vector2(34.0, 20.0)], 7.0)
	_rocks(m, [Vector2(-96.0, -46.0), Vector2(-90.0, -40.0), Vector2(-98.0, 50.0), Vector2(-92.0, 56.0),
		Vector2(96.0, 46.0), Vector2(90.0, 40.0), Vector2(98.0, -30.0), Vector2(104.0, -24.0)], 7.5)
	# Холмы под башни у среднего брода и у баз
	_hill(m, elev, Vector2(-48.0, 0.0), 22.0, 2.5)
	_hill(m, elev, Vector2(62.0, 2.0), 22.0, 2.5)
	_hill(m, elev, Vector2(-120.0, -70.0), 20.0, 1.5)
	_hill(m, elev, Vector2(120.0, 78.0), 20.0, 1.5)
	m["elev"] = elev
	ground = m["ground"]
	for i in _disc(m, SV_CAMP, 34.0):
		ground[i] = _CMap.G_SCORCH
	for i in _disc(m, SV_CAMP2, 20.0):
		ground[i] = _CMap.G_SCORCH
	m["ground"] = ground

	var objs: Array = m["objects"]
	objs.append({"t": "start", "slot": 0, "x": SV_P.x, "z": SV_P.y})
	objs.append({"t": "start", "slot": 1, "x": SV_E.x, "z": SV_E.y})
	# Шлюзы: северный — на западном берегу, южный — на восточном
	objs.append({"t": "sluice", "zone": 1, "x": SV_FORD_N.x - 26.0, "z": SV_FORD_N.y + 4.0})
	objs.append({"t": "sluice", "zone": 2, "x": SV_FORD_S.x + 26.0, "z": SV_FORD_S.y - 4.0})
	var pl := Planter.new()
	pl.m = m
	pl.rng = rng
	pl.objs = objs
	pl.keep = [SV_P, SV_E]
	pl.n_bases = 2
	# Ресурсы зеркально: у каждой базы 2 золота, 3 камня, ничейный рудник
	for sgn in [-1.0, 1.0]:
		for p in [Vector2(196.0, 30.0), Vector2(150.0, -44.0)]:
			var q := Vector2(p.x * sgn, p.y * sgn)
			objs.append({"t": "ore", "res": "gold", "x": q.x, "z": q.y})
			pl.keep.append(q)
		for p in [Vector2(200.0, -34.0), Vector2(140.0, 44.0), Vector2(120.0, 6.0)]:
			var q2 := Vector2(p.x * sgn, p.y * sgn)
			objs.append({"t": "ore", "res": "stone", "x": q2.x, "z": q2.y})
			pl.keep.append(q2)
		var mn := Vector2(130.0 * sgn, 96.0 * sgn)
		objs.append({"t": "mine", "own": -1, "guard": false, "x": mn.x, "z": mn.y})
		pl.keep.append(mn)
		# Спорная добыча у реки: рудник под охраной орды на холме у среднего брода
		var gm := Vector2(56.0 * sgn, 34.0 * sgn)
		objs.append({"t": "mine", "own": -1, "guard": true, "x": gm.x, "z": gm.y})
		pl.keep.append(gm)
	# Золото заливного луга (доступно, пока луг сух) — и зеркальная россыпь на юго-западе
	# (жилы стоят на сухих кромках луга, не в самой пойме: добытчики у жилы не тонут,
	# но короткая дорога к ним лежит через луг)
	objs.append({"t": "ore", "res": "gold", "x": SV_MEADOW.x, "z": SV_MEADOW.y - 19.0})
	objs.append({"t": "ore", "res": "gold", "x": SV_MEADOW.x + 30.0, "z": SV_MEADOW.y + 14.0})
	pl.keep.append_array([SV_MEADOW + Vector2(0.0, -19.0), SV_MEADOW + Vector2(30.0, 14.0)])
	objs.append({"t": "ore", "res": "gold", "x": -70.0, "z": 96.0})
	objs.append({"t": "ore", "res": "stone", "x": -60.0, "z": -96.0})
	objs.append({"t": "ore", "res": "stone", "x": 64.0, "z": 98.0})
	pl.keep.append_array([Vector2(-70.0, 96.0), Vector2(-60.0, -96.0), Vector2(64.0, 98.0)])
	# ── орда ─────────────────────────────────────────────────────────────────
	objs.append({"t": "camp", "x": SV_CAMP.x, "z": SV_CAMP.y})
	objs.append({"t": "camp", "x": SV_CAMP2.x, "z": SV_CAMP2.y})
	pl.keep.append_array([SV_CAMP, SV_CAMP2])
	for p in [Vector2(60.0, -116.0), Vector2(-60.0, 116.0), Vector2(214.0, -40.0)]:
		objs.append({"t": "entry", "x": p.x, "z": p.y})
	for p in [Vector2(40.0, -70.0), Vector2(-40.0, 70.0)]:
		objs.append({"t": "lair", "x": p.x, "z": p.y})
		pl.keep.append(p)
	pl.roads = [[SV_P, SV_FORD_M + Vector2(-30.0, 0.0)], [SV_FORD_M + Vector2(-30.0, 0.0), SV_FORD_M],
		[SV_FORD_M, SV_FORD_M + Vector2(34.0, 0.0)], [SV_FORD_M + Vector2(34.0, 0.0), SV_E],
		[SV_P, SV_FORD_N + Vector2(-26.0, 4.0)], [SV_FORD_N + Vector2(-26.0, 4.0), SV_FORD_N],
		[SV_FORD_N, Vector2(40.0, -70.0)], [Vector2(40.0, -70.0), SV_E],
		[SV_P, Vector2(-40.0, 70.0)], [Vector2(-40.0, 70.0), SV_FORD_S],
		[SV_FORD_S, SV_FORD_S + Vector2(26.0, -4.0)], [SV_FORD_S + Vector2(26.0, -4.0), SV_E],
		[SV_CAMP, SV_E], [SV_CAMP, Vector2(40.0, -70.0)], [SV_CAMP2, SV_P], [SV_CAMP2, Vector2(-40.0, 70.0)],
		[SV_CAMP, SV_MEADOW]]
	# ── лес: пояса по западной и восточной кромке, рощи у баз и в поле ───────
	for sgn2 in [-1.0, 1.0]:
		pl.grove(Vector2(208.0 * sgn2, 0.0), 9.0, 70.0, 300)
		pl.grove(Vector2(170.0 * sgn2, 62.0 * sgn2), 22.0, 14.0, 150)
		pl.grove(Vector2(176.0 * sgn2, -58.0 * sgn2), 18.0, 12.0, 110)
		pl.grove(Vector2(118.0 * sgn2, -24.0 * sgn2), 12.0, 12.0, 80)
		pl.grove(Vector2(84.0 * sgn2, 78.0 * sgn2), 16.0, 14.0, 90)
		pl.grove(Vector2(70.0 * sgn2, -40.0 * sgn2), 12.0, 16.0, 70)
		pl.grove(Vector2(150.0 * sgn2, 108.0 * sgn2), 30.0, 8.0, 110)
	# ── декор ────────────────────────────────────────────────────────────────
	pl.deco(SV_P, 60.0, [0, 1, 2, 3, 10, 11, 4, 12], 50)
	pl.deco(SV_E, 60.0, [0, 1, 2, 3, 10, 11, 5, 13], 50)
	pl.deco(SV_FORD_N, 30.0, [7, 8, 9, 1, 10], 26)
	pl.deco(SV_FORD_S, 30.0, [7, 8, 9, 2, 11], 26)
	pl.deco(SV_MEADOW + Vector2(0.0, 26.0), 24.0, [7, 8, 9, 10, 11], 18)
	pl.deco(SV_CAMP, 42.0, [14, 15, 4, 6], 34)
	pl.deco(SV_CAMP2, 26.0, [14, 15, 5], 16)
	pl.deco(Vector2(0.0, 0.0), 110.0, [0, 4, 5, 6, 10, 11], 90)
	for p in [SV_FORD_M + Vector2(-22.0, 8.0), SV_FORD_N + Vector2(-20.0, 12.0), SV_FORD_S + Vector2(20.0, -12.0)]:
		objs.append({"t": "deco", "k": 16, "s": 1.0, "x": p.x, "z": p.y})
	return m

# ═════════════════════════════════════════════════════════════════════════════
# ЗОЛОТОЙ ХОЛМ
# ═════════════════════════════════════════════════════════════════════════════
const GH_STARTS := [Vector2(-190.0, 88.0), Vector2(190.0, -88.0), Vector2(-190.0, -88.0), Vector2(190.0, 88.0)]
const GH_HILL := Vector2(0.0, 0.0)
const GH_NORTH := Vector2(0.0, -104.0)      # северная фланговая дорога (пойма 1, шлюз на холме)
const GH_SOUTH := Vector2(0.0, 106.0)       # южная фланговая дорога (болото-пойма 2, паводок)
const GH_CAMP := Vector2(-56.0, -112.0)
const GH_CAMP2 := Vector2(58.0, 114.0)
## Проходы в грядах (z): северный, средний, южный — гряды стоят на x = ±92
const GH_GAPS := [-58.0, 0.0, 58.0]

static func _gold_hill() -> Dictionary:
	var m: Dictionary = _CMap.new_map(240.0, 135.0, "gold_hill")
	m["title"] = TITLES["gold_hill"]
	m["mode"] = ""
	m["desc"] = "Четыре базы по углам, золото на холме в центре. Две скальные гряды с проходами; северный фланг закрывает шлюз с холма, южный — паводок."
	var water: PackedByteArray = m["water"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var ground: PackedByteArray = m["ground"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261211
	# ── пруды у фланговых дорог и поймы поперёк дорог ────────────────────────
	# Северная: пруд у кромки и пойма 1 от пруда до гряды-заслона — залита, дорога закрыта
	for c in [GH_NORTH + Vector2(0.0, -22.0), GH_NORTH + Vector2(-10.0, -20.0), GH_NORTH + Vector2(10.0, -20.0)]:
		for i in _disc(m, c, 9.0):
			water[i] = _CMap.W_DEEP
	for c in [GH_NORTH + Vector2(0.0, -6.0), GH_NORTH + Vector2(0.0, 8.0)]:
		for i in _disc(m, c, 11.0):
			if water[i] == 0:
				zone[i] = 1
				ground[i] = _CMap.G_DARK
	# Южная: болото — пруд и пойма 2 с паводком
	for c in [GH_SOUTH + Vector2(0.0, 22.0), GH_SOUTH + Vector2(-10.0, 21.0), GH_SOUTH + Vector2(10.0, 21.0)]:
		for i in _disc(m, c, 9.0):
			water[i] = _CMap.W_DEEP
	for c in [GH_SOUTH + Vector2(0.0, 6.0), GH_SOUTH + Vector2(0.0, -8.0)]:
		for i in _disc(m, c, 11.0):
			if water[i] == 0:
				zone[i] = 2
				ground[i] = _CMap.G_DARK
	(m["zones"] as Array)[1] = {"flooded": false, "auto_min": 8.0}
	m["water"] = water
	m["zone"] = zone
	m["ground"] = ground
	# ── две скальные гряды с тремя проходами каждая ──────────────────────────
	var ridge: Array = []
	for sx in [-92.0, 92.0]:
		var z := -80.0
		while z <= 80.0:
			var open := false
			for g in GH_GAPS:
				if absf(z - float(g)) < 11.0:
					open = true
			if not open:
				ridge.append(Vector2(sx + sin(z * 0.11) * 5.0, z))
			z += 5.0
	_rocks(m, ridge, 6.5)
	# Стены между серединой и фланговыми коридорами: середина — только через шесть
	# проходов гряд, а фланговая дорога пересекает x = 0 только по пойме
	var wall: Array = []
	var wx := -92.0
	while wx <= 92.0:
		wall.append(Vector2(wx, -86.0 + cos(wx * 0.09) * 2.0))
		wall.append(Vector2(wx, 87.0 + cos(wx * 0.09) * 2.0))
		wx += 5.0
	_rocks(m, wall, 6.0)
	# ── центральный холм и холмы-посты у средних проходов ────────────────────
	_hill(m, elev, GH_HILL, 34.0, 3.5)
	for p in [Vector2(-128.0, 0.0), Vector2(128.0, 0.0)]:
		_hill(m, elev, p, 20.0, 2.0)
	for s in GH_STARTS:
		_hill(m, elev, (s as Vector2) * 0.72, 16.0, 1.25)
	m["elev"] = elev
	ground = m["ground"]
	for i in _disc(m, GH_HILL, 30.0):
		if ground[i] == _CMap.G_GRASS:
			ground[i] = _CMap.G_SAND
	for i in _disc(m, GH_CAMP, 32.0):
		if zone[i] == 0 and water[i] == 0:
			ground[i] = _CMap.G_SCORCH
	for i in _disc(m, GH_CAMP2, 20.0):
		if zone[i] == 0 and water[i] == 0:
			ground[i] = _CMap.G_SCORCH
	m["ground"] = ground

	var objs: Array = m["objects"]
	for si in range(4):
		objs.append({"t": "start", "slot": si, "x": (GH_STARTS[si] as Vector2).x, "z": (GH_STARTS[si] as Vector2).y})
	# Шлюз северной поймы — на вершине холма; южная живёт по часам
	objs.append({"t": "sluice", "zone": 1, "x": GH_HILL.x + 6.0, "z": GH_HILL.y - 12.0})
	var pl := Planter.new()
	pl.m = m
	pl.rng = rng
	pl.objs = objs
	pl.keep = GH_STARTS.duplicate()
	pl.n_bases = 4
	# У каждой базы: золото, два камня, ничейный рудник (сдвиги — к кромке, за спину базы)
	for s2 in GH_STARTS:
		var b: Vector2 = s2
		var sx2: float = signf(b.x)
		var sz2: float = signf(b.y)
		for q in [b + Vector2(26.0 * sx2, -30.0 * sz2), b + Vector2(-36.0 * sx2, 22.0 * sz2)]:
			objs.append({"t": "ore", "res": "gold", "x": q.x, "z": q.y})
			pl.keep.append(q)
		for q2 in [b + Vector2(30.0 * sx2, 24.0 * sz2), b + Vector2(-30.0 * sx2, -28.0 * sz2)]:
			objs.append({"t": "ore", "res": "stone", "x": q2.x, "z": q2.y})
			pl.keep.append(q2)
		var mn: Vector2 = b + Vector2(-58.0 * sx2, -6.0 * sz2)
		objs.append({"t": "mine", "own": -1, "guard": false, "x": mn.x, "z": mn.y})
		pl.keep.append(mn)
	# Центр: три жилы и рудник под охраной орды; камень — в коридорах между грядами и холмом
	for p in [Vector2(-14.0, 10.0), Vector2(16.0, 8.0), Vector2(0.0, -18.0)]:
		objs.append({"t": "ore", "res": "gold", "x": p.x, "z": p.y})
		pl.keep.append(p)
	objs.append({"t": "mine", "own": -1, "guard": true, "x": 0.0, "z": 26.0})
	pl.keep.append(Vector2(0.0, 26.0))
	for p in [Vector2(-56.0, -34.0), Vector2(56.0, 34.0), Vector2(-56.0, 38.0), Vector2(56.0, -38.0)]:
		objs.append({"t": "ore", "res": "stone", "x": p.x, "z": p.y})
		pl.keep.append(p)
	# Рудник орды у главного лагеря
	objs.append({"t": "mine", "own": Constants.FACTION_GOBLIN, "guard": false, "x": -96.0, "z": -116.0})
	pl.keep.append(Vector2(-96.0, -116.0))
	# ── орда ─────────────────────────────────────────────────────────────────
	objs.append({"t": "camp", "x": GH_CAMP.x, "z": GH_CAMP.y})
	objs.append({"t": "camp", "x": GH_CAMP2.x, "z": GH_CAMP2.y})
	pl.keep.append_array([GH_CAMP, GH_CAMP2])
	for p in [Vector2(-30.0, -131.0), Vector2(30.0, 131.0), Vector2(60.0, -131.0), Vector2(-60.0, 131.0)]:
		objs.append({"t": "entry", "x": p.x, "z": p.y})
	for p in [Vector2(-50.0, 0.0), Vector2(50.0, 0.0)]:
		objs.append({"t": "lair", "x": p.x, "z": p.y})
		pl.keep.append(p)
	# Дороги: от баз к проходам, через проходы к холму, фланги вдоль кромок
	pl.roads = [[GH_CAMP, Vector2(-150.0, -104.0)], [GH_CAMP2, Vector2(150.0, 106.0)],
		[Vector2(-40.0, -40.0), GH_HILL], [Vector2(40.0, 40.0), GH_HILL], [Vector2(-150.0, -104.0), Vector2(150.0, -104.0)],
		[Vector2(-150.0, 106.0), Vector2(150.0, 106.0)], [Vector2(-128.0, 0.0), Vector2(128.0, 0.0)]]
	for s3 in GH_STARTS:
		var b3: Vector2 = s3
		var gx: float = signf(b3.x) * 92.0
		pl.roads.append([b3, Vector2(gx, signf(b3.y) * 58.0)])
		pl.roads.append([Vector2(gx, signf(b3.y) * 58.0), Vector2(signf(b3.x) * 40.0, signf(b3.y) * 40.0)])
		pl.roads.append([Vector2(signf(b3.x) * 40.0, signf(b3.y) * 40.0), GH_HILL])
		pl.roads.append([b3, Vector2(signf(b3.x) * 128.0, 0.0)])
		pl.roads.append([b3, Vector2(signf(b3.x) * 150.0, signf(b3.y) * 105.0)])
	# ── лес: пояса по западной и восточной кромке, рощи у баз, перелески в коридорах ──
	for sx3 in [-1.0, 1.0]:
		pl.grove(Vector2(229.0 * sx3, 0.0), 8.0, 110.0, 380)
		pl.grove(Vector2(160.0 * sx3, 0.0), 14.0, 22.0, 150)
		pl.grove(Vector2(52.0 * sx3, -66.0 * sx3), 22.0, 8.0, 80)
		pl.grove(Vector2(34.0 * sx3, 56.0 * sx3), 10.0, 10.0, 50)
		for sz3 in [-1.0, 1.0]:
			pl.grove(Vector2(206.0 * sx3, 122.0 * sz3), 26.0, 8.0, 130)
			pl.grove(Vector2(150.0 * sx3, 46.0 * sz3), 14.0, 12.0, 90)
			pl.grove(Vector2(120.0 * sx3, 122.0 * sz3), 24.0, 7.0, 90)
			pl.grove(Vector2(66.0 * sx3, 22.0 * sz3), 9.0, 9.0, 40)
	# ── декор ────────────────────────────────────────────────────────────────
	for s4 in GH_STARTS:
		pl.deco(s4, 55.0, [0, 1, 2, 3, 10, 11, 12, 4], 34)
	pl.deco(GH_HILL, 40.0, [4, 5, 6, 14], 30)
	pl.deco(GH_NORTH + Vector2(0.0, 26.0), 26.0, [7, 8, 9, 10], 20)
	pl.deco(GH_SOUTH + Vector2(0.0, -26.0), 26.0, [7, 8, 9, 1, 3], 22)
	pl.deco(GH_CAMP, 40.0, [14, 15, 4, 6], 30)
	pl.deco(GH_CAMP2, 26.0, [14, 15, 5], 16)
	pl.deco(Vector2(0.0, 0.0), 130.0, [0, 4, 5, 6, 10, 11], 110)
	for p in [Vector2(-104.0, -100.0), Vector2(104.0, 102.0)]:
		objs.append({"t": "deco", "k": 16, "s": 1.0, "x": p.x, "z": p.y})
	objs.append({"t": "deco", "k": 18, "s": 1.0, "x": 0.0, "z": 40.0})
	return m
