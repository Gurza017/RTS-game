extends Castle
## ═══════════════════════════════════════════════════════════════════════════
## ОБОРОНИТЕЛЬНАЯ БАШНЯ (заказ владельца, 09.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## НАСЛЕДУЕТ ЗАМОК ради гарнизона — тем же порядком и по той же причине, что
## хижина гоблинов: принять отряд, спрятать с карты, лечить, доукомплектовать,
## выпустить через ворота у нарисованной двери. Писать это заново значило бы
## завести вторую реализацию гарнизона со своими болезнями.
##
## От замка отличается ровно четырьмя вещами, и все они выражены
## ПЕРЕОПРЕДЕЛЕНИЯМИ, а не развилками внутри Castle:
##   • принимает ТОЛЬКО ЛУЧНИКОВ и ровно один отряд
##     (unit_stats_config.TOWER_GARRISON_*, см. garrison_accepts / garrison_limit);
##   • отряд НЕ ВЫХОДИТ САМ, когда вылечен: башня — это пост, а не лазарет
##     (_auto_release). Наружу — по ПКМ по башне или кнопкой в панели;
##   • обзор в тумане TOWER_VISION вместо BUILDING_VISION (vision_radius);
##   • на площадке стоит ЧАСОВОЙ, пока внутри есть лучники (_sync_sentinel).
##
## И ЭТО НЕ КРЕПОСТЬ: is_stronghold() = false. Все места, где «замок» значит
## «столица» — зона застройки, кнопка «в замок», условие поражения, точка
## базы для ИИ, — спрашивают именно это, а не `is Castle`.
##
## Файл НАМЕРЕННО без class_name: подключается через preload/load, поэтому не
## зависит от global_script_class_cache.cfg (тот же приём, что у House).

const _UCfgT := preload("res://scripts/unit_stats_config.gd")
const _BBUtilT := preload("res://scripts/BillboardUtil.gd")
const _BallistaT := preload("res://scripts/Ballista.gd")
const _ClockT := preload("res://scripts/GameClockStep.gd")
const _GST := preload("res://scripts/game_settings.gd")
const _TTech := preload("res://scripts/defense/TowerTech.gd")
const _UpNotifyT := preload("res://scripts/fx/UpgradeNotify.gd")
## Модуль крыши — общий _Roof из Castle

## Ворота у подножия: башня узкая, замковые 6.5 м увели бы точку выхода на
## пустую траву далеко перед рисунком
const TOWER_GATE := 2.6

## ── ЧАСОВОЙ НА ПЛОЩАДКЕ ─────────────────────────────────────────────────────
## Где у Tower.png площадка: деревянный настил лежит на 0.60 высоты рисунка
## (обмер: настил на 100-110 px из 256 снизу). Подбирается глазом в окне
const SENTINEL_FOOT_FRAC := 0.60
## Сторона квада часового, метры. Кадр Archer_Idle 192 px при пикселе бойца
## ~0.0108 м даёт 2.07; чуть меньше — часовой стоит дальше от камеры, чем
## подножие, и не должен читаться крупнее прохожего
const SENTINEL_SIZE_M := 1.9
## Пустое поле под ступнями в кадре Archer_Idle: 56 px из 192 (обмер PIL).
## Низ квада опускается на эту долю ниже настила, чтобы ноги стояли на нём
const SENTINEL_FOOT_PAD := 56.0 / 192.0

## ── МЕСТА НА НАСТИЛЕ: КРУГ, А НЕ ШЕРЕНГА (заказ спринта 14) ───────────────
## Было: все спрайты расходились от середины ВДОЛЬ ОДНОЙ ЛИНИИ, и десять
## лучников вытягивались в длинную полосу шире самой башни — на скриншоте это
## читалось как строй, вставший на карниз.
##
## Стало: один в ЦЕНТРЕ площадки, остальные равномерно по ЭЛЛИПСУ вокруг него.
## Эллипс, а не круг, потому что настил виден под наклоном камеры: круг на
## горизонтальной площадке проецируется в эллипс, сплюснутый по вертикали
## экрана ровно в sin(наклона) раз — это и есть SENTINEL_RING_SQUASH.
##
## ГЛУБИНА БЕРЁТСЯ ИЗ ТОГО ЖЕ СИНУСА: стоящий «за» центром обязан рисоваться
## позади, а спрайты лежат в одной плоскости билборда, и порядок задаёт только
## сдвиг по Z. Поэтому места считаются ОДНОЙ формулой — иначе картинка и
## порядок перекрытия разъехались бы.
const SENTINEL_RING_FRAC := 0.30      # радиус круга, доля ширины постройки
const SENTINEL_RING_SQUASH := 0.42    # сплющивание по экрану (наклон камеры)
const SENTINEL_RING_DEPTH := 0.16     # разнос по глубине, м

## Место idx на настиле: (вбок, вверх, вглубь) от середины площадки.
## Нулевой — в центре, остальные по кругу. Всего мест — сколько видимых
## лучников держит башня (unit_stats_config.TOWER_VISIBLE_ARCHERS)
## Место idx на настиле — считает RoofGarrison._ring_spot тем же правилом
static func sentinel_spot(idx: int, total: int, width: float) -> Vector3:
	if idx <= 0 or total <= 1:
		return Vector3.ZERO
	var r: float = width * SENTINEL_RING_FRAC
	var on_ring: int = maxi(total - 1, 1)
	var a: float = TAU * (float(idx - 1) + 0.5) / float(on_ring)
	return Vector3(cos(a) * r, sin(a) * r * SENTINEL_RING_SQUASH, -sin(a) * SENTINEL_RING_DEPTH)

## ── ВСЯ ПЛОЩАДКА ЖИВЁТ В ОБЩЕМ МОДУЛЕ RoofGarrison (ТЗ 14.09.2026) ─────────
## Спрайты на настиле, огонь за укрытых, урон дальнего боя по лучнику на
## площадке, тела у подножия и выпуск — один код на башню, бараки и крепость
## (см. scripts/RoofGarrison.gd). Здесь остались только раскладка (кольцо) и
## прежние имена, по которым башню спрашивают панель и стенды
func _roof_setup():
	var r = _Roof.new()
	r.setup(self, _Roof.LAYOUT_RING, int(_UCfgT.ROOF_VISIBLE.get("tower", _UCfgT.TOWER_VISIBLE_ARCHERS)),
		float(_UCfgT.ROOF_FOOT_FRAC.get("tower", SENTINEL_FOOT_FRAC)) + _OptB.tower_roof_lift)
	return r

## Сколько выстрелов сделано с площадки (стенды)
var shots_fired: int:
	get:
		return int(_roof.shots_fired) if _roof != null else 0

func _configure() -> void:
	building_id  = "tower"
	sprite_path  = ""
	max_health   = _UCfgT.building_stat("tower", "max_hp", 1200.0)
	build_size   = _UCfgT.building_size("tower", Vector3(3.4, 3.0, 3.4))
	display_name = String(_UCfgT.building_cfg("tower").get("name", "Башня"))
	# СКЛАДА НЕТ: башня — не столица, рабочим сдавать сюда нечего
	is_dropoff   = false
	squad_size   = 1
	squad_cols   = 4
	squad_spacing = 0.55
	spawn_offset = Vector3(0.0, 0.0, TOWER_GATE)

## Не дальше периметра рисунка — см. Building.gate_depth
func gate_depth() -> float:
	if _draw_half_w >= 0.0:
		return minf(TOWER_GATE, _draw_half_w + GATE_CLEARANCE)
	return TOWER_GATE

## Башня — не крепость (см. шапку)
func is_stronghold() -> bool:
	return false

func garrison_limit() -> int:
	return _UCfgT.TOWER_GARRISON_LIMIT

func garrison_accepts(unit_type: String) -> bool:
	# Баллиста на площадке (или идёт её установка) — лучникам места нет
	if ballista_blocks_garrison():
		return false
	# Свои стрелки площадки (roof_upgrade): ручной посадки нет
	if roof_owned() and not _roof_seat_internal:
		return false
	return unit_type in _UCfgT.TOWER_GARRISON_TYPES

## Башня с баллистой лучников не держит
func roof_want() -> int:
	return 0 if ballista_blocks_garrison() else roof_squads_max()

## Башня без вида (ИИ, стенд, старый сейв) встаёт с лучниками; у ИИ каждая
## вторая — с баллистой (если баллисты включены в настройках)
static var _ai_kind_n: int = 0
func _roof_first() -> void:
	if tower_kind != "" or not garrison.is_empty():
		return
	if Constants.is_ai_side(faction) and _GST.ballistae():
		_ai_kind_n += 1
		if (_ai_kind_n & 1) == 0 and apply_tower_kind(_TTech.KIND_BALLISTA):
			return
	apply_tower_kind(_TTech.KIND_ARCHERS)

## Вылеченный отряд остаётся на посту
func _auto_release() -> bool:
	return false

## Обзор выше стрелка (см. unit_stats_config.TOWER_VISION)
func vision_radius() -> float:
	return _UCfgT.TOWER_VISION

## Тик нужен только с гарнизоном (или очередью ко входу) и на время работ по
## укреплению; золота башня не даёт
func _needs_tick() -> bool:
	return _def_tick_needed() or not garrison.is_empty() or not _incoming.is_empty() or _fort_left > 0.0 \
		or _bal_left > 0.0 or _ballista != null

# ═════════════════════════════════════════════════════════════════════════════
# УКРЕПЛЕНИЕ БАШНИ (ТЗ 20.10.2026, блок 4)
# ═════════════════════════════════════════════════════════════════════════════
## Ступени — unit_stats_config.TOWER_FORT_LEVELS. Работы идут таймером здания
## (башня продолжает стоять и стрелять, гарнизон не выходит); по окончании —
## прибавка к запасу жизни, снижение входящего урона и «каменный» рисунок.
## Сохраняется (SaveLoadManager: поле "fort")
signal fortified(level: int)
var fort_level: int = 0
var _fort_left: float = 0.0
var _fort_total: float = 0.0

func fort_max() -> int:
	return _UCfgT.TOWER_FORT_LEVELS.size()

## Описание СЛЕДУЮЩЕЙ ступени; пусто — предел
func fort_next() -> Dictionary:
	if fort_level >= fort_max():
		return {}
	return _UCfgT.TOWER_FORT_LEVELS[fort_level]

func fort_cost() -> Dictionary:
	var n: Dictionary = fort_next()
	if n.is_empty():
		return {}
	var c := {}
	if float(n.get("cost_wood", 0.0)) > 0.0:
		c[Constants.RESOURCE_WOOD] = int(n["cost_wood"])
	if float(n.get("cost_stone", 0.0)) > 0.0:
		c[Constants.RESOURCE_STONE] = int(n["cost_stone"])
	# Единая кнопка (tower_one_upgrade): ступень ведёт и баллисту — цена общая
	if _OptB.tower_one_upgrade and _ballista != null and ballista_level < fort_level + 1:
		var bc: Dictionary = ballista_upgrade_cost()
		for k in bc:
			c[k] = int(c.get(k, 0)) + int(bc[k])
	return c

func fort_busy() -> bool:
	return _fort_left > 0.0

func fort_progress() -> float:
	if _fort_total <= 0.0:
		return 0.0
	return clampf(1.0 - _fort_left / _fort_total, 0.0, 1.0)

## Заказать следующую ступень. false — предел, идут работы или не хватает
func fort_start() -> bool:
	if GameManager.net_cmd("bld_up", {"b": self, "m": "fort_start"}):
		return true
	if fort_busy() or is_dead():
		return false
	var n: Dictionary = fort_next()
	if n.is_empty():
		return false
	var c: Dictionary = fort_cost()
	if not ResourceManager.can_afford(faction, c):
		return false
	ResourceManager.spend(faction, c)
	_fort_total = maxf(float(n.get("time", 0.0)), 0.01)
	_fort_left = _fort_total
	set_process(true)
	return true

## Отменить идущие работы с возвратом цены
func fort_cancel() -> bool:
	if _OptTwN.net_guard and GameManager.net_cmd("bld_up", {"b": self, "m": "fort_cancel"}):
		return true
	if not fort_busy():
		return false
	var c: Dictionary = fort_cost()
	for k in c:
		ResourceManager.add_resource(faction, int(k), float(c[k]))
	_fort_left = 0.0
	_fort_total = 0.0
	return true

## Множитель входящего урона текущей ступени
func fort_damage_mult() -> float:
	if fort_level <= 0:
		return 1.0
	var d: Dictionary = _UCfgT.TOWER_FORT_LEVELS[mini(fort_level, fort_max()) - 1]
	return float(d.get("dmg_mult", 1.0))

## Поставить ступень сразу (завершение работ, загрузка сохранения, стенды)
func fort_apply(level: int) -> void:
	level = clampi(level, 0, fort_max())
	# База ступени — с множителем живучести (bld_hp_mult): ступень прибавляет
	# ту же долю от запаса, который башня получила при постройке
	var base_hp: float = _UCfgT.building_stat("tower", "max_hp", 1200.0) * hp_mult()
	while fort_level < level:
		var d: Dictionary = _UCfgT.TOWER_FORT_LEVELS[fort_level]
		var add: float = base_hp * float(d.get("hp_add", 0.0))
		max_health += add
		current_health += add
		fort_level += 1
	_fort_look()
	_update_hp_bar()

# ═════════════════════════════════════════════════════════════════════════════
# ПРИБАВКИ ОБОРОНЫ (ТЗ 04.12.2026; числа и ручки — scripts/defense/TowerTech.gd)
# ═════════════════════════════════════════════════════════════════════════════
## Сколько запаса башня уже получила от ступени баллисты и узлов кузницы
var _tech_hp_added: float = 0.0

## Пересчитать прибавку к запасу (ступень баллисты, «Каменная кладка»,
## «Цитадель») и масштаб рисунка (tower_grow). Зовут: смена ступени баллисты,
## укрепление, конец исследования (TowerDirector). Идемпотентно: прибавка
## хранится, к запасу идёт только разница
func tech_refresh() -> void:
	var want: float = _UCfgT.building_stat("tower", "max_hp", 1200.0) * hp_mult() 		* _TTech.tower_hp_frac(self)
	var d: float = want - _tech_hp_added
	if absf(d) > 0.01 and not is_dead():
		max_health += d
		current_health = clampf(current_health + d, 1.0, max_health)
		_tech_hp_added = want
		_update_hp_bar()
	_grow_apply()

## Рост рисунка (tower_grow): масштаб всего узла от подошвы. Фундамент,
## препятствие навигации и кольцо обхода НЕ меняются (block_circles — из
## конфига); места на крыше и точка вылета стрелы идут через to_global и
## растут вместе с рисунком
func _grow_apply() -> void:
	var g: float = _TTech.grow_scale(self)
	if not is_equal_approx(scale.x, g):
		scale = Vector3(g, g, g)

## ── ВИД БАШНИ ИЗ МЕНЮ РАБОЧЕГО (ТЗ 07.12.2026, ручка tower_two_kinds) ───────
## Зовёт стройплощадка в момент достройки. «ballista» — баллиста стоит сразу
## (без таймера установки); «archers» — отряд из KIND_ARCHERS_N лучников
## рождается у ворот и зачисляется на площадку тем же garrison_now, каким
## стартовые башни красного выходят с лучниками. false — не получилось
## (баллисты выключены в настройках, нет сцены партии): башня остаётся пустой
var tower_kind: String = ""
const _OptTwN := preload("res://scripts/perf_config.gd")

func apply_tower_kind(kind: String) -> bool:
	if kind == _TTech.KIND_BALLISTA:
		if not _GST.ballistae() or _ballista != null:
			return false
		ballista_apply(true, 0)
		tower_kind = kind
		return true
	if kind != _TTech.KIND_ARCHERS or not garrison.is_empty():
		return false
	var mn: Node = GameManager.main
	if mn == null or not is_instance_valid(mn) or not mn.has_method("_spawn_squad_block"):
		return false
	var gate: Vector3 = _gate_position()
	var front: Vector3 = gate - global_position
	front.y = 0.0
	front = front.normalized() if front.length_squared() > 1e-4 else Vector3.BACK
	var side := Vector3(-front.z, 0.0, front.x)
	var sid: int = int(mn.call("_spawn_squad_block", "archer", faction, gate + front * 1.2, front, side,
		_TTech.KIND_ARCHERS_N, 5, squad_spacing))
	if sid <= 0:
		return false
	tower_kind = kind
	if roof_owned():
		_roof_ever = true
		var tsq: Variant = GameManager.squads.get(sid)
		if tsq != null:
			(tsq as Dictionary)["roof_cap"] = _TTech.KIND_ARCHERS_N
		return roof_seat(sid)
	return garrison_now(sid)

func evo_art_key() -> String:
	if building_id != "tower":
		return ""
	return "tower_ballista" if _ballista != null else "tower_archer"

func evo_art_level() -> int:
	return clampi(fort_level + 1, 1, 3)

## Четыре ступени на три рисунка (ТЗ 18.12.2026): 0→L1, 1→L2, 2→L3, 3→L3 крупнее
func evo_extra_scale() -> float:
	if _OptB.tower_stage3_big and building_id == "tower" and fort_level >= 3:
		return _OptB.tower_l3_scale
	return 1.0

func _fort_look() -> void:
	_grow_apply()
	evo_refresh()
	# Двойная баллиста на ступени 3 (ТЗ 18.12.2026): и без нового рисунка
	if _ballista != null and _ballista.has_method("_place_nodes"):
		_ballista.call("_place_nodes")
	if _sprite_mat == null:
		return
	var tints: Array = _UCfgT.TOWER_FORT_TINT
	var c: Color = tints[clampi(fort_level, 0, tints.size() - 1)]
	_sprite_mat.set_shader_parameter("modulate", c)

func _process(delta: float) -> void:
	super._process(delta)
	if _OptB.sys_meter:
		var _bt: int = Time.get_ticks_usec()
		_ballista_process()
		_OptB.sys_add("bld_ballista", Time.get_ticks_usec() - _bt)
	else:
		_ballista_process()
	if _fort_left > 0.0:
		_fort_left -= delta
		if _fort_left <= 0.0:
			_fort_left = 0.0
			fort_apply(fort_level + 1)
			if _OptB.tower_one_upgrade and _ballista != null and ballista_level < fort_level:
				ballista_apply(true, mini(fort_level, ballista_upgrade_max()))
			flash_accept()
			fortified.emit(fort_level)
			_UpNotifyT.done(faction, "tower")

## Облицовка режет ВХОДЯЩИЙ урон (стрелы, удары, туши) — до базового расчёта
func take_damage(amount: float, attacker: Node = null) -> void:
	super.take_damage(amount * fort_damage_mult(), attacker)

## ЗАМКОВОЙ МОДЕЛИ У БАШНИ НЕТ. База Castle грузит castle.glb; здесь нужен
## только коллайдер и запасной примитив — картинку положит поверх
## Building._maybe_load_building_sprite
func _build_visual() -> void:
	_add_pick_shape()
	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = build_size.x * 0.32
	cyl.bottom_radius = build_size.x * 0.4
	cyl.height = build_size.y * 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.50, 0.48, 0.44)
	mat.roughness = 0.9
	cyl.material = mat
	body.mesh = cyl
	body.position.y = build_size.y
	add_child(body)
	selection_ring = make_selection_marker()
	add_child(selection_ring)

## Дальность огня с площадки — штатная дальность лучников внутри с баффом
## высоты (GARRISON_RANGE_MULT), а не обзор башни. Гарнизон пуст — ноль
func fire_range() -> float:
	return float(_roof.fire_range()) if _roof != null else 0.0

## Точка, откуда летят стрелы: середина настила
func platform_point() -> Vector3:
	return _roof.platform_point() if _roof != null else global_position

## Куда падает труп: у ПОДНОЖИЯ башни, чуть в сторону от ворот
func corpse_spot(idx: int = 0) -> Vector3:
	return _roof.corpse_spot(idx) if _roof != null else global_position

func has_garrison() -> bool:
	return not garrison.is_empty()

## Отряд внутри (первый; у башни он один). 0 — пусто
func garrison_squad_id() -> int:
	if garrison.is_empty():
		return 0
	return int((garrison[0] as Dictionary).get("sid", 0))

## Спрайтов на настиле ровно столько, сколько живых (не больше cap)
func _sync_sentinel() -> void:
	if _roof != null:
		_roof.sync()

## Сколько ЖИВЫХ бойцов сидит внутри
func garrison_men() -> int:
	return int(_roof.men()) if _roof != null else 0

func sentinel_visible() -> bool:
	return _roof != null and int(_roof.shown()) > 0

## Сколько спрайтов лучников видно на настиле (стенды)
func archers_shown() -> int:
	return int(_roof.shown()) if _roof != null else 0

## Выпустить всех (ПКМ по башне или кнопка панели). false — внутри пусто
func release_all() -> bool:
	if garrison.is_empty() or roof_owned():
		return false
	var ids: Array = []
	for rec in garrison:
		ids.append(int((rec as Dictionary).get("sid", 0)))
	for sid in ids:
		release_garrison(int(sid))
	_sync_sentinel()
	return true

## Пепелище общее «домовое», на башне — в долю (см. Building.spawn_ruin)
func ruin_scale() -> float:
	return _UCfgT.building_stat("tower", "ruin_scale", 1.0)

# ═════════════════════════════════════════════════════════════════════════════
# БАЛЛИСТА (ТЗ 05.11.2026, второе письмо, п. 8)
# ═════════════════════════════════════════════════════════════════════════════
## Тяжёлый арбалет на площадке ВМЕСТО лучников (модуль scripts/Ballista.gd).
## Одновременно нельзя: с гарнизоном установка недоступна, с баллистой (и на
## время её установки) garrison_accepts → false. Установка и улучшения идут
## таймером башни, как укрепление; часы — игровые (GameClockStep). Сохраняется
## (SaveLoadManager: поле "ballista"). API для ИИ: ballista_can_install,
## ballista_start, ballista_installed, ballista_upgrade_start, ballista_level
signal ballista_changed(level: int)
## Ступень улучшения (0 — без улучшений; действует, только если стоит баллиста)
var ballista_level: int = 0
var _ballista = null
var _bal_left: float = 0.0
var _bal_total: float = 0.0
## Какие работы идут: 1 — установка, 2 — улучшение
var _bal_job: int = 0
var _bal_clock = _ClockT.new()

func ballista_installed() -> bool:
	return _ballista != null

## Модуль (стендам и панели); null — баллисты нет
func ballista_module():
	return _ballista

func ballista_busy() -> bool:
	return _bal_left > 0.0

## Идёт ли именно установка (а не улучшение)
func ballista_installing() -> bool:
	return _bal_left > 0.0 and _bal_job == 1

func ballista_progress() -> float:
	if _bal_total <= 0.0:
		return 0.0
	return clampf(1.0 - _bal_left / _bal_total, 0.0, 1.0)

## Лучникам вход закрыт: баллиста стоит или ставится
func ballista_blocks_garrison() -> bool:
	return _ballista != null or ballista_installing()

## Почему нельзя поставить; пусто — можно
func ballista_refusal() -> String:
	if is_dead():
		return "башня разрушена"
	if _ballista != null:
		return "баллиста уже стоит"
	if ballista_busy():
		return "работы уже идут"
	if not _GST.ballistae():
		return "баллисты выключены в настройках"
	if not garrison.is_empty() or not _incoming.is_empty():
		return "сначала выпустите лучников"
	return ""

func ballista_can_install() -> bool:
	return ballista_refusal().is_empty()

static func _bal_cost_of(d: Dictionary) -> Dictionary:
	var c := {}
	if float(d.get("cost_wood", 0.0)) > 0.0:
		c[Constants.RESOURCE_WOOD] = int(d["cost_wood"])
	if float(d.get("cost_stone", 0.0)) > 0.0:
		c[Constants.RESOURCE_STONE] = int(d["cost_stone"])
	if float(d.get("cost_gold", 0.0)) > 0.0:
		c[Constants.RESOURCE_GOLD] = int(d["cost_gold"])
	return c

func ballista_install_cost() -> Dictionary:
	return _bal_cost_of(_UCfgT.BALLISTA_COST)

func ballista_upgrade_max() -> int:
	return _UCfgT.BALLISTA_UPG_LEVELS.size()

## Описание СЛЕДУЮЩЕЙ ступени улучшения; пусто — предел (или баллисты нет)
func ballista_upgrade_next() -> Dictionary:
	if _ballista == null or ballista_level >= ballista_upgrade_max():
		return {}
	return _UCfgT.BALLISTA_UPG_LEVELS[ballista_level]

func ballista_upgrade_cost() -> Dictionary:
	var n: Dictionary = ballista_upgrade_next()
	return {} if n.is_empty() else _bal_cost_of(n)

## Итоговый множитель перезарядки ступени lvl (1.0 — без улучшений)
static func ballista_reload_mult(lvl: int) -> float:
	if lvl <= 0:
		return 1.0
	var t: Array = _UCfgT.BALLISTA_UPG_LEVELS
	return float((t[mini(lvl, t.size()) - 1] as Dictionary).get("reload_mult", 1.0))

func ballista_reload_sec() -> float:
	return _UCfgT.BALLISTA_RELOAD_SEC * ballista_reload_mult(ballista_level) * _TTech.reload_mult(self)

func ballista_reload_left() -> float:
	return float(_ballista.reload_left) if _ballista != null else 0.0

func ballista_range() -> float:
	return _UCfgT.BALLISTA_RANGE

## Заказать установку. false — нельзя (см. ballista_refusal) или не хватает
func ballista_start() -> bool:
	if _OptTwN.net_guard and GameManager.net_cmd("bld_up", {"b": self, "m": "ballista_start"}):
		return true
	if not ballista_can_install():
		return false
	var c: Dictionary = ballista_install_cost()
	if not ResourceManager.can_afford(faction, c):
		return false
	ResourceManager.spend(faction, c)
	_bal_job = 1
	_bal_total = maxf(_UCfgT.BALLISTA_BUILD_SEC, 0.01)
	_bal_left = _bal_total
	set_process(true)
	return true

## Заказать следующую ступень улучшения
func ballista_upgrade_start() -> bool:
	if _OptTwN.net_guard and GameManager.net_cmd("bld_up", {"b": self, "m": "ballista_upgrade_start"}):
		return true
	if _ballista == null or ballista_busy() or is_dead():
		return false
	var n: Dictionary = ballista_upgrade_next()
	if n.is_empty():
		return false
	var c: Dictionary = ballista_upgrade_cost()
	if not ResourceManager.can_afford(faction, c):
		return false
	ResourceManager.spend(faction, c)
	_bal_job = 2
	_bal_total = maxf(float(n.get("time", 0.0)), 0.01)
	_bal_left = _bal_total
	set_process(true)
	return true

## Отменить идущие работы с возвратом цены
func ballista_cancel() -> bool:
	if _OptTwN.net_guard and GameManager.net_cmd("bld_up", {"b": self, "m": "ballista_cancel"}):
		return true
	if not ballista_busy():
		return false
	var c: Dictionary = ballista_install_cost() if _bal_job == 1 else ballista_upgrade_cost()
	for k in c:
		ResourceManager.add_resource(faction, int(k), float(c[k]))
	_bal_left = 0.0
	_bal_total = 0.0
	_bal_job = 0
	return true

## Поставить состояние сразу (конец работ, загрузка сохранения, стенды)
func ballista_apply(on: bool, level: int = 0) -> void:
	if on and _ballista == null:
		# Свои стрелки площадки сходят вниз обычным отрядом: место занимает баллиста
		if roof_owned():
			_roof_evict()
			_roof_ever = true
		_ballista = _BallistaT.new()
		_ballista.setup(self)
	elif not on and _ballista != null:
		_ballista.drop()
		for spr in [_ballista.sprite(), _ballista.sprite2()]:
			if spr != null and is_instance_valid(spr):
				remove_child(spr)
				spr.queue_free()
		var ring = get_node_or_null("BallistaReload")
		if ring != null:
			remove_child(ring)
			ring.queue_free()
		_ballista = null
	ballista_level = clampi(level, 0, ballista_upgrade_max()) if on else 0
	tech_refresh()
	evo_refresh()
	set_process(true)

func _ballista_process() -> void:
	var dt: float = _bal_clock.step()
	if _bal_left > 0.0:
		_bal_left -= dt
		if _bal_left <= 0.0:
			_bal_left = 0.0
			var job: int = _bal_job
			_bal_job = 0
			if job == 1:
				ballista_apply(true, 0)
			elif job == 2:
				ballista_apply(true, ballista_level + 1)
			flash_accept()
			ballista_changed.emit(ballista_level)
			_UpNotifyT.done(faction, "ballista")
	if _ballista != null:
		_ballista.tick(dt, ballista_reload_sec())

func _exit_tree() -> void:
	if _ballista != null:
		_ballista.drop()
	super._exit_tree()
