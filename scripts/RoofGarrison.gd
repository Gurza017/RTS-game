extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ГАРНИЗОН НА КРЫШЕ — ОБЩИЙ МОДУЛЬ БАШНИ, БАРАКОВ И КРЕПОСТИ (ТЗ 14.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Вырос из башни (Tower.gd, 09-10.09.2026): спрайты лучников на площадке,
## огонь с площадки за укрытых, урон дальнего боя — по лучнику на площадке,
## тела у подножия. Здесь всё это живёт ОДНИМ кодом на три здания, а хозяин
## (Castle-наследник) даёт только раскладку мест и параметры:
##   • раскладка — LAYOUT_RING (башня: один в центре, прочие по эллипсу),
##     LAYOUT_GRID (бараки: плотный прямоугольник на скате крыши),
##     LAYOUT_KEEP (крепость: 30 на настиле в центре, по 15 на башнях по
##     краям); место idx → (вбок, вверх, вглубь) от середины рисунка;
##   • foot_frac — на какой доле высоты рисунка стоят ноги (у крепости своя
##     для флангов);
##   • cap — сколько спрайтов видно (столько же и стреляет).
##
## ── СОРТИРОВКА РЯДОВ: ЗА ГЛУБИНУ ПЛАТИТ Z, А НЕ Y ─────────────────────────
## Спрайт бойца на крыше — квад с мировой ориентацией, глубину ему даёт точка
## его подножия. Под камерой в 45° подъём на dy приближает к камере на
## 0.71·dy, а отход на dz по Z удаляет на 0.71·dz: ряд, поднятый ВВЕРХ по
## крыше, рисовался бы ПОВЕРХ переднего. Поэтому задние ряды уходят НАЗАД по
## Z (ROW_DZ) и почти не поднимаются (ROW_DY): на экране отход по Z сам
## читается как подъём (те же 0.71·dz), а порядок перекрытия верен.
##
## ── БАФФ ВЫСОТЫ (ТЗ, п. 3) ────────────────────────────────────────────────
## Дальность и урон укрытого — ×GARRISON_RANGE_MULT / GARRISON_DAMAGE_MULT
## (unit_stats_config). Дальность применяется здесь (стрельбу ведёт модуль, а
## не автомат бойца), урон — множителем к damage в _on_attack_fired; снайпер
## читает тот же множитель сам (Archer.garrison_mult) — его выстрел
## откладывается и уходит из его tick, который модуль дёргает (roof_tick).

const _UCfgR := preload("res://scripts/unit_stats_config.gd")
const _BBUtilR := preload("res://scripts/BillboardUtil.gd")
const _OptR := preload("res://scripts/perf_config.gd")
const _TTechR := preload("res://scripts/defense/TowerTech.gd")
const _GSR := preload("res://scripts/game_settings.gd")

enum { LAYOUT_RING = 0, LAYOUT_GRID = 1, LAYOUT_KEEP = 2 }

## Сторона квада лучника, метры (кадр Archer_Idle 192 px при пикселе ~0.0108)
const SPRITE_SIZE_M := 1.9
## Пустое поле под ступнями в кадре Archer_Idle: 56 px из 192
const FOOT_PAD := 56.0 / 192.0
## Кольцо башни (см. Tower.sentinel_spot): радиус, подъём и глубина.
## 15.09.2026: ЭЛЛИПС ДЕЛАЕТСЯ ГЛУБИНОЙ, А НЕ ПОДЪЁМОМ. Прежний подъём дальней
## дуги по Y (0.42·r) приближал её к камере (0.71·dy) сильнее, чем отход по Z
## на 0.16 м удалял — задние стрелки рисовались ПОВЕРХ передних. Теперь дуга
## уходит назад по Z на RING_DEPTH_FRAC·r: на экране это тот же овал
## (0.71·dz вверх), а порядок перекрытия верен по построению (см. ROW_DZ)
const RING_FRAC := 0.30
const RING_SQUASH := 0.04
const RING_DEPTH_FRAC := 0.62
## Сетка на крыше: шаг вбок (м), отход ряда назад по Z и подъём (см. шапку).
## ТЗ 19.09.2026 (п. 4): рассадка РАЗРЕЖЕНА — шаг 0.44 → 0.62 м, ряды глубже
## (−0.42 → −0.55); бараки — 15 видимых в три ряда по 5
const GRID_DX := 0.62
## Сдвиг точки сортировки крыши к камере от подножия постройки, м (см.
## _build_sprite): передний ряд ROOF_SORT_LIFT, каждый метр глубины ряда
## снимает ROOF_SORT_ROW, не ниже ROOF_SORT_MIN — крыша всегда поверх стены
const ROOF_SORT_LIFT := 0.30
const ROOF_SORT_ROW := 0.10
const ROOF_SORT_MIN := 0.05
const ROW_DZ := -0.55
const ROW_DY := 0.05
## Крепость (ТЗ 19.09.2026): 22 на настиле ДВУМЯ ПОЛОВИНКАМИ по 11 (колонки
## по KEEP_CENTRE_COLS, просвет KEEP_CENTRE_GAP между ними), по 9 на каждой
## фланговой полубашне (KEEP_FLANK_COLS колонки, выше настила —
## CASTLE_FLANK_FOOT_FRAC). Итого 40 видимых из 60 сидящих
const KEEP_FLANK_X := 0.70
const KEEP_CENTRE_MEN := 22
const KEEP_HALF_MEN := 11
const KEEP_CENTRE_COLS := 4
const KEEP_CENTRE_GAP := 1.3
const KEEP_FLANK_COLS := 3
const GRID_COLS := 5

var host: Node3D = null
var layout: int = LAYOUT_RING
var cap: int = 10
var foot_frac: float = 0.6
var flank_foot_frac: float = 0.6
## Дальность огня по этому зданию: обзор башни здесь ни при чём — только
## штатная дальность лучников внутри с баффом высоты

var _sprites: Array = []
var _shown: int = 0
var _fire_cd: Dictionary = {}       # Unit → секунд до выстрела
## ── БЕЗ «ЗАЛПОВОГО ОГНЯ» — ВРАЗНОБОЙ (ТЗ 20.10.2026, блок 7) ──────────────
## Без улучшения archer_1d (режим залпа отряда выключен или не куплен) стрелки
## на крыше стреляли всё равно ХОРОМ: у всех одна перезарядка, и отсчёт
## начинался в один кадр — по построению это тот же залп. Теперь у
## незалпового стрелка: первый выстрел — со случайной задержкой в пределах
## перезарядки, каждая следующая перезарядка — × RAGGED_JITTER. Свой
## генератор: общий сеяный поток партии не сдвигается (правило звука)
const RAGGED_JITTER := Vector2(0.80, 1.25)
var _rng := RandomNumberGenerator.new()
var _rng_seeded := false
var _fire_target = null             # сырая ссылка (правило 5)
var _retarget_t: float = 0.0
var _volley_wait: Dictionary = {}   # sid → сколько ждём готовности залпа
var _fall_index: int = 0
var shots_fired: int = 0

func setup(p_host: Node3D, p_layout: int, p_cap: int, p_foot: float, p_flank_foot: float = -1.0) -> void:
	host = p_host
	layout = p_layout
	cap = p_cap
	foot_frac = p_foot
	flank_foot_frac = p_flank_foot if p_flank_foot > 0.0 else p_foot

# ─────────────────────────────────────────────────────────────────────────────
# СОСТАВ НА КРЫШЕ
# ─────────────────────────────────────────────────────────────────────────────
## Живые укрытые бойцы стрелковых отрядов хозяина, в порядке гарнизона.
## Массив строится по событию (такт огня, синхронизация) — не покадрово
func roof_units() -> Array:
	var out: Array = []
	# Вошедшие показываются на крыше СРАЗУ, не дожидаясь всего отряда (ТЗ
	# 29.09.2026, блок 2): идущие (_incoming) с укрытыми бойцами — тоже
	var sids: Array = []
	for rec in host.garrison:
		sids.append(int((rec as Dictionary).get("sid", 0)))
	for s0 in host._incoming:
		if not sids.has(int(s0)):
			sids.append(int(s0))
	for sid in sids:
		# По ПРИЗНАКУ записи, а не по роду войск: стрелки в лазарете (крыша
		# была полна) на крышу не выходят (ТЗ 29.09.2026, п. 5)
		if sid <= 0 or not host.squad_on_roof(sid):
			continue
		for m in GameManager.squad_members(sid):
			if not is_instance_valid(m):
				continue
			var u := m as Unit
			if u != null and u.garrisoned and not u.is_dead():
				out.append(u)
	return out

func men() -> int:
	return roof_units().size()

## Сколько стрелковых отрядов сидит на крыше (для лимита посадки)
func squads() -> int:
	var n := 0
	for rec in host.garrison:
		if bool((rec as Dictionary).get("roof", false)):
			n += 1
	for sid in host._incoming:
		if bool(host._incoming_roof.get(int(sid), false)):
			n += 1
	return n

## Порядковый номер отряда среди сидящих на крыше (0, 1, …), −1 — не на крыше.
## По нему знамя ветеранов ставится в центр площадки со сдвигом на второй
## отряд крепости (ТЗ 18.09.2026, п. 7)
func roof_index_of(sid: int) -> int:
	var k := 0
	for rec in host.garrison:
		var r: Dictionary = rec
		if not bool(r.get("roof", false)):
			continue
		if int(r.get("sid", 0)) == sid:
			return k
		k += 1
	return -1

## Точка знамени отряда на крыше: центр площадки; второй отряд — рядом по X
func banner_point(sid: int) -> Vector3:
	var k: int = maxi(roof_index_of(sid), 0)
	return platform_point() + Vector3(float(k) * 1.4, 0.0, 0.0)

## Первый стрелковый отряд на крыше, 0 — пусто
func squad_id() -> int:
	for rec in host.garrison:
		if host.roof_accepts(String((rec as Dictionary).get("type", ""))):
			return int((rec as Dictionary).get("sid", 0))
	return 0

# ─────────────────────────────────────────────────────────────────────────────
# МЕСТА
# ─────────────────────────────────────────────────────────────────────────────
## Высота нарисованного рисунка, м (уже с V_STRETCH), и его полуширина
func _sprite_h() -> float:
	var spr := host.get_node_or_null("BuildingSprite") as MeshInstance3D
	if spr != null and spr.mesh is QuadMesh:
		return (spr.mesh as QuadMesh).size.y * _BBUtilR.V_STRETCH
	return host.build_size.y * 2.0

func _half_w() -> float:
	if host._draw_half_w > 0.0:
		return host._draw_half_w
	return host.build_size.x * 0.5

## Место idx из total: (вбок, вверх, вглубь) от середины рисунка на высоте
## foot_frac (ноги). Ноль — ЦЕНТР площадки
func spot(idx: int, total: int) -> Vector3:
	match layout:
		LAYOUT_GRID:
			return _grid_spot(idx, GRID_COLS, 0.0)
		LAYOUT_KEEP:
			if idx < KEEP_CENTRE_MEN:
				# Две аккуратные половинки по 11: левая и правая, между ними
				# просвет KEEP_CENTRE_GAP (проход/лестница в середине настила)
				var half: int = 0 if idx < KEEP_HALF_MEN else 1
				var j0: int = idx if half == 0 else idx - KEEP_HALF_MEN
				var dxc: float = _grid_dx(KEEP_CENTRE_COLS)
				var shift: float = KEEP_CENTRE_GAP * 0.5 + dxc * float(KEEP_CENTRE_COLS - 1) * 0.5
				return _grid_spot(j0, KEEP_CENTRE_COLS, -shift if half == 0 else shift)
			var k: int = idx - KEEP_CENTRE_MEN
			var per_flank: int = maxi((total - KEEP_CENTRE_MEN + 1) / 2, 1)
			var side: float = -1.0 if k < per_flank else 1.0
			var j: int = k if k < per_flank else k - per_flank
			var s: Vector3 = _grid_spot(j, KEEP_FLANK_COLS, 0.0)
			s.x += side * _half_w() * KEEP_FLANK_X
			# Фланги — свои башни: ноги на их высоте
			s.y += (flank_foot_frac - foot_frac) * _sprite_h()
			return s
		_:
			return _ring_spot(idx, total)

## Шаг колонки: заказанный GRID_DX, но не шире, чем влезает в рисунок
func _grid_dx(cols: int) -> float:
	return minf(GRID_DX, _half_w() * 1.6 / float(maxi(cols, 1)))

## Сетка: ряд за рядом назад по Z, колонки от середины
func _grid_spot(idx: int, cols: int, x0: float) -> Vector3:
	var col: int = idx % cols
	var row: int = idx / cols
	var dx: float = _grid_dx(cols)
	# Соседние ряды сдвинуты на полшага — шахматка читается плотнее и не
	# закрывает лица заднего ряда целиком
	var stagger: float = 0.5 * dx if (row % 2 == 1) else 0.0
	return Vector3(x0 + (float(col) - float(cols - 1) * 0.5) * dx + stagger,
		float(row) * ROW_DY, float(row) * ROW_DZ)

func _ring_spot(idx: int, total: int) -> Vector3:
	if idx <= 0 or total <= 1:
		return Vector3.ZERO
	var r: float = host.build_size.x * RING_FRAC
	var on_ring: int = maxi(total - 1, 1)
	var a: float = TAU * (float(idx - 1) + 0.5) / float(on_ring)
	return Vector3(cos(a) * r, sin(a) * r * RING_SQUASH, -sin(a) * r * RING_DEPTH_FRAC)

# ── НАСТИЛ НОВОГО РИСУНКА (ТЗ 18.12.2026: «всё стоит криво») ────────────────
# Прежняя раскладка знала одно число — высоту ног переднего ряда — и уводила
# ряды назад: на новых рисунках задние ряды вставали на зубцы и выше них, а у
# 1-й ступени высота настила не была задана вовсе (бралась от старого рисунка).
# Теперь у каждой ступени рисунка свой настил (game_settings.EVO_DECK, зоны в
# px кадра), и места раскладываются ВНУТРИ него: ряды между ближней и дальней
# кромкой, колонки по хорде овала. Раскладка пересчитывается по подписи
# (рисунок, размер квада, cap) — смена ступени старых смещений не оставляет
## Отступ ног от кромок настила, px кадра: ближней, дальней, боковой
const DECK_FRONT_PAD := 5.0
const DECK_BACK_PAD := 3.0
const DECK_SIDE_PAD := 8.0
## Шаг рядов по настилу, м (колонок — GRID_DX); тесно — оба шага сжимаются
const DECK_ROW_M := 0.42
const DECK_OVAL_FRONT := 0.55
var _deck_sig: String = ""
var _deck_feet: PackedVector3Array = PackedVector3Array()
var _deck_depth: PackedFloat32Array = PackedFloat32Array()
var _deck_mid: Vector3 = Vector3.ZERO
var _deck_half: float = 0.0

func _quad_size() -> Vector2:
	var spr := host.get_node_or_null("BuildingSprite") as MeshInstance3D
	if spr != null and spr.mesh is QuadMesh:
		return (spr.mesh as QuadMesh).size
	return Vector2.ZERO

## Есть ли у показанного рисунка настил из таблицы (раскладка по нему)
func has_deck() -> bool:
	return not _deck().is_empty()

## Середина главной зоны настила (локальная точка ног) и её полуширина, м
func deck_mid_local() -> Vector3:
	_deck()
	return _deck_mid

func deck_half_w() -> float:
	_deck()
	return _deck_half

## Глубина места от ближней кромки своей зоны, м (≤ 0; для порядка отрисовки)
func slot_depth(idx: int) -> float:
	var dk: PackedVector3Array = _deck()
	if idx >= 0 and idx < dk.size():
		return _deck_depth[idx]
	return spot(idx, cap).z

func _deck() -> PackedVector3Array:
	if host == null or not _OptR.roof_deck_fit or not host.has_method("evo_art_key"):
		return PackedVector3Array()
	var shown: String = String(host.get("_evo_shown"))
	if shown.is_empty():
		return PackedVector3Array()
	var q: Vector2 = _quad_size()
	var sig: String = "%s|%.3f|%.3f|%d|%.3f|%d" % [shown, q.x, q.y, cap, float(host._draw_z), _nominal_men() if _OptR.roof_seat_rows else 0]
	if sig == _deck_sig:
		return _deck_feet
	_deck_sig = sig
	_deck_feet = PackedVector3Array()
	_deck_depth = PackedFloat32Array()
	var deck: Array = _GSR.evo_deck(String(host.call("evo_art_key")), int(host.call("evo_art_level")))
	if deck.size() < 3 or q.x <= 0.0 or q.y <= 0.0:
		return _deck_feet
	var w_px: float = float(deck[0])
	var h_px: float = float(deck[1])
	var mx: float = q.x / w_px                              # м на px вбок
	var my: float = q.y * _BBUtilR.V_STRETCH / h_px         # м на px вверх (с растяжением)
	var zones: Array = deck.slice(2)
	var z_local: float = 0.08 + float(host._draw_z)
	if _OptR.roof_seat_rows:
		# ── РОВНЫЕ РЯДЫ И КОЛЬЦО (ТЗ 19.12.2026) ──
		var n_all: int = _nominal_men()
		var split: PackedInt32Array = _zone_split(zones, n_all)
		if _fill_top():
			var fs: PackedInt32Array = _fill_split()
			if fs.size() == zones.size():
				split = fs
		var lists: Array = []
		for zi in range(zones.size()):
			var zz: Array = zones[zi]
			if int(zz[4]) == 1:
				lists.append(_oval_ring(zz, split[zi]))
			else:
				lists.append(_rect_rows(zz, split[zi], GRID_DX / mx, DECK_ROW_M / my))
		# Главная зона заполняется первой, затем боковые по очереди (центр → бока)
		var order: Array = []
		for p0 in (lists[0] as Array):
			order.append([0, p0])
		var more := true
		var k2 := 0
		while more:
			more = false
			for zi in range(1, lists.size()):
				if k2 < (lists[zi] as Array).size():
					order.append([zi, (lists[zi] as Array)[k2]])
					more = true
			k2 += 1
		for e in order:
			if _deck_feet.size() >= cap:
				break
			var pz: Vector2 = e[1]
			var zn: Array = zones[int(e[0])]
			_deck_feet.append(Vector3(mx * (pz.x - w_px * 0.5), frac_to_y(1.0 - pz.y / h_px, q.y), z_local))
			_deck_depth.append(-maxf(float(zn[1]) + float(zn[3]) - pz.y, 0.0) * my)
	else:
		_deck_fill_old(zones, mx, my, w_px, h_px, q, z_local)
	var z0: Array = zones[0]
	_deck_mid = Vector3(mx * (float(z0[0]) - w_px * 0.5), frac_to_y(1.0 - float(z0[1]) / h_px, q.y), z_local)
	_deck_half = float(z0[2]) * mx
	return _deck_feet

## Прежнее заполнение (roof_seat_rows = false): «ромбом» от середины ближней
## кромки — неполный задний ряд давал одиночку позади строя
func _deck_fill_old(zones: Array, mx: float, my: float, w_px: float, h_px: float, q: Vector2, z_local: float) -> void:
	# Шаг сжимается, пока мест на всех зонах не хватит на cap
	var k: float = 1.0
	var per_zone: Array = []
	for _try in range(16):
		per_zone = []
		var total: int = 0
		for z in zones:
			var seats: Array = _zone_seats(z as Array, GRID_DX * k / mx, DECK_ROW_M * k / my)
			per_zone.append(seats)
			total += seats.size()
		if total >= cap:
			break
		k *= 0.9
	# Зоны заполняются вровень: у кого доля занятых мест меньше, тот и берёт
	var taken: PackedInt32Array = PackedInt32Array()
	taken.resize(per_zone.size())
	for _i in range(cap):
		var best: int = -1
		var best_share: float = 2.0
		for zi in range(per_zone.size()):
			var n: int = (per_zone[zi] as Array).size()
			if taken[zi] >= n:
				continue
			var share: float = float(taken[zi]) / float(n)
			if share < best_share - 0.0001:
				best_share = share
				best = zi
		if best < 0:
			break
		var p: Vector2 = (per_zone[best] as Array)[taken[best]]
		taken[best] += 1
		var zone: Array = zones[best]
		_deck_feet.append(Vector3(mx * (p.x - w_px * 0.5), frac_to_y(1.0 - p.y / h_px, q.y), z_local))
		_deck_depth.append(-maxf(float(zone[1]) + float(zone[3]) - p.y, 0.0) * my)

## ── РОВНЫЕ РЯДЫ И КОЛЬЦО (ТЗ 19.12.2026, ручка roof_seat_rows) ──────────────
## Жалобы по билду 18.12: у бараков 16-й стрелок одиночкой позади трёх рядов,
## у крепости рваные ряды и пустоты, на башнях пропало кольцо. Причина одна:
## места выбирались «ромбом» из сетки с запасом, и неполный ряд доставался
## заднему краю. Теперь раскладка считается ОТ ЧИСЛА СТРЕЛКОВ СТУПЕНИ:
##   • прямоугольный настил — полные ряды, шаг растянут по доскам (пустот по
##     краям нет); неполным может быть только последний ряд, он по центру;
##   • круглый настил (башня, полубашни крепости) — один в центре, остальные
##     кольцом по овалу досок;
##   • крепость: сначала центр, затем полубашни поровну (центр → бока).
## Места идут от ближнего ряда и от середины: потери редеют с краёв и сзади
const RECT_STRETCH := 1.6
const RECT_STRETCH_Y := 1.3
const RING_AX := 0.74
const RING_AY := 0.60
const RING_FRONT := 0.10
const RING_TWO_FROM := 13

## Сколько стрелков положено крыше на её ступени (по нему считается раскладка:
## потери и восстановление мест не перетасовывают)
func _nominal_men() -> int:
	var n: int = cap
	if _fill_top():
		var fc: int = deck_capacity()
		if fc > 0:
			return clampi(fc, 1, cap)
	if host != null and host.has_method("roof_owned") and bool(host.call("roof_owned")):
		var sq: int = int(host.call("roof_want"))
		if sq > 0:
			n = sq * _TTechR.roof_men(String(host.building_id))
	return clampi(n, 1, cap)

## ── ВЕРХНЯЯ СТУПЕНЬ: НАСТИЛ ЗАНЯТ ЦЕЛИКОМ (ТЗ 19.12.2026, roof_fill_top) ──────
## Рисунок 3-й ступени крупнее, а людей на нём стояло столько же, сколько на
## 2-й: по краям и спереди оставались голые доски. На верхней ступени крепости
## и бараков прямоугольный настил занят по строевой сетке (шаг вбок GRID_DX,
## вглубь DECK_ROW_M × RECT_STRETCH_Y) полными рядами; полубашни — прежнее
## кольцо. Число людей отряда крыши выводит из этого хозяин (roof_squad_men)
func _fill_top() -> bool:
	return _OptR.roof_fill_top and _OptR.roof_seat_rows and host != null \
		and host.has_method("roof_fill_top") and bool(host.call("roof_fill_top"))

## Мест по зонам при полном настиле; пусто — настила у рисунка нет
func _fill_split() -> PackedInt32Array:
	var out := PackedInt32Array()
	if host == null or not host.has_method("evo_art_key"):
		return out
	var deck: Array = _GSR.evo_deck(String(host.call("evo_art_key")), int(host.call("evo_art_level")))
	var q: Vector2 = _quad_size()
	if deck.size() < 3 or q.x <= 0.0 or q.y <= 0.0:
		return out
	var mx: float = q.x / float(deck[0])
	var my: float = q.y * _BBUtilR.V_STRETCH / float(deck[1])
	var zones: Array = deck.slice(2)
	var sq: int = maxi(int(host.call("roof_want")), 1)
	var base: PackedInt32Array = _zone_split(zones, sq * _TTechR.roof_men(String(host.building_id)))
	out.resize(zones.size())
	for zi in range(zones.size()):
		var zz: Array = zones[zi]
		out[zi] = base[zi]
		if int(zz[4]) != 1:
			var w: float = 2.0 * (float(zz[2]) - DECK_SIDE_PAD)
			var d: float = 2.0 * float(zz[3]) - DECK_FRONT_PAD - DECK_BACK_PAD
			var cols: int = int(floor(w / (GRID_DX / mx) + 0.01)) + 1
			var rows: int = int(floor(d / (DECK_ROW_M / my * RECT_STRETCH_Y) + 0.01)) + 1
			out[zi] = maxi(base[zi], cols * rows)
	return out

## Сколько стрелков вмещает настил показанной ступени целиком
func deck_capacity() -> int:
	var n := 0
	for v in _fill_split():
		n += v
	return n

## Сколько мест отдать каждой зоне: одна зона — всё ей; крепость — центру
## не меньше одного отряда и 60 %, остальное полубашням поровну
func _zone_split(zones: Array, n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(zones.size())
	if zones.size() == 1:
		out[0] = n
		return out
	var one: int = _TTechR.roof_men(String(host.building_id))
	var sides: int = zones.size() - 1
	var centre: int = mini(n, maxi(one, int(round(float(n) * 0.6))))
	var rest: int = n - centre
	centre += rest % sides
	out[0] = centre
	for zi in range(1, zones.size()):
		out[zi] = rest / sides
	return out

## Прямоугольный настил: n мест полными рядами, px кадра. Число рядов — то, при
## котором шаги вбок и вглубь ближе всего к строевым (GRID_DX : DECK_ROW_M)
func _rect_rows(zone: Array, n: int, dx_px: float, dy_px: float) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	var cx: float = float(zone[0])
	var w: float = 2.0 * (float(zone[2]) - DECK_SIDE_PAD)
	var y_front: float = float(zone[1]) + float(zone[3]) - DECK_FRONT_PAD
	var d: float = maxf(y_front - (float(zone[1]) - float(zone[3]) + DECK_BACK_PAD), 1.0)
	var best_r: int = 1
	var best_s: float = INF
	for r in range(1, 7):
		var c: int = int(ceil(float(n) / float(r)))
		if c < 1 or (r > 1 and c < 2):
			continue
		var sx: float = w / float(maxi(c - 1, 1)) / dx_px
		var sy: float = (d / float(r - 1) / dy_px) if r > 1 else 1.0
		# Тесно (шаг меньше строевого) хуже, чем просторно; неполный ряд — штраф
		var score: float = absf(log(sx / sy)) + maxf(0.0, -log(minf(sx, sy))) * 2.0
		if n % r != 0:
			score += 0.35
		if score < best_s:
			best_s = score
			best_r = r
	var rows: int = best_r
	var cols: int = int(ceil(float(n) / float(rows)))
	var step_x: float = minf(w / float(maxi(cols - 1, 1)), dx_px * RECT_STRETCH)
	var step_y: float = minf(d / float(maxi(rows - 1, 1)), dy_px * RECT_STRETCH_Y) if rows > 1 else 0.0
	# Ряды ближе к парапету, чем к дальней стене: фигура выше досок, и задний ряд
	# по самой кромке на глаз стоит на зубцах
	var y0: float = y_front - (d - step_y * float(rows - 1)) * 0.1
	var left: int = n
	for r in range(rows):
		var in_row: int = mini(cols, left)
		left -= in_row
		var py: float = y0 - float(r) * step_y
		# От середины ряда к краям: 0, +1, −1, +2, −2 …
		var xs: Array = []
		for c in range(in_row):
			xs.append(cx + (float(c) - float(in_row - 1) * 0.5) * step_x)
		xs.sort_custom(func(a: float, b: float) -> bool:
			var da: float = absf(a - cx)
			var db: float = absf(b - cx)
			return da < db if not is_equal_approx(da, db) else a < b)
		for x in xs:
			out.append(Vector2(float(x), py))
	return out

## Круглый настил: один в центре, остальные кольцом по овалу досок (от 13 —
## два кольца). Центр кольца чуть сдвинут к ближней кромке: фигура выше досок
func _oval_ring(zone: Array, n: int) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	var cx: float = float(zone[0])
	var cy: float = float(zone[1]) + float(zone[3]) * RING_FRONT
	var ax: float = maxf(float(zone[2]) - DECK_SIDE_PAD, 1.0) * RING_AX
	var ay: float = float(zone[3]) * RING_AY
	out.append(Vector2(cx, cy))
	var rest: int = n - 1
	if rest <= 0:
		return out
	var inner: int = 0
	if n >= RING_TWO_FROM:
		inner = int(round(float(rest) * 0.36))
	var outer: int = rest - inner
	for ring in range(2):
		var cnt: int = inner if ring == 0 else outer
		var k: float = 0.52 if (ring == 0 and inner > 0) else 1.0
		if ring == 0 and inner == 0:
			continue
		# По кругу от ближней точки овала; внутреннее кольцо — со сдвигом на полшага
		var ph: float = 0.5 if ring == 0 else 0.0
		for i in range(cnt):
			var a: float = PI * 0.5 + TAU * (float(i) + ph) / float(cnt)
			out.append(Vector2(cx + cos(a) * ax * k, cy + sin(a) * ay * k))
	return out

## Высота точки рисунка над низом квада, м: f — доля высоты кадра от низа.
## Шейдер постройки тянет квад от нижней кромки в V_STRETCH раз, рисунок по
## нему ложится линейно
static func frac_to_y(f: float, quad_h: float) -> float:
	return quad_h * _BBUtilR.V_STRETCH * f

## Поле под ступнями спрайта стрелка, м. Квад стрелка тоже растянут шейдером
## от нижней кромки: ступни на рисунке выше низа квада в V_STRETCH раз. На
## настиле нового рисунка это учтено (иначе ноги висят на 0.23 м выше досок);
## прежняя раскладка подобрана на глаз без поправки и не тронута
func foot_pad_m() -> float:
	return SPRITE_SIZE_M * FOOT_PAD * (_BBUtilR.V_STRETCH if has_deck() else 1.0)

## Места одной зоны, px кадра, от середины к краям (малый гарнизон стоит кучно
## в центре, а не в углу)
func _zone_seats(zone: Array, dx_px: float, dy_px: float) -> Array:
	var cx: float = float(zone[0])
	var cy: float = float(zone[1])
	var rx: float = float(zone[2])
	var ry: float = float(zone[3])
	var oval: bool = int(zone[4]) == 1
	# Ряды идут ОТ БЛИЖНЕЙ кромки назад: фигура выше настила вдвое, и ряды по
	# середине досок на глаз стоят «у дальней стены». У овала ближняя кромка —
	# не вершина (там хорда нулевая), а линия на DECK_OVAL_FRONT полуоси
	var y_front: float = (cy + ry * DECK_OVAL_FRONT) if oval else (cy + ry - DECK_FRONT_PAD)
	var y_back: float = cy - ry + DECK_BACK_PAD
	var rows: int = maxi(int(floor((y_front - y_back) / maxf(dy_px, 0.5))) + 1, 1)
	var y0: float = y_front
	var out: Array = []
	for r in range(rows):
		var py: float = y0 - float(r) * dy_px
		var half: float = rx
		if oval:
			var t: float = clampf((py - cy) / maxf(ry, 1.0), -1.0, 1.0)
			half = rx * sqrt(maxf(1.0 - t * t, 0.0))
		half -= DECK_SIDE_PAD
		if half < 0.0:
			continue
		var cols: int = int(floor(2.0 * half / maxf(dx_px, 0.5))) + 1
		for c in range(cols):
			out.append(Vector2(cx + (float(c) - float(cols - 1) * 0.5) * dx_px, py))
	# Первыми — ближние ряды и середина: малый гарнизон стоит кучно у парапета
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		var da: float = absf(a.x - cx) / maxf(rx, 1.0) + (y_front - a.y) / maxf(ry, 1.0)
		var db: float = absf(b.x - cx) / maxf(rx, 1.0) + (y_front - b.y) / maxf(ry, 1.0)
		if not is_equal_approx(da, db):
			return da < db
		return a.x < b.x if not is_equal_approx(a.x, b.x) else a.y > b.y)
	return out

## Локальная точка ног места idx (для спрайта и для вылета стрелы)
func slot_local(idx: int) -> Vector3:
	var dk: PackedVector3Array = _deck()
	if idx >= 0 and idx < dk.size():
		return dk[idx]
	var s: Vector3 = spot(idx, cap)
	return Vector3(host._draw_cx + s.x, _sprite_h() * foot_frac + s.y, 0.08 + s.z + host._draw_z)

## Мировая точка вылета стрелы с места idx (грудь стрелка над ногами)
func fire_point(idx: int) -> Vector3:
	return host.to_global(slot_local(mini(maxi(idx, 0), cap - 1)) + Vector3(0.0, 0.9, 0.0))

## Середина площадки (совместимость: Tower.platform_point)
func platform_point() -> Vector3:
	var loc := Vector3(host._draw_cx, _sprite_h() * foot_frac, host._draw_z)
	if has_deck():
		loc = Vector3(_deck_mid.x, _deck_mid.y, host._draw_z)
	# Выросшая башня (tower_grow): настил поднялся вместе с рисунком
	if not is_equal_approx(host.scale.x, 1.0):
		return host.to_global(loc)
	return host.global_position + loc

# ─────────────────────────────────────────────────────────────────────────────
# СПРАЙТЫ
# ─────────────────────────────────────────────────────────────────────────────
## Спрайтов ровно столько, сколько живых на крыше (не больше cap). Строятся
## ЛЕНИВО и только по изменению числа: обрезка листа — не покадровая работа.
## Укрытым бойцам тем же обходом ставится точка их места — оттуда летят
## стрелы и туда смотрит снайперский поиск
func sync() -> void:
	_sync_units(roof_units())

## ── ТАКТ КРЫШИ БЕЗ ЛИШНЕЙ РАБОТЫ (05.11.2026, зонд qa_frame_split) ─────────
## Такт идёт КАЖДЫЙ кадр, и на крепости с двумя башнями (120 стрелков на
## крышах) стоил 1.3 мс кадра — больше тумана и HUD вместе. Три источника:
## состав (roof_units: обход гарнизона и squad_members) собирался ТРИ раза за
## такт (sync, сам tick, fire_range внутри _target_alive); место каждого
## бойца считалось заново — slot_local зовёт _sprite_h(), то есть ПОИСК УЗЛА
## ПО ИМЕНИ, на бойца в кадре; и точка писалась в global_position каждому в
## каждом кадре, хотя место не менялось. Теперь (ручка perf_config.roof_fast)
## состав — один раз на такт, места — из кэша с подписью раскладки (рисунок
## здания, cap, раскладка; подпись снимается раз в такт одним поиском узла),
## точка пишется только тому, кто стоит не на своём месте (после выстрела
## его переносят в точку вылета — там он и перепишется). Ответы те же
var _slot_cache: PackedVector3Array = PackedVector3Array()
var _slot_sig: PackedFloat32Array = PackedFloat32Array()

func _slot_locals() -> PackedVector3Array:
	var sig := PackedFloat32Array([host._draw_cx, host._draw_z, _sprite_h(), _half_w(),
		float(cap), float(layout), foot_frac, flank_foot_frac, host.build_size.x,
		float(_deck().size()), _quad_size().x, _deck_mid.x, _deck_mid.y])
	if sig != _slot_sig or _slot_cache.size() != cap:
		_slot_sig = sig
		_slot_cache.resize(cap)
		for i in range(cap):
			_slot_cache[i] = slot_local(i)
	return _slot_cache

func _sync_units(units: Array) -> void:
	var want: int = mini(units.size(), cap)
	if _OptR.roof_fast:
		var loc: PackedVector3Array = _slot_locals()
		var xf: Transform3D = host.global_transform
		for i in range(want):
			var u: Unit = units[i]
			var w: Vector3 = xf * loc[i]
			if not u.global_position.is_equal_approx(w):
				u.global_position = w
	else:
		for i in range(want):
			(units[i] as Unit).global_position = host.to_global(slot_local(i))
	if want == _shown:
		return
	_shown = want
	while _sprites.size() < want:
		var mi := _build_sprite(_sprites.size())
		if mi == null:
			break
		_sprites.append(mi)
	for i in range(_sprites.size()):
		var node = _sprites[i]
		if node != null and is_instance_valid(node):
			(node as MeshInstance3D).visible = i < want

## Рисунок хозяина сменился (новый дизайн зданий, ТЗ 17.12.2026): уже
## построенные спрайты стрелков встают на новую высоту настила
func relayout() -> void:
	for i in range(_sprites.size()):
		var node = _sprites[i]
		if node == null or not is_instance_valid(node):
			continue
		var feet: Vector3 = slot_local(i)
		(node as MeshInstance3D).position = Vector3(feet.x,
			feet.y - foot_pad_m() + SPRITE_SIZE_M * 0.5, feet.z)
		var qm := (node as MeshInstance3D).mesh as QuadMesh
		var smat := (qm.material as ShaderMaterial) if qm != null else null
		if smat != null:
			smat.set_shader_parameter("depth_push", -maxf(ROOF_SORT_LIFT + slot_depth(i) * ROOF_SORT_ROW, ROOF_SORT_MIN))

func shown() -> int:
	var n := 0
	for a in _sprites:
		if a != null and is_instance_valid(a) and (a as MeshInstance3D).visible:
			n += 1
	return n

func first_sprite() -> MeshInstance3D:
	return _sprites[0] if not _sprites.is_empty() else null

## Кадр часового по папке листа (ручка roof_sprite_cache): get_image листа —
## копия всей ленты из видеопамяти, и на 30 лучников, разом поднявшихся на
## крышу замка, это был кадр 36 мс и +5.7 МБ текстур (сторож .exe 22.11.2026)
static var _frame_cache: Dictionary = {}

static func _sentinel_tex(path: String) -> ImageTexture:
	if _OptR.roof_sprite_cache and _frame_cache.has(path):
		return _frame_cache[path]
	var sheet := load(path) as Texture2D
	if sheet == null:
		return null
	var img: Image = sheet.get_image()
	if img == null:
		return null
	var side: int = mini(img.get_height(), img.get_width())
	var frame: Image = img.get_region(Rect2i(0, 0, side, side))
	var tex := ImageTexture.create_from_image(frame)
	if _OptR.roof_sprite_cache:
		_frame_cache[path] = tex
	return tex

## ── ВЫСТРЕЛ ЧАСОВОГО ВИДЕН (ТЗ 09.12.2026, п. 6, ручка roof_shoot_anim) ─────
## Часовой на крыше — неподвижный первый кадр стойки: стрелы летели, а кто
## стреляет, видно не было. Выстрел из слота i листает у его спрайта ленту
## Archer_Shoot (кадры квадратами по высоте листа) и возвращает стойку
const SHOOT_FRAME_SEC := 0.06
static var _shoot_cache: Dictionary = {}
var _shot_t: Dictionary = {}
var _idle_tex: Texture2D = null
var shoot_anims: int = 0

static func _shoot_frames(path: String) -> Array:
	if _shoot_cache.has(path):
		return _shoot_cache[path]
	var out: Array = []
	var sheet := load(path) as Texture2D if ResourceLoader.exists(path) else null
	if sheet != null:
		var img: Image = sheet.get_image()
		if img != null:
			var side: int = img.get_height()
			var n: int = img.get_width() / maxi(side, 1)
			for k in range(n):
				out.append(ImageTexture.create_from_image(img.get_region(Rect2i(k * side, 0, side, side))))
	_shoot_cache[path] = out
	return out

func _shoot_start(i: int) -> void:
	if not _OptR.roof_shoot_anim or i >= _sprites.size():
		return
	_shot_t[i] = 0.0
	shoot_anims += 1
	_shoot_apply(i, 0)

func _shoot_apply(i: int, frame: int) -> void:
	var mi = _sprites[i]
	if mi == null or not is_instance_valid(mi):
		return
	var mat := ((mi as MeshInstance3D).mesh as QuadMesh).material as ShaderMaterial
	if mat == null:
		return
	var folder: String = GameManager.unit_sprite_folder(host.faction, "archer")
	var frames: Array = _shoot_frames(folder + "/Archer_Shoot.png")
	if frame < 0 or frames.is_empty() or frame >= frames.size():
		if _idle_tex == null:
			_idle_tex = _sentinel_tex(folder + "/Archer_Idle.png")
		mat.set_shader_parameter("albedo_tex", _idle_tex)
		return
	mat.set_shader_parameter("albedo_tex", frames[frame])

## Листать начатые выстрелы (зовётся в начале такта крыши)
func _shoot_advance(delta: float) -> void:
	if _shot_t.is_empty():
		return
	var folder: String = GameManager.unit_sprite_folder(host.faction, "archer")
	var n: int = _shoot_frames(folder + "/Archer_Shoot.png").size()
	for i in _shot_t.keys():
		var t: float = float(_shot_t[i]) + delta
		var f: int = int(t / SHOOT_FRAME_SEC)
		if f >= n:
			_shot_t.erase(i)
			_shoot_apply(int(i), -1)
		else:
			_shot_t[i] = t
			_shoot_apply(int(i), f)

func _build_sprite(idx: int) -> MeshInstance3D:
	var folder: String = GameManager.unit_sprite_folder(host.faction, "archer")
	var path: String = folder + "/Archer_Idle.png"
	if folder.is_empty() or not ResourceLoader.exists(path):
		return null
	var tex: ImageTexture = _sentinel_tex(path)
	if tex == null:
		return null
	var quad := QuadMesh.new()
	quad.size = Vector2(SPRITE_SIZE_M, SPRITE_SIZE_M)
	quad.material = _BBUtilR.make_building_material(tex, Color.WHITE, 0.5)
	var mi := MeshInstance3D.new()
	mi.name = "Sentinel"
	mi.mesh = quad
	var feet: Vector3 = slot_local(idx)
	# Низ квада — на поле под ступнями ниже ног, центр квада — на полстороны выше
	mi.position = Vector3(feet.x, feet.y - foot_pad_m() + SPRITE_SIZE_M * 0.5, feet.z)
	mi.rotation = Vector3.ZERO
	# ── СОРТИРОВКА ПО ПОДНОЖИЮ ХОЗЯИНА (ТЗ 19.09.2026 «Y-sort тролля») ─────
	# Своя точка на земле у спрайта лежит на высоте крыши и под камерой 45°
	# приближает его к камере на 0.71·h — гарнизон рисовался поверх тролля,
	# стоящего перед башней. Якорь — точка сортировки самой постройки (низ её
	# рисунка, z = 0 узла), плюс сдвиг К КАМЕРЕ: спереди ROOF_SORT_LIFT, чтобы
	# крыша шла поверх стены, задние ряды на ROOF_SORT_ROW за метр глубины
	# ближе к стене — порядок рядов между собой цел
	var mat := quad.material as ShaderMaterial
	mat.set_shader_parameter("depth_anchor_on", 1.0)
	mat.set_shader_parameter("depth_anchor", host.global_position + Vector3(host._draw_cx, 0.0, host._draw_z))
	mat.set_shader_parameter("depth_push", -maxf(ROOF_SORT_LIFT + slot_depth(idx) * ROOF_SORT_ROW, ROOF_SORT_MIN))
	host.add_child(mi)
	return mi

# ─────────────────────────────────────────────────────────────────────────────
# ОГОНЬ С КРЫШИ
# ─────────────────────────────────────────────────────────────────────────────
## Дальность огня: наибольшая штатная дальность лучников на крыше × бафф
func fire_range() -> float:
	return _fire_range_of(roof_units())

func _fire_range_of(units: Array) -> float:
	var r: float = 0.0
	for u in units:
		r = maxf(r, (u as Unit).attack_range)
	return r * _UCfgR.GARRISON_RANGE_MULT * _TTechR.roof_range_mult(host)

## Дальность огня внутри такта: состав уже собран (roof_fast), иначе — заново
var _tick_range: float = -1.0
func _range_now() -> float:
	return _tick_range if _tick_range >= 0.0 else fire_range()

## Цель жива и в дальности огня: боец — по точке, ПОСТРОЙКА — до края её
## рисунка (Unit._pad_of), иначе крепость в 25 м от башни числилась бы
## «за дальностью», хотя её стена в 20
func _target_alive(t, range_k: float = 1.0) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	var pad: float = 0.0
	var u := t as Unit
	if u != null:
		if u.is_dead() or u.garrisoned:
			return false
	else:
		var b := t as Building
		if b == null or b.is_dead() or Constants.allied(int(host.faction), int(b.faction)) \
				or int(b.faction) == Constants.FACTION_NEUTRAL:
			return false
		pad = b.ring_radius()
	var p := host.global_position
	var q := (t as Node3D).global_position
	var r: float = _range_now() * range_k + pad
	return Vector2(q.x - p.x, q.z - p.z).length_squared() <= r * r

## ── ПРЯМОЙ ПРИКАЗ ГАРНИЗОНУ (ТЗ 19.09.2026, Garrison Manual Targeting) ─────
## Игрок выделил здание и кликнул ПКМ по чужому отряду или постройке: весь
## гарнизон переносит огонь на указанную цель и держит её, пока она жива и в
## дальности; погибла или ушла — обратно к авто-выбору ближайшего. Держится
## СЫРАЯ ссылка (правило 5): живость проверяется в _target_alive
var _manual_target = null
## Ручная цель держится до стольких дальностей огня (см. tick)
const MANUAL_HOLD_K := 2.0
var manual_orders: int = 0

func order_fire(t: Node3D) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	var tu := t as Unit
	if tu != null:
		if tu.is_dead() or tu.garrisoned or Constants.allied(int(host.faction), int(tu.faction)):
			return false
	else:
		var tb := t as Building
		if tb == null or tb.is_dead() or Constants.allied(int(host.faction), int(tb.faction)) \
				or int(tb.faction) == Constants.FACTION_NEUTRAL:
			return false
	_manual_target = t
	_fire_target = t
	_retarget_t = 0.0
	manual_orders += 1
	# Отряду в режиме залпа — окно сразу: готовые стреляют на своём тике
	for rec in host.garrison:
		var sid: int = int((rec as Dictionary).get("sid", 0))
		if sid > 0 and bool((rec as Dictionary).get("roof", false)):
			GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK,
				(t as Node3D).global_position, t)
			if GameManager.squad_volley_mode(sid):
				GameManager.squad_volley_prime(sid, t)
	return true

## Текущая ручная цель (null — гарнизон на авто-агро)
func manual_target():
	if _manual_target == null or not is_instance_valid(_manual_target) 			or not _target_alive(_manual_target, MANUAL_HOLD_K):
		_manual_target = null
	return _manual_target

func has_manual_target() -> bool:
	return manual_target() != null

## Ближайший чужой боец в дальности огня — по сетке ядра, по всем чужим сторонам
func _pick_target() -> Node3D:
	var p := host.global_position
	var best: Node3D = null
	var best_d2: float = INF
	var r: float = _range_now()
	for f in Constants.other_factions(host.faction):
		var cand = GameManager.army.nearest_of_side(p.x, p.z, int(f), r)
		if cand == null or not is_instance_valid(cand):
			continue
		var u := cand as Unit
		if u == null or u.is_dead():
			continue
		if GameManager.truce_tower_refuses(u):
			continue
		var q := u.global_position
		var d2: float = Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best = u
	return best

## Есть ли у крыши живая цель (авто или ручная) — редкий такт Castle._process
## при ней идёт чаще; ручная цель за дальностью тоже «горячая»: башня ждёт её
func hot() -> bool:
	return (_fire_target != null and is_instance_valid(_fire_target)) 		or (_manual_target != null and is_instance_valid(_manual_target))

func tick(delta: float) -> void:
	if _OptR.roof_fast:
		var units0: Array = roof_units()
		_sync_units(units0)
		_tick_range = _fire_range_of(units0)
		_tick_body(delta, units0)
		_tick_range = -1.0
		return
	sync()
	_tick_body(delta, roof_units())

func _tick_body(delta: float, units: Array) -> void:
	_shoot_advance(delta)
	if units.is_empty():
		if not _fire_cd.is_empty():
			_fire_cd.clear()
			_fire_target = null
		return
	_retarget_t -= delta
	# Ручная цель игрока (order_fire) сильнее авто-выбора, пока жива и в
	# дальности; ушла или пала — гарнизон сам возвращается к ближайшему
	# Освобождённый объект в Variant РАВЕН null (правило 5): живость — только
	# через is_instance_valid, иначе выбитая цель висела бы в поле вечно
	# ── РУЧНАЯ ЦЕЛЬ СТРОГАЯ (ТЗ 25.10.2026, третье письмо, п. 1) ───────────
	# «Башни бьют по клику и не переключаются сами»: цель игрока держится,
	# пока жива и не дальше MANUAL_HOLD_K дальностей огня (то же правило, что
	# замок стрелка — _lock_sight_range). Вышла за дальность огня — башня
	# ЖДЁТ (личная досягаемость ниже не пускает выстрел), а не берёт
	# ближайшего. Прежнее: ушла за дальность — сразу авто-выбор
	var manual_hold := false
	if _manual_target != null and is_instance_valid(_manual_target):
		if _target_alive(_manual_target, MANUAL_HOLD_K if _OptR.tower_strict_target else 1.0):
			_fire_target = _manual_target
			manual_hold = _OptR.tower_strict_target
		else:
			_manual_target = null
			_fire_target = null
	else:
		_manual_target = null
	if not manual_hold and not _target_alive(_fire_target):
		_fire_target = null
		if _retarget_t <= 0.0:
			_retarget_t = _UCfgR.TOWER_RETARGET_SEC
			_fire_target = _pick_target()
	var have_target: bool = _fire_target != null
	var tpos: Vector3 = (_fire_target as Node3D).global_position if have_target else Vector3.ZERO
	# Постройка: дальность меряется до края рисунка, а не до центра коробки
	var tpad: float = Unit._pad_of(_fire_target as Node3D) if have_target else 0.0
	var hp: Vector3 = host.global_position
	var mult: float = _UCfgR.GARRISON_RANGE_MULT * _TTechR.roof_range_mult(host)
	# Урон с крыши: бафф высоты × прибавки обороны (TowerTech; ручки выкл. — 1.0)
	var dmg_k: float = _UCfgR.GARRISON_DAMAGE_MULT * _TTechR.roof_damage_mult(host, _fire_target as Node)
	var fire_fx: bool = _OptR.fire_arrow_fx and _TTechR.fire_arrows(host)
	# ОГОНЬ ВЕДУТ ТОЛЬКО ВИДИМЫЕ НА КРЫШЕ: остальные — резерв, они не стреляют
	var n: int = mini(units.size(), cap)
	# ── ЗАЛП С КРЫШИ (Volley Fire): готовые ждут друг друга ───────────────
	# Автомат отряда (_sweep_volleys) укрытых не видит, синхронность держит
	# модуль: у отряда в режиме залпа стрелы уходят, только когда готова доля
	# VOLLEY_READY_FRACTION видимых, либо ожидание перевалило VOLLEY_FORCE_MS
	var hold: Dictionary = {}
	var by_sid: Dictionary = {}
	if not _rng_seeded:
		_rng_seeded = true
		_rng.seed = int(host.get_instance_id()) * 2654435761 & 0x7fffffff
	# Режим залпа — вопрос ОТРЯДА, а спрашивался на бойца дважды за такт:
	# squad_volley_mode — словари отряда и поиск переключателя в древе кузницы,
	# 2.5 мкс; на 120 стрелках крыш это 0.6 мс кадра. За такт он не меняется
	# (взвод залпа режим не трогает) — один ответ на отряд (roof_fast)
	var fast: bool = _OptR.roof_fast
	var vm: Dictionary = {}
	for i in range(n):
		var u: Unit = units[i]
		var volley_u: bool = _volley_of(u.squad_id, vm) if fast else (u.squad_id > 0 and GameManager.squad_volley_mode(u.squad_id))
		# Новичок на крыше без залпа — первый выстрел со своей фазой
		if not volley_u and not _fire_cd.has(u):
			_fire_cd[u] = _rng.randf() * u._effective_cooldown()
		var cd: float = float(_fire_cd.get(u, 0.0)) - delta
		_fire_cd[u] = maxf(cd, 0.0)
		if volley_u:
			var st: Variant = by_sid.get(u.squad_id)
			var arr: Array
			if st == null:
				arr = [0, 0]
				by_sid[u.squad_id] = arr
			else:
				arr = st
			arr[0] += 1
			if cd <= 0.0:
				arr[1] += 1
	for sid in by_sid.keys():
		var arr: Array = by_sid[sid]
		var ready: bool = float(arr[1]) >= float(arr[0]) * GameManager.VOLLEY_READY_FRACTION
		var wait: float = float(_volley_wait.get(sid, 0.0))
		if not ready and arr[1] > 0:
			wait += delta
		if not ready and wait * 1000.0 < float(GameManager.VOLLEY_FORCE_MS):
			hold[sid] = true
		else:
			wait = 0.0
			if have_target:
				GameManager.squad_volley_prime(int(sid), _fire_target as Node3D)
		_volley_wait[sid] = wait
	for i in range(n):
		var u: Unit = units[i]
		# Снайпер: статус и отложенный выстрел ведёт модуль — сам он не тикает
		if u is Archer:
			(u as Archer).roof_tick(delta)
		if float(_fire_cd.get(u, 0.0)) > 0.0:
			continue
		if not have_target:
			continue
		if hold.has(u.squad_id):
			continue
		# Личная дальность с баффом: кто не достаёт — ждёт
		var reach: float = u.attack_range * mult + tpad
		if Vector2(tpos.x - hp.x, tpos.z - hp.z).length_squared() > reach * reach:
			continue
		u.global_position = fire_point(i)
		# Досягаемость выстрела (Archer._shot_reach) читает поправку на габарит
		# цели из поля бойца — у укрытого set_attack_target не зовётся, ставим сами
		u._target_pad = tpad
		# Огненные стрелы (узел 3a ветки башен): выстрел уходит в слой с пламенем
		GameManager.pj_fire = fire_fx
		u._on_attack_fired(_fire_target,
			(u._strike_damage() + u._upgrade_damage_bonus()) * dmg_k)
		GameManager.pj_fire = false
		shots_fired += 1
		_shoot_start(i)
		var cd_next: float = u._effective_cooldown()
		var volley_n: bool = _volley_of(u.squad_id, vm) if fast else (u.squad_id > 0 and GameManager.squad_volley_mode(u.squad_id))
		if not volley_n:
			cd_next *= _rng.randf_range(RAGGED_JITTER.x, RAGGED_JITTER.y)
		_fire_cd[u] = cd_next

## Режим залпа отряда с памятью на один такт (см. _tick_body)
func _volley_of(sid: int, memo: Dictionary) -> bool:
	if sid <= 0:
		return false
	var v: Variant = memo.get(sid)
	if v == null:
		v = GameManager.squad_volley_mode(sid)
		memo[sid] = v
	return bool(v)

# ─────────────────────────────────────────────────────────────────────────────
# УРОН ПО ЛУЧНИКУ НА КРЫШЕ
# ─────────────────────────────────────────────────────────────────────────────
## Кого накрыло: САМЫЙ ЗДОРОВЫЙ из видимых (иначе одна модель добивалась бы
## залпом, и «резервист встаёт на место» случалось бы вдесятеро реже).
## Второй элемент ответа — его место на площадке (индекс видимого)
func pick_hit_archer() -> Unit:
	return _pick_hit()[0]

func _pick_hit() -> Array:
	var best: Unit = null
	var best_hp: float = -1.0
	var best_i: int = 0
	var units: Array = roof_units()
	for i in range(mini(units.size(), cap)):
		var u: Unit = units[i]
		if u.current_health > best_hp:
			best_hp = u.current_health
			best = u
			best_i = i
	return [best, best_i]

## Куда падает труп У ПОДНОЖИЯ (ТЗ 19.09.2026, п. 3): ВРАССЫПНУЮ вокруг
## основания — по золотому углу от номера падения, радиус чуть шире рисунка
## с разбросом. Прежний веер «чуть в сторону от ворот» клал всех в одну точку
const FALL_SPREAD_MIN := 0.85
const FALL_SPREAD_MAX := 1.35
func corpse_spot(idx: int = 0) -> Vector3:
	var a: float = float(idx) * 2.39996323 + 0.7
	var t: float = fposmod(float(idx) * 0.61803398875, 1.0)
	var r: float = host.ring_radius() * lerpf(FALL_SPREAD_MIN, FALL_SPREAD_MAX, t)
	var p: Vector3 = host.global_position + Vector3(cos(a) * r, 0.0, sin(a) * r)
	return Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)

## Ложится ли павший НА КРЫШЕ (иначе падает к подножию). ТЗ 19.09.2026
## (Garrison Archers): ТРУПЫ ЗАЩИТНИКОВ ОСТАЮТСЯ НА ПЛОЩАДКЕ — все, а не
## каждый второй (прежнее чередование FALL_STAY_EVERY 2 — история; 1 = все)
const FALL_STAY_EVERY := 1
## ── РАЗВОРОТ ПО ЯВНОМУ ТЗ 29.09.2026 (третье письмо, п. 4) ────────────────
## «При обстреле вражеской башни находящиеся там лучники при смерти должны
## физически выпадать с башни на землю вокруг неё». true — все павшие
## падают к подножию врассыпную (corpse_spot); false — ТЗ 19.09: на площадке
const BODIES_FALL_FROM_ROOF := true

## ── ПАРАЛЛЕЛЬНЫЙ УРОН (ТЗ 19.09.2026, Parallel Damage Split) ─────────────
## Град стрел по укреплению бьёт ДВУМЯ РУСЛАМИ разом: здание получает свой
## полный урон (его списывает хозяин — Castle.take_damage), а защитники на
## крыше — те же стрелы со срезом укрытия GARRISON_COVER_FRAC (0.5×). Сюда
## приходит УЖЕ срезанная доля; кому она достаётся — самому здоровому из
## видимых (иначе одна модель добивалась бы залпом). false — на крыше никого
func absorb_ranged_hit(amount: float, attacker: Node) -> bool:
	var pick: Array = _pick_hit()
	var u: Unit = pick[0]
	if u == null:
		return false
	var idx: int = _fall_index
	_fall_index += 1
	var stay_on_roof: bool = (idx % FALL_STAY_EVERY) == 0 and not BODIES_FALL_FROM_ROOF
	var spot: Vector3
	if stay_on_roof:
		# Тело остаётся на площадке: точка ног его места, высота — крыши
		spot = host.to_global(slot_local(int(pick[1])))
	else:
		spot = corpse_spot(idx)
	u.garrisoned = false
	u.garrison_host = null
	u.global_position = spot
	u.corpse_ground_override = spot.y if stay_on_roof else -INF
	u.take_damage(amount, attacker)
	if not is_instance_valid(u):
		sync()
		return true
	if u.is_dead():
		_stick_arrow_into(u, spot)
		sync()
		return true
	u.corpse_ground_override = -INF
	u.garrisoned = false
	host.absorb_unit(u)
	sync()
	return true

func _stick_arrow_into(u: Unit, spot: Vector3) -> void:
	var body = u.corpse_ref()
	if body == null:
		return
	var dir: Vector3 = Vector3(0.0, -1.0, 0.2).normalized()
	if _OptR.projectile_core:
		# Стрела без узла (этап 3): слот слоя стрел прямо в тело
		var lay = GameManager.arrows_mm
		if not lay.ensure_layer(host.get_parent() as Node3D):
			return
		var slot: int = lay.acquire()
		if slot < 0:
			return
		if not GameManager.corpses.stick_arrows(body, lay.core_id, dir, false, slot,
				lay.quad_length()):
			GameManager.army.projectile_drop(lay.core_id, slot)
		return
	var from := spot + Vector3(0.0, 3.0, 0.0)
	var a: Node3D = GameManager.spawn_arrow(host.get_parent(), from, spot, 0.25,
		12.0, 0.0, 0.0, null, host.faction)
	if a == null:
		return
	GameManager.corpses.stick_arrows(body, a, dir)

# ─────────────────────────────────────────────────────────────────────────────
# ВЫГРУЗКА
# ─────────────────────────────────────────────────────────────────────────────
## Выпустить все стрелковые отряды с крыши (ПКМ пустым выделением или кнопка
## панели). Остальной гарнизон крепости (лазарет) не трогается
func release_all() -> bool:
	var ids: Array = []
	for rec in host.garrison:
		if bool((rec as Dictionary).get("roof", false)):
			ids.append(int((rec as Dictionary).get("sid", 0)))
	for sid in ids:
		host.release_garrison(int(sid))
	sync()
	return not ids.is_empty()
