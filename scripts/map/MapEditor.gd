extends Node3D
## ═════════════════════════════════════════════════════════════════════════════
## РЕДАКТОР КАРТ (ТЗ 08.12.2026, ручка perf_config.map_editor)
## ═════════════════════════════════════════════════════════════════════════════
## Сцена scenes/MapEditor.tscn, вход — кнопка «Редактор карт» главного меню.
## Карта — словарь CustomMap (слои клеток 2 м + список объектов); редактор её
## только рисует и правит, мир партии по ней строит CustomWorld.
##   Камера: WASD/стрелки — сдвиг, колесо — высота, средняя кнопка — тащить.
##   ЛКМ — кисть (клетки красятся протяжкой, объекты ставятся кликом; лес,
##   кусты и декор — россыпью при кисти шире 1). ПКМ — стереть объекты.
##   Ctrl+Z / Ctrl+Y — отмена/повтор, Ctrl+S — сохранить, G — сетка,
##   [ и ] — размер кисти.
## Стендам — тот же путь без мыши: set_brush(id), paint_at(точка), erase_at,
## undo/redo, save_as/open_map, validate(), generate(зерно, вода, стороны, лес).
##
## ЖИВОЙ ВИД (ТЗ 10.12.2026): полотно — тайлы партии на подразбитой плоскости,
## поднятой по высоте клеток (холмы и низины объёмом, горизонтали через 1 м,
## свет по склону; вода с течением, брод — мель над песком, пойма — штриховка
## своего цвета и контур, «Залить поймы» — как при закрытом шлюзе). Объекты —
## спрайты партии (scripts/map/EditorArt.gd), под курсором — призрак того, что
## встанет (зелёный — можно, жёлтый — в воде/скале, красный — за краем).
## Слева — разделы значками и кисти плиткой. «Сгенерировать» — заготовка
## карты (scripts/map/MapQuickGen.gd), дальше правится руками.

const _CMap := preload("res://scripts/map/CustomMap.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _Art := preload("res://scripts/map/EditorArt.gd")
const _Gen := preload("res://scripts/map/MapQuickGen.gd")
const _Fort := preload("res://scripts/fort/FortArt.gd")
const _SprShader := preload("res://shaders/editor_sprite.gdshader")
const TILESET := "res://assets/environment/terrain/Tileset/"

const UNDO_MAX := 30
const CAM_MIN := 25.0
const CAM_MAX := 620.0
## Крутизна в квантах высоты между соседними клетками, с которой склон — обрыв
## (0.25 м × 4 = 1 м на 2 м клетки > CLIFF_SLOPE 0.45)
const STEEP_Q := 4

const SIZES := [["Малая 240 × 140 м", 120.0, 70.0], ["Средняя 340 × 200 м", 170.0, 100.0],
	["Обычная 450 × 253 м", 225.0, 126.5], ["Большая 585 × 329 м", 292.5, 164.5],
	["Огромная 720 × 405 м", 360.0, 202.5]]

const OWNERS := [["Игрок (слот 1)", 0], ["Красный (слот 2)", 1], ["Слот 3", 2], ["Слот 4", 3], ["Орда", 9]]
const OWNER_COL := {0: Color(0.35, 0.6, 1.0), 1: Color(1.0, 0.35, 0.3), 2: Color(1.0, 0.85, 0.3),
	3: Color(0.8, 0.5, 1.0), 9: Color(0.45, 0.9, 0.4)}

const CATS := ["Земля", "Вода", "Рельеф", "Поймы", "Лес", "Декор", "Ресурсы", "Стороны", "Постройки", "Отряды", "Орда", "Ластик", "Старая крепость"]

## Кисти: id, категория, подпись, op и её поля; p — какие параметры показывать
const BRUSHES := [
	{"id": "g_grass", "cat": 0, "name": "Трава", "op": "ground", "v": 0},
	{"id": "g_sand", "cat": 0, "name": "Песок", "op": "ground", "v": 1},
	{"id": "g_scorch", "cat": 0, "name": "Выжженная земля", "op": "ground", "v": 2},
	{"id": "g_dark", "cat": 0, "name": "Тёмная трава", "op": "ground", "v": 3},
	{"id": "g_stone", "cat": 0, "name": "Камень", "op": "ground", "v": 4},
	{"id": "w_deep", "cat": 1, "name": "Вода (глубокая, непроходима)", "op": "water", "v": 1},
	{"id": "w_ford", "cat": 1, "name": "Брод (мель, переправа)", "op": "water", "v": 2},
	{"id": "w_dry", "cat": 1, "name": "Суша (убрать воду)", "op": "water", "v": 0},
	{"id": "e_up", "cat": 2, "name": "Поднять землю", "op": "elev_add", "v": 1},
	{"id": "e_down", "cat": 2, "name": "Опустить землю", "op": "elev_add", "v": -1},
	{"id": "e_set", "cat": 2, "name": "Задать высоту", "op": "elev_set", "p": ["height"]},
	{"id": "e_smooth", "cat": 2, "name": "Сгладить (пологий склон)", "op": "elev_smooth"},
	{"id": "b_rock", "cat": 2, "name": "Скала (непроходимо)", "op": "block", "v": 1},
	{"id": "b_clear", "cat": 2, "name": "Убрать скалу", "op": "block", "v": 0},
	{"id": "z_zone", "cat": 3, "name": "Пойма (затопляемый участок)", "op": "zone", "v": 1, "p": ["zone"]},
	{"id": "z_clear", "cat": 3, "name": "Убрать пойму", "op": "zone", "v": 0},
	{"id": "o_sluice", "cat": 3, "name": "Шлюз поймы", "op": "obj", "t": "sluice", "p": ["zone"]},
	{"id": "t_any", "cat": 4, "name": "Деревья вперемешку", "op": "obj", "t": "tree", "k": 0, "p": ["tkind", "scale", "clump"]},
	{"id": "t_1", "cat": 4, "name": "Дерево 1", "op": "obj", "t": "tree", "k": 1, "p": ["tkind", "scale", "clump"]},
	{"id": "t_2", "cat": 4, "name": "Дерево 2", "op": "obj", "t": "tree", "k": 2, "p": ["tkind", "scale", "clump"]},
	{"id": "t_3", "cat": 4, "name": "Дерево 3", "op": "obj", "t": "tree", "k": 3, "p": ["tkind", "scale", "clump"]},
	{"id": "t_4", "cat": 4, "name": "Дерево 4", "op": "obj", "t": "tree", "k": 4, "p": ["tkind", "scale", "clump"]},
	{"id": "d_bush", "cat": 5, "name": "Кусты", "op": "obj", "t": "bush", "k": 0, "p": ["scale"]},
	{"id": "d_mush", "cat": 5, "name": "Грибочки", "op": "obj", "t": "deco", "ks": [1, 2, 3], "p": ["scale"]},
	{"id": "d_stone", "cat": 5, "name": "Камушки", "op": "obj", "t": "deco", "ks": [4, 5, 6], "p": ["scale"]},
	{"id": "d_shrub", "cat": 5, "name": "Кустики", "op": "obj", "t": "deco", "ks": [7, 8, 9], "p": ["scale"]},
	{"id": "d_grass", "cat": 5, "name": "Трава пучками", "op": "obj", "t": "deco", "ks": [10, 11], "p": ["scale"]},
	{"id": "d_pump", "cat": 5, "name": "Тыквы", "op": "obj", "t": "deco", "ks": [12, 13], "p": ["scale"]},
	{"id": "d_bones", "cat": 5, "name": "Кости", "op": "obj", "t": "deco", "ks": [14, 15], "p": ["scale"]},
	{"id": "d_sign", "cat": 5, "name": "Указатель", "op": "obj", "t": "deco", "ks": [16, 17], "p": ["scale"]},
	{"id": "d_crow", "cat": 5, "name": "Пугало", "op": "obj", "t": "deco", "ks": [18], "p": ["scale"]},
	{"id": "r_gold", "cat": 6, "name": "Золотая жила (россыпь)", "op": "obj", "t": "ore", "res": "gold"},
	{"id": "r_stone", "cat": 6, "name": "Каменная россыпь", "op": "obj", "t": "ore", "res": "stone"},
	{"id": "r_mine", "cat": 6, "name": "Золотой рудник", "op": "obj", "t": "mine", "p": ["mine"]},
	{"id": "s_0", "cat": 7, "name": "Старт: Игрок (слот 1)", "op": "obj", "t": "start", "slot": 0},
	{"id": "s_1", "cat": 7, "name": "Старт: Красный (слот 2)", "op": "obj", "t": "start", "slot": 1},
	{"id": "s_2", "cat": 7, "name": "Старт: слот 3", "op": "obj", "t": "start", "slot": 2},
	{"id": "s_3", "cat": 7, "name": "Старт: слот 4", "op": "obj", "t": "start", "slot": 3},
	{"id": "b_castle", "cat": 8, "name": "Крепость", "op": "obj", "t": "bld", "bid": "castle", "p": ["owner"]},
	{"id": "b_barracks", "cat": 8, "name": "Бараки", "op": "obj", "t": "bld", "bid": "barracks", "p": ["owner"]},
	{"id": "b_archery", "cat": 8, "name": "Стрельбище", "op": "obj", "t": "bld", "bid": "archery", "p": ["owner"]},
	{"id": "b_stable", "cat": 8, "name": "Конюшня", "op": "obj", "t": "bld", "bid": "stable", "p": ["owner"]},
	{"id": "b_siege", "cat": 8, "name": "Осадная мастерская", "op": "obj", "t": "bld", "bid": "siege_workshop", "p": ["owner"]},
	{"id": "b_smithy", "cat": 8, "name": "Кузница", "op": "obj", "t": "bld", "bid": "smithy", "p": ["owner"]},
	{"id": "b_tower", "cat": 8, "name": "Башня", "op": "obj", "t": "bld", "bid": "tower", "p": ["owner"]},
	{"id": "b_house", "cat": 8, "name": "Дом", "op": "obj", "t": "bld", "bid": "house", "p": ["owner"]},
	{"id": "b_store", "cat": 8, "name": "Склад", "op": "obj", "t": "bld", "bid": "storehouse", "p": ["owner"]},
	{"id": "b_market", "cat": 8, "name": "Рынок", "op": "obj", "t": "bld", "bid": "market", "p": ["owner"]},
	{"id": "b_ghut", "cat": 8, "name": "Хижина гоблинов (Орда)", "op": "obj", "t": "bld", "bid": "goblin_hut", "p": ["owner"]},
	{"id": "u_worker", "cat": 9, "name": "Рабочие", "op": "obj", "t": "squad", "unit": "worker", "p": ["owner", "count"]},
	{"id": "u_spear", "cat": 9, "name": "Копейщики", "op": "obj", "t": "squad", "unit": "spearman", "p": ["owner", "count", "vet"]},
	{"id": "u_archer", "cat": 9, "name": "Лучники", "op": "obj", "t": "squad", "unit": "archer", "p": ["owner", "count", "vet"]},
	{"id": "u_warrior", "cat": 9, "name": "Мечники", "op": "obj", "t": "squad", "unit": "warrior", "p": ["owner", "count", "vet"]},
	{"id": "u_sword", "cat": 9, "name": "Двуручники", "op": "obj", "t": "squad", "unit": "swordsman", "p": ["owner", "count", "vet"]},
	{"id": "u_horse", "cat": 9, "name": "Конница", "op": "obj", "t": "squad", "unit": "horseman", "p": ["owner", "count", "vet"]},
	{"id": "u_cat", "cat": 9, "name": "Катапульты", "op": "obj", "t": "squad", "unit": "catapult", "p": ["owner", "count"]},
	{"id": "u_gspear", "cat": 9, "name": "Гоблины-копейщики (Орда)", "op": "obj", "t": "squad", "unit": "goblin_spearman", "p": ["owner", "count", "vet"]},
	{"id": "u_grider", "cat": 9, "name": "Кабаньи всадники (Орда)", "op": "obj", "t": "squad", "unit": "goblin_rider", "p": ["owner", "count", "vet"]},
	{"id": "u_big", "cat": 9, "name": "Туши (Орда)", "op": "obj", "t": "squad", "unit": "big_goblin", "p": ["owner", "count", "vet"]},
	{"id": "h_camp", "cat": 10, "name": "Лагерь орды (первый — главный)", "op": "obj", "t": "camp"},
	{"id": "h_entry", "cat": 10, "name": "Точка входа волн", "op": "obj", "t": "entry"},
	{"id": "h_lair", "cat": 10, "name": "Логово троллей", "op": "obj", "t": "lair"},
	{"id": "x_erase", "cat": 11, "name": "Стереть объекты", "op": "erase"},
	# ── старая крепость (ТЗ 22.12.2026, scripts/fort/FortArt.gd); pids — варианты кисти ──
	{"id": "f_citadel", "cat": 12, "name": "Цитадель (точка захвата)", "op": "obj", "t": "citadel", "p": ["mine"]},
	{"id": "f_wall", "cat": 12, "name": "Стена", "op": "obj", "t": "prop", "pids": ["wall_clean"], "p": ["scale"]},
	{"id": "f_wallm", "cat": 12, "name": "Стена во мху", "op": "obj", "t": "prop", "pids": ["wall_moss", "wall_low"], "p": ["scale"]},
	{"id": "f_wallv", "cat": 12, "name": "Стена в плюще", "op": "obj", "t": "prop", "pids": ["wall_vines"], "p": ["scale"]},
	{"id": "f_bast", "cat": 12, "name": "Стена с бастионами", "op": "obj", "t": "prop", "pids": ["wall_bastion"], "p": ["scale"]},
	{"id": "f_keep", "cat": 12, "name": "Стена с башнями", "op": "obj", "t": "prop", "pids": ["keep_wall"], "p": ["scale"]},
	{"id": "f_arc", "cat": 12, "name": "Аркада", "op": "obj", "t": "prop", "pids": ["arcade_ruin"], "p": ["scale"]},
	{"id": "f_ruin", "cat": 12, "name": "Руины (разные)", "op": "obj", "t": "prop", "pids": ["ruin_window", "ruin_breach", "ruin_edge", "ruin_vines", "broken_a", "broken_c", "broken_f", "broken_h"], "p": ["scale"]},
	{"id": "f_frag", "cat": 12, "name": "Обломки стены", "op": "obj", "t": "prop", "pids": ["ruin_left", "ruin_right", "broken_b", "broken_d", "broken_e", "broken_g", "rubble_d"], "p": ["scale"]},
	{"id": "f_gap", "cat": 12, "name": "Пролом (проходим)", "op": "obj", "t": "prop", "pids": ["ruin_gap", "ruin_split"], "p": ["scale"]},
	{"id": "f_tower", "cat": 12, "name": "Круглая башня", "op": "obj", "t": "prop", "pids": ["tower_round"], "p": ["scale"]},
	{"id": "f_watch", "cat": 12, "name": "Дозорная вышка", "op": "obj", "t": "prop", "pids": ["watchtower"], "p": ["scale"]},
	{"id": "f_gate", "cat": 12, "name": "Старые ворота (проходимы)", "op": "obj", "t": "prop", "pids": ["gate_old"], "p": ["scale"]},
	{"id": "f_gatec", "cat": 12, "name": "Ворота закрытые", "op": "obj", "t": "prop", "pids": ["gate_closed"], "p": ["scale"]},
	{"id": "f_stairs", "cat": 12, "name": "Ступени вверх", "op": "obj", "t": "prop", "pids": ["stairs"], "p": ["scale"]},
	{"id": "f_stairsr", "cat": 12, "name": "Ступени: подъём вправо", "op": "obj", "t": "prop", "pids": ["stairs"], "p": ["scale"], "r": 1},
	{"id": "f_stairsl", "cat": 12, "name": "Ступени: подъём влево", "op": "obj", "t": "prop", "pids": ["stairs"], "p": ["scale"], "r": 3},
	{"id": "f_pave", "cat": 12, "name": "Плиты двора", "op": "obj", "t": "prop", "pids": ["paving"], "p": ["scale"]},
	{"id": "f_pit", "cat": 12, "name": "Яма с кольями (вид)", "op": "obj", "t": "prop", "pids": ["spike_pit"], "p": ["scale"]},
	{"id": "f_rock", "cat": 12, "name": "Валуны", "op": "obj", "t": "prop", "pids": ["rock_a", "rock_b", "rock_c", "rock_d"], "p": ["scale"]},
	{"id": "f_crag", "cat": 12, "name": "Утёс", "op": "obj", "t": "prop", "pids": ["rock_big"], "p": ["scale"]},
	{"id": "f_rubble", "cat": 12, "name": "Завалы, камни", "op": "obj", "t": "prop", "pids": ["rubble_a", "rubble_b", "rubble_c", "stones"], "p": ["scale"]},
	{"id": "f_stakes", "cat": 12, "name": "Колья", "op": "obj", "t": "prop", "pids": ["stakes_a", "stakes_b", "stakes_c"], "p": ["scale"]},
	{"id": "f_hedge", "cat": 12, "name": "Ежи", "op": "obj", "t": "prop", "pids": ["hedgehog_a", "hedgehog_b", "hedgehog_c"], "p": ["scale"]},
	{"id": "f_fence", "cat": 12, "name": "Рогатка, щит", "op": "obj", "t": "prop", "pids": ["spike_fence", "mantlet"], "p": ["scale"]},
	{"id": "f_pal", "cat": 12, "name": "Частокол", "op": "obj", "t": "prop", "pids": ["palisade"], "p": ["scale"]},
	{"id": "f_palb", "cat": 12, "name": "Частокол сломан", "op": "obj", "t": "prop", "pids": ["palisade_broken"], "p": ["scale"]},
	{"id": "f_flag", "cat": 12, "name": "Флаги", "op": "obj", "t": "prop", "pids": ["flag_yellow", "flag_green", "flag_torn"], "p": ["scale"]},
	{"id": "f_ban", "cat": 12, "name": "Штандарт", "op": "obj", "t": "prop", "pids": ["banner_duo"], "p": ["scale"]},
	{"id": "f_fire", "cat": 12, "name": "Факелы, жаровни", "op": "obj", "t": "prop", "pids": ["torch", "fire_a", "fire_b", "fire_stone"], "p": ["scale"]},
	{"id": "f_camp", "cat": 12, "name": "Костёр", "op": "obj", "t": "prop", "pids": ["campfire"], "p": ["scale"]},
	{"id": "f_bar", "cat": 12, "name": "Бочки, ящики", "op": "obj", "t": "prop", "pids": ["barrels", "crate", "fire_barrel"], "p": ["scale"]},
	{"id": "f_garg", "cat": 12, "name": "Горгульи", "op": "obj", "t": "prop", "pids": ["gargoyle_a", "gargoyle_b", "gargoyle_c"], "p": ["scale"]},
	{"id": "f_dead", "cat": 12, "name": "Мёртвое дерево", "op": "obj", "t": "prop", "pids": ["dead_tree"], "p": ["scale"]},
]

# ── состояние ────────────────────────────────────────────────────────────────
var m: Dictionary = {}
var map_name: String = "Новая карта"
var brush: Dictionary = BRUSHES[0]
var brush_size: int = 3
var grid_on: bool = true
var snap_on: bool = true
var dirty: bool = false
## Параметры кистей
var p_owner: int = 0
var p_count: int = 30
var p_vet: int = 0
var p_scale: float = 1.0
var p_tkind: int = 0
var p_zone: int = 1
var p_height: float = 1.5
var p_mine_own: int = -1
var p_guard: bool = false
## Кисть деревьев «кучками» (ТЗ 17.12.2026, editor_tree_jitter): россыпь не
## ровным ковром, а группами — деревья теснее, внахлёст, с прогалинами
var p_clump: bool = false
## Почему последняя установка запрещена ("" — можно): строка подсказки и стендам
var place_why: String = ""
var _ghost_why: String = ""
## Сколько точек кисть пропустила (стена скалы / габарит) за последний мазок — стендам
var paint_skipped: int = 0

var _undo: Array = []
var _redo: Array = []
var _img: Image = null
var _tex: ImageTexture = null
var _img_dirty: bool = false
var _obj_dirty: bool = false
var _ground: MeshInstance3D = null
var _mat: ShaderMaterial = null
var _cam: Camera3D = null
var _focus := Vector3.ZERO
var _dist: float = 220.0
var _spr_root: Node3D = null
var _ghost_root: Node3D = null
var _spr_pool: Dictionary = {}
var _ghost_pool: Dictionary = {}
var _spr_shader: Shader = _SprShader
var _relief: float = 1.0
var _pitch: float = 58.0
var _hover := false
var _ghost_dirty := false
var _flood_view := false
var _gen_seed: int = 0
var _labels: Node3D = null
var _lmb := false
var _rmb := false
var _mmb := false
var _last_scatter := Vector3.INF
var _add_t: float = 0.0
var _cursor := Vector3.ZERO
var _rng := RandomNumberGenerator.new()

# ── интерфейс ────────────────────────────────────────────────────────────────
var _ui: CanvasLayer = null
var _status: Label = null
var _name_edit: LineEdit = null
var _open_opt: OptionButton = null
var _size_opt: OptionButton = null
var _cat_opt: OptionButton = null
var _brush_list: ItemList = null
var _brush_ids: Array = []
var _size_lbl: Label = null
var _param_rows: Dictionary = {}
var _zone_flood: CheckBox = null
var _zone_auto: SpinBox = null
var _msg: AcceptDialog = null
var _cat_btns: Array = []
var _cat_lbl: Label = null
var _hint: Label = null
var _left_panel: Control = null
var _flood_chk: CheckBox = null
var _relief_chk: CheckBox = null
var _toast_lbl: Label = null
var _toast_t: float = 0.0
var _gen_pop: PopupPanel = null
var _gen_btn: Button = null
var _gen_river: OptionButton = null
var _gen_sides: OptionButton = null
var _gen_forest: SpinBox = null
var _gen_seed_box: SpinBox = null

func _ready() -> void:
	if Engine.has_meta("sandbox_force"):
		Engine.remove_meta("sandbox_force")
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rng.seed = 20261208
	_build_scene()
	_build_ui()
	if _CMap.test_from_editor and _CMap.valid(_CMap.editor_map):
		# Возврат из «Теста»: та же рабочая карта
		_set_map(_CMap.editor_map, _CMap.editor_name)
	else:
		new_map(2)
	_CMap.test_from_editor = false
	_CMap.selected = {}
	_CMap.deactivate()

# ═════════════════════════════════════════════════════════════════════════════
# СЦЕНА
# ═════════════════════════════════════════════════════════════════════════════
func _build_scene() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.11, 0.13, 0.16)
	env.environment = e
	add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 50.0
	_cam.far = 3000.0
	add_child(_cam)
	_cam.current = true
	_ground = MeshInstance3D.new()
	_ground.name = "Canvas"
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/cmap_editor.gdshader") as Shader
	_mat.set_shader_parameter("ripple", float(clampi(load("res://scripts/perf_config.gd").water_ripple, 0, 2)))
	_setup_tiles()
	_ground.material_override = _mat
	_ground.extra_cull_margin = 64.0
	add_child(_ground)
	_spr_root = Node3D.new()
	_spr_root.name = "Sprites"
	add_child(_spr_root)
	_ghost_root = Node3D.new()
	_ghost_root.name = "Ghost"
	add_child(_ghost_root)
	_labels = Node3D.new()
	_labels.name = "Markers"
	add_child(_labels)

## Тайлы земли и воды партии — в полотно (вблизи — рисунок, вдали — средний цвет)
func _setup_tiles() -> void:
	var gt: Texture2D = _tile_tex(TILESET + "Tilemap_color2.png")
	var ft: Texture2D = _tile_tex(TILESET + "Tilemap_Flat.png")
	var et: Texture2D = _tile_tex(TILESET + "Tilemap_Elevation.png")
	var wt: Texture2D = _tile_tex(TILESET + "Water.png")
	if gt == null or ft == null or et == null:
		_mat.set_shader_parameter("has_tex", 0.0)
		return
	_mat.set_shader_parameter("has_tex", 1.0)
	_mat.set_shader_parameter("grass_tex", gt)
	_mat.set_shader_parameter("flat_tex", ft)
	_mat.set_shader_parameter("elev_tex", et)
	if wt != null:
		_mat.set_shader_parameter("water_tex", wt)
		_mat.set_shader_parameter("water_avg", _avg(wt, Rect2i(Vector2i.ZERO, Vector2i(wt.get_size()))))
	var px := 64
	for row in [["grass", gt, Vector2i(1, 1), 9, 6], ["sand", ft, Vector2i(6, 1), 10, 4],
			["stone", et, Vector2i(1, 1), 4, 8], ["wall", et, Vector2i(1, 3), 4, 8]]:
		var tile: Vector2i = row[2]
		var e: float = 0.5 / float(px)
		_mat.set_shader_parameter(String(row[0]) + "_rect", Vector4((float(tile.x) + e) / float(row[3]),
			(float(tile.y) + e) / float(row[4]), (float(tile.x) + 1.0 - e) / float(row[3]), (float(tile.y) + 1.0 - e) / float(row[4])))
		_mat.set_shader_parameter(String(row[0]) + "_avg", _avg(row[1], Rect2i(tile * px, Vector2i(px, px))))

func _tile_tex(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

## Средний цвет участка картинки (для вида издалека)
func _avg(tex: Texture2D, r: Rect2i) -> Color:
	var img: Image = tex.get_image()
	if img == null:
		return Color(0.4, 0.5, 0.3)
	if img.is_compressed():
		img.decompress()
	var reg: Image = img.get_region(r.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	reg.convert(Image.FORMAT_RGBA8)
	var acc := Color(0, 0, 0, 0)
	var n := 0
	for y in range(0, reg.get_height(), 2):
		for x in range(0, reg.get_width(), 2):
			var c: Color = reg.get_pixel(x, y)
			if c.a > 0.5:
				acc += c
				n += 1
	if n == 0:
		return Color(0.4, 0.5, 0.3)
	return Color(acc.r / n, acc.g / n, acc.b / n)

func _place_camera() -> void:
	var hx: float = float(m.get("half_x", 100.0))
	var hz: float = float(m.get("half_z", 100.0))
	_focus.x = clampf(_focus.x, -hx, hx)
	_focus.z = clampf(_focus.z, -hz, hz)
	_dist = clampf(_dist, CAM_MIN, CAM_MAX)
	var back := Vector3(0.0, sin(deg_to_rad(_pitch)), cos(deg_to_rad(_pitch)))
	_cam.position = _focus + back * _dist
	_cam.look_at(_focus, Vector3.UP)

# ═════════════════════════════════════════════════════════════════════════════
# КАРТА: НОВАЯ, ОТКРЫТЬ, СОХРАНИТЬ
# ═════════════════════════════════════════════════════════════════════════════
## Новая карта размера SIZES[idx]: старты игрока и красного расставлены
func new_map(idx: int) -> void:
	idx = clampi(idx, 0, SIZES.size() - 1)
	var hx: float = float(SIZES[idx][1])
	var hz: float = float(SIZES[idx][2])
	var nm: Dictionary = _CMap.new_map(hx, hz, "Новая карта")
	(nm["objects"] as Array).append({"t": "start", "slot": 0, "x": -hx * 0.62, "z": -hz * 0.45})
	(nm["objects"] as Array).append({"t": "start", "slot": 1, "x": hx * 0.62, "z": hz * 0.45})
	_set_map(nm, "Новая карта")

func _set_map(nm: Dictionary, nm_name: String) -> void:
	# Карта-снимок генератора (Main): открытая в редакторе живёт клетками, иначе
	# правки в партию не попали бы — её собрал бы генератор из зерна
	nm.erase("gen_seed")
	nm.erase("gen_scale")
	m = nm
	_CMap.zones_of(m)
	map_name = nm_name
	_undo.clear()
	_redo.clear()
	dirty = false
	if _name_edit != null:
		_name_edit.text = map_name
	var hx: float = float(m["half_x"])
	var hz: float = float(m["half_z"])
	var pm := PlaneMesh.new()
	pm.size = Vector2(float(int(m["cols"])) * _CMap.CELL, float(int(m["rows"])) * _CMap.CELL)
	# Вершина на каждую клетку: шейдер поднимает её по высоте клеток
	pm.subdivide_width = int(m["cols"]) - 1
	pm.subdivide_depth = int(m["rows"]) - 1
	_ground.mesh = pm
	_ground.position = Vector3(-hx + pm.size.x * 0.5, 0.0, -hz + pm.size.y * 0.5)
	_img = Image.create(int(m["cols"]), int(m["rows"]), false, Image.FORMAT_RGBA8)
	_tex = ImageTexture.create_from_image(_img)
	_mat.set_shader_parameter("data", _tex)
	_mat.set_shader_parameter("origin", Vector2(-hx, -hz))
	_mat.set_shader_parameter("cells", Vector2(float(int(m["cols"])), float(int(m["rows"]))))
	_mat.set_shader_parameter("cell", _CMap.CELL)
	_mat.set_shader_parameter("grid_on", 1.0 if grid_on else 0.0)
	_focus = Vector3.ZERO
	_dist = clampf(hz * 2.3, CAM_MIN, CAM_MAX)
	_place_camera()
	_refresh_all()
	_sync_zone_ui()

func save_as(nm_name: String) -> bool:
	nm_name = _CMap.safe_name(nm_name)
	if nm_name == "":
		return false
	map_name = nm_name
	m["name"] = nm_name
	var ok: bool = _CMap.save_file(m, nm_name)
	if ok:
		dirty = false
		_fill_open_list()
	return ok

func open_map(nm_name: String) -> bool:
	var nm: Dictionary = _CMap.load_file(nm_name)
	if not _CMap.valid(nm):
		return false
	_set_map(nm, nm_name)
	return true

# ═════════════════════════════════════════════════════════════════════════════
# ОТМЕНА
# ═════════════════════════════════════════════════════════════════════════════
func _snapshot() -> Dictionary:
	return {"water": (m["water"] as PackedByteArray).duplicate(), "ground": (m["ground"] as PackedByteArray).duplicate(),
		"block": (m["block"] as PackedByteArray).duplicate(), "zone": (m["zone"] as PackedByteArray).duplicate(),
		"elev": (m["elev"] as PackedByteArray).duplicate(), "objects": (m["objects"] as Array).duplicate(true),
		"zones": (m["zones"] as Array).duplicate(true)}

func _restore(s: Dictionary) -> void:
	for k in ["water", "ground", "block", "zone", "elev", "objects", "zones"]:
		m[k] = s[k]
	_refresh_all()
	_sync_zone_ui()

## Запомнить состояние перед правкой (начало мазка)
func push_undo() -> void:
	_undo.append(_snapshot())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()
	dirty = true

func undo() -> bool:
	if _undo.is_empty():
		return false
	_redo.append(_snapshot())
	_restore(_undo.pop_back())
	return true

func redo() -> bool:
	if _redo.is_empty():
		return false
	_undo.append(_snapshot())
	_restore(_redo.pop_back())
	return true

# ═════════════════════════════════════════════════════════════════════════════
# КИСТИ
# ═════════════════════════════════════════════════════════════════════════════
func set_brush(id: String) -> bool:
	for b in BRUSHES:
		if String(b["id"]) == id:
			brush = b
			# Кисть выбрана не плиткой (стенд, горячая клавиша) — показать её раздел
			if _brush_list != null and not _brush_ids.has(id):
				_fill_brushes(int(b["cat"]), id)
			elif _brush_list != null:
				_brush_list.select(_brush_ids.find(id))
			_sync_params()
			return true
	return false

func _cell(x: float, z: float) -> int:
	var c: int = int(floor((x + float(m["half_x"])) / _CMap.CELL))
	var r: int = int(floor((z + float(m["half_z"])) / _CMap.CELL))
	if c < 0 or r < 0 or c >= int(m["cols"]) or r >= int(m["rows"]):
		return -1
	return r * int(m["cols"]) + c

func _cells_in_brush(pos: Vector3) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var cc: int = int(floor((pos.x + float(m["half_x"])) / _CMap.CELL))
	var cr: int = int(floor((pos.z + float(m["half_z"])) / _CMap.CELL))
	var rad: int = brush_size - 1
	var r2: float = (float(rad) + 0.5) * (float(rad) + 0.5)
	for dr in range(-rad, rad + 1):
		for dc in range(-rad, rad + 1):
			if float(dr * dr + dc * dc) > r2:
				continue
			var c: int = cc + dc
			var r: int = cr + dr
			if c >= 0 and r >= 0 and c < cols and r < rows:
				out.append(r * cols + c)
	return out

## Мазок кисти в точке (без записи отмены — её ставит начало мазка).
## first — нажатие (объекты-одиночки ставятся только им)
func paint_at(pos: Vector3, first: bool = true) -> void:
	var op: String = String(brush["op"])
	match op:
		"ground", "water", "block", "zone", "elev_set", "elev_add", "elev_smooth":
			_paint_cells(pos, op)
		"obj":
			_paint_object(pos, first)
		"erase":
			erase_at(pos)

func _paint_cells(pos: Vector3, op: String) -> void:
	var cells: PackedInt32Array = _cells_in_brush(pos)
	if cells.is_empty():
		return
	var water: PackedByteArray = m["water"]
	var ground: PackedByteArray = m["ground"]
	var block: PackedByteArray = m["block"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var src: PackedByteArray = elev.duplicate() if op == "elev_smooth" else PackedByteArray()
	paint_skipped = 0
	var guard: Dictionary = _solid_cells() if _Opt.editor_rules and (op == "block" or op == "water") and int(brush["v"]) != 0 else {}
	for i in cells:
		if _Opt.editor_rules:
			# Река не течёт по вершине; вода и скала не ложатся под постройку, старт, жилу
			if op == "water" and int(brush["v"]) != 0 and (not _CMap.water_cell_ok(m, i) or guard.has(i)):
				paint_skipped += 1
				continue
			if op == "block" and guard.has(i):
				paint_skipped += 1
				continue
			if op == "elev_add" and int(brush["v"]) > 0 and water[i] != 0 and float(int(elev[i]) + 1 - 128) * _CMap.ELEV_Q > _CMap.WATER_ELEV_MAX:
				paint_skipped += 1
				continue
		match op:
			"ground":
				ground[i] = int(brush["v"])
			"water":
				water[i] = int(brush["v"])
				if int(brush["v"]) != 0:
					block[i] = 0
			"block":
				block[i] = int(brush["v"])
				if int(brush["v"]) != 0:
					water[i] = 0
					zone[i] = 0
			"zone":
				zone[i] = clampi(p_zone, 1, _CMap.ZONE_MAX) if int(brush["v"]) != 0 else 0
				if int(brush["v"]) != 0:
					block[i] = 0
			"elev_set":
				elev[i] = clampi(128 + int(round(p_height / _CMap.ELEV_Q)), 0, 255)
			"elev_add":
				elev[i] = clampi(int(elev[i]) + int(brush["v"]), 128 - 24, 128 + 48)
			"elev_smooth":
				var c: int = i % cols
				var r: int = i / cols
				var sum := 0
				var cnt := 0
				for dr in range(-1, 2):
					for dc in range(-1, 2):
						var c2: int = c + dc
						var r2: int = r + dr
						if c2 >= 0 and r2 >= 0 and c2 < cols and r2 < rows:
							sum += int(src[r2 * cols + c2])
							cnt += 1
				elev[i] = int(round(float(sum) / float(cnt)))
	m["water"] = water
	m["ground"] = ground
	m["block"] = block
	m["zone"] = zone
	m["elev"] = elev
	for i2 in cells:
		_px(i2)
	_img_dirty = true
	# Краска и пойма рельеф не меняют — спрайты пересобирать незачем
	_relief_dirty = _relief_dirty or not (op in ["ground", "zone", "water"])
	if _Opt.editor_rules and op in ["water", "block"] and int(brush["v"]) != 0:
		_drop_nature_in(cells)
	if paint_skipped > 0 and _toast_lbl != null:
		_toast("Пропущено клеток: %d — %s" % [paint_skipped, "вода не ложится на вершину и под постройки" if op == "water" else ("скала не ложится под постройки" if op == "block" else "русло выше не поднять")])

## Клетки под постройками, стартами, лагерями, жилами и рудниками
func _solid_cells() -> Dictionary:
	var out: Dictionary = {}
	for o in m["objects"]:
		if not _CMap.SOLID.has(String(o["t"])):
			continue
		var r: float = minf(_CMap.foot_rect(o).size.x * 0.5, 7.0)
		var x: float = -r
		while x <= r:
			var z: float = -r
			while z <= r:
				var ci: int = _cell(float(o["x"]) + x, float(o["z"]) + z)
				if ci >= 0:
					out[ci] = true
				z += _CMap.CELL * 0.5
			x += _CMap.CELL * 0.5
	return out

## Лес и кусты в клетках, ставших водой или скалой, снимаются тем же мазком
var _relief_dirty: bool = true
func _drop_nature_in(cells: PackedInt32Array) -> void:
	var hit: Dictionary = {}
	for i in cells:
		hit[i] = true
	var objs: Array = m["objects"]
	var out: Array = []
	for o in objs:
		if _CMap.NATURE.has(String(o["t"])) and hit.has(_cell(float(o["x"]), float(o["z"]))) and _CMap.rule_why(m, o) != "":
			continue
		out.append(o)
	if out.size() != objs.size():
		m["objects"] = out
		_obj_dirty = true

func _snap(pos: Vector3) -> Vector3:
	if snap_on:
		var c: float = floor((pos.x + float(m["half_x"])) / _CMap.CELL)
		var r: float = floor((pos.z + float(m["half_z"])) / _CMap.CELL)
		return Vector3(-float(m["half_x"]) + (c + 0.5) * _CMap.CELL, 0.0, -float(m["half_z"]) + (r + 0.5) * _CMap.CELL)
	return Vector3(snappedf(pos.x, 0.1), 0.0, snappedf(pos.z, 0.1))

func _inside(pos: Vector3) -> bool:
	return absf(pos.x) < float(m["half_x"]) - 1.0 and absf(pos.z) < float(m["half_z"]) - 1.0

func _make_object(pos: Vector3) -> Dictionary:
	var o: Dictionary = {"t": String(brush["t"]), "x": snappedf(pos.x, 0.01), "z": snappedf(pos.z, 0.01)}
	match String(brush["t"]):
		"tree":
			o["k"] = int(brush["k"]) if int(brush["k"]) > 0 else _rng.randi_range(1, 4)
			o["s"] = p_scale
			o["f"] = p_tkind
			if _Opt.editor_tree_jitter:
				# Рост чуть разный: ряд одинаковых ёлок читается строем
				o["s"] = snappedf(clampf(p_scale * _CMap.tree_scale_jitter(pos.x, pos.z), 0.5, 2.0), 0.01)
		"bush":
			o["k"] = _rng.randi_range(1, 4)
			o["s"] = p_scale
		"deco":
			var ks: Array = brush["ks"]
			o["k"] = int(ks[_rng.randi() % ks.size()])
			o["s"] = p_scale
		"ore":
			o["res"] = String(brush["res"])
		"prop":
			var ids: Array = brush["pids"]
			o["id"] = String(ids[_rng.randi() % ids.size()])
			o["s"] = p_scale
			if int(brush.get("r", 0)) != 0:
				o["r"] = int(brush["r"])
		"citadel":
			o["guard"] = p_guard
		"mine":
			o["own"] = p_mine_own
			o["guard"] = p_guard
		"start":
			o["slot"] = int(brush["slot"])
		"bld":
			o["id"] = String(brush["bid"])
			o["slot"] = p_owner
		"squad":
			o["unit"] = String(brush["unit"])
			o["slot"] = p_owner
			o["n"] = p_count
			o["vet"] = p_vet
		"sluice":
			o["zone"] = clampi(p_zone, 1, _CMap.ZONE_MAX)
	return o

func _scatter_kind() -> bool:
	var t: String = String(brush.get("t", ""))
	return t == "tree" or t == "bush" or t == "deco"

## Запрет точки для объекта кисти (ТЗ 17.12.2026): "" — можно; иначе причина.
## Стена скалы — природе, жилам и рудникам (editor_no_cliff_objects); габарит
## за кромкой или на другом объекте — всем (editor_footprint_check)
func _deny(o: Dictionary, pool: Variant = null) -> String:
	var t: String = String(o.get("t", ""))
	if _Opt.editor_no_cliff_objects and (t in ["tree", "bush", "deco", "ore", "mine"]) \
			and _CMap.steep_at(m, float(o["x"]), float(o["z"])):
		return "отвесная стена скалы"
	if _Opt.editor_rules:
		var rw: String = _CMap.rule_why(m, o)
		if rw != "":
			return rw
	if _Opt.editor_footprint_check:
		var fs: int = _CMap.foot_state(m, o, null, pool)
		if fs == 1:
			return "габарит выходит за край карты"
		if fs == 2:
			return "место занято другим объектом"
	return ""

## Кисть «кучками»: 2-4 центра в круге кисти, деревья жмутся к центрам
## (ближе шага обычной россыпи, внахлёст), между кучками — прогалины
func _paint_clumps(pos: Vector3, rad: float) -> void:
	var objs: Array = m["objects"]
	var near: Array = []
	for o in objs:
		if String(o["t"]) == "tree" and absf(float(o["x"]) - pos.x) < rad + 3.0 and absf(float(o["z"]) - pos.z) < rad + 3.0:
			near.append(Vector2(float(o["x"]), float(o["z"])))
	var blockers: Array = _CMap.nature_blockers(m)
	var groups: int = clampi(int(round(rad * rad / 28.0)), 1, 6)
	for _g in range(groups):
		var ga: float = _rng.randf() * TAU
		var gr: float = sqrt(_rng.randf()) * maxf(rad - 2.0, 0.5)
		var gc := Vector2(pos.x + cos(ga) * gr, pos.z + sin(ga) * gr)
		var cnt: int = _rng.randi_range(4, 8)
		var spread: float = _rng.randf_range(1.6, 3.0)
		for _k in range(cnt * 4):
			if cnt <= 0:
				break
			# Плотнее к середине кучки: радиус — произведение двух жребиев
			var a: float = _rng.randf() * TAU
			var r: float = _rng.randf() * _rng.randf() * spread * 1.6
			# Вытянута поперёк взгляда: вглубь (по z) кучка уже — деревья встают
			# одно за другим внахлёст
			var q := Vector3(gc.x + cos(a) * r, 0.0, gc.y + sin(a) * r * 0.7)
			if not _inside(q):
				continue
			var ok := true
			for n in near:
				if (n as Vector2).distance_to(Vector2(q.x, q.z)) < 1.05:
					ok = false
					break
			if not ok:
				continue
			var no: Dictionary = _make_object(q)
			if _deny(no, blockers) != "":
				paint_skipped += 1
				continue
			near.append(Vector2(q.x, q.z))
			objs.append(no)
			cnt -= 1
	_obj_dirty = true

func _paint_object(pos: Vector3, first: bool) -> void:
	var objs: Array = m["objects"]
	if first:
		paint_skipped = 0
	if _scatter_kind() and brush_size > 1:
		# Россыпь: по площади кисти, не ближе шага друг к другу
		var rad: float = float(brush_size - 1) * _CMap.CELL + 1.0
		if not first and _last_scatter.is_finite() and _last_scatter.distance_to(pos) < rad * 0.7:
			return
		_last_scatter = pos
		if p_clump and _Opt.editor_tree_jitter and String(brush["t"]) == "tree":
			_paint_clumps(pos, rad)
			return
		var blockers: Array = _CMap.nature_blockers(m) if _Opt.editor_footprint_check else []
		var gap: float = 2.1 if String(brush["t"]) == "tree" else 1.4
		var want: int = maxi(1, int(rad * rad * (0.14 if String(brush["t"]) == "tree" else 0.06)))
		var near: Array = []
		for o in objs:
			if String(o["t"]) == String(brush["t"]) and absf(float(o["x"]) - pos.x) < rad + gap and absf(float(o["z"]) - pos.z) < rad + gap:
				near.append(Vector2(float(o["x"]), float(o["z"])))
		for _k in range(want * 3):
			if want <= 0:
				break
			var a: float = _rng.randf() * TAU
			var r: float = sqrt(_rng.randf()) * rad
			var q := Vector3(pos.x + cos(a) * r, 0.0, pos.z + sin(a) * r)
			if not _inside(q):
				continue
			var ok := true
			for n in near:
				if (n as Vector2).distance_to(Vector2(q.x, q.z)) < gap:
					ok = false
					break
			if not ok:
				continue
			var so: Dictionary = _make_object(q)
			# Стена скалы и чужой габарит кистью пропускаются (ТЗ 17.12.2026)
			if _deny(so, blockers) != "":
				paint_skipped += 1
				continue
			near.append(Vector2(q.x, q.z))
			objs.append(so)
			want -= 1
		_obj_dirty = true
		return
	if not first and not _scatter_kind():
		return
	var at: Vector3 = _snap(pos)
	if not _inside(at):
		return
	if not first:
		if _last_scatter.is_finite() and _last_scatter.distance_to(at) < 2.0:
			return
	_last_scatter = at
	# Одиночное дерево сходит с решётки клеток (ТЗ 17.12.2026, editor_tree_jitter):
	# протяжка кистью в 1 клетку давала ряд через 2 м — «солдатский строй»
	if _Opt.editor_tree_jitter and String(brush["t"]) == "tree":
		var jt: Vector2 = _CMap.tree_jitter(at.x, at.z)
		at = Vector3(at.x + jt.x, 0.0, at.z + jt.y)
	place_why = _deny(_ghost_object(at))
	if place_why != "":
		paint_skipped += 1
		if first and _toast_lbl != null:
			_toast("Нельзя: " + place_why)
		return
	if String(brush["t"]) == "start":
		# Старт слота один: прежний снимается
		for i in range(objs.size() - 1, -1, -1):
			if String(objs[i]["t"]) == "start" and int(objs[i]["slot"]) == int(brush["slot"]):
				objs.remove_at(i)
	objs.append(_make_object(at))
	_obj_dirty = true

## Стереть объекты в радиусе кисти; сколько снято
func erase_at(pos: Vector3) -> int:
	var objs: Array = m["objects"]
	var rad: float = maxf(float(brush_size - 1) * _CMap.CELL + 1.0, 1.6)
	var n := 0
	for i in range(objs.size() - 1, -1, -1):
		var dx: float = float(objs[i]["x"]) - pos.x
		var dz: float = float(objs[i]["z"]) - pos.z
		if dx * dx + dz * dz <= rad * rad:
			objs.remove_at(i)
			n += 1
	if n > 0:
		_obj_dirty = true
	return n

# ═════════════════════════════════════════════════════════════════════════════
# ПРОВЕРКА КАРТЫ
# ═════════════════════════════════════════════════════════════════════════════
func _solid_mask() -> PackedByteArray:
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var n: int = cols * rows
	var water: PackedByteArray = m["water"]
	var block: PackedByteArray = m["block"]
	var zone: PackedByteArray = m["zone"]
	var elev: PackedByteArray = m["elev"]
	var zs: Array = _CMap.zones_of(m)
	var s := PackedByteArray()
	s.resize(n)
	for i in range(n):
		var z: int = zone[i]
		var wet: bool = bool((zs[z - 1] as Dictionary).get("flooded", false)) if z > 0 else water[i] == _CMap.W_DEEP
		var steep := false
		var e: int = elev[i]
		var c: int = i % cols
		if c > 0 and absi(int(elev[i - 1]) - e) >= STEEP_Q: steep = true
		elif c < cols - 1 and absi(int(elev[i + 1]) - e) >= STEEP_Q: steep = true
		elif i >= cols and absi(int(elev[i - cols]) - e) >= STEEP_Q: steep = true
		elif i + cols < n and absi(int(elev[i + cols]) - e) >= STEEP_Q: steep = true
		s[i] = 1 if (wet or block[i] != 0 or steep) else 0
	return s

## Клетки, достижимые от точки (заливка по 4 соседям)
func _flood_from(solid: PackedByteArray, x: float, z: float) -> PackedByteArray:
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var seen := PackedByteArray()
	seen.resize(cols * rows)
	var start: int = _cell(x, z)
	if start < 0:
		return seen
	if solid[start] != 0:
		# Точка в преграде — ближайшая свободная клетка рядом
		var best := -1
		var bd := 1 << 30
		for dr in range(-5, 6):
			for dc in range(-5, 6):
				var c: int = start % cols + dc
				var r: int = start / cols + dr
				if c < 0 or r < 0 or c >= cols or r >= rows or solid[r * cols + c] != 0:
					continue
				if dr * dr + dc * dc < bd:
					bd = dr * dr + dc * dc
					best = r * cols + c
		if best < 0:
			return seen
		start = best
	var q := PackedInt32Array()
	q.resize(cols * rows)
	var head := 0
	var tail := 1
	q[0] = start
	seen[start] = 1
	while head < tail:
		var cur: int = q[head]
		head += 1
		var c0: int = cur % cols
		for nb in [cur - 1 if c0 > 0 else -1, cur + 1 if c0 < cols - 1 else -1, cur - cols, cur + cols]:
			var j: int = nb
			if j < 0 or j >= seen.size() or seen[j] != 0 or solid[j] != 0:
				continue
			seen[j] = 1
			q[tail] = j
			tail += 1
	return seen

func _near_seen(seen: PackedByteArray, x: float, z: float) -> bool:
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var i: int = _cell(x, z)
	if i < 0:
		return false
	for dr in range(-4, 5):
		for dc in range(-4, 5):
			var c: int = i % cols + dc
			var r: int = i / cols + dr
			if c >= 0 and r >= 0 and c < cols and r < rows and seen[r * cols + c] != 0:
				return true
	return false

## Проверка карты: {"ok": bool, "errors": [...], "warnings": [...], "info": [...]}
func validate() -> Dictionary:
	var errors: Array = []
	var warns: Array = []
	var info: Array = []
	var solid: PackedByteArray = _solid_mask()
	var p0: Vector3 = _CMap.start_of(m, 0)
	if not p0.is_finite():
		errors.append("Нет точки старта Игрока (слот 1) — раздел «Стороны».")
	elif solid[maxi(_cell(p0.x, p0.z), 0)] != 0:
		warns.append("Старт Игрока стоит в воде/скале — база будет вынесена на ближайшую сушу.")
	if not _CMap.start_of(m, 1).is_finite():
		warns.append("Нет старта Красного (слот 2): его база встанет в углу по умолчанию.")
	var camps: Array = _CMap.objects_of(m, "camp")
	if camps.is_empty():
		warns.append("Лагеря орды нет — орды в партии не будет (волны, штурм, вожак).")
	else:
		var seen: PackedByteArray = _flood_from(solid, float(camps[0]["x"]), float(camps[0]["z"]))
		for slot in range(4):
			var sp: Vector3 = _CMap.start_of(m, slot)
			if not sp.is_finite():
				continue
			if _near_seen(seen, sp.x, sp.z):
				info.append("Орда дойдёт до старта слота %d." % (slot + 1))
			else:
				warns.append("От лагеря орды нет дороги к старту слота %d (вода без брода, скалы, крутой склон). Орда туда не пойдёт." % (slot + 1))
		for e in _CMap.objects_of(m, "entry"):
			if not _near_seen(seen, float(e["x"]), float(e["z"])):
				warns.append("Точка входа волн (%d, %d) отрезана от лагеря орды." % [int(e["x"]), int(e["z"])])
		if _CMap.objects_of(m, "entry").is_empty():
			info.append("Точек входа волн нет — орда входит с ближайшей кромки карты.")
	if p0.is_finite() and _CMap.start_of(m, 1).is_finite():
		var seen_p: PackedByteArray = _flood_from(solid, p0.x, p0.z)
		var p1: Vector3 = _CMap.start_of(m, 1)
		if not _near_seen(seen_p, p1.x, p1.z):
			warns.append("Между базами Игрока и Красного нет сухопутной дороги.")
	var zone: PackedByteArray = m["zone"]
	# Старты: два слота в одной точке и база в пойме (аудит 09.12.2026)
	for sa in range(4):
		var pa: Vector3 = _CMap.start_of(m, sa)
		if not pa.is_finite():
			continue
		var ca: int = _cell(pa.x, pa.z)
		if ca >= 0 and zone[ca] != 0:
			warns.append("Старт слота %d стоит в пойме %d — при затоплении база окажется в воде." % [sa + 1, int(zone[ca])])
		for sb in range(sa + 1, 4):
			var pb: Vector3 = _CMap.start_of(m, sb)
			if pb.is_finite() and pa.distance_to(pb) < 40.0:
				warns.append("Старты слотов %d и %d ближе 40 м — базы встанут друг на друга." % [sa + 1, sb + 1])
	for so in _CMap.objects_of(m, "sluice"):
		var sc: int = _cell(float(so["x"]), float(so["z"]))
		if sc >= 0 and solid[sc] != 0:
			warns.append("Шлюз поймы %d стоит в воде/скале — к нему не подвести бойцов, кнопка не включится." % int(so.get("zone", 1)))
	for zi in range(1, _CMap.ZONE_MAX + 1):
		var has: bool = zone.has(zi)
		var sl := 0
		for s in _CMap.objects_of(m, "sluice"):
			if int(s.get("zone", 1)) == zi:
				sl += 1
		var auto: float = float((_CMap.zones_of(m)[zi - 1] as Dictionary).get("auto_min", 0.0))
		if has and sl == 0 and auto <= 0.0:
			warns.append("Пойма %d без шлюза и без паводка по часам — её состояние не изменится." % zi)
		if not has and sl > 0:
			warns.append("Шлюз поймы %d стоит, а клеток этой поймы нет." % zi)
	var cnt: Dictionary = {}
	for o in m["objects"]:
		cnt[String(o["t"])] = int(cnt.get(String(o["t"]), 0)) + 1
	info.append("Объектов: деревьев %d, декора %d, россыпей %d, рудников %d, построек %d, отрядов %d, логов %d." % [
		int(cnt.get("tree", 0)), int(cnt.get("bush", 0)) + int(cnt.get("deco", 0)), int(cnt.get("ore", 0)),
		int(cnt.get("mine", 0)), int(cnt.get("bld", 0)), int(cnt.get("squad", 0)), int(cnt.get("lair", 0))])
	if int(cnt.get("ore", 0)) + int(cnt.get("mine", 0)) == 0:
		warns.append("На карте нет ни золота, ни камня.")
	if int(cnt.get("tree", 0)) == 0:
		warns.append("На карте нет деревьев — дерево добывать негде.")
	if _Opt.editor_rules:
		var rr: Dictionary = _CMap.rule_report(m)
		for k in rr["why"]:
			warns.append("%s: %d шт. — кнопка «Починить» снимет природу, остальное передвиньте." % [k, int(rr["why"][k])])
		if int(rr["peak"]) > 0:
			warns.append("Вода на возвышенности (выше %.1f м): %d клеток — река на вершине." % [_CMap.WATER_ELEV_MAX, int(rr["peak"])])
	return {"ok": errors.is_empty(), "errors": errors, "warnings": warns, "info": info}

# ═════════════════════════════════════════════════════════════════════════════
# ТЕСТ
# ═════════════════════════════════════════════════════════════════════════════
## Подготовить запуск партии на этой карте (без смены сцены — её делает кнопка)
func arm_test(sandbox: bool) -> bool:
	if not bool(validate()["ok"]):
		return false
	_CMap.editor_map = m
	_CMap.editor_name = map_name
	_CMap.selected = m
	_CMap.test_from_editor = true
	GameManager.pending_load = {}
	if _Opt.lobby_slots:
		preload("res://scripts/lobby/LobbySetup.gd").reset_defaults()
	if sandbox:
		Engine.set_meta("sandbox_force", true)
	return true

func _run_test(sandbox: bool) -> void:
	if not arm_test(sandbox):
		_show_report(validate())
		return
	get_tree().change_scene_to_file("res://scenes/Main.tscn")

func _to_menu() -> void:
	_CMap.test_from_editor = false
	_CMap.editor_map = m
	_CMap.editor_name = map_name
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")

# ═════════════════════════════════════════════════════════════════════════════
# ОТРИСОВКА ДАННЫХ
# ═════════════════════════════════════════════════════════════════════════════
func _px(i: int) -> void:
	var cols: int = int(m["cols"])
	_img.set_pixel(i % cols, i / cols, Color8(int((m["ground"] as PackedByteArray)[i]), int((m["water"] as PackedByteArray)[i]),
		int((m["zone"] as PackedByteArray)[i]) + 16 * int((m["block"] as PackedByteArray)[i]), int((m["elev"] as PackedByteArray)[i])))

func _refresh_all() -> void:
	var cols: int = int(m["cols"])
	var rows: int = int(m["rows"])
	var n: int = cols * rows
	var g: PackedByteArray = m["ground"]
	var w: PackedByteArray = m["water"]
	var z: PackedByteArray = m["zone"]
	var b: PackedByteArray = m["block"]
	var e: PackedByteArray = m["elev"]
	var raw := PackedByteArray()
	raw.resize(n * 4)
	for i in range(n):
		raw[i * 4] = g[i]
		raw[i * 4 + 1] = w[i]
		raw[i * 4 + 2] = int(z[i]) + 16 * int(b[i])
		raw[i * 4 + 3] = e[i]
	_img.set_data(cols, rows, false, Image.FORMAT_RGBA8, raw)
	_img_dirty = true
	_obj_dirty = true

# ── высота полотна (та же формула, что в шейдере cmap_editor) ────────────────
func _cell_h(c: int, r: int) -> float:
	var cols: int = int(m["cols"])
	c = clampi(c, 0, cols - 1)
	r = clampi(r, 0, int(m["rows"]) - 1)
	var i: int = r * cols + c
	var e: float = float(int((m["elev"] as PackedByteArray)[i]) - 128) * _CMap.ELEV_Q
	if (m["block"] as PackedByteArray)[i] != 0:
		e += 1.8
	var w: int = (m["water"] as PackedByteArray)[i]
	if w == _CMap.W_DEEP:
		e -= 0.9
	elif w == _CMap.W_FORD:
		e -= 0.35
	elif (m["zone"] as PackedByteArray)[i] != 0:
		e -= 0.3
	return e

## Высота полотна в точке (м, с утрированием рельефа)
func height_at(x: float, z: float) -> float:
	if m.is_empty():
		return 0.0
	var cx: float = (x + float(m["half_x"])) / _CMap.CELL - 0.5
	var cz: float = (z + float(m["half_z"])) / _CMap.CELL - 0.5
	var c0: int = int(floor(cx))
	var r0: int = int(floor(cz))
	var fx: float = cx - float(c0)
	var fz: float = cz - float(r0)
	var a: float = lerpf(_cell_h(c0, r0), _cell_h(c0 + 1, r0), fx)
	var b: float = lerpf(_cell_h(c0, r0 + 1), _cell_h(c0 + 1, r0 + 1), fx)
	return lerpf(a, b, fz) * _relief

# ═════════════════════════════════════════════════════════════════════════════
# ЖИВОЙ ВИД ОБЪЕКТОВ: спрайты партии, пачками по картинке
# ═════════════════════════════════════════════════════════════════════════════
const BLD_W := {"castle": 12.0, "barracks": 8.0, "archery": 7.0, "smithy": 7.0, "house": 4.5, "tower": 4.0,
	"market": 7.0, "storehouse": 6.0, "stable": 8.0, "siege_workshop": 8.0, "goblin_hut": 5.0}
const UNIT_H := {"horseman": 2.3, "catapult": 2.2, "big_goblin": 2.5, "goblin_rider": 2.1, "worker": 1.4}

## Куски картинки объекта: [[текстура, dx, dz, высота|-ширина, оттенок], ...]
## (высота > 0 — по высоте, < 0 — по ширине; ширина/высота из пропорции кадра)
func _parts_of(o: Dictionary) -> Array:
	var t: String = String(o.get("t", ""))
	var s: float = float(o.get("s", 1.0))
	var slot: int = int(o.get("slot", 0))
	var out: Array = []
	match t:
		"tree":
			var f: int = int(o.get("f", 0))
			var tint := Color.WHITE if f == 0 else (Color(0.62, 0.78, 0.66) if f == 1 else Color(1.0, 1.0, 0.86))
			out.append([_Art.object_tex(o), 0.0, 0.0, 4.6 * s, tint])
		"bush":
			out.append([_Art.object_tex(o), 0.0, 0.0, 1.5 * s, Color.WHITE])
		"deco":
			var k: int = int(o.get("k", 1))
			var h: float = 1.7 if k == 16 or k == 17 else (1.9 if k == 18 else 0.9)
			out.append([_Art.object_tex(o), 0.0, 0.0, h * s, Color.WHITE])
		"ore":
			if String(o.get("res", "gold")) == "gold":
				out.append([_Art.frame(_Art.GOLD % 1), -0.9, -0.4, 1.3, Color.WHITE])
				out.append([_Art.frame(_Art.GOLD % 3), 0.9, -0.2, 1.1, Color.WHITE])
				out.append([_Art.frame(_Art.GOLD % 5), 0.0, 0.8, 1.0, Color.WHITE])
			else:
				out.append([_Art.frame(_Art.ROCK % 1), -0.8, -0.3, 1.2, Color.WHITE])
				out.append([_Art.frame(_Art.ROCK % 2), 0.9, 0.0, 0.95, Color.WHITE])
				out.append([_Art.frame(_Art.ROCK % 3), -0.1, 0.9, 0.85, Color.WHITE])
		"prop":
			var fid: String = String(o.get("id", ""))
			out.append([_Art.object_tex(o), 0.0, _Fort.size_of(fid, s).y * 0.5 if _Fort.is_flat(fid) else 0.0, _Fort.size_of(fid, s).y, Color.WHITE])
		"citadel":
			out.append([_Art.object_tex(o), 0.0, 0.0, -9.0, Color.WHITE])
			out.append([_Art.flag(Color(0.9, 0.9, 0.9)), 5.4, 1.0, 3.0, Color.WHITE])
		"mine":
			out.append([_Art.object_tex(o), 0.0, 0.0, -6.0, Color.WHITE])
			if bool(o.get("guard", false)):
				out.append([_Art.frame(String(_Art.WILD["goblin_spearman"])), 3.6, 2.0, 1.5, Color.WHITE])
				out.append([_Art.frame(String(_Art.WILD["goblin_spearman"])), -3.4, 2.2, 1.5, Color.WHITE])
		"bld":
			var bid: String = String(o.get("id", "house"))
			out.append([_Art.building(bid, slot), 0.0, 0.0, -float(BLD_W.get(bid, 6.0)), Color.WHITE])
		"start":
			out.append([_Art.building("castle", slot), 0.0, 0.0, -12.0, Color.WHITE])
			out.append([_Art.flag(_Art.slot_color(slot)), 6.5, 3.0, 3.2, Color.WHITE])
		"squad":
			var uid: String = String(o.get("unit", "spearman"))
			var tx: Texture2D = _Art.unit(uid, slot)
			var n: int = clampi(int(ceil(float(int(o.get("n", 1))) / 6.0)), 1, 9)
			var h2: float = float(UNIT_H.get(uid, 1.7))
			var cols: int = int(ceil(sqrt(float(n))))
			var gap: float = h2 * 0.75
			for k2 in range(n):
				var cx: float = (float(k2 % cols) - float(cols - 1) * 0.5) * gap
				var cz: float = (float(k2 / cols) - float((n - 1) / cols) * 0.5) * gap
				out.append([tx, cx, cz, h2, Color.WHITE])
		"camp":
			out.append([_Art.frame(_Art.HUT), -3.2, -2.0, -4.6, Color.WHITE])
			out.append([_Art.frame(_Art.HUT), 3.4, -1.2, -4.2, Color.WHITE])
			out.append([_Art.frame(_Art.HUT), 0.2, 3.0, -5.0, Color.WHITE])
		"entry":
			out.append([_Art.entry(), 0.0, 0.0, -4.0, Color.WHITE])
		"lair":
			out.append([_Art.frame(_Art.LAIR_TREE), 0.0, 0.0, 5.0, Color.WHITE])
			out.append([_Art.frame(_Art.LAIR_SPIKE), -2.4, 1.4, 1.7, Color.WHITE])
			out.append([_Art.frame(_Art.LAIR_SPIKE), 2.3, 1.0, 1.7, Color.WHITE])
		"sluice":
			out.append([_Art.sluice(int(o.get("zone", 1))), 0.0, 0.0, -4.4, Color.WHITE])
	return out

func _sprite_mmi(root: Node3D, pool: Dictionary, tex: Texture2D, ghost: bool) -> MultiMesh:
	var key: int = tex.get_instance_id()
	if pool.has(key):
		return (pool[key] as MultiMeshInstance3D).multimesh
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.center_offset = Vector3(0.0, 0.5, 0.0)
	mm.mesh = q
	mm.custom_aabb = AABB(Vector3(-3000.0, -60.0, -3000.0), Vector3(6000.0, 200.0, 6000.0))
	mmi.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = _spr_shader
	mat.set_shader_parameter("tex", tex)
	mat.set_shader_parameter("ghost", 1.0 if ghost else 0.0)
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)
	pool[key] = mmi
	return mm

## Разложить куски объектов по пачкам; buckets: id текстуры → [текстура, [Transform3D], [Color]]
func _collect(objs: Array, buckets: Dictionary, tint: Color) -> void:
	for o in objs:
		var ox: float = float(o.get("x", 0.0))
		var oz: float = float(o.get("z", 0.0))
		for p in _parts_of(o):
			var tex: Texture2D = p[0]
			if tex == null:
				continue
			var asp: float = tex.get_size().x / maxf(tex.get_size().y, 1.0)
			var hv: float = float(p[3])
			var w: float = hv * asp if hv > 0.0 else -hv
			var h: float = hv if hv > 0.0 else -hv / asp
			var x: float = ox + float(p[1])
			var z: float = oz + float(p[2])
			var key: int = tex.get_instance_id()
			if not buckets.has(key):
				buckets[key] = [tex, [], []]
			(buckets[key][1] as Array).append(Transform3D(Basis().scaled(Vector3(w, h, 1.0)), Vector3(x, height_at(x, z) - 0.05, z)))
			var c: Color = p[4]
			(buckets[key][2] as Array).append(Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, 1.0))

func _flush(root: Node3D, pool: Dictionary, buckets: Dictionary, ghost: bool) -> void:
	for k in pool:
		(pool[k] as MultiMeshInstance3D).multimesh.instance_count = 0
	for k2 in buckets:
		var b: Array = buckets[k2]
		var mm: MultiMesh = _sprite_mmi(root, pool, b[0], ghost)
		var xs: Array = b[1]
		var cs: Array = b[2]
		mm.instance_count = xs.size()
		for i in range(xs.size()):
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_color(i, cs[i])

func _rebuild_objects() -> void:
	var buckets: Dictionary = {}
	_collect(m["objects"], buckets, Color.WHITE)
	_flush(_spr_root, _spr_pool, buckets, false)
	# Подписи — только числа: численность отряда, номер слота у старта, номер поймы у шлюза
	for c in _labels.get_children():
		_labels.remove_child(c)
		c.queue_free()
	for o in m["objects"]:
		var t: String = String(o["t"])
		var txt := ""
		var col := Color.WHITE
		var up := 2.6
		match t:
			"squad":
				txt = "%d%s" % [int(o.get("n", 0)), (" ★%d" % int(o["vet"])) if int(o.get("vet", 0)) > 0 else ""]
				col = OWNER_COL.get(int(o.get("slot", 0)), Color.WHITE)
				up = 3.2
			"start":
				txt = "%d" % (int(o.get("slot", 0)) + 1)
				col = OWNER_COL.get(int(o.get("slot", 0)), Color.WHITE)
				up = 9.5
			"sluice":
				txt = "%d" % int(o.get("zone", 1))
				col = _Art.zone_color(int(o.get("zone", 1)))
				up = 5.2
		if txt == "":
			continue
		var lb := Label3D.new()
		lb.text = txt
		lb.modulate = col
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.fixed_size = true
		lb.pixel_size = 0.0007
		lb.font_size = 28
		lb.outline_size = 9
		var x: float = float(o["x"])
		var z: float = float(o["z"])
		lb.position = Vector3(x, height_at(x, z) + up, z)
		_labels.add_child(lb)

# ── призрак кисти: что встанет и можно ли ───────────────────────────────────
## Объект, который поставит клик (без жребия: картинка — первый вариант кисти)
func _ghost_object(at: Vector3) -> Dictionary:
	var o: Dictionary = {"t": String(brush.get("t", "")), "x": at.x, "z": at.z}
	match String(o["t"]):
		"tree":
			o["k"] = maxi(int(brush.get("k", 0)), 1)
			o["s"] = p_scale
			o["f"] = p_tkind
		"bush":
			o["k"] = 1
			o["s"] = p_scale
		"deco":
			o["k"] = int((brush.get("ks", [1]) as Array)[0])
			o["s"] = p_scale
		"ore":
			o["res"] = String(brush.get("res", "gold"))
		"prop":
			o["id"] = String((brush.get("pids", ["stones"]) as Array)[0])
			o["s"] = p_scale
		"citadel":
			o["guard"] = p_guard
		"mine":
			o["own"] = p_mine_own
			o["guard"] = p_guard
		"start":
			o["slot"] = int(brush.get("slot", 0))
		"bld":
			o["id"] = String(brush.get("bid", "house"))
			o["slot"] = p_owner
		"squad":
			o["unit"] = String(brush.get("unit", "spearman"))
			o["slot"] = p_owner
			o["n"] = p_count
			o["vet"] = p_vet
		"sluice":
			o["zone"] = p_zone
	return o

## 0 — можно, 1 — встанет, но в воде/скале (проверка предупредит), 2 — нельзя (за краем)
func place_state(at: Vector3) -> int:
	if m.is_empty() or not _inside(at):
		return 2
	var i: int = _cell(at.x, at.z)
	if i < 0:
		return 2
	# Стена скалы и габарит (ТЗ 17.12.2026): запрещающий призрак, клик не ставит
	place_why = _deny(_ghost_object(at))
	if place_why != "":
		return 2
	if (m["block"] as PackedByteArray)[i] != 0 or (m["water"] as PackedByteArray)[i] == _CMap.W_DEEP:
		return 1
	if String(brush.get("t", "")) in ["start", "bld", "camp", "sluice"] and (m["zone"] as PackedByteArray)[i] != 0:
		return 1
	return 0

func _update_ghost() -> void:
	var buckets: Dictionary = {}
	var show: bool = _hover and String(brush.get("op", "")) == "obj" and not (_scatter_kind() and brush_size > 1)
	_ghost_why = ""
	if show:
		var at: Vector3 = _snap(_cursor)
		var st: int = place_state(at)
		_ghost_why = place_why if st == 2 else ""
		var tint: Color = [Color(0.75, 1.0, 0.75), Color(1.0, 0.78, 0.35), Color(1.0, 0.35, 0.3)][st]
		_collect([_ghost_object(at)], buckets, tint)
	_flush(_ghost_root, _ghost_pool, buckets, true)

## Подкраска области кисти по её делу
func _brush_fill() -> Color:
	var op: String = String(brush.get("op", ""))
	match op:
		"ground":
			return [Color(0.4, 0.8, 0.3, 0.25), Color(1.0, 0.9, 0.5, 0.3), Color(0.8, 0.45, 0.2, 0.3), Color(0.2, 0.5, 0.2, 0.3), Color(0.7, 0.7, 0.75, 0.3)][clampi(int(brush.get("v", 0)), 0, 4)]
		"water":
			return [Color(0.5, 0.9, 0.3, 0.25), Color(0.2, 0.5, 1.0, 0.35), Color(0.6, 0.9, 1.0, 0.3)][clampi(int(brush.get("v", 0)), 0, 2)]
		"elev_add":
			return Color(1.0, 0.9, 0.4, 0.18) if int(brush.get("v", 1)) > 0 else Color(0.5, 0.35, 0.2, 0.22)
		"elev_set", "elev_smooth":
			return Color(1.0, 0.95, 0.6, 0.16)
		"block":
			return Color(0.5, 0.5, 0.55, 0.35) if int(brush.get("v", 1)) != 0 else Color(0.5, 0.9, 0.3, 0.2)
		"zone":
			var zc: Color = _Art.zone_color(p_zone)
			return Color(zc.r, zc.g, zc.b, 0.3) if int(brush.get("v", 1)) != 0 else Color(0.5, 0.9, 0.3, 0.2)
		"erase":
			return Color(1.0, 0.3, 0.25, 0.25)
		"obj":
			return Color(0.6, 1.0, 0.5, 0.16) if _scatter_kind() and brush_size > 1 else Color(0, 0, 0, 0)
	return Color(0, 0, 0, 0)

func _update_brush_ring() -> void:
	if not _hover:
		_mat.set_shader_parameter("brush", Vector3(0.0, 0.0, 0.0))
		return
	var op: String = String(brush.get("op", ""))
	var rad: float = float(brush_size - 1) * _CMap.CELL + 1.0
	if op == "obj" and not (_scatter_kind() and brush_size > 1):
		rad = 1.2
	var at: Vector3 = _snap(_cursor) if op == "obj" else _cursor
	_mat.set_shader_parameter("brush", Vector3(at.x, at.z, rad))
	_mat.set_shader_parameter("brush_fill", _brush_fill())

# ═════════════════════════════════════════════════════════════════════════════
# БЫСТРАЯ ГЕНЕРАЦИЯ
# ═════════════════════════════════════════════════════════════════════════════
## Заготовка карты: рельеф, река с бродами (river 2 — с поймами, шлюзами и
## заливным лугом), старты, ресурсы, рудники, орда, лес и декор. Ответ — validate()
func generate(seed: int = -1, river: int = 2, sides: int = 2, forest: float = 1.0, size_idx: int = -1) -> Dictionary:
	if seed < 0:
		seed = int(Time.get_ticks_usec() % 1000000)
	var idx: int = size_idx if size_idx >= 0 else (_size_opt.selected if _size_opt != null else 2)
	idx = clampi(idx, 0, SIZES.size() - 1)
	var nm: Dictionary = _Gen.generate(float(SIZES[idx][1]), float(SIZES[idx][2]), seed, river, sides, forest)
	_set_map(nm, "Заготовка %d" % seed)
	dirty = true
	_gen_seed = seed
	return validate()

func _build_gen_popup() -> void:
	_gen_pop = PopupPanel.new()
	_gen_pop.name = "GenPopup"
	_ui.add_child(_gen_pop)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(300, 0)
	_gen_pop.add_child(vb)
	var ttl := Label.new()
	ttl.text = "Быстрая карта"
	ttl.add_theme_font_size_override("font_size", 18)
	vb.add_child(ttl)
	_gen_river = _row_option(vb, "Вода", ["Без реки", "Река и броды", "Река, поймы, шлюзы"], func(_i: int): pass).get_child(1) as OptionButton
	_gen_river.select(2)
	_gen_sides = _row_option(vb, "Сторон", ["2", "4"], func(_i: int): pass).get_child(1) as OptionButton
	var fr := _row_spin(vb, "Лес ×", 0.4, 1.6, 0.1, 1.0, func(_v: float): pass)
	_gen_forest = fr.get_child(1) as SpinBox
	var sr := _row_spin(vb, "Зерно", 0, 999999, 1, 1210, func(_v: float): pass)
	_gen_seed_box = sr.get_child(1) as SpinBox
	var dice := _btn("🎲", func(): _gen_seed_box.value = float(randi() % 1000000), "Случайное зерно")
	sr.add_child(dice)
	var note := Label.new()
	note.text = "Размер — как в списке «Размер» сверху. Текущая карта заменится."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 12)
	note.modulate = Color(0.8, 0.82, 0.86)
	vb.add_child(note)
	var go := _btn("Создать карту", func():
		_gen_pop.hide()
		var rep: Dictionary = generate(int(_gen_seed_box.value), _gen_river.selected, 4 if _gen_sides.selected == 1 else 2, _gen_forest.value)
		_toast("Готово: зерно %d — %s" % [_gen_seed, "годна к игре" if bool(rep["ok"]) and (rep["warnings"] as Array).is_empty() else "есть замечания, см. «Проверить»"]), "")
	go.add_theme_font_size_override("font_size", 16)
	vb.add_child(go)

# ═════════════════════════════════════════════════════════════════════════════
# КАДР И ВВОД
# ═════════════════════════════════════════════════════════════════════════════
const OBJ_REBUILD_SEC := 0.2
var _obj_wait: float = 0.0
## Стендам: сколько раз пересобраны спрайты
var rebuilds: int = 0

func _process(delta: float) -> void:
	var mv := Vector3.ZERO
	var typing: bool = get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is SpinBox
	if not typing and not Input.is_key_pressed(KEY_CTRL):
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): mv.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): mv.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): mv.z -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): mv.z += 1.0
	if mv != Vector3.ZERO:
		_focus += mv.normalized() * _dist * 0.9 * delta
		_place_camera()
	# Кисти высоты «поднять/опустить» при удержании — раз в 0.12 с
	if _lmb and String(brush["op"]) == "elev_add":
		_add_t -= delta
		if _add_t <= 0.0:
			_add_t = 0.12
			paint_at(_cursor, false)
	if _img_dirty:
		_img_dirty = false
		_tex.update(_img)
		if _relief_dirty or not _Opt.editor_lazy_rebuild:
			_obj_dirty = true      # объекты стоят на рельефе — поднять/опустить с ним
		_relief_dirty = false
	# Пока кнопка зажата — не чаще OBJ_REBUILD_SEC: на 4500 объектах полная
	# пересборка на каждый мазок и была рывком кисти
	_obj_wait -= delta
	if _obj_dirty and (not _Opt.editor_lazy_rebuild or not _lmb or _obj_wait <= 0.0):
		_obj_dirty = false
		_obj_wait = OBJ_REBUILD_SEC
		rebuilds += 1
		_rebuild_objects()
		_ghost_dirty = true
	if _ghost_dirty:
		_ghost_dirty = false
		_update_ghost()
		_update_brush_ring()
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0 and _toast_lbl != null:
			_toast_lbl.visible = false
	if _status != null:
		var i: int = _cell(_cursor.x, _cursor.z) if _hover else -1
		var cell_txt := "—"
		if i >= 0:
			cell_txt = "x %.0f  z %.0f   высота %+.2f м" % [_cursor.x, _cursor.z, float(int((m["elev"] as PackedByteArray)[i]) - 128) * _CMap.ELEV_Q]
			var w: int = (m["water"] as PackedByteArray)[i]
			if w == _CMap.W_DEEP: cell_txt += "   вода"
			elif w == _CMap.W_FORD: cell_txt += "   брод"
			if (m["block"] as PackedByteArray)[i] != 0: cell_txt += "   скала"
			if (m["zone"] as PackedByteArray)[i] != 0: cell_txt += "   пойма %d" % int((m["zone"] as PackedByteArray)[i])
		_status.text = "%s%s    %s    объектов %d" % [map_name, " •" if dirty else "", cell_txt, (m["objects"] as Array).size()]
		if _ghost_why != "":
			_status.text += "    ✖ нельзя: " + _ghost_why

## Точка полотна под экранной точкой: луч по рельефу (шаг + деление пополам)
func _ground_point(screen: Vector2) -> Vector3:
	var from: Vector3 = _cam.project_ray_origin(screen)
	var dir: Vector3 = _cam.project_ray_normal(screen)
	if dir.y > -1e-4:
		return Vector3.INF
	var top: float = 14.0 * _relief
	var t: float = maxf((from.y - top) / -dir.y, 0.0)
	var t_end: float = (from.y + 8.0 * _relief) / -dir.y
	var step: float = 1.5
	var prev: float = t
	while t <= t_end:
		var p: Vector3 = from + dir * t
		if p.y <= height_at(p.x, p.z):
			var lo: float = prev
			var hi: float = t
			for _k in range(10):
				var mid: float = (lo + hi) * 0.5
				var q: Vector3 = from + dir * mid
				if q.y <= height_at(q.x, q.z):
					hi = mid
				else:
					lo = mid
			var r: Vector3 = from + dir * hi
			return Vector3(r.x, 0.0, r.z)
		prev = t
		t += step
	var t0: float = -from.y / dir.y
	return Vector3(from.x + dir.x * t0, 0.0, from.z + dir.z * t0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var gp: Vector3 = _ground_point(mb.position)
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_dist *= 0.88
				_place_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				_dist *= 1.14
				_place_camera()
			MOUSE_BUTTON_MIDDLE:
				_mmb = mb.pressed
			MOUSE_BUTTON_LEFT:
				_lmb = mb.pressed
				if mb.pressed and gp.is_finite():
					_cursor = gp
					_last_scatter = Vector3.INF
					_add_t = 0.12
					if String(brush.get("op", "")) == "obj" and place_state(_snap(gp)) == 2:
						return
					push_undo()
					paint_at(gp, true)
			MOUSE_BUTTON_RIGHT:
				_rmb = mb.pressed
				if mb.pressed and gp.is_finite():
					push_undo()
					erase_at(gp)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _mmb:
			var k: float = _dist * 0.0016
			_focus -= Vector3(mm.relative.x * k, 0.0, mm.relative.y * k * 1.25)
			_place_camera()
		var gp2: Vector3 = _ground_point(mm.position)
		_hover = gp2.is_finite() and absf(gp2.x) <= float(m["half_x"]) + 2.0 and absf(gp2.z) <= float(m["half_z"]) + 2.0
		if gp2.is_finite():
			_cursor = gp2
			if _lmb and String(brush["op"]) != "elev_add":
				paint_at(gp2, false)
			elif _rmb:
				erase_at(gp2)
		_ghost_dirty = true
	elif event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.ctrl_pressed and ke.keycode == KEY_Z:
			undo()
		elif ke.ctrl_pressed and ke.keycode == KEY_Y:
			redo()
		elif ke.ctrl_pressed and ke.keycode == KEY_S:
			_on_save()
		elif ke.keycode == KEY_G:
			_set_grid(not grid_on)
		elif ke.keycode == KEY_BRACKETLEFT:
			_set_size(brush_size - 1)
		elif ke.keycode == KEY_BRACKETRIGHT:
			_set_size(brush_size + 1)
		elif ke.keycode == KEY_F:
			_set_flood_view(not _flood_view)

# ═════════════════════════════════════════════════════════════════════════════
# ИНТЕРФЕЙС
# ═════════════════════════════════════════════════════════════════════════════
func _btn(text: String, cb: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.pressed.connect(cb)
	return b

func _panel_style(a: float = 0.94) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.11, 0.14, a)
	sb.border_color = Color(0.30, 0.32, 0.38, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8.0)
	return sb

func _sep(parent: Node) -> void:
	var s := VSeparator.new()
	s.custom_minimum_size = Vector2(10, 0)
	parent.add_child(s)

func _check(text: String, on: bool, cb: Callable, tip: String = "") -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	c.tooltip_text = tip
	c.toggled.connect(cb)
	return c

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	# Корень интерфейса: общий шрифт помельче, мышь сквозь пустое место — в полотно
	var root := Control.new()
	root.name = "EditorUI"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font_size = 15
	root.theme = th
	_ui.add_child(root)
	# ── верхняя полоса: файл | правка | вид | проверка и тест ────────────────
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.add_theme_stylebox_override("panel", _panel_style())
	root.add_child(top)
	# Левая панель — под верхней полосой, какой бы высоты та ни вышла (узкое окно — две строки)
	top.resized.connect(func():
		if _left_panel != null:
			_left_panel.offset_top = top.size.y + 6.0)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	top.add_child(flow)
	_size_opt = OptionButton.new()
	_size_opt.focus_mode = Control.FOCUS_NONE
	_size_opt.tooltip_text = "Размер новой и сгенерированной карты"
	for s in SIZES:
		_size_opt.add_item(String(s[0]))
	_size_opt.select(2)
	flow.add_child(_size_opt)
	flow.add_child(_btn("Новая", func(): new_map(_size_opt.selected), "Пустая карта выбранного размера"))
	var gen := _btn("✦ Сгенерировать", func():
		_gen_pop.reset_size()
		_gen_pop.popup(Rect2i(Vector2i(int(_gen_btn.global_position.x), int(_gen_btn.global_position.y + _gen_btn.size.y + 4.0)), Vector2i(320, 0))),
		"Быстрая играбельная заготовка: рельеф, река и броды, поймы со шлюзами, ресурсы, орда, лес")
	gen.name = "GenerateButton"
	gen.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	_gen_btn = gen
	flow.add_child(gen)
	_sep(flow)
	_open_opt = OptionButton.new()
	_open_opt.focus_mode = Control.FOCUS_NONE
	_open_opt.custom_minimum_size = Vector2(170, 0)
	_open_opt.tooltip_text = "Сохранённые карты"
	flow.add_child(_open_opt)
	flow.add_child(_btn("Открыть", _on_open))
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(170, 0)
	_name_edit.placeholder_text = "Имя карты"
	_name_edit.text = map_name
	flow.add_child(_name_edit)
	flow.add_child(_btn("💾 Сохранить", _on_save, "Ctrl+S — файл *.ttsmap в user://maps"))
	_sep(flow)
	flow.add_child(_btn("↶", undo, "Отмена (Ctrl+Z)"))
	flow.add_child(_btn("↷", redo, "Повтор (Ctrl+Y)"))
	_sep(flow)
	flow.add_child(_check("Сетка", grid_on, _set_grid, "G — сетка клеток 2 м"))
	flow.add_child(_check("Привязка", snap_on, func(v: bool):
		snap_on = v
		_ghost_dirty = true, "Объекты встают в центр клетки 2 м"))
	_relief_chk = _check("Рельеф ×2", false, func(v: bool): _set_relief(2.0 if v else 1.0), "Утрировать высоты, чтобы холмы и низины читались")
	flow.add_child(_relief_chk)
	_flood_chk = _check("Залить поймы", false, func(v: bool): _set_flood_view(v), "F — показать поймы залитыми (как при закрытом шлюзе)")
	flow.add_child(_flood_chk)
	_sep(flow)
	flow.add_child(_btn("✔ Проверить", func(): _show_report(validate()), "Старты, дороги орды, поймы и шлюзы"))
	if _Opt.editor_rules:
		flow.add_child(_btn("🧹 Починить", func(): fix_rules(), "Снять деревья и мелочь в воде и на скалах, убрать воду с вершин (Ctrl+Z — вернуть)"))
	var play := _btn("▶ Игра", func(): _run_test(false), "Партия на этой карте; выход в меню вернёт в редактор")
	play.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6))
	flow.add_child(play)
	flow.add_child(_btn("▶ Песочница", func(): _run_test(true), "Песочница на этой карте"))
	var help := _btn("?", func(): pass, "ЛКМ — кисть, ПКМ — стереть объекты\nWASD/стрелки — камера, колесо — высота, СКМ — тащить\nCtrl+Z/Y — отмена/повтор, Ctrl+S — сохранить\n[ ] — размер кисти, G — сетка, F — залить поймы")
	flow.add_child(help)
	flow.add_child(_btn("В меню", _to_menu))
	# ── левая панель: разделы значками и кисти плиткой ───────────────────────
	var left := PanelContainer.new()
	left.name = "Palette"
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.offset_left = 6.0
	left.offset_top = 56.0
	left.offset_bottom = -40.0
	left.offset_right = 306.0
	left.add_theme_stylebox_override("panel", _panel_style())
	root.add_child(left)
	_left_panel = left
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	left.add_child(vb)
	var cg := GridContainer.new()
	cg.columns = 6
	cg.add_theme_constant_override("h_separation", 3)
	cg.add_theme_constant_override("v_separation", 3)
	vb.add_child(cg)
	var grp := ButtonGroup.new()
	for ci in range(CATS.size()):
		var first: Dictionary = {}
		for b in BRUSHES:
			if int(b["cat"]) == ci:
				first = b
				break
		var cb := Button.new()
		cb.toggle_mode = true
		cb.button_group = grp
		cb.focus_mode = Control.FOCUS_NONE
		cb.icon = _Art.brush_icon(_cat_icon_brush(ci, first))
		cb.expand_icon = true
		cb.custom_minimum_size = Vector2(44, 44)
		cb.tooltip_text = String(CATS[ci])
		cb.button_pressed = ci == 0
		var cat_i: int = ci
		cb.pressed.connect(func(): _fill_brushes(cat_i))
		cg.add_child(cb)
		_cat_btns.append(cb)
	_cat_lbl = Label.new()
	_cat_lbl.add_theme_font_size_override("font_size", 17)
	_cat_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	vb.add_child(_cat_lbl)
	_brush_list = ItemList.new()
	_brush_list.name = "BrushGrid"
	_brush_list.focus_mode = Control.FOCUS_NONE
	_brush_list.icon_mode = ItemList.ICON_MODE_TOP
	_brush_list.fixed_icon_size = Vector2i(_Art.ICON, _Art.ICON)
	_brush_list.max_columns = 4
	_brush_list.same_column_width = true
	_brush_list.fixed_column_width = 64
	_brush_list.max_text_lines = 2
	_brush_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_brush_list.add_theme_font_size_override("font_size", 11)
	_brush_list.custom_minimum_size = Vector2(284, 220)
	_brush_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brush_list.item_selected.connect(func(i: int): set_brush(String(_brush_ids[i])))
	vb.add_child(_brush_list)
	var szr := HBoxContainer.new()
	var szl := Label.new()
	szl.text = "Кисть"
	szl.custom_minimum_size = Vector2(52, 0)
	szr.add_child(szl)
	var sl := HSlider.new()
	sl.name = "SizeSlider"
	sl.min_value = 1
	sl.max_value = 15
	sl.value = brush_size
	sl.focus_mode = Control.FOCUS_NONE
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(func(v: float): _set_size(int(v)))
	szr.add_child(sl)
	_size_lbl = Label.new()
	_size_lbl.custom_minimum_size = Vector2(52, 0)
	szr.add_child(_size_lbl)
	vb.add_child(szr)
	# Параметры кистей (видны только нужные)
	_param_rows["owner"] = _row_option(vb, "Чьё", OWNERS.map(func(o): return o[0]), func(i: int):
		p_owner = int(OWNERS[i][1])
		_ghost_dirty = true)
	_param_rows["count"] = _row_spin(vb, "Бойцов", 1, 120, 1, p_count, func(v: float):
		p_count = int(v)
		_ghost_dirty = true)
	_param_rows["vet"] = _row_spin(vb, "Ранг", 0, 7, 1, p_vet, func(v: float): p_vet = int(v))
	_param_rows["scale"] = _row_spin(vb, "Размер ×", 0.5, 2.0, 0.1, p_scale, func(v: float):
		p_scale = v
		_ghost_dirty = true)
	_param_rows["tkind"] = _row_option(vb, "Лес", ["Обычный (рубится)", "Лес-стена", "Декор (без ствола)"], func(i: int):
		p_tkind = i
		_ghost_dirty = true)
	# Кисть деревьев «кучками» (ТЗ 17.12.2026, editor_tree_jitter)
	var clump_chk: CheckBox = _check("Кучками", p_clump, func(v: bool): p_clump = v,
		"Деревья группами: теснее, внахлёст, с прогалинами (кисть шире 1 клетки)")
	clump_chk.name = "ClumpCheck"
	vb.add_child(clump_chk)
	_param_rows["clump"] = clump_chk
	_param_rows["height"] = _row_spin(vb, "Высота, м", -6.0, 12.0, 0.25, p_height, func(v: float): p_height = v)
	_param_rows["mine"] = _row_option(vb, "Рудник", ["Ничей", "Ничей + охрана орды", "Рудник орды"], func(i: int):
		p_mine_own = Constants.FACTION_GOBLIN if i == 2 else -1
		p_guard = i == 1
		_ghost_dirty = true)
	var zbox := VBoxContainer.new()
	vb.add_child(zbox)
	_row_option(zbox, "Пойма №", ["1", "2", "3", "4"], func(i: int):
		p_zone = i + 1
		_sync_zone_ui()
		_ghost_dirty = true)
	_zone_flood = CheckBox.new()
	_zone_flood.text = "Залита на старте"
	_zone_flood.focus_mode = Control.FOCUS_NONE
	_zone_flood.toggled.connect(func(v: bool):
		(_CMap.zones_of(m)[p_zone - 1] as Dictionary)["flooded"] = v
		dirty = true
		_sync_flood_uniform())
	zbox.add_child(_zone_flood)
	var zr := HBoxContainer.new()
	var zl := Label.new()
	zl.text = "Паводок, мин"
	zl.tooltip_text = "Пойма сама заливается и осушается каждые N минут (0 — только шлюзом)"
	zl.mouse_filter = Control.MOUSE_FILTER_PASS
	zl.custom_minimum_size = Vector2(90, 0)
	zr.add_child(zl)
	_zone_auto = SpinBox.new()
	_zone_auto.min_value = 0.0
	_zone_auto.max_value = 60.0
	_zone_auto.step = 0.5
	_zone_auto.value_changed.connect(func(v: float):
		(_CMap.zones_of(m)[p_zone - 1] as Dictionary)["auto_min"] = v
		dirty = true)
	zr.add_child(_zone_auto)
	zbox.add_child(zr)
	_param_rows["zone"] = zbox
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(284, 0)
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.add_theme_color_override("font_color", Color(0.78, 0.82, 0.88))
	vb.add_child(_hint)
	# ── строка состояния и всплывающее сообщение ─────────────────────────────
	var bot := PanelContainer.new()
	bot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bot.offset_top = -34.0
	bot.add_theme_stylebox_override("panel", _panel_style())
	root.add_child(bot)
	_status = Label.new()
	bot.add_child(_status)
	_toast_lbl = Label.new()
	_toast_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast_lbl.offset_top = 64.0
	_toast_lbl.add_theme_font_size_override("font_size", 18)
	_toast_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
	_toast_lbl.add_theme_constant_override("outline_size", 6)
	_toast_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.visible = false
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_lbl)
	_msg = AcceptDialog.new()
	_msg.title = "Проверка карты"
	_ui.add_child(_msg)
	_build_gen_popup()
	_fill_open_list()
	_fill_brushes(0)
	_set_size(brush_size)

## Значок раздела — по первой кисти, у «Деревьев» и «Рельефа» — показательнее
func _cat_icon_brush(ci: int, first: Dictionary) -> Dictionary:
	match ci:
		1: return BRUSHES[5]       # глубокая вода
		2: return BRUSHES[8]       # поднять землю
		4: return BRUSHES[18]      # дерево 1
	return first

## Короткая подпись плитки: имя кисти до скобки
func _short(nm: String) -> String:
	var k: int = nm.find(" (")
	var s: String = nm.substr(0, k) if k > 0 else nm
	return s.replace("Старт: ", "Старт ")

## Что делает кисть — одна строка под плиткой
const HINTS := {
	"ground": "Красит землю. Вид земли на проходимость не влияет.",
	"water": "Вода непроходима, брод — переправа. Ручей — кистью от 2 клеток.",
	"elev_add": "Держите ЛКМ — земля растёт/опускается. Перепад > 1 м на клетку — обрыв.",
	"elev_set": "Ставит заданную высоту. Склон — кистью «Сгладить».",
	"elev_smooth": "Сглаживает перепады: обрыв превращается в пологий склон.",
	"block": "Скала непроходима для всех. Удобна для ущелий и узостей.",
	"zone": "Пойма заливается шлюзом или паводком по часам. Номер — ниже.",
	"erase": "Стирает объекты в круге кисти (ПКМ — то же самое для любой кисти).",
}

func _sync_hint() -> void:
	if _hint == null:
		return
	var op: String = String(brush.get("op", ""))
	var t: String = String(brush.get("t", ""))
	var txt: String = String(HINTS.get(op, ""))
	if op == "obj":
		match t:
			"tree", "bush", "deco": txt = "Кисть шире 1 — россыпь по площади, 1 — по одному."
			"ore": txt = "Россыпь для добычи рабочими."
			"prop": txt = "Предмет крепости. Стены и башни непроходимы, проломы и колья — проходимы."
			"citadel": txt = "Точка захвата: отряд держит её 10 с — над ней штандарт стороны. Нужна ровная площадка 12 м. Охрана — в строке «Рудник»."
			"mine": txt = "Рудник: ничей, под охраной орды или самой орды."
			"start": txt = "Где встанет база слота. Один на слот — новый заменит прежний."
			"bld": txt = "Готовая постройка стороны «Чьё»."
			"squad": txt = "Отряд на старте партии. Цифра над ним — численность."
			"camp": txt = "Деревня орды. Первый лагерь — главный."
			"entry": txt = "Откуда приходят волны орды."
			"lair": txt = "Логово троллей."
			"sluice": txt = "Кнопка шлюза для поймы с тем же номером. Ставить на сушу."
		txt += "  Зелёный призрак — можно, жёлтый — в воде/скале, красный — за краем."
	_hint.text = String(brush.get("name", "")) + "\n" + txt

func _row_option(parent: Node, text: String, items: Array, cb: Callable) -> Control:
	var r := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(90, 0)
	r.add_child(l)
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for it in items:
		ob.add_item(String(it))
	ob.item_selected.connect(cb)
	r.add_child(ob)
	parent.add_child(r)
	return r

func _row_spin(parent: Node, text: String, lo: float, hi: float, step: float, val: float, cb: Callable) -> Control:
	var r := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(90, 0)
	r.add_child(l)
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.value = val
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.value_changed.connect(cb)
	r.add_child(sb)
	parent.add_child(r)
	return r

func _fill_brushes(cat: int, pick: String = "") -> void:
	_brush_list.clear()
	_brush_ids.clear()
	for b in BRUSHES:
		if int(b["cat"]) == cat:
			var idx: int = _brush_list.add_item(_short(String(b["name"])), _Art.brush_icon(b))
			_brush_list.set_item_tooltip(idx, String(b["name"]))
			_brush_ids.append(String(b["id"]))
	if _cat_lbl != null:
		_cat_lbl.text = String(CATS[cat])
	if cat < _cat_btns.size() and not (_cat_btns[cat] as Button).button_pressed:
		(_cat_btns[cat] as Button).button_pressed = true
	if pick != "":
		_brush_list.select(maxi(_brush_ids.find(pick), 0))
	elif not _brush_ids.is_empty():
		_brush_list.select(0)
		set_brush(String(_brush_ids[0]))

func _sync_params() -> void:
	var need: Array = brush.get("p", [])
	for k in _param_rows:
		(_param_rows[k] as Control).visible = need.has(k)
	_sync_hint()
	_ghost_dirty = true

func _sync_zone_ui() -> void:
	if _zone_flood == null or m.is_empty():
		return
	var z: Dictionary = _CMap.zones_of(m)[p_zone - 1]
	_zone_flood.set_pressed_no_signal(bool(z.get("flooded", false)))
	_zone_auto.set_value_no_signal(float(z.get("auto_min", 0.0)))
	_sync_flood_uniform()

func _sync_flood_uniform() -> void:
	if m.is_empty():
		return
	var zs: Array = _CMap.zones_of(m)
	var v := Vector4.ZERO
	for i in range(mini(zs.size(), 4)):
		v[i] = 1.0 if bool((zs[i] as Dictionary).get("flooded", false)) else 0.0
	_mat.set_shader_parameter("zone_flooded", v)

func _set_flood_view(v: bool) -> void:
	_flood_view = v
	_mat.set_shader_parameter("flood_all", 1.0 if v else 0.0)
	if _flood_chk != null:
		_flood_chk.set_pressed_no_signal(v)

func _set_relief(k: float) -> void:
	_relief = k
	_mat.set_shader_parameter("relief", k)
	if _relief_chk != null:
		_relief_chk.set_pressed_no_signal(k > 1.5)
	_obj_dirty = true

func _set_size(v: int) -> void:
	brush_size = clampi(v, 1, 15)
	if _size_lbl != null:
		_size_lbl.text = "%d м" % ((brush_size * 2 - 1) * 2)
	var sl: HSlider = _ui.find_child("SizeSlider", true, false) as HSlider if _ui != null else null
	if sl != null and int(sl.value) != brush_size:
		sl.set_value_no_signal(brush_size)
	_ghost_dirty = true

func _set_grid(v: bool) -> void:
	grid_on = v
	_mat.set_shader_parameter("grid_on", 1.0 if v else 0.0)

func _fill_open_list() -> void:
	if _open_opt == null:
		return
	_open_opt.clear()
	for nm in _CMap.list_maps():
		_open_opt.add_item(String(nm))
	if _open_opt.item_count == 0:
		_open_opt.add_item("(карт нет)")
		_open_opt.set_item_disabled(0, true)

func _on_open() -> void:
	if _open_opt.item_count == 0 or _open_opt.is_item_disabled(_open_opt.selected):
		return
	if not open_map(_open_opt.get_item_text(_open_opt.selected)):
		_say("Файл карты не читается.")

## Кнопка «Починить»: снять природу в воде и на скалах, убрать воду с вершин
func fix_rules() -> int:
	push_undo()
	var n: int = _CMap.rule_fix(m)
	if n > 0:
		dirty = true
		_refresh_all()
	_toast("Починено: %d" % n if n > 0 else "Нарушений нет")
	return n

func _on_save() -> void:
	var nm: String = _name_edit.text.strip_edges()
	if nm == "":
		_say("Введите имя карты.")
		return
	if save_as(nm):
		_name_edit.text = map_name
		_toast("Сохранено: %s" % ProjectSettings.globalize_path(_CMap.path_of(map_name)))
	else:
		_say("Не удалось сохранить карту.")

func _toast(text: String) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = text
	_toast_lbl.visible = true
	_toast_t = 3.5

func _say(text: String) -> void:
	_msg.dialog_text = text
	_msg.popup_centered()

func _show_report(rep: Dictionary) -> void:
	var lines: Array = []
	for e in rep["errors"]:
		lines.append("✖ " + String(e))
	for w in rep["warnings"]:
		lines.append("⚠ " + String(w))
	for i in rep["info"]:
		lines.append("• " + String(i))
	if (rep["errors"] as Array).is_empty() and (rep["warnings"] as Array).is_empty():
		lines.push_front("✔ Карта годна к игре.")
	_say("\n".join(lines))
