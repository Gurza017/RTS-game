extends Node3D
class_name FogOfWar

const _Opt = preload("res://scripts/perf_config.gd")

## ═══════════════════════════════════════════════════════════════════════════
## ТУМАН ВОЙНЫ
## ═══════════════════════════════════════════════════════════════════════════
##
## Карта закрыта серой полупрозрачной пеленой; свои юниты и постройки
## раскрывают её вокруг себя. Состояний ДВА, и это принципиально:
##
##   • ВИДНО СЕЙЧАС (lit)  — в радиусе обзора кого-то из своих. Тумана нет,
##                           чужие юниты рисуются.
##   • РАЗВЕДАНО (seen)    — здесь когда-то были. Пелена светлее (рельеф,
##                           лес и постройки помнятся), но ЮНИТОВ не видно:
##                           разведанная земля не показывает, кто там сейчас.
##   • ОСТАЛЬНОЕ           — сплошной туман.
##
## Одного состояния не хватило бы: с чисто накопительной маской однажды
## посещённый угол навсегда показывал бы всё, что там происходит, и «юниты в
## тумане не рисуются» перестало бы что-либо значить.
##
## ── ПОЧЕМУ СЕТКА, А НЕ ПОЛЕ ИСТОЧНИКОВ В ШЕЙДЕРЕ ────────────────────────────
## Передавать в шейдер массив из сотен источников света нельзя: в GL
## Compatibility это упирается и в лимит юниформов, и в стоимость перебора на
## каждый пиксель. Маска — одна текстура MASK_CELL-метрового разрешения,
## пересчитывается на CPU редко (UPDATE_INTERVAL), а шейдер делает одну выборку.
##
## ── СТОИМОСТЬ ПЕРЕСЧЁТА ─────────────────────────────────────────────────────
## Наивный проход «по кругу на каждого юнита» — это πr²/CELL² записей на бойца;
## у лучника с обзором 60 м это ~2800 ячеек, и на сотне бойцов пересчёт
## становится дороже всего остального в кадре. Поэтому источники СХЛОПЫВАЮТСЯ
## по грубой сетке SRC_CELL: в одной ячейке остаётся один круг с наибольшим
## радиусом. Плотный отряд из двадцати человек даёт один-два круга вместо
## двадцати, а результат отличается лишь мягким запасом по краю.

const _UCfg := preload("res://scripts/unit_stats_config.gd")

## Сторона ячейки маски, метры. 1.5 м на карте 260×146 даёт 174×98 — текстура
## всё ещё крошечная (68 КБ на перезаливку), но кромка тумана заметно ровнее:
## на 2 м «лесенка» по краю раскрытого круга читалась с обычного зума
const MASK_CELL := 1.5
## Ширина мягкого края круга обзора, метры. Без неё круг обрывается в один
## пиксель маски, и линейная фильтрация растягивает этот обрыв в ступеньки
## размером с ячейку. Значение по краю пишется рампой, поэтому граница
## размывается предсказуемо и одинаково на любом зуме
const EDGE_FEATHER := 3.0
## Сторона ячейки СХЛОПЫВАНИЯ ИСТОЧНИКОВ (см. «стоимость пересчёта»)
const SRC_CELL := 8.0
## Как часто пересчитывается маска, секунды. Обзор меняется медленно —
## 6-7 раз в секунду глазу неотличимо от покадрового
const UPDATE_INTERVAL := 0.15
## Насколько плоскость тумана поднята над нулём. Рельеф ходит на ±RELIEF_AMP,
## так что смысла в большем нет, а больший подъём дал бы параллакс: камера
## ортографическая под 45°, и туман «съезжал» бы с земли, которую закрывает
const PLANE_Y := 0.05

var _shader: Shader = preload("res://shaders/fog_of_war.gdshader")

var cols: int = 0
var rows: int = 0
var _half_x: float = 0.0
var _half_z: float = 0.0

## Байтовые карты состояний, по ячейке на элемент (0 или 255)
var _lit: PackedByteArray = PackedByteArray()
var _seen: PackedByteArray = PackedByteArray()

var _img: Image = null
var _tex: ImageTexture = null
var _mat: ShaderMaterial = null
var _plane: MeshInstance3D = null

var _timer: float = 0.0
## Круги, раскрытые НАВСЕГДА и независимо от юнитов: стартовая площадка под
## замок открыта ещё до того, как на карте появился хоть кто-то свой
var _permanent: Array = []      # [{"x": float, "z": float, "r": float}, ...]

## Выключатель. Стенды и режимы отладки гасят туман целиком: при false
## is_lit() отвечает true везде, и ни один юнит не прячется
var enabled: bool = true:
	set(v):
		if enabled == v:
			return
		enabled = v
		# ── ВЫКЛЮЧИЛИ ТУМАН — ПОКАЗАТЬ СПРЯТАННЫЕ ПОСТРОЙКИ (ТЗ 23.11.2026) ──
		# Постройку под пеленой гасит обход _apply_enemy_building_visibility,
		# а он идёт только при включённом тумане: спрятанное до выключения
		# (рудник, чужая база) так и оставалось с collision_layer 0 — клик по
		# рисунку не попадал (песочница DevSandbox, стенды). Ручка fog_off_reveal
		if not v and _Opt.fog_off_reveal and is_inside_tree():
			_apply_enemy_building_visibility()

func setup(half_x: float, half_z: float) -> void:
	_half_x = half_x
	_half_z = half_z
	cols = int(ceil(2.0 * half_x / MASK_CELL))
	rows = int(ceil(2.0 * half_z / MASK_CELL))
	_lit  = PackedByteArray(); _lit.resize(cols * rows)
	_seen = PackedByteArray(); _seen.resize(cols * rows)
	_img = Image.create(cols, rows, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0, 0, 0, 1))
	_tex = ImageTexture.create_from_image(_img)
	# Попиксельная часть пересчёта живёт в ядре (этап D3)
	GameManager.army.fog_setup(cols, rows, _half_x, _half_z,
		MASK_CELL, EDGE_FEATHER)
	_build_plane()
	# РАСТИТЕЛЬНОСТЬ ЧИТАЕТ ТУ ЖЕ САМУЮ МАСКУ, чтобы замереть вне видимой зоны
	# (см. veg_multimesh.gdshader). Отдаём её ОДИН РАЗ: текстура за партию не
	# подменяется, _upload() обновляет её по месту
	if GameManager.veg != null:
		GameManager.veg.set_fog(_tex, Vector2(_half_x, _half_z))
	_upload()

## ── ПЛОСКОСТЬ ШИРЕ КАРТЫ (ТЗ 11.10.2026, ч. 1 п. 3) ────────────────────────
## Плоскость была ровно с карту, а спрайт дерева у кромки уходит на экране
## выше её края: в тумане над верхней кромкой торчал «забор» из макушек, и у
## края оставалась резкая полоса. Плоскость выносится за карту на
## EDGE_OVERHANG метров с каждой стороны — больше проекции самого высокого
## дерева при наклоне камеры 45°. Маска за краем берётся по ближайшей
## клетке кромки (зажим uv в fog_of_war.gdshader): у разведанной кромки
## макушки видны, у неразведанной — закрыты целиком
const EDGE_OVERHANG := 24.0

func _build_plane() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0 * (_half_x + EDGE_OVERHANG), 2.0 * (_half_z + EDGE_OVERHANG))
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("fog_mask", _tex)
	_mat.set_shader_parameter("map_half", Vector2(_half_x, _half_z))
	quad.material = _mat
	_plane = MeshInstance3D.new()
	_plane.name = "FogPlane"
	_plane.mesh = quad
	# QuadMesh лежит в плоскости XY — кладём его на землю
	_plane.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_plane.position = Vector3(0.0, PLANE_Y, 0.0)
	# Рисуется ПОСЛЕ всего наземного: приоритет выше, чем у растительности (0)
	# и бойцов (1), иначе порядок отрисовки решался бы дистанцией до камеры
	_plane.sorting_offset = 0.0
	_mat.render_priority = 8
	# Плоскость размером с карту всегда в кадре — отсечение по AABB только
	# тратило бы время на пересчёт
	_plane.extra_cull_margin = 4096.0
	add_child(_plane)

## Открыть круг НАВСЕГДА. Стартовая площадка под замок раскрыта заранее, ещё
## до появления своих юнитов (заказ владельца: игрок должен сразу видеть
## открытую площадку, а не тыкать замок в темноту)
func add_permanent_reveal(pos: Vector3, radius: float) -> void:
	_permanent.append({"x": pos.x, "z": pos.z, "r": radius})
	_stamp(_lit, pos.x, pos.z, radius)
	_stamp(_seen, pos.x, pos.z, radius)
	_upload()

## ── ОРИЕНТИР: «РАЗВЕДАНО», НО НЕ «ВИДНО» (ТЗ 18.09.2026, п. 10) ──────────
## Золотые рудники на холмах стоят на карте с начала партии, и игрок обязан
## их видеть сразу, а не «из воздуха» по приходу. Штамп идёт только в
## «разведано»: под дымкой виден сам рудник (постройка прячется по is_seen),
## а бойцы рядом — нет (они гаснут по is_lit). Штамп повторяется в обеих
## копиях маски — ядро и GDScript, — потому что читают обе
var explored_marks: Array = []

func add_explored(pos: Vector3, radius: float) -> void:
	explored_marks.append({"x": pos.x, "z": pos.z, "r": radius})
	if _Opt.fog_core:
		GameManager.army.fog_stamp_seen(pos.x, pos.z, radius)
	if _seen.is_empty():
		return
	_stamp(_seen, pos.x, pos.z, radius)
	_apply_enemy_building_visibility()
	if not _Opt.fog_core:
		_upload()

func clear_permanent() -> void:
	_permanent.clear()

func reset() -> void:
	GameManager.army.fog_reset()
	if _lit.is_empty():
		return
	for i in range(_lit.size()):
		_lit[i] = 0
		_seen[i] = 0
	_permanent.clear()
	_upload()

# ─────────────────────────────────────────────────────────────────────────────
# ЗАПРОСЫ
# ─────────────────────────────────────────────────────────────────────────────

## Индекс ячейки маски по мировой точке; -1 — за картой
func cell_index(x: float, z: float) -> int:
	if cols <= 0:
		return -1
	var cx: int = int((x + _half_x) / MASK_CELL)
	var cz: int = int((z + _half_z) / MASK_CELL)
	if cx < 0 or cz < 0 or cx >= cols or cz >= rows:
		return -1
	return cz * cols + cx

## Просматривается ли точка прямо сейчас. Выключенный туман отвечает true
## везде — так стенды и отладка получают прежнее поведение без ветвлений
## на стороне вызывающего
func is_lit(x: float, z: float) -> bool:
	if not enabled:
		return true
	var i: int = cell_index(x, z)
	if i < 0:
		return false
	return _lit[i] != 0

func is_seen(x: float, z: float) -> bool:
	if not enabled:
		return true
	var i: int = cell_index(x, z)
	if i < 0:
		return false
	return _seen[i] != 0

## Доля раскрытой карты 0..1 — для стендов и отладки
func lit_fraction() -> float:
	if _lit.is_empty():
		return 0.0
	var n := 0
	for i in range(_lit.size()):
		if _lit[i] != 0:
			n += 1
	return float(n) / float(_lit.size())


# ─────────────────────────────────────────────────────────────────────────────
# ПЕРЕСЧЁТ
# ─────────────────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	# Часы подсистемы (perf_config.sys_meter, qa_bigstand): одна проверка bool
	if not _Opt.sys_meter:
		_process_timed(delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_process_timed(delta)
	_Opt.sys_add("fog", Time.get_ticks_usec() - _sys_t0)

func _process_timed(delta: float) -> void:
	if not enabled or cols <= 0:
		return
	# Пробуждение спрятанных туманом — кадром позже пересчёта маски (ТЗ 19.11.2026,
	# ручка fog_wake_split): оба прохода в одном кадре — 6-10 мс раз в 0.15 с
	if _wake_pending:
		_wake_pending = false
		var _w0: int = Time.get_ticks_usec() if _Opt.sys_meter else 0
		GameManager.wake_hidden_sleepers()
		if _Opt.sys_meter: _Opt.sys_add("fog_wake", Time.get_ticks_usec() - _w0)
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	_wake_defer = _Opt.fog_wake_split
	refresh()
	_wake_defer = false

## Пересобрать маску прямо сейчас (стенды зовут напрямую, не дожидаясь таймера)
var _wake_pending: bool = false
var _wake_defer: bool = false

func refresh() -> void:
	if cols <= 0:
		return
	var sources: Dictionary = {}
	# ── ИСТОЧНИКИ ПО БОЙЦАМ СОБИРАЕТ ЯДРО (09.09.2026) ─────────────────────
	# Обход _live_units в GDScript стоил 3.4 мс из 4.6 мс пересчёта на 4000
	# бойцах (зонд qa_fogperf) — и ложился в ОДИН кадр раз в UPDATE_INTERVAL,
	# то есть читался глазом как микролаг. Ядро знает и позиции, и дальность
	# оружия (колонка _atkRange), и правило «гарнизон — не источник»
	# (FPosValid снят у бойца вне карты). GDScript здесь собирает только
	# постройки и постоянные засветы — их десятки, а не тысячи
	if not _Opt.fog_core:
		_collect_unit_sources(sources)
	_collect_building_sources(sources)
	# ── ПОПИКСЕЛЬНАЯ ЧАСТЬ — В ЯДРЕ (этап D3) ───────────────────────────────
	# GDScript хранит копии lit/seen для чтения (is_lit каждого бойца — без
	# границы языков); штампы, накопление «разведано» и сборка RGBA идут
	# одним вызовом в C#
	if _Opt.fog_core:
		var src := PackedFloat32Array()
		src.resize((sources.size() + _permanent.size()) * 3)
		var w := 0
		for p in _permanent:
			var d: Dictionary = p
			src[w] = float(d["x"]); src[w + 1] = float(d["z"])
			src[w + 2] = float(d["r"]); w += 3
		for key in sources.keys():
			var sa: Array = sources[key]
			src[w] = float(sa[0]); src[w + 1] = float(sa[1])
			src[w + 2] = float(sa[2]); w += 3
		# Ответ — три плоских массива порознь, без Godot-обёртки (BigStand-5,
		# этап 4: финализируемая обёртка раз в 0.15 с ложилась в gen1)
		var _sy: bool = _Opt.sys_meter
		var _f0: int = Time.get_ticks_usec() if _sy else 0
		GameManager.army.fog_refresh_rows_packed(
			Constants.FACTION_PLAYER, _UCfg.VISION_MULT, _UCfg.VISION_MIN,
			SRC_CELL, SRC_CELL * 0.71, src)
		_lit = GameManager.army.fog_lit()
		_seen = GameManager.army.fog_seen()
		var _f1: int = Time.get_ticks_usec() if _sy else 0
		_apply_enemy_building_visibility()
		var _f2: int = Time.get_ticks_usec() if _sy else 0
		if _wake_defer:
			_wake_pending = true
		else:
			GameManager.wake_hidden_sleepers()
		var _f3: int = Time.get_ticks_usec() if _sy else 0
		_upload_rgba(GameManager.army.fog_rgba())
		if _sy:
			_Opt.sys_add("fog_core", _f1 - _f0)
			_Opt.sys_add("fog_bld", _f2 - _f1)
			_Opt.sys_add("fog_wake", _f3 - _f2)
			_Opt.sys_add("fog_upload", Time.get_ticks_usec() - _f3)
		return
	for i in range(_lit.size()):
		_lit[i] = 0
	for p in _permanent:
		var d: Dictionary = p
		_stamp(_lit, float(d["x"]), float(d["z"]), float(d["r"]))
	for key in sources.keys():
		var s: Array = sources[key]
		_stamp(_lit, float(s[0]), float(s[1]), float(s[2]))
	# «Разведано» только накапливается: увидели однажды — помним всегда.
	# По МАКСИМУМУ, а не «стало 255»: иначе мягкая кайма круга обзора
	# записывалась бы в разведанное как жёсткий обрыв, и по следу прошедшего
	# отряда тянулась бы полоса со ступенчатым краем
	for i in range(_lit.size()):
		if _lit[i] > _seen[i]:
			_seen[i] = _lit[i]
	_apply_enemy_building_visibility()
	GameManager.wake_hidden_sleepers()
	_upload()

## ЧУЖИЕ ПОСТРОЙКИ ПРЯЧУТСЯ ПО «РАЗВЕДАНО», А НЕ ПО «ВИДНО СЕЙЧАС».
##
## Здание неподвижно, поэтому однажды найденная база обязана остаться на карте
## как последнее известное положение — под дымкой, но на месте. Если бы они
## гасились по is_lit(), как бойцы, вражеский замок мигал бы при каждом отходе
## разведчика, и разведка не имела бы смысла вовсе.
##
## Разница между зданиями и бойцами — это ровно то, чего просил владелец:
## база после разведки видна, а перемещения и найм войск под дымкой — нет
## (бойцы гасятся по is_lit в Unit.tick_visual).
##
## Проход дешёвый: зданий на карте десятки, и идёт он на том же такте, что и
## пересчёт маски (UPDATE_INTERVAL), а не в кадре
func _apply_enemy_building_visibility() -> void:
	# Чужие здания ВСЕХ сторон: гоблинская хижина обязана прятаться под пеленой
	# ровно так же, как красный замок.
	# ── НИЧЕЙНЫЕ РУДНИКИ — ТОЖЕ (ТЗ-C 19.09.2026) ──────────────────────────
	# Группа neutral_buildings в этот обход не входила вовсе, и рудники
	# светились сквозь неразведанную черноту с рождения карты (плюс штамп
	# «разведано» вокруг них, Main.GOLD_MINE_REVEAL_ENABLED). Правило то же,
	# что у чужих построек: не разведано — невидим, разведано — силуэт под
	# дымкой; свой (захваченный) рудник уезжает в player_buildings и виден
	# Общий туман команды (ТЗ 05.12.2026): прячутся постройки всех сторон, кроме
	# своей и союзных; без сторон слотов список прежний
	var groups: Array = ["enemy_buildings", "goblin_buildings", "neutral_buildings", "construction_sites"]
	if Unit.fog_mask != 1 or not Constants.extra_sides.is_empty():
		groups = ["neutral_buildings", "construction_sites"]
		for f in Constants.battle_factions():
			if not GameManager.fog_ours(int(f)):
				groups.append(Constants.building_group(int(f)))
	for group in groups:
		for b in GameManager.nodes_in_group_cached(String(group)):
			# Живость — на СЫРОЙ ссылке, до приведения (правило 5): снесённое
			# здание в кэше группы уже освобождено, и `as Node3D` бросал
			# «Trying to cast a freed object» (зонд длинной партии, 15-я мин)
			if b == null or not is_instance_valid(b):
				continue
			var bl := b as Node3D
			if bl == null or not bl.has_method("set_fog_hidden"):
				continue
			# Свои стройплощадки прятать не от кого: группа construction_sites
			# общая на обе стороны
			if GameManager.fog_ours(int(bl.get("faction"))):
				bl.set_fog_hidden(false)
				continue
			var gp := bl.global_position
			bl.set_fog_hidden(not is_seen(gp.x, gp.z))
	# СОЮЗНЫЕ ПОСТРОЙКИ ВИДНЫ ВСЕГДА (ТЗ 15.12.2026, п. 1): спрятанная при
	# рождении (союз объявлен позже, загрузка сейва) возвращается на карту —
	# иначе в общий обход её группа не попадает вовсе
	for f in Constants.battle_factions():
		var fi: int = int(f)
		if fi == Constants.FACTION_PLAYER or not GameManager.fog_ours(fi):
			continue
		for b in GameManager.nodes_in_group_cached(Constants.building_group(fi)):
			if b == null or not is_instance_valid(b):
				continue
			if bool(b.get("_fog_hidden")):
				b.call("set_fog_hidden", false)

## СХЛОПЫВАНИЕ ИСТОЧНИКОВ ПО ГРУБОЙ СЕТКЕ. Ключ — ячейка SRC_CELL, значение —
## [x, z, r] с НАИБОЛЬШИМ радиусом из попавших в неё. К радиусу добавляется
## половина диагонали ячейки: круг рисуется из её центра, а закрывать обязан
## обзор любого, кто в ней стоит
func _collect_unit_sources(out: Dictionary) -> void:
	var pad: float = SRC_CELL * 0.71
	for u in GameManager._live_units:
		var un := u as Unit
		if un == null or not is_instance_valid(un) or un.is_dead():
			continue
		if not GameManager.fog_ours(un.faction):
			continue
		var gp := un.global_position
		var r: float = un.vision_range()
		_add_source(out, gp.x, gp.z, r + pad)

func _collect_building_sources(out: Dictionary) -> void:
	var pad: float = SRC_CELL * 0.71
	# Постройки союзников по команде — тоже глаза (общий туман, ТЗ 05.12.2026)
	var bgroups: Array = ["player_buildings"]
	if Unit.fog_mask != 1:
		bgroups = []
		for f in Constants.battle_factions():
			if GameManager.fog_ours(int(f)):
				bgroups.append(Constants.building_group(int(f)))
	for b in _cat_groups(bgroups):
		# Живость — на СЫРОЙ ссылке, до приведения (правило 5): снесённая
		# постройка в кэше группы уже освобождена (qa_sel2 D, руины)
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Node3D
		if bl == null:
			continue
		var gp := bl.global_position
		# Обзор — у самой постройки (Building.vision_radius): башня видит на
		# TOWER_VISION, остальные на BUILDING_VISION
		var vr: float = (bl as Building).vision_radius() if bl is Building \
			else _UCfg.BUILDING_VISION
		_add_source(out, gp.x, gp.z, vr + pad)
	# Стройплощадки — тоже свои глаза: пока замок строится, вокруг него должно
	# быть видно, иначе бригада работает в темноте.
	#
	# ── ТОЛЬКО СВОИ. ЗДЕСЬ БЫЛА ДЫРА, И ЧЕРЕЗ НЕЁ БЫЛА ВИДНА ВСЯ БАЗА ИИ ──────
	# Группа "construction_sites" ОБЩАЯ на обе стороны (это же отмечено этажом
	# ниже, в _apply_enemy_building_visibility, — там фракцию проверяют). Здесь
	# проверки не было, поэтому КАЖДЫЙ фундамент противника раскрывал игроку
	# круг радиусом BUILDING_VISION (42 м) вокруг себя. ИИ строит барак и кузницу
	# в первые же минуты — и его база вспыхивала на карте вместе с замком,
	# стенами и лесом, ровно как на скриншоте владельца. Прятание чужих зданий по
	# is_seen при этом работало верно: земля-то честно числилась разведанной.
	#
	# Это же объясняет, почему дыру не ловили стенды: qa_fog проверяет «свой
	# юнит раскрывает / отошёл — потемнело», а не «чужая стройка не раскрывает».
	# Проверка добавлена (qa_fog G1)
	for s in GameManager.nodes_in_group_cached("construction_sites"):
		if not is_instance_valid(s):
			continue
		var st := s as Node3D
		if st == null:
			continue
		if not GameManager.fog_ours(int(st.get("faction"))):
			continue
		var gp2 := st.global_position
		var vr2: float = _UCfg.STOREHOUSE_VISION if String(st.get("target_id")) == "storehouse" 			else _UCfg.BUILDING_VISION
		_add_source(out, gp2.x, gp2.z, vr2 + pad)

## Узлы нескольких групп подряд (кэш групп — только читать)
func _cat_groups(groups: Array) -> Array:
	if groups.size() == 1:
		return GameManager.nodes_in_group_cached(String(groups[0]))
	var out: Array = []
	for g in groups:
		out.append_array(GameManager.nodes_in_group_cached(String(g)))
	return out

func _add_source(out: Dictionary, x: float, z: float, r: float) -> void:
	var kx: int = int(floor(x / SRC_CELL))
	var kz: int = int(floor(z / SRC_CELL))
	var key: int = kz * 100000 + kx
	var prev = out.get(key)
	if prev == null:
		out[key] = [(float(kx) + 0.5) * SRC_CELL, (float(kz) + 0.5) * SRC_CELL, r]
	elif r > float((prev as Array)[2]):
		(prev as Array)[2] = r

## Залить круг в байтовую карту. Обход по строкам с половинной хордой —
## перебирать квадрат и отбрасывать углы было бы в 1.27 раза дороже.
##
## Круги НАКЛАДЫВАЮТСЯ ПО МАКСИМУМУ, а не перезаписью: соседние источники
## перекрываются, и запись «внахлёст» затирала бы яркую середину одного круга
## бледной каймой другого — по стыку шёл бы тёмный шов.
##
## sqrt считается ТОЛЬКО в кайме (внешнее кольцо шириной EDGE_FEATHER):
## внутренность круга — это простое сравнение квадратов, а кайма занимает малую
## долю площади, поэтому мягкий край почти ничего не стоит
func _stamp(map: PackedByteArray, x: float, z: float, radius: float) -> void:
	if radius <= 0.0 or cols <= 0:
		return
	var cx: float = (x + _half_x) / MASK_CELL
	var cz: float = (z + _half_z) / MASK_CELL
	var rc: float = radius / MASK_CELL
	var inner: float = maxf(rc - EDGE_FEATHER / MASK_CELL, 0.0)
	var inner2: float = inner * inner
	var feather: float = maxf(rc - inner, 0.001)
	var z0: int = maxi(int(floor(cz - rc)), 0)
	var z1: int = mini(int(ceil(cz + rc)), rows - 1)
	var r2: float = rc * rc
	for iz in range(z0, z1 + 1):
		var dz: float = float(iz) + 0.5 - cz
		var dz2: float = dz * dz
		var half: float = r2 - dz2
		if half <= 0.0:
			continue
		half = sqrt(half)
		var x0: int = maxi(int(floor(cx - half)), 0)
		var x1: int = mini(int(ceil(cx + half)), cols - 1)
		var base: int = iz * cols
		for ix in range(x0, x1 + 1):
			var dx: float = float(ix) + 0.5 - cx
			var d2: float = dx * dx + dz2
			var v: int = 255
			if d2 > inner2:
				# Кайма: от полной яркости на inner до нуля на rc
				v = int(clampf((rc - sqrt(d2)) / feather, 0.0, 1.0) * 255.0)
			var o: int = base + ix
			if v > map[o]:
				map[o] = v

## Готовый RGBA от ядра — прямо в текстуру
func _upload_rgba(data: PackedByteArray) -> void:
	if _img == null or cols <= 0:
		return
	_img.set_data(cols, rows, false, Image.FORMAT_RGBA8, data)
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
	else:
		_tex.update(_img)

## Переложить обе карты в текстуру: R — видно сейчас, G — разведано
func _upload() -> void:
	if _img == null or cols <= 0:
		return
	var data := PackedByteArray()
	data.resize(cols * rows * 4)
	for i in range(cols * rows):
		var o: int = i * 4
		data[o]     = _lit[i]
		data[o + 1] = _seen[i]
		data[o + 2] = 0
		data[o + 3] = 255
	_img.set_data(cols, rows, false, Image.FORMAT_RGBA8, data)
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
	else:
		_tex.update(_img)

## Показать/скрыть саму пелену, не трогая расчёт видимости
func set_plane_visible(v: bool) -> void:
	if _plane != null and is_instance_valid(_plane):
		_plane.visible = v
