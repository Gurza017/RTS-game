extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## ТОЧКА РОЖДЕНИЯ ДИКИХ: ПРОХОДИМАЯ И ДОСТИЖИМАЯ (ТЗ 17.12.2026, lair_spawn_passable)
## ═════════════════════════════════════════════════════════════════════════════
## Партия на своей карте: тролли и гноллы пней рождались по кольцу вокруг пня
## без оглядки на землю — на вершинах скал, на плато без спуска и за кромкой
## карты (скриншоты 144504, 142101). Здесь один ответ для всех, кто рожает у
## пня (стража, стаи гноллов, туши, овцы, выход из пня):
##   ok(x, z)      — точка в полотне карты, проходима (GameManager.is_passable)
##                   и лежит в компоненте связности навигации, в которой стоит
##                   хотя бы одна ключевая точка карты (базы сторон, лагерь орды);
##   find(x, z, r) — сама точка или ближайшая годная в радиусе r (кольцами);
##                   Vector2.INF — годной нет: вызывающий НЕ рожает и пишет в лог.
## Зовётся при рождении (редко), не из кадра. Без сетки навигации (стенд снял
## границы мира) связность не проверяется — как и вся навигация.

const _Opt := preload("res://scripts/perf_config.gd")
const _CMap := preload("res://scripts/map/CustomMap.gd")

## Отступ точки рождения от кромки карты, м
const EDGE_PAD := 3.0
## Радиус поиска годной точки вокруг пня, м
const SEARCH_R := 34.0
const RING_STEP := 2.0

## Стендам и логу: сдвинуто рождений / отказов (годной точки в радиусе нет)
static var moved: int = 0
static var refused: int = 0

static var _keys: PackedInt32Array = PackedInt32Array()
static var _keys_frame: int = -1

## Компоненты связности ключевых точек карты (кэш на физкадр)
static func _key_comps() -> PackedInt32Array:
	var f: int = Engine.get_physics_frames()
	if f == _keys_frame:
		return _keys
	_keys_frame = f
	_keys = PackedInt32Array()
	var main = GameManager.main
	if main == null or not is_instance_valid(main) or GameManager.army == null:
		return _keys
	var pts: Array = [main.PLAYER_BASE_ANCHOR, main.ENEMY_BASE_ANCHOR]
	if _CMap.on:
		for o in _CMap.objects_of(_CMap.data, "start"):
			pts.append(Vector3(float(o["x"]), 0.0, float(o["z"])))
		var cs: Array = _CMap.objects_of(_CMap.data, "camp")
		if not cs.is_empty():
			pts.append(Vector3(float(cs[0]["x"]), 0.0, float(cs[0]["z"])))
	for p in pts:
		var v: Vector3 = p
		# База застроена: свободную клетку ищем в 5 клетках (10 м) от якоря
		var c: int = GameManager.army.nav_comp_at(v.x, v.z, 5)
		if c > 0 and not _keys.has(c):
			_keys.append(c)
	return _keys

static func ok(x: float, z: float) -> bool:
	if not GameManager.inside_map(x, z, EDGE_PAD):
		return false
	if not GameManager.is_passable(x, z):
		return false
	if not GameManager.nav_on():
		return true
	var keys: PackedInt32Array = _key_comps()
	if keys.is_empty():
		return true
	var c: int = GameManager.army.nav_comp_at(x, z, 0)
	return c > 0 and keys.has(c)

static func find(x: float, z: float, r_max: float = SEARCH_R) -> Vector2:
	if ok(x, z):
		return Vector2(x, z)
	var k: float = RING_STEP
	while k <= r_max:
		var n: int = maxi(8, int(ceil(TAU * k / RING_STEP)))
		for i in range(n):
			var a: float = TAU * float(i) / float(n)
			var px: float = x + cos(a) * k
			var pz: float = z + sin(a) * k
			if ok(px, pz):
				moved += 1
				return Vector2(px, pz)
		k += RING_STEP
	refused += 1
	return Vector2.INF

## ── ТОЧКА ОГНЯ СТРЕЛКА ПО ЦЕЛИ БЕЗ ДОРОГИ (ТЗ 17.12.2026) ──────────────────
## Цель стоит на плато без спуска: пешком к ней дороги нет, и стрелок под
## приказом игрока вставал «в тупике» в 30 м, не стреляя (стенд qa_tz1217m C2).
## Ответ — проходимая точка в ТОЙ ЖЕ компоненте связности, что стрелок, с
## которой цель в радиусе оружия (кольца от дальнего к ближнему; на кольце —
## ближайшая к стрелку). Vector3.INF — такой нет. Одна на отряд и цель (кэш
## 4 с, пока цель не ушла на 4 м): зовётся из тупика раз в NAV_RECHECK_SEC
static var _fire_cache: Dictionary = {}
static var fire_spots: int = 0      # стендам: сколько точек огня найдено

static func fire_spot(sid: int, tid: int, mp: Vector3, tp: Vector3, rng: float) -> Vector3:
	var now: int = Engine.get_physics_frames()
	if sid > 0:
		var cv: Variant = _fire_cache.get(sid)
		if cv != null and int(cv[0]) == tid and (cv[1] as Vector3).distance_squared_to(tp) < 16.0 \
				and now - int(cv[3]) < 240:
			return cv[2]
	var spot := Vector3.INF
	if GameManager.nav_on() and GameManager.army != null:
		var my: int = GameManager.army.nav_comp_at(mp.x, mp.z, 2)
		if my > 0:
			var base: float = atan2(mp.z - tp.z, mp.x - tp.x)
			for rr in [rng - 2.0, rng * 0.7, rng * 0.45]:
				var r: float = rr
				if r < 1.5:
					continue
				var bd: float = INF
				for i in range(16):
					var a: float = base + TAU * float(i) / 16.0
					var px: float = tp.x + cos(a) * r
					var pz: float = tp.z + sin(a) * r
					if not GameManager.inside_map(px, pz, EDGE_PAD) or not GameManager.is_passable(px, pz):
						continue
					if GameManager.army.nav_comp_at(px, pz, 0) != my:
						continue
					var d: float = (px - mp.x) * (px - mp.x) + (pz - mp.z) * (pz - mp.z)
					if d < bd:
						bd = d
						spot = Vector3(px, tp.y, pz)
				if spot.x != INF:
					break
	if spot.x != INF:
		fire_spots += 1
	if sid > 0:
		_fire_cache[sid] = [tid, tp, spot, now]
	return spot

## Точка рождения у пня: желаемая (want) или ближайшая годная; поиск идёт от
## желаемой, а при неудаче — от самого пня (пень целиком на плато: рожаем у
## подножия). INF — не рожать
static func near_lair(lair_pos: Vector3, want_x: float, want_z: float, who: String) -> Vector2:
	var q: Vector2 = find(want_x, want_z, 12.0)
	if q.is_finite():
		return q
	refused -= 1
	q = find(lair_pos.x, lair_pos.z, SEARCH_R)
	if not q.is_finite():
		print("[ПЕНЬ] (%.0f, %.0f): для «%s» нет проходимой достижимой точки в %.0f м — не рождён" % [lair_pos.x, lair_pos.z, who, SEARCH_R])
	return q
