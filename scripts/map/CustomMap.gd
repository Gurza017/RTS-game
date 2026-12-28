extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## СВОЯ КАРТА: ДАННЫЕ, ФАЙЛ И ЖИВАЯ СЕТКА ПАРТИИ (ТЗ 08.12.2026, редактор карт)
## ═════════════════════════════════════════════════════════════════════════════
## Ручка perf_config.map_editor. Карта — словарь: размеры, пять слоёв клеток
## (клетка CELL = 2 м — та же, что сетка навигации ядра) и список объектов.
##
## ── СЛОИ (PackedByteArray, cols × rows, клетка [r * cols + c]) ──────────────
##   water  — 0 суша, 1 глубокая вода (непроходима), 2 брод (мель, ходят)
##   ground — вид земли: 0 трава, 1 песок, 2 выжженная, 3 тёмная трава, 4 камень
##   block  — 1 непроходимая скала (поднята на BLOCK_RISE, в маске скал ядра)
##   zone   — номер поймы 1..ZONE_MAX (0 — нет): низина, которую заливает и
##            осушает шлюз/паводок; залитая — глубокая вода, сухая — ходят
##   elev   — подъём земли, шаг ELEV_Q метра, 128 = ноль (холмы, горы, ямы);
##            склон круче Main.CLIFF_SLOPE ядро само считает скалой
## ── ОБЪЕКТЫ: {"t": тип, "x", "z", …} ────────────────────────────────────────
##   tree  k 1-4 (вид), s масштаб, f 0 обычное / 1 лес-стена / 2 декор
##   bush  k 1-4, s      deco  k 1-18 (грибы 1-3, камушки 4-6, кустики 7-9,
##                              трава 10-11, тыквы 12-13, кости 14-15,
##                              указатели 16-17, пугало 18)
##   ore   res "gold"/"stone" — куча (жила/каменоломня)
##   mine  own −1 ничей / 2 орда, guard — охрана орды
##   start slot 0-3 — точка базы слота лобби
##   bld   id, slot 0-3 или SLOT_HORDE     squad unit, slot, n, vet
##   camp  — лагерь орды (главная хата + хижины), entry — точка входа волн,
##   lair  — логово тролля, sluice zone 1..4 — шлюз поймы
##
## Файл — JSON (user://maps/<имя>.ttsmap), слои — base64 от ZSTD. В слепок
## партии (meta.custom_map) и по сети карта едет этим же словарём целиком.
##
## Глубина и подъём читаются БИЛИНЕЙНО ПО ЦЕНТРАМ клеток; те же формулы — в
## ядре (ArmyCore.CmDepth / CmElev). Правка одной обязана ехать в другую.

const FORMAT := 1
const CELL := 2.0
const DIR := "user://maps/"
const EXT := ".ttsmap"

const W_LAND := 0
const W_DEEP := 1
const W_FORD := 2

const G_GRASS := 0
const G_SAND := 1
const G_SCORCH := 2
const G_DARK := 3
const G_STONE := 4

const ZONE_MAX := 4
const SLOT_HORDE := 9
const ELEV_Q := 0.25
## Те же числа, что Main.RIVER_DEPTH / FORD_DEPTH (Main грузит этот файл —
## обратной ссылки быть не может); сверяет стенд qa_map_editor A
const RIVER_DEPTH := 1.5
const FORD_DEPTH := 0.14
## Дно поймы: глубже зеркала воды (0.3), мельче русла
const ZONE_BED := 0.7
## Подъём непроходимой скалы над землёй, м
const BLOCK_RISE := 2.6
const HALF_MIN := Vector2(90.0, 50.0)
const HALF_MAX := Vector2(360.0, 202.5)

## Карта, выбранная в меню/лобби/редакторе для СЛЕДУЮЩЕЙ партии ({} — генератор)
static var selected: Dictionary = {}
## Партию запустил «Тест» редактора: выход в меню возвращает в редактор
static var test_from_editor: bool = false

## ── ЖИВАЯ СЕТКА ТЕКУЩЕЙ ПАРТИИ ──────────────────────────────────────────────
static var on: bool = false
static var data: Dictionary = {}
static var cols: int = 0
static var rows: int = 0
static var ox: float = 0.0
static var oz: float = 0.0
static var water: PackedByteArray = PackedByteArray()
static var ground: PackedByteArray = PackedByteArray()
static var block: PackedByteArray = PackedByteArray()
static var zone: PackedByteArray = PackedByteArray()
static var elev: PackedFloat32Array = PackedFloat32Array()      # метры, со скалами
static var bed_ford: PackedFloat32Array = PackedFloat32Array()
static var bed_sunk: PackedFloat32Array = PackedFloat32Array()
## Мягкий вес воды клетки 0..1 (ТЗ 15.12.2026, п. 3): признак «дно просело»
## (bed_sunk > 0), размытый дважды ядром [1 2 1]² (σ ≈ клетка). Урез по нему
## идёт кривой, а не лесенкой клеток 2 м; ядро армии получает тот же массив
## (ArmyCore.SetCustomSoft), высота земли у них одна
static var bed_soft: PackedFloat32Array = PackedFloat32Array()
static var wet: PackedByteArray = PackedByteArray()
static var zone_flooded: Array = [false, false, false, false, false]
static var has_water: bool = false

# ═════════════════════════════════════════════════════════════════════════════
# СОЗДАНИЕ И ПРОВЕРКА
# ═════════════════════════════════════════════════════════════════════════════
## Имя своей карты, выбранной в меню ("" — карта генератора). Один выбор на
## «Сражение» и «Мультиплеер»; живёт до выхода из игры
static var menu_pick: String = "Main" if _OptCM.main_map_default else ""
## Рабочая карта редактора на время «Теста» (возврат из партии в редактор)
static var editor_map: Dictionary = {}
static var editor_name: String = ""

static func new_map(half_x: float, half_z: float, map_name: String = "Новая карта") -> Dictionary:
	half_x = clampf(half_x, HALF_MIN.x, HALF_MAX.x)
	half_z = clampf(half_z, HALF_MIN.y, HALF_MAX.y)
	var c: int = int(ceil(2.0 * half_x / CELL))
	var r: int = int(ceil(2.0 * half_z / CELL))
	var n: int = c * r
	var m: Dictionary = {"format": FORMAT, "name": map_name, "half_x": half_x, "half_z": half_z,
		"cols": c, "rows": r, "objects": [], "zones": []}
	for k in ["water", "ground", "block", "zone"]:
		var b := PackedByteArray()
		b.resize(n)
		m[k] = b
	var e := PackedByteArray()
	e.resize(n)
	e.fill(128)
	m["elev"] = e
	for i in range(ZONE_MAX):
		(m["zones"] as Array).append({"flooded": false, "auto_min": 0.0})
	return m

## Годна ли карта к запуску: размеры и длины слоёв сходятся
static func valid(m: Dictionary) -> bool:
	if m.is_empty() or int(m.get("format", 0)) != FORMAT:
		return false
	var c: int = int(m.get("cols", 0))
	var r: int = int(m.get("rows", 0))
	if c <= 0 or r <= 0 or float(m.get("half_x", 0.0)) < 10.0 or float(m.get("half_z", 0.0)) < 10.0:
		return false
	for k in ["water", "ground", "block", "zone", "elev"]:
		var v: Variant = m.get(k)
		if not (v is PackedByteArray) or (v as PackedByteArray).size() != c * r:
			return false
	return m.get("objects") is Array

## ── ЧИСТКА ЧУЖИХ ДАННЫХ (аудит 09.12.2026, ручка map_sanitize) ──────────────
## Карта приходит из файла игрока, из сейва и по сети — ей нельзя верить.
## Здесь одно место, где кривое либо чинится (значение клетки вне своего ряда,
## объект без точки, пойма без записи), либо карта отклоняется целиком
## (размеры не сходятся, слои не той длины). После чистки остальной код вправе
## читать o["x"], zone_flooded[z] и пр. без проверок.
const CELLS_MAX := 80000
const OBJECTS_MAX := 60000
const OBJ_TYPES := ["tree", "bush", "deco", "ore", "mine", "start", "bld", "squad", "camp", "entry", "lair", "sluice", "prop", "citadel"]
## Сколько значений поправлено/выброшено последней чисткой (стендам и логу)
static var sanitize_fixes: int = 0

static func _num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))

static func sanitize(m: Dictionary) -> bool:
	sanitize_fixes = 0
	for k in ["format", "cols", "rows", "half_x", "half_z"]:
		if not _num(m.get(k)):
			return false
	var c: int = int(m["cols"])
	var r: int = int(m["rows"])
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	if c <= 0 or r <= 0 or c * r > CELLS_MAX:
		return false
	if hx < 10.0 or hz < 10.0 or hx > HALF_MAX.x + 0.5 or hz > HALF_MAX.y + 0.5:
		return false
	# Сетка обязана покрывать поле: иначе клетки и мир разъезжаются
	if absi(c - int(ceil(2.0 * hx / CELL))) > 1 or absi(r - int(ceil(2.0 * hz / CELL))) > 1:
		return false
	m["format"] = int(m["format"])
	m["cols"] = c
	m["rows"] = r
	if not (m.get("name") is String):
		m["name"] = "map"
	var n: int = c * r
	for k2 in ["water", "ground", "block", "zone", "elev"]:
		var lv: Variant = m.get(k2)
		if not (lv is PackedByteArray) or (lv as PackedByteArray).size() != n:
			return false
	# Значения клеток — в своём ряду (пойма 7 читала бы zone_flooded[7])
	var lim: Dictionary = {"water": W_FORD, "ground": G_STONE, "zone": ZONE_MAX}
	for lk in lim:
		var arr: PackedByteArray = m[lk]
		var hi: int = int(lim[lk])
		var bad: int = -1
		for i in range(n):
			if arr[i] > hi:
				bad = i
				break
		if bad >= 0:
			arr = arr.duplicate()
			for i2 in range(bad, n):
				if arr[i2] > hi:
					arr[i2] = 0
					sanitize_fixes += 1
			m[lk] = arr
	# Объекты: словарь с известным типом и конечной точкой внутри поля
	var src: Variant = m.get("objects")
	if not (src is Array):
		return false
	var out: Array = []
	for o in (src as Array):
		if not (o is Dictionary) or out.size() >= OBJECTS_MAX:
			sanitize_fixes += 1
			continue
		var d: Dictionary = o
		if not (d.get("t") is String) or not OBJ_TYPES.has(d["t"]) or not _num(d.get("x")) or not _num(d.get("z")) \
				or absf(float(d["x"])) > hx or absf(float(d["z"])) > hz:
			sanitize_fixes += 1
			continue
		for ik in ["k", "f", "slot", "n", "vet", "zone", "own", "m", "r"]:
			if d.has(ik):
				if _num(d[ik]):
					d[ik] = int(d[ik])
				else:
					d.erase(ik)
					sanitize_fixes += 1
		for sk in ["res", "id", "unit"]:
			if d.has(sk) and not (d[sk] is String):
				d.erase(sk)
				sanitize_fixes += 1
		if d.has("s") and not _num(d["s"]):
			d.erase("s")
			sanitize_fixes += 1
		if d.has("guard") and typeof(d["guard"]) != TYPE_BOOL:
			d.erase("guard")
			sanitize_fixes += 1
		if String(d["t"]) == "start" and (not d.has("slot") or int(d["slot"]) < 0 or int(d["slot"]) > 3):
			sanitize_fixes += 1
			continue
		out.append(d)
	if out.size() != (src as Array).size():
		m["objects"] = out
	# Поймы: ровно ZONE_MAX записей-словарей
	var zs: Variant = m.get("zones")
	var zout: Array = []
	for zi in range(ZONE_MAX):
		var e: Variant = (zs as Array)[zi] if zs is Array and zi < (zs as Array).size() else null
		var zd: Dictionary = e if e is Dictionary else {}
		var fl: Variant = zd.get("flooded")
		zd["flooded"] = typeof(fl) == TYPE_BOOL and bool(fl)
		zd["auto_min"] = clampf(float(zd["auto_min"]), 0.0, 600.0) if _num(zd.get("auto_min")) else 0.0
		if zd.has("moving_to") and typeof(zd["moving_to"]) != TYPE_BOOL:
			zd.erase("moving_to")
		if zd.has("auto_left") and not _num(zd["auto_left"]):
			zd.erase("auto_left")
		zout.append(zd)
	m["zones"] = zout
	return true

## ── ОТВЕСНАЯ СТЕНА В ТОЧКЕ СЫРОЙ КАРТЫ (ТЗ 17.12.2026, editor_no_cliff_objects) ─
## Крутизна земли по четырём центрам клеток вокруг точки (та же билинейная
## высота, что elev_at) выше порога обрыва Main.CLIFF_SLOPE: на картинке это
## тайл стены. Плоская верхушка и уступ — не стена. Работает по словарю карты
## (редактор, генератор, чистка при загрузке) — живая сетка не нужна
const CLIFF_SLOPE := 0.45

static func _raw_h(e: PackedByteArray, b: PackedByteArray, i: int) -> float:
	return float(int(e[i]) - 128) * ELEV_Q + (BLOCK_RISE if b[i] != 0 else 0.0)

static func slope_at(m: Dictionary, x: float, z: float) -> float:
	var c: int = int(m["cols"])
	var r: int = int(m["rows"])
	var e: PackedByteArray = m["elev"]
	var b: PackedByteArray = m["block"]
	var fx: float = (x + float(m["half_x"])) / CELL - 0.5
	var fz: float = (z + float(m["half_z"])) / CELL - 0.5
	var c0: int = int(floor(fx))
	var r0: int = int(floor(fz))
	var tx: float = fx - float(c0)
	var tz: float = fz - float(r0)
	var c1: int = clampi(c0 + 1, 0, c - 1)
	var r1: int = clampi(r0 + 1, 0, r - 1)
	c0 = clampi(c0, 0, c - 1)
	r0 = clampi(r0, 0, r - 1)
	var h00: float = _raw_h(e, b, r0 * c + c0)
	var h10: float = _raw_h(e, b, r0 * c + c1)
	var h01: float = _raw_h(e, b, r1 * c + c0)
	var h11: float = _raw_h(e, b, r1 * c + c1)
	var gx: float = ((h10 - h00) * (1.0 - tz) + (h11 - h01) * tz) / CELL
	var gz: float = ((h01 - h00) * (1.0 - tx) + (h11 - h10) * tx) / CELL
	return sqrt(gx * gx + gz * gz)

static func steep_at(m: Dictionary, x: float, z: float) -> bool:
	return slope_at(m, x, z) > CLIFF_SLOPE

## ── ГАБАРИТ ОБЪЕКТА КАРТЫ (ТЗ 17.12.2026, editor_footprint_check) ───────────
## Прямоугольник смещений от точки объекта (x → x, y → z), м: всё, что партия
## поставит вокруг точки (хижины лагеря серпом к −Z, колья и стража пня,
## куски жилы). Один на редактор (призрак, запрет), генератор и чистку при
## загрузке. main_camp — первый лагерь карты (главная хата + серп хижин)
const _UCfgCM := preload("res://scripts/unit_stats_config.gd")
const FOOT_EDGE_PAD := 1.0
const NATURE := ["tree", "bush", "deco", "prop"]
## Объекты, которые не встают друг на друга (природа — не помеха и не занята)
const SOLID := ["start", "bld", "camp", "lair", "mine", "ore", "sluice", "squad", "citadel"]

static func foot_rect(o: Dictionary, main_camp: bool = false) -> Rect2:
	var r: float = 0.0
	match String(o.get("t", "")):
		"tree": r = 0.5
		"bush": r = 0.4
		"deco": r = 0.3
		"ore": r = 3.5
		"mine": r = 3.5
		"citadel": r = 5.0
		"prop": r = 0.4
		"start": r = 7.0
		"sluice": r = 2.0
		"squad": r = 2.5
		"lair": r = 11.5
		"camp":
			if main_camp:
				return Rect2(-23.0, -23.0, 46.0, 30.0)
			r = 9.0
		"bld":
			var sz: Vector3 = _UCfgCM.building_size(String(o.get("id", "")), Vector3(4.0, 3.0, 4.0))
			r = maxf(sz.x, sz.z) * 0.5 + 0.5
	return Rect2(-r, -r, 2.0 * r, 2.0 * r)

## Первый лагерь карты — главный (CustomWorld.camp_point)
static func _is_main_camp(m: Dictionary, o: Dictionary) -> bool:
	for q in m.get("objects", []):
		if String((q as Dictionary).get("t", "")) == "camp":
			return is_same(q, o)
	return true

## Можно ли поставить объект o: 0 — да, 1 — габарит выходит за кромку карты,
## 2 — наползает на другой объект (skip — сам объект при проверке уже стоящего)
## pool — готовый список помех (россыпь кисти проверяет сотни точек подряд:
## nature_blockers один раз на мазок вместо обхода всех объектов на точку)
static func nature_blockers(m: Dictionary) -> Array:
	var out: Array = []
	for q in m.get("objects", []):
		var qt: String = String((q as Dictionary).get("t", ""))
		if qt == "bld" or qt == "mine" or qt == "ore" or qt == "sluice":
			out.append(q)
	return out

static func foot_state(m: Dictionary, o: Dictionary, skip: Variant = null, pool: Variant = null) -> int:
	var t: String = String(o.get("t", ""))
	if t == "entry":
		return 0
	var hx: float = float(m["half_x"]) - FOOT_EDGE_PAD
	var hz: float = float(m["half_z"]) - FOOT_EDGE_PAD
	var x: float = float(o["x"])
	var z: float = float(o["z"])
	var main_c: bool = t == "camp" and (objects_of(m, "camp").is_empty() or (skip != null and _is_main_camp(m, skip)))
	var fr: Rect2 = foot_rect(o, main_c)
	if x + fr.position.x < -hx or x + fr.end.x > hx or z + fr.position.y < -hz or z + fr.end.y > hz:
		return 1
	var mine := Rect2(x + fr.position.x, z + fr.position.y, fr.size.x, fr.size.y)
	var nature: bool = NATURE.has(t)
	var seen_camp := false
	var others: Array = pool if pool is Array else m.get("objects", [])
	for q in others:
		var d: Dictionary = q
		var qt: String = String(d.get("t", ""))
		var q_main: bool = false
		if qt == "camp":
			q_main = not seen_camp
			seen_camp = true
		if not SOLID.has(qt) or (skip != null and is_same(q, skip)):
			continue
		# Старт слота заменяет прежний старт того же слота — он не помеха
		if t == "start" and qt == "start" and int(d.get("slot", -1)) == int(o.get("slot", -2)):
			continue
		var qr: Rect2 = foot_rect(d, q_main)
		if nature:
			# Природа не растёт в постройках и жилах; лагерь, пень и старт её
			# не гонят (партия сама расчищает площадку)
			if qt != "bld" and qt != "mine" and qt != "ore" and qt != "sluice":
				continue
		if mine.intersects(Rect2(float(d["x"]) + qr.position.x, float(d["z"]) + qr.position.y, qr.size.x, qr.size.y)):
			return 2
	return 0

## ── ЧИСТКА РАЗМЕЩЕНИЯ ПРИ ЗАГРУЗКЕ КАРТЫ (ТЗ 17.12.2026) ────────────────────
## Старые карты лечатся здесь: природа и жилы на отвесной стене не создаются
## (editor_no_cliff_objects; жила/рудник сперва ищет ровное место рядом),
## объект, чей габарит вылезает за кромку, сдвигается внутрь, а если карта
## меньше габарита — отбрасывается (map_bounds_strict: «вне карты — не
## существует»). Исходный список не правится: ответ — новый массив (карта
## редактора и CustomMap.selected делят объекты с партией).
## move_solid = false — загрузка сейва: постройки уже стоят, точки лагерей и
## пней не двигаем (их читают штаб орды и поле дорог)
static var fit_dropped: int = 0
static var fit_moved: int = 0
static var fit_cliff: int = 0

static func fit_objects(m: Dictionary, move_solid: bool = true) -> Array:
	fit_dropped = 0
	fit_moved = 0
	fit_cliff = 0
	var src: Array = m.get("objects", [])
	if not _OptCM.editor_no_cliff_objects and not _OptCM.map_bounds_strict:
		return src
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	var out: Array = []
	var seen_camp := false
	for q in src:
		var d: Dictionary = q
		var t: String = String(d.get("t", ""))
		var x: float = float(d["x"])
		var z: float = float(d["z"])
		var main_c: bool = t == "camp" and not seen_camp
		if t == "camp":
			seen_camp = true
		if NATURE.has(t):
			# Предмет крепости автор ставит где хочет (стена на кромке яруса)
			if t != "prop" and _OptCM.editor_no_cliff_objects and steep_at(m, x, z):
				fit_cliff += 1
				continue
			if _OptCM.map_bounds_strict and (absf(x) > hx - FOOT_EDGE_PAD or absf(z) > hz - FOOT_EDGE_PAD):
				fit_dropped += 1
				continue
			# Ёлка посреди реки из старой карты в партию не едет (editor_rules)
			if _OptCM.editor_rules and t != "prop":
				var wi: int = cell_index(m, x, z)
				if wi >= 0 and (m["water"] as PackedByteArray)[wi] == W_DEEP:
					fit_dropped += 1
					continue
			out.append(d)
			continue
		var nx: float = x
		var nz: float = z
		if _OptCM.map_bounds_strict and move_solid:
			if t == "entry":
				nx = clampf(x, -hx + 2.0, hx - 2.0)
				nz = clampf(z, -hz + 2.0, hz - 2.0)
			else:
				var fr: Rect2 = foot_rect(d, main_c)
				var lo_x: float = -hx + FOOT_EDGE_PAD - fr.position.x
				var hi_x: float = hx - FOOT_EDGE_PAD - fr.end.x
				var lo_z: float = -hz + FOOT_EDGE_PAD - fr.position.y
				var hi_z: float = hz - FOOT_EDGE_PAD - fr.end.y
				if lo_x > hi_x or lo_z > hi_z:
					fit_dropped += 1
					continue
				nx = clampf(x, lo_x, hi_x)
				nz = clampf(z, lo_z, hi_z)
		if _OptCM.editor_no_cliff_objects and (t == "ore" or t == "mine") and move_solid and steep_at(m, nx, nz):
			var flat: Vector2 = _flat_near(m, nx, nz, 12.0)
			if not flat.is_finite():
				fit_cliff += 1
				continue
			nx = flat.x
			nz = flat.y
		if nx != x or nz != z:
			d = d.duplicate()
			d["x"] = nx
			d["z"] = nz
			fit_moved += 1
		out.append(d)
	if fit_dropped + fit_moved + fit_cliff > 0:
		print("[КАРТА] чистка размещения: на стене скалы снято %d, за кромкой снято %d, сдвинуто внутрь %d" % [fit_cliff, fit_dropped, fit_moved])
	return out

## Ближайшая к точке не отвесная сухая клетка в радиусе r_max (кольцами по 2 м)
static func _flat_near(m: Dictionary, x: float, z: float, r_max: float) -> Vector2:
	var hx: float = float(m["half_x"]) - 4.5
	var hz: float = float(m["half_z"]) - 4.5
	var c: int = int(m["cols"])
	var w: PackedByteArray = m["water"]
	var k: float = CELL
	while k <= r_max:
		var n: int = int(ceil(TAU * k / CELL))
		for i in range(n):
			var a: float = TAU * float(i) / float(n)
			var px: float = x + cos(a) * k
			var pz: float = z + sin(a) * k
			if absf(px) > hx or absf(pz) > hz or steep_at(m, px, pz):
				continue
			var ci: int = int(floor((pz + float(m["half_z"])) / CELL)) * c + int(floor((px + float(m["half_x"])) / CELL))
			if ci >= 0 and ci < w.size() and w[ci] == W_DEEP:
				continue
			return Vector2(px, pz)
		k += CELL
	return Vector2.INF

## ── МИКРО-СДВИГ ДЕРЕВА (ТЗ 17.12.2026, editor_tree_jitter) ──────────────────
## Детерминированный от координаты сдвиг до ±frac шага: дерево, поставленное в
## центр клетки, уходит с решётки («солдатские ряды»). Сдвиг меньше половины
## клетки навигации — маска леса (клетка 2 м) остаётся клеткой дерева
static func tree_jitter(x: float, z: float, frac: float = 0.42) -> Vector2:
	var h: int = hash(Vector2i(roundi(x * 10.0), roundi(z * 10.0)))
	var jx: float = (float(h & 0xFFFF) / 65535.0 - 0.5) * 2.0 * frac
	var jz: float = (float((h >> 16) & 0xFFFF) / 65535.0 - 0.5) * 2.0 * frac
	return Vector2(jx, jz)

## Масштаб дерева от той же координаты: ×0.88…1.14 (ряд одинаковых ёлок — тоже «строй»)
static func tree_scale_jitter(x: float, z: float) -> float:
	var h: int = hash(Vector2i(roundi(x * 10.0) + 7919, roundi(z * 10.0) - 104729))
	return 0.88 + 0.26 * float(h & 0xFFFF) / 65535.0

## ── ПРАВИЛА РАЗМЕЩЕНИЯ (ТЗ 22.12.2026, ручка perf_config.editor_rules) ──────
## Одно место на редактор (призрак, запрет, «Проверить», «Починить») и стенды.
## Пусто — можно; иначе причина. Загрузка партии по ним ничего не снимает, кроме
## природы в глубокой воде (fit_objects)
const WATER_ELEV_MAX := 1.5          # выше этого подъёма (м) реку не рисуют
const IN_WATER_OK := ["rock_a", "rock_b", "rock_c", "rock_d", "rock_big", "stones"]

static func cell_index(m: Dictionary, x: float, z: float) -> int:
	var c: int = int(floor((x + float(m["half_x"])) / CELL))
	var r: int = int(floor((z + float(m["half_z"])) / CELL))
	if c < 0 or r < 0 or c >= int(m["cols"]) or r >= int(m["rows"]):
		return -1
	return r * int(m["cols"]) + c

static func rule_why(m: Dictionary, o: Dictionary) -> String:
	var t: String = String(o.get("t", ""))
	if t == "entry":
		return ""
	var i: int = cell_index(m, float(o["x"]), float(o["z"]))
	if i < 0:
		return "за краем карты"
	var w: int = (m["water"] as PackedByteArray)[i]
	var nature: bool = t == "tree" or t == "bush" or t == "deco"
	if w != W_LAND and not (t == "prop" and IN_WATER_OK.has(String(o.get("id", "")))):
		return "в воде" if w == W_DEEP else "на броде"
	if (m["block"] as PackedByteArray)[i] != 0 and t != "prop":
		return "на скале"
	if (t == "tree" or t == "bush") and (m["ground"] as PackedByteArray)[i] == G_STONE:
		return "на камне не растёт"
	if nature and (m["zone"] as PackedByteArray)[i] != 0 and t == "tree":
		return "в пойме (зальёт)"
	return ""

## Клетку под воду: выше WATER_ELEV_MAX — вершина, река туда не течёт
static func water_cell_ok(m: Dictionary, i: int) -> bool:
	return float(int((m["elev"] as PackedByteArray)[i]) - 128) * ELEV_Q <= WATER_ELEV_MAX

## Нарушения карты: {"причина": сколько}, и сами объекты; воду на вершине — клетками
static func rule_report(m: Dictionary) -> Dictionary:
	var why: Dictionary = {}
	var bad: Array = []
	for o in m.get("objects", []):
		var s: String = rule_why(m, o)
		if s != "":
			var k: String = ("Природа " if NATURE.has(String((o as Dictionary)["t"])) else "Объект ") + s
			why[k] = int(why.get(k, 0)) + 1
			bad.append(o)
	var peak := 0
	var w: PackedByteArray = m["water"]
	for i in range(w.size()):
		if w[i] != W_LAND and not water_cell_ok(m, i):
			peak += 1
	return {"why": why, "bad": bad, "peak": peak}

## Починить: природа и предметы с нарушением снимаются, вода с вершин убирается,
## постройки, старты и лагеря не трогаются (их двигает автор). Сколько снято
static func rule_fix(m: Dictionary) -> int:
	var n := 0
	var w: PackedByteArray = m["water"]
	for i in range(w.size()):
		if w[i] != W_LAND and not water_cell_ok(m, i):
			w[i] = W_LAND
			n += 1
	m["water"] = w
	var out: Array = []
	for o in m.get("objects", []):
		if NATURE.has(String((o as Dictionary)["t"])) and rule_why(m, o) != "":
			n += 1
		else:
			out.append(o)
	m["objects"] = out
	return n

static func zones_of(m: Dictionary) -> Array:
	var zv: Variant = m.get("zones")
	var z: Array = zv if zv is Array else []
	while z.size() < ZONE_MAX:
		z.append({"flooded": false, "auto_min": 0.0})
	m["zones"] = z
	return z

## Объекты типа t (копии не делаются)
static func objects_of(m: Dictionary, t: String) -> Array:
	var out: Array = []
	for o in m.get("objects", []):
		if String((o as Dictionary).get("t", "")) == t:
			out.append(o)
	return out

static func start_of(m: Dictionary, slot: int) -> Vector3:
	for o in objects_of(m, "start"):
		if int((o as Dictionary).get("slot", -1)) == slot:
			return Vector3(float(o["x"]), 0.0, float(o["z"]))
	return Vector3.INF

# ═════════════════════════════════════════════════════════════════════════════
# ФАЙЛ
# ═════════════════════════════════════════════════════════════════════════════
static func _pack(b: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(b.compress(FileAccess.COMPRESSION_ZSTD))

static func _unpack(s: String, n: int) -> PackedByteArray:
	var raw: PackedByteArray = Marshalls.base64_to_raw(s)
	if raw.is_empty() or n <= 0:
		return PackedByteArray()
	return raw.decompress(n, FileAccess.COMPRESSION_ZSTD)

static func to_json(m: Dictionary) -> String:
	var d: Dictionary = {}
	for k in m:
		if m[k] is PackedByteArray:
			d[k] = _pack(m[k])
		else:
			d[k] = m[k]
	return JSON.stringify(d)

static func from_json(txt: String) -> Dictionary:
	var v: Variant = JSON.parse_string(txt)
	if not (v is Dictionary):
		return {}
	var d: Dictionary = v
	if _OptCM.map_sanitize:
		# Размеры — до распаковки слоёв: «cols»: 1e9 заказал бы гигабайты памяти
		if not _num(d.get("cols")) or not _num(d.get("rows")):
			return {}
		var n0: int = int(d["cols"]) * int(d["rows"])
		if int(d["cols"]) <= 0 or int(d["rows"]) <= 0 or n0 > CELLS_MAX:
			return {}
		for k0 in ["water", "ground", "block", "zone", "elev"]:
			if d.get(k0) is String:
				d[k0] = _unpack(String(d[k0]), n0)
		return d if sanitize(d) and valid(d) else {}
	var n: int = int(d.get("cols", 0)) * int(d.get("rows", 0))
	for k in ["water", "ground", "block", "zone", "elev"]:
		if d.get(k) is String:
			d[k] = _unpack(String(d[k]), n)
	# JSON отдаёт числа дробными — целые поля объектов возвращаются в int
	d["format"] = int(d.get("format", 0))
	d["cols"] = int(d.get("cols", 0))
	d["rows"] = int(d.get("rows", 0))
	for o in d.get("objects", []):
		var od: Dictionary = o
		for ik in ["k", "f", "slot", "n", "vet", "zone", "own"]:
			if od.has(ik):
				od[ik] = int(od[ik])
	return d if valid(d) else {}

static func path_of(map_name: String) -> String:
	return DIR + safe_name(map_name) + EXT

static func safe_name(s: String) -> String:
	var out := ""
	for ch in s.strip_edges():
		out += "_" if ch in "\\/:*?\"<>|." else ch
	return out if out != "" else "map"

static func save_file(m: Dictionary, map_name: String) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	m["name"] = map_name
	if _OptCM.map_sanitize:
		# Запись через временный файл: обрыв записи (диск полон, игра закрыта)
		# не оставляет на месте прежней карты обрубок
		var dst: String = path_of(map_name)
		var tmp: String = dst + ".tmp"
		var txt: String = to_json(m)
		var tf := FileAccess.open(tmp, FileAccess.WRITE)
		if tf == null:
			return false
		tf.store_string(txt)
		tf.close()
		if FileAccess.get_file_as_string(tmp).length() != txt.length():
			DirAccess.remove_absolute(tmp)
			return false
		if FileAccess.file_exists(dst):
			DirAccess.remove_absolute(dst)
		return DirAccess.rename_absolute(tmp, dst) == OK
	var f := FileAccess.open(path_of(map_name), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(to_json(m))
	f.close()
	return true

static func load_file(map_name: String) -> Dictionary:
	var p: String = path_of(map_name)
	if not FileAccess.file_exists(p):
		# Встроенная карта игры (res://maps) — если у игрока нет своей с тем же именем
		p = BUILTIN_DIR + map_name + EXT
		if not _OptCM.builtin_maps or not BUILTIN.has(map_name) or not FileAccess.file_exists(p):
			return {}
	return from_json(FileAccess.get_file_as_string(p))

## ── ВСТРОЕННЫЕ КАРТЫ (ТЗ 08.12.2026 вечер) ── лежат в res://maps и едут в раздачу
## (export_presets: include_filter *.ttsmap). Список — таблицей, без перебора
## каталога (правило 8: в экспорте имена другие). Имя → подпись в списках меню
const _OptCM := preload("res://scripts/perf_config.gd")
const BUILTIN_DIR := "res://maps/"
const BUILTIN := {"Main": "Main (основная)",
	"Main 2": "Main 2 — Горная крепость",
	"Main 3": "Main 3 — Гиблый лес (кооп, 2 игрока)",
	"Main 4": "Main 4 — Развалины (кооп, 2 игрока)",
	"coop_bastion": "Оплот у ручья (кооп, 2 игрока)",
	"sluice_valley": "Шлюзовая долина (переправы)",
	"gold_hill": "Золотой холм (2-4 стороны)"}

## Подпись карты в списках меню
static func title_of(map_name: String) -> String:
	return String(BUILTIN.get(map_name, map_name))

## Режим, под который карта сделана: "coop" — два союзника против орды; "" — любой.
## Читает только заголовок встроенных (таблица), у своих — поле mode файла
static func mode_of(map_name: String) -> String:
	if map_name in ["coop_bastion", "Main 3", "Main 4"]:
		return "coop"
	return ""

## Имена сохранённых карт (каталог пользователя — не ассеты, перебор законен)
static func list_maps() -> Array:
	var out: Array = []
	var d := DirAccess.open(DIR)
	if d != null:
		for fn in d.get_files():
			if String(fn).ends_with(EXT):
				out.append(String(fn).trim_suffix(EXT))
	out.sort()
	# Встроенные — первыми; своя с тем же именем их перекрывает (одна строка)
	var head: Array = []
	for nm in BUILTIN:
		if not _OptCM.builtin_maps:
			break
		if FileAccess.file_exists(BUILTIN_DIR + String(nm) + EXT) or out.has(nm):
			head.append(nm)
			out.erase(nm)
	return head + out

# ═════════════════════════════════════════════════════════════════════════════
# ЖИВАЯ СЕТКА
# ═════════════════════════════════════════════════════════════════════════════
## Развернуть карту в сетку партии. Пустая/негодная карта — генератор (on=false)
static func activate(m: Dictionary) -> bool:
	on = false
	data = {}
	if m.is_empty():
		return false
	# Карта из сейва и из сетевого приветствия файл не проходила — чистится здесь
	if _OptCM.map_sanitize and not sanitize(m):
		push_warning("Своя карта не прошла проверку — партия на карте генератора")
		return false
	if not valid(m):
		return false
	# Копия верхнего уровня и пойм: партия пишет состояние пойм в data, а
	# исходная карта (selected, редактор) остаётся как была
	data = m.duplicate()
	data["zones"] = zones_of(m).duplicate(true)
	# Чистка размещения (ТЗ 17.12.2026): стена скалы и кромка карты. Загрузка
	# сейва точки построек не двигает — они уже стоят
	# (автозагрузка — через дерево: файл обязан собираться и без неё)
	var tree_ml: SceneTree = Engine.get_main_loop() as SceneTree
	var gm_node: Node = tree_ml.root.get_node_or_null("GameManager") if tree_ml != null else null
	var pl: Variant = gm_node.get("pending_load") if gm_node != null else null
	data["objects"] = fit_objects(m, not (pl is Dictionary) or (pl as Dictionary).is_empty())
	cols = int(m["cols"])
	rows = int(m["rows"])
	ox = -float(m["half_x"])
	oz = -float(m["half_z"])
	water = m["water"]
	ground = m["ground"]
	block = m["block"]
	zone = m["zone"]
	var n: int = cols * rows
	var eq: PackedByteArray = m["elev"]
	elev.resize(n)
	bed_ford.resize(n)
	bed_sunk.resize(n)
	var zs: Array = zones_of(m)
	for i in range(1, ZONE_MAX + 1):
		zone_flooded[i] = bool((zs[i - 1] as Dictionary).get("flooded", false))
	has_water = false
	for i in range(n):
		elev[i] = float(int(eq[i]) - 128) * ELEV_Q + (BLOCK_RISE if block[i] != 0 else 0.0)
		var w: int = water[i]
		var z: int = zone[i]
		if z > 0:
			bed_ford[i] = FORD_DEPTH if w == W_FORD else 0.0
			bed_sunk[i] = ZONE_BED - bed_ford[i]
			has_water = true
		elif w == W_DEEP:
			bed_ford[i] = FORD_DEPTH
			bed_sunk[i] = RIVER_DEPTH - FORD_DEPTH
			has_water = true
		elif w == W_FORD:
			bed_ford[i] = FORD_DEPTH
			bed_sunk[i] = 0.0
		else:
			bed_ford[i] = 0.0
			bed_sunk[i] = 0.0
	_build_soft()
	refresh_wet()
	on = true
	return true

## Порог и ширина откоса по мягкому весу и размах шума уреза. Порог выше
## веса центра сухой клетки у кромки (≈0.31 + шум) — глубина непрерывна
const SOFT_EDGE := 0.45
const SOFT_RAMP := 0.30
const SOFT_NOISE := 0.10

static func _build_soft() -> void:
	var n: int = cols * rows
	var a := PackedFloat32Array()
	a.resize(n)
	for i in range(n):
		a[i] = 1.0 if bed_sunk[i] > 0.0 else 0.0
	var b := PackedFloat32Array()
	b.resize(n)
	for _pass in range(2):
		# по строкам
		for r in range(rows):
			var row: int = r * cols
			for c in range(cols):
				var l: float = a[row + maxi(c - 1, 0)]
				var rr: float = a[row + mini(c + 1, cols - 1)]
				b[row + c] = (l + 2.0 * a[row + c] + rr) * 0.25
		# по столбцам
		for r2 in range(rows):
			var up: int = maxi(r2 - 1, 0) * cols
			var dn: int = mini(r2 + 1, rows - 1) * cols
			var row2: int = r2 * cols
			for c2 in range(cols):
				a[row2 + c2] = (b[up + c2] + 2.0 * b[row2 + c2] + b[dn + c2]) * 0.25
	bed_soft = a

## Берег воды в точке (ТЗ 15.12.2026, п. 3): x — доля «это откос/дно воды»
## (шейдер земли гасит там тайл стены обрыва: откос поймы рисовался каменной
## стеной лесенкой клеток), y — полоса мокрого песка у уреза. По мягкому весу
## с тем же шумом, что и глубина, — песок идёт вдоль кривой уреза
static func bank_at(x: float, z: float) -> Vector2:
	if bed_soft.size() != cols * rows:
		return Vector2.ZERO
	var fx: float = (x - ox) / CELL - 0.5
	var fz: float = (z - oz) / CELL - 0.5
	var c0: int = int(floor(fx))
	var r0: int = int(floor(fz))
	var tx: float = fx - float(c0)
	var tz: float = fz - float(r0)
	var c1: int = clampi(c0 + 1, 0, cols - 1)
	var r1: int = clampi(r0 + 1, 0, rows - 1)
	c0 = clampi(c0, 0, cols - 1)
	r0 = clampi(r0, 0, rows - 1)
	var a: float = bed_soft[r0 * cols + c0]
	var b: float = bed_soft[r0 * cols + c1]
	var c: float = bed_soft[r1 * cols + c0]
	var d: float = bed_soft[r1 * cols + c1]
	var ws: float = (a + (b - a) * tx) * (1.0 - tz) + (c + (d - c) * tx) * tz
	if ws <= 0.0:
		return Vector2.ZERO
	var wn: float = ws + soft_noise(x, z)
	var sup: float = smoothstep(0.18, 0.40, wn)
	var sand: float = smoothstep(0.22, 0.42, wn) * (1.0 - smoothstep(0.62, 0.80, wn))
	return Vector2(sup, sand)

## Плавный шум уреза, ±SOFT_NOISE: берег гуляет, сетки клеток не повторяет.
## ТА ЖЕ формула — в ArmyCore.CmSoftNoise
static func soft_noise(x: float, z: float) -> float:
	return SOFT_NOISE * (0.62 * sin(x * 0.71 + z * 0.23) * sin(z * 0.63 - x * 0.29)
		+ 0.38 * sin(x * 1.37 - z * 1.71 + 1.3))

static func deactivate() -> void:
	on = false
	data = {}

## Признак воды клеток из слоя воды и состояния пойм
static func refresh_wet() -> void:
	var n: int = cols * rows
	wet.resize(n)
	for i in range(n):
		var z: int = zone[i]
		if z > 0:
			wet[i] = 1 if bool(zone_flooded[z]) else 0
		else:
			wet[i] = 1 if water[i] == W_DEEP else 0

static func cell_of(x: float, z: float) -> int:
	var c: int = int(floor((x - ox) / CELL))
	var r: int = int(floor((z - oz) / CELL))
	if c < 0 or r < 0 or c >= cols or r >= rows:
		return -1
	return r * cols + c

static func cell_centre(i: int) -> Vector3:
	return Vector3(ox + (float(i % cols) + 0.5) * CELL, 0.0, oz + (float(i / cols) + 0.5) * CELL)

static func wet_at(x: float, z: float) -> bool:
	var i: int = cell_of(x, z)
	return i >= 0 and wet[i] != 0

static func zone_at(x: float, z: float) -> int:
	var i: int = cell_of(x, z)
	return int(zone[i]) if i >= 0 else 0

static func ground_at(x: float, z: float) -> int:
	var i: int = cell_of(x, z)
	return int(ground[i]) if i >= 0 else 0

## Мель брода (по ней ходят): клетка брода вне залитой поймы
static func ford_at(x: float, z: float) -> bool:
	var i: int = cell_of(x, z)
	return i >= 0 and water[i] == W_FORD and wet[i] == 0

## Клетка, по которой нельзя ходить: вода или скала (крутой склон знает ядро)
static func solid_cell(i: int) -> bool:
	return wet[i] != 0 or block[i] != 0

static func _bil(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx: float = (x - ox) / CELL - 0.5
	var fz: float = (z - oz) / CELL - 0.5
	var c0: int = int(floor(fx))
	var r0: int = int(floor(fz))
	var tx: float = fx - float(c0)
	var tz: float = fz - float(r0)
	var c1: int = clampi(c0 + 1, 0, cols - 1)
	var r1: int = clampi(r0 + 1, 0, rows - 1)
	c0 = clampi(c0, 0, cols - 1)
	r0 = clampi(r0, 0, rows - 1)
	var a: float = arr[r0 * cols + c0]
	var b: float = arr[r0 * cols + c1]
	var c: float = arr[r1 * cols + c0]
	var d: float = arr[r1 * cols + c1]
	return (a + (b - a) * tx) * (1.0 - tz) + (c + (d - c) * tx) * tz

static func elev_at(x: float, z: float) -> float:
	return _bil(elev, x, z)

## Просадка дна (м): та же формула, что ArmyCore.CmDepth
static func depth_at(x: float, z: float) -> float:
	var fx: float = (x - ox) / CELL - 0.5
	var fz: float = (z - oz) / CELL - 0.5
	var c0: int = int(floor(fx))
	var r0: int = int(floor(fz))
	var tx: float = fx - float(c0)
	var tz: float = fz - float(r0)
	var c1: int = clampi(c0 + 1, 0, cols - 1)
	var r1: int = clampi(r0 + 1, 0, rows - 1)
	c0 = clampi(c0, 0, cols - 1)
	r0 = clampi(r0, 0, rows - 1)
	var ia: int = r0 * cols + c0
	var ib: int = r0 * cols + c1
	var ic: int = r1 * cols + c0
	var id: int = r1 * cols + c1
	var ford: float = (bed_ford[ia] + (bed_ford[ib] - bed_ford[ia]) * tx) * (1.0 - tz) \
		+ (bed_ford[ic] + (bed_ford[id] - bed_ford[ic]) * tx) * tz
	var sa: float = bed_sunk[ia]
	var sb: float = bed_sunk[ib]
	var sc: float = bed_sunk[ic]
	var sd: float = bed_sunk[id]
	if bed_soft.size() == cols * rows:
		var sm: float = maxf(maxf(sa, sb), maxf(sc, sd))
		if sm <= 0.0:
			return ford
		var ws: float = (bed_soft[ia] + (bed_soft[ib] - bed_soft[ia]) * tx) * (1.0 - tz) \
			+ (bed_soft[ic] + (bed_soft[id] - bed_soft[ic]) * tx) * tz
		return ford + sm * clampf((ws + soft_noise(x, z) - SOFT_EDGE) / SOFT_RAMP, 0.0, 1.0)
	var sunk: float = (sa + (sb - sa) * tx) * (1.0 - tz) + (sc + (sd - sc) * tx) * tz
	if sunk <= 0.0:
		return ford
	var wa: float = 1.0 if sa > 0.0 else 0.0
	var wb: float = 1.0 if sb > 0.0 else 0.0
	var wc: float = 1.0 if sc > 0.0 else 0.0
	var wd: float = 1.0 if sd > 0.0 else 0.0
	var w: float = (wa + (wb - wa) * tx) * (1.0 - tz) + (wc + (wd - wc) * tx) * tz
	return ford + sunk * clampf((w - 0.45) / 0.4, 0.0, 1.0)

## Ближайшая сухая проходимая клетка к точке (кольцами по сетке); INF — нет
static func nearest_dry(x: float, z: float, r_max: float = 60.0) -> Vector2:
	var c: int = clampi(int(floor((x - ox) / CELL)), 0, cols - 1)
	var r: int = clampi(int(floor((z - oz) / CELL)), 0, rows - 1)
	if not solid_cell(r * cols + c):
		return Vector2(x, z)
	var rm: int = int(ceil(r_max / CELL))
	for k in range(1, rm + 1):
		var best := Vector2.INF
		var bd := INF
		for dr in range(-k, k + 1):
			for dc in range(-k, k + 1):
				if maxi(absi(dr), absi(dc)) != k:
					continue
				var cc: int = c + dc
				var rr: int = r + dr
				if cc < 1 or rr < 1 or cc >= cols - 1 or rr >= rows - 1:
					continue
				if solid_cell(rr * cols + cc):
					continue
				var d: float = float(dr * dr + dc * dc)
				if d < bd:
					bd = d
					best = Vector2(ox + (float(cc) + 0.5) * CELL, oz + (float(rr) + 0.5) * CELL)
		if best.is_finite():
			return best
	return Vector2.INF

## Центры пятен брода (связные по 4 соседям клетки мели): [Vector3, …]
static func ford_centres() -> Array:
	var out: Array = []
	var n: int = cols * rows
	var seen := PackedByteArray()
	seen.resize(n)
	for i in range(n):
		if seen[i] != 0 or water[i] != W_FORD or wet[i] != 0:
			continue
		var stack: Array = [i]
		seen[i] = 1
		var sx := 0.0
		var sz := 0.0
		var cnt := 0
		while not stack.is_empty():
			var j: int = stack.pop_back()
			sx += float(j % cols)
			sz += float(j / cols)
			cnt += 1
			var jc: int = j % cols
			for nb in [j - 1 if jc > 0 else -1, j + 1 if jc < cols - 1 else -1, j - cols, j + cols]:
				var q: int = nb
				if q < 0 or q >= n or seen[q] != 0 or water[q] != W_FORD or wet[q] != 0:
					continue
				seen[q] = 1
				stack.append(q)
		if cnt >= 2:
			out.append(Vector3(ox + (sx / float(cnt) + 0.5) * CELL, 0.0, oz + (sz / float(cnt) + 0.5) * CELL))
	return out
