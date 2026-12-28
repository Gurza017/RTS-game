extends Building
class_name Castle

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Roof := preload("res://scripts/RoofGarrison.gd")

## ── ГАРНИЗОН НА КРЫШЕ (ТЗ 14.09.2026) ─────────────────────────────────────
## Стрелковые отряды, вошедшие в здание, стоят НА КРЫШЕ: видны, стреляют с
## баффом высоты, ловят стрелы противника — общий модуль RoofGarrison для
## башни, бараков и крепости. Крепость держит два отряда на крыше сверх
## обычного лазарета для прочих родов; башня и бараки — по одному, только
## лучников. Хозяин задаёт раскладку через _roof_setup(); null — крыши нет
var _roof = null

func evo_art_key() -> String:
	return "castle" if building_id == "castle" else ("barracks" if building_id == "barracks" else "")

func evo_art_level() -> int:
	return clampi(def_level + 1, 1, 3)

func _roof_setup():
	# Крепость: 30 на настиле в центре, по 15 на башнях по краям
	var r = _Roof.new()
	r.setup(self, _Roof.LAYOUT_KEEP, int(_UCfg.ROOF_VISIBLE.get("castle", 60)),
		float(_UCfg.ROOF_FOOT_FRAC.get("castle", 0.66)), _UCfg.CASTLE_FLANK_FOOT_FRAC)
	return r

## Сколько стрелковых отрядов помещается на крышу
func roof_squads_max() -> int:
	if _OptB.roof_upgrade:
		var ds: int = _TTechC.def_roof_squads(self)
		if ds >= 0:
			return ds
	return int(_UCfg.ROOF_SQUADS.get(building_id, 0))

## Отряд этого рода войск садится НА КРЫШУ (а не в лазарет)
func roof_accepts(unit_type: String) -> bool:
	return _roof != null and unit_type == "archer" and roof_squads_max() > 0

func has_roof_garrison() -> bool:
	return _roof != null and _roof.squad_id() > 0

## ── ПРЯМОЙ ПРИКАЗ ГАРНИЗОНУ КРЫШИ (ТЗ 19.09.2026) ─────────────────────────
## Здание выделено, ПКМ по чужому отряду или постройке — весь стрелковый
## гарнизон переносит огонь на цель (RoofGarrison.order_fire). false — крыши
## нет, на ней пусто или цель не годится (своя, ничейная, мёртвая)
func order_roof_fire(target: Node3D) -> bool:
	if _roof == null or _roof.squad_id() <= 0:
		return false
	return bool(_roof.order_fire(target))

## Ручная цель гарнизона (null — авто-агро)
func roof_manual_target():
	return _roof.manual_target() if _roof != null else null

## Выпустить всех с крыши (ПКМ пустым выделением / кнопка). false — пусто
func release_roof() -> bool:
	if _roof == null or roof_owned():
		return false
	if _OptB.net_garrison and GameManager.net_cmd("unroof", {"b": self}):
		return true
	return bool(_roof.release_all())

## ── УЛУЧШЕНИЕ ОБОРОНЫ: СВОИ ЛУЧНИКИ НА КРЫШЕ (ТЗ 07.12.2026 вечер, ручка
## roof_upgrade) ── ручной посадки/высадки стрелков на крышу нет. Крепость и
## бараки покупают ступени (TowerTech.DEF_LEVELS): отряд(ы) лучников встают на
## крышу сами, постройка растёт и крепнет, на старших ступенях — урон и
## дальность. Башня держит своих лучников с рождения (Tower). Отряд крыши —
## «свой»: не выпускается, павшие возвращаются (потолок — roof_cap отряда),
## выбитый целиком — новая смена через ROOF_RESPAWN_SEC
const _TTechC := preload("res://scripts/defense/TowerTech.gd")
signal defended(level: int)
var def_level: int = 0
var _def_left: float = 0.0
var _def_total: float = 0.0
var _roof_seat_internal: bool = false
var _roof_respawn_t: float = 0.0
var _ai_upg_t: float = 0.0
var roof_respawns: int = 0             # стендам

func roof_owned() -> bool:
	return _TTechC.roof_owned(self)

## Сколько своих отрядов положено крыше сейчас (башня с баллистой — ноль)
func roof_want() -> int:
	return roof_squads_max()

## Первое заполнение крыши (не смена): у крепости и бараков лучников ставит
## def_apply, у башни — Tower._roof_first
var _roof_ever: bool = false
func _roof_first() -> void:
	pass

func def_levels() -> Array:
	return _TTechC.def_levels(building_id)

func def_max() -> int:
	return def_levels().size()

func def_next() -> Dictionary:
	var lv: Array = def_levels()
	if def_level >= lv.size():
		return {}
	return lv[def_level]

func def_cost() -> Dictionary:
	var n: Dictionary = def_next()
	var c := {}
	if n.is_empty():
		return c
	if float(n.get("cost_wood", 0.0)) > 0.0:
		c[Constants.RESOURCE_WOOD] = int(n["cost_wood"])
	if float(n.get("cost_stone", 0.0)) > 0.0:
		c[Constants.RESOURCE_STONE] = int(n["cost_stone"])
	if float(n.get("cost_gold", 0.0)) > 0.0:
		c[Constants.RESOURCE_GOLD] = int(n["cost_gold"])
	return c

func def_busy() -> bool:
	return _def_left > 0.0

func def_progress() -> float:
	if _def_total <= 0.0:
		return 0.0
	return clampf(1.0 - _def_left / _def_total, 0.0, 1.0)

func def_start() -> bool:
	if GameManager.net_cmd("bld_up", {"b": self, "m": "def_start"}):
		return true
	# Общая очередь здания (ТЗ 17.12.2026, bld_queue_unified): ступень встаёт
	# за наймом и прочими улучшениями, часы пойдут, когда дойдёт очередь
	if bq_on():
		return bq_add("def")
	if def_busy() or is_dead() or is_in_group("construction_sites"):
		return false
	var n: Dictionary = def_next()
	if n.is_empty():
		return false
	var c: Dictionary = def_cost()
	if not ResourceManager.can_afford(faction, c):
		return false
	ResourceManager.spend(faction, c)
	_def_total = maxf(float(n.get("time", 0.0)), 0.01)
	_def_left = _def_total
	set_process(true)
	return true

func def_cancel() -> bool:
	if GameManager.net_cmd("bld_up", {"b": self, "m": "def_cancel"}):
		return true
	if bq_on():
		var qi: int = bq_find("def")
		if qi >= 0:
			return cancel_order_at(qi)
	if not def_busy():
		return false
	var c: Dictionary = def_cost()
	for k in c:
		ResourceManager.add_resource(faction, int(k), float(c[k]))
	_def_left = 0.0
	_def_total = 0.0
	return true

## Общая очередь здания (Building.bq_*): ступень обороны как вид улучшения
func _bq_can(kind: String, key: String) -> bool:
	if kind == "def":
		return not def_busy() and not def_next().is_empty()
	return super._bq_can(kind, key)

func _bq_cost(kind: String, key: String) -> Dictionary:
	return def_cost() if kind == "def" else super._bq_cost(kind, key)

func _bq_time(kind: String, key: String) -> float:
	return float(def_next().get("time", 0.0)) if kind == "def" else super._bq_time(kind, key)

func _bq_start_native(order: Dictionary) -> int:
	if String(order["upg"]) != "def":
		return super._bq_start_native(order)
	if def_busy():
		return 2
	var n: Dictionary = def_next()
	if n.is_empty():
		return 0
	_def_total = maxf(float(n.get("time", 0.0)), 0.01)
	_def_left = _def_total
	set_process(true)
	return 1

func _bq_native_busy(order: Dictionary) -> bool:
	return def_busy() if String(order["upg"]) == "def" else super._bq_native_busy(order)

func _bq_native_progress(order: Dictionary) -> float:
	return def_progress() if String(order["upg"]) == "def" else super._bq_native_progress(order)

func _bq_cancel_native(order: Dictionary) -> void:
	if String(order["upg"]) == "def":
		def_cancel()
	else:
		super._bq_cancel_native(order)

## Поднять ступень обороны до level: запас, рост рисунка, лучники на крышу.
## spawn = false — загрузка сейва (отряды крыши приедут из файла)
func def_apply(level: int, spawn: bool = true) -> void:
	var lv: Array = def_levels()
	level = clampi(level, 0, lv.size())
	var base_hp: float = _UCfg.building_stat(building_id, "max_hp", max_health) * hp_mult()
	var grow: float = 0.0
	while def_level < level:
		var d: Dictionary = lv[def_level]
		var add: float = base_hp * float(d.get("hp_add", 0.0))
		max_health += add
		current_health += add
		def_level += 1
	for i in range(def_level):
		grow += float((lv[i] as Dictionary).get("grow", 0.0))
	var g: float = 1.0 + grow
	if not is_equal_approx(scale.x, g):
		scale = Vector3(g, g, g)
	_update_hp_bar()
	_roof_ever = true
	if spawn:
		_roof_fill(false)
	else:
		_roof_respawn_t = 0.0
	set_process(true)
	evo_refresh()
	_roof_top_sync(spawn)
	defended.emit(def_level)

## ── ВЕРХНЯЯ СТУПЕНЬ: НАСТИЛ ЗАНЯТ ЦЕЛИКОМ (ТЗ 19.12.2026, roof_fill_top) ──────
## У крепости и бараков на последней ступени обороны стрелков столько, сколько
## вмещает настил её рисунка (RoofGarrison.deck_capacity): отряд крыши растёт
func roof_fill_top() -> bool:
	return _OptB.roof_fill_top and roof_owned() and (building_id == "castle" or building_id == "barracks") \
		and def_max() > 0 and def_level >= def_max()

## Стрелков в одном своём отряде крыши на текущей ступени
func roof_squad_men() -> int:
	var one: int = _TTechC.roof_men(building_id)
	if _roof != null and roof_fill_top():
		var c: int = int(_roof.deck_capacity())
		if c > 0:
			return maxi(one, int(ceil(float(c) / float(maxi(roof_want(), 1)))))
	return one

## После смены рисунка: потолок крыши и отрядов — под полный настил; spawn —
## прибавка встаёт сразу (павшие по-прежнему возвращаются своим темпом)
func _roof_top_sync(spawn: bool) -> void:
	if _roof == null or not roof_fill_top():
		return
	var per: int = roof_squad_men()
	_roof.cap = maxi(int(_roof.cap), per * maxi(roof_want(), 1))
	for g in garrison:
		var rec: Dictionary = g
		if not bool(rec.get("roof", false)):
			continue
		var sid: int = int(rec["sid"])
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		var was: int = int((sq as Dictionary).get("roof_cap", per))
		(sq as Dictionary)["roof_cap"] = per
		(sq as Dictionary)["full"] = per
		if spawn:
			for _i in range(maxi(per - was, 0)):
				_revive_one(sid, String(rec["type"]))
	# Раскладка сменилась вместе с потолком: уже стоящие спрайты — на новые места
	_roof.relayout()
	_roof_acc = ROOF_TICK_FORCE

## Сколько своих стрелков сейчас на крыше
func roof_men_now() -> int:
	var n := 0
	for g in garrison:
		if bool((g as Dictionary).get("roof", false)):
			n += (GameManager.squads.get(int((g as Dictionary)["sid"]), {}).get("members", []) as Array).size()
	return n

## Сколько своих отрядов сейчас на крыше (записи garrison с признаком roof)
func roof_owned_count() -> int:
	var n := 0
	for g in garrison:
		if bool((g as Dictionary).get("roof", false)):
			n += 1
	return n

## Добрать своих лучников на крышу до roof_squads_max(). relief — смена после
## гибели отряда: встаёт ROOF_RESPAWN_MEN человек, остальные вернутся сами
func _roof_fill(relief: bool) -> int:
	if not roof_owned() or _roof == null or is_dead():
		return 0
	var mn: Node = GameManager.main
	if mn == null or not is_instance_valid(mn) or not mn.has_method("_spawn_squad_block"):
		return 0
	var made := 0
	var cap_n: int = roof_squad_men()
	var guard := 0
	while roof_owned_count() < roof_want() and guard < 4:
		guard += 1
		var gate: Vector3 = _gate_position()
		var front: Vector3 = gate - global_position
		front.y = 0.0
		front = front.normalized() if front.length_squared() > 1e-4 else Vector3.BACK
		var side := Vector3(-front.z, 0.0, front.x)
		var n_men: int = mini(_TTechC.ROOF_RESPAWN_MEN, cap_n) if relief else cap_n
		var sid: int = int(mn.call("_spawn_squad_block", "archer", faction, gate + front * 1.2, front, side,
			n_men, 5, squad_spacing))
		if sid <= 0:
			break
		var sq: Variant = GameManager.squads.get(sid)
		if sq != null:
			(sq as Dictionary)["roof_cap"] = cap_n
			(sq as Dictionary)["full"] = cap_n
		if not roof_seat(sid):
			# Не сели (нет места, крыша занята) — отряд не остаётся у ворот
			for m in GameManager.squad_members(sid).duplicate():
				if m != null and is_instance_valid(m):
					(m as Node).queue_free()
			break
		made += 1
	return made

## Свои стрелки сходят с крыши обычным отрядом (башне ставят баллисту)
func _roof_evict() -> void:
	for i in range(garrison.size() - 1, -1, -1):
		var rec: Dictionary = garrison[i]
		if not bool(rec.get("roof", false)):
			continue
		var sid: int = int(rec["sid"])
		garrison.remove_at(i)
		var sq: Variant = GameManager.squads.get(sid)
		if sq != null:
			(sq as Dictionary).erase("roof_cap")
		_release_members(sid)

## Посадить отряд на крышу внутренним путём (без приказа игрока)
func roof_seat(sid: int) -> bool:
	_roof_seat_internal = true
	var ok: bool = garrison_now(sid, 1)
	_roof_seat_internal = false
	return ok

## Нужен ли такт ради обороны: идут работы, не хватает отряда на крыше, ИИ копит
func _def_tick_needed() -> bool:
	if not _OptB.roof_upgrade:
		return false
	if _def_left > 0.0:
		return true
	if roof_owned() and _roof != null and roof_owned_count() < roof_want():
		return true
	return _OptB.roof_upgrade_ai and Constants.is_ai_side(faction) and _ai_can_upgrade()

func _ai_can_upgrade() -> bool:
	return def_level < def_max()

## ИИ: купить следующую ступень, если ресурсов с запасом
func _ai_try_upgrade() -> void:
	if def_busy() or def_level >= def_max():
		return
	var c: Dictionary = def_cost()
	var need := {}
	for k in c:
		need[k] = float(c[k]) * _TTechC.AI_UPG_RESERVE
	if ResourceManager.can_afford(faction, need):
		def_start()

func _def_process(delta: float) -> void:
	if _def_left > 0.0:
		_def_left -= delta
		if _def_left <= 0.0:
			_def_left = 0.0
			_def_total = 0.0
			def_apply(def_level + 1)
	if roof_owned() and _roof != null and not is_in_group("construction_sites"):
		if roof_owned_count() < roof_want():
			if not _roof_ever:
				_roof_ever = true
				_roof_first()
			_roof_respawn_t += delta
			if _roof_respawn_t >= _TTechC.ROOF_RESPAWN_SEC:
				_roof_respawn_t = 0.0
				roof_respawns += _roof_fill(true)
		else:
			_roof_respawn_t = 0.0
	if _OptB.roof_upgrade_ai and Constants.is_ai_side(faction):
		_ai_upg_t += delta
		if _ai_upg_t >= _TTechC.AI_UPG_EVERY_SEC:
			_ai_upg_t = 0.0
			_ai_try_upgrade()

const GLB_PATH    := "res://assets/models/castle.glb"
const MODEL_SCALE := 1.0

const GOLD_INCOME   := 5.0
const GOLD_INTERVAL := 10.0

var _gold_timer: float = 0.0

func _ready() -> void:
	_configure()
	_roof = _roof_setup()
	super._ready()

## ── НАСТРОЙКА ПОЛЕЙ ВЫНЕСЕНА ИЗ _ready() РАДИ НАСЛЕДНИКОВ ──────────────────
## Хижина гоблинов наследует Замок ради его гарнизона (принять, спрятать,
## лечить, доукомплектовать, выпустить), но она не замок: у неё своя картинка,
## свой запас жизни и нет склада. GDScript не умеет звать метод «через голову»
## родителя — наследник не может вызвать Building._ready(), минуя Castle._ready().
## Поэтому всё, что наследник обязан заменить, живёт в отдельном методе, а
## _ready() остаётся общим для обоих
func _configure() -> void:
	building_id  = "castle"
	sprite_path  = "res://assets/sprites/buildings/castle.png"
	# Запас жизни и габарит — из единого конфига (BUILDINGS["castle"])
	max_health   = _UCfg.building_stat("castle", "max_hp", 800.0)
	build_size   = _UCfg.building_size("castle", Vector3(8.0, 6.0, 8.0))
	is_dropoff   = true
	display_name = String(_UCfg.building_cfg("castle").get("name", "Замок"))
	squad_size   = 1
	squad_cols   = 4
	squad_spacing = 0.35
	spawn_offset = Vector3(0.0, 0.0, GATE_DISTANCE)

# ─────────────────────────────────────────────────────────────────────────────
# ВОРОТА — ТАМ, ГДЕ ОНИ НАРИСОВАНЫ
#
# ИСТОРИЯ ЭТОГО МЕСТА, ПОТОМУ ЧТО ОНА ПОУЧИТЕЛЬНА. Сначала spawn_offset был
# прибит к (0, 0, +6.5) — жёстко на юг в мировых осях; для замка ИИ, стоящего
# в противоположном углу, это направление ПРОЧЬ от противника, и каждый отряд
# уходил в тыловой лес («войска застревают в лесу за крепостью»). Лечение —
# «ворота к середине карты» (front_dir) — сняло тот симптом и завело новый:
# картинка замка прибита фасадом к мировому +Z и от положения на карте не
# зависит, поэтому ворота уезжали в сторону от НАРИСОВАННОЙ надвратной башни,
# и отряд выходил из угла здания.
#
# Оба раза чинили НАПРАВЛЕНИЕ, тогда как правильный ответ — не направление, а
# ПРИВЯЗКА: ворота стоят там, где они нарисованы, то есть у фасада (+Z), и
# теперь это выражено узлом SpawnPoint (см. Building), а не формулой.
#
# Считается ЛЕНИВО, в момент использования: позиция замка задаётся уже ПОСЛЕ
# add_child(), и в _ready() её ещё нет.
# ─────────────────────────────────────────────────────────────────────────────
const GATE_DISTANCE := 6.5

## У ЗАМКА ОТ БАЗОВОГО ПОВЕДЕНИЯ ОТЛИЧАЕТСЯ ТОЛЬКО ВЫНОС ВОРОТ.
## Направление задаёт нарисованный фасад (Building.facade_dir), а не положение
## замка на карте: правило «фасад к середине карты» здесь и было ошибкой —
## картинка замка прибита к мировому +Z, и ворота уезжали от неё в сторону
## ── НО НЕ ДАЛЬШЕ ПЕРИМЕТРА РИСУНКА (разбор — в Building.gate_depth) ────────
## GATE_DISTANCE выведен из коробки замка (8 м), а нарисован он на 8.66 м в
## ширину, то есть полуширина рисунка 4.33 — на два метра ближе. Отряд честно
## возникал за кольцом, на пустой траве
## …И НЕ ДАЛЬШЕ GATE_MAX_DEPTH ОТ СТЕНЫ (спринт 19, письмо 9): у замка
## рисунок 8.66 м в ширину, и ворота по нему стояли в 4.8 м от центра —
## «точка появления далеко от стены» на скриншоте владельца
func gate_depth() -> float:
	var d: float = GATE_DISTANCE
	if _draw_half_w >= 0.0:
		d = minf(GATE_DISTANCE, _draw_half_w + GATE_CLEARANCE)
	return minf(d, GATE_MAX_DEPTH + GATE_CLEARANCE)

# ═════════════════════════════════════════════════════════════════════════════
# ГАРНИЗОН: ПОПОЛНЕНИЕ И ЛЕЧЕНИЕ ОТРЯДОВ
# ═════════════════════════════════════════════════════════════════════════════
# Отряд, отправленный в Замок, заходит внутрь и пропадает с карты. Там ему
# лечат раненых и МЕДЛЕННО восстанавливают погибшие модели, пока отряд снова
# не станет полным (до unit_stats_config.squad_size).
#
# Числа — в конфиге: GARRISON_SQUAD_LIMIT / GARRISON_HEAL_PER_SEC /
# GARRISON_REVIVE_SECONDS / GARRISON_ENTER_RADIUS.
#
# Записи: {"sid": int, "type": String, "revive": float}
var garrison: Array = []          # отряды ВНУТРИ замка
var _incoming: Array = []         # отряды, которые ещё идут ко входу

## ── БОЕЦ ИСЧЕЗАЕТ У ДВЕРЕЙ, А НЕ ЗА ПЯТЬ МЕТРОВ ДО НИХ ──────────────────────
## Жалоба владельца со скриншотом: «точка входа находится не у ворот крепости, а
## сильно ниже — прямо в чистом поле».
##
## Так и было по арифметике. Ворота стоят на переднем крае НАРИСОВАННОГО
## основания (Building.gate_depth, у замка это 5.23 м от центра), а зачисление
## внутрь шло по допуску GARRISON_ENTER_RADIUS = 5 м ВОКРУГ ворот. Отряд идёт с
## поля, то есть подходит с дальней стороны, — значит боец пропадал с экрана,
## едва оказавшись в 10 м от центра замка, метрах в пяти от его нарисованного
## края. Замер (зонд qa_keep): нарисованная точка вошедшего — (−90, 99) при
## замке в (−90, 90) и воротах в (−90, 95.2).
##
## РАДИУС ДВЕРЕЙ ВЫВЕДЕН, А НЕ ПОДОБРАН. До самой точки ворот доходит только
## ГОЛОВА очереди — остальных держит разбор наложения, — а голове хватает
## допуска прибытия плюс пары строевых интервалов. Очередь при этом не
## застаивается: вошедший освобождает место следующему тем же кадром.
func _door_radius() -> float:
	return Unit.ARRIVE_RADIUS + squad_spacing * 2.0

## ── НО СТОЯТЬ У ДВЕРЕЙ ВЕЧНО НИКТО НЕ ОБЯЗАН ────────────────────────────────
## Тугой радиус — это про КАРТИНКУ, и платить за неё зависшим отрядом нельзя.
## Отставший, которого не пускает к воротам чужая толпа, ствол или собственный
## обоз, через DOOR_PATIENCE секунд зачисляется по прежнему, широкому допуску из
## конфига. То есть GARRISON_ENTER_RADIUS не отменён — он стал СТРАХОВКОЙ, а не
## обычным путём, и мягкой блокировки, от которой тут однажды уже лечились
## (см. «ПРИХОД СЧИТАЕТСЯ ОТ ВОРОТ» ниже), не возвращается
## 8.0 → 2.5 (ТЗ 29.09.2026, блок 2): «неадекватная задержка, как будто долго
## поднимаются по невидимой лестнице» — хвост толпы ждал восемь секунд
const DOOR_PATIENCE := 2.5
## Потолок продления отхода по дороге в замок (ТЗ 21.10.2026): лог партии —
## худший честный поход 77 с
const GARRISON_TRIP_MAX_SEC := 150.0

## Когда отряд встал в очередь ко входу, ticks_msec. Ключ — sid
var _incoming_at: Dictionary = {}
## Идущий ко входу сядет НА КРЫШУ (true) или в лазарет (false). Ключ — sid
var _incoming_roof: Dictionary = {}
## Кому уже сказано в телеметрию, что терпение у дверей вышло. Ключ — sid
var _patience_told: Dictionary = {}

## ── КРЫША ИЛИ ЛАЗАРЕТ — ПРИЗНАК ЗАПИСИ, А НЕ РОДА ВОЙСК (ТЗ 29.09.2026) ──
## Стрелковый отряд при ПОЛНОЙ крыше не отвергается, а садится в лазарет как
## любой другой: лечится, пополняется и выходит сам. Поэтому «на крыше ли
## отряд» спрашивают у записи (roof) или у заявки (_incoming_roof), а не у
## roof_accepts(type): по роду войск оба отряда — лучники
func squad_on_roof(sid: int) -> bool:
	var i: int = _slot_of(sid)
	if i >= 0:
		return bool((garrison[i] as Dictionary).get("roof", false))
	return bool(_incoming_roof.get(sid, false))

## Телеметрия гарнизона (ТЗ 29.09.2026, п. 4): заявка, отказ с причиной,
## терпение у дверей, отмена, вход, выпуск
func _tm(kind: String, sid: int, extra: Dictionary = {}) -> void:
	var d: Dictionary = {"bld": building_id, "fac": faction, "sid": sid}
	for k in extra.keys():
		d[k] = extra[k]
	GameManager.tm_event(kind, d)

## Отказ «нет места» — в телеметрию не чаще раза в 15 с на отряд
const REFUSED_TELL_MS := 15000
var _refused_told: Dictionary = {}

## Свежий билет застрявшим — не чаще раза в секунду на отряд
var _kick_ms: Dictionary = {}
func _kick_due(sid: int) -> bool:
	var now: int = Unit.game_ms()
	if now - int(_kick_ms.get(sid, -100000)) < 2000:
		return false
	_kick_ms[sid] = now
	return true

## Дожим ВСТАВШЕГО у двери (см. _process_garrison) — раз в IDLE_KICK_MS на
## отряд; срок считается от прошлого дожима, кадр в кадр не идёт
const IDLE_KICK_MS := 1000
var _idle_kick_ms: Dictionary = {}
func _idle_kick_due(sid: int) -> bool:
	var now: int = Unit.game_ms()
	var last: Variant = _idle_kick_ms.get(sid)
	if last != null and now - int(last) < IDLE_KICK_MS:
		return false
	_idle_kick_ms[sid] = now
	return true

## Сколько секунд отряд стоит в очереди ко входу (0 — не в очереди)
func _queue_secs(squad_id: int) -> float:
	var since: Variant = _incoming_at.get(squad_id)
	if since == null:
		return 0.0
	return snappedf(float(Unit.game_ms() - int(since)) * 0.001, 0.1)

func _enter_radius(squad_id: int) -> float:
	var door: float = minf(_door_radius(), _UCfg.GARRISON_ENTER_RADIUS)
	# Идущий доходит до дверей всегда; широкий допуск — только вставшему
	# (упёрся в своих), см. ветку patient в такте гарнизона
	if _OptB.door_patience_at_gate:
		return door
	var since: Variant = _incoming_at.get(squad_id)
	if since == null:
		return door
	if float(Unit.game_ms() - int(since)) * 0.001 < DOOR_PATIENCE:
		return door
	return _UCfg.GARRISON_ENTER_RADIUS

## ── ТЕРПЕНИЕ У ДВЕРЕЙ СЧИТАЕТСЯ ОТ ПРИХОДА К ДВЕРЯМ (ТЗ 25.11.2026, вечер,
## п. 1; ручка door_patience_at_gate) ── часы шли от ЗАЯВКИ (клика), а дорога
## почти всегда дольше DOOR_PATIENCE: к воротам отряд приходил уже
## «потерявшим терпение», и бойцы пропадали по широкому допуску — в 5 м от
## точки ворот, не дойдя до нарисованной стены («входит раньше и в стороне»).
## Теперь часы стартуют, когда первый боец отряда встал у дверей (в радиусе
## двери плюс DOOR_NEAR_PAD): голова входит в двери, хвост — через терпение
const DOOR_NEAR_PAD := 1.5
var _door_at: Dictionary = {}       # sid → game_ms первого бойца у дверей
var door_wide_absorbs: int = 0     # стендам: вошло по широкому допуску (не у дверей)
func _door_secs(squad_id: int) -> float:
	var since: Variant = _door_at.get(squad_id)
	if since == null:
		return 0.0
	return float(Unit.game_ms() - int(since)) * 0.001

## ── РУЧКИ ГАРНИЗОНА, КОТОРЫЕ ПЕРЕОПРЕДЕЛЯЕТ НАСЛЕДНИК ──────────────────────
## Башня (Tower.gd) принимает только лучников, один отряд и не выпускает
## вылеченных сама. Развилок `if building_id == "tower"` внутри замка нет
## намеренно: у каждого наследника свой ответ, а замок о них не знает

## Сколько отрядов помещается внутрь
func garrison_limit() -> int:
	if split_slots():
		return heal_limit() + roof_squads_max()
	return _UCfg.GARRISON_SQUAD_LIMIT

## Есть ли место ещё одному отряду (внутри + идущие по заявке).
## Крепость 2 + 8 — место ЛЕЧЕНИЯ, и только если у стены нет очереди: иначе
## первым заходит голова очереди (её пускает сама крепость, _heal_wait_tick)
func garrison_has_room() -> bool:
	if split_slots():
		_heal_wait_prune()
		return heal_count() < heal_limit() and _heal_wait.is_empty()
	return garrison.size() + _incoming.size() < garrison_limit()

# ═════════════════════════════════════════════════════════════════════════════
# 2 + 8: «ГАРНИЗОН» И «ЛЕЧЕНИЕ» РАЗДЕЛЬНО (ТЗ 23.11.2026, макет
# docs/castle_slots_mockup_2026-11-23, ручка perf_config.castle_slots_2_8)
# ═════════════════════════════════════════════════════════════════════════════
# Только ГЛАВНАЯ крепость (building_id "castle", игрок и красный): башня,
# бараки, хижины и кузница орды наследуют Castle ради гарнизона, но у них
# building_id свой — их правила прежние.
#   • «Гарнизон» — ROOF_SQUADS["castle"] (2) мест на крыше, ТОЛЬКО лучники и
#     ТОЛЬКО ручной ПКМ выделенными (request_garrison(..., manual = true)) или
#     явная посадка garrison_now(sid, 1) (стартовые лучники красного, сейв).
#   • «Лечение» — GARRISON_SQUAD_LIMIT (8) мест: любой род, все прочие пути
#     («В замок» [F1], очередь после паники, отход легенды, отход ИИ, ПКМ
#     не-лучниками и лучниками при полной крыше). Лучник здесь не стреляет и
#     выходит сам, вылечившись.
#   • Лимиты раздельные: крыша не съедает места лечения.
#   • ОЧЕРЕДЬ: лечение полно — отряд встаёт у стены на СВОЁ место ожидания
#     (heal_wait_spot, дуга вокруг крепости в стороне от ворот, место выдаётся
#     один раз и не переезжает), над ним белый «!» (StateMarkers.KIND_QUEUE),
#     освободилось место — крепость сама пускает ГОЛОВУ очереди
#     (GameManager.heal_queue_admit), пришедшие позже вперёд не проходят.
func split_slots() -> bool:
	return _OptB.castle_slots_2_8 and building_id == "castle"

## Мест «Лечения»
func heal_limit() -> int:
	if _OptB.roof_upgrade:
		var hs: int = _TTechC.def_heal_slots(self)
		if hs >= 0:
			return hs
	return _UCfg.GARRISON_SQUAD_LIMIT

## Отрядов в «Лечении»: внутри и идущих к воротам с признаком «не крыша»
func heal_count() -> int:
	var n := 0
	for g in garrison:
		if not bool((g as Dictionary).get("roof", false)):
			n += 1
	for s in _incoming:
		if not bool(_incoming_roof.get(s, false)):
			n += 1
	return n

## Отрядов в «Гарнизоне» (на крыше и идущих на крышу)
func roof_count() -> int:
	return int(_roof.squads()) if _roof != null else 0

## Очередь лечения у стены: sid по порядку прихода; голова заходит первой
var _heal_wait: Array = []
## sid → номер места ожидания (выдаётся при постановке, не переезжает)
var _heal_spot: Dictionary = {}
var _heal_wait_acc: float = 0.0
## Стендам и телеметрии: сколько голов очереди крепость впустила сама
var heal_wait_admits: int = 0
const HEAL_WAIT_TICK_SEC := 0.25
## Места ожидания: от кольца крепости, м; шаг кольца мест, м; углы от фасада, °
const HEAL_SPOT_GAP := 9.0
const HEAL_SPOT_RING_STEP := 13.0
const HEAL_SPOT_DEG := [55.0, 105.0, 155.0]

## Встать в очередь (повторно — без изменений). Ответ — номер в очереди (0 — голова)
func heal_wait_join(sid: int, from: Vector3 = Vector3.INF) -> int:
	var i: int = _heal_wait.find(sid)
	if i >= 0:
		return i
	_heal_wait.append(sid)
	var used: Dictionary = {}
	for k in _heal_spot:
		used[int(_heal_spot[k])] = true
	var spot := 0
	while used.has(spot):
		spot += 1
	# Из свободных мест ближнего кольца — ближайшее к пришедшему: отряд не
	# обходит крепость кругом под ударами (qa_heal_wait C)
	if from.is_finite():
		var best_d := INF
		var lim: int = (spot / 6 + 1) * 6
		for c in range(spot, lim):
			if used.has(c):
				continue
			var cp: Vector3 = _heal_spot_pos(c)
			var dd: float = Vector2(cp.x - from.x, cp.z - from.z).length_squared()
			if dd < best_d:
				best_d = dd
				spot = c
	_heal_spot[sid] = spot
	_tm("heal_wait_join", sid, {"pos": _heal_wait.size() - 1, "spot": spot})
	set_process(true)
	return _heal_wait.size() - 1

## Номер в очереди (-1 — не стоит)
func heal_wait_index(sid: int) -> int:
	return _heal_wait.find(sid)

func heal_wait_size() -> int:
	return _heal_wait.size()

func heal_wait_list() -> Array:
	return _heal_wait.duplicate()

## Точка ожидания отряда у стены (Vector3.INF — не в очереди). Дуга по обе
## стороны от фасада (ворота свободны), по 6 мест на кольцо
func heal_wait_spot(sid: int) -> Vector3:
	var v: Variant = _heal_spot.get(sid)
	if v == null:
		return Vector3.INF
	return _heal_spot_pos(int(v))

func _heal_spot_pos(idx: int) -> Vector3:
	var ring: int = idx / 6
	var j: int = idx % 6
	var sgn: float = 1.0 if j % 2 == 0 else -1.0
	var ang: float = deg_to_rad(float(HEAL_SPOT_DEG[j / 2])) * sgn
	var f: Vector3 = facade_dir()
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.BACK
	var d: Vector3 = f.rotated(Vector3.UP, ang)
	var r: float = ring_radius() + HEAL_SPOT_GAP + float(ring) * HEAL_SPOT_RING_STEP
	var p: Vector3 = global_position + d * r
	p.y = 0.0
	return p

func _heal_wait_drop(sid: int) -> void:
	var i: int = _heal_wait.find(sid)
	if i >= 0:
		_heal_wait.remove_at(i)
	_heal_spot.erase(sid)

## Снять из очереди ушедших (приказ игрока, гибель, ушёл в другую крепость)
func _heal_wait_prune() -> void:
	var i: int = _heal_wait.size() - 1
	while i >= 0:
		var sid: int = int(_heal_wait[i])
		if not GameManager.squad_heal_waits_at(sid, self):
			_heal_wait.remove_at(i)
			_heal_spot.erase(sid)
		i -= 1

## Голова очереди — та, кому можно занять освободившееся место
func _heal_head_ok(sid: int) -> bool:
	_heal_wait_prune()
	return _heal_wait.is_empty() or int(_heal_wait[0]) == sid

## Такт очереди: место освободилось — голова заходит сама
func _heal_wait_tick(delta: float) -> void:
	_heal_wait_acc += delta
	if _heal_wait_acc < HEAL_WAIT_TICK_SEC:
		return
	_heal_wait_acc = 0.0
	_heal_wait_prune()
	var guard := 0
	while not _heal_wait.is_empty() and heal_count() < heal_limit() and guard < 8:
		guard += 1
		var head: int = int(_heal_wait[0])
		if GameManager.heal_queue_admit(head, self):
			heal_wait_admits += 1
		# Не взялся (отряд пуст, приказ снят) — из очереди вон, иначе застопорит
		_heal_wait_drop(head)

## Годится ли отряд этого рода войск
func garrison_accepts(_unit_type: String) -> bool:
	return true

## Выходит ли вылеченный и полный отряд сам
func _auto_release() -> bool:
	return _UCfg.GARRISON_AUTO_RELEASE

## КРЕПОСТЬ ЛИ ЭТО. Замок и хижина орды — да; башня — нет. Спрашивают все,
## кому «замок» значит «столица»: зона застройки, кнопка «в замок», условие
## поражения, точка базы у ИИ. Проверка `is Castle` там больше не годится
func is_stronghold() -> bool:
	return true

## ── ОБЗОР КРЕПОСТИ ШИРЕ ОБЫЧНОГО ДОМА (заказ владельца 10.09.2026) ────────
## Башня переопределяет это своим TOWER_VISION, хижина орды — наследует
## крепостной: у неё та же роль центра базы
func vision_radius() -> float:
	return _UCfg.CASTLE_VISION

## Отправить отряд в Замок. false — гарнизон полон или отряд не годится
## run — бегом (кнопка/клавиша «в замок» [F1]: бег +30 %, ТЗ 10.10.2026);
## ПКМ по башне/крепости — обычным шагом (бег по двойному клику снят целиком)
## manual — ручной ПКМ выделенными по крепости (SelectionManager._try_garrison):
## у крепости 2 + 8 только он сажает лучников на крышу («Гарнизон»)
func request_garrison(squad_id: int, run: bool = true, manual: bool = false) -> bool:
	if squad_id <= 0:
		return false
	# Сеть, этап 3: у клиента посадку решает хост (ручка net_garrison)
	if _OptB.net_garrison and GameManager.net_cmd("garrison", {"b": self, "sid": squad_id, "run": run, "manual": manual}):
		return true
	if _slot_of(squad_id) >= 0 or _incoming.has(squad_id):
		return true                        # уже идёт или уже внутри
	var utype: String = GameManager.squad_type(squad_id)
	var split: bool = split_slots()
	var split_roof := false
	var split_full := false
	if split:
		split_roof = manual and roof_accepts(utype) and _roof.squads() < roof_squads_max() and not roof_owned()
		split_full = not split_roof and (heal_count() >= heal_limit() or not _heal_head_ok(squad_id))
	if (split and split_full) or (not split and garrison.size() + _incoming.size() >= garrison_limit()):
		# Отряд у ворот переспрашивает раз в 2 с (очередь «в замок») — в
		# телеметрию отказ идёт раз в REFUSED_TELL_MS на отряд (лог 22.10:
		# 107 одинаковых отказов за две минуты)
		var told: Variant = _refused_told.get(squad_id)
		var now_t: int = Unit.game_ms()
		if told == null or now_t - int(told) >= REFUSED_TELL_MS:
			_refused_told[squad_id] = now_t
			_tm("garrison_refused", squad_id, {"type": utype, "why": "limit",
				"inside": garrison.size(), "incoming": _incoming.size()})
		return false
	if not garrison_accepts(utype):
		_tm("garrison_refused", squad_id, {"type": utype, "why": "type"})
		return false
	# ── КРЫША ПОЛНА — СТРЕЛКИ В ЛАЗАРЕТ, А НЕ ОТКАЗ (ТЗ 29.09.2026, п. 5) ──
	# Крыша вмещает ROOF_SQUADS стрелковых отрядов (ТЗ 14.09.2026); прежде
	# третий отряд лучников крепость НЕ ПРИНИМАЛА вовсе, хотя из восьми мест
	# лазарета заняты были два. Теперь он садится внутрь обычным отрядом:
	# лечится, пополняется, выходит сам. Башня и бараки этого пути не имеют:
	# у них garrison_limit == roof_squads_max, полная крыша = полный лимит
	var on_roof: bool = roof_accepts(utype) and _roof.squads() < roof_squads_max()
	if split:
		on_roof = split_roof
	if roof_owned():
		on_roof = false
	var members := GameManager.squad_members(squad_id)
	if members.is_empty():
		_tm("garrison_refused", squad_id, {"type": utype, "why": "empty"})
		return false
	if split:
		_heal_wait_drop(squad_id)
	_incoming.append(squad_id)
	_incoming_at[squad_id] = Unit.game_ms()
	_incoming_roof[squad_id] = on_roof
	_patience_told.erase(squad_id)
	absorb_worst_dist = 0.0
	_tm("garrison_request", squad_id, {"type": utype, "roof": on_roof, "men": members.size(),
		"dist": snappedf(GameManager.squad_centre_xz(squad_id).distance_to(Vector2(_gate_position().x, _gate_position().z)), 0.1)})
	GameManager.squad_mark_to_castle(squad_id, true)
	# РАЗМЕТКА СТРОЯ СНИМАЕТСЯ: отряд отходит, а не марширует квадратом, и
	# смыкание рядов по дороге к воротам только тормозило бы его
	GameManager.squad_clear_formation(squad_id)
	# Отряд идёт ко входу в РЕЖИМЕ ОТХОДА: без стойки, без цели, без перехвата
	# и сквозь чужие строи (см. Unit.begin_retreat)
	var gate := _gate_position()
	# ── ПРИКАЗ ХОДА К ВОРОТАМ — ПОРЦИЯМИ ПО КАДРАМ (ТЗ 19.11.2026) ───────────
	# Сторож тяжёлых кадров: отряд в 40-70 бойцов получал приказ с маршрутом
	# одним кадром — 17-30 мс. Отход (begin_retreat) ставится всем сразу, ход к
	# воротам первым GATE_ORDER_NOW — сразу, остальным — из _process по бюджету
	var gi := 0
	for m in members:
		var u := m as Unit
		u.drop_abilities()
		u.begin_retreat()
		if _OptB.garrison_order_slice and gi >= GATE_ORDER_NOW:
			_gate_q.append([u, run, squad_id, manual])
		else:
			u.command_move(gate, false, Vector3.ZERO, true, false, run)
		gi += 1
	set_process(true)
	return true

const GATE_ORDER_NOW := 4
const GATE_ORDER_USEC := 2000
## [боец, бегом ли, sid] — кому ход к воротам ещё не выдан
var _gate_q: Array = []
var _gate_qi: int = 0

func _gate_drain() -> void:
	var deadline: int = Time.get_ticks_usec() + GATE_ORDER_USEC
	var gate := _gate_position()
	while _gate_qi < _gate_q.size():
		var e: Array = _gate_q[_gate_qi]
		_gate_qi += 1
		var raw = e[0]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		# Отход отменён (приказ игрока, отказ замка) — ход к воротам не нужен
		if u == null or u.is_dead() or u.garrisoned or not u.retreating or not _incoming.has(int(e[2])):
			continue
		# ТЗ 30.11.2026: ход к воротам по ПКМ игрока — это и есть его приказ, а
		# не перехват (партия 29.11: отряд 190, 26 бойцов «internal_move_over_move»
		# без источника — порция очереди шла мимо метки player_castle_click)
		var pc0: String = GameManager.probes.ctx
		if e.size() > 3 and bool(e[3]):
			GameManager.probes.ctx = "player_castle_click"
		u.command_move(gate, false, Vector3.ZERO, true, false, bool(e[1]))
		GameManager.probes.ctx = pc0
		if Time.get_ticks_usec() >= deadline:
			break
	if _gate_qi >= _gate_q.size():
		_gate_q.clear()
		_gate_qi = 0

## ПОСАДИТЬ ОТРЯД ВНУТРЬ СРАЗУ, БЕЗ МАРША К ВОРОТАМ (15.09.2026).
## Для стартовой расстановки: башни и крыша крепости красного ИИ выходят на
## карту уже с лучниками. Те же ворота, что у request_garrison (лимит, род
## войск, вместимость крыши), тот же absorb_unit и та же запись в garrison —
## отличие ровно одно: бойцы не идут ко входу, а зачисляются здесь и сейчас.
## false — не годится или места нет; отряд тогда остаётся на карте
## roof (крепость 2 + 8): 1 — на крышу («Гарнизон»), 0 — в «Лечение», -1 —
## как раньше (лучник — на крышу, если там место). У прочих построек не читается
func garrison_now(squad_id: int, roof: int = -1) -> bool:
	# Свои стрелки крыши: внутренняя посадка (улучшение, смена, загрузка сейва)
	var prev_in: bool = _roof_seat_internal
	# У башни и бараков мгновенная посадка — всегда программная (старт ИИ, сейв,
	# стенд): ручной путь игрока идёт через request_garrison и отказан там
	if roof_owned() and (roof == 1 or not split_slots()):
		_roof_seat_internal = true
		if roof != 0:
			_roof_ever = true
	var ok_in: bool = _garrison_now_do(squad_id, roof)
	_roof_seat_internal = prev_in
	return ok_in

func _garrison_now_do(squad_id: int, roof: int = -1) -> bool:
	if squad_id <= 0 or _slot_of(squad_id) >= 0 or _incoming.has(squad_id):
		return false
	var utype: String = GameManager.squad_type(squad_id)
	var on_roof: bool = roof_accepts(utype) and _roof.squads() < roof_squads_max()
	# Свои стрелки крыши: на крышу — только внутренним путём (улучшение, смена,
	# загрузка сейва с признаком крыши)
	var own: bool = roof_owned()
	var inner: bool = _roof_seat_internal or roof == 1
	if own and not inner:
		on_roof = false
	if split_slots():
		if roof == 0:
			on_roof = false
		if not on_roof and heal_count() >= heal_limit():
			return false
	elif garrison.size() + _incoming.size() >= garrison_limit():
		return false
	if not garrison_accepts(utype):
		return false
	var members := GameManager.squad_members(squad_id)
	if members.is_empty():
		return false
	GameManager.squad_clear_formation(squad_id)
	for m in members:
		absorb_unit(m as Unit)
	garrison.append({"sid": squad_id, "type": utype, "revive": 0.0, "roof": on_roof})
	_note_roof(squad_id, on_roof)
	if own and on_roof:
		var osq: Variant = GameManager.squads.get(squad_id)
		if osq != null and not (osq as Dictionary).has("roof_cap"):
			(osq as Dictionary)["roof_cap"] = maxi(roof_squad_men(), members.size())
	set_process(true)
	return true

## Признак «на крыше» — и в запись отряда GameManager (сейв: SaveLoadManager
## кладёт его в файл и сажает отряд обратно туда же)
func _note_roof(squad_id: int, on_roof: bool) -> void:
	var raw: Variant = GameManager.squads.get(squad_id)
	if raw != null:
		(raw as Dictionary)["gar_roof"] = on_roof

## Индекс отряда в гарнизоне (-1 — его там нет)
func _slot_of(squad_id: int) -> int:
	for i in range(garrison.size()):
		if int((garrison[i] as Dictionary)["sid"]) == squad_id:
			return i
	return -1

## Убрать бойца с карты внутрь замка
## Стендам: самая большая дистанция от ворот, на которой бойца зачислили
## (сбрасывает request_garrison)
var absorb_worst_dist: float = 0.0

func absorb_unit(u: Unit) -> void:
	if u != null and is_instance_valid(u) and not u.garrisoned:
		absorb_worst_dist = maxf(absorb_worst_dist, u.global_position.distance_to(_gate_position()))
	if u == null or not is_instance_valid(u) or u.garrisoned:
		return
	u.garrisoned = true
	# Состав сменился — крыша пересобирается в этом же кадре (редкий такт)
	_roof_acc = ROOF_TICK_FORCE
	# ПРИНУДИТЕЛЬНО: отход кончился ПО ФАКТУ — боец у ворот, дальше идти некуда.
	# Обычный вызов отбился бы о замок времени (см. Unit.end_retreat)
	u.end_retreat(true)      # дошёл — режим отхода больше не нужен
	# Призрак «последнего выжившего» дошёл — мигание и невидимость для чужих
	# сняты здесь же (ТЗ 28.10.2026, блок 3); внутри его и так не видно
	u.end_last_stand()
	u.visible = false
	# ОБЯЗАТЕЛЬНО вместе с visible: картинка бойца — слот в общем MultiMesh, а он
	# не под узлом бойца и скрытием узла не гасится (см. Unit.leave_render)
	u.leave_render()
	# ЗДЕСЬ БЫЛО `u.collision_layer = 0`. У бойца больше нет физического тела
	# (Unit наследует Node3D, см. шапку Unit.gd), и присваивание валилось ошибкой
	# «Invalid assignment of property collision_layer» ПОСРЕДИ функции: всё, что
	# ниже, — снятие с тика, вычистка из сетки и из групп фракции — не
	# выполнялось вовсе. Отряд числился в замке, но продолжал жить на карте.
	u.set_draw(false)
	u.set_tick(false)
	# ── ВСЁ, ЧТО РИСУЕТСЯ НАД БОЙЦОМ, СНИМАЕТСЯ ВМЕСТЕ С НИМ ────────────────
	# Кольцо выделения, прицельная подсветка и полоска здоровья — это СЛОТЫ В
	# ОБЩИХ СЛОЯХ, а не дети узла: скрытием узла они не гаснут, а ездят по
	# НАРИСОВАННОЙ точке, которая у снятого с визуального тика бойца замерзает
	# навсегда. Разбор и замер — в GameManager.forget_on_map
	GameManager.forget_on_map(u)
	GameManager.unit_grid.remove(u)
	# Вне групп фракции боец не попадает ни в поиск целей, ни в подсчёты ИИ
	for g in Constants.UNIT_GROUPS.values():
		u.remove_from_group(String(g))
	u.state = Unit.State.IDLE
	u.global_position = global_position
	# ВНЕ КАРТЫ И ДЛЯ ЯДРА ТОЖЕ. GameManager.unit_grid — сетка GDScript, а цели
	# и стрелы ищут по СЕТКЕ ЯДРА (ArmyCore.FillGrid по живым строкам): без
	# снятия признака координаты вошедший оставался в ней на точке у ворот —
	# невидимый, но обстреливаемый (qa_tower B8в). Хозяин запоминается ради
	# переадресации урона (Unit.take_damage → absorb_damage_for)
	u.garrison_host = self
	u.set_off_map(true)

## Вернуть бойца на карту у ворот
func release_unit(u: Unit, at: Vector3) -> void:
	if u == null or not is_instance_valid(u) or not u.garrisoned:
		return
	u.garrisoned = false
	_roof_acc = ROOF_TICK_FORCE
	u.garrison_host = null
	u.visible = true
	# СТРОЙ НА ВЫХОДЕ НЕ ДОЛЖЕН ЛЕЧЬ В ОЗЕРО. Бойцы раскладываются по колоннам
	# и рядам от ворот (см. _release_members), и у замка на берегу часть слотов
	# приходится на воду. Поставленный в воду юнит ходьбой оттуда не выберется
	# сам — выносим точку выхода на сушу заранее
	var spot: Vector3 = GameManager.land_target(Vector3(at.x, 0.0, at.z))
	u.global_position = Vector3(spot.x, GameManager.get_terrain_height(spot.x, spot.z), spot.z)
	if u.faction == Constants.FACTION_PLAYER:
		u.add_to_group("player_units")
	else:
		u.add_to_group("enemy_units")
	u.set_draw(true)
	u.set_tick(true)
	# Слот в общей отрисовке выдаётся заново: пока боец сидел внутри, его там не было
	u.enter_render()
	# Строку ядра армии тоже надо поправить руками: бойца перенесли В ОБХОД тика
	# (см. Unit.sync_row), а по ней теперь считается и сетка соседей, и картинка
	u.sync_row()
	# Запас, подлеченный внутри (без пуша в ядро на каждый кадр), уезжает в
	# колонку hp один раз при выходе: монах ищет раненых по ней (14.09.2026)
	u._soa_push_stats()

## УДАР ПО УКРЫТОМУ БОЙЦУ ПРИНИМАЕТ ЗДАНИЕ (заказ владельца, 09.09.2026):
## запас жизни стен — единственное, что можно снести, пока гарнизон внутри.
## Броня бойца здесь не считается: здание её не имеет, а урон уже посчитан
## стрелком по своей формуле. Наследники (башня, хижина) получают то же
## правило без единой развилки
## Прямой удар по укрытому (снаряд, нацеленный до входа; брызги; вызов) —
## целиком в СТЕНЫ, минуя параллельный срез крыши: тот считается на стрелах,
## прилетевших ПО ЗДАНИЮ (Castle.take_damage), а не по бойцу внутри
func absorb_damage_for(_u: Unit, amount: float, attacker: Node3D = null) -> void:
	if is_dead() or amount <= 0.0:
		return
	last_hit_ms = Unit.game_ms()
	super.take_damage(amount, attacker)

## Вытряхнуть наружу тех членов отряда, кто уже успел зайти внутрь, не трогая
## приказов тех, кто остался снаружи. Нужно при ОТМЕНЕ похода в замок: иначе
## вошедшие остаются внутри без записи в `garrison`, то есть навсегда
func _spill_absorbed(squad_id: int) -> void:
	var gate := _gate_position()
	var side := Vector3(-spawn_offset.z, 0.0, spawn_offset.x)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var out: Array = []
	# Куда идти вышедшим — считаем ДО выпуска, по тем, кто остался снаружи:
	# после выпуска они сами стоят у ворот и утянули бы среднее на замок
	var sum := Vector3.ZERO
	var n := 0
	for m in GameManager.squad_members(squad_id):
		var u := m as Unit
		if u == null or not is_instance_valid(u):
			continue
		if u.garrisoned:
			out.append(u)
		else:
			sum += u.global_position
			n += 1
	var to: Vector3 = (sum / float(n)) if n > 0 else gate
	for i in range(out.size()):
		var u: Unit = out[i]
		var off := side * ((float(i) - float(out.size() - 1) * 0.5) * squad_spacing
			* (_UCfg.formation_spacing_mult(GameManager.squad_type(squad_id)) if _OptB.release_spacing_kind else 1.0))
		release_unit(u, gate + off)
		u.command_move(to + off, false, Vector3.ZERO)

## Выпустить отряд наружу. Возвращает false, если такого отряда внутри нет
func release_garrison(squad_id: int) -> bool:
	if _OptB.net_garrison and GameManager.net_cmd("ungarrison", {"b": self, "sid": squad_id}):
		return true
	var idx := _slot_of(squad_id)
	if idx < 0:
		return false
	if roof_owned() and bool((garrison[idx] as Dictionary).get("roof", false)):
		return false
	garrison.remove_at(idx)
	_release_members(squad_id)
	return true

## Вернуть бойцов отряда на карту и отправить их от ворот. Слот в garrison
## снимает ВЫЗЫВАЮЩИЙ — так авто-выход может убрать запись до обхода массива
func _release_members(squad_id: int) -> void:
	GameManager.squad_note_healed(squad_id)
	_tm("garrison_release", squad_id, {"men": GameManager.squad_members(squad_id).size()})
	if GameManager.probes != null:
		GameManager.probes.watch_release(squad_id)
	var gate := _gate_position()
	var exit_dir := spawn_offset
	exit_dir.y = 0.0
	exit_dir = exit_dir.normalized() if exit_dir.length() > 0.01 else Vector3.BACK
	# Уходят на точку сбора здания, если она назначена; иначе — от ворот
	var dest := gate + exit_dir * SQUAD_EXIT_DISTANCE
	if has_rally:
		dest = rally_point
	# ── ВЫЛЕЧЕННЫЕ ВСТАЮТ РЯДОМ, А НЕ ДРУГ НА ДРУГА (ТЗ 16.12.2026, п. 7) ────
	# Все отряды из лазарета получали ОДНУ точку (ворота + вынос или флажок):
	# три-четыре отряда копейщиков складывались в плотную кучу. Точка
	# проверяется на занятость тем же правилом, что точка сбора найма
	if _OptB.release_free_spot:
		dest = GameManager.free_squad_spot(squad_id, dest)
	# Оси блока — оси фасада и без разворота к флажку (ТЗ 29.09.2026, блок 2):
	# поворот давал «ромб», а плотная сетка 0.35 м рвалась разведением —
	# «выпадает неаккуратной полосой». Интервал — тот же, что у найма
	var spc: float = spawn_spacing(squad_spacing)
	# Шаг рода (ТЗ 21.11.2026, третье письмо, п. 1, release_spacing_kind)
	if _OptB.release_spacing_kind:
		spc *= _UCfg.formation_spacing_mult(GameManager.squad_type(squad_id))
	var members := GameManager.squad_members(squad_id)
	# КВАДРАТ, а не полоса шириной в squad_cols замка: вылеченный отряд выходит
	# тем же строем, каким его нанимали (см. Building.square_cols)
	var cols: int = square_cols(members.size(), squad_cols)
	var side := Vector3(-exit_dir.z, 0.0, exit_dir.x)
	# ── РАЗМЕТКА ОТДАЁТСЯ ОТРЯДУ, А НЕ ТОЛЬКО РАЗДАЁТСЯ ПОШТУЧНО ────────────
	# Раньше каждый выпущенный получал свою точку, а САМ ОТРЯД оставался без
	# `slots`. Для GameManager это «отряд, которого никогда не строили»: смыкание
	# рядов такому синтезирует форму с нуля, а до первого боя он так и идёт
	# бесформенной кучей — ровно то, что видно на скриншоте выхода из замка
	var slots: Array = []
	for i in range(members.size()):
		var u: Unit = members[i]
		var col: int = i % cols
		var row: int = i / cols
		# Смещение считается в ОСЯХ ВЫХОДА, а не в мировых: иначе отряд,
		# выходящий на восток, разворачивал бы строй боком к направлению марша
		var off := side * ((float(col) - float(cols - 1) * 0.5) * spc) \
			+ exit_dir * (float(row) * spc)
		u.formation_row = row
		release_unit(u, gate + off)
		# ПРИКАЗ ПОЛУЧАЮТ ВСЕ ЧЛЕНЫ ОТРЯДА, а не только те, кто сидел внутри:
		# часть могла остаться снаружи (сбилась по дороге, отменённый вход), и
		# без общего приказа отряд остаётся разорванным на две кучки, а знамя
		# уезжает со знаменосцем в одну из них
		# Из замка — БЕГОМ на точку сбора (ТЗ 29.09.2026, второе письмо, п. 2)
		u.command_move(dest + off, false, exit_dir, false, false, true)
		# И из «Защиты»: стойка фаланги бег запрещает, выход из замка — нет
		if not u.sprinting:
			u._set_sprinting(true)
		slots.append(dest + off)
	GameManager.squad_set_formation(squad_id, slots, exit_dir, false)
	# Из гарнизона к флажку — тоже через атаку (ТЗ 27.11.2026, п. 3)
	if has_rally:
		GameManager.rally_attack_move(squad_id, faction)

# ═════════════════════════════════════════════════════════════════════════════
# ЗАМОК ПАЛ — ГАРНИЗОН ВЫХОДИТ ИЗ РУИН
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО БЫЛО. Building._die() просто освобождал узел здания. Бойцы гарнизона при
# этом ЖИВЫ, но сняты со всего: невидимы, вне тика, вне групп фракции, вне
# сетки, и стоят в точке замка (см. absorb_unit). Здание исчезало — и они
# оставались невидимыми призраками навсегда: ни в бою, ни в подсчёте армии, ни
# на экране. Со стороны это и есть «юниты просто бесследно исчезают». Хуже того, отряд числился живым, и проверка победы его считала.
#
# ЧТО СТАЛО. Гарнизон честно вываливается наружу и продолжает драться. Из двух
# предложенных вариантов («успевают выбежать» / «гибнут в руинах») выбран
# первый: это защитники СВОЕЙ базы, они внутри лечились, а не прятались, и
# бесплатно удалять их — значит награждать нападающего за то, чего он не сделал.
# Кому выйти некуда (узел уже недействителен), тот и правда умирает.
#
# Отряды НА ПОДХОДЕ отменяются здесь же: их вели к воротам, которых больше нет,
# и без отмены они остались бы в режиме отхода, идущими в пустоту
func _die() -> void:
	if is_dead():
		return
	# Хижины орды наследуют Castle ради гарнизона и тоже «крепости» по
	# is_stronghold — лог партии 21.10 писал castle_fell 8 раз за 3 с при
	# сносе лагеря. Своё событие у хижины (ТЗ 21.10.2026, п. 5)
	if is_stronghold():
		var ev: String = "hut_fell" if faction == Constants.FACTION_GOBLIN else "castle_fell"
		GameManager.tm_event(ev, {"fac": int(faction), "kind": building_id})
	_evacuate_on_death()
	super._die()

## Пассивное золото — только у столицы; бараки и башня наследуют Castle ради
## гарнизона, а не ради казны
func _gives_gold() -> bool:
	return is_stronghold()

## ── КТО ПОЛУЧАЕТ УРОН: ЛУЧНИК НА КРЫШЕ ИЛИ СТЕНЫ ───────────────────────────
## Дальний бой (чужие луки, башни) — в лучника на крыше: погиб — тело у
## подножия со стрелой, на его место встаёт резервист; ближний бой — только
## в стены. Разделитель — дальность оружия нападающего (MELEE_RANGE_MAX)
const MELEE_RANGE_MAX := 5.0
## Сколько стрел укрытие принимает на себя — статистика стендов (ТЗ 19.09.2026)
var roof_hits: int = 0
var roof_hit_damage: float = 0.0
func take_damage(amount: float, attacker: Node = null) -> void:
	if is_dead() or amount <= 0.0:
		return
	# Удар по замку отмечается ДО крыши (охрана ИИ читает «замок под ударом»)
	last_hit_ms = Unit.game_ms()
	# ── ПАРАЛЛЕЛЬНЫЙ УРОН (ТЗ 19.09.2026, Parallel Damage Split) ─────────
	# Дальний бой по укреплению идёт ДВУМЯ РУСЛАМИ независимо: стены получают
	# полный (100 %) урон стрелы, и ТЕ ЖЕ стрелы бьют защитников на крыше со
	# срезом укрытия GARRISON_COVER_FRAC (0.5×). Прежнее «крыша приняла — стены
	# целы» снято: гарнизон гибнет медленнее, а здание ломается параллельно.
	# Ближний бой — только в стены, как и было
	if _roof != null and _ranged_attacker(attacker):
		var share: float = amount * _UCfg.GARRISON_COVER_FRAC
		if share > 0.0 and bool(_roof.absorb_ranged_hit(share, attacker)):
			roof_hits += 1
			roof_hit_damage += share
	super.take_damage(amount, attacker)

func _ranged_attacker(attacker: Node) -> bool:
	if attacker == null or not is_instance_valid(attacker):
		return false
	var u := attacker as Unit
	if u == null:
		return attacker is Building
	return u.attack_range > MELEE_RANGE_MAX

func _evacuate_on_death() -> void:
	# Укрытые рабочие выходят из руин и возвращаются к работе
	shelter_release(-1)
	# Копия списка: release_unit/_release_members трогают состав по ходу
	var inside: Array = garrison.duplicate()
	garrison.clear()
	for rec in inside:
		var sid: int = int((rec as Dictionary).get("sid", 0))
		if sid <= 0:
			continue
		_release_members(sid)
	# Идущим ко входу отменяем отход: ворот больше нет, а режим отхода запрещает
	# им и драться, и получать перехват
	for s in _incoming:
		# У отряда «на подходе» часть бойцов уже могла зайти внутрь: их
		# выпускаем, иначе они останутся невидимыми в руинах — тот же случай,
		# что и при отмене похода
		_spill_absorbed(int(s))
		for m in GameManager.squad_members(int(s)):
			var u := m as Unit
			if u != null and is_instance_valid(u):
				# Ворот больше нет — отход отменяется принудительно: цели у него
				# не осталось, а замок времени держал бы бойца в бесполезном
				# режиме, где он не дерётся и не отвечает
				u.end_retreat(true)
	_incoming.clear()
	_incoming_at.clear()
	_door_at.clear()
	_incoming_roof.clear()
	_patience_told.clear()
	_heal_wait.clear()
	_heal_spot.clear()

## Сводка лечения отряда в гарнизоне для карточки HUD (ТЗ 20.11.2026): состав,
## доля запаса жизни от полного отряда и оценка времени до полного восстановления
## (худший раненый по GARRISON_HEAL_PER_SEC, недостающие — по GARRISON_REVIVE_SECONDS)
func garrison_heal_info(squad_id: int) -> Dictionary:
	var out := {"have": 0, "want": 0, "frac": 1.0, "eta": 0.0, "type": ""}
	var sqv: Variant = GameManager.squads.get(squad_id)
	if sqv == null:
		return out
	var t: String = GameManager.squad_type(squad_id)
	var have := 0
	var hp := 0.0
	var mh := 0.0
	var worst := 0.0
	for m in ((sqv as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		var u: Unit = m
		have += 1
		hp += maxf(u.current_health, 0.0)
		mh = maxf(mh, u.max_health)
		worst = maxf(worst, u.max_health - u.current_health)
	var want: int = maxi(_UCfg.squad_size(t), have)
	var mem: Array = (sqv as Dictionary)["members"]
	var eta: float = worst / _heal_rate_of(mem)
	if want > have:
		var rev := 0.0
		for g in garrison:
			if int((g as Dictionary)["sid"]) == squad_id:
				rev = float((g as Dictionary).get("revive", 0.0))
				break
		eta = maxf(eta, float(want - have) * _revive_sec_of(mem, want) - rev)
	out["have"] = have
	out["want"] = want
	out["type"] = t
	out["frac"] = clampf(hp / (float(want) * mh), 0.0, 1.0) if want > 0 and mh > 0.0 else 1.0
	out["eta"] = maxf(eta, 0.0)
	return out

## ── ПОТОЛОК ВРЕМЕНИ ЛЕЧЕНИЯ (ТЗ 21.11.2026, п. 8, ручка garrison_heal_cap) ──
## Темп 1.43 HP/с давал двуручнику (820 HP) почти десять минут в замке.
## Теперь отряд встаёт на ноги не дольше 90 с (пехота) / 120 с (конница):
## темп лечения не ниже max_health / потолок, пополнение — не дольше
## потолок / размер отряда на модель
const HEAL_CAP_INF_SEC := 90.0
const HEAL_CAP_CAV_SEC := 120.0

func _heal_cap_of(members: Array) -> float:
	for m in members:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return HEAL_CAP_CAV_SEC if (m as Unit).is_cavalry() else HEAL_CAP_INF_SEC
	return HEAL_CAP_INF_SEC

func _heal_rate_of(members: Array) -> float:
	var r: float = _UCfg.GARRISON_HEAL_PER_SEC
	if not _OptB.garrison_heal_cap:
		return r
	var mh: float = 0.0
	for m in members:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			mh = maxf(mh, (m as Unit).max_health)
	return maxf(r, mh / _heal_cap_of(members))

func _revive_sec_of(members: Array, want: int) -> float:
	var r: float = _UCfg.GARRISON_REVIVE_SECONDS
	if not _OptB.garrison_heal_cap or want <= 0:
		return r
	return minf(r, _heal_cap_of(members) / float(want))

## Сколько бойцов не хватает отряду до полного состава
func garrison_missing(squad_id: int) -> int:
	var t: String = GameManager.squad_type(squad_id)
	var rsq: Variant = GameManager.squads.get(squad_id)
	if rsq != null:
		var rc: Variant = (rsq as Dictionary).get("roof_cap")
		if rc != null:
			return maxi(int(rc) - GameManager.squad_members(squad_id).size(), 0)
	return maxi(_UCfg.squad_size(t) - GameManager.squad_members(squad_id).size(), 0)

## Повтор дожима одному и тому же вставшему бойцу в поле, мс игровых часов
const GARRISON_KICK_UNIT_MS := 400
## ── РЕДКИЙ ТАКТ ГАРНИЗОНА И КРЫШИ (аудит 17.11.2026, ручка garrison_slow_tick)
## Партия из сейва «Cav», замес: bld_garrison 0.75 + bld_roof 1.0 мс КАЖДОГО
## кадра. Лечение шло по каждому бойцу гарнизона в каждом кадре (состав через
## squad_members, garrison_missing — на отряд в кадре), хотя пост на крыше
## почти всегда здоров; такт крыши собирал состав, сверял места и вёл словарь
## перезарядок в каждом кадре, даже без цели. Теперь: лечение и пополнение —
## раз в GARRISON_HEAL_TICK_SEC с накопленным временем (сумма лечения та же);
## крыша — раз в ROOF_TICK_HOT_SEC при цели и ROOF_TICK_IDLE_SEC без неё, тоже
## с накопленным временем (перезарядка и срок залпа считаются по нему же).
## Приём идущих у ворот (_incoming) остался покадровым. Фаза у каждой
## постройки своя — иначе все башни тикали бы в один кадр
const GARRISON_HEAL_TICK_SEC := 0.25
const ROOF_TICK_HOT_SEC := 0.1
const ROOF_TICK_IDLE_SEC := 0.3
## Взвод «тикнуть сейчас»: ставится при смене состава гарнизона. Такт с этим
## значением получает шаг времени 0 — перезарядки не перескакивают
const ROOF_TICK_FORCE := 1000.0
var _gar_acc: float = -1.0
var _roof_acc: float = -1.0

func _process_garrison(delta: float) -> void:
	var slow: bool = _OptB.garrison_slow_tick
	if slow:
		if _gar_acc < 0.0:
			_gar_acc = fposmod(float(get_instance_id() % 97) * 0.0103, GARRISON_HEAL_TICK_SEC)
		_gar_acc += delta
		if _incoming.is_empty() and _incoming_at.is_empty() and _gar_acc < GARRISON_HEAL_TICK_SEC:
			return
	# 1) кто дошёл до ворот — принимаем внутрь
	var still: Array = []
	# ── ОЧЕРЕДЬ У ДВЕРЕЙ ЗАСАСЫВАЕТСЯ ЦЕЛИКОМ (ТЗ 29.09.2026, п. 4-5) ──────
	# Три отряда лучников разом (36 бойцов) вставали кольцом в 5-6 м от ворот:
	# голова вошла, а хвост держит разбор наложения — шагать ему некуда, и
	# широкий допуск GARRISON_ENTER_RADIUS (5 м) до него не доставал (стенд
	# qa_building_navigation D3: «25 из 36 за 20 с»). После терпения у дверей
	# ВСТАВШИЙ боец входит в пределах радиуса ТОЛПЫ всех идущих: интервал ×
	# √(бойцов в очереди) поверх допуска. Идущий — не трогаем: он дойдёт сам
	var queue_men := 0
	for s0 in _incoming:
		queue_men += GameManager.squad_members(int(s0)).size()
	var crowd_r: float = _UCfg.GARRISON_ENTER_RADIUS + squad_spacing * sqrt(float(queue_men)) * 1.2
	for s in _incoming:
		var sid: int = s
		var members := GameManager.squad_members(sid)
		var patient: bool = _queue_secs(sid) >= DOOR_PATIENCE
		if _OptB.door_patience_at_gate:
			patient = _door_secs(sid) >= DOOR_PATIENCE
		if members.is_empty():
			continue
		var all_in := true
		var cancelled := false
		var cancel_why: Dictionary = {}
		var gate := _gate_position()
		# ── ОТХОД ДЕРЖИТСЯ ВСЮ ДОРОГУ (ТЗ 21.10.2026, аудит лога партии 21.10) ──
		# Замок отхода (Unit.RETREAT_LOCK_SEC) — 12 с, а дорога в замок у ИИ —
		# медиана 116 м, 30-65 с. Через 12 с любой внутренний приказ (роль ИИ,
		# смыкание, сплочённость) зовёт command_move без keep_retreat, отход
		# гаснет, сторож ниже видит «идёт без отхода» и отменяет поход: 13 из
		# 25 отмен в партии — ровно 12.1-18 с. Пока отряд в очереди — продлеваем
		# каждому идущему (потолок GARRISON_TRIP_MAX_SEC — не вечный отход)
		var keep_lock: bool = _OptB.garrison_trip_lock and _queue_secs(sid) < GARRISON_TRIP_MAX_SEC
		# Дожим вставших (reissue_guard): срок спрашивается один раз на отряд
		# за кадр, ответ раздаётся всем вставшим (см. ниже)
		var idle_kick_asked := false
		var idle_kick_ok := false
		# ── ПРИХОД СЧИТАЕТСЯ ОТ ВОРОТ, А НЕ ОТ ЦЕНТРА ЗДАНИЯ ──────────────────
		# ЗДЕСЬ БЫЛ СОФТЛОК, И ОН БЫЛ ЧИСТО ГЕОМЕТРИЧЕСКИЙ. Бойца ведут в
		# _gate_position(), то есть на GATE_DISTANCE = 6.5 м от центра замка, а
		# зачисление внутрь проверялось по расстоянию ДО ЦЕНТРА с радиусом
		# GARRISON_ENTER_RADIUS = 5.0 м. Дойти до такой отметки, стоя на своей
		# законной точке, невозможно в принципе: 6.5 > 5.0 всегда.
		#
		# Дальше разворачивалась вся картина из отчёта: отряд встаёт у ворот,
		# `all_in` навсегда false, сторож ниже видит IDLE и ПЕРЕВЫДАЁТ приказ
		# идти к воротам — каждый кадр. Боец делает полшага, снова приходит,
		# снова IDLE. Со стороны это «бесконечно шагает на месте», а любой
		# приказ игрока затирается в следующем же кадре — «отряд выпал из
		# логики». Второй отряд вставал рядом ровно по той же причине.
		#
		# Теперь мерим расстояние до ТОЧКИ ВОРОТ — это и есть смысл «дошёл ко
		# входу», и проверка перестала зависеть от GATE_DISTANCE. Константа
		# конфига осталась тем, чем и называется: допуском вокруг входа
		for m in members:
			var u: Unit = m
			if u.garrisoned:
				continue
			var up: Vector3 = u.global_position
			var dg: float = up.distance_to(gate)
			if dg <= _door_radius() + DOOR_NEAR_PAD and not _door_at.has(sid):
				_door_at[sid] = Unit.game_ms()
			# ── ДОШЁЛ ДО ДВЕРИ — ВСОСАЛО (ТЗ 29.09.2026, блок 2) ─────────────────
			# Три двери: радиус у точки ворот; полоса у нарисованной стены (тот же
			# допуск, что у сдачи ресурсов, at_deposit); упор в чужие тела у самой
			# башни — враги вокруг не «невидимая стена»
			if dg <= _enter_radius(sid) or at_deposit(up) \
					or (u._enemy_contact and dg <= _UCfg.GARRISON_ENTER_RADIUS) \
					or (patient and dg <= crowd_r and not u.moved_recently()):
				if dg > _door_radius() + 1.0:
					door_wide_absorbs += 1
				absorb_unit(u)
				continue
			all_in = false
			if keep_lock and u.retreating:
				u.lock_retreat(Unit.RETREAT_LOCK_SEC)
			# ── СТОРОЖ: ОТРЯД ОБЯЗАН ДОЙТИ ────────────────────────────────────
			# Приказ на вход отдаётся ОДИН раз (request_garrison), и всё, что его
			# сбило по дороге, оставляло бойца стоять в поле навсегда: он числится
			# в _incoming, гарнизон ждёт его вечно, а сам он в IDLE и никем не
			# двигается (см. «ПРОСТАЯ ОСТАНОВКА» в шапке Unit.gd). Сбить может
			# что угодно — чужой приказ, снятый режим отхода, застревание на
			# стволе. Поэтому приказ ПЕРЕВЫДАЁТСЯ каждому, кто встал или потерял
			# режим отхода, пока не окажется внутри радиуса входа.
			# ИГРОК ВПРАВЕ ОТМЕНИТЬ ПОХОД В ЗАМОК. Прежнее условие «встал ИЛИ
			# потерял режим отхода» переотдавало приказ и тому, кого игрок
			# только что послал в другое место: обычный приказ снимает отход
			# (command_move без keep_retreat), и сторож немедленно возвращал
			# бойца к воротам. Отсюда «отряд не реагирует ни на что».
			#
			# Различаем два случая по СОСТОЯНИЮ: боец, который куда-то идёт или
			# дерётся без режима отхода, — это чужой приказ, поход в замок
			# отменяется целиком. Боец, который ПРОСТО ВСТАЛ, — это сбой по
			# дороге (упёрся в ствол, потерял приказ), его дожимаем
			if not u.retreating and u.state != Unit.State.IDLE:
				cancelled = true
				cancel_why = {"st": int(u.state), "tgt": u.attack_target != null,
					"player": u._player_run or u._move_lock > 0.0}
				break
			if u.state == Unit.State.IDLE:
				# ── ДОЖИМ НЕ ЧАЩЕ РАЗА В СЕКУНДУ НА ОТРЯД (живая партия 10.11.2026,
				# ручка reissue_guard). Вставший у двери в толпе (места нет, патруль
				# терпения ещё идёт) получал отход и маршрут КАЖДЫЙ КАДР — 2.6-2.9
				# тыс. приказов в минуту на отряд, 27 тыс. за партию, со сканом
				# тел и дорогой у каждого. Сторожу хватает и секунды: он чинит
				# сбой по дороге, а не ведёт бойца за руку.
				# СРОК — НА ОТРЯД, ДОЖИМ — ВСЕМ ВСТАВШИМ В ЭТОМ КАДРЕ: первая
				# редакция спрашивала срок у каждого бойца, и после первого
				# остальные вставшие получали «не пора» — один боец в секунду
				# на тридцать сбитых, отряд не собирался (qa_tz1021 D1: 51 с
				# без ручки, 90 с и не дошёл с ней).
				# ДРОССЕЛЬ — ТОЛЬКО У ДВЕРИ (dg ≤ crowd_r): петля 10.11 была у
				# ВСТАВШЕГО В ТОЛПЕ у полного замка; сбитый чужим приказом в
				# поле получает дожим сразу — иначе секунда задержки на каждый
				# сбой съедала весь ход (внутренний приказ раз в 3 с: дорога
				# 75 м не кончалась и за 90 с)
				if _OptB.reissue_guard and dg <= crowd_r:
					if not idle_kick_asked:
						idle_kick_asked = true
						idle_kick_ok = _idle_kick_due(sid)
					if not idle_kick_ok:
						continue
				# ── ПРИКАЗ НЕ ВЗЯЛСЯ — НЕ ПОВТОРЯЕМ КАЖДЫЙ КАДР (аудит 17.11.2026,
				# ручка garrison_kick_unit). Дроссель выше действует только у двери.
				# В ПОЛЕ боец, который приказ принять не может (ступор после паники,
				# сбит с ног) или тут же снова встаёт, получал отход и маршрут в
				# каждом кадре отрисовки: партия из сейва «Cav» — всплески 150-445
				# приказов хода в секунду у копейщиков, 7.6 тыс. за 7 минут из одной
				# этой строки. Первый дожим — сразу (сбой по дороге чинится без
				# задержки), повтор ТОМУ ЖЕ бойцу — не раньше GARRISON_KICK_UNIT_MS
				if _OptB.garrison_kick_unit:
					var gk_now: int = Unit.game_ms()
					if gk_now - u._gar_kick_ms < GARRISON_KICK_UNIT_MS:
						continue
					u._gar_kick_ms = gk_now
				u.begin_retreat()
				u.command_move(gate, false, Vector3.ZERO, true, false, true)
			elif u.retreating and u.state == Unit.State.MOVING and u._stuck_streak >= 3 \
					and not u.moved_recently() and _kick_due(sid):
				# Упёрся в чужие тела и НЕ ПРОДВИГАЕТСЯ полторы секунды (детектор
				# застревания, а не «замер на 200 мс»: медленно текущая к двери толпа
				# получала бы свежий маршрут каждую секунду и не доходила). Билет
				# отхода исчерпан — начать отход заново отсюда (ТЗ 29.09.2026)
				u.begin_retreat()
				u.command_move(gate, false, Vector3.ZERO, true, false, true)
		if cancelled:
			# ── ОТМЕНА ВОЗВРАЩАЕТ УЖЕ ВОШЕДШИХ НАРУЖУ ───────────────────────
			# Здесь было «уже вошедшие остаются внутри», и это создавало
			# бойцов-призраков: отряд снят с очереди, в `garrison` он не попал
			# (all_in так и не наступило), значит выпустить его больше НЕКОМУ.
			# Половина отряда навсегда оставалась невидимой внутри — а вторая
			# половина ходила по карте. Отсюда и «отряд разорван на две кучки»,
			# и «бойцы бесследно исчезают при разрушении замка»: обход
			# _evacuate_on_death идёт по `garrison`, где их тоже нет.
			#
			# Выпускаем ТОЛЬКО сидящих внутри и НЕ трогаем приказы остальных:
			# отмену вызвал приказ игрока, и _release_members переписал бы его
			# всем членам отряда — то есть вернул бы отряд к воротам, от которых
			# игрок его только что увёл
			_spill_absorbed(sid)
			GameManager.squad_mark_to_castle(sid, false)
			var cinfo: Dictionary = {"secs": _queue_secs(sid)}
			cinfo.merge(cancel_why)
			_tm("garrison_cancel", sid, cinfo)
			continue
		if all_in:
			garrison.append({"sid": sid, "type": GameManager.squad_type(sid), "revive": 0.0,
				"roof": bool(_incoming_roof.get(sid, false))})
			_note_roof(sid, bool(_incoming_roof.get(sid, false)))
			GameManager.squad_mark_to_castle(sid, false)
			_tm("garrison_in", sid, {"roof": bool(_incoming_roof.get(sid, false)),
				"men": members.size(), "secs": _queue_secs(sid)})
		else:
			still.append(sid)
			# Терпение у дверей вышло — один раз в телеметрию, с числом тех,
			# кто ещё снаружи (ТЗ 29.09.2026, п. 4: «не дошёл в бюджет»)
			if _queue_secs(sid) >= DOOR_PATIENCE and not _patience_told.has(sid):
				_patience_told[sid] = true
				var outside := 0
				for m in members:
					if not (m as Unit).garrisoned:
						outside += 1
				_tm("garrison_patience", sid, {"outside": outside, "men": members.size()})
	_incoming = still
	# Часы очереди держим ровно на тех, кто ещё идёт: вошедший и отменивший
	# поход обязаны начать отсчёт заново, если их пошлют в замок снова
	for sid_key in _incoming_at.keys():
		if not still.has(sid_key):
			_incoming_at.erase(sid_key)
			_door_at.erase(sid_key)
			_incoming_roof.erase(sid_key)
			_patience_told.erase(sid_key)
			_idle_kick_ms.erase(sid_key)

	# 2) лечение и пополнение тех, кто уже внутри
	if slow:
		if _gar_acc < GARRISON_HEAL_TICK_SEC:
			return
		delta = _gar_acc
		_gar_acc = 0.0
	var keep: Array = []
	var release: Array = []
	for g in garrison:
		var rec: Dictionary = g
		var sid: int = int(rec["sid"])
		var members := GameManager.squad_members(sid)
		if members.is_empty():
			continue                       # отряд вымер — слот освобождается
		var healed := true
		var hrate: float = _heal_rate_of(members)
		for m in members:
			var u: Unit = m
			if u.current_health < u.max_health:
				u.current_health = minf(u.current_health
					+ hrate * delta, u.max_health)
			if u.current_health < u.max_health - 0.01:
				healed = false
		var missing: int = garrison_missing(sid)
		if missing > 0:
			rec["revive"] = float(rec["revive"]) + delta
			var rv_sec: float = _revive_sec_of(members,
					maxi(_UCfg.squad_size(String(rec["type"])), members.size()))
			if bool(rec.get("roof", false)) and roof_owned():
				rv_sec = _TTechC.roof_revive_sec(self)
			if float(rec["revive"]) >= rv_sec:
				rec["revive"] = 0.0
				_revive_one(sid, String(rec["type"]))
				missing = garrison_missing(sid)
		# АВТО-ВЫХОД: состав полон и все здоровы — отряду в замке делать нечего,
		# он сам выкатывается наружу. Иначе игрок обязан помнить про каждый
		# заведённый отряд и вручную щёлкать по слоту гарнизона
		# Отряд на крыше — это ПОСТ, а не лазарет: сам не выходит
		if _auto_release() and missing <= 0 and healed \
				and not bool(rec.get("roof", false)):
			release.append(sid)
			continue
		keep.append(rec)
	garrison = keep
	# Выпуск идёт ПОСЛЕ пересборки списка: release_garrison() сам ищет слот в
	# garrison, и трогать массив во время обхода нельзя
	for sid in release:
		_release_members(int(sid))

## Доукомплектовать отряд одной моделью. Новобранец сразу получает все
## ветеранские награды отряда — иначе пополнение было бы слабее ветеранов
func _revive_one(squad_id: int, unit_type: String) -> void:
	# Пополнение отряда полководца — свитой, не вторым Свинобоссом
	if unit_type == "pig_boss":
		unit_type = "goblin_rider"
	var scene: PackedScene = PRELOAD_SCENES.get(unit_type)
	if scene == null:
		return
	var parent := get_parent()
	if parent == null:
		return
	var u: Unit = scene.instantiate()
	u.faction = faction
	parent.add_child(u)
	u.global_position = global_position
	GameManager.add_to_squad(squad_id, u)
	GameManager.apply_squad_bonuses_to(squad_id, u)
	absorb_unit(u)

# Замок игрока капает золото по таймеру — ему покадровый тик нужен всегда.
# Замок ИИ дохода не имеет, но с гарнизоном тоже обязан тикать
# ═════════════════════════════════════════════════════════════════════════════
# УКРЫТИЕ РАБОЧИХ (ТЗ 20.10.2026, блок 5)
# ═════════════════════════════════════════════════════════════════════════════
## Рабочие по тревоге (кнопка-колокол) или по своему приказу «в замок» входят
## в ОДИН ОБЩИЙ СЛОТ — не в гарнизон отрядов (8 слотов там под войска), а в
## отдельный список. Снятие с карты — тем же absorb_unit, что у гарнизона
## (строка ядра, сетка, группы, отрисовка); группа "workers" снимается
## отдельно: по ней ищет жертв конница. Груз, который нёс рабочий, сдаётся
## при входе — замок и есть склад. Выход: ЛКМ по слоту — один, ПКМ — все,
## повторный колокол — все во всех замках; вышедший возвращается к работе
## (Worker.shelter_resume)
var shelter: Array = []            # рабочие внутри
var _shelter_in: Array = []        # бегут к воротам
const SHELTER_ENTER_R := 3.2

func shelter_count() -> int:
	return shelter.size()

func shelter_incoming() -> int:
	return _shelter_in.size()

## Принять рабочего в очередь у ворот (он уже бежит сюда)
func shelter_expect(w: Unit) -> void:
	if w != null and is_instance_valid(w) and not _shelter_in.has(w) and not shelter.has(w):
		_shelter_in.append(w)
		set_process(true)

func _shelter_tick() -> void:
	if _shelter_in.is_empty():
		return
	var gate: Vector3 = _gate_position()
	var keep: Array = []
	for w in _shelter_in:
		if w == null or not is_instance_valid(w) or (w as Unit).is_dead():
			continue
		var wk := w as Unit
		# Новый приказ игрока (рабочий больше не бежит сюда) — снят с очереди
		if wk.get("shelter_host") != self:
			continue
		var p: Vector3 = wk.global_position
		var near: bool = Vector2(p.x - gate.x, p.z - gate.z).length() <= SHELTER_ENTER_R \
			or at_deposit(p)
		# Встал, не дойдя (толчея у ворот) — тоже внутрь, если рядом
		if not near and wk.state == Unit.State.IDLE \
				and Vector2(p.x - gate.x, p.z - gate.z).length() <= SHELTER_ENTER_R * 2.5:
			near = true
		if near:
			_shelter_absorb(wk)
		else:
			keep.append(w)
	_shelter_in = keep

func _shelter_absorb(w: Unit) -> void:
	var carry: float = float(w.get("carrying_amount"))
	if carry > 0.0:
		# Сдача в убежище — та же сдача: множитель склада (ТЗ 05.11.2026, п. 2)
		var rt: int = int(w.get("carrying_type"))
		carry *= Worker.eco_deposit_mult(faction, rt)
		ResourceManager.gather_resource(faction, rt, carry)
		w.set("carrying_amount", 0.0)
	absorb_unit(w)
	w.remove_from_group("workers")
	w.set("shelter_host", null)
	w.end_retreat(true)      # добежал — режим отхода похода больше не нужен
	shelter.append(w)
	_tm("shelter_in", 0, {"n": shelter.size()})

## Выпустить n рабочих (n < 0 — всех). Возвращает, сколько вышло
func shelter_release(n: int = -1) -> int:
	var gate: Vector3 = _gate_position()
	var side := Vector3(-spawn_offset.z, 0.0, spawn_offset.x)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var out := 0
	while not shelter.is_empty() and (n < 0 or out < n):
		var w = shelter.pop_back()
		if w == null or not is_instance_valid(w):
			continue
		var wk := w as Unit
		var off: Vector3 = side * ((float(out % 7) - 3.0) * 0.7)
		release_unit(wk, gate + off)
		wk.add_to_group("workers")
		var snap: Dictionary = wk.get("shelter_task")
		wk.set("shelter_task", {})
		if wk.has_method("shelter_resume"):
			wk.call("shelter_resume", snap)
		out += 1
	# Идущие к воротам тоже разворачиваются к работе — колокол снят
	if n < 0:
		for w2 in _shelter_in:
			if w2 != null and is_instance_valid(w2) and w2.get("shelter_host") == self:
				w2.set("shelter_host", null)
				var snap2: Dictionary = w2.get("shelter_task")
				w2.set("shelter_task", {})
				w2.call("shelter_resume", snap2)
		_shelter_in.clear()
	return out

func _needs_tick() -> bool:
	return _def_tick_needed() or faction == Constants.FACTION_PLAYER \
		or not garrison.is_empty() or not _incoming.is_empty() or not _shelter_in.is_empty() \
		or not _heal_wait.is_empty()

func _process(delta: float) -> void:
	# Часы подсистемы (perf_config.sys_meter, зонд qa_frame_split): гарнизон и
	# крыша — по отдельности; выключено — одна проверка bool
	var _sy: bool = _OptB.sys_meter
	var _s0: int = Time.get_ticks_usec() if _sy else 0
	super._process(delta)
	if not _gate_q.is_empty():
		var _g0: int = Time.get_ticks_usec() if _sy else 0
		_gate_drain()
		if _sy:
			_OptB.sys_add("bld:ход к воротам", Time.get_ticks_usec() - _g0)
	if not _shelter_in.is_empty():
		var _h0: int = Time.get_ticks_usec() if _sy else 0
		_shelter_tick()
		if _sy:
			_OptB.sys_add("bld:укрытие рабочих", Time.get_ticks_usec() - _h0)
	if _sy:
		var _s1: int = Time.get_ticks_usec()
		_OptB.sys_add("bld_base", _s1 - _s0)
		_s0 = _s1
	if not garrison.is_empty() or not _incoming.is_empty():
		_process_garrison(delta)
	if not _heal_wait.is_empty():
		_heal_wait_tick(delta)
	if _OptB.roof_upgrade:
		_def_process(delta)
	if _sy:
		var _s2: int = Time.get_ticks_usec()
		_OptB.sys_add("bld_garrison", _s2 - _s0)
		_s0 = _s2
	if _roof != null:
		if not garrison.is_empty():
			if _OptB.garrison_slow_tick:
				if _roof_acc < 0.0:
					_roof_acc = fposmod(float(get_instance_id() % 89) * 0.0117, ROOF_TICK_HOT_SEC)
				_roof_acc += delta
				if _roof_acc >= (ROOF_TICK_HOT_SEC if _roof.hot() else ROOF_TICK_IDLE_SEC):
					_roof.tick(_roof_acc if _roof_acc < ROOF_TICK_FORCE else 0.0)
					_roof_acc = 0.0
			else:
				_roof.tick(delta)
		elif _roof.shown() > 0:
			_roof.sync()
	if _sy:
		_OptB.sys_add("bld_roof", Time.get_ticks_usec() - _s0)
	if faction == Constants.FACTION_PLAYER and _gives_gold():
		_gold_timer += delta
		if _gold_timer >= GOLD_INTERVAL:
			_gold_timer = 0.0
			# Пассивный доход — тоже добыча: попадает в счётчик притока HUD
			ResourceManager.gather_resource(faction, Constants.RESOURCE_GOLD, GOLD_INCOME)

func _build_visual() -> void:
	# Форму попадания заводит база: её потом подгоняют под рисунок
	# (см. Building._add_pick_shape / _fit_pick_to_sprite)
	_add_pick_shape()

	if ResourceLoader.exists(GLB_PATH):
		var scene := load(GLB_PATH) as PackedScene
		if scene:
			var model := scene.instantiate()
			model.scale = Vector3.ONE * MODEL_SCALE
			add_child(model)
		else:
			_build_procedural_visual()
	else:
		_build_procedural_visual()

	# Маркер выделения общий для всех зданий (Cursor_04.png плашмя на земле)
	selection_ring = make_selection_marker()
	add_child(selection_ring)

func _build_procedural_visual() -> void:
	var fc    := Color(0.2, 0.35, 0.85) if faction == Constants.FACTION_PLAYER else Color(0.75, 0.2, 0.2)
	var keep  := MeshInstance3D.new()
	var k_box := BoxMesh.new(); k_box.size = Vector3(4.0, 5.0, 4.0)
	var k_mat := StandardMaterial3D.new(); k_mat.albedo_color = Color(0.52, 0.50, 0.46); k_box.material = k_mat
	keep.mesh = k_box; keep.position.y = 2.5; add_child(keep)

	for corner in [Vector3(-3.5,0,-3.5), Vector3(3.5,0,-3.5), Vector3(-3.5,0,3.5), Vector3(3.5,0,3.5)]:
		var t  := MeshInstance3D.new()
		var tc := CylinderMesh.new(); tc.top_radius = 1.0; tc.bottom_radius = 1.0; tc.height = 5.5
		var tm := StandardMaterial3D.new(); tm.albedo_color = Color(0.48,0.46,0.42); tc.material = tm
		t.mesh = tc; t.position = corner + Vector3(0, 2.75, 0); add_child(t)

	var flag_mat := StandardMaterial3D.new()
	flag_mat.albedo_color = fc; flag_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var flag := MeshInstance3D.new()
	var fb   := BoxMesh.new(); fb.size = Vector3(0.8, 0.5, 0.08); fb.material = flag_mat
	flag.mesh = fb; flag.position = Vector3(0, 6.2, 0); add_child(flag)

# Цена, время и размер отряда — из конфига (TRAINING["castle"])
func train_worker() -> bool:
	return train_from_config("worker")

func train_warrior() -> bool:
	return train_from_config("warrior")

# Оставлены для совместимости с AI (enemy_castle.train_spearman())
func train_spearman() -> bool:
	return train_from_config("spearman")

func train_archer() -> bool:
	return train_from_config("archer")
