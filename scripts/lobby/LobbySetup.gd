extends RefCounted
## ── ЛОББИ: 4 СЛОТА И КОМАНДЫ 1–4 (ТЗ 03.12 и 05.12.2026, ручка perf_config.lobby_slots) ──
## Модель состава партии: 4 слота (Игрок / Компьютер / Пусто) и команды 1–4.
## Состояние — статика: оно нужно меню ДО того, как поднимется сцена партии,
## и переживает смену сцены (как сложность, game_difficulty_config).
##
## КАЖДЫЙ ЗАНЯТЫЙ СЛОТ — СВОЯ СТОРОНА (решение владельца 05.12.2026): первый
## Игрок — FACTION_PLAYER (0, этот ПК / хост), первый Компьютер — FACTION_ENEMY
## (1, красный), остальные занятые слоты по порядку — фракции 4 и 5
## (Constants.FACTION_SIDE3/4): второй Компьютер или второй Игрок (сетевой
## клиент, ручка net_play). Орда — вне слотов, враг всем.
## С ручкой lobby_alliances (ВКЛ) команды применяются к бою: одна команда —
## союз (нет огня по своим, общий туман, общая победа). Без lobby_slots
## лобби нет вовсе — партия классическая.
##
## Умолчание = классическая игра: слот 1 — Игрок, команда 1; слот 2 —
## Компьютер, команда 2; слоты 3–4 пусты.

const KIND_EMPTY := 0
const KIND_PLAYER := 1
const KIND_AI := 2
const KIND_LABELS := ["Пусто", "Игрок", "Компьютер"]

const SLOT_COUNT := 4
const TEAM_COUNT := 4
const SAVE_PATH := "user://lobby.cfg"

## Фракции партии, которые раздаются слотам (Constants.FACTION_*)
const FACTION_PLAYER := 0
const FACTION_ENEMY := 1
const FACTION_GOBLINS := 2
const FACTION_SIDE3 := 4
const FACTION_SIDE4 := 5
const _OptLb := preload("res://scripts/perf_config.gd")

## [{kind, team}] — team 1..4
static var slots: Array = []
## Стенды: состав задан руками — старт партии файл не читает
static var skip_load: bool = false
## Размер карты, выбранный в лобби (ТЗ 06.12.2026): 1.0 — обычная, иначе
## lobby_map_scale; 0 — авто (классика — coop_map_scale, кооп/команды —
## lobby_map_scale). reset_defaults возвращает авто
static var map_scale: float = 0.0
## Орда гоблинов в партии (ТЗ 09.12.2026, п. 10: выбор противника). false —
## деревни и волн нет (perf_config.goblin_village гасится на эту партию)
static var horde: bool = true
static var _village_saved: int = -1

static func reset_defaults() -> void:
	map_scale = 0.0
	horde = true
	slots = [
		{"kind": KIND_PLAYER, "team": 1},
		{"kind": KIND_AI, "team": 2},
		{"kind": KIND_EMPTY, "team": 3},
		{"kind": KIND_EMPTY, "team": 4},
	]

static func _ensure() -> void:
	if slots.size() != SLOT_COUNT:
		reset_defaults()

static func kind(i: int) -> int:
	_ensure()
	return int((slots[i] as Dictionary)["kind"])

static func team(i: int) -> int:
	_ensure()
	return int((slots[i] as Dictionary)["team"])

static func set_kind(i: int, k: int) -> void:
	_ensure()
	if i < 0 or i >= SLOT_COUNT:
		return
	(slots[i] as Dictionary)["kind"] = clampi(k, KIND_EMPTY, KIND_AI)

static func set_team(i: int, t: int) -> void:
	_ensure()
	if i < 0 or i >= SLOT_COUNT:
		return
	(slots[i] as Dictionary)["team"] = clampi(t, 1, TEAM_COUNT)

static func occupied() -> Array:
	_ensure()
	var out: Array = []
	for i in SLOT_COUNT:
		if kind(i) != KIND_EMPTY:
			out.append(i)
	return out

static func teams_used() -> Array:
	var out: Array = []
	for i in occupied():
		var t: int = team(i)
		if not out.has(t):
			out.append(t)
	out.sort()
	return out

## Режим партии по командам: «команда против команды» или «все в одной
## команде — кооп против орды»
static func mode_label() -> String:
	var tu: Array = teams_used()
	if occupied().size() <= 1:
		return "одиночка против орды"
	if tu.size() == 1:
		return "кооп против орды"
	var names := PackedStringArray()
	for t in tu:
		names.append("К%d" % int(t))
	return "команды: " + " vs ".join(names)

## Ошибки состава (пусто — состав годен). Ровно один Игрок на ПК; второй и
## следующие Игроки — сетевые клиенты, они разрешены только с ручкой net_play
static func validate() -> Array:
	_ensure()
	var errs: Array = []
	var players: int = 0
	for i in SLOT_COUNT:
		if kind(i) == KIND_PLAYER:
			players += 1
	if players == 0:
		errs.append("нужен хотя бы один Игрок")
	elif players > 1 and not _OptLb.net_play:
		errs.append("второй Игрок — только по сети: «Создать» ждёт его")
	return errs

## Слот → фракция партии. Первый Игрок — FACTION_PLAYER, первый Компьютер —
## FACTION_ENEMY, остальные занятые слоты по порядку — FACTION_SIDE3, SIDE4.
## Пустой слот — -1
static func slot_faction(i: int) -> int:
	_ensure()
	var seen_p: bool = false
	var seen_ai: bool = false
	var extra: Array = [FACTION_SIDE3, FACTION_SIDE4]
	for j in SLOT_COUNT:
		var k: int = kind(j)
		var f: int = -1
		if k == KIND_PLAYER and not seen_p:
			seen_p = true
			f = FACTION_PLAYER
		elif k == KIND_AI and not seen_ai:
			seen_ai = true
			f = FACTION_ENEMY
		elif k != KIND_EMPTY and not extra.is_empty():
			f = int(extra.pop_front())
		if j == i:
			return f
	return -1

## Слот фракции (-1 — фракции нет в составе)
static func slot_of_faction(f: int) -> int:
	for i in SLOT_COUNT:
		if kind(i) != KIND_EMPTY and slot_faction(i) == f:
			return i
	return -1

## Фракции слотов 3–4 (4/5), заведённые составом
static func extra_factions() -> Array:
	var out: Array = []
	for i in occupied():
		var f: int = slot_faction(i)
		if f == FACTION_SIDE3 or f == FACTION_SIDE4:
			out.append(f)
	out.sort()
	return out

## Фракции под Компьютером (EnemyAI)
static func ai_factions() -> Array:
	var out: Array = []
	for i in occupied():
		if kind(i) == KIND_AI:
			out.append(slot_faction(i))
	out.sort()
	return out

## Фракции сетевых Игроков (второй и следующие Игроки)
static func remote_player_factions() -> Array:
	var out: Array = []
	for i in occupied():
		var f: int = slot_faction(i)
		if kind(i) == KIND_PLAYER and f != FACTION_PLAYER:
			out.append(f)
	out.sort()
	return out

## Есть ли в составе Компьютер на месте красного (без него красной базы нет)
static func has_red() -> bool:
	for i in occupied():
		if slot_faction(i) == FACTION_ENEMY:
			return true
	return false

## Фракции одной команды с f (включая её саму); орда — только сама
static func team_factions(f: int) -> Array:
	var t: int = team_of_faction(f)
	if t <= 0:
		return [f]
	var out: Array = []
	for i in occupied():
		if team(i) == t:
			out.append(slot_faction(i))
	out.sort()
	return out

## Слепок состава (сейв и сетевое рукопожатие)
static func snapshot() -> Array:
	_ensure()
	return slots.duplicate(true)

static func restore(src: Array) -> void:
	reset_defaults()
	for i in mini(src.size(), SLOT_COUNT):
		var d: Dictionary = src[i]
		set_kind(i, int(d.get("kind", KIND_EMPTY)))
		set_team(i, int(d.get("team", i + 1)))

## Команда фракции (0 — вне слотов: орда, неизвестная фракция)
static func team_of_faction(f: int) -> int:
	for i in SLOT_COUNT:
		if kind(i) != KIND_EMPTY and slot_faction(i) == f:
			return team(i)
	return 0

## Союзники ли две фракции по лобби. Орда (вне слотов) — враг всем
static func allied(fa: int, fb: int) -> bool:
	if fa == fb:
		return true
	var ta: int = team_of_faction(fa)
	var tb: int = team_of_faction(fb)
	return ta > 0 and ta == tb

## Состав совпадает с нынешней игрой (Игрок и Компьютер в разных командах,
## остальные слоты пусты)
static func is_classic() -> bool:
	_ensure()
	return kind(0) == KIND_PLAYER and kind(1) == KIND_AI and kind(2) == KIND_EMPTY \
		and kind(3) == KIND_EMPTY and team(0) != team(1)

static func describe() -> String:
	_ensure()
	var parts := PackedStringArray()
	for i in SLOT_COUNT:
		var k: int = kind(i)
		if k == KIND_EMPTY:
			parts.append("%d: пусто" % (i + 1))
		else:
			parts.append("%d: %s (К%d)" % [i + 1, KIND_LABELS[k], team(i)])
	return "; ".join(parts) + " · " + mode_label()

static func save() -> void:
	_ensure()
	var cf := ConfigFile.new()
	for i in SLOT_COUNT:
		cf.set_value("slot%d" % i, "kind", kind(i))
		cf.set_value("slot%d" % i, "team", team(i))
	cf.set_value("map", "scale", map_scale)
	cf.set_value("map", "horde", horde)
	cf.save(SAVE_PATH)

## Включить/выключить деревню орды на эту партию по выбору меню. Исходное
## значение ручки запоминается, когда орду гасит меню: партия «с ордой» после
## партии «без орды» возвращает его; с ордой ручка не трогается вовсе
static func apply_horde_knob() -> void:
	if not horde:
		if _village_saved < 0:
			_village_saved = 1 if _OptLb.goblin_village else 0
		_OptLb.goblin_village = false
	elif _village_saved >= 0:
		_OptLb.goblin_village = _village_saved == 1
		_village_saved = -1

## Страница «Мультиплеер» меню: состав и карта с диска (нет файла — классика
## и большая карта). Старт партии файл НЕ читает: состав — то, что в памяти
static func load_saved() -> void:
	reset_defaults()
	map_scale = _OptLb.lobby_map_scale
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	map_scale = float(cf.get_value("map", "scale", map_scale))
	horde = bool(cf.get_value("map", "horde", true))
	for i in SLOT_COUNT:
		set_kind(i, int(cf.get_value("slot%d" % i, "kind", kind(i))))
		set_team(i, int(cf.get_value("slot%d" % i, "team", team(i))))
