extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## ПРЕВЬЮ КАРТЫ ДЛЯ МЕНЮ (ТЗ 09.12.2026, ручка perf_config.map_preview)
## ═════════════════════════════════════════════════════════════════════════════
## Картинка-схема рисуется ИЗ ДАННЫХ карты (*.ttsmap), готовых файлов-картинок
## нет: слои клеток → цвет точки, объекты → значки поверх.
##   земля   — цвет вида (трава, песок, выжженная, тёмная трава, камень),
##             подъём подсвечивает, скала — тёмно-серая;
##   вода    — глубокая синяя, брод светлый;
##   пойма   — косая штриховка бирюзой (залитая на старте — синяя со штрихом);
##   объекты — лес, золото/камень, рудники, старты слотов (цвет слота),
##             лагеря, входы и логова орды, шлюзы (цвет поймы).
## Кэш — по имени и времени правки файла: карта из редактора, сохранённая
## заново, перерисуется; встроенная рисуется один раз за запуск. Битый, пустой
## или пропавший файл даёт серую заглушку и подпись, null наружу не уходит.
## «Карта: случайная» (генератор) — условная схема: мир сеется зерном при старте.

const _CMap := preload("res://scripts/map/CustomMap.gd")

## Ширина картинки в точках, не меньше (клетка — 1..4 точки)
const TARGET_W := 520
const SLOT_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.22), Color(0.98, 0.85, 0.25), Color(0.72, 0.42, 0.95)]
const ZONE_COLORS := [Color(0.25, 0.85, 0.85), Color(0.95, 0.55, 0.85), Color(0.98, 0.72, 0.3), Color(0.7, 0.95, 0.45)]
const GROUND_COLORS := [Color(0.36, 0.52, 0.25), Color(0.76, 0.69, 0.45), Color(0.36, 0.29, 0.22),
	Color(0.25, 0.40, 0.20), Color(0.54, 0.54, 0.52)]
const C_DEEP := Color(0.15, 0.34, 0.60)
const C_FORD := Color(0.66, 0.69, 0.57)   # песок под мелью (ТЗ 10.12.2026, п. 2)
const C_BLOCK := Color(0.33, 0.32, 0.32)
const C_TREE := Color(0.12, 0.29, 0.13)

## ключ → [Texture2D, подпись]
static var _cache: Dictionary = {}
## Стендам: сколько раз картинка рисовалась заново и сколько отдано из кэша
static var builds: int = 0
static var hits: int = 0
## Последний ответ был заглушкой (файл не читается)
static var last_broken: bool = false

static func clear_cache() -> void:
	_cache.clear()

static func _file_of(map_name: String) -> String:
	var p: String = _CMap.path_of(map_name)
	if FileAccess.file_exists(p):
		return p
	p = _CMap.BUILTIN_DIR + map_name + _CMap.EXT
	return p if FileAccess.file_exists(p) else ""

## Картинка и подпись карты по имени из списка меню ("" — генератор).
## Всегда возвращает [Texture2D, String]
static func for_name(map_name: String) -> Array:
	last_broken = false
	if map_name == "":
		return _cached("__random", func(): return [_random_image(), "Случайная карта: мир сеется заново при каждом старте (схема условная)"])
	var path: String = _file_of(map_name)
	var stamp: int = int(FileAccess.get_modified_time(path)) if path != "" else -1
	var flen: int = 0
	if path != "":
		var fa := FileAccess.open(path, FileAccess.READ)
		if fa != null:
			flen = int(fa.get_length())
			fa.close()
	var key: String = "%s|%d|%d" % [map_name, stamp, flen]
	var got: Array = _cached(key, func():
		var m: Dictionary = _CMap.load_file(map_name) if path != "" else {}
		if not _CMap.valid(m):
			return [_broken_image(), "Файл карты не читается — партия пойдёт на случайной карте", true]
		return [image_of(m), caption_of(m)])
	last_broken = got.size() > 2
	return got

## Картинка и подпись словаря карты (редактор, стенды)
static func for_map(m: Dictionary) -> Array:
	if not _CMap.valid(m):
		last_broken = true
		return [ImageTexture.create_from_image(_broken_image()), "Карта не читается"]
	last_broken = false
	return [ImageTexture.create_from_image(image_of(m)), caption_of(m)]

static func _cached(key: String, make: Callable) -> Array:
	var c: Variant = _cache.get(key)
	if c != null:
		hits += 1
		return c
	builds += 1
	var r: Array = make.call()
	var img: Image = r[0]
	var out: Array = [ImageTexture.create_from_image(img), String(r[1])]
	if r.size() > 2:
		out.append(true)
	# старые версии той же карты (другое время правки) больше не нужны
	var head: String = key.get_slice("|", 0) + "|"
	for k in _cache.keys():
		if String(k).begins_with(head):
			_cache.erase(k)
	_cache[key] = out
	return out

## Строка под картинкой: размер и что на карте есть
static func caption_of(m: Dictionary) -> String:
	var starts := 0
	for s in range(4):
		if _CMap.start_of(m, s).is_finite():
			starts += 1
	var zone: PackedByteArray = m["zone"]
	var zs: Array = _CMap.zones_of(m)
	var zones := 0
	var auto := 0
	for zi in range(1, _CMap.ZONE_MAX + 1):
		if zone.has(zi):
			zones += 1
			if float((zs[zi - 1] as Dictionary).get("auto_min", 0.0)) > 0.0:
				auto += 1
	var parts: Array = ["%d × %d м" % [int(round(float(m["half_x"]) * 2.0)), int(round(float(m["half_z"]) * 2.0))],
		"стартов %d" % starts]
	if zones > 0:
		parts.append("пойм %d (шлюзов %d%s)" % [zones, _CMap.objects_of(m, "sluice").size(),
			(", паводок по часам %d" % auto) if auto > 0 else ""])
	var camps: int = _CMap.objects_of(m, "camp").size()
	parts.append(("лагерей орды %d" % camps) if camps > 0 else "без орды")
	var gold := 0
	var stone := 0
	for o in _CMap.objects_of(m, "ore"):
		if String((o as Dictionary).get("res", "gold")) == "gold":
			gold += 1
		else:
			stone += 1
	parts.append("золото %d, камень %d, рудников %d" % [gold, stone, _CMap.objects_of(m, "mine").size()])
	var txt: String = " · ".join(parts)
	var desc: String = String(m.get("desc", ""))
	return txt if desc == "" else "%s\n%s" % [desc, txt]

static func _put(img: Image, x: int, y: int, half: int, col: Color, edge: Color = Color(0, 0, 0, 0)) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	if edge.a > 0.0:
		var r0 := Rect2i(x - half - 1, y - half - 1, half * 2 + 3, half * 2 + 3).intersection(Rect2i(0, 0, w, h))
		if r0.size.x > 0 and r0.size.y > 0:
			img.fill_rect(r0, edge)
	var r1 := Rect2i(x - half, y - half, half * 2 + 1, half * 2 + 1).intersection(Rect2i(0, 0, w, h))
	if r1.size.x > 0 and r1.size.y > 0:
		img.fill_rect(r1, col)

## Схема карты. Карта обязана быть годной (valid) — зовущий проверяет
static func image_of(m: Dictionary) -> Image:
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var water: PackedByteArray = m["water"]
	var ground: PackedByteArray = m["ground"]
	var block: PackedByteArray = m["block"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var zs: Array = _CMap.zones_of(m)
	var buf := PackedByteArray()
	buf.resize(cols * rows * 3)
	for r in range(rows):
		for c in range(cols):
			var i: int = r * cols + c
			var col: Color
			var w: int = water[i]
			var z: int = zone[i]
			if block[i] != 0:
				col = C_BLOCK
			elif w == _CMap.W_DEEP:
				col = C_DEEP
			elif w == _CMap.W_FORD:
				col = C_FORD
			else:
				col = GROUND_COLORS[mini(int(ground[i]), GROUND_COLORS.size() - 1)]
				var up: float = float(int(elev[i]) - 128) * 0.02
				col = col.lightened(clampf(up, 0.0, 0.35)) if up >= 0.0 else col.darkened(clampf(-up, 0.0, 0.35))
			if z >= 1 and z <= _CMap.ZONE_MAX:
				var flooded: bool = bool((zs[z - 1] as Dictionary).get("flooded", false))
				if flooded and w != _CMap.W_FORD:
					col = C_DEEP.lightened(0.12)
				if (c + r) % 3 == 0:
					col = col.lerp(ZONE_COLORS[z - 1], 0.75)
				else:
					col = col.lerp(ZONE_COLORS[z - 1], 0.22)
			buf[i * 3] = int(clampf(col.r, 0.0, 1.0) * 255.0)
			buf[i * 3 + 1] = int(clampf(col.g, 0.0, 1.0) * 255.0)
			buf[i * 3 + 2] = int(clampf(col.b, 0.0, 1.0) * 255.0)
	var img: Image = Image.create_from_data(cols, rows, false, Image.FORMAT_RGB8, buf)
	var s: int = clampi(int(ceil(float(TARGET_W) / float(maxi(cols, 1)))), 1, 4)
	if s > 1:
		img.resize(cols * s, rows * s, Image.INTERPOLATE_NEAREST)
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	var k: float = float(s) / _CMap.CELL
	var black := Color(0.05, 0.05, 0.05)
	# Порядок: лес → ресурсы → орда → шлюзы → старты (главное — сверху)
	var later: Array = []
	for o in m["objects"]:
		var d: Dictionary = o
		var t: String = String(d.get("t", ""))
		var px: int = int((float(d["x"]) + hx) * k)
		var py: int = int((float(d["z"]) + hz) * k)
		if t == "tree":
			_put(img, px, py, 0 if s < 3 else 1, C_TREE)
		elif t == "bush" or t == "deco":
			continue
		elif t == "prop":
			# Стены и башни крепости — точками кладки, прочее — мелочь
			if String(d.get("id", "")).begins_with("wall") or String(d.get("id", "")).begins_with("tower") or String(d.get("id", "")).begins_with("ruin"):
				_put(img, px, py, 1, Color(0.72, 0.71, 0.66))
		else:
			later.append([t, px, py, d])
	var order := {"ore": 0, "mine": 1, "lair": 2, "entry": 2, "bld": 2, "squad": 2, "camp": 3, "sluice": 4, "start": 5}
	later.sort_custom(func(a, b): return int(order.get(a[0], 2)) < int(order.get(b[0], 2)))
	for it in later:
		var t2: String = it[0]
		var x: int = it[1]
		var y: int = it[2]
		var d2: Dictionary = it[3]
		match t2:
			"ore":
				_put(img, x, y, 2, Color(1.0, 0.85, 0.2) if String(d2.get("res", "gold")) == "gold" else Color(0.82, 0.82, 0.86), black)
			"citadel":
				_put(img, x, y, 5, Color(0.93, 0.90, 0.80), black)
			"mine":
				var horde: bool = int(d2.get("own", -1)) == Constants.FACTION_GOBLIN
				_put(img, x, y, 4, Color(0.85, 0.2, 0.15) if horde else black)
				_put(img, x, y, 2, Color(1.0, 0.78, 0.1))
			"camp":
				_put(img, x, y, 6, Color(0.45, 0.85, 0.3), black)
				_put(img, x, y, 2, black)
			"lair":
				_put(img, x, y, 3, Color(0.55, 0.36, 0.2), black)
			"entry":
				_put(img, x, y, 2, Color(0.45, 0.85, 0.3), black)
			"sluice":
				var zc: Color = ZONE_COLORS[clampi(int(d2.get("zone", 1)), 1, _CMap.ZONE_MAX) - 1]
				_put(img, x, y, 4, Color.WHITE, black)
				_put(img, x, y, 2, zc)
			"start":
				var sl: int = clampi(int(d2.get("slot", 0)), 0, 3)
				_put(img, x, y, 7, Color.WHITE, black)
				_put(img, x, y, 5, SLOT_COLORS[sl])
			"bld":
				var bs: int = int(d2.get("slot", 0))
				_put(img, x, y, 2, SLOT_COLORS[bs] if bs >= 0 and bs < 4 else Color(0.45, 0.85, 0.3), black)
			"squad":
				var ss: int = int(d2.get("slot", 0))
				_put(img, x, y, 1, SLOT_COLORS[ss] if ss >= 0 and ss < 4 else Color(0.45, 0.85, 0.3))
	return img

## Заглушка «файл не читается»: серое поле с красным крестом
static func _broken_image() -> Image:
	var img := Image.create(260, 146, false, Image.FORMAT_RGB8)
	img.fill(Color(0.22, 0.22, 0.24))
	for i in range(-40, 41):
		for t in range(-2, 3):
			_put(img, 130 + i + t, 73 + i, 0, Color(0.8, 0.2, 0.2))
			_put(img, 130 + i + t, 73 - i, 0, Color(0.8, 0.2, 0.2))
	return img

## Условная схема карты генератора: поле, река с бродом посередине, базы по краям
static func _random_image() -> Image:
	var w := 260
	var h := 146
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(GROUND_COLORS[0])
	for y in range(h):
		var cx: int = int(w * 0.5 + sin(float(y) * 0.045) * 26.0)
		var ford: bool = absi(y - h / 2) < 9
		img.fill_rect(Rect2i(cx - 6, y, 13, 1), C_FORD if ford else C_DEEP)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for _i in range(420):
		var x: int = rng.randi_range(2, w - 3)
		var y2: int = rng.randi_range(2, h - 3)
		if absi(x - w / 2) < 40 or (x < 60 and absi(y2 - h / 2) < 30) or (x > w - 60 and absi(y2 - h / 2) < 30):
			continue
		_put(img, x, y2, 0, C_TREE)
	_put(img, 30, h / 2, 5, SLOT_COLORS[0], Color.WHITE)
	_put(img, w - 30, h / 2, 5, SLOT_COLORS[1], Color.WHITE)
	_put(img, w - 46, 22, 4, Color(0.45, 0.85, 0.3), Color(0.05, 0.05, 0.05))
	return img
