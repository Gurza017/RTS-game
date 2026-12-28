extends StaticBody3D
class_name Building

const _OptB := preload("res://scripts/perf_config.gd")

const _BBUtil := preload("res://scripts/BillboardUtil.gd")
const _UCfgB  := preload("res://scripts/unit_stats_config.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _Vis    := preload("res://scripts/units/UnitVisuals.gd")
const _GSBld  := preload("res://scripts/game_settings.gd")

# ПРЕДЗАГРУЗКА СЦЕН ЮНИТОВ. preload() резолвится на этапе компиляции, поэтому
# PackedScene'ы лежат в памяти ещё до старта игры: найм отряда из 20 бойцов
# не читает диск и не даёт микро-фриза кадра. Спавн — только .instantiate().
## МОНАХ ЗДЕСЬ ОТСУТСТВОВАЛ, хотя Monk.gd написан целиком, в конфиге он есть и
## Замок предлагает его нанять (HUD._train_cmd). Заказ доходил до _spawn_one,
## сцены не находилось — push_error, и игрок оставался без бойца, ЗАПЛАТИВ за
## него (деньги списываются в момент заказа). Не хватало ровно .tscn и строчки
## здесь. Корень сцены — Node3D: Unit давно наследует именно его, а не
## CharacterBody3D, как в трёх соседних сценах (там это наследие, тела спят и
## кадру не стоят — проверено стендом qa_soa_floor/Bodies)
const PRELOAD_SCENES := {
	"worker":   preload("res://scenes/units/Worker.tscn"),
	"spearman": preload("res://scenes/units/Spearman.tscn"),
	"archer":   preload("res://scenes/units/Archer.tscn"),
	"warrior":  preload("res://scenes/units/Warrior.tscn"),
	"monk":     preload("res://scenes/units/Monk.tscn"),
	# Новые рода войск (ТЗ 09.11.2026): двуручник, тяжёлая конница, катапульта
	"swordsman": preload("res://scenes/units/Swordsman.tscn"),
	"horseman":  preload("res://scenes/units/Horseman.tscn"),
	"catapult":  preload("res://scenes/units/Catapult.tscn"),
	# ГОБЛИНЫ. Регистрация нужна не ради кнопок найма (у орды нет панели), а
	# ради Castle._revive_one: доукомплектование отряда в хижине берёт сцену
	# отсюда, и без записи разбитый отряд выходил бы из хижины прежним
	"goblin_spearman": preload("res://scenes/units/GoblinSpearman.tscn"),
	"goblin_rider":    preload("res://scenes/units/GoblinPigRider.tscn"),
	"troll":           preload("res://scenes/units/Troll.tscn"),
	"gnoll":           preload("res://scenes/units/Gnoll.tscn"),
	"big_goblin":      preload("res://scenes/units/BigGoblin.tscn"),
	"pig_boss":        preload("res://scenes/units/PigBoss.tscn"),
}

## Есть ли чем исполнить заказ на такого бойца. Спрашивают и очередь найма, и
## интерфейс: предлагать кнопку найма того, кого нельзя создать, — это отдать
## деньги в никуда
static func can_spawn(unit_name: String) -> bool:
	return PRELOAD_SCENES.has(unit_name)

## О каких типах уже пожаловались (см. _spawn_one): жалоба одна на тип, а не
## на каждого бойца из заказа
static var _missing_warned: Dictionary = {}

signal died(building)

@export var faction: int = Constants.FACTION_PLAYER
@export var max_health: float = 300.0
@export var build_size: Vector3 = Vector3(3.0, 2.0, 3.0)
@export var is_dropoff: bool = false

var display_name: String = "Building"
var current_health: float
var production_queue: Array = []
var spawn_offset: Vector3 = Vector3(3.0, 0, 0)
var selection_ring: MeshInstance3D
var sprite_path: String = ""
var _production_timer: float = 0.0
var squad_size: int = 1
var squad_cols: int = 4
## ── ИНТЕРВАЛ ВЫХОДЯЩЕГО ИЗ ЗДАНИЯ ОТРЯДА ───────────────────────────────────
## Было 0.35 — «максимально плотный строй, плечом к плечу». На экране это
## оказалось теснее самого спрайта: фигура занимает около полуметра в ширину,
## соседи налезали друг на друга силуэтами, и свежий отряд читался слипшимся
## комком с мерцающими краями (жалоба владельца по свежесозданным мечникам).
## 0.55 — это по-прежнему плотная шеренга (радиус расталкивания 0.29 м, то
## есть до толкотни ещё далеко), но силуэты уже не перекрываются
var squad_spacing: float = 0.55

## ── ЖИВУЧЕСТЬ ЗДАНИЙ (ТЗ 04.12.2026, ручка bld_hp_mult) ─────────────────────
## Множитель запаса жизни готовых построек людей (игрок и красный ИИ): здание
## не сносится за пару секунд, у игрока есть время ответить на атаку. Орда,
## ничейные постройки и стройплощадки — без множителя. 1.0 — прежняя игра
static func hp_mult_for(fac: int) -> float:
	var m: float = _OptB.bld_hp_mult
	if m == 1.0 or m <= 0.0:
		return 1.0
	if not Constants.is_human_side(fac):
		return 1.0
	return m

## Множитель этой постройки (стройплощадка — без него)
func hp_mult() -> float:
	# Стройплощадка — единственная постройка с полем target_id (ConstructionSite)
	if building_id.is_empty() and "target_id" in self:
		return 1.0
	return hp_mult_for(faction)

func _ready() -> void:
	max_health *= hp_mult()
	current_health = max_health
	if _OptSpawn.ruin_prewarm:
		call_deferred("_ruin_prewarm")
	collision_layer = Constants.LAYER_BUILDINGS
	collision_mask = 0
	# ── ВОРОТА ЗАВОДЯТСЯ ЗДЕСЬ, А НЕ ЛЕНИВО ─────────────────────────────────
	# _gate_position() зовут в том числе из _physics_process (сторожевой обход
	# гарнизона в Castle), а add_child в момент, когда движок обходит дерево,
	# отбивается — узел не добавляется, его global_position равен ЛОКАЛЬНОЙ
	# точке, и ворота оказываются у начала координат карты. Ровно так и вышло:
	# qa_garrison показал отряд, вечно идущий к точке (0, 0, 6.5) вместо замка
	_ensure_spawn_point()
	_build_visual()
	_maybe_load_building_sprite()
	add_to_group("all_buildings")
	add_to_group(Constants.building_group(faction))
	if is_dropoff:
		GameManager.register_dropoff(faction, self)
	# Постройка, возведённая при поднятом тумблере Alt, сразу получает полоску
	if GameManager.hp_bars_forced:
		_update_hp_bar()
	# ЧУЖОЕ ЗДАНИЕ ПРЯЧЕТСЯ СРАЗУ, а не со следующим пересчётом тумана.
	# Маска обновляется раз в UPDATE_INTERVAL, и без этой строки вражеская база
	# успевала мигнуть на экране в кадре своего появления — в начале партии это
	# ровно та подсказка о её местоположении, которую туман и должен скрывать.
	# ОТЛОЖЕННО: позицию зданию задают уже ПОСЛЕ add_child, в _ready она ещё
	# нулевая (та же грабля, что у ResourceNode._register_trunk)
	if faction != Constants.FACTION_PLAYER:
		call_deferred("_fog_hide_if_unscouted")
	# ФУНДАМЕНТ — ТОЖЕ ОТЛОЖЕННО (позиция задаётся после add_child), и
	# заново при переезде узла (стенды, загрузка партии)
	set_notify_transform(true)
	call_deferred("_sync_obstacle")

func _fog_hide_if_unscouted() -> void:
	if not is_inside_tree() or GameManager.fog == null:
		return
	# СОЮЗНИК НЕ ПРЯЧЕТСЯ (ТЗ 15.12.2026, п. 1): обход тумана союзные группы
	# не трогает, и крепость с башнями красного-союзника, родившиеся в первом
	# кадре (маска ещё пуста), оставались невидимыми ВСЮ партию — бойцы
	# выходили из «пустого места» у кузницы, а клик по крепости не ловился
	if GameManager.fog_ours(faction):
		set_fog_hidden(false)
		return
	set_fog_hidden(not (GameManager.fog as FogOfWar).is_seen(
		global_position.x, global_position.z))

# ─────────────────────────────────────────────────────────────────────────────
# СКРЫТИЕ В ТУМАНЕ ВОЙНЫ
#
# Чужая постройка не видна, пока разведка до неё не дошла. В отличие от бойцов
# (те прячутся по «видно СЕЙЧАС», Unit.tick_visual) здание прячется по
# «РАЗВЕДАНО ЛИ»: строение неподвижно, и однажды найденная база обязана
# оставаться на карте как последнее известное положение — под серой дымкой,
# но на месте. Именно это и разводит два требования владельца: база видна
# после разведки, а перемещения и найм войск под дымкой — нет.
#
# Гасится не только картинка, но и слой столкновений: невидимое здание не
# должно ловить клики выделения (луч выбора ходит по слоям, а не по видимости),
# иначе игрок «находил» вражескую базу, тыкая мышью в чёрное поле.
# ─────────────────────────────────────────────────────────────────────────────
var _fog_hidden: bool = false

func set_fog_hidden(hide_it: bool) -> void:
	if _fog_hidden == hide_it:
		return
	_fog_hidden = hide_it
	visible = not hide_it
	collision_layer = 0 if hide_it else Constants.LAYER_BUILDINGS

func _exit_tree() -> void:
	_drop_obstacle()
	if is_dropoff:
		GameManager.unregister_dropoff(faction, self)
	# ФЛАЖОК ТОЧКИ СБОРА ЖИВЁТ В МИРЕ, А НЕ ПОД ЗДАНИЕМ (см. _refresh_rally_marker),
	# поэтому queue_free() постройки его с собой НЕ забирает. Снесённый барак
	# оставлял на карте вечный зелёный флажок: узел-сироту, который уже некому
	# ни спрятать, ни удалить (замер qa_rally2, F6)
	if _rally_marker != null and is_instance_valid(_rally_marker):
		_rally_marker.queue_free()
	_rally_marker = null

# ─────────────────────────────────────────────────────────────────────────────
# ФУНДАМЕНТ НЕПРОХОДИМ (ТЗ 19.09.2026 «коллизии зданий»)
#
# Постройка — билборд без глубины: низ рисунка стоит у начала координат узла
# (z = 0), передняя стена — на FRONT_EDGE перед ним, всё «внутри дома» лежит
# ПОЗАДИ (z < 0). Раньше тело бойца знало только чужие тела, стволы и скалы,
# и пехота честно уходила в стену и пропадала за картинкой. Теперь фундамент
# регистрируется в ядре РЯДОМ КРУГОВ (block_circles): ширина — нарисованная
# полуширина (кольцо на земле, ring_radius), глубина — от передней стены
# (BLOCK_FRONT) до задней грани коробки размещения. Ворота (gate_depth ≥ 1.7 м
# от центра), площадка сбора, точки строителей (FRONT_EDGE + отступ) и кольцо
# подхода атакующих (ring_radius + длина руки) лежат СНАРУЖИ по построению.
# Круг, а не прямоугольник, — чтобы шаг скользил вдоль (та же геометрия, что
# у ствола) и не застревал в углах. Руина — не постройка (ходят по ней),
# загон — ограда без стен (SheepPen), пень тролля — ствол (TrollLair)
# ─────────────────────────────────────────────────────────────────────────────
## Передняя грань фундамента перед началом координат, м (строитель встаёт
## на FRONT_EDGE 0.6 + отступ; тело бойца — ещё ArmyCore.BldClear 0.25)
const BLOCK_FRONT := 0.35
## Отступ от нарисованной полуширины: рисунок у стены не режется
const BLOCK_INSET := 0.10
var _obstacle_on: bool = false
var _obstacle_at: Vector3 = Vector3.INF

## Держит ли постройка тела. Руина и загон — нет
func blocks_movement() -> bool:
	return not _dead and _OptB.building_obstacles

## Круги фундамента в МИРОВЫХ координатах: (x, z, r) подряд
func block_circles() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var rx: float = (_draw_half_w if _draw_half_w >= 0.0 else build_size.x * 0.5) - BLOCK_INSET
	var hz: float = build_size.z * 0.5
	var cx0: float = global_position.x + (_draw_cx if _draw_half_w >= 0.0 else 0.0)
	var cz0: float = global_position.z
	if rx < 0.4 or hz < 0.3:
		return out
	# ПЕРЕДНЯЯ ГРАНЬ — У НИЗА РИСУНКА (ТЗ 23.11.2026, п. 2, ручка block_front_draw):
	# рисунок сдвинут к камере на _draw_z (SPRITE_FRONT_FRAC), и его низ на
	# экране ложится на землю в z = _draw_z − _draw_base_y (камера 45°, v = y − z).
	# Замер qa_build_place C: у замка это +2.40 м, у рынка +0.88, у бараков +0.53
	# при BLOCK_FRONT 0.35 — фундамент кончался в двух метрах ЗА нарисованной
	# стеной замка; у кузницы и башни (рисунок не сдвинут) — наоборот, круги
	# торчали на 0.6-0.9 м перед стеной. Ворота (gate_depth, у замка 3.0 м)
	# остаются снаружи
	var front: float = wall_front_z()
	# Радиус круга — по глубине: от передней грани до задней; ширина
	# набирается рядом таких кругов с шагом не шире радиуса
	var r: float = minf(rx, (hz + front) * 0.5)
	var zc: float = front - r
	var span: float = maxf(rx - r, 0.0)
	var n: int = maxi(int(ceil(span * 2.0 / r)) + 1, 1)
	for k in range(n):
		var t: float = 0.0 if n == 1 else (float(k) / float(n - 1) * 2.0 - 1.0)
		out.append(cx0 + t * span)
		out.append(cz0 + zc)
		out.append(r)
	return out

## Передняя грань фундамента по +Z от начала координат, м (одна на круги
## block_circles, точки строителей и ремонтников)
func wall_front_z() -> float:
	if _OptB.block_front_draw and _draw_half_w >= 0.0:
		var hz: float = build_size.z * 0.5
		return clampf(_draw_z - _draw_base_y, -hz * 0.5, hz)
	return BLOCK_FRONT

## ── РАБОЧИЙ ВПЛОТНУЮ К ФУНДАМЕНТУ (ТЗ 26.11.2026, п. 2, build_stand_close) ─
## Зазор центра тела строителя/ремонтника от передней грани: тело ядра
## (ArmyCore.BldClear 0.25) + 5 см — фундамент по-прежнему непроходим
const STAND_FRONT_GAP := 0.30

## Подошва рисунка ГОТОВОГО здания id на земле (z от начала, камера 45°:
## сдвиг рисунка к камере минус высота нарисованного низа). INF — рисунка нет.
## По ней ставится рисунок недостроя (ConstructionSite, site_foot_match)
static func finished_foot_z(id: String, faction: int, size: Vector3) -> float:
	if id == "":
		return INF
	var path: String = GameManager.building_sprite_path(faction, id)
	if path.is_empty() or not ResourceLoader.exists(path):
		return INF
	var tex := load(path) as Texture2D
	if tex == null:
		return INF
	var quad := QuadMesh.new()
	quad.size = sprite_quad_size(tex, size)
	var r: Rect2 = _BBUtil.opaque_rect(tex)
	return front_shift_for(id, tex, quad) - quad.size.y * (1.0 - r.end.y) * _BBUtil.V_STRETCH

## ── ТОЧКА Y-СОРТИРОВКИ — ПОД НИЗОМ РИСУНКА (ТЗ 26.11.2026, п. 2) ──────────
## Шейдер берёт глубину у земли под нижней кромкой КВАДА (z = _draw_z), а
## нарисованная стена на экране стоит на земле в z = _draw_z − _draw_base_y:
## у башни это 1.4 м, у замка 0.2-0.5. Всё, кто стоял в этой полосе перед
## стеной, рисовались ЗА ней — отсюда и «рабочий за картинкой» (ТЗ 14.10) и
## точка строителя max(0.6, _draw_z) + отступ. Сдвиг точки сортировки от
## камеры на ту же полосу: base·cos(наклон) в видовых координатах
static func sort_push(base_y: float) -> float:
	return maxf(base_y, 0.0) * cos(deg_to_rad(RTSCamera.FIXED_PITCH))

## ── ТОЧКА СДАЧИ РЕСУРСОВ И ВХОДА — ВОРОТА, А НЕ ЦЕНТР (ТЗ 19.09.2026) ─────
## Рабочий нёс груз к global_position склада и сдавал в 1.8 м от него — центр
## крепости лежит ВНУТРИ фундамента, и с боков и с тыла до него не дойти
## никогда: гружёные стояли у стены и дёргались (скриншот 2). Сдача — у ворот
## (deposit_point), зона сдачи — круг DEPOSIT_RADIUS вокруг них; толчея у
## дверей выдавила к самой стене — тоже сдал (полоса DEPOSIT_WALL_PAD у
## нарисованного края: склад — всё здание)
const DEPOSIT_RADIUS := 2.4
const DEPOSIT_WALL_PAD := 0.6

func deposit_point() -> Vector3:
	return _gate_position()

func at_deposit(p: Vector3) -> bool:
	var g: Vector3 = deposit_point()
	var dx: float = p.x - g.x
	var dz: float = p.z - g.z
	if dx * dx + dz * dz <= DEPOSIT_RADIUS * DEPOSIT_RADIUS:
		return true
	var c: Vector3 = ring_center()
	var r: float = ring_radius() + DEPOSIT_WALL_PAD
	dx = p.x - c.x
	dz = p.z - c.z
	return dx * dx + dz * dz <= r * r

func _sync_obstacle() -> void:
	if not is_inside_tree():
		return
	if not blocks_movement():
		_drop_obstacle()
		return
	var circles: PackedFloat32Array = block_circles()
	if circles.is_empty():
		_drop_obstacle()
		return
	_obstacle_on = true
	_obstacle_at = global_position
	GameManager.register_building_obstacle(get_instance_id(), circles)

func _drop_obstacle() -> void:
	if not _obstacle_on:
		return
	_obstacle_on = false
	GameManager.unregister_building_obstacle(get_instance_id())

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _obstacle_on and is_inside_tree():
		if global_position.distance_squared_to(_obstacle_at) > 0.01:
			_sync_obstacle()

## Форма, по которой ЛУЧ МЫШИ попадает в постройку. Держим ссылку: пока
## спрайта нет, это коробка из конфига, а как только рисунок загружен —
## она подгоняется под НЕГО (см. _fit_pick_to_sprite)
var _pick_shape: CollisionShape3D = null

## ── ФОРМА ПОПАДАНИЯ ЗАВОДИТСЯ ОДНИМ МЕСТОМ ─────────────────────────────────
## _build_visual переопределяют и Замок, и Хижина, и Стройплощадка, и каждый
## заводил свой CollisionShape3D. Пока форма была просто коробкой из конфига,
## это сходило с рук; теперь её подгоняют под рисунок (_fit_pick_to_sprite), и
## подгонять надо ТУ САМУЮ форму, по которой стреляет луч мыши. Забыть здесь
## ссылку — значит молча оставить наследнику старое поведение, что и вышло с
## хижиной: кольцо у неё встало по рисунку, а клик по-прежнему промахивался
func _add_pick_shape() -> CollisionShape3D:
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = build_size
	collider.shape = shape
	collider.position.y = build_size.y / 2.0
	add_child(collider)
	_pick_shape = collider
	return collider

func _build_visual() -> void:
	_add_pick_shape()

	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = build_size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.35, 0.85) if faction == Constants.FACTION_PLAYER else Color(0.75, 0.2, 0.2)
	box.material = mat
	mesh_instance.mesh = box
	mesh_instance.position.y = build_size.y / 2.0
	add_child(mesh_instance)

	selection_ring = make_selection_marker()
	add_child(selection_ring)

# ─────────────────────────────────────────────────────────────────────────────
# МАРКЕР ВЫДЕЛЕНИЯ ЗДАНИЯ
# Вместо жирного жёлтого тора — спрайт Cursor_04.png из menu ui, положенный
# ПЛАШМЯ на землю под зданием: он подчёркивает постройку, а не обхватывает её
# кольцом. Общий для Building, Castle и ConstructionSite — рисунок выделения
# должен быть один на все здания.
# ─────────────────────────────────────────────────────────────────────────────
const SELECT_CURSOR_PATH := "res://assets/environment/menu ui/Cursor_04.png"

func make_selection_marker() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "SelectionMarker"
	var tex: Texture2D = null
	if ResourceLoader.exists(SELECT_CURSOR_PATH):
		tex = load(SELECT_CURSOR_PATH) as Texture2D

	if tex != null:
		var quad := QuadMesh.new()
		# МАРКЕР ОБЛЕГАЕТ ФУНДАМЕНТ, А НЕ ОБВОДИТ ПОЛЯНУ ВОКРУГ.
		# Было: сторона = max(x, z) × 1.45, то есть у замка 8×8 скобки
		# расходились на 11.6 м — на скриншоте игрока они висели далеко за
		# стенами и цеплялись за соседние объекты.
		# Стало: РАЗМЕР ПО КАЖДОЙ ОСИ СВОЙ (прямоугольные постройки получают
		# прямоугольный маркер) и всего +8% на то, чтобы уголки не сливались
		# со стеной вплотную
		quad.size = Vector2(build_size.x * 1.08, build_size.z * 1.08)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture  = tex
		mat.transparency    = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
		# Лежит на земле — глубину не пишет, иначе спорит с травой за z-fight
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.render_priority = 2
		quad.material = mat
		mi.mesh = quad
		# QuadMesh смотрит в +Z; поворот на -90° по X кладёт его на грунт
		mi.rotation_degrees.x = -90.0
		mi.position.y = 0.06
	else:
		# Запасной вариант, если ассета нет: прежнее кольцо
		var torus := TorusMesh.new()
		torus.inner_radius = build_size.x * 0.7
		torus.outer_radius = build_size.x * 0.85
		var ring_mat := StandardMaterial3D.new()
		ring_mat.albedo_color = Color(1, 1, 0)
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		torus.material = ring_mat
		mi.mesh = torus
		mi.position.y = 0.25

	mi.visible = false
	return mi

# Ключ здания в раскладке цветных спрайтов (game_settings.BUILDING_SPRITES).
# Подклассы задают его в _ready() ДО super._ready()
var building_id: String = ""

# ─────────────────────────────────────────────────────────────────────────────
# РАЗМЕР СПРАЙТА ПОСТРОЙКИ — ПО ПРОПОРЦИЯМ КАРТИНКИ, А НЕ ПО КОРОБКЕ КОЛЛИЗИИ
#
# БЫЛО: Vector2(build_size.x * 1.1, build_size.y * 1.2). Обе стороны квада
# брались из ГАБАРИТА постройки, то есть из коробки, которая описывает её
# ПЛАН и высоту для расчётов, а не пропорции рисунка. Совпадало это только у
# замка, у которого коробка (8 × 6) случайно близка к его текстуре 320×256.
# Остальным доставалось:
#   • Бараки — картинка 192×256 (соотношение 0.75), коробка давала 3.85 × 2.64
#     (1.46). Рисунок растягивался вширь ВДВОЕ — ровно та «приплюснутость»;
#   • Домики — 128×192 (0.67) против 2.86 × 2.64 (1.08): сплющены в 1.6 раза;
#   • Башня — 128×256 (0.5) против коробки 3.3 × 2.4: сплющена в 2.7 раза.
#
# СТАЛО: ширина по-прежнему привязана к плану постройки (пятно на земле должно
# совпадать с коллизией и маркером выделения), а ВЫСОТА выводится из
# соотношения сторон самой текстуры. Пропорции картинки сохраняются точно,
# каким бы ни был габарит в конфиге.
# ─────────────────────────────────────────────────────────────────────────────

## Ширина спрайта относительно плана постройки: небольшой запас, чтобы стены
## рисунка не обрезались ровно по коробке коллизии
const SPRITE_WIDTH_FACTOR := 1.1

## Размер квада под текстуру постройки с СОХРАНЕНИЕМ пропорций картинки
static func sprite_quad_size(tex: Texture2D, box: Vector3) -> Vector2:
	var w: float = box.x * SPRITE_WIDTH_FACTOR
	var aspect: float = _BBUtil.frame_aspect(tex)
	if aspect <= 0.01:
		aspect = 1.0
	return Vector2(w, w / aspect)

## ── АНИМИРОВАННАЯ ПОСТРОЙКА ────────────────────────────────────────────────
## Ноль — статичная картинка (все здания людей). Больше нуля — лента листается
## с этой частотой: так у хижины гоблинов идёт дым из трубы. Здание при этом
## остаётся неподвижным, к камере не доворачивается и от билборда не зависит
func sprite_fps() -> float:
	return 0.0

## Сдвиг фазы ленты. Берётся от номера узла, а не случайно: два прогона стенда
## обязаны давать одну картинку, а десять соседних хижин — разный такт дыма
func sprite_frame_phase() -> float:
	if sprite_fps() <= 0.0:
		return 0.0
	return float(get_instance_id() % 97) * 0.13

func _maybe_load_building_sprite() -> void:
	# ЦВЕТ ФРАКЦИИ в приоритете: Castle.png из «{Цвет} Buildings».
	# sprite_path остаётся запасным путём, если цветного набора нет
	var path := ""
	if not building_id.is_empty():
		path = GameManager.building_sprite_path(faction, building_id)
	if path.is_empty() or not ResourceLoader.exists(path):
		path = sprite_path
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var tex := load(path) as Texture2D
	if tex == null:
		return
	_evo_base_tex = tex
	_evo_shown = ""
	var evo0: Texture2D = _evo_tex()
	if evo0 != null:
		_evo_shown = _evo_path()
		tex = evo0
	for child in get_children():
		if child == selection_ring:
			continue
		if child is CollisionShape3D:
			continue
		child.visible = false
	var quad := QuadMesh.new()
	_evo_k_shown = evo_extra_scale() if not _evo_shown.is_empty() else 1.0
	quad.size = sprite_quad_size(tex, build_size) * _evo_w_mult(tex) * _evo_k_shown
	# ЗДАНИЕ СТОИТ НАМЕРТВО. Раньше здесь был цилиндрический билборд, и при
	# орбите камеры замок/бараки доворачивались к зрителю — читалось как
	# вращение постройки на месте вокруг своей оси. Теперь ориентация мировая:
	# спрайт зафиксирован фасадом на +Z (исходное направление взгляда камеры,
	# _orbit_yaw = 0) и с камерой не связан вообще.
	quad.material = _BBUtil.make_building_material(tex, Color.WHITE, 0.5,
		sprite_fps(), sprite_frame_phase())
	_sprite_mat = quad.material as ShaderMaterial
	var billboard := MeshInstance3D.new()
	billboard.name = "BuildingSprite"
	billboard.mesh = quad
	# Низ спрайта ложится ровно на грунт: квад центрируется в своём начале
	# координат, поэтому подъём равен ПОЛОВИНЕ его высоты
	billboard.position.y = quad.size.y * 0.5
	# Явно нулевой поворот: узел здания никем не вращается, но пусть это
	# будет видно из кода — фасад смотрит строго по мировому +Z
	billboard.rotation = Vector3.ZERO
	add_child(billboard)
	# ── РИСУНОК ПО ЦЕНТРУ ЛОГИЧЕСКОЙ ЗОНЫ (ТЗ 12.10.2026) ───────────────────
	# Низ рисунка стоял В НАЧАЛЕ КООРДИНАТ здания, а всё логическое — кольцо
	# трупов башни, кольцо штурма, гарнизон у ворот, прицел — считается от
	# начала координат как от ЦЕНТРА: на экране кольцо павших лучников ложилось
	# перед башней и сбоку, а не вокруг неё. Рисунок съезжает к камере на
	# sprite_front_shift(): нарисованное основание встаёт вокруг центра зоны
	_draw_z = sprite_front_shift(tex, quad)
	billboard.position.z = _draw_z
	# Рамка выделения переезжает НА РИСУНОК: пока её строили в _build_visual,
	# обмерять было нечего (см. _fit_marker_to_sprite)
	_fit_marker_to_sprite(tex, quad)
	# Точка сортировки — у земли под нарисованной стеной (sort_push)
	if _OptB.build_stand_close and _sprite_mat != null:
		_sprite_mat.set_shader_parameter("depth_push", sort_push(_draw_base_y))
	# И ФОРМА ПОПАДАНИЯ ЛУЧА — ТУДА ЖЕ (см. _fit_pick_to_sprite)
	_fit_pick_to_sprite(tex, quad)
	_add_ground_shadow()
	_evo_roof_fit(tex)

# ── НОВЫЙ ДИЗАЙН ЗДАНИЙ ПО УРОВНЯМ (ТЗ 17.12.2026, блок 5) ───────────────────
# Галочка настроек «Применить новый дизайн зданий» (game_settings.new_building_art):
# рисунок башни лучников, башни-баллисты, бараков и крепости берётся из
# assets/buildings_evo/<цвет>/<вид>_L<1..3>.png по ступени улучшения. Снята —
# прежний рисунок. Логика (фундамент, запас, гарнизон) не меняется вовсе
const _GSEvo := preload("res://scripts/game_settings.gd")
var _evo_base_tex: Texture2D = null
var _evo_shown: String = ""

## Вид рисунка нового набора ("" — у постройки его нет)
func evo_art_key() -> String:
	return ""

## Ступень рисунка 1..3
func evo_art_level() -> int:
	return 1

## Доп. масштаб рисунка нового набора сверх его ступени (ТЗ 18.12.2026: у
## башни 4 ступени на 3 рисунка — 3-я крупнее 2-й). 1.0 — без изменений
var _evo_k_shown: float = 1.0
func evo_extra_scale() -> float:
	return 1.0

func _evo_path() -> String:
	if not _OptB.new_building_art or not _GSEvo.new_building_art():
		return ""
	var key: String = evo_art_key()
	if key.is_empty():
		return ""
	var p: String = _GSEvo.evo_sprite(GameManager.color_of(faction), key, evo_art_level())
	return p if not p.is_empty() and ResourceLoader.exists(p) else ""

func _evo_tex() -> Texture2D:
	var p: String = _evo_path()
	return (load(p) as Texture2D) if not p.is_empty() else null

## Новый рисунок шире исходного — квад растёт в ту же долю (пиксель того же размера)
func _evo_w_mult(tex: Texture2D) -> float:
	if _evo_base_tex == null or tex == _evo_base_tex or _evo_shown.is_empty():
		return 1.0
	var w0: float = _evo_base_tex.get_size().x
	return tex.get_size().x / w0 if w0 > 0.0 else 1.0

## Настил крыши на новом рисунке стоит на своей высоте (таблица game_settings.EVO_PLATFORM)
func _evo_roof_fit(tex: Texture2D) -> void:
	var rf: Variant = get("_roof")
	if rf == null:
		return
	if not rf.has_meta("foot0"):
		rf.set_meta("foot0", float(rf.foot_frac))
		rf.set_meta("flank0", float(rf.flank_foot_frac))
	var f0: float = float(rf.get_meta("foot0"))
	var fl0: float = float(rf.get_meta("flank0"))
	var up: float = _GSEvo.evo_platform_px(evo_art_key(), evo_art_level()) if not _evo_shown.is_empty() else 0.0
	var h: float = tex.get_size().y
	if up > 0.0 and h > 0.0 and _evo_base_tex != null:
		var k: float = _evo_base_tex.get_size().y / h
		rf.foot_frac = up / h
		rf.flank_foot_frac = up / h + (fl0 - f0) * k
	else:
		rf.foot_frac = f0
		rf.flank_foot_frac = fl0
	if rf.has_method("relayout"):
		rf.call("relayout")
	if rf.has_method("sync"):
		rf.call("sync")
	var bl: Variant = get("_ballista")
	if bl != null and bl.has_method("_place_nodes"):
		bl.call("_place_nodes")

## Сменить рисунок на месте (ступень выросла, галочку переключили). Узлы
## постройки не пересоздаются: меняется текстура и размер того же квада
func evo_refresh() -> void:
	if evo_art_key().is_empty() or _evo_base_tex == null or _sprite_mat == null or is_dead():
		return
	var want: String = _evo_path()
	var want_k: float = evo_extra_scale() if not want.is_empty() else 1.0
	if want == _evo_shown and is_equal_approx(want_k, _evo_k_shown):
		return
	_evo_k_shown = want_k
	var spr := get_node_or_null("BuildingSprite") as MeshInstance3D
	if spr == null or not (spr.mesh is QuadMesh):
		return
	_evo_shown = want
	var tex: Texture2D = (load(want) as Texture2D) if not want.is_empty() else _evo_base_tex
	if tex == null:
		tex = _evo_base_tex
		_evo_shown = ""
	if _evo_shown.is_empty():
		_evo_k_shown = 1.0
	var quad := spr.mesh as QuadMesh
	quad.size = sprite_quad_size(tex, build_size) * _evo_w_mult(tex) * _evo_k_shown
	_sprite_mat.set_shader_parameter("albedo_tex", tex)
	spr.position.y = quad.size.y * 0.5
	_draw_z = sprite_front_shift(tex, quad)
	spr.position.z = _draw_z
	_fit_marker_to_sprite(tex, quad)
	if _OptB.build_stand_close:
		_sprite_mat.set_shader_parameter("depth_push", sort_push(_draw_base_y))
	_fit_pick_to_sprite(tex, quad)
	_add_ground_shadow()
	_evo_roof_fit(tex)

# ── ТЕНЬ У ОСНОВАНИЯ (ТЗ 30.10.2026, скриншот Tiny Swords) ───────────────────
# Готовых подложек у построек нет — постройка «парила» над травой. Плоский
# эллипс на земле под нарисованным основанием: по ширине рисунка, центр чуть
# за его передней кромкой, затемнение тает к краю (shaders/ground_shadow)
const GROUND_SHADOW_SHADER := preload("res://shaders/ground_shadow.gdshader")
const SHADOW_W_MULT := 1.12      ## ширина эллипса к ширине рисунка
const SHADOW_DEPTH_MULT := 0.62  ## глубина эллипса к ширине рисунка
const SHADOW_BACK := 0.0         ## доля глубины за передней кромкой рисунка (0 — эллипс целиком за кромкой, видна полоса у основания)
const SHADOW_LIFT := 0.04        ## над грунтом, м
var _ground_shadow: MeshInstance3D = null

func _add_ground_shadow() -> void:
	if not _OptB.building_shadow or _draw_half_w <= 0.0:
		return
	if _ground_shadow != null and is_instance_valid(_ground_shadow):
		_ground_shadow.queue_free()
	var w: float = _draw_half_w * 2.0 * SHADOW_W_MULT
	var d: float = _draw_half_w * 2.0 * SHADOW_DEPTH_MULT
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, d)
	var mat := ShaderMaterial.new()
	mat.shader = GROUND_SHADOW_SHADER
	mat.render_priority = -20
	pm.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "GroundShadow"
	mi.mesh = pm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(_draw_cx, SHADOW_LIFT, _draw_z - d * (0.5 - SHADOW_BACK))
	add_child(mi)
	_ground_shadow = mi

# ─────────────────────────────────────────────────────────────────────────────
# РАМКА ВЫДЕЛЕНИЯ ПО РИСУНКУ, А НЕ ПО КОРОБКЕ
#
# БЫЛО: маркер — квад Cursor_04.png, положенный ПЛАШМЯ на землю размером
# build_size.x × build_size.z. Коробка из конфига описывает пятно для коллизии
# и размещения, а постройка — БИЛБОРД, у которого никакой глубины нет вовсе.
# Замер (qa_bounds): у замка коробка 8×8 м, а нарисован он 8.6 м в ширину и
# 5.7 м в высоту. Положенный на землю квадрат 8.6×8.6 проецируется под 45° в
# ромб высотой 92 px: его ближний угол висел на 46 px НИЖЕ подошвы стены —
# 43% высоты здания пустой травы перед ним, — а дальний на столько же врезался
# внутрь замка. Это и читалось как «рамка улетает далеко от здания».
#
# СТАЛО: маркер — вертикальный квад В ТОЙ ЖЕ ПЛОСКОСТИ, что и спрайт здания, и
# ровно по непрозрачной части картинки (BillboardUtil.opaque_rect) плюс
# небольшой запас. Он обводит именно то, что видит игрок, при любой коробке в
# конфиге. Наклон камеры компенсируется тем же V_STRETCH, что и у самого
# здания, — рамка не может разъехаться со стеной.
#
# Запасной путь (постройка без спрайта, рисуется процедурно) остался прежним:
# там есть настоящий объём, и пятно на земле для него правильно.
# ─────────────────────────────────────────────────────────────────────────────

## Запас рамки вокруг рисунка, доля его размера
const MARKER_MARGIN := 0.06
## Насколько рамка вынесена к камере от плоскости спрайта. Материал и так не
## пишет глубину, но лишние полсантиметра снимают любой спор за z
const MARKER_Z_LIFT := 0.05

func _fit_marker_to_sprite(tex: Texture2D, sprite_quad: QuadMesh) -> void:
	if selection_ring == null or tex == null or sprite_quad == null:
		return
	var mq := selection_ring.mesh as QuadMesh
	if mq == null:
		return      # запасное кольцо-тор: обмерять нечего, оставляем как есть
	var r: Rect2 = _BBUtil.opaque_rect(tex)
	# Доли кадра → метры. По вертикали UV растёт ВНИЗ, поэтому низ рисунка — это
	# (1 - r.end.y), а верх — (1 - r.position.y)
	var w: float = sprite_quad.size.x * r.size.x
	var bottom: float = sprite_quad.size.y * (1.0 - r.end.y)
	var top: float    = sprite_quad.size.y * (1.0 - r.position.y)
	# Верх рамки по карнизу, а не по шпилю (marker_top_uv, ТЗ 24.09.2026, п. 4)
	var top_uv: float = _UCfgB.building_stat(building_id, "marker_top_uv", 0.0)
	var frame_top: float = top
	if top_uv > r.position.y and top_uv < r.end.y:
		frame_top = sprite_quad.size.y * (1.0 - top_uv)
	var mw: float = w * MARKER_MARGIN
	var mh: float = (frame_top - bottom) * MARKER_MARGIN
	mq.size = Vector2(w + mw * 2.0, (frame_top - bottom) + mh * 2.0)
	# Рисунок может стоять в кадре не по центру — держим рамку на нём
	var cx: float = sprite_quad.size.x * (r.position.x + r.size.x * 0.5 - 0.5)
	# Тот же множитель, что тянет само здание (BillboardUtil.V_STRETCH): узел
	# растягивается вокруг своего центра, поэтому и центр поднимается на него же
	selection_ring.scale = Vector3(1.0, _BBUtil.V_STRETCH, 1.0)
	selection_ring.position = Vector3(cx,
		((bottom - mh) + (frame_top + mh)) * 0.5 * _BBUtil.V_STRETCH, MARKER_Z_LIFT + _draw_z)
	selection_ring.rotation = Vector3.ZERO
	# ── РАМКА ПОВЕРХ КРОН (ТЗ 24.09.2026, п. 4) ─────────────────────────────
	# Глубину рамка и так не писала, но ТЕСТ глубины был включён: дерево перед
	# домом (его точка на земле ближе к камере) честно закрывало уголки. Рамка —
	# интерфейс, а не предмет мира: рисуется поверх всего, прозрачным проходом
	# и с высоким приоритетом
	var smat := mq.material as StandardMaterial3D
	if smat != null:
		smat.no_depth_test = true
		smat.render_priority = 100
	# Те же три числа нужны кольцу на земле (см. ring_center / ring_radius).
	# Считаются здесь и один раз: обмер текстуры не бесплатен, а меняться ему
	# не с чего — рисунок у постройки один на всю её жизнь
	_draw_half_w = w * 0.5
	_draw_cx     = cx
	_draw_base_y = bottom * _BBUtil.V_STRETCH
	_draw_top_y  = top * _BBUtil.V_STRETCH

# ═════════════════════════════════════════════════════════════════════════════
# ПО ЧЕМУ КЛИКАЕТ ИГРОК — ПО КАРТИНКЕ, А НЕ ПО КОРОБКЕ ИЗ КОНФИГА
#
# ЖАЛОБА ВЛАДЕЛЬЦА: «из-за смещения хитбоксов зданий мечники не доходят до
# дистанции удара, сбиваются в кучу и дёргаются».
#
# ЗАМЕР (стенд qa_pivot) объясняет всё. Постройка — ВЕРТИКАЛЬНЫЙ билборд, и
# рисуется он ВЫШЕ своей коробки в разы: у хижины гоблинов коробка 4×3.5×4, а
# нарисована она на 5.2 м вверх, да ещё домноженных на компенсацию наклона
# камеры (V_STRETCH ≈ 1.41), — то есть верхушка картинки стоит на 7.4 м, вдвое
# выше коробки. У замка та же история.
#
# Луч мыши идёт под 45°. Кликнув в ВЕРХНЮЮ половину картинки, игрок пускал луч
# НАД коробкой: тот пролетал мимо здания и втыкался в ЗЕМЛЮ перед ним, метрах в
# пяти. Приказ читался как «идти в точку», а не «атаковать здание»: отряд шёл
# в одну общую точку у стены, там сбивался в кучу и топтался, потому что все
# лезли на одно место. Ровно то, что видно на скриншоте.
#
# ЛЕЧИТСЯ ГЕОМЕТРИЕЙ, А НЕ ДОПУСКАМИ. Форма попадания подгоняется под ТУ ЖЕ
# непрозрачную часть рисунка, по которой уже строится рамка выделения
# (_fit_marker_to_sprite): что игрок видит — по тому и кликает.
#
# ПОЧЕМУ ПЛАСТИНА, А НЕ ВЫСОКАЯ КОРОБКА. Коробку пришлось бы тянуть и вверх, и
# в глубину; при камере в 45° луч, нацеленный в ЗЕМЛЮ ПЕРЕД зданием, проходил
# бы сквозь её нижнюю переднюю часть — и клик по пустой траве читался бы как
# клик по дому. Пластина стоит в плоскости самого спрайта, поэтому попадание в
# неё и попадание в рисунок — это одно и то же событие.
#
# КОЛЛИЗИЙ У ЗДАНИЯ БОЛЬШЕ НЕТ НИКАКИХ: у юнитов collision_mask = 0, размещение
# построек считается по build_size напрямую. Эта форма обслуживает РОВНО луч
# мыши (Constants.LAYER_BUILDINGS, см. SelectionManager._pick_at)
# ═════════════════════════════════════════════════════════════════════════════

## Толщина пластины попадания, метры. Не ноль: у бесконечно тонкой коробки луч
## под скользящим углом промахивается на численной погрешности
const PICK_SLAB_DEPTH := 0.5

func _fit_pick_to_sprite(tex: Texture2D, sprite_quad: QuadMesh) -> void:
	if _pick_shape == null or not is_instance_valid(_pick_shape):
		return
	var box := _pick_shape.shape as BoxShape3D
	if box == null or tex == null or sprite_quad == null:
		return
	var r: Rect2 = _BBUtil.opaque_rect(tex)
	# Доли кадра → метры. По вертикали UV растёт ВНИЗ (низ рисунка — 1 - r.end.y)
	var w: float = sprite_quad.size.x * r.size.x
	var bottom: float = sprite_quad.size.y * (1.0 - r.end.y)
	var top: float    = sprite_quad.size.y * (1.0 - r.position.y)
	var cx: float = sprite_quad.size.x * (r.position.x + r.size.x * 0.5 - 0.5)
	# ВЫСОТА БЕРЁТСЯ УЖЕ РАСТЯНУТОЙ. Компенсацию наклона камеры делает ШЕЙДЕР
	# (cyl_billboard, uniform v_stretch), и делает он это в МИРОВЫХ координатах,
	# от нижней кромки квада вверх. Значит нарисованное здание физически стоит
	# от bottom*V_STRETCH до top*V_STRETCH, и форма попадания обязана считаться
	# там же — иначе она снова окажется ниже картинки, только меньше
	var vs: float = _BBUtil.V_STRETCH
	box.size = Vector3(w, maxf((top - bottom) * vs, 0.2), PICK_SLAB_DEPTH)
	_pick_shape.position = Vector3(cx, (bottom + top) * 0.5 * vs, _draw_z)
	_pick_shape.rotation = Vector3.ZERO

# ═════════════════════════════════════════════════════════════════════════════
# ГДЕ У ПОСТРОЙКИ «ОСНОВАНИЕ РИСУНКА»
#
# Кольцо приказа и кольцо наведения лежат ПЛАШМЯ на земле (см.
# SelectionDecalRenderer.building_ring_scale), и обе их величины брались из
# коробки конфига. У хижины гоблинов это давало круг радиусом 2.35 м под
# рисунком шириной 3.28 м, то есть кольцо было в полтора раза шире дома и
# наполовину торчало перед ним — «кольцо рисуется под спрайтом здания».
#
# Обе величины теперь считаются ОДИН РАЗ, при загрузке рисунка, и берутся из
# него же: центр — середина непрозрачной части, радиус — её полуширина.
# Постройка без спрайта (процедурная коробка) отвечает по-старому: там есть
# настоящий объём, и коробка для него правильна
# ═════════════════════════════════════════════════════════════════════════════

## Сдвиг рисунка к камере (по +Z) от начала координат здания, метры
var _draw_z: float = 0.0

## ── «ОТКЛИК» ПОСТРОЙКИ НА ПОСАДКУ (ТЗ 14.10.2026, п. 4) ────────────────────
## Лучники выделены, ПКМ по башне/баракам/крепости — рисунок коротко и мягко
## светлеет (uniform `flash` шейдера постройки, BillboardUtil.building_shader),
## как тролль краснеет от удара. Твин на свойстве — без покадрового тика
var _sprite_mat: ShaderMaterial = null
var _accept_tween: Tween = null
const ACCEPT_FLASH_PEAK := 0.38
const ACCEPT_FLASH_SEC := 0.45
## Стендам: сколько раз здание моргнуло
var accept_flashes: int = 0

func flash_accept() -> void:
	accept_flashes += 1
	if _sprite_mat == null or not is_inside_tree():
		return
	if _accept_tween != null and _accept_tween.is_valid():
		_accept_tween.kill()
	_accept_tween = create_tween()
	_accept_tween.tween_method(_set_accept_flash, 0.0, ACCEPT_FLASH_PEAK, ACCEPT_FLASH_SEC * 0.3)
	_accept_tween.tween_method(_set_accept_flash, ACCEPT_FLASH_PEAK, 0.0, ACCEPT_FLASH_SEC * 0.7)

func _set_accept_flash(v: float) -> void:
	if _sprite_mat != null:
		_sprite_mat.set_shader_parameter("flash", v)

## ── ПОДСВЕТКА ПОД КУРСОРОМ (ТЗ 31.10.2026, овцеферма) ──────────────────────
## Тот же uniform `flash`, что у моргания, но ровно и слабее; идущее моргание
## не перебивается. Стендам — hover_glow
const HOVER_GLOW := 0.14
var hover_glow: bool = false

func set_hover_glow(on: bool) -> void:
	if hover_glow == on:
		return
	hover_glow = on
	if _accept_tween != null and _accept_tween.is_valid():
		return
	_set_accept_flash(HOVER_GLOW if on else 0.0)

## Сила моргания сейчас (стендам)
func accept_flash_level() -> float:
	if _sprite_mat == null:
		return 0.0
	var v: Variant = _sprite_mat.get_shader_parameter("flash")
	return float(v) if v != null else 0.0
## Доля НАРИСОВАННОЙ ширины, на которую рисунок съезжает к камере. Подобрано
## оконным снимком qa_tz1012/Shot: основание башни, крепости, бараков,
## стрелковой и домов встаёт в середину кольца павших/окружения
const SPRITE_FRONT_FRAC := {
	"castle": 0.30, "tower": 0.30, "barracks": 0.30, "archery": 0.30,
	"house": 0.30, "house2": 0.30, "house3": 0.30,
	"market": 0.30, "storehouse": 0.30,
	"stable": 0.30, "siege_workshop": 0.30,
	"goblin_forge": 0.30,   # кузница гоблинов (ТЗ 28.10.2026) — как у прочих зданий
}
## Включатель (стенды, A/B на глаз)
static var sprite_front_on: bool = true

func sprite_front_shift(tex: Texture2D, quad: QuadMesh) -> float:
	return front_shift_for(String(building_id), tex, quad)

## То же для фантома размещения и стройки: рисунок обязан встать туда же
static func front_shift_for(id: String, tex: Texture2D, quad: QuadMesh) -> float:
	if not sprite_front_on or tex == null or quad == null:
		return 0.0
	var k: Variant = SPRITE_FRONT_FRAC.get(id)
	if k == null:
		return 0.0
	var r: Rect2 = _BBUtil.opaque_rect(tex)
	return float(k) * quad.size.x * r.size.x

## Точка рисунка на земле (середина основания) — для того, что живёт НА
## картинке (стрелки на крыше, глубина крыши)
func draw_anchor() -> Vector3:
	return global_position + Vector3(_draw_cx, 0.0, _draw_z)

## Полуширина НАРИСОВАННОЙ постройки, метры. −1 — рисунка нет, спрашивать нечего
var _draw_half_w: float = -1.0
## Сдвиг середины рисунка от начала координат по X, метры
var _draw_cx: float = 0.0
## Высота нарисованного основания над грунтом, метры (уже с V_STRETCH)
var _draw_base_y: float = 0.0
## Высота верхней кромки рисунка над грунтом, метры (уже с V_STRETCH)
var _draw_top_y: float = 0.0

## ── ТОЧКА ПРИЦЕЛА СТРЕЛКА ПО ПОСТРОЙКЕ — СЕРЕДИНА РИСУНКА (ТЗ 18.09.2026, п. 3)
## Прежде стрелок брал по любому зданию 0.8 м — у башни в 7.5 м это подножие,
## и залп ложился в траву перед ней, а не в тело. Пень тролля переопределяет
## своим числом (TrollLair.aim_height). Постройка без рисунка — прежние 0.8
func aim_height() -> float:
	if _draw_half_w < 0.0:
		return 0.8
	return (_draw_base_y + _draw_top_y) * 0.5

## ── ПОПАЛА ЛИ СТРЕЛА, ДОЛЕТЕВШАЯ В ТОЧКУ p (ТЗ 21.10.2026, письмо 4) ──────
## Прежде попадание мерилось ОБЪЁМНЫМ расстоянием от точки прилёта до
## основания (global_position) с допуском 6 м. Стрелок же целится в середину
## РИСУНКА (aim_height), и у высокой постройки эта точка сама лежит выше
## допуска: главная хата орды (рисунок ×2) не теряла ни очка — стрелы
## «втыкались в крышу» без урона. Теперь — по плану (XZ) в круге не меньше
## прежних 6 м и не меньше трёх четвертей большей стороны основания
const ARROW_HIT_MIN_R := 6.0

func arrow_hits(p: Vector3) -> bool:
	var r: float = maxf(ARROW_HIT_MIN_R, maxf(build_size.x, build_size.z) * 0.75)
	var dx: float = p.x - global_position.x
	var dz: float = p.z - global_position.z
	return dx * dx + dz * dz <= r * r

## Куда класть кольцо на земле: середина основания рисунка
func ring_center() -> Vector3:
	if _draw_half_w < 0.0:
		return global_position
	return global_position + Vector3(_draw_cx, _draw_base_y, 0.0)

## ── ОВАЛ ОСАДЫ (ТЗ 19.12.2026, ручка bld_ring_oval) ────────────────────────
## Рукопашные обступали постройку КРУГОМ радиуса «полширины рисунка»: на
## экране (камера 45°) это широкое кольцо, далеко отстоящее от рисунка сверху
## и снизу (скриншот владельца: павшие лежат в полутора корпусах от руин).
## Теперь «стена» для рукопашного — овал по рисунку: по X — полширина рисунка;
## к зрителю — до низа рисунка на земле (wall_front_z: ближе бойца закрыл бы
## сам рисунок); вглубь — OVAL_BACK полуширины. Возвращает расстояние от центра
## постройки до овала в направлении (dx, dz). Стрелки, башни и туман меряют
## кругом, как прежде; при непроходимых фундаментах (building_obstacles) и у
## постройки без рисунка овала нет — круг
const OVAL_BACK := 0.65
const OVAL_FRONT_MIN := 0.25
func oval_pad(dx: float, dz: float) -> float:
	var a: float = ring_radius()
	var l: float = sqrt(dx * dx + dz * dz)
	if l < 1e-4 or a <= 0.01 or _draw_half_w < 0.0 or _OptB.building_obstacles:
		return a
	dx /= l
	dz /= l
	var zf: float = clampf(wall_front_z(), a * OVAL_FRONT_MIN, a)
	var zb: float = a * OVAL_BACK
	var b: float = (zf + zb) * 0.5
	var cz: float = (zf - zb) * 0.5         # центр овала — в (0, cz)
	var qa: float = dx * dx / (a * a) + dz * dz / (b * b)
	var qb: float = -2.0 * dz * cz / (b * b)
	var qc: float = cz * cz / (b * b) - 1.0
	return (-qb + sqrt(maxf(qb * qb - 4.0 * qa * qc, 0.0))) / (2.0 * qa)

## Радиус кольца на земле, метры
func ring_radius() -> float:
	if _draw_half_w < 0.0:
		return maxf(build_size.x, build_size.z) * 0.5
	return _draw_half_w

# ─────────────────────────────────────────────────────────────────────────────
# РЕМОНТ ГОТОВОГО ЗДАНИЯ РАБОЧИМИ (ТЗ 19.09.2026, п. 5)
# ПКМ рабочим по своему повреждённому зданию → Worker.command_build(здание):
# тот же УТИНЫЙ КОНТРАКТ, что у стройплощадки и рудника (work_position /
# add_builder / remove_builder), — у рабочего ни нового состояния, ни второй
# машинерии подхода: он идёт к стене, встаёт (BUILDING, лента молотка) и
# считается ремонтником, пока запас не полон. Темп — доля запаса в секунду на
# рабочего (REPAIR_RATE); полный запас снимает артель, и рабочий видит
# repair_done() как «достроено». Наследники со СВОИМ контрактом
# (ConstructionSite, Mine) переопределяют эти методы и ремонтом не являются
# ─────────────────────────────────────────────────────────────────────────────
const REPAIR_RATE := 0.06
const REPAIR_WORK_PAD := 0.25
const REPAIR_FRONT_EDGE := 0.6
var _repairers: Array = []

func needs_repair() -> bool:
	return not _dead and current_health < max_health - 0.01

func repair_done() -> bool:
	return _dead or current_health >= max_health - 0.01

## Расстояние от центра до стены по направлению dir (коробка размещения)
func edge_distance(dir: Vector3) -> float:
	var hx: float = build_size.x * 0.5
	var hz: float = build_size.z * 0.5
	var ax: float = absf(dir.x)
	var az: float = absf(dir.z)
	if ax < 1e-4 and az < 1e-4:
		return maxf(hx, hz)
	var tx: float = hx / ax if ax > 1e-4 else 1e9
	var tz: float = hz / az if az > 1e-4 else 1e9
	return minf(tx, tz)

## Точка стояния ремонтника: ближайшая к нему точка стены — спереди отрезок
## нарисованного основания, сзади и сбоку периметр коробки (как у стройки)
func work_position(from: Vector3) -> Vector3:
	var o := from - global_position
	o.y = 0.0
	if o.length() < 0.01:
		o = Vector3.FORWARD
	var hx: float = build_size.x * 0.5
	if _draw_half_w >= 0.0:
		hx = minf(hx, _draw_half_w)
		# Вплотную к передней грани фундамента (ТЗ 26.11.2026, build_stand_close):
		# сортировка рисунка теперь у его подошвы, ремонтник перед ней виден
		if _OptB.build_stand_close:
			var fz: float = wall_front_z()
			if o.z > fz:
				return global_position + Vector3(clampf(o.x, -hx, hx), 0.0, fz + STAND_FRONT_GAP)
		elif o.z > 0.0:
			var cx: float = clampf(o.x, -hx, hx)
			# Перед основанием СДВИНУТОГО рисунка (ТЗ 14.10): иначе ремонтник
			# стоит за картинкой и его не видно
			return global_position + Vector3(cx, 0.0, maxf(REPAIR_FRONT_EDGE, _draw_z) + REPAIR_WORK_PAD)
	var dir: Vector3 = o.normalized()
	return global_position + dir * (edge_distance(dir) + REPAIR_WORK_PAD)

## ── АРТЕЛЬ ВСТАЁТ РЯДАМИ, А НЕ КУЧЕЙ (ТЗ 19.12.2026, ручка build_slots) ─────
## work_position даёт БЛИЖАЙШУЮ к рабочему точку стены: артель, пришедшая с
## одной стороны, получала одну и ту же точку (угол основания) и сбивалась в
## ком — расталкивание разводит тела, но места у всех совпадают. Теперь у
## каждого своё место: ряд вдоль передней грани с шагом WORK_SLOT_STEP, не
## влезли — второй ряд за первым вразбежку. Место закрепляется за рабочим
## (ближайшее свободное в самом ближнем к стене ряду) и освобождается, когда
## он сменил цель или погиб
const WORK_SLOT_STEP := 0.62
const WORK_ROW_STEP := 0.58
var _work_slots: Dictionary = {}    # id рабочего → номер места
var _work_slot_who: Dictionary = {} # номер места → рабочий (сырая ссылка)

func _work_row_cols() -> int:
	var hx: float = build_size.x * 0.5
	if _draw_half_w >= 0.0:
		hx = minf(hx, _draw_half_w)
	# Ряд на место шире основания с каждого края: артель охватывает стройку
	return maxi(int(floor(2.0 * hx / WORK_SLOT_STEP)) + 3, 5)

## Мировая точка места idx
func work_slot_point(idx: int) -> Vector3:
	var cols: int = _work_row_cols()
	var row: int = idx / cols
	var col: int = idx % cols
	var x: float = (float(col) - float(cols - 1) * 0.5) * WORK_SLOT_STEP
	if row % 2 == 1:
		x += WORK_SLOT_STEP * 0.5
	var fz: float = wall_front_z() + STAND_FRONT_GAP
	return global_position + Vector3(_draw_cx + x, 0.0, fz + float(row) * WORK_ROW_STEP)

## Место рабочего w у этой постройки (стройка, ремонт)
func work_slot(w: Node3D) -> Vector3:
	if not _OptB.build_slots or w == null:
		return work_position(w.global_position if w != null else global_position)
	var id: int = w.get_instance_id()
	var have: Variant = _work_slots.get(id)
	if have != null:
		return work_slot_point(int(have))
	# Места ушедших и павших освобождаются
	for k in _work_slot_who.keys():
		var o = _work_slot_who[k]
		if o == null or not is_instance_valid(o):
			_work_slot_who.erase(k)
		elif (o as Node).get("build_target") != self or bool((o as Node).call("is_dead")):
			_work_slot_who.erase(k)
	_work_slots.clear()
	for k2 in _work_slot_who:
		_work_slots[(_work_slot_who[k2] as Node).get_instance_id()] = int(k2)
	var cols: int = _work_row_cols()
	var from: Vector3 = w.global_position
	var best: int = -1
	for row in range(8):
		var best_d: float = INF
		for col in range(cols):
			var i: int = row * cols + col
			if _work_slot_who.has(i):
				continue
			var d: float = work_slot_point(i).distance_squared_to(from)
			if d < best_d:
				best_d = d
				best = i
		if best >= 0:
			break
	if best < 0:
		return work_position(from)
	_work_slots[id] = best
	_work_slot_who[best] = w
	return work_slot_point(best)

func add_builder(w: Node) -> void:
	if w == null or not is_instance_valid(w) or _dead:
		return
	if _repairers.has(w):
		return
	_repairers.append(w)
	set_process(true)

func remove_builder(w: Node) -> void:
	_repairers.erase(w)

func builder_count() -> int:
	return _repairers.size()

## Такт ремонта: только пока есть ремонтники и запас не полон
func _tick_repair(delta: float) -> void:
	if _repairers.is_empty():
		return
	if _dead or current_health >= max_health - 0.01:
		_repairers.clear()
		return
	var n := 0
	for i in range(_repairers.size() - 1, -1, -1):
		var w = _repairers[i]
		if w == null or not is_instance_valid(w) or (w as Unit).is_dead():
			_repairers.remove_at(i)
			continue
		n += 1
	if n == 0:
		return
	current_health = minf(current_health + max_health * REPAIR_RATE * float(n) * delta, max_health)
	_update_hp_bar()
	if current_health >= max_health - 0.01:
		current_health = max_health
		_repairers.clear()

func set_selected(value: bool) -> void:
	if selection_ring:
		selection_ring.visible = value
	# Флажок точки сбора показываем только у выделенного здания: иначе карта
	# зарастает флажками всех бараков сразу
	_rally_visible = value
	_refresh_rally_marker()
	_refresh_zone_marker()

var _dead := false

## Когда по постройке били в последний раз (Unit.game_ms). Событие, а не
## сигнал: охрана крепости ИИ (scripts/ai/HomeGuard.gd) спрашивает его раз в
## такт — «замок под ударом?» — и заводить ради этого подписку незачем
var last_hit_ms: int = -1000000

func take_damage(amount: float, attacker: Node = null) -> void:
	if _dead:
		return
	if GameManager.net_puppet and not GameManager.net_applying:
		return
	# Союзник по лобби постройку не ранит (ручка lobby_alliances)
	if Constants.alliances_on and attacker != null and is_instance_valid(attacker):
		var _aaf: Variant = attacker.get("faction")
		if _aaf != null and int(_aaf) != faction and Constants.allied(faction, int(_aaf)):
			GameManager.ally_dmg_blocked += 1
			return
	# Орда не сносит крепость ИИ (GameManager.goblin_may_raze): брызги, снаряд
	# и дубина доходят сюда мимо приказа — страховка на самом уроне
	if attacker != null and is_instance_valid(attacker) and attacker is Unit \
			and (attacker as Unit).faction == Constants.FACTION_GOBLIN \
			and not GameManager.goblin_may_raze(self):
		return
	last_hit_ms = Unit.game_ms()
	current_health -= amount
	_update_hp_bar()
	if current_health <= 0.0:
		# Снесённая постройка тоже идёт в счёт опыта отряда-разрушителя
		GameManager.credit_kill(attacker, self)
		_die()

# ─────────────────────────────────────────────────────────────────────────────
# ПОЛОСКА ЗДОРОВЬЯ НАД ПОСТРОЙКОЙ
# ── НАД РИСУНКОМ, А НЕ НАД КОРОБКОЙ (ТЗ 03.11.2026, п. 2) ────────────────────
# Полоска висела на build_size.y + запас, то есть над КОРОБКОЙ из конфига, а
# рисунок вытянут шейдером на V_STRETCH и сдвинут к камере на _draw_z: на
# экране она ложилась ПОПЕРЁК КРЫШИ (скриншот владельца — красная черта по
# скату). Теперь точка — верхняя кромка НАРИСОВАННОГО спрайта (_draw_top_y,
# уже с растяжением) в плоскости рисунка (_draw_cx, _draw_z) плюс зазор.
# Вид — рамка BigBar_Base с заливкой BigBar_Fill из menu ui (hp_bar_tex);
# квад единичный, размер — масштаб узла, доля — uniform frac своего материала.
# Без ассетов — прежняя гладкая полоска.
# Создаётся ЛЕНИВО: при первом уроне либо когда стенд поднял hp_bars_forced.
# ─────────────────────────────────────────────────────────────────────────────
const HP_BAR_WIDTH     := 2.4
## Толщина КРАСНОЙ ЗАЛИВКИ; рамка добавляется сверху (UIAssets.bar_fill_share)
const HP_BAR_THICKNESS := 0.16
## Зазор над верхней кромкой рисунка (вертикальные метры мира)
const HP_BAR_CLEARANCE := 0.45
## Ширина полоски — доля нарисованной ширины постройки в этих пределах
const HP_BAR_W_SHARE := 0.55
const HP_BAR_W_MAX   := 4.2

const _UIA := preload("res://scripts/UIAssets.gd")

var _hp_bar_root: Node3D         = null
var _hp_bar_fill: MeshInstance3D = null
var _hp_bar_mat: ShaderMaterial  = null
var _hp_bar_w: float = HP_BAR_WIDTH

## Пересобрать под текущее состояние тумблера Alt (зовёт GameManager)
func refresh_hp_bar() -> void:
	if _dead:
		return
	_update_hp_bar()

## Точка полоски в локальных координатах постройки: над рисунком
func hp_bar_local_pos() -> Vector3:
	var top: float = _draw_top_y if _draw_half_w >= 0.0 else build_size.y
	return Vector3(_draw_cx, top + HP_BAR_CLEARANCE, _draw_z)

func _update_hp_bar() -> void:
	var frac: float = 0.0
	if max_health > 0.0:
		frac = clampf(current_health / max_health, 0.0, 1.0)
	# ── ПОЛОСКА ПОСТРОЙКИ ЖИВЁТ ОТ УРОНА (ТЗ 14.10.2026, п. 5) ─────────────
	# Появляется с первой раной и висит, пока запас не полон (ремонт рабочими
	# доводит до 100 % — полоска гаснет). Клавиша Alt больше ни при чём;
	# флаг hp_bars_forced оставлен стендам — он показывает и целые постройки
	var show: bool = GameManager.hp_bars_forced or frac < 0.999
	if _hp_bar_fill == null:
		if not show:
			return
		_build_hp_bar()
		if _hp_bar_fill == null:
			return
	if _hp_bar_root:
		_hp_bar_root.visible = show
		# Рисунок мог смениться (стройка → постройка): точка — заново
		_hp_bar_root.position = hp_bar_local_pos()
	if _hp_bar_mat != null:
		_hp_bar_mat.set_shader_parameter("frac", frac)
		return
	var q := _hp_bar_fill.mesh as QuadMesh
	if q == null:
		return
	var w: float = maxf(_hp_bar_w * frac, 0.001)
	q.size = Vector2(w, HP_BAR_THICKNESS)
	q.center_offset = Vector3(-(_hp_bar_w - w) * 0.5, 0.0, 0.0)

func _build_hp_bar() -> void:
	_hp_bar_root = Node3D.new()
	_hp_bar_root.name = "HPBar"
	_hp_bar_root.position = hp_bar_local_pos()
	add_child(_hp_bar_root)
	_hp_bar_w = HP_BAR_WIDTH
	if _draw_half_w > 0.0:
		_hp_bar_w = clampf(_draw_half_w * 2.0 * HP_BAR_W_SHARE, HP_BAR_WIDTH, HP_BAR_W_MAX)

	_hp_bar_fill = MeshInstance3D.new()
	_hp_bar_fill.name = "HPFill"
	var fill_q := QuadMesh.new()
	_hp_bar_mat = _UIA.styled_bar_material(false, 4)
	if _hp_bar_mat != null:
		# Свой материал на постройку: доля — uniform. Квад единичный, размер —
		# масштаб узла (шейдер режет рамку по метрам из масштаба)
		fill_q.size = Vector2(1.0, 1.0)
		fill_q.material = _hp_bar_mat
		var h: float = HP_BAR_THICKNESS / _UIA.bar_fill_share("BigBar_Base", "BigBar_Fill")
		_hp_bar_fill.scale = Vector3(_hp_bar_w, h, 1.0)
	else:
		fill_q.size = Vector2(_hp_bar_w, HP_BAR_THICKNESS)
		# Материал общий на весь мир (см. UnitVisuals) — на пачке построек это
		# один и тот же ресурс, а не копия на каждую стену
		fill_q.material = _Vis.hp_bar_material()
	_hp_bar_fill.mesh = fill_q
	_hp_bar_root.add_child(_hp_bar_fill)

func is_dead() -> bool:
	return _dead

## Цель удара исчерпана (ТЗ 13.11.2026): снесена — или, у рудника, сломана
## (Mine переопределяет). Сломанный рудник жив как узел, по нему бить нечего
func target_gone() -> bool:
	return _dead

## Обзор постройки в тумане (читает FogOfWar._collect_building_sources).
## Башня отвечает своим числом (TOWER_VISION), остальные — общим
func vision_radius() -> float:
	return _UCfgB.BUILDING_VISION

## Доля общей картинки пепелища (см. spawn_ruin): у башни рисунок узкий, и
## «домовые» руины в полный размер лежали бы шире самой башни
func ruin_scale() -> float:
	return _UCfgB.building_stat(building_id, "ruin_scale", 1.0)

## Своя картинка руины ("" — общая по расе) и «руину может отстроить любая
## сторона, и достаётся она отстроившему» (золотой рудник) — переопределяют
## наследники; читает spawn_ruin / GameManager.rebuild_ruin
func ruin_sprite_override() -> String:
	return ""

## Подкраска руины (спринт 20): пень тролля оставляет СВОЙ спрайт, только
## затенённый — «дерево заглохло». У прочих построек своя картинка руины
func ruin_tint() -> Color:
	return Color.WHITE

func ruin_any_faction() -> bool:
	return false

# Жёсткий лимит на один заказ. Берётся из конфига (SQUAD_SIZE_HARD_CAP):
# размер отряда крутится в SQUAD_SIZE_*, а это только предохранитель
const MAX_SQUAD_SIZE := _UCfgB.SQUAD_SIZE_HARD_CAP

## ЗАКАЗ НАЙМА ПО КОНФИГУ (unit_stats_config.TRAINING[building_id][unit_id]).
## Цена, время и размер отряда лежат в одном месте, а не разбросаны по
## train_* методам — HUD показывает в карточке ровно те же числа.
## front — заказ встаёт В ГОЛОВУ очереди (ИИ восстанавливает рабочих после
## потерь, ТЗ 14.10.2026): текущий заказ отодвигается, его прогресс лежит в
## его же записи и не теряется
func train_from_config(unit_id: String, front: bool = false) -> bool:
	var c: Dictionary = _UCfgB.train_cfg(building_id, unit_id)
	if c.is_empty():
		return false
	var old_size := squad_size
	var old_cols := squad_cols
	squad_size = int(c.get("squad", 1))
	squad_cols = int(c.get("cols", 4))
	# ── УДЕШЕВЛЕНИЕ НАЙМА РАБОЧИХ (ТЗ 23.09.2026, вкладка «Экономика») ────
	# Скидка снимается ЗДЕСЬ, а не в самой TRAINING: цена едет вместе с
	# заказом (см. queue_unit), и отмена по ПКМ обязана вернуть ровно ту
	# сумму, что была списана, — пересчитай её задним числом после новой
	# ступени исследования, и возврат разошёлся бы с платежом
	# Надбавка ветки темпа найма и база ×TRAIN_BASE_SLOW (ТЗ 04.11.2026) —
	# в GameManager.train_cost_for / train_time_mult, их же читает карточка HUD
	var ok := queue_unit(unit_id,
		GameManager.train_cost_for(faction, building_id, unit_id),
		float(c.get("time", 10.0)) * GameManager.train_time_mult(faction, building_id, unit_id))
	if ok and front and production_queue.size() > 1:
		var order: Dictionary = production_queue.pop_back()
		production_queue.push_front(order)
	squad_size = old_size
	squad_cols = old_cols
	return ok

## ОТМЕНА ЗАКАЗА (ПКМ по иконке найма). Снимается ПОСЛЕДНИЙ заказ этого типа,
## а деньги за него возвращаются полностью. Активный (нулевой) заказ отменяется
## тоже — прогресс по нему просто пропадает.
## Возвращает true, если что-то отменили.
func cancel_order(unit_name: String) -> bool:
	# Сетевой клиент: очередь ведёт хост (perf_config.net_cmds)
	if GameManager.net_cmd("cancel", {"b": self, "name": unit_name}):
		return true
	for i in range(production_queue.size() - 1, -1, -1):
		var order: Dictionary = production_queue[i]
		if String(order.get("name", "")) != unit_name:
			continue
		return cancel_order_at(i)
	return false

## ОТМЕНА ЗАКАЗА ПО МЕСТУ В ОЧЕРЕДИ (ПКМ по конкретной иконке визуальной
## очереди — HUD._order_slot). В отличие от cancel_order(), снимает РОВНО ТУ
## заявку, по которой кликнули, даже если рядом стоят заявки того же типа.
func cancel_order_at(index: int) -> bool:
	if GameManager.net_cmd("cancel_at", {"b": self, "i": index}):
		return true
	if index < 0 or index >= production_queue.size():
		return false
	var order: Dictionary = production_queue[index]
	# Улучшение в общей очереди (bld_queue_unified): начатое отменяет своя
	# машина (она же вернёт цену), ждущее — возврат цены из записи
	if order.has("upg") and bool(order.get("started", false)):
		production_queue.remove_at(index)
		_production_timer = 0.0
		_bq_cancel_native(order)
		bq_changed.emit()
		return true
	var refund: Dictionary = order.get("cost", {})
	for key in refund:
		ResourceManager.add_resource(faction, int(key), float(refund[key]))
	production_queue.remove_at(index)
	if index == 0:
		_production_timer = 0.0     # отменили тот, что уже строился
	if order.has("upg"):
		bq_changed.emit()
	return true

## ═══════════════════════════════════════════════════════════════════════════
## ЕДИНАЯ ОЧЕРЕДЬ ЗДАНИЯ (ТЗ 17.12.2026, блок 4 п. 2, ручка bld_queue_unified)
## ═══════════════════════════════════════════════════════════════════════════
## Было: найм шёл своей очередью, а улучшения — каждое своими часами
## (оборона Castle.def_*, хозяйство/темп найма GameManager.eco_*, ранг рыцарей
## keep_vet_*) — параллельно найму и друг другу. Стало (у людских сторон):
## улучшение встаёт В ТУ ЖЕ production_queue записью с ключом "upg" и ждёт
## своей очереди. Цена списывается при заказе и едет в записи (отмена ждущего
## возвращает её). Дошла очередь — запись запускает ПРЕЖНЮЮ машину улучшения
## уже оплаченной ("started"), и очередь стоит, пока та не закончит: радары
## кнопок, значок работ, сейв работ и сеть читают прежние поля без изменений.
## ИИ (Constants.is_ai_side) — по-старому: его улучшения идут параллельно найму
signal bq_changed

func bq_on() -> bool:
	return _OptB.bld_queue_unified and Constants.is_human_side(faction) \
		and not Constants.is_ai_side(faction) and not GameManager.net_puppet

## Есть ли в очереди хоть одно улучшение (хозяин общей очереди складов)
func bq_has_upg() -> bool:
	for o in production_queue:
		if (o as Dictionary).has("upg"):
			return true
	return false

## Место улучшения в очереди ЭТОГО здания (−1 — нет)
func bq_find(kind: String, key: String = "") -> int:
	for i in range(production_queue.size()):
		var o: Dictionary = production_queue[i]
		if o.has("upg") and String(o["upg"]) == kind and String(o.get("key", "")) == key:
			return i
	return -1

## Улучшение заказано и ещё ждёт своей очереди (кнопка — «в очереди»)
func bq_waiting(kind: String, key: String = "") -> bool:
	var i: int = bq_find(kind, key)
	return i >= 0 and not bool((production_queue[i] as Dictionary).get("started", false))

## Заказать улучшение: kind — "def" (оборона), "eco" (ветка ECO_UPGRADES key),
## "keep_vet" (ранг рыцарей). false — предел, уже заказано, не по карману
func bq_add(kind: String, key: String = "") -> bool:
	if is_dead() or is_in_group("construction_sites"):
		return false
	if not _bq_can(kind, key):
		return false
	if GameManager.bq_locate(faction, kind, key, self if kind == "def" else null).size() > 0:
		return false
	var cost: Dictionary = _bq_cost(kind, key)
	if not ResourceManager.spend(faction, cost):
		return false
	var nm: String = "@" + kind + ("" if key == "" else ":" + key)
	production_queue.append({"name": nm, "upg": kind, "key": key,
		"time": maxf(_bq_time(kind, key), 0.01), "cost": cost.duplicate(), "started": false})
	set_process(true)
	# Очередь пуста — работы начинаются сразу (как было до общей очереди)
	if production_queue.size() == 1:
		_bq_head_tick()
	bq_changed.emit()
	return true

## Можно ли заказать (предел/занято своей машиной); цена и время — отдельно
func _bq_can(kind: String, key: String) -> bool:
	if kind == "eco":
		return not GameManager.eco_next(faction, key).is_empty() and not GameManager.eco_busy(faction, key)
	if kind == "keep_vet":
		return GameManager.keep_vet_next(faction) != 0 and not GameManager.keep_vet_researching(faction)
	return false

func _bq_cost(kind: String, key: String) -> Dictionary:
	if kind == "eco":
		return GameManager.eco_cost(faction, key)
	if kind == "keep_vet":
		return GameManager.keep_vet_cost(faction)
	return {}

func _bq_time(kind: String, key: String) -> float:
	if kind == "eco":
		return float(GameManager.eco_next(faction, key).get("time", GameManager.ECO_UPG_TIME))
	if kind == "keep_vet":
		return GameManager.keep_vet_time(faction)
	return 0.0

## Запуск оплаченного улучшения своей машиной: 1 — пошло, 0 — нечего
## запускать (предел: цену вернуть), 2 — машина занята чужим заказом, ждать
func _bq_start_native(order: Dictionary) -> int:
	var kind: String = String(order["upg"])
	var key: String = String(order.get("key", ""))
	if kind == "eco":
		if GameManager.eco_busy(faction, key):
			return 2
		if not GameManager.eco_start_paid(faction, key):
			return 0
		GameManager.eco_note_site(faction, key, self)
		return 1
	if kind == "keep_vet":
		if GameManager.keep_vet_researching(faction):
			return 2
		return 1 if GameManager.keep_vet_start_paid(faction) else 0
	return 0

func _bq_native_busy(order: Dictionary) -> bool:
	var kind: String = String(order["upg"])
	if kind == "eco":
		return GameManager.eco_busy(faction, String(order.get("key", "")))
	if kind == "keep_vet":
		return GameManager.keep_vet_researching(faction)
	return false

func _bq_native_progress(order: Dictionary) -> float:
	var kind: String = String(order["upg"])
	if kind == "eco":
		return GameManager.eco_progress(faction, String(order.get("key", "")))
	if kind == "keep_vet":
		return GameManager.keep_vet_progress(faction)
	return 0.0

## Отмена начатого: запись из очереди уже снята, цену возвращает сама машина
func _bq_cancel_native(order: Dictionary) -> void:
	var kind: String = String(order["upg"])
	if kind == "eco":
		GameManager.eco_cancel(faction, String(order.get("key", "")))
	elif kind == "keep_vet":
		GameManager.keep_vet_cancel(faction)

## Головная запись — улучшение: запустить / дождаться / снять готовое.
## true — голова занята улучшением (найм в этом такте не идёт)
func _bq_head_tick() -> bool:
	if production_queue.is_empty():
		return false
	var o: Dictionary = production_queue[0]
	if not o.has("upg"):
		return false
	# Сетевой клиент: очередь ведёт хост (состав и шкала приходят снимком)
	if GameManager.net_puppet:
		return true
	if not bool(o.get("started", false)):
		var r: int = _bq_start_native(o)
		if r == 1:
			o["started"] = true
			_production_timer = 0.0
			bq_changed.emit()
		elif r == 0:
			var refund: Dictionary = o.get("cost", {})
			for k in refund:
				ResourceManager.add_resource(faction, int(k), float(refund[k]))
			production_queue.pop_front()
			_production_timer = 0.0
			bq_changed.emit()
		return true
	if _bq_native_busy(o):
		# Шкала ячейки очереди читает _production_timer / time
		_production_timer = _bq_native_progress(o) * float(o.get("time", 1.0))
		return true
	production_queue.pop_front()
	_production_timer = 0.0
	bq_changed.emit()
	# Следующий заказ — тоже улучшение: запустить в этом же такте
	if not production_queue.is_empty() and (production_queue[0] as Dictionary).has("upg"):
		_bq_head_tick()
	return true

## Сколько заказов этого типа сейчас в очереди (для цифры на иконке)
func queued_count(unit_name: String) -> int:
	var n := 0
	for order in production_queue:
		if String((order as Dictionary).get("name", "")) == unit_name:
			n += 1
	return n

## Есть ли ЗАКАЗ, который уже отсчитал своё время, но ещё выходит из ворот.
##
## Между «производство закончилось» и «отряд стоит на карте» лежит выход
## шеренгами (см. ROW_RELEASE_SEC): у отряда в 50 человек это почти две
## секунды, и всё это время очередь производства уже ПУСТА. Кто считает свои
## силы по очереди — а так делает ИИ, решая, не заказать ли ещё отряд, —
## в этом окне видит заказ пропавшим и оформляет дубль. Замер qa_ai (раздел 4):
## шесть отрядов копейщиков при лимите в три.
func spawning_count(unit_name: String) -> int:
	var n := 0
	for job in _pending_spawns:
		if String((job as Dictionary).get("name", "")) == unit_name:
			n += 1
	return n

## ── ОКНО ВЫХОДА ДЛЯ ЛИМИТА НАСЕЛЕНИЯ (ТЗ 10.12.2026, п. 4: «20 / 19») ─────
## Заказ снят из очереди, отряд заведён в реестре, но бойцы выходят шеренгами
## следующими кадрами (а при двух заказах подряд — за выходом прошлого отряда).
## Всё это окно ворота найма (GameManager.pop_squads_with_orders) не видели
## отряда ни в очереди, ни среди живых — и пропускали лишний заказ.
## Ответ: сколько ОТРЯДОВ (не рабочих) выходит, а живых бойцов у них ещё нет
func spawning_squads_unborn() -> int:
	if _pending_spawns.is_empty():
		return 0
	var n := 0
	var last_sid: int = -1
	for job in _pending_spawns:
		var j: Dictionary = job
		var sid: int = int(j.get("squad", 0))
		if sid == last_sid or sid <= 0 or String(j.get("name", "")) == "worker":
			continue
		last_sid = sid
		var sq: Variant = GameManager.squads.get(sid)
		var born: bool = false
		if sq != null:
			for m in ((sq as Dictionary)["members"] as Array):
				if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
					born = true
					break
		if not born:
			n += 1
	return n

## Бойцов (не рабочих), ещё не вышедших из ворот: место в лимите голов они
## уже заняли (заказ оплачен), но среди живых их пока нет
func spawning_heads() -> int:
	var n := 0
	for job in _pending_spawns:
		if String((job as Dictionary).get("name", "")) != "worker":
			n += 1
	return n

## Заказ этого типа ещё «в работе»: либо в очереди, либо выходит из ворот
func in_progress_count(unit_name: String) -> int:
	# Выходящий отряд — это ОДИН заказ, сколько бы бойцов в нём ни осталось
	return queued_count(unit_name) + (1 if spawning_count(unit_name) > 0 else 0)

## ВСЕГО заказов «в работе» у здания — очередь плюс тот, что сейчас выходит.
## Именно это, а не длину очереди, должен спрашивать тот, кто решает,
## не пора ли заказать ещё
func orders_in_progress() -> int:
	return production_queue.size() + (1 if not _pending_spawns.is_empty() else 0)

func queue_unit(unit_name: String, cost: Dictionary, build_time: float) -> bool:
	# Сетевой клиент: найм исполняет хост — цена, лимиты, очередь там
	if GameManager.net_cmd("queue", {"b": self, "name": unit_name, "cost": cost, "time": build_time}):
		return true
	# ИГРА БЕЗ МОНАХА (ТЗ 09.11.2026): ворота найма для ВСЕХ сторон — кнопку
	# спрятал HUD, а здесь закрыт любой иной путь заказа (ИИ, стенды, горячие
	# клавиши). До spend(): за отклонённый заказ не платят
	if unit_name == "monk" and _GSBld.no_monk():
		return false
	# НАЁМ ТОЛЬКО В ПРОФИЛЬНОМ ЗДАНИИ (ТЗ 15.12.2026, п. 1): кузница, рынок,
	# дома, склады не выпускают ни рабочих, ни войск — даже прямым заказом
	# (ИИ, сеть, стенды). Профиль — таблица TRAINING; узел без building_id
	# (заготовка стенда) не судится
	if building_id != "" and not _UCfgB.TRAINING.has(building_id):
		return false
	# РОД ПОД УЛУЧШЕНИЕМ ЗАМКА (ТЗ 09.11.2026, второе письмо): двуручники
	# игрока — только после «Школы двуручников». Тоже до spend()
	if GameManager.unit_locked(faction, unit_name):
		return false
	# ДЕНЬГИ НЕ СПИСЫВАЮТСЯ ЗА ТОГО, КОГО НЕЧЕМ СОЗДАТЬ. Проверка стоит ПЕРЕД
	# spend(): раньше заказ принимался, оплачивался, доходил до _spawn_one и
	# там валился с «unknown unit» — игрок терял ресурсы и не получал бойца
	if not can_spawn(unit_name):
		if not _missing_warned.has(unit_name):
			_missing_warned[unit_name] = true
			push_warning("Building: найм '%s' отклонён — нет сцены юнита" % unit_name)
		return false
	# ── ЛИМИТ НАСЕЛЕНИЯ (дома, заказ 09.09.2026) ──────────────────────────
	# Проверка стоит ДО списания по той же причине, что и can_spawn: за
	# отклонённый заказ платить нельзя. Считает GameManager.pop_allows —
	# живые плюс заказанные, только у игрока, только в партии
	if not GameManager.pop_allows(faction, unit_name):
		return false
	if not ResourceManager.spend(faction, cost):
		return false
	var sz := clampi(squad_size, 1, MAX_SQUAD_SIZE)
	# ТЕМП НАЙМА ЗАВИСИТ ОТ СЛОЖНОСТИ, И ТОЛЬКО У ПРОТИВНИКА. Множитель
	# применяется ЗДЕСЬ, в момент постановки в очередь, а не при выходе отряда:
	# заказ обязан знать своё время сразу — по нему рисуется полоса готовности,
	# и пересчёт задним числом дёргал бы её у игрока на глазах
	var wait: float = _Diff.train_time(faction, build_time)
	# ── СКОРОСТЬ ОБУЧЕНИЯ ИЗ КУЗНИЦЫ (письмо 12, колонка D рабочего) ──────
	# Доля к темпу: +25 % значит в 1.25 раза быстрее. Читается по типу
	# заказа, поэтому ветка рабочего не ускоряет копейщиков
	var tr: float = GameManager.unit_bonus(faction, unit_name, "bonus_train")
	# ── ТЕМП ОБУЧЕНИЯ БОЕВЫХ ОТРЯДОВ (ТЗ 23.09.2026) ─────────────────────
	# Отдельный ключ, а не тот же bonus_train, и это ДВА РАЗНЫХ ЗАКАЗА:
	# «ускорить постройку рабочих в Крепости» и «ускорить обучение боевых
	# отрядов в Бараках». Сведи их в один ключ — и ветка рабочего молча
	# разгоняла бы рыцарей. Хранится он у «worker» (там вся экономика), а
	# читается на ЛЮБОМ найме, кроме самого рабочего
	if unit_name != "worker":
		tr += GameManager.unit_bonus(faction, "worker", "bonus_train_army")
	if tr > 0.0:
		# Потолок — ДОЛЯ ДОЛОЙ ОТ ВРЕМЕНИ (TRAIN_SPEED_CAP), а не потолок
		# множителя: так его читает и владелец в конфиге, и подпись в панели
		wait = maxf(wait / (1.0 + tr), wait * (1.0 - _UCfgB.TRAIN_SPEED_CAP))
	# Цена едет ВМЕСТЕ с заказом: только так отмена по ПКМ может вернуть ровно
	# столько, сколько было списано, не пересчитывая её задним числом
	production_queue.append({"name": unit_name, "time": wait, "size": sz,
		"cols": squad_cols, "spacing": squad_spacing, "cost": cost.duplicate()})
	set_process(true)   # заказ есть — здание просыпается (см. _process)
	# ЗВУК ЗАКАЗА — ОДИН НА ВСЕ ЗДАНИЯ И ВСЕ РОДА ВОЙСК. Точка выбрана здесь, а
	# не на кнопках панели, ровно по той же причине, по какой здесь же стоит
	# списание ресурсов: заказ приходит не только с кнопки (ИИ, стенды,
	# горячие клавиши), а прозвучать он должен тогда и только тогда, когда
	# действительно принят и оплачен. Чужие заказы молчат — интерфейс наш
	if faction == Constants.FACTION_PLAYER:
		AudioManager.play_ui("order_unit")
	return true

# ── ПОКАДРОВЫЙ ВЫХОД ОТРЯДА (борьба с фризом) ────────────────────────────────
# Раньше все 20 бойцов инстанцировались и добавлялись в дерево В ОДНОМ кадре —
# 20 × (_ready + сборка визуала + вход в дерево) давали видимую паузу.
# Теперь заказ кладётся в _pending_spawns и разбирается по SPAWN_PER_FRAME
# юнитов за кадр, причём add_child идёт через call_deferred: узел входит в
# дерево вне физического шага, не тормозя текущий кадр.
const SPAWN_PER_FRAME := 2

# ── ВЫХОД ШЕРЕНГА ЗА ШЕРЕНГОЙ ────────────────────────────────────────────────
# Покадровая выдача по два бойца разбивала фриз, но выглядела как струйка:
# отряд вытекал из ворот сплошной ниткой и собирался в строй уже в поле.
#
# Теперь выпускаем ЦЕЛЫМИ ШЕРЕНГАМИ и с паузой между ними. Ряд уходит от ворот,
# следующий выступает через ROW_RELEASE_SEC — получается тот самый поэтапный
# выход строем, а нагрузка на кадр даже ниже прежней: шеренга это 4–5 бойцов,
# но раз в четверть секунды, а не два каждый кадр.
#
# Ограничитель SPAWN_PER_FRAME остаётся страховкой на случай гигантской шеренги:
# больше него за один кадр не выйдет никто.
const ROW_RELEASE_SEC := 0.25

## ── ОТРЯД ПОЯВЛЯЕТСЯ ЦЕЛИКОМ И СТРОЕМ (ТЗ 19.09.2026-2, п. 2) ───────────────
## Выход шеренгами по ROW_RELEASE_SEC (история выше) читался владельцем как
## «отряд возникает сжатой кучей у центра и вечно смыкает ряды»: первые ряды
## успевали получить смыкание по ЧАСТИЧНОМУ центру, пока задние ещё выходили.
## Теперь заказ выходит ОДНИМ кадром (SPAWN_WHOLE_SQUAD), сетка появления
## разрежена в SPAWN_SPACING_MULT раз против строевого интервала, и та же
## сетка кладётся отряду в РАЗМЕТКУ (squad_set_formation) — смыканию нечего
## стягивать. Цена — один кадр на инстанцирование уставного отряда
const SPAWN_WHOLE_SQUAD := true
const SPAWN_SPACING_MULT := 1.35
## ── ПОЛ ИНТЕРВАЛА ВЫХОДА (ТЗ 24.09.2026, п. 7) ──────────────────────────
## «Копейщики выходят из бараков слишком плотными коробками». 0.35 × 1.35 =
## 0.47 м — УЖЕ, чем разводит расталкивание (~0.60 м), и строй сразу же
## распирало изнутри. Пол чуть шире расталкивания: строй встаёт свободно и
## остаётся таким же — эта сетка уходит отряду в разметку
const SPAWN_MIN_SPACING := 0.66

static func spawn_spacing(base: float) -> float:
	return maxf(base * SPAWN_SPACING_MULT, SPAWN_MIN_SPACING)

var _pending_spawns: Array = []   # элементы: {"name","idx","cols","spacing"}
## Места появления текущего заказа (sid → [Vector3…]) — под разметку отряда
var _spawn_slots: Dictionary = {}
## Сколько ждать до выпуска следующей шеренги
var _row_gate: float = 0.0

## Нужен ли зданию покадровый тик, когда очередь производства пуста.
## По умолчанию НЕТ: достроенное здание без заказов ничего не считает и
## снимается с _process целиком. Переопределяют те, у кого есть свой таймер
## (Castle — пассивное золото, Mine — добыча, ConstructionSite — прогресс).
func _needs_tick() -> bool:
	return false

func _process(delta: float) -> void:
	# Под-часы bld_base (21.12.2026): рывки 23-67 мс у крепости — кто именно
	if _OptSpawn.sys_meter:
		var _b0: int = Time.get_ticks_usec()
		_drain_pending_spawns(delta)
		var _b1: int = Time.get_ticks_usec()
		_tick_repair(delta)
		_OptSpawn.sys_add("bld:рождение бойцов", _b1 - _b0)
		_OptSpawn.sys_add("bld:ремонт", Time.get_ticks_usec() - _b1)
	else:
		_drain_pending_spawns(delta)
		_tick_repair(delta)
	if production_queue.is_empty():
		# СТАТИЧНОЕ ЗДАНИЕ НЕ ТИКАЕТ. Десятки построек, каждая из которых
		# каждый кадр проверяет пустую очередь, — бесплатный, но лишний
		# обход дерева. Просыпаемся в queue_unit() и в add_builder() (ремонт)
		if _pending_spawns.is_empty() and not _needs_tick() and _repairers.is_empty():
			set_process(false)
	if not production_queue.is_empty():
		var _b2: int = Time.get_ticks_usec() if _OptSpawn.sys_meter else 0
		var _bq_done: bool = _bq_head_tick()
		if _OptSpawn.sys_meter:
			_OptSpawn.sys_add("bld:улучшение в очереди", Time.get_ticks_usec() - _b2)
		if _bq_done:
			return
	if not production_queue.is_empty():
		_production_timer += delta
		var current = production_queue[0]
		if _production_timer >= current["time"]:
			_production_timer = 0.0
			production_queue.pop_front()
			var sz: int = clampi(current.get("size", squad_size), 1, MAX_SQUAD_SIZE)
			var cols: int   = current.get("cols", squad_cols)
			var sp: float   = current.get("spacing", squad_spacing)
			# ОДИН ЗАКАЗ = ОДИН ОТРЯД. Запись в реестре заводится здесь, до
			# спавна: все бойцы заявки получат один и тот же squad_id и дальше
			# живут как единое целое — выделяются и получают приказы вместе
			var unit_name: String = String(current["name"])
			var sid: int = GameManager.new_squad(faction, unit_name)
			# ── ИЗ КРЕПОСТИ МЕЧНИКИ ВЫХОДЯТ УЖЕ С ЛЫЧКАМИ (заказ 13.09.2026) ─
			# Ранг задаёт не здание вообще, а именно СТОЛИЦА (is_stronghold):
			# башня и хижина орды тоже наследуют Castle, и элиту они не куют.
			#
			# ЗДЕСЬ ТОЛЬКО ЗАПИСЬ НАМЕРЕНИЯ, А НЕ ВЫДАЧА. Выдать ранг прямо тут
			# нельзя: отряд ещё ПУСТ (бойцы доезжают следующими кадрами через
			# _pending_spawns), а раздача наград идёт через squad_members(), и
			# ТОТ РАСПУСКАЕТ ПУСТОЙ ОТРЯД ПРЯМО В ГЕТТЕРЕ. Первая версия так и
			# сделала: заказ проходил, очередь дотикивала до нуля, а отряда на
			# карте не появлялось вовсе (стенд qa_keep_elite B1, sid 0)
			if unit_name == "warrior" and has_method("is_stronghold") \
				and bool(call("is_stronghold")):
				var kv: int = GameManager.keep_warrior_vet(faction)
				if kv > 0 and GameManager.squads.has(sid):
					GameManager.squads[sid]["keep_vet_pending"] = kv
			# СВОЯ ПОЛОСА ВЫХОДА У КАЖДОГО ОТРЯДА. Раньше все заказы здания шли
			# в одну точку сбора, и два отряда из одного барака вставали друг в
			# друга (замер QA: центры масс в 1.86 м, 13 бойцов из 50 вплотную к
			# чужим). Теперь каждый следующий отряд отходит в свою полосу
			# ── ПОЛОСУ ВЫБИРАЕТ ЗАНЯТОСТЬ, А НЕ СЛЕПОЙ СЧЁТЧИК ──────────────
			# Разбор и замер — в _free_exit_lane. Коротко: счётчик уводил ОДИН
			# заказ в пустом поле на полторы-две полосы вбок от ворот
			# Колонны берём УЖЕ ВЫРОВНЕННЫМИ в квадрат: ровно с такими
			# _spawn_one посчитает шаг полосы (см. square_cols там же)
			# Интервал — ТОТ ЖЕ, что у раскладки в _spawn_one (spawn_spacing):
			# полоса, выбранная по сырому интервалу, при разрежённой сетке
			# выходила за площадку (qa_squad 2: второй отряд в 26 м от ворот)
			var lane: int = _free_exit_lane(sid, sz, square_cols(sz, cols), spawn_spacing(sp))
			# Строй отряда снимается СЕЙЧАС и едет вместе с каждой заявкой:
			# пока отряд выходит по кадрам, squad_cols здания может смениться
			# ТОЧКА СБОРА СНИМАЕТСЯ ТАМ ЖЕ И ПО ТОЙ ЖЕ ПРИЧИНЕ. Отряд выходит по
			# два бойца за кадр, а игрок может переставить флажок прямо во время
			# найма — раньше _spawn_one читал rally_point ЖИВЬЁМ, и ОДИН заказ
			# разрывался надвое: часть уходила к старой точке, часть к новой
			# (замер qa_rally2, F4: 8 бойцов у старой точки, 12 у новой).
			# Один заказ — один отряд — одна точка; переставленный флажок
			# действует со СЛЕДУЮЩЕГО заказа
			var r_has: bool = has_rally
			var r_pos: Vector3 = rally_point
			# ── МЕСТО У ФЛАЖКА — ТОЖЕ ОДНО НА ЗАКАЗ ─────────────────
			# Жалоба владельца со скриншотом: «при выходе из бараков на
			# точку сбора отряд разделяется на два оторванных куска».
			# Точка флажка (r_pos) снималась сюда уже давно и по той же
			# причине — но СВОБОДНОЕ МЕСТО возле флажка считалось ВНУТРИ
			# _spawn_one, то есть НА КАЖДОГО БОЙЦА ОТДЕЛЬНО. А отряд выходит
			# шеренга за шеренгой, растягиваясь на секунды: между первой и
			# последней шеренгой мир успевает поменяться (чужой отряд пришёл
			# или ушёл), и free_squad_spot честно отвечал ДРУГОЕ место. Одна
			# половина отряда шла к первому ответу, вторая ко второму — вот
			# и «два оторванных куска». Один заказ — один отряд — ОДНО место
			var r_spot: Vector3 = r_pos
			if r_has:
				var want_r: float = sqrt(float(maxi(sz, 1))) * 0.5 * GameManager.SQUAD_SPOT_SPACING + 0.4
				# Одна опись мест на поиск и на все клетки блока (spot_memo)
				GameManager.spot_memo_begin()
				r_spot = GameManager.free_squad_spot(sid, r_pos, {}, want_r)
				if _OptSpawn.rally_block:
					r_spot = _rally_block_spot(sid, r_pos, want_r, r_spot)
				GameManager.spot_memo_end()
			for i in range(sz):
				_pending_spawns.append({
					"name": unit_name, "idx": i, "cols": cols, "spacing": sp,
					"squad": sid, "total": sz, "lane": lane,
					"has_rally": r_has, "rally": r_pos, "spot": r_spot,
				})

const _OptSpawn := preload("res://scripts/perf_config.gd")

## ── ПАЧКА ОТРЯДОВ У ФЛАЖКА — РОВНЫМ БЛОКОМ (ТЗ 07.12.2026 вечер, п. 8, ручка
## rally_block) ── девять-десять заказов на одну точку сбора ложились по
## спирали поиска свободного места. Теперь клетки блока: RALLY_BLOCK_COLS в
## ряд (центр, слева, справа), ряды уходят от постройки. Клетка занята, пока
## отряд, которому она выдана, жив и стоит/идёт в неё, либо место занято
## другим своим отрядом (free_squad_spot сдвинул бы точку). fallback — ответ
## прежнего поиска
const RALLY_BLOCK_COLS := 3
const RALLY_BLOCK_CELLS := 18
var _rally_cells: Dictionary = {}
var _rally_cells_at: Vector3 = Vector3.INF
func _rally_block_spot(sid: int, r_pos: Vector3, want_r: float, fallback: Vector3) -> Vector3:
	if _rally_cells_at.distance_squared_to(r_pos) > 0.25:
		_rally_cells.clear()
		_rally_cells_at = r_pos
	var gate: Vector3 = _gate_position()
	var fwd: Vector3 = r_pos - gate
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1.0 else Vector3.BACK
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var pitch: float = want_r * 2.0 + GameManager.SQUAD_SPOT_GAP + 1.2
	for k in range(RALLY_BLOCK_CELLS):
		var row: int = k / RALLY_BLOCK_COLS
		var ci: int = k % RALLY_BLOCK_COLS
		var lat: float = 0.0 if ci == 0 else (-1.0 if ci == 1 else 1.0)
		var cell: Vector3 = r_pos + side * (lat * pitch) + fwd * (float(row) * pitch)
		var c2: Vector2 = GameManager.clamp_to_map(cell.x, cell.z)
		if absf(c2.x - cell.x) > 0.01 or absf(c2.y - cell.z) > 0.01 or not GameManager.is_passable(cell.x, cell.z):
			continue
		var held: Variant = _rally_cells.get(k)
		if held != null and GameManager.squads.has(int(held)):
			var hm: Array = (GameManager.squads[int(held)] as Dictionary).get("members", [])
			if hm.is_empty():
				continue
			var hc: Vector3 = GameManager._squad_spot_centre(int(held))
			if not hc.is_finite() or Vector2(hc.x - cell.x, hc.z - cell.z).length() < pitch * 0.75:
				continue
		var got: Vector3 = GameManager.free_squad_spot(sid, cell, {}, want_r)
		if Vector2(got.x - cell.x, got.z - cell.z).length() > 1.0:
			continue
		_rally_cells[k] = sid
		return Vector3(cell.x, r_pos.y, cell.z)
	return fallback
static var _spawn_frame: int = -1
static var _spawn_frame_n: int = 0
func _drain_pending_spawns(delta: float = 0.0) -> void:
	if _pending_spawns.is_empty():
		_row_gate = 0.0
		return
	_row_gate -= delta
	if _row_gate > 0.0:
		return
	# Выпускаем РОВНО ОДНУ шеренгу: подряд идущие заявки с одинаковым номером
	# ряда (idx / cols). Дальше ждём ROW_RELEASE_SEC — так следующий ряд
	# выступает из ворот вслед за предыдущим, а не вперемешку с ним
	var first: Dictionary = _pending_spawns[0]
	var cols0: int = maxi(int(first.get("cols", 1)), 1)
	var row0:  int = int(first.get("idx", 0)) / cols0
	var sid0: int = int(first.get("squad", 0))
	var n := 0
	if SPAWN_WHOLE_SQUAD and sid0 > 0:
		# Весь заказ одного отряда — одним кадром
		# РОЖДЕНИЕ ОТРЯДА ПОРЦИЯМИ (ТЗ 19.11.2026, ручка spawn_slice): 60 бойцов
		# одним кадром — 6-8 мс здесь и ещё 13-25 мс отложенных add_child/_ready/
		# расстановки в хвосте кадра (кадры 50-54 мс по сторожу). Порция —
		# spawn_slice_n бойцов за кадр, без паузы между порциями одного отряда
		var cap: int = maxi(_OptSpawn.spawn_slice_n, 1) if _OptSpawn.spawn_slice else 1000000
		# Порция — одна на кадр на ВСЕ постройки (ручка spawn_slice_shared)
		if _OptSpawn.spawn_slice and _OptSpawn.spawn_slice_shared:
			var pf: int = Engine.get_process_frames()
			if pf != _spawn_frame:
				_spawn_frame = pf
				_spawn_frame_n = 0
			cap -= _spawn_frame_n
			if cap <= 0:
				_row_gate = 0.0
				return
		while n < cap and n < _pending_spawns.size() and int((_pending_spawns[n] as Dictionary).get("squad", 0)) == sid0:
			n += 1
	else:
		while n < _pending_spawns.size() and n < SPAWN_PER_FRAME * 4:
			var j: Dictionary = _pending_spawns[n]
			var c: int = maxi(int(j.get("cols", 1)), 1)
			if int(j.get("idx", 0)) / c != row0:
				break
			n += 1
	var last_sid := 0
	_spawn_frame_n += n
	for _i in range(n):
		var job: Dictionary = _pending_spawns.pop_front()
		var r_pos: Vector3 = job.get("rally", Vector3.ZERO)
		_spawn_one(String(job["name"]), int(job["idx"]), int(job["cols"]),
			float(job["spacing"]), int(job.get("squad", 0)), int(job.get("lane", 0)),
			int(job.get("total", 1)), bool(job.get("has_rally", false)), r_pos,
			job.get("spot", r_pos))
		last_sid = int(job.get("squad", 0))
	# Заказ вышел целиком — его сетка появления становится разметкой отряда
	# (после отложенных add_child/_place_spawned: те тоже deferred и в очереди
	# раньше). Разметка на точку сбора с флажком ставится самим маршем
	if SPAWN_WHOLE_SQUAD and last_sid > 0 and _pending_spawns.is_empty():
		if bool(first.get("has_rally", false)):
			_spawn_slots.erase(last_sid)
		else:
			call_deferred("_commit_spawn_formation", last_sid)
	# К ФЛАЖКУ — ЧЕРЕЗ АТАКУ (ТЗ 27.11.2026, п. 3, ручка rally_attack_move):
	# заказ вышел целиком — отряд идёт к точке сбора режимом [A], а не голым
	# маршем (у брода тролли били идущих к флажку, те не отвечали)
	if SPAWN_WHOLE_SQUAD and last_sid > 0 and bool(first.get("has_rally", false)) 			and (_pending_spawns.is_empty() or int((_pending_spawns[0] as Dictionary).get("squad", 0)) != last_sid):
		GameManager.call_deferred("rally_attack_move", last_sid, faction)
	# ВЫХОД НОВОГО ОТРЯДА (ТЗ 07.12.2026, ручка barracks_exit_fanfare): клич и
	# подъём громкости марша этого отряда; рабочие и чужие — молча
	if _OptSpawn.barracks_exit_fanfare and SPAWN_WHOLE_SQUAD and last_sid > 0 \
			and faction == Constants.FACTION_PLAYER \
			and (_pending_spawns.is_empty() or int((_pending_spawns[0] as Dictionary).get("squad", 0)) != last_sid) \
			and GameManager.squad_type(last_sid) != "worker":
		AudioManager.squad_exit_fanfare(last_sid, _gate_position())
	_row_gate = ROW_RELEASE_SEC
	# Остаток того же отряда выходит следующим кадром, без паузы шеренги
	if SPAWN_WHOLE_SQUAD and last_sid > 0 and not _pending_spawns.is_empty() 			and int((_pending_spawns[0] as Dictionary).get("squad", 0)) == last_sid:
		_row_gate = 0.0

func _commit_spawn_formation(sid: int) -> void:
	var slots: Variant = _spawn_slots.get(sid)
	_spawn_slots.erase(sid)
	if slots == null or not GameManager.squads.has(sid):
		return
	var arr: Array = slots
	var live: Array = GameManager.squad_members(sid)
	if live.size() != arr.size():
		return
	var dir: Vector3 = spawn_offset
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.BACK
	GameManager.squad_set_formation(sid, arr, dir, false)
	for k in range(live.size()):
		var u := live[k] as Unit
		if u != null and is_instance_valid(u):
			u.post_pos = arr[k]

# ─────────────────────────────────────────────────────────────────────────────
# ВОРОТА — У СТЕНЫ ФАСАДА, А НЕ «ГДЕ-ТО СБОКУ»
#
# spawn_offset у базовой постройки был прибит к (+3, 0, 0) — жёстко на восток
# в МИРОВЫХ осях. Барак, стоящий западнее замка, выпускал отряд себе за спину;
# барак у восточного края — в стену карты. Игрок видел, как бойцы возникают
# сбоку от здания и оттуда разбредаются.
#
# Теперь правило общее для всех построек (Замок его уже применял у себя):
# фасад смотрит к СЕРЕДИНЕ КАРТЫ, то есть к противнику, а точка выхода лежит
# ровно у стены фасада — половина габарита плюс небольшой зазор на пороге.
# Считается ЛЕНИВО: позиция здания задаётся уже ПОСЛЕ add_child(), в _ready()
# её ещё нет.
# ─────────────────────────────────────────────────────────────────────────────

## Зазор от стены до точки появления: боец не должен возникать внутри текстуры
const GATE_CLEARANCE := 0.5    # 0.9 → 0.5: площадка вплотную к стене (заказ 10.09.2026)

## Сколько колонн даёт КВАДРАТНЫЙ строй на `total` бойцов.
## Общая для всех точка: тем же расчётом пользуются пополнение гарнизона и
## перестроение, иначе отряд менял бы пропорции после каждой потери.
## `fallback` берётся, когда размер неизвестен (одиночный найм)
static func square_cols(total: int, fallback: int = 4) -> int:
	if total <= 1:
		return maxi(fallback, 1)
	return maxi(int(ceil(sqrt(float(total)))), 1)

## Единичный вектор «на фронт» — от постройки к середине карты.
## ЭТО НЕ НАПРАВЛЕНИЕ ВОРОТ (см. facade_dir): им пользуется ИИ, чтобы понять,
## куда обращена база, а ворота теперь привязаны к рисунку, а не к карте
func front_dir() -> Vector3:
	var d := -global_position
	d.y = 0.0
	if d.length() < 1.0:
		return Vector3.BACK
	return d.normalized()

# ═════════════════════════════════════════════════════════════════════════════
# ТОЧКА ВЫХОДА — УЗЕЛ SpawnPoint У НАРИСОВАННЫХ ДВЕРЕЙ
# ═════════════════════════════════════════════════════════════════════════════
# ПОЧЕМУ БОЙЦЫ ВЫХОДИЛИ СБОКУ. Причина не в пивоте: пивот здания как раз в
# порядке — спрайт стоит нижней кромкой на грунте ровно в своей точке
# (см. _maybe_load_building_sprite). Дело было в РАССОГЛАСОВАНИИ ДВУХ ФАСАДОВ:
#
#   • картинка здания прибита фасадом строго на мировой +Z и с камерой не
#     связана вовсе (make_static_material, поворот узла нулевой) — то есть
#     нарисованная дверь ВСЕГДА обращена к нижнему краю экрана;
#   • а ворота считались как front_dir() — «от постройки к середине карты», то
#     есть в произвольную сторону, зависящую от того, где здание построено.
#
# База игрока стоит в углу, значит front_dir смотрит по диагонали — и отряд
# выходил из угла/боковой стены, ровно как на скриншоте с копейщиками.
# Разъехались две стороны, каждая из которых по отдельности «правильная»;
# найти это можно было только сопоставив их между собой.
#
# ТЕПЕРЬ ворота — это НАСТОЯЩИЙ УЗЕЛ Marker3D с именем SpawnPoint, стоящий у
# нарисованных дверей, и весь спавн идёт строго через его global_position.
# (В задании был Marker2D — но игра трёхмерная, и двумерный маркер тут просто
# не имеет мировой точки, которую можно отдать бойцу.)
#
# Здания в этом проекте собираются кодом, а не сценами (руками написаны только
# MainMenu.tscn и Main.tscn), поэтому узел создаётся в _ready. Смысл требования
# от этого не меняется: точка выхода стала ОДНИМ ЯВНЫМ МЕСТОМ, которое видно в
# дереве сцены, можно подвинуть одной строкой и увидеть в отладчике — вместо
# формулы, размазанной по трём файлам.
const SPAWN_POINT_NAME := "SpawnPoint"

## Узел ворот. Создаётся в _ready, живёт под зданием, ездит вместе с ним
var spawn_point: Marker3D = null

## КУДА СМОТРИТ НАРИСОВАННЫЙ ФАСАД. Мировой +Z и ничего больше: спрайт
## постройки зафиксирован именно так (см. _maybe_load_building_sprite), а
## процедурная коробка симметрична и своего «переда» не имеет вовсе
func facade_dir() -> Vector3:
	return Vector3.BACK

## Насколько точка выхода вынесена вперёд от центра здания.
## По умолчанию — до передней стены плюс зазор; замок переопределяет (у него
## ворота в надвратной башне, см. Castle.GATE_DISTANCE)
## ── ВОРОТА ЛЕЖАТ НА ПЕРИМЕТРЕ РИСУНКА, А НЕ ЗА НИМ ─────────────────────────
## Жалоба владельца: «спаун рабочих происходит не у стен здания, а в воздухе
## ЗА кругом». Так и было: вынос считался от КОРОБКИ ИЗ КОНФИГА, а кольцо на
## земле — от НАРИСОВАННОГО основания (см. ring_radius), и коробка почти всегда
## крупнее рисунка. Боец честно вставал по коробке, то есть снаружи кольца, на
## пустой траве.
##
## Берём МЕНЬШЕЕ из двух: дальше периметра рисунка ворота не уезжают никогда, а
## ближе к центру, чем сама коробка, — тем более (иначе боец появлялся бы
## внутри постройки). Постройка без рисунка отвечает по-старому: у неё есть
## настоящий объём, и коробка для неё правильна
## ПОТОЛОК ВЫНОСА ВОРОТ (спринт 19, письмо 9: «точка спавна впритык к
## зданию, ~3 м от стенки»). Низ рисунка постройки стоит в центре габарита, и
## у крепости ворота на 4.5 м от центра рисовались в трёх метрах под стеной —
## отряд «появлялся в воздухе». С потолком ворота стоят в GATE_MAX_DEPTH +
## GATE_CLEARANCE = 3.0 м от центра у любой постройки крупнее
const GATE_MAX_DEPTH := 2.5

func gate_depth() -> float:
	var by_box: float = build_size.z * 0.5
	var d: float = by_box
	if _draw_half_w >= 0.0:
		d = minf(by_box, _draw_half_w)
	return minf(d, GATE_MAX_DEPTH) + GATE_CLEARANCE

func _ensure_spawn_point() -> void:
	if spawn_point != null and is_instance_valid(spawn_point):
		return
	spawn_point = Marker3D.new()
	spawn_point.name = SPAWN_POINT_NAME
	add_child(spawn_point)
	# Стенд может собрать здание вне дерева — тогда add_child промолчит, а
	# _gate_position() уйдёт на запасной путь (см. там же)
	if spawn_point.get_parent() != self:
		spawn_point = null

## Обновить положение ворот. Дёшево и идемпотентно, поэтому зовётся из
## _gate_position каждый раз: build_size может быть выставлен наследником уже
## после _ready, а здание — переехать (стройплощадка → готовое здание)
func _face_front() -> void:
	spawn_offset = facade_dir() * gate_depth()
	# ── ВОРОТА ПРОТИВ СЕРЕДИНЫ РИСУНКА, А НЕ ПРОТИВ НАЧАЛА КООРДИНАТ ────────
	# Непрозрачная часть кадра нередко смещена внутри самого кадра, и середина
	# постройки на экране не совпадает с её узлом. Поправка та же самая, по
	# которой кладётся кольцо на земле (ring_center) — иначе ворота и кольцо
	# описывают разные «середины» одного и того же дома, а рабочий выходит
	# сбоку от нарисованных дверей
	if _draw_half_w >= 0.0:
		spawn_offset.x += _draw_cx
	if spawn_point != null and is_instance_valid(spawn_point):
		spawn_point.position = spawn_offset

func _gate_position() -> Vector3:
	_face_front()
	# ЧИТАЕМ У УЗЛА, а не складываем позицию с офсетом: если маркер кто-то
	# подвинет (в редакторе, в стенде, в будущей сцене здания), спавн обязан
	# поехать за ним — иначе «точка выхода — это узел» остаётся на словах.
	# Запасной путь — на случай здания, собранного вне дерева сцены: у такого
	# маркера нет мировой точки, и читать её значило бы получить локальную
	if spawn_point != null and is_instance_valid(spawn_point) \
			and spawn_point.is_inside_tree():
		return spawn_point.global_position
	return global_position + spawn_offset

# ОТХОД ОТ ВОРОТ. Отряд появляется вплотную к зданию (иначе бойцы «телепортом»
# возникают в поле), а затем сам отходит на это расстояние и освобождает проход:
# без этого следующий отряд упирался в предыдущий прямо в дверях.
#
# БЫЛО 14 м. Вместе с глубиной строя (у отряда в 50 человек это ещё десяток
# рядов) первая шеренга вставала метрах в двадцати от здания, и выглядело это
# так, будто отряд самовольно ушёл в поле. Теперь ПЕРВАЯ ШЕРЕНГА встаёт в
# четырёх метрах от ворот — ровно «у стены», как и просили. Глубину строя
# убрать нельзя: пятьдесят человек физически занимают место, но растёт она
# ОТ здания наружу и начинается вплотную к нему.
## ── ПЛОЩАДКА ВПЛОТНУЮ К ЗДАНИЮ (заказ 10.09.2026 по скриншотам) ────────────
## Было 4.0 — отряд отходил от ворот на четыре метра, и между стеной и первой
## шеренгой лежала пустая трава. Теперь первая шеренга встаёт в метре от
## ворот; проём при этом свободен (rally_zone начинается за полшага до неё)
const SQUAD_EXIT_DISTANCE := 1.0
## Глубина площадки сбора, м: все ряды полос выхода укладываются в неё
## (exit_lanes / _lane_depth_step), у здания она ОДНА и та же при любом отряде
const ZONE_DEPTH := 18.0

## ── ОДИНОЧКА ВЫХОДИТ У САМИХ ВОРОТ ─────────────────────────────────────────
## Жалоба владельца со скриншотом: «точка спавна выходящих юнитов у Крепости и
## Бараков находится далеко внизу здания, а не у ворот».
##
## Четыре метра выше — это отход ОТРЯДА, и он там нужен: пятьдесят человек
## строятся шеренгами и обязаны освободить дверной проём следующему заказу.
## Рабочий же выходит ПООДИНОЧКЕ и никакого прохода не занимает — а четыре
## метра ему доставались те же самые. Вместе с выносом самих ворот
## (gate_depth, у замка это ещё пять метров) рабочий возникал метрах в девяти
## ниже здания, посреди пустой травы: ровно то, что на скриншоте.
##
## Число выведено из шага россыпи, а не подобрано: одиночки расходятся
## спиралью с шагом SINGLE_AGENT_SPREAD, и полтора шага — это ровно «встал за
## порогом, не мешая следующему»
## 1.5 → 0.8 шага (10.09.2026): рабочий выходит у самой стены замка
const SINGLE_AGENT_EXIT_DISTANCE := SINGLE_AGENT_SPREAD * 0.8
## Запас между рядами площадки соседних отрядов, метры (сверх глубины строя).
## 4.0 → 1.0 (10.09.2026): ряды идут вплотную, площадка укладывается в ZONE_DEPTH
const EXIT_LANE_GAP := 1.0

## СКОЛЬКО ПОЛОС ВЫХОДА СУЩЕСТВУЕТ ВСЕГО — и почему их число обязано быть
## конечным. Полосы разводят отряды, выходящие из ОДНИХ ворот ОДНОВРЕМЕННО,
## чтобы они не толкались в дверях; дальше этого их работа не идёт.
## Счётчик же рос без предела и никогда не сбрасывался, а полоса N уводит точку
## сбора на (N+1)/2 × lane_step (~8.5 м) вбок. Пятнадцатый заказ из одного
## барака собирался метрах в шестидесяти от ворот, тридцатый — за краем карты,
## у леса: игрок видел, как часть найма выходит из дверей, а часть возникает на
## отшибе и бежит оттуда к строю.
## Ровно этот же счётчик уже ловили на НАЗНАЧЕННОЙ точке сбора (qa_rally2 F8) и
## обезвредили только там — на пути «без флажка» он остался жив.
## Пять полос дают разброс ±2 × lane_step (~±14 м у отряда в 20 человек) —
## этого хватает, чтобы одновременный найм не встал друг в друга, и мало, чтобы
## уйти с карты.
##
## ОБНУЛЯТЬ СЧЁТЧИК НА ПРОСТОЕ ЗДАНИЯ НЕЛЬЗЯ, и это проверено: такая версия
## возвращала следующий заказ на полосу 0, а предыдущий отряд всё ещё стоял
## там, где собрался, — qa_rally2 E7/E8 сразу показали наложение (центры в
## 0.71 м, 17 бойцов вплотную к чужим). Цикл сам по себе делает всё, что от
## полос требуется: пять подряд идущих заказов гарантированно расходятся, а
## шестой встаёт на место первого, который к тому времени давно уведён.
const EXIT_LANES := 5

## Счётчик полос выхода: последний рубеж, когда ВСЕ полосы заняты.
## Крутится по кругу внутри EXIT_LANES и потому ограничен сверху
var _exit_lane: int = 0

## ── ПОЛОСУ ВЫБИРАЕТ ЗАНЯТОСТЬ, А НЕ СЛЕПОЙ СЧЁТЧИК ─────────────────────────
## Жалоба владельца со скриншотом: «точка спауна находится не у ворот, а сильно
## ниже И ПРАВЕЕ — прямо в чистом поле». Правее её уводили именно полосы.
##
## Счётчик увеличивался НА КАЖДЫЙ ЗАКАЗ и не смотрел по сторонам вовсе. Второй
## наём из замка уходил на полосу 1, третий на 2 — а шаг полосы у отряда в
## шестьдесят копейщиков ≈ 9.4 м, то есть третий отряд собирался в ДЕВЯТНАДЦАТИ
## метрах вбок от ворот, посреди пустого поля, даже когда рядом не было ни души.
## Полосы заведены против ОДНОВРЕМЕННОГО найма («не толкаться в дверях»), и
## только этот случай они и должны обслуживать.
##
## СБРАСЫВАТЬ СЧЁТЧИК НА ПРОСТОЕ ЗДАНИЯ УЖЕ ПРОБОВАЛИ И ОТКАТИЛИ (qa_rally2
## E7/E8): «здание простаивает» не значит «место у ворот свободно» — прошлый
## отряд мог всё ещё стоять там, где собрался. Поэтому спрашиваем не время, а
## СВОЙСТВО: стоит ли кто-нибудь на этой полосе. Ровно тот же приём и та же
## причина, что у GameManager.free_squad_spot.
##
## ЗАНЯТОСТЬ СЧИТАЕТСЯ ПО ДВУМ ИСТОЧНИКАМ, и второй легко упустить. Заказ
## выходит из дверей по два бойца за кадр: пока он не вышел, на его полосе
## физически НИКОГО НЕТ, и второй заказ, отданный в тот же кадр, честно нашёл бы
## её свободной — то самое наложение, ради которого полосы и придуманы. Поэтому
## полоса считается занятой и тогда, когда её держит ещё не вышедшая заявка
func _free_exit_lane(squad_id: int, total: int, cols: int, spacing: float) -> int:
	var want: float = sqrt(float(maxi(total, 1))) * 0.5 * spacing + 1.0
	var n_l: int = exit_lanes(total, cols, spacing)
	for lane in range(n_l):
		if not _lane_busy(lane, total, cols, spacing, want):
			_lane_owner[lane] = squad_id
			return lane
	# Все полосы заняты — крутим счётчик по кругу, как и раньше
	var fallback: int = _exit_lane % n_l
	_exit_lane = (_exit_lane + 1) % n_l
	_lane_owner[fallback] = squad_id
	return fallback

## ── ЗАНЯТОСТЬ ПОЛОСЫ СЧИТАЕТСЯ ПО ТРЁМ ПРИЗНАКАМ, И НИ ОДИН НЕ ЛИШНИЙ ───────
## 1. ЗАЯВКА, КОТОРАЯ ЕЩЁ НЕ ВЫШЛА. Отряд заводится в реестре ПУСТЫМ, а бойцов
##    ему доставляют следующими кадрами (см. _drain_pending_spawns): второй
##    заказ того же кадра не нашёл бы на полосе ни души.
## 2. ПРОШЛЫЙ ХОЗЯИН, ЕЩЁ НЕ УШЁДШИЙ ОТ ДВЕРЕЙ. ГЕОМЕТРИЕЙ ЭТО НЕ УЗНАТЬ, и
##    первая версия правки на этом и споткнулась: отряд ВЫХОДИТ У ВОРОТ и лишь
##    потом идёт на своё место, а ворота у всех полос общие — по точке сбора
##    полоса выглядела свободной, пока свежий отряд ещё топтался в дверях.
##    Стенд поймал это немедленно (qa_spawnlane B1: разрыв между соседними
##    заказами 0.00 м). Чья полоса — знает только сам заказ, поэтому хозяин
##    ЗАПОМИНАЕТСЯ.
## 3. ПОСТОРОННИЙ НА МЕСТЕ СБОРА. Хозяина у полосы может не быть вовсе, а место
##    занимать чужой отряд, которого игрок туда привёл сам
func _lane_busy(lane: int, total: int, cols: int, spacing: float,
		want: float) -> bool:
	if _lane_claimed(lane):
		return true
	if _lane_held(lane, total, cols, spacing):
		return true
	return _lane_occupied(_lane_centre(lane, total, cols, spacing), want)

## Полоса → id отряда, который её занял последним
var _lane_owner: Dictionary = {}

## Топчется ли хозяин полосы всё ещё у дверей.
## СОСТАВ ЧИТАЕТСЯ НАПРЯМУЮ, а не через squad_members(): тот не читатель, он
## РАСПУСКАЕТ опустевший отряд прямо в геттере — а сюда мы приходим ровно тогда,
## когда отряд только заведён и ещё пуст (см. CLAUDE.md, раздел про марш)
func _lane_held(lane: int, total: int, cols: int, spacing: float) -> bool:
	var sid_v: Variant = _lane_owner.get(lane)
	if sid_v == null:
		return false
	var sq: Variant = GameManager.squads.get(int(sid_v))
	if sq == null:
		_lane_owner.erase(lane)
		return false
	var gate := _gate_position()
	# «Ушёл от дверей» — это дальше собственного места сбора и дальше шага
	# полосы: ближе он всё ещё мешает следующему заказу выйти
	var clear: float = SQUAD_EXIT_DISTANCE + _lane_step(total, cols, spacing)
	for m in ((sq as Dictionary)["members"] as Array):
		var u := m as Unit
		if u == null or not is_instance_valid(u) or u.is_dead():
			continue
		if u.global_position.distance_to(gate) <= clear:
			return true
	_lane_owner.erase(lane)
	return false

## Держит ли полосу заявка, которая ещё не вышла из дверей
func _lane_claimed(lane: int) -> bool:
	for job in _pending_spawns:
		var j: Dictionary = job
		# Заказ с назначенной точкой сбора полосу не занимает: он к ней и не
		# идёт (см. _spawn_one, ветка r_has)
		if bool(j.get("has_rally", false)):
			continue
		if int(j.get("lane", 0)) == lane:
			return true
	return false

## Стоит ли кто-то из своих на этом месте
func _lane_occupied(centre: Vector3, radius: float) -> bool:
	for n in GameManager.unit_grid.query_radius(centre, radius):
		var u := n as Unit
		if u != null and not u.is_dead() and u.faction == faction:
			return true
	return false

## Шаг между полосами. Считается по РЕАЛЬНОМУ пятну отряда, а не по ширине
## строя: 50 бойцов в 5 колонн формально занимают 1.75 м, но пока отряд идёт к
## точке сбора, он расплывается в пятно примерно √n × 0.7 м
func _lane_step(total: int, cols: int, spacing: float) -> float:
	var blob: float = sqrt(float(maxi(total, 1))) * 0.7
	return maxf(float(cols) * spacing, blob) + EXIT_LANE_GAP

## Точка на оси полосы, вынесенная от ворот вперёд на `forward` метров.
## forward = 0 — вход в полосу прямо в дверях, forward = SQUAD_EXIT_DISTANCE —
## куда встанет середина вышедшего отряда
func _lane_point(lane: int, forward: float, total: int, cols: int,
		spacing: float) -> Vector3:
	var exit_dir := spawn_offset
	exit_dir.y = 0.0
	if exit_dir.length() < 0.01:
		exit_dir = Vector3.BACK
	exit_dir = exit_dir.normalized()
	var side := Vector3(-exit_dir.z, 0.0, exit_dir.x)
	var sh: Vector2 = _lane_shift(lane, total, cols, spacing)
	return _gate_position() + exit_dir * (forward + sh.x) + side * sh.y

## ── ПОЛОСА УХОДИТ ВПЕРЁД РОВНО НАСТОЛЬКО ЖЕ, НАСКОЛЬКО ВБОК ────────────
## Смещение полосы от точки ворот: x — вперёд по фасаду, y — вбок. Считается
## ОДИН раз здесь и читается обоими концами: раскладкой заказа (_spawn_one) и
## проверкой занятости (_lane_centre). Разъехаться они не могут — та же
## причина, по которой одной функцией считается сам шаг полосы (_lane_step).
##
## ЖАЛОБА ВЛАДЕЛЬЦА (скриншот со стрелками): «юниты спавнятся далеко внизу
## справа по диагонали, а не прямо перед дверью». Воспроизведено числом
## (зонд qa_gate, блок «четыре заказа из барака»): четвёртый заказ вставал
## в 13.89 м ВБОК при 4.47 м вперёд, то есть под 72° к фасаду.
##
## ПРИЧИНА НЕ В ЗАНЯТОСТИ ПОЛОС — все четыре отряда стояли на своих местах
## честно. Веер РОС ТОЛЬКО ВБОК: вперёд у каждой полосы было одно и то же
## SQUAD_EXIT_DISTANCE = 4 м, а вбок прибавлялось по _lane_step (7.13 м у
## барака) — уже ПЕРВАЯ боковая полоса уходила вбок вдвое дальше, чем вперёд.
##
## Теперь полосы лежат КЛИНОМ В 45°: тот же шаг прибавляется и по фасаду, и
## ни одна полоса не оказывается сбоку дальше, чем впереди. «Перед воротами»
## выполняется ПО ПОСТРОЕНИЮ, а не подбором числа. Боковой разнос полос не
## тронут вовсе (его стережёт qa_spawnlane A1/A2/B1), а соседние заказы
## расходятся теперь ещё и по глубине.
## ── ПОЛОСЫ РАСХОДЯТСЯ ВГЛУБЬ, А НЕ ВБОК (заказ владельца, 31.08.2026) ────
## ЭТО РАЗВОРОТ, И ОН ТРЕТИЙ ПО СЧЁТУ У ОДНОЙ И ТОЙ ЖЕ ЖАЛОБЫ. История:
##   1. полосы расходились ЧИСТО ВБОК — четвёртый заказ вставал в 13.89 м
##      вбок при 4.47 м вперёд, под 72° к фасаду;
##   2. добавили тот же шаг вперёд — вышел клин в 45°, замер 37°;
##   3. владелец снова: «спавн со смещением по диагонали вправо-вниз, а не
##      ровно перед воротами». И он прав: даже под 37° второй заказ уходит
##      на СЕМЬ метров вбок (замер qa_gate), а четвёртый на четырнадцать —
##      это уже не «у дверей», это соседний двор.
##
## ПОЧЕМУ ВБОК ВООБЩЕ РАСХОДИЛИСЬ. Полосы заведены против ОДНОВРЕМЕННОГО
## найма: два заказа не должны встать друг на друга. Разносить их вбок надо
## было на ШИРИНУ отряда (у барака 7.13 м) — оттого и семь метров.
##
## ВГЛУБЬ ДЕШЕВЛЕ, И ЭТО АРИФМЕТИКА, А НЕ ВКУС. Разносить в глубину надо на
## ГЛУБИНУ отряда, а она у строя в пять колонн ВТРОЕ МЕНЬШЕ ширины: двадцать
## бойцов это 5 колонн по 4 шеренги. То есть очередь перед воротами и
## компактнее веера, и целиком укладывается в ту самую полосу перед дверью.
## Боковой составляющей нет вовсе — «перед воротами» выполняется по
## построению, а не подбором угла.
func _lane_shift(lane: int, total: int, cols: int, spacing: float) -> Vector2:
	return Vector2(float(lane) * _lane_depth_step(total, cols, spacing), 0.0)

## Шаг полос В ГЛУБИНУ: глубина строя плюс тот же просвет, что был у бокового
## шага. Считается ОДНОЙ функцией с тем местом, где полоса выбирается, — иначе
## проверка занятости судила бы об одних полосах, а отряд выходил на другие
## (та же причина, что у _lane_step)
## ── РЯДЫ ПЛОЩАДКИ УКЛАДЫВАЮТСЯ В ZONE_DEPTH (10.09.2026) ───────────────────
## Прежний шаг «не теснее бокового 7.13 м» уводил пятый заказ на тридцать
## метров от ворот; владелец попросил площадку в 18 м вплотную к зданию.
## Сколько рядов помещается — считается от глубины СТРОЯ: сколько отрядов
## этого размера встанут друг за другом с просветом EXIT_LANE_GAP. Потолок —
## EXIT_LANES (его читают стенды), пол — два ряда, чтобы одновременные заказы
## всё ещё расходились. Ряды растягиваются на всю глубину площадки: у мелкого
## отряда шаг больше просвета, у крупного — ровно просвет
func exit_lanes(total: int, cols: int, spacing: float) -> int:
	var rows: int = int(ceil(float(maxi(total, 1)) / float(maxi(cols, 1))))
	var own: float = float(rows) * spacing
	var fit: int = int(floor((ZONE_DEPTH - SQUAD_EXIT_DISTANCE - own) / (own + EXIT_LANE_GAP))) + 1
	return clampi(fit, 2, EXIT_LANES)

func _lane_depth_step(total: int, cols: int, spacing: float) -> float:
	var rows: int = int(ceil(float(maxi(total, 1)) / float(maxi(cols, 1))))
	var own: float = float(rows) * spacing
	var n_l: int = exit_lanes(total, cols, spacing)
	var span: float = ZONE_DEPTH - SQUAD_EXIT_DISTANCE - own
	return maxf(own + EXIT_LANE_GAP, span / float(maxi(n_l - 1, 1)))

## Куда встанет середина отряда, вышедшего на этой полосе
func _lane_centre(lane: int, total: int, cols: int, spacing: float) -> Vector3:
	return _lane_point(lane, SQUAD_EXIT_DISTANCE, total, cols, spacing)

# ── ТОЧКА СБОРА ──────────────────────────────────────────────────────────────
# Игрок выделяет постройку и ПКМ по карте назначает, куда идут новые отряды
# (см. SelectionManager._try_set_rally). Пока точка не задана, отряд, как и
# раньше, отходит от ворот на SQUAD_EXIT_DISTANCE и встаёт у дверей.
# Строй при этом СОХРАНЯЕТСЯ: к точке сбора едет то же смещение бойца в строю,
# что и к воротам, — иначе отряд приходил бы на точку кучей.
var rally_point: Vector3 = Vector3.ZERO
var has_rally: bool = false

## Флажок точки сбора на земле. Видно, только пока здание выделено
var _rally_marker: Node3D = null

# ── РАЗМЕРЫ МАРКЕРА ТОЧКИ СБОРА ──────────────────────────────────────────────
# Заказ владельца: флаг вдвое меньше, тёмно-красный, с раздвоенным язычком;
# кольцо — тонкое и аккуратное. Все числа ниже — ровно половина прежних, так что
# «на 50%» здесь буквально: древко 2.6 → 1.3, полотнище 1.1×0.7 → 0.55×0.35.
const RALLY_POLE_H    := 1.30
const RALLY_POLE_R    := 0.0275
const RALLY_FLAG_W    := 0.55
## Шаг россыпи одиночных агентов (рабочих) при выходе из здания, метры.
## Выведен из строевого интервала: плотнее — слипнутся, шире — расползутся
const SINGLE_AGENT_SPREAD := 0.7    # 0.9 → 0.7 (10.09.2026): россыпь теснее, у стены

const RALLY_FLAG_H    := 0.35
## Глубина выреза «ласточкина хвоста» в долях ширины полотнища
const RALLY_FLAG_NOTCH := 0.38
## Кольцо: радиус тоже вдвое меньше прежнего (было 0.9-1.15), а ЛИНИЯ намеренно
## тонкая — 4 см против прежних 25. Толстый обод на земле читался как блин
const RALLY_RING_R    := 0.54
const RALLY_RING_W    := 0.04
const RALLY_DARK_RED  := Color(0.52, 0.07, 0.09)
## Кольцо чуть светлее полотнища: тем же тоном тонкая линия по траве не читается
const RALLY_RING_COLOR := Color(0.74, 0.15, 0.15, 0.85)

## ВЫМПЕЛ С РАЗДВОЕННЫМ ЯЗЫЧКОМ (swallowtail). QuadMesh такую форму не даёт в
## принципе, поэтому полотнище собирается вручную из трёх треугольников:
## прямоугольник, у которого со стороны развевания вырезан клин.
##
##   (0,+h)┌──────────────┐(w,+h)
##         │           ╱
##         │      (w-n,0)      ← вершина выреза
##         │           ╲
##   (0,-h)└──────────────┘(w,-h)
##
## Начало координат — НА ДРЕВКЕ (x = 0), полотнище уходит в +X. Смещение вбок
## вшито прямо в вершины, а не задано center_offset, как было у квада: у
## произвольного ArrayMesh такого поля нет, зато локальные координаты
## разворачиваются билбордом точно так же — полотнище остаётся у древка с любого
## ракурса камеры и не разрезается непрозрачным цилиндром пополам
func _build_rally_flag_mesh() -> ArrayMesh:
	var w: float = RALLY_FLAG_W
	var h: float = RALLY_FLAG_H * 0.5
	var n: float = RALLY_FLAG_W * RALLY_FLAG_NOTCH
	var v := PackedVector3Array([
		# верхняя половина: древко-верх, вершина выреза, край-верх
		Vector3(0.0, h, 0.0), Vector3(w - n, 0.0, 0.0), Vector3(w, h, 0.0),
		# нижняя половина
		Vector3(0.0, -h, 0.0), Vector3(w, -h, 0.0), Vector3(w - n, 0.0, 0.0),
		# перемычка у древка
		Vector3(0.0, h, 0.0), Vector3(0.0, -h, 0.0), Vector3(w - n, 0.0, 0.0),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Построить маркер: древко + вымпел + кольцо на земле. Всё процедурно —
## отдельной картинки под это в паке нет
func _build_rally_marker() -> Node3D:
	var root := Node3D.new()
	root.name = "RallyMarker"
	# Кольцо на земле: видно, даже если флажок заслонён деревом
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = RALLY_RING_R - RALLY_RING_W * 0.5
	tor.outer_radius = RALLY_RING_R + RALLY_RING_W * 0.5
	ring.mesh = tor
	var rm := StandardMaterial3D.new()
	rm.albedo_color   = RALLY_RING_COLOR
	rm.shading_mode   = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency   = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rm
	ring.position.y = 0.06
	root.add_child(ring)
	# Древко
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = RALLY_POLE_R
	cyl.bottom_radius = RALLY_POLE_R
	cyl.height = RALLY_POLE_H
	pole.mesh = cyl
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.36, 0.26, 0.14)
	pole.material_override = pm
	pole.position.y = RALLY_POLE_H * 0.5
	root.add_child(pole)
	# Полотнище: билборд, чтобы вымпел был виден с любого ракурса
	var flag := MeshInstance3D.new()
	flag.mesh = _build_rally_flag_mesh()
	var fm := StandardMaterial3D.new()
	fm.albedo_color    = RALLY_DARK_RED
	fm.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode  = BaseMaterial3D.BILLBOARD_FIXED_Y
	fm.cull_mode       = BaseMaterial3D.CULL_DISABLED
	flag.material_override = fm
	# Полотнище висит у верхушки древка: его центр по высоте на пол-полотнища
	# ниже среза, иначе верхний угол торчит над палкой
	flag.position = Vector3(0.0, RALLY_POLE_H - RALLY_FLAG_H * 0.5, 0.0)
	root.add_child(flag)
	return root

## Показать/спрятать флажок. Зовётся из set_selected: маркер нужен игроку
## ровно тогда, когда он смотрит на это здание
## Куда пойдут новые отряды: назначенная точка сбора, а без неё — середина
## площадки перед воротами (rally_zone). Маркер показывает ИМЕННО это
func effective_rally_point() -> Vector3:
	if has_rally:
		return rally_point
	var z: Dictionary = rally_zone()
	var c: Vector3 = z["centre"]
	return Vector3(c.x, GameManager.get_terrain_height(c.x, c.z), c.z)

## ── МАРКЕР ТОЧКИ СБОРА ВИДЕН У ЛЮБОГО ВЫДЕЛЕННОГО ЗДАНИЯ (спринт 19) ──────
## Заказ владельца: при выделении производственной постройки на карте всегда
## стоит маркер её текущей точки сбора — и назначенной, и умолчательной
## (площадка перед воротами). Прежде без назначенной точки маркера не было
func _refresh_rally_marker() -> void:
	if not _rally_visible and not has_rally:
		if _rally_marker != null and is_instance_valid(_rally_marker):
			_rally_marker.queue_free()
		_rally_marker = null
		return
	if squad_size <= 1 and not has_rally:
		return    # у здания без отрядов (рудник, дом) площадки нет
	if _rally_marker == null or not is_instance_valid(_rally_marker):
		_rally_marker = _build_rally_marker()
		# Маркер живёт в МИРЕ, а не под зданием: иначе он ездил бы вместе с
		# ним и наследовал его масштаб
		var host: Node = get_parent()
		if host == null:
			host = self
		host.add_child(_rally_marker)
	_rally_marker.global_position = effective_rally_point()
	_rally_marker.visible = _rally_visible

## Выделено ли здание прямо сейчас
var _rally_visible: bool = false

## Назначить точку сбора. Y берётся с рельефа
func set_rally_point(pos: Vector3) -> void:
	# Сетевой клиент: флажок ставится и здесь (картинка), а сбор ведёт хост
	GameManager.net_cmd("rally", {"b": self, "pos": pos})
	# ТОЧКА СБОРА ЗАЖИМАЕТСЯ В ГРАНИЦЫ МИРА. Сюда приходит СЫРАЯ точка земли из
	# SelectionManager._handle_right_click: клик мимо карты даёт пересечение
	# луча с плоскостью y=0 за краем поля (сотни метров в черноте). Слоты строя
	# считаются ОТ этой точки, и весь выходящий отряд схлопывался в один угол
	# карты — приказ каждого бойца зажимался в одно и то же место
	var c: Vector2 = GameManager.clamp_to_map(pos.x, pos.z)
	rally_point = Vector3(c.x, GameManager.get_terrain_height(c.x, c.y), c.y)
	has_rally = true
	_refresh_rally_marker()

## Снять точку сбора — отряды снова остаются у дверей
func clear_rally_point() -> void:
	has_rally = false
	rally_point = Vector3.ZERO
	_refresh_rally_marker()

## r_has/r_pos — ТОЧКА СБОРА, СНЯТАЯ НА МОМЕНТ ЗАПУСКА ЗАКАЗА (см. _process).
## Живые поля has_rally/rally_point здесь читать нельзя: заказ выходит несколько
## кадров, и перестановка флажка посреди найма рвала отряд на две половины
func _spawn_one(unit_name: String, idx: int, cols: int = -1, spacing: float = -1.0,
		squad_id: int = 0, lane: int = 0, total: int = 1,
		r_has: bool = false, r_pos: Vector3 = Vector3.ZERO,
		r_spot: Vector3 = Vector3.INF) -> void:
	# Сцена уже в памяти (см. PRELOAD_SCENES) — instantiate() без чтения диска.
	# Спрайт-шиты юнита тоже кэшированы (SpriteSheetParser._frames_cache),
	# поэтому _ready() второго и последующих бойцов диск не трогает.
	var scene: PackedScene = PRELOAD_SCENES.get(unit_name)
	if scene == null:
		# МЯГКИЙ ПРОПУСК, А НЕ ОШИБКА. Заказ уже оплачен и снят с очереди, так
		# что валиться здесь бессмысленно — бойца всё равно не будет. Жалуемся
		# ОДИН РАЗ на тип: заказ выходит по бойцу за раз, и push_error на
		# каждого забивал консоль десятками одинаковых строк.
		# Чтобы сюда вообще не попадать, найм такого бойца не предлагается —
		# см. can_spawn() и его проверку в очереди заказов
		if not _missing_warned.has(unit_name):
			_missing_warned[unit_name] = true
			push_warning("Building: нет сцены для юнита '%s' — заказ пропущен"
				% unit_name)
		return
	var unit: Unit = scene.instantiate()

	if unit == null:
		push_error("Building._spawn_one: %s.new() returned null!" % unit_name)
		return

	unit.faction = faction
	var parent := get_parent()
	if parent == null:
		push_error("Building._spawn_one: get_parent() is null — building not in scene tree?")
		unit.queue_free()
		return
	if cols <= 0:
		cols = squad_cols
	if spacing < 0.0:
		spacing = squad_spacing
	# Сетка появления разрежена (ТЗ 19.09.2026-2, п. 2); широкий фронт по роду
	# войск (ТЗ 11.11.2026) — тот же множитель, что у разметки приказа
	spacing = spawn_spacing(spacing) * _UCfgB.formation_spacing_mult(unit_name)
	# КВАДРАТ, А НЕ ПОЛОСА. Число колонн из конфига прибито к 5 независимо от
	# размера заказа: отряд в 10 лучников выходил строем 5×2 — широкой лентой,
	# а не «кирпичом». Ровный квадрат читается как строй с любого ракурса и
	# ведёт себя предсказуемо при смыкании рядов
	cols = square_cols(total, cols)
	var gate := _gate_position()
	# ── ОДИНОЧКИ НЕ СТРОЯТСЯ ШЕРЕНГОЙ ──────────────────────────────────────
	# Вопрос владельца: «почему рабочие вообще имеют логику отрядного
	# построения?». Отряд у рабочего — УЧЁТНАЯ единица (иначе его не выделить и
	# не посчитать в панели), а вот боевая раскладка ему досталась просто
	# потому, что здесь спрашивали squad_id и никогда — что это за отряд.
	# Отсюда и «рабочие выстраиваются в боевую шеренгу через полкарты».
	#
	# Одиночкам раскладку заменяем россыпью по спирали золотого угла вокруг
	# точки сбора: плотно, без шеренг и без полос выхода
	var single: bool = squad_id > 0 and GameManager.squad_is_single_agent(squad_id)
	var col      := idx % cols
	var row      := idx / cols
	if single:
		col = 0
		row = 0
	# Ряд в строю: копейщики первых двух шеренг выходят с копьями наперевес
	unit.formation_row = row
	var offset_x := (col - (cols - 1) * 0.5) * spacing
	if single:
		# Спираль золотого угла: равномерное заполнение диска при любом числе
		var ang: float = TAU * 0.381966 * float(idx)
		var rr: float = SINGLE_AGENT_SPREAD * sqrt(float(idx))
		offset_x = cos(ang) * rr
	# ── ГЛУБИНА СЧИТАЕТСЯ ОТ ДАЛЬНЕЙ ШЕРЕНГИ, А НЕ ОТ ВОРОТ ─────────────────
	# Отряд выходит шеренга за шеренгой (см. _drain_pending_spawns), и раньше
	# шеренга, вышедшая ПЕРВОЙ, вставала БЛИЖЕ всех к воротам. Каждая следующая
	# была обязана пройти сквозь уже стоящих, чтобы попасть глубже в поле, —
	# отряд буквально выворачивался наизнанку, а последняя вышедшая шеренга
	# оказывалась впереди строя. Это и есть жалоба «первая шеренга проходит
	# сквозь весь отряд и становится последней».
	#
	# Теперь наоборот: первым вышедшим достаётся САМОЕ ДАЛЬНЕЕ место, и они
	# идут туда по пустой земле. Каждая следующая шеренга останавливается ближе
	# предыдущей, никого не пересекая. Порядок шеренг в строю при этом прежний
	# (formation_row не меняется): первым вышел — первым и стоит
	var rows_total: int = int(ceil(float(maxi(total, 1)) / float(cols)))
	var offset_z: float = float(rows_total - 1 - row) * spacing
	if single:
		# Вторая координата той же спирали (см. offset_x выше)
		var ang2: float = TAU * 0.381966 * float(idx)
		offset_z = sin(ang2) * SINGLE_AGENT_SPREAD * sqrt(float(idx))
	# Направление выхода задаётся spawn_offset здания (ворота), нормируется
	var exit_dir := spawn_offset
	exit_dir.y = 0.0
	if exit_dir.length() < 0.01:
		exit_dir = Vector3.BACK
	exit_dir = exit_dir.normalized()
	var side := Vector3(-exit_dir.z, 0.0, exit_dir.x)
	# ПОЛОСА ЭТОГО ОТРЯДА. Чередуем стороны от оси ворот: 0, +1, −1, +2, −2 …
	# так соседние отряды расходятся веером, а не встают друг другу в спину.
	#
	# Шаг полосы — ОДНОЙ ФУНКЦИЕЙ с тем местом, где полоса ВЫБИРАЕТСЯ
	# (см. _lane_step): считай его здесь по-своему, и проверка занятости судила
	# бы об одних полосах, а отряд выходил бы на другие
	var lane_sh: Vector2 = _lane_shift(lane, total, cols, spacing)
	# Точка сбора отряда: ОТ ворот на SQUAD_EXIT_DISTANCE, строй сохраняется
	# Полосы выхода разводят ОТРЯДЫ, чтобы они не толкались в дверях. Одиночкам
	# полоса не нужна: они и так расходятся спиралью
	if single:
		lane_sh = Vector2.ZERO
	var out_dist: float = SINGLE_AGENT_EXIT_DISTANCE if single else SQUAD_EXIT_DISTANCE
	var rally: Vector3 = gate + exit_dir * (out_dist + lane_sh.x + offset_z) \
		+ side * (offset_x + lane_sh.y)
	# Место на ПЛОЩАДКЕ — по рядам полос, независимо от флажка (хак №3)
	var zone_pos: Vector3 = rally
	var zxz: Vector2 = GameManager.clamp_to_map(zone_pos.x, zone_pos.z)
	zone_pos.x = zxz.x
	zone_pos.z = zxz.y
	# НАЗНАЧЕННАЯ ИГРОКОМ ТОЧКА СБОРА перебивает место у дверей. Смещение бойца
	# в строю переносится как есть, а направление взгляда считается от ворот
	# к точке — отряд приходит туда единым фронтом, а не толпой
	if r_has:
		# ── БЛОК НЕ РАЗВОРАЧИВАЕТСЯ НА ТОЧКУ СБОРА (спринт 19, письмо 9) ──
		# Прежде оси блока брались по курсу «ворота → точка сбора»: при
		# диагональной точке отряд выходил ромбом, повёрнутым на 45°, и под
		# камерой читался как «два треугольника» (скриншоты владельца). Оси
		# блока — оси фасада здания, как и без точки сбора: плотный
		# прямоугольник по экрану; к точке он идёт целиком, не меняя формы
		pass
		# ПОЛОСА ВЫХОДА К НАЗНАЧЕННОЙ ТОЧКЕ НЕ ПРИБАВЛЯЕТСЯ. Полосы разводят
		# отряды, выходящие из ОДНИХ ворот, чтобы они не толкались в дверях —
		# у ворот это нужно. Но игрок указал КОНКРЕТНОЕ место, и сдвигать
		# отряд от флажка нельзя: счётчик полос только растёт, поэтому второй
		# заказ приходил в 5.4 м сбоку, третий ещё дальше, и так без предела
		# (замер qa_rally2, F8). К флажку идут все — строем, но в одну точку.
		#
		# ── НО НЕ НА ГОЛОВЫ ТЕМ, КТО УЖЕ ТАМ СТОИТ ─────────────────────────
		# Жалоба владельца: новобранцы идут на точку сбора, где уже стоят
		# войска, и отряды накладываются. Флажок один, а отрядов к нему приходит
		# сколько угодно — сдвигать надо не флажок, а МЕСТО отряда возле него
		# (см. GameManager.free_squad_spot). Габарит передаём заказанный, а не
		# наличный: отряд ещё выходит по одному, и по наличному составу каждый
		# следующий боец получал бы своё место
		# МЕСТО УЖЕ ПОСЧИТАНО — ОДИН РАЗ НА ЗАКАЗ, в queue-ветке _process.
		# Здесь его только ЧИТАЮТ: считать свободное место на КАЖДОГО бойца
		# значит получить разные ответы для разных шеренг одного и того же
		# отряда — точно та же беда, что уже ловилась на самой точке флажка
		# (qa_rally2 F4). Запасной ответ — сама точка: так зовёт стенд,
		# собравший _spawn_one напрямую
		var want_c: Vector3 = r_spot if r_spot.x != INF else r_pos
		rally = want_c + exit_dir * offset_z + side * offset_x
	# СТРАХОВКА ОТ ТОЧКИ СБОРА ЗА КРАЕМ МИРА. Полосы теперь ограничены, но барак
	# может стоять вплотную к краю карты, а игрок — поставить флажок куда угодно.
	# Приказ за границу боец всё равно не выполнит (шаг упирается в map_lim), и
	# отряд остался бы вечно «идущим» в стену вместо того, чтобы встать строем
	var rally_xz := GameManager.clamp_to_map(rally.x, rally.z)
	rally.x = rally_xz.x
	rally.z = rally_xz.y
	# Вход в дерево — отложенно (вне текущего кадра), позиция и приказ следом:
	# отложенные вызовы выполняются в порядке постановки, так что к моменту
	# _place_spawned юнит уже в дереве и global_position корректен
	if squad_id > 0 and not single:
		if not _spawn_slots.has(squad_id):
			_spawn_slots[squad_id] = []
		(_spawn_slots[squad_id] as Array).append(GameManager.land_target(zone_pos))
	parent.call_deferred("add_child", unit)
	call_deferred("_place_spawned", unit, gate, rally, squad_id, exit_dir, zone_pos)

## ── ПЛОЩАДКА СБОРА (хак №3, 09.09.2026) ──────────────────────────────────
## Боец появляется СРАЗУ НА СВОЁМ МЕСТЕ в прямоугольнике перед воротами, а не
## в самих воротах с последующим маршем к месту: очередь в проёме, разбор
## наложения у дверей и толчея двух заказов исчезают по построению. Полосы
## выхода остались РЯДАМИ площадки (см. _free_exit_lane): каждому заказу —
## свой свободный ряд, ближний к воротам. С назначенной точкой сбора отряд
## тоже собирается на площадке и оттуда идёт к флажку строем.
## Разворот прежнего заказа «бойцы появляются у ворот и выходят шеренгами»
## (qa_spawnlane C1 переписан на «появляются на площадке»)
const SPAWN_ON_ZONE := true

func _place_spawned(unit: Unit, gate: Vector3, rally: Vector3,
		squad_id: int = 0, exit_dir: Vector3 = Vector3.ZERO,
		zone_pos: Vector3 = Vector3.INF) -> void:
	if unit == null or not is_instance_valid(unit) or not unit.is_inside_tree():
		return
	if SPAWN_ON_ZONE and zone_pos.x != INF:
		unit.global_position = Vector3(zone_pos.x,
			GameManager.get_terrain_height(zone_pos.x, zone_pos.z), zone_pos.z)
		unit.sync_row()
	else:
		unit.global_position = gate
	if squad_id > 0:
		GameManager.add_to_squad(squad_id, unit)
		# Ранг элиты выдаётся, КОГДА В ОТРЯДЕ ПОЯВИЛСЯ ПЕРВЫЙ БОЕЦ (разбор — у
		# записи намерения в очереди найма). Ключ снимается сразу: раздача одна
		var sqr: Variant = GameManager.squads.get(squad_id)
		if sqr != null and (sqr as Dictionary).has("keep_vet_pending"):
			var kvp: int = int((sqr as Dictionary)["keep_vet_pending"])
			(sqr as Dictionary).erase("keep_vet_pending")
			if GameManager.main != null \
				and GameManager.main.has_method("grant_squad_veterancy"):
				GameManager.main.grant_squad_veterancy(squad_id, kvp,
					kvp * _UCfgB.KEEP_WARRIOR_PICKS_PER_VET, [])
	# Новобранец БЕЖИТ на точку сбора (ТЗ 29.09.2026, второе письмо, п. 2):
	# бег снимается сам по прибытии (Unit._set_sprinting)
	unit.command_move(rally, false, exit_dir, false, false, true)
	if not unit.sprinting:
		unit._set_sprinting(true)

## Прямоугольник площадки: центр, ось вперёд, ось вбок, полуширина, полуглубина.
## Считается по уставному отряду здания и покрывает все EXIT_LANES рядов
func rally_zone() -> Dictionary:
	var total: int = maxi(squad_size, 1)
	var cols: int = square_cols(total, squad_cols)
	# Площадка — под самый широкий род, который здание нанимает (ТЗ 11.11.2026)
	var spacing: float = spawn_spacing(squad_spacing) * _UCfgB.building_spacing_mult(building_id)
	# ВОРОТА — ПЕРВЫМИ: _gate_position() лениво ставит фасад (_face_front) и
	# переписывает spawn_offset; читать его ДО этого значит взять начальное
	# (3, 0, 0) и развернуть площадку вбок (поймал qa_rally_zone A4)
	var gate: Vector3 = _gate_position()
	var dir: Vector3 = spawn_offset
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.BACK
	var side := Vector3(-dir.z, 0.0, dir.x)
	var rows: int = int(ceil(float(total) / float(cols)))
	var own: float = float(rows) * spacing
	var step: float = _lane_depth_step(total, cols, spacing)
	var near: float = SQUAD_EXIT_DISTANCE - spacing * 0.5
	var far: float = SQUAD_EXIT_DISTANCE + float(exit_lanes(total, cols, spacing) - 1) * step + own + spacing * 0.5
	var half_w: float = maxf(float(cols) * spacing * 0.5, _lane_step(total, cols, spacing) * 0.5) + spacing * 0.5
	return {
		"centre": gate + dir * ((near + far) * 0.5),
		"dir": dir, "side": side,
		"half_w": half_w, "half_d": (far - near) * 0.5,
	}

## Лежит ли точка на площадке (в плане)
func in_rally_zone(p: Vector3, slack: float = 0.3) -> bool:
	var z: Dictionary = rally_zone()
	var c: Vector3 = z["centre"]
	var d: Vector3 = p - c
	var along: float = d.x * (z["dir"] as Vector3).x + d.z * (z["dir"] as Vector3).z
	var across: float = d.x * (z["side"] as Vector3).x + d.z * (z["side"] as Vector3).z
	return absf(along) <= float(z["half_d"]) + slack and absf(across) <= float(z["half_w"]) + slack

## Рисунок площадки на земле — только у выделенного здания (как флажок)
var _zone_marker: MeshInstance3D = null
const ZONE_COLOR := Color(0.93, 0.80, 0.30, 1.0)
const ZONE_LINE_W := 0.12
## РАМКА СКРЫТА (заказ 10.09.2026 по скриншоту: «жёлтую зону убрать совсем»).
## Геометрия площадки и спавн на ней остались, рисунок на земле — нет.
## Ручка оставлена: механизм рамки по рельефу проверен и может понадобиться
const ZONE_MARKER_SHOWN := false

func _refresh_zone_marker() -> void:
	if not ZONE_MARKER_SHOWN or not _rally_visible or squad_size <= 1 or not SPAWN_ON_ZONE:
		if _zone_marker != null and is_instance_valid(_zone_marker):
			_zone_marker.visible = false
		return
	var z: Dictionary = rally_zone()
	if _zone_marker == null or not is_instance_valid(_zone_marker):
		_zone_marker = MeshInstance3D.new()
		_zone_marker.name = "RallyZone"
		var m := StandardMaterial3D.new()
		m.albedo_color = ZONE_COLOR
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_zone_marker.material_override = m
		var host: Node = get_parent()
		if host == null:
			host = self
		host.add_child(_zone_marker)
	# ── РАМКА, А НЕ ЗАЛИВКА ────────────────────────────────────────────────
	# Прозрачная заливка в GL Compatibility гасила под собой спрайты бойцов
	# (снимок qa_rally_zone/Shot: два отряда пропали целиком), а плоский квад
	# на волнистом рельефе тонул в грунте. Четыре НЕПРОЗРАЧНЫЕ полосы по
	# краям, вершины — по рельефу: под ногами бойцов рамки нет вовсе
	var c: Vector3 = z["centre"]
	var dir: Vector3 = z["dir"]
	var side: Vector3 = z["side"]
	var hw: float = float(z["half_w"])
	var hd: float = float(z["half_d"])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# полоса: от a до b вдоль оси u, ширина ZONE_LINE_W поперёк оси v
	var strips: Array = [
		[dir, side, -hd, hd, -hw], [dir, side, -hd, hd, hw],
		[side, dir, -hw, hw, -hd], [side, dir, -hw, hw, hd]]
	for sdef in strips:
		var u: Vector3 = sdef[0]
		var v: Vector3 = sdef[1]
		var t0: float = float(sdef[2])
		var t1: float = float(sdef[3])
		var off: float = float(sdef[4])
		var n: int = maxi(int(ceil((t1 - t0) / 2.0)), 1)
		for k in range(n):
			var a0: float = t0 + (t1 - t0) * float(k) / float(n)
			var a1: float = t0 + (t1 - t0) * float(k + 1) / float(n)
			var pts: Array = [
				c + u * a0 + v * (off - ZONE_LINE_W), c + u * a1 + v * (off - ZONE_LINE_W),
				c + u * a1 + v * (off + ZONE_LINE_W), c + u * a0 + v * (off + ZONE_LINE_W)]
			for idx in [0, 1, 2, 0, 2, 3]:
				var q: Vector3 = pts[idx]
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(q.x, GameManager.get_terrain_height(q.x, q.z) + 0.05, q.z))
	_zone_marker.mesh = st.commit()
	_zone_marker.global_transform = Transform3D.IDENTITY
	_zone_marker.visible = true

func _die() -> void:
	if _dead:
		return
	_dead = true
	# Заявки, не вышедшие на карту, уносят с собой свои ещё пустые записи
	# реестра (squad_keep_unborn держит их до первого бойца)
	var unborn: Dictionary = {}
	for job in _pending_spawns:
		var sid: int = int((job as Dictionary).get("squad", 0))
		if sid > 0 and GameManager.squads.has(sid) \
				and (GameManager.squads[sid]["members"] as Array).is_empty():
			unborn[sid] = true
	_pending_spawns.clear()
	for sid in unborn:
		GameManager._disband_squad(int(sid))
	_drop_obstacle()
	died.emit(self)
	# Обрушение (пакет 27.11.2026): звук играет пул AudioManager, а не узел
	# здания — queue_free его не обрывает
	if _OptSpawn.sound_pack_1127 and not is_in_group("construction_sites"):
		AudioManager.play_3d("bld_collapse", global_position)
	spawn_ruin()
	queue_free()

# ─────────────────────────────────────────────────────────────────────────────
# РУИНЫ НА МЕСТЕ СНЕСЁННОЙ ПОСТРОЙКИ
#
# Замок оставляет Castle_Destroyed, всё остальное — House_Destroyed
# (game_settings.PROCESS_SPRITES). Руина — ЧИСТО ДЕКОРАЦИЯ: обычный Node3D со
# спрайтом, без коллизии, без групп зданий и без здоровья. Это принципиально:
# попади она хоть в одну группу, её начали бы считать и проверка победы, и ИИ,
# и клик мышью — «неубиваемое здание» на пустом месте.
#
# Ставится в момент смерти, до queue_free(): дети умирающего узла уходят вместе
# с ним, поэтому руина цепляется к РОДИТЕЛЮ, а не к себе.
# ─────────────────────────────────────────────────────────────────────────────
## ── РУИНА ГРЕЕТСЯ ПРИ ПОСТРОЙКЕ, А НЕ ПРИ ОБРУШЕНИИ (ТЗ 17.12.2026, п. 3) ───
## Зонд qa_tz1217/Hut: первый снос хижины стоил 5.5 мс против 0.35 у следующих —
## картинка пепелища читалась с диска и её непрозрачная рамка считалась по
## пикселям (BillboardUtil.opaque_rect) прямо в кадре боя. Теперь это делает
## появление первой постройки рода; ссылка держит текстуру в кэше. Ручка ruin_prewarm
static var _ruin_keep: Dictionary = {}
static var ruin_prewarms: int = 0

func _ruin_prewarm() -> void:
	if _dead or building_id.is_empty() or is_in_group("construction_sites"):
		return
	var path: String = ruin_sprite_override()
	if path.is_empty():
		path = GameManager.ruin_sprite_path(faction, building_id)
	if path.is_empty() or _ruin_keep.has(path) or not ResourceLoader.exists(path):
		return
	var tex := load(path) as Texture2D
	if tex == null:
		return
	_ruin_keep[path] = tex
	_BBUtil.opaque_rect(tex)
	ruin_prewarms += 1

func spawn_ruin() -> Node3D:
	var parent := get_parent()
	if parent == null or building_id.is_empty():
		return null
	var path: String = ruin_sprite_override()
	if path.is_empty():
		path = GameManager.ruin_sprite_path(faction, building_id)
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	# РУИНА — ТЕЛО ТОЛЬКО РАДИ ПКМ, И НА ОТДЕЛЬНОМ СЛОЕ.
	# Группы зданий и здоровье ей по-прежнему не положены (см. шапку): для
	# проверки победы, ИИ и левого клика её не существует. Но по ней должен
	# работать приказ «отстроить заново», а приказы в проекте адресуются лучом,
	# поэтому нужен коллайдер. Слой LAYER_RUINS в маску левого клика не входит,
	# так что выделить руину нельзя и луч, ищущий постройки, её не замечает.
	# collision_mask = 0 — общее правило проекта, ни с чем она не сталкивается
	var ruin := StaticBody3D.new()
	ruin.name = "Ruin_" + building_id
	ruin.collision_layer = Constants.LAYER_RUINS
	ruin.collision_mask  = 0
	ruin.add_to_group("ruins")
	# Что и чьё тут стояло — чтобы стройплощадка встала ровно та же
	ruin.set_meta("ruin_building_id", building_id)
	ruin.set_meta("ruin_faction", faction)
	ruin.set_meta("ruin_size", build_size)
	ruin.set_meta("ruin_any_faction", ruin_any_faction())
	var quad := QuadMesh.new()
	quad.size = sprite_quad_size(tex, build_size) * ruin_scale()
	var rmat: ShaderMaterial = _BBUtil.make_static_material(tex, ruin_tint())
	# ── БОЕЦ РИСУЕТСЯ ПОВЕРХ ПЕПЕЛИЩА (10.09.2026, пересмотр спринта 15) ──
	# ОТХОДА ОТ КАМЕРЫ ЗДЕСЬ БОЛЬШЕ НЕТ, И ЭТО ИСПРАВЛЕНИЕ, А НЕ ОТКАТ.
	# Стояла половина нарисованной высоты — у башни это 3.7 м, то есть нижние
	# 3.7 экранных метра руины прятал под собой ГРУНТ (разбор цены —
	# VegetationRenderer.DEPTH_PUSH_HEIGHTS). Поймано спринтом 15 на дереве,
	# где отход был полным и рисунок пропал целиком; у руины та же поломка
	# просто не была видна — оконного снимка руины в проекте не было.
	# Порядок держат две честные вещи: глубина руины берётся у её точки на
	# земле (ground_depth в cyl_billboard), а боец приподнят к камере
	# (mm_unit_sprite, depth_lift)
	quad.material = rmat
	var mi := MeshInstance3D.new()
	mi.name = "RuinSprite"
	mi.mesh = quad
	mi.position.y = quad.size.y * 0.5
	# Руина лежит там же, где стоял рисунок здания (сдвиг к камере, ТЗ 12.10.2026)
	mi.position.z = _draw_z
	# …но глубину пепелище берёт у ЦЕНТРА зоны, а не у сдвинутого рисунка:
	# руина — декор под ногами, боец на ней рисуется поверх (qa_visual_smoke
	# «Копейщик на руине»); со сдвигом точка глубины ушла к камере на _draw_z
	# ── ГЛУБИНА ПО ГРУНТУ ПОД КАЖДЫМ ПИКСЕЛЕМ (ТЗ 03.11.2026, п. 1) ─────────
	# Якорь глубины в центре зоны срезал низ рисунка горизонтальной чертой:
	# грунт перед центром ближе к камере и закрывал всё, что нарисовано ниже
	# экранной точки центра (разбор — ground_decal в cyl_billboard). Плоскость
	# земли — высота основания постройки
	rmat.set_shader_parameter("ground_decal", 1.0)
	rmat.set_shader_parameter("depth_anchor_on", 1.0)
	# ── ПЛОСКОСТЬ — ПО ВЫСШЕЙ ТОЧКЕ ГРУНТА ПОД РИСУНКОМ (ТЗ 13.11.2026, ночь) ──
	# Хижины орды стоят на НЕвыровненной земле (площадку под ними не
	# разглаживают, как под замком): грунт под пепелищем гуляет на 0.1-0.3 м,
	# и треугольники рельефа выше плоскости основания срезали руину косыми
	# клиньями («разрушенный домик сильно обрезан»). Плоскость берётся по
	# самой высокой точке грунта в пятне рисунка, подъём к камере — с запасом
	var anchor: Vector3 = global_position
	var hx: float = quad.size.x * 0.5
	var top_y: float = anchor.y
	for ix in range(-2, 3):
		for iz in range(-2, 3):
			var sx: float = anchor.x + hx * float(ix) * 0.5
			var sz: float = anchor.z + _draw_z + hx * float(iz) * 0.5
			top_y = maxf(top_y, GameManager.get_terrain_height(sx, sz))
	anchor.y = top_y
	rmat.set_shader_parameter("depth_anchor", anchor)
	rmat.set_shader_parameter("decal_lift", 0.10)
	ruin.add_child(mi)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = build_size
	col.shape = box
	col.position.y = build_size.y * 0.5
	ruin.add_child(col)
	# ── РУИНА КЛИКАЕТСЯ ПО КАРТИНКЕ, А НЕ ТОЛЬКО ПО КОРОБКЕ (спринт 20) ────
	# Та же пластина в плоскости спрайта, что у живой постройки
	# (_fit_pick_to_sprite): ПКМ рабочим по верхней половине пепелища раньше
	# пролетал над коробкой в землю, и «отстроить» срабатывало не с первого
	# клика. Коробка у основания остаётся — по ней кликают по фундаменту
	var r: Rect2 = _BBUtil.opaque_rect(tex)
	var vs: float = _BBUtil.V_STRETCH
	var sw: float = quad.size.x * r.size.x
	var sb: float = quad.size.y * (1.0 - r.end.y)
	var st: float = quad.size.y * (1.0 - r.position.y)
	var slab := CollisionShape3D.new()
	var sbox := BoxShape3D.new()
	sbox.size = Vector3(maxf(sw, 0.2), maxf((st - sb) * vs, 0.2), PICK_SLAB_DEPTH)
	slab.shape = sbox
	slab.position = Vector3(quad.size.x * (r.position.x + r.size.x * 0.5 - 0.5),
		(sb + st) * 0.5 * vs, _draw_z)
	ruin.add_child(slab)
	parent.add_child(ruin)
	ruin.global_position = global_position
	# Срок жизни руин — в конфиге владельца; 0 означает «лежат вечно».
	# Наследник вправе ответить своё (пень — вечно, ТЗ 29.09.2026)
	var life: float = ruin_lifetime()
	if life > 0.0:
		var fade: float = minf(_UCfgB.RUIN_FADE_SEC, life)
		var t := ruin.get_tree().create_timer(maxf(life - fade, 0.01))
		t.timeout.connect(Building.ruin_dissolve.bind(ruin, fade))
	return ruin

## Срок жизни руины этой постройки; 0 — лежит вечно (см. spawn_ruin)
func ruin_lifetime() -> float:
	return _UCfgB.RUIN_LIFETIME_SEC

## Растворить руину за `sec` и освободить. Материал берётся с RuinSprite ПРИ
## ЗАПУСКЕ, а не при закладке: загон подменяет спрайт плоским мешем уже после
## spawn_ruin (SheepPen.spawn_ruin)
## Параметр НЕ типизирован (аудит лога 20.10.2026): руина, освобождённая до
## срабатывания таймера, роняла вызов на приведении типа («Cannot convert
## argument 1 from Object to Object», 7 строк за партию) раньше проверки
static func ruin_dissolve(ruin_raw, sec: float) -> void:
	if ruin_raw == null or not is_instance_valid(ruin_raw):
		return
	var ruin: Node3D = ruin_raw as Node3D
	if ruin == null:
		return
	var mi: MeshInstance3D = ruin.get_node_or_null("RuinSprite") as MeshInstance3D
	var tw := ruin.create_tween()
	if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var m: Material = mi.mesh.surface_get_material(0)
		if m == null and mi.mesh is PrimitiveMesh:
			m = (mi.mesh as PrimitiveMesh).material
		if m is ShaderMaterial:
			var sm := m as ShaderMaterial
			tw.tween_method(func(v: float): sm.set_shader_parameter("dissolve", v), 0.0, 1.0, sec)
		elif m is StandardMaterial3D:
			var st := m as StandardMaterial3D
			st.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			tw.tween_property(st, "albedo_color:a", 0.0, sec)
		else:
			tw.tween_interval(sec)
	else:
		tw.tween_interval(sec)
	tw.tween_callback(ruin.queue_free)
