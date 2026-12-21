extends Building

## ═══════════════════════════════════════════════════════════════════════════
## ЛОГОВО ТРОЛЛЯ — МЁРТВОЕ ДЕРЕВО (заказ владельца, 09.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Постройка третьей стороны: картинка Dead Tree в масштабе тролля, вокруг —
## декор из черепов на кольях и костей (Root Troll/*). Выпускает стражей:
## стартовых при закладке и подмогу, когда тролль просел до половины
## (Troll.take_damage → call_guards). Знает, сколько троллей живо: по нулю
## GoblinAI заводит «месть гоблинов» (см. goblin_config.REVENGE_*).
##
## В группе goblin_buildings, но НЕ Castle: гарнизона, найма и склада у дерева
## нет, а вожак орды хижины ищет по классу GoblinHut (см. GoblinAI._huts —
## там по группе, поэтому «разбитый отряд идёт лечиться» в дерево не пойдёт:
## request_garrison у него нет, is_instance_valid + has_method стерегут).
##
## Файл без class_name: подключается через preload/load.

const _UCfgL  := preload("res://scripts/unit_stats_config.gd")
const _GobCfgL := preload("res://scripts/goblin/goblin_config.gd")
## СЛОЖНОСТЬ КРУТИТ ЧИСЛО ДИКИХ И ЧАСТОТУ ВОЛН (ТЗ 23.09.2026, п. 6).
## Читается ЗДЕСЬ, а не в конфиге орды: сам конфиг — это база, одна на все
## пресеты, и подмешивать в него текущий выбор игрока значило бы сделать
## базовые числа зависящими от меню
const _DiffL := preload("res://scripts/game_difficulty_config.gd")
const _BBUtilL := preload("res://scripts/BillboardUtil.gd")
const _TrollScene := preload("res://scenes/units/Troll.tscn")
const _SheepScript := preload("res://scripts/goblin/Sheep.gd")
const _GnollScene := preload("res://scenes/units/Gnoll.tscn")
const _OptL := preload("res://scripts/perf_config.gd")
const _SpawnL := preload("res://scripts/spawn_config.gd")
const _SpotL := preload("res://scripts/map/SpawnSpot.gd")

## ── ТОЧКА РОЖДЕНИЯ У ПНЯ (ТЗ 17.12.2026, lair_spawn_passable) ───────────────
## Желаемая точка кольца или ближайшая проходимая и достижимая (SpawnSpot);
## Vector2.INF — годной нет в радиусе: рождения нет, строка в лог.
## birth_refused — стендам
var birth_refused: int = 0
func _birth_spot(px: float, pz: float, who: String) -> Vector2:
	if not _OptL.lair_spawn_passable:
		return Vector2(px, pz)
	var q: Vector2 = _SpotL.near_lair(global_position, px, pz, who)
	if not q.is_finite():
		birth_refused += 1
	return q

## Множитель охраны пня (ТЗ 31.10.2026, ручка lair_guard_x3)
static func guard_mult() -> int:
	return _SpawnL.LAIR_GUARD_MULT if _OptL.lair_guard_x3 else 1

## ── ОЖИВШИЙ ПЕНЬ (ТЗ 31.10.2026, ручка lair_revive) ───────────────────────
## Запечатан: своих часов спавна нет, потолки не держат, переход игрока на
## берег его не будит — внутри LAIR_REVIVE_TROLLS троллей и
## LAIR_REVIVE_GNOLLS отрядов гноллов, и они вываливаются по одному в
## LAIR_REVIVE_STEP_SEC только от удара по пню. Ставит GameManager.restore_lair
var sealed: bool = false
## Пень поднят из сохранения: стая уже в слепке, новой не заводить
var from_save: bool = false

const ART_DIR := "res://assets/factions/orc/Troll/Root Troll/"
const TREE_SPRITE := ART_DIR + "Dead Tree.png"
const SPIKES := ["Skull Spike_01.png", "Skull Spike_02.png"]
const BONES  := ["Bones_01.png", "Bones_02.png", "Bones_03.png"]

## Живые тролли логова (сырые ссылки; чистятся по правилу 5)
var trolls: Array = []
var _spawned_total: int = 0
## ── АГРО-ЦЕПОЧКА (заказ 10.09.2026) ────────────────────────────────────────
## 0 — тихо; 1 — по первому удару вышли TROLL_AGGRO_HELPERS, группа дерётся;
## 2 — группа выбита, вышла бонусная пара (один раз), дальше стандартно.
## aggro_enabled — ручка для стендов, которым нужен предсказуемый один тролль
var aggro_wave: int = 0
var aggro_enabled: bool = true
var aggro_spawns: int = 0
var _last_attacker: Node3D = null
## Стадо овец вокруг логова (Sheep.gd): узлы-декорации, не бойцы
## ── СТАЯ ГНОЛЛОВ (заказ спринта 13) ───────────────────────────────────────
## «3 отряда на старте; если по пню бьют — ещё 3 через 3 минуты и ещё 3 через
## 3 минуты (три волны); после третьей — откат 10 минут, если пень жив».
##
## ЧАСЫ ВОЛН ЛИЧНЫЕ И ВЗВОДЯТСЯ УДАРОМ, А НЕ НАЧАЛОМ ПАРТИИ. Иначе стая
## приходила бы к игроку, который логова вообще не касался, — а заказ прямо
## говорит «если по пню бьют». Взводит их `on_lair_attacked`, и зовут её оба
## пути: удар по самому пню (take_damage) и удар по любому его стражу
## (Troll.take_damage → on_guard_hit, Gnoll.take_damage → on_gnoll_hit).
var gnolls: Array = []
var gnoll_squads: Array = []
## Сколько волн уже вышло (0 — только стартовые отряды)
var gnoll_wave: int = 0
var _gnoll_alarmed: bool = false
## Стенды: сколько отрядов стаи выпущено всего
var gnoll_squads_total: int = 0

var sheep: Array = []
var sheep_born: int = 0
## Чья это сторона карты (игрок / красный ИИ): рейд за овцами и восстановление
## пня идут по стороне (GameManager._sheep_pressure_check). Ставит Main
var side_faction: int = -1
var raid_rewards: int = 0

## Рейд удался — отара приведена: пень выпускает ещё TROLL_RAID_REWARD
## троллей сверх потолка стражи, и они принимаются за овец (голод: стадо
## больше TROLL_HUNGRY_FLOCK едят без таймера)
func on_raid_success() -> void:
	if is_dead():
		return
	raid_rewards += 1
	spawn_guards(_GobCfgL.TROLL_RAID_REWARD)
var _flock_timer: Timer = null

# ═════════════════════════════════════════════════════════════════════════════
# ЗАМОРОЖЕННЫЙ ПЕНЬ И ВИРТУАЛЬНЫЙ КАЛЬКУЛЯТОР (ТЗ 19.09.2026, блок 3.2)
# ═════════════════════════════════════════════════════════════════════════════
# Пень на чужом берегу (за рекой от базы игрока) НЕ рождает ни одной ноды:
# стражи, стаи гноллов, туши и отара копятся ЧИСЛАМИ (virt_*), а часы идут
# как обычно — таймеры-узлы дёргают те же spawn_*, и те при заморозке лишь
# прибавляют к счётчику (с теми же потолками, что у живого пня). Игрок
# перешёл брод (GameManager._lair_thaw_check) или ударил по пню — начинается
# ПОРЦИОННАЯ разморозка: раз в LAIR_THAW_STEP_SEC на карту выходит одна
# порция (отара разом, дальше по одному троллю / отряду), пока счётчики не
# опустеют; после этого пень живёт как обычный. Кадр единовременным спавном
# не проседает по построению
var frozen: bool = false
var thawing: bool = false
var virt_trolls: int = 0
var virt_gnoll_squads: int = 0
var virt_big_squads: int = 0
var virt_sheep: int = 0
var thaw_steps: int = 0
var _thaw_timer: Timer = null

## Заморозить (звать ДО add_child: отложенные спавны _ready увидят признак)
func freeze() -> void:
	frozen = true

## Счётчики из слепка партии (SaveLoadManager): ставятся ПОСЛЕ отложенных
## спавнов _ready, которые при заморозке уже прибавили своё
func restore_virtual(vt: int, vg: int, vb: int, vs: int) -> void:
	virt_trolls = maxi(vt, 0)
	virt_gnoll_squads = maxi(vg, 0)
	virt_big_squads = maxi(vb, 0)
	virt_sheep = maxi(vs, 0)

## Сколько порций накоплено (стенды, телеметрия)
func virt_total() -> int:
	return virt_trolls + virt_gnoll_squads + virt_big_squads + (1 if virt_sheep > 0 else 0)

## Начать порционную разморозку. Повторный вызов ничего не делает
func begin_thaw() -> void:
	if not frozen or thawing or is_dead():
		return
	thawing = true
	if _thaw_timer == null:
		_thaw_timer = Timer.new()
		_thaw_timer.one_shot = false
		add_child(_thaw_timer)
		_thaw_timer.timeout.connect(_thaw_step)
	_thaw_timer.wait_time = _SpawnL.LAIR_REVIVE_STEP_SEC if sealed else _GobCfgL.LAIR_THAW_STEP_SEC
	_thaw_timer.start()
	_thaw_step()

## Одна порция на карту. Порядок: отара (декор, дёшево, разом) → тролли по
## одному → стаи гноллов по отряду → туши по отряду. Пусто — пень оттаял
func _thaw_step() -> void:
	if is_dead():
		_end_thaw()
		return
	thaw_steps += 1
	var was_frozen: bool = frozen
	frozen = false
	if virt_sheep > 0:
		var n: int = virt_sheep
		virt_sheep = 0
		spawn_sheep(n)
	elif virt_trolls > 0:
		virt_trolls -= 1
		spawn_guards(1)
	elif virt_gnoll_squads > 0:
		virt_gnoll_squads -= 1
		spawn_gnoll_squads(1)
	elif virt_big_squads > 0:
		virt_big_squads -= 1
		spawn_big_squads(1)
	else:
		_end_thaw()
		return
	frozen = was_frozen and virt_total() > 0
	if not frozen:
		_end_thaw()

## Разморозить ЦЕЛИКОМ и сразу (стенды, которым нужен живой пень на старте;
## в партии — только порциями через begin_thaw)
func thaw_now() -> void:
	if not frozen and not thawing:
		return
	frozen = false
	thawing = false
	if _thaw_timer != null and is_instance_valid(_thaw_timer):
		_thaw_timer.stop()
	var vs: int = virt_sheep
	var vt: int = virt_trolls
	var vg: int = virt_gnoll_squads
	var vb: int = virt_big_squads
	virt_sheep = 0
	virt_trolls = 0
	virt_gnoll_squads = 0
	virt_big_squads = 0
	if vs > 0:
		spawn_sheep(vs)
	if vt > 0:
		spawn_guards(vt)
	if vg > 0:
		spawn_gnoll_squads(vg)
	if vb > 0:
		spawn_big_squads(vb)

func _end_thaw() -> void:
	frozen = false
	thawing = false
	if _thaw_timer != null and is_instance_valid(_thaw_timer):
		_thaw_timer.stop()

## Пень — дерево: тела держит только ствол (гноллы прячутся в пне с
## GNOLL_HIDE_RANGE 4.5 м, тролли выходят из него — коробка 12 м их заперла бы)
const LAIR_TRUNK_R := 2.2

func block_circles() -> PackedFloat32Array:
	return PackedFloat32Array([global_position.x, global_position.z, LAIR_TRUNK_R])

func _ready() -> void:
	building_id  = "troll_lair"
	sprite_path  = TREE_SPRITE
	max_health   = _UCfgL.building_stat("troll_lair", "max_hp", 8000.0)
	build_size   = _UCfgL.building_size("troll_lair", Vector3(12.0, 8.0, 12.0))
	display_name = String(_UCfgL.building_cfg("troll_lair").get("name", "Логово тролля"))
	is_dropoff   = false
	super._ready()
	call_deferred("_build_decor")
	call_deferred("_start_flock")
	call_deferred("_start_gnoll_pack")
	# Реестр партии: при загрузке слепка логово встаёт из фабрики зданий, и
	# Main его не регистрирует — регистрируется само. Тролли из слепка
	# подхватывают его лениво (Troll.tick_physics)
	call_deferred("_start_troll_respawn")
	GameManager.register_lair(self)   # первое зарегистрированное = troll_lair

## ── СНЕСЁННЫЙ ПЕНЬ — ТОТ ЖЕ РИСУНОК, ЗАТЕНЁННЫЙ (спринт 20) ───────────────
## «Дерево заглохло»: руина оставляет Dead Tree в тёмной подкраске, а не общее
## пепелище дома. Размер тот же
func ruin_sprite_override() -> String:
	return TREE_SPRITE

func ruin_tint() -> Color:
	return _GobCfgL.LAIR_RUIN_TINT

## ── ПЕНЬ НЕ ПРОПАДАЕТ (ТЗ 29.09.2026, блок 6) ──────────────────────────────
## С ТЗ 24.09 руины растворяются через RUIN_LIFETIME_SEC — и снесённый пень
## исчезал через десять минут, а отара паслась вокруг пустого места.
## Руина пня лежит вечно: restore_lair снимает её сам, когда пень возвращается
func ruin_lifetime() -> float:
	return 0.0

## Точка прицела стрелка — центр пня, а не 0.8 м над корнями (заказ спринта 15)
func aim_height() -> float:
	return _GobCfgL.TROLL_LAIR_AIM_HEIGHT

## ── ОВАЛ ВЫДЕЛЕНИЯ ШИРЕ И НИЖЕ, ПЕНЬ В ЦЕНТРЕ (заказ спринта 15) ───────────
## Кольцо здания лежит на земле у основания рисунка, а пень нарисован ВВЕРХ от
## него: на экране кольцо оказывалось под пнём, а не вокруг. Сдвигаем центр
## К КАМЕРЕ (вниз по экрану) на долю радиуса и растягиваем поперёк. Направление
## «к камере» берётся у самой камеры: ракурс в игре фиксирован, а привязывать
## его к оси карты значило бы угадать сторону. Без камеры (headless) — как было
func ring_oval() -> Vector2:
	return _GobCfgL.TROLL_LAIR_RING_OVAL

func ring_center() -> Vector3:
	var c: Vector3 = super.ring_center()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return c
	var fwd: Vector3 = -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		return c
	return c - fwd.normalized() * (ring_radius() * _GobCfgL.TROLL_LAIR_RING_SHIFT)

## ── СТРАЖИ ВОСПОЛНЯЮТСЯ ПО ТАЙМЕРУ, ПОКА ПЕНЬ ЖИВ ─────────────────────────
## Узел-таймер, а не свой тик: у логова нет _process, и заводить его ради
## одного сравнения раз в две с половиной минуты незачем (то же решение, что
## у стада и волн гноллов)
var _troll_timer: Timer = null
var respawned_total: int = 0

func _start_troll_respawn() -> void:
	if _troll_timer != null or sealed:
		return
	# Снесённый загрузкой партии — как у _start_gnoll_pack (отложенный старт)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_troll_timer = Timer.new()
	_troll_timer.wait_time = _DiffL.mob_gap(_GobCfgL.TROLL_RESPAWN_SEC)
	_troll_timer.one_shot = false
	_troll_timer.timeout.connect(_on_troll_respawn)
	add_child(_troll_timer)
	_troll_timer.start()

func _on_troll_respawn() -> void:
	if is_dead():
		if _troll_timer != null:
			_troll_timer.stop()
		return
	if trolls_alive() + virt_trolls >= _DiffL.mob_count(_GobCfgL.TROLL_GUARDS_MAX) * guard_mult():
		return
	var fresh: Array = spawn_guards(1)
	respawned_total += fresh.size() if not frozen else 1

## Сколько осталось до следующего пополнения (стендам)
func troll_respawn_left() -> float:
	return _troll_timer.time_left if _troll_timer != null else -1.0

## Принять тролля, рождённого не здесь (загрузка партии)
# ═════════════════════════════════════════════════════════════════════════════
# СТАДО ОВЕЦ (заказ владельца, 10.09.2026)
# ═════════════════════════════════════════════════════════════════════════════
## При появлении логова — SHEEP_START овец, дальше раз в SHEEP_BREED_SEC ещё
## SHEEP_BREED_COUNT до потолка SHEEP_MAX. Таймер — узел под логовом: у
## логова нет своего тика (_needs_tick = false), и заводить его ради стада
## незачем. Тролль ест овец сам (Troll._tick_hunger)
# ═════════════════════════════════════════════════════════════════════════════
# СТАЯ ГНОЛЛОВ
# ═════════════════════════════════════════════════════════════════════════════
## Выпустить n ОТРЯДОВ гноллов у пня. Размер отряда — уставной
## (goblin_config.SQUAD_SIZE), раскладка — толпой, тем же путём, каким выходят
## все отряды орды: Main.spawn_goblin_squad. Второго кода спавна орды в
## проекте быть не должно
## ── ОТРЯДЫ БОЛЬШИХ ГОБЛИНОВ У ЛОГОВА (заказ 13.09.2026) ───────────────────
## Тот же путь, что у стаи гноллов: уставной размер из конфига, раскладка
## толпой, единственный в проекте спавн орды (Main.spawn_goblin_squad).
## Второго кода спавна орды заводить нельзя
var big_squads: Array = []
var big_squads_total: int = 0
var gnoll_capped: int = 0      # волн, не вышедших из-за GNOLL_MAX_ALIVE (стенды)

func spawn_big_squads(n: int) -> int:
	if n <= 0 or is_dead():
		return 0
	var main = GameManager.main
	if main == null or not is_instance_valid(main) \
			or not main.has_method("spawn_goblin_squad"):
		return 0
	var size: int = int(_GobCfgL.SQUAD_SIZE.get("big_goblin", 5))
	if frozen:
		virt_big_squads += n
		return n
	var made := 0
	for i in range(n):
		# Отряды разводятся по кольцу вокруг пня: туши крупные и медленные,
		# и вышедшие в одну точку расталкивались бы долго
		var a: float = TAU * float(big_squads_total) * 0.618 + 2.1
		var r: float = _GobCfgL.GNOLL_PATROL_RADIUS * 0.45
		var px: float = global_position.x + cos(a) * r
		var pz: float = global_position.z + sin(a) * r
		var bsb: Vector2 = _birth_spot(px, pz, "туши")
		if not bsb.is_finite():
			big_squads_total += 1
			continue
		var base: Vector3 = GameManager.land_target(Vector3(bsb.x, 0.0, bsb.y))
		var sid: int = int(main.call("spawn_goblin_squad", "big_goblin", size, base,
			false, 0, not _OptL.lair_spawn_at_lair))
		if sid <= 0:
			continue
		big_squads.append(sid)
		big_squads_total += 1
		made += 1
	return made

func spawn_gnoll_squads(n: int) -> int:
	if n <= 0 or is_dead():
		return 0
	var main = GameManager.main
	if main == null or not is_instance_valid(main) \
			or not main.has_method("spawn_goblin_squad"):
		return 0
	var size: int = int(_GobCfgL.SQUAD_SIZE.get("gnoll", 12))
	# ПОТОЛОК ЖИВЫХ НА ПЕНЬ (19.09.2026, лог партии: гноллы копились до 312 и
	# давали половину A*): волна выходит только в свободные места
	var room: int = _DiffL.mob_count(_GobCfgL.GNOLL_MAX_ALIVE) * guard_mult() \
		- gnolls_alive() - virt_gnoll_squads * size
	# Запечатанный пень потолков не знает: его стая уже посчитана при оживлении
	if not sealed:
		n = mini(n, int(floor(float(room) / float(maxi(size, 1)))))
		# ОБЩИЙ ПОТОЛОК ОТРЯДОВ ОТ ВСЕХ ПНЕЙ (ТЗ 14.10.2026, п. 3: MAX_STUMP_GNOLLS)
		n = mini(n, GameManager.gnoll_squads_room())
	gnoll_capped += 1 if n <= 0 else 0
	if n <= 0:
		return 0
	if frozen:
		virt_gnoll_squads += n
		return n
	var made := 0
	for i in range(n):
		# Отряды разводятся по кольцу вокруг пня: три отряда, вышедшие в одну
		# точку, расталкивались бы полминуты (та же причина, что у полос
		# выхода из зданий)
		var a: float = TAU * float(gnoll_squads_total) * 0.618 + 0.9
		var r: float = _GobCfgL.GNOLL_PATROL_RADIUS * 0.55
		var px: float = global_position.x + cos(a) * r
		var pz: float = global_position.z + sin(a) * r
		var bsg: Vector2 = _birth_spot(px, pz, "гноллы")
		if not bsg.is_finite():
			gnoll_squads_total += 1
			continue
		var base: Vector3 = GameManager.land_target(
			Vector3(bsg.x, 0.0, bsg.y))
		var sid: int = int(main.call("spawn_goblin_squad", "gnoll", size, base,
			_spawn_sliced, 0, not _OptL.lair_spawn_at_lair))
		if sid <= 0:
			continue
		gnoll_squads.append(sid)
		gnoll_squads_total += 1
		made += 1
		if _spawn_sliced:
			# Опоздавших из очереди рождения усыновляет adopt_gnoll (Main._horde_late_join)
			(GameManager.squads[sid] as Dictionary)["lair_node"] = self
		# Каждый гнолл узнаёт свой пень: по нему считаются патруль и фланг
		for u in GameManager.squad_members(sid):
			if u == null or not is_instance_valid(u):
				continue
			adopt_gnoll(u)
	return made

var _spawn_sliced: bool = false

## Гнолл узнаёт свой пень (и родившийся сразу, и опоздавший из очереди рождения)
func adopt_gnoll(u: Node) -> void:
	u.set("lair", self)
	u.set("home_pos", global_position)
	var hg: Vector3 = (u as Unit).horde_goal
	(u as Unit).post_pos = hg if hg.is_finite() else (u as Unit).global_position
	gnolls.append(u)

## Стартовая стая: GNOLL_START_SQUADS отрядов при появлении пня.
## Отложенно, как и стадо: в _ready точка узла ещё нулевая
func _start_gnoll_pack() -> void:
	if is_dead() or sealed:
		return
	# Снесённый загрузкой партии (SaveLoadManager._wipe_live_world снимает
	# узел с дерева до queue_free): отложенный старт стаи заводить нельзя
	if not is_inside_tree() or is_queued_for_deletion():
		return
	# Стая — СВОЯ у каждого пня (ТЗ 31.10.2026, при lair_guard_x3): прежде
	# любой отряд гноллов на карте отменял стаю, и второй пень оставался без неё
	if _OptL.lair_guard_x3 and not from_save:
		for sid in GameManager.squads:
			var sq: Dictionary = GameManager.squads[sid]
			if int(sq.get("faction", -1)) != Constants.FACTION_GOBLIN \
					or String(sq.get("type", "")) != "gnoll":
				continue
			var c: Vector2 = GameManager.squad_centre_xz(int(sid))
			if c.is_finite() and c.distance_to(Vector2(global_position.x, global_position.z)) \
					<= _GobCfgL.GNOLL_HOME_ADOPT_R:
				_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))
				return
		spawn_gnoll_squads(_DiffL.mob_count(_GobCfgL.GNOLL_START_SQUADS) * guard_mult())
		_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))
		return
	# ── ЗАГРУЖЕННАЯ ПАРТИЯ СТАЮ УЖЕ ВЕЗЁТ В СЛЕПКЕ ────────────────────────
	# Логово из сохранения рождало вторую стаю поверх восстановленной (поймал
	# qa_difficulty G2/G3: +3 отряда, +36 бойцов после загрузки). Гноллы на
	# карте уже есть — значит стая своя и восстановлена, новой не надо
	for sq in GameManager.squads_of_faction(Constants.FACTION_GOBLIN):
		if String((sq as Dictionary).get("type", "")) == "gnoll":
			_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))
			return
	spawn_gnoll_squads(_DiffL.mob_count(_GobCfgL.GNOLL_START_SQUADS))
	_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))

## ── ЧАСЫ СПАВНА — УЗЕЛ-ТАЙМЕР, А НЕ СВОЙ ТИК ──────────────────────────────
## У логова нет _process вовсе (_needs_tick = false), и заводить его ради
## одного сложения раз в две минуты незачем — ровно тот же выбор и та же
## причина, что у таймера стада.
## ── СПАВН ПО ЧАСАМ С ОБЩИМ ПОТОЛКОМ (ТЗ 14.10.2026, п. 3) ─────────────────
## Прежде часы взводил удар по пню (три волны по 3, откат 10 минут). Теперь
## часы идут с появления пня: раз в GNOLL_SPAWN_SEC выходят 1-2 отряда
## (чередуясь), пока живых отрядов гноллов от ВСЕХ пней меньше
## MAX_STUMP_GNOLLS. У потолка часы СТОЯТ: пень лишь проверяет место раз в
## GNOLL_SPAWN_RECHECK_SEC и, когда место появилось (часть отрядов выбита),
## заводит полный интервал заново. Удар по пню больше ничего не ускоряет —
## он по-прежнему поднимает туши защиты (ниже)
var _gnoll_timer: Timer = null
## Стоят ли часы у потолка (стенды)
var gnoll_clock_paused: bool = false

func _arm_gnoll_clock(sec: float) -> void:
	if is_dead():
		return
	if _gnoll_timer == null:
		_gnoll_timer = Timer.new()
		_gnoll_timer.one_shot = true
		add_child(_gnoll_timer)
		_gnoll_timer.timeout.connect(_on_gnoll_wave)
	_gnoll_timer.wait_time = maxf(sec, 0.05)
	_gnoll_timer.start()

## Первый удар по пню или по любому его стражу — туши защиты (один раз)
func on_lair_attacked() -> void:
	if _gnoll_alarmed or is_dead():
		return
	_gnoll_alarmed = true
	# ── ЗАЩИТА ЛОГОВА ТУШАМИ: МГНОВЕННО (заказ 13.09.2026) ────────────────
	# «При атаке на логово мгновенно спавнятся ещё 2 защитных отряда».
	# Именно мгновенно, без часов: гноллы приходят волной через GNOLL_WAVE_SEC,
	# а туши — ответ на удар прямо сейчас. Один раз за жизнь логова (сюда
	# пускает тот же сторож _gnoll_alarmed, что и волны)
	spawn_big_squads(_GobCfgL.BIG_DEFENSE_SQUADS)

## Удар по гноллу — тот же сигнал тревоги, что и удар по троллю
func on_gnoll_hit(_g: Node, _attacker: Node3D) -> void:
	on_lair_attacked()

## ── ГНОЛЛЫ ПРЯЧУТСЯ В ПНЕ (заказ спринта 16) ───────────────────────────────
## Тот же приём, что у гарнизона замка (Castle.absorb_unit): боец снят с карты
## (сетка, группы, отрисовка, тик, строка ядра вне карты), точка — пень.
## Лечит его таймер логова раз в секунду; на полном запасе — выходит у ворот.
## Своего тика у логова нет, узел-таймер — как у стада и волн
var _hidden_gnolls: Array = []
var _heal_timer: Timer = null
var hidden_total: int = 0
var released_total: int = 0

func hide_gnoll(g: Unit) -> void:
	if g == null or not is_instance_valid(g) or g.is_dead() or is_dead():
		return
	if bool(g.get("hidden")):
		return
	g.set("hidden", true)
	g.set("hiding_to_lair", false)
	g.end_retreat(true)
	g.set_attack_target(null)
	g.visible = false
	g.leave_render()
	g.set_draw(false)
	g.set_tick(false)
	GameManager.forget_on_map(g)
	GameManager.unit_grid.remove(g)
	for grp in Constants.UNIT_GROUPS.values():
		g.remove_from_group(String(grp))
	g.state = Unit.State.IDLE
	g.global_position = global_position
	g.set_off_map(true)
	_hidden_gnolls.append(g)
	hidden_total += 1
	if _heal_timer == null:
		_heal_timer = Timer.new()
		_heal_timer.wait_time = 1.0
		_heal_timer.one_shot = false
		_heal_timer.timeout.connect(_on_heal_tick)
		add_child(_heal_timer)
		_heal_timer.start()

func _on_heal_tick() -> void:
	var keep: Array = []
	for raw in _hidden_gnolls:
		if raw == null or not is_instance_valid(raw) or (raw as Unit).is_dead():
			continue
		var g: Unit = raw
		g.current_health = minf(g.max_health,
			g.current_health + g.max_health * _GobCfgL.GNOLL_HIDE_HEAL_FRAC)
		if g.current_health >= g.max_health - 0.01 or is_dead():
			release_gnoll(g)
		else:
			keep.append(g)
	_hidden_gnolls = keep

func release_gnoll(g: Unit) -> void:
	if g == null or not is_instance_valid(g) or not bool(g.get("hidden")):
		return
	g.set("hidden", false)
	g.visible = true
	var a: float = TAU * float(released_total) * 0.618 + 1.1
	var r: float = maxf(build_size.x, build_size.z) * 0.5 + 2.5
	var spot: Vector3 = GameManager.land_target(global_position
		+ Vector3(cos(a) * r, 0.0, sin(a) * r))
	var bsr: Vector2 = _birth_spot(spot.x, spot.z, "гнолл из пня")
	if bsr.is_finite():
		spot = Vector3(bsr.x, 0.0, bsr.y)
	g.global_position = Vector3(spot.x, GameManager.get_terrain_height(spot.x, spot.z), spot.z)
	g.add_to_group(Constants.unit_group(g.faction))
	g.set_draw(true)
	g.set_tick(true)
	g.enter_render()
	g.sync_row()
	g.post_pos = g.global_position
	released_total += 1
	_hidden_gnolls.erase(g)

## Сколько гноллов сейчас внутри (стенды)
func hidden_gnolls() -> int:
	var n := 0
	for raw in _hidden_gnolls:
		if raw != null and is_instance_valid(raw) and bool((raw as Unit).get("hidden")):
			n += 1
	return n

## Живых гноллов (стенды)
func gnolls_alive() -> int:
	var alive: Array = []
	for g in gnolls:
		if g != null and is_instance_valid(g) and not (g as Unit).is_dead():
			alive.append(g)
	gnolls = alive
	return gnolls.size()

## Сколько секунд до следующего выхода (стенды); INF — часы не идут
func gnoll_wave_left() -> float:
	if _gnoll_timer == null or _gnoll_timer.is_stopped():
		return INF
	return _gnoll_timer.time_left

## Живых ОТРЯДОВ гноллов этого пня (с теми, что ждут разморозки)
func gnoll_squads_alive() -> int:
	var keep: Array = []
	for sid in gnoll_squads:
		var sq: Variant = GameManager.squads.get(int(sid))
		if sq == null:
			continue
		var any := false
		for m in (sq as Dictionary)["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				any = true
				break
		if any:
			keep.append(int(sid))
	gnoll_squads = keep
	return keep.size() + virt_gnoll_squads

## Срок часов пришёл. Стенды зовут это напрямую, не дожидаясь двух минут
func _on_gnoll_wave() -> void:
	if is_dead():
		return
	if GameManager.gnoll_squads_room() <= 0:
		# Потолок: часы стоят, место проверяется коротким шагом
		gnoll_clock_paused = true
		gnoll_capped += 1
		_arm_gnoll_clock(_GobCfgL.GNOLL_SPAWN_RECHECK_SEC)
		return
	if gnoll_clock_paused:
		# Место появилось — полный интервал с этого момента
		gnoll_clock_paused = false
		_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))
		return
	gnoll_wave += 1
	var span: int = maxi(_GobCfgL.GNOLL_SPAWN_MAX - _GobCfgL.GNOLL_SPAWN_MIN + 1, 1)
	var n: int = _GobCfgL.GNOLL_SPAWN_MIN + (gnoll_wave - 1) % span
	# Волна по часам рождается общей очередью орды (ТЗ 17.12.2026, ручка
	# wave_spawn_ms): 5-8 стай по 12 одним кадром — рывки 40-60 мс «вне этапов»
	# с +120…192 узлами (лог партии 17.12, t=1288…1956)
	_spawn_sliced = _OptL.wave_spawn_ms > 0.0
	spawn_gnoll_squads(n)
	_spawn_sliced = false
	_arm_gnoll_clock(_DiffL.mob_gap(_GobCfgL.GNOLL_SPAWN_SEC))

func _start_flock() -> void:
	if not _SheepScript.sheets_ok() or is_dead():
		return
	# Снесённый загрузкой партии — как у _start_gnoll_pack (отложенный старт)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	spawn_sheep(_GobCfgL.SHEEP_START)
	_flock_timer = Timer.new()
	_flock_timer.wait_time = _GobCfgL.SHEEP_BREED_SEC
	_flock_timer.one_shot = false
	add_child(_flock_timer)
	_flock_timer.timeout.connect(breed_sheep)
	_flock_timer.start()

## Прирост по таймеру; возвращает, сколько родилось (0 на потолке)
func breed_sheep() -> int:
	var room: int = _GobCfgL.SHEEP_MAX - sheep_alive() - virt_sheep
	return spawn_sheep(mini(_GobCfgL.SHEEP_BREED_COUNT, maxi(room, 0)))

## ── ОТАРА ЗАНОВО (спринт 18) ─────────────────────────────────────────────
## Стадо вырезано или съедено целиком — через SHEEP_RESPAWN_SEC пень выпускает
## новую отару из SHEEP_RESPAWN_COUNT. Ведёт свой таймер (у логова нет тика)
var _respawn_timer: Timer = null
var flocks_respawned: int = 0

func _arm_flock_respawn() -> void:
	if _respawn_timer != null and is_instance_valid(_respawn_timer):
		return
	_respawn_timer = Timer.new()
	_respawn_timer.wait_time = _GobCfgL.SHEEP_RESPAWN_SEC
	_respawn_timer.one_shot = true
	add_child(_respawn_timer)
	_respawn_timer.timeout.connect(_on_flock_respawn)
	_respawn_timer.start()

func _on_flock_respawn() -> void:
	if _respawn_timer != null and is_instance_valid(_respawn_timer):
		_respawn_timer.queue_free()
	_respawn_timer = null
	if is_dead() or sheep_alive() > 0:
		return
	flocks_respawned += 1
	spawn_sheep(_GobCfgL.SHEEP_RESPAWN_COUNT)

## Сколько секунд до новой отары (стендам); −1 — таймер не взведён
func flock_respawn_left() -> float:
	if _respawn_timer == null or not is_instance_valid(_respawn_timer) or _respawn_timer.is_stopped():
		return -1.0
	return _respawn_timer.time_left

func spawn_sheep(n: int) -> int:
	if frozen:
		var room_v: int = _GobCfgL.SHEEP_MAX - sheep_alive() - virt_sheep
		var add: int = clampi(n, 0, maxi(room_v, 0))
		virt_sheep += add
		return add
	var parent := get_parent()
	if parent == null or is_dead():
		return 0
	var made := 0
	for _i in range(n):
		if sheep_alive() >= _GobCfgL.SHEEP_MAX:
			break
		var a: float = TAU * float(sheep_born) * 0.618 + 1.3
		var r: float = maxf(build_size.x, build_size.z) * 0.5 + _GobCfgL.LAIR_DECOR_RING + 3.0 + 4.0 * fposmod(float(sheep_born) * 0.37, 1.0)
		var p: Vector3 = GameManager.land_target(Vector3(global_position.x + cos(a) * r, 0.0, global_position.z + sin(a) * r))
		var bss: Vector2 = _birth_spot(p.x, p.z, "овца")
		if not bss.is_finite():
			sheep_born += 1
			continue
		p = Vector3(bss.x, 0.0, bss.y)
		var s: Node3D = _SheepScript.new()
		s.set("lair", self)
		s.set("home", global_position)
		parent.add_child(s)
		s.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		sheep.append(s)
		sheep_born += 1
		made += 1
	return made

func sheep_alive() -> int:
	var live: Array = []
	for s in sheep:
		if s != null and is_instance_valid(s) and not bool(s.get("eaten")):
			live.append(s)
	sheep = live
	return sheep.size()

func nearest_sheep(from: Vector3) -> Node3D:
	var best: Node3D = null
	var bd := INF
	sheep_alive()
	for s in sheep:
		var d: float = from.distance_squared_to((s as Node3D).global_position)
		if d < bd:
			bd = d
			best = s
	return best

func on_sheep_eaten(s: Node) -> void:
	sheep.erase(s)
	if sheep_alive() == 0 and not is_dead():
		_arm_flock_respawn()

## Овца, приведённая рейдом тролля, — теперь наша (без потолка стада: приплод
## всё равно ограничен SHEEP_MAX в spawn_sheep)
func adopt_sheep(s: Node3D) -> void:
	if s == null or not is_instance_valid(s) or sheep.has(s):
		return
	s.set("lair", self)
	s.set("home", global_position)
	s.set("pen", null)
	s.set("keep", null)
	s.set("owner_faction", -1)
	sheep.append(s)

func adopt(u: Unit) -> void:
	if u == null or not is_instance_valid(u) or trolls.has(u):
		return
	trolls.append(u)
	_spawned_total += 1

## Здание не тикает: ни очереди, ни дохода
func _needs_tick() -> bool:
	return false

## Обзор чужой постройке не нужен, но метод общий — оставляем базовый

## ── ДЕКОР: КОЛЬЯ С ЧЕРЕПАМИ И КОСТИ ────────────────────────────────────────
## Колья — вертикальные билборды тем же материалом, что здания (мировая
## ориентация, компенсация наклона); кости — квады ПЛАШМЯ на земле, как
## маркер выделения. Точки детерминированы от номера узла: два прогона
## стенда дают одно логово
func _build_decor() -> void:
	# Снесённый загрузкой партии — как у _start_gnoll_pack (отложенный старт)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(get_instance_id() % 100003)
	var ring: float = maxf(build_size.x, build_size.z) * 0.5 + _GobCfgL.LAIR_DECOR_RING
	var n_sp: int = _GobCfgL.LAIR_SPIKES
	for i in range(n_sp):
		var a: float = TAU * float(i) / float(n_sp) + rng.randf_range(-0.25, 0.25)
		var r: float = ring + rng.randf_range(-1.0, 1.5)
		_add_spike(SPIKES[i % SPIKES.size()], Vector3(cos(a) * r, 0.0, sin(a) * r), rng, i)
	var n_b: int = _GobCfgL.LAIR_BONES
	for j in range(n_b):
		var a2: float = rng.randf() * TAU
		var r2: float = rng.randf_range(build_size.x * 0.45, ring + 3.0)
		_add_bones(BONES[j % BONES.size()], Vector3(cos(a2) * r2, 0.0, sin(a2) * r2), rng, j)

func _add_spike(file: String, at: Vector3, rng: RandomNumberGenerator, idx: int) -> void:
	var path: String = ART_DIR + file
	# Кол за кромкой карты не ставится (ТЗ 17.12.2026: тотемы в черноте за краем).
	# Жребий rng ниже при этом не тратится — только у пня вплотную к кромке
	if _OptL.map_bounds_strict and not GameManager.inside_map(global_position.x + at.x, global_position.z + at.z, 1.0):
		return
	if not ResourceLoader.exists(path):
		return
	var tex := load(path) as Texture2D
	if tex == null:
		return
	var quad := QuadMesh.new()
	var h: float = _GobCfgL.LAIR_SPIKE_H * rng.randf_range(0.9, 1.1)
	var aspect: float = _BBUtilL.frame_aspect(tex)
	quad.size = Vector2(h * maxf(aspect, 0.1), h)
	quad.material = _BBUtilL.make_static_material(tex, Color.WHITE, 0.5)
	var mi := MeshInstance3D.new()
	mi.name = "Spike%d" % idx
	mi.mesh = quad
	var gy: float = GameManager.get_terrain_height(global_position.x + at.x,
		global_position.z + at.z) - global_position.y
	mi.position = Vector3(at.x, gy + quad.size.y * 0.5, at.z)
	add_child(mi)

func _add_bones(file: String, at: Vector3, rng: RandomNumberGenerator, idx: int) -> void:
	var path: String = ART_DIR + file
	if not ResourceLoader.exists(path):
		return
	var tex := load(path) as Texture2D
	if tex == null:
		return
	var quad := QuadMesh.new()
	var s: float = _GobCfgL.LAIR_BONES_M * rng.randf_range(0.8, 1.2)
	quad.size = Vector2(s, s)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "Bones%d" % idx
	mi.mesh = quad
	var gy: float = GameManager.get_terrain_height(global_position.x + at.x,
		global_position.z + at.z) - global_position.y
	mi.position = Vector3(at.x, gy + 0.04, at.z)
	mi.rotation_degrees = Vector3(-90.0, rng.randf() * 360.0, 0.0)
	add_child(mi)

# ═════════════════════════════════════════════════════════════════════════════
# СТРАЖИ
# ═════════════════════════════════════════════════════════════════════════════
## Выпустить n троллей у дверей. Каждый — свой отряд из одного (для морали,
## опыта и панели). Возвращает список выпущенных
func spawn_guards(n: int) -> Array:
	var out: Array = []
	if frozen:
		virt_trolls += maxi(n, 0)
		return out
	var parent := get_parent()
	if parent == null:
		return out
	for i in range(n):
		var a0: float = TAU * float(_spawned_total) * 0.618 + 0.4
		var r0: float = maxf(build_size.x, build_size.z) * 0.5 + 3.0
		var bs: Vector2 = _birth_spot(global_position.x + cos(a0) * r0, global_position.z + sin(a0) * r0, "тролль")
		if not bs.is_finite():
			_spawned_total += 1
			continue
		var u: Unit = _TrollScene.instantiate()
		u.faction = Constants.FACTION_GOBLIN
		u.set("lair", self)
		u.set("home_pos", global_position)
		parent.add_child(u)
		var a: float = TAU * float(_spawned_total) * 0.618 + 0.4
		var r: float = maxf(build_size.x, build_size.z) * 0.5 + 3.0
		var px: float = global_position.x + cos(a) * r
		var pz: float = global_position.z + sin(a) * r
		px = bs.x
		pz = bs.y
		u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
		u.sync_row()
		var sid: int = GameManager.new_squad(Constants.FACTION_GOBLIN, "troll")
		GameManager.add_to_squad(sid, u)
		u.post_pos = u.global_position
		trolls.append(u)
		_spawned_total += 1
		out.append(u)
	return out

## Подмога на половине запаса: выходят ещё n троллей и идут к обидчику
func call_guards(n: int, wounded: Node3D) -> void:
	if is_dead():
		return
	var fresh: Array = spawn_guards(n)
	# Мстят тому, кто бьёт раненого: его цель — и их цель
	var foe: Node3D = null
	if wounded != null and is_instance_valid(wounded):
		var t = wounded.get("attack_target")
		if t != null and is_instance_valid(t):
			foe = t as Node3D
	for u in fresh:
		if foe != null:
			(u as Unit).command_attack(foe, true, true)

## Удар по стражу: тролль агрится на обидчика, первый удар по группе поднимает
## помощников из логова — сразу, без таймеров и порогов запаса
## ── СОЛИДАРНОСТЬ СТРАЖЕЙ (спринт 20, модуль 2.4) ──────────────────────────
## Задели ОДНОГО тролля — дерётся только он, остальные патрулируют. Задели
## ДВОИХ в пределах TROLL_SOLIDARITY_SEC — все тролли логова разом идут на
## обидчика. Выход помощников из пня по первому удару (агро-цепочка
## 10.09.2026) снят: TROLL_AGGRO_HELPERS/BONUS = 0, спавн −20 %
var _hit_at: Dictionary = {}          # тролль (id) → часы удара
var solidarity_calls: int = 0
## Волна защиты пня (13.09.2026): второй страж получил урон — выходят
## TROLL_DEFENSE_WAVE троллей; часы последней волны и счётчик для стендов
var _defense_wave_at: float = -1.0e9
var defense_waves: int = 0

func defense_wave_ready(now: float) -> bool:
	return now - _defense_wave_at >= _GobCfgL.TROLL_DEFENSE_WAVE_CD

func _lair_clock() -> float:
	var m = GameManager.main
	if m != null and is_instance_valid(m) and m.has_method("game_clock"):
		return float(m.call("game_clock"))
	return float(Unit.game_ms()) * 0.001

func _solidarity_count(now: float) -> int:
	var n := 0
	var keep: Dictionary = {}
	for k in _hit_at:
		var t: float = float(_hit_at[k])
		if now - t <= _GobCfgL.TROLL_SOLIDARITY_SEC:
			keep[k] = t
			n += 1
	_hit_at = keep
	return n

func on_guard_hit(troll: Node, attacker: Node3D) -> void:
	# ЧАСЫ ВОЛН ГНОЛЛОВ ВЗВОДИТ ЛЮБОЙ УДАР ПО ЛОГОВУ ИЛИ ЕГО СТРАЖЕ: заказ
	# говорит «если по пню бьют», а бьют по нему в трёх местах — по самому
	# пню, по троллю и по гноллу. Все три ведут в on_lair_attacked
	on_lair_attacked()
	if attacker != null and is_instance_valid(attacker):
		_last_attacker = attacker
		var t := troll as Unit
		if t != null and is_instance_valid(t) and not t.is_dead() and t.attack_target == null:
			t.command_attack(attacker, true, true)
		if t != null and is_instance_valid(t) and aggro_enabled:
			var now: float = _lair_clock()
			_hit_at[t.get_instance_id()] = now
			if _solidarity_count(now) >= 2:
				solidarity_calls += 1
				for o in trolls:
					if o == null or not is_instance_valid(o) or o == t:
						continue
					var ou := o as Unit
					if ou.is_dead() or ou.attack_target != null:
						continue
					ou.command_attack(attacker, true, true)
				# ── ВОЛНА ЗАЩИТЫ: ВТОРОЙ СТРАЖ ПОЛУЧИЛ УРОН ──────────────────
				if defense_wave_ready(now) and _GobCfgL.TROLL_DEFENSE_WAVE > 0:
					_defense_wave_at = now
					defense_waves += 1
					var wave: Array = spawn_guards(_DiffL.mob_count(_GobCfgL.TROLL_DEFENSE_WAVE))
					for w in wave:
						if attacker != null and is_instance_valid(attacker):
							(w as Unit).command_attack(attacker, true, true)
	if not aggro_enabled or aggro_wave != 0 or is_dead():
		return
	aggro_wave = 1
	var fresh: Array = spawn_guards(_GobCfgL.TROLL_AGGRO_HELPERS)
	aggro_spawns += fresh.size()
	for u in fresh:
		if attacker != null and is_instance_valid(attacker):
			(u as Unit).command_attack(attacker, true, true)

func on_troll_died(u: Node) -> void:
	_prune()
	# Гибнущий ещё не помечен мёртвым (зовут до super._die) — считаем без него
	var left := 0
	for t in trolls:
		if t != u and t != null and is_instance_valid(t) and not (t as Unit).is_dead():
			left += 1
	if aggro_enabled and aggro_wave == 1 and left == 0 and not is_dead():
		# ГРУППА ВЫБИТА — МГНОВЕННО ЕЩЁ ПАРА, вне всяких таймеров; у неё
		# уже стандартная подмога на трети запаса, повторного вызова нет
		aggro_wave = 2
		var bonus: Array = spawn_guards(_GobCfgL.TROLL_AGGRO_BONUS)
		aggro_spawns += bonus.size()
		for b in bonus:
			b.set("standard_reinforce", true)
			if _last_attacker != null and is_instance_valid(_last_attacker):
				(b as Unit).command_attack(_last_attacker, true, true)

func _prune() -> void:
	var alive: Array = []
	for t in trolls:
		if t != null and is_instance_valid(t) and not (t as Unit).is_dead():
			alive.append(t)
	trolls = alive

## Сколько троллей живо
func trolls_alive() -> int:
	_prune()
	return trolls.size()

## Удар по самому пню: тот же сигнал тревоги, что и удар по страже
func take_damage(amount: float, attacker: Node = null) -> void:
	super.take_damage(amount, attacker)
	if not is_dead():
		if frozen:
			begin_thaw()
		on_lair_attacked()
	else:
		# ЧАСЫ ВОССТАНОВЛЕНИЯ (спринт 20): пень заново ставится не раньше
		# LAIR_REGEN_SEC после сноса — даже при тридцати овцах у стороны
		GameManager.note_lair_fell(side_faction)
		if _OptL.lair_reward:
			_reward_killer(attacker)
		# Пень снесён — укрывшиеся выходят наружу, прятаться больше негде
		for raw in _hidden_gnolls.duplicate():
			if raw != null and is_instance_valid(raw):
				release_gnoll(raw)

## Логово зачищено: хоть один тролль когда-то был, и живых нет
func is_cleared() -> bool:
	return _spawned_total > 0 and trolls_alive() == 0

## ── НАГРАДА ЗА СНЕСЁННЫЙ ПЕНЬ (ТЗ 31.10.2026, ручка lair_reward) ──────────
## Снёс игрок — «дзынь», над пнём всплывает слиток с «+N», камера к пню, если
## он вне кадра, и золото на счёт. Кто снёс — по добивающему (у стрелы — её
## стрелок), иначе — по последнему обидчику стражи
var rewarded: int = 0

func _killer_faction(attacker: Node) -> int:
	var a: Node = attacker
	if a == null or not is_instance_valid(a):
		a = _last_attacker
	if a == null or not is_instance_valid(a):
		return -1
	var f: Variant = a.get("faction")
	if f == null:
		var sh: Variant = a.get("shooter")
		if sh != null and is_instance_valid(sh):
			f = (sh as Node).get("faction")
	return int(f) if f != null else -1

func _reward_killer(attacker: Node) -> void:
	if _killer_faction(attacker) != Constants.FACTION_PLAYER:
		return
	rewarded = _SpawnL.LAIR_REWARD_GOLD
	ResourceManager.add_resource(Constants.FACTION_PLAYER, Constants.RESOURCE_GOLD,
		_SpawnL.LAIR_REWARD_GOLD)
	AudioManager.play_ui("banner_ready")
	var main = GameManager.main
	var at: Vector3 = global_position + Vector3(0.0, build_size.y * 0.8, 0.0)
	# ── ВСПЛЫТИЕ ИЗ ПУЛА МАРКЕРОВ (ТЗ 03.11.2026, третье письмо) ──────────
	# Слиток и «+5000» — слот общего пула FloatMarkers (узлы не создаются и не
	# удаляются); жизнь LAIR_REWARD_SEC 3 с, подъём LAIR_REWARD_RISE — малый,
	# с мягким замиранием к концу. Работает всегда, не только в режиме маркеров
	var fm = GameManager.float_markers()
	if fm != null:
		var ingot: Texture2D = load("res://assets/factions/humans/icons/hud/Gold_Resource.png")
		fm.spawn(at, ingot, "+%d" % _SpawnL.LAIR_REWARD_GOLD, Color(1.0, 0.85, 0.25),
			_SpawnL.LAIR_REWARD_SEC, _SpawnL.LAIR_REWARD_RISE, 1.2, fm.KIND_GOLD)
	# Пень вне кадра — камера к нему
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if cam != null and not cam.is_position_in_frustum(global_position) \
			and main != null and is_instance_valid(main):
		var rc: Variant = main.get("_camera")
		if rc != null and is_instance_valid(rc) and (rc as Node).has_method("jump_to"):
			(rc as Node).call("jump_to", global_position)
