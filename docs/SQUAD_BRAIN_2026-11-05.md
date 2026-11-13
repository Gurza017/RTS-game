# «Мозг» отряда: как копейщик думает, ищет цель и дерётся (05.11.2026)

Технический разбор по ТЗ 05.11.2026 (второе письмо, п. 5). Только чтение кода,
ничего не менялось. Все имена и номера строк сверены с рабочей копией на
05.11.2026 (`scripts/Unit.gd` 11714 строк, `scripts/GameManager.gd` 13881,
`csharp/ArmyCore.cs` 8273, `scripts/SquadCommander.gd` 1881,
`scripts/army/SquadBox.gd` 841). Строки сдвинутся при любой правке — ищите по
имени функции.

**Важная оговорка о ручках.** Часть механик, описанных в CLAUDE.md как
действующие, в `scripts/perf_config.gd` сейчас ВЫКЛЮЧЕНА и в партии не
работает: `box_front = false` (коробка отряда, строка 738), `batch_combat =
false` (380), `squad_matrix = false` (359), `hold_answer_flank = false` (1115),
`approach_autopilot = true` (436) — включён. Везде ниже помечено, что
действует, а что лежит мёртвым кодом.

---

## Оглавление

1. [Тики: кто, когда и сколько раз в секунду думает](#1-тики)
   - 1.1 Кадр `GameManager._physics_process_timed` по порядку
   - 1.2 Шардирование и личная частота бойца
   - 1.3 Что за бойца считает ядро C#, что — GDScript
   - 1.4 Диспетчер `Unit.tick_physics`
   - 1.5 Отрядные обходы хвоста кадра и их частоты
   - 1.6 Визуальный тик
   - 1.7 Сводная таблица частот
2. [Скан пространства](#2-скан-пространства)
   - 2.1 Сетка соседей ядра
   - 2.2 Три функции поиска и как решаются ничьи
   - 2.3 Радиусы копейщика
   - 2.4 Лес и туман
   - 2.5 Отрядный кэш цели и знаменосец
   - 2.6 «Перед фронтом», «вольно ищет сам», коридор отряда
3. [Выбор цели и приоритеты](#3-выбор-цели-и-приоритеты)
   - 3.1 Три приоритета
   - 3.2 Приказ игрока ПКМ: замок, `squad_pick_member`, раскладка по фронту
   - 3.3 Заслон телом и сцепка
   - 3.4 Авто-агро: полный разбор `_check_auto_aggro`
   - 3.5 Ответ на удар (`take_damage`)
   - 3.6 Стойки: что разрешено в «Атаке» и «Защите»
   - 3.7 Фаланга: ход стены и запрет инициативы
   - 3.8 Коробка отряда (выключена)
   - 3.9 Дрёма перезарядки
   - 3.10 Схема одного тика копейщика в ATTACKING (ASCII)
4. [Attack-Move [A]](#4-attack-move-a)
5. [После уничтожения цели](#5-после-уничтожения-цели)
6. [Другие рода войск — кратко](#6-другие-рода-войск)
7. [Узкие места и странности](#7-узкие-места-и-странности)
8. [Таблица «событие → реакция»](#8-событие--реакция)

---

## 1. Тики

### 1.1 Кадр `GameManager._physics_process_timed` по порядку

Файл `scripts/GameManager.gd`, строки 687-1013. Порядок важен: сетка строится
ДО бойцов, отрядные решения — ДО бойцов, шаг и разведение — ПОСЛЕ.

| № | Что | Где | Частота |
|---|---|---|---|
| 1 | Игровые часы `Unit.advance_game_clock`, экономика `eco_tick` | 692-693 | каждый физкадр |
| 2 | Пол сближения своих `army.set_ally_floor` (с `box_front=false` пол ВКЛЮЧЁН), очередь своих, детектор застревания марша | 697-707 | каждый физкадр |
| 3 | Пересборка лесной навигации, выталкивание запертых `_sweep_trapped` (порция `TRAP_BUDGET` 256 строк) | 709-712 | каждый физкадр |
| 4 | Делитель `army_tick_div` (=1 — тик армии каждый кадр) | 720-727 | — |
| 5 | **Сетка соседей** `army.rebuild_grid()` | 762 | каждый физкадр |
| 6 | Множитель отрядных сроков `_ttl_scale` (растяжение от 2500 бойцов до ×2) | 768 | каждый физкадр |
| 7 | **Коридоры отрядов** `_sweep_corridors` → `_recalc_corridor` | 771, 1455 | срок `CORRIDOR_TTL_MS` 200 на отряд, бюджет 64 отрядов/кадр, фаза `CORRIDOR_TTL_JITTER_MS` 67 |
| 8 | **С кем дерётся отряд** `_sweep_melee` → `_recalc_melee` | 775, 2296 | срок `MELEE_TTL_MS` 400 на отряд, бюджет 64 |
| 9 | Коробки `box.sweep()` | 781 | **выключено** (`box_front=false`) |
| 10 | Зонды `probes.tick()` | 784 | свои такты |
| 11 | Залпы лучников `_sweep_volleys` | 795 | раз в `VOLLEY_SWEEP_EVERY` 3 кадра |
| 12 | Радар стрелковых отрядов `_sweep_squad_radar`, трёхточечный РЛС марша `_sweep_march_radar` | 802-803 | `RADAR_INTERVAL_MS` 500 (2 Гц) на отряд; марш-РЛС `MARCH_RADAR_SEC` 5.0 |
| 13 | Матрицы отрядов `_advance_matrices` | 809 | **выключено** (`squad_matrix=false`) |
| 14 | **Дрёма перезарядки** `army.tick_snooze` + пробуждение `_atk_wake` | 824-838 | каждый физкадр, не шардируется |
| 15 | Число шардов `shards_for(active_units())` | 840 | — |
| 16 | Пакетный бой `army.batch_combat` | 842-848 | **выключено** (`batch_combat=false`) |
| 17 | **Обход бойцов**: `army.tick_rows(...)` → `Unit.tick_physics` | 855-889 | шард за кадр |
| 18 | Подача поз `_flush_poses` | 926 | каждый кадр |
| 19 | **Тыловой напор** `army.rear_press_pass` | 931-934 | каждый кадр, шарды |
| 20 | **Автопилот подхода** `army.autopilot_pass` (страж врага раз в 12 тактов, под `guard_3hz` — 20) | 939-944 | каждый кадр, шарды |
| 21 | **Пакетный шаг** `army.batch_move_queued` | 945-955 | каждый кадр |
| 22 | Пробуждения напора `_rear_wake` | 960-989 | по событиям |
| 23 | **Разведение** `army.batch_separation` | 996-1003 | каждый кадр, личный такт строки `SEP_INTERVAL` 0.067 с |
| 24 | Хвост `_physics_tail` (п. 1.5) | 1012, 1015 | свои такты |

### 1.2 Шардирование и личная частота бойца

`scripts/perf_config.gd:315` `shards_for(unit_count)`:

| Ходящих бойцов (`active_units`) | Шардов | Личный тик бойца при 60 Гц | Дельта за тик |
|---|---|---|---|
| ≤ 800 (`tick_shard_1_max`) | 1 | 60 Гц | 1/60 |
| ≤ 1200 (`tick_shard_2_max`) | 2 | 30 Гц | 2/60 |
| ≤ 2200 (`tick_shard_3_max`) | 3 | 20 Гц | 3/60 |
| больше | 4 (`tick_shards_max`) | 15 Гц | 4/60 |

Шард — остаток `army_ticks % shards` по НОМЕРУ СТРОКИ ядра (`ArmyCore.TickRows`,
`csharp/ArmyCore.cs:5739`), не по номеру кадра движка. Дельта умножается на число
шардов, поэтому таймеры (`_aggro_timer`, `_attack_timer`, `_retarget_timer`,
`_rank_timer`) идут в реальном времени, а не в «тиках». Полутакт в контакте
(`atk_half_contact`, `Unit.gd:7993-8006`, зона `ATK_HALF_ZONE` 3 м за
досягаемостью) ещё вдвое реже отдаёт бойца автомату; пропущенную дельту добирает
`tick_physics` (5842-5848, не больше двух тиков).

Чужие в неразведанной ячейке тумана тикают в `fog_slow_div` = 6 раз реже
(`TickRows` 5779-5793, отрицательный номер строки).

### 1.3 Что за бойца считает ядро C#, что — GDScript

**Ядро (`csharp/ArmyCore.cs`), однородная пакетная работа по колонкам:**

| Проход | Строка | Что делает за бойца |
|---|---|---|
| `FillGrid`/`RecomputeBounds` | 1897/1855 | кладёт строку в ячейку сетки (ячейка 1 м, 4 слота фракций) |
| `TickRows` | 5739 | решает, нужен ли бойцу GDScript-автомат в этом кадре (п. 1.4) |
| `TickSnooze` | 4068 | ведёт `_atkCd` дремлющего, стражу цели (жива, в `_atkReach`), будит за `ATK_SNOOZE_SPARE` 0.15 с |
| `BatchMoveRows` | 2804 | геометрия шага: вода → скала → ствол → фундамент → чужой строй (`ScanBlock`, билет `PassCoreFrac` 0.55) → очередь своих → пол своих → край карты → высота |
| `BatchSeparation` | 3551 | разведение тел: расчёт параллельно (Parallel.For при ≥256 строк), применение последовательно |
| `RearPressPass` | 4562 | напор задних рядов (ранг ≥2 в дерущемся отряде) к точке боя |
| `AutopilotPass` | 4703 | подход к цели/точке без автомата; стражи: цель пала, срок, дошёл, враг рядом (`EnemyNear` раз в 12 тактов), вышел из окна подтягивания, поводок/застревание |
| `SquadCorridor` | 6739 | габарит отряда, «чисто от стволов», «чисто от чужих» в `far + margin + watch` |
| `SquadMelee` | 6942 | враг отряда ГОЛОСОВАНИЕМ по целям бойцов, списки кандидатов в напор |
| `SquadRecalc` | 6796 | ряды (`_rank`: сколько своих впереди в полосе `halfW`, глубина `look`), кандидаты в сон |
| `LookPass`/`BatchVisual` | 6127/6408 | лента, кадр, сглаживание нарисованной точки, кольца, полоски |
| `ForestAt`/`ForestLineBlocked` | 342/362 | лес и «глухой лес между точками» (проба шагом 0.5 м, концы прощаются на 0.75 м) |

**GDScript (`scripts/Unit.gd`) — разнородные РЕШЕНИЯ:** выбор и смена цели,
приказы, ответ на удар, стойка, замок, сцепка, поводки, фаланга, удар и урон
(`take_damage`). Закон проекта (CLAUDE.md, «дрёма»): смена языка окупается у
однородного ожидания, у решений боя — нет.

### 1.4 Диспетчер `Unit.tick_physics` (`Unit.gd:5802-6129`)

Порядок ворот (сверху вниз, первое сработавшее — выход):

```
tick_physics(delta)
 ├─ 5824  _reform_permit -= delta           (разрешение на смыкание, 6 с)
 ├─ 5832  _tick_fling                       (разлёт от тарана — всегда)
 ├─ 5842  добор дельты полутакта (не больше ×2)
 ├─ 5851  призрак / 5854 отложенное касание _release_hit (урон через MELEE_HIT_DELAY_MS 150)
 ├─ 5859  лежит (_down_until_ms) → return
 ├─ 5931  тихая строка: сверка взгляда с позой → mark_pose_dirty
 ├─ 5938  поза изменилась (состояние/точка/скорость) → GameManager.queue_pose
 ├─ 5982  stance holds_ground: _rank_timer (RANK_RECHECK 0.25) → _update_live_rank
 ├─ 5997  _matrix_driven → return          (squad_matrix=false, не бывает)
 ├─ 6011  (_rear_press|_auto_pilot) и ATTACKING → return   ◄ шаг считает ядро
 ├─ 6019  _auto_pilot и MOVING → return (аренда марша)
 ├─ 6029  _rear_line и ATTACKING → _rear_step → return (battle_lines, выкл.)
 └─ match state:
      MOVING    → _process_move(delta)                       (7459)
      ATTACKING → _atk_snooze ? ничего : _process_attack(delta) (7797)
      IDLE      → velocity=0; снять бег (idle_sprint_clear);
                  если attack_damage>0 и не отход и не бег:
                     _aggro_timer -= delta; ≤0 → _clear_enemy ? таймер=CALM : _check_auto_aggro()
                     если таймер>0 и можно спать → idle_wait_arm в ядро (строка выпадает из TickRows)
                  stance holds_ground → _phalanx_advance (смыкание бреши)
      DEAD      → velocity=0
```

Разбор наложения и возврат в строй ЗДЕСЬ больше не живут (комментарий 6115-6129):
первое — пакет, второе удалено целиком.

### 1.5 Отрядные обходы хвоста кадра (`_physics_tail`, GameManager 1015-1074)

| Обход | Строка | Период | Что решает за копейщика |
|---|---|---|---|
| `_wake_returned_far_units` | 2806 | каждые `FAR_WAKE_CHECK_FRAMES` 15 кадров | будит спящего по картинке, вернувшегося в кадр |
| `_sweep_reform` → `_reform_check_squad` | 4363/4400 | круг за `REFORM_SWEEP_SEC` 0.3 порциями | дрейф строя > `REFORM_DRIFT` 0.70 м, пауза `REFORM_SETTLE_SEC` 0.65 → `squad_close_ranks`; откат `REFORM_BACKOFF_BASE_MS` 1800 → ×2 до 8000; `REFORM_GIVEUP` 3 неудачи → `_formation_settle` (мёртвая остановка) |
| `_sweep_join_fight` → `_join_squad` | 5852/5865 | круг за `JOIN_SWEEP_SEC` 1.0 | разорванный отряд в бою: стоящие без дела (≥2 и ≥20 %) подтягиваются к своим, остывание `JOIN_COOLDOWN_MS` 2500, враг не дальше `JOIN_MAX_FOE_M` 30 |
| `_sweep_phalanx_press` | 4205 | `PHALANX_PRESS_SEC` 0.3 | **под `hold_monolith=true` — ничего** (4466-4467): подача фаланги к врагу в 5 м снята ТЗ 03.11 |
| `_sweep_morale` | 9956 | `MORALE_SWEEP_SEC` 0.25, очередь порциями | мораль, паника, ступор; `_drain_panic_queue` |
| `_sweep_mass`, `_sweep_wall_shuffle` (`WALL_SHUFFLE_MS` 2500), `_sweep_food`, овцы, пень, топот | 9807, 6595, 9880 | свои | не про выбор цели |

Кроме хвоста, в середине кадра: `_sweep_corridors` (200 мс) раздаёт каждому
бойцу `_clear_trunk`/`_clear_enemy` (`_push_corridor`, 2206) и зовёт
`_cohesion_guard` (1946) — разовый приказ оторвавшемуся вернуться, с остыванием
из `unit_stats_config.SQUAD_COHESION_COOLDOWN_MS`; не трогает `target_lock`,
отход, гарнизон, `player_order_active()`.

### 1.6 Визуальный тик

`Unit.tick_visual` (4693) идёт из `GameManager._process` (180), шардирован
отдельно (`vis_shards_extra` 4 — на шард больше от 2000 бойцов), полный разбор
позы раз в `ANIM_EVERY` 3 (адаптивно до 5) кадров. Стоящий с зацикленным покоем
СПИТ по картинке (`_process_can_sleep`, 5241; у копейщика переопределено, 
`Spearman.gd:360` — не спит, пока копьё не легло в нужную позу). Кадр ленты,
сглаживание точки, вспышку урона и кольца ведёт ядро (`BatchVisual`). К «мозгу»
визуальный тик не относится: он ничего не решает, только показывает.

### 1.7 Сводная таблица частот копейщика

| Вопрос | Кто | Частота |
|---|---|---|
| Где я, кто рядом (сетка) | ядро `FillGrid` | каждый кадр, 60 Гц |
| Шаг/разведение | ядро | каждый кадр |
| Полный автомат (`_process_attack`/`_process_move`) | GDScript | 15-60 Гц по шардам; в контакте вдвое реже; в упор к цели — 0 (дрёма) |
| Авто-агро в покое | `_check_auto_aggro` | раз в `AGGRO_INTERVAL_CALM` 2.0 с, при найденном враге — `AGGRO_INTERVAL_HOT` 0.5 с; ожидание идёт в ядре (`idle_wait_arm`) |
| Заслон на подходе (`blocker_march`) | `_process_attack` 8428-8440 | 0.5 с ИЛИ мгновенно по `_enemy_contact` |
| Чужой на длине копья у стоящей фаланги (`hold_at_reach`) | 8112-8119 | 0.5 с ИЛИ по контакту |
| Пересчёт ряда | `_update_live_rank` | `RANK_RECHECK` 0.25 с (при `squad_index_core` — из ядра `SquadRecalc`) |
| Смыкание бреши фаланги | `_phalanx_advance` | каждый тик; вопрос «есть ли брешь» раз в `PHALANX_ADVANCE_SCAN_MS` 200 |
| Повтор поиска цели после гибели | `RETARGET_RETRY_SEC` 0.2 + фаза `(soa % 6)·0.033` | — |
| Проверка прямой обхода | `NAV_RECHECK_SEC` 0.4, свободная — `NAV_RECHECK_FREE_SEC` 1.2 | — |
| Коридор отряда (чисто ли) | `_recalc_corridor` | 200 мс (×`_ttl_scale`) |
| Враг отряда (большинством) | `_recalc_melee` | 400 мс (×`_ttl_scale`) |
| Отрядный кэш цели | `squad_target_get` | `squad_target_ttl` 0.4 с |
| Курс «на врага» для рядов | `squad_enemy_point` | `SQUAD_FACE_TTL` 0.25 с |
| Застревание | `_tick_stuck` | `STUCK_CHECK_SEC` 0.5, прогресс `STUCK_PROGRESS` 0.35 м |
| Удар | `_attack_timer` | `attack_cooldown` 2.0 с; в «Защите» ÷1.25 → 1.6 с; урон через 150 мс после замаха |

---

## 2. Скан пространства

### 2.1 Сетка соседей ядра

`csharp/ArmyCore.cs:1151-1191, 1842-1934`:

- Ячейка `CellBase` 1.0 м; `RecomputeBounds` (1855) берёт AABB живых строк и
  удваивает ячейку, пока `w·h > MaxCells` (262144), не дальше 64 м. Отсюда
  ловушка стендов: бойцы за тысячу метров дают ячейку 4 м.
- `Factions = 4` слота на ячейку (игрок / красный / орда / нейтрал) — списки
  раздельные, а не «свои/чужие».
- `FillGrid` (1897) идёт по отсортированному `_liveRows` и вставляет **в голову**
  списка: голова ячейки — строка с наибольшим номером.
- Грубая сетка `CoarseCell` 16 м со счётчиками — `EnemyNear` (1934) отвечает
  «есть ли хоть один чужой в AABB» без обхода.

GDScript-фасад `scripts/SpatialGrid.gd` (`best_enemy` 126, `enemy_at` 175,
`nearest_enemy_pos` 120, `allies_ahead` 94, `query_radius` 140) — тонкие обёртки
над ядром.

### 2.2 Три функции поиска и как решаются ничьи

Порядок обхода общий (`ArmyCore.cs` 2346-2400): строки `cz`, затем столбцы `cx`,
затем слот фракции 0..3 (свой пропускается), затем список ячейки от головы.
Ничья — строгое `<`, выигрывает ПЕРВЫЙ встреченный, то есть порядок задаёт
отсортированность `_liveRows` (CLAUDE.md, «отсортированность — не прихоть»).

| Функция | Строка | Что возвращает | Кто зовёт у копейщика |
|---|---|---|---|
| `BestEnemy(row, radius, crowdPenalty)` | 2333 | минимум `score = dist + attackers·crowdPenalty`; `CROWD_PENALTY` = 2.5 (`Unit.gd:430`) | `_find_nearest_enemy_in_range` (11208) — ЕДИНСТВЕННЫЙ личный скан |
| `NearestOfSide(x,z,side,r)` | 2448 | ближайший строки нужной стороны | `squad_enemy_point` → `nearest_enemy_pos` (курс рядов) |
| `EnemyAt(x,z,r,fac)` | 2507 | **ПЕРВЫЙ** попавшийся живой чужой, не ближайший (намеренно, 2504-2506) | `SquadCommander._scan_enemy` (1837), `squad_lock_chain`? нет — тот `best_enemy` (5730) |
| `EnemyBlock`/`ScanBlock(awayOk)` | 2119/3333 | сумма нормалей от чужих тел в `blockR` | пакетный шаг и `_move_blocked` |

`_find_nearest_enemy_in_range(range, site)` (`Unit.gd:11199-11255`): один
`best_enemy`, затем лес (п. 2.4), затем чужие постройки из снимка
`enemy_buildings_snapshot` (ближе — побеждает). Метка `site` — учёт для стендов
(`scan_meter`), не влияет на результат. Поводы, попадающие в этот скан:
`retarget_lost`, `blocker_march`, `blocker_pull`, `hold_at_reach`,
`march_at_hand`, `box_reach`, `leash_at_hand`, `forest_at_hand`, `nav_at_hand`,
`fleeing_at_hand`, `giveup_at_hand`, `ranged_at_hand`, `ease_at_hand`,
`stuck_retarget`, `squad_cache_fill`, `squad_cache_null`, `cache_miss_range`,
`radar`.

### 2.3 Радиусы копейщика

| Имя | Значение | Где | Смысл |
|---|---|---|---|
| `attack_range` | 2.5 м | `unit_stats_config.gd:36` | длина копья |
| `reach()` | `attack_range + _target_pad` | `Unit.gd:3867` | до стены здания, а не до центра |
| `AGGRO_RADIUS` | 5.0 | 444 | инициатива стоящего в «Атаке» |
| `Spearman.FORMATION_AGGRO_RADIUS` | 5.0 | `Spearman.gd:846` | то же в «Защите» (сейчас совпадает с общим) |
| `EASE_SEEK_RADIUS` | 12.0 | 447 | «Вольно» ищет сам (игрок, рукопашный, stance attack) |
| `PULL_UP_RANGE` | 7.0 | 10678 | радиус наблюдения отряда В БОЮ |
| `AGGRO_LEASH` | 14.0 | 10152 | поводок инициативы от знаменосца/поста |
| `LOCK_BLOCKER_RANGE` | 0.55·2+0.5 = 1.6 | 2053 | «ударили вплотную» под замком; заслон под замком |
| `INTERCEPT_MARGIN` | 0.8 | 6897 | полоса перехвата заслона и сцепки |
| `_lock_sight_range()` | max(2.5·2, 5·2) = 10 м | 10372 | докуда действует замок игрока «по виду» |
| `LOCK_CHASE_MAX` | 45 | 2075 | погоня под замком от точки приказа |
| `PURSUIT_LIMIT` | 7 | 10240 | погоня от первого касания (якорь отряда) |
| `CHASE_LEASH` | 8 | 8878 | поводок отряда игрока для цели не по ПКМ |
| `FORCED_RETARGET_RANGE` | 6 | 427 | добор следующей после гибели при живом приказе |
| `COUNTER_CHARGE_RANGE` | 12 | 10235 | ответ на обстрел всем отрядом |
| `ARRIVE_RADIUS` | 0.48 | 80 | дошёл до точки |
| `BLOCK_RADIUS` / `PASS_CORE_FRAC` | 0.55 / 0.55 | 110/119 | чужое тело / ядро под билетом |
| `vision_radius` (только орда) | max(range·1.6, 15) | `unit_stats_config.gd:1870` | у людей не используется в агро |

### 2.4 Лес и туман

- **Авто-агро через глухой лес** (`aggro_forest_los`, `Unit.gd:10553-10560`):
  найденная цель отбрасывается, если `GameManager.forest_between` (13407 →
  `ArmyCore.ForestLineBlocked`, 362) даёт сплошной лес длиной ≥ `minRun`; тогда
  рукопашный берёт только то, до чего достаёт копьём (`forest_at_hand`).
- **Все сканы** (`forest_scan_los`, 11225-11228): внутри
  `_find_nearest_enemy_in_range` цель дальше `aggro_forest_run` 3.5 м за лесом
  отбрасывается тоже. Исключения — ответ на обстрел и охота гнолла.
- **Туман** цель не прячет для скана: сетка ядра тумана не знает. Туман только
  замедляет тик скрытого чужого (п. 1.2) и прячет картинку (`_hide_in_fog`).
  У игрока ПКМ по невидимому невозможен через `_visible_to_player` в
  `SelectionManager.frontline_targets` (2645).

### 2.5 Отрядный кэш цели и знаменосец

`Unit._squad_cached_enemy(range)` (11098-11167):

1. `GameManager.squad_target_get(sid, radius, now)` (13038) — один слот на
   отряд, ответ годен `squad_target_ttl` 0.4 с и ТОЛЬКО при том же радиусе
   (±0.01). Разные радиусы (копьё 2.5 / наблюдение 5 / «вольно» 12) кэш не
   делят.
2. Попадание и цель в моём радиусе → **фронт на фронт**: `_nearest_of_squad`
   — ближайший ко мне боец ТОГО ЖЕ чужого отряда (11124-11125), иначе одна
   модель стягивала бы строй в точку.
3. Попадание, но мне не по руке → ищу сам, кэш не трогаю (11130).
4. Промах → скан делает **знаменосец** (`squad_bearer`, 11150-11156), ответ
   кладётся в кэш для всех. Пустой ответ знаменосца при `squad_cache_null_own`
   не считается моим пустым — крайний смотрит сам (11165-11166).

Отдельный кэш **курса на врага** `squad_enemy_point` (13087, `SQUAD_FACE_TTL`
0.25) — точка ближайшего врага и единичный вектор `d` на отряд; его читают
`_update_live_rank` (10803, радиус `AGGRO_RADIUS + RANK_SEEN_PAD` = 9 м) и
`_phalanx_dir` (10760).

### 2.6 «Перед фронтом», «вольно ищет сам», коридор отряда

- `_in_phalanx_front(target)` (10714): косинус к `_phalanx_dir()` ≥
  `PHALANX_FRONT_COS` 0.34 (±70°). Курс: в бою — `squad_enemy_dir`, иначе
  `squad_course` (приказ), иначе взгляд.
- **«Вольно» ищет сам** (`ease_seek`, 10502-10505): игрок, рукопашный,
  `stance == "attack"` → радиус наблюдения `max(5, 12)`; дальняя цель берётся
  только отрядом (`squad_ease_engage`, GameManager 12950: тип spearman/warrior,
  остывание `EASE_ENGAGE_CD_MS` 3000, всем — `squad_attack_squad` + рывок
  `start_ease_rush`) и только если отряд НЕ на марше (`squad_on_march`, 12927:
  кто-то MOVING с `_march_pending`).
- **Коридор отряда** (`_recalc_corridor` → `ArmyCore.SquadCorridor`): если в
  габарите отряда + `CORRIDOR_MARGIN` 8 м + `watch` чужих нет вовсе, каждому
  ставится `_clear_enemy = true`, и покой НЕ сканирует (`tick_physics` 6088:
  таймер взводится на 2 с без вызова). Это главный экономайзер агро: отряд в
  чистом поле сканов не делает.

---

## 3. Выбор цели и приоритеты

### 3.1 Три приоритета

Порядок (CLAUDE.md «Отряды и бой», код `_check_auto_aggro` и `_process_attack`):

1. **Замок цели игрока** (`target_lock`, ПКМ, `lock = true`).
2. **Заслон, в который упёрлись телом** (`_enemy_contact` ← `ArmyCore.BatchMoveRows`
   3010-3156 через `ub.Set("_enemy_contact")` или `Unit._move_blocked`), сцепка `_melee_grip`.
3. **Авто-агро** (`_check_auto_aggro`).

Замок снимают только: приказ на движение (`command_move`), отход
(`begin_retreat`), истребление отряда-цели (`target_destroyed`), уход цели из
виду (`lock_lost_sight`), конец погони (`lock_chase_end`, 45 м). Всё остальное,
снявшее замок, — зонд `order_override_bug` пишет в лог (`_probe_override`, 2107).

### 3.2 Приказ игрока ПКМ

`SelectionManager._handle_right_click` (2972) → для каждого выделенного
`u.command_attack(mine_t, true, true, true)` (3250: forced, charge, lock).

- **Раскладка по ширине фронта** `frontline_targets` (2628): ≥2 наших отряда и
  ≥3 видимых чужих в `FRONT_SCAN_R`; ось — ковариация XZ; k-й наш отряд берёт
  середину своего участка чужой линии. Стрелкам цель не подменяется (3238).
  Крупная цель — `_big_target_spread`; постройка — `_ring_squads_around` (сектор
  кольца).
- `Unit.command_attack` (3486-3673): `forced` → `_atk_pending` (запомнить приказ
  целиком для `_resume_attack`), `_march_pending = false`; `lock` →
  `_arm_target_lock` (2056: `_lock_squad`, `_lock_target`, `_lock_pos`,
  `_lock_from` = точка приказа); `forced` и цель в отряде →
  `GameManager.squad_pick_member(squad, my_pos, target)` (12738): минимум
  `dist + attackers·2.5` — «наименее обстрелянный», затем `_prefer_in_range`
  (3706; для пехоты `pursues_target()` = true → без изменений). В «Защите» и
  `forced` → `_hold_goal = _wall_goal(target_pos)` (3743: точка каждого смещена
  на вектор «центр отряда → цель»). Затем `set_attack_target`, `state = ATTACKING`.
- **Замок отрядный**: `_lock_squad` держит ОТРЯД, следующую жертву выдаёт
  `_lock_next_victim` (2258), а не ближайший враг.

### 3.3 Заслон телом и сцепка

- На марше (`_process_move`, 7575-7617): по `wall` (физический упор — всегда)
  или по таймеру `AGGRO_INTERVAL_HOT` при `not _clear_enemy` и ручке
  `march_blocker_scan`; радиус `attack_range + 0.8`, у рукопашного не меньше
  `AGGRO_RADIUS` (`MARCH_INTERCEPT_MELEE`, 6911). Трёхточечный РЛС марша
  (`squad_march_clear`, 7395) «чисто» снимает скан.
- На подходе к цели (`_process_attack` 8419-8440): `blk_range = attack_range +
  0.8`, под замком `min(attack_range, 1.6) + 0.8` = 2.4 м; `command_attack(blocker,
  false)` + `_melee_grip = true`.
- Подтягивание (8193-8212): раз в 0.5 с (`pull_blocker_scan`) чужой строго в
  длине оружия, по контакту — с запасом 0.8.
- **Сцепка `_melee_grip`** (6971): цель, взятая по контакту/удару, не бросается
  на границе дальности — боец доступает (8270-8275, полоса 0.8 м, не в «Защите»).
  Живёт ровно один контакт (`attack_target == null` → false, 7811).

### 3.4 Авто-агро: полный разбор `_check_auto_aggro` (10377-10671)

Вход только из IDLE при истёкшем таймере, `attack_damage > 0`, не отход, не бег
(6081). Первое действие — таймер на 2.0 с (10378); HOT 0.5 ставится лишь при
находке.

```
_check_auto_aggro
 ├─ паника → выход
 ├─ [1] target_lock:
 │     locked = _lock_next_victim()
 │     ├─ есть и ld ≤ _lock_sight_range (10 м):
 │     │     ld ≤ range + pad → command_attack(locked, false); таймер 0.5
 │     │     иначе ждём (никого другого НЕ берём)            → выход
 │     ├─ есть, дальше 10 м, пехота, _lock_chase_ok (≤45 м от точки приказа)
 │     │     → command_attack(locked, true, false, true), _lock_from сохраняется → выход
 │     └─ нет/далеко → release_target_lock("lock_lost_sight"), _hold_loose
 ├─ in_fight = squad_in_combat(sid)   (цель у кого-то ИЛИ били < RECENT_HIT_WINDOW_MS 3000)
 ├─ [2] stance holds_ground («Защита»):
 │     at_hand = _squad_cached_enemy(attack_range)
 │     at_hand ≠ null и (стрелок ИЛИ _in_phalanx_front ИЛИ _hits_my_squad[выкл.])
 │        → command_attack(at_hand, false)                     → выход (всегда)
 ├─ [3] «Атака»:
 │     watch = max(aggro_radius 5, attack_range 2.5) = 5
 │     ease_seek (игрок, рукопашный, stance attack) → watch = 12, ease_ext
 │     in_fight → watch = max(watch, PULL_UP_RANGE 7)
 │     nearby = _squad_cached_enemy(watch)      (стрелок — радар отряда)
 │     лес между (aggro_forest_los) → только at_hand в attack_range   → выход
 │     _post_valid и не in_fight: anchor = знаменосец (иначе post_pos)
 │         away(nearby, anchor) > AGGRO_LEASH 14 → только at_hand       → выход
 │     nearby:
 │        таймер 0.5; far = dist > attack_range
 │        far и giveup_aggro_hold (после сдачи вызволения)  → at_hand    → выход
 │        far и nav_unreachable(me, nb, 14, _nav_clear)     → at_hand    → выход
 │        far и цель в панике/отходе                        → at_hand    → выход
 │        far и holds_ground_on_aggro (стрелок)             → at_hand    → выход
 │        far и ease_ext и dist > 5 и squad_on_march        → at_hand    → выход
 │        far и ease_squad_engage(sid, nearby) → весь отряд + рывок       → выход
 │        command_attack(nearby, forced = far)
 └─ ничего → стоим, таймер 2.0 с (ожидание — в ядре, idle_wait_arm)
```

`forced = far` означает: до цели надо идти → приказ «принудительный»
(`_attack_is_forced`), иначе — бью с места, и цель, ушедшую за дальность, брошу
(8367-8391: `not _attack_is_forced → set_attack_target(null)`).

### 3.5 Ответ на удар (`take_damage`, 11272-11520)

После списания урона, в порядке `elif`:

| Условие | Реакция | Строка |
|---|---|---|
| отход, стою, цели нет, обидчик в `range + pad + 0.3` (`retreat_answer_stuck`) | `command_attack(attacker, false)`, сцепка; отход НЕ снимается | 11451-11459 |
| ATTACKING, нет замка, не отход/бег, своя цель вне досягаемости (`_target_out_of_reach`), обидчик в `range + pad + 0.3` ИЛИ бьёт длиннее меня (`_outreached_by`, туша/тролль) | `command_attack(attacker, false)`, сцепка | 11460-11470 |
| бегу (IDLE/MOVING), обидчик ≤ `LOCK_BLOCKER_RANGE` 1.6 | снять бег, `command_attack(attacker, false)` | 11471-11479 |
| IDLE/MOVING, не отход/бег, `_may_answer_blow`, не `_march_ignores_blow` | порог `hit_close = range + pad`, под замком `min(…, 1.6 + pad)`; ближе — ответ обидчику; дальше, до `COUNTER_CHARGE_RANGE` 12 — контратака отрядом `squad_counter_charge`; дальше — `_answer_far_fire` (10196: только стоящий без приказа, не «Защита», не бег, отряд не в бою) | 11480+ |

Удар также: будит физику (11279), снимает `_idle_wait`/`_rear_press`/`_auto_pilot`
(11313-11324 — ядро отдаёт бойца автомату), ставит `squad_mark_hit` (11345 →
`squad_in_combat` истинно 3 с), будит спящий отряд орды (11286-11288). Дрёму
перезарядки удар НЕ снимает (решение — на ближайшем тике по стражам ядра).

### 3.6 Стойки (`unit_stats_config.gd:279-302`)

| Параметр | attack («Вольно», [C]) | defense («Защита», [S]) |
|---|---|---|
| `holds_ground` | false | **true** |
| `lock_position` | false | false (глухой замок снят) |
| `attack_speed_mult` | 1.0 | 1.25 (кулдаун 2.0 → 1.6 с) |
| `move_speed_mult` | 1.0 | 1.0 (⚠ два разворота) |
| `defense_bonus` | 0 | +5 |
| `morale_mult` | 1.0 | 1.30 |
| `push_mult` / `push_resist` | 1.0 / 1.0 | 0.0 / 0.5 |

Что меняет `holds_ground` у копейщика (все проверки — `_stance_holds_ground()`,
3392):

| Механика | «Вольно» | «Защита» |
|---|---|---|
| авто-агро | 5 м (12 м `ease_seek`), идёт к цели (`forced = far`) | только на длину копья и только перед фронтом (`_in_phalanx_front`) |
| подход к цели по приказу | обычная пехота, автопилот ядра | **ход стены** `_phalanx_march` к точке `_wall_goal`; к живой цели сам не идёт никогда (8087-8139) |
| подтягивание рядов `_should_pull_up` | да (0.55 скорости, `PULL_UP_MAX` 14) | нет |
| сцепка/обход свалки/погоня | да | нет |
| `pursues_target()` (8810) | true | false → `_prefer_in_range` подменяет цель на досягаемую из того же отряда |
| ряды и смыкание бреши (`_update_live_rank`, `_phalanx_advance`) | нет | да, 4 Гц |
| отрядная подача к врагу в 5 м (`_sweep_phalanx_press`) | — | снята (`hold_monolith`) |
| возврат после стычки | по месту боя | на ИСХОДНУЮ разметку (`hold_home`, ТЗ 03.11) |
| коробка `SquadBox` | (выкл.) | не ставится вовсе (`_wants_box` 190) |
| `aggro_radius()` | 5 | 5 (`FORMATION_AGGRO_RADIUS`) |
| вес цели для конницы `cav_target_weight` | 1.0 | 0.4 (всадник избегает) |
| `spear_wall_active` (стена копий ×3 с `spearman_2d`) | только при `_phalanx_auto_threat` (отряд в бою) | да |

### 3.7 Фаланга: ход стены и запрет инициативы

- `command_attack(forced)` в «Защите» запоминает ТОЧКУ: `_hold_goal =
  _wall_goal(target.global_position)` (3610-3612) — своя точка плюс вектор
  «центроид отряда → цель»; строй переносится целиком, ширина не меняется.
- `_phalanx_march` (9109-9161): идёт к `_hold_goal`, по дороге раз в 0.5 с (или
  по контакту) бьёт `march_at_hand` в длину копья, подменяя цель НАПРЯМУЮ
  `set_attack_target` (не `command_attack` — иначе стёрся бы `_attack_is_forced`);
  дошёл (`ARRIVE_RADIUS` 0.48) → `_hold_goal_set = false`, `_engaged_once = true`.
  Шаг стены при `approach_autopilot` отдаётся ядру (`autopilot_arm_goal`).
- Ворота 8087: всё ниже (`_box_hold`, подтягивание, сцепка, поводок, заслон,
  обход) для «Защиты» недоступно. ПОРЯДОК: ворота ПОСЛЕ `_phalanx_march`
  (8068-8070), иначе фаланга не пойдёт вообще.
- Стоящая фаланга с целью вне досягаемости (8087-8139): смотрит на цель, раз в
  0.5 с ищет `hold_at_reach` перед фронтом (не под замком, не при
  `_clear_enemy`), ждёт в ядре (`_arm_hold_autopilot`: стражи — цель в
  досягаемости, чужой в длине руки, срок 0.5 с).
- `_phalanx_advance` (10867): закрывает брешь впереди (защёлка `PHALANX_HOLE_GAP`
  0.9 → `PHALANX_GAP` 0.7, скорость `PHALANX_FILL_SPEED` 0.45), не наступает на
  врага (`PHALANX_ADVANCE_ON_ENEMY = false`), стоит, если уже достаёт копьём.

### 3.8 Коробка отряда (`scripts/army/SquadBox.gd`) — ВЫКЛЮЧЕНА

`perf_config.box_front = false` (738; ТЗ 25.10.2026 «коробки/group_line_hold
выключены — разворот»). `box.sweep()` (118) при выключенной ручке лишь снимает
остатки. Если бы работала: `BOX_TYPES` spearman/warrior, не орда, не «Защита»,
≥`MIN_MEN` 6, четверть состава в атаке на бойца, враг ближе `ENGAGE_R` 9 от
центра (+4) → коробка: места (колонка, ряд), грань F идёт до `standoff = reach −
интервал − STAND_PAD 0.2`, бьют ряды < `BOX_STRIKE_ROWS` 2 по фронту (`BOX_FRONT_COS`
0.5), любой — во фланг; `_box_hold` (`Unit.gd:8939`) ведёт бойца к месту и под
замком подменяет цель на бойца отряда-цели в досягаемости
(`_squad_member_in_reach`); поводок `CHASE_MAX` = 9 + 7 от последнего контакта,
снятие через `RELEASE_R` 15 / `RELEASE_MS` 2500; натиск `PRESS_*`. Пересчёт
`SWEEP_MS` 150 на отряд.

### 3.9 Дрёма перезарядки

Боец в упор к цели, ждущий остывания, в `_process_attack` не входит (7951:
`if _atk_snooze: return`; гейт и в диспетчере 6045). Взвод — после удара
(`AtkSnoozeArm(cd, reach)`), ядро `TickSnooze` (4068) ведёт таймер и стражу:
цель жива, в `reach` + `ATK_SNOOZE_REACH_SLACK` 0.6; будит за `ATK_SNOOZE_SPARE`
0.15 с (список `take_woken_f` → `_atk_wake`). Снимает дрёму смена цели
(`set_attack_target` 3980-3983, остаток кулдауна возвращается в `_attack_timer`).
Пока касание не отпущено (`_hit_pend_ms`, 150 мс после замаха) — не дремлет.
Честная цена по A/B: +0.47 мс тика (CLAUDE.md).

### 3.10 Схема одного тика копейщика в ATTACKING (`_process_attack`, 7797-8720)

```
_process_attack(delta)
 │
 ├─ 7804 замок: ушёл > LOCK_CHASE_MAX 45 от точки приказа → release("lock_chase_end")
 │
 ├─ 7810 attack_target == null ?  ──────────────► см. раздел 5 (после гибели цели)
 │
 ├─ 7951 _atk_snooze → return                      (дрёма: ядро ведёт таймер)
 ├─ 7960 tp, mp, dir, dist; rng = attack_range + _target_pad
 ├─ 7977 _leash_from задан и _leash_check(mp) → цель брошена, домой (CHASE_LEASH 8)
 ├─ 7984 цель в панике, нет замка, dist > max(rng+1, 5) → отпустить (am_cone_memory)
 ├─ 8003 полутакт в контакте (dist в (rng, rng+3])
 ├─ 8013 конница: разгон (пехота — charge_range 0, мимо)
 ├─ 8041 box_hold (выкл.)
 │
 ├─ 8047 dist > rng  (ПОДХОД) ──────────────────────────────────────────┐
 │    ├─ 8058 разгон+контакт → _charge_impact (конница)                 │
 │    ├─ 8068 forced и _hold_goal_set и «Защита» → _phalanx_march → return
 │    ├─ 8087 «Защита» → стоять, смотреть, hold_at_reach раз в 0.5 с,  │
 │    │        шаг навстречу туше (hold_monolith → нет), ждать в ядре → return
 │    ├─ 8145 box_hold (выкл.)                                          │
 │    ├─ 8175 не замок, не стрелок, _should_pull_up (dist ≤ reach+14):  │
 │    │        заслон раз в 0.5 с / по контакту → command_attack(blk,false), сцепка
 │    │        обход (_nav_dir) ИЛИ шаг 0.55 скорости к цели;           │
 │    │        аренда ядру _arm_pullup → return                         │
 │    ├─ 8270 сцепка и dist ≤ rng+0.8 → доступить → return             │
 │    ├─ 8309 якорь погони поставлен, forced, цель не здание:           │
 │    │        |mp − якорь отряда| > PURSUIT_LIMIT 7 (под замком: 45 от _lock_from)
 │    │        → бросить цель, снять замок, _hold_loose, IDLE, _end_squad_pursuit → return
 │    ├─ 8367 не forced ИЛИ (_engaged_once и не преследую [стрелок/фаланга])
 │    │        → set_attack_target(null); _resume_march?; IDLE → return
 │    ├─ 8410 застрял STUCK_RETARGET_STREAK 2 → ближайший в 5 м, forced → return
 │    ├─ 8428 заслон: blk_range = range+0.8 (замок: min(range,1.6)+0.8), 0.5 с / контакт
 │    │        → command_attack(blocker,false), сцепка → return         │
 │    ├─ 8442 направление: сектор кольца у здания, _nav_dir обход, _flank_step
 │    ├─ 8600 аренда автопилота ядру (_arm_autopilot / _arm_autopilot_building)
 │    └─ 8627 _commit_step(velocity·delta) → очередь шага → BatchMoveRows
 │                                                                       │
 └─ 8629 dist ≤ rng  (В ДОСЯГАЕМОСТИ) ◄────────────────────────────────┘
      ├─ 8637 разгон → _charge_impact
      ├─ 8641 замес: ряды ≤ MIX_MAX_RANK вжимаются (ease_melee_mix, не «Защита»)
      ├─ 8653 первый раз: якорь погони _pursuit_from, squad_pursuit_anchor_set
      ├─ 8674 _engaged_once = true; _attack_timer -= delta
      ├─ 8686 готов, но ждёт (залп / клич босса) → таймер = 0
      └─ 8690 готов и нет отложенного касания:
            _attack_timer = cooldown(стойка, кузница) + долг
            dmg = _strike_damage() (+ «приём копья» ×(1+bonus_giant_melee), натиск ×1.5)
            замах сейчас, касание через MELEE_HIT_DELAY_MS 150 (_release_hit в tick_physics):
            промах, если цель ушла дальше reach + MELEE_HIT_MISS_SLACK 1.0 или погибла
            → затем AtkSnoozeArm (дрёма до следующего удара)
```

---

## 4. Attack-Move [A]

Файл `scripts/SquadCommander.gd`. [S] и [C] — тонкие обёртки над стойкой
(`stand_ground` 335, `at_ease` 343); новая логика — только [A].

### 4.1 Вход

`attack_move(sm, dest, run, march)` (359): `_drop_defense` (395; при
`am_keep_defense = true` стойка НЕ меняется — фаланга в «Защите» идёт с боем,
встреченного бьёт прямым приказом `_def_forced` → перенос стены),
`sm.march_selection_to(dest)` (обычный марш игрока с разметкой), `_register_am`
(452): запись `_am[sid] = {grp, dest (середина СВОИХ постов при `am_own_dest`),
run, clear 0, wait 0, fighting false, hold INF, next_scan случайно в
[0, 1750] мс}`, `course0` = курс от центра отряда к точке в миг клика (не
переписывается), `GameManager.am_marching[sid] = dest`, `am_group_of[sid]`.
Группа Ctrl+N со схемой — `line = true` (линия держит фронт).

### 4.2 Такт командира `_tick_squad` (651-1031)

Такт `AM_TICK_SEC` 0.3 на отряд, очередь порциями (`_physics_body` 622).

```
_tick_squad(sid)
 ├─ 0. монахи → _support_tick (поддержка, не бой)
 ├─ 1. ПОВОДОК: |центр − hold| > leash (AM_LEASH 8; при помощи группе AM_ASSIST_LEASH 100)
 │       → hold=INF, fighting=false, _resume_march → return
 ├─ 2. СКАН (адаптивно): now ≥ next_scan ?
 │       между сканами — прежний foe, если жив, ≤ 1.25·radius и в секторе марша (am_cone_memory)
 │       скан: _scan_enemy = unit_grid.enemy_at(центр, _scan_radius, faction)  ◄ ПЕРВЫЙ, не ближайший
 │             _scan_radius = clamp(max(range·1.15 + 2, aggro_radius), 1, AM_SCAN_MAX 40)
 │             копейщик: max(4.875, 5) = 5 м;  лучник 25 м: 30.75 м
 │       не в секторе марша (_in_march_cone, AM_CONE_COS 0.5 = ±60°) → foe = null
 │       next_scan = now + {бой 900 | марш 1750 | покой 3000} × (0.8..1.2)
 │    2б. foe нет → ударивший нас (_hit_foe, AM_HIT_SEC 1.5, конус 0.7) → far_threat
 │    2в. foe нет → угроза группы (_grp_threat, AM_THREAT_SEC 2.0) в AM_ASSIST_R 90
 │          line-группа → встать и держать фронт (OQ_MOVE на месте)
 │    far_threat → leash=100, подход СТРОЕМ (_assist_move; стрелок на 0.8 дальности,
 │          пехота на 1 м), переприказ при сдвиге > 6 м или раз в 2 с → return
 │    foe рядом → fighting=true, hold=центр, clear=0, wait=0.6
 │          fsid = _front_target (фронт на фронт по группе клика)
 │          squad_attack_squad(sid, fsid, dforced) → очередь OQ_ATTACK каждому (не forced, без замка!)
 │          стрелкам вне дальности — шаг на 0.8 дальности (_archers_close_in) → return
 │    2г. постройка в секторе (AM_BLD_R 12, am_buildings) → forced-атака всем раз в 3 с → return
 ├─ скана не было, а дерёмся → return
 ├─ кто-то ещё рубится (_any_engaged) → clear=0, wait=0.6; стрелки подтягиваются к цели стреляющего → return
 ├─ врага нет → hold=INF, leash=8
 ├─ 3. clear += 1; < AM_CLEAR_TICKS 2 → return; wait -= 0.3; > 0 → return
 ├─ 4. ДОШЛИ? |центр − dest| ≤ AM_ARRIVE 4 или прошли точку (passed, am_no_reform):
 │       дрались и точка впереди > AM_RETURN_AHEAD 6 → _resume_march к ней (am_return_forward)
 │       arrived=true, am_marching.erase, squad_close_ranks(sid, fought)  ◄ смыкание ПО МЕСТУ, если дрались
 │       группа дошла целиком → squad_clear_order + cancel_squad всем (+ _restore_stance)
 └─ 5. не дошли: не дрались → _keep_column (темп, «потерянные» — переиздание марша);
                 дрались → fighting=false, _resume_march(sid, alive, dest, run)
```

### 4.3 Очередь приказов

`_enqueue` (95) / `_drain_orders` (138): бюджет `ORDER_BUDGET_USEC` 1500 мкс на
кадр, не меньше `ORDER_MIN_PER_FRAME` 1; боец в очереди один (новый приказ
заменяет); `_issue` (120) ставит `GameManager.probes.ctx = "attack_move"`, чтобы
зонд не считал перехват снятием приказа игрока. Отмена режима — `_drop_orders`.

### 4.4 Как боец видит [A]

Для бойца [A] — это обычный `command_move` с `_march_pending` (марш помнится) и
время от времени `command_attack(foe, false)` без замка. Поэтому:
- стрелок бросает цель за дальностью (нефорсированная) — командир это
  компенсирует `_archers_close_in`, а `am_archer_hold_fire` (8373-8379) подменяет
  на достижимую;
- после гибели цели боец сам возобновляет марш (`_resume_march` в
  `_process_attack` 7907);
- `squad_close_ranks` на марше [A] отказывает (`am_no_reform`, GameManager
  5952-5957), чтобы не тащить ушедших вперёд назад.
- `_resume_march` командира (1522): переносит РАЗМЕТКУ на вектор к точке,
  точка позади по `mdir` → строимся на месте (`arrived`).
- Застой `_stall_check` (1261): нет прогресса `AM_STALL_GAIN` 1 м за
  `AM_STALL_MS` 4000 и половина IDLE → переиздать марш (`am_stall_resume`).

### 4.5 Чем [A] отличается

| | Обычный ПКМ-марш | ПКМ-атака | [A] | «Защита» [S] |
|---|---|---|---|---|
| кто ищет врага | боец сам (авто-агро 5 м от поста, перехват заслона на марше) | замок на отряде-цели | командир: один скан на отряд раз в 0.9-3 с, радиус 5 м (копьё) | боец, только длина копья, только перед фронтом |
| замок цели | — | да, отрядный, до истребления | **нет** (forced=false) | как у приказа |
| после боя | стоит где кончил / `_march_pending` → марш | следующая жертва того же отряда → соседний отряд (16 м) → стоит | возобновляет марш к ТОЙ ЖЕ точке, строится по месту боя | на исходную разметку (`hold_home`) |
| погоня | поводок 8 м от места взятия (CHASE_LEASH) | 45 м от точки приказа | 8 м от места стычки (AM_LEASH), сектор марша ±60° | нет |
| реакция на удар по соседнему отряду группы | нет | нет | вся группа в 90 м (`_grp_threat`) | нет |
| постройки по дороге | нет | — | да, в 12 м в секторе (forced) | нет |

---

## 5. После уничтожения цели

### 5.1 Событие гибели

`Unit._on_attack_target_died(who)` (4024-4070): отписка от `died`,
`attackers -= 1` у павшего, `attack_target = null`, `_target_pad = 0`,
колонка цели в ядре `set_target(-1)`, `_retarget_timer` = фаза `(soa % 6)·0.033`
(размазывает волну перенацеливания на ~5 кадров, `phase_keep`). Гибель цели
будит дремлющих атакующих (`TickSnooze`: цель невалидна) — остаток кулдауна
переезжает в `_attack_timer` (`_atk_wake`). Если боец был под напором/
автопилотом ядра — возвращается в автомат.

### 5.2 Следующий тик: `_process_attack` при `attack_target == null` (7810-7931)

```
 ├─ _melee_grip = false
 ├─ forced + _hold_goal_set + «Защита» → _phalanx_march (стена доходит до точки)
 ├─ _retarget_timer -= delta; > 0 → return    (RETARGET_RETRY_SEC 0.2)
 ├─ [замок] target_lock:
 │     _lock_next_victim():
 │        здание → живо? / соседнее в BUILDING_CHAIN_RANGE 26 (якорь погони снят)
 │        отряд  → squad_pick_member(_lock_squad) → _prefer_in_range
 │                 пусто и lock_chain_squad (игрок) → squad_lock_chain (GameManager 5721):
 │                    best_enemy в LOCK_CHAIN_RANGE 16, не паника, не тот же отряд,
 │                    запомнено LOCK_CHAIN_KEEP_MS 1500 → _lock_squad = новый
 │     нашлась → set_attack_target, _attack_is_forced = true → return
 │     нет → release_target_lock("target_destroyed"), _hold_loose(), _atk_pending=false
 ├─ seek = forced ? max(range 2.5, FORCED_RETARGET_RANGE 6) : range
 ├─ _leash_from = INF        (поводок отряда отсчитывается заново)
 ├─ seek_wide = «Защита» ? seek : max(seek, AGGRO_RADIUS 5)
 ├─ pick = squad_duel_target(sid, me, seek)   ← враг отряда большинством (_recalc_melee, 400 мс),
 │                                               наименее обстрелянный из него, в пределах seek
 │        ?? _find_nearest_enemy_in_range(seek_wide, "retarget_lost")
 ├─ set_attack_target(pick); _attack_is_forced = was_forced and pick != null
 └─ pick == null:
       _march_pending и _resume_march() → return      (марш продолжается)
       _atk_pending  и _resume_attack() → return      (исходный приказ атаки: та же цель
                                                        или squad_pick_member её отряда; пусто → замок снят)
       state = IDLE; _charge_order = false
       отряд не в бою (squad_in_combat ложно: ни у кого нет цели и не били 3 с)
          → call_deferred squad_close_ranks(sid, true)   ◄ «собрался в строй» ПО МЕСТУ
```

### 5.3 Где встаёт и куда возвращается

- `_hold_where_i_stand` (2240): `post_pos = здесь`, `_post_valid`,
  `_settled = false`. `_hold_loose` (2249) добавляет `_post_loose = true`
  (`idle_form_up`) — пост не из разметки, и обход смыкания его не судит как
  «ноль дрейфа»; разметку перецентрует `squad_close_ranks` → `_slots_recentered`
  (5659: передняя шеренга у передних, `REFORM_FRONT_Q` 0.9, курс по
  `REFORM_FACE_AGREE`).
- Разворот 29.10/31.10: после победы отряд НЕ идёт на старый пост («догнал,
  уничтожил — собрался в строй» по месту). Исключение — [S] (`hold_home`) и [A]
  с точкой впереди (`am_return_forward`).
- Поводок погони: якорь отряда `squad_pursuit_anchor` (4686) ставится ПЕРВЫМ
  дотянувшимся (8660-8664), снимается при новом приказе, отходе, конце погони
  (`squad_pursuit_release`). Сорвал один — `_end_squad_pursuit(fled_sid)` (2195)
  останавливает всех, кто гонит бойцов того же отряда-беглеца и не в упор.
- Снятие замка при истреблении: `_lock_next_victim` → null →
  `release_target_lock("target_destroyed")`; с `lock_chain_squad` сначала
  пробуется соседний отряд в 16 м (без этого отряд стоял в 10-15 м от следующего
  врага за радиусом 5 м — qa_no_retreat D1).

### 5.4 Смыкание `squad_close_ranks(sid, force)` (GameManager 5952)

Отказы: [A] на марше (`am_no_reform`), любой боец под `target_lock`, спящий
(`reform_skip_dormant`), отходящий по приказу (`retreat_squad_lock`). Инициаторы:
боец при выходе из боя (7930, force), `_sweep_reform` по дрейфу (с откатом
`reform_backoff` 1.8→8 с и `REFORM_GIVEUP` 3), командир [A] по прибытии,
`squad_mark_hit` (одна отложенная попытка на окно обстрела). Разметка не
стирается на время боя — только блокируется.

---

## 6. Другие рода войск

Пути — от `scripts/`. Имена проверены grep'ом; отсутствующие в коде помечены **[НЕТ]**.

### 6.1 Мечник — `Warrior.gd` (extends Unit)

- **Что:** собственная инициатива узкая, зато есть рывки и щит.
- **Радиус агро:** `aggro_radius()` :21 = `WARRIOR_AGGRO_RADIUS` 5.0. После рывка на `RUSH_HOT_SEC` 6 с действует горячка `RUSH_AGGRO_R` 14.0 (:67/:69).
- **«Яростный набег»** (двойной ПКМ): `start_rage_dash()` :147.
  - Серия `RAGE_HITS` 10 плюс `bonus_rage_hits`.
  - Скорость ×1.45, кулдаун ×0.45 с полом 0.26 с (:307–315), срок `RAGE_SEC` 18.
  - Толчок ×2.6 и в `_push_power` (:320), и в `_push_after_cap` (:335).
  - Обычный и мощный удар чередуются через `_rage_step % 2` (:226). `RAGE_STRONG` (:95) не читается.
- **Конец рывка — событие:** `_rush_aggro()` :174 → `unit_grid.best_enemy(self, 14, CROWD_PENALTY)` → `command_attack(foe, true)`. Здесь берётся ЛУЧШИЙ враг, а не первый, как в базовом скане. Вызывается из `_set_sprinting` :193 и `_update_guard` :539.
- **Щит:**
  - `_update_guard()` :536 вызывается из `tick_visual` :516, то есть на ВИЗУАЛЬНОЙ частоте.
  - Поводы поднять: обстрел (`GUARD_HOLD_MS` 1600), стойка «Защита», стена щитов (≤ `SHIELD_WALL_RANGE` 8 м до цели в набеге), `melee_guard_up` :397.
  - В рукопашной: после `MELEE_SERIES` 3 ударов щит открыт на 1200 мс.
- **Урон:** `_incoming_damage_factor` :485 сначала зовёт `super` (:491). Срез в лоб: стрелы 0.70, рукопашная 0.50, «Защита» 0.80 (:363–370). Удар в спину проходит мимо щита (`GUARD_FRONT_COS` 0.0).
  - `take_damage` :475 ставит угрозу.
  - `notify_incoming_fire` :452 разворачивает стоящего к стрелку.
- **Рассечение:** `_after_melee_hit` :259 — соседи в `attack_range + 0.8`, сектор cos 0.15. Каждый 4-й обычный удар мощный (:237).
- **Рывок «вольно»** (Unit.gd):
  - `EASE_RUSH_DIST` 10, `EASE_RUSH_MULT` 1.7, `EASE_RUSH_SEC` 6 (:576–585).
  - Запуск — `start_ease_rush()` :598 из `command_attack` при forced + стойке "attack" (:3508).
  - Отряд — через `GameManager.squad_ease_engage` :12950, только для spearman/warrior.
- **Сон:** `_process_can_sleep` :603 — не спит в замахе, под угрозой, в набеге и в окне рукопашной.
- **Не переопределено** (всё как у копейщика): `pursues_target`, `holds_ground_on_aggro`, `pursuit_limit`, `aggro_leash`.

### 6.2 Лучник — `Archer.gd`

- **Не преследует:** `pursues_target()` = false (:505), `holds_ground_on_aggro()` = true (:489).
- **Не спит физикой:** `may_sleep_physics()` = false (:502) → флаг `FTickAlways` (Unit.gd:2615). Обход дрёмы ядра лучнику не положен.
- **Подмена цели:** `Unit._prefer_in_range` :3706 — на бойца того же отряда, до которого уже дострелить.
- **Под [A]:** `AM_ARCHER_STOP_FRAC` 0.95 (Unit.gd:449). Раз в 0.5 с проверяется `_squad_cached_enemy(range*0.95)` (Unit.gd:7543–7557) → `command_attack(foe,false)`, марш помнится.
- **Радар отряда:** `GameManager._sweep_squad_radar` :7425.
  - Период 500 мс (2 Гц), фаза `(sid*37) % 500`.
  - Сканирует знаменосец (`_radar_scout` :7496) в `attack_range + RADAR_MARGIN` 5.
  - Фазы IDLE / LOCKED / FIRE / MARCH; на марше радар только смотрит.
  - Пинок — `squad_radar_kick` :7630 из `command_attack` (Unit.gd:3673).
- **Залп:** `_sweep_volleys` GM:7679.
  - Окно открывается, когда готовы ≥ 0.7 живых, или через `VOLLEY_FORCE_MS` 2500.
  - Окно 200 мс, пауза 900 мс.
  - Точка пересчитывается в миг выстрела (`squad_volley_point` :7808, кэш на физкадр).
  - Туча `clamp(spread, 1.10, 3.2)` — Archer.gd:607–645.
  - Стрелок ждёт окна в `_may_strike_now` :464.
- **Упреждение:** `_lead_point` :419, два прохода, `LEAD_FACTOR` 1.0, потолок 14 м.
- **Выучка:** `ARCHER_DRILL` 0..7 — разброс 1.35→0.66, темп 0.85→1.25. Без отряда — уровень 3.
- **Дальность:** потолок `attack_range_cap` 25 (unit_stats_config:53), зажим в `clamp_attack_range` Unit:3681 / Archer:318. Цель дальше `_shot_reach() + 0.75` — не стреляет (:596).
- **Снайпер** (archer_2d/3d):
  - Снайперы — первые N по номеру, пересчёт раз в 0.5 с (`_refresh_sniper` :296).
  - Выбор цели `_snipe_pick` :333: беглецы и одиночки → модель целевого отряда (×4) → уже занятые.
  - Под замком игрока бьёт только модели указанного отряда (:350).
  - Сам снимает беглецов стоя (`_snipe_autonomous` :280).
- **Веса:** `cav_target_weight` 2.2 — главная добыча конницы. `stance_slows_move` false.

### 6.3 Монах — `Monk.gd`

- **Не боец:** `command_attack` :121 — `pass`, `is_combatant` false (:271), `may_sleep_physics` false.
- **Тик — скан, а не такт:** `tick_physics` :345.
  - Период `heal_tick_sec` :1424 = `MONK_SCAN_SEC` 1.2 / (1 + bonus), пол 0.3, разброс ±15 %.
  - Канал воскрешения `_tick_res` идёт покадрово (:363).
- **Автомат `_monk_step` :386:** отход → бегство пациента (`_squad_fleeing` :455) снимает лечение → ПКМ (`_order_sid`) → `_pick_patient_squad` :510 → `_care_squad`/`_care_lone` → `_go_to_front` :795 → дремота 1.5 с.
- **Счёт пациента** (0..2): (1 − hp/hpmax) + недостача штата. Второе слагаемое — только у умеющего воскрешать.
- **Позиция:**
  - `stand_dist` = `MONK_HEAL_RADIUS` 20 × 0.7.
  - В тылу относительно врага (`_enemy_dir_from` :104, скан 30 м).
  - Шаг не чаще 0.6 с; разнос монахов — `_tick_spacing` :845.
  - Под [A] монахами командует `SquadCommander._support_tick` (:686 → :1207): `SUPPORT_KEEP` 9 м от угрозы.
  - Функции `monk_support_positioning` **[НЕТ]** — так называется стенд.
- **ПКМ:** `command_heal` :135. Приказ сопровождает ОТРЯД: павший пациент → живой сосед (`_order_alive` :158). Здоровый отряд дальше 6 м — монах идёт следом (:194).
- **Воскрешение:** `_try_resurrect` :1006, канал 5 с.
  - Встаёт В ОТРЯД через `GM.raise_squad_for` :8647: свой отряд → ближайший того же рода в 30 м → −1.
- **Защита** (`take_damage` :1047), по порядку: Святой Щит → Второе дыхание → самовоскрешение → super → `_step_away_from` :1118 (10 м к своим; под приказом игрока не отходит).

### 6.4 Конница (кабаны) — `Unit.gd` + `GoblinPigRider.gd` + `CavalryCommander.gd`

- **Своего класса нет:** механика — в Unit, числа — `STATS.goblin_rider` (unit_stats_config:127–151). `charge_range` 14, `min_runup` 10, `speed_mult` 1.8, `impact_frac` 0.5, `breakthrough` 2.0.
- **Взвод разгона:** Unit.gd:8013–8035. Дальше 14 м — взвод; ближе — `is_charging`; путь копится в `_charge_path`.
- **Удар `_charge_impact` :9649** (натиск тратится всегда):
  - Разбег засчитывается, если проехал ≥ 10 м и прямо (≥ 0.85 пути).
  - Копья в лоб (`repels_charge` + `_faces_charge`) → волны 0.5/0.25.
  - Задний всадник полосы → `_cav_rear_hit` :9624.
  - Сектор → `CavalryImpactHandler.profile`: фланг ×1.5, тыл ×2.0.
  - В лоб без копий → `_charge_rows` :9836, затем въезд в дыру `push_smooth`.
- **Продавливание** `_apply_push` :9449: шаг = clamp(diff·0.15, 0.04, 0.4), множитель конницы ПОСЛЕ потолка. Отлёт — `_tick_fling` :10073 (вода → `drown`).
- **GoblinPigRider:**
  - `aggro_radius` 20, `target_prio_mode` 2 (скан по весу).
  - `pursuit_limit` 40 только при `hunting`, иначе 7.
  - В отходе приказы атаки игнорирует (:71).
- **Странность:** при `cav_commander` собственная охота `_tick_hunt` не зовётся (:89–90), `hunting` не взводится — поводок остаётся пехотные 7 м. `aggro_leash` орды = max(14, aggro+2) = 22 (Unit.gd:10160).
- **CavalryCommander — один мозг на отряд**, такт 0.25 с, состояния IDLE / RUNUP / CHARGE / MELEE / WITHDRAW / REFORM:
  - Цель: `SEEK_R` 34 по весу (лучник 2.2 > мечник 1.6 > копейщик 1.0; «Защита» 0.4).
  - Разбег 17 м вбок (`_go_runup` :349). С разгона бьёт только первая линия (`FRONT_DEPTH` 1.2, `_go_charge` :309).
  - Выход из рубки (`_melee_exit` :271): копья в лоб / потери 0.2 / увязли 0.4 / 4 с.
  - Отход 18 м со сменой стороны (`_go_withdraw` :363), `MAX_PASSES` 2, отдых 20 с.

### 6.5 Рабочий — `Worker.gd`

- **Отряд учётный:** `SINGLE_AGENT_TYPES` (GM:4039), `squad_is_single_agent` :4043 — без шеренги, смыкания и разметки.
- **Фазы в `tick_physics` :1576:** BUILDING `_process_build`, GATHERING `_process_gather` :2030, RETURNING `_process_return` :2095, MOVING. Автомат овец `SheepPhase` (:574, `_process_sheep` :1051) идёт первым. `may_sleep_physics` false.
- **Скорость:** 4.0 пустой / 2.8 с грузом.
- **Бой:** `command_attack` :277 бросает работу. Затем и при ударе (`take_damage` :295) зовётся `GM.workers_rally` :8744.
  - Не больше 4 чужих у обидчика, не чаще 3 с на сторону, радиус сбора 14 м.
  - Строящие, дерущиеся и бегущие в укрытие не идут.
- **Колокол:** `shelter_workers` :9134 → снимок задачи (`shelter_snapshot` :351) → отход к `deposit_point` → `shelter_resume` :365. В отходе ни ответа на удар, ни авто-агро. Функции `_flee` **[НЕТ]**.

### 6.6 Гоблины

- **GoblinAI.gd:**
  - Очередь приказов: `_order_move` :1831 / `_order_attack_squad` :1836 / `_order_attack_node` :1845.
  - Новый приказ вычищает недоданный (`_drop_orders` :1851).
  - Разбор — `_drain_orders` :1856, бюджет `ORDER_BUDGET` 40 бойцов за кадр; исполнитель `_issue` :1868.
  - Отряд в бою приказов не получает (`_squad_idle` :1219).
  - **[НЕТ]** в коде: `ORDER_BUDGET_MEMBERS` (200 — это EnemyAI.gd:3336, ИИ людей), `REISSUE_KEEPALIVE_SEC`, `_issue_orders`. CLAUDE.md в разделе «Гоблины» описывает их по старым именам.
- **Агро орды = обзор:** `Unit.aggro_radius` :10174 → `vision_radius(attack_range)`. У людей — `AGGRO_RADIUS` 5.
- **Строй толпой:** `goblin_config.horde_offset` :519 (золотой угол, `HORDE_SPREAD` 1.2).
- **FordHold.gd** (`ford_hold`):
  - Якорь — 0.4 отрядов, копейщики первыми; ответ в 24 м, поводок 18 м.
  - Крылья обходят край фронта на 18 м и уходят на 4 м за фронт.
  - Переприказ не чаще 6 с. Точки входа `exec_anchor` :277 / `exec_wing` :326.
- **WaveMarch.gd:**
  - Привалы: 45 м от базы, 30 перед бродом, 28 за ним; ждать не дольше 35 с.
  - Скан передовыми раз в 8 с, контакт 40 м.
  - Эшелоны `_split_echelons` :144: 3 полосы при ≥ 5 отрядах.
- **Gnoll.gd / GnollAI.gd:**
  - Охота только на рабочих (`prey_near` :194, 45 м, по 2 на жертву). `pursues_target` = `hunting` (:274).
  - Поводок 10 м; зона проверяется раз в 0.5 с.
  - Кайт 6→9 м (`_tick_kite` :488). Стая за вожаком (`_tick_patrol` :682).
- **BigGoblin.gd:**
  - Скан заморожен на время КД (`_may_scan_now` :203, повтор за 0.6 с до готовности).
  - Охота 28 м, `pursuit_limit` 60 при охоте. Эскорт пехоты в 30 м (`_escort_target` :322).
  - Свип ±60° до 6 целей (`_sweep_now` :508).
- **Troll.gd / TrollLair.gd:**
  - Агро 12 м. Погоня бросается через 10 с без удара или дальше 45 м (`_tick_chase` :980).
  - Голод → к овцам (`_tick_hunger` :105). Три взмаха и одышка 2.75 с.
  - Помощь от логова `on_guard_hit` :900: солидарность при ≥ 2 задетых за 10 с; подмога на 0.35 запаса (`call_guards` :852).

### 6.7 Свинобосс — `PigBoss.gd` + `PigBossCommander.gd`

- **Мозг:** такт 1.0 с, состояния IDLE / COMMAND / WITHDRAW / FLEE / RECOVER. Свите в бою приказов нет, остальным — не чаще 8 с, через очередь орды.
- **Таран:** `ram_begin` :883 → RAM_RUN (`_tick_ram` :988).
  - Пробивает 2 ряда, затем драка 30 с.
  - Запуск — при ≥ 10 копейщиках в 40 м. Откат 600 с (в Hit & Run — 60 с).
  - Копья не держат (`immune_to_spears`).
  - Удары на бегу `_ram_swing` :1051 раз в 0.45 с (`boss_ram_swing`).
- **Hit & Run** (`_hr_begin` :1367): налёт 35 с, до 3 точек по 7 с. Точка — центр чужого отряда в 24 м (`_hr_next_point` :1438), стрелки ×2. Отход прочь от лучников (`_hr_retreat` :1479).
- **Ярость** (`_tick_rage` :682): hp ≤ 0.20 → скорость ×1.25, КД ×0.70; hp ≤ 0.05 → ×1.5 / ×0.45 / урон ×1.5.
- **Отход и бегство:** отход при hp < 0.25, возврат при > 0.60. Бегство на базу при ≤ 0.12 (`_begin_flee` :669). Лечение до 0.95.

### 6.8 Гарнизон на крыше — `RoofGarrison.gd` (RefCounted, не Unit)

- **Стрельба:** модуль стреляет сам (`_tick_body` :481) через `_on_attack_fired` бойца.
  - Урон ×1.30, дальность ×1.30. Стреляют только видимые на крыше.
  - Цель — `nearest_of_side` ядра (`_pick_target` :451), перевыбор раз в 0.25 с.
  - Ручная цель `order_fire` :415 держится до 2 дальностей.
- **Укрытый снят с карты ядра:** `set_off_map(true)` (Castle.gd:394 → Unit.gd:1447 → ArmySoA.gd:185).
- **Попадания по зданию** (`Castle.take_damage` :571): стрела — 100 % в стены и 50 % в крышу (`absorb_ranged_hit` :656, самому здоровому).

### 6.9 Сводка переопределений (база — `Unit.gd`)

| Виртуал (строка базы) | Кто переопределяет |
|---|---|
| `pursues_target` :8810 | Archer (false), Gnoll (= `hunting`) |
| `holds_ground_on_aggro` :8821 | Archer (true) |
| `repels_charge` :705 | Spearman, GoblinSpearman |
| `immune_to_spears` :711 | PigBoss |
| `nav_clearance` :308 | Troll |
| `sep_radius` :269 | BigGoblin, Gnoll, GoblinPigRider, GoblinSpearman, Troll, PigBoss |
| `aggro_leash` :10160 | Gnoll (10) |
| `pursuit_limit` :10244 | BigGoblin (60/7), GoblinPigRider (40/7), PigBoss (40) |
| `aggro_radius` :10174 | Warrior (5/14), Spearman, GoblinPigRider (20), Troll (12), PigBoss (18) |
| `_process_can_sleep` :5241 | Warrior, Spearman |
| `_incoming_damage_factor` :11576 | Warrior (зовёт super), Spearman |
| `may_sleep_physics` :1536 | false: Archer, Monk, Worker, BigGoblin, Gnoll, Troll, PigBoss; условно: GoblinPigRider |
| `target_prio_mode` :1273 | GoblinPigRider, PigBoss (2) |
| `target_prio_scan` :1260 | Archer |
| `cav_target_weight` :1268 | Archer 2.2, Warrior 1.6, Worker 0.9, Spearman |
| `is_combatant` :9368 | Monk, Worker (false) |
| `stance_slows_move` :8830 | Archer (false) |
| `answers_far_fire` :10186 | Gnoll (false), Troll |
| `_check_auto_aggro` :10377 | BigGoblin, Troll |
| `player_order_active` :1992 | Monk |

`tick_physics`, `take_damage`, `command_attack` и `command_move` дополнительно переопределены у Monk, Worker, PigBoss и GoblinPigRider.

---

## 7. Узкие места и странности

Только наблюдения с адресами; правок нет.

### 7.1 Правила, живущие в двух языках (обязаны совпадать)

| Правило | C# | GDScript |
|---|---|---|
| ядро тела под билетом 0.55 | `ArmyCore.PassCoreFrac` (994) | `Unit.PASS_CORE_FRAC` (119) |
| скольжение наружу 0.25 | `PassSlideOut` (997) | `PASS_SLIDE_OUT` (124) |
| геометрия шага (вода → скала → ствол → фундамент → чужие) | `BatchMoveRows` (2804) | `Unit._move_blocked` (6495) — запасная дорога |
| скольжение у скалы, сторона по чётности | 2847-2910 | 6517-6530 (`get_instance_id() & 1`) |
| «отход сквозь строй не проходит» | `StepFlagMask` без `FRetreating` (998) | `_move_blocked` |
| полоса рядов 0.12 вдоль | `SquadRecalc` 6876 / `SquadRanks` 2276 | `SpatialGrid.allies_ahead` 94 |
| пол своих `ALLY_FLOOR_*` | `SetAllyFloor` (1025) | `Unit.ALLY_FLOOR_OWN_TIGHT` (200) и др., передаются каждый кадр (GameManager 700-705) |
| стражи дрёмы/автопилота (досягаемость, срок 0.5 с) | `TickSnooze`, `AutopilotPass` | `_arm_hold_autopilot`, `_arm_autopilot`, `_arm_pullup` (1123/908/950) — числа передаются аргументами, но смысл «что считать упором» дублируется (`_enemy_contact` ставит ядро, читает GDScript) |

### 7.2 Мёртвый или спящий код при текущих ручках

- `SquadBox.gd` целиком и `Unit._box_hold`/`box_enter`/`box_set` (8905-8993) —
  `box_front = false`. CLAUDE.md описывает коробку как действующую механику
  «Коробка отряда в бою (ТЗ 24.10)» — в партии её нет.
- `ArmyCore.BatchCombat` и `GameManager.atk_need` — `batch_combat = false`;
  гейт в `tick_physics` 6049 и ворота `F_ATK_SIMPLE` (5970-5977) считаются
  только при включённой ручке. Комментарий 4048-4056 о `_tgt` на строке
  павшего — риск спит ровно из-за выключенной ручки.
- `_hits_my_squad` (10702) — `hold_answer_flank = false`: фикс «копейщики в [S]
  стоят, пока их бьют три красных сбоку» (зонд qa_spear_stupor) выключен.
- `_sweep_phalanx_press` — ранний выход при `hold_monolith = true` (4466).
- `PHALANX_PULL_UP_SINGLE = false` (10682) — ветка 10459 никогда не идёт.
- `_rear_line`/`_rear_step` (6029-6033) — `battle_lines` выключен по замеру.
- `_matrix_driven` — `squad_matrix = false`.
- `Spearman.FORMATION_AGGRO_RADIUS` (846) = 5.0 = `Unit.AGGRO_RADIUS` (444):
  переопределение `aggro_radius()` у копейщика сейчас ничего не меняет.

### 7.3 Один таймер — четыре смысла

`_aggro_timer` используется как такт покоя (6082), такт `hold_at_reach` стоящей
фаланги (8112), такт заслона на подходе (8431), такт `march_at_hand` хода стены
(9140), такт `box_hold` (8957) и такт перехвата на марше (`_process_move`,
7576). Переход между состояниями наследует остаток таймера от другого смысла:
боец, вставший в IDLE с `_aggro_timer` = 1.9 с из `blocker_march`, 1.9 с не
посмотрит вокруг (если `_clear_enemy` ложно). Не ошибка, но источник
«задумчивости» на границе состояний.

### 7.4 Кэш цели отряда — один слот, разные радиусы

`squad_target_get` (13038-13049) отвергает ответ при другом радиусе. В одном и
том же отряде копейщиков в «Атаке» одни бойцы спрашивают `watch` = 5 (или 7 в
бою, или 12 при `ease_seek`), а `_squad_cached_enemy(attack_range)` из ветки
«Защита»/`forest_at_hand` — 2.5. Если стойка одна на отряд, радиусы совпадают;
но `in_fight` меняет `watch` 5 → 7 покадрово по мере того, как
`squad_in_combat` переключается, и кэш перезаписывается чередованием —
знаменосец сканирует чаще, чем раз в 0.4 с. Цена — лишний `best_enemy` на
отряд, не поведение.

### 7.5 Двойная проверка леса

`_check_auto_aggro` 10553-10560 зовёт `forest_between` для найденной цели, а
`_find_nearest_enemy_in_range` 11225-11227 уже отбросил цель за лесом
(`forest_scan_los`). При обеих ручках включённых вторая проверка в авто-агро
срабатывает только для цели из отрядного кэша (её искал знаменосец из другой
точки) — это оправдано, но для `cache_off`/`cache_miss_range` путь проверяется
дважды.

### 7.6 Таймер покоя стартует с «тихо», а не с «горячо»

`_check_auto_aggro` первой строкой ставит `AGGRO_INTERVAL_CALM` 2.0 (10378) и
переводит на 0.5 только при находке. Отряд `in_fight` без цели у этого бойца и
без `nearby` в 7 м будет переспрашивать раз в 2 с — задний ряд широкого
отряда входит в бой с задержкой до 2 с после того, как фронт уже рубится.
`_sweep_join_fight` (круг 1 с) частично это закрывает.

### 7.7 `[A]`-скан берёт первого попавшегося

`SquadCommander._scan_enemy` (1837) → `unit_grid.enemy_at` → `ArmyCore.EnemyAt`
(2507) возвращает ПЕРВОГО живого чужого в радиусе, не ближайшего (2504-2506,
намеренно, ради цены). У копейщика радиус 5 м — безразлично; у лучника 30.75 м
«первый» может быть дальним, затем `_front_target` всё равно переразложит по
фронту, а `squad_attack_squad` выберет каждому ближайшего из отряда-цели — но
ОТРЯД-цель задан этим случайным первым. Поведение стабильно (порядок обхода
детерминирован), но не «ближайший враг».

### 7.8 `squad_members()` — не читатель, а в путях выбора цели он

`squad_pick_member` (12743) и `_prefer_in_range` (3718) зовут
`GameManager.squad_members(sid)`, который распускает опустевший отряд в
геттере (CLAUDE.md, ловушки). В `_lock_next_victim` это и есть ожидаемый путь
«отряд истреблён → null», но побочное действие внутри скана цели — источник
гонок с `_disband_squad` в кадре последней смерти.

### 7.9 Часы

`squad_on_march` (12931) кэширует ответ по `Engine.get_physics_frames()`, а не
по `army_ticks`/`Unit.phys_frame` (как `squad_in_combat`). При `army_tick_div`
= 1 они совпадают; при делителе кэш протухал бы на полкадра — противоречит
правилу «фазы от `army_ticks`».

### 7.10 Что НЕ вызывает ответа

- Отходящий (`retreating`) идущий — никогда (только стоящий,
  `retreat_answer_stuck`).
- Бегущий (`sprinting`) в IDLE не смотрит авто-агро (6081) — страховка
  `idle_sprint_clear` снимает бег при входе в покой.
- Под `_forced_move_pass` (билет выхода из тел) ответ на удар не даётся
  намеренно.
- Паникующий — ничего (`command_attack` 3503).

### 7.11 Стоимость, которую стоит помнить

- Поиск целей ≈ 4.7 % кадра (комментарий 7887); `process_attack` — 25 % тика
  свалки до дрёмы; тыловой напор +0.34 мс; дрёма +0.47 мс (CLAUDE.md).
- `_end_squad_pursuit` и `_squad_member_in_reach` — O(n) по составу, но по
  событию.
- `squad_pick_member` — O(n) по чужому отряду на КАЖДОГО бойца при раздаче
  приказа 60 бойцам = O(60·60); очередь командира и `_drain_orders` нарезают это
  по кадрам.

---

## 8. Событие → реакция

| Событие | Кто замечает | Реакция копейщика | Где |
|---|---|---|---|
| ПКМ игрока по врагу | `SelectionManager` | `command_attack(lock)`: замок на ОТРЯД, жертва — наименее обстрелянный; в «Защите» — точка стены | SM 3250, Unit 3486 |
| ПКМ по земле | `SelectionManager` | `command_move`, замок снят, `_march_pending`, отход снимается | Unit 3056 |
| [A] | `SquadCommander` | марш + скан командира 5 м раз в 0.9-3 с, нефорсированные атаки, возврат к маршу | SC 359, 651 |
| [S] / [C] | `set_selection_stance` | смена `holds_ground`; [S] после стычки — на исходную разметку | SC 335/343 |
| враг вошёл в 5 м от стоящего в «Атаке» (отряд в чистом поле) | коридор отряда → `_clear_enemy=false` → авто-агро раз в 2 с | идёт к нему (`forced = far`), если в 14 м от знаменосца, не за лесом, не за обрывом, не бегущий | 10590-10671 |
| враг в 12 м от стоящего игрока в «Вольно» | то же, `ease_seek` | весь отряд `squad_ease_engage` + рывок, если отряд не на марше | 10662-10670 |
| враг на длину копья у стоящей фаланги | `hold_at_reach` 0.5 с / контакт | бьёт, если перед фронтом | 8112-8119, 10479 |
| шаг упёрся в чужое тело | ядро `BatchMoveRows` → `_enemy_contact` | немедленный перехват заслона, сцепка | 7577, 8432 |
| меня ударили вплотную | `take_damage` | ответ обидчику (под замком — только с 1.6 м) | 11460-11500 |
| меня обстреляли с 12+ м, отряд стоит без приказа | `take_damage` → `_answer_far_fire` | контратака отрядом `squad_counter_charge` | 10196 |
| по отряду попали | `squad_mark_hit` | `squad_in_combat` 3 с; одна отложенная попытка смыкания | GM 5481 |
| моя цель умерла | сигнал `died` | через 0.2 с: следующая из того же отряда (замок) → соседний отряд 16 м → враг отряда большинством → ближайший в 6/5 м → марш/приказ → IDLE + смыкание по месту | 4024, 7810 |
| отряд-цель истреблён | `_lock_next_victim` → null | замок снят, пост «где стою» | 7848 |
| цель убежала за 7 м от первого касания | поводок | бросить, снять замок, встать, остановить весь отряд | 8309-8352 |
| цель убежала за 45 м от точки приказа (ПКМ) | `lock_chase` | замок снят | 7804 |
| цель-не-ПКМ увела за 8 м от места взятия (игрок) | `_leash_check` | бросить, домой/встать, отряд 5 с не контратакует | 9041 |
| цель запаниковала и ушла за max(rng+1, 5) | 7984 | отпустить | 7984-7992 |
| застрял на подходе 2×0.5 с | `_tick_stuck` | ближайший в 5 м, forced | 8410-8418 |
| строй разъехался > 0.7 м, 0.65 с тихо | `_sweep_reform` | `squad_close_ranks`; 3 неудачи → мёртвая остановка | GM 4363 |
| отряд разорван в бою, ≥2 стоят без дела | `_sweep_join_fight` 1 с | подтянуться к своим | GM 5852 |
| потери отряда ≥ порога паники | `_sweep_morale` 0.25 с | бегство прочь от врага, `command_attack` отказан | GM 9956 |
| перезарядка истекла в упор | ядро `TickSnooze` | пробуждение за 0.15 с, удар на ближайшем тике | AC 4068 |
| таран конницы | `_charge_impact` у всадника | копейщик лоб держит (`repels_charge`), иначе разлёт `_tick_fling` | Unit 9649, Spearman 841 |
