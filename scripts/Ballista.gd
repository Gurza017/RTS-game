extends RefCounted
const _OptBW := preload("res://scripts/perf_config.gd")
## ═══════════════════════════════════════════════════════════════════════════
## БАЛЛИСТА НА БАШНЕ (ТЗ 05.11.2026, второе письмо, п. 8)
## ═══════════════════════════════════════════════════════════════════════════
## Тяжёлый арбалет («скорпион») на площадке башни ВМЕСТО лучников: хозяин —
## Tower.gd (установка, улучшения, запрет гарнизона), здесь — выбор цели,
## выстрел, полёт болта, линия поражения и картинка на крыше. По образцу
## RoofGarrison: RefCounted, узлы — дети хозяина, такт зовёт хозяин.
##
## ── ВЫСТРЕЛ ───────────────────────────────────────────────────────────────
## Цель — ближайший чужой боец в BALLISTA_RANGE (по сетке ядра, все чужие
## стороны), перевыбор раз в TOWER_RETARGET_SEC; туман не мешает (башня видит
## TOWER_VISION шире дальности). Прицел — с упреждением по real_velocity()
## (ARCHER_LEAD_* лучника). Жребий попадания — по дистанции (ballista_accuracy);
## промах кладёт точку в стороне на BALLISTA_MISS_R под случайным углом, и
## линия урона считается ТАМ ЖЕ: случайные жертвы промаха — честно.
##
## ── ЛИНИЯ ПОРАЖЕНИЯ ───────────────────────────────────────────────────────
## Точка удара + BALLISTA_CELLS_FWD клеток вперёд по ходу болта и
## BALLISTA_CELLS_BACK назад (клетка BALLISTA_CELL_M), полоса ±HALF_W. Всем
## чужим в полосе — доля запаса МИМО брони (take_frac_damage): обычным 100 %,
## крупным (snipe_one_shot() = false: тролль, туша, босс) — BALLISTA_GIANT_FRAC,
## то есть третье попадание добивает. Постройка в точке удара — урон стрелы
## лучника × BALLISTA_BUILDING_MULT.
##
## ── КАРТИНКА ──────────────────────────────────────────────────────────────
## Рисунок кодом (48 px, вид сверху под наклоном камеры), 16 направлений ×
## «заряжена/спущена»; поворот к цели плавный (угол догоняет), в покое
## медленно оглядывается. Глубина — как у часовых на крыше (якорь — подножие
## постройки, сдвиг ROOF_SORT_LIFT). Над крышей во время перезарядки —
## круговой прогресс (свой квад-билборд, перерисовка не чаще RING_HZ и только
## в кадре). Болт — свой лёгкий узел на время полёта (их мало: один на башню).
##
## Все сроки — игровые (хозяин отдаёт шаг GameClockStep), случайность — свой
## генератор (общий сеяный поток партии не сдвигается).

const _UCfgB := preload("res://scripts/unit_stats_config.gd")
const _BBUtilB := preload("res://scripts/BillboardUtil.gd")
const _RoofB := preload("res://scripts/RoofGarrison.gd")
const _GSB := preload("res://scripts/game_settings.gd")
const _UIAB := preload("res://scripts/UIAssets.gd")
const _TTechB := preload("res://scripts/defense/TowerTech.gd")

## ── РИСУНОК ─────────────────────────────────────────────────────────────────
const SPRITE_PX := 48
## Сторона квада, м: рисунок занимает ~2/3 стороны — баллиста во всю площадку
## (1.75 м читалась крошкой на настиле — оконный снимок qa_ballista/Shot)
const SPRITE_M := 2.5
## Число направлений рисунка (шаг 22.5°)
const DIRS := 16
## Сплющивание плана по вертикали экрана (наклон камеры)
const SQUASH := 0.62
## Центр поворота в рисунке (px) и пустое поле под опорой, доля стороны
const PIVOT := Vector2(24.0, 25.0)
const FOOT_PAD := 9.0 / 48.0
## Скорость доворота: доля оставшегося угла за секунду
const TURN_RATE := 5.0
## Стреляет, когда довернула до цели ближе этого угла (рад) или ждёт дольше AIM_WAIT_SEC
const AIM_TOL := 0.30
const AIM_WAIT_SEC := 0.8
## Покой: размах и период «оглядывания»
const IDLE_SWEEP := 0.9
const IDLE_PERIOD := 9.0
const IDLE_BASE := 0.55

## ── КРУГ ПЕРЕЗАРЯДКИ НАД КРЫШЕЙ ────────────────────────────────────────────
## ТЗ 13.11.2026 («Визуал защитной вышки»): круг вдвое меньше прежних 1.25 м
## и стоит НАД полоской жизни постройки, а не поверх неё; вид — тонкое кольцо
## с мягкой альфой на полупрозрачной тёмной подложке. Сдвиг от полоски — по
## оси «вверх» КАМЕРЫ (оба квада — билборды, мировая вертикаль на крутой
## камере сплющивается и круг снова наезжал бы на полоску)
const RING_PX := 48
const RING_M := 0.62
## Зазор между верхней кромкой рамки полоски и кругом, м экрана-плоскости
const RING_GAP := 0.07
## Запасной подъём над рисунком, если у хозяина нет точки полоски
const RING_LIFT := 0.55
const RING_HZ := 8.0

## ── БОЛТ ────────────────────────────────────────────────────────────────────
const BOLT_M := 1.6
## След удара: облачков по линии, размер и жизнь — белый лист следа снаряда
## (GroundFX.SHEET_TRACE, ТЗ 13.11.2026: белое — только у снарядов)
const DUST_SHEET := 7
const DUST_PUFFS := 3
const DUST_SIZE := 1.7
const DUST_LIFE := 0.55

var host: Node3D = null

## Счётчики (стенды и телеметрия)
var shots: int = 0
var hits: int = 0
var kills: int = 0
var last_hit: bool = false
var last_impact: Vector3 = Vector3.INF
var last_dir: Vector3 = Vector3.ZERO
var last_victims: Array = []

## Сколько секунд до готовности (0 — заряжена)
var reload_left: float = 0.0
var _reload_total: float = 1.0

var _target = null                  # сырая ссылка (правило 5)
var _retarget_t: float = 0.0
var _aim_wait: float = 0.0
var _aim_angle: float = IDLE_BASE   # угол ложа в плане (atan2(z, x)), рад
var _want_angle: float = IDLE_BASE
var _idle_t: float = 0.0
var _rng := RandomNumberGenerator.new()

var _sprite: MeshInstance3D = null
## ДВОЙНАЯ БАЛЛИСТА 3-Й СТУПЕНИ БАШНИ (ТЗ 18.12.2026, лист buildings_evo_final):
## второй рисунок рядом с первым, тот же меш и материал — поворот и заряд у
## обеих общие. Ручка perf_config.tower_twin_ballista
var _sprite2: MeshInstance3D = null
## ВТОРАЯ БАЛЛИСТА — САМА ПО СЕБЕ (ТЗ 19.12.2026, ручка twin_ballista_indep):
## своя цель (не та, что у первой, и не ближе TWIN_MIN_SEP к ней), свой
## разворот и свой рисунок. Стреляют ПО ОЧЕРЕДИ общим темпом перезарядки —
## урон башни в секунду прежний, меняется только кто и куда смотрит
var _mat2: ShaderMaterial = null
var _frame_key2: int = -1
var _aim2: float = PI - IDLE_BASE
var _want2: float = PI - IDLE_BASE
var _target2 = null                 # сырая ссылка (правило 5)
var _retarget2_t: float = 0.0
var _next_gun: int = 0
var _fire_gun: int = 0
var _last_gun: int = 0
var gun2_shots: int = 0

func indep() -> bool:
	return _OptBW.twin_ballista_indep and _mat2 != null and _sprite2 != null and is_instance_valid(_sprite2)

## Угол ложа второй баллисты (рад) и её цель — стендам
func aim_angle2() -> float:
	return _aim2

func target2():
	return _target2 if _target_ok(_target2) else null
const TWIN_LEVEL := 3
## Разнос двух баллист по горизонтали рисунка, доля SPRITE_M
const TWIN_SPREAD := 0.30
var _mat: ShaderMaterial = null
var _frame_key: int = -1
var _shown: bool = true
var _ring: MeshInstance3D = null
var _ring_img: Image = null
var _ring_tex: ImageTexture = null
var _ring_frac: float = -1.0
var _ring_next_ms: int = 0
var _ring_base: Vector3 = Vector3.ZERO  # точка полоски жизни (локально хозяина)
var _ring_up: float = 0.0               # подъём центра круга над ней, м
var ring_redraws: int = 0           # стендам: сколько раз перерисован круг
var _bolts: Array = []              # {node, from, to, k, dur, arc, dir, hit, dry}
var _pos_t: float = 0.0

## Рисунки направлений общие на все башни: [заряжена 0/1][направление]
static var _tex_cache: Array = []
static var _bolt_tex: ImageTexture = null

func setup(p_host: Node3D) -> void:
	host = p_host
	_rng.seed = (int(host.get_instance_id()) * 2246822519) & 0x7fffffff

## Стенду: сеять жребий точности
func seed_rng(s: int) -> void:
	_rng.seed = s

# ─────────────────────────────────────────────────────────────────────────────
# ТАКТ
# ─────────────────────────────────────────────────────────────────────────────
func enabled() -> bool:
	return _GSB.ballistae()

## dt — игровые секунды (GameClockStep хозяина)
func tick(dt: float, reload_sec: float) -> void:
	_tick_bolts(dt)
	var on: bool = enabled() and not host.is_dead()
	_set_shown(on)
	if not on:
		return
	_ensure_sprite()
	_pos_t -= dt
	if _pos_t <= 0.0:
		_pos_t = 1.0
		_place_nodes()
	reload_left = maxf(reload_left - dt, 0.0)
	_retarget_t -= dt
	if not _target_ok(_target):
		_target = null
		if _retarget_t <= 0.0:
			_retarget_t = _UCfgB.TOWER_RETARGET_SEC
			_target = _pick_target()
	if _target != null:
		var tp: Vector3 = (_target as Node3D).global_position
		var hp: Vector3 = host.global_position
		_want_angle = atan2(tp.z - hp.z, tp.x - hp.x)
		_idle_t = 0.0
	else:
		_idle_t += dt
		_want_angle = IDLE_BASE + sin(_idle_t * TAU / IDLE_PERIOD) * IDLE_SWEEP
	var diff: float = angle_difference(_aim_angle, _want_angle)
	var rate: float = TURN_RATE if _target != null else TURN_RATE * 0.25
	_aim_angle += diff * minf(rate * dt, 1.0)
	var ind: bool = indep()
	var t2n = null
	var diff2: float = 0.0
	if ind:
		_retarget2_t -= dt
		if _manual or _target == null:
			_target2 = null
		elif not _target_ok(_target2) or _target2 == _target:
			_target2 = null
			if _retarget2_t <= 0.0:
				_retarget2_t = _UCfgB.TOWER_RETARGET_SEC
				_target2 = _pick_second(_target as Node3D)
		t2n = _target2 if _target2 != null else _target
		if t2n != null:
			var tp2: Vector3 = (t2n as Node3D).global_position
			var hp2: Vector3 = host.global_position
			_want2 = atan2(tp2.z - hp2.z, tp2.x - hp2.x)
		else:
			_want2 = PI - IDLE_BASE - sin(_idle_t * TAU / IDLE_PERIOD) * IDLE_SWEEP
		diff2 = angle_difference(_aim2, _want2)
		_aim2 += diff2 * minf(rate * dt, 1.0)
	# ── ТУШИ И ТРОЛЛИ — ПЕРВЫМИ (ТЗ 11.11.2026) ─────────────────────────────
	# Арбалет бил ближайшего, то есть чаще всего пехоту. Перед выстрелом
	# (последняя секунда перезарядки и пока ждёт доворота) раз в
	# BALLISTA_GIANT_SCAN_SEC ищется крупная цель в дальности — один скан
	# сетки на вышку в секунду и только у заряженного арбалета; нет туш —
	# прежняя цель (ближайший)
	if _manual and (_target == null or _target != _manual_ref):
		_manual = false          # назначенная игроком цель выбыла — снова сама
	if reload_left <= _UCfgB.BALLISTA_GIANT_SCAN_SEC and _target != null and not _manual:
		_giant_t -= dt
		if _giant_t <= 0.0:
			_giant_t = _UCfgB.BALLISTA_GIANT_SCAN_SEC
			var cur := _target as Unit
			if cur == null or cur.snipe_one_shot():
				var gt: Node3D = _pick_giant()
				if gt != null:
					_target = gt
					giant_picks += 1
	if reload_left <= 0.0 and _target != null:
		_aim_wait += dt
		# Две баллисты стреляют по очереди: очередная — та, чей черёд
		var g: int = _next_gun if ind else 0
		var gd: float = diff2 if g == 1 else diff
		var gt = t2n if g == 1 and t2n != null else _target
		if absf(gd) <= AIM_TOL or _aim_wait >= AIM_WAIT_SEC:
			_aim_wait = 0.0
			_fire_gun = g
			fire_at(gt as Node3D, reload_sec)
			if g == 1:
				gun2_shots += 1
			# «Двойной заряд» (вкладка «Башни», tower_3b): второй болт — во
			# вторую цель, не ближе TWIN_MIN_SEP к первой; один скан на выстрел
			if _TTechB.twin_shot(host):
				var t2: Node3D = null
				if ind:
					# Второй болт — из другой баллисты по её цели
					var og = _target if g == 1 else _target2
					if og != gt and _target_ok(og):
						t2 = og as Node3D
				if t2 == null:
					t2 = _pick_second(gt as Node3D)
				if t2 != null:
					_fire_gun = (1 - g) if ind else 0
					fire_at(t2, reload_sec)
					twin_shots += 1
			_fire_gun = 0
			if ind:
				_next_gun = 1 - g
	_update_frame()
	_update_ring()

func _target_ok(t) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	var u := t as Unit
	if u == null or u.is_dead() or u.garrisoned or Constants.allied(int(host.faction), int(u.faction)):
		return false
	return _in_range(u.global_position)

func _in_range(p: Vector3) -> bool:
	var hp: Vector3 = host.global_position
	var r: float = _UCfgB.BALLISTA_RANGE
	return Vector2(p.x - hp.x, p.z - hp.z).length_squared() <= r * r

## Ближайший чужой боец в дальности — по сетке ядра, по всем чужим сторонам
func _pick_target() -> Node3D:
	var p: Vector3 = host.global_position
	var best: Node3D = null
	var best_d2: float = INF
	for f in Constants.other_factions(host.faction):
		var cand = GameManager.army.nearest_of_side(p.x, p.z, int(f), _UCfgB.BALLISTA_RANGE)
		if cand == null or not is_instance_valid(cand):
			continue
		var u := cand as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if GameManager.truce_tower_refuses(u):
			continue
		var q: Vector3 = u.global_position
		var d2: float = Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d2 < best_d2 and d2 <= _UCfgB.BALLISTA_RANGE * _UCfgB.BALLISTA_RANGE:
			best_d2 = d2
			best = u
	return best

## Вторая цель «Двойного заряда»: ближайший чужой в дальности, не ближе
## TWIN_MIN_SEP к первой (иначе второй болт лёг бы в ту же линию)
var twin_shots: int = 0
func _pick_second(first: Node3D) -> Node3D:
	if GameManager.unit_grid == null or first == null or not is_instance_valid(first):
		return null
	var p: Vector3 = host.global_position
	var fp: Vector3 = first.global_position
	var r: float = _UCfgB.BALLISTA_RANGE
	var sep2: float = _TTechB.TWIN_MIN_SEP * _TTechB.TWIN_MIN_SEP
	var best: Node3D = null
	var best_d2: float = r * r
	for raw in GameManager.unit_grid.query_radius(p, r):
		if raw == null or not is_instance_valid(raw) or raw == first:
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if Constants.allied(int(host.faction), int(u.faction)) or int(u.faction) == Constants.FACTION_NEUTRAL:
			continue
		if GameManager.truce_tower_refuses(u):
			continue
		var q: Vector3 = u.global_position
		if Vector2(q.x - fp.x, q.z - fp.z).length_squared() < sep2:
			continue
		var d2: float = Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d2 <= best_d2:
			best_d2 = d2
			best = u
	return best

## Ближайший КРУПНЫЙ чужой (тролль, туша, босс — snipe_one_shot() = false)
## в дальности; один скан сетки, зовётся не чаще BALLISTA_GIANT_SCAN_SEC
var _giant_t: float = 0.0
var giant_picks: int = 0
func _pick_giant() -> Node3D:
	if GameManager.unit_grid == null:
		return null
	var p: Vector3 = host.global_position
	var r: float = _UCfgB.BALLISTA_RANGE
	var best: Node3D = null
	var best_d2: float = r * r
	for raw in GameManager.unit_grid.query_radius(p, r):
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.garrisoned or u.snipe_one_shot():
			continue
		if Constants.allied(int(host.faction), int(u.faction)) or int(u.faction) == Constants.FACTION_NEUTRAL:
			continue
		var q: Vector3 = u.global_position
		var d2: float = Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d2 <= best_d2:
			best_d2 = d2
			best = u
	return best

## ── ЦЕЛЬ ОТ ИГРОКА (ТЗ 15.11.2026, п. 3-4: «башню можно навести вручную») ──
## Выделенная башня, ПКМ по врагу в дальности: арбалет берёт его и не меняет
## на тушу, пока цель жива и в дальности; потом — снова сам. Вне дальности —
## отказ (курсор над такой целью красный)
var _manual: bool = false
var _manual_ref = null
func order_target(t) -> bool:
	if not _target_ok(t):
		return false
	_target = t
	_manual = true
	_manual_ref = t
	return true

func has_target() -> bool:
	return _target_ok(_target)

# ─────────────────────────────────────────────────────────────────────────────
# ВЫСТРЕЛ
# ─────────────────────────────────────────────────────────────────────────────
## Точка вылета болта: над настилом, на высоте ложа
func fire_point() -> Vector3:
	var roof = host.get("_roof")
	var base: Vector3 = roof.platform_point() if roof != null else host.global_position
	return base + Vector3(0.0, SPRITE_M * 0.35, 0.1)

## Выстрел по цели. force: −1 — жребий, 1 — попадание, 0 — промах; instant —
## удар сразу, без полёта; dry — без урона (стенд считает жребий). Ответ — попал ли
func fire_at(target: Node3D, reload_sec: float, force: int = -1, instant: bool = false,
		dry: bool = false) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var hp: Vector3 = host.global_position
	var tp: Vector3 = target.global_position
	var d0: float = Vector2(tp.x - hp.x, tp.z - hp.z).length()
	var cfg_t: Vector2 = _UCfgB.BALLISTA_FLIGHT_SEC
	var dur: float = lerpf(cfg_t.x, cfg_t.y, clampf(d0 / _UCfgB.BALLISTA_RANGE, 0.0, 1.0))
	# Упреждение как у лучника: вынос по фактической скорости за время полёта
	var aim: Vector3 = tp
	var tu := target as Unit
	if tu != null and _UCfgB.ARCHER_LEAD_FACTOR > 0.0:
		var lead: Vector3 = tu.real_velocity() * (dur * _UCfgB.ARCHER_LEAD_FACTOR)
		var ll: float = lead.length()
		if ll > _UCfgB.ARCHER_LEAD_MAX:
			lead *= _UCfgB.ARCHER_LEAD_MAX / ll
		aim += Vector3(lead.x, 0.0, lead.z)
	var d_aim: float = Vector2(aim.x - hp.x, aim.z - hp.z).length()
	var hit: bool
	if force >= 0:
		hit = force == 1
	else:
		hit = _rng.randf() < _UCfgB.ballista_accuracy(d_aim)
	var impact: Vector3 = aim
	if not hit:
		var a: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(_UCfgB.BALLISTA_MISS_R.x, _UCfgB.BALLISTA_MISS_R.y)
		impact += Vector3(cos(a) * r, 0.0, sin(a) * r)
	impact.y = GameManager.get_terrain_height(impact.x, impact.z)
	var dir := Vector3(impact.x - hp.x, 0.0, impact.z - hp.z)
	if dir.length_squared() < 1e-4:
		dir = Vector3(aim.x - hp.x, 0.0, aim.z - hp.z)
	dir = dir.normalized() if dir.length_squared() > 1e-6 else Vector3(1, 0, 0)
	shots += 1
	if hit:
		hits += 1
	last_hit = hit
	last_impact = impact
	last_dir = dir
	_reload_total = maxf(reload_sec, 0.05)
	reload_left = _reload_total
	var gun2: bool = _fire_gun == 1 and indep()
	if gun2:
		_want2 = atan2(dir.z, dir.x)
	else:
		_want_angle = atan2(dir.z, dir.x)
	_last_gun = 1 if gun2 else 0
	var from: Vector3 = fire_point()
	# Болт вылетает из своей баллисты, а не из середины площадки
	if indep() and _sprite != null and is_instance_valid(_sprite):
		from.x += (_sprite2.position.x - _sprite.position.x) * (0.5 if gun2 else -0.5)
	# 01.12.2026: выстрел башни — два свиста вразнобой (ручка ballista_whoosh)
	AudioManager.play_3d("ballista_whoosh" if _OptBW.ballista_whoosh else "ballista_shot", from)
	# Сеть, этап 3: болт уходит клиентам картинкой (урон считает хост)
	if GameManager.net_tap and _OptBW.net_tower_fx and GameManager.net != null and not instant:
		GameManager.net.note_bolt(from, impact, dir, dur, int(host.get("faction")))
	if instant:
		if gun2:
			_aim2 = _want2
		else:
			_aim_angle = _want_angle
		_land(impact, dir, dry)
	else:
		_spawn_bolt(from, impact, dir, dur, dry)
	_update_frame()
	return hit

## Кто попадает в линию поражения от точки удара по направлению dir
func line_victims(impact: Vector3, dir: Vector3) -> Array:
	var out: Array = []
	var cell: float = _UCfgB.BALLISTA_CELL_M
	var f0: float = -(float(_UCfgB.BALLISTA_CELLS_BACK) + 0.5) * cell
	var f1: float = (float(_UCfgB.BALLISTA_CELLS_FWD) + 0.5) * cell
	var hw: float = _UCfgB.BALLISTA_LINE_HALF_W
	var mid: Vector3 = impact + dir * ((f0 + f1) * 0.5)
	var rad: float = (f1 - f0) * 0.5 + hw + 0.5
	if GameManager.unit_grid == null:
		return out
	for raw in GameManager.unit_grid.query_radius(mid, rad):
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if Constants.allied(int(host.faction), int(u.faction)) or int(u.faction) == Constants.FACTION_NEUTRAL:
			continue
		var q: Vector3 = u.global_position
		var rx: float = q.x - impact.x
		var rz: float = q.z - impact.z
		var t: float = rx * dir.x + rz * dir.z
		var perp: float = absf(rx * dir.z - rz * dir.x)
		if t >= f0 and t <= f1 and perp <= hw:
			out.append(u)
	# ── ПО ПЕХОТЕ БОЛТ ОГРАНИЧЕН (ТЗ 11.11.2026) ───────────────────────────
	# Линия в десять клеток снимала шеренгу за выстрел — вышки вытесняли
	# лучников. Крупные в линии — все, обычных — не больше
	# BALLISTA_INFANTRY_MAX, ближайшие к точке удара
	var cap: int = _TTechB.bolt_infantry_cap(host, _UCfgB.BALLISTA_INFANTRY_MAX)
	if cap > 0:
		var small: Array = []
		var keep: Array = []
		for v in out:
			if (v as Unit).snipe_one_shot():
				small.append(v)
			else:
				keep.append(v)
		if small.size() > cap:
			small.sort_custom(func(a, b):
				return (a as Unit).global_position.distance_squared_to(impact) < (b as Unit).global_position.distance_squared_to(impact))
			small.resize(cap)
		keep.append_array(small)
		out = keep
	return out

## Удар болта: линия урона, постройка, пыль, звук
func _land(impact: Vector3, dir: Vector3, dry: bool) -> void:
	last_victims = line_victims(impact, dir)
	if not dry:
		var atk: Node3D = host if is_instance_valid(host) and not host.is_queued_for_deletion() else null
		for raw in last_victims:
			if raw == null or not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u.is_dead():
				continue
			var frac: float = 1.0 if u.snipe_one_shot() else _TTechB.bolt_giant_frac(host, _UCfgB.BALLISTA_GIANT_FRAC)
			u.take_frac_damage(frac, atk)
			if u.is_dead():
				kills += 1
		_hit_building(impact, atk)
	AudioManager.play_3d("ballista_hit", impact)
	var fx = GameManager.ground_fx()
	if fx != null and fx.has_method("puff"):
		for i in range(DUST_PUFFS):
			var k: float = (float(i) - 0.5) * 1.6
			var p: Vector3 = impact + dir * k
			p.y = GameManager.get_terrain_height(p.x, p.z)
			fx.puff(DUST_SHEET, p, DUST_SIZE * (1.0 if i == 0 else 0.75), DUST_LIFE,
				Vector3(dir.x * 0.4, 0.55, dir.z * 0.4), 0.85)

func _hit_building(impact: Vector3, atk: Node3D) -> void:
	var tree: SceneTree = host.get_tree() if host.is_inside_tree() else null
	if tree == null:
		return
	var dmg: float = _UCfgB.stat("archer", "attack_damage", 10.0) * _UCfgB.BALLISTA_BUILDING_MULT 		* (1.0 + 0.25 * float(_TTechB.bolt_level(host)))
	for g in Constants.enemy_building_groups(host.faction):
		for n in tree.get_nodes_in_group(String(g)):
			if not is_instance_valid(n):
				continue
			var b := n as Building
			if b == null or b.is_dead() or Constants.allied(int(host.faction), int(b.faction)) \
					or int(b.faction) == Constants.FACTION_NEUTRAL:
				continue
			if b.arrow_hits(impact):
				b.take_damage(dmg, atk)
				return

# ─────────────────────────────────────────────────────────────────────────────
# БОЛТ В ПОЛЁТЕ
# ─────────────────────────────────────────────────────────────────────────────
func _spawn_bolt(from: Vector3, to: Vector3, dir: Vector3, dur: float, dry: bool) -> void:
	var parent: Node = host.get_parent()
	var node: MeshInstance3D = null
	if parent != null:
		node = MeshInstance3D.new()
		node.name = "BallistaBolt"
		var q := QuadMesh.new()
		q.size = Vector2(BOLT_M, BOLT_M * 0.3)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.albedo_texture = _bolt_texture()
		q.material = m
		node.mesh = q
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
		node.global_position = from
	var arc: float = Vector2(to.x - from.x, to.z - from.z).length() * _UCfgB.BALLISTA_ARC_FRAC
	_bolts.append({"node": node, "from": from, "to": to, "k": 0.0, "dur": maxf(dur, 0.05),
		"arc": arc, "dir": dir, "dry": dry})

func bolts_in_flight() -> int:
	return _bolts.size()

func _tick_bolts(dt: float) -> void:
	if _bolts.is_empty():
		return
	var cam: Camera3D = host.get_viewport().get_camera_3d() if host.is_inside_tree() else null
	for i in range(_bolts.size() - 1, -1, -1):
		var b: Dictionary = _bolts[i]
		var k: float = float(b["k"]) + dt / float(b["dur"])
		b["k"] = k
		var node = b["node"]
		if k >= 1.0:
			_bolts.remove_at(i)
			_free_node(node)
			_land(b["to"], b["dir"], bool(b["dry"]))
			continue
		if node == null or not is_instance_valid(node):
			continue
		var from: Vector3 = b["from"]
		var to: Vector3 = b["to"]
		var arc: float = float(b["arc"])
		var p: Vector3 = from.lerp(to, k) + Vector3(0.0, arc * 4.0 * k * (1.0 - k), 0.0)
		var v: Vector3 = (to - from) + Vector3(0.0, arc * 4.0 * (1.0 - 2.0 * k), 0.0)
		var x: Vector3 = v.normalized() if v.length_squared() > 1e-6 else Vector3(1, 0, 0)
		var tc := Vector3(0.0, 0.7, 0.7)
		if cam != null:
			tc = cam.global_position - p
		var z: Vector3 = tc - x * tc.dot(x)
		if z.length_squared() < 1e-6:
			z = Vector3(0, 1, 0).cross(x)
		z = z.normalized()
		var y: Vector3 = z.cross(x)
		(node as Node3D).global_transform = Transform3D(Basis(x, y, z), p)

func _free_node(node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var par: Node = (node as Node).get_parent()
	if par != null:
		par.remove_child(node)
	(node as Node).queue_free()

## Хозяин уходит со сцены: летящие болты — вместе с ним
func drop() -> void:
	# Только queue_free: из _exit_tree хозяина родитель занят снятием детей,
	# и remove_child там запрещён
	for b in _bolts:
		var node = (b as Dictionary)["node"]
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()
	_bolts.clear()

# ─────────────────────────────────────────────────────────────────────────────
# КАРТИНКА НА КРЫШЕ
# ─────────────────────────────────────────────────────────────────────────────
func sprite() -> MeshInstance3D:
	return _sprite

func ring_visible() -> bool:
	return _ring != null and is_instance_valid(_ring) and _ring.visible

## Угол ложа в плане (рад) — стендам
func aim_angle() -> float:
	return _aim_angle

func _set_shown(on: bool) -> void:
	if on == _shown:
		return
	_shown = on
	if _sprite != null and is_instance_valid(_sprite):
		_sprite.visible = on
	if _sprite2 != null and is_instance_valid(_sprite2):
		_sprite2.visible = on
	if _ring != null and is_instance_valid(_ring) and not on:
		_ring.visible = false

func _ensure_sprite() -> void:
	if _sprite != null and is_instance_valid(_sprite):
		return
	var tex: ImageTexture = _frame_tex(true, 0)
	var quad := QuadMesh.new()
	quad.size = Vector2(SPRITE_M, SPRITE_M)
	quad.material = _BBUtilB.make_building_material(tex, Color.WHITE, 0.5)
	_mat = quad.material as ShaderMaterial
	# Рисунок уже сплющен под наклон камеры — растяжение шейдера не нужно
	_mat.set_shader_parameter("v_stretch", 1.0)
	_mat.set_shader_parameter("depth_anchor_on", 1.0)
	_mat.set_shader_parameter("depth_push", -_RoofB.ROOF_SORT_LIFT)
	_sprite = MeshInstance3D.new()
	_sprite.name = "Ballista"
	_sprite.mesh = quad
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sprite.visible = _shown
	host.add_child(_sprite)
	_frame_key = -1
	_build_ring()
	_place_nodes()

## ── ОДИН АРБАЛЕТ 3-Й СТУПЕНИ (ТЗ 22.12.2026, ручка tower_l3_crossbow) ───────
## Рисунок набора Stronhold, 16 направлений × (разряжен, заряжен), кадр 128 px,
## ось поворота там же, где у рисунка кодом (PIVOT). Урон и темп — прежние
const CROSSBOW_SHEET := "res://assets/environment/stronghold/crossbow_dirs.png"
static var _xb_cache: Array = []
## Рисунок набора занимает в кадре меньше, чем нарисованный кодом, — квад крупнее
const CROSSBOW_K := 1.7

func crossbow() -> bool:
	return _OptBW.tower_l3_crossbow and not twin() and host != null \
		and int(host.get("fort_level")) >= TWIN_LEVEL and ResourceLoader.exists(CROSSBOW_SHEET)

static func _crossbow_tex(loaded: bool, k: int) -> Texture2D:
	if _xb_cache.is_empty():
		var img: Image = (load(CROSSBOW_SHEET) as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		var n: int = img.get_height() / 2
		for li in range(2):
			var row: Array = []
			for i in range(DIRS):
				row.append(ImageTexture.create_from_image(img.get_region(Rect2i(i * n, li * n, n, n))))
			_xb_cache.append(row)
	return (_xb_cache[1 if loaded else 0] as Array)[k]

func twin() -> bool:
	return _OptBW.tower_twin_ballista and host != null and int(host.get("fort_level")) >= TWIN_LEVEL

## Второй рисунок (стендам)
func sprite2() -> MeshInstance3D:
	return _sprite2 if _sprite2 != null and is_instance_valid(_sprite2) else null

func _sync_twin() -> void:
	var want: bool = twin()
	var have: bool = _sprite2 != null and is_instance_valid(_sprite2)
	if want and not have and _sprite != null and is_instance_valid(_sprite):
		_sprite2 = MeshInstance3D.new()
		_sprite2.name = "Ballista2"
		_sprite2.mesh = _sprite.mesh
		if _OptBW.twin_ballista_indep:
			# Свой квад и свой материал: вторая баллиста показывает СВОЙ кадр
			var q2: QuadMesh = (_sprite.mesh as QuadMesh).duplicate() as QuadMesh
			q2.material = (_sprite.mesh as QuadMesh).material.duplicate()
			_mat2 = q2.material as ShaderMaterial
			_sprite2.mesh = q2
			_frame_key2 = -1
		_sprite2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sprite2.visible = _shown
		host.add_child(_sprite2)
	elif not want and have:
		host.remove_child(_sprite2)
		_sprite2.queue_free()
		_sprite2 = null
		_mat2 = null
		_target2 = null

## Место на настиле: центр площадки (место 0 гарнизона крыши)
func _place_nodes() -> void:
	if _sprite == null or not is_instance_valid(_sprite):
		return
	_sync_twin()
	var roof = host.get("_roof")
	var feet: Vector3 = roof.slot_local(0) if roof != null else Vector3(0.0, 4.0, 0.1)
	# Новый рисунок: баллиста — в середине настила своей ступени
	var on_deck: bool = roof != null and roof.has_method("has_deck") and roof.has_deck()
	var sm: float = SPRITE_M * (CROSSBOW_K if crossbow() else 1.0)
	var qm := _sprite.mesh as QuadMesh
	if qm != null and not is_equal_approx(qm.size.x, sm):
		qm.size = Vector2(sm, sm)
	var pad: float = sm * FOOT_PAD
	if on_deck:
		feet = roof.deck_mid_local()
		# В середину настила встаёт ОСЬ ПОВОРОТА ложа (PIVOT кадра), а не низ
		# опоры; квад баллисты шейдером не растянут (v_stretch = 1)
		pad = sm * (1.0 - PIVOT.y / 48.0)
	_sprite.position = Vector3(feet.x, feet.y - pad + sm * 0.5, feet.z + 0.02)
	if _sprite2 != null and is_instance_valid(_sprite2):
		var dx: float = SPRITE_M * TWIN_SPREAD
		if on_deck:
			dx = minf(dx, roof.deck_half_w() * 0.48)
		_sprite2.position = _sprite.position + Vector3(dx, 0.0, 0.0)
		_sprite.position.x -= dx
	if _mat != null:
		_mat.set_shader_parameter("depth_anchor", host.global_position
			+ Vector3(float(host.get("_draw_cx")), 0.0, float(host.get("_draw_z"))))
	if _mat2 != null:
		_mat2.set_shader_parameter("depth_anchor", host.global_position
			+ Vector3(float(host.get("_draw_cx")), 0.0, float(host.get("_draw_z"))))
	if _ring != null and is_instance_valid(_ring):
		if host.has_method("hp_bar_local_pos"):
			# Опора — точка полоски жизни; подъём над ней — в _ring_follow_cam
			_ring_base = host.call("hp_bar_local_pos")
			_ring_up = _bar_half_h() + RING_GAP + RING_M * 0.5
		else:
			var top: float = float(host.get("_draw_top_y"))
			if top <= 0.0:
				top = feet.y + SPRITE_M
			_ring_base = Vector3(feet.x, maxf(top, feet.y + SPRITE_M) + RING_LIFT, feet.z)
			_ring_up = 0.0
		_ring.position = _ring_base + Vector3(0.0, _ring_up, 0.0)

## Половина высоты рамки полоски жизни постройки (м): заливка × доля рамки
func _bar_half_h() -> float:
	var share: float = _UIAB.bar_fill_share("BigBar_Base", "BigBar_Fill")
	return Building.HP_BAR_THICKNESS / maxf(share, 0.05) * 0.5

## Круг — над полоской по оси «вверх» камеры: на экране зазор один и тот же
## при любом наклоне и зуме
func _ring_follow_cam(cam: Camera3D) -> void:
	if cam == null or _ring_up <= 0.0:
		return
	var up: Vector3 = cam.global_transform.basis.y.normalized()
	_ring.global_position = host.global_transform * _ring_base + up * _ring_up

## Угол ложа на экране: план поворачивается вместе с камерой
func _screen_angle(world_a: float) -> float:
	var d := Vector3(cos(world_a), 0.0, sin(world_a))
	var cam: Camera3D = host.get_viewport().get_camera_3d() if host.is_inside_tree() else null
	if cam == null:
		return world_a
	var bx: Vector3 = cam.global_transform.basis.x
	var bz: Vector3 = cam.global_transform.basis.z
	var right := Vector2(bx.x, bx.z)
	var toward := Vector2(bz.x, bz.z)
	if right.length_squared() < 1e-6 or toward.length_squared() < 1e-6:
		return world_a
	right = right.normalized()
	toward = toward.normalized()
	return atan2(d.x * toward.x + d.z * toward.y, d.x * right.x + d.z * right.y)

func _update_frame() -> void:
	if _mat == null:
		return
	var sa: float = _screen_angle(_aim_angle)
	var k: int = int(round(fposmod(sa, TAU) / TAU * float(DIRS))) % DIRS
	var loaded: bool = reload_left <= 0.0 or reload_left < _reload_total * 0.35
	var ind: bool = indep()
	# У пары разряжена та, что стреляла последней; вторая стоит заряженной
	var loaded1: bool = loaded or (ind and _last_gun != 0)
	var xb: bool = crossbow()
	var key: int = k + (DIRS if loaded1 else 0) + (DIRS * 2 if xb else 0)
	if key != _frame_key:
		_frame_key = key
		_mat.set_shader_parameter("albedo_tex", _crossbow_tex(loaded1, k) if xb else _frame_tex(loaded1, k))
	if _mat2 != null:
		var sa2: float = _screen_angle(_aim2 if ind else _aim_angle)
		var k2: int = int(round(fposmod(sa2, TAU) / TAU * float(DIRS))) % DIRS
		var loaded2: bool = (loaded or _last_gun != 1) if ind else loaded
		var key2: int = k2 + (DIRS if loaded2 else 0)
		if key2 != _frame_key2:
			_frame_key2 = key2
			_mat2.set_shader_parameter("albedo_tex", _frame_tex(loaded2, k2))

## Номер кадра рисунка (стендам: поворот виден по нему)
func frame_dir2() -> int:
	return _frame_key2 % DIRS if _frame_key2 >= 0 else -1

func frame_dir() -> int:
	return _frame_key % DIRS if _frame_key >= 0 else -1

# ── КРУГ ПЕРЕЗАРЯДКИ ─────────────────────────────────────────────────────────
func _build_ring() -> void:
	_ring_img = Image.create(RING_PX, RING_PX, false, Image.FORMAT_RGBA8)
	_ring_img.fill(Color(0, 0, 0, 0))
	_ring_tex = ImageTexture.create_from_image(_ring_img)
	var q := QuadMesh.new()
	q.size = Vector2(RING_M, RING_M)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = 10
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	m.albedo_texture = _ring_tex
	q.material = m
	_ring = MeshInstance3D.new()
	_ring.name = "BallistaReload"
	_ring.mesh = q
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	host.add_child(_ring)
	_ring_frac = -1.0

func _update_ring() -> void:
	if _ring == null or not is_instance_valid(_ring):
		return
	var busy: bool = reload_left > 0.0
	if _ring.visible != busy:
		_ring.visible = busy
	if not busy:
		return
	var cam: Camera3D = host.get_viewport().get_camera_3d() if host.is_inside_tree() else null
	_ring_follow_cam(cam)
	var frac: float = clampf(1.0 - reload_left / maxf(_reload_total, 0.05), 0.0, 1.0)
	var now: int = Time.get_ticks_msec()
	if now < _ring_next_ms or absf(frac - _ring_frac) < 0.01:
		return
	# Только в кадре: вне экрана перерисовывать нечего
	if cam != null and not cam.is_position_in_frustum(_ring.global_position):
		return
	_ring_next_ms = now + int(1000.0 / RING_HZ)
	_ring_frac = frac
	_draw_ring(frac)

func _draw_ring(frac: float) -> void:
	# Аккуратный таймер (ТЗ 13.11.2026): полупрозрачная тёмная подложка,
	# тусклая дорожка кольца и тонкая золотая дуга выполненной доли от
	# «двенадцати часов» по часовой стрелке; под дугой — едва заметный сектор.
	# Края сглажены по расстоянию (линейная фильтрация квада доводит остальное)
	var n := RING_PX
	var c: float = float(n) * 0.5
	var r_out: float = c - 1.5           # внешняя кромка кольца, px
	var r_in: float = r_out * 0.70       # внутренняя кромка кольца
	var a_done: float = TAU * frac
	var base := Color(0.06, 0.05, 0.04, 0.50)   # подложка
	var track := Color(0.55, 0.44, 0.30, 0.45)  # дорожка кольца (тон рамки полоски)
	var gold := Color(1.0, 0.84, 0.38, 0.92)    # дуга
	var wedge := Color(1.0, 0.84, 0.38, 0.16)   # сектор под дугой
	var edge := Color(0.04, 0.03, 0.02, 0.55)   # тонкая обводка
	for y in range(n):
		for x in range(n):
			var dx: float = float(x) + 0.5 - c
			var dy: float = float(y) + 0.5 - c
			var d: float = sqrt(dx * dx + dy * dy)
			# Покрытие пикселя диском (сглаженная кромка в 1 px)
			var cov: float = clampf(r_out + 1.0 - d, 0.0, 1.0)
			if cov <= 0.0:
				_ring_img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var a: float = fposmod(atan2(dx, -dy), TAU)
			var done: bool = a <= a_done and frac > 0.0
			var col: Color = base
			if done and d < r_in:
				col = base.blend(wedge)
			# Доля кольца в пикселе (мягкие края дорожки)
			var ring_k: float = clampf(d - r_in + 0.5, 0.0, 1.0) * clampf(r_out - 0.5 - d + 0.5, 0.0, 1.0)
			if ring_k > 0.0:
				var rc: Color = gold if done else track
				col = col.lerp(rc, ring_k)
			# Тонкая обводка по внешней кромке
			if d > r_out - 0.8:
				col = col.lerp(edge, clampf(d - (r_out - 0.8), 0.0, 1.0))
			col.a *= cov
			_ring_img.set_pixel(x, y, col)
	_ring_tex.update(_ring_img)
	ring_redraws += 1

# ── РИСУНОК КОДОМ ─────────────────────────────────────────────────────────────
## Палитра Tiny Swords: тёплое дерево и холодный металл, тёмная обводка
const C_WOOD := Color(0.74, 0.52, 0.31)
const C_WOOD_M := Color(0.58, 0.38, 0.21)
const C_WOOD_D := Color(0.39, 0.24, 0.13)
const C_IRON := Color(0.70, 0.72, 0.77)
const C_IRON_D := Color(0.43, 0.45, 0.51)
const C_STRING := Color(0.93, 0.88, 0.74)
const C_LINE := Color(0.11, 0.07, 0.05)

## Рисунки направлений и болт — под экраном загрузки (Main.start_game, ручка
## art_prewarm): в миг первого выстрела это был кадр 104-112 мс (партии 22.11)
static func prewarm() -> void:
	_frame_tex(true, 0)
	if _OptBW.tower_l3_crossbow and ResourceLoader.exists(CROSSBOW_SHEET):
		_crossbow_tex(true, 0)
	_bolt_texture()

static func _frame_tex(loaded: bool, k: int) -> ImageTexture:
	if _tex_cache.is_empty():
		for li in range(2):
			var row: Array = []
			for i in range(DIRS):
				row.append(ImageTexture.create_from_image(_draw_ballista(TAU * float(i) / float(DIRS), li == 1)))
			_tex_cache.append(row)
	return (_tex_cache[1 if loaded else 0] as Array)[k]

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)

## Баллиста под углом ang (экранный план: x вправо, z к камере). Ложе вдоль
## направления, лук поперёк у переднего конца, ворот сзади, болт в жёлобе
static func _draw_ballista(ang: float, loaded: bool) -> Image:
	var hd: bool = _OptBW.ballista_hd
	var ss: float = 2.0 if hd else 1.0          # пикселей рисунка на единицу плана
	var zoom: float = 1.12 if hd else 1.0        # крупнее вокруг оси поворота
	var n := int(float(SPRITE_PX) * ss)
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var dx: float = cos(ang)
	var dz: float = sin(ang)
	var arm_t: float = 1.9 if hd else 1.5
	var str_t: float = 0.75 if hd else 0.6
	var tip_l := Vector2(4.0, -14.5)       # (вдоль, поперёк) концов плеч
	var tip_r := Vector2(4.0, 14.5)
	var nut := Vector2(-5.0, 0.0) if loaded else Vector2(4.6, 0.0)
	for y in range(n):
		for x in range(n):
			var u: float = (float(x) + 0.5) / ss - PIVOT.x
			var vy: float = (float(y) + 0.5) / ss - PIVOT.y
			var w: float = vy / SQUASH
			var along: float = (u * dx + w * dz) / zoom
			var across: float = (-u * dz + w * dx) / zoom
			var col := Color(0, 0, 0, 0)
			# Опора: тумба под поворотным кругом (не вращается)
			if vy >= 0.0 and vy <= 14.0 and absf(u) <= 4.0 - vy * 0.08:
				col = C_WOOD_D if absf(u) > 2.6 else C_WOOD_M
				if int(vy) % 5 == 2:
					col = C_IRON_D
			if u * u + w * w <= 7.5 * 7.5:
				col = C_IRON_D if u * u + w * w > 5.8 * 5.8 else C_WOOD_D
			# Ворот сзади ложа
			if along >= -14.0 and along <= -10.5 and absf(across) <= 4.6:
				col = C_IRON if across < 0.0 else C_IRON_D
			# Ложе
			if along >= -12.0 and along <= 13.5 and absf(across) <= 2.4:
				col = C_WOOD if across < -0.6 else (C_WOOD_M if across < 1.2 else C_WOOD_D)
				if absf(along - 5.0) < 1.0 or absf(along + 7.0) < 0.8:
					col = C_IRON_D
			# Плечи лука: дуга, выгнутая вперёд
			var arm_c: float = 8.0 - 0.0186 * across * across
			if absf(across) <= 15.0 and absf(along - arm_c) <= arm_t:
				col = C_IRON if absf(across) > 11.5 else (C_WOOD_M if across < 0.0 else C_WOOD_D)
			# Тетива: от концов плеч к замку (заряжена) или натянута прямо
			var pp := Vector2(along, across)
			if _seg_dist(pp, tip_l, nut) <= str_t or _seg_dist(pp, tip_r, nut) <= str_t:
				col = C_STRING
			# Болт в жёлобе
			if loaded and absf(across) <= 0.75 and along >= -5.0 and along <= 17.5:
				col = C_IRON if along > 14.0 else C_WOOD
			if col.a > 0.0:
				img.set_pixel(x, y, col)
	# Обводка: пустой пиксель рядом с рисунком
	var src := img.duplicate() as Image
	for y in range(n):
		for x in range(n):
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n and src.get_pixelv(q).a > 0.0:
					img.set_pixel(x, y, C_LINE)
					break
	return img

## Болт в полёте: 40×10, древко, кованый наконечник, три пера
static func _bolt_texture() -> ImageTexture:
	if _bolt_tex != null:
		return _bolt_tex
	var w := 40
	var h := 10
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cy: float = float(h) * 0.5
	for y in range(h):
		for x in range(w):
			var fy: float = float(y) + 0.5 - cy
			var col := Color(0, 0, 0, 0)
			if x >= 5 and x <= 33 and absf(fy) <= 1.0:
				col = C_WOOD if fy < 0.0 else C_WOOD_M
			if x >= 31:
				var half: float = float(39 - x) * 0.5
				if absf(fy) <= maxf(half, 0.5):
					col = C_IRON if fy < 0.0 else C_IRON_D
			if x <= 9 and absf(fy) <= 1.0 + float(9 - x) * 0.35 and absf(fy) >= 0.9:
				col = Color(0.86, 0.30, 0.22) if fy < 0.0 else Color(0.62, 0.18, 0.13)
			if col.a > 0.0:
				img.set_pixel(x, y, col)
	var src := img.duplicate() as Image
	for y in range(h):
		for x in range(w):
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and src.get_pixelv(q).a > 0.0:
					img.set_pixel(x, y, C_LINE)
					break
	_bolt_tex = ImageTexture.create_from_image(img)
	return _bolt_tex
