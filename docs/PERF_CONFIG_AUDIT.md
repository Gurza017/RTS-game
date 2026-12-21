# Ревизия ручек `scripts/perf_config.gd` (генерируется `tools/knob_audit.py`)

Всего ручек: **923**. «Игра» — сколько раз имя встречается в `scripts/` и `csharp/` (без самого конфига), «стенды» — в `qa_*`, «конфиг» — внутри `perf_config.gd`.

- Булевых, включённых по умолчанию и не упомянутых ни в одном стенде: **368** — кандидаты «стало нормой» (ветку `false` можно удалить вместе с ручкой).
- Не читаются ни игрой, ни самим конфигом: **0**.


## Отладка, измерители, зонды — 33

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `am_archer_watch` | bool | `false` | 2 | 0 | 0 | 1765 | выкл. |
| `class_meter` | bool | `false` | 2 | 25 | 1 | 18 | выкл. |
| `cmd_meter` | bool | `false` | 62 | 54 | 0 | 20 | выкл. |
| `cmd_other_stacks` | bool | `false` | 14 | 12 | 1 | 1219 | выкл. |
| `defer_probe` | bool | `false` | 3 | 1 | 2 | 55 | выкл. |
| `ff_trace` | bool | `false` | 4 | 0 | 0 | 67 | выкл. |
| `fps_probe` | bool | `true` | 4 | 0 | 0 | 74 | норма |
| `fps_probe_sec` | float | `30.0` | 2 | 0 | 1 | 75 |  |
| `frame_watch` | bool | `true` | 6 | 3 | 1 | 44 |  |
| `frame_watch_gap_sec` | float | `2.0` | 1 | 0 | 0 | 47 |  |
| `frame_watch_ms` | float | `45.0` | 3 | 0 | 1 | 45 |  |
| `frame_watch_units` | bool | `false` | 2 | 0 | 0 | 49 | выкл. |
| `front_band_debug` | bool | `false` | 4 | 3 | 0 | 61 | выкл. |
| `hq_log` | bool | `true` | 5 | 0 | 0 | 34 | норма |
| `hq_probe` | bool | `true` | 2 | 4 | 0 | 63 |  |
| `probe_banner_quiet` | bool | `true` | 2 | 0 | 0 | 38 | норма |
| `probe_override_quiet` | bool | `true` | 2 | 0 | 0 | 40 | норма |
| `probes_ext` | bool | `true` | 15 | 4 | 0 | 36 |  |
| `profile_physics` | bool | `false` | 39 | 66 | 2 | 14 | выкл. |
| `scan_meter` | bool | `false` | 9 | 23 | 0 | 16 | выкл. |
| `sep_meter` | bool | `false` | 1 | 3 | 0 | 22 | выкл. |
| `squad_probes` | bool | `true` | 6 | 26 | 0 | 57 |  |
| `sys_meter` | bool | `false` | 164 | 42 | 2 | 53 | выкл. |
| `tag_meter` | bool | `false` | 3 | 6 | 1 | 51 | выкл. |
| `telemetry` | bool | `true` | 14 | 21 | 0 | 28 |  |
| `telemetry_deep` | bool | `true` | 2 | 1 | 1 | 32 |  |
| `telemetry_inc_flush` | bool | `true` | 1 | 0 | 0 | 42 | норма |
| `telemetry_sec` | float | `10.0` | 2 | 0 | 0 | 29 |  |
| `telemetry_spike_fps` | float | `30.0` | 2 | 0 | 0 | 30 |  |
| `tgt_spam_probe` | bool | `true` | 1 | 0 | 0 | 65 | норма |
| `tick_meter` | bool | `false` | 10 | 107 | 1 | 24 | выкл. |
| `vis_meter` | bool | `false` | 8 | 44 | 1 | 26 | выкл. |
| `wave_march_log` | bool | `true` | 2 | 0 | 0 | 59 | норма |

## Сеть и лобби — 18

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `coop_map_scale` | float | `1.0` | 7 | 4 | 1 | 90 |  |
| `lobby_alliances` | bool | `true` | 12 | 16 | 1 | 88 |  |
| `lobby_map_scale` | float | `1.3` | 10 | 10 | 0 | 92 |  |
| `lobby_slots` | bool | `true` | 24 | 33 | 2 | 86 |  |
| `net_cmd_strict` | bool | `true` | 4 | 1 | 0 | 83 |  |
| `net_cmds` | bool | `true` | 4 | 0 | 0 | 103 | норма |
| `net_end` | bool | `true` | 2 | 0 | 0 | 112 | норма |
| `net_fx` | bool | `true` | 5 | 0 | 1 | 101 | норма |
| `net_garrison` | bool | `true` | 6 | 0 | 0 | 108 | норма |
| `net_live` | bool | `true` | 7 | 1 | 0 | 116 |  |
| `net_menu` | bool | `true` | 2 | 6 | 0 | 114 |  |
| `net_play` | bool | `false` | 11 | 16 | 3 | 94 | выкл. |
| `net_port` | int | `24570` | 8 | 5 | 0 | 96 |  |
| `net_sites` | bool | `true` | 4 | 0 | 0 | 105 | норма |
| `net_snap_hz` | float | `10.0` | 2 | 0 | 0 | 98 |  |
| `net_stats_sec` | float | `10.0` | 3 | 0 | 0 | 118 |  |
| `net_tower_fx` | bool | `true` | 2 | 0 | 0 | 110 | норма |
| `net_world` | bool | `true` | 7 | 2 | 0 | 81 |  |

## Орда, гоблины, дикие — 86

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `boar_charge_cd_sec` | float | `8.0` | 1 | 0 | 0 | 1886 |  |
| `boar_charge_speed_k` | float | `0.8` | 1 | 0 | 0 | 1885 |  |
| `boar_charge_strict` | bool | `true` | 3 | 2 | 0 | 1879 |  |
| `boar_fight_on` | bool | `true` | 1 | 0 | 0 | 1755 | норма |
| `boar_rear_charge` | bool | `true` | 8 | 3 | 0 | 1888 |  |
| `boar_rear_runup_k` | float | `0.5` | 2 | 0 | 1 | 1889 |  |
| `boar_runup_tol` | float | `0.7` | 3 | 0 | 0 | 1884 |  |
| `boss_aura` | bool | `true` | 1 | 4 | 0 | 380 |  |
| `boss_aura_icons` | bool | `true` | 3 | 0 | 0 | 391 | норма |
| `boss_banner_back` | bool | `true` | 2 | 0 | 0 | 468 | норма |
| `boss_big_weapon` | bool | `true` | 8 | 0 | 0 | 395 | норма |
| `boss_dmg_x2` | bool | `true` | 3 | 6 | 0 | 487 |  |
| `boss_flee_base` | bool | `false` | 3 | 11 | 0 | 400 | выкл. |
| `boss_flee_break` | bool | `true` | 1 | 4 | 0 | 483 |  |
| `boss_goblin_cry` | bool | `true` | 2 | 0 | 0 | 406 | норма |
| `boss_hit_run` | bool | `true` | 6 | 9 | 0 | 485 |  |
| `boss_horn` | bool | `true` | 7 | 5 | 0 | 387 |  |
| `boss_iron_morale` | bool | `true` | 2 | 3 | 0 | 489 |  |
| `boss_rag_banner` | bool | `true` | 2 | 2 | 0 | 404 |  |
| `boss_rage` | bool | `true` | 3 | 8 | 0 | 397 |  |
| `boss_ram` | bool | `true` | 5 | 4 | 0 | 389 |  |
| `boss_ram_survive` | bool | `true` | 2 | 4 | 0 | 412 |  |
| `boss_ram_swing` | bool | `true` | 3 | 4 | 0 | 414 |  |
| `boss_screech` | bool | `true` | 7 | 4 | 1 | 382 |  |
| `boss_sortie` | bool | `true` | 9 | 7 | 0 | 402 |  |
| `boss_spawn_slice` | bool | `true` | 2 | 11 | 0 | 422 |  |
| `boss_surge` | bool | `true` | 3 | 14 | 0 | 416 |  |
| `boss_wave_sync` | bool | `true` | 5 | 0 | 0 | 519 | норма |
| `boss_withdraw` | bool | `false` | 3 | 7 | 0 | 385 | выкл. |
| `gnoll_no_retreat` | bool | `true` | 5 | 5 | 0 | 508 |  |
| `gnoll_patrol_passable` | bool | `true` | 1 | 0 | 0 | 338 | норма |
| `gnoll_scan_gate` | bool | `true` | 1 | 3 | 0 | 368 |  |
| `goblin_base_raze` | bool | `true` | 5 | 1 | 0 | 446 |  |
| `goblin_forge` | bool | `true` | 32 | 20 | 0 | 460 |  |
| `goblin_forge_ages` | bool | `true` | 11 | 5 | 0 | 462 |  |
| `goblin_late_raids` | bool | `true` | 3 | 4 | 0 | 444 |  |
| `goblin_late_surge` | bool | `true` | 2 | 2 | 0 | 436 |  |
| `goblin_legend_marks` | bool | `true` | 1 | 1 | 0 | 481 |  |
| `goblin_no_knockback` | bool | `true` | 2 | 3 | 0 | 557 |  |
| `goblin_ruin_big_mult` | float | `1.2` | 1 | 1 | 0 | 565 |  |
| `goblin_ruin_scale` | float | `0.85` | 2 | 0 | 1 | 561 |  |
| `goblin_ruin_sprite` | bool | `true` | 3 | 2 | 0 | 563 |  |
| `goblin_spear_no_stop` | bool | `true` | 2 | 0 | 0 | 553 | норма |
| `goblin_village` | bool | `true` | 13 | 10 | 0 | 370 |  |
| `horde_attack_horn` | bool | `true` | 4 | 5 | 0 | 393 |  |
| `horde_calm` | bool | `true` | 7 | 0 | 0 | 613 | норма |
| `horde_defeat_notice` | bool | `false` | 1 | 6 | 0 | 531 | выкл. |
| `horde_dense` | bool | `true` | 6 | 0 | 0 | 512 | норма |
| `horde_dormant_ms` | float | `1.5` | 2 | 0 | 1 | 659 |  |
| `horde_dormant_slice` | bool | `true` | 3 | 0 | 0 | 655 | норма |
| `horde_edge_entry` | bool | `true` | 4 | 40 | 0 | 491 |  |
| `horde_front` | bool | `true` | 7 | 9 | 0 | 539 |  |
| `horde_front_prio` | bool | `true` | 3 | 1 | 0 | 541 |  |
| `horde_gold_use` | bool | `true` | 10 | 9 | 0 | 464 |  |
| `horde_guard_orders_tick` | int | `4` | 3 | 0 | 0 | 662 |  |
| `horde_home_plain` | bool | `true` | 2 | 3 | 0 | 537 |  |
| `horde_hq_simple` | bool | `true` | 5 | 8 | 0 | 615 |  |
| `horde_map_adapt` | bool | `true` | 5 | 0 | 0 | 357 | норма |
| `horde_mend` | bool | `true` | 4 | 4 | 0 | 555 |  |
| `horde_order_damp` | bool | `true` | 7 | 0 | 0 | 559 | норма |
| `horde_order_ms` | float | `3.0` | 3 | 0 | 0 | 636 |  |
| `horde_pacing` | bool | `true` | 13 | 3 | 0 | 535 |  |
| `horde_reserve_slice` | bool | `true` | 3 | 0 | 0 | 434 | норма |
| `horde_simple_steady` | bool | `true` | 6 | 1 | 0 | 607 |  |
| `horde_spawn_budget` | int | `40` | 2 | 4 | 2 | 373 |  |
| `horde_spawn_ms` | float | `4.0` | 5 | 2 | 1 | 375 |  |
| `horde_spawn_now_n` | int | `1` | 2 | 0 | 0 | 658 |  |
| `horde_spawn_stagger` | bool | `true` | 2 | 4 | 0 | 372 |  |
| `horde_wave_vet` | bool | `true` | 12 | 7 | 0 | 466 |  |
| `lair_ford_sorties` | bool | `true` | 2 | 3 | 0 | 309 |  |
| `lair_guard_x3` | bool | `true` | 6 | 8 | 0 | 500 |  |
| `lair_layout_v2` | bool | `true` | 8 | 7 | 0 | 498 |  |
| `lair_revive` | bool | `true` | 6 | 3 | 0 | 506 |  |
| `lair_reward` | bool | `true` | 2 | 3 | 0 | 504 |  |
| `lair_sortie_march` | bool | `true` | 4 | 3 | 0 | 523 |  |
| `lair_sortie_ms` | float | `3.0` | 2 | 0 | 1 | 432 |  |
| `lair_sortie_slice` | bool | `true` | 3 | 2 | 0 | 431 |  |
| `lair_spawn_at_lair` | bool | `true` | 2 | 7 | 0 | 502 |  |
| `pig_boss` | bool | `true` | 81 | 36 | 1 | 378 |  |
| `troll_club_parts` | bool | `true` | 2 | 5 | 0 | 429 |  |
| `troll_corpse_cache` | bool | `true` | 2 | 0 | 0 | 424 | норма |
| `troll_windup_cycle` | bool | `true` | 6 | 3 | 0 | 427 |  |
| `truce_horde_calm` | bool | `true` | 14 | 5 | 0 | 632 |  |
| `truce_red_calm` | bool | `true` | 8 | 3 | 0 | 438 |  |
| `truce_strict` | bool | `true` | 12 | 33 | 1 | 527 |  |
| `truce_war_confirm` | bool | `true` | 2 | 1 | 0 | 630 |  |

## ИИ красного и штабы — 103

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `ai_apply_slice` | bool | `true` | 2 | 0 | 0 | 420 | норма |
| `ai_assault_fraction` | bool | `true` | 4 | 4 | 0 | 454 |  |
| `ai_corps` | bool | `true` | 5 | 4 | 0 | 475 |  |
| `ai_eco_v2` | bool | `true` | 5 | 9 | 0 | 472 |  |
| `ai_form_approach` | bool | `true` | 2 | 0 | 0 | 571 | норма |
| `ai_gather_max_m` | float | `120.0` | 2 | 0 | 1 | 641 |  |
| `ai_gather_safe` | bool | `true` | 3 | 7 | 0 | 640 |  |
| `ai_market_balance` | bool | `true` | 2 | 0 | 0 | 645 | норма |
| `ai_market_floor` | float | `2500.0` | 2 | 0 | 1 | 646 |  |
| `ai_market_hoard` | float | `40000.0` | 3 | 0 | 0 | 649 |  |
| `ai_market_lot` | float | `3000.0` | 2 | 0 | 1 | 648 |  |
| `ai_market_surplus` | float | `6000.0` | 4 | 0 | 1 | 647 |  |
| `ai_mission_sticky` | bool | `true` | 6 | 0 | 0 | 549 | норма |
| `ai_multi_castle` | bool | `true` | 4 | 5 | 0 | 479 |  |
| `ai_order_time_budget` | bool | `true` | 4 | 4 | 0 | 529 |  |
| `ai_pincer` | bool | `true` | 4 | 4 | 0 | 476 |  |
| `ai_plan_lost_reissue` | bool | `true` | 1 | 1 | 1 | 575 |  |
| `ai_pu_snapshot` | bool | `true` | 4 | 0 | 0 | 418 | норма |
| `ai_refill_home` | bool | `true` | 3 | 3 | 0 | 452 |  |
| `ai_regroup` | bool | `true` | 6 | 5 | 0 | 474 |  |
| `ai_regroup_whole` | bool | `true` | 3 | 4 | 0 | 450 |  |
| `ai_reissue_damp` | bool | `true` | 8 | 0 | 0 | 525 | норма |
| `ai_res_keepout` | bool | `true` | 2 | 3 | 0 | 621 |  |
| `ai_settle_sleep` | bool | `true` | 3 | 0 | 0 | 237 | норма |
| `ai_store_first` | bool | `true` | 6 | 2 | 0 | 440 |  |
| `ai_store_reach` | bool | `true` | 10 | 11 | 0 | 442 |  |
| `ai_strongpoint` | bool | `true` | 3 | 5 | 0 | 477 |  |
| `ai_wave_despread` | bool | `true` | 1 | 0 | 0 | 458 | норма |
| `ai_wave_hold` | bool | `true` | 3 | 3 | 0 | 456 |  |
| `ai_wave_stages` | bool | `true` | 4 | 6 | 0 | 515 |  |
| `ai_workers_no_fight` | bool | `true` | 3 | 0 | 0 | 626 | норма |
| `ai_write_slots` | bool | `false` | 2 | 0 | 0 | 551 | выкл. |
| `am_adaptive` | bool | `true` | 3 | 1 | 0 | 1279 |  |
| `am_archer_bld_range` | bool | `true` | 1 | 0 | 0 | 852 | норма |
| `am_archer_dest_scan` | bool | `true` | 2 | 0 | 0 | 1821 | норма |
| `am_archer_guard_keep` | bool | `true` | 2 | 0 | 0 | 1881 | норма |
| `am_archer_hold_at_dest` | bool | `true` | 2 | 2 | 0 | 1767 |  |
| `am_archer_hold_fire` | bool | `true` | 7 | 9 | 0 | 1547 |  |
| `am_archer_standoff` | bool | `true` | 2 | 0 | 0 | 1415 | норма |
| `am_archer_support` | bool | `true` | 4 | 0 | 1 | 1762 | норма |
| `am_assist_area` | bool | `true` | 2 | 0 | 0 | 1561 | норма |
| `am_assist_busy` | bool | `true` | 2 | 0 | 0 | 1787 | норма |
| `am_assist_pair_hold` | bool | `true` | 2 | 0 | 0 | 1305 | норма |
| `am_assist_quiet` | bool | `true` | 2 | 0 | 0 | 1563 | норма |
| `am_bld_wide` | bool | `true` | 3 | 0 | 0 | 874 | норма |
| `am_building_goal` | bool | `true` | 4 | 3 | 0 | 834 |  |
| `am_buildings` | bool | `true` | 1 | 0 | 0 | 721 | норма |
| `am_button_live` | bool | `true` | 3 | 6 | 0 | 1771 |  |
| `am_cav_scan_pad` | float | `5.0` | 3 | 0 | 0 | 1619 |  |
| `am_click_target` | bool | `true` | 1 | 3 | 1 | 959 |  |
| `am_defense_return` | bool | `true` | 4 | 3 | 0 | 1805 |  |
| `am_dest_after_queue` | bool | `true` | 1 | 1 | 0 | 848 |  |
| `am_drop_defense` | bool | `true` | 4 | 11 | 0 | 1773 |  |
| `am_foe_sticky` | bool | `true` | 2 | 2 | 0 | 1656 |  |
| `am_front_guard` | bool | `true` | 1 | 5 | 0 | 1423 |  |
| `am_group_route` | bool | `true` | 3 | 0 | 0 | 1413 | норма |
| `am_keep_engaged` | bool | `true` | 2 | 0 | 0 | 1785 | норма |
| `am_landed_guard` | bool | `true` | 3 | 1 | 0 | 1849 |  |
| `am_lost_fit` | bool | `true` | 3 | 2 | 0 | 1783 |  |
| `am_march_cone` | bool | `true` | 1 | 3 | 0 | 1327 |  |
| `am_move_quiet_dir` | bool | `true` | 4 | 0 | 0 | 1307 | норма |
| `am_no_panic_chase` | bool | `true` | 5 | 4 | 0 | 1775 |  |
| `am_no_reform` | bool | `true` | 7 | 3 | 0 | 1452 |  |
| `am_order_queue` | bool | `true` | 3 | 1 | 0 | 673 |  |
| `am_own_dest` | bool | `true` | 5 | 3 | 0 | 1348 |  |
| `am_passed_near` | bool | `true` | 2 | 0 | 0 | 1777 | норма |
| `am_ranged_by_kind` | bool | `true` | 3 | 0 | 0 | 1577 | норма |
| `am_ranged_cursor` | bool | `true` | 2 | 0 | 0 | 965 | норма |
| `am_rear_assist` | bool | `true` | 2 | 0 | 0 | 1421 | норма |
| `am_repeat_guard` | bool | `true` | 1 | 0 | 0 | 1760 | норма |
| `am_resume_back45` | bool | `false` | 2 | 0 | 0 | 1789 | выкл. |
| `am_squad_engage` | bool | `true` | 4 | 4 | 0 | 1571 |  |
| `hq_groups` | bool | `true` | 6 | 2 | 0 | 545 |  |
| `red_am_fit` | bool | `true` | 8 | 1 | 0 | 611 |  |
| `red_block_cav_side` | bool | `true` | 2 | 0 | 0 | 603 | норма |
| `red_defeat_modal` | bool | `true` | 1 | 5 | 0 | 470 |  |
| `red_echelons` | bool | `true` | 2 | 4 | 0 | 543 |  |
| `red_fist` | bool | `true` | 6 | 0 | 0 | 623 | норма |
| `red_front_block` | bool | `true` | 8 | 2 | 0 | 581 |  |
| `red_gate_posts` | bool | `true` | 2 | 0 | 0 | 410 | норма |
| `red_heal_queue` | bool | `true` | 5 | 1 | 0 | 617 |  |
| `red_hq` | bool | `true` | 5 | 0 | 0 | 408 | норма |
| `red_hq_assist` | bool | `true` | 2 | 0 | 0 | 619 | норма |
| `red_hq_simple` | bool | `true` | 7 | 0 | 1 | 605 | норма |
| `red_hq_slice` | bool | `true` | 4 | 0 | 0 | 652 | норма |
| `red_line_calm` | bool | `true` | 8 | 0 | 0 | 593 | норма |
| `red_line_steady` | bool | `true` | 5 | 0 | 0 | 591 | норма |
| `red_no_army_swing` | bool | `true` | 6 | 0 | 0 | 601 | норма |
| `red_nudge_after_plan` | bool | `true` | 5 | 0 | 0 | 599 | норма |
| `red_outposts` | bool | `true` | 2 | 0 | 0 | 624 | норма |
| `red_patrol_calm` | bool | `true` | 3 | 2 | 0 | 585 |  |
| `red_plan_carry` | bool | `true` | 4 | 3 | 0 | 577 |  |
| `red_pu_cells_fix` | bool | `true` | 2 | 0 | 0 | 587 | норма |
| `red_recovery` | bool | `true` | 14 | 0 | 0 | 628 | норма |
| `red_regroup_calm` | bool | `true` | 9 | 0 | 0 | 589 | норма |
| `red_reissue_cooldown` | bool | `true` | 5 | 0 | 0 | 597 | норма |
| `red_retal_stable` | bool | `true` | 5 | 0 | 0 | 595 | норма |
| `red_retreat_turn` | bool | `true` | 3 | 0 | 0 | 569 | норма |
| `red_scenario` | String | `"auto"` | 4 | 5 | 0 | 547 |  |
| `red_spread_targets` | bool | `true` | 3 | 4 | 0 | 567 |  |
| `red_stable_slots` | bool | `true` | 6 | 3 | 0 | 579 |  |
| `red_store_near` | bool | `true` | 6 | 1 | 0 | 609 |  |
| `red_target_prio` | bool | `true` | 5 | 5 | 0 | 583 |  |

## Картинка, эффекты, звук — 90

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `anim_adaptive` | bool | `true` | 0 | 0 | 1 | 1091 | норма |
| `anim_core` | bool | `true` | 9 | 4 | 1 | 157 |  |
| `anim_every_base` | int | `3` | 1 | 1 | 5 | 1092 |  |
| `anim_every_max` | int | `5` | 1 | 6 | 3 | 1093 |  |
| `anim_stretch_from` | int | `700` | 0 | 0 | 3 | 1095 |  |
| `anim_stretch_full` | int | `2000` | 0 | 0 | 2 | 1096 |  |
| `art_prewarm` | bool | `true` | 5 | 0 | 0 | 1309 | норма |
| `aura_follow_draw` | bool | `true` | 4 | 3 | 0 | 1150 |  |
| `aura_plus_hide` | bool | `true` | 3 | 2 | 0 | 1121 |  |
| `aura_ring_no_depth` | bool | `true` | 4 | 1 | 0 | 1152 |  |
| `ballista_whoosh` | bool | `true` | 5 | 4 | 0 | 840 |  |
| `banner_click` | bool | `true` | 1 | 3 | 0 | 967 |  |
| `banner_click_cloth` | bool | `true` | 2 | 0 | 0 | 969 | норма |
| `banner_outline_fast` | bool | `true` | 2 | 3 | 0 | 1124 |  |
| `banner_side_color` | bool | `true` | 2 | 0 | 0 | 1128 | норма |
| `banner_still_skip` | bool | `true` | 4 | 0 | 0 | 1119 | норма |
| `banner_swallow` | bool | `true` | 2 | 0 | 0 | 1126 | норма |
| `bob_fact` | bool | `true` | 13 | 2 | 0 | 1158 |  |
| `bone_sheet_anim` | bool | `true` | 3 | 2 | 0 | 1105 |  |
| `catapult_broken_dim` | bool | `true` | 1 | 0 | 0 | 1654 | норма |
| `catapult_flip_only` | bool | `true` | 3 | 2 | 0 | 1268 |  |
| `catapult_stone_v2` | bool | `true` | 7 | 2 | 0 | 1272 |  |
| `corpse_cap` | int | `5000` | 2 | 0 | 0 | 1130 |  |
| `corpse_faction_tint` | bool | `true` | 1 | 0 | 0 | 1134 | норма |
| `corpse_palette` | int | `0` | 5 | 2 | 0 | 1136 |  |
| `corpse_shadow` | int | `4` | 6 | 2 | 0 | 1138 |  |
| `corpse_shadow_red` | int | `0` | 5 | 0 | 0 | 1140 |  |
| `corpse_vivid` | int | `3` | 6 | 2 | 0 | 1142 |  |
| `decal_core` | bool | `true` | 5 | 4 | 0 | 159 |  |
| `decal_one_call` | bool | `true` | 6 | 0 | 0 | 1190 | норма |
| `fire_arrow_fx` | bool | `true` | 4 | 3 | 0 | 1117 |  |
| `fire_arrow_ground` | bool | `true` | 5 | 2 | 0 | 1299 |  |
| `fire_line_in_range_stay` | bool | `true` | 4 | 0 | 0 | 1831 | норма |
| `fire_line_keep_shooters` | bool | `true` | 2 | 0 | 0 | 1704 | норма |
| `fire_line_reserve` | bool | `true` | 3 | 0 | 0 | 1833 | норма |
| `fire_line_rows_reach` | bool | `true` | 2 | 0 | 0 | 1769 | норма |
| `fog_core` | bool | `true` | 16 | 5 | 1 | 169 |  |
| `fog_off_reveal` | bool | `true` | 2 | 0 | 0 | 1160 | норма |
| `fog_sleep` | bool | `true` | 1 | 1 | 0 | 152 |  |
| `fog_slow_div` | int | `6` | 6 | 0 | 0 | 1100 |  |
| `fog_wake_core` | bool | `true` | 5 | 2 | 0 | 193 |  |
| `fog_wake_split` | bool | `true` | 2 | 0 | 0 | 191 | норма |
| `gallop_fix` | bool | `true` | 12 | 2 | 0 | 993 |  |
| `gallop_handover` | bool | `true` | 2 | 0 | 0 | 995 | норма |
| `gallop_loud` | bool | `true` | 2 | 1 | 0 | 1030 |  |
| `horn_sparse` | bool | `true` | 3 | 4 | 0 | 1058 |  |
| `hud_live_counts` | bool | `true` | 1 | 3 | 0 | 963 |  |
| `hud_sel_memo` | bool | `true` | 4 | 0 | 0 | 1068 | норма |
| `lod_radius` | float | `90.0` | 3 | 6 | 1 | 1082 |  |
| `look_core` | bool | `true` | 23 | 9 | 0 | 183 |  |
| `mm_render_all` | bool | `true` | 13 | 6 | 0 | 1084 |  |
| `panic_garland` | bool | `true` | 5 | 1 | 0 | 1182 |  |
| `panic_garland_smooth` | bool | `true` | 3 | 1 | 0 | 1184 |  |
| `pose_events` | bool | `true` | 2 | 2 | 0 | 161 |  |
| `pose_safety_mult` | int | `6` | 2 | 0 | 1 | 162 |  |
| `prepanic` | bool | `true` | 4 | 0 | 0 | 1314 | норма |
| `queue_big_cells` | bool | `true` | 3 | 2 | 0 | 707 |  |
| `river_bank_boulders` | bool | `false` | 1 | 0 | 0 | 334 | выкл. |
| `river_flow_fx` | bool | `true` | 1 | 2 | 0 | 325 |  |
| `river_water_rocks` | bool | `false` | 2 | 0 | 0 | 332 | выкл. |
| `shadow_centre` | bool | `true` | 2 | 0 | 0 | 1154 | норма |
| `shield_hit_snd` | bool | `false` | 3 | 0 | 0 | 1056 | выкл. |
| `shock_mark_red` | bool | `true` | 2 | 1 | 0 | 1188 |  |
| `slot_fig_crop` | bool | `true` | 4 | 0 | 0 | 1046 | норма |
| `slot_fig_fit_height` | bool | `true` | 3 | 0 | 0 | 1052 | норма |
| `slot_fig_same_scale` | bool | `true` | 2 | 0 | 0 | 1044 | норма |
| `sound_pack_1127` | bool | `true` | 8 | 0 | 0 | 1054 | норма |
| `splash_on_water` | bool | `true` | 3 | 6 | 0 | 344 |  |
| `sprite_lod` | bool | `true` | 4 | 18 | 0 | 1080 |  |
| `sprite_node_quiet` | bool | `true` | 3 | 0 | 0 | 1086 | норма |
| `squad_card_stats_tip` | bool | `true` | 3 | 1 | 0 | 1016 |  |
| `squad_card_tip_off` | bool | `true` | 2 | 0 | 0 | 1013 | норма |
| `squad_panel_tight` | bool | `true` | 1 | 0 | 0 | 1018 | норма |
| `squad_panel_uniform` | bool | `true` | 1 | 0 | 0 | 1020 | норма |
| `tower_panel_compact` | bool | `true` | 4 | 2 | 0 | 844 |  |
| `tower_panel_fixed` | bool | `true` | 3 | 0 | 0 | 940 | норма |
| `ui_finger_cursor` | bool | `true` | 1 | 0 | 0 | 961 | норма |
| `ui_tex_keep` | bool | `true` | 5 | 0 | 0 | 971 | норма |
| `vis_core_path` | bool | `true` | 16 | 3 | 0 | 155 |  |
| `vis_dir_flip_clear` | bool | `true` | 1 | 0 | 0 | 1113 | норма |
| `vis_extra_from` | int | `2000` | 0 | 1 | 2 | 1098 |  |
| `vis_lod_quiet` | bool | `true` | 2 | 0 | 0 | 1111 | норма |
| `vis_quiet_rows` | bool | `true` | 10 | 0 | 0 | 1107 | норма |
| `vis_quiet_sync` | bool | `true` | 2 | 2 | 0 | 1109 |  |
| `vis_shards_extra` | int | `4` | 3 | 4 | 1 | 143 |  |
| `vis_wake_lite` | bool | `true` | 8 | 0 | 0 | 179 | норма |
| `walk_pose_fact` | bool | `true` | 6 | 0 | 0 | 235 | норма |
| `worker_panel_align` | bool | `true` | 2 | 0 | 1 | 795 | норма |
| `worker_panel_compact` | bool | `true` | 3 | 5 | 0 | 797 |  |
| `worker_panel_restyle` | bool | `true` | 2 | 0 | 0 | 756 | норма |

## Ядро: тик, шарды, сетка, навигация — 57

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `approach_leash_core` | bool | `true` | 3 | 0 | 0 | 189 | норма |
| `army_tick_div` | int | `1` | 5 | 3 | 2 | 129 |  |
| `arrow_core` | bool | `true` | 6 | 12 | 0 | 164 |  |
| `bld_wait_core` | bool | `true` | 8 | 0 | 0 | 255 | норма |
| `combat_core` | bool | `true` | 3 | 0 | 0 | 197 | норма |
| `core_threads` | int | `3` | 1 | 3 | 0 | 167 |  |
| `core_tick_list` | bool | `true` | 5 | 0 | 0 | 173 | норма |
| `forest_nav_solid` | bool | `true` | 7 | 10 | 0 | 295 |  |
| `front_band` | bool | `false` | 3 | 5 | 1 | 1488 | выкл. |
| `front_band_compact` | bool | `true` | 2 | 3 | 0 | 1857 |  |
| `front_band_ford_free` | bool | `true` | 1 | 0 | 0 | 311 | норма |
| `front_band_hold` | bool | `true` | 14 | 7 | 1 | 1490 |  |
| `front_band_near_free` | bool | `false` | 2 | 0 | 0 | 1863 | выкл. |
| `front_band_press` | bool | `true` | 3 | 0 | 0 | 1492 | норма |
| `front_band_skip_sep` | bool | `true` | 1 | 0 | 0 | 1494 | норма |
| `gc_low_latency` | bool | `true` | 2 | 0 | 0 | 1238 | норма |
| `map_field_core` | bool | `true` | 5 | 3 | 0 | 266 |  |
| `mix_core` | bool | `true` | 3 | 0 | 0 | 201 | норма |
| `nav_calls` | int | `0` | 8 | 21 | 1 | 273 |  |
| `nav_cliff_arc` | bool | `true` | 2 | 1 | 0 | 277 |  |
| `nav_detour_move` | bool | `true` | 2 | 0 | 0 | 275 | норма |
| `nav_loop_progress` | bool | `true` | 2 | 0 | 0 | 342 | норма |
| `nav_no_backstep` | bool | `true` | 3 | 3 | 0 | 319 |  |
| `nav_pinch` | bool | `true` | 3 | 2 | 0 | 321 |  |
| `nav_pocket_out` | bool | `true` | 5 | 11 | 0 | 293 |  |
| `nav_usec` | int | `0` | 4 | 20 | 1 | 272 |  |
| `order_batch` | bool | `true` | 21 | 19 | 2 | 241 |  |
| `order_batch_attack` | bool | `true` | 2 | 0 | 0 | 246 | норма |
| `order_batch_line` | bool | `true` | 2 | 0 | 0 | 245 | норма |
| `order_batch_min_men` | int | `150` | 5 | 0 | 1 | 251 |  |
| `order_batch_ms` | float | `2.5` | 2 | 0 | 1 | 243 |  |
| `order_batch_split` | bool | `true` | 13 | 0 | 1 | 248 | норма |
| `order_batch_split_ms` | float | `3.5` | 1 | 0 | 0 | 250 |  |
| `rear_press` | bool | `true` | 5 | 9 | 0 | 1236 |  |
| `rear_press_batch` | bool | `true` | 3 | 0 | 0 | 210 | норма |
| `rider_autopilot` | bool | `false` | 3 | 0 | 0 | 187 | выкл. |
| `route_dry` | bool | `true` | 4 | 0 | 0 | 323 | норма |
| `route_los_lazy` | bool | `true` | 1 | 0 | 0 | 329 | норма |
| `route_short_hop` | bool | `true` | 1 | 0 | 0 | 291 | норма |
| `sep_frames` | int | `0` | 0 | 1 | 2 | 126 |  |
| `sep_moved` | int | `0` | 0 | 1 | 2 | 125 |  |
| `shelter_slice` | bool | `true` | 2 | 0 | 0 | 836 | норма |
| `sleep_live_state` | bool | `true` | 1 | 1 | 0 | 216 |  |
| `sleep_wake_core` | bool | `true` | 5 | 0 | 0 | 195 | норма |
| `snooze_bld_hold` | bool | `true` | 1 | 0 | 0 | 124 | норма |
| `snooze_own_quiet` | bool | `true` | 3 | 0 | 0 | 199 | норма |
| `spawn_slice` | bool | `true` | 3 | 0 | 0 | 713 | норма |
| `spawn_slice_n` | int | `10` | 2 | 0 | 2 | 715 |  |
| `spawn_slice_shared` | bool | `true` | 2 | 0 | 0 | 838 | норма |
| `tail_core` | bool | `true` | 12 | 0 | 1 | 203 | норма |
| `tail_core_parts` | int | `15` | 5 | 0 | 0 | 205 |  |
| `tick_shard_1_max` | int | `800` | 0 | 0 | 1 | 133 |  |
| `tick_shard_2_max` | int | `1200` | 0 | 0 | 1 | 134 |  |
| `tick_shard_3_max` | int | `2200` | 0 | 0 | 1 | 135 |  |
| `tick_shards_auto` | bool | `true` | 0 | 0 | 1 | 131 | норма |
| `tick_shards_force` | int | `0` | 0 | 15 | 2 | 139 |  |
| `tick_shards_max` | int | `4` | 0 | 0 | 4 | 137 |  |

## Механики боя, строя, экономики и интерфейса — 536

| Ручка | Тип | Умолч. | Игра | Стенды | Конфиг | Строка | Пометка |
|---|---|---|---|---|---|---|---|
| `ability_cd_strict` | bool | `true` | 3 | 0 | 0 | 1648 | норма |
| `aggro_forest_los` | bool | `true` | 2 | 5 | 0 | 297 |  |
| `aggro_forest_run` | float | `3.5` | 7 | 1 | 0 | 299 |  |
| `aggro_whole_squad` | bool | `true` | 3 | 4 | 0 | 1523 |  |
| `ally_detour` | float | `0.8` | 1 | 0 | 0 | 1531 |  |
| `ally_floor` | bool | `true` | 2 | 1 | 0 | 1373 |  |
| `ally_floor_wide` | bool | `true` | 3 | 0 | 0 | 1468 | норма |
| `ally_pass` | bool | `true` | 2 | 2 | 0 | 1710 |  |
| `ally_queue_depth` | float | `3.0` | 1 | 0 | 0 | 772 |  |
| `approach_autopilot` | bool | `true` | 13 | 9 | 0 | 171 |  |
| `archer_declump` | bool | `false` | 12 | 0 | 0 | 1839 | выкл. |
| `archer_idle_wait` | bool | `true` | 3 | 0 | 0 | 1293 | норма |
| `archer_line_behind` | bool | `true` | 6 | 0 | 1 | 1841 | норма |
| `archer_line_declump` | bool | `false` | 2 | 0 | 0 | 1843 | выкл. |
| `archer_lock_idle_fire` | bool | `true` | 4 | 1 | 0 | 1537 |  |
| `archer_own_scan` | bool | `true` | 2 | 0 | 0 | 1829 | норма |
| `archer_queue_stop` | bool | `true` | 5 | 0 | 0 | 894 | норма |
| `archer_retarget_any` | bool | `true` | 2 | 0 | 0 | 1837 | норма |
| `army_count_badge` | bool | `true` | 6 | 4 | 0 | 1431 |  |
| `army_hq` | bool | `true` | 6 | 24 | 0 | 1276 |  |
| `arrow_body_hit` | bool | `true` | 2 | 0 | 0 | 1230 | норма |
| `arrow_reach_tint` | bool | `true` | 1 | 4 | 0 | 1377 |  |
| `atk_half_contact` | bool | `true` | 3 | 0 | 0 | 1246 | норма |
| `atk_leg_shared` | bool | `true` | 1 | 0 | 0 | 1323 | норма |
| `atk_snooze` | bool | `true` | 3 | 4 | 0 | 148 |  |
| `attack_sprint_contact` | bool | `true` | 1 | 0 | 0 | 1660 | норма |
| `audit_pack` | bool | `true` | 6 | 0 | 0 | 1248 | норма |
| `autosave_calm` | bool | `true` | 4 | 0 | 0 | 741 | норма |
| `ballista_hd` | bool | `true` | 1 | 0 | 0 | 705 | норма |
| `ballista_hide_garrison` | bool | `true` | 1 | 0 | 0 | 828 | норма |
| `bank_rock_grey` | bool | `true` | 2 | 0 | 0 | 336 | норма |
| `barracks_exit_fanfare` | bool | `true` | 3 | 3 | 0 | 689 |  |
| `barracks_gar_like_tower` | bool | `true` | 2 | 0 | 0 | 930 | норма |
| `barracks_panel_v2` | bool | `true` | 6 | 2 | 0 | 788 |  |
| `batch_combat` | bool | `false` | 8 | 7 | 0 | 146 | выкл. |
| `batch_move` | bool | `true` | 6 | 2 | 1 | 141 |  |
| `battle_lines` | bool | `false` | 5 | 0 | 0 | 1254 | выкл. |
| `battle_setup` | bool | `true` | 2 | 6 | 0 | 1073 |  |
| `big_bld_damage` | bool | `true` | 1 | 0 | 0 | 745 | норма |
| `big_corpse_dim` | float | `0.8` | 2 | 0 | 0 | 1168 |  |
| `big_flip_hold_ms` | int | `250` | 2 | 0 | 1 | 1643 |  |
| `big_flip_steady` | bool | `true` | 2 | 0 | 0 | 1642 | норма |
| `big_gap_m` | float | `2.8` | 2 | 7 | 1 | 1640 |  |
| `big_no_brake` | bool | `true` | 2 | 0 | 0 | 1795 | норма |
| `big_spacing` | bool | `true` | 4 | 2 | 0 | 1638 |  |
| `big_spot_m` | float | `3.5` | 3 | 0 | 1 | 1639 |  |
| `big_walk_speed_mult` | float | `1.0` | 1 | 0 | 0 | 1636 |  |
| `big_walk_stride` | bool | `true` | 3 | 0 | 0 | 1633 | норма |
| `bld_auto_repair` | bool | `true` | 4 | 3 | 0 | 701 |  |
| `bld_autopilot` | bool | `true` | 3 | 5 | 0 | 212 |  |
| `bld_double_click` | bool | `true` | 2 | 4 | 0 | 733 |  |
| `bld_finger_all` | bool | `true` | 8 | 0 | 0 | 918 | норма |
| `bld_group_panel` | bool | `true` | 2 | 1 | 0 | 735 |  |
| `bld_hp_mult` | float | `2.0` | 4 | 6 | 0 | 677 |  |
| `bld_pullup_core` | bool | `true` | 1 | 0 | 0 | 239 | норма |
| `bld_rear_hold` | bool | `true` | 3 | 0 | 1 | 876 | норма |
| `bld_work_icon` | bool | `true` | 4 | 3 | 0 | 687 |  |
| `blink_sync` | bool | `true` | 6 | 4 | 1 | 1873 |  |
| `blink_sync_queue` | bool | `false` | 1 | 0 | 0 | 920 | выкл. |
| `block_front_draw` | bool | `true` | 3 | 2 | 0 | 1817 |  |
| `box_front` | bool | `false` | 6 | 15 | 0 | 1363 | выкл. |
| `box_press` | bool | `true` | 1 | 7 | 0 | 1365 |  |
| `box_select_body` | bool | `true` | 5 | 3 | 0 | 1066 |  |
| `box_select_figure` | bool | `true` | 6 | 1 | 0 | 1064 |  |
| `build_all_sites` | bool | `true` | 2 | 1 | 0 | 928 |  |
| `build_cap_dim` | bool | `true` | 3 | 0 | 0 | 808 | норма |
| `build_cap_green` | bool | `true` | 5 | 2 | 1 | 810 |  |
| `build_cap_lock` | bool | `true` | 1 | 4 | 0 | 812 |  |
| `build_cap_silent` | bool | `true` | 2 | 0 | 0 | 814 | норма |
| `build_click_ack` | bool | `true` | 5 | 0 | 0 | 778 | норма |
| `build_click_foundation` | bool | `true` | 3 | 3 | 0 | 902 |  |
| `build_cursor_centre` | bool | `true` | 4 | 2 | 2 | 900 |  |
| `build_dense` | bool | `true` | 3 | 4 | 0 | 898 |  |
| `build_edge_footprint` | bool | `true` | 2 | 2 | 0 | 912 |  |
| `build_gap_m` | float | `0.5` | 3 | 2 | 2 | 882 |  |
| `build_menu_order` | bool | `true` | 2 | 1 | 0 | 926 |  |
| `build_no_overlap` | bool | `true` | 1 | 0 | 0 | 880 | норма |
| `build_ray_terrain` | bool | `true` | 2 | 0 | 0 | 884 | норма |
| `build_screen_overlap` | bool | `true` | 1 | 0 | 0 | 881 | норма |
| `build_stand_close` | bool | `true` | 11 | 3 | 0 | 910 |  |
| `build_unlock` | bool | `true` | 12 | 20 | 0 | 752 |  |
| `building_obstacles` | bool | `false` | 6 | 19 | 1 | 669 | выкл. |
| `building_shadow` | bool | `true` | 1 | 4 | 0 | 750 |  |
| `builtin_maps` | bool | `true` | 2 | 4 | 0 | 362 |  |
| `card_icon_auto` | bool | `true` | 1 | 0 | 0 | 1034 | норма |
| `card_no_example` | bool | `true` | 2 | 0 | 0 | 1036 | норма |
| `castle_click_queue` | bool | `true` | 4 | 4 | 0 | 780 |  |
| `castle_drop_from_tab` | bool | `true` | 1 | 0 | 0 | 790 | норма |
| `castle_rebuild_safe` | bool | `true` | 2 | 0 | 0 | 675 | норма |
| `castle_slots_2_8` | bool | `true` | 10 | 6 | 1 | 896 |  |
| `castle_trip_keep` | bool | `true` | 2 | 3 | 0 | 886 |  |
| `cav_breakthrough` | bool | `true` | 9 | 0 | 0 | 1264 | норма |
| `cav_carry` | bool | `true` | 10 | 0 | 0 | 1610 | норма |
| `cav_carry_half_w` | float | `1.0` | 3 | 0 | 0 | 1611 |  |
| `cav_cd_on_start` | bool | `true` | 8 | 0 | 0 | 1813 | норма |
| `cav_charge_cry` | bool | `true` | 4 | 11 | 0 | 1575 |  |
| `cav_cohesion_sticky` | bool | `true` | 1 | 0 | 0 | 1658 | норма |
| `cav_commander` | bool | `true` | 11 | 168 | 0 | 1274 |  |
| `cav_contact_charge` | bool | `true` | 3 | 4 | 0 | 1716 |  |
| `cav_contact_fights` | bool | `true` | 1 | 0 | 0 | 1706 | норма |
| `cav_fight_to_half` | bool | `true` | 2 | 0 | 0 | 1803 | норма |
| `cav_fist_click` | bool | `true` | 3 | 0 | 0 | 1042 | норма |
| `cav_fist_respect_lock` | bool | `true` | 1 | 0 | 0 | 1897 | норма |
| `cav_fist_tight` | bool | `true` | 2 | 0 | 0 | 1859 | норма |
| `cav_fly_through` | bool | `true` | 1 | 2 | 0 | 1737 |  |
| `cav_front_only` | bool | `true` | 1 | 0 | 0 | 1262 | норма |
| `cav_gallop_audio` | int | `2` | 3 | 6 | 0 | 991 |  |
| `cav_gap_stop` | bool | `true` | 1 | 0 | 0 | 1823 | норма |
| `cav_heavy_charge` | bool | `true` | 6 | 0 | 0 | 1573 | норма |
| `cav_lone_cap` | bool | `true` | 2 | 0 | 0 | 1266 | норма |
| `cav_no_knockdown` | bool | `true` | 1 | 0 | 0 | 1742 | норма |
| `cav_plow` | bool | `true` | 2 | 0 | 0 | 1749 | норма |
| `cav_shock` | bool | `true` | 3 | 3 | 0 | 1599 |  |
| `cav_start_k` | float | `0.45` | 4 | 0 | 1 | 1617 |  |
| `cav_start_sec` | float | `0.6` | 4 | 0 | 0 | 1616 |  |
| `cav_sweep_max_m` | float | `20.0` | 4 | 0 | 0 | 1612 |  |
| `cav_trample_fall` | bool | `true` | 4 | 3 | 0 | 1733 |  |
| `cav_wedge` | bool | `true` | 2 | 2 | 0 | 1714 |  |
| `charge_accel_sec` | float | `0.7` | 5 | 0 | 0 | 1614 |  |
| `charge_cd` | bool | `true` | 6 | 0 | 0 | 1645 | норма |
| `charge_cd_icon` | bool | `true` | 2 | 0 | 0 | 1022 | норма |
| `charge_cd_sec` | float | `15.0` | 4 | 2 | 1 | 1646 |  |
| `charge_core` | bool | `true` | 9 | 0 | 0 | 230 | норма |
| `charge_fist` | bool | `true` | 2 | 0 | 0 | 1757 | норма |
| `charge_fist_k` | float | `0.8` | 3 | 0 | 1 | 1758 |  |
| `charge_lance_sec` | float | `0.8` | 5 | 0 | 0 | 1744 |  |
| `charge_momentum` | bool | `true` | 3 | 0 | 0 | 1712 | норма |
| `charge_shield` | bool | `true` | 3 | 0 | 0 | 1718 | норма |
| `clash_audio_boost` | bool | `true` | 2 | 3 | 0 | 973 |  |
| `clash_fx` | bool | `true` | 2 | 4 | 0 | 1166 |  |
| `class_by_state` | bool | `false` | 0 | 1 | 1 | 1215 | выкл. |
| `cleaver_cursor` | bool | `false` | 3 | 0 | 0 | 975 | выкл. |
| `click_feedback_defer` | bool | `true` | 2 | 0 | 0 | 1026 | норма |
| `click_sel_memo` | bool | `true` | 4 | 0 | 0 | 1028 | норма |
| `click_target_all` | bool | `true` | 3 | 5 | 0 | 1038 |  |
| `close_ranks_packed` | bool | `true` | 2 | 0 | 0 | 1291 | норма |
| `cmd_src` | String | `""` | 56 | 1 | 3 | 1216 |  |
| `cmd_total` | int | `0` | 8 | 29 | 3 | 1217 |  |
| `cohesion_post_zone` | bool | `true` | 1 | 1 | 0 | 1395 |  |
| `cohesion_strict` | bool | `true` | 2 | 5 | 0 | 1405 |  |
| `contact_row` | bool | `true` | 3 | 0 | 0 | 1506 | норма |
| `crowd_arrive` | bool | `true` | 2 | 0 | 0 | 1871 | норма |
| `deep_even_rows` | bool | `true` | 2 | 0 | 0 | 1354 | норма |
| `def_wall_nav` | bool | `true` | 4 | 0 | 0 | 1847 | норма |
| `door_patience_at_gate` | bool | `true` | 3 | 1 | 0 | 1893 |  |
| `dormant_halt` | bool | `true` | 2 | 1 | 0 | 1393 |  |
| `dormant_state_sync` | bool | `true` | 1 | 3 | 0 | 1385 |  |
| `draw_catchup` | bool | `false` | 1 | 1 | 0 | 1258 | выкл. |
| `drown_crowd` | bool | `true` | 4 | 9 | 0 | 1242 |  |
| `drown_push` | bool | `true` | 2 | 12 | 0 | 1240 |  |
| `ease_engage_order_guard` | bool | `true` | 1 | 0 | 0 | 1901 | норма |
| `ease_melee_mix` | bool | `true` | 2 | 10 | 0 | 1529 |  |
| `ease_rush` | bool | `true` | 4 | 3 | 0 | 1527 |  |
| `ease_seek` | bool | `true` | 2 | 15 | 0 | 1545 |  |
| `ease_squad_engage` | bool | `true` | 3 | 3 | 1 | 1521 |  |
| `eco_carry` | bool | `true` | 9 | 0 | 1 | 760 | норма |
| `eco_deposit` | bool | `true` | 12 | 3 | 0 | 762 |  |
| `exit_march_loud` | bool | `true` | 6 | 0 | 0 | 1297 | норма |
| `fa_bld_no_deadline` | bool | `true` | 1 | 0 | 0 | 922 | норма |
| `faction_banners` | bool | `true` | 2 | 3 | 0 | 1156 |  |
| `ff_guard` | bool | `true` | 3 | 0 | 0 | 1811 | норма |
| `flash_after_queue` | bool | `true` | 3 | 0 | 0 | 872 | норма |
| `fling_core` | bool | `true` | 4 | 0 | 0 | 181 | норма |
| `focus_order_all` | bool | `true` | 1 | 0 | 0 | 1464 | норма |
| `food_big_army` | bool | `true` | 4 | 16 | 0 | 1438 |  |
| `ford_drown_edge` | bool | `true` | 5 | 0 | 0 | 340 | норма |
| `ford_file` | bool | `true` | 3 | 4 | 0 | 315 |  |
| `ford_hold` | bool | `true` | 14 | 12 | 0 | 317 |  |
| `forest_los_next` | bool | `true` | 4 | 0 | 0 | 313 | норма |
| `forest_pocket_fill` | bool | `true` | 1 | 0 | 0 | 301 | норма |
| `forge_arrow_heads` | bool | `true` | 4 | 0 | 0 | 860 | норма |
| `forge_endgame_sink` | bool | `true` | 3 | 12 | 0 | 766 |  |
| `forge_links_all` | bool | `true` | 5 | 8 | 2 | 784 |  |
| `forge_links_marked` | bool | `true` | 4 | 3 | 0 | 858 |  |
| `forge_links_trim` | bool | `false` | 6 | 2 | 2 | 856 | выкл. |
| `forge_live_refresh` | bool | `true` | 3 | 7 | 0 | 743 |  |
| `forge_lock_all` | bool | `true` | 2 | 0 | 0 | 878 | норма |
| `forge_research_speed` | bool | `true` | 2 | 8 | 0 | 764 |  |
| `forge_swap_store` | bool | `false` | 1 | 3 | 0 | 816 | выкл. |
| `forge_tech_lock` | bool | `true` | 2 | 0 | 0 | 862 | норма |
| `forge_tip_v2` | bool | `true` | 1 | 1 | 0 | 671 |  |
| `forge_tower_tab` | bool | `true` | 9 | 3 | 0 | 681 |  |
| `form_button_apply_now` | bool | `true` | 4 | 5 | 0 | 1819 |  |
| `form_hint_auto_off` | bool | `true` | 3 | 4 | 0 | 1005 |  |
| `form_hint_inplace` | bool | `true` | 2 | 0 | 0 | 1048 | норма |
| `form_inplace_front_post` | bool | `true` | 1 | 0 | 0 | 1869 | норма |
| `form_panel_hide_workers` | bool | `true` | 2 | 3 | 0 | 888 |  |
| `form_preset_keep_mode` | bool | `true` | 3 | 7 | 0 | 1631 |  |
| `formation_balanced` | bool | `true` | 5 | 0 | 0 | 1287 | норма |
| `formation_brick` | bool | `true` | 2 | 2 | 0 | 1608 |  |
| `formation_centred_tail` | bool | `true` | 3 | 3 | 0 | 1401 |  |
| `formation_stretch_tail` | bool | `true` | 1 | 2 | 0 | 1403 |  |
| `fw_phys_ticks` | int | `0` | 3 | 0 | 0 | 1310 |  |
| `fw_unit_desc` | String | `""` | 1 | 0 | 1 | 1312 |  |
| `fw_unit_us` | int | `0` | 5 | 0 | 2 | 1311 |  |
| `gar_post_left` | bool | `true` | 1 | 0 | 0 | 932 | норма |
| `gar_section_posts` | bool | `true` | 2 | 0 | 0 | 945 | норма |
| `garrison_heal_cap` | bool | `true` | 3 | 0 | 0 | 866 | норма |
| `garrison_heal_card` | bool | `true` | 2 | 1 | 0 | 824 |  |
| `garrison_kick_unit` | bool | `true` | 2 | 0 | 0 | 1581 | норма |
| `garrison_order_slice` | bool | `true` | 1 | 0 | 0 | 1301 | норма |
| `garrison_slow_tick` | bool | `true` | 3 | 0 | 0 | 1585 | норма |
| `garrison_trip_lock` | bool | `true` | 4 | 2 | 0 | 1289 |  |
| `gather_slot_passable` | bool | `true` | 5 | 0 | 0 | 289 | норма |
| `giant_cull` | bool | `true` | 3 | 3 | 0 | 1511 |  |
| `giant_ring` | bool | `true` | 2 | 0 | 0 | 1146 | норма |
| `giant_sectors` | bool | `false` | 6 | 0 | 0 | 1375 | выкл. |
| `giveup_aggro_hold` | bool | `true` | 1 | 3 | 0 | 1387 |  |
| `giveup_memory` | bool | `true` | 1 | 0 | 0 | 1234 | норма |
| `gold_dense_heap` | bool | `true` | 2 | 1 | 0 | 1429 |  |
| `group_layout` | bool | `true` | 2 | 0 | 0 | 1337 | норма |
| `group_line_align` | bool | `true` | 2 | 3 | 0 | 1341 |  |
| `group_line_hold` | bool | `false` | 1 | 3 | 0 | 1351 | выкл. |
| `group_shape_lock` | bool | `true` | 2 | 0 | 0 | 1369 | норма |
| `group_turn_mirror` | bool | `true` | 2 | 0 | 0 | 1339 | норма |
| `guard_3hz` | bool | `true` | 2 | 0 | 0 | 1517 | норма |
| `guard_anim_now` | bool | `true` | 5 | 0 | 0 | 1148 | норма |
| `guard_sleep_gathered` | bool | `true` | 2 | 3 | 0 | 218 |  |
| `guard_wake_lock` | bool | `true` | 2 | 0 | 0 | 214 | норма |
| `guard_wake_strict` | bool | `true` | 2 | 0 | 0 | 257 | норма |
| `heal_wait_fight` | bool | `true` | 4 | 4 | 0 | 774 |  |
| `heal_wait_form` | bool | `true` | 1 | 0 | 0 | 832 | норма |
| `heal_wounded_only` | bool | `true` | 3 | 3 | 0 | 691 |  |
| `hold_answer_flank` | bool | `false` | 1 | 0 | 0 | 1543 | выкл. |
| `hold_answer_outreach` | bool | `true` | 2 | 0 | 0 | 1285 | норма |
| `hold_monolith` | bool | `true` | 10 | 7 | 0 | 1541 |  |
| `home_guard_buildings` | bool | `true` | 1 | 0 | 0 | 725 | норма |
| `home_guard_frame_budget` | bool | `true` | 2 | 1 | 0 | 1539 |  |
| `idle_form_up` | bool | `true` | 4 | 5 | 0 | 1462 |  |
| `idle_sprint_clear` | bool | `true` | 1 | 0 | 0 | 1514 | норма |
| `infantry_press` | bool | `true` | 1 | 0 | 0 | 1360 | норма |
| `keep_knight_green` | bool | `true` | 1 | 0 | 0 | 1801 | норма |
| `knight_roar` | bool | `true` | 8 | 4 | 0 | 977 |  |
| `knock_stagger` | bool | `true` | 1 | 0 | 0 | 1739 | норма |
| `last_stand` | bool | `true` | 14 | 7 | 0 | 1448 |  |
| `lead_real_velocity` | bool | `true` | 2 | 0 | 0 | 1232 | норма |
| `leash_far_drop` | bool | `true` | 3 | 0 | 0 | 1597 | норма |
| `leash_hold_here` | bool | `true` | 1 | 3 | 0 | 1460 |  |
| `leash_no_reintercept` | bool | `true` | 2 | 0 | 0 | 1781 | норма |
| `leash_whole_squad` | bool | `true` | 1 | 0 | 0 | 1371 | норма |
| `legend_retreat` | bool | `true` | 6 | 7 | 0 | 1427 |  |
| `light_retarget` | bool | `true` | 1 | 0 | 0 | 1559 | норма |
| `lmb_pick_figure` | bool | `true` | 2 | 1 | 0 | 1062 |  |
| `lmb_pick_strict` | bool | `true` | 3 | 1 | 0 | 1060 |  |
| `lock_approach_far` | bool | `true` | 5 | 1 | 0 | 1867 |  |
| `lock_archer_way_fire` | int | `1` | 6 | 0 | 0 | 1883 |  |
| `lock_bld_resume` | bool | `true` | 6 | 2 | 0 | 924 |  |
| `lock_chain_ranged` | bool | `true` | 2 | 4 | 0 | 1579 |  |
| `lock_chase` | bool | `true` | 2 | 7 | 0 | 1450 |  |
| `map_density_scale` | bool | `true` | 4 | 2 | 0 | 303 |  |
| `map_editor` | bool | `true` | 13 | 4 | 0 | 347 |  |
| `map_flood` | bool | `true` | 2 | 0 | 0 | 349 | норма |
| `map_flood_sec` | float | `8.0` | 2 | 3 | 0 | 351 |  |
| `map_net_send` | bool | `true` | 2 | 0 | 0 | 359 | норма |
| `map_sluice_cooldown` | float | `25.0` | 1 | 0 | 0 | 355 |  |
| `map_sluice_hold_r` | float | `14.0` | 3 | 0 | 0 | 353 |  |
| `march_blocker_scan` | bool | `true` | 2 | 2 | 0 | 1209 |  |
| `march_cad_long` | bool | `true` | 4 | 0 | 0 | 1593 | норма |
| `march_core` | bool | `true` | 5 | 2 | 0 | 233 |  |
| `march_guard_gate` | bool | `true` | 1 | 0 | 0 | 1595 | норма |
| `march_pace` | bool | `true` | 2 | 0 | 0 | 1899 | норма |
| `march_radar` | bool | `true` | 2 | 1 | 0 | 1207 |  |
| `marker_follow_draw` | bool | `true` | 4 | 1 | 0 | 1170 |  |
| `marker_pulse` | bool | `true` | 2 | 0 | 0 | 1174 | норма |
| `marker_smooth` | bool | `true` | 7 | 0 | 0 | 1115 | норма |
| `marker_swords_only` | bool | `true` | 2 | 0 | 0 | 1180 | норма |
| `marker_tip_instant` | bool | `true` | 1 | 0 | 0 | 1040 | норма |
| `marker_white_alert` | bool | `true` | 5 | 0 | 0 | 1176 | норма |
| `marker_yellow_outline` | bool | `true` | 2 | 0 | 0 | 1172 | норма |
| `mass_drift` | bool | `true` | 6 | 15 | 1 | 1500 |  |
| `mass_front_only` | bool | `true` | 3 | 3 | 1 | 1668 |  |
| `mass_hold_band` | float | `1.0` | 2 | 0 | 0 | 1670 |  |
| `mass_hold_front` | bool | `false` | 3 | 0 | 0 | 1535 | выкл. |
| `mass_impact` | bool | `true` | 2 | 3 | 0 | 1496 |  |
| `mass_press_frac` | float | `0.0` | 3 | 0 | 0 | 1533 |  |
| `mass_push` | bool | `true` | 4 | 5 | 0 | 1486 |  |
| `mass_weight_heads` | bool | `true` | 2 | 3 | 0 | 1498 |  |
| `meat_yield_bonus` | bool | `true` | 4 | 9 | 0 | 1440 |  |
| `melee_angry_voice` | bool | `true` | 1 | 3 | 0 | 981 |  |
| `melee_hit_delay` | bool | `true` | 1 | 0 | 0 | 1228 | норма |
| `melee_reach_fight` | bool | `true` | 4 | 3 | 0 | 1666 |  |
| `mine_breakable` | bool | `true` | 2 | 2 | 0 | 723 |  |
| `mine_capture_no_hit` | bool | `true` | 4 | 0 | 0 | 864 | норма |
| `mine_confirm` | bool | `true` | 2 | 3 | 0 | 770 |  |
| `mine_guard_arc` | bool | `true` | 2 | 0 | 0 | 947 | норма |
| `mix_stall_snooze` | bool | `false` | 2 | 0 | 0 | 259 | выкл. |
| `mixed_worker_group` | bool | `true` | 3 | 4 | 0 | 758 |  |
| `monk_mass_gate` | bool | `true` | 2 | 0 | 0 | 1391 | норма |
| `monk_rear` | bool | `true` | 2 | 3 | 0 | 1329 |  |
| `monk_spacing_own_squad` | bool | `true` | 1 | 3 | 0 | 1454 |  |
| `monk_squad_focus` | bool | `true` | 2 | 0 | 0 | 1436 | норма |
| `no_control_guard` | bool | `true` | 1 | 3 | 0 | 1587 |  |
| `orc_dark_grass` | bool | `true` | 5 | 0 | 0 | 1627 | норма |
| `order_bank_fit` | bool | `true` | 6 | 0 | 0 | 305 | норма |
| `order_damp` | bool | `true` | 16 | 0 | 0 | 1553 | норма |
| `order_gen_split` | bool | `true` | 3 | 0 | 0 | 1851 | норма |
| `order_marks_adaptive` | bool | `true` | 2 | 0 | 0 | 1178 | норма |
| `order_ray_terrain` | bool | `true` | 3 | 0 | 0 | 1865 | норма |
| `ore_oval_rot` | bool | `true` | 4 | 0 | 0 | 868 | норма |
| `ore_ring_round` | bool | `true` | 2 | 0 | 0 | 916 | норма |
| `pace_ttl` | bool | `true` | 1 | 0 | 0 | 1702 | норма |
| `panic_away_enemy` | bool | `true` | 1 | 4 | 0 | 1411 |  |
| `panic_drop_am` | bool | `true` | 5 | 0 | 0 | 1853 | норма |
| `panic_marker_soft` | bool | `true` | 3 | 0 | 0 | 1164 | норма |
| `panic_target_refuse` | bool | `true` | 1 | 0 | 0 | 1583 | норма |
| `pen_click_ack` | bool | `true` | 7 | 0 | 0 | 786 | норма |
| `pen_construct` | bool | `true` | 4 | 5 | 0 | 754 |  |
| `pen_edge_pick` | bool | `true` | 1 | 0 | 0 | 776 | норма |
| `pen_hover` | bool | `true` | 5 | 4 | 0 | 768 |  |
| `pen_hover_ring` | bool | `false` | 1 | 0 | 0 | 802 | выкл. |
| `pen_worker_split` | bool | `true` | 6 | 2 | 0 | 804 |  |
| `phalanx_auto` | bool | `true` | 2 | 0 | 0 | 1346 | норма |
| `phalanx_series` | bool | `true` | 6 | 0 | 0 | 1591 | норма |
| `phalanx_shove` | bool | `true` | 4 | 3 | 0 | 1419 |  |
| `phase_keep` | bool | `true` | 16 | 0 | 0 | 1244 | норма |
| `player_form_approach` | bool | `true` | 3 | 3 | 0 | 1690 |  |
| `player_form_approach_bld` | bool | `true` | 2 | 4 | 1 | 1855 |  |
| `player_march_hold` | bool | `true` | 1 | 0 | 0 | 1367 | норма |
| `plow_dmg` | float | `0.35` | 3 | 0 | 1 | 1753 |  |
| `plow_speed_k` | float | `0.6` | 3 | 0 | 1 | 1750 |  |
| `plow_throw` | float | `0.28` | 3 | 0 | 1 | 1751 |  |
| `plow_trample` | float | `0.12` | 4 | 0 | 1 | 1752 |  |
| `projectile_core` | bool | `true` | 8 | 9 | 0 | 177 |  |
| `pull_blocker_scan` | bool | `true` | 3 | 0 | 0 | 1504 | норма |
| `pull_keep_stuck` | bool | `true` | 2 | 0 | 1 | 1635 | норма |
| `pull_rescan` | int | `6` | 1 | 0 | 0 | 1509 |  |
| `pull_stuck_ai` | bool | `true` | 2 | 0 | 0 | 1827 | норма |
| `pull_stuck_all` | bool | `false` | 3 | 0 | 2 | 1791 | выкл. |
| `pull_stuck_cav` | bool | `true` | 2 | 0 | 0 | 1825 | норма |
| `pullup_core` | bool | `true` | 4 | 1 | 1 | 225 |  |
| `pumpkin_field_one` | bool | `true` | 2 | 1 | 0 | 822 |  |
| `pumpkin_fields_wide` | bool | `true` | 4 | 1 | 0 | 820 |  |
| `push_block_slow` | bool | `true` | 2 | 0 | 0 | 1680 | норма |
| `push_cmp_relax` | bool | `true` | 6 | 0 | 0 | 1678 | норма |
| `push_follow` | bool | `true` | 1 | 0 | 0 | 1676 | норма |
| `push_mass_any` | bool | `true` | 1 | 0 | 0 | 1650 | норма |
| `push_mass_only` | bool | `true` | 6 | 1 | 0 | 1700 |  |
| `push_nodes` | bool | `true` | 17 | 10 | 3 | 1674 |  |
| `push_wall_cmp` | bool | `true` | 2 | 3 | 0 | 1682 |  |
| `push_win_cmp` | bool | `true` | 4 | 0 | 0 | 1684 | норма |
| `qa_wait_owner_game` | bool | `true` | 3 | 0 | 0 | 69 | норма |
| `quick_retarget` | bool | `true` | 3 | 0 | 0 | 1333 | норма |
| `radar_reach_margin` | bool | `true` | 2 | 0 | 0 | 1686 | норма |
| `radar_square` | bool | `true` | 3 | 4 | 0 | 1629 |  |
| `rage_auto` | bool | `true` | 2 | 0 | 0 | 1344 | норма |
| `rage_cooldown` | bool | `true` | 2 | 0 | 0 | 1343 | норма |
| `rage_hotkeys_off` | bool | `true` | 2 | 0 | 0 | 1797 | норма |
| `raid_lone_foe` | bool | `true` | 1 | 0 | 0 | 448 | норма |
| `raisable_gc` | bool | `true` | 2 | 6 | 0 | 1688 |  |
| `raise_in_frame` | bool | `true` | 3 | 0 | 0 | 1356 | норма |
| `raise_squad_cap` | bool | `true` | 1 | 4 | 0 | 1409 |  |
| `rally_attack_move` | bool | `true` | 10 | 0 | 0 | 934 | норма |
| `rally_block` | bool | `true` | 2 | 1 | 0 | 709 |  |
| `rank_match` | bool | `true` | 6 | 3 | 0 | 1456 |  |
| `rank_push` | bool | `false` | 2 | 0 | 0 | 1466 | выкл. |
| `recon_card_full` | bool | `true` | 4 | 3 | 0 | 1050 |  |
| `reform_front_anchor` | bool | `true` | 3 | 3 | 0 | 1458 |  |
| `reform_move_slice` | bool | `true` | 2 | 0 | 0 | 1303 | норма |
| `reform_post_scatter` | bool | `true` | 1 | 1 | 0 | 1397 |  |
| `reform_return_post` | bool | `true` | 3 | 0 | 0 | 1895 | норма |
| `reform_skip_dormant` | bool | `true` | 5 | 0 | 0 | 1519 | норма |
| `reform_tidy` | bool | `true` | 3 | 1 | 0 | 1383 |  |
| `reissue_guard` | bool | `true` | 12 | 0 | 0 | 1565 | норма |
| `release_spacing_kind` | bool | `true` | 3 | 0 | 0 | 1793 | норма |
| `relic_hover_wide` | bool | `true` | 2 | 0 | 0 | 1024 | норма |
| `relic_merge_banner` | bool | `true` | 2 | 0 | 0 | 1144 | норма |
| `reload_debt_spread` | bool | `true` | 5 | 0 | 0 | 1845 | норма |
| `remnant_autoburn` | bool | `true` | 1 | 1 | 0 | 1652 |  |
| `repair_all` | bool | `true` | 2 | 0 | 0 | 826 | норма |
| `res_bar_yellow_blue` | bool | `true` | 4 | 1 | 0 | 936 |  |
| `res_card_big_icon` | bool | `true` | 2 | 0 | 0 | 938 | норма |
| `rest_regen` | bool | `true` | 1 | 2 | 0 | 1589 |  |
| `retreat_alert_big` | bool | `true` | 3 | 1 | 0 | 1815 |  |
| `retreat_squad_lock` | bool | `true` | 6 | 3 | 0 | 1283 |  |
| `rider_cav_leash` | bool | `true` | 2 | 2 | 0 | 1525 |  |
| `ring_skip_ranged` | bool | `true` | 1 | 0 | 0 | 1102 | норма |
| `roar_knights_only` | bool | `true` | 3 | 4 | 0 | 985 |  |
| `roar_rare` | bool | `true` | 4 | 8 | 0 | 987 |  |
| `roof_auto_seat` | bool | `false` | 3 | 4 | 0 | 683 | выкл. |
| `roof_fast` | bool | `true` | 6 | 1 | 0 | 729 |  |
| `roof_sprite_cache` | bool | `true` | 3 | 3 | 0 | 717 |  |
| `roof_upgrade` | bool | `true` | 21 | 19 | 0 | 695 |  |
| `roof_upgrade_ai` | bool | `true` | 2 | 0 | 0 | 699 | норма |
| `ruin_rebuild_queue` | bool | `true` | 4 | 4 | 0 | 842 |  |
| `rush_push_k` | float | `2.5` | 2 | 3 | 0 | 1698 |  |
| `rush_range_k` | float | `1.2` | 5 | 5 | 0 | 1807 |  |
| `rush_respects_move` | bool | `true` | 2 | 0 | 0 | 1381 | норма |
| `sandbox_cfg_chain` | bool | `true` | 4 | 0 | 0 | 1877 | норма |
| `sas_core` | bool | `true` | 3 | 3 | 0 | 227 |  |
| `save_fast_units` | bool | `true` | 2 | 0 | 0 | 854 | норма |
| `save_jobs` | bool | `true` | 6 | 4 | 0 | 719 |  |
| `scan_calls` | int | `0` | 4 | 13 | 2 | 1212 |  |
| `sel_decal_batch` | bool | `true` | 7 | 0 | 0 | 261 | норма |
| `shock_brake` | bool | `true` | 6 | 0 | 0 | 1622 | норма |
| `shock_brake_first` | float | `0.45` | 2 | 0 | 1 | 1624 |  |
| `shock_hurt_frac` | float | `0.25` | 3 | 0 | 0 | 1604 |  |
| `shock_inertia_m` | float | `11.0` | 4 | 0 | 1 | 1623 |  |
| `shock_kill_armored` | float | `0.45` | 3 | 0 | 0 | 1602 |  |
| `shock_kill_light` | float | `0.72` | 3 | 0 | 0 | 1601 |  |
| `shock_recharge_sec` | float | `8.0` | 2 | 0 | 1 | 1625 |  |
| `shock_second_k` | float | `0.4` | 3 | 0 | 0 | 1603 |  |
| `shock_slow_k` | float | `0.30` | 3 | 0 | 0 | 1620 |  |
| `shock_splash_r` | float | `1.35` | 2 | 0 | 0 | 330 |  |
| `shock_stun_sec` | float | `6.0` | 3 | 2 | 0 | 1605 |  |
| `side_door` | bool | `true` | 5 | 4 | 0 | 1444 |  |
| `side_door_corner` | bool | `true` | 3 | 0 | 0 | 1446 | норма |
| `site_centre_flat` | bool | `true` | 1 | 0 | 0 | 906 | норма |
| `site_clear_veg` | bool | `true` | 1 | 0 | 0 | 908 | норма |
| `site_foot_match` | bool | `true` | 3 | 2 | 0 | 904 |  |
| `slot_count_corner` | bool | `true` | 2 | 2 | 0 | 1875 |  |
| `spear_brace` | bool | `true` | 2 | 2 | 0 | 1720 |  |
| `spear_brace_sec` | float | `1.5` | 2 | 0 | 1 | 1721 |  |
| `spear_cav_counter_only` | bool | `true` | 1 | 2 | 0 | 1731 |  |
| `spear_counter_kill` | float | `0.11` | 3 | 0 | 1 | 1724 |  |
| `spear_counter_wound` | float | `0.20` | 3 | 2 | 1 | 1725 |  |
| `spear_front_kill` | float | `0.17` | 4 | 0 | 1 | 1726 |  |
| `spear_front_wound` | float | `0.17` | 3 | 0 | 1 | 1727 |  |
| `spear_front_wound_frac` | float | `0.45` | 3 | 0 | 1 | 1728 |  |
| `spear_mutual` | bool | `true` | 3 | 3 | 1 | 1723 |  |
| `spear_rows3` | bool | `true` | 7 | 3 | 0 | 1379 |  |
| `spear_wedge_m` | float | `1.0` | 3 | 0 | 1 | 1729 |  |
| `speech_attack_order` | bool | `true` | 9 | 10 | 2 | 989 |  |
| `speech_voice` | bool | `true` | 4 | 4 | 0 | 983 |  |
| `spot_by_fact` | bool | `true` | 2 | 1 | 0 | 1891 |  |
| `spot_cheap` | bool | `true` | 2 | 0 | 0 | 1903 | норма |
| `squad_arrive_validate` | bool | `true` | 1 | 11 | 0 | 1417 |  |
| `squad_atk_sticky` | bool | `true` | 4 | 0 | 0 | 1549 | норма |
| `squad_boxes` | bool | `true` | 3 | 2 | 0 | 1335 |  |
| `squad_combat_cache` | bool | `true` | 1 | 2 | 0 | 1203 |  |
| `squad_core_recalc` | bool | `true` | 3 | 0 | 0 | 175 | норма |
| `squad_focus` | bool | `true` | 12 | 0 | 0 | 1556 | норма |
| `squad_index_core` | bool | `true` | 5 | 0 | 0 | 185 | норма |
| `squad_keep_unborn` | bool | `true` | 2 | 5 | 0 | 1407 |  |
| `squad_leash` | bool | `true` | 6 | 0 | 0 | 1325 | норма |
| `squad_march_voice` | bool | `true` | 1 | 2 | 0 | 979 |  |
| `squad_matrix` | bool | `false` | 2 | 5 | 0 | 1224 | выкл. |
| `squad_matrix_min` | int | `6` | 2 | 2 | 0 | 1226 |  |
| `squad_melee` | bool | `true` | 7 | 5 | 0 | 1260 |  |
| `squad_phys_sleep` | bool | `true` | 3 | 0 | 0 | 150 | норма |
| `squad_pick_core` | bool | `true` | 3 | 0 | 0 | 208 | норма |
| `squad_radar` | bool | `true` | 5 | 13 | 0 | 1211 |  |
| `squad_target_cache` | bool | `true` | 1 | 2 | 0 | 1201 |  |
| `squad_target_ttl` | float | `0.4` | 2 | 0 | 1 | 1205 |  |
| `squad_ttl_from` | int | `2500` | 0 | 0 | 2 | 1251 |  |
| `squad_ttl_max` | float | `2.0` | 0 | 0 | 1 | 1252 |  |
| `squad_wiped_by_getter` | bool | `true` | 1 | 0 | 0 | 1779 | норма |
| `stall_arrive` | bool | `true` | 2 | 15 | 0 | 1281 |  |
| `stall_mark_queue` | bool | `true` | 1 | 0 | 0 | 850 | норма |
| `stand_stun_sec` | float | `1.0` | 2 | 0 | 1 | 1740 |  |
| `standard_squad` | bool | `true` | 8 | 0 | 0 | 1434 | норма |
| `start_workers_15` | bool | `true` | 7 | 2 | 0 | 800 |  |
| `stat_aura_seg` | bool | `true` | 6 | 3 | 0 | 1192 |  |
| `step_water_recheck` | bool | `true` | 5 | 7 | 0 | 253 |  |
| `straggler_own_leg` | bool | `true` | 1 | 0 | 0 | 1399 | норма |
| `stuck_best_progress` | bool | `true` | 4 | 0 | 0 | 1569 | норма |
| `stuck_mark_idle_clear` | bool | `true` | 1 | 4 | 0 | 1162 |  |
| `sweep_slice` | bool | `true` | 4 | 0 | 0 | 1318 | норма |
| `tab_button` | bool | `true` | 2 | 0 | 0 | 999 | норма |
| `tab_cycle_close` | bool | `true` | 2 | 7 | 0 | 1003 |  |
| `tab_glow_once` | bool | `true` | 5 | 7 | 0 | 1001 |  |
| `tab_keep_cursor` | bool | `true` | 1 | 0 | 0 | 1032 | норма |
| `tab_single_build` | bool | `true` | 2 | 0 | 0 | 949 | норма |
| `tail_catch_up` | bool | `true` | 5 | 2 | 0 | 1809 |  |
| `tail_join` | bool | `true` | 5 | 0 | 0 | 1861 | норма |
| `tail_spread` | bool | `true` | 7 | 0 | 1 | 1672 | норма |
| `tail_stub` | bool | `false` | 1 | 0 | 0 | 1316 | выкл. |
| `tip_backspace` | bool | `false` | 1 | 2 | 0 | 1007 | выкл. |
| `tip_front` | bool | `false` | 1 | 0 | 0 | 1009 | выкл. |
| `tip_tab` | bool | `false` | 1 | 3 | 0 | 1011 | выкл. |
| `tm_trim_by_kind` | bool | `true` | 1 | 3 | 0 | 1389 |  |
| `tool_cursors` | bool | `true` | 1 | 2 | 0 | 957 |  |
| `tower_aim_cursor` | bool | `true` | 2 | 0 | 0 | 846 | норма |
| `tower_cards_clean` | bool | `true` | 6 | 2 | 0 | 818 |  |
| `tower_gar_compact` | bool | `true` | 3 | 1 | 0 | 943 |  |
| `tower_grow` | bool | `false` | 7 | 3 | 0 | 685 | выкл. |
| `tower_kind_icons` | bool | `true` | 3 | 0 | 0 | 711 | норма |
| `tower_one_garrison_btn` | bool | `true` | 3 | 0 | 0 | 747 | норма |
| `tower_one_upgrade` | bool | `true` | 5 | 8 | 0 | 697 |  |
| `tower_point_fire` | bool | `true` | 1 | 0 | 0 | 731 | норма |
| `tower_roof_lift` | float | `0.03` | 1 | 0 | 0 | 703 |  |
| `tower_stats_line` | bool | `true` | 2 | 0 | 0 | 782 | норма |
| `tower_strict_target` | bool | `true` | 2 | 0 | 0 | 727 | норма |
| `tower_two_kinds` | bool | `true` | 7 | 3 | 0 | 693 |  |
| `tower_upg3` | bool | `true` | 6 | 4 | 0 | 679 |  |
| `train_busy_visible` | bool | `true` | 3 | 0 | 0 | 1799 | норма |
| `train_upgrades` | bool | `true` | 4 | 0 | 0 | 1442 | норма |
| `trample_fall_r` | float | `1.0` | 2 | 0 | 1 | 1734 |  |
| `trample_side_kill` | float | `0.06` | 3 | 1 | 1 | 1735 |  |
| `trap_sweep` | bool | `true` | 1 | 9 | 0 | 1331 |  |
| `tree_pick_sprite` | bool | `true` | 2 | 0 | 0 | 1194 | норма |
| `ttk_press` | bool | `true` | 3 | 2 | 0 | 1358 |  |
| `tutorial_tips_node` | bool | `true` | 1 | 0 | 0 | 997 | норма |
| `unit_ghost` | bool | `true` | 1 | 0 | 0 | 1321 | норма |
| `unstick` | bool | `true` | 7 | 4 | 0 | 279 |  |
| `unstick_cliff_ahead` | bool | `true` | 1 | 2 | 0 | 285 |  |
| `unstick_exit_pad` | bool | `true` | 1 | 0 | 0 | 283 | норма |
| `unstick_giveup` | bool | `true` | 2 | 0 | 0 | 281 | норма |
| `unstick_line_clear` | bool | `true` | 1 | 3 | 0 | 287 |  |
| `unstick_ranged_wait` | bool | `true` | 1 | 0 | 0 | 327 | норма |
| `upg_done_snd` | bool | `true` | 5 | 3 | 0 | 955 |  |
| `van_pass` | bool | `true` | 2 | 0 | 0 | 1746 | норма |
| `van_yield_m` | float | `0.22` | 2 | 0 | 1 | 1747 |  |
| `vet_gold_glow` | bool | `true` | 1 | 0 | 0 | 1132 | норма |
| `vet_panic_resist` | bool | `true` | 4 | 4 | 1 | 1425 |  |
| `visual_smoothing` | bool | `true` | 5 | 0 | 0 | 1256 | норма |
| `volley_hard_cap` | bool | `true` | 1 | 0 | 0 | 1662 | норма |
| `volley_patience` | bool | `true` | 4 | 1 | 0 | 1708 |  |
| `volley_point_blank` | bool | `true` | 1 | 0 | 0 | 1664 | норма |
| `volley_wait_cap` | bool | `true` | 3 | 0 | 0 | 1835 | норма |
| `walk_jitter_guard` | bool | `true` | 4 | 2 | 0 | 1567 |  |
| `wall_charge` | bool | `true` | 3 | 11 | 0 | 1692 |  |
| `wall_charge_am` | bool | `true` | 8 | 0 | 0 | 1694 | норма |
| `wall_push_sec` | float | `10.0` | 4 | 0 | 1 | 1696 |  |
| `warrior_melee_guard` | bool | `true` | 3 | 3 | 0 | 1474 |  |
| `warrior_shield_dynamic` | bool | `true` | 3 | 11 | 0 | 1472 |  |
| `warrior_shield_on_hit` | bool | `true` | 7 | 0 | 0 | 1476 | норма |
| `warrior_shield_wall` | bool | `true` | 2 | 3 | 0 | 1478 |  |
| `warrior_wall_tight` | bool | `true` | 3 | 3 | 0 | 1481 |  |
| `wave_calm_by_fight` | bool | `true` | 1 | 0 | 0 | 573 | норма |
| `wave_echelons` | bool | `true` | 3 | 0 | 0 | 533 | норма |
| `wave_feed` | bool | `true` | 4 | 5 | 0 | 495 |  |
| `wave_ford_cross` | bool | `true` | 4 | 0 | 0 | 307 | норма |
| `wave_halt_sleep` | bool | `true` | 1 | 0 | 0 | 222 | норма |
| `wave_stages` | bool | `true` | 2 | 24 | 0 | 493 |  |
| `white_mark_big` | bool | `true` | 3 | 0 | 0 | 1186 | норма |
| `work_badge_gold` | bool | `true` | 1 | 0 | 0 | 1295 | норма |
| `worker_count_sync` | bool | `true` | 2 | 1 | 0 | 737 |  |
| `worker_grid_panel` | bool | `true` | 6 | 4 | 0 | 220 |  |
| `worker_lite` | bool | `true` | 8 | 0 | 0 | 830 | норма |
| `worker_pile_stop` | bool | `true` | 2 | 0 | 0 | 892 | норма |
| `worker_resume_after_fight` | bool | `true` | 2 | 3 | 0 | 914 |  |
| `worker_ribbon_click` | bool | `true` | 3 | 0 | 0 | 870 | норма |
| `worker_slot_near` | bool | `true` | 2 | 0 | 0 | 890 | норма |
| `worker_tab_compact` | bool | `true` | 4 | 0 | 0 | 739 | норма |
| `worker_tab_pack` | bool | `false` | 3 | 1 | 0 | 793 | выкл. |
| `worker_voice_often` | bool | `true` | 2 | 2 | 0 | 806 |  |
