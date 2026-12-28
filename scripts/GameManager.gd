extends Node

var main: Node3D = null
var dropoffs: Dictionary = {}
# Пространственная сетка юнитов (см. SpatialGrid.gd); load() — чтобы не зависеть от кэша классов
var unit_grid = load("res://scripts/SpatialGrid.gd").new()
## Общий MultiMesh стрел (этап D3): картинка всех стрел одним вызовом отрисовки
var arrows_mm = load("res://scripts/ArrowRenderer.gd").new()
## ── КОСТЬ ГНОЛЛА — ВТОРОЙ ЭКЗЕМПЛЯР ТОГО ЖЕ СЛОЯ ──────────────────────────
## ArrowRenderer держит ОДНУ текстуру на весь свой MultiMesh (материал общий
## на бакет), поэтому кость нельзя подмешать в слой стрел ни модуляцией, ни
## подменой картинки: у первой же стрелы изменился бы вид. Второй экземпляр
## слоя стоит ровно один дополнительный вызов отрисовки на все кости в воздухе
## и достаёт из ядра тот же пакетный проход полёта (у него свой rb_create и
## свой core_id, а arrow_launch принимает его номером аргумента)
var bones_mm = load("res://scripts/ArrowRenderer.gd").new()
## Огненные стрелы — третий экземпляр слоя (ТЗ 07.12.2026, fire_arrow_fx):
## своя лента «стрела + пламя», полёт — тот же пакетный проход ядра.
## pj_fire взводит стрелок на время своего выстрела (RoofGarrison)
var fire_mm = load("res://scripts/ArrowRenderer.gd").new()
var pj_fire: bool = false
var fire_arrows_fired: int = 0     # стендам
# Реестр отрисовки дальних юнитов общим MultiMesh (см. FarUnitRenderer.gd)
var far_units = load("res://scripts/FarUnitRenderer.gd").new()
# Кольца и тени выделения — тоже общим MultiMesh (см. SelectionDecalRenderer.gd)
var sel_decals = load("res://scripts/SelectionDecalRenderer.gd").new()
## Деревья и кусты — тоже общим MultiMesh (см. VegetationRenderer.gd).
## Замер qa_veg: до этого одна декорация стоила 1762 вызова отрисовки и
## упирала пустую карту в 75 кадров в секунду
var veg = load("res://scripts/VegetationRenderer.gd").new()
## Полоски здоровья — тоже общим MultiMesh (см. HpBarRenderer.gd). Замер: узлами
## на бойца тумблер Alt стоил +2.8 мс и +720 вызовов отрисовки на 600 бойцах
var hp_bars = load("res://scripts/HpBarRenderer.gd").new()
## Всплывающие маркеры над отрядами и наградой пня (ТЗ 03.11.2026, третье
## письмо): пул узлов под корнем мира, заводится при первом обращении
var _float_markers: Node = null
const _GSfm := preload("res://scripts/game_settings.gd")
## Значок состояния над отрядом игрока (5 — ярость/рывок, 6 — разгон конницы;
## FloatMarkers.KIND_RAGE / KIND_CHARGE). Зовут бойцы на срыве
func squad_marker_event(sid: int, fac: int, kind: int) -> void:
	if sid <= 0 or fac != Constants.FACTION_PLAYER or not _GSfm.float_markers():
		return
	var fm = float_markers()
	if fm != null:
		fm.squad_event(sid, kind)
func float_markers() -> Node:
	if _float_markers != null and is_instance_valid(_float_markers) \
			and _float_markers.is_inside_tree():
		return _float_markers
	if main == null or not is_instance_valid(main):
		return null
	var root: Node3D = main.world_root()
	if root == null:
		return null
	_float_markers = load("res://scripts/fx/FloatMarkers.gd").new()
	root.add_child(_float_markers)
	return _float_markers
## Пыль, огонь на постройках и брызги (ТЗ 03.11.2026, scripts/fx/GroundFX.gd):
## по MultiMesh на лист, заводится в start_game
var _ground_fx: Node = null
func ground_fx() -> Node:
	if _ground_fx != null and is_instance_valid(_ground_fx) and _ground_fx.is_inside_tree():
		return _ground_fx
	if main == null or not is_instance_valid(main):
		return null
	var root: Node3D = main.world_root()
	if root == null:
		return null
	_ground_fx = load("res://scripts/fx/GroundFX.gd").new()
	root.add_child(_ground_fx)
	return _ground_fx
## Индикаторы состояний над отрядами (ТЗ 05.11.2026, второе письмо, п. 4,
## scripts/fx/StateMarkers.gd): жёлтый «!» и красный «?», пул под корнем мира,
## заводится в start_game. Признаки пишут squad_note_alert / squad_note_stuck
var _state_markers: Node = null
func state_markers() -> Node:
	if _state_markers != null and is_instance_valid(_state_markers) and _state_markers.is_inside_tree():
		return _state_markers
	if main == null or not is_instance_valid(main):
		return null
	var root: Node3D = main.world_root()
	if root == null:
		return null
	_state_markers = load("res://scripts/fx/StateMarkers.gd").new()
	root.add_child(_state_markers)
	return _state_markers

## «!» — отряд разгромлен и отходит (после паники, отход легенды). Событие,
## одна запись времени; решает и снимает StateMarkers
func squad_note_alert(sid: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw != null:
		(raw as Dictionary)["alert_ms"] = Unit.game_ms()

## «?» — отряд или одиночка «не знает, куда идти» (вызволение, тупик
## навигации). Событие; у одиночки без отряда — запись в самом модуле
func squad_note_stuck(sid: int, who: Node3D = null) -> void:
	if sid > 0:
		var raw: Variant = squads.get(sid)
		if raw != null:
			(raw as Dictionary)["stuck_ms"] = Unit.game_ms()
		return
	if who != null and _GSm.state_markers():
		var sm: Node = state_markers()
		if sm != null:
			sm.lone_stuck(who)
## Тела павших — тоже общим MultiMesh (см. CorpseRenderer.gd). Труп не юнит:
## ни строки в ядре армии, ни состояния, ни физического тика — он заводится
## уже ПОСЛЕ того, как боец снял с себя всё это в _die()
var corpses = load("res://scripts/CorpseRenderer.gd").new()
## ── ЧТО ОТРЯДУ ПРИКАЗАНО ПРЯМО СЕЙЧАС ──────────────────────────────────────
## sid -> {"kind": ORDER_MOVE | ORDER_ATTACK, "pos": Vector3, "target": Node}.
## Заводится в SelectionManager при ПКМ и живёт до исполнения. Нужен ровно для
## одного: показать игроку, кому и куда он уже приказал, — и показать это СНОВА,
## когда он вернётся к этому отряду через полминуты (см. _refresh_order_marks).
##
## Сама логика боя этот словарь не читает: приказ живёт в бойцах, здесь только
## его отражение для глаз. Иначе получилось бы второе, конкурирующее хранилище
## приказов — а одно уже есть
var squad_orders: Dictionary = {}
const ORDER_MOVE := 0
const ORDER_ATTACK := 1
## ЯДРО АРМИИ В МАССИВАХ (см. scripts/army/ArmySoA.gd). Строку заводит сам боец
## в _ready и отдаёт в _exit_tree; пишет в неё он же, сквозь, из тех мест, где
## и так менял эти величины. Читают — только ПАКЕТНЫЕ обходы: коридоры отрядов
## и сканы соседей в пространственной сетке
var army = load("res://scripts/army/ArmySoA.gd").new()
## Туман войны (см. FogOfWar.gd). Ставит и настраивает Main; до этого — null,
## и все запросы отвечают «видно», чтобы стенды без карты работали как раньше
var fog: Node3D = null

## Просматривается ли точка своими прямо сейчас.
## ГОРЯЧИЙ ПУТЬ: спрашивают только ЧУЖИЕ юниты (свои видны всегда), то есть
## вызов идёт не за каждого бойца армии, а лишь за вражеских — и только на
## визуальном тике, который к тому же поделён на шарды
func fog_lit_at(x: float, z: float) -> bool:
	if fog == null:
		return true
	return (fog as FogOfWar).is_lit(x, z)

## Показать/убрать метки выделения под бойцом (см. Unit.set_selected)
func set_unit_selected_decal(unit: Unit, shown: bool) -> void:
	if shown:
		if main == null:
			return
		sel_decals.register(unit, main.world_root())
	else:
		sel_decals.unregister(unit)

## ── БОЕЦ УШЁЛ С КАРТЫ ЖИВЫМ (ГАРНИЗОН) ──────────────────────────────────────
## СМЕРТЬ снимает с бойца все надстроенные слои разом (см. Unit._unhook), а уход
## В ЗАМОК — нет: боец жив, узел на месте, из отряда не выбыл, и всё, что
## рисуется НАД ним, продолжало числиться как ни в чём не бывало.
##
## Больнее всего это било по кольцу выделения. Кольцо ездит по НАРИСОВАННОЙ
## точке (см. SelectionDecalRenderer.update_all), а нарисованная точка ЗАМЕРЗАЕТ
## в тот самый кадр, когда бойцу гасят визуальный тик, — то есть у ворот. Игрок
## отправляет побитый отряд в замок, бойцы исчезают, а на их месте остаётся
## кучка жёлтых колец в чистом поле — ровно то, что на скриншоте владельца.
## Замер (зонд qa_keep, шесть копейщиков): внутри 6 из 6, колец на карте 6,
## нарисованная точка (−90, 99) при замке в (−90, 90) — девять метров пустой
## травы.
##
## Снимаем БЕЗУСЛОВНО, а не по флагу выделения: снятие идемпотентно, а флаг —
## всего лишь второе описание того же факта, и разойтись они уже могут (та же
## оговорка, что в Unit._unhook)
func forget_on_map(unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	# ИЗ ВЫДЕЛЕНИЯ — ПЕРВЫМ ДЕЛОМ. Иначе панель показывает отряд, которого на
	# карте нет, а следующий приказ игрока уходит бойцу, сидящему в замке
	var sm = main.get("selection_manager") if main != null else null
	if sm != null and is_instance_valid(sm) and sm.has_method("forget_unit"):
		sm.forget_unit(unit)
	unit.set_selected(false)
	sel_decals.unregister(unit)
	sel_decals.drop_hover(unit)
	# Полоска здоровья своего гейта на гарнизон УЖЕ имеет (см. Unit._update_hp_bar),
	# но сама она к нему не сходит: боец снят с тика. Дёргаем явно
	unit.refresh_hp_bar()

## Поставить юнита в общую отрисовку (см. Unit._sync_far_render).
## Тон и признак движения больше не нужны: бакет определяется ЛЕНТОЙ кадров,
## а она уже несёт и цвет стороны (у сторон разные файлы), и текущую анимацию
## Возвращает слот в общей отрисовке: боец держит на него прямую ссылку и
## двигает себя сам, без поиска по словарю (см. FarUnitRenderer.Slot.move_to)
func register_far(unit: Unit, mirror: bool):
	if main == null:
		return null
	return far_units.register(unit, main.world_root(), mirror)

func unregister_far(unit: Unit) -> void:
	far_units.unregister(unit)
	_sleepers.erase(unit)

func update_far_transform(unit: Unit, pos: Vector3, mirror: bool) -> void:
	far_units.update_transform(unit, pos, mirror)

# ─────────────────────────────────────────────────────────────────────────────
# ПОДАЧА БУФЕРОВ MultiMesh — ОДИН РАЗ ЗА КАДР, ПОСЛЕ ВСЕХ ЮНИТОВ
#
# Бойцы в своём _process пишут в теневые буферы бакетов (обычная запись в
# массив), а сюда стекается единственный set_buffer на каждый ИЗМЕНИВШИЙСЯ
# бакет. Было по два обращения в RenderingServer на модель в кадр — на 810
# копейщиках это полторы тысячи вызовов, и именно они, а не счёт в GDScript,
# держали кадр (замер: выключение одного лишь Unit._process поднимало кадры
# с 33 до 216 при неизменных 4 мс расчёта).
#
# process_priority — обязателен. Автозагрузка стоит в дереве ПЕРВОЙ, и её
# _process по умолчанию идёт ПЕРЕД юнитами: буфер уезжал бы в сервер до того,
# как бойцы в него написали, то есть картинка отставала бы ровно на кадр
## ── СТЕНДЫ НЕ ЗАПУСКАЮТСЯ, ПОКА ИДЁТ ПАРТИЯ ВЛАДЕЛЬЦА (24.11.2026, ручка
## qa_wait_owner_game) ───────────────────────────────────────────────────────
## Партия .exe 23.11 с Жёлтыми: с 23:36 кадр вырос ×3 при неизменной армии
## (физика, отрисовка, GPU и туман — все разом), а в эти минуты другая сессия
## гоняла 2-3 шлюза стендов Godot параллельно (по 16 потоков ядра каждый). При
## равной нагрузке кадр был вдвое тяжелее, чем в партии 22.11 (тогда стендов не
## было). Понижение приоритета стендов (класс Idle) замерено и НЕ помогает
## (save_4 под нагрузкой: 57 мс и с обычным, и с низким приоритетом) — мешает
## не дележ процессорного времени, а память, кэш, частота и GPU. Поэтому любая
## сцена res://qa_* (стенд, зонд, снимок) ЖДЁТ, пока открыт экспорт игры
## (имя .exe — из export_presets.cfg, плюс `-- qa_wait_for=<имя.exe>`).
## `-- nowait=1` — не ждать
static var qa_waited_sec: float = 0.0

func _qa_wait_owner_game() -> void:
	if not _Opt.qa_wait_owner_game or OS.get_name() != "Windows":
		return
	var is_qa := false
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://qa_"):
			is_qa = true
	if not is_qa:
		return
	var names: Array = []
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s == "nowait=1":
			return
		if s.begins_with("qa_wait_for="):
			names.append(s.substr(12))
	var cfg := ConfigFile.new()
	if cfg.load("res://export_presets.cfg") == OK:
		for sec in cfg.get_sections():
			if cfg.has_section_key(sec, "export_path"):
				var ep: String = String(cfg.get_value(sec, "export_path", "")).get_file()
				if ep.ends_with(".exe") and not names.has(ep):
					names.append(ep)
	if names.is_empty():
		return
	var t0: float = Time.get_unix_time_from_system()   # стена: ждём чужой процесс, не срок механики
	var told := false
	while true:
		var running: String = ""
		for nm in names:
			var out: Array = []
			OS.execute("tasklist", ["/FI", "IMAGENAME eq %s" % nm, "/NH"], out)
			if out.size() > 0 and String(out[0]).to_lower().contains(String(nm).to_lower()):
				running = nm
				break
		if running == "":
			break
		if not told:
			told = true
			print("[стенд] запущена игра владельца «%s» — стенд ждёт её закрытия (qa_wait_owner_game; не ждать: -- nowait=1)" % running)
		OS.delay_msec(5000)
	qa_waited_sec = Time.get_unix_time_from_system() - t0
	if told:
		print("[стенд] игра закрыта, ждали %.0f с — стенд стартует" % qa_waited_sec)

## ── СЕТЬ (ТЗ 05.12.2026, perf_config.net_play) ─────────────────────────────
## net_puppet — этот процесс сетевой клиент: симуляции нет, мир — снимки хоста.
## net_applying — урон/смерть приходят от сети (иначе на клиенте урон гаснет)
static var net_puppet: bool = false
static var net_applying: bool = false
## Хост с клиентами снимает выстрелы и удары для их картинки (perf_config.net_fx;
## ставит NetSession.host) — в одиночной игре false, цена — одно чтение
static var net_tap: bool = false
var net: Node = null

## Сеть, этап 2: команда клиента (найм, кузница, сбор, закладка) уходит хосту.
## true — ушла (клиент сам её не исполняет); false — исполнять здесь
func net_cmd(op: String, args: Dictionary) -> bool:
	if not net_puppet or net_applying or not _Opt.net_cmds:
		return false
	var ns: Node = get_tree().root.get_node_or_null("NetSession")
	if ns == null:
		return false
	ns.call("send_cmd", op, args)
	return true

## Хост: закладка постройки по команде клиента — те же проверки и цена, что у
## try_worker_build, и та же раскладка (_lay_build). Возвращает площадку/здание
func net_lay_build(f: int, build_id: String, pos: Vector3, team: Array, queue: bool, instant_req: bool,
		kind: String = "") -> Node:
	if main == null:
		return null
	if build_id != "tower" or not (kind in _TTechGM.KINDS) or not _Opt.tower_two_kinds:
		kind = ""
	var d: Dictionary = worker_buildings().get(build_id, {})
	var castle_btn: bool = instant_req and build_id in ["barracks", "smithy", "mine"]
	if d.is_empty() and not castle_btn:
		return null
	if not castle_btn and not build_unlocked(f, build_id):
		return null
	if build_id == "castle" and not castle_allowed(f):
		return null
	if build_id == "sheep_pen" and not sheep_pen_allowed(f):
		return null
	if build_id == "smithy":
		for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
			if b is Smithy:
				return null
	var cost: Dictionary = build_cost_for(f, build_id)
	if castle_btn and build_id != "barracks":
		cost = _UCfg.building_cost(build_id)
	if kind != "":
		cost = tower_kind_cost(f, kind)
	if not ResourceManager.spend(f, cost):
		return null
	var instant: bool = castle_btn or bool(_UCfg.building_cfg(build_id).get("instant_build", false))
	if build_id == "sheep_pen" and _Opt.pen_construct:
		instant = false
	var laid: Node = _lay_build(f, build_id, String(d.get("name", build_id)), float(d.get("time", 12.0)),
		d.get("size", _UCfg.building_size(build_id)), instant, pos, team, queue)
	if laid != null and kind != "":
		laid.set_meta("tower_kind", kind)
	return laid

## Постановка заказанной постройки в точку: готовое здание (instant) или
## площадка, на которую бежит вся артель. Одна на ввод игрока и сеть
func _lay_build(f: int, build_id: String, bname: String, btime: float, size: Vector3,
		instant: bool, pos: Vector3, team: Array, queue: bool) -> Node:
	if instant:
		var made: Building = _CSite.make_building(build_id)
		if made == null:
			return null
		made.faction = f
		if "stock_on_ready" in made:
			made.set("stock_on_ready", true)
		main.world_add(made)
		made.global_position = pos
		note_building_done(f)
		return made
	var site: Building = _CSite.new()
	site.faction     = f
	site.target_id   = build_id
	site.target_name = bname
	site.build_time  = btime
	site.build_size  = size
	main.world_add(site)
	site.global_position = pos
	for b in team:
		if is_instance_valid(b) and b.has_method("command_build"):
			b.command_build(site, queue)
	return site

## Передача ресурсов союзнику (ТЗ 05.12.2026): только стороне своей команды и
## не больше, чем есть. Возвращает переданное
func transfer_resources(from_f: int, to_f: int, res: int, amount: int) -> int:
	if from_f == to_f or amount <= 0 or not Constants.is_human_side(to_f):
		return 0
	if not Constants.allied(from_f, to_f):
		return 0
	var have: int = int(ResourceManager.get_amount(from_f, res))
	var n: int = mini(amount, have)
	if n <= 0:
		return 0
	ResourceManager.spend(from_f, {res: n})
	ResourceManager.add_resource(to_f, res, float(n))
	transfers_done += 1
	print("[СОЮЗ] сторона %d передала стороне %d: %d × ресурс %d" % [from_f, to_f, n, res])
	return n
var transfers_done: int = 0

## Сеть из командной строки (ТЗ 05.12.2026): `-- knob=net_play:1 net=host` или
## `net=join:127.0.0.1`; порт `net_port=N`; состав лобби `lobby=P1,A1,P2,A2`
## (вид слота P/A/E и команда 1–4) — для двух окон и стендов без меню
func _net_boot() -> void:
	var mode: String = ""
	var ip: String = "127.0.0.1"
	var port: int = _Opt.net_port
	for a in OS.get_cmdline_user_args():
		if a == "net=host":
			mode = "host"
		elif a.begins_with("net=join"):
			mode = "join"
			if a.contains(":"):
				ip = a.split(":", true, 1)[1]
		elif a.begins_with("net_port="):
			port = int(a.substr(9))
	if mode == "":
		return
	net = load("res://scripts/net/NetSession.gd").ensure(get_tree())
	if mode == "host":
		net.host(port)
		# Зонд хоста (оконный стенд qa_net/Window): у клиента зонд цепляется
		# после связи мира (NetSession._client_try_bind), у хоста — сразу
		for a in OS.get_cmdline_user_args():
			if a.begins_with("net_probe="):
				var sc: Script = load(a.substr(10))
				if sc != null:
					var pr: Node = sc.new()
					pr.set("net", net)
					net.add_child(pr)
	else:
		net.join(ip, port)

func _net_lobby_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("lobby="):
			var L = load("res://scripts/lobby/LobbySetup.gd")
			L.skip_load = true
			L.reset_defaults()
			var parts: PackedStringArray = a.substr(6).split(",")
			for i in mini(parts.size(), 4):
				var p: String = parts[i].strip_edges().to_upper()
				var k: int = L.KIND_EMPTY
				if p.begins_with("P"): k = L.KIND_PLAYER
				elif p.begins_with("A"): k = L.KIND_AI
				L.set_kind(i, k)
				if p.length() > 1 and k != L.KIND_EMPTY:
					L.set_team(i, int(p.substr(1)))
			print("[ЛОББИ] из командной строки: ", L.describe())

func _ready() -> void:
	process_priority = 1000
	# ── РУЧКИ perf_config ИЗ КОМАНДНОЙ СТРОКИ — ДЛЯ ЛЮБОГО СТЕНДА ──────────
	# `-- knob=имя:значение` читал только qa_bigstand; A/B «по ручке» на
	# остальных стендах сравнивал один и тот же код (qa_disengage, 17.09.2026).
	# Теперь ручки ставит автозагрузка при старте — до _ready любого стенда
	_apply_cmdline_knobs()
	_apply_render_scale(_Opt.render_scale_3d)
	_qa_wait_owner_game()
	if _Opt.net_play:
		# Состав лобби — сразу (хост может стартовать прямо в сцену партии, её
		# _ready читает лобби раньше отложенного вызова); сеть — отложенно
		_net_lobby_args()
		call_deferred("_net_boot")
	# Постоянные настройки из песочницы (кнопка «КОНФИГ»); стенды их не читают
	preload("res://scripts/GameTuning.gd").load_and_apply()
	# Сборщик .NET: gen2 только фоновыми (см. perf_config.gc_low_latency);
	# 3 = SustainedLowLatency, 1 = Interactive
	army.gc_set_latency(3 if _Opt.gc_low_latency else 1)
	# Слой костей гноллов: своя картинка и кувырок (см. ArrowRenderer.is_bone)
	bones_mm.is_bone = true
	fire_mm.is_fire = true
	# Номер состояния «мёртв» отдаётся ядру армии ОДИН раз: внутри сканов
	# соседей он сравнивается с каждым кандидатом, а обращение к константе
	# чужого скрипта в таком цикле стоит дороже самого сравнения
	army.dead_state = Unit.State.DEAD
	army.set_idle_state(Unit.State.IDLE)   # LookPass: покой ↔ ходьба (look_core)
	# Предохранитель качания ленты шага (ТЗ 12.11.2026) — те же числа, что Unit.JIT_*
	army.set_look_jitter(_Opt.walk_jitter_guard, Unit.JIT_WIN_MS, Unit.JIT_GROSS_M, Unit.JIT_NET_FRAC)

func _process(_delta: float) -> void:
	_BlackBox.beat(_delta)
	# Часы подсистемы (perf_config.sys_meter, qa_bigstand): одна проверка bool
	if not _Opt.sys_meter:
		_process_timed(_delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_process_timed(_delta)
	_Opt.sys_add("gm_process", Time.get_ticks_usec() - _sys_t0)

## Сколько визуальных тиков идущих пропущено чередованием (vis_march_stretch)
var vis_stretch_skips: int = 0
func _process_timed(_delta: float) -> void:
	# Часы исследования ранга рыцарей — те же секунды _process, что у кузницы;
	# при пустом реестре это одна проверка размера словаря
	keep_vet_tick(_delta)
	if not _shelter_q.is_empty():
		_shelter_drain()
	# ── ВИЗУАЛ АРМИИ — ОДНИМ ЦИКЛОМ, А НЕ ПЯТЬЮ ТЫСЯЧАМИ НОТИФИКАЦИЙ ─────────
	# Тот же приём и тот же реестр, что и у физического тика (см. ниже про
	# _live_units), и то же чередование по кадрам: при shards == 2 боец и
	# шагает через кадр, значит в промежуточном кадре его позиция ЗАВЕДОМО не
	# менялась — гонять ради неё LOD, походку, ракурс и слот отрисовки незачем.
	# Порядок сохранён: сначала бойцы пишут в теневые буферы, потом flush
	var _meter: bool = _Opt.vis_meter
	var _vm0: int
	if _meter: _vm0 = Time.get_ticks_usec()
	# Отрезки _process для сторожа тяжёлых кадров (ТЗ 19.11.2026, второе письмо)
	var _fwv: bool = _Opt.frame_watch and _Opt.sys_meter
	var _fv0: int = Time.get_ticks_usec() if _fwv else 0
	# ЧАСЫ АРМИИ — ОДНО ЧТЕНИЕ НА КАДР (см. Unit.now_ms). Их спрашивали шесть
	# горячих мест, и каждое — на бойца
	Unit.now_ms = Unit.game_ms()
	var live_n: int = _live_units.size()
	var shards: int = _Opt.shards_for(active_units())
	# ── СГЛАЖИВАНИЕ КАРТИНКИ МЕЖДУ ФИЗИЧЕСКИМИ ШАГАМИ ───────────────────────
	# Боец двигается не каждый кадр отрисовки, а раз в свой физический тик, и при
	# шардировании — раз в `shards` тиков. На тысяче бойцов шардов два, то есть
	# положение меняется ТРИДЦАТЬ раз в секунду шагами двойной длины, а рисуется
	# картинка вдвое-втрое чаще. Глазу это читается как дёрганье, и никакой
	# физики в нём нет — это чистая рассинхронизация частот.
	# Доля сближения считается ЗДЕСЬ, один раз на кадр: внутри бойца это была бы
	# пара делений на каждого. Постоянная времени — примерно один интервал его
	# обновления, тогда картинка догоняет ровно к следующему шагу и не отстаёт
	# ── ПОСТОЯННАЯ БЕРЁТСЯ ОТ ВИЗУАЛЬНОГО ТАКТА, А НЕ ОТ ФИЗИЧЕСКОГО ────────
	# Пока такты совпадали, разницы не было. Но визуальный проход вправе
	# дробиться чаще (vis_shards_extra), и тогда нарисованная точка обновляется
	# реже, чем считает эта формула, — сглаживание оказывается настроенным на
	# более частый шаг и не догоняет. Замер поймал это сразу: «рывок шага»
	# 1.64 → 1.80-2.32 при добавлении одного визуального шарда
	var vsh: int = _Opt.vis_shards_for(live_n)
	var upd: float = float(vsh) / 60.0
	vis_lerp_k = clampf(_delta / maxf(upd * VIS_SMOOTH_TAU, 0.0005), 0.0, 1.0)
	# Номер кадра — ОДИН вызов в движок на всю армию, а не по одному на бойца
	var frame: int = Engine.get_process_frames()
	# Такт пересчёта позы тоже считается ОДИН раз на всю армию и раздаётся
	# аргументом (см. perf_config.anim_every_for и шапку Unit.tick_visual)
	var anim_every: int = _Opt.anim_every_for(live_n)
	# Событийная поза (этап E3): расписание остаётся страховкой, в разы реже
	if _Opt.pose_events:
		anim_every *= maxi(_Opt.pose_safety_mult, 1)
	# Поворот камеры — событие на всю армию: оси снимаются раз в кадр
	_refresh_camera_axes()
	var cam_ep: int = _cam_epoch
	# ── ОБЩЕЕ НА АРМИЮ СНИМАЕТСЯ ЗДЕСЬ, ОДИН РАЗ (см. шапку Unit.tick_visual) ─
	# Точка обзора и четыре настройки одинаковы для всех и менялись бы не чаще
	# раза в кадр, а читались из КАЖДОГО бойца в КАЖДОМ кадре — семь обращений
	# к чужим объектам на бойца. Выключенный LOD выражаем бесконечным радиусом:
	# так у бойца исчезает и ветка, и чтение настройки
	var vx0: float = _view_x
	var vz0: float = _view_z
	var vr2: float = _view_r2 if _Opt.sprite_lod else INF
	var lerpk: float = vis_lerp_k if _Opt.visual_smoothing else 1.0
	var mm_all: bool = _Opt.mm_render_all
	var vprof: bool = _Opt.profile_physics
	# Туман спрашивается за ВСЮ армию один раз: при выключенном тумане у бойца
	# исчезают два обращения к чужим объектам на кадр
	var fog_on: bool = fog != null and (fog as FogOfWar).enabled
	# Визуальный проход вправе дробиться ЧАЩЕ физического (см.
	# perf_config.vis_shards_extra): шаг обязан быть верным, картинка — гладкой,
	# и это разные требования
	var vshards: int = vsh
	if vshards <= 1:
		for u in _live_units:
			if is_instance_valid(u) and u.draw_on:
				u.tick_visual(_delta, frame, anim_every, vx0, vz0, vr2,
					lerpk, mm_all, vprof, fog_on, cam_ep)
	elif _Opt.vis_quiet_rows:
		# ── СПИСОК ЯДРА: ТОЛЬКО ТЕ, КОМУ ЕСТЬ ЧТО ДЕЛАТЬ (этап 5) ─────────
		# Тихие (картинку ведёт ядро) и спящие по картинке в список не входят;
		# узел по строке — реестр _row_units, как у физтика. Шард — по номеру
		# строки, дельта — та же
		var d: float = _delta * float(vshards)
		var vrows: PackedInt32Array = army.vis_rows(vshards, frame % vshards)
		var vcap: int = _row_units.size()
		# Строка из списка ядра по построению НЕ тихая (VisRows отбирает без
		# FVisQuiet): зеркало поля обязано совпасть, иначе ворота тишины в
		# конце tick_visual закрыты навсегда (см. perf_config.vis_quiet_sync)
		var vsync: bool = _Opt.vis_quiet_sync
		var vstretch: bool = _Opt.vis_march_stretch
		var vtag: bool = _Opt.tag_meter
		var vturn: int = frame / vshards
		for vr in vrows:
			if vr >= vcap:
				continue
			var vu = _row_units[vr]
			if vu != null and is_instance_valid(vu) and vu.draw_on:
				if vsync:
					vu._vis_quiet = false
				# Идущий без срочного повода (поза и зеркало чисты, не бит, не летит) —
				# через раз, пачки чередуются по номеру строки (21.12.2026, vis_march_stretch)
				if vstretch and vu.state == Unit.State.MOVING and not vu._pose_dirty \
						and not vu._flip_dirty and vu._hit_flash <= 0.0 and vu._fling_left <= 0.0:
					if ((vturn + vr) & 1) == 1:
						vis_stretch_skips += 1
						continue
					vu.tick_visual(d * 2.0, frame, anim_every, vx0, vz0, vr2,
						lerpk, mm_all, vprof, fog_on, cam_ep)
					continue
				if vtag:
					var vt0: int = Time.get_ticks_usec()
					var vfc: int = vu.faction & 7
					vu.tick_visual(d, frame, anim_every, vx0, vz0, vr2,
						lerpk, mm_all, vprof, fog_on, cam_ep)
					_Opt.visf_us[vfc] += Time.get_ticks_usec() - vt0
					_Opt.visf_n[vfc] += 1
					continue
				vu.tick_visual(d, frame, anim_every, vx0, vz0, vr2,
					lerpk, mm_all, vprof, fog_on, cam_ep)
	else:
		var i: int = frame % vshards
		var d: float = _delta * float(vshards)
		while i < live_n:
			var u = _live_units[i]
			if is_instance_valid(u) and u.draw_on:
				u.tick_visual(d, frame, anim_every, vx0, vz0, vr2,
					lerpk, mm_all, vprof, fog_on, cam_ep)
			i += vshards
	# ── ДОВЕДЕНИЕ КАРТИНКИ — БЕЗ ШАРДИРОВАНИЯ ───────────────────────────────
	# Цикл выше идёт по одному шарду за кадр: при трёх шардах боец получает
	# новую позицию двадцать раз в секунду, а рисуется шестьдесят. Сглаживание
	# сидело ВНУТРИ этого цикла и потому срабатывало ровно в момент шага — то
	# есть не сглаживало ничего, только добавляло отставание. Теперь догон
	# делает отдельный проход КАЖДЫЙ кадр (см. Unit.tick_draw): он состоит из
	# чтения строки, одного умножения и записи трёх float в общий буфер.
	# При одном шарде проход не нужен — там tick_visual и так идёт каждый кадр
	if shards > 1 and _Opt.draw_catchup:
		# Доля сближения — ОДНА НА ВСЮ АРМИЮ и уже посчитана выше: читать её у
		# автозагрузки из каждого бойца значило бы три с половиной тысячи
		# обращений к чужому объекту в кадр (см. Unit.tick_draw)
		var ck: float = lerpk
		for u in _live_units:
			if is_instance_valid(u) and u.draw_on:
				u.tick_draw(ck)
	# Метки выделения и полоски здоровья — СРАЗУ ПОСЛЕ бойцов и ДО подачи в
	# рендер: они берут ту же нарисованную точку, которую только что посчитал
	# tick_visual, и обязаны совпасть с ней кадр в кадр
	# ── ХВОСТ КАДРА ЗАМЕРЯЕТСЯ ОТДЕЛЬНЫМИ ВЕТКАМИ ──────────────────────────
	# До этого весь хвост шёл мимо профиля: разбивка показывала только тик
	# бойцов, а «остальное» приходилось считать вычитанием из общего кадра.
	# Между тем подача буферов в рендер (far_units.flush → set_buffer на бакет)
	# растёт прямо с числом бойцов и в тик бойцов не входит вовсе
	var _t1: int
	if _fwv:
		var _fv1: int = Time.get_ticks_usec(); _Opt.fw_add("картинка:бойцы(поза,слот,первая сборка)", _fv1 - _fv0); _fv0 = _fv1
	# ── ПОКАДРОВЫЙ ДОГОН КАРТИНКИ — ОДИН C#-ПРОХОД (этап C.1) ───────────────
	# ПОСЛЕ тика бойцов (события поз/лент уже записаны) и ДО меток с подачей:
	# кольца и полоски берут ту же нарисованную точку. Догон идёт КАЖДЫЙ кадр
	# отрисовки, а не раз в визуальный такт, поэтому доля сближения считается
	# от интервала обновления ЛОГИЧЕСКОЙ точки (шарды физики): картинка
	# догоняет тело ровно к его следующему шагу — та же постоянная времени,
	# что и была, только шаг догона мельче и чаще
	if vprof: _t1 = Time.get_ticks_usec()
	var psh: int = _Opt.shards_for(live_n)
	var core_k: float = clampf(
		_delta / maxf(float(psh) / float(Engine.physics_ticks_per_second)
			* VIS_SMOOTH_TAU, 0.0005), 0.0, 1.0) \
		if _Opt.visual_smoothing else 1.0
	if _Opt.vis_core_path:
		# Надзор за тихими строками (этап 5) — тем же проходом: срок, туман
		# по маске ядра (только при fog_core — иначе маска ядра не ведётся),
		# LOD, ходьба, взгляд ведомого
		# Лента и зеркало привязанных к таблице строк решает ядро (look_core):
		# ось камеры — из кэша кадра, состояния — ядру сообщены при старте
		var look_on: bool = _Opt.look_core and _Opt.vis_core_path
		# Покачивание шага по факту (perf_config.bob_fact) — в ядро по смене ручки
		if _bob_fact_sent != int(_Opt.bob_fact):
			_bob_fact_sent = int(_Opt.bob_fact)
			army.set_bob_fact(_Opt.bob_fact)
		army.batch_visual(_delta, core_k, Unit.VIS_SNAP_SQ,
			Unit.BOB_AMPLITUDE * Unit.UNIT_SCALE, Unit.BOB_SPRINT_MULT,
			_Opt.anim_core, _Opt.decal_core,
			Unit.game_ms(), vx0, vz0, vr2,
			fog_on and _Opt.fog_core, Constants.FACTION_PLAYER, Unit.HIT_FLASH_SEC,
			Unit.WALK_ANIM_MIN_SPEED, Unit.MOVE_ANIM_MIN_SPEED, Unit.POSE_TURN_COS2,
			look_on, camera_right() if look_on else Vector3.ZERO, camera_axes_valid() if look_on else false)
		# Бакетам, которым ядро не нашло слот под переезд, — рост (instance_count
		# — ресурс сцены, его ставит GDScript); ядро доделает переезд следующим кадром
		if _fwv:
			var _fva: int = Time.get_ticks_usec(); _Opt.fw_add("картинка:ядро-догон", _fva - _fv0); _fv0 = _fva
		if look_on:
			far_units.apply_grow_requests()
		if _fwv:
			var _fvb: int = Time.get_ticks_usec(); _Opt.fw_add("картинка:рост бакетов", _fvb - _fv0); _fv0 = _fvb
	if vprof: _Opt.prof_add("vis_core", Time.get_ticks_usec() - _t1)
	# ── ПОЛЁТ СТРЕЛ — ОДИН ПРОХОД ЯДРА (хак физтика №1) ────────────────────
	# В кадре отрисовки, как и прежний Arrow._process: на паузе стрелы стоят
	if vprof: _t1 = Time.get_ticks_usec()
	if _Opt.arrow_core and army.arrow_flights() > 0:
		# ПРОХОД ЯДРА ОДИН НА ОБА СЛОЯ: полёты лежат в общем реестре ядра, а
		# слои различаются только тем, в чей буфер писать. Второй вызов
		# batch_arrows посчитал бы кадр полёта дважды. Промахи снарядов без
		# узла ядро втыкает в грунт само (высота — той же Height, что у шага)
		army.batch_arrows_relief(_delta, _ArrowScript.HIT_RADIUS, _relief_amp_now())
		# События legacy-узлов — ОДНИМ забором на оба слоя (dispatch_events);
		# заводить их незачем, пока ни один узел не летит
		if arrows_mm.legacy_flight_count() > 0 or bones_mm.legacy_flight_count() > 0:
			_ArrowRendererScript.dispatch_events(army.take_arrow_events(), [arrows_mm, bones_mm])
			# Страховка: полёт узла без события старше MAX_FLIGHT_SEC гасится
			_flight_sweep_t -= _delta
			if _flight_sweep_t <= 0.0:
				_flight_sweep_t = 1.0
				arrows_mm.sweep_flights(_ArrowScript.MAX_FLIGHT_SEC)
				bones_mm.sweep_flights(_ArrowScript.BONE_MAX_FLIGHT_SEC)
		# Снаряды ядра: попадания и посадки у зданий — пачкой (этап 3)
		if army.has_projectile_events():
			_dispatch_projectile_events()
	# Звук промахов — один на кадр в центре тяжести (ядро + разобранные здесь)
	_projectile_miss_sound()
	if vprof: _Opt.prof_add("arrow_core", Time.get_ticks_usec() - _t1)
	if _fwv:
		var _fv2: int = Time.get_ticks_usec(); _Opt.fw_add("картинка:стрелы,снаряды", _fv2 - _fv0); _fv0 = _fv2
	if vprof: _t1 = Time.get_ticks_usec()
	sel_decals.update_all()
	hp_bars.update_all()
	if vprof: _Opt.prof_add("draw_decals", Time.get_ticks_usec() - _t1)
	if vprof: _t1 = Time.get_ticks_usec()
	far_units.flush()
	sel_decals.flush()
	hp_bars.flush()
	if vprof: _Opt.prof_add("draw_flush", Time.get_ticks_usec() - _t1)
	# Растительность не ходит: flush сам ничего не делает, пока никто ничего не
	# сажал и не рубил (см. VegetationRenderer._dirty_any)
	veg.flush()
	# Тела павших: ход и подача рядом с остальной наземной отрисовкой. Пока
	# никто не растворяется, update() не делает ни одной операции, а flush()
	# молчит, пока в буфер никто не писал
	corpses.update(_delta)
	corpses.flush()
	# Торчащие стрелы — той же строкой и по той же причине, что тела: своего
	# покадрового тика у декорации нет (см. _sweep_stuck_arrows)
	if not _stuck_arrows.is_empty():
		_sweep_stuck_arrows(_delta)
	# Торчащие снаряды ядра: срок, растворение, потолок — один проход в C#
	army.stuck_tick(_delta)
	# Указатели отданных приказов: пересчитываются по выделению и гаснут сами,
	# когда отряд дошёл (см. _refresh_order_marks)
	if _fwv:
		var _fv3: int = Time.get_ticks_usec(); _Opt.fw_add("картинка:подача(кольца,буферы,тела)", _fv3 - _fv0); _fv0 = _fv3
	if vprof: _t1 = Time.get_ticks_usec()
	_refresh_order_marks(_delta)
	sel_decals.flush_orders()
	if vprof: _Opt.prof_add("draw_orders", Time.get_ticks_usec() - _t1)
	# Знамёна ветеранства едут за знаменосцами (см. _update_squad_banners).
	# Стоит ПОСЛЕ тика бойцов: нарисованные точки за этот кадр уже окончательные
	if vprof: _t1 = Time.get_ticks_usec()
	# Белый флаг паники ездит ТЕМ ЖЕ обходом: он и есть знамя отряда, только с
	# другой лентой (см. _show_panic_flag). Отдельного прохода по реестру
	# больше нет — вместе с ним ушла и вторая точка, по которой флаг мог
	# разъехаться со знаменем
	_update_squad_banners()
	if vprof: _Opt.prof_add("draw_banners", Time.get_ticks_usec() - _t1)
	# ── СЧЁТЧИК ЗАКРЫВАЕТСЯ ЗДЕСЬ, А НЕ ПОСЛЕ ЦИКЛА ПО БОЙЦАМ ──────────────
	# Он стоял сразу за обходом армии и не видел ВЕСЬ хвост кадра: метки,
	# подачу буферов в рендер, тела, указатели приказов, знамёна. Из-за этого
	# «цена визуального тика» выходила заведомо заниженной, и в разборе кадра
	# не сходилась примерно треть времени
	if _fwv: _Opt.fw_add("картинка:метки,знамёна", Time.get_ticks_usec() - _fv0)
	if _meter: _Opt.vis_add(Time.get_ticks_usec() - _vm0)

# ─────────────────────────────────────────────────────────────────────────────
# ЦЕНТРАЛИЗОВАННЫЙ ФИЗ. ТИК ЮНИТОВ (см. шапку Unit.tick_physics)
#
# Юнит регистрируется здесь в _ready() и снимается в _exit_tree(). Плоский
# массив, а не get_tree().get_nodes_in_group("all_units") каждый кадр — та
# группа копирует внутренний Array при каждом обращении, а этот обход идёт
# 60 раз в секунду. Группа "all_units" никуда не делась и по-прежнему годится
# для редких точечных обращений (не каждый кадр).
#
# is_physics_processing() — ТОТ ЖЕ тумблер, что и раньше: Castle.absorb_unit/
# release_unit и стенды (qa_guard, qa_formation) зовут set_physics_process()
# на юните, ожидая, что это выключит его тик. Раньше это выключало движковую
# нотификацию; теперь движок этот метод вообще не вызывает (юнит больше не
# переопределяет _physics_process), а тумблер остаётся обычным читаемым
# Node-флагом — здесь он и проверяется вручную. Семантика для вызывающего
# кода не изменилась ни на строку.
var _live_units: Array = []

## ── СНЯТИЕ С УЧЁТА — ЗА ПОСТОЯННОЕ ВРЕМЯ, А НЕ ПОИСКОМ ПО МАССИВУ ───────────
## Здесь стоял `_live_units.erase(u)`. Array.erase — это ЛИНЕЙНЫЙ ПОИСК плюс
## сдвиг хвоста: на пятнадцати тысячах бойцов одна смерть стоит в среднем 7500
## сравнений, а массовая гибель армии — квадрат от её размера. В бою на 15000
## это единственное место во всём проекте с настоящей O(n²).
##
## Теперь боец помнит свой индекс в реестре (_live_idx), выбывший заменяется
## ПОСЛЕДНИМ, и массив укорачивается на единицу. Порядок реестра при этом
## перестаёт быть порядком рождения — это никого не волнует: обход шардами
## идёт по индексу, а не по возрасту (см. _physics_process), и «боец перескочил
## в другой шард на один кадр» уже было штатным следствием прежнего erase.
##
## Индекс — подсказка, а не истина: если он почему-то не сходится (боец пришёл
## из старого сохранения, стенд подменил реестр), падаем на честный find, а не
## портим чужую запись
func register_unit(u: Unit) -> void:
	u._live_idx = _live_units.size()
	_live_units.append(u)

## Масштаб 3D-отрисовки окна (ТЗ 21.12.2026, ручка render_scale_3d); интерфейс рисуется в полном разрешении
func _apply_render_scale(k: float) -> void:
	var root: Window = get_tree().root
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	root.scaling_3d_scale = clampf(k, 0.25, 1.0)

## F4 — сравнить масштаб 3D на глаз (ручка render_scale_hotkey): 100 % ↔ render_scale_alt
func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed or k.echo or k.keycode != KEY_F4 or not _Opt.render_scale_hotkey:
		return
	var cur: float = get_tree().root.scaling_3d_scale
	var nxt: float = _Opt.render_scale_alt if cur > 0.99 else 1.0
	_Opt.render_scale_3d = nxt
	_apply_render_scale(nxt)
	DisplayServer.window_set_title("Ten Thousand Spearmen — 3D %d %%" % int(round(nxt * 100.0)))
	print("[масштаб 3D] %d %%" % int(round(nxt * 100.0)))

## Ручки perf_config из аргументов запуска: `knob=имя:значение` (bool — 1/0,
## int, float, иначе строка). Неизвестная ручка печатается и пропускается
## ── ОКНО СТЕНДА НЕ ЛЕЗЕТ НА ЭКРАН (требование владельца 28.09.2026) ─────────
## `-- bg=1` — окно без фокуса (WINDOW_FLAG_NO_FOCUS) и за пределами экрана:
## рендер идёт честно, а на монитор и клавиатуру пользователя не претендует;
## `-- bg=min` — свёрнутое (FPS тогда врёт — только для логики/A/B по
## tick_meter/vis_meter). Вместе с CLI `--windowed --position -5000,-5000`
## окно и рождается за экраном, а не на весь экран. Headless — без окна вовсе
func _apply_background_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if not s.begins_with("bg="):
			continue
		var mode: String = s.substr(3)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true, 0)
		if mode == "min":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED, 0)
		else:
			if DisplayServer.window_get_mode(0) != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED, 0)
			DisplayServer.window_set_position(Vector2i(-5000, -5000), 0)
		print("  окно стенда в фоне (bg=%s): без фокуса, %s" % [mode, "свёрнуто" if mode == "min" else "за экраном"])
		return

func _apply_cmdline_knobs() -> void:
	_apply_background_window()
	var opt_inst = _Opt.new()
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() != 2 or kv[0] != "knob":
			continue
		var nv: PackedStringArray = kv[1].split(":")
		if nv.size() != 2:
			continue
		var cur: Variant = opt_inst.get(nv[0])
		if cur == null:
			print("  ручки %s в perf_config нет" % nv[0])
			continue
		if cur is bool:
			opt_inst.set(nv[0], nv[1] == "1" or nv[1] == "true")
		elif cur is int:
			opt_inst.set(nv[0], int(nv[1]))
		elif cur is float:
			opt_inst.set(nv[0], float(nv[1]))
		else:
			opt_inst.set(nv[0], nv[1])
		print("  ручка perf_config.%s = %s" % [nv[0], str(opt_inst.get(nv[0]))])

## ── РЕЕСТР «СТРОКА ЯДРА → УЗЕЛ» (BigStand-5, этап 1) ────────────────────────
## Диспетчер тика идёт по списку строк от ядра (ArmyCore.TickRows) и узел
## бойца берёт отсюда одним чтением массива — вместо перехода границы на
## каждую строку. Пишет Unit._ready (после alloc_for), снимает Unit._exit_tree
## перед release: строка, отданная в оборот, здесь уже null
var _row_units: Array = []
## Коробки отрядов в бою (ТЗ 24.10.2026, ручка perf_config.box_front)
var box = preload("res://scripts/army/SquadBox.gd").new()
## Зонды отрядов: бег на месте, разрыв, сброс приказа (ТЗ 25.10.2026, блок 5)
var probes = preload("res://scripts/army/SquadProbes.gd").new()
var focus = preload("res://scripts/army/SquadFocus.gd").new()

## ── СВИНОБОСС (ТЗ 28.10.2026) — живой босс партии, один на карту ──────────
## Регистрирует сам PigBoss._ready (и после загрузки партии тоже); читают
## GoblinAI._new_plan (второго не покупать) и PigBossCommander. Ссылка
## нетипизированная: освобождённый объект в Variant равен null (правило 5)
var pig_boss = null

func pig_boss_register(u: Unit) -> void:
	pig_boss = u

func pig_boss_alive() -> bool:
	if pig_boss == null or not is_instance_valid(pig_boss):
		return false
	return not (pig_boss as Unit).is_dead()

## ── СВИНОБОСС УМИРАЕТ ОКОНЧАТЕЛЬНО (ТЗ 29.10.2026) ───────────────────────────
## Разбор партии 29.10 (телеметрия): шесть отрядов босса за партию, пять
## смертей. Узел не воскресал — расписание волн (GoblinAI._new_plan) и
## Main.spawn_boss_squad спрашивали только «жив ли босс СЕЙЧАС», и после
## каждой смерти следующий же план орды становился волной полководца.
## Признак ставит PigBoss._die; живёт в сохранении (meta.pig_boss_fallen),
## сбрасывается при старте партии (Main.start_game)
var pig_boss_fallen: bool = false
## Когда пал (игровые секунды, Unit.game_sec): возрождение через
## goblin_config.BOSS_RESPAWN_SEC (ТЗ 02.11.2026, ручка perf_config.boss_respawn)
var pig_boss_fallen_at: float = -1.0

## ── СТУПЕНИ РАЗБЛОКИРОВКИ ПОСТРОЕК РАБОЧЕГО (ТЗ 30.10.2026, ручка build_unlock)
## 0 — только крепость; 1 — построена крепость: + овцеферма, дома и склады
## (ТЗ 05.11.2026, второе письмо, п. 3 — РАЗВОРОТ: прежде дома и склады ждали
## овцеферму отдельной ступенью); 2 — построены крепость и любая из них
## (овцеферма, дом или склад): всё. Прежние ступени 2 и 3 схлопнуты в одну.
## Ступень только растёт (снесённый дом не запирает открытое), живёт в
## сохранении (meta.build_unlock; старые файлы со ступенью 3 читаются как 2);
## сбрасывается при старте партии (Main.start_game). Только игрок: ИИ строит
## своими путями
const BUILD_UNLOCK_ALL := 2
var build_unlock: Dictionary = {}
signal build_unlock_changed(faction: int, stage: int)

func build_unlock_stage(f: int) -> int:
	var st: int = int(build_unlock.get(f, 0))
	if st >= BUILD_UNLOCK_ALL:
		return st
	var have: int = _build_unlock_have(f)
	if have > st:
		build_unlock[f] = have
		st = have
	return st

## Ступень по стоящим (достроенным) постройкам стороны
func _build_unlock_have(f: int) -> int:
	var castle := false
	var pen := false
	var home := false
	for b in nodes_in_group_cached(Constants.building_group(f)):
		if b == null or not is_instance_valid(b) or not (b is Building) or b is _CSite:
			continue
		var bb := b as Building
		if bb.is_dead():
			continue
		var id: String = String(bb.building_id)
		if bb is Castle and (bb as Castle).is_stronghold():
			castle = true
		elif id == "sheep_pen":
			pen = true
		elif id == "storehouse" or _UCfg.is_house(id):
			home = true
	for p in get_tree().get_nodes_in_group("sheep_pens"):
		if is_instance_valid(p) and int(p.get("faction")) == f and not (p as Building).is_dead():
			pen = true
	if castle and (pen or home):
		return BUILD_UNLOCK_ALL
	return 1 if castle else 0

## Ступень, с которой открывается постройка
static func build_unlock_need(id: String) -> int:
	if id == "castle":
		return 0
	if id == "sheep_pen" or id == "storehouse" or _UCfg.is_house(id) or id == "stakes" or id == "hedgehog":
		return 1
	return BUILD_UNLOCK_ALL

func build_unlocked(f: int, id: String) -> bool:
	# Улучшение замка (ТЗ 09.11.2026, второе письмо) — независимо от ручки
	# ступеней: без «Конных дворов» конюшни нет вовсе. Только игрок
	if f == Constants.FACTION_PLAYER:
		var tk: String = _UCfg.building_tech(id)
		if not tk.is_empty() and not castle_tech_done(f, tk):
			return false
	if not _Opt.build_unlock or f != Constants.FACTION_PLAYER:
		return true
	return build_unlock_stage(f) >= build_unlock_need(id)

## ── УЛУЧШЕНИЯ ЗАМКА (ТЗ 09.11.2026, второе письмо) ─────────────────────────
## Ветки ECO_UPGRADES с одной ступенью (CASTLE_TECHS): цена, таймер, отмена
## ПКМ и сохранение — общая машина eco_*. Изучено — ступень 1
func castle_tech_done(f: int, key: String) -> bool:
	return eco_level(f, key) >= 1

## Род закрыт улучшением замка (только игрок: ИИ нанимает своими путями)
func unit_locked(f: int, unit_id: String) -> bool:
	if f != Constants.FACTION_PLAYER:
		return false
	var tk: String = _UCfg.unit_tech(unit_id)
	return not tk.is_empty() and not castle_tech_done(f, tk)

## Подсказка у закрытого рода или постройки: какое улучшение замка нужно
static func tech_hint(key: String) -> String:
	var d: Variant = _UCfg.ECO_UPGRADES.get(key)
	if d == null:
		return ""
	return "Откроется улучшением замка «%s»" % String((d as Dictionary).get("name", key))

## Подсказка на замке: что построить, чтобы открыть
func build_unlock_hint(id: String) -> String:
	var tk: String = _UCfg.building_tech(id)
	if not tk.is_empty() and not castle_tech_done(Constants.FACTION_PLAYER, tk):
		return tech_hint(tk)
	match build_unlock_need(id):
		1: return "Откроется после постройки крепости"
		BUILD_UNLOCK_ALL: return "Откроется после постройки овцефермы, дома или склада"
	return ""

## Достроено здание — пересчитать ступень (ConstructionSite._complete и
## мгновенные постройки); выросла — HUD перестраивает панель рабочего
func note_building_done(f: int) -> void:
	if f != Constants.FACTION_PLAYER:
		return
	var was: int = int(build_unlock.get(f, 0))
	var now: int = build_unlock_stage(f)
	if now > was:
		build_unlock_changed.emit(f, now)

func pig_boss_may_spawn() -> bool:
	if pig_boss_alive():
		return false
	if not pig_boss_fallen:
		return true
	# Возрождение (ТЗ 02.11.2026): через BOSS_RESPAWN_SEC после гибели
	if pig_boss_fallen_at >= 0.0 \
			and Unit.game_sec - pig_boss_fallen_at >= _GobCfgGM.BOSS_RESPAWN_SEC:
		return true
	return false

func register_row(row: int, u: Unit) -> void:
	if row < 0:
		return
	if row >= _row_units.size():
		_row_units.resize(row + 256)
	_row_units[row] = u

func unregister_row(row: int) -> void:
	if row >= 0 and row < _row_units.size():
		_row_units[row] = null

func unregister_unit(u: Unit) -> void:
	# СПЯЩИЙ, КОТОРОГО УБИЛИ, ОБЯЗАН ВЫЙТИ И ИЗ СЧЁТЧИКА СПЯЩИХ. Иначе счётчик
	# растёт над реестром, active_units() уходит в ноль и вся армия сваливается
	# в один шард независимо от размера
	if u.dormant:
		u.dormant = false
		note_dormant(false)
	var n: int = _live_units.size()
	if n == 0:
		return
	var i: int = u._live_idx
	if i < 0 or i >= n or _live_units[i] != u:
		i = _live_units.find(u)
		if i < 0:
			return
	var last: int = n - 1
	if i != last:
		var moved = _live_units[last]
		_live_units[i] = moved
		moved._live_idx = i
	_live_units.resize(last)
	u._live_idx = -1

## Накопитель пропущенных тактов армии (см. perf_config.army_tick_div)
var _army_acc: float = 0.0
var _army_phase: int = 0
## СЧЁТЧИК ТАКТОВ АРМИИ — фазы шардов считаются ОТ НЕГО, а не от номера кадра
## движка: при army_tick_div = 2 армия тикает только по чётным кадрам, и
## «get_physics_frames() % shards» при чётном числе шардов давал ВЕЧНО ОДНУ
## фазу — половина армии не тикала вовсе (поймал qa_mega_battle B4-3:
## «сдвинулись 300, остались 300» — ровно половина)
var army_ticks: int = 0

## Весь физический колбэк GameManager под часами подсистем (perf_config.sys_meter,
## ведро «gm_physics»): разложить «прочее» кадра — что в физшаге лежит вне
## тика армии (tick_meter меряет только обход бойцов). Этап 3, 28.09.2026
## Сглаженная цена такта армии, мс (EMA) — «тяжёлый ли бой» для тех, кому
## нужен тихий миг (Autosave, ручка autosave_calm). Стена кадра для этого не
## годится: стенды зовут Autosave._process руками, а headless-окно под
## нагрузкой соседних процессов «тяжёлое» без всякого боя
var phys_ema_ms: float = 0.0
## Цена последнего такта армии, мс (стендам: распределение, пики)
var phys_last_ms: float = 0.0

func _physics_process(delta: float) -> void:
	if not _Opt.sys_meter:
		if _Opt.autosave_calm:
			var _t0: int = Time.get_ticks_usec()
			_physics_process_timed(delta)
			phys_last_ms = float(Time.get_ticks_usec() - _t0) * 0.001
			phys_ema_ms = lerpf(phys_ema_ms, phys_last_ms, 0.05)
			return
		_physics_process_timed(delta)
		return
	var _sys_t0: int = Time.get_ticks_usec()
	_physics_process_timed(delta)
	var _sys_dt: int = Time.get_ticks_usec() - _sys_t0
	_Opt.sys_add("gm_physics", _sys_dt)
	phys_last_ms = float(_sys_dt) * 0.001
	phys_ema_ms = lerpf(phys_ema_ms, phys_last_ms, 0.05)

func _physics_process_timed(delta: float) -> void:
	# ИГРОВЫЕ ЧАСЫ — ПЕРВОЙ СТРОКОЙ ТАКТА И ТОЛЬКО ЗДЕСЬ (Unit.game_sec).
	# Автозагрузка паузится вместе с деревом: на паузе такта нет — часы стоят;
	# delta уже несёт Engine.time_scale; при просадке FPS (один шаг физики на
	# кадр) часы замедляются вместе с миром
	Unit.advance_game_clock(delta)
	# Сетевой клиент (net_puppet): мир ведёт хост, тика армии, боя и хозяйства
	# здесь нет — позы, здоровье и смерти приходят снимками (NetSession)
	if net_puppet:
		return
	eco_tick(delta)
	if _Opt.wild_regen:
		_wild_regen_tick(delta)
	# Пол сближения своих в бою (ArmyCore.SetAllyFloor, ТЗ 26.10.2026): ручку
	# переключают на живой сцене (стенды A/B), поэтому — каждый физкадр, один
	# переход границы на кадр
	if army != null:
		# Коробки (box_front) задают плотность местами сами — пол с ними спорил
		# (qa_box_front C1/C5/C6)
		army.set_ally_floor((Unit.ALLY_FLOOR_OWN if _Opt.ally_floor_wide else Unit.ALLY_FLOOR_OWN_TIGHT) if _Opt.ally_floor and not _Opt.box_front else 0.0,
			Unit.ALLY_FLOOR_CROSS, Unit.State.ATTACKING, Unit.SEP_MIN_DIST)
		army.set_ally_queue(Unit.ALLY_QUEUE_GAP if not _Opt.box_front else 0.0,
			Unit.ALLY_QUEUE_COS, Unit.ALLY_QUEUE_REACH_PAD)
		army.set_ally_queue_depth(_Opt.ally_queue_depth)
		army.set_ally_detour(_Opt.ally_detour)
		army.set_ally_flow(Unit.ALLY_FLOOR_OWN_TIGHT if _Opt.ally_floor_wide else 0.0)
		army.set_ally_pass(Unit.PERSONAL_RADIUS if _Opt.ally_pass else 0.0, Unit.ALLY_PASS_DEPTH)
		army.set_van_pass(Unit.VAN_PASS_DEPTH if _Opt.van_pass and _Opt.ally_pass else -1.0)
		# Детектор застревания аренды марша — те же пороги, что _tick_stuck
		army.set_march_stuck(Unit.STUCK_CHECK_SEC, Unit.STUCK_PROGRESS)
	var _sy0: int = Time.get_ticks_usec() if _Opt.sys_meter else 0
	if _forest_nav_dirty and Unit.game_ms() >= _forest_nav_next_ms:
		_forest_nav_rebuild()
	if _Opt.trap_sweep and world_bounds_enabled and cliff_cells > 0 and army != null:
		_sweep_trapped()
	if _Opt.shore_no_push and world_bounds_enabled and water_active and army != null and main != null:
		_sweep_shore()
	if _Opt.sys_meter: _sys_lap("t_pre_trap", _sy0)
	# ── ТИК АРМИИ НА ПОЛОВИННОЙ ЧАСТОТЕ (этап C.2) ──────────────────────────
	# Весь обход армии идёт каждый army_tick_div-й такт движка с НАКОПЛЕННОЙ
	# дельтой: вся логика ниже дельта-честная, и для неё это неотличимо от
	# редкого движка, а стрелы, камера и часы стендов остаются на 60 Гц.
	# Личную частоту бойца держит лестница шардов (perf_config.shards_for от
	# army_hz). Картинку между тактами армии догоняет BatchVisual в _process
	_army_acc += delta
	_army_phase += 1
	if _army_phase < _Opt.army_tick_div:
		return
	_army_phase = 0
	delta = _army_acc
	_army_acc = 0.0
	army_ticks += 1
	# ПОЛНАЯ ЦЕНА ОБХОДА ЮНИТОВ, замеренная напрямую (см. perf_config).
	# Монитор Performance.TIME_PHYSICS_PROCESS для этого не годится: при снятом
	# ограничении кадров (Engine.max_fps = 0, все перф-стенды) рендер тикает
	# заметно чаще физики, усреднение по кадрам отрисовки берёт смещённую
	# выборку, и два соседних замера одной и той же неподвижной сцены давали
	# 10.8 и 20.1 мс. Здесь считается ровно то, что нас интересует, — сколько
	# микросекунд ушло на всех бойцов за этот физический тик
	var _prof: bool = _Opt.profile_physics
	var _t0: int
	# ЛЁГКИЙ СЧЁТЧИК: одна пара вызовов НА КАДР (а не на ветку каждого бойца,
	# как у профиля) — им и меряется честный time_per_tick, см. perf_config
	var _meter: bool = _Opt.tick_meter
	var _tm0: int
	if _meter: _tm0 = Time.get_ticks_usec()
	# Сторож тяжёлых кадров: четыре крупных отрезка тика (пять чтений часов на такт)
	var _fwo: bool = _Opt.frame_watch and _Opt.sys_meter
	var _fw0: int = Time.get_ticks_usec() if _fwo else 0
	# Самый долгий тик одного бойца за кадр — в строку сторожа (frame_watch_units)
	var _fwu: bool = _fwo and _Opt.frame_watch_units
	var _fwu_t: int = 0
	if _fwo: _Opt.fw_phys_ticks += 1
	# ЧАСЫ АРМИИ И НОМЕР КАДРА — ОДНО ЧТЕНИЕ НА ТИК (см. Unit.now_ms/phys_frame)
	army.set_threads(_Opt.core_threads)
	army.set_forest_solid(_Opt.forest_nav_solid)
	army.set_forest_edge_open(_Opt.forest_edge_open)
	Unit.now_ms = Unit.game_ms()
	Unit.phys_frame = army_ticks
	Unit.tick_delta = delta
	Unit.nav_active = nav_on()
	# Зонд BigStand: метка источника приказа, поставленная ИИ в _process,
	# внутри тика не действует
	if _Opt.cmd_meter: _Opt.cmd_src = ""
	# ── ПЛОСКАЯ СЕТКА СОБИРАЕТСЯ ЦЕЛИКОМ, ОДИН РАЗ ЗА КАДР (см. ArmySoA) ────
	# Раньше учёт был поштучным: каждый сдвинувшийся боец звал
	# unit_grid.update(self) со сборкой ключа Vector2i и двумя словарями.
	# Здесь вместо этого один проход по столбцам — две записи в массив на
	# бойца и ни одной аллокации.
	#
	# ПОРЯДОК ВАЖЕН: сетка строится ДО обхода бойцов, поэтому все сканы в
	# пределах кадра видят согласованный снимок «на начало кадра», а не
	# зависящую от места в реестре смесь старых и новых позиций
	if _prof: _t0 = Time.get_ticks_usec()
	army.rebuild_grid()
	if _prof: _Opt.prof_add("grid_rebuild", Time.get_ticks_usec() - _t0)
	# ── МНОЖИТЕЛЬ ОТРЯДНЫХ СРОКОВ СНИМАЕТСЯ РАЗ В КАДР ────────────────────
	# Правило проекта: всё, что одинаково для всей армии, читается один раз за
	# кадр и передаётся дальше. Здесь это особенно важно — множитель спрашивают
	# два обхода, и оба заходят в него десятками отрядов за кадр
	_ttl_scale = _Opt.squad_ttl_scale(active_units())
	# КОРИДОР ОТРЯДА — ОДИН РАЗ НА ОТРЯД, А НЕ НА БОЙЦА (см. _sweep_corridors)
	if _prof: _t0 = Time.get_ticks_usec()
	_sweep_corridors()
	if _prof: _Opt.prof_add("squad_corridor", Time.get_ticks_usec() - _t0)
	# ── С КЕМ ДЕРЁТСЯ КАЖДЫЙ ОТРЯД (см. _sweep_melee) ───────────────────────
	if _prof: _t0 = Time.get_ticks_usec()
	_sweep_melee()
	if _prof: _Opt.prof_add("squad_melee", Time.get_ticks_usec() - _t0)
	# ── КОРОБКИ ОТРЯДОВ В БОЮ (ТЗ 24.10.2026, scripts/army/SquadBox.gd) ─────
	# После разметки боя: коробка читает, кто с кем дерётся, и раздаёт места
	# до обхода бойцов — шаг к месту делается в этом же кадре
	if _prof: _t0 = Time.get_ticks_usec()
	box.sweep()
	if _prof: _Opt.prof_add("squad_box", Time.get_ticks_usec() - _t0)
	# Зонды отрядов — после коробок, по своим тактам (не покадрово)
	probes.tick()
	if _Opt.squad_focus:
		focus.tick()
	# ── ЗАЛПОВЫЙ ОГОНЬ ЛУЧНИКОВ (см. _sweep_volleys) ───────────────────────
	# ПОСЛЕ разметки боя и ДО обхода бойцов: окно залпа открывается здесь, а
	# стрелки, которых обход застанет уже открытым, отстреляются в этом же кадре
	# ── ТАКТ ЗАЛПА — РАЗ В VOLLEY_SWEEP_EVERY КАДРОВ (спринт 19, стресс-отчёт) ─
	# Обход всех отрядов с разбором способности (toggle_ability_of по типу,
	# squad_ability_on) стоил 0.42 мс КАЖДЫЙ кадр при двух отрядах лучников
	# (qa_stress_report: 420 мкс на вызов). Окно залпа и так живёт по часам в
	# миллисекундах (volley_until / volley_next), и точность в 50 мс ему не
	# мешает: три кадра — меньше разброса личной перезарядки
	if _prof: _t0 = Time.get_ticks_usec()
	if army_ticks % VOLLEY_SWEEP_EVERY == 0:
		_sweep_volleys()
	if _prof: _Opt.prof_add("squad_volley", Time.get_ticks_usec() - _t0)
	# ── ЦЕНТРОВЫЕ НОДЫ СТРЕЛКОВЫХ ОТРЯДОВ (см. _sweep_squad_radar) ─────────
	# ДО обхода бойцов: открытый здесь огонь стрелки застанут в этом же кадре.
	# Свои часы в миллисекундах, поэтому такт свода кадрам не подчинён
	if _prof: _t0 = Time.get_ticks_usec()
	_sweep_squad_radar()
	_sweep_march_radar()
	if _prof: _Opt.prof_add("squad_radar", Time.get_ticks_usec() - _t0)
	# ── ОТРЯДЫ, ИДУЩИЕ МАТРИЦЕЙ (Этап 1) ────────────────────────────────────
	# ПОСЛЕ коридоров (они и дают ответ «путь чист») и ДО обхода бойцов: те,
	# кого повела матрица, свой тик пропустят
	if _prof: _t0 = Time.get_ticks_usec()
	_advance_matrices(delta)
	if _prof: _Opt.prof_add("squad_matrix", Time.get_ticks_usec() - _t0)
	# ── ПАКЕТНЫЙ ПРОХОД БОЯ (см. ArmyCore.BatchCombat) ─────────────────────
	# Стоит ДО обхода армии: он решает, кому в этом кадре вообще нужен полный
	# боевой автомат. Всем прочим шаг подтягивания уже посчитан по колонкам, и
	# в интерпретатор они не заходят.
	#
	# Отметка кадром, а не флагом на бойце: гасить флаг у трёх тысяч пришлось бы
	# отдельным проходом, а сравнение с номером кадра само себя обнуляет
	# ── ДРЁМА ПЕРЕЗАРЯДКИ: ТАЙМЕРЫ И СТРАЖА ЦЕЛИ ТИКАЮТ В ЯДРЕ (этап C) ─────
	# ДО обхода армии: проснувшийся в этом кадре обязан получить свой полный
	# боевой автомат этим же тиком. Список проснувшихся забирается ТОЛЬКО при
	# ненулевом счёте — в тихий кадр здесь один переход границы и ноль
	# аллокаций. Рабочее правило пробуждения — в шапке ArmyCore.TickSnooze
	if _prof: _t0 = Time.get_ticks_usec()
	if army.tick_snooze(delta, Unit.ATK_SNOOZE_SPARE) > 0:
		# Плоские пары [строка, остаток]: Godot-массив с объектами финализируем
		# и переживал gen0 всегда, набивая gen1 (BigStand-5, этап 4)
		var woken: PackedFloat32Array = army.take_woken_f()
		var wi := 0
		while wi + 1 < woken.size():
			var wr: int = int(woken[wi])
			# Живость — на сырой ссылке, до приведения типа (правило 5)
			if wr >= 0 and wr < _row_units.size():
				var raw = _row_units[wr]
				if raw != null and is_instance_valid(raw):
					var wu := raw as Unit
					if wu != null:
						wu._atk_wake(woken[wi + 1])
			wi += 2
	if _prof: _Opt.prof_add("atk_snooze", Time.get_ticks_usec() - _t0)
	var shards: int = _Opt.shards_for(active_units())
	var _bm_now: bool = _Opt.batch_move
	army.set_giant_cull(_Opt.giant_cull)
	if _Opt.batch_combat:
		if _prof: _t0 = Time.get_ticks_usec()
		army.set_pull_rescan(_Opt.pull_rescan if _Opt.pull_blocker_scan else 0)
		atk_need = army.batch_combat(delta, Unit.State.ATTACKING,
			Unit.PULL_UP_SPEED, Unit.PULL_UP_MAX,
			shards, army_ticks % maxi(shards, 1))
		if _prof: _Opt.prof_add("batch_combat", Time.get_ticks_usec() - _t0)
	if _Opt.front_band or _Opt.front_band_hold:
		_front_tick()
	if _fwo:
		var _fw1: int = Time.get_ticks_usec(); _Opt.fw_add("тик:отряды(сетка,коридоры,коробки,радары)", _fw1 - _fw0); _fw0 = _fw1
	if _prof: _t0 = Time.get_ticks_usec()
	# ── ЧЕРЕДОВАНИЕ ПО КАДРАМ (см. perf_config.shards_for) ──────────────────
	# Кадр держит работа в ОДНОМ кадре, а не за секунду. Пока армия невелика,
	# shards == 1 и это ровно прежний цикл; на пяти тысячах армия делится
	# надвое, и каждый боец опрашивается через кадр — с удвоенной delta, так
	# что путь, откаты ударов и таймеры остаются те же
	if _Opt.core_tick_list:
		# ── СПИСОК СТРОК ОТ ЯДРА (BigStand-5, этап 1) ──────────────────────
		# Ядро отдаёт строки этого шарда, которым нужен GDScript-автомат:
		# живые, тикающие, не ведомые автопилотом / напором / дрёмой в
		# ATTACKING и не под матрицей отряда (ArmyCore.TickRows). Узел — из
		# реестра _row_units одним чтением. Шард — по номеру строки, дельта —
		# та же delta*shards, что и у прежнего обхода реестра узлов
		var lstep: int = maxi(shards, 1)
		var ld: float = delta * float(lstep)
		# Скрытые туманом чужие тикают реже (ТЗ 19.09.2026): ядро отдаёт их
		# отрицательным номером, дельта — × fog_slow_div
		var fdiv: int = _Opt.fog_slow_div if (fog != null and fog.enabled) else 0
		var lds: float = ld * float(maxi(fdiv, 1))
		var lrows: PackedInt32Array = army.tick_rows(lstep, army_ticks % lstep,
			Unit.State.ATTACKING, Unit.State.IDLE, ld, army_ticks, Constants.FACTION_PLAYER, fdiv)
		var lcap: int = _row_units.size()
		if _Opt.tag_meter:
			for lr0 in lrows:
				var lr: int = lr0 if lr0 >= 0 else -lr0 - 1
				if lr >= lcap:
					continue
				var tu0 = _row_units[lr]
				if tu0 != null and is_instance_valid(tu0) and tu0.tick_on:
					tu0._pa_tag = 30          # тик без входа в автомат боя
					var tt: int = Time.get_ticks_usec()
					tu0.tick_physics(lds if lr0 < 0 else ld, _prof, _bm_now, bonus_version)
					tt = Time.get_ticks_usec() - tt
					_Opt.tag_add(tu0._pa_tag if tu0.state == Unit.State.ATTACKING else 40 + int(tu0.state), tt)
					_Opt.fac_us[tu0.faction & 7] += tt
					_Opt.fac_n[tu0.faction & 7] += 1
					if lr < front_bands_snap.size():
						var fbd: int = front_bands_snap[lr]
						_Opt._band_us[fbd] += tt
						_Opt._band_n[fbd] += 1
		elif _Opt.class_meter:
			_Opt.class_frame()
			for lr0 in lrows:
				var lr: int = lr0 if lr0 >= 0 else -lr0 - 1
				if lr >= lcap:
					continue
				var cu = _row_units[lr]
				if cu != null and is_instance_valid(cu) and cu.tick_on:
					var ct: int = Time.get_ticks_usec()
					if _fwu: _fwu_t = Time.get_ticks_usec()
					cu.tick_physics(lds if lr0 < 0 else ld, _prof, _bm_now, bonus_version)
					if _fwu: _Opt.fw_unit(cu, Time.get_ticks_usec() - _fwu_t)
					_Opt.class_add(String(cu.stat_id), Time.get_ticks_usec() - ct, int(cu.state))
		else:
			for lr0 in lrows:
				var lr: int = lr0 if lr0 >= 0 else -lr0 - 1
				if lr >= lcap:
					continue
				var lu = _row_units[lr]
				if lu != null and is_instance_valid(lu) and lu.tick_on:
					if _fwu: _fwu_t = Time.get_ticks_usec()
					lu.tick_physics(lds if lr0 < 0 else ld, _prof, _bm_now, bonus_version)
					if _fwu: _Opt.fw_unit(lu, Time.get_ticks_usec() - _fwu_t)
	elif _Opt.class_meter:
		# Измеритель по родам войск (стресс-отчёт): та же раскладка по шардам,
		# плюс часы вокруг каждого тика. Отдельная ветка, чтобы штатный цикл
		# не платил за проверку внутри
		_Opt.class_frame()
		var cn: int = _live_units.size()
		var ci: int = 0 if shards <= 1 else army_ticks % shards
		var cstep: int = maxi(shards, 1)
		var cd: float = delta * float(cstep)
		while ci < cn:
			var cu = _live_units[ci]
			if is_instance_valid(cu) and cu.tick_on:
				var ct: int = Time.get_ticks_usec()
				if _fwu: _fwu_t = Time.get_ticks_usec()
				cu.tick_physics(cd, _prof, _bm_now, bonus_version)
				if _fwu: _Opt.fw_unit(cu, Time.get_ticks_usec() - _fwu_t)
				_Opt.class_add(String(cu.stat_id), Time.get_ticks_usec() - ct, int(cu.state))
			ci += cstep
	elif shards <= 1:
		for u in _live_units:
			if is_instance_valid(u) and u.tick_on:
				if _fwu: _fwu_t = Time.get_ticks_usec()
				u.tick_physics(delta, _prof, _bm_now, bonus_version)
				if _fwu: _Opt.fw_unit(u, Time.get_ticks_usec() - _fwu_t)
	else:
		var n: int = _live_units.size()
		var i: int = army_ticks % shards
		var d: float = delta * float(shards)
		while i < n:
			var u = _live_units[i]
			if is_instance_valid(u) and u.tick_on:
				if _fwu: _fwu_t = Time.get_ticks_usec()
				u.tick_physics(d, _prof, _bm_now, bonus_version)
				if _fwu: _Opt.fw_unit(u, Time.get_ticks_usec() - _fwu_t)
			i += shards
	if _prof: _Opt.prof_add("!ВЕСЬ ТИК ЮНИТОВ", Time.get_ticks_usec() - _t0)
	if _fwo:
		var _fw2: int = Time.get_ticks_usec(); _Opt.fw_add("тик:бойцы(решения,цели,приказы)", _fw2 - _fw0); _fw0 = _fw2
	# ── ПАКЕТНЫЙ ШАГ МАРША — ОДНИМ ПРОХОДОМ ПОСЛЕ ВСЕХ (см. ArmySoA.batch_move)
	# Бойцы в своём тике только ЗАЯВИЛИ желаемое смещение; здесь оно проводится
	# через всю геометрию шага. Стоит ДО разбора наложения и ПОСЛЕ обхода: сперва
	# все дошли, куда шли, и лишь потом расталкивание правит итог кадра — тот же
	# порядок, что был у поштучного пути
	if _prof: _t0 = Time.get_ticks_usec()
	_flush_poses()
	if _prof: _Opt.prof_add("pose_flush", Time.get_ticks_usec() - _t0)
	# ── ТЫЛОВОЙ НАПОР: ЗАЯВКИ НА ШАГ ОТ ЯДРА (этап D1) ──────────────────────
	# ПОСЛЕ подачи поз (велосити напора перепишет свежие) и ДО пакетного шага:
	# заявки идут той же геометрией BatchMoveRows, что и очередь бойцов
	if _Opt.rear_press:
		if _prof: _t0 = Time.get_ticks_usec()
		army.rear_press_pass(delta, shards, army_ticks % maxi(shards, 1))
		if _prof: _Opt.prof_add("rear_press", Time.get_ticks_usec() - _t0)
	# ── АВТОПИЛОТ ПОДХОДА: ШАГИ ОТ ЯДРА (этап D1) ───────────────────────────
	# Стража «враг в длине руки» — каждые 12 тактов на строку (5 Гц при 60):
	# та же редкость, что у личного опроса перехвата в полном автомате;
	# ручка guard_3hz — раз в 20 тактов (3 Гц, ТЗ 01.11.2026)
	if _Opt.approach_autopilot:
		if _prof: _t0 = Time.get_ticks_usec()
		if _Opt.front_band_hold:
			army.front_wake_flush()
		army.autopilot_pass(delta, shards, army_ticks % maxi(shards, 1),
			army_ticks, 20 if _Opt.guard_3hz else 12, Unit.LOCK_BLOCKER_RANGE + Unit.INTERCEPT_MARGIN,
			Unit.FLANK_TRIGGER_DIST, Unit.FLANK_RECHECK_FRAMES, Unit.FLANK_STRENGTH)
		if _prof: _Opt.prof_add("autopilot", Time.get_ticks_usec() - _t0)
	# Снос фронта (Mass-Push, ТЗ 10.11.2026): дельта кадра ядру — проход идёт
	# внутри BatchMoveQueued после записи очереди бойцов; ноль — прохода нет
	army.set_mass_drift_delta(delta if (_Opt.mass_push and _Opt.mass_drift and (mass_drift_squads > 0
			or (_Opt.push_nodes and _push_tail_ms > Unit.game_ms()))) else 0.0)
	if _Opt.batch_move:
		if _prof: _t0 = Time.get_ticks_usec()
		# Обход в шаге не уводит в воду (ТЗ 23.11.2026, ручка step_water_recheck)
		army.set_step_water_recheck(_Opt.step_water_recheck)
		army.batch_move_queued(_stq_row, _stq_x, _stq_z, _stq_fl,
			map_lim_x, map_lim_z, world_bounds_enabled,
			water_active and world_bounds_enabled,
			Unit.BLOCK_RADIUS, Unit.TRUNK_CLEARANCE, _relief_amp_now(), self)
		_stq_row.resize(0)
		_stq_x.resize(0)
		_stq_z.resize(0)
		_stq_fl.resize(0)
		if _prof: _Opt.prof_add("batch_move", Time.get_ticks_usec() - _t0)
	# Пробуждения тылового напора: упор в чужое тело нашёл пакетный шаг, приход
	# к точке боя — сам проход. Забираем только при ненулевом счёте — обычным
	# приёмом дрёмы (ноль аллокаций в тихий кадр здесь не выйдет, счёт при
	# живом напоре почти всегда ненулевой, но событий единицы)
	if (_Opt.rear_press or _Opt.approach_autopilot) and army.press_woken_count() > 0:
		# Пары [строка, секунд с взвода] плоско (BigStand-5, этап 4: прежний
		# Godot-массив создавался КАЖДЫЙ тик и, как финализируемый, набивал gen1)
		var pwoken: PackedFloat32Array = army.take_press_woken_f()
		if _prof:
			var why: PackedInt32Array = army.ap_why_take()
			var wn := ["apw цель", "apw срок", "apw дистанция", "apw чужой рядом",
				"apw вне окна", "apw поводок"]
			for wi in range(why.size()):
				_Opt._prof_calls[wn[wi]] = int(_Opt._prof_calls.get(wn[wi], 0)) + why[wi]
				_Opt._prof_usec[wn[wi]] = int(_Opt._prof_usec.get(wn[wi], 0))
			var mwhy: PackedInt32Array = army.march_why_take()
			var mn := ["mv_w срок", "mv_w у точки/угла", "mv_w чужой рядом", "mv_w брод",
				"mv_w застрял", "mv_w упор в чужое тело"]
			for mi in range(mwhy.size()):
				_Opt._prof_calls[mn[mi]] = int(_Opt._prof_calls.get(mn[mi], 0)) + mwhy[mi]
				_Opt._prof_usec[mn[mi]] = int(_Opt._prof_usec.get(mn[mi], 0))
			var mwf: PackedInt32Array = army.march_why_f_take()
			for fi in range(3):
				for mi2 in range(6):
					var cnt_f: int = mwf[fi * 6 + mi2]
					if cnt_f > 0:
						var kf: String = "mvF %s: %s" % [["игрок", "красный", "орда"][fi], mn[mi2].substr(5)]
						_Opt._prof_calls[kf] = int(_Opt._prof_calls.get(kf, 0)) + cnt_f
						_Opt._prof_usec[kf] = int(_Opt._prof_usec.get(kf, 0))
			var quick := 0
			for qi in range(1, pwoken.size(), 2):
				if pwoken[qi] < 0.05:
					quick += 1
			_Opt._prof_calls["apw быстрее 0.05 с"] = int(_Opt._prof_calls.get("apw быстрее 0.05 с", 0)) + quick
			_Opt._prof_usec["apw быстрее 0.05 с"] = 0
		var pi := 0
		while pi + 1 < pwoken.size():
			var pr: int = int(pwoken[pi])
			var el: float = pwoken[pi + 1]
			pi += 2
			if pr < 0 or pr >= _row_units.size():
				continue
			var raw = _row_units[pr]
			# Живость — на сырой ссылке, до приведения типа (правило 5)
			if raw != null and is_instance_valid(raw):
				var wu := raw as Unit
				if wu != null:
					wu._rear_wake(el)
	# ── РАЗБОР НАЛОЖЕНИЯ — ОДНИМ ПРОХОДОМ ПОСЛЕ ВСЕХ (см. ArmySoA) ──────────
	# ПОСЛЕ обхода: к этому моменту все, кто шёл, уже сдвинулись, и поправка
	# считается по итоговым точкам кадра, а не по смеси старых и новых.
	# Идёт КАЖДЫЙ кадр, а не через шард: разбор дешевле самого тика, а его
	# собственный такт задан таймером в столбце (SEP_INTERVAL)
	if _prof: _t0 = Time.get_ticks_usec()
	# Утопление давлением толпы (ТЗ 10.11.2026, ручка drown_crowd): срок ядру
	army.set_drown_press((Unit.DROWN_PRESS_SEC_FAST if _Opt.ford_drown_edge else Unit.DROWN_PRESS_SEC) if _Opt.drown_crowd else 0.0)
	in_sep_pass = true       # Unit.drown: зовёт ядро (давление толпы), см. shore_calm
	var _sep_moved: int = army.batch_separation(delta, Unit.SEP_MIN_DIST, Unit.SEP_MAX_STEP,
		Unit.SEP_INTERVAL, map_lim_x, map_lim_z,
		Unit.State.MOVING, Unit.State.ATTACKING, water_active and world_bounds_enabled, self,
		Unit.SEP_DEADZONE, _relief_amp_now(), Unit.SEP_CROSS_SQUAD,
		# Последним — зазор до ствола: этот проход единственный обходит ВСЕХ
		# живых, включая стоящих, и потому единственный, кто может вытолкнуть
		# застрявшего в дереве (см. ArmyCore.BatchSeparation)
		Unit.SEP_PASS_RELIEF, Unit.TRUNK_CLEARANCE)
	in_sep_pass = false
	if _prof: _Opt.prof_add("sep_overlap", Time.get_ticks_usec() - _t0)
	# Зонд BigStand: сколько тел сдвинуло расталкивание за кадр
	if _Opt.sep_meter: _Opt.sep_add(_sep_moved)
	if _meter: _Opt.tick_add(Time.get_ticks_usec() - _tm0)
	# Хвост тика (смыкание, подача фаланги, мораль, еда, аудио марша) — в
	# профиль отдельной строкой: он вне tick_meter, и пик здесь читался бы как
	# «прочее» (qa_melee_bench)
	if _fwo:
		var _fw3: int = Time.get_ticks_usec(); _Opt.fw_add("тик:ядро(шаг,разведение,снос)", _fw3 - _fw0); _fw0 = _fw3
	if _prof: _t0 = Time.get_ticks_usec()
	_physics_tail(delta)
	if _prof: _Opt.prof_add("tick_tail", Time.get_ticks_usec() - _t0)
	if _fwo: _Opt.fw_add("тик:хвост(смыкание,мораль,масса)", Time.get_ticks_usec() - _fw0)

## ── РАЗНОС ПЕРИОДИКИ ХВОСТА ПО КАДРАМ (ТЗ 20.11.2026, ручка tail_spread) ──
## Смыкание, мораль, масса, пыль столкновений и марш-аудио — каждый на своём
## таймере, и срабатывали в ОДНОМ физкадре: «тик:хвост» 8-9.5 мс при среднем
## 1.3 (реплей сейва владельца, сторож тяжёлых кадров). Свип чистого таймера,
## которому пора сработать в кадре, где хвост уже потратил TAIL_SPREAD_USEC,
## переносится на следующий кадр (таймер не тикает — срок просто сдвигается),
## не больше TAIL_SPREAD_MAX кадров подряд
const TAIL_SPREAD_USEC := 2000
const TAIL_SPREAD_MAX := 3
var _tail_skip_mass: int = 0
var _tail_skip_march: int = 0
var tail_spread_n: int = 0
## Стендам: сколько раз суд смыкания пропущен по неизменной подписи строя (tail_core)
var tail_core_skips: int = 0
## Предпаника: сколько держится метка после последнего такта «бьют и на грани», мс; стендам — сколько раз отряды пугались
const PREPANIC_HOLD_MS := 4000
var prepanic_marks: int = 0

func squad_prepanic(sid: int) -> bool:
	var sqv: Variant = squads.get(sid)
	return sqv != null and Unit.game_ms() < int((sqv as Dictionary).get("prepanic_until_ms", 0))

## Поколение личной морали бойцов: растёт, когда её меняет аура реликвии (кэш базы морали отряда)
var morale_epoch: int = 0

func _physics_tail(delta: float) -> void:
	var _tl0: int = Time.get_ticks_usec()
	var _prof: bool = _Opt.profile_physics
	var _t0: int = Time.get_ticks_usec() if _prof else 0
	# Часы хвоста по свипам (sys_meter, qa_bigstand): раскладка «вне тика армии»
	var _sy: bool = _Opt.sys_meter
	var _s0: int = Time.get_ticks_usec() if _sy else 0
	# Спящий (_proc_sleeping) дальний юнит не крутит свой _process и потому сам
	# не заметит, что камера подошла и он снова near_view — например, игрок
	# подводит камеру к стоящему на месте вражескому гарнизону. Реестр дальних
	# мал (только то, что сейчас в MultiMesh), обход раз в FAR_WAKE_CHECK_FRAMES
	# дешёвый и достаточно частый, чтобы не быть заметным
	if army_ticks % FAR_WAKE_CHECK_FRAMES == 0:
		_wake_returned_far_units()
	if _prof: _Opt.prof_add("tail_wake", Time.get_ticks_usec() - _t0); _t0 = Time.get_ticks_usec()
	# Развалившийся строй смыкается сам (см. _sweep_reform). Свой редкий такт,
	# к шардам отношения не имеет: отрядов десятки, а не тысячи
	if _Opt.tail_stub:
		_sweep_food(delta)
		return
	_sweep_reform(delta)
	if _sy: _s0 = _sys_lap("t_reform", _s0)
	# Разорванный отряд в бою: стоящие без дела подтягиваются к своим (ТЗ 04.11.2026)
	_sweep_join_fight(delta)
	if _sy: _s0 = _sys_lap("t_join", _s0)
	if _prof: _Opt.prof_add("tail_reform", Time.get_ticks_usec() - _t0); _t0 = Time.get_ticks_usec()
	# Фаланга в обороне подаётся к врагу ЦЕЛИКОМ (спринт 20, модуль 4.3)
	_sweep_phalanx_press(delta)
	if _sy: _s0 = _sys_lap("t_phalanx", _s0)
	if _prof: _Opt.prof_add("tail_phalanx", Time.get_ticks_usec() - _t0); _t0 = Time.get_ticks_usec()
	# Мораль и паника — тоже вопрос ОТРЯДА (см. _sweep_morale), и такт у них
	# свой, редкий: отрядов десятки
	_sweep_morale(delta)
	if _sy: _s0 = _sys_lap("t_morale", _s0)
	if not _wall_armed.is_empty() or not _wall_restore.is_empty():
		_sweep_wall_charge()
	if _prof: _Opt.prof_add("tail_morale", Time.get_ticks_usec() - _t0); _t0 = Time.get_ticks_usec()
	if _Opt.tail_spread and _tail_skip_mass < TAIL_SPREAD_MAX 			and Time.get_ticks_usec() - _tl0 > TAIL_SPREAD_USEC:
		_tail_skip_mass += 1
		tail_spread_n += 1
	else:
		_tail_skip_mass = 0
		if _Opt.mass_push:
			_sweep_mass(delta)
		if _Opt.clash_fx or _Opt.speech_voice:
			_sweep_clash(delta)
	if _sy: _s0 = _sys_lap("t_mass", _s0)
	_sweep_wall_shuffle(delta)
	_sweep_food(delta)
	if _sy: _s0 = _sys_lap("t_food", _s0)
	# Давление овец: пень и тролли-воры (спринт 18, уточнение владельца)
	_sheep_pressure_t -= delta
	if _sheep_pressure_t <= 0.0:
		_sheep_pressure_t = _GobCfgGM.SHEEP_PRESSURE_CHECK_SEC
		_sheep_pressure_check()
	# Замороженный пень за рекой: игрок на том берегу — порционная разморозка
	_lair_thaw_t -= delta
	if _lair_thaw_t <= 0.0:
		_lair_thaw_t = _GobCfgGM.LAIR_THAW_CHECK_SEC
		_lair_thaw_check()
	if _sy: _s0 = _sys_lap("t_sheep_lair", _s0)
	# Топот марширующих отрядов (см. _sweep_march_audio) — там же и по той же
	# причине: вопрос задаётся ОТРЯДУ, а не бойцу
	if _Opt.tail_spread and _tail_skip_march < TAIL_SPREAD_MAX 			and Time.get_ticks_usec() - _tl0 > TAIL_SPREAD_USEC:
		_tail_skip_march += 1
		tail_spread_n += 1
	else:
		_tail_skip_march = 0
		_sweep_march_audio(delta)
	if _sy: _s0 = _sys_lap("t_march_audio", _s0)
	if _prof: _Opt.prof_add("tail_food_audio", Time.get_ticks_usec() - _t0); _t0 = Time.get_ticks_usec()
	# ── МЕТКИ ПОД НОГАМИ ЖИВУТ В ОТРИСОВОЧНОМ ТИКЕ, А НЕ ЗДЕСЬ ──────────────
	# Кольца, тени и полоски здоровья берут НАРИСОВАННУЮ точку бойца
	# (Unit.draw_position), а она пересчитывается в _process вместе с самим
	# спрайтом. Обновлять их в физическом тике значило бы брать позапрошлое
	# значение — и метка снова разъезжалась бы с картинкой, только уже на
	# другую долю шага. См. _process выше

const FAR_WAKE_CHECK_FRAMES := 15

## Круг часов хвоста: записать отрезок и вернуть новую отметку
func _sys_lap(bucket: String, t0: int) -> int:
	var t1: int = Time.get_ticks_usec()
	_Opt.sys_add(bucket, t1 - t0)
	return t1

# ═══════════════════════════════════════════════════════════════════════════
# ДВИЖЕНИЕ ОТРЯДА МАТРИЦЕЙ (Этап 1)
# ═══════════════════════════════════════════════════════════════════════════
# Отряд, идущий по чистому коридору, держит строй — то есть взаимное
# расположение его бойцов НЕ МЕНЯЕТСЯ. Считать каждому шаг заново незачем:
# двигается один якорь, а боец получает точку как «якорь плюс своё смещение,
# повёрнутое на курс» (см. ArmySoA.advance_matrix).
#
# УСЛОВИЯ ВХОДА проверяются каждый кадр и все сразу:
#   • коридор отряда чист И от стволов, И от чужих (это уже считается раз в
#     CORRIDOR_TTL_MS — см. _recalc_corridor, отдельной работы не добавляется);
#   • все живые в State.MOVING, ни у кого нет цели атаки;
#   • никто не отступает, не бежит и не выходит из боя;
#   • в отряде хватает народу (perf_config.squad_matrix_min).
# Достаточно одному условию отпасть — матрица снимается В ТОТ ЖЕ КАДР, и бойцы
# продолжают обычным путём: состояние, цель и приказ у них на месте, ничего
# восстанавливать не нужно.
#
# ПОЧЕМУ ЭТО НЕ МЕНЯЕТ ПОВЕДЕНИЯ. Отряд и раньше шёл строем: каждому выдавалась
# СВОЯ точка (слот), и он шёл в неё по прямой. Матрица делает ровно то же самое
# — просто считает это один раз на всех. Отличие ровно одно, и оно в плюс:
# строй перестал расползаться по дороге, потому что все идут синхронно.
#
# sid -> {rows, ox/oz (смещения), ax/az (якорь), dx/dz (цель), cx/cz (курс), speed}
var _matrix: Dictionary = {}

## ЗА СКОЛЬКО МЕТРОВ ДО ЦЕЛИ МАТРИЦА СНИМАЕТСЯ. Подход и постановка — самая
## тонкая часть марша: там работают расталкивание, прибытие и доворот, и там же
## отряд встречается с теми, кто уже стоит на месте. Матрица чужих не видит,
## поэтому последние метры отдаются обычному шагу; экономия от неё лежит в
## длинной части марша и от этого не страдает (обоснование — в _matrix_step)
const MATRIX_RELEASE_DIST := 3.0

## Амплитуда рельефа, снятая с Main один раз: внутри матричного шага высота
## считается по колонкам, без вызова наружу на каждого бойца
var _relief_amp: float = 0.0

## Доля сближения нарисованной точки с настоящей за один кадр отрисовки.
## Считает GameManager._process, читает Unit.tick_visual (см. там же)
var vis_lerp_k: float = 1.0
## Какую часть интервала между обновлениями бойца занимает догон. Меньше —
## резче и ближе к правде, больше — плавнее, но с заметным отставанием.
## 0.6 подобрано так, чтобы картинка успевала прийти к следующему шагу
const VIS_SMOOTH_TAU := 0.6
## Последнее значение perf_config.bob_fact, отданное ядру (−1 — ещё не отдавали)
var _bob_fact_sent: int = -1

# ═══════════════════════════════════════════════════════════════════════════
# ОЧЕРЕДЬ ЗАЯВОК НА ШАГ
# ═══════════════════════════════════════════════════════════════════════════
# Боец не ходит за границу языков сам. Он кладёт свою заявку СЮДА — обычной
# записью в Packed-массивы автозагрузки, — а весь список уходит в солвер ОДНИМ
# вызовом после обхода армии.
#
# ЗАЧЕМ. Замер (qa_fx, 3000, фаза контакта): восемьсот заявок в кадр по одному
# переходу границы каждая, ~2.2 мкс за переход — полторы миллисекунды. При этом
# 93 % заявок приходят из ОДНОЙ ветки боя (подтягивание рядов), то есть это не
# разнородная работа, а один и тот же вызов, повторённый восемьсот раз.
#
# Массивы принадлежат GameManager, и пишет в них ЕГО ЖЕ метод — иначе запись
# через чужую ссылку скопировала бы весь Packed-массив на каждый элемент (та же
# ловушка, что описана у FarUnitRenderer.Bucket).
var _stq_row := PackedInt32Array()
var _stq_x := PackedFloat32Array()
var _stq_z := PackedFloat32Array()
var _stq_fl := PackedInt32Array()

# ── ПОЧЕМУ ЗДЕСЬ append, А НЕ ЗАПИСЬ ПО ИНДЕКСУ ────────────────────────────
# Пробовали держать ёмкость с курсором и передавать солверу число записей
# отдельным аргументом — это выглядит дешевле, потому что убирает проверку
# ёмкости с каждого элемента. ЗАМЕР ВЫИГРЫША НЕ ПОКАЗАЛ (qa_mass_battle 6000:
# ветка grid_update 1.03 против 1.05 мкс на вызов, то есть в пределах
# разброса): цена этой ветки — не append, а сам вызов метода автозагрузки и
# сравнения перед ним. Откачено, чтобы не держать усложнение без выгоды

## Подать заявку на шаг. Зовёт Unit._commit_step
func queue_step(row: int, sx: float, sz: float, fl: int) -> void:
	_stq_row.append(row)
	_stq_x.append(sx)
	_stq_z.append(sz)
	_stq_fl.append(fl)

## ── ОЧЕРЕДЬ ПОЗ ─────────────────────────────────────────────────────────────
## Ровно та же причина, что и у очереди шагов: запись позы шла отдельным
## переходом границы на каждого бойца (908 в кадр по 2.14 мкс — 1.9 мс).
## Пропуск неизменившихся поз тут не спасает: в контактном бою подтягиваются
## почти все, то есть поза меняется у всех
var _pq_row := PackedInt32Array()
var _pq_x := PackedFloat32Array()
var _pq_y := PackedFloat32Array()
var _pq_z := PackedFloat32Array()
var _pq_vx := PackedFloat32Array()
var _pq_vz := PackedFloat32Array()
var _pq_st := PackedInt32Array()
var _pq_gate := PackedInt32Array()
## Маска «нужен полный боевой автомат», по строке на бойца. Ноль — пакетный
## проход уже всё за него посчитал (см. ArmyCore.BatchCombat). Отдаётся ОДНИМ
## массивом за кадр: возврат списка объектов стоил дороже, чем экономил
var atk_need := PackedByteArray()
var _pq_eff := PackedFloat32Array()

func queue_pose(row: int, p: Vector3, v: Vector3, state: int,
		gates: int, eff_speed: float) -> void:
	_pq_row.append(row)
	_pq_x.append(p.x)
	_pq_y.append(p.y)
	_pq_z.append(p.z)
	_pq_vx.append(v.x)
	_pq_vz.append(v.z)
	_pq_st.append(state)
	_pq_gate.append(gates)
	_pq_eff.append(eff_speed)

## Отдать накопленные позы солверу. Зовётся ПОСЛЕ обхода армии и ДО пакетного
## шага: иначе позы «на начало кадра» затёрли бы уже посчитанное перемещение
func _flush_poses() -> void:
	if _pq_row.is_empty():
		return
	army.write_pose_batch(_pq_row, _pq_x, _pq_y, _pq_z, _pq_vx, _pq_vz, _pq_st,
		_pq_gate, _pq_eff)
	_pq_row.resize(0)
	_pq_gate.resize(0)
	_pq_eff.resize(0)
	_pq_x.resize(0)
	_pq_y.resize(0)
	_pq_z.resize(0)
	_pq_vx.resize(0)
	_pq_vz.resize(0)
	_pq_st.resize(0)

## Амплитуда рельефа для пакетных проходов. Ноль честно означает и «рельеф
## выключен» — тогда высота везде нулевая, и пересчитывать нечего
func _relief_amp_now() -> float:
	if _relief_amp == 0.0 and main != null:
		_relief_amp = main.RELIEF_AMP if main.TERRAIN_RELIEF else 0.0
	return _relief_amp

func _advance_matrices(delta: float) -> void:
	if not _Opt.squad_matrix or squads.is_empty():
		return
	if _relief_amp == 0.0 and main != null:
		# Ноль здесь честно означает и «рельеф выключен» — тогда пересчёт
		# ничего не стоит и повторная проверка безвредна
		_relief_amp = main.RELIEF_AMP if main.TERRAIN_RELIEF else 0.0
	var min_n: int = _Opt.squad_matrix_min
	for sid in squads:
		var s: int = int(sid)
		var mx: Variant = _matrix.get(s)
		if not _matrix_allowed(s, min_n):
			if mx != null:
				_matrix_release(s)
			continue
		if mx == null:
			mx = _matrix_engage(s)
			if mx == null:
				continue
		_matrix_step(s, mx as Dictionary, delta)

## Годится ли отряд для матрицы прямо сейчас
func _matrix_allowed(sid: int, min_n: int) -> bool:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	# Ответ коридора — тот самый «путь свободен» на уровне отряда
	var row: Variant = _corridors.get(sid)
	if row == null:
		return false
	var r: Array = row
	if not bool(r[1]) or not bool(r[2]):
		return false
	var members: Array = (sq as Dictionary)["members"]
	if members.size() < min_n:
		return false
	var moving := 0
	for m in members:
		# ПРОВЕРКА ЖИВОСТИ ИДЁТ ДО ПРИВЕДЕНИЯ. `m as Unit` на уже освобождённом
		# объекте не даёт null, а бросает «Trying to cast a freed object» — то
		# есть порядок «привести, потом проверить» ловит не всё и печатает
		# ошибку. Обычная смерть чистит состав через remove_from_squad, но
		# queue_free мимо неё (стенды, снос сцены) оставляет в списке мусор
		if not is_instance_valid(m):
			return false
		var u := m as Unit
		if u == null:
			return false
		if u.state == Unit.State.DEAD:
			continue
		# Любой, кто вышел из простого марша, отменяет матрицу для всего отряда
		if u.state != Unit.State.MOVING or u.attack_target != null \
				or u.retreating or u.sprinting or u.garrisoned:
			return false
		if u._soa < 0:
			return false
		moving += 1
	return moving >= min_n

## Собрать матрицу: снять смещения из уже выданных бойцам точек
func _matrix_engage(sid: int):
	var members: Array = (squads[sid] as Dictionary)["members"]
	var rows := PackedInt32Array()
	var live: Array = []
	var mpx: PackedFloat32Array = army.px
	var mpz: PackedFloat32Array = army.pz
	var ax := 0.0
	var az := 0.0
	var dx := 0.0
	var dz := 0.0
	var speed := INF
	for m in members:
		if not is_instance_valid(m):        # см. _matrix_allowed: проверка до приведения
			continue
		var u := m as Unit
		if u == null or u.state != Unit.State.MOVING:
			continue
		var i: int = u._soa
		rows.append(i)
		live.append(u)
		ax += mpx[i]
		az += mpz[i]
		dx += u.move_target.x
		dz += u.move_target.z
		# Отряд идёт со скоростью самого медленного — иначе строй растянется
		var sp: float = u._effective_speed()
		if sp < speed:
			speed = sp
	var n: int = rows.size()
	if n <= 0 or speed <= 0.0 or speed == INF:
		return null
	var inv: float = 1.0 / float(n)
	ax *= inv; az *= inv; dx *= inv; dz *= inv
	var vx: float = dx - ax
	var vz: float = dz - az
	var dist: float = sqrt(vx * vx + vz * vz)
	if dist < 0.05:
		return null                     # уже пришли — матрица не нужна
	var cx: float = vx / dist
	var cz: float = vz / dist
	# Смещения снимаются от ЦЕЛИ, а не от текущей точки: строй, который отряд
	# должен принять, задан именно слотами
	var rxv: float = cz
	var rzv: float = -cx
	for k in range(n):
		var u: Unit = live[k]
		var wx: float = u.move_target.x - dx
		var wz: float = u.move_target.z - dz
		# Мировое смещение в локальную систему строя (обратный поворот)
		army.set_slot(rows[k], wx * rxv + wz * rzv, wx * cx + wz * cz)
		u._matrix_driven = true
		army.set_flag(rows[k], _Army.F_MATRIX_LED, true)
		# Скорость нужна походке: спрайт по ней выбирает walk/idle
		u.velocity = Vector3(cx * speed, 0.0, cz * speed)
		u._facing = Vector3(cx, 0.0, cz)
	var mx := {
		"rows": rows, "live": live,
		"ax": ax, "az": az, "dx": dx, "dz": dz,
		"cx": cx, "cz": cz, "speed": speed,
	}
	_matrix[sid] = mx
	return mx

## Один шаг якоря. Пришли — распускаем матрицу и доводим бойцов штатным путём
func _matrix_step(sid: int, mx: Dictionary, delta: float) -> void:
	var ax: float = mx["ax"]
	var az: float = mx["az"]
	var dx: float = mx["dx"]
	var dz: float = mx["dz"]
	var vx: float = dx - ax
	var vz: float = dz - az
	var dist: float = sqrt(vx * vx + vz * vz)
	var step: float = float(mx["speed"]) * delta
	if dist <= maxf(step, MATRIX_RELEASE_DIST):
		# ПОСЛЕДНИЕ МЕТРЫ ОТРЯД ПРОХОДИТ ПОШТУЧНО — и это не небрежность, а
		# замер. Матрица ведёт отряд жёстким блоком и чужих не видит: если в ту
		# же точку идут ещё несколько отрядов, все они ложатся ровно на свои
		# слоты друг сквозь друга, и разгребать получившуюся кучу приходится
		# расталкиванию уже на месте. qa_settle E2 (шесть отрядов по 40 человек
		# в ОДНУ точку) показал это в чистом виде: 0.0044 м дрожания без
		# матрицы против 0.094 м с ней. Попытка «доводить до самых слотов»
		# сделала хуже — 0.122 м, потому что лечила не ту причину.
		# Отпуская отряд за MATRIX_RELEASE_DIST до цели, мы отдаём подход
		# обычному шагу, где работают и расталкивание, и прибытие, а матрица
		# оставляет себе длинную часть марша — там и лежит вся её экономия
		_matrix_release(sid)
		return
	var inv: float = 1.0 / dist
	mx["ax"] = ax + vx * inv * step
	mx["az"] = az + vz * inv * step
	var rows: PackedInt32Array = mx["rows"]
	# Высота считается ПОУНИТНО внутри advance_matrix по амплитуде рельефа:
	# одна высота на весь отряд вешала фланги над травой (см. там же)
	army.advance_matrix(rows, mx["ax"], mx["az"], 0.0, mx["cx"], mx["cz"],
		_relief_amp)
	army.push_to_nodes(rows)

## Снять матрицу: бойцы возвращаются к своему шагу
func _matrix_release(sid: int) -> void:
	var mx: Variant = _matrix.get(sid)
	if mx == null:
		return
	for u in (mx as Dictionary)["live"]:
		var un := u as Unit
		if un != null and is_instance_valid(un):
			un._matrix_driven = false
			if un._soa >= 0:
				army.set_flag(un._soa, _Army.F_MATRIX_LED, false)
	_matrix.erase(sid)

## Матрица снимается и извне: приказ, гибель, расформирование
func matrix_invalidate(sid: int) -> void:
	if sid > 0:
		_matrix_release(sid)

## Сколько отрядов сейчас идёт матрицей (стенды и отладка)
func matrix_squads() -> int:
	return _matrix.size()

# ─────────────────────────────────────────────────────────────────────────────
# КОРИДОР ОТРЯДА — БАТЧЕВАЯ ПРОВЕРКА ПОМЕХ НА МАРШЕ
#
# Шаг бойца (Unit._move_blocked) обязан ответить на два вопроса: «есть ли рядом
# ствол дерева» и «есть ли рядом чужой строй». Оба ответа стоили по вызову
# наружу НА КАЖДОГО ИДУЩЕГО В КАЖДОМ КАДРЕ — в профиле марша это mb_trunk 2.4
# мкс и mb_enemyblock 2.1-4.0 мкс на бойца, то есть больше трети всего шага.
# При этом отряд из полусотни человек идёт ПЛОТНОЙ КУЧКОЙ: ответы у всех его
# бойцов одинаковые, и пятьдесят раз в кадр спрашивалось одно и то же.
#
# Теперь вопрос задаётся ОДИН РАЗ НА ОТРЯД по его габаритной окружности, а
# ответ РАЗДАЁТСЯ бойцам полями (Unit._clear_trunk / _clear_enemy) — тем же
# приёмом, что и подтягивание хвоста (_push_catch_up). Пустой коридор = боец
# не делает ни одного вызова наружу за весь шаг: только арифметика и запись
# координаты.
#
# ЗАПАС ОБЯЗАТЕЛЕН И СЧИТАЕТСЯ ЧЕСТНО. За время жизни ответа отряд успевает
# пройти speed×TTL, а встречный враг — столько же навстречу. Радиус проверки
# расширен на CORRIDOR_MARGIN, чего с запасом хватает на обе скорости плюс
# радиус блокировки: при TTL 0.2 с и скорости 4 м/с сближение не превышает
# 1.6 м. Ошибка «сказали чисто, а там враг» означала бы проход сквозь строй,
# поэтому запас взят кратным, а не впритык.
# ─────────────────────────────────────────────────────────────────────────────
const CORRIDOR_TTL_MS := 200
const CORRIDOR_SLEEP_TTL_MULT := 2
const CORRIDOR_MARGIN := 8.0

## ── СРОКИ ЖИЗНИ КОРИДОРОВ РАЗВОДЯТСЯ ПО ФАЗЕ ────────────────────────────────
## Замер на 15000 (профиль марша): ветка squad_corridor — 11.9% всего тика при
## 12.0 мс НА ВЫЗОВ. Столько она стоить не может: пересчёт одного отряда — это
## полсотни чтений позиции плюс два запроса к сеткам.
##
## Причина не в цене пересчёта, а в СИНХРОННОСТИ. Отряды рождаются пачкой (бой
## начинается с найма, стенд ставит армию одним кадром), корид оры им заводятся
## в один и тот же миллисекунд, и дальше все триста истекают НА ОДНОМ И ТОМ ЖЕ
## кадре — раз в двенадцать кадров вся работа за эти двенадцать кадров
## сваливается в один. Среднее в 12 мс — это и есть размазанный пик в ~144 мс.
##
## Лечится фазой, а не бюджетом: ПЕРВЫЙ срок отряда берётся случайным в
## пределах [TTL/2, TTL], дальше идёт обычный TTL. Фазы разъезжаются один раз
## и держатся сами; пересчёты равномерно размазаны по кадрам навсегда.
## Первый срок только УКОРАЧИВАЕТСЯ — запас CORRIDOR_MARGIN от этого не тратится.
##
## Бюджет на кадр оставлен вторым рубежом на случай, который фаза не покрывает
## (одновременное рождение сотен отрядов в одном кадре). Отложенный отряд
## доживает несколько лишних кадров на прошлом ответе: при 64 отрядах на кадр
## и трёхстах отрядах задержка не превышает 4 кадров (67 мс), то есть сближение
## не более 0.5 м при запасе в 8 м
const CORRIDOR_BUDGET := 64

## sid -> [время истечения, чисто от стволов, чисто от врагов]
var _corridors: Dictionary = {}

## Во сколько раз растянуты отрядные сроки при нынешней численности армии.
## Снимается раз в кадр в _physics_process (см. perf_config.squad_ttl_scale)
var _ttl_scale: float = 1.0

func _sweep_corridors() -> void:
	if squads.is_empty():
		return
	var now: int = Unit.game_ms()
	var left: int = _corridor_budget()
	# `for sid in squads`, а НЕ `squads.keys()`: keys() копирует весь список
	# ключей в новый Array на каждом кадре — на сотне отрядов это сотня
	# аллокаций в кадр ради обхода, который словарь умеет делать сам.
	# _recalc_corridor трогает только _corridors, сам squads не меняет,
	# поэтому обход по живому словарю здесь безопасен
	for sid in squads:
		var row: Variant = _corridors.get(sid)
		if row != null and now < int((row as Array)[0]):
			continue
		_recalc_corridor(int(sid), now)
		left -= 1
		if left <= 0:
			return

func _recalc_corridor(sid: int, now: int) -> void:
	var sq: Variant = squads.get(sid)
	if sq == null:
		_corridors.erase(sid)
		return
	var members: Array = (sq as Dictionary)["members"]
	# Габариты отряда: центр и самый дальний от него боец. Считаем по
	# фактическим позициям, а не по слотам приказа: отряд может растянуться на
	# марше, и коридор обязан накрывать его целиком.
	#
	# ── ВЕСЬ ОБХОД БОЙЦОВ ЖИВЁТ В ЯДРЕ АРМИИ (ArmySoA.harvest_squad) ────────
	# Он же по дороге кладёт снятые точки в строки, поэтому кто угодно (центры
	# масс, знамёна отрядов, пакетный бой Фазы 3) читает их дальше без единого
	# обращения к узлам. Пересчёт идёт раз в CORRIDOR_TTL_MS на отряд, так что
	# это НЕ покадровая работа: обход бойцов здесь был и до ядра армии.
	#
	# Почему цикл переехал внутрь модуля, а не остался тут: записи в
	# Packed-массивы обязаны идти у владельца (снаружи это копирование всего
	# массива), а константы чужих скриптов в цикле по бойцам — поиск по скрипту
	# на каждого. Обе ловушки в этом проекте уже оплачены однажды.
	#
	# ДАЛЬНОСТЬ ВНИМАНИЯ ОТРЯДА (watch). Ответ «чужих рядом нет» отменяет НЕ
	# ТОЛЬКО блокировку строем (BLOCK_RADIUS, меньше метра), но и оба скана
	# врага — перехват марша и авто-агро. У лучника они смотрят на 20 м,
	# поэтому радиус проверки обязан накрывать самый дальнозоркий взгляд в
	# отряде, иначе отряд «ослепнет» ровно там, где раньше стрелял
	# ── СОСТАВ СОБИРАЕТСЯ ЗДЕСЬ, ГАБАРИТЫ СЧИТАЕТ СОЛВЕР ────────────────────
	# Список живых нужен тут же (_push_corridor раздаёт им ответы), а чтение
	# полей своего же объекта в GDScript стоит копейки. Через границу языков,
	# наоборот, каждое такое чтение — обращение через Variant, и прежний
	# harvest_squad, читавший у каждого бойца три свойства, стоил впятеро
	# дороже всего остального коридора. Границу теперь пересекает ОДИН вызов на
	# отряд, а точки солвер берёт из своих же колонок — их ведёт пакетный шаг
	# ── ПОДВЕТКИ ЗАМЕРЯЮТСЯ ПОРОЗНЬ ────────────────────────────────────────
	# Ветка squad_corridor стоила 0.75 мс кадра одним куском, и по этому числу
	# нельзя было понять, что именно в ней дорого: обход состава, габариты в
	# солвере, поиск стволов, поиск чужих или раздача ответа. Пять пар
	# get_ticks_usec на ОТРЯД (а не на бойца) — это доли процента от самой ветки
	var _cp: bool = _Opt.profile_physics
	var _ct: int
	if _cp: _ct = Time.get_ticks_usec()
	# ── ХВОСТ КОРИДОРА В ЯДРЕ (этап 2, 28.09.2026; perf_config.squad_index_core)
	if _Opt.squad_index_core:
		_recalc_corridor_core(sid, sq, members, now, _cp, _ct)
		return
	# ── СПИСОК ЖИВЫХ ПЕРЕИСПОЛЬЗУЕТСЯ, А НЕ СОБИРАЕТСЯ ЗАНОВО ──────────────
	# Два массива на отряд каждые 200 мс — это две аллокации и обход состава;
	# замер (qa_fps, 4000 юнитов) дал 29 мкс на отряд, 0.33 мс кадра только на
	# сборку. Массивы держатся при отряде и ЧИСТЯТСЯ, а не создаются: у
	# Array.clear() ёмкость сохраняется, то есть повторная сборка идёт без
	# выделения памяти. Валидность при этом проверяется КАЖДЫЙ раз, как и
	# раньше, — кэшируется контейнер, а не его содержимое
	var live: Array = sq.get("live_cache", [])
	var rows: PackedInt32Array = sq.get("rows_cache", PackedInt32Array())
	live.clear()
	rows.clear()
	var dead_st: int = Unit.State.DEAD
	var pending := false          # боец ещё без строки — ответ ему не раздать
	for m in members:
		if not is_instance_valid(m):
			continue
		var mu := m as Unit
		if mu == null or mu.state == dead_st:
			continue
		if mu._soa < 0:
			pending = true
			continue
		live.append(mu)
		rows.append(mu._soa)
	(sq as Dictionary)["live_cache"] = live
	(sq as Dictionary)["rows_cache"] = rows
	if _cp: _Opt.prof_add("cor_harvest", Time.get_ticks_usec() - _ct)
	if _cp: _ct = Time.get_ticks_usec()
	# ── ГАБАРИТЫ, СТВОЛЫ И ЧУЖИЕ — ОДНИМ ВЫЗОВОМ ЯДРА (BigStand-5, этап 2) ──
	# Было три перехода границы (squad_bounds → Godot-массив с финализатором,
	# trunk_near, unit_grid.enemy_near через фасад сетки); стволы ищутся в
	# far + CORRIDOR_MARGIN от центра, чужие — ещё и на дальность внимания.
	# Формулы те же, ответ — плоский PackedFloat32Array
	var box: PackedFloat32Array
	if _Opt.squad_core_recalc:
		box = army.squad_corridor(rows,
			dead_st, Unit.AGGRO_RADIUS, Unit.INTERCEPT_MARGIN, CORRIDOR_MARGIN)
	else:
		# Прежний путь (A/B по ручке): три перехода границы порознь
		var lb: Array = army.squad_bounds(rows,
			dead_st, Unit.AGGRO_RADIUS, Unit.INTERCEPT_MARGIN)
		box = PackedFloat32Array([float(lb[0]), float(lb[1]), float(lb[2]),
			float(lb[3]), float(lb[4]), float(lb[5]), 1.0, 1.0])
		if int(lb[0]) > 0:
			var lr: float = float(lb[3]) + CORRIDOR_MARGIN
			box[6] = 0.0 if trunk_near(float(lb[1]), float(lb[2]), lr) else 1.0
			box[7] = 0.0 if unit_grid.enemy_near(Vector3(float(lb[1]), 0.0, float(lb[2])),
				int(lb[5]), lr + float(lb[4])) else 1.0
	if _cp: _Opt.prof_add("cor_core", Time.get_ticks_usec() - _ct)
	var n: int = int(box[0])
	if n == 0:
		_corridors.erase(sid)
		return
	var cx: float = box[1]
	var cz: float = box[2]
	var far: float = box[3]
	var clear_trunk: bool = box[6] > 0.5
	var clear_enemy: bool = box[7] > 0.5
	# ПЕРВЫЙ СРОК — УКОРОЧЕННЫЙ И СВОЙ У КАЖДОГО ОТРЯДА (см. шапку выше про
	# синхронность). Дальше отряд живёт обычным TTL, и разведённые фазы держатся
	# сами. Смещение берётся ОТ НОМЕРА ОТРЯДА, а не случайным: одинаковый прогон
	# стенда обязан давать одинаковые числа
	# Разброс берётся на ВЕСЬ TTL, а не на его половину: половина покрывает лишь
	# шесть кадров из двенадцати, и триста отрядов всё равно ложились по полсотни
	# на кадр (замер: ветка squad_corridor осталась 4.9% при 5.0 мс на вызов).
	# На полном окне те же триста расходятся по двадцать пять на кадр
	# ── СРОК РАСТЯГИВАЕТСЯ НА БОЛЬШОЙ АРМИИ (см. perf_config.squad_ttl_scale) ─
	# Множитель снимается ОДИН РАЗ ЗА КАДР в _physics_process, а не здесь: это
	# вызов через границу скриптов, а сюда заходят десятки отрядов в кадр
	var ttl: int = int(CORRIDOR_TTL_MS * _ttl_scale)
	# СПЯЩИЙ ПО ФИЗИКЕ ОТРЯД БЕЗ ЧУЖИХ РЯДОМ — ВДВОЕ РЕЖЕ (аудит 19.09.2026):
	# коридор ему нужен только чтобы заметить подошедшего, а такт агро у
	# проснувшегося и так 0.5-2 с; тысяча стоящих у пня — 100 отрядов по
	# 67 мкс пять раз в секунду впустую
	if clear_enemy and bool(sq.get("phys_sleepers", false)):
		ttl *= CORRIDOR_SLEEP_TTL_MULT
	var prev_dl: int = 0
	if not _corridors.has(sid):
		ttl = 1 + (sid * 37) % ttl
	else:
		prev_dl = int((_corridors[sid] as Array)[0])
	# Своя добавка к сроку у каждого отряда: периоды разные, и отряды, чьи
	# сроки однажды совпали (лаг, спавн волны), расходятся по фазе сами.
	# Срок — от ПРОШЛОГО срока (см. _deadline_next): провал кадра фазы не сжимает
	_corridors[sid] = [_deadline_next(prev_dl, now, ttl, sid, 7), clear_trunk, clear_enemy]
	if _cp: _ct = Time.get_ticks_usec()
	# Ответ раздаётся составу только когда он сменился или сменился состав
	# (BigStand-5, этап 4): два поля у каждого бойца каждый пересчёт при
	# неизменном ответе — впустую. Признак cor_dirty ставит add_to_squad;
	# боец без строки (pending) держит его до своего первого тика
	if bool(sq.get("cor_dirty", true)) or bool(sq.get("cor_ct", false)) != clear_trunk \
			or bool(sq.get("cor_ce", false)) != clear_enemy:
		_push_corridor(live, clear_trunk, clear_enemy)
		sq["cor_ct"] = clear_trunk
		sq["cor_ce"] = clear_enemy
		sq["cor_dirty"] = pending
	if _cp: _Opt.prof_add("cor_push", Time.get_ticks_usec() - _ct)
	# ── РЯДЫ ФАЛАНГИ СЧИТАЮТСЯ ЗДЕСЬ ЖЕ, ОДНИМ ВЫЗОВОМ НА ОТРЯД ────────────
	# Состав и строки уже собраны выше — ровно то, что нужно SquadRanks, и
	# ни одной лишней итерации. Персональный allies_ahead стоил 0.96 мс кадра
	# на четырёх тысячах (112 вызовов по 8.6 мкс), причём дорога была не
	# работа, а путь наружу: два прыжка по GDScript и переход границы НА
	# КАЖДОГО бойца. Такт совпадает: коридор пересчитывается раз в 200 мс,
	# ряд требовался раз в 250 мс (Unit.RANK_RECHECK)
	if _cp: _ct = Time.get_ticks_usec()
	_push_squad_ranks(sid, live, dead_st, rows)
	if _cp: _Opt.prof_add("cor_ranks", Time.get_ticks_usec() - _ct)
	# СПЛОЧЁННОСТЬ: габарит отряда солвер уже посчитал (box[3] — самый дальний
	# от центра), поэтому в обычном случае это ОДНО СРАВНЕНИЕ и ни одного
	# лишнего обхода бойцов
	if _cp: _ct = Time.get_ticks_usec()
	# ЦЕНТР ОТРЯДА КЛАДЁТСЯ В КЭШ. Он уже посчитан солвером, и бойцу он нужен,
	# чтобы не убегать за целью из зоны своего отряда (см. Unit.squad_zone_far).
	# Считать его на бойца означало бы обход состава на каждого
	_squad_centre[sid] = Vector2(cx, cz)
	if _Opt.tail_join:
		_tail_join(sid, live, now)
	if far > _cohesion_limit(sid):
		_cohesion_guard(sid, live, cx, cz, now)
	if _march_pace_need(sq, live.size(), far):
		_march_pace(sid, sq, live, cx, cz, far)
	if _cp: _Opt.prof_add("cor_cohesion", Time.get_ticks_usec() - _ct)
	if _Opt.squad_phys_sleep:
		if _cp: _ct = Time.get_ticks_usec()
		_squad_sleep_decide(sid, live, clear_enemy)
		if _cp: _Opt.prof_add("cor_sleep", Time.get_ticks_usec() - _ct)

## ── ПЕРЕСЧЁТ КОРИДОРА ПО ИНДЕКСУ ЯДРА (этап 2, 28.09.2026) ───────────────────
## Один вызов SquadRecalc: состав по списку строк отряда, габариты, стволы,
## чужие, ряды в колонку (наружу — изменившиеся), спящие и кандидаты на сон.
## В GDScript остаются: направление рядов (словари отряда), раздача
## `_clear_*` при смене ответа, запись `_live_rank` изменившимся, подзыв
## сплочённости (приказы) и само решение о сне (поля бойца)
func _recalc_corridor_core(sid: int, sq: Dictionary, members: Array, now: int,
		_cp: bool, _ct: int) -> void:
	var dead_st: int = Unit.State.DEAD
	# Направление рядов — как в _push_squad_ranks: враг отряда в бою, иначе курс
	var dir: Vector3 = squad_enemy_dir(sid)
	if not (dir.length_squared() > 1e-6 and squad_in_combat(sid)):
		var course: Vector3 = squad_course(sid)
		if course.length_squared() > 1e-6:
			dir = course
	var do_ranks: bool = dir.length_squared() >= 1e-6
	if _cp: _Opt.prof_add("cor_harvest", Time.get_ticks_usec() - _ct)
	if _cp: _ct = Time.get_ticks_usec()
	var box: PackedFloat32Array = army.squad_recalc(sid, dead_st, Unit.State.IDLE,
		Unit.AGGRO_RADIUS, Unit.INTERCEPT_MARGIN, CORRIDOR_MARGIN,
		dir, Unit.FILE_LOOK_AHEAD, Unit.FILE_HALF_WIDTH, do_ranks, _Opt.squad_phys_sleep)
	if _cp: _Opt.prof_add("cor_core", Time.get_ticks_usec() - _ct)
	var n: int = int(box[0])
	if n == 0:
		_corridors.erase(sid)
		return
	var cx: float = box[1]
	var cz: float = box[2]
	var far: float = box[3]
	var clear_trunk: bool = box[6] > 0.5
	var clear_enemy: bool = box[7] > 0.5
	var n_rows: int = int(box[8])
	var n_chg: int = int(box[9])
	var n_asleep: int = int(box[10])
	var n_cand: int = int(box[11])
	var o_rows: int = _Army.SQR_HEAD
	var o_chg: int = o_rows + n_rows
	var o_asleep: int = o_chg + n_chg * 2
	var o_cand: int = o_asleep + n_asleep
	# Боец без строки ещё не в индексе — раздача ответа ему отложена (cor_dirty)
	var pending: bool = members.size() > n_rows
	var ttl: int = int(CORRIDOR_TTL_MS * _ttl_scale)
	if clear_enemy and bool(sq.get("phys_sleepers", false)):
		ttl *= CORRIDOR_SLEEP_TTL_MULT
	var prev_dl: int = 0
	if not _corridors.has(sid):
		ttl = 1 + (sid * 37) % ttl
	else:
		prev_dl = int((_corridors[sid] as Array)[0])
	_corridors[sid] = [_deadline_next(prev_dl, now, ttl, sid, 7), clear_trunk, clear_enemy]
	if _cp: _ct = Time.get_ticks_usec()
	var cap: int = _row_units.size()
	if bool(sq.get("cor_dirty", true)) or bool(sq.get("cor_ct", false)) != clear_trunk \
			or bool(sq.get("cor_ce", false)) != clear_enemy:
		for k in range(o_rows, o_rows + n_rows):
			var r: int = int(box[k])
			if r < cap:
				var u = _row_units[r]
				if u != null:
					u._clear_trunk = clear_trunk
					u._clear_enemy = clear_enemy
		sq["cor_ct"] = clear_trunk
		sq["cor_ce"] = clear_enemy
		sq["cor_dirty"] = pending
	if _cp: _Opt.prof_add("cor_push", Time.get_ticks_usec() - _ct)
	# ── РЯДЫ: поле пишется только изменившимся, отряд помечен «ряд свежий» ──
	if _cp: _ct = Time.get_ticks_usec()
	if do_ranks:
		sq["rank_ms"] = now
		for k in range(n_chg):
			var r2: int = int(box[o_chg + k * 2])
			if r2 >= cap:
				continue
			var u3 = _row_units[r2]
			if u3 == null:
				continue
			var rk_prev: int = u3._live_rank
			u3._live_rank = int(box[o_chg + k * 2 + 1])
			if u3._vis_quiet and (not _Opt.vis_wake_lite or u3._rank_look_differs(rk_prev, u3._live_rank)):
				u3.mark_pose_dirty(8)
	if _cp: _Opt.prof_add("cor_ranks", Time.get_ticks_usec() - _ct)
	if _cp: _ct = Time.get_ticks_usec()
	_squad_centre[sid] = Vector2(cx, cz)
	# Праздные бойцы дерущегося отряда — к цели товарищей (tail_join): список
	# узлов собирается раз в TAIL_JOIN_CD_MS и только у отряда в бою
	if _Opt.tail_join:
		var tj: Variant = _tail_join_at.get(sid)
		if (tj == null or int(tj) <= now) and squad_in_combat(sid):
			var live_t: Array = []
			for kt in range(o_rows, o_rows + n_rows):
				var rt: int = int(box[kt])
				if rt < cap and _row_units[rt] != null:
					live_t.append(_row_units[rt])
			_tail_join(sid, live_t, now)
	var need_pace: bool = _march_pace_need(sq, n, far)
	if far > _cohesion_limit(sid) or need_pace:
		# Подзыв — редкий; список узлов собирается только здесь
		var live: Array = []
		for k in range(o_rows, o_rows + n_rows):
			var r3: int = int(box[k])
			if r3 < cap and _row_units[r3] != null:
				live.append(_row_units[r3])
		if far > _cohesion_limit(sid):
			_cohesion_guard(sid, live, cx, cz, now)
		if need_pace:
			_march_pace(sid, sq, live, cx, cz, far)
	if _cp: _Opt.prof_add("cor_cohesion", Time.get_ticks_usec() - _ct)
	if _Opt.squad_phys_sleep:
		if _cp: _ct = Time.get_ticks_usec()
		_squad_sleep_decide_rows(sid, sq, box, o_asleep, n_asleep, o_cand, n_cand, clear_enemy)
		if _cp: _Opt.prof_add("cor_sleep", Time.get_ticks_usec() - _ct)

## Сон физики по предотбору ядра: будить только спящих, усыплять только
## кандидатов (покой, без цели, тик включён, род вправе спать); остальные
## условия — поля бойца (паника, приказ, ход, ожидание марша) — проверяются здесь
func _squad_sleep_decide_rows(sid: int, sq: Dictionary, box: PackedFloat32Array,
		o_asleep: int, n_asleep: int, o_cand: int, n_cand: int, clear_enemy: bool) -> void:
	var cap: int = _row_units.size()
	if not clear_enemy or squad_in_combat(sid) or squad_panicked(sid):
		if n_asleep > 0 or bool(sq.get("phys_sleepers", false)):
			for k in range(o_asleep, o_asleep + n_asleep):
				var r: int = int(box[k])
				if r < cap and _row_units[r] != null:
					(_row_units[r] as Unit).wake_physics()
			sq["phys_sleepers"] = false
		return
	var any_slept: bool = n_asleep > 0
	for k in range(o_cand, o_cand + n_cand):
		var r2: int = int(box[k])
		if r2 >= cap:
			continue
		var u = _row_units[r2]
		if u == null:
			continue
		if u._phys_asleep or not u.tick_on:
			continue
		# ── СОСТОЯНИЕ — ЖИВОЕ, А НЕ ИЗ ЯДРА (разбор партии 27.10.2026) ─────
		# Ядро отбирает кандидатов по СВОЕЙ копии состояния, а она пишется
		# тиком бойца (шарды — до трёх кадров запаздывания). Свежий приказ ИИ
		# уже перевёл бойца в MOVING, ядро ещё видит IDLE, сдвинуться он не
		# успел — и засыпал посреди хода, «бегом на месте», пока к отряду не
		# подойдёт враг (зонд stuck_running: четыре отряда копейщиков красных,
		# 30-43 из 60 по 500 с, ни одного вызволения — тика не было). Путь без
		# ядра (_squad_sleep_decide) это условие проверял всегда
		if _Opt.sleep_live_state and u.state != Unit.State.IDLE:
			continue
		if u.attack_target != null or u.retreating or u._panicked or u.player_order_active() \
				or u.moved_recently() or u._march_pending or not u.may_sleep_physics():
			continue
		u.sleep_physics()
		any_slept = any_slept or u._phys_asleep
	if any_slept:
		sq["phys_sleepers"] = true

## Отряду недавно посчитали ряды пакетом (SquadRecalc): личный скан не нужен
func squad_rank_fresh(sid: int) -> bool:
	if sid <= 0:
		return false
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	var ms: Variant = (sq as Dictionary).get("rank_ms")
	return ms != null and Unit.now_ms - int(ms) < CORRIDOR_TTL_MS * 2

## ── СОН СТОЯЩЕГО ОТРЯДА ПО ФИЗИКЕ (BigStand, этап 3; разбор — Unit) ────────
## Зовётся из пересчёта коридора (раз в CORRIDOR_TTL_MS на отряд): состав и
## ответ «чужих нет» уже собраны, второго обхода не нужно. Чужие в округе,
## бой или паника — будим ВСЕХ спящих отряда; тихо — усыпляем тех, кто в
## покое: без цели, приказа игрока, отхода, не сдвинувшийся за окно замера и
## чей род войск спать вправе. Решение поштучное: бойца, разбуженного событием
## (стрела издалека), сон догонит на следующем такте, а не никогда
func _squad_sleep_decide(sid: int, live: Array, clear_enemy: bool) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	if not clear_enemy or squad_in_combat(sid) or squad_panicked(sid):
		# Будить некого — обход состава не нужен (BigStand-5, этап 4: у
		# дерущегося отряда этот цикл шёл каждый пересчёт впустую)
		if bool(sq.get("phys_sleepers", false)):
			for m in live:
				(m as Unit).wake_physics()
			sq["phys_sleepers"] = false
		return
	var idle_st: int = Unit.State.IDLE
	var any_slept := false
	for m in live:
		var u := m as Unit
		if u._phys_asleep:
			any_slept = true
			continue
		if not u.tick_on:
			continue
		if u.state != idle_st or u.attack_target != null or u.retreating \
				or u._panicked or u.player_order_active() or u.moved_recently() \
				or u._march_pending or not u.may_sleep_physics():
			continue
		u.sleep_physics()
		any_slept = any_slept or u._phys_asleep
	if any_slept:
		sq["phys_sleepers"] = true

## ── РЯД КАЖДОГО БОЙЦА ФАЛАНГИ — ОДНИМ СКАНОМ НА ОТРЯД ──────────────────────
## Шеренга обязана смотреть в одну сторону (см. Unit._phalanx_dir), поэтому
## направление одно на всех, а строки уходят в солвер пачкой.
##
## КТО ВЫПАДАЕТ ИЗ ПАЧКИ. Только тот, у кого собственное направление разошлось
## с общим больше чем на несколько градусов: у него нет курса отряда и он
## смотрит на своего врага. Такой боец считает ряд сам, прежним путём — веток
## поведения не прибавилось, прибавилась только пачка для общего случая
func _push_squad_ranks(sid: int, live: Array, dead_st: int,
		rows: PackedInt32Array = PackedInt32Array()) -> void:
	if live.is_empty():
		return
	# ── НАПРАВЛЕНИЕ СНИМАЕТСЯ ОДИН РАЗ НА ОТРЯД, А НЕ У КАЖДОГО БОЙЦА ──────
	# Первая версия спрашивала _phalanx_dir() у каждого члена (и дважды: в
	# поиске ведущего и в фильтре) — а он ходит в этот же автозагрузочный
	# словарь. Полторы сотни межобъектных обращений на отряд съели весь
	# выигрыш и сверх того: замер показал 107 мкс на отряд и ветку
	# squad_corridor 0.78 → 2.19 мс. Здесь те же два обращения, но на ВЕСЬ
	# отряд, и порядок источников тот же, что у Unit._phalanx_dir
	var dir: Vector3 = squad_enemy_dir(sid)
	if not (dir.length_squared() > 1e-6 and squad_in_combat(sid)):
		var course: Vector3 = squad_course(sid)
		if course.length_squared() > 1e-6:
			dir = course
	if dir.length_squared() < 1e-6:
		# У отряда нет ни курса, ни общего врага: у каждого бойца своё
		# направление, и пачкой их не посчитать. Считают сами, прежним путём
		return
	# ── РЯД СЧИТАЕТСЯ ВСЕМУ ОТРЯДУ, А НЕ ТОЛЬКО ОБОРОНЕ ────────────────────
	# ЗДЕСЬ СТОЯЛ ФИЛЬТР `not u2._stance_holds_ground()`, и он был корнем
	# жалобы «копейщики идут в атаку с копьями строго вверх». Кого считать
	# передовым, знает `_live_rank`; вне стойки ЗАЩИТА его не считал НИКТО, и
	# он оставался нулевым у всех. Первая попытка опустить копья по признаку
	# «отряд в бою» на этом и провалилась: гистерезис по ряду пропустил
	# поголовно, и древко опустили 19 из 20 (замер qa_formation D1).
	#
	# СНЯТИЕ ФИЛЬТРА НИЧЕГО НЕ СТОИТ: это ПАКЕТНЫЙ путь — один вызов солвера
	# на отряд по уже собранному составу. Дорог был личный allies_ahead (8.3
	# мкс на бойца, и почти всё — дорога наружу), а он остаётся ровно там, где
	# и был: в фаланге, по таймеру. Здесь просто удлиняется массив строк.
	#
	# Условие «есть куда смотреть» выше не тронуто: отряд без курса и без
	# общего врага по-прежнему пропускается целиком — ряды у него не от чего
	# отсчитывать
	# ── СТРОКИ ПРИХОДЯТ ОТ КОРИДОРА, А НЕ СОБИРАЮТСЯ ЗАНОВО (этап 2) ─────
	# live уже без павших и без бойцов без строки (см. _recalc_corridor), и
	# rows выровнен с ним поэлементно; два массива на отряд раз в 200 мс
	# здесь собирались впустую. Вызов без rows собирает их сам, как раньше
	var sub: PackedInt32Array = rows
	var subu: Array = live
	if sub.size() != live.size():
		sub = PackedInt32Array()
		subu = []
		for m in live:
			var u2: Unit = m
			if u2.state == dead_st or u2._soa < 0:
				continue
			sub.append(u2._soa)
			subu.append(u2)
	if sub.is_empty():
		return
	var ranks: PackedInt32Array = unit_grid.squad_ranks(sub, dir,
		Unit.FILE_LOOK_AHEAD, Unit.FILE_HALF_WIDTH)
	if ranks.size() != subu.size():
		return
	for i in range(subu.size()):
		var u3: Unit = subu[i]
		if u3._live_rank != ranks[i]:
			var rk_prev2: int = u3._live_rank
			u3._live_rank = ranks[i]
			# Ряд меняет ленту только у копейщика (копьё в первом ряду) — см.
			# perf_config.vis_wake_lite: замер VisAb 750-1130 пробуждений/с
			if u3._vis_quiet and (not _Opt.vis_wake_lite or u3._rank_look_differs(rk_prev2, u3._live_rank)):
				u3.mark_pose_dirty(8)
		u3._rank_fresh = true

## ── ЖЁСТКАЯ СПЛОЧЁННОСТЬ ОТРЯДА ─────────────────────────────────────────────
##
## ЗАЧЕМ. Отряд рассыпался на изолированные кучки и больше никогда не собирался:
## смыкание рядов (squad_close_ranks) отказывается работать, пока отряд в бою,
## а «в бою» — это состояние ОТРЯДА, и пока хоть один боец рубится, отставшие на
## другом конце поля стоят вечно. На скриншотах владельца это два-три мечника
## поодиночке в чистом поле и знамя отряда где-то между ними.
##
## КАК. Это НЕ сила и не поле — это разовый ПРИКАЗ на возврат, редкий и с
## остыванием, ровно в том же ключе, что и смыкание рядов. Отряд подзывает
## только тех, кто (а) действительно оторвался, (б) ничем не занят: не дерётся,
## не бежит, не отходит, не выполняет приказ игрока (замок цели) и не работает.
## Занятого бойца не трогаем — иначе приказ на возврат отменил бы его бой и
## получилась бы та самая «пляска», от которой лечит squad_in_combat.
##
## Цена: обход состава раз в SQUAD_COHESION_COOLDOWN_MS на отряд И ТОЛЬКО ЕСЛИ
## отряд действительно растянут сверх нормы.
## ПРЕДЕЛ РАЗЛЁТА ДЛЯ ЭТОГО ОТРЯДА. Базовое число из конфига — но если игрок
## сам растянул отряд в длинную шеренгу (ПКМ с протяжкой), его собственная
## разметка шире, и подзывать по базовому числу означало бы ломать заказанное
## им построение каждые две с половиной секунды. Берём наибольшее из двух
func _cohesion_limit(sid: int) -> float:
	var base: float = _UCfg.SQUAD_COHESION_DIST
	var sq: Variant = squads.get(sid)
	if sq == null:
		return base
	var slots: Array = (sq as Dictionary).get("slots", [])
	if slots.is_empty():
		return base
	var ax := 0.0
	var az := 0.0
	for sl in slots:
		var v: Vector3 = sl
		ax += v.x
		az += v.z
	ax /= float(slots.size())
	az /= float(slots.size())
	var r2 := 0.0
	for sl in slots:
		var v2: Vector3 = sl
		var d2: float = (v2.x - ax) * (v2.x - ax) + (v2.z - az) * (v2.z - az)
		if d2 > r2:
			r2 = d2
	# Запас: боец, идущий на свой слот, ещё не дошёл до него
	return maxf(base, sqrt(r2) + CORRIDOR_MARGIN)

## ── ПРАЗДНЫЙ БОЕЦ ДЕРУЩЕГОСЯ ОТРЯДА БЕРЁТ ЦЕЛЬ ТОВАРИЩЕЙ (ТЗ 28.11.2026,
## письмо 2, п. 2; ручка tail_join) ── Зонд qa_tail: мечники бьют копейщиков,
## а 5-6 бойцов стоят в покое без цели в 8-10 м за линией — цель потеряна,
## авто-агро видит только AGGRO_RADIUS, подзыв молчит (они в зоне отряда),
## смыкание в бою запрещено. Раз в TAIL_JOIN_CD_MS отряду: стоящий без цели и
## приказа (не «Защита», не замок, не отход) получает ближайшую из целей
## товарищей, если она не дальше TAIL_JOIN_MAX_M
const TAIL_JOIN_CD_MS := 1000
const TAIL_JOIN_MAX_M := 14.0
const TAIL_JOIN_TARGETS := 6
var _tail_join_at: Dictionary = {}
var tail_joins: int = 0
func _tail_join(sid: int, live: Array, now: int) -> void:
	var due: Variant = _tail_join_at.get(sid)
	if due != null and int(due) > now:
		return
	_tail_join_at[sid] = now + TAIL_JOIN_CD_MS
	if live.size() < 2:
		return
	var idle_st: int = Unit.State.IDLE
	var atk_st: int = Unit.State.ATTACKING
	var foes: Array = []
	var has_idle := false
	var n_atk := 0
	for m in live:
		var u := m as Unit
		if u == null:
			continue
		if u.state == idle_st:
			has_idle = true
		elif u.state == atk_st:
			n_atk += 1
			# Цели — только у дерущихся ПО ПРИКАЗУ (замок игрока, приказ ИИ,
			# [A]) и не бегущие: стоящий на постах отряд, которого дразнят
			# издали, с мест не срывается (qa_squad_leash_test C/E)
			if foes.size() >= TAIL_JOIN_TARGETS or not (u._attack_is_forced or u.target_lock):
				continue
			var t = u.attack_target
			if t != null and is_instance_valid(t) and t is Unit and not (t as Unit).is_dead() and not (t as Unit).garrisoned 					and not (t as Unit)._panicked and not (t as Unit).retreating and not foes.has(t):
				foes.append(t)
	# Отряд дерётся большей частью — иначе это не «хвост», а одиночные стычки
	if not has_idle or foes.is_empty() or n_atk * 2 < live.size():
		return
	var max2: float = TAIL_JOIN_MAX_M * TAIL_JOIN_MAX_M
	for m2 in live:
		var w := m2 as Unit
		if w == null or w.state != idle_st or w.attack_damage <= 0.0:
			continue
		if w.target_lock or w.retreating or w.garrisoned or w.dormant or w._panicked or w.player_order_active() or w._stance_holds_ground():
			continue
		var wp: Vector3 = w.position if w._local_xform else w.global_position
		var best: Unit = null
		var bd: float = max2
		for f in foes:
			var fu := f as Unit
			var fp: Vector3 = fu.position if fu._local_xform else fu.global_position
			var d2: float = (fp.x - wp.x) * (fp.x - wp.x) + (fp.z - wp.z) * (fp.z - wp.z)
			if d2 < bd:
				bd = d2
				best = fu
		if best == null:
			continue
		var pc0: String = probes.ctx
		probes.ctx = "tail_join"
		# Обычная цель авто-агро, НЕ приказная: поводок погони и зона отряда
		# действуют (qa_squad_leash_test C — за кайтящим гноллом уходили двое)
		w.command_attack(best, false)
		probes.ctx = pc0
		tail_joins += 1

## ── ТЕМП КОЛОННЫ НА ОБЫЧНОМ МАРШЕ (ТЗ 30.11.2026, ручка march_pace) ─────────
## Партия 29.11: отряд игрока, тронувшийся рассыпухой (после боя, лазарета,
## выхода из крепости), шёл кусками по 3-30 бойцов в 9-30 м друг от друга ДО
## КОНЦА марша — все идут с одной скоростью, и разрыв не закрывается (мечники
## 527: шесть зондов squad_split подряд на 200 м пути). У [A] это уже лечит
## темп колонны командира (SquadCommander._keep_column); здесь — тот же приём
## для обычного хода: бойцы раскладываются по оси «центр → посты», ищется
## наибольший просвет; шире MARCH_PACE_GAP — впереди него идут на
## MARCH_PACE_SLOW, позади — на MARCH_PACE_FAST. Темп ставится полем бойца с
## TTL (Unit.PACE_TTL_MS) — сирот нет. Опрос — с пересчётом коридора (раз в
## ~200 мс на отряд) и ТОЛЬКО у растянутого отряда (габарит ядра box[3])
const MARCH_PACE_SLACK := 4.0     # м сверх радиуса плотного строя
const MARCH_PACE_GAP := 3.0       # просвет вдоль хода, м
const MARCH_PACE_SLOW := 0.7
const MARCH_PACE_FAST := 1.3
const MARCH_PACE_NEAR := 3.0      # центр ближе к постам — темп снят (подтягивает catch_up)
var march_paced: int = 0          # стендам: сколько раз отряд получил темп

func _march_pace_need(sq: Dictionary, n: int, far: float) -> bool:
	if not _Opt.march_pace or n < 2:
		return false
	if bool(sq.get("mpace", false)):
		return true
	if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER:
		return false
	return far > sqrt(float(n)) * 0.8 + MARCH_PACE_SLACK

func _march_pace(sid: int, sq: Dictionary, live: Array, cx: float, cz: float, far: float) -> void:
	var mv_st: int = Unit.State.MOVING
	# Под [A] темп ведёт командир (SquadCommander._keep_column) — не трогаем
	if _am_active(sid):
		sq["mpace"] = false
		return
	var on: bool = far > sqrt(float(live.size())) * 0.8 + MARCH_PACE_SLACK \
		and not squad_in_combat(sid)
	# Ось хода: центр → средний пост ИДУЩИХ
	var px := 0.0
	var pz := 0.0
	var nm := 0
	if on:
		for m in live:
			var u := m as Unit
			if u != null and u.state == mv_st and not u.retreating and not u._panicked:
				px += u.post_pos.x
				pz += u.post_pos.z
				nm += 1
	var ax := 0.0
	var az := 0.0
	if nm >= 2:
		ax = px / float(nm) - cx
		az = pz / float(nm) - cz
		var dl: float = sqrt(ax * ax + az * az)
		if dl < MARCH_PACE_NEAR:
			nm = 0
		else:
			ax /= dl
			az /= dl
	var gap := 0.0
	var split := INF
	var along := PackedFloat32Array()
	if nm >= 2:
		along.resize(live.size())
		var vals := PackedFloat32Array()
		for i in range(live.size()):
			var u2 := live[i] as Unit
			var p: Vector3 = u2.position if u2._local_xform else u2.global_position
			along[i] = (p.x - cx) * ax + (p.z - cz) * az
			if u2.state == mv_st:
				vals.append(along[i])
		vals.sort()
		for k in range(1, vals.size()):
			var g: float = vals[k] - vals[k - 1]
			if g > gap:
				gap = g
				split = vals[k]
	var paced: bool = nm >= 2 and gap > MARCH_PACE_GAP
	var now_r: int = Unit.game_ms()
	for i2 in range(live.size()):
		var un := live[i2] as Unit
		if un == null:
			continue
		var want := 1.0
		if paced and un.state == mv_st and not un.retreating and not un._panicked:
			want = MARCH_PACE_SLOW if along[i2] >= split else MARCH_PACE_FAST
		if un.pace_mult != want:
			un.pace_mult = want
			un._march_release()   # ядро ведёт марш со снятой скоростью — пересчитать
		un._pace_until_ms = (now_r + Unit.PACE_TTL_MS) if want != 1.0 else 0
	if paced and not bool(sq.get("mpace", false)):
		march_paced += 1
	sq["mpace"] = paced

func _cohesion_guard(sid: int, live: Array, cx: float, cz: float, now: int) -> void:
	if int(_cohesion_last.get(sid, 0)) > now:
		return
	var strict: bool = _Opt.cohesion_strict
	_cohesion_last[sid] = now + (_UCfg.COHESION_STRICT_CD_MS if strict else _UCfg.SQUAD_COHESION_COOLDOWN_MS)
	var lim: float = _cohesion_limit(sid)
	var lim2: float = lim * lim
	# Допуск дерущемуся (в зонах): прежде — две зоны (lim2 × 4)
	var fight_k2: float = _UCfg.COHESION_FIGHT_ZONES * _UCfg.COHESION_FIGHT_ZONES if strict else 4.0
	var forced_k2: float = _UCfg.COHESION_FORCED_ZONES * _UCfg.COHESION_FORCED_ZONES
	var idle_st: int = Unit.State.IDLE
	var called := 0
	for m in live:
		var u := m as Unit
		if u == null:
			continue
		# ── ПРИКАЗ ИГРОКА И ОТХОД НЕПРИКОСНОВЕННЫ ──────────────────────────
		if u.target_lock or u.retreating or u.garrisoned:
			continue
		# Спящему подзыв не шлём: тик снят, MOVING остался бы бегом на месте
		# до пробуждения (reform_skip_dormant, зонд qa_crash1101/Dorm)
		if _Opt.reform_skip_dormant and u.dormant:
			continue
		# ── ПРИКАЗ ИГРОКА ПОДЗЫВОМ НЕ ПЕРЕБИВАЕТСЯ ─────────────────────────
		# Сплочённость шлёт `command_move` в точку В ДВУХ ШАГАХ от бойца — и
		# ровно этим перетирала только что отданный приказ на отход. Отряд,
		# которому велели уходить, ПО ОПРЕДЕЛЕНИЮ растягивается: передние
		# тронулись, задние ещё в телах, — то есть подзыв срабатывает именно
		# тогда, когда мешает больше всего. Замер qa_mega_battle B4-3: у 49 из
		# 50 оставшихся на месте точка приказа лежала рядом с ними
		if u.player_order_active():
			continue
		# ── ИДУЩЕГО ДАЛЁКИМ МАРШЕМ НЕ ЗОВЁМ (спринт 18) ─────────────────────
		# Отряд, огибающий обрыв плато (скользит вдоль стены к спуску),
		# растягивается по кольцу: передние уже за поворотом, задние ещё у
		# начала. Замок приказа держится три секунды, а обход — десятки, и
		# подзыв возвращал каждого «отставшего» к медиане — отряд бросал марш
		# и вставал у стены (зонд qa_cliff_probe/Probe3). Боец, у которого до
		# своей точки приказа дальше зоны отряда, — не отставший, а идущий
		# ── ИДУЩИЙ ПО ПРИКАЗУ — НЕ ОТСТАВШИЙ (ТЗ 19.09.2026 «обтекание») ────
		# Здесь стояло «не зовём, если до точки дальше зоны отряда», и мерилось
		# это по move_target — у бойца на обходе это ближайший УГОЛ, а не цель.
		# Отряд, огибавший крепость, вытягивался в воронку у угла: передние в
		# трёх метрах от своих точек считались отставшими от медианы (14.6 м
		# при зоне 14) и получали приказ назад, медиана уезжала за ними, и
		# так каскадом — отряд вернулся на 40 м (стенд qa_building_navigation).
		# Идущий исполняет приказ, далёкий или ближний; подзыв — для тех, кто
		# СТОИТ не там, где поставлен, или дерётся далеко от своих
		if u.state == Unit.State.MOVING and not u.sprinting:
			continue
		# ── ИДУЩИЙ В АТАКУ ПО ПРИКАЗУ — ТОЖЕ НЕ ОТСТАВШИЙ (ТЗ 13.10.2026,
		# qa_forest_wall_navigation) ────────────────────────────────────────
		# Приказ атаки ИИ или ответ отряда на обстрел (squad_counter_charge) —
		# forced без замка игрока. Отряд, обходящий лесную стену к лучникам за
		# ней, идёт колонной по дороге A*, и голова колонны уходит от медианы
		# дальше двух зон — здесь ей снимали цель и звали назад; медиана
		# подтягивалась, следующая голова получала то же, и весь отряд через
		# 8-20 с стоял без цели в 20 м от начала (зонд Probe: сброс ровно на
		# 20.7 м от цели при зоне 14). Погоню за убегающим держит поводок
		# PURSUIT_LIMIT, колбасу — замок приказа игрока; идущему в атаку по
		# приказу подзыв не нужен
		if u._attack_is_forced and u.attack_target != null and is_instance_valid(u.attack_target) \
				and u.state == Unit.State.ATTACKING:
			# Суровая сплочённость (ТЗ 27.10.2026, четвёртое письмо, п. 2):
			# голову колонны в атаке на БОЙЦА держим до COHESION_FORCED_ZONES,
			# дальше — отозвана; на здание (осада, обход стены) — как было
			if not strict or u.attack_target is Building:
				continue
			var fdx: float = (u.position.x if u._local_xform else u.global_position.x) - cx
			var fdz: float = (u.position.z if u._local_xform else u.global_position.z) - cz
			if fdx * fdx + fdz * fdz <= lim2 * forced_k2:
				continue
		# ── ДОШЕДШИЙ ДО СВОЕГО ПОСТА — НЕ ОТСТАВШИЙ ─────────────────────────
		# Передние ряды приходят на свои точки раньше, чем медиана отряда
		# дотянется за угол дома. Пост — куда его поставили
		# ── …ЕСЛИ САМ ПОСТ ЛЕЖИТ В ЗОНЕ ОТРЯДА (разбор партии 27.10.2026) ──
		# Пост переписывают поштучно: исчерпанный приказ и конец погони ставят
		# «встаю, где стою» (Unit._hold_where_i_stand) тем, кто дрался, а
		# недравшиеся остаются на старых постах. Обе кучи стоят «на своих
		# местах», подзыв не трогает никого — отряд 169 игрока стоял 48 + 12
		# в 12.9 м друг от друга больше 200 с (зонд squad_split, вне боя).
		# Пост дальше зоны от медианы — устаревший, а не «куда поставили»
		if u._post_valid and u.state == idle_st:
			var pdx: float = u.post_pos.x - (u.position.x if u._local_xform else u.global_position.x)
			var pdz: float = u.post_pos.z - (u.position.z if u._local_xform else u.global_position.z)
			var post_in_zone: bool = not _Opt.cohesion_post_zone \
				or (u.post_pos.x - cx) * (u.post_pos.x - cx) + (u.post_pos.z - cz) * (u.post_pos.z - cz) <= lim2
			if pdx * pdx + pdz * pdz <= lim2 and post_in_zone:
				continue
		# ── ДЕРУЩЕГОСЯ ВДАЛИ ОТ СВОИХ — ЗОВЁМ ОБРАТНО ──────────────────────
		# Прежде здесь стоял ранний выход по «занят»: не в покое или есть цель —
		# не трогаем. Из-за него отряд и растягивался «колбасой»: боец, за
		# которым авто-агро увело цель, дрался в двадцати метрах от своих и под
		# правило не подпадал ВООБЩЕ. Замер qa_mass_siege: восемь из 426 живых
		# оказывались дальше двенадцати метров от медианы своего отряда, и
		# именно они рисуют на экране растянутый отряд.
		#
		# Теперь «занят» спасает только того, кто занят В ЗОНЕ ОТРЯДА. Ушедший
		# за её пределы по СВОЕЙ инициативе цель бросает и возвращается — врага
		# он найдёт и рядом со своими (авто-агро работает и там), а вот отряд
		# без него разваливается
		var busy_here: bool = u.state == idle_st \
			and u.attack_target == null and not u.sprinting
		var dx: float = u.position.x - cx if u._local_xform else u.global_position.x - cx
		var dz: float = u.position.z - cz if u._local_xform else u.global_position.z - cz
		if dx * dx + dz * dz <= lim2:
			continue
		# ── ДЕРУЩЕГОСЯ ИЗ БОЯ НЕ ВЫДЁРГИВАЕМ (BigStand, этап 1) ────────────
		# Зонд qa_bigstand: после боя подзыв слал `command_move` бойцам в
		# ATTACKING с живой целью (28/с у орды) — боец бросал удар, шёл к
		# медиане, авто-агро возвращало его к той же цели, и на экране это
		# дёргание. Зона отряда — про ИНИЦИАТИВУ, а не про бой: ушедшего
		# дальше ДВУХ зон (тот самый «колбасой» из qa_mass_siege) зовём
		# по-прежнему, дерущегося в пределах — оставляем драться
		if u.state == Unit.State.ATTACKING and u.attack_target != null \
				and dx * dx + dz * dz <= lim2 * fight_k2:
			continue
		if not busy_here:
			# Вне зоны и при этом занят: снимаем цель — она увела его от своих
			u.set_attack_target(null)
		# Возврат к своим — обычный приказ на движение. Точка берётся с отступом
		# внутрь: приказ ровно в центр собрал бы отставших в одну точку
		var d: float = sqrt(dx * dx + dz * dz)
		var back: float = maxf(d - lim * 0.5, 0.0)
		var tx: float = u.global_position.x - dx / d * back
		var tz: float = u.global_position.z - dz / d * back
		if _Opt.cmd_meter: _Opt.cmd_src = "cohesion"
		probes.ctx = "cohesion"
		u.command_move(Vector3(tx, get_terrain_height(tx, tz), tz))
		probes.ctx = ""
		if _Opt.cmd_meter: _Opt.cmd_src = ""
		# Всадник, отозванный к своим, выезжает из рубки билетом прорыва
		# (ТЗ 17.12.2026, ручка cav_lone_return)
		if _Opt.cav_lone_return and u.charge_range > 0.0 and u._shock_cav() and u.state == Unit.State.MOVING:
			u.cav_break_arm(Unit.CAV_BREAK_MS)
		called += 1
	if called == 0:
		# Никого звать не пришлось — снимаем остывание, чтобы следующая проверка
		# не откладывалась на пустом месте
		_cohesion_last.erase(sid)

## Когда отряду снова разрешено подзывать отставших (sid -> ticks_msec)
var _cohesion_last: Dictionary = {}

## ── ЗОНА ОТРЯДА ────────────────────────────────────────────────────────────
## Центр отряда, снятый солвером в такте коридора (sid -> Vector2 xz).
## Лежит ГОТОВЫМ ЧИСЛОМ, потому что его читают БОЙЦЫ: считать центр поштучно
## означало бы обход состава на каждого, а он уже посчитан один раз на отряд
var _squad_centre: Dictionary = {}

## Центр отряда для бойца. Vector2.INF — отряда нет или центр ещё не считался
## ═════════════════════════════════════════════════════════════════════════════
## СЕКТОРЫ ВОКРУГ ГИГАНТА (ТЗ 20.11.2026, ручка perf_config.giant_sectors)
## ═════════════════════════════════════════════════════════════════════════════
## Каждому отряду, бьющему одного тролля/тушу, — своя дуга кольца. Передняя
## линия — столько отрядов, сколько мест на слоях кольца в досягаемости
## (не больше GSEC_MAX_FRONT), круг делится между ними поровну, углы — по
## порядку отрядов вокруг цели, чтобы подходы не перекрещивались. Остальные —
## вторая линия за ближайшим сектором; выбыл передний — первый ожидающий
## встаёт на его место. Раздача меняется только при смене состава передней
## линии (эпоха ep), опрос бойцов — словарь и число, без пересчёта
const GSEC_REFRESH_MS := 1000
const GSEC_MAX_FRONT := 4
## Новый отряд считается бьющим цель столько, даже если его бойцы ещё не взяли её
const GSEC_GRACE_MS := 2000
var _gsec: Dictionary = {}
var gsec_epochs: int = 0

func giant_sector_ep(g: Unit) -> int:
	var e: Variant = _gsec.get(g.get_instance_id())
	if e == null:
		return -1
	var d: Dictionary = e
	if Unit.game_ms() - int(d["t"]) >= GSEC_REFRESH_MS:
		_gsec_refresh(g, d)
	return int(d["ep"])

## Vector3(угол центра дуги, полуширина, линия 0/1) или INF
func giant_sector(g: Unit, sid: int, r0: float, rmin: float) -> Vector3:
	var iid: int = g.get_instance_id()
	var e: Variant = _gsec.get(iid)
	if e == null:
		if _gsec.size() > 32:
			_gsec_prune()
		e = {"ep": 0, "t": 0, "order": [], "front": [], "asg": {}, "new": {}, "r0": r0, "rmin": rmin}
		_gsec[iid] = e
	var d: Dictionary = e
	if not (d["asg"] as Dictionary).has(sid):
		if not (d["order"] as Array).has(sid):
			(d["order"] as Array).append(sid)
		(d["new"] as Dictionary)[sid] = Unit.game_ms()
		d["r0"] = r0
		d["rmin"] = rmin
		_gsec_refresh(g, d)
	var a: Variant = (d["asg"] as Dictionary).get(sid)
	if a == null:
		return Vector3.INF
	return a

func _gsec_prune() -> void:
	for k in _gsec.keys():
		var o: Object = instance_from_id(int(k))
		if o == null or not is_instance_valid(o) or (o as Unit) == null or (o as Unit).is_dead():
			_gsec.erase(k)

func _gsec_az(g: Unit, sid: int) -> float:
	var c: Vector2 = squad_centre_xz(sid)
	var gp: Vector3 = g.global_position
	if not c.is_finite():
		return 0.0
	return atan2(c.y - gp.z, c.x - gp.x)

func _gsec_refresh(g: Unit, d: Dictionary) -> void:
	var now: int = Unit.game_ms()
	d["t"] = now
	var keep: Array = []
	var tot := 0
	var fresh: Dictionary = d["new"]
	for s in (d["order"] as Array):
		var sid: int = int(s)
		var sq: Variant = squads.get(sid)
		if sq == null:
			continue
		var n := 0
		var act := false
		for m in ((sq as Dictionary)["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead():
				continue
			n += 1
			if not act and u.attack_target == g:
				act = true
		if n == 0:
			continue
		if not act and now - int(fresh.get(sid, -100000)) > GSEC_GRACE_MS:
			continue
		keep.append(sid)
		tot += n
	d["order"] = keep
	var old_asg: Dictionary = d["asg"]
	var asg: Dictionary = {}
	if keep.is_empty():
		d["asg"] = asg
		d["front"] = []
		if not old_asg.is_empty():
			d["ep"] = int(d["ep"]) + 1
		return
	# Мест на слоях кольца в досягаемости — сколько отрядов в передней линии
	var r0: float = float(d["r0"])
	var rmin: float = float(d["rmin"])
	var places := 0.0
	var r: float = r0
	while r >= rmin - 0.01:
		places += TAU * r / Unit.GIANT_RING_GAP
		r -= Unit.GIANT_RING_LAYER
	var avg: float = float(tot) / float(keep.size())
	var cap: int = clampi(int((places + avg * 0.25) / maxf(avg, 1.0)), 1, GSEC_MAX_FRONT)
	var front: Array = []
	for s in (d["front"] as Array):
		if keep.has(s) and front.size() < cap:
			front.append(s)
	for s in keep:
		if front.size() >= cap:
			break
		if not front.has(s):
			front.append(s)
	var same: bool = front.size() == (d["front"] as Array).size()
	if same:
		for s in front:
			if not (d["front"] as Array).has(s):
				same = false
				break
	if same:
		for s in front:
			asg[s] = old_asg[s]
	else:
		var n: int = front.size()
		var azs: Array = []
		for s in front:
			azs.append([_gsec_az(g, int(s)), s])
		azs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var step: float = TAU / float(n)
		var cx := 0.0
		var cz := 0.0
		for i in range(n):
			var a0: float = float(azs[i][0]) - float(i) * step
			cx += cos(a0)
			cz += sin(a0)
		var base: float = atan2(cz, cx)
		for i in range(n):
			asg[azs[i][1]] = Vector3(base + float(i) * step, PI / float(n), 0.0)
	# Вторая линия — за сектором, ближайшим к своему месту; прежняя привязка
	# держится, пока её сектор жив
	for s in keep:
		if front.has(s):
			continue
		var ov: Variant = old_asg.get(s)
		if ov != null and int((ov as Vector3).z) == 1:
			var keep_ok := false
			for f in front:
				if absf(angle_difference((asg[f] as Vector3).x, (ov as Vector3).x)) < 0.01:
					keep_ok = true
					break
			if keep_ok:
				asg[s] = ov
				continue
		var az: float = _gsec_az(g, int(s))
		var best: Vector3 = Vector3.INF
		var bd := INF
		for f in front:
			var fv: Vector3 = asg[f]
			var dd: float = absf(angle_difference(fv.x, az))
			if dd < bd:
				bd = dd
				best = fv
		asg[s] = Vector3(best.x, best.y, 1.0)
	d["asg"] = asg
	d["front"] = front
	var changed: bool = asg.size() != old_asg.size()
	if not changed:
		for s in asg:
			var ov2: Variant = old_asg.get(s)
			if ov2 == null or not (ov2 as Vector3).is_equal_approx(asg[s]):
				changed = true
				break
	if changed:
		d["ep"] = int(d["ep"]) + 1
		gsec_epochs += 1

func squad_centre_xz(sid: int) -> Vector2:
	if sid <= 0:
		return Vector2.INF
	var c = _squad_centre.get(sid)
	return c if c != null else Vector2.INF

## ── ПОЛОСА БРОДА — ОТ ЦЕНТРА ГРУППЫ, А НЕ ОТРЯДА (ТЗ 14.09.2026, п. 7) ─────
## Полоса бойца в броде (Main.ford_route, lane_dz) считалась от центра его
## ОТРЯДА: у восемнадцати отрядов, посланных одним кликом, все центры
## ложились на FORD_Z, и вся армия сходилась в одну полосу переправы —
## накладывалась и рассыпалась у брода (скриншоты 7-8). Теперь групповой
## приказ пишет каждому отряду смещение от центра ГРУППЫ (ford_dz) и
## коэффициент сжатия (ford_k: вся ширина группы ужимается в проходимую
## ширину брода, порядок отрядов по Z сохраняется) — армия проходит брод
## одним блоком, колонной, не перекрещивая путей. Одиночный приказ пишет
## (0, 1) — прежнее поведение
func squad_set_ford_lane(sid: int, dz: float, k: float) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	sq["ford_dz"] = dz
	sq["ford_k"] = k

func squad_ford_lane(sid: int, own_dz: float, here: Vector3 = Vector3.INF, goal: Vector3 = Vector3.INF) -> float:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return own_dz
	var sq: Dictionary = raw
	var dz: Variant = sq.get("ford_dz")
	var k: Variant = sq.get("ford_k")
	if dz == null or k == null:
		if here.x != INF and goal.x != INF:
			return _ford_natural_shift(sid, own_dz, here, goal) + own_dz
		return own_dz
	return float(dz) + own_dz * float(k)

## ── ПОЛОСА ОТРЯДА БЕЗ ГРУППОВОГО ПРИКАЗА (ТЗ 12.11.2026, п. 2, ford_lane_spread)
## Жалоба: «армия форсирует брод одной узкой кишкой». Полосу от центра группы
## пишет только групповой ПКМ игрока (squad_set_ford_lane); у всех остальных —
## приказы ИИ и орды, одиночные приказы — смещение считалось от центра СВОЕГО
## отряда, то есть КАЖДЫЙ отряд переходил по оси брода (FORD_Z). Три отряда
## группы орды и пять отрядов красной волны вставали в одну полосу шириной в
## отряд из 36 м брода. Теперь отряд переходит там, где прямая «центр отряда →
## его цель» пересекает русло, зажатым внутрь брода на полуширину строя:
## соседние отряды с соседними целями идут соседними полосами — фронтом.
## Цель отряда = цель бойца минус его смещение от центра (строй переносится
## целиком, см. Unit._wall_goal); оценка одинакова у всех бойцов отряда
func _ford_natural_shift(sid: int, own_dz: float, here: Vector3, goal: Vector3) -> float:
	if main == null:
		return 0.0
	var c: Vector2 = squad_centre_xz(sid)
	if c.x == INF:
		return 0.0
	var gx: float = goal.x - (here.x - c.x)
	var gz: float = goal.z - (here.z - c.y)
	var fz: float = float(main.FORD_Z)
	var ax: float = main.river_x(fz)
	var zc: float = fz
	var dx: float = gx - c.x
	if absf(dx) > 0.5:
		var t: float = clampf((ax - c.x) / dx, 0.0, 1.0)
		zc = c.y + t * (gz - c.y)
	# Ответ на отряд и его цель — один на FORD_BOOK_MS: бойцы отряда зовут это
	# каждый, и все обязаны получить одну полосу
	var now: int = Unit.game_ms()
	var sq: Dictionary = squads[sid]
	var gk := Vector2(snappedf(gx, 4.0), snappedf(gz, 4.0))
	var cached: Variant = sq.get("ford_nat")
	if cached != null and (cached as Array)[1] == gk and now - int((cached as Array)[2]) < FORD_BOOK_MS:
		return float((cached as Array)[0])
	var hw: float = minf(squad_half_w(sid), float(main.FORD_HALF) - float(main.FORD_LANE_MARGIN))
	var lim: float = maxf(float(main.FORD_HALF) - float(main.FORD_LANE_MARGIN) - hw, 0.0)
	var want: float = clampf(zc - fz, -lim, lim)
	# ── БРОНЬ ПОЛОС: ОТРЯДЫ НЕ ВСТАЮТ В ОДНУ ПОЛОСУ ─────────────────────────
	# Естественная точка у соседних отрядов часто лежит ЗА краем брода, и зажим
	# свёл бы их всех к одной кромке — та же кишка, только у края. Поэтому
	# отряд берёт свободную полосу, ближайшую к своей прямой: занятые другими
	# отрядами (бронь живёт FORD_BOOK_MS) стоят штрафом за метр перекрытия
	var fac: int = int(sq["faction"])
	var books: Array = []
	for i in range(_ford_books.size() - 1, -1, -1):
		var b: Array = _ford_books[i]
		if now >= int(b[2]):
			_ford_books.remove_at(i)
			continue
		if int(b[3]) == sid:
			_ford_books.remove_at(i)
			continue
		if int(b[4]) == fac:
			books.append(b)
	var best: float = want
	var best_cost: float = INF
	var p: float = -lim
	while p <= lim + 0.01:
		var cost: float = absf(p - want)
		for b2 in books:
			var ov: float = minf(p + hw, float(b2[1])) - maxf(p - hw, float(b2[0]))
			if ov > 0.0:
				cost += ov * FORD_OVERLAP_COST
		if cost < best_cost:
			best_cost = cost
			best = p
		p += 1.0
	_ford_books.append([best - hw, best + hw, now + FORD_BOOK_MS, sid, fac])
	sq["ford_nat"] = [best, gk, now]
	ford_natural_lanes += 1
	return best
var ford_natural_lanes: int = 0
## Бронь полос брода: [низ, верх (смещение от FORD_Z), до какого мс, sid, сторона]
var _ford_books: Array = []
const FORD_BOOK_MS := 25000
const FORD_OVERLAP_COST := 6.0

## Насколько далеко от своих боец вправе уйти ПО СОБСТВЕННОЙ ИНИЦИАТИВЕ.
## То же число, что и у сплочённости: два правила про одно и то же расстояние
## обязаны кончаться вместе
func squad_zone_radius(sid: int) -> float:
	return _cohesion_limit(sid)

## ── СЕКТОР ОТРЯДА У АТАКУЕМОГО ЗДАНИЯ ──────────────────────────────────────
## Точка на кольце вокруг постройки, доставшаяся этому отряду при выдаче приказа
## (см. SelectionManager._ring_squads_around). Читается ПОДХОДОМ бойца, поэтому
## лежит готовым числом
var _squad_atk_anchor: Dictionary = {}

## ── ВТОРАЯ ЛИНИЯ ЖДЁТ, А НЕ ЛЕЗЕТ В ЗАНЯТОЕ МЕСТО ──────────────────────────
## Отряд, которому места на рабочей дуге не хватило (см.
## SelectionManager._ring_squads_around), доходит до своей точки и ОСТАНАВЛИВАЕТСЯ
## там. Без этого сектор помогал только на подходе: дойдя до кольца, отряд всё
## равно шёл к стене, и десять отрядов снова оказывались в одной точке.
##
## ЖДЁТ ОН НЕ ВЕЧНО. Срок жёсткий: если передняя линия выбита или увязла, вторая
## обязана прийти на её место, а других способов узнать об этом у отряда нет —
## постройка о своих обидчиках ничего не сообщает. Срок отсчитывается от выдачи
## приказа и живёт в том же словаре, что и сама точка: одно событие — одна запись
const RING_HOLD_SEC := 25.0

func squad_set_attack_anchor(sid: int, at: Vector3, hold: bool = false) -> void:
	if sid > 0:
		_squad_atk_anchor[sid] = at
		if hold:
			_squad_atk_hold[sid] = Unit.game_ms() + int(RING_HOLD_SEC * 1000.0)
		else:
			_squad_atk_hold.erase(sid)

## sid -> момент (ticks_msec), до которого отряд стоит на своём месте второй линии
var _squad_atk_hold: Dictionary = {}

func squad_attack_anchor(sid: int) -> Vector3:
	var a = _squad_atk_anchor.get(sid)
	return a if a != null else Vector3.INF

## ── МЕСТА НА ПЕРИМЕТРЕ ПОСТРОЙКИ (ТЗ 17.12.2026, ручка bld_attack_surround) ──
## Окружность вокруг постройки нарезана на ячейки шагом BLD_SLOT_GAP; ячейка в
## воде/скале/лесу/за кромкой карты/в чужом фундаменте закрыта. Боец берёт
## ближайшую свободную от своего азимута (широкое тело — две подряд); первый
## слой занят — второй (только длинное оружие: бьёт через спину первого).
## Запись — на постройку, занятость проверяется лениво (занявший мёртв или
## сменил цель — ячейка свободна). Событийный путь: раз на бойца на цель
const BLD_SLOT_GAP := 0.6
const BLD_SLOT_LAYER_REACH := 1.8      # с такой длины оружия бьют из второго слоя
const BLD_SLOT_REBUILD_MS := 20000     # закрытые ячейки пересчитываются (лес вырубили, дом снесли)
var _bld_slots: Dictionary = {}        # id постройки → [occ0: PackedInt64Array, occ1: PackedInt64Array, срок пересчёта]
var bld_slot_claims: int = 0

func _bld_slot_free(occ: PackedInt64Array, i: int, bid: int) -> bool:
	var v: int = occ[i]
	if v == 0:
		return true
	if v < 0:
		return false
	var o: Object = instance_from_id(v)
	if o == null or not is_instance_valid(o):
		occ[i] = 0
		return true
	var u := o as Unit
	if u == null or u.is_dead() or not u._bslot_on or u._bslot_bid != bid:
		occ[i] = 0
		return true
	return false

func _bld_slot_rec(b: Building) -> Array:
	var bid: int = b.get_instance_id()
	var now: int = Unit.game_ms()
	var rv: Variant = _bld_slots.get(bid)
	var rec: Array
	var rr: float = b.ring_radius()
	var n: int = maxi(int(floor(TAU * (rr + 1.0) / BLD_SLOT_GAP)), 6)
	# Овал осады: мест — по длине овала, углы мест — через равные дуги
	var oval: bool = _Opt.bld_ring_oval
	var angs := PackedFloat32Array()
	if oval:
		var rvo: Variant = _bld_slot_angs.get(bid)
		if rvo != null:
			angs = rvo
		else:
			var cum := PackedFloat32Array()
			cum.resize(181)
			var prev := Vector2(b.oval_pad(1.0, 0.0) + 1.0, 0.0)
			cum[0] = 0.0
			for i in range(1, 181):
				var a2: float = TAU * float(i) / 180.0
				var r2: float = b.oval_pad(cos(a2), sin(a2)) + 1.0
				var q := Vector2(cos(a2) * r2, sin(a2) * r2)
				cum[i] = cum[i - 1] + prev.distance_to(q)
				prev = q
			var total: float = cum[180]
			var cnt: int = maxi(int(floor(total / BLD_SLOT_GAP)), 6)
			angs.resize(cnt)
			var j: int = 0
			for k in range(cnt):
				var want: float = (float(k) + 0.5) / float(cnt) * total
				while j < 179 and cum[j + 1] < want:
					j += 1
				var seg: float = maxf(cum[j + 1] - cum[j], 1e-5)
				angs[k] = TAU * (float(j) + (want - cum[j]) / seg) / 180.0
			_bld_slot_angs[bid] = angs
		n = angs.size()
	if rv != null and ((rv as Array)[0] as PackedInt64Array).size() == n:
		rec = rv
		if now < int(rec[2]):
			return rec
	else:
		var o0 := PackedInt64Array()
		o0.resize(n)
		var o1 := PackedInt64Array()
		o1.resize(n)
		rec = [o0, o1, 0]
		_bld_slots[bid] = rec
		# Записи снесённых построек — вон (редкое событие)
		if _bld_slots.size() > 24:
			for k in _bld_slots.keys():
				var ob: Object = instance_from_id(int(k))
				if ob == null or not is_instance_valid(ob) or (ob as Building) == null or (ob as Building).is_dead():
					_bld_slots.erase(k)
					_bld_slot_angs.erase(k)
	rec[2] = now + BLD_SLOT_REBUILD_MS
	# Закрытые ячейки: проба на линии стояния (rr + 1.2)
	var c: Vector3 = b.global_position
	var near: Array = []
	for f in range(Constants.FACTION_COUNT):
		for nd in get_tree().get_nodes_in_group(Constants.building_group(f)):
			if nd == b or not is_instance_valid(nd):
				continue
			var ob2 := nd as Building
			if ob2 == null or ob2.is_dead():
				continue
			var op: Vector3 = ob2.global_position
			var reach2: float = rr + 1.5 + ob2.ring_radius()
			if (op.x - c.x) * (op.x - c.x) + (op.z - c.z) * (op.z - c.z) <= reach2 * reach2:
				near.append(Vector3(op.x, ob2.ring_radius() + 0.3, op.z))
	var occ0: PackedInt64Array = rec[0]
	var occ1: PackedInt64Array = rec[1]
	var pr: float = rr + 1.2
	for i in range(n):
		var a: float = (float(i) + 0.5) / float(n) * TAU
		if oval:
			a = angs[i]
			pr = b.oval_pad(cos(a), sin(a)) + 1.2
		var px: float = c.x + cos(a) * pr
		var pz: float = c.z + sin(a) * pr
		var ok: bool = is_passable(px, pz) and not is_water(px, pz)
		if ok and world_bounds_enabled:
			var lim: Vector2 = clamp_to_map(px, pz)
			ok = absf(lim.x - px) < 0.01 and absf(lim.y - pz) < 0.01
		if ok:
			for q in near:
				var qv: Vector3 = q
				if (px - qv.x) * (px - qv.x) + (pz - qv.z) * (pz - qv.z) < qv.y * qv.y:
					ok = false
					break
		if not ok:
			occ0[i] = -1
			occ1[i] = -1
		else:
			if occ0[i] < 0:
				occ0[i] = 0
			if occ1[i] < 0:
				occ1[i] = 0
	rec[0] = occ0
	rec[1] = occ1
	return rec

## Углы мест овала осады по постройке (равные дуги; ручка bld_ring_oval)
var _bld_slot_angs: Dictionary = {}

## Место бойцу: Vector3(угол, радиус стояния, слой) или Vector3.INF — мест нет
func bld_slot_claim(b: Building, u: Unit, mp: Vector3, wide: int, atk_range: float) -> Vector3:
	var rec: Array = _bld_slot_rec(b)
	var bid: int = b.get_instance_id()
	var uid: int = u.get_instance_id()
	var c: Vector3 = b.global_position
	var rr: float = b.ring_radius()
	var layers: int = 2 if atk_range >= BLD_SLOT_LAYER_REACH else 1
	for layer in range(layers):
		var occ: PackedInt64Array = rec[layer]
		var n: int = occ.size()
		var k0: int = int(floor(wrapf(atan2(mp.z - c.z, mp.x - c.x), 0.0, TAU) / TAU * float(n))) % n
		var angs: PackedFloat32Array = PackedFloat32Array()
		var av: Variant = _bld_slot_angs.get(bid) if _Opt.bld_ring_oval else null
		if av != null and (av as PackedFloat32Array).size() == n:
			angs = av
			var ma: float = atan2(mp.z - c.z, mp.x - c.x)
			var bd: float = INF
			for q in range(n):
				var dq: float = absf(wrapf(angs[q] - ma, -PI, PI))
				if dq < bd:
					bd = dq
					k0 = q
		for j in range(n / 2 + 1):
			for sgn in [1, -1]:
				if j == 0 and sgn < 0:
					continue
				var k: int = posmod(k0 + j * sgn, n)
				var fits: bool = true
				for w in range(wide):
					if not _bld_slot_free(occ, posmod(k + w, n), bid):
						fits = false
						break
				if not fits:
					continue
				for w2 in range(wide):
					occ[posmod(k + w2, n)] = uid
				rec[layer] = occ
				bld_slot_claims += 1
				var ang: float = (float(k) + 0.5 * float(wide)) / float(n) * TAU
				if not angs.is_empty():
					ang = angs[k]
					if wide > 1:
						ang += wrapf(angs[posmod(k + wide - 1, n)] - ang, -PI, PI) * 0.5
					rr = b.oval_pad(cos(ang), sin(ang))
				var r: float
				if layers == 2:
					r = rr + (maxf(atk_range - 1.0, 0.7) if layer == 0 else atk_range - 0.15)
				else:
					r = rr + maxf(atk_range - 0.3, 0.5)
				return Vector3(ang, r, float(layer))
		rec[layer] = occ
	return Vector3.INF

func bld_slot_release(bid: int, uid: int) -> void:
	var rv: Variant = _bld_slots.get(bid)
	if rv == null:
		return
	var rec: Array = rv
	for layer in range(2):
		var occ: PackedInt64Array = rec[layer]
		var hit: bool = false
		for i in range(occ.size()):
			if occ[i] == uid:
				occ[i] = 0
				hit = true
		if hit:
			rec[layer] = occ

## Держит ли этот отряд позицию у своего сектора (вторая линия осады)
func squad_attack_hold(sid: int) -> bool:
	var t = _squad_atk_hold.get(sid)
	if t == null:
		return false
	if Unit.game_ms() >= int(t):
		_squad_atk_hold.erase(sid)
		return false
	return true

func squad_clear_attack_anchor(sid: int) -> void:
	_squad_atk_anchor.erase(sid)
	_squad_atk_hold.erase(sid)

## ── ПРИКАЗ ИГРОКА НА ДВИЖЕНИЕ СНОСИТ ВСЮ ОТРЯДНУЮ ПАМЯТЬ О БОЕ ─────────────
## ЖАЛОБА ВЛАДЕЛЬЦА: «в долгом бою при клике ПКМ на отход войска игнорируют
## приказ и остаются на месте, срабатывает только с третьего клика».
##
## `Unit.command_move` честно чистит ЛИЧНУЮ память бойца — цель, замок, сцепку,
## сектор, погоню. Но у отряда есть и СВОЯ, общая на всех, и она переживала
## приказ:
##   • ТОЧКА У СТЕНЫ и признак «держать позицию» (осада). Приказ переводил
##     бойца в MOVING, но первое же авто-агро возвращало его в ATTACKING — и
##     подход читал СТАРЫЙ сектор, то есть тянул отряд обратно к зданию;
##   • ОБЩИЙ ОТВЕТ ОТРЯДА О БЛИЖАЙШЕМ ВРАГЕ. Он живёт свой срок (squad_target_ttl)
##     и раздаётся ВСЕМ спросившим: боец, только что получивший приказ уходить,
##     на первом же тике получал готовую цель и снова ввязывался.
## На экране обе беды выглядят одинаково — «приказ отдан, отряд остался».
##
## Чистится ОДНИМ вызовом и по СОБЫТИЮ приказа: покадрового пути здесь нет
func squad_forget_combat(sid: int) -> void:
	if sid <= 0:
		return
	squad_cancel_heal_queue(sid)      # приказ игрока важнее очереди в замок
	# Вето на возврат в очередь пределом паник (heal_cap_player_veto)
	var hv: Variant = squads.get(sid)
	if hv != null and int((hv as Dictionary).get("faction", -1)) == Constants.FACTION_PLAYER:
		(hv as Dictionary)["heal_veto"] = true
	# Приказ игрока гасит «!» и «?» над отрядом (StateMarkers) и сбрасывает
	# окно детектора стойла: новый приказ — новый отсчёт
	var smq: Variant = squads.get(sid)
	if smq != null:
		var smd: Dictionary = smq
		smd.erase("alert_ms")
		smd.erase("stuck_ms")
		smd.erase("stuck_at")
		smd.erase("sm_ref")
	squad_clear_attack_anchor(sid)
	_squad_target.erase(sid)
	squad_pursuit_release(sid)

## `members` здесь — уже отобранные живые бойцы (см. _recalc_corridor):
## повторно проверять ссылку не нужно, между двумя строками никто не умирает
func _push_corridor(members: Array, clear_trunk: bool, clear_enemy: bool) -> void:
	for u in members:
		u._clear_trunk = clear_trunk
		u._clear_enemy = clear_enemy

# ─────────────────────────────────────────────────────────────────────────────
# ЛИНИЯ СОПРИКОСНОВЕНИЯ: КТО ДЕРЁТСЯ, А КТО ЖДЁТ ОЧЕРЕДИ
#
# ЗАЧЕМ. Замер qa_mass_battle (затяжной бой, приказ атаки): на 5000 бойцов до
# цели ДОСТАЮТ оружием 35 %, на 15000 — 52 %. Остальные каждый тик считали
# полный шаг к цели, а бить им некого: впереди спины своих. В долях кадра это
# mb_enemyblock 19 %, mb_trunk 10 %, mb_commit 7 % и ещё около 42 % — сама
# логика подхода. Настоящий бой (поиск цели, удар, урон) занимает 8 %.
#
# КАК. Разметка живёт ВНУТРИ бухгалтерии боя (_recalc_melee -> _assign_rear):
# тот же самый проход по составу, который определяет противника и считает
# занятых, заодно режет отряд на колонны и раздаёт дешёвый шаг. Отдельный обход
# со своим сроком был здесь раньше и не давал ничего, кроме второго прохода по
# тем же бойцам.
#
# ЭТО ЖЕ ЗАКРЫВАЕТ ВТОРУЮ ЗАДАЧУ — РЯД БЕЗ СКАНА. Раньше ряд считал
# Unit._update_live_rank() через SpatialGrid.allies_ahead, то есть скан соседей
# на бойца. Теперь ряд — порядковый номер в своей колонне, посчитанный внутри
# уже существующего прохода по составу.
#
# ЧЕГО ЗДЕСЬ НЕТ НАМЕРЕННО: списка «кто с кем дерётся». Назначение дуэлей сверху
# целится в те самые 8 %, и замер говорит, что кадра оно не вернёт. Это работа
# про поведение боя, и делать её надо отдельно и не ради FPS.
# ─────────────────────────────────────────────────────────────────────────────


# ─────────────────────────────────────────────────────────────────────────────
# БУХГАЛТЕРИЯ БОЯ НА УРОВНЕ ОТРЯДА (Этап 2, слой B)
#
# ЗАЧЕМ ОНА, ЕСЛИ КАДРА ОНА НЕ ВЕРНЁТ. Замер (qa_mass_battle с настоящим
# приказом атаки) прямо говорит: поиск целей — 4.7 % кадра, урон — 0.9 %. Здесь
# нет денег, и обещать их нечестно. Но слой A (тыл на дешёвом шаге) сломался
# ровно потому, что у отряда НЕТ УЧЁТА: боец, выпавший из боевого автомата,
# оказывался никому не подотчётен и не мог ни сменить цель, ни выйти из боя
# (qa_disengage 4 из 11). Учёт — это то, что делает слой A возможным вообще.
#
# ЧТО В ПРОЕКТЕ УЖЕ БЫЛО, И ЧЕГО НЕ ХВАТАЛО. Счётчик целящихся (Unit.attackers),
# выбор наименее атакованного из чужого отряда (squad_pick_member) и замок
# приказа игрока на ВРАЖЕСКИЙ ОТРЯД (Unit._lock_squad) существуют давно. Не
# хватало одного: связки «мой отряд дерётся вот с тем отрядом» ВНЕ приказа
# игрока. Без неё боец, потерявший цель, шёл искать новую сканом местности —
# каждый сам за себя, и отряд растекался.
#
# ГРАНИЦА ОТВЕТСТВЕННОСТИ. Приказ игрока (target_lock) ВЫШЕ этой бухгалтерии и
# не может быть ею перебит — иерархия приоритетов остаётся ровно та, что описана
# в шапке про Unit.target_lock. Отряд подсказывает цель только тому, у кого
# своего приказа нет.
# ─────────────────────────────────────────────────────────────────────────────

## Как часто отряд пересматривает, с кем он дерётся. Чаще коридора и реже
## разметки линии: смена противника — событие редкое, а вот состав живых у него
## меняется постоянно
## Замер: при 200 мс на две армии по сотне отрядов выходило 22.5 пересчёта в
## кадр по 81 мкс каждый — 1.8 мс кадра на одну только бухгалтерию. Противник у
## отряда меняется куда реже, чем дважды в секунду, так что срок вдвое длиннее
## ничего не теряет, а цену делит пополам
const MELEE_TTL_MS := 400

## sid -> {"t": срок, "foe": номер вражеского отряда, "engaged": в контакте,
##         "free": сколько своих без досягаемой цели}
var _melee: Dictionary = {}

## ── БЮДЖЕТ ПЕРЕСЧЁТОВ УРЕЗАТЬ НЕЛЬЗЯ (BigStand, этап 3 — ПОПРОБОВАНО И СНЯТО) ──
## Потолок 64 позволял пересчитать полсотни отрядов ОДНИМ кадром, когда их
## сроки сходились по фазе (пики squad_corridor 6-9.5 мс, squad_melee 8 мс), и
## первая версия резала бюджет до «отрядов / (TTL в кадрах) + 4». Замер
## qa_full_game_4k B1 (зерно 11): 0 → 230 живых ВНУТРИ ядра чужого тела.
## Причина: ответ коридора «чужих нет» — это бит FClearEnemy, а он СНИМАЕТ
## проверку чужих тел в шаге; отряд, чей пересчёт отложили на несколько кадров
## в миг контакта, шёл в чужие тела с устаревшим билетом. Ответ коридора
## обязан быть свежим ЛЮБОЙ ценой кадра. Пики глушит не бюджет, а РАЗНОС
## СРОКОВ: у каждого отряда своя добавка к TTL (ниже), и фазы не слипаются
const CORRIDOR_TTL_JITTER_MS := 67

func _corridor_budget() -> int:
	return CORRIDOR_BUDGET

func _sweep_melee() -> void:
	if not _Opt.squad_melee or squads.is_empty():
		return
	var now: int = Unit.game_ms()
	var left: int = _corridor_budget()
	for sid in squads:
		var row: Variant = _melee.get(sid)
		if row != null and now < int((row as Dictionary)["t"]):
			continue
		_recalc_melee(int(sid), now)
		left -= 1
		if left <= 0:
			return

func _recalc_melee(sid: int, now: int) -> void:
	# Счётчик melee_calc считает ПЕРЕСЧЁТЫ, а не кадры: по нему видно, работает
	# ли троттлинг. Общая ветка squad_melee этого не показывает — она меряет
	# время, а не число отрядов, и «дорого» может значить и «часто», и «долго»
	var _p: bool = _Opt.profile_physics
	var _t: int = Time.get_ticks_usec() if _p else 0
	var sq: Variant = squads.get(sid)
	if sq == null:
		_melee.erase(sid)
		if _p: _Opt.prof_add("melee_calc", Time.get_ticks_usec() - _t)
		return
	# Тот же множитель, что и у коридора (см. perf_config.squad_ttl_scale)
	var ttl: int = int(MELEE_TTL_MS * _ttl_scale)
	if not _melee.has(sid):
		ttl = 1 + (sid * 41) % ttl
	# ПРОТИВНИК ОПРЕДЕЛЯЕТСЯ БОЛЬШИНСТВОМ, А НЕ ПЕРВЫМ ВСТРЕЧНЫМ. Один боец мог
	# отвлечься на случайного соседа; отряд дерётся с тем, с кем дерётся его
	# основная масса, иначе связка прыгала бы от кадра к кадру.
	#
	# ── СЧЁТ ИДЁТ ПО КОЛОНКАМ ЯДРА ОДНИМ ВЫЗОВОМ (BigStand-5, этап 2) ───────
	# Здесь стояли два СНИМКА колонок px/pz на каждый пересчёт (по копии
	# всего массива ёмкости строк: 32 КБ управляемых аллокаций на отряд,
	# ~150 КБ на кадр в замесе — главный источник сборок GC из отчёта
	# 17.09.2026) и обход состава в GDScript: состояние, цель, дистанция,
	# голос. Теперь ArmyCore.SquadMelee считает engaged/free/голосование по
	# колонкам (_st, _tgt, _atkRange, _sq) и возвращает три списка строк:
	# у кого снята аренда напора (гасим своё поле), кандидаты в напор
	# (свободные со строкой цели дальше оружия — GDScript-условия аренды
	# проверяются только у них) и ATTACKING без строки цели (цели нет либо
	# цель — здание: колонка их не различает, разбираем как раньше).
	# Порядок ничьих голосования — первый достигший максимума, как у обхода
	# GDScript-словаря. Признаки тыла (_rear_line) гасятся только при
	# включённых battle_lines — иначе их никто и не ставит; список live для
	# разметки тыла (_assign_rear, выключена по замеру) теперь собирается
	# только из свободных и разбираемых здесь бойцов — включая battle_lines
	# обратно, полный состав туда надо вернуть отдельно
	if not _Opt.squad_core_recalc:
		_recalc_melee_legacy(sid, now, sq, ttl)
		if _p: _Opt.prof_add("melee_calc", Time.get_ticks_usec() - _t)
		return
	var members: Array = (sq as Dictionary)["members"]
	var mrows: PackedInt32Array = sq.get("melee_rows", PackedInt32Array())
	mrows.clear()
	var attacking_st: int = Unit.State.ATTACKING
	var lines_on: bool = _Opt.battle_lines
	var free_extra := 0
	for m in members:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null:
			continue
		if lines_on:
			u._rear_line = false
			u._line_valid = false
		if u._soa >= 0:
			mrows.append(u._soa)
		elif u.state == attacking_st:
			# Боец без строки (не дожил до первого тика) — свободен, как раньше
			free_extra += 1
	(sq as Dictionary)["melee_rows"] = mrows
	var out: PackedInt32Array = army.squad_melee(mrows, attacking_st)
	var engaged: int = out[0]
	var free: int = out[1] + free_extra
	var foe: int = out[2]
	var n_had: int = out[3]
	var n_cand: int = out[4]
	var n_unk: int = out[5]
	var k := 6
	var rcap: int = _row_units.size()
	# Аренды напора, снятые ядром, — гасим поле бойца
	for _h in range(n_had):
		var hr: int = out[k]
		k += 1
		if hr < rcap:
			var hu = _row_units[hr]
			if hu != null:
				hu._rear_press = false
	var live: Array = []
	var free_list: Array = []
	var tgt := Vector3.ZERO
	var have_tgt := false
	# Взвод напора пачкой (ручка rear_press_batch): один переход в ядро на отряд
	var rp_batch: bool = _Opt.rear_press_batch
	var rp_rows := PackedInt32Array()
	var rp_data := PackedFloat32Array()
	# Кандидаты в напор: свободные, цель — строка дальше оружия
	for _c in range(n_cand):
		var cr: int = out[k]
		k += 1
		if cr >= rcap:
			continue
		var u = _row_units[cr]
		if u == null:
			continue
		# Правило 5: цель, павшая в этом кадре, — проверка на СЫРОЙ ссылке до
		# типизированного присваивания (qa_spear: SCRIPT ERROR «previously freed»)
		var t_raw = u.attack_target
		if t_raw == null or not is_instance_valid(t_raw):
			continue
		var t: Node3D = t_raw
		live.append(u)
		if not have_tgt:
			tgt = t.global_position
			have_tgt = true
		# СВОБОДНЫЙ — КАНДИДАТ В ТЫЛ, но только если у него нет незаконченного
		# дела помимо драки. Отложенный марш, выход из боя, отход и бег — это
		# ровно те состояния, ради которых боец обязан пройти полный автомат
		if not u._march_pending and not u._disengaging \
				and not u.retreating and not u.sprinting:
			free_list.append(u)
			var tu := t as Unit
			# ── АРЕНДА ТЫЛОВОГО НАПОРА (этап D1) ─────────────────────────
			# Пехотинец с рангом >= 2, чья цель дальше оружия: решать ему
			# нечего — он давит к своей свалке. Шаг считает ядро, тик
			# пропускается. Только рукопашная АТАКА (у стрелков тыл
			# СТРЕЛЯЕТ через головы, в обороне подтягивания нет вовсе),
			# только без замка (под приказом игрока подтягивания нет —
			# «баг ползающих лучников»), без разгона конницы и паники.
			# И НЕ НА КОННИЦУ: навал принимают стоя, а толпа, давящая
			# навстречу разгону, съедала кабанам пробег — qa_cavalry E2
			# терял вмятину от тарана (замер: без напора 1 из 3 стабильно)
			if _Opt.rear_press and tu != null and tu._soa >= 0 \
					and u._live_rank >= 2 and u.attack_range <= 3.0 \
					and u.attack_damage > 0.0 \
					and u.charge_range <= 0.0 and not u.target_lock \
					and tu.charge_range <= 0.0 \
					and not u._stance_holds_ground() \
					and not u._panicked and not u._matrix_driven and not u._box_on \
					and u.leash_allows_drive(tu.position if tu._local_xform else tu.global_position):
				u._rear_press = true
				var tp: Vector3 = tu.position if tu._local_xform else tu.global_position
				if rp_batch:
					rp_rows.append(u._soa)
					rp_data.append(tp.x); rp_data.append(tp.z)
					rp_data.append(u._effective_speed() * Unit.PULL_UP_SPEED)
					rp_data.append(u.attack_range + u._target_pad)
				else:
					army.rear_press_arm(u._soa, tp.x, tp.z,
						u._effective_speed() * Unit.PULL_UP_SPEED,
						u.attack_range + u._target_pad)
	if rp_batch and not rp_rows.is_empty():
		army.rear_press_arm_batch(rp_rows, rp_data)
	# ATTACKING без строки цели: цели нет (свободен) либо цель — здание
	# (дистанция до стены — по узлам, зданий единицы)
	for _q in range(n_unk):
		var qr: int = out[k]
		k += 1
		if qr >= rcap:
			continue
		var u = _row_units[qr]
		if u == null:
			continue
		# Правило 5: цель могла быть освобождена в этом кадре — типизированное
		# присваивание на освобождённом бросает исключение, живость — на сырой
		var t = u.attack_target
		if t == null or not is_instance_valid(t):
			free += 1
			continue
		live.append(u)
		if not have_tgt:
			tgt = t.global_position
			have_tgt = true
		var d_sq: float = u.global_position.distance_squared_to(t.global_position)
		if d_sq <= u.attack_range * u.attack_range:
			engaged += 1
		else:
			free += 1
			if not u._march_pending and not u._disengaging \
					and not u.retreating and not u.sprinting:
				free_list.append(u)
	_melee[sid] = {"t": _deadline_next(int((_melee[sid] as Dictionary).get("t", 0)) if _melee.has(sid) else 0, now, ttl, sid, 11), "foe": foe, "engaged": engaged, "free": free}
	# ── РАЗМЕТКА ТЫЛА ИДЁТ ТЕМ ЖЕ ПРОХОДОМ ──────────────────────────────────
	# Раньше это был отдельный обход состава со своим сроком; ничего, кроме
	# второго прохода по тем же бойцам, он не давал. Кандидаты уже отобраны
	# выше (free_list), остаётся разложить их по колоннам и решить, кто из них
	# действительно стоит за спиной своего
	# Снимки колонок для разметки тыла снимаются ТОЛЬКО под включённой ручкой
	# (по замеру выключена): они и были главной статьёй аллокаций пересчёта
	if _Opt.battle_lines and live.size() >= 2 and have_tgt:
		var apx: PackedFloat32Array = army.px
		var apz: PackedFloat32Array = army.pz
		_assign_rear(sid, live, free_list, tgt, apx, apz)
	if _p: _Opt.prof_add("melee_calc", Time.get_ticks_usec() - _t)

## Прежний обход состава в GDScript со снимками колонок px/pz — оставлен как
## база для A/B по ручке perf_config.squad_core_recalc (BigStand-5, этап 2).
## Логика слово в слово прежняя; в штатной игре не зовётся
func _recalc_melee_legacy(sid: int, now: int, sq: Variant, ttl: int) -> void:
	var votes: Dictionary = {}
	var engaged := 0
	var free := 0
	var apx: PackedFloat32Array = army.px
	var apz: PackedFloat32Array = army.pz
	var live: Array = []
	var free_list: Array = []
	var tgt := Vector3.ZERO
	var have_tgt := false
	var members: Array = (sq as Dictionary)["members"]
	for m in members:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null:
			continue
		u._rear_line = false
		u._line_valid = false
		if u._rear_press:
			u._rear_press = false
			if u._soa >= 0:
				army.rear_press_clear(u._soa)
		if u.state != Unit.State.ATTACKING:
			continue
		var t: Node3D = u.attack_target
		if t == null or not is_instance_valid(t):
			free += 1
			continue
		live.append(u)
		if not have_tgt:
			tgt = t.global_position
			have_tgt = true
		var i: int = u._soa
		var ti: int = -1
		var tu := t as Unit
		if tu != null:
			ti = tu._soa
		var d_sq: float
		if i >= 0 and ti >= 0:
			var dx: float = apx[i] - apx[ti]
			var dz: float = apz[i] - apz[ti]
			d_sq = dx * dx + dz * dz
		else:
			d_sq = u.global_position.distance_squared_to(t.global_position)
		if d_sq <= u.attack_range * u.attack_range:
			engaged += 1
		else:
			free += 1
			if not u._march_pending and not u._disengaging \
					and not u.retreating and not u.sprinting:
				free_list.append(u)
				if _Opt.rear_press and i >= 0 and ti >= 0 \
						and u._live_rank >= 2 and u.attack_range <= 3.0 \
						and u.attack_damage > 0.0 \
						and u.charge_range <= 0.0 and not u.target_lock \
						and (tu == null or tu.charge_range <= 0.0) \
						and not u._stance_holds_ground() \
						and not u._panicked and not u._matrix_driven and not u._box_on \
						and u.leash_allows_drive(Vector3(apx[ti], 0.0, apz[ti])):
					u._rear_press = true
					army.rear_press_arm(i, apx[ti], apz[ti],
						u._effective_speed() * Unit.PULL_UP_SPEED,
						u.attack_range + u._target_pad)
		if tu != null and tu.squad_id > 0:
			votes[tu.squad_id] = int(votes.get(tu.squad_id, 0)) + 1
	var foe := 0
	var best := 0
	for k in votes:
		var v: int = int(votes[k])
		if v > best:
			best = v
			foe = int(k)
	_melee[sid] = {"t": _deadline_next(int((_melee[sid] as Dictionary).get("t", 0)) if _melee.has(sid) else 0, now, ttl, sid, 11), "foe": foe, "engaged": engaged, "free": free}
	if _Opt.battle_lines and live.size() >= 2 and have_tgt:
		_assign_rear(sid, live, free_list, tgt, apx, apz)

## ── СКОЛЬКО БОЙЦОВ ОТРЯДА ПРЯМО СЕЙЧАС ДОСТАЮТ ДО СВОЕЙ ЦЕЛИ ────────────────
## Это и есть «отряд завязался в ближнем бою» в строгом смысле: не «по нам
## стреляют» и не «у кого-то есть цель на горизонте», а оружие достаёт.
## Число уже считается бухгалтерией боя (_recalc_melee, раз в MELEE_TTL_MS на
## отряд), здесь только чтение — своего обхода состава не появляется.
##
## Читатель — EnemyAI._try_retreat: отряд, у которого хоть кто-то в контакте, не
## разворачивается спиной (см. там же). Ответ может отставать до MELEE_TTL_MS
## (0.4 с), и это ровно в нужную сторону: отряд, только что вышедший из
## контакта, ещё полсекунды считается дерущимся и не срывается в бегство на
## последнем ударе
func squad_engaged(sid: int) -> int:
	var row: Variant = _melee.get(sid)
	if row == null:
		return 0
	return int((row as Dictionary).get("engaged", 0))

## Ширина колонны (файла) поперёк курса. Примерно место одного бойца в шеренге:
## уже — и один человек попадёт в два файла, шире — и сосед сбоку сойдёт за
## стоящего впереди (та же ловушка, что у FILE_HALF_WIDTH в подсчёте ряда)
const LINE_FILE_W := 0.9
## Наименьшая глубина, начиная с которой боец считается стоящим ЗА СПИНОЙ своего.
## У самой линии строй рыхлый, и слишком узкая граница перекидывала бы бойцов
## между фронтом и тылом на каждой разметке
const LINE_FRONT_BAND := 1.2
## Запас к дальности оружия при ответе «мой файл уже в контакте». Без запаса файл
## то признавался дошедшим, то нет, и тыл дёргался
const LINE_CONTACT_SLACK := 1.0

## РАСПРЕДЕЛЕНИЕ ТЫЛА — РЕШЕНИЕ ОТРЯДА, А НЕ САМОУПРАВСТВО БОЙЦА.
## `live` — все, кто в бою; `free_list` — те, кто до цели не достаёт и у кого нет
## другого незаконченного дела. Отряд режет себя на колонны поперёк курса, у
## каждой колонны свой передовой, и дешёвый шаг получает лишь тот, у кого в его
## колонне действительно кто-то стоит впереди.
func _assign_rear(sid: int, live: Array, free_list: Array, tgt: Vector3,
		apx: PackedFloat32Array, apz: PackedFloat32Array) -> void:
	if free_list.is_empty():
		return
	# Курс отряда: общий кэш, если он есть, иначе от центра масс к точке удара.
	# Кэш наполняет только пересчёт ряда, а тот работает лишь в стойке «оборона»,
	# поэтому в обычном бою он пуст — на него одного полагаться нельзя
	var course: Vector3 = squad_enemy_dir(sid)
	if course.length_squared() < 1e-6:
		var sx := 0.0
		var sz := 0.0
		for u in live:
			var iu: int = (u as Unit)._soa
			sx += apx[iu]
			sz += apz[iu]
		var inv: float = 1.0 / float(live.size())
		course = Vector3(tgt.x - sx * inv, 0.0, tgt.z - sz * inv)
		var cl: float = course.length()
		if cl < 1e-3:
			return
		course /= cl
	var cx: float = course.x
	var cz: float = course.z
	var rx: float = cz          # вбок = курс, повёрнутый на 90°
	var rz: float = -cx
	# ФРОНТ СЧИТАЕТСЯ ПО КОЛОННАМ, А НЕ ОДИН НА ОТРЯД. С общим фронтом
	# «передовым» оказывался ровно один боец, самый выдвинутый, а вся его шеренга
	# получала глубину и вставала в затылок: замер поймал это сразу — в контакте
	# оставалось 6 % бойцов вместо 33 %, свалка вырождалась в очередь
	var n: int = live.size()
	var projs := PackedFloat32Array()
	var lats := PackedFloat32Array()
	projs.resize(n)
	lats.resize(n)
	var min_lat := INF
	var max_lat := -INF
	for k in range(n):
		var i2: int = (live[k] as Unit)._soa
		var ax: float = apx[i2]
		var az: float = apz[i2]
		projs[k] = ax * cx + az * cz
		var lat: float = ax * rx + az * rz
		lats[k] = lat
		if lat < min_lat: min_lat = lat
		if lat > max_lat: max_lat = lat
	var files: int = int((max_lat - min_lat) / LINE_FILE_W) + 1
	var front := PackedFloat32Array()
	front.resize(files)
	front.fill(-INF)
	for k in range(n):
		var b: int = int((lats[k] - min_lat) / LINE_FILE_W)
		if projs[k] > front[b]:
			front[b] = projs[k]
	var tproj: float = tgt.x * cx + tgt.z * cz
	# РЯД — ПОРЯДКОВЫЙ НОМЕР В СВОЕЙ КОЛОННЕ. Считать его как «глубина, делённая
	# на шаг» нельзя: боец подтягивается к той же величине, из которой ряд и
	# выведен, условие самосбывающееся, и строй не смыкается никогда. Перебором
	# «сколько своих впереди» — тоже нельзя, это квадрат по составу (замер: сама
	# разметка с 2.2 до 8.8 мс на кадр). Колонны короткие, поэтому сортировка
	# ВСТАВКОЙ: она обходится без лямбды-компаратора, а её вызов на каждое
	# сравнение и был бы тут основной ценой
	var by_file: Dictionary = {}
	for k2 in range(n):
		var bf: int = int((lats[k2] - min_lat) / LINE_FILE_W)
		if not by_file.has(bf):
			by_file[bf] = []
		var arr: Array = by_file[bf]
		var pos: int = arr.size()
		while pos > 0 and projs[int(arr[pos - 1])] < projs[k2]:
			pos -= 1
		arr.insert(pos, k2)
	var rank_of := PackedInt32Array()
	rank_of.resize(n)
	for bb in by_file:
		var arr2: Array = by_file[bb]
		for r in range(arr2.size()):
			rank_of[int(arr2[r])] = r
	# Раздаём. Признак получают ТОЛЬКО кандидаты из free_list — то есть решение
	# принято отрядом заранее, а здесь только геометрия
	for k in range(n):
		var u := live[k] as Unit
		var b2: int = int((lats[k] - min_lat) / LINE_FILE_W)
		var gap: float = front[b2] - projs[k]
		u._line_gap = gap
		u._line_course = course
		u._live_rank = rank_of[k]
		# Колонка ряда ядра — тоже (иначе SquadRecalc считал бы смену снова)
		if _Opt.squad_index_core and u._soa >= 0:
			army.set_rank(u._soa, int(rank_of[k]))
		# Мой файл уже упёрся во врага — держу строй; иначе иду вместе с ним.
		# Без этого различия тыл вставал там, где его застала разметка: отряд,
		# ещё не дошедший до противника, растворялся в струйку
		u._rear_hold = (tproj - front[b2]) <= u.attack_range + LINE_CONTACT_SLACK
		u._line_valid = true
		# ДВА УСЛОВИЯ, И ОБА ОБЯЗАТЕЛЬНЫ.
		# (1) отряд отнёс меня к свободным (не достаю до цели, дел больше нет);
		# (2) в моей колонне передо мной ДЕЙСТВИТЕЛЬНО кто-то стоит.
		# Второго условия не было в первой версии, и это дорого стоило: мерой
		# служило только расстояние до ОДНОЙ точки на отряд, а в общей свалке
		# рядом стоят чужие из других отрядов — бойцы уходили в тыл и шагали
		# мимо тех, кого могли ударить, урон падал в три с половиной раза.
		# Со спиной своего перед носом такого случиться не может
		if gap > LINE_FRONT_BAND and (u in free_list):
			u._rear_line = true

## С каким отрядом дерётся этот. 0 — связка не установлена
func squad_foe(sid: int) -> int:
	var row: Variant = _melee.get(sid)
	return int((row as Dictionary)["foe"]) if row != null else 0

## Сколько бойцов отряда реально достаёт до противника, и сколько ещё нет.
## Для стендов и для будущего слоя A: именно по этой паре отряд решает, кого
## можно вести дешёвым шагом, а кого нельзя
func melee_counts(sid: int) -> Array:
	var row: Variant = _melee.get(sid)
	if row == null:
		return [0, 0]
	var d: Dictionary = row
	return [int(d["engaged"]), int(d["free"])]

## ПОДСКАЗКА ЦЕЛИ ОТ ОТРЯДА вместо личного скана местности.
## Возвращает null, если связки нет или подходящий противник дальше `max_dist` —
## тогда боец ищет сам, как и раньше. Ограничение по дистанции обязательно:
## без него отряд назначал бы цель на другом конце карты, и боец уходил бы из
## своего боя (та же ошибка, что когда-то дала «отряд растекается по целям»)
func squad_duel_target(sid: int, asker: Node3D, max_dist: float) -> Node3D:
	if not _Opt.squad_melee or sid <= 0 or asker == null:
		return null
	var foe: int = squad_foe(sid)
	if foe <= 0 or not squads.has(foe):
		return null
	var pick: Node3D = squad_pick_member(foe, asker.global_position, null)
	if pick == null or not is_instance_valid(pick):
		return null
	if asker.global_position.distance_to(pick.global_position) > max_dist:
		return null
	return pick

## Связка разорвана: отряд получил приказ, расформирован или вышел из боя
func melee_release(sid: int) -> void:
	if sid > 0:
		_melee.erase(sid)


## Немедленно снять «коридор чист» у отряда: приказ мог увести его в другое
## место, и старый ответ там уже ничего не гарантирует
func corridor_invalidate(sid: int) -> void:
	if sid <= 0:
		return
	_corridors.erase(sid)

## СПЯЩИЙ ЮНИТ САМ НИЧЕГО НЕ ЗАМЕЧАЕТ. Он не тикает вовсе, поэтому не увидит
## ни возвращения камеры (LOD), ни наползшего на него тумана. Оба случая
## лечатся одним редким проходом по МАЛОМУ множеству — тем, кто числится в
## общей отрисовке; будить приходится и того, кто снова в кадре, и чужого,
## которого накрыл туман (иначе вражеский гарнизон, заснувший на виду,
## остался бы нарисованным сквозь пелену навсегда)
## ── РЕЕСТР СПЯЩИХ ПО КАРТИНКЕ (BigStand, этап 3) ────────────────────────────
## Обход пробуждения шёл по ВСЕМ зарегистрированным в общей отрисовке (то есть
## по всей армии, 3886) раз в FAR_WAKE_CHECK_FRAMES — пик tail_wake 4.5-7 мс
## одним кадром. Будить есть кого только среди СПЯЩИХ, и они ведут себя сами:
## Unit ставит и снимает запись при каждом переходе. Скрытый туманом спит
## отдельным путём (ветка тумана в tick_visual) и будится здесь же — когда
## его место снова освещено
var _sleepers: Dictionary = {}
## Подмножество: уснувшие СКРЫТЫМИ туманом. Будятся сразу после пересчёта
## маски (FogOfWar.refresh), а не раз в FAR_WAKE_CHECK_FRAMES: у скрытого нет
## своего тика, и без этого враг, вышедший на свет, появлялся бы с задержкой
## до четверти секунды (qa_fog D4)
var _fog_sleepers: Dictionary = {}

func note_sleep(u: Unit, on: bool, hidden: bool = false) -> void:
	if on:
		# Со строкой в ядре спящего будит ядро (sleep_wake_core) — в реестр
		# идут только бойцы без строки
		if not (_Opt.sleep_wake_core and u._soa >= 0 and (fog == null or _Opt.fog_core)):
			_sleepers[u] = true
		# Со строкой в ядре скрытого будит ядро по маске (fog_wake_core) — в
		# реестр идут только бойцы без строки
		if hidden and not (_Opt.fog_wake_core and _Opt.fog_core and u._soa >= 0):
			_fog_sleepers[u] = true
	else:
		_sleepers.erase(u)
		_fog_sleepers.erase(u)

## Зовётся из FogOfWar.refresh: скрытый спящий, чьё место снова освещено,
## получает визуальный тик и сам выходит на свет
func wake_hidden_sleepers() -> void:
	# ── ВЫБОР — В ЯДРЕ (04.12.2026, ручка fog_wake_core) ────────────────────
	# Обход шёл по ВСЕМ скрытым (4500 при большой орде: 4.5 мс одним кадром раз
	# в 0.15 с) ради десятков вышедших на свет. Ядро знает и точку, и маску, и
	# признак сна (FSleepDraw): отдаёт только строки на освещённом месте
	if _Opt.fog_wake_core and _Opt.fog_core and fog != null and (fog as FogOfWar).enabled:
		var rows: PackedInt32Array = army.fog_sleep_lit_rows(Constants.FACTION_PLAYER)
		var cap: int = _row_units.size()
		for r in rows:
			if r < 0 or r >= cap:
				continue
			var raw = _row_units[r]
			if raw == null or not is_instance_valid(raw):
				continue
			var ru := raw as Unit
			if ru != null and ru._hp_fog_hidden and ru._proc_sleeping and not ru.is_dead():
				ru.wake_for_lod()
	if _fog_sleepers.is_empty():
		return
	var stale: Array = []
	for key in _fog_sleepers:
		if not is_instance_valid(key):
			stale.append(key)
			continue
		var u := key as Unit
		if u == null or u.is_dead():
			stale.append(key)
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		if fog_lit_at(p.x, p.z):
			u.wake_for_lod()
	for k in stale:
		_fog_sleepers.erase(k)
		_sleepers.erase(k)

func _wake_returned_far_units() -> void:
	# ── ВЫБОР — В ЯДРЕ (04.12.2026, ручка sleep_wake_core) ──────────────────
	# Обход шёл по ВСЕМ спящим (4500 при большой орде: до 10 мс одним кадром
	# раз в FAR_WAKE_CHECK_FRAMES); правило то же, считает ядро по колонкам
	if _Opt.sleep_wake_core and (fog == null or _Opt.fog_core):
		var rows: PackedInt32Array = army.sleep_wake_rows(_view_x, _view_z, _view_r2,
			Constants.FACTION_PLAYER, fog != null and (fog as FogOfWar).enabled, 1)
		var cap: int = _row_units.size()
		for r in rows:
			if r < 0 or r >= cap:
				continue
			var raw = _row_units[r]
			if raw == null or not is_instance_valid(raw):
				continue
			var ru := raw as Unit
			if ru != null and ru._proc_sleeping and not ru.is_dead():
				ru.wake_for_lod()
	if _sleepers.is_empty():
		return
	var stale: Array = []
	var pl: int = Constants.FACTION_PLAYER
	for key in _sleepers:
		if not is_instance_valid(key):
			stale.append(key)
			continue
		var u := key as Unit
		if u == null or u.is_dead():
			stale.append(key)
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		if u._hp_fog_hidden:
			# Скрытый пеленой: будим, когда его место СНОВА освещено, — иначе
			# ему нечем выйти на свет (его тик выключен). Игрок под пеленой не
			# прячется и сюда не попадает
			if fog == null or fog_lit_at(p.x, p.z):
				u.wake_for_lod()
			continue
		if near_view(p):
			u.wake_for_lod()
			continue
		if fog != null and not fog_ours(u.faction) and not fog_lit_at(p.x, p.z):
			u.wake_for_lod()
	for k in stale:
		_sleepers.erase(k)

var player_faction_name: String = "humans"
var ai_faction_name: String     = "humans"

# ── ЦВЕТА ФРАКЦИЙ ────────────────────────────────────────────────────────────
# Выбираются в главном меню, читаются юнитами и зданиями при постройке визуала.
# Раскладка папок и допустимые значения — в scripts/game_settings.gd
const _GS := preload("res://scripts/game_settings.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _BlackBox := preload("res://scripts/BlackBox.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
var player_color: String = _GS.DEFAULT_PLAYER_COLOR
var ai_color: String     = _GS.DEFAULT_AI_COLOR

## Цвет стороны: единая точка, чтобы юниты/здания не разбирали фракцию сами
func color_of(faction: int) -> String:
	if faction >= Constants.FACTION_SIDE3 and side_colors.has(faction):
		return String(side_colors[faction])
	return player_color if faction == Constants.FACTION_PLAYER else ai_color

## Цвета сторон слотов 3–4 (ТЗ 05.12.2026): первые свободные из палитры
## настроек после цветов игрока и красного. Пусто — сторон слотов нет
var side_colors: Dictionary = {}

func _pick_side_colors() -> void:
	side_colors.clear()
	var used: Array = [_GS.normalize_color(player_color), _GS.normalize_color(ai_color)]
	var pref: Array = ["Purple", "Yellow", "Black", "Blue", "Red"]
	for f in Constants.extra_sides:
		for c in pref:
			if not used.has(c):
				side_colors[int(f)] = c
				used.append(c)
				break

## Раса стороны (папка ассетов верхнего уровня)
func race_of(faction: int) -> String:
	if faction >= Constants.FACTION_SIDE3:
		return player_faction_name
	return player_faction_name if faction == Constants.FACTION_PLAYER else ai_faction_name

## Папка спрайтов юнита нужной стороны: "spearman"/"archer"/"worker"/"warrior"
func unit_sprite_folder(faction: int, unit_id: String) -> String:
	return _GS.unit_folder(race_of(faction), color_of(faction), unit_id)

## Путь к спрайту здания нужной стороны ("castle"/"barracks"/"smithy"/"mine")
func building_sprite_path(faction: int, building_id: String) -> String:
	return _GS.building_sprite(race_of(faction), color_of(faction), building_id)

## Картинка НЕДОСТРОЯ. Цвета у неё нет: леса одинаковы у любой стороны
func construction_sprite_path(faction: int, building_id: String) -> String:
	return _GS.construction_sprite(race_of(faction), building_id)

## Картинка РУИН на месте снесённой постройки
func ruin_sprite_path(faction: int, building_id: String) -> String:
	return _GS.ruin_sprite(race_of(faction), building_id)

# Апгрейды раздельны по фракциям: кузница игрока не усиливает врага
var upgrades: Dictionary = {
	Constants.FACTION_PLAYER: {"damage": 0.0, "defense": 0.0, "health": 0.0, "arrow_dmg": 0.0},
	Constants.FACTION_ENEMY:  {"damage": 0.0, "defense": 0.0, "health": 0.0, "arrow_dmg": 0.0},
	Constants.FACTION_GOBLIN: {"damage": 0.0, "defense": 0.0, "health": 0.0, "arrow_dmg": 0.0},
}

func apply_upgrade(faction: int, stat: String, value: float) -> void:
	if upgrades.has(faction) and upgrades[faction].has(stat):
		upgrades[faction][stat] += value

func get_upgrade(faction: int, stat: String) -> float:
	if not upgrades.has(faction):
		return 0.0
	return upgrades[faction].get(stat, 0.0)

# ─────────────────────────────────────────────────────────────────────────────
# УЛУЧШЕНИЯ КУЗНИЦЫ (слоты описаны в scripts/unit_stats_config.gd)
# Бонусы копятся по фракции И типу юнита; юниты читают их ВЖИВУЮ при каждом
# ударе/шаге, поэтому апгрейд действует и на уже стоящие на карте отряды.
# ─────────────────────────────────────────────────────────────────────────────
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GForgeCfgGM := preload("res://scripts/economy/goblin_forge/goblin_forge_config.gd")
const _GobCfgGM := preload("res://scripts/goblin/goblin_config.gd")   # обзор орды для смеха (спринт 18)
const _GSGM := preload("res://scripts/game_settings.gd")
## Древо технологий: нужно двум местам — разбору условий доступа узла
## (research_blockers) и покупке спец-способности отрядом (squad_buy_ability)
const _Forge := preload("res://scripts/forge_config.gd")

# unit_bonuses[faction][unit_id] = {"bonus_attack": 0.0, ...}
var unit_bonuses: Dictionary = {}
# researched[faction] = {upgrade_id: true}
var researched: Dictionary = {}
# ИДУЩИЕ ИССЛЕДОВАНИЯ: researching[faction] = {upgrade_id: true}.
# Ресурсы за слот уже списаны, но бонус ещё не применён — слот занят и
# повторно заказать его нельзя (см. can_research)
var researching: Dictionary = {}

## Суммарный бонус: unit_bonus(FACTION_PLAYER, "spearman", "bonus_attack")
##
## ГОРЯЧИЙ ПУТЬ: читается вживую на каждый шаг и каждый удар каждого бойца.
## `get(key, {})` создавал ЗДЕСЬ ДВА пустых словаря на вызов — значение по
## умолчанию в GDScript вычисляется всегда, даже когда ключ на месте
func unit_bonus(faction: int, unit_id: String, key: String) -> float:
	var per_faction: Variant = unit_bonuses.get(faction)
	if per_faction == null:
		return 0.0
	var per_unit: Variant = (per_faction as Dictionary).get(unit_id)
	if per_unit == null:
		return 0.0
	return (per_unit as Dictionary).get(key, 0.0)

## ── УЛУЧШЕНИЯ ХОЗЯЙСТВА (ТЗ 02.11.2026): eco_levels[faction][key] = ступень ──
## Ветки — unit_stats_config.ECO_UPGRADES (мясо в загоне; дерево/камень/золото
## на складе). Покупка мгновенная, общая на сторону: любая панель загона или
## склада показывает одну и ту же ступень
var eco_levels: Dictionary = {}
signal eco_upgraded(faction: int, key: String, level: int)
const _UpNotifyGM := preload("res://scripts/fx/UpgradeNotify.gd")
## У какой постройки заказана идущая ветка (значок работ, bld_work_icon):
## eco_site[faction][key] = instance id; нет записи — первая постройка рода
var eco_site: Dictionary = {}

func eco_note_site(faction: int, key: String, bld: Node) -> void:
	if bld == null or not is_instance_valid(bld):
		return
	if not eco_site.has(faction):
		eco_site[faction] = {}
	(eco_site[faction] as Dictionary)[key] = bld.get_instance_id()

func eco_level(faction: int, key: String) -> int:
	var per: Variant = eco_levels.get(faction)
	if per == null:
		return 0
	return int((per as Dictionary).get(key, 0))

## Итоговая прибавка ветки у стороны (склад/загон: +доля СДАННОГО ресурса —
## Worker.eco_deposit_mult; train_*: доля времени найма долой)
func eco_bonus(faction: int, key: String) -> float:
	var lvl: int = eco_level(faction, key)
	return 0.0 if lvl <= 0 else _UCfg.eco_bonus_at(key, lvl)

## ── ТЕМП НАЙМА В БАРАКАХ (ТЗ 04.11.2026, ручка perf_config.train_upgrades) ──
## Множитель ВРЕМЕНИ заказа unit_id в постройке building_id: база игрока
## ×TRAIN_BASE_SLOW, ступень ветки train_<род> РЕЖЕТ время на долю итога
## (ТЗ 05.11.2026, п. 6: −20/−35/−50/−60/−70 %; прежнее деление на 1 + темп
## давало −13…−50 % и почти целиком уходило на отыгрыш штрафа ×1.30).
## Крепость, рабочие и противник не затронуты
func train_time_mult(faction: int, building_id: String, unit_id: String) -> float:
	if not _Opt.train_upgrades or faction != Constants.FACTION_PLAYER \
			or not (building_id in _UCfg.TRAIN_UPG_BUILDINGS):
		return 1.0
	var key: String = _UCfg.train_upg_key(unit_id)
	var cut: float = _UCfg.train_time_cut_at(key, eco_level(faction, key)) if not key.is_empty() else 0.0
	return _UCfg.TRAIN_BASE_SLOW * (1.0 - cut)

## Время заказа в секундах по ступени lvl ветки темпа (карточка кнопки: «26 с → 21 с»)
func train_time_at(building_id: String, unit_id: String, lvl: int) -> float:
	var t: float = float(_UCfg.train_cfg(building_id, unit_id).get("time", 10.0))
	var key: String = _UCfg.train_upg_key(unit_id)
	return t * _UCfg.TRAIN_BASE_SLOW * (1.0 - _UCfg.train_time_cut_at(key, lvl))

## Цена заказа с надбавкой ветки темпа найма (мясо и золото) и скидкой рабочих.
## ОДНА функция для списания (Building.train_from_config) и для карточки в HUD
func train_cost_for(faction: int, building_id: String, unit_id: String) -> Dictionary:
	var disc: float = unit_bonus(faction, "worker", "bonus_hire_cost")
	var cost: Dictionary = _UCfg.train_cost_discounted(building_id, unit_id, disc)
	if not _Opt.train_upgrades or faction != Constants.FACTION_PLAYER \
			or not (building_id in _UCfg.TRAIN_UPG_BUILDINGS):
		return cost
	var key: String = _UCfg.train_upg_key(unit_id)
	if key.is_empty():
		return cost
	var k: float = 1.0 + _UCfg.train_cost_add_at(key, eco_level(faction, key))
	if k <= 1.0:
		return cost
	for r in [Constants.RESOURCE_FOOD, Constants.RESOURCE_GOLD]:
		if cost.has(r):
			cost[r] = float(round(float(cost[r]) * k))
	return cost

## Следующая ступень ({} — предел)
func eco_next(faction: int, key: String) -> Dictionary:
	var d: Variant = _UCfg.ECO_UPGRADES.get(key)
	if d == null:
		return {}
	var levels: Array = d["levels"]
	var lvl: int = eco_level(faction, key)
	if lvl >= levels.size():
		return {}
	# Ступенчатая цена складов и загона (ТЗ 22.12.2026, eco_steep): ветки ресурсов
	if _Opt.eco_steep and (d as Dictionary).has("res"):
		var out: Dictionary = (levels[lvl] as Dictionary).duplicate()
		var k: float = float(_UCfg.ECO_LEVEL_MULT[mini(lvl, _UCfg.ECO_LEVEL_MULT.size() - 1)])
		for ck in ["cost_wood", "cost_stone", "cost_gold", "cost_food"]:
			if out.has(ck):
				out[ck] = roundf(float(out[ck]) * k / 50.0) * 50.0
		return out
	return levels[lvl] as Dictionary

func eco_max(key: String) -> int:
	var d: Variant = _UCfg.ECO_UPGRADES.get(key)
	return 0 if d == null else (d["levels"] as Array).size()

## Цена следующей ступени в формате ResourceManager ({res: amount})
func eco_cost(faction: int, key: String) -> Dictionary:
	var nxt: Dictionary = eco_next(faction, key)
	var out: Dictionary = {}
	for pair in [["cost_wood", Constants.RESOURCE_WOOD], ["cost_stone", Constants.RESOURCE_STONE],
			["cost_gold", Constants.RESOURCE_GOLD], ["cost_food", Constants.RESOURCE_FOOD]]:
		var v: float = float(nxt.get(pair[0], 0.0))
		if v > 0.0:
			out[pair[1]] = int(v)
	return out

## Купить следующую ступень: false — предел или не по карману
func eco_buy(faction: int, key: String, host: Node = null) -> bool:
	if eco_next(faction, key).is_empty():
		return false
	# Общая очередь здания (ТЗ 17.12.2026, bld_queue_unified): заказ из панели
	# постройки встаёт в ЕЁ очередь; без постройки (стенды) — прежний путь, но
	# не поверх уже заказанного в чьей-то очереди
	if _Opt.bld_queue_unified:
		if host != null and is_instance_valid(host) and host is Building and (host as Building).bq_on():
			# Склады (и загоны) ведут ОДНУ очередь улучшений на всех
			var hb: Building = bq_host(host as Building, true)
			var ok_b: bool = hb.bq_add("eco", key)
			if ok_b:
				_bq_host_id[_bq_host_key(hb)] = hb.get_instance_id()
			return ok_b
		if not bq_locate(faction, "eco", key).is_empty():
			return false
	var c: Dictionary = eco_cost(faction, key)
	if not ResourceManager.can_afford(faction, c):
		return false
	if eco_busy(faction, key):
		return false
	ResourceManager.spend(faction, c)
	# Не мгновенно (ТЗ 02.11.2026, вечер): цена списана, ступень включится по
	# таймеру, как укрепление башни; прогресс — радар на кнопке
	var t: float = maxf(float(eco_next(faction, key).get("time", ECO_UPG_TIME)), 0.01)
	if not eco_research.has(faction):
		eco_research[faction] = {}
	(eco_research[faction] as Dictionary)[key] = [t, t]
	eco_research_started.emit(faction, key)
	return true

## ── ОБЩАЯ ОЧЕРЕДЬ ЗДАНИЯ (ТЗ 17.12.2026, bld_queue_unified; Building.bq_*) ──
## Где у стороны заказано улучшение: [постройка, место в очереди] или [].
## only — искать в одной постройке (оборона — у каждой своя). Зовётся по
## клику и при сборке панели, не покадрово
func bq_locate(faction: int, kind: String, key: String = "", only: Node = null) -> Array:
	if not _Opt.bld_queue_unified:
		return []
	if only != null:
		var oi: int = (only as Building).bq_find(kind, key)
		return [] if oi < 0 else [only, oi]
	for b in get_tree().get_nodes_in_group(Constants.building_group(faction)):
		if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
			continue
		var i: int = (b as Building).bq_find(kind, key)
		if i >= 0:
			return [b, i]
	return []

## ── ОДНА ОЧЕРЕДЬ УЛУЧШЕНИЙ НА ВСЕ СКЛАДЫ (ТЗ 19.12.2026, eco_queue_shared) ──
## Улучшения хозяйства общие на сторону, а очередь была у каждого склада своя:
## дерево на одном и камень на другом шли разом, и в панели второго склада
## очередь первого не была видна. Хозяин очереди — склад, с которого начали;
## пока в его очереди есть улучшение, заказы с любого склада встают к нему,
## панель любого склада показывает его очередь, значок работ — над ним.
## scan — искать хозяина обходом построек (по клику/сборке панели, не покадрово)
var _bq_host_id: Dictionary = {}

func _bq_host_key(bld: Building) -> int:
	return int(bld.faction) * 1000003 + String(bld.building_id).hash() % 1000003

func bq_host(bld: Building, scan: bool = false) -> Building:
	if not _Opt.eco_queue_shared or bld == null or not is_instance_valid(bld) or not bld.bq_on() \
			or not _UCfg.ECO_UPGRADE_SITES.has(String(bld.building_id)):
		return bld
	var key: int = _bq_host_key(bld)
	var hv: Variant = _bq_host_id.get(key)
	if hv != null:
		var o = instance_from_id(int(hv))
		if o != null and is_instance_valid(o) and o is Building and not (o as Building).is_dead() \
				and (o as Building).bq_has_upg():
			return o
		_bq_host_id.erase(key)
	if scan:
		for b in get_tree().get_nodes_in_group(Constants.building_group(bld.faction)):
			if b == null or not is_instance_valid(b) or not (b is Building) or (b as Building).is_dead():
				continue
			if String((b as Building).building_id) == String(bld.building_id) and (b as Building).bq_has_upg():
				_bq_host_id[key] = (b as Building).get_instance_id()
				return b
	return bld

## Улучшение заказано в чьей-то очереди и ещё ждёт (кнопка «в очереди»)
func bq_waiting(faction: int, kind: String, key: String = "", only: Node = null) -> bool:
	var loc: Array = bq_locate(faction, kind, key, only)
	return not loc.is_empty() and not bool((((loc[0] as Building).production_queue[int(loc[1])]) as Dictionary).get("started", false))

## Запуск уже ОПЛАЧЕННОЙ ступени хозяйства (цена списана при заказе в очередь)
func eco_start_paid(faction: int, key: String) -> bool:
	if eco_next(faction, key).is_empty() or eco_busy(faction, key):
		return false
	var t: float = maxf(float(eco_next(faction, key).get("time", ECO_UPG_TIME)), 0.01)
	if not eco_research.has(faction):
		eco_research[faction] = {}
	(eco_research[faction] as Dictionary)[key] = [t, t]
	eco_research_started.emit(faction, key)
	return true

## Время улучшения хозяйства по умолчанию (ступень без поля "time"), с
const ECO_UPG_TIME := 30.0
## Идущие улучшения: eco_research[faction][key] = [осталось, всего], с
var eco_research: Dictionary = {}
signal eco_research_started(faction: int, key: String)

func eco_busy(faction: int, key: String) -> bool:
	var per: Variant = eco_research.get(faction)
	return per != null and (per as Dictionary).has(key)

## Доля готовности 0..1 (0 — не идёт)
func eco_progress(faction: int, key: String) -> float:
	var per: Variant = eco_research.get(faction)
	if per == null:
		return 0.0
	var r: Variant = (per as Dictionary).get(key)
	if r == null:
		return 0.0
	return clampf(1.0 - float(r[0]) / maxf(float(r[1]), 0.01), 0.0, 1.0)

## Отмена с возвратом цены (ПКМ по кнопке)
func eco_cancel(faction: int, key: String) -> bool:
	if _Opt.bld_queue_unified:
		var loc: Array = bq_locate(faction, "eco", key)
		if not loc.is_empty():
			return (loc[0] as Building).cancel_order_at(int(loc[1]))
	if not eco_busy(faction, key):
		return false
	var c: Dictionary = eco_cost(faction, key)
	for k in c:
		ResourceManager.add_resource(faction, int(k), float(c[k]))
	(eco_research[faction] as Dictionary).erase(key)
	eco_research_started.emit(faction, key)
	return true

## Такт физики: часы идущих улучшений (игровое время — пауза их стопорит)
func eco_tick(delta: float) -> void:
	if eco_research.is_empty():
		return
	for f in eco_research.keys():
		var per: Dictionary = eco_research[f]
		for key in per.keys():
			var r: Array = per[key]
			r[0] = float(r[0]) - delta
			if float(r[0]) <= 0.0:
				per.erase(key)
				eco_set_level(int(f), String(key), eco_level(int(f), String(key)) + 1)
				_UpNotifyGM.done(int(f), _UpNotifyGM.eco_kind(String(key)))
		if per.is_empty():
			eco_research.erase(f)

func eco_set_level(faction: int, key: String, lvl: int) -> void:
	if not eco_levels.has(faction):
		eco_levels[faction] = {}
	var lv: int = clampi(lvl, 0, eco_max(key))
	(eco_levels[faction] as Dictionary)[key] = lv
	eco_upgraded.emit(faction, key, lv)

func is_researched(faction: int, upgrade_id: String) -> bool:
	var done: Dictionary = researched.get(faction, {})
	return done.get(upgrade_id, false)

## Исследуется ли слот прямо сейчас
func is_researching(faction: int, upgrade_id: String) -> bool:
	var busy: Dictionary = researching.get(faction, {})
	return busy.get(upgrade_id, false)

## Доступен ли слот (не куплен, не в работе и выполнено условие requires)
func can_research(faction: int, upgrade_id: String) -> bool:
	var slot: Dictionary = _UCfg.get_upgrade_slot(upgrade_id)
	if slot.is_empty() or is_researched(faction, upgrade_id):
		return false
	if is_researching(faction, upgrade_id):
		return false
	# Кузница орды на весь матч (ручка goblin_forge_ages): поздние ряды открываются по часам партии
	if _Opt.goblin_forge_ages and upgrade_id.begins_with("gforge_") \
			and not _GForgeCfgGM.row_open(slot, goblin_forge_clock()):
		return false
	return research_blockers(faction, slot).is_empty()

## Часы партии для сроков рядов кузницы орды; −1 — партии нет (стенд без Main): ряды открыты
func goblin_forge_clock() -> float:
	if main != null and is_instance_valid(main) and "_match_clock" in main:
		return float(main._match_clock)
	return -1.0

## ЧЕГО ИМЕННО НЕ ХВАТАЕТ, чтобы узел открылся — список id, а не просто «нельзя».
## Всплывающее окно древа обязано назвать причину («нужно изучить ряд целиком»),
## а не молча показать серую иконку; can_research() — это же самое, сведённое
## к bool. Пустой список = узел доступен.
##
## Виды условий:
##   requires        — одиночный предшественник СТАРЫХ слотов (UPGRADE_SLOTS)
##   prerequisites   — родители узла древа по ВЕРТИКАЛЬНОЙ стрелке, нужны ВСЕ
##   link_ids        — соседи по ГОРИЗОНТАЛЬНОЙ стрелке. АЛЬТЕРНАТИВНЫЙ вход:
##                     любой изученный сосед открывает узел вместо вертикали
##   row_gate        — только колонка D: весь её ряд A+B+C должен быть изучен.
##                     Это не стрелка, а отдельное правило (заказ владельца:
##                     «1D закрыта, пока не исследованы 1A + 1B + 1C»)
##
## ── ПРАВИЛО ГРАФА: ТОЛЬКО ПО ВИДИМОЙ СТРЕЛКЕ ────────────────────────────────
## Заказ владельца: «переход разрешён строго при наличии видимой стрелки; если
## от изученной технологии идёт стрелка вбок — можно шагнуть вбок». То есть
## вертикальная и горизонтальная стрелки равноправны как ПУТИ ВХОДА, и хватает
## ЛЮБОГО из них: узел открыт, если пришли сверху (все prerequisites) ИЛИ сбоку
## (хотя бы один сосед по link_ids).
##
## ИМЕННО ИЛИ, А НЕ И. Горизонтальные стрелки на схеме двусторонние: 2a связан
## с 2b, а 2b — с 2a. Требуй они друг друга, обе ячейки были бы заперты навсегда
## (это и был прежний довод «link — украшение»). Как альтернативный вход
## двусторонность безвредна по построению — она только разрешает.
##
## row_gate складывается с этим как и раньше: колонка D открывается рядом
## целиком, боковых стрелок у неё нет вовсе.
func research_blockers(faction: int, slot: Dictionary) -> Array:
	var missing: Array = []
	var req: String = String(slot.get("requires", ""))
	if not req.is_empty() and not is_researched(faction, req):
		missing.append(req)
	# ШАГ ВБОК: сосед по горизонтальной стрелке уже изучен — вертикаль не нужна
	var sideways := false
	for l in slot.get("link_ids", []):
		if is_researched(faction, String(l)):
			sideways = true
			break
	# НАИСКОСЬ (ТЗ 14.11.2026, forge_links_all): изучен сосед ряда выше
	if not sideways:
		for dg in slot.get("diag_ids", []):
			if is_researched(faction, String(dg)):
				sideways = true
				break
	if not sideways:
		for p in slot.get("prerequisites", []):
			var pid: String = String(p)
			if not is_researched(faction, pid):
				missing.append(pid)
	for g in slot.get("row_gate", []):
		var gid: String = String(g)
		if not is_researched(faction, gid):
			missing.append(gid)
	return missing

## НАЧАТЬ исследование: списывает ресурсы и помечает слот занятым.
## Возвращает время исследования в секундах (0.0 = мгновенно) или -1.0,
## если слот недоступен либо не хватило ресурсов.
## Бонусы применяет finish_research() — его вызывает Кузница по таймеру.
func start_research(faction: int, upgrade_id: String) -> float:
	if not can_research(faction, upgrade_id):
		return -1.0
	var slot: Dictionary = _UCfg.get_upgrade_slot(upgrade_id)
	if not ResourceManager.spend(faction, _UCfg.upgrade_cost(slot)):
		return -1.0
	if not researching.has(faction):
		researching[faction] = {}
	(researching[faction] as Dictionary)[upgrade_id] = true
	return _UCfg.upgrade_research_time(slot)

## ЗАВЕРШИТЬ исследование: копит бонусы и мгновенно поднимает HP уже
## существующим юнитам. Ресурсы списаны раньше, в start_research().
func finish_research(faction: int, upgrade_id: String) -> void:
	var slot: Dictionary = _UCfg.get_upgrade_slot(upgrade_id)
	if slot.is_empty():
		return
	if researching.has(faction):
		(researching[faction] as Dictionary).erase(upgrade_id)
	if is_researched(faction, upgrade_id):
		return
	_accumulate_upgrade(faction, slot, upgrade_id)
	# «Фаланга» доизучена, пока отряд уже стоит в [S]: копья опускаются сразу,
	# а не со следующим событием позы (ТЗ 14.10.2026, п. 6)
	if upgrade_id == "spearman_1d":
		for n in get_tree().get_nodes_in_group(Constants.unit_group(faction)):
			if n != null and is_instance_valid(n) and n is Spearman:
				(n as Unit).mark_pose_dirty()
				(n as Unit)._wake_process()
	research_finished.emit(faction, upgrade_id)

## ── БОНУСНЫЙ СТОЛБЕЦ ДАРОМ БОЛЬШЕ НЕ ВЫДАЁТСЯ (ТЗ-B 19.09.2026) ────────────
## Заказ: «улучшения НЕ должны выдаваться автоматически при открытии ряда,
## каждый узел покупается последовательно за ресурсы». Колонка D монаха
## получила цену и время (forge_config), а этот путь — история: он не
## зовётся ниоткуда и оставлен только стендам, проверяющим, что бесплатных
## узлов в древе не осталось (_grant_row_bonuses выходит на первой же цене)
## Заказ 13.09.2026 (ветка монаха): изучены все три узла ряда — четвёртый
## открывается без цены и без времени. Проверка идёт ПО ФАКТУ (изучены ли все
## три ячейки ряда), а не по событию «закончился третий»: вторым способом
## бонус терялся бы у того, кто изучал ряд не по порядку или загрузил партию
## с двумя узлами из трёх.
##
## ПЛАТНЫЙ УЗЕЛ СЮДА НЕ ПОПАДАЕТ ВОВСЕ. Если владелец однажды впишет в
## бонусную ячейку цену, выдача даром стала бы подарком в обход склада —
## поэтому нулевая цена здесь не предположение, а условие
func _grant_row_bonuses(faction: int, just_done: String) -> void:
	var sep: int = just_done.rfind("_")
	if sep <= 0:
		return
	var tab: String = just_done.substr(0, sep)
	for cell in _Forge.cells():
		var c: String = String(cell)
		if not c.ends_with("d"):
			continue
		var bid: String = _Forge.node_id(tab, c)
		if is_researched(faction, bid):
			continue
		var slot: Dictionary = _UCfg.get_upgrade_slot(bid)
		if slot.is_empty():
			continue
		if float(slot.get("cost_gold", 0.0)) > 0.0 \
			or float(slot.get("cost_wood", 0.0)) > 0.0 \
			or float(slot.get("cost_stone", 0.0)) > 0.0:
			continue
		var ready := true
		for need in _Forge.ability_row_cells(c):
			if not is_researched(faction, _Forge.node_id(tab, String(need))):
				ready = false
				break
		if not ready:
			continue
		if researching.has(faction):
			(researching[faction] as Dictionary).erase(bid)
		_accumulate_upgrade(faction, slot, bid)

## ОТМЕНИТЬ исследование: снимает пометку «в работе» и возвращает 100% цены.
## Возврат полный и без штрафа — по прямому требованию владельца: игрок ткнул
## не в тот слот, и наказывать его за это нечем.
## Уже ЗАВЕРШЁННОЕ исследование не отменяется (бонус уже разошёлся по юнитам —
## откатить его нечем), поэтому false.
func cancel_research(faction: int, upgrade_id: String) -> bool:
	if not is_researching(faction, upgrade_id):
		return false
	(researching[faction] as Dictionary).erase(upgrade_id)
	var slot: Dictionary = _UCfg.get_upgrade_slot(upgrade_id)
	if slot.is_empty():
		return true
	var costs: Dictionary = _UCfg.upgrade_cost(slot)
	for type in costs.keys():
		ResourceManager.add_resource(faction, int(type), float(costs[type]))
	return true

## ── НОВАЯ ПАРТИЯ: ИССЛЕДОВАНИЯ С НУЛЯ (ТЗ 11.10.2026, кузница «В очереди (-1)»)
## researched / researching / unit_bonuses живут в АВТОЗАГРУЗКЕ и переживали
## «Играть заново» и загрузку: заказ, шедший в прошлой партии, оставался
## отметкой «в работе» без кузницы-владельца — карточка писала «В очереди
## (-1)», узел нельзя было ни заказать, ни отменить, а всё, что от него
## зависит, стояло закрытым. Изученное прошлой партии к тому же давало бонусы
## новой (а загрузка сохранения складывала их второй раз). Зовёт
## Main.start_game до раздачи стартовых составов и до SaveLoadManager.apply
func reset_research() -> void:
	researched.clear()
	researching.clear()
	eco_levels.clear()
	eco_research.clear()
	unit_bonuses.clear()
	worker_alert.clear()     # колокол тревоги — свой на каждую партию (ТЗ 20.10.2026)
	for f in upgrades:
		for k in (upgrades[f] as Dictionary):
			(upgrades[f] as Dictionary)[k] = 0.0
	bonus_version += 1

## Кузница фракции, у которой слот стоит в работе или в очереди (null — ничья)
func research_owner(faction: int, upgrade_id: String) -> Node:
	for b in get_tree().get_nodes_in_group(Constants.building_group(faction)):
		# Кузница гоблинов (ТЗ 28.10.2026) держит очередь тем же методом queue_position
		if is_instance_valid(b) and (b is Smithy or b.has_method("queue_position")) \
				and not (b as Building).is_dead() and int(b.call("queue_position", upgrade_id)) >= 0:
			return b
	return null

## СИРОТА — слот помечен «в работе», но ни одна живая кузница его не держит
## (снесли посреди исследования, состояние прошлой партии). Снимается с полным
## возвратом цены: заплачено, а исследовать уже некому. true — снят
func drop_orphan_research(faction: int, upgrade_id: String) -> bool:
	if not is_researching(faction, upgrade_id) or research_owner(faction, upgrade_id) != null:
		return false
	return cancel_research(faction, upgrade_id)

## Мгновенная покупка (без таймера). Оставлено для внешнего кода и тестов.
func research_upgrade(faction: int, upgrade_id: String) -> bool:
	if not can_research(faction, upgrade_id):
		return false
	var slot: Dictionary = _UCfg.get_upgrade_slot(upgrade_id)
	if not ResourceManager.spend(faction, _UCfg.upgrade_cost(slot)):
		return false
	_accumulate_upgrade(faction, slot, upgrade_id)
	return true

## ВЕРСИЯ ТАБЛИЦЫ БОНУСОВ. Бойцы читают бонусы вживую, но меняются те лишь по
## факту купленного улучшения — за всю партию считанные разы. Юнит запоминает
## посчитанную скорость и версию, при которой считал (см. Unit._effective_speed):
## пока номер не сменился, лезть в словари незачем
var bonus_version: int = 0

func _accumulate_upgrade(faction: int, slot: Dictionary, upgrade_id: String) -> void:
	if not unit_bonuses.has(faction):
		unit_bonuses[faction] = {}
	bonus_version += 1
	var per_faction: Dictionary = unit_bonuses[faction]

	for unit_id in _UCfg.STATS.keys():
		var uid: String = String(unit_id)
		if not _UCfg.slot_applies_to(slot, uid):
			continue
		if not per_faction.has(uid):
			per_faction[uid] = {}
		var acc: Dictionary = per_faction[uid]
		for key in _UCfg.BONUS_KEYS:
			var k: String = String(key)
			var v: float  = slot.get(k, 0.0)
			if v != 0.0:
				acc[k] = float(acc.get(k, 0.0)) + v

	if not researched.has(faction):
		researched[faction] = {}
	(researched[faction] as Dictionary)[upgrade_id] = true

	# HP — единственный бонус, который нельзя прочитать «вживую»: поднимаем
	# максимум и текущее здоровье уже существующим юнитам прямо сейчас
	var hp_bonus: float = slot.get("bonus_health", 0.0)
	if hp_bonus != 0.0:
		_apply_health_bonus_now(faction, slot, hp_bonus)
	# ДАЛЬНОСТЬ — ровно тот же случай, что и HP, и по той же причине: она лежит
	# полем и читается в горячих ветках, а не спрашивается у GameManager на
	# каждый скан (см. Unit._ready). Новорождённые получают её сами
	var rng_bonus: float = slot.get("bonus_range", 0.0)
	if rng_bonus != 0.0:
		_apply_range_bonus_now(faction, slot, rng_bonus)

func _apply_health_bonus_now(faction: int, slot: Dictionary, hp_bonus: float) -> void:
	var tree := get_tree()
	if tree == null:
		return
	for n in tree.get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.faction != faction or u.is_dead():
			continue
		if not _UCfg.slot_applies_to(slot, u.stat_id):
			continue
		u.max_health     += hp_bonus
		u.current_health += hp_bonus
		u._soa_push_stats()

func _apply_range_bonus_now(faction: int, slot: Dictionary, rng: float) -> void:
	var tree := get_tree()
	if tree == null:
		return
	for n in tree.get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.faction != faction or u.is_dead():
			continue
		if not _UCfg.slot_applies_to(slot, u.stat_id):
			continue
		# Потолок держится и здесь: исследование выдаётся уже стоящим на карте,
		# и без зажима именно этот путь и уводил дальность за все пределы
		# (см. Unit.clamp_attack_range)
		u.attack_range = u.clamp_attack_range(u.attack_range + rng)
		u._soa_push_stats()

## Эпоха реестра пунктов сдачи (ТЗ 30.11.2026, п. 1): растёт на каждой
## постройке/сносе склада. Рабочий с грузом сверяет её с запомненной и
## перевыбирает склад ТОЛЬКО по событию, а не опросом (Worker._ret_target)
var dropoff_epoch: int = 0

func register_dropoff(faction: int, building: Node3D) -> void:
	if not dropoffs.has(faction):
		dropoffs[faction] = []
	dropoffs[faction].append(building)
	dropoff_epoch += 1

func unregister_dropoff(faction: int, building: Node3D) -> void:
	if dropoffs.has(faction):
		dropoffs[faction].erase(building)
	dropoff_epoch += 1

## Поисков склада — зонд qa_class_audit (одно целое)
var dropoff_lookups: int = 0
func get_nearest_dropoff(faction: int, from_pos: Vector3) -> Node3D:
	dropoff_lookups += 1
	if not dropoffs.has(faction) or dropoffs[faction].is_empty():
		return null
	var nearest: Node3D = null
	var best_dist := INF
	for b in dropoffs[faction]:
		if not is_instance_valid(b):
			continue
		var d = from_pos.distance_to(b.global_position)
		if d < best_dist:
			best_dist = d
			nearest = b
	return nearest

## ── ЩЕЛЧОК ВЫДЕЛЕНИЯ ───────────────────────────────────────────────────────
## Здание и отряд звучат по-разному (click1 / click3). Точка выбрана здесь,
## потому что это ЕДИНСТВЕННАЯ воронка выделения: клик, рамка, горячая группа,
## виджет бездельников и плашка отрядов приходят все сюда. На кнопках панели
## пришлось бы вешать звук пять раз и один всё равно бы забылся.
##
## Звучит только на РЕАЛЬНУЮ смену набора: панель пересобирается и на обычном
## обновлении (например, при потере бойца), а щёлкать на это нельзя
var _sel_sig: String = ""

## Подпись набора + что в нём есть. Возвращает [сменилась ли, есть здание,
## есть юнит] и запоминает подпись
func _selection_sig(units: Array) -> Array:
	var sig := ""
	var has_building := false
	var has_unit := false
	_sel_building_id = ""
	for n in units:
		if not is_instance_valid(n):
			continue
		var nd := n as Node
		if int(nd.get("faction")) != Constants.FACTION_PLAYER:
			continue
		if nd is Building:
			has_building = true
			if _sel_building_id == "":
				_sel_building_id = String((nd as Building).building_id)
		elif nd is Unit:
			has_unit = true
		sig += str(nd.get_instance_id()) + ","
	var changed: bool = sig != _sel_sig
	_sel_sig = sig
	return [changed, has_building, has_unit]

## Первое здание последнего выделения — по нему выбирается щелчок
var _sel_building_id: String = ""
## Щелчок по типу здания (спринт 18): крепость — лук, бараки — рычаг, кузница —
## дверь, остальные — общий. Таблица — событие банка интерфейса
const PICK_BY_BUILDING := {
	"castle": "pick_castle", "barracks": "pick_barracks", "smithy": "pick_smithy",
}
static func pick_event_for(building_id: String) -> String:
	return String(PICK_BY_BUILDING.get(building_id, "pick_building"))

func _selection_click_sfx(units: Array) -> void:
	var r: Array = _selection_sig(units)
	# ── РАБОЧИЕ: РОТАЦИЯ ОТКЛИКОВ (ТЗ 24.10.2026) ──────────────────────────
	# Выделение только из своих рабочих звучит ступенями (короткий щелчок →
	# штатный → пауза, см. AudioManager.worker_ack) — и, в отличие от
	# прочих, звучит И НА ПОВТОРНЫЙ клик по тем же рабочим: «щёлкнул третий
	# раз» и есть повод для голоса, а подпись набора при этом не меняется.
	# Сюда приходят только клики игрока (тихие пути — silent — сюда не идут).
	# Обход набора — событие клика, не покадровый путь
	if bool(r[2]) and not bool(r[1]):
		var only_workers := true
		for n in units:
			if not is_instance_valid(n):
				continue
			if int((n as Node).get("faction")) != Constants.FACTION_PLAYER:
				continue
			if not (n is Worker):
				only_workers = false
				break
		if only_workers:
			AudioManager.worker_ack("pick")
			return
	if not bool(r[0]):
		return
	if bool(r[1]):
		AudioManager.play_ui(pick_event_for(_sel_building_id))
	elif bool(r[2]):
		AudioManager.play_ui("pick_squad")
		# Клич отряда людей при выборе (пакет 27.11.2026): окно 10 с
		if _Opt.sound_pack_1127:
			AudioManager.play_voice("squad_pick")

## ── СКОЛЬКО БОЙЦОВ РЕАЛЬНО ХОДЯТ ───────────────────────────────────────────
## Число шардов выводится ОТСЮДА, а не из размера реестра. Спящая деревня
## гоблинов — это восемь сотен бойцов, которые стоят и не тикают вовсе; считая
## их, игра уходила в два шарда с первой секунды партии, то есть все ОСТАЛЬНЫЕ
## начинали двигаться тридцать раз в секунду вместо шестидесяти ни за что.
## Счётчик ведётся событиями (сон/пробуждение), а не обходом армии
var dormant_units: int = 0

func active_units() -> int:
	return maxi(_live_units.size() - dormant_units, 0)

func note_dormant(on: bool) -> void:
	dormant_units = maxi(dormant_units + (1 if on else -1), 0)

## silent = true — выделение произошло НЕ по клику игрока, а само: игра выбрала
## заложенный фундамент, достроенный замок, отряд после награды. Щёлкать на это
## нельзя — звук выделения означает «игрок ткнул в объект», и паразитный клик
## при закладке крепости владелец услышал сразу
func on_selection_changed(units: Array, silent: bool = false) -> void:
	if main != null and main.selection_manager != null:
		main.selection_manager.flush_sel_decals()
	if silent:
		# Подпись всё равно запоминаем: иначе СЛЕДУЮЩЕЕ обновление той же
		# панели прозвучит как новое выделение
		_selection_sig(units)
	else:
		_selection_click_sfx(units)
	if main and main.has_method("on_selection_changed"):
		main.on_selection_changed(units)

## Открылась/закрылась карточка разведки чужого отряда. Отдельный канал от
## выделения намеренно: разведанный отряд НЕ выделен и приказов не получает
## (см. SelectionManager.recon_units)
func on_recon_changed(units: Array) -> void:
	if main and main.has_method("on_recon_changed"):
		main.on_recon_changed(units)

# ─────────────────────────────────────────────────────────────────────────────
# ОТРЯДЫ (SQUADS) — ЕДИНИЦА УПРАВЛЕНИЯ
# ═════════════════════════════════════════════════════════════════════════════
# Игра оперирует ОТРЯДАМИ, а не отдельными бойцами: выделяется отряд целиком,
# приказы получает отряд целиком. Одиночного солдата выделить нельзя.
#
# Отряд заводится ОДИН РАЗ на заказ найма (Building.queue_unit) и живёт, пока
# в нём есть хоть один живой боец. Рабочий — отряд из одного человека
# (так игрок может отдать ему приказ, не ломая правило «только отряды»).
#
# Здесь намеренно НЕТ узлов: отряд — это запись в словаре. Ни _process,
# ни лишних Node3D в дереве на 450 бойцов.
#   squads[id] = {"id", "faction", "type", "members": Array[Unit]}
# ─────────────────────────────────────────────────────────────────────────────
# ═════════════════════════════════════════════════════════════════════════════
# СЛЕПОК, ЖДУЩИЙ ЗАГРУЗКИ
# ═════════════════════════════════════════════════════════════════════════════
# ЛЕЖИТ В АВТОЗАГРУЗКЕ, ПОТОМУ ЧТО ПЕРЕЖИВАЕТ СМЕНУ СЦЕНЫ. Загрузка партии — это
# перезапуск Main.tscn с заранее известным зерном мира: положить слепок в саму
# сцену нельзя, её как раз и сносят. Пустой словарь означает «обычный старт».
# Читает и очищает его Main (см. Main._ready / start_game).
var pending_load: Dictionary = {}

var squads: Dictionary = {}
var _next_squad_id: int = 1

## Завести новый отряд и вернуть его id.
## kills/level/pending/bonuses — система ветеранства (см. ниже)
## ═══ ЛЕНТА ФРОНТА (проект 27.11.2026, этапы 0-1: расчёт и отладка) ═════════
## Ядро (ArmyCore.FrontPass) раз в FRONT_PERIOD_MS считает фронт каждого
## отряда в контакте и пояс каждой строки. Бой и шаг эти колонки НЕ читают —
## этапы 2-4 включаются отдельными ручками после замера.
## Глубина пояса удара — решение владельца 27.11: копья и простая конница —
## 2 ряда, мечи и прочие — 1 ряд
const FRONT_PHASES := 15           # цикл расчёта — 15 физкадров (4 раза в секунду), контакт строк — долями по кадрам
const FRONT_REACH_SLACK := 0.6     # запас к длине оружия: «чужой в досягаемости», м
const FRONT_MELEE_CAP := 1.4       # потолок длины для признака контакта: фронт — по телам, а не по длине оружия, м
const FRONT_GAP_HALF := 0.6        # от F (середина между линиями) до своего первого ряда, м
const FRONT_SUPPORT_ROWS := 2.0    # глубина подпора в рядах
const FRONT_INHERIT_R := 10.0      # отряд без контакта встаёт резервом за отрядом в ленте не дальше (центр до центра), м
const FRONT_COHERENCE := 0.35      # ниже — враг со всех сторон, фронта нет
var front_recs: PackedFloat32Array = PackedFloat32Array()
var front_bands_snap: PackedByteArray = PackedByteArray()
var front_passes: int = 0
const FRONT_REC := 15              # полей в записи фронта (ArmyCore.FbRec)
const FRONT_HOLD_KINDS := {"spearman": true, "warrior": true, "swordsman": true, "horseman": true,
	"goblin_spearman": true, "goblin_rider": true}
var front_depth_snap: PackedFloat32Array = PackedFloat32Array()
var front_rec_of: Dictionary = {}  # отряд → смещение его записи в front_recs
## ── ЛЕНТА ФРОНТА, ЭТАП 3: ВЕС ГЛУБИНЫ (ручка front_band_press) ──────────────
## Под удержанием бьёт узкий пояс, а давит вся колонна: толчок удара бойца
## × sqrt(все в ленте отряда и в цепочке резерва за ним / бойцов пояса удара),
## не больше FRONT_PRESS_MAX; вес отряда в узле свалки × (1 + подпирающие/свои)
const FRONT_PRESS_MAX := 2.5
func front_press(sid: int) -> float:
	var off: Variant = front_rec_of.get(sid)
	if off == null:
		return 1.0
	var o: int = off
	if front_recs[o + 11] != 0.0:
		return 1.0
	var ns: float = maxf(front_recs[o + 8], 1.0)
	return clampf(sqrt((ns + front_recs[o + 9] + front_recs[o + 10] + front_recs[o + 14]) / ns), 1.0, FRONT_PRESS_MAX)
func front_backing(sid: int) -> float:
	var off: Variant = front_rec_of.get(sid)
	if off == null:
		return 0.0
	var o: int = off
	return front_recs[o + 14] if front_recs[o + 11] == 0.0 else 0.0
var _front_next_ms: int = 0

static func front_strike_rows(kind: String) -> int:
	if kind.contains("spear") or kind.contains("pike") or kind == "horseman" or kind == "goblin_rider":
		return 2
	return 1

static func front_row_gap(kind: String) -> float:
	if kind.begins_with("goblin") or kind.begins_with("pig") or kind.begins_with("big_goblin"):
		return _GobCfgGM.SQUAD_SPACING
	return 0.55 * _UCfg.formation_spacing_mult(kind)

static func front_strike_depth(kind: String) -> float:
	return FRONT_GAP_HALF + (float(front_strike_rows(kind)) - 0.5) * front_row_gap(kind)

func _front_tick() -> void:
	var rv: Variant = army.front_pass(FRONT_REACH_SLACK, FRONT_MELEE_CAP,
		FRONT_GAP_HALF + 0.5 * 0.55, FRONT_SUPPORT_ROWS, FRONT_INHERIT_R, FRONT_COHERENCE,
		FRONT_PHASES, army_ticks % FRONT_PHASES)
	# Пустой ответ промежуточной фазы приходит пустым массивом, а не null
	if army_ticks % FRONT_PHASES != FRONT_PHASES - 1:
		return
	front_recs = rv
	front_passes += 1
	army.set_front_skip_sep(_Opt.front_band_hold and _Opt.front_band_skip_sep)
	if _Opt.tag_meter or _Opt.front_band_hold:
		front_bands_snap = army.front_bands()
	if _Opt.front_band_hold:
		front_depth_snap = army.front_depths()
		front_rec_of.clear()
		var fq := 0
		var fn: int = front_recs.size()
		while fq + 14 < fn:
			front_rec_of[int(front_recs[fq])] = fq
			fq += FRONT_REC
		if _Opt.rear_flank_join and front_passes % FJ_EVERY_PASSES == 0:
			_flank_join_sweep()

## ── ЗАДНИЕ РЯДЫ ОБХОДЯТ СЦЕПКУ ПО ФЛАНГУ (ТЗ 17.12.2026, блок 2, п. 5; ручка
## rear_flank_join) ── Удержание ленты (front_band_hold) ставит подпор и резерв
## за фронтом — заказ ради строя и FPS; жалоба: задние ряды стоят, хотя рядом
## враг и свободный фланг. Раз в секунду по записям ленты: фронт отряда стоит
## на месте (сдвиг F меньше FJ_MOVE_M) дольше FJ_STALL_MS, у края его полосы в
## пределах FJ_REACH_M есть чужой ЗА кромкой полосы, проход у края свободен —
## крайние FJ_COLS колонки подпора/резерва с этой стороны получают цель на
## фланге и на FJ_FLAG_MS выходят из-под удержания (Unit._flank_ms). Целыми
## колонками, не чаще раза в FJ_COOLDOWN_MS на отряд; замок цели игрока, стойка
## «Защита», отход и паника не трогаются. Покадрового пути нет
const FJ_EVERY_PASSES := 4
const FJ_STALL_MS := 5000
const FJ_COOLDOWN_MS := 8000
## Отрядов на один обход: все застоявшиеся разом давали рывок 8.6 мс на 48 отрядах (qa_tz1217c E)
const FJ_SQUADS_PER_SWEEP := 4
const FJ_REACH_M := 12.0
const FJ_MOVE_M := 2.5
const FJ_FLAG_MS := 12000
const FJ_MIN_RESERVE := 4
const FJ_COLS := 2.0
const FJ_LANE_R := 1.6
const FJ_LANE_MAX := 4
var _fj_state: Dictionary = {}     # отряд → [Fx, Fz, с какого мс стоит, не раньше мс, видели мс]
var flank_joins: int = 0           # стендам: бойцов выпущено к флангу
var flank_join_events: int = 0

var flank_join_usec: int = 0       # стендам: цена обходов, мкс (раз в секунду, не покадрово)
var flank_join_sweeps: int = 0

func _flank_join_sweep() -> void:
	var fj_t0: int = Time.get_ticks_usec()
	_flank_join_sweep_run()
	flank_join_usec += Time.get_ticks_usec() - fj_t0
	flank_join_sweeps += 1

func _flank_join_sweep_run() -> void:
	var now: int = Unit.game_ms()
	var r: PackedFloat32Array = front_recs
	var fn: int = r.size()
	if _fj_state.size() > 256:
		_fj_state.clear()
	var q := 0
	var fj_done := 0
	while q + 14 < fn:
		var o: int = q
		q += FRONT_REC
		if r[o + 11] == 1.0 or r[o + 9] + r[o + 10] < float(FJ_MIN_RESERVE):
			continue
		var sid := int(r[o])
		var fx: float = r[o + 2]
		var fz: float = r[o + 3]
		var stv: Variant = _fj_state.get(sid)
		if stv == null:
			_fj_state[sid] = [fx, fz, now, 0, now]
			continue
		var st: Array = stv
		var gap: int = now - int(st[4])
		st[4] = now
		var mx: float = fx - float(st[0])
		var mz: float = fz - float(st[1])
		if gap > 2500 or mx * mx + mz * mz > FJ_MOVE_M * FJ_MOVE_M:
			st[0] = fx
			st[1] = fz
			st[2] = now
			continue
		if now - int(st[2]) < FJ_STALL_MS or now < int(st[3]) or fj_done >= FJ_SQUADS_PER_SWEEP:
			continue
		fj_done += 1
		st[3] = now + FJ_COOLDOWN_MS
		_flank_join_squad(sid, o, now)

func _flank_join_squad(sid: int, o: int, now: int) -> void:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return
	var r: PackedFloat32Array = front_recs
	var fac: int = int(r[o + 1])
	var fx: float = r[o + 2]
	var fz: float = r[o + 3]
	var nx: float = r[o + 4]
	var nz: float = r[o + 5]
	var hw: float = r[o + 6]
	var sx: float = -nz
	var sz: float = nx
	var snap: PackedByteArray = front_bands_snap
	var cand_u := PackedFloat32Array()
	var cand: Array = []
	var colw := 0.55
	var st_atk: int = Unit.State.ATTACKING
	var st_idle: int = Unit.State.IDLE
	for m in ((sqv as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned or u._soa < 0 or u._soa >= snap.size():
			continue
		if snap[u._soa] < 2 or u._flank_ms > now:
			continue
		# Замок цели игрока (ПКМ по отряду) не трогаем: замер qa_tz1217c D3 —
		# под замком и без того бьют 46-47 из 60, перевыдача цели дала 41
		if u.target_lock or u.retreating or u._panicked or u.player_order_active() \
				or (u.state != st_atk and u.state != st_idle) \
				or not u.pursues_target() or u._stance_holds_ground():
			continue
		var p: Vector3 = u.global_position
		cand_u.append((p.x - fx) * sx + (p.z - fz) * sz)
		cand.append(u)
		colw = maxf(colw, 2.0 * u.sep_radius())
	if cand.size() < 2:
		return
	for s in [1.0, -1.0]:
		# Чужие за кромкой полосы фронта с этой стороны
		var ex: float = fx + sx * s * (hw + FJ_REACH_M * 0.5)
		var ez: float = fz + sz * s * (hw + FJ_REACH_M * 0.5)
		var foes: Array = []
		for n in unit_grid.query_radius(Vector3(ex, 0.0, ez), FJ_REACH_M * 0.5 + 1.0):
			var e := n as Unit
			if e == null or not is_instance_valid(e) or e.is_dead() or e.garrisoned or e._ghost:
				continue
			if e.faction == fac or (Constants.alliances_on and Constants.allied(fac, e.faction)):
				continue
			var ep: Vector3 = e.global_position
			var eu: float = ((ep.x - fx) * sx + (ep.z - fz) * sz) * s
			var ev: float = (ep.x - fx) * nx + (ep.z - fz) * nz
			if eu < hw + 0.6 or eu > hw + FJ_REACH_M or ev < -5.0 or ev > 7.0:
				continue
			foes.append([eu + absf(ev) * 0.5, e])
		if foes.is_empty():
			continue
		# Проход у края полосы свободен от своих
		var lx: float = fx + sx * s * (hw + FJ_LANE_R) - nx * 0.5
		var lz: float = fz + sz * s * (hw + FJ_LANE_R) - nz * 0.5
		if not is_passable(lx, lz):
			continue
		var crowd := 0
		for n2 in unit_grid.query_radius(Vector3(lx, 0.0, lz), FJ_LANE_R):
			var a := n2 as Unit
			if a != null and is_instance_valid(a) and not a.is_dead() and a.faction == fac:
				crowd += 1
		if crowd > FJ_LANE_MAX:
			continue
		var best := -INF
		for i in range(cand.size()):
			best = maxf(best, cand_u[i] * s)
		foes.sort_custom(func(p1, p2): return float(p1[0]) < float(p2[0]))
		var nf: int = mini(foes.size(), 4)
		var k := 0
		var pc0: String = probes.ctx
		probes.ctx = "rear_flank_join"
		for i2 in range(cand.size()):
			if cand_u[i2] * s < best - colw * FJ_COLS:
				continue
			var cu: Unit = cand[i2]
			if cu._flank_ms > now:
				continue
			cu._flank_ms = now + FJ_FLAG_MS
			cu.command_attack((foes[k % nf] as Array)[1], false)
			cu._attack_is_forced = true
			k += 1
		probes.ctx = pc0
		if k > 0:
			flank_joins += k
			flank_join_events += 1

func new_squad(p_faction: int, unit_type: String) -> int:
	var id := _next_squad_id
	_next_squad_id += 1
	army.front_set_squad_depth(id, front_strike_depth(unit_type))
	army.front_set_squad(id, front_strike_rows(unit_type), front_row_gap(unit_type))
	squads_version += 1      # кэш списка стрелковых отрядов (см. _archer_squads)
	squads[id] = {
		"id": id, "faction": p_faction, "type": unit_type, "members": [],
		"kills": 0,        # общий счёт убийств отряда
		"level": 0,        # заслуженный уровень ветеранства
		"pending": 0,      # сколько улучшений ждут выбора игроком
		"bonuses": {},     # выбранные бонусы: stat -> суммарное значение
		"chosen": [],      # id выбранных улучшений, по уровням
		# Те же выборы СЛОВОМ БИТОВ — только легендарные перки, только для
		# быстрой проверки из горячего пути (см. squad_has_perk). Истина
		# по-прежнему в "chosen": сохранение пишет и читает именно его, а слово
		# ПЕРЕСОБИРАЕТСЯ САМО, когда список изменил длину. -1 означает «ещё ни
		# разу не считали»
		"perk_bits": 0,
		"perk_n": -1,
		"perk_src": null,
		# ДОКУПЛЕННЫЕ СПОСОБНОСТИ (колонка D древа кузницы): id узла -> true.
		# Исследование в кузнице открывает способность ФРАКЦИИ, но не выдаёт её
		# даром — каждый отряд платит за неё отдельно (см. squad_buy_ability)
		"abilities": {},
		# ── ЗНАМЯ ВЕТЕРАНСТВА ──
		"banner": null,    # узел знамени в мире (см. SquadBanner)
		"bearer": null,    # боец, на копье которого оно сейчас висит
		# Где отряд видели в последний раз. Нужно ровно один раз — в момент
		# гибели ПОСЛЕДНЕГО бойца: узел к тому времени уже уходит из дерева, а
		# знамя обязано упасть там, где он стоял, а не в начале координат
		"last_pos": Vector3.ZERO,
		# ── РАЗМЕТКА СТРОЯ (см. squad_set_formation) ──
		"slots": [],              # точки построения, по шеренгам от передовой
		# Насколько разметка прогнута ударами тяжёлой конницы (см. squad_dent).
		# Обнуляется вместе с самой разметкой: новый приказ — новая линия
		"dent": 0.0,
		"course": Vector3.ZERO,   # куда смотрит фронт
		"slow": false,            # маршевый шаг или быстрый
		"at_order": 0,            # сколько было бойцов на момент приказа
		"reshuffled": 0,          # когда смыкали ряды в последний раз, ticks_msec
		"counter_ms": 0,          # когда отряд последний раз шёл в контратаку
		# ── ПОДТЯГИВАНИЕ ХВОСТА (см. squad_note_arrival) ──
		"arrived": 0,             # сколько бойцов уже добрались до своих мест
		# Отряд объявил прибытие в зону цели (см. squad_note_zone)
		"arrived_zone": false,
		"catch_up": false,        # хвост получил прибавку к скорости
		# ── МОРАЛЬ И ПАНИКА (см. _sweep_morale) ──
		# −1 означает «ещё не заведена»: базовое значение берётся из состава,
		# а состав в момент создания отряда пуст (бойцов доставляют кадрами
		# позже, см. Building.queue_unit)
		"morale": -1.0,
		"full": 0,                # наибольший состав за жизнь (см. squad_full_size)
		"panic_until": 0,         # ticks_msec, 0 — паники нет
		# ЗДЕСЬ БЫЛ "panic_marker" — ВТОРОЙ узел флага, живший над центром
		# отряда. Он и давал «юнита с двумя флагами» и «флаг, застывший в
		# пустом поле»: разбор — в _show_panic_flag. Белое полотнище теперь
		# состояние ЕДИНСТВЕННОГО знамени отряда ("banner" выше)
	}
	return id

## Записать бойца в отряд. Прежняя приписка снимается — боец всегда ровно в одном
func add_to_squad(squad_id: int, unit: Node) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	if not squads.has(squad_id):
		return
	remove_from_squad(unit)
	var mem: Array = squads[squad_id]["members"]
	mem.append(unit)
	# ── ПОЛНЫЙ ШТАТ ЗАПОМИНАЕТСЯ ЗДЕСЬ ─────────────────────────────────────
	# По нему считается ДОЛЯ потерь, а по доле — падение морали (см.
	# credit_kill). Брать штат из конфига нельзя: отряд бывает неполным
	# (последние из барака, огрызок после боя, отряд стенда из двенадцати
	# человек), и тогда гибель ВСЕГО состава снимала бы пятую часть морали —
	# паника не наступала бы никогда. Это ровно тот случай, который поймал
	# qa_balance C1
	squads[squad_id]["full"] = maxi(int(squads[squad_id].get("full", 0)), mem.size())
	unit.squad_id = squad_id
	# Номер отряда — в строку ядра армии: приписка редкая, а пакетным обходам
	# Фазы 3 он понадобится без обращения к объекту
	if unit._soa >= 0:
		army.set_squad(unit._soa, squad_id)
	# Пополнение подхватывает текущее состояние прибавки (см. _push_catch_up)
	unit._catch_up = bool((squads[squad_id] as Dictionary).get("catch_up", false))
	# Состав сменился — ответ коридора раздать заново; спящий по физике
	# пришёл с прежним отрядом — новый обязан знать, что есть кого будить
	var sqd: Dictionary = squads[squad_id]
	sqd["cor_dirty"] = true
	if unit is Unit and (unit as Unit)._phys_asleep:
		sqd["phys_sleepers"] = true
	squad_members_changed.emit(squad_id)
	# Отряд выделен игроком — новичок входит в выделение сразу (ТЗ 05.11.2026)
	if main != null and is_instance_valid(main) and main.selection_manager != null \
			and is_instance_valid(main.selection_manager) \
			and main.selection_manager.has_method("adopt_into_selection"):
		main.selection_manager.adopt_into_selection(unit)

func remove_from_squad(unit: Node) -> void:
	if unit == null:
		return
	var sid: int = unit.squad_id
	if sid <= 0:
		return
	# ОТВЕТЫ ОТРЯДА ОСТАЮТСЯ В ОТРЯДЕ. Вышедший из строя боец больше никем не
	# обслуживается, и «коридор чист» у него стал бы вечным разрешением ходить
	# сквозь стволы и чужие шеренги (см. _push_corridor)
	unit._clear_trunk = false
	unit._clear_enemy = false
	# Разметка линии — такой же ответ отряда, и по той же причине снимается:
	# «я в тылу» у бойца без отряда означало бы вечное ожидание своей очереди,
	# то есть он просто встал бы столбом (см. _assign_rear)
	unit._rear_line = false
	unit._line_valid = false
	# Снос Mass-Push — тоже ответ отряда (письмо 12.11.2026, «плывущие
	# модели»): скорость лежит в строке ядра и гасится только у членов
	# сносимого отряда, а вышедший из него (переход в другой отряд,
	# расформирование, гарнизон) уносил её с собой и плыл стоя без конца
	if unit._soa >= 0:
		army.mass_drift_set(unit._soa, 0.0, 0.0)
	unit._mass_hold_until = 0
	if unit._soa >= 0:
		army.set_squad(unit._soa, 0)
	# Состав отряда изменился — связка боя пересчитывается заново. Не erase
	# ради чистоты, а потому что «engaged/free» посчитаны по прежнему составу
	_melee.erase(sid)
	if not squads.has(sid):
		# Отряд уже расформирован, а боец унёс его номер. Чистим: иначе висячий
		# id мог бы совпасть с номером ЧУЖОГО отряда, выданным позже
		unit.squad_id = 0
		return
	var sq: Dictionary = squads[sid]
	var members: Array = sq["members"]
	members.erase(unit)
	unit.squad_id = 0
	# Интерфейсу — до распуска: слушатель только взводит флаг, запись отряда
	# ему в этот момент ещё видна
	squad_members_changed.emit(sid)
	# ── ГДЕ СТОЯЛ ПОСЛЕДНИЙ ─────────────────────────────────────────────────
	# Пишется на КАЖДОМ выбывшем, а не только на последнем: узнать, что боец
	# последний, можно лишь после members.erase, а к моменту гибели последнего
	# его узел уже уходит из дерева. Одна запись Vector3 на выбывшего
	var up: Vector3 = _node_pos_safe(unit)
	if up != Vector3.INF:
		sq["last_pos"] = up
	if members.is_empty():
		# ── ЗНАМЯ РОНЯЕТ ТОЛЬКО ГИБЕЛЬ, А НЕ ПЕРЕВОД ────────────────────────
		# Отряд пустеет ДВУМЯ путями, и выглядят они в коде одинаково:
		# последнего бойца УБИЛИ — или его ПЕРЕВЕЛИ в другой отряд
		# (add_to_squad первым делом зовёт remove_from_squad). ИИ и орда
		# перекладывают бойцов по отрядам каждый такт размышления, и на каждом
		# таком перекладывании на землю падало знамя. Ровно это владелец и
		# видит как «синие флажки по пятам за орками»: тянущийся за отрядом
		# след из упавших знамён его же прежних, живых и здоровых отрядов.
		#
		# Признак берётся у САМОГО выбывшего: он либо мёртв, либо нет
		var wiped: bool = unit is Unit and (unit as Unit).is_dead()
		if wiped:
			_on_squad_wiped(sid, sq, unit as Unit, up)
		_disband_squad(sid, wiped)
		return
	# ── ЗНАМЯ ПЕРЕХОДИТ К БЛИЖАЙШЕМУ ЖИВОМУ ────────────────────────────────
	# Заказ владельца: «при смерти знаменосца знамя переезжает на копьё
	# ближайшего выжившего». Именно ближайшего к ПАВШЕМУ, а не к центру отряда:
	# на экране это читается как «подхватил сосед», а выбор по центру уводил бы
	# знамя в тыл через полстроя
	if sq.get("bearer") == unit:
		sq["bearer"] = null
		_assign_bearer(sid, up if up != Vector3.INF else Vector3.INF)
		if _Opt.probes_ext and unit is Unit and (unit as Unit).is_dead():
			probes.note_banner(sid, unit as Unit, sq.get("bearer"))
	# Знамя — узел в МИРЕ (см. refresh_squad_banner), а не ребёнок знаменосца,
	# поэтому гибель бойца его с собой не уносит. Освобождённый узел всё же
	# подчищаем — на него могли сослаться извне
	var bn = sq.get("banner")
	if bn != null and not is_instance_valid(bn):
		sq["banner"] = null
		refresh_squad_banner(sid)

# ═════════════════════════════════════════════════════════════════════════════
# ЗНАМЕНОСЕЦ
# ═════════════════════════════════════════════════════════════════════════════
# Знамя ветеранства — не метка над отрядом, а ПРЕДМЕТ В РУКАХ конкретного бойца
# (см. SquadBanner). Значит у него есть носитель, и за носителем надо следить:
# он гибнет чаще, чем отряд получает новое звание.
#
# ПОЧЕМУ ЗНАМЕНОСЕЦ НЕ ХРАНИТСЯ НА САМОМ БОЙЦЕ. Поле `is_bearer` на юните
# пришлось бы поддерживать в двух местах (снять со старого, поставить новому) и
# оно переживало бы бойца в чужих ссылках. Отряд же и так владеет составом —
# ему и держать, кто из состава несёт знамя.
#
# ЦЕНА: ноль в кадре. Выбор носителя считается только по СОБЫТИЮ — когда отряд
# получил звание, когда носитель выбыл, и когда его почему-то не оказалось.

## Кто сейчас несёт знамя отряда (null — некому или отряд не ветеран)
## ── ЗНАМЕНОСЕЦ ЕСТЬ У КАЖДОГО ОТРЯДА, А НЕ ТОЛЬКО У ВЕТЕРАНОВ ──────────────
## ЭТО ВЫЯСНИЛОСЬ НА МЕГА-СТЕНДЕ И ОБЪЯСНЯЕТ, ПОЧЕМУ «АГРО ОТ ЗНАМЕНОСЦА»
## НИЧЕГО НЕ МЕНЯЛО. Знаменосец назначался ровно там, где заводится ЗНАМЯ
## (refresh_squad_banner), а знамя есть только у отряда со званием. У свежего
## отряда `bearer` был null всегда — то есть весь таргетинг «от знаменосца»
## молча уходил на запасной путь и работал по-старому. Замер qa_mega_battle
## B1-1: отрядов под замером НОЛЬ из трёх.
##
## Знаменосец — это ЛИДЕР ОТРЯДА (место [ряд 0, колонка 0]), а знамя — всего
## лишь предмет, который он МОЖЕТ нести. Поэтому назначаем ЛЕНИВО, по первому
## спросу: событий на это заводить не нужно, а спрашивают его редко —
## авто-агро раз в свой таймер и промах отрядного кэша цели.
##
## Назначение стоит один обход состава и случается заново только когда прежний
## лидер выбыл, то есть примерно раз на его смерть
func squad_bearer(sid: int) -> Node:
	if not squads.has(sid):
		return null
	var b = (squads[sid] as Dictionary).get("bearer")
	if b == null or not is_instance_valid(b):
		return _assign_bearer(sid)
	# ── НОСИТЕЛЬ УЖЕ ПАЛ, НО ЕЩЁ НЕ ВЫБЫЛ (ТЗ 25.09.2026, п. 3) ─────────────
	# Павший уходит из отряда только в _exit_tree (queue_free отложен); точку
	# павшего передаём СРАЗУ, тем же вызовом, что и на выбытии: у строя знамя
	# берёт передний левый угол (правило владельца), у толпы — ближайший к
	# павшему. Раньше до выбытия шла ветка без точки, и у толпы флаг прыгал
	# дважды: сперва к «средине кучи», потом к соседу павшего
	if (b as Unit).is_dead():
		return _assign_bearer(sid, (b as Node3D).global_position)
	return b

## Позиция узла, который прямо сейчас может уходить из дерева. Vector3.INF —
## спросить нельзя (уже освобождён): вызывающий обязан это учесть
func _node_pos_safe(n) -> Vector3:
	if n == null or not is_instance_valid(n):
		return Vector3.INF
	var n3 := n as Node3D
	if n3 == null:
		return Vector3.INF
	return n3.global_position

## ── ВЫБРАТЬ ЗНАМЕНОСЦА ─────────────────────────────────────────────────────
## `near` — точка, от которой искать ближайшего. Vector3.INF означает «первое
## назначение», и тогда работает правило владельца: ПЕРВЫЙ РЯД, КРАЙНИЙ ЛЕВЫЙ.
##
## «Первый ряд» считается по курсу отряда: самый выдвинутый вперёд боец задаёт
## линию фронта, и все, кто в полосе ROW_BAND от неё, считаются первой шеренгой.
## Квантовать по номеру шеренги нельзя — в бою разметка уже не действует, и
## номера у выживших любые.
##
## Курса нет (отряд ни разу не получал приказа) — падаем на «крайний левый по
## оси X»: другого понятия «лево» без курса не существует
const BEARER_ROW_BAND := 1.2

## Носит ли этот отряд знамя В СЕРЕДИНЕ строя, а не с краю (разбор — в
## _assign_bearer). Признак РОДА СТРОЯ, а не фракции по существу: у толпы нет
## ни первого ряда, ни левого фланга, и правило шеренги на ней бессмысленно.
## Спрашивается по фракции только потому, что толпой в проекте ходит ровно одна
## сторона — орда
## ── И У ПАНИКУЮЩЕГО ТОЖЕ: СТРОЯ У НЕГО БОЛЬШЕ НЕТ ──────────────────────────
## Правило «первый ряд, крайний левый» писано под ШЕРЕНГУ. Паникующий отряд
## шеренгой не является: разметку у него снимает сам срыв (squad_clear_formation
## в _start_panic), и «крайний левый» вырождается в того, кого выбросило дальше
## всех — то есть флаг уезжает на обод рассыпавшейся кучи. Ровно та же беда и
## ровно то же лечение, что у толпы орды абзацем ниже
func _bearer_in_middle(sid: int) -> bool:
	if not squads.has(sid):
		return false
	if squad_panicked(sid):
		return true
	return int((squads[sid] as Dictionary).get("faction", -1)) == Constants.FACTION_GOBLIN

## ── ГДЕ У ОТРЯДА [РЯД 0, КОЛОНКА 0] ────────────────────────────────────────
## Первое место разметки. Порядок мест задан раскладкой строя раз и навсегда:
## сначала вся передняя шеренга от левого фланга к правому, потом вторая и так
## далее (SelectionManager._compute_line_slots, шапка SquadFormation). Поэтому
## «передний левый угол» — это буквально slots[0], и искать его геометрией не
## нужно вовсе.
##
## Vector3.INF — разметки нет: отряд ни разу не строился (пополнение из барака,
## одиночки, толпа орды со своими спиральными местами)
func _bearer_slot0(sid: int) -> Vector3:
	if not squads.has(sid):
		return Vector3.INF
	var slots: Array = (squads[sid] as Dictionary).get("slots", [])
	if slots.is_empty():
		return Vector3.INF
	return slots[0] as Vector3

## slot0_in — ЯВНОЕ место [ряд 0, колонка 0], если вызывающий знает его лучше
## реестра. Нужно ровно одному месту: смыкание рядов рассаживает бойцов по
## ПЕРЕНЕСЁННОЙ разметке (_slots_recentered / _slots_moved_to), а в записи
## отряда лежит исходная. Разница — сдвиг всей линии, и по исходной точке
## ближайшим оказывался сосед по колонке (замер qa_vet 4г: −301.62 вместо
## −302.42, то есть ровно один интервал строя)
func _assign_bearer(sid: int, near: Vector3 = Vector3.INF,
		slot0_in: Vector3 = Vector3.INF) -> Node:
	if not squads.has(sid):
		return null
	var sq: Dictionary = squads[sid]
	var live: Array = []
	for m in (sq["members"] as Array):
		var u := m as Unit
		if u != null and is_instance_valid(u) and not u.is_dead():
			live.append(u)
	if live.is_empty():
		sq["bearer"] = null
		return null
	var best: Unit = null
	# Знамя отряда Свинобосса несёт сам босс — за спиной (ТЗ 30.10.2026);
	# прежде его подхватывал крайний всадник свиты
	if _Opt.boss_banner_back and bool(sq.get("boss", false)):
		for u in live:
			if (u as Unit).is_pig_boss():
				sq["bearer"] = u
				return u
	# ── ЗНАМЯ СТОИТ В [РЯД 0, КОЛОНКА 0], И ЭТО СИЛЬНЕЕ ВСЕХ ПРОЧИХ ПРАВИЛ ──
	# Заказ владельца (скриншот с флагами посреди отрядов): знаменосец ВСЕГДА
	# занимает передний левый угол строя относительно его фронта.
	#
	# ПОЧЕМУ ПО РАЗМЕТКЕ, А НЕ ПО ГЕОМЕТРИИ ЖИВЫХ. Прежнее правило («самый
	# выдвинутый вперёд, из них самый левый») считает угол по ФАКТИЧЕСКИМ
	# точкам, а они в бою и сразу после него не описывают строй вовсе: отряд
	# стоит пятном, «передний» — это тот, кого вынесло вперёд свалкой, и флаг
	# честно уезжал к нему в середину или за спину. Разметка отряда
	# (squads[sid]["slots"]) знает угол ТОЧНО: slots[0] по построению — крайнее
	# место ПЕРВОЙ шеренги со стороны левого фланга (см.
	# SelectionManager._compute_line_slots и шапку SquadFormation).
	#
	# ПЕРЕДАЧА ПАВШЕГО ЗНАМЕНИ ТЕПЕРЬ ИДЁТ ТУДА ЖЕ. Раньше знамя подхватывал
	# ближайший к убитому — на экране это читалось как «подхватил сосед», но
	# ровно из-за этого за бой флаг расползался по всему отряду и обратно уже
	# не возвращался (смыкание рядов зовётся не после каждой смерти). Правило
	# владельца одно и без исключений, поэтому исключения здесь нет.
	var slot0: Vector3 = slot0_in if slot0_in != Vector3.INF else _bearer_slot0(sid)
	if slot0 != Vector3.INF and not _bearer_in_middle(sid):
		var sd := INF
		for u in live:
			var us := u as Unit
			var ap0: Vector3 = _bearer_anchor(us)
			var sx: float = ap0.x - slot0.x
			var sz: float = ap0.z - slot0.z
			var s2: float = sx * sx + sz * sz
			if s2 < sd:
				sd = s2
				best = us
		sq["bearer"] = best
		return best
	if near != Vector3.INF:
		# ПЕРЕДАЧА БЕЗ РАЗМЕТКИ: ближайший к павшему. Остаётся только там, где
		# угла строя не существует — у толпы орды и у отряда, ни разу не
		# получавшего приказа на построение
		var bd := INF
		for u in live:
			var uu := u as Unit
			var dx: float = uu.global_position.x - near.x
			var dz: float = uu.global_position.z - near.z
			var d: float = dx * dx + dz * dz
			if d < bd:
				bd = d
				best = uu
	elif _bearer_in_middle(sid):
		# ── У ТОЛПЫ ЗНАМЯ В СЕРЕДИНЕ, А НЕ С КРАЮ ──────────────────────────
		# Жалоба владельца: «синие флажки торчат в полях там, где ходили орки».
		# Замерено, что знамёна НЕ утекают и НЕ дублируются: за весь бой узлов
		# ровно столько же, сколько ветеранских отрядов орды (пять из пяти,
		# ни одного бесхозного), и знамя честно сидит на своём знаменосце с
		# точностью до смещения древка.
		#
		# Беда в том, КОГО назначают знаменосцем. Правило «первый ряд, крайний
		# левый» писано под ШЕРЕНГУ: там крайний левый стоит в строю, плечом к
		# плечу с соседом. У орды строя нет вовсе — она ходит ТОЛПОЙ по спирали
		# (см. goblin_config.HORDE_SPOT), и «самый выдвинутый вперёд и самый
		# левый» — это одиночка НА ОБОДЕ толпы: замер дал 5.7 м от центра кучи
		# из сорока гоблинов, а в полном отряде на сотню он ушёл бы дальше.
		# Мелкий тёмный гоблин на зелёной траве почти не читается, а яркое
		# полотнище на длинном древке — читается прекрасно. Отсюда и «флаг,
		# воткнутый в пустое поле».
		#
		# Лечение — не прятать знамя (ветеранство орды заказано владельцем и
		# остаётся), а ДАТЬ ЕГО В СЕРЕДИНУ ТОЛПЫ: там вокруг знаменосца всегда
		# есть тела, и флаг читается как несомый.
		var c := Vector3.ZERO
		for u in live:
			c += _bearer_anchor(u as Unit)
		c /= float(live.size())
		var cd := INF
		for u in live:
			var uc := u as Unit
			var ap2: Vector3 = _bearer_anchor(uc)
			var dx2: float = ap2.x - c.x
			var dz2: float = ap2.z - c.z
			var d2: float = dx2 * dx2 + dz2 * dz2
			if d2 < cd:
				cd = d2
				best = uc
	else:
		# ПЕРВОЕ НАЗНАЧЕНИЕ (и возврат при перестроении): первый ряд, крайний левый
		var course: Vector3 = squad_course(sid)
		if course.length_squared() < 1e-6:
			for u in live:
				var uu2 := u as Unit
				if best == null or _bearer_anchor(uu2).x < _bearer_anchor(best).x:
					best = uu2
		else:
			var fwd := course.normalized()
			# Левая рука строя: поворот курса на 90° против часовой в плане
			var left := Vector3(fwd.z, 0.0, -fwd.x)
			var front := -INF
			for u in live:
				var d: float = _bearer_anchor(u as Unit).dot(fwd)
				if d > front:
					front = d
			var lb := -INF
			for u in live:
				var uu3 := u as Unit
				var ap: Vector3 = _bearer_anchor(uu3)
				if ap.dot(fwd) < front - BEARER_ROW_BAND:
					continue
				var lat: float = ap.dot(left)
				if lat > lb:
					lb = lat
					best = uu3
	sq["bearer"] = best
	return best

# ═════════════════════════════════════════════════════════════════════════════
# СТРОЙ СМЫКАЕТСЯ САМ, КОГДА ЕГО РАЗВАЛИЛИ
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: рыцари проходят сквозь шеренгу пехоты, после чего пехота
# остаётся с разломанным строем и дырами.
#
# ПОЧЕМУ ПРЕЖНЕЕ СМЫКАНИЕ ЭТОГО НЕ ЛОВИЛО. Оно взводится ТОЛЬКО боем
# (squad_mark_hit → _arm_reform_check): «отряд задели — значит после боя надо
# сомкнуться». Проход СВОИХ сквозь строй боем не является — никто никого не
# бил, отметка не ставилась, и разметка так и оставалась с дырами до первой
# стычки.
#
# ЧТО ДЕЛАЕМ. Редкий обход отрядов: если бойцы стоящего отряда УЕХАЛИ ОТ СВОИХ
# МЕСТ дальше допуска — смыкаемся. Причина отъезда роли не играет вовсе, и это
# главное достоинство решения: ловить «проход союзника» отдельным событием
# значило бы завести детектор прохода, а он ошибался бы и на расталкивании, и
# на толчке конницы, и на возврате из гарнизона — а лечение у всех этих
# случаев одно и то же.
#
# ЦЕНА. Раз в REFORM_SWEEP_SEC (секунда) один проход по отрядам с чтением точки
# каждого бойца. На пяти тысячах бойцов это пять тысяч сравнений В СЕКУНДУ,
# то есть меньше сотни на кадр — на порядок дешевле любого покадрового скана.
# Отряды в бою, на марше и без разметки пропускаются первой же строкой.

## ── ЧЕГО ЭТОМУ ОБХОДУ НЕ ХВАТАЛО ───────────────────────────────────────────
## Жалоба владельца повторилась в новом виде: союзные ЛУЧНИКИ проходят сквозь
## шеренгу копейщиков, строй раздвигается — и назад не сходится.
##
## Обход был написан правильно, но у него было две глухих двери, и обе
## закрывались ровно в тот момент, когда помощь и нужна:
##   • `squad_in_combat(sid)` — ранний выход. Проход своих случается ПОСРЕДИ
##     боя (лучники за тем и идут, чтобы стрелять), а окно «недавно задели»
##     длиной три секунды в свалке не закрывается вовсе. Отряд не смыкался НИ
##     РАЗУ за всю драку;
##   • первый же боец в состоянии MOVING/ATTACKING обрывал проверку всего
##     отряда. В строю, который с кем-то дерётся передней шеренгой, такой боец
##     есть всегда.
##
## ПОЧЕМУ НЕЛЬЗЯ ПРОСТО СНЯТЬ ЭТИ ПРОВЕРКИ. Они охраняют настоящую беду:
## `squad_close_ranks` шлёт `command_move` КАЖДОМУ живому бойцу, а `command_move`
## у бойца с живой целью эту цель снимает — то есть полное смыкание посреди
## рубки выдёргивает из боя тех, кто дерётся. Ровно от этого и заведён
## `squad_in_combat`.
##
## ── ОТКАТ: ЛЁГКОГО ПУТИ БОЛЬШЕ НЕТ ────────────────────────────────────────
## Был заведён второй, «лёгкий» путь — `_reform_nudge`: он слал `command_move`
## ОТДЕЛЬНЫМ бойцам, тем, кто съехал с места и ничем не занят, и работал даже
## посреди боя. Задумка была в том, что дерущихся он не трогает.
##
## НА ЭКРАНЕ ЭТО ОБЕРНУЛОСЬ ХАОСОМ, и владелец прислал скриншоты. Две беды, и
## обе следуют прямо из «поштучно и в бою»:
##   • ОТРЯД РАЗРЫВАЛО. Боец, у которого в свалке на секунду не стало цели,
##     считался бездельником и получал приказ идти на свой `post_pos` — а тот
##     остался там, откуда отряд ВЫШЕЛ, иногда за полкарты. Он разворачивался
##     и уходил из боя, за ним второй, третий: отряд вытягивался цепочкой прочь
##     от схватки и разваливался на куски;
##   • РАБОЧИЕ БРОСАЛИ РАБОТУ. Рабочий числится отрядом из одного человека, и
##     разметка у такого отряда завестись может. `command_move` сбрасывает и
##     рубку, и стройку, и добычу — отсюда «доходят, делают пару процентов и
##     начинают толкаться».
##
## ЛЕЧЕНИЕ — НЕ ТРЕТИЙ КОСТЫЛЬ, А ОТКАЗ ОТ ВТОРОГО. Действие снова ОДНО и
## ОТРЯДНОЕ: `squad_close_ranks` рассаживает выживших по своей же разметке,
## и делает это только вне боя. Рабочих обход не касается вовсе.
##
## Отдельного детектора «прохода союзника» по-прежнему НЕТ и заводить его не
## нужно: «нас не трогают уже REFORM_SETTLE_SEC секунд» — это и есть конец
## любого воздействия, чем бы оно ни было.


## Как часто проверять, не развалился ли строй, секунды.
## Заказ владельца — 0.2–0.3 с вместо секунды: проход отряда сквозь строй длится
## пару секунд, и при секундном такте возврат начинался с заметной задержкой.
## Цена от этого не выросла втрое: обход считает только СТОЯЩИЕ отряды с
## разметкой, а идущий отсекается первым же бойцом
const REFORM_SWEEP_SEC := 0.3

## ── ПОРОГ ВЫВЕДЕН ИЗ ТОГО, ЧТО ДЕЛАЕТ ПРОХОД СОЮЗНИКА ─────────────────────
## Полтора метра были взяты с запасом «чтобы не спорить с расталкиванием», и
## ровно из-за этого жалоба не закрывалась. Замер прохода отряда лучников
## сквозь строй копейщиков: ХУДШИЙ съезд 1.13 м, четверо съехавших дальше
## 0.85 м из двадцати четырёх. То есть проход раздвигает строй ЗАМЕТНО для
## глаза, но заведомо МЕНЬШЕ прежнего порога — обход смотрел на развороченную
## шеренгу и честно отвечал «всё в порядке».
##
## 0.85 м лежит между двумя жёсткими границами и обязан там остаться:
##   • СНИЗУ держит допуск прибытия (ARRIVE_RADIUS = 0.48) и разбор наложения:
##     боец, законно оттеснённый соседом на полметра, стоит в строю, а не
##     выпал из него. Порог ниже допуска дал бы вечное смыкание, спорящее с
##     расталкиванием, — а оно всё равно сильнее;
##   • СВЕРХУ — то, ради чего обход и заведён.
const REFORM_DRIFT := 0.70

## ── ПАУЗА ПОСЛЕ ПРОХОДА ────────────────────────────────────────────────────
## Сколько секунд после того, как давление перестало расти, ждать перед
## смыканием. Два такта обхода: расталкивание доводит оттёртых ещё пару кадров,
## и смыкание, начатое в ту же миллисекунду, спорило бы с ним
const REFORM_SETTLE_SEC := 0.65

## Обход строя рабочих не касается. Признак, а не «просто так написано в коде»:
## это ТРЕБОВАНИЕ (см. разбор у самой проверки в _sweep_reform), и стенд обязан
## иметь возможность его спросить, не разбирая тело функции
const REFORM_SKIPS_WORKERS := true

# ═════════════════════════════════════════════════════════════════════════════
# ОДИНОЧНЫЙ АГЕНТ: ОТРЯД КАК УЧЁТНАЯ ЕДИНИЦА, А НЕ КАК СТРОЙ
# ═════════════════════════════════════════════════════════════════════════════
# Вопрос владельца: «почему рабочие вообще имеют логику отрядного построения?»
# Отряд им заведён НАМЕРЕННО, но по другой причине: игра оперирует только
# отрядами, иначе рабочего нельзя ни выделить, ни посчитать в панели типов
# (см. Main, где создаётся стартовая артель). То есть отряд у рабочего — это
# УЧЁТНАЯ ЕДИНИЦА.
#
# Беда в том, что боевые механизмы не различали эти два смысла и цеплялись к
# любому squad_id: выход из здания раскладывал рабочих боевой шеренгой, а
# смыкание рядов гоняло их строем и сбивало работу. Признак ниже — единственное
# место, где эта разница названа вслух, и спрашивают его ВСЕ три механизма.
const SINGLE_AGENT_TYPES := {"worker": true}

## Отряд этого типа — просто СПИСОК одиночек: ни шеренги, ни смыкания, ни
## разметки строя ему не полагается
func squad_is_single_agent(sid: int) -> bool:
	if not squads.has(sid):
		return false
	return SINGLE_AGENT_TYPES.has(String((squads[sid] as Dictionary).get("type", "")))

var _reform_sweep_t: float = 0.0

# ═════════════════════════════════════════════════════════════════════════════
# ОТРЯДЫ НЕ ВСТАЮТ ДРУГ НА ДРУГА
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: несколько отрядов, посланных в одну точку (или новобранцы,
# идущие на точку сбора, где уже кто-то стоит), накладываются, начинают
# непрерывно толкаться и пытаются смыкать ряды внутри чужой массы.
#
# ПОЧЕМУ ЭТО НЕ ЛЕЧИТСЯ РАСТАЛКИВАНИЕМ. Разбор наложения разводит ТЕЛА и делает
# это правильно, но он не знает про отряды: две сотни бойцов, которым велено
# стоять в одном и том же месте, он будет разводить вечно — каждый лезет на
# свою точку разметки, а точки совпадают. Отсюда и «дёргаются, не могут встать»:
# приказ и расталкивание тянут в разные стороны, и ни один не уступает.
#
# ЛЕЧИТЬ НАДО ПРИКАЗ, А НЕ ТЕЛА. Точка назначения проверяется ОДИН РАЗ, в
# момент выдачи приказа: занято — отходим в сторону, пока не станет свободно.
# Это ровно то же решение, что и у всей прочей геометрии строя в проекте
# (приказ, а не сила), и стоит оно один проход по отрядам на клик.

## Просвет между габаритами соседних отрядов, метры. Тот же порядок, что у
## SelectionManager.GROUP_CELL_GAP: видимая граница между блоками, а не поле
const SQUAD_SPOT_GAP := 1.2
## Сколько раз уточняем точку. Занятых мест рядом бывает несколько, и уход от
## одного может завести в другое; три прохода снимают почти любой такой случай
const SQUAD_SPOT_PASSES := 3
## Дальше этого от заказанной точки не уводим ни при каких условиях: приказ
## игрока обязан оставаться узнаваемым
const SQUAD_SPOT_MAX_SHIFT := 24.0

## Радиус отряда в плане, метры. Считается по ЧИСЛУ бойцов и строевому
## интервалу, а не обходом состава: обходить его тут пришлось бы для каждого
## отряда на каждый клик, а ответ нужен приблизительный — это габарит для
## разведения, а не геометрия строя
func squad_spot_radius(sid: int) -> float:
	if not squads.has(sid):
		return 0.0
	var n: int = (squads[sid] as Dictionary)["members"].size()
	if n <= 0:
		return 0.0
	# Круг той же площади, что и блок из n бойцов с интервалом SPOT_SPACING;
	# широкий фронт рода (ТЗ 11.11.2026) растит габарит тем же множителем
	var k: float = _UCfg.formation_spacing_mult(String((squads[sid] as Dictionary).get("type", "")))
	return sqrt(float(n)) * 0.5 * SQUAD_SPOT_SPACING * k + 0.4

## Строевой интервал, из которого выводится габарит. Держится здесь, а не
## читается из SelectionManager: этим числом пользуются и приказ игрока, и
## точка сбора здания, а они живут в разных файлах
const SQUAD_SPOT_SPACING := 0.62

## ── ОПИСЬ МЕСТ НА ОДНУ ОПЕРАЦИЮ (партия 22.12.2026, ручка spot_memo) ────────
## Строки по порядку реестра: [id, габарит, первый живой есть, x, z, пост есть,
## x, z, центр или null]. Живёт от spot_memo_begin до spot_memo_end: внутри
## операции посты не меняются, между приказами опись устаревает
var _spot_rows: Array = []
var _spot_rows_fac: int = -999
var _spot_depth: int = 0

func spot_memo_begin() -> void:
	_spot_depth += 1

func spot_memo_end() -> void:
	_spot_depth -= 1
	if _spot_depth <= 0:
		_spot_depth = 0
		_spot_rows = []
		_spot_rows_fac = -999

func _spot_list(fac: int) -> Array:
	if _spot_rows_fac == fac:
		return _spot_rows
	_spot_rows = []
	_spot_rows_fac = fac
	for key in squads.keys():
		var osq: Dictionary = squads[key]
		if int(osq.get("faction", -1)) != fac:
			continue
		var orad: float = squad_spot_radius(int(key))
		if orad <= 0.0:
			continue
		var row: Array = [int(key), orad, false, 0.0, 0.0, false, 0.0, 0.0, null]
		for m in (osq["members"] as Array):
			if not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			row[2] = true
			row[3] = u.position.x
			row[4] = u.position.z
			if u._post_valid:
				row[5] = true
				row[6] = u.post_pos.x
				row[7] = u.post_pos.z
			break
		_spot_rows.append(row)
	return _spot_rows

## Центр места из описи; INF — отряд заведомо дальше lim (правило _spot_far)
func _spot_row_centre(row: Array, x: float, z: float, lim: float) -> Vector3:
	if not row[2]:
		return Vector3.INF
	var ax: float = row[3] - x
	var az: float = row[4] - z
	if ax * ax + az * az > lim * lim:
		if not row[5]:
			return Vector3.INF
		ax = row[6] - x
		az = row[7] - z
		if ax * ax + az * az > lim * lim:
			return Vector3.INF
	if row[8] == null:
		row[8] = _squad_spot_centre(row[0])
	return row[8]

## Свободное место рядом с `wanted` для отряда `sid`.
## `ignore` — номера отрядов, которых не считаем помехой (те, кому раздают
## приказ этим же кликом: их разводит между собой сетка блоков).
## `radius` — габарит отряда, если он известен ЗАРАНЕЕ. Нужен точке сбора:
## отряд там ещё не набран (бойцы выходят по одному), и считать его габарит по
## наличному составу значило бы получать РАЗНЫЙ ответ на каждого выходящего —
## первый встал бы в одном месте, десятый в другом
func free_squad_spot(sid: int, wanted: Vector3, ignore: Dictionary = {},
		radius: float = 0.0) -> Vector3:
	if not _Opt.spot_memo:
		return _free_squad_spot(sid, wanted, ignore, radius)
	spot_memo_begin()
	var r: Vector3 = _free_squad_spot(sid, wanted, ignore, radius)
	spot_memo_end()
	return r

func _free_squad_spot(sid: int, wanted: Vector3, ignore: Dictionary, radius: float) -> Vector3:
	var mine: float = radius if radius > 0.0 else squad_spot_radius(sid)
	if mine <= 0.0:
		return wanted
	# Фракция читается ОДИН раз: отряда с таким номером может уже не быть
	# (точка сбора спрашивает про ещё не набранный отряд)
	var my_fac: int = -2
	if squads.has(sid):
		my_fac = int((squads[sid] as Dictionary).get("faction", -2))
	var spot := wanted
	# ── ДЁШЕВО (ТЗ 30.11.2026, ручка spot_cheap) ─────────────────────────────
	# Центр каждого отряда считался обходом его состава в КАЖДОМ из трёх
	# проходов: 6.3 мс из 9.4 на приказ одному отряду при 100 отрядах. Теперь
	# центр считается раз на вызов, а отряды заведомо вдали (и первый живой
	# боец, и его пост дальше зазора + габарита + предела сдвига) не считаются
	var cheap: bool = _Opt.spot_cheap
	var oc_memo: Dictionary = {}
	var by_list: bool = _Opt.spot_memo and cheap
	var near: Array = []
	if by_list:
		for row in _spot_list(my_fac):
			if row[0] == sid or ignore.has(row[0]):
				continue
			var rc: Vector3 = _spot_row_centre(row, wanted.x, wanted.z, mine + 4.0 * float(row[1]) + SQUAD_SPOT_GAP + 10.0 + SQUAD_SPOT_MAX_SHIFT)
			if rc != Vector3.INF:
				near.append([rc.x, rc.z, mine + float(row[1]) + SQUAD_SPOT_GAP])
	for _pass in range(SQUAD_SPOT_PASSES):
		var moved := false
		for e in near:
			var ex: float = spot.x - e[0]
			var ez: float = spot.z - e[1]
			var en: float = e[2]
			var e2: float = ex * ex + ez * ez
			if e2 >= en * en:
				continue
			var ed: float = sqrt(e2)
			if ed < 0.01:
				var ea: float = TAU * fposmod(float(sid) * 0.61803398875, 1.0)
				ex = cos(ea)
				ez = sin(ea)
				ed = 1.0
			spot.x = e[0] + ex / ed * en
			spot.z = e[1] + ez / ed * en
			moved = true
		for key in ([] if by_list else squads.keys()):
			var other: int = int(key)
			if other == sid or ignore.has(other):
				continue
			var osq: Dictionary = squads[key]
			# Чужие отряды помехой не считаем: сквозь них ходят и дерутся,
			# и уступать им место приказом было бы подсказкой игроку
			if int(osq.get("faction", -1)) != my_fac:
				continue
			var orad: float = squad_spot_radius(other)
			if orad <= 0.0:
				continue
			# Где отряд СТОИТ, а не где ему велели: место занимают тела
			var oc: Vector3
			if cheap:
				var mv: Variant = oc_memo.get(other)
				if mv == null:
					oc = Vector3.INF
					if not _spot_far(osq, wanted, mine + orad + SQUAD_SPOT_GAP + 3.0 * orad + 10.0 + SQUAD_SPOT_MAX_SHIFT):
						oc = _squad_spot_centre(other)
					oc_memo[other] = oc
				else:
					oc = mv
			else:
				oc = _squad_spot_centre(other)
			if oc == Vector3.INF:
				continue
			var dx: float = spot.x - oc.x
			var dz: float = spot.z - oc.z
			var need: float = mine + orad + SQUAD_SPOT_GAP
			var d2: float = dx * dx + dz * dz
			if d2 >= need * need:
				continue
			var d: float = sqrt(d2)
			# Точно в центре чужого места — уходим по стабильному направлению,
			# выведенному из номера отряда: два прогона одного боя обязаны
			# дать одну картину
			if d < 0.01:
				var a: float = TAU * fposmod(float(sid) * 0.61803398875, 1.0)
				dx = cos(a)
				dz = sin(a)
				d = 1.0
			spot.x = oc.x + dx / d * need
			spot.z = oc.z + dz / d * need
			moved = true
		if not moved:
			break
	# Не уводим приказ дальше разумного: лучше слегка наложиться, чем увести
	# отряд в другой конец поля
	var sx: float = spot.x - wanted.x
	var sz: float = spot.z - wanted.z
	var shift: float = sqrt(sx * sx + sz * sz)
	if shift > SQUAD_SPOT_MAX_SHIFT:
		var k: float = SQUAD_SPOT_MAX_SHIFT / shift
		spot.x = wanted.x + sx * k
		spot.z = wanted.z + sz * k
	# ── НЕ В КРАЙ КАРТЫ И НЕ ДРУГ НА ДРУГА (ТЗ 19.12.2026, spot_free_ring) ──
	# Выталкивание уводит точку ОТ соседа: отряды, выходящие из крепости один
	# за другим, выстраивались цепочкой в одну сторону, пока не упирались в
	# кромку карты, — там land_target складывал их друг на друга. Если место
	# легло у кромки или осталось занятым, ищем ближайшее свободное кругами
	# вокруг заказанной точки: внутри карты, на проходимом, без соседей
	if _Opt.spot_free_ring and world_bounds_enabled and map_lim_x < 1e8:
		if not _spot_ok(spot, mine, sid, my_fac, ignore):
			var step: float = 2.0 * mine + SQUAD_SPOT_GAP
			var found := false
			for ring in range(1, 6):
				var n: int = 6 * ring
				var best_d: float = INF
				var best := spot
				for i in range(n):
					var a: float = TAU * float(i) / float(n)
					var c := Vector3(wanted.x + cos(a) * step * float(ring), wanted.y, wanted.z + sin(a) * step * float(ring))
					if not _spot_ok(c, mine, sid, my_fac, ignore):
						continue
					# Из годных на кольце — ближе к середине карты (в свободную зону)
					var dd: float = c.x * c.x + c.z * c.z
					if dd < best_d:
						best_d = dd
						best = c
						found = true
				if found:
					spot = best
					break
	return land_target(spot)

## Годится ли место под отряд радиуса mine: целиком в карте (не у кромки), на
## проходимом, без своих отрядов ближе суммы габаритов
func _spot_ok(p: Vector3, mine: float, sid: int, my_fac: int, ignore: Dictionary) -> bool:
	var m: float = mine + SQUAD_EDGE_PAD
	if absf(p.x) > map_lim_x - m or absf(p.z) > map_lim_z - m:
		return false
	if not is_passable(p.x, p.z):
		return false
	if _Opt.spot_memo:
		for row in _spot_list(my_fac):
			if row[0] == sid or ignore.has(row[0]):
				continue
			var rn: float = mine + float(row[1]) + SQUAD_SPOT_GAP * 0.5
			var rc: Vector3 = _spot_row_centre(row, p.x, p.z, rn + 4.0 * float(row[1]) + 12.0)
			if rc != Vector3.INF and (p.x - rc.x) * (p.x - rc.x) + (p.z - rc.z) * (p.z - rc.z) < rn * rn:
				return false
		return true
	for key in squads.keys():
		var other: int = int(key)
		if other == sid or ignore.has(other):
			continue
		var osq: Dictionary = squads[key]
		if int(osq.get("faction", -1)) != my_fac:
			continue
		var orad: float = squad_spot_radius(other)
		if orad <= 0.0:
			continue
		var need: float = mine + orad + SQUAD_SPOT_GAP * 0.5
		if _spot_far(osq, p, need + 4.0 * orad + 12.0):
			continue
		var oc: Vector3 = _squad_spot_centre(other)
		if oc == Vector3.INF:
			continue
		if (p.x - oc.x) * (p.x - oc.x) + (p.z - oc.z) * (p.z - oc.z) < need * need:
			return false
	return true

## ── МЕСТО ОТРЯДА — ЭТО КУДА ОН ИДЁТ, А НЕ ГДЕ ОН СЕЙЧАС ───────────────────
## Первая версия брала текущий центр масс, и этого оказалось мало. Жалоба
## описывает ровно тот случай, когда разница решает: игрок шлёт отряды в одну
## точку ОДИН ЗА ДРУГИМ. Второй приказ отдаётся, пока первый отряд ещё в пути и
## физически далеко от точки, — по текущему центру он место НЕ занимает, и
## второй отряд спокойно целится туда же. Через десять секунд оба приходят и
## встают друг на друга (замер: одна перекрывающаяся пара, 1.04 м).
##
## Занятым место делает ПРИКАЗ, а не тело: post_pos бойцов и есть «куда мы
## идём и где будем стоять». Живой центр остаётся запасным ответом — для тех,
## кому приказа на движение не давали ни разу
## Отряд заведомо дальше lim от точки: первый живой боец И его пост дальше
func _spot_far(osq: Dictionary, p: Vector3, lim: float) -> bool:
	var l2: float = lim * lim
	for m in (osq["members"] as Array):
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var q: Vector3 = u.position
		if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) <= l2:
			return false
		if u._post_valid:
			var pp: Vector3 = u.post_pos
			if (pp.x - p.x) * (pp.x - p.x) + (pp.z - p.z) * (pp.z - p.z) <= l2:
				return false
		return true
	return true

func _squad_spot_centre(sid: int) -> Vector3:
	var men: Array = (squads[sid] as Dictionary)["members"]
	var live: Array = []
	for m in men:
		if not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		live.append(u)
	if live.is_empty():
		return Vector3.INF
	var posts: Vector3 = _squad_post_centre(live)
	if posts != Vector3.INF:
		# ── ПОСТ ЗАНИМАЕТ МЕСТО, ПОКА ОТРЯД НА НЁМ ИЛИ ИДЁТ К НЕМУ (ТЗ
		# 25.11.2026, вечер, п. 1; ручка spot_by_fact) ── post_pos переживает
		# уход отряда: рабочий, ушедший с флажка к жиле, отряд, ушедший в бой
		# по приказу атаки или [A], — их посты оставались у флажка, и каждый
		# следующий заказ вставал всё дальше от него (скриншоты 25.11: рабочий
		# в 9 м от флажка, лучники в 4 м выше). Отряд далеко от своего поста и
		# не на марше — место занимают его тела там, где они есть
		if _Opt.spot_by_fact:
			var c: Vector3 = _centroid_of(live)
			var far: float = squad_spot_radius(sid) + SPOT_POST_NEAR
			if Vector2(c.x - posts.x, c.z - posts.z).length() > far:
				var u0 := live[0] as Unit
				var busy: bool = u0.has_method("has_job") and bool(u0.call("has_job"))
				var marching := 0
				if not busy:
					for m2 in live:
						if (m2 as Unit).state == Unit.State.MOVING:
							marching += 1
				if busy or marching * 2 < live.size():
					spot_fact_hits += 1
					return c
		return posts
	return _centroid_of(live)

## Дальше этого от центра постов (сверх радиуса места) отряд «не на посту», м
const SPOT_POST_NEAR := 4.0
var spot_fact_hits: int = 0       # стендам

## ── ГРУППОВОЕ ПРОДВИЖЕНИЕ ФАЛАНГИ (спринт 20, модуль 4.3) ──────────────────
## Раз в PHALANX_PRESS_SEC отряд копейщиков в стойке «Защита» смотрит на
## PHALANX_PRESS_RANGE вперёд от своего фронта: враг там есть, а дотянуться до
## него не может никто — ВСЯ фаланга делает шаг PHALANX_PRESS_STEP вперёд по
## курсу, сохраняя строй (каждый — на свою точку, сдвинутую на тот же вектор;
## разметка сдвигается вместе). Отдельный боец из шеренги не выбегает (см.
## Unit._check_auto_aggro, PHALANX_PULL_UP_SINGLE). Под приказом игрока
## (замок цели, марш) отряд не трогается — приказ важнее
const PHALANX_PRESS_SEC := 0.3
const PHALANX_PRESS_RANGE := 5.0
const PHALANX_PRESS_STEP := 1.0
var _phalanx_press_t: float = 0.0
var phalanx_presses: int = 0

func _sweep_phalanx_press(delta: float) -> void:
	_phalanx_press_t -= delta
	if _phalanx_press_t > 0.0:
		return
	_phalanx_press_t = PHALANX_PRESS_SEC
	# ── РАЗВОРОТ (ТЗ 03.11.2026, п. 3): «ЗАЩИТА» МОНОЛИТНА ─────────────────
	# Подача всей фаланги к врагу в 5 м (спринт 20) и была тем «сдвигом с
	# места», на который жалуется владелец: отряд в [S] обязан стоять на
	# своей точке и отвечать только тому, кто бьёт в упор. Под ручкой
	# hold_monolith подачи нет; qa_sprint20 E6 переписан под разворот
	if _Opt.hold_monolith:
		return
	for key in squads.keys():
		var sid: int = int(key)
		var sq: Dictionary = squads[key]
		if String(sq.get("type", "")) != "spearman":
			continue
		var mem: Array = sq.get("members", [])
		if mem.is_empty():
			continue
		var course: Vector3 = squad_course(sid)
		if course.length_squared() < 1e-6:
			continue
		var live: Array = []
		var front_d: float = -INF
		var reach: float = 0.0
		var hold := false
		var busy := false
		for m in mem:
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			if u.target_lock or u.player_order_active() or u.state == Unit.State.MOVING:
				busy = true
				break
			if not u._stance_holds_ground():
				break
			hold = true
			live.append(u)
			reach = maxf(reach, u.attack_range)
			var pp: Vector3 = u.position if u._local_xform else u.global_position
			front_d = maxf(front_d, pp.x * course.x + pp.z * course.z)
		if busy or not hold or live.is_empty():
			continue
		var c: Vector3 = _centroid_of(live)
		var fc: Vector3 = c + course * (front_d - (c.x * course.x + c.z * course.z))
		var probe: Vector3 = fc + course * (PHALANX_PRESS_RANGE * 0.5)
		var f: int = int(sq.get("faction", -1))
		var best_d := INF
		for of in range(Constants.FACTION_COUNT):
			if of == f:
				continue
			var e = army.nearest_of_side(probe.x, probe.z, of, PHALANX_PRESS_RANGE * 0.5 + 1.0)
			if e == null or not is_instance_valid(e):
				continue
			var eu := e as Unit
			if eu == null or eu.is_dead():
				continue
			var ep: Vector3 = eu.global_position
			var ahead: float = (ep.x - fc.x) * course.x + (ep.z - fc.z) * course.z
			if ahead <= 0.0 or ahead > PHALANX_PRESS_RANGE:
				continue
			# НАВСТРЕЧУ НАБЕГАЮЩЕМУ НЕ ШАГАЕМ: конница с разгона и бегущая
			# пехота сами приходят на копья, а шаг навстречу разваливал бы
			# стенку ровно в миг удара (qa_sprint18b B6: «сдвинуто 12»)
			if eu.velocity.x * course.x + eu.velocity.z * course.z < -0.2 or eu.is_charging:
				continue
			best_d = minf(best_d, ahead)
		if best_d == INF or best_d <= reach:
			continue
		var step: float = minf(PHALANX_PRESS_STEP, best_d - reach * 0.8)
		if step <= 0.05:
			continue
		var shift: Vector3 = course * step
		var slots: Array = sq.get("slots", [])
		for i in range(slots.size()):
			slots[i] = (slots[i] as Vector3) + shift
		if _Opt.cmd_meter: _Opt.cmd_src = "phalanx_press"
		for u2 in live:
			var uu := u2 as Unit
			uu.command_move(land_target(uu.global_position + shift), false, course)
		if _Opt.cmd_meter: _Opt.cmd_src = ""
		phalanx_presses += 1

## ── ОЧЕРЕДЬ СМЫКАНИЯ: ОДИН ОТРЯД В КАДР (BigStand, этап 1) ──────────────────
## Обход ставит все развалившиеся отряды в очередь, а смыкание раздаётся по
## одному отряду за физкадр. Раньше сотня-другая `command_move` (маршрут,
## пробуждение, грязная поза на каждого) уходила одним кадром на ВСЕ отряды
## разом — пик `tail_reform` 12-39 мс, то есть фриз после боя
var _reform_queue: Array = []

## ── ОТСТУПЛЕНИЕ ПО ФАКТУ (BigStand, этап 1) ─────────────────────────────────
## Отряд, чьё смыкание не убрало дрейф (ячейки лежат в чужих телах, к ним не
## дойти), получает откат ×2 на каждую неудачу подряд, до потолка — тот же
## приём, что у кайта гнолла: «отойти некуда — не бежать на месте». Неудача
## судится ПО СВОЙСТВУ: дрейф виден снова раньше REFORM_FAIL_WINDOW_MS после
## выданного смыкания. Дрейф ушёл — счёт сброшен
const REFORM_FAIL_WINDOW_MS := 3000
const REFORM_BACKOFF_BASE_MS := 1800
const REFORM_BACKOFF_MAX_MS := 8000
## ── МЁРТВАЯ ОСТАНОВКА (ТЗ 20.09.2026, п. 3) ────────────────────────────────
## Сколько безуспешных смыканий подряд отряд терпит, прежде чем принять строй
## как есть. Заказ дословно: «если центр отряда достиг точки и остановился,
## юниты ДОЛЖНЫ МЕРТВО ВСТАТЬ; запретить им непрерывно искать идеальное
## микро-место и толкаться». Откат ×2 растягивал дёрганье до восьми секунд,
## но не прекращал его: у леса и построек ячейки разметки недостижимы в
## принципе, и отряд переступал до конца партии
const REFORM_GIVEUP := 3

## Принять строй КАК ЕСТЬ: разметка переносится на текущие точки живых, посты
## тоже, счёт неудач сброшен, отряд помечен «стоит мёртво». Ни одного приказа
## при этом не выдаётся — в том и смысл
func _formation_settle(sid: int) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	var men: Array = sq.get("members", [])
	var slots: Array = []
	var course: Vector3 = squad_course(sid)
	var tidy: Dictionary = _settle_tidy_targets(sq, men, course) if _Opt.reform_tidy else {}
	for m in men:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var tv: Variant = tidy.get(u)
		if tv != null:
			# Отбившийся — не «как есть», а на свободное место строя одним шагом
			p = tv
			reform_move_q.append([u, p, true, course])
			settle_tidied += 1
		u.post_pos = p
		u._post_valid = true
		u._settled = true
		u._post_loose = false
		# Застывший «как есть» смотрит по курсу отряда, а не по ходу (ТЗ 29.09.2026)
		if course.length_squared() > 1e-6:
			u._facing = course.normalized()
			u.mark_flip_dirty()
		slots.append(p)
	if slots.is_empty():
		return
	sq["slots"] = slots
	sq["reform_fails"] = 0
	sq["reform_settled"] = true
	sq["reform_next_ms"] = 0
	formation_settles += 1

## Стендам: сколько раз строй принимался «как есть»
var formation_settles: int = 0
## Сколько отбившихся «как есть» вернул в строй reform_tidy
var settle_tidied: int = 0

## ── ОТБИВШИЕСЯ ПРИ «КАК ЕСТЬ» (ТЗ 02.12.2026 п. 6, ручка reform_tidy) ──────
## Мёртвая остановка принимала строй вместе с одиночками, застрявшими в 2-6 м
## от тела отряда (у леса, за чужим строем): они так и стояли криво. Боец без
## своих ближе TIDY_GAP получает ближайшую свободную точку прежней разметки
## (или место за ближайшим товарищем) — один шаг, дальше «стоит мёртво»
const TIDY_GAP := 1.6
const TIDY_FREE := 0.6

func _settle_tidy_targets(sq: Dictionary, men: Array, course: Vector3) -> Dictionary:
	var out: Dictionary = {}
	var pos: Array = []
	var us: Array = []
	for m in men:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned or u.retreating or u.player_order_active():
			continue
		us.append(u)
		pos.append(u.position if u._local_xform else u.global_position)
	var n: int = us.size()
	if n < 4:
		return out
	var stray: PackedByteArray = PackedByteArray()
	stray.resize(n)
	var ns: int = 0
	for i in range(n):
		var pi: Vector3 = pos[i]
		var lone := true
		for j in range(n):
			if j == i:
				continue
			var pj: Vector3 = pos[j]
			if absf(pj.x - pi.x) < TIDY_GAP and absf(pj.z - pi.z) < TIDY_GAP 					and Vector2(pj.x - pi.x, pj.z - pi.z).length() < TIDY_GAP:
				lone = false
				break
		if lone:
			stray[i] = 1
			ns += 1
	if ns == 0 or ns * 4 > n:
		return out          # строй рассыпан целиком — это не «одиночки»
	var old: Array = sq.get("slots", [])
	var taken: Array = []
	for i in range(n):
		if stray[i] == 0:
			taken.append(pos[i])
	var back: Vector3 = -course.normalized() if course.length_squared() > 1e-6 else Vector3.ZERO
	for i in range(n):
		if stray[i] == 0:
			continue
		var pi: Vector3 = pos[i]
		var best := Vector3.INF
		var bd := INF
		for sl in old:
			var v: Vector3 = sl
			if not _tidy_free(v, taken):
				continue
			if not is_passable(v.x, v.z):
				continue
			var d: float = Vector2(v.x - pi.x, v.z - pi.z).length_squared()
			if d < bd:
				bd = d
				best = v
		if best == Vector3.INF:
			# Разметки нет — встать за ближайшим товарищем
			var nb := Vector3.INF
			var nd := INF
			for t in taken:
				var tv: Vector3 = t
				var d2: float = Vector2(tv.x - pi.x, tv.z - pi.z).length_squared()
				if d2 < nd:
					nd = d2
					nb = tv
			if nb == Vector3.INF:
				continue
			var cand: Vector3 = nb + back * 0.9
			if not is_passable(cand.x, cand.z) or not _tidy_free(cand, taken):
				continue
			best = cand
		best.y = get_terrain_height(best.x, best.z)
		out[us[i]] = best
		taken.append(best)
	return out

func _tidy_free(v: Vector3, taken: Array) -> bool:
	for t in taken:
		var tv: Vector3 = t
		if absf(tv.x - v.x) < TIDY_FREE and absf(tv.z - v.z) < TIDY_FREE:
			return false
	return true

## [боец, место, шагом ли, курс] — ходы смыкания, не выданные в такт решения
var reform_move_q: Array = []
var _reform_move_i: int = 0
const REFORM_MOVE_USEC := 1500

func _reform_moves_drain() -> void:
	var deadline: int = Time.get_ticks_usec() + REFORM_MOVE_USEC
	if _Opt.cmd_meter: _Opt.cmd_src = "close_ranks"
	while _reform_move_i < reform_move_q.size():
		var e: Array = reform_move_q[_reform_move_i]
		_reform_move_i += 1
		var raw = e[0]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		# За такт ожидания боец мог получить приказ, цель или уйти в отход
		if u == null or u.is_dead() or u.garrisoned or u.retreating or u.player_order_active():
			continue
		if u.state == Unit.State.ATTACKING and u.attack_target != null and is_instance_valid(u.attack_target):
			continue
		if u.squad_id > 0 and (squad_in_combat(u.squad_id) or squad_fight_near(u.squad_id)):
			continue
		u.allow_reform_move()
		u.command_move(e[1], bool(e[2]), e[3])
		if Time.get_ticks_usec() >= deadline:
			break
	if _Opt.cmd_meter: _Opt.cmd_src = ""
	if _reform_move_i >= reform_move_q.size():
		reform_move_q.clear()
		_reform_move_i = 0

func _reform_drain() -> void:
	var _dm: bool = _Opt.sys_meter
	var _d0: int = Time.get_ticks_usec() if _dm else 0
	if not reform_move_q.is_empty():
		_reform_moves_drain()
		if _dm: _d0 = _sys_lap("rd_moves", _d0)
	while not _reform_queue.is_empty():
		var sid: int = int(_reform_queue.pop_front())
		if not squads.has(sid) or squad_in_combat(sid) or squad_fight_near(sid):
			continue
		var sq: Dictionary = squads[sid]
		if squad_close_ranks(sid, true):
			sq["reform_at"] = Unit.game_ms()
		if _dm: _sys_lap("rd_close", _d0)
		return

func _sweep_reform(delta: float) -> void:
	var _rs: bool = _Opt.sys_meter
	var _r0: int = Time.get_ticks_usec() if _rs else 0
	_reform_drain()
	if _rs: _sys_lap("r_drain", _r0)
	_reform_sweep_t -= delta
	if _Opt.phase_keep:
		# ── ОБХОД ПОРЦИЯМИ (этап 3, 28.09.2026): срез отрядов за кадр, полный
		# круг за REFORM_SWEEP_SEC. Прежде все отряды судились одним кадром раз
		# в 0.3 с (squad_members + обход состава у каждого) — tail_reform пиком
		if _reform_cursor >= _reform_keys.size():
			if _reform_sweep_t > 0.0:
				return
			_reform_sweep_t = REFORM_SWEEP_SEC
			_reform_keys = squads.keys()
			_reform_cursor = 0
			if _reform_keys.is_empty():
				return
		var per: int = maxi(int(ceil(float(_reform_keys.size()) / maxf(REFORM_SWEEP_SEC * 60.0, 1.0))), 1)
		var now_p: int = Unit.game_ms()
		var end_i: int = mini(_reform_cursor + per, _reform_keys.size())
		for k in range(_reform_cursor, end_i):
			var sid_k: int = int(_reform_keys[k])
			if squads.has(sid_k):
				_reform_check_squad(sid_k, now_p)
		_reform_cursor = end_i
		return
	if _reform_sweep_t > 0.0:
		return
	_reform_sweep_t = REFORM_SWEEP_SEC
	var now: int = Unit.game_ms()
	for key in squads.keys():
		_reform_check_squad(int(key), now)

## ═════════════════════════════════════════════════════════════════════════════
## ВОЗВРАТ НА МЕСТА В БОЮ — SNAP-TO-OFFSET (ТЗ 13.11.2026, ночь, ручка combat_slot_pull)
## ═════════════════════════════════════════════════════════════════════════════
## Отряд — «кирпич»: у каждого бойца своя ячейка сетки, то есть смещение от
## центра разметки (sq["slots"], последний строевой приказ или смыкание).
## Пока идёт бой, смыкание запрещено целиком (squad_in_combat), и отряд,
## перемешанный стычкой, растворялся в общей массе до самого конца драки.
## Теперь раз в COMBAT_PULL_MS свободные бойцы дерущегося отряда мягко
## возвращаются на СВОЮ ячейку, перенесённую к текущему центру отряда.
## Свободный — это IDLE, без цели, без приказа игрока, не в отходе/панике/сне
## и без врага в COMBAT_PULL_FOE_R (стоящий у врага пусть дерётся). Коробку
## (SquadBox) не трогаем — она держит места сама; конницу и орду тоже (разгон,
## толпа). Смещение бойца запоминается ОДИН раз на разметку (sq["pull_off"]
## по id): приказ возврата переписывает post_pos, и считать смещение от поста
## повторно значило бы уехать вдвое
const COMBAT_PULL_MS := 3000
const COMBAT_PULL_MIN_M := 2.0
const COMBAT_PULL_FOE_R := 5.0
const COMBAT_PULL_SKIP := {"worker": true, "horseman": true, "goblin_rider": true,
	"troll": true, "pig_boss": true, "gnoll": true, "big_goblin": true,
	"catapult": true, "monk": true}
var combat_pulls: int = 0            # стендам: сколько бойцов вернули на место

func _combat_slot_pull(sid: int, sq: Dictionary, now: int) -> void:
	if now < int(sq.get("pull_ms", 0)):
		return
	sq["pull_ms"] = now + COMBAT_PULL_MS
	if COMBAT_PULL_SKIP.has(String(sq.get("type", ""))) or squad_is_horde(sid):
		return
	if not box.box_of(sid).is_empty():
		return
	var slots: Array = sq.get("slots", [])
	if slots.size() < 2:
		return
	var sc := Vector3.ZERO
	for s in slots:
		sc += s as Vector3
	sc /= float(slots.size())
	# Новая разметка — смещения снимаются заново
	var key: Vector3 = sq.get("pull_key", Vector3.INF)
	if key.distance_squared_to(sc) > 0.01:
		sq["pull_key"] = sc
		sq["pull_off"] = {}
	var offs: Dictionary = sq.get("pull_off", {})
	var mem: Array = sq["members"]
	var live: Array = []
	for m in mem:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			live.append(m)
	if live.size() < 3:
		return
	var cen: Vector2 = squad_centre_xz(sid)
	if cen == Vector2.INF:
		return
	# Стрелков не трогаем — их строй держит линия стрельбы (archer_fire_line);
	# отряд под приказом или замком игрока — тоже: приказ игрока сильнее
	# строя (иначе рвалась серия ярости двуручника — qa_new_units K3)
	if not (live[0] as Unit).pursues_target():
		return
	for m0 in live:
		var u0 := m0 as Unit
		if u0.target_lock or u0.player_order_active():
			return
	var course: Vector3 = sq.get("course", Vector3.ZERO)
	var fac: int = int(sq.get("faction", 0))
	for m in live:
		var u := m as Unit
		var id: int = u.get_instance_id()
		var ov: Variant = offs.get(id)
		if ov == null:
			if not u._post_valid:
				continue
			ov = Vector3(u.post_pos.x - sc.x, 0.0, u.post_pos.z - sc.z)
			offs[id] = ov
		if u.state != Unit.State.IDLE or u.attack_target != null or u.target_lock \
				or u.retreating or u._panicked or u.dormant or u.garrisoned \
				or u.player_order_active():
			continue
		var up: Vector3 = u.position if u._local_xform else u.global_position
		var off: Vector3 = ov
		var tx: float = cen.x + off.x
		var tz: float = cen.y + off.z
		if (tx - up.x) * (tx - up.x) + (tz - up.z) * (tz - up.z) < COMBAT_PULL_MIN_M * COMBAT_PULL_MIN_M:
			continue
		# Стоит на своём посту — уже на месте: живой центр (медиана) не равен
		# среднему разметки, и «ячейка от центра» уводила стоящих (qa_archer_fix B4)
		if u._post_valid and Vector2(u.post_pos.x - up.x, u.post_pos.z - up.z).length() < COMBAT_PULL_MIN_M:
			continue
		if army.enemy_near(up.x, up.z, fac, COMBAT_PULL_FOE_R):
			continue
		if not is_passable(tx, tz):
			continue
		if _Opt.cmd_meter: _Opt.cmd_src = "combat_pull"
		u.command_move(Vector3(tx, get_terrain_height(tx, tz), tz), false, course)
		if _Opt.cmd_meter: _Opt.cmd_src = ""
		combat_pulls += 1
	sq["pull_off"] = offs

## Срез отрядов порционного обхода смыкания (phase_keep)
var _reform_keys: Array = []
var _reform_cursor: int = 0

## Одна проверка дрейфа отряда (тело прежнего обхода _sweep_reform): в бою —
## часы покоя, на марше — пропуск, дрейф без успеха — откат, иначе в очередь
func _reform_check_squad(sid: int, now: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	var slots: Array = sq.get("slots", [])
	# Разметки нет — строиться не во что, КРОМЕ отряда, вставшего концом боя
	# «где стоит»: ему разметку достроит squad_close_ranks (ТЗ 31.10.2026, вечер)
	if slots.is_empty() and not (_Opt.idle_form_up and _squad_has_loose(sq)):
		return
	# ── РАБОЧИХ НЕ СТРОИМ НИКОГДА ──────────────────────────────────────
	# Рабочий числится отрядом из одного человека, и разметка у такого
	# отряда завестись МОЖЕТ (её достраивает squad_close_ranks). Дальше
	# смыкание слало бы ему command_move — а тот сбрасывает и рубку, и
	# стройку, и добычу. Ровно это владелец и видел: «рабочие доходят до
	# объекта, делают пару процентов и бросают команду». У рабочего своя
	# работа и свой автомат состояний, и строй к нему отношения не имеет
	if String(sq.get("type", "")) == "worker":
		return
	# Спящий отряд в очередь смыкания не ставим: squad_close_ranks ему
	# откажет (reform_skip_dormant), а очередь разбирается по отряду за кадр
	if _Opt.reform_skip_dormant:
		var mm: Array = sq["members"]
		if not mm.is_empty() and is_instance_valid(mm[0]) and (mm[0] as Unit).dormant:
			return
	# ── В БОЮ НЕ СТРОИМСЯ, И ПОСЛЕ БОЯ — НЕ СРАЗУ ──────────────────────
	# Часы «когда нас перестали трогать» взводятся ЗДЕСЬ и только здесь.
	# Бой — это и есть внешнее воздействие; пока он идёт, отряду не до
	# строя, а сразу после него бойцы ещё расходятся с мест
	if squad_in_combat(sid):
		sq["calm_ms"] = now
		sq.erase("reform_settled")
		sq.erase("judge_sig")
		var _rp0: int = Time.get_ticks_usec() if _Opt.sys_meter else 0
		_combat_slot_pull(sid, sq, now)
		if _Opt.sys_meter: _sys_lap("r_pull", _rp0)
		return
	# ── ОТРЯД, ВСТАВШИЙ МЁРТВО, БОЛЬШЕ НЕ ТРОГАЕМ (ТЗ 20.09.2026, п. 3)
	# Признак ставит _formation_settle после нескольких безуспешных
	# смыканий: места заняты стволами или чужими телами, и каждое
	# следующее смыкание только гоняет строй туда-сюда (скриншоты
	# 13-15 — один отряд, три секунды, бойцы колышутся на месте).
	# Снимают его бой (выше) и любая новая разметка (squad_set_formation)
	if bool(sq.get("reform_settled", false)):
		return
	if now - int(sq.get("calm_ms", 0)) < int(REFORM_SETTLE_SEC * 1000.0):
		return
	# ── СВОДКА ИЗ ЯДРА (ручка tail_core, 26.11.2026) ── исход «кто-то в атаке /
	# большинство идёт / живых нет» виден по колонке состояний без обхода
	# состава; строй, который с прошлого чистого суда не сдвинулся и не сменил
	# состояний (подпись), заново не судится. Строк в ядре не столько, сколько
	# членов (павшие не вычищены, боец без строки) — прежний полный путь
	var _tsig: int = 0
	if _Opt.tail_core and (_Opt.tail_core_parts & 1) != 0:
		var sc: int = army.squad_tail_scan(sid, Unit.State.IDLE, Unit.State.MOVING, Unit.State.ATTACKING)
		var rows_c: int = sc & 0xFFF
		if rows_c > 0 and rows_c == (sq["members"] as Array).size():
			var live_c: int = (sc >> 12) & 0xFFF
			if live_c == 0 or ((sc >> 48) & 0xFFF) > 0 or ((sc >> 36) & 0xFFF) * 2 > live_c:
				return
			_tsig = army.squad_tail_sig()
			var js: Variant = sq.get("judge_sig")
			if js != null and int(js) == _tsig:
				tail_core_skips += 1
				return
	var men := squad_members(sid)
	if men.is_empty():
		return
	var live := 0
	var moving := 0
	var busy := false
	var drift := 0
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		live += 1
		# Идущий не судится: идут и по приказу, и возвращаясь из этого же
		# смыкания. Отряд НА МАРШЕ (большинство в движении) пропускаем —
		# его посты уже переставлены в новые слоты
		if u.state == Unit.State.MOVING:
			moving += 1
			continue
		# Любой занятый боем отменяет смыкание для ВСЕГО отряда: строй —
		# дело мирное, а command_move снял бы бойцу цель
		if u.state == Unit.State.ATTACKING or u.attack_target != null \
				or u.target_lock or u.retreating:
			busy = true
			break
		if not u._post_valid:
			continue
		# ── ПОСТ «ГДЕ СТОЮ» ПОСЛЕ БОЯ — НЕ СТРОЙ (ТЗ 31.10.2026, вечер) ──────
		# «Догнал, уничтожил — собрался в строй»: дрейф от такого поста нулевой,
		# и отряд стоял бы россыпью. Считается дрейфом — отряд смыкается по месту
		if u._post_loose and _Opt.idle_form_up:
			drift += 1
			continue
		# Точка бойца — ОДНИМ чтением и по дешёвому пути (правило 2).
		# Здесь стояли ДВА обращения к global_position подряд, а свойство
		# это, а не поле: каждое проверяет мировую матрицу. Обход идёт по
		# ВСЕМУ составу всех отрядов трижды в секунду
		var up: Vector3 = u.position if u._local_xform else u.global_position
		var dx: float = up.x - u.post_pos.x
		var dz: float = up.z - u.post_pos.z
		if dx * dx + dz * dz > REFORM_DRIFT * REFORM_DRIFT:
			drift += 1
	if busy or live == 0 or moving * 2 > live:
		return
	# Все на постах, но посты разъехались кучами (см. _posts_scattered) —
	# это тоже дрейф строя, а не «цел»
	if drift == 0 and moving == 0 and _posts_scattered(sid, men):
		drift = 1
	if drift == 0:
		sq["reform_fails"] = 0
		if _tsig != 0:
			sq["judge_sig"] = _tsig
		return
	sq.erase("judge_sig")
	if now < int(sq.get("reform_next_ms", 0)):
		return
	# Смыкание выдавалось недавно, а дрейф на месте — оно не помогло:
	# ячейки заняты чужими телами или строй некуда собрать. Откат ×2
	var fails: int = int(sq.get("reform_fails", 0))
	# ── ОКНО НЕУДАЧИ ШИРЕ ОСТЫВАНИЯ (ТЗ 04.11.2026, ручка reform_fail_span) ──
	# Нарастающее остывание (reform_backoff) разводит смыкания до 8 с, а
	# неудача судилась окном 3 с: дрейф, вернувшийся через 8 с, не считался
	# неудачей никогда, и отряд с недостижимой разметкой смыкался каждые
	# 8.2 с до конца партии (зонд qa_order_spam: конница орды 35 раз подряд,
	# ни одного боя). Неудача — дрейф после смыкания БЕЗ боя между ними
	var rat: int = int(sq.get("reform_at", -100000))
	var failed: bool = now - rat < REFORM_FAIL_WINDOW_MS
	if not failed:
		failed = now - rat < REFORM_FAIL_WINDOW_MS + RESHUFFLE_BACKOFF_MAX_MS and int(sq.get("last_hit_ms", -100000)) < rat
	if failed:
		fails += 1
		sq["reform_fails"] = fails
		sq["reform_next_ms"] = now + mini(REFORM_BACKOFF_MAX_MS,
			REFORM_BACKOFF_BASE_MS << mini(fails - 1, 4))
		# Откат ×2 растягивал дёрганье, но не прекращал его никогда:
		# через восемь секунд отряд снова переступал. После
		# REFORM_GIVEUP неудач подряд строй принимается КАК ЕСТЬ —
		# разметка переносится на текущие точки, и отряд стоит мёртво
		if fails >= REFORM_GIVEUP:
			_formation_settle(sid)
			return
	if _reform_queue.has(sid):
		return
	# ВСЁ. Одно действие на отряд, и оно уже написано: squad_close_ranks
	# рассаживает выживших по СВОЕЙ ЖЕ разметке (см. _slots_recentered) —
	# то есть отряд возвращается в свою форму, а не идёт куда-то ещё.
	# Своих остываний и своих проверок у неё достаточно. Раздаётся по
	# одному отряду в кадр (см. _reform_drain)
	_reform_queue.append(sid)


# ═════════════════════════════════════════════════════════════════════════════
# ТОПОТ МАРШИРУЮЩИХ ОТРЯДОВ
# ═════════════════════════════════════════════════════════════════════════════
# Вопрос «идёт ли пехота и как быстро» задаётся ОТРЯДУ, а не бойцу, и здесь для
# этого самое место: реестр отрядов лежит тут, а обход отрядов уже заведён
# соседней строкой (_sweep_reform).
#
# ПОЧЕМУ НЕ СОБЫТИЯМИ «ПОШЁЛ» / «ВСТАЛ». Их пришлось бы расставить по КАЖДОМУ
# пути, где отряд начинает и кончает движение: приказ, прибытие, вступление в
# бой, отход, гарнизон, гибель последнего. Любой забытый путь оставляет вечно
# топающий луп над стоящим отрядом — а луп, в отличие от удара мечом, сам не
# кончается никогда. Опрос состояния такой ошибки не допускает в принципе.

## Как часто пересматривать, кто марширует
const MARCH_SWEEP_SEC := 0.25
## Сколько бойцов опрашиваем в отряде. Здесь выборка УМЕСТНА, в отличие от
## смыкания строя (см. _formation_broken): «идёт ли отряд» — это про
## БОЛЬШИНСТВО состава, а не про тонкий коридор из нескольких человек
const MARCH_PROBE_MAX := 8
## Какая доля опрошенных должна идти, чтобы отряд считался марширующим.
## Половина, а не «хоть кто-то»: в стоящем строю всегда есть один-двое, кого
## подравнивает смыкание или расталкивание, и по ним топать всему отряду незачем
const MARCH_MOVING_FRACTION := 0.5

var _march_sweep_t: float = 0.0
## Переиспользуемый массив: пересобирать его четыре раза в секунду незачем
var _march_entries: Array = []

func _sweep_march_audio(delta: float) -> void:
	_march_sweep_t -= delta
	if _march_sweep_t > 0.0:
		return
	_march_sweep_t = MARCH_SWEEP_SEC
	if AudioManager == null or not is_instance_valid(AudioManager):
		return
	_march_entries.clear()
	for key in squads.keys():
		var sid: int = int(key)
		# ── ЧИТАЕМ СОСТАВ НАПРЯМУЮ, А НЕ ЧЕРЕЗ squad_members() ─────────────
		# squad_members() ТОЛЬКО ВЫГЛЯДИТ читателем. Он же — главный путь
		# расформирования: опустевший отряд он РАСПУСКАЕТ прямо в геттере.
		# Обход, который опрашивает ВСЕ отряды подряд, натыкается на пустые
		# постоянно — барак сначала заводит отряд, а бойцов доставляет
		# следующими кадрами, и такой отряд пуст совершенно законно. Первая
		# версия звала здесь squad_members и уничтожала свежие отряды раньше,
		# чем их успевали наполнить: семь заказов давали один отряд вместо
		# семи (поймал qa_squad, проверка 8)
		var men: Array = (squads[key] as Dictionary)["members"]
		var n: int = men.size()
		# Одиночка — не марш. Рабочий числится отрядом из одного человека, и
		# это ровно тот случай, который отсекается здесь заодно
		if n < 2:
			continue
		# ТУШИ НЕ МАРШИРУЮТ ЛЮДСКИМ ЛУПОМ (ТЗ 12.10.2026, «звук кастрюли»): в
		# лупе марша запечён звон доспехов, а у туши свой шаг (big_step)
		if String((squads[key] as Dictionary).get("type", "")) == "big_goblin":
			continue
		# Конница звучит галопом (ТЗ 13.11.2026, AudioManager._sweep_gallop)
		if AudioManager.gallop_owns(String((squads[key] as Dictionary).get("type", ""))):
			continue
		var stride: int = maxi(1, int(ceil(float(n) / float(MARCH_PROBE_MAX))))
		var live := 0
		var walking := 0
		var running := 0
		var cx := 0.0
		var cz := 0.0
		var i := 0
		while i < n:
			var u := men[i] as Unit
			i += stride
			if u == null or not is_instance_valid(u) or u.is_dead() or u is Worker:
				continue
			live += 1
			cx += u.global_position.x
			cz += u.global_position.z
			# ── ИДУЩИЙ В АТАКУ ТОЖЕ МАРШИРУЕТ ─────────────────────────────
			# Здесь стояло только State.MOVING, и на приказе атаки топот
			# ПРОПАДАЛ целиком: отряд, посланный на противника, идёт к нему в
			# состоянии ATTACKING — цель у него уже назначена, а ног он ещё не
			# донёс. С точки зрения игрока это тот же марш, только злее, и
			# молчать ему не за что.
			#
			# Отличаем «идёт к цели» от «дерётся» по дистанции: пока до цели
			# дальше длины руки, боец шагает. Считается это только по ВЫБОРКЕ
			# (MARCH_PROBE_MAX бойцов на отряд), то есть восемь замеров на
			# отряд четыре раза в секунду
			var afoot: bool = u.state == Unit.State.MOVING
			if not afoot and u.state == Unit.State.ATTACKING \
					and u.attack_target != null and is_instance_valid(u.attack_target):
				var tp: Vector3 = (u.attack_target as Node3D).global_position
				var tdx: float = tp.x - u.global_position.x
				var tdz: float = tp.z - u.global_position.z
				var rr: float = u.reach()
				afoot = tdx * tdx + tdz * tdz > rr * rr
			if afoot:
				walking += 1
				if u.sprinting:
					running += 1
		if live == 0:
			continue
		if float(walking) < float(live) * MARCH_MOVING_FRACTION:
			continue
		# Точка звука — среднее по ВЫБОРКЕ, а не медиана всего отряда. Медиана
		# заведена ради приказов (см. _centroid_of) и стоит полного прохода с
		# сортировкой; источнику звука хватает середины облака, а ошибка в пару
		# метров под ногами марширующей толпы неслышима
		var at := Vector3(cx / float(live), 0.0, cz / float(live))
		at.y = get_terrain_height(at.x, at.z)
		# Бегом — если бежит БОЛЬШИНСТВО идущих: смешанный случай (часть отряда
		# ещё разгоняется) звучит шагом, и это верно — переключаться туда-обратно
		# на каждом обходе хуже, чем чуть опоздать
		_march_entries.append({
			"sid": sid, "at": at, "run": running * 2 > walking,
		})
	AudioManager.march_report(_march_entries)

## ── СЛОЙ «ЗВОН ДОСПЕХОВ» ОТСЮДА СНЯТ (откат, заказ владельца) ──────────────
## Здесь стоял _jingle_armor(): раз в такт обхода он брал случайный из
## марширующих отрядов и запускал на его точке metal_punch с питч-шифтом.
## Владелец: «звучит как регулярный удар по кастрюле, надетой на голову».
##
## Механика была верной по цене (звенел ОТРЯД, а не боец, и не чаще раза в
## треть секунды на всю армию) и неверной по существу: удар металла остаётся
## ударом при любом питче и любой паузе, а поверх непрерывного лупа он ещё и
## слышится метрономом — ухо цепляется за единственное регулярное событие в
## шуме. Звон снаряжения записан ВНУТРИ самого лупа, отдельным слоем его
## изображать нечем — своего сэмпла кольчуги в проекте нет.
##
## Марш от этого не потерял ничего: _march_entries как собирались, так и
## собираются, и уходят в AudioManager.march_report тем же одним пакетом.

# ═════════════════════════════════════════════════════════════════════════════
# ПОГОНЯ — РЕШЕНИЕ ОТРЯДА, А НЕ КАЖДОГО БОЙЦА ПОРОЗНЬ
# ═════════════════════════════════════════════════════════════════════════════
# Жалоба владельца: «при преследовании задние бойцы отстают, теряют цель и
# начинают возвращаться в строй, а передние продолжают бежать. Отряд
# растягивается на полкарты».
#
# Так и было, и причина ровно одна: ПОВОДОК ПОГОНИ БЫЛ ЛИЧНЫМ. Каждый боец
# отсчитывал разрешённые PURSUIT_LIMIT метров от СВОЕЙ точки первого касания
# цели (Unit._pursuit_from). Передние касались раньше и ближе, задние — позже и
# дальше, а кто-то не касался вовсе. Дальше каждый принимал СВОЁ решение:
# передние продолжали гнать (их якорь ещё далеко), задние срывали поводок и
# уходили назад на пост. Отряд честно исполнял два противоположных приказа
# одновременно.
#
# Теперь якорь ОДИН НА ОТРЯД: его ставит тот, кто первым дотянулся до цели, и
# от него меряются все. Значит и поводок кончается у всех разом — отряд гонит
# единым фронтом и разом же возвращается.
#
# ПОЧЕМУ НЕ «ЛИДЕР ПРИНИМАЕТ РЕШЕНИЕ, ОСТАЛЬНЫЕ ИДУТ ЗА НИМ». Лидер — это ещё
# одна сущность, которую надо выбирать, переназначать при его гибели и
# синхронизировать с разметкой строя; ровно эту цену уже платит знаменосец, и
# заводить вторую такую же ради поводка незачем. Общий якорь даёт то же
# поведение (все решают одинаково) одним Vector3 на отряд.
#
# Хранится в отдельном словаре, а не в squads: якорь живёт КОРОЧЕ отряда и
# снимается при каждом новом приказе, а лезть за ним в общий словарь состава
# пришлось бы из горячей ветки подхода
var _pursuit_anchor: Dictionary = {}      # sid -> Vector3

## Якорь погони отряда. Vector3.INF — отряд ещё ни до кого не дотянулся
func squad_pursuit_anchor(sid: int) -> Vector3:
	if sid <= 0:
		return Vector3.INF
	var a: Variant = _pursuit_anchor.get(sid)
	return a if a != null else Vector3.INF

## Поставить якорь, если его ещё нет. Первым касанием и ставится
func squad_pursuit_anchor_set(sid: int, at: Vector3) -> void:
	if sid <= 0 or _pursuit_anchor.has(sid):
		return
	_pursuit_anchor[sid] = at

## Снять якорь: новый приказ, отход, конец погони
func squad_pursuit_release(sid: int) -> void:
	if sid > 0:
		_pursuit_anchor.erase(sid)
		_ranged_engaged.erase(sid)

# ─────────────────────────────────────────────────────────────────────────────
# ОТРЯД СТРЕЛКОВ ВСТАЁТ ЦЕЛИКОМ, КАК ТОЛЬКО ДОСТРЕЛИЛ ПЕРВЫЙ
#
# ЗАКАЗ ДОСЛОВНО: «как только первая модель выходит на дистанцию атаки — весь
# отряд останавливается и начинает вести огонь».
#
# ПОЧЕМУ ЭТО ОТРЯДНАЯ ВЕЛИЧИНА, А НЕ ЛИЧНАЯ. Признак «я уже дострелил»
# (Unit._engaged_once) у каждого свой, и это верно для него самого: передний
# стрелок встаёт, задний в трёх метрах позади — ещё нет, и продолжает идти.
# На экране отряд втягивается в противника ниткой по одному, теряя залп и
# подставляя головных. Ответ на вопрос «дострелили ли МЫ» — один на отряд, и
# живёт он здесь, рядом с якорем погони: у них общий жизненный цикл (оба
# снимаются новым приказом и обоими правит первый дотянувшийся).
#
# ХРАНИТСЯ ОТДЕЛЬНО ОТ ЯКОРЯ, А НЕ ЕГО НАЛИЧИЕМ: якорь ставится и рукопашной
# пехоте, а «встать и стрелять» — правило ТОЛЬКО дальнобойных. Одно поле на
# два смысла разошлось бы на первой же правке
var _ranged_engaged: Dictionary = {}

## Первый стрелок отряда вышел на дистанцию. Идемпотентно
func squad_ranged_engaged_set(sid: int) -> void:
	if sid > 0:
		_ranged_engaged[sid] = true

## Дострелил ли отряд (для всех его бойцов)
func squad_ranged_engaged(sid: int) -> bool:
	return sid > 0 and bool(_ranged_engaged.get(sid, false))

## Новый приказ — отметка снимается: отряду снова можно подходить
func squad_ranged_release(sid: int) -> void:
	if sid > 0:
		_ranged_engaged.erase(sid)

## ── ПО КАКОЙ ТОЧКЕ ВЫБИРАТЬ ЗНАМЕНОСЦА ────────────────────────────────────
## ПО МЕСТУ В РАЗМЕТКЕ, а не по тому, где боец стоит сию секунду. Разница
## решающая ровно в тот момент, ради которого возврат и заведён: смыкание рядов
## только что РАЗДАЛО приказы (command_move пишет слот в post_pos), но никто
## ещё не сделал ни шагу — бойцы стоят там, где их разбросала свалка. Выбор по
## текущим точкам дал бы знаменосца из середины кучи, и знамя честно поехало бы
## вместе с ним куда-то в тыл.
##
## Поста нет (боец только что из барака, приказа не было) — остаётся его
## нынешняя точка: другого ответа про «где он будет стоять» просто нет
func _bearer_anchor(u: Unit) -> Vector3:
	if u._post_valid:
		return u.post_pos
	return u.global_position

## ── ЗНАМЯ ПАДАЕТ НА ЗЕМЛЮ ──────────────────────────────────────────────────
## Отряд выбит целиком. Заказ владельца: упавшее копьё со знаменем запекается в
## ТОТ ЖЕ MultiMesh, что и тела, и живёт по их правилам — пятнадцать минут
## целым, потом полминуты разложения, и ни одного лишнего вызова отрисовки.
##
## Именно поэтому знамя с самого начала нарисовано ТЕКСТУРОЙ, а не геометрией
## (см. BannerArt): слой тел кладёт квад с лентой, и знамя ложится туда той же
## строчкой, что и павший копейщик. Ни своего слоя, ни своего срока, ни своего
## узла у него нет.
##
## Не ветеран — падать нечему, и это не особый случай: у отряда без звания
## знамени не было вовсе
func _drop_squad_banner(sid: int) -> void:
	if not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	var lvl: int = int(sq.get("level", 0))
	if lvl <= 0 or main == null or not is_instance_valid(main):
		return
	var at: Vector3 = sq.get("last_pos", Vector3.ZERO)
	if at == Vector3.ZERO:
		return
	# ── ЧИТАЕМ СЕЙЧАС, КЛАДЁМ ПОТОМ ────────────────────────────────────────
	# Сюда приходят из Unit._exit_tree — то есть в тот самый момент, когда
	# движок ПЕРЕСТРАИВАЕТ ДЕРЕВО. add_child в этот момент отбивается («Parent
	# node is busy setting up children»), а слою тел он нужен: первое тело
	# каждой ленты заводит свой MultiMeshInstance3D. Обычные трупы этой грабли
	# не знают, потому что ложатся из take_damage, посреди физического тика.
	#
	# Поэтому уровень и точку снимаем ЗДЕСЬ (через кадр записи о них уже не
	# будет — отряд стирается следующей же строкой), а саму укладку откладываем
	if lvl > 0:
		call_deferred("_lay_fallen_banner", lvl, at, sid, squad_elite(sid),
			int((squads[sid] as Dictionary).get("faction", 0)) == Constants.FACTION_GOBLIN if squads.has(sid) else false,
			squad_elite_level(sid),
			squad_legend_marks(sid) if squads.has(sid) else 0,
			_BannerArt.side_of(int((squads[sid] as Dictionary).get("faction", 0))) if squads.has(sid) else 0)

## Положить упавшее знамя. Отложенный хвост _drop_squad_banner — см. разбор там.
## elite — штандарт индивидуального звания: та же картинка и тот же масштаб,
## что висели над знаменосцем (SquadBanner.ELITE_SCALE)
func _lay_fallen_banner(lvl: int, at: Vector3, seed_id: int, elite: bool = false,
		goblin: bool = false, elite_lvl: int = 1, flags: int = 0, side: int = 0) -> void:
	if main == null or not is_instance_valid(main):
		return
	# Картинка и масштаб — тем же решением, что у живого знамени
	# (SquadBanner.spec): упавшее не может разъехаться с тем, что висело
	var sp: Array = _SquadBanner.spec(lvl, elite, goblin, elite_lvl, flags, false, false, side)
	var tex: Texture2D = sp[0]
	if tex == null:
		return
	var px: float = _SquadBanner.PIXEL_SIZE * float(sp[1])
	corpses.spawn_prop(tex, 1, px, at, seed_id,
		main.world_root(), get_terrain_height(at.x, at.z))
	banners_dropped += 1

## Стендам: сколько знамён легло на землю (отряд выбит целиком). ТЗ 25.09.2026,
## п. 3: у ЖИВОГО отряда знамя не падает никогда — только переходит к соседу
var banners_dropped: int = 0

## Живые бойцы отряда (пустой массив — отряда нет). Заодно чистит битые ссылки.
# ═════════════════════════════════════════════════════════════════════════════
# УКАЗАТЕЛИ ОТДАННОГО ПРИКАЗА
# ═════════════════════════════════════════════════════════════════════════════
## Запомнить, что отряду только что приказали. Зовёт SelectionManager из
## обработчика ПКМ — там же, где приказ реально раздаётся бойцам
func squad_note_order(sid: int, kind: int, pos: Vector3, target: Node = null) -> void:
	if sid <= 0:
		return
	squad_orders[sid] = {"kind": kind, "pos": pos, "target": target}

func squad_clear_order(sid: int) -> void:
	squad_orders.erase(sid)

## Насколько близко к точке приказа отряд считается ДОШЕДШИМ. Метка снимается
## по этому радиусу, а не по «все до единого встали»: в строю всегда найдётся
## отстающий, и метка залипала бы навсегда — ровно та жалоба, с которой всё
## началось
const ORDER_MARK_ARRIVE := 3.0

## Пересобрать указатели под ТЕКУЩЕЕ выделение. Каждый кадр, но дёшево:
## выделенных отрядов единицы, а работа на отряд — один медианный центр.
##
## Здесь же приказ и УМИРАЕТ: дошли до точки — метка снята; цель приказа
## погибла — снята тоже. Ничего не надо гасить руками из мест вызова
## СПИСКИ МЕТОК ПЕРЕСОБИРАЮТСЯ РАЗ В ORDER_MARK_EVERY КАДРОВ (аудит 19.09.2026):
## на каждый выделенный отряд здесь состав (новый массив) и МЕДИАНА центра
## (две сортировки) — при 32 выделенных отрядах 1.7-2.0 мс КАЖДЫЙ кадр
## (qa_bigstand/Owner, ветка draw_orders). Пульс метки идёт каждый кадр по
## прошлому списку; исполненный приказ гаснет с опозданием ≤ 0.1 с
const ORDER_MARK_EVERY := 6
var _order_dests: Array = []
var _order_mark_frame: int = 0

func _refresh_order_marks(delta: float) -> void:
	_order_phase += delta
	_order_mark_frame += 1
	# БОЛЬШОЕ ВЫДЕЛЕНИЕ — РЕЖЕ (ТЗ 20.11.2026, ручка order_marks_adaptive): при
	# выделенной армии (1700 бойцов, 49 отрядов) пересборка стоила 1.29 мс
	# на кадр в среднем, то есть ~7.7 мс в каждом шестом кадре (qa_frame_split/Party).
	# Период растёт с числом выделенных: +1 кадр на 60 бойцов, потолок 30
	var every: int = ORDER_MARK_EVERY
	if _Opt.order_marks_adaptive and main != null:
		var sm0 = main.get("selection_manager")
		if sm0 != null:
			every = mini(ORDER_MARK_EVERY + int((sm0.selected_units as Array).size() / 60), 30)
	if _order_mark_frame % every != 0:
		if not _order_dests.is_empty() and main != null:
			sel_decals.set_move_marks(_order_dests, main.world_root(), _order_phase)
		return
	var sm = null
	if main != null:
		sm = main.get("selection_manager")
	if sm == null:
		_order_dests = []
		sel_decals.set_move_marks([], null, 0.0)
		sel_decals.set_order_targets([], null)
		return
	var world = main.world_root()
	# Какие отряды сейчас выделены. Множеством, а не списком: один отряд
	# встречается в выделении столько раз, сколько в нём бойцов
	var sids: Dictionary = {}
	for u in sm.selected_units:
		if u == null or not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.squad_id <= 0:
			# Выделено укрепление с гарнизоном на крыше — метки его стрелков
			# (приказ огня гарнизону, ТЗ 19.09.2026)
			if u is Castle and (u as Castle).has_roof_garrison():
				var rf = (u as Castle).get("_roof")
				if rf != null:
					for rec in (u as Castle).garrison:
						var rsid: int = int((rec as Dictionary).get("sid", 0))
						if rsid > 0 and (u as Castle).squad_on_roof(rsid):
							sids[rsid] = true
			continue
		sids[uu.squad_id] = true

	var dests: Array = []
	var foes: Array = []
	var done: Array = []
	for sid in sids:
		var ord: Dictionary = squad_orders.get(sid, {})
		if ord.is_empty():
			continue
		if int(ord.get("kind", ORDER_MOVE)) == ORDER_ATTACK:
			var tgt = ord.get("target")
			# Цель истреблена (или снесена) — приказ исполнен, показывать нечего
			if tgt == null or not is_instance_valid(tgt) 					or (tgt is Unit and (tgt as Unit).is_dead()) 					or (tgt is Building and (tgt as Building).is_dead()):
				done.append(sid)
				continue
			# Кольцами обводится ВЕСЬ отряд цели, а не один боец: приказ отдан
			# по отряду, и подсветка обязана отвечать тем же
			if tgt is Unit and (tgt as Unit).squad_id > 0:
				for m in squad_members((tgt as Unit).squad_id):
					if is_instance_valid(m) and not (m as Unit).is_dead():
						foes.append(m)
			elif tgt is Unit or tgt is Building:
				# ЗДАНИЕ ИДЁТ СЮДА ЖЕ, а не отдельным слоем: приказ «снести вон
				# ту постройку» держится и показывается ровно так же, как приказ
				# по чужому отряду, — кольцо на цели до её гибели. Слой сам
				# растянет кольцо по основанию (SelectionDecalRenderer)
				foes.append(tgt)
			continue
		var goal: Vector3 = ord.get("pos", Vector3.ZERO)
		var alive_men := squad_members(sid)
		# Отряда не осталось — приказу некому исполняться, метку снимаем.
		# Без этого _centroid_of пустого списка отвечает НУЛЁМ, от него до цели
		# заведомо далеко, и кольцо висело бы вечно
		if alive_men.is_empty():
			done.append(sid)
			continue
		var c: Vector3 = _centroid_of(alive_men)
		if Vector2(c.x - goal.x, c.z - goal.z).length() <= ORDER_MARK_ARRIVE:
			done.append(sid)
			continue
		dests.append(Vector3(goal.x, get_terrain_height(goal.x, goal.z), goal.z))
	for sid in done:
		squad_orders.erase(sid)
	_order_dests = dests
	sel_decals.set_move_marks(dests, world, _order_phase)
	sel_decals.set_order_targets(foes, world)

var _order_phase: float = 0.0

## Порядковый номер бойца в составе отряда (−1 — не в отряде). Читается по
## событию (выстрел), не покадрово: линейный поиск по составу допустим
func squad_member_ordinal(sid: int, u: Node) -> int:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return -1
	var members: Array = (sq as Dictionary)["members"]
	return members.find(u)

## Размер состава (с ещё не выбывшими мёртвыми — как и ordinal выше)
func squad_member_count(sid: int) -> int:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return 0
	return ((sq as Dictionary)["members"] as Array).size()

func squad_members(squad_id: int) -> Array:
	if not squads.has(squad_id):
		return []
	var members: Array = squads[squad_id]["members"]
	var alive: Array = []
	# ── ОТЧЕГО ОТРЯД ОПУСТЕЛ: ПОГИБ ИЛИ РАЗОБРАН ───────────────────────────
	# Это ГЛАВНЫЙ путь расформирования выбитого отряда: последнего убили, и
	# первый же запрос состава это заметил. Но тем же путём отряд пустеет,
	# когда его бойцов просто освободили живыми (стенды, смена сцены), — а
	# знамя на землю ронять полагается только за ПОГИБШИХ, иначе за ордой
	# тянется след из знамён её же живых отрядов
	var had_dead := false
	var last_dead: Variant = null
	for m in members:
		if not is_instance_valid(m):
			continue
		if m.is_dead():
			had_dead = true
			last_dead = m
		else:
			alive.append(m)
	if alive.size() != members.size():
		squads[squad_id]["members"] = alive
	if alive.is_empty():
		# ── ЕЩЁ НЕ РОДИВШИЙСЯ ОТРЯД НЕ РАСПУСКАЕТСЯ (аудит 27.10.2026) ──────
		# Бараки заводят запись в момент готовности заказа, а бойцов ставят
		# на карту следующим кадром (_pending_spawns, ROW_RELEASE_SEC). Такт
		# ИИ между ними (_auto_veteran → squads_of_faction → сюда) распускал
		# пустую запись, add_to_squad по снятому номеру молча выходил, и ВСЯ
		# партия выходила с squad_id 0: без знамени, разметки и сплочённости,
		# _regroup собирал их поштучно (зонд qa_tz1027d/Loose: 24 лучника
		# шеренгой у отряда 7; Diag: группы ИИ сплошь из «без отряда»).
		# Отряд, в котором никого ещё не было, — пуст по построению, а не по
		# потерям: его уберёт первый же опустевший состав или сама постройка
		# (Building._die по незавершённым заявкам)
		if _Opt.squad_keep_unborn and not had_dead \
				and int(squads[squad_id].get("full", 0)) == 0:
			return alive
		# Выбитый отряд заметил геттер раньше, чем _exit_tree последнего павшего
		# (тот снимается из состава лишь в конце кадра): событие «отряд выбит» —
		# клич победителя, хор орды — обязано прозвучать и на этом пути, иначе
		# remove_from_squad выйдет на «отряда нет» молча (qa_audio_update C3)
		if _Opt.squad_wiped_by_getter and had_dead and last_dead != null and last_dead is Unit:
			_on_squad_wiped(squad_id, squads[squad_id], last_dead as Unit, _node_pos_safe(last_dead))
		_disband_squad(squad_id, had_dead)
	return alive

## Весь отряд, в котором состоит боец. Одиночка без отряда — сам себе отряд:
## так вызывающему не нужно разбирать особый случай
func squad_of(unit: Node) -> Array:
	if unit == null or not is_instance_valid(unit):
		return []
	var sid: int = unit.squad_id
	if sid <= 0:
		return [unit]
	var members := squad_members(sid)
	return members if not members.is_empty() else [unit]

# ─────────────────────────────────────────────────────────────────────────────
# РАЗМЕТКА СТРОЯ КАК СВОЙСТВО ОТРЯДА (см. scripts/units/SquadFormation.gd)
#
# Приказ на построение раздаёт бойцам точки и раньше на этом заканчивался.
# Теперь список точек, курс фронта и режим шага остаются У ОТРЯДА — благодаря
# этому при потерях можно сомкнуть ряды: выживших пересаживают на ПЕРВЫЕ места
# разметки, и задняя шеренга сама переходит вперёд на места павших.
# ─────────────────────────────────────────────────────────────────────────────
const _SqFormation := preload("res://scripts/units/SquadFormation.gd")

## Запомнить разметку строя за отрядом. Зовут SelectionManager и EnemyAI сразу
## после выдачи приказа на построение
func squad_set_formation(sid: int, slots: Array, course: Vector3, slow: bool) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	# ── ТА ЖЕ РАЗМЕТКА НЕ СБРАСЫВАЕТ ОСТЫВАНИЕ СМЫКАНИЯ (ТЗ 04.11.2026) ─────
	# Зонд qa_order_spam: ИИ орды переиздаёт разметку отряду раз в несколько
	# секунд почти на том же месте, а сброс «reshuffled» снимал остывание
	# (и нарастающее, reform_backoff) — отряд гоблинов смыкался каждые 2-3 с
	# (1818 приказов смыкания за три минуты). Центр новой разметки ближе
	# REFORM_SAME_SLOTS_M к прежнему — метка смыкания остаётся
	var keep_rs: bool = false
	var old_sl: Array = sq.get("slots", [])
	if not old_sl.is_empty() and not slots.is_empty():
		keep_rs = _slots_centre(old_sl).distance_to(_slots_centre(slots)) < REFORM_SAME_SLOTS_M
	sq["slots"]      = slots.duplicate()
	sq.erase("wall_k")
	# Новая разметка отряда в «Защите» — новая исходная позиция (ТЗ 03.11.2026)
	if sq.has("hold_home"):
		sq.erase("hold_home")
	if _Opt.hold_monolith and squad_holds_ground(sid):
		sq["hold_home"] = slots.duplicate()
	# Новая разметка — новая линия: накопленная вмятина от конницы обнуляется,
	# иначе потолок DENT_MAX_TOTAL остался бы выбранным на всю партию
	sq["dent"]       = 0.0
	sq["course"]     = course
	sq["slow"]       = slow
	# Сколько бойцов было на момент приказа: по убыли считается доля потерь
	sq["at_order"]   = squad_members(sid).size()
	if not keep_rs:
		sq["reshuffled"] = 0
	if _Opt.cmd_meter:
		var stk: Array = get_stack()
		_Opt.cr_trace(sid, "РАЗМЕТКА keep=%s src=%s %s<%s" % [keep_rs, _Opt.cmd_src,
			String((stk[1] as Dictionary).get("function", "?")) if stk.size() > 1 else "?",
			String((stk[2] as Dictionary).get("function", "?")) if stk.size() > 2 else "?"])
	# Новая разметка снимает «мёртвую остановку» (ТЗ 20.09.2026, п. 3):
	# игрок отдал приказ — отряду снова есть куда идти
	sq.erase("reform_settled")
	sq["reform_fails"] = 0
	# Новый приказ — новый марш: счётчик дошедших обнуляется, прибавка снимается
	sq["arrived"]    = 0
	sq["catch_up"]   = false
	_push_catch_up(sid, false)
	# Новый приказ — новая зона прибытия (см. squad_note_zone)
	if bool(sq.get("arrived_zone", false)):
		sq["arrived_zone"] = false
		for m in sq["members"]:
			if m != null and is_instance_valid(m):
				(m as Unit)._squad_arrived = false

## ── ПОДТЯГИВАНИЕ ХВОСТА ─────────────────────────────────────────────────────
## Отряд идёт единым квадратом, но приходит он всегда «рассыпухой»: передние
## шеренги встают на места, а задние ещё тянутся — тем сильнее, чем длиннее был
## марш и чем больше их растащило на обходе деревьев. Квадрат запечатывается
## заметно позже, чем отряд формально дошёл.
##
## Правило: как только доля дошедших переваливает CATCH_UP_TRIGGER, ОСТАВШИЕСЯ
## получают прибавку к скорости и быстро закрывают строй. Прибавка снимается
## сама вместе с приказом (squad_set_formation) — отдельного таймера не нужно.
##
## Порог по ДОЛЕ, а не по числу: у отряда в 4 человека и у отряда в 50 «первые
## ряды встали» наступает в разные моменты
const CATCH_UP_TRIGGER := 0.35

## Боец доложил, что встал на своё место
func squad_note_arrival(sid: int) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	if bool(sq.get("catch_up", false)):
		return
	var n: int = int(sq.get("arrived", 0)) + 1
	sq["arrived"] = n
	var total: int = maxi(squad_members(sid).size(), 1)
	if float(n) / float(total) >= CATCH_UP_TRIGGER:
		squad_set_catch_up(sid, true)

## ── ВАЛИДАТОР ПРИБЫТИЯ ОТРЯДА (ТЗ 28.10.2026, вечер; см. Unit.SQUAD_ARRIVE_TOL)
## Боец докладывает о входе в зону своей ячейки один раз на приказ. Доля
## живых в зоне (считается по факту, без счётчика — счётчик пережил бы
## приказ, выданный в обход squad_set_formation) достигла ARRIVE_ZONE_SHARE —
## отряд прибыл: флаг бойцам, один проход settle_in_zone по всем. Дальше до
## нового приказа отряд не опрашивается вовсе
const ARRIVE_ZONE_SHARE := 0.5
static var squad_arrive_validations: int = 0
static var squad_arrive_settled: int = 0
static var squad_arrive_by_sid: Dictionary = {}     # стендам: sid → проходов

func squad_note_zone(sid: int) -> void:
	if not _Opt.squad_arrive_validate or sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	if bool(sq.get("arrived_zone", false)):
		return
	var members: Array = sq["members"]
	var total := 0
	var in_zone := 0
	var tol2: float = Unit.SQUAD_ARRIVE_TOL * Unit.SQUAD_ARRIVE_TOL
	for m in members:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		total += 1
		if u._zone_told:
			in_zone += 1
			continue
		# Стоящий (дошёл до порога или встал) — тоже в зоне, если у ячейки
		if u.state != Unit.State.MOVING:
			var p: Vector3 = u.position if u._local_xform else u.global_position
			var dx: float = u.post_pos.x - p.x
			var dz: float = u.post_pos.z - p.z
			if dx * dx + dz * dz < tol2:
				in_zone += 1
	if total <= 0 or float(in_zone) < float(total) * ARRIVE_ZONE_SHARE:
		return
	_squad_arrive_validate(sid, sq)

func _squad_arrive_validate(sid: int, sq: Dictionary) -> void:
	sq["arrived_zone"] = true
	squad_arrive_validations += 1
	squad_arrive_by_sid[sid] = int(squad_arrive_by_sid.get(sid, 0)) + 1
	for m in sq["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		u._squad_arrived = true
		if u.settle_in_zone():
			squad_arrive_settled += 1
	if _Opt.warrior_wall_tight and String(sq.get("type", "")) == "warrior":
		var lead: Unit = null
		for m2 in sq["members"]:
			if m2 != null and is_instance_valid(m2) and not (m2 as Unit).is_dead():
				lead = m2
				break
		if lead != null and lead.stance == "defense":
			squad_shield_wall(sid, true, true)

## ── ПРИБАВКА РАЗДАЁТСЯ, А НЕ ОПРАШИВАЕТСЯ ───────────────────────────────────
## Признак общий на весь отряд и переключается ровно дважды за марш (взводится
## здесь, снимается новым приказом), а спрашивал его КАЖДЫЙ идущий боец в
## КАЖДОМ кадре — межобъектный вызов со словарным поиском на ровном месте.
## Теперь отряд сам раскладывает флаг по бойцам в момент переключения, и
## Unit._effective_speed читает своё поле
## ЕДИНСТВЕННАЯ ТОЧКА ПЕРЕКЛЮЧЕНИЯ. Запись прямо в squads[sid]["catch_up"] в
## обход этой функции до бойцов больше НЕ доходит
func squad_set_catch_up(sid: int, value: bool) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	(squads[sid] as Dictionary)["catch_up"] = value
	_push_catch_up(sid, value)

func _push_catch_up(sid: int, value: bool) -> void:
	for m in squad_members(sid):
		var u := m as Unit
		if u != null:
			u._catch_up = value
			u._march_release()   # прибавка хвосту — скорость пересчитает GDScript

## Пора ли отстающим прибавить шагу
func squad_catching_up(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	return bool((squads[sid] as Dictionary).get("catch_up", false))

## Курс строя отряда: единый для всех «куда у нас перёд».
## Vector3.ZERO — разметки нет, и каждый боец определяет фронт сам
func squad_course(sid: int) -> Vector3:
	if sid <= 0 or not squads.has(sid):
		return Vector3.ZERO
	var sq: Dictionary = squads[sid]
	# `get("slots", [])` создавало НОВЫЙ пустой массив на каждый вызов —
	# умолчание вычисляется безусловно, до поиска ключа. А курс спрашивает
	# _phalanx_dir, то есть каждый копейщик обороны на каждом ходу строя
	var sl: Variant = sq.get("slots")
	if sl == null or (sl as Array).is_empty():
		return Vector3.ZERO
	return sq.get("course", Vector3.ZERO)

## Обновить курс отряда (взгляд стоящего строя), не трогая разметку
func squad_set_course(sid: int, dir: Vector3) -> void:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return
	dir.y = 0.0
	if dir.length_squared() < 1e-6:
		return
	(sq as Dictionary)["course"] = dir.normalized()

## Есть ли у отряда действующая разметка строя
func squad_has_formation(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var sl: Variant = (squads[sid] as Dictionary).get("slots")
	return sl != null and not (sl as Array).is_empty()

## ── ВМЯТИНА В СТРОЮ ОТ УДАРА ТЯЖЁЛОЙ КОННИЦЫ ────────────────────────────────
## Заказ владельца: кабан, влетевший в шеренгу, обязан ЗРИМО прогнуть её, а не
## просто отпихнуть пару моделей.
##
## Почему одного толчка мало. Отброшенный боец держится за своё МЕСТО В
## РАЗМЕТКЕ (`slots`): первое же смыкание рядов вернёт его туда, и от удара не
## останется следа. Гнуть надо саму разметку — тогда строй перестраивается уже
## прогнутым, и вмятина живёт, пока отряд не получит новый приказ.
##
## ЧТО ИМЕННО ДЕЛАЕМ. Места в радиусе DENT_RADIUS от точки удара уезжают НАЗАД
## по направлению удара, с затуханием от центра к краю: получается вмятина, а
## не сдвиг всей линии. Урона это не касается вовсе — двигаются только точки.
##
## ПОЧЕМУ ЕСТЬ ПОТОЛОК. Без него отряд, в который долго бьёт конница, уезжал бы
## разметкой через всю карту, и «сомкнуть ряды» отправляло бы выживших в поле
## за краем боя. Суммарная вмятина одного места ограничена DENT_MAX_TOTAL.
##
## ПОЧЕМУ НЕ ЗОВЁМ ЗДЕСЬ ЖЕ squad_close_ranks. Смыкание шлёт command_move
## КАЖДОМУ бойцу, а он снимает цель атаки: в разгар рубки это остановило бы бой
## (ровно от этого и заведено правило squad_in_combat). Вмятина ждёт своего
## часа — её подхватит первое же штатное смыкание, когда драка закончится
const DENT_RADIUS := 3.0
const DENT_MAX_TOTAL := 4.0

func squad_dent(sid: int, at: Vector3, dirn: Vector3, depth: float) -> void:
	if sid <= 0 or depth <= 0.0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	var slots: Array = sq.get("slots", [])
	if slots.is_empty():
		return
	var d := Vector3(dirn.x, 0.0, dirn.z)
	if d.length_squared() < 1e-6:
		return
	d = d.normalized()
	# Сколько эта разметка уже прогнута. Считается отрядом, а не местом:
	# иначе пришлось бы держать по числу на каждый слот
	var used: float = float(sq.get("dent", 0.0))
	if used >= DENT_MAX_TOTAL:
		return
	var step: float = minf(depth, DENT_MAX_TOTAL - used)
	var r2: float = DENT_RADIUS * DENT_RADIUS
	var touched := false
	for i in range(slots.size()):
		var p: Vector3 = slots[i]
		var dx: float = p.x - at.x
		var dz: float = p.z - at.z
		var q: float = dx * dx + dz * dz
		if q > r2:
			continue
		# Затухание от центра удара к краю: в точке удара — полный шаг, на
		# границе радиуса — ноль. Без него вмятина была бы плоской ступенькой
		var k: float = 1.0 - sqrt(q) / DENT_RADIUS
		slots[i] = p + d * (step * k)
		touched = true
	if touched:
		sq["dent"] = used + step

## Насколько разметка отряда уже прогнута ударами конницы (стенды)
func squad_dent_depth(sid: int) -> float:
	if sid <= 0 or not squads.has(sid):
		return 0.0
	return float((squads[sid] as Dictionary).get("dent", 0.0))

## Снять разметку: отряд получил приказ, не связанный со строем (атака, гарнизон)
func squad_clear_formation(sid: int) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	(squads[sid] as Dictionary)["slots"] = []
	(squads[sid] as Dictionary)["dent"] = 0.0

## ── ОТРЯД «В БОЮ» ────────────────────────────────────────────────────────────
## Раньше "сомкнуть ряды" звалось БЕЗУСЛОВНО каждым бойцом, у которого лично
## закончилась стычка — независимо от того, дерутся ли ЕЩЁ другие бойцы того
## же отряда. close_ranks() шлёт command_move() ВСЕМ живым членам отряда, а
## command_move() у бойца с живой целью эту цель снимает — то есть смыкание
## выдёргивало из боя ещё дерущихся соседей. Мгновение спустя авто-агро видело
## рядом живого врага и вело их обратно — та самая "пляска вперёд-назад".
## Здесь — единственная точка правды "идёт ли ещё бой у этого отряда":
## либо жива чья-то персональная цель прямо сейчас, либо был урон недавно
## (лучники бьют издали, в ближний бой ни с кем не вступая).
const RECENT_HIT_WINDOW_MS := 3000

## ── ОТВЕТ ЗАПОМИНАЕТСЯ НА ФИЗИЧЕСКИЙ КАДР, И ЭТО НЕ УДОБСТВО, А НЕОБХОДИМОСТЬ ─
##
## ЧТО БЫЛО. Вопрос задаётся ИЗ ПОКАДРОВОГО ПУТИ КАЖДОГО БОЙЦА: `_phalanx_dir`
## зовёт его на каждом ходу фаланги (то есть каждый тик у всякого копейщика
## обороны, у которого рядом враг), `_check_auto_aggro` — на каждом такте агро,
## `_update_live_rank` — четырежды в секунду. А ответ считался ПОЛНЫМ ОБХОДОМ
## СОСТАВА, да ещё через squad_members(), который на каждый вызов СТРОИТ НОВЫЙ
## массив живых. Отряд из шестидесяти человек, спрашивающий сам себя шестьдесят
## раз в секунду, — это три тысячи шестьсот посещений и шестьдесят массивов В
## СЕКУНДУ НА ОДИН ОТРЯД, то есть честная квадратичность по размеру отряда.
## Дёшево это выглядело только потому, что окно «нас недавно задели» (3 с)
## закрывает разгар свалки ранним выходом — а вот на сближении и в перестрелке,
## когда враг рядом, но по нам ещё не попали, платился полный обход.
##
## ПОЧЕМУ КАДР — ПРАВИЛЬНЫЙ СРОК. Величина и так грубая: она построена на окне
## в ТРИ СЕКУНДЫ. Ответ, устаревший на один физический шаг (16 мс), не может
## изменить ни одного решения, которое на нём стоит. Тот же приём и тот же срок,
## что у кэша групп (nodes_in_group_cached) и снимка зданий.
##
## СОСТАВ ЧИТАЕТСЯ НАПРЯМУЮ, А НЕ ЧЕРЕЗ squad_members(): тот НЕ ЧИТАТЕЛЬ —
## он переписывает список членов и РАСПУСКАЕТ опустевший отряд прямо в геттере
## (см. его шапку и разбор марш-обхода в CLAUDE.md). Здесь нужен ответ, а не
## побочные действия.
func squad_in_combat(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	# Номер кадра снят один раз за тик на всю армию (см. _physics_process).
	# Ноль означает «тика ещё не было» — стенд, поднявший отряды до первого
	# кадра, обязан получать честный ответ, а не общий кэш
	var f: int = Unit.phys_frame
	if not _Opt.squad_combat_cache:
		f = 0                        # ручка для A/B, см. perf_config, пункт 1б
	if f > 0 and int(sq.get("combat_f", -1)) == f:
		return bool(sq["combat_v"])
	var res: bool = false
	# ── ЧАСЫ БЕРУТСЯ У АРМИИ, А НЕ У ДВИЖКА ───────────────────────────────
	# Правило проекта: всё, что одинаково для всей армии, читается ОДИН РАЗ за
	# кадр (Unit.now_ms снимается в начале и физического, и отрисовочного тика).
	# На попадании в кэш эта строка и раньше не выполнялась — выход стоит выше,
	# — но на промахе она шла у КАЖДОГО отряда в кадре, а это вызов в движок
	# ради числа, которое уже снято.
	# Часы ТЕ ЖЕ САМЫЕ, что пишет squad_mark_hit (Unit.game_ms), поэтому
	# сравнение остаётся честным: now_ms отстаёт от настоящего времени не
	# больше чем на кадр, а окно здесь — три секунды.
	# Ноль означает «тика ещё не было»: стенд, спрашивающий бой до первого
	# кадра, обязан получить настоящее время (та же оговорка, что и в
	# squad_enemy_point)
	var nms: int = Unit.now_ms
	if nms == 0:
		nms = Unit.game_ms()
	var last_hit: int = int(sq.get("last_hit_ms", -RECENT_HIT_WINDOW_MS * 10))
	if nms - last_hit < RECENT_HIT_WINDOW_MS:
		res = true
	else:
		var roster: Array = sq["members"]
		var live := 0
		# ── ОТВЕТ ЯДРА (04.12.2026, ручка combat_core) ──────────────────────
		# Обход состава шёл у КАЖДОГО не дерущегося отряда раз в кадр (масса
		# сторон спрашивает все ~300 отрядов большой орды разом — пик 4-5 мс).
		# Признак цели строки пишется по событию (set_attack_target); строк
		# столько же, сколько членов, — иначе прежний обход
		var csc: int = army.squad_any_target(sid) if _Opt.combat_core else 0
		if csc != 0 and (csc & 0xFFF) == roster.size():
			live = (csc >> 12) & 0xFFF
			res = ((csc >> 24) & 1) != 0
		else:
			for m in roster:
				if not is_instance_valid(m):
					continue
				var u := m as Unit
				if u == null or u.is_dead():
					continue
				live += 1
				if u.attack_target != null:
					res = true
					break
		# ── ЖИВЫХ НЕ ОСТАЛОСЬ: ЗОВЁМ squad_members() РАДИ ЕГО ПОБОЧНОГО
		# ДЕЙСТВИЯ, А НЕ РАДИ ОТВЕТА ───────────────────────────────────────
		# Здесь и была цена перехода на прямое чтение состава, и она НЕ
		# теоретическая: главный путь роспуска ВЫБИТОГО отряда — именно
		# squad_members(), который замечает «все мертвы» и распускает отряд с
		# признаком wiped, а тот роняет знамя на землю (см. CLAUDE.md, «Знамя
		# роняет только гибель»). Убрав отсюда его вызов, я убрал и этот
		# триггер: стенд qa_bugpass O3 поймал ровно это — тело на поле
		# появилось, а упавшего знамени рядом с ним не стало.
		# Путь ХОЛОДНЫЙ: он проходится один раз за всю жизнь отряда, в тот
		# кадр, когда в нём не осталось никого живого
		if live == 0 and not roster.is_empty():
			squad_members(sid)
			if not squads.has(sid):
				return false
	if f > 0 and squads.has(sid):
		sq["combat_f"] = f
		sq["combat_v"] = res
	if res:
		sq["combat_ms"] = nms
	return res

## ── СВАЛКА РЯДОМ ЕЩЁ ИДЁТ — СТРОЙ НЕ СМЫКАЕМ (ТЗ 19.12.2026, ручка
## reform_foe_hold) ── Автосейв партии 18.12 (зонд qa_m19_probe/Zigzag): 140
## разворотов «туда-обратно» за 50 с, 47 бойцов с двумя и больше — задние ряды
## мечников и копейщиков. Между «волнами» целей отряд на миг числится «не в
## бою» (ни у кого нет цели, три секунды без попаданий): смыкание рассылало
## ВСЕМ command_move на места разметки (с 26.11 — на место приказа, до 30 м
## назад), а через секунду авто-агро и добор цели вели их обратно в свалку.
## Пока бой был только что (REFORM_FOE_HOLD_MS) и в REFORM_FOE_R от бойцов
## отряда стоит живой враг, автоматическое смыкание ждёт. Срок ограничен: враг
## рядом, а никто не дерётся (перемирие, за рекой) — через срок строй сомкнётся
## ОТЛОЖЕННОЕ СМЫКАНИЕ ПЕРЕПРОВЕРЯЕТ БОЙ В МИГ ИСПОЛНЕНИЯ. Боец, потерявший
## цель, заказывал смыкание через call_deferred; в том же кадре сосед брал
## новую цель на весь отряд (добор, мобилизация [A]) — а смыкание в конце кадра
## всё равно слало command_move всем и снимало только что выданную атаку
## (пары «атака → смыкание» зонда Zigzag). Сюда ведут все отложенные заказы
var reform_auto_skips: int = 0
func squad_close_ranks_auto(sid: int, force: bool = false) -> bool:
	if _Opt.reform_foe_hold and squads.has(sid):
		if squad_in_combat(sid) or squad_fight_near(sid):
			reform_auto_skips += 1
			return false
	return squad_close_ranks(sid, force)

const REFORM_FOE_HOLD_MS := 8000
## Враг ближе — смыкание ждёт вовсе (пока бой свежий)
const REFORM_FOE_R := 12.0
## Враг ближе — на место приказа не возвращаемся (строимся, где дрались)
const REFORM_CLEAR_R := 25.0
const REFORM_FOE_TTL_MS := 400
var reform_foe_holds: int = 0
var reform_post_denied: int = 0

## Расстояние от отряда до ближайшего врага (три пробы по составу, не дальше
## REFORM_CLEAR_R; INF — чисто). Ответ живёт REFORM_FOE_TTL_MS
func squad_foe_dist(sid: int) -> float:
	var sqv: Variant = squads.get(sid)
	if sqv == null or unit_grid == null:
		return INF
	var sq: Dictionary = sqv
	var now: int = Unit.game_ms()
	var tv: Variant = sq.get("foe_d_ms")
	if tv != null and now - int(tv) <= REFORM_FOE_TTL_MS:
		return float(sq["foe_d"])
	var best: float = INF
	var roster: Array = sq["members"]
	var n: int = roster.size()
	if n > 0:
		for k in [0, n / 2, n - 1]:
			var m = roster[k]
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned or u._soa < 0:
				continue
			var l2: float = unit_grid.nearest_enemy_offset(u, REFORM_CLEAR_R).length_squared()
			if l2 >= 1e-6:
				best = minf(best, sqrt(l2))
	sq["foe_d"] = best
	sq["foe_d_ms"] = now
	return best

func squad_fight_near(sid: int) -> bool:
	if not _Opt.reform_foe_hold:
		return false
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	var cm: Variant = (sqv as Dictionary).get("combat_ms")
	if cm == null or Unit.game_ms() - int(cm) > REFORM_FOE_HOLD_MS:
		return false
	if squad_foe_dist(sid) < REFORM_FOE_R:
		reform_foe_holds += 1
		return true
	return false

## ── СБРОСИТЬ ЗАПОМНЕННЫЙ ОТВЕТ «ОТРЯД В БОЮ» ───────────────────────────────
## Кэш держится один физический кадр (см. squad_in_combat), и этого достаточно
## для всего, что читает величину покадрово. Но есть два СОБЫТИЯ, которые
## переводят отряд в бой ВНУТРИ кадра, и после них ответ обязан стать честным
## немедленно: по отряду попали и боец взял цель. Иначе тот, кто спросит следом
## в том же кадре, получит «не в бою» — и это не теория: стенд qa_goblin E5
## («удар по спящей деревне будит орду досрочно») ловит ровно этот случай,
## потому что бьёт по орде и спрашивает вожака БЕЗ промежуточного кадра.
##
## Обратная сторона (кэш говорит «в бою», а бой уже кончился) безобидна:
## величина и так построена на окне в три секунды.
func squad_combat_invalidate(sid: int) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	(squads[sid] as Dictionary)["combat_f"] = -1

## Боец отряда получил урон (см. Unit.take_damage). Отмечает время и, один раз
## на окно, заводит отложенную повторную попытку смыкания — иначе отряд, по
## которому долбят издали без ближнего контакта, никогда САМ не заметит конец
## боя: никто из бойцов не проходит через "цель погибла", чтобы переиздать
## squad_close_ranks
## Отряд БИЛИ недавно (окно RECENT_HIT_WINDOW_MS). В отличие от
## squad_in_combat не считает «есть цель»: резерв и охрана держали тревогу,
## пока у бойцов висела цель в 60 м, которую никто не бил (qa_reserve_sleep)
func squad_hit_recently(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var nms: int = Unit.now_ms
	if nms == 0:
		nms = Unit.game_ms()
	return nms - int((squads[sid] as Dictionary).get("last_hit_ms", -RECENT_HIT_WINDOW_MS * 10)) < RECENT_HIT_WINDOW_MS

## ── ВЫТАЛКИВАНИЕ ИЗ НЕПРОХОДИМОГО (ТЗ 22.10.2026, скриншот 16:05) ──────────
## Красные заходили в карманы лесного массива и оставались там навсегда:
## вызволение (Unit._tick_stuck) смотрит только на идущего к цели, а боец,
## ВСТАВШИЙ в клетке леса-стены или скалы, не проверялся никем. Ядро отдаёт
## порцию TRAP_BUDGET живых строк за кадр (вся армия — за доли секунды), и
## каждого запертого выводит на ближайшую проходимую точку (nearest_passable)
## шагом выталкивания: точка — за кромкой массива, пост переносится туда же,
## чтобы строй не потянул его обратно. Отряд целиком выходит сам: проверка
## идёт по каждому бойцу, а вызволенный встаёт на краю поляны у своих
const TRAP_BUDGET := 256
var trap_pushes: int = 0       # стендам и телеметрии

func _sweep_trapped() -> void:
	var rows: PackedInt32Array = army.trapped_rows(TRAP_BUDGET)
	if rows.is_empty():
		return
	var cap: int = _row_units.size()
	for r in rows:
		if r >= cap:
			continue
		var raw = _row_units[r]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		# Рабочий рубит лес-стену стоя в её клетках — его лес не держит (FWorking)
		if u == null or u.is_dead() or u.garrisoned or u is Worker:
			continue
		var p: Vector3 = u.global_position
		# Полметра за кромку и разнос соседей — passable_exit (проверка тем же
		# предикатом, что поиск: полметра могли лечь в просвет лесной стены)
		var out: Vector2 = passable_exit(p.x, p.z, NP_WHO_TRAP, r)
		# Проходимого в радиусе поиска нет — не двигаем (промах уже в телеметрии)
		if not out.is_finite():
			continue
		if Vector2(out.x - p.x, out.y - p.z).length() < 0.05:
			continue
		u.global_position = Vector3(out.x, get_terrain_height(out.x, out.y), out.y)
		u.sync_row()
		trap_pushes += 1
		# Пост в непроходимом (стволы, просвет стены, фундамент, вода) —
		# переносим сюда же, иначе строй потянет назад в недостижимую точку
		if u._post_valid and not is_passable(u.post_pos.x, u.post_pos.z):
			u.post_pos = u.global_position
		# Стоял — встаёт здесь; шёл к непроходимой точке — тоже здесь
		if u.state == Unit.State.MOVING and not is_passable(u.move_target.x, u.move_target.z):
			u.command_move(u.global_position)

## ── ТЕСНОТА У БЕРЕГА НЕ ТОПИТ И НЕ ДЕРЖИТ В ВОДЕ (ТЗ 17.12.2026, ручка
## shore_no_push) ────────────────────────────────────────────────────────────
## Ядро в воду тела не двигает (BatchSeparation отклоняет шаг разведения в
## воду), но ТОПИТ прижатого к кромке своей толпой (drown_crowd, ТЗ 10.11 —
## заказ для брода): орда, собравшаяся на привал у озера, тонула по одному.
## 1) Unit.drown из прохода разведения ядра (in_sep_pass) не топит «спокойного»
##    (shore_calm): без цели, отряд не в бою и не под ударом, не у брода;
## 2) стоящий без дела боец, оказавшийся в воде (паводок, разлёт, старый
##    сейв), выводится на сушу — SHORE_BUDGET бойцов за физкадр по кругу;
## 3) места толпы орды, легшие в воду, берутся следующими сухими местами
##    спирали (GoblinAI._set_horde_formation), а не общей точкой кромки.
const SHORE_BUDGET := 32
const SHORE_JUMP_M := 4.0
const SHORE_FORD_PAD := 3.0
var in_sep_pass: bool = false
var shore_spared: int = 0      # стендам: не утоплено давлением толпы
var shore_rescued: int = 0     # стендам: выведено из воды
var _shore_cursor: int = 0

## Рядом брод (своя карта — клетка мели в SHORE_FORD_PAD; река — полоса брода)
func near_ford(x: float, z: float) -> bool:
	if main == null or not is_instance_valid(main):
		return false
	if _CMapG.on:
		var d: float = SHORE_FORD_PAD
		return _CMapG.ford_at(x, z) or _CMapG.ford_at(x + d, z) or _CMapG.ford_at(x - d, z) \
			or _CMapG.ford_at(x, z + d) or _CMapG.ford_at(x, z - d)
	return main.river_live() and main.in_ford(z) and in_riverbed(x, z)

## Боец, которого своя толпа прижала к воде, НЕ в деле: тонуть ему не за что
func shore_calm(u: Unit) -> bool:
	var t = u.attack_target
	if t != null and is_instance_valid(t):
		return false
	var sid: int = u.squad_id
	if sid > 0 and (squad_in_combat(sid) or squad_hit_recently(sid)):
		return false
	var p: Vector3 = u.global_position
	return not near_ford(p.x, p.z)

func _sweep_shore() -> void:
	var n: int = _live_units.size()
	if n == 0:
		return
	for _k in range(mini(SHORE_BUDGET, n)):
		if _shore_cursor >= n:
			_shore_cursor = 0
		var raw = _live_units[_shore_cursor]
		_shore_cursor += 1
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.state != Unit.State.IDLE or u.garrisoned or u.is_dead():
			continue
		# Спящая охрана орды не двигается (qa_horde2 B2: посты)
		if u.dormant:
			continue
		var p: Vector3 = u.position
		if not is_water(p.x, p.z):
			continue
		var out: Vector2 = passable_exit(p.x, p.z, NP_WHO_TRAP, _shore_cursor)
		if not out.is_finite():
			continue
		var d: float = Vector2(out.x - p.x, out.y - p.z).length()
		if d < 0.05:
			continue
		shore_rescued += 1
		var to := Vector3(out.x, get_terrain_height(out.x, out.y), out.y)
		if d <= SHORE_JUMP_M:
			u.global_position = to
			u.sync_row()
			if u._post_valid and not is_passable(u.post_pos.x, u.post_pos.z):
				u.post_pos = to
		else:
			u.command_move(to)

## Поводок отряда оборвал погоню бойца (Unit._chase_leash_check): отряд
## CHASE_COOLDOWN_MS не идёт в контратаку на обстрел
const CHASE_COOLDOWN_MS := 5000
func squad_chase_broken(sid: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw != null:
		(raw as Dictionary)["chase_cd_ms"] = Unit.game_ms() + CHASE_COOLDOWN_MS

## Снять спячку (F_DORMANT) со всего отряда — удар по спящему (Unit.take_damage).
## Отряд 0 — только сам боец
func wake_dormant_squad(sid: int, who: Unit = null) -> void:
	if sid <= 0 or not squads.has(sid):
		if who != null and who.dormant:
			who.set_dormant(false)
		return
	for m in ((squads[sid] as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and u.dormant and not u.is_dead():
			u.set_dormant(false)
	dormant_hit_wakes += 1

var dormant_hit_wakes: int = 0     # стендам и телеметрии

func squad_mark_hit(sid: int, attacker: Node3D = null) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	if _Opt.cmd_meter and Unit.game_ms() - int(sq.get("last_hit_ms", -100000)) > RECENT_HIT_WINDOW_MS:
		_Opt.cr_trace(sid, "БОЙ начался")
	sq["last_hit_ms"] = Unit.game_ms()
	# КТО УДАРИЛ (ТЗ 10.10.2026, блок 2): по нему разворачивается вся группа
	# Attack-Move, даже если он бьёт издали или во фланг, вне скана отряда
	if attacker != null:
		sq["last_hit_by"] = attacker
	# ОТВЕТ «В БОЮ» СТАЛ ДРУГИМ ПРЯМО СЕЙЧАС — запомненный за этот кадр
	# больше не годится (см. squad_combat_invalidate)
	sq["combat_f"] = -1
	# Обстрел точит мораль по крохе. Отдельного вызова под это не заводим:
	# «по нам попали» уже отмечается здесь, и второе такое место разъехалось бы
	# с этим при первой же правке
	squad_add_morale(sid, -_UCfg.MORALE_LOSS_PER_HIT)
	if bool(sq.get("reform_check_pending", false)):
		return
	sq["reform_check_pending"] = true
	_arm_reform_check(sid)

func _arm_reform_check(sid: int) -> void:
	get_tree().create_timer(float(RECENT_HIT_WINDOW_MS) / 1000.0 + 0.1).timeout.connect(
		_reform_check.bind(sid))

## ПРОВЕРКА ОТЛОЖЕНА, А НЕ ПОТЕРЯНА. Раньше срабатывание таймера внутри ещё
## незакрытого окна обстрела съедало ЕДИНСТВЕННУЮ попытку: squad_mark_hit при
## уже взведённой проверке только обновляет отметку времени и таймер заново НЕ
## ставит. Отряд, у которого бой кончился сразу после такого холостого
## срабатывания, навсегда оставался в разорванном строю — редко, но
## воспроизводимо (qa_combat_lock, проверка 3). Теперь проверка переносится на
## следующее окно, пока отряд действительно не выйдет из боя
func _reform_check(sid: int) -> void:
	if not squads.has(sid):
		return
	if squad_in_combat(sid) or squad_fight_near(sid):
		_arm_reform_check(sid)
		return
	(squads[sid] as Dictionary)["reform_check_pending"] = false
	# ── ОТРЯД, ВЕРНУВШИЙСЯ К МАРШУ ATTACK-MOVE, НА МЕСТЕ НЕ СМЫКАЕТСЯ ────────
	# (ТЗ 25.09.2026, найдено qa_attack_move B3). Проверка взведена последним
	# ударом боя и срабатывала, когда командир уже вернул отряд к маршу:
	# close_ranks центрирует разметку по ТЕКУЩЕМУ центру и шлёт каждому
	# command_move — отряд вставал в 37 м от точки, а режим висел вечно.
	# Сомкнёт его сам командир — по прибытии (SquadCommander, шаг 4)
	if _am_marching(sid):
		return
	# В [A] после стычки строй не смыкается вовсе, даже пока командир ещё
	# числит отряд в бою (ТЗ 29.10.2026, п. 4): смыкание шло ПОД марш,
	# раньше resume_march, и задние ряды пятились к перецентрованной разметке.
	# Строй собирает командир — маршем и по прибытии
	if _am_active(sid):
		return
	squad_close_ranks(sid, true)

## ── ВЫХОД К ТОЧКЕ СБОРА — РЕЖИМОМ [A] (ТЗ 27.11.2026, п. 3, ручка
## rally_attack_move) ── Отряд уже получил марш к флажку (поштучно, бегом); здесь
## он ставится под командира Attack-Move без нового марша: встреченного по пути
## бьёт, после стычки идёт дальше, по прибытии режим снимается сам. Точка — середина
## его постов у флажка. Только у игрока: у красного и орды свои штабы
var rally_am_issued: int = 0
func rally_attack_move(sid: int, fac: int) -> void:
	if not _Opt.rally_attack_move or fac != Constants.FACTION_PLAYER:
		return
	if main == null or not is_instance_valid(main):
		return
	var sm = main.get("selection_manager")
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return
	var sc = sm.squad_commander()
	if sc == null or not sc.has_method("rally_attack_move"):
		return
	if bool(sc.rally_attack_move(sid)):
		rally_am_issued += 1

func _am_active(sid: int) -> bool:
	if main == null or not is_instance_valid(main):
		return false
	var sm = main.get("selection_manager")
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return false
	var sc = sm.squad_commander()
	return sc != null and bool(sc.is_attack_moving(sid))

func _am_threat_ok(sid: int, threat: Node3D) -> bool:
	if main == null or not is_instance_valid(main):
		return true
	var sm = main.get("selection_manager")
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return true
	var sc = sm.squad_commander()
	return sc == null or bool(sc.threat_in_cone(sid, threat))

## Идёт ли отряд маршем Attack-Move (не в стычке) — смыкать его рано
func _am_marching(sid: int) -> bool:
	if main == null or not is_instance_valid(main):
		return false
	var sm = main.get("selection_manager")
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return false
	var sc = sm.squad_commander()
	if sc == null or not sc.is_attack_moving(sid):
		return false
	return not bool(sc.is_fighting(sid))

## Переносит разметку строя (список абсолютных точек) так, чтобы её
## геометрический центр совпал с ТЕКУЩИМ центром масс живых бойцов — форма и
## интервалы строя не меняются, меняется только точка привязки. Без этого
## победивший на новом месте отряд топал бы обратно к точке ИСХОДНОГО приказа
## ── ЦЕНТР РАЗМЕТКИ — ПО ЗАНЯТЫМ ЯЧЕЙКАМ, А НЕ ПО ВСЕМ (ТЗ 19.09.2026, блок 3) ─
## Это и был «шторм смыкания» у стоящих отрядов с потерями: живые занимают
## ПЕРВЫЕ n ячеек, а центр брался по ВСЕМ (включая пустые хвостовые), и
## разница центров была ненулевой ВСЕГДА — каждое смыкание сдвигало разметку
## вперёд на эту разницу, бойцы шли, обход видел дрейф, и так бесконечно
## (в покое 600+ приказов/с у армии из 130 отрядов, все — отряды с потерями,
## то есть стоящие среди своих же павших). Центр считается по тем ячейкам,
## которые будут заняты: живые на своих местах → разница ноль → приказов ноль
const REFORM_FRONT_Q := 0.9
const REFORM_DISPLACED_M := 3.0
## Сдвиг разметки при смыкании меньше этого — разметка остаётся на месте (м)
const REFORM_RECENTER_MIN := 0.5
const REFORM_FACE_AGREE := 0.6
const REFORM_FACE_TURN_COS := 0.5
## Поворот разметки отряда к среднему взгляду бойцов (см. squad_close_ranks)
func _reform_face_turn(sq: Dictionary, men: Array) -> void:
	var crs: Vector3 = sq.get("course", Vector3.ZERO)
	crs.y = 0.0
	var slots: Array = sq.get("slots", [])
	if crs.length_squared() < 1e-4 or slots.is_empty():
		return
	crs = crs.normalized()
	var f := Vector3.ZERO
	var n := 0
	for m in men:
		var u := m as Unit
		if u != null and not u.is_dead():
			f += Vector3(u._facing.x, 0.0, u._facing.z).normalized()
			n += 1
	if n == 0:
		return
	f /= float(n)
	if f.length() < REFORM_FACE_AGREE:
		return
	f = f.normalized()
	if f.dot(crs) >= REFORM_FACE_TURN_COS:
		return
	# Поворот — только отряду, ушедшему от разметки ТУДА, куда он смотрит
	# (пошёл в атаку вбок); оттеснённый назад лицом к врагу курса не меняет,
	# как и стоящий, у которого взгляд случаен (qa_tz1031 F)
	var mc := Vector3.ZERO
	for m2 in men:
		var u2 := m2 as Unit
		if u2 != null and not u2.is_dead():
			mc += u2.global_position
	mc /= float(n)
	var used: int = mini(n, slots.size())
	var sc := Vector3.ZERO
	for i in range(used):
		sc += slots[i] as Vector3
	sc /= float(used)
	var disp := Vector3(mc.x - sc.x, 0.0, mc.z - sc.z)
	if disp.length() <= REFORM_DISPLACED_M or disp.normalized().dot(f) < REFORM_FACE_TURN_COS:
		return
	var ang: float = atan2(crs.x, crs.z) - atan2(f.x, f.z)
	var c0 := Vector3.ZERO
	for s0 in slots:
		c0 += s0 as Vector3
	c0 /= float(slots.size())
	var out: Array = []
	for s1 in slots:
		var o: Vector3 = (s1 as Vector3) - c0
		out.append(c0 + Vector3(o.x, 0.0, o.z).rotated(Vector3.UP, -ang) + Vector3(0.0, o.y, 0.0))
	sq["slots"] = out
	sq["course"] = f
	reform_face_turns += 1
static var reform_face_turns: int = 0
## Насколько центр живых ушёл от центра занятых ими ячеек разметки (XZ, м)
func _slots_displaced(slots: Array, men: Array) -> float:
	if slots.is_empty() or men.is_empty():
		return 0.0
	var c := Vector3.ZERO
	var n := 0
	for m in men:
		var u := m as Unit
		if u != null and not u.is_dead():
			c += u.global_position
			n += 1
	if n == 0:
		return 0.0
	c /= float(n)
	var used: int = mini(n, slots.size())
	var c0 := Vector3.ZERO
	for i in range(used):
		c0 += (slots[i] as Vector3)
	c0 /= float(used)
	return Vector2(c.x - c0.x, c.z - c0.z).length()
func _slots_recentered(slots: Array, men: Array, course: Vector3 = Vector3.ZERO) -> Array:
	if slots.is_empty() or men.is_empty():
		return slots
	var new_center := Vector3.ZERO
	var n := 0
	for m in men:
		var u := m as Unit
		if u != null and not u.is_dead():
			new_center += u.global_position
			n += 1
	if n == 0:
		return slots
	new_center /= float(n)
	var used: int = mini(n, slots.size())
	var old_center := Vector3.ZERO
	for i in range(used):
		old_center += (slots[i] as Vector3)
	old_center /= float(used)
	var delta := new_center - old_center
	delta.y = 0.0
	# ── ПЕРЕДНЯЯ ШЕРЕНГА — У ПЕРЕДНИХ (ТЗ 31.10.2026) ─────────────────────
	# По центру масс растянутый после рубки отряд строился в середине: всё,
	# что впереди центра, шло назад (зонд qa_army_front: смыкание — главный
	# источник «пошли назад» после прямой атаки). Вдоль курса передняя
	# шеренга ложится на REFORM_FRONT_Q бойцов по курсу — хвост подтягивается
	# вперёд; не дальше назад, чем по центру масс. Целый строй: сдвиг ноль
	if _Opt.reform_front_anchor and course.length_squared() > 1e-4:
		var c := Vector3(course.x, 0.0, course.z).normalized()
		var pr: Array = []
		for m2 in men:
			var u2 := m2 as Unit
			if u2 != null and not u2.is_dead():
				pr.append(u2.global_position.dot(c))
		pr.sort()
		var q: float = float(pr[int(float(pr.size() - 1) * REFORM_FRONT_Q)])
		var front: float = -INF
		for i2 in range(used):
			front = maxf(front, (slots[i2] as Vector3).dot(c))
		var along0: float = delta.dot(c)
		var along1: float = q - front
		if along1 > along0:
			delta += c * (along1 - along0)
		# Сдвиг меньше REFORM_RECENTER_MIN — строй стоит, выбит один-два:
		# разметка на месте, иначе ни один пост не совпал бы с ячейкой и
		# стоящие пересаживались каскадом (qa_reform_idle C2)
		if delta.length() < REFORM_RECENTER_MIN:
			return slots
	var out: Array = []
	for s in slots:
		out.append((s as Vector3) + delta)
	return out

## ── ЦЕПОЧКА ЗАМКА ЦЕЛИ ПО ОТРЯДАМ (ТЗ 29.10.2026) ───────────────────────────
## Отряд sid добил запертый отряд from_sid: соседний вражеский отряд, на
## который переходит замок. Решение одно на отряд (первый спросивший ищет от
## себя в LOCK_CHAIN_RANGE, остальные берут его ответ LOCK_CHAIN_KEEP_MS),
## иначе бойцы разошлись бы по разным соседям. 0 — соседа нет. Бегущий в
## панике соседом не считается: за ним не гонятся (ТЗ 29.10, п. 4)
const LOCK_CHAIN_RANGE := 16.0
## Стрелок ищет соседний отряд в дальности оружия плюс этот запас (м)
const LOCK_CHAIN_RANGED_PAD := 4.0
const LOCK_CHAIN_KEEP_MS := 1500
var _lock_chain: Dictionary = {}
static var lock_chains: int = 0
func squad_lock_chain(sid: int, from_sid: int, asker: Unit) -> int:
	var now: int = Unit.game_ms()
	var c: Variant = _lock_chain.get(sid)
	if c != null and int((c as Array)[0]) == from_sid and now < int((c as Array)[2]):
		var to0: int = int((c as Array)[1])
		if squad_pick_member(to0, asker.global_position, null) != null:
			return to0
	if asker == null or not is_instance_valid(asker):
		return 0
	# ── СТРЕЛКУ — ПО ДАЛЬНОСТИ ЛУКА (аудит .exe 16.11.2026) ──────────────────
	# 16 м подобраны под рукопашную. Лучник стоит в 20+ м от цели, следующий
	# вражеский отряд почти всегда дальше 16 м: цепочка не находила никого,
	# замок снимался («lock_lost_sight» пачкой у 5-15 отрядов в одну секунду,
	# 97 из 110 сбросов приказа лучников за партию), и группа вставала
	var reach: float = LOCK_CHAIN_RANGE
	if _Opt.lock_chain_ranged and asker._is_ranged():
		reach = maxf(reach, asker.attack_range + LOCK_CHAIN_RANGED_PAD)
	var best: Node3D = unit_grid.best_enemy(asker, reach, 0.0)
	if not (best is Unit):
		return 0
	var bu := best as Unit
	if bu.is_dead() or bu._panicked or bu._ghost or bu.squad_id == 0 or bu.squad_id == from_sid:
		return 0
	_lock_chain[sid] = [from_sid, bu.squad_id, now + LOCK_CHAIN_KEEP_MS]
	lock_chains += 1
	return bu.squad_id

## ── ПОСТЫ РАЗЪЕХАЛИСЬ (разбор партии 27.10.2026) ────────────────────────────
## Пост бойца переписывается ПОШТУЧНО: исчерпанный замок цели
## (target_destroyed, lock_lost_sight) и тупик погони ставят дравшемуся
## «встаю, где стою» (Unit._hold_where_i_stand), а недравшиеся остаются на
## старых постах. Каждый стоит на своём посту, дрейфа нет — и смыкание,
## и сплочённость (кучи ближе её зоны) молчат: отряд 169 игрока простоял
## 48 + 12 в 12.9 м друг от друга больше 200 с (зонд squad_split, вне боя).
## Посты разъехались, если чей-то пост дальше габарита разметки (наибольший
## отступ слота от её центра) плюс POST_SCATTER_PAD от медианы постов
const POST_SCATTER_PAD := 3.0
func _posts_scattered(sid: int, men: Array) -> bool:
	if not _Opt.reform_post_scatter or not squads.has(sid):
		return false
	var slots: Array = (squads[sid] as Dictionary).get("slots", [])
	if slots.size() < 2:
		return false
	var sx := 0.0
	var sz := 0.0
	for s in slots:
		sx += (s as Vector3).x
		sz += (s as Vector3).z
	sx /= float(slots.size())
	sz /= float(slots.size())
	var r2 := 0.0
	for s2 in slots:
		var v: Vector3 = s2
		r2 = maxf(r2, (v.x - sx) * (v.x - sx) + (v.z - sz) * (v.z - sz))
	var lim: float = sqrt(r2) + POST_SCATTER_PAD
	var xs: Array = []
	var zs: Array = []
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead() or not u._post_valid:
			continue
		xs.append(u.post_pos.x)
		zs.append(u.post_pos.z)
	if xs.size() < 3:
		return false
	xs.sort()
	zs.sort()
	var mx: float = xs[xs.size() / 2]
	var mz: float = zs[zs.size() / 2]
	var lim2: float = lim * lim
	for m2 in men:
		var u2 := m2 as Unit
		if u2 == null or u2.is_dead() or not u2._post_valid:
			continue
		var dx: float = u2.post_pos.x - mx
		var dz: float = u2.post_pos.z - mz
		if dx * dx + dz * dz > lim2:
			return true
	return false

## Есть живой боец с постом «где стою» после боя (Unit._hold_loose). Состав —
## напрямую из словаря: squad_members() распускает опустевший отряд
func _squad_has_loose(sq: Dictionary) -> bool:
	for raw in sq.get("members", []):
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u != null and not u.is_dead() and not u.garrisoned and u._post_loose:
			return true
	return false

## Все живые стоят (не идут) в допуске прибытия от своего поста — строй цел
func _formation_intact(men: Array) -> bool:
	var r2: float = Unit.ARRIVE_RADIUS * Unit.ARRIVE_RADIUS
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		if not u._post_valid or u.state == Unit.State.MOVING:
			return false
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var dx: float = p.x - u.post_pos.x
		var dz: float = p.z - u.post_pos.z
		if dx * dx + dz * dz > r2:
			return false
	return true

## СОМКНУТЬ РЯДЫ ПОСЛЕ ПОТЕРЬ. Зовётся при гибели бойца и по выходу из боя;
## сама решает, надо ли перестраиваться прямо сейчас (см. пороги в SquadFormation)
## Сколько смыканий после боя отодвинуто с места своего соседа (стендам)
var reform_unboxed: int = 0
## Отряды в [A], ещё не дошедшие до точки (ведёт SquadCommander): смыкание
## их не трогает (ручка am_no_reform) — строй собирает марш командира
var am_marching: Dictionary = {}

## ── РАЗОРВАННЫЙ ОТРЯД В БОЮ НЕ ЗАМИРАЕТ (ТЗ 04.11.2026, ручка squad_join_fight)
## Жалоба: «всё перемешалось, отряд растянут и разорван — пара человек
## дерётся, остальные стоят неподвижно, их атакуют, а они стоят». Механика:
## отряд «в бою» (squad_in_combat) не смыкается, командир [A] при живом бое
## любого бойца (_any_engaged) ничего не делает — а у стоящих цели нет, и до
## врага они не достают. Обход раз в JOIN_SWEEP_SEC по отрядам порциями:
## в отряде, где кто-то рубится, бойцы без цели дальше JOIN_GAP_M от
## ближайшего дерущегося своего (их не меньше JOIN_MIN_IDLE и не меньше
## JOIN_MIN_FRAC состава) получают цель ИЗ ТОГО ЖЕ чужого отряда, с которым
## рубятся свои (squad_pick_member — каждому своя жертва), — и сходятся к
## схватке. Не трогает: замок игрока, приказ игрока на ходу, «Защиту» ([S]
## монолит), отход, панику, спящих, гарнизон, рабочих и монахов
const JOIN_SWEEP_SEC := 1.0
const JOIN_GAP_M := 3.0
const JOIN_MIN_IDLE := 2
const JOIN_MIN_FRAC := 0.2
const JOIN_COOLDOWN_MS := 2500
const JOIN_MAX_FOE_M := 30.0
var _join_t: float = 0.0
var _join_keys: Array = []
var _join_cursor: int = 0
var join_pulls: int = 0
var join_men: int = 0

func _sweep_join_fight(delta: float) -> void:
	_join_t -= delta
	if _join_cursor >= _join_keys.size():
		if _join_t > 0.0:
			return
		_join_t = JOIN_SWEEP_SEC
		_join_keys = squads.keys()
		_join_cursor = 0
	# Порция: отрядов за кадр — чтобы круг занял около трети секунды
	var per: int = maxi(4, _join_keys.size() / 20)
	var end: int = mini(_join_cursor + per, _join_keys.size())
	while _join_cursor < end:
		_join_squad(int(_join_keys[_join_cursor]))
		_join_cursor += 1

func _join_squad(sid: int) -> void:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return
	var sq: Dictionary = sqv
	var mem: Array = sq["members"]
	var n: int = mem.size()
	if n < 3:
		return
	var now: int = Unit.game_ms()
	if now - int(sq.get("join_ms", -100000)) < JOIN_COOLDOWN_MS:
		return
	if squad_holds_ground(sid):
		return
	# Сводка из ядра (tail_core): дерущихся нет или стоящих меньше порога —
	# тянуть некого, обход состава не нужен
	if _Opt.tail_core and (_Opt.tail_core_parts & 2) != 0:
		var sc: int = army.squad_tail_scan(sid, Unit.State.IDLE, Unit.State.MOVING, Unit.State.ATTACKING)
		if (sc & 0xFFF) == n:
			var idle_c: int = (sc >> 24) & 0xFFF
			if ((sc >> 48) & 0xFFF) == 0 or idle_c < JOIN_MIN_IDLE or float(idle_c) < float(n) * JOIN_MIN_FRAC:
				return
	var fighters: Array = []
	var idle: Array = []
	var foe_sid: int = 0
	var foe_t: Node3D = null
	for m in mem:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u.is_dead() or u.garrisoned or u.dormant:
			continue
		if not u.is_combatant() or u.stat_id == "worker":
			return
		if u.target_lock or u._panicked or u.retreating or u._move_lock > 0.0:
			return
		var t = u.attack_target
		if t != null and is_instance_valid(t) and not t.is_dead():
			if u.state == Unit.State.ATTACKING:
				fighters.append(u)
				if foe_t == null:
					foe_t = t
					if t is Unit:
						foe_sid = (t as Unit).squad_id
			continue
		if u.state == Unit.State.IDLE:
			idle.append(u)
	if fighters.is_empty() or idle.size() < JOIN_MIN_IDLE \
			or float(idle.size()) < float(n) * JOIN_MIN_FRAC:
		return
	# Стоящие рядом со своими дерущимися — во втором ряду свалки, им и так
	# не пробиться; тянем только оторванных
	var pulled := 0
	for u in idle:
		var p: Vector3 = (u as Unit).global_position
		var near_d: float = 1e9
		for f in fighters:
			var fp: Vector3 = (f as Unit).global_position
			near_d = minf(near_d, Vector2(fp.x - p.x, fp.z - p.z).length())
		if near_d <= JOIN_GAP_M:
			continue
		var tgt: Node3D = null
		if foe_sid > 0:
			tgt = squad_pick_member(foe_sid, p, foe_t)
		else:
			tgt = foe_t
		if tgt == null or not is_instance_valid(tgt):
			continue
		var tp: Vector3 = tgt.global_position
		if Vector2(tp.x - p.x, tp.z - p.z).length() > JOIN_MAX_FOE_M:
			continue
		if _Opt.cmd_meter: _Opt.cmd_src = "join_fight"
		(u as Unit).command_attack(tgt, true)
		if _Opt.cmd_meter: _Opt.cmd_src = ""
		pulled += 1
	if pulled > 0:
		sq["join_ms"] = now
		join_pulls += 1
		join_men += pulled

const REFORM_SAME_SLOTS_M := 3.0
func _slots_centre(sl: Array) -> Vector3:
	var c := Vector3.ZERO
	for p in sl:
		c += p as Vector3
	c /= float(sl.size())
	c.y = 0.0
	return c

## Нарастающее остывание смыканий (ручка reform_backoff)
const REFORM_STREAK_MS := 10000
const RESHUFFLE_BACKOFF_MAX_MS := 8000

func squad_close_ranks(sid: int, force: bool = false) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	# ── [A] НА МАРШЕ НЕ СМЫКАЕТСЯ (ТЗ 31.10.2026) ──────────────────────────
	# Выход из стычки (Unit), потеря бойца и обход _sweep_reform центрировали
	# разметку по МЕСТУ СТЫЧКИ и рассаживали бойцов: ушедшие вперёд получали
	# задние места и шли назад, а через такт командир [A] гнал всех вперёд к
	# точке (зонд qa_army_front: 82 % отметок «пошёл назад» — смыкание)
	if _Opt.am_no_reform and am_marching.has(sid):
		return false
	# ── ОДИНОЧКАМ СТРОЯ НЕ ПОЛАГАЕТСЯ (SINGLE_AGENT_TYPES) ─────────────────
	# _sweep_reform рабочих пропускал, а проверка по удару (_reform_check)
	# доходила сюда и слала фермеру command_move — дело загона снималось
	# (сейв партии 25.11: 30 фермеров у загонов стали бездельниками)
	if squad_is_single_agent(sid):
		return false
	var sq: Dictionary = squads[sid]
	var men := squad_members(sid)
	if men.is_empty():
		return false
	# ── ЗАМОК ЦЕЛИ СИЛЬНЕЕ СМЫКАНИЯ ─────────────────────────────────────────
	# Пока отряд исполняет приказ игрока (см. Unit.target_lock), перестраивать
	# его нельзя: close_ranks шлёт command_move КАЖДОМУ бойцу, а command_move
	# снимает замок — приказ игрока отменился бы сам собой на первой же смерти
	# в чужом отряде. Разметка при этом ЦЕЛА и ждёт конца боя
	for m in men:
		var lu := m as Unit
		if lu != null and not lu.is_dead() and lu.target_lock:
			return false
		# ── СПЯЩИЙ ОТРЯД НЕ СМЫКАЕТСЯ (разбор вылета .exe 01.11.2026) ──────
		# Сон (привал волны, площадка сбора, охрана) снимает физтик, а
		# command_move ставит MOVING: тик, который довёл бы бойца до места,
		# погашен — лента ходьбы листается на месте до пробуждения (зонд
		# qa_crash1101/Dorm: 220-1094 бойцов разом, источник — _sweep_reform и
		# _reform_check). Проснётся — обход сомкнёт его штатно
		if _Opt.reform_skip_dormant and lu != null and lu.dormant:
			return false
		# ── И ВЫХОД ИЗ БОЯ ПО ПРИКАЗУ ИГРОКА (ТЗ 21.10.2026, письмо 4, п. 3) ──
		# Проверка строя взводится последним ударом боя и срабатывает, когда
		# отряд уже отходит: close_ranks центрирует разметку по ТЕКУЩЕМУ центру
		# и шлёт каждому command_move — отход кончался «прибытием» в двух
		# шагах от места боя, и бойцы снова брали цели (qa_forced_retreat_in_combat
		# B: 24 лучника из 24). Сомкнётся по прибытии (_sweep_reform)
		if _Opt.retreat_squad_lock and lu != null and not lu.is_dead() and lu._disengaging and lu.state == Unit.State.MOVING:
			return false
	var slots: Array = sq.get("slots", [])
	# ── СТРОЙ ЕСТЬ ВСЕГДА ───────────────────────────────────────────────────
	# Разметки может не быть вовсе: отряд вышел из барака и сразу пошёл в атаку,
	# ни одного приказа движения ему не давали. Раньше это означало «строиться
	# не во что» — отряд так и оставался стоять бесформенным пятном, повёрнутым
	# кто куда (жалоба владельца про «фантомных солдат с копьями в пустую
	# сторону»). Теперь на этот случай форма достраивается по числу выживших
	if slots.is_empty() and force and not _squad_on_the_move(men):
		slots = _default_block_slots(sid, men)
		if slots.is_empty():
			return false
		sq["slots"] = slots
		# Отряд получил разметку впервые — заодно фиксируем и «численность на
		# момент приказа», иначе следующее смыкание ПО ПОТЕРЯМ (force = false)
		# делило бы на ноль-размер и не срабатывало никогда
		sq["at_order"] = men.size()
	if slots.is_empty():
		return false
	# Потери ещё несущественны — строй переступать незачем.
	# force = true снимает именно ЭТОТ порог (остыв всё равно действует): так
	# просит отряд, ВЫШЕДШИЙ ИЗ БОЯ. Потерь могло не быть вовсе, а строй всё
	# равно смят — свалка растаскивает бойцов с мест ничуть не хуже гибели.
	#
	# at_order («сколько было в отряде на момент приказа») проверяется ТОЛЬКО
	# здесь и только ради этой доли. Раньше на нём стоял общий ранний выход
	# `if at_order <= 0: return false`, и он молча убивал ВЕСЬ возврат в строй у
	# отряда, которому никогда не давали строевого приказа: at_order у такого
	# нулевой, до смыкания дело не доходило вовсе, и после боя он оставался
	# бесформенным пятном — ровно «фантомные солдаты с копьями в пустую
	# сторону» из жалобы (замер зондом: slots построены, а reshuffled = 0).
	# Для force-пути это число не значит ничего, поэтому там его и не спрашиваем
	if not force:
		var at_order: int = int(sq.get("at_order", men.size()))
		if at_order <= 0:
			return false
		var loss: float = float(at_order - men.size()) / float(at_order)
		if loss < _SqFormation.RESHUFFLE_MIN_LOSS:
			return false
	var now: int = Unit.game_ms()
	# ── НАРАСТАЮЩЕЕ ОСТЫВАНИЕ (ТЗ 04.11.2026, ручка reform_backoff) ─────────
	# Зонд qa_order_spam: «бой → вышли → смыкание всем → авто-агро снова в
	# бой → смыкание» с остыванием 0.9 с — 2940 приказов смыкания в минуту и
	# 533 возврата A→B→A на 15-18-й минуте, один отряд — 2344 за три минуты.
	# Смыкание вскоре после прошлого удваивает остывание (до RESHUFFLE_BACKOFF_MAX_MS);
	# тишина дольше REFORM_STREAK_MS сбрасывает серию
	var cd: int = _SqFormation.RESHUFFLE_COOLDOWN_MS
	var last_rs: int = int(sq.get("reshuffled", 0))
	var streak: int = int(sq.get("reform_streak", 0))
	if now - last_rs > REFORM_STREAK_MS:
		streak = 0
		sq["reform_streak"] = 0
	cd = mini(cd << mini(streak, 4), RESHUFFLE_BACKOFF_MAX_MS)
	if now - last_rs < cd:
		return false
	# ── СТРОЙ ЦЕЛ — ПЕРЕСТРАИВАТЬ НЕЧЕГО (ТЗ 17.09.2026) ────────────────────
	# Все живые стоят на своих постах (пост = ячейка прошлого смыкания) в
	# допуске прибытия: смыкание после стычки, не сдвинувшей никого с места,
	# пересаживало стрелков по новой разметке, сдвинутой на разницу центров
	# (среднее ячеек против медианы людей), — 3-5 лучников уходили на 1-3 м
	# «переставиться» (qa_archer_fix A4, «рассыпание на одиночные ноды»)
	if force and _formation_intact(men) and not _posts_scattered(sid, men) \
			and not (_Opt.idle_form_up and _squad_has_loose(sq)):
		return false
	sq["reform_streak"] = int(sq.get("reform_streak", 0)) + 1 if now - last_rs <= REFORM_STREAK_MS else 0
	sq["reshuffled"] = now
	var use_slots: Array = slots
	# ── СМЫКАНИЕ ПО ПОТЕРЯМ — ТОЖЕ ПО МЕСТУ (ТЗ 31.10.2026) ─────────────────
	# Смерть бойца (Unit._die) смыкает без force, по ПРЕЖНЕЙ разметке, а после
	# атаки она лежит там, откуда отряд ушёл в бой: выжившие шли назад, на
	# исходную линию (зонд qa_army_front). Отряд, ушедший от своей разметки
	# дальше REFORM_DISPLACED_M, строится там, где стоит
	var recenter: bool = force
	if not force and _Opt.reform_front_anchor and _slots_displaced(slots, men) > REFORM_DISPLACED_M:
		recenter = true
	# ── «ЗАЩИТА» ВОЗВРАЩАЕТСЯ НА ИСХОДНУЮ РАЗМЕТКУ (ТЗ 03.11.2026, п. 3) ───
	# Отряд в [S] после стычки строится не по месту боя, а по снимку
	# hold_home (см. _hold_home_set): «строго вернуться на исходную позицию».
	# Для всех прочих стоек — правило 29.10 ниже (по месту боя)
	var home_v: Variant = sq.get("hold_home")
	if recenter and _Opt.hold_monolith and home_v != null and squad_holds_ground(sid):
		var home_slots: Array = home_v
		if not home_slots.is_empty():
			sq["slots"] = home_slots.duplicate()
			use_slots = home_slots
			recenter = false
			hold_home_returns += 1
	# ── ПОСЛЕ БОЯ — В КИРПИЧ НА МЕСТО ПРИКАЗА (ТЗ 26.11.2026, п. 5, ручка
	# reform_return_post; РАЗВОРОТ правила 29.10 «строится по месту боя») ──
	# «Приказ → выполнение → сбор в строй на место»: отряд игрока вне [A],
	# закончивший стычку недалеко от своей разметки (точка последнего приказа),
	# смыкается в неё, а не в ленту на месте драки. Ушёл дальше
	# REFORM_RETURN_MAX_M (погоня) — по-прежнему строится там, где стоит
	if recenter and force and _Opt.reform_return_post \
			and int(sq.get("faction", -1)) == Constants.FACTION_PLAYER and not squad_is_horde(sid):
		var oc := Vector3.ZERO
		for s1 in slots:
			oc += s1 as Vector3
		oc /= float(slots.size())
		var lc: Vector2 = squad_centre_xz(sid)
		# Враг ещё в REFORM_CLEAR_R — бой не кончен: назад на место приказа не
		# идём (иначе «отбежал к разметке — снова поднят в атаку»), строимся
		# там, где дрались (ТЗ 19.12.2026, ручка reform_foe_hold)
		if _Opt.reform_foe_hold and squad_foe_dist(sid) < REFORM_CLEAR_R:
			reform_post_denied += 1
		elif lc != Vector2.INF and Vector2(oc.x - lc.x, oc.z - lc.y).length() <= REFORM_RETURN_MAX_M:
			use_slots = slots
			recenter = false
			reform_post_returns += 1
	if recenter:
		# ── ЛИЦОМ ТУДА, ГДЕ ДРАЛИСЬ (ТЗ 31.10.2026) ─────────────────────────
		# Курс разметки остаётся от прошлого строевого приказа, а отряд мог
		# уйти в атаку в другую сторону: передняя кромка смыкания ложилась
		# бы по чужому курсу (зонд qa_army_front: курс·ось −1, строились
		# лицом назад). После рубки бойцы смотрят на врага — согласный
		# взгляд (средний вектор длиннее REFORM_FACE_AGREE) дальше
		# REFORM_FACE_TURN_COS от курса поворачивает разметку
		if _Opt.reform_front_anchor:
			_reform_face_turn(sq, men)
			slots = sq.get("slots", slots)
		# ПОСЛЕ БОЯ ОТРЯД СТРОИТСЯ ПО МЕСТУ БОЯ — ВСЕГДА (29.10.2026).
		# Прежде была вторая ветка: отряд, ушедший помогать по авто-агро
		# (метка «helped»), возвращался на исходные посты — «после победы
		# полностью восстанавливает исходную позицию». Это и был откат отряда
		# назад после победы у стоящего строя; заказ развёрнут владельцем:
		# «никаких возвратов на старые точки». Отряд, выигравший драку не там,
		# куда его вели, маршировал бы обратно на устаревшую точку — поэтому
		# разметка перецентруется по живым (см. _slots_recentered)
		use_slots = _slots_recentered(slots, men, sq.get("course", Vector3.ZERO))
		# ── ПОСЛЕ СВАЛКИ — КАЖДЫЙ В СВОЮ КОРОБКУ (ТЗ 23.10.2026, п. 2) ──────
		# Разметка центрируется по ТЕКУЩЕМУ центру, а после общей рубки центры
		# своих отрядов лежат в 3-8 м друг от друга: каждый смыкался в своей
		# точке, и армия так и стояла одной кашей (скриншоты 23.10). Место
		# сомкнутого строя проверяется на занятость своими, как точка приказа
		if _Opt.squad_boxes and not squad_is_horde(sid) and not use_slots.is_empty():
			var c0 := Vector3.ZERO
			for s0 in use_slots:
				c0 += s0 as Vector3
			c0 /= float(use_slots.size())
			var c1: Vector3 = free_squad_spot(sid, c0)
			# ── СВОБОДНОЕ МЕСТО — НЕ ПОЗАДИ (ТЗ 31.10.2026) ──────────────────
			# После общей рубки рядом стоят соседи, и свободное место искалось
			# в любую сторону: отряд, выигравший бой, шёл назад строиться
			# (зонд qa_army_front). Сдвиг назад по курсу отряда снимается —
			# только вбок или вперёд
			if _Opt.am_no_reform:
				var crs: Vector3 = sq.get("course", Vector3.ZERO)
				crs.y = 0.0
				if crs.length_squared() > 1e-4:
					crs = crs.normalized()
					var back: float = (c1.x - c0.x) * crs.x + (c1.z - c0.z) * crs.z
					if back < 0.0:
						c1 -= crs * back
			if Vector2(c1.x - c0.x, c1.z - c0.z).length() > 0.3:
				use_slots = _slots_moved_to(use_slots, c1)
				reform_unboxed += 1
	# ── РАЗМЕТКА ЕДЕТ ЗА БОЕМ (29.10.2026) ───────────────────────────────
	# Перецентрованная разметка жила только в этом вызове, а в отряде
	# оставалась старая, с точки приказа: следующее же смыкание (по потере
	# в Unit._die, по обходу _sweep_reform) уводило победивший отряд назад к
	# ней. Теперь после боя строй числится там, где бой закончился
	if recenter:
		sq["slots"] = use_slots
	if _Opt.cmd_meter:
		_Opt.cr_hit(sid, men.size(), now - last_rs, ("F" if force else "L") + ("r" if recenter else "-"))
		_Opt.cmd_src = "close_ranks"
	_SqFormation.close_ranks(men, use_slots, sq.get("course", Vector3.ZERO),
		bool(sq.get("slow", false)))
	if _Opt.cmd_meter: _Opt.cmd_src = ""
	# ── ЗНАМЯ ВОЗВРАЩАЕТСЯ НА СВОЁ МЕСТО ВМЕСТЕ СО СТРОЕМ ───────────────────
	# Заказ владельца: знамя стоит у бойца ПЕРВОГО РЯДА С КРАЙНЕГО ЛЕВОГО КРАЯ,
	# а если в бою строй перемешался — возвращается туда при перестроении.
	#
	# Именно ЗДЕСЬ, и это единственное правильное место: смыкание рядов и есть
	# «конец экшн-сцены». В бою знаменосец меняется по другому правилу
	# (ближайший к павшему — иначе знамя уезжало бы в тыл через полстроя), и
	# трогать его, пока драка идёт, нельзя.
	#
	# Порядок важен: ПОСЛЕ close_ranks. Она рассаживает выживших по местам
	# разметки, и выбор «кто левее в первом ряду» обязан считаться по НОВЫМ
	# местам, а не по тому, где бойцы стояли в свалке
	if int(sq.get("level", 0)) > 0:
		# Место [ряд 0, колонка 0] берём из ТОЙ разметки, по которой только что
		# рассадили людей, а не из записи отряда: она могла быть перенесена
		_assign_bearer(sid, Vector3.INF,
			(use_slots[0] as Vector3) if not use_slots.is_empty() else Vector3.INF)
	return true

## Разметка, перенесённая ЦЕЛИКОМ так, чтобы её центр лёг в точку anchor.
## Форма строя при этом не меняется — сдвигается только место
func _slots_moved_to(slots: Array, anchor: Vector3) -> Array:
	if slots.is_empty():
		return slots
	var c := Vector3.ZERO
	for s in slots:
		c += (s as Vector3)
	c /= float(slots.size())
	var delta := anchor - c
	delta.y = 0.0
	var out: Array = []
	for s in slots:
		out.append((s as Vector3) + delta)
	return out

# ═════════════════════════════════════════════════════════════════════════════
# БОЕВОЙ КЛИЧ ОТРЯДА
#
# Звучит при смене стойки и при получении приказа на марш. Голос принадлежит
# ОТРЯДУ, а не бойцу: один клич на отряд из его центра масс. Выделили пять
# отрядов и переключили стойку — пять кличей из пяти разных точек поля, то
# самое «многоголосье» из задания.
#
# ПОЧЕМУ 3D, А НЕ AudioStreamPlayer2D (как было написано в задании). Игра
# трёхмерная: пул голосов — AudioStreamPlayer3D, слушатель висит в точке
# фокуса камеры (см. _listener_node), спад громкости считается по расстоянию в
# метрах мира. AudioStreamPlayer2D живёт в координатах экрана и о мире не знает
# ничего — он бы не давал ни удаления при отъезде камеры, ни панорамы. Просьба
# «чтобы при отдалении и смещении камеры сохранилась объёмная акустика» именно
# 3D-путём и выполняется, причём он в проекте уже настроен.
# ═════════════════════════════════════════════════════════════════════════════
## Как часто ОДИН отряд вправе крикнуть. Клик мышью ничем не ограничен: без
## этого порога десять приказов подряд дают десять наложенных кличей и кашу в
## динамиках. Полторы секунды — чуть больше длины самого сэмпла.
## Это порог для СМЕНЫ СТОЙКИ: она случается редко и по явному нажатию кнопки,
## поэтому отвечать на неё звуком можно каждый раз
const CRY_COOLDOWN_MS := 1500

## ── ПРИКАЗ НА МАРШ: ОТДЕЛЬНЫЕ, НАМНОГО БОЛЕЕ СТРОГИЕ ОГРАНИЧЕНИЯ ────────────
## Марш — это микроконтроль: игрок кликает по земле десятки раз в минуту, и
## клич на каждый клик превращается в непрерывный ор. Поэтому здесь две меры
## сразу, и они дополняют друг друга:
##   • откат в несколько секунд — отряд молчит между всплесками;
##   • шанс срабатывания — даже когда откат прошёл, клич звучит «через раз»,
##     из-за чего команды перестают звучать одинаково и механически.
## Роль шанса нельзя заменить одним откатом: с чистым откатом клич звучит
## РОВНО раз в N секунд, то есть снова превращается в метроном
const CRY_ORDER_COOLDOWN_MS := 4000
const CRY_ORDER_CHANCE := 0.5

# ── ЛЕКАРСТВО ОТ «ЭЛЕКТРОННОГО» ПРИЗВУКА (гребенчатая фильтрация) ────────────
# Один и тот же файл, запущенный несколькими отрядами В ОДНУ МИЛЛИСЕКУНДУ,
# складывается сам с собой: волны совпадают по фазе, часть частот гасится, и
# вместо хора слышен металлический «робот». Разводим тремя независимыми
# способами сразу — по отдельности ни один не убирает эффект полностью:
#   1) ВЫСОТА  — своя расстройка каждому голосу (AudioManager, "pitch");
#   2) ВРЕМЯ   — эта задержка: отряды кричат вразнобой, а не по команде;
#   3) ЧИСЛО   — кричат не все, а несколько случайных (CRY_MAX_VOICES).
## Разброс момента начала, секунды. Хватает, чтобы фазы разошлись, и мало,
## чтобы клич всё ещё читался как ОДИН общий выкрик, а не перекличка
const CRY_SPREAD_SEC := 0.18
## Сколько отрядов кричит, сколько бы их ни выделили. Больше четырёх голосов
## толпы не добавляют — только загружают микшер и множат наложения
const CRY_MAX_VOICES := 4

## Время последнего клича по отряду. Отдельный словарь, а не поле в squads:
## запись отряда переживает пересборку, а звук — вещь сиюминутная
var _cry_last: Dictionary = {}

## Сколько раз отряд РЕШИЛ крикнуть. Считается в момент решения, а не выдачи:
## сам звук уходит с микро-задержкой (CRY_SPREAD_SEC), и по счётчику
## AudioManager его в тот же кадр уже не видно. Читают стенды
var cry_decisions: int = 0

## КРИКНУТЬ ОДНИМ ОТРЯДОМ. false — не крикнул (рабочие, откат, отряда нет).
## Рабочие молчат намеренно: клич принадлежит пехоте, артель на стройке орать
## «в атаку» не должна
## ── БОЕВОЙ ЛИ ЭТО ОТРЯД ────────────────────────────────────────────────────
## ЖАЛОБА ВЛАДЕЛЬЦА: «выделяю рамкой пять крестьян — они издают громкий боевой
## клич, будто это фаланга копейщиков».
##
## Признак — ОРУЖИЕ (`attack_damage > 0`), а не род войск и не список типов.
## Рабочий обнуляет урон явно (Worker._ready), и то же правило само собой
## накроет любого будущего невооружённого — обозника, лекаря, поселенца, —
## не потребовав ни строчки. Список типов пришлось бы дополнять, и забытая
## строка означала бы вернувшийся клич.
## СПРИНТ 19: у рабочего появился топор (письмо 10), и урон перестал быть
## признаком солдата. Спрашивается Unit.is_combatant() — база отвечает по
## урону, рабочий переопределяет в false; правило по-прежнему одно на клич,
## реплики и голос
##
## ЖИВЫХ, А НЕ ВСЕХ: у выбитого отряда из одних трупов кличу взяться неоткуда,
## а `attack_damage` у павшего в поле остаётся прежним
func squad_is_combat(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	for m in (squads[sid] as Dictionary)["members"]:
		var u := m as Unit
		if u != null and is_instance_valid(u) and not u.is_dead() \
				and u.is_combatant():
			return true
	return false

func squad_battle_cry(sid: int, chance: float = 1.0,
		cooldown_ms: int = CRY_COOLDOWN_MS) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var men := squad_members(sid)
	if men.is_empty():
		return false
	# Отряд без оружия (рабочие) клич не подаёт
	if not squad_is_combat(sid):
		return false
	var now: int = Unit.game_ms()
	if now - int(_cry_last.get(sid, -CRY_COOLDOWN_MS * 10)) < cooldown_ms:
		return false
	# ЖРЕБИЙ БРОСАЕТСЯ ПОСЛЕ ОТКАТА И НЕ ТРАТИТ ЕГО.
	# Порядок важен: если бы неудачный бросок взводил откат, отряд молчал бы
	# половину положенного времени ДВАЖДЫ — и шанс, и откат резали бы одно и то
	# же. Сейчас проигранный жребий просто пропускает этот приказ, а следующий
	# клик пробует заново: получается «через раз», а не «раз в четыре секунды
	# с вероятностью половина»
	if chance < 1.0 and randf() > chance:
		return false
	_cry_last[sid] = now
	cry_decisions += 1
	# ── КРИЧИМ НЕ СРАЗУ, А С МИКРО-ЗАДЕРЖКОЙ ────────────────────────────────
	# Разброс до CRY_SPREAD_SEC разводит одновременные кличи по времени, чтобы
	# они не складывались фаза в фазу (см. шапку у CRY_SPREAD_SEC).
	# process_always = false: на паузе игра молчит — иначе отложенный клич
	# выстрелил бы поверх замершей картинки
	var delay: float = randf_range(0.0, CRY_SPREAD_SEC)
	if delay <= 0.001:
		_cry_now(sid)
		return true
	var t := get_tree().create_timer(delay, false)
	t.timeout.connect(_cry_now.bind(sid))
	return true

## Собственно выдача звука. Отдельно от решения: между решением и звуком
## проходит до CRY_SPREAD_SEC, и за это время отряд может погибнуть целиком
func _cry_now(sid: int) -> void:
	if not squads.has(sid) or squad_members(sid).is_empty():
		return
	# Из ЦЕНТРА МАСС, а не от первого попавшегося бойца: отряд — это блок, и
	# его голос должен идти из середины блока, иначе при развороте камеры звук
	# скачет по флангам вслед за тем, кто оказался нулевым в списке.
	# Считается ЗДЕСЬ, а не при решении: за время задержки отряд успевает
	# сдвинуться, и звук должен идти оттуда, где он сейчас
	AudioManager.play_3d("battle_cry", squad_centroid(sid))

## КРИКНУТЬ ВСЕМИ ОТРЯДАМИ ВЫДЕЛЕНИЯ. Возвращает число реально крикнувших.
## Отряды разбираются по squad_id, поэтому двадцать бойцов одного отряда дают
## ОДИН клич, а пять отрядов — пять
func selection_battle_cry(units: Array, chance: float = 1.0,
		cooldown_ms: int = CRY_COOLDOWN_MS) -> int:
	# Сначала собираем отряды выделения — по одному разу каждый
	var sids: Array = []
	for u in units:
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var sid: int = (u as Unit).squad_id
		if sid > 0 and not (sid in sids):
			sids.append(sid)
	# ── КРИЧАТ НЕ ВСЕ, А НЕСКОЛЬКО СЛУЧАЙНЫХ ────────────────────────────────
	# Выборка именно СЛУЧАЙНАЯ, а не «первые N по списку»: иначе при выделении
	# восьми отрядов голос подавали бы всегда одни и те же четыре, и хор звучал
	# бы одинаково от приказа к приказу. Заодно это снимает нагрузку с микшера
	# и уменьшает число одновременных наложений одного файла
	if sids.size() > CRY_MAX_VOICES:
		sids.shuffle()
		sids.resize(CRY_MAX_VOICES)
	var n := 0
	for sid2 in sids:
		if squad_battle_cry(int(sid2), chance, cooldown_ms):
			n += 1
	return n

## КЛИЧ ПО ПРИКАЗУ (марш / атака) — с шансом и длинным откатом.
## Отдельная функция, а не аргументы по месту вызова: правило «на приказ орут
## реже и через раз» одно на все приказы, и жить оно должно в одном месте
func order_battle_cry(units: Array) -> int:
	return selection_battle_cry(units, CRY_ORDER_CHANCE, CRY_ORDER_COOLDOWN_MS)

## Центр постов отряда. Vector3.INF, если постов не назначено (отряд
## никогда никуда не ставили). Метка «ушёл помогать» (squad_mark_helped) и
## возврат на исходные посты после боя сняты 29.10.2026 — см. squad_close_ranks
func _squad_post_centre(men: Array) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead() or not u._post_valid:
			continue
		c += u.post_pos
		n += 1
	if n == 0:
		return Vector3.INF
	return c / float(n)

## ОТРЯД ПРЯМО СЕЙЧАС КУДА-ТО ИДЁТ? Достаточно одного бойца в пути.
##
## Нужно ровно одному месту — достройке строя «с нуля» (см. squad_close_ranks).
## Возврат в строй придуман для отряда, ЗАКОНЧИВШЕГО бой и вставшего; отряду,
## который прямо сейчас исполняет приказ на движение, строиться нельзя ни в
## коем случае: close_ranks шлёт всем command_move, а тот гасит бег и снимает
## замок игрока. Замер (qa_upd4 D4, было ПРОВАЛ): отряд, посланный БЕГОМ мимо
## врага, получал по дороге стрелу, «недавно били» заводило отложенную попытку
## смыкания, та срабатывала ровно когда отряд поравнялся с противником —
## приказ на бег отменялся, и трое из четверых немедленно ввязывались в драку,
## пробежать мимо которой им и приказывали
func _squad_on_the_move(men: Array) -> bool:
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		if u.sprinting:
			return true
		if u.state == Unit.State.MOVING and u._march_pending:
			return true
	return false

## ── ИНТЕРВАЛЫ СТРОЯ ПО УМОЛЧАНИЮ ────────────────────────────────────────────
## Те же числа, что у SelectionManager.UNIT_SPACING / ROW_DEPTH. Зеркало, а не
## ссылка: SelectionManager — узел сцены, тянуть его сюда ради двух констант
## значило бы завязать автозагрузку на порядок инициализации сцены
const BLOCK_SPACING := 0.5
const BLOCK_ROW_DEPTH := 0.55

## ФОРМА СТРОЯ, ДОСТРОЕННАЯ ПО ФАКТУ, — для отряда, которому её никогда не
## задавали приказом (вышел из барака и сразу ввязался в бой). Квадратный
## «кирпичик» вокруг ТЕКУЩЕГО центра масс, фронт — по курсу отряда, а если и
## курса нет, то по среднему взгляду выживших: после боя отряд обязан встать
## строем и смотреть в одну сторону, а не замереть тем пятном, в котором его
## оставила рубка.
##
## Порядок мест тот же, что везде в проекте: сначала ВСЯ первая шеренга, потом
## вторая (см. SquadFormation — на этом порядке держится «задняя шеренга
## переходит вперёд на места павших»)
## ── ФАЛАНГА (forge spearman_1d) ─────────────────────────────────────────────
## Изученная и включённая «Фаланга» даёт копейщикам в стойке «Защита» опущенные
## копья и всё, что к ним прилагается (Unit.spear_wall_active). ГЕОМЕТРИЮ СТРОЯ
## ОНА НЕ ТРОГАЕТ НИКАК (ТЗ 21.10.2026): прежнее принудительное смыкание в три
## шеренги (spear_wall_form, SPEAR_WALL_ROWS) удалено целиком — ширину и глубину
## любого отряда задаёт только протяжка ПКМ игрока и выбранный режим [1]/[2]
## Глубина строя отряда в рядах по живому замеру (_live_rank + 1, максимум по
## составу); кэш на SQUAD_DEPTH_TTL_MS — копейщик спрашивает на каждый пересчёт
## позы (ТЗ 02.12.2026, п. 5: «до 3 рядов — все, глубже — первые три»)
const SQUAD_DEPTH_TTL_MS := 500
var _sq_depth: Dictionary = {}

## Ряды строя по РАЗМЕТКЕ отряда: проекции точек разметки на курс строя,
## слитые с допуском SPEAR_ROW_TOL, от переднего к заднему. _live_rank для
## этого не годится — он считает союзников впереди лишь на FILE_LOOK_AHEAD
## (1.9 м), то есть глубже второго-третьего ряда «не видит».
## Запись кэша: [срок, курс XZ, PackedFloat32Array рядов]
const SPEAR_ROW_TOL := 0.30

func _squad_row_info(sid: int) -> Array:
	var now: int = Unit.game_ms()
	var c: Variant = _sq_depth.get(sid)
	if c != null and now < int((c as Array)[0]):
		return c
	var rows := PackedFloat32Array()
	var dir := Vector2.ZERO
	var sq: Variant = squads.get(sid)
	if sq != null:
		var crs: Vector3 = (sq as Dictionary).get("course", Vector3.ZERO)
		dir = Vector2(crs.x, crs.z)
		var slots: Variant = (sq as Dictionary).get("slots")
		if dir.length_squared() > 1e-6 and slots != null and not (slots as Array).is_empty():
			dir = dir.normalized()
			var al: Array = []
			for s in slots:
				var v: Vector3 = s
				al.append(v.x * dir.x + v.z * dir.y)
			al.sort()
			al.reverse()
			for a in al:
				if rows.is_empty() or rows[rows.size() - 1] - float(a) > SPEAR_ROW_TOL:
					rows.append(float(a))
	var rec: Array = [now + SQUAD_DEPTH_TTL_MS, dir, rows]
	_sq_depth[sid] = rec
	return rec

## Сколько рядов в разметке отряда (0 — разметки или курса нет)
func squad_rank_depth(sid: int) -> int:
	return ((_squad_row_info(sid)[2]) as PackedFloat32Array).size()

## Ряд бойца от переднего края разметки (по его посту); −1 — неизвестно
func unit_form_row(u: Unit) -> int:
	if u == null or u.squad_id <= 0 or not u._post_valid:
		return -1
	var info: Array = _squad_row_info(u.squad_id)
	var rows: PackedFloat32Array = info[2]
	if rows.is_empty():
		return -1
	var dir: Vector2 = info[1]
	var a: float = u.post_pos.x * dir.x + u.post_pos.z * dir.y
	var k: int = 0
	while k < rows.size() and rows[k] - a > SPEAR_ROW_TOL * 0.5:
		k += 1
	return mini(k, rows.size() - 1)

func spear_wall_ready(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	if String((squads[sid] as Dictionary).get("type", "")) != "spearman":
		return false
	return squad_has_ability(sid, "spearman_1d") and squad_ability_on(sid, "spearman_1d")

## Смена стойки отряда: точка подключения для всех, кто ставит стойку отрядом
## (кнопки панели, голос). Возвращает true, если стена построилась
func on_squad_stance(sid: int, stance_id: String) -> bool:
	if _Opt.warrior_wall_tight:
		squad_shield_wall(sid, stance_id == "defense")
	# «Shields up!» (ТЗ 13.11.2026, п. 2): мечники людей встают в «Защиту» —
	# стена щитов; окно отряда — AudioManager.SPEECH_GAP
	if _Opt.speech_voice and stance_id == "defense":
		var sqv: Variant = squads.get(sid)
		if sqv != null and String((sqv as Dictionary).get("type", "")) == "warrior" \
				and int((sqv as Dictionary).get("faction", -1)) != Constants.FACTION_GOBLIN:
			AudioManager.squad_voice("shields_up", sid, squad_centroid(sid), 1.0,
				AudioManager.SPEECH_GAP, AudioManager.SLOT_SPEECH)
	# ИСХОДНАЯ РАЗМЕТКА «ЗАЩИТЫ» (ТЗ 03.11.2026, п. 3): куда отряд вернётся
	# после стычки. Снимается выходом из стойки
	_hold_home_set(sid, stance_id == "defense")
	if stance_id != "defense" or not spear_wall_ready(sid):
		return false
	# ── СТОЯЩИЙ ОТРЯД В ОБОРОНУ ВСТАЁТ МГНОВЕННО (ТЗ 14.09.2026, п. 8) ────
	# Жалоба: «нажал Defense — копейщики переступают ногами, поправляют места
	# и только потом опускают копья». Переступание давало ЭТО перестроение:
	# стена копий заново раскладывала три шеренги вокруг центра масс и слала
	# command_move каждому, даже если отряд уже стоял строем в своих ячейках.
	# Теперь стоящий отряд (никто не идёт, целей нет) стойку получает на
	# месте — копья опускает сама стойка
	# ── ТЗ 20.09.2026 (п. 4.1): В ОБОРОНУ ВСТАЮТ ГДЕ СТОЯТ, ВСЕГДА ────────
	# Прежде без перестроения обходился только СТОЯЩИЙ отряд, а идущий
	# получал перестроение в три шеренги вокруг центра масс и command_move
	# каждому (функция удалена 21.10.2026). Владелец увидел это как «нажал щит — отряд
	# побежал перестраиваться» (скриншоты 13-15). Теперь стойка не двигает
	# НИКОГО и никогда: копья опускает сама стойка, а геометрию строя задаёт
	# только протяжка ПКМ (ТЗ 21.10.2026: «три шеренги» сняты насовсем).
	# Разметка заводится только если её нет вовсе — без курса у фаланги нет
	# ни рядов, ни подачи к врагу
	_formation_in_place(sid)
	return false

## ── ИСХОДНАЯ РАЗМЕТКА «ЗАЩИТЫ» (ТЗ 03.11.2026, п. 3, ручка hold_monolith) ──
## «По окончании боя они обязаны строго вернуться на исходную позицию».
## Разворот правила 29.10 («после победы строй собирается по месту боя,
## никаких возвратов на старые точки») — но ТОЛЬКО для стойки [S]: отряд в
## «Защите» никуда не ходит сам, и место, куда его поставили, у него одно.
## Снимок разметки кладётся при входе в стойку и при каждой новой разметке
## (приказ движения в [S]); squad_close_ranks после боя строит по нему, а не
## по центру живых. Разметки нет — достраивается блок по месту
var hold_homes: int = 0
var hold_home_returns: int = 0
## Возврат в разметку приказа после боя (reform_return_post): потолок и счётчик
const REFORM_RETURN_MAX_M := 30.0
var reform_post_returns: int = 0

func _hold_home_set(sid: int, on: bool) -> void:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return
	var sq: Dictionary = sqv
	if not on or not _Opt.hold_monolith:
		sq.erase("hold_home")
		return
	var slots: Array = sq.get("slots", [])
	if slots.is_empty():
		var men := squad_members(sid)
		if men.is_empty():
			return
		slots = _default_block_slots(sid, men)
		if slots.is_empty():
			return
		sq["slots"] = slots
		sq["at_order"] = men.size()
	sq["hold_home"] = slots.duplicate()
	hold_homes += 1

## Стоит ли отряд в «Защите» (по первому живому бойцу)
func squad_holds_ground(sid: int) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	for m in ((sqv as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return (m as Unit)._stance_holds_ground()
	return false

## ── «СТЕНА ЩИТОВ» СМЫКАЕТ РЯДЫ (ТЗ 31.10.2026, ручка warrior_wall_tight) ──
## Мечники в «Защите» стоят плотнее: разметка сжимается к ПЕРЕДНЕЙ шеренге
## (передняя линия на месте, тыл подходит к ней) до интервала WALL_SPACING
## поперёк и WALL_DEPTH вглубь — оба больше Unit.SEP_MIN_DIST 0.417, иначе
## разведение своих спорило бы с разметкой. Сжатие только у стоящего отряда;
## идущий сожмётся по прибытии (_squad_arrive_validate). Выход из «Защиты»
## разжимает стоящий отряд теми же множителями от той же линии
const WALL_SPACING := 0.44
const WALL_DEPTH := 0.46
var wall_tightens: int = 0

func squad_shield_wall(sid: int, on: bool, force: bool = false) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	var sq: Dictionary = sqv
	if String(sq.get("type", "")) != "warrior":
		return false
	if not on:
		var kv: Variant = sq.get("wall_k")
		if kv == null:
			return false
		sq.erase("wall_k")
		if not squad_standing(sid):
			return false
		var k0: Vector2 = kv
		return _wall_scale(sid, sq, Vector2(1.0 / k0.x, 1.0 / k0.y), sq.get("wall_front"))
	if sq.get("wall_k") != null or (not force and not squad_standing(sid)):
		return false
	_formation_in_place(sid)
	var slots: Array = sq.get("slots", [])
	var course: Vector3 = squad_course(sid)
	if slots.size() < 2 or course.length_squared() < 1e-6:
		return false
	course.y = 0.0
	course = course.normalized()
	var side := Vector3(-course.z, 0.0, course.x)
	# Передняя линия: самый передний по курсу, поперёк — середина разметки
	var fd := -INF
	var lsum := 0.0
	for s in slots:
		fd = maxf(fd, (s as Vector3).dot(course))
		lsum += (s as Vector3).dot(side)
	var front: Vector3 = course * fd + side * (lsum / float(slots.size()))
	# Шаг строя: медиана зазоров передней шеренги поперёк и рядов вглубь
	var lat: Array = []
	var dep: Array = []
	for s in slots:
		var d: float = (s as Vector3).dot(course) - fd
		dep.append(d)
		if d > -0.15:
			lat.append((s as Vector3).dot(side))
	var pl: float = _median_gap(lat, 0.05)
	var pd: float = _median_gap(dep, 0.15)
	var k := Vector2(1.0, 1.0)
	if pl > WALL_SPACING:
		k.x = WALL_SPACING / pl
	if pd > WALL_DEPTH:
		k.y = WALL_DEPTH / pd
	if k.x > 0.97 and k.y > 0.97:
		return false
	sq["wall_k"] = k
	sq["wall_front"] = front
	wall_tightens += 1
	return _wall_scale(sid, sq, k, front)

## Медиана зазоров между соседними значениями (меньше min_gap — одна линия)
func _median_gap(vals: Array, min_gap: float) -> float:
	if vals.size() < 2:
		return 0.0
	vals.sort()
	var gaps: Array = []
	for i in range(1, vals.size()):
		var g: float = float(vals[i]) - float(vals[i - 1])
		if g > min_gap:
			gaps.append(g)
	if gaps.is_empty():
		return 0.0
	gaps.sort()
	return float(gaps[gaps.size() / 2])

## Масштаб разметки от передней линии (k.x поперёк, k.y вглубь) и смыкание
func _wall_scale(sid: int, sq: Dictionary, k: Vector2, frontv: Variant) -> bool:
	var slots: Array = sq.get("slots", [])
	var course: Vector3 = squad_course(sid)
	if slots.is_empty() or frontv == null or course.length_squared() < 1e-6:
		return false
	course.y = 0.0
	course = course.normalized()
	var side := Vector3(-course.z, 0.0, course.x)
	var front: Vector3 = frontv
	var out: Array = []
	for s in slots:
		var v: Vector3 = (s as Vector3) - front
		var d: float = v.dot(course)
		var l: float = v.dot(side)
		var p: Vector3 = front + course * (d * k.y) + side * (l * k.x)
		p.y = (s as Vector3).y
		out.append(p)
	sq["slots"] = out
	_SqFormation.close_ranks(squad_members(sid), out, course, false)
	_wall_shuffle[sid] = Unit.game_ms() + WALL_SHUFFLE_MS
	return true

## ── ПЕРЕСТУПАНИЕ К СОМКНУТЫМ МЕСТАМ ─────────────────────────────────────────
## Сдвиг смыкания — десятки сантиметров, меньше порога прибытия
## (ARRIVE_RADIUS 0.48): приказ движения «прибывал» сразу, и бойцы стояли
## на прежних местах. WALL_SHUFFLE_MS стоящий боец сам переступает к посту
## шагом WALL_SHUFFLE_SPEED (в чужое тело и непроходимое — нет)
const WALL_SHUFFLE_MS := 2500
const WALL_SHUFFLE_SPEED := 0.9
var _wall_shuffle: Dictionary = {}

func _sweep_wall_shuffle(delta: float) -> void:
	if _wall_shuffle.is_empty():
		return
	var now: int = Unit.game_ms()
	var step_max: float = WALL_SHUFFLE_SPEED * delta
	for sid in _wall_shuffle.keys():
		var sqv: Variant = squads.get(sid)
		if sqv == null or now > int(_wall_shuffle[sid]):
			_wall_shuffle.erase(sid)
			continue
		for m in (sqv as Dictionary)["members"]:
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u.is_dead() or u.garrisoned or u.state != Unit.State.IDLE or not u._post_valid:
				continue
			var p: Vector3 = u.global_position
			var dx: float = u.post_pos.x - p.x
			var dz: float = u.post_pos.z - p.z
			var d: float = sqrt(dx * dx + dz * dz)
			if d < 0.02:
				continue
			var s: float = minf(d, step_max) / d
			var np := Vector3(p.x + dx * s, 0.0, p.z + dz * s)
			if not is_passable(np.x, np.z):
				continue
			if unit_grid.enemy_block(u, np, Unit.BLOCK_RADIUS).length_squared() > 1e-8:
				continue
			np.y = get_terrain_height(np.x, np.z)
			u.global_position = np
			u.sync_row()

## Разметка «где стоим» без единого шага: слоты = текущие точки, курс = средний
## взгляд. Нужна стоящему отряду, у которого разметки нет (иначе у фаланги нет
## курса — ни рядов, ни подачи к врагу); отряд с разметкой не трогается
func _formation_in_place(sid: int) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	var sl: Variant = sq.get("slots")
	if sl != null and not (sl as Array).is_empty() and squad_course(sid).length_squared() > 1e-6:
		return
	var men: Array = []
	var course := Vector3.ZERO
	for m in sq["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
			men.append(m)
			course += (m as Unit)._facing
	if men.is_empty():
		return
	course.y = 0.0
	if course.length_squared() < 1e-6:
		course = Vector3.FORWARD
	course = course.normalized()
	# Порядок мест — от передовой к тылу (см. _issue_march_keeping_shape)
	men.sort_custom(func(a, b):
		return (a as Node3D).global_position.dot(course) > (b as Node3D).global_position.dot(course))
	var slots: Array = []
	for u in men:
		slots.append((u as Node3D).global_position)
	squad_set_formation(sid, slots, course, false)

## Стоит ли отряд: ни один живой боец не идёт и не дерётся
func squad_standing(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	for m in (squads[sid] as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if u.state == Unit.State.MOVING or u.attack_target != null or u.moved_recently():
			return false
	return true

func _default_block_slots(sid: int, men: Array) -> Array:
	var out: Array = []
	if men.is_empty():
		return out
	var centre := Vector3.ZERO
	var look := Vector3.ZERO
	var n := 0
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		centre += u.global_position
		look += u._facing
		n += 1
	if n == 0:
		return out
	centre /= float(n)
	var course: Vector3 = squad_course(sid)
	if course.length_squared() < 1e-6:
		course = look
	course.y = 0.0
	if course.length_squared() < 1e-6:
		course = Vector3.FORWARD
	course = course.normalized()
	# Курс запоминаем: по нему потом доворачиваются и копья (Spearman), и спрайты
	if squads.has(sid):
		(squads[sid] as Dictionary)["course"] = course
	# ── ОРДА — ТОЛПА, КАК ЕЁ ВЫПУСКАЕТ ДЕРЕВНЯ (BigStand, этап 1) ──────────
	# Прямоугольник орде не положен (см. Main.spawn_goblin_squad), и шаг
	# толпы HORDE_SPOT 1.23 м заведомо шире любого личного радиуса гоблина.
	# Раскладка та же, что при рождении, — по диску золотого угла
	if squad_is_horde(sid):
		var hty: String = String((squads[sid] as Dictionary).get("type", ""))
		var hk: float = maxf(1.0, _block_slot_step(men) / _GobCfgGM.HORDE_SPOT)
		if hk > 1.0:
			hk *= _GobCfgGM.big_wide()
		if _GobCfgGM.big_layout(hty):
			hk = 1.0          # шаг туш уже в horde_offset_for (ТЗ 20.11.2026, п. 6)
		for i in range(n):
			var ho: Vector2 = _GobCfgGM.horde_offset_for(i, n, sid, hty) * hk
			out.append(centre + Vector3(ho.x, 0.0, ho.y))
		return out
	var across := Vector3(-course.z, 0.0, course.x)
	var cols: int = _SqFormation.brick_cols(n, maxi(1, int(ceil(sqrt(float(n))))))
	var step: float = _block_slot_step(men)
	var depth: float = maxf(BLOCK_ROW_DEPTH, step)
	# Неполная последняя шеренга — по центру, а не от левого края (ТЗ
	# 27.10.2026, третье письмо, п. 6: «цельный кирпичик без огрызков»)
	var tail_from: int = (n / cols) * cols
	for i in range(n):
		var col: int = i % cols
		var row: int = i / cols
		var row_n: int = cols
		if _Opt.formation_centred_tail and i >= tail_from:
			row_n = n - tail_from
		var off_x: float = (float(col) - float(row_n - 1) * 0.5) * step
		if row_n < cols:
			off_x *= _SqFormation.tail_spread(cols, row_n)
		var off_z: float = float(row) * depth
		out.append(centre + across * off_x - course * off_z)
	return out

## ── РАЗМЕТКА ПО УМОЛЧАНИЮ НЕ ТЕСНЕЕ ЛИЧНОГО РАДИУСА (BigStand, этап 1) ──────
## BLOCK_SPACING 0.5 равен людскому SEP_MIN_DIST 0.4167 + SEP_DEADZONE 0.0833
## — то есть людской строй ложится ровно на границу расталкивания. У орды
## личный радиус 0.602 (гоблин, всадник, гнолл): в ячейках 0.5 м тела не
## помещаются, расталкивание разводит их на 0.69, крайние уезжают от своих
## ячеек дальше REFORM_DRIFT — и `_sweep_reform` шлёт сотню `command_move`
## каждые 0.9 с НАВСЕГДА (отряд #118 на BigStand: 728 приказов за 10 с, пик
## `tail_reform` 12-39 мс одним кадром). Шаг выводится из того же числа, что
## читает ядро (`Unit.sep_radius()`, ноль — общая норма), плюс мёртвая зона
## и запас: строй обязан УДЕРЖИВАТЬСЯ, а не спорить с расталкиванием
const BLOCK_SLOT_MARGIN := 0.10

func _block_slot_step(men: Array) -> float:
	var r: float = Unit.SEP_MIN_DIST
	# Широкий фронт по роду войск (ТЗ 11.11.2026): всадники, двуручники и
	# катапульты стоят шире людской пехоты — множитель из конфига
	var k: float = 1.0
	for m in men:
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		var pr: float = u.sep_radius()
		if pr > 0.0:
			r = pr
		k = u.formation_spacing_mult()
		break
	return maxf(BLOCK_SPACING, r + Unit.SEP_DEADZONE + BLOCK_SLOT_MARGIN) * k

## Отряд орды (сторона гоблинов): строится толпой, а не шеренгами
func squad_is_horde(sid: int) -> bool:
	if not squads.has(sid):
		return false
	return int((squads[sid] as Dictionary).get("faction", -1)) == Constants.FACTION_GOBLIN

# ─────────────────────────────────────────────────────────────────────────────
# КОНТРАТАКА ВСЕМ ОТРЯДОМ
# ═════════════════════════════════════════════════════════════════════════════
# По отряду ведут огонь — отряд разворачивается и идёт на стрелков ЦЕЛИКОМ.
# Приказ раздаётся через Unit.command_attack(forced), а тот сам разворачивает
# цель по вражескому отряду (squad_pick_member), поэтому бойцы разбирают
# стрелков поштучно, а не сваливаются толпой на одного.
#
# ОГРАНИЧИТЕЛЬ ОБЯЗАТЕЛЕН: в отряд летит не одна стрела, а залп, и без паузы
# приказ переиздавался бы по нескольку раз за кадр — отряд топтался бы на
# месте, каждый раз начиная разворот заново
const COUNTER_CHARGE_COOLDOWN_MS := 1500

func squad_counter_charge(sid: int, threat: Node3D) -> bool:
	if sid <= 0 or not squads.has(sid) or threat == null or not is_instance_valid(threat):
		return false
	var sq: Dictionary = squads[sid]
	var now: int = Unit.game_ms()
	if now - int(sq.get("counter_ms", 0)) < COUNTER_CHARGE_COOLDOWN_MS:
		return false
	# Поводок только что оборвал погоню (Unit.CHASE_LEASH) — отряд стоит
	if now < int(sq.get("chase_cd_ms", 0)):
		return false
	# Отряд в [A]: стрелок вне сектора марша — не повод сворачивать
	# (ТЗ 22.10.2026, SquadCommander.threat_in_cone)
	if not _am_threat_ok(sid, threat):
		return false
	if _Opt.squad_focus and not focus.counter_ok(sid, threat):
		return false
	# ── «ЗАЩИТА» В КОНТРАТАКУ НЕ ХОДИТ (ТЗ 03.11.2026, п. 3) ─────────────
	# Удар по идущему или обстрел поднимал весь отряд прямым приказом на
	# обидчика (стирал разметку, переносил стену). В [S] отряд монолитен:
	# отвечает только задетый и только тому, кого достаёт (Unit.take_damage)
	if _Opt.hold_monolith:
		for m0 in (sq["members"] as Array):
			if m0 != null and is_instance_valid(m0) and not (m0 as Unit).is_dead():
				if (m0 as Unit)._stance_holds_ground():
					return false
				break
	sq["counter_ms"] = now
	# Отряд идёт в бой — прежняя разметка строя больше не действует, иначе
	# смыкание рядов начнёт растаскивать бойцов обратно на старые места
	sq["slots"] = []
	var sent := 0
	for m in squad_members(sid):
		var u := m as Unit
		if u == null or u.is_dead() or not u.is_combatant():
			continue
		# БОЙЦЫ, КОТОРЫХ ИГРОК ПРЯМО СЕЙЧАС ВЫВОДИТ ИЗ БОЯ, В КОНТРАТАКУ НЕ ИДУТ.
		# Иначе один обстрелянный сосед за пределами дальности удара дёргал
		# command_attack на ВЕСЬ отряд — и бойцы, только что получившие приказ
		# отойти, разворачивались обратно, даже не добежав до точки (см. Unit._disengaging)
		if u.get("_disengaging"):
			continue
		# БОЙЦЫ ПОД ЗАМКОМ ПРИКАЗА ИГРОКА В КОНТРАТАКУ НЕ ИДУТ (приоритет №1
		# против №3, см. Unit.target_lock). Контратака — СТИХИЙНЫЙ ответ на
		# обстрел, и она зовёт command_attack(forced=true), то есть перезаписала бы
		# _atk_pending и увела отряд с указанной игроком цели на случайного стрелка
		if bool(u.get("target_lock")):
			continue
		# ── И ПОД СВЕЖИМ ПРИКАЗОМ ХОДА ИГРОКА ТОЖЕ (лог .exe 14.11.2026) ──────
		# Замок хода (FORCED_MOVE_SEC) глушил ответ у САМОГО задетого бойца, но
		# не у соседей: один упёршийся или обстрелянный боец звал контратаку на
		# весь отряд, и ПКМ «иди» тонул у 50-60 бойцов разом («attack_over_move»
		# 57/59/52 бойцов за кадр, всего 50 сбросов за партию). Задетый отвечает
		# сам (Unit.take_damage), остальные доходят свой приказ
		if u.faction == Constants.FACTION_PLAYER \
				and u.player_order_active():
			continue
		# ── УЖЕ ИДУЩЕГО В КОНТРАТАКУ НЕ ДЁРГАЕМ (ТЗ 13.10.2026,
		# qa_forest_wall_navigation A) ────────────────────────────────────────
		# Отряд под обстрелом двух отрядов лучников из-за лесной стены получал
		# command_attack на ПОСЛЕДНЕГО стрелка каждые COUNTER_CHARGE_COOLDOWN_MS:
		# новая цель — новая дорога обхода — шаг в другую сторону; 108 из 120
		# бойцов меняли направление на обратное по три и больше раз в секунду
		# (по явному приказу ИИ на тот же отряд — 2). Боец, уже бегущий с
		# принудительной живой целью из того же вражеского отряда (или той же
		# стороны, если отряда нет), свой приказ исполняет; переиздаётся он
		# стоящим и идущим маршем
		# Пеший за ударившим всадником не гонится: отвечает тот, до кого всадник
		# дошёл (ТЗ 19.12.2026, foot_no_chase_cav; см. Unit._check_auto_aggro)
		if _Opt.foot_no_chase_cav and u.faction == Constants.FACTION_PLAYER and threat is Unit and (threat as Unit).is_cavalry() and not u.is_cavalry() and not u.ranged_kind() and u.global_position.distance_to(threat.global_position) > Unit.FOOT_CAV_STEP + u.attack_range:
			continue
		if u.state == Unit.State.ATTACKING and bool(u.get("_attack_is_forced")):
			var cur = u.attack_target
			if cur != null and is_instance_valid(cur) and cur is Unit and not (cur as Unit).is_dead():
				var same: bool = (threat is Unit) and ((cur as Unit).squad_id == (threat as Unit).squad_id 					or ((cur as Unit).squad_id <= 0 and (cur as Unit).faction == (threat as Unit).faction))
				if same:
					sent += 1
					continue
		# МАРШ ПЕРЕЖИВАЕТ КОНТРАТАКУ, ЕСЛИ ОН БЫЛ. command_attack(forced=true)
		# сам гасит _march_pending (это прямой приказ игрока/ИИ, march-перехват
		# так не делает — см. Unit.command_attack) — здесь же контратака СТИХИЙНАЯ,
		# ответ на обстрел, а не решение бросить исходную цель похода. Без
		# восстановления идущий отряд, огрызнувшийся на слабый заслон с
		# нестыковкой дальности оружия, выбивал заслон и НАВСЕГДА замирал на
		# месте стычки вместо того, чтобы продолжить путь (qa_aggro, тест C2)
		var was_pending: bool = bool(u.get("_march_pending"))
		var mt: Vector3 = u.get("_march_target")
		var ms: bool = bool(u.get("_march_slow"))
		var mf: Vector3 = u.get("_march_face")
		var cc0: String = probes.ctx      # метка источника зонду (в .exe стек пуст)
		probes.ctx = "counter_charge"
		u.command_attack(threat, true, true)
		probes.ctx = cc0
		if was_pending:
			u.set("_march_pending", true)
			u.set("_march_target", mt)
			u.set("_march_slow", ms)
			u.set("_march_face", mf)
		sent += 1
	return sent > 0

## Тип отряда ("spearman"/"archer"/"warrior"/"worker")
func squad_type(squad_id: int) -> String:
	if not squads.has(squad_id):
		return ""
	return String(squads[squad_id]["type"])

## ── ОХРАНА КРЕПОСТИ (15.09.2026) ────────────────────────────────────────────
## Отряд с этой отметкой ведёт scripts/ai/HomeGuard.gd, а не общий цикл
## EnemyAI: тот его не подбирает в свои роли (см. EnemyAI._regroup). Признак
## лежит в записи отряда и уезжает в слепок (SaveLoadManager) — после загрузки
## охрана усыновляется заново по нему
func squad_set_home_guard(sid: int, on: bool) -> void:
	if squads.has(sid):
		squads[sid]["home_guard"] = on

## Отряд — свои стрелки крыши постройки (Castle._roof_fill, ручка roof_upgrade)
func squad_is_roof(sid: int) -> bool:
	if sid <= 0:
		return false
	var sq: Variant = squads.get(sid)
	return sq != null and (sq as Dictionary).has("roof_cap")

func squad_is_home_guard(sid: int) -> bool:
	var rec: Variant = squads.get(sid)
	if rec == null:
		return false
	var v: Variant = (rec as Dictionary).get("home_guard")
	return v != null and bool(v)

# ─────────────────────────────────────────────────────────────────────────────
# СПЕЦ-СПОСОБНОСТИ ОТРЯДА (колонка D древа кузницы)
#
# Способность открывается В ДВА ЭТАПА, и это принципиально:
#   1. Кузница исследует узел ряда D за ресурсы и время — с этого момента
#      способность в принципе доступна ФРАКЦИИ (researched[faction][id]).
#   2. Каждый отряд докупает её СЕБЕ за золото (squad_unlock_cost). Даром и
#      всем сразу она не раздаётся — иначе одно исследование мгновенно
#      усиливало бы всю армию, включая ещё не набранные отряды.
#
# Отметка живёт в самом отряде (squads[sid]["abilities"]), поэтому гибель
# отряда её и уносит: новый набор платит заново.
# ─────────────────────────────────────────────────────────────────────────────

## Куплена ли способность ЭТИМ отрядом
## ── ИССЛЕДОВАНО В КУЗНИЦЕ = ЕСТЬ У ВСЕХ ОТРЯДОВ ЭТОГО РОДА ────────────────
## Заказ владельца (10.09.2026): «спец-бонус открывается сразу для всех юнитов
## соответствующего типа, повторную оплату убрать». Прежде способность
## считалась своей ТОЛЬКО после покупки её этим отрядом (словарь `abilities`),
## и панель показывала кнопку «купить» у каждого нового отряда. Теперь право
## даёт САМО ИССЛЕДОВАНИЕ, а словарь остался: по нему читаются старые
## сохранения и он же годится для будущих «личных» способностей
func squad_has_ability(sid: int, node_id: String) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	# ПРАВИЛО 13: умолчание get() вычисляется всегда — {} на каждый вызов из
	# такта стрелка (FPS-аудит 05.11.2026: squad_volley_mode на каждый выстрел)
	var ab: Variant = sq.get("abilities")
	if ab != null and bool((ab as Dictionary).get(node_id, false)):
		return true
	var node: Dictionary = _Forge.get_node(node_id)
	if node.is_empty() or String(sq.get("type", "")) != String(node.get("unit", "")):
		return false
	return is_researched(int(sq.get("faction", Constants.FACTION_PLAYER)), node_id)

## Все купленные отрядом способности (копия — список наружу не редактируется)
func squad_abilities(sid: int) -> Array:
	if sid <= 0 or not squads.has(sid):
		return []
	return (squads[sid].get("abilities", {}) as Dictionary).keys()

## Почему отряд НЕ может купить способность прямо сейчас — строка причины
## ("" = может). Отдельно от bool-версии по той же причине, что и
## research_blockers: кнопке в панели отряда нужно объяснение, а не серый вид.
func squad_ability_blocker(sid: int, node_id: String) -> String:
	if sid <= 0 or not squads.has(sid):
		return "Отряда нет"
	var node: Dictionary = _Forge.get_node(node_id)
	if node.is_empty() or not bool(node.get("is_unit_ability", false)):
		return "Это не способность отряда"
	var sq: Dictionary = squads[sid]
	if String(sq.get("type", "")) != String(node.get("unit", "")):
		return "Способность другого рода войск"
	if squad_has_ability(sid, node_id):
		return "Уже куплена этим отрядом"
	if not is_researched(int(sq.get("faction", Constants.FACTION_PLAYER)), node_id):
		return "Не исследовано в Кузнице"
	var cost: float = _Forge.squad_unlock_cost(node)
	if ResourceManager.get_amount(int(sq.get("faction", Constants.FACTION_PLAYER)),
			Constants.RESOURCE_GOLD) < cost:
		return "Не хватает золота: %d" % int(cost)
	return ""

func squad_can_buy_ability(sid: int, node_id: String) -> bool:
	return squad_ability_blocker(sid, node_id).is_empty()

## Купить способность ЭТОМУ отряду за золото. false — нельзя (причину скажет
## squad_ability_blocker). Золото списывается здесь же, отката нет: способность
## выдаётся в том же вызове.
func squad_buy_ability(sid: int, node_id: String) -> bool:
	if not squad_can_buy_ability(sid, node_id):
		return false
	var sq: Dictionary = squads[sid]
	var f: int = int(sq.get("faction", Constants.FACTION_PLAYER))
	var node: Dictionary = _Forge.get_node(node_id)
	var cost: float = _Forge.squad_unlock_cost(node)
	if cost > 0.0 and not ResourceManager.spend(f, {Constants.RESOURCE_GOLD: cost}):
		return false
	if not sq.has("abilities"):
		sq["abilities"] = {}
	(sq["abilities"] as Dictionary)[node_id] = true
	return true

# ═════════════════════════════════════════════════════════════════════════════
# ЗАЛПОВЫЙ ОГОНЬ ЛУЧНИКОВ
# ═════════════════════════════════════════════════════════════════════════════
# ЧТО ЭТО. Купленная и ВКЛЮЧЁННАЯ способность (forge_config archer_1d, toggle):
# отряд перестаёт стрелять вразнобой по мере перезарядки и бьёт РАЗОМ, кучно, в
# центр масс вражеского строя.
#
# ПОЧЕМУ ЭТО СЧИТАЕТ ОТРЯД, А НЕ БОЕЦ. Синхронность по определению не может быть
# решением одиночки: каждому лучнику надо знать, готовы ли остальные, и это
# ровно тот же случай, что коридор и разметка линии — один ответ на отряд,
# розданный вниз. Боец только СПРАШИВАЕТ (Archer._may_strike_now).
#
# ── ПОЧЕМУ ОКНО, А НЕ ОДИН КАДР ─────────────────────────────────────────────
# Обход армии дробится по кадрам (perf_config.shards_for): на большой армии
# конкретный лучник опрашивается раз в два-три кадра. Признак «залп, огонь!»,
# живущий один кадр, застал бы треть отряда, и «одновременный залп» развалился
# бы на три очереди. Поэтому открывается ОКНО в VOLLEY_WINDOW_MS — заведомо
# длиннее самого редкого опроса и заведомо короче паузы между залпами.
const VOLLEY_WINDOW_MS := 200
## Пауза между залпами. Сверх неё лучник всё равно ждёт СВОЮ перезарядку —
## залп не ускоряет стрельбу, он её синхронизирует
const VOLLEY_COOLDOWN_MS := 900
## Какой доли живого состава хватает, чтобы дать команду. Не «всем»: один
## отставший, которому цель не по дальности, стопорил бы отряд навсегда
## 0.7, а не «все»: один отставший, которому цель не по дальности, стопорил бы
## отряд навсегда. И не 0.5 — при половине залп выходит жидким: тот, кто не
## успел, стреляет уже следующим залпом, а не в этом
const VOLLEY_READY_FRACTION := 0.7
## ── ЗАЛП ОБЯЗАН СОСТОЯТЬСЯ, ДАЖЕ ЕСЛИ «ГОТОВЫХ» НЕ НАБРАЛОСЬ ─────────────
## ЖАЛОБА ВЛАДЕЛЬЦА (спринт 15): «улучшение залпа сейчас БЛОКИРУЕТ стрельбу —
## лучники должны регулярно выпускать тучу стрел». Так и было, и запирал отряд
## не сам залп, а порог готовности: пока окно закрыто, стрелок не бьёт вовсе
## (Archer._may_strike_now), а окно открывалось только при доле готовых от
## ЧИСЛА ЖИВЫХ. В бою половина отряда цели в дальности не имеет никогда —
## стоит во втором ряду, добивает разбежавшихся, только что потеряла цель, —
## и доля 0.7 от всего состава не набиралась ни разу. Отряд с купленной
## способностью молчал всю партию.
##
## Лечение из двух половин, и нужны обе:
##   • доля считается от тех, кому ЕСТЬ В КОГО стрелять, а не от всех живых;
##   • и есть потолок ожидания: отряд, у которого готовые есть, а доля всё не
##     набирается, стреляет по истечении VOLLEY_FORCE_MS в любом случае.
## Второе — гарантия «регулярно», а не подпорка: без неё достаточно одного
## вечно неготового стрелка, чтобы залп не случился никогда.
const VOLLEY_FORCE_MS := 2500
const VOLLEY_HARD_MS := 3000
var volley_hard_opens: int = 0

## Включён ли режим у отряда (куплен и не выключен игроком)
## ── РЕЖИМ ВКЛЮЧЁН ПО УМОЛЧАНИЮ (заказ владельца 10.09.2026) ──────────────
## «Бонус сразу активен, горит жёлтая рамка на иконке; можно выключить
## вручную». Раньше умолчанием было ВЫКЛЮЧЕНО, и залп лучников после
## исследования приходилось включать каждому отряду руками. Отсутствие ключа
## означает «игрок не трогал» — то есть включено; выключение пишет false
func squad_ability_on(sid: int, node_id: String) -> bool:
	if not squad_has_ability(sid, node_id):
		return false
	var d: Variant = squads[sid].get("ability_on")   # правило 13
	if d == null or not (d as Dictionary).has(node_id):
		return true
	return bool((d as Dictionary)[node_id])

## Включить/выключить купленный режим. Некупленный не включается
func squad_set_ability(sid: int, node_id: String, on: bool) -> bool:
	if sid <= 0 or not squads.has(sid) or not squad_has_ability(sid, node_id):
		return false
	# Сетевой клиент: тумблер исполняет хост; у себя — тоже (кнопка показывает выбор)
	if _Opt.net_guard:
		net_cmd("abil", {"sid": sid, "id": node_id, "on": on})
	var sq: Dictionary = squads[sid]
	if not sq.has("ability_on"):
		sq["ability_on"] = {}
	(sq["ability_on"] as Dictionary)[node_id] = on
	_volley_mode_cache.erase(sid)
	if not on:
		# Открытое окно закрываем сразу: иначе выключенный режим успел бы
		# отстреляться ещё раз уже после нажатия
		sq["volley_until"] = 0
	return true

# ═════════════════════════════════════════════════════════════════════════════
# СНАЙПЕРСКИЙ ВЫСТРЕЛ (ТЗ 14.09.2026, forge_config archer_2d / archer_3d)
# ═════════════════════════════════════════════════════════════════════════════
# Снайперы — первые N бойцов состава отряда (порядковый номер в members):
# выбыл один — снайпером становится следующий, число держится само. Цели
# между снайперами делятся «заявкой» на срок SNIPE_CLAIM_MS: трое не шлют три
# стрелы в одного убегающего, пока рядом бежит другой
## Сколько снайперов положено отряду: 0 — способность не изучена
func squad_snipers(sid: int) -> int:
	if sid <= 0 or not squads.has(sid):
		return 0
	if not squad_ability_on(sid, "archer_2d"):
		return 0
	var f: int = int(squads[sid].get("faction", Constants.FACTION_PLAYER))
	return _UCfg.SNIPE_SQUAD_BASE + int(round(unit_bonus(f, "archer", "bonus_snipers")))

## Забрать цель под себя (id узла → срок). Словарь живёт в записи отряда
func snipe_claim(sid: int, target: Node) -> void:
	if sid <= 0 or not squads.has(sid) or target == null:
		return
	var sq: Dictionary = squads[sid]
	var raw: Variant = sq.get("snipe_claims")
	var claims: Dictionary
	if raw == null:
		claims = {}
		sq["snipe_claims"] = claims
	else:
		claims = raw
	claims[target.get_instance_id()] = Unit.game_ms() + _UCfg.SNIPE_CLAIM_MS

## Занята ли цель другим снайпером отряда прямо сейчас
func snipe_claimed(sid: int, target: Node) -> bool:
	if sid <= 0 or not squads.has(sid) or target == null:
		return false
	var raw: Variant = squads[sid].get("snipe_claims")
	if raw == null:
		return false
	var until: Variant = (raw as Dictionary).get(target.get_instance_id())
	return until != null and Unit.game_ms() < int(until)

## Идёт ли ПРЯМО СЕЙЧАС окно залпа. Спрашивает лучник перед выстрелом
## Отряд стреляет по готовности, хотя залп включён: редкий строй или цель в
## дальности почти ни у кого (считает _sweep_volleys)
func squad_volley_free(sid: int) -> bool:
	var sq: Variant = squads.get(sid)
	return sq != null and bool((sq as Dictionary).get("volley_free", false))

## Ожидаемый момент ближайшего залпа отряда не раньше after_ms (игровые мс) по
## последнему залпу и его периоду; -1 — залпов ещё не было
func squad_volley_eta(sid: int, after_ms: int) -> int:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return -1
	var sq: Dictionary = sqv
	var last: int = int(sq.get("volley_last", 0))
	var per: int = int(sq.get("volley_period", 0))
	if last <= 0 or per <= 0:
		return -1
	var k: int = maxi(int(ceil(float(after_ms - last) / float(per))), 1)
	return last + k * per

## Был ли у отряда залп за последние ms (игровые): терпение стрелка работает
## только в идущей перестрелке, первый залп отряд собирает целиком
func squad_volley_recent(sid: int, ms: int) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	var last: int = int((sqv as Dictionary).get("volley_last", 0))
	return last > 0 and Unit.game_ms() - last < ms

func squad_volley_open(sid: int) -> bool:
	if not squads.has(sid):
		return false
	return Unit.game_ms() < int((squads[sid] as Dictionary).get("volley_until", 0))

## Точка, в которую бьёт текущий залп (центр масс цели)
func squad_volley_aim(sid: int) -> Vector3:
	if not squads.has(sid):
		return Vector3.ZERO
	return (squads[sid] as Dictionary).get("volley_aim", Vector3.ZERO)

## Радиус вражеского строя, по которому размазывается «туча» (см. Archer)
func squad_volley_spread(sid: int) -> float:
	if not squads.has(sid):
		return 0.0
	return float((squads[sid] as Dictionary).get("volley_spread", 0.0))

## Есть ли у отряда ВКЛЮЧЁННЫЙ залп — по конфигу, без имени способности в коде
## Кэш на физкадр по отряду (FPS-аудит 05.11.2026): режим залпа спрашивает
## каждый стрелок на каждом такте боя и на каждый выстрел (`Archer._may_strike_now`),
## а ответ — три словарных чтения и обход древа кузницы. Сброс — сменой
## кадра и переключением режима (`squad_set_ability`)
var _volley_mode_cache: Dictionary = {}
var _volley_mode_frame: int = -1

func squad_volley_mode(sid: int) -> bool:
	if not squads.has(sid):
		return false
	var f: int = Engine.get_physics_frames()
	if f != _volley_mode_frame:
		_volley_mode_cache.clear()
		_volley_mode_frame = f
	var got: Variant = _volley_mode_cache.get(sid)
	if got != null:
		return bool(got)
	var node: Dictionary = _Forge.toggle_ability_of(squad_type(sid))
	var on: bool = false if node.is_empty() else squad_ability_on(sid, String(node.get("id", "")))
	_volley_mode_cache[sid] = on
	return on

## Приказ игрока стрелкам (спринт 20): окно залпа открывается СРАЗУ — готовые
## стреляют на своём тике, а не ждут такта залпов и его порога
var volley_primes: int = 0

## ═══════════════════════════════════════════════════════════════════════════
## ЦЕНТРОВОЙ НОД ОТРЯДА (SQUAD RADAR) — ОДИН СКАН НА ОТРЯД, ДВЕ ФАЗЫ
## ═══════════════════════════════════════════════════════════════════════════
## Заказ владельца (13.09.2026): скан целей переносится с бойца на отряд,
## ровно 2 раза в секунду, радиус обнаружения 25 м при дальности лука 20 м;
## засёк на 21-25 м — отряд разворачивается и ЖДЁТ (`TARGET_LOCKED`), враг
## пересёк 20 м — залп всем отрядом в тот же кадр.
##
## ПОЧЕМУ ЭТО СВОД, А НЕ УЗЕЛ-НА-ОТРЯД. Сто отрядов узлами — это сто входов
## из движка в GDScript каждый кадр ради одного таймера; ровно от этого в
## проекте уже отказались у торчащих стрел (`_sweep_stuck_arrows`) и у тел
## павших. Состояние «нода» живёт в записи отряда, а обходит их один свод —
## снаружи это тот же центровой нод, только без платы за нотификацию.
##
## РАДИУС ОБНАРУЖЕНИЯ ВЫВОДИТСЯ, А НЕ СТОИТ ЧИСЛОМ: дальность лука растёт от
## кузницы (см. `STATS.archer.attack_range_cap`), и вписанные в код 25 м
## означали бы, что у прокачанного отряда упреждение исчезло, а у
## подрезанного — стало вдвое больше дальности. Упреждение — это НАДБАВКА.
const RADAR_INTERVAL_MS := 500          # ровно 2 Гц (прямой заказ)
const RADAR_MARGIN := 5.0               # 25 м при луке 20 м
const RADAR_IDLE := 0
const RADAR_LOCKED := 1
const RADAR_FIRE := 2
const RADAR_MARCH := 3   # цель видна, но отряд идёт по приказу — огня нет (ТЗ 14.09.2026)
## Счётчики для бенчмарка: сколько сканов сделал свод и сколько залпов открыл
var radar_scans: int = 0
var radar_fires: int = 0

## ═══════════════════════════════════════════════════════════════════════════
## ЭЛИТА КРЕПОСТИ: ДО КАКОГО РАНГА ПРОКАЧАН НАЙМ МЕЧНИКОВ
## ═══════════════════════════════════════════════════════════════════════════
## Одно число на фракцию — «докуда открыто», а не список купленных узлов:
## ранги идут лестницей, и второй способ описать то же самое разошёлся бы с
## первым на первой же загрузке партии
signal keep_vet_changed(faction: int, level: int)

## ── СОБЫТИЯ ДЛЯ ИНТЕРФЕЙСА (ТЗ 28.10.2026, реактивный HUD) ──────────────────
## Исследование кузницы завершено (бонус уже накоплен). HUD по нему
## перерисовывает ОТКРЫТОЕ окно кузницы: раньше он ловил только опустевший
## research_id раз в кадр, а при очереди id менялся «a → b» в одном кадре —
## изученный узел так и стоял «в работе» до перезахода в окно
signal research_finished(faction: int, upgrade_id: String)
## Состав отряда реестра изменился (гибель, перевод, пополнение). HUD считал
## численность один раз при выделении — цифра «60» стояла весь бой
signal squad_members_changed(squad_id: int)

var keep_vet_level: Dictionary = {}

func keep_warrior_vet(faction: int) -> int:
	return int(keep_vet_level.get(faction, _UCfg.KEEP_WARRIOR_VET))

## Следующий доступный ранг (0 — потолок уже взят)
func keep_vet_next(faction: int) -> int:
	var nxt: int = keep_warrior_vet(faction) + 1
	if nxt > _UCfg.KEEP_WARRIOR_VET_MAX or not _UCfg.KEEP_VET_UPGRADES.has(nxt):
		return 0
	return nxt

## Цена следующего ранга в том же виде, в каком её принимает склад
func keep_vet_cost(faction: int) -> Dictionary:
	var nxt: int = keep_vet_next(faction)
	if nxt == 0:
		return {}
	var cfg: Dictionary = _UCfg.KEEP_VET_UPGRADES[nxt]
	# Нулевые статьи в словарь не кладутся: карточка цены рисует иконкой
	# каждую пару, и «0 дерева» читалось бы как лишняя строка
	var out: Dictionary = {}
	for pair in [[Constants.RESOURCE_WOOD, "cost_wood"],
			[Constants.RESOURCE_GOLD, "cost_gold"],
			[Constants.RESOURCE_STONE, "cost_stone"],
			[Constants.RESOURCE_FOOD, "cost_food"]]:
		var v: float = float(cfg.get(String(pair[1]), 0.0))
		if v > 0.0:
			out[pair[0]] = v
	return out

## Секунд исследования следующего ранга (0 — потолок)
func keep_vet_time(faction: int) -> float:
	var nxt: int = keep_vet_next(faction)
	if nxt == 0:
		return 0.0
	return float((_UCfg.KEEP_VET_UPGRADES[nxt] as Dictionary).get("time", 0.0))

## ── ИССЛЕДОВАНИЕ ИДЁТ ПО ВРЕМЕНИ, А НЕ МГНОВЕННО (заказ 13.09.2026) ──────
## Одна запись на фракцию: {"target": ранг, "left": секунд, "total": секунд}.
## Часы — секунды _process (как у кузницы), то есть на паузе стоят.
## Мгновенная покупка была настоящей причиной «синего флага у первых
## рыцарей»: три клика по «второму рыцарю» уводили ранг в IV
var keep_vet_research: Dictionary = {}

func keep_vet_researching(faction: int) -> bool:
	return keep_vet_research.has(faction)

## Доля выполненного 0..1 (0 — не идёт)
func keep_vet_progress(faction: int) -> float:
	var r: Variant = keep_vet_research.get(faction)
	if r == null:
		return 0.0
	var total: float = float((r as Dictionary).get("total", 0.0))
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - float((r as Dictionary).get("left", 0.0)) / total, 0.0, 1.0)

func keep_vet_research_left(faction: int) -> float:
	var r: Variant = keep_vet_research.get(faction)
	return 0.0 if r == null else float((r as Dictionary).get("left", 0.0))

## Ранг, который сейчас исследуется (0 — не идёт)
func keep_vet_research_target(faction: int) -> int:
	var r: Variant = keep_vet_research.get(faction)
	return 0 if r == null else int((r as Dictionary).get("target", 0))

## Запустить исследование следующего ранга. true — золото списано, часы пошли.
## Пока одно идёт, второе не берётся: ранги — лестница, а не очередь
func keep_vet_buy(faction: int, host: Node = null) -> bool:
	var nxt: int = keep_vet_next(faction)
	if nxt == 0 or keep_vet_researching(faction):
		return false
	# Общая очередь здания (ТЗ 17.12.2026, bld_queue_unified) — как у eco_buy
	if _Opt.bld_queue_unified:
		if host != null and is_instance_valid(host) and host is Building and (host as Building).bq_on():
			return (host as Building).bq_add("keep_vet")
		if not bq_locate(faction, "keep_vet").is_empty():
			return false
	var costs: Dictionary = keep_vet_cost(faction)
	if not ResourceManager.can_afford(faction, costs):
		return false
	ResourceManager.spend(faction, costs)
	var t: float = keep_vet_time(faction)
	keep_vet_research[faction] = {"target": nxt, "left": t, "total": t}
	if t <= 0.0:
		_keep_vet_finish(faction)
	return true

## Отмена идущего исследования ранга (ПКМ по кнопке, ТЗ 10.12.2026 п. 1):
## цена возвращается целиком — та, что была списана за ЭТОТ ранг (цена
## следующего ранга не изменилась: уровень растёт только по завершении)
func keep_vet_cancel(faction: int) -> bool:
	if _Opt.bld_queue_unified:
		var loc: Array = bq_locate(faction, "keep_vet")
		if not loc.is_empty():
			var okc: bool = (loc[0] as Building).cancel_order_at(int(loc[1]))
			emit_signal("keep_vet_changed", faction, keep_warrior_vet(faction))
			return okc
	var r: Variant = keep_vet_research.get(faction)
	if r == null:
		return false
	var target: int = int((r as Dictionary).get("target", 0))
	keep_vet_research.erase(faction)
	if _UCfg.KEEP_VET_UPGRADES.has(target):
		var cfg: Dictionary = _UCfg.KEEP_VET_UPGRADES[target]
		for pair in [[Constants.RESOURCE_WOOD, "cost_wood"],
				[Constants.RESOURCE_GOLD, "cost_gold"],
				[Constants.RESOURCE_STONE, "cost_stone"],
				[Constants.RESOURCE_FOOD, "cost_food"]]:
			var v: float = float(cfg.get(String(pair[1]), 0.0))
			if v > 0.0:
				ResourceManager.add_resource(faction, int(pair[0]), v)
	emit_signal("keep_vet_changed", faction, keep_warrior_vet(faction))
	return true

## Запуск уже ОПЛАЧЕННОГО ранга (общая очередь здания, bld_queue_unified)
func keep_vet_start_paid(faction: int) -> bool:
	var nxt: int = keep_vet_next(faction)
	if nxt == 0 or keep_vet_researching(faction):
		return false
	var t: float = keep_vet_time(faction)
	keep_vet_research[faction] = {"target": nxt, "left": t, "total": t}
	if t <= 0.0:
		_keep_vet_finish(faction)
	emit_signal("keep_vet_changed", faction, keep_warrior_vet(faction))
	return true

func _keep_vet_finish(faction: int) -> void:
	var r: Variant = keep_vet_research.get(faction)
	if r == null:
		return
	var target: int = int((r as Dictionary).get("target", 0))
	keep_vet_research.erase(faction)
	if target > keep_warrior_vet(faction):
		keep_vet_level[faction] = target
	emit_signal("keep_vet_changed", faction, keep_warrior_vet(faction))

## Такт часов исследования. Публичный, чтобы стенд мог «промотать» минуту
## одним вызовом, не ожидая её по стенным часам (правило 12)
func keep_vet_tick(delta: float) -> void:
	if keep_vet_research.is_empty():
		return
	for f in keep_vet_research.keys():
		var r: Dictionary = keep_vet_research[f]
		r["left"] = float(r["left"]) - delta
		if float(r["left"]) <= 0.0:
			_keep_vet_finish(int(f))
			_UpNotifyGM.done(int(f), "castle")

## ═══════════════════════════════════════════════════════════════════════════
## ТРЁХТОЧЕЧНЫЙ РЛС ОТРЯДА НА МАРШЕ (заказ владельца, 13.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Проверка заслона на марше (`Unit` — метка скана `blocker_reach`) идёт у
## КАЖДОГО идущего раз в AGGRO_INTERVAL_HOT. Заказ: заменить её двухфазной
## схемой — отряд щупает фронт раз в 2-3 с из трёх точек, и пока там пусто,
## личный скан не зовёт никто.
##
## ТРИ ТОЧКИ, А НЕ ДВЕ (уточнение заказа): растянутый отряд широк, и помеха
## ровно по центру строя между двумя угловыми лучами пролезает. Точки —
## левый фланг, центр, правый фланг; берутся ПРОЕКЦИЕЙ мест бойцов на ось,
## поперечную курсу, то есть работают при любой ширине и любом повороте.
##
## ЩУП — ДИСК, А НЕ ЛУЧ. Луч в проекте пускать нечем: физтел у бойцов нет
## (`collision_mask` = 0), и «трассировка» обернулась бы своим перебором
## сетки, то есть тем же сканом. Диск радиусом MARCH_RADAR_RANGE вокруг точки
## ещё и надёжнее: он не может пропустить помеху, стоящую чуть в стороне.
## ПЕРИОД УДВОЕН ПОСЛЕ ПРИЁМКИ (заказ 13.09.2026: «снизь частоту с 2.5 до
## 4-5 с»). Ценой этому — запаздывание касательного перехвата на один щуп:
## замер qa_infantry_radar блок E меряет его прямо (первый контакт на ходу)
const MARCH_RADAR_SEC := 5.0            # было 2.5; заказ: 4.0-5.0 с
const MARCH_RADAR_RANGE := 10.0         # заказ: дальний РЛС 10 м
const MARCH_RADAR_CONTACT := 4.0        # заказ: ближний контакт 3-5 м
const MARCH_RADAR_CLEAR := 0
const MARCH_RADAR_OBSTACLE := 1
## Счётчики для бенчмарка
var march_radar_scans: int = 0

func _sweep_march_radar() -> void:
	if not _Opt.march_radar:
		return
	var now: int = Unit.game_ms()
	var step: int = int(MARCH_RADAR_SEC * 1000.0)
	for key in squads.keys():
		var sid: int = int(key)
		var sq: Dictionary = squads[key]
		var due: Variant = sq.get("mradar_next")
		if due == null:
			# Фазы отрядов разведены по номеру — иначе сто отрядов щупают
			# фронт в один и тот же кадр и горб съезжает, а не исчезает
			sq["mradar_next"] = now + (sid * 53) % step
			continue
		if now < int(due):
			continue
		sq["mradar_next"] = _deadline_next(int(due), now, step, sid, 0)
		_march_radar_scan(sid, sq)

## Три точки фронта: левый фланг, центр, правый фланг
func _march_radar_points(sq: Dictionary, course: Vector3) -> Array:
	var side := Vector3(-course.z, 0.0, course.x)
	var lo: float = INF
	var hi: float = -INF
	var lo_p := Vector3.ZERO
	var hi_p := Vector3.ZERO
	var acc := Vector3.ZERO
	var n := 0
	for m in sq.get("members", []):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var t: float = p.x * side.x + p.z * side.z
		if t < lo:
			lo = t
			lo_p = p
		if t > hi:
			hi = t
			hi_p = p
		acc += p
		n += 1
	if n == 0:
		return []
	# Центр — СРЕДНЕЕ мест, а не медиана: здесь это щуп, а не точка приказа,
	# и расколотому отряду среднее между кучами тоже полезно прощупать
	return [lo_p, acc / float(n), hi_p]

func _march_radar_scan(sid: int, sq: Dictionary) -> void:
	# Щупаем только ИДУЩИЙ отряд: стоящему заслон на марше не грозит, а его
	# округу и так стережёт коридорный ответ `_clear_enemy`
	var course: Vector3 = squad_course(sid)
	var moving := false
	for m in sq.get("members", []):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and not u.is_dead() and u.state == Unit.State.MOVING:
			moving = true
			break
	if not moving:
		sq["mradar_phase"] = MARCH_RADAR_OBSTACLE   # не наше дело — старый путь
		return
	if course.length_squared() < 1e-4:
		course = Vector3(0.0, 0.0, -1.0)
	course = course.normalized()
	var pts: Array = _march_radar_points(sq, course)
	if pts.is_empty():
		sq["mradar_phase"] = MARCH_RADAR_OBSTACLE
		return
	var fac: int = int(sq.get("faction", 0))
	var best: float = INF
	for p in pts:
		var pp: Vector3 = p
		march_radar_scans += 1
		for f in Constants.other_factions(fac):
			var cand = army.nearest_of_side(pp.x, pp.z, int(f), MARCH_RADAR_RANGE)
			if cand == null or not is_instance_valid(cand):
				continue
			var cu := cand as Unit
			if cu == null or cu.is_dead():
				continue
			var q: Vector3 = cu.position if cu._local_xform else cu.global_position
			var d: float = Vector2(q.x - pp.x, q.z - pp.z).length()
			if d < best:
				best = d
	sq["mradar_dist"] = best
	# ── ФАЗА 2 ВЗВОДИТСЯ ЗАРАНЕЕ, А НЕ ПО ФАКТУ КОНТАКТА ──────────────────
	# Между щупами проходит MARCH_RADAR_SEC, и за это время отряд успевает
	# пройти несколько метров. Поэтому в фазу 2 переходим, когда помеха
	# ближе «контакта плюс путь до следующего щупа»: иначе помеха, замеченная
	# на 6 м, была бы пропущена до самого упора телом
	var lead: float = MARCH_RADAR_CONTACT + MARCH_RADAR_SEC * 3.0
	sq["mradar_phase"] = MARCH_RADAR_OBSTACLE if best <= lead else MARCH_RADAR_CLEAR

## Пусто ли впереди у отряда по данным РЛС. false — старый путь (в том числе
## у бойца без отряда и пока РЛС ни разу не щупал)
func squad_march_clear(sid: int) -> bool:
	if not _Opt.march_radar or sid <= 0:
		return false
	var raw: Variant = squads.get(sid)
	if raw == null:
		return false
	return int((raw as Dictionary).get("mradar_phase", MARCH_RADAR_OBSTACLE)) \
		== MARCH_RADAR_CLEAR

## Свод центровых нодов. Зовётся из _physics_process рядом с тактом залпов
## ── СТРЕЛКОВЫЕ ОТРЯДЫ — КЭШ СПИСКА (BigStand-5, этап 2) ─────────────────
## Обходы радара и залпа шли по squads.keys() (копия ключей в новый массив
## на каждый кадр) и сравнивали строку типа у всех ста отрядов ради полутора
## десятков стрелковых: 0.2-0.3 мс кадра на пустом месте. Список стрелковых
## отрядов пересобирается только при смене состава реестра (squads_version —
## растёт в new_squad и _disband_squad)
var _archer_sids: Array = []
var _archer_sids_ver: int = -1
var squads_version: int = 0

func _archer_squads() -> Array:
	if _archer_sids_ver != squads_version:
		_archer_sids_ver = squads_version
		_archer_sids.clear()
		for sid in squads:
			var sq: Dictionary = squads[sid]
			if String(sq.get("type", "")) == "archer":
				_archer_sids.append(int(sid))
	return _archer_sids

func _sweep_squad_radar() -> void:
	if not _Opt.squad_radar:
		return
	var now: int = Unit.game_ms()
	for sid in _archer_squads():
		var sqv: Variant = squads.get(sid)
		if sqv == null:
			continue
		var sq: Dictionary = sqv
		# Дешёвый отсев ПО ТИПУ до всего прочего — тот же приём, что у такта
		# залпов: у пехоты и рабочих упреждающего радиуса нет
		var due: Variant = sq.get("radar_next")
		if due == null:
			# ФАЗЫ ОТРЯДОВ РАЗВЕДЕНЫ ПО НОМЕРУ: сто отрядов, заведённых одним
			# кадром, иначе сканируют в один и тот же кадр — горб просто
			# съезжает, а не исчезает (та же грабля, что у фаз анимации)
			sq["radar_next"] = now + (sid * 37) % RADAR_INTERVAL_MS
			continue
		if now < int(due):
			continue
		sq["radar_next"] = _deadline_next(int(due), now, RADAR_INTERVAL_MS, sid, 0)
		_radar_scan(sid, sq)

func _radar_scan(sid: int, sq: Dictionary) -> void:
	# ── СКАНИРУЕТ ЗНАМЕНОСЕЦ ───────────────────────────────────────────────
	# Та же точка отсчёта, что у прежнего отрядного кэша и у поводка агро:
	# медиана у расколотого отряда садится в пустое поле между кучами, а
	# знаменосец — живое тело в середине строя (см. _squad_cached_enemy)
	var scout: Unit = _radar_scout(sid)
	if scout == null:
		sq["radar_foe"] = null
		sq["radar_phase"] = RADAR_IDLE
		return
	var detect: float = scout.attack_range + RADAR_MARGIN
	radar_scans += 1
	var foe: Node3D = scout.radar_scan(detect)
	var was: int = int(sq.get("radar_phase", RADAR_IDLE))
	if foe == null:
		sq["radar_foe"] = null
		sq["radar_phase"] = RADAR_IDLE
		return
	sq["radar_foe"] = foe
	# ── НА МАРШЕ РАДАР ТОЛЬКО СКАНИРУЕТ (ТЗ 14.09.2026, п. 10) ────────────
	# Приказ движения не перебивается: отряд с незаконченным маршем видит
	# врага в 25 м (radar_foe записан), но огня не открывает и не
	# разворачивается — стрельба включается, когда отряд ВСТАЛ в точке
	if scout.state == Unit.State.MOVING and scout._march_pending:
		sq["radar_phase"] = RADAR_MARCH
		return
	var sp: Vector3 = scout.position if scout._local_xform else scout.global_position
	var fu := foe as Unit
	var fp: Vector3 = fu.position if (fu != null and fu._local_xform) \
		else foe.global_position
	var d: float = Vector2(fp.x - sp.x, fp.z - sp.z).length()
	if d <= scout.fire_range_to(foe):
		sq["radar_phase"] = RADAR_FIRE
		# ЗАЛП ОТДАЁТСЯ НА ПЕРЕСЕЧЕНИИ ГРАНИЦЫ, А НЕ КАЖДЫЙ ТАКТ: повторная
		# раздача command_attack всем тридцати каждые полсекунды перетирала бы
		# личные цели, набранные боем, и стоила бы ровно того, что экономит.
		# НО ТЕХ, КТО ЦЕЛЬ ПОТЕРЯЛ, ДОБИРАТЬ ОБЯЗАТЕЛЬНО: жертва гибнет или
		# выходит из дальности, боец остаётся ни с чем, а сам он больше не
		# сканирует — это же и есть смысл центрового нода. Без добора отряд
		# после первого залпа замолкал: точка залпа считается по центру масс
		# ЦЕЛЕЙ, и без целей она вырождается в ноль (qa_volley D1)
		_radar_open_fire(sid, foe, was == RADAR_FIRE)
	else:
		sq["radar_phase"] = RADAR_LOCKED
		if was != RADAR_LOCKED:
			_radar_face(sid, foe)

## Кто ведёт скан за отряд: знаменосец, а если его нет — первый живой
func _radar_scout(sid: int) -> Unit:
	var b = squad_bearer(sid)
	if b != null and is_instance_valid(b):
		var bu := b as Unit
		if bu != null and not bu.is_dead():
			return bu
	var raw: Variant = squads.get(sid)
	if raw == null:
		return null
	var sq: Dictionary = raw
	# Состав читается НАПРЯМУЮ: squad_members() не читатель — он распускает
	# опустевший отряд прямо в геттере (см. разбор такта марша)
	for m in sq.get("members", []):
		if m != null and is_instance_valid(m):
			var u := m as Unit
			if u != null and not u.is_dead():
				return u
	return null

## Фаза 1: отряд развернулся на цель, но не стреляет
func _radar_face(sid: int, foe: Node3D) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	var fp: Vector3 = foe.global_position
	for m in sq.get("members", []):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.target_lock or (_Opt.retreat_squad_lock and u._disengaging):
			continue
		u.face_towards(fp)

## Фаза 2: враг пересёк дистанцию огня — залп всем отрядом В ЭТОТ ЖЕ КАДР
const RADAR_REACH_MARGIN := 1.0

func _radar_open_fire(sid: int, foe: Node3D, only_idle: bool = false) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	radar_fires += 1
	# ── ЦЕЛЬ ОДНА НА ОТРЯД, НО ЖЕРТВА У КАЖДОГО СВОЯ ──────────────────────
	# ПЕРВАЯ ВЕРСИЯ ДАВАЛА ВСЕМ ТРИДЦАТИ ОДНУ И ТУ ЖЕ МОДЕЛЬ, И ЭТО ЛОМАЛО
	# ЗАЛП: точка залпа считается по центру масс ЦЕЛЕЙ (squad_volley_point), а
	# когда цель у всех одна, туча схлопывается в неё — замер qa_volley D1/D5:
	# «залп (0,0), ранено 2 из 16» вместо накрытия чужого строя.
	# Жертву внутри вражеского отряда разбирает тот же squad_pick_member
	# («наименее обстрелянный»), которым её разбирает приказ игрока: один
	# способ выбирать жертву на все источники приказа, а не второй свой
	var foe_sq: int = 0
	var fu := foe as Unit
	if fu != null:
		foe_sq = fu.squad_id
	for m in sq.get("members", []):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		# Приказ игрока центровой нод не перебивает: замок цели — приоритет №1
		if u.target_lock:
			continue
		# ВЫХОД ИЗ БОЯ ПО ПРИКАЗУ ИГРОКА — ТОЖЕ (ТЗ 21.10.2026, письмо 4, п. 3):
		# догоняющий враг пересекал дистанцию огня, и радар раздавал атаку всему
		# отходящему отряду — qa_forced_retreat_in_combat A: 48 копейщиков из
		# 48 развернулись на пятой секунде отхода
		# ── ПОД [A] ЗАМОК КОМАНДИРСКОГО МАРША ОГОНЬ НЕ ГЛУШИТ (ТЗ 03.11.2026) ─
		# Каждый шаг командира (подход, возобновление) идёт как приказ игрока
		# (_move_lock 3 с, _disengaging): радар молчал по три секунды после
		# каждого — «лучники стоят вплотную и не стреляют». Выход ПКМ режим
		# [A] снимает (am_marching пуст), и тот гейт действует как прежде
		if _Opt.retreat_squad_lock and (u._disengaging or u.player_order_active()) \
				and not (_Opt.am_archer_hold_fire and am_marching.has(sid)):
			continue
		# Добор: трогаем только тех, у кого цели нет вовсе или она мертва
		if only_idle:
			var cur: Node3D = u.attack_target
			if cur != null and is_instance_valid(cur):
				var cu := cur as Unit
				if cu == null or not cu.is_dead():
					continue
		var victim: Node3D = foe
		if foe_sq != 0:
			victim = squad_pick_member(foe_sq, u.global_position, foe)
		# ── ПРИКАЗ ТОЛЬКО ТОМУ, КТО ДОСТАЁТ (аудит 6000, 09.11.2026) ─────────
		# Радар мерит дальность у РАЗВЕДЧИКА (первый ряд); задние ряды брали
		# цель и тем же тиком бросали её в _process_attack («нефорсированная
		# цель за дальностью — гнаться не буду»; стрелок рядами не
		# подтягивается, ТЗ 17.09.2026) — и так каждый такт радара: один
		# отряд в покое давал 20 приказов и 20 сбросов в секунду впустую. Не
		# достаёт до жертвы — пробуем цель разведчика, нет — пропуск до
		# следующего такта (отряд подойдёт — радар возьмёт)
		if not u.pursues_target():
			var up: Vector3 = u.position if u._local_xform else u.global_position
			var vp: Vector3 = victim.global_position
			# Запас RADAR_REACH_MARGIN (ТЗ 15.11.2026, ручка radar_reach_margin):
			# цель на самой кромке дальности стрелок брал по радару и тем же
			# тактом бросал в _process_attack, едва она сдвигалась на дециметр
			# (живой аудит: лучник ×28 смен+сбросов в минуту, DROP ×987/мин)
			var mg: float = RADAR_REACH_MARGIN if _Opt.radar_reach_margin else 0.0
			if Vector2(vp.x - up.x, vp.z - up.z).length() > u.fire_range_to(victim) - mg:
				if victim == foe:
					continue
				victim = foe
				vp = foe.global_position
				if Vector2(vp.x - up.x, vp.z - up.z).length() > u.fire_range_to(foe) - mg:
					continue
		u.command_attack(victim, false)
	# ── ОКНО ЗАЛПА ОТКРЫВАЕТСЯ ТОЛЬКО НА ПЕРЕХОДЕ ─────────────────────────
	# Праймить его на КАЖДОМ такте радара нельзя: пока окно открыто, такт
	# залпов пропускает отряд целиком (`now < volley_until` → continue) и не
	# успевает посчитать ТОЧКУ ЗАЛПА — она считается по центру масс целей
	# именно там. Отряд стрелял, но туча вырождалась в ноль (qa_volley D1).
	# На переходе окно нужно: готовые отстреляются на своём же тике, не
	# дожидаясь такта залпов (раз в VOLLEY_SWEEP_EVERY кадров)
	# ОКНО ЗАЛПА РАДАР НЕ ОТКРЫВАЕТ ВОВСЕ — ЭТО ДЕЛО ТАКТА ЗАЛПОВ.
	# Прайм отсюда пробовали и сняли: окно, открытое мимо `_sweep_volleys`,
	# уносит с собой и расчёт ТОЧКИ залпа (он живёт там же), а после такого
	# залпа отряд больше не набирал «готовых» и замолкал навсегда — замер
	# qa_volley: able=12, ready=0 на каждом такте. Такт залпов идёт раз в
	# VOLLEY_SWEEP_EVERY кадров, то есть открывает окно в пределах 50 мс
	# после того, как радар раздал цели: «мгновенно» от этого не страдает

## Есть ли у отряда живой центровой нод (иначе боец опрашивает по-старому)
func squad_radar_active(sid: int) -> bool:
	if not _Opt.squad_radar:
		return false
	var raw: Variant = squads.get(sid)
	if raw == null:
		return false
	return String((raw as Dictionary).get("type", "")) == "archer"

## Цель, по которой отряду РАЗРЕШЕНО стрелять. В фазе прицеливания ответ
## пустой намеренно: отряд смотрит на врага и ждёт, пока тот войдёт в дальность
func squad_radar_foe(sid: int) -> Node3D:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return null
	var sq: Dictionary = raw
	if int(sq.get("radar_phase", RADAR_IDLE)) != RADAR_FIRE:
		return null
	var n: Variant = sq.get("radar_foe")
	if n == null or not is_instance_valid(n):
		return null
	var u := n as Unit
	if u != null and u.is_dead():
		return null
	return n

func squad_radar_phase(sid: int) -> int:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return RADAR_IDLE
	return int((raw as Dictionary).get("radar_phase", RADAR_IDLE))

## СБРОС ПО КЛИКУ ИГРОКА: такт обнуляется, цель приказа становится целью
## отряда немедленно — ждать своего такта после явного приказа нельзя
func squad_radar_kick(sid: int, target: Node3D = null) -> void:
	if not _Opt.squad_radar:
		return
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	sq["radar_next"] = 0
	if target != null and is_instance_valid(target):
		sq["radar_foe"] = target
		sq["radar_phase"] = RADAR_FIRE

## target — по кому открыто окно (приказ игрока, цель крыши): точка залпа
## ставится ПО НЕМУ. Без этого окно, открытое приказом, стреляло в прежнюю
## volley_aim — точку, где стоял ПРОШЛЫЙ противник, то есть в его трупы
## («лучники стреляют по трупам», ТЗ 19.09.2026, Garrison Archers)
func squad_volley_prime(sid: int, target: Node3D = null) -> void:
	if sid <= 0 or not squads.has(sid):
		return
	if not squad_volley_mode(sid):
		return
	var sq: Dictionary = squads[sid]
	var now: int = Unit.game_ms()
	if target != null and is_instance_valid(target):
		var tu := target as Unit
		sq["volley_foe"] = tu.squad_id if tu != null else 0
		sq["volley_aim"] = target.global_position
		sq["volley_spread"] = _squad_spread_radius(tu.squad_id) if (tu != null and tu.squad_id > 0) else 0.0
	else:
		sq["volley_foe"] = 0
		sq["volley_aim"] = Vector3.ZERO
	if now < int(sq.get("volley_until", 0)):
		return
	sq["volley_until"] = now + VOLLEY_WINDOW_MS
	sq["volley_next"] = 0
	sq["volley_wait"] = 0
	volley_primes += 1
	tm_ability("volley", int(sq.get("faction", -1)))

## Отряд, по которому бьёт текущий залп (0 — одиночка, здание или нет точки)
func squad_volley_foe(sid: int) -> int:
	if not squads.has(sid):
		return 0
	return int((squads[sid] as Dictionary).get("volley_foe", 0))

## ТАКТ ЗАЛПОВ. Обходит только те отряды, у которых режим включён: у остальных
## это одна проверка словаря
const VOLLEY_SWEEP_EVERY := 3

func _sweep_volleys() -> void:
	var now: int = Unit.game_ms()
	for sid in _archer_squads():
		var sqv: Variant = squads.get(sid)
		if sqv == null:
			continue
		var sq: Dictionary = sqv
		# Дешёвый отсев ПО ТИПУ до разбора способности: у копейщиков, рабочих
		# и орды залпа нет, а toggle_ability_of + squad_ability_on на каждый
		# отряд в каждом кадре — это и была цена такта
		# ── ОТСЕВА ПО ПУСТОМУ СЛОВАРЮ БОЛЬШЕ НЕТ, И ЭТО БЫЛО «ЛУЧНИКИ СТОЯТ
		# И НЕ СТРЕЛЯЮТ» (спринт 16) ──────────────────────────────────────
		# Здесь стояло «ability_on пуст — отряду тут делать нечего». Но со
		# спринта 13 способность ВКЛЮЧЕНА ПО УМОЛЧАНИЮ: при отсутствии ключа
		# squad_ability_on отвечает «да», а ключ появляется только когда игрок
		# щёлкнул переключатель. Отряд с изученным залпом, которого никто не
		# трогал, жил в режиме залпа (стрелок ждёт окна — Archer._may_strike_now)
		# при том, что окно ему не открывал никто. Выключить залп руками —
		# «по готовности» — и стрельба возвращалась: ровно то, что видел
		# владелец. Решает один вопрос — squad_volley_mode: у отряда без
		# изученного узла он и так отвечает «нет» (см. squad_has_ability)
		if not squad_volley_mode(sid):
			continue
		if now < int(sq.get("volley_until", 0)):
			continue                      # окно ещё открыто — залп идёт
		if now < int(sq.get("volley_next", 0)):
			continue                      # пауза между залпами
		# ── КТО ГОТОВ ────────────────────────────────────────────────────────
		# Готов = перезарядился И держит живую цель в пределах дальности.
		# Заодно копим центр масс ЦЕЛЕЙ: он и есть точка залпа
		# Состав читается напрямую: squad_members() собирает новый массив
		# живых на каждый вызов (и распускает пустой отряд прямо в геттере)
		var men: Array = sq.get("members", [])
		if men.is_empty():
			continue
		var ready := 0
		var alive := 0
		# СКОЛЬКО ИХ ВООБЩЕ МОЖЕТ СТРЕЛЯТЬ СЕЙЧАС (живая цель в дальности,
		# независимо от перезарядки) — знаменатель доли готовности
		var able := 0
		var acc := Vector3.ZERO
		var n_aim := 0
		var foe_sid := 0
		for m in men:
			var u := m as Unit
			if u == null or not is_instance_valid(u) or u.is_dead():
				continue
			alive += 1
			# ЦЕЛЬ — ПОСТРОЙКА ТОЖЕ ЦЕЛЬ (ТЗ 19.09.2026): такт считал только
			# бойцов, и у отряда, бьющего по зданию, точка залпа не
			# обновлялась никогда — окно открывалось на ПРЕЖНЮЮ точку
			var at_raw = u.attack_target
			if at_raw == null or not is_instance_valid(at_raw):
				continue
			var t := at_raw as Unit
			var tb := at_raw as Building
			if t != null:
				if t.is_dead():
					continue
				if u.global_position.distance_to(t.global_position) > u.attack_range:
					continue
			elif tb != null:
				if tb.is_dead():
					continue
				if u.global_position.distance_to(tb.global_position) > u.attack_range + tb.ring_radius():
					continue
			else:
				continue
			able += 1
			if u._attack_timer > 0.0:
				continue
			ready += 1
			acc += (at_raw as Node3D).global_position
			n_aim += 1
			if foe_sid == 0 and t != null and t.squad_id > 0:
				foe_sid = t.squad_id
		# ── РЕДКИЙ СТРОЙ — ПО ГОТОВНОСТИ (ТЗ 15.11.2026) ──────────────────────
		# Отряд меньше min_men или с целью в дальности меньше чем у
		# min_able_frac живых залп не собирает: окно ему не открывается, стрелок
		# бьёт сам (Archer._may_strike_now читает признак)
		# Малая доля достающих — признак только УСТОЯВШИЙСЯ (force_partial_ms):
		# в первые мгновения боя цели берутся вразнобой, и «по готовности» с
		# первого такта рассыпало первый залп (qa_volley D1)
		var low_able: bool = able > 0 and float(able) < float(alive) * float(_UCfg.VOLLEY["min_able_frac"])
		if not low_able:
			sq.erase("volley_low_ms")
		elif sq.get("volley_low_ms") == null:
			sq["volley_low_ms"] = now
		var low_set: bool = low_able and now - int(sq.get("volley_low_ms", now)) >= int(_UCfg.VOLLEY["force_partial_ms"])
		var vfree: bool = _Opt.volley_patience and alive > 0 \
			and (alive < int(_UCfg.VOLLEY["min_men"]) or low_set)
		sq["volley_free"] = vfree
		if vfree:
			sq["volley_wait"] = 0
			continue
		if alive == 0 or n_aim == 0 or able == 0:
			continue
		# ── ПОРОГ СЧИТАЕТСЯ ОТ ТЕХ, КОМУ ЕСТЬ В КОГО СТРЕЛЯТЬ ────────────────
		# Разбор — у VOLLEY_FORCE_MS. Отдельно отмечаем МОМЕНТ, с которого отряд
		# ждёт залпа: по нему и работает потолок ожидания
		if int(sq.get("volley_wait", 0)) == 0:
			sq["volley_wait"] = now
		# Частичная дальность (цель у меньше чем VOLLEY_READY_FRACTION живых):
		# штатный порог недостижим, и отряд стрелял циклом «перезарядка + 2.5 с»
		var force_ms: int = VOLLEY_FORCE_MS
		if _Opt.volley_patience and float(able) < float(alive) * VOLLEY_READY_FRACTION:
			force_ms = int(_UCfg.VOLLEY["force_partial_ms"])
		var overdue: bool = now - int(sq.get("volley_wait", now)) >= force_ms
		# ── СИНХРОННОСТЬ — ОТ ВСЕГО ОТРЯДА, ГАРАНТИЯ — ОТ ТЕХ, КОМУ ЕСТЬ В КОГО ──
		# Спринт 15 считал долю от `able` — и залп открывался, едва трое из
		# десяти нашли цель: пачка из трёх, остальные семь ждали следующего
		# окна (qa_volley C1: «пик 3 при 10 стрелках»). Кучность залпа — это
		# как раз ожидание ВСЕГО отряда, поэтому штатный порог снова от живых.
		# А чтобы залп не молчал, когда часть отряда без цели, — потолок
		# ожидания: просрочено и готовы почти все, кому есть в кого стрелять
		var whole: bool = float(ready) >= float(alive) * VOLLEY_READY_FRACTION
		var forced: bool = overdue and float(ready) >= float(able) * VOLLEY_READY_FRACTION
		# ── ЖЁСТКИЙ ПОТОЛОК ОЖИДАНИЯ (ТЗ 19.11.2026) ─────────────────────────
		# В свалке у брода доля готовых не набирала 70 % никогда (часть
		# стрелков в перезарядке после «терпения», часть сбита) — первый
		# залп не открывался, а без него терпение не включалось: лучники с
		# целью в дальности молчали по 4-10 с (qa_mass_ford: 337 эпизодов).
		# Ждём не дольше VOLLEY_HARD_MS — дальше окно для всех готовых
		if not forced and _Opt.volley_hard_cap and ready > 0 \
				and now - int(sq.get("volley_wait", now)) >= VOLLEY_HARD_MS:
			forced = true
			volley_hard_opens += 1
		if not whole and not forced:
			continue
		# Ждать больше нечего: отсчёт ожидания начнётся заново со следующего раза
		sq["volley_wait"] = 0
		# ── ТОЧКА ЗАЛПА — ЦЕНТР МАСС ВРАЖЕСКОГО ОТРЯДА ───────────────────────
		# Именно отряда, а не средней из целей: цели выбираются каждым стрелком
		# своим сканом, и их среднее смещено к тому флангу, где стрелков больше.
		# Центр строя противника — то, во что игрок и целится глазами.
		# Если у цели отряда нет (одиночка, здание) — падаем на среднее из целей
		var aim: Vector3 = acc / float(n_aim)
		var spread := 0.0
		# ── НЕ ЦЕНТР ВСЕГО ОТРЯДА, А СКОПЛЕНИЕ ЖИВЫХ У ЦЕЛИ (ТЗ 14.10.2026, п. 9)
		# Медиана расколотого отряда (половины бегут в разные стороны, часть
		# застряла у леса) садилась в ПУСТОЕ поле между ними, а габарит строя
		# размазывал тучу на всё это поле — «стрелы дугой в пустой земле».
		# Якорь — живая цель, ближайшая к среднему целей; точка залпа — центр
		# бойцов чужого отряда в VOLLEY_CLUSTER_R от якоря, туча — их габарит
		if foe_sid > 0:
			var anchor: Vector3 = _nearest_target_of(men, aim)
			var cl: Vector4 = volley_cluster(foe_sid, anchor)
			if cl.w >= 0.0:
				aim = Vector3(cl.x, cl.y, cl.z)
				spread = cl.w
		sq["volley_aim"]    = aim
		sq["volley_foe"]    = foe_sid          # см. squad_volley_point
		sq["volley_spread"] = spread
		sq["volley_until"]  = now + VOLLEY_WINDOW_MS
		sq["volley_next"]   = now + VOLLEY_WINDOW_MS + VOLLEY_COOLDOWN_MS
		# Период залпов — для возврата в такт (squad_volley_eta)
		var vlast: int = int(sq.get("volley_last", 0))
		if vlast > 0 and now - vlast >= 1500 and now - vlast <= 9000:
			sq["volley_period"] = now - vlast
		sq["volley_last"] = now

## ТОЧКА ЗАЛПА НА МОМЕНТ ВЫСТРЕЛА, а не на момент открытия окна.
##
## Окно живёт VOLLEY_WINDOW_MS (200 мс), и стрелки входят в него вразнобой:
## тот, кого обход армии опросил последним, целился в центр строя, который
## противник покинул полсекунды назад. Если вражеский отряд ещё жив — берём
## его центр СЕЙЧАС; если он выбит или цель была одиночкой/зданием — остаётся
## записанная точка (лучше устаревшая, чем никакой)
func squad_volley_point(sid: int) -> Vector3:
	if not squads.has(sid):
		return Vector3.ZERO
	var sq: Dictionary = squads[sid]
	var foe: int = int(sq.get("volley_foe", 0))
	var aim0: Vector3 = sq.get("volley_aim", Vector3.ZERO)
	if foe > 0:
		# Скопление ЖИВЫХ у прежней точки (ТЗ 14.10.2026, п. 9): отряд
		# раскололся или скопление выбито — не стрелять в пустую землю.
		# Кэш на физкадр: в окне залпа стреляют десятки стрелков отряда
		var pf: int = Engine.get_physics_frames()
		if int(sq.get("vp_frame", -1)) == pf:
			return sq.get("vp_cache", Vector3.ZERO)
		var cl: Vector4 = volley_cluster(foe, aim0)
		var out := Vector3.ZERO
		if cl.w >= 0.0:
			out = Vector3(cl.x, cl.y, cl.z)
			sq["volley_aim"] = out
			sq["volley_spread"] = cl.w
		# Живых у точки нет — Vector3.ZERO: стрелок бьёт СВОЮ цель
		# (Archer: vp == ZERO → обычный выстрел), а не по старым координатам
		sq["vp_frame"] = pf
		sq["vp_cache"] = out
		return out
	return aim0

## ── СКОПЛЕНИЕ ЖИВЫХ БОЙЦОВ ОТРЯДА У ТОЧКИ (ТЗ 14.10.2026, п. 9) ──────────
## Ответ: xyz — центр живых бойцов отряда sid в VOLLEY_CLUSTER_R от anchor,
## w — их габарит (радиус от центра); w < 0 — рядом никого. Состав читается
## напрямую (squad_members распускает пустой отряд в геттере)
const VOLLEY_CLUSTER_R := 9.0

func volley_cluster(sid: int, anchor: Vector3) -> Vector4:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return Vector4(0, 0, 0, -1.0)
	var mv: Variant = (raw as Dictionary).get("members")
	if mv == null:
		return Vector4(0, 0, 0, -1.0)
	var r2: float = VOLLEY_CLUSTER_R * VOLLEY_CLUSTER_R
	var acc := Vector3.ZERO
	var n := 0
	var pts: Array = []
	for m in (mv as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		var dx: float = p.x - anchor.x
		var dz: float = p.z - anchor.z
		if dx * dx + dz * dz > r2:
			continue
		acc += p
		n += 1
		pts.append(p)
	if n == 0:
		return Vector4(0, 0, 0, -1.0)
	var c: Vector3 = acc / float(n)
	var rr := 0.0
	for p2 in pts:
		var q: Vector3 = p2
		var d2: float = (q.x - c.x) * (q.x - c.x) + (q.z - c.z) * (q.z - c.z)
		if d2 > rr:
			rr = d2
	return Vector4(c.x, c.y, c.z, sqrt(rr))

## Живая цель стрелков отряда, ближайшая к точке p (якорь залпа)
func _nearest_target_of(men: Array, p: Vector3) -> Vector3:
	var best: Vector3 = p
	var bd: float = INF
	for m in men:
		# Правило 5: проверка на СЫРОЙ ссылке до приведения
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		var t = u.attack_target
		if t == null or not is_instance_valid(t) or not (t is Unit):
			continue
		var tp: Vector3 = (t as Node3D).global_position
		var d: float = (tp.x - p.x) * (tp.x - p.x) + (tp.z - p.z) * (tp.z - p.z)
		if d < bd:
			bd = d
			best = tp
	return best

## Радиус, в котором стоит вражеский отряд — по нему «туча» размазывается ровно
## на строй, а не сходится в одну точку (разбор в Archer._volley_offset).
##
## НИЖНЯЯ ГРАНИЦА ЗДЕСЬ НЕ СТАВИТСЯ НАМЕРЕННО: это честный габарит строя, и
## стенды сравнивают его именно с габаритом. Минимум накрытия накладывает
## стрелок (unit_stats_config.VOLLEY_MIN_SPREAD) — там, где считается туча
func _squad_spread_radius(sid: int) -> float:
	var men: Array = squad_members(sid)
	if men.size() < 2:
		return 0.0
	var c: Vector3 = squad_centroid(sid)
	var r2 := 0.0
	for m in men:
		var u := m as Node3D
		if u == null or not is_instance_valid(u):
			continue
		var dx: float = u.global_position.x - c.x
		var dz: float = u.global_position.z - c.z
		var d2: float = dx * dx + dz * dz
		if d2 > r2:
			r2 = d2
	return sqrt(r2)

## Все отряды фракции: [{"id", "type", "members"}] — только непустые
func squads_of_faction(p_faction: int) -> Array:
	var out: Array = []
	for key in squads.keys():
		var sid: int = key
		if int(squads[sid]["faction"]) != p_faction:
			continue
		if squad_members(sid).is_empty():
			continue
		out.append(squads[sid])
	return out

## Первая встреча со стороной (пакет 27.11.2026): 0/1 по фракции, сброс на новой партии
var enemy_spotted: PackedByteArray = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
var first_contacts: int = 0
func note_enemy_spotted(fac: int) -> void:
	if fac < 0 or fac >= enemy_spotted.size() or fac == Constants.FACTION_PLAYER:
		return
	enemy_spotted[fac] = 1
	if not Constants.is_human_side(fac) and fac != Constants.FACTION_GOBLIN:
		return
	first_contacts += 1
	AudioManager.play_voice("first_contact")

func reset_squads() -> void:
	enemy_spotted.fill(0)
	# Реликвии держат ссылки на бойцов и номера отрядов прошлой партии
	if _relic_mgr != null and is_instance_valid(_relic_mgr):
		_relic_mgr.reset()
	# СНАЧАЛА СНИМАЕМ ПРИПИСКУ С ЖИВЫХ. Счётчик id обнуляется, и следующие
	# отряды снова получат номера 1, 2, 3… Если у бойца, пережившего сброс,
	# оставить старый squad_id, он «прирастёт» к чужому новому отряду: клик по
	# такому бойцу выделял бы отряд другой стороны, а add_to_squad портил бы
	# его состав. Здесь узлов немного (сброс делается один раз за партию).
	var tree := get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("all_units"):
			if is_instance_valid(n):
				n.squad_id = 0
	# Знамёна — отдельные узлы в мире, а не дети бойцов: очистка словаря их не
	# уносит (см. _disband_squad). Новая партия иначе начиналась бы с россыпи
	# знамён прошлой.
	# УРОНИТЬ ИХ НА ЗЕМЛЮ ЗДЕСЬ НЕЛЬЗЯ: это сброс партии, а не гибель отряда —
	# поле и так стирается целиком
	for key in squads.keys():
		var bn = (squads[key] as Dictionary).get("banner", null)
		if bn != null and is_instance_valid(bn):
			bn.queue_free()
	squads.clear()
	squads_version += 1
	# ── ВСЯ ПОБОЧНАЯ БУХГАЛТЕРИЯ ОТРЯДОВ ОБНУЛЯЕТСЯ ВМЕСТЕ С НИМИ ───────────
	# Счётчик id тоже сбрасывается в единицу, поэтому оставленная запись — это
	# не утечка, а ЛОЖНЫЙ ОТВЕТ про отряд НОВОЙ партии с тем же номером:
	# коридор сказал бы свежему отряду №1 «чужих рядом нет» (и тот прошёл бы
	# сквозь вражеский строй до истечения TTL), кэш цели выдал бы освобождённый
	# объект, а остывание боевого клича съело бы первый приказ
	_corridors.clear()
	_cohesion_last.clear()
	_melee.clear()
	_cry_last.clear()
	_squad_target.clear()
	_squad_face.clear()
	_pursuit_anchor.clear()
	# Аудит 08.12.2026: сброс чистил 7 словарей против 12 у роспуска отряда — номера
	# новой партии снова 1, 2, 3…, и оставленная запись отвечала за ЧУЖОЙ отряд
	squad_orders.clear()
	_squad_atk_anchor.clear()
	_squad_atk_hold.clear()
	_squad_centre.clear()
	_tail_join_at.clear()
	_lock_chain.clear()
	_sq_depth.clear()
	_truce_prov.clear()
	_rush_push_until.clear()
	squad_arrive_by_sid.clear()
	Unit._cav_hits.clear()
	Unit.stall_by_unit.clear()
	# Фронты орды прошлой партии (static): брошенный без завершения фронт жил фантомом
	load("res://scripts/goblin/HordeFront.gd").drop_all()
	# Матрицу снимаем через штатный релиз: он ещё и гасит признак «меня ведёт
	# отряд» у переживших сброс бойцов, чего голый clear() не делает
	for mk in _matrix.keys():
		_matrix_release(int(mk))
	_matrix.clear()
	_next_squad_id = 1

# ─────────────────────────────────────────────────────────────────────────────
# ОПЫТ ОТРЯДА (VETERANCY)
# ═════════════════════════════════════════════════════════════════════════════
# Убийства считаются НА ОТРЯД, а не на бойца: фраг любой модели идёт в общий
# счёт. Пороги и шаблоны улучшений — в unit_stats_config.gd
# (KILL_BONUS_THRESHOLDS, VETERAN_LEVEL_BONUSES).
#
# Дошли до порога → отряд получает следующее звание (знамя знаменосца меняет
# грейд) и «долг» pending: столько улучшений игрок должен выбрать на панели.
# Выбранный бонус раздаётся КАЖДОЙ модели (плоские поля Unit.vet_*) и
# запоминается в отряде, чтобы пополнение из замка получало его автоматически.
# ─────────────────────────────────────────────────────────────────────────────
const _SquadBanner := preload("res://scripts/SquadBanner.gd")
const _GSm := preload("res://scripts/game_settings.gd")
const _BannerArt   := preload("res://scripts/BannerArt.gd")

## Зал славы (ТЗ 13.11.2026): побеждено игроком за партию и по роду жертвы
var player_kills_total: int = 0
var player_kills_by: Dictionary = {}

## Синхронный разгон конницы (ТЗ 13.11.2026): когда отряд начал разгон
func squad_charge_note(sid: int, ms: int) -> void:
	var sq: Variant = squads.get(sid)
	if sq != null:
		(sq as Dictionary)["charge_ms"] = ms

## Откат чарджа отряда (ТЗ 19.11.2026, п. 5): первый удар взводит срок,
## последующие удары того же разгона его не продлевают
func squad_charge_cd_start(sid: int, ms: int) -> void:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return
	var d: Dictionary = sq
	if ms >= int(d.get("charge_cd_ms", 0)):
		d["charge_cd_ms"] = ms + int(_Opt.charge_cd_sec * 1000.0)
		charge_cd_starts += 1

func squad_charge_cd(sid: int) -> int:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return 0
	var v: Variant = (sq as Dictionary).get("charge_cd_ms")
	return int(v) if v != null else 0
var charge_cd_starts: int = 0

func squad_charge_ms(sid: int) -> int:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return -1000000
	var v: Variant = (sq as Dictionary).get("charge_ms")
	return int(v) if v != null else -1000000

## Записать убийство на счёт отряда убийцы.
## victim — кого убили; нужен, чтобы СВОИ в зачёт не шли (дружественный огонь,
## снос собственной постройки). Без цели проверка просто не делается.
func credit_kill(killer: Node, victim: Node = null) -> void:
	if killer == null or not is_instance_valid(killer):
		return
	if not (killer is Unit):
		return
	if victim != null and is_instance_valid(victim) and victim.get("faction") != null:
		if int(victim.faction) == int((killer as Unit).faction):
			return
	var sid: int = killer.squad_id
	if sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	sq["kills"] = int(sq["kills"]) + 1
	# Зал славы (ТЗ 13.11.2026): счёт игрока за партию и трофеи по роду жертвы
	if int(sq["faction"]) == Constants.FACTION_PLAYER:
		player_kills_total += 1
		if victim != null and is_instance_valid(victim) and victim is Unit:
			var vk: String = String((victim as Unit).stat_id)
			if not vk.is_empty():
				player_kills_by[vk] = int(player_kills_by.get(vk, 0)) + 1
	# Копилка опыта армии (реликвии, ТЗ 10.10.2026): тот же источник, что опыт отряда
	if int(sq["faction"]) == Constants.FACTION_PLAYER:
		relic_mgr().add_xp(1.0)
	elif int(sq["faction"]) == Constants.FACTION_ENEMY:
		relic_mgr().add_ai_xp(1.0)
	# ── МОРАЛЬ ХОДИТ ЗА УБИЙСТВАМИ ─────────────────────────────────────────
	# Здесь единственное место, которое знает ОБЕ стороны размена: чей отряд
	# потерял человека и чей его убил. Считать потери отдельным обходом
	# состава значило бы завести второй источник правды о том же событии.
	# Потеря считается ДОЛЕЙ ПОЛНОГО ШТАТА: смерть одного из шестидесяти
	# заметна слабее, чем одного из десяти, и это верно по существу
	squad_add_morale(sid, _UCfg.MORALE_GAIN_PER_KILL)
	# ── «КРОВЬ ЗА КРОВЬ»: ЛЕГЕНДА ЛЕЧИТСЯ УБИЙСТВОМ ────────────────────────
	# Лечится ТОТ, КТО УБИЛ, а не весь отряд: иначе перк вытягивал бы из ямы
	# шестьдесят человек за одну смерть противника
	if squad_has_perk(sid, "legend_bloodthirst"):
		var ku := killer as Unit
		if ku != null and not ku.is_dead():
			ku.current_health = minf(ku.max_health,
				ku.current_health + ku.max_health * _UCfg.LEGEND_HEAL_FRAC)
			ku._soa_push_stats()
	if victim != null and is_instance_valid(victim) and victim is Unit:
		var vsid: int = (victim as Unit).squad_id
		if vsid > 0 and squads.has(vsid):
			squad_add_morale(vsid,
				-_UCfg.MORALE_LOSS_PER_DEATH / float(squad_full_size(vsid)))
	var lvl: int = _UCfg.veteran_level_for_kills(String(sq["type"]), int(sq["kills"]))
	if lvl <= int(sq["level"]):
		_check_legend_extra(sid)
		return
	# Через несколько порогов разом (добивание большого отряда) — начисляем все
	_grant_auto_veterancy(sid, int(sq["level"]), lvl)

## ЗАСЧИТАТЬ ОТРЯДУ СРАЗУ n УБИЙСТВ — цена смерти босса (Troll._award_kills).
## Тот же учёт, что у credit_kill: счёт, мораль и пороги ветеранства, только
## одним вызовом, а не n обходами. Лечение «кровь за кровь» не идёт: некому —
## убийца здесь не боец, а отряд целиком
## ── ПОТЕРИ ПО ФРАКЦИЯМ (ТЗ 19.09.2026-3, п. 2) ──────────────────────────
## Пишет Unit._die: сколько моделей стороны погибло за партию и откуда пришёл
## последний удар (точка убийцы — «источник» для ответного удара ИИ).
## Счётчик, не список: читает его такт ИИ раз в две секунды
var faction_losses: Dictionary = {}
var last_loss_from: Dictionary = {}

# ── ТЕЛЕМЕТРИЯ ПАРТИИ (ТЗ 19.09.2026, п. 3) ─────────────────────────────────
# Накопители, которые читает TelemetryLogger разностью раз в 10 с: урон
# принятый/нанесённый по стороне и роду войск, применения способностей,
# события с таймкодом. Ворота — perf_config.telemetry (одно сравнение bool
# на удар); сбрасываются на старте партии (tm_reset) вместе со счётчиками
# навигации и потерь — иначе первая строка новой партии несла числа прошлой
var tm_damage_in: Dictionary = {}    # сторона → род → урон принят
var tm_damage_out: Dictionary = {}   # сторона → род → урон нанесён
var tm_abilities: Dictionary = {}    # "сторона:способность" → счёт
var tm_events: Array = []            # [t, вид, подробности]
var knight_victory_events: int = 0   # стендам: побед мечников над отрядом
const TM_EVENTS_MAX := 6000
## Доля буфера, с которой один вид событий считается шумом и режется первым
const TM_NOISY_FRAC := 0.25
## Сколько старейших событий выброшено при переполнении (скользящий буфер)
var tm_events_dropped: int = 0

## ── ПЕРЕПОЛНЕНИЕ: СНАЧАЛА РЕЖЕМ САМЫЙ ЧАСТЫЙ ВИД (разбор партии .exe
## 28.10.2026). Прежний срез «старейшая восьмая часть» за 82 минуты
## прокрутил буфер так, что события до 55-й минуты пропали целиком: четыре
## вида (unstuck 928, order_override 797, panic_capped 649, unstuck_giveup
## 610) занимали 80 % места. Теперь, если один вид держит больше
## TM_NOISY_FRAC буфера, выбрасывается старейшая половина ИМЕННО ЕГО записей;
## редкие события (castle_fell, guard_alarm, panic) переживают спам
func _tm_trim() -> void:
	if _Opt.tm_trim_by_kind:
		var counts: Dictionary = {}
		for e in tm_events:
			var k: String = String((e as Array)[1])
			var c: Variant = counts.get(k)
			counts[k] = 1 + (0 if c == null else int(c))
		var top: String = ""
		var top_n: int = 0
		for k in counts:
			if int(counts[k]) > top_n:
				top_n = int(counts[k])
				top = String(k)
		if top_n >= int(float(TM_EVENTS_MAX) * TM_NOISY_FRAC):
			var drop: int = top_n / 2
			var kept: Array = []
			for e in tm_events:
				if drop > 0 and String((e as Array)[1]) == top:
					drop -= 1
					continue
				kept.append(e)
			tm_events_dropped += tm_events.size() - kept.size()
			tm_events = kept
			return
	tm_events = tm_events.slice(TM_EVENTS_MAX / 8)
	tm_events_dropped += TM_EVENTS_MAX / 8

func tm_reset() -> void:
	tm_damage_in.clear()
	tm_damage_out.clear()
	tm_abilities.clear()
	tm_events.clear()
	tm_events_dropped = 0
	nav_req_class.clear()
	faction_losses.clear()
	last_loss_from.clear()
	probes.reset()
	focus.reset()
	ResourceManager.tm_reset()

func _tm_add(d: Dictionary, fac: int, key: String, v: float) -> void:
	var per: Variant = d.get(fac)
	if per == null:
		per = {}
		d[fac] = per
	var cur: Variant = (per as Dictionary).get(key)
	(per as Dictionary)[key] = v + (0.0 if cur == null else float(cur))

## Урон, прошедший сквозь броню: жертве — в принятый, обидчику — в нанесённый
func tm_damage(victim: Node, attacker: Node3D, dealt: float) -> void:
	if dealt <= 0.0:
		return
	var vu := victim as Unit
	if vu != null:
		_tm_add(tm_damage_in, vu.faction, String(vu.stat_id), dealt)
	if attacker != null and is_instance_valid(attacker):
		var au := attacker as Unit
		if au != null:
			_tm_add(tm_damage_out, au.faction, String(au.stat_id), dealt)
		elif attacker is Building:
			_tm_add(tm_damage_out, int((attacker as Building).faction), "building", dealt)

func tm_ability(name: String, fac: int) -> void:
	if not _Opt.telemetry:
		return
	var key: String = "%d:%s" % [fac, name]
	var cur: Variant = tm_abilities.get(key)
	tm_abilities[key] = 1 + (0 if cur == null else int(cur))

func tm_event(kind: String, detail: Dictionary = {}) -> void:
	if not _Opt.telemetry:
		return
	# БУФЕР СКОЛЬЗЯЩИЙ (ТЗ 11.10.2026): прежде запись просто прекращалась на
	# TM_EVENTS_MAX, и в партии 10.10 лог событий был забит вызволениями
	# первых 4 минут — 30-я минута по событиям не видна вовсе. Теперь при
	# переполнении снимается старейшая восьмая часть разом (сдвиг массива раз
	# в TM_EVENTS_MAX/8 событий, а не на каждое)
	if tm_events.size() >= TM_EVENTS_MAX:
		_tm_trim()
	var t: float = 0.0
	if main != null and is_instance_valid(main):
		t = float(main.get("_match_clock"))
	tm_events.append([snappedf(t, 0.1), kind, detail])

func note_loss(faction: int, killer: Node3D) -> void:
	faction_losses[faction] = int(faction_losses.get(faction, 0)) + 1
	if killer != null and is_instance_valid(killer):
		last_loss_from[faction] = killer.global_position

func losses_of(faction: int) -> int:
	return int(faction_losses.get(faction, 0))

func credit_kills(sid: int, n: int, victim: Node = null) -> void:
	if n <= 0 or sid <= 0 or not squads.has(sid):
		return
	var sq: Dictionary = squads[sid]
	if victim != null and is_instance_valid(victim) and victim.get("faction") != null:
		if int(victim.faction) == int(sq["faction"]):
			return
	sq["kills"] = int(sq["kills"]) + n
	if int(sq["faction"]) == Constants.FACTION_PLAYER:
		relic_mgr().add_xp(float(n))
	elif int(sq["faction"]) == Constants.FACTION_ENEMY:
		relic_mgr().add_ai_xp(float(n))
	squad_add_morale(sid, _UCfg.MORALE_GAIN_PER_KILL * float(n))
	var lvl: int = _UCfg.veteran_level_for_kills(String(sq["type"]), int(sq["kills"]))
	if lvl <= int(sq["level"]):
		_check_legend_extra(sid)
		return
	_grant_auto_veterancy(sid, int(sq["level"]), lvl)

## Логово тролля (TrollLair) текущей партии; null — не заведено.
## СПРИНТ 18: логов ДВА (у игрока и у красного ИИ) — troll_lair остаётся
## ПЕРВЫМ зарегистрированным (у базы игрока: месть орды, стенды), полный
## список — troll_lairs; ближайшее — nearest_lair
var troll_lair: Node = null
var troll_lairs: Array = []

func register_lair(l: Node) -> void:
	if l == null or troll_lairs.has(l):
		return
	troll_lairs.append(l)
	if troll_lair == null or not is_instance_valid(troll_lair):
		troll_lair = l

func nearest_lair(from: Vector3) -> Node:
	var best: Node = null
	var bd := INF
	for l in troll_lairs:
		if l == null or not is_instance_valid(l):
			continue
		var d: float = from.distance_squared_to((l as Node3D).global_position)
		if d < bd:
			bd = d
			best = l
	return best

## ── ДАВЛЕНИЕ ОВЕЦ: САМОВОЗОБНОВЛЯЕМЫЙ РЕСУРС (уточнение владельца) ────────
## Раз в SHEEP_PRESSURE_CHECK_SEC: у стороны больше TROLL_RAID_SHEEP овец —
## её пень (lair_spots, ставит Main) восстанавливается, если снесён, а если
## живых троллей в нём нет — выходит TROLL_RAID_SPAWN троллей-воров; дальше
## рейд ведёт сам тролль (Troll._tick_raid), успех — ещё трое (TrollLair)
var lair_spots: Dictionary = {}       # сторона → точка пня
var lair_restores: int = 0
var raid_trolls_spawned: int = 0
var _sheep_pressure_t: float = 0.0

## Когда пень стороны был снесён (часы партии) — восстановление не раньше
## LAIR_REGEN_SEC после (спринт 20)
var lair_fell_at: Dictionary = {}
var lair_regen_refusals: int = 0

func note_lair_fell(f: int) -> void:
	var t: float = float(main.call("game_clock")) if (main != null and is_instance_valid(main)
		and main.has_method("game_clock")) else 0.0
	lair_fell_at[f] = t

func lair_regen_ready(f: int) -> bool:
	if not lair_fell_at.has(f):
		return true
	var t: float = float(main.call("game_clock")) if (main != null and is_instance_valid(main)
		and main.has_method("game_clock")) else 0.0
	return t - float(lair_fell_at[f]) >= _GobCfgGM.LAIR_REGEN_SEC

func lair_for(f: int) -> Node:
	for l in troll_lairs:
		if l != null and is_instance_valid(l) and int(l.get("side_faction")) == f \
				and not (l as Building).is_dead():
			return l
	return null

## ТЗ 18.09.2026, п. 9: порог овец у ЛЮБОЙ стороны будит ВСЕ пни карты, а не
## только пень той стороны. Прежде пень стороны ждал её собственных овец, и
## при отаре игрока в тридцать голов оживал один пень, а второй (сторона ИИ,
## у которого овец нет) стоял статичным
var sheep_pressure_on: bool = false

var _lair_thaw_t: float = 0.0
var lair_thaws: int = 0

## Стендам: все замороженные пни — живыми сразу (звать ОТЛОЖЕННО после
## add_child(Main): отложенные спавны _ready пня должны лечь в счётчики раньше)
func thaw_lairs_now() -> void:
	for l in troll_lairs:
		if l != null and is_instance_valid(l) and l.has_method("thaw_now"):
			l.call("thaw_now")

## Замороженные пни (TrollLair.frozen) оттаивают, когда боевой боец игрока
## перешёл на их берег (Main.player_on_bank). Один обход в LAIR_THAW_CHECK_SEC,
## только пока есть замороженные и не оттаивающие пни
func _lair_thaw_check() -> void:
	if main == null or not is_instance_valid(main) or not main.has_method("player_on_bank"):
		return
	var checked: Dictionary = {}
	for l in troll_lairs:
		if l == null or not is_instance_valid(l):
			continue
		if not bool(l.get("frozen")) or bool(l.get("thawing")):
			continue
		# Оживший пень будит только удар (ТЗ 31.10.2026, lair_revive)
		if bool(l.get("sealed")):
			continue
		var side: int = int(main.call("river_side", (l as Node3D).global_position))
		var on_bank: bool
		if checked.has(side):
			on_bank = bool(checked[side])
		else:
			on_bank = bool(main.call("player_on_bank", side))
			checked[side] = on_bank
		if on_bank:
			lair_thaws += 1
			l.call("begin_thaw")

func _sheep_pressure_check() -> void:
	if main == null or not is_instance_valid(main):
		return
	var trigger := false
	for f in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		if faction_sheep_count(f) > _GobCfgGM.TROLL_RAID_SHEEP:
			trigger = true
			break
	sheep_pressure_on = trigger
	if not trigger:
		return
	for f in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		if not lair_spots.has(f):
			continue
		var l: Node = lair_for(f)
		if l == null:
			# Оживление по часам (ТЗ 31.10.2026, LairDirector) заменяет
			# восстановление давлением овец
			if _Opt.lair_revive:
				continue
			# ТАЙМАУТ ВОССТАНОВЛЕНИЯ (спринт 20): снесённый пень ждёт
			# LAIR_REGEN_SEC, сколько бы овец ни было у стороны
			if not lair_regen_ready(f):
				lair_regen_refusals += 1
				continue
			l = restore_lair(f)
			if l == null:
				continue
		if int(l.call("trolls_alive")) == 0:
			l.call("spawn_guards", _GobCfgGM.TROLL_RAID_SPAWN)
			raid_trolls_spawned += 1

## Поставить пень заново на его точке: руина снимается, логово новое (со
## своей отарой из _start_flock), стражей не выпускает — их даст давление овец
func restore_lair(f: int, sealed: bool = false) -> Node:
	if main == null or not lair_spots.has(f):
		return null
	var at: Vector3 = lair_spots[f]
	for r in get_tree().get_nodes_in_group("ruins"):
		if r == null or not is_instance_valid(r):
			continue
		if String(r.get_meta("ruin_building_id", "")) == "troll_lair" \
				and (r as Node3D).global_position.distance_to(at) < 4.0:
			r.get_parent().remove_child(r)
			r.queue_free()
	var lair: Building = load("res://scripts/goblin/TrollLair.gd").new()
	lair.faction = Constants.FACTION_GOBLIN
	lair.set("side_faction", f)
	# ОЖИВШИЙ ПЕНЬ (ТЗ 31.10.2026): запечатан и заморожен ДО add_child —
	# отложенные спавны _ready лягут в счётчики, своих часов у него нет
	if sealed:
		lair.set("sealed", true)
		lair.call("freeze")
		lair.set("virt_trolls", _Spawn.LAIR_REVIVE_TROLLS)
		lair.set("virt_gnoll_squads", _Spawn.LAIR_REVIVE_GNOLLS)
	main.world_add(lair)
	lair.global_position = Vector3(at.x, main.get_terrain_height(at.x, at.z), at.z)
	# Первое логово партии обязано остаться «логовом игрока» (месть орды, стенды)
	troll_lairs = troll_lairs.filter(func(x): return x != null and is_instance_valid(x))
	register_lair(lair)
	if f == Constants.FACTION_PLAYER:
		troll_lair = lair
	lair_restores += 1
	return lair

## Живые овцы стороны (загоны и выпас у замка) — для рейда тролля
func faction_sheep_count(f: int) -> int:
	var n := 0
	for sh in get_tree().get_nodes_in_group("sheep"):
		if sh == null or not is_instance_valid(sh):
			continue
		if bool(sh.get("eaten")) or bool(sh.get("dead")):
			continue
		if int(sh.get("owner_faction")) == f and bool(sh.call("is_owned")):
			n += 1
	return n
## ── РУДНИК ОРДЫ (спринт 17) ────────────────────────────────────────────────
## Гоблинский золотой рудник у деревни: ставит Main._spawn_goblin_mine, читают
## GoblinAI (тревога, охрана) и стенды
var goblin_mine: Node = null
## Рудник красного ИИ на нижней горушке (ТЗ 14.09.2026, п. 3) — для стендов
var ai_mine: Node = null

## ── СОЮЗЫ СТОРОН ПО ЛОББИ (ТЗ 03.12.2026, ручки lobby_slots + lobby_alliances) ──
## Одна точка применения на партию (Main.start_game): матрица Constants (её
## читают «чужие фракции/здания», отказ взять цель, страховка урона) и та же
## пара в ядро армии (поиск целей, счёт чужих, блок тел, стрелы). Без ручек
## или при классическом составе — союзов нет, всё как прежде
const _LobbyGM := preload("res://scripts/lobby/LobbySetup.gd")
var ally_refusals: int = 0      # стендам: союзник не взят целью
var ally_dmg_blocked: int = 0   # стендам: урон по союзнику не прошёл

func apply_lobby_alliances() -> void:
	for a in range(Constants.FACTION_COUNT):
		for b in range(a + 1, Constants.FACTION_COUNT):
			army.set_allied(a, b, false)
	Constants.clear_alliances()
	_fog_team_apply()
	if not (_Opt.lobby_slots and _Opt.lobby_alliances):
		return
	for a in range(Constants.FACTION_COUNT):
		for b in range(a + 1, Constants.FACTION_COUNT):
			if _LobbyGM.allied(a, b):
				Constants.set_allied(a, b, true)
				army.set_allied(a, b, true)
				print("[ЛОББИ] союз сторон %d и %d применён" % [a, b])
	_fog_team_apply()

## ── СТОРОНЫ СЛОТОВ 3–4 (ТЗ 05.12.2026, ручка lobby_slots) ─────────────────
## Состав лобби читается ДО посадки мира (Main._ready): от него зависят число
## сторон в ядре, якоря баз под резерв леса и масштаб карты. Без ручки или в
## классическом составе — прежние 3 стороны, ядро 4 списка (ни бита разницы).
## meta — слепок загружаемой партии: состав берётся из него (ключ lobby)
func configure_lobby_sides(meta: Dictionary = {}) -> void:
	var extra: Array = []
	var ai: Array = [Constants.FACTION_ENEMY]
	if _Opt.lobby_slots:
		# Состав — из слепка; сейв без состава — классика; новая партия — то,
		# что в памяти (меню «Сражение» ставит классику, «Мультиплеер» — свой
		# состав, стенды — свой). Файл лобби здесь НЕ читается (ТЗ 06.12.2026:
		# ручка ВКЛ по умолчанию, и файл владельца не должен менять стенды)
		if meta.has("lobby"):
			_LobbyGM.restore(meta["lobby"] as Array)
		elif not meta.is_empty():
			_LobbyGM.reset_defaults()
		# Противник (ТЗ 09.12.2026, п. 10): партия без орды — без деревни
		if meta.has("horde"):
			_LobbyGM.horde = bool(meta["horde"])
		if meta.has("horde_waves"):
			preload("res://scripts/game_difficulty_config.gd").set_horde_waves(int(meta["horde_waves"]))
		_LobbyGM.apply_horde_knob()
		extra = _LobbyGM.extra_factions()
		ai = _LobbyGM.ai_factions()
	Constants.configure_sides(extra, ai)
	army.set_faction_count(6 if not extra.is_empty() else 4)
	_pick_side_colors()
	for f in extra:
		if not upgrades.has(f):
			upgrades[f] = {"damage": 0.0, "defense": 0.0, "health": 0.0, "arrow_dmg": 0.0}
	if not extra.is_empty():
		print("[ЛОББИ] стороны слотов: %s, под Компьютером: %s, цвета: %s" % [str(extra), str(ai), str(side_colors)])

## Кооп/команды: «нашими» для тумана числятся все стороны команды игрока
## этого ПК (общий обзор). Без союзов — маска 0 в ядре (как было) и 1 у бойца
func _fog_team_apply() -> void:
	var mask: int = 0
	if Constants.alliances_on:
		for f in Constants.battle_factions():
			if Constants.allied(Constants.FACTION_PLAYER, int(f)):
				mask |= 1 << int(f)
	army.set_fog_team(mask)
	Unit.fog_mask = mask if mask != 0 else (1 << Constants.FACTION_PLAYER)

## Наша ли сторона для тумана этого ПК (своя или союзник по команде)
static func fog_ours(f: int) -> bool:
	return f >= 0 and ((Unit.fog_mask >> f) & 1) == 1

## Враг Компьютера стороны f: ближайшая по крепости живая людская сторона
## не из его команды; нет таких — орда
func ai_foe_of(f: int, anchor: Vector3) -> int:
	var best: int = Constants.FACTION_GOBLIN
	var bd: float = INF
	for o in Constants.human_sides():
		var of: int = int(o)
		if of == f or Constants.allied(f, of):
			continue
		var p: Vector3 = Vector3.INF
		for b in nodes_in_group_cached(Constants.building_group(of)):
			if b != null and is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold() \
					and not (b as Building).is_dead():
				p = (b as Node3D).global_position
				break
		if p.x == INF:
			var any_alive: bool = false
			for u in get_tree().get_nodes_in_group(Constants.unit_group(of)):
				if is_instance_valid(u) and not (u as Unit).is_dead():
					p = (u as Node3D).global_position
					any_alive = true
					break
			if not any_alive:
				continue
		var d: float = p.distance_squared_to(anchor)
		if d < bd:
			bd = d
			best = of
	return best

## Красный ИИ в одной команде с игроком (кооп): его цели — орда, не игрок
func red_allied_with_player() -> bool:
	return Constants.alliances_on and Constants.allied(Constants.FACTION_ENEMY, Constants.FACTION_PLAYER)

## ── ПЕРЕМИРИЕ ПЕРВЫХ МИНУТ (спринт 20, модуль 6.1) ──────────────────────
## Первые TRUCE_SEC партии ни орда, ни красный ИИ не выходят на чужих: орда
## в мирной фазе (goblin_config.PEACE_SEC — то же число), ИИ не рейдит.
## Считается по часам партии, стенды без Main перемирия не знают
func truce_left() -> float:
	# Чекбокс «Перемирие» выключен — перемирия нет вовсе (ТЗ 14.09.2026, п. 2)
	if not truce_enabled():
		return 0.0
	if main == null or not is_instance_valid(main) or not main.has_method("game_clock"):
		return 0.0
	return maxf(_GobCfgGM.TRUCE_SEC - float(main.call("game_clock")), 0.0)

## Ручка перемирия: настройка игрока (game_settings.armistice); стенды могут
## переопределить своим значением через truce_override (−1 — по настройке)
var truce_override: int = -1
func truce_enabled() -> bool:
	if truce_override >= 0:
		return truce_override == 1
	return _GSGM.armistice()

func truce_active() -> bool:
	return truce_left() > 0.0

## ── ВОЙНА С ОРДОЙ ОБЪЯВЛЕНА ИГРОКОМ ДО КОНЦА ПЕРЕМИРИЯ (ТЗ 25.11.2026, вечер,
## п. 5) ── игрок под перемирием приказал атаковать гоблинов и подтвердил
## («Нарушение перемирия…» — HUD.ask_truce_war): мирная фаза орды кончается
## (GoblinAI._peace_sec), охрана рудников будится по радиусу. С красным
## перемирие остаётся. Сбрасывается новой партией (Main._ready)
var goblin_war_declared: bool = false

## ── СТРОГОЕ ПЕРЕМИРИЕ (ТЗ 04.11.2026, ручка truce_strict) ──────────────────
## «До окончания перемирия никакие вражеские отряды не должны атаковать базу
## игрока». Прежде перемирие держали только мирная фаза орды и рейды красного,
## а мир красного (PEACE_SECONDS 600) кончался раньше перемирия (900): ответный
## удар, вылазки конницы и дикие могли прийти к крепости. Теперь правило одно,
## в двух узких местах бойца: Unit.set_attack_target / command_attack (цель не
## берётся) и Unit.command_move (точка выносится за круг). Под защитой:
## постройки и рабочие игрока ГДЕ УГОДНО и любой его боец в TRUCE_BASE_R от
## крепости. Ответ обидчику разрешён: бойца, которого игрок ударил в последние
## TRUCE_PROVOKE_MS, правило не держит (иначе он стоял бы под мечом)
const TRUCE_BASE_R := 75.0
const TRUCE_PROVOKE_MS := 8000
var _truce_frame: int = -1
var _truce_on: bool = false
var _truce_bases: PackedVector3Array = PackedVector3Array()
var truce_refusals: int = 0
var truce_pushouts: int = 0

## Идёт ли строгое перемирие (кэш на физкадр: зовётся из приказов бойцов)
func truce_strict_on() -> bool:
	var f: int = Engine.get_physics_frames()
	if f == _truce_frame:
		return _truce_on
	_truce_frame = f
	_truce_on = _Opt.truce_strict and truce_active()
	if _truce_on and (f % 30 == 0 or _truce_bases.is_empty()):
		_truce_bases.clear()
		for b in nodes_in_group_cached(Constants.building_group(Constants.FACTION_PLAYER)):
			if b != null and is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold() \
					and not (b as Castle).is_dead():
				_truce_bases.append((b as Node3D).global_position)
	return _truce_on

## Точка в круге базы игрока под перемирием
func truce_shielded(p: Vector3) -> bool:
	if not truce_strict_on():
		return false
	for c in _truce_bases:
		var dx: float = p.x - c.x
		var dz: float = p.z - c.z
		if dx * dx + dz * dz < TRUCE_BASE_R * TRUCE_BASE_R:
			return true
	return false

## Точка приказа ИИ за кругом базы (по лучу от крепости); вне круга — как есть
func truce_push_out(p: Vector3) -> Vector3:
	if not truce_strict_on():
		return p
	for c in _truce_bases:
		var d := Vector3(p.x - c.x, 0.0, p.z - c.z)
		var l: float = d.length()
		if l >= TRUCE_BASE_R:
			continue
		if l < 0.01:
			d = Vector3(1.0, 0.0, 0.0)
			l = 1.0
		var q: Vector3 = c + d / l * (TRUCE_BASE_R + 2.0)
		truce_pushouts += 1
		return land_target(Vector3(q.x, 0.0, q.z))
	return p

var truce_red_refusals: int = 0      # стендам: красный не взял цель-игрока
var truce_red_player_refusals: int = 0   # стендам: боец игрока без приказа не взял красного

## Красный под перемирием: идёт ли оно (кэш truce_strict_on) и включена ли ручка
## Правило действует, только пока жив и работает ИИ красного (Main.enemy_ai):
## стенды, ставящие красных против игрока руками, его выключают — и бой
## первых 15 минут игрового времени у них идёт, как прежде (qa_wall A2/A3,
## qa_mega_battle, qa_bugpass G краснели «0 дерутся»)
var _trc_frame: int = -1
var _trc_on: bool = false
func truce_red_calm_on() -> bool:
	var f: int = Engine.get_physics_frames()
	if f == _trc_frame:
		return _trc_on
	_trc_frame = f
	_trc_on = false
	if _Opt.truce_red_calm and truce_strict_on() and main != null and is_instance_valid(main):
		var ai: Variant = main.get("enemy_ai")
		if ai != null and is_instance_valid(ai):
			_trc_on = (ai as Node).is_processing() and (ai as Node).can_process()
	return _trc_on

## Отряд задет бойцом стороны hf за последние TRUCE_PROVOKE_MS
func _squad_hit_by_faction(sid: int, hf_want: int) -> bool:
	if sid <= 0:
		return false
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	if Unit.game_ms() - int((sq as Dictionary).get("last_hit_ms", -1000000)) >= TRUCE_PROVOKE_MS:
		return false
	var hb: Variant = (sq as Dictionary).get("last_hit_by")
	if hb == null or not is_instance_valid(hb):
		return false
	var hf: Variant = (hb as Object).get("faction")
	return hf != null and int(hf) == hf_want

## Отряд красного задет игроком — отвечать вправе
func truce_red_provoked(sid: int) -> bool:
	return _squad_hit_by_faction(sid, Constants.FACTION_PLAYER)

## Нельзя ли бойцу u (не игрока) взять цель t сейчас
func truce_refuses(u: Unit, t: Node3D) -> bool:
	if u.faction == Constants.FACTION_PLAYER or t == null or not is_instance_valid(t):
		return false
	if not truce_strict_on():
		return false
	var tf: Variant = t.get("faction")
	if tf == null or int(tf) != Constants.FACTION_PLAYER:
		return false
	if Unit.now_ms - u._hurt_by_player_ms < TRUCE_PROVOKE_MS:
		return false
	# Орда под перемирием не начинает сама нигде (ручка truce_horde_calm):
	# цель-игрок — только отряду, который игрок задел
	if truce_horde_calm() and horde_quiet_kind(u):
		if truce_squad_provoked(u.squad_id):
			return false
		truce_horde_refusals += 1
		return true
	# ── КРАСНЫЙ ПОД ПЕРЕМИРИЕМ НЕ НАЧИНАЕТ НИГДЕ (ТЗ 02.12.2026, п. 4, ручка
	# truce_red_calm): прежде правило держало только базу игрока, и красный
	# бил отряды и рабочих игрока в поле. Ответ задетому игроком отряду — да
	if u.faction == Constants.FACTION_ENEMY and truce_red_calm_on():
		if truce_red_provoked(u.squad_id):
			return false
		truce_red_refusals += 1
		return true
	# Постройки — где угодно; рабочие и бойцы — в круге базы. Рабочий в лесу
	# у пня — законная добыча гноллов (охота — штатная механика, qa_ai_scenarios
	# C6): владелец просил не трогать БАЗУ игрока, а не всю его артель
	var shielded: bool = t is Building
	if not shielded:
		shielded = truce_shielded(t.global_position)
	if shielded:
		truce_refusals += 1
	return shielded

## ── ОРДА ПОД ПЕРЕМИРИЕМ НЕ НАЧИНАЕТ (01.12.2026 вечер, ручка truce_horde_calm) ──
## Жалоба: игрок подходит к руднику орды/захватывает его под перемирием —
## гоблины срываются в атаку сами. Пути были: присутствие игрока на руднике
## поднимало Mine.attacked (как удар) и будило охрану, побудка охраны по
## GUARD_MINE_CLEAR, тревога лагеря, авто-агро проснувшихся, авто-агро
## бойцов игрока по спящей охране (её удар будит отряд). Теперь под
## перемирием (и пока война не объявлена) бой с игроком начинает только
## НАРУШЕНИЕ: игрок ударил бойца/отряд орды или охраняемый рудник — отвечает
## задетый отряд (и вся охрана того рудника). Тролли и гноллы — не орда,
## их охота прежняя; красный ИИ этим правилом не затронут
var _thc_frame: int = -1
var _thc_on: bool = false
var _truce_prov: Dictionary = {}     # sid орды → game_ms провокации
var truce_horde_refusals: int = 0    # стендам: цель-игрок не взята ордой
var truce_player_refusals: int = 0   # стендам: мирная орда не взята бойцом игрока без приказа

## Идёт ли «тихое» перемирие с ордой (кэш на физкадр)
func truce_horde_calm() -> bool:
	var f: int = Engine.get_physics_frames()
	if f == _thc_frame:
		return _thc_on
	_thc_frame = f
	_thc_on = _Opt.truce_horde_calm and _Opt.truce_strict and not goblin_war_declared and truce_active()
	return _thc_on

## Боец орды, на которого распространяется перемирие (не тролль и не гнолл)
static func horde_quiet_kind(u: Unit) -> bool:
	return u.faction == Constants.FACTION_GOBLIN and u.stat_id != "gnoll" and u.stat_id != "troll"

## Башня/крыша/баллиста под перемирием не бьёт мирного бойца орды (ТЗ
## 16.12.2026, п. 3-4): задетый отряд (ответ на нарушение) — законная цель
func truce_tower_refuses(t: Node3D) -> bool:
	if not _Opt.truce_tower_calm or not truce_horde_calm():
		return false
	if not (t is Unit) or not is_instance_valid(t):
		return false
	var tu: Unit = t
	return horde_quiet_kind(tu) and not truce_squad_provoked(tu.squad_id)

## Отряд орды задет игроком — ему разрешён ответ на TRUCE_PROVOKE_MS
func truce_provoke(sid: int) -> void:
	if sid > 0:
		_truce_prov[sid] = Unit.game_ms()

func truce_squad_provoked(sid: int) -> bool:
	if sid <= 0:
		return false
	var now: int = Unit.game_ms()
	var pv: Variant = _truce_prov.get(sid)
	if pv != null and now - int(pv) < TRUCE_PROVOKE_MS:
		return true
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	if now - int((sq as Dictionary).get("last_hit_ms", -1000000)) >= TRUCE_PROVOKE_MS:
		return false
	var hb: Variant = (sq as Dictionary).get("last_hit_by")
	if hb == null or not is_instance_valid(hb):
		return false
	var hf: Variant = (hb as Object).get("faction")
	return hf != null and int(hf) == Constants.FACTION_PLAYER

## Боец игрока без приказа (замка) не берёт целью мирную орду: его авто-агро
## по спящей охране у рудника и было «нарушением», которого игрок не делал.
## Бой, уже начатый нарушением (отряд-цель задет игроком), и ответ на удар
## орды (свой отряд задет гоблином) — разрешены
func truce_player_refuses(u: Unit, t: Node3D) -> bool:
	# Боец игрока без приказа не начинает бой с красным под перемирием (ТЗ
	# 02.12.2026, п. 4): ответ, если его отряд задел красный, — разрешён
	if _Opt.truce_red_calm and t is Unit and is_instance_valid(t) \
			and (t as Unit).faction == Constants.FACTION_ENEMY and truce_red_calm_on():
		if truce_red_provoked((t as Unit).squad_id) \
				or _squad_hit_by_faction(u.squad_id, Constants.FACTION_ENEMY):
			return false
		truce_red_player_refusals += 1
		return true
	if not truce_horde_calm() or not is_instance_valid(t):
		return false
	if t is Unit:
		var tu: Unit = t
		if not horde_quiet_kind(tu) or truce_squad_provoked(tu.squad_id):
			return false
	elif not (t is Mine and int(t.get("faction")) == Constants.FACTION_GOBLIN):
		return false
	if u.squad_id > 0:
		var sq: Variant = squads.get(u.squad_id)
		if sq != null and Unit.game_ms() - int((sq as Dictionary).get("last_hit_ms", -1000000)) < TRUCE_PROVOKE_MS:
			var hb: Variant = (sq as Dictionary).get("last_hit_by")
			if hb != null and is_instance_valid(hb):
				var hf: Variant = (hb as Object).get("faction")
				if hf != null and int(hf) == Constants.FACTION_GOBLIN:
					return false
	truce_player_refusals += 1
	return true

## Куда бежит обстреливаемый гоблин: деревня орды, а без неё — логово тролля.
## Vector3.INF — лагеря нет (стенд без деревни)
func goblin_camp_point(_from: Vector3) -> Vector3:
	if main != null and main.get("goblin_ai") != null and _Opt.goblin_village:
		return main.goblin_ai.village
	if troll_lair != null and is_instance_valid(troll_lair):
		return (troll_lair as Node3D).global_position
	return Vector3.INF

## Живых троллей логова
func trolls_alive() -> int:
	if troll_lair == null or not is_instance_valid(troll_lair):
		return 0
	return int(troll_lair.call("trolls_alive"))

## Живых троллей по всем логовам
## ── ВОСКРЕШЕНИЕ ПАВШЕГО (спринт 19, письмо 12) ─────────────────────────────
## Тело из слоя тел (CorpseRenderer) становится бойцом: та же сцена, что у
## найма, сторона и род войск — из записи тела, запас MONK_RES_HP, отряд —
## прежний, если он ещё в реестре (иначе новый). Тело снимается без
## растворения. Возвращает бойца или null
var resurrected_total: int = 0

## ── ГДЕ ВСТАНЕТ ВОСКРЕШЁННЫЙ (ТЗ 14.09.2026, п. 9) ─────────────────────────
## Не у тела, а СРАЗУ В СВОЁМ СЛОТЕ строя: свободное место разметки отряда
## (никто из живых не стоит ближе RAISE_SLOT_FREE_R), ближайшее к телу;
## разметки нет — рядом с центром отряда; отряда нет — у тела. Прежде боец
## вставал у тела с одним HP, монах бежал за ним долечивать, а тот убегал в
## строй — «баг с догонялками» из жалобы
const RAISE_SLOT_FREE_R := 0.45
func raise_spot(corpse, sid_use: int = 0) -> Vector3:
	if corpse == null:
		return Vector3.INF
	var at: Vector3 = corpse.get("pos")
	# sid_use — отряд, КУДА поднимают (усыновивший, см. raise_squad_for);
	# ноль — отряд самого павшего
	var sid: int = sid_use if sid_use > 0 else int(corpse.get("squad_id"))
	var fac: int = int(corpse.get("faction"))
	if sid <= 0 or not squads.has(sid) or int(squads[sid].get("faction", -1)) != fac:
		return Vector3(at.x, 0.0, at.z)
	var sq: Dictionary = squads[sid]
	var live: Array = []
	for m in sq["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
			live.append((m as Unit).global_position)
	# ── ТОЛЬКО ВНУТРИ РАМКИ ОТРЯДА (ТЗ 23.10.2026, второе письмо, п. 2) ──────
	# Свободное место искалось по ВСЕЙ разметке отряда, а разметка остаётся
	# там, куда отряд посылали последним приказом: отряд, дравшийся в 40 м от
	# неё, получал воскрешённого «у леса» (скриншот 23.10). Теперь место — в
	# рамке живого строя (центр + радиус по самому дальнему живому + шаг),
	# проходимое единым предикатом; разметка — первой, потом кольца у центра
	var frame_c := Vector3.INF
	var frame_r := 0.0
	if not live.is_empty() and _Opt.raise_in_frame:
		var lxs: Array = []
		var lzs: Array = []
		for lp0 in live:
			lxs.append((lp0 as Vector3).x)
			lzs.append((lp0 as Vector3).z)
		lxs.sort(); lzs.sort()
		frame_c = Vector3(float(lxs[lxs.size() / 2]), 0.0, float(lzs[lzs.size() / 2]))
		var ds: Array = []
		for lp1 in live:
			ds.append(Vector2((lp1 as Vector3).x - frame_c.x, (lp1 as Vector3).z - frame_c.z).length())
		ds.sort()
		# 90-й процентиль, а не максимум: один оторвавшийся не раздувает рамку
		frame_r = float(ds[mini(ds.size() - 1, int(float(ds.size()) * 0.9))]) + RAISE_FRAME_PAD
	var slots: Array = sq.get("slots", [])
	var best := Vector3.INF
	var bd := INF
	var r2: float = RAISE_SLOT_FREE_R * RAISE_SLOT_FREE_R
	for sl in slots:
		var sp: Vector3 = sl
		if frame_c.x != INF:
			if Vector2(sp.x - frame_c.x, sp.z - frame_c.z).length() > frame_r:
				continue
			if not is_passable(sp.x, sp.z):
				continue
		var taken := false
		for lp in live:
			if Vector2((lp as Vector3).x - sp.x, (lp as Vector3).z - sp.z).length_squared() < r2:
				taken = true
				break
		if taken:
			continue
		var d: float = Vector2(sp.x - at.x, sp.z - at.z).length_squared()
		if d < bd:
			bd = d
			best = Vector3(sp.x, 0.0, sp.z)
	if best.x != INF:
		return best
	if frame_c.x != INF:
		# Кольца у центра рамки: первое свободное и проходимое место, ближайшее
		# к телу; так воскрешённый встаёт в строй, а не на краю поля
		var ring := 0.6
		while ring <= frame_r + 0.01:
			var steps: int = maxi(6, int(TAU * ring / 0.6))
			var cand := Vector3.INF
			var cd := INF
			for k in range(steps):
				var ang: float = TAU * float(k) / float(steps)
				var q0 := Vector3(frame_c.x + cos(ang) * ring, 0.0, frame_c.z + sin(ang) * ring)
				if not is_passable(q0.x, q0.z):
					continue
				var free := true
				for lp2 in live:
					if Vector2((lp2 as Vector3).x - q0.x, (lp2 as Vector3).z - q0.z).length_squared() < r2:
						free = false
						break
				if not free:
					continue
				var dq: float = Vector2(q0.x - at.x, q0.z - at.z).length_squared()
				if dq < cd:
					cd = dq
					cand = q0
			if cand.x != INF:
				raise_in_frame += 1
				return cand
			ring += 0.6
		return frame_c
	if not live.is_empty():
		var c: Vector3 = _centroid_of(squad_members(sid))
		# Рядом с центром, со стороны тела
		var dir: Vector3 = at - c
		dir.y = 0.0
		if dir.length() < 0.01:
			dir = Vector3(1.0, 0.0, 0.0)
		var q: Vector3 = c + dir.normalized() * 1.2
		return Vector3(q.x, 0.0, q.z)
	return Vector3(at.x, 0.0, at.z)

## Запас рамки отряда для места воскрешённого, м
const RAISE_FRAME_PAD := 0.8
var raise_in_frame: int = 0

## ЕСТЬ ЛИ В ОТРЯДЕ МЕСТО ДЛЯ ЕЩЁ ОДНОГО БОЙЦА (разбор партии 29.10.2026):
## живых (и в гарнизоне тоже) меньше штата рода. Крепость доукомплектовывала
## отряд до штата, а монахи в то же время поднимали в него павших с поля —
## отряд выходил из ворот с 72 бойцами при штате 60, и «full» (пик) уезжал
## следом, сдвигая пороги паники. Одиночные агенты (монах) — всегда есть
func squad_has_room(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null or not _Opt.raise_squad_cap:
		return true
	var sq: Dictionary = raw
	if SINGLE_AGENT_TYPES.has(String(sq.get("type", ""))):
		return true
	var n := 0
	for m in (sq["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
	return n < _UCfg.squad_size(String(sq.get("type", "")))

## Тела, не поднятые из-за полного отряда (зонд и стенд)
var raise_refused_full: int = 0

## ── КУДА ПОДНИМАТЬ: ТОЛЬКО В ЖИВОЙ ОТРЯД (ТЗ 05.11.2026, п. 3) ──────────────
## Отряд павшего распущен (выбит до нуля — squad_members() распускает пустой
## прямо в геттере), а монах его тела поднимал: каждому заводился НОВЫЙ отряд
## из одного бойца (new_squad) без разметки, стойки и бонусов — на поле
## вставали «призрачные» одиночки справа от строя, которыми не покомандуешь
## как отрядом (скриншот 012536: четверо копейщиков со своим флажком в
## стороне). Теперь павший встаёт в СВОЙ отряд, а если его нет — в ближайший
## отряд той же стороны и того же рода с местом в штате (RAISE_ADOPT_R);
## некуда — тело лежит дальше. Одиночные агенты (монах) заводят отряд как
## прежде. Ответ: > 0 — отряд; 0 — новый отряд (одиночка); -1 — некуда
const RAISE_ADOPT_R := 30.0
var raise_adopted: int = 0
var raise_refused_nowhere: int = 0

func raise_squad_for(corpse) -> int:
	if corpse == null:
		return -1
	var fac: int = int(corpse.get("faction"))
	var sid: int = int(corpse.get("squad_id"))
	var uid: String = String(corpse.get("unit_id"))
	if sid > 0 and squads.has(sid) and int(squads[sid].get("faction", -1)) == fac:
		return sid if squad_has_room(sid) else -1
	if SINGLE_AGENT_TYPES.has(uid):
		return 0
	var at: Vector3 = corpse.get("pos")
	var best := -1
	var bd: float = RAISE_ADOPT_R * RAISE_ADOPT_R
	for s in squads:
		var sq: Dictionary = squads[s]
		if int(sq.get("faction", -1)) != fac or String(sq.get("type", "")) != uid:
			continue
		if not squad_has_room(int(s)):
			continue
		var c: Vector2 = squad_centre_xz(int(s))
		if not c.is_finite():
			continue
		var d2: float = (c.x - at.x) * (c.x - at.x) + (c.y - at.z) * (c.y - at.z)
		if d2 < bd:
			bd = d2
			best = int(s)
	return best

func raise_fallen(corpse, monk: Node = null) -> Unit:
	tm_ability("resurrect", int((monk as Unit).faction) if monk != null and is_instance_valid(monk) and monk is Unit else -1)
	if corpse == null or main == null or corpses == null:
		return null
	if not bool(corpse.get("raisable")) or int(corpse.get("index")) < 0:
		return null
	var uid: String = String(corpse.get("unit_id"))
	if not Building.PRELOAD_SCENES.has(uid):
		return null
	# Полный отряд павшего не растёт сверх штата — тело остаётся лежать;
	# распущенный — павший уходит в ближайший живой отряд своего рода
	var sid0: int = int(corpse.get("squad_id"))
	var sid: int = raise_squad_for(corpse)
	if sid < 0:
		if sid0 > 0 and squads.has(sid0):
			raise_refused_full += 1
		else:
			raise_refused_nowhere += 1
		return null
	if sid > 0 and sid != sid0:
		raise_adopted += 1
	var fac: int = int(corpse.get("faction"))
	# Поднятый без отряда заводит НОВЫЙ отряд — тот же слот лимита, что и
	# заказ найма (ТЗ 10.12.2026, п. 4): при полном лимите тело остаётся лежать
	if (sid <= 0 or not squads.has(sid)) and fac == Constants.FACTION_PLAYER \
			and pop_limit_enabled \
			and pop_squads_with_orders(fac) + 1 > pop_squad_limit(fac):
		raise_refused_nowhere += 1
		return null
	var at: Vector3 = land_target(raise_spot(corpse, sid))
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	# HP поднятого — ПО ПРОКАЧКЕ МОНАХА (Monk.res_health_frac: 30 %, с 4d/5d
	# — 50 %). Число было написано, но не читалось: вставали всегда с
	# MONK_RES_HP (ТЗ 24.09.2026, п. 12). Без монаха (стенд) — прежнее число
	if monk != null and is_instance_valid(monk) and monk.has_method("res_health_frac"):
		u.current_health = u.max_health * float(monk.call("res_health_frac"))
	else:
		u.current_health = minf(_UCfg.MONK_RES_HP, u.max_health)
	u._soa_push_stats()
	if sid > 0 and squads.has(sid) and int(squads[sid].get("faction", -1)) == fac:
		add_to_squad(sid, u)
		apply_squad_bonuses_to(sid, u)
		# Стойка — как у живых товарищей: поднятый в «Защиту» не должен один
		# стоять в «Атаке» (и наоборот)
		for m in (squads[sid]["members"] as Array):
			if m != null and is_instance_valid(m) and m != u and not (m as Unit).is_dead():
				if (m as Unit).stance != u.stance:
					u.set_stance((m as Unit).stance)
				break
	else:
		var nsid: int = new_squad(fac, uid)
		add_to_squad(nsid, u)
	corpses.remove_now(corpse)
	resurrected_total += 1
	if monk != null and is_instance_valid(monk) and monk.has_method("_res_flash"):
		# Облачко возрождения и материализация поднятого (ТЗ 05.11.2026, п. 9)
		monk.call("_res_flash", u.global_position, u)
	return u

## ── АВТО-ЗАЩИТА БАЗЫ АРТЕЛЬЮ (спринт 19, письмо 12) ────────────────────────
## Рабочего ударили (или он сам взял врага) — соседи в WORKER_RALLY_RADIUS,
## занятые добычей или стоящие без дела, бросают работу и идут на обидчика.
## Только против МАЛОЙ угрозы (не больше WORKER_RALLY_MAX_FOES чужих бойцов
## рядом с обидчиком): на армию толпой с ножами не бросаются. Не чаще раза в
## WORKER_RALLY_GAP_SEC на сторону — иначе каждый удар заново дёргал бы всю
## артель. Строители со стройки не снимаются: стройка дороже
const WORKER_RALLY_RADIUS := 14.0
const WORKER_RALLY_MAX_FOES := 4
const WORKER_RALLY_GAP_SEC := 3.0
var _worker_rally_ms: Dictionary = {}
var worker_rallies: int = 0

## ── РАБОЧИЕ ПРОТИВ ОДИНОЧКИ (ТЗ 17.12.2026, ручка workers_fight_back) ──────
## Можно ли рабочим стороны faction_id драться с foe: чужих у него (вместе с
## ним) не больше WORKER_FIGHT_MAX_FOES в WORKER_FIGHT_FOE_R, своих рабочих в
## WORKER_RALLY_RADIUS не меньше WORKER_FIGHT_MIN_CREW, сам он не туша/тролль.
## Ответ держится на физкадр (артель спрашивает про одного врага пачкой)
const WORKER_FIGHT_MAX_FOES := 2
const WORKER_FIGHT_MIN_CREW := 4
const WORKER_FIGHT_FOE_R := 12.0
var _wfo_frame: int = -1
var _wfo_foe: int = 0
var _wfo_fac: int = -1
var _wfo_ok: bool = false
var worker_fight_checks: int = 0     # стендам

func worker_fight_ok(faction_id: int, foe: Node3D) -> bool:
	if foe == null or not is_instance_valid(foe) or not (foe is Unit) or unit_grid == null:
		return false
	var fu := foe as Unit
	if fu.is_dead() or fu.faction == faction_id or Constants.allied(faction_id, fu.faction):
		return false
	if fu.fine_ring_radius() > 0.0:
		return false
	var pf: int = Engine.get_physics_frames()
	var fid: int = fu.get_instance_id()
	if pf == _wfo_frame and fid == _wfo_foe and faction_id == _wfo_fac:
		return _wfo_ok
	worker_fight_checks += 1
	var fp: Vector3 = fu.global_position
	var foes := 0
	var crew := 0
	var ok := true
	for n in unit_grid.query_radius(fp, WORKER_RALLY_RADIUS):
		if n == null or not is_instance_valid(n):
			continue
		var nu := n as Unit
		if nu == null or nu.is_dead() or nu.garrisoned:
			continue
		if nu.faction == faction_id:
			if nu is Worker:
				crew += 1
		elif not Constants.allied(faction_id, nu.faction):
			var np: Vector3 = nu.global_position
			if (np.x - fp.x) * (np.x - fp.x) + (np.z - fp.z) * (np.z - fp.z) <= WORKER_FIGHT_FOE_R * WORKER_FIGHT_FOE_R:
				foes += 1
				if foes > WORKER_FIGHT_MAX_FOES:
					ok = false
					break
	_wfo_frame = pf
	_wfo_foe = fid
	_wfo_fac = faction_id
	_wfo_ok = ok and crew >= WORKER_FIGHT_MIN_CREW
	return _wfo_ok

func workers_rally(faction_id: int, foe: Node3D, caller: Node = null) -> int:
	if foe == null or not is_instance_valid(foe) or not (foe is Unit):
		return 0
	var fu := foe as Unit
	if fu.is_dead() or fu.faction == faction_id:
		return 0
	# Артель — авто-защита базы ИГРОКА; рабочие ИИ в бой не ходят (Worker.command_attack)
	# — кроме одиночного врага (ТЗ 17.12.2026, ручка workers_fight_back)
	if _Opt.ai_workers_no_fight and faction_id != Constants.FACTION_PLAYER \
			and not (_Opt.workers_fight_back and worker_fight_ok(faction_id, foe)):
		return 0
	var last: int = int(_worker_rally_ms.get(faction_id, -100000))
	if Unit.game_ms() - last < int(WORKER_RALLY_GAP_SEC * 1000.0):
		return 0
	# Малая ли угроза: чужих бойцов у обидчика
	var fp: Vector3 = fu.global_position
	var foes := 0
	for n in unit_grid.query_radius(fp, 12.0):
		if n == null or not is_instance_valid(n):
			continue
		var nu := n as Unit
		if nu == null or nu.is_dead() or nu.faction == faction_id:
			continue
		foes += 1
		if foes > WORKER_RALLY_MAX_FOES:
			return 0
	_worker_rally_ms[faction_id] = Unit.game_ms()
	var sent := 0
	for n2 in unit_grid.query_radius(fp, WORKER_RALLY_RADIUS):
		if n2 == null or not is_instance_valid(n2) or n2 == caller:
			continue
		var w := n2 as Worker
		if w == null or w.is_dead() or w.faction != faction_id or w.garrisoned:
			continue
		if w.state == Unit.State.BUILDING or w.attack_target != null:
			continue
		# Бегущий в укрытие (тревога, «в замок») в драку не зовётся
		if w.retreating or w.shelter_host != null:
			continue
		w.command_attack(fu, true)
		sent += 1
	if sent > 0:
		worker_rallies += 1
	return sent

## ── ОРДА НЕ СНОСИТ КРЕПОСТЬ ИИ-ЛЮДЕЙ (спринт 18, письмо 8) ─────────────────
## Заказ владельца: гоблины бьют отряды, экономику и любые постройки ИИ, но
## его КРЕПОСТЬ (Castle.is_stronghold, не башня) остаётся целой — снос замка
## красного ИИ это прерогатива ИГРОКА (условие победы). Правило ОДНО и
## спрашивается из четырёх мест: приказ атаки бойца (Unit.command_attack и
## переход замка на соседний дом), выбор цели вожаком и командиром штурма и —
## страховкой — сам урон по постройке (Building.take_damage: брызги, снаряд,
## дубина тролля). Крепость игрока орде по-прежнему доступна
static func goblin_may_raze(b: Node) -> bool:
	if b == null or not is_instance_valid(b) or not (b is Building):
		return true
	var bld := b as Building
	if not Constants.is_ai_side(bld.faction):
		return true
	# ── СОЮЗНИК ИГРОКА — НЕ «ДОБЫЧА ИГРОКА» (ТЗ 09.12.2026, п. 6) ────────────
	# Правило бережёт крепость ПРОТИВНИКА для победы игрока. В коопе крепость
	# красного — своя команда: гоблины липли к ней, а урон молча гасился
	# («залипание», полоски HP нет). Союзнику — как игроку: орда её сносит
	if _Opt.ally_keep_raze and Constants.allied(Constants.FACTION_PLAYER, bld.faction):
		return true
	return not (bld.has_method("is_stronghold") and bool(bld.call("is_stronghold")))

## Живых отрядов гноллов от всех пней (с ждущими разморозки) и сколько ещё
## можно выпустить до MAX_STUMP_GNOLLS (ТЗ 14.10.2026, п. 3)
func gnoll_squads_alive_all() -> int:
	var n := 0
	for l in troll_lairs:
		if l != null and is_instance_valid(l) and l.has_method("gnoll_squads_alive"):
			n += int(l.call("gnoll_squads_alive"))
	return n

func gnoll_squads_room() -> int:
	var cap: int = _Spawn.MAX_STUMP_GNOLLS * (_Spawn.LAIR_GUARD_MULT if _Opt.lair_guard_x3 else 1)
	return maxi(cap - gnoll_squads_alive_all(), 0)

func trolls_alive_all() -> int:
	var n := 0
	for l in troll_lairs:
		if l != null and is_instance_valid(l):
			n += int(l.call("trolls_alive"))
	return n

## Логово зачищено (тролли были и все пали)
func troll_lair_cleared() -> bool:
	if troll_lair == null or not is_instance_valid(troll_lair):
		return false
	return bool(troll_lair.call("is_cleared"))

func squad_kills(squad_id: int) -> int:
	if not squads.has(squad_id):
		return 0
	return int(squads[squad_id]["kills"])

func squad_level(squad_id: int) -> int:
	if not squads.has(squad_id):
		return 0
	return int(squads[squad_id]["level"])

## Сколько улучшений ждут выбора игроком
func squad_pending(squad_id: int) -> int:
	if not squads.has(squad_id):
		return 0
	return int(squads[squad_id]["pending"])

## Какой уровень выбирается прямо сейчас (1..max, 0 — выбирать нечего)
func squad_choosing_level(squad_id: int) -> int:
	var p := squad_pending(squad_id)
	if p <= 0:
		return 0
	return squad_level(squad_id) - p + 1

## Суммарный ветеранский бонус отряда по характеристике
## ("attack"/"armor"/"defense"/"speed"/"health")
func squad_bonus(squad_id: int, stat: String) -> float:
	if not squads.has(squad_id):
		return 0.0
	var b: Dictionary = squads[squad_id]["bonuses"]
	return float(b.get(stat, 0.0))

## ЧТО ОТРЯД УЖЕ ВЫБРАЛ: id наград ПО ПОРЯДКУ УРОВНЕЙ (элемент i — выбор,
## сделанный на уровне i+1). Один и тот же id может встретиться несколько раз —
## именно из этого HUD считает стек (II, III, IV) на иконке бонуса.
## Копия, а не сам массив: наружу отдавать внутреннее состояние отряда нельзя
func squad_chosen(squad_id: int) -> Array:
	if not squads.has(squad_id):
		return []
	return (squads[squad_id]["chosen"] as Array).duplicate()

## ═══════════════════════════════════════════════════════════════════════════
## ВЕТЕРАНСТВО ВЫДАЁТСЯ САМО (ТЗ 23.09.2026, п. 2)
## ═══════════════════════════════════════════════════════════════════════════
## Заказ: «убери необходимость кликать по иконкам». Прежде порог опыта копил
## `pending`, панель показывала три карточки ВМЕСТО кнопок стоек, и до клика
## игрока отряд не получал НИЧЕГО — то есть забытый отряд воевал новобранцем
## с флажком ветерана над головой.
##
## Теперь порог сразу применяет фиксированный набор (`vet_auto_step`), а на
## седьмой ступени — ещё и легендарное правило рода войск. `pending` остаётся
## полем отряда: его пишет и читает сохранение, и обнулять его задним числом
## у старых файлов нельзя — но расти ему больше неоткуда.
##
## ГИБЕЛЬ ОТРЯДА В ЭТОТ ЖЕ МИГ БЕЗОПАСНА, и это требование заказа проверено
## здесь, а не понадеявшись: состав читается НАПРЯМУЮ из словаря (не через
## squad_members — тот распускает опустевший отряд прямо в геттере), каждый
## боец проверяется `is_instance_valid` на СЫРОЙ ссылке до приведения типа
## (правило 5), а бонусы отряда копятся в `sq["bonuses"]` независимо от того,
## остался ли в нём хоть кто-то живой: пополнение из замка получит их через
## apply_squad_bonuses_to.
func _grant_auto_veterancy(sid: int, from_lvl: int, to_lvl: int, quiet: bool = false) -> void:
	if not squads.has(sid) or to_lvl <= from_lvl:
		return
	var sq: Dictionary = squads[sid]
	var utype: String = String(sq["type"])
	var b: Dictionary = sq["bonuses"]
	var members: Array = sq["members"]
	for lvl in range(from_lvl + 1, to_lvl + 1):
		# Прибавки по цвету лычек ступени: белые / красные / золотые (легенда — как золотые)
		# Ступени 1-9 — числа; легенда даёт правило (перк ниже), а не цифру
		var step: Dictionary = {} if lvl >= _UCfg.LEGEND_TIER else _UCfg.vet_auto_step(utype, lvl)
		for key in step:
			var short: String = _UCfg.modifier_stat_name(String(key))
			var value: float = float(step[key])
			if value == 0.0:
				continue
			b[short] = float(b.get(short, 0.0)) + value
			for m in members:
				# Правило 5: проверка на СЫРОЙ ссылке, до приведения типа.
				# Боец мог погибнуть в том же кадре, что принёс отряду порог
				if m == null or not is_instance_valid(m):
					continue
				if (m as Unit).is_dead():
					continue
				_apply_bonus_to_unit(m, short, value)
		# ── СЕДЬМАЯ СТУПЕНЬ ДАЁТ ПРАВИЛО, А НЕ ЦИФРУ ──────────────────────
		# Легендарный перк ложится в тот же список `chosen`, из которого его
		# читают и сохранение, и слово битов (squad_has_perk) — второго
		# хранилища под него в проекте нет и заводить нельзя
		var legend: String = _UCfg.vet_auto_legend(utype)
		if lvl >= _UCfg.VET_BANNER_TIERS.size() and legend != "":
			var chosen: Array = sq["chosen"]
			if not (legend in chosen):
				chosen.append(legend)
		# Запись о выданной ступени: панель наград читает `chosen`, и без неё
		# ряд заслуг у ветерана остался бы пустым
		if lvl < _UCfg.VET_BANNER_TIERS.size():
			(sq["chosen"] as Array).append("auto_%d" % lvl)
	sq["level"] = to_lvl
	# pending не трогаем: он и так ноль, а у загруженной старой партии может
	# быть ненулевым — там игрок доберёт награды прежним путём
	refresh_squad_banner(sid)
	vet_auto_grants += 1
	# Ранг «с рождения» (волна орды по часам) — без свечения и «+XP»
	if quiet:
		return
	# Золотое свечение бойцов (ТЗ 16.11.2026) — параллельно знамени и «+XP»,
	# от тумблера маркеров не зависит
	if _Opt.vet_gold_glow:
		squad_gold_glow(sid)
	# Экспериментальные маркеры: «+XP Level» со знаменем, «дзынь» и клич
	if _GSm.float_markers():
		var fm := float_markers()
		if fm != null:
			fm.squad_level_up(sid, to_lvl)

## Сколько раз ветеранство выдавалось автоматически — стендам
var vet_auto_grants: int = 0

## ── РАНГ ОТРЯДУ ОРДЫ С РОЖДЕНИЯ (ТЗ 03.12.2026, ручка horde_wave_vet) ──
## Та же лестница прибавок, что за убийства (_grant_auto_veterancy), тихо; счёт
## убийств поднимается до порога ранга — дальше отряд растёт убийствами как обычно.
## Ранг не опускается никогда. true — ранг поднят
var horde_ranks_granted: int = 0
func raise_squad_rank(sid: int, to_lvl: int) -> bool:
	if not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	var utype: String = String(sq["type"])
	var cur: int = int(sq["level"])
	to_lvl = mini(to_lvl, _UCfg.max_veteran_level(utype))
	if to_lvl <= cur:
		return false
	var need: int = _UCfg.veteran_threshold(utype, to_lvl)
	if int(sq["kills"]) < need:
		sq["kills"] = need
	_grant_auto_veterancy(sid, cur, to_lvl, true)
	horde_ranks_granted += to_lvl - cur
	return true

## Весь отряд загорается золотом (повышение ранга). Состав — напрямую из
## словаря: squad_members() распускает опустевший отряд прямо в геттере
func squad_gold_glow(sid: int) -> int:
	var raw: Variant = squads.get(sid)
	if raw == null or army == null:
		return 0
	army.set_gold_glow(_UCfg.VET_GLOW_SEC, _UCfg.VET_GLOW_FADE_SEC, _UCfg.VET_GLOW_RISE_SEC, _UCfg.VET_GLOW_PEAK)
	var n := 0
	for u in ((raw as Dictionary)["members"] as Array):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			(u as Unit).gold_glow()
			n += 1
	return n

## ═══════════════════════════════════════════════════════════════════════════
## ЛЫЧКИ СВЕРХ ЛЕГЕНДЫ (ТЗ 25.10.2026, блок 3)
## ═══════════════════════════════════════════════════════════════════════════
## Легендарный отряд копит опыт дальше и берёт до LEGEND_EXTRA_MAX ступеней
## престижа по растущим порогам (unit_stats_config.legend_extra_threshold).
## Первые LEGEND_EXTRA_BONUS_MAX — ещё ступень прибавок рода (тем же путём,
## что у порога ветеранства); отряд, НЕСУЩИЙ штандарт игрока (элита/реликвия),
## получает с ними и уровень элиты +1 (аура реликвии). На знамени ступень —
## хвост под золотом (BannerArt.legend_tail_spec), одна шкала у всех: цветных
## мини-флажков и бордового отростка под золотом больше нет (ТЗ 28.10.2026).
## Счётчик — legend_extra, живёт в записи отряда и в сохранении
var legend_extra_grants: int = 0

## Ступень престижа легенды на знамени отряда (0..LEGEND_EXTRA_MAX)
func squad_legend_marks(sid: int) -> int:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return 0
	return int((sq as Dictionary).get("legend_extra", 0))

func _check_legend_extra(sid: int) -> void:
	var sq: Dictionary = squads[sid]
	# Орда: престиж легенды — только знак (шевроны рваного штандарта), без
	# прибавок (ТЗ 29.10.2026, скетч владельца)
	var gob: bool = int(sq["faction"]) == Constants.FACTION_GOBLIN
	if gob and not _Opt.goblin_legend_marks:
		return
	var utype: String = String(sq["type"])
	if int(sq["level"]) < _UCfg.max_veteran_level(utype):
		return
	var have: int = int(sq.get("legend_extra", 0))
	if have >= _UCfg.LEGEND_EXTRA_MAX:
		return
	var want: int = _UCfg.legend_extra_for_kills(utype, int(sq["kills"]))
	if want <= have:
		return
	var step: Dictionary = _UCfg.vet_auto_step(utype, _UCfg.LEGEND_TIER)
	var b: Dictionary = sq["bonuses"]
	var members: Array = sq["members"]
	for _k in range(have, want):
		# Сверх LEGEND_EXTRA_BONUS_MAX — только знак на знамени (ТЗ 27.10.2026,
		# третье письмо, п. 5): прибавок и роста штандарта нет
		if gob or _k >= _UCfg.LEGEND_EXTRA_BONUS_MAX:
			legend_extra_grants += 1
			continue
		for key in step:
			var short: String = _UCfg.modifier_stat_name(String(key))
			var value: float = float(step[key])
			if value == 0.0:
				continue
			b[short] = float(b.get(short, 0.0)) + value
			for m in members:
				# Правило 5: на сырой ссылке, до приведения
				if m == null or not is_instance_valid(m):
					continue
				if (m as Unit).is_dead():
					continue
				_apply_bonus_to_unit(m, short, value)
		# Личный опыт штандарт не растит (ТЗ 29.10.2026): его уровень — только
		# от общего опыта (RelicManager._grant_standard)
		if squad_elite(sid) and not _Opt.standard_squad:
			sq["elite_lvl"] = int(sq.get("elite_lvl", 1)) + 1
			var rm = relic_mgr()
			if rm != null:
				var r: Variant = rm.relic_of_squad(sid)
				if r != null:
					(r as Dictionary)["level"] = int((r as Dictionary)["level"]) + 1
					rm._refresh_visual(r)
		legend_extra_grants += 1
	sq["legend_extra"] = want
	refresh_squad_banner(sid)

## +1 УРОВЕНЬ ОТРЯДУ ВНЕ ОЧЕРЕДИ (реликвия, ТЗ 10.10.2026). Путь ТОТ ЖЕ, что у
## порога убийств (_grant_auto_veterancy), счёт убийств подтягивается до
## порога нового уровня — иначе следующий же порог выдал бы его второй раз.
## false — отряд уже на потолке званий
func grant_squad_level(sid: int) -> bool:
	if not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	var utype: String = String(sq["type"])
	var cur: int = int(sq["level"])
	if cur >= _UCfg.max_veteran_level(utype):
		# ── ШТАНДАРТ ЛЕГЕНДЕ (ТЗ 25.10.2026, блок 3) ─────────────────────
		# Ступени расти некуда, но выдать свой штандарт легендарным игрок
		# вправе: признак элиты и уровень элиты +1 (аура реликвии). На знамени
		# легенды это не рисуется — золотой квадрат чист (ТЗ 28.10.2026).
		# Ответ по-прежнему false: ступень не выдана
		if int(sq["faction"]) == Constants.FACTION_GOBLIN:
			return false
		sq["elite"] = true
		sq["elite_lvl"] = int(sq.get("elite_lvl", 0)) + 1
		refresh_squad_banner(sid)
		return false
	var need: int = _UCfg.veteran_threshold(utype, cur + 1)
	if int(sq["kills"]) < need:
		sq["kills"] = need
	# Реликвия — личное решение игрока об ЭТОМ отряде: с неё отряд носит
	# красный штандарт элиты (ТЗ 13.10.2026, письмо 7). Признак ставится ДО
	# раздачи ступени — та перестраивает знамя
	sq["elite"] = true
	# Уровень элиты — римская цифра на штандарте (ТЗ 22.10.2026): каждая
	# реликвия этому отряду поднимает его на ступень
	sq["elite_lvl"] = int(sq.get("elite_lvl", 0)) + 1
	_grant_auto_veterancy(sid, cur, cur + 1)
	return true

## ═══════════════════════════════════════════════════════════════════════════
## ИНДИВИДУАЛЬНОЕ ЗВАНИЕ ОТРЯДА — КРАСНЫЙ ШТАНДАРТ (ТЗ 13.10.2026, письмо 7)
## ═══════════════════════════════════════════════════════════════════════════
## ТЗ 12.10.2026 заменило ВСЕ знамёна римским штандартом, и он доставался
## каждому отряду, перешагнувшему первый порог убийств, — «автоматическая
## выдача всем подряд». Теперь общее ветеранство (пороги убийств,
## _grant_auto_veterancy) рисуется прежней шкалой вымпелов, а красный
## штандарт — ТОЛЬКО у отряда с индивидуальным званием:
##   • игрок отметил ОТРЯД реликвией (grant_squad_level, RelicManager);
##   • игрок выбрал ОТРЯДУ награду своей рукой (apply_veteran_choice — путь
##     старых партий с pending);
##   • отряд дошёл до ВЫСШЕГО ранга (легендарный перк; выключается ручкой
##     unit_stats_config.ELITE_BANNER_AT_TOP_RANK);
##   • внешняя система (ачивки отряда) поставила признак set_squad_elite.
## Признак живёт в записи отряда (`elite`), сохраняется и переживает загрузку.
## Пополнение и гибель носителя знамя не трогают: это свойство ОТРЯДА
func squad_elite(sid: int) -> bool:
	if not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	# ── ШТАНДАРТ — ИСКЛЮЧИТЕЛЬНО «ЛЕГЕНДАРНЫМ» (ТЗ 20.10.2026, блок 8) ──────
	# Индивидуальное звание (реликвия, награда рукой игрока — признак "elite"
	# в записи) штандарта больше не даёт: заказ «увеличенный красный
	# вертикальный штандарт — исключительно легендарным отрядам». Признак
	# в записи остаётся (сохранения, стенды), знамя от него не зависит.
	# У орды штандартов нет вовсе — у неё рваные «язычки»
	# ── РАЗВОРОТ (ТЗ 22.10.2026, блок 1): ШТАНДАРТ — ТОЛЬКО ЭЛИТЕ ИГРОКА ──
	# «Выдаётся исключительно при присвоении отряду персонального элитного
	# статуса игроком, не за обычные лычки»: признак "elite" (реликвия,
	# награда его рукой, set_squad_elite) снова решает всё; высший ранг
	# по убийствам несёт обычный вымпел шкалы
	if int(sq.get("faction", 0)) == Constants.FACTION_GOBLIN:
		return false
	return bool(sq.get("elite", false))

## Уровень реликвии, которую несёт живой боец отряда (0 — не несёт). Менеджер
## реликвий не заводится ради вопроса: нет его — нет и реликвий
func squad_relic_level(sid: int) -> int:
	if _relic_mgr == null or not is_instance_valid(_relic_mgr):
		return 0
	var r: Variant = _relic_mgr.relic_of_squad(sid)
	return 0 if r == null else int((r as Dictionary)["level"])

## Уровень элиты отряда — римская цифра на бордовом штандарте (0 — не элита)
func squad_elite_level(sid: int) -> int:
	if not squad_elite(sid):
		return 0
	return maxi(1, int((squads[sid] as Dictionary).get("elite_lvl", 1)))

## Поставить/снять индивидуальное звание (ачивки отряда, стенды). Знамя
## перестраивается сразу
func set_squad_elite(sid: int, on: bool) -> void:
	if not squads.has(sid):
		return
	squads[sid]["elite"] = on
	if on and int(squads[sid].get("elite_lvl", 0)) <= 0:
		squads[sid]["elite_lvl"] = 1
	refresh_squad_banner(sid)

# ═════════════════════════════════════════════════════════════════════════════
# ТРЕВОГА: РАБОЧИЕ В ЗАМОК (ТЗ 20.10.2026, блок 5)
# ═════════════════════════════════════════════════════════════════════════════
## Кнопка-колокол в панели замка: все рабочие фракции бегут в БЛИЖАЙШУЮ свою
## крепость и прячутся там в общий слот (Castle.shelter); повторный клик —
## выходят из всех замков и возвращаются к прежней работе. Рабочие внутри
## рудников (Mine) не трогаются — они уже под крышей. Отдельно от колокола —
## персональная команда рабочего «в замок» (тот же shelter_workers по
## выделению; колокол при этом не взводится)
var worker_alert: Dictionary = {}     # фракция → bool

func worker_alert_on(p_faction: int) -> bool:
	return bool(worker_alert.get(p_faction, false))

func toggle_worker_alert(p_faction: int) -> bool:
	var on: bool = not worker_alert_on(p_faction)
	worker_alert[p_faction] = on
	if on:
		var all: Array = []
		for u in get_tree().get_nodes_in_group("workers"):
			if u is Worker and is_instance_valid(u) and (u as Unit).faction == p_faction \
					and not (u as Unit).is_dead() and not (u as Unit).garrisoned:
				all.append(u)
		shelter_workers(all)
	else:
		_shelter_q.clear()
		for c in strongholds_of(p_faction):
			c.call("shelter_release", -1)
	return on

## Отправить рабочих в ближайшую крепость. Возвращает, скольких отправили
func shelter_workers(workers: Array) -> int:
	# КОЛОКОЛ ПОРЦИЯМИ (партия .exe 01.12.2026, ручка shelter_slice): 70 рабочих
	# по два command_move в обработчике клика — «ввод 28.8 мс», кадр 45 мс.
	# Первая порция уходит сразу, остальные — по SHELTER_SLICE_N за кадр (рабочий стоит ~1 мс в редакторе)
	if _Opt.shelter_slice and workers.size() > SHELTER_SLICE_N:
		var head: Array = workers.slice(0, SHELTER_SLICE_N)
		_shelter_q.append_array(workers.slice(SHELTER_SLICE_N))
		return _shelter_now(head) + workers.size() - SHELTER_SLICE_N
	return _shelter_now(workers)

const SHELTER_SLICE_N := 3
var _shelter_q: Array = []

func _shelter_drain() -> void:
	var part: Array = _shelter_q.slice(0, SHELTER_SLICE_N)
	_shelter_q = _shelter_q.slice(SHELTER_SLICE_N)
	_shelter_now(part)

func _shelter_now(workers: Array) -> int:
	var sent := 0
	for u in workers:
		var w := u as Worker
		if w == null or not is_instance_valid(w) or w.is_dead() or w.garrisoned:
			continue
		var host: Node3D = nearest_stronghold(w.faction, w.global_position)
		if host == null:
			continue
		var snap: Dictionary = w.shelter_snapshot()
		# Поход отменяет работу (command_move), поэтому снимок — ДО него.
		# Бегом и В РЕЖИМЕ ОТХОДА (ТЗ 22.10.2026, блок 2): удар всадника не
		# перебивает поход ответом, авто-агро и артель его не трогают
		w.command_move(w.global_position, false, Vector3.ZERO, false, false, false)
		probes.ctx = "worker_shelter"     # источник отхода зонду (колокол / «В замок»)
		w.begin_retreat()
		probes.ctx = ""
		w.command_move(host.call("deposit_point"), false, Vector3.ZERO, true, false, true)
		w.shelter_task = snap
		w.shelter_host = host
		host.call("shelter_expect", w)
		sent += 1
	return sent

func strongholds_of(p_faction: int) -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(p_faction)):
		if b is Castle and is_instance_valid(b) and not (b as Building).is_dead() \
				and (b as Castle).is_stronghold():
			out.append(b)
	return out

func nearest_stronghold(p_faction: int, at: Vector3) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for c in strongholds_of(p_faction):
		var d: float = (c as Node3D).global_position.distance_squared_to(at)
		if d < bd:
			bd = d
			best = c
	return best

## Сколько рабочих фракции укрыто во всех крепостях
func shelter_total(p_faction: int) -> int:
	var n := 0
	for c in strongholds_of(p_faction):
		n += int(c.call("shelter_count"))
	return n

## ── РЕЛИКВИИ-ШТАНДАРТЫ И КОПИЛКА ОПЫТА АРМИИ (scripts/RelicManager.gd) ────
const _RelicManagerS := preload("res://scripts/RelicManager.gd")
var _relic_mgr: Node = null

func relic_mgr() -> Node:
	if _relic_mgr == null or not is_instance_valid(_relic_mgr):
		_relic_mgr = _RelicManagerS.new()
		_relic_mgr.name = "RelicManager"
		add_child(_relic_mgr)
	return _relic_mgr

## Применить выбор игрока. choice_index — номер кнопки 0..4.
## false — выбирать нечего или индекс вне списка.
func apply_veteran_choice(squad_id: int, choice_index: int) -> bool:
	# Сетевой клиент: награду выдаёт хост, сюда она вернётся строкой ветеранства
	if _Opt.net_world and net_cmd("vet", {"sid": squad_id, "i": choice_index}):
		return true
	var lvl := squad_choosing_level(squad_id)
	if lvl <= 0:
		return false
	var choices: Array = _UCfg.veteran_choices(String(squads[squad_id]["type"]), lvl)
	if choice_index < 0 or choice_index >= choices.size():
		return false
	var c: Dictionary = choices[choice_index]
	var sq: Dictionary = squads[squad_id]
	var b: Dictionary = sq["bonuses"]
	# ── НАГРАДА — ЭТО НАБОР МОДИФИКАТОРОВ, А НЕ ОДНА ПАРА ───────────────────
	# Таблица наград расписана тем же шаблоном, что и узлы кузницы (все ключи,
	# ненужное нулём), и вправе дать сразу несколько прибавок. Раньше здесь
	# читалась одна пара stat/value, то есть вторая прибавка в таблице просто не
	# сработала бы — молча, что хуже всего
	var mods: Dictionary = _UCfg.nonzero_modifiers(c)
	var stat: String = String(c.get("stat", ""))
	for key in mods:
		var short: String = _UCfg.modifier_stat_name(String(key))
		var value: float  = float(mods[key])
		b[short] = float(b.get(short, 0.0)) + value
		for m in squad_members(squad_id):
			_apply_bonus_to_unit(m, short, value)
	(sq["chosen"] as Array).append(String(c.get("id", stat)))
	sq["pending"] = int(sq["pending"]) - 1
	# ── НАГРАДА ВЕТЕРАНСТВА ШТАНДАРТА НЕ ДАЁТ (ТЗ 23.10.2026, п. 5) ─────────
	# Здесь ставился признак "elite": награды отрядам ИИ, стартовым и
	# подкреплениям (Main.grant_squad_veterancy) и ветеранам из найма идут
	# этим же путём, и бордовые штандарты носила половина армии «просто так».
	# Штандарт — только за общий опыт армии (реликвия, RelicManager), его
	# вручают рукой — игрок, а красный ИИ своему лучшему отряду (add_ai_xp).
	# Разворот «награда рукой — элита» ТЗ 22.10.2026 по явному ТЗ
	refresh_squad_banner(squad_id)
	return true

## Выдать бойцу ОДИН бонус. HP поднимается сразу и максимуму, и текущему —
## его, в отличие от остальных, нельзя прочитать «вживую» при ударе
func _apply_bonus_to_unit(unit: Node, stat: String, value: float) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	match stat:
		"attack":  unit.vet_attack  += value
		"armor":   unit.vet_armor   += value
		"defense": unit.vet_defense += value
		"speed":   unit.vet_speed   += value
		"health":
			unit.max_health     += value
			unit.current_health += value
		# ── ОСТАЛЬНЫЕ КЛЮЧИ ШАБЛОНА ─────────────────────────────────────────
		# Пишутся ПРЯМО В ПОЛЯ бойца — тем же приёмом, что и запас HP, и по той
		# же причине: эти числа читаются в горячих ветках, и заводить под каждое
		# отдельное поле vet_* значило бы платить за них в каждом кадре
		"range":    unit.attack_range    += value
		"cooldown": unit.attack_cooldown = maxf(
			unit.attack_cooldown - value, _UCfg.MIN_COOLDOWN)
		"push":     unit.push_force += value
		"morale":
			unit.morale += value
			morale_epoch += 1
		# Кучность и темп добычи полей не имеют — держим их на бойце числом
		"spread":   unit.vet_spread += value
		# Откат способности — доля (ТЗ 23.09.2026, авто-ветеранство)
		"rage_cd":  unit.vet_rage_cd += value
		"carry":
			if unit.has_method("carry_capacity"):
				unit.gather_amount += value
		"gather":   unit.vet_gather += value
	# Ветеранские прибавки меняют то, что лежит в строке ядра армии
	unit._soa_push_stats()

## Выдать НОВОБРАНЦУ все бонусы, уже заслуженные отрядом.
## Нужно пополнению из замка: доукомплектованные модели не должны быть слабее
func apply_squad_bonuses_to(squad_id: int, unit: Node) -> void:
	if not squads.has(squad_id):
		return
	var b: Dictionary = squads[squad_id]["bonuses"]
	for key in b:
		_apply_bonus_to_unit(unit, String(key), float(b[key]))

## УЗЕЛ ЗНАМЕНИ ЖИВЁТ В МИРЕ, А НЕ НА БОЙЦЕ (почему — см. SquadBanner). Точка
## у него — точка КОНКРЕТНОГО бойца-знаменосца, и обновляется она каждый кадр
## (см. _update_squad_banners).
## ── ЗАЖЕЧЬ / ОБНОВИТЬ ЗНАМЯ ОТРЯДА ─────────────────────────────────────────
## Зовётся по СОБЫТИЯМ: отряд получил звание, состав изменился, партия
## перезапущена. Покадрового пути здесь нет — за знаменосцем знамя ездит в
## _update_squad_banners.
##
## У знамени есть НОСИТЕЛЬ, и его надо выбрать (см. _assign_bearer): знамя стоит
## не над отрядом, а в руках конкретного бойца
func refresh_squad_banner(squad_id: int) -> void:
	if not squads.has(squad_id):
		return
	var sq: Dictionary = squads[squad_id]
	var lvl: int = int(sq["level"])
	var banner = sq.get("banner")
	var members := squad_members(squad_id)
	# ── БЕЛЫЙ ФЛАГ — СОСТОЯНИЕ ЭТОГО ЖЕ УЗЛА, А НЕ ВТОРОЙ ФЛАГШТОК ──────────
	# Разбор жалобы «юнит с двумя флагами» — в шапке SquadBanner.shown_white.
	# Здесь важно другое: узел нужен отряду в ДВУХ случаях, а не в одном —
	# у ветерана он есть всегда, у новобранца заводится на время паники и
	# исчезает вместе с ней. Отсюда и оба условия ниже
	var white: bool = squad_panicked(squad_id)
	# Отряд свинобосса носит знамя полководца и без звания (ТЗ 28.10.2026)
	var boss: bool = bool(sq.get("boss", false))
	# Штандарт за общий опыт вешается и новобранцам (ТЗ 29.10.2026)
	var std_own: bool = _Opt.standard_squad and squad_elite(squad_id)
	if (lvl <= 0 and not white and not boss and not std_own) or members.is_empty():
		if banner != null and is_instance_valid(banner):
			banner.queue_free()
		sq["banner"] = null
		sq["bearer"] = null
		return
	# Носитель мог выбыть между событиями (гарнизон, смерть в том же кадре)
	if squad_bearer(squad_id) == null:
		_assign_bearer(squad_id)
	# Штандарт элиты или вымпел общего ветеранства (ТЗ 13.10.2026, письмо 7)
	var elite: bool = squad_elite(squad_id)
	var elite_lvl: int = squad_elite_level(squad_id)
	var goblin: bool = int(sq.get("faction", 0)) == Constants.FACTION_GOBLIN
	var side: int = _BannerArt.side_of(int(sq.get("faction", 0)))
	var flags: int = squad_legend_marks(squad_id)
	# ── ПОДОБРАННАЯ РЕЛИКВИЯ СРАСТАЕТСЯ СО ЗНАМЕНЕМ ОТРЯДА (ТЗ 26.10.2026) ──
	# Скриншот владельца: над отрядом-ветераном, подобравшим чужую (павшую)
	# реликвию, торчали ДВА флага — штандарт «I» над носителем и вымпел
	# ветеранства над знаменосцем. Теперь знамя отряда само становится
	# штандартом с уровнем реликвии (лычки — на полотнище), у легенды —
	# только в записи (золотой квадрат чист, ТЗ 28.10.2026), у орды — штандартом вместо
	# язычков (трофей старше лоскута). Узел реликвии при этом не рисуется
	# (RelicManager._process). Отряд без звания знамени не имеет — там
	# реликвия висит своим узлом, как прежде: флагшток всё равно один
	var relic_lvl: int = squad_relic_level(squad_id) if _Opt.relic_merge_banner else 0
	if relic_lvl > 0:
		elite = true
		elite_lvl = maxi(elite_lvl, relic_lvl)
		goblin = false
	# Знамя полководца — ВСЕГДА зелёный штандарт орды (ТЗ 02.11.2026): реликвия
	# снимала признак орды, и цвет стороны (0 — синий игрока) красил его синим
	if boss and _Opt.boss_rag_banner:
		goblin = true
	if banner != null and is_instance_valid(banner):
		# Уже висит. Но отряд мог подрасти в звании (тогда картинку надо
		# ПЕРЕСТРОИТЬ, иначе на пятом уровне так и висел бы вымпел первого),
		# получить индивидуальное звание или запаниковать/успокоиться — тогда
		# меняется лента
		if white and _Opt.panic_garland:
			if not banner.garland_on():
				banner.garland_prepare(lvl, elite, goblin, elite_lvl, flags, boss, side)
		elif white:
			banner.show_white(lvl, goblin)
		elif bool(banner.shown_white) or int(banner.shown_level) != lvl \
				or bool(banner.shown_elite) != elite or int(banner.shown_elite_lvl) != elite_lvl \
				or int(banner.shown_flags) != flags or bool(banner.shown_goblin) != goblin \
				or bool(banner.shown_boss) != boss or int(banner.shown_side) != side:
			banner.build(lvl, elite, goblin, elite_lvl, flags, boss, side)
		banner.squad_id = squad_id
		return
	var host: Node = main if main != null and is_instance_valid(main) else null
	if host == null:
		# Мира ещё нет (стенд поднимает отряды до сцены) — попробуем в следующий раз
		return
	var fresh: MeshInstance3D = _SquadBanner.create(maxi(lvl, 1), elite, goblin, elite_lvl, flags, boss, side)
	fresh.squad_id = squad_id
	if white and _Opt.panic_garland:
		fresh.garland_prepare(lvl, elite, goblin, elite_lvl, flags, boss, side)
	elif white:
		fresh.show_white(lvl, goblin)
	host.add_child(fresh)
	sq["banner"] = fresh

## Центр масс отряда — СРЕДНЕЕ координат всех выживших, без весов.
## Публичный: тем же числом пользуется HUD (карточка отряда) и стенды
func squad_centroid(squad_id: int) -> Vector3:
	var members := squad_members(squad_id)
	if members.is_empty():
		return Vector3.ZERO
	return _centroid_of(members)

## ЦЕНТР МАСС ОТРЯДА — ПО УЗЛАМ, А НЕ ПО СТРОКАМ ЯДРА АРМИИ.
##
## Пробовалось читать строки: они дешевле, потому что не трогают свойство
## global_position. Но строки обновляются с частотой пересчёта коридоров (раз в
## CORRIDOR_TTL_MS), и метка отряда начинала отставать от строя примерно на
## 0.2 м — стенд qa_vet #4 это поймал сразу. Выигрыша при этом замер не
## показал вовсе: метка над отрядом двигалась раз в несколько кадров, и в
## массовом бою их вклад теряется в шуме.
##
## Итог: платить отставанием картинки за неизмеримую экономию незачем. Строки
## понадобятся здесь тогда, когда они станут обновляться каждый кадр сами —
## то есть в Фазе 2, когда из них будет перестраиваться пространственная сетка
## ── ЦЕНТР ОТРЯДА — МЕДИАНА, А НЕ СРЕДНЕЕ АРИФМЕТИЧЕСКОЕ (заказ владельца) ───
##
## Среднее устойчиво ровно до тех пор, пока отряд стоит одним куском. Стоит
## строю растянуться или расколоться на две группы — а именно это и происходит
## в бою, когда часть бойцов ушла в свалку, а часть осталась, — и среднее
## уезжает В ПУСТОЕ ПОЛЕ РОВНО МЕЖДУ НИМИ. На скриншотах владельца это видно
## буквально: метка отряда стоит в чистом поле, а отряда под ней нет.
## Туда же попадала точка залпа, точка сбора и цель прицеливания.
##
## Медиана по каждой оси отдельно (не геометрическая) — она стоит одну
## сортировку на отряд вместо итеративного решения, а от выброса защищает так
## же: половина отряда всегда по одну сторону от неё, половина по другую, и
## «пустой середины» между двумя кучами не возникает — точка садится на
## бо́льшую из них.
##
## Цена: сортировка ≤60 чисел раз в несколько кадров на отряд.
func _centroid_of(members: Array) -> Vector3:
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for m in members:
		var u := m as Node3D
		if u == null or not is_instance_valid(u):
			continue
		# Под неподвижным World локальная точка = мировая (правило 2; клик
		# группе 86 отрядов читал global_position 2580 раз — ТЗ 14.11.2026)
		var uu := u as Unit
		var p: Vector3 = uu.position if (uu != null and uu._local_xform) else u.global_position
		xs.append(p.x)
		zs.append(p.z)
	var n: int = xs.size()
	if n == 0:
		return Vector3.ZERO
	if n <= 2:
		# На одном-двух бойцах медиана и среднее совпадают по смыслу, а сортировка
		# только тратит время
		var ax := 0.0
		var az := 0.0
		for i in range(n):
			ax += xs[i]
			az += zs[i]
		var mx0: float = ax / float(n)
		var mz0: float = az / float(n)
		return Vector3(mx0, get_terrain_height(mx0, mz0), mz0)
	xs.sort()
	zs.sort()
	var h: int = n >> 1
	var mx: float
	var mz: float
	if n % 2 == 1:
		mx = xs[h]
		mz = zs[h]
	else:
		mx = (xs[h - 1] + xs[h]) * 0.5
		mz = (zs[h - 1] + zs[h]) * 0.5
	# Высота — у РЕЛЬЕФА под точкой: медиана может прийтись туда, где никто не
	# стоит, и брать высоту у случайного бойца было бы неверно
	return Vector3(mx, get_terrain_height(mx, mz), mz)


## РАСФОРМИРОВАТЬ ОТРЯД. Единственное место, где запись уходит из `squads`.
##
## Здесь стоял голый squads.erase(), и метка ветеранства ПЕРЕЖИВАЛА отряд: она
## висит отдельным узлом в мире, а не на бойце, поэтому гибель последнего бойца
## её не уносила — она оставалась лежать на камнях навсегда. Это касается ОБОИХ
## случаев из отчёта: и когда награда уже была взята, и когда она только
## появилась, а игрок не успел кликнуть, — узел в обоих один и тот же.
##
## СО ЗНАМЁНАМИ ДОБАВИЛОСЬ ВТОРОЕ ДЕЙСТВИЕ, и порядок в нём важен: узел знамени
## снимается, но САМО ЗНАМЯ остаётся на поле — уже слотом в слое тел
## (см. _drop_squad_banner). Уронить его надо ДО очистки словаря: и уровень
## отряда, и точка, где пал последний, лежат в этом же словаре
## ── ОТРЯД ВЫБИТ: КТО НАД НИМ СМЕЁТСЯ (спринт 18) ─────────────────────────
## Зовётся ДО _disband_squad — словарь отряда ещё цел (тип, сторона).
## Хор орды: последний ВОИН отряда игрока (не рабочий) погиб в обзоре
## какого-нибудь гоблина — четыре смеха разом в точке гибели. Звук идёт ТЕПЕРЬ,
## пока точка освещена обзором павшего: маска тумана закроется тактом позже.
## Клич тролля: отряд или рабочий противника добит троллем — «ха-ха» у туши
var laugh_events: int = 0           # для стендов
var troll_victory_events: int = 0
var troll_victory_played: int = 0
var laugh_suppressed: int = 0
func _on_squad_wiped(sid: int, sq: Dictionary, last: Unit, at: Vector3) -> void:
	if at == Vector3.INF or last == null:
		return
	var fac: int = int(sq.get("faction", -1))
	var kind: String = String(sq.get("type", ""))
	var killer_raw: Variant = last._slain_by
	if killer_raw != null and is_instance_valid(killer_raw) and killer_raw is Unit:
		var ku := killer_raw as Unit
		# ── ПОБЕДА МЕЧНИКОВ (ТЗ 19.09.2026 «Audio System Update»): добил
		# последнего в чужом отряде мечник — «Excited» в момент гибели ────
		if ku.stat_id == "warrior" and not ku.is_dead() and int(ku.faction) != fac:
			knight_victory_events += 1
			AudioManager.play_3d("knight_victory", ku.global_position)
		if ku.stat_id == "troll" and fac != Constants.FACTION_GOBLIN and not ku.is_dead():
			# Событие считается всегда (стенды), звук — с шансом (ТЗ 18.09.2026:
			# втрое реже); жребий из своего генератора звука
			troll_victory_events += 1
			if AudioManager.rng.randf() < _GobCfgGM.TROLL_VICTORY_CHANCE:
				troll_victory_played += 1
				AudioManager.play_3d("troll_victory", ku.global_position)
	if fac != Constants.FACTION_PLAYER or SINGLE_AGENT_TYPES.has(kind):
		return
	# ── СМЕХ — ТОЛЬКО ЗА УБИЙСТВО ГОБЛИНОМ И ТОЛЬКО В МАЛОЙ СТЫЧКЕ (спринт 20) ─
	# Прежде хор звучал над любым выбитым отрядом игрока, у которого в обзоре
	# оказался хоть один гоблин, — то есть и над тем, кого добил красный ИИ
	# или тролль. Теперь добивший — ГОБЛИН (сторона орды, не тролль), а орды
	# рядом не больше LAUGH_MAX_SQUADS отрядов: это диверсанты и стычки, а не
	# генеральное сражение, где хор глушил бы бой
	if killer_raw == null or not is_instance_valid(killer_raw) or not (killer_raw is Unit):
		return
	var kg := killer_raw as Unit
	if int(kg.faction) != Constants.FACTION_GOBLIN or kg.stat_id == "troll":
		return
	var r: float = _GobCfgGM.LAUGH_SIGHT
	var near_sq := 0
	for key in squads.keys():
		var gsq: Dictionary = squads[key]
		if int(gsq.get("faction", -1)) != Constants.FACTION_GOBLIN:
			continue
		var mem: Array = gsq.get("members", [])
		if mem.is_empty():
			continue
		var c: Vector3 = _centroid_of(mem)
		if Vector2(c.x - at.x, c.z - at.z).length() <= r:
			near_sq += 1
	if near_sq == 0 or near_sq > _GobCfgGM.LAUGH_MAX_SQUADS:
		laugh_suppressed += 1
		return
	laugh_events += 1
	# СМЕХ ОТКЛЮЧЁН (ТЗ 10.10.2026, блок 3): событие считается (стенды), хор
	# не звучит. Включить обратно — goblin_config.LAUGH_ENABLED
	if _GobCfgGM.LAUGH_ENABLED:
		AudioManager.play_chorus("goblin_laugh", at)

## wiped — отряд ВЫБИТ (последний боец погиб), а не расформирован переводом
## или сбросом партии. Знамя падает на землю только в этом случае
func _disband_squad(sid: int, wiped: bool = false) -> void:
	var sq: Variant = squads.get(sid)
	if sq != null:
		# ── ПАВШИЙ В ПАНИКЕ РОНЯЕТ БОЕВОЙ ШТАНДАРТ, А НЕ БЕЛУЮ ТРЯПКУ ──────
		# Заказ владельца. Выходит это САМО, и на это стоит опереться
		# сознательно: упавшее знамя собирается по УРОВНЮ отряда
		# (_lay_fallen_banner → BannerArt.texture_for), а не по той ленте,
		# что висела на древке в последнюю секунду. У отряда БЕЗ звания
		# уровень ноль — _drop_squad_banner выходит сразу, и на земле не
		# остаётся ничего, как и заказано для новобранцев
		if wiped:
			_drop_squad_banner(sid)
		# ── ФЛАГ НЕ ПЕРЕЖИВАЕТ СВОЙ ОТРЯД ──────────────────────────────────
		# Жалоба владельца со скриншотом: «после уничтожения паникующего отряда
		# белый флаг остаётся вертикально торчать из земли». Причина не в самом
		# флаге, а в том, ЧЕРЕЗ ЧТО он гаснет: за точку ему каждый кадр
		# отвечает обход РЕЕСТРА отрядов, а расформированного в реестре уже
		# нет — обход до него не доходит НИКОГДА, и узел остаётся в мире
		# бесхозным и видимым. Поэтому узел снимается ЗДЕСЬ, руками, и снимать
		# его надо было бы даже если бы он был один-единственный
		var banner = (sq as Dictionary).get("banner", null)
		if banner != null and is_instance_valid(banner):
			banner.queue_free()
		(sq as Dictionary)["banner"] = null
		(sq as Dictionary)["bearer"] = null
	squads_version += 1
	squads.erase(sid)
	_corridors.erase(sid)
	_cohesion_last.erase(sid)
	# Кэши «на отряд» тоже уходят вместе с ним: id внутри партии не переиспользуются,
	# поэтому это не ошибка ответа, но за длинный бой из сотен расформированных
	# отрядов словари росли и не убывали
	_melee.erase(sid)
	_cry_last.erase(sid)
	# ── МЕТКА ПРИКАЗА НЕ ПЕРЕЖИВАЕТ ОТРЯД ──────────────────────────────────
	# Она гаснет по ПРИБЫТИЮ (см. _refresh_order_marks), а расформированный
	# отряд не придёт никуда. Оставленная запись — это кольцо, висящее в чистом
	# поле, и снять его больше некому
	squad_orders.erase(sid)
	_squad_target.erase(sid)
	_squad_face.erase(sid)
	_pursuit_anchor.erase(sid)
	# ── ТРИ КЭША, КОТОРЫЕ ЗДЕСЬ ЗАБЫЛИ, И ОНИ РОСЛИ ВСЮ ПАРТИЮ ─────────────
	# Соседние строки заведены ровно этим доводом («за длинный бой из сотен
	# расформированных отрядов словари росли и не убывали»), а эти три под него
	# не попали. Точка подхода к постройке и её срок снимаются только явным
	# squad_clear_attack_anchor, а центр отряда не снимался вообще ничем: его
	# пишет каждый пересчёт коридора, то есть запись заводится КАЖДОМУ отряду,
	# который хоть раз куда-то шёл. Ошибки ответа тут нет (номера отрядов
	# внутри партии не переиспользуются), есть чистый рост памяти
	_squad_atk_anchor.erase(sid)
	_squad_atk_hold.erase(sid)
	_squad_centre.erase(sid)
	# Аудит 08.12.2026: ещё шесть словарей «на отряд», росших всю партию
	_tail_join_at.erase(sid)
	_lock_chain.erase(sid)
	_sq_depth.erase(sid)
	_truce_prov.erase(sid)
	_rush_push_until.erase(sid)
	Unit._cav_hits.erase(sid)
	_matrix_release(sid)

# ═════════════════════════════════════════════════════════════════════════════
# МОРАЛЬ И ПАНИКА ОТРЯДА («БЕЛЫЙ ФЛАГ»)
# ═════════════════════════════════════════════════════════════════════════════
# ПОЧЕМУ МОРАЛЬ — ЧИСЛО ОТРЯДА, А НЕ БОЙЦА. Паникует и бежит ОТРЯД целиком:
# поодиночке этого не бывает ни в жизни, ни в игре, где единица управления —
# отряд. Держать её на бойце значило бы усреднять шестьдесят чисел на каждую
# проверку и заводить шестьдесят таймеров ступора вместо одного.
#
# ЧТО РОНЯЕТ И ЧТО ПОДНИМАЕТ — всё в конфиге (unit_stats_config, блок МОРАЛЬ И
# ПАНИКА). Здесь только механика.
#
# ПОРОГ ПАНИКИ ОДИН — КРИТИЧЕСКИЕ ПОТЕРИ (срочный багфикс 19.09.2026).
# Прежние два (абсолютный по морали и относительный «вдвое ниже противника»)
# сняты как триггеры: относительный срывал лучников (база 45) в первый такт
# после ПКМ по коннице (мораль 100) — без выстрела и без потерь, потому что
# squad_in_combat отвечает «да» уже на приказ. Теперь срыв возможен, только
# если отряд БИЛИ за окно RECENT_HIT_WINDOW_MS, живых не больше
# PANIC_ALIVE_FRAC полного штата, и жребий PANIC_CHANCE на каждую новую
# потерю выпал. Мораль как число осталась (HUD, голод, отдых, аура легенды
# — она делит шанс).
#
# СТУПОР — ЭТО ПОТЕРЯ УПРАВЛЕНИЯ, А НЕ СМЕРТЬ. Двадцать секунд отряд не
# слушает приказов, не атакует и получает срезанную защиту (см.
# Unit._panicked). Добить его в это время можно и нужно — в этом весь смысл
# механики: бой выигрывается не полным истреблением, а сломом.
# ═════════════════════════════════════════════════════════════════════════════

## Как часто пересчитывается мораль. Не каждый кадр: отрядов десятки, а
## величина меняется событиями (гибель, попадание), а не непрерывно
const MORALE_SWEEP_SEC := 0.25
var _morale_timer: float = 0.0
## ── ТАКТ МОРАЛИ ИДЁТ ПОРЦИЯМИ, А НЕ ВСЕМ РЕЕСТРОМ РАЗОМ (BigStand-5, этап 4) ─
## Прежде раз в MORALE_SWEEP_SEC обходились ВСЕ отряды в одном кадре: два
## пересчёта веса (обход состава) на отряд, сотня отрядов — и раз в 15
## кадров хвост тика получал горб (tail_morale худший 6-11 мс, вместе со
## срывом отряда). Теперь реестр снимается в очередь, и каждый физкадр
## разбирается его доля так, чтобы за MORALE_SWEEP_SEC пройти всех: каждый
## отряд по-прежнему обслуживается ровно раз в период, и кванты
## (REGEN × SWEEP_SEC) не меняются
var _morale_queue: Array = []
## Стендам: шанс паники вместо PANIC_CHANCE (−1 — по конфигу). Жребий идёт из
## AudioManager.rng, общий поток партии не трогает
var panic_chance_override: float = -1.0
## Сколько жребиев паники брошено (стенды)
var panic_rolls: int = 0
## ОЧЕРЕДЬ ПРИКАЗОВ БЕГСТВА: срыв отряда решается сразу (флаг, ступор,
## разметка снята), а сотня panic_flee — по PANIC_ISSUE_PER_FRAME за кадр:
## каждый — command_move с маршрутом, и сто в одном кадре были тем самым
## пиком. Пары [боец, точка]
const PANIC_ISSUE_PER_FRAME := 24
var _panic_queue: Array = []

## ПОЛНЫЙ ШТАТ ОТРЯДА — наибольшее число бойцов, какое в нём когда-либо было
## (см. add_to_squad). Именно от него считается ДОЛЯ потерь: у отряда из
## двенадцати человек гибель одного весит впятеро больше, чем у отряда из
## шестидесяти, и это верно по существу
func squad_full_size(sid: int) -> int:
	if sid <= 0 or not squads.has(sid):
		return 1
	var sq: Dictionary = squads[sid]
	return maxi(int(sq.get("full", 0)), maxi((sq["members"] as Array).size(), 1))

## СИЛА ОТРЯДА В ПЕХОТИНЦАХ, а не в головах (заказ владельца:
## «1 всадник = 2 пехотинца при расчёте морали и силы отряда»;
## сам вес — в unit_stats_config.squad_weight, то есть в таблице, а не в коде).
## full = true — по ПОЛНОМУ штату, false — по ЖИВЫМ.
##
## Вес берётся ОДИН РАЗ по роду войск ОТРЯДА, а не у каждого бойца:
## один заказ — один отряд — один род, а чтение таблицы на каждого из
## шестидесяти стоило бы шестидесяти поисков четыре раза в секунду
func _weight_of_squad(sid: int, full: bool) -> float:
	if sid <= 0 or not squads.has(sid):
		return 0.0
	var w: float = _UCfg.squad_weight(String(squads[sid].get("type", "")))
	var n: int = squad_full_size(sid) if full else _alive_in_squad(sid)
	return float(n) * w

## Сколько бойцов отряда ещё живы. По ним считается третий порог паники
## (PANIC_LAST_MEN), и состав здесь берётся НАПРЯМУЮ из записи, а не через
## squad_members(): тот РАСПУСКАЕТ опустевший отряд прямо в геттере, а сюда
## приходят из покадрового обхода морали, который перебирает все отряды подряд
## (та же грабля, что поймал qa_squad на марш-обходе).
## Павший уходит из списка не мгновенно (queue_free отложен), поэтому живых
## считаем проверкой is_dead(), а не размером массива
func _alive_in_squad(sid: int) -> int:
	if sid <= 0 or not squads.has(sid):
		return 0
	var n := 0
	for m in (squads[sid]["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		if not (m as Unit).is_dead():
			n += 1
	return n

## Базовая мораль отряда — средняя по СОСТАВУ. Считается один раз, когда в
## отряде появился первый боец: до этого состава нет вовсе
func _squad_base_morale(sid: int) -> float:
	# Очередь такта морали хранит снимок реестра: отряд мог быть распущен
	# (reset_squads в стенде, выбит) между снимком и своим тактом
	var rec: Variant = squads.get(sid)
	if rec == null:
		return 0.0
	var men: Array = (rec as Dictionary)["members"]
	var acc := 0.0
	var n := 0
	for m in men:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		acc += u.morale
		n += 1
	if n == 0:
		return _UCfg.MORALE_MAX
	return clampf(acc / float(n), 1.0, _UCfg.MORALE_MAX)

## Текущая мораль отряда, 0..MORALE_MAX. Ленивая инициализация: −1 в записи
## означает «состава ещё не было, брать неоткуда»
func squad_morale(sid: int) -> float:
	if sid <= 0 or not squads.has(sid):
		return _UCfg.MORALE_MAX
	var sq: Dictionary = squads[sid]
	var m: float = float(sq.get("morale", -1.0))
	if m < 0.0:
		m = _squad_base_morale(sid)
		sq["morale"] = m
	return m

## Доля морали от полной: по ней считается абсолютный порог паники
func squad_morale_frac(sid: int) -> float:
	return squad_morale(sid) / _UCfg.MORALE_MAX

## Изменить мораль. ЕДИНСТВЕННАЯ точка записи: все события боя ходят сюда
func squad_add_morale(sid: int, delta: float) -> void:
	if sid <= 0 or not squads.has(sid) or delta == 0.0:
		return
	var sq: Dictionary = squads[sid]
	var m: float = squad_morale(sid) + delta
	sq["morale"] = clampf(m, 0.0, _UCfg.MORALE_MAX)

## Паникует ли отряд прямо сейчас
func squad_panicked(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	return Unit.game_ms() < int((squads[sid] as Dictionary).get("panic_until", 0))

## ── ЛЕГЕНДАРНЫЙ ОТРЯД РЯДОМ ────────────────────────────────────────────────
## Возвращает множитель морали для отряда: +50 % от своей легенды поблизости,
## −25 % НОВОБРАНЦУ (отряд без единой лычки), если рядом чужая легенда.
##
## Считается по ЦЕНТРАМ отрядов, а не по бойцам: аура — свойство отряда, и
## обходить состав ради неё значило бы платить сотнями сравнений за число,
## которое меняется раз в четверть секунды. Центры уже посчитаны коридором
## (см. _squad_centre)
func _legend_morale_mult(sid: int) -> float:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return 1.0
	var sq: Dictionary = raw
	var c: Vector2 = squad_centre_xz(sid)
	if c == Vector2.INF:
		return 1.0
	var my_fac: int = int(sq.get("faction", -1))
	var rookie: bool = int(sq.get("level", 0)) == 0
	var r2: float = _UCfg.LEGEND_AURA_RADIUS * _UCfg.LEGEND_AURA_RADIUS
	var mult := 1.0
	for key in squads:
		var other: Dictionary = squads[key]
		if int(other.get("level", 0)) < _UCfg.LEGEND_TIER:
			continue
		if int(key) == sid:
			continue
		var oc: Vector2 = squad_centre_xz(int(key))
		if oc == Vector2.INF:
			continue
		var dx: float = oc.x - c.x
		var dz: float = oc.y - c.y
		if dx * dx + dz * dz > r2:
			continue
		if int(other.get("faction", -1)) == my_fac:
			mult = maxf(mult, _UCfg.LEGEND_AURA_ALLY_MULT)
		elif rookie:
			mult = minf(mult, _UCfg.LEGEND_AURA_FOE_MULT)
	return mult

## ── ЕДИНСТВЕННЫЙ ТАКТ МОРАЛИ ───────────────────────────────────────────────
## Здесь три дела и все три — отрядные: снять ступор с тех, у кого срок вышел;
## вернуть мораль тем, кто вышел из боя; сорвать в панику тех, кто дошёл до
## порога. Порядок именно такой: отряд, только что вышедший из ступора, не
## должен в тот же такт сорваться обратно (за это отвечает PANIC_RECOVER_MORALE)
## ── СОДЕРЖАНИЕ ЕДОЙ (заказ владельца, 10.09.2026) ────────────────────────────
## Раз в FOOD_UPKEEP_TICK: живые рабочие (отряды-одиночки) и боевые отряды
## стороны едят по unit_stats_config.FOOD_UPKEEP_*; списание — из склада не
## ниже нуля, недостача = голод (food_starving), его читает обход морали.
## Расход в секунду отдаётся складу (ResourceManager.set_upkeep) — HUD
## показывает его рядом с притоком еды
var _food_timer: float = 0.0
var food_starving: Dictionary = {}
var food_upkeep_rate: Dictionary = {}
var food_upkeep_workers: Dictionary = {}
var food_upkeep_squads: Dictionary = {}

## ── ТОЛЧОК МАССОЙ (ТЗ 31.10.2026, ручки mass_push, mass_impact) ──────────
## Раз в MASS_SEC у каждого дерущегося отряда снимается соотношение сил вокруг
## его центра: по каждой стороне — сумма отрядов в MASS_R с весом «живые /
## штат» (паритет — на уровне отрядов, а не голов: сотня гоблинов против
## шестидесяти копейщиков — один отряд на один). Толчок по отряду
## (Unit._apply_push) × (чужие/свои)^MASS_EXP в [MASS_MIN, MASS_MAX], при
## перевесе ещё + MASS_DIFF × (k − 1) к разнице напора — кулак продавливает и
## того, кто сильнее поодиночке. Отряды за спиной толкаемого входят в «своих»:
## три отряда вглубь держат. Первые MASS_IMPACT_SEC контакта атакующего —
## удар: множитель от MASS_IMPACT_PEAK к 1
const MASS_SEC := 0.5
const MASS_R := 14.0
const MASS_EXP := 0.6
const MASS_MIN := 0.5
const MASS_MAX := 3.0
const MASS_DIFF := 2.0
const MASS_IMPACT_SEC := 5.0
const MASS_IMPACT_PEAK := 1.6
var _mass_t: float = 0.0
## sid → PackedFloat32Array: вес сторон 0..FACTION_COUNT-1 и сторона отряда
var _mass: Dictionary = {}
## sid → игровые мс начала контакта
var _mass_contact: Dictionary = {}
var mass_sweeps: int = 0

func _sweep_mass(delta: float) -> void:
	_mass_t -= delta
	if _mass_t > 0.0:
		return
	# Не в кадре, где столкновения снимают свой список (ручка sweep_slice)
	if _Opt.sweep_slice and _clash_qi == 0 and not _clash_q.is_empty() and _clash_t == CLASH_SEC:
		return
	_mass_t = MASS_SEC
	mass_sweeps += 1
	var now: int = Unit.game_ms()
	var ids := PackedInt32Array()
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	var fs := PackedInt32Array()
	var ws := PackedFloat32Array()
	for sid in squads:
		var sq: Dictionary = squads[sid]
		var n: int = (sq["members"] as Array).size()
		if n <= 0:
			continue
		var f: int = int(sq.get("faction", -1))
		if f < 0 or f >= Constants.FACTION_COUNT:
			continue
		var c: Variant = _squad_centre.get(sid)
		if c == null:
			continue
		var cv: Vector2 = c
		if not cv.is_finite():
			continue
		var full: int = maxi(int(sq.get("full", 0)), n)
		ids.append(int(sid))
		xs.append(cv.x)
		zs.append(cv.y)
		fs.append(f)
		# ── ВЕС ОТРЯДА — ГОЛОВЫ × ВЕС РОДА (ТЗ 10.11.2026, Mass-Push) ──────
		# Прежняя мера «живые/штат» (31.10) равняла сотню гоблинов с
		# шестьюдесятью копейщиками; владелец попросил явный коэффициент
		# давления масс: «каждый отряд обладает своим весом». Таблица —
		# unit_stats_config.PUSH_WEIGHT. Ручка mass_weight_heads — для A/B
		if _Opt.mass_weight_heads:
			ws.append(float(n) * _UCfg.push_weight(String(sq.get("type", ""))))
		else:
			ws.append(float(n) / float(full))
	var _ms: bool = _Opt.sys_meter
	var _ms0: int = Time.get_ticks_usec() if _ms else 0
	var fresh: Dictionary = {}
	var r2: float = MASS_R * MASS_R
	var drift_now: Dictionary = {}
	# ── СТОЯЩАЯ «ЗАЩИТА» НЕ ДАВИТ (ТЗ 11.11.2026, письмо 6) ────────────────
	# Снос — это напор наступающего. Строй в «Защите» стоит на месте, а его
	# вес сносил подошедших: те отъезжали, за ними никто не шёл, и
	# «сносимый не шагает навстречу» оставлял их стоять в 4-6 м от копий
	# («красные приходят и стоят», зонд qa_ai_march_answer). В перевес для
	# сноса такой отряд не входит (свою сторону весом по-прежнему держит).
	# 0 — не спрошен, 1 — давит, 2 — стоит. Ручка mass_standing_no_push
	var hs := PackedByteArray()
	hs.resize(ids.size())
	# Режим узлов давления берёт отсюда только массу сторон (снос фронта ведут
	# узлы) — парный цикл считает ядро (tail_core)
	var mass_core: bool = _Opt.tail_core and (_Opt.tail_core_parts & 8) != 0 and _Opt.push_nodes
	if mass_core:
		var nfc: int = Constants.FACTION_COUNT
		for i0 in range(ids.size()):
			hs[i0] = 1 if squad_in_combat(ids[i0]) else 0
		var res: PackedFloat32Array = army.mass_acc(xs, zs, fs, ws, hs, r2, nfc)
		for i1 in range(ids.size()):
			if hs[i1] == 0:
				continue
			var acc1: PackedFloat32Array = res.slice(i1 * nfc, i1 * nfc + nfc)
			acc1.append(float(fs[i1]))
			fresh[ids[i1]] = acc1
			if not _mass_contact.has(ids[i1]):
				_mass_contact[ids[i1]] = now
	for i in range(0 if not mass_core else ids.size(), ids.size()):
		var sid_i: int = ids[i]
		if not squad_in_combat(sid_i):
			continue
		var acc := PackedFloat32Array()
		acc.resize(Constants.FACTION_COUNT + 1)
		# Центр чужой массы (взвешенный) — откуда давят
		var fx: float = 0.0
		var fz: float = 0.0
		var fw: float = 0.0
		var best_j: int = -1        # самый тяжёлый теснящий — голос пуша
		var best_w: float = 0.0
		for j in range(ids.size()):
			var dx: float = xs[j] - xs[i]
			var dz: float = zs[j] - zs[i]
			if dx * dx + dz * dz <= r2:
				acc[fs[j]] += ws[j]
				if fs[j] != fs[i]:
					if hs[j] == 0:
						hs[j] = 2 if squad_holds_ground(ids[j]) else 1
					if hs[j] == 2:
						continue
					fx += xs[j] * ws[j]
					fz += zs[j] * ws[j]
					fw += ws[j]
					if ws[j] > best_w:
						best_w = ws[j]
						best_j = j
		acc[Constants.FACTION_COUNT] = float(fs[i])
		fresh[sid_i] = acc
		if not _mass_contact.has(sid_i):
			_mass_contact[sid_i] = now
		# ── СНОС ФРОНТА (ручка mass_drift) ─────────────────────────────────
		# Чужой массы в MASS_R больше своей в MASS_DRIFT_FROM раз — отряд
		# едет прочь от центра чужой массы со скоростью до MASS_DRIFT_SPEED
		# (полная при перевесе MASS_MAX); разметка и коробка едут вместе с
		# ним, иначе смыкание рядов тянуло бы бойцов обратно в чужой строй
		# ТОЛЬКО У УПЁРШЕГОСЯ В ЧУЖИЕ ТЕЛА (_squad_pressed): «в бою» отряд
		# и под обстрелом, и на подходе по авто-агро — стрелков в 15 м от
		# трёх туш сносило назад сквозь пустоту (qa_tz1021c A4), а
		# сближающийся строй держало на месте до первого удара (qa_wall).
		# Масса давит телами, и без тел давить нечем
		if _Opt.mass_drift and fw > 0.0 and not _Opt.push_nodes:
			var own: float = acc[fs[i]]
			var foe: float = fw
			if own > 0.0 and foe / own >= MASS_DRIFT_FROM and not _shock_squad(sid_i) \
					and not (_Opt.melee_reach_fight and _rage_squad(sid_i)) and _squad_pressed(sid_i):
				var ratio: float = minf(foe / own, MASS_MAX)
				var sp: float = MASS_DRIFT_SPEED * clampf((ratio - 1.0) / (MASS_MAX - 1.0), 0.0, 1.0)
				var ddx: float = xs[i] - fx / fw
				var ddz: float = zs[i] - fz / fw
				var dl: float = sqrt(ddx * ddx + ddz * ddz)
				if dl > 0.5 and sp > 0.0:
					drift_now[sid_i] = Vector2(ddx / dl * sp, ddz / dl * sp)
					# ТЗ 13.11.2026, п. 1: снос озвучен — сносимый и теснящий
					_push_voice_squad(sid_i, Vector2(xs[i], zs[i]))
					if best_j >= 0:
						_push_voice_squad(ids[best_j], Vector2(xs[best_j], zs[best_j]))
	for k in _mass_contact.keys():
		if not fresh.has(k):
			_mass_contact.erase(k)
	_mass = fresh
	if _ms: _ms0 = _sys_lap("ms_pairs", _ms0)
	army.set_push_smooth(_Opt.push_nodes, PUSH_SMOOTH_TAU)
	if _Opt.push_nodes:
		_push_nodes_tick(now)
		if _ms: _sys_lap("ms_nodes", _ms0)
		return
	# Снос: раздать членам новые скорости, снять у выбывших из перевеса
	for k2 in _mass_drift.keys():
		if not drift_now.has(k2):
			_mass_drift_apply(int(k2), Vector2.ZERO, 0.0)
	for k3 in drift_now:
		_mass_drift_apply(int(k3), drift_now[k3], MASS_SEC)
	_mass_drift = drift_now
	mass_drift_squads = drift_now.size()

## ── ГОЛОС ПУША ОТРЯДОМ (ТЗ 13.11.2026, п. 1) ──────────────────────────────
## angry2-4 вперемешку у отряда людей, участвующего в сносе массой; окно и
## шанс на отряд — AudioManager.PUSH_DRIFT_*, слот общий с толчком удара
func _push_voice_squad(sid: int, c: Vector2) -> void:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return
	var sq: Dictionary = sqv
	var tp: String = String(sq.get("type", ""))
	if int(sq.get("faction", -1)) == Constants.FACTION_GOBLIN \
			or Unit.NO_PUSH_VOICE_IDS.has(tp) or not AudioManager.roar_ok(tp, int(sq.get("faction", -1))):
		return
	AudioManager.squad_voice("push_angry", sid, Vector3(c.x, get_terrain_height(c.x, c.y), c.y),
		AudioManager.roar_chance(AudioManager.PUSH_DRIFT_CHANCE), AudioManager.PUSH_DRIFT_GAP, AudioManager.SLOT_PUSH)

## ── СТОЛКНОВЕНИЕ «СТЕНКА НА СТЕНКУ» (ТЗ 13.11.2026, пп. 2 и 8) ────────────
## Раз в CLASH_SEC по дерущимся отрядам: CLASH_PROBES бойцов выборкой (шаг
## по составу, сдвиг каждый такт) — кто упёрся в чужое тело (_enemy_contact)
## или бьёт рукопашную цель на длине руки. Нашёлся — отряд в контакте, точка
## контакта — середина «боец — цель». Первый контакт после CLASH_REARM_MS
## тишины — СТОЛКНОВЕНИЕ: сгусток пыли (GroundFX.clash_burst) и «Attack!»
## у мечников/двуручников людей; дальше, пока рубка идёт, — редкие клубы.
## Сканов сетки нет, только поля бойцов
const CLASH_SEC := 0.25
const CLASH_SLICES := 4
var _clash_q: Array = []
var _clash_qi: int = 0
var _clash_per: int = 8
const CLASH_REARM_MS := 4000
const CLASH_PROBES := 8
const CLASH_REACH_PAD := 0.5
const SPEECH_ATTACK_TYPES := {"warrior": true, "swordsman": true}
var _clash_t: float = 0.0
var _clash_n: int = 0
## sid → игровые мс последнего замеченного контакта
var _clash_last: Dictionary = {}
var clash_onsets: int = 0

func _sweep_clash(delta: float) -> void:
	_clash_t -= delta
	# Нарезка (ручка sweep_slice): список отрядов снимается раз в CLASH_SEC и
	# обходится долями по кадрам — тот же период на отряд, без общего кадра
	var slice: bool = _Opt.sweep_slice
	if _clash_t <= 0.0:
		_clash_t = CLASH_SEC
		_clash_n += 1
		if slice:
			_clash_q = squads.keys()
			_clash_qi = 0
			_clash_per = maxi(8, int(ceil(float(_clash_q.size()) / float(CLASH_SLICES))))
	elif not slice or _clash_qi >= _clash_q.size():
		return
	var now: int = Unit.game_ms()
	var fx: Node = ground_fx() if _Opt.clash_fx else null
	var todo: Array
	if slice:
		todo = _clash_q.slice(_clash_qi, _clash_qi + _clash_per)
		_clash_qi += _clash_per
	else:
		todo = squads.keys()
	for sid in todo:
		if not squads.has(sid) or not squad_in_combat(int(sid)):
			continue
		var sq: Dictionary = squads[sid]
		var mem: Array = sq["members"]
		var n: int = mem.size()
		if n == 0:
			continue
		var step: int = maxi(1, n / CLASH_PROBES)
		var hit := false
		var cp := Vector3.ZERO
		var cdir := Vector3.ZERO
		for k in range(mini(n, CLASH_PROBES)):
			var m = mem[(_clash_n + k * step) % n]
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u.is_dead() or u.attack_range > MASS_PRESS_REACH:
				continue
			var up: Vector3 = u.position if u._local_xform else u.global_position
			var tg = u.attack_target
			var tgv: bool = tg != null and is_instance_valid(tg) and tg is Unit
			if tgv:
				var tp: Vector3 = (tg as Node3D).global_position
				var lim: float = u.reach() + CLASH_REACH_PAD
				if u._enemy_contact or up.distance_squared_to(tp) <= lim * lim:
					hit = true
					cp = (up + tp) * 0.5
					cdir = tp - up
					break
			elif u._enemy_contact:
				hit = true
				cdir = u._facing
				cp = up + cdir * 0.4
				break
		if not hit:
			continue
		var last: Variant = _clash_last.get(sid)
		_clash_last[sid] = now
		var onset: bool = last == null or now - int(last) > CLASH_REARM_MS
		var fac: int = int(sq.get("faction", 0))
		if fx != null:
			fx.call("clash_burst", cp, cdir, fac, onset)
		if onset:
			clash_onsets += 1
			# Конница: удар массы копыт и клич (ТЗ 13.11.2026)
			AudioManager.cav_clash(int(sid), String(sq.get("type", "")), fac, cp)
			# Письмо 15.11.2026, п. 2: при speech_attack_order «Attack!» звучит
			# только на приказ ПКМ (AudioManager.speech_attack_order), не здесь
			if _Opt.speech_voice and not _Opt.speech_attack_order and fac != Constants.FACTION_GOBLIN \
					and SPEECH_ATTACK_TYPES.has(String(sq.get("type", ""))):
				AudioManager.squad_voice("speech_attack", int(sid), cp,
					AudioManager.SPEECH_ATTACK_CHANCE, AudioManager.SPEECH_GAP, AudioManager.SLOT_SPEECH)
	# Выбывшие отряды — раз в 40 тактов (10 с), не каждый проход
	if _clash_n % 40 == 0 and (not slice or _clash_qi >= _clash_q.size()):
		for k2 in _clash_last.keys():
			if not squads.has(k2) or now - int(_clash_last[k2]) > CLASH_REARM_MS * 4:
				_clash_last.erase(k2)

## Ударная конница (род с разгоном) массой не сносится (ТЗ 11.11.2026): первый
## же доскакавший «упирался», и весь отряд на разгоне вставал в 3-4 м от
## пехоты — «сносимый не шагает навстречу» (зонд qa_cav_charge: 27 кабанов из
## 30 четыре секунды стоят в разгоне). Конь давит строй, а не строй — коня
func _shock_squad(sid: int) -> bool:
	if not _Opt.cav_breakthrough:
		return false
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	return float(_UCfg.stat(String((sq as Dictionary).get("type", "")), "charge_range", 0.0)) > 0.0

## Отряд в «Яростной атаке» [R] массой не сносится (ТЗ 14.11.2026, второе
## письмо, п. 2): ярость удваивает толчок (Swordsman._push_power), а снос
## уводил вломившийся отряд назад со скоростью до MASS_DRIFT_SPEED — «после
## [R] отплывают целым отрядом» (qa_melee_stall A: 2.7-4.1 м за 24 с). Как
## конница на разгоне (_shock_squad): ярость давит строй, а не строй — её.
## Ярость раздаётся всему отряду разом (squad_start_rage) — смотрим живых до первого
func _rage_squad(sid: int) -> bool:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	for m in (sq as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u.is_dead():
			continue
		return u.has_method("rage_active") and bool(u.call("rage_active"))
	return false

## Отряд физически упёрся в чужие тела: не меньше MASS_PRESS_MIN членов
## заблокированы чужим телом на шаге (_enemy_contact) или бьют рукопашную
## цель на длине руки (оружие не дальше MASS_PRESS_REACH — стрелок и орудие
## не в счёт). Раз в MASS_SEC по дерущимся отрядам, сканов сетки нет
const MASS_PRESS_REACH := 4.0
const MASS_PRESS_MIN := 1
func _squad_pressed(sid: int) -> bool:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return false
	# ── УПЁРСЯ ОТРЯД, А НЕ ОДИН БОЕЦ (ТЗ 11.11.2026, «красные стоят и не бьют») ──
	# Порог был «хоть один»: первый дотянувшийся включал снос всему отряду, а
	# сносимый с целью за досягаемостью не шагает (Unit._mass_hold_until) —
	# 29 из 30 мечников вставали в 4-6 м от строя копий и стояли (зонд
	# qa_ai_march_answer: 268 из 293 стоящих бойцо-секунд — под удержанием).
	# Фронт — это доля отряда (perf_config.mass_press_frac), не меньше прежнего
	var n := 0
	var alive := 0
	var frac: float = _Opt.mass_press_frac
	for m in (sq as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u.is_dead():
			continue
		alive += 1
		var pressed: bool = u._enemy_contact
		if not pressed and u.attack_range <= MASS_PRESS_REACH:
			var tg: Variant = u.attack_target
			if tg != null and is_instance_valid(tg):
				var lim: float = u.reach() + 1.0
				if u.global_position.distance_squared_to((tg as Node3D).global_position) <= lim * lim:
					pressed = true
		if pressed:
			n += 1
			if frac <= 0.0 and n >= MASS_PRESS_MIN:
				return true
	return n >= maxi(MASS_PRESS_MIN, int(ceil(float(alive) * frac))) and n > 0

## sid → Vector2 скорость сноса (м/с); стендам — mass_drift_squads
var _mass_drift: Dictionary = {}
var mass_drift_squads: int = 0
## Порог перевеса чужой массы, с которого фронт сносит, и скорость сноса при MASS_MAX
const MASS_DRIFT_FROM := 1.3
const MASS_DRIFT_SPEED := 0.45
const MASS_HOLD_SLACK_MS := 300
const MASS_HOLD_FRONT_M := 1.5
## Глубина сжатого строя за линией контакта, которую снос ещё несёт (mass_front_only):
## плотные ряды за фронтом едут с ним (масса передаётся телами), оторвавшийся тыл — нет
const MASS_DRIFT_DEPTH_M := 2.5

## Скорость сноса — в строки ядра членов отряда; разметка, коробка и посты
## сдвигаются на путь за такт (sec × v)
func _mass_drift_apply(sid: int, v: Vector2, sec: float) -> void:
	var sq: Variant = squads.get(sid)
	if sq == null:
		return
	var mem: Array = (sq as Dictionary)["members"]
	var drifting: bool = sec > 0.0 and (v.x != 0.0 or v.y != 0.0)
	# Сносимый не шагает навстречу (Unit._mass_hold_until): срок — такт сноса
	# с запасом, снимается нулём при выходе из перевеса
	var hold_until: int = Unit.game_ms() + int(sec * 1000.0) + MASS_HOLD_SLACK_MS if drifting else 0
	# КОРОБКУ СНОСИТ САМА КОРОБКА (SquadBox._advance, ключ "drift"): грань F
	# она каждый такт подаёт вперёд до standoff и цели ВСЕХ рядов пишет от
	# неё — сдвиг F и разметки отсюда она отменяла тем же тактом, а снос
	# ядром по строкам рвал ряды (передний прижат к F, задние уезжали:
	# qa_box_front B4 1.3 → 2.4). Коробочному отряду ядро сноса не даёт
	var b: Dictionary = box.box_of(sid)
	var boxed: bool = not b.is_empty()
	for m in mem:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		# ── СНОСИТ ЛИНИЮ КОНТАКТА, А НЕ ОТРЯД (ТЗ 14.11.2026, третье письмо, ─
		# узел 1, ручка mass_front_only). Скорость сноса и удержание раздавались
		# ВСЕМ членам с первого упёршегося (mass_press_frac 0): у рыхлого после
		# боя отряда тыл в 6-15 м от врага ехал назад со скоростью фронта и
		# «не шагал навстречу» — стоял с целью вне досягаемости и не бил
		# (qa_loose_squad). Теперь сносится и держит место только тот, кто у
		# чужих тел: упёрся (_enemy_contact) или ЛЮБОЙ чужой на длине оружия +
		# MASS_HOLD_FRONT_M (точная проверка ядра, не грубая сетка). Тыл идёт к
		# своей цели, упирается в своих — передние, пятясь, вминаются в него:
		# гармошка вместо отплытия целиком
		# Сносится линия контакта и плотные ряды за ней (чужой не дальше
		# длины оружия + MASS_HOLD_FRONT_M + MASS_DRIFT_DEPTH_M: масса идёт
		# телами); удержание — только у того, кому почти есть кого бить (чужой
		# на длине оружия + perf_config.mass_hold_band 1.0 м, его берёт
		# перехват под сносом в Unit._process_attack), прочие сносимые доступают
		# сами — иначе стояли в метре от врага без удара (qa_loose_squad «тупят»)
		var front: bool = true
		var engaged: bool = true
		if drifting and _Opt.mass_front_only and not boxed:
			front = false
			engaged = false
			if not u.is_dead():
				if u._enemy_contact:
					front = true
					engaged = true
				elif u._soa >= 0:
					front = army.nearest_enemy_offset(u._soa, u.reach() + MASS_HOLD_FRONT_M + MASS_DRIFT_DEPTH_M) != Vector3.ZERO
					if front:
						engaged = army.nearest_enemy_offset(u._soa, u.reach() + _Opt.mass_hold_band) != Vector3.ZERO
		if u._soa >= 0:
			if boxed or not front:
				army.mass_drift_set(u._soa, 0.0, 0.0)
			else:
				army.mass_drift_set(u._soa, v.x, v.y)
		if not front or not engaged:
			u._mass_hold_until = 0
			continue
		# ── ДЕРЖИТ МЕСТО ТОЛЬКО ЛИНИЯ КОНТАКТА (ТЗ 11.11.2026) ──────────────
		# Удержание ставилось всему отряду: бойцы в 4-6 м от врага (фланг,
		# хвост, подошедшие позже) стояли с целью и не шли — «красные стоят и
		# не бьют» (зонд qa_ai_march_answer: 233 из 237 стоящих бойцо-секунд).
		# Шаг навстречу отменяет снос только у тех, кто у чужих тел: упёрся
		# или цель не дальше длины оружия + MASS_HOLD_FRONT_M, или ЛЮБОЙ чужой
		# в том же радиусе (ядро, enemy_near). Цель отряду раздаётся НЕ
		# ближайшая: по одной дистанции до цели копейщик у чужого строя считался
		# «далеко», шёл навстречу сносу и съедал его (qa_mass_push B3: 6.5 → 1.6 м)
		var hu: int = hold_until
		if hu > 0 and _Opt.mass_hold_front and not u.is_dead() and not u._enemy_contact:
			var tg: Variant = u.attack_target
			var lim: float = u.reach() + MASS_HOLD_FRONT_M
			if tg == null or not is_instance_valid(tg) 					or u.global_position.distance_squared_to((tg as Node3D).global_position) > lim * lim:
				var up: Vector3 = u.global_position
				if not army.enemy_near(up.x, up.z, u.faction, lim):
					hu = 0
		u._mass_hold_until = hu
	if boxed:
		if drifting:
			b["drift"] = v
		else:
			b.erase("drift")
	if not drifting:
		return
	var mv := Vector3(v.x * sec, 0.0, v.y * sec)
	if boxed:
		mass_drift_shift += mv.length()
		return
	var sl: Variant = (sq as Dictionary).get("slots")
	if sl != null:
		var slots: Array = sl
		for i in range(slots.size()):
			slots[i] = (slots[i] as Vector3) + mv
	for m2 in mem:
		if m2 != null and is_instance_valid(m2):
			var u2 := m2 as Unit
			# Пост — только настоящий (рядом с бойцом; ZERO у безпостового)
			if u2.post_pos.is_finite() and (u2.post_pos - u2.global_position).length_squared() < 900.0:
				u2.post_pos += mv
	mass_drift_shift += mv.length()
var mass_drift_shift: float = 0.0

## Множитель толчка по отряду t_sid от стороны att_fac (атакующий отряд att_sid)
func mass_push_mult(t_sid: int, att_fac: int, att_sid: int) -> float:
	var a: Variant = _mass.get(t_sid)
	if a == null or att_fac < 0 or att_fac >= Constants.FACTION_COUNT:
		return 1.0
	var acc: PackedFloat32Array = a
	var own: float = acc[int(acc[Constants.FACTION_COUNT])]
	var foe: float = acc[att_fac]
	var k: float = 1.0
	if own > 0.0 and foe > 0.0:
		k = clampf(pow(foe / own, MASS_EXP), MASS_MIN, MASS_MAX)
	if _Opt.mass_impact and att_sid > 0:
		var t0: Variant = _mass_contact.get(att_sid)
		if t0 != null:
			var u: float = float(Unit.game_ms() - int(t0)) / (MASS_IMPACT_SEC * 1000.0)
			if u < 1.0:
				k *= 1.0 + (MASS_IMPACT_PEAK - 1.0) * (1.0 - u)
	return k

## ═══════════════════════════════════════════════════════════════════════════
## УЗЛЫ СВАЛКИ (ТЗ 14.11.2026, третье письмо, ручка push_nodes)
## ═══════════════════════════════════════════════════════════════════════════
## Утверждённая владельцем архитектура пуша вместо «каждый отряд меряет свой
## круг 14 м, перевес 1.3 — весь отряд едет»:
## 1. ВЕС отряда W = живые × PUSH_WEIGHT рода × мораль (0.6…1.0) × стойка
##    («Защита» упирается ×PUSH_BRACE, но сама не давит); свежий контакт
##    вливается за PUSH_RAMP_SEC и даёт рывок, гаснущий за PUSH_IMPULSE_SEC;
##    «Яростная атака» ×PUSH_RAGE_K.
## 2. УЗЕЛ — связная группа отрядов: пары контакта по телам на длине руки
##    считает ядро (ArmyCore.PushContacts, без скана сетки), союзники,
##    упёршиеся рядом (PUSH_ALLY_R), — в одном узле. Подкрепление входит в
##    узел первым же упором.
## 3. БАЛАНС P = (Wнас − Wих)/(Wнас + Wих), фильтр τ PUSH_TAU, мёртвая зона
##    PUSH_DEAD (клинч), скорость MASS_DRIFT_SPEED × smoothstep(|P|) по оси
##    фронта узла (центры КОНТАКТНЫХ бойцов сторон).
## 4. ГАРМОШКА: у проигрывающего едет линия контакта, ряды за ней — долей
##    1 − x/d (тыл стоит), глубина сжимается до PUSH_CMP_MIN строевой; потом
##    пятится весь плотный блок. Победитель наступает фронтом следом.
##    «Защита» массой не сдвигается, пока жив передний ряд.
## 5. Снос — поправка к шагу в ядре (плавная, PushSmooth), а не запрет:
##    удержание шага навстречу — только у строк в контакте.
const PUSH_PAD := 0.6
const PUSH_DEAD := 0.13
const PUSH_FULL := 0.4
const PUSH_TAU := 1.0
const PUSH_SMOOTH_TAU := 0.35
const PUSH_RAMP_SEC := 1.0
const PUSH_IMPULSE_SEC := 4.0
const PUSH_IMPULSE_PEAK := 0.6
const PUSH_ALLY_R := 12.0
const PUSH_BRACE := 1.3
const PUSH_RAGE_K := 1.5
const PUSH_MORALE_MIN := 0.6
const PUSH_CMP_MIN := 0.5
const PUSH_FORGET_MS := 3000
const PUSH_HOLD_MS := 800
const PUSH_FRONT_BLOCK_M := 2.5
var _push_p: Dictionary = {}       # sid → сглаженный P (со своей стороны)
var _push_join: Dictionary = {}    # sid → мс входа в узел
var _push_seen: Dictionary = {}    # sid → мс последнего контакта
var _push_cmp: Dictionary = {}     # sid → доля глубины строя 1 … PUSH_CMP_MIN
var _push_dnom: Dictionary = {}    # sid → глубина строя на начало сжатия, м
## Гармошка расправляется (01.12.2026, ручка push_cmp_relax): ось сжатия и
## разметка, которую сжимали (новый приказ — новый массив: расправлять нечего)
var _push_ax: Dictionary = {}      # sid → Vector2 ось фронта на сжатии
var _push_slots_ref: Dictionary = {}  # sid → массив slots, который сжимали
## Скорость расправления: доля строевой глубины в секунду
const PUSH_CMP_RELAX := 0.12
## Расправление — не раньше, чем через столько мс после последнего контакта
const PUSH_RELAX_AFTER_MS := 1000
## Гармошка, решения владельца 01.12.2026 (вечер):
## сжатый до предела проигравший пятится целиком медленнее (push_block_slow)
const PUSH_BLOCK_SLOW := 0.5
## «Защита» упруго поджимается до этой доли глубины и дальше стоит (push_wall_cmp)
const PUSH_WALL_CMP_MIN := 0.75
## Победитель: перед уходит вперёд, строй тянется до этой доли глубины, тыл
## догоняет (push_win_cmp); растянутый — весь блок наступает прежним путём
const PUSH_EXT_MAX := 1.3
var _push_held: Dictionary = {}    # строка → true (удержание выдано)
var _push_prev: Dictionary = {}    # sid → true (в прошлый такт была скорость)
var _push_tail_ms: int = 0
## Стендам: sid → [P сглаж., режим 0-3 (−1 — коробка), скорость Vector2, корень узла, W]
var push_state: Dictionary = {}
var push_nodes_n: int = 0
var push_ticks: int = 0
## sid → true: «Защита» с живым передним рядом в узле — массой и толчком
## удара не сдвигается (Unit._apply_push спрашивает push_immovable)
var _push_immov: Dictionary = {}

func push_immovable(sid: int) -> bool:
	return _Opt.push_nodes and _push_immov.has(sid)

func _push_find(parent: Dictionary, x: int) -> int:
	var r: int = x
	while int(parent[r]) != r:
		r = int(parent[r])
	var c: int = x
	while int(parent[c]) != r:
		var nx: int = int(parent[c])
		parent[c] = r
		c = nx
	return r

func _push_union(parent: Dictionary, a: int, b: int) -> void:
	var ra: int = _push_find(parent, a)
	var rb: int = _push_find(parent, b)
	if ra != rb:
		parent[maxi(ra, rb)] = mini(ra, rb)

## Окно напора после срыва в рывок: sid → срок (игровые мс). Ставит start_wall_charge
var _rush_push_until: Dictionary = {}
func squad_rush_push(sid: int) -> void:
	if sid > 0 and _Opt.wall_push_sec > 0.0:
		_rush_push_until[sid] = Unit.game_ms() + int(_Opt.wall_push_sec * 1000.0)

## Вес отряда: Vector2(давит, держит)
func _push_weight(sid: int, sq: Dictionary, now: int) -> Vector2:
	var n: int = (sq["members"] as Array).size()
	if n <= 0:
		return Vector2.ZERO
	var w: float = float(n) * _UCfg.push_weight(String(sq.get("type", "")))
	if _Opt.front_band_hold and _Opt.front_band_press:
		w *= 1.0 + front_backing(sid) / float(n)
	w *= PUSH_MORALE_MIN + (1.0 - PUSH_MORALE_MIN) * clampf(squad_morale_frac(sid), 0.0, 1.0)
	var j: Variant = _push_join.get(sid)
	var age: float = 0.0 if j == null else float(now - int(j)) * 0.001
	w *= clampf(age / PUSH_RAMP_SEC, 0.0, 1.0) * (1.0 + PUSH_IMPULSE_PEAK * maxf(0.0, 1.0 - age / PUSH_IMPULSE_SEC))
	var rp: Variant = _rush_push_until.get(sid)
	if rp != null and int(rp) > now and _Opt.rush_push_k > 1.0:
		# Срыв в рывок (ТЗ 18.11.2026, письмо 12): отряд давит всё окно, а не только серию ударов
		w *= maxf(_Opt.rush_push_k, PUSH_RAGE_K if _rage_squad(sid) else 1.0)
	elif _rage_squad(sid):
		w *= PUSH_RAGE_K
	if squad_holds_ground(sid):
		return Vector2(0.0, w * PUSH_BRACE)
	return Vector2(w, w)

## «Защита» несдвигаема, пока жив передний ряд: живых не меньше ширины
## передней шеренги разметки
func _push_front_alive(sq: Dictionary, ax: Vector2) -> bool:
	var n: int = (sq["members"] as Array).size()
	var sl: Variant = sq.get("slots")
	if sl == null or (sl as Array).is_empty():
		return n > 0
	var cv: Variant = sq.get("course")
	var c: Vector3 = cv if cv is Vector3 else Vector3.ZERO
	var dx: float = c.x
	var dz: float = c.z
	if dx * dx + dz * dz < 0.01:
		dx = ax.x
		dz = ax.y
	var mx := -INF
	for p in (sl as Array):
		mx = maxf(mx, (p as Vector3).x * dx + (p as Vector3).z * dz)
	var w := 0
	for p in (sl as Array):
		if (p as Vector3).x * dx + (p as Vector3).z * dz >= mx - 0.3:
			w += 1
	return n >= w

## Глубина строя вдоль оси: по живым (10-90-й перцентиль) и не глубже
## разметки — у рыхлого отряда сжимается плотная часть, а оторвавшийся тыл
## (дальше d от линии контакта) идёт сам
func _push_depth(sq: Dictionary, ax: Vector2) -> float:
	var al: Array = []
	for m in (sq["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			var up: Vector3 = (m as Unit).global_position
			al.append(up.x * ax.x + up.z * ax.y)
	var d: float = 0.0
	if al.size() >= 2:
		al.sort()
		var n: int = al.size()
		d = float(al[int(float(n - 1) * 0.9)]) - float(al[int(float(n - 1) * 0.1)])
	var sl: Variant = sq.get("slots")
	if sl != null and not (sl as Array).is_empty():
		var lo := INF
		var hi := -INF
		for p in (sl as Array):
			var a: float = (p as Vector3).x * ax.x + (p as Vector3).z * ax.y
			lo = minf(lo, a)
			hi = maxf(hi, a)
		if al.size() < 2 or hi - lo < d:
			d = hi - lo
	return maxf(d, 0.0)

## Сдвиг разметки и постов вслед за сносом: mode 1 — гармошка (передний край
## на dm прочь, тыл на месте), 2 — весь отряд прочь, 3 — весь вперёд,
## 4 — расправление (перед на месте, тыл на dm прочь, push_cmp_relax),
## 5 — гармошка победителя (перед на dm вперёд, тыл долей), 6 — тыл догоняет
## перед (тыл на dm вперёд, перед на месте)
func _push_shift_marks(sq: Dictionary, ax: Vector2, dm: float, mode: int, d: float) -> void:
	var sl: Variant = sq.get("slots")
	var sgn: float = 1.0 if (mode == 3 or mode == 5 or mode == 6) else -1.0
	var sfs := -INF
	if sl != null:
		for p in (sl as Array):
			sfs = maxf(sfs, (p as Vector3).x * ax.x + (p as Vector3).z * ax.y)
	var dd: float = maxf(d, 0.3)
	if sl != null:
		var slots: Array = sl
		for i in range(slots.size()):
			var p: Vector3 = slots[i]
			var f: float = 1.0
			if mode == 1 or mode == 5:
				f = clampf(1.0 - (sfs - (p.x * ax.x + p.z * ax.y)) / dd, 0.0, 1.0)
			elif mode == 4 or mode == 6:
				f = clampf((sfs - (p.x * ax.x + p.z * ax.y)) / dd, 0.0, 1.0)
			slots[i] = p + Vector3(ax.x * sgn * dm * f, 0.0, ax.y * sgn * dm * f)
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if not u.post_pos.is_finite() or (u.post_pos - u.global_position).length_squared() >= 900.0:
			continue
		var f2: float = 1.0
		if (mode == 1 or mode == 5) and sfs > -INF:
			f2 = clampf(1.0 - (sfs - (u.post_pos.x * ax.x + u.post_pos.z * ax.y)) / dd, 0.0, 1.0)
		elif (mode == 4 or mode == 6) and sfs > -INF:
			f2 = clampf((sfs - (u.post_pos.x * ax.x + u.post_pos.z * ax.y)) / dd, 0.0, 1.0)
		u.post_pos += Vector3(ax.x * sgn * dm * f2, 0.0, ax.y * sgn * dm * f2)
	mass_drift_shift += dm

func _push_nodes_tick(now: int) -> void:
	push_ticks += 1
	var rec: PackedFloat32Array = army.push_contacts(PUSH_PAD, MASS_PRESS_REACH)
	var parent: Dictionary = {}
	var cnt: Dictionary = {}
	var csx: Dictionary = {}
	var csz: Dictionary = {}
	# Чужие строки, упёршиеся В этот отряд: sid → Vector3(Σx, Σz, n) — ось
	# фронта отряда (свои контактные → чужие, что давят именно его)
	var tin: Dictionary = {}
	var k := 0
	var nrec: int = rec.size()
	while k + 4 < nrec:
		var a: int = int(rec[k])
		var b: int = int(rec[k + 1])
		k += 5
		if not squads.has(a) or not squads.has(b):
			continue
		var ca: Variant = cnt.get(a)
		cnt[a] = (0.0 if ca == null else float(ca)) + rec[k - 3]
		var xa: Variant = csx.get(a)
		csx[a] = (0.0 if xa == null else float(xa)) + rec[k - 2]
		var za: Variant = csz.get(a)
		csz[a] = (0.0 if za == null else float(za)) + rec[k - 1]
		var tb: Variant = tin.get(b)
		tin[b] = (Vector3.ZERO if tb == null else (tb as Vector3)) + Vector3(rec[k - 2], rec[k - 1], rec[k - 3])
		if not parent.has(a):
			parent[a] = a
		if not parent.has(b):
			parent[b] = b
		_push_union(parent, a, b)
	# Союзники, упёршиеся рядом, — один узел (стенка на стенку 2 на 2)
	var ck: Array = cnt.keys()
	for i in range(ck.size()):
		var si: int = int(ck[i])
		var fi: int = int((squads[si] as Dictionary).get("faction", -1))
		var pi := Vector2(float(csx[si]), float(csz[si])) / float(cnt[si])
		for j in range(i + 1, ck.size()):
			var sj: int = int(ck[j])
			if int((squads[sj] as Dictionary).get("faction", -1)) != fi:
				continue
			var pj := Vector2(float(csx[sj]), float(csz[sj])) / float(cnt[sj])
			if pi.distance_squared_to(pj) <= PUSH_ALLY_R * PUSH_ALLY_R:
				_push_union(parent, si, sj)
	# Узлы: корень → список отрядов
	var nodes: Dictionary = {}
	for s in parent:
		var r: int = _push_find(parent, int(s))
		if not nodes.has(r):
			nodes[r] = []
		(nodes[r] as Array).append(int(s))
		_push_seen[int(s)] = now
		if not _push_join.has(int(s)):
			_push_join[int(s)] = now
	push_nodes_n = nodes.size()
	var alpha: float = 1.0 - exp(-MASS_SEC / PUSH_TAU)
	var nf: int = Constants.FACTION_COUNT
	var assign_s := PackedInt32Array()
	var assign_p := PackedFloat32Array()
	var drift_now: Dictionary = {}
	# Победители под гармошкой (push_win_cmp): их контактным строкам удержания нет
	var win_rows: Dictionary = {}
	var moving: Dictionary = {}
	var state: Dictionary = {}
	var immov: Dictionary = {}
	var box_rows := PackedInt32Array()
	for r in nodes:
		var list: Array = nodes[r]
		var wp := PackedFloat32Array(); wp.resize(nf)
		var wr := PackedFloat32Array(); wr.resize(nf)
		var sx := PackedFloat32Array(); sx.resize(nf)
		var sz := PackedFloat32Array(); sz.resize(nf)
		var sn := PackedFloat32Array(); sn.resize(nf)
		var wts: Dictionary = {}
		for s in list:
			var sq: Dictionary = squads[s]
			var f: int = int(sq.get("faction", -1))
			if f < 0 or f >= nf:
				continue
			var w: Vector2 = _push_weight(int(s), sq, now)
			wts[s] = w
			wp[f] += w.x
			wr[f] += w.y
			var cs: Variant = cnt.get(s)
			if cs != null:
				sx[f] += float(csx[s])
				sz[f] += float(csz[s])
				sn[f] += float(cs)
		# Средний сглаженный P стороны — стартовое значение для вошедшего
		var side_p := PackedFloat32Array(); side_p.resize(nf)
		var side_pn := PackedFloat32Array(); side_pn.resize(nf)
		for s in list:
			var pv: Variant = _push_p.get(s)
			if pv != null:
				var f0: int = int((squads[s] as Dictionary).get("faction", -1))
				if f0 >= 0 and f0 < nf:
					side_p[f0] += float(pv)
					side_pn[f0] += 1.0
		# Первый проход: P, ось, проигравшие
		var info: Dictionary = {}
		var node_loser_moves := false
		for s in list:
			var sq: Dictionary = squads[s]
			var f: int = int(sq.get("faction", -1))
			if f < 0 or f >= nf:
				continue
			var wpo := 0.0
			var wro := 0.0
			var ox := 0.0
			var oz := 0.0
			var on := 0.0
			for g in range(nf):
				if g == f:
					continue
				wpo += wp[g]
				wro += wr[g]
				ox += sx[g]
				oz += sz[g]
				on += sn[g]
			var p_in: float = (wr[f] - wpo) / (wr[f] + wpo) if wr[f] + wpo > 0.0 else 0.0
			var p_out: float = (wp[f] - wro) / (wp[f] + wro) if wp[f] + wro > 0.0 else 0.0
			var raw: float = 0.0
			if p_in < 0.0 and p_out <= 0.0:
				raw = p_in
			elif p_out > 0.0:
				raw = p_out
			var pv: Variant = _push_p.get(s)
			var pf: float
			if pv != null:
				pf = float(pv)
			else:
				pf = side_p[f] / side_pn[f] if side_pn[f] > 0.0 else 0.0
			pf += alpha * (raw - pf)
			_push_p[s] = pf
			# Ось: центр своих контактных → центр чужих, что давят ИМЕННО этот
			# отряд (фланговый удар узла не поворачивает фронт соседа); нет
			# своих/чужих контактных — центры стороны в узле
			var own_c := Vector2.INF
			var cs1: Variant = cnt.get(s)
			if cs1 != null and float(cs1) > 0.0:
				own_c = Vector2(float(csx[s]), float(csz[s])) / float(cs1)
			elif sn[f] > 0.0:
				own_c = Vector2(sx[f], sz[f]) / sn[f]
			else:
				var cc: Variant = _squad_centre.get(s)
				if cc != null:
					own_c = cc
			var foe_c := Vector2.INF
			var ti: Variant = tin.get(s)
			if ti != null and (ti as Vector3).z > 0.0:
				foe_c = Vector2((ti as Vector3).x, (ti as Vector3).y) / (ti as Vector3).z
			elif on > 0.0:
				foe_c = Vector2(ox, oz) / on
			var ax := Vector2.ZERO
			if foe_c.is_finite() and own_c.is_finite():
				ax = foe_c - own_c
				if ax.length() < 0.3:
					var cc2: Variant = _squad_centre.get(s)
					if cc2 != null and (cc2 as Vector2).is_finite():
						ax = foe_c - (cc2 as Vector2)
			if ax.length() < 0.3:
				info[s] = [pf, 0, ax]
				continue
			ax = ax.normalized()
			var sp: float = MASS_DRIFT_SPEED * smoothstep(PUSH_DEAD, PUSH_FULL, absf(pf))
			var mode := 0
			var wall: bool = squad_holds_ground(int(s)) and _push_front_alive(sq, ax)
			if wall:
				immov[s] = true
			# Стрелки сами в контакт не входят (cnt пуст): под push_mass_only их теснит масса
			# тех, кто в них упёрся (tin — пары контакта, где отряд — цель)
			if pf <= -PUSH_DEAD and (cnt.has(s) or (_Opt.push_mass_only and tin.has(s))) and sp > 0.0:
				var hard: bool = _shock_squad(int(s)) or (_Opt.melee_reach_fight and _rage_squad(int(s)))
				var immovable: bool = wall or hard
				if not immovable:
					mode = 1
					node_loser_moves = true
				elif wall and not hard and _Opt.push_wall_cmp and float(_push_cmp.get(s, 1.0)) > PUSH_WALL_CMP_MIN + 0.001:
					# «Защита» поджимается внутри строя, не отступая (решение 01.12.2026)
					info[s] = [pf, 1, ax, sp, true]
					node_loser_moves = true
					continue
			elif _Opt.push_follow and pf >= PUSH_DEAD and cnt.has(s) and sp > 0.0 and not squad_holds_ground(int(s)) \
					and not _shock_squad(int(s)):
				mode = 3
			info[s] = [pf, mode, ax, sp]
		# Второй проход: исполнение
		for s in list:
			var iv: Variant = info.get(s)
			if iv == null:
				continue
			var ia: Array = iv
			var pf: float = ia[0]
			var mode: int = ia[1]
			var ax: Vector2 = ia[2]
			var wv: Variant = wts.get(s)
			var st_w: float = (wv as Vector2).y if wv != null else 0.0
			if mode == 3 and not node_loser_moves:
				mode = 0
			# Ручка mass_drift выключена — P и узлы считаются, но никто не едет
			if not _Opt.mass_drift:
				mode = 0
			if mode == 0:
				state[s] = [pf, 0, Vector2.ZERO, r, st_w]
				continue
			var sq: Dictionary = squads[s]
			var sp: float = ia[3]
			var dm: float = sp * MASS_SEC
			var b: Dictionary = box.box_of(int(s))
			if mode == 1:
				var v := -ax * sp
				var wall_c: bool = ia.size() > 4 and bool(ia[4])
				if wall_c and not b.is_empty():
					state[s] = [pf, 0, Vector2.ZERO, r, st_w]
					continue
				drift_now[s] = v
				moving[s] = true
				if not b.is_empty():
					b["drift"] = v
					state[s] = [pf, -1, v, r, st_w]
					mass_drift_shift += dm
					# Коробку пятит её грань; шаг навстречу у её бойцов снят, как
					# в прежнем сносе (иначе ударные ряды доступали к цели, грань
					# уезжала, и коробка растягивалась: qa_box_front A4 0.9 → 2.2)
					for mb in (sq["members"] as Array):
						if mb != null and is_instance_valid(mb) and (mb as Unit)._soa >= 0:
							box_rows.append((mb as Unit)._soa)
					continue
				if not _push_dnom.has(s):
					_push_dnom[s] = maxf(_push_depth(sq, ax), 0.3)
					_push_cmp[s] = 1.0
				if _Opt.push_cmp_relax:
					_push_ax[s] = ax
					_push_slots_ref[s] = sq.get("slots")
				var dnom: float = _push_dnom[s]
				var cmp: float = _push_cmp[s]
				var d: float = dnom * cmp
				var cmin: float = PUSH_WALL_CMP_MIN if wall_c else PUSH_CMP_MIN
				if cmp > cmin + 0.001 and dnom > 0.35:
					_push_shift_marks(sq, ax, dm, 1, d)
					_push_cmp[s] = maxf(cmin, cmp - dm / dnom)
				else:
					mode = 2
					d = dnom * PUSH_CMP_MIN
					# Запас сжатия исчерпан — блок пятится медленнее: упор массы
					if _Opt.push_block_slow:
						v *= PUSH_BLOCK_SLOW
						dm *= PUSH_BLOCK_SLOW
						drift_now[s] = v
					_push_shift_marks(sq, ax, dm, 2, d)
				assign_s.append(int(s))
				assign_p.append_array(PackedFloat32Array([v.x, v.y, ax.x, ax.y, d, float(mode)]))
				state[s] = [pf, mode, v, r, st_w]
			else:
				var v3 := ax * sp
				moving[s] = true
				if not b.is_empty():
					# Коробка-победитель доступает сама (грань к standoff)
					state[s] = [pf, -1, v3, r, st_w]
					continue
				# Гармошка победителя (push_win_cmp): перед впереди, тыл долей
				# 1 − x/d, строй тянется до PUSH_EXT_MAX; дальше — весь блок
				if _Opt.push_win_cmp:
					if not _push_dnom.has(s):
						_push_dnom[s] = maxf(_push_depth(sq, ax), 0.3)
						_push_cmp[s] = 1.0
					_push_ax[s] = ax
					_push_slots_ref[s] = sq.get("slots")
					var dn_w: float = _push_dnom[s]
					var cm_w: float = _push_cmp[s]
					if cm_w < PUSH_EXT_MAX - 0.001 and dn_w > 0.35:
						_push_shift_marks(sq, ax, dm, 5, dn_w * cm_w)
						_push_cmp[s] = minf(PUSH_EXT_MAX, cm_w + dm / dn_w)
						win_rows[s] = true
						assign_s.append(int(s))
						assign_p.append_array(PackedFloat32Array([v3.x, v3.y, ax.x, ax.y, dn_w * cm_w, 1.0]))
						state[s] = [pf, 3, v3, r, st_w]
						continue
				_push_shift_marks(sq, ax, dm, 3, PUSH_FRONT_BLOCK_M)
				assign_s.append(int(s))
				assign_p.append_array(PackedFloat32Array([v3.x, v3.y, ax.x, ax.y, PUSH_FRONT_BLOCK_M, 3.0]))
				state[s] = [pf, 3, v3, r, st_w]
		# Голос пуша: проигравший и самый тяжёлый с другой стороны
		for s in list:
			if not drift_now.has(s):
				continue
			var c0: Variant = _squad_centre.get(s)
			if c0 != null and (c0 as Vector2).is_finite():
				_push_voice_squad(int(s), c0)
	# Снять скорость у вышедших из сноса (строки и коробки)
	for s in _push_prev:
		if moving.has(s):
			continue
		if squads.has(s):
			var b2: Dictionary = box.box_of(int(s))
			if not b2.is_empty():
				b2.erase("drift")
		assign_s.append(int(s))
		assign_p.append_array(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
	for s in _mass_drift:
		if not drift_now.has(s) and squads.has(s):
			var b3: Dictionary = box.box_of(int(s))
			if not b3.is_empty():
				b3.erase("drift")
	var held: PackedInt32Array = army.push_assign(assign_s, assign_p) if not assign_s.is_empty() else PackedInt32Array()
	held.append_array(box_rows)
	# Удержание шага навстречу — только у строк в контакте проигрывающих
	var new_held: Dictionary = {}
	var rcap: int = _row_units.size()
	for row in held:
		if row < 0 or row >= rcap:
			continue
		var uv = _row_units[row]
		if uv == null or not is_instance_valid(uv):
			continue
		if not win_rows.is_empty() and win_rows.has((uv as Unit).squad_id):
			continue
		(uv as Unit)._mass_hold_until = now + PUSH_HOLD_MS
		new_held[row] = true
	for row in _push_held:
		if new_held.has(row) or int(row) >= rcap:
			continue
		var uv2 = _row_units[int(row)]
		if uv2 != null and is_instance_valid(uv2):
			(uv2 as Unit)._mass_hold_until = 0
	_push_held = new_held
	_push_prev = moving
	_mass_drift = drift_now
	mass_drift_squads = moving.size()
	if not moving.is_empty():
		_push_tail_ms = now + 1500
	push_state = state
	_push_immov = immov
	# ── ГАРМОШКА РАСПРАВЛЯЕТСЯ (01.12.2026, ручка push_cmp_relax) ─────────
	# Сжатие только копилось: после исчерпания (PUSH_CMP_MIN) каждый новый
	# толчок пятил отряд целиком «камушком», а через PUSH_FORGET_MS сжатая
	# разметка перемерялась как новая полная глубина. Теперь, пока отряд не
	# проигрывает, тыл отходит назад по оси сжатия (перед стоит у врага) до
	# строевой глубины — и следующий толчок снова сначала сжимает строй
	if _Opt.push_cmp_relax:
		for s in _push_cmp.keys():
			if drift_now.has(s) or moving.has(s):
				continue
			var cmp_r: float = _push_cmp[s]
			# Сжатый в контакте не расправляется: тыл свалки подтягивается к
			# фронту (qa_loose_squad C3) — расправление после выхода из боя.
			# Растянутый победитель (cmp > 1) — тыл догоняет перед сразу, как
			# только отряд перестал наступать
			if cmp_r < 1.0 and _push_seen.has(s) and now - int(_push_seen[s]) < PUSH_RELAX_AFTER_MS:
				continue
			var sqr: Variant = squads.get(s)
			var axv: Variant = _push_ax.get(s)
			var dnv: Variant = _push_dnom.get(s)
			var at_one: bool = absf(cmp_r - 1.0) < 0.001
			if sqr == null or axv == null or dnv == null or at_one 					or not is_same((sqr as Dictionary).get("slots"), _push_slots_ref.get(s)):
				# Новый приказ или отряда нет — расправлять нечего
				if not _push_seen.has(s) or sqr == null or at_one or axv == null 						or not is_same((sqr as Dictionary).get("slots") if sqr != null else null, _push_slots_ref.get(s)):
					_push_cmp.erase(s)
					_push_dnom.erase(s)
					_push_ax.erase(s)
					_push_slots_ref.erase(s)
				continue
			var dn_r: float = dnv
			var dr: float = minf(PUSH_CMP_RELAX * MASS_SEC, absf(1.0 - cmp_r)) * dn_r
			if cmp_r < 1.0:
				_push_shift_marks(sqr, axv, dr, 4, dn_r * cmp_r)
				_push_cmp[s] = minf(1.0, cmp_r + dr / dn_r)
			else:
				_push_shift_marks(sqr, axv, dr, 6, dn_r * cmp_r)
				_push_cmp[s] = maxf(1.0, cmp_r - dr / dn_r)
			mass_drift_shift -= dr
	# Забыть отряды, давно вышедшие из контакта (сжатие, вход, P)
	if push_ticks % 4 == 0:
		for s in _push_seen.keys():
			if now - int(_push_seen[s]) > PUSH_FORGET_MS or not squads.has(s):
				_push_seen.erase(s)
				_push_p.erase(s)
				_push_join.erase(s)
				# Недорасправленный строй дорасправляется (ветка выше)
				if _Opt.push_cmp_relax and squads.has(s) and absf(float(_push_cmp.get(s, 1.0)) - 1.0) >= 0.001:
					continue
				_push_cmp.erase(s)
				_push_dnom.erase(s)
				_push_ax.erase(s)
				_push_slots_ref.erase(s)

func _sweep_food(delta: float) -> void:
	_food_timer -= delta
	if _food_timer > 0.0:
		return
	_food_timer = _UCfg.FOOD_UPKEEP_TICK
	for f0 in _UCfg.FOOD_UPKEEP_FACTIONS:
		var f: int = int(f0)
		var workers := 0
		var combat := 0
		var soldiers := 0.0
		var heads_raw := 0.0
		var food_extra := 0.0
		var gold_rate := 0.0
		for key in squads:
			var sq: Dictionary = squads[key]
			if int(sq["faction"]) != f:
				continue
			# Павший снимается с отряда в тот же кадр (Unit._die →
			# remove_from_squad), поэтому «живые есть» — это непустой состав;
			# поштучно считаются только одиночки-рабочие (BigStand-5, этап 4:
			# обход четырёх тысяч бойцов раз в секунду ради этого счёта был
			# горбом хвоста тика в 2-3 мс)
			var mem: Array = sq["members"]
			if mem.is_empty():
				continue
			var sid: int = int(key)
			if squad_is_single_agent(sid):
				for m in mem:
					if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
						workers += 1
			else:
				# ЕСТ КАЖДЫЙ БОЕЦ (ТЗ 12.10.2026): головы отряда × множитель
				# рода; монахи и прочие «не боевые» тоже едят. Павшие из состава
				# сняты тем же кадром — размер массива и есть живые головы
				var heads: float = float(mem.size()) \
					* float(_UCfg.FOOD_UPKEEP_UNIT_MULT.get(String(sq["type"]), 1.0))
				soldiers += heads
				heads_raw += float(mem.size())
				combat += 1
				# ── ЭЛИТА ЕСТ БОЛЬШЕ, И ЕЩЁ ЗОЛОТО (заказ 13.09.2026) ──────
				# Отряд с лычками содержится дороже новобранца: еды больше на
				# долю за лычку, плюс отдельная статья золотом. Ранг берётся у
				# САМОГО ОТРЯДА — правило накрывает и элиту Крепости, и отряд,
				# доросший до лычек в бою: платят за ОПЫТ, а не за место найма
				var vet: int = int(sq.get("level", 0))
				if vet > 0:
					food_extra += heads * _UCfg.FOOD_UPKEEP_SOLDIER_PER_SEC \
						* (_UCfg.keep_food_mult(vet) - 1.0)
					gold_rate += _UCfg.keep_gold_rate(vet)
		# ── БОЛЬШАЯ АРМИЯ ЕСТ ДОРОЖЕ (ТЗ 28.10.2026, блок 2) ─────────────────
		# Сверх FOOD_UPKEEP_BIG_ARMY_HEADS живых голов ставка на голову растёт
		# (unit_stats_config.food_upkeep_mult; ручка perf_config.food_big_army):
		# 40+ отрядов без «выхода мяса» из кузницы — дефицит, а не склад
		var rate: float = float(workers) * _UCfg.FOOD_UPKEEP_WORKER_PER_SEC \
			+ soldiers * _UCfg.FOOD_UPKEEP_SOLDIER_PER_SEC * _UCfg.food_upkeep_mult(heads_raw) + food_extra
		food_upkeep_rate[f] = rate
		food_upkeep_workers[f] = workers
		food_upkeep_squads[f] = combat
		ResourceManager.set_upkeep(f, Constants.RESOURCE_FOOD, rate)
		var short: float = ResourceManager.consume(f, Constants.RESOURCE_FOOD, rate * _UCfg.FOOD_UPKEEP_TICK)
		food_starving[f] = short > 0.0
		# ЗОЛОТО ЗА СОДЕРЖАНИЕ ЭЛИТЫ. Нехватка золота — НЕ голод: мораль
		# она не трогает (это дело еды), а бьёт по кошельку — платить
		# нечем, значит нечем и нанимать
		gold_upkeep_rate[f] = gold_rate
		ResourceManager.set_upkeep(f, Constants.RESOURCE_GOLD, gold_rate)
		if gold_rate > 0.0:
			ResourceManager.consume(f, Constants.RESOURCE_GOLD,
				gold_rate * _UCfg.FOOD_UPKEEP_TICK)

## Сколько золота в секунду уходит на содержание элиты (для панели ресурсов)
var gold_upkeep_rate: Dictionary = {}

func is_starving(faction: int) -> bool:
	return bool(food_starving.get(faction, false))

func _sweep_morale(delta: float) -> void:
	# Часы по веткам такта (perf_config.sys_meter, аудит 6000): пик t_morale
	# 27-39 мс не читался по общему ведру
	var _sm: bool = _Opt.sys_meter
	var _s0: int = Time.get_ticks_usec() if _sm else 0
	_drain_panic_queue()
	if _sm: _s0 = _sys_lap("m_panic_q", _s0)
	if not _shove.is_empty():
		_tick_shoves()
		if _sm: _s0 = _sys_lap("m_shove", _s0)
	# Часы идут КАЖДЫЙ кадр, а не только при пустой очереди: иначе период
	# удлинялся бы на время разбора (до целого такта), и голод тянул мораль
	# вдвое медленнее (qa_food_economy C3)
	_morale_timer -= delta
	var now: int = Unit.game_ms()
	var per: int = 0
	if _morale_timer <= 0.0:
		_morale_timer = MORALE_SWEEP_SEC
		# Не разобранный остаток прежнего такта дорабатывается сейчас же —
		# никто не обслуживается реже раза в период
		per += _morale_queue.size()
		_morale_queue = squads.keys() + _morale_queue if not _morale_queue.is_empty() else squads.keys()
	if _morale_queue.is_empty():
		return
	# Доля очереди на этот кадр: вся очередь укладывается в период такта
	per += maxi(int(ceil(float(squads.size()) * delta / MORALE_SWEEP_SEC)), 1)
	while per > 0 and not _morale_queue.is_empty():
		per -= 1
		if _sm: _s0 = _sys_lap("m_loop", _s0)
		var sid: int = int(_morale_queue.pop_back())
		var sqv: Variant = squads.get(sid)
		if sqv == null:
			continue
		var sq: Dictionary = sqv
		if (sq["members"] as Array).is_empty():
			continue
		# 0. ОТРЯД СВИНОБОССА НЕ ЛОМАЕТСЯ (ТЗ 02.11.2026, ручка boss_iron_morale):
		# мораль не тает, паники нет ни у босса, ни у его свиты — стоят до конца
		if _Opt.boss_iron_morale and bool(sq.get("boss", false)):
			continue
		# 1. СРОК СТУПОРА ВЫШЕЛ — ОТРЯД СНОВА СЛУШАЕТ ПРИКАЗЫ
		var until: int = int(sq.get("panic_until", 0))
		if until > 0:
			if now >= until:
				_end_panic(sid)
				if _sm: _s0 = _sys_lap("m_end_panic", _s0)
			else:
				# Связность отряда держится тактом морали, а не одной раздачей
				# точек в момент срыва (см. _panic_regroup)
				_panic_regroup(sid)
				if _sm: _s0 = _sys_lap("m_regroup", _s0)
			continue                     # паникующему остальное не считаем
		# 1а. СТОРОЖ «БЕЗ УПРАВЛЕНИЯ» (письмо 17.11.2026): см. _no_control_check
		if _Opt.no_control_guard and bool(sq.get("no_control", false)):
			_no_control_check(sid, sq, now)
		# 1б. ОЧЕРЕДЬ НА ЛЕЧЕНИЕ (ТЗ 19.09.2026): отбежавший идёт в замок или
		# ждёт у него места — мораль и пороги ему не считаются, второй паники
		# не бывает
		if bool(sq.get("heal_queue", false)):
			_tick_heal_queue(sid, sq, now)
			if _sm: _s0 = _sys_lap("m_heal_q", _s0)
			continue
		# 1в. ИДЁТ В ЗАМОК ПО ЗАЯВКЕ (ТЗ 29.09.2026, блок 5): паника по дороге
		# снимала отход, и сторож замка отменял поход — раненые «не доходили»
		if bool(sq.get("to_castle", false)):
			continue
		# 2. ВНЕ БОЯ МОРАЛЬ ВОЗВРАЩАЕТСЯ.
		# «В БОЮ» ДЛЯ МОРАЛИ — ЭТО «НАС БЬЮТ», А НЕ «У НАС ЕСТЬ ЦЕЛЬ» (срочный
		# багфикс 19.09.2026): squad_in_combat отвечает «да» уже на ПРИКАЗ
		# атаки, и лучники (база морали 45) срывались относительным порогом
		# (0.45 < 1.0 × PANIC_RATIO) в первый же такт после ПКМ по коннице —
		# без единого выстрела и без единой потери (запись партии, 08:47)
		if not squad_in_combat(sid) or not squad_hit_recently(sid):
			if _Opt.rest_regen and now >= int(sq.get("rest_next_ms", 0)):
				_rest_regen(sid, sq, now)
			# ГОЛОД (10.09.2026): склад еды пуст — мораль вне боя не
			# восстанавливается, а тает до пола (выше порога паники)
			if bool(food_starving.get(int(sq["faction"]), false)):
				if squad_morale_frac(sid) > _UCfg.STARVE_MORALE_FLOOR:
					squad_add_morale(sid, -_UCfg.STARVE_MORALE_PER_SEC * MORALE_SWEEP_SEC)
				continue
			# ── ОТДЫХ ВОЗВРАЩАЕТ СВОЮ МОРАЛЬ, А НЕ ПОТОЛОК (19.09.2026) ────
			# Регенерация шла до MORALE_MAX = 100 у всех родов войск: отдохнувший
			# копейщик (база 75) стоял на 100, а относительный порог паники
			# (PANIC_RATIO 0.5) сравнивал с ним лучника на его базе 45 — стрелки
			# срывались с ПЕРВОГО выстрела по любому постоявшему противнику
			# (qa_target_lock C2 «в зоне огня 0 из 5»: паника на 69-м такте).
			# База — средняя мораль состава с наградами; выше неё не лечимся,
			# а стоящему выше базы (PANIC_RECOVER_MORALE) ничего не снимаем
			# База — среднее по живым; меняют её только состав и аура реликвии
			# (morale_epoch) — между ними берётся из отряда (tail_core)
			var base_m: float
			if _Opt.tail_core and (_Opt.tail_core_parts & 4) != 0:
				var bkey: int = (sq["members"] as Array).size() * 1000003 + morale_epoch
				if int(sq.get("base_m_key", -1)) == bkey:
					base_m = float(sq["base_m"])
				else:
					base_m = _squad_base_morale(sid)
					if _alive_in_squad(sid) == (sq["members"] as Array).size():
						sq["base_m_key"] = bkey
						sq["base_m"] = base_m
			else:
				base_m = _squad_base_morale(sid)
			var cur_m: float = squad_morale(sid)
			if cur_m < base_m:
				squad_add_morale(sid, minf(_UCfg.MORALE_REGEN_PER_SEC * MORALE_SWEEP_SEC,
					base_m - cur_m))
			continue
		# 3. ПОРОГ ПАНИКИ — ТОЛЬКО КРИТИЧЕСКИЕ ПОТЕРИ (срочный багфикс
		#    19.09.2026). Прежние три порога (абсолютный по морали, «осталось
		#    шестеро», относительный «вдвое ниже противника») сняты как
		#    ТРИГГЕРЫ: относительный срывал лучников (база 45) с первого
		#    приказа на любого противника с моралью 100, абсолютный — на
		#    трети потерь. Мораль по-прежнему считается (HUD, голод, отдых),
		#    но срыв решают ЖИВЫЕ: их не больше PANIC_ALIVE_FRAC полного
		#    штата, отряд в бою и его били за окно RECENT_HIT_WINDOW_MS
		#    (проверено выше). Полный состав не паникует никогда
		var alive_n: int = -1
		if _Opt.tail_core and (_Opt.tail_core_parts & 4) != 0:
			var msc: int = army.squad_tail_scan(sid, Unit.State.IDLE, Unit.State.MOVING, Unit.State.ATTACKING)
			if (msc & 0xFFF) == (sq["members"] as Array).size():
				alive_n = (msc >> 12) & 0xFFF
		if alive_n < 0:
			alive_n = _alive_in_squad(sid)
		var full_n: int = squad_full_size(sid)
		if alive_n <= 0 or alive_n >= full_n:
			continue
		# Легенда при половине состава уходит в крепость восстановиться
		if _Opt.legend_retreat and _legend_retreat(sid, sq, alive_n, full_n):
			if _sm: _s0 = _sys_lap("m_legend", _s0)
			continue
		# ── ПРЕДПАНИКА (ТЗ 27.11.2026, ручка prepanic) ── на прежнем пороге
		# отряд только пугается: метка «на грани» (полый белый «!»,
		# StateMarkers.KIND_PREPANIC) держится, пока его бьют; жребий бегства —
		# с порога вдвое ниже. «Непреклонные» не пугаются: бежать им не дано
		if float(alive_n) > float(full_n) * _UCfg.PREPANIC_ALIVE_FRAC:
			continue
		if _Opt.prepanic:
			if not squad_has_perk(sid, "legend_steadfast"):
				if now >= int(sq.get("prepanic_until_ms", 0)):
					prepanic_marks += 1
				sq["prepanic_until_ms"] = now + PREPANIC_HOLD_MS
			if float(alive_n) > float(full_n) * _UCfg.PANIC_ALIVE_FRAC:
				continue
		# Потолок по роду (конница, ТЗ 11.11.2026): паникуют только последние 1-3 всадника
		var p_cap: int = _UCfg.panic_alive_cap(String(sq.get("type", "")))
		if p_cap > 0 and alive_n > p_cap:
			continue
		# ── ЖРЕБИЙ, А НЕ ГАРАНТИЯ: одна попытка на каждую НОВУЮ потерю ─────
		# ниже порога (по числу живых), а не на каждый такт — иначе шанс за
		# секунду стремился бы к единице. Аура легенды входит в ШАНС: своя
		# делит его, чужая (новобранцу) умножает — та же роль, что была у
		# множителя порога
		if int(sq.get("panic_roll_alive", -1)) == alive_n:
			continue
		sq["panic_roll_alive"] = alive_n
		var chance: float = panic_chance_of(sid)
		var broke: bool = AudioManager.rng.randf() < chance
		panic_rolls += 1
		sq["panic_rolls"] = int(sq.get("panic_rolls", 0)) + 1
		if broke:
			# ── ПАНИКА — СТРОГО ОДИН РАЗ (ТЗ 19.09.2026, «One-Shot Panic Run»)
			# Отряд, уже отбегавший, повторно не пугается: он и так в очереди
			# на лечение либо получил приказ игрока. Цепочка «сорвался →
			# отбежал к кромке → сорвался снова» забивала край карты
			# столбом беглецов с белыми флагами (скриншот 1:18:49) и слала
			# сотни маршрутов в секунду
			if int(sq.get("panic_runs", 0)) >= _UCfg.PANIC_MAX_RUNS:
				# Событие — «предел держит», а не «паника»: аудит партии 29.09
				# насчитал 552 «паники», из них большинство — повторные срывы
				# порога у уже отбегавшего отряда, которые предел глушил.
				# ОДИН РАЗ НА ОТРЯД (разбор партии .exe 28.10.2026): жребий
				# бросается на каждую новую потерю, и отряд 564 орды дал 21
				# событие за 14 с — 649 «пределов» (18 % событий) выталкивали
				# из буфера телеметрии всё остальное
				if not bool(sq.get("panic_capped_noted", false)):
					sq["panic_capped_noted"] = true
					tm_event("panic_capped", {"sid": sid, "type": String(sq.get("type", "")),
						"fac": int(sq.get("faction", -1)), "alive": alive_n, "full": full_n})
				# ── ПРИКАЗ ИГРОКА СНЯЛ ОЧЕРЕДЬ — ПРЕДЕЛ ЕЁ НЕ ВОЗВРАЩАЕТ (лог
				# .exe 14.11.2026) ─────────────────────────────────────────────
				# Отряд за пределом паник, посланный игроком в бой или в
				# сторону, на каждой новой потере вставал в очередь заново, и
				# _tick_heal_queue уводил его в замок поверх приказа
				# («internal_move_over_move», вызов _tick_heal_queue, 13 сбросов
				# у копейщиков по 10-33 бойца). Вето снимают лечение и кнопка
				# «в замок»
				var hveto: bool = bool(sq.get("heal_veto", false))
				if not bool(sq.get("heal_queue", false)) and not hveto:
					_enter_heal_queue(sid)
				continue
			tm_event("panic", {"sid": sid, "type": String(sq.get("type", "")), "fac": int(sq.get("faction", -1)),
				"alive": alive_n, "full": full_n})
			_start_panic(sid)
			if _sm: _s0 = _sys_lap("m_start_panic", _s0)
	if _sm: _sys_lap("m_loop", _s0)

## ── ОЧЕРЕДЬ НА ЛЕЧЕНИЕ ПОСЛЕ ПАНИКИ (ТЗ 19.09.2026, «Queued Heal») ─────────
## Отбежавший отряд идёт к БЛИЖАЙШЕЙ своей крепости: место есть — гарнизон
## (штатный request_garrison: отход, ворота, лазарет), места нет — стоит в
## PANIC_HEAL_WAIT_R от кольца замка в покое и раз в PANIC_HEAL_RETRY_SEC
## переспрашивает. Приказов и маршрутов между проверками нет вовсе. Только
## игроку: у красного ИИ и орды свои отходы (ROLE_HEAL, _retreat_broken), и
## два хозяина одного отряда спорили бы приказами. Снимает: приказ игрока
## (squad_forget_combat), вход в гарнизон, гибель отряда
func _enter_heal_queue(sid: int) -> void:
	# ── ВЫЛЕТ .EXE 13.11.2026 (дамп 45364, 0xc0000005 в Dictionary::getptr) ──
	# _end_panic зовёт сюда ПОСЛЕ squad_members(), а тот распускает опустевший
	# отряд прямо в геттере: squads[sid] уже нет. В отладке это лишь SCRIPT
	# ERROR, в релизном шаблоне проверка ключа и типа вырезана — Nil ложится в
	# типизированный Dictionary, и sq["faction"] читает по адресу 0x38
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	# Красный — те же правила очереди у крепости 2 + 8 (ТЗ 23.11.2026, ручка
	# red_heal_queue): его простой штаб стоящих в очереди не трогает (RedHQ)
	if int(sq["faction"]) != Constants.FACTION_PLAYER and not (Constants.is_ai_side(int(sq["faction"]))
			and _Opt.castle_slots_2_8 and _Opt.red_heal_queue):
		return
	sq["heal_queue"] = true
	sq["heal_next_ms"] = 0
	if not sq.has("heal_since_ms"):
		sq["heal_since_ms"] = Unit.game_ms()
	heal_queue_entries += 1

## Кнопка «в замок» (ТЗ 29.09.2026, блок 5): отряд, которого замок не принял
## (полно), встаёт в ту же очередь, что и паникующий, и садится сам по мере
## освобождения мест (_tick_heal_queue)
func squad_queue_heal(sid: int) -> void:
	if sid > 0 and squads.has(sid):
		(squads[sid] as Dictionary).erase("heal_veto")    # игрок сам просит в замок
		_enter_heal_queue(sid)

## Шанс срыва отряда на новой потере ниже порога: PANIC_CHANCE, аура легенды
## делит (чужая — умножает), опыт держит строй — × (1 − vet_panic_resist(ранг))
func panic_chance_of(sid: int) -> float:
	var chance: float = _UCfg.PANIC_CHANCE if panic_chance_override < 0.0 else panic_chance_override
	var mult: float = _legend_morale_mult(sid)
	if mult > 0.0:
		chance = minf(chance / mult, 1.0)
	var raw: Variant = squads.get(sid)
	if _Opt.vet_panic_resist and raw != null:
		chance *= 1.0 - _UCfg.vet_panic_resist(int((raw as Dictionary).get("level", 0)))
	return chance

## ── ОТХОД ЛЕГЕНДЫ НА ВОССТАНОВЛЕНИЕ (ТЗ 30.10.2026, ручка legend_retreat) ──
## Легендарный отряд (ранг LEGEND_TIER) в бою при LEGEND_RETREAT_FRAC живых от
## штата уходит в крепость штатным «в замок» (squad_to_castle): отход сквозь
## своих, лазарет, доукомплектование до штата, выход с прежним рангом. Не чаще
## LEGEND_RETREAT_CD_SEC; орда — нет (у неё свой отход к хижинам). Последнего
## бойца легенды держит «последний выживший» без узла кузницы (Unit._try_last_stand)
var legend_retreats: int = 0

func _legend_retreat(sid: int, sq: Dictionary, alive_n: int, full_n: int) -> bool:
	if int(sq["faction"]) == Constants.FACTION_GOBLIN or bool(sq.get("boss", false)):
		return false
	if int(sq.get("level", 0)) < _UCfg.LEGEND_TIER or squad_is_single_agent(sid):
		return false
	if float(alive_n) > float(full_n) * _UCfg.LEGEND_RETREAT_FRAC:
		return false
	if squad_is_to_castle(sid) or squad_panicked(sid):
		return false
	var now: int = Unit.game_ms()
	var last: Variant = sq.get("legend_retreat_ms")
	if last != null and now - int(last) < int(_UCfg.LEGEND_RETREAT_CD_SEC * 1000.0):
		return false
	probes.ctx = "legend_retreat"
	var lr_ok: bool = squad_to_castle(sid)
	probes.ctx = ""
	if not lr_ok:
		return false
	sq["legend_retreat_ms"] = now
	squad_note_alert(sid)            # «!» над отходящей легендой (ТЗ 05.11.2026)
	legend_retreats += 1
	tm_event("legend_retreat", {"sid": sid, "fac": int(sq["faction"]), "alive": alive_n, "full": full_n})
	return true

## ── «В ЗАМОК» ИГРОКА ДЛЯ ОДНОГО ОТРЯДА (ТЗ 22.10.2026, блок 2) ─────────────
## Ближайшая своя крепость, где есть место, принимает отряд штатно
## (request_garrison: отход, бег, ворота, лазарет). Места нет нигде —
## отряд всё равно уходит СРАЗУ: бегом, в режиме отхода (без ответа на удар
## и перехвата) к воротам ближайшей крепости, встаёт в очередь лечения и
## садится сам, как только место освободится (_tick_heal_queue). false —
## своих крепостей нет
## Нужно ли отряду лечение или пополнение (ТЗ 07.12.2026, ручка
## heal_wounded_only): выбит хоть один боец или у живого неполное здоровье.
## Полностью здоровый отряд кнопка «В замок» не трогает
func squad_needs_heal(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return false
	var sq: Dictionary = raw
	var alive := 0
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u.is_dead():
			continue
		alive += 1
		if u.current_health < u.max_health - 0.5:
			return true
	return alive > 0 and alive < int(sq.get("full", alive))

func squad_to_castle(sid: int) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var c2: Vector2 = squad_centre_xz(sid)
	if c2.x == INF:
		return false
	var centre := Vector3(c2.x, 0.0, c2.y)
	var fac: int = int((squads[sid] as Dictionary)["faction"])
	var roomy: Node = _nearest_heal_castle(fac, centre, true)
	if roomy != null and (roomy as Castle).request_garrison(sid):
		return true
	var near: Node = _nearest_heal_castle(fac, centre)
	if near == null:
		return false
	_enter_heal_queue(sid)
	var raw_q: Variant = squads.get(sid)
	if raw_q == null:
		return false
	var sq: Dictionary = raw_q
	sq["heal_run"] = true
	squad_mark_to_castle(sid, true)
	squad_clear_formation(sid)
	_heal_wait_move(sid, sq, near as Castle, centre, true)
	return true

## ── ПКМ ПО ПОЛНОЙ КРЕПОСТИ (ТЗ 12.11.2026, ручка castle_click_queue) ──────
## То же, что кнопка «в замок» без мест: очередь лечения у ЭТОЙ крепости, бегом
## к кольцу, садится сам по освобождении. false — не крепость/мёртвая/не своя
func squad_queue_at_castle(sid: int, cs: Castle) -> bool:
	if sid <= 0 or not squads.has(sid) or cs == null or not is_instance_valid(cs) \
			or cs.is_dead() or not cs.is_stronghold():
		return false
	var sq: Dictionary = squads[sid]
	if int(sq["faction"]) != cs.faction:
		return false
	var c2: Vector2 = squad_centre_xz(sid)
	if c2.x == INF:
		return false
	_enter_heal_queue(sid)
	sq["heal_run"] = true
	squad_mark_to_castle(sid, true)
	squad_clear_formation(sid)
	_heal_wait_move(sid, sq, cs, Vector3(c2.x, 0.0, c2.y), true)
	return true

## Отряд идёт в замок по заявке (Castle.request_garrison) — мораль его не судит
func squad_mark_to_castle(sid: int, on: bool) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	if on:
		(raw as Dictionary)["to_castle"] = true
	else:
		(raw as Dictionary).erase("to_castle")

## Идёт ли отряд в замок прямо сейчас: заявка есть И бойцы в отходе (новый
## приказ игрока отход снимает — кнопка [F1] гаснет вместе с ним)
func squad_is_to_castle(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null or not bool((raw as Dictionary).get("to_castle", false)):
		return false
	for m in ((raw as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return (m as Unit).retreating
	return false

## ── НАТИСК ФАЛАНГИ: СИНХРОННЫЕ РЫВКИ СТРОЕМ (ТЗ 29.10.2026, п. 5) ─────────
## Жалоба: «толчок срабатывает в пустоту рядом с врагом». Причина — раздача
## по двойному ПКМ: приказ атаки уже отдан, а следом шло смыкание рядов
## (squad_close_ranks → command_move каждому), снимавшее атаку: отряд уходил
## к своим ячейкам, а сам натиск жил только множителем на удар.
## Теперь натиск — ОТРЯДНЫЙ: взвод ждёт замеса (squad_in_combat) до
## SHOVE_WAIT_SEC и в замесе раз в SHOVE_PERIOD_SEC делает рывок разом: все
## вражеские отряды, чьи бойцы стоят перед фронтом на длине копья, отлетают
## назад по оси «наш центр → их центр» (push_smooth — тот же канал разлёта,
## что у тарана), а свой строй подаётся следом на SHOVE_SELF_DIST, упираясь
## в чужие тела (solid). Фаланга врага в обороне упирается (push_resist),
## гиганты не сдвигаются. Ручка perf_config.phalanx_shove
const SHOVE_PERIOD_SEC := 1.2
const SHOVE_PULSES := 6
const SHOVE_ENEMY_DIST := 1.1
const SHOVE_SELF_DIST := 0.8
const SHOVE_CONTACT := 1.2
const SHOVE_WAIT_SEC := 22.0
const SHOVE_DEPTH := 14.0
var _shove: Dictionary = {}
## Стенды: сколько рывков сделано и сколько чужих бойцов отброшено
var shove_pulses: int = 0
var shove_pushed: int = 0

func squad_start_shove(sid: int) -> void:
	if sid <= 0 or not squads.has(sid) or not _Opt.phalanx_shove:
		return
	_shove[sid] = {"until": Unit.game_ms() + int(SHOVE_WAIT_SEC * 1000.0),
		"next": 0, "left": SHOVE_PULSES}

func squad_shove_left(sid: int) -> int:
	var st: Variant = _shove.get(sid)
	return 0 if st == null else int((st as Dictionary)["left"])

func _tick_shoves() -> void:
	var now: int = Unit.game_ms()
	for sid in _shove.keys():
		var st: Dictionary = _shove[sid]
		if not squads.has(sid) or now > int(st["until"]) or int(st["left"]) <= 0:
			_shove.erase(sid)
			continue
		if now < int(st["next"]) or not squad_in_combat(int(sid)):
			continue
		if _shove_pulse(int(sid)):
			st["left"] = int(st["left"]) - 1
			st["next"] = now + int(SHOVE_PERIOD_SEC * 1000.0)
			# Пока идут рывки, ждать замеса больше не нужно — срок от рывка
			st["until"] = maxi(int(st["until"]), now + int(SHOVE_PERIOD_SEC * 3000.0))

func _shove_pulse(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return false
	var sq: Dictionary = raw
	var fac: int = int(sq["faction"])
	var mine: Array = []
	var mc := Vector3.ZERO
	for m in (sq["members"] as Array):
		var u := m as Unit
		if u == null or not is_instance_valid(u) or u.is_dead() or u.garrisoned or u.is_panicked():
			continue
		mine.append(u)
		mc += u.global_position
	if mine.is_empty():
		return false
	mc /= float(mine.size())
	# Кто в контакте: цель бойца на длине копья
	var foe_sids: Dictionary = {}
	var fc := Vector3.ZERO
	var nf := 0
	for u in mine:
		var tg = (u as Unit).attack_target
		if tg == null or not is_instance_valid(tg) or not (tg is Unit):
			continue
		var t := tg as Unit
		if t.is_dead() or t.faction == fac or t.squad_id <= 0:
			continue
		if (u as Unit).global_position.distance_to(t.global_position) > (u as Unit).reach() + SHOVE_CONTACT:
			continue
		foe_sids[t.squad_id] = true
		fc += t.global_position
		nf += 1
	if nf == 0:
		return false
	fc /= float(nf)
	var course := Vector3(fc.x - mc.x, 0.0, fc.z - mc.z)
	if course.length_squared() < 1e-4:
		return false
	course = course.normalized()
	# Чужие отряды — назад целиком (кто перед нашим фронтом, в глубину SHOVE_DEPTH)
	for fsid in foe_sids:
		if not squads.has(fsid):
			continue
		for m2 in (squads[fsid]["members"] as Array):
			var e := m2 as Unit
			if e == null or not is_instance_valid(e) or e.is_dead() or e.garrisoned or e.giant_class():
				continue
			var rel: Vector3 = e.global_position - mc
			var ahead: float = rel.x * course.x + rel.z * course.z
			if ahead < 0.0 or ahead > SHOVE_DEPTH + 8.0:
				continue
			var k: float = _UCfg.stance_stat(e.stance, "push_resist", 1.0)
			e.push_smooth(course, SHOVE_ENEMY_DIST * k)
			shove_pushed += 1
	# Свой строй — следом, упираясь в чужие тела
	for u2 in mine:
		(u2 as Unit).push_smooth(course, SHOVE_SELF_DIST, true)
	shove_pulses += 1
	tm_event("phalanx_shove", {"sid": sid, "foes": foe_sids.size()})
	return true

## ── НИ ОДИН СВОЙ ОТРЯД НЕ ВИСИТ БЕЗ УПРАВЛЕНИЯ (письмо 17.11.2026) ────────
## Жалоба по скриншотам: отряды с синими флагами стоят у брода, у кромки
## карты и у руин — не выделяются, в замок не идут, их бьют. Признак
## "no_control" ставит конец паники (_end_panic) и снимали его ТОЛЬКО выход из
## лазарета, отсутствие крепостей и ожидание у ПОЛНОГО замка. Дыра: замок
## заявку ПРИНЯЛ (очередь лечения снята), а поход сорвался — сторож ворот
## отменил его (перехватили по дороге, отход погас, пала крепость): ни
## очереди, ни заявки, а признак остался навсегда. Теперь такт морали
## возвращает управление, если: отряд бьют или он в бою; у него нет ни очереди
## лечения, ни живой заявки в замок; он идёт дольше NO_CONTROL_MAX_SEC.
## Вставшим в отходе отход снимается — они снова отвечают на удар
const NO_CONTROL_MAX_SEC := 90.0
var no_control_back: int = 0          # стендам и телеметрии

func _no_control_check(sid: int, sq: Dictionary, now: int) -> void:
	if not sq.has("nc_ms"):
		sq["nc_ms"] = now
	var alive := 0
	var inside := 0
	var walking := 0
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		alive += 1
		if u.garrisoned:
			inside += 1
		elif u.retreating and u.state == Unit.State.MOVING:
			walking += 1
	if alive == 0 or inside == alive:
		return                           # в лазарете — выпустит squad_note_healed
	var why := ""
	if squad_hit_recently(sid) or squad_in_combat(sid):
		why = "fight"
	elif not bool(sq.get("heal_queue", false)) 			and not (bool(sq.get("to_castle", false)) and (walking > 0 or inside > 0)):
		why = "orphan"
	elif now - int(sq["nc_ms"]) >= int(NO_CONTROL_MAX_SEC * 1000.0):
		why = "timeout"
	if why == "":
		return
	sq.erase("no_control")
	sq.erase("nc_ms")
	no_control_back += 1
	tm_event("no_control_back", {"sid": sid, "why": why})
	if why == "orphan":
		sq.erase("to_castle")
		for m2 in (sq["members"] as Array):
			if m2 == null or not is_instance_valid(m2):
				continue
			var u2 := m2 as Unit
			if u2 != null and not u2.is_dead() and not u2.garrisoned and u2.retreating 					and u2.state != Unit.State.MOVING:
				u2.end_retreat(true)

## ── ОТДЫХ ЛЕЧИТ (письмо 17.11.2026) ─────────────────────────────────────
## Пассивного восстановления здоровья в игре НЕ БЫЛО (вне боя возвращалась
## только мораль; лечили монах, лазарет и «Кровь за кровь»). Отряд, которого
## не били REST_REGEN_DELAY_SEC и который не в бою, раз в REST_REGEN_TICK_SEC
## возвращает каждому раненому REST_REGEN_FRAC запаса. Идёт из такта морали
## (отряд — раз в 0.25 с, одно сравнение срока), своего обхода нет
var rest_regen_ticks: int = 0

func _rest_regen(sid: int, sq: Dictionary, now: int) -> void:
	sq["rest_next_ms"] = now + int(_UCfg.REST_REGEN_TICK_SEC * 1000.0)
	# Врагов и диких лечит свой обход (wild_regen) — дважды не лечим
	if _Opt.wild_regen and wild_regen_side(int(sq["faction"])):
		return
	if now - int(sq.get("last_hit_ms", -1000000)) < int(_UCfg.REST_REGEN_DELAY_SEC * 1000.0) 			or squad_in_combat(sid):
		return
	var frac: float = _UCfg.REST_REGEN_FRAC
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.garrisoned or u.current_health >= u.max_health or u.is_dead():
			continue
		u.current_health = minf(u.max_health, u.current_health + u.max_health * frac)
		u._soa_push_stats()
		rest_regen_ticks += 1

## ── РАНЕНЫЕ ВРАГИ И ДИКИЕ ВОССТАНАВЛИВАЮТСЯ ВНЕ БОЯ (ТЗ 17.12.2026) ────────
## Ручка wild_regen: тролли, гноллы, туши, орда, красный — все, кто не игрок и
## не его союзник. Раненый, которого не били и который сам не бил
## wild_regen_calm_sec, возвращает wild_regen_frac запаса в секунду.
## Обход — курсором по плоскому списку живых, весь список за WILD_REGEN_PASS_SEC
## (десятки бойцов на физкадр, три чтения поля у здорового). Своего поля
## «когда ранили» у бойца нет: удар ловится по упавшему между проходами
## здоровью и по отметке отряда last_hit_ms; память — только о раненых.
## Запись здоровья — штатная для лечения из чужого такта: поле + Unit.push_hp
const WILD_REGEN_PASS_SEC := 2.0
var wild_regen_ticks: int = 0          # стендам
var _wr_cur: int = 0
var _wr_pass_start: int = 0
var _wr_pass_ms: int = 2000
var _wr_old_hp: Dictionary = {}
var _wr_old_since: Dictionary = {}
var _wr_old2_hp: Dictionary = {}
var _wr_old2_since: Dictionary = {}
var _wr_new_hp: Dictionary = {}
var _wr_new_since: Dictionary = {}

## Сторона под wild_regen: не игрок и не его союзник
func wild_regen_side(f: int) -> bool:
	if f == Constants.FACTION_PLAYER:
		return false
	return not (Constants.alliances_on and Constants.allied(Constants.FACTION_PLAYER, f))

func _wild_regen_tick(delta: float) -> void:
	if net_puppet:
		return
	var n: int = _live_units.size()
	if n == 0:
		return
	var now: int = Unit.game_ms()
	var cnt: int = maxi(int(ceil(float(n) * delta / WILD_REGEN_PASS_SEC)), 1)
	var calm_ms: int = int(_Opt.wild_regen_calm_sec * 1000.0)
	var gain: float = _Opt.wild_regen_frac * float(_wr_pass_ms) * 0.001
	while cnt > 0:
		cnt -= 1
		if _wr_cur >= n:
			# Проход закончен: память — только о тех, кого видели ранеными в нём
			_wr_cur = 0
			# Позапрошлый проход — страховка: список живых ужимается перестановкой
			# (гибель в бою), и раненого могло «перепрыгнуть» курсором один раз
			_wr_old2_hp = _wr_old_hp
			_wr_old2_since = _wr_old_since
			_wr_old_hp = _wr_new_hp
			_wr_old_since = _wr_new_since
			_wr_new_hp = {}
			_wr_new_since = {}
			_wr_pass_ms = clampi(now - _wr_pass_start, 250, 5000) if _wr_pass_start > 0 else 2000
			_wr_pass_start = now
			return
		var raw = _live_units[_wr_cur]
		_wr_cur += 1
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.faction == Constants.FACTION_PLAYER or u.current_health >= u.max_health \
				or u.state == Unit.State.DEAD or u.garrisoned:
			continue
		if Constants.alliances_on and Constants.allied(Constants.FACTION_PLAYER, u.faction):
			continue
		var id: int = u.get_instance_id()
		var hp: float = u.current_health
		var since: int = now
		var ph: Variant = _wr_old_hp.get(id)
		var ps: Variant = _wr_old_since.get(id)
		if ph == null:
			ph = _wr_old2_hp.get(id)
			ps = _wr_old2_since.get(id)
		if ph != null and ps != null and hp >= float(ph) - 0.01 and u.state != Unit.State.ATTACKING:
			since = int(ps)
			if u.squad_id > 0:
				var sqv: Variant = squads.get(u.squad_id)
				if sqv != null:
					var lh: Variant = (sqv as Dictionary).get("last_hit_ms")
					if lh != null and int(lh) > since:
						since = int(lh)
			if now - since >= calm_ms:
				hp = minf(u.max_health, hp + u.max_health * gain)
				u.current_health = hp
				u.push_hp()
				wild_regen_ticks += 1
		_wr_new_hp[id] = hp
		_wr_new_since[id] = since

## Отряд после паники вне управления игрока (см. _end_panic)
func squad_no_control(sid: int) -> bool:
	if sid <= 0:
		return false
	var raw: Variant = squads.get(sid)
	return raw != null and bool((raw as Dictionary).get("no_control", false))

func _drop_from_control(sid: int) -> void:
	var sm = main.get("selection_manager") if main != null else null
	for m in (squads[sid]["members"] as Array):
		var u := m as Unit
		if u == null or not is_instance_valid(u):
			continue
		if sm != null and is_instance_valid(sm):
			if sm.has_method("forget_unit"):
				sm.forget_unit(u)
			if sm.has_method("forget_in_groups"):
				sm.forget_in_groups(u)
		u.set_selected(false)

func squad_in_heal_queue(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	return raw != null and bool((raw as Dictionary).get("heal_queue", false))

func squad_cancel_heal_queue(sid: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw != null:
		(raw as Dictionary).erase("heal_queue")
		(raw as Dictionary).erase("heal_run")
		(raw as Dictionary).erase("heal_since_ms")
		(raw as Dictionary).erase("heal_wait_cs")

## ── ОЧЕРЕДЬ У КРЕПОСТИ 2 + 8 (ТЗ 23.11.2026, ручка castle_slots_2_8) ───────
## Стоит ли отряд в очереди лечения у ЭТОЙ крепости (Castle._heal_wait_prune)
func squad_heal_waits_at(sid: int, cs: Castle) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null or cs == null:
		return false
	var sq: Dictionary = raw
	if not bool(sq.get("heal_queue", false)):
		return false
	var cid: Variant = sq.get("heal_wait_cs")
	return cid != null and int(cid) == cs.get_instance_id()

## Ждёт ли отряд места в лазарете у стены (белый «!», StateMarkers.KIND_QUEUE)
func squad_heal_waiting(sid: int) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return false
	var sq: Dictionary = raw
	return bool(sq.get("heal_queue", false)) and sq.get("heal_wait_cs") != null

var heal_queue_admits: int = 0
## Крепость пускает голову очереди на освободившееся место (Castle._heal_wait_tick)
func heal_queue_admit(sid: int, cs: Castle) -> bool:
	var raw: Variant = squads.get(sid)
	if raw == null or cs == null or not is_instance_valid(cs):
		return false
	var sq: Dictionary = raw
	if not bool(sq.get("heal_queue", false)):
		return false
	probes.ctx = "heal_queue_admit"
	var ok: bool = cs.request_garrison(sid, true)
	probes.ctx = ""
	if ok:
		sq.erase("heal_queue")
		sq.erase("heal_run")
		sq.erase("heal_since_ms")
		sq.erase("heal_wait_cs")
		heal_queue_garrisoned += 1
		heal_queue_admits += 1
	return ok

## Вылеченный и выпущенный из замка отряд — свежий: паника ему снова положена
func squad_note_healed(sid: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw != null:
		var sq: Dictionary = raw
		sq["panic_runs"] = 0
		sq.erase("heal_queue")
		sq.erase("no_control")
		sq.erase("heal_wait_cs")
		sq.erase("heal_veto")

var heal_queue_entries: int = 0      # стендам и телеметрии
var heal_queue_garrisoned: int = 0
var heal_queue_waits: int = 0
## Отрядов, которым очередь в полный замок вернула управление (heal_queue_control)
var heal_queue_control_back: int = 0
## Сколько ждать у полного замка без управления, с
const HEAL_QUEUE_CONTROL_SEC := 12.0
## Переспросов очереди, пропущенных из-за боя у отряда (heal_wait_fight)
var heal_wait_fights: int = 0

## room — только крепости, где есть место ещё одному отряду
func _nearest_heal_castle(fac: int, from: Vector3, room: bool = false) -> Node:
	var best: Node = null
	var bd: float = INF
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if b == null or not is_instance_valid(b) or not (b is Castle):
			continue
		var c := b as Castle
		if c.is_dead() or not c.is_stronghold():
			continue
		if room and not c.garrison_has_room():
			continue
		var d: float = Vector2(c.global_position.x - from.x, c.global_position.z - from.z).length()
		if d < bd:
			bd = d
			best = c
	return best

func _tick_heal_queue(sid: int, sq: Dictionary, now: int) -> void:
	if now < int(sq.get("heal_next_ms", 0)):
		return
	# Отряд, посланный игроком (heal_run), переспрашивает чаще: он стоит у
	# ворот и ждёт места, а не отдыхает после паники
	var retry: float = HEAL_RUN_RETRY_SEC if bool(sq.get("heal_run", false)) else _UCfg.PANIC_HEAL_RETRY_SEC
	sq["heal_next_ms"] = now + int(retry * 1000.0)
	var c2: Vector2 = squad_centre_xz(sid)
	if c2.x == INF:
		sq.erase("heal_queue")
		return
	var centre := Vector3(c2.x, 0.0, c2.y)
	var castle: Node = _nearest_heal_castle(int(sq["faction"]), centre, true)
	if castle == null:
		castle = _nearest_heal_castle(int(sq["faction"]), centre)
	if castle == null:
		sq.erase("heal_queue")
		sq.erase("heal_run")
		sq.erase("no_control")     # лечиться негде — управление возвращается
		return
	var cs := castle as Castle
	probes.ctx = "heal_queue"     # метка источника зонду (в .exe стек пуст)
	var hq_in: bool = cs.request_garrison(sid)
	probes.ctx = ""
	if hq_in:
		# Дальше — штатный лазарет; выход из него сбросит счёт паник
		sq.erase("heal_queue")
		sq.erase("heal_run")
		sq.erase("heal_since_ms")
		sq.erase("heal_wait_cs")
		heal_queue_garrisoned += 1
		return
	# ── ЗАМОК ПОЛОН — УПРАВЛЕНИЕ ВОЗВРАЩАЕТСЯ (письмо 12.11.2026, 14:40/14:55) ──
	# «Неуправляем после паники» (ТЗ 29.10, п. 3) держался до входа в лазарет,
	# а при полном замке (8 отрядов) — бесконечно: к 46-й минуте 11-12 отрядов
	# стояли у ворот посреди штурма, не выделялись и не слушали кликов. Бьют
	# отряд или ждёт он дольше HEAL_QUEUE_CONTROL_SEC — снова выделяется
	# (в очереди остаётся: место освободится — сядет сам; приказ игрока очередь снимает)
	if bool(sq.get("no_control", false)):
		var since: int = int(sq.get("heal_since_ms", now))
		if squad_hit_recently(sid) or now - since >= int(HEAL_QUEUE_CONTROL_SEC * 1000.0):
			sq.erase("no_control")
			heal_queue_control_back += 1
	# ── У ВОРОТ ИДЁТ БОЙ — ОЧЕРЕДЬ ЖДЁТ (письмо 12.11.2026, 14:40) ──────────
	# Партия 12.11: к 46-й минуте 11-12 отрядов после паники стояли у полного
	# замка, а штурм красных шёл у ворот. Переспрос места раз в 10 с переводил
	# их к точке ожидания: дерущийся бросал цель и шёл сквозь чужие тела
	# (марш игрока на удар в спину не отвечает) — «стоят и не дерутся, пока их
	# режут». Отряд, который бьют или который в бою, очередь не двигает;
	# посланный игроком «в замок» (heal_run) — по-прежнему уходит
	if _Opt.heal_wait_fight and not bool(sq.get("heal_run", false)) 			and (squad_hit_recently(sid) or squad_in_combat(sid)):
		heal_wait_fights += 1
		return
	probes.ctx = "heal_queue"
	_heal_wait_move(sid, sq, cs, centre, bool(sq.get("heal_run", false)))
	probes.ctx = ""

const HEAL_RUN_RETRY_SEC := 2.0
## Идущему/стоящему ближе этого от своей точки ожидания у замка приказ не переиздаётся, м
const HEAL_WAIT_REISSUE_M := 3.0
## Командир [A]: новая цель обязана выигрывать у текущей (та же оценка «дистанция + толпа») хотя бы на столько, м
const SQUAD_ATK_SWITCH_GAIN := 1.5
## Сборка паники (_panic_regroup) — не чаще раза в столько мс на отряд
const PANIC_REGROUP_MS := 1000

## Встать у кольца замка и ждать места. run — отряд послан игроком: идёт
## бегом в режиме отхода; дошёл — отход снимается, у ворот он снова
## защищается сам (стоять без ответа под ударами незачем)
func _heal_wait_move(sid: int, sq: Dictionary, cs: Castle, centre: Vector3, run: bool) -> void:
	# Места нет: встать у кольца замка и ждать. Точка — со своей стороны,
	# в PANIC_HEAL_WAIT_R от кольца; уже стоим рядом — ни приказа, ни маршрута
	var cp: Vector3 = cs.global_position
	var dirv := Vector3(centre.x - cp.x, 0.0, centre.z - cp.z)
	if dirv.length_squared() < 1e-4:
		dirv = Vector3.BACK
	dirv = dirv.normalized()
	var wait: Vector3 = cp + dirv * (cs.ring_radius() + _UCfg.PANIC_HEAL_WAIT_R)
	# ── КРЕПОСТЬ 2 + 8: СВОЁ МЕСТО В ОЧЕРЕДИ (ТЗ 23.11.2026, castle_slots_2_8) ──
	# Не толпа у ворот со стороны прихода, а место ожидания, выданное крепостью
	# при постановке (дуга в стороне от ворот, не переезжает); голову очереди
	# крепость впускает сама (Castle._heal_wait_tick)
	if cs.split_slots():
		cs.heal_wait_join(sid, centre)
		sq["heal_wait_cs"] = cs.get_instance_id()
		var ws: Vector3 = cs.heal_wait_spot(sid)
		if ws.is_finite():
			wait = ws
			dirv = Vector3(wait.x - cp.x, 0.0, wait.z - cp.z)
			dirv = dirv.normalized() if dirv.length_squared() > 1e-4 else Vector3.BACK
		# Место выдано крепостью и может лежать в стороне: отряд, сцепившийся
		# по пути, к нему не дёргается, пока бой не кончится (qa_heal_wait C2)
		if _Opt.heal_wait_fight and not run:
			if squad_in_combat(sid):
				return
			for mf in (sq["members"] as Array):
				if mf != null and is_instance_valid(mf) and not (mf as Unit).is_dead() \
						and (mf as Unit).state == Unit.State.ATTACKING:
					return
	if Vector2(centre.x - wait.x, centre.z - wait.z).length() <= _UCfg.PANIC_HEAL_WAIT_R * 2.0:
		if run and sq.has("heal_run"):
			sq.erase("heal_run")
			for m0 in (sq["members"] as Array):
				if m0 != null and is_instance_valid(m0) and not (m0 as Unit).is_dead():
					(m0 as Unit).end_retreat(true)
		return
	heal_queue_waits += 1
	wait = land_target(wait)
	var form_off: Dictionary = _heal_wait_grid(sq, centre, dirv) if _Opt.heal_wait_form else {}
	for m in (sq["members"] as Array):
		var u := m as Unit
		if u == null or not is_instance_valid(u) or u.is_dead() or u.garrisoned:
			continue
		# Дерущегося с живой целью очередь не трогает (см. _tick_heal_queue):
		# встанет — догонит свой отряд следующим переспросом
		if _Opt.heal_wait_fight and not run and u.state == Unit.State.ATTACKING:
			var tg0: Variant = u.attack_target
			if tg0 != null and is_instance_valid(tg0) and not (tg0 as Node).call("is_dead"):
				continue
		var rel: Vector3 = u.global_position - centre
		rel.y = 0.0
		if rel.length() > 4.0:
			rel = rel.normalized() * 4.0
		var fo: Variant = form_off.get(u.get_instance_id())
		if fo != null:
			rel = fo
		# ── ТОТ ЖЕ ПРИКАЗ ИДУЩЕМУ НЕ ПЕРЕИЗДАЁТСЯ (живая партия 10.11.2026,
		# ручка reissue_guard). Переспрос места раз в 2 с (heal_run) раздавал
		# отход и маршрут всем 19 отрядам у полного замка — 9 тыс. приказов в
		# минуту. Кто уже идёт к своей точке ожидания (или стоит у неё) —
		# пропускается; приказ нужен вставшему не на месте и тому, чья точка уехала
		if _Opt.reissue_guard:
			var wp: Vector3 = wait + rel
			var ref_p: Vector3 = u._march_target if (u.state == Unit.State.MOVING and u._march_pending) \
				else u.global_position
			if Vector2(ref_p.x - wp.x, ref_p.z - wp.z).length() <= HEAL_WAIT_REISSUE_M \
					and (u.state == Unit.State.MOVING or u.state == Unit.State.IDLE) \
					and (not run or u.retreating):
				continue
		if run:
			if not u.retreating:
				u.drop_abilities()
				u.begin_retreat()
			u.command_move(land_target(wait + rel), false, Vector3.ZERO, true, false, true)
		else:
			u.command_move(land_target(wait + rel), false, Vector3.ZERO)

## ── ОЧЕРЕДЬ У ЗАМКА — СТРОЕМ (ТЗ 14.11.2026, п. 5) ─────────────────────────
## Место ожидания бралось от текущего смещения бойца от центра с зажимом в 4 м:
## растянутый отходом отряд вставал кольцом и комом у кромки замка — «толпа
## без строя у своей базы» на скриншотах владельца. Теперь — прямоугольник
## лицом от замка: ряды по удалению от замка, внутри ряда по боковому
## смещению (никто не переходит через соседа), шаг — строевой рода.
## Ответ — id бойца → смещение от точки ожидания
func _heal_wait_grid(sq: Dictionary, centre: Vector3, dirv: Vector3) -> Dictionary:
	var live: Array = []
	for m in (sq["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
			live.append(m)
	var n: int = live.size()
	var out: Dictionary = {}
	if n < 2:
		return out
	var side := Vector3(-dirv.z, 0.0, dirv.x)
	var sp: float = HEAL_WAIT_SPACING * (live[0] as Unit).formation_spacing_mult()
	var cols: int = _SqFormation.brick_cols(n, clampi(int(ceil(sqrt(float(n) * 2.0))), 2, 12))
	var rows: int = int(ceil(float(n) / float(cols)))
	# Ряды — по удалению от замка (ближний к замку — в ближний ряд)
	live.sort_custom(func(a, b): return (a as Unit).global_position.dot(dirv) < (b as Unit).global_position.dot(dirv))
	for r in range(rows):
		var row: Array = live.slice(r * cols, mini((r + 1) * cols, n))
		row.sort_custom(func(a, b): return (a as Unit).global_position.dot(side) < (b as Unit).global_position.dot(side))
		for c in range(row.size()):
			var ox: float = (float(c) - float(row.size() - 1) * 0.5) * sp
			var oz: float = (float(r) - float(rows - 1) * 0.5) * sp
			out[(row[c] as Unit).get_instance_id()] = side * ox + dirv * oz
	return out

## Строевой шаг очереди у замка (пехота; конница шире по роду), м
const HEAL_WAIT_SPACING := 0.75

## Раздача приказов бегства порциями (см. _panic_queue); стенд, которому
## нужно всё сразу, зовёт с force_all
func _drain_panic_queue(force_all: bool = false) -> void:
	if _panic_queue.is_empty():
		return
	var left: int = _panic_queue.size() if force_all else PANIC_ISSUE_PER_FRAME
	while left > 0 and not _panic_queue.is_empty():
		left -= 1
		var pr: Array = _panic_queue.pop_back()
		var raw = pr[0]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or not u._panicked:
			continue                     # паника снята раньше, чем дошла очередь
		u.panic_flee(pr[1])

## ── СРЫВ ───────────────────────────────────────────────────────────────────
## Отряд бросает бой и разбегается ВО ВСЕ СТОРОНЫ. Врассыпную, а не строем: у
## паники нет строя по определению, и разлёт по спирали золотого угла — тот же
## приём, которым в проекте уже расставлена толпа орды (goblin_config.horde_offset)
## Стендам: сколько маршей [A] снято срывом в панику и сколько отрядов ИИ
## ушло по её концу бегом к крепости (ручка panic_drop_am)
var panic_am_dropped: int = 0
var panic_rear_runs: int = 0

func _start_panic(sid: int) -> void:
	# ── «НЕПРЕКЛОННЫЕ» НЕ ПАНИКУЮТ ВОВСЕ ───────────────────────────────────
	# Легендарный перк, и проверка стоит ЗДЕСЬ, в единственной точке срыва:
	# разбросай её по условиям порога — и второй порог (относительный) её
	# однажды обойдёт
	if squad_has_perk(sid, "legend_steadfast"):
		return
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	sq["panic_until"] = Unit.game_ms() + int(_UCfg.PANIC_STUN_SEC * 1000.0)
	sq["panic_runs"] = int(sq.get("panic_runs", 0)) + 1
	sq.erase("prepanic_until_ms")
	var c: Vector2 = squad_centre_xz(sid)
	var base := Vector3(c.x, 0.0, c.y) if c != Vector2.INF else Vector3.ZERO
	var men: Array = squad_members(sid)
	# Разметка строя после паники не значит ничего: отряд её бросил
	squad_clear_formation(sid)
	# ── МАРШ [A] СНИМАЕТСЯ СРЫВОМ (ТЗ 24.11.2026, п. 1, ручка panic_drop_am) ──
	# Командир [A] паникующих не трогал, а по концу ступора его тик
	# возобновлял марш к точке приказа — бежавший отряд (жёлтый ИИ, гоблины,
	# туши) разворачивался обратно на врага. Сорвался — приказ исчерпан
	if _Opt.panic_drop_am and main != null and is_instance_valid(main) and main.selection_manager != null:
		var sc_p = main.selection_manager.squad_commander()
		if sc_p != null and bool(sc_p.is_attack_moving(sid)):
			sc_p.cancel_squad(sid)
			panic_am_dropped += 1
	# ── БЕГУТ ВРАССЫПНУЮ ВО ВСЕ СТОРОНЫ, А НЕ «ПРОЧЬ ОТ ВРАГА» ──────────
	# РАЗВОРОТ ТРЕБОВАНИЯ (заказ владельца по скриншоту): было «весь отряд
	# уходит по вектору от противника с небольшим разбросом», стало
	# «случайный вектор во все стороны». На экране прежнее решение
	# читалось не как паника, а как ОРГАНИЗОВАННЫЙ ОТХОД: шестьдесят
	# человек ехали одной толпой в одну сторону — ровно то, что владелец
	# описал словами «а не только вверх».
	#
	# ПОЧЕМУ НЕ `randf()`. Два прогона одного боя обязаны давать одно
	# поле, иначе стенд не проверить (то же правило, что у угла
	# втыкания стрелы и у фазы анимации). Золотой угол по номеру
	# бойца даёт равномерный веер без двух одинаковых направлений, а
	# начало веера сбито номером узла — два отряда не разлетятся одинаково
	var spin: float = 0.0
	if not men.is_empty() and is_instance_valid(men[0]):
		spin = float(int((men[0] as Node).get_instance_id()) % 360) * (TAU / 360.0)
	# ── КУДА БЕЖИТ ОТРЯД КАК ЦЕЛОЕ ─────────────────────────────────────────
	# ПОПРАВКА ВЛАДЕЛЬЦА, и это ВОЗВРАТ прежнего требования: «паникующие бойцы
	# должны двигаться в одном направлении (от источника угрозы), но с
	# сохранением связности отряда». Разбег «во все стороны» отменяется не
	# целиком — он остаётся РАЗБРОСОМ вокруг общей точки, а не самим бегством.
	# Разница на экране решающая: раньше диск разлёта равнялся дальности
	# бегства, и отряд рвало пополам; теперь отряд уезжает кучей, а внутри
	# кучи у каждого своё направление и своя дистанция.
	var away: Vector3 = _panic_away(sid, base) if _Opt.panic_away_enemy 		else -squad_enemy_dir(sid)
	away.y = 0.0
	if away.length_squared() < 1e-6:
		# Противник неизвестен (сорвались от потерь, а не от того, с кем
		# дерёмся): бежим от середины карты, то есть к своему краю
		away = base - Vector3.ZERO
		away.y = 0.0
	if away.length_squared() < 1e-6:
		away = Vector3.BACK
	away = away.normalized()
	# ── ОТ КРАЯ КАРТЫ ОТВОРАЧИВАЕМ (заказ 13.09.2026) ──────────────────────
	away = _panic_slide_from_edge(base, away)
	var herd: Vector3 = _panic_inside(base + away * _UCfg.PANIC_FLEE_DIST)
	# Ось конуса и его половина в радианах
	var ax: float = atan2(away.z, away.x)
	var half: float = deg_to_rad(_UCfg.PANIC_CONE_DEG)
	for i in range(men.size()):
		var u := men[i] as Unit
		if u == null or not is_instance_valid(u) or u.is_dead():
			continue
		# ── ПОЛКОВОДЕЦ НЕ ПАНИКУЕТ (ТЗ 29.10.2026, разбор партии) ──────────
		# Свиту выбивали до 3-9 из 31, отряд срывался в панику вместе с
		# боссом при почти полном здоровье: паникующий не слушает ни отхода
		# мозга (withdraw_to), ни атаки — бежал в толпу и гиб под снайперами.
		# Своё самосохранение у босса — отход PigBossCommander
		if u.is_pig_boss():
			continue
		# Направление внутри ±PANIC_CONE_DEG от вектора бегства. Жребий
		# детерминированный (золотой угол по номеру бойца, сбитый номером
		# узла): два прогона одного боя обязаны давать одно поле
		var t: float = fmod(spin + float(i) * 2.39996, TAU) / TAU   # 0..1
		var ang: float = ax + (t * 2.0 - 1.0) * half
		# Разброс ВНУТРИ круга связности, а не на всю дальность бегства
		var r: float = _UCfg.PANIC_SPREAD * sqrt(
			float((i * 7 + 3) % maxi(men.size(), 1) + 1) / float(maxi(men.size(), 1)))
		var spot := herd + Vector3(cos(ang), 0.0, sin(ang)) * r
		# Состояние — сразу (приказов не слушает, защита срезана), сам приказ
		# бежать — из очереди по кадрам. panic_flee снимает и ставит признак
		# заново сам
		u.set_panicked(true)
		_panic_queue.append([u, land_target(_panic_inside(spot))])
	_show_panic_flag(sid, true)

## ── ВЕКТОР БЕГСТВА — ПРОЧЬ ОТ ВРАГА (ТЗ 29.10.2026) ─────────────────────────
## Прежний источник — кэш курса `_squad_face`, а его пишут только копейщики в
## стойке «Защита» (squad_enemy_point из _update_live_rank). У орды кэш пуст,
## и срабатывал запасной «от центра карты»: волна у базы игрока стоит между
## центром и базой, «от центра» — это ВПЕРЁД, сквозь строй игрока, у всех
## отрядов одинаково. Теперь угроза ищется сканом сетки вокруг отряда: сумма
## векторов «враг → центр отряда» с весом ближних. Врагов нет или они со всех
## сторон поровну — к своей крепости (у орды — хижине: GoblinHut — Castle).
## Один скан на срыв отряда, покадрового пути здесь нет
func _panic_away(sid: int, base: Vector3) -> Vector3:
	var fac: int = int(squads[sid].get("faction", -1))
	var v := Vector3.ZERO
	if unit_grid != null:
		var rows: PackedInt32Array = unit_grid.query_radius_rows(base, _UCfg.PANIC_THREAT_R)
		var cap: int = _row_units.size()
		var wsum := 0.0
		for row in rows:
			if row >= cap:
				continue
			var raw = _row_units[row]
			if raw == null or not is_instance_valid(raw):
				continue
			var u := raw as Unit
			if u == null or u.is_dead() or u.faction == fac or u.garrisoned:
				continue
			var p: Vector3 = u.position if u._local_xform else u.global_position
			var d := Vector3(base.x - p.x, 0.0, base.z - p.z)
			var l: float = d.length()
			if l < 1e-3:
				continue
			var w: float = 1.0 / (1.0 + l)
			v += d / l * w
			wsum += w
		# Враги со всех сторон поровну — сумма гаснет: направления нет
		if wsum > 0.0 and v.length() > 0.25 * wsum:
			v = v.normalized()
			var home: Vector3 = _panic_home_dir(fac, base)
			# Дом в полусфере «прочь» — тянем к нему: бегут к своим, а не
			# просто куда глаза глядят
			if home != Vector3.ZERO and home.dot(v) > 0.0:
				v = (v * 2.0 + home).normalized()
			return v
	v = -squad_enemy_dir(sid)
	v.y = 0.0
	if v.length_squared() > 1e-6:
		return v.normalized()
	return _panic_home_dir(fac, base)

## Курс к ближайшей своей крепости (у орды — хижине); ZERO — дома нет или рядом
func _panic_home_dir(fac: int, base: Vector3) -> Vector3:
	var c: Node = _nearest_heal_castle(fac, base)
	if c == null:
		return Vector3.ZERO
	var d := Vector3((c as Node3D).global_position.x - base.x, 0.0, (c as Node3D).global_position.z - base.z)
	return d.normalized() if d.length_squared() > 4.0 else Vector3.ZERO

## ── ЦЕНТР ОТРЯДНОГО ПРИКАЗА ДЕРЖИТСЯ ОТ КРОМКИ НА ПОЛУРАЗМЕР СТРОЯ (ТЗ 25.09.2026) ──
## Та же ловушка, что у паники (ниже), но для ЛЮБОГО отрядного приказа:
## land_target зажимает точку каждого бойца по отдельности, и разметка, чей
## центр лёг у кромки, ложится всеми шеренгами на ОДНУ линию z = map_lim —
## «нитка» из 4-8 отрядов копейщиков ИИ у нижнего края (скриншоты 25.09.2026:
## подкрепление HomeGuard ставилось «за замком» в угол карты). Здесь запас
## берётся по полуширине и полуглубине строя плюс SQUAD_EDGE_PAD — тогда ни
## один слот не доходит до края, и разметка остаётся прямоугольником.
## Границы сняты (стенды) — точка возвращается как есть
const SQUAD_EDGE_PAD := 8.0

func squad_inside(p: Vector3, half_w: float, half_d: float = -1.0) -> Vector3:
	if not world_bounds_enabled or map_lim_x >= 1e8:
		return p
	var m: float = maxf(half_w, half_d) + SQUAD_EDGE_PAD
	var lx: float = maxf(map_lim_x - m, 1.0)
	var lz: float = maxf(map_lim_z - m, 1.0)
	var q := Vector3(clampf(p.x, -lx, lx), p.y, clampf(p.z, -lz, lz))
	# Центр отрядного приказа в полосе лесной стены/на скале — выносится ДО
	# раздачи мест: иначе land_target разнёс бы бойцов по обе стороны стены
	# (аудит партии 22.10.2026, nav_pocket)
	# Предикат — общий (is_passable): скала, вода, фундамент, просвет
	var f: Vector2 = nearest_passable(q.x, q.z, lx, lz, NP_WHO_SQUAD)
	if f.is_finite():
		q = Vector3(clampf(f.x, -lx, lx), q.y, clampf(f.y, -lz, lz))
	return q

## ── СТРОЙ ЦЕЛИКОМ НА СВОЁМ БЕРЕГУ (партия .exe 27.11.2026, order_bank_fit) ──
## Приказ игрока в точку у кромки воды (или в саму реку): центр выносился на
## сушу, а места бойцов расходились от него на полширины строя — часть ложилась
## в воду, и land_target выносил КАЖДОЕ отдельно: кому на свой берег (в ту же
## полоску у кромки — «нитка», задние не могут дойти, вызволения), кому на
## ЧУЖОЙ — через брод (зонд qa_ford_jam: 15 копейщиков из 60 ушли на тот
## берег, отряд порван рекой). Здесь прямоугольник строя (half_w поперёк курса,
## half_d вдоль) проверяется девятью пробами; задел воду или чужой берег —
## центр отходит от русла (в полосе брода — к середине брода), пока не ляжет
## весь. Не нашлось за BANK_FIT_MAX — лучший из просмотренных
const BANK_FIT_MAX := 28.0
var bank_fit_shifts: int = 0      # стендам

## Проба «в воде»: непроходимо И в полосе русла И не лес. Лес тоже
## непроходим (forest_nav_solid), и без этой оговорки строй, которому велено
## встать за лесным массивом, «отходил от русла» вглубь леса
## (qa_forest_wall_navigation C3: 25-44 из 177 не на посту)
## Точка в полосе русла (вода, брод, откосы)? Вне поля карты русла нет
func in_riverbed(x: float, z: float) -> bool:
	if main == null or not is_instance_valid(main) or not main.has_method("river_in_field"):
		return false
	if not main.river_live() or not main.river_in_field(z):
		return false
	return absf(x - float(main.river_x(z))) < float(main.RIVER_HALF_W) + float(main.RIVER_BANK)

func _bank_wet(x: float, z: float) -> bool:
	if is_passable(x, z):
		return false
	if absf(x - float(main.river_x(z))) > float(main.RIVER_HALF_W) + float(main.RIVER_BANK) + 1.5:
		return false
	return not (army != null and army.forest_at(x, z))

func _bank_fit_bad(c: Vector3, course: Vector3, across: Vector3, half_w: float, half_d: float, side: float) -> int:
	var bad: int = 0
	for ia in [-1.0, 0.0, 1.0]:
		for ib in [-1.0, 0.0, 1.0]:
			var q: Vector3 = c + across * (float(ia) * half_w) + course * (float(ib) * half_d)
			if _bank_wet(q.x, q.z):
				bad += 1
			elif side != 0.0 and signf(q.x - float(main.river_x(q.z))) == -side:
				bad += 1
	return bad

func squad_bank_fit(c: Vector3, course: Vector3, half_w: float, half_d: float) -> Vector3:
	if not _Opt.order_bank_fit or main == null or not world_bounds_enabled or passable_mask() == 0:
		return c
	if not bool(main.river_live()) or not bool(main.river_in_field(c.z)):
		return c
	var off: float = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	var reach: float = maxf(half_w, half_d)
	if absf(c.x - float(main.river_x(c.z))) > off + reach * 1.6 + 4.0:
		return c
	course.y = 0.0
	course = course.normalized() if course.length_squared() > 1e-6 else Vector3.FORWARD
	var across := Vector3(-course.z, 0.0, course.x)
	var base: Vector3 = c
	if _bank_wet(c.x, c.z):
		base = land_target(c)
	var dx: float = base.x - float(main.river_x(base.z))
	# В полосе брода (центр проходим и в русле) стороны нет: строй сдвигается к середине брода
	var side: float = signf(dx) if absf(dx) >= off - 0.5 else 0.0
	var best: Vector3 = base
	var best_bad: int = _bank_fit_bad(base, course, across, half_w, half_d, side)
	if best_bad == 0:
		if base != c:
			bank_fit_shifts += 1
		return base
	var dir := Vector3(side, 0.0, 0.0)
	if side == 0.0:
		dir = Vector3(0.0, 0.0, signf(float(main.FORD_Z) - base.z))
		if dir.z == 0.0:
			return base
	var step: float = 1.0
	while step <= BANK_FIT_MAX:
		var q: Vector3 = base + dir * step
		var b: int = _bank_fit_bad(q, course, across, half_w, half_d, side)
		if b < best_bad:
			best_bad = b
			best = q
			if b == 0:
				break
		step += 1.0
	bank_fit_shifts += 1
	return Vector3(best.x, c.y, best.z)

## ── СТРОЙ ЦЕЛИКОМ НА ОТКРЫТОМ МЕСТЕ (ТЗ 03.11.2026, пятое письмо) ──────────
## Разбор партии 03.11: волна красных у лесного языка на подступе к базе
## игрока — 113 вызволений «cliff» за 4 минуты в одном месте. Центр отряда
## squad_inside выносит из леса, но места бойцов расходятся от него на
## полширины и всю глубину, и крайние шеренги ложились В ЛЕС: вызволение →
## сдача → ИИ видит «строй развален» → новый приказ туда же — «дёргаются с
## места на место». Здесь прямоугольник строя (half_w поперёк курса, depth
## НАЗАД от фронта) проверяется пробами по кромке и центру; задел лес —
## ищется ближайший сдвиг вбок/назад, при котором проб в лесу нет (или меньше
## всего). Ответ детерминирован: одинаковый вход — одинаковая точка, и
## проверка «строй цел» ИИ не уплывает от такта к такту.
## Цена: 13 проб на отряд в чистом поле, до ~40 сдвигов × 13 у кромки леса;
## зовётся в такт размышления ИИ (раз в 2 с), не в покадровом пути
const FIT_STEP := 2.0
const FIT_MAX := 16.0
var fit_open_shifts: int = 0      # стендам: сколько раз центр сдвинут

func _fit_blocked(c: Vector3, right: Vector3, back: Vector3, half_w: float, depth: float) -> int:
	var n := 0
	for i in range(13):
		var fx: float
		var fz: float
		if i < 12:
			# 4 угла, 4 середины сторон, 4 точки на четверти ширины спереди/сзади
			fx = [-1.0, 1.0, -1.0, 1.0, 0.0, 0.0, -1.0, 1.0, -0.5, 0.5, -0.5, 0.5][i]
			fz = [0.0, 0.0, 1.0, 1.0, 0.0, 1.0, 0.5, 0.5, 0.0, 0.0, 1.0, 1.0][i]
		else:
			fx = 0.0
			fz = 0.5
		var q: Vector3 = c + right * (fx * half_w) + back * (fz * depth)
		if not is_passable(q.x, q.z):
			n += 1
	return n

func squad_fit_open(center: Vector3, course: Vector3, half_w: float, depth: float) -> Vector3:
	if main == null or not world_bounds_enabled:
		return center
	var crs := Vector3(course.x, 0.0, course.z)
	if crs.length_squared() < 1e-6:
		crs = Vector3.FORWARD
	crs = crs.normalized()
	var right := Vector3(-crs.z, 0.0, crs.x)
	var back := -crs
	var b0: int = _fit_blocked(center, right, back, half_w, depth)
	if b0 == 0:
		return center
	var best: Vector3 = center
	var best_n: int = b0
	var best_d: float = INF
	var k: float = FIT_STEP
	while k <= FIT_MAX + 0.01:
		# Вбок в обе стороны, назад, по диагонали назад; вперёд — последним:
		# фронт строя не уходит дальше точки приказа
		for v in [right * k, -right * k, back * k, (right + back).normalized() * k,
				(-right + back).normalized() * k, crs * k]:
			var c: Vector3 = center + v
			var n: int = _fit_blocked(c, right, back, half_w, depth)
			var d: float = (v as Vector3).length()
			if n < best_n or (n == best_n and n < b0 and d < best_d):
				best = c
				best_n = n
				best_d = d
		if best_n == 0:
			break
		k += FIT_STEP
	if best != center:
		fit_open_shifts += 1
	return best

## Место бойца, легшее в лес/воду, — на ближайшую сушу (страховка после
## squad_fit_open: узкий проход может не вместить строй целиком)
func slot_open(p: Vector3) -> Vector3:
	if main == null or not world_bounds_enabled or is_passable(p.x, p.z):
		return p
	var q: Vector2 = nearest_passable(p.x, p.z, INF, INF, NP_WHO_SQUAD)
	if not q.is_finite():
		return p
	return Vector3(q.x, p.y, q.y)

## ── ТОЧКА БЕГСТВА ДЕРЖИТСЯ ПОДАЛЬШЕ ОТ КРОМКИ МИРА ─────────────────────────
## `land_target` зажимает приказ границей карты, и отряд, бегущий наружу,
## получал точку РОВНО НА КРОМКЕ — все до одного. Здесь запас берётся ДО
## зажима: беглец уходит вдоль края, а не втыкается в него
func _panic_inside(p: Vector3) -> Vector3:
	if map_lim_x >= 1e8:
		return p                     # границы сняты (стенды) — не наше дело
	var m: float = _UCfg.PANIC_EDGE_MARGIN
	var lx: float = maxf(map_lim_x - m, 1.0)
	var lz: float = maxf(map_lim_z - m, 1.0)
	return Vector3(clampf(p.x, -lx, lx), p.y, clampf(p.z, -lz, lz))

## Вектор бегства, смотрящий за край, ЗАВАЛИВАЕТСЯ ВДОЛЬ границы.
## Просто зажать точку мало: тогда весь отряд получает одну и ту же кромку и
## копится на ней. Снимаем составляющую, направленную наружу; если после
## этого не осталось ничего (угол карты), уходим по касательной к ближней
## стороне — «беги по краю», а не «беги в угол»
func _panic_slide_from_edge(base: Vector3, away: Vector3) -> Vector3:
	if map_lim_x >= 1e8:
		return away
	var m: float = _UCfg.PANIC_EDGE_MARGIN
	var v := Vector3(away.x, 0.0, away.z)
	if base.x > map_lim_x - m and v.x > 0.0: v.x = 0.0
	if base.x < -(map_lim_x - m) and v.x < 0.0: v.x = 0.0
	if base.z > map_lim_z - m and v.z > 0.0: v.z = 0.0
	if base.z < -(map_lim_z - m) and v.z < 0.0: v.z = 0.0
	if v.length_squared() > 1e-6:
		return v.normalized()
	# Угол карты: обе составляющие срезаны. Идём вдоль ТОЙ стороны, до которой
	# дальше — так беглец уходит в поле, а не вдоль короткой кромки обратно
	var dx: float = map_lim_x - absf(base.x)
	var dz: float = map_lim_z - absf(base.z)
	if dx > dz:
		return Vector3(-signf(base.x), 0.0, 0.0)
	return Vector3(0.0, 0.0, -signf(base.z))

## ── ПАНИКУЮЩИХ, УЕХАВШИХ СЛИШКОМ ДАЛЕКО, ЗОВЁМ ОБРАТНО ─────────────────────
## Точки бегства раздаются ОДИН раз, в момент срыва, и внутри круга связности —
## но за двадцать секунд ступора бойца успевает утащить что угодно: чужая
## конница, толчок в свалке, разбор наложения на краю карты. Без подзыва
## связность держалась бы только на честном слове раздачи.
##
## ЗОВЁМ ТЕМ ЖЕ panic_flee, А НЕ command_move: паникующий приказов не слушает
## (гейт в Unit.command_move), и panic_flee — единственная дверь, которая для
## него открыта (см. разбор порядка в Unit.panic_flee)
func _panic_regroup(sid: int) -> void:
	# ── РАЗ В СЕКУНДУ, А НЕ КАЖДЫЙ ТАКТ МОРАЛИ (живая партия 10.11.2026,
	# ручка reissue_guard): такт 0.25 с раздавал бегство всем оторвавшимся
	# снова и снова (5.5 тыс. command_move в минуту на сотню паникующих) — и
	# у каждого сброс цели, маршрут, билет бега. Бегущему к точке у центра
	# тоже не нужен новый приказ, пока точка не уехала
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	var guard: bool = _Opt.reissue_guard
	if guard:
		var now_r: int = Unit.game_ms()
		if now_r - int(sq.get("regroup_ms", -100000)) < PANIC_REGROUP_MS:
			return
		sq["regroup_ms"] = now_r
	var c: Vector2 = squad_centre_xz(sid)
	if c == Vector2.INF:
		return
	var centre := Vector3(c.x, 0.0, c.y)
	var limit: float = _UCfg.PANIC_SPREAD * _UCfg.PANIC_REGROUP_MULT
	for m in (sq["members"] as Array):
		var u := m as Unit
		if u == null or not is_instance_valid(u) or u.is_dead():
			continue
		var p: Vector3 = u.global_position
		var d := Vector2(p.x - centre.x, p.z - centre.z)
		if d.length() <= limit:
			continue
		# Возвращаем НЕ в центр, а на границу круга связности со своей стороны:
		# в центр сошлись бы все разом, и паника читалась бы как построение
		var back: Vector3 = centre + Vector3(d.x, 0.0, d.y).normalized() \
			* (_UCfg.PANIC_SPREAD * 0.8)
		if guard and u.state == Unit.State.MOVING and u._march_pending \
				and Vector2(u._march_target.x - back.x, u._march_target.z - back.z).length() <= HEAL_WAIT_REISSUE_M:
			continue
		u.panic_flee(land_target(back))

## ── ПОРЯДОК ВОССТАНОВЛЕН ───────────────────────────────────────────────────
## Мораль возвращается НЕ в ноль и НЕ в максимум: с нулём отряд сорвался бы
## повторно в ту же секунду, с максимумом он выходил бы из разгрома свежим
func _end_panic(sid: int) -> void:
	var raw: Variant = squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	sq["panic_until"] = 0
	sq["morale"] = _UCfg.MORALE_MAX * _UCfg.PANIC_RECOVER_MORALE
	for m in squad_members(sid):
		var u := m as Unit
		if u != null and is_instance_valid(u):
			u.set_panicked(false)
	# squad_members() распускает отряд без живых (вылет .exe 13.11.2026: такт
	# морали видел в "members" павших, срок паники истёк — отряд 750 исчез
	# здесь, и _enter_heal_queue ниже читал отсутствующий ключ)
	if not squads.has(sid):
		return
	_show_panic_flag(sid, false)
	# Жёлтый «!» над отрядом, пока идёт в замок (ТЗ 05.11.2026, п. 4)
	squad_note_alert(sid)
	# ── ИИ ПО КОНЦУ ПАНИКИ — БЕГОМ В ТЫЛ (ТЗ 24.11.2026, п. 1, panic_drop_am) ──
	# Очередь лечения без «бегом» стоит на месте, пока отряд в бою, и бежавший
	# разворачивался к ближайшему врагу. Красный/жёлтый уходит к своей
	# крепости в режиме отхода (на удары не отвечает, сквозь своих), как по
	# кнопке «в замок»; орду ведёт HordeMend (отход к хижине), игрок — прежняя
	# очередь
	if _Opt.panic_drop_am and Constants.is_ai_side(int(sq["faction"])):
		probes.ctx = "panic_rear"     # источник отхода зонду
		var rear_ok: bool = squad_to_castle(sid)
		probes.ctx = ""
		if rear_ok:
			panic_rear_runs += 1
			return
	# Отбежал — в замок лечиться (ТЗ 19.09.2026), второй паники не будет
	_enter_heal_queue(sid)
	# ── ОТСТУПИВШИЙ НЕУПРАВЛЯЕМ (ТЗ 29.10.2026, п. 3) ─────────────────────
	# Отряд, завершивший бегство, идёт в замок сам: не выделяется, выпадает
	# из выделения и из групп Ctrl+1…9, приказов игрока не получает (их
	# раздаёт только выделение). Снимает признак выход из лазарета
	# (squad_note_healed) или отсутствие крепостей (_tick_heal_queue)
	if bool(sq.get("heal_queue", false)):
		sq["no_control"] = true
		_drop_from_control(sid)

## Кого отряд сейчас считает своим противником (для относительного порога).
## Берётся из уже готовой боевой бухгалтерии, своего скана здесь нет
func squad_melee_foe(sid: int) -> int:
	var e = _melee.get(sid)
	if e == null:
		return 0
	return int((e as Dictionary).get("foe", 0))

## ── БЕЛЫЙ ФЛАГ: ДВА СЦЕНАРИЯ, ОДИН УЗЕЛ ────────────────────────────────────
## ЗАКАЗ ВЛАДЕЛЬЦА, поправка по скриншотам:
##   А. ОТРЯД БЕЗ ЗВАНИЯ (новобранцы). Своего флага у него нет: на время паники
##      флаг ЗАВОДИТСЯ, а по её окончании или по гибели отряда — исчезает
##      бесследно. На земле не остаётся ничего (у отряда без звания и падать
##      нечему — см. _drop_squad_banner, он выходит на lvl <= 0).
##   Б. ОТРЯД СО ЗВАНИЕМ (ветераны). Флаг у него уже есть, и ВТОРОЙ НЕ
##      ЗАВОДИТСЯ: родное знамя меняет ЛЕНТУ на белую, а по окончании паники
##      возвращает боевую. Погиб в панике — на земле остаётся БОЕВОЙ штандарт,
##      а не белая тряпка: упавшее знамя собирается по УРОВНЮ отряда
##      (_lay_fallen_banner → BannerArt.texture_for), а не по тому, что висело
##      на древке в последнюю секунду.
##
## ЗДЕСЬ БЫЛ ВТОРОЙ УЗЕЛ, И ОН ДАВАЛ РАЗОМ ДВЕ ЖАЛОБЫ. «Юнит с двумя флагами»
## — прямое следствие: знамя ветеранства висит на знаменосце, белый флаг висел
## над ЦЕНТРОМ отряда, и на экране они сходились в одну точку. «Белый флаг
## застыл в воздухе, вместо того чтобы следовать за юнитом» — следствие того же
## выбора точки: центр отряда это МЕДИАНА, а паникующий отряд разбегается, и
## медиана садится в пустое поле МЕЖДУ разбежавшимися (замер зондом qa_panic:
## 12.22 м до ближайшего бойца). Теперь флаг ездит на знаменосце, как и знамя,
## то есть всегда на живом бойце
func _show_panic_flag(sid: int, _on: bool) -> void:
	refresh_squad_banner(sid)

## ── ЛЕГЕНДАРНЫЕ ПЕРКИ ──────────────────────────────────────────────────────
## Седьмой уровень ветеранства даёт не цифры, а ПРАВИЛО: иммунитет к панике,
## пробитие брони, щит от стрел. Хранится тем же списком, что и обычные
## выборы (squads[sid]["chosen"]), поэтому сохранение партии подхватывает их
## само — отдельного поля и отдельной ветки в SaveLoadManager не нужно
## ── ПРОВЕРКА ЗА ОДНО СРАВНЕНИЕ ЦЕЛЫХ ───────────────────────────────────────
## Здесь стояло `perk_id in chosen` — ЛИНЕЙНЫЙ ПЕРЕБОР СТРОК по списку всех
## выбранных наград отряда. А спрашивают отсюда из `squad_armor_pierce`, то
## есть из `Unit.take_damage` жертвы, — на КАЖДОЕ списание урона. Список растёт
## с рангом: чем дольше живёт отряд, тем дороже становился каждый удар.
##
## Слово битов ведёт `apply_veteran_choice` по событию выбора награды
## (см. `_UCfg.perk_bit`). ИСТИНА ПРИ ЭТОМ ОСТАЛАСЬ В "chosen": сохранение
## пишет и читает именно его, и второго хранилища наград в проекте не заводим.
##
## ЗАПАСНОЙ ПЕРЕБОР ОБЯЗАТЕЛЕН для id, которого нет в `LEGEND_PERK_IDS`: бита у
## него не будет никогда, а молчаливое «перка нет» обошлось бы дороже перебора —
## легендарное правило просто перестало бы работать, и заметить это можно было
## бы только по числам.
func squad_has_perk(sid: int, perk_id: String) -> bool:
	if sid <= 0 or not squads.has(sid):
		return false
	var sq: Dictionary = squads[sid]
	var bit: int = _UCfg.perk_bit(perk_id)
	if bit != 0:
		return (_perk_bits_of(sq) & bit) != 0
	return perk_id in (sq["chosen"] as Array)

## ── СЛОВО ПЕРКОВ ВЫВОДИТСЯ ИЗ СПИСКА, А НЕ ВЕДЁТСЯ ПО СОБЫТИЮ ──────────────
## ЗДЕСЬ БЫЛО ДВЕ НЕВЕРНЫХ ВЕРСИИ ПОДРЯД, и обе стоит помнить.
##
## ПЕРВАЯ ВЕЛА СЛОВО ПО СОБЫТИЮ — из `apply_veteran_choice`. Но список наград
## пишут не только оттуда: его ставит загрузка партии и, главное, ЕГО СТАВЯТ
## СТЕНДЫ НАПРЯМУЮ (`squads[sid]["chosen"] = ["legend_pierce"]` — так делает
## qa_balance). У такого отряда слово оставалось нулём, и легендарный перк не
## работал вовсе.
##
## ВТОРАЯ СВЕРЯЛА ДЛИНУ СПИСКА — и пропускала ПОДМЕНУ РАВНОЙ ДЛИНЫ. Тот же
## qa_balance меняет `["legend_steadfast"]` на `["legend_pierce"]`: длина та
## же, перк другой, слово устарело. D5 покраснел ровно на этом.
##
## Верный признак свежести — САМА ССЫЛКА НА МАССИВ ПЛЮС ЕГО РАЗМЕР. Присвоение
## кладёт в словарь НОВЫЙ массив (ссылка другая), append правит прежний
## (ссылка та же, размер другой) — вместе это покрывает все три пути записи:
## событие, загрузку и стенд. Второго источника правды при этом не заводится:
## истина по-прежнему в `chosen`, слово только выводится из него.
##
## На горячем пути это два чтения словаря и два сравнения; пересборка идёт
## несколько раз за партию на отряд
func _perk_bits_of(sq: Dictionary) -> int:
	var chosen: Array = sq["chosen"]
	if not is_same(sq.get("perk_src"), chosen) \
			or int(sq.get("perk_n", -1)) != chosen.size():
		sq["perk_bits"] = _UCfg.perk_mask_of(chosen)
		sq["perk_n"] = chosen.size()
		sq["perk_src"] = chosen
	return int(sq["perk_bits"])

## Проверка ПО ГОТОВОМУ БИТУ, без единого обращения к строке. Для тех, кто
## спрашивает один и тот же перк постоянно: бит у них снимается один раз и
## лежит полем (см. _bit_pierce)
func squad_has_perk_bit(sid: int, bit: int) -> bool:
	if bit == 0 or sid <= 0 or not squads.has(sid):
		return false
	return (_perk_bits_of(squads[sid]) & bit) != 0

## Бит «пробития брони», снятый один раз. Даже словарный поиск по строке —
## это ХЭШ СТРОКИ, а эту функцию зовут на каждое списание урона
var _bit_pierce: int = -1

## Доля чужой брони, которую игнорирует этот НАПАДАЮЩИЙ. Спрашивается из
## take_damage жертвы, поэтому принимает узел, а не номер отряда
## Пробитие брони по роду войск из Dev Sandbox (эквалайзер, «Атака»): род -> доля.
## Пусто в обычной партии; песочница чистит его на выходе
var sandbox_pen: Dictionary = {}

func squad_armor_pierce(attacker: Node) -> float:
	if attacker == null or not is_instance_valid(attacker) or not (attacker is Unit):
		return 0.0
	var au := attacker as Unit
	# ── БРОНЕПРОБИТИЕ ИЗ КУЗНИЦЫ (ТЗ 14.09.2026, ветка лучника 4a/5a) ─────
	# Доля игнорируемой брони копится ключом bonus_armor_pen у рода войск;
	# перк «Пробитие брони» отряда — как прежде, берётся большее из двух
	var pen: float = unit_bonus(au.faction, au.stat_id, "bonus_armor_pen")
	var sid: int = au.squad_id
	if sid > 0:
		if _bit_pierce < 0:
			_bit_pierce = _UCfg.perk_bit("legend_pierce")
		if squad_has_perk_bit(sid, _bit_pierce):
			pen = maxf(pen, _UCfg.LEGEND_PIERCE_FRAC)
	if not sandbox_pen.is_empty():
		var sp: Variant = sandbox_pen.get(au.stat_id)
		if sp != null:
			pen = maxf(pen, float(sp))
	return minf(pen, _UCfg.ARMOR_PEN_MAX)

# ═════════════════════════════════════════════════════════════════════════════
# ЗНАМЯ ЕДЕТ ЗА ЗНАМЕНОСЦЕМ
# ═════════════════════════════════════════════════════════════════════════════
# У знамени носитель — конкретный боец, и спрашивать у него НАРИСОВАННУЮ точку
# (Unit.draw_position) можно каждый кадр: она уже сглажена между физическими
# шагами тем же механизмом, что и сам спрайт. Поэтому здесь нет ни редкого
# пересчёта, ни догоняющего lerp, ни словаря целей — знамя просто стоит там,
# где нарисован его знаменосец, кадр в кадр.
#
# ЦЕНА: один обход отрядов (их десятки, не тысячи) и одно чтение точки на отряд.
# Прежний вариант обходил ВЕСЬ СОСТАВ каждого отряда ради центра масс.
## ── СЛЕДУЮЩИЙ СРОК ОТРЯДНОГО ПРОХОДА ДЕРЖИТ ФАЗУ (этап 3, 28.09.2026) ───────
## prev — прошлый срок (0 — первый), ttl — период, jit_k — множитель добавки по
## номеру отряда (0 — без добавки). Срок отсчитывается от прошлого, а не от
## now: после провала кадра отряды не слипаются в одно окно. Отстали больше
## чем на период (первый срок, долгий провал) — фаза заново по номеру отряда
## на ВЕСЬ период. perf_config.phase_keep = false — прежний отсчёт от now
func _deadline_next(prev: int, now: int, ttl: int, sid: int, jit_k: int) -> int:
	var jit: int = (sid * jit_k) % CORRIDOR_TTL_JITTER_MS if jit_k > 0 else 0
	if not _Opt.phase_keep:
		return now + ttl + jit
	var nxt: int = prev + ttl
	if nxt <= now:
		nxt = now + 1 + (sid * 37) % maxi(ttl, 1)
	return nxt + jit

## Как часто проверять, что знамя всё ещё стоит в переднем левом углу.
## Проверка — это обход состава ОДНОГО отряда, и делать её каждый кадр незачем:
## строй сам собой в порядок не приходит, а после смыкания рядов знаменосца и
## так переназначают событием
const BEARER_RECHECK_SEC := 1.0
## Период сверки в кадрах отрисовки при фазе по отряду (phase_keep): ~1 с на 60 FPS
const BEARER_RECHECK_FRAMES := 60
## Знамя в покое опрашивается раз в столько кадров (делитель BEARER_RECHECK_FRAMES)
const BANNER_REST_FRAMES := 3
var _bearer_recheck_at: float = 0.0

func _update_squad_banners() -> void:
	# ── ЗНАМЯ ВОЗВРАЩАЕТСЯ В УГОЛ САМО ─────────────────────────────────────
	# Событий недостаточно: знаменосца назначают при смыкании рядов и при
	# гибели носителя, а отряд теряет форму и без того и без другого (проход
	# союзников, толчок конницы, возврат из гарнизона). Раз в секунду сверяем
	# носителя с местом [ряд 0, колонка 0] и, если он там уже не лучший,
	# переназначаем. В БОЮ не трогаем: там знамя переходит по гибели, и дёргать
	# его посреди рубки означало бы гонять флаг сквозь свалку
	var now_s: float = float(Unit.game_ms()) * 0.001
	var recheck_all: bool = now_s >= _bearer_recheck_at
	if recheck_all:
		_bearer_recheck_at = now_s + BEARER_RECHECK_SEC
	# ФАЗА СВЕРКИ — ПО НОМЕРУ ОТРЯДА (perf_config.phase_keep): все
	# переназначения знаменосцев ложились в один кадр раз в секунду
	# (draw_banners 2.0 мс в пиковом кадре). Раз в BEARER_RECHECK_FRAMES
	# кадров у каждого отряда свой кадр
	var phase_keep: bool = _Opt.phase_keep
	var still_skip: bool = _Opt.banner_still_skip
	var pframe: int = Engine.get_process_frames()
	# `in squads`, а не `squads.keys()` — копия ключей каждый кадр (правило 4;
	# FPS-аудит 05.11.2026, draw_banners 0.48 мс). _assign_bearer отряды не
	# заводит и не распускает, обход по живому словарю безопасен
	for key in squads:
		var sid: int = int(key)
		var sq: Dictionary = squads[key]
		var banner = sq.get("banner", null)
		if banner == null or not is_instance_valid(banner):
			continue
		# Знамя в покое (скрыто или стоит на месте) опрашивается раз в
		# BANNER_REST_FRAMES кадров, фаза — по номеру отряда (banner_still_skip);
		# кадр пересмотра носителя (кратен тому же числу) в эту фазу попадает
		if still_skip and banner.still_rest and (pframe + sid) % BANNER_REST_FRAMES != 0:
			continue
		var recheck: bool = ((pframe + sid) % BEARER_RECHECK_FRAMES == 0) if phase_keep else recheck_all
		# СВЕРКА ИДЁТ И БЕЗ РАЗМЕТКИ, если знамя носят В СЕРЕДИНЕ (толпа орды,
		# паникующий отряд): у них угол строя не при чём, а середина кучи
		# уезжает на каждом шаге — без сверки флаг остался бы на том, кто был
		# посередине двадцать секунд назад, то есть уже на ободе
		if recheck and not squad_in_combat(sid) \
				and (_bearer_slot0(sid) != Vector3.INF or _bearer_in_middle(sid)):
			_assign_bearer(sid)
		var bearer = squad_bearer(sid)
		if bearer == null:
			# Носитель выбыл, а событие о том не пришло (гарнизон, туман,
			# гибель вне обычного пути) — берём следующего прямо здесь.
			# Дороже обычного кадра, но случается это раз на смерть носителя
			bearer = _assign_bearer(sid)
			if bearer == null:
				banner.visible = false
				banner.still_rest = true
				continue
		var u := bearer as Unit
		# ── ЗНАМЯ ВИДНО РОВНО ТОГДА, КОГДА ВИДНО ЗНАМЕНОСЦА ────────────────
		# Жалоба владельца (скриншот): синие флажки ветеранов орды стоят в
		# пустой траве — «спамятся и зависают», хотя ни одного гоблина рядом.
		#
		# Дубликатов при этом нет и не было: узлов в дереве ровно столько,
		# сколько ветеранских отрядов (замер зондом qa_reform/Flags — 5 из 5 за
		# весь бой, бесхозных ноль). Флаг в поле ОДИН И ЗАКОННЫЙ, просто стоит
		# он не там, где его хозяин.
		#
		# ПРИЧИНА — ЗАМЕРШАЯ НАРИСОВАННАЯ ТОЧКА. Боец под пеленой снимается с
		# общей отрисовки и выходит из tick_visual РАНЬШЕ, чем обновит
		# draw_position(): она остаётся равной месту, где его видели последний
		# раз. Знамя же ехало по этой точке И ПО НЕЙ ЖЕ спрашивало туман —
		# то есть спрашивало не «видно ли хозяина», а «освещено ли место, где
		# он когда-то был». Орда уходит под пелену, армия игрока наступает,
		# освещает её вчерашнюю кромку — и над пустой травой загорается флаг,
		# который так и стоит, пока хозяин не выйдет на свет или не погибнет.
		#
		# Спрашиваем поэтому ФАКТ ОТРИСОВКИ (Unit.is_drawn): он покрывает разом
		# и туман, и гарнизон, и уход с карты, и не зависит от того, насколько
		# свежа нарисованная точка. Туман проверяется дополнительно и по
		# ЛОГИЧЕСКОЙ точке бойца — она честна всегда
		# ── ЗНАМЯ ОТРЯДА НА КРЫШЕ — В ЦЕНТРЕ ПЛОЩАДКИ (ТЗ 18.09.2026, п. 7) ──
		# Укрытый на крыше башни/бараков/крепости стрелок не рисуется как
		# боец (его показывает модуль крыши), и знамя гасло вместе с ним.
		# Отряд с рангом на крыше держит флаг в центре зоны посадки: у
		# крепости второй отряд — рядом (RoofGarrison.banner_point)
		if u.garrisoned:
			var host: Node = u.garrison_host
			var roof = host.get("_roof") if (host != null and is_instance_valid(host)) else null
			if roof != null and roof.roof_index_of(sid) >= 0:
				var rp: Vector3 = roof.banner_point(sid)
				banner.visible = fog == null or not is_instance_valid(fog) \
					or fog.is_lit(rp.x, rp.z)
				if banner.visible:
					banner.place_at(Vector3(rp.x, rp.y, rp.z), rp.y)
					banner.still_ok = false
				continue
		if u.garrisoned or not u.is_inside_tree() or not u.is_drawn():
			banner.visible = false
			banner.still_rest = true
			continue
		var gp: Vector3 = u.global_position
		banner.visible = fog == null or not is_instance_valid(fog) \
			or fog.is_lit(gp.x, gp.z)
		if not banner.visible:
			banner.still_rest = true
			continue
		# Ставится знамя по-прежнему в НАРИСОВАННУЮ точку: она сглажена между
		# физическими шагами тем же механизмом, что и сам спрайт, и только на
		# ней знамя не дрожит относительно хозяина
		# ── НОСИТЕЛЬ СТОИТ — ЗНАМЯ УЖЕ НА МЕСТЕ (banner_still_skip) ─────────
		# Нарисованная точка, высота грунта и перестановка узла — самая дорогая
		# часть прохода, а у стоящего отряда ответ тот же, что кадр назад.
		# Пропуск — только когда прошлая расстановка шла по догнавшей картинке
		# (still_ok) тому же носителю в той же логической точке
		var up: Vector3 = u.position
		var uid: int = u.get_instance_id()
		if still_skip and banner.still_ok and banner.still_id == uid 				and banner.still_x == up.x and banner.still_z == up.z:
			banner.still_rest = true
			continue
		banner.still_rest = false
		var p: Vector3 = u.draw_position()
		var gy: float = get_terrain_height(p.x, p.z)
		# Свое место знамени у знаменосца (Свинобосс — за спиной, ТЗ 30.10.2026)
		var bo: Vector3 = u.banner_offset() if _Opt.boss_banner_back else Vector3.ZERO
		banner.place_at(Vector3(p.x + bo.x, p.y, p.z + bo.z), gy + bo.y)
		if still_skip:
			banner.still_id = uid
			banner.still_x = up.x
			banner.still_z = up.z
			banner.still_ok = bo == Vector3.ZERO and absf(p.x - up.x) < 0.01 and absf(p.z - up.z) < 0.01

# ─────────────────────────────────────────────────────────────────────────────
# СТРОЙКА РАБОЧИМ
# Кнопка на панели рабочего → режим размещения → фундамент → рабочий бежит
# к нему с молотком → по готовности фундамент подменяется зданием.
# Ресурсы списываются В МОМЕНТ РАЗМЕЩЕНИЯ, отмена размещения их возвращает
# (см. Main._placing_refund) — правило то же, что и у постройки из замка.
# ─────────────────────────────────────────────────────────────────────────────
const _CSite := preload("res://scripts/ConstructionSite.gd")
var _flight_sweep_t: float = 1.0
const _ArrowRendererScript := preload("res://scripts/ArrowRenderer.gd")
const _ArrowScript := preload("res://scripts/Arrow.gd")
## Только ради констант-признаков (F_*): сами массивы живут в поле `army`
const _Army := preload("res://scripts/army/ArmySoA.gd")

## ЧТО РАБОЧИЙ УМЕЕТ СТРОИТЬ — целиком из конфига.
## Раньше цена, габарит и время дублировались здесь; теперь единственный
## источник правды — unit_stats_config.BUILDINGS (поле worker_buildable).
## Добавили запись в конфиг — кнопка на панели рабочего появилась сама.
var _worker_builds_cache: Dictionary = {}

func worker_buildings() -> Dictionary:
	if not _worker_builds_cache.is_empty():
		return _worker_builds_cache
	for bid in _UCfg.worker_buildable_ids():
		var key: String = String(bid)
		var cfg: Dictionary = _UCfg.building_cfg(key)
		_worker_builds_cache[key] = {
			"name": String(cfg.get("name", key)),
			"time": _UCfg.building_stat(key, "build_time", 12.0),
			"size": _UCfg.building_size(key),
			"cost": _UCfg.building_cost(key),
			"icon": String(cfg.get("icon", "")),
		}
	return _worker_builds_cache

func worker_build_cost(build_id: String) -> Dictionary:
	var d: Dictionary = worker_buildings().get(build_id, {})
	return d.get("cost", {})

## ── КРЕПОСТЕЙ НЕ БОЛЬШЕ ТРЁХ, КАЖДАЯ СЛЕДУЮЩАЯ ДОРОЖЕ (ТЗ 14.09.2026) ──────
## Считаются живые крепости плюс заложенные площадки под крепость
func castle_total(p_faction: int) -> int:
	var n: int = castle_count(p_faction)
	for b in get_tree().get_nodes_in_group("construction_sites"):
		if b == null or not is_instance_valid(b):
			continue
		if int(b.get("faction")) == p_faction and String(b.get("target_id")) == "castle":
			n += 1
	return n

func castle_allowed(p_faction: int) -> bool:
	return castle_total(p_faction) < _UCfg.CASTLE_MAX_COUNT

## ── ЗАГОНОВ НЕ БОЛЬШЕ SHEEP_PEN_MAX_COUNT (ТЗ 19.09.2026, овцы) ────────────
## Тем же правилом, что крепости: живые загоны стороны плюс заложенные
## площадки под загон (он ставится сразу, но страховка дешёвая)
func sheep_pen_total(p_faction: int) -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group("sheep_pens"):
		if b == null or not is_instance_valid(b):
			continue
		if int(b.get("faction")) == p_faction:
			n += 1
	for c in get_tree().get_nodes_in_group("construction_sites"):
		if c == null or not is_instance_valid(c):
			continue
		if int(c.get("faction")) == p_faction and String(c.get("target_id")) == "sheep_pen":
			n += 1
	return n

## ── ЛИМИТ ПОСТРОЙКИ ИСЧЕРПАН (ТЗ 18.11.2026, седьмое письмо) ──────────────
## Один ответ и кнопке панели рабочего, и отказу заказа: овцеферма, кузница
## (стоящая или заложенная), крепость
func build_at_cap(p_faction: int, id: String) -> bool:
	match id:
		"sheep_pen":
			return not sheep_pen_allowed(p_faction)
		"castle":
			return not castle_allowed(p_faction)
		"smithy":
			for b in get_tree().get_nodes_in_group(Constants.building_group(p_faction)):
				if b != null and is_instance_valid(b) and b is Smithy and not (b as Building).is_dead():
					return true
			for c in get_tree().get_nodes_in_group("construction_sites"):
				if c != null and is_instance_valid(c) and int(c.get("faction")) == p_faction \
						and String(c.get("target_id")) == "smithy":
					return true
	return false

## Подсказка у лимитированной кнопки (ТЗ 19.11.2026, п. 1): карточка и
## первый клик — «Вы можете построить только одну/три», повторный клик в
## течение CAP_REPEAT_MS — «Лимит постройки»
const CAP_REPEAT_MS := 4000
const _CAP_WORDS := {1: "одну", 2: "две", 3: "три", 4: "четыре", 5: "пять"}
var _cap_last_id: String = ""
var _cap_last_ms: int = -100000
func build_cap_text(id: String) -> String:
	var n: int = 0
	match id:
		"smithy":
			n = 1
		"sheep_pen":
			n = _UCfg.SHEEP_PEN_MAX_COUNT
		"castle":
			n = _UCfg.CASTLE_MAX_COUNT
	if n <= 0:
		return "Лимит постройки"
	return "Вы можете построить только %s" % String(_CAP_WORDS.get(n, str(n)))

## Надпись над полем при упоре в лимит постройки — снята (build_cap_silent,
## ТЗ 19.11.2026, позднее письмо): кнопка и так серая с замочком
func _cap_notice(text: String) -> void:
	if _Opt.build_cap_silent:
		cap_notices_skipped += 1
		return
	if main != null and main.get("hud") != null:
		main.hud.show_notice(text)
var cap_notices_skipped: int = 0

func build_cap_hint(id: String) -> String:
	if _Opt.build_cap_green:
		var now: int = int(Unit.game_ms())
		var again: bool = id == _cap_last_id and now - _cap_last_ms < CAP_REPEAT_MS
		_cap_last_id = id
		_cap_last_ms = now
		return "Лимит постройки" if again else build_cap_text(id)
	match id:
		"sheep_pen":
			return "Овцеферм %d из %d — больше нельзя" % [_UCfg.SHEEP_PEN_MAX_COUNT, _UCfg.SHEEP_PEN_MAX_COUNT]
		"castle":
			return "Крепостей не больше %d" % _UCfg.CASTLE_MAX_COUNT
		"smithy":
			return "Кузница у стороны одна — уже есть"
	return "Лимит построек исчерпан"

func sheep_pen_allowed(p_faction: int) -> bool:
	return sheep_pen_total(p_faction) < _UCfg.SHEEP_PEN_MAX_COUNT

## ═══════════════════════════════════════════════════════════════════════════
## СКОЛЬКО ЗДАНИЙ ЭТОГО ТИПА У СТОРОНЫ (ТЗ 23.09.2026, прогрессивные цены)
## ═══════════════════════════════════════════════════════════════════════════
## СЧИТАЮТСЯ И ЗАЛОЖЕННЫЕ ПЛОЩАДКИ, И ЭТО НЕ ПЕРЕСТРАХОВКА: стройка идёт
## десятки секунд, а заложить второй барак игрок успевает в ту же секунду —
## по живым он платил бы за оба базовую цену, и вся прогрессия обходилась бы
## одним двойным кликом. Ровно так уже сделано у крепости (castle_total)
func building_total(p_faction: int, build_id: String) -> int:
	var n := 0
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null or bl.is_dead():
			continue
		if bl.building_id == build_id:
			n += 1
	for c in get_tree().get_nodes_in_group("construction_sites"):
		if c == null or not is_instance_valid(c):
			continue
		if int(c.get("faction")) == p_faction and String(c.get("target_id")) == build_id:
			n += 1
	return n

## Цена постройки ДЛЯ ЭТОЙ фракции сейчас. Прогрессия — у крепости (степенная),
## бараков и стрелковой (линейная ×1, ×2, ×3) и башен (ступенька с 11-й);
## закон выбирает unit_stats_config.building_cost_mult, здесь только счёт
func build_cost_for(p_faction: int, build_id: String) -> Dictionary:
	if build_id == "castle":
		return _UCfg.building_cost_scaled("castle", castle_total(p_faction))
	# ── ЗАГОН СЧИТАЕТСЯ СВОИМ СЧЁТЧИКОМ (ТЗ 23.09.2026, третье письмо) ────
	# `building_total` идёт по группе построек фракции, а загон живёт в СВОЕЙ
	# группе `sheep_pens` (он не блокирует движение и в общий реестр зданий
	# не попадает) — по общему счётчику прогрессия всегда видела бы ноль
	if build_id == "sheep_pen":
		return _UCfg.building_cost_scaled("sheep_pen", sheep_pen_total(p_faction))
	# Дома — общим счётом трёх картинок (ТЗ 14.10.2026, п. 8)
	if _UCfg.is_house(build_id):
		return _UCfg.building_cost_scaled(build_id, house_total(p_faction), castle_count(p_faction))
	if _UCfg.building_cost_mult(build_id, 1) != 1.0:
		return _UCfg.building_cost_scaled(build_id, building_total(p_faction, build_id))
	return worker_build_cost(build_id)

## Во сколько раз дороже базовой обойдётся следующая такая постройка — для
## подписи в интерфейсе («2-й барак: ×2»). Цену интерфейс берёт build_cost_for
func build_cost_mult_for(p_faction: int, build_id: String) -> float:
	var have: int = 0
	if build_id == "castle":
		have = castle_total(p_faction)
	elif build_id == "sheep_pen":
		have = sheep_pen_total(p_faction)
	elif _UCfg.is_house(build_id):
		have = house_total(p_faction)
		return _UCfg.building_cost_mult(build_id, have) * _UCfg.house_luxury_mult(have, castle_count(p_faction))
	else:
		have = building_total(p_faction, build_id)
	return _UCfg.building_cost_mult(build_id, have)

## Домов у стороны: все три картинки вместе, с заложенными площадками
func house_total(p_faction: int) -> int:
	var n := 0
	for hid in _UCfg.HOUSE_IDS:
		n += building_total(p_faction, String(hid))
	return n

# ─────────────────────────────────────────────────────────────────────────────
# ЛИМИТ НАСЕЛЕНИЯ ИГРОКА (дома, заказ 09.09.2026)
#
# Каждый дом даёт слоты рабочих и боевых отрядов (unit_stats_config.POP_* /
# HOUSE_*_SLOTS). Ворота — Building.queue_unit: заказ сверх лимита не
# принимается и не оплачивается. Считаются ЖИВЫЕ плюс ЗАКАЗАННЫЕ, иначе
# десять заказов подряд обходили бы лимит.
#
# ВКЛЮЧАЕТ ПАРТИЯ, А НЕ КОНФИГ САМ ПО СЕБЕ (см. Main.start_game): стенды
# собирают сцену руками и нанимают так, как ни один игрок не нанимает —
# семь отрядов из одного барака без единого дома. Правило партии, а не
# бойца, поэтому и живёт оно у партии. Стенд лимита включает его явно.
# На ИИ не действует: у красного свои потолки (ai_start_army_limit), орда
# домов не строит
# ─────────────────────────────────────────────────────────────────────────────
var pop_limit_enabled: bool = false

## Сколько ДОСТРОЕННЫХ домов у фракции
func house_count(p_faction: int) -> int:
	var n := 0
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		# Правило 5: снесённый дом в кэше группы ещё лежит, а приводить
		# освобождённый объект к типу нельзя — сначала is_instance_valid
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null or bl.is_dead():
			continue
		if _UCfg.is_house(bl.building_id):
			n += 1
	return n

## Сколько живых КРЕПОСТЕЙ у стороны. Башня — тоже Castle (ради гарнизона), но
## столицей не является и лимита не даёт: спрашиваем is_stronghold()
func castle_count(p_faction: int) -> int:
	var n := 0
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		# Правило 5: снесённая крепость в кэше группы ещё лежит
		if b == null or not is_instance_valid(b):
			continue
		var c := b as Castle
		if c == null or c.is_dead():
			continue
		if c.is_stronghold():
			n += 1
	return n

func pop_worker_cap(p_faction: int) -> int:
	return _UCfg.pop_worker_cap(house_count(p_faction), castle_count(p_faction))

## ЛИМИТ АРМИИ — В БОЙЦАХ (ТЗ 23.09.2026). Прежний pop_squad_cap считал
## ОТРЯДЫ, и «кап 2000 юнитов» из заказа в нём не выражался вовсе: отряд
## копейщиков — шестьдесят моделей, лучников — тридцать
func pop_army_cap(p_faction: int) -> int:
	return _UCfg.pop_army_cap(house_count(p_faction), castle_count(p_faction))

## Живые монахи плюс заказанные
func monks_used(p_faction: int) -> int:
	var n := 0
	for u in nodes_in_group_cached(Constants.unit_group(p_faction)):
		if u == null or not is_instance_valid(u):
			continue
		if u is Monk and not (u as Unit).is_dead():
			n += 1
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null:
			continue
		n += bl.in_progress_count("monk")
	return n

## Живые рабочие плюс заказанные
func pop_workers_used(p_faction: int) -> int:
	# Укрытые в замке рабочие сняты с групп фракции (absorb_unit), но место
	# в лимите занимают по-прежнему (ТЗ 20.10.2026, блок 5)
	var n := shelter_total(p_faction)
	for u in nodes_in_group_cached(Constants.unit_group(p_faction)):
		if u == null or not is_instance_valid(u):
			continue
		if u is Worker and not (u as Unit).is_dead():
			n += 1
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null:
			continue
		n += bl.in_progress_count("worker")
	return n

## Живые боевые отряды (с хотя бы одним живым бойцом) плюс заказанные.
## Состав читается напрямую, а не через squad_members(): тот распускает
## опустевший отряд прямо в геттере (см. CLAUDE.md, раздел про марш)
## ── ОТРЯД МОЖЕТ ЗАНИМАТЬ БОЛЬШЕ ОДНОГО СЛОТА ─────────────────────────────
## Заказ владельца (10.09.2026): отряд рыцарей стоит двух пехотных
## (unit_stats_config.squad_slots). Считается это И у живых, И у заказанных:
## иначе десять заказов рыцарей обошли бы лимит, как когда-то обходили его
## десять заказов подряд вообще
## ЖИВЫЕ БОЙЦЫ ПЛЮС ЗАКАЗАННЫЕ, ГОЛОВАМИ.
## У заказанного отряда головы ещё нет ни одной, и считать его нулём значило бы
## пустить лимит в обход: десять заказов подряд прошли бы все. Поэтому заказ
## весит ПОЛНЫЙ ШТАТ (squad_size) — ровно столько мест он и займёт
## Сколько у стороны живых ОТРЯДОВ армии (рабочие не в счёт) — для плашки
## населения рядом с числом бойцов (ТЗ 24.09.2026, п. 5). Состав читается
## напрямую: squad_members() распускает пустой отряд прямо в геттере
func pop_army_squads(p_faction: int) -> int:
	var n := 0
	for key in squads.keys():
		var sq: Dictionary = squads[key]
		if int(sq["faction"]) != p_faction or String(sq["type"]) == "worker":
			continue
		# Свои стрелки крыши (улучшение обороны башни/бараков/крепости) — часть
		# постройки, а не армии: лимит отрядов и голов не занимают (ТЗ 17.12.2026:
		# «на карте 24 отряда, счётчик 39/39» — 16 отрядов сидели на крышах)
		if _Opt.squad_count_strict and sq.has("roof_cap"):
			continue
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				n += 1
				break
	return n

## Лимит армии В ОТРЯДАХ для плашки (ТЗ 24.09.2026, второе письмо: «Отряды
## 5 / 12»). Сам лимит по-прежнему в бойцах (pop_army_cap); здесь он переведён
## в уставные отряды копейщиков — основы армии
func pop_squad_limit(p_faction: int) -> int:
	return maxi(1, int(floor(float(pop_army_cap(p_faction)) / float(maxi(_UCfg.squad_size("spearman"), 1)))))

func pop_army_used(p_faction: int) -> int:
	var n := 0
	for key in squads.keys():
		var sq: Dictionary = squads[key]
		if int(sq["faction"]) != p_faction or String(sq["type"]) == "worker":
			continue
		# Свои стрелки крыши (улучшение обороны башни/бараков/крепости) — часть
		# постройки, а не армии: лимит отрядов и голов не занимают (ТЗ 17.12.2026:
		# «на карте 24 отряда, счётчик 39/39» — 16 отрядов сидели на крышах)
		if _Opt.squad_count_strict and sq.has("roof_cap"):
			continue
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				n += 1
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null:
			continue
		for order in bl.production_queue:
			var oname: String = String((order as Dictionary).get("name", ""))
			if oname != "worker" and not (order as Dictionary).has("upg"):
				n += _UCfg.squad_size(oname)
		# Выходящие из ворот (ТЗ 10.12.2026, п. 4): заказ уже не в очереди,
		# бойцов ещё нет среди живых — место в лимите они всё равно заняли
		n += bl.spawning_heads()
	return n

## Сколько ОТРЯДОВ живо — цифра для интерфейса и стендов; лимитом она больше
## не является, но «сколько у меня отрядов» игрок спрашивает по-прежнему
func pop_squads_used(p_faction: int) -> int:
	var n := 0
	for key in squads.keys():
		var sq: Dictionary = squads[key]
		if int(sq["faction"]) != p_faction or String(sq["type"]) == "worker":
			continue
		# Свои стрелки крыши (улучшение обороны башни/бараков/крепости) — часть
		# постройки, а не армии: лимит отрядов и голов не занимают (ТЗ 17.12.2026:
		# «на карте 24 отряда, счётчик 39/39» — 16 отрядов сидели на крышах)
		if _Opt.squad_count_strict and sq.has("roof_cap"):
			continue
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				n += 1
				break
	return n

## Живые отряды армии плюс заказанные в очередях найма (каждый заказ — слот)
func pop_squads_with_orders(p_faction: int) -> int:
	var n: int = pop_army_squads(p_faction)
	for b in nodes_in_group_cached(Constants.building_group(p_faction)):
		if b == null or not is_instance_valid(b):
			continue
		var bl := b as Building
		if bl == null:
			continue
		for order in bl.production_queue:
			if String((order as Dictionary).get("name", "")) != "worker" and not (order as Dictionary).has("upg"):
				n += 1
		# Отряд, который выходит из ворот, но ещё без единого живого бойца
		# (ТЗ 10.12.2026, п. 4: «20 / 19» — окно между очередью и выходом)
		n += bl.spawning_squads_unborn()
	return n

## Можно ли ещё заказать такого бойца. Ворота найма (Building.queue_unit)
func pop_allows(p_faction: int, unit_name: String) -> bool:
	if p_faction != Constants.FACTION_PLAYER:
		return true
	# МОНАХ — ОДИН НА ИГРОКА (unit_stats_config.MONK_LIMIT), и это правило
	# бойца, а не партии: действует и в стендах, в отличие от лимита домов
	if unit_name == "monk":
		# Игра без монаха (ТЗ 09.11.2026) — кнопка красная, заказ не проходит
		if _GS.no_monk():
			return false
		if monks_used(p_faction) >= _UCfg.MONK_LIMIT:
			return false
		if not pop_limit_enabled:
			return true
		return pop_squads_with_orders(p_faction) + 1 <= pop_squad_limit(p_faction)
	if not pop_limit_enabled:
		return true
	if unit_name == "worker":
		return pop_workers_used(p_faction) < pop_worker_cap(p_faction)
	# ── ЛИМИТ ОТРЯДОВ ЖЁСТКИЙ (ТЗ 12.10.2026) ──────────────────────────────
	# Плашка показывает «отряды N / лимит», а ворота найма мерили только ГОЛОВЫ:
	# отряд лучников и рыцарей — 30 человек при лимите в отрядах копейщиков по
	# 60, и игрок набирал 34 отряда при лимите 23. Теперь заказ требует и
	# свободного СЛОТА: живые отряды (вместе с гарнизоном крепостей и башен —
	# состав отряда держит их и внутри) плюс заказанные. Любой отряд, рыцари
	# тоже, — ОДИН слот
	if pop_squads_with_orders(p_faction) + 1 > pop_squad_limit(p_faction):
		return false
	# МЕСТО НУЖНО ПОД ВЕСЬ ОТРЯД, И МЕРЯЕТСЯ ОНО В ГОЛОВАХ (ТЗ 23.09.2026):
	# заказать отряд на шестьдесят человек, когда свободно сорок мест, нельзя
	return pop_army_used(p_faction) + _UCfg.squad_size(unit_name) \
		<= pop_army_cap(p_faction)

## Заказ постройки. worker — заказчик (по нему берётся фракция), crew —
## ВСЯ выделенная артель: на фундамент отправляются все, и каждый следующий
## рабочий ускоряет стройку (см. ConstructionSite.BUILDER_SPEEDUP).
## Пустой crew = работает один заказчик, как было раньше.
## ── ОДИН ДОМ, ТРИ РАКУРСА (ТЗ 11.10.2026, ч. 1 п. 5) ───────────────────────
## На панели рабочего — одна кнопка «Дом»; вид (прямо / наискосок / боком —
## house / house2 / house3) выбирается заново на КАЖДУЮ установку, в том числе
## в серии с Shift (повтор режима размещения зовёт try_worker_build снова), и
## не повторяет предыдущий. Свой генератор: общий сеяный поток партии не
## сдвигается (ловушка «новый потребитель randi() сдвигает лотереи»)
const HOUSE_VARIANTS := ["house", "house2", "house3"]
var _house_rng := RandomNumberGenerator.new()
var _house_last: String = ""

func next_house_variant() -> String:
	var pool: Array = []
	for v in HOUSE_VARIANTS:
		if String(v) != _house_last:
			pool.append(String(v))
	_house_last = String(pool[_house_rng.randi() % pool.size()])
	return _house_last

## ── ДВЕ БАШНИ В МЕНЮ РАБОЧЕГО (ТЗ 07.12.2026, ручка tower_two_kinds) ───────
## Вид башни (TowerTech.KINDS) едет рядом с заказом: кнопка зовёт
## try_worker_build_tower, тот взводит метку на время одного try_worker_build
const _TTechGM := preload("res://scripts/defense/TowerTech.gd")
var _tower_kind_pending: String = ""

func try_worker_build_tower(worker: Node, kind: String, crew: Array = []) -> void:
	_tower_kind_pending = kind
	try_worker_build(worker, "tower", crew)
	_tower_kind_pending = ""

## Цена башни вида kind для стороны (прогрессия башен + надбавка вида)
func tower_kind_cost(f: int, kind: String) -> Dictionary:
	return _TTechGM.kind_cost(build_cost_for(f, "tower"), kind)

func try_worker_build(worker: Node, build_id: String, crew: Array = []) -> void:
	if main == null or worker == null or not is_instance_valid(worker):
		return
	var tkind: String = _tower_kind_pending if build_id == "tower" else ""
	_tower_kind_pending = ""
	if _UCfg.is_house(build_id):
		build_id = next_house_variant()
	var d: Dictionary = worker_buildings().get(build_id, {})
	if d.is_empty():
		return
	# Кузница у фракции одна
	if build_id == "smithy":
		var grp := Constants.building_group(worker.faction)
		for b in get_tree().get_nodes_in_group(grp):
			if b is Smithy:
				if _Opt.build_cap_dim and main != null and main.get("hud") != null \
						and worker.faction == Constants.FACTION_PLAYER:
					_cap_notice(build_cap_hint("smithy"))
				return
		# Заложенная кузница тоже занимает лимит (ТЗ 18.11.2026): раньше
		# вторую площадку можно было заложить, пока первая строится
		if _Opt.build_cap_dim and build_at_cap(worker.faction, "smithy"):
			if main != null and main.get("hud") != null and worker.faction == Constants.FACTION_PLAYER:
				_cap_notice(build_cap_hint("smithy"))
			return
	# Крепостей на игрока не больше CASTLE_MAX_COUNT, цена прогрессивная
	if build_id == "castle" and not castle_allowed(worker.faction):
		if main != null and main.get("hud") != null and worker.faction == Constants.FACTION_PLAYER:
			_cap_notice(build_cap_hint("castle") if _Opt.build_cap_green
				else "Крепостей не больше %d!" % _UCfg.CASTLE_MAX_COUNT)
		return
	# Загонов на игрока не больше SHEEP_PEN_MAX_COUNT (ТЗ 19.09.2026), отказ
	# стоит ДО списания и до режима размещения — как у крепости
	# Ступенчатая разблокировка (ТЗ 30.10.2026): закрытое не строится
	if not build_unlocked(worker.faction, build_id):
		if main != null and main.get("hud") != null and worker.faction == Constants.FACTION_PLAYER:
			main.hud.show_notice(build_unlock_hint(build_id))
		return
	if build_id == "sheep_pen" and not sheep_pen_allowed(worker.faction):
		if main != null and main.get("hud") != null and worker.faction == Constants.FACTION_PLAYER:
			_cap_notice(build_cap_hint("sheep_pen") if _Opt.build_cap_green
				else "Загонов не больше %d!" % _UCfg.SHEEP_PEN_MAX_COUNT)
		return
	var cost: Dictionary = build_cost_for(worker.faction, build_id)
	if tkind != "":
		cost = tower_kind_cost(worker.faction, tkind)
	if not ResourceManager.spend(worker.faction, cost):
		return

	var f: int = worker.faction
	var size: Vector3 = d.get("size", Vector3(3.0, 2.0, 3.0))
	var bname: String = String(d.get("name", "Здание"))
	var btime: float  = d.get("time", 12.0)
	# Артель: заказчик + все выделенные рабочие той же фракции, без дублей
	var team: Array = [worker]
	for c in crew:
		if c == null or not is_instance_valid(c) or c == worker:
			continue
		if not c.has_method("command_build"):
			continue
		if c.faction != f:
			continue
		team.append(c)
	# ── ЗДАНИЕ БЕЗ СТАДИИ СТРОЙКИ (unit_stats_config `instant_build`) ──────
	# Ресурсы уже списаны выше, в момент заказа: постановка отличается только
	# тем, что на карту встаёт ГОТОВАЯ постройка, а не площадка с артелью.
	# Фабрику зовём ТУ ЖЕ, что достраивает обычные здания
	# (ConstructionSite._make_target) — второго списка «id → класс» в проекте
	# быть не должно, забытая там строка означала бы вечный фундамент
	var instant: bool = bool(_UCfg.building_cfg(build_id).get("instant_build", false))
	# Овцеферму игрок строит рабочими, как всё (ТЗ 30.10.2026, ручка pen_construct)
	if build_id == "sheep_pen" and _Opt.pen_construct:
		instant = false
	main.enter_building_placement(cost, size,
		func(pos: Vector3):
			# Очередь Shift (письмо 12): занятый строитель ставит площадку в
			# очередь, свободный идёт сразу
			var queue: bool = Input.is_key_pressed(KEY_SHIFT)
			# Сетевой клиент: закладывает хост (цену списывает он же; здесь
			# склад поправит ближайшее событие хоста)
			if net_cmd("build", {"id": build_id, "pos": pos, "w": team, "queue": queue, "kind": tkind}):
				return
			# ВСЯ артель сразу бежит на стройку (_lay_build)
			var laid: Node = _lay_build(f, build_id, bname, btime, size, instant, pos, team, queue)
			if laid == null:
				return
			if tkind != "":
				laid.set_meta("tower_kind", tkind)
			if not instant and main != null and main.hud != null and is_instance_valid(main.hud):
				main.hud.call_deferred("wpack_order_given"),
		bname, build_id,
		func():
			if tkind != "":
				try_worker_build_tower(worker, tkind, crew)
			else:
				try_worker_build(worker, build_id, crew))

# ─────────────────────────────────────────────────────────────────────────────
# ВОССТАНОВЛЕНИЕ РУИН
#
# ПКМ выделенными рабочими по руине своей постройки — на её месте В ТОТ ЖЕ КАДР
# встаёт стройплощадка того же здания, а руина исчезает. Никакого режима
# размещения с фантомом под курсором: место уже выбрано — оно ровно там, где
# стояло здание, и подтверждать его вторым кликом незачем.
#
# ЦЕНА — ОБЫЧНАЯ ЦЕНА ПОСТРОЙКИ, списывается сразу (то же правило, что и у
# найма, и у закладки нового здания). Скидки за «ремонт» нет намеренно: иначе
# выгодно было бы подставлять свои здания под снос. Не хватило ресурсов —
# площадка не ставится и руина остаётся на месте, вызывающий получает null.
# ─────────────────────────────────────────────────────────────────────────────

## Заменить руину стройплощадкой. Возвращает узел площадки или null.
## ── АВТО-ВОССТАНОВЛЕНИЕ РУДНИКА ИИ / ОРДЫ (спринт 18) ────────────────────
## Таймер на точку: по истечении руина рудника в этой точке снимается, и на
## её месте встаёт рудник прежнего владельца. Руины нет (отстроил рабочий) —
## ничего не делаем. Цены нет: восстановление ИИ идёт мимо склада
var mine_restores: int = 0           # стендам
var mine_restore_pending: int = 0

func schedule_mine_restore(at: Vector3, f: int, sec: float) -> void:
	if main == null:
		return
	mine_restore_pending += 1
	var t := get_tree().create_timer(sec)
	t.timeout.connect(_restore_mine_at.bind(at, f))

func _restore_mine_at(at: Vector3, f: int) -> void:
	mine_restore_pending = maxi(mine_restore_pending - 1, 0)
	if main == null or not is_instance_valid(main):
		return
	var ruin: Node = null
	for r in get_tree().get_nodes_in_group("ruins"):
		if r == null or not is_instance_valid(r):
			continue
		if String(r.get_meta("ruin_building_id", "")) != "mine":
			continue
		if (r as Node3D).global_position.distance_to(at) < 2.0:
			ruin = r
			break
	if ruin == null:
		return
	ruin.get_parent().remove_child(ruin)
	ruin.queue_free()
	var m := Mine.new()
	m.faction = Constants.FACTION_NEUTRAL
	main.world_add(m)
	m.global_position = Vector3(at.x, main.get_terrain_height(at.x, at.z), at.z)
	m.set_owner_faction(f)
	if f == Constants.FACTION_GOBLIN and goblin_mine != null \
			and not is_instance_valid(goblin_mine):
		goblin_mine = m
		if main.get("goblin_ai") != null:
			main.goblin_ai.attach_mine(m)
	mine_restores += 1

func rebuild_ruin(ruin: Node, faction_override: int = -1) -> Node:
	if main == null or ruin == null or not is_instance_valid(ruin):
		return null
	if not ruin.is_in_group("ruins"):
		return null
	var build_id: String = String(ruin.get_meta("ruin_building_id", ""))
	if build_id.is_empty():
		return null
	var f: int = int(ruin.get_meta("ruin_faction", Constants.FACTION_PLAYER))
	# Общая руина (золотой рудник): достаётся тому, кто отстраивает
	if faction_override >= 0 and bool(ruin.get_meta("ruin_any_faction", false)):
		f = faction_override
	var cfg: Dictionary = _UCfg.building_cfg(build_id)
	if cfg.is_empty():
		return null
	if not ResourceManager.spend(f, rebuild_ruin_cost(ruin, f)):
		return null
	var pos: Vector3 = (ruin as Node3D).global_position
	var site: Building = _CSite.new()
	site.faction     = f
	site.target_id   = build_id
	site.target_name = String(cfg.get("name", build_id))
	site.build_time  = _UCfg.building_stat(build_id, "build_time", 12.0)
	site.build_size  = _UCfg.building_size(build_id)
	main.world_add(site)
	site.global_position = pos
	# Метка «площадка отстройки» (ТЗ 15.11.2026, п. 5): по ней клик по
	# следующей руине встаёт в очередь рабочих, а не перебивает эту стройку
	site.set_meta("rebuild_site", true)
	# Руина уходит СРАЗУ: два спрайта на одной клетке читались бы как мусор
	ruin.queue_free()
	return site

## Цена отстройки руины для стороны f (ТЗ 15.11.2026, п. 5): как у НОВОЙ
## постройки этого типа (build_cost_for — прогрессия бараков/башен/домов);
## тип вне панели рабочего (пустая цена у worker_build_cost) — базовая цена
## конфига, иначе такая руина отстраивалась бы даром. Ручка ruin_rebuild_queue
## выключена — прежняя базовая цена building_cost
func rebuild_ruin_cost(ruin: Node, f: int) -> Dictionary:
	var build_id: String = String(ruin.get_meta("ruin_building_id", "")) \
		if ruin != null and is_instance_valid(ruin) else ""
	if build_id.is_empty():
		return {}
	if not _Opt.ruin_rebuild_queue:
		return _UCfg.building_cost(build_id)
	var c: Dictionary = build_cost_for(f, build_id)
	if c.is_empty():
		c = _UCfg.building_cost(build_id)
	return c

func try_build_barracks(castle: Building) -> void:
	if main == null:
		return
	# Цена и габарит — из конфига (BUILDINGS["barracks"]); ЦЕНА ПРОГРЕССИВНАЯ
	# (ТЗ 23.09.2026) и берётся тем же путём, что у панели рабочего — иначе
	# кнопка замка осталась бы дырой в обход всей прогрессии
	var cost := build_cost_for(castle.faction, "barracks")
	if not ResourceManager.spend(castle.faction, cost):
		return
	var f := castle.faction
	main.enter_building_placement(cost, _UCfg.building_size("barracks"),
		func(pos: Vector3):
			if net_cmd("build", {"id": "barracks", "pos": pos, "w": [], "queue": false, "instant": true}):
				return
			var barracks := Barracks.new()
			barracks.faction = f
			main.world_add(barracks)
			barracks.global_position = pos,
		"Бараки", "barracks")



# ── КЭШ СПИСКОВ ГРУПП НА ОДИН ФИЗИЧЕСКИЙ КАДР ────────────────────────────────
# get_tree().get_nodes_in_group() КАЖДЫЙ РАЗ строит новый массив. В свалке
# сотни бойцов за один кадр ищут цель, и каждый заново запрашивал список
# вражеских зданий — сотни аллокаций в кадр на список из трёх домов.
# Внутри одного кадра состав группы не меняется (queue_free отложен), поэтому
# массив можно переиспользовать. Проверки is_instance_valid у вызывающих
# остаются на месте.
var _grp_cache: Dictionary = {}
var _grp_frame: int = -1

# ═════════════════════════════════════════════════════════════════════════════
# СНИМОК ЧУЖИХ ЗДАНИЙ: КООРДИНАТЫ ПЛОСКИМ МАССИВОМ, РАЗ В КАДР
# ═════════════════════════════════════════════════════════════════════════════
# ЗАЧЕМ. Поиск цели (Unit._find_nearest_enemy_in_range) — одно из самых горячих
# мест игры: в большом бою сотня с лишним вызовов в кадр. Каждый из них
# перебирал группы чужих зданий и читал у каждого здания global_position, то
# есть свойство с проверкой и пересборкой мировой матрицы. Координаты при этом
# не меняются ВООБЩЕ: здание стоит там, где его поставили.
#
# Снимок собирается раз в физический кадр на фракцию и отдаётся парой
# «узлы + плоские координаты XZ». Дистанция считается по массиву float, а к
# самому узлу обращаются только у победителя — то есть один раз вместо всех.
#
# ЖИВЁТ РОВНО КАДР, как и кэш групп рядом: постройка может пасть в любой момент,
# и держать снимок дольше означало бы стрелять по руинам
var _bld_snap: Dictionary = {}
var _bld_snap_frame: int = -1

func enemy_buildings_snapshot(faction: int) -> Array:
	var f := Engine.get_physics_frames()
	if f != _bld_snap_frame:
		_bld_snap_frame = f
		_bld_snap.clear()
	var got: Variant = _bld_snap.get(faction)
	if got != null:
		return got as Array
	var nodes: Array = []
	var xz := PackedFloat32Array()
	for b_grp in Constants.enemy_building_groups(faction):
		for node in nodes_in_group_cached(String(b_grp)):
			if not is_instance_valid(node):
				continue
			var p: Vector3 = (node as Node3D).global_position
			nodes.append(node)
			xz.append(p.x)
			xz.append(p.z)
	var row: Array = [nodes, xz]
	_bld_snap[faction] = row
	return row

func nodes_in_group_cached(group_name: String) -> Array:
	# Ключ — и физкадр, и кадр отрисовки: в кадре без шага физики прежний ключ не менялся,
	# и в кэше оставались узлы, освобождённые в конце прошлого кадра (вылет .exe на вызове у freed)
	var f := Engine.get_physics_frames() * 4096 + (Engine.get_process_frames() & 4095)
	if f != _grp_frame:
		_grp_frame = f
		_grp_cache.clear()
	if not _grp_cache.has(group_name):
		_grp_cache[group_name] = get_tree().get_nodes_in_group(group_name)
	return _grp_cache[group_name]

# ГОРЯЧИЕ ПРОКСИ К MAIN. Вызовы идут НАПРЯМУЮ (main.is_water(...)), а не через
# Object.call("имя", ...): call() каждый раз ищет метод по строке и упаковывает
# аргументы в Variant-массив. get_terrain_height/is_water дёргаются несколько
# раз за физический кадр КАЖДЫМ юнитом — на тысяче бойцов это десятки тысяч
# строковых поисков в кадр на ровном месте.
func find_nearest_resource(from_pos: Vector3, res_type: int) -> ResourceNode:
	if main == null:
		return null
	return main.find_nearest_resource(from_pos, res_type)

## Следующая жила ПОБЛИЗОСТИ: своя куча (руда) или соседний ствол (лес).
## null — рядом всё выработано; что делать дальше, решает сам рабочий
## (см. Worker._auto_find_resource): игроку положено встать, ИИ — идти дальше
## radius_scale — во сколько раз шире обычного искать (см. Worker.WIDE_SEARCH_SCALE);
## skip — жила, до которой дойти не удалось, её из поиска исключаем
func find_next_resource_nearby(from_pos: Vector3, res_type: int,
		cluster_id: int = 0, radius_scale: float = 1.0,
		skip: ResourceNode = null, toward: Vector3 = Vector3.INF) -> ResourceNode:
	if main == null:
		return null
	return main.find_next_resource_nearby(from_pos, res_type, cluster_id,
		radius_scale, skip, toward)

## ЯКОРЬ КУЧИ — кусок, который стоит до полной её выработки (MineCluster.anchor).
## Нужен рабочему, чтобы вернуться к работе, когда обычный поиск «рядом» его не
## нашёл: радиус поиска считается от рабочего, а его могло вытолкнуть в сторону
func cluster_anchor(cluster_id: int) -> ResourceNode:
	if main == null or cluster_id <= 0:
		return null
	var info: Dictionary = main.res_clusters.get(cluster_id, {})
	var mine = info.get("mine", null)
	if mine == null or mine.is_empty():
		return null
	return mine.anchor() as ResourceNode

## Ближайший кусок ЛЮБОЙ другой кучи того же типа (рабочие ИИ не застревают)
func find_next_cluster_resource(from_pos: Vector3, res_type: int,
		exclude_cluster: int = 0, avoid: Array = []) -> ResourceNode:
	if main == null:
		return null
	return main.find_next_cluster_resource(from_pos, res_type, exclude_cluster, avoid)

func get_terrain_height(x: float, z: float) -> float:
	if main == null:
		return 0.0
	return main.get_terrain_height(x, z)

## Непроходимая вода: озеро и камни в нём. Юниты обходят его по суше.
func is_water(x: float, z: float) -> bool:
	if main == null:
		return false
	# ВОДА — ПРАВИЛО ПАРТИИ, КАК И ГРАНИЦЫ МИРА (09.09.2026). Стенды снимают
	# границы, когда собирают сцену руками в любой точке поля; река по центру
	# карты обратила бы половину их площадок в воду (qa_panic: отряд на оси
	# русла разлетался по берегам). Снят world_bounds_enabled — снята и вода
	if not world_bounds_enabled:
		return false
	return main.is_water(x, z)

## Разрешённый шаг с обходом озера по берегу (Vector3.ZERO — пути нет)
## Дорога через брод (Main.ford_route). Зовётся ИЗ ПРИКАЗА, а не из кадра:
## игрок щёлкает разы в секунду, и цена перехода границы здесь не при чём
func ford_route(from_p: Vector3, to_p: Vector3, lane_dz: float) -> Array:
	if not water_active or not world_bounds_enabled or main == null:
		return []
	return main.ford_route(from_p, to_p, lane_dz)

func slide_around_water(from: Vector3, step: Vector3) -> Vector3:
	if main == null:
		return step
	return main.slide_around_water(from, step)

# ─────────────────────────────────────────────────────────────────────────────
# СТВОЛЫ ДЕРЕВЬЕВ КАК ПРЕПЯТСТВИЯ
#
# БАГ: юниты шли сквозь деревья насквозь, как призраки. Физические маски в
# проекте намеренно нулевые (см. README — включённые маски давали дрожание на
# грунте), поэтому обход считается так же, как обход озера и чужого строя:
# геометрией, а не физикой.
#
# Регистр — своя РЕДКАЯ сетка ячейками по OBST_CELL метров. Деревьев на карте
# под тысячу, юнитов — тысячи, поэтому перебирать список на каждый шаг нельзя;
# зато шаг короткий, и достаточно посмотреть 3×3 ячейки вокруг новой точки.
#
# Радиус берётся по КОМЛЮ (ResourceNode.TRUNK_RADIUS), а не по спрайту: квад
# дерева пять метров в поперечнике, и обходить его целиком означало бы, что
# лес физически непроходим. Обходят ствол, сквозь крону ходят свободно.
# ─────────────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────────────
# ПУЛ СТРЕЛ (см. шапку у Arrow._life)
#
# Выстрел стоил комплекта из двух узлов, своего QuadMesh, своего ShaderMaterial
# и объекта SceneTreeTimer — и всё это выбрасывалось через секунду полёта. При
# тысячах лучников залпы идут непрерывно, то есть комплект создаётся и гибнет
# сотни раз в секунду.
#
# Отстрелявшая стрела теперь ГАСНЕТ (visible = false, _process off) и ложится
# сюда; следующий выстрел забирает её и переписывает только числа полёта.
# Узел при этом ОСТАЁТСЯ В ДЕРЕВЕ — снятый был бы orphan-узлом и пережил бы
# смену сцены ничьим.
#
# Потолок нужен затем, что пул не должен становиться складом: после одного
# гигантского залпа держать в памяти его пик до конца партии незачем
## ПОТОЛОК СЧИТАЕТСЯ ОТ ЗАЛПА, А НЕ «ЧТОБЫ БЫЛО». Две тысячи лучников при
## кулдауне 4 с и секундном полёте держат в воздухе ~500 стрел разом, плюс
## 160 торчащих: при прежних 512 каждый залп на большом бою упирался в
## потолок, и стрелы шли через queue_free/new — ровно та работа, ради
## которой пул заведён. Узел стрелы теперь голый (картинка в общем
## MultiMesh, этап D3), три тысячи спящих узлов стоят копейки
const ARROW_POOL_MAX := 3000

var _arrow_pool: Array = []
## ── КОСТИ В СВОЁМ ПУЛЕ, И ЭТО НЕ ПРИДИРКА ─────────────────────────────────
## Слот общего MultiMesh стрела берёт ОДИН РАЗ, в _build_visual, и держит его
## всю жизнь узла (см. Arrow._slot_i). Значит, узел навсегда принадлежит своему
## слою: выдай стрелу из общего пула под кость — и кость нарисуется стрелой
var _bone_pool: Array = []

## Выдать стрелу под выстрел. Возвращает узел, уже стоящий в дереве под
## `parent` и взведённый на полёт
## Сколько стрел выпущено за партию. Монотонный, только растёт (см. spawn_arrow)
var arrows_fired: int = 0

## ── ПРИЦЕЛ НЕ ВЫХОДИТ ЗА КАРТУ (ТЗ 25.09.2026, п. 2) ──────────────────────
## Полёт идёт по отрезку старт → прицел, и точка прилёта лежит на нём всегда
## (ядро: XZ = lerp(start, end, t)). Стрелок стоит внутри карты — его держит
## зажим шага, — значит, за кромку стрела уходит ТОЛЬКО когда за кромкой сам
## прицел: упреждение до ARCHER_LEAD_MAX 14 м по бегущему к краю, туча залпа
## по строю, прижатому к бортику, кость гнолла. Зажимаем прицел здесь, в
## одном месте на оба пути (ядро и узел из пула), с запасом ARROW_EDGE_PAD от
## предела шага: торчащая стрела тоже остаётся в поле, а не на границе
## черноты. Дистанция пересчитывается: от неё зависят темп полёта и высота
## дуги. Границы сняты (стенды) — clamp_to_map возвращает точку как есть
const ARROW_EDGE_PAD := 1.0

func _clamp_aim(start: Vector3, end_pos: Vector3) -> Vector3:
	if not world_bounds_enabled or map_lim_x >= 1e8:
		return end_pos
	var lx: float = maxf(map_lim_x - ARROW_EDGE_PAD, 1.0)
	var lz: float = maxf(map_lim_z - ARROW_EDGE_PAD, 1.0)
	var cx: float = clampf(end_pos.x, -lx, lx)
	var cz: float = clampf(end_pos.z, -lz, lz)
	if cx == end_pos.x and cz == end_pos.z:
		return end_pos
	# Стрелок сам снаружи карты (площадка стенда) — не наше дело
	if absf(start.x) > lx or absf(start.z) > lz:
		return end_pos
	arrows_clamped += 1
	# Точку опускаем на грунт: высота прежнего прицела относилась к другой
	# точке поля
	return Vector3(cx, get_terrain_height(cx, cz), cz)

## Сколько прицелов зажато кромкой за партию (стендам)
var arrows_clamped: int = 0

## p_bone — снаряд ГНОЛЛА (кость): свой слой отрисовки и свой пул, всё
## остальное (полёт, попадание, урон, срок) в точности как у стрелы
func spawn_arrow(parent: Node, start: Vector3, end_pos: Vector3, dist: float,
		speed: float, arc_factor: float, dmg: float, who: Node3D,
		p_faction: int, p_bone: bool = false, p_snipe: bool = false) -> Node3D:
	if parent == null or not is_instance_valid(parent):
		return null
	var end_in: Vector3 = _clamp_aim(start, end_pos)
	if end_in != end_pos:
		end_pos = end_in
		dist = maxf(start.distance_to(end_pos), 0.5)
	# СЧЁТЧИК ВЫСТРЕЛОВ, монотонный. Стрелы живут в пуле и не состоят ни в одной
	# группе, поэтому «сколько выстрелов сделано» иначе не спросить: стенд
	# qa_volley считает по нему темп стрельбы отряда (залп — это пачки, обычная
	# стрельба — ровный ручеёк). Один int на выстрел
	arrows_fired += 1
	var a: Node3D = null
	# Пул мог пережить смену сцены: узлы из прошлой партии уже освобождены
	var pool: Array = _bone_pool if p_bone else _arrow_pool
	while not pool.is_empty():
		var cand = pool.pop_back()
		if is_instance_valid(cand):
			a = cand
			break
	var fresh: bool = a == null
	if fresh:
		a = _ArrowScript.new()
		# ВИД РЕШАЕТСЯ ДО _ready(): картинку и слой берёт _build_visual, а он
		# идёт из _ready — поставь признак позже, и кость улетит стрелой
		a.set("bone", p_bone)
	a.set("_start_pos",  start)
	a.set("_end_pos",    end_pos)
	a.set("_dist",       dist)
	a.set("_speed",      speed)
	a.set("_arc_factor", arc_factor)
	a.set("damage",      dmg)
	a.set("shooter",     who)
	a.set("faction",     p_faction)
	# Снайперская: прямая, насмерть по пехоте, в голову (ТЗ 14.09.2026)
	a.set("snipe",       p_snipe)
	if fresh:
		# У свежей взведение делает _ready(), уже после add_child — и ТОЧКА
		# обязана стоять ДО него: launch() пишет слот общего MultiMesh по
		# текущей позиции, и стрела, взведённая в начале координат, один кадр
		# рисовалась в центре карты. Стрелы живут под World с нулевой
		# трансформацией, поэтому локальная точка здесь и есть мировая
		a.position = start
		parent.add_child(a)
	elif a.get_parent() != parent:
		a.get_parent().remove_child(a)
		parent.add_child(a)
	a.global_position = start
	if not fresh:
		a.call("launch")
	return a

# ─────────────────────────────────────────────────────────────────────────────
# СНАРЯД БЕЗ УЗЛА (BigStand-5, этап 3)
#
# Аудит 17.09.2026 (docs/BIGSTAND_2026-09-17.md § 5) назвал цену стрелы
# числом: полёт и картинка давно в ядре и в общем MultiMesh (0.18 мкс на
# стрелу в кадре), а дорого было ДВЕ ГРАНИЦЫ СОБЫТИЯ — запуск (десять set()
# в узел, репарент, три записи слота, два словаря: 50 мкс) и прилёт (событие
# в Godot-массиве с финализатором, core_event узла, play_3d на каждую,
# реестр торчащих O(n): 120-140 мкс). Залп пятисот стрел — это +4.8 мс на
# каждом из двенадцати тиков запуска и +2.6 на каждом из ~25 кадров прилёта.
#
# Теперь выстрел — ОДИН вызов ядра (ProjectileFire): слот слоя берёт ядро из
# своего списка свободных, запись полёта хранит урон, стрелка, цель и флаги.
# Промах ядро втыкает в грунт само и ставит в свой массив торчащих (срок,
# растворение, потолок — один проход StuckTick). Наружу приходят ТОЛЬКО
# решения, которые принимает игра: касание бойца (take_damage — броня, щит,
# ветеранство, тело; формула живёт в одном месте) и посадка у назначенного
# здания. События — packed-массивы, без обёрток. Урон агрегируется ПО ЖЕРТВЕ
# за кадр: броня и щит режут долей, сумма после них равна сумме до, а
# побочные действия take_damage (мораль, ответ на удар, вспышка) идут один
# раз. Звук — один на кадр на категорию: лимиты AudioManager и так пускали
# не больше одного, слышимый результат тот же.
#
# Ручка perf_config.projectile_core = false возвращает прежний путь (узел из
# пула) — для A/B на одной сборке и стендов, испытывающих сам узел Arrow.
# ─────────────────────────────────────────────────────────────────────────────
var _pj_cfg_done: bool = false
## Агрегат попаданий за кадр: строка жертвы → запись (см. _dispatch_projectile_events)
var _pj_hits: Dictionary = {}
var _pj_rows: Array = []
## Промахи, разобранные здесь (жертвы уже нет, здание не приняло) и попадания —
## по группам в клетках SOUND_CELL м: звук один на группу за кадр
const SOUND_CELL := 32.0
var _pj_miss_groups: Dictionary = {}
var _pj_hit_groups: Dictionary = {}
## СТЕНДАМ: журнал попаданий [id полёта, точка, снайперская] — только при
## включённом флаге (в игре ноль)
var pj_hit_log_on: bool = false
var pj_hit_log: Array = []

## Выстрел. Возвращает id полёта ядра (или −1). target — цель-здание (у
## бойца стрела находит жертву сама, сканом сетки); при выключенной ручке —
## прежний узел из пула (spawn_arrow), id тогда 0
func fire_projectile(parent: Node, start: Vector3, end_pos: Vector3, dist: float,
		speed: float, arc_factor: float, dmg: float, who: Node3D, p_faction: int,
		p_bone: bool = false, p_snipe: bool = false, target: Node3D = null) -> int:
	# Прицел за кромкой — к кромке (см. _clamp_aim); spawn_arrow ниже зажимает
	# ещё раз для тех, кто зовёт его напрямую (RoofGarrison), это идемпотентно
	var end_in: Vector3 = _clamp_aim(start, end_pos)
	if end_in != end_pos:
		end_pos = end_in
		dist = maxf(start.distance_to(end_pos), 0.5)
	# Сеть, этап 2: выстрел уходит клиентам картинкой (урон считает хост)
	if net_tap and net != null:
		net.note_shot(start, end_pos, dist, speed, arc_factor, p_faction, p_bone, p_snipe,
			pj_fire and not p_bone)
	if not _Opt.projectile_core:
		var a: Node3D = spawn_arrow(parent, start, end_pos, dist, speed, arc_factor,
			dmg, who, p_faction, p_bone, p_snipe)
		if a == null:
			return -1
		if target != null and target is Building:
			a.set("_hit_node", target)
		return 0
	if parent == null or not is_instance_valid(parent) or dist < 0.001:
		return -1
	var lay = bones_mm if p_bone else arrows_mm
	if pj_fire and not p_bone and _Opt.fire_arrow_fx:
		lay = fire_mm
		fire_arrows_fired += 1
	if not lay.ensure_layer(parent as Node3D):
		return -1
	if not _pj_cfg_done:
		_pj_cfg_done = true
		army.projectile_config(MAX_STUCK_ARROWS, STUCK_ARROW_EVICT_FADE,
			_ArrowScript.STUCK_MIN_DOWN, _ArrowScript.STUCK_EXPOSED, _ArrowScript.STICK_JITTER)
	arrows_fired += 1
	# Фракция едет в старших битах флагов: событию она нужна для «Грозы
	# великанов» (бонус читается по стороне и роду войск стрелка)
	var flags: int = p_faction << 8
	if p_snipe:
		flags |= _Army.PF_SNIPE
	if p_bone:
		flags |= _Army.PF_BONE
	var tgt_id: int = 0
	if target != null and is_instance_valid(target) and target is Building:
		tgt_id = target.get_instance_id()
		flags |= _Army.PF_TARGET
	var who_id: int = 0
	if who != null and is_instance_valid(who):
		who_id = who.get_instance_id()
	var life: float = _ArrowScript.BONE_STUCK_LIFETIME if p_bone else _ArrowScript.STUCK_LIFETIME
	var fade: float = _ArrowScript.BONE_STUCK_FADE if p_bone else _ArrowScript.STUCK_FADE
	var max_age: float = _ArrowScript.BONE_MAX_FLIGHT_SEC if p_bone else _ArrowScript.MAX_FLIGHT_SEC
	var id: int = army.projectile_fire(lay.core_id, start, end_pos, dist * arc_factor,
		speed / dist, p_faction, lay.flight_axis_k(), dmg, who_id, tgt_id, flags,
		lay.quad_length(), life, fade, max_age)
	if id < 0:
		# Слой полон — нарастить на GROW и повторить (раз в 64 выстрела, не чаще)
		lay.grow()
		id = army.projectile_fire(lay.core_id, start, end_pos, dist * arc_factor,
			speed / dist, p_faction, lay.flight_axis_k(), dmg, who_id, tgt_id, flags,
			lay.quad_length(), life, fade, max_age)
	return id

## Живой узел по instance id (стрелок или цель-здание); null — погиб/снесён
func _pj_node(id: int) -> Node:
	if id == 0:
		return null
	var o = instance_from_id(id)
	if o == null or not is_instance_valid(o):
		return null
	var n := o as Node
	if n == null or n.is_queued_for_deletion():
		return null
	return n

## Разбор событий снарядов ядра за кадр: попадания агрегируются по жертве и
## списываются одним take_damage, посадки у зданий — как раньше (урон стене,
## стрела растворяется), недействительная жертва — втыкание в грунт в точке
func _dispatch_projectile_events() -> void:
	_pj_consume(army.take_projectile_events_i(), army.take_projectile_events_f())

## СТЕНДАМ: попадание снаряда ядра в бойца «здесь и сейчас», тем же путём,
## что событие полёта (множители, снайперский one-shot, стрела в тело). Слот
## слоя берётся настоящий — добившая стрела ложится в тело, как в бою
func projectile_hit_now(u: Unit, dmg: float, who: Node3D, p_faction: int, snipe: bool = false) -> void:
	if u == null or not is_instance_valid(u) or u._soa < 0:
		return
	var flags: int = p_faction << 8
	if snipe:
		flags |= _Army.PF_SNIPE
	# Настоящий слот слоя: добившая стрела остаётся в теле, как в бою
	var b: int = -1
	var slot: int = -1
	var par := u.get_parent() as Node3D
	if par != null and arrows_mm.ensure_layer(par):
		b = arrows_mm.core_id
		slot = arrows_mm.acquire()
	var ei := PackedInt64Array([0, 0, u._soa,
		(who.get_instance_id() if who != null and is_instance_valid(who) else 0), 0, flags, b, slot])
	var gp: Vector3 = u.global_position
	var ef := PackedFloat32Array([gp.x, gp.y + 0.8, gp.z, 0.0, -1.0, 0.0, dmg, _ArrowScript.ARROW_LENGTH])
	_pj_consume(ei, ef)

## ── ОГНЕННАЯ СТРЕЛА В ЗЕМЛЕ: ДОГОРАЕТ И ДЫМИТ (ТЗ 07.12.2026 вечер, п. 7,
## ручка fire_arrow_ground) ── стрела и так торчит свой срок (кадр 0 ленты —
## погасшая); у точки входа пару секунд держится язычок пламени и идёт
## тонкий дымок. Всё — экземпляры общих листов GroundFX (кольцевой пул),
## узлов и покадрового счёта нет; не больше FIRE_GROUND_FRAME за физкадр
const FIRE_GROUND_FRAME := 6
var _fire_ground_pf: int = -1
var _fire_ground_n: int = 0
var fire_ground_fx: int = 0            # стендам
func _fire_ground_fx(pos: Vector3) -> void:
	if not _Opt.fire_arrow_ground:
		return
	var pf: int = Engine.get_physics_frames()
	if pf != _fire_ground_pf:
		_fire_ground_pf = pf
		_fire_ground_n = 0
	if _fire_ground_n >= FIRE_GROUND_FRAME:
		return
	var fx = ground_fx()
	if fx == null or not fx.has_method("fire_arrow_ground"):
		return
	_fire_ground_n += 1
	fire_ground_fx += 1
	fx.fire_arrow_ground(Vector3(pos.x, get_terrain_height(pos.x, pos.z), pos.z))

func _pj_consume(ei: PackedInt64Array, ef: PackedFloat32Array) -> void:
	var n: int = ei.size() / 8
	if n == 0:
		return
	var relief: float = _relief_amp_now()
	_pj_hits.clear()
	_pj_rows.clear()
	for k in range(n):
		var i8: int = k * 8
		var fid: int = int(ei[i8])
		var typ: int = int(ei[i8 + 1])
		var flags: int = int(ei[i8 + 5])
		var b: int = int(ei[i8 + 6])
		var slot: int = int(ei[i8 + 7])
		var has_slot: bool = b >= 0 and slot >= 0
		var pos := Vector3(ef[i8], ef[i8 + 1], ef[i8 + 2])
		var axis := Vector3(ef[i8 + 3], ef[i8 + 4], ef[i8 + 5])
		var dmg: float = ef[i8 + 6]
		var length: float = ef[i8 + 7]
		var is_bone: bool = (flags & _Army.PF_BONE) != 0
		var life: float = _ArrowScript.BONE_STUCK_LIFETIME if is_bone else _ArrowScript.STUCK_LIFETIME
		var fade: float = _ArrowScript.BONE_STUCK_FADE if is_bone else _ArrowScript.STUCK_FADE
		if typ == 1:
			# Долетела до назначенного здания — списать урон, стрела на стене
			# не торчит, а растворяется (заказ спринта 15)
			var bld := _pj_node(int(ei[i8 + 4])) as Building
			if bld != null and not bld.is_dead() and dmg > 0.0 \
					and bld.arrow_hits(pos):
				AudioManager.play_3d("bow_impact", pos)
				bld.take_damage(dmg, _pj_node(int(ei[i8 + 3])) as Node3D)
				if has_slot:
					var sid: int = army.projectile_land(b, slot, pos, axis, length, life, fade, relief, fid)
					army.stuck_fade(sid, _GobCfgGM.ARROW_BUILDING_FADE)
			else:
				if has_slot:
					army.projectile_land(b, slot, pos, axis, length, life, fade, relief, fid)
					if b == fire_mm.core_id:
						_fire_ground_fx(pos)
				_sound_group(_pj_miss_groups, pos)
			continue
		var row: int = int(ei[i8 + 2])
		var u: Unit = null
		if row >= 0 and row < _row_units.size():
			var raw = _row_units[row]
			if raw != null and is_instance_valid(raw):
				u = raw as Unit
		var shooter_id: int = int(ei[i8 + 3])
		if u == null or u.is_dead() or u.is_queued_for_deletion() \
				or u.get_instance_id() == shooter_id:
			# Жертвы уже нет — стрела втыкается там, где долетела (как прежний
			# core_event с мёртвой жертвой)
			if has_slot:
				army.projectile_land(b, slot, pos, axis, length, life, fade, relief, fid)
				if b == fire_mm.core_id:
					_fire_ground_fx(pos)
			_sound_group(_pj_miss_groups, pos)
			continue
		var snipe: bool = (flags & _Army.PF_SNIPE) != 0
		if pj_hit_log_on:
			pj_hit_log.append([fid, pos, snipe])
		# ── КРУПНАЯ МИШЕНЬ ЛОВИТ СТРЕЛУ БОЛЬНЕЕ / «ГРОЗА ВЕЛИКАНОВ» ──────
		# Множители — свойство ЦЕЛИ и бонус стрелка по роду войск; считаются
		# на стрелу, суммируются на жертву (все они линейны)
		var d: float = dmg * u.ranged_damage_mult()
		if u.giant_class():
			var sid_shooter: String = "archer"
			var sh := _pj_node(shooter_id) as Unit
			if sh != null:
				sid_shooter = sh.stat_id
			d *= 1.0 + unit_bonus(flags >> 8, sid_shooter, "bonus_giant")
		var rec = _pj_hits.get(row)
		if rec == null:
			# [жертва, урон, попаданий, снайперских, стрелок, слоты [b, slot, ось]…, точка, слот-в-тело]
			rec = [u, 0.0, 0, 0, shooter_id, [], pos, -1]
			_pj_hits[row] = rec
			_pj_rows.append(row)
		rec[1] = float(rec[1]) + d
		rec[2] = int(rec[2]) + 1
		var slots: Array = rec[5]
		if snipe:
			rec[3] = int(rec[3]) + 1
			# Снайперская стрела — та, что остаётся в теле (в голове)
			if int(rec[7]) < 0 or not bool(slots[int(rec[7])][3]):
				rec[7] = slots.size()
		elif int(rec[7]) < 0:
			rec[7] = slots.size()
		slots.append([b, slot, axis, snipe, length])
	if _pj_rows.is_empty():
		return
	# ── СПИСАНИЕ: ОДИН take_damage НА ЖЕРТВУ ЗА КАДР ──────────────────────
	for row2 in _pj_rows:
		var rec2: Array = _pj_hits[row2]
		var u2: Unit = rec2[0]
		var d2: float = float(rec2[1])
		var snipe_n: int = int(rec2[3])
		# ── СНАЙПЕРСКАЯ: ПО ПЕХОТЕ НАСМЕРТЬ (ТЗ 14.09.2026) ──────────────
		if snipe_n > 0 and u2.snipe_one_shot():
			d2 = maxf(d2, u2.max_health * 1000.0 + 1000.0)
		_ArrowScript.strikes += int(rec2[2])
		_ArrowScript.snipe_strikes += snipe_n
		_sound_group(_pj_hit_groups, rec2[6])
		var who: Node3D = _pj_node(int(rec2[4])) as Node3D
		u2.take_damage(d2, who)
		var slots2: Array = rec2[5]
		var keep_i: int = int(rec2[7])
		var kept: bool = false
		# ── СТРЕЛА, УБИВШАЯ БОЙЦА, ОСТАЁТСЯ В ТЕЛЕ (одна — MAX_ARROWS_PER_CORPSE)
		if keep_i >= 0 and is_instance_valid(u2) and u2.is_dead() \
				and int(slots2[keep_i][1]) >= 0:
			var ks: Array = slots2[keep_i]
			var kb: int = int(ks[0])
			var kslot: int = int(ks[1])
			var kaxis: Vector3 = ks[2]
			var ksnipe: bool = bool(ks[3])
			var klen: float = float(ks[4])
			if ksnipe:
				# В голову павшего: у бойца точку знает тело (head = true), у
				# тролля — сам тролль
				var hs: Vector3 = u2.snipe_head_spot()
				if hs.x != INF:
					army.projectile_stick(kb, kslot, hs, kaxis, klen, false,
						_ArrowScript.STUCK_LIFETIME, _ArrowScript.STUCK_FADE)
					_ArrowScript.snipe_head_pins += 1
					kept = true
			if not kept:
				var body = u2.corpse_ref()
				if body != null and corpses.stick_arrows(body, kb, kaxis, ksnipe, kslot, klen):
					kept = true
					if ksnipe:
						_ArrowScript.snipe_head_pins += 1
		for si in range(slots2.size()):
			if kept and si == keep_i:
				continue
			var ds: Array = slots2[si]
			if int(ds[1]) >= 0:
				army.projectile_drop(int(ds[0]), int(ds[1]))
	# ПОПАДАНИЕ В ЖИВОГО — глухой удар в тело, один на группу попаданий в
	# клетке за кадр, в её центре тяжести: залп с 20 м приходит оттуда, куда
	# прилетел, а две перестрелки на разных концах карты звучат каждая у себя
	_play_groups("bow_impact", _pj_hit_groups)
	_pj_hits.clear()
	_pj_rows.clear()

## СТЕНДАМ: торчащие снаряды ядра словарями {id, bone, pos, axis, corpse}.
## Точка и ось читаются из слота слоя (rb_slot) — снаряд без узла живёт только
## там. Legacy-узлы (_stuck_arrows) сюда не входят — их стенды читают узлами
func stuck_arrow_records() -> Array:
	var out: Array = []
	var lst: PackedInt32Array = army.stuck_list()
	var n: int = lst.size() / 5
	for k in range(n):
		var b: int = lst[k * 5 + 1]
		var slot: PackedFloat32Array = army.rb_slot(b, lst[k * 5 + 2])
		if slot.size() < 16:
			continue
		out.append({
			"id": lst[k * 5], "bone": b == bones_mm.core_id,
			"pos": Vector3(slot[3], slot[7], slot[11]),
			"axis": Vector3(slot[12] * 2.0 - 1.0, slot[13] * 2.0 - 1.0, slot[14] * 2.0 - 1.0),
			"fade": slot[15], "corpse": lst[k * 5 + 3] == 1, "src": lst[k * 5 + 4],
		})
	return out

## СТЕНДАМ: полёты ядра словарями {id, bone, pos, axis, start, end, t, legacy}
func flight_records() -> Array:
	var out: Array = []
	var lst: PackedInt32Array = army.flight_list()
	var n: int = lst.size() / 4
	for k in range(n):
		var id: int = lst[k * 4]
		var b: int = lst[k * 4 + 1]
		var slot: PackedFloat32Array = army.rb_slot(b, lst[k * 4 + 2])
		var info: PackedFloat32Array = army.flight_info(id)
		if slot.size() < 16 or info.size() < 11:
			continue
		var st := Vector3(info[0], info[1], info[2])
		var en := Vector3(info[3], info[4], info[5])
		out.append({
			"id": id, "bone": b == bones_mm.core_id,
			"pos": Vector3(slot[3], slot[7], slot[11]),
			"axis": Vector3(slot[12] * 2.0 - 1.0, slot[13] * 2.0 - 1.0, slot[14] * 2.0 - 1.0),
			"start": st, "end": en, "t": info[6],
			"arc": info[8], "speed": info[9] * st.distance_to(en), "damage": info[10],
			"shooter": _pj_node(army.flight_shooter(id)),
			"legacy": (lst[k * 4 + 3] & 1) != 0,
			"snipe": (lst[k * 4 + 3] & _Army.PF_SNIPE) != 0,
		})
	return out

## СТЕНДАМ: точка торчащей стрелы ядра по id (Vector3.INF — нет такой)
func stuck_arrow_pos(id: int) -> Vector3:
	var lst: PackedInt32Array = army.stuck_list()
	var n: int = lst.size() / 5
	for k in range(n):
		if lst[k * 5] != id:
			continue
		var slot: PackedFloat32Array = army.rb_slot(lst[k * 5 + 1], lst[k * 5 + 2])
		if slot.size() < 16:
			return Vector3.INF
		return Vector3(slot[3], slot[7], slot[11])
	return Vector3.INF

## СТЕНДАМ: снять с поля все торчащие снаряды (ядра и legacy-узлы)
func clear_stuck_arrows() -> void:
	var lst: PackedInt32Array = army.stuck_list()
	var n: int = lst.size() / 5
	for k in range(n):
		army.stuck_remove(lst[k * 5])
	for a in _stuck_arrows.duplicate():
		if a != null and is_instance_valid(a) and a.has_method("despawn_now"):
			a.despawn_now()

## Точка — в группу своей клетки (ключ — целые координаты клетки)
func _sound_group(groups: Dictionary, p: Vector3) -> void:
	var key := Vector2i(int(floor(p.x / SOUND_CELL)), int(floor(p.z / SOUND_CELL)))
	var g: Variant = groups.get(key)
	if g == null:
		groups[key] = [1, p]
	else:
		g[0] = int(g[0]) + 1
		g[1] = (g[1] as Vector3) + p

## Один звук на группу — в её центре тяжести; словарь очищается
func _play_groups(cat: String, groups: Dictionary) -> void:
	if groups.is_empty():
		return
	for key in groups:
		var g: Array = groups[key]
		AudioManager.play_3d(cat, (g[1] as Vector3) / float(int(g[0])))
	groups.clear()

## Звук промахов за кадр: сухой удар мимо цели, тише попадания (см. SFX_LIMITS).
## Группы ядра (промахи полёта) плюс группы, разобранные здесь
func _projectile_miss_sound() -> void:
	var ms: PackedFloat32Array = army.take_miss_sound()
	var n: int = ms.size() / 4
	for i in range(n):
		var key := Vector2i(int(floor(ms[i * 4 + 1] / SOUND_CELL)), int(floor(ms[i * 4 + 3] / SOUND_CELL)))
		var c := Vector3(ms[i * 4 + 1], ms[i * 4 + 2], ms[i * 4 + 3])
		var g: Variant = _pj_miss_groups.get(key)
		if g == null:
			_pj_miss_groups[key] = [int(ms[i * 4]), c * ms[i * 4]]
		else:
			g[0] = int(g[0]) + int(ms[i * 4])
			g[1] = (g[1] as Vector3) + c * ms[i * 4]
	_play_groups("bow_block", _pj_miss_groups)

# ─────────────────────────────────────────────────────────────────────────────
# ПОТОЛОК ЧИСЛА ТОРЧАЩИХ СТРЕЛ
#
# Здесь ЖЕ раньше жила spawn_stuck_arrow — «рождение декоративной стрелы, уже
# воткнувшейся»: тела, добитые залпом, добирали ею вторую и третью стрелу.
# Её убрали вместе с самим правилом (см. CorpseRenderer.MAX_ARROWS_PER_CORPSE),
# и по той же причине, по которой заведён этот потолок.
#
# ПОЧЕМУ ПОТОЛОК ВООБЩЕ НУЖЕН. Стрела — это УЗЕЛ со своим QuadMesh и своим
# ShaderMaterial, то есть отдельный вызов отрисовки; общего MultiMesh у стрел
# нет (ось у каждой своя, а квад разворачивает вокруг неё шейдер). Считаем:
# кулдаун лучника 4 с, промахом кончается больше половины выстрелов, торчит
# промах STUCK_LIFETIME = 45 с. Значит поле копит примерно N·45/8 торчащих
# стрел на N стрелков — на трёхстах лучниках это под две тысячи вызовов
# отрисовки, лежащих на лугу. Ровно это и роняло кадр в затяжной перестрелке.
#
# ПОЧЕМУ ПОТОЛОК, А НЕ КОРОТКИЙ СРОК. Сорок пять секунд — заказ владельца:
# место обстрела обязано читаться щетиной стрел ещё долго после того, как бой
# ушёл дальше. Срок мы не трогаем; ограничиваем ЧИСЛО. Пока стрел меньше
# потолка, картина ровно та, что заказана; когда больше — самые старые
# истаивают, и щетина остаётся там, где стреляют СЕЙЧАС.
#
# ПРОТИВ ПОТОЛКА СЧИТАЮТСЯ ТОЛЬКО НЕГАСНУЩИЕ. Догорающая остаётся в списке до
# конца растворения, и учёт по всей длине давал бы лавину: каждая новая стрела
# видела бы перебор и отправляла гаснуть ещё одну. Эту самую ошибку стенд
# qa_corpse уже ловил на телах (см. CorpseRenderer.spawn)
const MAX_STUCK_ARROWS := 160
## Насколько быстро истаивает вытесненная потолком. Заметно короче обычного
## растворения (Arrow.STUCK_FADE = 4 с): пока она гаснет, её место считается
## освободившимся, и на длинном растворении поле успевало бы уходить за
## потолок на весь залп
const STUCK_ARROW_EVICT_FADE := 0.6

var _stuck_arrows: Array = []

## Стрела воткнулась (в грунт или в тело) — взять её на учёт и, если поле
## переполнено, отправить догорать самые старые
func note_stuck_arrow(a: Node3D) -> void:
	if a == null or not is_instance_valid(a):
		return
	_stuck_arrows.append(a)
	if _stuck_arrows.size() <= MAX_STUCK_ARROWS:
		return
	# Проход от самых старых. Мусорные записи (узел освобождён мимо пула —
	# смена сцены, стенд) вычищаются здесь же: без этого список рос бы вечно и
	# потолок начал бы гасить живые стрелы вместо давно исчезнувших
	var keep: Array = []
	var over: int = _stuck_arrows.size() - MAX_STUCK_ARROWS
	for old in _stuck_arrows:
		if old == null or not is_instance_valid(old):
			over -= 1
			continue
		if over > 0:
			over -= 1
			# Догорающая место уже освобождает — второй раз её не трогаем
			if not old.is_fading():
				old.fade_out_in(STUCK_ARROW_EVICT_FADE)
		keep.append(old)
	_stuck_arrows = keep

## Стрела ушла с поля (догорела, вытеснена, вернулась в пул)
func forget_stuck_arrow(a: Node3D) -> void:
	if _stuck_arrows.is_empty():
		return
	_stuck_arrows.erase(a)

## ── СРОК ТОРЧАЩИХ СТРЕЛ СЧИТАЕТ ОДИН ОБХОД, А НЕ СТО ШЕСТЬДЕСЯТ УЗЛОВ ──────
## Каждая воткнувшаяся стрела держала СВОЙ `_process` ради одного сложения
## float — до MAX_STUCK_ARROWS нотификаций движка в кадр на чистую декорацию.
## Реестр торчащих здесь уже есть (он держит потолок), и обойти его циклом
## дешевле, чем сто шестьдесят раз войти в GDScript из движка. Тот же приём и
## та же причина, что у тел павших: декорация не заводит своего тика.
##
## ОБХОД ИДЁТ С КОНЦА. Истёкшая стрела уходит в пул сама (`Arrow._despawn`), а
## тот зовёт `forget_stuck_arrow`, то есть ПРАВИТ ЭТОТ ЖЕ МАССИВ прямо посреди
## цикла. При счёте сверху вниз удаление сдвигает только то, что уже пройдено.
##
## Живёт в `_process`, а не в физике: здесь считается растворение, то есть
## КАРТИНКА, и на паузе стрелы обязаны стоять — ровно так же вёл себя их
## собственный `_process` до переезда
func _sweep_stuck_arrows(delta: float) -> void:
	var i: int = _stuck_arrows.size() - 1
	while i >= 0:
		var a = _stuck_arrows[i]
		if a == null or not is_instance_valid(a):
			_stuck_arrows.remove_at(i)
		else:
			a.tick_stuck(delta)
		i -= 1

## Сколько стрел торчит на поле прямо сейчас (стенды): legacy-узлы плюс
## записи ядра (снаряды без узла, этап 3)
func stuck_arrow_count() -> int:
	return _stuck_arrows.size() + army.stuck_count()

## Принять погасшую стрелу обратно (зовёт Arrow._despawn).
## Кость возвращается в СВОЙ пул: слот слоя отрисовки у узла пожизненный
func recycle_arrow(a: Node3D) -> void:
	var pool: Array = _bone_pool if bool(a.get("bone")) else _arrow_pool
	if pool.size() >= ARROW_POOL_MAX:
		a.queue_free()
		return
	pool.append(a)

## Новая партия: узлы прошлой сцены уже недействительны
func clear_arrow_pool() -> void:
	for a in _arrow_pool:
		if is_instance_valid(a):
			a.queue_free()
	_arrow_pool.clear()
	for b in _bone_pool:
		if is_instance_valid(b):
			b.queue_free()
	_bone_pool.clear()
	# Реестр торчащих держит узлы прошлой сцены — та же оговорка, что у пула
	_stuck_arrows.clear()
	# Записи ядра (полёты и торчащие без узла) — тоже прошлой сцены
	army.projectiles_reset()
	_pj_cfg_done = false

## Сколько стрел лежит наготове (стенды)
func arrow_pool_size() -> int:
	return _arrow_pool.size()

## Сколько костей лежит наготове (стенды)
func bone_pool_size() -> int:
	return _bone_pool.size()

# ═══════════════════════════════════════════════════════════════════════════
# РЕЕСТР СТВОЛОВ ПЕРЕЕХАЛ В СОЛВЕР (csharp/ArmyCore.cs)
# ═══════════════════════════════════════════════════════════════════════════
# Здесь лежала своя редкая сетка ячейками по 4 м со словарём Vector2i → Array.
# Она переехала к колонкам по одной причине: trunk_block был ПОСЛЕДНИМ вызовом
# наружу, остававшимся ВНУТРИ шага бойца. Пока он жил тут, пакетный проход на
# каждого идущего бойца прыгал из C# обратно в GDScript — то есть платил за
# переход границы ровно там, где мы её и убирали.
#
# Имена и сигнатуры сохранены: ResourceNode, Main и стенды зовут их как раньше.
## ── ЛЕС-СТЕНА (ТЗ 24.09.2026, п. 13) ──────────────────────────────────────
## Дерево стены — круг в маске скал ядра (непроходимо для шага и A*). Посадка
## идёт ПОСЛЕ сборки сетки навигации (refresh_map_bounds раньше леса), поэтому
## сетка пересобирается один раз в ближайшем физкадре, а не на каждое дерево.
## Вырубка снимает круг и чистит кэши дорог сразу
var _forest_nav_dirty: bool = false
func forest_wall_add(pos: Vector3, radius: float) -> void:
	army.forest_add(pos.x, pos.z, radius)
	_forest_nav_dirty = true

func forest_wall_remove(pos: Vector3) -> void:
	army.forest_remove(pos.x, pos.z)
	_nav_cache.clear()
	_squad_route_cache.clear()
	# ВЫРУБКА ОБЯЗАНА ДОЙТИ ДО A* (ТЗ 29.09.2026, третье письмо, п. 1): маска
	# шага круг снимала, а сетка A* строилась из неё только при посадке —
	# просека оставалась «стеной» для маршрутов, и отряд у вырубленного места
	# стоял с приказом без дороги (qa_building_navigation C, отряд 4).
	# Пересборка отложенная и не чаще FOREST_NAV_MIN_MS: рубят кромку кучей
	_forest_nav_dirty = true

const FOREST_NAV_MIN_MS := 1500
var _forest_nav_next_ms: int = 0
var forest_nav_rebuilds: int = 0
func _forest_nav_rebuild() -> void:
	_forest_nav_dirty = false
	_forest_nav_next_ms = Unit.game_ms() + FOREST_NAV_MIN_MS
	forest_nav_rebuilds += 1
	if army == null or main == null or not bool(main.CLIFFS_ENABLED):
		return
	nav_cells_blocked = army.build_nav_grid(NAV_CELL)
	cliff_cells = maxi(cliff_cells, army.forest_cells())
	_nav_cache.clear()
	_squad_route_cache.clear()

func register_trunk(pos: Vector3, radius: float) -> void:
	army.register_trunk(pos, radius)

func unregister_trunk(pos: Vector3) -> void:
	army.unregister_trunk(pos)

func clear_trunks() -> void:
	army.clear_trunks()

## Сколько стволов на учёте (для стендов)
func trunk_count() -> int:
	return army.trunk_count()

## Наталкивается ли точка на ствол. Возвращает вектор ОТ центра ствола к точке,
## длиной в глубину проникновения; Vector3.ZERO — путь свободен
func trunk_block(x: float, z: float, body_r: float) -> Vector3:
	return army.trunk_block(x, z, body_r)

## Есть ли хоть один ствол в радиусе. Грубый ответ для коридора отряда
func trunk_near(x: float, z: float, radius: float) -> bool:
	return army.trunk_near(x, z, radius)

# ── ФУНДАМЕНТЫ ПОСТРОЕК (ТЗ 19.09.2026 «коллизии зданий») ──────────────────
# Постройка сама регистрирует свои круги (Building._sync_obstacle) и снимает
# их, уходя из дерева. Смена реестра рвёт кэши маршрутов: путь, посчитанный
# сквозь пустое место, после закладки площадки ведёт в стену
## На карте стоят непроходимые стены крепости (scripts/fort/FortProps.gd): их
## круги судят и там, где для зданий ручка building_obstacles выключена
var fort_solid: bool = false

## ── ПЕЧАТИ КРЕПОСТИ (ТЗ 22.12.2026) ─ задел под уникальный ресурс ───────────
## Цитадель даёт владельцу печать за каждую минуту удержания. Тратить их пока
## не на что: будущие заказы читают fort_seal_count / сигнал, сейв — meta.fort_seals
signal fort_seal_gained(faction, total)
var fort_seals: Dictionary = {}

func fort_seal_count(f: int) -> int:
	return int(fort_seals.get(f, 0))

func add_fort_seal(f: int, n: int = 1) -> void:
	fort_seals[f] = fort_seal_count(f) + n
	fort_seal_gained.emit(f, fort_seals[f])

func register_building_obstacle(id: int, flat: PackedFloat32Array) -> void:
	army.register_obstacle(id, flat)
	_nav_caches_drop()

func unregister_building_obstacle(id: int) -> void:
	army.unregister_obstacle(id)
	_nav_caches_drop()

func _nav_caches_drop() -> void:
	_nav_cache.clear()
	_nav_cache_x.clear()
	_squad_route_cache.clear()

func bld_block(x: float, z: float, body_r: float) -> Vector3:
	return army.bld_block(x, z, body_r)

func bld_depth(x: float, z: float, body_r: float) -> float:
	return army.bld_depth(x, z, body_r)

func obstacle_count() -> int:
	return army.obstacle_count()

## Точка приказа, вынесенная на сушу. Приказ, пришедший в озеро (клик по воде,
## точка сбора ИИ у берега), иначе недостижим: юнит упирается в кромку, а
## дистанция до цели никогда не падает ниже порога прибытия — отряд «висит»
func land_target(pos: Vector3) -> Vector3:
	if main == null:
		return pos
	# СНАЧАЛА ГРАНИЦА МИРА: приказ за край карты недостижим так же, как приказ
	# в воду — юнит упрётся в стену, а дистанция до цели не упадёт ниже порога
	# прибытия, и отряд «повиснет»
	var c: Vector2 = clamp_to_map(pos.x, pos.z)
	if not is_water(c.x, c.y):
		# Приказ на скалу недостижим так же, как в воду (спринт 18).
		# Проходимого в радиусе поиска нет — приказ остаётся в своей точке
		# (явно: прежде поиск молча отдавал её же); промах — в телеметрии
		var q: Vector2 = nearest_passable(c.x, c.y, INF, INF, NP_WHO_LAND)
		if not q.is_finite():
			q = c
		return Vector3(q.x, main.get_terrain_height(q.x, q.y), q.y)
	var p: Vector2 = main.nearest_land(c.x, c.y)
	var p2: Vector2 = nearest_passable(p.x, p.y, INF, INF, NP_WHO_LAND)
	if not p2.is_finite():
		p2 = p
	return Vector3(p2.x, main.get_terrain_height(p2.x, p2.y), p2.y)

## ВЫКЛЮЧАТЕЛЬ ГРАНИЦ МИРА. В игре всегда true. Снимают его ТОЛЬКО стенды:
## им нужна «чистая комната» далеко за картой, где ни ИИ, ни лес, ни чужие
## отряды не мешают замеру. С включённой границей такая площадка схлопывалась
## бы в угол карты, и все юниты стенда сваливались в кучу.
var world_bounds_enabled: bool = true

## ПРЕДЕЛЫ КАРТЫ, СНЯТЫЕ ОДИН РАЗ. Раньше каждый вызов уходил в main.clamp_to_map(),
## то есть на КАЖДЫЙ шаг КАЖДОГО бойца приходился лишний межобъектный вызов с
## чтением четырёх констант. Замер (qa_world2, раздел F): 2.24 мкс на бойца в
## кадр, +14.6% к кадру на 1000 бойцов — при цели в 10 000 это 22 мс, то есть
## весь бюджет кадра. Теперь пределы лежат готовыми числами, и зажим сводится
## к двум clampf.
## ПОЛЯ ОТКРЫТЫЕ: горячий путь (Unit._move_blocked) зажимает точку сам, двумя
## clampf по этим числам, без вызова clamp_to_map — ровно та же экономия
## межобъектного вызова, что и раньше на main.clamp_to_map
var map_lim_x: float = 1e9
var map_lim_z: float = 1e9

## ЕСТЬ ЛИ НА КАРТЕ ВОДА ВООБЩЕ (Main.LAKE_ENABLED). Озеро сейчас отключено, и
## каждый шаг каждого бойца делал ДВА межобъектных вызова (GameManager.is_water
## → main.is_water) ради ответа «нет» по константе. Флаг снимается один раз при
## постройке мира; до этого он true, то есть поведение прежнее
var water_active: bool = true

## ── ТОЧКА ОБЗОРА ДЛЯ ОТСЕЧЕНИЯ ДАЛЬНИХ СПРАЙТОВ ─────────────────────────────
## Фокус камеры обновляется РАЗ В КАДР одним местом, а не спрашивается каждым
## бойцом: обращение к камере через дерево из горячего пути — это тысячи
## лишних поисков узла в секунду
var _view_x: float = 0.0
var _view_z: float = 0.0
var _view_r2: float = 1e18

## ── РАДИУС «ВИДНО» ОБЯЗАН СЛЕДОВАТЬ ЗА ЗУМОМ ────────────────────────────────
## Здесь стоял ОДИН радиус на все случаи — `lod_radius`, девяносто метров от
## точки фокуса. Пока камера подведена близко, это честно. Но отдалённая
## ортокамера показывает на земле полосу в две-три сотни метров, и всё, что
## дальше девяноста от центра экрана, считалось «невидимым», оставаясь при
## этом НА ЭКРАНЕ. Такому бойцу переставали считать позу, кадр ленты и — что
## хуже — перенос его слота в общий буфер. Отсюда все три жалобы разом:
## «пехота едет с замершими ногами», «рабочие рубят без анимации» и «жёлтые
## кольца отстают от бойцов» (кольцо-то берёт нарисованную точку, которую
## сглаживание честно двигает каждый кадр, а сам спрайт стоит).
##
## Теперь радиус — это МАКСИМУМ из настроечного и фактически видимой на земле
## полосы, которую сообщает камера. Экономия LOD остаётся там, где ей и место:
## за краем экрана
## Радиус видимой земли, метры. Тот самый, по которому живёт LOD; им же
## пользуется звук марша, чтобы его слышимость не отставала от зума
func view_radius() -> float:
	return sqrt(_view_r2) if _view_r2 < INF else 0.0

## Доля зума камеры: 0 — вплотную (min_height), 1 — предел отдаления.
## Докладывает RTSCamera раз в кадр; читает окно марша (AudioManager)
var _view_zoom: float = 0.0
var _view_reported: bool = false

func view_zoom() -> float:
	return _view_zoom

## Точка фокуса камеры — центр экрана на земле
func view_point() -> Vector3:
	return Vector3(_view_x, 0.0, _view_z)

## Докладывала ли камера о себе хоть раз (стенды без сцены — нет)
func has_view_point() -> bool:
	return _view_reported

func update_view_point(pos: Vector3, ground_radius: float = 0.0,
		zoom_t: float = -1.0) -> void:
	_view_x = pos.x
	_view_z = pos.z
	var r: float = maxf(_Opt.lod_radius, ground_radius)
	_view_r2 = r * r
	if zoom_t >= 0.0:
		_view_zoom = clampf(zoom_t, 0.0, 1.0)
	_view_reported = true

## ── ОСИ КАМЕРЫ, СНЯТЫЕ РАЗ В КАДР ───────────────────────────────────────────
## Спрайты — билборды, поэтому «влево/вправо» и выбор ракурса из 8 секторов
## считаются не в мировых осях, а ОТНОСИТЕЛЬНО КАМЕРЫ. Раньше каждый боец
## доставал камеру сам: `get_viewport().get_camera_3d()` — это поиск вьюпорта
## по дереву плюс обращение к движку, и делалось это ДВАЖДЫ за кадр на бойца
## (Unit._update_sprite_flip и Spearman._screen_angle). На 1200 моделях —
## под две с половиной тысячи поисков узла в каждом кадре на ровном месте.
##
## Теперь оси снимаются ОДИН раз за кадр и раздаются готовыми векторами.
## Обновление ленивое (по номеру кадра), поэтому стенды и сцены без RTSCamera
## работают без единой правки: первый спросивший в кадре и обновит кэш.
var _cam_right: Vector3 = Vector3.RIGHT
## Сколько раз ось экрана менялась (этап E3, событийная поза)
var _cam_epoch: int = 0
var _cam_fwd:   Vector3 = Vector3.FORWARD
var _cam_ok:    bool    = false
var _cam_frame: int     = -1

func _refresh_camera_axes() -> void:
	var f := Engine.get_process_frames()
	if f == _cam_frame:
		return
	_cam_frame = f
	var tree := get_tree()
	var cam: Camera3D = null
	if tree != null:
		var vp := tree.root.get_viewport()
		if vp != null:
			cam = vp.get_camera_3d()
	if cam == null:
		_cam_ok = false
		return
	var b := cam.global_transform.basis
	var right := Vector3(b.x.x, 0.0, b.x.z)
	var fwd   := Vector3(-b.z.x, 0.0, -b.z.z)   # куда смотрит камера, по XZ
	if right.length_squared() < 1e-6 or fwd.length_squared() < 1e-6:
		_cam_ok = false
		return
	var nr: Vector3 = right.normalized()
	# Ракурс сменился — поза всех бойцов устарела (зеркало и направленные
	# листы считаются от оси экрана). Эпоху читает Unit.tick_visual
	if (nr - _cam_right).length_squared() > 1.0e-6:
		_cam_epoch += 1
	_cam_right = nr
	_cam_fwd   = fwd.normalized()
	_cam_ok    = true

## Камера найдена и её оси годны к употреблению
func camera_axes_valid() -> bool:
	_refresh_camera_axes()
	return _cam_ok

## Ось «вправо по экрану» в плоскости XZ (единичная)
func camera_right() -> Vector3:
	_refresh_camera_axes()
	return _cam_right

## Ось «от зрителя вглубь» в плоскости XZ (единичная)
func camera_forward() -> Vector3:
	_refresh_camera_axes()
	return _cam_fwd

## ── ТУМБЛЕР ПОЛОСОК ЗДОРОВЬЯ (ALT) ──────────────────────────────────────────
## По умолчанию полоска появляется над бойцом только когда он ранен: у целого
## отряда на марше лишних узлов нет, и это заметная экономия на 1200 моделях.
## Игроку, однако, регулярно нужен полный срез — кто на исходе, куда бить.
##
## Alt переключает ГЛОБАЛЬНЫЙ флаг: пока он поднят, полоски висят у ВСЕХ живых
## юнитов и построек, включая целых. Флаг хранится здесь, а не в HUD, потому
## что читать его должен каждый вновь заспавненный боец в своём _ready() —
## иначе подкрепление выходило бы из ворот без полосок, пока его не ранят.
var hp_bars_forced: bool = false

## Кто-то переключил тумблер. HUD слушает, чтобы подсветить подсказку
signal hp_bars_toggled(shown: bool)

## Переключить и разослать. Возвращает НОВОЕ состояние флага
func toggle_hp_bars() -> bool:
	set_hp_bars_forced(not hp_bars_forced)
	return hp_bars_forced

func set_hp_bars_forced(value: bool) -> void:
	if hp_bars_forced == value:
		return
	hp_bars_forced = value
	_refresh_all_hp_bars()
	hp_bars_toggled.emit(hp_bars_forced)

## Разовый проход по всем живым сущностям. Дорого, но случается только в момент
## нажатия Alt — в горячем пути кадра этого нет
func _refresh_all_hp_bars() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for g in ["all_units", "all_buildings"]:
		for n in tree.get_nodes_in_group(g):
			if is_instance_valid(n) and n.has_method("refresh_hp_bar"):
				n.refresh_hp_bar()

## Рядом ли точка с тем, куда смотрит игрок. Сравнение КВАДРАТОВ — без корня
func near_view(pos: Vector3) -> bool:
	var dx: float = pos.x - _view_x
	var dz: float = pos.z - _view_z
	return dx * dx + dz * dz <= _view_r2

## ── ОГОНЬ ПО ОТРЯДУ, А НЕ ПО ПИКСЕЛЮ ────────────────────────────────────────
## Игрок кликает по ОДНОЙ модели, но воюют отряды. Здесь клик разворачивается
## в цель для конкретного стрелка: из отряда жертвы берётся боец, по которому
## УЖЕ бьёт меньше всех, а при равенстве — ближайший к стрелку.
##
## Зачем: без этого сорок лучников выпускали залп в одну модель, тридцать пять
## стрел уходили в уже мёртвого, а остальной вражеский отряд стоял целым.
## Штраф за плотность (CROWD_PENALTY) тот же, что в обычном поиске цели, —
## поведение отряда остаётся узнаваемым.
func squad_pick_member(target_squad: int, from_pos: Vector3, fallback: Node3D) -> Node3D:
	if target_squad == 0 or not squads.has(target_squad):
		return fallback
	if _Opt.squad_pick_core and army != null:
		# Один обход строк отряда в ядре; нет строки (отряд без ядра, все пали) —
		# прежний путь ниже (он же распускает опустевший отряд)
		var pk: int = army.squad_pick(target_squad, from_pos.x, from_pos.z, Unit.CROWD_PENALTY)
		var pr: int = (pk & 0xFFFFF) - 1
		# В списке узлов павшие (строк в ядре меньше) — прежний путь: он же чистит список
		if (pk >> 20) != (squads[target_squad]["members"] as Array).size():
			pr = -1
		if pr >= 0 and pr < _row_units.size():
			var pu = _row_units[pr]
			if pu != null and is_instance_valid(pu) and not (pu as Unit).is_dead():
				return pu
	var best: Node3D = null
	var best_score := INF
	for m in squad_members(target_squad):
		var u := m as Unit
		# Призрак «последнего выжившего» — не жертва (Unit._ghost): замок по
		# выбитому отряду снимается, как по уничтоженному
		if u == null or u.is_dead() or u._ghost:
			continue
		# Дистанция + штраф за уже целящихся: залп размазывается по шеренге
		var score: float = from_pos.distance_to(u.global_position) \
			+ float(u.attackers) * Unit.CROWD_PENALTY
		if score < best_score:
			best_score = score
			best = u
	return best if best != null else fallback

## ═════════════════════════════════════════════════════════════════════════════
## ФРОНТ НА ФРОНТ: КАЖДОМУ ОТРЯДУ — ЧУЖОЙ ОТРЯД ПРЯМО ПЕРЕД НИМ (ТЗ 25.09.2026, п. 4)
## ═════════════════════════════════════════════════════════════════════════════
## ЖАЛОБА: «пять отрядов не держат линию, а фокусят одну точку и сплющиваются
## в молотилку». Причина общая у всех, кто водит группу отрядов в бой (набеги
## орды, волна WaveStager, Attack-Move игрока): цель выбиралась ОДНА НА ГРУППУ
## (ближайший враг, ключ волны — его отряд), и пять отрядов сходились на одном
## чужом отряде, а четыре соседних стояли без противника.
##
## ПРАВИЛО ОДНО НА ВСЕХ: ось фронта — поперёк линии «наш центр → их центр»;
## наши отряды и чужие отряды в `radius` от `around` сортируются по положению
## вдоль этой оси, и k-й наш берёт СЕРЕДИНУ своего участка чужой линии —
## тем же приёмом, что SelectionManager.frontline_targets на ПКМ игрока. Пять
## на пять — пары один к одному, пять на два — по два-три на каждого, но
## каждый со СВОЕЙ стороны, а не все в одну точку.
##
## Ответ: sid → номер чужого отряда. Пустой — пар нет (чужих нет или наших
## меньше одного). Холодный путь: зовётся раз в такт решения на группу, а не
## покадрово; скан один (query_radius), обход — по чужим бойцам в радиусе
const FRONT_PAIR_MAX_FOES := 600
## ── ОСЬ ЧУЖОГО ФРОНТА ВОКРУГ ТОЧКИ (ТЗ 28.10.2026, мозг свинобосса) ───────
## Тот же расчёт, что у EnemyAI._enemy_front_normal (ковариация XZ и atan2),
## но по СТРОКАМ ЯДРА в радиусе (query_radius_rows), для любой стороны:
## все живые не моей фракции. Ответ — единичная нормаль к линии чужих,
## направленная НА них от центра; ZERO — чужих меньше трёх или облако круглое
func enemy_front_axis(center: Vector3, my_faction: int, radius: float) -> Vector3:
	if unit_grid == null:
		return Vector3.ZERO
	var rows: PackedInt32Array = unit_grid.query_radius_rows(center, radius)
	var cap: int = _row_units.size()
	var sx := 0.0
	var sz := 0.0
	var n := 0
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for row in rows:
		if row >= cap:
			continue
		var raw = _row_units[row]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u == null or u.is_dead() or u.faction == my_faction or u.garrisoned:
			continue
		var p: Vector3 = u.position if u._local_xform else u.global_position
		xs.append(p.x)
		zs.append(p.z)
		sx += p.x
		sz += p.z
		n += 1
	if n < 3:
		return Vector3.ZERO
	var mx: float = sx / float(n)
	var mz: float = sz / float(n)
	var cxx := 0.0
	var czz := 0.0
	var cxz := 0.0
	for i in range(n):
		var ax: float = xs[i] - mx
		var az: float = zs[i] - mz
		cxx += ax * ax
		czz += az * az
		cxz += ax * az
	if absf(cxx - czz) < 0.01 and absf(cxz) < 0.01:
		return Vector3.ZERO
	var ang: float = 0.5 * atan2(2.0 * cxz, cxx - czz)
	var nrm := Vector3(-sin(ang), 0.0, cos(ang))
	var to := Vector3(mx - center.x, 0.0, mz - center.z)
	if nrm.dot(to) < 0.0:
		nrm = -nrm
	return nrm

func front_pairs(my_sids: Array, around: Vector3, radius: float, my_faction: int) -> Dictionary:
	var out: Dictionary = {}
	if my_sids.is_empty() or unit_grid == null:
		return out
	# ── НАШИ ЦЕНТРЫ ─────────────────────────────────────────────────────────
	var mine: Array = []
	var mx := 0.0
	var mz := 0.0
	for s in my_sids:
		var c: Vector2 = squad_centre_xz(int(s))
		if c == Vector2.INF:
			continue
		mine.append([int(s), c])
		mx += c.x
		mz += c.y
	if mine.is_empty():
		return out
	mx /= float(mine.size())
	mz /= float(mine.size())
	# ── ЧУЖИЕ ОТРЯДЫ В РАДИУСЕ: центр — среднее по бойцам в скане ────────────
	var acc: Dictionary = {}
	var seen := 0
	for n in unit_grid.query_radius(around, radius):
		var e := n as Unit
		if e == null or e.is_dead() or e.faction == my_faction or e.squad_id <= 0:
			continue
		if e.garrisoned or e.stat_id == "sheep":
			continue
		var p: Vector3 = e.global_position
		var a: Variant = acc.get(e.squad_id)
		if a == null:
			acc[e.squad_id] = [p.x, p.z, 1]
		else:
			var arr: Array = a
			arr[0] = float(arr[0]) + p.x
			arr[1] = float(arr[1]) + p.z
			arr[2] = int(arr[2]) + 1
		seen += 1
		if seen >= FRONT_PAIR_MAX_FOES:
			break
	if acc.is_empty():
		return out
	var foes: Array = []
	var ex := 0.0
	var ez := 0.0
	for k in acc.keys():
		var a2: Array = acc[k]
		var cnt: float = float(a2[2])
		var fc := Vector2(float(a2[0]) / cnt, float(a2[1]) / cnt)
		foes.append([int(k), fc])
		ex += fc.x
		ez += fc.y
	ex /= float(foes.size())
	ez /= float(foes.size())
	# ── ОСЬ ФРОНТА: поперёк линии «наши → чужие» ────────────────────────────
	var fwd := Vector2(ex - mx, ez - mz)
	if fwd.length_squared() < 0.01:
		fwd = Vector2(0.0, 1.0)
	fwd = fwd.normalized()
	var side := Vector2(-fwd.y, fwd.x)
	var mk: Array = []
	for m in mine:
		mk.append([(m[1] as Vector2).dot(side), int(m[0])])
	mk.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var fk: Array = []
	for f in foes:
		fk.append([(f[1] as Vector2).dot(side), int(f[0])])
	fk.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var nm: int = mk.size()
	var nf: int = fk.size()
	for i in range(nm):
		var idx: int = clampi(int((float(i) + 0.5) * float(nf) / float(nm)), 0, nf - 1)
		out[int(mk[i][1])] = int(fk[idx][1])
	front_pairs_made += 1
	return out
## Стендам: сколько раз раскладка фронта отработала
var front_pairs_made: int = 0

## Раздать отряду `sid` приказ атаки на чужой отряд `foe_sid`: каждый боец берёт
## СВОЮ жертву из чужого строя (squad_pick_member), а не одну модель на всех.
## `forced` false — перехват по дороге: боец отвечает на удары и отпускает цель
## сам. Возвращает число бойцов, получивших приказ
## sink — если передан (Array), пары [боец, цель] складываются туда вместо
## немедленного command_attack: очередь приказов командира Attack-Move
## раздаёт их с бюджетом на кадр (ТЗ 10.10.2026). Разбор целей — тот же
## ── «ВОЛЬНО»: АГРО ОТРЯДОМ (ТЗ 31.10.2026, ручка ease_squad_engage) ───────
## Боец отряда копейщиков или мечников в стойке «Атака» заметил чужого —
## весь отряд берёт целью его отряд (squad_attack_squad), не чаще
## EASE_ENGAGE_CD_MS; при ease_rush всем — окно рывка перед столкновением
const EASE_ENGAGE_CD_MS := 3000
var ease_engages: int = 0
## Отказов расширенного поиска «вольно» отряду, ещё идущему по приказу
var ease_seek_held: int = 0

## Идёт ли отряд по приказу: хоть один живой боец в MOVING с незавершённым
## маршем (_march_pending). Зовёт расширенный поиск «вольно» (ТЗ 03.11.2026),
## когда цель найдена дальше прежнего радиуса; ответ кэшируется на физкадр —
## отряд на марше у чужих спрашивает каждый свой стоящий боец
func squad_on_march(sid: int) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	var sq: Dictionary = sqv
	var fr: int = Engine.get_physics_frames()
	var cf: Variant = sq.get("march_q_frame")
	if cf != null and int(cf) == fr:
		return bool(sq.get("march_q"))
	var on := false
	for m in (sq["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u != null and not u.is_dead() and u.state == Unit.State.MOVING and u._march_pending:
			on = true
			break
	sq["march_q_frame"] = fr
	sq["march_q"] = on
	if on:
		ease_seek_held += 1
	return on

## Зонд (qa_m19_probe/Zigzag): кого и откуда берёт «вольно — в бой отрядом»
var ease_dbg_on: bool = false
var ease_dbg: Array = []

func squad_ease_engage(sid: int, foe: Unit) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null or foe == null or not is_instance_valid(foe) or foe.is_dead() or foe.squad_id <= 0:
		return false
	var sq: Dictionary = sqv
	var ty: String = String(sq.get("type", ""))
	if not Unit.EASE_RUSH_KINDS.has(ty):
		return false
	var now: int = Unit.game_ms()
	var nx: Variant = sq.get("ease_engage_ms")
	if nx != null and now < int(nx):
		return false
	# ТЗ 30.11.2026 (партия 29.11: «attack_over_move» без источника у рыцарей
	# 529/476 и двуручников 493 — по 27-30 бойцов с хода игрока): заметивший
	# врага боец срывал в бой ВЕСЬ отряд, ещё идущий по приказу игрока. Как у
	# squad_aggro_engage: живой приказ игрока у кого-либо — отряд не трогаем
	if _Opt.ease_engage_order_guard:
		for m in (sq["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if not u.is_dead() and (u.target_lock or u.player_order_active() or u._disengaging):
				return false
	sq["ease_engage_ms"] = now + EASE_ENGAGE_CD_MS
	var pc0: String = probes.ctx
	probes.ctx = "ease_engage"
	var n_e: int = squad_attack_squad(sid, foe.squad_id, true)
	probes.ctx = pc0
	if n_e <= 0:
		return false
	ease_engages += 1
	if ease_dbg_on and ease_dbg.size() < 600:
		var c0: Vector2 = squad_centre_xz(sid)
		var fc0: Vector2 = squad_centre_xz(foe.squad_id)
		var fsq0: Variant = squads.get(foe.squad_id)
		ease_dbg.append([sid, ty, foe.stat_id, foe.faction, Vector2(foe.global_position.x, foe.global_position.z).distance_to(c0),
			fc0.distance_to(c0) if fc0.is_finite() else -1.0, foe._panicked or foe.retreating, int(foe.state),
			(fsq0 as Dictionary)["members"].size() if fsq0 != null else 0, n_e, now])
	if _Opt.ease_rush:
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				(m as Unit).start_ease_rush()
	return true

## ── АВТО-АГРО ОТРЯДОМ (ТЗ 27.11.2026, ручка aggro_whole_squad) ─────────────
## Боец рукопашного отряда вне SquadFocus/«вольно» (конница) сам заметил
## чужого — целью становится ЧУЖОЙ ОТРЯД для всех: squad_attack_squad forced
## раздаёт каждому ближайшего из него (как ПКМ по отряду, но без замка игрока).
## Якорь поводка — точка контакта, общая на всех. Одно решение на пару
## «отряд → чужой отряд» раз в AGGRO_SQ_CD_MS; обход состава — по событию
const AGGRO_SQ_CD_MS := 3000
var aggro_squad_engages: int = 0

func squad_aggro_engage(sid: int, foe: Unit, contact: Vector3) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null or foe == null or not is_instance_valid(foe) or foe.is_dead() or foe.squad_id <= 0:
		return false
	var sq: Dictionary = sqv
	var now: int = Unit.game_ms()
	var nx: Variant = sq.get("aggro_sq_ms")
	if nx != null and now < int(nx) and int(sq.get("aggro_sq_foe", 0)) == foe.squad_id:
		return false
	if squad_is_single_agent(sid) or squad_holds_ground(sid) or am_marching.has(sid) \
			or am_group_of.has(sid) or squad_on_march(sid):
		return false
	if main != null:
		var gai = main.get("goblin_ai")
		if gai != null and is_instance_valid(gai) and (gai as Node).is_processing() \
				and gai.has_method("is_special_squad") and bool(gai.is_special_squad(sid)):
			return false
		if String(sq.get("type", "")) == "goblin_rider" and _Opt.cav_commander:
			var cc = main.get("cav_commander")
			if cc != null and is_instance_valid(cc) and (cc as Node).is_processing():
				return false
	var men: Array = sq["members"]
	for m in men:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u.is_dead():
			continue
		if u.target_lock or u.player_order_active() or u.retreating or u._disengaging:
			return false
	sq["aggro_sq_ms"] = now + AGGRO_SQ_CD_MS
	sq["aggro_sq_foe"] = foe.squad_id
	var n: int = squad_attack_squad(sid, foe.squad_id, true)
	if n <= 0:
		return false
	aggro_squad_engages += 1
	var lp := Vector3(contact.x, 0.0, contact.z)
	for m2 in men:
		if m2 == null or not is_instance_valid(m2):
			continue
		var u2 := m2 as Unit
		if u2.is_dead() or u2.attack_target == null or not u2._leash_side():
			continue
		u2._leash_from = lp
	return true

const SQUAD_ATK_FRESH_MS := 1000
var squad_atk_damped: int = 0

## Счётчик отказов «свой отряд целью» (зонды qa_ff)
var ff_refused: int = 0

var mob_reach_skips: int = 0
func squad_attack_squad(sid: int, foe_sid: int, forced: bool = false, sink: Variant = null) -> int:
	var sq: Variant = squads.get(sid)
	var fsq: Variant = squads.get(foe_sid)
	if sq == null or fsq == null:
		return 0
	# Страховка (ТЗ 21.11.2026 вечер): свой отряд целью не бывает никогда —
	# ни по ошибке раскладки, ни сам на себя
	if _Opt.ff_guard and (sid == foe_sid or Constants.allied(int((sq as Dictionary).get("faction", -1)), int((fsq as Dictionary).get("faction", -2)))):
		ff_refused += 1
		if _Opt.ff_trace and Unit.ff_stacks.size() < 12: Unit.ff_stacks.append("отряд %d → %d: %s" % [sid, foe_sid, str(get_stack().slice(1, 6))])
		return 0
	# Чужой состав — ОДИН раз и напрямую (squad_members не читатель)
	var foes: Array = []
	for f in (fsq as Dictionary)["members"]:
		if f != null and is_instance_valid(f) and not (f as Unit).is_dead():
			foes.append(f)
	if foes.is_empty():
		return 0
	var n := 0
	# ── ЛИПКАЯ ЦЕЛЬ (живая партия 10.11.2026, ручка squad_atk_sticky) ──────
	# Командир [A] зовёт сюда каждый такт (0.3 с) и раздавал стрелку цель за
	# дальностью, которую тот тем же тиком бросал (_process_attack «гнаться не
	# буду») — 35 тыс. сбросов и 16 тыс. подмен за партию; паникующий за
	# досягаемостью тоже раздавался и тут же бросался (22 тыс.). Радиус
	# «держим свою» НЕ расширен: «attack_range + 1» для пехоты — это и есть
	# разбор толпы по CROWD_PENALTY на каждом такте (с AGGRO_RADIUS линия
	# в qa_am_front_guard A4 выбивалась вдвое медленнее — 14 живых против 7)
	var sticky: bool = _Opt.squad_atk_sticky
	var damp: bool = _Opt.order_damp and not forced
	var now_d: int = Unit.game_ms()
	# Цикл «свой × чужие» — в ядре (ручка sas_core): чужие подаются раз на вызов
	var core_pick: bool = _Opt.sas_core and foes.size() >= 4
	var fatt := PackedInt32Array()
	var att_dirty := false
	if core_pick:
		var nf: int = foes.size()
		var fpos := PackedVector3Array()
		var fpan := PackedByteArray()
		fpos.resize(nf)
		fpan.resize(nf)
		fatt.resize(nf)
		for k in nf:
			var fk := foes[k] as Unit
			fpos[k] = fk.global_position
			fpan[k] = 1 if fk._panicked else 0
			fatt[k] = fk.attackers
		army.pick_foe_begin(fpos, fpan, fatt)
	for m in (sq as Dictionary)["members"]:
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead():
			continue
		if u._panicked and _Opt.order_damp:
			continue
		# Уже рубится со своим — не дёргать: переиздание будит бойца, сбивает
		# замах и сцепку (та же «цена костыля», что у марша)
		var cur = u.attack_target
		var urng: float = u.attack_range
		var up: Vector3 = u.global_position
		var cu: Unit = null
		var cd: float = INF
		if cur != null and is_instance_valid(cur) and cur is Unit and not (cur as Unit).is_dead():
			cu = cur as Unit
			cd = up.distance_to(cu.global_position)
			if cu.squad_id == foe_sid or cd <= urng + 1.0:
				continue
			# Цель взята только что (подтяг, упор, ответ на удар) — секунду не
			# перебиваем: иначе боец и командир меняют её наперебой (order_damp)
			if damp and now_d - u._tgt_set_ms < SQUAD_ATK_FRESH_MS:
				squad_atk_damped += 1
				continue
		# Цель, которую поводок погони бросит тем же тиком (дальше поводка +
		# оружие + LEASH_FAR_DROP_M), не раздаётся: «выдал — бросил» каждый такт
		if damp and cu == null and now_d < u._cmd_backoff_ms:
			squad_atk_damped += 1
			continue
		var far_lim: float = INF
		if damp and _Opt.leash_far_drop and _Opt.squad_leash and u._leash_side():
			far_lim = u.chase_leash() + urng + Unit.LEASH_FAR_DROP_M - 1.0
		var best: Unit = null
		var bs := INF
		# ── СТРЕЛКУ — ДОСТИЖИМУЮ ЦЕЛЬ (ТЗ 03.11.2026, п. 2) ────────────────
		# Штраф за толпу уводил лучника на дальнюю модель, а нефорсированную
		# цель за дальностью он бросал и шёл маршем во врага. Цель в дальности
		# всегда предпочтительнее любой за ней
		var ranged_pick: bool = _Opt.am_archer_hold_fire and not u.pursues_target()
		# Паникующего дальше этого боец бросает сам (_process_attack, am_cone_memory)
		var panic_r: float = maxf(urng + 1.0, Unit.AGGRO_RADIUS)
		if core_pick:
			# Счётчик атакующих чужих сменился выданным приказом — свежая копия ядру
			if att_dirty:
				for k2 in fatt.size():
					fatt[k2] = (foes[k2] as Unit).attackers
				army.pick_foe_att(fatt)
				att_dirty = false
			var pk: Vector2 = army.pick_foe(up, far_lim, panic_r if sticky else -1.0,
				ranged_pick, urng, Unit.CROWD_PENALTY)
			squad_atk_damped += int(pk.y)
			if pk.x >= 0.0:
				best = foes[int(pk.x)] as Unit
				var fdb: float = up.distance_to(best.global_position)
				bs = fdb + float(best.attackers) * Unit.CROWD_PENALTY
				if ranged_pick and fdb > urng:
					bs += 1000.0
		else:
			for f2 in foes:
				var fu := f2 as Unit
				var fd: float = up.distance_to(fu.global_position)
				if sticky and fu._panicked and fd > panic_r:
					continue
				if fd > far_lim:
					squad_atk_damped += 1
					continue
				var sc: float = fd + float(fu.attackers) * Unit.CROWD_PENALTY
				if ranged_pick and fd > urng:
					sc += 1000.0
				if sc < bs:
					bs = sc
					best = fu
		if best == null:
			continue
		# Стрелку без принуждения цель за дальностью не раздаётся: он её не
		# преследует и бросит тем же тиком; подводит его _archers_close_in
		if sticky and ranged_pick and not forced and bs >= 1000.0:
			continue
		# ── СМЕНА ЦЕЛИ — ТОЛЬКО НА ЗАМЕТНО ЛУЧШУЮ (гистерезис по той же оценке) ──
		# Текущая живая цель из чужого отряда за attack_range + 1 (идём к ней)
		# оценивается тем же «дистанция + толпа × CROWD_PENALTY», без себя в
		# толпе; кандидат должен выигрывать не меньше SQUAD_ATK_SWITCH_GAIN —
		# иначе смена пары фронта (раскладка каждый такт) гоняла идущего между
		# двумя соседними чужими отрядами: 7 тыс. «качелей» < 3 с за 14 минут.
		# Разбор толпы при этом жив: цель, на которой уже висят трое, проигрывает
		# свободной соседке ровно на штраф за толпу
		if sticky and cu != null and not (cu._panicked and cd > panic_r):
			var cs: float = cd + float(maxi(cu.attackers - 1, 0)) * Unit.CROWD_PENALTY
			if ranged_pick and cd > urng:
				cs += 1000.0
			if bs >= cs - SQUAD_ATK_SWITCH_GAIN:
				continue
		# ── ИДУЩЕМУ МАРШЕМ — ТОЛЬКО ТО, ЧТО ОН ДОСТАЁТ (18.12.2026, mob_reach_only) ──
		# Нефорсированную цель за длиной оружия боец не преследует: бросает её
		# («гнаться не буду») и возобновляет марш полным command_move с дорогой;
		# через MOB_MS добор выдаёт её снова (зонд qa_m18_saves/Probe ord=1:
		# 36 % приказов атаки, 4 тыс. возобновлений марша за 70 с). Стрелкам
		# то же правило — выше. Упор телом и авто-агро работают как прежде
		if _Opt.mob_reach_only and not forced and u.state == Unit.State.MOVING and u._march_pending \
				and urng <= Unit.MARCH_INTERCEPT_MELEE_MAX:
			var mlim: float = urng + Unit._pad_of(best) + Unit.INTERCEPT_MARGIN
			var mbp: Vector3 = best.global_position
			if (mbp.x - up.x) * (mbp.x - up.x) + (mbp.z - up.z) * (mbp.z - up.z) > mlim * mlim:
				mob_reach_skips += 1
				continue
		u._cmd_tgt_ms = now_d
		if sink != null:
			(sink as Array).append(u)
			(sink as Array).append(best)
		else:
			var _pt1: int = Time.get_ticks_usec() if _Opt.cmd_atk_probe else 0
			u.command_attack(best, forced)
			if _Opt.cmd_atk_probe:
				_Opt.cmd_us[1] += Time.get_ticks_usec() - _pt1
				_Opt.cmd_un[1] += 1
			att_dirty = true
		n += 1
	return n

## ── ОБЩИЙ ПОИСК ЦЕЛИ НА ОТРЯД ───────────────────────────────────────────────
## squad_id → {"r": радиус, "t": время, "n": цель}. Держится ровно один слот на
## отряд: разные радиусы (копьё против лука) кэш просто не переиспользуют.
## Мёртвые цели отсекаются здесь же — в Godot 4 освобождённый объект равен null
var _squad_target: Dictionary = {}

## Готовый ответ или null, если кэш пуст/протух/цель погибла
## ── УМОЛЧАНИЕ У `get` — ЭТО АЛЛОКАЦИЯ НА КАЖДЫЙ ВЫЗОВ ───────────────────────
## Здесь стояло `_squad_target.get(sid, {})`. Второй аргумент вычисляется
## БЕЗУСЛОВНО, до всякого поиска ключа: литерал `{}` создаёт новый пустой
## словарь и на попадании в кэш, и на промахе. А зовут эту функцию из
## `Unit._squad_cached_enemy` — то есть из авто-агро и из боевого автомата,
## сотни раз в кадр. Проверка на null стоит одного сравнения и не выделяет
## ничего (правило 4: ни String, ни Array, ни Dictionary в покадровом пути)
func squad_target_get(sid: int, radius: float, now: float) -> Node3D:
	var got: Variant = _squad_target.get(sid)
	if got == null:
		return null
	var e: Dictionary = got
	if absf(float(e.get("r", -1.0)) - radius) > 0.01:
		return null
	if now - float(e.get("t", -999.0)) > _Opt.squad_target_ttl:
		return null
	var n = e.get("n")
	if n == null or not is_instance_valid(n):
		return null
	if n.has_method("is_dead") and n.is_dead():
		return null
	return n

func squad_target_put(sid: int, radius: float, target: Node3D, now: float) -> void:
	_squad_target[sid] = {"r": radius, "t": now, "n": target}

## ── КУДА СМОТРИТ СТРОЙ: ОДИН СКАН НА ОТРЯД ──────────────────────────────────
## Фаланга в стойке ЗАЩИТА пересчитывает свой ряд четыре раза в секунду, и
## каждый боец при этом искал ближайшего врага сам — сканом радиусом 10 м.
## При ячейке сетки 1 м это 441 ячейка НА БОЙЦА: отряд в 50 человек перебирал
## двадцать две тысячи ячеек на один пересчёт, и стойка ЗАЩИТА выходила
## впятеро дороже стойки АТАКА (замер qa_bugpack2, раздел 9b).
##
## Но вся шеренга и так обязана смотреть В ОДНУ СТОРОНУ — иначе ряды считаются
## вкривь (см. SpatialGrid.nearest_enemy_offset). Значит, и скан на отряд нужен
## ОДИН: первый спросивший ищет врага и кладёт его МИРОВУЮ ТОЧКУ в кэш,
## остальные берут готовую и считают от неё своё направление сами.
##
## Хранится именно точка, а не смещение: смещение годится только тому бойцу,
## который его запросил, а точка — всем.
var _squad_face: Dictionary = {}
## Сколько живёт общий ответ. Совпадает с периодом пересчёта ряда
## (Unit.RANK_RECHECK): дольше держать нельзя — строй потеряет разворот врага
const SQUAD_FACE_TTL := 0.25

## ── ГОРЯЧИЙ ВХОД: ТОЧКА БЕЗ ЕДИНОЙ АЛЛОКАЦИИ ───────────────────────────────
## Возвращает МИРОВУЮ точку ближайшего врага отряда либо Vector3.INF, если
## врага нет. Заведён вместо `squad_enemy_pos` в покадровом пути и ровно ради
## этого: прежний ответ парой «[точка, нашли ли]» строил НОВЫЙ Godot-массив на
## каждый вызов, а вызывают его все копейщики в стойке ЗАЩИТА четыре раза в
## секунду (Unit._update_live_rank). На трёх тысячах это две сотни массивов и
## две сотни словарей-умолчаний в КАЖДОМ кадре — при том, что дальше от ответа
## нужны ровно три float.
##
## Vector3.INF как «нет ответа» — тот же приём, что уже используется у
## squad_centre_xz (Vector2.INF) и у ArmyCore.PosOr: значение вместо пары
func squad_enemy_point(sid: int, asker: Node3D, radius: float) -> Vector3:
	if sid <= 0:
		var solo: Array = unit_grid.nearest_enemy_pos(asker, radius)
		return (solo[0] as Vector3) if bool(solo[1]) else Vector3.INF
	# ЧАСЫ БЕРУТСЯ У АРМИИ, А НЕ У ДВИЖКА. Time.get_ticks_msec() — вызов в
	# движок, и он стоял здесь НА КАЖДОГО спросившего, хотя внутри одного тика
	# ответ один и тот же и уже снят один раз (см. Unit.now_ms). Запасной путь
	# нужен стендам, поднимающим отряды до первого кадра
	var nms: int = Unit.now_ms
	if nms == 0:
		nms = Unit.game_ms()
	var now: float = float(nms) * 0.001
	var got: Variant = _squad_face.get(sid)
	if got != null:
		var e: Dictionary = got
		if now - float(e["t"]) <= SQUAD_FACE_TTL \
				and absf(float(e["r"]) - radius) < 0.01:
			return e["p"] if bool(e["ok"]) else Vector3.INF
	var res: Array = unit_grid.nearest_enemy_pos(asker, radius)
	var ok: bool = bool(res[1])
	var p: Vector3 = res[0]
	# Заодно запоминаем ОДИН КУРС НА ОТРЯД — от спросившего к найденному врагу.
	# Точки мало: каждый боец, считая направление ОТ СЕБЯ к общей точке,
	# получает свой угол, и у отряда шириной в шесть человек крайние колонны
	# расходятся с центром на 15–20°. Полоса подсчёта ряда разворачивается
	# наискось, сосед СБОКУ засчитывается как стоящий впереди, и строй теряет
	# понимание, где у него перёд (см. Unit._phalanx_dir)
	var d := Vector3.ZERO
	if ok:
		var ap: Vector3 = asker.global_position
		var au := asker as Unit
		if au != null and au._local_xform:
			ap = au.position
		d = Vector3(p.x - ap.x, 0.0, p.z - ap.z)
		d = d.normalized() if d.length_squared() > 1e-6 else Vector3.ZERO
	# ЗАПИСЬ ИДЁТ В УЖЕ ЗАВЕДЁННЫЙ СЛОВАРЬ, А НЕ В НОВЫЙ ЛИТЕРАЛ. Промах кэша
	# случается раз в SQUAD_FACE_TTL на отряд, но отрядов десятки, а литерал —
	# это ещё и пять новых ключей-строк на каждую пересборку
	if got != null:
		var e2: Dictionary = got
		e2["t"] = now
		e2["r"] = radius
		e2["p"] = p
		e2["ok"] = ok
		e2["d"] = d
	else:
		_squad_face[sid] = {"t": now, "r": radius, "p": p, "ok": ok, "d": d}
	return p if ok else Vector3.INF

## Мировая точка ближайшего врага для отряда. Второе значение — нашли ли.
## sid = 0 (боец вне отряда) кэш не использует: делить ему не с кем
## ── ХОЛОДНАЯ ОБЁРТКА. Покадровый путь зовёт squad_enemy_point (см. выше);
## этот вид ответа остался ради стендов и внешних вызовов, которым удобнее пара
func squad_enemy_pos(sid: int, asker: Node3D, radius: float) -> Array:
	var p: Vector3 = squad_enemy_point(sid, asker, radius)
	if p == Vector3.INF:
		return [Vector3.ZERO, false]
	return [p, true]

## Общий курс отряда «на противника», снятый вместе с кэшем ближайшего врага.
## Vector3.ZERO — кэша нет либо врага не видно
func squad_enemy_dir(sid: int) -> Vector3:
	if sid <= 0:
		return Vector3.ZERO
	var got: Variant = _squad_face.get(sid)
	if got == null:
		return Vector3.ZERO
	return (got as Dictionary).get("d", Vector3.ZERO)

## Пересчитать пределы. Зовёт Main после постройки мира; стенды — если меняют
## размер карты на лету
const _CMapG := preload("res://scripts/map/CustomMap.gd")
func refresh_map_bounds() -> void:
	if main == null:
		map_lim_x = 1e9
		map_lim_z = 1e9
		water_active = false
		return
	map_lim_x = float(main.MAP_HALF_X) - float(main.MAP_EDGE_MARGIN)
	map_lim_z = float(main.MAP_HALF_Z) - float(main.MAP_EDGE_MARGIN)
	# Вода есть, если есть озеро ИЛИ река (09.09.2026)
	water_active = bool(main.LAKE_ENABLED) or bool(main.river_live()) or _CMapG.on
	# ГОРА И РЕКА — В ЯДРО: высота и вода считаются там же, где шаг (см.
	# ArmyCore.Height / RiverWater), иначе боец на холме уходил бы под землю,
	# а каждый шаг платил бы за is_water межъязыковым вызовом
	if army != null:
		var hc: Vector2 = main.hill_center()
		# ВЫСОТА В ЯДРО ИДЁТ ЧЕРЕЗ ТОТ ЖЕ ВЫКЛЮЧАТЕЛЬ (ТЗ 23.09.2026):
		# гора, погашенная только в Main, осталась бы в ArmyCore.Height — и
		# бойцы ушли бы под землю там, где она была
		var hill_h: float = float(main.HILL_HEIGHT) if bool(main.HIGHLANDS_ENABLED) else 0.0
		army.set_hill(hc.x, hc.y, hill_h, float(main.HILL_RADIUS))
		# Своя карта (редактор карт, ТЗ 08.12.2026): глубина, подъём, скалы и
		# вода — сеткой клеток; «река включена» держит ветки воды ядра живыми
		if _CMapG.on:
			army.set_custom_map(true, _CMapG.ox, _CMapG.oz, _CMapG.CELL, _CMapG.cols, _CMapG.rows,
				_CMapG.bed_ford, _CMapG.bed_sunk, _CMapG.elev, _CMapG.block, _CMapG.wet, _CMapG.bed_soft)
		else:
			army.set_custom_map(false, 0.0, 0.0, 2.0, 0, 0, PackedFloat32Array(), PackedFloat32Array(),
				PackedFloat32Array(), PackedByteArray(), PackedByteArray())
		army.set_river(bool(main.river_live()) or _CMapG.on, float(main.RIVER_HALF_W),
			float(main.RIVER_MEANDER), float(main.RIVER_MEANDER_K), float(main.FORD_Z),
			float(main.FORD_HALF), float(main.RIVER_DEPTH), float(main.FORD_DEPTH),
			float(main.RIVER_BANK), float(main.LAKE_MARGIN), float(main.MAP_HALF_Z),
			float(main.wet_depth()))
		army.set_river_shape2(float(main.RIVER_MEANDER2), float(main.RIVER_MEANDER2_K))
		army.set_ford_walk(float(main.ford_walk_half()))
		# Плато — теми же числами (10.09.2026)
		army.set_plateaus(main.plateau_params(), float(main.PLATEAU_RAMP_GENTLE),
			float(main.PLATEAU_RAMP_STEEP), float(main.PLATEAU_RAMP_CONE))
		# ── СКАЛЫ (спринт 18): маска непроходимых склонов ────────────────────
		# Строится ядром по своей высоте (та же Height, что у шага) один раз
		# на карту; порог — стена плато (PLATEAU_WALL_SLOPE). Действует как
		# вода: только при включённых границах мира (правило партии)
		if bool(main.CLIFFS_ENABLED):
			var cell: float = float(main.CLIFF_CELL)
			var cols: int = int(ceil(2.0 * float(main.MAP_HALF_X) / cell))
			var rows: int = int(ceil(2.0 * float(main.MAP_HALF_Z) / cell))
			cliff_cells = army.build_cliff_mask(-float(main.MAP_HALF_X), -float(main.MAP_HALF_Z),
				cell, cols, rows, _relief_amp_now(), float(main.CLIFF_SLOPE))
			# ── СЕТКА НАВИГАЦИИ (спринт 19, письмо 11) ──────────────────────
			# Из маски скал и воды реки вне брода; по ней ядро ищет обход
			nav_cells_blocked = army.build_nav_grid(NAV_CELL)
			# Отступ у скал и скругление углов — ручка A/B (ТЗ 20.09.2026)
			# ДУГА ВОКРУГ ВЫСТУПА — ЭТО ПРАВКА РЕЛЬЕФА, И БЕЗ ГОР ЕЙ НЕЧЕГО
			# ОГИБАТЬ (ТЗ 23.09.2026). У дома угол подтянут вплотную намеренно,
			# и NavArcCorner его не трогает вовсе — то есть на равнине проход по
			# всем её веткам был бы чистым расходом на каждом A*
			army.set_nav_arc(_Opt.nav_cliff_arc and bool(main.HIGHLANDS_ENABLED))
			army.set_nav_pinch(_Opt.nav_pinch)
			army.set_nav_cliff_ends(_Opt.nav_cliff_ends)
			NAV_WALL_MARGIN = army.nav_wall_margin()
			_nav_cache.clear()
			_squad_route_cache.clear()
		else:
			army.set_cliff_enabled(false)
			army.set_nav_enabled(false)
			cliff_cells = 0
			nav_cells_blocked = 0

## ── СКАЛЫ ──────────────────────────────────────────────────────────────────
## Сколько ячеек маски непроходимы (стендам); 0 — скал нет
var cliff_cells: int = 0

## Непроходимый склон в точке. Как вода — правило партии: снятые границы мира
## снимают и скалы (стенды строят площадки где угодно)
func is_cliff(x: float, z: float) -> bool:
	if not world_bounds_enabled or army == null or cliff_cells <= 0:
		return false
	return army.is_cliff(x, z)

## ── НАВИГАЦИЯ ВОКРУГ СКАЛ И ВОДЫ (спринт 19, письмо 11) ───────────────────
## Поиска пути в игре не было — боец шёл по прямой и скользил вдоль стены.
## Теперь у ядра есть коарс-сетка проходимости (NAV_CELL) и A* по ней
## (ArmyCore.NavPath): маршрут запрашивает ПРИКАЗ (Unit.command_move) и
## подход к цели раз в NAV_RECHECK (Unit._atk_waypoint); в покадровый путь
## сетка не входит. Кэш на ОДИН физкадр по огрублённым ячейкам (NAV_KEY_CELL):
## шестьдесят бойцов одного приказа стоят в паре ячеек и получают один ответ.
## Правило партии, как вода и скалы: снятые границы мира снимают и маршрут
const NAV_CELL := 2.0
const NAV_KEY_CELL := 4.0
var nav_cells_blocked: int = 0
var _nav_cache: Dictionary = {}
var _nav_cache_frame: int = -1
var nav_routes_built: int = 0
var nav_routes_failed: int = 0
var nav_worst_usec: int = 0
var nav_miss_key: int = 0     # запросов мимо отрядного кэша: другая ячейка
var nav_miss_reuse: int = 0   # ячейка та же, но концы нити с точки бойца не видны
## Кто просит A* (телеметрия, ТЗ 19.09.2026): боец ставит nav_who = stat_id
## перед запросом, _nav_query считает построенные маршруты по этой метке
var nav_who: String = ""
var nav_req_class: Dictionary = {}

func nav_on() -> bool:
	return world_bounds_enabled and army != null and nav_cells_blocked > 0

## Прямая между точками упирается в скалу или воду?
## КЭШ НА ФИЗКАДР ПО ЯЧЕЙКАМ 4 м (аудит 19.09.2026): проверку спрашивает
## каждый идущий раз в NAV_RECHECK_SEC, а шестьдесят бойцов отряда идут к
## одной точке из соседних ячеек — переход границы (~10 мкс с маршалингом
## четырёх чисел) шёл 160 раз в кадр на 3886 марширующих (qa_bigstand MARCH
## +1 мс). Ключ тот же, что у маршрутов (_nav_key)
var _nav_blk_cache: Dictionary = {}
var _nav_blk_frame: int = -1
var nav_blocked_calls: int = 0

## clear — отступ агента от стены (Unit.nav_clearance, ТЗ 19.09.2026): у
## гиганта прямая «упирается» и в метре от кромки. В ключе кэша — класс
## отступа (_nav_cls), иначе ответ гоблина достался бы троллю
func nav_blocked(a: Vector3, b: Vector3, clear: float = 1.5) -> bool:
	if not nav_on():
		return false
	var f: int = Engine.get_physics_frames()
	if f != _nav_blk_frame:
		_nav_blk_cache.clear()
		_nav_blk_frame = f
	var key: int = _nav_key(a, b) + _nav_cls(clear)
	var got: Variant = _nav_blk_cache.get(key)
	if got != null:
		return got
	var res: bool = army.nav_line_blocked(a.x, a.z, b.x, b.z, clear)
	_nav_blk_cache[key] = res
	nav_blocked_calls += 1
	return res

func nav_free(p: Vector3) -> bool:
	if not nav_on():
		return true
	return army.nav_free(p.x, p.z)

## Класс отступа в ключ кэша: старшие биты поверх четырёх ячеек (4096⁴ = 2⁴⁸)
func _nav_cls(clear: float) -> int:
	return int(clampf(round(clear * 2.0), 0.0, 15.0)) << 50

func _nav_key(a: Vector3, b: Vector3) -> int:
	var ax: int = int(floor(a.x / NAV_KEY_CELL)) + 2048
	var az: int = int(floor(a.z / NAV_KEY_CELL)) + 2048
	var bx: int = int(floor(b.x / NAV_KEY_CELL)) + 2048
	var bz: int = int(floor(b.z / NAV_KEY_CELL)) + 2048
	return ((ax * 4096 + az) * 4096 + bx) * 4096 + bz

## ── МАРШРУТ — ОДИН НА ОТРЯД, А НЕ НА БОЙЦА (аудит 19.09.2026) ───────────────
## Кэш маршрутов жил ОДИН физкадр и ключевался ячейкой 4 м по точке САМОГО
## бойца: сотня гоблинов одного приказа стоит в 20 ячейках, а очередь приказов
## орды раздаётся по ORDER_BUDGET_MEMBERS за кадр — каждый кадр кэш пуст, и
## A* (126 мкс) шёл по сотне раз: qa_bigstand/Owner — пиковые кадры 90 и 54 мс
## с nav_route 59.6 и 15.9 мс внутри. Теперь начало маршрута квантуется
## ячейкой NAV_KEY_FROM_CELL 12 м (бойцы одного отряда получают ОДИН путь —
## поперечное смещение даёт _nav_spread), а кэш живёт NAV_CACHE_FRAMES: скалы
## и вода не движутся. Точность: угол обхода тот же, к нему из соседней точки
## идут по прямой; «видна ли следующая точка» пропускает лишний угол
const NAV_KEY_FROM_CELL := 16.0
## Скалы и вода не движутся — кэш живёт 10 с: с 30 кадрами он сбрасывался
## между двумя тактами вожака (2 с), и каждый такт считал маршруты заново
const NAV_CACHE_FRAMES := 600
## ПУТЬ — ОДИН НА ОТРЯД И С ОБОИХ КОНЦОВ (аудит 19.09.2026, вторая правка):
## места толпы орды разбросаны на десяток метров, и с ячейкой цели 4 м
## каждый боец приказа всё равно шёл в A* (зонд cm_route: 64-102 мкс на
## command_move, худший 2.1 мс). Цель квантуется той же ячейкой 12 м, а
## ЧЕСТНОСТЬ ответа проверяется у каждого: прямая от своей точки к первому
## углу и от последнего угла к своей цели (одна проверка линии в ядре —
## микросекунды); не сошлось — точный запрос по своим ячейкам 4 м
var _nav_cache_x: Dictionary = {}

func _nav_key_route(a: Vector3, b: Vector3) -> int:
	var ax: int = int(floor(a.x / NAV_KEY_FROM_CELL)) + 2048
	var az: int = int(floor(a.z / NAV_KEY_FROM_CELL)) + 2048
	var bx: int = int(floor(b.x / NAV_KEY_FROM_CELL)) + 2048
	var bz: int = int(floor(b.z / NAV_KEY_FROM_CELL)) + 2048
	return ((ax * 4096 + az) * 4096 + bx) * 4096 + bz

## Годится ли чужой (отрядный) ответ этому бойцу: концы нити видны с его точек
func _nav_reusable(a: Vector3, b: Vector3, res: Array, clear: float) -> bool:
	if not bool(res[0]):
		return false
	var pts: PackedVector3Array = res[2]
	if pts.is_empty():
		return not army.nav_line_blocked(a.x, a.z, b.x, b.z, clear)
	# Чужой путь с первым углом ПОЗАДИ меня (по ходу к цели) не годится:
	# видимость концов его пропускала, и боец шёл назад к углу, который сам
	# уже миновал (ТЗ 03.11.2026, п. 4). Точный запрос по своим ячейкам
	if _Opt.nav_no_backstep:
		var p0: Vector3 = pts[0]
		if (p0.x - a.x) * (b.x - a.x) + (p0.z - a.z) * (b.z - a.z) < 0.0:
			return false
	return army.nav_reusable(a.x, a.z, b.x, b.z, pts[0], pts[pts.size() - 1], clear)

## Ответ ядра (кэш на NAV_CACHE_FRAMES физкадров): [найден ли путь, длина нити, точки]
func _nav_query(a: Vector3, b: Vector3, clear: float = 1.5, half_w: float = 0.0) -> Array:
	var f: int = Engine.get_physics_frames()
	if f - _nav_cache_frame >= NAV_CACHE_FRAMES:
		_nav_cache.clear()
		_nav_cache_x.clear()
		_nav_cache_frame = f
	var cls: int = _nav_cls(clear) + (1 << 58 if half_w > 0.0 else 0) \
		+ (1 << 57 if half_w > SQUAD_ROUTE_HALF_W + 0.01 else 0)
	var key: int = _nav_key_route(a, b) + cls
	var got: Variant = _nav_cache.get(key)
	if got != null:
		if _nav_reusable(a, b, got, clear):
			return got
		nav_miss_reuse += 1
	else:
		nav_miss_key += 1
	var keyx: int = _nav_key(a, b) + cls
	var gotx: Variant = _nav_cache_x.get(keyx)
	if gotx != null:
		return gotx
	# Часы A* — ВСЕГДА (одна пара get_ticks_usec на вызов ядра стоит меньше
	# самого перехода границы): qa_bigstand печатает цену навигации и без
	# профиля, худший вызов — nav_worst_usec
	var nt: int = Time.get_ticks_usec()
	var flat: PackedFloat32Array = army.nav_path(a.x, a.z, b.x, b.z, clear, half_w)
	var ndt: int = Time.get_ticks_usec() - nt
	_Opt.nav_usec += ndt
	_Opt.nav_calls += 1
	if ndt > nav_worst_usec:
		nav_worst_usec = ndt
	var pts := PackedVector3Array()
	var i := 0
	while i + 1 < flat.size():
		pts.append(Vector3(flat[i], 0.0, flat[i + 1]))
		i += 2
	var found: bool = army.nav_last_found()
	var res: Array = [found, army.nav_last_length(), pts]
	if got == null:
		_nav_cache[key] = res
	else:
		_nav_cache_x[keyx] = res
	nav_routes_built += 1
	if not found:
		nav_routes_failed += 1
	if nav_who != "":
		nav_req_class[nav_who] = int(nav_req_class.get(nav_who, 0)) + 1
	return res

## Промежуточные точки обхода от a к b (пусто — идти прямо или пути нет).
## nav_last_ok — нашёлся ли путь у ПОСЛЕДНЕГО запроса: пустой ответ при
## false означает «дороги нет», и прямым вектором идти нельзя (ТЗ 19.09.2026)
var nav_last_ok: bool = true
func nav_route(a: Vector3, b: Vector3, clear: float = 1.5, half_w: float = 0.0) -> PackedVector3Array:
	if not nav_on():
		nav_last_ok = true
		return PackedVector3Array()
	var q: Array = _nav_query(a, b, clear, half_w)
	nav_last_ok = bool(q[0])
	return q[2]

## Глухой лес между a и b (ТЗ 03.11.2026, письмо 4, п. 5): инициатива цели
## за ним не видит. Счётчик — стендам
var forest_los_blocked: int = 0
func forest_between(a: Vector3, b: Vector3) -> bool:
	if not _Opt.aggro_forest_los or army == null:
		return false
	if army.forest_line_blocked(a.x, a.z, b.x, b.z, _Opt.aggro_forest_run):
		forest_los_blocked += 1
		return true
	return false

## Цель за обрывом/рекой недостижима для инициативы: прямой нет, а обход
## либо не найден, либо длиннее прямой больше чем на leash
func nav_unreachable(a: Vector3, b: Vector3, leash: float, clear: float = 1.5) -> bool:
	if not nav_on():
		return false
	if not army.nav_line_blocked(a.x, a.z, b.x, b.z, clear):
		return false
	var q: Array = _nav_query(a, b, clear)
	if not bool(q[0]):
		return true
	var straight: float = Vector2(b.x - a.x, b.z - a.z).length()
	return float(q[1]) > straight + leash

## Полный маршрут приказа: брод (своя полоса) плюс обходы скал до брода и
## после него; без реки на пути — один обход. lat — смещение бойца от центра
## отряда (XZ): промежуточные точки раздвигаются поперёк хода, чтобы отряд
## шёл через проход КОЛОННОЙ в несколько человек, а не ниткой в одну точку
## ТЗ 19.09.2026 (п. 2): разнос до половины ширины отряда (было 3.5) —
## отряд идёт через обход колонной своей ширины, а не ниткой
const NAV_LAT_MAX := 6.0
## Отступ углов нити маршрута от скал — из ядра (NavThreadClearance)
var NAV_WALL_MARGIN: float = 1.6
## Индекс ВХОДА В БРОД в последнем маршруте build_route (-1 — брода нет).
## Читает Unit сразу после вызова: вход, пройденный по ходу, назад не зовёт
## (ТЗ 24.09.2026, п. 9)
var route_ford_entry: int = -1

const ROUTE_SHORT_HOP_M := 10.0
var route_short_hops: int = 0

## ── УГОЛ МАРШРУТА — ТОЛЬКО НА ПРОХОДИМОМ (ТЗ 23.11.2026, route_dry) ───────
## Дорога строится от центра отряда и разносится смещением бойца (_nav_spread);
## у берега угол, сдвинутый на смещение, ложился в воду (полоса клеток A*,
## задетых руслом, — точка суха, клетка нет). До такого угла дойти нельзя
## (ROUTE_WP_RADIUS не достигается), застревание сдавалось вызволением, и боец
## снова шёл к тому же углу: стенд qa_order_chase S5 — мечник 120 с в MOVING
## у (17.4, -28.1). Непроходимый угол переносится на ближайшую проходимую
## точку в ROUTE_DRY_R, нет такой — выбрасывается
const ROUTE_DRY_R := 6.0
var route_dry_moved: int = 0
var route_dry_dropped: int = 0
func _route_dry(pts: PackedVector3Array) -> PackedVector3Array:
	if not _Opt.route_dry or pts.is_empty() or passable_mask() == 0:
		return pts
	var out := PackedVector3Array()
	for q in pts:
		if is_passable(q.x, q.z):
			out.append(q)
			continue
		var f: Vector2 = nearest_passable(q.x, q.z, INF, INF, NP_WHO_LAND)
		if f.is_finite() and Vector2(f.x - q.x, f.y - q.z).length() <= ROUTE_DRY_R:
			out.append(Vector3(f.x, q.y, f.y))
			route_dry_moved += 1
		else:
			route_dry_dropped += 1
	return out

## Потолок сдвига входа/выхода брода по глубине строя, м (отставший не уводит точку)
const FORD_DEPTH_MAX := 6.0
var ford_depth_shifts: int = 0
func build_route(from_p: Vector3, goal: Vector3, lane_dz: float, lat: Vector2, clear: float = 1.5, sid: int = 0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var _bt: int = Time.get_ticks_usec() if _Opt.sys_meter else 0
	var ford: Array = ford_route(from_p, goal, lane_dz)
	if _Opt.sys_meter:
		var _b1: int = Time.get_ticks_usec(); _Opt.sys_add("br_ford", _b1 - _bt); _bt = _b1
	route_ford_entry = -1
	# ── КОРОТКИЙ ХОД ПО СВОБОДНОЙ ПРЯМОЙ — БЕЗ ДОРОГИ (ТЗ 19.11.2026) ───────
	# Смыкание рядов, возврат на ячейку, подтяг — ходы на несколько метров.
	# Каждому строилась дорога отряда от ЦЕНТРА с разносом и личным обходом
	# (сторож тяжёлых кадров: смыкание одного отряда — 59 приказов, 15-19 A*,
	# 17-30 мс одним тактом). Прямая бойца свободна с его отступом — идёт прямо
	if _Opt.route_short_hop and ford.size() != 2 and nav_on():
		var hdx: float = goal.x - from_p.x
		var hdz: float = goal.z - from_p.z
		if hdx * hdx + hdz * hdz <= ROUTE_SHORT_HOP_M * ROUTE_SHORT_HOP_M \
				and not army.nav_line_blocked(from_p.x, from_p.z, goal.x, goal.z, clear):
			nav_last_ok = true
			route_short_hops += 1
			return out
	var hw: float = squad_half_w(sid)
	# ── БРОД С ГЛУБИНОЙ (18.12.2026, ford_keep_depth) ───────────────────────
	# Вход и выход считались только по смещению бойца ВДОЛЬ русла (lane_dz):
	# все шеренги колонки получали одну точку, и стоило голове упереться во
	# врага на том берегу — задние ряды складывались на передних (сейв
	# 18.12: 60 целей хода в пятне 1.2-1.5 м при разметке 2.6 м). Теперь обе
	# точки сдвинуты на смещение бойца ПОПЕРЁК русла — строй переносится
	# целиком, как и по полосе. Полоса брода проходима, точка в русле законна;
	# сдвиг, легший в непроходимое (лес, дом у берега), не применяется
	if ford.size() == 2 and _Opt.ford_keep_depth and sid > 0:
		var fdx: float = clampf(lat.x, -FORD_DEPTH_MAX, FORD_DEPTH_MAX)
		if absf(fdx) > 0.05:
			var fa: Vector3 = ford[0]
			var fb: Vector3 = ford[1]
			if passable_mask() == 0 or (is_passable(fa.x + fdx, fa.z) and is_passable(fb.x + fdx, fb.z)):
				ford[0] = Vector3(fa.x + fdx, fa.y, fa.z)
				ford[1] = Vector3(fb.x + fdx, fb.y, fb.z)
				ford_depth_shifts += 1
	if ford.size() == 2:
		var l1: PackedVector3Array = squad_leg(sid, from_p, ford[0], lat, clear, false)
		if _Opt.sys_meter:
			var _f1: int = Time.get_ticks_usec(); _Opt.sys_add("br_fleg1", _f1 - _bt); _bt = _f1
		out.append_array(_route_dry(_nav_spread(from_p, l1, lat, clear, hw)))
		if _Opt.sys_meter:
			var _f2: int = Time.get_ticks_usec(); _Opt.sys_add("br_fspr1", _f2 - _bt); _bt = _f2
		route_ford_entry = out.size()
		out.append(ford[0])
		out.append(ford[1])
		var l2: PackedVector3Array = squad_leg(sid, ford[1], goal, lat, clear, false)
		if _Opt.sys_meter:
			var _f3: int = Time.get_ticks_usec(); _Opt.sys_add("br_fleg2", _f3 - _bt); _bt = _f3
		out.append_array(_route_dry(_nav_spread(ford[1], l2, lat, clear, hw)))
		if _Opt.sys_meter:
			_Opt.sys_add("br_fspr2", Time.get_ticks_usec() - _bt)
	else:
		var r0: PackedVector3Array = squad_leg(sid, from_p, goal, lat, clear, false)
		if _Opt.sys_meter:
			var _b2: int = Time.get_ticks_usec(); _Opt.sys_add("br_nav", _b2 - _bt); _bt = _b2
		out.append_array(_route_dry(_nav_spread(from_p, r0, lat, clear, hw)))
		if _Opt.sys_meter:
			_Opt.sys_add("br_spread", Time.get_ticks_usec() - _bt)
	return out

## ── МАРШРУТ ОДИН НА ОТРЯД — ОТ ЦЕНТРА, А НЕ ОТ КАЖДОГО (ТЗ 19.09.2026, п. 2)
## Ячейка 16 м унифицировала маршрут лишь пока отряд не стоял на её границе:
## круглое плато обходится и слева, и справа почти одинаково, и половина
## отряда получала левый обход, половина — правый (qa_cliff_bypass C: ширина
## отряда 5 → 43 м, «затор у выступа» на скриншоте — две половины встречаются
## за плато). Теперь дорога строится ОДИН РАЗ от ЦЕНТРА отряда к центру цели
## (цель бойца минус его смещение lat; при общей цели — она сама), кэш на
## SQUAD_ROUTE_FRAMES по отряду и ячейке цели, боец получает ту же нить,
## разнесённую своим смещением (_nav_spread). Первый угол не виден с его
## точки (ствол, выступ) — личный обход ДО него, а не своя дорога
var _squad_route_cache: Dictionary = {}
## Группы Attack-Move (ТЗ 28.10.2026, пятое письмо): sid → номер группы клика
## и номер группы → медиана центров её отрядов (ведёт SquadCommander). Дорога
## отряда в группе строится от центра ГРУППЫ — все отряды клика идут в один
## проход, а не фланги в разные (ручка am_group_route)
var am_group_of: Dictionary = {}
var am_group_centre: Dictionary = {}
var am_group_legs_skipped: int = 0
## Срезанных углов нити «за спиной» (Unit.command_move, ТЗ 03.11.2026)
var nav_backsteps_cut: int = 0
var am_group_legs: int = 0
var _squad_route_frame: int = -1
const SQUAD_ROUTE_FRAMES := 120
## Полуширина строя для отжима углов отрядной дороги: половина NAV_LAT_MAX —
## угол уходит от стены на неё, и внутренний ряд колонны идёт на своём
## отступе (qa_cliff_bypass: без него NavSpread половинил сдвиг у стены, и
## блок 4 в ряд сжимался до 2.4 м за углом)
const SQUAD_ROUTE_HALF_W := 3.5
## Насколько широкая дорога отряда вправе быть длиннее узкой, пока край строя
## идёт по ней (дальше — обход в другой проход, отряд шёл бы двумя рукавами)
const SQUAD_WIDE_DETOUR := 1.10
## Дальше этого от центра отряда начало ноги — не «отряд», а точка маршрута
## (выход из брода): дорога строится от неё
const SQUAD_LEG_FAR := 16.0
var squad_wide_fallbacks: int = 0

func _route_len(from_p: Vector3, pts: PackedVector3Array) -> float:
	var l := 0.0
	var prev: Vector3 = from_p
	for q in pts:
		l += Vector2(q.x - prev.x, q.z - prev.z).length()
		prev = q
	return l

func squad_leg(sid: int, from_p: Vector3, goal: Vector3, lat: Vector2, clear: float, shared_goal: bool) -> PackedVector3Array:
	if sid <= 0 or not nav_on():
		return nav_route(from_p, goal, clear)
	var c: Vector2 = squad_centre_xz(sid)
	if c.x == INF:
		return nav_route(from_p, goal, clear)
	# ── ОТСТАВШИЙ ИДЁТ СВОЕЙ ДОРОГОЙ (разбор партии 27.10.2026) ─────────────
	# Дорога отряда строится от его центра и разносится на смещение бойца, а
	# разнос не шире NAV_LAT_MAX. Боец, оторвавшийся дальше (подзыв
	# сплочённости, смыкание разъехавшихся постов), получал углы, сдвинутые
	# на 6 м вместо его 12-22: шёл к чужому углу, разворачивался к следующему
	# и ходил кругами в десятке метров от своих (qa_tz1027 C: 25 с, отрыв
	# 22 м не сократился). Он не в колонне — дорога ему своя
	if _Opt.straggler_own_leg and lat.length() > NAV_LAT_MAX:
		return nav_route(from_p, goal, clear)
	var f: int = Engine.get_physics_frames()
	if f - _squad_route_frame >= SQUAD_ROUTE_FRAMES:
		_squad_route_cache.clear()
		_squad_route_frame = f
	var goal_c: Vector3 = goal if shared_goal else Vector3(goal.x - lat.x, 0.0, goal.z - lat.y)
	var from_c := Vector3(c.x, 0.0, c.y)
	# ── НОГА НЕ ОТ ТОГО МЕСТА, ГДЕ СТОИТ ОТРЯД (ТЗ 12.10.2026) ────────────────
	# build_route зовёт вторую ногу ОТ ВЫХОДА ИЗ БРОДА, а дорога строилась от
	# ЦЕНТРА отряда, который ещё на этом берегу: боец переходил брод, шёл назад
	# к началу нити на старом берегу и переходил реку снова (зонд qa_tz1012/
	# Probe: туши 25 с шли полным шагом, не приближаясь к цели, — «резко
	# тормозят»). Начало ноги далеко от центра — дорога строится от него
	if Vector2(from_p.x - c.x, from_p.z - c.y).length() > SQUAD_LEG_FAR:
		from_c = Vector3(from_p.x - lat.x, 0.0, from_p.z - lat.y)
	elif _Opt.am_group_route and not am_group_of.is_empty():
		# ── ОДНА ДОРОГА НА ГРУППУ [A] (ТЗ 28.10.2026, пятое письмо) ────────
		# Дорога от центра отряда вела фланги в РАЗНЫЕ проходы стены (зонд
		# qa_am_map D: разрыв 52 м, увод 22-32 м). От центра группы A* у всех
		# отрядов выбирает один проход; цель у каждого своя (последняя точка)
		var gc: Variant = am_group_centre.get(int(am_group_of.get(sid, 0)))
		if gc != null:
			# ── ЦЕНТР ГРУППЫ — ТОЛЬКО РЯДОМ И НЕ ПОЗАДИ (ТЗ 03.11.2026, п. 4)
			# Повторный [A] строит марш ДО перерегистрации группы, и отряд,
			# ушедший вперёд, получал нить от медианы прежней группы — позади
			# себя: первый угол за спиной, «шаг назад перед маршем». Дальний
			# или отставший центр группы дорогу не задаёт
			var gcv: Vector3 = gc as Vector3
			var ok_gc := true
			if _Opt.nav_no_backstep:
				var gdx: float = gcv.x - from_c.x
				var gdz: float = gcv.z - from_c.z
				if gdx * gdx + gdz * gdz > SQUAD_LEG_FAR * SQUAD_LEG_FAR:
					ok_gc = false
				elif gdx * (goal_c.x - from_c.x) + gdz * (goal_c.z - from_c.z) < 0.0:
					ok_gc = false
			if ok_gc:
				from_c = gcv
				am_group_legs += 1
			else:
				am_group_legs_skipped += 1
	# ── ПОЛОСА ОТРЯДА ШИРИНОЙ В СМЕЩЕНИЕ БОЙЦА (ТЗ 19.09.2026, единство строя)
	# Дорога центра считалась свободной, пока свободна ПРЯМАЯ центра; фланг,
	# упиравшийся в башню, строил свою дорогу — и обходил её с другой стороны
	# (стенд qa_building_navigation: 129 проб расщепления). Полуширина
	# полосы — по смещению бойца, двумя ступенями (кэш по ступени): задела
	# дом — A* от центра, и весь отряд огибает его с одной стороны
	var hw: float = SQUAD_ROUTE_HALF_W if lat.length() <= SQUAD_ROUTE_HALF_W else NAV_LAT_MAX
	var key: int = _nav_key(from_c, goal_c) + _nav_cls(clear) + (sid << 54) + (1 << 53 if hw > SQUAD_ROUTE_HALF_W else 0)
	var got: Variant = _squad_route_cache.get(key)
	var pts: PackedVector3Array
	if got != null:
		pts = got
	else:
		pts = nav_route(from_c, goal_c, clear, hw)
		# ── УЗКОСТЬ: ШИРОКАЯ ПОЛОСА НЕ ВЛЕЗЛА — ВЕСЬ ОТРЯД ИДЁТ УЗКОЙ ────────
		# (ТЗ 10.10.2026, блок 2; замер qa_campaign: бойцы с краю строя
		# получали дорогу полосой NAV_LAT_MAX, она не проходила в проход
		# лесной стены, и A* уводил их во ВТОРОЙ проход — отряд шёл двумя
		# рукавами, хвост в 40-65 м). Если широкая дорога заметно длиннее
		# узкой, край строя идёт по узкой: разнос (_nav_spread) сам ужимает
		# смещение у стенок прохода и раздвигает обратно за ним
		if hw > SQUAD_ROUTE_HALF_W:
			var key_n: int = _nav_key(from_c, goal_c) + _nav_cls(clear) + (sid << 54)
			var got_n: Variant = _squad_route_cache.get(key_n)
			var narrow: PackedVector3Array
			if got_n != null:
				narrow = got_n
			else:
				narrow = nav_route(from_c, goal_c, clear, SQUAD_ROUTE_HALF_W)
				_squad_route_cache[key_n] = narrow
			if not narrow.is_empty() and (pts.is_empty()
					or _route_len(from_c, pts) > _route_len(from_c, narrow) * SQUAD_WIDE_DETOUR + 6.0):
				pts = narrow
				squad_wide_fallbacks += 1
		_squad_route_cache[key] = pts
	if pts.is_empty():
		# Центру и полосе дорога прямая — бойцу с края может и не быть
		# (ствол, выступ скалы): личный обход
		# Своя прямая свободна — обхода нет, без ключей кэша и A* по ячейкам
		# 16 м (ТЗ 14.11.2026, order_batch: 1290 бойцов приказа — 67 A* и
		# ~60 мкс на бойца ради ответа «иди прямо»)
		if _Opt.order_batch and not army.nav_line_blocked(from_p.x, from_p.z, goal.x, goal.z, clear):
			nav_last_ok = true
			return PackedVector3Array()
		return nav_route(from_p, goal, clear)
	if nav_blocked(from_p, pts[0], clear):
		# КОПИЯ, А НЕ КЭШ: Packed-массивы в GDScript идут по ссылке, и
		# append_array дописывал отрядную нить В КЭШИРОВАННЫЙ личный обход —
		# каждый следующий боец получал его длиннее на нить (3, 5, 7 … 25
		# точек), и половина отряда, дойдя до цели, шла назад по «второму
		# кругу» (стенд qa_building_navigation: центр отряда уезжал на 40 м)
		var pre: PackedVector3Array = nav_route(from_p, pts[0], clear).duplicate()
		if not pre.is_empty():
			pre.append_array(pts)
			return pre
	nav_last_ok = true      # дорога отряда есть — «тупика» у бойца нет
	return pts

## ── ПРЕДОТБОР БИЛЕТА ПРОХОДА ОТРЯДОМ (ТЗ 14.11.2026, order_batch) ─────────
## Приказ игрока каждому бойцу сканировал «чужое тело на длине руки»
## (Unit._find_nearest_enemy_in_range: сетка + перебор зданий, 26 мкс), и
## на 1290 бойцах это 33 мс одного кадра. Ответ «никого» одинаков для всего
## отряда, стоящего вдали от врага: охват отряда (полудиагональ рамки
## бойцов) + reach по грубой сетке ядра (её «нет» — точное «нет») и снимку
## чужих построек. true — сканировать не нужно; кэш на физкадр по отряду
var _sq_nofoe: Dictionary = {}
var _sq_nofoe_frame: int = -1
var squad_nofoe_hits: int = 0
func squad_no_foe_within(sid: int, faction: int, reach: float) -> bool:
	if sid <= 0 or army == null:
		return false
	var f: int = Engine.get_physics_frames()
	if f != _sq_nofoe_frame:
		_sq_nofoe.clear()
		_sq_nofoe_frame = f
	var got: Variant = _sq_nofoe.get(sid)
	if got != null:
		if bool(got):
			squad_nofoe_hits += 1
		return got
	var res := false
	var sqv: Variant = squads.get(sid)
	if sqv != null:
		var x0 := INF; var x1 := -INF; var z0 := INF; var z1 := -INF
		for m in ((sqv as Dictionary)["members"] as Array):
			if not is_instance_valid(m):
				continue
			var p: Vector3 = (m as Node3D).global_position
			x0 = minf(x0, p.x); x1 = maxf(x1, p.x)
			z0 = minf(z0, p.z); z1 = maxf(z1, p.z)
		if x0 <= x1:
			var cx: float = (x0 + x1) * 0.5
			var cz: float = (z0 + z1) * 0.5
			var r: float = Vector2(x1 - x0, z1 - z0).length() * 0.5 + reach + 0.5
			res = not army.enemy_near(cx, cz, faction, r)
			if res:
				var snap: Array = enemy_buildings_snapshot(faction)
				var bxz: PackedFloat32Array = snap[1]
				var nb: int = (snap[0] as Array).size()
				for i in range(nb):
					var dx: float = bxz[i * 2] - cx
					var dz: float = bxz[i * 2 + 1] - cz
					if dx * dx + dz * dz < r * r:
						res = false
						break
	_sq_nofoe[sid] = res
	if res:
		squad_nofoe_hits += 1
	return res

## РАЗНОС — ОДНИМ ВЫЗОВОМ ЯДРА (аудит 19.09.2026): прежний обход делал по два
## перехода границы на каждую точку маршрута каждого бойца (90-155 мкс на
## command_move в раздаче орды). Формула — ArmyCore.NavSpread, та же
## ── ПОЛУШИРИНА СТРОЯ ДЛЯ УЖИМА В КОРИДОРЕ (ТЗ 05.11.2026, nav_pinch) ──────
## NavSpread ужимает смещения по ширине коридора относительно maxOff; с общим
## NAV_LAT_MAX строй в 10 колонн (5.5 м) в проходе 6 м сжимался вдвое, не
## влезая и так: медиана отряда уходила вперёд, среднее отставало, и смыкание
## «по месту» ставило разметку в 12 м от точки (qa_tz1103 C4). Полуширина —
## радиус разметки от её центра (чуть больше поперечной, курс не нужен), кэш
## по отряду на срок отрядной дороги. Без отряда — NAV_LAT_MAX, как было
var _squad_hw_cache: Dictionary = {}
var _squad_hw_frame: int = -1
func squad_half_w(sid: int) -> float:
	if sid <= 0:
		return NAV_LAT_MAX
	var f: int = Engine.get_physics_frames()
	if f - _squad_hw_frame >= SQUAD_ROUTE_FRAMES:
		_squad_hw_cache.clear()
		_squad_hw_frame = f
	var got: Variant = _squad_hw_cache.get(sid)
	if got != null:
		return float(got)
	var hw: float = NAV_LAT_MAX
	var sq: Variant = squads.get(sid)
	if sq != null:
		var sl: Variant = (sq as Dictionary).get("slots")
		if sl != null and not (sl as Array).is_empty():
			var c := Vector3.ZERO
			for p0 in (sl as Array):
				c += p0 as Vector3
			c /= float((sl as Array).size())
			var r2 := 0.0
			for p1 in (sl as Array):
				var dx: float = (p1 as Vector3).x - c.x
				var dz: float = (p1 as Vector3).z - c.z
				r2 = maxf(r2, dx * dx + dz * dz)
			hw = clampf(sqrt(r2) + 0.5, 1.0, NAV_LAT_MAX)
	_squad_hw_cache[sid] = hw
	return hw

func _nav_spread(from_p: Vector3, pts: PackedVector3Array, lat: Vector2, clear: float = 1.5, max_off: float = NAV_LAT_MAX) -> PackedVector3Array:
	if pts.is_empty() or (absf(lat.x) < 0.05 and absf(lat.y) < 0.05):
		return pts
	if not nav_on():
		return pts
	var n: int = pts.size()
	var flat := PackedFloat32Array()
	flat.resize(n * 2)
	for i in range(n):
		flat[i * 2] = pts[i].x
		flat[i * 2 + 1] = pts[i].z
	var sp: PackedFloat32Array = army.nav_spread(flat, from_p.x, from_p.z, lat.x, lat.y, max_off, clear)
	var out := PackedVector3Array()
	out.resize(n)
	for i in range(n):
		out[i] = Vector3(sp[i * 2], 0.0, sp[i * 2 + 1])
	return out

## ── ПРОХОДИМОСТЬ ТОЧКИ: ОДИН ПРЕДИКАТ, ОДИН ПЕРЕХОД В ЯДРО (аудит 22.10.2026) ─
## Четыре источника непроходимости — скала/лес-стена (is_cliff), вода
## (is_water), фундамент (in_building), просвет лесной стены (nav_pocket).
## Прежде каждое место проверки собирало их набор само, и наборы разошлись:
## поиск проверял воду только на кольцах, а _sweep_trapped судил пост и цель
## хода одной скалой — вынесенного бойца строй тянул обратно в просвет.
## Теперь «проходимо» — ТОЛЬКО is_passable / nearest_passable; правило
## считает ядро (ArmyCore.Passable / NearestPassable) по маске включённых
## источников, которую знает GDScript (границы мира, ручки). Совпадение
## маски ядра с четырьмя предикатами по одному стережёт
## qa_session_audit_1022 блок E.
const PASS_CLIFF := 1
const PASS_WATER := 2
const PASS_BLD := 4
const PASS_POCKET := 8
const PASS_LAKE := 16
func passable_mask() -> int:
	if not world_bounds_enabled or army == null:
		return 0
	var m: int = 0
	if cliff_cells > 0:
		m |= PASS_CLIFF
	if main != null:
		m |= PASS_WATER
		if bool(main.LAKE_ENABLED):
			m |= PASS_LAKE
	if _Opt.building_obstacles or fort_solid:
		m |= PASS_BLD
	if _Opt.nav_pocket_out:
		m |= PASS_POCKET
	return m

func is_passable(x: float, z: float) -> bool:
	var m: int = passable_mask()
	if m == 0:
		return true
	return army.passable(x, z, m, BLD_TARGET_CLEAR, NAV_POCKET_BLD_PAD, self)

## Ближайшая проходимая точка (is_passable): кольцами по CLIFF_SEARCH_STEP до
## CLIFF_SEARCH_R, весь обход — в ядре одним вызовом (прежде 4-6 переходов на
## КАЖДУЮ пробу: до ~1900 проб и десятков мс на вызов при неудаче).
## НЕ НАШЛАСЬ — Vector2.INF (проверять `is_finite()`), а не исходная точка:
## вызывающий обязан решить сам, что делать с непроходимой точкой. Промах
## считается (`passable_misses`) и уходит в телеметрию событием
## `passable_miss` не чаще раза в PASSABLE_MISS_TELL_MS (сводка за окно).
## `lim_x`/`lim_z` — пределы поиска (|x|, |z|): у кромки карты ближайшее
## свободное лежит за зажимом отрядного приказа, и зажим вернул бы точку в
## те же стволы (угол карты в лесной кромке, qa_tz0928 A2).
## `who` — кто спросил (NP_WHO_*), для телеметрии промахов
const CLIFF_SEARCH_STEP := 1.0
const CLIFF_SEARCH_R := 24.0
const NP_WHO_OTHER := 0
const NP_WHO_TRAP := 1
const NP_WHO_SQUAD := 2
const NP_WHO_LAND := 3
const NP_WHO_UNSTICK := 4
const NP_WHO_NAMES := ["other", "trap", "squad", "land", "unstick"]
const PASSABLE_MISS_TELL_MS := 5000
var passable_misses: int = 0          # стендам и телеметрии (накопленный)
var _np_miss_window: int = 0
var _np_miss_tell_ms: int = -1000000
func nearest_passable(x: float, z: float, lim_x: float = INF, lim_z: float = INF,
		who: int = NP_WHO_OTHER) -> Vector2:
	var m: int = passable_mask()
	if m == 0:
		return Vector2(x, z)
	var f: Vector2 = army.nearest_passable(x, z, lim_x, lim_z, m, BLD_TARGET_CLEAR,
		NAV_POCKET_BLD_PAD, CLIFF_SEARCH_STEP, CLIFF_SEARCH_R, self)
	if not f.is_finite():
		_note_passable_miss(x, z, who)
	elif absf(f.x - x) + absf(f.y - z) > 0.05:
		# Счётчик срабатываний страховки (ТЗ 23.11.2026): точку пришлось
		# вынести; «карман» — непроходима ТОЛЬКО битом просвета лесной стены
		np_moves[clampi(who, 0, NP_WHO_NAMES.size() - 1)] += 1
		if m & PASS_POCKET and army.passable(x, z, m & ~PASS_POCKET, BLD_TARGET_CLEAR, NAV_POCKET_BLD_PAD, self):
			np_pocket_moves += 1
	return f

## Выносов точки по просителю (NP_WHO_*) и из них — только из-за кармана
## лесной стены (nav_pocket_out); стендам (scripts/qa/SafetyCounters.gd)
var np_moves: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0])
var np_pocket_moves: int = 0

## ── ТОЧКА ВЫХОДА БОЙЦА ИЗ НЕПРОХОДИМОГО (лог партии 23.10.2026) ─────────
## Одна на вызволение (Unit._unstick) и вынос из стволов (_sweep_trapped).
## Вызволение ставило бойца РОВНО на кромку — первую проходимую пробу кольца,
## а соседей по затору — в одну и ту же точку (лог: по 2-3 бойца на
## одинаковых координатах у стены базы красных, x≈−127, z≈29); расталкивание
## вдавливало их обратно в просвет стены, и через секунду — новое вызволение.
## Теперь: EXIT_PAD за кромку по направлению выноса и разнос по касательной от
## salt (номер бойца) — каждая проба тем же предикатом is_passable; не
## прошла ни одна — сама найденная точка. INF — проходимого нет вовсе
const EXIT_PAD := 0.5
const EXIT_SPREAD := 0.6
func passable_exit(x: float, z: float, who: int, salt: int) -> Vector2:
	var free: Vector2 = nearest_passable(x, z, INF, INF, who)
	if not free.is_finite():
		return free
	var d := Vector2(free.x - x, free.y - z)
	if d.length() < 0.05:
		return free
	var n: Vector2 = d.normalized()
	if not _Opt.unstick_exit_pad:
		# Прежнее: вызволение — ровно на кромку, вынос из стволов — полметра
		if who != NP_WHO_TRAP:
			return free
		var o: Vector2 = free + n * EXIT_PAD
		return o if is_passable(o.x, o.y) else free
	var t: Vector2 = Vector2(-n.y, n.x) * (float(absi(salt) % 7 - 3) / 3.0) * EXIT_SPREAD
	var c1: Vector2 = free + n * EXIT_PAD + t
	if is_passable(c1.x, c1.y):
		return c1
	var c2: Vector2 = free + n * EXIT_PAD
	if is_passable(c2.x, c2.y):
		return c2
	return free

func _note_passable_miss(x: float, z: float, who: int) -> void:
	passable_misses += 1
	_np_miss_window += 1
	var now: int = Unit.game_ms()
	if now - _np_miss_tell_ms < PASSABLE_MISS_TELL_MS:
		return
	_np_miss_tell_ms = now
	tm_event("passable_miss", {"n": _np_miss_window, "total": passable_misses,
		"who": String(NP_WHO_NAMES[clampi(who, 0, NP_WHO_NAMES.size() - 1)]),
		"at": [snappedf(x, 0.1), snappedf(z, 0.1)]})
	_np_miss_window = 0

## ── ПРОСВЕТ В ЛЕСНОЙ СТЕНЕ — ТОЖЕ СТЕНА (аудит партии 22.10.2026) ─────────
## Лес-стена лежит в маске скал СТВОЛАМИ (круг на дерево), между стволами
## маска свободна, а клетка навигации (NAV_CELL 2 м) закрыта целиком. Точка в
## таком просвете проходила проверку is_cliff, но дойти до неё нельзя: со всех
## сторон стволы, A* туда дороги не знает. Лог партии 22.10: посты красных
## отрядов у своей базы (x≈−192, z≈26-28) легли в полосу стены
## (z 20-30.6) — 49-55 вызволений на отряд, 48 «сдач» в одной клетке.
## У стены здания клетка закрыта законно (ворота, сдача ресурсов у фасада —
## «концы нити у стены прощаются»), там точка не трогается
const NAV_POCKET_BLD_PAD := 2.5
func nav_pocket(x: float, z: float) -> bool:
	if not world_bounds_enabled or army == null or not _Opt.nav_pocket_out:
		return false
	if army.nav_free(x, z):
		return false
	if (_Opt.building_obstacles or fort_solid) and army.obstacle_count() > 0 and army.bld_depth(x, z, NAV_POCKET_BLD_PAD) > 0.0:
		return false
	return true

## ── ТОЧКА ПРИКАЗА ВНУТРИ ФУНДАМЕНТА НЕДОСТИЖИМА, КАК В ВОДЕ ─────────────────
## Клик по дому, флажок сбора на крыше, разметка отряда, легшая на стену:
## боец упёрся бы в фундамент, а порог прибытия не сошёлся бы никогда
## (qa_rally2 F3 после коллизий зданий: «вечная ходьба» у стены). Точка
## выносится наружу тем же поиском по кольцам, что у скал; зазор — тело
## бойца плюс запас, чтобы стоять, а не упираться
const BLD_TARGET_CLEAR := 0.4

func in_building(x: float, z: float) -> bool:
	if not world_bounds_enabled or army == null or not (_Opt.building_obstacles or fort_solid):
		return false
	if army.obstacle_count() <= 0:
		return false
	return army.bld_depth(x, z, BLD_TARGET_CLEAR) > 0.0

## Точка, зажатая в границы карты (Vector2 = x/z). Через неё проходит каждое
## перемещение юнита: за край мира не выходит никто и никогда.
## ГОРЯЧИЙ ПУТЬ — держать без вызовов наружу
## «Вне карты — не существует» (ТЗ 17.12.2026, ручка map_bounds_strict): точка с
## запасом pad лежит внутри полотна карты (полуоси Main, без отступа кромки).
## Границы сняты (стенды) или мира нет — внутри всё
func inside_map(x: float, z: float, pad: float = 0.0) -> bool:
	if not world_bounds_enabled or main == null or map_lim_x >= 1e8:
		return true
	return absf(x) <= float(main.MAP_HALF_X) - pad and absf(z) <= float(main.MAP_HALF_Z) - pad

func clamp_to_map(x: float, z: float) -> Vector2:
	if not world_bounds_enabled:
		return Vector2(x, z)
	return Vector2(clampf(x, -map_lim_x, map_lim_x),
		clampf(z, -map_lim_z, map_lim_z))

# ═════════════════════════════════════════════════════════════════════════════
# «ЯРОСТНАЯ АТАКА» ОТРЯДОМ: ОТКАТ, РУЧНОЙ ВЫЗОВ И САМОЗАПУСК (ТЗ 23.10.2026, п. 6)
#
# Приём мечника (warrior_1d) — серия ударов с рывком. Прежде он вызывался
# только двойным ПКМ и без отката: каждым двойным кликом заново. Теперь
# откат на ОТРЯД (RAGE_ABILITY_COOLDOWN_SEC), вызов — двойной ПКМ или [R], а
# отряд с включённым приёмом запускает его сам на первом ударе в ближнем бою
# (Warrior._on_attack_fired) — в том числе в Attack-Move. Кнопка приёма на
# панели показывает откат кругом (HUD, «радар»)
# ═════════════════════════════════════════════════════════════════════════════
const RAGE_ABILITY_COOLDOWN_SEC := 30.0
const RAGE_NODE := "warrior_1d"
## ТЗ 09.11.2026 (третье письмо): приём есть и у двуручника — узел кузницы
## свой у каждого рода, поведение — у подкласса (Warrior / Swordsman
## .start_rage_dash). Тип отряда → узел; один писатель для HUD, [R], двойного
## ПКМ и самозапуска
const RAGE_NODES := {"warrior": RAGE_NODE, "swordsman": "swordsman_1d"}
var rage_auto_starts: int = 0
var rage_hand_starts: int = 0

## Узел «Яростной атаки» этого рода войск ("" — приёма у рода нет)
static func rage_node_of(utype: String) -> String:
	var v: Variant = RAGE_NODES.get(utype)
	return String(v) if v != null else ""

static func is_rage_node(nid: String) -> bool:
	return RAGE_NODES.values().has(nid)

## 0 — готово, 1 — только что сработал
func squad_rage_cd_frac(sid: int) -> float:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return 0.0
	var left: int = int((sqv as Dictionary).get("rage_ready_ms", 0)) - Unit.game_ms()
	if left <= 0:
		return 0.0
	return clampf(float(left) / (RAGE_ABILITY_COOLDOWN_SEC * 1000.0), 0.0, 1.0)

## ── СРЫВ СТЕНЫ ЩИТОВ ВСЕМ ОТРЯДОМ (ТЗ 15.11.2026, ручка wall_charge) ─────
## Мечники в «Защите», которым игрок приказал атаковать бойца, идут строем под
## щитами; когда ближайший из них подошёл к отряду-цели на рубеж (10 м с
## «Яростной атакой», 6 м без неё), ВЕСЬ отряд одним тактом переходит в
## «вольно», убирает щиты и рвётся в рывок (Warrior.start_wall_charge).
## «Защита» возвращается сама, когда отряд WALL_CHARGE_RESTORE_MS не в бою
var wall_charge_dist: float = 10.0        # рубеж срыва с «Яростной атакой», м
var wall_charge_light_dist: float = 6.0   # без неё
const WALL_CHARGE_TICK_MS := 150
const WALL_CHARGE_RESTORE_MS := 4000
const WALL_CHARGE_ARM_MS := 90000
var _wall_armed: Dictionary = {}     # sid → {t, foe, ms}
var _wall_restore: Dictionary = {}   # sid → {ms (сработал), calm (с какого мс тихо)}
var _wall_next_ms: int = 0
var wall_charge_full: int = 0        # стендам
var wall_charge_light: int = 0

## Отряд идёт маршем с боем ([A])
func squad_under_am(sid: int) -> bool:
	if main == null or not is_instance_valid(main) or main.selection_manager == null:
		return false
	var sc = main.selection_manager.squad_commander()
	return sc != null and (sc.attack_move_dest(sid) as Vector3).is_finite()

func wall_charge_arm(sid: int, target: Node) -> void:
	var v: Variant = _wall_armed.get(sid)
	if v != null:
		(v as Dictionary)["t"] = target
		(v as Dictionary)["ms"] = Unit.game_ms()
		return
	_wall_armed[sid] = {"t": target, "foe": (target as Unit).squad_id, "ms": Unit.game_ms()}

func _sweep_wall_charge() -> void:
	var now: int = Unit.game_ms()
	if now < _wall_next_ms:
		return
	_wall_next_ms = now + WALL_CHARGE_TICK_MS
	for sid_v in _wall_armed.keys():
		var sid: int = int(sid_v)
		var a: Dictionary = _wall_armed[sid]
		var sqv: Variant = squads.get(sid)
		if sqv == null or now - int(a["ms"]) > WALL_CHARGE_ARM_MS or squad_panicked(sid):
			_wall_armed.erase(sid)
			continue
		# Приказ сменился (ход, стоп) — учёт снят
		var o: Variant = squad_orders.get(sid)
		var am: bool = _Opt.wall_charge_am and squad_under_am(sid)
		if not am and (o == null or int((o as Dictionary).get("kind", -1)) != ORDER_ATTACK):
			# метку атаки клик ставит ПОСЛЕ раздачи бойцам — дать ей такт
			if now - int(a["ms"]) > 400:
				_wall_armed.erase(sid)
			continue
		var foe_sid: int = int(a["foe"])
		var foes: Array = []
		var fq: Variant = squads.get(foe_sid) if foe_sid > 0 else null
		if fq != null:
			for f in (fq as Dictionary)["members"]:
				if f != null and is_instance_valid(f) and not (f as Unit).is_dead():
					foes.append(f)
		elif is_instance_valid(a["t"]) and not (a["t"] as Unit).is_dead():
			foes.append(a["t"])
		if foes.is_empty():
			_wall_armed.erase(sid)
			continue
		var sq: Dictionary = sqv
		var rnode: String = rage_node_of(String(sq.get("type", "")))
		var full: bool = not rnode.is_empty() and squad_has_ability(sid, rnode) \
			and squad_ability_on(sid, rnode) \
			and (not _Opt.rage_cooldown or now >= int(sq.get("rage_ready_ms", 0)))
		var lim: float = (wall_charge_dist if full else wall_charge_light_dist) * _Opt.rush_range_k
		var lim2: float = lim * lim
		var men: Array = []
		var held := true
		var near := false
		for m in (sq["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var u := m as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			men.append(u)
			if not u._stance_holds_ground():
				held = false
			if near:
				continue
			var up: Vector3 = u.global_position
			for f2 in foes:
				var fp: Vector3 = (f2 as Unit).global_position
				var dx: float = fp.x - up.x
				var dz: float = fp.z - up.z
				if dx * dx + dz * dz <= lim2:
					near = true
					break
		if men.is_empty() or not held:
			_wall_armed.erase(sid)
			continue
		if not near:
			continue
		# ── СРЫВ: весь отряд одним тактом ──────────────────────────────────
		_wall_armed.erase(sid)
		# ТЗ 19.11.2026, п. 5: облегчённая серия — тоже приём с откатом; на
		# откате отряд идёт в бой без рывка (стойка «вольно», цель — как была)
		var cd_on: bool = _Opt.ability_cd_strict and now < int(sq.get("rage_ready_ms", 0))
		if full:
			squad_start_rage(sid, false)
			wall_charge_full += 1
		elif not cd_on:
			wall_charge_light += 1
			if _Opt.ability_cd_strict:
				sq["rage_ready_ms"] = now + int(RAGE_ABILITY_COOLDOWN_SEC * 1000.0)
		_wall_restore[sid] = {"ms": now, "calm": 0}
		for u2 in men:
			var w := u2 as Unit
			var t2: Node3D = null
			if w.attack_target != null and is_instance_valid(w.attack_target) \
					and w.attack_target is Unit and not (w.attack_target as Unit).is_dead():
				t2 = w.attack_target
			else:
				t2 = squad_pick_member(foe_sid, w.global_position, foes[0]) if foe_sid > 0 else foes[0]
			w.set_stance("attack")
			if w.has_method("start_wall_charge") and not cd_on:
				w.call("start_wall_charge", full)
			if t2 != null and is_instance_valid(t2):
				w.command_attack(t2, true, true, not am)
				if not cd_on:
					w.start_ease_rush(t2)
		on_squad_stance(sid, "attack")
		if not am and o != null:
			squad_note_order(sid, ORDER_ATTACK, (o as Dictionary).get("pos", Vector3.ZERO), (o as Dictionary).get("target"))
	# ── Возврат «Защиты» после боя ─────────────────────────────────────────
	for sid_r in _wall_restore.keys():
		var sr: int = int(sid_r)
		var r: Dictionary = _wall_restore[sr]
		var sq2: Variant = squads.get(sr)
		if sq2 == null:
			_wall_restore.erase(sr)
			continue
		if now - int(r["ms"]) < WALL_CHARGE_RESTORE_MS or squad_in_combat(sr):
			r["calm"] = 0
			continue
		if int(r["calm"]) == 0:
			r["calm"] = now
			continue
		if now - int(r["calm"]) < WALL_CHARGE_RESTORE_MS:
			continue
		_wall_restore.erase(sr)
		# Игрок сам сменил стойку за время боя — не возвращаем
		var back := false
		for m2 in ((sq2 as Dictionary)["members"] as Array):
			if m2 == null or not is_instance_valid(m2):
				continue
			var u3 := m2 as Unit
			if u3 == null or u3.is_dead():
				continue
			if u3.stance != "attack":
				back = false
				break
			back = true
		if back:
			for m3 in ((sq2 as Dictionary)["members"] as Array):
				if m3 != null and is_instance_valid(m3) and not (m3 as Unit).is_dead():
					(m3 as Unit).set_stance("defense")
			on_squad_stance(sr, "defense")

func squad_start_rage(sid: int, auto: bool) -> bool:
	var sqv: Variant = squads.get(sid)
	if sqv == null:
		return false
	var sq: Dictionary = sqv
	var rnode: String = rage_node_of(String(sq.get("type", "")))
	if rnode.is_empty():
		return false
	if not squad_has_ability(sid, rnode) or not squad_ability_on(sid, rnode):
		return false
	var now: int = Unit.game_ms()
	if _Opt.rage_cooldown and now < int(sq.get("rage_ready_ms", 0)):
		return false
	sq["rage_ready_ms"] = now + int(RAGE_ABILITY_COOLDOWN_SEC * 1000.0)
	for m in (sq["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() \
				and (m as Unit).has_method("start_rage_dash"):
			(m as Unit).call("start_rage_dash")
	if auto:
		rage_auto_starts += 1
	else:
		rage_hand_starts += 1
	return true
