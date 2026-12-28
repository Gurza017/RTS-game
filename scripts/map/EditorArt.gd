extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## АРТ РЕДАКТОРА КАРТ: ЗНАЧКИ КИСТЕЙ И КАРТИНКИ ОБЪЕКТОВ (ТЗ 10.12.2026)
## ═════════════════════════════════════════════════════════════════════════════
## Редактор рисует объекты теми же спрайтами, что партия: деревья (первый кадр
## ленты), кусты, декор, самородки и камни, рудник, постройки по цвету
## владельца, хижины орды, логово, бойцы отрядов. Для того, у чего своего
## рисунка в паке нет (шлюз, вход волн, рельеф, поймы, вода), — значки и
## текстуры рисуются здесь же, процедурно, в той же палитре.
## Всё кэшируется по ключу: картинка режется один раз за сессию редактора.

const _BB := preload("res://scripts/BillboardUtil.gd")
const _FortA := preload("res://scripts/fort/FortArt.gd")

const TREE := "res://assets/environment/resources/Tree%d.png"
const BUSH := "res://assets/environment/terrain/Bushe%d.png"
const DECO := "res://assets/environment/resources/Deco/%02d.png"
const GOLD := "res://assets/environment/resources/Gold Stone %d.png"
const ROCK := "res://assets/environment/resources/Rock%d.png"
const MINE := "res://assets/environment/resources/Gold_mine/GoldMine_Inactive.png"
const MINE_GOB := "res://assets/environment/resources/Gold_mine/GoldMine_Active.png"
const HUT := "res://assets/factions/Goblin/Goblins building/Goblin Hut.png"
const LAIR_TREE := "res://assets/factions/orc/Troll/Root Troll/Dead Tree.png"
const LAIR_SPIKE := "res://assets/factions/orc/Troll/Root Troll/Skull Spike_01.png"
const TROLL := "res://assets/factions/orc/Troll/Troll_Idle.png"
const BLD_ROOT := "res://assets/factions/humans/buildings/%s Buildings/%s.png"
const FIG_ROOT := "res://assets/ui/unit_figures/%s/%s.png"
const BLD_NAMES := {"castle": "Castle", "barracks": "Barracks", "archery": "Archery", "smithy": "Monastery",
	"house": "House1", "tower": "Tower", "market": "Market", "storehouse": "Storehouse",
	"stable": "Stable", "siege_workshop": "SiegeWorkshop"}
const WILD := {"goblin_spearman": "res://assets/factions/Goblin/Spear Goblin_Idle.png",
	"big_goblin": "res://assets/factions/Goblin/Spear Goblin_Idle.png",
	"goblin_rider": "res://assets/factions/Goblin/Pig Rider_Idle.png"}
const AVATAR := {
	"horseman": "res://assets/factions/humans/units/new units/Horseman/Horseman Avatar/Horseman_Avatar_01.png",
	"swordsman": "res://assets/factions/humans/units/new units/Swordsman/Swordsman Avatar/Swordsman_Avatar_1.png",
	"catapult": "res://assets/factions/humans/units/new units/Catapult/Catapult Avatar/Cataput_Avatar_01.png"}
## Цвет набора спрайтов по слоту владельца
const SLOT_COLOR := {0: "Blue", 1: "Red", 2: "Yellow", 3: "Purple"}

static var _cache: Dictionary = {}

# ═════════════════════════════════════════════════════════════════════════════
# КАРТИНКИ
# ═════════════════════════════════════════════════════════════════════════════
static func _img_of(path: String) -> Image:
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img

## Первый кадр ленты (или вся картинка), обрезанный по силуэту.
## Ответ — текстура и доля «низа» (ноги на земле): [Texture2D, aspect]
static func frame(path: String) -> Texture2D:
	var key: String = "f:" + path
	if _cache.has(key):
		return _cache[key]
	var out: Texture2D = null
	var img: Image = _img_of(path)
	if img != null:
		var tex := load(path) as Texture2D
		var n: int = maxi(_BB.frame_count(tex), 1)
		var fw: int = img.get_width() / n
		var fr: Image = img.get_region(Rect2i(0, 0, fw, img.get_height()))
		var used: Rect2i = fr.get_used_rect()
		if used.size.x > 2 and used.size.y > 2:
			fr = fr.get_region(used)
		out = ImageTexture.create_from_image(fr)
	_cache[key] = out
	return out

static func building(bid: String, slot: int) -> Texture2D:
	if bid == "goblin_hut" or slot == 9:
		return frame(HUT)
	var nm: String = String(BLD_NAMES.get(bid, "House1"))
	var col: String = String(SLOT_COLOR.get(slot, "Blue"))
	for c in [col, "Blue"]:
		var p: String = BLD_ROOT % [c, nm]
		if ResourceLoader.exists(p):
			return frame(p)
	return null

static func unit(uid: String, slot: int) -> Texture2D:
	if WILD.has(uid):
		return frame(String(WILD[uid]))
	if AVATAR.has(uid):
		return frame(String(AVATAR[uid]))
	var col: String = String(SLOT_COLOR.get(slot, "Blue"))
	for c in [col, "Blue"]:
		var p: String = FIG_ROOT % [c, uid]
		if ResourceLoader.exists(p):
			return frame(p)
	return null

## Картинка объекта карты для живого вида (null — рисовать своим способом)
static func object_tex(o: Dictionary) -> Texture2D:
	match String(o.get("t", "")):
		"tree":
			return frame(TREE % clampi(int(o.get("k", 1)), 1, 4))
		"bush":
			return frame(BUSH % clampi(int(o.get("k", 1)), 1, 4))
		"deco":
			return frame(DECO % clampi(int(o.get("k", 1)), 1, 18))
		"prop":
			return _FortA.tex(String(o.get("id", "")))
		"citadel":
			return frame(_FortA.DIR + "citadel.png")
		"mine":
			return frame(MINE_GOB if int(o.get("own", -1)) >= 0 else MINE)
		"bld":
			return building(String(o.get("id", "house")), int(o.get("slot", 0)))
		"start":
			return building("castle", int(o.get("slot", 0)))
		"lair":
			return frame(LAIR_TREE)
		"camp":
			return frame(HUT)
	return null

# ═════════════════════════════════════════════════════════════════════════════
# ПРОЦЕДУРНЫЕ ТЕКСТУРЫ (для того, у чего своего рисунка в паке нет)
# ═════════════════════════════════════════════════════════════════════════════
static func _blank(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img

static func _disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	for y in range(maxi(int(c.y - r - 1.0), 0), mini(int(c.y + r + 2.0), img.get_height())):
		for x in range(maxi(int(c.x - r - 1.0), 0), mini(int(c.x + r + 2.0), img.get_width())):
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a: float = clampf(r - d + 0.5, 0.0, 1.0) * col.a
			if a > 0.0:
				img.set_pixel(x, y, img.get_pixel(x, y).blend(Color(col.r, col.g, col.b, a)))

static func _rect(img: Image, r: Rect2, col: Color) -> void:
	for y in range(maxi(int(r.position.y), 0), mini(int(r.end.y), img.get_height())):
		for x in range(maxi(int(r.position.x), 0), mini(int(r.end.x), img.get_width())):
			img.set_pixel(x, y, img.get_pixel(x, y).blend(col))

static func _line(img: Image, a: Vector2, b: Vector2, w: float, col: Color) -> void:
	var n: int = int(a.distance_to(b)) + 1
	for k in range(n + 1):
		_disc(img, a.lerp(b, float(k) / float(n)), w * 0.5, col)

## Шлюз: каменные быки, деревянный щит и цветной флажок поймы
static func sluice(zone: int) -> Texture2D:
	var key: String = "sl:%d" % zone
	if _cache.has(key):
		return _cache[key]
	var img := _blank(64, 64)
	var zc: Color = zone_color(zone)
	_rect(img, Rect2(6, 30, 12, 28), Color(0.52, 0.50, 0.48))
	_rect(img, Rect2(46, 30, 12, 28), Color(0.52, 0.50, 0.48))
	_rect(img, Rect2(6, 30, 12, 3), Color(0.68, 0.66, 0.62))
	_rect(img, Rect2(46, 30, 12, 3), Color(0.68, 0.66, 0.62))
	_rect(img, Rect2(18, 36, 28, 18), Color(0.50, 0.33, 0.18))
	for yy in [40, 45, 50]:
		_rect(img, Rect2(18, yy, 28, 1), Color(0.33, 0.21, 0.11))
	_rect(img, Rect2(16, 24, 32, 4), Color(0.42, 0.28, 0.15))
	_line(img, Vector2(12, 30), Vector2(12, 6), 2.0, Color(0.30, 0.20, 0.12))
	for yy2 in range(6, 18):
		_rect(img, Rect2(13, yy2, 14 - (yy2 - 6) / 2, 1), zc)
	_rect(img, Rect2(18, 54, 28, 4), Color(0.45, 0.78, 0.95, 0.9))
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t

## Вход волн: красная стрела-указатель на земле
static func entry() -> Texture2D:
	if _cache.has("entry"):
		return _cache["entry"]
	var img := _blank(64, 64)
	_disc(img, Vector2(32, 32), 30.0, Color(0.10, 0.05, 0.05, 0.55))
	_line(img, Vector2(12, 32), Vector2(46, 32), 9.0, Color(0.92, 0.30, 0.20))
	for k in range(16):
		_line(img, Vector2(44 + k * 0.0, 32 - 14 + k), Vector2(58, 32), 3.0, Color(0.92, 0.30, 0.20))
		_line(img, Vector2(44, 32 + 14 - k), Vector2(58, 32), 3.0, Color(0.92, 0.30, 0.20))
	var t := ImageTexture.create_from_image(img)
	_cache["entry"] = t
	return t

## Флажок старта / метка владельца (цвет слота)
static func flag(col: Color) -> Texture2D:
	var key: String = "fl:" + col.to_html()
	if _cache.has(key):
		return _cache[key]
	var img := _blank(48, 64)
	_line(img, Vector2(10, 62), Vector2(10, 4), 3.0, Color(0.30, 0.20, 0.12))
	for y in range(6, 30):
		var w: int = 30 - absi(y - 18) / 2
		_rect(img, Rect2(11, y, w, 1), col)
	_disc(img, Vector2(10, 4), 3.0, Color(0.95, 0.82, 0.35))
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t

static func zone_color(z: int) -> Color:
	match z:
		2: return Color(0.90, 0.42, 0.62)
		3: return Color(0.30, 0.80, 0.78)
		4: return Color(0.92, 0.72, 0.26)
	return Color(0.62, 0.34, 0.86)

# ═════════════════════════════════════════════════════════════════════════════
# ЗНАЧКИ КИСТЕЙ ДЛЯ ЛЕВОЙ ПАНЕЛИ (56 × 56, карточка с фоном)
# ═════════════════════════════════════════════════════════════════════════════
const ICON := 56

static func _card(bg: Color) -> Image:
	var img := _blank(ICON, ICON)
	for y in range(ICON):
		for x in range(ICON):
			var cx: float = minf(minf(float(x), float(ICON - 1 - x)), minf(float(y), float(ICON - 1 - y)))
			if cx < 0.0:
				continue
			# Скруглённые углы радиусом 7
			var rx: float = maxf(7.0 - float(mini(x, ICON - 1 - x)), 0.0)
			var ry: float = maxf(7.0 - float(mini(y, ICON - 1 - y)), 0.0)
			if rx > 0.0 and ry > 0.0 and Vector2(rx, ry).length() > 7.0:
				continue
			var k: float = 1.0 - 0.25 * float(y) / float(ICON)
			img.set_pixel(x, y, Color(bg.r * k, bg.g * k, bg.b * k, 1.0))
	return img

static func _fit(img: Image, tex: Texture2D, pad: int, tint: Color = Color.WHITE) -> void:
	if tex == null:
		return
	var src: Image = tex.get_image()
	if src == null:
		return
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var box: int = ICON - pad * 2
	var s: float = minf(float(box) / float(src.get_width()), float(box) / float(src.get_height()))
	var w: int = maxi(int(src.get_width() * s), 1)
	var h: int = maxi(int(src.get_height() * s), 1)
	src.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var ox: int = (ICON - w) / 2
	var oy: int = ICON - pad - h
	for y in range(h):
		for x in range(w):
			var c: Color = src.get_pixel(x, y)
			if c.a > 0.02:
				img.set_pixel(ox + x, oy + y, img.get_pixel(ox + x, oy + y).blend(Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a)))

## Значок кисти по её описанию (словарь BRUSHES редактора)
static func brush_icon(b: Dictionary) -> Texture2D:
	var key: String = "bi:" + String(b.get("id", ""))
	if _cache.has(key):
		return _cache[key]
	var img: Image = null
	var op: String = String(b.get("op", ""))
	match op:
		"ground":
			var cols := [Color(0.36, 0.60, 0.24), Color(0.86, 0.76, 0.50), Color(0.45, 0.33, 0.22), Color(0.20, 0.40, 0.18), Color(0.58, 0.58, 0.60)]
			img = _card(cols[clampi(int(b.get("v", 0)), 0, 4)])
			for k in range(26):
				var px: Vector2 = Vector2(float((k * 37) % 48 + 4), float((k * 53) % 48 + 4))
				_disc(img, px, 1.4, Color(1, 1, 1, 0.12) if k % 2 == 0 else Color(0, 0, 0, 0.12))
		"water":
			var v: int = int(b.get("v", 0))
			img = _card(Color(0.17, 0.43, 0.66) if v == 1 else (Color(0.80, 0.74, 0.52) if v == 2 else Color(0.36, 0.60, 0.24)))
			if v == 2:
				_rect(img, Rect2(4, 18, 48, 20), Color(0.45, 0.80, 0.92, 0.55))
			for row in [16, 28, 40]:
				if v == 0:
					break
				for x in range(10, 46, 2):
					_disc(img, Vector2(x, row + 2.5 * sin(float(x) * 0.45)), 1.2, Color(0.92, 0.98, 1.0, 0.85))
			if v == 0:
				_line(img, Vector2(14, 14), Vector2(42, 42), 4.0, Color(0.85, 0.25, 0.2))
				_line(img, Vector2(42, 14), Vector2(14, 42), 4.0, Color(0.85, 0.25, 0.2))
		"elev_add", "elev_set", "elev_smooth":
			img = _card(Color(0.32, 0.52, 0.24))
			for x in range(4, 52):
				var hh: float = 34.0 - 18.0 * exp(-pow((float(x) - 28.0) / 11.0, 2.0))
				if op == "elev_add" and int(b.get("v", 1)) < 0:
					hh = 22.0 + 16.0 * exp(-pow((float(x) - 28.0) / 11.0, 2.0))
				if op == "elev_smooth":
					hh = 30.0 - 9.0 * exp(-pow((float(x) - 28.0) / 16.0, 2.0))
				_rect(img, Rect2(x, hh, 1, 52 - hh), Color(0.48, 0.40, 0.28))
				_rect(img, Rect2(x, hh, 1, 3), Color(0.40, 0.70, 0.30))
			if op == "elev_add":
				var up: bool = int(b.get("v", 1)) > 0
				var y0: float = 16.0 if up else 8.0
				var y1: float = 4.0 if up else 20.0
				_line(img, Vector2(44, y0), Vector2(44, y1), 3.0, Color(1, 1, 1))
				_line(img, Vector2(44, y1), Vector2(39, y1 + (4.0 if up else -4.0)), 3.0, Color(1, 1, 1))
				_line(img, Vector2(44, y1), Vector2(49, y1 + (4.0 if up else -4.0)), 3.0, Color(1, 1, 1))
			elif op == "elev_set":
				_line(img, Vector2(8, 10), Vector2(48, 10), 2.0, Color(1.0, 0.9, 0.4))
		"block":
			img = _card(Color(0.36, 0.60, 0.24))
			if int(b.get("v", 1)) != 0:
				for k2 in range(5):
					_disc(img, Vector2(12 + k2 * 8, 34 - (k2 % 2) * 6), 9.0, Color(0.40 + 0.04 * k2, 0.38, 0.36))
					_disc(img, Vector2(10 + k2 * 8, 30 - (k2 % 2) * 6), 3.0, Color(0.62, 0.60, 0.58))
			else:
				_disc(img, Vector2(28, 32), 12.0, Color(0.45, 0.43, 0.40))
				_line(img, Vector2(14, 16), Vector2(42, 44), 4.0, Color(0.85, 0.25, 0.2))
		"zone":
			var zc: Color = zone_color(1)
			img = _card(Color(0.28, 0.45, 0.22))
			if int(b.get("v", 1)) != 0:
				for d in range(-56, 56, 8):
					_line(img, Vector2(d, 56), Vector2(d + 56, 0), 3.0, Color(zc.r, zc.g, zc.b, 0.7))
				_rect(img, Rect2(4, 36, 48, 14), Color(0.35, 0.65, 0.90, 0.8))
			else:
				_rect(img, Rect2(4, 36, 48, 14), Color(0.35, 0.65, 0.90, 0.35))
				_line(img, Vector2(14, 14), Vector2(42, 42), 4.0, Color(0.85, 0.25, 0.2))
		"erase":
			img = _card(Color(0.45, 0.20, 0.18))
			_rect(img, Rect2(14, 22, 28, 16), Color(0.95, 0.70, 0.75))
			_rect(img, Rect2(14, 22, 10, 16), Color(0.35, 0.55, 0.85))
		"obj":
			img = _card(Color(0.26, 0.40, 0.22))
			var t: String = String(b.get("t", ""))
			match t:
				"tree":
					var k3: int = int(b.get("k", 0))
					if k3 == 0:
						_fit(img, frame(TREE % 3), 10)
						var im2 := _card(Color(0, 0, 0, 0))
						_fit(img, frame(TREE % 1), 4)
					else:
						_fit(img, frame(TREE % k3), 4)
				"bush":
					_fit(img, frame(BUSH % 1), 8)
				"deco":
					var ks: Array = b.get("ks", [1])
					_fit(img, frame(DECO % int(ks[0])), 8)
				"ore":
					if String(b.get("res", "gold")) == "gold":
						_fit(img, frame(GOLD % 2), 6)
					else:
						_fit(img, frame(ROCK % 1), 8)
				"prop":
					img = _card(Color(0.26, 0.30, 0.28))
					_fit(img, _FortA.tex(String((b.get("pids", ["stones"]) as Array)[0])), 5)
				"citadel":
					img = _card(Color(0.26, 0.30, 0.28))
					_fit(img, _FortA.tex("citadel"), 3)
				"mine":
					_fit(img, frame(MINE), 4)
				"start":
					img = _card(Color(0.20, 0.24, 0.32))
					var sc: Color = slot_color(int(b.get("slot", 0)))
					_fit(img, building("castle", int(b.get("slot", 0))), 8)
					_fit(img, flag(sc), 2)
				"bld":
					img = _card(Color(0.22, 0.26, 0.34))
					_fit(img, building(String(b.get("bid", "house")), 0), 4)
				"squad":
					img = _card(Color(0.22, 0.26, 0.34))
					_fit(img, unit(String(b.get("unit", "spearman")), 0), 4)
				"camp":
					img = _card(Color(0.30, 0.22, 0.16))
					_fit(img, frame(HUT), 4)
				"entry":
					img = _card(Color(0.30, 0.22, 0.16))
					_fit(img, entry(), 4)
				"lair":
					img = _card(Color(0.30, 0.22, 0.16))
					_fit(img, frame(TROLL), 4)
				"sluice":
					img = _card(Color(0.22, 0.30, 0.38))
					_fit(img, sluice(1), 4)
	if img == null:
		img = _card(Color(0.3, 0.3, 0.3))
	var tx := ImageTexture.create_from_image(img)
	_cache[key] = tx
	return tx

static func slot_color(slot: int) -> Color:
	match slot:
		1: return Color(1.0, 0.35, 0.3)
		2: return Color(1.0, 0.85, 0.3)
		3: return Color(0.8, 0.5, 1.0)
		9: return Color(0.45, 0.9, 0.4)
	return Color(0.35, 0.6, 1.0)
