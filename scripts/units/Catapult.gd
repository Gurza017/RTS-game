extends Unit
## ═══════════════════════════════════════════════════════════════════════════
## КАТАПУЛЬТА — ОСАДНОЕ ОРУДИЕ (ТЗ 09.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Стрелок по устройству (attack_range > RANGED_ATTACK_MIN — весь путь
## стрелка в Unit: подход на дальность, «не преследует», держит место при
## авто-агро), но выстрел свой: вместо стрелы — каменное ядро
## (CatapultStone) по дуге, урон ПО ПЛОЩАДИ в точке падения и ×building_mult
## по постройкам. Урон на ударе не списывается (_damage_on_strike = false),
## его несёт ядро.
##
## Лента: покой и ход — «с камнем» (IdleWithStone / MoveWithStone), бросок —
## FireStone (9 кадров); ядро вылетает на кадре броска (RELEASE_SEC) — паузу
## отсчитывает само ядро, орудию таймер в тике не нужен (дрёма перезарядки
## в ядре армии GDScript-тик пропускает, и таймер в нём мог бы опоздать).
## ПЕРЕЗАРЯДКА (ТЗ 09.11.2026, согласовано): после броска орудие стоит с
## пустой ложкой (Idle), за LOAD_SEC до готовности — лента зарядки
## (LoadStone) со скрипом ворота, затем снова «с камнем». Сроки — таймеры
## дерева в физическом такте (идут с ускорением игры, стоят на паузе).
## Обзор — пехотный (vision_override), а не от дальности 34 м
##
## Ближе min_range не стреляет: ядро уходит через голову. Своих не задевает.
## Числа — unit_stats_config.STATS.catapult, читаются один раз при рождении
##
## ── ПОВОРОТ КОРПУСА (ТЗ 11.11.2026) ──────────────────────────────────────
## Орудие нарисовано ОДНИМ ракурсом (вид сверху-сбоку, ядро летит из листа
## влево-вверх, FIRE_DIR_DEG), и зеркало «влево/вправо» пехоты ему не годится:
## стоящая катапульта держала старый знак зеркала и бросала «за спину».
## Теперь корпус ПОВОРАЧИВАЕТСЯ в плоскости билборда на любой угол: куда
## едет — туда смотрит, по цели — доворачивает. Угол живёт в базисе слота
## общей отрисовки (ArmyCore.RowTurn → шейдер mm_unit_sprite), зеркала у
## строки нет. ЖЁСТКОЕ ПРАВИЛО: бросок — только лицом к цели. Если корпус
## смотрит не туда, выстрел ждёт доворота (TURN_RATE), и лишь потом идут
## лента FireStone и ядро; кулдаун уже взведён Unit, второго броска нет

const _Art := preload("res://scripts/units/NewUnitArt.gd")
const _StoneScript := preload("res://scripts/units/CatapultStone.gd")
const _PerfC := preload("res://scripts/perf_config.gd")

## Кадр 256 px, орудие в нём 142 px; при 0.0150 — 2.1 м в высоту и ширину
const PIXEL_SIZE := 0.0150
const BODY_SCALE := 2.0
## Ядро покидает ложку на 5-м кадре ленты броска (100 мс на кадр)
const RELEASE_SEC := 0.45
const FIRE_ANIM_MS := 900
## Лента зарядки перед готовностью, с
const LOAD_SEC := 1.2
## Доля фазы «пустая ложка», с
const EMPTY_PART_SEC := 0.5
## Точка вылета над землёй, м
const LAUNCH_H := 1.8

## Куда летит ядро в НЕповёрнутом листе, градусы экрана (0 — вправо,
## 90 — вверх, то есть от зрителя): ложка и ядро в Catapult_FireStone уходят
## влево-вверх
const FIRE_DIR_DEG := 135.0
## Скорость доворота корпуса, градусов в секунду
const TURN_RATE_DEG := 240.0
## Допуск «смотрит на цель», градусы: в его пределах бросок идёт сразу
const TURN_TOL_DEG := 8.0

var _stone_speed: float = 15.0
var _stone_arc: float = 0.45
var _splash_r: float = 3.2
var _edge_frac: float = 0.35
var _bld_mult: float = 4.0
var _min_range: float = 6.0
var _scatter: float = 1.6

## Экранный угол корпуса (куда смотрит орудие), радианы; NAN — ещё не решён
var _turn_cur: float = NAN
var _turn_goal: float = NAN
## Что уже лежит в базисе слота (не переписывать то же самое)
var _turn_pushed: float = 1e9

## Стендам: броски, отказы, доворот перед броском
var shots_fired: int = 0
var shots_refused_close: int = 0
var reloads_shown: int = 0
var turns_waited: int = 0

func _ready() -> void:
	_apply_config_stats("catapult")
	_stone_speed = _UStats.stat("catapult", "stone_speed", _stone_speed)
	_stone_arc = _UStats.stat("catapult", "stone_arc", _stone_arc)
	_splash_r = _UStats.stat("catapult", "splash_radius", _splash_r)
	_edge_frac = _UStats.stat("catapult", "splash_edge_frac", _edge_frac)
	_bld_mult = _UStats.stat("catapult", "building_mult", _bld_mult)
	_min_range = _UStats.stat("catapult", "min_range", _min_range)
	_scatter = _UStats.stat("catapult", "scatter", _scatter)
	display_name = "Катапульта"
	super._ready()
	_Art.attach(self, "catapult", _Art.SETS["catapult"][0], _Art.SETS["catapult"][1], PIXEL_SIZE)
	_guns.append(self)

# ── ОРУДИЯ НЕ СТОЯТ ДРУГ В ДРУГЕ (ТЗ 19.12.2026, ручка siege_unstack) ───────
# Катапульта заякорена (is_anchored): расталкивание ядра её не двигает — и
# двух якорей, вставших в одну точку (два отряда на одну точку сбора, приказ
# нескольким отрядам в одно место), не разводил НИКТО: на экране один спрайт.
# Стоящее орудие само отходит от соседнего, пока между центрами не станет
# UNSTACK_GAP: уступает младшее (по номеру узла), шагом — вода, скалы и
# постройки его не пускают, тогда встаёт вплотную (тесно — можно, внахлёст — нет)
const UNSTACK_GAP := 2.4
const UNSTACK_SPEED := 1.8
const UNSTACK_SCAN_SEC := 0.3
static var _guns: Array = []
var _unstack_t: float = 0.0
var _unstack_dir: Vector3 = Vector3.ZERO
var unstack_moved: float = 0.0      # стендам: пройдено, уступая место

func tick_physics(delta: float, prof: bool = false, bm: bool = true,
		bonus_ver: int = -1) -> void:
	super.tick_physics(delta, prof, bm, bonus_ver)
	if not _PerfC.siege_unstack or is_dead() or garrisoned or state == State.MOVING:
		_unstack_dir = Vector3.ZERO
		return
	_unstack_t -= delta
	if _unstack_t <= 0.0:
		_unstack_t = UNSTACK_SCAN_SEC
		_unstack_dir = Vector3.ZERO
		var me: Vector3 = global_position
		var my_id: int = get_instance_id()
		var push := Vector3.ZERO
		for i in range(_guns.size() - 1, -1, -1):
			var g = _guns[i]
			if g == null or not is_instance_valid(g):
				_guns.remove_at(i)
				continue
			if g == self:
				continue
			var o := g as Unit
			if o.is_dead() or o.garrisoned or o.faction != faction:
				continue
			var d: Vector3 = me - o.global_position
			d.y = 0.0
			var dist: float = d.length()
			if dist >= UNSTACK_GAP:
				continue
			# Уступает младший; стоящий уступает и идущему старшему
			if my_id < o.get_instance_id() and o.state != State.MOVING:
				continue
			if dist < 0.05:
				var a: float = TAU * fposmod(float(my_id) * 0.61803398875, 1.0)
				d = Vector3(cos(a), 0.0, sin(a))
				dist = 1.0
			push += d / dist * (UNSTACK_GAP - dist)
		if push.length_squared() > 1e-4:
			_unstack_dir = push.normalized()
	if _unstack_dir != Vector3.ZERO:
		var before: Vector3 = global_position
		_move_blocked(_unstack_dir * (UNSTACK_SPEED * delta))
		unstack_moved += before.distance_to(global_position)
		if _post_valid:
			post_pos = global_position

## Обзор пехотинца, а не орудия на 34 м (ТЗ 09.11.2026, согласовано): дальше
## катапульта бьёт только туда, что видят другие
func vision_override() -> float:
	return _UStats.vision_radius(_UStats.stat("spearman", "attack_range", 2.0))

# ── ПОВЕДЕНИЕ СТРЕЛКА ───────────────────────────────────────────────────────
func _damage_on_strike() -> bool:
	return false          # урон несёт ядро

func pursues_target() -> bool:
	return false

func ranged_kind() -> bool:
	return true

func holds_ground_on_aggro() -> bool:
	return true

func stance_slows_move() -> bool:
	return false

## Орудие в покое ищет цели на всю дальность — по физике не спит (как стрелок)
func may_sleep_physics() -> bool:
	return false

## На марше своих часов у орудия нет (единый стандарт, Unit.march_clock_due)
func march_clock_due() -> float:
	return INF

## Желанная добыча конницы: беззащитна вблизи
func cav_target_weight() -> float:
	return 2.5

## Стоит намертво: не толкается и не сносится (ТЗ 13.11.2026, Unit.is_anchored)
func is_anchored() -> bool:
	return true

# ── ГАБАРИТ ─────────────────────────────────────────────────────────────────
func sep_radius() -> float:
	return SEP_MIN_DIST * BODY_SCALE

func ring_scale() -> float:
	return BODY_SCALE

func pick_body_h() -> float:
	return 1.0

func pick_radius() -> float:
	return 0.9

func aim_height() -> float:
	return 0.9

func nav_clearance() -> float:
	return _UStats.NAV_CLEARANCE_CAVALRY

## Брони кузницы, напора и выкриков у орудия нет
func _sfx_swing() -> String:
	return ""

func _sfx_hit() -> String:
	return ""

# ── ПОВОРОТ КОРПУСА ─────────────────────────────────────────────────────────
## Экранный угол мирового направления: 0 — вправо по экрану, π/2 — вверх
## (от зрителя вглубь). Оси камеры — из общего кэша GameManager
static func screen_angle(dir: Vector3) -> float:
	if dir.length_squared() < 1e-8 or not GameManager.camera_axes_valid():
		return NAN
	var r: float = GameManager.camera_right().dot(dir)
	var u: float = GameManager.camera_forward().dot(dir)
	return atan2(u, r)

## Куда корпусу смотреть: едет — по ходу, цель — на цель, иначе взгляд
func _want_dir() -> Vector3:
	if _mv_moving and _mv_dir.length_squared() > 1e-6:
		return _mv_dir
	var t: Node3D = attack_target
	if t != null and is_instance_valid(t) and not (t is Unit and (t as Unit).is_dead()):
		var mp: Vector3 = position if _local_xform else global_position
		var tp: Vector3 = t.global_position
		var d := Vector3(tp.x - mp.x, 0.0, tp.z - mp.z)
		if d.length_squared() > 1e-4:
			return d
	return _facing

## Зеркала у орудия нет — вместо него цель доворота. Зовётся по тем же
## поводам, что пересчёт позы у всех: смена состояния, цели, курса > 20°,
## поворот камеры, возврат в кадр (Unit.mark_pose_dirty)
func _update_sprite_flip() -> void:
	# ── ТОЛЬКО ВЛЕВО / ВПРАВО (ТЗ 11.11.2026, четвёртое письмо) ─────────────
	# «Вращение вверх-вниз выглядит коряво: только лево и право, как у
	# рыцарей». Лист смотрит ВЛЕВО (ложка бросает влево-вверх), поэтому
	# зеркало — когда цель или ход справа; мёртвая зона — против дрожания у
	# вертикали. Угла в базисе слота нет, доворота перед броском тоже
	if _Opt.catapult_flip_only:
		_flip_dirty = false
		var af: float = screen_angle(_want_dir())
		if not is_nan(af):
			var cx: float = cos(af)
			# ТЗ 16.11.2026 «катапульты едут задом наперёд»: взведённая ложка
			# на листе СЛЕВА — это корма, передок рамы справа. Зеркало — когда
			# ход или цель СЛЕВА (было наоборот)
			if _flip_h_state and cx > FLIP_DEADZONE:
				_flip_h_state = false
			elif not _flip_h_state and cx < -FLIP_DEADZONE:
				_flip_h_state = true
		_turn_cur = NAN
		_turn_goal = NAN
		_apply_flip_to_node()
		if _look_bound():
			if _turn_pushed != 0.0:
				_turn_pushed = 0.0
				GameManager.army.row_turn(_soa, 0.0, true)
			GameManager.army.row_look_mirror(_soa, _flip_h_state)
		return
	_flip_h_state = false
	_flip_dirty = false
	var a: float = screen_angle(_want_dir())
	if not is_nan(a):
		_turn_goal = a
		if is_nan(_turn_cur):
			_turn_cur = a
	_push_turn()

## Текущий угол корпуса, радианы (стендам и зондам)
func turn_angle() -> float:
	return _turn_cur

## Насколько корпус ещё не довёрнут к цели, радианы (0 — смотрит на цель)
func turn_left() -> float:
	if is_nan(_turn_cur) or is_nan(_turn_goal):
		return 0.0
	return absf(wrapf(_turn_goal - _turn_cur, -PI, PI))

## Угол в базис слота: поворот картинки = корпус минус направление листа
func _push_turn() -> void:
	if _Opt.catapult_flip_only or is_nan(_turn_cur) or not _look_bound():
		return
	var rot: float = wrapf(_turn_cur - deg_to_rad(FIRE_DIR_DEG), -PI, PI)
	if absf(rot - _turn_pushed) < 0.003:
		return
	_turn_pushed = rot
	GameManager.army.row_turn(_soa, rot, true)

## Доворот с ограниченной скоростью — в визуальном тике (ядро ведёт
## картинку, GDScript-тик идёт по поводу; пока корпус крутится — не спим)
func tick_visual(delta: float, frame: int = -1, anim_every: int = ANIM_EVERY,
		view_x: float = 0.0, view_z: float = 0.0, view_r2: float = INF,
		lerp_k: float = 1.0, mm_all: bool = true, prof: bool = false,
		fog_on: bool = true, cam_epoch: int = 0) -> void:
	super.tick_visual(delta, frame, anim_every, view_x, view_z, view_r2,
		lerp_k, mm_all, prof, fog_on, cam_epoch)
	_turn_step(delta)

func _turn_step(delta: float) -> void:
	if is_nan(_turn_cur) or is_nan(_turn_goal):
		return
	var d: float = wrapf(_turn_goal - _turn_cur, -PI, PI)
	if absf(d) < 0.002:
		return
	var step: float = deg_to_rad(TURN_RATE_DEG) * maxf(delta, 1.0 / 60.0)
	if absf(d) <= step:
		_turn_cur = _turn_goal
	else:
		_turn_cur = wrapf(_turn_cur + signf(d) * step, -PI, PI)
	_push_turn()

func _process_can_sleep() -> bool:
	if turn_left() > 0.002:
		return false
	return super._process_can_sleep()

## Тихая строка (vis_quiet_rows) визуального тика не получает, а доворот
## корпуса ведёт именно он: пока орудие не довернулось — будить каждый кадр.
## Без этого на марше корпус застывал на полпути (qa_new_units M7: 130°)
func _vis_extra_wake_ms() -> int:
	if turn_left() > 0.002:
		return now_ms + 1
	return 0

## Пустая ложка после броска, затем зарядка за LOAD_SEC до готовности
func _schedule_reload() -> void:
	if not is_inside_tree():
		return
	var cd: float = _effective_cooldown()
	var t_empty: float = FIRE_ANIM_MS / 1000.0
	var t_load: float = maxf(cd - LOAD_SEC, t_empty)
	# Пустая ложка — короткими долями: тронулось орудие — следующая доля
	# не ставится, и ход идёт обычной лентой «с камнем» (замок ленты в ядре
	# не снимается досрочно)
	var t: float = t_empty
	while t < t_load - 0.1:
		var part: float = minf(EMPTY_PART_SEC, t_load - t)
		get_tree().create_timer(t, false, true).timeout.connect(func():
			if is_instance_valid(self) and not is_dead() and not _moving_now():
				_play_attack_anim("empty", int(part * 1000.0) + 40))
		t += part
	get_tree().create_timer(t_load, false, true).timeout.connect(func():
		if is_instance_valid(self) and not is_dead() and not _moving_now():
			reloads_shown += 1
			_play_attack_anim("load", int(LOAD_SEC * 1000.0))
			AudioManager.play_3d("catapult_load", global_position))

func _moving_now() -> bool:
	return state == State.MOVING or walk_anim_recently()

func _sfx_shout() -> String:
	return ""

func _shout_chance() -> float:
	return 0.0

# ── БРОСОК ──────────────────────────────────────────────────────────────────
## Unit взвёл кулдаун и зовёт сюда «ударить». Вплотную — отказ; корпус не на
## цели — сперва доворот, бросок по его окончании (_fire_after_turn)
func _on_attack_fired(target: Node3D, damage: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target is Unit and (target as Unit).is_dead():
		return
	var mp: Vector3 = position if _local_xform else global_position
	var tp: Vector3 = target.global_position
	var d := Vector3(tp.x - mp.x, 0.0, tp.z - mp.z)
	var flat: float = d.length()
	# Вплотную ядро уходит через голову: броска нет (кулдаун уже взведён —
	# орудие «пропускает» такт, а не стреляет каждый кадр в упор)
	if flat < _min_range and not (target is Building):
		shots_refused_close += 1
		return
	# ── СПЕРВА ЛИЦОМ К ЦЕЛИ ─────────────────────────────────────────────────
	if flat > 1e-3 and _Opt.catapult_flip_only:
		# Зеркало на сторону цели — сразу, бросок без ожидания
		_facing = d / flat
		_update_sprite_flip()
	elif flat > 1e-3:
		_facing = d / flat
		var a: float = screen_angle(_facing)
		if not is_nan(a):
			_turn_goal = a
			if is_nan(_turn_cur):
				_turn_cur = a
			var left: float = turn_left()
			if left > deg_to_rad(TURN_TOL_DEG):
				turns_waited += 1
				_vis_wake(7)
				var sec: float = left / deg_to_rad(TURN_RATE_DEG) + 0.05
				get_tree().create_timer(sec, false, true).timeout.connect(
					_fire_after_turn_id.bind(target.get_instance_id(), damage))
				return
	_fire_now(target, damage)

## Цель в отложенный вызов едет НОМЕРОМ, а не ссылкой: освобождённый за время
## доворота узел в bind() ронял вызов «Cannot convert argument 1 from Object to
## Object» (7 раз за партию 11.11.2026) — в релизе это шаг от вылета (правило 5)
func _fire_after_turn_id(target_id: int, damage: float) -> void:
	var obj: Object = instance_from_id(target_id)
	if obj == null or not is_instance_valid(obj) or not (obj is Node3D):
		return
	_fire_after_turn(obj as Node3D, damage)

func _fire_after_turn(target: Node3D, damage: float) -> void:
	if not is_inside_tree() or is_dead():
		return
	if target == null or not is_instance_valid(target):
		return
	if target is Unit and (target as Unit).is_dead():
		return
	# Визуальный тик мог отстать (кадр вне окна) — корпус дотягивается здесь
	if not is_nan(_turn_goal):
		_turn_cur = _turn_goal
		_push_turn()
	var mp: Vector3 = position if _local_xform else global_position
	var tp: Vector3 = target.global_position
	if Vector2(tp.x - mp.x, tp.z - mp.z).length() > reach() + 2.0:
		return   # цель ушла за дальность, пока орудие крутилось
	_fire_now(target, damage)

func _fire_now(target: Node3D, damage: float) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var mp: Vector3 = position if _local_xform else global_position
	var tp: Vector3 = target.global_position
	var flat: float = Vector2(tp.x - mp.x, tp.z - mp.z).length()
	shots_fired += 1
	_play_attack_anim("attack", FIRE_ANIM_MS)
	_schedule_reload()
	var from: Vector3 = mp + Vector3(0.0, LAUNCH_H, 0.0)
	# ── ТОЧКА ПАДЕНИЯ: упреждение по ФАКТИЧЕСКОЙ скорости цели, разброс ─────
	var aim: Vector3 = tp
	var tu := target as Unit
	var spread: float = _scatter
	if tu != null:
		tu.notify_incoming_fire(mp)
		var v: Vector3 = tu.real_velocity()
		var t_fly: float = RELEASE_SEC + maxf(flat / maxf(_stone_speed, 0.1), 0.4)
		aim += Vector3(v.x, 0.0, v.z) * t_fly * 0.6
		spread += Vector2(v.x, v.z).length() * 0.4
	var ang: float = randf() * TAU
	var off: float = sqrt(randf()) * spread
	aim += Vector3(cos(ang) * off, 0.0, sin(ang) * off)
	# Не дальше досягаемости (с поправкой на габарит здания)
	var max_reach: float = reach() + 1.0
	var d2: float = Vector2(aim.x - mp.x, aim.z - mp.z).length()
	if d2 > max_reach and d2 > 0.01:
		var kk: float = max_reach / d2
		aim = Vector3(mp.x + (aim.x - mp.x) * kk, aim.y, mp.z + (aim.z - mp.z) * kk)
	aim.y = GameManager.get_terrain_height(aim.x, aim.z)
	var s = _StoneScript.new()
	s.name = "CatapultStone"
	s.dmg = damage
	# Кузница: метры к радиусу и прибавка к множителю по постройкам (ТЗ 09.11.2026)
	s.splash_r = _splash_r + GameManager.unit_bonus(faction, stat_id, "bonus_splash_radius")
	s.edge_frac = _edge_frac
	s.bld_mult = _bld_mult + GameManager.unit_bonus(faction, stat_id, "bonus_siege")
	s.fac = int(faction)
	s.shooter = self
	s.target_bld = target if target is Building else null
	s.delay = RELEASE_SEC
	s.launch(from, aim, _stone_speed, _stone_arc)
	parent.add_child(s)
