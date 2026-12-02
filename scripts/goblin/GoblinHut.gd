extends Castle

## ═══════════════════════════════════════════════════════════════════════════
## ХИЖИНА ГОБЛИНОВ
## ═══════════════════════════════════════════════════════════════════════════
## НАСЛЕДУЕТ ЗАМОК, И ЭТО ГЛАВНОЕ РЕШЕНИЕ ЗДЕСЬ.
##
## Задание требует от хижины ровно того, что Замок уже умеет и что стоило этому
## проекту нескольких проходов отладки: принять разбитый отряд, спрятать его с
## карты, лечить раны, ДОУКОМПЛЕКТОВАТЬ до полного состава и выпустить наружу
## через ворота у нарисованной двери. Плюс к этому — весь общий обвес здания:
## полоска здоровья, пелена тумана, руины на месте гибели, эвакуация гарнизона
## при разрушении.
##
## Написать это заново значило бы завести вторую реализацию гарнизона со своими
## болезнями — а первая уже вылечена (софтлок «отряд марширует на месте у
## ворот», раскол отряда при отмене приказа, ghosts после сноса замка). Поэтому
## наследование, а от Замка отключается только то, что хижине не подходит:
## склад ресурсов (у гоблинов нет рабочих) и золотой доход (у них еда).
##
## Проверено, что подмена безопасна: `is Castle` встречается в пяти местах, и
## все они ограничены либо группой player_buildings, либо enemy_buildings, либо
## явной проверкой faction == FACTION_PLAYER. Хижина лежит в goblin_buildings.

const _UCfgH  := preload("res://scripts/unit_stats_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _OptGR := preload("res://scripts/perf_config.gd")

const SPRITE := "res://assets/factions/Goblin/Goblins building/Goblin Hut.png"


## Замок вынес настройку полей в _configure() именно ради этого наследника:
## _ready() у него общий, а всё, что у хижины своё, заменяется здесь
func _configure() -> void:
	building_id  = "goblin_hut"
	# Картинки в цветовых наборах людей у хижины нет, поэтому она берётся
	# запасным путём sprite_path (см. Building._maybe_load_building_sprite)
	sprite_path  = SPRITE
	max_health   = _UCfgH.building_stat("goblin_hut", "max_hp", 600.0)
	build_size   = _UCfgH.building_size("goblin_hut", Vector3(4.0, 3.5, 4.0))
	display_name = String(_UCfgH.building_cfg("goblin_hut").get("name", "Хижина гоблинов"))
	# СКЛАДА НЕТ: у гоблинов нет рабочих, а регистрация точки сдачи заставила бы
	# чужих рабочих считать хижину своей свалкой
	is_dropoff   = false
	squad_size   = 1
	squad_cols   = 4
	squad_spacing = _GobCfg.SQUAD_SPACING
	spawn_offset = Vector3(0.0, 0.0, HUT_GATE)

## Ворота ближе, чем у замка: хижина втрое меньше
const HUT_GATE := 3.2

## ── ДЫМ ИЗ ТРУБЫ ───────────────────────────────────────────────────────────
## Goblin Hut.png — не одна картинка, а лента из двенадцати кадров 256x256.
## Здание рисуется тем же шейдером, что и растения, и умеет их листать; раньше
## сюда жёстко передавался ноль кадров в секунду, и хижина навсегда замирала на
## первом кадре — дым стоял столбом. Фаза у каждой хижины своя (см.
## Building.sprite_frame_phase), иначе вся деревня пыхтит в один такт
func sprite_fps() -> float:
	return _GobCfg.HUT_SMOKE_FPS

## Пепелище в размер РИСУНКА хижины (ТЗ 13.11.2026, ночь): хижина нарисована
## вдвое крупнее своей коробки, а общая «домовая» руина считается от коробки —
## на месте большого шатра оставался крошечный обломок
## 14.11.2026: 1.7 вышло крупнее живого шатра — число в perf_config.goblin_ruin_scale
func ruin_scale() -> float:
	var k: float = float(_OptGR.goblin_ruin_scale)
	# 01.12.2026: крупные постройки орды (дом вождя, кузница) — пепелище крупнее
	if _OptGR.goblin_ruin_sprite and building_id != "goblin_hut":
		k *= float(_OptGR.goblin_ruin_big_mult)
	return k

## 01.12.2026 (владелец): своё пепелище орды — обугленные брёвна
## (Tiny Swords, Goblin_House_Destroyed) вместо людского House_Destroyed;
## у хижины, дома вождя и кузницы. Ручка perf_config.goblin_ruin_sprite
const RUIN_SPRITE := "res://assets/factions/Goblin/Goblins building/Goblin_House_Destroyed.png"

func ruin_sprite_override() -> String:
	return RUIN_SPRITE if _OptGR.goblin_ruin_sprite else ""

## Не дальше периметра рисунка — см. Building.gate_depth
func gate_depth() -> float:
	if _draw_half_w >= 0.0:
		return minf(HUT_GATE, _draw_half_w + GATE_CLEARANCE)
	return HUT_GATE

## ЗАМКОВОЙ МОДЕЛИ У ХИЖИНЫ НЕТ. База Castle грузит castle.glb; здесь нужен
## только коллайдер и запасной примитив — картинку положит поверх
## Building._maybe_load_building_sprite
func _build_visual() -> void:
	# Форму попадания заводит база — её потом подгоняют под рисунок хижины
	# (см. Building._add_pick_shape / _fit_pick_to_sprite). Хижина нарисована
	# вдвое выше своей коробки, и без этой подгонки клик в её крышу пролетал
	# над коробкой в землю за домом
	_add_pick_shape()
	_build_procedural_visual()
	selection_ring = make_selection_marker()
	add_child(selection_ring)

## ── ДОХОДА И ГАРНИЗОНА У ХИЖИНЫ БОЛЬШЕ НЕТ (ТЗ 11.10.2026, часть 2) ────────
## Еду теперь начисляет вожак (GoblinAI._economy_tick) по числу ЖИВЫХ хижин и
## главной хаты — одной формулой с ростом и содержанием, а не десятью
## таймерами. Гарнизон хижины (приём разбитого отряда, лечение и БЕСПЛАТНОЕ
## доукомплектование до уставного штата) снят: он рождал бойцов без цены и
## без потолка и раздувал дозоры из 6 всадников до 50. Механизм замка не
## тронут — у хижины просто ноль мест
func garrison_limit() -> int:
	return 0

func garrison_accepts(_unit_type: String) -> bool:
	return false

## Хижине покадровый тик не нужен: ни очереди, ни дохода
func _needs_tick() -> bool:
	return false
