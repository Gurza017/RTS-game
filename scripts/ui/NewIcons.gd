extends RefCounted

## НОВЫЕ ИКОНКИ УЛУЧШЕНИЙ (ТЗ 17.12.2026): набор assets/ui/icons_new (лист
## «вариант 2», 72 значка 128×128 с плиткой). Включает галочка настроек
## «Включить новые иконки» (game_settings.new_icons) при ручке
## perf_config.new_icons; выключено — прежние значки. Подбор — по НАЗВАНИЮ
## улучшения: прежние файлы одни и те же у разных узлов (icon_might.png — у 14)
const _Opt := preload("res://scripts/perf_config.gd")
const _GS := preload("res://scripts/game_settings.gd")
const DIR := "res://assets/ui/icons_new/"

const BY_NAME := {
	"Лесопилка": "sawmill",
	"Вековой лес": "sawmill",
	"Точёные топоры": "sawmill",
	"Лесная артель": "sawmill",
	# Мясо — четыре РАЗНЫХ значка (ТЗ 18.12.2026: «курица» butchery на всех
	# узлах столбца читалась одним и тем же значком)
	"Мясницкий нож": "meat_cleaver",
	"Разделка туши": "meat_steak",
	"Коптильня": "meat_grill",
	"Солонина": "meat_veg",
	"Сытые овцы": "meat_steak",
	"Солеварня": "meat_veg",
	"Крепкие лямки": "baskets",
	"Заплечные корзины": "baskets",
	"Артельный подряд": "workbench",
	"Верстаки Крепости": "workbench",
	"Храповик ворота": "workbench",
	"Осадная мастерская": "workbench",
	"Строительные леса": "workbench",
	"Каменоломня": "quarry",
	"Щебень": "quarry",
	"Клинья и кирки": "quarry",
	"Подъёмный ворот": "quarry",
	"Камнетёсы": "quarry",
	"Торные тропы": "roads",
	"Мощёные дороги": "roads",
	"Сплав по реке": "roads",
	"Каменный тракт": "roads",
	"Промывка породы": "gold_wash",
	"Золотые лотки": "gold_wash",
	"Промывка": "gold_wash",
	"Штольни": "gold_wash",
	"Плавильня": "gold_wash",
	"Глубокие жилы": "gold_wash",
	"Тачки": "wheelbarrow",
	"Крытые повозки": "wheelbarrow",
	"Дубовый лафет": "wheelbarrow",
	"Колёса на оси": "wheelbarrow",
	"Волокуши": "wheelbarrow",
	"Учёт и порядок": "drafting",
	"Чертёжная": "drafting",
	"Королевская академия": "drafting",
	"Мясная ярмарка": "market",
	"Добыча": "trade",
	"Монетный двор": "trade",
	"Снабжение": "storehouse",
	"Щиты": "shield",
	"Щиты расчёта": "shield",
	"Осадный навес": "shield",
	"Точило": "sword_sharp",
	"Точильный круг": "sword_sharp",
	"Двуручная заточка": "sword_sharp",
	"Тяжёлый палаш": "sword_sharp",
	"Меч-бастард": "sword_sharp",
	"Шлемы": "helm",
	"Закалка": "helm",
	"Яростная Атака": "fury",
	"Неистовство": "fury",
	"Наручи": "cuirass",
	"Тяжёлые латы": "cuirass",
	"Латные наплечи": "cuirass",
	"Латы": "cuirass",
	"Хват огня": "fire_sword",
	"Мощь": "battle_axe",
	"Тяжёлый эфес": "battle_axe",
	"Сокрушающий замах": "battle_axe",
	"Палаческий удар": "battle_axe",
	"Рассечение": "flamberge",
	"Рассекающий клинок": "flamberge",
	"Клинок-фламберг": "flamberge",
	"Гранёный клинок": "flamberge",
	"Огненный шар": "fireball",
	"Глиняные горшки": "fireball",
	"Огненный град": "fireball",
	"Последний выживший": "heal",
	"Самохил I": "heal",
	"Абсолютное Целительство": "heal",
	"Второе Дыхание": "heal",
	"Муштра рыцарей": "drill",
	"Муштра копейщиков": "drill",
	"Фехтовальный двор": "drill",
	"Королевский манеж": "drill",
	"Слаженный расчёт": "drill",
	"Устрашение": "intimidate",
	"Трофеи": "medal",
	"Награды за заслуги": "medal",
	"Стальной вихрь": "whirlwind",
	"Мельница": "whirlwind",
	"Вихрь стали": "whirlwind",
	"Осадный опыт": "charge",
	"Натиск плечом": "charge",
	"Навал": "charge",
	"Сокрушительный таран": "charge",
	"Крушитель стен": "charge",
	"Чёрный рыцарь": "great_helm",
	"Готический доспех": "great_helm",
	"Рыцарский доспех": "great_helm",
	"Парные клинки": "dual_blades",
	"Двойной удар": "dual_blades",
	"Кавалерийская рубка": "dual_blades",
	"Кровь берсерка": "war_cry",
	"Боевой клич": "war_cry",
	"Сержант": "veterancy",
	"Ветеранский строй": "veterancy",
	"Ветераны турниров": "veterancy",
	"Стёганка": "chainmail",
	"Кольчуги": "chainmail",
	"Кольчужный ворот": "chainmail",
	"Стёганый поддоспешник": "chainmail",
	"Кольчуга всадника": "chainmail",
	"Фаланга": "phalanx",
	"Длинное древко": "spear_long",
	"Приём копья": "spear_wall",
	"Лёгкий шаг": "boots",
	"Подвижность": "boots",
	"Лёгкая перевязь": "boots",
	"Огненные жала": "steel_tips",
	"Стальные наконечники": "steel_tips",
	"Натиск Фаланги": "wedge",
	"Клин": "wedge",
	"Копьё смерти": "lance",
	"Копья наперевес": "lance",
	"Высокое седло": "lance",
	"Рыцарский удар": "lance",
	"Длинная тетива I": "long_string",
	"Длинная тетива II": "long_string",
	"Быстрая рука I": "quick_hand",
	"Быстрая рука II": "quick_hand",
	"Быстрая рука III": "quick_hand",
	"Выучка замаха": "quick_hand",
	"Тугая тетива": "bow_taut",
	"Залповый огонь": "volley",
	"Зажигательные": "fire_arrows",
	"Снайперский выстрел": "sniper",
	"Частота снайперов": "sniper",
	"Большой лук": "great_bow",
	"Огненный залп": "fire_volley",
	"Бронебойные I": "armor_pierce",
	"Бронебойные II": "armor_pierce",
	"Гроза великанов I": "giant_slayer",
	"Гроза великанов II": "giant_slayer",
	"Школа лучников": "quiver",
	"Мастер-лучник": "legend",
	"Мастер меча": "legend",
	"Стрелы-шипы": "triple_arrows",
	"Расширение Ауры I": "aura",
	"Расширение Ауры II": "aura",
	"Расширение Ауры III": "aura",
	"Расширение Ауры IV": "aura",
	"Концентрированное Благословение": "aura",
	"Глобальный Покров": "aura",
	"Быстрое Снадобье I": "potion",
	"Троичный Поток": "potion",
	"Непрерывный Поток": "potion",
	"Сила Веры": "holy_shield",
	"Опека Строя": "holy_shield",
	"Святой Щит": "holy_shield",
	"Первое Чудо": "resurrect",
	"Опека и Самовоскрешение": "resurrect",
	"Массовое Воскрешение": "resurrect",
	"Дух-Спас": "resurrect",
	"Подковы": "horseshoe",
	"Конюшни": "horseshoe",
	"Стремена": "horseshoe",
	"Конский доспех": "horse_armor",
	"Боевые кони": "horse_armor",
	"Резвые кони": "swift_horses",
	"Окованная рама": "bld_hp",
	"Железные скрепы": "bld_hp",
	"Цитадель": "bld_hp",
	"Тёсаные ядра": "heavy_stones",
	"Связки камней": "heavy_stones",
	"Тяжёлые ядра": "heavy_stones",
	"Стенобитные ядра": "heavy_stones",
	"Гранитные ядра": "heavy_stones",
	"Длинное плечо": "tower_ballista",
	"Противовес": "tower_ballista",
	"Ворот с собачкой": "tower_ballista",
	"Каменная кладка": "stone_walls",
	"Тяжёлые болты": "double_bolt",
	"Двойной заряд": "double_bolt",
	"Бойницы": "loopholes",
	"Бойницы и горящие стрелы": "loopholes",
	"Каменщики": "auto_repair",
	"Ремонтные артели": "auto_repair",
	"Дозорные": "roof_archers",
	"Гарнизон лучников": "roof_archers",
	"Второй отряд лучников": "roof_archers",
	"Огненные стрелы": "tower_fire",
	"Смена караула": "tower_archers",
}
## Вид башни из меню рабочего (TowerTech.KIND_ICONS)
const BY_KIND := {"archers": "tower_archers", "ballista": "tower_ballista"}

static func on() -> bool:
	return _Opt.new_icons and _GS.new_icons()

static func is_new(icon: String) -> bool:
	return icon.begins_with(DIR)

## Значок узла (словарь с "name" и "icon"): новый — по названию, иначе прежний
static func of(node: Dictionary, fallback: String = "") -> String:
	var old: String = String(node.get("icon", fallback))
	if not on():
		return old
	var id: Variant = BY_NAME.get(String(node.get("name", "")))
	return (DIR + String(id) + ".png") if id != null else old

## Значок ветки хозяйства (кнопка склада/загона, очередь, значок над зданием):
## у ветки свой значок, а не прежний общий топор/молот/монеты
const BY_ECO := {"meat": "meat_steak", "wood": "sawmill", "stone": "quarry", "gold": "gold_wash"}
## Оборона построек и башни (ТЗ 18.12.2026): «кладка» вместо щита прогресса
const DEF_ICON := "stone_walls"
const FORT_ICON := "stone_walls"
const BALLISTA_ICON := "tower_ballista"
const _UCfgNI := preload("res://scripts/unit_stats_config.gd")
const _HUDNI := "res://scripts/HUD.gd"

static func path(id: String) -> String:
	return DIR + id + ".png"

static func eco(key: String, old: String) -> String:
	if not on():
		return old
	var id: Variant = BY_ECO.get(key)
	return path(String(id)) if id != null else old

static func def_icon(old: String = "icon_shield.png") -> String:
	return path(DEF_ICON) if on() else old

static func fort_icon(old: String = "icon_shield.png") -> String:
	return path(FORT_ICON) if on() else old

static func ballista_icon(old: String = "icon_crossbow.png") -> String:
	return path(BALLISTA_ICON) if on() else old

## ОДИН ЗНАЧОК УЛУЧШЕНИЯ НА ВСЕ МЕСТА (ТЗ 18.12.2026): кнопка панели, ячейка
## общей очереди здания и значок работ над постройкой спрашивают его здесь.
## kind — род заказа общей очереди ("def", "keep_vet", "eco"), key — ветка
## хозяйства. Ускорение найма — портрет рода войск (его и видно в панели)
static func upg_icon(kind: String, key: String, bld: Node = null) -> String:
	match kind:
		"def":
			return def_icon()
		"fort":
			return fort_icon()
		"ballista":
			return ballista_icon()
		"keep_vet":
			return unit_icon("warrior", bld)
		"eco":
			var d: Dictionary = _UCfgNI.ECO_UPGRADES.get(key, {})
			var uid: String = String(d.get("train", ""))
			if uid != "":
				var up: String = unit_icon(uid, bld)
				if up != "":
					return up
			if BY_ECO.has(key):
				return eco(key, String(d.get("icon", "icon_hammer.png")))
			return of(d, "icon_hammer.png")
	return "icon_hammer.png"

## Портрет рода войск — тот же, что на кнопке найма (HUD.UNIT_ICONS)
static var _unit_icons: Dictionary = {}
static func unit_icon(uid: String, _bld: Node = null) -> String:
	if _unit_icons.is_empty():
		var hud: Script = load(_HUDNI)
		if hud != null:
			var ui: Variant = hud.get_script_constant_map().get("UNIT_ICONS")
			if ui != null:
				_unit_icons = ui
	return String(_unit_icons.get(uid, ""))

static func kind(k: String, old: String) -> String:
	if not on() or not BY_KIND.has(k):
		return old
	return DIR + String(BY_KIND[k]) + ".png"
