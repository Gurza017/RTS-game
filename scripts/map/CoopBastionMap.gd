extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## КООП-КАРТА «ОПЛОТ У РУЧЬЯ»: 2 ИГРОКА В ОДНОМ УГЛУ ПРОТИВ ОРДЫ (ТЗ 08.12.2026 вечер)
## ═════════════════════════════════════════════════════════════════════════════
## Карта собирается этим кодом и пишется в res://maps/coop_bastion.ttsmap
## (встроенная, видна в списке карт) сценой qa_coop_bastion/Build.tscn. Правка
## карты — здесь и пересборка, либо руками в редакторе карт.
##
## 520 × 300 м. Юго-западный угол — общий оплот двух союзников (слоты 1 и 2),
## отрезанный от остальной карты ручьём-дугой от западной кромки до южной.
## Через ручей три переправы:
##   • ЗАПАДНЫЙ БРОД (север оплота) — в болоте-пойме 1, шлюз на своём берегу;
##   • СРЕДНИЙ БРОД — главная дорога орды, за ним «ворота» между двух скал и
##     холм под башни; не перекрывается ничем;
##   • ЮЖНЫЙ БРОД — в пойме 2 со своим шлюзом.
## Между западным и средним бродом ручей разлит в озеро. В оплоте — двойной
## запас: четыре золотых и четыре каменных россыпи, два ничейных рудника,
## лесной пояс по обеим кромкам и рощи между базами. Дальняя добыча (рудники с
## охраной орды, россыпи, рудник орды) — за ручьём. Орда: главный лагерь в
## северо-восточном углу, малый — в юго-восточном, три точки входа волн, два
## логова троллей на подходах к бродам.

const _CMap := preload("res://scripts/map/CustomMap.gd")

const NAME := "coop_bastion"
const TITLE := "Оплот у ручья (кооп, 2 игрока)"
const HALF_X := 260.0
const HALF_Z := 150.0

const P_START := Vector2(-212.0, 78.0)     # слот 1 — игрок
const A_START := Vector2(-148.0, 112.0)    # слот 2 — союзник
const FORD_W := Vector2(-215.0, -45.6)     # западный брод (пойма 1)
const FORD_M := Vector2(-70.0, -5.0)       # средний брод
const FORD_S := Vector2(2.6, 112.0)        # южный брод (пойма 2)
const LAKE := Vector2(-132.0, -42.0)
const CAMP := Vector2(196.0, -96.0)
const CAMP2 := Vector2(214.0, 84.0)

## Ось ручья: от западной кромки к южной
const STREAM := [Vector2(-262.0, -40.0), Vector2(-180.0, -50.0), Vector2(-100.0, -30.0),
	Vector2(-40.0, 20.0), Vector2(0.0, 80.0), Vector2(10.0, 152.0)]

static func _disc(m: Dictionary, c: Vector2, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var c0: int = maxi(int(floor((c.x - r + HALF_X) / _CMap.CELL)), 0)
	var c1: int = mini(int(floor((c.x + r + HALF_X) / _CMap.CELL)), cols - 1)
	var r0: int = maxi(int(floor((c.y - r + HALF_Z) / _CMap.CELL)), 0)
	var r1: int = mini(int(floor((c.y + r + HALF_Z) / _CMap.CELL)), rows - 1)
	for rr in range(r0, r1 + 1):
		for cc in range(c0, c1 + 1):
			var p := Vector2(-HALF_X + (float(cc) + 0.5) * _CMap.CELL, -HALF_Z + (float(rr) + 0.5) * _CMap.CELL)
			if p.distance_to(c) <= r:
				out.append(rr * cols + cc)
	return out

static func _cell_pos(m: Dictionary, i: int) -> Vector2:
	var cols: int = int(m["cols"])
	return Vector2(-HALF_X + (float(i % cols) + 0.5) * _CMap.CELL, -HALF_Z + (float(i / cols) + 0.5) * _CMap.CELL)

static func _cell_at(m: Dictionary, p: Vector2) -> int:
	var c: int = clampi(int(floor((p.x + HALF_X) / _CMap.CELL)), 0, int(m["cols"]) - 1)
	var r: int = clampi(int(floor((p.y + HALF_Z) / _CMap.CELL)), 0, int(m["rows"]) - 1)
	return r * int(m["cols"]) + c

## Пологий холм: высота h (м) в центре, спад к радиусу r (шаг ≤ 0.5 м на клетку)
static func _hill(m: Dictionary, elev: PackedByteArray, c: Vector2, r: float, h: float) -> void:
	for i in _disc(m, c, r):
		var d: float = _cell_pos(m, i).distance_to(c) / r
		var k: float = 0.5 + 0.5 * cos(d * PI)
		elev[i] = maxi(int(elev[i]), 128 + int(round(h * k / _CMap.ELEV_Q)))

static func build() -> Dictionary:
	var m: Dictionary = _CMap.new_map(HALF_X, HALF_Z, NAME)
	m["title"] = TITLE
	m["mode"] = "coop"
	m["desc"] = "Два союзника в одном углу за ручьём. Три брода, два из них перекрываются шлюзами."
	var water: PackedByteArray = m["water"]
	var zone: PackedByteArray = m["zone"]
	var block: PackedByteArray = m["block"]
	var elev: PackedByteArray = m["elev"]
	var ground: PackedByteArray = m["ground"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261209

	# ── ручей ────────────────────────────────────────────────────────────────
	for s in range(STREAM.size() - 1):
		var a: Vector2 = STREAM[s]
		var b: Vector2 = STREAM[s + 1]
		var n: int = int(a.distance_to(b) / 1.5) + 1
		for k in range(n + 1):
			var p: Vector2 = a.lerp(b, float(k) / float(n))
			for i in _disc(m, p, 4.6):
				water[i] = _CMap.W_DEEP
			for i in _disc(m, p, 8.5):
				if water[i] == 0:
					ground[i] = _CMap.G_DARK
	# ── озеро между западным и средним бродом ───────────────────────────────
	for c in [LAKE, LAKE + Vector2(14.0, 6.0), LAKE + Vector2(-12.0, -3.0)]:
		for i in _disc(m, c, 17.0):
			water[i] = _CMap.W_DEEP
	for i in _disc(m, LAKE, 36.0):
		if water[i] == 0 and _cell_pos(m, i).distance_to(LAKE) < 30.0:
			ground[i] = _CMap.G_SAND
	# ── броды ────────────────────────────────────────────────────────────────
	for f in [FORD_W, FORD_M, FORD_S]:
		for i in _disc(m, f, 9.5):
			if water[i] == _CMap.W_DEEP:
				water[i] = _CMap.W_FORD
		for i in _disc(m, f, 15.0):
			if water[i] == 0:
				ground[i] = _CMap.G_SAND
	# ── болота-поймы у западного и южного бродов ────────────────────────────
	for i in _disc(m, FORD_W, 14.0):
		zone[i] = 1
		if water[i] == 0:
			ground[i] = _CMap.G_DARK
	for i in _disc(m, FORD_S, 14.0):
		zone[i] = 2
		if water[i] == 0:
			ground[i] = _CMap.G_DARK
	# ── «ворота» за средним бродом: две скалы и холм под башни ──────────────
	for c in [Vector2(-104.0, 16.0), Vector2(-110.0, 24.0), Vector2(-60.0, 50.0), Vector2(-54.0, 58.0)]:
		for i in _disc(m, c, 8.5):
			if water[i] == 0:
				block[i] = 1
				ground[i] = _CMap.G_STONE
	_hill(m, elev, Vector2(-100.0, 52.0), 20.0, 2.0)
	# ── скалы и холмы за ручьём (узости на подходах орды) ───────────────────
	for c in [Vector2(-20.0, -64.0), Vector2(-12.0, -58.0), Vector2(46.0, 34.0), Vector2(52.0, 42.0),
			Vector2(108.0, -20.0), Vector2(116.0, -14.0), Vector2(86.0, 96.0)]:
		for i in _disc(m, c, 7.5):
			if water[i] == 0 and zone[i] == 0:
				block[i] = 1
				ground[i] = _CMap.G_STONE
	_hill(m, elev, Vector2(40.0, -40.0), 26.0, 2.5)
	_hill(m, elev, Vector2(140.0, 50.0), 24.0, 2.0)
	_hill(m, elev, Vector2(-190.0, 10.0), 18.0, 1.5)
	# Выжженная земля у лагерей орды
	for i in _disc(m, CAMP, 38.0):
		ground[i] = _CMap.G_SCORCH
	for i in _disc(m, CAMP2, 20.0):
		ground[i] = _CMap.G_SCORCH
	m["water"] = water
	m["zone"] = zone
	m["block"] = block
	m["elev"] = elev
	m["ground"] = ground

	var objs: Array = m["objects"]
	# ── стороны ──────────────────────────────────────────────────────────────
	objs.append({"t": "start", "slot": 0, "x": P_START.x, "z": P_START.y})
	objs.append({"t": "start", "slot": 1, "x": A_START.x, "z": A_START.y})
	objs.append({"t": "sluice", "zone": 1, "x": FORD_W.x + 4.0, "z": FORD_W.y + 25.0})
	objs.append({"t": "sluice", "zone": 2, "x": FORD_S.x - 25.0, "z": FORD_S.y + 2.0})
	# ── ресурсы оплота: двойной запас ───────────────────────────────────────
	var keep: Array = [P_START, A_START]        # где не сажаем лес и декор
	for p in [Vector2(-236.0, 100.0), Vector2(-188.0, 50.0), Vector2(-124.0, 134.0), Vector2(-172.0, 86.0)]:
		objs.append({"t": "ore", "res": "gold", "x": p.x, "z": p.y})
		keep.append(p)
	# Камня — шесть россыпей: живой прогон 08.12 показал, что союзный Компьютер (до 90
	# рабочих) упирается в камень первым и шлёт рабочих за ручей под удар орды
	for p in [Vector2(-240.0, 58.0), Vector2(-196.0, 122.0), Vector2(-118.0, 92.0), Vector2(-160.0, 136.0),
			Vector2(-106.0, 124.0), Vector2(-140.0, 82.0)]:
		objs.append({"t": "ore", "res": "stone", "x": p.x, "z": p.y})
		keep.append(p)
	for p in [Vector2(-150.0, 44.0), Vector2(-232.0, 14.0)]:
		objs.append({"t": "mine", "own": -1, "guard": false, "x": p.x, "z": p.y})
		keep.append(p)
	# ── дальняя добыча за ручьём ────────────────────────────────────────────
	for p in [Vector2(-6.0, -96.0), Vector2(72.0, 64.0)]:
		objs.append({"t": "mine", "own": -1, "guard": true, "x": p.x, "z": p.y})
		keep.append(p)
	objs.append({"t": "mine", "own": Constants.FACTION_GOBLIN, "guard": false, "x": 150.0, "z": -58.0})
	keep.append(Vector2(150.0, -58.0))
	for p in [Vector2(22.0, -18.0), Vector2(112.0, 22.0), Vector2(-150.0, -100.0)]:
		objs.append({"t": "ore", "res": "gold", "x": p.x, "z": p.y})
		keep.append(p)
	for p in [Vector2(64.0, -104.0), Vector2(42.0, 124.0), Vector2(150.0, 104.0), Vector2(-60.0, -110.0)]:
		objs.append({"t": "ore", "res": "stone", "x": p.x, "z": p.y})
		keep.append(p)
	# ── орда ─────────────────────────────────────────────────────────────────
	objs.append({"t": "camp", "x": CAMP.x, "z": CAMP.y})
	objs.append({"t": "camp", "x": CAMP2.x, "z": CAMP2.y})
	keep.append(CAMP)
	keep.append(CAMP2)
	for p in [Vector2(250.0, -6.0), Vector2(110.0, -142.0), Vector2(140.0, 142.0)]:
		objs.append({"t": "entry", "x": p.x, "z": p.y})
	for p in [Vector2(58.0, -4.0), Vector2(96.0, 124.0)]:
		objs.append({"t": "lair", "x": p.x, "z": p.y})
		keep.append(p)
	# Дороги, которые лесом не засаживаем: от бродов к базам и между базами
	var roads: Array = [[FORD_M, Vector2(-82.0, 36.0)], [Vector2(-82.0, 36.0), A_START], [Vector2(-82.0, 36.0), P_START],
		[FORD_W, P_START], [FORD_S, A_START], [P_START, A_START], [CAMP, FORD_M], [CAMP, FORD_W], [CAMP2, FORD_S],
		[CAMP, CAMP2], [CAMP2, FORD_M]]

	# ── лес ──────────────────────────────────────────────────────────────────
	var trees: Array = []
	var free := func(p: Vector2, base_r: float) -> bool:
		if absf(p.x) > HALF_X - 3.0 or absf(p.y) > HALF_Z - 3.0:
			return false
		var i: int = _cell_at(m, p)
		if water[i] != 0 or block[i] != 0 or zone[i] != 0:
			return false
		for k in range(keep.size()):
			# у баз — широкая поляна под застройку, у руды и рудников — малая
			if p.distance_to(keep[k]) < (base_r if k < 2 else 11.0):
				return false
		for rd in roads:
			var a: Vector2 = rd[0]
			var b: Vector2 = rd[1]
			var t: float = clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 0.01), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) < 9.0:
				return false
		return true
	var grove := func(c: Vector2, rx: float, rz: float, count: int, f: int) -> void:
		var tries := 0
		var put := 0
		while put < count and tries < count * 12:
			tries += 1
			var p := Vector2(c.x + rng.randf_range(-rx, rx), c.y + rng.randf_range(-rz, rz))
			if not free.call(p, 34.0):
				continue
			var ok := true
			for q in trees:
				if absf((q as Vector2).x - p.x) < 2.4 and (q as Vector2).distance_to(p) < 2.4:
					ok = false
					break
			if not ok:
				continue
			trees.append(p)
			objs.append({"t": "tree", "k": rng.randi_range(1, 4), "s": snappedf(rng.randf_range(0.9, 1.2), 0.05), "f": f,
				"x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			put += 1
	# Оплот: пояс по западной и южной кромке и рощи между базами (×2 дерева)
	grove.call(Vector2(-247.0, 60.0), 11.0, 84.0, 430, 0)
	grove.call(Vector2(-150.0, 142.0), 96.0, 7.0, 360, 0)
	grove.call(Vector2(-234.0, 126.0), 16.0, 16.0, 150, 0)
	grove.call(Vector2(-176.0, 60.0), 12.0, 10.0, 70, 0)
	grove.call(Vector2(-126.0, 68.0), 12.0, 10.0, 70, 0)
	grove.call(Vector2(-182.0, 118.0), 13.0, 10.0, 60, 0)
	grove.call(Vector2(-214.0, 30.0), 18.0, 12.0, 90, 0)
	grove.call(Vector2(-104.0, 112.0), 14.0, 14.0, 80, 0)
	grove.call(Vector2(-150.0, 8.0), 22.0, 12.0, 110, 0)
	grove.call(Vector2(-60.0, 92.0), 18.0, 16.0, 100, 0)
	# За ручьём: рощи-ориентиры и лес у лагеря орды
	for g in [[Vector2(-200.0, -100.0), 30.0, 22.0, 170], [Vector2(-90.0, -80.0), 22.0, 18.0, 110],
			[Vector2(10.0, -120.0), 26.0, 14.0, 110], [Vector2(60.0, 0.0), 14.0, 22.0, 80],
			[Vector2(30.0, 70.0), 16.0, 14.0, 70], [Vector2(120.0, 70.0), 20.0, 16.0, 100],
			[Vector2(170.0, 10.0), 22.0, 24.0, 130], [Vector2(230.0, -40.0), 16.0, 40.0, 130],
			[Vector2(90.0, -70.0), 20.0, 16.0, 90], [Vector2(180.0, 130.0), 40.0, 10.0, 110]]:
		grove.call(g[0], float(g[1]), float(g[2]), int(g[3]), 0)

	# ── декор ────────────────────────────────────────────────────────────────
	var deco := func(c: Vector2, r: float, ks: Array, count: int, sc: float) -> void:
		for _k in range(count * 4):
			if count <= 0:
				break
			var a: float = rng.randf() * TAU
			var p := c + Vector2(cos(a), sin(a)) * sqrt(rng.randf()) * r
			if not free.call(p, 20.0):
				continue
			var k: int = int(ks[rng.randi() % ks.size()])
			if k == 0:
				objs.append({"t": "bush", "k": rng.randi_range(1, 4), "s": sc, "x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			else:
				objs.append({"t": "deco", "k": k, "s": sc, "x": snappedf(p.x, 0.1), "z": snappedf(p.y, 0.1)})
			count -= 1
	deco.call(Vector2(-180.0, 90.0), 70.0, [0, 1, 2, 3, 10, 11, 4, 5], 70, 1.0)     # оплот: кусты, грибы, трава, камушки
	deco.call(Vector2(-180.0, 90.0), 55.0, [12, 13], 10, 1.0)                        # тыквы у баз
	deco.call(LAKE, 34.0, [7, 8, 9, 10, 11, 0], 36, 1.0)                             # берег озера
	deco.call(FORD_W, 26.0, [7, 8, 9, 1, 2, 10], 24, 1.0)                            # болото
	deco.call(FORD_S, 26.0, [7, 8, 9, 1, 3, 11], 24, 1.0)
	deco.call(Vector2(-100.0, 52.0), 22.0, [4, 5, 6], 14, 1.0)                       # камни на холме
	deco.call(CAMP, 46.0, [14, 15, 4, 6], 40, 1.0)                                   # кости у лагерей
	deco.call(CAMP2, 26.0, [14, 15, 5], 18, 1.0)
	deco.call(Vector2(40.0, 0.0), 120.0, [0, 4, 5, 6, 10, 11, 1, 2], 110, 1.0)       # поле за ручьём
	# Указатели у бродов (на своём берегу) и пугало между базами
	for p in [FORD_M + Vector2(-12.0, 12.0), FORD_W + Vector2(-8.0, 17.0), FORD_S + Vector2(-17.0, -7.0)]:
		objs.append({"t": "deco", "k": 16, "s": 1.0, "x": p.x, "z": p.y})
	objs.append({"t": "deco", "k": 18, "s": 1.0, "x": -178.0, "z": 100.0})
	return m
