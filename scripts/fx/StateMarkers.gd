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
## Постоянная пульсация белого «!» ошеломления и красного «?» (marker_pulse):
## период и дно яркости — чаще и мягче паники (PANIC_SOFT_SEC 2.4, дно 0.45)
const MARK_PULSE_SEC := 1.5
const MARK_PULSE_MIN := 0.6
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
const KIND_SHOCK := 3      # красный «!» (shock_mark_red; раньше белый): сбитые с ног встали и ошеломлены
## Крупный белый «!» без мигания: отряд ждёт места в лазарете у полной крепости
## 2 + 8 (ТЗ 23.11.2026, castle_slots_2_8; GameManager.squad_heal_waiting)
const KIND_QUEUE := 4
## Предпаника (ТЗ 27.11.2026): отряд на грани срыва, ещё дерётся — ПОЛЫЙ белый «!», не мигает
const KIND_PREPANIC := 5
## «!» шока висит столько от последнего вставшего
const SHOCK_HOLD_MS := 2000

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
	var gmix: float = -1.0    # последняя доля белого, отданная флагу (гирлянда)
	var tprev: Vector3 = Vector3.INF  # точка отряда прошлого кадра (упреждение)
	var tvel: Vector3 = Vector3.ZERO  # сглаженная скорость точки отряда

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
static var _tex_shock_red: ImageTexture = null
static var _tex_shock_red_src: ImageTexture = null
const SHOCK_RED := Color(0.96, 0.20, 0.16)

## Красная копия белого листа «!»: цвет умножается, тёмный контур остаётся
static func shock_red_texture(white: ImageTexture) -> ImageTexture:
	if _tex_shock_red != null and _tex_shock_red_src == white:
		return _tex_shock_red
	var img: Image = white.get_image()
	if img.is_compressed():
		img.decompress()
	# Ступени мип-карты пересобираются: правка пикселей трогает только верхнюю,
	# а значок на экране мелкий и рисуется с нижних (оставались белыми)
	var mips: bool = img.has_mipmaps()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c: Color = img.get_pixel(x, y)
			if c.a > 0.0:
				img.set_pixel(x, y, Color(c.r * SHOCK_RED.r, c.g * SHOCK_RED.g, c.b * SHOCK_RED.b, c.a))
	if mips:
		img.generate_mipmaps()
	_tex_shock_red = ImageTexture.create_from_image(img)
	_tex_shock_red_src = white
	return _tex_shock_red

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
## Часы подсистемы для телеметрии партии (perf_config.sys_meter, аудит 17.11.2026):
## выключено — одна проверка bool; тело такта — _process_body
const _OptSys := preload("res://scripts/perf_config.gd")
func _process(delta: float) -> void:
	if not _OptSys.sys_meter:
		_process_body(delta)
		return
	var _sys_t: int = Time.get_ticks_usec()
	_process_body(delta)
	_OptSys.sys_add("state_markers", Time.get_ticks_usec() - _sys_t)

# ─────────────────────────────────────────────────────────────────────────────
# ЕДИНЫЙ ТАКТ БЕЛОГО МИГАНИЯ (ТЗ 24.11.2026, п. 7, скриншот 235346; ручка
# perf_config.blink_sync)
# ─────────────────────────────────────────────────────────────────────────────
# Боец, его флажок и его «!» мигали тремя часами: «!» — от часов кадра со
# своей фазой у каждого слота (MARK_PULSE_SEC 1.5), флаг гирлянды — от тех же
# часов, но с периодом GARLAND_SMOOTH_SEC 1.8, а бойцы — разовой вспышкой
# _ghost_blink раз в PANIC_SOFT_SEC 2.4. Теперь фаза одна — от игровых часов
# (Unit.game_ms, на паузе стоит), плавная синусоида периода BLINK_SYNC_SEC:
# яркость «!», доля белого у флага (SquadBanner.garland_mix) и сила белой
# вспышки бойца (канал вспышки instance-цвета, ArmyCore.VisHit) — одно число
const BLINK_SYNC_SEC := 1.0
## Сила белого у бойца на гребне (та же, что у подмигивания Unit.WINK_PEAK)
const BLINK_UNIT_PEAK := 0.55
## Как часто переписывается вспышка мигающих бойцов, с (30 Гц: синусоида без ступеней на глаз)
const BLINK_PUSH_SEC := 0.033
## Срок одной записи вспышки, с: длинный — между записями ядро её почти не
## гасит (линейный спад 1.7 % за такт), а потерянный боец догаснет сам
const BLINK_HOLD_SEC := 3.0
## Бойцам без строки ядра (свой спрайт) — одна вспышка на гребне такта
const BLINK_EDGE := 0.85

## Общая фаза мигания: 0 — тёмный, 1 — белый. Одна на всю игру
static func blink_level() -> float:
	var ph: float = fposmod(float(Unit.game_ms()) / (BLINK_SYNC_SEC * 1000.0), 1.0)
	return 0.5 - 0.5 * cos(ph * TAU)

## Уровень такта на текущем кадре (считается раз в кадр в _process_body)
var _bl: float = 0.0
var _bl_prev: float = 0.0
var _blink_push_t: float = 0.0
## Кому сейчас ведётся вспышка: instance_id → Unit (снять, когда выпал из такта)
var _blink_on: Dictionary = {}
## Стендам: записей вспышки, бойцов в такте последней записью, вспышек на гребне
var blink_pushes: int = 0
var blink_units: int = 0
var blink_edges: int = 0
## Стендам: последний уровень, отданный бойцам
var blink_unit_level: float = 0.0

func _blink_units_tick(delta: float) -> void:
	_blink_push_t -= delta
	if _blink_push_t > 0.0:
		return
	_blink_push_t = BLINK_PUSH_SEC
	var edge: bool = _bl_prev < BLINK_EDGE and _bl >= BLINK_EDGE
	_bl_prev = _bl
	var lvl: float = BLINK_UNIT_PEAK * _bl
	blink_unit_level = lvl
	var core_ok: bool = _OptSM.vis_core_path and _OptSM.vis_quiet_rows
	var now: int = Unit.now_ms
	var seen: Dictionary = {}
	for key in _by_key:
		var sid: int = int(key)
		if sid <= 0:
			continue
		var s: Slot = _by_key[key]
		var panic: bool = s.pulse
		if not panic and s.kind != KIND_SHOCK:
			continue
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		for m in ((sq as Dictionary)["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned or u._ghost:
				continue
			# Ошеломление: мигает тот, кто ещё ошеломлён (как и прежняя вспышка)
			if not panic and now >= u._stun_until_ms:
				continue
			if core_ok and u._rb_bound and u._soa >= 0:
				GameManager.army.vis_hit(u._soa, lvl, BLINK_HOLD_SEC)
				seen[u.get_instance_id()] = u
			elif edge:
				u._ghost_blink()
				blink_edges += 1
	for iid in _blink_on:
		if seen.has(iid):
			continue
		var ou: Variant = _blink_on[iid]
		if ou == null or not is_instance_valid(ou):
			continue
		var uu := ou as Unit
		if uu != null and not uu.is_dead() and uu._soa >= 0:
			GameManager.army.vis_hit(uu._soa, 0.0, 0.01)
	_blink_on = seen
	blink_units = seen.size()
	blink_pushes += 1

func _process_body(delta: float) -> void:
	_t += delta
	var sync: bool = _OptSM.blink_sync
	if sync:
		_bl = blink_level()
		if not _by_key.is_empty() or not _blink_on.is_empty():
			_blink_units_tick(delta)
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = REFRESH_SEC
		_refresh()
	if not _leaving.is_empty():
		_tick_leaving(delta)
	_tip_update()
	if _by_key.is_empty():
		return
	var smooth: bool = _OptSM.marker_smooth
	var k: float = clampf(delta * FOLLOW_K, 0.0, 1.0)
	for key in _by_key:
		var s: Slot = _by_key[key]
		if smooth:
			# Точка отряда — каждый кадр (значок вне кадра и в тумане держит прежнюю)
			if int(key) > 0 and GameManager.squads.has(int(key)):
				var tp: Vector3 = _squad_point(int(key), s.pulse and _OptSM.marker_lead)
				if tp.is_finite():
					# ── УПРЕЖДЕНИЕ (ТЗ 16.12.2026, п. 5) ── пружина отстаёт от
					# бегущего отряда на скорость × SMOOTH_SEC (у кабанов в
					# панике — 2-3 м: «!» бежал позади). Точка сдвигается вперёд
					# на ту же величину по сглаженной скорости отряда; скачок
					# медианы (перестановка бойцов) скоростью не считается
					if _OptSM.marker_lead:
						if s.tprev.is_finite() and delta > 0.0001:
							var v: Vector3 = (tp - s.tprev) / delta
							v.y = 0.0
							if v.length_squared() > LEAD_V_MAX * LEAD_V_MAX:
								v = s.tvel
							s.tvel = s.tvel.lerp(v, clampf(delta / LEAD_TAU, 0.0, 1.0))
						s.tprev = tp
						tp += s.tvel * SMOOTH_SEC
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
		if s.pulse and _OptSM.panic_garland:
			_garland_tick(s, int(key))
		elif s.pulse and _OptSM.panic_marker_soft:
			# Письмо 12.11.2026 (вечер): «мигает как аварийный маячок» — паника
			# всегда БЕЛЫЙ «!» и мягкое дыхание гирляндой (жёлтый — только отход)
			if not s.white:
				s.white = true
				_white_look(s)
			var phs: float = _t / PANIC_SOFT_SEC + s.phase / TAU
			var br: float = 0.5 + 0.5 * cos(phs * TAU)
			br = br * br * (3.0 - 2.0 * br)
			if sync:
				br = _bl
			s.spr.modulate = Color(1.0, 1.0, 1.0, (PANIC_SOFT_MIN + (1.0 - PANIC_SOFT_MIN) * br) * s.fade)
		elif s.pulse:
			# Плавное затухание по косинусу; на дне (значок почти погас) лист
			# меняется жёлтый ↔ белый — мигание без скачка
			var ph: float = _t / PANIC_PULSE_SEC
			var a: float = 0.5 + 0.5 * cos(ph * TAU)
			var want_white: bool = (int(floor(ph + 0.5)) % 2) == 1
			if want_white != s.white:
				s.white = want_white
				if want_white:
					_white_look(s)
				else:
					s.spr.texture = alert_texture()
			s.spr.modulate = Color(1.0, 1.0, 1.0, (PANIC_ALPHA_MIN + (1.0 - PANIC_ALPHA_MIN) * a) * s.fade)
		elif _OptSM.marker_pulse and (s.kind == KIND_SHOCK or s.kind == KIND_STUCK
				or (sync and _OptSM.blink_sync_queue and s.kind == KIND_QUEUE)):
			# ТЗ 18.11.2026 (четвёртое письмо): знак вспыхивал один раз (появление)
			# и замирал. Теперь дышит постоянно: плавно разгорается и затухает,
			# чуть чаще и мягче паники; у каждого значка своя фаза
			var php: float = _t / MARK_PULSE_SEC + s.phase / TAU
			var bp: float = 0.5 + 0.5 * cos(php * TAU)
			bp = bp * bp * (3.0 - 2.0 * bp)
			if sync:
				bp = _bl
			var ef: float = s.fade * s.fade * (3.0 - 2.0 * s.fade)
			s.spr.modulate = Color(1.0, 1.0, 1.0, (MARK_PULSE_MIN + (1.0 - MARK_PULSE_MIN) * bp) * ef)

## ── ГИРЛЯНДА ПАНИКИ (ТЗ 22.11.2026, п. Б2, ручка panic_garland) ───────────
## Крупный скруглённый белый «!» размером со знамя мигает вместе с флагом
## отряда: горит «!» — флаг белый, гаснет — флаг стороны. Такт общий на всех
## паникующих (как лампочки одной гирлянды); смена флага — только на смене
## такта, перестройки текстуры нет (SquadBanner.garland_set меняет квад)
const GARLAND_SEC := 0.55
const GARLAND_DIM := 0.25
## Плавный перелив (panic_garland_smooth): полный цикл цвет → белый → цвет, с;
## нижняя яркость «!»; шаг доли белого, ниже которого флаг не переписывается
const GARLAND_SMOOTH_SEC := 1.8
const GARLAND_SMOOTH_DIM := 0.4
const GARLAND_MIX_STEP := 0.03
## Высота значка паники, м: со знамя (BannerArt.H × SquadBanner.PIXEL_SIZE ≈ 1.46)
const PANIC_ICON_H := 1.35
static var _tex_panic_round: ImageTexture = null

func _garland_tick(s: Slot, sid: int) -> void:
	var tex: ImageTexture = panic_round_texture()
	if s.spr.texture != tex:
		s.spr.texture = tex
		s.spr.pixel_size = PANIC_ICON_H / float(tex.get_height())
	if _OptSM.panic_garland_smooth:
		# ТЗ 22.11.2026 (день), п. 6: «как импульс» → плавный перелив. Доля
		# белого — косинус без ступеней с короткой «полкой» белого на гребне,
		# чтобы белый читался чётко; «!» светится в такт флагу
		var phs: float = fposmod(_t / GARLAND_SMOOTH_SEC, 1.0)
		var wv: float = 0.5 - 0.5 * cos(phs * TAU)
		wv = clampf(wv * 1.15, 0.0, 1.0)
		wv = wv * wv * (3.0 - 2.0 * wv)
		# Единый такт (blink_sync): та же синусоида, что у бойца и «!»
		if _OptSM.blink_sync:
			wv = _bl
		s.spr.modulate = Color(1.0, 1.0, 1.0, (GARLAND_SMOOTH_DIM + (1.0 - GARLAND_SMOOTH_DIM) * wv) * s.fade)
		var want_on: bool = wv > 0.5
		if want_on != s.white:
			s.white = want_on
			garland_flips += 1
		if absf(wv - s.gmix) > GARLAND_MIX_STEP or (wv <= 0.0 and s.gmix > 0.0) or (wv >= 1.0 and s.gmix < 1.0):
			s.gmix = wv
			var sq2: Variant = GameManager.squads.get(sid)
			if sq2 != null:
				var b2: Variant = (sq2 as Dictionary).get("banner")
				if b2 != null and is_instance_valid(b2) and (b2 as Node).has_method("garland_mix"):
					b2.garland_mix(wv)
		return
	var ph: float = fposmod(_t / GARLAND_SEC, 2.0)
	var on: bool = ph < 1.0
	# Мягкие края вспышки: 15 % такта на разгорание и угасание
	var f: float = ph if on else ph - 1.0
	var edge: float = clampf(minf(f, 1.0 - f) / 0.15, 0.0, 1.0)
	var lvl: float = (GARLAND_DIM + (1.0 - GARLAND_DIM) * edge) if on else GARLAND_DIM
	s.spr.modulate = Color(1.0, 1.0, 1.0, lvl * s.fade)
	if on != s.white:
		s.white = on
		garland_flips += 1
		var sq: Variant = GameManager.squads.get(sid)
		if sq != null:
			var b: Variant = (sq as Dictionary).get("banner")
			if b != null and is_instance_valid(b) and (b as Node).has_method("garland_set"):
				b.garland_set(on)

var garland_flips: int = 0

## Скруглённый белый «!» с тёмной обводкой — рисуется расстоянием до фигур
## (капсула-черта и круг-точка), сглаженно, один раз
static func panic_round_texture() -> ImageTexture:
	if _tex_panic_round != null:
		return _tex_panic_round
	var w: int = 72
	var h: int = 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx: float = w * 0.5
	var ay: float = 18.0
	var by: float = 78.0
	var rt: float = 15.0    # полуширина черты вверху
	var rb: float = 10.0    # полуширина черты внизу (капля)
	var dy: float = 106.0
	var dr: float = 12.5
	var ol: float = 4.0     # обводка
	for y in range(h):
		for x in range(w):
			var px: float = float(x) + 0.5
			var py: float = float(y) + 0.5
			var t: float = clampf((py - ay) / (by - ay), 0.0, 1.0)
			var qy: float = lerpf(ay, by, t)
			var rr: float = lerpf(rt, rb, t)
			var d1: float = Vector2(px - cx, py - qy).length() - rr
			var d2: float = Vector2(px - cx, py - dy).length() - dr
			var d: float = minf(d1, d2)
			var a_out: float = clampf(0.5 - (d - ol), 0.0, 1.0)
			if a_out <= 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var a_in: float = clampf(0.5 - d, 0.0, 1.0)
			# Белое тело с лёгкой тенью к низу, тёмная обводка
			var body := Color(1.0, 1.0, 1.0).lerp(Color(0.86, 0.88, 0.92), clampf((py - ay) / float(h), 0.0, 1.0) * 0.6)
			var c: Color = Color(0.10, 0.08, 0.07).lerp(body, a_in)
			c.a = a_out
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	_tex_panic_round = ImageTexture.create_from_image(img)
	return _tex_panic_round

## Полый белый «!» предпаники: тот же силуэт, что у паники, но внутри прозрачно —
## белый контур в тёмной обводке с обеих сторон. Паника «заполняет» его (panic_round_texture)
static var _tex_panic_hollow: ImageTexture = null
static func panic_hollow_texture() -> ImageTexture:
	if _tex_panic_hollow != null:
		return _tex_panic_hollow
	var w: int = 72
	var h: int = 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx: float = w * 0.5
	var ay: float = 18.0
	var by: float = 78.0
	var rt: float = 15.0
	var rb: float = 10.0
	var dy: float = 106.0
	var dr: float = 12.5
	var ol: float = 3.0      # тёмная обводка снаружи
	var band: float = 5.0    # белый контур
	var il: float = 2.0      # тёмная кромка изнутри
	for y in range(h):
		for x in range(w):
			var px: float = float(x) + 0.5
			var py: float = float(y) + 0.5
			var t: float = clampf((py - ay) / (by - ay), 0.0, 1.0)
			var qy: float = lerpf(ay, by, t)
			var rr: float = lerpf(rt, rb, t)
			var d1: float = Vector2(px - cx, py - qy).length() - rr
			var d2: float = Vector2(px - cx, py - dy).length() - dr
			var d: float = minf(d1, d2)
			# Покрытие кольца: снаружи до ol, внутрь до band + il
			var a: float = clampf(0.5 - (d - ol), 0.0, 1.0) * clampf(0.5 + (d + band + il), 0.0, 1.0)
			if a <= 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var wht: float = clampf(0.5 - d, 0.0, 1.0) * clampf(0.5 + (d + band), 0.0, 1.0)
			var c: Color = Color(0.10, 0.08, 0.07).lerp(Color(1.0, 1.0, 1.0), wht)
			c.a = a
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	_tex_panic_hollow = ImageTexture.create_from_image(img)
	return _tex_panic_hollow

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
	s.tprev = Vector3.INF
	s.tvel = Vector3.ZERO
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
					_alert_look(ss)
					ss.spr.modulate = Color(1.0, 1.0, 1.0, 1.0)
					if ss.gmix > 0.0:
						# Флаг, оставшийся в переливе, — обратно в цвет стороны
						var bb: Variant = sq.get("banner")
						if bb != null and is_instance_valid(bb) and (bb as Node).has_method("garland_mix"):
							bb.garland_mix(0.0)
					ss.gmix = -1.0
			if panic:
				_panic_wink(sq, now)
	_refresh_lone(now, cam)
	_refresh_worker_groups(cam)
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
	# Единый такт (blink_sync): бойцов ведёт _blink_units_tick в фазе значка
	if _OptSM.blink_sync:
		return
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
	if _OptSM.castle_slots_2_8 and bool(sq.get("heal_queue", false)) and sq.get("heal_wait_cs") != null:
		return KIND_QUEUE
	if _OptSM.prepanic and now < int(sq.get("prepanic_until_ms", 0)):
		return KIND_PREPANIC
	var stuck: bool = _stuck_fresh(sid, sq, now)
	var alert: bool = _alert_live(sid, sq, now)
	# Рабочие игрока — одним «?» на кучку (_refresh_worker_groups), не по одному
	if stuck and not (_OptSM.worker_stuck_mark and int(sq["faction"]) == Constants.FACTION_PLAYER
			and String(sq["type"]) == "worker"):
		return KIND_STUCK
	if alert:
		return KIND_ALERT
	var shk: Variant = sq.get("shock_ms")
	if shk != null and now - int(shk) < SHOCK_HOLD_MS:
		return KIND_SHOCK
	# Знак висит, пока ошеломлён хоть один вставший (ТЗ 18.11.2026: шок 6 с)
	if shk != null and now < int(sq.get("shock_until_ms", 0)):
		return KIND_SHOCK
	return 0

# ─────────────────────────────────────────────────────────────────────────────
# ПОДСКАЗКА У БЕЛОГО «!» (ТЗ 18.11.2026, п. 3)
# ─────────────────────────────────────────────────────────────────────────────
const TIP_SHOCK_CAV := "Ошеломлены ударом конницы"
const TIP_SHOCK := "Ошеломлены"
## ТЗ 25.11.2026, п. 3: подпись по роду ударившего (Unit.SHOCK_SRC_*)
const TIP_SHOCK_BOAR := "Ошеломлены ударом свино-конницы"
const TIP_SHOCK_TROLL := "Ошеломлены ударом троллей"
## ТЗ 07.12.2026 вечер, п. 11: источник — Свинобосс (Unit.SHOCK_SRC_BOSS)
const TIP_SHOCK_BOSS := "Ошеломлены Свинобоссом"
## ТЗ 18.11.2026 (четвёртое письмо): подписи остальных значков
const TIP_PANIC := "Паникует"
const TIP_PREPANIC := "На грани паники"
const TIP_RETREAT := "Отступает в замок для восстановления"
const TIP_STUCK := "Растерян"
## ТЗ 23.11.2026 (макет 2 + 8): ждёт места в лазарете у полной крепости
const TIP_QUEUE := "Жду свою очередь в лазарет"
## Подпись «выезжает» слева направо: столько знаков в секунду
const TIP_TYPE_CPS := 45.0
var _tip_key: int = 0
var _tip_chars: float = 0.0

## Текст подписи значка по ключу слота ("" — значка нет)
func tip_for(key: int) -> String:
	var sv: Variant = _by_key.get(key)
	if sv == null:
		return ""
	var s: Slot = sv
	if s.kind == KIND_STUCK:
		return _WStuck.TIP if is_worker_key(key) else TIP_STUCK
	if s.kind == KIND_SHOCK:
		var sq: Variant = GameManager.squads.get(key)
		var src: int = int((sq as Dictionary).get("shock_src", 0)) if sq != null else 0
		if src == Unit.SHOCK_SRC_BOAR:
			return TIP_SHOCK_BOAR
		if src == Unit.SHOCK_SRC_BOSS:
			return TIP_SHOCK_BOSS
		if src == Unit.SHOCK_SRC_TROLL:
			return TIP_SHOCK_TROLL
		return TIP_SHOCK_CAV if src == Unit.SHOCK_SRC_CAV else TIP_SHOCK
	if s.kind == KIND_ALERT:
		return TIP_PANIC if s.pulse or GameManager.squad_panicked(key) else TIP_RETREAT
	if s.kind == KIND_QUEUE:
		return TIP_QUEUE
	if s.kind == KIND_PREPANIC:
		return TIP_PREPANIC
	return ""
## Радиус наведения на значок, пикселей экрана
const TIP_PX := 30.0
var _tip_layer: CanvasLayer = null
var _tip_label: Label = null
## Над каким отрядом сейчас показана подсказка (0 — нет); стендам
var tip_sid: int = 0

func tip_text() -> String:
	return _tip_label.text if _tip_label != null and _tip_label.visible else ""

## Подсказка под курсором: значок ошеломления ближе TIP_PX к точке экрана
func tip_at(mouse: Vector2, cam: Camera3D) -> int:
	var best: int = 0
	var bd: float = TIP_PX * TIP_PX
	if cam == null:
		return 0
	for key in _by_key:
		var s: Slot = _by_key[key]
		if s.kind == 0 or s.leaving or not s.spr.visible:
			continue
		var wp: Vector3 = s.spr.global_position
		if cam.is_position_behind(wp):
			continue
		var d2: float = cam.unproject_position(wp).distance_squared_to(mouse)
		# Очередь в лазарет (ТЗ 23.11.2026): подпись и при наведении на САМ
		# отряд — круг QUEUE_HOVER_M вокруг точки на земле под значком
		if s.kind == KIND_QUEUE and d2 > bd:
			var gp: Vector3 = Vector3(s.cur.x, GameManager.get_terrain_height(s.cur.x, s.cur.z) + 0.8, s.cur.z)
			if not cam.is_position_behind(gp):
				var gs: Vector2 = cam.unproject_position(gp)
				var rpx: float = cam.unproject_position(gp + cam.global_transform.basis.x * QUEUE_HOVER_M).distance_to(gs)
				var dg: float = gs.distance_squared_to(mouse)
				if dg <= rpx * rpx:
					d2 = minf(dg, bd)
		if d2 <= bd:
			bd = d2
			best = int(key)
	return best

## Радиус наведения на отряд в очереди лазарета, м мира
const QUEUE_HOVER_M := 4.5

func _tip_update() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var sid: int = 0
	if not _by_key.is_empty():
		sid = tip_at(vp.get_mouse_position(), vp.get_camera_3d())
	tip_sid = sid
	if sid == 0:
		if _tip_label != null:
			_tip_label.visible = false
		return
	if _tip_label == null:
		_tip_layer = CanvasLayer.new()
		_tip_layer.layer = 90
		add_child(_tip_layer)
		_tip_label = Label.new()
		_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tip_label.add_theme_font_size_override("font_size", 13)
		_tip_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
		_tip_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0))
		_tip_label.add_theme_constant_override("outline_size", 5)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.05, 0.08, 0.82)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(4)
		_tip_label.add_theme_stylebox_override("normal", sb)
		_tip_layer.add_child(_tip_label)
	var txt: String = tip_for(sid)
	if txt == "":
		_tip_label.visible = false
		tip_sid = 0
		return
	# «Бегущая строка»: подпись набирается слева направо при наведении
	if sid != _tip_key or _tip_label.text != txt or not _tip_label.visible:
		_tip_key = sid
		_tip_chars = 0.0
		_tip_label.text = txt
		# ТЗ 22.11.2026, п. Б2: плашка по длине слова (Label сам не сжимается)
		_tip_label.size = Vector2.ZERO
	if _OptSM.marker_tip_instant:
		_tip_label.visible_characters = -1
	else:
		_tip_chars = minf(_tip_chars + get_process_delta_time() * TIP_TYPE_CPS, float(txt.length()))
		_tip_label.visible_characters = maxi(1, int(_tip_chars))
	_tip_label.visible = true
	_tip_label.position = vp.get_mouse_position() + Vector2(16.0, 18.0)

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
## Очередь за своими: цель не дальше этого и её отряд бьют
const QUEUE_NEAR_M := 14.0
## Стендам: сколько раз «?» не зажёгся из-за очереди за своими
static var queue_skips: int = 0
static func _queued_behind(u: Unit, tg: Unit) -> bool:
	if tg.squad_id <= 0 or not GameManager.squad_hit_recently(tg.squad_id):
		return false
	var a: Vector3 = u.global_position
	var b: Vector3 = tg.global_position
	var dx: float = b.x - a.x
	var dz: float = b.z - a.z
	return dx * dx + dz * dz <= QUEUE_NEAR_M * QUEUE_NEAR_M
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
				# ОЧЕРЕДЬ ЗА СВОИМИ — НЕ ТУПИК (ТЗ 15.11.2026): вторая линия стоит
				# у цели, которую уже рубят (отряд цели бьют), до неё рукой подать —
				# дороги не «нет», её занимают дерущиеся. Знака нет вовсе
				if _OptSM.stall_mark_queue and tg is Unit and _queued_behind(u, tg as Unit):
					queue_skips += 1
					return INF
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
## Скорость точки отряда, выше которой смещение считается скачком медианы, м/с
const LEAD_V_MAX := 16.0
## Сглаживание скорости точки, с
const LEAD_TAU := 0.2
## Потолок состава, для которого центр паникующего считается вживую каждый кадр
const LIVE_CENTRE_MAX := 120

func _squad_point(sid: int, live: bool = false) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return Vector3.INF
	var sq: Dictionary = raw
	# Паникующий отряд бежит: кэш центра (раз в несколько кадров) отставал —
	# центр берётся вживую по составу
	if live and (sq["members"] as Array).size() <= LIVE_CENTRE_MAX:
		var lm: Vector3 = GameManager._centroid_of(sq["members"])
		if lm != Vector3.ZERO:
			c = Vector2(lm.x, lm.z)
	if not c.is_finite():
		var m: Vector3 = GameManager._centroid_of(sq["members"])
		if m == Vector3.ZERO:
			return Vector3.INF
		c = Vector2(m.x, m.z)
	var fac: int = int(sq.get("faction", 0))
	if fac != Constants.FACTION_PLAYER and GameManager.fog != null \
			and bool(GameManager.fog.get("enabled")) and not GameManager.fog.is_lit(c.x, c.y):
		return Vector3.INF
	var y: float = SQUAD_Y
	if _OptSM.white_mark_big:
		var ty: Variant = SQUAD_Y_TALL.get(sq.get("type"))
		if ty != null:
			y = float(ty)
	return Vector3(c.x, GameManager.get_terrain_height(c.x, c.y) + y, c.y)

## Высота значка над гигантом, м (ТЗ 23.11.2026): у тролля рисунок ~7.4 м с
## растяжкой (снимок qa_state_markers/Shock), и «!» на SQUAD_Y 4.2 ложился ему
## на грудь. Остальные — SQUAD_Y
const SQUAD_Y_TALL := {"troll": 8.2}

## ── «?» НАД КУЧКОЙ ЗАСТРЯВШИХ РАБОЧИХ ИГРОКА (ТЗ 17.12.2026, ручка
## worker_stuck_mark) ── один значок на кучку (scripts/WorkerStuck.gd), ключ
## слота — WORKER_KEY0 − номер кучки (у отряда ключ > 0, у одиночки — −id узла)
const _WStuck := preload("res://scripts/WorkerStuck.gd")
const WORKER_KEY0 := -1
const WORKER_KEY_MIN := -64

static func is_worker_key(key: int) -> bool:
	return key <= WORKER_KEY0 and key >= WORKER_KEY_MIN

func _refresh_worker_groups(cam: Camera3D) -> void:
	if not _OptSM.worker_stuck_mark:
		return
	_WStuck.refresh(get_tree())
	for i in range(_WStuck.centres.size()):
		var c: Vector3 = _WStuck.centres[i]
		_place(WORKER_KEY0 - i, KIND_STUCK,
			Vector3(c.x, GameManager.get_terrain_height(c.x, c.z) + SQUAD_Y * 0.7, c.z), cam)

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
		var tex: ImageTexture = alert_texture() if kind == KIND_ALERT else (alert_white_texture() if kind == KIND_SHOCK or kind == KIND_QUEUE else stuck_texture())
		s.pulse = false
		s.white = kind == KIND_SHOCK or kind == KIND_QUEUE
		if s.gmix > 0.0 and key > 0:
			# Флаг, оставшийся в переливе паники, — обратно в цвет стороны
			var sqg: Variant = GameManager.squads.get(key)
			if sqg != null:
				var bg: Variant = (sqg as Dictionary).get("banner")
				if bg != null and is_instance_valid(bg) and (bg as Node).has_method("garland_mix"):
					bg.garland_mix(0.0)
		s.gmix = -1.0
		s.spr.texture = tex
		s.spr.pixel_size = icon_h() / float(tex.get_height())
		if kind == KIND_PREPANIC:
			var ht: ImageTexture = panic_hollow_texture()
			s.white = true
			s.spr.texture = ht
			s.spr.pixel_size = PANIC_ICON_H / float(ht.get_height())
			s.spr.modulate = Color(1.0, 1.0, 1.0, s.fade)
		elif kind == KIND_ALERT:
			_alert_look(s)
		elif kind == KIND_SHOCK or kind == KIND_QUEUE:
			_white_look(s, kind == KIND_SHOCK and _OptSM.shock_mark_red)
	s.target = p
	s.seen = true

## «!» отхода (паника прошла, отряд идёт/ждёт в крепость): ТЗ 22.11.2026 (день),
## п. 6 — тот же крупный скруглённый белый «!», что у паники, но без мигания
## (ручка retreat_alert_big); без ручки — прежний мелкий значок
func _alert_look(s: Slot) -> void:
	var tex: ImageTexture = panic_round_texture() if _OptSM.retreat_alert_big else alert_texture()
	var h: float = PANIC_ICON_H if _OptSM.retreat_alert_big else icon_h()
	s.spr.texture = tex
	s.spr.pixel_size = h / float(tex.get_height())

## ── ВСЕ БЕЛЫЕ «!» ОДНОГО РАЗМЕРА (ТЗ 23.11.2026, п. 1, ручка white_mark_big) ──
## Мелкий белый «!» над троллями и в замесе — это знак ошеломления KIND_SHOCK
## (сбитые с ног встали: удар тролля, туши, натиск конницы): лист
## alert_white.png высотой icon_h() = ICON_H_SLIM 0.62 м против 1.35 м у
## паники — рисунок «!» 0.60 × 0.14 м против 1.27 × 0.40 м, по площади в ~6 раз
## меньше. Теперь любой белый «!» — тот же скруглённый лист паники высотой
## PANIC_ICON_H в мировых метрах (от рода бойца и пикселя его спрайта не зависит)
## red — знак ошеломления (ТЗ 25.11.2026, п. 3): тот же лист, залитый красным;
## паника, отход и очередь в лазарет остаются белыми
func _white_look(s: Slot, red: bool = false) -> void:
	var big: bool = _OptSM.white_mark_big
	var tex: ImageTexture = panic_round_texture() if big else alert_white_texture()
	if red:
		tex = shock_red_texture(tex)
	s.spr.texture = tex
	s.spr.pixel_size = (PANIC_ICON_H if big else icon_h()) / float(tex.get_height())

## Высота значка над отрядом в метрах мира (стендам: сверка размеров)
func icon_world_h(key: int) -> float:
	var sv: Variant = _by_key.get(key)
	if sv == null:
		return 0.0
	var s: Slot = sv
	if s.spr.texture == null:
		return 0.0
	return s.spr.pixel_size * float(s.spr.texture.get_height())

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

## ── ЖЁЛТОГО «!» БОЛЬШЕ НЕТ (ТЗ 19.11.2026, п. 2, ручка marker_white_alert) ──
## Паника — белый «!» плавно мигает; отход в крепость — тот же белый, ровный.
## Листы — аккуратные рисунки tools/make_marker_icons.py (alert_white.png,
## stuck.png), обрезанные до долей 3:4; значок вдвое меньше (ICON_H_SLIM)
const ICON_H_SLIM := 0.62
const ALERT_PNG := "res://assets/ui/markers/alert_white.png"
const STUCK_PNG := "res://assets/ui/markers/stuck.png"
static func _png_tex(path: String) -> ImageTexture:
	if not ResourceLoader.exists(path):
		return null
	var t := load(path) as Texture2D
	var img: Image = t.get_image() if t != null else null
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	var h: int = img.get_height()
	var w: int = h * 3 / 4
	var x0: int = maxi((img.get_width() - w) / 2, 0)
	var out: Image = img.get_region(Rect2i(x0, 0, mini(w, img.get_width()), h))
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)

static func icon_h() -> float:
	return ICON_H_SLIM if _OptSM.marker_white_alert else ICON_H

static func alert_texture() -> ImageTexture:
	if _OptSM.marker_white_alert:
		return alert_white_texture()
	if _tex_alert == null:
		_tex_alert = _glyph_texture(GLYPH_ALERT, Color(1.0, 0.86, 0.22),
			Color(0.86, 0.58, 0.08), Color(1.0, 0.97, 0.70))
	return _tex_alert

## Белый «!» — второй лист мигания паникующего отряда
static func alert_white_texture() -> ImageTexture:
	if _tex_alert_white == null and _OptSM.marker_white_alert:
		_tex_alert_white = _png_tex(ALERT_PNG)
	if _tex_alert_white == null:
		_tex_alert_white = _glyph_texture(GLYPH_ALERT, Color(1.0, 1.0, 1.0),
			Color(0.82, 0.84, 0.88), Color(1.0, 1.0, 1.0))
	return _tex_alert_white

static func stuck_texture() -> ImageTexture:
	if _tex_stuck == null and _OptSM.marker_white_alert:
		_tex_stuck = _png_tex(STUCK_PNG)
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
