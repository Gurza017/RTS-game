extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## БЛОК КРАСНОЙ ВОЛНЫ (ТЗ 20.11.2026, четвёртое письмо, п. 3, ручка
## perf_config.red_front_block)
## ═══════════════════════════════════════════════════════════════════════════
## «Красный должен строить войска в формацию/кирпич и двигаться формацией, а не
## как сброд вперемешку. Штаб задаёт общий центр/направление движения блоку, а
## при наличии целей раскидывает их.»
##
## Прежде у волны каждая точка считалась от цели штурма (ближайший боец игрока
## или база) сдвигом рода по глубине и номером в ряду, точка цели гуляла вслед за
## армией игрока, и отряды шли к своим точкам каждый своим темпом — толпой.
## Теперь места — кирпич вокруг ОДНОГО якоря с ОДНИМ курсом:
##   • первая линия — копейщики в центре, мечники/рыцари (warrior, swordsman и
##     прочая пехота) по её флангам, по ширине не больше RED_BLOCK_WIDTH; лишние —
##     следующей линией за ней;
##   • лучники — линией за пехотой; катапульты, монахи и прочие — за лучниками;
##   • конница — крыльями у краёв первой линии.
## Якорь и курс задаёт штаб: на марше — точка привала RedMarch (ноги и брод — его),
## у цели — точка цели; курс замерзает и меняется только поворотом больше
## RED_BLOCK_TURN_DEG. Отряд в линии держит своё место между тактами: ряд и
## порядок по фронту — от прежнего места (blk_row/blk_lat), а не от номера в списке.
## Цели при контакте раздают план отряда и штаб (_red_hq_tick, приоритеты родов).

const _AICfg := preload("res://scripts/ai_start_army_limit.gd")

var ai = null                    # EnemyAI
var face: Vector3 = Vector3.ZERO  # замороженный курс блока у цели
var layouts: int = 0              # стендам: сколько раз разложен блок
var last_slots: Dictionary = {}   # sid → [точка, курс] последней раскладки (стендам)

var anchor_at: Vector3 = Vector3.INF  # замороженный якорь блока у цели

func reset() -> void:
	face = Vector3.ZERO
	anchor_at = Vector3.INF
	last_slots = {}

## Якорь у цели с гистерезисом: цель штурма идёт за ближайшим бойцом игрока и
## гуляет на метры каждый такт — блок переносится, только когда она ушла
## дальше RED_BLOCK_ANCHOR_EPS (иначе весь кирпич получал «сдвиг точки 10-16 м»)
func steady_anchor(p: Vector3) -> Vector3:
	if anchor_at == Vector3.INF or Vector2(p.x - anchor_at.x, p.z - anchor_at.z).length() > _AICfg.RED_BLOCK_ANCHOR_EPS:
		anchor_at = p
	return anchor_at

## Курс у цели с гистерезисом: новый — только при повороте больше порога
func steady_face(course: Vector3) -> Vector3:
	var c := Vector3(course.x, 0.0, course.z)
	if c.length() < 0.01:
		return face if face != Vector3.ZERO else Vector3.FORWARD
	c = c.normalized()
	if face == Vector3.ZERO or face.dot(c) < cos(deg_to_rad(_AICfg.RED_BLOCK_TURN_DEG)):
		face = c
	return face

static func _kind(uid: String) -> int:
	# 0 — копья, 1 — прочая пехота (фланги первой линии), 2 — стрелки,
	# 3 — конница, 4 — тыл (катапульта, монах)
	match uid:
		"spearman", "goblin_spearman":
			return 0
		"archer":
			return 2
		"horseman", "goblin_rider":
			return 3
		"catapult", "monk":
			return 4
	return 1

## plan — [sq, tgt, uid]; e[1] каждой записи заменяется местом в блоке
func layout(plan: Array, anchor: Vector3, bface: Vector3) -> void:
	if plan.is_empty():
		return
	var fc := Vector3(bface.x, 0.0, bface.z)
	fc = Vector3.FORWARD if fc.length() < 0.01 else fc.normalized()
	var right := Vector3(-fc.z, 0.0, fc.x)
	var groups: Array = [[], [], [], [], []]
	for e in plan:
		(groups[_kind(String(e[2]))] as Array).append(e)
	# Порядок внутри рода — по прежнему месту в блоке, иначе по положению
	for g in groups:
		var ga: Array = g
		var keyed: Array = []
		for e2 in ga:
			var sq: Dictionary = e2[0]
			var row0: int = int(sq.get("blk_row", 99))
			var lat0: float
			if sq.has("blk_lat"):
				lat0 = float(sq["blk_lat"])
			else:
				var c: Vector3 = ai._squad_centroid(sq["members"])
				lat0 = (c.x - anchor.x) * right.x + (c.z - anchor.z) * right.z
			keyed.append([row0, lat0, e2])
		keyed.sort_custom(func(a, b): return int(a[0]) < int(b[0]) or (int(a[0]) == int(b[0]) and float(a[1]) < float(b[1])))
		ga.clear()
		for k in keyed:
			ga.append(k[2])
	var spears: Array = groups[0]
	var assault: Array = groups[1]
	var max_w: float = _AICfg.RED_BLOCK_WIDTH
	var depth := 0.0
	var row_i := 0
	var front_half := 0.0
	var front_depth := 0.0
	var si := 0
	var ai_i := 0
	# ── Пехота: линии, копья в центре, ударная пехота по флангам ──────────
	while si < spears.size() or ai_i < assault.size():
		var row_s: Array = []
		var row_l: Array = []
		var row_r: Array = []
		var w := 0.0
		# Фланги: до двух отрядов ударной пехоты на линию (по одному с края)
		var fl_n: int = mini(assault.size() - ai_i, 2)
		var fl_w := 0.0
		for f in range(fl_n):
			fl_w += _w(assault[ai_i + f])
		while si < spears.size() and (row_s.is_empty() or w + _w(spears[si]) + fl_w <= max_w):
			row_s.append(spears[si])
			w += _w(spears[si])
			si += 1
		if not row_s.is_empty():
			for _f in range(fl_n):
				if row_l.size() <= row_r.size():
					row_l.append(assault[ai_i])
				else:
					row_r.append(assault[ai_i])
				w += _w(assault[ai_i])
				ai_i += 1
		else:
			# Без копий линия — вся из ударной пехоты
			while ai_i < assault.size() and ((row_l.is_empty() and row_r.is_empty()) or w + _w(assault[ai_i]) <= max_w):
				if row_l.size() <= row_r.size():
					row_l.append(assault[ai_i])
				else:
					row_r.append(assault[ai_i])
				w += _w(assault[ai_i])
				ai_i += 1
		# Слева направо: левый фланг (крайний — дальше), копья, правый фланг
		row_l.reverse()
		var row: Array = row_l + row_s + row_r
		var rd: float = _place_row(row, anchor, fc, right, depth, row_i)
		if row_i == 0:
			front_half = w * 0.5
			front_depth = rd
		depth += rd + _AICfg.RG_ROW_GAP
		row_i += 1
	# ── Стрелки и тыл — линиями за пехотой ───────────────────────────────
	for gk in [2, 4]:
		var lst: Array = groups[gk]
		var k := 0
		while k < lst.size():
			var row2: Array = []
			var w2 := 0.0
			while k < lst.size() and (row2.is_empty() or w2 + _w(lst[k]) <= max_w):
				row2.append(lst[k])
				w2 += _w(lst[k])
				k += 1
			var rd2: float = _place_row(row2, anchor, fc, right, depth, row_i)
			depth += rd2 + _AICfg.RG_ROW_GAP
			row_i += 1
	# ── Конница — крыльями у краёв первой линии ─────────────────────────
	var cav: Array = groups[3]
	var out_l: float = front_half
	var out_r: float = front_half
	for ci in range(cav.size()):
		var e3: Array = cav[ci]
		var cw: float = _w(e3)
		var left: bool = ci % 2 == 0
		# Сторона крыла — прежняя (ТЗ 21.11.2026, red_block_cav_side): по чётности
		# номера отряд конницы перебегал с фланга на фланг на 80+ м при смене состава
		if preload("res://scripts/perf_config.gd").red_block_cav_side:
			var sq3: Dictionary = e3[0]
			if sq3.has("blk_lat") and int(sq3.get("blk_row", -1)) == 0:
				left = float(sq3["blk_lat"]) < 0.0
			else:
				left = out_l <= out_r
		var lat: float
		if left:
			lat = -(out_l + cw * 0.5)
			out_l += cw
		else:
			lat = out_r + cw * 0.5
			out_r += cw
		var p: Vector3 = anchor + right * lat - fc * (front_depth * 0.5)
		_put(e3, p, fc, lat, 0)
	layouts += 1

## Ширина места отряда по фронту (ширина отряда + просвет)
func _w(e: Array) -> float:
	return ai._screen_step_for(String(e[2]))

## Глубина отряда, м
func _d(e: Array) -> float:
	var sq: Dictionary = e[0]
	var uid: String = String(e[2])
	var n: int = maxi((sq["members"] as Array).size(), 1)
	var cols: int = ai._squad_cols(uid, n)
	var rows: int = int(ceil(float(n) / float(maxi(cols, 1))))
	return float(rows) * ai._squad_spacing(uid)

## Линия отрядов по центру, на глубине depth за якорем; возвращает глубину линии
func _place_row(row: Array, anchor: Vector3, fc: Vector3, right: Vector3, depth: float, row_i: int) -> float:
	var total := 0.0
	for e in row:
		total += _w(e)
	var x: float = -total * 0.5
	var rd := 0.0
	for e2 in row:
		var w: float = _w(e2)
		var lat: float = x + w * 0.5
		x += w
		_put(e2, anchor + right * lat - fc * depth, fc, lat, row_i)
		rd = maxf(rd, _d(e2))
	return rd

func _put(e: Array, p: Vector3, fc: Vector3, lat: float, row_i: int) -> void:
	var q: Vector3 = GameManager.slot_open(GameManager.land_target(p))
	e[1] = q
	var sq: Dictionary = e[0]
	sq["blk_lat"] = lat
	sq["blk_row"] = row_i
	sq["blk_face"] = fc
	var sid: int = ai._sid_of(sq)
	if sid > 0:
		last_slots[sid] = [q, fc]
