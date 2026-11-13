extends Node3D

## ═══════════════════════════════════════════════════════════════════════════
## ИНДИКАТОРЫ СОСТОЯНИЙ НАД ОТРЯДАМИ (ТЗ 05.11.2026, второе письмо, п. 4)
## ═══════════════════════════════════════════════════════════════════════════
## ПОСТОЯННЫЕ значки, а не всплывающие (те — scripts/fx/FloatMarkers.gd):
##   • жёлтый «!» — отряд был разгромлен и бежал, паника прошла, и теперь он
##     стоит и ждёт или идёт в крепость лечиться. Признак `alert_ms` в
##     GameManager.squads[sid] ставят _end_panic и отход легенды
##     (GameManager.squad_note_alert). Снимается: весь отряд в гарнизоне;
##     приказ игрока (squad_forget_combat); снова в бою (бьют И дерётся, не
##     раньше ALERT_COMBAT_GRACE_MS после срыва); у игрока — очередь в замок
##     кончилась (heal_queue / no_control / to_castle сняты), у ИИ — срок
##     ALERT_AI_MS (своего похода в замок у них нет).
##   • красный «?» — отряд «не знает, куда идти»: сдача вызволения (второе
##     вызволение в окне, Unit._unstick — «цель недостижима»), тупик навигации у цели атаки
##     (Unit._nav_dead_end), а также собственный детектор модуля: отряд хочет
##     идти (марш по приказу или цель вне досягаемости), его не бьют, а к
##     следующей точке за STALL_MS он приблизился меньше STALL_PROGRESS_M
##     (_stall_probe). Признак `stuck_ms` (одиночка без отряда — словарь
##     _lone), горит STUCK_HOLD_MS от последнего события, гаснет сам по
##     сроку, по вернувшемуся прогрессу (без цели — по сдвигу центра на
##     CLEAR_MOVE_M) и по приказу игрока. «?» приоритетнее «!».
##
## ── ЦЕНА ───────────────────────────────────────────────────────────────────
## Решение «кому что висит» — раз в REFRESH_SEC обходом словаря отрядов
## (несколько get на отряд, без аллокаций в горячем пути бойца: хуки в Unit и
## GameManager только пишут время в словарь по СОБЫТИЮ). Каждый кадр — только
## сглаживание и покачивание живых слотов. Пул POOL_SIZE Sprite3D заводится
## один раз; вне кадра камеры значок не выдаётся, чужие — только на
## освещённой туманом земле (точка — FloatMarkers.squad_point, та же формула).

const _GS := preload("res://scripts/game_settings.gd")
const _OptSM := preload("res://scripts/perf_config.gd")

const POOL_SIZE := 48
const REFRESH_SEC := 0.25
## Выше FloatMarkers (3.2): у копейщика острия торчат до ~3 м, и значок
## ложился на них (снимок qa_state_markers/Shot)
const SQUAD_Y := 4.2
## ТЗ 11.11.2026 (четвёртое письмо): значки мельче и сглажены (было 1.6 м,
## пиксель в пиксель)
const ICON_H := 1.25
## Паникующий отряд: значок плавно гаснет и возвращается, через раз — белым;
## бойцы отряда в тот же такт вспыхивают белым (как призрак). Период, с
const PANIC_PULSE_SEC := 1.1
const PANIC_ALPHA_MIN := 0.15
## Мягкое мигание паники (ручка perf_config.panic_marker_soft, письмо 12.11.2026):
## период дыхания и нижняя яркость; бойцы вспыхивают раз в этот же период
const PANIC_SOFT_SEC := 2.4
const PANIC_SOFT_MIN := 0.45
const BOB_AMP := 0.15
const BOB_HZ := 0.55
## Сглаживание точки между обновлениями (доля за кадр при 60 к/с)
const FOLLOW_K := 12.0
## ── ПЛАВНЫЙ ХОД (ТЗ 11.11.2026, пятое письмо: «знаки перемещаются рывками») ──
## Рывков было три: точка отряда бралась раз в REFRESH_SEC (4 Гц), а доводка
## FOLLOW_K съедала ступень за 0.1 с и ждала следующую — «шаг-стоп»; центр
## отряда — МЕДИАНА и сам прыгает, когда бойцы меняются местами; значок
## появлялся и исчезал одним кадром. Теперь точка читается КАЖДЫЙ кадр (не
## больше POOL_SIZE чтений словаря), а едет значок критически затухающей
## пружиной (непрерывна и скорость, не только точка); проявление — FADE_IN_SEC
## с подъёмом на RISE_M, уход — FADE_OUT_SEC
const SMOOTH_SEC := 0.28
const FADE_IN_SEC := 0.30
const FADE_OUT_SEC := 0.25
const RISE_M := 0.55

const KIND_ALERT := 1      # жёлтый «!»
const KIND_STUCK := 2      # красный «?»

## «?» горит от последнего события
const STUCK_HOLD_MS := 3000
## Детектор модуля: окно, за которое отряд обязан приблизиться к цели
const STALL_MS := 3000
## Сдвиг центра от точки, где загорелся «?», который его гасит
const CLEAR_MOVE_M := 2.5
## «!» у ИИ живёт не дольше (у красного и орды нет очереди в замок)
const ALERT_AI_MS := 20000
## Свежий срыв ещё под ударами преследователей — бой не гасит «!» сразу
const ALERT_COMBAT_GRACE_MS := 3000
## У игрока очередь в замок обязана появиться в этот срок, иначе «!» снят
const ALERT_QUEUE_GRACE_MS := 2000

class Slot:
	var spr: Sprite3D
	var key: int = 0          # sid > 0 — отряд, < 0 — одиночка (−instance_id)
	var kind: int = 0
	var target: Vector3 = Vector3.ZERO
	var cur: Vector3 = Vector3.ZERO
	var phase: float = 0.0
	var seen: bool = false    # отмечен в текущем обновлении
	var pulse: bool = false   # отряд в панике: значок мигает (жёлтый ↔ белый)
	var white: bool = false   # какой лист сейчас показан у мигающего
	var vel: Vector3 = Vector3.ZERO   # скорость пружины
	var fade: float = 0.0     # 0 — невидим, 1 — проявлен
	var leaving: bool = false # снят: догасает и освобождается

var _slots: Array = []
var _by_key: Dictionary = {}
## Снятые значки, которые ещё гаснут (в _by_key их уже нет)
var _leaving: Array = []
var _refresh_t: float = 0.0
var _t: float = 0.0
## Одиночки без отряда: instance_id -> [Unit, stuck_ms, x, z]
var _lone: Dictionary = {}

## Стендам: отсечка кадром (headless-стенд логики снимает её)
var view_cull: bool = true
## Счётчики стендам
var refreshes: int = 0
var stall_marks: int = 0
var culled: int = 0

static var _tex_alert: ImageTexture = null
static var _tex_stuck: ImageTexture = null
static var _tex_alert_white: ImageTexture = null

func _ready() -> void:
	name = "StateMarkers"
	_warm()

func _warm() -> void:
	if not _slots.is_empty():
		return
	for i in range(POOL_SIZE):
		var s := Slot.new()
		var sp := Sprite3D.new()
		sp.name = "S%d" % i
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.no_depth_test = true
		sp.render_priority = 10
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sp.visible = false
		add_child(sp)
		s.spr = sp
		s.phase = float(i) * 1.7
		_slots.append(s)

static func enabled() -> bool:
	return _GS.state_markers()

func pool_nodes() -> int:
	return get_child_count()

func active_count() -> int:
	return _by_key.size()

## Какой значок висит над отрядом (0 — никакого); стендам
func kind_of(sid: int) -> int:
	var s: Variant = _by_key.get(sid)
	return 0 if s == null else (s as Slot).kind

func kind_of_unit(u: Node) -> int:
	if u == null or not is_instance_valid(u):
		return 0
	var s: Variant = _by_key.get(-u.get_instance_id())
	return 0 if s == null else (s as Slot).kind

## Событие «?» у одиночки без отряда (GameManager.squad_note_stuck)
func lone_stuck(u: Node3D) -> void:
	if u == null or not is_instance_valid(u):
		return
	var p: Vector3 = u.global_position
	_lone[u.get_instance_id()] = [u, Unit.game_ms(), p.x, p.z]

## Пересчитать сразу (стендам; игра ждёт своего такта)
func refresh_now() -> void:
	_refresh_t = 0.0
	_refresh()

# ─────────────────────────────────────────────────────────────────────────────
# КАДР: сглаживание и покачивание живых слотов
# ─────────────────────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	_t += delta
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = REFRESH_SEC
		_refresh()
	if not _leaving.is_empty():
		_tick_leaving(delta)
	if _by_key.is_empty():
		return
	var smooth: bool = _OptSM.marker_smooth
	var k: float = clampf(delta * FOLLOW_K, 0.0, 1.0)
	for key in _by_key:
		var s: Slot = _by_key[key]
		if smooth:
			# Точка отряда — каждый кадр (значок вне кадра и в тумане держит прежнюю)
			if int(key) > 0 and GameManager.squads.has(int(key)):
				var tp: Vector3 = _squad_point(int(key))
				if tp.is_finite():
					s.target = tp
			s.cur = _damp(s, delta)
			if s.fade < 1.0:
				s.fade = minf(s.fade + delta / FADE_IN_SEC, 1.0)
			var e: float = s.fade * s.fade * (3.0 - 2.0 * s.fade)
			s.spr.position = s.cur + Vector3(0.0, BOB_AMP * sin((_t * BOB_HZ * TAU) + s.phase) - RISE_M * (1.0 - e), 0.0)
			if not s.pulse:
				s.spr.modulate = Color(1.0, 1.0, 1.0, e)
		else:
			s.fade = 1.0
			s.cur = s.cur.lerp(s.target, k)
			s.spr.position = s.cur + Vector3(0.0, BOB_AMP * sin((_t * BOB_HZ * TAU) + s.phase), 0.0)
		if s.pulse and _OptSM.panic_marker_soft:
			# Письмо 12.11.2026 (вечер): «мигает как аварийный маячок» — паника
			# всегда БЕЛЫЙ «!» и мягкое дыхание гирляндой (жёлтый — только отход)
			if not s.white:
				s.white = true
				s.spr.texture = alert_white_texture()
			var phs: float = _t / PANIC_SOFT_SEC + s.phase / TAU
			var br: float = 0.5 + 0.5 * cos(phs * TAU)
			br = br * br * (3.0 - 2.0 * br)
			s.spr.modulate = Color(1.0, 1.0, 1.0, (PANIC_SOFT_MIN + (1.0 - PANIC_SOFT_MIN) * br) * s.fade)
		elif s.pulse:
			# Плавное затухание по косинусу; на дне (значок почти погас) лист
			# меняется жёлтый ↔ белый — мигание без скачка
			var ph: float = _t / PANIC_PULSE_SEC
			var a: float = 0.5 + 0.5 * cos(ph * TAU)
			var want_white: bool = (int(floor(ph + 0.5)) % 2) == 1
			if want_white != s.white:
				s.white = want_white
				s.spr.texture = alert_white_texture() if want_white else alert_texture()
			s.spr.modulate = Color(1.0, 1.0, 1.0, (PANIC_ALPHA_MIN + (1.0 - PANIC_ALPHA_MIN) * a) * s.fade)

## Критически затухающая пружина к s.target (SmoothDamp): шаг не зависит от
## частоты кадров, скорость непрерывна — ступень цели даёт разгон и торможение,
## а не скачок
static func _damp(s: Slot, delta: float) -> Vector3:
	var om: float = 2.0 / SMOOTH_SEC
	var x: float = om * delta
	var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var ch: Vector3 = s.cur - s.target
	var tmp: Vector3 = (s.vel + ch * om) * delta
	s.vel = (s.vel - tmp * om) * ex
	return s.target + (ch + tmp) * ex

## Снятые значки догасают на месте (чуть всплывая) и только потом освобождают слот
func _tick_leaving(delta: float) -> void:
	var i: int = _leaving.size() - 1
	while i >= 0:
		var s: Slot = _leaving[i]
		s.fade -= delta / FADE_OUT_SEC
		if s.fade <= 0.0:
			_free_slot(s)
			_leaving.remove_at(i)
		else:
			var e: float = s.fade * s.fade * (3.0 - 2.0 * s.fade)
			s.spr.position = s.cur + Vector3(0.0, BOB_AMP * sin((_t * BOB_HZ * TAU) + s.phase) + RISE_M * 0.5 * (1.0 - e), 0.0)
			s.spr.modulate = Color(1.0, 1.0, 1.0, e)
		i -= 1

func _free_slot(s: Slot) -> void:
	s.key = 0
	s.kind = 0
	s.leaving = false
	s.pulse = false
	s.white = false
	s.fade = 0.0
	s.vel = Vector3.ZERO
	s.spr.visible = false
	s.spr.texture = null
	s.spr.modulate = Color(1.0, 1.0, 1.0, 1.0)

# ─────────────────────────────────────────────────────────────────────────────
# ОБНОВЛЕНИЕ: кому что висит
# ─────────────────────────────────────────────────────────────────────────────
func _refresh() -> void:
	refreshes += 1
	if not enabled():
		_hide_all()
		_lone.clear()
		return
	for key in _by_key:
		(_by_key[key] as Slot).seen = false
	var now: int = Unit.game_ms()
	var cam: Camera3D = null
	if view_cull:
		var vp := get_viewport()
		cam = vp.get_camera_3d() if vp != null else null
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if (sq["members"] as Array).is_empty():
			continue
		var kind: int = _squad_kind(int(sid), sq, now)
		if kind == 0:
			continue
		_place(int(sid), kind, _squad_point(int(sid)), cam)
		var sl: Variant = _by_key.get(int(sid))
		if sl != null:
			var panic: bool = kind == KIND_ALERT and GameManager.squad_panicked(int(sid))
			var ss: Slot = sl
			if ss.pulse != panic:
				ss.pulse = panic
				if not panic:
					ss.white = false
					ss.spr.texture = alert_texture()
					ss.spr.modulate = Color(1.0, 1.0, 1.0, 1.0)
			if panic:
				_panic_wink(sq, now)
	_refresh_lone(now, cam)
	# Не отмеченные — сняты
	var gone: Array = []
	for key in _by_key:
		if not (_by_key[key] as Slot).seen:
			gone.append(key)
	for key in gone:
		_release(key)

## Бойцы паникующего отряда вспыхивают белым раз в PANIC_PULSE_SEC (тот же
## канал, что мигание призрака): видно, что отряд не слушает приказов.
## Паникуют остатки отряда (не больше трети штата) — десяток вызовов на такт
func _panic_wink(sq: Dictionary, now: int) -> void:
	if now < int(sq.get("panic_wink_ms", 0)):
		return
	sq["panic_wink_ms"] = now + int((PANIC_SOFT_SEC if _OptSM.panic_marker_soft else PANIC_PULSE_SEC) * 1000.0)
	panic_winks += 1
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and not u.is_dead() and not u.garrisoned:
			u._ghost_blink()

## Мигает ли значок отряда (стендам)
func pulsing(sid: int) -> bool:
	var sl: Variant = _by_key.get(sid)
	return sl != null and (sl as Slot).pulse

var panic_winks: int = 0

func _squad_kind(sid: int, sq: Dictionary, now: int) -> int:
	# ТЗ 11.11.2026: жёлтый «!» — отряд запаниковал и уходит к крепости;
	# значок и бойцы мигают белым, пока паника не кончилась (приказы бесполезны)
	if GameManager.squad_panicked(sid):
		return KIND_ALERT
	var stuck: bool = _stuck_fresh(sid, sq, now)
	var alert: bool = _alert_live(sid, sq, now)
	if stuck:
		return KIND_STUCK
	if alert:
		return KIND_ALERT
	return 0

## «?»: свежее событие или стойло по прогрессу к цели
func _stuck_fresh(sid: int, sq: Dictionary, now: int) -> bool:
	var gap: float = _goal_gap(sq)
	_stall_probe(sid, sq, gap, now)
	var ms: Variant = sq.get("stuck_ms")
	if ms == null:
		return false
	if now - int(ms) > STUCK_HOLD_MS:
		_clear_stuck(sq)
		return false
	# Отряд встал в покой целиком (ТЗ 12.11.2026, партия 16:22: «?» висел над
	# закончившим стычку отрядом) — «не знает, куда идти» больше не про него
	if _OptSM.stuck_mark_idle_clear and gap == INF and now - int(ms) >= STUCK_IDLE_MIN_MS \
			and _all_idle(sq):
		_clear_stuck(sq)
		idle_clears += 1
		return false
	# Гасит сам: у отряда с целью — вернувшийся прогресс к ней (стойло снято в
	# _stall_probe), без цели — сдвиг центра на CLEAR_MOVE_M от места, где загорелся
	if gap == INF:
		var c: Vector2 = GameManager.squad_centre_xz(sid)
		if c.is_finite():
			var at: Variant = sq.get("stuck_at")
			if at == null:
				sq["stuck_at"] = c
			elif (at as Vector2).distance_to(c) > CLEAR_MOVE_M:
				_clear_stuck(sq)
				return false
	return true

## Минимальный показ «?» до снятия по покою: сдача вызволения сама ставит
## бойца «встать здесь» (IDLE), и без срока значок не успевал бы мигнуть
const STUCK_IDLE_MIN_MS := 1000
var idle_clears: int = 0

## Все живые бойцы отряда вне гарнизона стоят в покое (никто не идёт и не бьёт)
static func _all_idle(sq: Dictionary) -> bool:
	var n := 0
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if u.state != Unit.State.IDLE:
			return false
		n += 1
	return n > 0

static func _clear_stuck(sq: Dictionary) -> void:
	sq.erase("stuck_ms")
	sq.erase("stuck_at")

## ── ДЕТЕКТОР МОДУЛЯ: ХОЧЕТ ИДТИ, НО К ЦЕЛИ НЕ ПРИБЛИЖАЕТСЯ ─────────────────
## Мера — НЕ сдвиг центра: у кромки леса отряд не стоит, а ползёт вдоль неё
## на 0.5-1 м/с и к цели так и не подходит (стенд B, 12-15 м до цели за 8 с).
## Мера — среднее расстояние пробных бойцов до их СЛЕДУЮЩЕЙ точки (угол
## маршрута, своя точка, цель): за STALL_MS оно обязано сократиться на
## STALL_PROGRESS_M (марш даёт втрое больше). Новый угол маршрута (расстояние
## выросло скачком) — новый отсчёт. Вернулся прогресс — «?» гаснет
func _stall_probe(sid: int, sq: Dictionary, gap: float, now: int) -> void:
	if gap == INF:
		sq.erase("sm_ref")
		return
	var ref: Variant = sq.get("sm_ref")
	if ref == null or gap > float(ref) + STALL_LEG_JUMP_M:
		sq["sm_ref"] = gap
		sq["sm_ref_ms"] = now
		return
	if gap < float(ref) - STALL_PROGRESS_M:
		sq["sm_ref"] = gap
		sq["sm_ref_ms"] = now
		if sq.get("stuck_ms") != null and sq.get("stuck_at") == null:
			_clear_stuck(sq)      # прогресс вернулся — стойло снято
		return
	if now - int(sq.get("sm_ref_ms", now)) < STALL_MS:
		return
	# «Не в бою» — это «нас не бьют»: squad_in_combat отвечает «да» уже на
	# ПРИКАЗ атаки и на контакт с чужим строем
	if not GameManager.squad_hit_recently(sid):
		if sq.get("stuck_ms") == null:
			stall_marks += 1
		sq["stuck_ms"] = now
		sq.erase("stuck_at")
	# Новое окно — следующее срабатывание не раньше, чем через STALL_MS
	sq["sm_ref"] = gap
	sq["sm_ref_ms"] = now

const STALL_PROGRESS_M := 2.5
const STALL_LEG_JUMP_M := 2.0

## Среднее расстояние до следующей точки у тех из первых живых (до
## SAMPLE_MEN), кто ХОЧЕТ идти: MOVING с незавершённым маршем или ATTACKING с
## живой неподвижной целью вне длины оружия (дошёл до конца достижимой дороги и
## встал — «завис между функциями»). INF — никто не хочет, или кто-то из них
## рубится на длине оружия (отряд в деле), или цель бежит (погоня, а не
## тупик). Коробка в бою (_box_on) держит задние ряды намеренно — не в счёт.
## Не весь состав: стоящий отряд обошёлся бы в 60 проверок
const SAMPLE_MEN := 5
static func _goal_gap(sq: Dictionary) -> float:
	var seen := 0
	var sum := 0.0
	var n := 0
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		seen += 1
		var want := false
		if u.state == Unit.State.MOVING:
			want = u._march_pending and not u.retreating
		elif u.state == Unit.State.ATTACKING:
			if not u._target_out_of_reach():
				return INF       # кто-то рубится — отряд в деле, а не в тупике
			var tg = u.attack_target
			if tg != null and is_instance_valid(tg) and not u._box_on:
				if tg is Unit and (tg as Unit).moved_recently():
					return INF   # погоня за бегущим — не тупик
				want = true
		if want:
			var nx: Vector3 = u._unstick_next_point()
			if nx.is_finite():
				var p: Vector3 = u.global_position
				sum += Vector2(nx.x - p.x, nx.z - p.z).length()
				n += 1
		if seen >= SAMPLE_MEN:
			break
	return sum / float(n) if n > 0 else INF

## «!»: живёт, пока отряд после разгрома идёт в замок или ждёт у него
func _alert_live(sid: int, sq: Dictionary, now: int) -> bool:
	var ms: Variant = sq.get("alert_ms")
	if ms == null:
		return false
	var age: int = now - int(ms)
	var drop := false
	if _all_garrisoned(sq):
		drop = true
	elif age > ALERT_COMBAT_GRACE_MS and GameManager.squad_in_combat(sid) \
			and GameManager.squad_hit_recently(sid) and not GameManager.squad_is_to_castle(sid):
		drop = true          # снова в бою, а не отбивается на ходу в замок
	elif int(sq.get("faction", 0)) == Constants.FACTION_PLAYER:
		if age > ALERT_QUEUE_GRACE_MS and not bool(sq.get("heal_queue", false)) \
				and not bool(sq.get("no_control", false)) and not bool(sq.get("to_castle", false)):
			drop = true
	elif age > ALERT_AI_MS:
		drop = true
	if drop:
		sq.erase("alert_ms")
		return false
	return true

static func _all_garrisoned(sq: Dictionary) -> bool:
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and not u.is_dead() and not u.garrisoned:
			return false
	return true

## Точка над отрядом — та же формула, что FloatMarkers.squad_point (центр из
## кэша, свежий отряд — медиана состава, чужой — только на освещённой земле).
## Своя копия, а не вызов: float_markers() заводит чужой пул как побочный эффект
func _squad_point(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return Vector3.INF
	var sq: Dictionary = raw
	if not c.is_finite():
		var m: Vector3 = GameManager._centroid_of(sq["members"])
		if m == Vector3.ZERO:
			return Vector3.INF
		c = Vector2(m.x, m.z)
	var fac: int = int(sq.get("faction", 0))
	if fac != Constants.FACTION_PLAYER and GameManager.fog != null \
			and bool(GameManager.fog.get("enabled")) and not GameManager.fog.is_lit(c.x, c.y):
		return Vector3.INF
	return Vector3(c.x, GameManager.get_terrain_height(c.x, c.y) + SQUAD_Y, c.y)

func _refresh_lone(now: int, cam: Camera3D) -> void:
	if _lone.is_empty():
		return
	var dead: Array = []
	for id in _lone:
		var e: Array = _lone[id]
		var raw = e[0]
		if raw == null or not is_instance_valid(raw):
			dead.append(id)
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.garrisoned or u.squad_id > 0 \
				or now - int(e[1]) > STUCK_HOLD_MS:
			dead.append(id)
			continue
		var p: Vector3 = u.global_position
		if Vector2(p.x - float(e[2]), p.z - float(e[3])).length() > CLEAR_MOVE_M:
			dead.append(id)
			continue
		if u.faction != Constants.FACTION_PLAYER and GameManager.fog != null \
				and bool(GameManager.fog.get("enabled")) and not GameManager.fog.is_lit(p.x, p.z):
			continue
		_place(-int(id), KIND_STUCK, Vector3(p.x, GameManager.get_terrain_height(p.x, p.z) + SQUAD_Y * 0.7, p.z), cam)
	for id in dead:
		_lone.erase(id)

func _place(key: int, kind: int, p: Vector3, cam: Camera3D) -> void:
	if not p.is_finite():
		return
	if cam != null and not cam.is_position_in_frustum(p):
		culled += 1
		return
	var sv: Variant = _by_key.get(key)
	var s: Slot = null
	if sv != null:
		s = sv
	else:
		s = _take()
		if s == null:
			return               # пул занят — значков больше POOL_SIZE не бывает
		s.key = key
		s.cur = p
		s.vel = Vector3.ZERO
		s.fade = 0.0 if _OptSM.marker_smooth else 1.0
		s.leaving = false
		s.spr.modulate = Color(1.0, 1.0, 1.0, s.fade)
		_by_key[key] = s
		s.spr.visible = true
	if s.kind != kind:
		s.kind = kind
		var tex: ImageTexture = alert_texture() if kind == KIND_ALERT else stuck_texture()
		s.spr.texture = tex
		s.spr.pixel_size = ICON_H / float(tex.get_height())
	s.target = p
	s.seen = true

func _take() -> Slot:
	for s in _slots:
		if (s as Slot).key == 0:
			return s
	return null

func _release(key: int) -> void:
	var sv: Variant = _by_key.get(key)
	if sv == null:
		return
	var s: Slot = sv
	_by_key.erase(key)
	# Плавный уход: слот догасает в _leaving (стендам значка уже нет — kind_of 0)
	if _OptSM.marker_smooth and s.fade > 0.0 and not _hard_release:
		s.leaving = true
		s.pulse = false
		_leaving.append(s)
		return
	_free_slot(s)

## Снять всё сразу, без догасания (тумблер выключен)
var _hard_release: bool = false

func _hide_all() -> void:
	var keys: Array = _by_key.keys()
	_hard_release = true
	for key in keys:
		_release(key)
	_hard_release = false
	for s in _leaving:
		_free_slot(s)
	_leaving.clear()

# ─────────────────────────────────────────────────────────────────────────────
# ИКОНКИ: пиксельные, кодом (стиль Tiny Swords — заливка с тенью справа,
# блик слева сверху, тёмная обводка в один «пиксель» рисунка). Рисунок 12×16,
# увеличен ×2 ближайшим соседом — 24×32 px
# ─────────────────────────────────────────────────────────────────────────────
const GLYPH_ALERT := [
	"............",
	"....####....",
	"...######...",
	"...######...",
	"...######...",
	"....####....",
	"....####....",
	"....####....",
	".....##.....",
	".....##.....",
	"............",
	"....####....",
	"...######...",
	"...######...",
	"....####....",
	"............",
]
const GLYPH_STUCK := [
	"............",
	"...######...",
	"..########..",
	".###....###.",
	".###....###.",
	"........###.",
	".......###..",
	"......###...",
	".....###....",
	".....###....",
	"............",
	".....###....",
	"....#####...",
	".....###....",
	"............",
	"............",
]

static func alert_texture() -> ImageTexture:
	if _tex_alert == null:
		_tex_alert = _glyph_texture(GLYPH_ALERT, Color(1.0, 0.86, 0.22),
			Color(0.86, 0.58, 0.08), Color(1.0, 0.97, 0.70))
	return _tex_alert

## Белый «!» — второй лист мигания паникующего отряда
static func alert_white_texture() -> ImageTexture:
	if _tex_alert_white == null:
		_tex_alert_white = _glyph_texture(GLYPH_ALERT, Color(1.0, 1.0, 1.0),
			Color(0.82, 0.84, 0.88), Color(1.0, 1.0, 1.0))
	return _tex_alert_white

static func stuck_texture() -> ImageTexture:
	if _tex_stuck == null:
		_tex_stuck = _glyph_texture(GLYPH_STUCK, Color(0.92, 0.20, 0.16),
			Color(0.62, 0.08, 0.08), Color(1.0, 0.62, 0.55))
	return _tex_stuck

static func _glyph_texture(rows: Array, fill: Color, shade: Color, hi: Color) -> ImageTexture:
	var w: int = String(rows[0]).length()
	var h: int = rows.size()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var line := Color(0.10, 0.06, 0.04, 1.0)
	for y in range(h):
		var row: String = rows[y]
		for x in range(w):
			if row[x] != "#":
				continue
			var right: bool = x + 1 >= w or row[x + 1] != "#"
			var top: bool = y == 0 or String(rows[y - 1])[x] != "#"
			var left: bool = x == 0 or row[x - 1] != "#"
			var c: Color = fill
			if right:
				c = shade
			elif top and left:
				c = hi
			elif top:
				c = fill.lerp(hi, 0.5)
			img.set_pixel(x, y, c)
	# Обводка: пустой пиксель рядом с заливкой (8 соседей — угол тоже)
	var out := img.duplicate() as Image
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a > 0.0:
				continue
			var near := false
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					var qx: int = x + int(dx)
					var qy: int = y + int(dy)
					if qx >= 0 and qy >= 0 and qx < w and qy < h and img.get_pixel(qx, qy).a > 0.0:
						near = true
			if near:
				out.set_pixel(x, y, line)
	# Сглаживание (ТЗ 11.11.2026): ×4 без интерполяции (форма буквы цела),
	# затем ×2 кубикой — лесенка на кромке уходит; мип-уровни для отдаления
	out.resize(w * 4, h * 4, Image.INTERPOLATE_NEAREST)
	out.resize(w * 8, h * 8, Image.INTERPOLATE_CUBIC)
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)
