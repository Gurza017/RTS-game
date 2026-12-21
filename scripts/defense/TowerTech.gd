extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ОБОРОНА: БАШНИ, БАЛЛИСТА, КРЫШИ (ТЗ 04.12.2026, блоки 2–4)
## ═══════════════════════════════════════════════════════════════════════════
## Все числа пакета и все вопросы «действует ли сейчас» — здесь, в одном месте.
## Каждая прибавка стоит под своей ручкой perf_config; при выключенных ручках
## каждая функция отвечает единицей / нулём / базой, то есть прежней игрой.
##
##   tower_upg3       — ступени до +3 растят и запас, и урон:
##                      укрепление башни (3 ступени) — +урон стрелков крыши;
##                      улучшение баллисты (3 ступени) — +урон болта и +запас башни
##   forge_tower_tab  — вкладка «Башни» в кузнице (узлы tower_1a … tower_3c)
##   roof_auto_seat   — свободные лучники сами садятся на крышу своей башни
##                      (TowerDirector)
##   tower_grow       — башня растёт на рисунке с каждой ступенью укрепления
##
## Броня, «Зазубренные пики» и пробитие НЕ трогаются: урон крыши растёт
## множителем ДО брони цели (тем же путём, что и GARRISON_DAMAGE_MULT), болт —
## долей запаса (take_frac_damage, мимо брони, как и было).
const _Opt := preload("res://scripts/perf_config.gd")

# ── Ступени (tower_upg3) ──────────────────────────────────────────────────
## Урон стрелков с крыши башни за ступень укрепления (+15 % / ступень → +45 %)
const FORT_ROOF_DMG_PER_LVL := 0.15
## Ступень баллисты: доля запаса крупной цели за болт (+0.06 / ступень)
const BAL_GIANT_FRAC_PER_LVL := 0.06
## Ступень баллисты: +1 пехотинец в линии болта за ступень
const BAL_INFANTRY_PER_LVL := 1
## Ступень баллисты: +8 % запаса башни (доля базы) за ступень
const BAL_HP_PER_LVL := 0.08

# ── Вкладка «Башни» (forge_tower_tab) ─────────────────────────────────────
## tower_1a «Каменная кладка» и tower_3c «Цитадель»: запас башен +15 % базы каждая
const RES_HP_PCT := 0.15
## tower_1b «Тяжёлые болты»: болт как ступень баллисты (+1 ступень урона)
## tower_1c «Бойницы»: урон стрелков крыши башен и крепости +10 %
const RES_ROOF_DMG := 0.10
## tower_2a «Каменщики при башне»: авторемонт, доля запаса в секунду после паузы
const REPAIR_FRAC_SEC := 0.004
const REPAIR_QUIET_SEC := 8.0
## tower_2b «Ворот с собачкой»: перезарядка баллисты −15 %
const RES_RELOAD_MULT := 0.85
## tower_2c «Дозорные»: дальность огня крыши башен и крепости +10 %
const RES_ROOF_RANGE := 0.10
## tower_3a «Огненные стрелы»: урон стрелков крыши +25 %. Множитель по постройкам
## ×1.5 снят (ТЗ 19.12.2026, fire_no_bld_mult); число оставлено для A/B
const FIRE_DMG := 0.25
const FIRE_BLD_MULT := 1.5
## tower_3b «Двойной заряд»: второй болт во вторую цель не ближе 3 м от первой
const TWIN_MIN_SEP := 3.0

# ── Рост башни (tower_grow) ───────────────────────────────────────────────
const GROW_PER_LVL := 0.06
const GROW_MAX := 1.2

## Изучен ли узел вкладки «Башни» у стороны (вкладка выключена — нет)
static func has(fac: int, cell: String) -> bool:
	if not _Opt.forge_tower_tab:
		return false
	return GameManager.is_researched(fac, "tower_" + cell)

static func _is_tower(host: Node) -> bool:
	return host != null and String(host.get("building_id")) == "tower"

## Множитель урона стрелков крыши (к GARRISON_DAMAGE_MULT); target — цель выстрела
static func roof_damage_mult(host: Node, target: Node = null) -> float:
	var m: float = 1.0
	if _Opt.tower_upg3 and _is_tower(host):
		m += FORT_ROOF_DMG_PER_LVL * float(int(host.get("fort_level")))
	if _Opt.forge_tower_tab:
		var fac: int = int(host.get("faction"))
		if has(fac, "1c"):
			m += RES_ROOF_DMG
		if has(fac, "3a"):
			m += FIRE_DMG
			if target != null and target is Building and not _Opt.fire_no_bld_mult:
				m *= FIRE_BLD_MULT
	if _Opt.roof_upgrade and host.get("def_level") != null:
		m += def_sum(host, "dmg")
	return m

## Множитель дальности огня крыши (к GARRISON_RANGE_MULT)
static func roof_range_mult(host: Node) -> float:
	var k: float = 1.0
	if _Opt.forge_tower_tab and has(int(host.get("faction")), "2c"):
		k += RES_ROOF_RANGE
	if _Opt.roof_upgrade and host.get("def_level") != null:
		k += def_sum(host, "range")
	return k

## Огненные стрелы у этой крыши
static func fire_arrows(host: Node) -> bool:
	if host == null:
		return false
	if has(int(host.get("faction")), "3a"):
		return true
	return _Opt.roof_upgrade and host.get("def_level") != null and def_fire(host)

## Ступень урона болта: ступень баллисты (tower_upg3) + «Тяжёлые болты»
static func bolt_level(tower: Node) -> int:
	var lv: int = 0
	if tower == null:
		return 0
	if _Opt.tower_upg3:
		lv += int(tower.get("ballista_level"))
	if has(int(tower.get("faction")), "1b"):
		lv += 1
	return lv

static func bolt_giant_frac(tower: Node, base: float) -> float:
	return minf(base + BAL_GIANT_FRAC_PER_LVL * float(bolt_level(tower)), 0.9)

static func bolt_infantry_cap(tower: Node, base: int) -> int:
	if base <= 0:
		return base
	return base + BAL_INFANTRY_PER_LVL * bolt_level(tower)

static func reload_mult(tower: Node) -> float:
	return RES_RELOAD_MULT if tower != null and has(int(tower.get("faction")), "2b") else 1.0

static func twin_shot(tower: Node) -> bool:
	if tower == null:
		return false
	if has(int(tower.get("faction")), "3b"):
		return true
	# Единая кнопка улучшения башни: третья ступень баллисты бьёт по двум целям
	return _Opt.tower_one_upgrade and int(tower.get("ballista_level")) >= 3

## Прибавка к запасу башни сверх базы, доля базы (ступень баллисты + узлы кузницы)
static func tower_hp_frac(tower: Node) -> float:
	var f: float = 0.0
	if _Opt.tower_upg3:
		f += BAL_HP_PER_LVL * float(int(tower.get("ballista_level")))
	var fac: int = int(tower.get("faction"))
	if has(fac, "1a"):
		f += RES_HP_PCT
	if has(fac, "3c"):
		f += RES_HP_PCT
	return f

static func auto_repair(b: Node) -> bool:
	return _is_tower(b) and has(int(b.get("faction")), "2a")

## Масштаб рисунка башни по ступени укрепления (tower_grow)
static func grow_scale(tower: Node) -> float:
	if not _Opt.tower_grow or tower == null:
		return 1.0
	var lv: int = int(tower.get("fort_level"))
	if has(int(tower.get("faction")), "3c"):
		lv += 1
	return minf(1.0 + GROW_PER_LVL * float(lv), GROW_MAX)

# ── Две башни в меню рабочего (ТЗ 07.12.2026, ручка tower_two_kinds) ──────
## «Башня лучников» встаёт сразу с KIND_ARCHERS_N лучниками на площадке,
## «Башня с баллистой» — сразу с баллистой. Постройка одна и та же ("tower"):
## вид едет меткой стройплощадки и применяется в момент достройки
## (Tower.apply_tower_kind). Надбавка к цене башни: доля цены отряда лучников
## по числу стрелков либо цена установки баллисты
const KIND_ARCHERS := "archers"
const KIND_BALLISTA := "ballista"
const KINDS := [KIND_ARCHERS, KIND_BALLISTA]
const KIND_ARCHERS_N := 10
const KIND_NAMES := {"archers": "Башня лучников", "ballista": "Башня с баллистой"}
const KIND_ICONS := {"archers": "icon_bow.png", "ballista": "icon_crossbow.png"}
const _UCfgK := preload("res://scripts/unit_stats_config.gd")

static func kind_extra_cost(kind: String) -> Dictionary:
	var src: Dictionary = {}
	var k: float = 1.0
	if kind == KIND_ARCHERS:
		src = _UCfgK.train_cfg("archery", "archer")
		k = float(KIND_ARCHERS_N) / maxf(float(src.get("squad", KIND_ARCHERS_N)), 1.0)
	elif kind == KIND_BALLISTA:
		src = _UCfgK.BALLISTA_COST
	var out: Dictionary = {}
	for pair in [["cost_wood", Constants.RESOURCE_WOOD], ["cost_stone", Constants.RESOURCE_STONE],
			["cost_gold", Constants.RESOURCE_GOLD], ["cost_food", Constants.RESOURCE_FOOD]]:
		var v: float = float(src.get(pair[0], 0.0)) * k
		if v > 0.0:
			out[pair[1]] = float(round(v))
	return out

## Цена башни вида kind: цена башни + надбавка
static func kind_cost(base: Dictionary, kind: String) -> Dictionary:
	var out: Dictionary = base.duplicate()
	var extra: Dictionary = kind_extra_cost(kind)
	for r in extra:
		out[r] = float(out.get(r, 0.0)) + float(extra[r])
	return out

# ── УЛУЧШЕНИЕ ОБОРОНЫ КРЕПОСТИ И БАРАКОВ (ТЗ 07.12.2026 вечер, ручка roof_upgrade) ──
## Вместо ручной посадки лучников — кнопка улучшения на три ступени. Ступень:
##   squads — отрядов лучников на крыше ВСЕГО после ступени (свои, не выпускаются);
##   hp_add — прибавка запаса, доля БАЗОВОГО max_hp; grow — рост рисунка (к масштабу);
##   dmg / range — прибавка урона и дальности стрелков крыши (доли, копятся);
##   heal — мест «Лечения» после ступени (крепость); fire — горящие стрелы
const DEF_LEVELS := {
	"castle": [
		{"name": "Гарнизон лучников", "cost_wood": 800.0, "cost_stone": 600.0, "cost_gold": 400.0,
			"time": 45.0, "squads": 1, "hp_add": 0.10, "grow": 0.04, "heal": 6},
		{"name": "Второй отряд лучников", "cost_wood": 1100.0, "cost_stone": 900.0, "cost_gold": 700.0,
			"time": 60.0, "squads": 2, "hp_add": 0.10, "grow": 0.04, "heal": 8},
		{"name": "Бойницы и горящие стрелы", "cost_wood": 1500.0, "cost_stone": 1300.0, "cost_gold": 1100.0,
			"time": 75.0, "squads": 2, "hp_add": 0.20, "grow": 0.04, "heal": 10,
			"dmg": 0.25, "range": 0.12, "fire": true},
	],
	"barracks": [
		{"name": "Стрелки на крыше", "cost_wood": 500.0, "cost_stone": 300.0, "cost_gold": 250.0,
			"time": 30.0, "squads": 1, "hp_add": 0.15, "grow": 0.05},
		{"name": "Усиленные стены", "cost_wood": 600.0, "cost_stone": 450.0, "cost_gold": 300.0,
			"time": 40.0, "squads": 1, "hp_add": 0.20, "grow": 0.05, "dmg": 0.12, "range": 0.06},
		{"name": "Бойницы", "cost_wood": 800.0, "cost_stone": 600.0, "cost_gold": 450.0,
			"time": 50.0, "squads": 1, "hp_add": 0.25, "grow": 0.05, "dmg": 0.13, "range": 0.06},
	],
}
## Мест «Лечения» у крепости без улучшений
const HEAL_SLOTS_BASE := 4
## Стрелков в своём отряде крыши (он же потолок восстановления павших)
const ROOF_MEN := {"castle": 20, "barracks": 15, "tower": 10}
## Через сколько секунд после гибели ВСЕГО отряда крыши встаёт новая смена
## (ROOF_RESPAWN_MEN человек; дальше доукомплектование — обычным темпом гарнизона)
const ROOF_RESPAWN_SEC := 40.0
const ROOF_RESPAWN_MEN := 3
## Восстановление павших на крыше: секунд на одного (tower_4c — вдвое быстрее)
const ROOF_REVIVE_SEC := 6.0
## ИИ покупает ступень, когда на складе не меньше цены × запас, раз в столько секунд
const AI_UPG_EVERY_SEC := 20.0
const AI_UPG_RESERVE := 2.5

static func def_levels(bid: String) -> Array:
	if not _Opt.roof_upgrade:
		return []
	return DEF_LEVELS.get(bid, [])

## Свои стрелки на крыше вместо ручной посадки: крепость, бараки, башня
static func roof_owned(host: Node) -> bool:
	return _Opt.roof_upgrade and host != null and ROOF_MEN.has(String(host.get("building_id")))

static func roof_men(bid: String) -> int:
	return int(ROOF_MEN.get(bid, 10))

## Сумма поля key по купленным ступеням обороны постройки
static func def_sum(host: Node, key: String) -> float:
	var lv: Array = def_levels(String(host.get("building_id")))
	var n: int = mini(int(host.get("def_level")), lv.size()) if not lv.is_empty() else 0
	var s: float = 0.0
	for i in range(n):
		s += float((lv[i] as Dictionary).get(key, 0.0))
	return s

## Отрядов лучников на крыше по ступени (−1 — постройка без улучшения обороны)
static func def_roof_squads(host: Node) -> int:
	var lv: Array = def_levels(String(host.get("building_id")))
	if lv.is_empty():
		return -1
	var n: int = mini(int(host.get("def_level")), lv.size())
	return int((lv[n - 1] as Dictionary).get("squads", 0)) if n > 0 else 0

## Мест «Лечения» крепости по ступени (−1 — как прежде)
static func def_heal_slots(host: Node) -> int:
	var lv: Array = def_levels(String(host.get("building_id")))
	if lv.is_empty() or String(host.get("building_id")) != "castle":
		return -1
	var n: int = mini(int(host.get("def_level")), lv.size())
	return int((lv[n - 1] as Dictionary).get("heal", HEAL_SLOTS_BASE)) if n > 0 else HEAL_SLOTS_BASE

static func def_fire(host: Node) -> bool:
	var lv: Array = def_levels(String(host.get("building_id")))
	var n: int = mini(int(host.get("def_level")), lv.size()) if not lv.is_empty() else 0
	for i in range(n):
		if bool((lv[i] as Dictionary).get("fire", false)):
			return true
	return false

static func roof_revive_sec(host: Node) -> float:
	return ROOF_REVIVE_SEC * (0.5 if has(int(host.get("faction")), "4c") else 1.0)

# ── АВТОРЕМОНТ ВСЕХ ПОСТРОЕК (ТЗ 07.12.2026 вечер, п. 10, ручка bld_auto_repair) ──
## Любая постройка стороны людей медленно чинится сама, если REPAIR_QUIET_SEC
## без урона. Темп — доля запаса в секунду: база, затем узлы вкладки «Башни»
## 2a «Каменщики» и 4a «Ремонтные артели»; 4b «Строительные леса» вдвое
## сокращает паузу после урона. У башен с «Каменщиками» остаётся прежний темп
## REPAIR_FRAC_SEC, если он выше общего
const REPAIR_ALL_BASE := 0.0006
const REPAIR_ALL_2A := 0.0015
const REPAIR_ALL_4A := 0.0030
static func repair_frac_sec(b: Node) -> float:
	var fac: int = int(b.get("faction"))
	var f: float = 0.0
	if _Opt.bld_auto_repair:
		f = REPAIR_ALL_BASE
		if has(fac, "2a"):
			f = REPAIR_ALL_2A
		if has(fac, "4a"):
			f = REPAIR_ALL_4A
	if auto_repair(b):
		f = maxf(f, REPAIR_FRAC_SEC * (1.5 if has(fac, "4a") else 1.0))
	return f

static func repair_quiet_sec(b: Node) -> float:
	return REPAIR_QUIET_SEC * (0.5 if has(int(b.get("faction")), "4b") else 1.0)
