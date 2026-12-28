extends RefCounted
## НАСТРОЙКИ ПАРТИИ: ЦВЕТА ФРАКЦИЙ
## ═══════════════════════════════════════════════════════════════════════════
## Единственное место, где собраны пути к цветным ассетам. Юниты и здания
## спрашивают путь ОТСЮДА, а не склеивают строки у себя — поменяли раскладку
## папок здесь, и её подхватили все.
## Файл намеренно без class_name (как unit_stats_config.gd) — так он не зависит
## от кэша глобальных классов Godot.
##
## Подключение: const _GS := preload("res://scripts/game_settings.gd")

## Цвета, доступные для выбора. Значение — имя папки на диске.
const COLORS := ["Black", "Blue", "Purple", "Red", "Yellow"]

## Подписи для меню (в том же порядке, что COLORS)
const COLOR_LABELS := ["Чёрные", "Синие", "Фиолетовые", "Красные", "Жёлтые"]

## Цвет для подсветки в UI (рамка кнопки выбора, оттенок выделения)
const COLOR_TINTS := {
	"Black":  Color(0.30, 0.32, 0.38),
	"Blue":   Color(0.28, 0.45, 0.85),
	"Purple": Color(0.55, 0.32, 0.78),
	"Red":    Color(0.80, 0.25, 0.22),
	"Yellow": Color(0.88, 0.75, 0.20),
}

const DEFAULT_PLAYER_COLOR := "Blue"
const DEFAULT_AI_COLOR     := "Red"

## Тип юнита → имя подпапки внутри «{Цвет} Units»
const UNIT_FOLDERS := {
	"spearman": "Lancer",
	"archer":   "Archer",
	"worker":   "Pawn",
	"warrior":  "Warrior",
	"monk":     "Monk",
}

## Тип здания → имя PNG внутри «{Цвет} Buildings» (без расширения).
## Набор готовых спрайтов: Castle, Barracks, Archery, Monastery, Tower,
## House1..House3. Кузнице своей картинки в паке нет — ей отдан монастырь.
## РУДНИК КАРТИНКИ НЕ ИМЕЕТ ВОВСЕ (09.09.2026): раньше он рисовался как
## House1 — при трёх домах в меню это был бы четвёртый дом, добывающий
## золото; теперь у него процедурный вид (Mine._build_visual)
const BUILDING_SPRITES := {
	"castle":     "Castle",
	"barracks":   "Barracks",
	"archery":    "Archery",
	"smithy":     "Monastery",
	"mine":       "",
	"house":      "House1",
	"house2":     "House2",
	"house3":     "House3",
	"towncenter": "House3",
	"tower":      "Tower",
	# ТЗ 27.10.2026: свои рисунки — tools/make_market_art.py
	"market":     "Market",
	"storehouse": "Storehouse",
	# ТЗ 09.11.2026 (второе письмо): tools/make_new_building_art.py
	"stable":         "Stable",
	"siege_workshop": "SiegeWorkshop",
}

## Постройки с одной картинкой на все цвета (ТЗ 22.12.2026, набор Stronhold)
const FIXED_SPRITES := {
	"stakes":   "res://assets/environment/stronghold/stakes_b.png",
	"hedgehog": "res://assets/environment/stronghold/hedgehog_a.png",
	"citadel":  "res://assets/environment/stronghold/citadel.png",
}
const FIXED_SITE := {
	"stakes":   "res://assets/environment/stronghold/spike_fence.png",
	"hedgehog": "res://assets/environment/stronghold/spike_fence.png",
}

const _UNITS_ROOT     := "res://assets/factions/%s/units/%s Units/%s"
const _BUILDINGS_ROOT := "res://assets/factions/%s/buildings/%s Buildings/%s.png"

## ═══════════════════════════════════════════════════════════════════════════
## СТРОЙКА И РУИНЫ
## ═══════════════════════════════════════════════════════════════════════════
## Картинки стройки и руин. У Замка и у БАШНИ свои, у всех остальных — общие
## «домовые». Цвета у них нет (леса и обломки одинаковы у любой стороны),
## поэтому папка одна, а не «{Цвет} Buildings». Имя папки с опечаткой
## (process_building_destroeyrs) — оставлено как есть, чтобы не ломать пути
const _PROCESS_ROOT := "res://assets/factions/%s/icons/buildings/process_building_destroeyrs/%s.png"
## ── ВТОРОЙ КОРЕНЬ: РЯДОМ С САМИМИ ПОСТРОЙКАМИ ─────────────────────────────
## Спрайты башни (Tower_Construction / Tower_Destroyed) лежат не в папке
## «процессов», а рядом с остальными постройками. Копировать их во вторую
## папку ради единообразия НЕЛЬЗЯ: два файла с одной картинкой неминуемо
## разъедутся при первой же перерисовке, и половина игры покажет старый
const _BUILDINGS_FLAT_ROOT := "res://assets/factions/%s/buildings/%s.png"

## Ключи — ID постройки; чего нет в таблице, берёт общие «домовые» картинки.
## `root` называет, в какой из двух папок лежит файл
const PROCESS_SPRITES := {
	"castle": {"build": "Castle_Construction", "ruin": "Castle_Destroyed"},
	"house":  {"build": "House_Construction",  "ruin": "House_Destroyed"},
	# ── У БАШНИ СВОИ (заказ владельца) ────────────────────────────────────
	# «Домовая» стройка и «домовое» пепелище — широкие и низкие, а башня
	# узкая и высокая: общая картинка лежала шире самой постройки, и её
	# приходилось ужимать долей (construction_scale / ruin_scale 0.6). Со
	# своими спрайтами (128×256, ровно как сам Tower.png) доля не нужна
	"tower":  {"build": "Tower_Construction",  "ruin": "Tower_Destroyed",
		"root": "buildings"},
}

## Картинка стройки для здания building_id ("" — такой нет)
static func construction_sprite(race: String, building_id: String) -> String:
	if FIXED_SITE.has(building_id):
		return String(FIXED_SITE[building_id])
	return _process_sprite(race, building_id, "build")

## Картинка руин для здания building_id ("" — такой нет)
static func ruin_sprite(race: String, building_id: String) -> String:
	return _process_sprite(race, building_id, "ruin")

static func _process_sprite(race: String, building_id: String, kind: String) -> String:
	# СВОЙ НАБОР ИЩЕТСЯ ПО ID ПОСТРОЙКИ, а не списком исключений: заведётся
	# своя картинка у бараков — хватит строки в таблице. Чего в таблице нет,
	# берёт общие «домовые»
	var row: Dictionary = PROCESS_SPRITES.get(building_id, {})
	if row.is_empty():
		row = PROCESS_SPRITES.get("house", {})
	var name: String = String(row.get(kind, ""))
	if name.is_empty():
		return ""
	if String(row.get("root", "")) == "buildings":
		return _BUILDINGS_FLAT_ROOT % [race, name]
	return _PROCESS_ROOT % [race, name]

## Нормализует цвет: неизвестное значение схлопывается в первый доступный,
## чтобы опечатка в настройках не оставляла юнита вовсе без спрайта
static func normalize_color(color: String) -> String:
	return color if color in COLORS else String(COLORS[0])

## Папка со спрайтами юнита данного типа и цвета.
## Пример: unit_folder("humans", "Black", "spearman")
##         → res://assets/factions/humans/units/Black Units/Lancer
static func unit_folder(race: String, color: String, unit_id: String) -> String:
	var sub: String = String(UNIT_FOLDERS.get(unit_id, ""))
	if sub.is_empty():
		return ""
	return _UNITS_ROOT % [race, normalize_color(color), sub]

## Путь к спрайту здания данного типа и цвета ("" — типа нет в раскладке)
static func building_sprite(race: String, color: String, building_id: String) -> String:
	if FIXED_SPRITES.has(building_id):
		return String(FIXED_SPRITES[building_id])
	var name: String = String(BUILDING_SPRITES.get(building_id, ""))
	if name.is_empty():
		return ""
	return _BUILDINGS_ROOT % [race, normalize_color(color), name]

static func color_tint(color: String) -> Color:
	return COLOR_TINTS.get(normalize_color(color), Color.WHITE)

## ═══════════════════════════════════════════════════════════════════════════
## НАСТРОЙКИ ОТОБРАЖЕНИЯ (заказ владельца 10.09.2026, меню «Опции»)
## ═══════════════════════════════════════════════════════════════════════════
## Две ручки, обе живут на диске и читаются партией при сборке HUD и камеры:
##   show_fps  — плашка FPS в правом верхнем углу (её же переключает F3)
##   edge_pan  — камера едет, когда курсор у края экрана
##
## ФАЙЛ, А НЕ ПОЛЕ В GameManager: настройка нужна ДО того, как автозагрузка
## что-либо решит (меню строится первым), и обязана переживать перезапуск —
## тем же порядком, что сложность (user://difficulty.cfg) и громкость
const VIEW_CFG := "user://view_settings.cfg"

static var _view_loaded: bool = false
static var _show_fps: bool = true
static var _edge_pan: bool = true
## ── ПЕРЕМИРИЕ (ТЗ 14.09.2026, п. 2) ──────────────────────────────────────
## Чекбокс «Перемирие» в опциях и в паузе. Включён — первые TRUCE_SEC партии
## орда в мирной фазе, красный ИИ не рейдит, в HUD плашка с отсчётом.
## Выключен — плашка гаснет, перемирие снимается НЕМЕДЛЕННО: обе стороны
## переходят в боевой режим по своим штатным алгоритмам (GameManager.
## truce_left отвечает нулём, GoblinAI._peace_sec — нулём, EnemyAI —
## AI_TRUCE_SEC = 0). Живёт на диске рядом с остальными ручками вида
static var _armistice: bool = true
## ── DEV SANDBOX (ТЗ 02.11.2026) ─────────────────────────────────────────────
## Чекбокс «Режим тестирования / Dev Sandbox» в настройках: «Старт» грузит
## чистую тестовую карту без экономики, построек, ИИ и таймеров
## (scripts/sandbox/DevSandbox.gd). Хранится рядом с ручками вида
static var _sandbox: bool = false
## ── МАРКЕРЫ НАД ОТРЯДАМИ (ТЗ 03.11.2026, третье письмо) ────────────────────
## Экспериментальный режим: над отрядом всплывают «+XP Level» со знаменем,
## меч приказа атаки и щит защитной стойки (scripts/fx/FloatMarkers.gd).
## Выключен по умолчанию — режим экспериментальный
static var _float_markers: bool = true
## ── ПЫЛЬ И ОГОНЬ (ТЗ 03.11.2026, четвёртое письмо) ───────────────────────────
## Пыль из-под ног при ускорении, беге и марше толпой, огонь на повреждённых
## постройках (scripts/fx/GroundFX.gd). Включены по умолчанию: заказ владельца
## «не понравится — выключу»
static var _dust_fx: bool = true
static var _fire_fx: bool = true
## ── БАЛЛИСТЫ НА БАШНЯХ (ТЗ 05.11.2026, второе письмо, п. 8) ──────────────
## Выключено — кнопки установки нет, стоящие баллисты не стреляют и не видны
static var _ballistae: bool = true
## ── ИНДИКАТОРЫ СОСТОЯНИЙ (ТЗ 05.11.2026, второе письмо, п. 4) ──────────────
## Постоянные значки над отрядами (scripts/fx/StateMarkers.gd): жёлтый «!» —
## отряд после бегства идёт в замок, красный «?» — отряд застрял. Включены
static var _state_markers: bool = true
## ── ИГРА БЕЗ МОНАХА (ТЗ 09.11.2026, задача 1) ───────────────────────────────
## Включено (умолчание) — монаха нет в партии вовсе: кнопки найма в замке нет,
## вкладки кузницы нет, заказ отклоняется воротами Building.queue_unit, монахи
## из сохранения не восстанавливаются, прогрев его VFX в Main пропускается.
## Код Monk.gd не удалён — галочка снята, и монах возвращается со всеми
## механиками. Читается вживую: смена в паузе действует на следующий заказ
static var _no_monk: bool = true
## Подсказки новичку (ТЗ 14.11.2026, п. 10, scripts/ui/TutorialTips.gd): каждая
## — один раз за партию по своей ситуации. Включены
static var _tutorial_tips: bool = true
## Новый дизайн зданий по уровням (ТЗ 17.12.2026, блок 5): башни, бараки и
## крепость рисуются набором assets/buildings_evo по ступени улучшения.
## Выключено — прежние рисунки. Действует сразу
static var _new_building_art: bool = true
const _EVO_ROOT := "res://assets/buildings_evo/%s/%s_L%d.png"
## Высота настила от низа рисунка, пикселей: вид → [ур. 1, ур. 2, ур. 3]
const EVO_PLATFORM := {
	"tower_archer": [168, 199, 239], "tower_ballista": [168, 206, 249],
	"barracks": [146, 158, 176], "castle": [159, 174, 197],
}

static func evo_sprite(color: String, key: String, level: int) -> String:
	return _EVO_ROOT % [normalize_color(color).to_lower(), key, clampi(level, 1, 3)]

## Настил крыши на рисунке нового набора, px кадра (ТЗ 18.12.2026, посадка):
## на ступень — [ширина кадра, высота кадра, зона, зона…], зона —
## [центр x, центр y, полуось x, полуось y, 1 — овал / 0 — прямоугольник].
## Первая зона — главная (там же стоит баллиста), у крепости ещё две полубашни.
## Снято с рисунков обмером досок настила; рисунки всех цветов одного размера
const EVO_DECK := {
	"tower_archer": [[128, 256, [64, 99, 38, 22, 1]], [160, 256, [79, 70, 39, 25, 1]], [176, 304, [88, 80, 46, 28, 1]]],
	"tower_ballista": [[128, 256, [64, 99, 38, 22, 1]], [160, 272, [80, 79, 46, 26, 1]], [192, 320, [97, 87, 53, 30, 1]]],
	"barracks": [[192, 256, [96, 112, 70, 26, 0]], [288, 256, [143, 99, 79, 31, 0]], [320, 288, [160, 114, 88, 33, 0]]],
	"castle": [
		[320, 256, [160, 115, 63, 24, 0], [60, 93, 32, 23, 1], [260, 93, 32, 23, 1]],
		[368, 288, [184, 133, 65, 25, 0], [76, 109, 32, 25, 1], [292, 109, 32, 25, 1]],
		[416, 336, [208, 160, 80, 29, 0], [83, 134, 33, 28, 1], [333, 134, 33, 28, 1]],
	],
}

## Настил ступени 1..3 рисунка key; пусто — рисунка в таблице нет
static func evo_deck(key: String, level: int) -> Array:
	var a: Variant = EVO_DECK.get(key)
	if a == null:
		return []
	return (a as Array)[clampi(level, 1, 3) - 1]

static func evo_platform_px(key: String, level: int) -> float:
	var a: Variant = EVO_PLATFORM.get(key)
	if a == null or level <= 1:
		return 0.0   # ур. 1 — исходный рисунок, настил на прежней высоте
	return float((a as Array)[clampi(level, 1, 3) - 1])

## Новые иконки улучшений (ТЗ 17.12.2026): набор assets/ui/icons_new вместо
## прежних значков кузницы и построек. Действует со следующего открытия панели
static var _new_icons: bool = true

static func new_icons() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _new_icons

static func set_new_icons(on: bool) -> void:
	_new_icons = on
	save_view_settings()

static func new_building_art() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _new_building_art

static func set_new_building_art(on: bool) -> void:
	_new_building_art = on
	save_view_settings()
	var ml := Engine.get_main_loop() as SceneTree
	if ml != null:
		for b in ml.get_nodes_in_group("all_buildings"):
			if is_instance_valid(b) and b.has_method("evo_refresh"):
				b.call("evo_refresh")

static func load_view_settings() -> void:
	_view_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(VIEW_CFG) != OK:
		# Новые набор иконок и дизайн зданий утверждены (ТЗ 18.12.2026) и
		# включены по умолчанию; стенды судят на прежних рисунках
		if _qa_run():
			_new_building_art = false
			_new_icons = false
		return
	_show_fps = bool(cfg.get_value("view", "show_fps", _show_fps))
	# edge_pan и float_markers2 из файла не читаются: пункты убраны из меню
	# (ТЗ 28.11.2026), обе настройки всегда включены
	_vsync = bool(cfg.get_value("view", "vsync", _vsync))
	_apply_vsync()
	_armistice = bool(cfg.get_value("game", "armistice", _armistice))
	_sandbox = bool(cfg.get_value("game", "sandbox", _sandbox))
	_dust_fx = bool(cfg.get_value("view", "dust_fx", _dust_fx))
	_fire_fx = bool(cfg.get_value("view", "fire_fx", _fire_fx))
	_ballistae = bool(cfg.get_value("game", "ballistae", _ballistae))
	_state_markers = bool(cfg.get_value("view", "state_markers", _state_markers))
	_no_monk = bool(cfg.get_value("game", "no_monk", _no_monk))
	_tutorial_tips = bool(cfg.get_value("view", "tutorial_tips", _tutorial_tips))
	# Стенды рисунки игрока не читают: вердикты по высоте настила — на прежних
	_new_building_art = bool(cfg.get_value("view", "new_building_art", true)) and not _qa_run()
	_new_icons = bool(cfg.get_value("view", "new_icons", true)) and not _qa_run()
	_perf_preset = clampi(int(cfg.get_value("view", "perf_preset", 0)), 0, PERF_LABELS.size() - 1)
	# Стенды (сцены res://qa_*) пресет игрока не читают: замеры и вердикты — на умолчаниях
	if _perf_preset != 0 and not _qa_run():
		apply_perf_preset(_perf_preset)

## ── ПРЕСЕТ ПРОИЗВОДИТЕЛЬНОСТИ (аудит 08.12.2026) ─────────────────────────────
## 0 «Максимум масштаба» — умолчания perf_config. 1 «Высокий FPS (слабый ПК)»:
## армия считается на 30 Гц вместо 60 (движок и картинка — прежние), дальним
## бойцам поза и кадр обновляются реже, на поле не больше 1500 тел, пыли нет,
## 3D-слой рисуется в 0.8 разрешения. Действует сразу, выбор — в файле настроек
const PERF_LABELS := ["Максимум масштаба", "Высокий FPS (слабый ПК)"]
const PERF_LOW := {"army_tick_div": 2, "anim_every_base": 5, "anim_every_max": 8,
	"vis_shards_extra": 7, "lod_radius": 60.0, "corpse_cap": 1500, "water_ripple": 1}
const PERF_LOW_RENDER_SCALE := 0.8
const _PerfCfg := preload("res://scripts/perf_config.gd")
static var _perf_preset: int = 0
static var _perf_base: Dictionary = {}
static var _perf_applied: int = 0

static func _qa_run() -> bool:
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://qa_"):
			return true
	return false

static func perf_preset() -> int:
	if not _view_loaded:
		load_view_settings()
	return _perf_preset

static func set_perf_preset(i: int) -> void:
	_perf_preset = clampi(i, 0, PERF_LABELS.size() - 1)
	apply_perf_preset(_perf_preset)
	save_view_settings()

## Пресет, действующий сейчас (у стендов — 0, что бы ни лежало в файле)
static func perf_applied() -> int:
	return _perf_applied

static func apply_perf_preset(i: int) -> void:
	# Статики perf_config пишутся через экземпляр — как ручки командной строки
	var inst = _PerfCfg.new()
	if i == 1:
		if _perf_base.is_empty():
			for k in PERF_LOW:
				_perf_base[k] = inst.get(k)
		for k in PERF_LOW:
			inst.set(k, PERF_LOW[k])
	elif not _perf_base.is_empty():
		for k in _perf_base:
			inst.set(k, _perf_base[k])
		_perf_base.clear()
	_perf_applied = i
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and DisplayServer.get_name() != "headless":
		tree.root.scaling_3d_scale = PERF_LOW_RENDER_SCALE if i == 1 else 1.0
	print("[НАСТРОЙКИ] пресет производительности: %s" % PERF_LABELS[clampi(i, 0, PERF_LABELS.size() - 1)])

static func save_view_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("view", "show_fps", _show_fps)
	cfg.set_value("view", "edge_pan", _edge_pan)
	cfg.set_value("view", "vsync", _vsync)
	cfg.set_value("game", "armistice", _armistice)
	cfg.set_value("game", "sandbox", _sandbox)
	cfg.set_value("view", "float_markers2", _float_markers)
	cfg.set_value("view", "dust_fx", _dust_fx)
	cfg.set_value("view", "fire_fx", _fire_fx)
	cfg.set_value("game", "ballistae", _ballistae)
	cfg.set_value("view", "state_markers", _state_markers)
	cfg.set_value("game", "no_monk", _no_monk)
	cfg.set_value("view", "tutorial_tips", _tutorial_tips)
	cfg.set_value("view", "new_building_art", _new_building_art)
	cfg.set_value("view", "new_icons", _new_icons)
	cfg.set_value("view", "perf_preset", _perf_preset)
	cfg.save(VIEW_CFG)

## Читатели ЛЕНИВО подхватывают файл: партия может запуститься и без меню
## (стенды, --path прямо в Main.tscn), и тогда никто load_view_settings не звал
static func show_fps() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _show_fps

static func set_show_fps(on: bool) -> void:
	_show_fps = on
	save_view_settings()

## Вертикальная синхронизация: по умолчанию ВЫКЛ (ТЗ 28.11.2026), выбор игрока
## хранится в файле настроек и применяется при загрузке
static var _vsync: bool = false

static func _apply_vsync() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if _vsync else DisplayServer.VSYNC_DISABLED)

static func vsync() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _vsync

static func set_vsync(on: bool) -> void:
	_vsync = on
	_apply_vsync()
	save_view_settings()

static func edge_pan() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _edge_pan

static func set_edge_pan(on: bool) -> void:
	_edge_pan = on
	save_view_settings()

static func armistice() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _armistice

static func set_armistice(on: bool) -> void:
	_armistice = on
	save_view_settings()

static func sandbox() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _sandbox

static func set_sandbox(on: bool) -> void:
	_sandbox = on
	save_view_settings()

static func float_markers() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _float_markers

static func set_float_markers(on: bool) -> void:
	_float_markers = on
	save_view_settings()

static func dust_fx() -> bool:
	if not _view_loaded:
		load_view_settings()
	# Пресет «Высокий FPS» пыль гасит сам, галочку игрока не трогает
	return _dust_fx and _perf_applied != 1

static func set_dust_fx(on: bool) -> void:
	_dust_fx = on
	save_view_settings()

static func fire_fx() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _fire_fx

static func set_fire_fx(on: bool) -> void:
	_fire_fx = on
	save_view_settings()

static func ballistae() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _ballistae

static func set_ballistae(on: bool) -> void:
	_ballistae = on
	save_view_settings()

static func state_markers() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _state_markers

static func set_state_markers(on: bool) -> void:
	_state_markers = on
	save_view_settings()

## Играть без монаха (true — монаха в партии нет)
static func no_monk() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _no_monk

static func set_no_monk(on: bool) -> void:
	_no_monk = on
	save_view_settings()

static func tutorial_tips() -> bool:
	if not _view_loaded:
		load_view_settings()
	return _tutorial_tips

static func set_tutorial_tips(on: bool) -> void:
	_tutorial_tips = on
	save_view_settings()

## Монах доступен в этой партии (обратная сторона no_monk — читать удобнее)
static func monk_enabled() -> bool:
	return not no_monk()

## ═══════════════════════════════════════════════════════════════════════════
## НОВЫЕ РОДА ВОЙСК (ТЗ 09.11.2026, задача 2): катапульта, всадник, двуручник
## ═══════════════════════════════════════════════════════════════════════════
## Ассеты лежат НЕ в «{Цвет} Units/<папка>», а в своём паке new units, где цвет
## стоит в имени и папки, и файла: new units/Horseman/Horseman Animations/
## Horseman_Blue/Horseman_Idle_Blue.png. Пак не перекладывается (его прислал
## владелец, перерисовки придут в том же виде) — пути собираются здесь.
## Ключ — unit_id: «папка пака», «префикс файлов», «папка портретов», «шаблон
## портрета» (номер портрета по цвету — NEW_AVATAR_INDEX)
const _NEW_UNITS_ROOT := "res://assets/factions/humans/units/new units/"
const NEW_UNIT_ART := {
	"horseman":  {"dir": "Horseman",  "prefix": "Horseman",
		"avatar": "Horseman/Horseman Avatar/Horseman_Avatar_%02d.png"},
	"swordsman": {"dir": "Swordsman", "prefix": "Swordsman",
		"avatar": "Swordsman/Swordsman Avatar/Swordsman_Avatar_%d.png"},
	"catapult":  {"dir": "Catapult",  "prefix": "Catapult",
		"avatar": "Catapult/Catapult Avatar/Cataput_Avatar_%02d.png"},
}
## Номер портрета по цвету (сверено по палитре: 01 синий, 02 красный,
## 03 жёлтый, 04 фиолетовый, 05 серо-синий «чёрный»)
const NEW_AVATAR_INDEX := {"Blue": 1, "Red": 2, "Yellow": 3, "Purple": 4, "Black": 5}

static func is_new_unit(unit_id: String) -> bool:
	return NEW_UNIT_ART.has(unit_id)

## Папка лент цвета: …/Horseman/Horseman Animations/Horseman_Blue
static func new_unit_folder(unit_id: String, color: String) -> String:
	var a: Variant = NEW_UNIT_ART.get(unit_id)
	if a == null:
		return ""
	var d: Dictionary = a
	var c: String = normalize_color(color)
	return _NEW_UNITS_ROOT + "%s/%s Animations/%s_%s" % [d["dir"], d["prefix"], d["prefix"], c]

## Имя файла ленты: anim — как в паке («Idle», «Run», «Attack», «FireStone»…)
static func new_unit_sheet(unit_id: String, color: String, anim: String) -> String:
	var a: Variant = NEW_UNIT_ART.get(unit_id)
	if a == null:
		return ""
	return "%s_%s_%s.png" % [(a as Dictionary)["prefix"], anim, normalize_color(color)]

## Портрет цвета стороны ("" — рода нет в паке)
static func new_unit_avatar(unit_id: String, color: String) -> String:
	var a: Variant = NEW_UNIT_ART.get(unit_id)
	if a == null:
		return ""
	var idx: int = int(NEW_AVATAR_INDEX.get(normalize_color(color), 1))
	return _NEW_UNITS_ROOT + String((a as Dictionary)["avatar"]) % idx

## Лента каменного ядра катапульты (4 кадра по 128 px)
const CATAPULT_STONE_SHEET := _NEW_UNITS_ROOT + "Catapult/Stone Projectile/Stone_Spinning.png"
## Удар ядра: 6 кадров 256 px (камень → раскол → осколки) и лежащий камень 128 px
const CATAPULT_IMPACT_SHEET := _NEW_UNITS_ROOT + "Catapult/Stone Projectile/Stone Projectile.png"
const CATAPULT_STONE_IDLE := _NEW_UNITS_ROOT + "Catapult/Stone Projectile/Stone_Idle.png"

## ═══════════════════════════════════════════════════════════════════════════
## АВТОСОХРАНЕНИЕ (ТЗ 13.10.2026, письмо 7)
## ═══════════════════════════════════════════════════════════════════════════
## Интервал автосохранения в МИНУТАХ: 0 — выключено, иначе одно из
## AUTOSAVE_CHOICES. Живёт в user://settings.cfg (имя по ТЗ), секция
## [gameplay]; читается лениво тем же порядком, что ручки вида: партия может
## стартовать и без меню (стенды, --path прямо в Main.tscn). Сам таймер и
## запись — scripts/Autosave.gd (узел Main.autosave), слот —
## SaveLoadManager.AUTOSAVE_SLOT, файл один и перезаписывается
const SETTINGS_CFG := "user://settings.cfg"
const AUTOSAVE_CHOICES := [0, 5, 10, 15]
const AUTOSAVE_LABELS := ["Выключено", "5 минут", "10 минут", "15 минут"]
## Умолчание — 10 минут: ТЗ пришло после вылета на 45-й минуте, и партия без
## единого автосохранения — ровно то, от чего эта система заведена
const AUTOSAVE_DEFAULT_MIN := 10

static var _autosave_loaded: bool = false
static var _autosave_min: int = AUTOSAVE_DEFAULT_MIN

static func load_settings() -> void:
	_autosave_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_CFG) != OK:
		return
	_autosave_min = normalize_autosave(int(cfg.get_value("gameplay", "autosave_minutes", _autosave_min)))

static func save_settings() -> void:
	var cfg := ConfigFile.new()
	# Файл перечитывается перед записью: другие секции (если появятся) не
	# должны стираться записью одной ручки
	cfg.load(SETTINGS_CFG)
	cfg.set_value("gameplay", "autosave_minutes", _autosave_min)
	cfg.save(SETTINGS_CFG)

## Чужое число (правка файла руками) схлопывается в ближайший допустимый
## вариант, а не ломает список в меню
static func normalize_autosave(minutes: int) -> int:
	if minutes in AUTOSAVE_CHOICES:
		return minutes
	if minutes <= 0:
		return 0
	var best: int = int(AUTOSAVE_CHOICES[1])
	for c in AUTOSAVE_CHOICES:
		if int(c) > 0 and absi(int(c) - minutes) < absi(best - minutes):
			best = int(c)
	return best

static func autosave_minutes() -> int:
	if not _autosave_loaded:
		load_settings()
	return _autosave_min

static func set_autosave_minutes(minutes: int) -> void:
	_autosave_min = normalize_autosave(minutes)
	_autosave_loaded = true
	save_settings()

## Номер варианта в списке меню для текущего значения
static func autosave_choice_index() -> int:
	var i: int = AUTOSAVE_CHOICES.find(autosave_minutes())
	return maxi(i, 0)
