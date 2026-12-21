extends Unit
class_name Worker

## Потолок выпаса у замка и прочие числа стада — в конфиге владельца
const _UCfgW := preload("res://scripts/unit_stats_config.gd")
const _SpawnW := preload("res://scripts/spawn_config.gd")   # темп добычи красного ИИ
const _PerfW := preload("res://scripts/perf_config.gd")     # ручка meat_yield_bonus

const _SSParser := preload("res://scripts/SpriteSheetParser.gd")
## Только ради константы F_WORKING: сами массивы живут полем GameManager.army
const _Army := preload("res://scripts/army/ArmySoA.gd")

## Последнее записанное в строку значение F_WORKING. Держим у себя, чтобы не
## трогать массив признаков каждый тик — он общий на всю армию
var _soa_working: bool = false

@export var gather_time: float   = 2.0
@export var gather_amount: float = 10.0

# Скорости из unit_stats_config.gd: с грузом рабочий идёт медленнее
var walk_speed_empty: float  = 4.0
var walk_speed_loaded: float = 2.8

var carrying_amount: float = 0.0
var carrying_type: int     = Constants.RESOURCE_WOOD
var gather_target: ResourceNode = null
# Тип ресурса, на который рабочего послали. Переживает исчезновение самого
# узла (дерево срубили в пень и оно освободилось) — по нему ищем следующее
var _gather_res_type: int  = -1
## Номер КУЧИ, на которой рабочий сейчас трудится (ResourceNode.cluster_id).
## 0 — куча неизвестна или её нет вовсе (лес сажается россыпью, а не кучей).
## Переживает исчезновение узла ровно по той же причине, что и _gather_res_type:
## кусок руды при выработке освобождается насовсем, и спросить его номер потом
## уже не у кого — а именно в этот момент он и нужен, чтобы взять СОСЕДНИЙ кусок
## В ТОЙ ЖЕ КУЧЕ, а не первый попавшийся на карте (см. _auto_find_resource)
## Точка ДЕЛЯНКИ — где стояло дерево (ТЗ 29.09.2026, блок 6): следующий ствол
## ищется от неё, а не от ворот склада, где рабочий стоит после сдачи
var _gather_origin: Vector3 = Vector3.INF
var _gather_cluster: int   = 0
var _gather_timer: float   = 0.0
var _axe: Node3D           = null
var _pickaxe: Node3D       = null
var _chop_time: float      = 0.0
var _cargo_indicator: MeshInstance3D = null
var _pawn_sprite: AnimatedSprite3D = null

func _ready() -> void:
	# Рабочий читает свой блок вручную (у него свои скорости и добыча), но
	# stat_id обязателен: по нему адресуются бонусы кузницы вида applies_to ["all"]
	stat_id = "worker"
	# Список рабочих для командира конницы (затаптывание на пути без сканов)
	add_to_group("workers")
	var s: Dictionary = _UStats.get_stats("worker")
	walk_speed_empty  = s.get("walk_speed_empty", 4.0)
	walk_speed_loaded = s.get("walk_speed_loaded", 2.8)
	gather_time       = s.get("gather_time", gather_time)
	gather_amount     = s.get("gather_amount", gather_amount)
	max_health        = s.get("health", 30.0)
	armor             = s.get("armor", 0.0)
	morale            = s.get("morale", 80.0)
	push_force        = s.get("push_force", 0.5)
	move_speed        = walk_speed_empty
	# ── ТОПОР (спринт 19, письмо 10): удар, дальность руки, перезарядка — из
	# конфига, уровень базового гнолла. Боевым отрядом рабочий не становится
	# (is_combatant → false), но отвечает на удар, агрится и идёт в атаку по ПКМ
	attack_damage   = float(s.get("attack_1", 4.0))
	attack_range    = float(s.get("attack_range", 1.3))
	attack_cooldown = float(s.get("attack_cooldown", 1.6))
	display_name  = "Рабочий"
	super._ready()
	_setup_worker_visual()
	# Процедурные инструменты нужны только если анимированный Pawn не загрузился
	if _pawn_sprite == null:
		_create_axe()
		_create_pickaxe()
	_create_cargo_indicator()

func _setup_worker_visual() -> void:
	# 1. Анимированный Pawn: инструменты и переноска ресурсов вшиты в спрайт-шиты.
	# Берём набор ЦВЕТА СВОЕЙ ФРАКЦИИ, запасной — общая папка worker/
	var fname := GameManager.race_of(faction)
	var folder := GameManager.unit_sprite_folder(faction, "worker")
	# Проба ПО ФАЙЛУ, а не по каталогу: DirAccess в экспортной сборке отвечает
	# не то же самое, что в редакторе (см. SpriteSheetParser.folder_has)
	var colored := _SSParser.folder_has(folder, "Pawn_Idle.png")
	if not colored:
		folder = "res://assets/factions/%s/units/worker" % fname
	var asp: AnimatedSprite3D = _SSParser.build_sprite_from_map(folder, {
		"idle":       "Pawn_Idle.png",
		"walk":       "Pawn_Run.png",
		"chop":       "Pawn_Interact Axe.png",      # рубка дерева ТОПОРОМ
		"mine":       "Pawn_Interact Pickaxe.png",  # добыча камня/золота КИРКОЙ
		"harvest":    "Pawn_Interact Knife.png",    # сбор еды ножом
		"build":      "Pawn_Interact Hammer.png",   # СТРОЙКА деревянным молотком
		"carry_wood": "Pawn_Run Wood.png",          # несёт брёвна
		"carry_gold": "Pawn_Run Gold.png",          # несёт золото
		"carry_stone": "Pawn_Run_Stone.png",        # несёт камень (есть не у всех цветов)
		"carry_meat": "Pawn_Run Meat.png",          # несёт еду
	})
	if asp:
		for child in get_children():
			if child is MeshInstance3D and child != selection_ring:
				child.visible = false
		# Цветной спрайт уже нужного цвета; оттенок — только для общего набора
		if colored:
			asp.modulate = Color.WHITE
		else:
			asp.modulate = Color(1.0, 0.60, 0.45) if faction == Constants.FACTION_ENEMY else Color.WHITE
		add_child(asp)
		_active_sprite = asp
		_pawn_sprite   = asp
		return

	# 2. Fallback: billboard-квадрат с цветом фракции.
	# Квад создаётся ТОЛЬКО здесь — у рабочего со спрайтом его нет вовсе
	_ensure_body_quad()
	if _sprite_node:
		var mat := _sprite_node.get_active_material(0) as StandardMaterial3D
		if mat == null:
			return
		if faction == Constants.FACTION_PLAYER:
			mat.albedo_color = Color(0.35, 0.80, 0.35)   # зелёный — рабочий игрока
		else:
			mat.albedo_color = Color(0.85, 0.55, 0.20)   # оранжевый — рабочий врага

func _create_cargo_indicator() -> void:
	_cargo_indicator = MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.22; sm.height = 0.44
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.4, 0.1)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = mat; _cargo_indicator.mesh = sm
	_cargo_indicator.position = Vector3(0.0, 2.1, 0.0)
	_cargo_indicator.visible  = false
	add_child(_cargo_indicator)

func _update_cargo_color() -> void:
	if _cargo_indicator == null:
		return
	var mat := _cargo_indicator.get_active_material(0) as StandardMaterial3D
	if mat == null:
		return
	match carrying_type:
		Constants.RESOURCE_WOOD:  mat.albedo_color = Color(0.42, 0.26, 0.10)
		Constants.RESOURCE_GOLD:  mat.albedo_color = Color(1.0,  0.80, 0.05)
		Constants.RESOURCE_STONE: mat.albedo_color = Color(0.55, 0.52, 0.50)
		Constants.RESOURCE_FOOD:  mat.albedo_color = Color(0.20, 0.75, 0.20)

func _create_axe() -> void:
	_axe = Node3D.new(); _axe.name = "Axe"
	var handle := MeshInstance3D.new()
	var h_cyl  := CylinderMesh.new()
	h_cyl.top_radius = 0.025; h_cyl.bottom_radius = 0.03; h_cyl.height = 0.55
	var h_mat := StandardMaterial3D.new(); h_mat.albedo_color = Color(0.42, 0.26, 0.10); h_mat.roughness = 0.9
	h_cyl.material = h_mat; handle.mesh = h_cyl
	_axe.add_child(handle)

	var blade := MeshInstance3D.new()
	var b_box  := BoxMesh.new(); b_box.size = Vector3(0.28, 0.22, 0.06)
	var b_mat  := StandardMaterial3D.new(); b_mat.albedo_color = Color(0.70, 0.72, 0.76); b_mat.metallic = 0.85; b_mat.roughness = 0.2
	b_box.material = b_mat; blade.mesh = b_box; blade.position = Vector3(0.14, 0.22, 0.0)
	_axe.add_child(blade)

	_axe.position = Vector3(0.55, 1.1, 0.0)
	_axe.visible  = false
	add_child(_axe)

# Процедурная КИРКА (fallback): для добычи камня и золота
func _create_pickaxe() -> void:
	_pickaxe = Node3D.new(); _pickaxe.name = "Pickaxe"
	var handle := MeshInstance3D.new()
	var h_cyl  := CylinderMesh.new()
	h_cyl.top_radius = 0.025; h_cyl.bottom_radius = 0.03; h_cyl.height = 0.60
	var h_mat := StandardMaterial3D.new(); h_mat.albedo_color = Color(0.42, 0.26, 0.10); h_mat.roughness = 0.9
	h_cyl.material = h_mat; handle.mesh = h_cyl
	_pickaxe.add_child(handle)

	var head := MeshInstance3D.new()
	var head_box := BoxMesh.new(); head_box.size = Vector3(0.42, 0.07, 0.06)
	var head_mat := StandardMaterial3D.new(); head_mat.albedo_color = Color(0.55, 0.56, 0.60); head_mat.metallic = 0.8; head_mat.roughness = 0.3
	head_box.material = head_mat; head.mesh = head_box; head.position = Vector3(0.0, 0.30, 0.0)
	_pickaxe.add_child(head)

	_pickaxe.position = Vector3(0.55, 1.1, 0.0)
	_pickaxe.visible  = false
	add_child(_pickaxe)

# ═════════════════════════════════════════════════════════════════════════════
# АВТО-ЦИКЛ: ВЫРАБОТАЛ — ВЗЯЛ СЛЕДУЮЩЕЕ. РАЗНЫЙ У ИГРОКА И У ИИ
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО БЫЛО. Здесь стоял единственный вызов GameManager.find_nearest_resource,
# то есть «ближайший кусок этого типа НА ВСЕЙ КАРТЕ». Формально авто-цикл был, и
# срубленное дерево действительно сменялось следующим — но границы у поиска не
# было никакой. Выработав кучу у базы, бригада молча уходила за полкарты к
# первой попавшейся жиле: мимо озера, мимо вражеских патрулей, без единого
# приказа игрока и без единого признака в интерфейсе. Простаивающих рабочих при
# этом не появлялось НИКОГДА — счётчик Idle Workers на выработке кучи не
# срабатывал в принципе, потому что рабочий всегда что-то себе находил.
#
# ЧТО СТАЛО — две разные политики, как и заказано:
#   • ИГРОК: следующий кусок берётся только В СВОЕЙ КУЧЕ (руда) или в пределах
#     делянки (лес). Кончилось рядом — рабочий встаёт и попадает в счётчик
#     простаивающих. Куда вести бригаду дальше, решает игрок, а не эвристика.
#   • ИИ: то же самое, но при пустой куче он не встаёт, а уходит на СЛЕДУЮЩУЮ
#     кучу (find_next_cluster_resource). ИИ некому раздать приказ вручную, и
#     застрявшая на выработанной жиле бригада — это просто мёртвая экономика.
#
# Куча опознаётся по номеру (ResourceNode.cluster_id, реестр в Main.res_clusters)
## Поисков ресурса за партию — зонд qa_class_audit (одно целое)
static var audit_finds: int = 0
func _auto_find_resource(res_type: int) -> void:
	audit_finds += 1
	if res_type < 0:
		state = State.IDLE
		return
	# Недоступная жила исключается ровно на этот поиск (см. _blocked_target)
	var skip: ResourceNode = _blocked_target
	_blocked_target = null
	# ── ОТ ДЕЛЯНКИ, А НЕ ОТ СЕБЯ (ТЗ 29.09.2026, блок 6) ─────────────────────
	# Дерево кончалось, пока рабочий нёс груз; у ворот склада он искал
	# следующий ствол в WOOD_NEXT_RADIUS от СЕБЯ — лес стоит дальше, и
	# бригада вставала кучей у замка. Ищем от точки последнего дерева
	# Недостижимая жила (skip) — искать от СЕБЯ: к её округе всё равно не дойти
	var origin: Vector3 = _gather_origin if (_gather_origin.x != INF and skip == null) else global_position
	# Лес ИИ — краем к складу (ручка ai_store_reach, Main._wood_toward)
	var toward: Vector3 = _ai_wood_toward(origin)
	# 1. Рядом: свой кластер для руды, соседний ствол для леса
	var new_target: ResourceNode = GameManager.find_next_resource_nearby(
		origin, res_type, _gather_cluster, 1.0, skip, toward)
	# 1б. Не вышло — ищем ШИРЕ. Раньше только при перекрытом стволе; теперь и
	# когда делянка выработана: стоять столбом рабочий не должен, пока лес
	# вообще есть (ТЗ 29.09.2026: «рубить непрерывно»)
	if new_target == null:
		new_target = GameManager.find_next_resource_nearby(
			origin, res_type, _gather_cluster, WIDE_SEARCH_SCALE, skip, toward)
	# Жила у чужой крепости рабочему ИИ не годится (ТЗ 28.11.2026, п. 10)
	var avoid: Array = []
	if Constants.is_ai_side(faction) and GameManager.main != null and GameManager.main.has_method("res_keepout_points"):
		avoid = GameManager.main.res_keepout_points(faction)
		if new_target != null and not avoid.is_empty() and GameManager.main.res_unsafe(avoid, new_target.global_position):
			new_target = null
	# 2. Рабочий ИИ не имеет права застревать — идёт на следующую кучу
	if new_target == null and faction != Constants.FACTION_PLAYER:
		# ОТ СКЛАДА, А НЕ ОТ СЕБЯ (ТЗ 03.12.2026, п. 2, ручка ai_store_reach):
		# «ближайшая куча к рабочему» у выработанной дальней жилы — ещё дальше
		# от сдачи, и бригада уползала по карте цепочкой. Ищем от точки сдачи,
		# ближайшей к выработанной делянке, — туда рабочий и так носит груз
		var from_q: Vector3 = global_position
		if _PerfW.ai_store_reach:
			var dq = GameManager.get_nearest_dropoff(faction, origin)
			if dq != null and is_instance_valid(dq):
				from_q = (dq as Node3D).global_position
		new_target = GameManager.find_next_cluster_resource(
			from_q, res_type, _gather_cluster, avoid)
	# ── СОСЕДНИЙ ДОСТУПНЫЙ РЕСУРС (ТЗ 17.12.2026, блок 2, ручка worker_next_resource) ──
	# Найденное выше не проверялось на дорогу (жила на скале, за водой) — такое
	# отбрасывается; рядом пусто — берём достижимое: тот же вид в NEXT_RES_SAME_R
	# от делянки, затем золото → камень → дерево в NEXT_RES_ANY_R. РАЗВОРОТ
	# правила «игрок: кончилось рядом — стоит и ждёт приказа»
	if _PerfW.worker_next_resource:
		if new_target != null and node_unreachable(global_position, new_target):
			new_target = null
		if new_target == null:
			new_target = _next_reachable_resource(res_type, skip, origin, avoid)
			if new_target != null:
				next_res_picks += 1
	if new_target != null:
		command_gather(new_target)
		return
	# Куча, до которой только что не дошли, якорем не возвращается (иначе вечный круг)
	if _PerfW.worker_next_resource and skip != null and is_instance_valid(skip) \
			and _gather_cluster > 0 and skip.cluster_id == _gather_cluster:
		_gather_cluster = 0
	# ── МОЯ КУЧА ЕЩЁ НЕ ПУСТА — ЗНАЧИТ ДЕЛО НЕ В НЕЙ, А В ДОРОГЕ ─────────────
	# Заказ владельца: «если точка заблокирована, делать повторную попытку, а не
	# сбрасывать рабочий статус». Поиск выше ограничен радиусом вокруг рабочего;
	# рабочего могло вытолкнуть за этот радиус (соседи, обход кучи), и тогда он
	# вставал бездельником при живой жиле в двух шагах. Спрашиваем саму кучу:
	# пока в ней есть запас, у неё есть и якорь — цель, которая переживёт всю
	# выработку (см. MineCluster.anchor)
	if _gather_cluster > 0:
		var anchor: ResourceNode = GameManager.cluster_anchor(_gather_cluster)
		if anchor != null and is_instance_valid(anchor) and anchor.is_gatherable():
			command_gather(anchor)
			return
	# ── РЯДОМ ВСЁ ВЫРАБОТАНО: ВСТАЁМ И ЖДЁМ ПРИКАЗА ─────────────────────────
	# Слот на бывшей жиле обязателен к возврату, иначе он остался бы забронирован
	# за рабочим, который уже ничего не добывает (см. _free_slot)
	_free_slot()
	gather_target    = null
	_gather_res_type = -1
	_gather_cluster  = 0
	state            = State.IDLE
	# Остался без дела после выработки — метка для «?» (ручка worker_stuck_mark)
	_jobless_ms      = Unit.game_ms()

# ═════════════════════════════════════════════════════════════════════════════
# ТЗ 17.12.2026, блок 2: соседний ресурс, спокойный простой, «?» над застрявшими
# ═════════════════════════════════════════════════════════════════════════════
## Радиусы поиска соседнего ресурса от прежней делянки: того же вида / любого
const NEXT_RES_SAME_R := 60.0
const NEXT_RES_ANY_R := 80.0
static var next_res_picks: int = 0      # стендам
static var calm_stops: int = 0          # стендам: голый ход упёрся — рабочий встал
static var calm_reroutes: int = 0       # стендам: подход к жиле не идёт — жила сменена

## Жила/точка недостижима от from: обе точки на сетке навигации, а компоненты
## связности разные (скала без спуска, остров). Клетка вне сетки (глухой лес —
## компонента 0) не судится: лесоруб входит в чащу сам (см. _skip_nav_detour)
## deep_ok = false (руда, камень, золото): жила, у которой свободной клетки нет
## вовсе (в толще скалы, в воде), — тоже недостижима
static func res_unreachable(from: Vector3, to: Vector3, deep_ok: bool = true) -> bool:
	if GameManager.army == null or not GameManager.nav_on():
		return false
	var a: int = GameManager.army.nav_comp_at(from.x, from.z, 2)
	if a == 0:
		return false
	var b: int = GameManager.army.nav_comp_at(to.x, to.z, 3 if deep_ok else 2)
	if b == 0:
		return not deep_ok
	return b != a

## То же по узлу ресурса: дерево в чаще судится мягко, руда — строго
static func node_unreachable(from: Vector3, node: Node3D) -> bool:
	var rn := node as ResourceNode
	return res_unreachable(from, node.global_position,
		rn == null or rn.resource_type == Constants.RESOURCE_WOOD)

## Ближайший к делянке ДОСТИЖИМЫЙ ресурс: сначала вид res_type, затем золото,
## камень, дерево. Зовётся по событию (делянка выработана), не из кадра
func _next_reachable_resource(res_type: int, skip: ResourceNode, origin: Vector3,
		avoid: Array) -> ResourceNode:
	var me: Vector3 = global_position
	var my_comp: int = 0
	if GameManager.army != null and GameManager.nav_on():
		my_comp = GameManager.army.nav_comp_at(me.x, me.z, 2)
	var skip_cluster: int = skip.cluster_id if (skip != null and is_instance_valid(skip)) else 0
	var nodes: Array = get_tree().get_nodes_in_group("resource_nodes")
	for k in range(4):
		var rt: int = res_type
		if k == 1: rt = Constants.RESOURCE_GOLD
		elif k == 2: rt = Constants.RESOURCE_STONE
		elif k == 3: rt = Constants.RESOURCE_WOOD
		if k > 0 and rt == res_type:
			continue
		var r: float = NEXT_RES_SAME_R if k == 0 else NEXT_RES_ANY_R
		var best: ResourceNode = null
		var bd: float = r * r
		for n in nodes:
			if n == null or not is_instance_valid(n):
				continue
			var rn := n as ResourceNode
			if rn == null or rn.resource_type != rt or rn.remaining <= 0.0 or rn == skip:
				continue
			if skip_cluster > 0 and rn.cluster_id == skip_cluster:
				continue
			var np: Vector3 = rn.global_position
			var d: float = origin.distance_squared_to(np)
			if d >= bd or not rn.is_gatherable():
				continue
			if my_comp != 0:
				var wood: bool = rt == Constants.RESOURCE_WOOD
				var b: int = GameManager.army.nav_comp_at(np.x, np.z, 3 if wood else 2)
				if (b != 0 and b != my_comp) or (b == 0 and not wood):
					continue
			if not avoid.is_empty() and GameManager.main.res_unsafe(avoid, np):
				continue
			bd = d
			best = rn
		if best != null:
			return best
	return null

func _nav_skip_seen_wp() -> bool:
	return _PerfW.worker_route_skip_seen

## ── ЯКОРЬ «СТОЮ НА МЕСТЕ» (ручки worker_idle_calm, worker_stuck_mark) ───────
## Точка и игровое время, с которого рабочий не ушёл от неё дальше STK_MOVE_M;
## смена состояния якорь переставляет. Пишет tick_physics, три сравнения на тик
const STK_MOVE_M := 2.5
## Голый ход без продвижения столько — рабочий встаёт; подход к жиле — жила меняется
const CALM_MOVE_MS := 4000
const CALM_GATHER_MS := 8000
## «?» над рабочим: идёт/несёт/подходит к стройке и столько стоит на месте
const STUCK_MARK_MS := 6000
## «?» над оставшимся без дела после выработки — с такой задержкой
const STUCK_JOBLESS_MS := 1500
var _stk_x: float = INF
var _stk_z: float = 0.0
var _stk_ms: int = 0
var _stk_state: int = -1
const CALM_TRIES := 3
var _calm_try_ms: int = 0
var _calm_fails: int = 0
## Когда остался без дела после выработки / упёршегося хода (0 — нет)
var _jobless_ms: int = 0

## Завис ли рабочий (для «?» и кнопки HUD; зовёт scripts/WorkerStuck.gd раз в полсекунды)
func stuck_probe(now: int) -> bool:
	if is_dead() or not visible or garrisoned or retreating or _sheep_phase != SheepPhase.NONE:
		return false
	match state:
		State.IDLE:
			return _jobless_ms > 0 and now - _jobless_ms >= STUCK_JOBLESS_MS and farm_pen() == null
		State.MOVING, State.RETURNING:
			return _stk_state == state and now - _stk_ms >= STUCK_MARK_MS
		State.BUILDING:
			return not _build_settled and _stk_state == state and now - _stk_ms >= STUCK_MARK_MS
	return false

## Ход без продвижения (ручка worker_idle_calm). true — рабочий остановлен или
## перенацелен, тик хода в этом кадре не нужен
func _calm_stall(now: int) -> bool:
	if gather_target != null and is_instance_valid(gather_target):
		if now - _stk_ms < CALM_GATHER_MS or now - _calm_try_ms < CALM_GATHER_MS:
			return false
		# К жиле не подойти (петля обхода, место занято наглухо) — она исключается;
		# CALM_TRIES попыток подряд без схода с места — рабочий встаёт без дела
		_calm_try_ms = now
		_calm_fails += 1
		var t: int = _gather_res_type
		_blocked_target = gather_target
		_free_slot()
		gather_target = null
		if _calm_fails >= CALM_TRIES:
			_calm_fails = 0
			calm_stops += 1
			_gather_res_type = -1
			_gather_cluster = 0
			move_target = global_position
			_atk_route = PackedVector3Array()
			_arrive_now()
			_jobless_ms = now
			return true
		calm_reroutes += 1
		_auto_find_resource(t)
		return true
	if build_target != null and is_instance_valid(build_target):
		return false
	if _hunt_sheep != null or _herding or farm_pen() != null:
		return false
	# Голый ход упёрся (точка на скале, в чаще, за спинами) — встаём спокойно
	var far: bool = Vector2(move_target.x - _stk_x, move_target.z - _stk_z).length() > 3.0
	calm_stops += 1
	move_target = global_position
	_atk_route = PackedVector3Array()
	_arrive_now()
	if far:
		_jobless_ms = now
	return true

## Склад, к которому тянуть следующий ствол лесоруба ИИ (ручка ai_store_reach);
## Vector3.INF — игрок, ручка выключена или склада нет (прежний «ближайший»)
func _ai_wood_toward(origin: Vector3) -> Vector3:
	if not _PerfW.ai_store_reach or faction == Constants.FACTION_PLAYER or _gather_cluster != 0:
		return Vector3.INF
	var dq = GameManager.get_nearest_dropoff(faction, origin)
	if dq == null or not is_instance_valid(dq):
		return Vector3.INF
	return (dq as Node3D).global_position

## Рабочий — не солдат: ни клича, ни реплик, ни голосового «все» (спринт 19)
## Рабочий ведёт работу своим автоматом в тике — по физике не спит
## (BigStand, этап 3)
func may_sleep_physics() -> bool:
	return false

## Рабочий — лёгкая добыча конницы (ТЗ 18.09.2026, п. 4)
## ТЗ 29.09.2026 (третье письмо, п. 6): приоритет конницы — лучники, мечники,
## копейщики; рабочих она не ищет, а затаптывает на пути (CavalryCommander)
func cav_target_weight() -> float:
	return 0.9

func is_combatant() -> bool:
	return false

## ПРИКАЗ АТАКИ (и авто-агро, и ответ на удар) БРОСАЕТ РАБОТУ: дерево, стройка,
## овца и слот у жилы отпускаются, иначе рабочий вернулся бы к ним с чужой
## целью в поле attack_target и махал бы топором по дереву на врага
func command_attack(target: Node3D, forced: bool = true, charge: bool = false,
		lock: bool = false) -> void:
	if _panicked or target == null or not is_instance_valid(target):
		return
	# ── РАБОЧИЕ ИИ В БОЙ НЕ ХОДЯТ (ТЗ 25.11.2026, п. 10, ручка
	# ai_workers_no_fight) ────────────────────────────────────────────────────
	# Партия 24.11: поток рабочих красного шёл мимо копейщиков игрока к дальней
	# жиле/стройке, первый же удар поднимал артель (workers_rally), ответ на
	# удар и авто-агро добирали остальных — «красный послал рабочих в атаку».
	# У стороны под ИИ работа не бросается ни по одному из этих путей; приказ
	# с замком (игрок ведёт сторону в песочнице) проходит
	if _PerfW.ai_workers_no_fight and faction != Constants.FACTION_PLAYER and not lock:
		# ── ОДИНОЧКУ БЬЮТ НОЖАМИ (ТЗ 17.12.2026, ручка workers_fight_back) ─────
		# Против отряда правило 25.11 прежнее; одиночный враг (не больше
		# WORKER_FIGHT_MAX_FOES чужих рядом с ним, рабочих рядом не меньше
		# WORKER_FIGHT_MIN_CREW, не туша/тролль) — артель отбивается, а не
		# гибнет по одному. Подошли ещё чужие — бой бросается (_fight_back_tick)
		if not (_PerfW.workers_fight_back and GameManager.worker_fight_ok(faction, target)):
			return
		_fb_fighting = true
		_fb_t = FIGHT_BACK_RECHECK_SEC
	# ── ПОСЛЕ ОТБИТОЙ АТАКИ — ОБРАТНО К РАБОТЕ (ТЗ 24.11.2026, п. 3, ручка
	# worker_resume_after_fight) ──────────────────────────────────────────────
	# Артель и ответ на удар бросали работу насовсем: бой кончился — рабочий
	# стоял без дела. Снимок дела берётся ДО того, как работа отпущена;
	# приказ игрока (замок цели) снимок сбрасывает
	if lock:
		_fight_task = {}
	elif _PerfW.worker_resume_after_fight and _fight_task.is_empty():
		var snap: Dictionary = shelter_snapshot()
		if String(snap.get("kind", "idle")) != "idle":
			_fight_task = snap
	_fight_idle_ms = 0
	_drop_sheep_job()
	_free_slot()
	gather_target    = null
	_gather_res_type = -1
	_gather_cluster  = 0
	_leave_construction()
	_build_queue.clear()
	super.command_attack(target, forced, charge, lock)
	# Артель набрасывается толпой (письмо 12): соседи получают того же врага.
	# Бегущие в укрытие в ней не участвуют (см. _shelter_off)
	if attack_target == target and target is Unit:
		GameManager.workers_rally(faction, target, self)

## ── ОТБОЙ ОТ ОТРЯДА (workers_fight_back) ── рабочий стороны под ИИ, взявший
## одиночку, раз в FIGHT_BACK_RECHECK_SEC сверяет условие; чужих стало больше
## или цель пала — бой бросается, к делу вернёт _fight_resume_tick / ИИ
const FIGHT_BACK_RECHECK_SEC := 1.0
var _fb_fighting: bool = false
var _fb_t: float = 0.0
static var fight_back_drops: int = 0    # стендам

func _fight_back_tick(delta: float) -> void:
	var raw = attack_target
	if raw == null or not is_instance_valid(raw):
		_fb_fighting = false
		return
	_fb_t -= delta
	if _fb_t > 0.0:
		return
	_fb_t = FIGHT_BACK_RECHECK_SEC
	if GameManager.worker_fight_ok(faction, raw as Node3D):
		return
	_fb_fighting = false
	fight_back_drops += 1
	set_attack_target(null)
	velocity = Vector3.ZERO
	state = State.IDLE

## Удар по рабочему зовёт соседей (письмо 12, авто-защита базы)
func take_damage(amount: float, attacker: Node3D = null) -> void:
	super.take_damage(amount, attacker)
	if is_dead() or attacker == null or not is_instance_valid(attacker):
		return
	if attacker is Unit and (attacker as Unit).faction != faction:
		GameManager.workers_rally(faction, attacker, self)

## Удар топором: та же лента рубки, что у дерева, звук — тот же «chop»
func _strike_damage() -> float:
	_play_attack_anim("chop", 450)
	return attack_damage

func _sfx_swing() -> String:
	return "chop"

func _hunt_strike_anim() -> void:
	_play_attack_anim("chop", 450)

func command_move(target_pos: Vector3, slow_march: bool = false, face_dir: Vector3 = Vector3.ZERO,
		keep_retreat: bool = false, player_order: bool = false, run: bool = false) -> void:
	_fight_task = {}
	# Любой приказ снимает поход в укрытие; приказ БЕЗ сохранения отхода —
	# и режим отхода, в котором рабочий туда бежал (_shelter_off)
	if keep_retreat:
		shelter_host = null
	else:
		_shelter_off()
	_build_queue.clear()
	_drop_sheep_job()
	_free_slot()
	gather_target    = null
	_gather_res_type = -1     # прямой приказ игрока отменяет работу
	_gather_cluster  = 0
	_leave_construction()
	super.command_move(target_pos, slow_march, face_dir, keep_retreat, player_order, run)

# ═════════════════════════════════════════════════════════════════════════════
# УКРЫТИЕ В ЗАМКЕ (ТЗ 20.10.2026, блок 5: тревога «колокол» и приём рабочего)
# ═════════════════════════════════════════════════════════════════════════════
## Замок, к которому рабочий бежит прятаться (null — не бежит). Ставит
## GameManager.shelter_workers, снимает Castle при входе или новый приказ
var shelter_host: Node3D = null
## Чем рабочий был занят до тревоги — к этому он вернётся после выхода
var shelter_task: Dictionary = {}
## Дело, брошенное ради самообороны/артели (снимок shelter_snapshot), и когда
## рабочий стал без дела после боя (игровые мс, 0 — не ждёт)
var _fight_task: Dictionary = {}
var _fight_idle_ms: int = 0
static var fight_resumes: int = 0   # стендам
const FIGHT_RESUME_MS := 1500
const FIGHT_RESUME_FOE_R := 9.0

## ── ПОХОД В УКРЫТИЕ — РЕЖИМ ОТХОДА (ТЗ 22.10.2026, блок 2) ─────────────────
## Рабочий бежит к воротам в Unit.begin_retreat: без цели, без ответа на удар
## и авто-агро (все эти гейты уже смотрят на retreating), артель его в бой
## не зовёт (GameManager.workers_rally). Прежде поход был обычным маршем:
## первый же удар всадника перебивал его ответом, и рабочий вставал драться.
## Снимает режим вход в замок (Castle._shelter_absorb) или новая работа
## ── ПОЧИНКА ВСЕГО ПОВРЕЖДЁННОГО ПО ОЧЕРЕДИ (ТЗ 19.11.2026, п. 7) ─────────
## Приказ «чинить» (SelectionManager._try_repair) взводит цепочку: починив
## здание, рабочий сам идёт к ближайшему повреждённому своему (кроме
## недостроя, руин и рудников), пока такие есть. Любой другой приказ
## (ход, добыча, ферма, стройка) цепочку снимает — _shelter_off
var repair_chain: bool = false
const REPAIR_CHAIN_R := 160.0
static var repair_chain_hops: int = 0   # стендам

## Типы постройки здесь не называются: Building предзагружает Worker.tscn,
## ссылка на Building/Mine замкнула бы цикл загрузки (рудник — has_room)
func _next_damaged() -> Node3D:
	var best: Node3D = null
	var bd: float = REPAIR_CHAIN_R * REPAIR_CHAIN_R
	var mp: Vector3 = global_position
	for b in get_tree().get_nodes_in_group(Constants.building_group(faction)):
		if b == null or not is_instance_valid(b) or not (b is Node3D):
			continue
		var bb := b as Node3D
		if not bb.has_method("needs_repair") or bb.has_method("has_room") \
				or bb.is_in_group("construction_sites") or bb.is_in_group("ruins"):
			continue
		if bb.has_method("is_dead") and bool(bb.call("is_dead")):
			continue
		if not bool(bb.call("needs_repair")):
			continue
		var d: float = (bb.global_position - mp).length_squared()
		if d < bd:
			bd = d
			best = bb
	return best

func _shelter_off() -> void:
	repair_chain = false
	shelter_host = null
	if retreating:
		end_retreat(true)

## Снимок текущей работы: стройка, жила, загон или просто точка
func shelter_snapshot() -> Dictionary:
	if build_target != null and is_instance_valid(build_target):
		return {"kind": "build", "node": build_target}
	var fp: Node3D = farm_pen()
	if fp != null and is_instance_valid(fp):
		return {"kind": "farm", "node": fp}
	if gather_target != null and is_instance_valid(gather_target):
		return {"kind": "gather", "node": gather_target, "res": _gather_res_type}
	if _gather_res_type >= 0:
		return {"kind": "res", "res": _gather_res_type, "at": _gather_origin}
	return {"kind": "idle", "at": global_position}

## Вернуться к работе из снимка. Узел цели мог пропасть (стройка готова, жила
## выработана) — тогда ближайшая жила того же ресурса, иначе — на прежнее место
func shelter_resume(snap: Dictionary) -> void:
	var kind: String = String(snap.get("kind", "idle"))
	var node: Variant = snap.get("node")
	var alive: bool = node != null and is_instance_valid(node)
	match kind:
		"build":
			if alive and not ((node as Node).has_method("is_dead") and bool(node.call("is_dead"))):
				command_build(node as Node3D)
				return
		"farm":
			if alive:
				command_farm_pen(node as Node3D)
				return
		"gather":
			if alive and float((node as Node).get("remaining")) > 0.0:
				command_gather(node as ResourceNode)
				return
	var res: int = int(snap.get("res", -1))
	if res >= 0:
		var near: ResourceNode = _nearest_resource_of(res, snap.get("at", global_position) as Vector3)
		if near != null:
			command_gather(near)
			return
	var at: Variant = snap.get("at")
	if at != null:
		command_move(at as Vector3)

## Бой кончился (без дела, цели нет, врага рядом нет FIGHT_RESUME_MS) — к делу
func _fight_resume_tick() -> void:
	if is_dead() or retreating or _panicked or state != State.IDLE 			or (attack_target != null and is_instance_valid(attack_target)):
		_fight_idle_ms = 0
		return
	var now: int = Unit.game_ms()
	if _fight_idle_ms == 0:
		_fight_idle_ms = now
		return
	if now - _fight_idle_ms < FIGHT_RESUME_MS:
		return
	if GameManager.unit_grid != null and GameManager.unit_grid.enemy_at(position, FIGHT_RESUME_FOE_R, faction) != null:
		_fight_idle_ms = now
		return
	var snap: Dictionary = _fight_task
	_fight_task = {}
	_fight_idle_ms = 0
	fight_resumes += 1
	shelter_resume(snap)

func _nearest_resource_of(res: int, around: Vector3) -> ResourceNode:
	var best: ResourceNode = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not is_instance_valid(rn) or rn.resource_type != res or rn.remaining <= 0.0:
			continue
		var d: float = rn.global_position.distance_squared_to(around)
		if d < best_d:
			best_d = d
			best = rn
	return best

## Отдать своё место на кольце жилы. Зовётся отовсюду, где рабочий перестаёт
## быть добытчиком: иначе слот остаётся забронированным за ушедшим, и бригада
## обступает камень реже, чем могла бы
func _free_slot() -> void:
	_gather_slot_valid = false
	if gather_target != null and is_instance_valid(gather_target):
		gather_target.release_slot(self)

# ─────────────────────────────────────────────────────────────────────────────
# СТРОЙКА
# Рабочий идёт к площадке, встаёт у её края и стучит молотком, пока стройка
# не готова. Прогресс копит сама площадка (ConstructionSite), рабочий лишь
# числится на ней «строителем» — так несколько рабочих ускоряют одну стройку.
# ─────────────────────────────────────────────────────────────────────────────
var build_target: Node3D = null

## ── ОЧЕРЕДЬ СТРОЕК ЧЕРЕЗ SHIFT (письмо 12) ─────────────────────────────────
## Фантомы, расставленные с зажатым Shift, встают в очередь: рабочий строит
## их одну за другой, не сбрасывая выделения. Любой другой приказ очередь
## снимает (иначе «иди туда» оборачивалось бы возвратом на стройку)
var _build_queue: Array = []

func build_queue_size() -> int:
	return _build_queue.size()

func command_build(site: Node3D, queue: bool = false) -> void:
	_fight_task = {}
	_shelter_off()
	if site == null or not is_instance_valid(site):
		return
	if queue and build_target != null and is_instance_valid(build_target) \
			and state == State.BUILDING and build_target != site:
		if not _build_queue.has(site):
			_build_queue.append(site)
		return
	if not queue:
		_build_queue.clear()
	_drop_sheep_job()
	set_attack_target(null)
	_free_slot()
	gather_target    = null
	_gather_res_type = -1
	_gather_cluster  = 0
	_leave_construction()
	build_target = site
	move_target  = site.work_position(global_position)
	state        = State.BUILDING
	_build_settled = false   # новая стройка — новый подход
	# ── СТАРАЯ МЕТКА ПРИКАЗА СНИМАЕТСЯ ВМЕСТЕ С ПРИКАЗОМ ───────────────────
	# Метка точки движения гаснет по ПРИБЫТИЮ отряда (см.
	# GameManager._refresh_order_marks). Рабочий, которого послали в точку, а
	# потом отправили строить, до неё не дойдёт НИКОГДА — и кольцо остаётся
	# висеть в чистом поле. Ровно это владелец и видит как «фантомные круги,
	# которых игрок не задавал». Новая работа отменяет прежний приказ
	GameManager.squad_clear_order(squad_id)
	_wake_process()

## Стройка/ремонт недостижимы: обход крутится на месте (Unit._nav_rebuild_note).
## Работа снимается тем же путём, что «достроено» (очередь Shift жива)
static var build_giveups: int = 0
func abandon_unreachable_build() -> void:
	build_giveups += 1
	print("[РАБОЧИЙ] стройка недостижима — рабочий %d бросает её" % get_instance_id())
	# Метка на площадке (ТЗ 10.12.2026, п. 3): ИИ сносит такую стройку с
	# возвратом цены (EnemyAI._drop_unreachable_sites) вместо того, чтобы слать
	# на неё следующего рабочего
	if build_target != null and is_instance_valid(build_target) 			and (build_target as Node).is_in_group("construction_sites"):
		var bt: Node = build_target
		bt.set_meta("unreachable_giveups", int(bt.get_meta("unreachable_giveups", 0)) + 1)
	on_construction_finished()

func command_gather(node: ResourceNode) -> void:
	_fight_task = {}
	_shelter_off()
	if node == null or not is_instance_valid(node):
		return
	# ЦЕЛЬ ДОБЫЧИ У РУДЫ — ВСЯ КУЧА, А НЕ ТОТ КАМУШЕК, ПО КОТОРОМУ КЛИКНУЛИ.
	# gather_anchor() отдаёт кусок, который переживёт всю выработку (см.
	# MineCluster.anchor). Без этого цель пропадала бы на каждом косметически
	# исчезнувшем камушке, и рабочий уходил бы в поиск следующей на ровном месте
	node = node.gather_anchor()
	_drop_sheep_job()
	_leave_construction()
	set_attack_target(null)
	# Слот на прежней жиле отдаём: иначе он остался бы забронирован навсегда
	if gather_target != null and is_instance_valid(gather_target) and gather_target != node:
		gather_target.release_slot(self)
	# Счёт попыток дойти обнуляется ТОЛЬКО при СМЕНЕ цели. Повтор подхода зовёт
	# эту же функцию с той же жилой (см. tick_physics), и безусловный сброс
	# означал бы, что порог APPROACH_GIVE_UP не достигается никогда, — то есть
	# вечный повтор остался бы на месте
	if gather_target != node:
		_approach_fails = 0
	gather_target    = node
	_gather_res_type = node.resource_type
	_gather_origin   = node.global_position
	# Номер кучи запоминается ЗДЕСЬ, а не спрашивается у цели потом: к моменту,
	# когда рабочий доработает кусок, узла уже не будет (руда освобождается
	# насовсем, см. ResourceNode.extract), и спросить будет не у кого
	_gather_cluster  = node.cluster_id
	# ИДЁМ НА КОЛЬЦО, А НЕ В ЦЕНТР ЖИЛЫ. Приказ в global_position камня означал
	# «влезь внутрь спрайта и дрожи там вместе со всеми» — см. ResourceNode.claim_slot
	move_target      = node.claim_slot(self)
	_gather_slot_valid = true
	state            = State.MOVING
	# Новая работа отменяет прежний приказ вместе с его меткой (тот же разбор,
	# что и у command_build выше)
	GameManager.squad_clear_order(squad_id)
	_wake_process()

# Сняться со стройки: площадка перестаёт считать нас строителем
func _leave_construction() -> void:
	if build_target != null and is_instance_valid(build_target):
		if build_target.has_method("remove_builder"):
			build_target.remove_builder(self)
	build_target = null

func _exit_tree() -> void:
	_free_slot()
	_leave_construction()
	_drop_sheep_job()
	super._exit_tree()

# ─────────────────────────────────────────────────────────────────────────────
# КРАЖА ОВЦЫ И РАЗДЕЛКА НА МЯСО (заказ владельца, 10.09.2026)
# Овца (goblin/Sheep.gd) — не ресурс-узел: у неё нет слотов и запаса, рабочий
# уносит её ЦЕЛИКОМ. Фазы: идти к овце (MOVING, лента ходьбы) → взять (овца
# едет над головой, RETURNING с грузом «мясо» — лента Pawn_Run Meat) → у
# склада опустить рядом и РАЗДЕЛАТЬ (GATHERING с ножом, Pawn_Interact Knife):
# SHEEP_CUTS надрезов по SHEEP_CUT_SEC, каждый — MEAT_PER_CUT еды в склад
# (рабочий стоит у стены, относить нечего), последний — овца гибнет и даёт
# ещё MEAT_FINAL. Куда нести — _sheep_dest(): будущий ЗАГОН (группа
# sheep_pens с методом accept_sheep, своей стороны) в приоритете, иначе
# ближайший склад (замок). Любой другой приказ бросает овцу (release_from).
# ─────────────────────────────────────────────────────────────────────────────
const SHEEP_GRAB_DIST := 1.4
## ── СЛЕДУЮЩАЯ ОВЦА БЕРЁТСЯ САМА (заказ спринта 14) ────────────────────────
## «После полного выноса мяса с одной туши рабочий автоматически переключается
## на следующую ближайшую овцу — по аналогии с добычей дерева. Команда не
## должна сбрасываться, а рабочие не должны толпиться у Ратуши.»
## Радиус поиска щедрый: стадо разбредается по выпасу, и «ближайшая» вполне
## может стоять в тридцати метрах — но не через всю карту
const SHEEP_NEXT_RANGE := 40.0
const SHEEP_CARRY_Y := 1.45
## ── РАЗДЕЛКА: ДЕСЯТЬ УДАРОВ НА КУСОК, ПЯТЬ ХОДОК (заказ 10.09.2026) ───
## Было пять надрезов подряд, и всё мясо зачислялось на месте — ходок с грузом
## на экране не возникало вовсе. Теперь цикл повторяется SHEEP_MEAT_TRIPS раз:
## SHEEP_CUTS_PER_MEAT ударов ножом у туши → кусок мяса на руки → ходка к
## складу → возврат к туше. На последней ходке овца выработана и исчезает.
## Итог за тушу тот же (MEAT_PER_TRIP × SHEEP_MEAT_TRIPS = 60 еды)
## ── СНАЧАЛА СМЕРТЬ, ПОТОМ ХОДКИ (заказ спринта 13) ────────────────────────
## «Разделка: 5 ударов ножом → смерть»; «с туши 300 еды за 15-30 ходок, то
## есть 2-3 минуты». Это ДВЕ разные серии ударов, и путать их нельзя:
## SHEEP_KILL_CUTS убивают овцу (она валится на бок, Sheep.kill_flip), а
## дальше идёт цикл «SHEEP_CUTS_PER_MEAT ударов → кусок → ходка на склад →
## возврат», и таких ходок SHEEP_MEAT_TRIPS.
## АРИФМЕТИКА ЗАКАЗА: 20 × 15 = 300 еды, а по времени 20 ходок × (10 × 0.45 с
## ножом + около двух секунд дороги) ≈ 130 с, то есть чуть больше двух минут
const SHEEP_KILL_CUTS := 5
const SHEEP_CUTS_PER_MEAT := 10
## ЗАПАС МЯСА ЖИВЁТ У ТУШИ, А НЕ У РАБОЧЕГО (спринт 19, письмо 10): с одной
## туши мясо выносит АРТЕЛЬ — ПКМ по лежащей овце ставит на неё ещё рабочих.
## Ходок на тушу — Sheep.MEAT_TRIPS; здесь то же число под прежним именем,
## по нему считают стенды
const _SheepS := preload("res://scripts/goblin/Sheep.gd")
const SHEEP_MEAT_TRIPS: int = _SheepS.MEAT_TRIPS
## ── РАЗМЕР КУСКА ВЫВЕДЕН ИЗ ЦЕЛИ БАЛАНСА (ТЗ 23.09.2026, третье письмо) ──
## Ходка фермера — это 10 ударов × SHEEP_CUT_SEC (4.5 с) плюс дорога до склада
## (около 9.2 с при плече 12 м), итого 13.7 с. Чтобы пятнадцать фермеров
## давали заказанные ~3 еды/с, кусок обязан быть 3.0: 3.0 / 13.7 = 0.22 еды/с
## с рабочего (unit_stats_config.MEAT_PER_SEC_TARGET), × 15 = 3.3 еды/с.
## ПРЕЖНИЕ 15.0 ДАВАЛИ 16.4 еды/с с тех же пятнадцати — вшестеро больше
## расхода полной армии, то есть еда не была ресурсом вовсе.
## Туша при этом «подешевела» с 300 еды до 60, и это то же решение с другой
## стороны: ферма — ПОТОК, а не клад
const MEAT_PER_TRIP := 6.0     # ТЗ 24.09.2026-2: мясо вдвое быстрее (было 3.0)
## Удар ножом чаще прежнего: десять ударов по 1.2 с — это двенадцать
## секунд стояния на одну ходку, а таких ходок пять
const SHEEP_CUT_SEC := 0.45
const SHEEP_STAND_PAD := 1.4
## Насколько близко к туше рабочий возвращается за следующим куском
const SHEEP_BACK_PAD := 0.6
## GO — идёт к овце, CARRY — несёт её на голове (дикую — домой, в загон),
## KILL — пять ударов ножом до смерти, BUTCHER — десять ударов на кусок,
## HAUL — несёт кусок на склад, BACK — возвращается к туше
enum SheepPhase { NONE, GO, CARRY, KILL, BUTCHER, HAUL, BACK, WAIT }
## ── ФЕРМЕР ЗАГОНА (ТЗ 24.09.2026, п. 1) ──────────────────────────────────
## ПКМ рабочими по СВОЕМУ ЗАГОНУ ставит их на загон, как на рудник: рабочий
## режет овцу, выносит мясо и берёт СЛЕДУЮЩУЮ ОВЦУ ЭТОГО ЖЕ ЗАГОНА
## (SheepPen.pick_sheep_for); овец нет — ждёт у ограды (фаза WAIT) и
## переспрашивает раз в FARM_POLL_SEC, пока загон не народит новую.
## Любой другой приказ снимает привязку (_drop_sheep_job)
const FARM_POLL_SEC := 0.8
var _farm_pen: Node3D = null
var _farm_poll_t: float = 0.0

func farm_pen() -> Node3D:
	return _farm_pen if _farm_pen != null and is_instance_valid(_farm_pen) else null

func command_farm_pen(p: Node3D) -> void:
	_fight_task = {}
	_shelter_off()
	if p == null or not is_instance_valid(p) or not p.has_method("pick_sheep_for"):
		return
	_drop_sheep_job()
	_leave_construction()
	_free_slot()
	_build_queue.clear()
	set_attack_target(null)
	gather_target = null
	_gather_res_type = -1
	_gather_cluster = 0
	build_target = null
	GameManager.squad_clear_order(squad_id)
	_farm_pen = p
	_farm_next()

## Следующая работа на загоне: овца — к ней; нет — ждать у ограды
func _farm_next() -> void:
	var pen: Node3D = farm_pen()
	if pen == null:
		_farm_pen = null
		state = State.IDLE
		_wake_process()
		return
	var sh: Node3D = pen.call("pick_sheep_for", self) as Node3D
	if sh != null:
		command_steal_sheep(sh)
		if _sheep == sh:
			_farm_pen = pen
			return
	# Ждём у проёма ограды
	_sheep = null
	_farm_pen = pen
	_sheep_phase = SheepPhase.WAIT
	_farm_poll_t = FARM_POLL_SEC
	move_target = pen.call("farm_wait_point", self)
	state = State.MOVING
	_wake_process()

func _process_farm_wait(delta: float) -> void:
	var pen: Node3D = farm_pen()
	if pen == null:
		_sheep_phase = SheepPhase.NONE
		_farm_pen = null
		state = State.IDLE
		velocity = Vector3.ZERO
		_wake_process()
		return
	var d: Vector3 = move_target - global_position
	d.y = 0.0
	var dist: float = d.length()
	if dist > 0.8:
		var nd: Vector3 = _nav_dir(global_position, move_target, delta, d / maxf(dist, 0.001))
		_facing = nd
		velocity = nd * move_speed
		_tick_stuck(delta, dist)
		_move_blocked(velocity * delta)
	else:
		velocity = Vector3.ZERO
		if state != State.IDLE:
			state = State.IDLE
			_wake_process()
	_farm_poll_t -= delta
	if _farm_poll_t > 0.0:
		return
	_farm_poll_t = FARM_POLL_SEC
	var sh: Node3D = pen.call("pick_sheep_for", self) as Node3D
	if sh != null:
		command_steal_sheep(sh)
		_farm_pen = pen
var _sheep: Node3D = null

## На какую овцу рабочий сейчас нацелен (null — ни на какую). Публичный
## читатель: по нему загон считает своих рабочих (SheepPen.workers_here) —
## иначе ему пришлось бы лезть в приватное поле чужого класса
func sheep_target() -> Node3D:
	return _sheep if _sheep != null and is_instance_valid(_sheep) else null
var _sheep_phase: int = SheepPhase.NONE
var _sheep_dest_node: Node3D = null
var _sheep_cuts: int = 0
## Ударов за всю разделку и сколько кусков уже отнесено (стенды)
var _sheep_cuts_total: int = 0
var _sheep_trips: int = 0
var _sheep_cut_t: float = 0.0
## Куда рабочий положил тушу: к ней он и возвращается за следующим куском
var _sheep_spot: Vector3 = Vector3.ZERO
## Загон, назначенный ПКМ по нему (письмо 10): несём именно туда. Полон —
## ближайший с местом, нет и такого — режем у него
var _sheep_dest_forced: bool = false
## Своя ли была овца — чтобы после туши взяться за такую же
var _sheep_was_owned: bool = false
## Стенды: сколько мяса сдано этим рабочим
var meat_delivered: float = 0.0
## ── СБОР БЛУЖДАЮЩИХ ОВЕЦ — РЕЖИМ ПАСТУХА (ТЗ 19.09.2026, блок 3) ──────────
## ПКМ рабочим по БЛУЖДАЮЩЕЙ овце игрока (Sheep.is_stray: хозяйская, но без
## загона — из снесённого или не поместившаяся в полный) — не нож, а сбор:
## подойти, взять на голову, отнести в ближайший НЕЗАПОЛНЕННЫЙ загон своей
## стороны; донёс — сам ищет следующую блуждающую в HERD_SCAN_RANGE и носит
## по одной, пока не соберёт всех; блуждающих нет — штатная рутина (забой
## овцы загона на месте, ходки с мясом). Свободных загонов нет — овца
## остаётся на месте, рабочий встаёт (приказ не принимается)
const HERD_SCAN_RANGE := 60.0
var _herding: bool = false
## Стенды: сколько блуждающих отнесено в загон
var herd_trips: int = 0

func is_herding() -> bool:
	return _herding

func _is_stray(s: Node) -> bool:
	return s != null and is_instance_valid(s) and s.has_method("is_stray") and bool(s.call("is_stray"))

## Ближайший загон своей стороны, где есть место (полные не участвуют — см.
## _sheep_dest). skip — загон, только что отказавший
func _pen_with_room(from: Vector3, skip: Node = null) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in get_tree().get_nodes_in_group("sheep_pens"):
		if p == null or not is_instance_valid(p) or p == skip or not p.has_method("accept_sheep"):
			continue
		if int(p.get("faction")) != faction:
			continue
		if p.has_method("has_room") and not bool(p.call("has_room")):
			continue
		var d: float = from.distance_to((p as Node3D).global_position)
		if d < bd:
			bd = d
			best = p
	return best

## Ближайшая свободная блуждающая овца своей стороны в HERD_SCAN_RANGE
func _next_stray(from: Vector3, skip: Node = null) -> Node3D:
	var best: Node3D = null
	var bd: float = HERD_SCAN_RANGE
	for s in get_tree().get_nodes_in_group("sheep"):
		if s == null or not is_instance_valid(s) or s == skip:
			continue
		if int(s.get("owner_faction")) != faction:
			continue
		if not _is_stray(s) or not bool(s.call("is_free")):
			continue
		var d: float = from.distance_to((s as Node3D).global_position)
		if d < bd:
			bd = d
			best = s
	return best

## Ближайшая своя овца НА ВЫПАСЕ (в загоне или у замка) либо туша с мясом —
## штатная рутина после сбора. Блуждающих сюда не берём: их путь — сбор
func _next_owned_sheep(from: Vector3) -> Node3D:
	var best: Node3D = null
	var bd: float = SHEEP_NEXT_RANGE
	for s in get_tree().get_nodes_in_group("sheep"):
		if s == null or not is_instance_valid(s) or bool(s.get("eaten")):
			continue
		if int(s.get("owner_faction")) != faction:
			continue
		if bool(s.get("dead")):
			if int(s.get("meat_left")) <= 0 or not bool(s.call("butcher_has_room")):
				continue
		elif not bool(s.call("is_owned")) or not bool(s.call("is_free")):
			continue
		var d: float = from.distance_to((s as Node3D).global_position)
		if d < bd:
			bd = d
			best = s
	return best

## Блуждающая донесена: за следующей; кончились — рутина забоя; и её нет — покой
func _herd_continue() -> void:
	var here: Vector3 = global_position
	_herding = false
	var nxt: Node3D = _next_stray(here)
	if nxt != null and _pen_with_room(here) != null:
		command_steal_sheep(nxt)
		return
	var routine: Node3D = _next_owned_sheep(here)
	if routine != null:
		command_steal_sheep(routine)
		return
	state = State.IDLE
	_wake_process()

func command_steal_sheep(s: Node3D) -> void:
	_fight_task = {}
	if s == null or not is_instance_valid(s) or not s.has_method("captured_by"):
		return
	# ── ЛЕЖАЩАЯ ТУША — ПРИСОЕДИНИТЬСЯ К РАЗДЕЛКЕ (спринт 19) ─────────────
	# ПКМ рабочим по мёртвой овце: он идёт к ней и режет вместе с остальными
	# (Sheep.butcher_join, потолок артели MAX_BUTCHERS). Мясо кончилось —
	# делать там нечего. Живую занятую (несёт другой) — не берём
	var dead_body: bool = bool(s.get("dead"))
	if dead_body:
		if int(s.get("meat_left")) <= 0 or not bool(s.call("butcher_has_room")):
			return
	elif not bool(s.call("is_free")):
		return
	# ── БЛУЖДАЮЩАЯ — СБОР, А НЕ НОЖ (ТЗ 19.09.2026, блок 3) ─────────────
	# Свободных загонов нет — овца остаётся, рабочий встаёт: приказ не
	# принимается вовсе, чтобы не гнать его к овце, которую некуда нести
	var herd: bool = not dead_body and _is_stray(s)
	if herd and _pen_with_room(global_position) == null:
		_drop_sheep_job()
		_herding = false
		return
	# ── НА ЗАГОНЕ НЕ БОЛЬШЕ SHEEP_PEN_WORKERS ЧЕЛОВЕК (ТЗ 23.09.2026) ────
	# Заказ: «на 1 овцу строго 1 рабочий, максимум 5 на загон». Потолок
	# артели у самой туши (Sheep.MAX_BUTCHERS = 1) отсекает второго на ТУ ЖЕ
	# овцу, но не шестого на загон: пять овец — пять занятых, а шестой пришёл
	# бы к той, которую только что доели, и ждал бы респавна внутри ограды.
	# Проверка стоит ЗДЕСЬ, в приказе, а не в тике: приказ либо принят, либо
	# нет, и «принят, но не исполняется» — худшее из состояний
	var pen_of = s.get("pen")
	if pen_of != null and is_instance_valid(pen_of) and pen_of.has_method("worker_slot_free"):
		if not bool(pen_of.call("worker_slot_free")) and _farm_pen != pen_of \
				and (_sheep == null or not is_instance_valid(_sheep)
					or _sheep.get("pen") != pen_of):
			_drop_sheep_job()
			_herding = false
			return
	_drop_sheep_job()
	_herding = herd
	_leave_construction()
	_free_slot()
	set_attack_target(null)
	gather_target = null
	_gather_res_type = -1
	_gather_cluster = 0
	build_target = null
	_sheep = s
	_sheep_phase = SheepPhase.GO
	_sheep_cuts = 0
	_sheep_cuts_total = 0
	_sheep_trips = 0
	_sheep_dest_forced = false
	_sheep_was_owned = bool(s.call("is_owned"))
	move_target = s.global_position
	state = State.MOVING
	GameManager.squad_clear_order(squad_id)
	_wake_process()

func is_stealing_sheep() -> bool:
	return _sheep_phase != SheepPhase.NONE

## ПКМ ПО ЗАГОНУ, ПОКА НЕСЁМ ОВЦУ (письмо 10): нести именно в него.
## Действует на живую овцу в фазах GO/CARRY; на разделку не влияет
func set_sheep_dest(p: Node3D) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("accept_sheep"):
		return
	if _sheep_phase != SheepPhase.GO and _sheep_phase != SheepPhase.CARRY:
		return
	_sheep_dest_node = p
	_sheep_dest_forced = true
	_wake_process()

func sheep_dest_node() -> Node3D:
	return _sheep_dest_node

func sheep_phase() -> int:
	return _sheep_phase

func sheep_cuts() -> int:
	return _sheep_cuts

## Ударов ножом за всю разделку и сколько кусков уже отнесено
func sheep_cuts_total() -> int:
	return _sheep_cuts_total

func sheep_trips() -> int:
	return _sheep_trips

## ── БЛИЖАЙШАЯ СВОБОДНАЯ ОВЦА ПОСЛЕ ВЫРАБОТАННОЙ ТУШИ ──────────────────────
## Отсчёт от МЕСТА ТУШИ, а не от склада: рабочий стоит там, и «ближайшая» для
## него считается оттуда. Предпочтение — овце того же рода, что и прошлая
## (своя из загона или дикая у логова): иначе рабочий, которому велели резать
## СВОЁ стадо, уходил бы воровать к логову тролля и обратно.
## Мёртвых и занятых не берём: у первых мясо уже чьё-то, вторых режет сосед
func _next_sheep(from: Vector3, want_owned: bool, skip: Node = null) -> Node3D:
	var best: Node3D = null
	var best_d: float = SHEEP_NEXT_RANGE
	var fallback: Node3D = null
	var fallback_d: float = SHEEP_NEXT_RANGE
	for s in get_tree().get_nodes_in_group("sheep"):
		if s == null or not is_instance_valid(s) or s == skip:
			continue
		if bool(s.get("eaten")):
			continue
		# Туша с мясом и местом в артели — тоже цель (письмо 12): группа,
		# зарезавшая овцу, расходится и по соседним тушам
		if bool(s.get("dead")):
			if int(s.get("meat_left")) <= 0 or not bool(s.call("butcher_has_room")):
				continue
		elif not bool(s.call("is_free")):
			continue
		var d: float = from.distance_to((s as Node3D).global_position)
		if d >= SHEEP_NEXT_RANGE:
			continue
		if bool(s.call("is_owned")) == want_owned:
			if d < best_d:
				best_d = d
				best = s
		elif d < fallback_d:
			fallback_d = d
			fallback = s
	return best if best != null else fallback

## ── КУДА ВЕСТИ УКРАДЕННУЮ ОВЦУ ────────────────────────────────────────────
## Приоритет — БЛИЖАЙШИЙ ЗАГОН СВОЕЙ СТОРОНЫ, У КОТОРОГО ЕСТЬ МЕСТО. Полный
## загон в выборе не участвует вовсе: довести до него овцу и услышать «мест
## нет» значит потерять всю дорогу. Загонов нет или все полны — ближайший
## склад (замок): там овца либо встанет на выпас (потолок
## CASTLE_GRAZE_LIMIT), либо будет разделана на месте (см. SheepPhase.CARRY)
func _sheep_dest() -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in get_tree().get_nodes_in_group("sheep_pens"):
		if p == null or not is_instance_valid(p) or not p.has_method("accept_sheep"):
			continue
		if int(p.get("faction")) != faction:
			continue
		if p.has_method("has_room") and not bool(p.call("has_room")):
			continue
		var d: float = global_position.distance_to((p as Node3D).global_position)
		if d < bd:
			bd = d
			best = p
	if best != null:
		return best
	return GameManager.get_nearest_dropoff(faction, global_position)

## Сколько овец уже пасётся у ЭТОГО замка (потолок CASTLE_GRAZE_LIMIT)
func _keep_flock(keep: Node3D) -> int:
	var n := 0
	for s in get_tree().get_nodes_in_group("sheep"):
		if s == null or not is_instance_valid(s) or bool(s.get("eaten")):
			continue
		if bool(s.get("dead")):
			continue
		if s.get("keep") == keep:
			n += 1
	return n

## Взять овцу на выпас у замка, если потолок позволяет
func _keep_accepts(keep: Node3D) -> bool:
	if keep == null or not is_instance_valid(keep):
		return false
	# Потолок стада игрока (SHEEP_PLAYER_MAX, ТЗ 19.09.2026)
	if not bool(_SheepS.owned_cap_ok(faction)):
		return false
	return _keep_flock(keep) < _UCfgW.CASTLE_GRAZE_LIMIT

func _dest_edge(dest: Node3D, _dir: Vector3) -> float:
	if dest is Building:
		return (dest as Building).ring_radius()
	return 1.0

## Куда идти к складу — ворота (Building.deposit_point), а не центр здания:
## центр лежит внутри фундамента, и к нему с боков не подойти (ТЗ 19.09.2026)
func _dest_point(dest: Node3D) -> Vector3:
	# Открытый склад (Storehouse) принимает груз с любой стороны (ТЗ 27.10.2026)
	if dest.has_method("deposit_point_from"):
		return dest.call("deposit_point_from", global_position)
	if dest is Building:
		return (dest as Building).deposit_point()
	return dest.global_position

## Дошёл ли до места сдачи у склада
func _at_dest(dest: Node3D) -> bool:
	if dest is Building:
		return (dest as Building).at_deposit(global_position)
	var d: Vector3 = dest.global_position - global_position
	d.y = 0.0
	return d.length() < 1.8

## Бросить овцу (новый приказ, гибель): взятая — снова свободна на месте
func _drop_sheep_job() -> void:
	if _sheep != null and is_instance_valid(_sheep) and _sheep_phase != SheepPhase.NONE:
		_sheep.call("release_from", self)
		if _sheep.has_method("butcher_leave"):
			_sheep.call("butcher_leave", self)
	_sheep = null
	_farm_pen = null
	_sheep_dest_node = null
	_sheep_dest_forced = false
	_sheep_phase = SheepPhase.NONE
	_herding = false
	if carrying_amount <= 0.0 and carrying_type == Constants.RESOURCE_FOOD:
		carrying_type = Constants.RESOURCE_WOOD

func _cancel_sheep_job() -> void:
	var fp: Node3D = farm_pen()
	_drop_sheep_job()
	state = State.IDLE
	# Фермер загона не бросает работу: ждёт следующую овцу у ограды
	if fp != null:
		_farm_pen = fp
		_farm_next()
		return
	_wake_process()

## Туша кончилась: бросить её и СРАЗУ ЗА СЛЕДУЮЩУЮ. Приказ «режь овец» не
## разовый: рабочий, доевший тушу, сам берётся за ближайшую — ровно как
## рубщик переходит на соседнее дерево. Без этого он вставал в IDLE у склада,
## и вся бригада копилась там толпой (заказ спринта 14)
func _finish_sheep_job(done_at: Vector3) -> void:
	var was_owned: bool = _sheep_was_owned
	var fp: Node3D = farm_pen()
	_drop_sheep_job()
	carrying_amount = 0.0
	carrying_type = Constants.RESOURCE_WOOD
	state = State.IDLE
	# Фермер загона берёт следующую овцу ЭТОГО загона (или ждёт у ограды)
	if fp != null:
		_farm_pen = fp
		_farm_next()
		return
	var nxt: Node3D = _next_sheep(done_at, was_owned)
	if nxt != null:
		command_steal_sheep(nxt)
		return
	_wake_process()

func _face_spot(p: Vector3) -> void:
	var to: Vector3 = p - global_position
	to.y = 0.0
	if to.length() > 0.01:
		_facing = to.normalized()

## ── СВОЙ УГОЛ У ТУШИ (ТЗ 14.10.2026, п. 3) ──────────────────────────────
## Фермер загона встаёт у овцы на своём месте круга (SheepPen.
## farm_stand_point), а не там, куда пришёл: иначе вся бригада, идущая от
## склада, вставала одной дугой с одной стороны. Прочие (кража, пастух,
## одиночный ПКМ по туше) — прежнее «дошёл на длину руки»
var _farm_near_t: float = 0.0
const FARM_STAND_TOL := 0.35
## Сколько можно толкаться у туши, не попав на угол (занят соседом,
## расталкивание): дальше работаем оттуда, где стоим
const FARM_STAND_PATIENCE := 1.2

func _farm_goal(around: Vector3) -> Vector3:
	var pen: Node3D = farm_pen()
	if pen == null or not pen.has_method("farm_stand_point"):
		return around
	return pen.call("farm_stand_point", self, around)

func _farm_arrived(goal: Vector3, dist_to_sheep: float, delta: float,
		reach: float = SHEEP_GRAB_DIST) -> bool:
	if farm_pen() == null:
		return dist_to_sheep <= reach
	var g: Vector3 = goal - global_position
	g.y = 0.0
	if g.length() <= FARM_STAND_TOL:
		_farm_near_t = 0.0
		return true
	if dist_to_sheep <= reach:
		_farm_near_t += delta
		if _farm_near_t >= FARM_STAND_PATIENCE:
			_farm_near_t = 0.0
			return true
	else:
		_farm_near_t = 0.0
	return false

func _process_sheep(delta: float) -> void:
	if _sheep_phase == SheepPhase.WAIT:
		_process_farm_wait(delta)
		return
	if _sheep == null or not is_instance_valid(_sheep) or bool(_sheep.get("eaten")):
		# Тушу доели соседи по артели (или она истлела): берёмся за следующую
		# ближайшую — ровно как после своей последней ходки
		_sheep = null
		_finish_sheep_job(_sheep_spot if _sheep_spot != Vector3.ZERO else global_position)
		return
	match _sheep_phase:
		SheepPhase.GO:
			var body: bool = bool(_sheep.get("dead"))
			if not body and not bool(_sheep.call("is_free")):
				# Овцу взял сосед по артели (групповой ПКМ, письмо 12): не
				# стоять, а взять ближайшую другую — живую или тушу с мясом
				var alt: Node3D = _next_sheep(global_position, _sheep_was_owned, _sheep)
				if alt != null:
					command_steal_sheep(alt)
					return
				_cancel_sheep_job()
				return
			var d: Vector3 = _sheep.global_position - global_position
			d.y = 0.0
			var dist: float = d.length()
			# Фермер загона идёт на СВОЙ угол у овцы (ТЗ 14.10.2026, п. 3)
			var goal: Vector3 = _farm_goal(_sheep.global_position)
			if _farm_arrived(goal, dist, delta):
				# ── К ЛЕЖАЩЕЙ ТУШЕ — СРАЗУ НОЖ (артель, спринт 19) ───────────
				if body:
					if int(_sheep.get("meat_left")) <= 0 or not bool(_sheep.call("butcher_join", self)):
						_finish_sheep_job(_sheep.global_position)
						return
					_sheep_spot = _sheep.global_position
					_face_spot(_sheep_spot)
					_sheep_phase = SheepPhase.BUTCHER
					_sheep_cut_t = _sheep_cut_sec()
					state = State.GATHERING
					_wake_process()
					return
				# ── ХОЗЯЙСКУЮ РЕЖЕМ ТАМ, ГДЕ ОНА ПАСЁТСЯ ───────────────────
				# Приказ один и тот же — ПКМ рабочим по овце, — а смысл у него
				# два, и различает их ПРИВЯЗКА: дикая у логова крадётся домой,
				# своя из загона идёт под нож на месте. Тащить свою же овцу к
				# складу незачем, она и так дома
				if bool(_sheep.call("is_owned")) and _herding:
					# Пока шёл — блуждающую уже привязал сосед-пастух: не резать
					# её, а идти за следующей
					_drop_sheep_job()
					_herd_continue()
					return
				if bool(_sheep.call("is_owned")):
					_sheep.call("captured_by", self)
					_sheep_spot = _sheep.global_position
					_face_spot(_sheep_spot)
					_sheep_phase = SheepPhase.KILL
					_sheep_cut_t = _sheep_cut_sec()
					state = State.GATHERING
					_wake_process()
					return
				# Загон, назначенный ПКМ (set_sheep_dest), в силе; иначе —
				# ближайший с местом, иначе склад
				if _sheep_dest_node == null or not is_instance_valid(_sheep_dest_node):
					# Пастух несёт ТОЛЬКО в загон с местом: склад и нож — не его
					_sheep_dest_node = _pen_with_room(global_position) if _herding else _sheep_dest()
					_sheep_dest_forced = false
				if _sheep_dest_node == null:
					_cancel_sheep_job()
					return
				_sheep.call("captured_by", self)
				carrying_type = Constants.RESOURCE_FOOD
				carrying_amount = 0.0
				_sheep_phase = SheepPhase.CARRY
				state = State.RETURNING
				_wake_process()
				return
			move_target = goal
			var dg: Vector3 = goal - global_position
			dg.y = 0.0
			var distg: float = maxf(dg.length(), 0.001)
			var nd: Vector3 = _nav_dir(global_position, move_target, delta, dg / distg)
			_facing = nd
			velocity = nd * move_speed
			_tick_stuck(delta, distg)
			_move_blocked(velocity * delta)
		SheepPhase.CARRY:
			if _sheep_dest_node == null or not is_instance_valid(_sheep_dest_node):
				_cancel_sheep_job()
				return
			var d2: Vector3 = _sheep_dest_node.global_position - global_position
			d2.y = 0.0
			var dist2: float = d2.length()
			var edge: float = _dest_edge(_sheep_dest_node, d2)
			_sheep.call("carry_to", global_position + Vector3(0.0, SHEEP_CARRY_Y, 0.0))
			if dist2 <= edge + SHEEP_STAND_PAD + 0.9 or _at_dest(_sheep_dest_node):
				velocity = Vector3.ZERO
				var out: Vector3 = -d2 / maxf(dist2, 0.001)
				var spot: Vector3 = global_position + Vector3(-out.z, 0.0, out.x) * 1.2
				_sheep.call("drop_at", spot)
				_sheep_spot = spot
				var to_sheep: Vector3 = spot - global_position
				to_sheep.y = 0.0
				if to_sheep.length() > 0.01:
					_facing = to_sheep.normalized()
				# ── ЖИВАЯ ОВЦА В СТАДО, А НЕ ПОД НОЖ ───────────────────────
				# Донесли — сперва пробуем ПОСТАВИТЬ НА ВЫПАС: загон принимает
				# по accept_sheep, замок — по своему потолку. Приняли — работа
				# кончена, овца пасётся и плодится. Мест нет нигде — режем
				# здесь же, у склада: иначе украденная овца была бы потеряна
				var taken := false
				if _sheep_dest_node.has_method("accept_sheep"):
					taken = bool(_sheep_dest_node.call("accept_sheep", _sheep))
				elif _keep_accepts(_sheep_dest_node):
					_sheep.call("bind_to_keep", _sheep_dest_node, faction)
					taken = true
				if taken:
					_sheep.call("release_from", self)
					_sheep = null
					_sheep_phase = SheepPhase.NONE
					_sheep_dest_node = null
					_sheep_dest_forced = false
					carrying_amount = 0.0
					carrying_type = Constants.RESOURCE_WOOD
					state = State.IDLE
					if _herding:
						# Пастух: следующая блуждающая / рутина забоя / покой
						herd_trips += 1
						_herd_continue()
						return
					_wake_process()
					return
				# ── ПАСТУХ У ПОЛНОГО ЗАГОНА (место заняли, пока нёс) ─────────
				# Другой загон с местом — туда; нет — овца остаётся здесь
				# блуждающей, рабочий встаёт (ТЗ 19.09.2026, блок 3)
				if _herding:
					var alt_pen: Node3D = _pen_with_room(global_position, _sheep_dest_node)
					if alt_pen != null:
						_sheep_dest_node = alt_pen
						_sheep_dest_forced = false
						_sheep.call("captured_by", self)
						state = State.RETURNING
						_wake_process()
						return
					_cancel_sheep_job()
					return
				# ── НАЗНАЧЕННЫЙ ЗАГОН ПОЛОН — В БЛИЖАЙШИЙ С МЕСТОМ (письмо 10) ──
				# Игрок показал загон, а там уже двадцать голов: овцу несём в
				# другой загон стороны, где место есть; нет такого — режем здесь
				if _sheep_dest_forced:
					_sheep_dest_forced = false
					var alt: Node3D = _sheep_dest()
					if alt != null and alt != _sheep_dest_node and alt.has_method("accept_sheep"):
						_sheep_dest_node = alt
						_sheep.call("captured_by", self)
						state = State.RETURNING
						_wake_process()
						return
				_sheep_phase = SheepPhase.KILL
				_sheep_cut_t = _sheep_cut_sec()
				state = State.GATHERING
				_wake_process()
				return
			var nd2: Vector3 = _nav_dir(global_position, _dest_point(_sheep_dest_node),
				delta, d2 / maxf(dist2, 0.001))
			_facing = nd2
			velocity = nd2 * move_speed
			_tick_stuck(delta, dist2)
			_move_blocked(velocity * delta)
		SheepPhase.KILL:
			# ПЯТЬ УДАРОВ НОЖОМ — И ОВЦА МЕРТВА (прямой заказ спринта 13).
			# Дальше начинается вынос мяса ходками, и мёртвая туша обязана
			# ЛЕЖАТЬ на месте всё это время (Sheep.kill_flip кладёт её на бок)
			velocity = Vector3.ZERO
			_sheep_cut_t -= delta
			if _sheep_cut_t > 0.0:
				return
			_sheep_cut_t = _sheep_cut_sec()
			_sheep_cuts += 1
			_sheep_cuts_total += 1
			_sheep.call("wound_flash")
			AudioManager.play_3d("chop", global_position)
			if _sheep_cuts < SHEEP_KILL_CUTS:
				return
			_sheep_cuts = 0
			_sheep.call("kill_by", self)
			# Место туши берём У НЕЁ, а не у себя: убитая на выпасе лежит там,
			# где паслась, и возвращаться (SheepPhase.BACK) надо именно туда
			_sheep_spot = _sheep.global_position
			_sheep.call("butcher_join", self)
			_sheep_phase = SheepPhase.BUTCHER
		SheepPhase.BUTCHER:
			velocity = Vector3.ZERO
			_sheep_cut_t -= delta
			if _sheep_cut_t > 0.0:
				return
			_sheep_cut_t = _sheep_cut_sec()
			_sheep_cuts += 1
			_sheep_cuts_total += 1
			_sheep.call("wound_flash")
			AudioManager.play_3d("chop", global_position)
			if _sheep_cuts < SHEEP_CUTS_PER_MEAT:
				return
			# ── КУСОК ОТРЕЗАН: НЕСЁМ ЕГО НА СКЛАД ──────────────────────────
			# Мясо зачисляется НЕ ЗДЕСЬ, а по приходу (SheepPhase.HAUL): это и
			# есть заказанная ходка, иначе груз на руках был бы декорацией.
			# КУСОК СПИСЫВАЕТСЯ С ТУШИ (Sheep.take_meat): артель делит один
			# запас, и когда он кончился — все за следующую овцу
			_sheep_cuts = 0
			if not bool(_sheep.call("take_meat")):
				_finish_sheep_job(_sheep_spot)
				return
			carrying_type = Constants.RESOURCE_FOOD
			carrying_amount = MEAT_PER_TRIP * meat_cut_mult(faction)
			# ТЗ 30.11.2026, п. 1: склад выбирается заново НА КАЖДУЮ ходку (раз,
			# от туши) — иначе фермер вечно носил в крепость, хотя рядом уже
			# построили склад
			if _sheep_dest_node != null and not (is_instance_valid(_sheep_dest_node)
					and _sheep_dest_node.has_method("accept_sheep")):
				_sheep_dest_node = null
			_sheep_phase = SheepPhase.HAUL
			state = State.RETURNING
			_wake_process()
		SheepPhase.HAUL:
			# МЯСО НЕСЁТСЯ НА СКЛАД, А НЕ В ЗАГОН. Загон — место выпаса, склада
			# у него нет вовсе; и убить овцу могли прямо в нём, за полкарты от
			# замка. Цель ходки поэтому пересчитывается один раз, здесь
			if _sheep_dest_node == null or not is_instance_valid(_sheep_dest_node) \
					or _sheep_dest_node.has_method("accept_sheep") \
					or _ret_epoch != GameManager.dropoff_epoch:
				_ret_epoch = GameManager.dropoff_epoch
				_sheep_dest_node = GameManager.get_nearest_dropoff(faction, global_position)
			if _sheep_dest_node == null or not is_instance_valid(_sheep_dest_node):
				# СКЛАДА НЕТ — ЖДЁМ С КУСКОМ В РУКАХ (ТЗ 24.09.2026, второе
				# письмо). Прежде работа отменялась, и фермер загона шёл резать
				# ТУ ЖЕ тушу заново: кусок пропадал, туша таяла без единой
				# ходки, а со стороны это выглядело как стоящие у загона рабочие
				velocity = Vector3.ZERO
				return
			var dh: Vector3 = _sheep_dest_node.global_position - global_position
			dh.y = 0.0
			var disth: float = dh.length()
			var edgeh: float = _dest_edge(_sheep_dest_node, dh)
			if disth <= edgeh + SHEEP_STAND_PAD or _at_dest(_sheep_dest_node):
				velocity = Vector3.ZERO
				# Множитель загона «Мясо» — ПРИ СДАЧЕ (ТЗ 05.11.2026, п. 2)
				var meat_in: float = carrying_amount * eco_deposit_mult(faction, Constants.RESOURCE_FOOD)
				ResourceManager.gather_resource(faction, Constants.RESOURCE_FOOD, meat_in)
				meat_delivered += meat_in
				carrying_amount = 0.0
				_sheep_trips += 1
				# ТУША ВЫРАБОТАНА — запас у неё кончился (артель) либо это
				# моя последняя ходка: туша исчезает, рабочий — за следующую
				var exhausted: bool = _sheep_trips >= SHEEP_MEAT_TRIPS
				if _sheep != null and is_instance_valid(_sheep) and int(_sheep.get("meat_left")) <= 0:
					exhausted = true
				if exhausted:
					if _sheep != null and is_instance_valid(_sheep):
						_sheep.call("consume")
					_sheep = null
					_finish_sheep_job(_sheep_spot)
					return
				_sheep_phase = SheepPhase.BACK
				state = State.MOVING
				_wake_process()
				return
			var ndh: Vector3 = _nav_dir(global_position, _dest_point(_sheep_dest_node),
				delta, dh / maxf(disth, 0.001))
			_facing = ndh
			velocity = ndh * move_speed
			_tick_stuck(delta, disth)
			_move_blocked(velocity * delta)
		SheepPhase.BACK:
			var db: Vector3 = _sheep_spot - global_position
			db.y = 0.0
			var distb: float = db.length()
			var goalb: Vector3 = _farm_goal(_sheep_spot)
			if _farm_arrived(goalb, distb, delta, SHEEP_GRAB_DIST + SHEEP_BACK_PAD):
				velocity = Vector3.ZERO
				var to_body: Vector3 = _sheep_spot - global_position
				to_body.y = 0.0
				if to_body.length() > 0.01:
					_facing = to_body.normalized()
				_sheep_phase = SheepPhase.BUTCHER
				_sheep_cut_t = _sheep_cut_sec()
				state = State.GATHERING
				_wake_process()
				return
			var dgb: Vector3 = goalb - global_position
			dgb.y = 0.0
			var distgb: float = maxf(dgb.length(), 0.001)
			var ndb: Vector3 = _nav_dir(global_position, goalb, delta, dgb / distgb)
			_facing = ndb
			velocity = ndb * move_speed
			_tick_stuck(delta, distgb)
			_move_blocked(velocity * delta)

# Зовёт ConstructionSite, когда здание достроено
## stand — куда выйти из-за рисунка готового здания (ConstructionSite.
## front_stands); Vector3.INF — стоять где стоял
func on_construction_finished(stand: Vector3 = Vector3.INF) -> void:
	build_target = null
	state = State.IDLE
	# ── ДОСТРОИЛИ — ПРИКАЗ ИГРОКА ИСПОЛНЕН (лог .exe 14.11.2026) ────────────
	# Замок хода от приказа «строить» доживал до выхода из-за рисунка, и шаг
	# в сторону (command_move без player_order) зонд считал перехватом приказа:
	# 10 «internal_move_over_move» у рабочих в один кадр. Приказ кончился
	# здесь, а не на выходе
	_move_lock = 0.0
	if _advance_build_queue():
		return
	if stand != Vector3.INF:
		super.command_move(stand)
		return
	_wake_process()

## ── СЛЕДУЮЩАЯ ПЛОЩАДКА ИЗ ОЧЕРЕДИ SHIFT (13.09.2026) ────────────────────────
## Жалоба владельца: «три рабочих, пять зданий через Shift — строят только
## первые два, дальше фундаменты стоят». Причина была ЗДЕСЬ: следующая
## площадка бралась через command_build(nxt) с queue = false, а такой вызов
## ОЧИЩАЕТ остаток очереди — после первой стройки вторая начиналась с пустым
## хвостом. Теперь переход идёт с queue = true: очередь живёт, пока в ней
## есть хоть одна недостроенная площадка. Достроенные другими и снесённые
## пропускаются. true — приказ отдан, false — очередь пуста
func _advance_build_queue() -> bool:
	var chain: bool = repair_chain
	while not _build_queue.is_empty():
		var nxt = _build_queue.pop_front()
		if nxt != null and is_instance_valid(nxt) and nxt.get("_done") != true \
				and not (chain and nxt.has_method("repair_done") and bool(nxt.call("repair_done"))):
			command_build(nxt as Node3D, true)
			repair_chain = chain
			return true
	if chain and _PerfW.repair_all:
		var nb: Node3D = _next_damaged()
		if nb != null:
			repair_chain_hops += 1
			command_build(nb, true)
			repair_chain = true
			return true
	repair_chain = false
	# ── ДОСТРОИЛ — ИДЁТ К СЛЕДУЮЩЕМУ НЕДОСТРОЮ (ТЗ 25.11.2026, вечер, п. 3,
	# ручка build_all_sites) ── очередь Shift сбилась (любой другой приказ её
	# чистит) — клик по одному фундаменту достраивал только его, остальные
	# стояли на 1 %. Теперь рабочий игрока после стройки берёт ближайшую
	# недостроенную площадку своей стороны, пока такие есть
	if _PerfW.build_all_sites and (faction == Constants.FACTION_PLAYER or (_PerfW.red_recovery and faction == Constants.FACTION_ENEMY)) and not chain:
		var ns: Node3D = _next_site()
		if ns != null:
			build_chain_hops += 1
			command_build(ns, true)
			return true
	return false

## Счётчик переходов «достроил — к следующему недострою» (стендам)
var build_chain_hops: int = 0

func _next_site() -> Node3D:
	var best: Node3D = null
	var bd: float = INF
	var mp: Vector3 = global_position
	for b in get_tree().get_nodes_in_group("construction_sites"):
		if b == null or not is_instance_valid(b) or not (b is Node3D):
			continue
		if b.get("_done") == true or int(b.get("faction")) != faction:
			continue
		if b.has_method("is_dead") and bool(b.call("is_dead")):
			continue
		# Площадку, брошенную как недостижимую, цепочка «к следующему
		# недострою» не берёт (ТЗ 10.12.2026, п. 3): рабочий, только что
		# отказавшийся от неё, брал её же как ближайшую — и крутился у подножия
		# плато бесконечно (и у игрока, и у красного). Явный приказ — работает
		if (b as Node).has_meta("unreachable_giveups"):
			continue
		var d: float = ((b as Node3D).global_position - mp).length_squared()
		if d < bd:
			bd = d
			best = b
	return best

## ДОПУСК ПРИХОДА НА СТРОЙКУ, сверх стены здания. Щедрый по той же причине,
## что и SLOT_ARRIVE у жилы: в артели соседи всё время подталкивают друг друга,
## и узкий круг не достигается вовсе. Но «пришёл» и «стоит где надо» — разные
## вещи, добор до стены идёт ниже (см. ConstructionSite.WORK_PAD)
const BUILD_ARRIVE_PAD := 0.9

## Защёлка «я уже на стройке» (разбор — в _process_build).
## Снимается там же и любым новым приказом на стройку
var _build_settled: bool = false

## КУДА рабочий доводит себя, встав на работу: отступ от стены здания.
## ЗЕРКАЛО ConstructionSite.WORK_PAD, а не ссылка на него: Building.gd
## предзагружает Worker.tscn, поэтому preload ConstructionSite.gd отсюда
## замкнул бы цикл Worker → ConstructionSite → Building → Worker.tscn.
## Меняешь одно — поменяй и второе (оба числа названы одинаково)
const BUILD_STAND_PAD := 0.25

func _process_build(delta: float) -> void:
	if build_target == null or not is_instance_valid(build_target) \
			or build_target.get("_done") == true \
			or (build_target.has_method("repair_done") and bool(build_target.call("repair_done"))):
		# Площадку достроили без нас (артель дошла раньше, а нас в строителях
		# ещё не было) или снесли — ОЧЕРЕДЬ ПРИ ЭТОМ НЕ ТЕРЯЕТСЯ: следующая
		# площадка берётся тем же путём, что и по сигналу «достроено».
		# СРАВНЕНИЕ С true, А НЕ bool(): целью бывает и РУДНИК (тот же утиный
		# контракт work_position/add_builder), у него поля _done нет, get даёт
		# null, а bool(null) — SCRIPT ERROR на каждом кадре (qa_gold_mine)
		build_target = null
		state = State.IDLE
		if not _advance_build_queue():
			_wake_process()
		return
	# ── ТОЧКА СТОЯНИЯ — ПОД СОБОЙ У СТЕНЫ (письмо 12) ──────────────────────
	# Раньше рабочий шёл лучом в ЦЕНТР площадки и вставал там, где луч
	# пересекал стену: у нарисованного основания (спринт 19) все лучи
	# сходились в одну точку, артель толпилась в ней, и четвёртый строитель
	# в порог прихода не попадал никогда («бежит на месте у стройки»). Теперь
	# точка — ближайшая к рабочему точка стены (ConstructionSite.work_position:
	# спереди отрезок рисунка, сзади и сбоку коробка), и он идёт ИМЕННО к ней:
	# артель ложится вдоль стены сама, порог прихода один — BUILD_ARRIVE_PAD
	var wp: Vector3 = build_target.global_position
	if _PerfW.build_slots and build_target.has_method("work_slot"):
		wp = build_target.work_slot(self)
	elif build_target.has_method("work_position"):
		wp = build_target.work_position(global_position)
	var dir := wp - global_position
	dir.y = 0.0
	var dist := dir.length()
	var edge: float = 0.0
	# ── ПРИХОД НА СТРОЙКУ ЗАЩЁЛКИВАЕТСЯ ──────────────────────────
	# Жалоба владельца: «второй рабочий подходит, встаёт рядом и
	# визуально ничего не делает». Здесь была КАЧЕЛЯ, та же самая, что
	# ловилась у секторов вокруг здания (см. Unit._ring_done): оба рабочих
	# идут в ОДНУ точку у стены, разбор наложения отталкивает второго на
	# полметра — и тем самым выводит его ЗА порог прихода. Дальше он
	# СНИМАЛ себя с артели (remove_builder) и шёл обратно — то есть и стройку
	# не ускорял, и анимацию имел ходьбы, а не молотка.
	# Защёлка взводится в момент прихода, а снимается только настоящим
	# уходом со стройки (втрое дальше порога) или новым приказом:
	# толчок соседа стройку больше не рвёт
	var leave: float = edge + BUILD_ARRIVE_PAD * (3.0 if _build_settled else 1.0)
	if dist > leave:
		_build_settled = false
		# Ещё идём к стройке
		if build_target.has_method("remove_builder"):
			build_target.remove_builder(self)
		# Обход скал на пути к стройке — как у приказа MOVE (ТЗ 18.09.2026, п. 8)
		var ndir: Vector3 = _nav_dir(global_position, wp, delta, dir / maxf(dist, 0.001))
		_facing  = ndir
		velocity = ndir * move_speed
		# ── ДЕТЕКТОР ЗАЦИКЛИВАНИЯ РАБОТАЕТ И ЗДЕСЬ (см. Unit._tick_stuck) ────
		# Дорога на стройку идёт через тот же `_move_blocked`, то есть обход
		# стволов на ней есть — а признать себя наматывающим круги было нечем:
		# детектор жил в `_process_move`, куда эта ветка не заходит вовсе.
		# Рабочий мог обходить один комель по кругу до конца партии
		_tick_stuck(delta, dist)
		# Шаг через _move_blocked: он обходит озеро ПО БЕРЕГУ. Раньше шаг в воду
		# просто отбрасывался, и рабочий, у которого стройка за озером, замирал
		# у кромки навсегда
		_move_blocked(velocity * delta)
		return
	_reset_stuck()
	# Пришли: стоим и машем молотком
	_build_settled = true
	velocity = Vector3.ZERO
	if build_target.has_method("add_builder"):
		build_target.add_builder(self)
	# ── ДОБОР ВПЛОТНУЮ УЖЕ НА РАБОТЕ ────────────────────────────────────────
	# Ровно тот же приём, что и у жилы (_process_gather): приход засчитан щедро,
	# а стоять рабочий обязан у самой стены. Шаг крошечный и velocity не трогает,
	# поэтому анимация остаётся «молоток», а не «бежит», и расталкиванию соседей
	# это не мешает — поправка расталкивания больше этого шага
	# Точка work_position уже лежит на отступе от стены (ТЗ 26.11.2026, п. 2,
	# build_stand_close): второй BUILD_STAND_PAD держал рабочего ещё на 0.25 м
	# дальше — добор идёт до самой точки
	var stand: float = edge if _PerfW.build_stand_close else edge + BUILD_STAND_PAD
	if dist > stand + SLOT_SETTLE:
		_facing = dir / maxf(dist, 0.001)
		_move_blocked(_facing * (SETTLE_SPEED * delta))

## Расстояние от центра стройки до её стены по направлению dir.
## Считает сама площадка (ConstructionSite.edge_distance) — там же, где
## размечается work_position, поэтому порог и точка стояния не разъезжаются.
## Запасная ветка — для целей без этого метода (обычное здание, стенд)
func _build_edge(dir: Vector3) -> float:
	if build_target.has_method("edge_distance"):
		# НАПРАВЛЕНИЕ — ОТ ПЛОЩАДКИ К РАБОЧЕМУ, как у work_position: стена по
		# рисунку (FRONT_EDGE) лежит только с лицевой стороны (+Z), и знак
		# решает, какую стену спрашивают. dir здесь считан от рабочего к
		# площадке, поэтому переворачивается (спринт 19, письмо 9)
		return float(build_target.edge_distance(-dir))
	var bs: Vector3 = build_target.build_size
	return maxf(bs.x, bs.z) * 0.5

# Тип ресурса, с которым сейчас работаем (цель добычи приоритетнее груза)
func _work_res_type() -> int:
	if gather_target != null and is_instance_valid(gather_target):
		return gather_target.resource_type
	return carrying_type

## Ресурс, которым рабочий занят прямо сейчас (добывает или несёт на склад),
## иначе -1. Публичный — читает HUD для счётчика "рабочих на ресурсе" в
## карточке ресурсной панели; вызывается редко (раз в секунду по таймеру),
## так что обход group("player_units") в HUD допустим — это не горячий путь
func active_resource_type() -> int:
	if state == State.GATHERING or state == State.RETURNING:
		return _work_res_type()
	return -1

## К КАКОМУ РЕСУРСУ РАБОЧИЙ ПРИПИСАН — независимо от того, что он делает
## ПРЯМО СЕЙЧАС. В отличие от active_resource_type(), которая отвечает только
## за два состояния из четырёх, эта видит и того, кто ИДЁТ к жиле: за рейс
## рабочий большую часть времени именно шагает, и по «сиюминутному» состоянию
## бригада из пяти человек выглядела то занятой, то пустой (см. HUD-приток).
## -1 — не добытчик: получил прямой приказ, строит, дерётся
func assigned_resource_type() -> int:
	# Фермер (овца, туша, ожидание у загона) — на мясе во всех фазах
	if _sheep_phase != SheepPhase.NONE:
		return Constants.RESOURCE_FOOD
	if _gather_res_type >= 0:
		return _gather_res_type
	if carrying_amount > 0.0:
		return carrying_type
	return active_resource_type()

# Выбор анимации Pawn по состоянию: инструмент при добыче, груз при переноске
func _update_sprite_anim() -> void:
	if _pawn_sprite == null:
		super._update_sprite_anim()
		return
	# Замах топором в бою (спринт 19) держит ленту, как у любого бойца
	if now_ms < _anim_lock_until_ms:
		return
	var want := "idle"
	match state:
		State.BUILDING:
			# У самой стройки — МОЛОТОК, по дороге к ней — обычный бег
			# ПО ФАКТУ ПЕРЕМЕЩЕНИЯ, А НЕ ПО velocity: velocity — это
			# НАМЕРЕНИЕ идти, и у рабочего, вставшего вплотную к срубу, оно
			# остаётся ненулевым. Это и есть жалоба «бегут на месте вместо
			# анимации молотка» — та же грабля, что уже ловилась у пехоты
			# МОЛОТОК — ТОЛЬКО ПОСЛЕ ПРИХОДА (заказ 10.09.2026): пока рабочий
			# идёт к площадке, играет ходьба; защёлка _build_settled взводится
			# у самой стены (_process_build). Прежнее «стоит — значит молоток»
			# давало удар киянкой на месте в первый кадр приказа («забивает
			# гвозди в воздух»): окно замера хода ещё пусто
			want = "build" if _build_settled else "walk"
		State.GATHERING:
			# ── РАЗДЕЛКА ОВЦЫ — ВСЕГДА НОЖ, И ЭТО НЕ СОВПАДЕНИЕ ──────────────
			# Лента выбиралась по РЕСУРСУ (_work_res_type), а он у режущего
			# овцу совпадал с едой лишь потому, что фаза переноски выставляла
			# carrying_type = FOOD. Разделка СВОЕЙ овцы на выпасе такой фазы
			# не проходит вовсе (приказ идёт сразу в KILL), и рабочий махал
			# ТОПОРОМ. Спрашиваем сам род работы, а не её побочный признак
			if _sheep_phase == SheepPhase.KILL or _sheep_phase == SheepPhase.BUTCHER:
				want = "harvest"
			else:
				match _work_res_type():
					Constants.RESOURCE_WOOD:
						want = "chop"      # ТОПОР
					Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE:
						want = "mine"      # КИРКА
					_:
						want = "harvest"   # нож (еда/вода)
		State.RETURNING:
			# ── ОВЦУ НЕСУТ НА ГОЛОВЕ, А НЕ КУСКОМ МЯСА (заказ 10.09.2026) ──
			# На время переноски самой овцы лента груза не нужна вовсе: овца
			# едет отдельным спрайтом над головой (Sheep.carry_to), а
			# «Pawn_Run Meat» рисовал ЕЩЁ и кусок мяса в руках
			if _sheep_phase == SheepPhase.CARRY:
				want = "walk"
			else:
				match carrying_type:
					Constants.RESOURCE_WOOD:
						want = "carry_wood"
					Constants.RESOURCE_STONE:
						# Отдельный лист камня есть не во всех цветовых наборах —
						# где его нет, остаётся прежний «мешок» carry_gold
						want = "carry_stone" if _has_anim("carry_stone") else "carry_gold"
					Constants.RESOURCE_GOLD:
						want = "carry_gold"
					Constants.RESOURCE_FOOD:
						want = "carry_meat"
					_:
						want = "walk"
		State.MOVING:
			want = "walk"
		_:
			want = "walk" if walk_anim_recently() else "idle"
	# Через _set_anim: вид бойца живёт числами в Unit, узел спрайта в общей
	# отрисовке не трогается вовсе (см. Unit._look_bind)
	if want != _anim_name:
		_set_anim(want)

## Переопределяет Unit.tick_physics (см. шапку там же — централизованный тик
## через GameManager, метод больше не движковая нотификация)
func tick_physics(delta: float, prof: bool = false, bm: bool = true,
		bonus_ver: int = -1) -> void:
	if not _fight_task.is_empty():
		_fight_resume_tick()
	# ── ТЗ 17.12.2026: якорь «стою на месте» и отбой от отряда ────────────────
	var _stk_p: Vector3 = position if _local_xform else global_position
	var _stk_dx: float = _stk_p.x - _stk_x
	var _stk_dz: float = _stk_p.z - _stk_z
	if state != _stk_state or not (_stk_dx * _stk_dx + _stk_dz * _stk_dz < STK_MOVE_M * STK_MOVE_M):
		_stk_state = state
		_stk_x = _stk_p.x
		_stk_z = _stk_p.z
		_stk_ms = Unit.game_ms()
		_calm_fails = 0
	if _jobless_ms != 0 and state != State.IDLE:
		_jobless_ms = 0
	if _fb_fighting:
		_fight_back_tick(delta)
	# С грузом рабочий идёт медленнее (walk_speed_loaded из конфига)
	# Ветка «груз и шаг» (bonus_walk_pct, ТЗ 24.09.2026): прежний bonus_speed
	# сюда не доезжал вовсе — поле скорости рабочий переписывает каждый тик
	# Стоящему у жилы и у стены скорость не нужна (worker_lite): два поиска
	# бонусов кузницы на тик — зря; её пересчитает первый же тик в пути
	if not (_PerfW.worker_lite and (state == State.GATHERING or state == State.BUILDING)):
		var walk_k: float = 1.0 + GameManager.unit_bonus(faction, stat_id, "bonus_walk_pct")
		# Ход С ГРУЗОМ — своя ветка (bonus_walk_loaded_pct, ТЗ 24.09.2026-2)
		if state == State.RETURNING:
			walk_k += GameManager.unit_bonus(faction, stat_id, "bonus_walk_loaded_pct")
		move_speed = (walk_speed_loaded if state == State.RETURNING else walk_speed_empty) * walk_k
	var wt := _work_res_type()
	if _axe:
		_axe.visible = (state == State.GATHERING and wt == Constants.RESOURCE_WOOD)
	if _pickaxe:
		_pickaxe.visible = (state == State.GATHERING and
				(wt == Constants.RESOURCE_GOLD or wt == Constants.RESOURCE_STONE))
	if _cargo_indicator:
		_cargo_indicator.visible = (state == State.RETURNING and carrying_amount > 0.0
				and _pawn_sprite == null)   # у Pawn груз виден в самой анимации
		if _cargo_indicator.visible:
			_update_cargo_color()

	# ── СТРОКА ЯДРА АРМИИ ПИШЕТСЯ И В «РАБОЧИХ» СОСТОЯНИЯХ ─────────────────
	# Здесь стоял GameManager.unit_grid.update(self). После перехода на плоскую
	# сетку (Фаза 2) этот метод — ЗАГЛУШКА: сетка собирается из строк целиком
	# раз в кадр. А строку рабочего в этих трёх ветках не писал никто: базовый
	# tick_physics с его write_pose вызывается только в ветке `else`.
	#
	# Пока по строкам считались лишь соседи, это выглядело как «рабочий иногда
	# стоит не в той ячейке». В Фазе 4 из строки стал браться и КАДР ОТРИСОВКИ —
	# и баг вылез в полный рост: логика уходила к дереву, а спрайт оставался на
	# точке последней записи, то есть у замка, и махал молотком по воздуху.
	# В конце работы боец «телепортировался» — это первая запись строки после
	# возврата в обычное состояние.
	#
	# Рабочий в этих состояниях двигается сам (подход к слоту, доводка
	# SETTLE_SPEED, ход к точке сдачи), поэтому писать надо КАЖДЫЙ тик, а не по
	# порогу
	# ── «Я РАБОТАЮ» — РАЗРЕШЕНИЕ СТОЯТЬ ТЕСНЕЕ ──────────────────────────────
	# Заказ владельца: у одного дерева или у кучи руды бригада должна слипаться,
	# накладываясь примерно на треть спрайта. Признак читает пакетный разбор
	# наложений (ArmySoA.batch_separation, F_WORKING), он же его и единственный
	# читатель. Пишется признак ЗДЕСЬ, в одном месте на все состояния, — иначе
	# его пришлось бы снимать в каждом приказе, и один забытый путь оставил бы
	# бойца «работающим» навсегда
	# ЛЕС-СТЕНА (ТЗ 24.09.2026, п. 13): тот же признак пропускает рабочего в
	# маску леса — он идёт к дереву кромки и выносит дерево, стоя внутри
	# полосы. Поэтому признак горит и на всём рейсе лесоруба, а не только у
	# ствола: иначе к внутренней стороне дерева он бы не подошёл никогда
	var lumber: bool = _gather_res_type == Constants.RESOURCE_WOOD and gather_target != null
	var working: bool = state == State.GATHERING or state == State.BUILDING or lumber
	if working != _soa_working and _soa >= 0:
		_soa_working = working
		GameManager.army.set_flag(_soa, _Army.F_WORKING, working)

	# ── ОКНО ЗАМЕРА РАБОТАЕТ И В «РАБОЧИХ» СОСТОЯНИЯХ ───────────────
	# Две жалобы владельца с ОДНОЙ причиной: «рабочие, неся ресурсы в
	# замок, идут спиной вперёд» и «на стройке бегут на месте вместо
	# анимации молотка». Оба ответа — и «идёт ли», и «куда» — считает
	# окно замера в базовом tick_physics, а три ветки ниже до него НЕ
	# ДОХОДЯТ вовсе — выходят раньше. Значит, у работающего оно не
	# тикало ни разу: _mv_dir оставался направлением К дереву, пока
	# рабочий едет ОТ него, — и зеркало честно рисовало его спиной.
	# Одного вызова хватает на обе беды и на все три ветки
	# …И ПРИЗНАК «ИДУ» ПЕРЕВОДИТСЯ ТУТ ЖЕ (письмо 12: «бег на месте у стройки»).
	# Окно замера тикало, а сам признак _mv_moving переводит только базовый
	# тик — в BUILDING/GATHERING/RETURNING он замирал на значении из марша:
	# рабочий, вставший к стене, числился идущим до конца стройки
	var _mv_now_w: int = _sample_movement()
	var _mv_want_w: bool = _mv_now_w < _mv_until_ms
	if _mv_want_w != _mv_moving:
		_mv_moving = _mv_want_w
		mark_pose_dirty(20)
	if _sheep_phase != SheepPhase.NONE:
		_sync_soa_row()
		_process_sheep(delta)
		if state == State.GATHERING:
			_animate_chop(delta)     # нож — тем же замахом
		return
	if state == State.BUILDING:
		_sync_soa_row()
		_process_build(delta)
		if _build_settled:
			_animate_chop(delta)     # тот же замах — только молотком, и только у стены
	elif state == State.GATHERING:
		_sync_soa_row()
		_process_gather(delta)
		_animate_chop(delta)
	elif state == State.RETURNING:
		_sync_soa_row()
		_process_return(delta)
		# РАСТАЛКИВАНИЯ СОЮЗНИКОВ ЗДЕСЬ БОЛЬШЕ НЕТ (см. шапку Unit.gd). Бригада,
		# сходящаяся к одной точке сдачи, теперь просто слипается в кучу и
		# замирает — вместо того чтобы вечно переталкиваться у склада
	else:
		# Цель исчезла, пока рабочий к ней шёл (дерево дорубил сосед) —
		# перенацеливаемся на ближайшее живое дерево, а не идём к пустому месту
		if state == State.MOVING and _gather_res_type >= 0 \
				and (gather_target == null or not is_instance_valid(gather_target)
					or gather_target.remaining <= 0.0):
			gather_target = null
			_auto_find_resource(_gather_res_type)
			return
		# ДОШЁЛ ДО СВОЕГО СЛОТА — БЕРЁМСЯ ЗА ИНСТРУМЕНТ.
		#
		# Порог прихода у базового класса — 30 см, а рабочего в бригаде
		# постоянно подталкивают соседи: в такой круг он мог не попасть НИКОГДА.
		# Отсюда вечный цикл «подошёл — приказ заново — подошёл», то есть
		# топтание у жилы без начала добычи. Здесь порог свой, вдвое шире
		# (SLOT_ARRIVE), и этого хватает, чтобы толчея не мешала приходу.
		#
		# ПРОВЕРЯЕТСЯ ИМЕННО СЛОТ, А НЕ ДИСТАНЦИЯ ДО ЖИЛЫ. Соблазн начать
		# работу «как только дотянулся» проверен и отброшен: бригада подходит
		# к камню с одной стороны, границу дотягивания все пересекают почти в
		# одной точке и там же встают — замер показал просвет 0.32 м вместо
		# положенных 1.1 м по разметке кольца. Свой слот разводит их по кругу
		if state == State.MOVING and _at_gather_slot() and _in_work_reach():
			velocity      = Vector3.ZERO
			state         = State.GATHERING
			_gather_timer = _cycle_time()
			_wake_process()
			return
		# ── ЗАЖАТ В КУЧЕ ПО ДОРОГЕ К МЕСТУ (ТЗ 22.11.2026, п. Б3, worker_pile_stop) ─
		# Место на кольце снаружи кучи, и внутрь её контура рабочий попадает,
		# только когда идёт к месту СКВОЗЬ камни: шаг упирается в куски, выход
		# из непроходимого отбрасывает его на 0.7 м назад, и он идёт снова —
		# «трясётся в камнях» (зонд qa_idle/Jit, красные рабочие у (−130, 110)).
		# Внутри контура полсекунды и инструмент достаёт — работает здесь
		if _PerfW.worker_pile_stop and state == State.MOVING and gather_target != null 				and is_instance_valid(gather_target) and _in_work_reach() 				and gather_target.outward_push(global_position) != Vector3.ZERO:
			_pile_t += delta
			if _pile_t >= 0.5:
				_pile_t = 0.0
				pile_stops += 1
				move_target = global_position
				velocity      = Vector3.ZERO
				state         = State.GATHERING
				_gather_timer = _cycle_time()
				_wake_process()
				return
		else:
			_pile_t = 0.0
		# Ход без продвижения (ручка worker_idle_calm): встать / сменить жилу
		if _PerfW.worker_idle_calm and state == State.MOVING and not retreating \
				and shelter_host == null and Unit.game_ms() - _stk_ms >= CALM_MOVE_MS \
				and _calm_stall(Unit.game_ms()):
			return
		super.tick_physics(delta, prof, bm, bonus_ver)
		# ── ЗАСТРЯЛ ПО ДОРОГЕ К СВОЕЙ ТОЧКЕ — БЕРЁМ ДРУГУЮ ─────────────────
		# Первая ступень лечения застревания — выключить стволы (см.
		# Unit.TRUNK_IGNORE_SEC), и почти всегда её хватает. Эта ступень
		# ВТОРАЯ и срабатывает только когда первая уже не помогла: столько
		# проверок подряд без продвижения означает, что держит НЕ ствол —
		# чужое тело, край воды, край карты, — и выключать нечего. Тогда
		# меняется сама цель: место на кольце, а не способ до него дойти.
		# Порог в тактах, а не в кадрах: такт детектора STUCK_CHECK_SEC
		# Упёрся, а топор уже достаёт до ствола — рубит с места (ручка
		# gather_slot_passable): место за спиной соседа или у кромки чащи
		if _PerfW.gather_slot_passable and _stuck_streak >= 2 and state == State.MOVING \
				and gather_target != null and is_instance_valid(gather_target) and _in_work_reach():
			_reset_stuck()
			move_target = global_position
			velocity = Vector3.ZERO
			state = State.GATHERING
			_gather_timer = _cycle_time()
			_wake_process()
			return
		if _stuck_streak >= STUCK_REPATH_TICKS and state == State.MOVING \
				and gather_target != null and is_instance_valid(gather_target):
			_reset_stuck()
			move_target = gather_target.claim_slot(self, true)
			_gather_slot_valid = true
		if state == State.IDLE and gather_target != null and is_instance_valid(gather_target):
			if _in_work_reach():
				state         = State.GATHERING
				_gather_timer = _cycle_time()
				_wake_process()
			else:
				# ЗАСТРЯЛ, НЕ ДОЙДЯ. Раньше здесь не было НИЧЕГО: рабочий с
				# назначенной жилой стоял столбом до конца партии — и в счётчик
				# бездельников не попадал, потому что цель у него формально есть.
				# Ровно это и выглядит как «встал в куче камней и не работает».
				# Подходим заново, но не чаще раза в секунду, чтобы не сыпать
				# приказами каждый кадр.
				#
				# ── НО НЕ БЕСКОНЕЧНО, И ЭТО ВТОРАЯ ПОЛОВИНА ЛЕЧЕНИЯ ─────────────
				# Повтор был ВЕЧНЫМ. Если до жилы не дойти в принципе — ствол за
				# другими стволами, место занято, дорога перекрыта — рабочий раз в
				# секунду получал приказ, делал шаг, упирался, возвращался в IDLE и
				# получал его снова. Это и есть «битый Idle с тиком»: работы нет,
				# в счётчик простаивающих он не попадает (цель-то назначена), и
				# дёргается так до конца партии.
				#
				# Теперь попытки считаются. Исчерпал — жила признаётся недоступной,
				# ИСКЛЮЧАЕТСЯ из поиска и ищется замена в РАСШИРЕННОМ радиусе
				# (заказ владельца: «ищет доступное дерево в чуть большем радиусе»).
				# Не нашлось и там — рабочий честно встаёт бездельником, попадает в
				# счётчик и ждёт приказа, а не топчется
				_approach_retry -= delta
				if _approach_retry <= 0.0:
					_approach_retry = 1.0
					_approach_fails += 1
					if _approach_fails >= APPROACH_GIVE_UP:
						var t: int = _gather_res_type
						_blocked_target = gather_target
						_free_slot()
						gather_target = null
						_approach_fails = 0
						_auto_find_resource(t)
					else:
						command_gather(gather_target)

# ── СКОРОСТЬ ДОБЫЧИ ПО ТИПУ РЕСУРСА ──────────────────────────────────────────
## ТЕМП ПО РЕСУРСАМ ПЕРЕЕХАЛ В КОНФИГ (ТЗ 23.09.2026):
## unit_stats_config.GATHER_TIME_MULT. Здесь стояла одна константа на дерево
## (0.85), а камень с золотом делили общий цикл — раздельных веток кузницы
## на таком не построить: они обязаны крутить ТРИ разных числа, и лежать эти
## числа обязаны там же, где вся прочая добыча, то есть у владельца в конфиге.
## Прежнее имя оставлено ссылкой на конфиг: его читают стенды
const WOOD_SPEEDUP := 0.80

## НИЖЕ ЭТОГО ЦИКЛ НЕ ОПУСКАЕТСЯ НИКАКИМИ УЛУЧШЕНИЯМИ. Цикл — это ещё и время
## между взмахами инструмента: на десятых долях секунды рабочий перестаёт рубить
## и начинает дрожать, а сама добыча превращается в струю ресурса. Потолок
## прокачки лучше упереть здесь, в одном месте, чем ловить его балансом цен
const MIN_CYCLE_TIME := 1.10

## Длительность одного цикла добычи с учётом типа ресурса и веток кузницы.
##
## bonus_gather — СЕКУНДЫ ДОЛОЙ (см. unit_stats_config.BONUS_KEYS): в конфиге он
## записан положительным, как и все прочие бонусы, а вычитается здесь. Множитель
## леса применяется ДО вычитания — иначе одна и та же ветка давала бы на дереве
## меньше секунд, чем на камне, хотя в описании узла написано одно число
## ДВА БОНУСА КУЗНИЦЫ ПРИМЕНЯЮТСЯ В РАЗНЫХ ЕДИНИЦАХ, И ПОРЯДОК ЗДЕСЬ ВАЖЕН.
## Общий bonus_gather снимает СЕКУНДЫ (так он и записан в конфиге), раздельная
## ветка ресурса — ДОЛЮ. Доля берётся от цикла ЭТОГО ресурса, то есть ПОСЛЕ
## множителя, но ДО вычитания секунд: примени её последней — и «−25 % на
## золоте» значило бы разное у того, кто изучил общую ветку, и у того, кто нет,
## хотя в подписи узла у обоих написано одно число
func _cycle_time() -> float:
	var res: int = _work_res_type()
	var t: float = gather_time * _UCfgW.gather_time_mult(res)
	var pct_key: Variant = _UCfgW.GATHER_BONUS_KEY.get(res)
	if pct_key != null:
		var pct: float = GameManager.unit_bonus(faction, stat_id, String(pct_key))
		if pct > 0.0:
			t *= 1.0 - minf(pct, _UCfgW.GATHER_PCT_CAP)
	t -= GameManager.unit_bonus(faction, stat_id, "bonus_gather") + vet_gather
	# Улучшение склада (ТЗ 02.11.2026): +доля ТЕМПА, то есть цикл делится
	var eco_k: String = _UCfgW.eco_speed_key(res)
	if not eco_k.is_empty() and not _PerfW.eco_carry:
		var eb: float = GameManager.eco_bonus(faction, eco_k)
		if eb > 0.0:
			t /= 1.0 + eb
	# ── АГРЕССИВНЫЙ СБОР КРАСНОГО (ТЗ 14.10.2026, п. 2) ─────────────────────
	# Рабочие ИИ собирают быстрее — множитель к циклу, а не вторая таблица
	# темпов: ветки кузницы и ветеранство действуют поверх него как у всех
	if Constants.is_ai_side(faction):
		t *= _SpawnW.AI_GATHER_CYCLE_MULT
	return maxf(t, MIN_CYCLE_TIME)

## ── ЛЕСОРУБ СТЕНЫ ИДЁТ НАПРЯМИК (ТЗ 24.09.2026, п. 13) ─────────────────────
## Дерево леса-стены лежит в заблокированной ячейке сетки обхода, и A* честно
## отвечал «дороги нет» — рабочий вставал у кромки («тупик» _nav_dead_end).
## Рабочего лес не держит (признак FWorking в ядре), значит и сетка ему здесь
## не нужна: к дереву стены и из самой полосы — по прямой
func _nav_dir(mp: Vector3, tp: Vector3, delta: float, straight: Vector3) -> Vector3:
	if _skip_nav_detour():
		_nav_dead_end = false
		return straight
	return super._nav_dir(mp, tp, delta, straight)

func _skip_nav_detour() -> bool:
	if _gather_res_type != Constants.RESOURCE_WOOD or gather_target == null \
			or not is_instance_valid(gather_target):
		return false
	if int(gather_target.forest_kind) == ResourceNode.FOREST_WALL:
		return true
	var p: Vector3 = position if _local_xform else global_position
	return GameManager.army.forest_at(p.x, p.z)

## ── РАСЧЁТНЫЙ ДОХОД РАБОЧЕГО, ЕД./С (ТЗ 24.09.2026, п. 5) ─────────────────
## Приток на верхней плашке считается СТАТИЧЕСКИ — «рабочих на ресурсе × доход
## одного», а не по факту сдачи за окно: сдача идёт ходками, и цифра по факту
## прыгала в миг добегания рабочего до ратуши. Доход одного — груз, делённый на
## полный рейс: цикл добычи (с кузницей и ресурсом) плюс ходка туда-обратно
## между жилой и ближайшим складом. Ходка меряется от ЖИЛЫ, а не от рабочего:
## иначе число гуляло бы вместе с ним. Жилы нет (рабочий между целями) —
## номинальное плечо INCOME_NOMINAL_ARM. Мясо — цель фермы
## (MEAT_PER_SEC_TARGET): рейс фермера расписан там же
const INCOME_NOMINAL_ARM := 12.0
func nominal_income_per_sec() -> float:
	var res: int = assigned_resource_type()
	if res < 0:
		return 0.0
	if res == Constants.RESOURCE_FOOD:
		return farmer_meat_per_sec(faction) if (_sheep_phase != SheepPhase.NONE or farm_pen() != null) else 0.0
	var arm: float = INCOME_NOMINAL_ARM
	if gather_target != null and is_instance_valid(gather_target):
		var gp: Vector3 = gather_target.global_position
		var dep: Node3D = GameManager.get_nearest_dropoff(faction, gp)
		if dep != null:
			var dv: Vector3 = dep.global_position - gp
			dv.y = 0.0
			arm = maxf(dv.length() - _dest_edge(dep, dv), 2.0)
	var wk: float = 1.0 + GameManager.unit_bonus(faction, stat_id, "bonus_walk_pct")
	var wkl: float = wk + GameManager.unit_bonus(faction, stat_id, "bonus_walk_loaded_pct")
	var trip: float = arm / maxf(walk_speed_empty * wk, 0.5) + arm / maxf(walk_speed_loaded * wkl, 0.5)
	# Приток — то, что приходит на СКЛАД: груз (база × кузница) × склад
	return carry_capacity() * eco_deposit_mult(faction, res) / maxf(_cycle_time() + trip, 0.5)

## РАСЧЁТНОЕ МЯСО С ОДНОГО ФЕРМЕРА в секунду с учётом кузницы (ТЗ 12.10.2026):
## ветка «Мясо» (bonus_gather_food) срезает время разделки долей — темп растёт
## как 1 / (1 − доля). Читают панель загона и приток еды на плашке
static func farmer_meat_per_sec(f: int) -> float:
	var pct: float = GameManager.unit_bonus(f, "worker", "bonus_gather_food")
	return _UCfgW.MEAT_PER_SEC_TARGET / maxf(1.0 - clampf(pct, 0.0, _UCfgW.GATHER_PCT_CAP), 0.1) \
		* meat_yield_mult(f)

## ВЫХОД МЯСА С ТУШИ (ТЗ 28.10.2026, блок 2; ручка perf_config.meat_yield_bonus):
## ветка «Разделка туши / Коптильня / Солонина» (bonus_meat_pct) растит КУСОК за
## ходку, а не темп ножа — с той же овцы (Sheep.MEAT_TRIPS кусков) уносят больше.
## Читают разделка (SheepPhase.BUTCHER), расчётный темп фермера и модель партии
static func meat_yield_mult(f: int) -> float:
	# Улучшение загона (ТЗ 02.11.2026): +доля куска, поверх кузницы. С ТЗ 05.11.2026
	# (ручка eco_deposit) — множителем при сдаче: итог = кузница × загон
	var eco: float = GameManager.eco_bonus(f, "meat")
	if _PerfW.eco_carry and _PerfW.eco_deposit:
		return meat_cut_mult(f) * (1.0 + eco)
	if not _PerfW.meat_yield_bonus:
		return 1.0 + eco
	return 1.0 + eco + maxf(GameManager.unit_bonus(f, "worker", "bonus_meat_pct"), 0.0)

## КУСОК В РУКАХ фермера (доля от MEAT_PER_TRIP): только кузница (bonus_meat_pct).
## При выключенной eco_deposit — прежний кусок с загоном внутри (meat_yield_mult)
static func meat_cut_mult(f: int) -> float:
	if not (_PerfW.eco_carry and _PerfW.eco_deposit):
		return meat_yield_mult(f)
	if not _PerfW.meat_yield_bonus:
		return 1.0
	return 1.0 + maxf(GameManager.unit_bonus(f, "worker", "bonus_meat_pct"), 0.0)

## ── СКЛАД — МНОЖИТЕЛЬ ЭФФЕКТИВНОСТИ РАБОЧЕГО ПРИ СДАЧЕ (ТЗ 05.11.2026, п. 2) ──
## Склад не меняет добычу на жиле: рабочий добыл базовые 20 дерева (× кузница),
## а на склад сдаёт 20 × (1 + итог ступеней склада). Мясо — ветка загона «Мясо».
## Ручка perf_config.eco_deposit (при выключенной — 1.0: множитель сидит в грузе)
static func eco_deposit_mult(f: int, res: int) -> float:
	if not (_PerfW.eco_carry and _PerfW.eco_deposit):
		return 1.0
	var k: String = _UCfgW.eco_res_key(res)
	if k.is_empty():
		return 1.0
	return 1.0 + GameManager.eco_bonus(f, k)

## Сколько ресурса рабочий уносит за одну ходку. База из конфига плюс ветка
## вместимости в кузнице (bonus_carry)
func carry_capacity() -> float:
	# Груз — ДОЛЕЙ от базового (ТЗ 24.09.2026, п. 11: «всё в процентах»);
	# прежний штучный bonus_carry оставлен сложением для старых сохранений
	var cap: float = gather_amount \
		* (1.0 + GameManager.unit_bonus(faction, stat_id, "bonus_carry_pct")) \
		+ GameManager.unit_bonus(faction, stat_id, "bonus_carry")
	# Рабочие красного носят больше (ТЗ 14.10.2026, п. 2; см. _cycle_time)
	if Constants.is_ai_side(faction):
		cap *= _SpawnW.AI_GATHER_CARRY_MULT
	# Улучшение склада — +доля ГРУЗА (ТЗ 04.11.2026, ручка eco_carry). С ТЗ 05.11.2026
	# (ручка eco_deposit) груз — только база × кузница, склад множит СДАННОЕ
	# (eco_deposit_mult); здесь множитель остаётся лишь при выключенной ручке
	if _PerfW.eco_carry and not _PerfW.eco_deposit:
		var eco_k: String = _UCfgW.eco_speed_key(_work_res_type())
		if not eco_k.is_empty():
			cap *= 1.0 + GameManager.eco_bonus(faction, eco_k)
	return maxf(1.0, cap)

## Время одного удара ножом при разделке: ветка «Мясо» — доля долой
## (bonus_gather_food, потолок тот же GATHER_PCT_CAP)
func _sheep_cut_sec() -> float:
	var pct: float = GameManager.unit_bonus(faction, stat_id, "bonus_gather_food")
	return SHEEP_CUT_SEC * (1.0 - clampf(pct, 0.0, _UCfgW.GATHER_PCT_CAP))

## Насколько близко к своей точке на кольце нужно подойти, чтобы считать, что
## рабочий на месте. Заметно шире базовых 30 см: в бригаде соседи всё время
## подталкивают друг друга, и слишком узкий круг просто не достигается
## Сколько тактов детектора зацикливания подряд без продвижения означает,
## что пора менять САМУ ТОЧКУ, а не способ до неё дойти (см. tick_physics).
## Четыре такта по STUCK_CHECK_SEC = две секунды: выключение стволов длится
## полторы, то есть первая ступень уже отработала и не помогла
const STUCK_REPATH_TICKS := 4
const SLOT_ARRIVE := 0.6

## Насколько точно рабочий доводит себя до слота, уже работая (см. _process_gather).
## Меньше SLOT_ARRIVE: приход засчитывается щедро, а стоять он всё равно будет
## там, где инструмент достаёт до текстуры
const SLOT_SETTLE := 0.12
## Скорость этого доборного шага, м/с. Заведомо медленнее ходьбы: движение
## не читается как «рабочий куда-то пошёл»
const SETTLE_SPEED := 0.8

## Слот у жилы выдан и move_target — это он. Иначе добирать не к чему
var _gather_slot_valid: bool = false

## Рабочий стоит на своём месте у жилы (move_target — это и есть слот кольца,
## его выдал ResourceNode.claim_slot)
func _at_gather_slot() -> bool:
	var dx: float = global_position.x - move_target.x
	var dz: float = global_position.z - move_target.z
	return dx * dx + dz * dz < SLOT_ARRIVE * SLOT_ARRIVE

## Дотягивается ли инструмент до назначенной жилы прямо сейчас.
## Порог берётся У САМОЙ ЖИЛЫ (ResourceNode.work_reach) и потому согласован
## с разметкой кольца слотов: крупный самородок раздвигает и кольцо, и руку
## Вопрос задаётся САМОЙ ЦЕЛИ (ResourceNode.in_work_reach): у одиночного ресурса
## это по-прежнему расстояние до центра, у кучи руды — попадание в её зону.
## У кучи «центра» в осмысленном виде нет: она вытянута, и мерить до середины
## значило бы объявить рабочего на дальнем торце не дотянувшимся
func _in_work_reach() -> bool:
	if gather_target == null or not is_instance_valid(gather_target):
		return false
	if gather_target.in_work_reach(global_position):
		return true
	# На своём месте внешнего кольца (2-3 ряд у ствола) — тоже дотянулся: прежний
	# порог был выведен из первого кольца, и рабочий со второго стоял без дела
	return _PerfW.gather_slot_passable and _gather_slot_valid and _at_gather_slot() 		and gather_target.in_ring_reach(global_position)

## Обратный отсчёт до повторной попытки подойти к жиле
var _approach_retry: float = 0.0

## Сколько раз подряд рабочий пробует дойти до назначенной жилы, прежде чем
## признать её недоступной. Попытка идёт раз в секунду (см. _approach_retry),
## то есть четыре попытки — это четыре секунды: заметно дольше любой толчеи у
## камня и заметно короче «до конца партии»
const APPROACH_GIVE_UP := 4
var _approach_fails: int = 0

## Жила, до которой дойти не удалось. Исключается из ближайшего поиска замены —
## иначе поиск «ближайшего» немедленно вернул бы её же, и цикл пошёл бы заново.
## Ссылка живёт ровно один поиск и тут же гасится
var _blocked_target: ResourceNode = null

## Во сколько раз шире ищется замена, когда ближняя жила оказалась недоступна.
## Именно «чуть шире», а не «по всей карте»: бригада не должна молча уходить за
## полкарты — это ровно та болезнь, от которой авто-цикл и лечили (см. шапку
## _auto_find_resource)
const WIDE_SEARCH_SCALE := 2.5

## ТЕМП ВЗМАХА. Один полный оборот синуса = один удар: по нему заводятся И
## дрожь дерева, И звук топора, поэтому они синхронны по построению.
##
## Было 3.5 (≈0.56 удара в секунду), затем 4.55 (≈0.72). Сейчас 6.30 — это
## РОВНО ОДИН УДАР В СЕКУНДУ (TAU / 6.30 ≈ 1.0 с на полный взмах) и ещё +38% к
## плотности стука: заказ владельца — «звуков топора очень жиденько, хочу
## слышать больше».
##
## ПОЧЕМУ ПОДНИМАЕТСЯ ИМЕННО ТЕМП, А НЕ ЛИМИТЫ ЗВУКА. Ограничитель категории
## (AudioManager.SFX_LIMITS.chop) при пятерых рабочих не срабатывал вовсе:
## пятеро на 0.72 Гц дают ~3.6 удара в секунду, а окно gap = 0.07 пропускает
## четырнадцать. То есть звуков было мало не потому, что их резали, а потому,
## что их СТОЛЬКО И БЫЛО — рубили редко. Лимиты подняты следом (см. там же), но
## они лишь снимают потолок для большой бригады, а слышимую плотность у малой
## задаёт вот это число.
##
## ВЫШЕ ПОДНИМАТЬ НЕЛЬЗЯ: секунда на замах — это ещё замах, а на 8+ инструмент
## начинает дрожать вместо того, чтобы рубить.
##
## На СКОРОСТЬ ДОБЫЧИ это по-прежнему не влияет ВООБЩЕ — она считается таймером
## цикла (_cycle_time), а не числом взмахов. Владелец просил темп добычи не
## трогать, и он не тронут: меняется только «плотность» отдачи, то есть сколько
## раз за один и тот же цикл дёрнется дерево и звякнет топор
const CHOP_SWING_RATE := 6.30

## ТЕМП УДАРА КИРКОЙ — ОТДЕЛЬНЫЙ, И ОН НЕ МЕНЯЛСЯ (прежние 4.55).
## Раньше это была одна константа на весь инструмент, и ускорение топора
## автоматически ускорило бы и кирку — а заказ был именно про лес («больше
## звуков рубящего леса»). По делу они и не должны совпадать: удар киркой по
## камню тяжелее взмаха топором, и на секундном темпе рудник начинает звучать
## отбойным молотком. Молоток строителя идёт по этой же, спокойной ставке
const MINE_SWING_RATE := 4.55

## Темп замаха для того инструмента, который сейчас в руках
func _swing_rate() -> float:
	# Стройка проверяется ПЕРВОЙ: у строителя gather_target пуст, и
	# _work_res_type() отдал бы тип ГРУЗА (по умолчанию — дерево), то есть
	# молоток невольно поехал бы по ставке топора
	if state == State.BUILDING:
		return MINE_SWING_RATE
	return CHOP_SWING_RATE if _work_res_type() == Constants.RESOURCE_WOOD \
		else MINE_SWING_RATE

func _animate_chop(delta: float) -> void:
	var prev := _chop_time
	_chop_time += delta * _swing_rate()
	var swing := -30.0 + sin(_chop_time) * 40.0
	if _axe and _axe.visible:
		_axe.rotation_degrees.x = swing
	if _pickaxe and _pickaxe.visible:
		_pickaxe.rotation_degrees.x = swing
	# Момент касания топора: раз за оборот синуса дёргаем дерево (см. ResourceNode.shake)
	if floori(prev / TAU) != floori(_chop_time / TAU):
		if gather_target != null and is_instance_valid(gather_target):
			if gather_target.resource_type == Constants.RESOURCE_WOOD:
				gather_target.shake()
			# ЗВУК РАБОТЫ — РОВНО В МОМЕНТ КАСАНИЯ инструмента, а не по таймеру
			# добычи: иначе стук расходится с замахом. Слышно только вблизи —
			# 3D-звук плюс слушатель в точке фокуса камеры (см. AudioManager)
			_play_work_sound(gather_target.resource_type)
		elif state == State.BUILDING and _build_settled:
			# МОЛОТОК СТРОИТЕЛЯ (спринт 18): стройка и ремонт — «mine 5», в
			# момент касания, тем же оборотом замаха, что у кирки
			AudioManager.play_3d("build_hammer", global_position)

## Звук инструмента по типу ресурса
func _play_work_sound(res_type: int) -> void:
	var cat := ""
	match res_type:
		Constants.RESOURCE_WOOD:  cat = "chop"
		Constants.RESOURCE_GOLD:  cat = "mine_gold"
		Constants.RESOURCE_STONE: cat = "mine_stone"
		_: return
	AudioManager.play_3d(cat, global_position)

const GATHER_NUDGE_SEC := 0.2
var _pile_t: float = 0.0
static var pile_stops: int = 0
var _nudge_acc: float = 0.0

func _process_gather(delta: float) -> void:
	if gather_target == null or not is_instance_valid(gather_target) or gather_target.remaining <= 0.0:
		var search_type := _gather_res_type
		if gather_target != null and is_instance_valid(gather_target):
			search_type = gather_target.resource_type
		elif search_type < 0:
			search_type = carrying_type
		gather_target = null
		_auto_find_resource(search_type)
		return
	velocity      = Vector3.ZERO
	# ── ДОБОР И ВЫДАВЛИВАНИЕ — РАЗ В GATHER_NUDGE_SEC (worker_lite) ──────────
	# Оба шага крошечные (SETTLE_SPEED), а каждый был поштучным _move_blocked
	# (до 27 мкс) на КАЖДЫЙ тик стоящего с топором. Копим время и делаем один
	# шаг за накопленное — тот же путь за секунду, впятеро реже
	var nd: float = delta
	var nudge: bool = true
	if _PerfW.worker_lite:
		_nudge_acc += delta
		nudge = _nudge_acc >= GATHER_NUDGE_SEC
		if nudge:
			nd = _nudge_acc
			_nudge_acc = 0.0
	# ── ДОБОР ДО СВОЕЙ ТОЧКИ ПРЯМО ВО ВРЕМЯ РАБОТЫ ───────────────────────────
	# Порог прихода намеренно широкий (SLOT_ARRIVE = 0.6 м): узкий круг
	# рабочий в бригаде не достигает вовсе, его всё время подталкивают соседи.
	# Но «пришёл» и «стоит там, где надо» — разные вещи: засчитав приход на
	# полметра раньше, рабочий так и рубил в полуметре от ствола.
	#
	# Поэтому уже НА РАБОТЕ он тихо подбирается к своей точке. Скорость
	# крошечная, движение незаметно глазом, зато через секунду топор ложится
	# ровно на комель. Расталкиванию это не мешает: шаг меньше его поправки
	if nudge and _gather_slot_valid:
		var back := move_target - global_position
		back.y = 0.0
		var bd := back.length()
		if bd > SLOT_SETTLE:
			_move_blocked(back / bd * minf(SETTLE_SPEED * nd, bd - SLOT_SETTLE * 0.5))
	# ── ВНУТРЬ НАВАЛА РАБОЧИЙ НЕ ЗАХОДИТ ────────────────────────────────────
	# Приказ внутрь не выдаётся никогда: цель добычи у кучи — точка на ВНЕШНЕМ
	# периметре (MineCluster.claim_slot). Но затолкать рабочего внутрь могут и
	# чужие силы — расталкивание соседями, обход ствола, подошедшая бригада.
	# Тогда он тихо выдавливается наружу тем же незаметным шагом, что и доводка
	# до слота. Именно этот случай и выглядел как «залез в текстуру и дёргается»
	var push: Vector3 = gather_target.outward_push(global_position) if nudge else Vector3.ZERO
	if push != Vector3.ZERO:
		_move_blocked(push * (SETTLE_SPEED * 2.0 * nd))
	_gather_timer -= delta
	if _gather_timer <= 0.0:
		if carrying_amount == 0.0:
			var taken       := gather_target.extract(carry_capacity())
			carrying_amount  = taken
			carrying_type    = gather_target.resource_type
			# ── ДЕРЕВО СТАЛО ПНЁМ — СЛЕДУЮЩЕЕ БЕРЁТСЯ СРАЗУ, ОТ ПНЯ ───────────
			# (ТЗ 29.09.2026, блок 6). Иначе у ворот ветка «remaining > 0» не
			# сработает, и рабочий пойдёт искать дерево от склада
			if gather_target.remaining <= 0.0 and gather_target.cluster_id == 0:
				var here: Vector3 = gather_target.global_position
				var tw: Vector3 = _ai_wood_toward(here)
				var nxt: ResourceNode = GameManager.find_next_resource_nearby(
					here, gather_target.resource_type, 0, 1.0, null, tw)
				if nxt == null:
					nxt = GameManager.find_next_resource_nearby(
						here, gather_target.resource_type, 0, WIDE_SEARCH_SCALE, null, tw)
				if nxt != null and nxt != gather_target:
					_free_slot()
					gather_target      = nxt
					_gather_res_type   = nxt.resource_type
					_gather_cluster    = nxt.cluster_id
					_gather_origin     = nxt.global_position
					_gather_slot_valid = false
		var drop_off := GameManager.get_nearest_dropoff(faction, global_position)
		if drop_off:
			move_target = _dest_point(drop_off)
			_ret_drop = drop_off
			_ret_pt = move_target
			_ret_t = RET_REFRESH_SEC
			_ret_epoch = GameManager.dropoff_epoch
			state       = State.RETURNING
		else:
			_gather_timer = _cycle_time()

## ── ЛЁГКАЯ ХОДКА К СКЛАДУ (ТЗ 19.11.2026, аудит классов) ─────────────────────
## Зонд qa_class_audit cls=worker: гружёный рабочий стоил 57 мкс на тик против
## 18 у идущего — ближайший склад и ворота (deposit_point_from) искались КАЖДЫЙ
## тик (10 мкс), а шаг шёл поштучным _move_blocked (27 мкс) мимо пакетного шага
## ядра. Под ручкой worker_lite склад и точка сдачи держатся на ходку и
## освежаются раз в RET_REFRESH_SEC (снесли склад, построили ближе), шаг —
## заявкой в ядро (_commit_step): вода, стволы, чужой строй — там же
const RET_REFRESH_SEC := 1.0
var _ret_drop: Node3D = null
var _ret_pt: Vector3 = Vector3.INF
var _ret_t: float = 0.0
var _ret_epoch: int = -1     # эпоха реестра складов, под которую выбран _ret_drop
static var ret_lookups: int = 0

func _ret_target(delta: float) -> Node3D:
	if not _PerfW.worker_lite:
		var d0 := GameManager.get_nearest_dropoff(faction, global_position)
		if d0 != null:
			_ret_pt = _dest_point(d0)
		return d0
	_ret_t -= delta
	var raw = _ret_drop
	# ТЗ 30.11.2026, п. 1: перевыбор склада — ПО СОБЫТИЮ (построили/снесли
	# пункт сдачи — растёт GameManager.dropoff_epoch), а не опросом раз в секунду
	if _ret_epoch != GameManager.dropoff_epoch or raw == null or not is_instance_valid(raw) \
			or (raw is Building and (raw as Building).is_dead()):
		_ret_epoch = GameManager.dropoff_epoch
		_ret_t = RET_REFRESH_SEC
		ret_lookups += 1
		_ret_drop = GameManager.get_nearest_dropoff(faction, global_position)
		if _ret_drop != null:
			_ret_pt = _dest_point(_ret_drop)
	return _ret_drop

func _process_return(delta: float) -> void:
	var drop_off := _ret_target(delta)
	if drop_off == null:
		state = State.IDLE
		return
	# К ВОРОТАМ, А НЕ К ЦЕНТРУ (ТЗ 19.09.2026): центр — внутри фундамента
	var dir := _ret_pt - global_position
	dir.y   = 0
	if _at_dest(drop_off):
		velocity = Vector3.ZERO
		# gather_resource, а не add_resource: сдача груза — это ДОБЫЧА, и она
		# обязана попасть в счётчик, по которому HUD считает постоянный приток
		# Множитель склада — ПРИ СДАЧЕ (ТЗ 05.11.2026, п. 2): груз в руках — база ×
		# кузница, на склад приходит груз × (1 + ступени склада по ЭТОМУ ресурсу)
		ResourceManager.gather_resource(faction, carrying_type,
			carrying_amount * eco_deposit_mult(faction, carrying_type))
		carrying_amount = 0.0
		if gather_target and is_instance_valid(gather_target) and gather_target.remaining > 0.0:
			# ОБРАТНО — В СВОЙ СЛОТ НА КОЛЬЦЕ, А НЕ В ЦЕНТР ЖИЛЫ.
			# Здесь стояло gather_target.global_position, то есть приказ «влезь
			# внутрь спрайта камня». К жиле рабочий шёл правильно (command_gather
			# ведёт на кольцо, см. ResourceNode.claim_slot), а ПОСЛЕ КАЖДОЙ
			# РАЗГРУЗКИ возвращался ровно в её середину — и топтался там вместе
			# со всей бригадой. Именно этот цикл и выглядел как «рабочие залезли
			# в текстуру золота и дёргаются в одной точке»
			# ТЗ 22.11.2026, п. Б3 (worker_slot_near): место берётся заново —
			# ближайшее свободное к складу. Прежнее место, выбранное с другой
			# стороны кучи, вело рабочего прямиком сквозь камни: шаг упирался,
			# выход из непроходимого отбрасывал его на 0.7 м, и так по кругу
			# («трясутся в камнях», зонд qa_idle/Jit)
			move_target = gather_target.claim_slot(self, _PerfW.worker_slot_near)
			_gather_slot_valid = true
			state       = State.MOVING
		else:
			# Дерево срублено в пень, пока рабочий нёс груз. Не встаём столбняком:
			# сразу ищем ближайшее живое дерево того же типа и идём рубить его —
			# клик игрока для продолжения работы не нужен
			var next_type := _gather_res_type if _gather_res_type >= 0 else carrying_type
			gather_target = null
			_auto_find_resource(next_type)
	else:
		# Обход скал и на обратной дороге к складу (ТЗ 18.09.2026, п. 8)
		var ndir: Vector3 = _nav_dir(global_position, _ret_pt, delta, dir.normalized())
		_facing  = ndir
		velocity = ndir * move_speed
		# Тот же детектор, что и на пути к стройке: обратная дорога к складу
		# идёт мимо тех же деревьев (см. Unit._tick_stuck)
		_tick_stuck(delta, dir.length())
		# ВОДА ПРОВЕРЯЕТСЯ И НА ОБРАТНОМ ПУТИ. Здесь стояла прямая интеграция
		# без единой проверки: гружёный рабочий шёл к складу НАПРЯМУЮ ЧЕРЕЗ
		# ОЗЕРО, хотя к ресурсу шёл в обход. _move_blocked ведёт его по берегу
		# (под worker_lite — пакетный шаг ядра: та же вода, те же стволы)
		if _PerfW.worker_lite:
			_commit_step(velocity * delta)
		else:
			_move_blocked(velocity * delta)

## ── «ЕСТЬ ЛИ ДЕЛО» — ИЗ ФАКТА, А НЕ ИЗ ОСТАТКОВ ПОЛЕЙ (ТЗ 23.11.2026, п. 3) ──
## Плашка «рабочие без дела» (HUD._idle_workers) спрашивает только это. Прежнее
## условие (IDLE, без груза, без стройки) выбрасывало СТОЯЩЕГО С ГРУЗОМ: рабочий
## с грузом, которому игрок дал ход, доходит и стоит в IDLE до конца партии
## (груз сам не сдаётся — ходка к складу идёт только из добычи), а склад
## снесли — _process_return ставит IDLE с грузом в руках. Оба «при деле» по
## остатку поля, по факту стоят. Теперь дело — то, что автомат рабочего
## ПРОДОЛЖИТ сам: добыча на живой жиле, стройка живой площадки, ходка к
## существующему складу, путь (приказ или подход к цели), ферма/стадо/овца,
## бой. IDLE — без дела всегда, с грузом или без
const IDLE_STILL_MS := 3000
var _still_since_ms: int = -1
func has_job() -> bool:
	if is_dead() or not visible:
		return true                  # павший / укрытый в замке — не бездельник
	if state != State.MOVING:
		_still_since_ms = -1
	if _sheep_phase != SheepPhase.NONE or farm_pen() != null or _herding:
		return true
	match state:
		State.IDLE:
			return false
		State.GATHERING:
			return gather_target != null and is_instance_valid(gather_target) \
				and gather_target.is_gatherable()
		State.BUILDING:
			return build_target != null and is_instance_valid(build_target)
		State.RETURNING:
			return carrying_amount > 0.0 \
				and GameManager.get_nearest_dropoff(faction, global_position) != null
		State.MOVING:
			# Путь к жиле/стройке ведут свои повторы и отказ (APPROACH_GIVE_UP).
			# Голый ход по точке, который УПЁРСЯ (тупик приказа игрока стоит и
			# переспрашивает — _nav_dead_end) и не сдвинулся IDLE_STILL_MS, — стоит
			if (gather_target != null and is_instance_valid(gather_target)) 					or (build_target != null and is_instance_valid(build_target)):
				_still_since_ms = -1
				return true
			if moved_recently():
				_still_since_ms = -1
				return true
			var now: int = Unit.game_ms()
			if _still_since_ms < 0:
				_still_since_ms = now
			return now - _still_since_ms < IDLE_STILL_MS
	return true                      # ATTACKING — дерётся
