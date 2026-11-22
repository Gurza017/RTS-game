# Архив ТЗ 20.11.2026 — аудит FPS и багов по партии .exe 19.11

Полный отчёт для владельца: `docs/FPS_AUDIT_2026-11-20.md` (копия в загрузках).
Здесь — то, что нужно следующему заходу.

## Что сделано (все ручки `perf_config`, по умолчанию ВКЛ)

- `horde_pacing` (`spawn_config.PACE_*`): рейды по часам после 60:00 сняты (`PACE_RAID_UNTIL_SEC` 3600,
  `RaidManager._late_entries`) — РАЗВОРОТ ТЗ 27.10 «после часа давление выше»; пауза волн вожака
  ×0.65 → ×0.8 (30-60 мин) и ×0.45 → ×0.6 (после часа); новая волна ждёт, пока в прежних живых > 450
  (`GoblinAI._pace_hold`, счётчик `pace_holds`) и 150 с после срока штурма; разбег эшелонов 6 → 16 с
  (`WaveMarch._echelon_points`), групп у брода 10 → 16 с.
- `horde_home_plain`: дорога домой без признака отхода, если врага нет в 35 м (`GoblinAI._home_retreat`).
- `order_batch_line` / `order_batch_attack` / `order_batch_min_men` 150: растяг ПКМ и ПКМ-атака большой
  группой — по отрядам через `SelectionManager._ob_hold`. Стенд, читающий посты сразу после такого
  клика ≥ 150 бойцов, обязан звать `order_queue_flush()`.
- `boss_spawn_slice`: свита Свинобосса — босс + 4 сразу, остальные в `Main._horde_q`. Стенды с
  `spawn_boss_squad` (qa_pig_boss, qa_pig_ram, qa_pig_hitrun, qa_tz1030) снимают ручку в `_ready`.
- `home_guard_frame_budget`: бюджет `HomeGuard._drain_q` на КАДР, а не на вызов. `qa_squad_arrival` C1
  читает общий `Unit.zone_arrivals` и мигал (7 из 27) — стенд снимает ручку; кто попадал в счётчик,
  не проверено.
- `tail_spread`: свипы массы/пыли и марш-аудио переносятся на кадр, если хвост тика уже потратил 2 мс.
- `order_marks_adaptive`: период пересборки указателей приказов 6 + N/60 кадров, потолок 30.
- `gnoll_patrol_passable`: точка патруля гнолла через `nearest_passable`.
- `probe_banner_quiet`, `probe_override_quiet`: шум зондов из лога убран, счётчики и `last_banner` остаются.
- Сторож тяжёлых кадров: «физика (узлы / после узлов)», «_process вне этапов», секция `physcb` в телеметрии.
- `qa_frame_split/Party` печатает профиль тика при `knob=profile_physics:1` (копилка чистится на `from=`).

## Замеры

- .exe быстрее редактора ×1.65-1.85 по CPU-части (qa_mass_ford/Probe seed=7 mul=2.4 speed=1, парой).
- Старый .exe → новый, свободная машина, один прогон: средний 89 → 95, 1 % худших 48 → 50,
  минимум 31 → 36, пик замеса 40 → 47 FPS_cpu (кадровая часть 12.2 → 7.7 мс: goblin_ai и cm_route);
  физика свалки ~13 мс не изменилась.
- Реплей сейва (Party slot=1 am=horde): число тяжёлых кадров в шуме; хвост тика ≥ 6 мс 13 → 0.
- Партия: кадр в провале 30 мс = физика 15 + _process 7.9 + после 7.1.

## Ловушки

- `qa_horde_pace/Probe` СЛОМАН: поминутная сводка встаёт на 60-й минуте (часы партии?), процесс
  крутится без конца. A/B темпа орды не получен.
- `qa_live_audit/Probe -- minutes=80`: бот-игрок проигрывает на 21-42-й минуте — для «после часа» не годится.
- Прогон релиз-стенда пишет в `user://logs/exe` и ротирует лог владельца — сначала копия.
- Python-патч через heredoc с `\` + перевод строки склеивает строку (код остаётся валидным, но длинным).
- `git checkout <файл>` на этом дереве стирает дни незакоммиченной работы — не откатывать git-ом.
- `spawn_slice_n` 4 пробовали и вернули 10 (выигрыш не измерен).

## Не сделано

Смыкание `REFORM_MOVES_NOW` 14 → 6; красный ИИ курсором (`ai_command_squads_defensive` 9-15 мс);
вылазка пня порциями; прогрев арта баллисты/крыши/лент босса; `am_damp_early` в SquadCommander;
рабочие красного в MOVING у цели в закрытой клетке; очередь лечения для отряда из одного;
`no_control_back` без владельца (отряд 588); скачки текстур по 1365 КБ; `_process` до 51 мс на границе
минуты; штурмы после часа (кулак 1500-2900) — решение владельца; полный шлюз 227 стендов не прогнан
(список — `E:\Games	ts_gate_base\gate_list.txt`).

---

# Второе, третье и четвёртое письма 20.11.2026

Отчёты владельцу: `docs/HORDE_FRONT_FORD_FPS_2026-11-20.md` (второе),
`docs/TZ_2026-11-20_LETTER3.md` (третье), `docs/TZ_2026-11-20_LETTER4.md` (четвёртое).
Все правки — ручками `perf_config`, по умолчанию ВКЛ.

## Второе письмо: штаб орды, брод, FPS волны вожака

- `horde_front` — `scripts/goblin/HordeFront.gd`: волна (вожака у `GoblinAI._front_tick`, штурм по
  часам у `GoblinFortressAssaultEvent`, скан раз в 3 с) при чужом отряде ближе 55 м встаёт линией
  поперёк курса в 34 м, места по ширине отрядов, туши в центре, конница на крыльях за краем линии;
  ввод порциями (`DOSE`, флаг обхода, конница шире), лишние ждут, на ждущих напали — вступают сами.
  РАЗВОРОТ: групповое агро штурма со 110 м → порции фронта; финт и снос построек при живом фронте
  не перебивают его; набеги (`KIND_RAID`) фронтом не строятся. Стенд `qa_horde_front` (18).
  Стенды старого штаба (`qa_army_hq`, `qa_horde_file`) снимают `horde_front` в `_ready`.
- `am_ranged_by_kind` — командир [A] узнаёт стрелка по роду (`Unit.ranged_kind()`, лучник и
  катапульта; `SquadCommander._ranged`), а не по `pursues_target()` (ложно у любой пехоты в
  «Защите»: копейщиков строило «линией стрельбы» каждые 4 с, 7800 приказов за 130 с на сейве 3;
  `_def_forced` был ложен всегда). Затор у брода под [A] = «Защита» + чужие на своём берегу. Зонды
  `qa_ford_jam/Probe|Save|Mass`.
- `giant_cull` (ядро `GiantBlock`: далёкие гиганты отсекаются одним сравнением) и `sas_core`
  (`ArmyCore.PickFoe*` для `squad_attack_squad`): −1.0…−1.5 мс ядра в свалке headless. Зонд
  `qa_boss_wave/Probe` (`ab=1`). Провал FPS — число дерущихся + пики штаба (`go_waves` 24-40 мс) и
  командира [A] (13-37 мс), не выход волны. 50+ в свалке НЕ достигнуто.

## Третье письмо

- `goblin_no_knockback` (Unit._apply_push для фракции гоблинов без `charge_push_mult > 1`;
  `BigGoblin` взмах без `BIG_KNOCKBACK`) — РАЗВОРОТ «отброс — у туш» 19.11.
- `remnant_autoburn` (`Main._remnant_check/_remnant_tick`): нет боевых юнитов, из построек только
  склады/недострои — горят сами за 6 с с шагом 1.5 с, рабочие гибнут.
- `garrison_heal_card` (`Castle.garrison_heal_info`, `HUD._garrison_card/_card_heal_bar`).
- `pumpkin_fields_wide` (`Main.CAMP_PUMPKIN_FIELDS_WIDE`).
- Лучники под [A]: `am_archer_support` (враг ближайшего дерущегося своего в «дальность + 28 м»),
  `am_archer_watch` (дозор после прибытия — НОВАЯ инициатива стрелков вопреки ТЗ 17.09, ждёт решения
  владельца), `fire_line_rows_reach`. Стенд `qa_am_archers_save/Test`, зонд `/Probe`.
- Стенд `qa_tz1120` (13). Ловушка: `qa_tz1014` A11 — кэш `RaidManager._cache_tick` совпадал со
  счётчиком тактов блока A10; стенд сбрасывает кэш.

## Четвёртое письмо

- П. 1-2: `form_hint_auto_off` (превью строя гаснет через 5 с), `form_preset_keep_mode` (РАЗВОРОТ
  18.11: [3] не трогает [1]/[2]), `tab_glow_once`, `tab_cycle_close`. Стенд `qa_tz1120ui` (32);
  `qa_formation_keys` C5б/C6 и `qa_worker_tab` D6в ветвятся по ручкам.
- П. 3 красный ИИ: `red_plan_carry`, `red_stable_slots`, `red_front_block` (`scripts/ai/RedFront.gd`),
  `red_target_prio` (таблица `ai_start_army_limit.RED_TARGET_PRIORITY`, режим 3 скана ядра,
  колонка `_pcls`), `red_patrol_calm`, `red_pu_cells_fix` (СТАРЫЙ БАГ: `_pu_snap` писал в копию
  `PackedInt32Array` — один боец игрока на клетку 45 м). Стенд `qa_red_front/Test` (16), зонд
  `/Save -- file=… ab=…`. На save_1 итог смешанный: качель сбора RedMarch/RedFront не добита.
- П. 4: `horde_front_prio` — порция 3 (обход 1), туши/тролли первой порцией в лоб,
  `HordeFront.PREF` по роду. `qa_horde_front` F9.
- П. 6: `big_spacing` (`goblin_config.big_layout`, шаг 3.5 м; ядро `_gapR`/`SetGiantGap` 2.8 м
  только между тушами), `big_flip_steady` + `big_flip_hold_ms` 250 (450 краснил `qa_big_walk`
  «влево» 5 %). Стенд `qa_tz1120big` (13), зонд `/Probe`. Исходный «туда-сюда» не воспроизведён.
- Копии агентов: `E:\Games\tts_work_{ford,fps,arch,ui,red,big,am}` (патчи `*.patch`), бэкапы
  сейвов `E:\Games\_tts_saves_backup_1120`, `_tts_saves_backup_1120b` (good = save_1, good 2 = save_2).
