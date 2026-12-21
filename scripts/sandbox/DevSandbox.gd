extends Node
## ═══════════════════════════════════════════════════════════════════════════
## DEV SANDBOX — СТЕНД РАЗРАБОТЧИКА ВНУТРИ ИГРЫ (ТЗ 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Включается чекбоксом «Режим тестирования / Dev Sandbox» в настройках (или
## `-- sandbox=1`). Main.start_game не ставит ни ресурсов, ни баз, ни рабочих,
## ни орды, ни логова и создаёт этот узел. Здесь:
##   • ИИ всех сторон, автосохранение, перемирие и туман сняты; арена — самая
##     ровная сухая площадка карты, лес вокруг неё вырублен;
##   • панели спавна: слева — игрок, справа — противник (Орда или Красные).
##     Клик по иконке берёт КИСТЬ: ПКМ по карте — отряд на месте клика (можно
##     ещё), ЛКМ или Esc — кисть снята. Без кисти ЛКМ по бойцу ВЫБИРАЕТ его
##     отряд (свой — ещё и обычным выделением: приказы ПКМ, [A]/[C]/[S]);
##   • верхняя панель: СТАРТ БОЯ / УДАР, СБРОС (все спавненные — на исходные
##     точки), ОЧИСТИТЬ, СОХРАНИТЬ КОНФИГ, сценарий «конница против пехоты»;
##   • ЭКВАЛАЙЗЕР (ТЗ 02.11.2026, письмо 12) — компактная панель ВНИЗУ экрана
##     по роду войск (Копейщики / Свинобосс / Свиноконница; выбор отряда
##     переключает род сам), три вкладки:
##       Состояние — режим выбранного отряда: Вольно / Держать позицию /
##                   Атака по пути (действует сразу и на СТАРТ);
##       Атака     — числа рода: запас, удар, откат, дальность, броня,
##                   скорость, напор, пробитие, особые атаки (рывок и замес
##                   пехоты, натиск конницы, таран/взмахи/давка босса);
##       Кузница   — узлы кузницы рода флажками: изучить/снять для стороны
##                   выбранного отряда.
##     Ползунок пишет прямо в бойцов рода (живых и новых) и в статики механик —
##     проверять можно тут же, без перезагрузки.
## Значения эквалайзера сохраняются в user://sandbox_tuning.json (читаются при
## следующем входе в песочницу) и копией строк конфигов в
## user://sandbox_tuning_snippet.txt. Выход из песочницы возвращает статикам
## значения конфигов — обычная партия песочных чисел не видит.

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _Forge := preload("res://scripts/forge_config.gd")
const _GForge := preload("res://scripts/economy/goblin_forge/goblin_forge_config.gd")
const _GFX := preload("res://scripts/fx/GroundFX.gd")
const _GS := preload("res://scripts/game_settings.gd")

const SAVE_PATH := "user://sandbox_tuning.json"
const SNIPPET_PATH := "user://sandbox_tuning_snippet.txt"
const ARENA_CLEAR_R := 95.0
const SIDE_PLAYER := 0
const SIDE_ENEMY := 1

## Набор иконок спавна: [род, подпись]. ОДИН список на обе стороны (ТЗ
## 11.11.2026): слева и справа — те же рода в том же порядке, люди и орда
const KINDS := [
	["spearman", "Копейщики"],
	["warrior", "Мечники"],
	["archer", "Лучники"],
	["swordsman", "Двуручники"],
	["horseman", "Всадники"],
	["catapult", "Катапульты"],
	["monk", "Монахи"],
	["goblin_spearman", "Гоблины"],
	["goblin_rider", "Свиноконница"],
	["big_goblin", "Большие гоблины"],
	["gnoll", "Гноллы"],
	["troll", "Тролль"],
	["pig_boss", "Свинобосс"],
]
## Противник справа: чья сторона — [подпись, фракция]. «Красные» — все рода
## под красным знаменем, включая гоблинов (красные гоблины бьют и игрока, и орду)
const RIGHT_FACTIONS := [["Красные (люди и гоблины)", Constants.FACTION_ENEMY],
	["Орда (зелёные)", Constants.FACTION_GOBLIN]]

## Роды с эквалайзером (первый этап): [род, подпись вкладки]
const EQ_KINDS := [["spearman", "Копейщики"], ["warrior", "Мечники"], ["swordsman", "Двуручники"], ["archer", "Лучники"], ["pig_boss", "Свинобосс"], ["horseman", "Всадники"], ["goblin_rider", "Свиноконница"], ["dust", "Пыль"]]
## Рода с панелью кавалерии: род -> префикс id ползунков
const CAV_KINDS := {"horseman": "hcav", "goblin_rider": "cav"}
const EQ_TABS := [["state", "Состояние"], ["atk", "Атака"], ["forge", "Кузница"]]

## Поля бойца свиноконницы, которые крутит эквалайзер (пишутся каждому
## всаднику песочницы — живому и новому)
const CAV_FIELDS := ["charge_range", "charge_min_runup", "charge_trample_dist",
	"charge_survive_frac", "charge_push_mult", "charge_run_dist", "charge_splash",
	"charge_hit_cd", "charge_knockback", "charge_row2_knock", "charge_hit_limit",
	"charge_penetration_power", "push_velocity_decay", "infantry_scatter_force",
	"charge_wedge_depth"]
const CAV_INT_FIELDS := ["charge_hit_limit", "charge_row_kill"]

## Общие числа рода: поле бойца -> ключ STATS
const STAT_FIELDS := {
	"max_health": "health", "attack_damage": "attack_1", "attack_cooldown": "attack_cooldown",
	"attack_range": "attack_range", "armor": "armor", "move_speed": "movement_speed",
	"push_force": "push_force",
}

## Режимы отряда (вкладка «Состояние»)
const MODE_EASE := "ease"
const MODE_HOLD := "hold"
const MODE_AMOVE := "amove"

## Статические переменные, которые крутит эквалайзер: [скрипт, имя]
var _statics: Array = []

var main: Node = null
var center: Vector3 = Vector3.ZERO

var _layer: CanvasLayer = null
var _ui_panels: Array = []
var _status: Label = null
var _eq_panel: PanelContainer = null
var _eq_body: Dictionary = {}        # "род|вкладка" -> Control
var _eq_kind_btns: Dictionary = {}   # род -> Button
var _eq_tab_btns: Dictionary = {}    # вкладка -> Button
var _eq_kind: String = "spearman"
var _eq_tab: String = "atk"
var _eq_sel_label: Label = null
var _mode_btns: Dictionary = {}      # режим -> Button
var _forge_boxes: Dictionary = {}    # id узла -> CheckBox
var _forge_side: int = SIDE_PLAYER
var _sliders: Dictionary = {}        # id параметра -> [HSlider, Label]
var _count_spin: Array = [null, null]
var _kind_btns: Array = []           # [Button, side, kind]

var _arm_kind: String = ""
var _arm_side: int = -1
var _eat_rmb_release: bool = false
# ТЗ 18.11.2026: при входе — «Атакует игрок», стоящие — «Вольно»
var _attacker: int = SIDE_PLAYER     # 0 — игрок, 1 — противник, 2 — обе
var _defender_stance: String = "attack"
var _right_faction: int = Constants.FACTION_ENEMY

## Выбранный отряд (ЛКМ по бойцу), 0 — нет
var sel_sid: int = 0

## Спавненные отряды: {"kind", "side", "pos", "front", "n", "sid", "mode"}
var _records: Array = []
## Перекрываемые значения полей конницы: род -> {имя поля -> число}
var _cav: Dictionary = {}
## Общие числа рода: род -> {поле -> число}
var _ovr: Dictionary = {}
## Значения конфигов на входе (для «По умолчанию» и выхода): id -> число
var _defaults: Dictionary = {}
## Параметры эквалайзера: {id, group (род), label, min, max, step, get, set, fmt}
var _params: Array = []
var _param_by_id: Dictionary = {}

var _wipe_corpses_at: int = -1
var starts: int = 0
var resets: int = 0
var spawns: int = 0
var picks: int = 0

# ═════════════════════════════════════════════════════════════════════════════
# ВХОД
# ═════════════════════════════════════════════════════════════════════════════
func setup(m: Node) -> void:
	main = m
	process_mode = Node.PROCESS_MODE_ALWAYS
	_quiet_world()
	center = _pick_arena()
	main._clear_trees(center, ARENA_CLEAR_R)
	if main._camera != null:
		main._camera.jump_to(center)
	_build_params()
	for p in _params:
		_defaults[p["id"]] = float((p["get"] as Callable).call())
	_load_tuning()
	_build_ui()
	# ТЗ 18.11.2026 (четвёртое письмо): «Фаланга» изучена у обеих сторон сразу —
	# копейщики в «Защите» стоят с опущенными копьями (проверка лобового удара
	# конницы); снять — вкладка «Кузница» эквалайзера
	for fac0 in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		for fid in DEFAULT_FORGE:
			set_research(int(fac0), String(fid), true)
	var sm0 = main.selection_manager
	if sm0 != null and is_instance_valid(sm0):
		sm0.free_control = true
	_set_status("Песочница: кисть — иконка слева (игрок) или справа (противник), ПКМ по карте — поставить, ЛКМ — снять кисть / выбрать отряд")

## ИИ, перемирие, туман, автосохранение — прочь: на карте только то, что поставили
func _quiet_world() -> void:
	for n in [main.enemy_ai, main.goblin_ai, main.gnoll_ai, main.cav_commander,
			main.lair_director, main.pig_boss_cmd, main.assault_event, main.autosave]:
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
	GameManager.truce_override = 0
	if GameManager.fog != null and is_instance_valid(GameManager.fog):
		GameManager.fog.enabled = false
		if GameManager.fog.has_method("set_plane_visible"):
			GameManager.fog.set_plane_visible(false)
	# Ресурсов хватает на всё (кузница, найм вручную — если захочется)
	for f in range(Constants.FACTION_COUNT):
		for r in [Constants.RESOURCE_FOOD, Constants.RESOURCE_WOOD, Constants.RESOURCE_STONE, Constants.RESOURCE_GOLD]:
			ResourceManager.set_amount(f, int(r), 999999.0)

## Самая ровная сухая проходимая площадка карты (центр арены)
func _pick_arena() -> Vector3:
	var best := Vector3.ZERO
	var best_s := 1e9
	var hx: float = main.MAP_CLAMP_X - 60.0
	var hz: float = main.MAP_CLAMP_Z - 50.0
	var x := -hx
	while x <= hx:
		var z := -hz
		while z <= hz:
			var s := _spot_score(x, z)
			# При равной ровности — ближе к середине
			s += (absf(x) + absf(z)) * 0.002
			if s < best_s:
				best_s = s
				best = Vector3(x, 0.0, z)
			z += 15.0
		x += 15.0
	return Vector3(best.x, GameManager.get_terrain_height(best.x, best.z), best.z)

func _spot_score(x: float, z: float) -> float:
	var h0: float = GameManager.get_terrain_height(x, z)
	var worst := 0.0
	for ix in range(-4, 5):
		for iz in range(-3, 4):
			var qx: float = x + float(ix) * 12.0
			var qz: float = z + float(iz) * 12.0
			if GameManager.is_water(qx, qz) or GameManager.is_cliff(qx, qz):
				return 1e9
			worst = maxf(worst, absf(GameManager.get_terrain_height(qx, qz) - h0))
	return worst

func _exit_tree() -> void:
	# Несохранённые правки ползунков — в файл ДО возврата статиков к конфигу
	if _dirty and autosave:
		save_tuning(true)
	# Обычная партия песочных чисел не видит
	for p in _params:
		if _defaults.has(p["id"]):
			(p["set"] as Callable).call(float(_defaults[p["id"]]))
	GameManager.sandbox_pen.clear()
	GameManager.truce_override = -1
	# …а постоянные (кнопка «КОНФИГ») — видит: ставим их поверх конфига заново
	_GameTuningSB.load_and_apply()

# ═════════════════════════════════════════════════════════════════════════════
# ПАРАМЕТРЫ ЭКВАЛАЙЗЕРА
# ═════════════════════════════════════════════════════════════════════════════
func _cav_base(kind: String, field: String) -> float:
	return float((_UCfg.STATS[kind] as Dictionary).get(field, 0.0))

func _cav_get(kind: String, field: String) -> float:
	var o: Variant = _cav.get(kind)
	if o != null and (o as Dictionary).has(field):
		return float((o as Dictionary)[field])
	return _cav_base(kind, field)

func _cav_set(kind: String, field: String, v: float) -> void:
	if not _cav.has(kind):
		_cav[kind] = {}
	(_cav[kind] as Dictionary)[field] = v
	_apply_cav_all()

## Число рода из конфига (как его ставит Unit._apply_config_stats)
func _stat_base(kind: String, field: String) -> float:
	var s: Dictionary = _UCfg.get_stats(kind)
	var v: float = float(s.get(String(STAT_FIELDS[field]), 0.0))
	if field == "max_health" and _Opt.ttk_press and kind in _UCfg.TTK_UNITS:
		v *= _UCfg.TTK_HEALTH_MULT
	# Постоянные настройки («КОНФИГ», GameTuning) боец получает при рождении
	# поверх конфига — ползунок обязан показывать то же число, что у бойца
	if _Opt.sandbox_cfg_chain:
		var gt: Variant = _GameTuningSB._units.get(kind)
		if gt != null and (gt as Dictionary).has(field):
			v = float((gt as Dictionary)[field])
	return v

func _stat_get(kind: String, field: String) -> float:
	var o: Variant = _ovr.get(kind)
	if o != null and (o as Dictionary).has(field):
		return float((o as Dictionary)[field])
	return _stat_base(kind, field)

func _stat_set(kind: String, field: String, v: float) -> void:
	if not _ovr.has(kind):
		_ovr[kind] = {}
	(_ovr[kind] as Dictionary)[field] = v
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and (u as Unit).stat_id == kind and not (u as Unit).is_dead():
			_apply_stat(u as Unit, field, v)

## Одно поле одному бойцу. Запас жизни — с кузницей и с прежней долей раны
func _apply_stat(u: Unit, field: String, v: float) -> void:
	if field == "max_health":
		var frac: float = u.current_health / maxf(u.max_health, 1.0)
		var mx: float = v + GameManager.get_upgrade(u.faction, "health") \
			+ GameManager.unit_bonus(u.faction, u.stat_id, "bonus_health")
		u.max_health = maxf(mx, 1.0)
		u.current_health = maxf(u.max_health * frac, 1.0)
	else:
		u.set(field, v)
	u._soa_push_stats()

func _apply_ovr(u: Unit) -> void:
	var o: Variant = _ovr.get(u.stat_id)
	if o == null:
		return
	for f in (o as Dictionary):
		_apply_stat(u, String(f), float((o as Dictionary)[f]))

func _pen_get(kind: String) -> float:
	return float(GameManager.sandbox_pen.get(kind, 0.0))

func _pen_set(kind: String, v: float) -> void:
	if v <= 0.0:
		GameManager.sandbox_pen.erase(kind)
	else:
		GameManager.sandbox_pen[kind] = v

func _add(id: String, group: String, label: String, mn: float, mx: float, step: float,
		getter: Callable, setter: Callable, fmt: String = "%.2f") -> void:
	var p := {"id": id, "group": group, "label": label, "min": mn, "max": mx,
		"step": step, "get": getter, "set": setter, "fmt": fmt}
	_params.append(p)
	_param_by_id[id] = p

## Общие числа рода: запас, удар, откат, дальность, броня, скорость, напор, пробитие
func _add_common(kind: String, pre: String, hp_max: float, dmg_max: float, rng_max: float) -> void:
	_add(pre + "_hp", kind, "Запас жизни, HP", 10.0, hp_max, 5.0,
		func(): return _stat_get(kind, "max_health"),
		func(v): _stat_set(kind, "max_health", v), "%.0f")
	_add(pre + "_atk", kind, "Урон удара", 1.0, dmg_max, 1.0,
		func(): return _stat_get(kind, "attack_damage"),
		func(v): _stat_set(kind, "attack_damage", v), "%.0f")
	_add(pre + "_cd", kind, "Откат удара, с", 0.2, 5.0, 0.05,
		func(): return _stat_get(kind, "attack_cooldown"),
		func(v): _stat_set(kind, "attack_cooldown", v))
	_add(pre + "_rng", kind, "Дальность удара, м", 0.5, rng_max, 0.1,
		func(): return _stat_get(kind, "attack_range"),
		func(v): _stat_set(kind, "attack_range", v), "%.1f")
	_add(pre + "_armor", kind, "Броня", 0.0, 30.0, 0.5,
		func(): return _stat_get(kind, "armor"),
		func(v): _stat_set(kind, "armor", v), "%.1f")
	_add(pre + "_pen", kind, "Пробитие брони, %", 0.0, 90.0, 1.0,
		func(): return _pen_get(kind) * 100.0,
		func(v): _pen_set(kind, v * 0.01), "%.0f")
	_add(pre + "_move", kind, "Скорость хода, м/с", 0.5, 8.0, 0.05,
		func(): return _stat_get(kind, "move_speed"),
		func(v): _stat_set(kind, "move_speed", v))
	_add(pre + "_push", kind, "Напор в свалке", 0.0, 40.0, 0.5,
		func(): return _stat_get(kind, "push_force"),
		func(v): _stat_set(kind, "push_force", v), "%.1f")

func _build_params() -> void:
	# ── КОПЕЙЩИКИ ──────────────────────────────────────────────────────────────
	_add_common("spearman", "sp", 600.0, 60.0, 5.0)
	# ── МЕЧНИКИ, ДВУРУЧНИКИ, ЛУЧНИКИ (ТЗ 27.11.2026, п. 1): броню и запас
	# рыцарей раньше было не покрутить вовсе — только правкой конфига
	if _Opt.sandbox_cfg_chain:
		_add_common("warrior", "wr", 1500.0, 120.0, 5.0)
		_add_common("swordsman", "sw", 1500.0, 160.0, 5.0)
		_add_common("archer", "ar", 600.0, 60.0, 40.0)
	_static("rush_dist", "spearman", "Вольно: срыв на рывок за, м", 2.0, 25.0, 0.5, Unit, "EASE_RUSH_DIST", "%.1f")
	_static("rush_mult", "spearman", "Вольно: скорость рывка, ×", 1.0, 3.0, 0.05, Unit, "EASE_RUSH_MULT")
	_static("rush_wedge", "spearman", "Вольно: вклинивание удара рывка, м", 0.0, 4.0, 0.1, Unit, "EASE_RUSH_WEDGE", "%.1f")
	_static("mix_dist", "spearman", "Замес: вжимаются до, м", 0.4, 2.5, 0.05, Unit, "MIX_DIST")
	_static("mix_rank", "spearman", "Замес: рядов врывается", 0.0, 3.0, 1.0, Unit, "MIX_MAX_RANK", "%.0f")
	_static("mix_speed", "spearman", "Замес: скорость вжимания, ×", 0.1, 1.5, 0.05, Unit, "MIX_SPEED")
	# ── КОПЬЯ ПРОТИВ КОННИЦЫ В ЛОБ (ТЗ 16.11.2026, письмо 11) — числа perf_config ──
	_add("sp_ck", "spearman", "Копья в лоб: гибнет всадников, % (с «Приёмом копья» ×3)", 0.0, 60.0, 1.0,
		func(): return _Opt.spear_counter_kill * 100.0,
		func(v): _Opt.spear_counter_kill = v * 0.01, "%.0f")
	_add("sp_cw", "spearman", "Копья в лоб: рана уцелевшему всаднику, % запаса", 0.0, 90.0, 1.0,
		func(): return _Opt.spear_counter_wound * 100.0,
		func(v): _Opt.spear_counter_wound = v * 0.01, "%.0f")
	_add("sp_fk", "spearman", "Копья в лоб: убит копейщик, % касаний", 0.0, 100.0, 1.0,
		func(): return _Opt.spear_front_kill * 100.0,
		func(v): _Opt.spear_front_kill = v * 0.01, "%.0f")
	_add("sp_fw", "spearman", "Копья в лоб: ранен и сбит копейщик, % касаний", 0.0, 100.0, 1.0,
		func(): return _Opt.spear_front_wound * 100.0,
		func(v): _Opt.spear_front_wound = v * 0.01, "%.0f")
	_add("sp_fwf", "spearman", "Копья в лоб: рана копейщика, % запаса", 0.0, 95.0, 1.0,
		func(): return _Opt.spear_front_wound_frac * 100.0,
		func(v): _Opt.spear_front_wound_frac = v * 0.01, "%.0f")
	_static("sp_wedge", "spearman", "Копья в лоб: вклинивание и прогиб фронта, м", 0.0, 3.0, 0.1, _Opt, "spear_wedge_m", "%.1f")
	_static("sp_brace", "spearman", "Копья упёрты после остановки, с", 0.0, 5.0, 0.1, _Opt, "spear_brace_sec", "%.1f")
	_static("tr_fall_r", "horseman", "Затаптывание: сбивает с ног у траектории, м от оси", 0.5, 2.5, 0.1, _Opt, "trample_fall_r", "%.1f")
	_add("tr_side_kill", "horseman", "Затаптывание: гибнет под копытами, % сбитых", 0.0, 50.0, 1.0,
		func(): return _Opt.trample_side_kill * 100.0,
		func(v): _Opt.trample_side_kill = v * 0.01, "%.0f")
	# ── Ударная волна всадника (ТЗ 17.11.2026, ночь, cav_shock)
	_add("sh_kl", "horseman", "Удар: гибнет пехота, % задетых (разброс ±10)", 0.0, 100.0, 1.0,
		func(): return _Opt.shock_kill_light * 100.0,
		func(v): _Opt.shock_kill_light = v * 0.01, "%.0f")
	_add("sh_ka", "horseman", "Удар: гибнут рыцари, % задетых (разброс ±5)", 0.0, 100.0, 1.0,
		func(): return _Opt.shock_kill_armored * 100.0,
		func(v): _Opt.shock_kill_armored = v * 0.01, "%.0f")
	_add("sh_2nd", "horseman", "Удар: второй отряд за первым, % от гибели первого", 0.0, 100.0, 5.0,
		func(): return _Opt.shock_second_k * 100.0,
		func(v): _Opt.shock_second_k = v * 0.01, "%.0f")
	_static("sh_r", "horseman", "Удар: радиус площадки вокруг тела под конём, м", 0.6, 2.5, 0.05, _Opt, "shock_splash_r", "%.2f")
	_add("sh_hurt", "horseman", "Удар: рана уцелевшему, % запаса", 0.0, 90.0, 1.0,
		func(): return _Opt.shock_hurt_frac * 100.0,
		func(v): _Opt.shock_hurt_frac = v * 0.01, "%.0f")
	_static("sh_stun", "horseman", "Удар: шок сбитого после подъёма, с", 0.0, 10.0, 0.1, _Opt, "shock_stun_sec", "%.1f")
	_static("sh_slow", "horseman", "Сквозь чужие ряды: скорость, доля хода", 0.1, 1.0, 0.05, _Opt, "shock_slow_k", "%.2f")
	# ТЗ 18.11.2026 (письмо 9): торможение тарана
	_static("sh_inert", "horseman", "Таран: участок инерции от первого касания, м", 3.0, 20.0, 0.5, _Opt, "shock_inertia_m", "%.1f")
	_static("sh_brk1", "horseman", "Таран: потеря скорости на первом отряде, доля", 0.0, 0.9, 0.05, _Opt, "shock_brake_first", "%.2f")
	_static("sh_rech", "horseman", "Таран: новый разгон сам не раньше, с", 0.0, 30.0, 1.0, _Opt, "shock_recharge_sec", "%.0f")
	# ── ТЗ 17.11.2026 (письмо 13): числа общие для всей конницы, ползунки — на
	# обеих страницах (всадники и свиноконница)
	for cp in [["horseman", "h"], ["goblin_rider", "g"]]:
		var ck2: String = cp[0]
		var px: String = cp[1]
		_static(px + "_lance", ck2, "Копья вперёд до удара, с (0 — нет)", 0.0, 2.0, 0.1, _Opt, "charge_lance_sec", "%.1f")
		_static(px + "_fist", ck2, "«Кулак»: сжатие полос к центру, × (1 — без сжатия)", 0.4, 1.0, 0.05, _Opt, "charge_fist_k", "%.2f")
		_static(px + "_stun", ck2, "Ошеломление сбитого после подъёма, с", 0.0, 3.0, 0.1, _Opt, "stand_stun_sec", "%.1f")
		_static(px + "_plow_spd", ck2, "Выход из свалки: скорость, доля хода", 0.2, 1.0, 0.05, _Opt, "plow_speed_k", "%.2f")
		_add(px + "_plow_thr", ck2, "Выход из свалки: брошено и сбито, % тел", 0.0, 100.0, 1.0,
			func(): return _Opt.plow_throw * 100.0,
			func(v): _Opt.plow_throw = v * 0.01, "%.0f")
		_add(px + "_plow_trm", ck2, "Выход из свалки: растоптано, % тел", 0.0, 100.0, 1.0,
			func(): return _Opt.plow_trample * 100.0,
			func(v): _Opt.plow_trample = v * 0.01, "%.0f")
		_add(px + "_plow_dmg", ck2, "Выход из свалки: урон растоптанному, % запаса", 0.0, 100.0, 1.0,
			func(): return _Opt.plow_dmg * 100.0,
			func(v): _Opt.plow_dmg = v * 0.01, "%.0f")
	_static("sp_yield", "spearman", "Уступает дорогу своим мечникам: шаг вбок, м", 0.0, 0.6, 0.02, _Opt, "van_yield_m", "%.2f")
	# ── СВИНОБОСС ──────────────────────────────────────────────────────────────
	_add_common("pig_boss", "bs", 20000.0, 400.0, 8.0)
	_static("boss_sw_half", "pig_boss", "Удар: полуширина сектора, м", 0.5, 4.0, 0.1, _GobCfg, "BOSS_WEAPON_HALF_W", "%.1f")
	_static("boss_sw_max", "pig_boss", "Удар: целей за взмах", 1.0, 16.0, 1.0, _GobCfg, "BOSS_WEAPON_MAX", "%.0f")
	_static("boss_sw_kb", "pig_boss", "Удар: отброс накрытых, м", 0.0, 6.0, 0.1, _GobCfg, "BOSS_WEAPON_KNOCK", "%.1f")
	_static("boss_adv", "pig_boss", "Удар: шаг вперёд (давит), м", 0.0, 2.0, 0.05, _GobCfg, "BOSS_ATTACK_ADVANCE")
	_static("boss_mult", "pig_boss", "Множитель урона всех атак, ×", 0.5, 4.0, 0.1, _GobCfg, "BOSS_DMG_MULT", "%.1f")
	_static("boss_cd", "pig_boss", "Таран: откат, с", 5.0, 180.0, 1.0, _GobCfg, "BOSS_HR_RAM_CD_SEC", "%.0f")
	_static("boss_dist", "pig_boss", "Таран: дистанция разгона, м", 10.0, 80.0, 1.0, _GobCfg, "BOSS_RAM_MAX_DIST", "%.0f")
	_static("boss_speed", "pig_boss", "Таран: скорость, ×", 1.0, 4.0, 0.05, _GobCfg, "BOSS_RAM_SPEED_MULT")
	_static("boss_width", "pig_boss", "Таран: полоса, клеток (1 кл = %.0f м)" % _GobCfg.BOSS_LANE_CELL, 1.0, 3.0, 1.0, _GobCfg, "BOSS_LANE_CELLS", "%.0f")
	_add("boss_cdeath", "pig_boss", "Таран: гибель в центре полосы, %", 0.0, 100.0, 1.0,
		func(): return _GobCfg.BOSS_LANE_CENTER_DEATH * 100.0,
		func(v): _GobCfg.BOSS_LANE_CENTER_DEATH = v * 0.01, "%.0f")
	_add("boss_cfrac", "pig_boss", "Таран: рана вставших в центре, %", 0.0, 95.0, 1.0,
		func(): return _GobCfg.BOSS_LANE_CENTER_FRAC * 100.0,
		func(v): _GobCfg.BOSS_LANE_CENTER_FRAC = v * 0.01, "%.0f")
	_add("boss_death", "pig_boss", "Таран: гибель по бокам полосы, %", 0.0, 100.0, 1.0,
		func(): return _GobCfg.BOSS_LANE_SIDE_DEATH * 100.0,
		func(v): _GobCfg.BOSS_LANE_SIDE_DEATH = v * 0.01, "%.0f")
	_add("boss_dmg", "pig_boss", "Таран: рана по бокам, %", 0.0, 100.0, 1.0,
		func(): return _GobCfg.BOSS_LANE_SIDE_FRAC * 100.0,
		func(v): _GobCfg.BOSS_LANE_SIDE_FRAC = v * 0.01, "%.0f")
	_static("boss_knock", "pig_boss", "Таран: отлёт растоптанных вбок, м", 0.0, 10.0, 0.1, _GobCfg, "BOSS_RAM_SIDE_KNOCK", "%.1f")
	_static("boss_down", "pig_boss", "Таран: лежат, потом встают, с", 0.0, 6.0, 0.1, _GobCfg, "BOSS_RAM_KNOCKDOWN_SEC", "%.1f")
	_static("boss_part_w", "pig_boss", "Таран: расталкивает за краем полосы, м", 0.0, 4.0, 0.1, _GobCfg, "BOSS_RAM_PART_W", "%.1f")
	_static("boss_part_kb", "pig_boss", "Таран: сила расталкивания, м", 0.0, 6.0, 0.1, _GobCfg, "BOSS_RAM_PART_KNOCK", "%.1f")
	_static("boss_through", "pig_boss", "Таран: проход за последний ряд, м", 0.0, 10.0, 0.1, _GobCfg, "BOSS_HR_THROUGH", "%.1f")
	_static("boss_swing", "pig_boss", "Таран: взмах на бегу раз в, с (0 — нет)", 0.0, 1.5, 0.05, _GobCfg, "BOSS_RAM_SWING_SEC")
	_add("boss_swing_dmg", "pig_boss", "Таран: урон взмаха на бегу, % удара", 0.0, 300.0, 5.0,
		func(): return _GobCfg.BOSS_RAM_SWING_DMG * 100.0,
		func(v): _GobCfg.BOSS_RAM_SWING_DMG = v * 0.01, "%.0f")
	# ── КАВАЛЕРИЯ: единая панель (ТЗ 11.11.2026) — всадники и свиноконница ──
	for ck in CAV_KINDS:
		_build_cav_params(String(ck), String(CAV_KINDS[ck]))
	_build_dust_params()

## ── ПАНЕЛЬ КАВАЛЕРИИ: 12 ползунков «от и до» ──────────────────────────────
## Каждый пишет прямо в поля бойцов рода (живых и новых): Unit.charge_* читает
## их на каждом натиске, перезапуск сцены не нужен. Номера — по списку ТЗ
func _build_cav_params(kind: String, pre: String) -> void:
	var troll_r: float = _cav_base("troll", "charge_splash")
	_add(pre + "_range", kind, "1. Разгон, м", 4.0, 30.0, 0.5,
		func(): return _cav_get(kind, "charge_range"),
		func(v):
			# Минимальный пробег едет за рубежом в пропорции конфига
			var k: float = _cav_base(kind, "charge_min_runup") / maxf(_cav_base(kind, "charge_range"), 0.01)
			(_cav.get_or_add(kind, {}) as Dictionary)["charge_min_runup"] = v * k
			_cav_set(kind, "charge_range", v), "%.1f")
	_add(pre + "_trample", kind, "2. Топтание, клеток (1 кл = 1 м)", 0.0, 12.0, 0.5,
		func(): return _cav_get(kind, "charge_trample_dist"),
		func(v): _cav_set(kind, "charge_trample_dist", v), "%.1f")
	_add(pre + "_survive", kind, "3. Выживших растоптанных, %", 0.0, 100.0, 5.0,
		func(): return _cav_get(kind, "charge_survive_frac") * 100.0,
		func(v): _cav_set(kind, "charge_survive_frac", v * 0.01), "%.0f")
	_add(pre + "_push", kind, "4. Сила пуша в чардже, ×", 1.0, 6.0, 0.1,
		func(): return _cav_get(kind, "charge_push_mult"),
		func(v): _cav_set(kind, "charge_push_mult", v), "%.1f")
	_add(pre + "_through", kind, "5. Проход сквозь отряды, м", 0.0, 20.0, 0.5,
		func(): return _cav_get(kind, "charge_run_dist"),
		func(v): _cav_set(kind, "charge_run_dist", v), "%.1f")
	_add(pre + "_width", kind, "6. Радиус расталкивания, м (тролль %.1f)" % troll_r, 0.5, 5.0, 0.1,
		func(): return _cav_get(kind, "charge_splash"),
		func(v): _cav_set(kind, "charge_splash", v), "%.1f")
	_add(pre + "_hit_cd", kind, "7а. Кулдаун в чардже, с", 0.05, 1.5, 0.05,
		func(): return _cav_get(kind, "charge_hit_cd"),
		func(v): _cav_set(kind, "charge_hit_cd", v))
	_add(pre + "_cd", kind, "7б. Кулдаун обычной атаки, с", 0.2, 5.0, 0.05,
		func(): return _stat_get(kind, "attack_cooldown"),
		func(v): _stat_set(kind, "attack_cooldown", v))
	_add(pre + "_hp", kind, "8а. Здоровье, HP", 10.0, 1500.0, 5.0,
		func(): return _stat_get(kind, "max_health"),
		func(v): _stat_set(kind, "max_health", v), "%.0f")
	_add(pre + "_armor", kind, "8б. Броня", 0.0, 30.0, 0.5,
		func(): return _stat_get(kind, "armor"),
		func(v): _stat_set(kind, "armor", v), "%.1f")
	_add(pre + "_knock", kind, "9а. Отлёт врага, м", 0.0, 10.0, 0.1,
		func(): return _cav_get(kind, "charge_knockback"),
		func(v):
			# Отлёт второго ряда первого удара — в пропорции конфига
			var k2: float = _cav_base(kind, "charge_row2_knock") / maxf(_cav_base(kind, "charge_knockback"), 0.01)
			(_cav.get_or_add(kind, {}) as Dictionary)["charge_row2_knock"] = v * k2
			_cav_set(kind, "charge_knockback", v), "%.1f")
	_add(pre + "_limit", kind, "9б. Лимит раскиданных, чел.", 0.0, 6.0, 1.0,
		func(): return _cav_get(kind, "charge_hit_limit"),
		func(v): _cav_set(kind, "charge_hit_limit", round(v)), "%.0f")
	_add(pre + "_pen", kind, "10. Импульс: сила пробития, тел", 0.0, 20.0, 0.5,
		func(): return _cav_get(kind, "charge_penetration_power"),
		func(v): _cav_set(kind, "charge_penetration_power", v), "%.1f")
	_add(pre + "_decay", kind, "11. Инерция: остаток скорости за тело", 0.5, 1.0, 0.01,
		func(): return _cav_get(kind, "push_velocity_decay"),
		func(v): _cav_set(kind, "push_velocity_decay", v), "%.2f")
	_add(pre + "_scatter", kind, "12. Сила отброса пехоты (разлёт, падение), ×", 0.0, 3.0, 0.1,
		func(): return _cav_get(kind, "infantry_scatter_force"),
		func(v): _cav_set(kind, "infantry_scatter_force", v), "%.1f")
	_add(pre + "_wedge", kind, "13. Глубина вклинивания в строй, м (0 — насквозь)", 0.0, 10.0, 0.2,
		func(): return _cav_get(kind, "charge_wedge_depth"),
		func(v): _cav_set(kind, "charge_wedge_depth", v), "%.1f")

func _tint_ch(c: String) -> float:
	var t: Color = _GFX.dust_tint
	return t.r if c == "r" else (t.g if c == "g" else t.b)

## ── ПЫЛЬ (ТЗ 04.11.2026): все ручки GroundFX на лету ──────────────────────
func _build_dust_params() -> void:
	_static("dust_amount", "dust", "Густота (жребий и потолок), ×", 0.0, 4.0, 0.05, _GFX, "dust_amount")
	_static("dust_size", "dust", "Размер облачка, м", 0.2, 3.0, 0.05, _GFX, "dust_size")
	_static("dust_big", "dust", "Туши: крупнее, ×", 1.0, 4.0, 0.05, _GFX, "dust_big_mult")
	_static("dust_alpha", "dust", "Непрозрачность", 0.05, 1.0, 0.01, _GFX, "dust_alpha")
	_static("dust_life", "dust", "Жизнь облачка, с", 0.2, 3.0, 0.05, _GFX, "dust_life")
	_static("dust_fade", "dust", "Таять с доли жизни (05.11)", 0.05, 0.95, 0.01, _GFX, "dust_fade")
	_static("dust_drift", "dust", "Скорость: снос назад, м/с", 0.0, 2.0, 0.01, _GFX, "dust_drift")
	_static("dust_rise", "dust", "Скорость: подъём, м/с", 0.0, 1.0, 0.01, _GFX, "dust_rise")
	_static("dust_grow", "dust", "Рост к концу жизни, ×", 0.5, 3.0, 0.05, _GFX, "dust_grow")
	_static("dust_rows", "dust", "Пылят последние ряды (0 — все)", 0.0, 6.0, 1.0, _GFX, "dust_rear_rows", "%.0f")
	_static("dust_back", "dust", "Позади бойца, м (− под ноги)", -1.0, 4.0, 0.05, _GFX, "dust_back")
	_static("dust_jitter", "dust", "Разброс точки, м", 0.0, 2.0, 0.05, _GFX, "dust_jitter")
	_static("dust_crowd", "dust", "Шагом пылит отряд от, бойцов", 1.0, 60.0, 1.0, _GFX, "dust_crowd_min", "%.0f")
	for ch in [["r", "Цвет: красный"], ["g", "Цвет: зелёный"], ["b", "Цвет: синий"]]:
		var c: String = String(ch[0])
		_add("dust_tint_" + c, "dust", String(ch[1]), 0.0, 1.0, 0.01,
			func(): return _tint_ch(c),
			func(v):
				var t: Color = _GFX.dust_tint
				if c == "r": t.r = v
				elif c == "g": t.g = v
				else: t.b = v
				_GFX.dust_tint = t
				var fx = GameManager.ground_fx()
				if fx != null and fx.has_method("apply_dust_tint"):
					fx.apply_dust_tint())

func _static(id: String, group: String, label: String, mn: float, mx: float, step: float,
		owner: Variant, name: String, fmt: String = "%.2f") -> void:
	_statics.append([owner, name])
	_add(id, group, label, mn, mx, step,
		func(): return float(owner.get(name)),
		func(v):
			if typeof(owner.get(name)) == TYPE_INT:
				owner.set(name, int(round(v)))
			else:
				owner.set(name, v), fmt)

## Всадникам песочницы — текущие числа эквалайзера
func _apply_cav_all() -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and u is Unit and _cav.has((u as Unit).stat_id) and not (u as Unit).is_dead():
			_apply_cav(u as Unit)

func _apply_cav(u: Unit) -> void:
	var o: Variant = _cav.get(u.stat_id)
	if o == null:
		return
	for f in (o as Dictionary):
		if String(f) in CAV_INT_FIELDS:
			u.set(String(f), int(round(float((o as Dictionary)[f]))))
		else:
			u.set(String(f), float((o as Dictionary)[f]))

# ═════════════════════════════════════════════════════════════════════════════
# СПАВН
# ═════════════════════════════════════════════════════════════════════════════
func _faction_of(side: int) -> int:
	return Constants.FACTION_PLAYER if side == SIDE_PLAYER else _right_faction

func _spacing(kind: String) -> float:
	match kind:
		"troll", "pig_boss", "big_goblin":
			return 3.2
		"goblin_rider", "horseman":
			return 1.1
		"catapult":
			return 2.4
		"goblin_spearman", "gnoll":
			return _GobCfg.SQUAD_SPACING
	return 0.55

func _default_count(kind: String) -> int:
	if kind == "pig_boss":
		return 1
	return maxi(_UCfg.squad_size(kind), 1)

func _cols(kind: String, n: int) -> int:
	# Кирпич (ТЗ 18.11.2026): ширина подбирается под цельный прямоугольник
	var c: Variant = _GobCfg.SQUAD_COLS.get(kind)
	if c != null:
		return _SqFormSB.brick_cols(n, mini(int(c), n))
	if kind == "spearman" or kind == "warrior" or kind == "swordsman":
		return _SqFormSB.brick_cols(n, mini(maxi(int(ceil(float(n) / 4.0)), 1), n))
	return _SqFormSB.brick_cols(n, mini(maxi(int(ceil(sqrt(float(n) * 2.0))), 1), n))

const _SqFormSB := preload("res://scripts/units/SquadFormation.gd")

## Лицом — к противоположной стороне арены
func _front_for(side: int, at: Vector3) -> Vector3:
	var other := Vector3.INF
	var best := 1e18
	for r in _records:
		if int(r["side"]) == side:
			continue
		var p: Vector3 = r["pos"]
		var d: float = p.distance_squared_to(at)
		if d < best:
			best = d
			other = p
	if other.is_finite() and best > 1.0:
		var f := Vector3(other.x - at.x, 0.0, other.z - at.z)
		return f.normalized()
	return Vector3(1.0, 0.0, 0.0) if side == SIDE_PLAYER else Vector3(-1.0, 0.0, 0.0)

func spawn(kind: String, side: int, at: Vector3, n: int = 0, front: Vector3 = Vector3.ZERO,
		record: bool = true) -> int:
	if n <= 0:
		n = _default_count(kind)
	if front == Vector3.ZERO:
		front = _front_for(side, at)
	var sid: int = _spawn_block(kind, _faction_of(side), at, front, n)
	if sid <= 0:
		return 0
	spawns += 1
	var mode: String = ""
	if record:
		_records.append({"kind": kind, "side": side, "pos": at, "front": front, "n": n, "sid": sid, "mode": ""})
	else:
		for r in _records:
			if (r["pos"] as Vector3).is_equal_approx(at) and String(r["kind"]) == kind and int(r["side"]) == side:
				r["sid"] = sid
				mode = String(r.get("mode", ""))
	var st: String = _defender_stance if not (kind in ["goblin_rider", "horseman"]) else "attack"
	if mode == MODE_HOLD:
		st = "defense"
	elif mode != "":
		st = "attack"
	_set_stance_squad(sid, st)
	return sid

func _spawn_block(kind: String, fac: int, origin: Vector3, front: Vector3, n: int) -> int:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	if scene == null:
		return 0
	var sid: int = GameManager.new_squad(fac, kind)
	if kind == "pig_boss":
		GameManager.squads[sid]["boss"] = true
	var f: Vector3 = front.normalized()
	var side := Vector3(-f.z, 0.0, f.x)
	var sp: float = _spacing(kind)
	var c: int = _cols(kind, n)
	var slots: Array = []
	for k in range(n):
		var u: Unit = scene.instantiate()
		u.faction = fac
		main.world_add(u)
		# Неполный последний ряд — по центру, а не от левого края
		var in_row: int = mini(c, n - (k / c) * c)
		var lateral: float = (float(k % c) - float(in_row - 1) * 0.5) * sp
		var depth: float = float(k / c) * sp
		var p: Vector3 = origin + side * lateral - f * depth
		p = GameManager.land_target(Vector3(p.x, 0.0, p.z))
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		u._facing = f
		u.mark_flip_dirty()
		_apply_cav(u)
		_apply_ovr(u)
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
	GameManager.squad_set_formation(sid, slots, f, false)
	if GameManager.has_method("refresh_squad_banner"):
		GameManager.refresh_squad_banner(sid)
	return sid

func _set_stance_squad(sid: int, st: String) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	for m in (sq as Dictionary)["members"]:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).set_stance(st)
	GameManager.on_squad_stance(sid, st)

func _alive_members(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

## Центр отряда для приказов песочницы. Кэш центра в GameManager наполняет
## коридор отряда на первом такте; отряд, созданный в этом же кадре («Очистить»
## → расстановка → СТАРТ), в нём ещё не значится — тогда центр считается по
## живым бойцам, иначе СТАРТ молча не раздавал приказ (шлюз 09.12.2026)
func _centre_xz(sid: int) -> Vector2:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if c != Vector2.INF:
		return c
	var men := _alive_members(sid)
	if men.is_empty():
		return Vector2.INF
	var p: Vector3 = GameManager._centroid_of(men)
	return Vector2(p.x, p.z)

func _record_of(sid: int) -> Variant:
	for r in _records:
		if int(r["sid"]) == sid:
			return r
	return null

# ═════════════════════════════════════════════════════════════════════════════
# СТАРТ / СБРОС / ОЧИСТКА
# ═════════════════════════════════════════════════════════════════════════════
## СТАРТ БОЯ / УДАР: атакующая сторона берёт ближайший чужой отряд целью
## (конница — с разгоном, Свинобосс — таран Hit & Run, пехота — «вольно» с
## рывком); защитники стоят в выбранной стойке. Режим отряда со вкладки
## «Состояние» главнее: «Держать позицию» стоит, «Вольно» и «Атака по пути»
## идут в бой при любой атакующей стороне
func start_fight() -> void:
	starts += 1
	var issued := 0
	for r in _records:
		var sid: int = int(r["sid"])
		var men := _alive_members(sid)
		if men.is_empty():
			continue
		var side: int = int(r["side"])
		var mode: String = String(r.get("mode", ""))
		var attacks: bool = _attacker == 2 or _attacker == side
		if mode == MODE_HOLD:
			attacks = false
		elif mode != "":
			attacks = true
		if not attacks:
			_set_stance_squad(sid, "defense" if mode == MODE_HOLD else _defender_stance)
			continue
		var tsid: int = _nearest_enemy_squad(sid, side)
		if tsid <= 0:
			continue
		var kind: String = String(r["kind"])
		if kind == "pig_boss" and mode != MODE_AMOVE:
			var b = men[0]
			if b.has_method("_hr_cancel"):
				b._hr_cancel()
			b._ram_ready_ms = 0
			if b.ram_begin(tsid):
				issued += 1
				continue
		_set_stance_squad(sid, "attack")
		if mode == MODE_AMOVE and _attack_move(sid, tsid, men):
			issued += 1
			continue
		var cav: bool = kind == "goblin_rider" or kind == "horseman"
		for u in men:
			var t: Node3D = GameManager.squad_pick_member(tsid, (u as Unit).global_position, null)
			if t != null:
				# Игроку — как ПКМ: с замком цели (без него приказ режет
				# поводок погони отряда игрока через 8 м)
				(u as Unit).command_attack(t, true, cav, side == SIDE_PLAYER)
		issued += 1
	_set_status("СТАРТ №%d: приказ получили %d отрядов. Крутите эквалайзер → СБРОС → СТАРТ" % [starts, issued])

## «Атака по пути» на СТАРТ: марш к центру чужого отряда строем и учёт у
## командира [A] (бой по дороге — его правилами)
func _attack_move(sid: int, tsid: int, men: Array) -> bool:
	var sm = main.selection_manager
	if sm == null or not is_instance_valid(sm) or not sm.has_method("squad_commander"):
		return false
	var sc = sm.squad_commander()
	if sc == null:
		return false
	var c: Vector2 = _centre_xz(sid)
	var t: Vector2 = _centre_xz(tsid)
	if c == Vector2.INF or t == Vector2.INF:
		return false
	var dest := Vector3(t.x, 0.0, t.y)
	var shift := Vector3(t.x - c.x, 0.0, t.y - c.y)
	var face: Vector3 = shift.normalized() if shift.length_squared() > 1e-4 else Vector3.FORWARD
	sc._drop_defense({sid: true})
	for u in men:
		var p: Vector3 = (u as Unit).global_position + shift
		(u as Unit).command_move(GameManager.land_target(Vector3(p.x, 0.0, p.z)), false, face)
	sc._register_am({sid: true}, dest, false, true)
	return true

func _nearest_enemy_squad(sid: int, side: int) -> int:
	var c: Vector2 = _centre_xz(sid)
	if c == Vector2.INF:
		return 0
	var best := 0
	var bd := 1e18
	for r in _records:
		if int(r["side"]) == side:
			continue
		var s2: int = int(r["sid"])
		if _alive_members(s2).is_empty():
			continue
		var c2: Vector2 = _centre_xz(s2)
		if c2 == Vector2.INF:
			continue
		var d: float = c.distance_squared_to(c2)
		if d < bd:
			bd = d
			best = s2
	return best

## Все живые бойцы карты — смертью (только так снимается строка ядра и место в
## отряде), тела — прочь вместе с картинкой
func _wipe() -> void:
	var doomed: Array = []
	for f in range(Constants.FACTION_COUNT):
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				doomed.append(u)
	for u in doomed:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage((u as Unit).max_health * 1000.0 + 1e6, null)
	GameManager.reset_squads()
	_wipe_corpses()
	# Тела ложатся после анимации смерти — добрать их чуть позже
	_wipe_corpses_at = Time.get_ticks_msec() + 2500

func _wipe_corpses() -> void:
	if GameManager.corpses != null and GameManager.corpses.has_method("wipe"):
		GameManager.corpses.wipe()

## СБРОС: всё с карты, спавненные отряды — заново на исходные точки (режимы
## со вкладки «Состояние» сохраняются)
func reset_scene() -> void:
	resets += 1
	var old_sel: int = sel_sid
	var sel_rec: Variant = _record_of(old_sel)
	_wipe()
	for r in _records:
		spawn(String(r["kind"]), int(r["side"]), r["pos"], int(r["n"]), r["front"], false)
	sel_sid = int((sel_rec as Dictionary)["sid"]) if sel_rec != null else 0
	_refresh_sel()
	_set_status("СБРОС №%d: %d отрядов на исходных точках" % [resets, _records.size()])

func clear_all() -> void:
	_wipe()
	_drop_gap_trees()
	_records.clear()
	sel_sid = 0
	_refresh_sel()
	_set_status("Карта очищена")

## Сценарий первого этапа: свиноконница противника против трёх отрядов пехоты
func scenario_cav_vs_infantry() -> void:
	clear_all()
	var right := Vector3(1.0, 0.0, 0.0)
	var fwd := Vector3(0.0, 0.0, 1.0)
	# Мечники в центре фронта — цель натиска; копейщики на флангах (стена копий
	# в «Защите» держит удар в лоб — это правило игры, его видно отдельно)
	spawn("warrior", SIDE_PLAYER, _land(center - right * 6.0), 0, right)
	spawn("spearman", SIDE_PLAYER, _land(center - right * 6.0 + fwd * 16.0), 0, right)
	spawn("spearman", SIDE_PLAYER, _land(center - right * 6.0 - fwd * 16.0), 0, right)
	spawn("goblin_rider", SIDE_ENEMY, _land(center + right * 32.0), 0, -right)
	_attacker = SIDE_ENEMY
	_sync_option("AttackerOption", 1)
	_set_status("Сценарий: свиноконница против трёх отрядов пехоты — жмите СТАРТ")

## ── СЦЕНАРИЙ «ЛЕСНАЯ ЩЕЛЬ» (ТЗ 05.11.2026, п. 1) ───────────────────────────
## Поперёк арены — лес-стена в три ряда стволов со щелью в GAP_TREES стволов;
## три отряда копейщиков игрока слева (центр и два фланга), противник справа
## за стеной. СТАРТ даёт нашим Attack-Move: в щель должны идти по оси ровным
## потоком, а не упираться в кромку и тянуться змейкой. Стволы живут до
## «ОЧИСТИТЬ». Тот же сценарий без интерфейса — стенд qa_forest_gap
const GAP_TREES := 7
const GAP_TREE_STEP := 2.2
const GAP_WALL_HALF := 26.0
var _gap_trees: Array = []
var gap_planted: int = 0

func scenario_forest_gap() -> void:
	clear_all()
	var right := Vector3(1.0, 0.0, 0.0)
	var fwd := Vector3(0.0, 0.0, 1.0)
	var gap_half: float = float(GAP_TREES) * GAP_TREE_STEP * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in [-2.2, 0.0, 2.2]:
		# Ряд симметричен относительно оси — иначе щель выходит на шаг шире и кривая
		var z: float = -floorf(GAP_WALL_HALF / GAP_TREE_STEP) * GAP_TREE_STEP
		while z <= GAP_WALL_HALF:
			if absf(z) >= gap_half + GAP_TREE_STEP * 0.5:
				var p := Vector2(center.x + row + rng.randf_range(-0.3, 0.3),
					center.z + z + rng.randf_range(-0.3, 0.3))
				var before: int = main._world.get_child_count()
				main._plant_tree(p, ResourceNode.FOREST_WALL, 1.0)
				if main._world.get_child_count() > before:
					_gap_trees.append(main._world.get_child(main._world.get_child_count() - 1))
				gap_planted += 1
			z += GAP_TREE_STEP
	# ТЗ 18.11.2026: кнопка сажает ТОЛЬКО щель — пехоту ставит сам игрок
	if gap_with_troops:
		var ours: Array = []
		for dz in [-14.0, 0.0, 14.0]:
			ours.append(spawn("spearman", SIDE_PLAYER, _land(center - right * 38.0 + fwd * dz), 0, right))
		spawn("spearman", SIDE_ENEMY, _land(center + right * 40.0), 0, -right)
		for sid in ours:
			if int(sid) > 0:
				set_mode(int(sid), MODE_AMOVE)
		_attacker = SIDE_PLAYER
		_sync_option("AttackerOption", 0)
	_set_status("Лесная щель в %d стволов посажена — отряды ставьте сами (кисть слева/справа, ПКМ по карте)" % GAP_TREES)

## Стендам: щель вместе с прежней расстановкой (три отряда копейщиков и заслон)
var gap_with_troops: bool = false

func _drop_gap_trees() -> void:
	for t in _gap_trees:
		if t != null and is_instance_valid(t):
			(t as Node).queue_free()
	_gap_trees.clear()

func _land(p: Vector3) -> Vector3:
	var q: Vector3 = GameManager.land_target(Vector3(p.x, 0.0, p.z))
	return Vector3(q.x, GameManager.get_terrain_height(q.x, q.z), q.z)

# ═════════════════════════════════════════════════════════════════════════════
# СОХРАНЕНИЕ КОНФИГА
# ═════════════════════════════════════════════════════════════════════════════
## ── АВТОСОХРАНЕНИЕ И ПРЕСЕТЫ (ТЗ 16.11.2026) ───────────────────────────────
## Прежде числа жили до выхода из песочницы, если не нажать «СОХРАНИТЬ
## КОНФИГ»: вышел, не нажав, — настройка конницы пропала. Теперь любая правка
## ползунка сама ложится в файл через AUTOSAVE_MS (и при выходе), а именованные
## пресеты лежат рядом — user://sandbox_presets/<имя>.json, тот же формат
const PRESET_DIR := "user://sandbox_presets"
const AUTOSAVE_MS := 800
var autosave: bool = true
var autosaves: int = 0          # стендам
var _dirty: bool = false
var _save_due_ms: int = 0
var _preset_opt: OptionButton = null
var _preset_name: LineEdit = null

func _touch() -> void:
	_dirty = true
	_save_due_ms = Time.get_ticks_msec() + AUTOSAVE_MS

func _doc() -> Dictionary:
	var vals := {}
	for p in _params:
		vals[p["id"]] = float((p["get"] as Callable).call())
	# "base" — числа конфига на миг записи: при загрузке нетронутый ползунок
	# (значение = base) не перебивает конфиг, правленный после (ТЗ 27.11.2026, п. 1)
	return {"saved_at": Time.get_datetime_string_from_system(false, true), "ver": TUNING_VER,
		"values": vals, "base": _defaults.duplicate(), "cavalry": _cav.duplicate(true), "stats": _ovr.duplicate(true)}

## Запись через временный файл: оборванная запись не портит прежний конфиг
func _write_json(path: String, doc: Dictionary) -> bool:
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(doc, "\t"))
	f.close()
	var abs_to: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_to)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), abs_to) == OK

func _preset_path(pname: String) -> String:
	return "%s/%s.json" % [PRESET_DIR, pname.validate_filename().strip_edges()]

func preset_names() -> Array:
	var out: Array = []
	var d := DirAccess.open(PRESET_DIR)
	if d == null:
		return out
	for fn in d.get_files():
		if String(fn).ends_with(".json"):
			out.append(String(fn).get_basename())
	out.sort()
	return out

func save_preset(pname: String) -> bool:
	pname = pname.validate_filename().strip_edges()
	if pname == "":
		_set_status("Пресет: введите имя")
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PRESET_DIR))
	var ok: bool = _write_json(_preset_path(pname), _doc())
	_refresh_presets(pname)
	_set_status("Пресет «%s» %s: %s" % [pname, "сохранён" if ok else "НЕ записан",
		ProjectSettings.globalize_path(_preset_path(pname))])
	return ok

## Пресет ложится ПОВЕРХ значений конфига (а не поверх текущих): чего в
## пресете нет, то возвращается к конфигу. Текущий конфиг песочницы тоже
## становится этим пресетом
func load_preset(pname: String) -> bool:
	var path: String = _preset_path(pname)
	if not FileAccess.file_exists(path):
		_set_status("Пресет «%s» не найден" % pname)
		return false
	reset_defaults()
	var n: int = _read_values(path)
	_apply_cav_all()
	_refresh_sliders()
	_touch()
	_set_status("Пресет «%s» загружен: параметров %d" % [pname, n])
	return n > 0

func _refresh_presets(pick: String = "") -> void:
	if _preset_opt == null:
		return
	_preset_opt.clear()
	var names: Array = preset_names()
	for i in range(names.size()):
		_preset_opt.add_item(String(names[i]))
		if String(names[i]) == pick:
			_preset_opt.select(i)

func _build_preset_row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.add_child(_label("Пресет:", 12))
	_preset_name = LineEdit.new()
	_preset_name.placeholder_text = "имя"
	_preset_name.custom_minimum_size = Vector2(110, 24)
	_preset_name.add_theme_font_size_override("font_size", 12)
	h.add_child(_preset_name)
	h.add_child(_btn("Сохранить", func(): save_preset(_preset_name.text), 0.0, 12))
	_preset_opt = OptionButton.new()
	_preset_opt.focus_mode = Control.FOCUS_NONE
	_preset_opt.custom_minimum_size = Vector2(120, 24)
	_preset_opt.add_theme_font_size_override("font_size", 12)
	h.add_child(_preset_opt)
	h.add_child(_btn("Загрузить", func():
		if _preset_opt.selected >= 0:
			load_preset(_preset_opt.get_item_text(_preset_opt.selected)), 0.0, 12))
	_refresh_presets()
	return h

func save_tuning(quiet: bool = false) -> void:
	var doc: Dictionary = _doc()
	var wrote: bool = _write_json(SAVE_PATH, doc)
	_dirty = false
	if quiet:
		autosaves += 1
	# Копия строками конфигов — перенести в код без пересчёта
	var lines: Array = []
	lines.append("# Dev Sandbox, %s — значения эквалайзера строками конфигов" % doc["saved_at"])
	for ck in CAV_KINDS:
		lines.append("# scripts/unit_stats_config.gd, STATS[\"%s\"]:" % String(ck))
		for k in CAV_FIELDS:
			var v: float = _cav_get(String(ck), k)
			lines.append("\t\t\"%s\": %s," % [k, str(int(v)) if k in CAV_INT_FIELDS else ("%.3f" % v)])
	for kind in _ovr:
		lines.append("# scripts/unit_stats_config.gd, STATS[\"%s\"] (запас — с TTK-множителем):" % String(kind))
		for fld in (_ovr[kind] as Dictionary):
			lines.append("\t\t\"%s\": %.3f," % [String(STAT_FIELDS[fld]), float((_ovr[kind] as Dictionary)[fld])])
	for kp in GameManager.sandbox_pen:
		lines.append("# пробитие брони %s (песочница): %.2f" % [String(kp), float(GameManager.sandbox_pen[kp])])
	lines.append("# scripts/goblin/goblin_config.gd и scripts/Unit.gd:")
	for s in _statics:
		var val = (s[0] as Object).get(String(s[1]))
		lines.append("static var %s = %s" % [String(s[1]), str(val)])
	var t := FileAccess.open(SNIPPET_PATH, FileAccess.WRITE)
	if t != null:
		t.store_string("\n".join(PackedStringArray(lines)) + "\n")
		t.close()
	if not quiet:
		_set_status("Конфиг %s: %s и %s" % ["сохранён" if wrote else "НЕ ЗАПИСАН",
			ProjectSettings.globalize_path(SAVE_PATH), ProjectSettings.globalize_path(SNIPPET_PATH)])

## ── «СОХРАНИТЬ»: числа эквалайзера — всем бойцам на карте сейчас ───────────
## Ползунки пишут в живых бойцов и сами; кнопка — явное «применить всё» (после
## загрузки пресета, СБРОСа или сомнений) плюс запись файла песочницы
var applies: int = 0
func apply_now() -> void:
	var n := 0
	for u in get_tree().get_nodes_in_group("all_units"):
		if not is_instance_valid(u) or not (u is Unit) or (u as Unit).is_dead():
			continue
		_apply_cav(u as Unit)
		_apply_ovr(u as Unit)
		n += 1
	save_tuning(true)
	applies += 1
	_set_status("СОХРАНЕНО: настройки применены к %d бойцам на карте — перезапускать бой не нужно" % n)

## ── «КОНФИГ»: текущие числа — в постоянные настройки игры ──────────────────
## user://game_tuning.json читает обычная партия при старте (GameTuning)
var global_saves: int = 0
func save_global() -> bool:
	var st := {}
	for s in _statics:
		var owner: Variant = s[0]
		if owner is Script and (owner as Script).resource_path != "":
			st["%s::%s" % [(owner as Script).resource_path, String(s[1])]] = (owner as Object).get(String(s[1]))
	var doc := {"saved_at": Time.get_datetime_string_from_system(false, true),
		"statics": st, "cavalry": _cav.duplicate(true), "stats": _ovr.duplicate(true),
		"pen": GameManager.sandbox_pen.duplicate(true)}
	var ok: bool = _GameTuningSB.write(doc)
	# Записанное действует сразу и в этой сессии (следующая партия без
	# перезапуска игры получит те же числа), а не только после рестарта
	if ok and _Opt.sandbox_cfg_chain:
		_GameTuningSB.load_and_apply(true)
	save_tuning(true)
	global_saves += 1
	_set_status("КОНФИГ %s: %d ручек и %d родов — в настройки игры (%s). Вернуть заводские — удалить файл" % [
		"записан" if ok else "НЕ ЗАПИСАН", st.size(), _cav.size() + _ovr.size(),
		ProjectSettings.globalize_path(_GameTuningSB.PATH)])
	return ok

const _GameTuningSB := preload("res://scripts/GameTuning.gd")

## Что изучено в кузнице песочницы с порога (обе стороны)
const DEFAULT_FORGE := ["spearman_1d"]
## Версия файла настроек: 2 — окно разгона 6 м и шок 6 с (ТЗ 18.11.2026)
const TUNING_VER := 2

func _load_tuning() -> void:
	_read_values(SAVE_PATH, _Opt.sandbox_cfg_chain)

## Значения из файла — в параметры (через те же сеттеры, что у ползунков).
## Число вне шкалы ползунка зажимается; не число — пропускается
## skip_untouched — значение, равное числу конфига на миг записи ("base"),
## пропускается: игрок его не трогал, а конфиг с тех пор мог поменяться
## (броня всадника 8 → 20 в конфиге, а файл песочницы возвращал 8)
var cfg_kept: int = 0
func _read_values(path: String, skip_untouched: bool = false) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var d: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		return 0
	var n := 0
	var vals: Variant = (d as Dictionary).get("values")
	# Файл до ТЗ 18.11.2026 хранит прежние рубеж разгона (14 м) и шок (2.5 с) —
	# они перебили бы новые умолчания (6 м и 6 с); из старого файла не берём
	var old: bool = int((d as Dictionary).get("ver", 1)) < TUNING_VER
	var base: Variant = (d as Dictionary).get("base") if skip_untouched else null
	if typeof(vals) == TYPE_DICTIONARY:
		for id in vals:
			if old and (String(id).ends_with("cav_range") or String(id).ends_with("_stun")):
				continue
			if typeof(base) == TYPE_DICTIONARY and (base as Dictionary).has(id) 					and absf(float((base as Dictionary)[id]) - float(vals[id])) < 1e-4:
				cfg_kept += 1
				continue
			var p: Variant = _param_by_id.get(String(id))
			var tv: int = typeof(vals[id])
			if p == null or (tv != TYPE_FLOAT and tv != TYPE_INT):
				continue
			var x: float = float(vals[id])
			if is_nan(x) or is_inf(x):
				continue
			((p as Dictionary)["set"] as Callable).call(x)
			n += 1
	return n

func reset_defaults() -> void:
	_cav.clear()
	for p in _params:
		if _defaults.has(p["id"]):
			(p["set"] as Callable).call(float(_defaults[p["id"]]))
	_cav.clear()
	_ovr.clear()
	GameManager.sandbox_pen.clear()
	_apply_cav_all()
	_refresh_sliders()
	_touch()
	_set_status("Эквалайзер: значения конфигов")

# ═════════════════════════════════════════════════════════════════════════════
# ВВОД: кисть (ПКМ — поставить, ЛКМ/Esc — снять) и выбор отряда ЛКМ
# ═════════════════════════════════════════════════════════════════════════════
## Прежде ЛКМ ставил отряд, и каждый клик по полю лепил новую копию — выбрать
## поставленный отряд было нечем (жалоба 02.11.2026). Теперь кисть ставит
## только ПКМ (повторно — можно), ЛКМ кисть снимает и проходит дальше —
## в обычное выделение игры; без кисти ЛКМ по бойцу выбирает его отряд в
## эквалайзере. Нажатие ПКМ и его отпускание съедаются — иначе выделенные
## получили бы ещё и приказ идти в точку постановки
func _unhandled_input(event: InputEvent) -> void:
	if _ctl_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and _arm_kind != "":
		_disarm()
		get_viewport().set_input_as_handled()
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if not mb.pressed:
			if _eat_rmb_release:
				_eat_rmb_release = false
				get_viewport().set_input_as_handled()
			return
		if _arm_kind == "" or point_over_ui(mb.position):
			return
		var wp: Vector3 = main._screen_to_world(mb.position)
		var spin: SpinBox = _count_spin[_arm_side]
		var n: int = int(spin.value) if spin != null else 0
		var sid: int = spawn(_arm_kind, _arm_side, wp, n)
		_eat_rmb_release = true
		get_viewport().set_input_as_handled()
		if sid > 0:
			select_squad(sid)
		_set_status("%s (%s): отряд №%d, бойцов %d. ПКМ — ещё, ЛКМ/Esc — снять кисть" % [_title(_arm_kind),
			"игрок" if _arm_side == SIDE_PLAYER else "противник", sid, _alive_members(sid).size()])
		return
	if mb.button_index != MOUSE_BUTTON_LEFT or point_over_ui(mb.position):
		return
	if mb.pressed:
		if _arm_kind != "":
			_disarm()
		return
	# Отпускание ЛКМ без кисти: выбрать отряд под курсором (выделение игры
	# идёт своим чередом — событие не съедается)
	pick_at_screen(mb.position)

## Отряд бойца у точки экрана — в эквалайзер. true — нашли
func pick_at_screen(p: Vector2) -> bool:
	var wp: Vector3 = main._screen_to_world(p)
	return pick_at_world(wp)

func pick_at_world(wp: Vector3) -> bool:
	var best: Unit = null
	var bd := 1e9
	for n in GameManager.unit_grid.query_radius(wp, 4.0):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.squad_id <= 0:
			continue
		var gp: Vector3 = u.global_position
		var d: float = Vector2(gp.x - wp.x, gp.z - wp.z).length()
		# Крупным — поправка на тело: клик по туше попадает в неё, а не в соседа
		var reach: float = 3.2 if u.giant_class() else 1.2
		if d > reach:
			continue
		if d < bd:
			bd = d
			best = u
	if best == null:
		return false
	picks += 1
	select_squad(best.squad_id)
	return true

## Выбрать отряд в эквалайзере: род — по отряду, режим — с его записи
func select_squad(sid: int) -> void:
	sel_sid = sid
	var sq: Variant = GameManager.squads.get(sid)
	if sq != null and _eq_kind != "dust":
		var kind: String = String((sq as Dictionary).get("type", ""))
		for k in EQ_KINDS:
			if String(k[0]) == kind:
				_show_kind(kind)
				break
	_refresh_sel()

func _arm(kind: String, side: int) -> void:
	_arm_kind = kind
	_arm_side = side
	for e in _kind_btns:
		(e[0] as Button).button_pressed = String(e[2]) == kind and int(e[1]) == side
	for k in EQ_KINDS:
		if String(k[0]) == kind:
			_show_kind(kind)
	_set_status("%s (%s): ПКМ по карте — поставить отряд, ЛКМ/Esc — снять кисть" % [_title(kind),
		"игрок" if side == SIDE_PLAYER else "противник"])

func _disarm() -> void:
	_arm_kind = ""
	_arm_side = -1
	for e in _kind_btns:
		(e[0] as Button).button_pressed = false
	_set_status("Кисть снята: ЛКМ по бойцу — выбрать отряд")

func _title(kind: String) -> String:
	for k in KINDS:
		if String(k[0]) == kind:
			return String(k[1])
	return kind

func _process(_delta: float) -> void:
	_shuttle_process(_delta)
	if _dirty and autosave and Time.get_ticks_msec() >= _save_due_ms:
		save_tuning(true)
	if _wipe_corpses_at > 0 and Time.get_ticks_msec() >= _wipe_corpses_at:
		_wipe_corpses_at = -1
		_wipe_corpses()
	if _eq_sel_label != null and Engine.get_process_frames() % 30 == 0:
		_refresh_sel_label()

func point_over_ui(p: Vector2) -> bool:
	for c in _ui_panels:
		if is_instance_valid(c) and (c as Control).is_visible_in_tree() \
				and (c as Control).get_global_rect().has_point(p):
			return true
	return false

# ═════════════════════════════════════════════════════════════════════════════
# РЕЖИМ ОТРЯДА (вкладка «Состояние»)
# ═════════════════════════════════════════════════════════════════════════════
## Режим выбранному отряду: стойка — сразу, «Атака по пути» — на СТАРТ
func set_mode(sid: int, mode: String) -> void:
	var r: Variant = _record_of(sid)
	if r != null:
		(r as Dictionary)["mode"] = mode
	if mode == MODE_HOLD:
		_set_stance_squad(sid, "defense")
	else:
		_set_stance_squad(sid, "attack")
	_refresh_sel()

func mode_of(sid: int) -> String:
	var r: Variant = _record_of(sid)
	if r != null and String((r as Dictionary).get("mode", "")) != "":
		return String((r as Dictionary)["mode"])
	var men := _alive_members(sid)
	if not men.is_empty() and String((men[0] as Unit).stance) == "defense":
		return MODE_HOLD
	return MODE_EASE

# ═════════════════════════════════════════════════════════════════════════════
# КУЗНИЦА (вкладка «Кузница»)
# ═════════════════════════════════════════════════════════════════════════════
## Узлы кузницы рода: [id, подпись, подсказка]. Люди — древо forge_config,
## орда — ветки кузницы гоблинов, которые касаются рода
func forge_nodes(kind: String) -> Array:
	var out: Array = []
	if kind in _Forge.UNIT_TABS:
		for n in _Forge.tree(kind):
			var d := n as Dictionary
			if String(d.get("name", "")) == "":
				continue
			out.append([String(d.get("id", "")), "%s %s" % [String(d.get("cell", "")),
				String(d.get("name", ""))], String(d.get("desc", ""))])
		return out
	for n in _GForge.all_nodes():
		var d2 := n as Dictionary
		var br: Dictionary = _GForge.BRANCHES.get(String(d2.get("branch", "")), {})
		if kind in (br.get("applies_to", []) as Array):
			out.append([String(d2.get("id", "")), "%s %s" % [String(br.get("name", "")),
				_GForge._roman(int(d2.get("row", 1)))], String(br.get("desc", ""))])
	return out

## Сторона, для которой изучаем: выбранного отряда, иначе — переключатель
func _forge_faction() -> int:
	var sq: Variant = GameManager.squads.get(sel_sid)
	if sq != null:
		return int((sq as Dictionary).get("faction", _faction_of(_forge_side)))
	return _faction_of(_forge_side)

## Изучить / снять узел. Снятие откатывает накопленные бонусы и запас жизни
## уже стоящих — так же, как их выдал GameManager._accumulate_upgrade
func set_research(fac: int, id: String, on: bool) -> void:
	if on:
		if not GameManager.is_researched(fac, id):
			GameManager.finish_research(fac, id)
		return
	if not GameManager.is_researched(fac, id):
		return
	var slot: Dictionary = _UCfg.get_upgrade_slot(id)
	if slot.is_empty():
		return
	var per_fac: Variant = GameManager.unit_bonuses.get(fac)
	if per_fac != null:
		for uid in _UCfg.STATS.keys():
			if not _UCfg.slot_applies_to(slot, String(uid)):
				continue
			var acc: Variant = (per_fac as Dictionary).get(String(uid))
			if acc == null:
				continue
			for key in _UCfg.BONUS_KEYS:
				var v: float = float(slot.get(String(key), 0.0))
				if v != 0.0:
					(acc as Dictionary)[String(key)] = float((acc as Dictionary).get(String(key), 0.0)) - v
	(GameManager.researched[fac] as Dictionary).erase(id)
	GameManager.bonus_version += 1
	var hp: float = float(slot.get("bonus_health", 0.0))
	if hp != 0.0:
		GameManager._apply_health_bonus_now(fac, slot, -hp)
	var rng: float = float(slot.get("bonus_range", 0.0))
	if rng != 0.0:
		GameManager._apply_range_bonus_now(fac, slot, -rng)
	GameManager.research_finished.emit(fac, id)

func _refresh_forge() -> void:
	var fac: int = _forge_faction()
	for id in _forge_boxes:
		var cb: CheckBox = _forge_boxes[id]
		if is_instance_valid(cb):
			cb.set_pressed_no_signal(GameManager.is_researched(fac, String(id)))

# ═════════════════════════════════════════════════════════════════════════════
# ИНТЕРФЕЙС
# ═════════════════════════════════════════════════════════════════════════════
func _panel_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = Color(0.85, 0.7, 0.35, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

func _btn(text: String, cb: Callable, w: float = 0.0, fs: int = 13) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", fs)
	if w > 0.0:
		b.custom_minimum_size = Vector2(w, 24)
	b.pressed.connect(cb)
	return b

func _label(text: String, size: int = 13) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60
	_layer.name = "DevSandboxUI"
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)
	_build_top(root)
	_build_side(root, SIDE_PLAYER)
	_build_side(root, SIDE_ENEMY)
	_build_eq(root)

func _build_top(root: Control) -> void:
	var pc := PanelContainer.new()
	pc.name = "SandboxTop"
	pc.add_theme_stylebox_override("panel", _panel_style(Color(0.10, 0.08, 0.06, 0.92)))
	pc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pc.position = Vector2(-480, 4)
	pc.custom_minimum_size = Vector2(960, 0)
	root.add_child(pc)
	_ui_panels.append(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	v.add_child(h)
	h.add_child(_label("DEV SANDBOX", 14))
	var start := _btn("СТАРТ БОЯ / УДАР", start_fight, 150)
	start.name = "StartButton"
	start.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	h.add_child(start)
	var rs := _btn("СБРОС", reset_scene, 70)
	rs.name = "ResetButton"
	h.add_child(rs)
	h.add_child(_btn("ОЧИСТИТЬ", clear_all, 80))
	# ТЗ 18.11.2026 (пятое письмо): жёлтая «СОХРАНИТЬ» — числа эквалайзера сразу
	# всем бойцам на карте (и в файл песочницы); «КОНФИГ» — в настройки игры
	var sv := _btn("СОХРАНИТЬ", apply_now, 110)
	sv.name = "SaveButton"
	var ysb := StyleBoxFlat.new()
	ysb.bg_color = Color(1.0, 0.84, 0.1)
	ysb.set_corner_radius_all(4)
	var ysb_h: StyleBoxFlat = ysb.duplicate()
	ysb_h.bg_color = Color(1.0, 0.92, 0.35)
	var ysb_p: StyleBoxFlat = ysb.duplicate()
	ysb_p.bg_color = Color(0.85, 0.68, 0.05)
	sv.add_theme_stylebox_override("normal", ysb)
	sv.add_theme_stylebox_override("hover", ysb_h)
	sv.add_theme_stylebox_override("pressed", ysb_p)
	for cn in ["font_color", "font_hover_color", "font_pressed_color"]:
		sv.add_theme_color_override(cn, Color(0.08, 0.06, 0.02))
	sv.tooltip_text = "Применить числа эквалайзера ко всем бойцам на карте прямо сейчас и запомнить для песочницы"
	h.add_child(sv)
	var cfgb := _btn("КОНФИГ", save_global, 80)
	cfgb.name = "ConfigButton"
	cfgb.tooltip_text = "Записать текущие числа в постоянные настройки игры: обычная партия будет идти на них"
	h.add_child(cfgb)
	h.add_child(_btn("Эквалайзер", func(): _eq_panel.visible = not _eq_panel.visible, 90))
	h.add_child(_btn("Конница vs пехота", scenario_cav_vs_infantry, 140))
	h.add_child(_btn("Лесная щель", scenario_forest_gap, 100))
	h.add_child(_label(" Атакует:"))
	var att := OptionButton.new()
	att.name = "AttackerOption"
	att.focus_mode = Control.FOCUS_NONE
	att.add_theme_font_size_override("font_size", 12)
	for t in ["Игрок", "Противник", "Обе стороны"]:
		att.add_item(t)
	att.select(_attacker)
	att.item_selected.connect(func(i: int): _attacker = i)
	h.add_child(att)
	var h2 := HBoxContainer.new()
	h2.add_theme_constant_override("separation", 4)
	v.add_child(h2)
	h2.add_child(_label("Стоящие:", 12))
	var ds := OptionButton.new()
	ds.focus_mode = Control.FOCUS_NONE
	ds.add_theme_font_size_override("font_size", 12)
	ds.add_item("Защита (держат строй)")
	ds.add_item("Вольно")
	ds.select(0 if _defender_stance == "defense" else 1)
	ds.item_selected.connect(func(i: int): _defender_stance = "defense" if i == 0 else "attack")
	h2.add_child(ds)
	h2.add_child(_label("  Противник:", 12))
	var rf := OptionButton.new()
	rf.focus_mode = Control.FOCUS_NONE
	rf.add_theme_font_size_override("font_size", 12)
	rf.name = "RightFaction"
	for rfi in RIGHT_FACTIONS:
		rf.add_item(String(rfi[0]))
	rf.item_selected.connect(func(i: int):
		_right_faction = int(RIGHT_FACTIONS[i][1])
		_set_status("Противник справа: %s" % String(RIGHT_FACTIONS[i][0])))
	h2.add_child(rf)
	# ТЗ 18.11.2026: кнопки «Армия ×20» и тумблер «Управлять противником» сняты —
	# обе стороны выделяются и получают приказы обычным вводом (free_control)
	_status = _label("", 12)
	_status.add_theme_color_override("font_color", Color(0.85, 0.95, 0.8))
	h2.add_child(_status)

func _sync_option(node_name: String, idx: int) -> void:
	var n := _layer.find_child(node_name, true, false) as OptionButton
	if n != null:
		n.select(idx)

func _build_side(root: Control, side: int) -> void:
	var pc := PanelContainer.new()
	pc.name = "SandboxSpawn%d" % side
	var col := Color(0.08, 0.10, 0.18, 0.92) if side == SIDE_PLAYER else Color(0.18, 0.08, 0.07, 0.92)
	pc.add_theme_stylebox_override("panel", _panel_style(col))
	if side == SIDE_PLAYER:
		pc.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		pc.position = Vector2(4, -250)
	else:
		pc.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		pc.position = Vector2(-138, -250)
	pc.custom_minimum_size = Vector2(134, 0)
	root.add_child(pc)
	_ui_panels.append(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	v.add_child(_label("ИГРОК" if side == SIDE_PLAYER else "ПРОТИВНИК", 13))
	for k in KINDS:
		var kind: String = String(k[0])
		var b := Button.new()
		b.text = String(k[1])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		b.custom_minimum_size = Vector2(124, 26)
		b.expand_icon = true
		var tex := _icon(kind, _faction_of(side))
		if tex != null:
			b.icon = tex
		b.pressed.connect(func(): _arm(kind, side))
		v.add_child(b)
		_kind_btns.append([b, side, kind])
	v.add_child(_label("Бойцов (0 — штат):", 11))
	var sp := SpinBox.new()
	sp.min_value = 0
	sp.max_value = 200
	sp.value = 0
	sp.focus_mode = Control.FOCUS_NONE
	v.add_child(sp)
	_count_spin[side] = sp

func _icon(kind: String, fac: int) -> Texture2D:
	var path: String = HUD.unit_icon_path(kind, fac)
	if path == "" or not ResourceLoader.exists(path):
		return null
	var t := load(path) as Texture2D
	if t == null:
		return null
	# Боевой лист в ряд кадров — первый квадратный кадр
	if t.get_width() > t.get_height() * 1.5:
		var a := AtlasTexture.new()
		a.atlas = t
		a.region = Rect2(0, 0, t.get_height(), t.get_height())
		return a
	return t

## ── ЭКВАЛАЙЗЕР: компактная полоса внизу экрана ─────────────────────────────
## Шапка: род (Копейщики / Свинобосс / Свиноконница) · выбранный отряд ·
## вкладки Состояние / Атака / Кузница · По умолчанию. Тело — сетка в три
## колонки «подпись · ползунок · число», шрифт 11, ползунок 120×12
func _build_eq(root: Control) -> void:
	_eq_panel = PanelContainer.new()
	_eq_panel.name = "SandboxEqualizer"
	_eq_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.06, 0.06, 0.06, 0.90)))
	_eq_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_eq_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_eq_panel.position = Vector2(-560, -4)
	_eq_panel.custom_minimum_size = Vector2(1120, 0)
	root.add_child(_eq_panel)
	_ui_panels.append(_eq_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_eq_panel.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	v.add_child(h)
	for k in EQ_KINDS:
		var kind: String = String(k[0])
		var b := Button.new()
		b.text = String(k[1])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func(): _show_kind(kind))
		h.add_child(b)
		_eq_kind_btns[kind] = b
	h.add_child(_label(" │ ", 12))
	for t in EQ_TABS:
		var tab: String = String(t[0])
		var b2 := Button.new()
		b2.text = String(t[1])
		b2.toggle_mode = true
		b2.focus_mode = Control.FOCUS_NONE
		b2.add_theme_font_size_override("font_size", 12)
		b2.pressed.connect(func(): _show_tab(tab))
		h.add_child(b2)
		_eq_tab_btns[tab] = b2
	h.add_child(_label(" │ ", 12))
	_eq_sel_label = _label("Отряд не выбран — ЛКМ по бойцу", 12)
	_eq_sel_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	_eq_sel_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_eq_sel_label)
	h.add_child(_build_preset_row())
	h.add_child(_btn("По умолчанию", reset_defaults, 0.0, 12))
	for k in EQ_KINDS:
		var kind2: String = String(k[0])
		if kind2 == "dust":
			var db := _build_atk_body(kind2)
			db.add_child(_build_dust_controls())
			v.add_child(db)
			continue
		v.add_child(_build_state_body(kind2))
		v.add_child(_build_atk_body(kind2))
		v.add_child(_build_forge_body(kind2))
	_show_kind(_eq_kind)
	_show_tab(_eq_tab)

func _body(kind: String, tab: String) -> Control:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 2)
	c.name = "Eq_%s_%s" % [kind, tab]
	_eq_body["%s|%s" % [kind, tab]] = c
	return c

func _build_state_body(kind: String) -> Control:
	var c := _body(kind, "state")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	c.add_child(h)
	for m in [[MODE_EASE, "Вольно [C]"], [MODE_HOLD, "Держать позицию [S]"], [MODE_AMOVE, "Атака по пути [A]"]]:
		var mode: String = String(m[0])
		var b := Button.new()
		b.text = String(m[1])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.custom_minimum_size = Vector2(150, 24)
		b.pressed.connect(func():
			if sel_sid > 0:
				set_mode(sel_sid, mode)
			else:
				_set_status("Сначала выберите отряд: ЛКМ по бойцу на поле"))
		h.add_child(b)
		if not _mode_btns.has(mode):
			_mode_btns[mode] = []
		(_mode_btns[mode] as Array).append(b)
	var hint := _label("Вольно — сам агрится и врывается в строй; Держать — стоит стеной; Атака по пути — на СТАРТ идёт маршем к врагу и бьёт всех по дороге", 11)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.7))
	c.add_child(hint)
	return c

func _build_atk_body(kind: String) -> Control:
	var c := _body(kind, "atk")
	var g := GridContainer.new()
	g.columns = 9
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 0)
	c.add_child(g)
	for p in _params:
		if String(p["group"]) != kind:
			continue
		var l := _label(String(p["label"]), 11)
		l.custom_minimum_size = Vector2(210, 0)
		l.clip_text = true
		l.tooltip_text = String(p["label"])
		g.add_child(l)
		var s := HSlider.new()
		s.min_value = float(p["min"])
		s.max_value = float(p["max"])
		s.step = float(p["step"])
		s.custom_minimum_size = Vector2(110, 14)
		s.focus_mode = Control.FOCUS_NONE
		s.value = float((p["get"] as Callable).call())
		var val := _label("", 11)
		val.custom_minimum_size = Vector2(42, 0)
		val.text = String(p["fmt"]) % s.value
		var pid: String = String(p["id"])
		s.value_changed.connect(func(x: float): _on_slider(pid, x))
		g.add_child(s)
		g.add_child(val)
		_sliders[pid] = [s, val]
	return c

func _build_forge_body(kind: String) -> Control:
	var c := _body(kind, "forge")
	var h := HBoxContainer.new()
	c.add_child(h)
	h.add_child(_label("Сторона (если отряд не выбран):", 11))
	var so := OptionButton.new()
	so.focus_mode = Control.FOCUS_NONE
	so.add_theme_font_size_override("font_size", 11)
	so.add_item("Игрок")
	so.add_item("Противник")
	so.item_selected.connect(func(i: int):
		_forge_side = i
		_refresh_forge())
	h.add_child(so)
	var nodes: Array = forge_nodes(kind)
	if nodes.is_empty():
		var l := _label("У этого рода нет узлов кузницы — пробитие, броню и урон крутите на вкладке «Атака»", 11)
		l.add_theme_color_override("font_color", Color(0.75, 0.75, 0.7))
		c.add_child(l)
		return c
	var g := GridContainer.new()
	g.columns = 5
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 0)
	c.add_child(g)
	for n in nodes:
		var id: String = String(n[0])
		var cb := CheckBox.new()
		cb.text = String(n[1])
		cb.tooltip_text = String(n[2])
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", 11)
		cb.custom_minimum_size = Vector2(210, 0)
		cb.toggled.connect(func(on: bool):
			set_research(_forge_faction(), id, on)
			_set_status("Кузница: %s — %s (сторона %d)" % [String(n[1]), "изучено" if on else "снято", _forge_faction()]))
		g.add_child(cb)
		_forge_boxes[id] = cb
	return c

func _show_kind(kind: String) -> void:
	_eq_kind = kind
	for k in _eq_kind_btns:
		(_eq_kind_btns[k] as Button).button_pressed = k == kind
	_show_tab(_eq_tab)

func _show_tab(tab: String) -> void:
	_eq_tab = tab
	# «Пыль» — одна страница ползунков, вкладки рода к ней не относятся
	var shown: String = "dust|atk" if _eq_kind == "dust" else "%s|%s" % [_eq_kind, tab]
	for key in _eq_body:
		(_eq_body[key] as Control).visible = key == shown
	for t in _eq_tab_btns:
		(_eq_tab_btns[t] as Button).button_pressed = t == tab
	if tab == "forge":
		_refresh_forge()
	_refresh_sel()

func _refresh_sel() -> void:
	_refresh_sel_label()
	var mode: String = mode_of(sel_sid) if sel_sid > 0 else ""
	for m in _mode_btns:
		for b in (_mode_btns[m] as Array):
			(b as Button).set_pressed_no_signal(m == mode)
	if _eq_tab == "forge":
		_refresh_forge()

func _refresh_sel_label() -> void:
	if _eq_sel_label == null:
		return
	if sel_sid <= 0 or not GameManager.squads.has(sel_sid):
		_eq_sel_label.text = "Отряд не выбран — ЛКМ по бойцу"
		return
	var sq: Dictionary = GameManager.squads[sel_sid]
	var fac: int = int(sq.get("faction", 0))
	var side: String = "игрок" if fac == Constants.FACTION_PLAYER else "противник"
	_eq_sel_label.text = "Выбран: %s №%d (%s), живых %d · режим: %s" % [_title(String(sq.get("type", ""))),
		sel_sid, side, _alive_members(sel_sid).size(),
		{MODE_EASE: "вольно", MODE_HOLD: "держать позицию", MODE_AMOVE: "атака по пути"}.get(mode_of(sel_sid), "—")]

func _on_slider(pid: String, x: float) -> void:
	var p: Dictionary = _param_by_id[pid]
	(p["set"] as Callable).call(x)
	_touch()
	var e: Array = _sliders[pid]
	(e[1] as Label).text = String(p["fmt"]) % x

func _refresh_sliders() -> void:
	for pid in _sliders:
		var p: Dictionary = _param_by_id[pid]
		var e: Array = _sliders[pid]
		var v: float = float((p["get"] as Callable).call())
		(e[0] as HSlider).set_value_no_signal(v)
		(e[1] as Label).text = String(p["fmt"]) % v

func _set_status(t: String) -> void:
	if _status != null:
		_status.text = t
	print("[SANDBOX] " + t)

## Для стенда: задать параметр эквалайзера по id так же, как ползунок
func set_param(pid: String, v: float) -> void:
	if not _param_by_id.has(pid):
		return
	_on_slider(pid, v)
	var e: Array = _sliders[pid]
	(e[0] as HSlider).set_value_no_signal(v)

func get_param(pid: String) -> float:
	return float((_param_by_id[pid]["get"] as Callable).call())

# ═════════════════════════════════════════════════════════════════════════════
# ТЗ 04.11.2026: ПЫЛЬ НА ХОДУ, ПРЕСЕТЫ АРМИЙ, УПРАВЛЕНИЕ ПРОТИВНИКОМ
# ═════════════════════════════════════════════════════════════════════════════
## ── «Туда-обратно» — чтобы смотреть пыль на ходу ───────────────────────────
## Отряды стороны выбранного отряда (без выбора — игрока) ходят на
## SHUTTLE_DIST вперёд и назад по своему фронту, шагом или бегом, пока
## включено. Приказ — перенос строя целиком (каждому сдвиг одного вектора)
const SHUTTLE_DIST := 32.0
const SHUTTLE_WALK_SEC := 14.0
const SHUTTLE_RUN_SEC := 8.0
var shuttle_on: bool = false
var shuttle_run: bool = false
var _shuttle_t: float = 0.0
var _shuttle_dir: float = 1.0
var shuttle_legs: int = 0

func _build_dust_controls() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var on := CheckBox.new()
	on.text = "Пыль включена"
	on.focus_mode = Control.FOCUS_NONE
	on.add_theme_font_size_override("font_size", 11)
	on.button_pressed = _GS.dust_fx()
	on.toggled.connect(func(x: bool): _GS.set_dust_fx(x))
	h.add_child(on)
	var sh := CheckBox.new()
	sh.text = "Гонять туда-обратно"
	sh.focus_mode = Control.FOCUS_NONE
	sh.add_theme_font_size_override("font_size", 11)
	sh.toggled.connect(func(x: bool): set_shuttle(x, shuttle_run))
	h.add_child(sh)
	var rn := CheckBox.new()
	rn.text = "Бегом"
	rn.focus_mode = Control.FOCUS_NONE
	rn.add_theme_font_size_override("font_size", 11)
	rn.toggled.connect(func(x: bool): set_shuttle(shuttle_on, x))
	h.add_child(rn)
	var hint := _label("Ходят отряды стороны выбранного отряда (без выбора — игрока), по 32 м вперёд-назад. «СОХРАНИТЬ КОНФИГ» пишет и пыль", 11)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.7))
	h.add_child(hint)
	return h

func set_shuttle(on: bool, run: bool) -> void:
	var start: bool = on and not shuttle_on
	var rerun: bool = on and shuttle_on and run != shuttle_run
	shuttle_on = on
	shuttle_run = run
	if start or rerun:
		_shuttle_t = 0.0
		_shuttle_leg()

func _shuttle_side() -> int:
	if sel_sid > 0 and GameManager.squads.has(sel_sid):
		var fac: int = int((GameManager.squads[sel_sid] as Dictionary).get("faction", 0))
		return SIDE_PLAYER if fac == Constants.FACTION_PLAYER else SIDE_ENEMY
	return SIDE_PLAYER

func _shuttle_leg() -> void:
	shuttle_legs += 1
	var side: int = _shuttle_side()
	for r in _records:
		if int(r["side"]) != side:
			continue
		var men := _alive_members(int(r["sid"]))
		if men.is_empty():
			continue
		var f: Vector3 = r["front"]
		_shift_squad(men, f * SHUTTLE_DIST * _shuttle_dir, f * _shuttle_dir, shuttle_run)
	_shuttle_dir = -_shuttle_dir

## Перенос строя целиком: каждому бойцу — его точка плюс один вектор
func _shift_squad(men: Array, shift: Vector3, face: Vector3, run: bool) -> void:
	for u in men:
		var uu := u as Unit
		var p: Vector3 = uu.global_position + shift
		uu.command_move(GameManager.land_target(Vector3(p.x, 0.0, p.z)), false, face,
			false, uu.faction == Constants.FACTION_PLAYER, run)

func _shuttle_process(delta: float) -> void:
	if not shuttle_on or get_tree().paused:
		return
	_shuttle_t += delta
	if _shuttle_t >= (SHUTTLE_RUN_SEC if shuttle_run else SHUTTLE_WALK_SEC):
		_shuttle_t = 0.0
		_shuttle_leg()

## ── ПРЕСЕТЫ АРМИЙ ───────────────────────────────────────────────────────────
## Армия стенда Attack-Move из письма: 10 копейщиков, 7 лучников, 3 мечника
## в боевом порядке — копья первой линией, два мечника по её флангам, лучники
## второй линией, мечник в резерве. Орде — та же раскладка её родами.
## [род, отрядов, линия]
const ARMY_HUMAN := [["spearman", 10, 0], ["warrior", 2, 0], ["archer", 7, 1], ["warrior", 1, 2]]
const ARMY_HORDE := [["goblin_spearman", 10, 0], ["goblin_rider", 2, 0], ["goblin_spearman", 5, 1], ["troll", 1, 2]]
const ARMY_GAP := 2.5
const ARMY_LINE_GAP := 6.0
const ARMY_OFFSET := 45.0

func spawn_army(side: int) -> int:
	var fac: int = _faction_of(side)
	var plan: Array = ARMY_HORDE if fac == Constants.FACTION_GOBLIN else ARMY_HUMAN
	var f: Vector3 = Vector3(1.0, 0.0, 0.0) if side == SIDE_PLAYER else Vector3(-1.0, 0.0, 0.0)
	var right := Vector3(-f.z, 0.0, f.x)
	var base: Vector3 = center - f * ARMY_OFFSET
	var lines: Dictionary = {}
	for e in plan:
		var line: int = int(e[2])
		if not lines.has(line):
			lines[line] = []
		for _i in range(int(e[1])):
			(lines[line] as Array).append(String(e[0]))
	var made := 0
	var depth_at := 0.0
	var keys: Array = lines.keys()
	keys.sort()
	for li in keys:
		var kinds: Array = lines[li]
		# Не-основной род первой линии (мечники, всадники) — по флангам
		var mid: Array = []
		var flank: Array = []
		for k in kinds:
			if int(li) == 0 and String(k) != String(kinds[0]):
				flank.append(k)
			else:
				mid.append(k)
		var ordered: Array = []
		var half: int = flank.size() / 2
		for i in range(half):
			ordered.append(flank[i])
		ordered.append_array(mid)
		for i in range(half, flank.size()):
			ordered.append(flank[i])
		var widths: Array = []
		var total := 0.0
		var deepest := 0.0
		for k in ordered:
			var n: int = _default_count(String(k))
			var c: int = _cols(String(k), n)
			var sp: float = _spacing(String(k))
			var w: float = float(c) * sp
			widths.append(w)
			total += w + ARMY_GAP
			deepest = maxf(deepest, float(ceili(float(n) / float(maxi(c, 1)))) * sp)
		total -= ARMY_GAP
		var x: float = -total * 0.5
		for i in range(ordered.size()):
			var w2: float = float(widths[i])
			var at: Vector3 = base + right * (x + w2 * 0.5) - f * depth_at
			at = GameManager.land_target(Vector3(at.x, 0.0, at.z))
			if spawn(String(ordered[i]), side, at, 0, f) > 0:
				made += 1
			x += w2 + ARMY_GAP
		depth_at += deepest + ARMY_LINE_GAP
	_set_status("Армия %s: отрядов %d" % ["игрока" if side == SIDE_PLAYER else "противника", made])
	return made

## ── УПРАВЛЕНИЕ ПРОТИВНИКОМ ──────────────────────────────────────────────────
## Тумблер «Управлять противником»: ЛКМ по чужому бойцу — выбрать его отряд
## (Shift — добавить), ПКМ по земле — идти строем (перенос всей группы одним
## вектором), ПКМ по бойцу игрока — атаковать его отряд, [A] затем ПКМ —
## атака по пути (тот же командир, что у [A] игрока), Esc — снять выбор.
## Тумблер снят — игрок управляется как обычно
var ctl_enemy: bool = false
var ctl_sids: Array = []
var _ctl_amove: bool = false
var ctl_orders: int = 0


func _ctl_select(sids: Array, add: bool) -> void:
	if not add:
		for sid in ctl_sids:
			for u in _alive_members(int(sid)):
				GameManager.set_unit_selected_decal(u as Unit, false)
		ctl_sids.clear()
	for sid in sids:
		if not ctl_sids.has(sid):
			ctl_sids.append(sid)
			for u in _alive_members(int(sid)):
				GameManager.set_unit_selected_decal(u as Unit, true)

## Отряд у точки мира: want_player — игрока, иначе любой чужой; 0 — нет
func _enemy_sid_at(wp: Vector3, want_player: bool) -> int:
	var best := 0
	var bd := 1e9
	for n in GameManager.unit_grid.query_radius(wp, 4.0):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.squad_id <= 0:
			continue
		if (u.faction == Constants.FACTION_PLAYER) != want_player:
			continue
		var gp: Vector3 = u.global_position
		var d: float = Vector2(gp.x - wp.x, gp.z - wp.z).length()
		var reach: float = 3.2 if u.giant_class() else 1.4
		if d <= reach and d < bd:
			bd = d
			best = u.squad_id
	return best

func ctl_order(wp: Vector3, amove: bool) -> void:
	var live: Array = []
	for sid in ctl_sids:
		if not _alive_members(int(sid)).is_empty():
			live.append(int(sid))
	if live.is_empty():
		return
	ctl_orders += 1
	var foe: int = _enemy_sid_at(wp, true)
	if foe > 0 and not amove:
		for sid in live:
			_set_stance_squad(sid, "attack")
			for u in _alive_members(sid):
				var t: Node3D = GameManager.squad_pick_member(foe, (u as Unit).global_position, null)
				if t != null:
					(u as Unit).command_attack(t, true)
		_set_status("Противник: %d отрядов атакуют отряд №%d" % [live.size(), foe])
		return
	# Центр группы — медиана центров отрядов
	var xs: Array = []
	var zs: Array = []
	for sid in live:
		var c: Vector2 = _centre_xz(sid)
		if c != Vector2.INF:
			xs.append(c.x)
			zs.append(c.y)
	if xs.is_empty():
		return
	xs.sort()
	zs.sort()
	var gc := Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))
	var shift := Vector3(wp.x - gc.x, 0.0, wp.z - gc.z)
	var face: Vector3 = shift.normalized() if shift.length_squared() > 1e-4 else Vector3.FORWARD
	var sc = null
	var sm = main.selection_manager
	if amove and sm != null and is_instance_valid(sm) and sm.has_method("squad_commander"):
		sc = sm.squad_commander()
	var reg: Dictionary = {}
	for sid in live:
		if amove:
			_set_stance_squad(sid, "attack")
		_shift_squad(_alive_members(sid), shift, face, false)
		reg[sid] = true
	if amove and sc != null:
		sc._drop_defense(reg)
		sc._register_am(reg, Vector3(wp.x, 0.0, wp.z), false, true)
	_set_status("Противник: %d отрядов — %s" % [live.size(), "атака по пути" if amove else "марш строем"])

## Ввод тумблера (зовёт _unhandled_input первым). true — съедено
func _ctl_input(event: InputEvent) -> bool:
	if not ctl_enemy or _arm_kind != "":
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return false
		if k.keycode == KEY_A:
			_ctl_amove = true
			_set_status("Противник: [A] — ПКМ по точке, атака по пути")
			return true
		if k.keycode == KEY_ESCAPE:
			_ctl_amove = false
			_ctl_select([], false)
			return true
		return false
	var mb := event as InputEventMouseButton
	if mb == null or point_over_ui(mb.position):
		return false
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if not mb.pressed:
			var wp: Vector3 = main._screen_to_world(mb.position)
			var sid: int = _enemy_sid_at(wp, false)
			if sid > 0:
				_ctl_select([sid], mb.shift_pressed)
				select_squad(sid)
			elif not mb.shift_pressed:
				_ctl_select([], false)
		return true
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			ctl_order(main._screen_to_world(mb.position), _ctl_amove)
			_ctl_amove = false
		return true
	return false
