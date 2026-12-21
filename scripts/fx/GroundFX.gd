extends Node3D

## ═══════════════════════════════════════════════════════════════════════════
## ПЫЛЬ, ДЫМ, ОГОНЬ И БРЫЗГИ (ТЗ 03.11.2026, четвёртое письмо; 05.11.2026,
## второе письмо, пп. 1 и 9)
## ═══════════════════════════════════════════════════════════════════════════
## Листы владельца из assets/environment/resources/Tools: Dust_01/02,
## Fire_01-03, Water Splash. Каждый лист — ОДИН MultiMesh на пул экземпляров
## (кольцо: новый забирает самый старый), кадр, подъём и угасание листает
## шейдер (shaders/mm_flipbook.gdshader) от часов партии. Узлов на вспышку нет.
##
## ── КОГДА ПЫЛИТ: ШКАЛА Unit.dust_kick() ────────────────────────────────────
##   0 — стоит/упёрся;            1 — ШАГ: пылит только толпа (dust_crowd_min),
##                                     туша — чуть-чуть всегда;
##   2 — ОТХОД в крепость: немного; 3 — БЕГ: паника, бег по приказу, конница;
##   4 — УСКОРЕНИЕ: рывок «вольно», рывок «Яростной атаки», натиск конницы,
##       разгон и таран Свинобосса — вспышка гуще, крупнее и дольше.
## Свинобосс переопределяет dust_kick (таран = 4).
##
## ── НЕ ПЕРЕУСЕРДСТВОВАТЬ (п. 1 второго письма 05.11) ──────────────────────
## Солдаты мелкие, и пыль под каждым превращалась в кашу. Опрос раз в
## DUST_TICK по отрядам, бойцы — выборкой (один на DUST_STRIDE состава,
## у конницы — на CAV_STRIDE: всадников мало, а пылит каждый), жребий по силе,
## потолок DUST_MAX_PER_TICK облачков за такт на всю карту, вне кадра и под
## туманом не пылит. Облачко МЕЛЬЧЕ и ПРОЗРАЧНЕЕ прежнего, но живёт вдвое
## дольше и тает плавно (fade_out в шейдере): шлейф, а не щелчки.
## Тумблер «Эффект пыли» в «Графике» (game_settings.dust_fx), огонь и дым —
## свой тумблер (fire_fx).
##
## ── ДЫМ И ОГОНЬ НА ПОСТРОЙКАХ: ЭВОЛЮЦИЯ, А НЕ ЩЕЛЧОК (п. 7) ───────────────
## Прежде постройка ниже 70 % запаса ВСПЫХИВАЛА сразу. Теперь по доле запаса:
## ниже SMOKE_FROM — одна точка сажи, ниже SMOKE_MORE — 2-3 точки, ниже
## FIRE_FROM — в дыму пробиваются очаги, ниже FIRE_BIG — большое пламя по всей
## крыше. ТОЧКИ УСТОЙЧИВЫ: считаются от get_instance_id() постройки один раз
## (fire_points), а не жребием на каждый такт, число — от ширины рисунка
## (башня — одна, крепость — до четырёх). Дым — тот же лист Dust_01 с
## пепельным tint, медленным подъёмом, долгой жизнью и низкой альфой, поверх
## постройки (depth_test_disabled), как огонь.
##
## ── ВОЗРОЖДЕНИЕ МОНАХОМ (п. 9) ─────────────────────────────────────────────
## raise_cloud(): крупный puff Dust_02 (белое облако → комки → частицы →
## рассеивание — референс владельца) в точке подъёма, а боец МАТЕРИАЛИЗУЕТСЯ:
## первые RAISE_HIDE_SEC снят с отрисовки (set_draw(false), как гарнизон), и
## показывается, пока облако ещё плотное.
## ── БРЫЗГИ ─────────────────────────────────────────────────────────────────
## Unit.drown() — сбитый тараном/натиском в реку тонет: всплеск и звук
## water_splash, без возгласа и без тела.

const _GS := preload("res://scripts/game_settings.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const DIR := "res://assets/environment/resources/Tools/"

const SHEET_DUST1 := 0
const SHEET_DUST2 := 1
const SHEET_FIRE1 := 2
const SHEET_FIRE2 := 3
const SHEET_FIRE3 := 4
const SHEET_SPLASH := 5
const SHEET_SMOKE := 6
## След снаряда (ТЗ 13.11.2026): белый — ТОЛЬКО у болта баллисты и ядра
## катапульты; свой лист, чтобы тон пыли (dust_tint) его не перекрашивал
const SHEET_TRACE := 7
## [файл, кадров, пул, поверх постройки, угасание с доли жизни].
## Огонь и дым рисуются без теста глубины: рисунок постройки пишет глубину
## своей передней грани, и языки на крыше уходили за стену (оконный снимок
## qa_dust_fx/Shot). Угасание: пыль и дым тают с трети жизни, огонь и
## брызги — только у самого конца (их ленты сами «догорают» по кадрам)
const SHEETS := [
	["Dust_01.png", 8, 320, false, 0.35],
	["Dust_02.png", 10, 160, false, 0.35],
	["Fire_01.png", 8, 96, true, 0.75],
	["Fire_02.png", 10, 96, true, 0.75],
	["Fire_03.png", 12, 96, true, 0.75],
	["Water Splash.png", 9, 32, false, 0.65],
	["Dust_01.png", 8, 160, true, 0.3],
	["Dust_01.png", 8, 96, false, 0.35],
]
## ── ПЫЛЬ: РУЧКИ (ТЗ 04.11.2026) ─────────────────────────────────────────────
## Статики, а не константы: их крутят ползунки песочницы («Пыль») на лету.
## Владелец: пыль БЕЛАЯ (землистый тон снят; серо-коричневое — только дым
## пожара), МЕЛКАЯ у всех бойцов, КРУПНАЯ (Dust_02) только у туш (тролль,
## гигант, Свинобосс), у рабочих — нет вовсе; облачка не под каждой моделью
## (толпа превращалась в сплошное пятно), а ШЛЕЙФОМ за последними рядами.
## РАЗВОРОТ 13.11.2026: пыль снова СЕРАЯ (белый — только следы снарядов,
## SHEET_TRACE); тон пыли красит и облако возрождения, и сгусток столкновения
static var dust_tint: Color = Color(0.64, 0.62, 0.60)
## Общая густота: множитель жребия и потолка облачков за такт
static var dust_amount: float = 1.0
## Размер мелкого облачка (м) и множитель крупного у туш. 05.11: 0.95 → 0.75,
## альфа 0.55 → 0.42 — солдат ростом 1.8 м, облачко с него самого читалось кашей
static var dust_size: float = 0.75
static var dust_big_mult: float = 2.0
static var dust_alpha: float = 0.42
## Жизнь облачка, с (игровые часы). 05.11: 0.75 → 1.5 — развеивается, а не
## пропадает; угасание с dust_fade доли жизни (шейдер fade_out)
static var dust_life: float = 1.5
static var dust_fade: float = 0.35
## Скорость: дрейф назад (м/с) и подъём (м/с)
static var dust_drift: float = 0.25
static var dust_rise: float = 0.10
## Рост облачка к концу жизни, ×
static var dust_grow: float = 1.7
## Шлейф: сколько последних рядов отряда пылит (0 — все, под ногами) и
## насколько позади бойца ложится облачко (м)
static var dust_rear_rows: int = 2
static var dust_back: float = 0.6
## Разброс точки облачка поперёк и вдоль (м)
static var dust_jitter: float = 0.3
## Шаг пылит только у отряда не меньше стольких бойцов
static var dust_crowd_min: int = 12

const DUST_TICK := 0.1
const DUST_STRIDE := 10          ## один пробный боец на столько бойцов отряда
const CAV_STRIDE := 4            ## конница: всадников мало, пылит каждый
const DUST_MAX_PER_TICK := 14
const CROWD_MIN := 12
## Шкала силы (см. шапку и Unit.dust_kick)
const KICK_WALK := 1
const KICK_RETREAT := 2
const KICK_RUN := 3
const KICK_CHARGE := 4
## Вероятность облачка на пробу по силе
const DUST_P := [0.0, 0.14, 0.28, 0.42, 0.75]
## Туша шагом — совсем чуть-чуть (прежде её шаг считался бегом пехоты)
const GIANT_WALK_P := 0.08
## Толпа: жребий шага растёт с численностью — орда в 60 гоблинов пылит
## заметно, отряд в 12 — едва (множитель n/30 в этих пределах)
const CROWD_SCALE_MIN := 0.7
const CROWD_SCALE_MAX := 1.6
## Задние ряды отряда пересчитываются не чаще, чем раз в столько секунд
const REAR_REFRESH := 1.0
## Нарисованная точка дальше стольких метров от логической — замёрзла (п. 6)
const STALE_DRAW_M := 2.0
## Роды без пыли (рабочие)
const NO_DUST := {"worker": true, "goblin_worker": true}

## ── ДЫМ И ОГОНЬ: СТУПЕНИ ПО ДОЛЕ ЗАПАСА ────────────────────────────────────
const FIRE_TICK := 0.2
const SMOKE_FROM := 0.85         ## ниже — одна точка дыма
const SMOKE_MORE := 0.65         ## ниже — 2-3 точки дыма
const FIRE_FROM := 0.45          ## ниже — очаги огня в дыму
const FIRE_BIG := 0.25           ## ниже — большое пламя
const FIRE_MAX_PER_TICK := 14    ## языков и клубов вместе, на всю карту
const FIRE_POINTS_MAX := 4
## Вероятность за такт на точку: клуб дыма, малый очаг, большое пламя
const SMOKE_P := 0.3
const FIRE_P_SMALL := 0.4
const FIRE_P_BIG := 0.6
## Пепельно-коричневая сажа (владелец: серо-коричневое — только дым пожара)
## (05.11, снимок: сажа 0.44 при альфе 0.3 тонула в бурой кровле крепости)
## ТЗ 13.11.2026: дым тёмный, почти чёрный — отличается от серой пыли
const SMOKE_TINT := Color(0.13, 0.12, 0.12)
const TRACE_TINT := Color(1.0, 1.0, 1.0)

## ── ОБЛАКО ВОЗРОЖДЕНИЯ И ПАДЕНИЯ ТУШИ ──────────────────────────────────────
const RAISE_SIZE := 2.2
const RAISE_LIFE := 1.6
const RAISE_HIDE_SEC := 0.3
const FALL_LIFE := 2.4
## Сдвиг облака к камере (м), чтобы рисунок бойца/туши его не перекрывал
const FALL_TO_CAM := 0.8
const RAISE_TO_CAM := 0.3

class Sheet:
	var mmi: MultiMeshInstance3D
	var mm: MultiMesh
	var mat: ShaderMaterial
	var next: int = 0
	var size: int = 0

var _sheets: Array = []
var _rng := RandomNumberGenerator.new()
var _dust_t: float = 0.0
var _fire_t: float = 0.0
var _cursor: int = 0

## Счётчики стендам
var dust_spawned: int = 0
var fire_spawned: int = 0
var smoke_spawned: int = 0
var splash_spawned: int = 0
var dust_capped: int = 0
var raise_clouds: int = 0
var giant_falls: int = 0
## Трассировка стенду (qa_dust_fx J): [точка облачка, точка хозяина,
## рисуют ли его, в гарнизоне ли]. Включается стендом, в игре пуста
var trace: bool = false
var trace_puffs: Array = []

func _ready() -> void:
	name = "GroundFX"
	_rng.seed = 0x5D057
	for row in SHEETS:
		_sheets.append(_make_sheet(String(row[0]), int(row[1]), int(row[2]), bool(row[3]), float(row[4])))
	(_sheets[SHEET_SMOKE] as Sheet).mat.set_shader_parameter("tint", SMOKE_TINT)
	(_sheets[SHEET_TRACE] as Sheet).mat.set_shader_parameter("tint", TRACE_TINT)
	apply_dust_tint()

static var _shader_top: Shader = null
var _fade_applied: float = -1.0

## Тон и угасание пыли в оба листа (зовёт и ползунок песочницы)
func apply_dust_tint() -> void:
	for k in [SHEET_DUST1, SHEET_DUST2]:
		if k < _sheets.size():
			var m: ShaderMaterial = (_sheets[k] as Sheet).mat
			m.set_shader_parameter("tint", dust_tint)
			m.set_shader_parameter("fade_out", clampf(dust_fade, 0.05, 0.95))
	_fade_applied = dust_fade

func _make_sheet(file: String, frames: int, pool: int, on_top: bool, fade_out: float) -> Sheet:
	var s := Sheet.new()
	s.size = pool
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	s.mm = MultiMesh.new()
	s.mm.transform_format = MultiMesh.TRANSFORM_3D
	s.mm.mesh = q
	s.mm.instance_count = pool
	# Мёртвые экземпляры: рождение в далёком прошлом — шейдер их сворачивает
	var dead := Transform3D(Basis(Vector3(-1e6, 1.0, 0.0), Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	for i in range(pool):
		s.mm.set_instance_transform(i, dead)
	s.mm.custom_aabb = AABB(Vector3(-4096, -64, -4096), Vector3(8192, 256, 8192))
	s.mat = ShaderMaterial.new()
	var sh: Shader = load("res://shaders/mm_flipbook.gdshader")
	if on_top:
		if _shader_top == null:
			_shader_top = Shader.new()
			_shader_top.code = sh.code.replace("shadows_disabled;", "shadows_disabled, depth_test_disabled;")
		sh = _shader_top
		s.mat.render_priority = 2
	s.mat.shader = sh
	var path: String = DIR + file
	if ResourceLoader.exists(path):
		s.mat.set_shader_parameter("sheet", load(path))
	s.mat.set_shader_parameter("frames", float(frames))
	s.mat.set_shader_parameter("fade_out", fade_out)
	s.mmi = MultiMeshInstance3D.new()
	s.mmi.name = file.get_basename().replace(" ", "_") + ("_top" if on_top else "")
	s.mmi.multimesh = s.mm
	s.mmi.material_override = s.mat
	s.mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.mmi.extra_cull_margin = 16384.0
	add_child(s.mmi)
	return s

## Часы эффектов: часы партии от начала (на паузе стоят), малое число — точность
static func _clock() -> float:
	return Unit.game_sec - Unit.GAME_CLOCK_ORIGIN_SEC

## Одна вспышка. pos — точка на земле (низ облачка)
func puff(sheet: int, pos: Vector3, size: float, life: float, drift: Vector3,
		alpha: float, grow: float = 1.25) -> void:
	var s := _sheets[sheet] as Sheet
	var i: int = s.next
	s.next = (i + 1) % s.size
	var flip: float = 1.0 if _rng.randf() < 0.5 else -1.0
	var b := Basis(Vector3(_clock(), life, size), drift, Vector3(flip, alpha, grow))
	s.mm.set_instance_transform(i, Transform3D(b, pos))

## Сколько экземпляров живо в листе прямо сейчас (стенду)
func live_count(sheet: int) -> int:
	var s := _sheets[sheet] as Sheet
	var now: float = _clock()
	var n := 0
	for i in range(s.size):
		var b: Basis = s.mm.get_instance_transform(i).basis
		if now - b.x.x < b.x.y:
			n += 1
	return n

## Часы подсистемы для телеметрии партии (perf_config.sys_meter, аудит 17.11.2026):
## выключено — одна проверка bool; тело такта — _process_body
const _OptSys := preload("res://scripts/perf_config.gd")
func _process(delta: float) -> void:
	if not _OptSys.sys_meter:
		_process_body(delta)
		return
	var _sys_t: int = Time.get_ticks_usec()
	_process_body(delta)
	_OptSys.sys_add("ground_fx", Time.get_ticks_usec() - _sys_t)

func _process_body(delta: float) -> void:
	var now: float = _clock()
	for s in _sheets:
		(s as Sheet).mat.set_shader_parameter("now", now)
	if dust_fade != _fade_applied:
		apply_dust_tint()
	if get_tree().paused:
		return
	_materialize(now)
	_dust_t += delta
	if _dust_t >= DUST_TICK:
		_dust_t = fmod(_dust_t, DUST_TICK)
		if _GS.dust_fx():
			_dust_pass()
	_fire_t += delta
	if _fire_t >= FIRE_TICK:
		_fire_t = fmod(_fire_t, FIRE_TICK)
		if _GS.fire_fx():
			_fire_pass()

func _camera() -> Camera3D:
	var vp := get_viewport()
	return vp.get_camera_3d() if vp != null else null

func _fog_hides(x: float, z: float, fac: int) -> bool:
	if fac == Constants.FACTION_PLAYER:
		return false
	var fog = GameManager.fog
	return fog != null and bool(fog.get("enabled")) and not fog.is_lit(x, z)

# ─────────────────────────────────────────────────────────────────────────────
# ПЫЛЬ
# ─────────────────────────────────────────────────────────────────────────────
func _dust_pass() -> void:
	var cam := _camera()
	var made := 0
	var cap: int = maxi(1, int(round(float(DUST_MAX_PER_TICK) * maxf(dust_amount, 0.05))))
	_cursor += 1
	_rear_t -= DUST_TICK
	if _rear_t <= 0.0:
		_rear_t = REAR_REFRESH
		_rear.clear()
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		var mem: Array = sq["members"]
		var n: int = mem.size()
		if n == 0:
			continue
		var fac: int = int(sq.get("faction", 0))
		# Пробный боец отряда: стоит — весь отряд пропускается, задних рядов
		# не ищем (почти все отряды почти всегда стоят — проход дешёвый)
		var lead = mem[_cursor % n]
		if lead == null or not is_instance_valid(lead) or (lead as Unit).dust_kick() <= 0:
			continue
		if NO_DUST.has((lead as Unit).stat_id):
			continue
		# Конница: всадник крупнее и пылит весь (шлейф задних рядов — пехоте),
		# проб больше — отряд в шесть всадников иначе давал одну пробу за такт
		var cav: bool = (lead as Unit)._nav_clear >= 2.0
		var pool: Array = mem if cav else _rear_of(int(sid), mem)
		var pn: int = pool.size()
		if pn == 0:
			continue
		var probes: int = maxi(1, ceili(float(n) / float(CAV_STRIDE if cav else DUST_STRIDE)))
		var step: int = maxi(1, pn / probes)
		for j in range(probes):
			var m = pool[(_cursor * 7 + j * step) % pn]
			if m == null or not is_instance_valid(m):
				continue
			if made >= cap:
				dust_capped += 1
				return
			if _probe(m, n, fac, cam):
				made += 1
	# Одиночки-туши (тролль, гигант вне отряда) — свой короткий список
	_giants_t -= DUST_TICK
	if _giants_t <= 0.0:
		_giants_t = GIANTS_REFRESH
		_refresh_giants()
	for g in _giants:
		if made >= cap:
			return
		if g == null or not is_instance_valid(g):
			continue
		if (g as Unit).squad_id > 0:
			continue
		if _probe(g, CROWD_MIN, int((g as Unit).faction), cam):
			made += 1

## ── ШЛЕЙФ ЗА ОТРЯДОМ: последние dust_rear_rows рядов ───────────────────────
## Ряд — колонка ядра _live_rank (0 — передовой). Кэш на REAR_REFRESH:
## одного обхода состава в секунду хватает, ряды меняются редко. Толпа без
## рядов (все 0) — пылит вся, как раньше
var _rear: Dictionary = {}
var _rear_t: float = 0.0
var rear_rebuilds: int = 0

func _rear_of(sid: int, mem: Array) -> Array:
	if dust_rear_rows <= 0:
		return mem
	var c: Variant = _rear.get(sid)
	if c != null:
		return c
	rear_rebuilds += 1
	var top := 0
	for m in mem:
		if m != null and is_instance_valid(m):
			top = maxi(top, (m as Unit)._live_rank)
	var from: int = top - dust_rear_rows + 1
	var out: Array = []
	if from <= 0:
		out = mem
	else:
		for m in mem:
			if m != null and is_instance_valid(m) and (m as Unit)._live_rank >= from:
				out.append(m)
	_rear[sid] = out
	return out

## Туши вне отряда (тролль, гигант): список раз в GIANTS_REFRESH. Мёртвых
## отсекает _probe (is_dead), список — только кандидаты
const GIANT_CLEAR := 3.5
const GIANTS_REFRESH := 2.0
var _giants: Array = []
var _giants_t: float = 0.0

func _refresh_giants() -> void:
	_giants.clear()
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and (u as Unit).squad_id <= 0 \
				and not (u as Unit).is_dead() and (u as Unit)._nav_clear >= GIANT_CLEAR:
			_giants.append(u)

## Одна проба бойца; true — облачко выпущено
func _probe(m, n: int, fac: int, cam: Camera3D) -> bool:
	if m == null or not is_instance_valid(m):
		return false
	var u := m as Unit
	if u == null or u.is_dead() or u.garrisoned or NO_DUST.has(u.stat_id):
		return false
	# ── ПЫЛЬ ТОЛЬКО ПОД ТЕМ, КОГО РИСУЮТ (ТЗ 05.11.2026, п. 5) ─────────────
	# Боец под пеленой снят с отрисовки, и его draw_position() ЗАМИРАЕТ там,
	# где его видели в последний раз (см. Unit.is_drawn): проверка тумана по
	# этой точке отвечала «освещено», и облачка «взрывались» на пустой траве
	# в сорока метрах от хозяина. Та же проверка закрывает гарнизон, уход с
	# карты и запасной режим без общего MultiMesh
	if not u.is_drawn() or not u.visible:
		return false
	var kick: int = u.dust_kick()
	if kick <= 0:
		return false
	var giant: bool = u._nav_clear >= GIANT_CLEAR
	var p: float
	if kick == KICK_WALK:
		if giant:
			p = GIANT_WALK_P
		elif n < dust_crowd_min:
			# Толпа: шаг пылит только у крупного отряда, и тем гуще, чем он больше
			return false
		else:
			p = float(DUST_P[KICK_WALK]) * clampf(float(n) / 30.0, CROWD_SCALE_MIN, CROWD_SCALE_MAX)
	else:
		p = float(DUST_P[mini(kick, DUST_P.size() - 1)])
	# Конница набирает ход — пыль гуще вместе со скоростью (ТЗ 18.11.2026)
	if u.charge_range > 0.0:
		p *= u.dust_gain()
	if _rng.randf() >= minf(p * dust_amount, 0.95):
		return false
	var dp: Vector3 = u.draw_position()
	# ── НАРИСОВАННАЯ ТОЧКА ЗАМЁРЗЛА — НЕ ВЕРИМ ЕЙ (п. 6 второго письма 05.11) ─
	# Любой путь, где догон картинки не идёт (снятый слот, спящий визуальный
	# тик, переезд в обход тика), оставляет draw_position() на старом месте, а
	# сглаживание отстаёт от логики не больше шага. Дальше STALE_DRAW_M от
	# логической точки (position: под неподвижным World то же, что global) —
	# облачко легло бы на пустую траву
	var lp: Vector3 = u.position
	if (dp.x - lp.x) * (dp.x - lp.x) + (dp.z - lp.z) * (dp.z - lp.z) > STALE_DRAW_M * STALE_DRAW_M:
		return false
	if cam != null and not cam.is_position_in_frustum(dp):
		return false
	if _fog_hides(dp.x, dp.z, fac):
		return false
	_dust_at(u, dp, kick)
	return true

func _dust_at(u: Unit, p: Vector3, kick: int) -> void:
	# Направление хода: velocity — намерение, у ведомого ядром оно может
	# устареть; тогда — направление фактического смещения (_mv_dir)
	var v := Vector3(u.velocity.x, 0.0, u.velocity.z)
	if v.length_squared() <= 1e-4:
		v = Vector3(u._mv_dir.x, 0.0, u._mv_dir.z)
	var back := Vector3.ZERO
	if v.length_squared() > 1e-4:
		back = -v.normalized()
	# Крупная пыль — только у туш (тролль, гигант, Свинобосс): Dust_02 и
	# габарит; всем прочим — мелкая Dust_01, ускорение лишь гуще и чуть крупнее
	var giant: bool = u._nav_clear >= GIANT_CLEAR
	var sheet: int = SHEET_DUST2 if giant else SHEET_DUST1
	var size: float = dust_size * _rng.randf_range(0.85, 1.15)
	var alpha: float = dust_alpha
	var life: float = dust_life * _rng.randf_range(0.85, 1.2)
	if giant:
		size *= dust_big_mult * clampf(u._nav_clear / 3.5, 1.0, 1.4)
		life *= 1.4
	elif u._nav_clear >= 2.0:
		size *= 1.3            # конница — крупнее пехоты
	if u.charge_range > 0.0:
		# …и облачко растёт вместе с набором скорости, а не взрывается на старте
		var dg: float = u.dust_gain()
		size *= 0.55 + 0.45 * dg
		alpha *= 0.5 + 0.5 * dg
	match kick:
		KICK_WALK:
			size *= 0.85
			alpha *= 0.75
		KICK_RETREAT:
			alpha *= 0.85
		KICK_CHARGE:
			# Вспышка ускорения: гуще, крупнее и висит дольше
			size *= 1.25
			alpha = minf(alpha * 1.15, 1.0)
			life *= 1.3
	var side := Vector3(-back.z, 0.0, back.x)
	var off: float = dust_back * (1.6 if giant else 1.0)
	var at: Vector3 = p + back * off + side * _rng.randf_range(-dust_jitter, dust_jitter) \
		+ back * _rng.randf_range(-dust_jitter, dust_jitter) * 0.5
	at.y = GameManager.get_terrain_height(at.x, at.z)
	var drift: Vector3 = back * dust_drift + Vector3(0.0, dust_rise, 0.0)
	puff(sheet, at, size, life, drift, alpha, dust_grow)
	dust_spawned += 1
	if trace:
		trace_puffs.append([at, u.global_position, u.is_drawn(), u.garrisoned])

# ─────────────────────────────────────────────────────────────────────────────
# ДЫМ И ОГОНЬ НА ПОВРЕЖДЁННЫХ ПОСТРОЙКАХ
# ─────────────────────────────────────────────────────────────────────────────
## Ступень по доле запаса: 0 цела, 1 одна точка дыма, 2 дым в 2-3 точках,
## 3 очаги огня в дыму, 4 большое пламя
static func fire_stage(b: Building) -> int:
	if b.max_health <= 0.0:
		return 0
	var frac: float = b.current_health / b.max_health
	if frac >= SMOKE_FROM:
		return 0
	if frac >= SMOKE_MORE:
		return 1
	if frac >= FIRE_FROM:
		return 2
	if frac >= FIRE_BIG:
		return 3
	return 4

## Устойчивые точки дыма/огня на крыше: [доля полуширины по X (−1..1), доля
## высоты рисунка (0..1)] × число точек. От get_instance_id(), один раз на
## постройку: жребий на каждый такт давал «мигающие» очаги. Число точек — от
## ширины рисунка: башня одна, дом одна-две, крепость четыре
var _pts: Dictionary = {}

func fire_points(b: Building) -> Array:
	var id: int = b.get_instance_id()
	var c: Variant = _pts.get(id)
	if c != null:
		return c
	if _pts.size() > 256:
		_pts.clear()
	var hw: float = b._draw_half_w if b._draw_half_w > 0.0 else b.build_size.x * 0.5
	var n: int = clampi(int(round(hw / 1.6)), 1, FIRE_POINTS_MAX)
	var r := RandomNumberGenerator.new()
	r.seed = id
	var out: Array = []
	# Порядок точек — вперемешку: дым начинается не всегда с левого края
	var order: Array = range(n)
	for k in range(n - 1, 0, -1):
		var j: int = r.randi_range(0, k)
		var t = order[k]
		order[k] = order[j]
		order[j] = t
	for k in order:
		var slot: float = (float(k) + 0.5) / float(n)
		var dx: float = lerpf(-0.65, 0.65, slot) + r.randf_range(-0.12, 0.12)
		if n == 1:
			dx = r.randf_range(-0.25, 0.25)
		# Низ квада (у дыма и огня — основание) ложится В рисунок крыши, а не
		# на её кромку: на 0.55-0.9 высоты языки висели над зубцами крепости
		# (оконный снимок qa_dust_fx/Shot, 05.11)
		out.append(Vector2(dx, r.randf_range(0.38, 0.62)))
	_pts[id] = out
	return out

func _fire_pass() -> void:
	var cam := _camera()
	var made := 0
	_hearth_made = 0
	for fac in range(Constants.FACTION_COUNT):
		for n in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if made >= FIRE_MAX_PER_TICK:
				return
			if n == null or not is_instance_valid(n):
				continue
			var b := n as Building
			if b == null or not burns(b):
				continue
			var stage: int = fire_stage(b)
			if stage <= 0:
				continue
			var a: Vector3 = b.draw_anchor()
			if cam != null and not cam.is_position_in_frustum(a + Vector3(0.0, b._draw_top_y * 0.5, 0.0)):
				continue
			var pts: Array = fire_points(b)
			var np: int = pts.size()
			var smoke_n: int
			var fire_n: int = 0
			match stage:
				1: smoke_n = 1
				2: smoke_n = mini(np, 3) if np >= 2 else 1
				3:
					smoke_n = np
					fire_n = maxi(1, ceili(float(np) * 0.5))
				_:
					smoke_n = np
					fire_n = np
			var frac: float = b.current_health / maxf(b.max_health, 1.0)
			var heat: float = clampf((FIRE_FROM - frac) / FIRE_FROM, 0.0, 1.0)
			# Пожар ступенями (bld_fire_stages): языки по жребию сняты, горят
			# постоянные очаги по доле запаса; дым — прежними ступенями
			if _OptSys.bld_fire_stages:
				fire_n = 0
				_hearth_made += _hearth_pass(b, a, HEARTH_MAX_PER_TICK - _hearth_made)
			for k in range(np):
				if made >= FIRE_MAX_PER_TICK:
					return
				var pt: Vector2 = pts[k]
				if k < smoke_n and _rng.randf() < SMOKE_P:
					_smoke_at(b, a, pt, stage)
					made += 1
				if k < fire_n and _rng.randf() < (FIRE_P_BIG if stage >= 4 else FIRE_P_SMALL):
					_flame_at(b, a, pt, heat, stage >= 4)
					made += 1

## ── ПОЖАР СТУПЕНЯМИ (ТЗ 17.12.2026, ручка bld_fire_stages) ──────────────────
## Языки по жребию (ступени 3-4, с 45 % запаса) читались как дым с искрой:
## башня на 28 % стояла в одном дыму. Теперь очаги ПОСТОЯННЫЕ и считаются от
## запаса: ≤ 70 % — один, < 50 % — два, < 20 % — три-четыре (крепость —
## пять-шесть). Точки очагов — свои у постройки (от get_instance_id), язык в
## очаге возобновляется до угасания прежнего; починка выше порога — очаг
## больше не возобновляется и гаснет сам за жизнь языка (~1 с)
const HEARTH_ONE := 0.70
const HEARTH_TWO := 0.50
const HEARTH_MANY := 0.20
const HEARTH_MAX := 6
## Свой потолок языков на такт: общий (FIRE_MAX_PER_TICK) делится с дымом, и
## при семи горящих постройках очаги голодали
const HEARTH_MAX_PER_TICK := 24
var _hearth_made: int = 0
const HEARTH_RENEW := 0.25      ## доля жизни языка до следующего в том же очаге

static func hearth_count_at(frac: float, big: bool, id: int) -> int:
	if frac > HEARTH_ONE:
		return 0
	if frac >= HEARTH_TWO:
		return 1
	if frac >= HEARTH_MANY:
		return 2
	return (5 if big else 3) + (absi(id) & 1)

static func hearth_count(b: Building) -> int:
	if b.max_health <= 0.0:
		return 0
	return hearth_count_at(b.current_health / b.max_health,
		b.get_script() == Castle, b.get_instance_id())

## Шесть точек очагов постройки: [доля полуширины (−1..1), доля высоты рисунка]
var _hpts: Dictionary = {}
## Срок следующего языка по очагам постройки (часы эффектов)
var _hnext: Dictionary = {}
## Стендам: сколько очагов горит у постройки прямо сейчас (по последнему такту)
var hearths_lit: Dictionary = {}

func hearth_points(b: Building) -> Array:
	var id: int = b.get_instance_id()
	var c: Variant = _hpts.get(id)
	if c != null:
		return c
	if _hpts.size() > 256:
		_hpts.clear()
		_hnext.clear()
		hearths_lit.clear()
	var r := RandomNumberGenerator.new()
	r.seed = id
	var order: Array = range(HEARTH_MAX)
	for k in range(HEARTH_MAX - 1, 0, -1):
		var j: int = r.randi_range(0, k)
		var t = order[k]
		order[k] = order[j]
		order[j] = t
	var out: Array = []
	for k in order:
		# Шесть ячеек 3 × 2 по рисунку: очаги не слипаются в одну точку
		var cx: float = (float(int(k) % 3) - 1.0) * 0.46
		var cy: float = 0.30 if int(k) < 3 else 0.56
		out.append(Vector2(cx + r.randf_range(-0.13, 0.13), cy + r.randf_range(-0.07, 0.07)))
	_hpts[id] = out
	return out

## Поддержать очаги постройки; ответ — сколько языков создано (≤ budget)
func _hearth_pass(b: Building, a: Vector3, budget: int) -> int:
	var id: int = b.get_instance_id()
	var n: int = hearth_count(b)
	hearths_lit[id] = n
	if n <= 0 or budget <= 0:
		return 0
	var pts: Array = hearth_points(b)
	var nx: Variant = _hnext.get(id)
	var arr := PackedFloat32Array()
	if nx == null:
		arr.resize(HEARTH_MAX)
		arr.fill(-1.0)
	else:
		arr = nx
	var now: float = _clock()
	var made := 0
	var hw: float = b._draw_half_w if b._draw_half_w > 0.0 else b.build_size.x * 0.5
	for k in range(mini(n, pts.size())):
		if made >= budget:
			break
		if now < arr[k]:
			continue
		var life: float = _rng.randf_range(1.0, 1.3)
		var size: float = clampf(hw * (0.95 if n >= 3 else 0.8), 2.0, 4.2) * _rng.randf_range(0.9, 1.12)
		puff(SHEET_FIRE1 + _rng.randi_range(0, 2), _roof_point(b, a, pts[k], 0.03), size, life,
			Vector3(_rng.randf_range(-0.05, 0.05), 0.3, 0.0), 0.95, 1.1)
		arr[k] = now + life * HEARTH_RENEW
		fire_spawned += 1
		made += 1
	_hnext[id] = arr
	return made

## Дымит или горит ли постройка: стоит, достроена, видна, запас ниже SMOKE_FROM
static func burns(b: Building) -> bool:
	if b.is_dead() or b._fog_hidden or not b.visible:
		return false
	if b.get_script() == _CSite:
		return false
	if b.get("broken") == true:
		return false
	if b.max_health <= 0.0:
		return false
	return b.current_health < b.max_health * SMOKE_FROM

## Точка на рисунке постройки: pt.x — доля полуширины, pt.y — доля высоты
func _roof_point(b: Building, a: Vector3, pt: Vector2, jit: float) -> Vector3:
	var hw: float = b._draw_half_w if b._draw_half_w > 0.0 else b.build_size.x * 0.5
	var top: float = b._draw_top_y if b._draw_top_y > 0.0 else b.build_size.y
	var base: float = b._draw_base_y
	var gy: float = GameManager.get_terrain_height(a.x, a.z)
	return Vector3(a.x + (pt.x + _rng.randf_range(-jit, jit)) * hw,
		gy + base + pt.y * (top - base),
		a.z + 0.35)

## Огненная стрела воткнулась в землю (GameManager._fire_ground_fx): язычок
## пламени ~2 с у точки входа и миниатюрный дымок над ним; под туманом — нет
var arrow_fires: int = 0
func fire_arrow_ground(at: Vector3) -> void:
	if _fog_hides(at.x, at.z, Constants.FACTION_ENEMY):
		return
	arrow_fires += 1
	var sheet: int = SHEET_FIRE1 + _rng.randi_range(0, 2)
	puff(sheet, at + Vector3(0.0, 0.05, 0.0), _rng.randf_range(0.45, 0.6), _rng.randf_range(1.8, 2.4),
		Vector3(_rng.randf_range(-0.03, 0.03), 0.08, 0.0), 0.95, 1.05)
	# Дымок — не у каждой: две из трёх
	if (arrow_fires % 3) != 0:
		puff(SHEET_SMOKE, at + Vector3(0.0, 0.35, 0.0), _rng.randf_range(0.6, 0.85), _rng.randf_range(2.2, 3.0),
			Vector3(_rng.randf_range(-0.06, 0.06), 0.32, 0.0), 0.38, 1.9)

func _smoke_at(b: Building, a: Vector3, pt: Vector2, stage: int) -> void:
	var hw: float = b._draw_half_w if b._draw_half_w > 0.0 else b.build_size.x * 0.5
	# Дым — чуть выше очага: идёт из-под кровли вверх, а не стелется по ней
	var at: Vector3 = _roof_point(b, a, Vector2(pt.x, minf(pt.y + 0.15, 0.95)), 0.06)
	var size: float = clampf(hw * 0.45, 1.3, 2.4) * _rng.randf_range(0.85, 1.2)
	# В огне дым плотнее и валит сильнее
	# Тёмный дым плотнее прежнего пепельного (ТЗ 13.11.2026): 0.45 → 0.55
	var alpha: float = 0.55 + (0.12 if stage >= 3 else 0.0)
	puff(SHEET_SMOKE, at, size, _rng.randf_range(2.4, 3.4),
		Vector3(_rng.randf_range(-0.08, 0.08), 0.4, 0.0), alpha, 2.0)
	smoke_spawned += 1

func _flame_at(b: Building, a: Vector3, pt: Vector2, heat: float, big: bool) -> void:
	var hw: float = b._draw_half_w if b._draw_half_w > 0.0 else b.build_size.x * 0.5
	var at: Vector3 = _roof_point(b, a, pt, 0.08)
	var size: float
	if big:
		size = clampf(hw * 0.75, 2.0, 4.2) * (0.9 + 0.3 * heat)
	else:
		size = clampf(hw * 0.4, 1.1, 2.2)
	size *= _rng.randf_range(0.85, 1.15)
	var sheet: int = SHEET_FIRE1 + _rng.randi_range(0, 2)
	puff(sheet, at, size, _rng.randf_range(0.9, 1.3),
		Vector3(_rng.randf_range(-0.1, 0.1), 0.45, 0.0), 0.95, 1.15)
	fire_spawned += 1

# ─────────────────────────────────────────────────────────────────────────────
# ОБЛАКО ПАДЕНИЯ ТУШИ (тролль: Troll._leave_corpse на кадре касания земли)
# ─────────────────────────────────────────────────────────────────────────────
## pos — точка под тушей, half_w — полуширина лежащего тела (м), fac — сторона
## (под туманом игроку не показывается). Одно большое облако и два боковых
## выброса, расходящихся от тела
func giant_fall(pos: Vector3, half_w: float, fac: int) -> void:
	if _fog_hides(pos.x, pos.z, fac):
		return
	# На FALL_TO_CAM ближе к камере (ракурс игры — с +Z): рисунок туши стоит
	# на той же точке земли и закрывал нижнюю половину облака
	var g: Vector3 = Vector3(pos.x, GameManager.get_terrain_height(pos.x, pos.z + FALL_TO_CAM), pos.z + FALL_TO_CAM)
	var hw: float = clampf(half_w, 2.0, 6.0)
	puff(SHEET_DUST2, g, hw * 1.1, FALL_LIFE, Vector3(0.0, 0.2, 0.0), 0.85, 1.5)
	for sgn in [-1.0, 1.0]:
		var at: Vector3 = g + Vector3(sgn * hw * 0.5, 0.0, _rng.randf_range(-0.3, 0.3))
		at.y = GameManager.get_terrain_height(at.x, at.z)
		puff(SHEET_DUST2, at, hw * 0.7 * _rng.randf_range(0.9, 1.1), FALL_LIFE * 0.85,
			Vector3(sgn * 0.5, 0.15, 0.0), 0.7, 1.6)
	giant_falls += 1

# ─────────────────────────────────────────────────────────────────────────────
# ВОЗРОЖДЕНИЕ: ОБЛАЧКО И МАТЕРИАЛИЗАЦИЯ (ТЗ 05.11.2026, второе письмо, п. 9)
# ─────────────────────────────────────────────────────────────────────────────
## Бойцы, спрятанные до срока: [боец, срок по часам эффектов]
var _mater: Array = []

## pos — точка подъёма; u — поднятый боец (null — только облачко). Боец
## снимается с отрисовки тем же путём, что гарнизон (set_draw(false): тик
## картинки не идёт, слот общего MultiMesh не выдаётся), и возвращается через
## RAISE_HIDE_SEC, пока облако Dust_02 ещё плотное (тает с 0.35 жизни = 0.56 с)
## ── СТОЛКНОВЕНИЕ «СТЕНКА НА СТЕНКУ» (ТЗ 13.11.2026, п. 8) ──────────────────
## Отряд впервые за GameManager.CLASH_REARM_MS упёрся в чужие тела — в точке
## контакта (середина «боец — его цель») поднимается сгусток: CLASH_PUFFS
## клубов Dust_02 веером вдоль линии фронта, крупнее и плотнее пыли из-под
## ног. Пока рубка идёт — редкий клуб Dust_01 (CLASH_ONGOING_P на такт
## прохода). Тумблер «Эффект пыли», туман и кадр — как у обычной пыли.
## Ось фронта — поперёк направления «боец → цель» (dir)
const CLASH_PUFFS := 4
const CLASH_SIZE := 1.7          ## м, клуб столкновения (обычная пыль — dust_size)
const CLASH_LIFE := 1.9
const CLASH_ALPHA := 0.55
const CLASH_SPREAD := 1.6        ## м, разлёт клубов вдоль фронта
const CLASH_ONGOING_P := 0.12
const CLASH_ONGOING_SIZE := 1.0
var clash_bursts: int = 0
var clash_puffs: int = 0

## ── ПЫЛЬ НА ПЕРЕХОДЕ В РЫВОК (ТЗ 13.11.2026, вечер, «разгон пехоты») ──────
## Боец сорвался на бег перед столкновением (Unit._effective_speed, начало
## рывка) — облачко из-под ног назад по ходу, крупнее шагового. Отряд в 30
## человек срывается почти разом: не больше RUSH_ONSET_PER_SQUAD облачков на
## отряд за RUSH_ONSET_WIN_MS, иначе один рывок выбирал бы весь пул листа.
## Тумблер «Эффект пыли», туман и кадр — как у прочей пыли
const RUSH_ONSET_PER_SQUAD := 10
const RUSH_ONSET_WIN_MS := 1500
var _rush_onset_win: Dictionary = {}   # sid → [начало окна, мс; облачков]
var rush_onsets: int = 0

func rush_onset(u: Unit) -> bool:
	if not _GS.dust_fx() or u == null or not is_instance_valid(u) or u.is_dead():
		return false
	if NO_DUST.has(u.stat_id) or not u.is_drawn() or not u.visible:
		return false
	var now: int = Unit.game_ms()
	if u.squad_id > 0:
		var w: Variant = _rush_onset_win.get(u.squad_id)
		if w == null or now - int((w as Array)[0]) > RUSH_ONSET_WIN_MS:
			_rush_onset_win[u.squad_id] = [now, 0]
			w = _rush_onset_win[u.squad_id]
		if int((w as Array)[1]) >= RUSH_ONSET_PER_SQUAD:
			return false
		(w as Array)[1] = int((w as Array)[1]) + 1
	var dp: Vector3 = u.draw_position()
	var cam := _camera()
	if cam != null and not cam.is_position_in_frustum(dp):
		return false
	if _fog_hides(dp.x, dp.z, int(u.faction)):
		return false
	_dust_at(u, dp, KICK_CHARGE)
	rush_onsets += 1
	return true

func clash_burst(p: Vector3, dir: Vector3, fac: int, onset: bool) -> bool:
	if not _GS.dust_fx():
		return false
	if not onset and _rng.randf() >= CLASH_ONGOING_P * maxf(dust_amount, 0.05):
		return false
	var cam := _camera()
	if cam != null and not cam.is_position_in_frustum(p):
		return false
	if _fog_hides(p.x, p.z, fac):
		return false
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length_squared() > 1e-6 else Vector3(1.0, 0.0, 0.0)
	var side := Vector3(-d.z, 0.0, d.x)
	var n: int = CLASH_PUFFS if onset else 1
	for i in range(n):
		var t: float = 0.0 if n == 1 else (float(i) / float(n - 1) - 0.5) * 2.0
		var at: Vector3 = p + side * (t * CLASH_SPREAD + _rng.randf_range(-0.3, 0.3)) \
			+ d * _rng.randf_range(-0.4, 0.4)
		at.y = GameManager.get_terrain_height(at.x, at.z)
		# Клубы расходятся в стороны от линии и поднимаются
		var drift: Vector3 = side * (t * 0.35) + Vector3(0.0, dust_rise * 1.6, 0.0)
		if onset:
			puff(SHEET_DUST2, at, CLASH_SIZE * _rng.randf_range(0.85, 1.15),
				CLASH_LIFE * _rng.randf_range(0.9, 1.15), drift, CLASH_ALPHA, 1.45)
		else:
			puff(SHEET_DUST1, at, CLASH_ONGOING_SIZE * _rng.randf_range(0.85, 1.15),
				dust_life * 1.2, drift, dust_alpha, dust_grow)
		clash_puffs += 1
	if onset:
		clash_bursts += 1
	return true

func raise_cloud(pos: Vector3, u: Unit = null) -> void:
	var fac: int = int(u.faction) if (u != null and is_instance_valid(u)) else Constants.FACTION_PLAYER
	if not _fog_hides(pos.x, pos.z, fac):
		var g: Vector3 = Vector3(pos.x, GameManager.get_terrain_height(pos.x, pos.z + RAISE_TO_CAM), pos.z + RAISE_TO_CAM)
		puff(SHEET_DUST2, g, RAISE_SIZE * _rng.randf_range(0.95, 1.1), RAISE_LIFE,
			Vector3(0.0, 0.25, 0.0), 0.9, 1.35)
		raise_clouds += 1
	if u != null and is_instance_valid(u) and not u.is_dead():
		u.leave_render()
		u.set_draw(false)
		_mater.append([u, _clock() + RAISE_HIDE_SEC])

func _materialize(now: float) -> void:
	if _mater.is_empty():
		return
	var i: int = _mater.size() - 1
	while i >= 0:
		var e: Array = _mater[i]
		var raw = e[0]
		if raw == null or not is_instance_valid(raw):
			_mater.remove_at(i)
		elif now >= float(e[1]):
			var u := raw as Unit
			# Гарнизон и смерть за эти доли секунды — их путь, не трогаем
			if not u.is_dead() and not u.garrisoned:
				u.set_draw(true)
				u.enter_render()
			_mater.remove_at(i)
		i -= 1

# ─────────────────────────────────────────────────────────────────────────────
# БРЫЗГИ
# ─────────────────────────────────────────────────────────────────────────────
func splash(x: float, z: float, size: float = 2.0) -> void:
	var y: float = GameManager.get_terrain_height(x, z)
	var m = GameManager.main
	if m != null and is_instance_valid(m) and m.has_method("water_surface_y"):
		y = maxf(y, float(m.water_surface_y(x, z)))
	puff(SHEET_SPLASH, Vector3(x, y - size * 0.25, z), size, 0.85, Vector3.ZERO, 1.0, 1.0)
	splash_spawned += 1
