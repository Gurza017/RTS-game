extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## СОХРАНЕНИЕ И ЗАГРУЗКА ПАРТИИ
## ═══════════════════════════════════════════════════════════════════════════
## Файл намеренно без class_name и без автозагрузки: подключается через preload
## (const _Save := preload("res://scripts/SaveLoadManager.gd")), всё внутри —
## статическое. Автозагрузка тут ничего не дала бы: у подсистемы нет своего
## состояния между вызовами, она целиком «снять слепок — записать — вернуть».
##
## ── ГЛАВНОЕ РЕШЕНИЕ: МИР НЕ СОХРАНЯЕТСЯ, ОН ПЕРЕСЕВАЕТСЯ ───────────────────
## Карта — рельеф, лес, кусты, вода, облака, россыпи руды — строится ГЕНЕРАТОРОМ
## по случайным числам (Main._ready → _setup_terrain, Main.start_game →
## _spawn_resource_nodes). Тысячи деревьев и камней в файле сохранения весили бы
## больше всей остальной партии вместе взятой, а читались бы дольше, чем
## генерируются.
##
## Поэтому сохраняется ЗЕРНО (Main.world_seed), а мир пересевается из него —
## тот же seed даёт ту же карту до последнего куста. Это же и есть ответ на
## вопрос «безопасно ли к изменениям версий»: если генератор карты в новой
## версии изменится, старое сохранение даст ДРУГУЮ карту, и это надо ловить, а
## не молча грузить. Для того в заголовке и лежит WORLD_GEN_VERSION — её
## поднимает тот, кто правит генератор.
##
## ── ЧТО ИМЕННО ЛОЖИТСЯ В ФАЙЛ ──────────────────────────────────────────────
##   • зерно мира, расы и цвета сторон, сложность, время партии;
##   • склад каждой фракции (четыре числа);
##   • изученное в кузнице и накопленные бонусы фракций;
##   • постройки: тип, сторона, точка, запас жизни;
##   • отряды: род войск, ранг, счёт убийств, невыбранные награды, СПИСОК уже
##     выбранных наград и докупленные способности;
##   • бойцы: род войск, сторона, отряд, точка, текущий запас жизни.
##
## ── ЧТО НЕ ЛОЖИТСЯ И ПОЧЕМУ ────────────────────────────────────────────────
## Всё, что живёт секунды и восстанавливается само:
##   • стрелы в полёте и воткнувшиеся, тела павших, вмятины строя;
##   • туман войны (разведка восстановится за первый же обход);
##   • незавершённые стройплощадки и незаконченные заказы найма — их
##     сохранение потребовало бы хранить ещё и уплаченную цену, чтобы отмена
##     возвращала ровно списанное (см. Building.queue_unit), а выигрыш нулевой:
##     игрок закажет заново;
##   • приказы и цели: после загрузки войско СТОИТ. Это осознанно — приказ
##     ссылается на конкретный узел цели, а узлы после загрузки другие, и
##     восстановленная ссылка указывала бы в пустоту.
##
## ── ФОРМАТ ─────────────────────────────────────────────────────────────────
## Бинарный, через FileAccess. Заголовок: магия + версия формата + версия
## генератора мира, дальше ОДИН store_var со словарём состояния.
##
## ПОЧЕМУ НЕ JSON. Бойцов на карте до шести тысяч, и в JSON каждый — это
## отдельный объект с именами полей: файл на десятки мегабайт и разбор в
## секунды. Здесь бойцы лежат КОЛОНКАМИ (PackedInt32Array / PackedFloat32Array)
## — ровно так же, как в ядре армии, — и store_var кладёт их одним блоком
## памяти. Шесть тысяч бойцов это 6000×(4+4+4+12+4) байт ≈ 170 КБ.
##
## ПОЧЕМУ ЭТО ВСЁ РАВНО БЕЗОПАСНО К ВЕРСИЯМ. Словарь состояния читается ТОЛЬКО
## по именам ключей и всегда с умолчанием (см. _get). Добавили поле — старые
## сохранения читаются, новое берётся из умолчания. Переименовали или сменили
## смысл — поднимается FORMAT_VERSION, и старый файл честно отклоняется с
## внятным сообщением вместо тихой порчи партии.

const _UCfg  := preload("res://scripts/unit_stats_config.gd")
const _OptSave := preload("res://scripts/perf_config.gd")
## Игра без монаха (ТЗ 09.11.2026): монахи из файла не восстанавливаются
const _GSSave := preload("res://scripts/game_settings.gd")
const _ArmyHistS := preload("res://scripts/ui/ArmyHistory.gd")
const _Diff  := preload("res://scripts/game_difficulty_config.gd")

## Магия файла: «TTSS» (Ten Thousand Spearmen Save). Первое, что читается, и
## первое, что отсеивает чужой файл, подсунутый вместо сохранения
const MAGIC := 0x54545353

## ВЕРСИЯ ФОРМАТА. Поднимается, когда меняется СМЫСЛ уже существующих полей.
## Добавление нового поля версию НЕ поднимает — оно читается с умолчанием
const FORMAT_VERSION := 1

## ВЕРСИЯ ГЕНЕРАТОРА МИРА. Поднимает тот, кто правит генерацию карты в Main:
## рельеф, лес, кусты, воду, россыпи руды, места баз. Если она не совпадает,
## зерно даст ДРУГУЮ карту — постройки и войска встанут посреди леса и воды,
## поэтому такое сохранение отклоняется, а не грузится «как получится»
## 2 — по краям рудных гряд теперь растут кусты (Main._scatter_cluster_bushes).
## Сама расстановка руды не изменилась, но кусты берут числа из ТОГО ЖЕ
## генератора случайных, что и всё остальное: поток сдвинулся, и одно зерно
## даёт другой лес и другое озеро. Старое сохранение легло бы постройками на
## чужой рельеф, поэтому версия поднята и такие файлы честно отклоняются
## 3 — вариант рисунка куска руды выбирается по классу прямо при спавне кучи
## (Main.ORE_VARIANT_POOLS): на каждый кусок добавился вызов randi(), поток
## генератора сдвинулся — то же зерно даёт другой лес и другое озеро
## 4 (10.09.2026): плато, река в низине, ничейные рудники с резервом площадок,
## кусты на плато — то же зерно даёт другой мир
## 4 → 5 (спринт 13): в генерацию мира добавлен рассев декораций Deco 01-18
## (Main._scatter_deco). Сама расстановка леса и руды не менялась, но
## декорации берут числа из ТОГО ЖЕ генератора случайных — поток сдвинулся, и
## одно зерно даёт другой лес. Старое сохранение легло бы постройками на
## чужой рельеф (та же причина, что у версий 2 и 3)
## 6 (спринт 18): площадка второго пня у ИИ резервируется от леса — лес
## сеется иначе, то же зерно даёт другую карту
const WORLD_GEN_VERSION := 8   # 14.09.2026: ИИ на левом берегу, пни и рудники переставлены

## Сколько слотов сохранения показывает интерфейс
const SLOT_COUNT := 3

## ── АВТОСОХРАНЕНИЕ — СЛОТ 0, ОДИН ФАЙЛ (ТЗ 13.10.2026, письмо 7) ──────────
## Слот 0 — выделенный файл автосохранения; он перезаписывается по кругу, и
## диск не засоряется. Пишет его scripts/Autosave.gd: слепок снимается на
## главном потоке, кодирование и запись идут в фоновом (encode_state +
## write_bytes), файл кладётся через временный и переименование — обрыв
## посреди записи не портит прежнее автосохранение
const AUTOSAVE_SLOT := 0

## ── СТЕНДЫ НЕ ТРОГАЮТ СОХРАНЕНИЯ ИГРОКА (ТЗ 24.10.2026, блок 6) ──────────
## user:// у стенда и у игры ОДИН и тот же каталог. qa_autosave начинал с
## «чистого листа» — удалял autosave.tts владельца и клал свой, снятый со
## стендовой сцены; qa_difficulty писал и стирал слот 3. Отсюда «чужое»
## автосохранение в списке и пропавшие слоты. Сцена или зонд из res://qa_*
## в командной строке — значит, это стенд, и его файлы живут в user://qa_saves/
static var SAVE_DIR: String = _save_dir()
static var AUTOSAVE_PATH: String = SAVE_DIR + "autosave.tts"

static func _save_dir() -> String:
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://qa_"):
			DirAccess.make_dir_recursive_absolute(
				ProjectSettings.globalize_path("user://qa_saves/"))
			return "user://qa_saves/"
	return "user://"

## Путь к файлу слота. user:// — единственное место, куда игра вправе писать:
## каталог игры в экспорте может лежать в Program Files и быть только для чтения
static func slot_path(slot: int) -> String:
	if slot <= AUTOSAVE_SLOT:
		return AUTOSAVE_PATH
	return SAVE_DIR + "save_%d.tts" % maxi(slot, 1)

## ── СОХРАНЕНИЙ СКОЛЬКО УГОДНО (ТЗ 21.11.2026, п. 10) ──────────────────────
## Номера ручных сохранений (save_N.tts, N ≥ 1) в каталоге, свежие первыми.
## DirAccess здесь законен: user:// — каталог игрока, а не ассеты экспорта
static func list_saves() -> Array:
	var out: Array = []
	var d := DirAccess.open(SAVE_DIR)
	if d == null:
		return out
	for fn in d.get_files():
		var s: String = String(fn)
		if s.begins_with("save_") and s.ends_with(".tts"):
			var mid: String = s.substr(5, s.length() - 9)
			if mid.is_valid_int() and int(mid) >= 1:
				out.append(int(mid))
	var mt: Dictionary = {}
	for n in out:
		mt[n] = FileAccess.get_modified_time(slot_path(int(n)))
	out.sort_custom(func(a, b):
		return int(mt[a]) > int(mt[b]) or (int(mt[a]) == int(mt[b]) and int(a) > int(b)))
	return out

## Номер для нового сохранения — следующий за наибольшим
static func new_slot() -> int:
	var hi: int = 0
	for n in list_saves():
		hi = maxi(hi, int(n))
	return hi + 1

## Подписи по (путь → [время изменения, длина, подпись]): список читает файлы
## один раз, а не на каждое открытие меню
static var _label_cache: Dictionary = {}

# ═════════════════════════════════════════════════════════════════════════════
# СНЯТЬ СЛЕПОК
# ═════════════════════════════════════════════════════════════════════════════
## Слепок ЖИВОЙ партии. Ничего не пишет на диск и ничего не меняет в игре:
## отделено намеренно, потому что этим же слепком пользуется стенд, сверяя
## состояние до и после загрузки без единого обращения к файловой системе
static func capture(main: Node) -> Dictionary:
	var state: Dictionary = {
		"meta": _capture_meta(main),
		"resources": _capture_resources(),
		"research": _capture_research(),
		"eco": GameManager.eco_levels.duplicate(true),
		"eco_research": GameManager.eco_research.duplicate(true),
		"keep_vet": _capture_keep_vet(),
		"keep_vet_research": _capture_keep_vet_research(),
		"squads": _capture_squads(),
		"buildings": _capture_buildings(main),
	}
	# Недострои и выработка жил (ТЗ 02.11.2026): ДО бойцов — рабочие ссылаются
	# на стройки номером в этом списке
	state["sites"] = _capture_sites(main)
	state["res_nodes"] = _capture_res_nodes(main)
	# Бойцы идут ПОСЛЕ отрядов: колонка squad ссылается на номера, которые
	# отряды уже перечислили, и порядок делает файл читаемым глазами
	state["units"] = _capture_units(main)
	# Копилка опыта армии и реликвии (ТЗ 10.10.2026): несомая — номером
	# отряда носителя, лежащая — точкой; ПОСЛЕ бойцов, по sid_map
	state["relics"] = GameManager.relic_mgr().capture()
	# История численности армий — график окна дома (ТЗ 13.11.2026)
	var ah: Node = _ArmyHistS.of_main(main)
	if ah != null:
		state["army_history"] = ah.call("capture")
	# Тела павших (ТЗ 16.11.2026): колонками, см. CorpseRenderer.capture
	state["corpses"] = GameManager.corpses.capture()
	return state

static func _capture_meta(main: Node) -> Dictionary:
	var m: Dictionary = _capture_meta_base(main)
	# Состав лобби (ТЗ 05.12.2026): стороны слотов 3–4 и команды едут в слепке —
	# загрузка заводит те же фракции до посадки мира (configure_lobby_sides)
	if _OptSave.lobby_slots:
		m["lobby"] = preload("res://scripts/lobby/LobbySetup.gd").snapshot()
		m["horde"] = preload("res://scripts/lobby/LobbySetup.gd").horde
		m["horde_waves"] = preload("res://scripts/game_difficulty_config.gd").horde_waves()
	# Своя карта (редактор карт, ТЗ 08.12.2026) едет в слепке ЦЕЛИКОМ: сейв и
	# сетевое приветствие самодостаточны, файл карты у читателя не нужен.
	# Состояние пойм (залита/сухая) — в ней же (FloodControl.apply)
	var cm = preload("res://scripts/map/CustomMap.gd")
	if _OptSave.map_editor and cm.on:
		m["custom_map"] = cm.data
	# Печати крепости (задел под уникальный ресурс цитадели, ТЗ 22.12.2026)
	if not GameManager.fort_seals.is_empty():
		m["fort_seals"] = GameManager.fort_seals.duplicate()
	return m

static func _capture_meta_base(main: Node) -> Dictionary:
	return {
		"format": FORMAT_VERSION,
		"world_gen": WORLD_GEN_VERSION,
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"world_seed": int(main.world_seed) if main != null else 0,
		# Масштаб карты (ручка coop_map_scale): мир пересевается с тем же размером
		"map_scale": float(main.map_scale) if main != null else 1.0,
		"difficulty": _Diff.current(),
		"player_faction": GameManager.player_faction_name,
		"ai_faction": GameManager.ai_faction_name,
		"player_color": GameManager.player_color,
		"ai_color": GameManager.ai_color,
		# Часы партии нужны орде: её расписание (спячка, волны) считается от
		# начала матча, и без этого числа загруженная на сороковой минуте
		# партия начиналась бы с проснувшейся ордой заново
		"clock": float(main.game_clock()),
		# Подкрепление ИИ одноразовое (ТЗ 19.09.2026-3): после загрузки не
		# должно прийти второй раз
		"ai_reinforced": bool(main.enemy_ai.reinforced) \
			if (main.enemy_ai != null and is_instance_valid(main.enemy_ai)) else false,
		# Свинобосс пал — после загрузки орда нового не нанимает
		"pig_boss_fallen": bool(GameManager.pig_boss_fallen),
		"build_unlock": int(GameManager.build_unlock.get(Constants.FACTION_PLAYER, 0)),
		# ── ФАЗЫ ПАРТИИ (ТЗ 03.11.2026: «загруженная поздняя партия снова в
		# мире») ─────────────────────────────────────────────────────────────
		# Кроме _game_clock у партии ещё три своих счётчика, и все стартовали с
		# нуля: видимые часы (_match_clock — табло, потолок орды), таймер мира
		# красного ИИ и собственные часы орды (волны, мирная фаза)
		"match_clock": float(main.get("_match_clock")) if main != null else 0.0,
		"phases": _capture_phases(main),
	}

static func _capture_phases(main: Node) -> Dictionary:
	var out: Dictionary = {}
	if main == null:
		return out
	# Память условия победы (ТЗ 17.12.2026): «постройки у стороны были» и «крепость
	# стояла» жили только в сцене — загруженная партия с уже разбитым красным
	# ждала победы 300 с (AI_WIPED_GRACE_SEC) либо не получала её вовсе
	out["had_red"] = bool(main.get("_red_had_buildings"))
	out["had_gob"] = bool(main.get("_gob_had_buildings"))
	out["ai_castle"] = bool(main.get("_ai_castle_placed"))
	out["red_shown"] = bool(main.get("red_defeat_shown"))
	var ai = main.get("enemy_ai")
	if ai != null and is_instance_valid(ai):
		out["ai_peace_timer"] = float(ai.get("_peace_timer"))
		out["ai_peace_over"] = bool(ai.get("_peace_over"))
		# Сценарий красного и его часы (ТЗ 13.11.2026): ворота сценария
		# (экономика до 15-й минуты, час штурма) идут по часам ИИ
		var sc = ai.get("scn")
		if sc != null:
			out["ai_scenario"] = String(sc.name)
		out["ai_clock"] = float(ai.get("clock"))
	var gai = main.get("goblin_ai")
	if gai != null and is_instance_valid(gai):
		out["gob_clock"] = float(gai.get("clock"))
		out["gob_war_declared"] = GameManager.goblin_war_declared
		out["gob_phase"] = String(gai.get("phase"))
		out["gob_last_launch"] = float(gai.get("_last_launch_clock"))
		out["gob_wave_seq"] = int(gai.get("_wave_seq"))
	# ИИ сторон слотов 3–4 и флаги выбывания команд (ТЗ 09.12.2026, ручка save_jobs)
	if _OptSave.save_jobs:
		var ex: Dictionary = {}
		var eai: Variant = main.get("extra_ai")
		if eai is Dictionary:
			for f in (eai as Dictionary):
				var a = (eai as Dictionary)[f]
				if a == null or not is_instance_valid(a):
					continue
				var row: Dictionary = {"peace_timer": float(a.get("_peace_timer")), "peace_over": bool(a.get("_peace_over")),
					"clock": float(a.get("clock")), "reinforced": bool(a.get("reinforced"))}
				if a.get("scn") != null:
					row["scenario"] = String(a.get("scn").name)
				ex[int(f)] = row
		out["extra_ai"] = ex
		if main.get("sides_out") is Dictionary:
			out["sides_out"] = (main.get("sides_out") as Dictionary).keys()
			out["sides_had_castle"] = (main.get("_side_had_castle") as Dictionary).keys()
	return out

## Обратное к _capture_phases; старый файл без ключей — фазы выводятся из
## часов партии (иначе после загрузки поздняя партия снова «в мире»)
static func _restore_phases(main: Node, meta: Dictionary) -> void:
	var ph: Dictionary = meta.get("phases", {})
	var clk: float = float(meta.get("clock", 0.0))
	if main.get("_match_clock") != null:
		main.set("_match_clock", float(meta.get("match_clock", clk)))
	if main.get("_red_had_buildings") != null:
		# Старый файл без ключей: партия старше срока «ИИ без крепости» — постройки
		# у сторон заведомо были (обе закладываются в первые минуты)
		var old_enough: bool = float(meta.get("match_clock", clk)) >= 300.0
		if bool(ph.get("had_red", old_enough)):
			main.set("_red_had_buildings", true)
		if bool(ph.get("had_gob", old_enough)):
			main.set("_gob_had_buildings", true)
		if bool(ph.get("ai_castle", old_enough)):
			main.set("_ai_castle_placed", true)
		# Окно «красный разбит» второй раз не показывается: в старом файле без
		# ключа — если построек красного в слепке уже нет
		var red_gone: bool = true
		for rb in main.get_tree().get_nodes_in_group("enemy_buildings"):
			if is_instance_valid(rb) and rb is Building and not (rb as Building).is_dead():
				red_gone = false
				break
		if bool(ph.get("red_shown", old_enough and red_gone)):
			main.set("red_defeat_shown", true)
	var ai = main.get("enemy_ai")
	if ai != null and is_instance_valid(ai):
		var pt: float = float(ph.get("ai_peace_timer", clk))
		ai.set("_peace_timer", pt)
		var over: bool = bool(ph.get("ai_peace_over", pt >= _Diff.ai_peace_seconds()))
		ai.set("_peace_over", over or _Diff.ai_peace_seconds() <= 0.0)
		var sc = ai.get("scn")
		if sc != null:
			# Сценарий переживает загрузку; старый файл без ключа — тот, что
			# выбран сейчас (зерно то же), без повторного стартового буста
			if ph.has("ai_scenario"):
				sc.force(String(ph["ai_scenario"]))
			else:
				sc.boost_done = true
			print(sc.log_line())
		if ph.has("ai_clock"):
			ai.set("clock", maxf(float(ai.get("clock")), float(ph["ai_clock"])))
	var gai = main.get("goblin_ai")
	if gai != null and is_instance_valid(gai):
		gai.set("clock", maxf(float(gai.get("clock")), float(ph.get("gob_clock", clk))))
		GameManager.goblin_war_declared = bool(ph.get("gob_war_declared", false))
		var gp: String = String(ph.get("gob_phase", ""))
		if gp != "":
			gai.set("phase", gp)
		if ph.has("gob_last_launch"):
			gai.set("_last_launch_clock", float(ph["gob_last_launch"]))
		if ph.has("gob_wave_seq"):
			gai.set("_wave_seq", int(ph["gob_wave_seq"]))
	if _OptSave.save_jobs:
		var ex: Dictionary = ph.get("extra_ai", {})
		var eai: Variant = main.get("extra_ai")
		if eai is Dictionary:
			for f in ex:
				var a = (eai as Dictionary).get(int(f))
				if a == null or not is_instance_valid(a):
					continue
				var row: Dictionary = ex[f]
				a.set("_peace_timer", float(row.get("peace_timer", clk)))
				a.set("_peace_over", bool(row.get("peace_over", false)) or _Diff.ai_peace_seconds() <= 0.0)
				a.set("clock", maxf(float(a.get("clock")), float(row.get("clock", clk))))
				a.set("reinforced", bool(row.get("reinforced", false)))
				if row.has("scenario") and a.get("scn") != null:
					a.get("scn").force(String(row["scenario"]))
		if main.get("sides_out") is Dictionary and ph.has("sides_out"):
			var so: Dictionary = main.get("sides_out")
			var sh: Dictionary = main.get("_side_had_castle")
			so.clear()
			for f in ph.get("sides_out", []):
				so[int(f)] = true
			for f in ph.get("sides_had_castle", []):
				sh[int(f)] = true

static func _capture_resources() -> Dictionary:
	var out: Dictionary = {}
	for f in range(Constants.FACTION_COUNT):
		var row: Dictionary = {}
		for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD,
				Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
			row[int(t)] = ResourceManager.get_amount(f, int(t))
		out[f] = row
	return out

## Изученное в кузнице — СПИСКОМ ID, а не готовыми бонусами. Бонусы фракции
## пересчитываются из списка при загрузке (тем же путём, каким их даёт кузница),
## поэтому правка чисел в forge_config доезжает и до старых сохранений
static func _capture_research() -> Dictionary:
	var out: Dictionary = {}
	for f in GameManager.researched:
		var ids: Array = []
		for k in (GameManager.researched[f] as Dictionary):
			if bool((GameManager.researched[f] as Dictionary)[k]):
				ids.append(String(k))
		out[int(f)] = ids
	return out

## ── РАНГ ЭЛИТЫ КРЕПОСТИ (заказ 13.09.2026) ────────────────────────────────
## Купленные ступени I..IV — это ОДНО число на фракцию, и без него загруженная
## партия возвращала бы игроку найм первого ранга после того, как он оплатил
## четвёртый. Поле читается с умолчанием, поэтому старые файлы читаются как
## «ранг по умолчанию» и FORMAT_VERSION поднимать не нужно
static func _capture_keep_vet() -> Dictionary:
	var out: Dictionary = {}
	for f in GameManager.keep_vet_level:
		out[int(f)] = int(GameManager.keep_vet_level[f])
	return out

static func _restore_keep_vet(src: Dictionary) -> void:
	GameManager.keep_vet_level.clear()
	for f in src:
		GameManager.keep_vet_level[int(f)] = int(src[f])

## Идущее исследование ранга (13.09.2026): золото за него уже списано, и
## потерять при загрузке минуту часов вместе с 7000 золота нельзя. Своя
## запись рядом с уровнем, чтобы старый формат «фракция → ранг» не менялся
static func _capture_keep_vet_research() -> Dictionary:
	var out: Dictionary = {}
	for f in GameManager.keep_vet_research:
		var r: Dictionary = GameManager.keep_vet_research[f]
		out[int(f)] = {"target": int(r.get("target", 0)),
			"left": float(r.get("left", 0.0)), "total": float(r.get("total", 0.0))}
	return out

static func _restore_keep_vet_research(src: Dictionary) -> void:
	GameManager.keep_vet_research.clear()
	for f in src:
		var r: Dictionary = src[f]
		GameManager.keep_vet_research[int(f)] = {"target": int(r.get("target", 0)),
			"left": float(r.get("left", 0.0)), "total": float(r.get("total", 0.0))}

static func _capture_squads() -> Array:
	var out: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		# Пустой отряд в файл не идёт: он и в игре живёт до ближайшего
		# обращения (squad_members распускает такие прямо в геттере)
		if (sq["members"] as Array).is_empty():
			continue
		out.append({
			"id":       int(sid),
			"faction":  int(sq["faction"]),
			"type":     String(sq["type"]),
			"kills":    int(sq["kills"]),
			"level":    int(sq["level"]),
			"pending":  int(sq["pending"]),
			"chosen":   (sq["chosen"] as Array).duplicate(),
			"bonuses":  (sq["bonuses"] as Dictionary).duplicate(),
			"abilities": (sq["abilities"] as Dictionary).keys(),
			# Охрана крепости ИИ (15.09.2026): по этому признаку HomeGuard
			# усыновляет отряд заново после загрузки
			"home_guard": bool(sq.get("home_guard", false)),
			# Индивидуальное звание — красный штандарт (ТЗ 13.10.2026, письмо
			# 7): реликвия или награда рукой игрока; читается с умолчанием
			"elite": bool(sq.get("elite", false)),
			# Уровень элиты — римская цифра штандарта (ТЗ 22.10.2026)
			"elite_lvl": int(sq.get("elite_lvl", 0)),
			# Ступень престижа легенды (ТЗ 25.10.2026; хвост — ТЗ 28.10.2026)
			"legend_extra": int(sq.get("legend_extra", 0)),
			# Шкала ветеранства 9 + легенда (ТЗ 30.10.2026): без ключа — старая, 7 ступеней
			"vet_scale": _UCfg.LEGEND_TIER,
			# Отряд свинобосса — знамя полководца (ТЗ 28.10.2026)
			"boss": bool(sq.get("boss", false)),
			# Крепость 2 + 8 (ТЗ 23.11.2026): отряд сидел на крыше («Гарнизон»)
			# или в «Лечении»; без ключа (старый файл) — прежнее правило
			"gar_roof": int(sq.get("gar_roof", -1)) if sq.has("gar_roof") else -1,
		})
	return out

## ПОСТРОЙКИ В ПОРЯДКЕ СЛЕПКА. Один обход на снятие слепка и на нумерацию
## хозяев гарнизона (см. _capture_units): индекс постройки в этом списке и есть
## её номер в файле, и оба места обязаны идти одним и тем же порядком
static func _buildings_list(main: Node) -> Array:
	var out: Array = []
	if main == null:
		return out
	for f in Constants.battle_factions():
		for b in main.get_tree().get_nodes_in_group(Constants.building_group(int(f))):
			if not is_instance_valid(b):
				continue
			var bld := b as Building
			if bld == null or String(bld.building_id).is_empty():
				continue
			# Стройплощадка в файл не идёт: её building_id пуст по построению
			# (см. ConstructionSite._ready), и эта же проверка её и отсеивает
			out.append(bld)
	return out

static func _capture_buildings(main: Node) -> Array:
	var out: Array = []
	for b in _buildings_list(main):
		var bld := b as Building
		var rec: Dictionary = {
			"id":      String(bld.building_id),
			"faction": int(bld.faction),
			"pos":     bld.global_position,
			"hp":      float(bld.current_health),
		}
		# Ступень укрепления башни (ТЗ 20.10.2026, блок 4)
		if bld.has_method("fort_apply") and int(bld.get("fort_level")) > 0:
			rec["fort"] = int(bld.get("fort_level"))
		# Ступень обороны крепости/бараков (ТЗ 07.12.2026 вечер, roof_upgrade)
		if bld.has_method("def_apply") and int(bld.get("def_level")) > 0:
			rec["def"] = int(bld.get("def_level"))
		if bld.has_method("apply_tower_kind") and String(bld.get("tower_kind")) != "":
			rec["tkind"] = String(bld.get("tower_kind"))
		# Баллиста на башне и её ступень (ТЗ 05.11.2026, второе письмо, п. 8);
		# идущие работы не сохраняются — как и у укрепления
		if bld.has_method("ballista_installed") and bool(bld.call("ballista_installed")):
			rec["ballista"] = int(bld.get("ballista_level"))
		# ПЕНЬ: сторона карты и заморозка с калькулятором (ТЗ 19.09.2026, блок 3.2)
		if bld.has_method("virt_total"):
			rec["lair"] = {
				"side": int(bld.get("side_faction")),
				"frozen": bool(bld.get("frozen")) or bool(bld.get("thawing")),
				"vt": int(bld.get("virt_trolls")), "vg": int(bld.get("virt_gnoll_squads")),
				"vb": int(bld.get("virt_big_squads")), "vs": int(bld.get("virt_sheep")),
				"sealed": bool(bld.get("sealed")),
			}
		if _OptSave.save_jobs:
			_capture_jobs(bld, rec)
		out.append(rec)
	return out

## ── ИДУЩИЕ РАБОТЫ ПОСТРОЙКИ (ТЗ 09.12.2026, ручка save_jobs) ────────────────
## Очередь найма с прошедшим временем головного заказа, флажок сбора, текущее
## исследование и очередь кузницы, незавершённые ступени обороны/укрепления/
## баллисты. Всё оплачено при заказе — без этих полей загрузка съедала ресурсы
static func _capture_jobs(bld: Building, rec: Dictionary) -> void:
	if not bld.production_queue.is_empty():
		rec["queue"] = bld.production_queue.duplicate(true)
		rec["queue_t"] = float(bld._production_timer)
	if bld.has_rally:
		rec["rally"] = bld.rally_point
	if bld is Smithy:
		var sm := bld as Smithy
		if not sm.research_id.is_empty():
			rec["research"] = {"id": sm.research_id, "time": sm.research_time,
				"timer": sm.research_timer, "queue": sm.research_queue.duplicate(true)}
	if bld.get("_def_left") != null and float(bld.get("_def_left")) > 0.0:
		rec["def_job"] = [float(bld.get("_def_left")), float(bld.get("_def_total"))]
	if bld.get("_fort_left") != null and float(bld.get("_fort_left")) > 0.0:
		rec["fort_job"] = [float(bld.get("_fort_left")), float(bld.get("_fort_total"))]
	if bld.get("_bal_job") != null and int(bld.get("_bal_job")) > 0 and float(bld.get("_bal_left")) > 0.0:
		rec["bal_job"] = [int(bld.get("_bal_job")), float(bld.get("_bal_left")), float(bld.get("_bal_total"))]

static func _restore_jobs(b: Building, d: Dictionary) -> void:
	var woke: bool = false
	var q: Variant = d.get("queue")
	if q is Array and not (q as Array).is_empty():
		b.production_queue = (q as Array).duplicate(true)
		b._production_timer = float(d.get("queue_t", 0.0))
		woke = true
	var rl: Variant = d.get("rally")
	if rl is Vector3:
		b.rally_point = rl
		b.has_rally = true
	var rs: Variant = d.get("research")
	if rs is Dictionary and b is Smithy:
		var sm := b as Smithy
		var rd: Dictionary = rs
		sm.research_id = String(rd.get("id", ""))
		sm.research_time = float(rd.get("time", 0.0))
		sm.research_timer = float(rd.get("timer", 0.0))
		sm.research_queue = (rd.get("queue", []) as Array).duplicate(true)
		# Узлы в работе числятся занятыми: повторный заказ того же узла закрыт
		if not GameManager.researching.has(b.faction):
			GameManager.researching[b.faction] = {}
		var busy: Dictionary = GameManager.researching[b.faction]
		busy[sm.research_id] = true
		for it in sm.research_queue:
			busy[String((it as Dictionary).get("id", ""))] = true
		woke = true
	var dj: Variant = d.get("def_job")
	if dj is Array and b.get("_def_left") != null:
		b.set("_def_left", float(dj[0])); b.set("_def_total", float(dj[1])); woke = true
	var fj: Variant = d.get("fort_job")
	if fj is Array and b.get("_fort_left") != null:
		b.set("_fort_left", float(fj[0])); b.set("_fort_total", float(fj[1])); woke = true
	var bj: Variant = d.get("bal_job")
	if bj is Array and b.get("_bal_job") != null:
		b.set("_bal_job", int(bj[0])); b.set("_bal_left", float(bj[1])); b.set("_bal_total", float(bj[2])); woke = true
	if woke:
		b.set_process(true)

## УКРЫТЫЕ В ЗДАНИЯХ БОЙЦЫ (15.09.2026). Гарнизон снят с карты и из групп
## фракции (Castle.absorb_unit), поэтому обход _live_units его не видит — до
## этой правки любой гарнизон (лучники в башне, отряд в лазарете) на загрузке
## пропадал молча. Возвращает [Unit, индекс постройки-хозяина в _buildings_list]
static func _garrisoned_units(main: Node) -> Array:
	var out: Array = []
	var blds: Array = _buildings_list(main)
	for i in range(blds.size()):
		# ── РАБОЧИЕ ВНУТРИ РУДНИКА (ТЗ 16.11.2026, «красный с нуля») ─────────
		# Mine._absorb снимает рабочего из групп, а слепок собирал бойцов по
		# группам: артель рудника в файл не попадала вовсе, и после загрузки
		# рудник стоял пустой — у красного это были ВСЕ его рабочие
		var mn := blds[i] as Mine
		if mn != null:
			for w in mn.workers:
				if is_instance_valid(w) and w is Unit and not (w as Unit).is_dead():
					out.append([w, i])
			continue
		var c := blds[i] as Castle
		if c == null:
			continue
		for rec in c.garrison:
			var sid: int = int((rec as Dictionary).get("sid", 0))
			if sid <= 0 or not GameManager.squads.has(sid):
				continue
			for m in GameManager.squads[sid]["members"]:
				if is_instance_valid(m) and (m as Unit).garrisoned and not (m as Unit).is_dead():
					out.append([m, i])
	return out

## БОЙЦЫ ЛОЖАТСЯ КОЛОНКАМИ, А НЕ СПИСКОМ СЛОВАРЕЙ.
## Шесть тысяч словарей по пять ключей — это шесть тысяч аллокаций при чтении
## и вчетверо больший файл. Колонка — один блок памяти, который store_var
## пишет и читает целиком (тот же приём, что в ядре армии: см. ArmySoA).
## Тот же слепок бойцов, что у _capture_units, бит в бит: колонки нужного размера сразу, точки — PackedVector3Array (ручка save_fast_units)
static func _capture_units_fast(m: Node) -> Dictionary:
	var types: Array = []
	var type_ix: Dictionary = {}
	var units: Array = _live_units(m)
	var n_map: int = units.size()
	var gar: Array = _garrisoned_units(m)
	var n: int = n_map + gar.size()
	var col_host := PackedInt32Array()
	col_host.resize(n)
	col_host.fill(-1)
	for i in range(gar.size()):
		units.append(gar[i][0])
		col_host[n_map + i] = int(gar[i][1])
	var row_of: Dictionary = {}
	for i in range(n):
		row_of[(units[i] as Unit).get_instance_id()] = i
	var bld_of: Dictionary = {}
	var blds: Array = _buildings_list(m)
	for i in range(blds.size()):
		bld_of[(blds[i] as Node).get_instance_id()] = i
	var site_of: Dictionary = {}
	var sites: Array = _sites_list(m)
	for i in range(sites.size()):
		site_of[(sites[i] as Node).get_instance_id()] = i
	var stances: Array = []
	var stance_ix: Dictionary = {}
	var col_type := PackedInt32Array(); col_type.resize(n)
	var col_fac := PackedInt32Array(); col_fac.resize(n)
	var col_sid := PackedInt32Array(); col_sid.resize(n)
	var col_hp := PackedFloat32Array(); col_hp.resize(n)
	var col_state := PackedInt32Array(); col_state.resize(n)
	var col_tgt := PackedInt32Array(); col_tgt.resize(n); col_tgt.fill(-1)
	var col_flags := PackedInt32Array(); col_flags.resize(n)
	var col_stance := PackedInt32Array(); col_stance.resize(n)
	var col_job := PackedInt32Array(); col_job.resize(n)
	var col_jref := PackedInt32Array(); col_jref.resize(n); col_jref.fill(-1)
	var v_pos := PackedVector3Array(); v_pos.resize(n)
	var v_mt := PackedVector3Array(); v_mt.resize(n)
	var v_post := PackedVector3Array(); v_post.resize(n)
	var v_jpos := PackedVector3Array(); v_jpos.resize(n)
	var col_carry := PackedFloat32Array(); col_carry.resize(n * 2)
	var col_bq := PackedInt32Array()
	var last_t: String = ""
	var last_ti: int = -1
	var last_st: String = ""
	var last_si: int = -1
	for i in range(n):
		var unit: Unit = units[i]
		var t: String = unit.stat_id
		if t != last_t:
			var tv: Variant = type_ix.get(t)
			if tv == null:
				tv = types.size()
				type_ix[t] = tv
				types.append(t)
			last_t = t
			last_ti = tv
		col_type[i] = last_ti
		col_fac[i] = unit.faction
		col_sid[i] = unit.squad_id
		v_pos[i] = unit.position if unit._local_xform else unit.global_position
		col_hp[i] = unit.current_health
		col_state[i] = unit.state
		var at: Variant = unit.attack_target
		if at != null and is_instance_valid(at):
			var iid: int = (at as Node).get_instance_id()
			var rv: Variant = row_of.get(iid)
			if rv != null:
				col_tgt[i] = rv
			else:
				var bv: Variant = bld_of.get(iid)
				if bv != null:
					col_tgt[i] = -(int(bv) + 2)
		var fl: int = 0
		var lt: Variant = unit._lock_target
		if lt != null and is_instance_valid(lt):
			fl |= 1
		if unit.sprinting:
			fl |= 2
		if unit.retreating:
			fl |= 4
		col_flags[i] = fl
		v_mt[i] = unit.move_target
		v_post[i] = unit.post_pos
		var st: String = unit.stance
		if st != last_st:
			var sv: Variant = stance_ix.get(st)
			if sv == null:
				sv = stances.size()
				stance_ix[st] = sv
				stances.append(st)
			last_st = st
			last_si = sv
		col_stance[i] = last_si
		if not (unit is Worker):
			col_bq.append(0)
			continue
		var w := unit as Worker
		var job: int = 0
		var jp: Vector3 = Vector3.ZERO
		var jref: int = -1
		var bt: Variant = w.build_target
		var fp: Variant = w._farm_pen
		var gt: Variant = w.gather_target
		if bt != null and is_instance_valid(bt) and site_of.has((bt as Node).get_instance_id()):
			job = 2
			jref = int(site_of[(bt as Node).get_instance_id()])
			jp = (bt as Node3D).global_position
		elif fp != null and is_instance_valid(fp):
			job = 3
			jp = (fp as Node3D).global_position
		elif gt != null and is_instance_valid(gt):
			job = 1
			jp = (gt as Node3D).global_position
			jref = int(w._gather_res_type)
		elif int(w._gather_res_type) >= 0:
			job = 1
			jp = w._gather_origin if w._gather_origin.is_finite() else unit.global_position
			jref = int(w._gather_res_type)
		col_job[i] = job
		v_jpos[i] = jp
		col_jref[i] = jref
		col_carry[i * 2] = float(w.carrying_amount)
		col_carry[i * 2 + 1] = float(int(w.carrying_type))
		var bq_n: int = 0
		var bq_at: int = col_bq.size()
		col_bq.append(0)
		for q in w._build_queue:
			if q != null and is_instance_valid(q) and site_of.has((q as Node).get_instance_id()):
				col_bq.append(int(site_of[(q as Node).get_instance_id()]))
				bq_n += 1
		col_bq[bq_at] = bq_n
	return {"types": types, "type": col_type, "faction": col_fac,
		"squad": col_sid, "pos": v_pos.to_byte_array().to_float32_array(), "hp": col_hp, "host": col_host,
		"state": col_state, "tgt": col_tgt, "flags": col_flags, "mt": v_mt.to_byte_array().to_float32_array(),
		"post": v_post.to_byte_array().to_float32_array(), "stances": stances, "stance": col_stance,
		"job": col_job, "jpos": v_jpos.to_byte_array().to_float32_array(), "jref": col_jref, "carry": col_carry,
		"bq": col_bq}

static func _capture_units(main: Node) -> Dictionary:
	var types: Array = []          # словарь типов: индекс → строка
	var type_ix: Dictionary = {}   # обратный: строка → индекс
	var col_type := PackedInt32Array()
	var col_fac  := PackedInt32Array()
	var col_sid  := PackedInt32Array()
	var col_pos  := PackedFloat32Array()
	var col_hp   := PackedFloat32Array()
	# Хозяин-здание укрытого бойца: индекс в списке построек слепка, -1 — на карте
	var col_host := PackedInt32Array()
	if main == null:
		return {"types": types, "type": col_type, "faction": col_fac,
			"squad": col_sid, "pos": col_pos, "hp": col_hp, "host": col_host}
	if _OptSave.save_fast_units:
		return _capture_units_fast(main)
	var rows: Array = []
	for u in _live_units(main):
		rows.append([u, -1])
	rows.append_array(_garrisoned_units(main))
	# ── ПРИКАЗЫ, ЦЕЛИ И РАБОТА (ТЗ 02.11.2026) ──────────────────────────────
	# Номер строки бойца и номер постройки — ссылки на цель удара; номер
	# недостроя — ссылка строителя. Колонки новые: старые файлы их не знают,
	# и тогда бойцы встают, как прежде
	var row_of: Dictionary = {}
	for i in range(rows.size()):
		row_of[(rows[i][0] as Unit).get_instance_id()] = i
	var bld_of: Dictionary = {}
	var blds: Array = _buildings_list(main)
	for i in range(blds.size()):
		bld_of[(blds[i] as Node).get_instance_id()] = i
	var site_of: Dictionary = {}
	var sites: Array = _sites_list(main)
	for i in range(sites.size()):
		site_of[(sites[i] as Node).get_instance_id()] = i
	var stances: Array = []
	var stance_ix: Dictionary = {}
	var col_state := PackedInt32Array()
	var col_tgt := PackedInt32Array()     # >=0 строка бойца, <=-2 постройка -(i+2), -1 нет
	var col_flags := PackedInt32Array()   # 1 замок игрока, 2 бег, 4 отход
	var col_mt := PackedFloat32Array()    # точка хода
	var col_post := PackedFloat32Array()  # пост строя
	var col_stance := PackedInt32Array()
	var col_job := PackedInt32Array()     # рабочий: 0 нет, 1 добыча, 2 стройка, 3 загон
	var col_jpos := PackedFloat32Array()  # точка работы (жила, загон)
	var col_jref := PackedInt32Array()    # номер недостроя / тип ресурса добычи
	var col_carry := PackedFloat32Array() # груз: количество, тип
	# Очередь строек рабочего (Shift и отстройка руин, ТЗ 15.11.2026, п. 5):
	# плоско — на каждую строку число N и следом N номеров недостроев
	var col_bq := PackedInt32Array()
	for r in rows:
		var unit := r[0] as Unit
		var t: String = String(unit.stat_id)
		if not type_ix.has(t):
			type_ix[t] = types.size()
			types.append(t)
		col_type.append(int(type_ix[t]))
		col_fac.append(int(unit.faction))
		col_sid.append(int(unit.squad_id))
		var p: Vector3 = unit.global_position
		col_pos.append(p.x); col_pos.append(p.y); col_pos.append(p.z)
		col_hp.append(float(unit.current_health))
		col_host.append(int(r[1]))
		col_state.append(int(unit.state))
		var tg: int = -1
		var at: Variant = unit.attack_target
		if at != null and is_instance_valid(at):
			var iid: int = (at as Node).get_instance_id()
			if row_of.has(iid):
				tg = int(row_of[iid])
			elif bld_of.has(iid):
				tg = -(int(bld_of[iid]) + 2)
		col_tgt.append(tg)
		var fl: int = 0
		var lt: Variant = unit._lock_target
		if lt != null and is_instance_valid(lt):
			fl |= 1
		if unit.sprinting:
			fl |= 2
		if unit.retreating:
			fl |= 4
		col_flags.append(fl)
		var mt: Vector3 = unit.move_target
		col_mt.append(mt.x); col_mt.append(mt.y); col_mt.append(mt.z)
		var pp: Vector3 = unit.post_pos
		col_post.append(pp.x); col_post.append(pp.y); col_post.append(pp.z)
		var st: String = String(unit.stance)
		if not stance_ix.has(st):
			stance_ix[st] = stances.size()
			stances.append(st)
		col_stance.append(int(stance_ix[st]))
		var job: int = 0
		var jp: Vector3 = Vector3.ZERO
		var jref: int = -1
		var cam: float = 0.0
		var cty: int = 0
		var w := unit as Worker
		if w != null:
			cam = float(w.carrying_amount)
			cty = int(w.carrying_type)
			var bt: Variant = w.build_target
			var fp: Variant = w._farm_pen
			var gt: Variant = w.gather_target
			if bt != null and is_instance_valid(bt) and site_of.has((bt as Node).get_instance_id()):
				job = 2
				jref = int(site_of[(bt as Node).get_instance_id()])
				jp = (bt as Node3D).global_position
			elif fp != null and is_instance_valid(fp):
				job = 3
				jp = (fp as Node3D).global_position
			elif gt != null and is_instance_valid(gt):
				job = 1
				jp = (gt as Node3D).global_position
				jref = int(w._gather_res_type)
			elif int(w._gather_res_type) >= 0:
				# Жила кончилась, рабочий ищет соседнюю — точка делянки
				job = 1
				jp = w._gather_origin if w._gather_origin.is_finite() else unit.global_position
				jref = int(w._gather_res_type)
		col_job.append(job)
		col_jpos.append(jp.x); col_jpos.append(jp.y); col_jpos.append(jp.z)
		col_jref.append(jref)
		col_carry.append(cam); col_carry.append(float(cty))
		var bq_ix := PackedInt32Array()
		if w != null:
			for q in w._build_queue:
				if q != null and is_instance_valid(q) and site_of.has((q as Node).get_instance_id()):
					bq_ix.append(int(site_of[(q as Node).get_instance_id()]))
		col_bq.append(bq_ix.size())
		col_bq.append_array(bq_ix)
	return {"types": types, "type": col_type, "faction": col_fac,
		"squad": col_sid, "pos": col_pos, "hp": col_hp, "host": col_host,
		"state": col_state, "tgt": col_tgt, "flags": col_flags, "mt": col_mt,
		"post": col_post, "stances": stances, "stance": col_stance,
		"job": col_job, "jpos": col_jpos, "jref": col_jref, "carry": col_carry,
		"bq": col_bq}

## ── НЕДОСТРОИ (ТЗ 02.11.2026) ──────────────────────────────────────────────
## Площадка — не здание (building_id пуст), поэтому в _buildings_list её нет;
## прежде загрузка теряла её вместе с оплаченной ценой
static func _sites_list(main: Node) -> Array:
	var out: Array = []
	if main == null:
		return out
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s) and not (s as Node).is_queued_for_deletion() \
				and String((s as Node).get("target_id")) != "":
			out.append(s)
	return out

static func _capture_sites(main: Node) -> Array:
	var out: Array = []
	for s in _sites_list(main):
		var b := s as Building
		out.append({"id": String(b.get("target_id")), "name": String(b.get("target_name")),
			"faction": int(b.faction), "pos": b.global_position,
			"time": float(b.get("build_time")), "progress": float(b.get("progress")),
			"size": b.get("build_size"), "hp": float(b.current_health),
			"rebuild": b.has_meta("rebuild_site"),
			"kind": String(b.get_meta("tower_kind", ""))})
	return out

static func _restore_sites(main: Node, src: Array) -> Array:
	var made: Array = []
	var CS = load("res://scripts/ConstructionSite.gd")
	for row in src:
		var d: Dictionary = row
		var site: Building = CS.new()
		site.faction = int(d.get("faction", 0))
		site.set("target_id", String(d.get("id", "")))
		site.set("target_name", String(d.get("name", "Здание")))
		site.set("build_time", float(d.get("time", 12.0)))
		if d.get("size") != null:
			site.set("build_size", d["size"])
		main.world_add(site)
		site.global_position = d["pos"] as Vector3
		site.set("progress", float(d.get("progress", 0.0)))
		site.current_health = minf(float(d.get("hp", site.max_health)), site.max_health)
		if bool(d.get("rebuild", false)):
			site.set_meta("rebuild_site", true)
		if String(d.get("kind", "")) != "":
			site.set_meta("tower_kind", String(d["kind"]))
		made.append(site)
	return made

## ── ВЫРАБОТКА ЖИЛ И ВЫРУБКА (ТЗ 02.11.2026) ────────────────────────────────
## Мир пересевается зерном, и без этой записи срубленный лес и выбранные кучи
## вставали бы целыми. Пишутся только тронутые: одиночный узел — точкой и
## остатком (пень — остаток 0, он уже вне группы ресурсов), куча — центром и
## общим запасом
static func _capture_res_nodes(main: Node) -> Dictionary:
	var pos := PackedFloat32Array()
	var left := PackedFloat32Array()
	var mines: Array = []
	var seen_mine: Dictionary = {}
	if main == null:
		return {"pos": pos, "left": left, "mines": mines}
	# Только тронутые (ResourceNode.touched пополняет extract): обход всех
	# деревьев карты стоил бы автосохранению лишнего кадра
	for n in ResourceNode.touched.values():
		if n == null or not is_instance_valid(n):
			continue
		var rn := n as ResourceNode
		if rn.is_queued_for_deletion():
			continue
		# Кучи руды пишутся ниже по реестру карты (ТЗ 16.11.2026): выбранная
		# ПОД НОЛЬ куча освобождает свои куски, и через `touched` её было не
		# прочесть — после загрузки она вставала целой; восстановленная из
		# сейва куча в `touched` не попадала вовсе и терялась вторым сейвом
		if rn._mine != null:
			continue
		if rn.remaining < rn._max_remaining - 0.01:
			var p: Vector3 = rn.global_position
			pos.append(p.x); pos.append(p.z)
			left.append(maxf(rn.remaining, 0.0))
	var clusters: Variant = main.get("res_clusters")
	if clusters is Dictionary:
		for cid in (clusters as Dictionary):
			var m: Variant = ((clusters as Dictionary)[cid] as Dictionary).get("mine")
			# MineCluster — RefCounted, не Node (вылет .exe 02.11.2026)
			if m == null or not is_instance_valid(m):
				continue
			if seen_mine.has(int(cid)):
				continue
			seen_mine[int(cid)] = true
			if float(m.stock) < float(m.max_stock) - 0.01:
				mines.append({"c": m.center, "stock": maxf(float(m.stock), 0.0)})
	return {"pos": pos, "left": left, "mines": mines, "gone": ResourceNode.gone.duplicate()}

## Узлы ресурсов свежей карты: при загрузке все ещё целы и в группе
static func _all_res_nodes(main: Node) -> Array:
	var out: Array = []
	for n in main.get_tree().get_nodes_in_group("resource_nodes"):
		if is_instance_valid(n) and n is ResourceNode:
			out.append(n)
	return out

static func _restore_res_nodes(main: Node, src: Dictionary) -> void:
	var pos: PackedFloat32Array = src.get("pos", PackedFloat32Array())
	var left: PackedFloat32Array = src.get("left", PackedFloat32Array())
	var mines: Array = src.get("mines", [])
	var gone: PackedFloat32Array = src.get("gone", PackedFloat32Array())
	if pos.is_empty() and mines.is_empty() and gone.is_empty():
		return
	var by_cell: Dictionary = {}
	var mine_list: Array = []
	var mine_seen: Dictionary = {}
	for n in _all_res_nodes(main):
		var rn := n as ResourceNode
		if rn._mine != null:
			continue
		var gp: Vector3 = rn.global_position
		by_cell[Vector2i(roundi(gp.x * 4.0), roundi(gp.z * 4.0))] = rn
	for i in range(left.size()):
		var k := Vector2i(roundi(pos[i * 2] * 4.0), roundi(pos[i * 2 + 1] * 4.0))
		var rn2: Variant = by_cell.get(k)
		if rn2 == null:
			continue
		var take: float = (rn2 as ResourceNode).remaining - float(left[i])
		if take > 0.0:
			(rn2 as ResourceNode).extract(take)
	var clusters: Variant = main.get("res_clusters")
	if clusters is Dictionary:
		for cid in (clusters as Dictionary):
			var m: Variant = ((clusters as Dictionary)[cid] as Dictionary).get("mine")
			if m != null and is_instance_valid(m) and not mine_seen.has(int(cid)):
				mine_seen[int(cid)] = true
				mine_list.append(m)
	# Одиночные узлы, выработанные под ноль: снять с карты тем же extract
	for gi in range(gone.size() / 2):
		var gk := Vector2i(roundi(gone[gi * 2] * 4.0), roundi(gone[gi * 2 + 1] * 4.0))
		var grn: Variant = by_cell.get(gk)
		if grn != null and is_instance_valid(grn):
			by_cell.erase(gk)
			(grn as ResourceNode).extract((grn as ResourceNode).remaining + 1.0)
	for md in mines:
		var c: Vector3 = (md as Dictionary)["c"]
		for m2 in mine_list:
			if (m2.center as Vector3).distance_to(c) < 0.5:
				var take2: float = float(m2.stock) - float((md as Dictionary)["stock"])
				if take2 > 0.0:
					m2.extract(take2)
				break

# ═════════════════════════════════════════════════════════════════════════════
# ЗАПИСЬ И ЧТЕНИЕ ФАЙЛА
# ═════════════════════════════════════════════════════════════════════════════
## Записать слепок в слот. Возвращает пустую строку при успехе и текст ошибки
## для интерфейса — не bool: игроку надо показать ПРИЧИНУ, а не «не вышло»
static func save_game(main: Node, slot: int, save_name: String = "") -> String:
	var st: Dictionary = capture(main)
	# Имя сейва (ТЗ 02.11.2026): своё название игрока или подставленное по умолчанию
	(st["meta"] as Dictionary)["name"] = save_name.strip_edges().left(SAVE_NAME_MAX)
	return write_bytes(slot_path(slot), encode_state(st))

const SAVE_NAME_MAX := 48

## Название по умолчанию для поля ввода: как у автосохранения — дата и время
static func default_save_name() -> String:
	var d: Dictionary = Time.get_datetime_dict_from_system()
	return "Сохранение %04d-%02d-%02d %02d:%02d" % [int(d["year"]), int(d["month"]),
		int(d["day"]), int(d["hour"]), int(d["minute"])]

## Имя, записанное в слоте ("" — нет файла или имени нет)
static func saved_name(slot: int) -> String:
	if not has_save(slot):
		return ""
	var st := load_state(slot)
	if st.has("__error"):
		return ""
	return String((st.get("meta", {}) as Dictionary).get("name", ""))

## СЛЕПОК → БАЙТЫ. Чистая функция без дерева сцены — её зовёт и ручное
## сохранение, и ФОНОВЫЙ ПОТОК автосохранения (Autosave.gd): словарь слепка
## после capture() главному потоку больше не нужен, и кодировать его можно
## где угодно. full_objects = false НАМЕРЕННО: в слепке нет и не должно быть
## ссылок на узлы. Разреши их — и в файл уехал бы кусок дерева сцены, а чтение
## такого файла означало бы исполнение чужого кода
static func encode_state(state: Dictionary) -> PackedByteArray:
	# var_to_bytes (не var_to_bytes_with_objects) — объекты в байты не идут
	return var_to_bytes(state)

## Записать готовые байты слепка в файл. Пишется ВО ВРЕМЕННЫЙ ФАЙЛ РЯДОМ и
## переименовывается поверх: автосохранение перезаписывает единственный слот,
## и обрыв записи (вылет, выключение питания) иначе оставил бы вместо прежней
## партии полфайла. Возвращает "" при успехе, иначе текст ошибки для интерфейса
static func write_bytes(path: String, bytes: PackedByteArray) -> String:
	_label_cache.erase(path)
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "Не удалось открыть файл сохранения (код %d)" % FileAccess.get_open_error()
	f.store_32(MAGIC)
	f.store_32(FORMAT_VERSION)
	f.store_32(WORLD_GEN_VERSION)
	# Длина + байты — ровно то, что пишет store_var: load_state читает слепок
	# прежним get_var, формат файла не менялся
	f.store_32(bytes.size())
	f.store_buffer(bytes)
	f.close()
	var abs_tmp: String = ProjectSettings.globalize_path(tmp)
	var abs_dst: String = ProjectSettings.globalize_path(path)
	# rename поверх существующего файла на Windows не атомарен сам по себе:
	# старый сперва снимается. Окно в миллисекунды, и прежний файл к этому
	# моменту уже целиком лежит во временном — потерять можно только оба сразу
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_dst)
	var err: int = DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		return "Не удалось заменить файл сохранения (код %d)" % err
	return ""

## Прочитать слот. Пустой словарь — файла нет, он битый или чужой версии;
## причина уходит в err (второй возвращаемый смысл через ключ "__error")
static func load_state(slot: int) -> Dictionary:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {"__error": "Сохранение не найдено"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"__error": "Файл сохранения не читается"}
	if f.get_length() < 12 or f.get_32() != MAGIC:
		f.close()
		return {"__error": "Это не файл сохранения игры"}
	var fmt: int = f.get_32()
	var wgen: int = f.get_32()
	if fmt != FORMAT_VERSION:
		f.close()
		return {"__error": "Сохранение версии %d, игра читает %d" % [fmt, FORMAT_VERSION], "__old": true}
	if wgen != WORLD_GEN_VERSION:
		f.close()
		return {"__error": "Карта этой версии генерируется иначе — сохранение несовместимо", "__old": true}
	var data: Variant = f.get_var(false)
	f.close()
	if typeof(data) != TYPE_DICTIONARY:
		return {"__error": "Файл сохранения повреждён"}
	return data as Dictionary

## Есть ли что грузить в слоте
static func has_save(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))

## Короткая подпись слота для кнопки: когда сохранено и на какой сложности.
## Читает ВЕСЬ файл — и это осознанно: подпись нужна трём кнопкам раз в жизни
## меню, а отдельный «заголовочный» блок в файле означал бы второй формат,
## который рано или поздно разъедется с основным
static func slot_label(slot: int) -> String:
	var who: String = "Автосохранение" if slot <= AUTOSAVE_SLOT else "Слот %d" % slot
	if not has_save(slot):
		return "%s — пусто" % who
	var path: String = slot_path(slot)
	var mt: int = FileAccess.get_modified_time(path)
	var c: Variant = _label_cache.get(path)
	if c != null and int((c as Array)[0]) == mt:
		return String((c as Array)[1])
	var lbl: String = _slot_label_read(slot, who)
	_label_cache[path] = [mt, lbl]
	return lbl

static func _slot_label_read(slot: int, who: String) -> String:
	var st := load_state(slot)
	# Подпись — короткая: полный текст ошибки раздвигал кнопку и всё окно
	# (скриншот 24.10, блок 6). Полный текст игрок увидит при попытке загрузки
	if st.has("__error"):
		return "%s — %s" % [who, "старая версия, перезапишите" if st.has("__old")
			else "файл повреждён"]
	var meta: Dictionary = st.get("meta", {})
	var nm: String = String(meta.get("name", ""))
	# ТЗ 21.11.2026 (п. 10): ручное сохранение — имя и время записи
	if slot > AUTOSAVE_SLOT:
		return "%s — %s" % [nm if nm != "" else "Сохранение",
			String(meta.get("saved_at", "?")).left(16)]
	if nm != "":
		return "%s — %s, %s" % [who, nm, _Diff.label(String(meta.get("difficulty", _Diff.DEFAULT)))]
	return "%s — %s, %s" % [who, String(meta.get("saved_at", "?")),
		_Diff.label(String(meta.get("difficulty", _Diff.DEFAULT)))]

# ═════════════════════════════════════════════════════════════════════════════
# ВОССТАНОВЛЕНИЕ
# ═════════════════════════════════════════════════════════════════════════════
## ЗАГРУЗКА ИДЁТ В ДВА ХОДА, И ИНАЧЕ НЕ ВЫЙДЕТ.
##
## Ход первый (здесь): слепок кладётся в GameManager.pending_load и сцена
## перезапускается. Ход второй: Main._ready() видит слепок, берёт из него ЗЕРНО
## и сеет им мир, а start_game() в самом конце зовёт apply().
##
## Почему нельзя одним ходом: карта строится в Main._ready(), то есть ДО того,
## как кто-либо успел бы что-то восстановить. Подсунуть зерно позже — значит
## получить чужой рельеф под сохранёнными постройками.
static func request_load(tree: SceneTree, slot: int) -> String:
	# Сетевая партия (аудит 09.12.2026): клиент мира не считает — загрузка у него
	# подняла бы чужой мир марионеткой; загружает хост, клиентам уходит новый слепок
	var ns: Node = tree.root.get_node_or_null("NetSession")
	var net_role: int = int(ns.get("role")) if ns != null and _OptSave.net_guard else 0
	if net_role == 2:
		return "В сетевой партии сохранение загружает хост"
	var st := load_state(slot)
	if st.has("__error"):
		return String(st["__error"])
	if net_role == 1:
		if _OptSave.net_reload:
			ns.call("reload_begin")
		else:
			ns.call("shutdown", "Хост загрузил сохранение — сетевая партия закрыта")
	GameManager.pending_load = st
	load("res://scripts/BlackBox.gd").mark("request_load slot %d" % slot)
	# Сложность ставится ДО пересева: от неё зависят стартовые величины, а
	# главное — она обязана быть той же, на которой партию сохраняли
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.player_faction_name = String(meta.get("player_faction", GameManager.player_faction_name))
	GameManager.ai_faction_name     = String(meta.get("ai_faction", GameManager.ai_faction_name))
	GameManager.player_color        = String(meta.get("player_color", GameManager.player_color))
	GameManager.ai_color            = String(meta.get("ai_color", GameManager.ai_color))
	tree.paused = false
	# Экран загрузки (ТЗ 21.10.2026) переживает смену сцены; закрывает Main
	load("res://scripts/ui/LoadingScreen.gd").begin(tree, "Загрузка сохранения…").set_target(0.30)
	tree.change_scene_to_file("res://scenes/Main.tscn")
	return ""

## Применить слепок к УЖЕ СОЗДАННОЙ карте. Зовётся из Main.start_game() в самом
## конце: к этому моменту мир пересеян тем же зерном, а стартовые замки, рабочие
## и орда уже расставлены — их и надо снести, чтобы поставить сохранённые.
## Узлы, созданные последней загрузкой, в порядке строк слепка (сеть, ТЗ
## 05.12.2026: клиент связывает их с номерами хоста — NetSession)
static var last_made_units: Array = []
static var last_made_buildings: Array = []
static var last_sid_map: Dictionary = {}
static var last_made_sites: Array = []

## Порядок строк слепка — тот же, что у _capture_units(_fast): на карте, затем укрытые
static func unit_rows(main: Node) -> Array:
	var out: Array = _live_units(main)
	for g in _garrisoned_units(main):
		out.append(g[0])
	return out

static func building_rows(main: Node) -> Array:
	return _buildings_list(main)

## Недострои в порядке слепка (сеть, этап 2: клиент видит площадки хоста)
static func site_rows(main: Node) -> Array:
	return _sites_list(main)

static func apply(main: Node, state: Dictionary) -> void:
	if main == null or state.is_empty():
		return
	_wipe_live_world(main)
	_restore_resources(state.get("resources", {}))
	_restore_research(state.get("research", {}))
	# Ступени хозяйства (ТЗ 02.11.2026): поле с умолчанием — старые файлы читаются
	var eco: Variant = state.get("eco")
	if eco is Dictionary:
		for f in (eco as Dictionary):
			for k in ((eco as Dictionary)[f] as Dictionary):
				GameManager.eco_set_level(int(f), String(k), int(((eco as Dictionary)[f] as Dictionary)[k]))
	# Идущие улучшения хозяйства: [осталось, всего], цена уже списана
	var eco_r: Variant = state.get("eco_research")
	if eco_r is Dictionary:
		GameManager.eco_research = (eco_r as Dictionary).duplicate(true)
	_restore_keep_vet(state.get("keep_vet", {}))
	_restore_keep_vet_research(state.get("keep_vet_research", {}))
	var sid_map: Dictionary = _restore_squads(state.get("squads", []))
	last_sid_map = sid_map
	var blds: Array = _restore_buildings(main, state.get("buildings", []))
	last_made_buildings = blds
	# Выработка жил и вырубка, недострои — ДО бойцов (рабочие ссылаются на них)
	_restore_res_nodes(main, state.get("res_nodes", {}))
	var sites: Array = _restore_sites(main, state.get("sites", []))
	last_made_sites = sites
	_restore_units(main, state.get("units", {}), sid_map, blds, sites)
	GameManager.relic_mgr().restore(state.get("relics", {}), sid_map)
	# Тела павших — туда, где лежали (старый файл без ключа — поле чистое)
	if main.has_method("world_root"):
		GameManager.corpses.restore(state.get("corpses"), main.world_root())
	# Вожак орды принимает восстановленные отряды: охрана рудников и площадка
	# сбора (ТЗ 11.10.2026 — отряды из слепка вожаку не известны)
	var gai = main.get("goblin_ai")
	if gai != null and is_instance_valid(gai) and gai.has_method("adopt_after_load"):
		gai.call("adopt_after_load")
	# Часы партии — последними: орда читает их каждый такт, и до расстановки
	# войск ей нечего было бы будить
	var meta: Dictionary = state.get("meta", {})
	if main.has_method("set_game_clock"):
		main.set_game_clock(float(meta.get("clock", 0.0)))
	_restore_phases(main, meta)
	# Табло времени: у HUD свой счётчик, после загрузки он шёл с 00:00
	var hud_n = main.get("hud")
	if hud_n != null and is_instance_valid(hud_n):
		hud_n.set("_match_seconds", float(meta.get("match_clock", meta.get("clock", 0.0))))
	# После _wipe_live_world: тот убивает живого босса смертью и ставил бы
	# признак сам — здесь он берётся из файла
	GameManager.pig_boss_fallen = bool(meta.get("pig_boss_fallen", false))
	GameManager.pig_boss_fallen_at = Unit.game_sec if GameManager.pig_boss_fallen else -1.0
	# Ступень разблокировки; старый файл без ключа — всё открыто (партия шла
	# без ступеней, запирать её постройки задним числом нельзя)
	# ТЗ 05.11.2026: ступеней стало три (0-2) — файл со старой ступенью 3 зажимается
	GameManager.build_unlock = {Constants.FACTION_PLAYER:
		mini(int(meta.get("build_unlock", GameManager.BUILD_UNLOCK_ALL)), GameManager.BUILD_UNLOCK_ALL)}
	# История численности армий (ключа нет у старых файлов — история с нуля)
	var ah: Node = _ArmyHistS.of_main(main)
	if ah != null:
		ah.call("restore", state.get("army_history"))
	if main.enemy_ai != null and is_instance_valid(main.enemy_ai):
		main.enemy_ai.reinforced = bool(meta.get("ai_reinforced", false))
		# Часы ИИ едут за часами партии — иначе подкрепление и час штурма
		# считались бы с нуля после каждой загрузки
		main.enemy_ai.clock = maxf(float(main.enemy_ai.clock), float(meta.get("clock", 0.0)))

## СНЕСТИ ВСЁ ЖИВОЕ, ОСТАВИВ КАРТУ. Ресурсные жилы, деревья и рельеф не
## трогаются вовсе — они пересеяны зерном и уже правильные.
##
## Бойцы уходят через die(), а не queue_free: смерть — единственный путь, на
## котором боец снимает с себя строку в ядре армии, место в сетке соседей и
## место в отряде (то же правило, что у расформирования отряда, см.
## SelectionManager.disband_selected). Прямое удаление узла обошло бы всё это.
static func _wipe_live_world(main: Node) -> void:
	# Список снимается ДО первой смерти: гибель дёргает remove_from_squad и
	# правит те самые группы, по которым мы идём (та же грабля, что и у
	# расформирования отряда — см. SelectionManager.disband_selected)
	var doomed: Array = _live_units(main)
	# УКРЫТЫХ — СПЕРВА НАРУЖУ. Удар по укрытому принимает здание
	# (Unit.take_damage → absorb_damage_for), и убить его внутри нельзя; а
	# здание ниже сносится без эвакуации — боец остался бы невидимым сиротой
	# с живой строкой в ядре
	var blds: Array = _buildings_list(main)
	for g in _garrisoned_units(main):
		var gu := g[0] as Unit
		var host := blds[int(g[1])] as Castle
		if host != null and is_instance_valid(host):
			host.release_unit(gu, host.global_position)
		doomed.append(gu)
	# Сетевой клиент (net_puppet) гасит урон, если он не от сети: без признака
	# стартовая расстановка клиента переживала снос и стояла «призраками» без
	# снимков хоста (живой запуск в двух окнах 05.12: 2965 узлов против 1954)
	var was_applying: bool = GameManager.net_applying
	GameManager.net_applying = true
	for u in doomed:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			# СМЕРТЬ, А НЕ queue_free: только на этом пути боец снимает с себя
			# строку в ядре армии, место в сетке соседей и место в отряде
			(u as Unit).take_damage((u as Unit).max_health * 1000.0 + 1e6, null)
	GameManager.net_applying = was_applying
	for f in Constants.battle_factions():
		for b in main.get_tree().get_nodes_in_group(Constants.building_group(int(f))):
			if is_instance_valid(b):
				# Здание сносится тихо: _die() оставил бы руины и звук, а мы
				# не рушим базу, а подменяем её сохранённой
				(b as Node).get_parent().remove_child(b)
				(b as Node).queue_free()
	for s in main.get_tree().get_nodes_in_group("construction_sites"):
		if is_instance_valid(s):
			(s as Node).get_parent().remove_child(s)
			(s as Node).queue_free()
	GameManager.reset_squads()
	# Тела стартовой расстановки, снесённой выше, — мусор: они лежали бы там,
	# где никто не погибал. wipe(), а не clear(): clear() лишь забывал бакеты, и
	# их MultiMesh-узлы оставались рисовать эти тела в мире до конца партии
	GameManager.corpses.wipe()

## ЖИВЫЕ БОЙЦЫ ВСЕХ ФРАКЦИЙ, ОДНИМ СПИСКОМ.
## Идём по группам узлов, а не по внутреннему реестру ядра армии: реестр —
## приватная кухня тика, и снимать с него слепок означало бы завязать формат
## файла на порядок обхода
static func _live_units(main: Node) -> Array:
	var out: Array = []
	for f in Constants.battle_factions():
		for u in main.get_tree().get_nodes_in_group(Constants.unit_group(int(f))):
			if not is_instance_valid(u):
				continue
			var unit := u as Unit
			if unit == null or unit.is_dead():
				continue
			out.append(unit)
	return out

static func _restore_resources(src: Dictionary) -> void:
	for f in src:
		var row: Dictionary = src[f]
		for t in row:
			ResourceManager.set_amount(int(f), int(t), float(row[t]))


## Изученное возвращается ТЕМ ЖЕ путём, каким его выдаёт кузница
## (GameManager.grant_research): бонусы фракции пересчитываются из таблиц, а не
## читаются из файла. Иначе правка баланса в forge_config не доехала бы до
## загруженной партии, и две одинаковые партии отличались бы историей
static func _restore_research(src: Dictionary) -> void:
	for f in src:
		for id in (src[f] as Array):
			# finish_research применяет узел БЕЗ списания цены — ровно то, что
			# нужно: за него уже заплачено в сохранённой партии
			GameManager.finish_research(int(f), String(id))

## Отряды создаются ЗАНОВО, и их номера меняются: старый id 7 может быть занят.
## Поэтому возвращается карта «старый id → новый», по ней бойцы и разбираются
static func _restore_squads(src: Array) -> Dictionary:
	var map: Dictionary = {}
	for row in src:
		var d: Dictionary = row
		var sid: int = GameManager.new_squad(int(d["faction"]), String(d["type"]))
		var sq: Dictionary = GameManager.squads[sid]
		sq["kills"]   = int(d.get("kills", 0))
		sq["level"]   = int(d.get("level", 0))
		# Старая шкала (7-я ступень — легенда): легенда остаётся легендой
		var vs: int = int(d.get("vet_scale", 7))
		if vs < _UCfg.LEGEND_TIER and int(sq["level"]) >= vs:
			sq["level"] = _UCfg.LEGEND_TIER
		elif vs > _UCfg.LEGEND_TIER and int(sq["level"]) > 0:
			# Шкала 9 ступеней + легенда → 6 рангов + легенда (ТЗ 27.11.2026):
			# легенда остаётся легендой, ступень — в ранг той же доли шкалы;
			# накопленные прибавки едут числами в bonuses, счёт убийств — как был
			if int(sq["level"]) >= vs:
				sq["level"] = _UCfg.LEGEND_TIER
			else:
				sq["level"] = clampi(int(ceil(float(int(sq["level"]) * (_UCfg.LEGEND_TIER - 1)) / float(vs - 1))), 1, _UCfg.LEGEND_TIER - 1)
		sq["pending"] = int(d.get("pending", 0))
		sq["chosen"]  = (d.get("chosen", []) as Array).duplicate()
		sq["bonuses"] = (d.get("bonuses", {}) as Dictionary).duplicate()
		var ab: Dictionary = {}
		for k in (d.get("abilities", []) as Array):
			ab[String(k)] = true
		sq["abilities"] = ab
		if bool(d.get("home_guard", false)):
			sq["home_guard"] = true
		if bool(d.get("elite", false)):
			sq["elite"] = true
			sq["elite_lvl"] = maxi(1, int(d.get("elite_lvl", 1)))
		if int(d.get("legend_extra", 0)) > 0:
			# Старые файлы с 7 ступенями — потолок LEGEND_EXTRA_MAX
			sq["legend_extra"] = mini(int(d.get("legend_extra", 0)), _UCfg.LEGEND_EXTRA_MAX)
		if bool(d.get("boss", false)):
			sq["boss"] = true
		if int(d.get("gar_roof", -1)) >= 0:
			sq["gar_roof_load"] = int(d.get("gar_roof", -1))
		map[int(d["id"])] = sid
	return map

## Возвращает восстановленные постройки В ПОРЯДКЕ ФАЙЛА (null — строка не
## собралась): по этим индексам гарнизон садится обратно к своему хозяину
static func _restore_buildings(main: Node, src: Array) -> Array:
	var made: Array = []
	for row in src:
		var d: Dictionary = row
		var b: Building = _make_building(String(d["id"]))
		if b == null:
			made.append(null)
			continue
		b.faction = int(d["faction"])
		var lair: Dictionary = d.get("lair", {})
		# Замороженный пень: признак ДО add_child — отложенные спавны _ready
		# лягут в счётчики; сами счётчики — ПОСЛЕ них (отложенный вызов встаёт
		# в очередь позже, чем очередь _ready)
		if not lair.is_empty() and bool(lair.get("frozen", false)) and b.has_method("freeze"):
			b.call("freeze")
		# Пень из слепка: его стая уже в слепке (TrollLair._start_gnoll_pack),
		# оживший — снова запечатан (ТЗ 31.10.2026)
		if not lair.is_empty():
			b.set("from_save", true)
			b.set("sealed", bool(lair.get("sealed", false)))
		main.world_add(b)
		b.global_position = d["pos"] as Vector3
		# Запас жизни ставится ПОСЛЕ входа в дерево: _ready() здания сам берёт
		# максимум из конфига и затёр бы сохранённое число
		if int(d.get("fort", 0)) > 0 and b.has_method("fort_apply"):
			b.call("fort_apply", int(d.get("fort", 0)))
		if int(d.get("def", 0)) > 0 and b.has_method("def_apply"):
			b.call("def_apply", int(d.get("def", 0)), false)
		if b.has_method("apply_tower_kind"):
			# Вид башни; файл без поля — башня уже стояла: первой смены не ждёт
			b.set("tower_kind", String(d.get("tkind", "")))
			b.set("_roof_ever", true)
		# Старый файл поля не знает — баллисты нет (умолчание −1)
		if int(d.get("ballista", -1)) >= 0 and b.has_method("ballista_apply"):
			b.call("ballista_apply", true, int(d.get("ballista", 0)))
		b.current_health = float(d.get("hp", b.max_health))
		# Раненая постройка из сохранения сразу с полоской (ТЗ 14.10, п. 5)
		if b.has_method("refresh_hp_bar"):
			b.refresh_hp_bar()
		if not lair.is_empty():
			if int(lair.get("side", -1)) >= 0:
				b.set("side_faction", int(lair.get("side", -1)))
			if bool(lair.get("frozen", false)):
				b.call_deferred("restore_virtual", int(lair.get("vt", 0)), int(lair.get("vg", 0)),
					int(lair.get("vb", 0)), int(lair.get("vs", 0)))
		if _OptSave.save_jobs:
			_restore_jobs(b, d)
		made.append(b)
	return made

## Фабрика зданий по id. ЗДЕСЬ ЖЕ, А НЕ В ConstructionSite: та строит только то,
## что можно заказать рабочим, а сохранение обязано вернуть и хижину гоблинов,
## и городской центр — всё, что вообще стоит на карте
static func _make_building(id: String) -> Building:
	match id:
		"castle":     return Castle.new()
		"barracks":   return Barracks.new()
		"smithy":     return Smithy.new()
		"mine":       return Mine.new()
		"citadel":    return load("res://scripts/fort/Citadel.gd").new()
		"archery":    return load("res://scripts/Archery.gd").new()
		"stable":     return load("res://scripts/Stable.gd").new()
		"siege_workshop": return load("res://scripts/SiegeWorkshop.gd").new()
		"tower":      return load("res://scripts/Tower.gd").new()
		"town_center": return load("res://scripts/TownCenter.gd").new()
		"goblin_hut": return load("res://scripts/goblin/GoblinHut.gd").new()
		"goblin_chief_hut": return load("res://scripts/goblin/GoblinChiefHut.gd").new()
		"troll_lair": return load("res://scripts/goblin/TrollLair.gd").new()
		"market":     return load("res://scripts/Market.gd").new()
		"storehouse": return load("res://scripts/Storehouse.gd").new()
		"goblin_forge": return load("res://scripts/economy/goblin_forge/GoblinForge.gd").new()
	# Три дома — один скрипт, картинка по ключу (House.variant_id)
	if _UCfg.is_house(id):
		var h: Building = load("res://scripts/House.gd").new()
		h.variant_id = id
		return h
	# Всё, что строит рабочий и чего нет в списке выше (ТЗ 16.11.2026: овцеферма
	# `sheep_pen` в файл писалась, а фабрика её не знала — загон пропадал, фермеры
	# оставались стоять). Общая фабрика стройплощадки — один источник на будущее
	return load("res://scripts/ConstructionSite.gd").make_building(id)

## Бойцы разбираются из колонок. Порядок восстановления внутри отряда тот же,
## в каком они лежали при снятии слепка, — а значит и знаменосец достанется
## тому же бойцу (его выбирает разметка, см. GameManager._assign_bearer)
static func _restore_units(main: Node, src: Dictionary, sid_map: Dictionary,
		blds: Array = [], sites: Array = []) -> void:
	var types: Array = src.get("types", []) as Array
	var col_type: PackedInt32Array = src.get("type", PackedInt32Array())
	var col_fac:  PackedInt32Array = src.get("faction", PackedInt32Array())
	var col_sid:  PackedInt32Array = src.get("squad", PackedInt32Array())
	var col_pos:  PackedFloat32Array = src.get("pos", PackedFloat32Array())
	var col_hp:   PackedFloat32Array = src.get("hp", PackedFloat32Array())
	# Старые файлы колонки хозяев не знают — тогда все на карте
	var col_host: PackedInt32Array = src.get("host", PackedInt32Array())
	var n: int = col_type.size()
	# Гарнизон садится обратно ПОСЛЕ того, как собран весь отряд: garrison_now
	# зачисляет отряд целиком, а не по одному бойцу. Ключ — «хозяин|отряд»
	var seats: Dictionary = {}
	for i in range(n):
		if i < col_host.size() and col_host[i] >= 0 and sid_map.has(col_sid[i]):
			seats["%d|%d" % [col_host[i], int(sid_map[col_sid[i]])]] = [col_host[i], int(sid_map[col_sid[i]])]
	var made: Array = []
	made.resize(n)
	for i in range(n):
		var tname: String = String(types[col_type[i]]) if col_type[i] < types.size() else ""
		var scene: PackedScene = Building.PRELOAD_SCENES.get(tname)
		if scene == null:
			continue
		if tname == "monk" and _GSSave.no_monk():
			continue
		var u: Unit = scene.instantiate()
		u.faction = col_fac[i]
		main.world_add(u)
		u.global_position = Vector3(col_pos[i * 3], col_pos[i * 3 + 1], col_pos[i * 3 + 2])
		u.sync_row()
		var old_sid: int = col_sid[i]
		if sid_map.has(old_sid):
			var new_sid: int = int(sid_map[old_sid])
			GameManager.add_to_squad(new_sid, u)
			# Ветеранские прибавки выдаются ТЕМ ЖЕ путём, каким их получает
			# пополнение из замка: сохранённый список наград отряда уже лежит
			# в его записи, и второй реализации раздачи заводить нельзя
			GameManager.apply_squad_bonuses_to(new_sid, u)
		# Запас жизни — ПОСЛЕ наград: награда на здоровье поднимает и максимум,
		# и текущее, и порядок наоборот затёр бы сохранённые раны
		u.current_health = minf(float(col_hp[i]), u.max_health)
		made[i] = u
	for old_sid in sid_map:
		GameManager.refresh_squad_banner(int(sid_map[old_sid]))
	# ── ГАРНИЗОН — ОБРАТНО К ХОЗЯИНУ (15.09.2026) ───────────────────────────
	# Тем же путём, что стартовая оборона ИИ: отряд уже стоит в точке здания
	# (так его и сняли), garrison_now зачисляет его внутрь без марша к воротам
	for key in seats:
		var pair: Array = seats[key]
		var hi: int = int(pair[0])
		if hi < 0 or hi >= blds.size():
			continue
		var host := blds[hi] as Castle
		if host == null or not is_instance_valid(host):
			continue
		var gsq: Variant = GameManager.squads.get(int(pair[1]))
		var groof: int = -1
		if gsq != null:
			groof = int((gsq as Dictionary).get("gar_roof_load", -1))
			(gsq as Dictionary).erase("gar_roof_load")
		host.garrison_now(int(pair[1]), groof)
	# Артель рудника — обратно внутрь (без места или чужой рудник — остаётся у стены)
	for i in range(n):
		if i >= col_host.size() or col_host[i] < 0 or col_host[i] >= blds.size() or made[i] == null:
			continue
		var mine := blds[col_host[i]] as Mine
		var wu := made[i] as Worker
		if mine == null or wu == null or not is_instance_valid(mine):
			continue
		if int(wu.faction) == int(mine.faction) and mine.has_room() and not mine.needs_repair():
			mine._absorb(wu)
	_restore_orders(src, made, col_host, blds, sites)
	last_made_units = made

## ── ПРИКАЗЫ, ЦЕЛИ И РАБОТА — ОБРАТНО (ТЗ 02.11.2026) ────────────────────────
## Раньше «после загрузки войско стоит»: приказ ссылается на узел цели, а узлы
## после загрузки другие. Теперь цель лежит в файле НОМЕРОМ строки бойца или
## постройки, и приказ выдаётся заново теми же командами, какими его отдают
## игрок и ИИ: стойка → рабочему его дело (жила, стройка, загон, груз) →
## дерущимся цель (с замком игрока, если он был) → идущим точка хода. Пост
## строя возвращается всем — стоящий отряд держит то место, где его оставили.
## Укрытые в зданиях приказов не получают: их выпустит гарнизон
static func _restore_orders(src: Dictionary, made: Array, col_host: PackedInt32Array,
		blds: Array, sites: Array) -> void:
	var col_state: PackedInt32Array = src.get("state", PackedInt32Array())
	if col_state.is_empty():
		return
	var col_tgt: PackedInt32Array = src.get("tgt", PackedInt32Array())
	var col_flags: PackedInt32Array = src.get("flags", PackedInt32Array())
	var col_mt: PackedFloat32Array = src.get("mt", PackedFloat32Array())
	var col_post: PackedFloat32Array = src.get("post", PackedFloat32Array())
	var stances: Array = src.get("stances", [])
	var col_stance: PackedInt32Array = src.get("stance", PackedInt32Array())
	var col_job: PackedInt32Array = src.get("job", PackedInt32Array())
	var col_jpos: PackedFloat32Array = src.get("jpos", PackedFloat32Array())
	var col_jref: PackedInt32Array = src.get("jref", PackedInt32Array())
	var col_carry: PackedFloat32Array = src.get("carry", PackedFloat32Array())
	# Очередь строек: плоский столбец «N, номера…» — смещение строки по префиксу
	var col_bq: PackedInt32Array = src.get("bq", PackedInt32Array())
	var bq_at := PackedInt32Array()
	bq_at.resize(made.size())
	bq_at.fill(-1)
	var bq_k: int = 0
	for bi in range(made.size()):
		if bq_k >= col_bq.size():
			break
		bq_at[bi] = bq_k
		bq_k += 1 + maxi(col_bq[bq_k], 0)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	# Жилы — по клетке точки (мир пересеян тем же зерном, точки совпадают)
	var res_cell: Dictionary = {}
	var pens: Array = []
	if tree != null:
		for rn in tree.get_nodes_in_group("resource_nodes"):
			if is_instance_valid(rn):
				var gp: Vector3 = (rn as Node3D).global_position
				res_cell[Vector2i(roundi(gp.x * 4.0), roundi(gp.z * 4.0))] = rn
		pens = tree.get_nodes_in_group("sheep_pens")
	for i in range(made.size()):
		var raw: Variant = made[i]
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u.is_dead() or (i < col_host.size() and col_host[i] >= 0):
			continue
		if i < col_stance.size() and col_stance[i] < stances.size():
			var stn: String = String(stances[col_stance[i]])
			if stn != "" and stn != String(u.stance):
				u.set_stance(stn)
		if col_post.size() >= i * 3 + 3:
			var pp := Vector3(col_post[i * 3], col_post[i * 3 + 1], col_post[i * 3 + 2])
			if pp != Vector3.ZERO:
				u.post_pos = pp
		var fl: int = col_flags[i] if i < col_flags.size() else 0
		var st: int = col_state[i]
		# ── РАБОЧИЙ ──
		var w := u as Worker
		if w != null and i < col_job.size():
			if col_carry.size() >= i * 2 + 2 and col_carry[i * 2] > 0.0:
				w.carrying_amount = col_carry[i * 2]
				w.carrying_type = int(col_carry[i * 2 + 1])
			var jp := Vector3(col_jpos[i * 3], col_jpos[i * 3 + 1], col_jpos[i * 3 + 2])
			match col_job[i]:
				1:
					var rn2: Variant = res_cell.get(Vector2i(roundi(jp.x * 4.0), roundi(jp.z * 4.0)))
					if rn2 == null:
						rn2 = _nearest_res(tree, jp, int(col_jref[i]))
					if rn2 != null:
						w.command_gather(rn2 as ResourceNode)
						continue
				2:
					var si: int = col_jref[i]
					if si >= 0 and si < sites.size() and is_instance_valid(sites[si]):
						w.command_build(sites[si])
						var bk: int = bq_at[i] if i < bq_at.size() else -1
						if bk >= 0 and bk < col_bq.size():
							for qk in range(col_bq[bk]):
								var qi: int = col_bq[bk + 1 + qk] if bk + 1 + qk < col_bq.size() else -1
								if qi >= 0 and qi < sites.size() and is_instance_valid(sites[qi]):
									w.command_build(sites[qi], true)
						continue
				3:
					var best: Node3D = null
					var bd := 9.0
					for p in pens:
						if is_instance_valid(p) and (p as Node3D).global_position.distance_to(jp) < bd:
							bd = (p as Node3D).global_position.distance_to(jp)
							best = p
					if best != null:
						w.command_farm_pen(best)
						continue
		# ── БОЙ ──
		var tg: int = col_tgt[i] if i < col_tgt.size() else -1
		var target: Node3D = null
		if tg >= 0 and tg < made.size():
			var tr: Variant = made[tg]
			if tr != null and is_instance_valid(tr) and not (tr as Unit).is_dead():
				target = tr
		elif tg <= -2:
			var bi: int = -tg - 2
			if bi < blds.size() and blds[bi] != null and is_instance_valid(blds[bi]):
				target = blds[bi]
		var lock: bool = (fl & 1) != 0
		if target != null and (st == Unit.State.ATTACKING or lock):
			u.command_attack(target, true, false, lock)
			continue
		# ── ХОД ──
		if st == Unit.State.MOVING and col_mt.size() >= i * 3 + 3:
			var mt := Vector3(col_mt[i * 3], col_mt[i * 3 + 1], col_mt[i * 3 + 2])
			# ── ИДЁМ К ПОСТУ, А НЕ К УГЛУ ДОРОГИ (18.12.2026, load_march_to_post) ──
			# move_target на марше — текущий угол маршрута (вход в брод, обход), а
			# command_move делает свою цель ПОСТОМ: после загрузки сейва, снятого
			# на переправе, посты отряда ложились в одну точку (сосед 0.08 м) и
			# отряд собирался в комок. Конечная точка приказа — сохранённый пост
			if _OptSave.load_march_to_post and col_post.size() >= i * 3 + 3:
				var pp2 := Vector3(col_post[i * 3], col_post[i * 3 + 1], col_post[i * 3 + 2])
				if pp2 != Vector3.ZERO:
					mt = pp2
			if mt.distance_to(u.global_position) > 1.0:
				u.command_move(mt, false, Vector3.ZERO, (fl & 4) != 0,
					u.faction == Constants.FACTION_PLAYER, (fl & 2) != 0)

## Ближайшая жила того же рода в пределах 30 м (куча могла сменить кусок-якорь)
static func _nearest_res(tree: SceneTree, p: Vector3, rtype: int) -> Variant:
	if tree == null:
		return null
	var best: Variant = null
	var bd := 900.0
	for rn in tree.get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(rn):
			continue
		var r := rn as ResourceNode
		if rtype >= 0 and int(r.resource_type) != rtype:
			continue
		var d: float = r.global_position.distance_squared_to(p)
		if d < bd:
			bd = d
			best = r
	return best
